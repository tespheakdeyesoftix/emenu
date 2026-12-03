import 'package:flutter/material.dart';
import 'package:get/get.dart' show Trans;

import '../../../shared/dialog_action_bar.dart';
import '../../../core/register_database.dart';
import 'settings_row.dart';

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
            if (saving || !RegisterDatabase.validStationName(name.trim())) {
              return;
            }
            refresh(() => saving = true);
            try {
              await widget.database.saveStationName(name);
              if (dialog.mounted) Navigator.pop(dialog, name.trim());
            } catch (_) {
              if (dialog.mounted) {
                refresh(() {
                  saving = false;
                  error = 'station_save_failed'.tr;
                });
              }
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
                helperText: 'station_name_hint'.tr,
                helperMaxLines: 3,
                errorText: error,
              ),
              onChanged: (value) => refresh(() {
                name = value;
                error = null;
              }),
              onFieldSubmitted: (_) => save(),
            ),
            actions: dialogActions([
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
            ]),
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
    builder: (_, result) => SettingsRow(
      icon: Icons.computer_outlined,
      title: 'change_device_name'.tr,
      description: result.hasError
          ? 'station_load_failed'.tr
          : result.data ?? 'station_name_hint'.tr,
      onTap: result.hasError
          ? () => setState(() {
              current = widget.database.stationName();
            })
          : result.hasData
          ? () => changeName(result.requireData)
          : null,
    ),
  );
}
