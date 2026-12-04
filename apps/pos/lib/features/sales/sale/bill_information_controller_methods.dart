part of '../sale_controller.dart';

extension BillInformationMethods on SaleController {
  Future<void> changeSaleType(BuildContext context) async {
    if (!service.cartEditable) return;
    final generation = service.billGeneration;
    bool isCurrent() =>
        context.mounted &&
        !isClosed &&
        generation == service.billGeneration &&
        service.cartEditable;
    final code = await showDialog<String>(
      context: context,
      builder: (_) => Obx(() {
        final saleTypes = service.saleTypes;
        final dineIn = saleTypes.businessType('dine_in');
        final tablesDisabled = service.tableMode == 'disabled';
        return ChangeSaleTypeDialogWidget(
          types: saleTypes.types,
          selected: service.saleType,
          tablesDisabled: tablesDisabled,
          unavailableDineIn: !tablesDisabled && !saleTypes.allows('dine_in')
              ? (
                  name: dineIn?['name'] as String? ?? 'dine_in_sale_type'.tr,
                  reason: dineIn == null || dineIn['enabled'] == false
                      ? 'dine_in_business_disabled'.tr
                      : 'dine_in_profile_disabled'.tr,
                )
              : null,
        );
      }),
    );
    if (!context.mounted ||
        !isCurrent() ||
        code == null ||
        !service.saleTypes.allows(code)) {
      return;
    }
    final tableId = service.tableId.value;
    final previousType = service.saleType;
    if (tableId != null && code != previousType && allowsTablelessSale(code)) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('change_sale_type'.tr),
          content: Text(
            'change_sale_type_remove_table'.trParams({
              'type': service.saleTypes.typeName(code),
            }),
          ),
          actions: dialogActions([
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text('cancel'.tr),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text('confirm'.tr),
            ),
          ]),
        ),
      );
      if (!context.mounted ||
          confirmed != true ||
          !isCurrent() ||
          service.tableId.value != tableId ||
          service.saleType != previousType) {
        return;
      }
    }
    if (code == 'delivery') {
      await _chooseDeliveryCompany(context);
      return;
    }
    if (code == 'dine_in' && service.needsDineInTable) {
      if (service.tableMode == 'disabled') return;
      final target = await SelectTableNumberWidget.open(
        context,
        mode: TablePickerMode.dineIn,
      );
      if (target == null || !context.mounted || !isCurrent()) {
        return;
      }
      if (service.tableStatus(target) == 'booked' &&
          (!await app.onConfirm('seat_booked_table'.tr) ||
              !context.mounted ||
              !isCurrent())) {
        return;
      }
      int? cover;
      if (service.promptGuestCover) {
        cover = await inputGuestCover(
          target,
          service.guestCover.value ?? target['booking_pax'] as int?,
        );
        if (cover == null || !context.mounted || !isCurrent()) {
          return;
        }
      }
      service.setSaleType(
        code,
        null,
        dineInTableId: target['id'] as String,
        cover: cover,
      );
      return;
    }
    service.setSaleType(code, null);
  }

  Future<void> changeDeliveryCompany(BuildContext context) async {
    if (service.saleType == 'delivery') await _chooseDeliveryCompany(context);
  }

  Future<void> _chooseDeliveryCompany(BuildContext context) async {
    if (!service.cartEditable) return;
    final generation = service.billGeneration;
    final company = await showDialog<String>(
      context: context,
      builder: (_) => SelectDeliveryCompanyDialogWidget(
        companies: service.saleTypes.companies,
        selected: service.deliveryCompany ?? service.saleTypes.defaultCompany,
      ),
    );
    if (context.mounted &&
        !isClosed &&
        generation == service.billGeneration &&
        company != null) {
      service.setSaleType('delivery', company);
    }
  }

  Future<void> editPostingDate(BuildContext context) async {
    if (!service.canEditPostingDate) return;
    final generation = service.billGeneration;
    final date = await showPostingDatePicker(
      context,
      parseBillDate(service.postingDate)!,
    );
    if (context.mounted &&
        !isClosed &&
        date != null &&
        generation == service.billGeneration) {
      service.setPostingDate(date.toIso8601String().substring(0, 10));
    }
  }

  Future<void> editBillGuestCover(BuildContext context) async {
    if (!service.cartEditable || !service.promptGuestCover) return;
    final generation = service.billGeneration;
    final table = service.tableMode == 'disabled'
        ? null
        : service.tables
              .where((row) => row['id'] == service.tableId.value)
              .firstOrNull;
    final cover = (await app.input_number(
      title: table == null ? 'counter'.tr : tableLabel(table),
      value: service.guestCover.value,
      min: 1,
      max: 1000,
      label: 'guest_cover'.tr,
      confirmText: 'save'.tr,
    ))?.toInt();
    if (context.mounted &&
        !isClosed &&
        cover != null &&
        generation == service.billGeneration) {
      service.setGuestCover(cover);
    }
  }
}
