part of '../sale_controller.dart';

extension BillInformationMethods on SaleController {
  Future<void> changeSaleType(BuildContext context) async {
    if (!service.cartEditable) return;
    final generation = service.billGeneration;
    final code = await showDialog<String>(
      context: context,
      builder: (_) => Obx(
        () => ChangeSaleTypeDialogWidget(
          types: service.saleTypes.types,
          selected: service.saleType,
        ),
      ),
    );
    if (!context.mounted ||
        isClosed ||
        generation != service.billGeneration ||
        code == null ||
        !service.saleTypes.allows(code)) {
      return;
    }
    if (code == 'delivery') {
      await _chooseDeliveryCompany(context);
    } else {
      if (service.tableMode == 'required' && service.tableId.value == null &&
          !allowsTablelessSale(code)) {
        final target = await showDialog<Json>(
          context: context,
          builder: (_) => const SelectTableNumberWidget(selectDestination: true),
        );
        if (target == null || !context.mounted || isClosed ||
            generation != service.billGeneration || !service.cartEditable ||
            !service.saleTypes.allows(code)) {
          return;
        }
        final id = target['id'] as String;
        if (!service.canAssignTable(id)) {
          service.message.value = 'TABLE_OCCUPIED';
          return;
        }
        if (service.activeBillId == null) {
          await chooseTable(context, id);
        } else if (service.supportsTableChanges) {
          service.stageTableMove(id);
        } else {
          service.message.value = 'SERVER_UPGRADE_REQUIRED';
          return;
        }
        if (service.tableId.value != id || generation != service.billGeneration) return;
      }
      service.setSaleType(code, null);
    }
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
