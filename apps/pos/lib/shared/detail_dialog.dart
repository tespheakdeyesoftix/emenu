import 'package:flutter/material.dart';

bool usesFullScreenDetail(BuildContext context) {
  final platform = Theme.of(context).platform;
  final size = MediaQuery.sizeOf(context);
  return size.width < 600 ||
      (size.shortestSide < 600 &&
          (platform == TargetPlatform.android || platform == TargetPlatform.iOS));
}

Future<void> showDetailDialog(BuildContext context, WidgetBuilder builder) {
  if (usesFullScreenDetail(context)) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(fullscreenDialog: true, builder: builder),
    );
  }
  return showDialog<void>(context: context, builder: builder);
}

Future<T?> showResponsiveDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  if (usesFullScreenDetail(context)) {
    return Navigator.of(
      context,
      rootNavigator: true,
    ).push<T>(MaterialPageRoute<T>(fullscreenDialog: true, builder: builder));
  }
  return showDialog<T>(
    context: context,
    builder: builder,
    barrierDismissible: barrierDismissible,
  );
}

/// Shared presentation for sale details and the current bill preview.
class DetailDialog extends StatelessWidget {
  const DetailDialog({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.canPop = true,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;
  final bool canPop;

  @override
  Widget build(BuildContext context) {
    if (usesFullScreenDetail(context)) {
      return PopScope(
        canPop: canPop,
        child: Scaffold(
          appBar: AppBar(
            leading: BackButton(
              onPressed: canPop ? () => Navigator.of(context).pop() : () {},
            ),
            title: Text(title),
            actions: actions,
          ),
          body: SafeArea(top: false, child: SizedBox.expand(child: child)),
        ),
      );
    }
    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: child,
    );
  }
}

/// Keeps form scrolling and its actions available on a phone-sized page.
class ResponsiveFormDialog extends StatelessWidget {
  const ResponsiveFormDialog({
    super.key,
    required this.title,
    required this.content,
    this.actions = const [],
    this.scrollable = false,
    this.constraints,
    this.canPop = true,
  });
  final Widget title, content;
  final List<Widget> actions;
  final bool scrollable, canPop;
  final BoxConstraints? constraints;

  @override
  Widget build(BuildContext context) {
    if (!usesFullScreenDetail(context)) {
      return AlertDialog(
        title: title,
        content: content,
        actions: actions,
        scrollable: scrollable,
        constraints: constraints,
      );
    }
    return PopScope(
      canPop: canPop,
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(
            onPressed: canPop ? () => Navigator.of(context).pop() : () {},
          ),
          title: title,
        ),
        body: SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: scrollable
                      ? SingleChildScrollView(child: content)
                      : content,
                ),
              ),
              if (actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: actions,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
