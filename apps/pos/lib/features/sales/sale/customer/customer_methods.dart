part of '../../sale_controller.dart';

extension SaleCustomerMethods on SaleController {
  Future<void> addCustomer(BuildContext context, CustomerController editor) =>
      _changeCartCustomer(context, () async {
        final customer = await editor.edit(context);
        return customer?['id'] as String?;
      });

  Future<void> chooseCustomer(BuildContext context) => _changeCartCustomer(
    context,
    () => showDialog<String>(
      context: context,
      builder: (_) => SelectCustomerDialogWidget(
        directory: service.customerDirectory,
        selectedId: service.effectiveCustomerId,
        defaultId: service.defaultCustomerId,
      ),
    ),
  );

  Future<void> scanCustomer(BuildContext context) => _changeCartCustomer(
    context,
    () => showDialog<String>(
      context: context,
      builder: (context) {
        final platform = Theme.of(context).platform;
        return ScanMemeberCardDialogWidget(
          directory: service.customerDirectory,
          useCamera:
              platform == TargetPlatform.android ||
              platform == TargetPlatform.iOS,
        );
      },
    ),
  );

  Future<void> _changeCartCustomer(
    BuildContext context,
    Future<String?> Function() open,
  ) async {
    if (service.busy.value || service.commandPending.value) return;
    if (service.billRequested) {
      return _explainRequestedBill(
        context,
        messageKey: 'requested_bill_customer_message',
      );
    }
    final route = ModalRoute.of(context);
    final generation = service.billGeneration;
    final actor = service.operator.value?.id;
    final profile = service.installation.value?.profileId;
    final id = await open();
    if (id == null ||
        isClosed ||
        route?.isActive != true ||
        actor != service.operator.value?.id ||
        profile != service.installation.value?.profileId ||
        generation != service.billGeneration ||
        !service.cartEditable) {
      return;
    }
    if (service.customerDirectory.byId(id) == null) {
      service.message.value = 'customer_unavailable';
      return;
    }
    service.selectCustomer(id);
  }
}
