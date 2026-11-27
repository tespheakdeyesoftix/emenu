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
  test('bill discounts use only permitted lines without an item discount', () {
    const allowed = {'price_minor': 10000, 'allow_discount': true};
    const restricted = {'price_minor': 10000, 'allow_discount': false};
    const lines = [
      CartLine(restricted),
      CartLine(allowed, discountBps: 5000),
      CartLine(allowed),
      CartLine(allowed, discount: 500),
      CartLine({'price_minor': 1}, discountBps: 1),
    ];
    const half = (amount: null, bps: 5000, note: 'VIP');
    final priced = CartLine.billTotals(lines, config, half);
    expect(priced.billDiscount, 5000);
    expect(priced.totals.discount, 10500);
    final expected = [
      for (final line in lines)
        line.totals(config, effectiveDiscount: line.eligibleForBillDiscount ? 5000 : null),
    ];
    expect(priced.totals.tax, expected.fold<int>(0, (sum, row) => sum + row.tax));
    expect(priced.totals.total, expected.fold<int>(0, (sum, row) => sum + row.total));
    const fixed = (amount: 20000, bps: null, note: 'Voucher');
    expect(CartLine.billTotals(lines, config, fixed).billDiscount, 10000);
    expect(CartLine.billTotals([lines[0], lines[1], lines[3], lines[4]], config, half).billDiscount, 0);
  });

  testWidgets('save and request bill validates the original and returns the split', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1300, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var requestBill = false;
    List<List<int>>? saved;
    await _openDialog(tester, (context) async {
      saved = await showDialog<List<List<int>>>(
        context: context,
        builder: (_) => _splitter(
          const [CartLine(product, quantity: 2)],
          onRequestBill: () => requestBill = true,
        ),
      );
    });
    final request = find.widgetWithText(OutlinedButton, 'Save & Request Bill');
    await tester.tap(find.text('Coffee'));
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(request).onPressed, isNull);
    await tester.tap(find.text('Coffee'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Receive selected items').last);
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(request).onPressed, isNull);
    expect(requestBill, isFalse);
    await tester.tap(find.text('Coffee'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Receive selected items').first);
    await tester.pumpAndSettle();
    await tester.tap(request);
    await tester.pumpAndSettle();
    expect(requestBill, isTrue);
    expect(saved, [[1000], [1000]]);
  });

  testWidgets('can request already saved table bills without moving items', (tester) async {
    var requestBill = false;
    List<List<int>>? saved;
    await _openDialog(tester, (context) async {
      saved = await showDialog<List<List<int>>>(
        context: context,
        builder: (_) => SplitBillDialogWidget(
          lines: const [CartLine(product, quantity: 2)],
          config: config, discount: null, currency: 'USD', originalTotal: 537,
          tableBills: [
            _heldBill(0, const CartLine(product, quantity: 2)),
            _heldBill(1, const CartLine(tea)),
          ],
          onRequestBill: () => requestBill = true,
        ),
      );
    });
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save changes')).onPressed, isNull);
    await tester.tap(find.text('Save & Request Bill'));
    await tester.pumpAndSettle();
    expect(requestBill, isTrue);
    expect(saved, [[2000, 0], [0, 1000]]);
  });

  for (final tableSplit in [false, true]) {
    testWidgets('confirms deleting an unsaved bill and returns its items (table: $tableSplit)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1300, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      List<List<int>>? saved;
      await _openDialog(tester, (context) async {
        saved = await showDialog<List<List<int>>>(
          context: context,
          builder: (_) => tableSplit
              ? SplitBillDialogWidget(
                  lines: const [CartLine(product, quantity: 2.375)],
                  config: config,
                  discount: null,
                  originalTotal: 638,
                  currency: 'USD',
                  tableBills: [
                    _heldBill(0, const CartLine(product, quantity: 2.375)),
                    _heldBill(1, const CartLine(tea)),
                  ],
                )
              : _splitter(const [CartLine(product, quantity: 2.375)]),
        );
      });
      expect(find.byTooltip('Delete bill'), tableSplit ? findsNothing : findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Coffee'));
        await tester.pumpAndSettle();
      }
      if (tableSplit) {
        await tester.tap(find.text('Add bill'));
      } else {
        await tester.tap(find.byTooltip('Receive selected items').last);
      }
      await tester.pumpAndSettle();
      final billName = tableSplit ? 'Bill 3' : 'Bill 2';
      final confirmation = 'Delete $billName? All items will return to the original bill.';
      await tester.tap(find.byTooltip('Delete bill'));
      await tester.pumpAndSettle();
      expect(find.text(confirmation), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text(billName), findsOneWidget);
      expect(find.text('Keep an item on the original bill'), findsNWidgets(2));

      // Selecting items before deletion must not leave a pending selection.
      await tester.tap(find.text('Coffee'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Delete bill'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(find.text(billName), findsNothing);
      expect(find.byTooltip('Delete bill'), findsNothing);
      expect(find.text('Keep an item on the original bill'), findsNothing);
      expect(find.text('1 selected'), findsNothing);
      expect(find.text('Coffee'), findsOneWidget);
      if (tableSplit) expect(find.text('Tea'), findsOneWidget);

      // The full fractional quantity is available to split again.
      if (!tableSplit) {
        await tester.tap(find.text('Add bill'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Coffee'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Receive selected items').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(
        FilledButton, tableSplit ? 'Save changes' : 'Save 2 bills',
      ));
      await tester.pumpAndSettle();
      expect(saved, tableSplit ? [[1375, 0], [1000, 1000]] : [[1375], [1000]]);
    });
  }

  testWidgets('shows the bill total on the summary row before the expand icon', (tester) async {
    await _openDialog(tester, (context) => showDialog<void>(
      context: context,
      builder: (_) => _splitter(const [CartLine(product, quantity: 2)]),
    ));
    final total = find.text(r'$5.37');
    expect(total, findsOneWidget);
    expect(tester.getTopLeft(total).dy, greaterThan(tester.getBottomLeft(find.text('Coffee')).dy));
    expect(tester.getCenter(total).dy, closeTo(tester.getCenter(find.text('Summary')).dy, 1));
    expect(tester.getTopRight(total).dx, lessThan(tester.getTopLeft(find.byIcon(Icons.expand_more)).dx));
    await tester.tap(find.text('Summary'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(total).dy, closeTo(tester.getCenter(find.text('Summary')).dy, 1));
    expect(tester.getBottomLeft(total).dy, lessThan(tester.getTopLeft(find.text('Subtotal')).dy));
    expect(tester.takeException(), isNull);
  });

  for (final tableSplit in [false, true]) {
    testWidgets('requires items on the original bill (table split: $tableSplit)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1300, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      List<List<int>>? saved;
      await _openDialog(tester, (context) async {
        saved = await showDialog<List<List<int>>>(
          context: context,
          builder: (_) => tableSplit
              ? SplitBillDialogWidget(
                  lines: const [CartLine(product, quantity: 2)],
                  config: config,
                  discount: null,
                  originalTotal: 502,
                  currency: 'USD',
                  tableBills: [
                    _heldBill(0, const CartLine(product, quantity: 2)),
                    _heldBill(1, const CartLine(tea)),
                  ],
                )
              : _splitter(const [CartLine(product, quantity: 2)]),
        );
      });
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Coffee'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip('Receive selected items').last);
      await tester.pumpAndSettle();
      final save = find.widgetWithText(
        FilledButton, tableSplit ? 'Save changes' : 'Split bill',
      );
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      expect(find.text('Keep an item on the original bill'), findsNWidgets(2));
      expect(saved, isNull);

      await tester.tap(find.text('Coffee'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Receive selected items').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(
        FilledButton, tableSplit ? 'Save changes' : 'Save 2 bills',
      ));
      await tester.pumpAndSettle();
      expect(saved, tableSplit ? [[1000, 0], [1000, 1000]] : [[1000], [1000]]);
    });
  }

  test(
    'conserves milli-quantities, allocated discounts, guests and payable total',
    () {
      const items = [
        CartLine(product, quantity: 2.375, discount: 9, note: 'No ice'),
        CartLine(product, quantity: 1, discountBps: 1250),
        CartLine(product),
      ];
      const discount = (amount: 45, bps: null, note: 'Guest discount');
      final original = CartLine.billTotals(items, config, discount);
      final parts = priceSplitBill(
        items,
        [
          [1000, 0, 0],
          [375, 1000, 0],
          [1000, 0, 1000],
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
      expect(parts.map((part) => part.billDiscount), [0, 0, 45]);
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

SplitBillDialogWidget _splitter(List<CartLine> lines, {VoidCallback? onRequestBill}) => SplitBillDialogWidget(
  lines: lines,
  config: config,
  discount: null,
  originalTotal: CartLine.billTotals(lines, config, null).totals.total,
  currency: 'USD',
  onRequestBill: onRequestBill,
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
