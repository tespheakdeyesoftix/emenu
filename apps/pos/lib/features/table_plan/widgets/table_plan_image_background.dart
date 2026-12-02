import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../table_plan_controller.dart';
import '../table_plan_models.dart';

class TablePlanImageBackground extends StatefulWidget {
  const TablePlanImageBackground({
    super.key,
    required this.image,
    required this.groupId,
  });
  final TablePlanImage image;
  final String? groupId;
  @override
  State<TablePlanImageBackground> createState() =>
      _TablePlanImageBackgroundState();
}

class _TablePlanImageBackgroundState extends State<TablePlanImageBackground> {
  late Future<Uint8List> bytes;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(TablePlanImageBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image.id != widget.image.id ||
        oldWidget.groupId != widget.groupId) {
      load();
    }
  }

  void load() {
    bytes = widget.groupId != null && Get.isRegistered<TablePlanController>()
        ? Get.find<TablePlanController>().imageData(
            widget.groupId!,
            widget.image,
          )
        : Future.error(const FormatException('table_plan_image_load_error'));
  }

  Widget failure() => Center(
    child: TextButton.icon(
      icon: const Icon(Icons.refresh),
      label: Text('table_plan_image_load_error'.tr),
      onPressed: () => setState(load),
    ),
  );
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: bytes,
    builder: (context, snapshot) {
      if (snapshot.hasError) return failure();
      if (!snapshot.hasData) {
        return const Center(
          child: SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      }
      return Image.memory(
        snapshot.data!,
        fit: BoxFit.contain,
        gaplessPlayback: false,
        errorBuilder: (_, _, _) => failure(),
      );
    },
  );
}
