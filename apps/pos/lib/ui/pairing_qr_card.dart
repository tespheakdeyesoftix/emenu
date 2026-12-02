import 'dart:async';
import 'dart:math' as math;

import 'package:barcode/barcode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../core/store_transport.dart';

class PairingQrCard extends StatefulWidget {
  const PairingQrCard({
    super.key,
    required this.invitation,
    required this.expiresAt,
    required this.isAvailable,
  });
  final StoreInvitation invitation;
  final DateTime expiresAt;
  final bool Function() isAvailable;

  @override
  State<PairingQrCard> createState() => _PairingQrCardState();
}

class _PairingQrCardState extends State<PairingQrCard> {
  Timer? _timer;
  bool _copied = false;
  bool get _available =>
      DateTime.now().isBefore(widget.expiresAt) && widget.isAvailable();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_available) return Text('pairing_code_unavailable'.tr);
    final seconds = widget.expiresAt
        .difference(DateTime.now())
        .inSeconds
        .clamp(0, 300);
    final time =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('pairing_show_hint'.tr, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: AspectRatio(
              aspectRatio: 1,
              child: Semantics(
                label: 'pairing_qr_label'.tr,
                image: true,
                child: CustomPaint(
                  key: const ValueKey('pairing-qr'),
                  painter: PairingQrPainter(
                    widget.invitation.encode(),
                    MediaQuery.devicePixelRatioOf(context),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'pairing_remaining'.trParams({'time': time}),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.copy),
          label: Text((_copied ? 'copied' : 'copy_code').tr),
          onPressed: () async {
            if (!_available) return;
            await Clipboard.setData(
              ClipboardData(text: widget.invitation.encode()),
            );
            if (mounted) setState(() => _copied = true);
          },
        ),
      ],
    );
  }
}

/// A four-module quiet border and whole physical pixels keep dense codes sharp.
class PairingQrPainter extends CustomPainter {
  PairingQrPainter(this.code, this.pixelRatio)
    : bars = Barcode.qrCode()
          .make(code, width: 1, height: 1, drawText: false)
          .whereType<BarcodeBar>()
          .where((bar) => bar.black)
          .toList();
  final String code;
  final double pixelRatio;
  final List<BarcodeBar> bars;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final modules = (1 / bars.first.height).round();
    final dots =
        (math.min(size.width, size.height) * pixelRatio / (modules + 8))
            .floor();
    if (dots < 1) return;
    final symbol = dots * modules;
    final left = ((size.width * pixelRatio - symbol) / 2).floor();
    final top = ((size.height * pixelRatio - symbol) / 2).floor();
    final ink = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    for (final bar in bars) {
      canvas.drawRect(
        Rect.fromLTRB(
          (left + (bar.left * symbol).round()) / pixelRatio,
          (top + (bar.top * symbol).round()) / pixelRatio,
          (left + ((bar.left + bar.width) * symbol).round()) / pixelRatio,
          (top + ((bar.top + bar.height) * symbol).round()) / pixelRatio,
        ),
        ink,
      );
    }
  }

  @override
  bool shouldRepaint(PairingQrPainter oldDelegate) =>
      code != oldDelegate.code || pixelRatio != oldDelegate.pixelRatio;
}
