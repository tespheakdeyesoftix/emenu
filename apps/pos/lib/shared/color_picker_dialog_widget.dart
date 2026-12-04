import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'detail_dialog.dart';

String colorHex(Color color) =>
    '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}';

class ColorPickerDialogWidget extends StatefulWidget {
  const ColorPickerDialogWidget({
    super.key,
    required this.title,
    required this.initialColor,
    required this.swatches,
  });

  final String title;
  final Color initialColor;
  final List<Color> swatches;

  @override
  State<ColorPickerDialogWidget> createState() =>
      _ColorPickerDialogWidgetState();
}

class _ColorPickerDialogWidgetState extends State<ColorPickerDialogWidget> {
  late var _hsv = HSVColor.fromColor(widget.initialColor);
  late final _hex = TextEditingController(text: colorHex(widget.initialColor));
  static final _hexPattern = RegExp(r'^#?[0-9a-fA-F]{6}$');

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _setColor(HSVColor color) => setState(() {
    _hsv = color;
    _hex.text = colorHex(color.toColor());
  });

  Widget _slider(
    String label,
    double value,
    double max,
    ValueChanged<double> onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label),
      Semantics(
        label: label,
        child: Slider(value: value, max: max, onChanged: onChanged),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final color = _hsv.toColor();
    final colors = Theme.of(context).colorScheme;
    final valid = _hexPattern.hasMatch(_hex.text.trim());
    return ResponsiveFormDialog(
      title: Text(widget.title),
      scrollable: true,
      content: SizedBox(
        width: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Container(
              height: 48,
              decoration: BoxDecoration(
                color: color,
                border: Border.all(color: colors.outlineVariant),
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            Wrap(
              children: [
                for (final swatch in widget.swatches)
                  IconButton(
                    tooltip: colorHex(swatch),
                    isSelected: swatch == color,
                    onPressed: () => _setColor(HSVColor.fromColor(swatch)),
                    icon: CircleAvatar(
                      radius: 15,
                      backgroundColor: colors.outlineVariant,
                      child: CircleAvatar(
                        radius: 14,
                        backgroundColor: swatch,
                        child: swatch == color
                            ? Icon(
                                Icons.check,
                                size: 18,
                                color: swatch.computeLuminance() > .179
                                    ? Colors.black
                                    : Colors.white,
                              )
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
            TextField(
              controller: _hex,
              decoration: InputDecoration(
                labelText: 'product_color_hex'.tr,
                errorText: valid ? null : 'product_card_color_format'.tr,
              ),
              onChanged: (value) => setState(() {
                final input = value.trim();
                if (_hexPattern.hasMatch(input)) {
                  final hex = input.replaceFirst('#', '');
                  _hsv = HSVColor.fromColor(
                    Color(0xff000000 | int.parse(hex, radix: 16)),
                  );
                }
              }),
            ),
            _slider(
              'cd_hue'.tr,
              _hsv.hue,
              360,
              (v) => _setColor(_hsv.withHue(v)),
            ),
            _slider(
              'cd_saturation'.tr,
              _hsv.saturation,
              1,
              (v) => _setColor(_hsv.withSaturation(v)),
            ),
            _slider(
              'cd_brightness'.tr,
              _hsv.value,
              1,
              (v) => _setColor(_hsv.withValue(v)),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('cancel'.tr),
        ),
        FilledButton(
          onPressed: valid ? () => Navigator.pop(context, color) : null,
          child: Text('bill_cell_apply'.tr),
        ),
      ],
    );
  }
}
