import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/bookings/booking_controller.dart';
import 'package:emenu_pos/features/bookings/booking_model.dart';
import 'package:emenu_pos/features/bookings/widgets/booking_detail_sections.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/widgets/select_table_number_widget.dart';
import 'package:emenu_pos/shared/seating_labels.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as timezones;

import 'support/receipt_register_fixture.dart';

void main() {
  setUpAll(timezones.initializeTimeZones);

  testWidgets('seating labels work before the register snapshot loads', (
    tester,
  ) async {
    final register = (await tester.runAsync(
      () => ReceiptTestRegister.create((_, _, _) async {}),
    ))!;
    final snapshot = register.snapshot.value!;
    final data = jsonObject(snapshot['context']);
    register.snapshot.value = null;
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('en'),
        translations: PosTranslations(),
        builder: (_, child) =>
            RegisterFeedbackLayer(controller: register, child: child!),
        home: Scaffold(
          body: Builder(
            builder: (context) => Text(context.seatingText('table_plan')),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Table plan'), findsOneWidget);
    expect(register.canShowTherapists, isFalse);

    register.snapshot.value = {
      ...snapshot,
      'context': {
        ...data,
        'business': {
          ...jsonObject(data['business']),
          'business_type': 'Spa & Massage',
          'business_type_group': 'health_beauty',
        },
      },
    };
    await tester.pump();
    expect(find.text('Room Plan'), findsOneWidget);
    expect(register.canShowTherapists, isTrue);

    register.snapshot.value = null;
    await tester.pump();
    expect(find.text('Table plan'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    Get.reset();
    await tester.runAsync(register.database.close);
  });

  testWidgets('business type sets plan, picker, and booking labels', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 900);
    addTearDown(tester.view.reset);

    final register = (await tester.runAsync(
      () => ReceiptTestRegister.create((_, _, _) async {}),
    ))!;
    final snapshot = register.snapshot.value!;
    final contextData = jsonObject(snapshot['context']);
    void classify(String business, String branch) {
      register.snapshot.value = {
        ...snapshot,
        'context': {
          ...contextData,
          'business': {
            ...jsonObject(contextData['business']),
            'business_type': business,
          },
          'branch': {'id': 'main', 'business_type': branch},
        },
      };
    }

    classify('Restaurant', 'Spa & Massage');
    register.stage.value = RegisterStage.ready;
    register.selectTab(RegisterController.tablesTab);
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('en'),
        supportedLocales: const [Locale('en'), Locale('km')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        translations: PosTranslations(),
        builder: (_, child) =>
            RegisterFeedbackLayer(controller: register, child: child!),
        home: RegisterShell(register),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Table plan'), findsWidgets);
    expect(find.text('Room Plan'), findsNothing);
    expect(find.text('Patio A12'), findsOneWidget);

    classify('Coffee Shop', 'Restaurant');
    await tester.pumpAndSettle();
    expect(find.text('Table plan'), findsWidgets);

    classify('Spa & Massage', 'Restaurant');
    await tester.pumpAndSettle();
    expect(find.text('Room Plan'), findsWidgets);
    expect(find.text('Table plan'), findsNothing);
    expect(find.text('Patio A12'), findsOneWidget);

    final screen = tester.element(find.byType(RegisterShell));
    final picker = SelectTableNumberWidget.open(
      screen,
      mode: TablePickerMode.assign,
    );
    await tester.pumpAndSettle();
    expect(find.text('Select a room'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await picker;

    final booking = showDialog<void>(
      context: screen,
      builder: (_) => Dialog(
        child: SizedBox(
          width: 480,
          child: BookingSeatingSection(
            controller: Get.find<BookingController>(),
            booking: const Booking({
              'tableId': 'table',
              'tableLabels': ['Patio A12'],
            }),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Room assignment'), findsOneWidget);
    expect(find.text('Primary room'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BookingSeatingSection),
        matching: find.text('Patio A12'),
      ),
      findsOneWidget,
    );

    final localeChange = Get.updateLocale(const Locale('km'));
    await tester.pumpAndSettle();
    await localeChange;
    expect(find.text('បន្ទប់ចម្បង'), findsOneWidget);
    Navigator.of(screen).pop();
    await tester.pumpAndSettle();
    await booking;
    expect(find.text('ប្លង់បន្ទប់'), findsWidgets);
    expect(find.text('Patio A12'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    Get.reset();
    await tester.runAsync(register.database.close);
  });
}
