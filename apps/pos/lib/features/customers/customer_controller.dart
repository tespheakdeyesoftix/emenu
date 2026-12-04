import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../../shared/detail_dialog.dart';
import 'customer_service.dart';
import 'widgets/add_customer_dialog_widget.dart';

class CustomerController extends GetxController {
  CustomerController(this.service);

  final CustomerService service;
  final search = TextEditingController();
  final term = ''.obs;
  final refreshing = false.obs;
  Worker? _profileUpdates;

  @override
  void onInit() {
    super.onInit();
    var profileId = service.register.installation.value?.profileId;
    _profileUpdates = ever(service.register.installation, (setup) {
      if (profileId == setup?.profileId) return;
      profileId = setup?.profileId;
      search.clear();
      term.value = '';
    });
  }

  List<Json> get customers => service.directory.search(term.value);

  Future<void> reload() async {
    if (refreshing.value) return;
    refreshing.value = true;
    try {
      await service.refresh();
    } finally {
      refreshing.value = false;
    }
  }

  Future<Json?> edit(
    BuildContext context, {
    Json? customer,
    Json? initial,
    bool directCloud = false,
  }) async {
    final editorService = directCloud
        ? CustomerService(service.register, directCloud: true)
        : service;
    if (customer == null && !editorService.canWrite) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('add_customer'.tr),
          content: Text((editorService.writeBlocker ?? 'READ_ONLY').tr),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('close'.tr),
            ),
          ],
        ),
      );
      return null;
    }
    return showResponsiveDialog<Json>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AddCustomerDialogWidget(
        service: editorService,
        customer: customer,
        initial: initial,
      ),
    );
  }

  @override
  void onClose() {
    _profileUpdates?.dispose();
    search.dispose();
    super.onClose();
  }
}
