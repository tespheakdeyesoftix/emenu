import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../customer_display.dart';
import '../customer_display_models.dart';
import '../customer_display_settings_controller.dart';

class CustomerDisplayAppearanceEditor extends StatelessWidget {
  const CustomerDisplayAppearanceEditor({
    super.key,
    required this.controller,
    required this.previewBase,
    required this.onFullScreenPreview,
  });
  final CustomerDisplaySettingsController controller;
  final Json previewBase;
  final VoidCallback onFullScreenPreview;
  @override
  Widget build(BuildContext context) => Obx(() {
    final c = controller, appearance = c.draft.value.appearance;
    final busy = c.loading.value || c.saving.value || c.uploading.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Row(
          children: [
            const Icon(Icons.palette_outlined),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'cd_theme_presets'.tr,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            TextButton.icon(
              onPressed: busy ? null : c.resetAppearance,
              icon: const Icon(Icons.restart_alt),
              label: Text('cd_reset_appearance'.tr),
            ),
          ],
        ),
        Text('cd_appearance_hint'.tr),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in customerDisplayAppearancePresets.entries)
              ChoiceChip(
                label: Text((preset.value['label'] as String).tr),
                avatar: CircleAvatar(
                  backgroundColor: Color(
                    int.parse(
                      'FF${((preset.value['colors'] as Map)['primary'] ?? customerDisplayAppearanceFields['primary']!['value']).toString().substring(1)}',
                      radix: 16,
                    ),
                  ),
                  radius: 9,
                ),
                selected: appearance.matchesPreset(preset.key),
                onSelected: busy ? null : (_) => c.applyPreset(preset.key),
              ),
          ],
        ),
        Card.outlined(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              spacing: 10,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final entry in {
                      'idle': 'cd_idle',
                      'order': 'cd_orders',
                      'payment': 'cd_bank_qr',
                      'success': 'cd_success',
                    }.entries)
                      ChoiceChip(
                        label: Text(entry.value.tr),
                        selected: c.previewMode.value == entry.key,
                        onSelected: (_) => c.previewMode.value = entry.key,
                      ),
                  ],
                ),
                SizedBox(
                  height: 230,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: SizedBox(
                        width: 1366,
                        height: 768,
                        child: CustomerDisplayView(
                          data: c.previewData(previewBase),
                          preview: true,
                        ),
                      ),
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: onFullScreenPreview,
                  icon: const Icon(Icons.open_in_full),
                  label: Text('cd_full_preview'.tr),
                ),
              ],
            ),
          ),
        ),
        for (final group in {
          'colors': ('cd_style_colors', Icons.color_lens_outlined),
          'fonts': ('cd_style_fonts', Icons.font_download_outlined),
          'sizes': ('cd_style_sizes', Icons.format_size),
          'layout': ('cd_style_layout', Icons.space_dashboard_outlined),
          'visibility': ('cd_style_visibility', Icons.visibility_outlined),
          'images': ('cd_style_images', Icons.wallpaper_outlined),
          'messages': ('cd_style_messages', Icons.edit_note),
          'motion': ('cd_style_motion', Icons.animation),
        }.entries)
          Card.outlined(
            child: ExpansionTile(
              key: PageStorageKey('appearance-${group.key}'),
              leading: Icon(group.value.$2),
              title: Text(group.value.$1.tr),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                for (final field
                    in customerDisplayAppearanceFields.entries.where(
                      (entry) => entry.value['group'] == group.key,
                    ))
                  _field(context, field.key, field.value, busy),
              ],
            ),
          ),
      ],
    );
  });

  Widget _field(
    BuildContext context,
    String key,
    Map<String, dynamic> field,
    bool busy,
  ) {
    final c = controller,
        a = c.draft.value.appearance,
        label = (field['label'] as String).tr;
    switch (field['kind']) {
      case 'boolean':
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          value: a.flag(key),
          onChanged: busy ? null : (v) => c.changeAppearance(key, v),
        );
      case 'choice':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: DropdownButtonFormField<String>(
            key: ValueKey('$key:${a.text(key)}'),
            initialValue: a.text(key),
            isExpanded: true,
            decoration: InputDecoration(labelText: label),
            items: [
              for (final choice in (field['choices'] as Map).entries)
                DropdownMenuItem(
                  value: choice.key as String,
                  child: Text((choice.value as String).tr),
                ),
            ],
            onChanged: busy
                ? null
                : (v) {
                    if (v != null) c.changeAppearance(key, v);
                  },
          ),
        );
      case 'number':
        final min = (field['min'] as num).toDouble(),
            max = (field['max'] as num).toDouble(),
            step = (field['step'] as num).toDouble();
        final number = a.number(key);
        final shown = step < 1
            ? number.toStringAsFixed(2)
            : number.round().toString();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(label)),
                Text(
                  '$shown ${field['unit']}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                IconButton(
                  tooltip: 'cd_reset_field'.tr,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.undo, size: 17),
                  onPressed: busy
                      ? null
                      : () => c.changeAppearance(key, field['value'] as Object),
                ),
              ],
            ),
            Slider(
              key: ValueKey('appearance-$key'),
              value: number,
              min: min,
              max: max,
              divisions: ((max - min) / step).round().clamp(1, 1000),
              onChanged: busy
                  ? null
                  : (v) => c.changeAppearance(
                      key,
                      (min + ((v - min) / step).round() * step).clamp(min, max),
                    ),
            ),
          ],
        );
      case 'color':
        final color = Color(
          int.parse('FF${a.text(key).substring(1)}', radix: 16),
        );
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color,
              border: Border.all(color: Theme.of(context).dividerColor),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          title: Text(label),
          trailing: Text(a.text(key)),
          onTap: busy ? null : () => _color(context, key, label, color),
        );
      case 'url':
        final url = a.text(key);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.titleSmall),
              Text(
                url.isEmpty ? 'cd_no_image'.tr : url,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: busy ? null : () => c.pick(appearanceImage: key),
                    icon: const Icon(Icons.upload),
                    label: Text('cd_upload'.tr),
                  ),
                  TextButton.icon(
                    onPressed: busy
                        ? null
                        : () => _url(context, key, label, url),
                    icon: const Icon(Icons.link),
                    label: Text('cd_add_url'.tr),
                  ),
                  if (url.isNotEmpty)
                    IconButton(
                      tooltip: 'delete'.tr,
                      onPressed: busy
                          ? null
                          : () => c.changeAppearance(key, ''),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
            ],
          ),
        );
      case 'text':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: TextFormField(
            key: ValueKey('$key:${c.textGeneration.value}'),
            initialValue: a.text(key),
            enabled: !busy,
            maxLength: field['maxLength'] as int,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: label,
              hintText: 'cd_default_text'.tr,
              counterText: '',
            ),
            onChanged: (v) => c.changeAppearance(key, v),
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Future<void> _url(
    BuildContext context,
    String key,
    String label,
    String current,
  ) async {
    final text = TextEditingController(
      text: current.isEmpty
          ? ''
          : controller.service.register.api.origin.resolve(current).toString(),
    );
    try {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(label),
          content: TextField(
            controller: text,
            keyboardType: TextInputType.url,
            maxLength: 2048,
            decoration: const InputDecoration(
              labelText: 'URL',
              hintText: 'https://…',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('cancel'.tr),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('add'.tr),
            ),
          ],
        ),
      );
      if (accepted == true) {
        controller.addUrl(text.text, 'image', appearanceImage: key);
      }
    } finally {
      text.dispose();
    }
  }

  Future<void> _color(
    BuildContext context,
    String key,
    String label,
    Color initial,
  ) async {
    var hsv = HSVColor.fromColor(initial);
    String hex(Color c) =>
        '#${c.toARGB32().toRadixString(16).substring(2).toUpperCase()}';
    final text = TextEditingController(text: hex(initial));
    try {
      final selected = await showDialog<Color>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setState) {
            void update(HSVColor value) {
              setState(() {
                hsv = value;
                text.text = hex(value.toColor());
              });
            }

            return AlertDialog(
              title: Text(label),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        height: 64,
                        decoration: BoxDecoration(
                          color: hsv.toColor(),
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: text,
                        maxLength: 7,
                        decoration: InputDecoration(
                          labelText: 'cd_hex_color'.tr,
                          counterText: '',
                        ),
                        onChanged: (v) {
                          if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(v)) {
                            setState(
                              () => hsv = HSVColor.fromColor(
                                Color(
                                  int.parse('FF${v.substring(1)}', radix: 16),
                                ),
                              ),
                            );
                          }
                        },
                      ),
                      for (final item in [
                        ('cd_hue', hsv.hue, 360.0),
                        ('cd_saturation', hsv.saturation, 1.0),
                        ('cd_brightness', hsv.value, 1.0),
                      ])
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.$1.tr),
                            Slider(
                              value: item.$2,
                              min: 0,
                              max: item.$3,
                              onChanged: (v) => update(switch (item.$1) {
                                'cd_hue' => hsv.withHue(v),
                                'cd_saturation' => hsv.withSaturation(v),
                                _ => hsv.withValue(v),
                              }),
                            ),
                          ],
                        ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final color in const [
                            Colors.white,
                            Colors.black,
                            Color(0xFF124D42),
                            Color(0xFF155E9D),
                            Color(0xFFA84326),
                            Color(0xFF614399),
                            Color(0xFFE6C784),
                            Color(0xFF6A7B72),
                          ])
                            InkWell(
                              onTap: () => update(HSVColor.fromColor(color)),
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: color,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.grey),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text('cancel'.tr),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, hsv.toColor()),
                  child: Text('apply'.tr),
                ),
              ],
            );
          },
        ),
      );
      if (selected != null) controller.changeAppearance(key, hex(selected));
    } finally {
      text.dispose();
    }
  }
}
