import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/register_database.dart';
import '../../../../shared/note_dialog_widget.dart';
import '../sale_service.dart';

Future<bool> confirmVoidBill(
  BuildContext context, {
  required SaleService service,
  required HeldBill bill,
  required bool Function() isCurrent,
}) async {
  final operatorId = service.operator.value?.id;
  final profileId = bill.profileId;
  if (!service.canVoidBills ||
      !isCurrent() ||
      service.installation.value?.profileId != profileId) {
    return false;
  }

  var voided = false;
  try {
    await NoteDialogWidget.edit(
      context,
      database: service.database,
      noteKey: 'void_bill:$profileId',
      title: 'sale_void_bill'.tr,
      initial: null,
      requireReason: true,
      apply: (reason) async {
        if (!isCurrent() ||
            service.operator.value?.id != operatorId ||
            service.installation.value?.profileId != profileId) {
          return false;
        }
        voided = await service.discardBill(bill, reason: reason);
        return voided;
      },
    );
  } catch (error) {
    service.register.showError(error);
  }
  return voided;
}
