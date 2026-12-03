import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/detail_dialog.dart';
import '../customer_display.dart';
import '../customer_display_controller.dart';
import '../customer_display_settings_controller.dart';
import '../customer_display_service.dart';
import 'customer_display_appearance_editor.dart';

class CustomerDisplaySetting extends StatefulWidget {
  const CustomerDisplaySetting({super.key});
  @override
  State<CustomerDisplaySetting> createState() => _CustomerDisplaySettingState();
}

class _CustomerDisplaySettingState extends State<CustomerDisplaySetting> {
  late final String tag = UniqueKey().toString();
  late final controller = Get.put(
    CustomerDisplaySettingsController(Get.find<CustomerDisplayService>()),
    tag: tag,
  );
  @override
  void initState() {
    super.initState();
    controller;
  }

  @override
  void dispose() {
    Get.delete<CustomerDisplaySettingsController>(tag: tag);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final c = controller;
    final draft = c.draft.value;
    final busy = c.loading.value || c.saving.value || c.uploading.value;
    return PopScope(
      canPop: !c.saving.value && !c.uploading.value,
      child: ResponsiveFormDialog(
        title: Text('cd_title'.tr),
        scrollable: true,
        content: SizedBox(
          width: 660,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text('cd_settings_hint'.tr),
              if (busy) const LinearProgressIndicator(),
              if (c.error.value != null)
                Material(
                  color: Theme.of(context).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(c.error.value!.tr),
                  ),
                ),
              _status(),
              Card.outlined(
                child: ExpansionTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: Text('cd_appearance'.tr),
                  childrenPadding: const EdgeInsets.all(12),
                  children: [
                    CustomerDisplayAppearanceEditor(
                      controller: c,
                      previewBase: Map<String, dynamic>.from(
                        Get.find<CustomerDisplayController>().snapshot,
                      ),
                      onFullScreenPreview: _preview,
                    ),
                  ],
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('cd_enabled'.tr),
                value: draft.enabled,
                onChanged: busy ? null : (v) => c.change('enabled', v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('cd_auto_launch'.tr),
                subtitle: Text('cd_auto_launch_hint'.tr),
                value: draft.autoLaunch,
                onChanged: busy ? null : (v) => c.change('auto_launch', v),
              ),
              const Divider(),
              _heading('cd_promotions', Icons.collections_outlined),
              _select('cd_media_mode', draft.promotionMode, {
                'image': 'cd_single_image',
                'slideshow': 'cd_slideshow',
                'video': 'cd_video',
              }, busy ? null : (v) => c.change('promotion_mode', v)),
              Text(
                'cd_upload_hint'.tr,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              for (final (i, item) in draft.media.indexed)
                Card.outlined(
                  child: ListTile(
                    leading: Icon(
                      item['type'] == 'video'
                          ? Icons.movie_outlined
                          : Icons.image_outlined,
                    ),
                    title: Text(
                      Uri.tryParse(item['url'] as String)
                              ?.pathSegments
                              .lastOrNull ??
                          item['url'] as String,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'cd_move_up'.tr,
                          onPressed: busy || i == 0
                              ? null
                              : () => c.move(i, -1),
                          icon: const Icon(Icons.arrow_upward, size: 18),
                        ),
                        IconButton(
                          tooltip: 'cd_move_down'.tr,
                          onPressed: busy || i == draft.media.length - 1
                              ? null
                              : () => c.move(i, 1),
                          icon: const Icon(Icons.arrow_downward, size: 18),
                        ),
                        IconButton(
                          tooltip: 'delete'.tr,
                          onPressed: busy ? null : () => c.remove(i),
                          icon: const Icon(Icons.close, size: 18),
                        ),
                      ],
                    ),
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: busy || draft.media.length >= 10
                        ? null
                        : () => c.pick(),
                    icon: const Icon(Icons.upload_file),
                    label: Text('cd_upload'.tr),
                  ),
                  OutlinedButton.icon(
                    onPressed: busy || draft.media.length >= 10
                        ? null
                        : () => _url(),
                    icon: const Icon(Icons.link),
                    label: Text('cd_add_url'.tr),
                  ),
                ],
              ),
              _select('cd_image_fit', draft.imageFit, {
                'cover': 'cd_cover',
                'contain': 'cd_contain',
              }, busy ? null : (v) => c.change('image_fit', v)),
              if (draft.promotionMode == 'slideshow')
                _select(
                  'cd_slide_interval',
                  '${draft.slideSeconds}',
                  {
                    for (final n in {
                      draft.slideSeconds,
                      3,
                      5,
                      8,
                      10,
                      15,
                      30,
                      60,
                    }.toList()..sort())
                      '$n': '$n s',
                  },
                  busy ? null : (v) => c.change('slide_seconds', int.parse(v)),
                ),
              const Divider(),
              _heading('cd_orders', Icons.receipt_long_outlined),
              _select('cd_layout', draft.layout, {
                'automatic': 'cd_automatic',
                'orders_only': 'cd_orders_only',
              }, busy ? null : (v) => c.change('layout', v)),
              _select('language', draft.language, {
                'follow_pos': 'cd_follow_pos',
                'km': 'ខ្មែរ',
                'en': 'English',
              }, busy ? null : (v) => c.change('language', v)),
              const Divider(),
              _heading('cd_bank_qr', Icons.qr_code_2),
              Text('cd_qr_hint'.tr),
              if (c.banks.isEmpty) Text('cd_no_banks'.tr),
              for (final bank in c.banks)
                Card.outlined(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bank['name'] as String,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          draft.bankQr[bank['id']] ?? 'cd_no_qr'.tr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton.icon(
                              onPressed: busy
                                  ? null
                                  : () => c.pick(bank: bank['id'] as String),
                              icon: const Icon(Icons.upload),
                              label: Text('cd_upload'.tr),
                            ),
                            TextButton.icon(
                              onPressed: busy
                                  ? null
                                  : () => _url(bank: bank['id'] as String),
                              icon: const Icon(Icons.link),
                              label: Text('cd_add_url'.tr),
                            ),
                            if (draft.bankQr.containsKey(bank['id']))
                              IconButton(
                                tooltip: 'delete'.tr,
                                onPressed: busy
                                    ? null
                                    : () => c.change(
                                        'bank_qr',
                                        {...draft.bankQr}..remove(bank['id']),
                                      ),
                                icon: const Icon(Icons.close),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              const Divider(),
              _heading('cd_success', Icons.check_circle_outline),
              _select(
                'cd_success_timeout',
                '${draft.successSeconds}',
                {'5': '5 s', '6': '6 s', '7': '7 s'},
                busy ? null : (v) => c.change('success_seconds', int.parse(v)),
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : _preview,
                icon: const Icon(Icons.visibility_outlined),
                label: Text('cd_preview_modes'.tr),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: Text('cancel'.tr),
          ),
          if (c.version == null || c.error.value != null)
            TextButton(
              onPressed: busy ? null : c.load,
              child: Text('retry'.tr),
            ),
          FilledButton(
            onPressed: busy || c.version == null || !c.current
                ? null
                : () async {
                    if (await c.save() && context.mounted) {
                      Navigator.pop(context);
                    }
                  },
            child: Text('save'.tr),
          ),
        ],
      ),
    );
  });
  Widget _heading(String label, IconData icon) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      children: [
        Icon(icon, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Text(label.tr, style: Theme.of(context).textTheme.titleMedium),
        ),
      ],
    ),
  );
  Widget _select(
    String label,
    String value,
    Map<String, String> choices,
    ValueChanged<String>? changed,
  ) => DropdownButtonFormField<String>(
    key: ValueKey('$label|$value'),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label.tr),
    items: [
      for (final entry in choices.entries)
        DropdownMenuItem(value: entry.key, child: Text(entry.value.tr)),
    ],
    onChanged: changed == null
        ? null
        : (v) {
            if (v != null) changed(v);
          },
  );
  Widget _status() {
    final display = Get.find<CustomerDisplayController>();
    return Obx(
      () => Card.filled(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                display.active.value
                    ? 'cd_connected'.tr
                    : display.screens.isEmpty
                    ? 'cd_no_screen'.tr
                    : 'cd_screen_ready'.tr,
              ),
              for (final screen in display.screens)
                Text(
                  '${screen.name} · ${screen.width} × ${screen.height}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: display.opening.value
                        ? null
                        : () => display.launch(context),
                    icon: const Icon(Icons.connected_tv),
                    label: Text('cd_launch'.tr),
                  ),
                  if (display.active.value)
                    TextButton(
                      onPressed: () => display.close(),
                      child: Text('cd_close'.tr),
                    ),
                  IconButton(
                    onPressed: () {
                      display.service.retryMedia();
                      display.refreshScreens();
                    },
                    icon: const Icon(Icons.refresh),
                    tooltip: 'refresh'.tr,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _url({String? bank}) async {
    final saved = bank == null ? null : controller.draft.value.bankQr[bank];
    final url = TextEditingController(
      text: saved == null
          ? ''
          : controller.service.register.api.origin.resolve(saved).toString(),
    );
    var type = 'image';
    try {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setState) => AlertDialog(
            title: Text('cd_add_url'.tr),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 16,
                children: [
                  TextField(
                    controller: url,
                    keyboardType: TextInputType.url,
                    maxLength: 2048,
                    decoration: const InputDecoration(
                      labelText: 'URL',
                      hintText: 'https://…',
                    ),
                  ),
                  if (bank == null)
                    _select('cd_media_mode', type, {
                      'image': 'cd_single_image',
                      'video': 'cd_video',
                    }, (v) => setState(() => type = v)),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('cancel'.tr),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text('add'.tr),
              ),
            ],
          ),
        ),
      );
      if (accepted == true && mounted) {
        controller.addUrl(url.text, type, bank: bank);
      }
    } finally {
      url.dispose();
    }
  }

  Future<void> _preview() async {
    final display = Get.find<CustomerDisplayController>();
    await showDialog<void>(
      context: context,
      builder: (ctx) => Obx(
        () => Dialog.fullscreen(
          child: Scaffold(
            appBar: AppBar(title: Text('cd_preview'.tr)),
            body: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final entry in {
                        'idle': 'cd_idle',
                        'order': 'cd_orders',
                        'payment': 'cd_bank_qr',
                        'success': 'cd_success',
                      }.entries)
                        ChoiceChip(
                          label: Text(entry.value.tr),
                          selected: controller.previewMode.value == entry.key,
                          onSelected: (_) =>
                              controller.previewMode.value = entry.key,
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: CustomerDisplayView(
                    data: controller.previewData(
                      Map<String, dynamic>.from(display.snapshot),
                    ),
                    preview: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
