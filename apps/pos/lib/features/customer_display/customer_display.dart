import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/currency_format.dart';
import '../../core/pos_api.dart';
import 'customer_display_models.dart';
import 'customer_display_platform.dart';

part 'widgets/customer_display_promotion.dart';
part 'widgets/customer_display_order.dart';
part 'widgets/customer_display_payment.dart';
part 'customer_display_style.dart';

/// Runs in its own engine. Never initializes the cashier app or its database.
class CustomerDisplayApp extends StatefulWidget {
  const CustomerDisplayApp({super.key});
  @override
  State<CustomerDisplayApp> createState() => _CustomerDisplayAppState();
}

class _CustomerDisplayAppState extends State<CustomerDisplayApp> {
  Json data = {'mode': 'idle'};
  String? lastError;
  void Function(FlutterErrorDetails)? previousErrorHandler;
  @override
  void initState() {
    super.initState();
    previousErrorHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      lastError = details.exceptionAsString();
      previousErrorHandler?.call(details);
    };
    NativeCustomerDisplay.channel.setMethodCallHandler((call) async {
      if (call.method == 'state' && mounted && call.arguments is Map) {
        setState(() => data = jsonObject(call.arguments));
      }
      if (call.method == 'status') {
        await WidgetsBinding.instance.endOfFrame;
        final view = WidgetsBinding.instance.platformDispatcher.views.first;
        return {
          'mode': data['mode'],
          'width': view.physicalSize.width,
          'height': view.physicalSize.height,
          'last_error': lastError,
          'video_playing': _videoStates.values.any((playing) => playing),
          'video_error': _videoError,
        };
      }
      if (call.method == 'stopMedia') {
        final pending = <Future<void>>[
          ..._videoDisposals.values,
          for (final player in _videoPlayers.values.toList())
            _releaseVideoPlayer(player),
        ];
        if (mounted) setState(() => data = {...data, 'media': <dynamic>[]});
        await Future.wait(pending);
      }
    });
    unawaited(_ready());
  }

  Future<void> _ready() async {
    final state = await NativeCustomerDisplay.channel
        .invokeMapMethod<String, dynamic>('ready');
    if (mounted && state != null) setState(() => data = state);
  }

  @override
  void dispose() {
    NativeCustomerDisplay.channel.setMethodCallHandler(null);
    FlutterError.onError = previousErrorHandler;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: data['language'] == 'km' ? 'Battambang' : null,
      colorScheme: ColorScheme.fromSeed(seedColor: _emerald),
    ),
    home: Scaffold(body: CustomerDisplayView(data: data)),
  );
}

const _emerald = Color(0xFF124D42);
final _videoStates = <int, bool>{};
final _videoPlayers = <int, Player>{};
final _videoDisposals = <int, Future<void>>{};
String? _videoError;

Future<void> _releaseVideoPlayer(Player player) {
  final id = player.hashCode;
  final pending = _videoDisposals[id];
  if (pending != null) return pending;
  if (_videoPlayers.remove(id) == null) return Future<void>.value();
  _videoStates.remove(id);
  final disposal = Future<void>.sync(() => player.dispose()).whenComplete(() {
    _videoDisposals.remove(id);
  });
  _videoDisposals[id] = disposal;
  return disposal;
}

String customerDisplayText(Json data, String key) {
  final settings = data['settings'];
  final appearance = settings is Map ? settings['appearance'] : null;
  final custom = appearance is Map ? appearance['message_$key'] : null;
  if (custom is String && custom.trim().isNotEmpty) {
    final text = custom.trim();
    return text.substring(0, text.length.clamp(0, 300));
  }
  const labels = <String, (String, String)>{
    'welcome': ('សូមស្វាគមន៍', 'A little joy, just for you.'),
    'welcome_hint': (
      'រីករាយនឹងពេលវេលារបស់អ្នកជាមួយយើង',
      'Make yourself at home. We’ll take care of the rest.',
    ),
    'order': ('ការបញ្ជាទិញរបស់អ្នក', 'Your order'),
    'order_hint': (
      'រៀបចំដោយយកចិត្តទុកដាក់',
      'Made with care. Enjoy every moment.',
    ),
    'total': ('សរុប', 'Total'),
    'subtotal': ('សរុបរង', 'Subtotal'),
    'discount': ('បញ្ចុះតម្លៃ', 'Savings'),
    'tax': ('ពន្ធ', 'Tax'),
    'scan': ('ស្កេនដើម្បីទូទាត់', 'Scan. Pay. Enjoy.'),
    'scan_hint': (
      'សូមទូទាត់តាម QR និងបញ្ជាក់ជាមួយបុគ្គលិក',
      'Scan with your banking app and confirm with our team.',
    ),
    'qr_missing': (
      'សូមសួរបុគ្គលិកសម្រាប់ QR ទូទាត់',
      'Our team will help you with payment.',
    ),
    'thank_you': ('សូមអរគុណ!', 'Thank you!'),
    'thank_you_hint': (
      'យើងសង្ឃឹមថានឹងជួបអ្នកម្តងទៀត',
      'It was a pleasure serving you. See you again soon.',
    ),
    'paid': ('បានទូទាត់', 'Payment complete'),
    'received': ('បានទទួល', 'Received'),
    'change': ('ប្រាក់អាប់', 'Your change'),
    'video': (
      'មើលវីដេអូនៅអេក្រង់អតិថិជន',
      'Video plays on the customer screen',
    ),
  };
  final label = labels[key];
  return label == null
      ? key
      : data['language'] == 'km'
      ? label.$1
      : label.$2;
}

String _money(Object? amount, String currency) => const CurrencyFormatting()
    .formatMinor((amount as num? ?? 0).toInt(), currency);

class CustomerDisplayView extends StatelessWidget {
  const CustomerDisplayView({
    super.key,
    required this.data,
    this.preview = false,
  });
  final Json data;
  final bool preview;
  @override
  Widget build(BuildContext context) {
    final config = CustomerDisplaySettings.fromJson(data['settings']);
    final s = _DisplayStyle(
      config.appearance,
      data['language'] as String? ?? 'en',
    );
    return _DisplayTheme(
      style: s,
      child: Theme(
        data: s.theme(),
        child: LayoutBuilder(
          builder: (context, box) {
            final size = box.biggest;
            final compact = size.width < 600 || size.height < 500;
            final mode = data['mode'] as String? ?? 'idle';
            final split =
                mode == 'order' &&
                config.layout == 'automatic' &&
                size.width >= s.n('split_min_width') &&
                size.height >= 600;
            final padding = s.padding(size, screen: true);
            final gap = s.gap(size);
            final availableWidth = math.max(
              0.0,
              size.width - padding * 2 - gap,
            );
            final orderWidth =
                (availableWidth * s.n('order_width_percent') / 100)
                    .clamp(
                      math.min(320.0, availableWidth / 2),
                      math.max(
                        0.0,
                        availableWidth - math.min(320.0, availableWidth / 2),
                      ),
                    )
                    .toDouble();
            final promotion = _Promotion(data: data, preview: preview);
            final order = _OrderPanel(data: data);
            final showHeader =
                s.flag('show_header') &&
                (s.flag('show_logo') ||
                    s.flag('show_business_name') ||
                    s.flag('show_header_badge'));
            return ColoredBox(
              key: const ValueKey('customer-display-background'),
              color: s.c('background'),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (data['background'] is String)
                    Opacity(
                      opacity: s.n('background_image_opacity'),
                      child: Image.file(
                        File(data['background'] as String),
                        fit: s.value('background_image_fit') == 'contain'
                            ? BoxFit.contain
                            : BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  SafeArea(
                    child: Padding(
                      padding: EdgeInsets.all(padding),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (showHeader) ...[
                            Row(
                              children: [
                                if (s.flag('show_logo') &&
                                    data['logo'] is String)
                                  Padding(
                                    padding: EdgeInsets.only(right: gap * .5),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        math.min(s.n('radius'), 12),
                                      ),
                                      child: Image.file(
                                        File(data['logo'] as String),
                                        width: math.min(
                                          s.n('logo_size'),
                                          size.height * .15,
                                        ),
                                        height: math.min(
                                          s.n('logo_size'),
                                          size.height * .15,
                                        ),
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, _, _) => Icon(
                                          Icons.restaurant,
                                          color: s.c('primary'),
                                        ),
                                      ),
                                    ),
                                  ),
                                Expanded(
                                  child: s.flag('show_business_name')
                                      ? Align(
                                          alignment: switch (s.value(
                                            'header_alignment',
                                          )) {
                                            'center' => Alignment.center,
                                            'right' => Alignment.centerRight,
                                            _ => Alignment.centerLeft,
                                          },
                                          child: ConstrainedBox(
                                            constraints: BoxConstraints(
                                              maxHeight: size.height * .12,
                                            ),
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Text(
                                                data['business'] as String? ??
                                                    'Welcome',
                                                maxLines: 1,
                                                style: s.text(
                                                  'business_size',
                                                  heading: true,
                                                  compact: compact,
                                                ),
                                              ),
                                            ),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                                if (s.flag('show_header_badge'))
                                  Padding(
                                    padding: EdgeInsets.only(left: gap * .5),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: s
                                            .c('primary')
                                            .withValues(alpha: .08),
                                        borderRadius: BorderRadius.circular(30),
                                      ),
                                      child: Icon(
                                        mode == 'success'
                                            ? Icons.check_circle_outline
                                            : Icons.favorite_border,
                                        size: compact ? 18 : 22,
                                        color: s.c('primary'),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            SizedBox(height: gap),
                          ],
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: Duration(
                                milliseconds: s.n('transition_ms').round(),
                              ),
                              child: KeyedSubtree(
                                key: ValueKey(mode),
                                child: switch (mode) {
                                  'order' =>
                                    split
                                        ? Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children:
                                                s.value('order_position') ==
                                                    'left'
                                                ? [
                                                    SizedBox(
                                                      width: orderWidth,
                                                      child: order,
                                                    ),
                                                    SizedBox(width: gap),
                                                    Expanded(child: promotion),
                                                  ]
                                                : [
                                                    Expanded(child: promotion),
                                                    SizedBox(width: gap),
                                                    SizedBox(
                                                      width: orderWidth,
                                                      child: order,
                                                    ),
                                                  ],
                                          )
                                        : order,
                                  'payment' => _PaymentPanel(data: data),
                                  'success' => _SuccessPanel(data: data),
                                  _ => promotion,
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
