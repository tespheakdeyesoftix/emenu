import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/telegram_notifications.dart';
import '../../../core/telegram_receipts.dart';
import '../../../core/telegram_shift_reports.dart';
import '../../../shared/detail_dialog.dart';
import '../../../shared/dialog_action_bar.dart';
import '../../register/register_controller.dart';
import '../../shifts/summary_report_settings.dart';
import 'settings_row.dart';

class TelegramNotificationSetting extends StatelessWidget {
  const TelegramNotificationSetting({super.key, required this.register});

  final RegisterController register;

  @override
  Widget build(BuildContext context) => SettingsRow(
    icon: Icons.send_outlined,
    title: 'telegram_notification_settings'.tr,
    description: 'telegram_notification_hint'.tr,
    onTap: () {
      final setup = register.installation.value;
      final actor = register.operator.value;
      if (!register.canAccessSettings || setup == null || actor == null) return;
      final bottomSheet = usesFullScreenDetail(context);
      final dialog = _TelegramSettingsDialog(
        register: register,
        profileId: setup.profileId,
        businessId: setup.businessId,
        operatorId: actor.id,
        bottomSheet: bottomSheet,
      );
      if (bottomSheet) {
        showModalBottomSheet<void>(
          context: context,
          useRootNavigator: true,
          isScrollControlled: true,
          useSafeArea: true,
          isDismissible: false,
          enableDrag: false,
          builder: (context) => Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: FractionallySizedBox(heightFactor: .92, child: dialog),
          ),
        );
      } else {
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => dialog,
        );
      }
    },
  );
}

class _TelegramSettingsDialog extends StatefulWidget {
  const _TelegramSettingsDialog({
    required this.register,
    required this.profileId,
    required this.businessId,
    required this.operatorId,
    required this.bottomSheet,
  });

  final RegisterController register;
  final String profileId, businessId, operatorId;
  final bool bottomSheet;

  @override
  State<_TelegramSettingsDialog> createState() =>
      _TelegramSettingsDialogState();
}

class _TelegramSettingsDialogState extends State<_TelegramSettingsDialog> {
  TelegramCloseEvent? _selected;
  var _saleDelivery = const TelegramSaleDelivery();
  var _reports = <TelegramCloseEvent, TelegramReportDelivery>{};
  bool _loading = true, _saving = false;
  bool _sendingTest = false, _testSent = false;
  String? _error;

  List<TelegramCloseEvent> get _events {
    final register = widget.register;
    final setup = register.installation.value;
    if (!register.canAccessSettings ||
        register.operator.value?.id != widget.operatorId ||
        setup?.profileId != widget.profileId ||
        setup?.businessId != widget.businessId) {
      return const [];
    }
    return PosTelegramSettings.fromContext(register.snapshot.value?['context'])
        .events;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final saved = await widget.register.telegramNotifications.editorSettings(
        widget.profileId,
      );
      if (!mounted) return;
      setState(() {
        _saleDelivery = saved.saleDelivery;
        _reports = saved.reports;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'telegram_template_load_failed');
    }
  }

  Future<void> _save() async {
    final events = _events;
    final saleDelivery = events.contains(TelegramCloseEvent.sale)
        ? _saleDelivery
        : null;
    final reports = {
      for (final event in events)
        if (event != TelegramCloseEvent.sale) event: _reports[event]!,
    };
    if (reports.isEmpty && saleDelivery == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.register.telegramNotifications.saveSettings(
        widget.profileId,
        saleDelivery: saleDelivery,
        reports: reports,
      );
      if (!mounted) return;
      setState(() => _saving = false);
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'telegram_template_save_failed';
      });
    }
  }

  Future<void> _sendTest(TelegramCloseEvent event) async {
    if (_sendingTest || !_events.contains(event)) return;
    setState(() {
      _sendingTest = true;
      _testSent = false;
      _error = null;
    });
    try {
      await widget.register.sendTelegramTest(
        event,
        saleDelivery: _saleDelivery,
        reportDelivery: _reports[event] ?? const TelegramReportDelivery(),
      );
      if (mounted) setState(() => _testSent = true);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'telegram_test_failed');
    } finally {
      if (mounted) setState(() => _sendingTest = false);
    }
  }

  List<Widget> _reportFields(TelegramCloseEvent event, bool canEdit) {
    final report = _reports[event]!;
    void change(TelegramReportDelivery value) => setState(() {
      _reports[event] = value;
      _error = null;
      _testSent = false;
    });
    return [
      DropdownButtonFormField<TelegramReportFormat>(
        key: ValueKey(event),
        initialValue: report.format,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: 'telegram_delivery_format'.tr,
          border: const OutlineInputBorder(),
        ),
        items: [
          for (final format in TelegramReportFormat.values)
            DropdownMenuItem(
              value: format,
              child: Text(
                'telegram_format_${format.name}'.tr,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: canEdit
            ? (format) {
                if (format != null) {
                  change(report.copyWith(format: format));
                }
              }
            : null,
      ),
      DropdownButtonFormField<TelegramReportLanguage>(
        key: ValueKey((event, 'language')),
        initialValue: report.language,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: 'telegram_send_language'.tr,
          border: const OutlineInputBorder(),
        ),
        items: [
          for (final language in TelegramReportLanguage.values)
            DropdownMenuItem(
              value: language,
              child: Text('telegram_report_language_${language.name}'.tr),
            ),
        ],
        onChanged: canEdit
            ? (language) {
                if (language != null) {
                  change(report.copyWith(language: language));
                }
              }
            : null,
      ),
      Text('report_summary_sections'.tr),
      for (final section in SummaryReportSettings.sections)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          title: Text(section.tr),
          value: !report.hidden.contains(section),
          onChanged: canEdit
              ? (show) {
                  change(
                    report.copyWith(
                      hidden: show == true
                          ? ({...report.hidden}..remove(section))
                          : {...report.hidden, section},
                    ),
                  );
                }
              : null,
        ),
    ];
  }

  void _changeDelivery(TelegramSaleFormat format, String templateKey) {
    setState(() {
      _saleDelivery = TelegramSaleDelivery(
        format: format,
        templateKey: templateKey,
      );
      _error = null;
      _testSent = false;
    });
  }

  List<Widget> _deliveryFields(bool canEdit) {
    final templates = TelegramSaleDelivery.receiptTemplates(
      widget.register.config,
    );
    final templateKey = templates.containsKey(_saleDelivery.templateKey)
        ? _saleDelivery.templateKey
        : '';
    return [
      DropdownButtonFormField<TelegramSaleFormat>(
        initialValue: _saleDelivery.format,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: 'telegram_delivery_format'.tr,
          border: const OutlineInputBorder(),
        ),
        items: [
          for (final format in TelegramSaleFormat.values)
            DropdownMenuItem(
              value: format,
              child: Text(
                'telegram_format_${format.name}'.tr,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: canEdit
            ? (format) {
                if (format != null) _changeDelivery(format, templateKey);
              }
            : null,
      ),
      DropdownButtonFormField<String>(
        key: ValueKey(templateKey),
        initialValue: templateKey,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: 'receipt_template_name'.tr,
          border: const OutlineInputBorder(),
        ),
        items: [
          for (final entry in templates.entries)
            DropdownMenuItem(
              value: entry.key,
              child: Text(
                entry.value.templateName.isEmpty
                    ? 'receipt_default'.tr
                    : entry.value.templateName,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: canEdit
            ? (key) {
                if (key != null) _changeDelivery(_saleDelivery.format, key);
              }
            : null,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final events = _events;
    final event = events.contains(_selected) ? _selected : events.firstOrNull;
    final canEdit = !_loading && !_saving && !_sendingTest && event != null;
    final title = 'telegram_notification_settings'.tr;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (events.isEmpty)
          Text('telegram_template_unavailable'.tr)
        else if (_loading && _error == null)
          const Center(child: CircularProgressIndicator())
        else if (!_loading && event != null) ...[
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final option in events)
                ChoiceChip(
                  label: Text(option.label.tr),
                  selected: option == event,
                  onSelected: !canEdit
                      ? null
                      : (_) => setState(() {
                          _selected = option;
                          _error = null;
                          _testSent = false;
                        }),
                ),
            ],
          ),
          if (event == TelegramCloseEvent.sale) ..._deliveryFields(canEdit),
          if (event != TelegramCloseEvent.sale)
            ..._reportFields(event, canEdit),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.send_outlined),
              label: Text(
                (_sendingTest ? 'telegram_test_sending' : 'telegram_send_test')
                    .tr,
              ),
              onPressed: canEdit ? () => _sendTest(event) : null,
            ),
          ),
          if (_testSent)
            Semantics(liveRegion: true, child: Text('telegram_test_sent'.tr)),
        ],
        if (_error case final error?)
          Semantics(
            liveRegion: true,
            child: Text(
              error.tr,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    );
    final actions = [
      TextButton(
        onPressed: _saving ? null : () => Navigator.of(context).pop(),
        child: Text('cancel'.tr),
      ),
      FilledButton(onPressed: canEdit ? _save : null, child: Text('save'.tr)),
    ];
    return PopScope(
      canPop: !_saving,
      child: widget.bottomSheet
          ? SafeArea(
              top: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 16,
                        children: [
                          Text(
                            title,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          content,
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: DialogActionBar(children: actions),
                  ),
                ],
              ),
            )
          : AlertDialog(
              title: Text(title),
              constraints: const BoxConstraints.tightFor(width: 680),
              scrollable: true,
              content: content,
              actions: dialogActions(actions),
            ),
    );
  });
}
