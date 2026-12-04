import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/pricing.dart';
import '../../../../helpers/helper.dart';
import '../../../../shared/dialog_action_bar.dart';
import '../cart_line.dart';

enum UnsavedItemsChoice { discard, use, newBill }

typedef DraftReviewResult = ({
  UnsavedItemsChoice choice,
  List<CartLine>? copies,
});

class UnsavedItemsDialog extends StatefulWidget {
  const UnsavedItemsDialog({
    super.key,
    required this.additions,
    required this.localItems,
    required this.copyableItems,
    required this.unknownQuantities,
    required this.destination,
    required this.chooseBill,
    required this.canAdd,
    required this.canStartNew,
    required this.currency,
    required this.language,
    this.note,
    this.customer,
  });

  final List<CartLine> additions, localItems, copyableItems;
  final String destination, currency, language;
  final String? note, customer;
  final bool chooseBill, canAdd, canStartNew, unknownQuantities;

  static Future<DraftReviewResult?> open(
    BuildContext context,
    UnsavedItemsDialog dialog,
  ) => showDialog<DraftReviewResult>(context: context, builder: (_) => dialog);

  @override
  State<UnsavedItemsDialog> createState() => _UnsavedItemsDialogState();
}

class _UnsavedItemsDialogState extends State<UnsavedItemsDialog> {
  late bool copying =
      widget.additions.isEmpty && widget.copyableItems.isNotEmpty;
  late final selected = widget.copyableItems.toSet();

  Widget item(CartLine line, {bool selectable = false}) {
    final language = widget.language;
    final currency = widget.currency;
    final detail = [
      if (line.portion case final portion?)
        catalogLabel(portion, language: language),
      ...line.modifiers.map((m) => catalogLabel(m, language: language)),
      ?line.note,
      if (line.voided) 'sales_void'.tr,
      if (line.isFree) 'cart_free'.tr,
      if (line.hasDiscount)
        '${'cart_discount'.tr} · ${line.discountBps == null ? displayAmount(line.discount, currency) : '${line.discountBps! / 100}%'}',
      if (line.order['online_order'] != null) 'online_order'.tr,
    ];
    final title = Text('${line.quantity} × ${line.name(language)}');
    if (selectable) {
      return CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        controlAffinity: ListTileControlAffinity.leading,
        value: selected.contains(line),
        title: title,
        subtitle: Text(
          [
            ...detail,
            'stale_draft_unit_price'.trParams({
              'price': displayAmount(line.unit, currency),
            }),
          ].join(' · '),
        ),
        onChanged: (checked) => setState(() {
          if (checked == true) {
            selected.add(line);
          } else {
            selected.remove(line);
          }
        }),
      );
    }
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: title,
      subtitle: detail.isEmpty ? null : Text(detail.join(' · ')),
      trailing: Text(
        'stale_draft_unit_price'.trParams({
          'price': displayAmount(line.unit, currency),
        }),
      ),
    );
  }

  Future<void> useItems(BuildContext context) async {
    final choice = widget.chooseBill
        ? await showDialog<UnsavedItemsChoice>(
            context: context,
            builder: (picker) => AlertDialog(
              constraints: const BoxConstraints(maxWidth: 440),
              scrollable: true,
              title: Text('stale_draft_choose_bill'.tr),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(Icons.receipt_long_outlined),
                    title: Text('stale_draft_existing'.tr),
                    subtitle: Text(
                      widget.canAdd
                          ? widget.destination
                          : 'stale_draft_locked'.tr,
                    ),
                    enabled: widget.canAdd,
                    onTap: () => Navigator.pop(picker, UnsavedItemsChoice.use),
                  ),
                  ListTile(
                    leading: const Icon(Icons.note_add_outlined),
                    title: Text('table_new_bill'.tr),
                    subtitle: widget.canStartNew
                        ? null
                        : Text('stale_draft_one_bill'.tr),
                    enabled: widget.canStartNew,
                    onTap: () =>
                        Navigator.pop(picker, UnsavedItemsChoice.newBill),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(picker),
                  child: Text('back'.tr),
                ),
              ],
            ),
          )
        : UnsavedItemsChoice.use;
    if (choice != null && context.mounted) {
      Navigator.pop(context, (
        choice: choice,
        copies: copying
            ? widget.copyableItems.where(selected.contains).toList()
            : null,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final additions = widget.additions;
    final note = widget.note;
    final customer = widget.customer;
    final localItems = copying
        ? widget.localItems
              .where((line) => !widget.copyableItems.contains(line))
              .toList()
        : widget.localItems;
    final canUse =
        (widget.canAdd || widget.canStartNew) &&
        (copying ? selected.isNotEmpty : additions.isNotEmpty);
    return AlertDialog(
      constraints: const BoxConstraints(maxWidth: 520),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      scrollable: true,
      title: Text('stale_draft_title'.tr),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('stale_draft_reason'.tr),
          const SizedBox(height: 16),
          if (copying) ...[
            Text(
              'stale_draft_copy_hint'.trParams({
                'destination': widget.destination,
              }),
            ),
            ...widget.copyableItems.map((line) => item(line, selectable: true)),
          ] else if (additions.isNotEmpty) ...[
            Text('stale_draft_added'.tr, style: theme.textTheme.titleSmall),
            ...additions.map(item),
          ] else
            Text('stale_draft_no_additions'.tr),
          if (widget.unknownQuantities && !copying)
            Text('stale_draft_legacy_quantities'.tr),
          if (additions.isNotEmpty &&
              widget.copyableItems.any(
                (line) => line.submitted || line.order['line_key'] != null,
              ))
            TextButton(
              onPressed: () => setState(() => copying = !copying),
              child: Text(
                (copying
                        ? 'stale_draft_additions_only'
                        : 'stale_draft_choose_device_items')
                    .tr,
              ),
            ),
          if (localItems.isNotEmpty || note != null || customer != null)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              initiallyExpanded: additions.isEmpty && !copying,
              title: Text('stale_draft_on_device'.tr),
              children: [
                ...localItems.map(item),
                if (customer != null) Text('${'customer'.tr} · $customer'),
                if (note != null) Text('${'sale_note'.tr} · $note'),
              ],
            ),
          if ((!copying && additions.isNotEmpty) ||
              (!widget.canAdd && !widget.canStartNew))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                (widget.canAdd || widget.canStartNew
                        ? 'stale_draft_destination'
                        : 'stale_draft_unavailable')
                    .trParams({'destination': widget.destination}),
              ),
            ),
        ],
      ),
      actions: dialogActions([
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('back'.tr),
        ),
        OutlinedButton(
          onPressed: () => Navigator.pop<DraftReviewResult>(context, (
            choice: UnsavedItemsChoice.discard,
            copies: null,
          )),
          child: Text('discard'.tr),
        ),
        FilledButton(
          onPressed: canUse ? () => useItems(context) : null,
          child: Text(
            (copying ? 'stale_draft_copy_selected' : 'stale_draft_use').tr,
          ),
        ),
      ]),
    );
  }
}
