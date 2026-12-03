part of '../customer_display.dart';

class _OrderPanel extends StatefulWidget {
  const _OrderPanel({required this.data});
  final Json data;
  @override
  State<_OrderPanel> createState() => _OrderPanelState();
}

class _OrderPanelState extends State<_OrderPanel> {
  final scroll = ScrollController();
  final lineKeys = <GlobalKey>[];
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_OrderPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data['lines'].toString() == widget.data['lines'].toString()) {
      return;
    }
    final oldLines = jsonRows(oldWidget.data['lines']),
        newLines = jsonRows(widget.data['lines']);
    var changed = 0;
    while (changed < oldLines.length &&
        changed < newLines.length &&
        oldLines[changed].toString() == newLines[changed].toString()) {
      changed++;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients || newLines.isEmpty) return;
      final index = changed.clamp(0, newLines.length - 1);
      final target = index < lineKeys.length
          ? lineKeys[index].currentContext
          : null;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: .5,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        );
      } else {
        scroll.animateTo(
          scroll.position.maxScrollExtent *
              (newLines.length <= 1 ? 0 : index / (newLines.length - 1)),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _style(context), data = widget.data;
    final lines = jsonRows(data['lines']);
    while (lineKeys.length < lines.length) {
      lineKeys.add(GlobalKey());
    }
    final currency = data['currency'] as String? ?? 'USD';
    return LayoutBuilder(
      builder: (_, box) {
        final small = box.maxHeight < 450;
        final padding = s.padding(box.biggest),
            gap = math.min(s.n('row_spacing'), box.maxHeight * .045);
        final innerHeight = math.max(0.0, box.maxHeight - padding * 2);
        final footerHeight = math.min(
          math.max(52.0, s.size('total_amount_size') * s.n('line_height') + 16),
          innerHeight * .32,
        );
        return Container(
          key: const ValueKey('customer-order-card'),
          decoration: s.card(),
          padding: EdgeInsets.all(padding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: _DisplayHeading(
                  customerDisplayText(data, 'order'),
                  role: 'heading_size',
                  height: math.min(
                    s.size('heading_size') * s.n('line_height'),
                    innerHeight * .18,
                  ),
                ),
              ),
              if (!small && s.flag('show_order_subtitle'))
                Padding(
                  padding: EdgeInsets.only(top: gap * .5),
                  child: Text(
                    customerDisplayText(data, 'order_hint'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: s.text('detail_size', color: s.c('muted')),
                  ),
                ),
              Divider(height: gap * 1.5 + 1, color: s.c('border')),
              Expanded(
                child: ListView.separated(
                  controller: scroll,
                  itemCount: lines.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: gap + 1, color: s.c('border')),
                  itemBuilder: (_, i) {
                    final line = lines[i];
                    return Container(
                      key: lineKeys[i],
                      padding: EdgeInsets.all(s.flag('alternate_rows') ? 8 : 0),
                      decoration: BoxDecoration(
                        color: s.flag('alternate_rows') && i.isOdd
                            ? s.c('alternate_row')
                            : null,
                        borderRadius: BorderRadius.circular(
                          math.min(s.n('radius'), 12),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (s.flag('show_quantities')) ...[
                            Container(
                              width: math.max(
                                32,
                                math.min(64, s.size('quantity_size') * 2.5),
                              ),
                              height: math.max(
                                32,
                                math.min(64, s.size('quantity_size') * 2),
                              ),
                              padding: const EdgeInsets.all(4),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: s.c('quantity_background'),
                                borderRadius: BorderRadius.circular(
                                  math.min(s.n('radius'), 12),
                                ),
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '${line['quantity']}',
                                  style: s.text(
                                    'quantity_size',
                                    color: s.c('primary'),
                                    defaultWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: math.min(14, s.n('gap') * .5)),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  line['name'] as String? ?? '',
                                  style: s.text(
                                    'item_size',
                                    compact: small,
                                    defaultWeight: FontWeight.w600,
                                  ),
                                ),
                                if (s.flag('show_modifiers') &&
                                    line['details'] != '')
                                  Text(
                                    line['details'] as String? ?? '',
                                    style: s.text(
                                      'detail_size',
                                      color: s.c('muted'),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (s.flag('show_prices')) ...[
                            const SizedBox(width: 8),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: box.maxWidth * .3,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  _money(line['total'], currency),
                                  style: s.text(
                                    'price_size',
                                    compact: small,
                                    defaultWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
              Divider(height: gap * 1.5 + 1, color: s.c('border')),
              if (!small)
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: innerHeight * .28),
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        if (s.flag('show_subtotal'))
                          _AmountRow(
                            customerDisplayText(data, 'subtotal'),
                            _money(data['subtotal'], currency),
                          ),
                        if (s.flag('show_discount') &&
                            (data['discount'] as num? ?? 0) > 0)
                          _AmountRow(
                            customerDisplayText(data, 'discount'),
                            '−${_money(data['discount'], currency)}',
                          ),
                        if (s.flag('show_tax') &&
                            (data['tax'] as num? ?? 0) > 0)
                          _AmountRow(
                            customerDisplayText(data, 'tax'),
                            _money(data['tax'], currency),
                          ),
                      ],
                    ),
                  ),
                ),
              if (!small) SizedBox(height: gap * .5),
              Container(
                height: footerHeight,
                padding: EdgeInsets.symmetric(
                  horizontal: math.min(22, padding),
                  vertical: 8,
                ),
                decoration: s.card(color: s.c('primary')),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          customerDisplayText(data, 'total'),
                          style: s.text(
                            'total_label_size',
                            color: s.c('on_primary'),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _money(data['total'], currency),
                          style: s.text(
                            'total_amount_size',
                            color: s.c('on_primary'),
                            defaultWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) {
    final s = _style(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              style: s.text('summary_label_size', color: s.c('muted')),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                style: s.text(
                  'summary_value_size',
                  defaultWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
