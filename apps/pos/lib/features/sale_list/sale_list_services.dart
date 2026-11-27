import 'dart:async';

import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../../core/register_database.dart';
import '../../core/register_history_scope.dart';
import '../../core/register_operating.dart' show registerLocalDate;
import '../sales/sale/sale_history_entry.dart';
import '../sales/sale/sale_service.dart';

class SaleListService extends GetxService {
  SaleListService(this.sales);
  final SaleService sales;
  final revision = 0.obs;
  final scopeVersion = 0.obs;
  bool _active = false;
  late final register = sales.register;
  Worker? _contextWorker;
  Timer? _timer;
  StreamSubscription<RegisterHistory>? _watch;
  RegisterHistoryScope? _scope;
  (String?, (String, RegisterHistoryPeriod, String)?, bool)? _selection;
  Object _generation = Object();
  RegisterHistory? _local;
  List<Json> _server = const [];
  var _localUnavailable = false;
  var _serverUnavailable = false;
  var _readingLocal = false;
  var _readingServer = false;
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
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      _updateScope();
      if (register.paired.value) unawaited(_loadPaired());
      final last = _lastServerRead;
      if (last == null || DateTime.now().difference(last).inSeconds >= 30) {
        unawaited(_loadServer());
      }
    });
  }

  void _updateScope() {
    if (!_active) return;
    final actor = register.operator.value?.id;
    final paired = register.paired.value;
    final scope = register.snapshot.value == null || actor == null
        ? null
        : RegisterHistoryScope.fromContext(
            register.context,
            register.operatingContext,
          );
    final selection = (actor, scope?.key, paired);
    if (_selection == selection) return;
    unawaited(_watch?.cancel());
    _watch = null;
    _change(() {
      _selection = selection;
      _scope = scope;
      _generation = Object();
      scopeVersion.value++;
      _local = null;
      _server = const [];
      _localUnavailable = _serverUnavailable = false;
      _readingLocal = _readingServer = false;
      _lastServerRead = null;
    });
    if (scope == null) return;
    final generation = _generation;
    if (paired) {
      unawaited(_loadPaired());
    } else {
      _watch = register.database
          .watchSalesHistory(scope)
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
    if (scope == null || actor == null || _readingLocal) return;
    final generation = _generation;
    _readingLocal = true;
    try {
      final data = await register.readSalesHistory(actor);
      if (!_current(generation)) return;
      if (!scope.matches(data['history_scope'])) {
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
          _local = _legacyPairedSales(scope);
        }
      });
    } finally {
      if (_current(generation)) _readingLocal = false;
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

  Future<void> _loadServer() async {
    final scope = _scope;
    final actor = _selection?.$1;
    if (scope == null || actor == null || _readingServer) return;
    final generation = _generation;
    _readingServer = true;
    _lastServerRead = DateTime.now();
    try {
      final rows = <Json>[];
      for (var page = 1; ; page++) {
        final reply = await register.readSalesHistory(actor, serverPage: page);
        if (!_current(generation)) return;
        if (!scope.matches(reply['history_scope'])) {
          _change(() {
            _server = const [];
            _serverUnavailable = true;
          });
          return;
        }
        rows.addAll(jsonRows(reply['sales']));
        if (reply['has_more'] != true) break;
      }
      _change(() {
        _server = rows;
        _serverUnavailable = false;
      });
    } catch (error) {
      if (!_current(generation)) return;
      _change(() {
        _serverUnavailable = true;
        if (error is PosApiError &&
            (error.status == 401 || error.status == 403)) {
          _server = const [];
        }
      });
    } finally {
      if (_current(generation)) _readingServer = false;
    }
  }

  void refresh() {
    if (!_active) return;
    if (register.paired.value) unawaited(_loadPaired());
    unawaited(_loadServer());
  }

  RegisterHistoryScope? get scope => _scope;
  String? get operatorId => _selection?.$1;
  Object get generation => _generation;
  bool isCurrent(Object generation) => _current(generation);
  bool get partial => _localUnavailable || _serverUnavailable;
  bool get loading => _local == null && !_localUnavailable && rows.isEmpty;
  bool get loadingServer => _readingServer && _server.isEmpty && !partial;
  List<SaleHistoryEntry> get rows => _scope == null
      ? []
      : buildSalesHistory(
          _local ?? const RegisterHistory(),
          _server,
          _scope!,
          storeOperations: register.storeOperations,
          businessDate: (time) => registerLocalDate(register.context, time),
        );
  Future<Json> loadDetail(SaleHistoryEntry entry, Object generation) async {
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
    unawaited(_watch?.cancel());
    _watch = null;
  }

  @override
  void onClose() {
    stop();
    super.onClose();
  }
}
