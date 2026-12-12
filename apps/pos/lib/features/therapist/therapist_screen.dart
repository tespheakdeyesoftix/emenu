import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/detail_dialog.dart';
import '../shifts/shift_report_ticket.dart' show formatShiftReportDate;
import 'therapist_controller.dart';
import 'therapist_model.dart';
import 'widgets/therapist_assignments_dialog.dart';
import 'widgets/therapist_board_header.dart';
import 'widgets/therapist_detail_dialog.dart';
import 'widgets/therapist_roster_sliver.dart';
import 'widgets/therapist_roster_state.dart';

class TherapistScreen extends StatefulWidget {
  const TherapistScreen({super.key, required this.layout});

  final Widget Function(Widget body, {Widget? trailing, String? scopeLabel})
  layout;

  @override
  State<TherapistScreen> createState() => _TherapistScreenState();
}

class _TherapistScreenState extends State<TherapistScreen> {
  late final TherapistController controller;

  @override
  void initState() {
    super.initState();
    controller = Get.find<TherapistController>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) controller.start();
    });
  }

  @override
  void dispose() {
    controller.stop();
    super.dispose();
  }

  Future<void> _showAssignments(Therapist therapist) async {
    final selection = await showResponsiveForm<TherapistAssignmentSelection>(
      context: context,
      builder: (_, bottomSheet) => TherapistAssignmentsDialog(
        therapist: therapist,
        canOpenBill: controller.service.canOpenBill,
        bottomSheet: bottomSheet,
      ),
    );
    await _handleAssignment(therapist, selection);
  }

  Future<void> _handleAssignment(
    Therapist therapist,
    TherapistAssignmentSelection? selection,
  ) async {
    if (selection == null || !mounted) return;
    if (selection.action != TherapistAssignmentAction.openBill) {
      try {
        await controller.service.changeServiceTiming(
          therapist,
          selection.assignment,
          start: selection.action == TherapistAssignmentAction.start,
        );
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('therapist_timing_failed'.tr)));
        }
      }
      if (mounted) await controller.loadBoard(force: true);
      return;
    }
    final opened = await controller.service.openBill(selection.assignment);
    if (!opened && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('therapist_bill_unavailable'.tr)));
      await controller.loadBoard();
    }
  }

  Future<void> _showDetails(Therapist therapist) async {
    final board = controller.board;
    if (board == null) return;
    final service = controller.service;
    final selection = await TherapistDetailDialog.open(
      context,
      therapist: therapist,
      date: board.date,
      branch: service.branchName,
      photo: service.photo(therapist),
      canOpenBill: service.canOpenBill,
      loadHistory: () => service.readCommissionHistory(therapist.id, board),
    );
    await _handleAssignment(therapist, selection);
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final board = controller.board;
    final loading = controller.loading.value;
    final failed = controller.failed.value;
    final filter = controller.filter.value;
    final branch = controller.service.branchName;
    final date = board?.date ?? controller.service.expectedDate;
    final scopeLabel = [
      if (branch != null && branch.isNotEmpty) branch,
      if (date != null) formatShiftReportDate(date),
    ].join(' · ');
    final roster = board?.therapists ?? const <Therapist>[];
    final visible = roster.where(filter.matches).toList();
    final rosterStatus = switch (board) {
      null =>
        failed
            ? TherapistRosterStatus.unavailable
            : TherapistRosterStatus.loading,
      _ when roster.isEmpty => TherapistRosterStatus.empty,
      _ when visible.isEmpty => TherapistRosterStatus.noMatches,
      _ => null,
    };

    final body = RefreshIndicator(
      onRefresh: controller.loadBoard,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final padding = constraints.maxWidth < 600 ? 12.0 : 20.0;
          final width = constraints.maxWidth.clamp(0.0, 1280.0).toDouble();
          final inset = (constraints.maxWidth - width) / 2 + padding;
          final columns = switch (width) {
            >= 1080 => 3,
            >= 650 => 2,
            _ => 1,
          };
          return CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (board != null)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(inset, 8, inset, 12),
                  sliver: SliverToBoxAdapter(
                    child: TherapistBoardHeader(
                      board: board,
                      failed: failed,
                      filter: filter,
                      onFilterChanged: (value) =>
                          controller.filter.value = value,
                    ),
                  ),
                ),
              if (rosterStatus != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: TherapistRosterState(
                    status: rosterStatus,
                    onRetry: loading ? null : controller.loadBoard,
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(inset, 0, inset, 20),
                  sliver: TherapistRosterSliver(
                    therapists: visible,
                    columns: columns,
                    photoFor: controller.service.photo,
                    onViewDetails: _showDetails,
                    onViewAssignments: _showAssignments,
                  ),
                ),
            ],
          );
        },
      ),
    );
    return widget.layout(
      body,
      scopeLabel: scopeLabel.isEmpty ? null : scopeLabel,
      trailing: IconButton(
        tooltip: 'refresh'.tr,
        onPressed: loading ? null : controller.loadBoard,
        icon: loading && board != null
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.refresh_rounded),
      ),
    );
  });
}
