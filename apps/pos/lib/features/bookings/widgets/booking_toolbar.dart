import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/forms/search_input_field.dart';
import '../booking_controller.dart';

class BookingToolbar extends StatelessWidget {
  const BookingToolbar({
    super.key,
    required this.controller,
    required this.compact,
    required this.searchOpen,
    required this.onSearchToggle,
  });

  final BookingController controller;
  final bool compact, searchOpen;
  final VoidCallback onSearchToggle;

  @override
  Widget build(BuildContext context) {
    final search = SearchInputField(
      controller: controller.searchInput,
      hintText: 'bk_search'.tr,
      autofocus: compact && searchOpen,
      onChanged: controller.search,
      onSubmitted: controller.submitSearch,
      onClear: () {
        controller.searchInput.clear();
        controller.submitSearch('');
      },
    );
    return Row(
      mainAxisSize: compact && !searchOpen
          ? MainAxisSize.min
          : MainAxisSize.max,
      mainAxisAlignment: MainAxisAlignment.end,
      spacing: compact ? 2 : 8,
      children: [
        if (compact && !searchOpen)
          IconButton(
            tooltip: 'bk_search'.tr,
            onPressed: onSearchToggle,
            icon: ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller.searchInput,
              builder: (_, value, _) => Badge(
                isLabelVisible: value.text.trim().isNotEmpty,
                child: const Icon(Icons.search),
              ),
            ),
          )
        else if (compact) ...[
          IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: onSearchToggle,
            icon: const BackButtonIcon(),
          ),
          Expanded(child: search),
        ] else
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: search,
            ),
          ),
        if (!compact) ...[
          Obx(
            () => SegmentedButton<bool>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                minimumSize: const Size(40, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                visualDensity: VisualDensity.compact,
              ),
              segments: [
                ButtonSegment(
                  value: false,
                  icon: const Icon(Icons.view_list_outlined),
                  tooltip: 'bk_list_view'.tr,
                ),
                ButtonSegment(
                  value: true,
                  icon: const Icon(Icons.grid_view_outlined),
                  tooltip: 'bk_card_view'.tr,
                ),
              ],
              selected: {controller.cards.value},
              onSelectionChanged: (selection) =>
                  controller.cards.value = selection.single,
            ),
          ),
          IconButton(
            tooltip: 'refresh'.tr,
            onPressed: controller.reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ],
    );
  }
}
