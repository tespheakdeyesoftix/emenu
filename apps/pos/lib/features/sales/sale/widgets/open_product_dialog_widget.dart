import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../../../core/currency_format.dart';
import '../../../../core/pos_api.dart';
import '../../../../core/pricing.dart';
import '../../../../core/register_database.dart';
import '../../../../shared/forms/number_pad.dart';
import '../../../../helpers/helper.dart' show amountInputValue;

class OpenProductSelection {
  const OpenProductSelection(this.name, this.price);
  final String name;
  final int price;
}

class OpenProductDialogWidget extends StatefulWidget {
  const OpenProductDialogWidget({
    super.key,
    required this.database,
    required this.businessId,
    required this.productId,
    required this.currency,
    this.initialName,
    this.initialPrice,
    required this.isCurrent,
  });

  final RegisterDatabase database;
  final String businessId, productId, currency;
  final String? initialName;
  final int? initialPrice;
  final bool Function() isCurrent;

  @override
  State<OpenProductDialogWidget> createState() =>
      _OpenProductDialogWidgetState();
}

class _OpenProductDialogWidgetState extends State<OpenProductDialogWidget> {
  late final name = TextEditingController(text: widget.initialName ?? '');
  late final price = TextEditingController(
    text: widget.initialPrice == null
        ? ''
        : amountInputValue(widget.initialPrice!, widget.currency),
  );
  List<Json> presets = [];
  bool loading = true, saving = false, invalid = false;
  String? error;

  String get nameKey => RegisterDatabase.openProductNameKey(name.text);
  int? get amount => parseAmount(price.text, widget.currency);
  bool get validName => nameKey.isNotEmpty && name.text.trim().length <= 250;
  RegExp get pricePattern => widget.currency == 'USD'
      ? RegExp(r'^\d*(?:\.\d{0,2})?$')
      : RegExp(r'^\d*$');

  @override
  void initState() {
    super.initState();
    name.addListener(changed);
    price.addListener(changed);
    load();
  }

  void changed() {
    if (mounted) setState(() {});
  }

  Future<void> load() async {
    try {
      final rows = await widget.database.openProductPresets(
        widget.businessId,
        widget.productId,
        widget.currency,
      );
      if (mounted) {
        setState(() {
          presets = rows;
          loading = false;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          error = 'open_product_presets_error';
        });
      }
    }
  }

  void insert(String digit) {
    final selected = price.selection;
    final start = selected.isValid ? selected.start : price.text.length;
    final end = selected.isValid ? selected.end : price.text.length;
    final next = price.text.replaceRange(start, end, digit);
    if (next.length > 16 || !pricePattern.hasMatch(next)) return;
    price.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + digit.length),
    );
  }

  void backspace() {
    final selected = price.selection;
    final end = selected.isValid ? selected.end : price.text.length;
    final start = selected.isValid && !selected.isCollapsed
        ? selected.start
        : end - 1;
    if (start < 0) return;
    price.value = TextEditingValue(
      text: price.text.replaceRange(start, end, ''),
      selection: TextSelection.collapsed(offset: start),
    );
  }

  void select(Json preset) {
    name.text = preset['name'] as String;
    final text = amountInputValue(
      preset['price_minor'] as int,
      widget.currency,
    );
    price.value = TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
    setState(() {
      invalid = false;
    });
  }

  Future<void> remove(Json preset) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('open_product_delete_preset'.tr),
        content: Text(preset['name'] as String),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('delete'.tr),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || !widget.isCurrent()) return;
    setState(() => saving = true);
    try {
      await widget.database.deleteOpenProductPreset(
        widget.businessId,
        widget.productId,
        widget.currency,
        preset['name_key'] as String,
      );
      await load();
    } catch (_) {
      if (mounted) setState(() => error = 'open_product_presets_error');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> submit({bool saveMenu = false}) async {
    if (saving || !widget.isCurrent()) return;
    final enteredPrice = amount;
    if (!validName ||
        enteredPrice == null ||
        enteredPrice < 0 ||
        enteredPrice > maxPosAmount) {
      setState(() => invalid = true);
      return;
    }
    final enteredName = name.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    setState(() => saving = true);
    try {
      if (saveMenu) {
        await widget.database.saveOpenProductPreset(
          widget.businessId,
          widget.productId,
          widget.currency,
          enteredName,
          enteredPrice,
        );
      }
      if (mounted && widget.isCurrent()) {
        Navigator.pop(context, OpenProductSelection(enteredName, enteredPrice));
      }
    } catch (_) {
      if (mounted) setState(() => error = 'open_product_presets_error');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  void dispose() {
    name.dispose();
    price.dispose();
    super.dispose();
  }

  Widget pricePanel() => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: 10,
    children: [
      TextField(
        key: const ValueKey('open-product-price'),
        enabled: !saving,
        controller: price,
        textAlign: TextAlign.end,
        style: Theme.of(context).textTheme.headlineMedium,
        keyboardType: TextInputType.numberWithOptions(
          decimal: widget.currency == 'USD',
        ),
        inputFormatters: [
          TextInputFormatter.withFunction(
            (oldValue, newValue) =>
                pricePattern.hasMatch(newValue.text) &&
                    newValue.text.length <= 16
                ? newValue
                : oldValue,
          ),
        ],
        decoration: InputDecoration(
          labelText: '${'cart_price'.tr} · ${widget.currency}',
          errorText: invalid && amount == null ? 'INVALID_AMOUNT'.tr : null,
        ),
      ),
      if (!usesMobileNumberKeyboard(context)) ...[
        NumberPad(
          enterDigit: saving ? null : insert,
          backspace: saving ? null : backspace,
          clear: saving ? null : price.clear,
        ),
        if (widget.currency == 'USD')
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: saving ? null : () => insert('.'),
              child: const Text('.'),
            ),
          ),
      ],
    ],
  );

  Widget namePanel() {
    final filtered = presets
        .where((row) => (row['name_key'] as String).contains(nameKey))
        .toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        TextField(
          key: const ValueKey('open-product-name'),
          enabled: !saving,
          controller: name,
          autofocus: true,
          maxLength: 250,
          decoration: InputDecoration(
            labelText: 'open_product_name'.tr,
            errorText: invalid && !validName
                ? 'open_product_name_required'.tr
                : null,
          ),
        ),
        if (loading)
          const LinearProgressIndicator()
        else if (filtered.isEmpty)
          Text('open_product_no_presets'.tr)
        else
          SizedBox(
            height: 220,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 560 ? 2 : 1;
                return ListView.separated(
                  itemCount: (filtered.length / columns).ceil(),
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, row) => Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      for (var column = 0; column < columns; column++)
                        Expanded(
                          child: row * columns + column < filtered.length
                              ? presetCard(filtered[row * columns + column])
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        if (error != null)
          Text(
            error!.tr,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }

  Widget presetCard(Json preset) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: nameKey == preset['name_key']
          ? colors.surfaceContainerHighest
          : colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        key: ValueKey('open-product-preset-${preset['name_key']}'),
        contentPadding: const EdgeInsets.only(left: 12, right: 4),
        minTileHeight: 76,
        title: Text(
          preset['name'] as String,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        onTap: saving ? null : () => select(preset),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              (preset['price_minor'] as int).toMinorCurrency(widget.currency),
              style: TextStyle(
                color: colors.error,
                fontWeight: FontWeight.w700,
              ),
            ),
            IconButton(
              tooltip: 'open_product_delete_preset'.tr,
              onPressed: saving ? null : () => remove(preset),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
    clipBehavior: Clip.antiAlias,
    insetPadding: const EdgeInsets.all(16),
    child: SizedBox(
      width: 1100,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'open_product_title'.tr,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'close'.tr,
                  onPressed: saving ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: LayoutBuilder(
                builder: (context, size) => size.maxWidth >= 650
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 310, child: pricePanel()),
                          const SizedBox(width: 24),
                          Expanded(child: namePanel()),
                        ],
                      )
                    : Column(
                        spacing: 20,
                        children: [namePanel(), pricePanel()],
                      ),
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(context),
                  child: Text('cancel'.tr),
                ),
                OutlinedButton(
                  onPressed: saving ? null : () => submit(),
                  child: Text('confirm'.tr),
                ),
                FilledButton(
                  onPressed: saving ? null : () => submit(saveMenu: true),
                  child: Text('open_product_confirm_save_menu'.tr),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
