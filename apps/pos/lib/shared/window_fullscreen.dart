import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

/// Owns the cashier window shortcut above the navigator so it also works in
/// dialogs and while a search or other text field has focus.
class WindowFullscreen extends StatefulWidget {
  const WindowFullscreen({
    super.key,
    required this.child,
    required this.onError,
  });

  static const channel = MethodChannel('emenu/window');

  final Widget child;
  final VoidCallback onError;

  static bool isAvailable(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_FullscreenScope>() != null &&
      MediaQuery.sizeOf(context).width >= 800;

  @override
  State<WindowFullscreen> createState() => _WindowFullscreenState();
}

class _WindowFullscreenState extends State<WindowFullscreen> {
  final _supported = !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  bool _fullscreen = false;
  bool _changing = false;

  @override
  void initState() {
    super.initState();
    if (_supported) {
      HardwareKeyboard.instance.addHandler(_handleKey);
      unawaited(_update(toggle: false));
    }
  }

  bool _handleKey(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (event.logicalKey != LogicalKeyboardKey.f11 ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        keyboard.isShiftPressed) {
      return false;
    }
    // Consume repeats without repeatedly resizing the window while F11 is held.
    if (event is KeyDownEvent) unawaited(_update(toggle: true));
    return true;
  }

  Future<void> _update({required bool toggle}) async {
    if (_changing) return;
    _changing = true;
    try {
      final fullscreen = await WindowFullscreen.channel.invokeMethod<bool>(
        toggle ? 'toggleFullscreen' : 'isFullscreen',
      );
      if (mounted && fullscreen != null) {
        setState(() => _fullscreen = fullscreen);
      }
    } on PlatformException {
      if (mounted) widget.onError();
    } on MissingPluginException {
      if (mounted) widget.onError();
    } finally {
      _changing = false;
    }
  }

  @override
  void dispose() {
    if (_supported) HardwareKeyboard.instance.removeHandler(_handleKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _supported
      ? _FullscreenScope(
          fullscreen: _fullscreen,
          toggle: () => unawaited(_update(toggle: true)),
          child: widget.child,
        )
      : widget.child;
}

class _FullscreenScope extends InheritedWidget {
  const _FullscreenScope({
    required this.fullscreen,
    required this.toggle,
    required super.child,
  });

  final bool fullscreen;
  final VoidCallback toggle;

  @override
  bool updateShouldNotify(_FullscreenScope oldWidget) =>
      fullscreen != oldWidget.fullscreen;
}

class WindowFullscreenButton extends StatelessWidget {
  const WindowFullscreenButton({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_FullscreenScope>();
    if (scope == null || MediaQuery.sizeOf(context).width < 800) {
      return const SizedBox.shrink();
    }
    return IconButton(
      key: const ValueKey('window-fullscreen-button'),
      tooltip:
          '${(scope.fullscreen ? 'window_exit_fullscreen' : 'window_enter_fullscreen').tr} (F11)',
      onPressed: scope.toggle,
      icon: Icon(scope.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen),
    );
  }
}
