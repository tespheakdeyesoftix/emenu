import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/detail_dialog.dart';
import '../../../shared/empty_state_widget.dart';
import '../../sales/sale/employee_commission.dart';
import '../../shifts/shift_report_ticket.dart' show formatShiftReportDate;
import '../therapist_commission_history.dart';
import '../therapist_model.dart';
import 'therapist_assignment_tile.dart';
import 'therapist_colors.dart';
import 'therapist_commission_card.dart';
import 'therapist_formatters.dart';
import 'therapist_identity.dart';
import 'therapist_performance_section.dart';

class TherapistDetailDialog extends StatefulWidget {
  const TherapistDetailDialog({
    super.key,
    required this.therapist,
    required this.date,
    required this.branch,
    required this.photo,
    required this.bottomSheet,
    required this.canOpenBill,
    required this.loadHistory,
  });

  final Therapist therapist;
  final DateTime date;
  final String? branch;
  final Future<Uint8List?>? photo;
  final bool bottomSheet;
  final bool Function(TherapistAssignment assignment) canOpenBill;
  final Future<TherapistCommissionHistory> Function() loadHistory;

  static Future<TherapistAssignment?> open(
    BuildContext context, {
    required Therapist therapist,
    required DateTime date,
    required String? branch,
    required Future<Uint8List?>? photo,
    required bool Function(TherapistAssignment assignment) canOpenBill,
    required Future<TherapistCommissionHistory> Function() loadHistory,
  }) => showResponsiveForm<TherapistAssignment>(
    context: context,
    builder: (_, bottomSheet) => TherapistDetailDialog(
      therapist: therapist,
      date: date,
      branch: branch,
      photo: photo,
      bottomSheet: bottomSheet,
      canOpenBill: canOpenBill,
      loadHistory: loadHistory,
    ),
  );

  @override
  State<TherapistDetailDialog> createState() => _TherapistDetailDialogState();
}

class _TherapistDetailDialogState extends State<TherapistDetailDialog> {
  late Future<TherapistCommissionHistory> _request;
  CommissionRateType? _filter;

  @override
  void initState() {
    super.initState();
    _request = widget.loadHistory();
  }

  void _retry() {
    final request = widget.loadHistory();
    setState(() {
      _request = request;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = SafeArea(
      top: false,
      child: SizedBox(
        width: 680,
        height: 720,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'therapist_detail_title'.tr,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'close'.tr,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: FutureBuilder<TherapistCommissionHistory>(
                future: _request,
                builder: (context, snapshot) => _detailBody(context, snapshot),
              ),
            ),
          ],
        ),
      ),
    );
    return widget.bottomSheet
        ? content
        : Dialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 20,
            ),
            clipBehavior: Clip.antiAlias,
            child: content,
          );
  }

  Widget _detailBody(
    BuildContext context,
    AsyncSnapshot<TherapistCommissionHistory> snapshot,
  ) {
    final theme = Theme.of(context);
    final history = snapshot.data;
    final entries = history?.entries ?? const <TherapistCommissionEntry>[];
    final filter = _filter;
    final visible = filter == null
        ? entries
        : entries.where((entry) => entry.type == filter).toList();
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                _IdentityCard(
                  therapist: widget.therapist,
                  photo: widget.photo,
                  branch: widget.branch,
                  date: widget.date,
                ),
                if (widget.therapist.assigned)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      Text(
                        'therapist_assignments_on_open_bills'.tr,
                        style: theme.textTheme.titleMedium,
                      ),
                      for (final assignment in widget.therapist.assignments)
                        TherapistAssignmentTile(
                          assignment: assignment,
                          action: widget.canOpenBill(assignment)
                              ? TextButton(
                                  onPressed: () =>
                                      Navigator.of(context).pop(assignment),
                                  child: Text('therapist_open_sell'.tr),
                                )
                              : null,
                        ),
                    ],
                  ),
                TherapistPerformanceSection(
                  therapist: widget.therapist,
                  performance: history?.performance,
                ),
                Text(
                  'therapist_commission_history'.tr,
                  style: theme.textTheme.titleMedium,
                ),
                if (history != null)
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final type in [null, ...CommissionRateType.values])
                        ChoiceChip(
                          label: Text(
                            type == null
                                ? 'therapist_all'.tr
                                : therapistCommissionTypeLabel(type),
                          ),
                          selected: type == filter,
                          onSelected: (_) => setState(() => _filter = type),
                          showCheckmark: false,
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        if (visible.isEmpty)
          SliverToBoxAdapter(
            child: snapshot.connectionState != ConnectionState.done
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: CircularProgressIndicator(),
                    ),
                  )
                : EmptyStateWidget(
                    icon: snapshot.hasError
                        ? Icons.cloud_off_outlined
                        : Icons.receipt_long_outlined,
                    title: snapshot.hasError
                        ? 'therapist_commissions_failed'.tr
                        : 'therapist_commissions_empty'.tr,
                    action: snapshot.hasError
                        ? OutlinedButton(
                            onPressed: _retry,
                            child: Text('retry'.tr),
                          )
                        : null,
                  ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            sliver: SliverList.builder(
              itemCount: visible.length,
              itemBuilder: (_, index) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TherapistCommissionCard(entry: visible[index]),
              ),
            ),
          ),
      ],
    );
  }
}

class _IdentityCard extends StatelessWidget {
  const _IdentityCard({
    required this.therapist,
    required this.photo,
    required this.branch,
    required this.date,
  });

  final Therapist therapist;
  final Future<Uint8List?>? photo;
  final String? branch;
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final branch = this.branch;
    final gender = switch (therapist.gender) {
      'male' => 'therapist_male'.tr,
      'female' => 'therapist_female'.tr,
      _ => null,
    };
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            TherapistIdentity(
              therapist: therapist,
              photo: photo,
              accent: therapist.assigned
                  ? therapistAssignedColor(theme)
                  : therapistAvailableColor(theme),
            ),
            Text(
              [
                if (branch != null && branch.isNotEmpty) branch,
                formatShiftReportDate(date),
                ?gender,
              ].join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
