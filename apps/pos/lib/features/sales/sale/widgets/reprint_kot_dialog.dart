import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/pos_api.dart';
import '../../../../shared/dialog_action_bar.dart';
import '../../../../shared/detail_dialog.dart';
import '../cart_line.dart';
import '../sale_service.dart';

Future<void> showReprintKOTDialog(BuildContext context, SaleService service) {
  if (usesFullScreenDetail(context)) {
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) =>
          ReprintKOTDialog(service: service, bottomSheet: true),
    );
  }
  return showDialog<void>(
    context: context,
    builder: (context) =>
        ReprintKOTDialog(service: service, bottomSheet: false),
  );
}

class ReprintKOTDialog extends StatefulWidget {
  const ReprintKOTDialog({
    super.key,
    required this.service,
    required this.bottomSheet,
  });

  final SaleService service;
  final bool bottomSheet;

  @override
  State<ReprintKOTDialog> createState() => _ReprintKOTDialogState();
}

class _ReprintKOTDialogState extends State<ReprintKOTDialog> {
  late final List<CartLine> lines;
  final selected = <CartLine>{};
  final printersByLine = <CartLine, Set<String>>{};

  @override
  void initState() {
    super.initState();
    final kotPrinters = {
      for (final printer in jsonRows(widget.service.context['printers']))
        if (printer['printer_type'] == 'KOT Printer' &&
            printer['id'] is String &&
            printer['printer_name'] is String)
          printer['id'] as String: printer,
    };
    lines = widget.service.cart
        .where(
          (line) =>
              line.submitted &&
              !line.voided &&
              line.product['allow_send_to_kitchen'] == true &&
              jsonRows(line.product['printers'])
                  .any((printer) => kotPrinters.containsKey(printer['id'])),
        )
        .toList();
    for (final line in lines) {
      selected.add(line);
      for (final assigned in jsonRows(line.product['printers'])) {
        final id = assigned['id'] as String?;
        if (id != null && kotPrinters.containsKey(id)) {
          printersByLine[line] = {id};
          break;
        }
      }
    }
  }

  List<Json> availablePrinters(CartLine line) {
    final ids = jsonRows(line.product['printers'])
        .map((printer) => printer['id'])
        .whereType<String>()
        .toSet();
    return [
      for (final printer in jsonRows(widget.service.context['printers']))
        if (printer['printer_type'] == 'KOT Printer' &&
            ids.contains(printer['id']))
          printer,
    ];
  }

  Future<void> send() async {
    if (!selected.any((line) => printersByLine[line]?.isNotEmpty == true)) {
      return;
    }
    final confirmed = await showResponsiveDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('reprint_kot_confirm_title'.tr),
        content: Text(
          'reprint_kot_confirm_message'.trParams({
            'count': selected.length.toString(),
          }),
        ),
        actions: dialogActions([
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('send_to_printer_now'.tr),
          ),
        ]),
      ),
    );
    if (confirmed != true || !mounted) return;

    final routes = <String, List<CartLine>>{};
    for (final line in selected) {
      for (final printerId in printersByLine[line] ?? const <String>{}) {
        (routes[printerId] ??= []).add(line);
      }
    }
    if (routes.isEmpty) return;

    final sent = await widget.service.reprintSubmittedKOT(routes);
    if (!sent || !mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = MediaQuery.sizeOf(context);
    final canSend = selected.any(
      (line) => printersByLine[line]?.isNotEmpty == true,
    );
    final allSelected = lines.isNotEmpty && selected.length == lines.length;
    final sendButton = FilledButton.icon(
      onPressed: canSend ? send : null,
      icon: const Icon(Icons.print_outlined),
      label: Text('send_to_printer_now'.tr),
    );
    final content = lines.isEmpty
        ? Center(
            child: Text(
              'reprint_kot_no_products'.tr,
              textAlign: TextAlign.center,
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: () => setState(() {
                    if (allSelected) {
                      selected.clear();
                    } else {
                      selected.addAll(lines);
                    }
                  }),
                  icon: Icon(allSelected ? Icons.deselect : Icons.select_all),
                  label: Text(
                    (allSelected
                            ? 'unselect_all_products'
                            : 'select_all_products')
                        .tr,
                  ),
                ),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: lines.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final line = lines[index];
                    final printers = availablePrinters(line);
                    final selectedPrinters =
                        printersByLine[line] ?? const <String>{};
                    final isSelected = selected.contains(line);
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        line.saleProductName,
                                        style: theme.textTheme.titleMedium,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${'bill_preview_quantity'.tr}: ${line.quantity}',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                Tooltip(
                                  message: 'reprint_product'.tr,
                                  child: Switch(
                                    value: isSelected,
                                    onChanged: (value) => setState(() {
                                      if (value) {
                                        selected.add(line);
                                      } else {
                                        selected.remove(line);
                                      }
                                    }),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                for (final printer in printers)
                                  FilterChip(
                                    label: Text(
                                      printer['printer_name'] as String,
                                    ),
                                    selected: selectedPrinters.contains(
                                      printer['id'],
                                    ),
                                    showCheckmark: true,
                                    selectedColor:
                                        theme.colorScheme.primaryContainer,
                                    checkmarkColor:
                                        theme.colorScheme.onPrimaryContainer,
                                    side: BorderSide(
                                      color:
                                          selectedPrinters.contains(
                                            printer['id'],
                                          )
                                          ? theme.colorScheme.primary
                                          : theme.colorScheme.outline,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    onSelected: (value) => setState(() {
                                      final id = printer['id'] as String;
                                      final next = {...selectedPrinters};
                                      if (value) {
                                        next.add(id);
                                      } else {
                                        next.remove(id);
                                      }
                                      printersByLine[line] = next;
                                    }),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );

    final panel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'reprint_kot'.tr,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: 'cancel'.tr,
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: content,
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(12),
          child: DialogActionBar(
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text('cancel'.tr),
              ),
              sendButton,
            ],
          ),
        ),
      ],
    );

    if (widget.bottomSheet) {
      return PopScope(
        canPop: !widget.service.busy.value,
        child: SizedBox(height: size.height * .82, child: panel),
      );
    }

    return PopScope(
      canPop: !widget.service.busy.value,
      child: Dialog(
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: SizedBox(
          width: (size.width - 32).clamp(0.0, 620.0),
          height: (size.height - 40).clamp(320.0, 720.0),
          child: panel,
        ),
      ),
    );
  }
}
