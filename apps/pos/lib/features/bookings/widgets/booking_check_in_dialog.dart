import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/seating_labels.dart';
import '../../../core/pos_api.dart';
import '../../../shared/surface_card.dart';
import '../../customers/customer_controller.dart';
import '../booking_controller.dart';
import '../booking_model.dart';
import 'booking_check_in_customer.dart';
import 'booking_check_in_items.dart';
import 'booking_check_in_success.dart';
import 'booking_seating_picker.dart';

typedef _CheckInResult = ({String table, bool storeHandoff, String? saleId});

class BookingCheckInDialog extends StatefulWidget {
  const BookingCheckInDialog({
    super.key,
    required this.controller,
    required this.booking,
  });

  final Booking booking;
  final BookingController controller;

  static Future<bool> open(
    BuildContext context,
    BookingController controller,
    Booking booking,
  ) async {
    final dialog = BookingCheckInDialog(
      controller: controller,
      booking: booking,
    );
    final result = MediaQuery.sizeOf(context).width < 600
        ? await showModalBottomSheet<_CheckInResult>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            showDragHandle: true,
            isDismissible: false,
            enableDrag: false,
            builder: (context) => Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: FractionallySizedBox(heightFactor: .92, child: dialog),
            ),
          )
        : await showDialog<_CheckInResult>(
            context: context,
            barrierDismissible: false,
            builder: (_) => Dialog(
              clipBehavior: Clip.antiAlias,
              child: SizedBox(width: 640, height: 710, child: dialog),
            ),
          );
    if (result == null || !context.mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (_) => BookingCheckInSuccess(
            table: result.table,
            openOrder: (current) async {
              final id = result.saleId;
              final open = controller.openCheckedInOrder;
              return id != null &&
                  open != null &&
                  await open(id, result.storeHandoff, current);
            },
          ),
        ) ??
        false;
  }

  @override
  State<BookingCheckInDialog> createState() => _BookingCheckInDialogState();
}

class _BookingCheckInDialogState extends State<BookingCheckInDialog> {
  late Booking booking = widget.booking;
  BookingCheckInReview? review;
  final selected = <int>{};
  final priceChoices = <int, String>{};
  String? customerId, error, errorCode, commandId, submittedChoices;
  Json? createdCustomer;
  bool loading = true,
      saving = false,
      shareTable = false,
      reviewedItems = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  void clearError() {
    error = null;
    errorCode = null;
  }

  Future<void> load({bool keepItems = false}) async {
    final previousKey = review?.priceKey;
    setState(() {
      loading = true;
      review = null;
      clearError();
    });
    try {
      final result = await widget.controller.reviewCheckIn(booking);
      if (!mounted) return;
      setState(() {
        review = result;
        if (!keepItems || previousKey != result.priceKey) {
          selected.clear();
          reviewedItems = !result.items.any(
            (item) => item['available'] == true,
          );
          priceChoices.clear();
        }
        shareTable = false;
        if (createdCustomer == null &&
            !result.customers.any((row) => row['id'] == customerId)) {
          customerId = null;
        }
        commandId = null;
      });
    } catch (failure) {
      if (mounted) setState(() => showError(failure));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void showError(Object failure) {
    error = widget.controller.checkInError(failure);
    errorCode = failure is PosApiError ? failure.code : null;
  }

  bool get needsReload => const {
    'BOOKING_CHANGED',
    'BOOKING_CHECKIN_STATUS',
    'BOOKING_CUSTOMER_CHANGED',
    'BOOKING_PRICES_CHANGED',
    'BOOKING_TABLE_OCCUPIED',
  }.contains(errorCode);

  bool get bookingChanged =>
      errorCode == 'BOOKING_CHANGED' || errorCode == 'BOOKING_CHECKIN_STATUS';

  Future<void> changeTable() async {
    final updated = await BookingSeatingPicker.open(
      context,
      widget.controller,
      booking,
    );
    if (updated == null || !mounted) return;
    booking = updated;
    await load(keepItems: true);
  }

  Future<void> createCustomer() async {
    final customer = await Get.find<CustomerController>().edit(
      context,
      directCloud: true,
      initial: {'name': booking.name, 'phone_number': booking.phone},
    );
    if (customer == null || !mounted) return;
    setState(() {
      createdCustomer = customer;
      customerId = customer['id'] as String;
    });
  }

  bool get canSave {
    final data = review;
    return data != null &&
        !loading &&
        !saving &&
        !needsReload &&
        reviewedItems &&
        (!data.occupied || shareTable) &&
        (data.customers.isEmpty || customerId != null) &&
        selected.every(
          (index) =>
              data.items[index]['priceChanged'] != true ||
              priceChoices.containsKey(index),
        );
  }

  Future<void> confirm() async {
    final data = review!;
    final choices = <String, dynamic>{
      'shareTable': shareTable,
      'customerId': customerId,
      if (createdCustomer?['id'] == customerId && customerId != null)
        'useSelectedCustomer': true,
      'priceKey': data.priceKey,
      'items': [
        for (final index in selected.toList()..sort())
          {'index': index, 'price': priceChoices[index] ?? 'current'},
      ],
    };
    final serialized = jsonEncode(choices);
    // Retry an ambiguous response using the same command ID and selection.
    if (commandId == null || serialized != submittedChoices) {
      commandId = const Uuid().v4();
      submittedChoices = serialized;
    }
    setState(() {
      saving = true;
      clearError();
    });
    try {
      final checkedIn = await widget.controller.checkIn(
        booking,
        commandId!,
        choices,
      );
      if (mounted) {
        Navigator.of(context).pop((
          table: data.tableLabel,
          storeHandoff: data.storeHandoff,
          saleId: checkedIn.saleId,
        ));
      }
    } catch (failure) {
      if (mounted) setState(() => showError(failure));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void reloadBooking() {
    Navigator.pop(context);
    widget.controller.loadDetail(booking.id);
  }

  @override
  Widget build(BuildContext context) {
    final data = review;
    final matches = [
      ...?data?.customers,
      if (createdCustomer case final customer?
          when data?.customers.any((row) => row['id'] == customer['id']) !=
              true)
        customer,
    ];
    final actionNeeded = data == null || needsReload || saving
        ? null
        : data.occupied && !shareTable
        ? 'bk_checkin_need_table'
        : matches.isNotEmpty && customerId == null
        ? 'bk_checkin_select_customer'
        : !reviewedItems
        ? 'bk_checkin_review_items'
        : selected.any(
            (index) =>
                data.items[index]['priceChanged'] == true &&
                !priceChoices.containsKey(index),
          )
        ? 'bk_checkin_review_prices'
        : null;
    return PopScope(
      canPop: !saving,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            ListTile(
              title: Text(
                'bk_checkin'.tr,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              subtitle: Text(
                widget.booking.name.isEmpty
                    ? widget.booking.id
                    : widget.booking.name,
              ),
              trailing: IconButton(
                onPressed: saving ? null : () => Navigator.pop(context),
                icon: const Icon(Icons.close),
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              ),
              enabled: !saving,
            ),
            const Divider(height: 1),
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      children: [
                        _table(data),
                        if (data != null) ...[
                          const SizedBox(height: 12),
                          BookingCheckInCustomer(
                            booking: booking,
                            matches: matches,
                            selectedId: customerId,
                            enabled: !saving && !needsReload,
                            onSelect: (value) =>
                                setState(() => customerId = value),
                            onCreate: Get.isRegistered<CustomerController>()
                                ? createCustomer
                                : null,
                          ),
                          const SizedBox(height: 12),
                          BookingCheckInItems(
                            review: data,
                            selected: selected,
                            prices: priceChoices,
                            enabled: !saving && !needsReload,
                            onSelect: (index, value) => setState(() {
                              reviewedItems = true;
                              if (value) {
                                selected.add(index);
                              } else {
                                selected.remove(index);
                              }
                            }),
                            onSelectAll: (value) => setState(() {
                              reviewedItems = true;
                              selected.clear();
                              if (value) {
                                for (final (index, item)
                                    in data.items.indexed) {
                                  if (item['available'] == true) {
                                    selected.add(index);
                                  }
                                }
                              }
                            }),
                            onPrice: (index, price) =>
                                setState(() => priceChoices[index] = price),
                          ),
                        ],
                      ],
                    ),
            ),
            if (error case final message?)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: SurfaceCard(
                  padding: const EdgeInsets.all(12),
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Semantics(liveRegion: true, child: Text(message)),
                ),
              ),
            if (error == null && actionNeeded != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(context.seatingText(actionNeeded)),
              ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                overflowSpacing: 8,
                children: [
                  TextButton(
                    onPressed: saving ? null : () => Navigator.pop(context),
                    child: Text('cancel'.tr),
                  ),
                  if (bookingChanged)
                    FilledButton(
                      onPressed: reloadBooking,
                      child: Text('bk_reload_booking'.tr),
                    )
                  else if (needsReload || (!loading && data == null))
                    FilledButton(onPressed: load, child: Text('retry'.tr))
                  else
                    FilledButton.icon(
                      onPressed: canSave ? confirm : null,
                      icon: saving
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.login),
                      label: Text('bk_checkin_confirm'.tr),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _table(BookingCheckInReview? data) => SurfaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: Text(
                context.seatingText('bk_primary_table'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (booking.canAssignTables)
              OutlinedButton.icon(
                onPressed: saving || bookingChanged ? null : changeTable,
                icon: const Icon(Icons.table_restaurant_outlined),
                label: Text(
                  context.seatingText(booking.primaryTableId == null
                      ? 'bk_assign'
                      : 'bk_checkin_change_table'),
                ),
              ),
          ],
        ),
        Text(
          data?.tableLabel ?? booking.primaryTableLabel ?? 'bk_unassigned'.tr,
        ),
        if (data?.occupied == true)
          Material(
            type: MaterialType.transparency,
            child: CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(context.seatingText('bk_checkin_share_table')),
              subtitle: Text(context.seatingText('bk_checkin_occupied')),
              value: shareTable,
              onChanged: saving || needsReload
                  ? null
                  : (value) => setState(() => shareTable = value == true),
            ),
          ),
      ],
    ),
  );
}
