import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/dialog_action_bar.dart';

class BusinessSwitchSelection {
  const BusinessSwitchSelection(this.slug, {this.identifier, this.password});

  final String slug;
  final String? identifier;
  final String? password;
}

class SwitchBusinessDialog extends StatefulWidget {
  const SwitchBusinessDialog({super.key, required this.saved});

  final Iterable<String> saved;

  @override
  State<SwitchBusinessDialog> createState() => _SwitchBusinessDialogState();
}

class _SwitchBusinessDialogState extends State<SwitchBusinessDialog> {
  final _form = GlobalKey<FormState>();
  final _slug = TextEditingController();
  final _account = TextEditingController();
  final _password = TextEditingController();
  bool _signIn = false;

  @override
  void dispose() {
    _slug.dispose();
    _account.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    Navigator.of(context).pop(
      BusinessSwitchSelection(
        _slug.text.trim(),
        identifier: _signIn ? _account.text.trim() : null,
        password: _signIn ? _password.text : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('switch_business'.tr),
    scrollable: true,
    content: SizedBox(
      width: 340,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            TextFormField(
              controller: _slug,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(labelText: 'business'.tr),
              onChanged: (_) => setState(() {}),
              textInputAction: _signIn
                  ? TextInputAction.next
                  : TextInputAction.done,
              onFieldSubmitted: _signIn ? null : (_) => _submit(),
              validator: (value) =>
                  RegExp(r'^[a-z0-9-]{1,100}$')
                      .hasMatch((value ?? '').trim().toLowerCase())
                  ? null
                  : 'INVALID_BUSINESS_SLUG'.tr,
            ),
            if (widget.saved.isNotEmpty) ...[
              Text(
                'saved_businesses'.tr,
                style: Theme.of(context).textTheme.labelMedium,
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final slug in widget.saved)
                    ChoiceChip(
                      label: Text(slug),
                      selected: _slug.text.trim().toLowerCase() == slug,
                      onSelected: (_) => setState(() => _slug.text = slug),
                    ),
                ],
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('password_login'.tr),
              value: _signIn,
              onChanged: (enabled) => setState(() {
                _signIn = enabled;
                if (!enabled) _password.clear();
              }),
            ),
            if (_signIn) ...[
              TextFormField(
                controller: _account,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'username_or_email'.tr,
                  helperText: 'switch_business_activation_hint'.tr,
                  helperMaxLines: 3,
                ),
                validator: (value) =>
                    (value ?? '').trim().isEmpty ? 'FILL_SIGN_IN'.tr : null,
              ),
              TextFormField(
                controller: _password,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(labelText: 'password'.tr),
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                validator: (value) =>
                    (value ?? '').isEmpty ? 'FILL_SIGN_IN'.tr : null,
              ),
            ],
          ],
        ),
      ),
    ),
    actions: dialogActions([
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text('cancel'.tr),
      ),
      FilledButton(
        onPressed: _submit,
        child: Text((_signIn ? 'sign_in' : 'next').tr),
      ),
    ]),
  );
}
