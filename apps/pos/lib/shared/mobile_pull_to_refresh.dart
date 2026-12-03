import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class MobilePullToRefresh extends StatelessWidget {
  const MobilePullToRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.scrollable = true,
  });

  final RefreshCallback onRefresh;
  final Widget child;
  final bool scrollable;

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Widget build(BuildContext context) {
    if (!supported) return child;
    final behavior = ScrollConfiguration.of(context);
    return RefreshIndicator.adaptive(
      onRefresh: onRefresh,
      // Table and sales grids can sit inside a horizontal viewport.
      notificationPredicate: (notice) => notice.metrics.axis == Axis.vertical,
      child: ScrollConfiguration(
        behavior: behavior.copyWith(
          physics: const AlwaysScrollableScrollPhysics().applyTo(
            behavior.getScrollPhysics(context),
          ),
        ),
        child: scrollable
            ? child
            : CustomScrollView(
                slivers: [
                  SliverFillRemaining(hasScrollBody: false, child: child),
                ],
              ),
      ),
    );
  }
}
