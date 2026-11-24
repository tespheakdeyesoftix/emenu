import 'package:flutter/material.dart';
import 'package:get/get.dart';

typedef CartReason = ({String text, bool remember});

class ReusableReasonField extends StatefulWidget {
  const ReusableReasonField({
    super.key,
    required this.reasons,
    required this.onChanged,
    required this.onForget,
    this.initialReason,
    this.label,
    this.autofocus = false,
    this.rememberLabel,
    this.forgetLabel,
    this.showSavedState = false,
    this.maxLength = 250,
    this.maxLines = 1,
  });

  final List<String> reasons;
  final ValueChanged<CartReason> onChanged;
  final Future<void> Function(String) onForget;
  final CartReason? initialReason;
  final String? label;
  final bool autofocus;
  final String? rememberLabel;
  final String? forgetLabel;
  final bool showSavedState;
  final int maxLength, maxLines;

  @override
  State<ReusableReasonField> createState() => _ReusableReasonFieldState();
}

class _ReusableReasonFieldState extends State<ReusableReasonField> {
  late final _input = TextEditingController(text: widget.initialReason?.text);
  late bool _remember = widget.initialReason?.remember ?? false;
  bool _forgetting = false;
  bool _forgetFailed = false;

  bool _matchesInput(String reason) =>
      reason.toLowerCase() == _input.text.trim().toLowerCase();

  bool get _saved => widget.reasons.any(_matchesInput);

  void _notify() {
    widget.onChanged((text: _input.text.trim(), remember: _remember && !_saved));
  }

  Future<void> _forget(String reason) async {
    if (_forgetting) return;
    setState(() {
      _forgetting = true;
      _forgetFailed = false;
    });
    try {
      await widget.onForget(reason);
      if (mounted && _matchesInput(reason)) {
        _remember = false;
        _notify();
      }
    } catch (_) {
      if (mounted) setState(() => _forgetFailed = true);
    } finally {
      if (mounted) setState(() => _forgetting = false);
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 4,
    children: [
      TextField(
        controller: _input,
        maxLength: widget.maxLength,
        maxLines: widget.maxLines,
        autofocus: widget.autofocus,
        decoration: InputDecoration(
          labelText: widget.label ?? 'reason'.tr,
          counterText: '',
        ),
        onChanged: (_) {
          setState(() {});
          _notify();
        },
      ),
      if (widget.reasons.isNotEmpty)
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final reason in widget.reasons)
              InputChip(
                label: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 240),
                  child: Text(
                    reason,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                selected: _matchesInput(reason),
                onSelected: (_) {
                  setState(() {
                    _input.text = reason;
                    _remember = false;
                  });
                  _notify();
                },
                onDeleted: _forgetting ? null : () => _forget(reason),
                deleteButtonTooltipMessage:
                    widget.forgetLabel ?? 'cart_forget_reason'.tr,
              ),
          ],
        ),
      if (!_saved || widget.showSavedState)
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(widget.rememberLabel ?? 'cart_remember_reason'.tr),
          value: _saved || _remember,
          onChanged: _saved
              ? null
              : (value) {
                  setState(() => _remember = value == true);
                  _notify();
                },
        ),
      if (_forgetFailed)
        Text(
          'LOCAL_ERROR'.tr,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
    ],
  );
}
