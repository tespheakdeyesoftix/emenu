import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../table_plan_models.dart';

Color tablePlanBackgroundColor(TablePlanBackground background, Color plain) =>
    switch (background) {
      TablePlanBackground.plain => plain,
      TablePlanBackground.wood => const Color(0xffe8dac4),
      TablePlanBackground.tile => const Color(0xffeeece6),
      TablePlanBackground.brick => const Color(0xffe3d5ce),
      TablePlanBackground.concrete => const Color(0xffe2e3e1),
      TablePlanBackground.terrazzo => const Color(0xfff0ebe3),
      TablePlanBackground.garden => const Color(0xffdce5d5),
      TablePlanBackground.krama => const Color(0xff8c3540),
      TablePlanBackground.lotus => const Color(0xff374a58),
      TablePlanBackground.hol => const Color(0xff3d3159),
      TablePlanBackground.terracotta => const Color(0xff8b3c2d),
      TablePlanBackground.cobalt => const Color(0xff2255a4),
      TablePlanBackground.emerald => const Color(0xff176952),
      TablePlanBackground.plum => const Color(0xff713869),
      TablePlanBackground.amber => const Color(0xffbe731e),
      TablePlanBackground.ruby => const Color(0xff90324e),
    };

/// Lightweight, deterministic patterns in logical canvas coordinates.
/// No remote images or texture downloads are needed, including offline.
class TablePlanBackgroundPainter extends CustomPainter {
  const TablePlanBackgroundPainter(this.background, {required this.plain});
  final TablePlanBackground background;
  final Color plain;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawColor(
      tablePlanBackgroundColor(background, plain),
      BlendMode.srcOver,
    );
    final paint = Paint()..strokeWidth = 1;
    final random = math.Random(42);
    switch (background) {
      case TablePlanBackground.plain:
        break;
      case TablePlanBackground.krama:
        _paintKrama(canvas, size, paint);
      case TablePlanBackground.lotus:
        _paintLotus(canvas, size, paint);
      case TablePlanBackground.hol:
        _paintHol(canvas, size, paint);
      case TablePlanBackground.wood:
        for (var row = 0; row * 42 < size.height; row++) {
          final y = row * 42.0;
          for (var x = -(row % 3) * 60.0; x < size.width; x += 180) {
            paint
              ..style = PaintingStyle.fill
              ..color = Colors.brown.withValues(
                alpha: .025 + random.nextDouble() * .045,
              );
            canvas.drawRect(Rect.fromLTWH(x, y, 180, 42), paint);
            paint
              ..style = PaintingStyle.stroke
              ..color = Colors.brown.withValues(alpha: .16);
            canvas.drawRect(Rect.fromLTWH(x, y, 180, 42), paint);
            paint.color = Colors.brown.withValues(alpha: .07);
            for (var line = 1; line < 4; line++) {
              final path = Path()
                ..moveTo(x + 8, y + line * 10)
                ..cubicTo(
                  x + 60,
                  y + line * 10 - 5,
                  x + 110,
                  y + line * 10 + 5,
                  x + 170,
                  y + line * 10,
                );
              canvas.drawPath(path, paint);
            }
          }
        }
      case TablePlanBackground.tile:
      case TablePlanBackground.brick:
      case TablePlanBackground.terracotta:
        final terracotta = background == TablePlanBackground.terracotta;
        final brick = background != TablePlanBackground.tile;
        final width = terracotta
            ? 68.0
            : brick
            ? 100.0
            : 80.0;
        final height = terracotta
            ? 24.0
            : brick
            ? 38.0
            : 80.0;
        const brickTones = [
          Color(0xffc66a4a),
          Color(0xffb95738),
          Color(0xffd17550),
        ];
        for (var row = 0; row * height < size.height; row++) {
          for (
            var x = brick && row.isOdd ? -width / 2 : 0.0;
            x < size.width;
            x += width
          ) {
            final rect = Rect.fromLTWH(
              x + 2,
              row * height + 2,
              width - 4,
              height - 4,
            );
            paint
              ..style = PaintingStyle.fill
              ..color = terracotta
                  ? brickTones[random.nextInt(brickTones.length)]
                  : Colors.brown.withValues(alpha: random.nextDouble() * .07);
            canvas.drawRRect(
              RRect.fromRectAndRadius(rect, const Radius.circular(2)),
              paint,
            );
            paint
              ..style = PaintingStyle.stroke
              ..color = terracotta
                  ? const Color(0xffdf8e6e)
                  : Colors.white.withValues(alpha: .6);
            canvas.drawRRect(
              RRect.fromRectAndRadius(rect, const Radius.circular(2)),
              paint,
            );
          }
        }
      case TablePlanBackground.concrete:
      case TablePlanBackground.terrazzo:
      case TablePlanBackground.garden:
      case TablePlanBackground.ruby:
        final terrazzo = background == TablePlanBackground.terrazzo;
        final garden = background == TablePlanBackground.garden;
        final ruby = background == TablePlanBackground.ruby;
        final step = ruby ? 28.0 : 40.0;
        for (var y = 0.0; y < size.height; y += step) {
          for (var x = 0.0; x < size.width; x += step) {
            final point = Offset(
              x + random.nextDouble() * step,
              y + random.nextDouble() * step,
            );
            paint
              ..style = PaintingStyle.fill
              ..color = (garden ? Colors.green.shade900 : Colors.brown)
                  .withValues(alpha: terrazzo ? .12 : .06);
            if (terrazzo || ruby) {
              if (ruby) paint.color = const Color(0xffffd080);
              final path = Path()
                ..moveTo(point.dx, point.dy)
                ..relativeLineTo(6, -2)
                ..relativeLineTo(-1, 5)
                ..close();
              canvas.drawPath(path, paint);
              canvas.drawCircle(
                point + const Offset(15, 12),
                2.5,
                paint
                  ..color = ruby
                      ? const Color(0xfff9bbb0)
                      : Colors.blueGrey.withValues(alpha: .15),
              );
            } else if (garden) {
              paint
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1;
              canvas.drawLine(point, point + const Offset(-3, -7), paint);
              canvas.drawLine(point, point + const Offset(3, -9), paint);
            } else {
              canvas.drawCircle(point, .6 + random.nextDouble() * 1.8, paint);
            }
          }
        }
      case TablePlanBackground.cobalt:
        const tileSize = 26.0;
        paint.color = const Color(0xff387bc8);
        for (var row = 0; row * tileSize < size.height; row++) {
          for (
            var column = row % 2;
            column * tileSize < size.width;
            column += 2
          ) {
            canvas.drawRect(
              Rect.fromLTWH(
                column * tileSize,
                row * tileSize,
                tileSize,
                tileSize,
              ),
              paint,
            );
          }
        }
      case TablePlanBackground.emerald:
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = const Color(0xff61b596);
        for (var y = 1.0; y <= size.height + 10; y += 20) {
          final chevron = Path()..moveTo(0, y);
          for (var x = 0.0; x < size.width; x += 40) {
            chevron
              ..lineTo(x + 20, y - 10)
              ..lineTo(x + 40, y);
          }
          canvas.drawPath(chevron, paint);
        }
      case TablePlanBackground.plum:
      case TablePlanBackground.amber:
        final stripes = background == TablePlanBackground.amber;
        const spacing = 34.0;
        paint
          ..strokeWidth = stripes ? 8 : 1.8
          ..color = stripes ? const Color(0xfff1b751) : const Color(0xffbd7ba8);
        final extension = (size.height / spacing).ceil() * spacing;
        for (var x = -extension; x <= size.width + extension; x += spacing) {
          canvas.drawLine(
            Offset(x, 0),
            Offset(x + size.height, size.height),
            paint,
          );
          if (!stripes) {
            canvas.drawLine(
              Offset(x, 0),
              Offset(x - size.height, size.height),
              paint,
            );
          }
        }
    }
    canvas.restore();
  }

  void _paintKrama(Canvas canvas, Size size, Paint paint) {
    const thread = Color(0x8aefc8b0);
    for (final (start, width) in [(4.0, 10.0), (17.0, 1.5), (21.0, 1.5)]) {
      paint.color = width == 10 ? thread : const Color(0x72f4dfc7);
      for (var x = start; x < size.width; x += 38) {
        canvas.drawRect(Rect.fromLTWH(x, 0, width, size.height), paint);
      }
      for (var y = start; y < size.height; y += 38) {
        canvas.drawRect(Rect.fromLTWH(0, y, size.width, width), paint);
      }
    }
  }

  void _paintLotus(Canvas canvas, Size size, Paint paint) {
    final petal = Path()
      ..moveTo(0, -2.5)
      ..cubicTo(-5, -6, -3.5, -12, 0, -15)
      ..cubicTo(3.5, -12, 5, -6, 0, -2.5)
      ..close();
    final lotus = Path();
    for (var i = 0; i < 8; i++) {
      lotus.addPath(
        petal,
        Offset.zero,
        matrix4: Matrix4.rotationZ(i * math.pi / 4).storage,
      );
    }
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..color = const Color(0xffc9ad80);
    for (var y = 21.0; y < size.height + 15; y += 42) {
      for (var x = 22.0; x < size.width + 15; x += 44) {
        canvas.save();
        canvas.translate(x, y);
        canvas.drawPath(lotus, paint);
        canvas.drawCircle(Offset.zero, 2, paint);
        canvas.restore();
      }
    }
  }

  void _paintHol(Canvas canvas, Size size, Paint paint) {
    final diamond = Path();
    for (var row = -4; row <= 4; row++) {
      final halfWidth = (5 - row.abs()) * 2.0;
      diamond.addRect(
        Rect.fromLTWH(-halfWidth, row * 2.4 - 1.2, halfWidth * 2, 2.4),
      );
    }
    for (var row = 0; row * 22.0 < size.height + 11; row++) {
      final y = row * 22.0;
      for (var x = row.isEven ? 0.0 : 21.0; x < size.width + 10; x += 42) {
        canvas.save();
        canvas.translate(x, y);
        canvas.drawPath(diamond, paint..color = const Color(0xffcb9566));
        canvas.drawRect(
          const Rect.fromLTWH(-2, -2, 4, 4),
          paint..color = const Color(0xfff4cf9b),
        );
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(TablePlanBackgroundPainter oldDelegate) =>
      oldDelegate.background != background || oldDelegate.plain != plain;
}
