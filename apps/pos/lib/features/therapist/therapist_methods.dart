part of 'therapist_controller.dart';

extension TherapistMethods on TherapistController {
  void start() {
    stop();
    filter.value = TherapistFilter.all;
    var scope = service.scope;
    _scopeWatcher = ever(service.register.snapshot, (_) {
      final next = service.scope;
      if (next == scope) return;
      scope = next;
      unawaited(loadBoard());
    });
    _billsWatcher = ever(service.register.heldBills, (_) {
      if (service.scope?.storeOperations == true ||
          !service.register.online.value) {
        unawaited(loadBoard());
      }
    });
    unawaited(loadBoard());
    _timer = Timer.periodic(
      Duration(seconds: scope?.storeOperations == true ? 5 : 30),
      (_) => unawaited(loadBoard()),
    );
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _scopeWatcher?.dispose();
    _scopeWatcher = null;
    _billsWatcher?.dispose();
    _billsWatcher = null;
    _request++;
    _loadingScope = null;
  }

  Future<void> loadBoard({bool force = false}) async {
    final scope = service.scope;
    if (scope == null) {
      failed.value = true;
      loading.value = false;
      return;
    }
    if (!force && _loadingScope == scope) return;
    final request = ++_request;
    _loadingScope = scope;
    loading.value = true;
    try {
      final data = await service.read(scope);
      if (request == _request && !isClosed && scope == service.scope) {
        _board.value = (scope: scope, data: data);
        failed.value = false;
      }
    } catch (_) {
      if (request == _request && !isClosed && scope == service.scope) {
        failed.value = true;
      }
    } finally {
      if (request == _request && !isClosed) {
        _loadingScope = null;
        loading.value = false;
      }
    }
  }
}
