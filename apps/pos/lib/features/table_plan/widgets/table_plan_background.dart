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
        final brick = background == TablePlanBackground.brick;
        final width = brick ? 100.0 : 80.0, height = brick ? 38.0 : 80.0;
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
              ..color = Colors.brown.withValues(
                alpha: random.nextDouble() * .07,
              );
            canvas.drawRRect(
              RRect.fromRectAndRadius(rect, const Radius.circular(2)),
              paint,
            );
            paint
              ..style = PaintingStyle.stroke
              ..color = Colors.white.withValues(alpha: .6);
            canvas.drawRRect(
              RRect.fromRectAndRadius(rect, const Radius.circular(2)),
              paint,
            );
          }
        }
      case TablePlanBackground.concrete:
      case TablePlanBackground.terrazzo:
      case TablePlanBackground.garden:
        final terrazzo = background == TablePlanBackground.terrazzo;
        final garden = background == TablePlanBackground.garden;
        for (var y = 0.0; y < size.height; y += 40) {
          for (var x = 0.0; x < size.width; x += 40) {
            final point = Offset(
              x + random.nextDouble() * 40,
              y + random.nextDouble() * 40,
            );
            paint
              ..style = PaintingStyle.fill
              ..color = (garden ? Colors.green.shade900 : Colors.brown)
                  .withValues(alpha: terrazzo ? .12 : .06);
            if (terrazzo) {
              final path = Path()
                ..moveTo(point.dx, point.dy)
                ..relativeLineTo(6, -2)
                ..relativeLineTo(-1, 5)
                ..close();
              canvas.drawPath(path, paint);
              canvas.drawCircle(
                point + const Offset(15, 12),
                2.5,
                paint..color = Colors.blueGrey.withValues(alpha: .15),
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
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(TablePlanBackgroundPainter oldDelegate) =>
      oldDelegate.background != background || oldDelegate.plain != plain;
}
