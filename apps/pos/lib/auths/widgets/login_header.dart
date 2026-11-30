import 'package:flutter/material.dart';
import 'package:get/get.dart';

class LoginHeader extends StatelessWidget {
  const LoginHeader({super.key, required this.title, this.businessSlug});

  final String title;
  final String? businessSlug;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 14,
    children: [
      Text(title.tr, style: Theme.of(context).textTheme.headlineSmall),
      if (businessSlug case final slug?) Text('${'business'.tr}: $slug'),
    ],
  );
}
