part of 'sale_controller.dart';

extension SaleMethods on SaleController {
  Future<CartLine?> chooseOptions(
    BuildContext context,
    Json product,
    CartLine? initial,
  ) async {
    var line = initial;
    final open = product['is_open_product'] == true;
    final generation = service.billGeneration;
    final actor = service.operator.value?.id;
    final setup = service.installation.value;
    bool current() => !isClosed && generation == service.billGeneration &&
        actor == service.operator.value?.id && setup?.profileId == service.installation.value?.profileId;
    if (open) {
      if (!service.allowsAction('allow_change_product_price')) {
        service.message.value = 'PERMISSION_DENIED';
        return null;
      }
      if (setup == null) return null;
      if (service.paired.value && service.context['store_open_products'] != true) {
        service.message.value = 'OPEN_PRODUCT_UPGRADE_REQUIRED';
        return null;
      }
      final input = await showDialog<OpenProductSelection>(context: context,
        builder: (_) => OpenProductDialogWidget(database: service.database,
          businessId: setup.businessId, productId: product['id'] as String,
          currency: service.currency, initialName: initial?.openProductName,
          initialPrice: initial?.basePriceOverride, isCurrent: current),
      );
      if (!context.mounted || input == null || !current()) return null;
      line = (initial ?? CartLine(product)).withLineEdits({
        ...?initial?.lineEdits, 'product_name': input.name, 'base_price_override_minor': input.price,
      });
      if (jsonRows(product['portions']).isEmpty && jsonRows(product['modifier_groups']).isEmpty) return line;
    }
    final selected = await ProductOptionsDialog.open(
      context,
      product,
      service.currency,
      line,
    );
    if (!context.mounted || selected == null || !current()) return null;
    return open ? selected.withLineEdits(line!.lineEdits) : selected;
  }

  Future<void> addProduct(BuildContext context, Json product) async {
    if (!service.cartEditable) {
      if (service.billRequested && !service.busy.value &&
          !service.commandPending.value) {
        await _explainRequestedBill(context);
      }
      return;
    }
    final generation = service.billGeneration;
    if (service.missingRequiredTable &&
        !await assignRequiredSaleTable(context)) {
      return;
    }
    if (!context.mounted || generation != service.billGeneration) return;
    final line =
        product['is_open_product'] != true && jsonRows(product['portions']).isEmpty &&
            jsonRows(product['modifier_groups']).isEmpty
        ? CartLine(product)
        : await chooseOptions(context, product, null);
    if (!context.mounted ||
        line == null ||
        generation != service.billGeneration) {
      return;
    }
    final added = service.add(line);
    if (added == null) return;
    selectedLine.value = added;
    if (added.needsEmployee && screenSettings.autoAssignEmployee) {
      await assignEmployee(context, added);
    }
  }

  Future<void> _explainRequestedBill(
    BuildContext context, {
    String messageKey = 'requested_bill_edit_message',
  }) async {
    if (_requestedBillPromptOpen || isClosed) return;
    _requestedBillPromptOpen = true;
    final generation = service.billGeneration;
    final actor = service.operator.value?.id;
    final profile = service.installation.value?.profileId;
    try {
      final cancelPrint = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('requested_bill_edit_title'.tr),
          content: Text(messageKey.tr),
          actions: dialogActions([
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text('cancel'.tr),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text('cancel_print_bill'.tr),
            ),
          ]),
        ),
      );
      if (cancelPrint == true && context.mounted && !isClosed &&
          generation == service.billGeneration &&
          actor == service.operator.value?.id &&
          profile == service.installation.value?.profileId &&
          service.billRequested) {
        await cancelPrintBill(context);
      }
    } finally {
      _requestedBillPromptOpen = false;
    }
  }

  Future<void> pay(
    BuildContext context,
    int total, {
    VoidCallback? onCompleted,
  }) async {
    if (!await _validatePayment(context, total) || !context.mounted || isClosed) {
      return;
    }
    final generation = service.billGeneration;
    final operator = service.operator.value;
    final profileId = service.installation.value?.profileId;
    if (operator == null || profileId == null) return;
    final size = MediaQuery.sizeOf(context);
    final platform = Theme.of(context).platform;
    final phone = size.shortestSide < 600 &&
        (platform == TargetPlatform.android || platform == TargetPlatform.iOS);
    final fullScreen = size.width < 800 || phone;
    final checkout = PaymentDialog(
      fullScreen: fullScreen,
      total: total,
      currency: service.currency,
      rate: service.exchangeRate,
      types: service.quotePaymentTypes,
      defaultType: service.config['default_payment_type_id'] as String?,
      tipsEnabled: service.supportsSaleTips,
      currencyRoundingEnabled: service.currencyRoundingEnabled,
      receiptTemplates: PosReceiptSettings.templates(service.config),
      requestedTemplateName: service.requestedTemplateName,
      customer: service.selectedCustomer,
      customers: service.customerDirectory.customers,
      onPaymentPreviewChanged: (preview) {
        if (generation == service.billGeneration && operator.id == service.operator.value?.id && profileId == service.installation.value?.profileId) {
          service.customerDisplayPayment.value = preview;
        }
      },
    );
    try {
    final payment = fullScreen
        ? await Navigator.of(context, rootNavigator: true).push<PaymentSelection>(
            MaterialPageRoute<PaymentSelection>(builder: (_) => checkout),
          )
        : await showDialog<PaymentSelection>(
            context: context,
            builder: (_) => checkout,
          );
    if (!context.mounted ||
        payment == null ||
        generation != service.billGeneration ||
        operator.id != service.operator.value?.id ||
        profileId != service.installation.value?.profileId ||
        !await _validatePayment(context, total)) {
      return;
    }
    await service.checkout(
      payment.entries,
      assignedCustomerId: payment.assignedCustomerId,
      tip: payment.tip,
      printReceipt: payment.printReceipt,
      receiptTemplate: payment.receiptTemplate,
      onCompleted: onCompleted,
    );
    } finally {
      service.customerDisplayPayment.value = null;
    }
  }

  Future<void> quickPay(BuildContext context, {VoidCallback? onCompleted}) async {
    final total = service.cartPreviewTotal;
    if (!await _validatePayment(context, total) || !context.mounted || isClosed) {
      return;
    }
    final generation = service.billGeneration;
    final operatorId = service.operator.value?.id;
    final profileId = service.installation.value?.profileId;
    if (operatorId == null || profileId == null) return;

    try {
      final tender = _quickPayTender(total);
      final displayType = service.quotePaymentTypes.firstWhereOrNull((type) => type['id'] == tender?.id);
      if (tender != null && displayType?['kind'] == 'qr') {
        service.customerDisplayPayment.value = (id: tender.id, name: tender.name, kind: 'qr', currency: tender.currency, amount: tender.amount);
      }
      final amount = tender == null
          ? total.toMinorCurrency(service.currency)
          : tender.amount.toMinorCurrency(tender.currency);
      final rounding = tender == null
          ? 0
          : service.paymentRounding([
              {
                'payment_type_id': tender.id,
                'currency': tender.currency,
                'amount_minor': tender.amount,
              },
            ]);
      final templates = PosReceiptSettings.templates(service.config);
      var selected = preferredReceiptTemplate(
        templates,
        service.requestedTemplateName,
      );
      final printReceipt = await showDialog<bool>(
        context: context,
        builder: (_) => QuickPayDialog(
          amount: amount,
          method: tender?.name,
          rounding: rounding == 0 ? null : rounding.toMinorCurrency(service.currency),
          templates: templates,
          selected: selected,
          onTemplateChanged: (value) => selected = value,
        ),
      );
      if (!context.mounted ||
          isClosed ||
          printReceipt == null ||
          generation != service.billGeneration ||
          operatorId != service.operator.value?.id ||
          profileId != service.installation.value?.profileId ||
          !await _validatePayment(context, total)) {
        return;
      }
      if (_quickPayTender(total) != tender) {
        service.message.value = 'quick_pay_method_changed';
        return;
      }
      await service.checkout([
        if (tender != null)
          {
            'payment_type_id': tender.id,
            'currency': tender.currency,
            'amount_minor': tender.amount,
            'entry_type': 'tender',
          },
      ], closeSaleOnSuccess: true, printReceipt: printReceipt,
        receiptTemplate: templates.length > 1 && printReceipt ? selected.toJson() : null,
        onCompleted: onCompleted,
      );
    } on FormatException catch (error) {
      service.register.showError(error);
    } finally {
      service.customerDisplayPayment.value = null;
    }
  }

  ({String id, String name, String currency, int amount})? _quickPayTender(
    int total,
  ) {
    if (total == 0) return null;
    final id = service.config['default_payment_type_id'];
    final type = service.quotePaymentTypes.firstWhereOrNull(
      (type) => type['id'] == id,
    );
    final name = type?['name'];
    if (id is! String || id.isEmpty || type == null || name is! String) {
      throw const FormatException('quick_pay_default_required');
    }
    final currencies = paymentCurrencies(type)
        .where((currency) => currency == 'USD' || currency == 'KHR');
    final base = service.currency;
    final currency = currencies.contains(base) ? base : currencies.firstOrNull;
    if (currency == null) {
      throw const FormatException('quick_pay_default_required');
    }
    var amount = total;
    var baseAmount = total;
    if (currency != base) {
      try {
        amount = primaryToSecondary(total, base, service.exchangeRate);
        baseAmount = secondaryToPrimary(amount, base, service.exchangeRate);
      } on FormatException {
        throw const FormatException('quick_pay_amount_unavailable');
      }
    }
    if (amount <= 0 || amount > maxPosAmount ||
        (baseAmount != total && (!service.currencyRoundingEnabled || type['kind'] != 'cash'))) {
      throw const FormatException('quick_pay_amount_unavailable');
    }
    return (id: id, name: name, currency: currency, amount: amount);
  }

  Future<void> _promptOperatingSetup(BuildContext context) async {
    if (!context.mounted || isClosed || _confirmingOperatingSetup) return;
    final open = onOpenOperatingSetup;
    if (open == null) {
      service.message.value = service.requiresCashierShift
          ? 'CASHIER_SHIFT_REQUIRED'
          : 'WORKING_DAY_REQUIRED';
      return;
    }
    _confirmingOperatingSetup = true;
    try {
      await open(context);
    } finally {
      _confirmingOperatingSetup = false;
    }
  }

  Future<bool> _validatePayment(BuildContext context, int total) async {
    if (service.cart.isEmpty || service.busy.value) return false;
    final blocker = service.paymentBlocker;
    if (blocker != null) {
      if (blocker == 'WORKING_DAY_REQUIRED' || blocker == 'CASHIER_SHIFT_REQUIRED') {
        await _promptOperatingSetup(context);
      } else {
        service.message.value = blocker;
      }
      return false;
    }
    if (total != service.cartTotal) {
      service.message.value = 'PRICE_CHANGED';
      return false;
    }
    if (service.cart.where((line) => line.needsEmployee).firstOrNull
        case final line?) {
      selectedLine.value = line;
      await assignEmployee(context, line, requiredForPayment: true);
      return false;
    }
    if (total > 0 && service.quotePaymentTypes.isEmpty) {
      service.message.value = 'PAYMENT_TYPE_REQUIRED';
      return false;
    }
    return true;
  }

  Future<bool> submitOrder(
    BuildContext context, {
    bool startNew = false,
  }) async {
    final alreadyRequested = startNew && service.billRequested;
    final canSubmit = startNew ? service.canSubmitAndNew : service.canStartSubmit;
    if (_confirmingSubmit || (!alreadyRequested && !canSubmit)) return false;
    final generation = service.billGeneration;
    _confirmingSubmit = true;
    try {
      if (!alreadyRequested && service.register.needsOperatingSetup) {
        await _promptOperatingSetup(context);
        return false;
      }
      if (!alreadyRequested &&
          service.screenSettings.value.confirmSubmitOrder &&
          !await app.onConfirm('cart_submit_confirm'.tr)) {
        return false;
      }
      if (!context.mounted ||
          isClosed ||
          generation != service.billGeneration) {
        return false;
      }
      if (!alreadyRequested && service.register.needsOperatingSetup) {
        await _promptOperatingSetup(context);
        return false;
      }
      final started = alreadyRequested
          ? await service.startNewAfterRequestedBill()
          : await service.submitOrder(startNew: startNew);
      if (!started || isClosed) return false;
      selectedLine.value = null;
      if (!context.mounted) return false;
      if (!startNew || !service.promptGuestCover) return true;

      final table = service.selectedTable;
      if (table == null) return true;
      final newBill = service.billGeneration;
      final cover = await inputGuestCover(context, table, null);
      if (!context.mounted ||
          isClosed ||
          newBill != service.billGeneration ||
          service.tableId.value != table['id']) {
        return false;
      }
      if (cover != null) service.setGuestCover(cover);
      return true;
    } finally {
      _confirmingSubmit = false;
    }
  }

  Future<void> discardDraft(BuildContext context) async {
    if (await confirmDiscard(context, 'discard_draft') && context.mounted) {
      await service.discardCart();
      selectedLine.value = null;
    }
  }

  Future<void> onCartAction(
    BuildContext context,
    CartLine line,
    CartAction action,
  ) async {
    if (!service.cartEditable || !service.cart.contains(line)) return;
    switch (action) {
      case CartAction.edit:
        final product = service.cartCatalogProduct(line);
        if (product == null) return;
        final next = await chooseOptions(context, product, line);
        if (context.mounted && next != null) {
          replaceLine(line, service.withOptions(line, next));
        }
      case CartAction.free:
        if (!service.allowsAction('allow_free_item')) {
          service.message.value = 'PERMISSION_DENIED';
          return;
        }
        if (line.isFree) {
          replaceLine(line, service.restorePrice(line));
        } else {
          await markItemFree(context, line);
        }
      case CartAction.note:
        await editItemNote(context, line);
      case CartAction.delete:
        await deleteLine(context, line);
      case CartAction.discount:
        if (!service.allowsAction('allow_discount_on_item')) {
          service.message.value = 'PERMISSION_DENIED';
          return;
        }
        if (line.hasDiscount) {
          replaceLine(line, line.withDiscount());
        } else {
          await editDiscount(context, line);
        }
    }
  }

  Future<void> assignEmployee(
    BuildContext context,
    CartLine line, {
    bool requiredForPayment = false,
  }) async {
    if (!service.canEditEmployeeAssignments || !service.cart.contains(line)) {
      return;
    }
    final register = service.register;
    final cached = cachedEmployeeAssignment(service.context, register.currentTime);
    final actor = service.operator.value?.id;
    final installation = service.installation.value;
    final profile = installation?.profileId;
    final supportsTherapists = registerSupportsTherapists(service.context);
    final localTherapists = service.storeOperations && supportsTherapists;
    final remote = actor != null && profile != null && service.online.value && !localTherapists;
    if (cached == null && !remote) {
      service.message.value = 'EMPLOYEE_DIRECTORY_UNAVAILABLE';
      return;
    }
    final generation = service.billGeneration;
    final bill = service.activeBillId;
    final lineKey = line.order['line_key'] as String?;
    final directory = cached ?? <String, dynamic>{};
    final unavailable = <String>{
      for (final other in service.cart)
        if (!identical(other, line) && !other.voided)
          for (final row in other.commissions ?? const <EmployeeCommission>[])
            row.employeeId,
      for (final held in service.heldBills)
        if (held.id != bill)
          for (final other in jsonRows(jsonObjectFromString(held.payload)['lines']))
            if (other['status'] != 'void')
              for (final row in jsonRows(other['commissions']))
                if (row['employee_id'] case final String id) id,
    };
    Future<T> read<T>(Future<T> Function(String) request) => register.access
        .withSession(register.api, actor!, request, profileId: profile);

    Future<Json>? board;
    Future<Json> readBoard() => board ??= remote
        ? read((token) => register.api.request(ApiEndpoint.therapists, token: token))
        : register.readLocalTherapists();

    Future<Map<String, Json>> dailyTotals() async {
      if (!localTherapists && !remote) return {};
      final data = await readBoard();
      if (data['branch_id'] != installation?.branchId) return {};
      return {
        for (final row in jsonRows(data['therapists']))
          if (row['id'] case final String id) id: row,
      };
    }

    Future<Json> localDirectory() async {
      try {
        final data = await readBoard();
        return {
          ...directory,
          'unavailable_employee_ids': [
            for (final employee in jsonRows(data['therapists']))
              if (jsonRows(employee['assignments']).any((assignment) =>
                  assignment['sale_id'] != bill || assignment['line_key'] != lineKey))
                employee['id'],
          ],
        };
      } on PosApiError {
        return directory;
      } on FormatException {
        return directory;
      }
    }

    final assigned = await showResponsiveDialog<List<EmployeeCommission>>(
      context: context,
      builder: (_) => AssignEmployeeDialog(
        line: line,
        productLanguage: screenSettings.languageCode(
          Get.locale?.languageCode ?? 'km',
        ),
        showProductImage: screenSettings.showProductImages,
        directory: directory,
        loadDailyTotals: supportsTherapists && actor != null && profile != null
            ? dailyTotals
            : null,
        refreshDirectory: localTherapists ? localDirectory : remote
            ? () => read((token) => register.api.request(
                ApiEndpoint.employeeAssignments,
                token: token,
                query: {
                  if (bill != null && lineKey != null) ...{
                    'sale_id': bill,
                    'line_key': lineKey,
                  },
                },
              ))
            : null,
        loadPhoto: (id) async => employeeAssignmentPhoto(id),
        unavailableEmployeeIds: unavailable,
        currency: service.currency,
        exchangeRate: service.exchangeRate,
        initial: line.commissions ?? const [],
        requiredForPayment: requiredForPayment,
      ),
    );
    if (context.mounted && !isClosed && assigned != null &&
        actor == service.operator.value?.id && generation == service.billGeneration) {
      saveEmployeeAssignments(line, assigned);
    }
  }

  Future<Uint8List?>? employeeAssignmentPhoto(String id) {
    final setup = service.installation.value;
    final actor = service.operator.value;
    if (setup == null || actor == null) return null;
    final key = (setup.apiOrigin, setup.profileId, actor.id, id);
    final cached = _employeePhotos[key];
    if (cached != null || !service.online.value) return cached;
    if (_employeePhotos.length >= 60) {
      _employeePhotos.remove(_employeePhotos.keys.first);
    }
    final register = service.register;
    return _employeePhotos[key] = () async {
      try {
        return await register.access.withSession(
          register.api,
          actor.id,
          (token) => register.api.assignmentEmployeePhoto(token, id),
          profileId: setup.profileId,
        );
      } on PosApiError catch (error) {
        if (error.status == 0) _employeePhotos.remove(key);
        return null;
      }
    }();
  }

  void saveEmployeeAssignments(CartLine original, List<EmployeeCommission> assignments) {
    final updated = service.replaceEmployeeAssignments(original, assignments);
    if (updated != null && identical(selectedLine.value, original)) {
      selectedLine.value = updated;
    }
  }

  Future<void> editItemNote(BuildContext context, CartLine line) async {
    if (!service.supportsCartLineEdits || line.voided) return;
    try {
      await NoteDialogWidget.edit(
        context,
        database: service.database,
        noteKey: line.product['id'] as String,
        title: 'cart_note'.tr,
        initial: line.note,
        apply: (note) {
          if (!service.supportsCartLineEdits ||
              !service.cartEditable ||
              !service.cart.contains(line)) {
            return false;
          }
          final next = line.withLineEdits({...line.lineEdits, 'note': note});
          replaceLine(line, next);
          return service.cart.contains(next);
        },
      );
    } catch (error) {
      service.register.showError(error);
    }
  }

  Future<void> editSaleNote(BuildContext context) async {
    if (!service.cartEditable || !service.supportsSaleNotes) return;
    final generation = service.billGeneration;
    final profileId = jsonObject(service.context['profile'])['id'];
    try {
      await NoteDialogWidget.edit(
        context,
        database: service.database,
        noteKey: 'sale:$profileId',
        title: 'sale_note'.tr,
        initial: service.saleNote.value,
        apply: (note) =>
            generation == service.billGeneration && service.setSaleNote(note),
      );
    } catch (error) {
      service.register.showError(error);
    }
  }

  Future<void> cancelPrintBill(BuildContext context) async {
    if (!service.checkCancelPrintBill()) return;
    final generation = service.billGeneration;
    final profileId = service.installation.value?.profileId;
    if (profileId == null) return;
    try {
      await NoteDialogWidget.edit(
        context,
        database: service.database,
        noteKey: 'cancel_print_bill:$profileId',
        title: 'cancel_print_bill'.tr,
        initial: null,
        requireReason: true,
        apply: (reason) async {
          if (isClosed ||
              generation != service.billGeneration ||
              profileId != service.installation.value?.profileId) {
            return false;
          }
          return service.cancelPrintBill(reason);
        },
      );
    } catch (error) {
      service.register.showError(error);
    }
  }

  Future<void> voidActiveBill(BuildContext context) async {
    final bill = service.activeHeldBill;
    if (bill == null) return;
    final generation = service.billGeneration;
    final voided = await confirmVoidBill(
      context,
      service: service,
      bill: bill,
      isCurrent: () => !isClosed && generation == service.billGeneration,
    );
    if (voided && !isClosed) selectedLine.value = null;
  }

  Future<void> splitBill(BuildContext context) async {
    final source = service.activeHeldBill;
    if (!service.canOpenBillSplit || source == null) return;
    if (!service.supportsBillSplit) {
      service.message.value = 'SERVER_UPGRADE_REQUIRED';
      return;
    }
    final saved = jsonObjectFromString(source.payload);
    if (service.hasUnsavedBillChanges || !CartLine.billItemsSubmitted(saved)) {
      service.message.value = 'SPLIT_SUBMIT_REQUIRED';
      return;
    }
    await _editBillSplit(context, source, offerGroupReview: true);
  }

  Future<bool> _editBillSplit(
    BuildContext context,
    HeldBill source, {
    bool offerGroupReview = false,
  }) async {
    final saved = jsonObjectFromString(source.payload);
    if (saved['status'] == 'bill_requested') {
      service.message.value = 'BILL_REQUESTED';
      return false;
    }
    if (service.hasUnsavedBillChanges || !CartLine.billItemsSubmitted(saved)) {
      service.message.value = 'SPLIT_SUBMIT_REQUIRED';
      return false;
    }
    final groupId = saved['split_root_id'] as String?;
    final editable = <HeldBill>[];
    final readOnly = <HeldBill>[];
    if (source.tableId != null) {
      for (final candidate in service.heldBills) {
        if (candidate.id == source.id ||
            candidate.profileId != source.profileId ||
            candidate.tableId != source.tableId)
          continue;
        final data = jsonObjectFromString(candidate.payload);
        if (service.supportsTableBillSplit &&
            editable.length < maxSplitBills - 1 &&
            candidate.workingDayId == source.workingDayId &&
            data['status'] == 'submitted' &&
            jsonRows(data['lines']).isNotEmpty &&
            CartLine.billItemsSubmitted(data) &&
            compatibleTableSplitBills(saved, data)) {
          editable.add(candidate);
        } else {
          readOnly.add(candidate);
        }
      }
    }
    final tableBills = editable.isEmpty ? <HeldBill>[] : [source, ...editable];
    if (groupId != null &&
        tableBills.isEmpty &&
        !service.supportsRepeatBillSplit) {
      service.message.value = 'SERVER_UPGRADE_REQUIRED';
      return false;
    }
    final lines = CartLine.billLines(saved);
    if (lines.isEmpty) return false;
    final generation = service.billGeneration;
    final quote = jsonObject(saved['quote_context']);
    final config = jsonObject(jsonObject(quote['profile'])['config']);
    var reviewGroup = false;
    var requestBill = false;
    final quantities = await showDialog<List<List<int>>>(
      context: context,
      fullscreenDialog: true,
      useSafeArea: false,
      builder: (dialogContext) => SplitBillDialogWidget(
        lines: lines,
        config: config,
        discount: readBillDiscount(saved['bill_discount']),
        currency: service.currency,
        originalTotal: saved['total_minor'] as int,
        isRepeatSplit: groupId != null,
        tableBills: tableBills,
        readOnlyBills: readOnly,
        onRequestBill: service.canRequestSplitBills
            ? () => requestBill = true
            : null,
        onReviewGroup: offerGroupReview && groupId != null
            ? () {
                reviewGroup = true;
                Navigator.pop(dialogContext);
              }
            : null,
        guestCover: saved['guest_cover'] as int?,
        table: saved['table_label'] as String?,
        customer: saved['customer_name'] as String?,
      ),
    );
    if (!context.mounted || isClosed || service.billGeneration != generation) {
      return false;
    }
    if (reviewGroup && groupId != null) {
      await _manageSplitBills(context, groupId);
      return false;
    }
    if (quantities == null) return false;
    if (requestBill && tableBills.isEmpty && quantities.length == 1) {
      return service.printBill();
    }
    final savedSplit = await service.applyBillSplit(
      source,
      quantities: quantities,
      tableBills: tableBills,
      requestBill: requestBill,
    );
    if (savedSplit && !isClosed) selectedLine.value = null;
    return savedSplit;
  }

  Future<void> _manageSplitBills(BuildContext context, String rootId) async {
    while (!isClosed) {
      if (!context.mounted) return;
      final generation = service.billGeneration;
      final source = service.activeHeldBill;
      if (source == null || service.hasUnsavedBillChanges) return;
      final bills = service.splitGroup(rootId);
      final root = bills.where((bill) => bill.id == rootId).firstOrNull;
      final manifest = root == null
          ? <Json>[]
          : jsonRows(jsonObjectFromString(root.payload)['split_manifest']);
      final canRestore =
          manifest.length > 1 &&
          manifest.length == bills.length &&
          manifest.every(
            (part) => bills.any(
              (bill) =>
                  bill.id == part['id'] && bill.revision == part['revision'],
            ),
          );
      final choice = await showDialog<SplitGroupChoice>(
        context: context,
        fullscreenDialog: true,
        useSafeArea: false,
        builder: (_) => SplitBillGroupDialogWidget(
          bills: bills,
          activeBillId: source.id,
          canRestore: canRestore,
          canSplitAgain: service.supportsRepeatBillSplit,
          currency: service.currency,
        ),
      );
      if (choice == null ||
          !context.mounted ||
          isClosed ||
          service.billGeneration != generation ||
          service.hasUnsavedBillChanges) {
        return;
      }
      if (choice.action == SplitGroupAction.restore) {
        if (await app.onConfirm('split_restore_confirm'.tr) &&
            context.mounted &&
            !isClosed &&
            service.billGeneration == generation &&
            await service.applyBillSplit(source) &&
            !isClosed) {
          selectedLine.value = null;
        }
        return;
      }
      final target = service
          .splitGroup(rootId)
          .where((bill) => bill.id == choice.billId)
          .firstOrNull;
      if (target == null) {
        service.message.value = 'BILL_CHANGED';
        return;
      }
      if (target.id != source.id) {
        if (!await service.discardCart() || isClosed || !context.mounted)
          return;
        selectedLine.value = null;
        service.resumeBill(target);
      }
      if (choice.action == SplitGroupAction.open) return;
      if (!context.mounted || service.activeHeldBill != target) return;
      await _editBillSplit(context, target);
      if (service.activeBillId != target.id) return;
    }
  }

  Future<void> markItemFree(BuildContext context, CartLine line) async {
    if (!service.supportsFreeItemReasons || line.voided) return;
    if (!service.checkProductEdit(line, CartProductEdit.free)) return;
    try {
      final reasons = await service.database.freeItemReasons();
      if (!context.mounted ||
          !service.cartEditable ||
          !service.cart.contains(line)) {
        return;
      }
      if (!service.checkProductEdit(line, CartProductEdit.free)) return;
      final choice = await showDialog<FreeItem>(
        context: context,
        builder: (_) => FreeItemDialog(
          quantity: line.quantity,
          reasons: reasons,
          forgetReason: service.database.forgetFreeItemReason,
        ),
      );
      if (choice == null || !context.mounted) return;
      final free = await service.markItemFree(
        line,
        choice.quantity,
        choice.reason.text,
        remember: choice.reason.remember,
      );
      if (free != null && !isClosed && service.cart.contains(free)) {
        selectedLine.value = free;
      }
    } catch (error) {
      service.register.showError(error);
    }
  }

  Future<void> editPrice(BuildContext context, CartLine line) async {
    bool editable() =>
        service.cartEditable &&
        service.cart.contains(line) &&
        service.supportsCartLineEdits &&
        !line.voided &&
        !line.isFree;
    if (!editable() || !service.checkProductEdit(line, CartProductEdit.price)) {
      return;
    }
    final currency = service.currency;
    const key = 'base_price_override_minor';
    try {
      final reasons = await service.database.priceReasons();
      if (!context.mounted || !editable()) return;
      final change = await showDialog<PriceChange>(
        context: context,
        builder: (_) => ChangePriceDialog(
          line: line,
          currency: currency,
          reasons: reasons,
          forgetReason: service.database.forgetPriceReason,
          validAmount: (amount) => service.validLineAmount(
            line,
            key,
            amountInputValue(amount, currency),
          ),
        ),
      );
      if (change == null || !context.mounted || !editable()) return;
      if (!service.checkProductEdit(line, CartProductEdit.price)) return;
      final override = change.amount == line.catalogBase ? null : change.amount;
      if (line.basePriceOverride == override) return;
      final next = line.withLineEdits({
        ...line.lineEdits,
        key: override,
        'price_change_reason': change.reason,
      });
      replaceLine(line, next);
      if (change.remember && service.cart.contains(next)) {
        await service.database.rememberPriceReason(change.reason);
      }
    } catch (error) {
      service.register.showError(error);
    }
  }

  Future<void> editBillDiscount(BuildContext context) async {
    if (!service.canEditBillDiscount) return;
    if (!service.allowsAction('allow_discount_on_bill')) {
      service.message.value = 'PERMISSION_DENIED';
      return;
    }
    final generation = service.billGeneration;
    bool current() =>
        context.mounted &&
        !isClosed &&
        service.billGeneration == generation &&
        service.canEditBillDiscount;
    try {
      final reasons = await service.database.discountReasons();
      if (!context.mounted || !current()) return;
      final result = await showDialog<ItemDiscount>(
        context: context,
        builder: (_) => ItemDiscountDialog(
          titleKey: 'cart_bill_discount',
          currency: service.currency,
          subtotal: service.billDiscountBase,
          reasons: reasons,
          forgetReason: service.database.forgetDiscountReason,
          initial: service.billDiscount,
        ),
      );
      if (result == null || !current()) return;
      final applied = service.setBillDiscount(
        result.amount == 0 && result.bps == null
            ? null
            : (
                amount: result.bps == null ? result.amount : null,
                bps: result.bps,
                note: result.reason.text,
              ),
      );
      if (applied && result.reason.remember) {
        await service.database.rememberDiscountReason(result.reason.text);
      }
    } catch (error) {
      service.register.showError(error);
    }
  }

  Future<void> editDiscount(BuildContext context, CartLine line) async {
    bool editable() =>
        service.cartEditable &&
        service.cart.contains(line) &&
        service.supportsItemDiscountDetails &&
        !line.voided &&
        !line.isFree &&
        !line.hasDiscount;
    if (!editable() ||
        !service.checkProductEdit(line, CartProductEdit.discount)) {
      return;
    }
    try {
      final reasons = await service.database.discountReasons();
      if (!context.mounted || !editable()) return;
      final subtotal = service.totalOf(line).subtotal;
      if (subtotal == 0) {
        service.message.value = 'INVALID_LINE_EDIT';
        return;
      }
      final discount = await showDialog<ItemDiscount>(
        context: context,
        builder: (_) => ItemDiscountDialog(
          currency: service.currency,
          subtotal: subtotal,
          reasons: reasons,
          forgetReason: service.database.forgetDiscountReason,
        ),
      );
      if (!context.mounted ||
          discount == null ||
          !editable() ||
          !service.checkProductEdit(line, CartProductEdit.discount)) {
        return;
      }
      final next = line.withDiscount(
        amount: discount.amount,
        bps: discount.bps,
        note: discount.reason.text,
      );
      replaceLine(line, next);
      if (discount.reason.remember && service.cart.contains(next)) {
        await service.database.rememberDiscountReason(discount.reason.text);
      }
    } catch (error) {
      service.register.showError(error);
    }
  }

  Future<void> editQuantity(BuildContext context, CartLine line) async {
    if (!line.canEditQuantity || !service.cartEditable) return;
    final value = await app.input_number(
      title: 'cart_qty'.tr,
      useDeviceKeyboardOnMobile: true,
      value: line.quantity,
      isFloat: true,
      decimalPlaces: 3,
      min: 0.001,
      max: 999,
    );
    if (value != null && context.mounted && service.cartEditable) {
      replaceLine(line, line.withQuantity(normalizedQuantity(value)));
    }
  }

  Future<void> deleteLine(BuildContext context, CartLine line) async {
    final index = service.cart.indexOf(line);
    if (!service.cartEditable || line.voided || index < 0) return;
    if (!line.submitted) {
      service.quantity(index, 0);
      if (identical(selectedLine.value, line)) selectedLine.value = null;
      return;
    }

    final List<String> reasons;
    try {
      reasons = await service.database.deletionReasons();
    } catch (error) {
      service.register.showError(error);
      return;
    }
    if (!context.mounted || !service.cart.contains(line)) return;
    final deletion = await showDialog<ItemDeletion>(
      context: context,
      builder: (_) => DeleteCartItemDialog(
        line: line,
        reasons: reasons,
        database: service.database,
      ),
    );
    if (deletion != null && context.mounted) {
      final remaining = await service.deleteQuantity(
        line,
        deletion.quantity,
        deletion.reason,
        deletion.remember,
      );
      if (!isClosed &&
          identical(selectedLine.value, line) &&
          !service.cart.contains(line))
        selectedLine.value = remaining;
    }
  }
}
