import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../../../helpers/helper.dart';
import '../../../shared/customer_avatar.dart';

class CustomerDirectoryRow extends StatelessWidget {
  const CustomerDirectoryRow({
    super.key,
    required this.customer,
    required this.onTap,
  });

  final Json customer;
  final VoidCallback onTap;

  String? _text(String key) {
    final value = customer[key];
    return value is String && value.trim().isNotEmpty ? value.trim() : null;
  }

  bool _flag(String key) => customer[key] == true || customer[key] == 1;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = catalogLabel(customer);
    final contact = [
      if (_text('phone_number') case final phone?)
        _CustomerFact(Icons.call_outlined, phone, label: 'customer_phone'.tr),
      if (_text('email') case final email?)
        _CustomerFact(Icons.mail_outline, email, label: 'customer_email'.tr),
    ];
    final walkIn = 'customer_walk_in'.tr;
    final account = [
      if (_flag('is_walk_in') && name != walkIn)
        _CustomerFact(Icons.storefront_outlined, walkIn),
      if (_text('customer_group_name') case final group?)
        _CustomerFact(Icons.groups_outlined, group, label: 'customer_group'.tr),
      if (_text('customer_code') case final code?)
        _CustomerFact(Icons.badge_outlined, code, label: 'customer_code'.tr),
      if (_text('external_reference') case final reference?)
        _CustomerFact(Icons.tag, reference, label: 'customer_reference'.tr),
      if (_flag('is_membership'))
        _CustomerFact(Icons.verified_outlined, 'customer_member'.tr),
      if (_flag('allow_credit'))
        _CustomerFact(
          Icons.account_balance_wallet_outlined,
          'customer_credit_allowed'.tr,
        ),
    ];
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: [
        Text(
          name,
          style: theme.textTheme.titleSmall,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (contact.isNotEmpty)
          Wrap(spacing: 12, runSpacing: 5, children: contact),
      ],
    );
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            spacing: 12,
            children: [
              CustomerAvatar(customer: customer, size: 42),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    if (account.isEmpty) return identity;
                    final details = Wrap(
                      spacing: 12,
                      runSpacing: 5,
                      children: account,
                    );
                    return constraints.maxWidth >= 620
                        ? Row(
                            spacing: 20,
                            children: [
                              Expanded(flex: 3, child: identity),
                              Expanded(flex: 2, child: details),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 7,
                            children: [identity, details],
                          );
                  },
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomerFact extends StatelessWidget {
  const _CustomerFact(this.icon, this.value, {this.label});

  final IconData icon;
  final String value;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Tooltip(
      message: label == null ? value : '$label · $value',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          Icon(icon, size: 15, color: color),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
