import 'dart:async';

import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../../core/register_database.dart';
import '../../core/register_history_scope.dart';
import '../../core/register_operating.dart' show registerLocalDate;
import '../sales/sale/sale_history_entry.dart';
import '../sales/sale/sale_service.dart';

class SaleListService extends GetxService {
  SaleListService(this.sales, {this.historyBrowser = false});
  final bool historyBrowser;
  // Index rows have the fields needed to filter, total and sort; a visible
  // batch is hydrated with quantities and financial columns in one request.
  final _overview = <String, Json>{};
  bool get readingPages => _readingServer && historyBrowser;

  void loadVisible(Iterable<SaleHistoryEntry> entries) {
    if (_readingServer || _serverUnavailable || _overview.isEmpty || !_active) {
      return;
    }
    final ids = entries
        .where((e) => e.serverOnly && _overview.containsKey(e.id))
        .map((e) => e.id)
        .take(20)
        .toList();
    if (ids.isNotEmpty) unawaited(_loadServer(ids: ids));
  }

  final SaleService sales;
  final revision = 0.obs;
  final scopeVersion = 0.obs;
  bool _active = false;
  late final register = sales.register;
  Worker? _contextWorker;
  Worker? _saleWorker;
  Timer? _timer;
  StreamSubscription<RegisterHistory>? _watch;
  RegisterHistoryScope? _scope;
  (String?, (String, RegisterHistoryPeriod, String)?, bool, bool, String?)?
  _selection;
  Object _generation = Object();
  RegisterHistory? _local;
  List<Json> _server = const [];
  var _localUnavailable = false;
  var _serverUnavailable = false;
  Completer<void>? _localRead, _serverRead;
  bool get _readingServer => _serverRead != null;
  bool _hydratingRows = false;
  DateTime? _lastServerRead;

  void start() {
    if (_active) return;
    _active = true;
    _contextWorker = everAll([
      register.snapshot,
      register.operator,
      register.paired,
    ], (_) => _updateScope());
    _updateScope();
    _saleWorker = ever(register.saleRefreshRevision, (_) => unawaited(refresh()));
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      _updateScope();
      if (register.paired.value) unawaited(_loadPaired());
      final last = _lastServerRead;
      if (last == null ||
          (historySelection == null &&
              DateTime.now().difference(last).inSeconds >= 30)) {
        unawaited(_loadServer());
      }
    });
  }

  HistorySelection? historySelection;
  HistorySelection? get _readSelection {
    if (historySelection case final selected?) return selected;
    final end = _selection?.$5;
    if (end == null) return null;
    final start = DateTime.parse('${end}T00:00:00Z')
        .subtract(const Duration(days: 6))
        .toIso8601String()
        .substring(0, 10);
    return (dates: (from: start, to: end), shift: null, day: null);
  }

  void selectPeriod(HistorySelection? next) {
    if (sales.mobileOrderMode) return;
    if (historySelection == next) return;
    historySelection = next;
    _updateScope(force: true);
  }

  void _updateScope({bool force = false}) {
    if (!_active) return;
    final actor = register.operator.value?.id;
    final paired = register.paired.value;
    final orderOnly = sales.mobileOrderMode;
    RegisterHistoryScope? scope;
    String? archiveDate;
    if (register.snapshot.value != null && actor != null) {
      final context = register.context;
      final operating = register.operatingContext;
      scope = RegisterHistoryScope.fromContext(context, operating);
      if (scope == null && historyBrowser && !orderOnly) {
        final profileId = historyObject(context['profile'])['id'];
        if (profileId is String && operating['business_date'] is String) {
          scope = RegisterHistoryScope.archive(profileId);
          archiveDate = operating['business_date'] as String;
        }
      }
    }
    final selection = (actor, scope?.key, paired, orderOnly, archiveDate);
    if (!force && _selection == selection) return;
    if (_selection != selection) historySelection = null;
    unawaited(_watch?.cancel());
    _watch = null;
    _change(() {
      _selection = selection;
      _scope = scope;
      _generation = Object();
      if (!force) scopeVersion.value++;
      _local = null;
      _server = const [];
      _overview.clear();
      _localUnavailable = _serverUnavailable = false;
      _localRead = _serverRead = null;
      _hydratingRows = false;
      _lastServerRead = null;
    });
    if (scope == null) return;
    final generation = _generation;
    if (paired) {
      unawaited(_loadPaired());
    } else {
      _watch = register.database
          .watchSalesHistory(scope, selection: _readSelection)
          .listen(
            (data) {
              if (_current(generation)) {
                _change(() {
                  _local = data;
                  _localUnavailable = false;
                });
              }
            },
            onError: (Object _) {
              if (_current(generation)) {
                _change(() => _localUnavailable = true);
              }
            },
          );
    }
    unawaited(_loadServer());
  }

  bool _current(Object generation) =>
      _active && identical(_generation, generation);

  Future<void> _loadPaired() async {
    final scope = _scope;
    final actor = _selection?.$1;
    if (scope == null || actor == null) return;
    final running = _localRead;
    if (running != null) return running.future;
    final generation = _generation;
    final read = _localRead = Completer<void>();
    try {
      final range = _readSelection;
      final data = range == null
          ? await register.readSalesHistory(actor)
          : await register.readFilteredSalesHistory(actor, range);
      if (!_current(generation)) return;
      if (!scope.matches(data['history_scope']) ||
          (range != null &&
              historySelectionFrom(historyObject(data['history_filters'])) !=
                  range)) {
        _change(() {
          _local = null;
          _localUnavailable = true;
        });
        return;
      }
      _change(() {
        _local = RegisterHistory.fromJson(data);
        _localUnavailable = false;
      });
    } catch (error) {
      if (!_current(generation)) return;
      _change(() {
        _localUnavailable = true;
        if (error is PosApiError &&
            (error.status == 401 || error.status == 403)) {
          _local = null;
        } else if (_local == null ||
            (error is PosApiError && error.status == 404)) {
          _local = scope.period == RegisterHistoryPeriod.archive
              ? const RegisterHistory()
              : _legacyPairedSales(scope);
        }
      });
    } finally {
      if (_current(generation)) _localRead = null;
      read.complete();
    }
  }

  RegisterHistory _legacyPairedSales(RegisterHistoryScope scope) =>
      RegisterHistory(
        sales: [
          for (final (sale, job) in register.pending)
            if (sale.profileId == scope.profileId &&
                _salePeriod(sale, scope) == scope.id)
              (sale, job),
        ],
        held: register.heldBills
            .where((bill) => bill.profileId == scope.profileId)
            .toList(),
        reversalStatuses: {
          for (final (sale, job) in register.pending)
            if (sale.profileId == scope.profileId)
              ?sale.reversesSaleId: job.status,
        },
      );

  Object? _salePeriod(LocalSale sale, RegisterHistoryScope scope) {
    final field = scope.period.operatingField;
    final draft = historyObject(decodeHistoryObject(sale.request)['draft']);
    return historyObject(draft['expected_context'])[field] ??
        decodeHistoryObject(sale.settlement)[field];
  }

  Future<void> _loadServer({List<String>? ids}) async {
    final scope = _scope;
    final actor = _selection?.$1;
    if (scope == null || actor == null) return;
    final running = _serverRead;
    if (running != null) return running.future;
    final generation = _generation;
    final read = _serverRead = Completer<void>();
    _hydratingRows = ids != null;
    if (ids != null) revision.value++;
    if (ids == null) _lastServerRead = DateTime.now();
    final range = _readSelection;
    try {
      final rows = <Json>[];
      final overview = <String, Json>{};
      for (var page = 1; ; page++) {
        final reply = range == null && ids == null
            ? await register.readSalesHistory(actor, serverPage: page)
            : await register.readFilteredSalesHistory(
                actor,
                range,
                serverPage: page,
                ids: ids,
              );
        if (!_current(generation)) return;
        if (!scope.matches(reply['history_scope'])) {
          _change(() {
            _server = const [];
            _overview.clear();
            _serverUnavailable = true;
          });
          return;
        }
        if (range != null &&
            historySelectionFrom(historyObject(reply['history_filters'])) !=
                range) {
          throw const FormatException(
            'Store does not support historical filters',
          );
        }
        if (ids != null &&
            (reply['history_ids'] is! List ||
                (reply['history_ids'] as List).join(',') != ids.join(','))) {
          throw const FormatException('Store does not support history batches');
        }
        rows.addAll(jsonRows(reply['sales']));
        if (ids != null) break;
        if (historyBrowser && page == 1 && reply['history_overview'] is List) {
          for (final row in jsonRows(reply['history_overview'])) {
            overview[row['id'] as String] = {...row, 'history_summary': true};
          }
          break;
        }
        if (reply['has_more'] != true) break;
      }
      _change(() {
        if (ids == null) {
          final downloaded = {for (final row in rows) row['id']};
          for (final cached in _server) {
            final fresh = overview[cached['id']];
            if (fresh != null &&
                fresh['revision'] != null &&
                fresh['revision'] == cached['revision'] &&
                fresh['updated_at'] == cached['updated_at'] &&
                !downloaded.contains(cached['id'])) {
              rows.add({...cached, ...fresh}..remove('history_summary'));
            }
          }
          _server = rows;
          _overview
            ..clear()
            ..addAll(overview);
        } else {
          final wanted = ids.toSet();
          _server = [
            ..._server.where((row) => !wanted.contains(row['id'])),
            ...rows.where((row) => wanted.contains(row['id'])),
          ];
          for (final id in ids) {
            _overview.remove(id);
          }
        }
        for (final row in rows) {
          _overview.remove(row['id']);
        }
        _serverUnavailable = false;
      });
    } catch (error) {
      if (!_current(generation)) return;
      _change(() {
        _serverUnavailable = true;
        if (error is PosApiError &&
            (error.status == 401 || error.status == 403)) {
          _server = const [];
          _overview.clear();
        }
      });
    } finally {
      if (_current(generation)) {
        _serverRead = null;
        _hydratingRows = false;
        revision.value++;
      }
      read.complete();
    }
  }

  Future<void> refresh() async {
    if (!_active) return;
    // A visible-row fetch only updates a batch. Finish it before reloading the list.
    if (_hydratingRows) {
      final generation = _generation;
      await _serverRead?.future;
      if (!_current(generation)) return;
    }
    await Future.wait([
      if (register.paired.value) _loadPaired(),
      _loadServer(),
    ]);
  }

  RegisterHistoryScope? get scope => _scope;
  String? get operatorId => _selection?.$1;
  Object get generation => _generation;
  bool isCurrent(Object generation) => _current(generation);
  bool get partial => _localUnavailable || _serverUnavailable;
  bool get loading =>
      _scope != null &&
      rows.isEmpty &&
      ((_local == null && !_localUnavailable) || loadingServer);
  bool get loadingServer => _readingServer && _server.isEmpty && !partial;
  List<SaleHistoryEntry>? _cachedRows;
  bool isPendingOrder(SaleHistoryEntry entry) => const {
    SaleHistoryStatus.hold, SaleHistoryStatus.submitted, SaleHistoryStatus.billRequested,
  }.contains(entry.status);

  List<SaleHistoryEntry> get rows {
    final all = _allRows;
    return sales.mobileOrderMode ? all.where(isPendingOrder).toList() : all;
  }

  List<SaleHistoryEntry> get _allRows => _cachedRows ??= _scope == null
      ? []
      : buildSalesHistory(
          _local ?? const RegisterHistory(),
          [..._overview.values, ..._server],
          _scope!,
          storeOperations: register.storeOperations,
          businessDate: (time) => registerLocalDate(register.context, time),
        );
  Future<Json> loadDetail(SaleHistoryEntry entry, Object generation) async {
    if (sales.mobileOrderMode && !isPendingOrder(entry)) {
      throw const FormatException('device_mode_order_only');
    }
    final actor = operatorId;
    if (actor == null || !isCurrent(generation)) {
      throw StateError('Sales scope changed');
    }
    final detail = await register.readSalesHistory(actor, saleId: entry.id);
    if (!isCurrent(generation)) throw StateError('Sales scope changed');
    return detail;
  }

  void _change(void Function() action) {
    action();
    _cachedRows = null;
    revision.value++;
  }

  void stop() {
    _active = false;
    _generation = Object();
    _selection = null;
    _timer?.cancel();
    _timer = null;
    _contextWorker?.dispose();
    _contextWorker = null;
    _saleWorker?.dispose();
    _saleWorker = null;
    unawaited(_watch?.cancel());
    _watch = null;
  }

  @override
  void onClose() {
    stop();
    super.onClose();
  }
}
