import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Editable keyboard shortcut binding (supports single keys like B, S, E OR Ctrl/Shift/Alt combos)
class ShortcutBinding {
  final String id;
  final String label;
  final String category;
  int keyId;
  bool ctrl;
  bool shift;
  bool alt;

  ShortcutBinding({
    required this.id,
    required this.label,
    required this.category,
    required this.keyId,
    this.ctrl = false,
    this.shift = false,
    this.alt = false,
  });

  LogicalKeyboardKey get logicalKey => LogicalKeyboardKey(keyId);

  bool matches({
    required LogicalKeyboardKey pressedKey,
    required bool isCtrl,
    required bool isShift,
    required bool isAlt,
  }) {
    if (isCtrl != ctrl || isShift != shift || isAlt != alt) return false;
    if (pressedKey.keyId == keyId) return true;
    // Also allow Delete key when action is bound to Backspace (with same modifiers)
    if (id == 'delete_selected' &&
        keyId == LogicalKeyboardKey.backspace.keyId &&
        pressedKey == LogicalKeyboardKey.delete) {
      return true;
    }
    // Also allow Numpad Add/Subtract for Zoom In/Out
    if (id == 'zoom_in' &&
        keyId == LogicalKeyboardKey.equal.keyId &&
        (pressedKey == LogicalKeyboardKey.add ||
            pressedKey == LogicalKeyboardKey.numpadAdd)) {
      return true;
    }
    if (id == 'zoom_out' &&
        keyId == LogicalKeyboardKey.minus.keyId &&
        pressedKey == LogicalKeyboardKey.numpadSubtract) {
      return true;
    }
    return false;
  }

  List<String> get displayTokens {
    final tokens = <String>[];
    if (ctrl) tokens.add('Ctrl');
    if (alt) tokens.add('Alt');
    if (shift) tokens.add('Shift');
    tokens.add(ShortcutRegistry.formatKeyName(logicalKey));
    return tokens;
  }

  String get displayLabel => displayTokens.join(' + ');

  Map<String, dynamic> toJson() => {
        'keyId': keyId,
        'ctrl': ctrl,
        'shift': shift,
        'alt': alt,
      };
}

/// Persistent Shortcut Registry (auto-saves custom user keybindings to AppData)
class ShortcutRegistry {
  static bool isCapturingKey = false;
  static bool _loaded = false;

  static final List<ShortcutBinding> _defaults = _createDefaults();
  static final List<ShortcutBinding> bindings = _createDefaults();

  static List<ShortcutBinding> _createDefaults() => [
        // Playback
        ShortcutBinding(
          id: 'play_pause',
          label: 'Play / Pause',
          category: 'Playback',
          keyId: LogicalKeyboardKey.space.keyId,
        ),
        ShortcutBinding(
          id: 'prev_frame',
          label: 'Previous Frame',
          category: 'Playback',
          keyId: LogicalKeyboardKey.arrowLeft.keyId,
        ),
        ShortcutBinding(
          id: 'next_frame',
          label: 'Next Frame',
          category: 'Playback',
          keyId: LogicalKeyboardKey.arrowRight.keyId,
        ),
        ShortcutBinding(
          id: 'step_back_5',
          label: 'Jump Back 5 Frames',
          category: 'Playback',
          keyId: LogicalKeyboardKey.arrowLeft.keyId,
          shift: true,
        ),
        ShortcutBinding(
          id: 'step_fwd_5',
          label: 'Jump Forward 5 Frames',
          category: 'Playback',
          keyId: LogicalKeyboardKey.arrowRight.keyId,
          shift: true,
        ),
        ShortcutBinding(
          id: 'toggle_mute',
          label: 'Mute / Unmute Preview',
          category: 'Playback',
          keyId: LogicalKeyboardKey.keyM.keyId,
        ),

        // Editing
        ShortcutBinding(
          id: 'blade_split',
          label: 'Split Clip at Playhead',
          category: 'Editing',
          keyId: LogicalKeyboardKey.keyB.keyId,
          ctrl: true,
        ),
        ShortcutBinding(
          id: 'delete_selected',
          label: 'Delete Selected Clip / Layer',
          category: 'Editing',
          keyId: LogicalKeyboardKey.backspace.keyId,
        ),
        ShortcutBinding(
          id: 'undo',
          label: 'Undo',
          category: 'Editing',
          keyId: LogicalKeyboardKey.keyZ.keyId,
          ctrl: true,
        ),
        ShortcutBinding(
          id: 'redo',
          label: 'Redo',
          category: 'Editing',
          keyId: LogicalKeyboardKey.keyY.keyId,
          ctrl: true,
        ),

        // Timeline & Markers
        ShortcutBinding(
          id: 'add_marker',
          label: 'Add Timeline Marker',
          category: 'Timeline',
          keyId: LogicalKeyboardKey.keyM.keyId,
          shift: true,
        ),
        ShortcutBinding(
          id: 'prev_marker',
          label: 'Jump to Previous Marker',
          category: 'Timeline',
          keyId: LogicalKeyboardKey.bracketLeft.keyId,
        ),
        ShortcutBinding(
          id: 'next_marker',
          label: 'Jump to Next Marker',
          category: 'Timeline',
          keyId: LogicalKeyboardKey.bracketRight.keyId,
        ),
        ShortcutBinding(
          id: 'nest_layers',
          label: 'Nest Selected Layers',
          category: 'Timeline',
          keyId: LogicalKeyboardKey.keyG.keyId,
          ctrl: true,
        ),
        ShortcutBinding(
          id: 'zoom_in',
          label: 'Timeline Zoom In',
          category: 'Timeline',
          keyId: LogicalKeyboardKey.equal.keyId,
          ctrl: true,
        ),
        ShortcutBinding(
          id: 'zoom_out',
          label: 'Timeline Zoom Out',
          category: 'Timeline',
          keyId: LogicalKeyboardKey.minus.keyId,
          ctrl: true,
        ),

        // Project & View
        ShortcutBinding(
          id: 'export_timeline',
          label: 'Export Timeline',
          category: 'Project & View',
          keyId: LogicalKeyboardKey.keyE.keyId,
          ctrl: true,
        ),
        ShortcutBinding(
          id: 'toggle_fullscreen',
          label: 'Toggle Full Screen Preview',
          category: 'Project & View',
          keyId: LogicalKeyboardKey.keyF.keyId,
        ),
      ];

  static String get _prefsFilePath {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        p.dirname(Platform.resolvedExecutable);
    final dir = p.join(appData, 'FFmpegStudioPro');
    Directory(dir).createSync(recursive: true);
    return p.join(dir, 'shortcuts.json');
  }

  static void load() {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = File(_prefsFilePath);
      if (!f.existsSync()) return;
      final decoded = jsonDecode(f.readAsStringSync());
      if (decoded is! Map) return;
      for (final b in bindings) {
        final raw = decoded[b.id];
        if (raw is Map) {
          final kId = raw['keyId'];
          if (kId is int && kId > 0) {
            b.keyId = kId;
            b.ctrl = raw['ctrl'] == true;
            b.shift = raw['shift'] == true;
            b.alt = raw['alt'] == true;
          }
        }
      }
    } catch (_) {}
  }

  static void save() {
    try {
      final map = <String, dynamic>{};
      for (final b in bindings) {
        map[b.id] = b.toJson();
      }
      File(_prefsFilePath)
          .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(map));
    } catch (_) {}
  }

  static ShortcutBinding? byId(String id) {
    for (final b in bindings) {
      if (b.id == id) return b;
    }
    return null;
  }

  static ShortcutBinding? defaultById(String id) {
    for (final b in _defaults) {
      if (b.id == id) return b;
    }
    return null;
  }

  static String labelFor(String id) => byId(id)?.displayLabel ?? '';

  static bool isModified(String id) {
    final cur = byId(id);
    final def = defaultById(id);
    if (cur == null || def == null) return false;
    return cur.keyId != def.keyId ||
        cur.ctrl != def.ctrl ||
        cur.shift != def.shift ||
        cur.alt != def.alt;
  }

  /// Updates a binding and detects any conflicting shortcut (swaps/replaces cleanly)
  static String? updateBinding({
    required String id,
    required int keyId,
    required bool ctrl,
    required bool shift,
    required bool alt,
  }) {
    final target = byId(id);
    if (target == null) return null;

    String? conflictLabel;
    for (final other in bindings) {
      if (other.id == id) continue;
      if (other.keyId == keyId &&
          other.ctrl == ctrl &&
          other.shift == shift &&
          other.alt == alt) {
        // Swap the old key onto the conflicting action so no action breaks
        conflictLabel = other.label;
        other.keyId = target.keyId;
        other.ctrl = target.ctrl;
        other.shift = target.shift;
        other.alt = target.alt;
        break;
      }
    }

    target.keyId = keyId;
    target.ctrl = ctrl;
    target.shift = shift;
    target.alt = alt;
    save();
    return conflictLabel;
  }

  static void resetAction(String id) {
    final cur = byId(id);
    final def = defaultById(id);
    if (cur == null || def == null) return;
    cur.keyId = def.keyId;
    cur.ctrl = def.ctrl;
    cur.shift = def.shift;
    cur.alt = def.alt;
    save();
  }

  static void resetAll() {
    for (int i = 0; i < bindings.length; i++) {
      bindings[i].keyId = _defaults[i].keyId;
      bindings[i].ctrl = _defaults[i].ctrl;
      bindings[i].shift = _defaults[i].shift;
      bindings[i].alt = _defaults[i].alt;
    }
    save();
  }

  static bool isModifierOnlyKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.controlLeft ||
        key == LogicalKeyboardKey.controlRight ||
        key == LogicalKeyboardKey.control ||
        key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight ||
        key == LogicalKeyboardKey.shift ||
        key == LogicalKeyboardKey.altLeft ||
        key == LogicalKeyboardKey.altRight ||
        key == LogicalKeyboardKey.alt ||
        key == LogicalKeyboardKey.metaLeft ||
        key == LogicalKeyboardKey.metaRight ||
        key == LogicalKeyboardKey.meta;
  }

  static String formatKeyName(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.space) return 'Space';
    if (key == LogicalKeyboardKey.arrowLeft) return '←';
    if (key == LogicalKeyboardKey.arrowRight) return '→';
    if (key == LogicalKeyboardKey.arrowUp) return '↑';
    if (key == LogicalKeyboardKey.arrowDown) return '↓';
    if (key == LogicalKeyboardKey.backspace) return 'Backspace';
    if (key == LogicalKeyboardKey.delete) return 'Delete';
    if (key == LogicalKeyboardKey.enter) return 'Enter';
    if (key == LogicalKeyboardKey.escape) return 'Esc';
    if (key == LogicalKeyboardKey.tab) return 'Tab';
    if (key == LogicalKeyboardKey.equal) return '=';
    if (key == LogicalKeyboardKey.minus) return '-';
    if (key == LogicalKeyboardKey.bracketLeft) return '[';
    if (key == LogicalKeyboardKey.bracketRight) return ']';
    if (key == LogicalKeyboardKey.comma) return ',';
    if (key == LogicalKeyboardKey.period) return '.';
    if (key == LogicalKeyboardKey.slash) return '/';
    final lbl = key.keyLabel;
    if (lbl.isNotEmpty) {
      return lbl.length == 1 ? lbl.toUpperCase() : lbl;
    }
    return key.debugName ?? 'Key';
  }
}

/// Global Keyboard Shortcut Handler with Live Editable Bindings & Typing Safety
class ShortcutHandler extends StatefulWidget {
  final VoidCallback onPlayPause;
  final VoidCallback onBladeSplit;
  final VoidCallback onDeleteSelected;
  final VoidCallback onSeekBackward;
  final VoidCallback onSeekForward;
  final void Function(int frames) onStepFrames;
  final VoidCallback onToggleMute;
  final VoidCallback onExportTimeline;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final VoidCallback onToggleFullScreen;
  final VoidCallback onExitFullScreen;
  final VoidCallback? onAddMarker;
  final VoidCallback? onPrevMarker;
  final VoidCallback? onNextMarker;
  final VoidCallback? onNestLayers;
  final Widget child;

  const ShortcutHandler({
    super.key,
    required this.onPlayPause,
    required this.onBladeSplit,
    required this.onDeleteSelected,
    required this.onSeekBackward,
    required this.onSeekForward,
    required this.onStepFrames,
    required this.onToggleMute,
    required this.onExportTimeline,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onUndo,
    required this.onRedo,
    required this.onToggleFullScreen,
    required this.onExitFullScreen,
    this.onAddMarker,
    this.onPrevMarker,
    this.onNextMarker,
    this.onNestLayers,
    required this.child,
  });

  @override
  State<ShortcutHandler> createState() => _ShortcutHandlerState();
}

class _ShortcutHandlerState extends State<ShortcutHandler> {
  @override
  void initState() {
    super.initState();
    ShortcutRegistry.load();
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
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

  bool _onKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (ShortcutRegistry.isCapturingKey) return false;

    final key = event.logicalKey;

    // Escape always exits fullscreen cleanly
    if (key == LogicalKeyboardKey.escape) {
      widget.onExitFullScreen();
      return false;
    }

    // Never hijack keys while user is typing in TextFields!
    if (_isTypingInTextField()) return false;

    final isCtrl = HardwareKeyboard.instance.isControlPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    final isAlt = HardwareKeyboard.instance.isAltPressed;

    for (final b in ShortcutRegistry.bindings) {
      if (b.matches(
        pressedKey: key,
        isCtrl: isCtrl,
        isShift: isShift,
        isAlt: isAlt,
      )) {
        switch (b.id) {
          case 'play_pause':
            widget.onPlayPause();
            return true;
          case 'blade_split':
            widget.onBladeSplit();
            return true;
          case 'delete_selected':
            widget.onDeleteSelected();
            return true;
          case 'prev_frame':
            widget.onSeekBackward();
            return true;
          case 'next_frame':
            widget.onSeekForward();
            return true;
          case 'step_back_5':
            widget.onStepFrames(-5);
            return true;
          case 'step_fwd_5':
            widget.onStepFrames(5);
            return true;
          case 'toggle_mute':
            widget.onToggleMute();
            return true;
          case 'export_timeline':
            widget.onExportTimeline();
            return true;
          case 'zoom_in':
            widget.onZoomIn();
            return true;
          case 'zoom_out':
            widget.onZoomOut();
            return true;
          case 'undo':
            widget.onUndo();
            return true;
          case 'redo':
            widget.onRedo();
            return true;
          case 'toggle_fullscreen':
            widget.onToggleFullScreen();
            return true;
          case 'add_marker':
            widget.onAddMarker?.call();
            return true;
          case 'prev_marker':
            widget.onPrevMarker?.call();
            return true;
          case 'next_marker':
            widget.onNextMarker?.call();
            return true;
          case 'nest_layers':
            widget.onNestLayers?.call();
            return true;
        }
      }
    }

    return false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Interactive Keyboard Shortcuts Manager Dialog (View, Search, Edit to Single-Key or Combo & Reset)
Future<void> showShortcutManagerDialog(
  BuildContext context, {
  VoidCallback? onUpdated,
}) async {
  ShortcutRegistry.load();
  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _ShortcutManagerDialog(onUpdated: onUpdated),
  );
  ShortcutRegistry.isCapturingKey = false;
}

class _ShortcutManagerDialog extends StatefulWidget {
  final VoidCallback? onUpdated;

  const _ShortcutManagerDialog({this.onUpdated});

  @override
  State<_ShortcutManagerDialog> createState() => _ShortcutManagerDialogState();
}

class _ShortcutManagerDialogState extends State<_ShortcutManagerDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  String? _capturingId;
  String? _noticeText;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleCaptureKey);
  }

  @override
  void dispose() {
    ShortcutRegistry.isCapturingKey = false;
    HardwareKeyboard.instance.removeHandler(_handleCaptureKey);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _startCapture(String id) {
    FocusScope.of(context).unfocus();
    setState(() {
      _capturingId = id;
      _noticeText =
          'Press any single key (e.g. B, S, E) or combination (e.g. Ctrl+B). Press Esc to cancel.';
    });
    ShortcutRegistry.isCapturingKey = true;
  }

  void _stopCapture() {
    ShortcutRegistry.isCapturingKey = false;
    if (mounted) {
      setState(() => _capturingId = null);
    }
  }

  bool _handleCaptureKey(KeyEvent event) {
    if (_capturingId == null || event is! KeyDownEvent) return false;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape) {
      _stopCapture();
      setState(() => _noticeText = 'Shortcut edit cancelled.');
      return true;
    }

    if (ShortcutRegistry.isModifierOnlyKey(key)) {
      return true;
    }

    final isCtrl = HardwareKeyboard.instance.isControlPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    final isAlt = HardwareKeyboard.instance.isAltPressed;

    final targetId = _capturingId!;
    final targetLabel = ShortcutRegistry.byId(targetId)?.label ?? targetId;
    final swapped = ShortcutRegistry.updateBinding(
      id: targetId,
      keyId: key.keyId,
      ctrl: isCtrl,
      shift: isShift,
      alt: isAlt,
    );

    _stopCapture();
    final newDisp = ShortcutRegistry.labelFor(targetId);
    setState(() {
      _noticeText = swapped != null
          ? 'Set "$targetLabel" → $newDisp (swapped with "$swapped")'
          : 'Updated "$targetLabel" → $newDisp';
    });
    widget.onUpdated?.call();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = ShortcutRegistry.bindings.where((b) {
      if (q.isEmpty) return true;
      return b.label.toLowerCase().contains(q) ||
          b.category.toLowerCase().contains(q) ||
          b.displayLabel.toLowerCase().contains(q);
    }).toList();

    final grouped = <String, List<ShortcutBinding>>{};
    for (final b in filtered) {
      grouped.putIfAbsent(b.category, () => []).add(b);
    }

    return AlertDialog(
      backgroundColor: const Color(0xFF111829),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.white.withAlpha(24)),
      ),
      titlePadding: const EdgeInsets.fromLTRB(16, 14, 14, 10),
      contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF06B6D4), Color(0xFFA855F7)],
              ),
              borderRadius: BorderRadius.circular(7),
            ),
            child: const Icon(Icons.keyboard_rounded,
                size: 15, color: Colors.white),
          ),
          const SizedBox(width: 9),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Keyboard Shortcuts',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold),
                ),
                Text(
                  'Click any key badge to customize (Single key like B / S / E or Ctrl combo)',
                  style: TextStyle(fontSize: 9.5, color: Colors.white54),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded,
                size: 16, color: Colors.white60),
          ),
        ],
      ),
      content: SizedBox(
        width: 500,
        height: 430,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Search Box
            SizedBox(
              height: 30,
              child: TextField(
                controller: _searchCtrl,
                style: const TextStyle(fontSize: 11.5, color: Colors.white),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: const Color(0xFF090E1A),
                  hintText: 'Search action or key (e.g. Split, Export, B)...',
                  hintStyle:
                      const TextStyle(fontSize: 10.5, color: Colors.white38),
                  prefixIcon: const Icon(Icons.search_rounded,
                      size: 15, color: Colors.white54),
                  prefixIconConstraints:
                      const BoxConstraints(minWidth: 30, minHeight: 26),
                  suffixIcon: _query.isNotEmpty
                      ? InkWell(
                          onTap: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                          child: const Icon(Icons.close_rounded,
                              size: 14, color: Colors.white54),
                        )
                      : null,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(7),
                    borderSide: BorderSide(color: Colors.white.withAlpha(22)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(7),
                    borderSide: BorderSide(color: Colors.white.withAlpha(22)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(7),
                    borderSide:
                        const BorderSide(color: Color(0xFF06B6D4), width: 1.2),
                  ),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),

            if (_noticeText != null) ...[
              const SizedBox(height: 7),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 5.5),
                decoration: BoxDecoration(
                  color: _capturingId != null
                      ? const Color(0xFF06B6D4).withAlpha(30)
                      : const Color(0xFF22C55E).withAlpha(24),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: _capturingId != null
                        ? const Color(0xFF06B6D4)
                        : const Color(0xFF22C55E).withAlpha(120),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _capturingId != null
                          ? Icons.radio_button_checked_rounded
                          : Icons.check_circle_outline_rounded,
                      size: 13,
                      color: _capturingId != null
                          ? const Color(0xFF06B6D4)
                          : const Color(0xFF22C55E),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _noticeText!,
                        style: const TextStyle(
                            fontSize: 10, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 8),

            // Grouped Shortcuts List
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF090E1A),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white.withAlpha(16)),
                ),
                child: ListView(
                  padding: const EdgeInsets.all(8),
                  children: [
                    for (final entry in grouped.entries) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 4, 4, 5),
                        child: Text(
                          entry.key.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.7,
                            color: Color(0xFF06B6D4),
                          ),
                        ),
                      ),
                      for (final b in entry.value)
                        _buildShortcutRow(b),
                      const SizedBox(height: 6),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      actions: [
        OutlinedButton.icon(
          onPressed: () {
            _stopCapture();
            ShortcutRegistry.resetAll();
            setState(() {
              _noticeText = 'All shortcuts reset to defaults.';
            });
            widget.onUpdated?.call();
          },
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.amberAccent,
            side: BorderSide(color: Colors.amberAccent.withAlpha(110)),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          ),
          icon: const Icon(Icons.restart_alt_rounded, size: 14),
          label: const Text('Reset All Defaults',
              style: TextStyle(fontSize: 11)),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF06B6D4),
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          ),
          child: const Text('Done',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }

  Widget _buildShortcutRow(ShortcutBinding b) {
    final isCapturing = _capturingId == b.id;
    final modified = ShortcutRegistry.isModified(b.id);

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: isCapturing
            ? const Color(0xFF06B6D4).withAlpha(24)
            : const Color(0xFF111829),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isCapturing
              ? const Color(0xFF06B6D4)
              : Colors.white.withAlpha(14),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              b.label,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: Colors.white,
              ),
            ),
          ),
          if (modified && !isCapturing) ...[
            Tooltip(
              message: 'Reset to default',
              child: InkWell(
                onTap: () {
                  ShortcutRegistry.resetAction(b.id);
                  setState(() {
                    _noticeText =
                        'Reset "${b.label}" → ${b.displayLabel}';
                  });
                  widget.onUpdated?.call();
                },
                borderRadius: BorderRadius.circular(4),
                child: const Padding(
                  padding: EdgeInsets.all(3),
                  child: Icon(Icons.restart_alt_rounded,
                      size: 13.5, color: Colors.white54),
                ),
              ),
            ),
            const SizedBox(width: 5),
          ],
          Tooltip(
            message: isCapturing
                ? 'Press any key now...'
                : 'Click to change shortcut',
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () => isCapturing ? _stopCapture() : _startCapture(b.id),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                  decoration: BoxDecoration(
                    color: isCapturing
                        ? const Color(0xFF06B6D4)
                        : const Color(0xFF090E1A),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: isCapturing
                          ? Colors.white
                          : (modified
                              ? const Color(0xFFFACC15).withAlpha(170)
                              : const Color(0xFF06B6D4).withAlpha(105)),
                    ),
                  ),
                  child: isCapturing
                      ? const Text(
                          'Press any key...',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Colors.black,
                          ),
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (int i = 0; i < b.displayTokens.length; i++) ...[
                              if (i > 0)
                                const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 3),
                                  child: Text(
                                    '+',
                                    style: TextStyle(
                                        fontSize: 9.5, color: Colors.white38),
                                  ),
                                ),
                              Text(
                                b.displayTokens[i],
                                style: TextStyle(
                                  fontSize: 10,
                                  fontFamily: 'Consolas',
                                  fontWeight: FontWeight.bold,
                                  color: modified
                                      ? const Color(0xFFFACC15)
                                      : const Color(0xFF22D3EE),
                                ),
                              ),
                            ],
                          ],
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
