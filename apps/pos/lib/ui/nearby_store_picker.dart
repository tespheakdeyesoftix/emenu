import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../core/store_discovery.dart';

class NearbyStorePicker extends StatefulWidget {
  const NearbyStorePicker({
    super.key,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
  });

  final NearbyStore? selected;
  final ValueChanged<NearbyStore?> onChanged;
  final bool enabled;

  @override
  State<NearbyStorePicker> createState() => _NearbyStorePickerState();
}

class _NearbyStorePickerState extends State<NearbyStorePicker> {
  List<NearbyStore>? stores;
  bool searching = false;

  Future<void> _find() async {
    if (widget.selected != null) widget.onChanged(null);
    setState(() => searching = true);
    List<NearbyStore> found;
    try {
      found = await StoreDiscovery.find();
    } on Exception {
      found = [];
    }
    if (!mounted) return;
    setState(() {
      stores = found;
      searching = false;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OutlinedButton.icon(
        onPressed: widget.enabled && !searching ? _find : null,
        icon: const Icon(Icons.wifi_find),
        label: Text('pairing_find_nearby'.tr),
      ),
      if (searching)
        const LinearProgressIndicator()
      else if (widget.selected case final selected?) ...[
        ListTile(
          leading: const Icon(Icons.check_circle_outline),
          title: Text(selected.name),
          subtitle: Text(selected.endpoint.uri.authority),
          trailing: IconButton(
            tooltip: 'clear'.tr,
            icon: const Icon(Icons.close),
            onPressed: widget.enabled ? () => widget.onChanged(null) : null,
          ),
        ),
        Text('pairing_nearby_scan'.tr),
      ] else if (stores case final found?)
        if (found.isEmpty)
          Text('pairing_no_nearby'.tr)
        else
          for (final store in found)
            ListTile(
              leading: const Icon(Icons.point_of_sale_outlined),
              title: Text(store.name),
              subtitle: Text(store.endpoint.uri.authority),
              onTap: widget.enabled ? () => widget.onChanged(store) : null,
            ),
    ],
  );
}
