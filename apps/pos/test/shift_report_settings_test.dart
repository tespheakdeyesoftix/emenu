import 'dart:io';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/api_endpoint.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/printing/receipt_printer.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/settings/widgets/working_day_and_shift_report_setting.dart';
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
  final jobs = <String, List<String>>{};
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
    expect(jobs.containsKey(device.name), isFalse);
    jobs[device.name] = pages
        .expand((p) => p.lines)
        .map((l) => l.label)
        .toList();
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
        autoPrint: true,
        hidden: {'report_void_bills'},
        printerId: front.identity,
      ),
      const SummaryReportSettings(),
    );
    await first.close();
    final reopened = RegisterDatabase(NativeDatabase(file));
    try {
      final prefs = await reopened.reportSettings('front');
      expect(prefs.shift.shows('report_void_bills'), isFalse);
      expect(prefs.shift.printerId, front.identity);
      expect(prefs.shift.autoPrint, isTrue);
      expect(prefs.day.autoPrint, isFalse);
      expect((await db.reportSettings('front')).shift.autoPrint, isFalse);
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
      readSummary: () async {
        reads++;
        return {};
      },
    );
    await attempt();
    expect(reads, 0);
    await db.saveReportSettings(
      fixture.profileId,
      const SummaryReportSettings(autoPrint: true, printerId: 'removed'),
      const SummaryReportSettings(),
    );
    await expectLater(attempt(), throwsFormatException);
    expect(reads, 0);
    expect(register.reportPrinting.jobs, isEmpty);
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
      await tester.tap(find.byType(SwitchListTile));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(
        find.text('Select a report printer for automatic printing.'),
        findsOneWidget,
      );
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Front counter').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sale Breakdown'));
      await tester.tap(find.text('Working Day Report'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final prefs = await db.reportSettings(fixture.profileId);
      expect(prefs.shift.autoPrint, isTrue);
      expect(prefs.shift.printerId, front.identity);
      expect(prefs.shift.shows('report_sale_breakdown'), isFalse);
      expect(prefs.day.shows('report_sale_breakdown'), isTrue);
      expect(prefs.day.autoPrint, isFalse);
      expect(
        (await db.reportSettings('other-profile')).shift.autoPrint,
        isFalse,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  test('confirmed offline shift and day closes print their own selected sections and printer', () async {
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
        autoPrint: true,
        printerId: front.identity,
      ),
      SummaryReportSettings(
        hidden: {'report_payment_breakdown'},
        autoPrint: true,
        printerId: office.identity,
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
    for (var n = 0; register.reportPrinting.jobs.length < 2 && n < 100; n++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final jobs = register.reportPrinting.jobs;
    expect(
      jobs.keys,
      unorderedEquals(['Front counter', 'Office']),
      reason: register.message.value,
    );
    expect(jobs[front.name], isNot(contains('report_sale_breakdown'.tr)));
    expect(jobs[front.name], contains('report_payment_breakdown'.tr));
    expect(jobs[office.name], contains('report_sale_breakdown'.tr));
    expect(jobs[office.name], isNot(contains('report_payment_breakdown'.tr)));
  });
}
