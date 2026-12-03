part of '../customer_display.dart';

class _PaymentPanel extends StatelessWidget {
  const _PaymentPanel({required this.data});
  final Json data;
  @override
  Widget build(BuildContext context) {
    final s = _style(context);
    final payment = data['payment'] is Map
        ? jsonObject(data['payment'])
        : <String, dynamic>{};
    return LayoutBuilder(
      builder: (_, box) {
        final padding = s.padding(box.biggest), gap = s.gap(box.biggest);
        final qrSize = math
            .min(
              s.n('qr_size'),
              math.min(
                math.max(80, box.maxWidth - padding * 2 - s.n('qr_margin') * 2),
                box.maxHeight * .48,
              ),
            )
            .clamp(80.0, s.n('qr_size'))
            .toDouble();
        return Center(
          child: SingleChildScrollView(
            child: Container(
              width: s.n('payment_card_width'),
              padding: EdgeInsets.all(padding),
              decoration: s.card(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: s.crossAlignment,
                children: [
                  _DisplayHeading(
                    customerDisplayText(data, 'scan'),
                    role: 'payment_title_size',
                  ),
                  SizedBox(height: gap * .4),
                  Text(
                    payment['name'] as String? ?? '',
                    textAlign: s.alignment,
                    style: s.text(
                      'bank_name_size',
                      color: s.c('primary'),
                      defaultWeight: FontWeight.w600,
                    ),
                  ),
                  SizedBox(height: gap * .7),
                  Align(
                    alignment: s.boxAlignment,
                    child: payment['qr'] is String
                        ? Container(
                            key: const ValueKey('customer-payment-qr'),
                            color: Colors.white,
                            padding: EdgeInsets.all(s.n('qr_margin')),
                            child: Image.file(
                              File(payment['qr'] as String),
                              width: qrSize,
                              height: qrSize,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => _missing(context),
                            ),
                          )
                        : _missing(context),
                  ),
                  SizedBox(height: gap * .7),
                  Align(
                    alignment: s.boxAlignment,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _money(
                          payment['amount'],
                          payment['currency'] as String? ?? 'USD',
                        ),
                        style: s.text(
                          'payment_amount_size',
                          color: s.c('primary'),
                          defaultWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: gap * .5),
                  Text(
                    customerDisplayText(data, 'scan_hint'),
                    textAlign: s.alignment,
                    style: s.text('body_size', color: s.c('muted')),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _missing(BuildContext context) {
    final s = _style(context);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.qr_code_rounded, size: 64, color: s.c('muted')),
          const SizedBox(height: 12),
          Text(
            customerDisplayText(data, 'qr_missing'),
            textAlign: s.alignment,
            style: s.text('body_size'),
          ),
        ],
      ),
    );
  }
}

class _SuccessPanel extends StatelessWidget {
  const _SuccessPanel({required this.data});
  final Json data;
  @override
  Widget build(BuildContext context) {
    final s = _style(context);
    final success = data['success'] is Map
        ? jsonObject(data['success'])
        : <String, dynamic>{};
    return LayoutBuilder(
      builder: (_, box) {
        final gap = s.gap(box.biggest);
        return Center(
          child: SingleChildScrollView(
            child: Container(
              width: s.n('success_card_width'),
              padding: EdgeInsets.all(s.padding(box.biggest)),
              decoration: s.card(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: s.crossAlignment,
                children: [
                  if (s.flag('show_success_icon')) ...[
                    Container(
                      padding: EdgeInsets.all(gap),
                      decoration: BoxDecoration(
                        color: s.c('success_background'),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.check_rounded,
                        color: s.c('success'),
                        size: s.n('success_icon_size'),
                      ),
                    ),
                    SizedBox(height: gap),
                  ],
                  _DisplayHeading(
                    customerDisplayText(data, 'thank_you'),
                    role: 'success_title_size',
                  ),
                  SizedBox(height: gap * .4),
                  Text(
                    customerDisplayText(data, 'thank_you_hint'),
                    textAlign: s.alignment,
                    style: s.text('body_size', color: s.c('muted')),
                  ),
                  SizedBox(height: gap),
                  _AmountRow(
                    customerDisplayText(data, 'paid'),
                    _money(
                      success['total'],
                      success['currency'] as String? ?? 'USD',
                    ),
                  ),
                  for (final field in ['received', 'change'])
                    if (s.flag('show_$field') && success[field] is Map)
                      for (final entry in (success[field] as Map).entries)
                        if ((entry.value as num) > 0)
                          _AmountRow(
                            customerDisplayText(data, field),
                            _money(entry.value, entry.key as String),
                          ),
                  if (s.flag('show_success_progress')) ...[
                    SizedBox(height: gap),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 1, end: 0),
                      duration: Duration(
                        seconds: CustomerDisplaySettings.fromJson(
                          data['settings'],
                        ).successSeconds,
                      ),
                      builder: (_, value, _) => LinearProgressIndicator(
                        value: value,
                        color: s.c('success'),
                        backgroundColor: s.c('background'),
                        borderRadius: BorderRadius.circular(s.n('radius')),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
