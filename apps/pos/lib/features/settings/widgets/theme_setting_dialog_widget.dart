import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/color_picker_dialog_widget.dart';
import '../../../shared/detail_dialog.dart';
import '../theme_settings.dart';

class ThemeSettingDialogWidget extends StatefulWidget {
  const ThemeSettingDialogWidget({super.key, required this.settings});

  final ThemeSettings settings;

  @override
  State<ThemeSettingDialogWidget> createState() =>
      _ThemeSettingDialogWidgetState();
}

class _ThemeSettingDialogWidgetState extends State<ThemeSettingDialogWidget> {
  static final _presetThemes = {
    for (final preset in PosThemePreset.values)
      preset: ThemeSelection(preset: preset).buildTheme(),
  };

  late PosThemePreset? _preset = widget.settings.selection.preset;
  late ThemePalette? _custom = widget.settings.selection.custom;
  bool _saving = false;
  bool _saveFailed = false;

  Future<void> _pickColor(
    String title,
    Color current,
    Color Function(ThemePalette) swatchColor,
    ValueChanged<Color> onPicked,
  ) async {
    final selected = await showResponsiveDialog<Color>(
      context: context,
      builder: (_) => ColorPickerDialogWidget(
        title: title,
        initialColor: current,
        swatches: {
          for (final preset in PosThemePreset.values)
            swatchColor(preset.palette),
          Colors.black,
          Colors.white,
        }.toList(),
      ),
    );
    if (mounted && selected != null) setState(() => onPicked(selected));
  }

  Future<void> _save(ThemeSelection selection, ThemeData theme) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await widget.settings.save(selection);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveFailed = true;
        });
      }
      return;
    }
    if (!mounted) return;
    Get.changeTheme(theme);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final selection = ThemeSelection(preset: _preset, custom: _custom);
    final palette = selection.palette;
    final theme = _presetThemes[_preset] ?? selection.buildTheme();
    final customTheme = _preset != null && _custom != null
        ? ThemeSelection(preset: null, custom: _custom).buildTheme()
        : theme;
    return PopScope(
      canPop: !_saving,
      child: ResponsiveFormDialog(
        title: Text('theme_settings'.tr),
        canPop: !_saving,
        scrollable: true,
        content: SizedBox(
          width: 460,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              for (final preset in PosThemePreset.values)
                _ThemeOptionCard(
                  label: preset.label.tr,
                  preview: _presetThemes[preset]!,
                  selected: _preset == preset,
                  onTap: _saving
                      ? null
                      : () => setState(() => _preset = preset),
                ),
              _ThemeOptionCard(
                label: 'theme_custom'.tr,
                preview: customTheme,
                selected: _preset == null,
                onTap: _saving
                    ? null
                    : () => setState(() {
                        _custom ??= palette;
                        _preset = null;
                      }),
              ),
              if (_preset == null)
                Card.outlined(
                  child: Column(
                    children: [
                      _colorRow(
                        'theme_primary'.tr,
                        palette.primary,
                        (colors) => colors.primary,
                        (color) => _custom = (
                          primary: color,
                          accent: palette.accent,
                          background: palette.background,
                        ),
                      ),
                      _colorRow(
                        'theme_accent'.tr,
                        palette.accent,
                        (colors) => colors.accent,
                        (color) => _custom = (
                          primary: palette.primary,
                          accent: color,
                          background: palette.background,
                        ),
                      ),
                      _colorRow(
                        'theme_background'.tr,
                        palette.background,
                        (colors) => colors.background,
                        (color) => _custom = (
                          primary: palette.primary,
                          accent: palette.accent,
                          background: color,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          if (_saveFailed)
            Semantics(
              liveRegion: true,
              child: Text(
                'theme_save_failed'.tr,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: _saving ? null : () => _save(selection, theme),
            child: Text('save'.tr),
          ),
        ],
      ),
    );
  }

  Widget _colorRow(
    String label,
    Color color,
    Color Function(ThemePalette) swatchColor,
    ValueChanged<Color> onPicked,
  ) => ListTile(
    leading: CircleAvatar(backgroundColor: color, radius: 14),
    title: Text(label),
    subtitle: Text(colorHex(color)),
    trailing: const Icon(Icons.colorize_outlined, size: 20),
    onTap: _saving
        ? null
        : () => _pickColor(label, color, swatchColor, onPicked),
  );
}

class _ThemeOptionCard extends StatelessWidget {
  const _ThemeOptionCard({
    required this.label,
    required this.preview,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final ThemeData preview;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = preview.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: Card.outlined(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        color: preview.scaffoldBackgroundColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              spacing: 16,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      Text(label, style: preview.textTheme.titleMedium),
                      Row(
                        spacing: 4,
                        children: [
                          for (final color in [
                            colors.primary,
                            colors.secondary,
                            colors.surface,
                          ])
                            Expanded(
                              child: Container(
                                height: 16,
                                decoration: BoxDecoration(
                                  color: color,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: colors.outlineVariant,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: selected ? colors.primary : colors.outline,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
