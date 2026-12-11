import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/seating_labels.dart';
import '../../../shared/surface_card.dart';
import '../booking_controller.dart';
import '../booking_model.dart';

class BookingSeatingPicker extends StatefulWidget {
  const BookingSeatingPicker({
    super.key,
    required this.controller,
    required this.booking,
  });

  final BookingController controller;
  final Booking booking;

  static Future<Booking?> open(
    BuildContext context,
    BookingController controller,
    Booking booking,
  ) async {
    final picker = BookingSeatingPicker(
      controller: controller,
      booking: booking,
    );
    if (MediaQuery.sizeOf(context).width < 600) {
      return showModalBottomSheet<Booking>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        enableDrag: false,
        isDismissible: false,
        builder: (_) => FractionallySizedBox(heightFactor: .90, child: picker),
      );
    } else {
      return showDialog<Booking>(
        context: context,
        barrierDismissible: false,
        builder: (_) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: SizedBox(width: 520, height: 650, child: picker),
        ),
      );
    }
  }

  @override
  State<BookingSeatingPicker> createState() => _BookingSeatingPickerState();
}

class _BookingSeatingPickerState extends State<BookingSeatingPicker> {
  Booking get booking => widget.booking;
  late String? primary = booking.primaryTableId;
  late final extras = booking.additionalTableIds.toSet();
  List<BookingTableOption> tables = [];
  bool editingExtras = false, loading = true, saving = false;
  String query = '';
  String? selectedArea;
  BookingSeatingIssue? loadIssue, saveIssue;
  BookingSeatingIssue? get issue => loadIssue ?? saveIssue;
  bool get stale => issue?.reloadBooking == true;
  bool get blocked => issue?.blocked == true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      loadIssue = null;
    });
    try {
      final options = await widget.controller.loadSeating(booking);
      final known = options.map((table) => table.id).toSet();
      if (mounted) {
        setState(() {
          tables = [
            ...options,
            for (final id in [
              booking.primaryTableId,
              ...booking.additionalTableIds,
            ])
              if (id != null && !known.contains(id))
                BookingTableOption(
                  id,
                  id == booking.primaryTableId
                      ? booking.primaryTableLabel ?? context.seatingText('bk_primary_table')
                      : context.seatingText('bk_additional_tables'),
                  '',
                  'unavailable',
                ),
          ];
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => loadIssue = widget.controller.seatingError(error));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  bool get changed =>
      primary != booking.primaryTableId ||
      extras.length != booking.additionalTableIds.length ||
      !extras.containsAll(booking.additionalTableIds);

  bool get canSave =>
      changed &&
      !saving &&
      !stale &&
      !blocked &&
      (primary == null ||
          (!loading &&
              loadIssue == null &&
              [primary, ...extras].every(
                (id) =>
                    tables.any((table) => table.id == id && table.available),
              )));

  Future<void> save() async {
    if (!canSave) return;
    setState(() {
      saving = true;
      saveIssue = null;
    });
    try {
      final updated = await widget.controller.saveSeating(
        booking,
        primary,
        extras.toList(),
      );
      if (!mounted) return;
      setState(() => saving = false);
      Navigator.of(context).pop(updated);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        saving = false;
        saveIssue = widget.controller.seatingError(error);
      });
      if (!stale && !blocked) await load();
    }
  }

  void select(BookingTableOption table) {
    setState(() {
      saveIssue = null;
      if (editingExtras) {
        if (!extras.remove(table.id)) extras.add(table.id);
      } else {
        primary = table.id;
        extras.remove(table.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final removing = primary == null && booking.primaryTableId != null;
    final areas = {
      for (final table in tables)
        if (table.area.isNotEmpty) table.area,
    };
    final area = areas.length > 1 && areas.contains(selectedArea)
        ? selectedArea
        : null;
    final matches = tables
        .where(
          (table) =>
              (!editingExtras || table.id != primary) &&
              (area == null || table.area == area) &&
              '${table.label} ${table.area}'.toLowerCase().contains(query),
        )
        .toList();
    return PopScope(
      canPop: !saving,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                title: Text(
                  context.seatingText('bk_assign'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                subtitle: Text('${booking.dateLabel} · ${booking.time}'),
                trailing: IconButton(
                  onPressed: saving ? null : () => Navigator.of(context).pop(),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  icon: const Icon(Icons.close),
                ),
                enabled: !saving,
              ),
              const Divider(height: 1),
              if (!loading && loadIssue == null && !blocked) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      SegmentedButton<bool>(
                        segments: [
                          ButtonSegment(
                            value: false,
                            label: Text(context.seatingText('bk_primary_table')),
                          ),
                          ButtonSegment(
                            value: true,
                            enabled: primary != null,
                            label: Text(
                              context.seatingText('bk_additional_count', {
                                'count': '${extras.length}',
                              }),
                            ),
                          ),
                        ],
                        selected: {editingExtras},
                        onSelectionChanged: saving
                            ? null
                            : (selection) => setState(
                                () => editingExtras = selection.single,
                              ),
                      ),
                      if (booking.primaryTableId != null && primary != null)
                        TextButton(
                          onPressed: saving
                              ? null
                              : () => setState(() {
                                  primary = null;
                                  extras.clear();
                                  editingExtras = false;
                                }),
                          child: Text(context.seatingText('bk_unassign_tables')),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    enabled: !saving,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: context.seatingText('bk_table_search'),
                      isDense: true,
                    ),
                    onChanged: (text) =>
                        setState(() => query = text.trim().toLowerCase()),
                  ),
                ),
                if (areas.length > 1)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                    child: Row(
                      spacing: 8,
                      children: [
                        for (final group in [null, ...areas])
                          ChoiceChip(
                            label: Text(group ?? 'all'.tr),
                            selected: area == group,
                            showCheckmark: false,
                            onSelected: saving
                                ? null
                                : (_) => setState(() => selectedArea = group),
                          ),
                      ],
                    ),
                  ),
              ],
              Expanded(
                child: blocked || loadIssue != null
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Semantics(
                          liveRegion: true,
                          child: SurfaceCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 8,
                              children: [
                                Text(
                                  context.seatingText('bk_seating_not_saved'),
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                                Text(issue!.message),
                                if (!blocked && !stale)
                                  TextButton(
                                    onPressed: load,
                                    child: Text('retry'.tr),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      )
                    : loading
                    ? const Center(child: CircularProgressIndicator())
                    : matches.isEmpty
                    ? Center(child: Text(context.seatingText('bk_no_tables_match')))
                    : ListView.builder(
                        key: ValueKey(area),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        itemCount: matches.length,
                        itemBuilder: (context, index) {
                          final table = matches[index];
                          final selected = editingExtras
                              ? extras.contains(table.id)
                              : primary == table.id;
                          final description = [
                            table.area,
                            if (!table.available) 'bk_table_${table.state}'.tr,
                          ].where((text) => text.isNotEmpty).join(' · ');
                          return ListTile(
                            key: ValueKey(table.id),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            title: Text(table.label),
                            subtitle: description.isEmpty
                                ? null
                                : Text(description),
                            selected: selected,
                            enabled:
                                !saving &&
                                (table.available ||
                                    (editingExtras && selected)),
                            trailing: Icon(
                              editingExtras
                                  ? (selected
                                        ? Icons.check_box
                                        : Icons.check_box_outline_blank)
                                  : (selected
                                        ? Icons.radio_button_checked
                                        : Icons.radio_button_off),
                              size: 20,
                            ),
                            onTap: () => select(table),
                          );
                        },
                      ),
              ),
              if (removing && !blocked)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Text(context.seatingText('bk_unassign_message')),
                ),
              if (saveIssue != null && loadIssue == null && !blocked)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Text(
                    saveIssue!.message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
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
                      onPressed: saving
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: Text((blocked ? 'close' : 'cancel').tr),
                    ),
                    if (!blocked)
                      FilledButton(
                        onPressed: stale
                            ? reloadBooking
                            : (canSave ? save : null),
                        child: saving
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(
                                context.seatingText(stale
                                        ? 'bk_reload_booking'
                                        : removing
                                        ? 'bk_unassign_tables'
                                        : 'bk_save_tables'),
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

  void reloadBooking() {
    Navigator.of(context).pop();
    widget.controller.loadDetail(booking.id);
  }
}
