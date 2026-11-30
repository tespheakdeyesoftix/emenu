import 'package:flutter/material.dart';
import 'package:get/get.dart' show Trans;

class TicketSampleButton extends StatefulWidget {
  const TicketSampleButton({super.key, required this.onPrint});
  final Future<bool> Function()? onPrint;

  @override
  State<TicketSampleButton> createState() => _TicketSampleButtonState();
}

class _TicketSampleButtonState extends State<TicketSampleButton> {
  bool printing = false;

  Future<void> printSample() async {
    if (printing) return;
    setState(() => printing = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (await widget.onPrint!() && messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('ticket_sample_sent'.tr)),
        );
      }
    } catch (error) {
      if (messenger.mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              error is FormatException ? error.message : error.toString(),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => printing = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: printing || widget.onPrint == null ? null : printSample,
    icon: printing
        ? const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.print_outlined),
    label: Text('receipt_print_sample'.tr),
  );
}
