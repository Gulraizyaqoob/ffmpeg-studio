import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Lightweight "Vibe Feedback" mode for the preview player:
/// Frame annotation (normalized 0..1 strokes) -> timestamped AI Fix List.
///
/// All state is pure in-memory Flutter + dart:ui + services (Clipboard).

const List<String> kVibeFeedbackCategories = <String>[
  'General',
  'Text/Urdu',
  'Audio',
  'Visual',
  'Timing',
];

const int kVibeStrokeColorValue = 0xFFFBBF24; // bright amber

enum VibeShapeTool { circle, arrow, freehand }

bool isVibeRtlText(String text) {
  if (text.isEmpty) return false;
  return RegExp('[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]')
      .hasMatch(text);
}

/// Formats seconds as [MM:SS], or [HH:MM:SS] when >= 1 hour.
String formatVibeTimestamp(double seconds) {
  final total = seconds.isFinite && seconds > 0 ? seconds.floor() : 0;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  if (h >= 1) return '${two(h)}:${two(m)}:${two(s)}';
  return '${two(m)}:${two(s)}';
}

/// A single annotated stroke stored in normalized 0..1 frame coordinates.
class VibeShape {
  final VibeShapeTool tool;
  final List<Offset> points; // normalized 0..1
  final int colorValue;

  const VibeShape({
    required this.tool,
    required this.points,
    this.colorValue = kVibeStrokeColorValue,
  });

  Rect? get normalizedBounds {
    if (points.isEmpty) return null;
    double minX = 1.0, minY = 1.0, maxX = 0.0, maxY = 0.0;
    for (final p in points) {
      final x = p.dx.clamp(0.0, 1.0).toDouble();
      final y = p.dy.clamp(0.0, 1.0).toDouble();
      if (x < minX) minX = x;
      if (y < minY) minY = y;
      if (x > maxX) maxX = x;
      if (y > maxY) maxY = y;
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }
}

class VibeFeedbackItem {
  final String id;
  final double seconds;
  final String category;
  final String note;
  final List<VibeShape> shapes;

  const VibeFeedbackItem({
    required this.id,
    required this.seconds,
    required this.category,
    required this.note,
    required this.shapes,
  });

  VibeFeedbackItem copyWith({
    String? category,
    String? note,
    List<VibeShape>? shapes,
  }) {
    return VibeFeedbackItem(
      id: id,
      seconds: seconds,
      category: category ?? this.category,
      note: note ?? this.note,
      shapes: shapes ?? this.shapes,
    );
  }

  String get timestampLabel => formatVibeTimestamp(seconds);

  String? get regionHint => vibeRegionHintForShapes(shapes);

  /// Clean single line:
  /// [00:15] [Text/Urdu] (bottom-center, x:18-82% y:74-94%) note
  String toPlainLine() {
    final hint = regionHint;
    final buf = StringBuffer('[$timestampLabel] [$category] ');
    if (hint != null && hint.isNotEmpty) {
      buf.write('($hint) ');
    }
    buf.write(note.replaceAll(RegExp(r'\s+'), ' ').trim());
    return buf.toString();
  }
}

Rect? vibeBoundsForShapes(List<VibeShape> shapes) {
  Rect? union;
  for (final shape in shapes) {
    final b = shape.normalizedBounds;
    if (b == null) continue;
    union = union == null ? b : union.expandToInclude(b);
  }
  return union;
}

/// Human/AI-readable hint like:
/// `bottom-center, x:18-82% y:74-94%`
String? vibeRegionHintForShapes(List<VibeShape> shapes) {
  final b = vibeBoundsForShapes(shapes);
  if (b == null) return null;
  final cx = (b.left + b.right) / 2;
  final cy = (b.top + b.bottom) / 2;

  final vertical = cy < 0.34
      ? 'top'
      : (cy < 0.67 ? 'middle' : 'bottom');
  final horizontal = cx < 0.34
      ? 'left'
      : (cx < 0.67 ? 'center' : 'right');

  final x1 = (b.left.clamp(0.0, 1.0) * 100).round();
  final x2 = (b.right.clamp(0.0, 1.0) * 100).round();
  final y1 = (b.top.clamp(0.0, 1.0) * 100).round();
  final y2 = (b.bottom.clamp(0.0, 1.0) * 100).round();
  return '$vertical-$horizontal, x:$x1-$x2% y:$y1-$y2%';
}

String buildVibePlainList(Iterable<VibeFeedbackItem> items) {
  final sorted = items.toList()..sort((a, b) => a.seconds.compareTo(b.seconds));
  return sorted.map((e) => e.toPlainLine()).join('\n');
}

String buildVibeAgentPrompt(Iterable<VibeFeedbackItem> items) {
  final sorted = items.toList()..sort((a, b) => a.seconds.compareTo(b.seconds));
  final buf = StringBuffer()
    ..writeln(
      'You are an AI video editor. Fix each timestamped preview issue below cleanly, '
      'without breaking the rest of the edit.',
    )
    ..writeln('Use the timestamp to locate the frame, the region hint to target the fix,')
    ..writeln('and preserve the user note language/meaning.')
    ..writeln()
    ..writeln('VIBE FEEDBACK FIX LIST (${sorted.length} items):');
  for (var i = 0; i < sorted.length; i++) {
    buf.writeln('${i + 1}. ${sorted[i].toPlainLine()}');
  }
  return buf.toString().trimRight();
}

/// In-memory controller attached to the preview panel state (via Expando).
class VibeFeedbackController extends ChangeNotifier {
  final List<VibeFeedbackItem> items = <VibeFeedbackItem>[];
  bool annotating = false;
  List<VibeShape> replayShapes = const <VibeShape>[];
  Timer? _replayTimer;
  int _seq = 0;

  String nextId() {
    _seq += 1;
    return 'vibe_${DateTime.now().microsecondsSinceEpoch}_$_seq';
  }

  void setAnnotating(bool value) {
    if (annotating == value) return;
    annotating = value;
    if (value) {
      _replayTimer?.cancel();
      replayShapes = const <VibeShape>[];
    }
    notifyListeners();
  }

  void addItem(VibeFeedbackItem item) {
    items.add(item);
    notifyListeners();
  }

  void replaceItems(Iterable<VibeFeedbackItem> updated) {
    items
      ..clear()
      ..addAll(updated);
    notifyListeners();
  }

  void showReplay(
    List<VibeShape> shapes, {
    Duration duration = const Duration(milliseconds: 2200),
  }) {
    _replayTimer?.cancel();
    replayShapes = List<VibeShape>.unmodifiable(shapes);
    notifyListeners();
    _replayTimer = Timer(duration, () {
      replayShapes = const <VibeShape>[];
      notifyListeners();
    });
  }

  void clearReplay() {
    _replayTimer?.cancel();
    if (replayShapes.isEmpty) return;
    replayShapes = const <VibeShape>[];
    notifyListeners();
  }

  @override
  void dispose() {
    _replayTimer?.cancel();
    super.dispose();
  }
}

final Expando<VibeFeedbackController> _vibeControllers =
    Expando<VibeFeedbackController>('vibeFeedbackController');

/// Returns the controller tied to [owner] (the preview panel state instance).
VibeFeedbackController vibeFeedbackControllerFor(Object owner) {
  return _vibeControllers[owner] ??= VibeFeedbackController();
}

// ---------------------------------------------------------------------------
// Painter
// ---------------------------------------------------------------------------

class VibeShapePainter extends CustomPainter {
  final List<VibeShape> shapes;
  final bool faded;

  const VibeShapePainter({required this.shapes, this.faded = false});

  Offset _toPx(Offset n, Size size) => Offset(
        n.dx.clamp(0.0, 1.0) * size.width,
        n.dy.clamp(0.0, 1.0) * size.height,
      );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0.5 || size.height <= 0.5) return;
    for (final shape in shapes) {
      _paintShape(canvas, size, shape);
    }
  }

  void _paintShape(Canvas canvas, Size size, VibeShape shape) {
    final pts = shape.points;
    if (pts.isEmpty) return;

    final baseColor = Color(shape.colorValue);
    final shadow = Paint()
      ..color = Colors.black.withValues(alpha: faded ? 0.38 : 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final main = Paint()
      ..color = baseColor.withValues(alpha: faded ? 0.82 : 1.0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (shape.tool) {
      case VibeShapeTool.circle:
        if (pts.length < 2) return;
        final a = _toPx(pts.first, size);
        final b = _toPx(pts.last, size);
        var rect = Rect.fromPoints(a, b);
        if (rect.width < 3.0 || rect.height < 3.0) {
          rect = Rect.fromCenter(
            center: rect.center,
            width: math.max(rect.width, 10.0),
            height: math.max(rect.height, 10.0),
          );
        }
        canvas.drawOval(rect, shadow);
        canvas.drawOval(rect, main);
        break;
      case VibeShapeTool.arrow:
        if (pts.length < 2) return;
        final a = _toPx(pts.first, size);
        final b = _toPx(pts.last, size);
        final angle = math.atan2(b.dy - a.dy, b.dx - a.dx);
        const headLen = 13.0;
        const spread = 0.52;
        final h1 = Offset(
          b.dx - headLen * math.cos(angle - spread),
          b.dy - headLen * math.sin(angle - spread),
        );
        final h2 = Offset(
          b.dx - headLen * math.cos(angle + spread),
          b.dy - headLen * math.sin(angle + spread),
        );
        canvas.drawLine(a, b, shadow);
        canvas.drawLine(b, h1, shadow);
        canvas.drawLine(b, h2, shadow);
        canvas.drawLine(a, b, main);
        canvas.drawLine(b, h1, main);
        canvas.drawLine(b, h2, main);
        break;
      case VibeShapeTool.freehand:
        final path = Path();
        final first = _toPx(pts.first, size);
        path.moveTo(first.dx, first.dy);
        if (pts.length == 1) {
          path.lineTo(first.dx + 0.1, first.dy + 0.1);
        } else {
          for (var i = 1; i < pts.length; i++) {
            final p = _toPx(pts[i], size);
            path.lineTo(p.dx, p.dy);
          }
        }
        canvas.drawPath(path, shadow);
        canvas.drawPath(path, main);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant VibeShapePainter oldDelegate) {
    return oldDelegate.shapes != shapes || oldDelegate.faded != faded;
  }
}

// ---------------------------------------------------------------------------
// Compact bottom-bar entry buttons
// ---------------------------------------------------------------------------

class VibeFeedbackEntryButtons extends StatelessWidget {
  final int count;
  final bool active;
  final bool compact;
  final VoidCallback onAnnotate;
  final VoidCallback onOpenList;

  const VibeFeedbackEntryButtons({
    super.key,
    required this.count,
    required this.active,
    required this.onAnnotate,
    required this.onOpenList,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final annotate = Tooltip(
      message: compact
          ? 'Vibe Feedback (tap: annotate, long-press: fix list)'
          : 'Vibe Feedback',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onAnnotate,
        onLongPress: onOpenList,
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: (active ? const Color(0xFFF59E0B) : const Color(0xFFFBBF24))
                .withValues(alpha: active ? 0.34 : 0.14),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: const Color(0xFFFBBF24).withValues(alpha: active ? 0.95 : 0.45),
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                Icons.draw_rounded,
                size: 15,
                color: active ? const Color(0xFFFDE68A) : const Color(0xFFFCD34D),
              ),
              if (count > 0)
                Positioned(
                  top: 1,
                  right: 1,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 12, minHeight: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: Colors.black.withValues(alpha: 0.55)),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      count > 99 ? '99+' : '$count',
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 8,
                        height: 1.0,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (compact) return annotate;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        annotate,
        if (count > 0) ...[
          const SizedBox(width: 2),
          Tooltip(
            message: 'Vibe Fix List ($count)',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpenList,
              child: Container(
                width: 22,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                ),
                child: const Icon(
                  Icons.format_list_bulleted_rounded,
                  size: 14,
                  color: Colors.white70,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Frame annotation overlay
// ---------------------------------------------------------------------------

class VibeFeedbackOverlay extends StatefulWidget {
  final VibeFeedbackController controller;
  final double currentSeconds;
  final ValueChanged<VibeFeedbackItem> onSave;
  final VoidCallback onClose;
  final VoidCallback? onOpenFixList;
  final ValueChanged<String>? onSendToAgent;

  const VibeFeedbackOverlay({
    super.key,
    required this.controller,
    required this.currentSeconds,
    required this.onSave,
    required this.onClose,
    this.onOpenFixList,
    this.onSendToAgent,
  });

  @override
  State<VibeFeedbackOverlay> createState() => _VibeFeedbackOverlayState();
}

class _VibeFeedbackOverlayState extends State<VibeFeedbackOverlay> {
  final List<VibeShape> _draftShapes = <VibeShape>[];
  VibeShape? _liveShape;
  Offset? _dragStart;
  VibeShapeTool _tool = VibeShapeTool.circle;
  Size _canvasSize = Size.zero;

  bool _composerOpen = false;
  double _composerSeconds = 0;
  String _composerCategory = 'General';
  final TextEditingController _noteController = TextEditingController();
  final FocusNode _noteFocus = FocusNode();
  final FocusNode _escapeFocus = FocusNode();
  late bool _wasActive;

  @override
  void initState() {
    super.initState();
    _wasActive = widget.controller.annotating;
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant VibeFeedbackOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _wasActive = widget.controller.annotating;
    }
  }

  void _onControllerChanged() {
    final active = widget.controller.annotating;
    if (active && !_wasActive) {
      _clearDraft(clearComposer: true);
      _escapeFocus.requestFocus();
    }
    if (!active && _wasActive) {
      _clearDraft(clearComposer: true);
    }
    _wasActive = active;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _noteController.dispose();
    _noteFocus.dispose();
    _escapeFocus.dispose();
    super.dispose();
  }

  void _clearDraft({bool clearComposer = false}) {
    if (_draftShapes.isEmpty &&
        _liveShape == null &&
        (!clearComposer || !_composerOpen)) {
      return;
    }
    _draftShapes.clear();
    _liveShape = null;
    _dragStart = null;
    if (clearComposer) {
      _composerOpen = false;
      _composerCategory = 'General';
      _noteController.clear();
    }
    if (mounted) setState(() {});
  }

  void _exitAnnotation({bool commitComposer = false}) {
    if (commitComposer && _composerOpen && _noteController.text.trim().isNotEmpty) {
      _commitComposer();
    }
    _clearDraft(clearComposer: true);
    widget.controller.setAnnotating(false);
    widget.onClose();
  }

  Offset _normalize(Offset local) {
    final w = _canvasSize.width <= 0 ? 1.0 : _canvasSize.width;
    final h = _canvasSize.height <= 0 ? 1.0 : _canvasSize.height;
    return Offset(
      (local.dx / w).clamp(0.0, 1.0).toDouble(),
      (local.dy / h).clamp(0.0, 1.0).toDouble(),
    );
  }

  void _onPanStart(DragStartDetails details) {
    final p = _normalize(details.localPosition);
    setState(() {
      _dragStart = p;
      _liveShape = VibeShape(tool: _tool, points: <Offset>[p, p]);
    });
  }

  void _onPanUpdate(DragUpdateDetails details) {
    final start = _dragStart;
    if (start == null) return;
    final p = _normalize(details.localPosition);
    setState(() {
      if (_tool == VibeShapeTool.freehand) {
        final existing = _liveShape?.points ?? <Offset>[start];
        _liveShape = VibeShape(
          tool: _tool,
          points: <Offset>[...existing, p],
        );
      } else {
        _liveShape = VibeShape(tool: _tool, points: <Offset>[start, p]);
      }
    });
  }

  void _onPanEnd(DragEndDetails details) {
    final live = _liveShape;
    _liveShape = null;
    _dragStart = null;
    if (live == null || live.points.length < 2) {
      setState(() {});
      return;
    }
    final a = live.points.first;
    final b = live.points.last;
    final distance = (b - a).distance;
    if (live.tool != VibeShapeTool.freehand && distance < 0.012) {
      setState(() {});
      return;
    }
    setState(() {
      _draftShapes.add(live);
      _composerOpen = true;
      _composerSeconds = widget.currentSeconds;
    });
    _focusNoteAfterFrame();
  }

  void _focusNoteAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_composerOpen) return;
      _noteFocus.requestFocus();
    });
  }

  void _openComposer() {
    setState(() {
      _composerOpen = true;
      _composerSeconds = widget.currentSeconds;
    });
    _focusNoteAfterFrame();
  }

  void _cancelComposer() {
    setState(() {
      _composerOpen = false;
      _composerCategory = 'General';
      _noteController.clear();
      _draftShapes.clear();
    });
    _escapeFocus.requestFocus();
  }

  void _commitComposer() {
    final note = _noteController.text.trim();
    if (note.isEmpty) return;
    final item = VibeFeedbackItem(
      id: widget.controller.nextId(),
      seconds: _composerSeconds,
      category: _composerCategory,
      note: note,
      shapes: List<VibeShape>.unmodifiable(_draftShapes),
    );
    widget.onSave(item);
    setState(() {
      _composerOpen = false;
      _composerCategory = 'General';
      _noteController.clear();
      _draftShapes.clear();
    });
    _escapeFocus.requestFocus();
  }

  void _undo() {
    if (_draftShapes.isEmpty) return;
    setState(() {
      _draftShapes.removeLast();
    });
  }

  void _clearShapes() {
    if (_draftShapes.isEmpty && _liveShape == null) return;
    setState(() {
      _draftShapes.clear();
      _liveShape = null;
      _dragStart = null;
    });
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      if (_composerOpen) {
        _cancelComposer();
      } else {
        _exitAnnotation();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final active = widget.controller.annotating;
        final replay = widget.controller.replayShapes;
        return LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(
              constraints.maxWidth.isFinite ? constraints.maxWidth : 0.0,
              constraints.maxHeight.isFinite ? constraints.maxHeight : 0.0,
            );
            _canvasSize = size;

            if (!active) {
              if (replay.isEmpty) return const SizedBox.shrink();
              return IgnorePointer(
                child: CustomPaint(
                  size: size,
                  painter: VibeShapePainter(shapes: replay, faded: true),
                ),
              );
            }

            final draft = <VibeShape>[
              ..._draftShapes,
              if (_liveShape != null) _liveShape!,
            ];

            return Focus(
              focusNode: _escapeFocus,
              autofocus: true,
              onKeyEvent: _onKeyEvent,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: _onPanStart,
                    onPanUpdate: _onPanUpdate,
                    onPanEnd: _onPanEnd,
                    child: CustomPaint(
                      size: size,
                      painter: VibeShapePainter(shapes: draft),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    left: 6,
                    right: 76,
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: _buildToolbar(),
                    ),
                  ),
                  if (_composerOpen)
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 8,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: 400,
                            maxHeight: math.max(80.0, size.height - 54.0),
                          ),
                          child: SingleChildScrollView(
                            child: _buildComposer(),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildToolbar() {
    final canUndo = _draftShapes.isNotEmpty;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.74),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _toolButton(
              icon: Icons.radio_button_unchecked_rounded,
              tooltip: 'Circle',
              selected: _tool == VibeShapeTool.circle,
              onTap: () => setState(() => _tool = VibeShapeTool.circle),
            ),
            _toolButton(
              icon: Icons.north_east_rounded,
              tooltip: 'Arrow',
              selected: _tool == VibeShapeTool.arrow,
              onTap: () => setState(() => _tool = VibeShapeTool.arrow),
            ),
            _toolButton(
              icon: Icons.gesture_rounded,
              tooltip: 'Freehand',
              selected: _tool == VibeShapeTool.freehand,
              onTap: () => setState(() => _tool = VibeShapeTool.freehand),
            ),
            const SizedBox(width: 2),
            _toolButton(
              icon: Icons.undo_rounded,
              tooltip: 'Undo',
              enabled: canUndo,
              onTap: _undo,
            ),
            _toolButton(
              icon: Icons.delete_sweep_rounded,
              tooltip: 'Clear marks',
              enabled: canUndo || _liveShape != null,
              onTap: _clearShapes,
            ),
            _toolButton(
              icon: Icons.note_add_rounded,
              tooltip: 'Add Note (timestamp only)',
              onTap: _openComposer,
            ),
            if (widget.onOpenFixList != null)
              _toolButton(
                icon: Icons.format_list_bulleted_rounded,
                tooltip: 'Vibe Fix List',
                onTap: widget.onOpenFixList!,
              ),
            const SizedBox(width: 2),
            _toolButton(
              icon: Icons.check_rounded,
              tooltip: 'Done',
              color: const Color(0xFF34D399),
              onTap: () => _exitAnnotation(commitComposer: true),
            ),
            _toolButton(
              icon: Icons.close_rounded,
              tooltip: 'Cancel (Esc)',
              color: const Color(0xFFF87171),
              onTap: () => _exitAnnotation(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toolButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    bool selected = false,
    bool enabled = true,
    Color? color,
  }) {
    final fg = !enabled
        ? Colors.white24
        : (color ?? (selected ? const Color(0xFFFDE68A) : Colors.white70));
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: Container(
          width: 26,
          height: 26,
          margin: const EdgeInsets.symmetric(horizontal: 1),
          decoration: BoxDecoration(
            color: selected
                ? const Color(0xFFF59E0B).withValues(alpha: 0.30)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
            border: selected
                ? Border.all(color: const Color(0xFFFBBF24).withValues(alpha: 0.7))
                : null,
          ),
          child: Icon(icon, size: 15, color: fg),
        ),
      ),
    );
  }

  Widget _buildComposer() {
    final rtl = isVibeRtlText(_noteController.text);
    final hint = vibeRegionHintForShapes(_draftShapes);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF111827).withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: const Color(0xFFFBBF24).withValues(alpha: 0.55),
        ),
        boxShadow: const [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF06B6D4).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: const Color(0xFF22D3EE).withValues(alpha: 0.55),
                  ),
                ),
                child: Text(
                  '[${formatVibeTimestamp(_composerSeconds)}]',
                  style: const TextStyle(
                    fontSize: 11,
                    fontFamily: 'Consolas',
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF67E8F9),
                  ),
                ),
              ),
              if (hint != null) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    hint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10,
                      color: Colors.white60,
                    ),
                  ),
                ),
              ] else
                const Spacer(),
              Tooltip(
                message: 'Discard note (Esc)',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _cancelComposer,
                  child: const Padding(
                    padding: EdgeInsets.all(3),
                    child: Icon(Icons.close_rounded, size: 15, color: Colors.white54),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final cat in kVibeFeedbackCategories)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _composerCategory = cat),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    decoration: BoxDecoration(
                      color: _composerCategory == cat
                          ? const Color(0xFFF59E0B).withValues(alpha: 0.30)
                          : Colors.white.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: _composerCategory == cat
                            ? const Color(0xFFFBBF24).withValues(alpha: 0.85)
                            : Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Text(
                      cat,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: _composerCategory == cat
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: _composerCategory == cat
                            ? const Color(0xFFFDE68A)
                            : Colors.white70,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.numpadEnter) &&
                  !HardwareKeyboard.instance.isShiftPressed) {
                _commitComposer();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: TextField(
              controller: _noteController,
              focusNode: _noteFocus,
              minLines: 1,
              maxLines: 2,
              textInputAction: TextInputAction.done,
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              textAlign: rtl ? TextAlign.right : TextAlign.left,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _commitComposer(),
              style: const TextStyle(
                fontSize: 12.5,
                color: Colors.white,
              ),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: Colors.black.withValues(alpha: 0.38),
                hintText: rtl
                    ? 'Note likhein (Urdu / English)...'
                    : 'Describe the fix...',
                hintStyle: const TextStyle(fontSize: 12, color: Colors.white38),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: BorderSide(
                    color: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: BorderSide(
                    color: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(
                    color: Color(0xFFFBBF24),
                    width: 1.2,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _cancelComposer,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: const Size(0, 26),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Cancel',
                  style: TextStyle(fontSize: 11, color: Colors.white60),
                ),
              ),
              const SizedBox(width: 4),
              FilledButton(
                onPressed: _noteController.text.trim().isEmpty
                    ? null
                    : _commitComposer,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: const Size(0, 26),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: const Color(0xFFF59E0B),
                  foregroundColor: Colors.black,
                ),
                child: const Text(
                  'Save',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Fix List dialog
// ---------------------------------------------------------------------------

Future<void> showVibeFixListDialog(
  BuildContext context, {
  required List<VibeFeedbackItem> items,
  required ValueChanged<List<VibeFeedbackItem>> onItemsChanged,
  required ValueChanged<VibeFeedbackItem> onSeekItem,
  ValueChanged<String>? onSendToAgent,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => VibeFeedbackFixListDialog(
      items: items,
      onItemsChanged: onItemsChanged,
      onSeekItem: onSeekItem,
      onSendToAgent: onSendToAgent,
    ),
  );
}

class VibeFeedbackFixListDialog extends StatefulWidget {
  final List<VibeFeedbackItem> items;
  final ValueChanged<List<VibeFeedbackItem>> onItemsChanged;
  final ValueChanged<VibeFeedbackItem> onSeekItem;
  final ValueChanged<String>? onSendToAgent;

  const VibeFeedbackFixListDialog({
    super.key,
    required this.items,
    required this.onItemsChanged,
    required this.onSeekItem,
    this.onSendToAgent,
  });

  @override
  State<VibeFeedbackFixListDialog> createState() =>
      _VibeFeedbackFixListDialogState();
}

class _VibeFeedbackFixListDialogState extends State<VibeFeedbackFixListDialog> {
  late List<VibeFeedbackItem> _items;
  String? _editingId;
  TextEditingController? _editController;
  String _editCategory = 'General';
  String? _flash;

  @override
  void initState() {
    super.initState();
    _items = List<VibeFeedbackItem>.of(widget.items)
      ..sort((a, b) => a.seconds.compareTo(b.seconds));
  }

  @override
  void dispose() {
    _editController?.dispose();
    super.dispose();
  }

  void _notifyChanged() {
    _items.sort((a, b) => a.seconds.compareTo(b.seconds));
    widget.onItemsChanged(List<VibeFeedbackItem>.of(_items));
  }

  void _beginEdit(VibeFeedbackItem item) {
    _editController?.dispose();
    _editController = TextEditingController(text: item.note);
    setState(() {
      _editingId = item.id;
      _editCategory = item.category;
      _flash = null;
    });
  }

  void _cancelEdit() {
    _editController?.dispose();
    _editController = null;
    setState(() {
      _editingId = null;
    });
  }

  void _saveEdit(String id) {
    final text = _editController?.text.trim() ?? '';
    if (text.isEmpty) return;
    setState(() {
      final idx = _items.indexWhere((e) => e.id == id);
      if (idx >= 0) {
        _items[idx] = _items[idx].copyWith(note: text, category: _editCategory);
      }
      _editingId = null;
      _editController?.dispose();
      _editController = null;
    });
    _notifyChanged();
  }

  void _delete(String id) {
    setState(() {
      _items.removeWhere((e) => e.id == id);
      if (_editingId == id) {
        _editingId = null;
        _editController?.dispose();
        _editController = null;
      }
    });
    _notifyChanged();
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141920),
        title: const Text(
          'Clear all Vibe Feedback?',
          style: TextStyle(fontSize: 15, color: Colors.white),
        ),
        content: const Text(
          'This removes all saved annotated notes from this session.',
          style: TextStyle(fontSize: 12.5, color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _items.clear();
      _editingId = null;
      _editController?.dispose();
      _editController = null;
      _flash = 'Cleared all feedback';
    });
    _notifyChanged();
  }

  Future<void> _copyText(String text, String label) async {
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _flash = '$label copied');
  }

  void _seekToItem(VibeFeedbackItem item) {
    Navigator.of(context).pop();
    widget.onSeekItem(item);
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.78;
    return Dialog(
      backgroundColor: const Color(0xFF0F141B),
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560, maxHeight: maxH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.draw_rounded,
                    size: 18,
                    color: Color(0xFFFBBF24),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Vibe Fix List (${_items.length})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  if (_flash != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Text(
                        _flash!,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF34D399),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                      maxWidth: 28,
                      maxHeight: 28,
                    ),
                    padding: EdgeInsets.zero,
                    tooltip: 'Close',
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 17,
                      color: Colors.white60,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Divider(
              height: 1,
              color: Colors.white.withValues(alpha: 0.10),
            ),
            Flexible(
              child: _items.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 18, vertical: 28),
                      child: Text(
                        'No feedback yet.\nClose this panel, tap the draw button on the preview, '
                        'mark the frame and add a note.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: Colors.white54),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      itemCount: _items.length,
                      separatorBuilder: (_, __) => Divider(
                        height: 1,
                        color: Colors.white.withValues(alpha: 0.06),
                      ),
                      itemBuilder: (context, index) =>
                          _buildItemRow(_items[index]),
                    ),
            ),
            Divider(
              height: 1,
              color: Colors.white.withValues(alpha: 0.10),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 6,
                children: [
                  TextButton.icon(
                    onPressed: _items.isEmpty
                        ? null
                        : () => _copyText(
                              buildVibePlainList(_items),
                              'Fix list',
                            ),
                    icon: const Icon(Icons.copy_rounded, size: 14),
                    label: const Text(
                      'Copy List',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _items.isEmpty
                        ? null
                        : () => _copyText(
                              buildVibeAgentPrompt(_items),
                              'AI agent prompt',
                            ),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 14),
                    label: const Text(
                      'Copy for AI Agent',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 6,
                      ),
                    ),
                  ),
                  if (widget.onSendToAgent != null)
                    OutlinedButton.icon(
                      onPressed: _items.isEmpty
                          ? null
                          : () {
                              final prompt = buildVibeAgentPrompt(_items);
                              final navigator = Navigator.of(context);
                              widget.onSendToAgent!.call(prompt);
                              navigator.pop();
                            },
                      icon: const Icon(Icons.send_rounded, size: 14),
                      label: const Text(
                        'Send to AI Agent',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                      ),
                    ),
                  TextButton.icon(
                    onPressed: _items.isEmpty ? null : _clearAll,
                    icon: const Icon(Icons.delete_forever_rounded, size: 14),
                    label: const Text(
                      'Clear All',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFF87171),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemRow(VibeFeedbackItem item) {
    final editing = _editingId == item.id;
    final rtl = isVibeRtlText(editing ? (_editController?.text ?? '') : item.note);
    final hint = item.regionHint;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Tooltip(
            message: 'Seek to ${item.timestampLabel} and show mark',
            child: InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: () => _seekToItem(item),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF06B6D4).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: const Color(0xFF22D3EE).withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  item.timestampLabel,
                  style: const TextStyle(
                    fontSize: 11,
                    fontFamily: 'Consolas',
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF67E8F9),
                    decoration: TextDecoration.underline,
                    decorationColor: Color(0x8067E8F9),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: editing
                ? _buildEditRow(item)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 5,
                        runSpacing: 3,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              item.category,
                              style: const TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFFBBF24),
                              ),
                            ),
                          ),
                          if (hint != null)
                            Text(
                              '($hint)',
                              style: const TextStyle(
                                fontSize: 9.5,
                                color: Colors.white54,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Align(
                        alignment: rtl
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Directionality(
                          textDirection:
                              rtl ? TextDirection.rtl : TextDirection.ltr,
                          child: Text(
                            item.note,
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: 1.35,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          const SizedBox(width: 4),
          if (!editing) ...[
            _rowIconButton(
              icon: Icons.edit_rounded,
              tooltip: 'Edit',
              color: Colors.white60,
              onTap: () => _beginEdit(item),
            ),
            _rowIconButton(
              icon: Icons.delete_outline_rounded,
              tooltip: 'Delete',
              color: const Color(0xFFF87171),
              onTap: () => _delete(item.id),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEditRow(VibeFeedbackItem item) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: kVibeFeedbackCategories.contains(_editCategory)
                    ? _editCategory
                    : 'General',
                isDense: true,
                dropdownColor: const Color(0xFF141920),
                style: const TextStyle(
                  fontSize: 10.5,
                  color: Color(0xFFFBBF24),
                  fontWeight: FontWeight.w700,
                ),
                items: [
                  for (final c in kVibeFeedbackCategories)
                    DropdownMenuItem<String>(
                      value: c,
                      child: Text(c),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _editCategory = v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        TextField(
          controller: _editController,
          autofocus: true,
          minLines: 1,
          maxLines: 2,
          textDirection: isVibeRtlText(_editController?.text ?? '')
              ? TextDirection.rtl
              : TextDirection.ltr,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _saveEdit(item.id),
          style: const TextStyle(fontSize: 12.5, color: Colors.white),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: Colors.black.withValues(alpha: 0.35),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide:
                  BorderSide(color: Colors.white.withValues(alpha: 0.2)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide:
                  BorderSide(color: Colors.white.withValues(alpha: 0.2)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6),
              borderSide: const BorderSide(color: Color(0xFFFBBF24)),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: _cancelEdit,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 26),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              ),
              child: const Text('Cancel', style: TextStyle(fontSize: 11)),
            ),
            const SizedBox(width: 4),
            FilledButton(
              onPressed: () => _saveEdit(item.id),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 26),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                backgroundColor: const Color(0xFFF59E0B),
                foregroundColor: Colors.black,
              ),
              child: const Text(
                'Save',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _rowIconButton({
    required IconData icon,
    required String tooltip,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon, size: 15, color: color),
        ),
      ),
    );
  }
}
