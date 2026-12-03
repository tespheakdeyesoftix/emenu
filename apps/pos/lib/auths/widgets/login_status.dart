import 'package:flutter/material.dart';

import '../../ui/shared_widgets.dart';

class LoginStatus extends StatelessWidget {
  const LoginStatus({super.key, required this.message});

  final String? message;

  static bool isPinToast(String? message) =>
      message == 'INVALID_PIN' || message == 'PIN_LOCKED';

  @override
  Widget build(BuildContext context) => RegisterNotice(message);
}
