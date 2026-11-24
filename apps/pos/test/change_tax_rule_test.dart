import 'dart:convert';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/pricing.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale/widgets/change_tax_rule_dialog_widget.dart';
import 'package:emenu_pos/features/sales/sale/widgets/desktop_sale_action_widget.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'register_authority_test.dart' as fixture;

const standard = <String, dynamic>{
  'id': 'standard',
  'tax_name': 'Standard taxes',
  'tax_mode': 'exclusive',
  'tax_1_name': 'VAT',
  'tax_1_rate': 10,
  'tax_2_name': 'Service tax',
  'tax_2_rate': 2.5,
  'tax_3_name': 'Hidden zero tax',
  'tax_3_rate': 0,
};
const exempt = <String, dynamic>{
  'id': 'exempt',
  'tax_name': 'Zero rule name',
  'tax_mode': 'exclusive',
  'tax_1_name': 'Zero VAT',
  'tax_1_rate': 0,
  'tax_2_rate': 0,
  'tax_3_rate': 0,
};
const taxConfig = <String, dynamic>{
  ...fixture.config,
  'tax_rules': [standard, exempt],
  'default_tax_rule_id': 'standard',
};

Json snapshot() {
  final data = fixture.snapshot('morning');
  data['context']['profile']['config'] = taxConfig;
  return data;
}

void main() {
  tearDown(Get.reset);

  test(
    'refreshes the selected rule without switching to the profile default',
    () {
      final saved = {...taxConfig, 'sale_tax_rule': exempt};
      final updated = {...exempt, 'tax_1_rate': 3};
      final refreshed = withCurrentTaxSettings(saved, {
        ...taxConfig,
        'tax_rules': [standard, updated],
      });
      expect(defaultTaxRule(refreshed), updated);
      expect(defaultTaxRule(taxConfig), standard);
    },
  );

  test('rejects a tax change from an operator without permission', () async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await fixture.prepare(database);
    await database.saveSnapshot(fixture.profileId, snapshot());
    final authority = RegisterAuthority(database, now: () => fixture.overnight);
    await expectLater(
      authority.execute(
        commandId: 'denied_tax',
        operatorId: 'cashier',
        action: RegisterAction.hold,
        body: {...fixture.order(), 'tax_rule_id': 'exempt'},
      ),
      throwsA(fixture.errorCode('PERMISSION_DENIED')),
    );
    expect(await database.watchHeldBills().first, isEmpty);
  });

  testWidgets('tax menu follows the operator permission and rechecks changes', (
    tester,
  ) async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await fixture.prepare(database);
    final register = RegisterController(database)
      ..snapshot.value = snapshot()
      ..installation.value = await database.installation()
      ..operator.value = await database.operatorById('cashier');
    final service = register.sales;
    Get.put(SaleController(service));
    await tester.pumpWidget(
      GetMaterialApp(
        translations: PosTranslations(),
        locale: const Locale('en'),
        home: const Scaffold(body: DesktopSaleActionWidget()),
      ),
    );
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    final option = find.widgetWithText(MenuItemButton, 'Change Tax Rule');
    expect(tester.widget<MenuItemButton>(option).onPressed, isNull);
    service.selectTaxRule('exempt');
    expect(service.selectedTaxRuleId, 'standard');

    void setPermission(bool allowed) {
      final data = snapshot();
      data['context']['operator'] = {
        'id': 'cashier',
        'permissions': {'allow_change_tax_rule': allowed},
      };
      register.snapshot.value = data;
    }

    setPermission(true);
    await tester.pumpAndSettle();
    expect(tester.widget<MenuItemButton>(option).onPressed, isNotNull);
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect(find.byType(ChangeTaxRuleDialogWidget), findsOneWidget);

    // A permission revoked while the dialog is open must block its result.
    setPermission(false);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove Tax'));
    await tester.pumpAndSettle();
    expect(service.selectedTaxRuleId, 'standard');
    expect(service.canChangeTaxRule, isFalse);

    setPermission(true);
    service.selectTaxRule('exempt');
    expect(service.selectedTaxRuleId, 'exempt');
    await service.flushCart();
  });

  testWidgets('shows positive taxes and only Remove Tax for a zero rule', (
    tester,
  ) async {
    String? selected;
    await tester.pumpWidget(
      GetMaterialApp(
        translations: PosTranslations(),
        locale: const Locale('en'),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              selected = await showDialog<String>(
                context: context,
                builder: (_) => const ChangeTaxRuleDialogWidget(
                  rules: [standard, exempt],
                  selectedId: 'standard',
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Standard taxes'), findsOneWidget);
    expect(find.text('VAT: 10%\nService tax: 2.5%'), findsOneWidget);
    expect(find.textContaining('Hidden zero tax'), findsNothing);
    expect(find.text('Zero rule name'), findsNothing);
    expect(find.text('Remove Tax'), findsOneWidget);
    await tester.tap(find.text('Remove Tax'));
    await tester.pumpAndSettle();
    expect(selected, 'exempt');
  });

  test(
    'recalculates, restores drafts, and resets tax for a new sale',
    () async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      await fixture.prepare(database);
      final register = RegisterController(database)
        ..snapshot.value = snapshot()
        ..installation.value = await database.installation()
        ..operator.value = await database.operatorById('owner');
      final service = register.sales;
      service.selectTaxRule('exempt');
      await service.flushCart();
      service.clearCart();
      await service.loadCart(register.operator.value!);
      expect(service.selectedTaxRuleId, 'exempt');
      service.add(const CartLine(fixture.coffee, quantity: 10));
      expect(service.cartPreview.totals.tax, 0);
      expect(service.cartTotal, 1000);
      service.selectTaxRule('standard');
      expect(service.cartPreview.totals.tax, 125);
      expect(service.cartTotal, 1125);
      await service.flushCart();
      service.clearCart();
      await service.loadCart(register.operator.value!);
      expect(service.cartTotal, 1125);
      service.selectTaxRule('exempt');
      service.busy.value = true;
      service.selectTaxRule('standard');
      expect(service.selectedTaxRuleId, 'exempt');
      service.busy.value = false;
      service.clearCart();
      expect(service.selectedTaxRuleId, 'standard');
      await service.flushCart();
    },
  );

  test(
    'authority saves selected tax and uses it on resume and checkout',
    () async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      await fixture.prepare(database);
      await database.saveSnapshot(fixture.profileId, snapshot());
      final authority = RegisterAuthority(
        database,
        now: () => fixture.overnight,
      );
      const line = CartLine(fixture.coffee, quantity: 10);
      final selectedConfig = {...taxConfig, 'sale_tax_rule': exempt};
      final input = {
        ...fixture.order(quantity: 10),
        'tax_rule_id': 'exempt',
        'total_minor': 1000,
        'quote': [line.quote(selectedConfig)],
      };
      await authority.execute(
        commandId: 'tax_bill',
        operatorId: 'owner',
        action: RegisterAction.hold,
        body: input,
      );
      final bill = (await database.watchHeldBills().first).single;
      final saved = jsonObject(jsonDecode(bill.payload));
      final savedConfig = jsonObject(
        jsonObject(jsonObject(saved['quote_context'])['profile'])['config'],
      );
      expect(defaultTaxRule(savedConfig)?['id'], 'exempt');
      expect(saved['total_minor'], 1000);
      final register = RegisterController(database)
        ..snapshot.value = snapshot()
        ..installation.value = await database.installation()
        ..operator.value = await database.operatorById('owner');
      register.heldBills.assignAll([bill]);
      register.sales.resumeBill(bill);
      expect(register.sales.selectedTaxRuleId, 'exempt');
      expect(register.sales.cartTotal, 1000);
      expect(register.sales.hasUnsavedBillChanges, isFalse);
      register.sales.selectTaxRule('standard');
      expect(register.sales.hasUnsavedBillChanges, isTrue);
      await register.sales.flushCart();
      await authority.execute(
        commandId: 'tax_checkout',
        operatorId: 'owner',
        action: RegisterAction.checkout,
        body: {
          ...input,
          'bill_id': bill.id,
          'bill_revision': bill.revision,
          'payments': [
            {
              'payment_type_id': 'cash',
              'currency': 'USD',
              'amount_minor': 1000,
            },
          ],
        },
      );
      final (sale, _) = (await database.watchSales().first).single;
      expect(sale.total, 1000);
      final request = jsonObject(jsonDecode(sale.request));
      expect(request['draft']['tax_rule_id'], 'exempt');
      expect(request['quote'][0]['tax_minor'], 0);
    },
  );
}
