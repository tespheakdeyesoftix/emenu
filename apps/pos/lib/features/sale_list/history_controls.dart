import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/seating_labels.dart';
import '../../shared/dialog_action_bar.dart';
import '../../shared/detail_dialog.dart';
import '../../core/register_history_scope.dart';
import '../shifts/shift_report_ticket.dart' show formatShiftReportDate;
import 'history_browser.dart';
import 'sale_list_controller.dart';

class HistoryControls extends StatelessWidget {
  const HistoryControls(
    this.controller,
    this.index, {
    required this.cards,
    this.compactSearchOpen,
    super.key,
  });
  final SaleListController controller;
  final List<HistoryRow> index;
  final bool cards;
  final bool? compactSearchOpen;

  Future<void> _filters(BuildContext context) async {
    final next = await showResponsiveForm<(HistoryFilters, HistorySync)>(
      context: context,
      builder: (_, bottomSheet) => _FilterDialog(
        controller.filters.value,
        controller.syncFilter.value,
        index,
        bottomSheet: bottomSheet,
      ),
    );
    if (next != null && context.mounted) {
      controller.syncFilter.value = next.$2;
      controller.applyFilters(next.$1);
    }
  }

  Future<void> _columns(BuildContext context) async {
    final next = await showDialog<ColumnLayout>(
      context: context,
      builder: (_) => _ColumnDialog(controller.layout.value),
    );
    if (next == null || !context.mounted) return;
    try {
      await controller.saveLayout(next);
    } catch (error) {
      if (context.mounted) controller.service.register.showError(error);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final compact =
          compactSearchOpen != null ||
          size.maxWidth < 540 * MediaQuery.textScalerOf(context).scale(14) / 14;
      final colors = Theme.of(context).colorScheme;
      final searchBorder = OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      );
      final field = TextField(
        autofocus: compactSearchOpen == true,
        controller: controller.searchText,
        onChanged: controller.search,
        textInputAction: TextInputAction.search,
        style: Theme.of(context).textTheme.bodyMedium,
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: colors.onSurface.withValues(alpha: .055),
          contentPadding: const EdgeInsets.symmetric(
            vertical: 9,
            horizontal: 10,
          ),
          border: searchBorder,
          enabledBorder: searchBorder,
          focusedBorder: searchBorder.copyWith(
            borderSide: BorderSide(color: colors.primary),
          ),
          hintText: 'history_search'.tr,
          prefixIcon: compactSearchOpen == true
              ? IconButton(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: () => controller.searchExpanded.value = false,
                  icon: const BackButtonIcon(),
                )
              : const Icon(Icons.search, size: 18),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 36,
            minHeight: 40,
          ),
          suffixIconConstraints: const BoxConstraints(maxWidth: 40),
          suffixIcon: ValueListenableBuilder(
            valueListenable: controller.searchText,
            builder: (_, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'history_clear_search'.tr,
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () {
                      controller.searchText.clear();
                      controller.search('');
                    },
                  ),
          ),
        ),
      );
      final count =
          controller.filters.value.count +
          (controller.syncFilter.value == HistorySync.all ? 0 : 1);
      final filterIcon = Badge.count(
        count: count,
        isLabelVisible: count > 0,
        child: const Icon(Icons.tune, size: 19),
      );
      final view = MenuAnchor(
        menuChildren: [
          for (final isCard in [false, true])
            MenuItemButton(
              leadingIcon: Icon(
                isCard ? Icons.grid_view_outlined : Icons.table_rows_outlined,
              ),
              trailingIcon: isCard == cards
                  ? const Icon(Icons.check, size: 18)
                  : null,
              onPressed: () => controller.cards.value = isCard,
              child: Text((isCard ? 'sales_card_view' : 'sales_table_view').tr),
            ),
          if (!cards)
            MenuItemButton(
              leadingIcon: const Icon(Icons.view_column_outlined),
              onPressed: () => _columns(context),
              child: Text('history_columns'.tr),
            ),
          const Divider(height: 1),
          SubmenuButton(
            leadingIcon: const Icon(Icons.sort),
            menuChildren: [
              for (final sort in HistorySort.values)
                MenuItemButton(
                  trailingIcon: sort == controller.sort.value
                      ? const Icon(Icons.check, size: 18)
                      : null,
                  onPressed: () {
                    controller.sort.value = sort;
                    controller.firstPage();
                  },
                  child: Text(sort.label.tr),
                ),
            ],
            child: Text('history_sort'.tr),
          ),
          MenuItemButton(
            leadingIcon: const Icon(Icons.refresh),
            onPressed: controller.service.refresh,
            child: Text('refresh'.tr),
          ),
        ],
        builder: (context, menu, _) => IconButton(
          tooltip: 'history_view_options'.tr,
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          icon: const Icon(Icons.more_vert),
        ),
      );
      return Row(
        mainAxisSize: compactSearchOpen == false
            ? MainAxisSize.min
            : MainAxisSize.max,
        mainAxisAlignment: MainAxisAlignment.end,
        spacing: compact ? 4 : 8,
        children: [
          if (compactSearchOpen == false)
            IconButton(
              tooltip: 'history_search'.tr,
              onPressed: () => controller.searchExpanded.value = true,
              icon: Badge(
                isLabelVisible: controller.searchText.text.trim().isNotEmpty,
                child: const Icon(Icons.search),
              ),
            )
          else if (compactSearchOpen == true)
            Expanded(child: field)
          else
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: field,
              ),
            ),
          if (compact)
            IconButton.filledTonal(
              tooltip: 'history_filters'.tr,
              onPressed: () => _filters(context),
              icon: filterIcon,
            )
          else
            FilledButton.tonalIcon(
              onPressed: () => _filters(context),
              icon: filterIcon,
              label: Text('history_filter_button'.tr),
            ),
          view,
        ],
      );
    },
  );
}

class _FilterDialog extends StatefulWidget {
  const _FilterDialog(
    this.initial,
    this.sync,
    this.rows, {
    required this.bottomSheet,
  });
  final HistorySync sync;
  final HistoryFilters initial;
  final List<HistoryRow> rows;
  final bool bottomSheet;
  @override
  State<_FilterDialog> createState() => _FilterDialogState();
}

class _FilterDialogState extends State<_FilterDialog> {
  late var fields = Map.of(widget.initial.fields);
  late HistoryDates? dates = widget.initial.dates;
  late final choices = {
    for (final f in HistoryField.values)
      f: {
        for (final row in widget.rows)
          ...((f == HistoryField.payment
              ? row.fields[f]!
              : row.fields[f]!.take(1))),
      }.toList()..sort(),
  };
  late HistorySync sync = widget.sync;
  int reset = 0;
  Future<void> pick() async {
    final now = DateTime.now();
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 2, 12, 31),
      calendarDelegate: const _HistoryCalendar(),
      builder: (context, child) => DatePickerTheme(
        data: DatePickerTheme.of(context).copyWith(
          rangePickerHeaderHeadlineStyle: Theme.of(context)
              .textTheme
              .titleSmall,
        ),
        child: child!,
      ),
      initialDateRange: dates == null
          ? null
          : DateTimeRange(
              start: DateTime.parse(dates!.from),
              end: DateTime.parse(dates!.to),
            ),
    );
    if (selected != null && mounted) {
      setState(
        () => dates = (
          from: historyDate(selected.start),
          to: historyDate(selected.end),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final fieldsToShow = [
      for (final field in HistoryField.values)
        Autocomplete<String>(
          key: ValueKey((reset, field)),
          initialValue: TextEditingValue(text: fields[field] ?? ''),
          optionsBuilder: (value) => choices[field]!
              .where(
                (choice) =>
                    choice.toLowerCase().contains(value.text.toLowerCase()),
              )
              .take(20),
          onSelected: (value) => fields[field] = value,
          fieldViewBuilder: (_, input, focus, submit) => TextField(
            controller: input,
            focusNode: focus,
            decoration: InputDecoration(labelText: context.seatingText(field.label)),
            onSubmitted: (_) => submit(),
            onChanged: (value) => fields[field] = value,
          ),
        ),
    ];
    return ResponsiveFormDialog(
      title: Text('history_filters'.tr),
      fullScreen: false,
      bottomSheet: widget.bottomSheet,
      scrollable: true,
      content: SizedBox(
        width: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            DropdownButtonFormField<HistorySync>(
              key: ValueKey(reset),
              initialValue: sync,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'history_sync'.tr,
                prefixIcon: const Icon(Icons.cloud_outlined),
              ),
              items: [
                for (final state in HistorySync.values)
                  DropdownMenuItem(value: state, child: Text(state.label.tr)),
              ],
              onChanged: (value) {
                if (value != null) setState(() => sync = value);
              },
            ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: pick,
                    icon: const Icon(Icons.date_range),
                    label: Text(
                      dates == null
                          ? 'history_date_range'.tr
                          : historyDateRangeLabel(dates!),
                    ),
                  ),
                ),
                if (dates != null)
                  IconButton(
                    icon: const Icon(Icons.clear),
                    tooltip: 'order_clear_filters'.tr,
                    onPressed: () => setState(() => dates = null),
                  ),
              ],
            ),
            if (widget.bottomSheet)
              ...fieldsToShow
            else
              for (var index = 0; index < fieldsToShow.length; index += 2)
                Row(
                  spacing: 12,
                  children: [
                    Expanded(child: fieldsToShow[index]),
                    Expanded(
                      child: index + 1 < fieldsToShow.length
                          ? fieldsToShow[index + 1]
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() {
            dates = null;
            fields.clear();
            sync = HistorySync.all;
            reset++;
          }),
          child: Text('order_clear_filters'.tr),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('cancel'.tr),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            HistoryFilters(
              dates: dates,
              fields: {
                for (final e in fields.entries)
                  if (e.value.trim().isNotEmpty) e.key: e.value.trim(),
              },
            ),
            sync,
          )),
          child: Text('history_apply'.tr),
        ),
      ],
    );
  }
}

class _HistoryCalendar extends GregorianCalendarDelegate {
  const _HistoryCalendar();

  @override
  String formatCompactDate(
    DateTime date,
    MaterialLocalizations localizations,
  ) => formatShiftReportDate(date);

  @override
  String formatShortDate(DateTime date, MaterialLocalizations localizations) =>
      formatShiftReportDate(date);

  @override
  String formatShortMonthDay(
    DateTime date,
    MaterialLocalizations localizations,
  ) => formatShiftReportDate(date);

  @override
  String dateHelpText(MaterialLocalizations localizations) => 'DD/MM/YYYY';

  @override
  DateTime? parseCompactDate(
    String? input,
    MaterialLocalizations localizations,
  ) {
    final parts = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$')
        .firstMatch(input?.trim() ?? '');
    if (parts == null) return null;
    final day = int.parse(parts[1]!);
    final month = int.parse(parts[2]!);
    final year = int.parse(parts[3]!);
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }
}

class _ColumnDialog extends StatefulWidget {
  const _ColumnDialog(this.layout);
  final ColumnLayout layout;
  @override
  State<_ColumnDialog> createState() => _ColumnDialogState();
}

class _ColumnDialogState extends State<_ColumnDialog> {
  late final order = List.of(widget.layout.order);
  late final shown = Set.of(widget.layout.visible);
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('history_columns'.tr),
    content: SizedBox(
      width: 380,
      height: 460,
      child: ReorderableListView.builder(
        buildDefaultDragHandles: false,
        itemCount: order.length,
        onReorderItem: (old, next) => setState(() {
          order.insert(next, order.removeAt(old));
        }),
        itemBuilder: (_, i) {
          final c = order[i];
          return ListTile(
            key: ValueKey(c),
            dense: true,
            leading: Checkbox(
              value: shown.contains(c),
              onChanged: shown.length == 1 && shown.contains(c)
                  ? null
                  : (v) => setState(() {
                      if (v == true) {
                        shown.add(c);
                      } else {
                        shown.remove(c);
                      }
                    }),
            ),
            title: Text(context.seatingText(c.label)),
            trailing: ReorderableDragStartListener(
              index: i,
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.drag_handle),
              ),
            ),
          );
        },
      ),
    ),
    actions: dialogActions([
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text('cancel'.tr),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, ColumnLayout(order, shown)),
        child: Text('save'.tr),
      ),
    ]),
  );
}
