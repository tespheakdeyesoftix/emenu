import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/empty_state_widget.dart';
import '../../shared/register_app_bar.dart';
import 'booking_controller.dart';
import 'booking_model.dart';
import 'widgets/booking_detail_widget.dart';
import 'widgets/booking_tile.dart';
import 'widgets/booking_toolbar.dart';

class BookingScreen extends StatefulWidget {
  const BookingScreen({super.key, this.layout});

  final Widget Function(
    Widget body, {
    Widget? toolbar,
    bool? compactSearchOpen,
  })?
  layout;

  @override
  State<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends State<BookingScreen>
    with WidgetsBindingObserver {
  late final controller = Get.find<BookingController>();
  late final int _view;
  ModalRoute<void>? _detailRoute;
  bool _searchOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _view = controller.enter();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(controller.reload());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.leave(_view);
    final route = _detailRoute;
    if (route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
    }
    super.dispose();
  }

  Future<void> _open(Booking booking) async {
    unawaited(controller.loadDetail(booking.id));
    await BookingDetailWidget.open(context, (context) {
      _detailRoute = ModalRoute.of<void>(context);
      return BookingDetailWidget(controller: controller, id: booking.id);
    });
    if (mounted) {
      _detailRoute = null;
      controller.resetDetail();
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact =
          constraints.maxWidth <
          800 * MediaQuery.textScalerOf(context).scale(14) / 14;
      final toolbar = BookingToolbar(
        controller: controller,
        compact: compact,
        searchOpen: _searchOpen,
        onSearchToggle: () => setState(() => _searchOpen = !_searchOpen),
      );
      final expanded = compact ? _searchOpen : null;
      final body = _bookingList(compact: compact);
      return widget.layout?.call(
            body,
            toolbar: toolbar,
            compactSearchOpen: expanded,
          ) ??
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: RegisterAppBar(
                  title: Text('bk_bookings'.tr),
                  actions: const [],
                  toolbar: toolbar,
                  compactSearchOpen: expanded,
                ),
              ),
              Expanded(child: body),
            ],
          );
    },
  );

  Widget _bookingList({required bool compact}) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1120),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: LayoutBuilder(
          builder: (context, box) => Obx(() {
            final loading = controller.loading.value;
            final items = controller.items.toList();
            final error = controller.error.value;
            final today = controller.today.value;
            final cards = !compact && controller.cards.value;
            final columns = cards
                ? (box.maxWidth / 290).floor().clamp(1, 4)
                : 1;
            final groups = [
              ('bk_arrivals', items.where((b) => b.day == today).toList()),
              (
                'bk_upcoming',
                items.where((b) => b.day.compareTo(today) > 0).toList(),
              ),
            ];
            final scrollBehavior = ScrollConfiguration.of(context);
            return RefreshIndicator(
              onRefresh: controller.reload,
              child: CustomScrollView(
                scrollBehavior: compact
                    ? scrollBehavior.copyWith(
                        dragDevices: {
                          ...scrollBehavior.dragDevices,
                          PointerDeviceKind.mouse,
                        },
                      )
                    : null,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (loading || items.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: loading
                          ? const Center(child: CircularProgressIndicator())
                          : EmptyStateWidget(
                              icon: error == null
                                  ? Icons.event_available_outlined
                                  : Icons.cloud_off_outlined,
                              title:
                                  error ??
                                  (controller.query.isEmpty
                                          ? 'bk_empty'
                                          : 'bk_no_matches')
                                      .tr,
                              action: error == null
                                  ? null
                                  : TextButton(
                                      onPressed: controller.reload,
                                      child: Text('retry'.tr),
                                    ),
                            ),
                    )
                  else ...[
                    for (final (title, bookings) in groups)
                      if (bookings.isNotEmpty) ...[
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(2, 8, 2, 10),
                            child: Text(
                              title.tr,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ),
                        SliverList.builder(
                          itemCount: (bookings.length / columns).ceil(),
                          itemBuilder: (context, row) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 8,
                              children: [
                                for (var col = 0; col < columns; col++)
                                  Expanded(
                                    child: row * columns + col < bookings.length
                                        ? BookingTile(
                                            booking:
                                                bookings[row * columns + col],
                                            card: cards,
                                            onTap: () => _open(
                                              bookings[row * columns + col],
                                            ),
                                          )
                                        : const SizedBox.shrink(),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    if (error != null)
                      SliverToBoxAdapter(
                        child: Text(error, textAlign: TextAlign.center),
                      ),
                    if (controller.hasMore.value)
                      SliverToBoxAdapter(
                        child: Center(
                          child: controller.loadingMore.value
                              ? const CircularProgressIndicator()
                              : OutlinedButton(
                                  onPressed: controller.more,
                                  child: Text(
                                    (error == null ? 'bk_more' : 'retry').tr,
                                  ),
                                ),
                        ),
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 16)),
                  ],
                ],
              ),
            );
          }),
        ),
      ),
    ),
  );
}
