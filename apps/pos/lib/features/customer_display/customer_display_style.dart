part of 'customer_display.dart';

class _DisplayTheme extends InheritedWidget {
  const _DisplayTheme({required this.style, required super.child});
  final _DisplayStyle style;
  @override
  bool updateShouldNotify(_DisplayTheme oldWidget) => oldWidget.style != style;
}

_DisplayStyle _style(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<_DisplayTheme>()!.style;

class _DisplayStyle {
  _DisplayStyle(this.appearance, this.language);
  final CustomerDisplayAppearance appearance;
  final String language;
  Color c(String key) =>
      Color(int.parse('FF${appearance.text(key).substring(1)}', radix: 16));
  double n(String key) => appearance.number(key);
  bool flag(String key) => appearance.flag(key);
  String value(String key) => appearance.text(key);
  String? family(String key) => switch (value(key)) {
    'noto_sans' => 'Noto Sans',
    'noto_khmer' => 'Noto Sans Khmer',
    'battambang' => 'Battambang',
    'arimo' => 'Arimo',
    'moul' => 'Moul',
    'system' => null,
    _ => language == 'km' ? 'Battambang' : 'Noto Sans',
  };
  TextAlign get alignment => switch (value('message_alignment')) {
    'left' => TextAlign.left,
    'right' => TextAlign.right,
    _ => TextAlign.center,
  };
  CrossAxisAlignment get crossAlignment => switch (alignment) {
    TextAlign.left => CrossAxisAlignment.start,
    TextAlign.right => CrossAxisAlignment.end,
    _ => CrossAxisAlignment.center,
  };
  Alignment get boxAlignment => switch (alignment) {
    TextAlign.left => Alignment.centerLeft,
    TextAlign.right => Alignment.centerRight,
    _ => Alignment.center,
  };
  double size(String role, {bool compact = false}) =>
      n(role) * n('font_scale') * (compact ? .85 : 1);
  FontWeight weight(String key) =>
      FontWeight.values[(int.parse(value(key)) ~/ 100 - 1).clamp(0, 8)];
  TextStyle text(
    String role, {
    Color? color,
    bool heading = false,
    bool compact = false,
    FontWeight? defaultWeight,
  }) => TextStyle(
    fontFamily: family(heading ? 'heading_font' : 'body_font'),
    fontFamilyFallback: const ['Noto Sans Khmer', 'Battambang'],
    fontSize: size(role, compact: compact),
    height: n('line_height'),
    letterSpacing: n('letter_spacing'),
    fontWeight: heading
        ? weight('heading_weight')
        : value('body_weight') == '400'
        ? (defaultWeight ?? FontWeight.w400)
        : weight('body_weight'),
    color: color ?? c('text'),
  );
  double padding(Size size, {bool screen = false}) => math.min(
    n(screen ? 'screen_padding' : 'card_padding') *
        (size.width < 600 || size.height < 500 ? (screen ? .5 : .6) : 1),
    math.min(size.width, size.height) * .09,
  );
  double gap(Size size) =>
      math.min(n('gap'), math.min(size.width, size.height) * .05);
  BoxDecoration card({Color? color}) => BoxDecoration(
    color: color ?? c('surface'),
    borderRadius: BorderRadius.circular(n('radius')),
    border: n('border_width') > 0
        ? Border.all(color: c('border'), width: n('border_width'))
        : null,
    boxShadow: n('shadow') > 0
        ? [
            BoxShadow(
              color: Colors.black.withValues(alpha: .14),
              blurRadius: n('shadow') * 2,
              offset: Offset(0, n('shadow') * .3),
            ),
          ]
        : null,
  );
  ThemeData theme() => ThemeData(
    useMaterial3: true,
    fontFamily: family('body_font'),
    fontFamilyFallback: const ['Noto Sans Khmer', 'Battambang'],
    colorScheme: ColorScheme.fromSeed(
      seedColor: c('primary'),
      brightness: c('background').computeLuminance() < .2
          ? Brightness.dark
          : Brightness.light,
    ),
    textTheme: TextTheme(bodyMedium: text('body_size')),
  );
}

class _DisplayHeading extends StatelessWidget {
  const _DisplayHeading(
    this.label, {
    required this.role,
    this.color,
    this.height,
  });
  final String label, role;
  final Color? color;
  final double? height;
  @override
  Widget build(BuildContext context) {
    final s = _style(context);
    final text = Text(
      label,
      textAlign: s.alignment,
      style: s.text(role, color: color, heading: true),
    );
    return height == null
        ? text
        : SizedBox(
            height: height,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: s.boxAlignment,
              child: text,
            ),
          );
  }
}
