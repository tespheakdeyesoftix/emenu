import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../shared/dialog_action_bar.dart';
import '../sale_screen_settings.dart';

Color _fromHex(String hex) =>
    Color(0xff000000 | int.parse(hex.substring(1), radix: 16));

class PriceColorPicker extends StatelessWidget {
  const PriceColorPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String? value;
  final ValueChanged<String?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final label = 'product_card_price_color'.tr;
    return OutlinedButton(
      onPressed: onChanged == null
          ? null
          : () async {
              final result = await showDialog<String>(
                context: context,
                builder: (_) => _PriceColorDialog(initial: value),
              );
              if (context.mounted && result != null) {
                onChanged?.call(result.isEmpty ? null : result);
              }
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Icon(
              Icons.circle,
              color: value == null
                  ? Theme.of(context).colorScheme.primary
                  : _fromHex(value!),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: Theme.of(context).textTheme.labelMedium),
                  Text(value ?? 'receipt_default'.tr),
                ],
              ),
            ),
            const Icon(Icons.palette_outlined),
          ],
        ),
      ),
    );
  }
}

class _PriceColorDialog extends StatefulWidget {
  const _PriceColorDialog({this.initial});
  final String? initial;

  @override
  State<_PriceColorDialog> createState() => _PriceColorDialogState();
}

class _PriceColorDialogState extends State<_PriceColorDialog> {
  static const presets = [
    '#171717',
    '#525252',
    '#DC2626',
    '#FF0000',
    '#C2410C',
    '#A16207',
    '#15803D',
    '#0F766E',
    '#0369A1',
    '#1D4ED8',
    '#7E22CE',
    '#BE185D',
  ];
  late final _hex = TextEditingController(
    text: widget.initial?.toUpperCase() ?? '',
  );

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = _hex.text.trim().toUpperCase();
    final valid = SaleScreenSettings.validPriceColor(selected);
    return AlertDialog(
      scrollable: true,
      title: Text('product_card_price_color'.tr),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final hex in presets)
                  IconButton(
                    tooltip: hex,
                    isSelected: selected == hex,
                    onPressed: () => setState(() => _hex.text = hex),
                    icon: CircleAvatar(
                      radius: 17,
                      backgroundColor: _fromHex(hex),
                      child: selected == hex
                          ? const Icon(
                              Icons.check,
                              size: 20,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _hex,
              decoration: InputDecoration(
                labelText: 'product_color_hex'.tr,
                hintText: '#B3261E',
                prefixIcon: Icon(
                  Icons.circle,
                  color: valid
                      ? _fromHex(selected)
                      : Theme.of(context).colorScheme.primary,
                ),
                errorText: selected.isEmpty || valid
                    ? null
                    : 'product_card_color_format'.tr,
              ),
              onChanged: (_) => setState(() {}),
            ),
            TextButton.icon(
              onPressed: () => Navigator.pop(context, ''),
              icon: const Icon(Icons.restore),
              label: Text('use_default_price_color'.tr),
            ),
          ],
        ),
      ),
      actions: dialogActions([
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('cancel'.tr),
        ),
        FilledButton(
          onPressed: valid || selected.isEmpty
              ? () => Navigator.pop(context, selected)
              : null,
          child: Text('bill_cell_apply'.tr),
        ),
      ]),
    );
  }
}
