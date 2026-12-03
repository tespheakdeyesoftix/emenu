import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../../../shared/detail_dialog.dart';
import '../../printing/receipt_printer.dart';
import '../../register/register_controller.dart';
import '../../shifts/summary_report_settings.dart';

class WorkingDayAndShiftReportSetting extends StatefulWidget {
  const WorkingDayAndShiftReportSetting({super.key, required this.register});
  final RegisterController register;

  @override
  State<WorkingDayAndShiftReportSetting> createState() => _ReportSettingState();
}

class _ReportSettingState extends State<WorkingDayAndShiftReportSetting> {
  late final setup = widget.register.installation.value!;
  late Future<void> loading = _load();
  late SummaryReportSettings shift, day;
  late List<ReceiptPrinterSettings> devices;
  bool editingDay = false, saving = false;
  String? error;

  Future<void> _load() async {
    final settings = await widget.register.database.reportSettings(
      setup.profileId,
    );
    shift = settings.shift;
    day = settings.day;
    devices = await widget.register.reportPrinting.thermalPrinters(
      setup,
      jsonRows(widget.register.context['printers']),
    );
  }

  SummaryReportSettings get selected => editingDay ? day : shift;
  void _change(SummaryReportSettings settings) => setState(() {
    if (editingDay) {
      day = settings;
    } else {
      shift = settings;
    }
    error = null;
  });

  Future<void> _save() async {
    if (saving) return;
    for (final isDay in [false, true]) {
      final item = isDay ? day : shift;
      if (item.autoPrintReports.isNotEmpty &&
          !devices.any((d) => d.identity == item.printerId)) {
        setState(() {
          editingDay = isDay;
          error = 'report_select_printer';
        });
        return;
      }
    }
    setState(() => saving = true);
    try {
      if (!widget.register.canAccessSettings ||
          widget.register.installation.value != setup) {
        throw const FormatException('PERMISSION_DENIED');
      }
      await widget.register.database.saveReportSettings(
        setup.profileId,
        shift,
        day,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = e is FormatException ? e.message : 'LOCAL_ERROR';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: loading,
    builder: (_, snapshot) {
      final ready =
          snapshot.connectionState == ConnectionState.done &&
          !snapshot.hasError;
      return ResponsiveFormDialog(
        title: Text('report_settings'.tr),
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: !ready
              ? snapshot.hasError
                    ? TextButton(
                        onPressed: () => setState(() => loading = _load()),
                        child: Text('retry'.tr),
                      )
                    : const Center(child: CircularProgressIndicator())
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(
                          value: false,
                          label: Text('report_shift_title'.tr),
                        ),
                        ButtonSegment(
                          value: true,
                          label: Text('report_working_day_title'.tr),
                        ),
                      ],
                      selected: {editingDay},
                      onSelectionChanged: saving
                          ? null
                          : (values) => setState(() {
                              editingDay = values.single;
                              error = null;
                            }),
                    ),
                    Text(
                      'report_auto_print'.tr,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final type in ShiftReportType.values)
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: Text(type.label.tr),
                        value: selected.autoPrintReports.contains(type),
                        onChanged: saving
                            ? null
                            : (enabled) {
                                final reports = {...selected.autoPrintReports};
                                if (enabled) {
                                  reports.add(type);
                                } else {
                                  reports.remove(type);
                                }
                                _change(
                                  SummaryReportSettings(
                                    hidden: selected.hidden,
                                    autoPrintReports: reports,
                                    printerId: selected.printerId,
                                  ),
                                );
                              },
                      ),
                    DropdownButtonFormField<String>(
                      key: ValueKey((editingDay, selected.printerId)),
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'report_printer'.tr,
                      ),
                      initialValue:
                          devices.any((p) => p.identity == selected.printerId)
                          ? selected.printerId
                          : '',
                      items: [
                        DropdownMenuItem(
                          value: '',
                          child: Text('report_choose_at_print'.tr),
                        ),
                        for (final p in devices)
                          DropdownMenuItem(
                            value: p.identity,
                            child: Text(
                              p.displayName,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: saving
                          ? null
                          : (id) => _change(
                              SummaryReportSettings(
                                hidden: selected.hidden,
                                autoPrintReports: selected.autoPrintReports,
                                printerId: id == '' ? null : id,
                              ),
                            ),
                    ),
                    if (devices.isEmpty) Text('printer_not_assigned'.tr),
                    if (error != null)
                      Text(
                        error!.tr,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    const Divider(),
                    Text(
                      'report_summary_sections'.tr,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final section in SummaryReportSettings.sections)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(section.tr),
                        value: selected.shows(section),
                        onChanged: saving
                            ? null
                            : (show) {
                                final hidden = {...selected.hidden};
                                if (show == true) {
                                  hidden.remove(section);
                                } else {
                                  hidden.add(section);
                                }
                                _change(
                                  SummaryReportSettings(
                                    hidden: hidden,
                                    autoPrintReports: selected.autoPrintReports,
                                    printerId: selected.printerId,
                                  ),
                                );
                              },
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: ready && !saving ? _save : null,
            child: Text('save'.tr),
          ),
        ],
      );
    },
  );
}
