import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ShortcutHandler extends StatefulWidget {
  final Widget child;
  final VoidCallback onPlayPause;
  final VoidCallback onBladeSplit;
  final VoidCallback onDeleteSelected;
  final VoidCallback onSeekBackward;
  final VoidCallback onSeekForward;
  final VoidCallback onToggleMute;
  final VoidCallback onExportTimeline;
  final VoidCallback? onZoomIn;
  final VoidCallback? onZoomOut;
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;

  const ShortcutHandler({
    super.key,
    required this.child,
    required this.onPlayPause,
    required this.onBladeSplit,
    required this.onDeleteSelected,
    required this.onSeekBackward,
    required this.onSeekForward,
    required this.onToggleMute,
    required this.onExportTimeline,
    this.onZoomIn,
    this.onZoomOut,
    this.onUndo,
    this.onRedo,
  });

  @override
  State<ShortcutHandler> createState() => _ShortcutHandlerState();
}

class _ShortcutHandlerState extends State<ShortcutHandler> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    super.dispose();
  }

  bool _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;

    final focusWidget = FocusManager.instance.primaryFocus?.context?.widget;
    if (focusWidget is EditableText) return false;

    final isCtrl = HardwareKeyboard.instance.isControlPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    final key = event.logicalKey;

    if (isCtrl && key == LogicalKeyboardKey.keyZ) {
      if (isShift) {
        widget.onRedo?.call();
      } else {
        widget.onUndo?.call();
      }
      return true;
    }
    if (isCtrl && key == LogicalKeyboardKey.keyY) {
      widget.onRedo?.call();
      return true;
    }
    if (key == LogicalKeyboardKey.space) {
      widget.onPlayPause();
      return true;
    }
    if (isCtrl && key == LogicalKeyboardKey.keyB) {
      widget.onBladeSplit();
      return true;
    }
    if (key == LogicalKeyboardKey.delete) {
      widget.onDeleteSelected();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      widget.onSeekBackward();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      widget.onSeekForward();
      return true;
    }
    if (key == LogicalKeyboardKey.keyM) {
      widget.onToggleMute();
      return true;
    }
    if (isCtrl && key == LogicalKeyboardKey.keyE) {
      widget.onExportTimeline();
      return true;
    }
    if (isCtrl &&
        (key == LogicalKeyboardKey.equal ||
            key == LogicalKeyboardKey.add ||
            key == LogicalKeyboardKey.numpadAdd)) {
      widget.onZoomIn?.call();
      return true;
    }
    if (isCtrl &&
        (key == LogicalKeyboardKey.minus ||
            key == LogicalKeyboardKey.numpadSubtract)) {
      widget.onZoomOut?.call();
      return true;
    }

    return false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
