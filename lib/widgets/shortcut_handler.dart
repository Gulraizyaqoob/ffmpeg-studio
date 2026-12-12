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
  final VoidCallback? onToggleFullScreen;
  final VoidCallback? onExitFullScreen;
  final void Function(int frames)? onStepFrames;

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
    this.onToggleFullScreen,
    this.onExitFullScreen,
    this.onStepFrames,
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

  bool _isTypingInTextField() {
    final primaryFocus = FocusManager.instance.primaryFocus;
    if (primaryFocus == null || primaryFocus.context == null) return false;
    if (primaryFocus.context!.widget is EditableText) return true;

    bool editing = false;
    primaryFocus.context!.visitAncestorElements((element) {
      if (element.widget is EditableText) {
        editing = true;
        return false;
      }
      return true;
    });
    return editing;
  }

  bool _handleKey(KeyEvent event) {
    final key = event.logicalKey;
    final isArrowKey = key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight;

    if (event is! KeyDownEvent && !(event is KeyRepeatEvent && isArrowKey)) {
      return false;
    }
    if (_isTypingInTextField()) return false;

    final isCtrl = HardwareKeyboard.instance.isControlPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;

    if (key == LogicalKeyboardKey.escape) {
      widget.onExitFullScreen?.call();
      return true;
    }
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
    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      widget.onDeleteSelected();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (widget.onStepFrames != null) {
        widget.onStepFrames!(isShift ? -10 : -1);
      } else {
        widget.onSeekBackward();
      }
      return true;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (widget.onStepFrames != null) {
        widget.onStepFrames!(isShift ? 10 : 1);
      } else {
        widget.onSeekForward();
      }
      return true;
    }
    if (!isCtrl && key == LogicalKeyboardKey.keyM) {
      widget.onToggleMute();
      return true;
    }
    if (!isCtrl && key == LogicalKeyboardKey.keyF) {
      widget.onToggleFullScreen?.call();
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
