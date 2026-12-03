import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/dialog_action_bar.dart';
import '../../../core/pos_api.dart';
import '../../../core/currency_format.dart';
import '../online_order_controller.dart';
import '../online_order_model.dart';
import 'online_order_status.dart';

class OnlineOrderDetailDialogWidget extends StatefulWidget {
  const OnlineOrderDetailDialogWidget({
    super.key,
    required this.controller,
    required this.order,
  });
  final OnlineOrderController controller;
  final OnlineOrder order;
  @override
  State<OnlineOrderDetailDialogWidget> createState() =>
      _OnlineOrderDetailState();
}

class _OnlineOrderDetailState extends State<OnlineOrderDetailDialogWidget> {
  final _selected = <String>{}, _unavailable = <String, String>{};
  final _posPrices = <String, int>{};
  final _portionLabels = <String, String>{};
  bool _saving = false;
  String? _error;
  OnlineOrder get order => widget.order;
  @override
  void initState() {
    super.initState();
    for (final item in order.products) {
      final id = item['id'] as String;
      try {
        final mapped = widget.controller.mapItem(order, item);
        if (order.canSelect(item)) _selected.add(id);
        _posPrices[id] = mapped.unit;
        _portionLabels[id] =
            [
                  mapped.portion?['label'],
                  mapped.portion?['name'],
                  mapped.portion?['label_en'],
                  mapped.portion?['name_en'],
                  mapped.portion?['label_km'],
                  mapped.portion?['name_km'],
                  mapped.portion?['label_zh'],
                  mapped.portion?['name_zh'],
                ]
                .whereType<String>()
                .map((name) => name.trim())
                .where((name) => name.isNotEmpty)
                .firstOrNull ??
            'Normal';
      } catch (e) {
        _unavailable[id] = '$e';
      }
    }
  }

  Future<void> _act(Future<bool> Function() action) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (await action() && mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _reject() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('online_reject_order'.tr),
        content: Text('online_reject_prompt'.tr),
        actions: dialogActions([
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('online_reject'.tr),
          ),
        ]),
      ),
    );
    if (yes != true) return false;
    await widget.controller.service.cancel(order);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final service = widget.controller.service;
    final local = service.review(order.id);
    final inCart = service.register.sales.cart.any(
      (line) => line.order['online_order']?['id'] == order.id,
    );
    final inPos = local != null || inCart;
    final pendingInCart = service.register.sales.cart.any(
      (line) =>
          !line.submitted && line.order['online_order']?['id'] == order.id,
    );
    final canReaccept =
        order.canReaccept &&
        !pendingInCart &&
        (local == null || local['state'] == 'acknowledged');
    final canReview = (order.submitted && !inPos) || canReaccept;
    final small = MediaQuery.sizeOf(context).width < 600;
    return PopScope(
      canPop: !_saving,
      child: Dialog(
        insetPadding: EdgeInsets.all(small ? 12 : 32),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 720,
          height: MediaQuery.sizeOf(context).height * .86,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: const Icon(Icons.shopping_bag_outlined),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '#${order.number}',
                            style: theme.textTheme.titleLarge,
                          ),
                          Text(
                            onlineTime(
                              context,
                              order,
                              service.register.sales.business['timezone']
                                  as String?,
                            ),
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      tooltip: 'close'.tr,
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Chip(
                          avatar: const Icon(
                            Icons.table_restaurant_outlined,
                            size: 18,
                          ),
                          label: Text('${'online_table'.tr} ${order.table}'),
                        ),
                        OnlineOrderStatus(order.status),
                        if (inPos)
                          OnlineOrderStatus(
                            local?['state'] == 'pending'
                                ? 'sync_pending'
                                : 'in_pos',
                          ),
                      ],
                    ),
                    if (order.data['note'] case final String note)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(note),
                      ),
                    const SizedBox(height: 16),
                    if (canReview) ...[
                      Text(
                        (canReaccept
                                ? 'online_select_rejected'
                                : 'online_select_items')
                            .tr,
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        (canReaccept
                                ? 'online_reaccept_hint'
                                : 'online_price_hint')
                            .tr,
                        style: theme.textTheme.bodySmall,
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text('online_select_all'.tr),
                        value:
                            _selected.length ==
                                order.products
                                    .where(
                                      (item) =>
                                          order.canSelect(item) &&
                                          !_unavailable.containsKey(item['id']),
                                    )
                                    .length &&
                            _selected.isNotEmpty,
                        onChanged: _saving
                            ? null
                            : (value) => setState(() {
                                _selected.clear();
                                if (value == true) {
                                  _selected.addAll(
                                    order.products
                                        .where(order.canSelect)
                                        .map((p) => p['id'] as String)
                                        .where(
                                          (id) => !_unavailable.containsKey(id),
                                        ),
                                  );
                                }
                              }),
                      ),
                    ],
                    for (final item in order.products)
                      _item(item, canReview && order.canSelect(item)),
                  ],
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  border: Border(
                    top: BorderSide(color: theme.colorScheme.outlineVariant),
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${'online_total'.tr} · ${order.quantity} ${'online_items'.tr}',
                          ),
                        ),
                        Text(
                          onlineMoney(order.total, order.currency),
                          style: theme.textTheme.titleLarge,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_saving) const LinearProgressIndicator(),
                    if (canReview)
                      Row(
                        children: [
                          if (!canReaccept)
                            OutlinedButton(
                              onPressed: _saving ? null : () => _act(_reject),
                              child: Text('online_reject'.tr),
                            ),
                          if (!canReaccept) const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _saving || _selected.isEmpty
                                  ? null
                                  : () => _act(
                                      () => widget.controller.accept(
                                        context,
                                        order,
                                        _selected,
                                      ),
                                    ),
                              icon: const Icon(Icons.point_of_sale),
                              label: Text(
                                '${(canReaccept ? 'online_reaccept_pos' : 'online_review_pos').tr} (${_selected.length})',
                              ),
                            ),
                          ),
                        ],
                      )
                    else if (inCart || local?['state'] == 'staged')
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _saving
                              ? null
                              : () =>
                                    _act(() => widget.controller.resume(order)),
                          icon: const Icon(Icons.point_of_sale),
                          label: Text('online_open_bill'.tr),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(Json item, bool editable) {
    final id = item['id'] as String;
    final theme = Theme.of(context);
    final problem = _unavailable[id];
    final portionName = item['portion_name']?.toString().trim() ?? '';
    final modifiers = jsonRows(item['modifiers'])
        .map(
          (m) => '${m['prefix'] ?? ''} ${m['label_en'] ?? m['label_km'] ?? ''}'
              .trim(),
        )
        .join(', ');
    final onlinePrice = item['price'] as num? ?? 0;
    final posPrice = _posPrices[id];
    final changedPrice =
        posPrice != null &&
        posPrice != (onlinePrice * (order.currency == 'USD' ? 100 : 1)).round();
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (editable)
              Checkbox(
                value: _selected.contains(id),
                onChanged: _saving || problem != null
                    ? null
                    : (value) => setState(() {
                        value == true
                            ? _selected.add(id)
                            : _selected.remove(id);
                      }),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${item['quantity']} × ${Get.locale?.languageCode == 'en' ? item['name_en'] ?? item['name'] : item['name']}',
                    style: theme.textTheme.titleSmall,
                  ),
                  if (item['product_code'] != null)
                    Text(
                      '${item['product_code']}',
                      style: theme.textTheme.bodySmall,
                    ),
                  Text(
                    portionName.isEmpty
                        ? _portionLabels[id] ?? 'Normal'
                        : portionName,
                  ),
                  if (modifiers.isNotEmpty)
                    Text(modifiers, style: theme.textTheme.bodySmall),
                  if (item['note'] != null)
                    Text(
                      '${item['note']}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  if (item['status'] != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: OnlineOrderStatus(
                        '${item['status']}',
                        prominent: true,
                      ),
                    ),
                  if (editable && problem != null)
                    Text(
                      problem,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  if (editable && changedPrice)
                    Text(
                      '${'online_pos_price'.tr}: ${CurrencyFormatting.current.formatMinor(posPrice, order.currency)}',
                      style: TextStyle(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              onlineMoney((item['total_amount'] as num?) ?? 0, order.currency),
            ),
          ],
        ),
      ),
    );
  }
}
