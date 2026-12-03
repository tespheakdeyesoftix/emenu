import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'dialog_action_bar.dart';
import '../core/register_database.dart';
import 'forms/reusable_reason_field.dart';

class NoteDialogWidget extends StatefulWidget {
  const NoteDialogWidget._({
    required this.title,
    required this.initial,
    this.description,
    required this.saved,
    required this.forgetNote,
    required this.requireReason,
  });

  final String title;
  final String? description;
  final String? initial;
  final List<String> saved;
  final Future<void> Function(String) forgetNote;
  final bool requireReason;

  static Future<void> edit(
    BuildContext context, {
    required RegisterDatabase database,
    required String noteKey,
    required String title,
    required String? initial,
    required FutureOr<bool> Function(String) apply,
    bool requireReason = false,
    String? description,
  }) async {
    final saved = await database.savedNotes(noteKey);
    if (!context.mounted) return;
    final result = await showDialog<CartReason>(
      context: context,
      builder: (_) => NoteDialogWidget._(
        title: title,
        description: description,
        initial: initial,
        saved: saved,
        forgetNote: (note) => database.forgetNote(noteKey, note),
        requireReason: requireReason,
      ),
    );
    if (result == null || !context.mounted || !await apply(result.text)) return;
    if (result.remember && result.text.isNotEmpty) {
      await database.rememberNote(noteKey, result.text);
    }
  }

  @override
  State<NoteDialogWidget> createState() => _NoteDialogWidgetState();
}

class _NoteDialogWidgetState extends State<NoteDialogWidget> {
  late CartReason _note = (text: widget.initial?.trim() ?? '', remember: false);
  late final _saved = [...widget.saved];

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.title),
    content: SizedBox(
      width: 360,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          if (widget.description != null) Text(widget.description!),
          ReusableReasonField(
            reasons: _saved,
            initialReason: _note,
            label: (widget.requireReason ? 'reason' : 'cart_note').tr,
            rememberLabel: (widget.requireReason
                    ? 'cart_remember_reason'
                    : 'cart_remember_note')
                .tr,
            forgetLabel: (widget.requireReason
                    ? 'cart_forget_reason'
                    : 'cart_forget_note')
                .tr,
            showSavedState: true,
            maxLength: 500,
            maxLines: 3,
            autofocus: true,
            onChanged: (note) => setState(() => _note = note),
            onForget: (note) async {
              await widget.forgetNote(note);
              if (mounted) setState(() => _saved.remove(note));
            },
          ),
          if (_note.text.length > 500)
            Text(
              'cart_note_too_long'.tr,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: dialogActions([
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text('back'.tr),
      ),
      FilledButton(
        onPressed: (_note.text.length > 500 ||
                widget.requireReason && _note.text.isEmpty)
            ? null
            : () => Navigator.pop<CartReason>(context, _note),
        child: Text((widget.requireReason ? 'confirm' : 'save').tr),
      ),
    ]),
  );
}
