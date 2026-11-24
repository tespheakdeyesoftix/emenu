import 'dart:async';

import 'package:flutter/material.dart';

String tableElapsedLabel(DateTime openedAt, DateTime now) {
  final elapsed = now.difference(openedAt);
  final totalMinutes = elapsed.isNegative ? 0 : elapsed.inMinutes;
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (hours == 0) return '${minutes}mn';
  return '${hours}h:${minutes.toString().padLeft(2, '0')}mn';
}

class TableElapsedClock extends StatefulWidget {
  const TableElapsedClock({super.key, required this.builder});

  final Widget Function(BuildContext, DateTime) builder;

  @override
  State<TableElapsedClock> createState() => _TableElapsedClockState();
}

class _TableElapsedClockState extends State<TableElapsedClock> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, DateTime.now());
}
