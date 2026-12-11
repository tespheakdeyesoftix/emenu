import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/seating_labels.dart';
import '../booking_controller.dart';
import '../booking_model.dart';

class BookingUnassignDialog extends StatefulWidget {
  const BookingUnassignDialog({
    super.key,
    required this.controller,
    required this.booking,
  });

  final BookingController controller;
  final Booking booking;

  static Future<void> open(
    BuildContext context,
    BookingController controller,
    Booking booking,
  ) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        BookingUnassignDialog(controller: controller, booking: booking),
  );

  @override
  State<BookingUnassignDialog> createState() => _BookingUnassignDialogState();
}

class _BookingUnassignDialogState extends State<BookingUnassignDialog> {
  bool saving = false;
  BookingSeatingIssue? issue;

  Future<void> unassign() async {
    if (saving) return;
    setState(() {
      saving = true;
      issue = null;
    });
    try {
      await widget.controller.saveSeating(widget.booking, null, const []);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        saving = false;
        issue = widget.controller.seatingError(error);
      });
    }
  }

  void reloadBooking() {
    Navigator.of(context).pop();
    widget.controller.loadDetail(widget.booking.id);
  }

  @override
  Widget build(BuildContext context) {
    final blocked = issue?.blocked == true;
    final stale = issue?.reloadBooking == true;
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        scrollable: true,
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 420),
        title: Text(context.seatingText('bk_unassign_tables')),
        content: Semantics(
          liveRegion: issue != null,
          child: Text(issue?.message ?? context.seatingText('bk_unassign_message')),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.of(context).pop(),
            child: Text((blocked ? 'close' : 'cancel').tr),
          ),
          if (!blocked)
            FilledButton(
              onPressed: saving
                  ? null
                  : stale
                  ? reloadBooking
                  : unassign,
              child: saving
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      context.seatingText(stale ? 'bk_reload_booking' : 'bk_unassign_tables'),
                    ),
            ),
        ],
      ),
    );
  }
}
