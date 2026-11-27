import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../printing/receipt_printer.dart';
import 'setting_services.dart';

class SettingController extends GetxController {
  SettingController(this.service);
  final SettingService service;
  final busy = false.obs;
  final error = RxnString();
  final printers = <Json>[].obs;
  final mappings = <String, List<ReceiptPrinterSettings>>{}.obs;
  int _generation = 0;
  Worker? _profileWatch;
  @override
  void onInit() {
    super.onInit();
    _profileWatch = ever(service.register.installation, (_) {
      _generation++;
      printers.clear();
      mappings.clear();
      error.value = null;
      busy.value = false;
    });
  }

  Future<void> load({bool refresh = false}) async {
    final generation = ++_generation;
    busy.value = true;
    error.value = null;
    try {
      if (refresh) await service.refresh();
      final saved = await service.assignments();
      if (generation != _generation || isClosed) return;
      printers.assignAll(service.printers);
      mappings.assignAll(saved);
      if (!service.register.context.containsKey('printers')) {
        error.value = 'printer_refresh_required';
      }
    } catch (failure) {
      if (generation == _generation) {
        error.value = failure is FormatException
            ? failure.message.toString()
            : 'printer_settings_failed';
      }
    } finally {
      if (generation == _generation) busy.value = false;
    }
  }

  Future<void> assign(
    String scope,
    String id,
    List<ReceiptPrinterSettings> devices,
  ) async {
    busy.value = true;
    try {
      await service.assign(scope, id, devices);
      await load();
    } catch (_) {
      error.value = 'printer_settings_failed';
    } finally {
      busy.value = false;
    }
  }

  @override
  void onClose() {
    _generation++;
    _profileWatch?.dispose();
    super.onClose();
  }
}
