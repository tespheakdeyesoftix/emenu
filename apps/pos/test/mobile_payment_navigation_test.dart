import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/cart_line.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale/sell_view.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_footer.dart';
import 'package:emenu_pos/features/sales/sale/widgets/payment_dialog.dart';
import 'package:emenu_pos/features/sales/sale_binding.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/shared/app_theme.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as timezones;

import 'payment_profile_test.dart' as payments;
import 'register_authority_test.dart' as fixture;

void main() {
  timezones.initializeTimeZones();

  testWidgets('Pay opens the payment screen above the mobile cart sheet', (
    tester,
  ) async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    addTearDown(Get.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(358, 960);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await fixture.prepare(database);
    final snapshot = payments.snapshot(payments.methods);
    snapshot['context']['profile']['config']['table_mode'] = 'optional';
    final register = RegisterController(database)
      ..snapshot.value = snapshot
      ..installation.value = await database.installation()
      ..operator.value = await database.operatorById('owner');
    SaleBinding(register).dependencies();
    register.sales.selectTable('table');
    final line = register.sales.add(const CartLine(fixture.coffee));
    Get.find<SaleController>().selectedLine.value = line;
    await tester.pumpWidget(GetMaterialApp(
      theme: AppTheme.light,
      locale: const Locale('en'),
      translations: PosTranslations(),
      home: const Scaffold(body: SellView()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CartFooter));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(register.sales.paymentBlocker, isNull);
    await tester.tap(find.widgetWithText(FilledButton, 'Pay'));
    await tester.pumpAndSettle();
    expect(find.byType(PaymentDialog), findsOneWidget);
    expect(tester.widget<PaymentDialog>(find.byType(PaymentDialog)).fullScreen, isTrue);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(register.sales.cart, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    await register.sales.flushCart();
  });
}
