import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/currency_format.dart';
import '../../../core/pos_api.dart';
import '../../../core/pricing.dart' show displayDiscountPercent;
import '../../../shared/surface_card.dart';
import '../booking_model.dart';

class BookingCheckInItems extends StatelessWidget {
  const BookingCheckInItems({
    super.key,
    required this.review,
    required this.selected,
    required this.prices,
    required this.enabled,
    required this.onSelect,
    required this.onSelectAll,
    required this.onPrice,
  });

  final BookingCheckInReview review;
  final Set<int> selected;
  final Map<int, String> prices;
  final bool enabled;
  final void Function(int, bool) onSelect;
  final ValueChanged<bool> onSelectAll;
  final void Function(int, String) onPrice;

  bool get _hasSelectableItems =>
      review.items.any((item) => item['available'] == true);

  @override
  Widget build(BuildContext context) => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('bk_preorder'.tr, style: Theme.of(context).textTheme.titleMedium),
        if (review.items.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('bk_no_preorder'.tr),
          )
        else ...[
          if (!_hasSelectableItems)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('bk_checkin_no_selectable_items'.tr),
            )
          else
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  onPressed: enabled ? () => onSelectAll(true) : null,
                  child: Text('bk_checkin_select_all'.tr),
                ),
                TextButton(
                  onPressed: enabled ? () => onSelectAll(false) : null,
                  child: Text('bk_checkin_skip_all'.tr),
                ),
                Text(
                  'bk_checkin_selected'.trParams({
                    'count': '${selected.length}',
                  }),
                ),
              ],
            ),
          for (final (index, item) in review.items.indexed) ...[
            const Divider(height: 1),
            _CheckInItem(
              item: item,
              currency: review.currency,
              selected: selected.contains(index),
              price: prices[index],
              enabled: enabled,
              onSelect: (value) => onSelect(index, value),
              onPrice: (value) => onPrice(index, value),
            ),
          ],
        ],
      ],
    ),
  );
}

class _CheckInItem extends StatelessWidget {
  const _CheckInItem({
    required this.item,
    required this.currency,
    required this.selected,
    required this.price,
    required this.enabled,
    required this.onSelect,
    required this.onPrice,
  });

  final Json item;
  final String currency;
  final bool selected, enabled;
  final String? price;
  final ValueChanged<bool> onSelect;
  final ValueChanged<String> onPrice;

  @override
  Widget build(BuildContext context) {
    final available = item['available'] == true;
    final changed = item['priceChanged'] == true;
    final fixed = item['discountMinor'] as num? ?? 0;
    final bps = item['discountBps'] as num? ?? 0;
    final options = [
      item['portionName'],
      item['unit'],
      ...jsonRows(item['modifiers']).map((modifier) => modifier['name']),
      item['note'],
    ].whereType<String>().where((value) => value.isNotEmpty).toSet();
    final details = [
      ...options,
      if (!available)
        switch (item['unavailableReason']) {
          'portion' => 'bk_checkin_portion_unavailable'.tr,
          'modifiers' => 'bk_checkin_modifiers_unavailable'.tr,
          _ => 'bk_checkin_item_unavailable'.tr,
        }
      else if (item['isFree'] == true)
        'bk_free'.tr
      else if (changed)
        'bk_checkin_item_price_changed'.tr
      else
        'bk_unit_price'.trParams({
          'price': _amount(item['currentPrice'] as num, currency),
        }),
      if (available && changed && item['currency'] != currency)
        'bk_checkin_original_price'.trParams({
          'price': _amount(
            item['unitPrice'] as num,
            item['currency'] as String,
          ),
        }),
      if (fixed > 0 || bps > 0)
        'bk_discount'.trParams({
          'discount': fixed > 0
              ? _amount(fixed, item['currency'] as String)
              : displayDiscountPercent(bps.toInt()),
        }),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          type: MaterialType.transparency,
          child: CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: selected,
            onChanged: enabled && available
                ? (value) => onSelect(value == true)
                : null,
            title: Text('${item['quantity']} × ${item['productName']}'),
            subtitle: Text(details.join(' · ')),
          ),
        ),
        if (available && selected && changed)
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ChoiceChip(
                  selected: price == 'quote',
                  onSelected: enabled ? (_) => onPrice('quote') : null,
                  label: Text(
                    'bk_checkin_keep_quote'.trParams({
                      'price': _amount(item['quotePrice'] as num, currency),
                    }),
                  ),
                ),
                ChoiceChip(
                  selected: price == 'current',
                  onSelected: enabled ? (_) => onPrice('current') : null,
                  label: Text(
                    'bk_checkin_current_price'.trParams({
                      'price': _amount(item['currentPrice'] as num, currency),
                    }),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  String _amount(num value, String currency) {
    if (currency == 'KHR' && value.remainder(1) != 0) {
      return const CurrencyFormatting(precision: {'KHR': 2})
          .format(value, currency);
    }
    return CurrencyFormatting.current.format(value, currency);
  }
}
