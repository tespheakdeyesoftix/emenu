import 'package:flutter/material.dart';
import 'package:get/get.dart';

class LoginHeader extends StatelessWidget {
  const LoginHeader({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) =>
      Text(title.tr, style: Theme.of(context).textTheme.headlineSmall);
}
