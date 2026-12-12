import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/app_theme.dart';
import '../therapist_model.dart';
import 'therapist_colors.dart';

class TherapistServiceProgress extends StatefulWidget {
  const TherapistServiceProgress({super.key, required this.timing});

  final TherapistServiceTiming timing;

  @override
  State<TherapistServiceProgress> createState() =>
      _TherapistServiceProgressState();
}

class _TherapistServiceProgressState extends State<TherapistServiceProgress> {
  Timer? _timer;
  int _remaining = 0;

  @override
  void initState() {
    super.initState();
    _startClock();
  }

  @override
  void didUpdateWidget(covariant TherapistServiceProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.timing.startedAt != widget.timing.startedAt ||
        oldWidget.timing.plannedMinutes != widget.timing.plannedMinutes) {
      _startClock();
    }
  }

  void _startClock() {
    _timer?.cancel();
    _remaining = widget.timing.remainingSeconds(DateTime.now());
    if (_remaining == 0) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final remaining = widget.timing.remainingSeconds(DateTime.now());
      if (remaining != _remaining) setState(() => _remaining = remaining);
      if (remaining == 0) timer.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = switch (_remaining) {
      0 => theme.colorScheme.error,
      <= 300 =>
        theme.brightness == Brightness.dark
            ? Colors.amber.shade200
            : AppColors.warning,
      _ => therapistAssignedColor(theme),
    };
    final hours = _remaining ~/ 3600;
    final minutes = '${_remaining ~/ 60 % 60}'.padLeft(2, '0');
    final seconds = '${_remaining % 60}'.padLeft(2, '0');
    final time = hours == 0 ? '$minutes:$seconds' : '$hours:$minutes:$seconds';
    final label = _remaining == 0
        ? 'therapist_time_up'.tr
        : 'therapist_time_remaining'.trParams({'time': time});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 5,
      children: [
        Text(
          label,
          style: theme.textTheme.labelLarge?.copyWith(
            color: accent,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        LinearProgressIndicator(
          value: _remaining / (widget.timing.plannedMinutes * 60),
          color: accent,
          backgroundColor: accent.withValues(alpha: .15),
          borderRadius: BorderRadius.circular(6),
          minHeight: 6,
        ),
      ],
    );
  }
}
