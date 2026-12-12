import 'dart:async';

import 'package:get/get.dart';

import 'therapist_model.dart';
import 'therapist_service.dart';

part 'therapist_methods.dart';

class TherapistController extends GetxController {
  TherapistController(this.service);

  final TherapistService service;
  final filter = TherapistFilter.all.obs;
  final loading = false.obs;
  final failed = false.obs;
  final _board = Rxn<({TherapistScope scope, TherapistBoard data})>();
  Timer? _timer;
  Worker? _scopeWatcher;
  Worker? _billsWatcher;
  TherapistScope? _loadingScope;
  int _request = 0;

  TherapistBoard? get board {
    final result = _board.value;
    return result?.scope == service.scope ? result?.data : null;
  }

  @override
  void onClose() {
    stop();
    super.onClose();
  }
}
