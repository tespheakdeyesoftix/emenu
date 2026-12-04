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
      final dialog = _TelegramTemplatesDialog(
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

class _TelegramTemplatesDialog extends StatefulWidget {
  const _TelegramTemplatesDialog({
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
  State<_TelegramTemplatesDialog> createState() =>
      _TelegramTemplatesDialogState();
}

class _TelegramTemplatesDialogState extends State<_TelegramTemplatesDialog> {
  final _saleEditor = TextEditingController();
  final _focus = FocusNode();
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

  @override
  void dispose() {
    _saleEditor.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final saved = await widget.register.telegramNotifications.editorSettings(
        widget.profileId,
      );
      if (!mounted) return;
      _saleEditor.text = saved.templates[TelegramCloseEvent.sale]!;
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
    final edited = <TelegramCloseEvent, String>{};
    final events = _events;
    final saleDelivery = events.contains(TelegramCloseEvent.sale)
        ? _saleDelivery
        : null;
    final reports = {
      for (final event in events)
        if (event != TelegramCloseEvent.sale) event: _reports[event]!,
    };
    if (saleDelivery?.format == TelegramSaleFormat.text) {
      final text = _saleEditor.text.trim();
      try {
        TelegramMessageTemplate.validate(TelegramCloseEvent.sale, text);
      } on FormatException catch (error) {
        setState(() {
          _selected = TelegramCloseEvent.sale;
          _error = error.message;
        });
        return;
      }
      edited[TelegramCloseEvent.sale] = text;
    }
    if (reports.isEmpty && saleDelivery == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.register.telegramNotifications.saveTemplates(
        widget.profileId,
        edited,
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
    final template = event == TelegramCloseEvent.sale
        ? _saleEditor.text.trim()
        : '';
    _focus.unfocus();
    setState(() {
      _sendingTest = true;
      _testSent = false;
      _error = null;
    });
    try {
      await widget.register.sendTelegramTest(
        event,
        template,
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
                  change(
                    TelegramReportDelivery(
                      format: format,
                      hidden: report.hidden,
                    ),
                  );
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
                    TelegramReportDelivery(
                      format: report.format,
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

  void _clearFeedback() {
    if (_error == null && !_testSent) return;
    setState(() {
      _error = null;
      _testSent = false;
    });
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
      if (_saleDelivery.format != TelegramSaleFormat.text)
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

  void _insert(String text, {int? caret}) {
    final editor = _saleEditor;
    final selection = editor.selection;
    final start = selection.isValid ? selection.start : editor.text.length;
    final end = selection.isValid ? selection.end : start;
    editor.value = TextEditingValue(
      text: editor.text.replaceRange(start, end, text),
      selection: TextSelection.collapsed(
        offset: start + (caret ?? text.length),
      ),
    );
    _focus.requestFocus();
    _clearFeedback();
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final events = _events;
    final event = events.contains(_selected) ? _selected : events.firstOrNull;
    final canEdit = !_loading && !_saving && !_sendingTest && event != null;
    final showText =
        event == TelegramCloseEvent.sale &&
        _saleDelivery.format == TelegramSaleFormat.text;
    final fence = TelegramMessageTemplate.fence;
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
          if (showText) ...[
            Text('telegram_template_help'.tr),
            TextField(
              controller: _saleEditor,
              focusNode: _focus,
              enabled: canEdit,
              minLines: 8,
              maxLines: 12,
              maxLength: TelegramMessageTemplate.maxLength,
              style: const TextStyle(fontFamily: 'monospace'),
              keyboardType: TextInputType.multiline,
              decoration: InputDecoration(
                labelText: 'telegram_message_template'.tr,
                border: const OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
              onChanged: (_) => _clearFeedback(),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                icon: const Icon(Icons.code),
                label: Text('telegram_insert_code_block'.tr),
                onPressed: canEdit
                    ? () => _insert(
                        '\n$fence\n\n$fence\n',
                        caret: fence.length + 2,
                      )
                    : null,
              ),
            ),
            Text('telegram_template_fields'.tr),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final field in TelegramCloseEvent.sale.fields)
                  ActionChip(
                    label: Text('{{$field}}'),
                    onPressed: canEdit ? () => _insert('{{$field}}') : null,
                  ),
              ],
            ),
          ],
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
