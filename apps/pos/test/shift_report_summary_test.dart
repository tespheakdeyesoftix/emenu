import 'dart:convert';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/register_shift_reports.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/shifts/shift_report_language.dart';
import 'package:emenu_pos/features/shifts/thermal_report_paper.dart';
import 'package:emenu_pos/features/shifts/shift_report_printing.dart';
import 'package:emenu_pos/features/shifts/summary_report_settings.dart';
import 'package:emenu_pos/features/printing/receipt_printer.dart';
import 'package:emenu_pos/ui/shift_reports_view.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as timezones;

const _uuid = '12345678-1234-1234-1234-012389abcdef';

class _ReportRegister extends RegisterController {
  _ReportRegister(super.database, this.data) {
    operator.value = const RegisterOperator(
      id: 'manager',
      email: 'manager@example.test',
      role: 'manager',
      displayName: 'Manager',
      failedPins: 0,
      accessRevoked: false,
    );
    snapshot.value = {
      'context': {
        'business': {
          'name': 'Test Restaurant',
          'currency': 'USD',
          'timezone': 'Asia/Phnom_Penh',
        },
        'profile': {'name': 'Current register', 'branch_name': 'Riverside'},
      },
    };
  }

  final Json data;

  @override
  Future<Json> readShiftManagement(Json input) async => {
    ...data,
    if (input['include_products'] == true) 'product_rows': <Json>[],
  };
}

class _ReportPrinting extends ShiftReportPrinting {
  final jobs = <String>[];
  List<TicketLine> lines = [];
  List<ReceiptPrinterSettings> devices = const [
    ReceiptPrinterSettings(name: 'Cashier', alias: 'Front Thermal'),
  ];

  @override
  Future<List<ReceiptPrinterSettings>> thermalPrinters(
    RegisterInstallation? installation,
    List<Json> directory,
  ) async => devices;

  @override
  Future<bool> printSystem(List<ThermalReportPage> pages, String title) async {
    jobs.add('system:$title');
    lines = pages.expand((page) => page.lines).toList();
    return true;
  }

  @override
  Future<bool> printThermal(
    List<ThermalReportPage> pages,
    String title,
    ReceiptPrinterSettings device,
  ) async {
    jobs.add('thermal:${device.name}:$title');
    lines = pages.expand((page) => page.lines).toList();
    return true;
  }
}

List<ThermalReportPage> _previewPages(WidgetTester tester, String type) =>
    tester
        .widgetList<CustomPaint>(
          find.descendant(
            of: find.byKey(ValueKey('shift-report-preview-$type')),
            matching: find.byType(CustomPaint),
          ),
        )
        .map((widget) => widget.painter)
        .whereType<ThermalReportPage>()
        .toList();

Json _report(bool day) => {
  'id': day ? 'day' : 'shift',
  'document_number': day ? 'WD-001' : 'SH-001',
  'business_date': '2026-12-01',
  'profile_name': 'Front',
  'profile_names': ['Front', 'Patio'],
  'opened_by_name': 'Vanna',
  'opened_at': '2026-12-01T00:00:00Z',
  'closed_by_name': 'Dara',
  'closed_at': '2026-12-02T12:00:00Z',
  'sales': [
    {
      'currency': 'USD',
      'paid_bills': 2,
      'guests': 3,
      'billed_minor': 2000,
      'refunds_minor': 200,
      'refund_count': 1,
      'subtotal_minor': 2000,
      'discount_minor': 300,
      'tax_minor': 100,
      'amount_minor': 1800,
      'tip_minor': 150,
      'currency_rounding_minor': -1,
    },
  ],
  'tax_rows': [
    {
      'currency': 'USD',
      'tax_minor': 100,
      'tax_1_amount': 100,
      'tax_rule': {'tax_1_name': 'VAT', 'tax_1_rate': 5},
    },
  ],
  'revenue_rows': [
    {
      'currency': 'USD',
      'revenue_group': 'food',
      'name': 'Food',
      'amount_minor': 1300,
    },
    {
      'currency': 'USD',
      'revenue_group': 'drink',
      'name': 'Drink',
      'amount_minor': 400,
    },
  ],
  'payments': [
    {
      'currency': 'USD',
      'payment_type_id': 'cash',
      'payment_type_name': 'Cash',
      'payment_kind': 'cash',
      'amount_minor': 949,
    },
    {
      'currency': 'KHR',
      'payment_type_id': 'cash-riel',
      'payment_type_name': 'Cash Riel',
      'payment_kind': 'cash',
      'amount_minor': 0,
    },
    {
      'currency': 'USD',
      'payment_type_id': 'card',
      'payment_type_name': 'Card',
      'payment_kind': 'card',
      'amount_minor': 1000,
    },
  ],
  'cash': [
    {'currency': 'USD', 'kind': 'opening', 'amount_minor': 1000},
    {'currency': 'USD', 'kind': 'cash_in', 'amount_minor': 200},
    {'currency': 'USD', 'kind': 'cash_out', 'amount_minor': 100},
    {'currency': 'KHR', 'kind': 'opening', 'amount_minor': 4000},
    {'currency': 'KHR', 'kind': 'cash_in', 'amount_minor': 500},
    {'currency': 'KHR', 'kind': 'cash_out', 'amount_minor': 1000},
  ],
  'closing_counts': [
    {
      'currency': 'USD',
      'payment_type_id': 'cash',
      'payment_type_name': 'Cash',
      'payment_kind': 'cash',
      'expected_minor': 2049,
      'declared_minor': 2000,
      'variance_minor': -49,
    },
    {
      'currency': 'KHR',
      'payment_type_id': 'cash-riel',
      'payment_type_name': 'Cash Riel',
      'payment_kind': 'cash',
      'expected_minor': 3500,
      'declared_minor': 3500,
      'variance_minor': 0,
    },
  ],
  'bill_rows': [
    {
      'id': _uuid,
      'document_number': _uuid,
      'status': 'paid',
      'at': '2026-12-01T10:00:00Z',
      'currency': 'USD',
      'total_minor': 1400,
      'discount_minor': 250,
      'tip_minor': 100,
      'currency_rounding_minor': -1,
    },
    {
      'id': 'sale2',
      'document_number': 'INV-002',
      'status': 'paid',
      'at': '2026-12-02T10:05:00Z',
      'currency': 'USD',
      'total_minor': 600,
      'discount_minor': 50,
      'tip_minor': 50,
    },
    {
      'id': 'refund',
      'status': 'paid',
      'reverses_sale_id': _uuid,
      'at': '2026-12-01T11:00:00Z',
      'currency': 'USD',
      'total_minor': -200,
      'reason': 'Wrong order',
    },
    {
      'id': 'cancelled',
      'status': 'cancelled',
      'at': '2026-12-01T11:30:00Z',
      'currency': 'USD',
      'total_minor': 500,
      'reason': 'Customer left',
    },
    {
      'id': 'merged',
      'document_number': 'INV-003',
      'status': 'cancelled',
      'at': '2026-12-01T11:45:00Z',
      'currency': 'USD',
      'total_minor': 500,
      'reason': 'Merge bill into $_uuid',
      'merged_into_bill_id': _uuid,
      'merged_into_document_number': 'INV-004',
    },
  ],
};

void main() {
  setUpAll(timezones.initializeTimeZones);
  tearDown(Get.reset);

  testWidgets('preview and manual thermal print honor the saved summary and destination', (tester) async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final printing = _ReportPrinting();
    final register = _ReportRegister(db, _report(false));
    register.installation.value = const RegisterInstallation(id: 1, apiOrigin: 'https://example.test',
        businessSlug: 'shop', businessId: 'shop', branchId: 'branch', profileId: 'front');
    await db.saveReportSettings('front', SummaryReportSettings(hidden: SummaryReportSettings.sections.toSet(),
        printerId: printing.devices.single.identity), const SummaryReportSettings());
    await tester.binding.setSurfaceSize(const Size(900, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(GetMaterialApp(locale: const Locale('en'), translations: PosTranslations(),
      home: Scaffold(body: ShiftReportDialog(register, 'shift', printingService: printing))));
    await tester.pumpAndSettle();
    final lines = _previewPages(tester, 'sales').expand((p) => p.lines);
    expect(lines.map((line) => line.label), contains('SH-001'));
    expect(lines.where((line) => line.style == TicketStyle.section), isEmpty);
    await tester.tap(find.text('shift_print'.tr));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thermal Printer'));
    await tester.pumpAndSettle();
    expect(printing.jobs.single, startsWith('thermal:Cashier:'));
    expect(find.text('Front Thermal'), findsNothing);
  });

  for (final day in [false, true]) {
    testWidgets(
      '${day ? 'working day' : 'shift'} sale summary uses requested labels and totals',
      (tester) async {
        final db = RegisterDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await tester.binding.setSurfaceSize(const Size(900, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          GetMaterialApp(
            translations: PosTranslations(),
            locale: const Locale('en'),
            home: Scaffold(
              body: ShiftReportDialog(
                _ReportRegister(db, _report(day)),
                day ? 'day' : 'shift',
                day: day,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final pages = _previewPages(tester, 'sales');
        final lines = pages.expand((page) => page.lines).toList();
        TicketLine row(String label) =>
            lines.firstWhere((line) => line.label == label);
        final labels = lines.map((line) => line.label).toList();
        expect(labels, isNot(contains('Test Restaurant')));
        final ordered = [
          day ? 'Working Day Report' : 'Shift Report',
          'Sale Summary',
          day ? 'WD-001' : 'SH-001',
          'Date',
          'Branch',
          'POS Profile',
          'Open By',
          'Open At',
          'Closed By',
          'Closed At',
          'Sale Breakdown',
          'Total Transaction',
          'Total Guest',
          'Average Paid Bill',
          'Sub Total',
          'Total Discount',
          'VAT (5%)',
          'Total Tax',
          'Total Tip',
          'Currency Rounding',
          'Total Sale Revenue',
          'Revenue Group Breakdown',
          'Food',
          'Drink',
          'Payment Breakdown',
          'Cash Drawer Breakdown',
          'Sale Transaction (2)',
          'Void Bill (3)',
        ];
        var previous = -1;
        for (final label in ordered) {
          final index = labels.indexOf(label);
          expect(index, greaterThan(previous), reason: label);
          previous = index;
        }
        expect(row('POS Profile').amount, day ? 'Front, Patio' : 'Front');
        expect(row('Date').amount, '01/12/2026');
        expect(row('Open By').amount, 'Vanna');
        expect(row('Closed By').amount, 'Dara');
        expect(row('Closed At').amount, '02/12/2026 · 7:00 PM');
        expect(row('Total Transaction').amount, '2');
        expect(row('Total Guest').amount, '3');
        expect(row('Average Paid Bill').amount, contains('10.00'));
        expect(row('Sub Total').amount, contains('20.00'));
        expect(row('Total Tax').style, TicketStyle.total);
        expect(row('Total Sale Revenue').amount, contains('19.49'));
        expect(
          lines
              .where((line) => line.label == 'Total opening float')
              .map((line) => line.amount),
          [contains('4,000'), contains('10.00')],
        );
        expect(
          lines
              .where((line) => line.label == 'Net cash payments')
              .map((line) => line.amount),
          [contains('0'), contains('9.49')],
        );
        expect(
          lines
              .where((line) => line.label == 'Cash in')
              .map((line) => line.amount),
          [contains('500'), contains('2.00')],
        );
        expect(
          lines
              .where((line) => line.label == 'Cash out')
              .map((line) => line.amount),
          [contains('1,000'), contains('1.00')],
        );
        expect(labels, contains('shift_closing_counts'.tr));
        final tables = lines.whereType<TicketTableRow>().toList();
        expect(tables.where((row) => row.header).map((row) => row.cells), [
          ['Invoice Number', 'Close Time', 'Dis.', 'Amount'],
          ['Invoice Number', 'Close Time', 'Amount', 'Reason'],
        ]);
        final transactions = tables.skip(1).take(2).toList();
        expect(transactions.length, 2);
        expect(transactions.first.cells.first, '#89ABCDEF');
        expect(transactions.first.cells[1], isNotEmpty);
        expect(transactions.last.cells[1], '5:05 PM');
        expect(transactions.first.cells[2], contains('2.50'));
        expect(transactions.first.cells[3], contains('14.99'));
        expect(
          tables
              .skip(4)
              .map((row) => row.cells.last),
          ['Wrong order', 'Customer left', 'Merged into INV-004'],
        );
        expect(
          lines.any((line) => line.semanticsLabel.contains(_uuid)),
          isFalse,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final size in [
    const Size(900, 900),
    const Size(390, 844),
    const Size(320, 780),
  ]) {
    for (final day in [false, true]) {
      testWidgets(
        'report tabs swipe and remove business header day=$day at ${size.width}px',
        (tester) async {
          final db = RegisterDatabase(NativeDatabase.memory());
          addTearDown(db.close);
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          await tester.pumpWidget(
            GetMaterialApp(
              translations: PosTranslations(),
              locale: const Locale('en'),
              home: Scaffold(
                body: ShiftReportDialog(
                  _ReportRegister(db, _report(day)),
                  'period',
                  day: day,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(TabBar), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(ShiftReportDialog),
              matching: find.byType(AlertDialog),
            ),
            size.width < 600 ? findsNothing : findsOneWidget,
          );
          expect(find.byType(DropdownButtonFormField<Object>), findsNothing);
          for (final type in ['sales', 'transactions', 'products', 'drawer']) {
            final pages = _previewPages(tester, type);
            expect(pages, isNotEmpty);
            final preview = find.byKey(ValueKey('shift-report-preview-$type'));
            final page = find.descendant(
              of: preview,
              matching: find.byType(CustomPaint),
            ).first;
            expect(
              tester.getRect(page).width,
              closeTo(tester.getSize(find.byType(TabBarView)).width - 16, 1),
            );
            expect(
              pages.first.lines.first.label,
              day ? 'Working Day Report' : 'Shift Report',
            );
            expect(
              pages
                  .expand((page) => page.lines)
                  .any((line) => line.label == 'Test Restaurant'),
              isFalse,
            );
            if (type == 'transactions') {
              final lines = pages.expand((page) => page.lines);
              expect(lines.map((line) => line.label), containsAll([
                'Sale Transaction',
                'Sale Transaction (2)',
                'Void Bill (3)',
                day ? 'WD-001' : 'SH-001',
              ]));
              expect(lines.map((line) => line.label), isNot(contains('Sale Breakdown')));
            }
            if (type != 'drawer') {
              await tester.drag(
                find.byType(TabBarView),
                Offset(-tester.getSize(find.byType(TabBarView)).width * .8, 0),
              );
              await tester.pumpAndSettle();
            }
          }
          final summaryTab = find.widgetWithText(Tab, 'Sale Summary');
          await tester.ensureVisible(summaryTab);
          await tester.tap(summaryTab);
          await tester.pumpAndSettle();
          expect(_previewPages(tester, 'sales'), isNotEmpty);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final day in [false, true]) {
    testWidgets(
      '${day ? 'working day' : 'shift'} viewer changes language across report tabs',
      (tester) async {
        final db = RegisterDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await tester.binding.setSurfaceSize(
          day ? const Size(390, 844) : const Size(900, 900),
        );
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final pos = day ? ShiftReportLanguage.km : ShiftReportLanguage.en;
        final other = day ? ShiftReportLanguage.en : ShiftReportLanguage.km;
        await tester.pumpWidget(
          GetMaterialApp(
            locale: pos.locale,
            translations: PosTranslations(),
            home: Scaffold(
              body: ShiftReportDialog(
                _ReportRegister(db, _report(day)),
                day ? 'day' : 'shift',
                day: day,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        Future<void> chooseLanguage(ShiftReportLanguage language) async {
          await tester.tap(find.byType(PopupMenuButton<ShiftReportLanguage>));
          await tester.pumpAndSettle();
          await tester.tap(
            find.widgetWithText(
              CheckedPopupMenuItem<ShiftReportLanguage>,
              'report_language_${language.name}'.tr,
            ),
          );
          await tester.pumpAndSettle();
        }

        const summaryTitle = 'report_sales_summary';
        final periodTitle = day
            ? 'report_working_day_title'
            : 'report_shift_title';
        final dialogTitle = day ? 'report_day_end' : 'shift_report';
        expect(
          _previewPages(tester, 'sales').first.lines[1].label,
          pos.translate(summaryTitle),
        );
        await chooseLanguage(other);
        expect(find.text(other.translate(dialogTitle)), findsOneWidget);
        final lines = _previewPages(tester, 'sales').expand(
          (page) => page.lines,
        );
        expect(lines.first.label, other.translate(periodTitle));
        expect(lines.elementAt(1).label, other.translate(summaryTitle));
        expect(
          lines
              .firstWhere((line) => line.label == other.translate('report_date'))
              .amount,
          '01/12/2026',
        );
        final drawer = find.widgetWithText(
          Tab,
          other.translate('report_tab_drawer'),
        );
        await tester.ensureVisible(drawer);
        await tester.tap(drawer);
        await tester.pumpAndSettle();
        expect(
          _previewPages(tester, 'drawer').first.lines[1].label,
          other.translate('report_drawer_reconciliation'),
        );
        await chooseLanguage(ShiftReportLanguage.pos);
        expect(
          _previewPages(tester, 'drawer').first.lines[1].label,
          pos.translate('report_drawer_reconciliation'),
        );
        expect(Get.locale, pos.locale);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'report printing chooses system or thermal destination and can cancel',
    (tester) async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final printing = _ReportPrinting();
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: Scaffold(
            body: ShiftReportDialog(
              _ReportRegister(db, _report(false)),
              'shift',
              printingService: printing,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> choosePrint() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Print report'));
        await tester.pumpAndSettle();
      }

      await choosePrint();
      expect(find.text('Browser / System Printer'), findsOneWidget);
      expect(find.text('Thermal Printer'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(printing.jobs, isEmpty);
      await choosePrint();
      final language = find.byType(DropdownButtonFormField<ShiftReportLanguage>);
      await tester.tap(language);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Khmer').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Browser / System Printer'));
      await tester.pumpAndSettle();
      expect(printing.jobs, ['system:សង្ខេបការលក់ · shift']);
      expect(printing.lines.first.label, 'របាយការណ៍វេន');
      expect(
        printing.lines.firstWhere((line) => line.label == 'កាលបរិច្ឆេទ').amount,
        '01/12/2026',
      );
      expect(Get.locale, const Locale('en'));
      await tester.tap(find.widgetWithText(Tab, 'Cash Drawer'));
      await tester.pumpAndSettle();
      await choosePrint();
      expect(
        tester.widget<DropdownButtonFormField<ShiftReportLanguage>>(language)
            .initialValue,
        ShiftReportLanguage.pos,
      );
      await tester.tap(find.text('Thermal Printer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Front Thermal'));
      await tester.pumpAndSettle();
      expect(
        printing.jobs.last,
        'thermal:Cashier:Drawer reconciliation · shift',
      );
      expect(printing.lines.first.label, 'Shift Report');
      printing.devices = [];
      await choosePrint();
      await tester.tap(find.text('Thermal Printer'));
      await tester.pumpAndSettle();
      expect(find.text('printer_not_assigned'.tr), findsOneWidget);
      expect(printing.jobs.length, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'manual working day print starts with its saved language on mobile',
    (tester) async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db.saveReportSettings(
        '',
        const SummaryReportSettings(printLanguage: ShiftReportLanguage.en),
        const SummaryReportSettings(printLanguage: ShiftReportLanguage.km),
      );
      final printing = _ReportPrinting();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: Scaffold(
            body: ShiftReportDialog(
              _ReportRegister(db, _report(true)),
              'day',
              day: true,
              printingService: printing,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Print report'));
      await tester.pumpAndSettle();
      final language = find.byType(DropdownButtonFormField<ShiftReportLanguage>);
      expect(
        tester.widget<DropdownButtonFormField<ShiftReportLanguage>>(language)
            .initialValue,
        ShiftReportLanguage.km,
      );
      await tester.tap(language);
      await tester.pumpAndSettle();
      await tester.tap(find.text('POS language').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Browser / System Printer'));
      await tester.pumpAndSettle();
      expect(printing.lines.first.label, 'Working Day Report');
      expect(
        (await db.reportSettings('')).day.printLanguage,
        ShiftReportLanguage.km,
      );
    },
  );

  test('long transaction tables repeat their headings on each page', () {
    final pages = ThermalReportPage.paginate([
      const TicketLine.section('Sale Transaction'),
      const TicketLine.divider(),
      const TicketTableRow(
        ['Invoice Number', 'Close Time', 'Amount'],
        widths: [40, 28, 32],
        header: true,
      ),
      for (var index = 0; index < 100; index++)
        TicketTableRow(
          ['INV-$index', '11:30 AM', '\$10.00'],
          widths: const [40, 28, 32],
        ),
    ]);
    expect(pages.length, greaterThan(1));
    expect(
      pages
          .expand((page) => page.lines)
          .whereType<TicketTableRow>()
          .where((row) => !row.header)
          .length,
      100,
    );
    for (final page in pages) {
      final rows = page.lines.whereType<TicketTableRow>().toList();
      expect(rows.first.header, isTrue);
      expect(rows.length, greaterThan(1));
    }
  });

  test('local summaries allocate bill discounts, preserve groups and exclude reversed guests', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final reports = RegisterShiftReports(db);
    final quote = [
      {
        'product_id': 'meal',
        'revenue_group': 'food',
        'revenue_group_name': 'Food',
        'subtotal_minor': 800,
        'allow_discount': true,
      },
      {
        'product_id': 'tea',
        'revenue_group': 'drink',
        'revenue_group_name': 'Drink',
        'subtotal_minor': 200,
        'allow_discount': true,
      },
    ];
    Future<void> insert(bool refund) async {
      final sign = refund ? -1 : 1;
      await db
          .into(db.localSales)
          .insert(
            LocalSale(
              id: refund ? 'refund' : 'sale',
              profileId: 'profile',
              operatorId: 'operator',
              currency: 'USD',
              total: 999 * sign,
              createdAt: DateTime.utc(2026, 12, 1, 10),
              reversesSaleId: refund ? 'sale' : null,
              request: jsonEncode({
                'expected_context': {'shift_id': 'shift'},
                'settled_at': '2026-12-01T11:00:00Z',
                'guest_cover': 3,
                'tip_minor': 50 * sign,
                'currency_rounding_minor': sign,
                'bill_totals': {
                  'subtotal_minor': 1000 * sign,
                  'discount_minor': 101 * sign,
                  'tax_minor': 100 * sign,
                },
                'quote': [
                  for (final line in quote)
                    {
                      ...line,
                      'subtotal_minor': (line['subtotal_minor'] as int) * sign,
                    },
                ],
              }),
            ),
          );
    }

    await insert(false);
    var summary = await reports.readLocalSummary(
      'profile',
      {'id': 'shift'},
      [],
      includeBills: true,
    );
    expect(
      {
        for (final row in jsonRows(summary['revenue_rows']))
          row['name']: row['amount_minor'],
      },
      {'Drink': 180, 'Food': 719},
    );
    expect(jsonRows(summary['sales']).single['guests'], 3);
    expect(jsonRows(summary['bill_rows']).single['at'], '2026-12-01T11:00:00Z');
    expect(jsonRows(summary['bill_rows']).single['discount_minor'], 101);
    expect(ShiftTotals(summary, {'currency': 'USD'}).revenue, 1050);
    await insert(true);
    summary = await reports.readLocalSummary(
      'profile',
      {'id': 'shift'},
      [],
      includeBills: true,
    );
    expect(jsonRows(summary['sales']).single['guests'], 3);
    expect(
      jsonRows(summary['revenue_rows'])
          .every((row) => row['amount_minor'] == 0),
      isTrue,
    );
    expect(ShiftTotals(summary, {'currency': 'USD'}).revenue, 0);
  });

  test('report references retain invoice numbers and shorten UUIDs', () {
    expect(shiftReportReference(_uuid, null), '#89ABCDEF');
    expect(shiftReportReference('possale_$_uuid', ''), '#89ABCDEF');
    expect(shiftReportReference('sale', _uuid), '#89ABCDEF');
    expect(
      shiftReportReference(_uuid, 'INV-2026-000012345'),
      'INV-2026-000012345',
    );
  });

  test('local void rows resolve merge destinations for shift and working day reports', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final time = DateTime.utc(2026, 12, 1, 10);
    final source = HeldBill(
      id: 'source',
      profileId: 'profile',
      revision: 1,
      updatedAt: time,
      payload: jsonEncode({'currency': 'USD', 'total_minor': 500}),
    );
    await db.into(db.heldBills).insert(source);
    await db
        .into(db.heldBills)
        .insert(
          HeldBill(
            id: _uuid,
            profileId: 'profile',
            revision: 1,
            updatedAt: time,
            payload: jsonEncode({'document_number': 'INV-MERGED'}),
          ),
        );
    await db.recordDiscardedBill(
      commandId: 'merge',
      bill: source,
      operatorName: 'Manager',
      time: time,
      operating: {
        'shift_id': 'shift',
        'working_day_id': 'day',
        'business_date': '2026-12-01',
      },
      payload: {
        'reason': 'Merge bill into $_uuid',
        'currency': 'USD',
        'total_minor': 500,
      },
    );
    final reports = RegisterShiftReports(db);
    for (final day in [false, true]) {
      final row = (await reports.voidBillRows(
        day ? 'day' : 'shift',
        day: day,
      )).single;
      expect(row['reason'], 'Merge bill into $_uuid');
      expect(row['merged_into_bill_id'], _uuid);
      expect(row['merged_into_document_number'], 'INV-MERGED');
    }
    await db.discardHeldBill(_uuid, 'profile', 1);
    await db
        .into(db.localSales)
        .insert(
          LocalSale(
            id: _uuid,
            profileId: 'profile',
            operatorId: 'manager',
            createdAt: time,
            currency: 'USD',
            total: 500,
            request: '{}',
            settlement: jsonEncode({'document_number': 'INV-PAID'}),
          ),
        );
    expect(
      (await reports.voidBillRows(
        'shift',
        day: false,
      )).single['merged_into_document_number'],
      'INV-PAID',
    );
  });
}
