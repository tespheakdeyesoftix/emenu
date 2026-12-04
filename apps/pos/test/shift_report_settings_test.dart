import 'dart:io';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/api_endpoint.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/printing/receipt_printer.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/settings/widgets/working_day_and_shift_report_setting.dart';
import 'package:emenu_pos/features/shifts/shift_report_language.dart';
import 'package:emenu_pos/features/shifts/shift_report_printing.dart';
import 'package:emenu_pos/features/shifts/summary_report_settings.dart';
import 'package:emenu_pos/features/shifts/thermal_report_paper.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'register_authority_test.dart' as fixture;

const front = ReceiptPrinterSettings(
  name: 'Front counter',
  transport: 'network',
  host: 'front',
);
const office = ReceiptPrinterSettings(
  name: 'Office',
  transport: 'network',
  host: 'office',
);

class _Printing extends ShiftReportPrinting {
  final jobs = <({String printer, String title, List<String> labels})>[];
  @override
  Future<List<ReceiptPrinterSettings>> thermalPrinters(
    RegisterInstallation? setup,
    List<Json> directory,
  ) async => [front, office];
  @override
  Future<bool> printThermal(
    List<ThermalReportPage> pages,
    String title,
    ReceiptPrinterSettings device,
  ) async {
    jobs.add((
      printer: device.name,
      title: title,
      labels: pages.expand((p) => p.lines).map((l) => l.label).toList(),
    ));
    return true;
  }
}

class _Register extends RegisterController {
  _Register(super.database);
  @override
  final _Printing reportPrinting = _Printing();
  @override
  Future<void> run(
    Future<void> Function() action, {
    bool showLoading = true,
  }) async {
    try {
      await action();
    } catch (e) {
      showError(e);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(tz.initializeTimeZones);
  late RegisterDatabase db;
  late _Register register;
  setUp(() async {
    db = RegisterDatabase(NativeDatabase.memory());
    await fixture.prepare(db);
    register = _Register(db)
      ..installation.value = await db.installation()
      ..operator.value = await db.operatorById('owner');
    register.snapshot.value = await db.readSnapshot(fixture.profileId);
  });
  tearDown(() async {
    await db.close();
  });

  test('preferences survive restart on this device and start at defaults on another', () async {
    final dir = await Directory.systemTemp.createTemp(
      'summary-report-settings',
    );
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/pos.sqlite');
    final first = RegisterDatabase(NativeDatabase(file));
    await first.saveReportSettings(
      'front',
      SummaryReportSettings(
        autoPrintReports: {ShiftReportType.sales, ShiftReportType.transactions},
        hidden: {'report_void_bills'},
        printerId: front.identity,
        printLanguage: ShiftReportLanguage.km,
      ),
      const SummaryReportSettings(printLanguage: ShiftReportLanguage.en),
    );
    await first.customStatement(
      'INSERT INTO summary_report_settings(profile_id,settings) VALUES(?,?)',
      [
        'legacy',
        '{"shift":{"auto_print":true},"day":{"auto_print":false}}',
      ],
    );
    await first.close();
    final reopened = RegisterDatabase(NativeDatabase(file));
    try {
      final prefs = await reopened.reportSettings('front');
      expect(prefs.shift.shows('report_void_bills'), isFalse);
      expect(prefs.shift.printerId, front.identity);
      expect(prefs.shift.printLanguage, ShiftReportLanguage.km);
      expect(prefs.day.printLanguage, ShiftReportLanguage.en);
      expect(prefs.shift.autoPrintReports, {
        ShiftReportType.sales,
        ShiftReportType.transactions,
      });
      expect(prefs.day.autoPrintReports, isEmpty);
      expect((await db.reportSettings('front')).shift.autoPrintReports, isEmpty);
      final legacy = await reopened.reportSettings('legacy');
      expect(legacy.shift.autoPrintReports, {ShiftReportType.sales});
      expect(legacy.day.autoPrintReports, isEmpty);
      expect(legacy.shift.printLanguage, ShiftReportLanguage.pos);
      expect(legacy.day.printLanguage, ShiftReportLanguage.pos);
    } finally {
      await reopened.close();
    }
  });

  test('disabled auto-print skips report loading and a missing printer cannot redirect a report', () async {
    var reads = 0;
    Future<void> attempt() => register.reportPrinting.printAfterClose(
      database: db,
      installation: register.installation.value!,
      id: 'shift',
      day: false,
      context: register.context,
      manager: true,
      readReport: ({required includeBills, required includeProducts}) async {
        reads++;
        return {};
      },
    );
    await attempt();
    expect(reads, 0);
    await db.saveReportSettings(
      fixture.profileId,
      const SummaryReportSettings(
        autoPrintReports: {ShiftReportType.transactions},
        printerId: 'removed',
      ),
      const SummaryReportSettings(),
    );
    await expectLater(attempt(), throwsFormatException);
    expect(reads, 0);
    expect(register.reportPrinting.jobs, isEmpty);
  });

  test('auto-print sends available reports when one report is unavailable', () async {
    await db.saveReportSettings(
      fixture.profileId,
      SummaryReportSettings(
        autoPrintReports: {
          ShiftReportType.transactions,
          ShiftReportType.products,
          ShiftReportType.drawer,
        },
        printerId: front.identity,
      ),
      const SummaryReportSettings(),
    );
    var reads = 0;
    await expectLater(
      register.reportPrinting.printAfterClose(
        database: db,
        installation: register.installation.value!,
        id: 'shift',
        day: false,
        context: register.context,
        manager: true,
        readReport: ({required includeBills, required includeProducts}) async {
          reads++;
          expect(includeBills, isTrue);
          expect(includeProducts, isTrue);
          return {'bill_rows': <Json>[]};
        },
      ),
      throwsFormatException,
    );
    expect(reads, 1);
    expect(
      register.reportPrinting.jobs.map((job) => job.labels[1]),
      ['Sale Transaction', 'Drawer reconciliation'],
    );
  });

  testWidgets(
    'settings require a destination for silent printing and save both summaries independently',
    (tester) async {
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                child: const Text('Settings'),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) =>
                      WorkingDayAndShiftReportSetting(register: register),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      final language = find.byType(DropdownButtonFormField<ShiftReportLanguage>);
      Future<void> chooseLanguage(String name) async {
        await tester.ensureVisible(language);
        await tester.tap(language);
        await tester.pumpAndSettle();
        await tester.tap(find.text(name).last);
        await tester.pumpAndSettle();
      }

      await chooseLanguage('Khmer');
      final sales = find.widgetWithText(SwitchListTile, 'Sale Summary');
      final transactions = find.widgetWithText(SwitchListTile, 'Sale Transaction');
      await tester.tap(sales);
      await tester.tap(transactions);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(
        find.text('Select a report printer for automatic printing.'),
        findsOneWidget,
      );
      final printer = find.byType(DropdownButtonFormField<String>);
      await tester.ensureVisible(printer);
      await tester.tap(printer);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Front counter').last);
      await tester.pumpAndSettle();
      final breakdown = find.text('Sale Breakdown');
      await tester.ensureVisible(breakdown);
      await tester.tap(breakdown);
      final workingDay = find.text('Working Day Report');
      await tester.ensureVisible(workingDay);
      await tester.tap(workingDay);
      await tester.pumpAndSettle();
      expect(
        tester.widget<DropdownButtonFormField<ShiftReportLanguage>>(language)
            .initialValue,
        ShiftReportLanguage.pos,
      );
      expect(
        tester.widget<SwitchListTile>(sales).value,
        isFalse,
      );
      await chooseLanguage('English');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final prefs = await db.reportSettings(fixture.profileId);
      expect(prefs.shift.autoPrintReports, {
        ShiftReportType.sales,
        ShiftReportType.transactions,
      });
      expect(prefs.shift.printerId, front.identity);
      expect(prefs.shift.printLanguage, ShiftReportLanguage.km);
      expect(prefs.day.printLanguage, ShiftReportLanguage.en);
      expect(prefs.shift.shows('report_sale_breakdown'), isFalse);
      expect(prefs.day.shows('report_sale_breakdown'), isTrue);
      expect(prefs.day.autoPrintReports, isEmpty);
      expect(
        (await db.reportSettings('other-profile')).shift.autoPrintReports,
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  test('confirmed offline shift and day closes print their own selected sections and printer', () async {
    final previousLocale = Get.locale;
    Get.locale = const Locale('en');
    addTearDown(() => Get.locale = previousLocale);
    await db.startStoreAuthority('epoch', 'Asia/Phnom_Penh');
    final raw = fixture.snapshot('old');
    raw['context']['capabilities']['shift_management'] = true;
    register.snapshot.value = await db.saveSnapshot(fixture.profileId, raw);
    final authority = register.authority;
    await authority.execute(
      commandId: 'work_day',
      operatorId: 'owner',
      action: RegisterAction.openDay,
      body: {},
    );
    await authority.execute(
      commandId: 'cash_shift',
      operatorId: 'owner',
      action: RegisterAction.openShift,
      body: {
        'day_id': 'work_day',
        'opening_cash': [
          {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': 0},
        ],
      },
    );
    register.snapshot.value = await db.readSnapshot(fixture.profileId);
    await db.saveReportSettings(
      fixture.profileId,
      SummaryReportSettings(
        hidden: {'report_sale_breakdown'},
        autoPrintReports: {ShiftReportType.sales, ShiftReportType.transactions},
        printerId: front.identity,
        printLanguage: ShiftReportLanguage.km,
      ),
      SummaryReportSettings(
        hidden: {'report_payment_breakdown'},
        autoPrintReports: {
          ShiftReportType.sales,
          ShiftReportType.products,
          ShiftReportType.drawer,
        },
        printerId: office.identity,
        printLanguage: ShiftReportLanguage.en,
      ),
    );
    expect(
      await register.operation(ApiEndpoint.closeWorkingDayFor('work_day'), {}),
      isFalse,
    );
    expect(register.reportPrinting.jobs, isEmpty);
    final preview = await register.readShiftManagement({
      'kind': 'preview',
      'id': 'cash_shift',
    });
    expect(
      await register.operation(ApiEndpoint.closeCashierShiftFor('cash_shift'), {
        'activity_revision': preview['activity_revision'],
        'counts': [
          for (final row in jsonRows(preview['counts']))
            {...row, 'declared_minor': 0},
        ],
        'acknowledged_pending_bill_ids': [],
      }),
      isTrue,
      reason: register.message.value,
    );
    expect(
      await register.operation(ApiEndpoint.closeWorkingDayFor('work_day'), {}),
      isTrue,
      reason: register.message.value,
    );
    for (var n = 0; register.reportPrinting.jobs.length < 5 && n < 100; n++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final jobs = register.reportPrinting.jobs;
    expect(
      jobs.where((job) => job.printer == front.name).map((job) => job.labels[1]),
      [
        ShiftReportLanguage.km.translate(ShiftReportType.sales.label),
        ShiftReportLanguage.km.translate(ShiftReportType.transactions.label),
      ],
      reason: register.message.value,
    );
    expect(
      jobs.where((job) => job.printer == office.name).map((job) => job.labels[1]),
      [
        ShiftReportType.sales.label.tr,
        ShiftReportType.products.label.tr,
        ShiftReportType.drawer.label.tr,
      ],
      reason: register.message.value,
    );
    final shift = jobs.firstWhere((job) => job.printer == front.name);
    final day = jobs.firstWhere((job) => job.printer == office.name);
    const khmer = ShiftReportLanguage.km;
    expect(shift.title, startsWith(khmer.translate('report_shift_title')));
    expect(shift.labels, isNot(contains(khmer.translate('report_sale_breakdown'))));
    expect(shift.labels, contains(khmer.translate('report_payment_breakdown')));
    expect(day.title, startsWith('Working Day Report'));
    expect(day.labels, contains('Sale Breakdown'));
    expect(day.labels, isNot(contains('Payment Breakdown')));
    expect(Get.locale, const Locale('en'));
  });
}
