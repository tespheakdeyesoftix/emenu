import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../ui/shared_widgets.dart';

import 'app_text_field.dart';
import 'number_pad.dart';

/// Masked PIN entry with touch keypad and hardware keyboard support.
class PinInputField extends StatelessWidget {
  const PinInputField({
    super.key,
    required this.pin,
    required this.length,
    required this.enabled,
    required this.onDigit,
    required this.onBackspace,
    required this.onSubmit,
    required this.submitLabel,
    this.label = 'pin',
    this.showSubmitButton = true,
    this.showPinDots = false,
  });

  final TextEditingController pin;
  final int length;
  final bool enabled;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace, onSubmit;
  final String label, submitLabel;
  final bool showSubmitButton, showPinDots;

  @override
  Widget build(
    BuildContext context,
  ) => ValueListenableBuilder<TextEditingValue>(
    valueListenable: pin,
    builder: (context, value, _) {
      final submit = enabled && value.text.length == length ? onSubmit : null;
      final formatters = [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(length),
      ];
      final colors = Theme.of(context).colorScheme;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (showPinDots)
            Stack(
              alignment: Alignment.center,
              children: [
                TextField(
                  controller: pin,
                  enabled: enabled,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableInteractiveSelection: false,
                  showCursor: false,
                  style: const TextStyle(color: Colors.transparent),
                  keyboardType: TextInputType.none,
                  inputFormatters: formatters,
                  onSubmitted: submit == null ? null : (_) => submit(),
                  decoration: InputDecoration(
                    labelText: label.tr,
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    floatingLabelAlignment: FloatingLabelAlignment.center,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: colors.primary),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 12,
                        children: [
                          for (var i = 0; i < length; i++)
                            Icon(
                              i < value.text.length
                                  ? Icons.circle
                                  : Icons.circle_outlined,
                              size: 16,
                              color: enabled && i < value.text.length
                                  ? colors.primary
                                  : colors.outline,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            )
          else
            AppTextField(
              controller: pin,
              label: label,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              enabled: enabled,
              keyboardType: TextInputType.none,
              inputFormatters: formatters,
              onSubmitted: submit == null ? null : (_) => submit(),
            ),
          NumberPad(
            enterDigit:
                enabled &&
                    (value.text.length < length || !value.selection.isCollapsed)
                ? onDigit
                : null,
            backspace: enabled && value.text.isNotEmpty ? onBackspace : null,
            clear: enabled && value.text.isNotEmpty ? pin.clear : null,
          ),
          if (showSubmitButton) RegisterButton(submitLabel, onPressed: submit),
        ],
      );
    },
  );
}
