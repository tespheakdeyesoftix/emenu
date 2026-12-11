import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/seating_labels.dart';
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
    this.bottomSheet = false,
  });
  final OnlineOrderController controller;
  final OnlineOrder order;
  final bool bottomSheet;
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

  Future<void> _act(Future<OnlineOrderDetailResult?> Function() action) async {
    if (_saving) return;
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    var closing = false;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await action();
      if (result != null && mounted && route?.isCurrent == true) {
        navigator.pop(result);
        closing = true;
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted && !closing) setState(() => _saving = false);
    }
  }

  Future<OnlineOrderDetailResult?> _reject() async {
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
    if (yes != true) return null;
    await widget.controller.service.cancel(order);
    return OnlineOrderDetailResult.close;
  }

  Widget _surface(Widget child) => PopScope(
    canPop: !_saving,
    child: widget.bottomSheet
        ? child
        : Dialog(
            insetPadding: const EdgeInsets.all(32),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: 720,
              height: MediaQuery.sizeOf(context).height * .86,
              child: child,
            ),
          ),
  );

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
    final compact = widget.bottomSheet;
    return _surface(
      Column(
        mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
        children: [
          Padding(
            padding: compact
                ? const EdgeInsets.fromLTRB(16, 8, 8, 8)
                : const EdgeInsets.fromLTRB(20, 16, 12, 12),
            child: Row(
              children: [
                CircleAvatar(
                  radius: compact ? 18 : 20,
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
                        style: compact
                            ? theme.textTheme.titleMedium
                            : theme.textTheme.titleLarge,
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
          Flexible(
            fit: compact ? FlexFit.loose : FlexFit.tight,
            child: ListView(
              shrinkWrap: compact,
              padding: compact
                  ? const EdgeInsets.fromLTRB(16, 12, 16, 8)
                  : const EdgeInsets.all(20),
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
                      label: Text('${context.seatingText('online_table')} ${order.table}'),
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
                SizedBox(height: compact ? 8 : 16),
                if (canReview) ...[
                  if (!compact || canReaccept) ...[
                    Text(
                      (canReaccept
                              ? 'online_select_rejected'
                              : 'online_select_items')
                          .tr,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                  ],
                  Text(
                    (canReaccept ? 'online_reaccept_hint' : 'online_price_hint')
                        .tr,
                    style: theme.textTheme.bodySmall,
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    visualDensity: compact ? VisualDensity.compact : null,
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
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          Container(
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              border: Border(
                top: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
            ),
            child: SafeArea(
              top: false,
              left: false,
              right: false,
              bottom: compact,
              minimum: EdgeInsets.all(compact ? 12 : 16),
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
                  if (!compact ||
                      canReview ||
                      inCart ||
                      local?['state'] == 'staged')
                    SizedBox(height: compact ? 8 : 12),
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
                                : () => _act(() async {
                                    final accepted = await widget.controller
                                        .accept(context, order, _selected);
                                    return accepted
                                        ? OnlineOrderDetailResult.review
                                        : null;
                                  }),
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
                            : () => _act(() => widget.controller.resume(order)),
                        icon: const Icon(Icons.point_of_sale),
                        label: Text('online_open_bill'.tr),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _item(Json item, bool editable) {
    final id = item['id'] as String;
    final theme = Theme.of(context);
    final compact = widget.bottomSheet;
    final problem = _unavailable[id];
    final portionName = item['portion_name']?.toString().trim() ?? '';
    final portion = portionName.isEmpty
        ? _portionLabels[id] ?? 'Normal'
        : portionName;
    final code = item['product_code']?.toString().trim();
    final status = item['status']?.toString();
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
      margin: EdgeInsets.only(bottom: compact ? 6 : 10),
      child: Padding(
        padding: compact
            ? const EdgeInsets.symmetric(horizontal: 10, vertical: 8)
            : const EdgeInsets.all(12),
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
                  if (compact)
                    Text(
                      [
                        if (code != null && code.isNotEmpty) code,
                        portion,
                      ].join(' · '),
                      style: theme.textTheme.bodySmall,
                    )
                  else ...[
                    if (code != null)
                      Text(code, style: theme.textTheme.bodySmall),
                    Text(portion),
                  ],
                  if (modifiers.isNotEmpty)
                    Text(modifiers, style: theme.textTheme.bodySmall),
                  if (item['note'] != null)
                    Text(
                      '${item['note']}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  if (status != null &&
                      (!compact || status != 'submitted' || !order.submitted))
                    Padding(
                      padding: EdgeInsets.only(top: compact ? 4 : 8),
                      child: OnlineOrderStatus(status, prominent: true),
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
