import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Material dialogs determine their width intrinsically. Measure the actual
/// buttons so translated labels and larger fonts participate in that decision.
List<Widget> dialogActions(
  List<Widget> buttons, {
  bool reverseWhenStacked = false,
}) => buttons.length < 2
    ? buttons
    : [
        DialogActionBar(
          reverseWhenStacked: reverseWhenStacked,
          children: buttons,
        ),
      ];

class DialogActionBar extends StatelessWidget {
  const DialogActionBar({
    super.key,
    required this.children,
    this.reverseWhenStacked = false,
  });
  final List<Widget> children;
  final bool reverseWhenStacked;

  @override
  Widget build(BuildContext context) {
    final availableHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).vertical;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: math.max(48.0, availableHeight * .45),
      ),
      child: SingleChildScrollView(
        primary: false,
        child: _ActionLayout(
          direction: Directionality.of(context),
          reverseWhenStacked: reverseWhenStacked,
          children: children,
        ),
      ),
    );
  }
}

class _ActionLayout extends MultiChildRenderObjectWidget {
  const _ActionLayout({
    required this.direction,
    required this.reverseWhenStacked,
    required super.children,
  });
  final TextDirection direction;
  final bool reverseWhenStacked;

  @override
  _RenderActions createRenderObject(BuildContext context) =>
      _RenderActions(direction, reverseWhenStacked);

  @override
  void updateRenderObject(BuildContext context, _RenderActions renderObject) {
    if (renderObject.direction != direction ||
        renderObject.reverseWhenStacked != reverseWhenStacked) {
      renderObject.direction = direction;
      renderObject.reverseWhenStacked = reverseWhenStacked;
      renderObject.markNeedsLayout();
    }
  }
}

class _ActionParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderActions extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ActionParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ActionParentData> {
  _RenderActions(this.direction, this.reverseWhenStacked);
  TextDirection direction;
  bool reverseWhenStacked;
  static const gap = 8.0;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ActionParentData) {
      child.parentData = _ActionParentData();
    }
  }

  @override
  double computeMinIntrinsicWidth(double height) => getChildrenAsList().fold(
    0.0,
    (width, child) => math.max(width, child.getMinIntrinsicWidth(height)),
  );

  @override
  double computeMaxIntrinsicWidth(double height) {
    final widths = getChildrenAsList()
        .map((c) => c.getMaxIntrinsicWidth(height))
        .where((w) => w > 0);
    return widths.fold(
      0.0,
      (total, width) => total == 0 ? width : total + gap + width,
    );
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeDryLayout(BoxConstraints(maxWidth: width)).height;
  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  Size _arrange(BoxConstraints bounds, {required bool dry}) {
    final children = getChildrenAsList();
    var across = 0.0, tallest = 0.0;
    final visible = <RenderBox>[];
    final measured = <Size>[];
    Size measure(RenderBox child, BoxConstraints limit) {
      if (dry) return child.getDryLayout(limit);
      child.layout(limit, parentUsesSize: true);
      return child.size;
    }

    final loose = BoxConstraints(maxWidth: bounds.maxWidth);
    for (final child in children) {
      final size = measure(child, loose);
      if (size.isEmpty) continue;
      across += (visible.isEmpty ? 0 : gap) + size.width;
      tallest = math.max(tallest, size.height);
      visible.add(child);
      measured.add(size);
    }
    final width = bounds.constrainWidth(across);
    final stacked = across > width;
    var cursor = stacked
        ? 0.0
        : direction == TextDirection.ltr
        ? width - across
        : across;
    for (var i = 0; i < visible.length; i++) {
      final index = stacked && reverseWhenStacked ? visible.length - 1 - i : i;
      final child = visible[index];
      final size = stacked
          ? measure(child, BoxConstraints.tightFor(width: width))
          : measured[index];
      final offset = stacked
          ? Offset(0, cursor)
          : Offset(
              direction == TextDirection.ltr ? cursor : cursor - size.width,
              (tallest - size.height) / 2,
            );
      if (!dry) (child.parentData! as _ActionParentData).offset = offset;
      cursor += stacked
          ? size.height + gap
          : (size.width + gap) * (direction == TextDirection.ltr ? 1 : -1);
    }
    return bounds.constrain(Size(width, stacked ? cursor - gap : tallest));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _arrange(constraints, dry: true);
  @override
  void performLayout() => size = _arrange(constraints, dry: false);
  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
