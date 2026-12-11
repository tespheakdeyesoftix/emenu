import 'package:collection/collection.dart' show mergeSort;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:get/get.dart';

import '../../sale_controller.dart';
import '../../table/widgets/table_status_label.dart' show tableStatusColor;
import '../../../../core/pos_api.dart' show Json;
import '../../../../core/pricing.dart' show defaultTaxRule;
import '../../../../shared/app_theme.dart';
import '../../../../shared/cart_colors.dart';
import '../cart_line.dart';
import '../sale_service.dart' show HeldBillMethods;
import 'cart_footer.dart';
import 'cart_header.dart';
import 'cart_item_actions.dart';
import 'cart_item_row.dart';
import 'cart_summary.dart';
import 'desktop_sale_action_widget.dart';
import '../../../../shared/empty_state_widget.dart';

class SaleCart extends GetView<SaleController> {
  const SaleCart({
    super.key,
    this.scrollController,
    this.sheetHeader,
    this.onOrderFinished,
    this.onNewOrderStarted,
    this.onAddProducts,
    this.alwaysPinFooter = false,
  });

  final ScrollController? scrollController;
  final Widget? sheetHeader;
  final VoidCallback? onOrderFinished;
  final VoidCallback? onNewOrderStarted;
  final VoidCallback? onAddProducts;
  final bool alwaysPinFooter;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, layout) => Obx(() {
      final service = controller.service;
      final colors = Theme.of(context).colorScheme;
      final summary = service.cartPreview;
      final needsDiscountReview = service.needsDiscountReview;
      final note = service.saleNote.value?.trim() ?? '';
      final groups = <String, List<CartLine>>{};
      for (final line in [...service.cart, ...service.visibleDeletedItems]) {
        (groups[line.session] ??= []).add(line);
      }
      final sessions = [
        for (final group in groups.entries)
          (
            id: group.key,
            lines: group.value,
            orderedAt: group.value
                .map((line) => line.order['ordered_at'])
                .whereType<String>()
                .map(DateTime.tryParse)
                .whereType<DateTime>()
                .firstOrNull,
          ),
      ];
      mergeSort(
        sessions,
        compare: (a, b) {
          if (a.id == 'current') return b.id == 'current' ? 0 : -1;
          if (b.id == 'current') return 1;
          final aTime = a.orderedAt;
          final bTime = b.orderedAt;
          if (aTime == null) return bTime == null ? 0 : 1;
          return bTime?.compareTo(aTime) ?? -1;
        },
      );
      final selected = controller.selectedLine.value;
      final compact =
          layout.maxHeight < 520 ||
          MediaQuery.textScalerOf(context).scale(14) > 18;
      final smallScreen = MediaQuery.sizeOf(context).width < 800;
      final inSheet = sheetHeader != null;
      final scrollFooter =
          !alwaysPinFooter &&
          inSheet &&
          layout.maxHeight <
              340 *
                  (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1, 2);
      final footer = CartFooter(
        previewTotal: summary.totals.total,
        onOrderFinished: onOrderFinished,
        billActions: inSheet
            ? DesktopSaleActionWidget(
                iconOnly: true,
                onOrderFinished: onOrderFinished,
                onNewOrderStarted: onNewOrderStarted,
              )
            : null,
      );
      final cartGroups = [
        for (final group in sessions)
          _CartGroup(
            key: ValueKey((service.billGeneration, group.id)),
            lines: group.lines,
            orderedAt: group.orderedAt,
            selected: group.lines.contains(selected) ? selected : null,
            controller: controller,
            asSliver: inSheet,
          ),
      ];
      final addProductsAction =
          smallScreen &&
              (onAddProducts ?? onNewOrderStarted) != null &&
              service.cart.isNotEmpty
          ? Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onAddProducts ?? onNewOrderStarted,
                  icon: const Icon(Icons.add),
                  label: Text('cart_add_products'.tr),
                ),
              ),
            )
          : null;
      final items = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (compact || sheetHeader != null)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: CartHeader(),
            ),
          if (sessions.isEmpty)
            EmptyStateWidget(
              icon: Icons.shopping_bag_outlined,
              title: 'cart_empty'.tr,
              description: 'cart_empty_detail'.tr,
              action:
                  !smallScreen || (onAddProducts ?? onNewOrderStarted) == null
                  ? null
                  : TextButton.icon(
                      onPressed: onAddProducts ?? onNewOrderStarted,
                      icon: const Icon(Icons.add),
                      label: Text('cart_add_products'.tr),
                    ),
            ),
          if (!inSheet) ...cartGroups,
          if (!inSheet && addProductsAction != null) addProductsAction!,
        ],
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (!compact && sheetHeader == null) const CartHeader(),
          Expanded(
            child: CustomScrollView(
              controller: scrollController,
              physics: inSheet ? const AlwaysScrollableScrollPhysics() : null,
              slivers: [
                if (sheetHeader != null)
                  PinnedHeaderSliver(
                    child: Material(
                      color: Theme.of(context).colorScheme.surface,
                      child: sheetHeader,
                    ),
                  ),
                if (inSheet) ...[
                  SliverToBoxAdapter(child: items),
                  ...cartGroups,
                  if (addProductsAction != null)
                    SliverToBoxAdapter(child: addProductsAction),
                  if (smallScreen && service.cart.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: CartSummary(
                          amounts: summary.totals,
                          billDiscount: service.billDiscount,
                          billDiscountAmount: summary.billDiscount,
                          taxRule: defaultTaxRule(service.quoteConfig),
                          currency: service.currency,
                          needsDiscountReview: needsDiscountReview,
                        ),
                      ),
                    ),
                ],
                SliverLayoutBuilder(
                  builder: (context, constraints) => SliverToBoxAdapter(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight:
                            (constraints.viewportMainAxisExtent -
                                    constraints.precedingScrollExtent)
                                .clamp(0.0, double.infinity),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisAlignment: inSheet
                            ? MainAxisAlignment.end
                            : MainAxisAlignment.spaceBetween,
                        children: [
                          if (!inSheet) items,
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 6,
                            children: [
                              if (note.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  child: Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: '${'sale_summary_note'.tr}: ',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        TextSpan(text: note),
                                      ],
                                    ),
                                  ),
                                ),
                              if (!inSheet && service.cart.isNotEmpty)
                                CartSummary(
                                  amounts: summary.totals,
                                  billDiscount: service.billDiscount,
                                  billDiscountAmount: summary.billDiscount,
                                  taxRule: defaultTaxRule(service.quoteConfig),
                                  currency: service.currency,
                                  needsDiscountReview: needsDiscountReview,
                                ),
                              if (inSheet && needsDiscountReview)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  child: Text(
                                    'cart_tax_discount_review'.tr,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(color: colors.error),
                                  ),
                                ),
                              if (scrollFooter) footer,
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!scrollFooter) footer,
        ],
      );
    }),
  );
}

class _CartGroup extends StatefulWidget {
  const _CartGroup({
    super.key,
    required this.lines,
    required this.orderedAt,
    required this.selected,
    required this.controller,
    required this.asSliver,
  });

  final List<CartLine> lines;
  final DateTime? orderedAt;
  final CartLine? selected;
  final SaleController controller;
  final bool asSliver;

  @override
  State<_CartGroup> createState() => _CartGroupState();
}

class _CartGroupState extends State<_CartGroup> {
  bool expanded = true;

  @override
  void didUpdateWidget(_CartGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != null &&
        !identical(widget.selected, oldWidget.selected)) {
      expanded = true;
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final controller = widget.controller;
    final service = controller.service;
    final editable = service.cartEditable;
    final first = widget.lines.first;
    final orderedAt = widget.orderedAt;
    final submitted = first.submitted || first.voided;
    final at = (orderedAt ?? (submitted ? service.activeBillSavedAt : null))
        ?.toLocal();
    final format = MaterialLocalizations.of(context);
    final label = [
      if (orderedAt == null)
        (submitted ? 'sales_submitted' : 'cart_current_order').tr,
      if (at != null) format.formatTimeOfDay(TimeOfDay.fromDateTime(at)),
      if ((first.order['ordered_by_name'] ??
              service.operator.value?.displayName)
          case final String name)
        name,
    ].join(' · ');
    final theme = Theme.of(context);
    final cartColors = CartColors.of(context);
    final ink = cartColors.onOrderHeader;
    final header = Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Semantics(
        button: true,
        expanded: expanded,
        child: Material(
          color: cartColors.orderHeader,
          borderRadius: BorderRadius.circular(6),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              if (expanded && widget.selected != null) {
                controller.selectLine(widget.selected!);
              }
              setState(() => expanded = !expanded);
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 24),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Row(
                spacing: 5,
                children: [
                  Icon(Icons.receipt_long_outlined, color: ink, size: 13),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    color: ink,
                    size: 16,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (widget.asSliver) {
      return SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(child: header),
          if (expanded)
            SliverList.builder(
              itemCount: widget.lines.length,
              itemBuilder: (_, index) {
                final line = widget.lines[index];
                return Obx(() => _item(controller, line, editable));
              },
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        if (expanded)
          for (final line in widget.lines) _item(controller, line, editable),
      ],
    );
  });

  Widget _item(SaleController controller, CartLine line, bool editable) {
    final active = identical(widget.selected, line);
    final configured = controller.service.config['table_status_colors'];
    final amounts = controller.service.previewTotalOf(line);
    final photos = {
      for (final assignment in line.commissions ?? const [])
        assignment.employeeId: controller.employeeAssignmentPhoto(assignment.employeeId),
    };
    final card = CartItemRow(
      line: line,
      productLanguage: controller.screenSettings.languageCode(
        Get.locale?.languageCode ?? 'km',
      ),
      showProductImage: controller.screenSettings.showProductImages,
      statusColor: line.voided
          ? Theme.of(context).colorScheme.error
          : line.submitted
          ? tableStatusColor(
              'occupied',
              configured is Json ? configured : const {},
            )
          : AppColors.success,
      amountAfterDiscount: amounts.gross - amounts.discount,
      discountAmount: amounts.discount,
      currency: controller.service.currency,
      selected: active,
      onSelect: () => controller.selectLine(line),
      onEditQuantity: editable && line.canEditQuantity
          ? () => controller.editQuantity(context, line)
          : null,
      onQuantity: editable && line.canEditQuantity
          ? (qty) => controller.replaceLine(line, line.withQuantity(qty))
          : null,
      actions: active ? CartItemActions(line: line) : null,
      employeePhoto: (id) => photos[id],
      onRemoveEmployee: controller.service.canEditEmployeeAssignments && !line.voided
          ? (id) => controller.saveEmployeeAssignments(
              line,
              line.commissions!.where((row) => row.employeeId != id).toList(),
            )
          : null,
    );
    return active
        ? _RevealSelectedRow(key: ObjectKey(line), child: card)
        : card;
  }
}

class _RevealSelectedRow extends StatefulWidget {
  const _RevealSelectedRow({super.key, required this.child});

  final Widget child;

  @override
  State<_RevealSelectedRow> createState() => _RevealSelectedRowState();
}

class _RevealSelectedRowState extends State<_RevealSelectedRow> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ModalRoute.of(context)?.animation?.status == AnimationStatus.forward) {
        return;
      }
      final target = context.findRenderObject()!;
      final position = Scrollable.of(context).position;
      final top = RenderAbstractViewport.of(target)
          .getOffsetToReveal(target, 0)
          .offset;
      position.ensureVisible(
        target,
        alignmentPolicy: top <= position.pixels
            ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
            : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
