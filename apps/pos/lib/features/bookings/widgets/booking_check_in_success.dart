import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/seating_labels.dart';
import '../../../core/pos_api.dart';

class BookingCheckInSuccess extends StatefulWidget {
  const BookingCheckInSuccess({
    super.key,
    required this.table,
    required this.openOrder,
  });

  final String table;
  final Future<bool> Function(bool Function() current) openOrder;

  @override
  State<BookingCheckInSuccess> createState() => _BookingCheckInSuccessState();
}

class _BookingCheckInSuccessState extends State<BookingCheckInSuccess> {
  bool _opening = false;
  String? _error;

  Future<void> _open() async {
    final route = ModalRoute.of<bool>(context);
    bool current() => mounted && route?.isActive == true;
    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      final opened = await widget.openOrder(current);
      if (!current()) return;
      if (opened) {
        if (route!.isCurrent) {
          Navigator.of(context).pop(true);
        } else {
          route.navigator?.removeRoute(route, true);
        }
      } else {
        setState(() => _error = 'bk_checkin_order_open_failed'.tr);
      }
    } catch (error) {
      if (!current()) return;
      setState(() {
        _error = switch (error) {
          FormatException() => error.message.tr,
          PosApiError() => error.message,
          _ => 'bk_checkin_order_open_failed'.tr,
        };
      });
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_opening,
    child: AlertDialog(
      constraints: const BoxConstraints(maxWidth: 460),
      scrollable: true,
      icon: Icon(
        Icons.check_circle_outline,
        color: Theme.of(context).colorScheme.primary,
      ),
      title: Text('bk_checkin_success'.tr),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          Text(
            context.seatingText('bk_checkin_next_step', {'table': widget.table}),
            textAlign: TextAlign.center,
          ),
          if (_error case final message?)
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
      actions: [
        FilledButton.icon(
          onPressed: _opening ? null : _open,
          icon: _opening
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.receipt_long_outlined),
          label: Text('bk_checkin_view_submit'.tr),
        ),
      ],
    ),
  );
}
