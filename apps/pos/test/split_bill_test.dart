import 'dart:convert';

import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/sales/sale/cart_line.dart';
import 'package:emenu_pos/features/sales/sale/split_bill.dart';
import 'package:emenu_pos/features/sales/sale/widgets/split_bill_dialog_widget.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

const product = {'id': 'coffee', 'name': 'Coffee', 'price_minor': 251};
const config = {'tax_mode': 'exclusive', 'tax_rate_bps': 700};

void main() {
  test(
    'conserves milli-quantities, allocated discounts, guests and payable total',
    () {
      const items = [
        CartLine(product, quantity: 2.375, discount: 9, note: 'No ice'),
        CartLine(product, quantity: 1, discountBps: 1250),
      ];
      const discount = (amount: 45, bps: null, note: 'Guest discount');
      final original = CartLine.billTotals(items, config, discount);
      final parts = priceSplitBill(
        items,
        [
          [1000, 0],
          [375, 1000],
          [1000, 0],
        ],
        config,
        discount,
        original.totals.total,
        2,
      );
      expect(parts.map((part) => part.guests ?? 0), [1, 1, 0]);
      expect(parts.map((part) => part.lines.first.quantity), [1, .375, 1]);
      expect(parts[1].lines.last.discountBps, 1250);
      expect(parts.every((part) => part.lines.first.note == 'No ice'), isTrue);
      expect(parts.fold<int>(0, (sum, part) => sum + part.billDiscount), 45);
      expect(
        parts.fold<int>(0, (sum, part) => sum + part.lines.first.discount),
        9,
      );
      expect(
        parts.fold<int>(0, (sum, part) => sum + part.totals.total),
        original.totals.total,
      );
    },
  );

  testWidgets(
    'cycles item quantities and adds a bill with selections from several bills',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1300, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      List<List<int>>? saved;
      await _openDialog(tester, (context) async {
        saved = await showDialog<List<List<int>>>(
          context: context,
          builder: (_) => _splitter(const [
            CartLine(product, quantity: 4),
            CartLine(tea, note: 'No sugar'),
          ]),
        );
      });

      final coffees = find.text('Coffee');
      final receive = find.byTooltip('Receive selected items');
      for (var selected = 1; selected <= 4; selected++) {
        await tester.tap(coffees);
        await tester.pumpAndSettle();
        expect(find.text('$selected / 4'), findsOneWidget);
        expect(coffees, findsOneWidget);
      }
      await tester.tap(coffees);
      await tester.pumpAndSettle();
      expect(find.text('×4'), findsOneWidget);
      final receiveButtons = find.byWidgetPredicate(
        (widget) =>
            widget is IconButton && widget.tooltip == 'Receive selected items',
      );
      expect(tester.widget<IconButton>(receiveButtons.at(1)).onPressed, isNull);

      for (var tap = 0; tap < 2; tap++) {
        await tester.tap(coffees);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Tea'));
      await tester.pumpAndSettle();
      await tester.tap(receive.at(1));
      await tester.pumpAndSettle();
      expect(coffees.hitTestable(), findsNWidgets(2));

      await tester.tap(coffees.first);
      await tester.pumpAndSettle();
      await tester.tap(coffees.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tea'));
      await tester.pumpAndSettle();
      expect(find.text('3 selected'), findsOneWidget);
      final save = find.widgetWithText(FilledButton, 'Save 2 bills');
      expect(tester.widget<FilledButton>(save).onPressed, isNull);

      await tester.tap(find.text('Add bill'));
      await tester.pumpAndSettle();
      expect(coffees.hitTestable(), findsNWidgets(3));
      final positions = List.generate(
        3,
        (index) => tester.getCenter(coffees.at(index)),
      );
      expect(positions[0].dx, lessThan(positions[1].dx));
      expect(positions[1].dx, lessThan(positions[2].dx));
      expect(find.text('×2'), findsOneWidget);
      expect(find.textContaining('No sugar'), findsOneWidget);
      expect(find.text('3 selected'), findsNothing);

      await tester.tap(coffees.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tea'));
      await tester.pumpAndSettle();
      await tester.tap(receive.first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save 3 bills'));
      await tester.pumpAndSettle();
      expect(saved, [
        [1000, 1000],
        [1000, 0],
        [2000, 0],
      ]);
    },
  );

  testWidgets(
    'cycles through a fractional maximum and moves an exact quantity',
    (tester) async {
      List<List<int>>? saved;
      await _openDialog(tester, (context) async {
        saved = await showDialog<List<List<int>>>(
          context: context,
          builder: (_) => _splitter(const [CartLine(product, quantity: 2.375)]),
        );
      });
      final coffee = find.text('Coffee');
      for (final quantity in ['1', '2', '2.375']) {
        await tester.tap(coffee);
        await tester.pumpAndSettle();
        expect(find.text('$quantity / 2.375'), findsOneWidget);
      }
      await tester.tap(coffee);
      await tester.pumpAndSettle();
      expect(find.text('×2.375'), findsOneWidget);

      await tester.tap(find.byTooltip('Item options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose quantity'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), '0.375');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('0.375 / 2.375'), findsOneWidget);

      await tester.tap(find.byTooltip('Receive selected items').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save 2 bills'));
      await tester.pumpAndSettle();
      expect(saved, [
        [2000],
        [375],
      ]);
    },
  );

  testWidgets(
    'navigates to bill 45 and saves all 45 bills on a narrow display',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      List<List<int>>? saved;
      await _openDialog(tester, (context) async {
        saved = await showDialog<List<List<int>>>(
          context: context,
          builder: (_) => _splitter(const [CartLine(product, quantity: 45)]),
        );
      });
      await tester.tap(find.byTooltip('Add multiple bills'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), '43');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Item options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Divide this item evenly'));
      await tester.pumpAndSettle();
      expect(find.text('Coffee'), findsNWidgets(45));

      await tester.tap(
        find.byWidgetPredicate((widget) => widget is DropdownButton),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -2600));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bill 45').last);
      await tester.pumpAndSettle();

      expect(find.text('Bill 45').hitTestable(), findsOneWidget);
      expect(find.text('Coffee').hitTestable(), findsWidgets);
      await tester.tap(find.text('Save 45 bills'));
      await tester.pumpAndSettle();
      expect(saved, List.generate(45, (_) => [1000]));
    },
  );

  testWidgets('shows saved bill contents and offers merge back', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1050, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SplitGroupChoice? choice;
    final bills = [
      _heldBill(0, const CartLine(product, quantity: 2)),
      _heldBill(1, const CartLine(tea, quantity: .5)),
    ];
    await _openDialog(tester, (context) async {
      choice = await showDialog<SplitGroupChoice>(
        context: context,
        builder: (_) => SplitBillGroupDialogWidget(
          bills: bills,
          activeBillId: bills.first.id,
          canRestore: true,
            canSplitAgain: true,
          currency: 'USD',
        ),
      );
    });
    expect(find.text('Coffee').hitTestable(), findsOneWidget);
    expect(find.text('Tea').hitTestable(), findsOneWidget);
    expect(find.text('×2'), findsOneWidget);
    expect(find.text('×0.5'), findsOneWidget);
    await tester.tap(find.text('Summary').first);
    await tester.pumpAndSettle();
    expect(find.text('Subtotal').hitTestable(), findsOneWidget);

    await tester.tap(find.text('Merge back into one bill'));
    await tester.pumpAndSettle();
    expect(choice, (billId: null, action: SplitGroupAction.restore));

    await tester.tap(find.text('Open dialog'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Split again').last);
    await tester.pumpAndSettle();
    expect(choice, (billId: bills.last.id, action: SplitGroupAction.split));
  });

  testWidgets('edits already submitted bills in the split editor', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final current = _heldBill(0, const CartLine(product, quantity: 4));
    final other = _heldBill(1, const CartLine(tea, quantity: 2));
    List<List<int>>? saved;
    await _openDialog(tester, (context) async {
      saved = await showDialog<List<List<int>>>(
        context: context,
        builder: (_) => SplitBillDialogWidget(
          lines: const [CartLine(product, quantity: 4)],
          config: config,
          discount: null,
          originalTotal: 1004,
          currency: 'USD',
          tableBills: [current, other],
        ),
      );
    });
    expect(find.text('Current bill'), findsOneWidget);
    expect(find.text('Tea').hitTestable(), findsOneWidget);
    final receive = find.byTooltip('Receive selected items');
    await tester.tap(find.text('Tea'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tea'));
    await tester.pumpAndSettle();
    await tester.tap(receive.first);
    await tester.pumpAndSettle();
    expect(find.text('This bill closes when you save'), findsOneWidget);
    await tester.tap(find.text('Coffee'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add bill'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('Save these item moves and close the empty bills?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(find.text('This bill closes when you save'), findsOneWidget);
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(saved, [[3000, 2000], [0, 0], [1000, 0]]);
  });
}

const tea = {'id': 'tea', 'name': 'Tea', 'price_minor': 175};

SplitBillDialogWidget _splitter(List<CartLine> lines) => SplitBillDialogWidget(
  lines: lines,
  config: config,
  discount: null,
  originalTotal: CartLine.billTotals(lines, config, null).totals.total,
  currency: 'USD',
);

HeldBill _heldBill(int index, CartLine line) => HeldBill(
  id: 'bill-$index',
  profileId: 'profile',
  payload: jsonEncode({
    'split_index': index,
    'status': 'submitted',
    'lines': [
      {...line.heldSnapshot, 'status': 'submitted'},
    ],
    'total_minor': line.totals(config).total,
    'quote_context': {
      'profile': {'config': config},
    },
  }),
  revision: 1,
  updatedAt: DateTime.utc(2026),
);

Future<void> _openDialog(
  WidgetTester tester,
  Future<void> Function(BuildContext context) onOpen,
) async {
  await tester.pumpWidget(
    GetMaterialApp(
      locale: const Locale('en'),
      translations: PosTranslations(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => onOpen(context),
            child: const Text('Open dialog'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open dialog'));
  await tester.pumpAndSettle();
}
