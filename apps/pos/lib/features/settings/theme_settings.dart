import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../shared/app_theme.dart';

typedef ThemePalette = ({Color primary, Color accent, Color background});

enum PosThemePreset {
  original(AppColors.primary, AppColors.muted),
  ocean(Color(0xff1565c0), Color(0xff00838f)),
  teal(Color(0xff00796b), Color(0xff0277bd)),
  forest(Color(0xff2e7d32), Color(0xff827717)),
  indigo(Color(0xff3949ab), Color(0xff6a1b9a)),
  plum(Color(0xff7b1fa2), Color(0xffad1457)),
  rose(Color(0xffc2185b), Color(0xff8e24aa)),
  terracotta(Color(0xffb34d31), Color(0xff8d6e29)),
  amber(Color(0xffa35d00), Color(0xff6a5d00)),
  slate(Color(0xff455a64), Color(0xff356d8a));

  const PosThemePreset(this.primary, this.accent);

  final Color primary;
  final Color accent;

  String get label => 'theme_preset_$name';
  ThemePalette get palette => (
    primary: primary,
    accent: accent,
    background: this == original ? AppColors.muted : primary,
  );
}

class ThemeSelection {
  const ThemeSelection({this.preset = PosThemePreset.original, this.custom});

  final PosThemePreset? preset;
  final ThemePalette? custom;

  ThemePalette get palette =>
      preset?.palette ?? custom ?? PosThemePreset.original.palette;

  ThemeData buildTheme() {
    if (preset == PosThemePreset.original) return AppTheme.light;
    final colors = palette;
    return AppTheme.colored(
      primary: colors.primary,
      accent: colors.accent,
      background: colors.background,
    );
  }
}

/// Stores the POS appearance on this device, across operator and business changes.
class ThemeSettings {
  ThemeSettings({this.storage = const FlutterSecureStorage()});

  static const storageKey = 'emenu.pos.theme.v1';
  final FlutterSecureStorage storage;

  ThemeSelection _selection = const ThemeSelection();
  ThemeSelection get selection => _selection;

  Future<void> restore() async {
    try {
      final stored = await storage.read(key: storageKey);
      if (stored == null) return;
      final data = jsonDecode(stored);
      if (data is! Map) return;
      final custom = switch (data['custom']) {
        [final int primary, final int accent, final int background]
            when [
              primary,
              accent,
              background,
            ].every((color) => color >= 0xff000000 && color <= 0xffffffff) =>
          (
            primary: Color(primary),
            accent: Color(accent),
            background: Color(background),
          ),
        _ => null,
      };
      final name = data['preset'];
      final preset = PosThemePreset.values
          .where((option) => option.name == name)
          .firstOrNull;
      _selection = ThemeSelection(
        preset: name == 'custom' && custom != null
            ? null
            : preset ?? PosThemePreset.original,
        custom: custom,
      );
    } on FormatException {
      _selection = const ThemeSelection();
    } on PlatformException {
      _selection = const ThemeSelection();
    }
  }

  Future<void> save(ThemeSelection selection) async {
    await storage.write(
      key: storageKey,
      value: jsonEncode({
        'preset': selection.preset?.name ?? 'custom',
        if (selection.custom case final custom?)
          'custom': [
            custom.primary.toARGB32(),
            custom.accent.toARGB32(),
            custom.background.toARGB32(),
          ],
      }),
    );
    _selection = selection;
  }
}
