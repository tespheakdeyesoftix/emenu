import 'dart:async';

import 'package:emenu_pos/core/api_endpoint.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/store_booking_drafts.dart';
import 'package:emenu_pos/features/bookings/booking_controller.dart';
import 'package:emenu_pos/features/bookings/booking_model.dart';
import 'package:emenu_pos/features/bookings/booking_screen.dart';
import 'package:emenu_pos/features/bookings/booking_service.dart';
import 'package:emenu_pos/features/bookings/widgets/booking_check_in_dialog.dart';
import 'package:emenu_pos/features/bookings/widgets/booking_detail_sections.dart';
import 'package:emenu_pos/features/bookings/widgets/booking_detail_widget.dart';
import 'package:emenu_pos/features/bookings/widgets/booking_seating_picker.dart';
import 'package:emenu_pos/features/bookings/widgets/booking_tile.dart';
import 'package:emenu_pos/features/customers/customer_controller.dart';
import 'package:emenu_pos/features/customers/customer_service.dart';
import 'package:emenu_pos/features/customers/widgets/add_customer_dialog_widget.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/cart_line.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/receipt_register_fixture.dart';

Json row(String name, String day) => {
  'id': 'BK-$name',
  'guestName': name,
  'arrivalDate': day,
  'arrivalTime': '19:30',
  'pax': 3,
  'status': 'confirmed',
  'tableLabels': ['Terrace 2'],
};

Json page(List<Json> rows, {bool more = false}) => {
  'today': '2026-12-04',
  'rolloverSeconds': 3600,
  'hasMore': more,
  'bookings': rows,
};

class _BookingCustomerRegister extends RegisterController {
  _BookingCustomerRegister(super.database) {
    snapshot.value = {
      'context': {
        'capabilities': {'customer_directory': true},
      },
    };
  }

  @override
  Future<Json> requestCloudCustomers(Json input) async {
    if (input['operation'] == 'groups') return {'customer_groups': <Json>[]};
    expect(input['operation'], 'create');
    return {'id': 'guest', ...jsonObject(input['fields'])};
  }
}

void main() {
  setUpAll(tz.initializeTimeZones);

  test(
    'the store holds and submits a checked-in booking exactly once',
    () async {
      final register = await ReceiptTestRegister.create((_, _, _) async {});
      final db = register.database;
      addTearDown(db.close);
      await db.startStoreAuthority('booking-epoch', 'Asia/Phnom_Penh');
      final snapshot = (await db.readSnapshot('front'))!;
      register.snapshot.value = snapshot;
      final product = register.sales.products.first;
      final line = CartLine(product).quote(register.config);
      snapshot['catalog']['products'] = <Json>[];
      await db.saveSnapshot('front', snapshot);
      final bill = <String, dynamic>{
        'id': 'reserved-bill',
        'status': 'open',
        'revision': 1,
        'business_id': 'receipt',
        'profile_id': 'front',
        'branch_id': 'main',
        'table_id': 'table',
        'table_label': 'Patio A12',
        'table_code': 'A12',
        'customer_id': 'booking-guest',
        'customer_name': 'Guest from booking',
        'created_by': 'owner',
        'created_by_name': 'Dara',
        'currency': 'USD',
        'secondary_exchange_rate': '4000',
        'tax_mode': 'exclusive',
        'tax_rate_bps': 1000,
        'subtotal_minor': line['subtotal_minor'],
        'discount_minor': 0,
        'tax_minor': line['tax_minor'],
        'total_minor': line['total_minor'],
        'receipt': {
          'booking_id': 'BK-BOOKED',
          'store_booking_epoch': 'booking-epoch',
          'booking_routing': {
            product['id'] as String: {'allow_send_to_kitchen': true},
          },
        },
        'booking': {'id': 'BK-BOOKED', 'status': 'checked_in'},
        'lines': [
          {
            ...line,
            'line_key': 'booking-line',
            'product_name': product['name'],
            'product_code': product['code'],
            'status': 'new',
            'note': 'No ice',
          },
        ],
      };
      await adoptStoreBookingDraft(db, snapshot, 'different-epoch', bill);
      expect(await db.heldBill('front', 'reserved-bill'), isNull);
      await adoptStoreBookingDraft(db, snapshot, 'booking-epoch', bill);
      await adoptStoreBookingDraft(db, snapshot, 'booking-epoch', bill);
      final held = (await db.heldBill('front', 'reserved-bill'))!;
      expect(held.revision, 1);
      final payload = jsonObjectFromString(held.payload);
      expect(payload['booking_id'], 'BK-BOOKED');
      expect(payload, isNot(contains('booking')));
      register.heldBills.assignAll([held]);
      expect(await register.sales.openPendingOrder(held.id), isTrue);
      expect(register.sales.cart.single.note, 'No ice');
      expect(
        register.sales.cart.single.product['allow_send_to_kitchen'],
        isTrue,
      );
      expect(
        await register.sales.submitOrder(),
        isTrue,
        reason: '${register.errors}',
      );
      final event = await db.watchStoreEventHead().first;
      expect(event?.kind, 'submit_sale');
      expect(event?.resourceId, held.id);
      final submitted = (await db.heldBill('front', held.id))!;
      await adoptStoreBookingDraft(db, snapshot, 'booking-epoch', bill);
      expect(
        (await db.heldBill('front', held.id))?.revision,
        submitted.revision,
      );
    },
  );

  testWidgets('the rail and drawer open bookings for the current register', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(Get.reset);
    final register = (await tester.runAsync(
      () => ReceiptTestRegister.create((_, _, _) async {}),
    ))!;
    final searches = <String>[];
    final bookings = Get.put(
      BookingController(
        BookingService((_, query) async {
          searches.add(query['q'] ?? '');
          return page(searches.length == 4 ? [row('Sam', '2026-12-04')] : []);
        }),
      ),
      permanent: true,
    );
    bookings.arrivalCount.value = 2;
    await tester.pumpWidget(
      GetMaterialApp(
        translations: PosTranslations(),
        locale: const Locale('en'),
        home: RegisterShell(register),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byTooltip('Bookings'), matching: find.text('2')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Bookings'));
    await tester.pumpAndSettle();
    expect(find.text('No bookings for today or later'), findsOneWidget);
    final bar = find.byKey(const ValueKey('register-toolbar'));
    Finder inBar(Finder finder) => find.descendant(of: bar, matching: finder);
    final field = inBar(find.byType(TextField));
    final toggle = inBar(find.byType(SegmentedButton<bool>));
    final refresh = inBar(find.byTooltip('Refresh'));
    expect(field, findsOneWidget);
    expect(tester.getCenter(field).dx, greaterThan(tester.getCenter(bar).dx));
    expect(
      tester.getCenter(toggle).dx,
      greaterThan(tester.getCenter(field).dx),
    );
    expect(
      tester.getCenter(refresh).dx,
      greaterThan(tester.getCenter(toggle).dx),
    );
    expect(
      tester.getCenter(refresh).dy,
      closeTo(tester.getCenter(field).dy, 1),
    );
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    expect(searches, ['', '']);
    await tester.tap(inBar(find.byTooltip('Show cards')));
    await tester.pumpAndSettle();
    register.selectTab(RegisterController.sellTab);
    tester.view.physicalSize = const Size(390, 900);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bookings'));
    await tester.pumpAndSettle();
    expect(register.tab.value, RegisterController.bookingsTab);
    expect(find.byType(BookingScreen), findsOneWidget);
    expect(field, findsNothing);
    final searchIcon = inBar(
      find.byTooltip('Search by guest, phone or reference'),
    );
    expect(toggle, findsNothing);
    expect(refresh, findsNothing);
    expect(find.text('No bookings for today or later'), findsOneWidget);
    final list = find.descendant(
      of: find.byType(BookingScreen),
      matching: find.byType(CustomScrollView),
    );
    await tester.drag(
      list,
      const Offset(0, 360),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(searches, ['', '', '', '']);
    expect(find.text('Sam'), findsOneWidget);
    expect(tester.widget<BookingTile>(find.byType(BookingTile)).card, isFalse);
    await tester.drag(list, const Offset(0, 360));
    await tester.pumpAndSettle();
    expect(searches, ['', '', '', '', '']);
    expect(find.text('No bookings for today or later'), findsOneWidget);
    await tester.tap(searchIcon);
    await tester.pumpAndSettle();
    expect(field, findsOneWidget);
    expect(toggle, findsNothing);
    expect(refresh, findsNothing);
    expect(
      tester
          .widget<EditableText>(inBar(find.byType(EditableText)))
          .focusNode
          .hasFocus,
      isTrue,
    );
    await tester.enterText(field, 'Sam');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(inBar(find.byTooltip('Back')));
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(searches.last, 'Sam');
    await tester.tap(searchIcon);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, 'Sam');
    await tester.tap(inBar(find.byTooltip('Clear search')));
    await tester.pumpAndSettle();
    expect(searches.last, '');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    await tester.runAsync(register.database.close);
  });

  testWidgets('an open booking list rolls over at business midnight', (
    tester,
  ) async {
    var calls = 0;
    Get.put(
      BookingController(
        BookingService((_, _) async {
          calls++;
          final tomorrow = row('Sam', '2026-12-05');
          return {
            ...page([tomorrow]),
            'today': calls == 1 ? '2026-12-04' : '2026-12-05',
            'rolloverSeconds': calls == 1 ? 2 : 86400,
          };
        }),
      ),
    );
    addTearDown(Get.reset);
    await tester.pumpWidget(
      GetMaterialApp(
        translations: PosTranslations(),
        locale: const Locale('en'),
        home: const Scaffold(body: BookingScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Upcoming'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Today’s arrivals'), findsOneWidget);
    expect(calls, 2);
    await tester.pumpWidget(const SizedBox());
  });
  for (final width in [390.0, 1180.0]) {
    testWidgets('booking browsing and read-only details at ${width}px', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(Get.reset);
      final calls = <(String, Map<String, String>)>[];
      final ana = {...row('Ana', '2026-12-04'), 'status': 'requested'};
      const phone = '+855 (12) 345-678';
      final sam = {...row('Sam', '2026-12-08'), 'guestPhone': phone};
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger = tester.binding.defaultBinaryMessenger;
      final launched = <String>[];
      messenger.setMockMethodCallHandler(launcher, (call) async {
        expect(call.method, 'launch');
        final arguments = call.arguments as Map;
        expect(arguments['useWebView'], isFalse);
        launched.add(arguments['url'] as String);
        return width < 600;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
      final service = BookingService((path, query) async {
        calls.add((path, query));
        if (path == ApiEndpoint.bookingArrivals) {
          return switch ((query['page'], query['q'])) {
            ('2', null) => page([sam]),
            (_, 'Sam') => page([sam]),
            (_, null) => page([ana], more: true),
            _ => page([]),
          };
        }
        expect(path, '/bookings/BK-Sam');
        return {
          'booking': {
            ...sam,
            'branchName': 'Riverside',
            'adults': 2,
            'children': 1,
            'timezone': 'Asia/Phnom_Penh',
            'createdAt': '2026-12-03 20:15:00',
            'internalNote': 'High chair',
            'quote': [
              {
                'productName': 'Tea',
                'quantity': 2,
                'currency': 'USD',
                'unitPrice': 250,
                'discountBps': 500,
              },
            ],
          },
        };
      });
      Get.put(BookingController(service));
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: const Scaffold(body: BookingScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Today’s arrivals'), findsOneWidget);
      expect(find.text('04/12/2026 · 19:30'), findsOneWidget);
      expect(find.byIcon(Icons.phone_outlined), findsNothing);
      await tester.tap(find.text('Load more bookings'));
      await tester.pumpAndSettle();
      expect(find.text('Upcoming'), findsOneWidget);
      expect(find.text('Ana'), findsOneWidget);
      expect(find.text(phone), findsOneWidget);
      Color? badgeColor(String label) =>
          tester.widget<Text>(find.text(label)).style?.color;
      expect(badgeColor('Requested'), isNot(badgeColor('Confirmed')));
      if (width < 800) {
        expect(find.byTooltip('Show cards'), findsNothing);
        expect(find.byType(TextField), findsNothing);
        await tester.tap(find.byTooltip('Search by guest, phone or reference'));
        await tester.pumpAndSettle();
      } else {
        await tester.tap(find.byTooltip('Show cards'));
        await tester.pumpAndSettle();
        expect(find.text(phone), findsOneWidget);
        expect(
          tester
              .widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>))
              .selected,
          {true},
        );
      }
      await tester.enterText(find.byType(TextField), 'S');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.enterText(find.byType(TextField), 'Sam');
      await tester.pump(const Duration(milliseconds: 699));
      expect(calls, hasLength(2));
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpAndSettle();
      expect(calls.last.$2, {'page': '1', 'q': 'Sam'});
      expect(find.text('Ana'), findsNothing);
      await tester.tap(
        find.descendant(
          of: find.byType(BookingTile),
          matching: find.text('Sam'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(width < 600 ? BottomSheet : Dialog), findsOneWidget);
      final detail = find.byType(BookingDetailWidget);
      Finder inDetail(Finder finder) =>
          find.descendant(of: detail, matching: finder);
      expect(inDetail(find.text('08/12/2026 · 19:30')), findsWidgets);
      expect(inDetail(find.text('Terrace 2')), findsOneWidget);
      expect(inDetail(find.text('Assign table')), findsNothing);
      final callButton = find.descendant(
        of: find.byType(BookingOverviewCard),
        matching: find.widgetWithText(TextButton, phone),
      );
      await tester.tap(callButton);
      await tester.pumpAndSettle();
      expect(launched, ['tel:+85512345678']);
      expect(
        inDetail(find.text('Could not open a calling app for this number.')),
        width < 600 ? findsNothing : findsOneWidget,
      );
      final scrollable = inDetail(find.byType(Scrollable)).first;
      for (final (title, content) in [
        ('Guest details', phone),
        ('Visit details', 'No departure estimate'),
        ('Requests and notes', 'High chair'),
        ('Preordered items', r'$2.50 each'),
      ]) {
        final header = inDetail(find.text(title));
        final field = find.descendant(
          of: find.ancestor(of: header, matching: find.byType(ExpansionTile)),
          matching: find.text(content),
        );
        await tester.scrollUntilVisible(header, 180, scrollable: scrollable);
        expect(field, findsNothing);
        await tester.tap(header);
        await tester.pumpAndSettle();
        expect(field, findsOneWidget);
        await tester.tap(header);
        await tester.pumpAndSettle();
        expect(field, findsNothing);
      }
      await tester.scrollUntilVisible(
        find.text('04/12/2026 · 03:15'),
        250,
        scrollable: scrollable,
      );
      expect(find.text('04/12/2026 · 03:15'), findsOneWidget);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.text('Booking details'), findsNothing);
      expect(calls, hasLength(4));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final width in [390.0, 1180.0]) {
    testWidgets(
      'assign, retry and unassign from booking detail at ${width}px',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 900);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(Get.reset);
        Json current = {
          ...row('Sam', '2026-12-04'),
          'tableLabels': <String>[],
          'tableId': null,
          'revision': 1,
          'canAssignTables': true,
        };
        var failOnce = true;
        var multipleGroups = true;
        var internetAvailable = true;
        const offline = PosApiError(0, 'OFFLINE', 'The server is unreachable.');
        final writes = <Json>[];
        final unassignSaved = Completer<void>();
        Get.put(
          BookingController(
            BookingService(
              (path, query) async {
                if (!internetAvailable) throw offline;
                if (path == ApiEndpoint.bookingArrivals) return page([current]);
                if (path.endsWith('/table-availability')) {
                  return {
                    'revision': current['revision'],
                    'tables': [
                      for (final (id, label, state, area) in [
                        ('main', 'A1', 'available', 'Terrace'),
                        ('extra', 'A2', 'available', 'Dining room'),
                        ('busy', 'A3', 'occupied', 'Dining room'),
                        ('booked', 'A4', 'booked', 'Terrace'),
                      ])
                        {
                          'id': id,
                          'label': label,
                          'area': multipleGroups ? area : 'Terrace',
                          'state': state,
                        },
                    ],
                  };
                }
                return {'booking': current};
              },
              write: (path, key, body) async {
                expect(path, '/bookings/BK-Sam/seating');
                expect(key, isNotEmpty);
                if (!internetAvailable) throw offline;
                writes.add(body);
                if (failOnce) {
                  failOnce = false;
                  throw const PosApiError(
                    409,
                    'STATE_CHANGED',
                    'Table unavailable',
                  );
                }
                if (body['tableId'] == null) await unassignSaved.future;
                current = {
                  ...current,
                  ...body,
                  'revision': (body['revision'] as int) + 1,
                  'tableLabels': body['tableId'] == null
                      ? <String>[]
                      : ['A1', 'A2'],
                };
                return {'booking': current};
              },
            ),
          ),
        );
        await tester.pumpWidget(
          GetMaterialApp(
            translations: PosTranslations(),
            locale: const Locale('en'),
            home: const Scaffold(body: BookingScreen()),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> tap(Finder finder) async {
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        await tap(find.byType(BookingTile));
        await tap(find.text('Assign table'));
        expect(find.byType(BookingSeatingPicker), findsOneWidget);
        expect(
          find.byType(width < 600 ? BottomSheet : Dialog),
          findsNWidgets(2),
        );
        expect(
          tester.widget<ListTile>(find.byKey(const ValueKey('busy'))).enabled,
          isFalse,
        );
        expect(
          tester.widget<ListTile>(find.byKey(const ValueKey('booked'))).enabled,
          isFalse,
        );
        final allGroups = find.widgetWithText(ChoiceChip, 'All');
        final terrace = find.widgetWithText(ChoiceChip, 'Terrace');
        final diningRoom = find.widgetWithText(ChoiceChip, 'Dining room');
        expect(tester.widget<ChoiceChip>(allGroups).selected, isTrue);
        await tap(terrace);
        expect(find.byKey(const ValueKey('main')), findsOneWidget);
        expect(find.byKey(const ValueKey('extra')), findsNothing);
        await tap(allGroups);
        expect(find.byKey(const ValueKey('extra')), findsOneWidget);
        await tap(find.text('A1'));
        await tap(find.text('Additional (0)'));
        await tap(diningRoom);
        final search = find.descendant(
          of: find.byType(BookingSeatingPicker),
          matching: find.byType(TextField),
        );
        await tester.enterText(search, 'A4');
        await tester.pumpAndSettle();
        expect(find.text('No matching tables.'), findsOneWidget);
        await tester.enterText(search, '');
        await tester.pumpAndSettle();
        await tap(find.text('A2'));
        await tap(find.text('Save table assignment'));
        expect(
          find.text(
            'The server couldn’t save the table change. Review the refreshed table list. If the table still appears free, reopen the booking and try again.',
          ),
          findsOneWidget,
        );
        await tap(find.text('Save table assignment'));
        expect(writes.last, {
          'revision': 1,
          'tableId': 'main',
          'extraTables': ['extra'],
        });
        expect(find.text('Change tables'), findsOneWidget);
        expect(find.text('A1'), findsOneWidget);
        expect(find.text('A2'), findsOneWidget);
        await tap(find.text('Unassign tables'));
        final confirmation = find.byType(AlertDialog);
        expect(confirmation, findsOneWidget);
        final surface = find
            .descendant(of: confirmation, matching: find.byType(Material))
            .first;
        expect(tester.getSize(surface).height, lessThan(350));
        expect(find.byType(BookingSeatingPicker), findsNothing);
        expect(
          find.text(
            'This will release the primary table and all additional tables from this booking.',
          ),
          findsOneWidget,
        );
        await tap(find.text('Cancel'));
        expect(writes, hasLength(2));
        await tap(find.text('Unassign tables'));
        final confirm = find.widgetWithText(FilledButton, 'Unassign tables');
        await tester.tap(confirm);
        await tester.pump();
        expect(confirmation, findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.descendant(
                  of: confirmation,
                  matching: find.byType(FilledButton),
                ),
              )
              .onPressed,
          isNull,
        );
        expect(writes.last, {
          'revision': 2,
          'tableId': null,
          'extraTables': [],
        });
        unassignSaved.complete();
        await tester.pumpAndSettle();
        expect(confirmation, findsNothing);
        expect(find.text('No table assigned'), findsOneWidget);
        expect(find.text('A1'), findsNothing);
        multipleGroups = false;
        await tap(find.text('Assign table'));
        expect(find.byType(ChoiceChip), findsNothing);
        expect(find.byKey(const ValueKey('main')), findsOneWidget);
        await tap(find.text('A1'));
        internetAvailable = false;
        await tap(find.text('Save table assignment'));
        final guidance = find.textContaining(
          'Booking management needs an internet connection.',
        );
        expect(guidance.hitTestable(), findsOneWidget);
        expect(find.text('Save table assignment'), findsNothing);
        expect(writes, hasLength(3));
        await tap(find.widgetWithText(TextButton, 'Close'));
        expect(guidance, findsOneWidget);
        expect(find.text('Assign table'), findsNothing);
        expect(find.text('No table assigned'), findsOneWidget);
        await tap(find.byType(CloseButton));
        await tap(find.byType(BookingTile));
        expect(guidance, findsOneWidget);
        expect(find.text('Assign table'), findsNothing);
        internetAvailable = true;
        await tap(find.text('Retry'));
        await tap(find.text('Assign table'));
        await tap(find.text('A1'));
        await tap(find.text('Save table assignment'));
        expect(writes, hasLength(4));
        expect(writes.last['tableId'], 'main');

        await tap(find.text('Unassign tables'));
        internetAvailable = false;
        await tap(confirm);
        expect(guidance.hitTestable(), findsOneWidget);
        expect(writes, hasLength(4));
        await tap(find.widgetWithText(TextButton, 'Close'));
        expect(find.text('A1'), findsOneWidget);
        expect(find.text('Unassign tables'), findsNothing);
        internetAvailable = true;
        await tap(find.text('Reload booking'));
        expect(find.text('Unassign tables'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final width in [420.0, 1180.0]) {
    testWidgets(
      'check-in changes table and uses the customer dialog at ${width}px',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 1000);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(Get.reset);
        final fixture = (await tester.runAsync(
          () => ReceiptTestRegister.create((_, _, _) async {}),
        ))!;
        addTearDown(fixture.database.close);
        Get.put(
          CustomerController(
            CustomerService(_BookingCustomerRegister(fixture.database)),
          ),
        );
        const phone = '012345678';
        final booking = Booking({
          ...row('Sam', '2026-12-04'),
          'guestPhone': phone,
          'revision': 1,
          'tableId': 'terrace',
          'canCheckIn': true,
          'canAssignTables': true,
        });
        final writes = <Json>[];
        var tableChanged = false;
        final controller = Get.put(
          BookingController(
            BookingService(
              (path, _) async {
                if (path.endsWith('/table-availability')) {
                  return {
                    'revision': 1,
                    'tables': [
                      {
                        'id': 'terrace',
                        'label': 'Terrace 2',
                        'area': 'Terrace',
                        'state': 'available',
                      },
                      {
                        'id': 'roof',
                        'label': 'Roof 1',
                        'area': 'Terrace',
                        'state': 'available',
                      },
                    ],
                  };
                }
                return {
                  'revision': tableChanged ? 2 : 1,
                  'table': {'label': tableChanged ? 'Roof 1' : 'Terrace 2'},
                  'priceKey': 'prices',
                  'currency': 'USD',
                  'matches': <Json>[],
                  'items': [
                    {
                      'productName': 'Seasoning',
                      'quantity': 1,
                      'available': false,
                      'unavailableReason': 'portion',
                    },
                  ],
                };
              },
              write: (path, _, body) async {
                if (path.endsWith('/seating')) {
                  expect(body['tableId'], 'roof');
                  tableChanged = true;
                  return {
                    'booking': {
                      'tableId': 'roof',
                      'revision': 2,
                      'tableLabels': ['Roof 1'],
                    },
                  };
                }
                writes.add(body);
                return {'id': 'sale-1', 'created_at': '2026-12-04T11:30:00Z'};
              },
            ),
          ),
        );
        await tester.pumpWidget(
          GetMaterialApp(
            locale: const Locale('en'),
            translations: PosTranslations(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      BookingCheckInDialog.open(context, controller, booking),
                  child: const Text('Review booking'),
                ),
              ),
            ),
          ),
        );
        Future<void> tap(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        await tap(find.text('Review booking'));
        expect(find.text(phone), findsOneWidget);
        final confirm = find.widgetWithText(FilledButton, 'Confirm check-in');
        expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
        await tap(find.text('Change table'));
        await tap(find.text('Roof 1'));
        await tap(find.text('Save table assignment'));
        expect(find.text('Roof 1'), findsOneWidget);
        await tap(find.text('Add customer'));
        expect(find.byType(AddCustomerDialogWidget), findsOneWidget);
        final name = find.widgetWithText(TextFormField, 'Customer name *');
        final number = find.widgetWithText(TextFormField, 'Phone number');
        final email = find.widgetWithText(TextFormField, 'Email address');
        expect(
          find.descendant(of: name, matching: find.text('Sam')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: number, matching: find.text(phone)),
          findsOneWidget,
        );
        await tester.enterText(name, 'Sam Sok');
        await tester.enterText(email, 'sam@example.test');
        await tap(find.widgetWithText(FilledButton, 'Save'));
        expect(find.text('Sam Sok'), findsOneWidget);
        expect(find.textContaining('sam@example.test'), findsOneWidget);
        expect(writes, isEmpty);
        await tap(confirm);
        expect(writes.single['customerId'], 'guest');
        expect(writes.single['useSelectedCustomer'], isTrue);
        expect(writes.single['revision'], 2);
        expect(find.text('Checked in'), findsOneWidget);
      },
    );

    testWidgets(
      'check-in stays in the booking footer and reviews choices at ${width}px',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 1100);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(Get.reset);
        final current = {
          ...row('Sam', '2026-12-04'),
          'revision': 4,
          'tableId': 'terrace',
          'canCheckIn': true,
        };
        final requested = {...row('Ana', '2026-12-04'), 'status': 'requested'};
        final saved = <Json>[];
        final keys = <String>[];
        var acknowledged = false;
        var orderOpenAttempts = 0;
        Get.put(
          BookingController(
            BookingService(
              (path, query) async {
                if (path == ApiEndpoint.bookingArrivals) {
                  return page([requested, current]);
                }
                if (path.endsWith('/BK-Ana')) return {'booking': requested};
                if (path.endsWith('/BK-Sam')) return {'booking': current};
                expect(path, '/bookings/BK-Sam/check-in');
                return {
                  'revision': 4,
                  'priceKey': 'pricing-v1',
                  'currency': 'USD',
                  'table': {'label': 'Terrace 2', 'occupied': false},
                  'storeHandoff': width >= 600,
                  'matches': [
                    {
                      'id': 'guest',
                      'name': 'Existing Sam',
                      'phone': '012345678',
                    },
                  ],
                  'items': [
                    for (final (name, changed) in [
                      ('Tea', true),
                      ('Coffee', false),
                    ])
                      {
                        'productName': name,
                        'quantity': 1,
                        'currency': 'USD',
                        'quotePrice': 200,
                        'currentPrice': changed ? 250 : 200,
                        'available': true,
                        'priceChanged': changed,
                      },
                  ],
                };
              },
              write: (path, key, body) async {
                expect(path, '/bookings/BK-Sam/check-in');
                saved.add(body);
                keys.add(key);
                if (saved.length == 1) {
                  throw const PosApiError(0, 'TIMEOUT', 'Retry');
                }
                return {'id': 'sale-1', 'created_at': '2026-12-04T11:30:00Z'};
              },
              isTableHeld: (id) => id == 'terrace',
              onBookingChanged: () => acknowledged = true,
            ),
            openCheckedInOrder: (id, storeHandoff, isCurrent) async {
              expect(id, 'sale-1');
              expect(storeHandoff, width >= 600);
              expect(isCurrent(), isTrue);
              orderOpenAttempts++;
              if (storeHandoff && orderOpenAttempts == 1) {
                throw const FormatException('bk_checkin_order_waiting');
              }
              return true;
            },
          ),
        );
        await tester.pumpWidget(
          GetMaterialApp(
            translations: PosTranslations(),
            locale: const Locale('en'),
            home: const Scaffold(body: BookingScreen()),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> tap(Finder target) async {
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        await tap(find.text('Ana'));
        expect(find.text('Check in'), findsNothing);
        await tap(find.byType(CloseButton));
        await tap(find.text('Sam'));
        final detailList = find.descendant(
          of: find.byType(BookingDetailWidget),
          matching: find.byType(ListView),
        );
        final checkIn = find.widgetWithText(FilledButton, 'Check in');
        final footerPosition = tester.getTopLeft(checkIn);
        expect(
          footerPosition.dy,
          greaterThan(tester.getBottomLeft(detailList).dy),
        );
        await tester.drag(detailList, const Offset(0, -260));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(checkIn), footerPosition);
        await tap(checkIn);
        final dialog = find.byType(BookingCheckInDialog);
        expect(dialog, findsOneWidget);
        final submit = find.widgetWithText(FilledButton, 'Confirm check-in');
        bool canSubmit() =>
            tester.widget<FilledButton>(submit).onPressed != null;
        expect(canSubmit(), false);
        await tap(find.text('Create a separate bill on this table'));
        await tap(find.text('Existing Sam'));
        expect(canSubmit(), false);
        await tap(find.text('Select all'));
        expect(find.text('2 selected'), findsOneWidget);
        await tap(find.text('1 × Coffee'));
        expect(find.text('1 selected'), findsOneWidget);
        expect(canSubmit(), false);
        await tap(find.textContaining('Keep quoted price'));
        expect(canSubmit(), true);
        await tap(submit);
        expect(
          find
              .textContaining(
                'Booking management needs an internet connection.',
              )
              .hitTestable(),
          findsOneWidget,
        );
        await tap(submit);
        expect(keys, hasLength(2));
        expect(keys.first, keys.last);
        expect(saved.first, saved.last);
        expect(saved.last, {
          'revision': 4,
          'shareTable': true,
          'customerId': 'guest',
          'priceKey': 'pricing-v1',
          'items': [
            {'index': 0, 'price': 'quote'},
          ],
        });
        expect(acknowledged, true);
        expect(
          find.text(
            'The order for table Terrace 2 is on hold.\n'
            'Open it to review and submit.',
          ),
          findsOneWidget,
        );
        final openOrder = find.widgetWithText(
          FilledButton,
          'View and Submit Order',
        );
        expect(orderOpenAttempts, 0);
        await tap(openOrder);
        if (width >= 600) {
          expect(
            find.text(
              'The store server is still receiving the order. Try again in a moment.',
            ),
            findsOneWidget,
          );
          await tap(openOrder);
        }
        expect(orderOpenAttempts, width >= 600 ? 2 : 1);
        expect(find.byType(BookingDetailWidget), findsNothing);
        expect(openOrder, findsNothing);
        expect(find.text('Check in'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  test('slow previous searches and dismissed details cannot overwrite the current view', () async {
    final slow = Completer<Json>(), slowDetail = Completer<Json>();
    final c = BookingController(
      BookingService((path, query) async {
        if (path.endsWith('BK-Sam')) return slowDetail.future;
        if (query['q'] == null) return slow.future;
        return page([row('Sam', '2026-12-04')]);
      }),
    );
    final view = c.enter();
    c.submitSearch('Sam');
    await Future<void>.delayed(Duration.zero);
    slow.complete(page([row('Outdated', '2026-12-04')]));
    await Future<void>.delayed(Duration.zero);
    expect(c.items.single.name, 'Sam');
    final request = c.loadDetail('BK-Sam');
    c.leave(view);
    slowDetail.complete({'booking': row('Sam', '2026-12-04')});
    await request;
    expect(c.detail.value, isNull);
    c.onClose();
  });
}
