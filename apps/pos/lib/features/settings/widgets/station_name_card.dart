import 'package:flutter/material.dart';
import 'package:get/get.dart' show Trans;

import '../../../core/register_database.dart';

class StationNameCard extends StatefulWidget {
  const StationNameCard({super.key, required this.database});
  final RegisterDatabase database;

  @override
  State<StationNameCard> createState() => _StationNameCardState();
}

class _StationNameCardState extends State<StationNameCard> {
  late Future<String> current = widget.database.stationName();

  Future<void> changeName(String initial) async {
    var name = initial;
    var saving = false;
    String? error;
    final saved = await showDialog<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (_, refresh) {
          Future<void> save() async {
            if (saving || !RegisterDatabase.validStationName(name.trim()))
              return;
            refresh(() => saving = true);
            try {
              await widget.database.saveStationName(name);
              if (dialog.mounted) Navigator.pop(dialog, name.trim());
            } catch (_) {
              if (dialog.mounted)
                refresh(() {
                  saving = false;
                  error = 'station_save_failed'.tr;
                });
            }
          }

          return AlertDialog(
            title: Text('change_device_name'.tr),
            content: TextFormField(
              autofocus: true,
              enabled: !saving,
              initialValue: initial,
              maxLength: 80,
              decoration: InputDecoration(
                labelText: 'pos_station_name'.tr,
                errorText: error,
              ),
              onChanged: (value) => refresh(() {
                name = value;
                error = null;
              }),
              onFieldSubmitted: (_) => save(),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialog),
                child: Text('cancel'.tr),
              ),
              FilledButton(
                onPressed:
                    saving || !RegisterDatabase.validStationName(name.trim())
                    ? null
                    : save,
                child: Text('save'.tr),
              ),
            ],
          );
        },
      ),
    );
    if (mounted && saved != null) {
      setState(() {
        current = Future.value(saved);
      });
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: current,
    builder: (_, result) => Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 24,
          vertical: 12,
        ),
        leading: const Icon(Icons.computer_outlined, size: 32),
        title: Text(
          'change_device_name'.tr,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (result.hasData)
              Text(
                result.requireData,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            Text(
              result.hasError
                  ? 'station_load_failed'.tr
                  : 'station_name_hint'.tr,
            ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: result.hasError
            ? () => setState(() {
                current = widget.database.stationName();
              })
            : result.hasData
            ? () => changeName(result.requireData)
            : null,
      ),
    ),
  );
}
