import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/dialog_action_bar.dart';

class BusinessSwitchSelection {
  const BusinessSwitchSelection(this.slug, {this.identifier, this.password});

  final String slug;
  final String? identifier;
  final String? password;
}

class AddBusinessDialog extends StatefulWidget {
  const AddBusinessDialog({super.key});

  @override
  State<AddBusinessDialog> createState() => _AddBusinessDialogState();
}

class _AddBusinessDialogState extends State<AddBusinessDialog> {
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
    title: Text('add_another_business'.tr),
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
