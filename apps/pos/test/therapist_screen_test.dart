import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/therapist/therapist_commission_history.dart';
import 'package:emenu_pos/features/therapist/therapist_controller.dart';
import 'package:emenu_pos/features/therapist/therapist_model.dart';
import 'package:emenu_pos/features/therapist/therapist_screen.dart';
import 'package:emenu_pos/features/therapist/therapist_service.dart';
import 'package:emenu_pos/features/therapist/widgets/therapist_commission_card.dart';
import 'package:emenu_pos/features/therapist/widgets/therapist_assignment_preview.dart';
import 'package:emenu_pos/features/therapist/widgets/therapist_daily_summary.dart';
import 'package:emenu_pos/features/therapist/widgets/therapist_detail_dialog.dart';
import 'package:emenu_pos/features/therapist/widgets/therapist_filter_chips.dart';
import 'package:emenu_pos/features/therapist/widgets/therapist_roster_sliver.dart';
import 'package:emenu_pos/features/therapist/widgets/therapist_service_progress.dart';
import 'package:emenu_pos/shared/app_theme.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as timezones;

import 'support/receipt_register_fixture.dart';

class _BoardService extends TherapistService {
  _BoardService(super.register);

  int? absentOrDayOffToday = 3;
  bool reachable = true;
  bool historyReachable = true;
  String? openedBillId;
  DateTime? startedAt;
  DateTime? finishedAt;
  DateTime? secondStartedAt;

  @override
  Future<void> changeServiceTiming(
    Therapist therapist,
    TherapistAssignment assignment, {
    required bool start,
  }) async {
    expect(therapist.id, 'srey');
    expect(assignment.lineId, 'srey-service');
    if (start) {
      startedAt = DateTime.now().subtract(const Duration(minutes: 10));
    } else {
      finishedAt = DateTime.now();
    }
  }

  @override
  bool canOpenBill(TherapistAssignment assignment) =>
      assignment.saleId == 'bill-srey';

  @override
  Future<bool> openBill(TherapistAssignment assignment) async {
    openedBillId = assignment.saleId;
    return true;
  }

  @override
  Future<TherapistCommissionHistory> readCommissionHistory(
    String therapistId,
    TherapistBoard board,
  ) async {
    if (!historyReachable) throw const PosApiError(0, 'OFFLINE', 'Offline');
    return TherapistCommissionHistory.fromJson({
      'employee_id': therapistId,
      'branch_id': board.branchId,
      'work_date': board.date.toIso8601String(),
      'working_day_id': board.workingDayId,
      'currency': 'USD',
      'commissions': [
        {
          'line_id': 'line-a',
          'product_name': 'Aroma Massage',
          'rate_type': 'standard_rate',
          'duration_min': 90,
          'service_duration_min': 90,
          'currency': 'USD',
          'rate_minor': 600,
        },
        {
          'line_id': 'line-a',
          'product_name': 'Aroma Massage',
          'rate_type': 'ot_rate',
          'duration_min': 30,
          'service_duration_min': 90,
          'currency': 'USD',
          'rate_minor': 150,
        },
        {
          'line_id': 'line-b',
          'product_name': 'Thai Massage',
          'rate_type': 'standard_rate',
          'duration_min': 120,
          'service_duration_min': 120,
          'currency': 'USD',
          'rate_minor': 250,
        },
      ],
    });
  }

  @override
  Future<TherapistBoard> read(TherapistScope requestedScope) async {
    if (!reachable) throw const PosApiError(0, 'OFFLINE', 'Offline');
    return TherapistBoard.fromJson({
      'work_date': requestedScope.workingDayDate ?? '2026-12-03',
      'active_working_day': requestedScope.workingDayDate != null,
      'working_day_id': requestedScope.workingDayId,
      'branch_id': requestedScope.branchId,
      'absent_today': 1,
      'absent_or_day_off_today': absentOrDayOffToday,
      'therapists': [
        {
          'id': 'sophea',
          'name': 'Sophea',
          'code': 'TH-001',
          'gender': 'male',
          'completed_today': 4,
          'served_minutes_today': 300,
          'earned_today': {'USD': 1000},
          'assignments': [],
        },
        {
          'id': 'srey',
          'name': 'Srey Mom',
          'code': 'TH-002',
          'gender': 'female',
          'completed_today': 3,
          'served_minutes_today': 90,
          'earned_today': {'USD': 425, 'KHR': 8000},
          'assignments': [
            {
              'sale_id': 'bill-srey',
              'line_id': 'srey-service',
              'can_manage_timing': true,
              'service_started_at': startedAt?.toIso8601String(),
              'planned_duration_min': 60,
              'service_completed_at': finishedAt?.toIso8601String(),
              'product_name': 'Aroma Oil Massage',
              'document_number': 'INV-007',
              'room': 'Room 03',
              'duration_min': 60,
            },
            {
              'sale_id': 'bill-srey-2',
              'product_name': 'Foot Massage',
              'service_started_at': secondStartedAt?.toIso8601String(),
              'planned_duration_min': 30,
            },
          ],
        },
        {
          'id': 'voleak',
          'name': 'Voleak',
          'code': 'TH-003',
          'completed_today': 0,
          'served_minutes_today': 0,
          'earned_today': {'USD': 0},
          'assignments': [],
        },
      ],
    });
  }
}

void main() {
  setUpAll(timezones.initializeTimeZones);

  testWidgets('spa business board filters and opens service details', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1050, 800);
    addTearDown(tester.view.reset);
    final register = (await tester.runAsync(
      () => ReceiptTestRegister.create((_, _, _) async {}),
    ))!;
    final snapshot = register.snapshot.value!;
    final context = jsonObject(snapshot['context']);
    void classify(String type, String group) {
      register.snapshot.value = {
        ...snapshot,
        'context': {
          ...context,
          'business': {
            ...jsonObject(context['business']),
            'business_type': type,
            'business_type_group': group,
          },
          'branch': {
            'id': 'main',
            'name': 'Main branch',
            'business_type': 'Restaurant',
            'business_type_group': 'food_beverage',
          },
        },
      };
    }

    classify('Spa & Massage', 'food_beverage');
    expect(register.canShowTherapists, isFalse);
    register.selectTab(RegisterController.therapistsTab);
    expect(register.tab.value, isNot(RegisterController.therapistsTab));
    classify('Restaurant', 'health_beauty');
    expect(register.canShowTherapists, isFalse);
    classify('Spa & Massage', 'health_beauty');
    expect(register.canShowTherapists, isTrue);

    final service = _BoardService(register);
    Get.put(TherapistController(service), permanent: true);
    register.stage.value = RegisterStage.ready;
    register.selectTab(RegisterController.therapistsTab);
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: RegisterShell(register),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TherapistScreen), findsOneWidget);
    final toolbar = find.byKey(const ValueKey('register-toolbar'));
    Finder inToolbar(Finder matching) =>
        find.descendant(of: toolbar, matching: matching);
    final branchDate = find.text('Main branch · 03/12/2026');
    final refreshButton = find.byTooltip('Refresh');
    expect(branchDate, findsOneWidget);
    expect(inToolbar(branchDate), findsOneWidget);
    expect(inToolbar(refreshButton), findsOneWidget);
    expect(find.text('Sophea'), findsOneWidget);
    expect(find.text('Open Sell'), findsNothing);
    expect(find.text('Commission earned'), findsNWidgets(3));
    expect(find.text(r'$10.00'), findsOneWidget);
    expect(find.text(r'$4.25'), findsOneWidget);
    expect(find.text('8,000 ៛'), findsOneWidget);
    final summaries = find.byType(TherapistDailySummary);
    Finder metric(String value) =>
        find.descendant(of: summaries, matching: find.text(value));
    expect(metric('Served'), findsNWidgets(3));
    expect(metric('Service time'), findsNWidgets(3));
    expect(metric('4'), findsOneWidget);
    expect(metric('5h'), findsOneWidget);
    expect(metric('1h 30m'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text(r'$10.00')).style!.fontSize!,
      greaterThan(
        DefaultTextStyle.of(tester.element(metric('4'))).style.fontSize!,
      ),
    );
    Finder cardFor(String name) =>
        find.ancestor(of: find.text(name), matching: find.byType(Card));
    final assignedCard = cardFor('Srey Mom');
    final availableCard = cardFor('Sophea');
    expect(
      tester.widget<Card>(assignedCard).color,
      isNot(tester.widget<Card>(availableCard).color),
    );
    expect(
      tester.getTopLeft(assignedCard).dx - tester.getTopRight(availableCard).dx,
      greaterThanOrEqualTo(16),
    );
    double metricsBottom(Finder card) =>
        tester.getBottomLeft(find.descendant(of: card, matching: summaries)).dy;
    expect(metricsBottom(assignedCard), metricsBottom(availableCard));
    final attendanceLabel = find.text('Absent / Day Off');
    final attendanceTile = find.ancestor(
      of: attendanceLabel,
      matching: find.byType(Card),
    );
    Finder attendanceCount(String value) =>
        find.descendant(of: attendanceTile, matching: find.text(value));
    expect(attendanceCount('3'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Sophea')).dy,
      tester.getTopLeft(find.text('Srey Mom')).dy,
    );

    Future<void> selectFilter(String chip) async {
      final label = find.text(chip);
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      await tester.tap(label);
      await tester.pumpAndSettle();
    }

    await selectFilter('Male · 1');
    expect(find.text('Sophea'), findsOneWidget);
    expect(find.text('Srey Mom'), findsNothing);
    expect(find.text('Voleak'), findsNothing);

    final therapistDialog = find.byType(TherapistDetailDialog);
    final commissionCards = find.byType(TherapistCommissionCard);
    int? commissionCount() => tester
        .widget<SliverList>(
          find.descendant(
            of: therapistDialog,
            matching: find.byType(SliverList),
          ),
        )
        .delegate
        .estimatedChildCount;
    Finder detailText(String text) =>
        find.descendant(of: therapistDialog, matching: find.text(text));
    Finder commissionFilter(String label) => find.descendant(
      of: therapistDialog,
      matching: find.widgetWithText(ChoiceChip, label),
    );
    await tester.tap(find.text('Sophea'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(detailText('TH-001'), findsOneWidget);
    expect(detailText('Main branch · 03/12/2026 · Male'), findsOneWidget);
    expect(detailText('Assigned services on open bills'), findsNothing);
    expect(detailText('Services provided'), findsOneWidget);
    expect(detailText('2'), findsOneWidget);
    expect(detailText('3h 30m'), findsOneWidget);
    expect(detailText(r'$10.00'), findsOneWidget);
    expect(detailText(r'$8.50'), findsOneWidget);
    expect(commissionCount(), 3);

    await tester.tap(commissionFilter('Standard commission'));
    await tester.pumpAndSettle();
    expect(commissionCount(), 2);
    await tester.tap(commissionFilter('OT commission'));
    await tester.pumpAndSettle();
    expect(commissionCount(), 1);
    expect(commissionCards, findsOneWidget);
    expect(detailText('30m'), findsOneWidget);
    expect(detailText('Thai Massage'), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    await selectFilter('Female · 1');
    expect(find.text('Sophea'), findsNothing);
    expect(find.text('Srey Mom'), findsOneWidget);
    expect(find.text('Voleak'), findsNothing);

    await selectFilter('Unserved · 1');
    expect(find.text('Sophea'), findsNothing);
    expect(find.text('Srey Mom'), findsNothing);
    expect(find.text('Voleak'), findsOneWidget);
    expect(metric('0'), findsOneWidget);

    await selectFilter('Assigned · 1');
    expect(find.text('Sophea'), findsNothing);
    expect(find.text('Aroma Oil Massage'), findsOneWidget);
    await tester.tap(find.text('Srey Mom'));
    await tester.pumpAndSettle();
    expect(detailText('Assigned services on open bills'), findsOneWidget);
    expect(detailText('Aroma Oil Massage'), findsOneWidget);
    expect(detailText('Room 03 · 60 min · INV-007'), findsOneWidget);
    expect(detailText('Foot Massage'), findsOneWidget);
    final openSell = detailText('Open Sell');
    expect(openSell.hitTestable(), findsOneWidget);
    expect(
      tester.getTopLeft(openSell).dx,
      greaterThan(tester.getTopRight(detailText('Aroma Oil Massage')).dx),
    );
    expect(
      tester.getTopLeft(detailText('Foot Massage')).dy,
      lessThan(tester.getTopLeft(detailText('Performance')).dy),
    );
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    final viewServices = find.text('View services');
    await tester.tap(viewServices);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Room 03 · 60 min · INV-007'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(service.openedBillId, isNull);

    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpAndSettle();
    await tester.ensureVisible(viewServices);
    await tester.pumpAndSettle();
    expect(inToolbar(branchDate).hitTestable(), findsOneWidget);
    expect(inToolbar(refreshButton).hitTestable(), findsOneWidget);
    await tester.tap(viewServices);
    await tester.pumpAndSettle();
    final assignmentsSheet = find.byType(BottomSheet);
    expect(assignmentsSheet, findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      find.descendant(
        of: assignmentsSheet,
        matching: find.text('Room 03 · 60 min · INV-007'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Open bill'));
    await tester.pumpAndSettle();
    expect(assignmentsSheet, findsNothing);
    expect(service.openedBillId, 'bill-srey');
    service.openedBillId = null;

    await tester.ensureVisible(find.text('Srey Mom'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Srey Mom'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(detailText('Aroma Oil Massage'), findsOneWidget);
    expect(detailText('Foot Massage'), findsOneWidget);
    await tester.tap(openSell);
    await tester.pumpAndSettle();
    expect(therapistDialog, findsNothing);
    expect(service.openedBillId, 'bill-srey');

    final filterRow = find.byType(TherapistFilterChips);
    await tester.ensureVisible(find.text('All · 3'));
    await tester.pumpAndSettle();
    expect(find.text('Unserved · 1').hitTestable(), findsNothing);
    final filterBounds = tester.getRect(
      find.descendant(
        of: filterRow,
        matching: find.byType(SingleChildScrollView),
      ),
    );
    await tester.dragFrom(
      Offset(filterBounds.right - 16, filterBounds.center.dy),
      Offset(32 - filterBounds.width, 0),
    );
    await tester.pumpAndSettle();
    final filterScroll = tester.state<ScrollableState>(
      find.descendant(of: filterRow, matching: find.byType(Scrollable)),
    );
    expect(filterScroll.position.pixels, greaterThan(0));
    await tester.ensureVisible(find.text('Unserved · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Unserved · 1').hitTestable(), findsOneWidget);
    await selectFilter('Female · 1');
    expect(find.text('Srey Mom'), findsOneWidget);
    await selectFilter('All · 3');
    expect(
      tester
          .widget<TherapistRosterSliver>(find.byType(TherapistRosterSliver))
          .columns,
      1,
    );
    expect(attendanceCount('3'), findsOneWidget);

    service.historyReachable = false;
    await tester.tap(find.text('Sophea'));
    await tester.pumpAndSettle();
    expect(therapistDialog, findsOneWidget);
    expect(find.byType(BottomSheet), findsOneWidget);
    final detailScroll = find.descendant(
      of: therapistDialog,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      detailText('Retry'),
      100,
      scrollable: detailScroll,
    );
    expect(detailText('Could not load commission history'), findsOneWidget);
    service.historyReachable = true;
    await tester.tap(detailText('Retry'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      commissionFilter('All'),
      100,
      scrollable: detailScroll,
    );
    expect(commissionFilter('All'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    Future<void> refresh() async {
      await tester.tap(inToolbar(refreshButton));
      await tester.pumpAndSettle();
    }

    service.reachable = false;
    await refresh();
    expect(attendanceLabel, findsNothing);
    expect(find.text('Sophea'), findsOneWidget);
    service.reachable = true;
    service.absentOrDayOffToday = 0;
    await refresh();
    expect(attendanceCount('0'), findsOneWidget);
    service.absentOrDayOffToday = null;
    await refresh();
    expect(attendanceLabel, findsNothing);

    final original = register.snapshot.value!;
    final originalContext = jsonObject(original['context']);
    final profile = jsonObject(originalContext['profile']);
    register.snapshot.value = {
      ...original,
      'context': {
        ...originalContext,
        'store_operations': true,
        'profile': {
          ...profile,
          'config': {
            ...jsonObject(profile['config']),
            'working_day_enabled': true,
          },
        },
        'working_day': {'id': 'active-day', 'business_date': '2026-12-02'},
      },
    };
    await tester.pumpAndSettle();
    expect(find.text('Main branch · 02/12/2026'), findsOneWidget);
    expect(find.textContaining('Working day'), findsNothing);
    expect(find.text(r'$10.00'), findsOneWidget);
    register.snapshot.value = original;
    await tester.pumpAndSettle();
    expect(find.text('Main branch · 03/12/2026'), findsOneWidget);
    await selectFilter('Assigned · 1');
    await tester.ensureVisible(viewServices);
    await tester.pumpAndSettle();
    await tester.tap(viewServices);
    await tester.pumpAndSettle();
    final startService = find.text('Start service');
    await tester.ensureVisible(startService);
    await tester.tap(startService);
    await tester.pumpAndSettle();
    expect(find.text('In service'), findsOneWidget);
    expect(find.byType(TherapistServiceProgress), findsOneWidget);
    expect(find.textContaining('remaining'), findsOneWidget);

    await tester.ensureVisible(viewServices);
    await tester.pumpAndSettle();
    await tester.tap(viewServices);
    await tester.pumpAndSettle();
    final finishService = find.text('Finish service');
    await tester.ensureVisible(finishService);
    await tester.tap(finishService);
    await tester.pumpAndSettle();
    expect(service.finishedAt, isNotNull);
    expect(find.byType(TherapistServiceProgress), findsNothing);

    final preview = find.byType(TherapistAssignmentPreview);
    Finder inPreview(Finder matching) =>
        find.descendant(of: preview, matching: matching);
    service.startedAt = DateTime.now().subtract(const Duration(minutes: 10));
    service.finishedAt = null;
    service.secondStartedAt = DateTime.now().subtract(
      const Duration(minutes: 26),
    );
    await refresh();
    expect(inPreview(find.text('Foot Massage')), findsOneWidget);
    expect(inPreview(find.textContaining('remaining')), findsOneWidget);
    final progress = inPreview(find.byType(LinearProgressIndicator));
    expect(
      tester.widget<LinearProgressIndicator>(progress).color,
      AppColors.warning,
    );
    expect(
      tester.widget<LinearProgressIndicator>(progress).value,
      closeTo(4 / 30, .01),
    );
    service.secondStartedAt = DateTime.now().subtract(
      const Duration(minutes: 31),
    );
    await refresh();
    expect(inPreview(find.text('Time up')), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(progress).value, 0);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    Get.reset();
    await tester.runAsync(register.database.close);
  });
}
