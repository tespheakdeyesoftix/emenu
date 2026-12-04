import 'package:flutter/material.dart';

import 'cart_colors.dart';

abstract final class AppColors {
  static const canvas = Color(0xfff5f5f5);
  static const ink = Color(0xff171717);
  static const muted = Color(0xff595959);
  static const primary = ink;
  static const success = Color(0xff15803d);
  static const warning = Color(0xffbf4b00);
  static const secondary = Color(0xfff5f5f5);
  static const secondaryContainer = secondary;
  static const onSecondaryContainer = ink;
  static const line = Color(0xffdddddd);
  static const card = Colors.white;
  static const menuCard = secondary;
  static const selectedCard = Color(0xffe8e8e8);
  static const cardOutline = line;
  static const cardMuted = muted;
}

abstract final class AppTheme {
  static final light = _build(
    _defaultColors,
    canvas: AppColors.canvas,
    cartColors: CartColors(
      infoChip: _defaultColors.secondaryContainer,
      orderHeader: _defaultColors.inverseSurface,
      onOrderHeader: _defaultColors.onInverseSurface,
      compactFooter: Colors.black,
    ),
  );

  static final _defaultColors =
      ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
      ).copyWith(
        primary: AppColors.primary,
        onPrimary: Colors.white,
        primaryContainer: AppColors.selectedCard,
        onPrimaryContainer: AppColors.ink,
        secondary: AppColors.secondary,
        onSecondary: AppColors.ink,
        secondaryContainer: AppColors.secondaryContainer,
        onSecondaryContainer: AppColors.onSecondaryContainer,
        surface: Colors.white,
        onSurface: AppColors.ink,
        onSurfaceVariant: AppColors.muted,
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: const Color(0xfffafafa),
        surfaceContainer: AppColors.secondary,
        surfaceContainerHigh: const Color(0xffefefef),
        surfaceContainerHighest: const Color(0xffe8e8e8),
        outline: const Color(0xff858585),
        outlineVariant: AppColors.line,
        error: const Color(0xffa11930),
        errorContainer: const Color(0xffffe9ed),
        onErrorContainer: const Color(0xff81152a),
        surfaceTint: Colors.transparent,
      );

  static ThemeData colored({
    required Color primary,
    required Color accent,
    required Color background,
  }) {
    ColorScheme fromSeed(Color seed) => ColorScheme.fromSeed(
      seedColor: seed,
      dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
      contrastLevel: .3,
    );
    Color tint(Color color, double strength) =>
        Color.alphaBlend(color.withValues(alpha: strength), Colors.white);

    final controls = fromSeed(primary);
    final accents = fromSeed(accent);
    final colors = controls.copyWith(
      primaryContainer: tint(primary, .13),
      onPrimaryContainer: AppColors.ink,
      secondary: accents.primary,
      onSecondary: accents.onPrimary,
      secondaryContainer: tint(accent, .12),
      onSecondaryContainer: AppColors.ink,
      tertiary: accents.primary,
      onTertiary: accents.onPrimary,
      tertiaryContainer: tint(accent, .18),
      onTertiaryContainer: AppColors.ink,
      surface: tint(background, .035),
      onSurface: AppColors.ink,
      onSurfaceVariant: AppColors.muted,
      surfaceContainerLowest: tint(background, .015),
      surfaceContainerLow: tint(background, .055),
      surfaceContainer: tint(background, .09),
      surfaceContainerHigh: tint(background, .12),
      surfaceContainerHighest: tint(background, .15),
      outline: _defaultColors.outline,
      outlineVariant: tint(background, .22),
      error: _defaultColors.error,
      onError: _defaultColors.onError,
      errorContainer: _defaultColors.errorContainer,
      onErrorContainer: _defaultColors.onErrorContainer,
      surfaceTint: Colors.transparent,
    );
    return _build(
      colors,
      canvas: tint(background, .075),
      cartColors: CartColors(
        infoChip: colors.primaryContainer,
        orderHeader: colors.secondary,
        onOrderHeader: colors.onSecondary,
        compactFooter: colors.primary,
      ),
    );
  }

  static ThemeData _build(
    ColorScheme colors, {
    required Color canvas,
    required CartColors cartColors,
  }) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      fontFamily: 'Noto Sans Khmer',
    );
    final text = base.textTheme
        .apply(bodyColor: colors.onSurface, displayColor: colors.onSurface)
        .copyWith(
          headlineMedium: const TextStyle(
            fontSize: 30,
            height: 1.4,
            fontWeight: FontWeight.w700,
          ),
          headlineSmall: const TextStyle(
            fontSize: 24,
            height: 1.4,
            fontWeight: FontWeight.w700,
          ),
          titleLarge: const TextStyle(
            fontSize: 20,
            height: 1.4,
            fontWeight: FontWeight.w700,
          ),
          titleMedium: const TextStyle(
            fontSize: 16,
            height: 1.45,
            fontWeight: FontWeight.w600,
          ),
          titleSmall: const TextStyle(
            fontSize: 14,
            height: 1.45,
            fontWeight: FontWeight.w600,
          ),
          bodyLarge: const TextStyle(fontSize: 16, height: 1.5),
          bodyMedium: const TextStyle(fontSize: 14, height: 1.5),
          bodySmall: const TextStyle(fontSize: 12, height: 1.5),
          labelLarge: const TextStyle(
            fontSize: 14,
            height: 1.4,
            fontWeight: FontWeight.w600,
          ),
        )
        .apply(
          fontFamily: 'Noto Sans Khmer',
          bodyColor: colors.onSurface,
          displayColor: colors.onSurface,
        );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: colors.outline),
    );
    return base.copyWith(
      extensions: [cartColors],
      scaffoldBackgroundColor: canvas,
      textTheme: text,
      visualDensity: VisualDensity.standard,
      hoverColor: colors.primary.withValues(alpha: .05),
      focusColor: colors.primary.withValues(alpha: .12),
      appBarTheme: AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: colors.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleMedium,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: colors.surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: colors.primary, width: 1.6),
        ),
        errorBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: colors.error),
        ),
        focusedErrorBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: colors.error, width: 1.6),
        ),
        disabledBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: colors.outlineVariant),
        ),
        labelStyle: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
        prefixIconColor: colors.onSurfaceVariant,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: shape,
          textStyle: text.labelLarge,
          disabledBackgroundColor: colors.surfaceContainerHighest,
          disabledForegroundColor: colors.onSurfaceVariant,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: shape,
          side: BorderSide(color: colors.outlineVariant),
          foregroundColor: colors.onSurface,
          backgroundColor: colors.surface,
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: shape,
          textStyle: text.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          foregroundColor: colors.onSurfaceVariant,
        ),
      ),
      cardTheme: CardThemeData(
        color: colors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: colors.outlineVariant),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shadowColor: colors.onSurface.withValues(alpha: .15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium,
        actionsPadding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: colors.surfaceContainerHigh,
        selectedColor: colors.primaryContainer,
        side: BorderSide.none,
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        labelStyle: text.labelLarge?.copyWith(color: colors.onSurface),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      tabBarTheme: TabBarThemeData(
        dividerColor: Colors.transparent,
        indicatorSize: TabBarIndicatorSize.tab,
        indicator: BoxDecoration(
          color: colors.primaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        labelColor: colors.primary,
        unselectedLabelColor: colors.onSurfaceVariant,
        labelStyle: text.labelLarge,
        unselectedLabelStyle: text.labelLarge,
        labelPadding: const EdgeInsets.symmetric(horizontal: 18),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: colors.primaryContainer,
        height: 76,
        elevation: 0,
        labelTextStyle: WidgetStatePropertyAll(
          text.labelMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        shape: shape,
        iconColor: colors.primary,
        titleTextStyle: text.titleSmall,
        subtitleTextStyle: text.bodySmall?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.outlineVariant,
        thickness: 1,
        space: 24,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.onSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: text.bodySmall?.copyWith(color: Colors.white),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colors.primary,
        linearTrackColor: colors.outlineVariant,
      ),
    );
  }
}
