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
    final bottomSheet = usesFullScreenDetail(context);
    Widget picker(BuildContext context) => Obx(() {
      final saleTypes = service.saleTypes;
      return ChangeSaleTypeDialogWidget(
        types: saleTypes.types,
        requiresTable: saleTypes.requiresTable,
        selected: service.saleType,
        tablesDisabled: service.tableMode == 'disabled',
        bottomSheet: bottomSheet,
      );
    });
    final code = bottomSheet
        ? await showModalBottomSheet<String>(
            context: context,
            builder: picker,
            useRootNavigator: true,
            useSafeArea: true,
            isScrollControlled: true,
            showDragHandle: true,
          )
        : await showDialog<String>(context: context, builder: picker);
    if (context.mounted && isCurrent() && code != null) {
      await _changeSaleTypeTo(context, code);
    }
  }

  Future<void> _changeSaleTypeTo(BuildContext context, String code) async {
    final saleTypes = service.saleTypes;
    if (!service.cartEditable || !saleTypes.allows(code)) return;
    final requiresTable = saleTypes.requiresTable(code);
    if (requiresTable && service.tableMode == 'disabled') return;
    final generation = service.billGeneration;
    final tableId = service.tableId.value;
    final previousType = service.saleType;
    bool isCurrent() =>
        context.mounted &&
        !isClosed &&
        generation == service.billGeneration &&
        service.cartEditable &&
        service.tableId.value == tableId &&
        service.saleType == previousType &&
        service.saleTypes.allows(code) &&
        service.saleTypes.requiresTable(code) == requiresTable;

    if (tableId != null && code != previousType && !requiresTable) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('change_sale_type'.tr),
          content: Text(
            context.seatingText('change_sale_type_remove_table', {
              'type': saleTypes.typeName(code),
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
      if (!context.mounted || confirmed != true || !isCurrent()) return;
    }
    ({String id, int? cover})? table;
    if (requiresTable && tableId == null) {
      table = await _chooseSaleTable(context, isCurrent);
      if (!context.mounted || table == null || !isCurrent()) return;
    }
    String? company;
    if (code == 'delivery') {
      company = await showDialog<String>(
        context: context,
        builder: (_) => SelectDeliveryCompanyDialogWidget(
          companies: service.saleTypes.companies,
          selected: service.deliveryCompany ?? service.saleTypes.defaultCompany,
        ),
      );
      if (company == null || !isCurrent()) return;
    }
    service.setSaleType(
      code,
      company,
      requiredTableId: table?.id,
      cover: table?.cover,
    );
  }

  Future<void> changeDeliveryCompany(BuildContext context) async {
    if (service.saleType == 'delivery') {
      await _changeSaleTypeTo(context, 'delivery');
    }
  }

  Future<bool> assignRequiredSaleTable(BuildContext context) async {
    if (!service.missingRequiredTable) return true;
    if (!service.cartEditable) return false;
    if (service.tableMode == 'disabled') {
      service.message.value = 'sale_type_requires_tables';
      return false;
    }
    final generation = service.billGeneration;
    final type = service.saleType;
    bool isCurrent() =>
        context.mounted &&
        !isClosed &&
        generation == service.billGeneration &&
        service.saleType == type &&
        service.missingRequiredTable &&
        service.cartEditable;
    final table = await _chooseSaleTable(context, isCurrent);
    return table != null &&
        isCurrent() &&
        service.assignRequiredTable(table.id, table.cover);
  }

  Future<({String id, int? cover})?> _chooseSaleTable(
    BuildContext context,
    bool Function() isCurrent,
  ) async {
    final target = await SelectTableNumberWidget.open(
      context,
      mode: TablePickerMode.assign,
    );
    if (target == null || !isCurrent()) return null;
    if (service.tableStatus(target) == 'booked' &&
        (!await app.onConfirm(context.seatingText('seat_booked_table')) || !isCurrent())) {
      return null;
    }
    int? cover;
    if (service.promptGuestCover) {
      cover = await inputGuestCover(
        context,
        target,
        service.guestCover.value ?? target['booking_pax'] as int?,
      );
      if (cover == null || !isCurrent()) return null;
    }
    return (id: target['id'] as String, cover: cover);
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
      keypadOnlyOnMobile: true,
    ))?.toInt();
    if (context.mounted &&
        !isClosed &&
        cover != null &&
        generation == service.billGeneration) {
      service.setGuestCover(cover);
    }
  }
}
