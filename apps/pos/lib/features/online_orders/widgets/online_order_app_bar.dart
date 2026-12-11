import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/seating_labels.dart';
import '../online_order_controller.dart';
import 'online_order_status.dart';

class OnlineOrderAppBar extends StatefulWidget {
  const OnlineOrderAppBar({
    super.key,
    required this.title,
    required this.compact,
    this.leading,
  });
  final Widget title;
  final Widget? leading;
  final bool compact;
  @override
  State<OnlineOrderAppBar> createState() => _OnlineOrderAppBarState();
}

class _OnlineOrderAppBarState extends State<OnlineOrderAppBar> {
  OnlineOrderController get controller => Get.find<OnlineOrderController>();
  late final input = TextEditingController(text: controller.tableFilter.value);
  bool searching = false;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final actionStyle = IconButton.styleFrom(
      minimumSize: const Size(40, 40),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: EdgeInsets.zero,
    );
    final searchBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide.none,
    );
    Widget search() => TextField(
      controller: input,
      autofocus: widget.compact,
      textInputAction: TextInputAction.search,
      style: Theme.of(context).textTheme.bodyMedium,
      onChanged: (text) => controller.tableFilter.value = text,
      decoration: InputDecoration(
        hintText: context.seatingText('online_search_table'),
        isDense: true,
        filled: true,
        fillColor: colors.onSurface.withValues(alpha: .055),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        prefixIcon: widget.compact
            ? IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => setState(() => searching = false),
                icon: const BackButtonIcon(),
              )
            : const Icon(Icons.search, size: 18),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 36,
          minHeight: 40,
        ),
        border: searchBorder,
        enabledBorder: searchBorder,
        focusedBorder: searchBorder.copyWith(
          borderSide: BorderSide(color: colors.primary),
        ),
        suffixIconConstraints: const BoxConstraints(maxWidth: 40),
        suffixIcon: ValueListenableBuilder(
          valueListenable: input,
          builder: (_, value, _) => value.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: 'history_clear_search'.tr,
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () {
                    input.clear();
                    controller.tableFilter.value = '';
                  },
                ),
        ),
      ),
    );
    return Row(
      key: const ValueKey('online-order-app-bar'),
      children: [
        ?widget.leading,
        if (widget.compact && searching)
          Expanded(child: search())
        else
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                widget.title,
                const SizedBox(height: 4),
                Obx(() {
                  final service = controller.service;
                  final offline = service.connectionUnavailable.value;
                  final live = service.live.value;
                  final style = Theme.of(context).textTheme.bodySmall
                      ?.copyWith(fontSize: 12, color: colors.onSurfaceVariant);
                  return Wrap(
                    spacing: 12,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        onlineDate(service.date.value),
                        style: style,
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            offline
                                ? Icons.cloud_off_outlined
                                : live
                                ? Icons.sensors
                                : Icons.sync,
                            size: 12,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              (offline
                                      ? 'offline'
                                      : live
                                      ? 'online_live'
                                      : 'online_polling')
                                  .tr,
                              style: style,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                }),
              ],
            ),
          ),
        if (!widget.compact) SizedBox(width: 320, child: search()),
        if (!widget.compact || searching) const SizedBox(width: 8),
        if (widget.compact && !searching)
          IconButton(
            style: actionStyle,
            tooltip: context.seatingText('online_search_table'),
            iconSize: 20,
            constraints: const BoxConstraints.tightFor(width: 40, height: 40),
            padding: EdgeInsets.zero,
            onPressed: () => setState(() => searching = true),
            icon: ValueListenableBuilder(
              valueListenable: input,
              builder: (_, value, _) => Badge(
                isLabelVisible: value.text.trim().isNotEmpty,
                child: const Icon(Icons.search),
              ),
            ),
          ),
        Obx(
          () => IconButton(
            style: actionStyle,
            tooltip: 'refresh'.tr,
            iconSize: 20,
            constraints: const BoxConstraints.tightFor(width: 40, height: 40),
            padding: EdgeInsets.zero,
            onPressed: controller.service.loading.value
                ? null
                : controller.service.refresh,
            icon: const Icon(Icons.refresh),
          ),
        ),
        const SizedBox(width: 4),
        Obx(
          () => SizedBox(
            width: widget.compact ? 88 : 112,
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                minimumSize: const Size(32, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: Colors.transparent,
              ),
              segments: [
                ButtonSegment(
                  value: false,
                  icon: const Icon(Icons.grid_view_outlined, size: 18),
                  tooltip: 'online_cards'.tr,
                ),
                ButtonSegment(
                  value: true,
                  icon: const Icon(Icons.table_rows_outlined, size: 18),
                  tooltip: 'online_table_view'.tr,
                ),
              ],
              selected: {controller.tableView.value},
              onSelectionChanged: (value) =>
                  controller.tableView.value = value.single,
            ),
          ),
        ),
      ],
    );
  }
}
