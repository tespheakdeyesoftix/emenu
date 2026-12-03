import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import '../../../shared/detail_dialog.dart';
import 'package:get/get.dart';

import '../../../shared/dialog_action_bar.dart';
import '../../printing/receipt_printer.dart';
import '../printer_discovery.dart';
import 'printer_test_button.dart';

class DiscoverPrinterDialogWidget extends StatefulWidget {
  const DiscoverPrinterDialogWidget({
    super.key,
    this.initial = const [],
    this.discovery,
  });
  final List<ReceiptPrinterSettings> initial;
  final PrinterDiscovery? discovery;
  @override
  State<DiscoverPrinterDialogWidget> createState() =>
      _DiscoverPrinterDialogState();
}

class _DiscoverPrinterDialogState extends State<DiscoverPrinterDialogWidget> {
  late final discovery = widget.discovery ?? PrinterDiscovery();
  final devices = <String, DiscoveredPrinter>{};
  late final selected = {
    for (final device in widget.initial) device.identity: device,
  };
  final host = TextEditingController();
  final port = TextEditingController(text: '9100');
  List<String> ranges = [];
  String? range, error;
  bool loading = true, scanning = false, probing = false;
  bool findingBluetooth = false;
  Set<String>? bluetoothIds;
  List<String> nearby = [];
  double progress = 0;

  @override
  void initState() {
    super.initState();
    for (final device in widget.initial) {
      devices[device.identity] = DiscoveredPrinter(
        device,
        'printer_saved_device'.tr,
      );
    }
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      bluetoothIds = null;
      error = null;
    });
    try {
      final installed = await discovery.installed();
      if (!mounted) return;
      setState(() {
        for (final device in installed) {
          final id = device.settings.identity;
          devices[id] = DiscoveredPrinter(
            selected[id] ?? devices[id]?.settings ?? device.settings,
            device.description,
          );
        }
      });
    } catch (_) {
      if (mounted) setState(() => error = 'printer_discovery_failed');
    }
    try {
      final available = await discovery.localRanges();
      if (!mounted) return;
      setState(() {
        ranges = available;
        range = ranges.firstOrNull;
      });
    } catch (_) {
      if (mounted) setState(() => error = 'printer_discovery_failed');
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> findBluetooth() async {
    setState(() {
      findingBluetooth = true;
      bluetoothIds = {};
      nearby = [];
      error = null;
    });
    try {
      final found = await discovery.bluetooth();
      if (!mounted) return;
      setState(() {
        nearby = found.nearby;
        for (final device in found.endpoints) {
          final id = device.settings.identity;
          devices[id] = DiscoveredPrinter(
            selected[id] ?? devices[id]?.settings ?? device.settings,
            device.description,
          );
          bluetoothIds!.add(id);
        }
      });
    } on PlatformException catch (failure) {
      if (mounted) {
        setState(() => error = const {
        'printer_bluetooth_permission', 'printer_bluetooth_off',
        'printer_bluetooth_unavailable',
      }.contains(failure.code) ? failure.code : 'printer_discovery_failed');
      }
    } catch (_) {
      if (mounted) setState(() => error = 'printer_discovery_failed');
    } finally {
      if (mounted) setState(() => findingBluetooth = false);
    }
  }

  Future<void> pairBluetooth() async {
    try {
      await discovery.openBluetoothSettings();
    } catch (_) {
      if (mounted) setState(() => error = 'printer_bluetooth_settings_failed');
    }
  }

  Future<void> scan() async {
    if (range == null || scanning) return;
    setState(() {
      scanning = true;
      bluetoothIds = null;
      progress = 0;
      error = null;
    });
    try {
      await discovery.scan(
        range!,
        (device) {
          if (mounted) {
            setState(() => devices[device.settings.identity] = device);
          }
        },
        (done, total) {
          if (mounted) setState(() => progress = done / total);
        },
      );
    } catch (_) {
      if (mounted) setState(() => error = 'printer_discovery_failed');
    } finally {
      if (mounted) setState(() => scanning = false);
    }
  }

  Future<void> addNetwork() async {
    final address = host.text.trim();
    final number = int.tryParse(port.text);
    if (address.isEmpty ||
        address.contains(RegExp(r'[\s/\\]')) ||
        number == null ||
        number < 1 ||
        number > 65535) {
      setState(() => error = 'printer_invalid_address');
      return;
    }
    // IPP and LPR are not raw ESC/POS transports; use an installed OS queue.
    if ([515, 631].contains(number)) {
      setState(() => error = 'printer_use_driver');
      return;
    }
    setState(() {
      probing = true;
      bluetoothIds = null;
      error = null;
    });
    final available = await discovery.probe(address, number);
    if (!mounted) return;
    setState(() {
      probing = false;
      if (!available) {
        error = 'printer_unreachable';
        return;
      }
      final settings = ReceiptPrinterSettings(
        name: '$address:$number',
        transport: 'network',
        host: address,
        port: number,
        escPos: true,
      );
      devices[settings.identity] = DiscoveredPrinter(settings, 'LAN · ESC/POS');
      selected[settings.identity] = settings;
    });
  }

  Future<void> options(DiscoveredPrinter device) async {
    final settings = selected[device.settings.identity] ?? device.settings;
    final updated = await showDialog<ReceiptPrinterSettings>(
      context: context,
      builder: (_) => _DeviceOptions(settings),
    );
    if (updated != null && mounted) {
      setState(() {
        devices[updated.identity] = DiscoveredPrinter(
          updated,
          device.description,
        );
        if (selected.containsKey(updated.identity)) {
          selected[updated.identity] = updated;
        }
      });
    }
  }

  @override
  void dispose() {
    discovery.cancel();
    host.dispose();
    port.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DetailDialog(
    title: 'printer_assign'.tr,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 860, maxHeight: 740),
      child: Column(
        children: [
          if (!usesFullScreenDetail(context)) Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'printer_assign'.tr,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text((defaultTargetPlatform == TargetPlatform.android
                    ? 'printer_discovery_hint_android' : 'printer_discovery_hint').tr),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: loading || scanning || findingBluetooth
                          ? null
                          : load,
                      icon: const Icon(Icons.usb),
                      label: Text((defaultTargetPlatform == TargetPlatform.android
                          ? 'refresh' : 'printer_refresh_devices').tr),
                    ),
                    if (discovery.supportsBluetooth)
                      OutlinedButton.icon(
                        onPressed:
                            loading || scanning || probing || findingBluetooth
                            ? null
                            : findBluetooth,
                        icon: const Icon(Icons.bluetooth_searching),
                        label: Text('printer_find_bluetooth'.tr),
                      ),
                    if (ranges.isNotEmpty)
                      DropdownButton<String>(
                        value: range,
                        items: [
                          for (final prefix in ranges)
                            DropdownMenuItem(
                              value: prefix,
                              child: Text('$prefix.0/24'),
                            ),
                        ],
                        onChanged: scanning
                            ? null
                            : (value) => setState(() => range = value),
                      ),
                    OutlinedButton.icon(
                      onPressed: scanning
                          ? discovery.cancel
                          : range == null || findingBluetooth
                          ? null
                          : scan,
                      icon: Icon(scanning ? Icons.stop : Icons.wifi_find),
                      label: Text(
                        (scanning
                                ? 'printer_stop_scan'
                                : 'printer_scan_network')
                            .tr,
                      ),
                    ),
                  ],
                ),
                if (loading || scanning || findingBluetooth)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: LinearProgressIndicator(
                      value: scanning ? progress : null,
                    ),
                  ),
                const SizedBox(height: 16),
                if (bluetoothIds == null) ...[
                  Text('printer_network_hint'.tr),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 230,
                        child: TextField(
                          controller: host,
                          decoration: InputDecoration(
                            labelText: 'printer_host'.tr,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 100,
                        child: TextField(
                          controller: port,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'printer_port'.tr,
                          ),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: probing || findingBluetooth
                            ? null
                            : addNetwork,
                        child: Text('printer_add_network'.tr),
                      ),
                    ],
                  ),
                ],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      error!.tr,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                if (bluetoothIds != null && !findingBluetooth) ...[
                  if (bluetoothIds!.isEmpty && error == null)
                    Text((defaultTargetPlatform == TargetPlatform.android
                        ? 'printer_no_bluetooth_android' : 'printer_no_bluetooth').tr),
                  for (final name in nearby)
                    ListTile(
                      leading: const Icon(Icons.bluetooth),
                      title: Text(name),
                      subtitle: Text('printer_bluetooth_needs_pairing'.tr),
                    ),
                  Text((defaultTargetPlatform == TargetPlatform.android
                      ? 'printer_bluetooth_pair_hint_android' : 'printer_bluetooth_pair_hint').tr),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: pairBluetooth,
                      icon: const Icon(Icons.bluetooth),
                      label: Text('printer_bluetooth_settings'.tr),
                    ),
                  ),
                ],
                if (bluetoothIds == null && !loading && devices.isEmpty)
                  Text('receipt_no_printers'.tr),
                for (final device in devices.values.where(
                  (d) => bluetoothIds?.contains(d.settings.identity) ?? true,
                ))
                  Card(
                    key: ValueKey(device.settings.identity),
                    child: Row(
                      children: [
                        Expanded(
                          child: CheckboxListTile(
                            value: selected.containsKey(
                              device.settings.identity,
                            ),
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(device.settings.name),
                            subtitle: Text(device.description),
                            onChanged: (value) => setState(() {
                              if (value == true) {
                                selected[device.settings.identity] =
                                    device.settings;
                              } else {
                                selected.remove(device.settings.identity);
                              }
                            }),
                          ),
                        ),
                        PrinterTestButton(
                          device: selected[device.settings.identity] ?? device.settings,
                        ),
                        IconButton(
                          tooltip: 'printer_options'.tr,
                          onPressed: () => options(device),
                          icon: const Icon(Icons.tune),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text('cancel'.tr),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: () =>
                      Navigator.pop(context, selected.values.toList()),
                  child: Text('${'save'.tr} (${selected.length})'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _DeviceOptions extends StatefulWidget {
  const _DeviceOptions(this.settings);
  final ReceiptPrinterSettings settings;
  @override
  State<_DeviceOptions> createState() => _DeviceOptionsState();
}

class _DeviceOptionsState extends State<_DeviceOptions> {
  late bool raw = widget.settings.raw;
  late final dpi = TextEditingController(text: '${widget.settings.dpi}');
  late final width = TextEditingController(
    text: '${widget.settings.widthDots}',
  );
  late final margin = TextEditingController(
    text: '${widget.settings.leftMarginDots}',
  );
  late int baud = widget.settings.baudRate;
  final form = GlobalKey<FormState>();
  @override
  void dispose() {
    dpi.dispose();
    width.dispose();
    margin.dispose();
    super.dispose();
  }

  Widget number(TextEditingController field, String label, int min, int max) =>
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextFormField(
          controller: field,
          decoration: InputDecoration(labelText: label.tr),
          keyboardType: TextInputType.number,
          validator: (value) {
            final n = int.tryParse(value ?? '');
            return n == null || n < min || n > max ? '$min–$max' : null;
          },
        ),
      );
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.settings.name),
    content: SizedBox(
      width: 400,
      child: Form(
        key: form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.settings.transport == 'windows')
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('receipt_escpos'.tr),
                  subtitle: Text(raw ? 'receipt_escpos_hint'.tr : 'printer_windows_drawer_hint'.tr),
                  value: raw,
                  onChanged: (value) => setState(() => raw = value),
                ),
              if (raw) ...[
                number(dpi, 'receipt_dpi', 72, 600),
                number(width, 'receipt_width_dots', 128, 2048),
                number(margin, 'receipt_margin_dots', 0, 512),
              ],
              if (widget.settings.transport == 'serial')
                DropdownButtonFormField<int>(
                  initialValue: baud,
                  decoration: const InputDecoration(labelText: 'Baud rate'),
                  items: [
                    for (final value in [9600, 19200, 38400, 57600, 115200])
                      DropdownMenuItem(value: value, child: Text('$value')),
                  ],
                  onChanged: (value) => baud = value!,
                ),
            ],
          ),
        ),
      ),
    ),
    actions: dialogActions([
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text('cancel'.tr),
      ),
      FilledButton(
        onPressed: () {
          if (!form.currentState!.validate()) return;
          final old = widget.settings;
          Navigator.pop(
            context,
            ReceiptPrinterSettings(
              name: old.name,
              alias: old.alias,
              transport: old.transport,
              host: old.host,
              port: old.port,
              baudRate: baud,
              escPos: raw,
              dpi: int.parse(dpi.text),
              widthDots: int.parse(width.text),
              leftMarginDots: int.parse(margin.text),
            ),
          );
        },
        child: Text('save'.tr),
      ),
    ]),
  );
}
