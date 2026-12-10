import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale_binding.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/shared/forms/number_pad.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'register_authority_test.dart' as authority_fixture;
import 'sales_feature_test.dart' as sales_fixture;

const product = <String, dynamic>{
  'id': 'coffee',
  'name': 'Open item',
  'name_km': 'មុខម្ហូប',
  'price_minor': 0,
  'is_open_product': true,
};

void main() {
  setUpAll(tz.initializeTimeZones);

  test('custom name survives cart edits and snapshots; normal product ignores overrides', () {
    final line = const CartLine(product).withLineEdits({
      'product_name': 'Requested soup',
      'base_price_override_minor': 725,
    });
    final restored = CartLine.fromHeldSnapshot(
      line.withQuantity(2).withDiscount(amount: 50).heldSnapshot,
    );
    expect(restored.name('km'), 'Requested soup');
    expect(restored.name('en'), 'Requested soup');
    expect(restored.request['product_name'], 'Requested soup');
    expect(restored.basePrice, 725);
    expect(restored.canMerge, isFalse);
    final regular = CartLine({...product, 'is_open_product': false})
        .withLineEdits({'product_name': 'Spoofed'});
    expect(regular.name('en'), 'Open item');
    expect(regular.request.containsKey('product_name'), isFalse);
    expect(
      () => line.withLineEdits({'product_name': '  '}),
      throwsFormatException,
    );
  });

  test('line requests include a zero minor discount when there is no discount', () {
    const line = CartLine({'id': 'coffee', 'name': 'Coffee', 'price_minor': 700});

    expect(line.request['discount_minor'], 0);
    expect(
      line.withLineEdits({'discount_minor': 25}).request['discount_minor'],
      25,
    );
  });

  test('preset migration preserves existing data, deduplicates names, and survives restart', () async {
    final dir = await Directory.systemTemp.createTemp('open-product-test-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/register.sqlite');
    var db = RegisterDatabase(NativeDatabase(file));
    await db.rememberNote('existing', 'Keep this note');
    await db.customStatement('DROP TABLE open_product_presets');
    for (final column in ['product_name_size', 'product_price_size', 'product_price_color', 'show_submitted_deletions', 'pinned_dock_actions']) {
      await db.customStatement('ALTER TABLE register_ui_preferences DROP COLUMN $column');
    }
    await db.customStatement(
      'ALTER TABLE register_ui_preferences DROP COLUMN product_language',
    );
    await db.customStatement(
      'ALTER TABLE register_ui_preferences DROP COLUMN product_sort',
    );
    await db.customStatement(
      'ALTER TABLE register_ui_preferences DROP COLUMN catalog_sorting',
    );
    await db.customStatement(
      'ALTER TABLE register_ui_preferences DROP COLUMN show_product_images',
    );
    await db.customStatement(
      'ALTER TABLE register_ui_preferences DROP COLUMN cart_position',
    );
    await db.customStatement('PRAGMA user_version=25');
    await db.close();
    db = RegisterDatabase(NativeDatabase(file));
    expect(await db.savedNotes('existing'), ['Keep this note']);
    await db.saveOpenProductPreset(
      'business',
      'coffee',
      'USD',
      'Special  Soup',
      500,
    );
    await db.saveOpenProductPreset(
      'business',
      'coffee',
      'USD',
      ' special soup ',
      650,
    );
    expect(
      await db.openProductPresets('business', 'coffee', 'USD'),
      hasLength(1),
    );
    expect(await db.openProductPresets('other', 'coffee', 'USD'), isEmpty);
    expect(await db.openProductPresets('business', 'coffee', 'KHR'), isEmpty);
    await db.close();
    db = RegisterDatabase(NativeDatabase(file));
    final saved = await db.openProductPresets('business', 'coffee', 'USD');
    expect(saved.single['price_minor'], 650);
    await db.deleteOpenProductPreset(
      'business',
      'coffee',
      'USD',
      saved.single['name_key'] as String,
    );
    expect(await db.openProductPresets('business', 'coffee', 'USD'), isEmpty);
    await db.close();
  });

  test('opening a blank table preserves legacy open-product items in the previous draft', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await authority_fixture.prepare(db);
    final state = authority_fixture.snapshot('morning');
    state['context']['profile']['config'] = {
      ...authority_fixture.config,
      'working_day_enabled': false,
      'cashier_shift_enabled': false,
    };
    final firstProduct = {...product, 'price_minor': 650};
    final secondProduct = {
      ...product,
      'id': 'open-food',
      'name': 'Open Food',
      'price_minor': 1000,
    };
    state['catalog']['products'] = [firstProduct, secondProduct];
    state['tables'] = [
      ...jsonRows(state['tables']),
      {'id': 'blank-table', 'label': 'Blank', 'status': 'available'},
    ];
    await db.saveSnapshot(authority_fixture.profileId, state);
    final legacy = CartLine(
      firstProduct,
      order: {'status': 'new', 'line_key': 'existing-line'},
    );
    final beforeFlagChanged = CartLine({
      ...secondProduct,
      'is_open_product': false,
    });
    final entered = CartLine(secondProduct).withLineEdits({
      'product_name': 'Requested soup',
      'base_price_override_minor': 2300,
    });
    final saved = {
      'status': 'hold',
      'table_status': 'hold',
      'table_id': 'table',
      'guest_cover': 2,
      'quote_context': state['context'],
      'currency': 'USD',
      'total_minor': legacy.totals(authority_fixture.config).total,
      'lines': [legacy.heldSnapshot],
    };
    await db.holdBill(
      id: 'legacy-bill',
      profileId: authority_fixture.profileId,
      tableId: 'table',
      payload: saved,
    );
    await db.saveCartDraft(
      operatorId: 'owner',
      profileId: authority_fixture.profileId,
      billId: 'legacy-bill',
      payload: jsonEncode({
        ...saved,
        'bill_revision': 1,
        'lines': [
          legacy.heldSnapshot,
          beforeFlagChanged.heldSnapshot,
          entered.heldSnapshot,
        ],
      }),
    );
    final register = authority_fixture.LocalAuthorityRegister(db);
    register.installation.value = await db.installation();
    register.operator.value = await db.operatorById('owner');
    register.applyProfileSnapshot(state);
    register.heldBills.assignAll(await db.watchHeldBills().first);
    await register.sales.loadCart(register.operator.value!);
    expect(register.cart.map((line) => line.unit), [650, 1000, 2300]);
    expect(register.cart.map((line) => line.name('en')), [
      'Open item',
      'Open Food',
      'Requested soup',
    ]);
    final total = register.cartTotal;
    await register.openTable('blank-table', cover: 3);
    expect(register.message.value, isNull);
    expect(register.tableId.value, 'blank-table');
    expect(register.guestCover.value, 3);
    expect(register.cart, isEmpty);
    final bill = (await db.heldBill(
      authority_fixture.profileId,
      'legacy-bill',
    ))!;
    final payload = jsonObject(jsonDecode(bill.payload));
    expect(payload['total_minor'], total);
    final lines = CartLine.billLines(payload);
    expect(lines.map((line) => line.unit), [650, 1000, 2300]);
    expect(lines.map((line) => line.name('en')), [
      'Open item',
      'Open Food',
      'Requested soup',
    ]);
    await register.sales.flushCart();
  });

  test(
    'local authority preserves the custom name in held and paid sale data',
    () async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await authority_fixture.prepare(db);
      final snapshot = authority_fixture.snapshot('morning');
      snapshot['catalog']['products'] = [product];
      await db.saveSnapshot(authority_fixture.profileId, snapshot);
      final authority = RegisterAuthority(
        db,
        now: () => authority_fixture.overnight,
      );
      final line = const CartLine(product).withLineEdits({
        'product_name': 'Requested soup',
        'base_price_override_minor': 725,
      });
      final input = {
        ...authority_fixture.order(product: product),
        'total_minor': line.totals(authority_fixture.config).total,
        'quote': [line.quote(authority_fixture.config)],
        'cart_line_edits_version': 1,
      };
      await authority.execute(
        commandId: 'hold-open',
        operatorId: 'owner',
        action: RegisterAction.hold,
        body: input,
      );
      final held = (await db.heldBill(
        authority_fixture.profileId,
        'hold-open',
      ))!;
      final restored = CartLine.billLines(jsonObject(jsonDecode(held.payload)))
          .single;
      expect(restored.name('km'), 'Requested soup');
      await authority.execute(
        commandId: 'pay-open',
        operatorId: 'owner',
        action: RegisterAction.checkout,
        body: {
          ...input,
          'bill_id': held.id,
          'bill_revision': held.revision,
          'quote': [restored.quote(authority_fixture.config)],
          'payments': [
            {
              'payment_type_id': 'cash',
              'currency': 'USD',
              'amount_minor': input['total_minor'],
            },
          ],
        },
      );
      final paid = jsonObject(
        jsonDecode((await db.select(db.localSales).get()).single.request),
      );
      expect(jsonRows(paid['quote']).single['product_name'], 'Requested soup');
      expect(jsonRows(paid['quote']).single['unit_price_minor'], 725);
    },
  );

  for (final (platform, size) in [
    (TargetPlatform.windows, const Size(1100, 850)),
    (TargetPlatform.android, const Size(390, 844)),
    (TargetPlatform.iOS, const Size(1100, 850)),
  ]) {
    testWidgets(
      'product tap, preset matching, price edits and deletion on ${platform.name}',
      (tester) async {
        final db = RegisterDatabase(NativeDatabase.memory());
        final register = RegisterController(db);
        addTearDown(() async {
          Get.reset();
          await db.close();
        });
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        register.installation.value = const RegisterInstallation(
          id: 1,
          apiOrigin: 'https://pos.example.test',
          businessSlug: 'test',
          businessId: 'business',
          branchId: 'branch',
          profileId: 'profile',
        );
        register.operator.value = const RegisterOperator(
          id: 'owner',
          email: 'owner@example.test',
          displayName: 'Owner',
          role: 'owner',
          failedPins: 0,
          accessRevoked: false,
        );
        register.snapshot.value = sales_fixture.salesSnapshot();
        SaleBinding(register).dependencies();
        final controller = Get.find<SaleController>();
        await tester.pumpWidget(
          GetMaterialApp(
            theme: ThemeData(platform: platform),
            translations: PosTranslations(),
            locale: Locale(size.width < 600 ? 'km' : 'en'),
            supportedLocales: const [Locale('en'), Locale('km')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  onPressed: () => controller.addProduct(context, product),
                  child: const Text('Open item'),
                ),
              ),
            ),
          ),
        );
        Future<void> open() async {
          await tester.tap(find.text('Open item'));
          await tester.runAsync(() async {
            await db.openProductPresets('business', 'coffee', 'USD');
          });
          await tester.pumpAndSettle();
        }

        await open();
        await tester.enterText(
          find.byKey(const ValueKey('open-product-name')),
          'Special soup',
        );
        await tester.enterText(
          find.byKey(const ValueKey('open-product-price')),
          '12.50',
        );
        expect(find.byType(CheckboxListTile), findsNothing);
        await tester.tap(find.text('open_product_confirm_save_menu'.tr));
        await tester.runAsync(() async {
          await db.openProductPresets('business', 'coffee', 'USD');
        });
        await tester.pumpAndSettle();
        expect(register.sales.cart.single.name('km'), 'Special soup');
        expect(register.sales.cart.single.unit, 1250);
        await open();
        await tester.enterText(
          find.byKey(const ValueKey('open-product-name')),
          ' SPECIAL   soup ',
        );
        await tester.pumpAndSettle();
        expect(find.text('open_product_existing'.tr), findsNothing);
        expect(find.text('open_product_presets'.tr), findsNothing);
        expect(find.text('open_product_local_only'.tr), findsNothing);
        await tester.ensureVisible(
          find.widgetWithText(ListTile, 'Special soup'),
        );
        await tester.tap(find.widgetWithText(ListTile, 'Special soup'));
        await tester.pumpAndSettle();
        if (platform == TargetPlatform.windows) {
          await tester.ensureVisible(find.widgetWithText(OutlinedButton, '7'));
          await tester.tap(find.widgetWithText(OutlinedButton, '7'));
        } else {
          expect(find.byType(NumberPad), findsNothing);
          expect(find.widgetWithText(OutlinedButton, '.'), findsNothing);
          final field = find.byKey(const ValueKey('open-product-price'));
          expect(tester.widget<TextField>(field).keyboardType.decimal, isTrue);
          await tester.ensureVisible(field);
          await tester.enterText(field, '7');
        }
        await tester.tap(find.text('confirm'.tr));
        await tester.pumpAndSettle();
        expect(register.sales.cart.last.name('en'), 'Special soup');
        expect(register.sales.cart.last.unit, 700);
        expect(
          (await tester.runAsync(
            () => db.openProductPresets('business', 'coffee', 'USD'),
          ))!.single['price_minor'],
          1250,
        );
        await tester.runAsync(
          () => db.saveOpenProductPreset(
            'business',
            'coffee',
            'USD',
            'Another soup',
            500,
          ),
        );
        await open();
        final firstCard = find.widgetWithText(ListTile, 'Another soup');
        final secondCard = find.widgetWithText(ListTile, 'Special soup');
        final firstPosition = tester.getTopLeft(firstCard);
        final secondPosition = tester.getTopLeft(secondCard);
        if (size.width >= 1100) {
          expect(firstPosition.dy, secondPosition.dy);
          expect(secondPosition.dx, greaterThan(firstPosition.dx));
        } else {
          expect(secondPosition.dy, greaterThan(firstPosition.dy));
        }
        final presetPrice = find.descendant(
          of: secondCard,
          matching: find.text(r'$12.50'),
        );
        expect(
          tester.widget<Text>(presetPrice).style?.color,
          Theme.of(tester.element(secondCard)).colorScheme.error,
        );
        final removeButton = find.descendant(
          of: secondCard,
          matching: find.byTooltip('open_product_delete_preset'.tr),
        );
        expect(
          find.descendant(of: removeButton, matching: find.byIcon(Icons.close)),
          findsOneWidget,
        );
        expect(
          tester.getCenter(presetPrice).dx,
          lessThan(tester.getCenter(removeButton).dx),
        );
        await tester.ensureVisible(removeButton);
        await tester.tap(removeButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('delete'.tr));
        await tester.runAsync(() async {
          await db.openProductPresets('business', 'coffee', 'USD');
        });
        await tester.pumpAndSettle();
        expect(find.widgetWithText(ListTile, 'Special soup'), findsNothing);
        expect(find.widgetWithText(ListTile, 'Another soup'), findsOneWidget);
        await tester.tap(find.text('cancel'.tr));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      },
    );
  }
}
