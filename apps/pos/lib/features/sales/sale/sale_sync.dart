import 'dart:async';
import 'dart:convert';
import 'dart:math';

import '../../../core/api_endpoint.dart';
import '../../../core/pos_api.dart';
import '../../../core/pricing.dart';
import '../../../core/register_database.dart';
import 'employee_commission.dart';

enum WorkingDayAndShiftSyncResult { synced, upToDate, cancelled }

class SaleSync {
  SaleSync(this.database, this.api, this.withOperatorSession, {this.onError});

  final RegisterDatabase database;
  final PosApi api;
  final Future<void> Function(
    String operatorId,
    String? profileId,
    Future<void> Function(String token) operation,
  )
  withOperatorSession;
  final void Function(Object error)? onError;
  final Random _random = Random();
  final _closed = Completer<void>();
  Timer? _timer;
  Future<void>? _inFlight;
  Future<WorkingDayAndShiftSyncResult>? _workingDayAndShiftSync;
  bool _paused = false;

  bool _billDiscountMatches(Json sent, Json received) =>
      !sent.containsKey('bill_discount') ||
      readBillDiscount(sent['bill_discount']) == readBillDiscount(received['bill_discount']);

  void start() {
    _timer ??= Timer.periodic(const Duration(seconds: 3), (_) => wake());
    wake();
  }

  Future<void> wake() => _paused || _closed.isCompleted
      ? Future.value()
      : _inFlight ??= _flush().whenComplete(() => _inFlight = null);

  Future<T> withUploadsPaused<T>(Future<T> Function() operation) async {
    if (_paused) throw const FormatException('local_reset_in_progress');
    _paused = true;
    try {
      await _inFlight;
      return await operation();
    } finally {
      _paused = false;
    }
  }

  Future<void> close() async {
    _timer?.cancel();
    _timer = null;
    if (!_closed.isCompleted) _closed.complete();
    final scopedSync = _workingDayAndShiftSync;
    await _inFlight;
    await scopedSync?.then<void>((_) {}, onError: (Object _, StackTrace _) {});
  }

  Future<WorkingDayAndShiftSyncResult> syncWorkingDayAndShift() {
    if (_closed.isCompleted) {
      return Future.value(WorkingDayAndShiftSyncResult.cancelled);
    }
    return _workingDayAndShiftSync ??= withUploadsPaused(
      _sendWorkingDayAndShift,
    ).whenComplete(() => _workingDayAndShiftSync = null);
  }

  Future<WorkingDayAndShiftSyncResult> _sendWorkingDayAndShift() async {
    final lastSequence = await database.lastPendingWorkingDayOrShiftSequence();
    if (lastSequence == null) return WorkingDayAndShiftSyncResult.upToDate;

    while (!_closed.isCompleted) {
      final event = await database.nextStoreEvent();
      if (event == null || event.sequence > lastSequence) {
        return WorkingDayAndShiftSyncResult.synced;
      }
      // The server uses the same sequence for every store operation.
      if (!event.isWorkingDayOrShift) {
        throw const FormatException('shift_sync_preceding_operation');
      }
      if (_closed.isCompleted) break;
      if (await _syncStoreEvent(event)) continue;

      final failed = await database.nextStoreEvent();
      if (failed == null || failed.commandId != event.commandId) continue;
      if (failed.status == 'attention') {
        throw FormatException(failed.lastError ?? 'shift_sync_attention');
      }
      if (_closed.isCompleted) break;
      final ready = Completer<void>();
      final retry = Timer(
        failed.retryAt.difference(DateTime.now()),
        ready.complete,
      );
      try {
        await Future.any([ready.future, _closed.future]);
      } finally {
        retry.cancel();
      }
    }
    return WorkingDayAndShiftSyncResult.cancelled;
  }

  Future<void> _flush() async {
    try {
      while (!_paused && !_closed.isCompleted) {
        // A failed pre-merge update can outlive a later acknowledged checkout.
        // Retire it only when the recorded merge and paid line history prove it.
        await database.reconcileClosedMergedOrders();
        final event = await database.nextStoreEvent();
        if (_paused || _closed.isCompleted) return;
        if (event != null) {
          if (event.status != 'pending' ||
              event.retryAt.isAfter(DateTime.now())) {
            return;
          }
          if (!await _syncStoreEvent(event)) return;
          continue;
        }
        final submitted = await database.nextSubmittedOrder();
        final job = await database.nextJob();
        if (submitted != null &&
            (job == null ||
                await database.submittedOrderPrecedesSale(submitted, job))) {
          if (_paused || _closed.isCompleted) return;
          if (submitted.retryAt.isAfter(DateTime.now()) ||
              !await _syncSubmittedOrder(submitted)) {
            return;
          }
          continue;
        }
        if (_paused || _closed.isCompleted) return;
        if (job == null || job.retryAt.isAfter(DateTime.now())) return;
        try {
          await _sync(job);
        } on PosApiError catch (error) {
          final failure = error.status == 401
              ? const PosApiError(
                  401,
                  'SIGN_IN_REQUIRED',
                  'Sign in with your password again.',
                )
              : error;
          await database.recordSyncFailure(
            job,
            failure,
            _retryAt(failure, job.attempts),
          );
          if (failure.transient) return;
        } on TypeError {
          await database.recordSyncFailure(
            job,
            const PosApiError(
              400,
              'BAD_SERVER_DATA',
              'Check the stored sale and server reply.',
            ),
            null,
          );
        }
      }
    } catch (error) {
      onError?.call(error);
    }
  }

  Future<bool> _syncSubmittedOrder(SubmittedOrderJob job) async {
    try {
      await withOperatorSession(job.operatorId, job.profileId, (token) async {
        final context = await api.request(ApiEndpoint.context, token: token);
        if (jsonObject(context['profile'])['id'] != job.profileId ||
            jsonObject(context['operator'])['id'] != job.operatorId) {
          throw const PosApiError(
            403,
            'WRONG_REGISTER_SESSION',
            'Check the register and operator.',
          );
        }
        _requireOrderSubmission(context);
        final payload = jsonObject(jsonDecode(job.payload));
        if (payload['hosted_revision'] != null &&
            await database.hasFailedOrderUpdate(job.saleId, before: job.sequence)) {
          throw const PosApiError(409, 'BILL_CHANGED', 'Resolve the earlier order update.');
        }
        if (payload['split_operation'] case final Map split) {
          await _syncSplit(context, token, job.saleId, job.commandId, jsonObject(split));
          return;
        }
        _requireTableChanges(context, payload);
        _requireLineDetails(context, payload);
        final Json result;
        if (job.cancel) {
          final Json saved;
          try {
            saved = await api.request(
              ApiEndpoint.saleById(job.saleId),
              token: token,
            );
          } on PosApiError catch (error) {
            if (error.status == 404) return;
            rethrow;
          }
          if (saved['status'] == 'cancelled') return;
          result = await api.request(
            ApiEndpoint.cancelSaleFor(job.saleId),
            method: 'POST',
            token: token,
            commandId: job.commandId,
            body: {'reason': payload['reason'], 'revision': payload['hosted_revision'] ?? saved['revision']},
          );
        } else {
          if (payload['cancel_print_bill'] == true) {
            final saved = await api.request(ApiEndpoint.saleById(job.saleId), token: token);
            payload['revision'] = payload['hosted_revision'] ?? saved['revision'];
          }
          result = await api.request(
            ApiEndpoint.submitSaleFor(job.saleId),
            method: 'POST',
            token: token,
            commandId: job.commandId,
            body: payload,
          );
        }
        if (result['id'] != job.saleId ||
            result['status'] != (job.cancel ? 'cancelled' : payload['request_bill'] == true ? 'bill_requested' : 'submitted') ||
            (!job.cancel && payload.containsKey('note') &&
                result['note'] != payload['note']) ||
            (!job.cancel && !_billDiscountMatches(payload, result))) {
          throw const PosApiError(
            409,
            'BAD_SERVER_DATA',
            'Invalid order acknowledgment.',
          );
        }
      });
      await database.acknowledgeSubmittedOrder(job);
      return true;
    } on PosApiError catch (error) {
      final failure = error.status == 401
          ? const PosApiError(
              401,
              'SIGN_IN_REQUIRED',
              'Sign in with your password again.',
            )
          : error;
      final retry = _retryAt(failure, job.attempts);
      await database.failSubmittedOrder(job, failure, retry);
      if (retry == null) onError?.call(failure);
      return retry == null;
    } on TypeError {
      const failure = PosApiError(
        400,
        'BAD_SERVER_DATA',
        'Check the saved order and server reply.',
      );
      await database.failSubmittedOrder(job, failure, null);
      onError?.call(failure);
      return true;
    }
  }

  void _requireOrderSubmission(Json context) {
    if ((context['capabilities'] as Map?)?['order_line_history'] != true) {
      throw const PosApiError(
        503,
        'SERVER_UPGRADE_REQUIRED',
        'Update the server to synchronize order line history.',
      );
    }
  }

  void _requireTableChanges(Json context, Json payload) {
    if ((payload['move_table'] == true || payload['merge_bill'] == true) &&
        (context['capabilities'] as Map?)?['table_bill_changes'] != true) {
      throw const PosApiError(
        503,
        'SERVER_UPGRADE_REQUIRED',
        'Update the server to synchronize table changes.',
      );
    }
  }

  bool _hasLineReason(Json payload, String field) =>
      jsonRows(payload['lines']).any((line) => line[field] != null);

  bool _hasItemDiscountDetails(Json payload) =>
      [...jsonRows(payload['lines']), ...jsonRows(payload['voided_lines'])].any(
        (line) => line['discount_bps'] != null || line['discount_note'] != null,
      );

  void _requireLineDetails(Json context, Json payload) {
    if (_hasLineReason(payload, 'is_open_product') &&
        (context['capabilities'] as Map?)?['open_products'] != true) {
      throw const PosApiError(503, 'OPEN_PRODUCT_UPGRADE_REQUIRED',
          'Update the server before synchronizing open products.');
    }
    if (payload.containsKey('bill_discount') &&
        (context['capabilities'] as Map?)?['bill_discount'] != true) {
      throw const PosApiError(
        503,
        'SERVER_UPGRADE_REQUIRED',
        'Update the server to synchronize bill discounts.',
      );
    }
    if (_hasLineReason(payload, 'price_change_reason') &&
        (context['capabilities'] as Map?)?['price_change_reasons'] != true) {
      throw const PosApiError(
        503,
        'SERVER_UPGRADE_REQUIRED',
        'Update the server to synchronize price change reasons.',
      );
    }
    if (_hasLineReason(payload, 'free_reason') &&
        (context['capabilities'] as Map?)?['free_item_reasons'] != true) {
      throw const PosApiError(
        503,
        'SERVER_UPGRADE_REQUIRED',
        'Update the server to synchronize free item reasons.',
      );
    }
    if (_hasItemDiscountDetails(payload) &&
        (context['capabilities'] as Map?)?['item_discount_details'] != true) {
      throw const PosApiError(
        503,
        'SERVER_UPGRADE_REQUIRED',
        'Update the server to synchronize item discount details.',
      );
    }
    if (jsonRows(payload['voided_lines']).isNotEmpty &&
        (context['capabilities'] as Map?)?['order_line_void_reasons'] != true) {
      throw const PosApiError(
        503,
        'SERVER_UPGRADE_REQUIRED',
        'Update the server to synchronize item deletion reasons.',
      );
    }
  }

  void _requireSaleTips(Json context, int tip) {
    if (tip != 0 && (context['capabilities'] as Map?)?['sale_tips'] != true) {
      throw const PosApiError(
        503,
        'SERVER_UPGRADE_REQUIRED',
        'Update the server to synchronize sale tips.',
      );
    }
  }

  DateTime? _retryAt(PosApiError failure, int attempts) {
    if (!failure.transient) return null;
    final delay =
        failure.retryAfter ??
        Duration(
          seconds: min(300, 1 << min(attempts + 1, 9)) + _random.nextInt(3),
        );
    return DateTime.now().toUtc().add(delay);
  }

  void _requireSplit(Json context, Json payload) {
    final capabilities = context['capabilities'] as Map?;
    if (capabilities?['split_bill'] != true ||
        (payload['table_split'] != null && capabilities?['table_bill_split'] != true)) {
      throw const PosApiError(
        503, 'SERVER_UPGRADE_REQUIRED', 'Update the server to synchronize split bills.',
      );
    }
  }

  void _checkSplitReply(String id, Json payload, Json result) {
    final layout = payload['table_split'];
    final ids = payload['restore'] == true
        ? [id]
        : layout is Map
        ? [
            for (final part in jsonRows(layout['parts']))
              if ((part['items'] as List).isNotEmpty) part['id'],
          ]
        : jsonRows(payload['parts']).map((part) => part['id']).toList();
    if (result['id'] != id || jsonEncode(ids) != jsonEncode(result['bill_ids'])) {
      throw const PosApiError(409, 'BAD_SERVER_DATA', 'The split acknowledgment does not match.');
    }
  }

  Future<void> _syncSplit(Json context, String token, String id, String commandId, Json payload) async {
    _requireSplit(context, payload);
    final result = await api.request(
      ApiEndpoint.splitSaleFor(id), method: 'POST', token: token,
      commandId: commandId, body: payload,
    );
    _checkSplitReply(id, payload, result);
  }

  Future<bool> _syncStoreEvent(StoreOperatingEvent event) async {
    final owner = event.recoveryOwnerId;
    try {
      await withOperatorSession(
        owner ?? event.operatorId,
        owner == null ? event.profileId : null,
        (token) async {
          final envelope = jsonObject(jsonDecode(event.envelope));
          final payload = jsonObject(envelope['payload'] ?? {});
          final isSale = event.kind == 'submit_sale' || event.kind == 'checkout';
          final hasNote = isSale && payload['note'] != null;
          final tip = (payload['tip_minor'] as int?) ?? 0;
          final rounding = (payload['currency_rounding_minor'] as int?) ?? 0;
          final reversedRounding = (payload['expected_currency_rounding_minor'] as int?) ?? 0;
          final reversedTip = (payload['expected_tip_minor'] as int?) ?? 0;
          if (event.kind == 'split_bill') {
            _requireSplit(await api.request(ApiEndpoint.context, token: token), payload);
          }
          if (event.kind == 'submit_sale' ||
              event.kind == 'cancel_sale' ||
              jsonRows(payload['voided_lines']).isNotEmpty ||
              _hasLineReason(payload, 'price_change_reason') ||
              _hasLineReason(payload, 'free_reason') ||
              _hasItemDiscountDetails(payload) ||
              (isSale && payload.containsKey('bill_discount')) ||
              tip != 0 ||
              reversedTip != 0 || rounding != 0 || reversedRounding != 0 ||
              hasNote) {
            final context = await api.request(
              ApiEndpoint.context,
              token: token,
            );
            _requireOrderSubmission(context);
            _requireTableChanges(context, payload);
            _requireLineDetails(context, payload);
            _requireSaleTips(context, tip + reversedTip);
            if ((rounding != 0 || reversedRounding != 0) &&
                (context['capabilities'] as Map?)?['currency_rounding'] != true) {
              throw const PosApiError(503, 'SERVER_UPGRADE_REQUIRED', 'Waiting for currency-rounding support.');
            }
            if (hasNote &&
                (context['capabilities'] as Map?)?['sale_notes'] != true) {
              throw const PosApiError(
                503,
                'SERVER_UPGRADE_REQUIRED',
                'Update the server to synchronize sale notes.',
              );
            }
          }
          if (event.kind == 'checkout' &&
              (payload['posting_date'] != null ||
                  (payload['table_id'] == null &&
                      payload['guest_cover'] != null))) {
            final context = await api.request(
              ApiEndpoint.context,
              token: token,
            );
            if ((context['capabilities'] as Map?)?['bill_information'] !=
                true) {
              throw const PosApiError(
                503,
                'SERVER_UPGRADE_REQUIRED',
                'Update the server to save bill dates and counter guest cover.',
              );
            }
          }
          final recovery = owner == null
              ? null
              : {
                  'profile_id':
                      event.profileId ??
                      (await database.installation())!.profileId,
                  'operator_id': event.operatorId,
                  'reason': event.recoveryReason,
                  'operation': envelope,
                };
          final result = await api.request(
            recovery == null
                ? ApiEndpoint.storeOperations
                : ApiEndpoint.recoverStoreOperations,
            method: 'POST',
            token: token,
            commandId: event.commandId,
            body: recovery ?? envelope,
          );
          final reversal = event.kind == 'reversal'
              ? jsonObject(envelope['payload'])
              : null;
          if (event.kind == 'split_bill') _checkSplitReply(event.resourceId, payload, result);
          if (result['id'] != event.resourceId ||
              (event.kind == 'submit_sale' &&
                  result['status'] != (payload['request_bill'] == true ? 'bill_requested' : 'submitted')) ||
              (event.kind == 'reopen_sale' && (result['status'] != 'submitted' || jsonRows(result['payments']).isNotEmpty)) ||
              (event.kind == 'cancel_sale' &&
                  result['status'] != 'cancelled') ||
              (isSale && payload.containsKey('note') &&
                  result['note'] != payload['note']) ||
              (isSale && !_billDiscountMatches(payload, result)) ||
              (event.kind == 'checkout' && (result['tip_minor'] ?? 0) != tip) ||
              (event.kind == 'checkout' && (result['currency_rounding_minor'] ?? 0) != rounding) ||
              (event.kind == 'checkout' && rounding != 0 && result['currency_rounding_rule'] != payload['currency_rounding_rule']) ||
              (reversal != null &&
                  (result['reverses_sale_id'] != reversal['original_sale_id'] ||
                      (result['tip_minor'] ?? 0) != -reversedTip ||
                      (result['currency_rounding_minor'] ?? 0) != -reversedRounding ||
                      result['total_minor'] !=
                          -(reversal['expected_total_minor'] as int)))) {
            throw const PosApiError(
              409,
              'BAD_SERVER_DATA',
              'The operation acknowledgment does not match.',
            );
          }
          await database.acknowledgeStoreEvent(event, result);
        },
      );
      return true;
    } on PosApiError catch (error) {
      if (owner != null && error.code == 'STORE_OPERATOR_ACTIVE') {
        await database.retryAsOriginalOperator(event.commandId);
        return true;
      }
      final failure = error.status == 401
          ? const PosApiError(
              401,
              'SIGN_IN_REQUIRED',
              'Sign in with your password again.',
            )
          : error;
      await database.failStoreEvent(
        event,
        failure,
        _retryAt(failure, event.attempts),
      );
      return false;
    } on TypeError {
      await database.failStoreEvent(
        event,
        const PosApiError(400, 'BAD_SERVER_DATA', 'Check the saved operation.'),
        null,
      );
      return false;
    }
  }

  Future<void> _sync(SaleOutboxData job) async {
    final sale = await database.sale(job.saleId);
    await withOperatorSession(
      sale.operatorId,
      sale.profileId,
      (token) => _send(job, sale, token),
    );
  }

  Future<void> _send(SaleOutboxData job, LocalSale sale, String token) async {
    final context = await api.request(ApiEndpoint.context, token: token);
    if (jsonObject(context['profile'])['id'] != sale.profileId ||
        jsonObject(context['operator'])['id'] != sale.operatorId) {
      throw const PosApiError(
        403,
        'WRONG_REGISTER_SESSION',
        'Check the register and operator.',
      );
    }
    if (context['capabilities'] is! Map ||
        jsonObject(context['capabilities'])['sale_context_guard'] != true) {
      throw const PosApiError(
        503,
        'SERVER_UPGRADE_REQUIRED',
        'Waiting for a compatible POS server.',
      );
    }

    final request = jsonObject(jsonDecode(sale.request));
    final tip = (request['tip_minor'] as int?) ?? 0;
    final rounding = (request['currency_rounding_minor'] as int?) ?? 0;
    if (rounding != 0 && (context['capabilities'] as Map?)?['currency_rounding'] != true) {
      throw const PosApiError(503, 'SERVER_UPGRADE_REQUIRED', 'Waiting for currency-rounding support.');
    }
    _requireSaleTips(context, tip);
    if (sale.reversesSaleId != null) {
      final original = request['original_sale_id'] as String;
      final reversal = await api.request(
        ApiEndpoint.reverseSaleFor(original),
        method: 'POST',
        token: token,
        commandId: '${sale.id}_reverse',
        body: {
          'reason': request['reason'],
          'document_claim': ?request['document_claim'],
          'expected_context': request['expected_context'],
          'expected_total_minor': request['expected_total_minor'],
          'revision': ?request['revision'],
          if (tip != 0) 'expected_tip_minor': -tip,
          if (rounding != 0) 'expected_currency_rounding_minor': -rounding,
        },
      );
      if (reversal['reverses_sale_id'] != original ||
          reversal['total_minor'] != sale.total ||
          (reversal['tip_minor'] ?? 0) != tip ||
          (reversal['currency_rounding_minor'] ?? 0) != rounding ||
          reversal['currency'] != sale.currency) {
        throw const PosApiError(
          409,
          'BAD_SERVER_DATA',
          'The reversal acknowledgment does not match.',
        );
      }
      await database.saveSettlement(sale.id, reversal);
      return;
    }
    final savedDraft = jsonObject(request['draft']);
    if (savedDraft['hosted_revision'] != null && await database.hasFailedOrderUpdate(sale.id)) {
      throw const PosApiError(409, 'BILL_CHANGED', 'Resolve the earlier order update.');
    }
    _requireLineDetails(context, savedDraft);
    final submitted = request['submitted_order'] == true;
    if (submitted) _requireOrderSubmission(context);
    if ((savedDraft['posting_date'] != null ||
            (savedDraft['table_id'] == null &&
                savedDraft['guest_cover'] != null)) &&
        jsonObject(context['capabilities'])['bill_information'] != true) {
      throw const PosApiError(
        503,
        'SERVER_UPGRADE_REQUIRED',
        'Update the server to save bill dates and counter guest cover.',
      );
    }
    // Older queued checkouts already used the sale ID as their idempotency key.
    final checkoutKey = request['checkout_sync_id'] as String? ?? sale.id;
    final draft = job.serverDraft == null
        ? request['bill_requested'] == true
          ? await api.request(ApiEndpoint.saleById(sale.id), token: token)
          : await api.request(
              submitted ? ApiEndpoint.submitSaleFor(sale.id) : ApiEndpoint.sales,
              method: 'POST',
              token: token,
              commandId: '${checkoutKey}_draft',
              body: jsonObject(request['draft']),
            )
        : jsonObject(jsonDecode(job.serverDraft!));
    // A persisted draft already passed this check or was explicitly matched to
    // the complete saved checkout during conflict review. Checkout still sends
    // that draft's exact revision and the original idempotency key.
    if (job.serverDraft == null && request['bill_requested'] == true &&
        savedDraft['hosted_revision'] != null &&
        draft['revision'] != savedDraft['hosted_revision']) {
      throw const PosApiError(409, 'BILL_CHANGED', 'Reload the bill.');
    }
    if (job.serverDraft == null) await database.saveServerDraft(sale.id, draft);
    final quoted = jsonRows(request['quote']);
    final actual = jsonRows(draft['lines']);
    const fields = [
      'product_id',
      'portion_id',
      'quantity',
      'unit_price_minor',
      'subtotal_minor',
      'tax_minor',
      'total_minor',
      'base_price_override_minor',
      'price_change_reason',
      'free_reason',
      'discount_bps',
      'discount_note',
      'note',
    ];
    if (draft['total_minor'] != sale.total ||
        draft['currency'] != sale.currency ||
        draft['secondary_exchange_rate'] != request['exchange_rate'] ||
        (savedDraft.containsKey('note') && draft['note'] != savedDraft['note']) ||
        !_billDiscountMatches(savedDraft, draft) ||
        quoted.length != actual.length ||
        Iterable<int>.generate(quoted.length).any(
          (index) =>
              (quoted[index]['is_free'] == true) !=
                  (actual[index]['is_free'] == true) ||
              (quoted[index]['discount_minor'] ?? 0) !=
                  (actual[index]['discount_minor'] ?? 0) ||
              (quoted[index]['product_name'] != null &&
                  quoted[index]['product_name'] != actual[index]['product_name']) ||
              (quoted[index]['price_list_id'] != null &&
                  quoted[index]['price_list_id'] != actual[index]['price_list_id']) ||
              fields.any(
                (field) => quoted[index][field] != actual[index][field],
              ),
        )) {
      throw const PosApiError(
        409,
        'PRICE_CHANGED',
        'The server quote differs from the saved sale.',
      );
    }
    final commissions = checkoutCommissionLines(quoted);
    final receipt = await api.request(
      ApiEndpoint.checkoutSaleFor(draft['id'] as String),
      method: 'POST',
      token: token,
      commandId: '${checkoutKey}_checkout',
      body: {
        'revision': draft['revision'],
        'customer_id': ?request['checkout_customer_id'],
        if (request['bill_requested'] == true && commissions.isNotEmpty)
          'commission_lines': commissions,
        if (savedDraft.containsKey('sale_type')) 'sale_type': savedDraft['sale_type'],
        if (savedDraft.containsKey('delivery_company')) 'delivery_company': savedDraft['delivery_company'],
        'document_claim': ?request['document_claim'],
        'expected_total_minor': sale.total,
        'expected_context': jsonObject(request['draft'])['expected_context'],
        if (savedDraft.containsKey('split_root_id'))
          'split_root_id': savedDraft['split_root_id'],
        if (savedDraft['posting_date'] != null)
          'posting_date': savedDraft['posting_date'],
        'payments': request['payments'],
        if (tip != 0) 'tip_minor': tip,
        if (rounding != 0) 'currency_rounding_minor': rounding,
        if (rounding != 0) 'currency_rounding_rule': request['currency_rounding_rule'],
      },
    );
    if ((request['checkout_customer_id'] != null &&
            receipt['customer_id'] != request['checkout_customer_id']) ||
        (receipt['tip_minor'] ?? 0) != tip ||
        (receipt['currency_rounding_minor'] ?? 0) != rounding ||
        (rounding != 0 && receipt['currency_rounding_rule'] != request['currency_rounding_rule'])) {
      throw const PosApiError(
        409,
        'BAD_SERVER_DATA',
        'The checkout acknowledgment does not match the saved settlement.',
      );
    }
    await database.saveSettlement(sale.id, receipt);
  }
}
