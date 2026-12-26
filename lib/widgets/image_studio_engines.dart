// Image Studio Pro — lib/widgets/image_studio_engines.dart
// Curves, Liquify, 52+ Custom Pattern GPU Cache, Content-Aware Healing, Brand Kit, QR, Circular Seal & PDF
part of 'image_editor_studio.dart';

/// Shared Photoshop-Style Keyboard Arrow Key Stepper for ALL Editable Numeric Boxes:
/// - Up / Right Arrow: +10 (or +0.10 on small fractional sliders like Line Space)
/// - Down / Left Arrow: -10
/// - Shift + Arrow: ±20 (Double step)
/// - Alt + Arrow: ±1 (Fine 1px / 1% precision)
KeyEventResult _handlePsNumericArrowKey({
  required KeyEvent event,
  required TextEditingController controller,
  required double fallbackValue,
  required double min,
  required double max,
  required ValueChanged<double> onValueStepped,
  bool isFractionPercent = false,
  bool allowDecimals = false,
  double normalStep = 10.0,
  double shiftStep = 20.0,
  double altStep = 1.0,
  VoidCallback? onEscape,
  VoidCallback? onSubmit,
}) {
  if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
    return KeyEventResult.ignored;
  }
  final key = event.logicalKey;
  if (key == LogicalKeyboardKey.escape && onEscape != null) {
    onEscape();
    return KeyEventResult.handled;
  }
  if ((key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter) &&
      onSubmit != null) {
    if (event is KeyDownEvent) onSubmit();
    return KeyEventResult.handled;
  }
  final bool isIncrease = key == LogicalKeyboardKey.arrowUp ||
      key == LogicalKeyboardKey.arrowRight;
  final bool isDecrease = key == LogicalKeyboardKey.arrowDown ||
      key == LogicalKeyboardKey.arrowLeft;
  if (!isIncrease && !isDecrease) return KeyEventResult.ignored;

  final bool isShift = HardwareKeyboard.instance.isShiftPressed;
  final bool isAlt = HardwareKeyboard.instance.isAltPressed;

  final cleaned = controller.text
      .trim()
      .replaceAll('%', '')
      .replaceAll('px', '')
      .replaceAll('°', '')
      .replaceAll('x', '')
      .replaceAll('X', '')
      .replaceAll('×', '')
      .replaceAll(',', '.')
      .trim();
  final double curDisplay = double.tryParse(cleaned) ??
      (isFractionPercent ? fallbackValue * 100.0 : fallbackValue);

  final double step = isShift ? shiftStep : (isAlt ? altStep : normalStep);
  final double minDisplay = isFractionPercent ? (min * 100.0) : min;
  final double maxDisplay = isFractionPercent ? (max * 100.0) : max;
  double nextDisplay =
      (curDisplay + (isIncrease ? step : -step)).clamp(minDisplay, maxDisplay);
  nextDisplay = (nextDisplay * 100.0).roundToDouble() / 100.0;

  final String formatted;
  if (!allowDecimals || isFractionPercent || step >= 1.0) {
    formatted = nextDisplay.round().toString();
  } else {
    final s = nextDisplay.toStringAsFixed(2);
    if (s.endsWith('.00')) {
      formatted = s.substring(0, s.length - 3);
    } else if (s.endsWith('0')) {
      formatted = s.substring(0, s.length - 1);
    } else {
      formatted = s;
    }
  }

  controller.value = TextEditingValue(
    text: formatted,
    selection: TextSelection(baseOffset: 0, extentOffset: formatted.length),
  );

  final double nextInternal =
      (isFractionPercent ? (nextDisplay / 100.0) : nextDisplay).clamp(min, max);
  onValueStepped(nextInternal);
  return KeyEventResult.handled;
}

/// Photoshop-Style Click-to-Type + Arrow-Key Stepping + Resettable Editable Numeric Value Box (used by ALL 125+ sliders!)
class _PsEditableNumericBox extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final String? suffix;
  final String displayText;
  final ValueChanged<double> onCommit;
  final ValueChanged<double>? onStepChange;
  final VoidCallback? onStepStart;
  final VoidCallback? onCancel;
  final double? resetValue;
  final ValueChanged<double>? onReset;

  const _PsEditableNumericBox({
    required this.value,
    required this.min,
    required this.max,
    required this.suffix,
    required this.displayText,
    required this.onCommit,
    this.onStepChange,
    this.onStepStart,
    this.onCancel,
    this.resetValue,
    this.onReset,
  });

  @override
  State<_PsEditableNumericBox> createState() => _PsEditableNumericBoxState();
}

class _PsEditableNumericBoxState extends State<_PsEditableNumericBox> {
  bool _editing = false;
  bool _cancelled = false;
  bool _stepUndoPushed = false;
  late double _capturedInitialValue;
  late final TextEditingController _ctrl;
  late final FocusNode _focus;

  bool get _isFractionPercent => widget.suffix == '%' && widget.max <= 10.0;

  double get _effectiveResetValue =>
      (widget.resetValue ?? _capturedInitialValue).clamp(widget.min, widget.max);

  bool get _canReset => (widget.value - _effectiveResetValue).abs() > 0.004;

  @override
  void initState() {
    super.initState();
    _capturedInitialValue = widget.value.clamp(widget.min, widget.max);
    _ctrl = TextEditingController();
    _focus = FocusNode(
      debugLabel: 'PsNumericBoxInput',
      onKeyEvent: _onBoxKeyEvent,
    );
    _focus.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(covariant _PsEditableNumericBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.resetValue == null &&
        (oldWidget.min != widget.min ||
            oldWidget.max != widget.max ||
            oldWidget.suffix != widget.suffix)) {
      _capturedInitialValue = widget.value.clamp(widget.min, widget.max);
      if (_editing) {
        _cancelled = true;
        _editing = false;
      }
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChange);
    _focus.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  KeyEventResult _onBoxKeyEvent(FocusNode _, KeyEvent ev) {
    final bool isFracPct = _isFractionPercent;
    final bool isSmallCount = widget.suffix == '×';
    final bool isSmallFrac = !isFracPct &&
        !isSmallCount &&
        (widget.max - widget.min) <= 10.0 &&
        widget.suffix != 'px' &&
        widget.suffix != '%';

    return _handlePsNumericArrowKey(
      event: ev,
      controller: _ctrl,
      fallbackValue: widget.value,
      min: widget.min,
      max: widget.max,
      isFractionPercent: isFracPct,
      allowDecimals: isSmallFrac,
      normalStep: isSmallCount ? 1.0 : (isSmallFrac ? 0.10 : 10.0),
      shiftStep: isSmallCount ? 2.0 : (isSmallFrac ? 0.20 : 20.0),
      altStep: isSmallCount ? 1.0 : (isSmallFrac ? 0.01 : 1.0),
      onEscape: _cancelEditing,
      onSubmit: _commitText,
      onValueStepped: (nextVal) {
        if (!_stepUndoPushed) {
          _stepUndoPushed = true;
          widget.onStepStart?.call();
        }
        if (widget.onStepChange != null) {
          widget.onStepChange!(nextVal);
        } else {
          widget.onCommit(nextVal);
        }
      },
    );
  }

  String _rawEditableString() {
    if (_isFractionPercent) {
      return (widget.value * 100).round().toString();
    }
    if (widget.value.abs() < 10 &&
        widget.suffix != 'px' &&
        widget.suffix != '%' &&
        widget.suffix != '×') {
      final s = widget.value.toStringAsFixed(2);
      if (s.endsWith('.00')) return s.substring(0, s.length - 3);
      if (s.endsWith('0')) return s.substring(0, s.length - 1);
      return s;
    }
    return widget.value.round().toString();
  }

  void _startEditing() {
    final raw = _rawEditableString();
    _cancelled = false;
    _stepUndoPushed = false;
    _ctrl.value = TextEditingValue(
      text: raw,
      selection: TextSelection(baseOffset: 0, extentOffset: raw.length),
    );
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _onFocusChange() {
    if (!_focus.hasFocus && _editing) {
      if (_cancelled) {
        setState(() => _editing = false);
      } else {
        _commitText();
      }
    }
  }

  void _commitText() {
    if (!_editing) return;
    final cleaned = _ctrl.text
        .trim()
        .replaceAll('%', '')
        .replaceAll('px', '')
        .replaceAll('°', '')
        .replaceAll('x', '')
        .replaceAll('X', '')
        .replaceAll('×', '')
        .replaceAll(',', '.')
        .trim();
    final parsed = double.tryParse(cleaned);
    setState(() => _editing = false);
    if (parsed != null) {
      final scaled = _isFractionPercent ? (parsed / 100.0) : parsed;
      final clamped = scaled.clamp(widget.min, widget.max);
      if ((clamped - widget.value).abs() > 0.0001) {
        widget.onCommit(clamped);
      }
    }
  }

  void _cancelEditing() {
    _cancelled = true;
    setState(() => _editing = false);
    widget.onCancel?.call();
  }

  String _formatValForTooltip(double v) {
    if (_isFractionPercent) return '${(v * 100).round()}%';
    if (v.abs() < 10 &&
        widget.suffix != 'px' &&
        widget.suffix != '%' &&
        widget.suffix != '×') {
      return '${v.toStringAsFixed(2)}${widget.suffix ?? ''}';
    }
    return '${v.round()}${widget.suffix ?? ''}';
  }

  void _triggerReset() {
    final target = _effectiveResetValue;
    if (_editing) {
      _cancelled = true;
      setState(() => _editing = false);
    }
    if (widget.onReset != null) {
      widget.onReset!(target);
    } else {
      widget.onCommit(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget valueBox = _editing
        ? Container(
            width: 48,
            height: 20,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF141518),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0xFF3B82F6), width: 1.2),
            ),
            child: TextField(
              controller: _ctrl,
              focusNode: _focus,
              autofocus: true,
              textAlign: TextAlign.right,
              keyboardType: const TextInputType.numberWithOptions(
                signed: true,
                decimal: true,
              ),
              style: const TextStyle(
                fontSize: 9.8,
                fontFamily: 'Consolas',
                color: Color(0xFFE5E7EB),
              ),
              cursorColor: const Color(0xFF60A5FA),
              cursorWidth: 1.4,
              decoration: const InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.only(bottom: 10),
              ),
              onSubmitted: (_) => _commitText(),
            ),
          )
        : Tooltip(
            message:
                'Click to type & press Enter • ↑↓←→ ±10 • Shift ±20 • Alt ±1',
            waitDuration: const Duration(milliseconds: 500),
            child: MouseRegion(
              cursor: SystemMouseCursors.text,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _startEditing,
                child: Container(
                  width: 48,
                  height: 20,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF18191C),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: const Color(0xFF2A2D34)),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      widget.displayText,
                      style: const TextStyle(
                        fontSize: 9.8,
                        fontFamily: 'Consolas',
                        color: Color(0xFFE5E7EB),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

    final bool canReset = _canReset;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        valueBox,
        const SizedBox(width: 2),
        Tooltip(
          message: canReset
              ? 'Reset to ${_formatValForTooltip(_effectiveResetValue)}'
              : 'Default (${_formatValForTooltip(_effectiveResetValue)})',
          waitDuration: const Duration(milliseconds: 350),
          child: MouseRegion(
            cursor:
                canReset ? SystemMouseCursors.click : SystemMouseCursors.basic,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: canReset ? _triggerReset : null,
              child: Container(
                width: 17,
                height: 18,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: canReset
                      ? const Color(0xFF2563EB).withAlpha(36)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(
                    color: canReset
                        ? const Color(0xFF60A5FA).withAlpha(110)
                        : Colors.transparent,
                    width: 0.7,
                  ),
                ),
                child: Icon(
                  Icons.replay_rounded,
                  size: 11,
                  color: canReset
                      ? const Color(0xFF93C5FD)
                      : const Color(0xFF4B5563).withAlpha(90),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shared Multi-Stop Gradient Presets & Color Sampler used across Gradient Tool, Canvas BG, FX Overlay & Text Gradient!
class _PsGradientPresetItem {
  final String name;
  final List<Color> colors;
  final List<double> stops;
  final String style;
  const _PsGradientPresetItem({
    required this.name,
    required this.colors,
    required this.stops,
    this.style = 'linear',
  });
}

class _PsMultiStopGradHelper {
  static const List<_PsGradientPresetItem> presets = [
    _PsGradientPresetItem(
      name: 'Cyber Neon',
      colors: [Color(0xFF06B6D4), Color(0xFF7C3AED)],
      stops: [0.0, 1.0],
      style: 'linear',
    ),
    _PsGradientPresetItem(
      name: 'Sunset Glow',
      colors: [Color(0xFFF97316), Color(0xFFFACC15), Color(0xFFEC4899)],
      stops: [0.0, 0.5, 1.0],
      style: 'linear',
    ),
    _PsGradientPresetItem(
      name: 'Royal Gold',
      colors: [Color(0xFFFEF08A), Color(0xFFF59E0B), Color(0xFFB45309)],
      stops: [0.0, 0.5, 1.0],
      style: 'linear',
    ),
    _PsGradientPresetItem(
      name: 'Rainbow Pro',
      colors: [
        Color(0xFFEF4444),
        Color(0xFFF59E0B),
        Color(0xFF22C55E),
        Color(0xFF06B6D4),
        Color(0xFFA855F7),
      ],
      stops: [0.0, 0.25, 0.5, 0.75, 1.0],
      style: 'linear',
    ),
    _PsGradientPresetItem(
      name: 'Deep Ocean',
      colors: [Color(0xFF0EA5E9), Color(0xFF1D4ED8), Color(0xFF0F172A)],
      stops: [0.0, 0.45, 1.0],
      style: 'radial',
    ),
    _PsGradientPresetItem(
      name: 'Emerald Pro',
      colors: [Color(0xFF34D399), Color(0xFF10B981), Color(0xFF064E3B)],
      stops: [0.0, 0.5, 1.0],
      style: 'linear',
    ),
    _PsGradientPresetItem(
      name: 'Crimson Fire',
      colors: [Color(0xFFFACC15), Color(0xFFF97316), Color(0xFFEF4444), Color(0xFF450A0A)],
      stops: [0.0, 0.35, 0.70, 1.0],
      style: 'radial',
    ),
    _PsGradientPresetItem(
      name: 'Midnight',
      colors: [Color(0xFF334155), Color(0xFF1E293B), Color(0xFF020617)],
      stops: [0.0, 0.45, 1.0],
      style: 'radial',
    ),
    _PsGradientPresetItem(
      name: 'Rose Gold',
      colors: [Color(0xFFFDA4AF), Color(0xFFFDE68A), Color(0xFF9F1239)],
      stops: [0.0, 0.5, 1.0],
      style: 'linear',
    ),
    _PsGradientPresetItem(
      name: 'Aurora',
      colors: [Color(0xFF22D3EE), Color(0xFF34D399), Color(0xFFA855F7)],
      stops: [0.0, 0.5, 1.0],
      style: 'angle',
    ),
    _PsGradientPresetItem(
      name: 'Chrome',
      colors: [Color(0xFFF8FAFC), Color(0xFF94A3B8), Color(0xFF1E293B)],
      stops: [0.0, 0.5, 1.0],
      style: 'reflected',
    ),
    _PsGradientPresetItem(
      name: 'Diamond Pop',
      colors: [Color(0xFFFACC15), Color(0xFFEC4899), Color(0xFF1E1B4B)],
      stops: [0.0, 0.5, 1.0],
      style: 'diamond',
    ),
  ];

  /// Samples the interpolated color at [t] (0..1) along unsorted [colors] & [stops].
  static Color sampleColorAt(List<Color> colors, List<double> stops, double t) {
    if (colors.isEmpty) return const Color(0xFFFFFFFF);
    if (colors.length == 1 || stops.length != colors.length) return colors.first;
    final pairs = List.generate(
      colors.length,
      (i) => (c: colors[i], s: stops[i].clamp(0.0, 1.0)),
    )..sort((a, b) => a.s.compareTo(b.s));
    if (t <= pairs.first.s) return pairs.first.c;
    if (t >= pairs.last.s) return pairs.last.c;
    for (int i = 0; i < pairs.length - 1; i++) {
      if (t >= pairs[i].s && t <= pairs[i + 1].s) {
        final span = math.max(0.0001, pairs[i + 1].s - pairs[i].s);
        return Color.lerp(
          pairs[i].c,
          pairs[i + 1].c,
          ((t - pairs[i].s) / span).clamp(0.0, 1.0),
        )!;
      }
    }
    return pairs.last.c;
  }
}



/// Pure-Dart Offline Liquify / Face & Shape Warp Engine (Runs off UI thread via Isolate.run!)
class _PsLiquifyEngine {
  static Future<ui.Image> applyLiquifyWarp({
    required ui.Image sourceImage,
    required List<Offset> points,
    required double radiusImgPx,
    required double strength,
    required String mode, // 'push' | 'pinch' | 'bloat' | 'twirl'
  }) async {
    final w = sourceImage.width;
    final h = sourceImage.height;
    final bd = await sourceImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null || points.isEmpty) return sourceImage;

    final raw = Uint8List.fromList(bd.buffer.asUint8List());
    final flatPts = List<double>.filled(points.length * 2, 0.0);
    for (int i = 0; i < points.length; i++) {
      flatPts[i * 2] = points[i].dx;
      flatPts[i * 2 + 1] = points[i].dy;
    }

    final dst = await Isolate.run(() {
      final out = Uint8List.fromList(raw);
      final r = radiusImgPx.clamp(8.0, 600.0);
      final r2 = r * r;
      final str = strength.clamp(0.08, 1.0);
      final ptCount = flatPts.length ~/ 2;
      final int steps = ptCount == 1 ? 1 : ptCount - 1;

      for (int s = 0; s < steps; s++) {
        final p0x = flatPts[s * 2];
        final p0y = flatPts[s * 2 + 1];
        final p1x = ptCount == 1 ? p0x : flatPts[(s + 1) * 2];
        final p1y = ptCount == 1 ? p0y : flatPts[(s + 1) * 2 + 1];
        final mvX = p1x - p0x;
        final mvY = p1y - p0y;
        final cx = p1x;
        final cy = p1y;

        final minX = (cx - r).floor().clamp(0, w - 1);
        final maxX = (cx + r).ceil().clamp(0, w - 1);
        final minY = (cy - r).floor().clamp(0, h - 1);
        final maxY = (cy + r).ceil().clamp(0, h - 1);

        final snap = Uint8List.fromList(out);
        for (int y = minY; y <= maxY; y++) {
          final dy = y - cy;
          for (int x = minX; x <= maxX; x++) {
            final dx = x - cx;
            final d2 = dx * dx + dy * dy;
            if (d2 >= r2) continue;
            final dist = math.sqrt(d2);
            final f1 = 1.0 - (dist / r);
            final falloff = f1 * f1;

            double sx = x.toDouble();
            double sy = y.toDouble();

            if (mode == 'push') {
              sx = x - mvX * falloff * str * 0.9;
              sy = y - mvY * falloff * str * 0.9;
            } else if (mode == 'pinch') {
              final factor = 1.0 + falloff * str * 0.45;
              sx = cx + dx * factor;
              sy = cy + dy * factor;
            } else if (mode == 'bloat') {
              final factor = 1.0 - falloff * str * 0.38;
              sx = cx + dx * factor;
              sy = cy + dy * factor;
            } else if (mode == 'twirl') {
              final ang = falloff * str * 0.85;
              final ca = math.cos(ang);
              final sa = math.sin(ang);
              sx = cx + dx * ca - dy * sa;
              sy = cy + dx * sa + dy * ca;
            }

            final ix = sx.round().clamp(0, w - 1);
            final iy = sy.round().clamp(0, h - 1);
            final sOff = (iy * w + ix) * 4;
            final dOff = (y * w + x) * 4;
            out[dOff] = snap[sOff];
            out[dOff + 1] = snap[sOff + 1];
            out[dOff + 2] = snap[sOff + 2];
            out[dOff + 3] = snap[sOff + 3];
          }
        }
      }
      return out;
    });

    final comp = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      dst,
      w,
      h,
      ui.PixelFormat.rgba8888,
      (img) => comp.complete(img),
    );
    return comp.future;
  }
}

/// Authentic Adobe Photoshop + Cinematic Color-Enhancement Curves Presets!
class _PsCurvePreset {
  final String id;
  final String name;
  final List<double> master;
  final List<double> r;
  final List<double> g;
  final List<double> b;

  const _PsCurvePreset({
    required this.id,
    required this.name,
    this.master = const [0.0, 0.25, 0.50, 0.75, 1.0],
    this.r = const [0.0, 0.25, 0.50, 0.75, 1.0],
    this.g = const [0.0, 0.25, 0.50, 0.75, 1.0],
    this.b = const [0.0, 0.25, 0.50, 0.75, 1.0],
  });
}

class _PsCurvesPresets {
  static const List<_PsCurvePreset> all = [
    _PsCurvePreset(
      id: 'default',
      name: 'Default (Linear)',
    ),
    _PsCurvePreset(
      id: 'med_contrast',
      name: 'Medium Contrast (S-Curve)',
      master: [0.0, 0.19, 0.50, 0.81, 1.0],
    ),
    _PsCurvePreset(
      id: 'strong_contrast',
      name: 'Strong Contrast (Deep S)',
      master: [0.0, 0.12, 0.50, 0.88, 1.0],
    ),
    _PsCurvePreset(
      id: 'linear_contrast',
      name: 'Linear Contrast',
      master: [0.0, 0.16, 0.50, 0.84, 1.0],
    ),
    _PsCurvePreset(
      id: 'lighter',
      name: 'Lighter (Lift Midtones)',
      master: [0.0, 0.36, 0.63, 0.84, 1.0],
    ),
    _PsCurvePreset(
      id: 'darker',
      name: 'Darker (Rich Shadows)',
      master: [0.0, 0.14, 0.37, 0.67, 1.0],
    ),
    _PsCurvePreset(
      id: 'matte_film',
      name: 'Matte / Faded Film',
      master: [0.13, 0.27, 0.50, 0.77, 0.94],
      r: [0.02, 0.26, 0.52, 0.77, 1.0],
      b: [0.05, 0.28, 0.49, 0.72, 0.95],
    ),
    _PsCurvePreset(
      id: 'cross_process',
      name: 'Cross Process (Retro RGB)',
      r: [0.0, 0.15, 0.54, 0.89, 1.0],
      g: [0.0, 0.22, 0.52, 0.78, 0.96],
      b: [0.08, 0.33, 0.48, 0.67, 0.88],
    ),
    _PsCurvePreset(
      id: 'warm_golden',
      name: 'Warm Golden Glow',
      master: [0.0, 0.22, 0.53, 0.82, 1.0],
      r: [0.0, 0.29, 0.58, 0.84, 1.0],
      g: [0.0, 0.26, 0.52, 0.78, 1.0],
      b: [0.0, 0.17, 0.41, 0.68, 0.92],
    ),
    _PsCurvePreset(
      id: 'cool_teal',
      name: 'Cool Teal Cinema',
      master: [0.0, 0.18, 0.50, 0.82, 1.0],
      r: [0.0, 0.18, 0.47, 0.78, 1.0],
      g: [0.0, 0.27, 0.52, 0.77, 1.0],
      b: [0.06, 0.34, 0.56, 0.76, 0.96],
    ),
    _PsCurvePreset(
      id: 'vivid_pop',
      name: 'Punchy Vivid Pop',
      master: [0.0, 0.14, 0.52, 0.88, 1.0],
      r: [0.0, 0.23, 0.52, 0.79, 1.0],
      b: [0.0, 0.27, 0.50, 0.74, 1.0],
    ),
    _PsCurvePreset(
      id: 'soft_portrait',
      name: 'Soft Portrait Skin',
      master: [0.03, 0.31, 0.56, 0.79, 0.98],
      r: [0.0, 0.27, 0.53, 0.77, 1.0],
      b: [0.0, 0.23, 0.48, 0.73, 0.97],
    ),
    _PsCurvePreset(
      id: 'moody_dark',
      name: 'Moody Dramatic',
      master: [0.0, 0.10, 0.36, 0.72, 0.96],
      b: [0.04, 0.26, 0.49, 0.73, 0.96],
    ),
    _PsCurvePreset(
      id: 'negative',
      name: 'Color Negative (Invert)',
      master: [1.0, 0.75, 0.50, 0.25, 0.0],
    ),
  ];

  static _PsCurvePreset? byId(String id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }
}

/// Real Non-Linear Photoshop 5-Point RGB + Master Curves Engine:
/// 1) 120-FPS GPU Skia Live Preview (Exact S-Curve Overlay + Parabolic Gamma Screen/Multiply + Linear Endpoint + Alpha Preservation!)
/// 2) Exact 256-Entry Fritsch-Carlson Monotone Cubic Hermite Spline LUT on Full-Resolution Export!
class _PsCurvesEngine {
  static const List<double> _linear = [0.0, 0.25, 0.50, 0.75, 1.0];

  static bool isCurveActive(List<double> c) {
    if (c.length < 5) return false;
    for (int i = 0; i < 5; i++) {
      if ((c[i] - _linear[i]).abs() > 0.004) return true;
    }
    return false;
  }

  static bool hasAnyCurve(
    List<double> master,
    List<double> r,
    List<double> g,
    List<double> b,
  ) =>
      isCurveActive(master) ||
      isCurveActive(r) ||
      isCurveActive(g) ||
      isCurveActive(b);

  /// Fritsch-Carlson Monotone Cubic Hermite Spline evaluation at [x] in [0.0, 1.0].
  static double evalMonotoneCubic(List<double> y, double x) {
    final xv = x.clamp(0.0, 1.0);
    if (y.length < 5) return xv;
    const h = 0.25;
    final d = List<double>.generate(4, (i) => (y[i + 1] - y[i]) / h);
    final m = List<double>.filled(5, 0.0);
    m[0] = d[0];
    m[4] = d[3];
    for (int i = 1; i < 4; i++) {
      if (d[i - 1] * d[i] <= 0.0) {
        m[i] = 0.0;
      } else {
        m[i] = 2.0 / (1.0 / d[i - 1] + 1.0 / d[i]);
      }
    }
    for (int i = 0; i < 4; i++) {
      if (d[i].abs() < 1e-6) {
        m[i] = 0.0;
        m[i + 1] = 0.0;
      } else {
        final a = m[i] / d[i];
        final b = m[i + 1] / d[i];
        final s2 = a * a + b * b;
        if (s2 > 9.0) {
          final tau = 3.0 / math.sqrt(s2);
          m[i] = tau * a * d[i];
          m[i + 1] = tau * b * d[i];
        }
      }
    }
    final seg = (xv / h).floor().clamp(0, 3);
    final t = ((xv - seg * h) / h).clamp(0.0, 1.0);
    final t2 = t * t;
    final t3 = t2 * t;
    final h00 = 2.0 * t3 - 3.0 * t2 + 1.0;
    final h10 = t3 - 2.0 * t2 + t;
    final h01 = -2.0 * t3 + 3.0 * t2;
    final h11 = t3 - t2;
    return (h00 * y[seg] + h10 * h * m[seg] + h01 * y[seg + 1] + h11 * h * m[seg + 1])
        .clamp(0.0, 1.0);
  }

  static Uint8List buildComposedChannelLut(
    List<double> master,
    List<double> channel,
  ) {
    final lut = Uint8List(256);
    final hasM = isCurveActive(master);
    final hasC = isCurveActive(channel);
    for (int v = 0; v < 256; v++) {
      double x = v / 255.0;
      if (hasM) x = evalMonotoneCubic(master, x);
      if (hasC) x = evalMonotoneCubic(channel, x);
      lut[v] = (x * 255.0).round().clamp(0, 255);
    }
    return lut;
  }

  /// Exact 256-Level Pixel-Accurate Monotone Cubic Curves LUT Pass for Full-Res Export!
  /// Preserves transparent PNG & anti-aliased Text edges cleanly (proper premul alpha handling).
  static Future<ui.Image> applyExactCurvesLutToImage(
    ui.Image src, {
    required List<double> master,
    required List<double> r,
    required List<double> g,
    required List<double> b,
  }) async {
    if (!hasAnyCurve(master, r, g, b)) return src;
    final bd = await src.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return src;

    final lutR = buildComposedChannelLut(master, r);
    final lutG = buildComposedChannelLut(master, g);
    final lutB = buildComposedChannelLut(master, b);

    final bytes = Uint8List.fromList(bd.buffer.asUint8List());
    final len = bytes.length;
    for (int i = 0; i < len; i += 4) {
      final a = bytes[i + 3];
      if (a == 0) continue;
      if (a == 255) {
        bytes[i] = lutR[bytes[i]];
        bytes[i + 1] = lutG[bytes[i + 1]];
        bytes[i + 2] = lutB[bytes[i + 2]];
      } else {
        final ur = ((bytes[i] * 255) ~/ a).clamp(0, 255);
        final ug = ((bytes[i + 1] * 255) ~/ a).clamp(0, 255);
        final ub = ((bytes[i + 2] * 255) ~/ a).clamp(0, 255);
        bytes[i] = ((lutR[ur] * a + 127) ~/ 255).clamp(0, a);
        bytes[i + 1] = ((lutG[ug] * a + 127) ~/ 255).clamp(0, a);
        bytes[i + 2] = ((lutB[ub] * a + 127) ~/ 255).clamp(0, a);
      }
    }

    final buf = await ui.ImmutableBuffer.fromUint8List(bytes);
    final desc = ui.ImageDescriptor.raw(
      buf,
      width: src.width,
      height: src.height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await desc.instantiateCodec();
    final frame = await codec.getNextFrame();
    codec.dispose();
    desc.dispose();
    buf.dispose();
    return frame.image;
  }

  /// Fits exact GPU Skia Curves parameters (Linear b, a + Parabolic Gamma g + S-Curve s) for one composed channel!
  static ({double b, double a, double g, double s}) _fitSkiaChannel(
    List<double> master,
    List<double> channel,
  ) {
    final y = List<double>.generate(5, (i) {
      final mx = evalMonotoneCubic(master, i * 0.25);
      return evalMonotoneCubic(channel, mx);
    });
    final y0 = y[0], y1 = y[1], y2 = y[2], y3 = y[3], y4 = y[4];
    final b = y0;
    final a = y4 - y0;
    if (a.abs() < 0.08) {
      final avg = (y0 + y1 + y2 + y3 + y4) * 0.2;
      return (b: avg, a: a, g: 0.0, s: 0.0);
    }
    final u1 = ((y1 - b) / a).clamp(0.0, 1.0);
    final u2 = ((y2 - b) / a).clamp(0.0, 1.0);
    final u3 = ((y3 - b) / a).clamp(0.0, 1.0);
    final g = (4.0 * ((u2 - 0.5) * 0.72 + (((u1 + u3) * 0.5) - 0.5) * 0.28))
        .clamp(-1.85, 1.85);
    final s = (4.0 * ((u3 - u1) - 0.5)).clamp(-1.0, 1.0);
    return (b: b, a: a, g: g, s: s);
  }

  /// Renders true Non-Linear S-Curve + Gamma + Channel Slope/Lift at 120 FPS on GPU via Skia BlendModes!
  /// Preserves exact alpha of transparent PNGs, Icons, Drop Shadows & Anti-Aliased Text!
  static void paintCurvesOnCanvas(
    Canvas canvas,
    Rect docRect,
    ui.Picture compPic, {
    required List<double> master,
    required List<double> r,
    required List<double> g,
    required List<double> b,
  }) {
    final pR = _fitSkiaChannel(master, r);
    final pG = _fitSkiaChannel(master, g);
    final pB = _fitSkiaChannel(master, b);

    final toDispose = <ui.Picture>[];

    // Step 0: Promote straight RGB to opaque so Overlay / Screen / Multiply / Lift never double or clip semi-transparent alpha!
    final opRec = ui.PictureRecorder();
    final opC = Canvas(opRec, docRect);
    opC.saveLayer(
      docRect,
      Paint()
        ..colorFilter = const ColorFilter.matrix(<double>[
          1, 0, 0, 0, 0,
          0, 1, 0, 0, 0,
          0, 0, 1, 0, 0,
          0, 0, 0, 0, 255,
        ]),
    );
    opC.drawPicture(compPic);
    opC.restore();
    ui.Picture curPic = opRec.endRecording();
    toDispose.add(curPic);

    // Stage 1: True Non-Linear S-Curve / Inverse S-Curve via single Skia Overlay pass!
    if (pR.s.abs() > 0.006 || pG.s.abs() > 0.006 || pB.s.abs() > 0.006) {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec, docRect);
      c.drawPicture(curPic);
      c.saveLayer(docRect, Paint()..blendMode = BlendMode.overlay);
      c.saveLayer(
        docRect,
        Paint()
          ..colorFilter = ColorFilter.matrix(<double>[
            pR.s, 0, 0, 0, 127.5 * (1.0 - pR.s),
            0, pG.s, 0, 0, 127.5 * (1.0 - pG.s),
            0, 0, pB.s, 0, 127.5 * (1.0 - pB.s),
            0, 0, 0, 0, 255,
          ]),
      );
      c.drawPicture(curPic);
      c.restore();
      c.restore();
      curPic = rec.endRecording();
      toDispose.add(curPic);
    }

    // Stage 2A: Positive Parabolic Midtone Lift via Skia Screen pass (up to 2 passes for strong lifts!)
    double remPosR = math.max(0.0, pR.g);
    double remPosG = math.max(0.0, pG.g);
    double remPosB = math.max(0.0, pB.g);
    while (remPosR > 0.006 || remPosG > 0.006 || remPosB > 0.006) {
      final gR = remPosR.clamp(0.0, 1.0);
      final gG = remPosG.clamp(0.0, 1.0);
      final gB = remPosB.clamp(0.0, 1.0);
      remPosR = math.max(0.0, remPosR - 1.0);
      remPosG = math.max(0.0, remPosG - 1.0);
      remPosB = math.max(0.0, remPosB - 1.0);

      final rec = ui.PictureRecorder();
      final c = Canvas(rec, docRect);
      c.drawPicture(curPic);
      c.saveLayer(docRect, Paint()..blendMode = BlendMode.screen);
      c.saveLayer(
        docRect,
        Paint()
          ..colorFilter = ColorFilter.matrix(<double>[
            gR, 0, 0, 0, 0,
            0, gG, 0, 0, 0,
            0, 0, gB, 0, 0,
            0, 0, 0, 0, 255,
          ]),
      );
      c.drawPicture(curPic);
      c.restore();
      c.restore();
      curPic = rec.endRecording();
      toDispose.add(curPic);
    }

    // Stage 2B: Negative Parabolic Midtone Deepen via Skia Multiply pass!
    double remNegR = math.max(0.0, -pR.g);
    double remNegG = math.max(0.0, -pG.g);
    double remNegB = math.max(0.0, -pB.g);
    while (remNegR > 0.006 || remNegG > 0.006 || remNegB > 0.006) {
      final kR = remNegR.clamp(0.0, 1.0);
      final kG = remNegG.clamp(0.0, 1.0);
      final kB = remNegB.clamp(0.0, 1.0);
      remNegR = math.max(0.0, remNegR - 1.0);
      remNegG = math.max(0.0, remNegG - 1.0);
      remNegB = math.max(0.0, remNegB - 1.0);

      final rec = ui.PictureRecorder();
      final c = Canvas(rec, docRect);
      c.drawPicture(curPic);
      c.saveLayer(docRect, Paint()..blendMode = BlendMode.multiply);
      c.saveLayer(
        docRect,
        Paint()
          ..colorFilter = ColorFilter.matrix(<double>[
            kR, 0, 0, 0, 255.0 * (1.0 - kR),
            0, kG, 0, 0, 255.0 * (1.0 - kG),
            0, 0, kB, 0, 255.0 * (1.0 - kB),
            0, 0, 0, 0, 255,
          ]),
      );
      c.drawPicture(curPic);
      c.restore();
      c.restore();
      curPic = rec.endRecording();
      toDispose.add(curPic);
    }

    // Stage 3: Final Linear Slope/Lift (Matte Blacks, White Point, Negative Invert, RGB Balance) + Exact Alpha Restore!
    canvas.saveLayer(docRect, Paint());
    canvas.saveLayer(
      docRect,
      Paint()
        ..colorFilter = ColorFilter.matrix(<double>[
          pR.a, 0, 0, 0, pR.b * 255.0,
          0, pG.a, 0, 0, pG.b * 255.0,
          0, 0, pB.a, 0, pB.b * 255.0,
          0, 0, 0, 0, 255,
        ]),
    );
    canvas.drawPicture(curPic);
    canvas.restore();
    // Restore exact original alpha silhouette via dstIn (0% edge thickening, 100% transparent BG safe!)
    canvas.saveLayer(docRect, Paint()..blendMode = BlendMode.dstIn);
    canvas.drawPicture(compPic);
    canvas.restore();
    canvas.restore();

    for (final p in toDispose) {
      p.dispose();
    }
  }
}

/// Interactive Photoshop-Style 5-Point RGB / Master Curves Graph Widget (with Ghost Channels, Histogram & Live In/Out Readout!)
class _PsCurvesGraphWidget extends StatefulWidget {
  final List<double> points;
  final Color lineColor;
  final List<double>? ghostMaster;
  final List<double>? ghostR;
  final List<double>? ghostG;
  final List<double>? ghostB;
  final List<double> histR;
  final List<double> histG;
  final List<double> histB;
  final VoidCallback? onDragStart;
  final VoidCallback? onDoubleTapReset;
  final ValueChanged<List<double>> onChanged;

  const _PsCurvesGraphWidget({
    required this.points,
    required this.lineColor,
    this.ghostMaster,
    this.ghostR,
    this.ghostG,
    this.ghostB,
    this.histR = const [],
    this.histG = const [],
    this.histB = const [],
    this.onDragStart,
    this.onDoubleTapReset,
    required this.onChanged,
  });

  @override
  State<_PsCurvesGraphWidget> createState() => _PsCurvesGraphWidgetState();
}

class _PsCurvesGraphWidgetState extends State<_PsCurvesGraphWidget> {
  int? _dragIdx;

  static const List<String> _zoneNames = [
    'Blacks',
    'Shadows',
    'Midtones',
    'Highlights',
    'Whites',
  ];

  void _updateAt(Offset local, Size sz) {
    if (_dragIdx == null) return;
    final next = List<double>.from(widget.points);
    next[_dragIdx!] = (1.0 - (local.dy / sz.height)).clamp(0.0, 1.0);
    widget.onChanged(next);
  }

  int _nearestControlIndex(Offset local, Size sz) {
    int best = 0;
    double bestD = double.infinity;
    for (int i = 0; i < 5; i++) {
      final px = (i / 4.0) * sz.width;
      final py = (1.0 - widget.points[i]) * sz.height;
      // Bias slightly toward X column so clicking anywhere vertically above/below a zone grabs that zone cleanly!
      final dx = (px - local.dx) * 1.35;
      final dy = (py - local.dy) * 0.75;
      final dist = dx * dx + dy * dy;
      if (dist < bestD) {
        bestD = dist;
        best = i;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final activeIdx = _dragIdx;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 130,
          child: LayoutBuilder(
            builder: (_, box) {
              final sz = Size(box.maxWidth, box.maxHeight);
              return GestureDetector(
                onDoubleTap: widget.onDoubleTapReset,
                onTapDown: (d) {
                  widget.onDragStart?.call();
                  setState(() => _dragIdx = _nearestControlIndex(d.localPosition, sz));
                  _updateAt(d.localPosition, sz);
                },
                onTapUp: (_) => setState(() => _dragIdx = null),
                onPanStart: (d) {
                  widget.onDragStart?.call();
                  setState(() => _dragIdx = _nearestControlIndex(d.localPosition, sz));
                  _updateAt(d.localPosition, sz);
                },
                onPanUpdate: (d) => _updateAt(d.localPosition, sz),
                onPanEnd: (_) => setState(() => _dragIdx = null),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF141518),
                      border: Border.all(color: const Color(0xFF2D3036)),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: CustomPaint(
                      size: sz,
                      painter: _PsCurvesPainter(
                        points: widget.points,
                        lineColor: widget.lineColor,
                        activeIndex: activeIdx,
                        ghostMaster: widget.ghostMaster,
                        ghostR: widget.ghostR,
                        ghostG: widget.ghostG,
                        ghostB: widget.ghostB,
                        histR: widget.histR,
                        histG: widget.histG,
                        histB: widget.histB,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text(
                activeIdx != null
                    ? '${_zoneNames[activeIdx]}  In: ${(activeIdx * 64).clamp(0, 255)} → Out: ${(widget.points[activeIdx] * 255).round()}'
                    : 'Drag any point • Double-click graph to reset channel',
                style: TextStyle(
                  fontSize: 8.6,
                  fontFamily: activeIdx != null ? 'Consolas' : null,
                  color: activeIdx != null
                      ? const Color(0xFF60A5FA)
                      : const Color(0xFF9CA3AF),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PsCurvesPainter extends CustomPainter {
  final List<double> points;
  final Color lineColor;
  final int? activeIndex;
  final List<double>? ghostMaster;
  final List<double>? ghostR;
  final List<double>? ghostG;
  final List<double>? ghostB;
  final List<double> histR;
  final List<double> histG;
  final List<double> histB;

  const _PsCurvesPainter({
    required this.points,
    required this.lineColor,
    this.activeIndex,
    this.ghostMaster,
    this.ghostR,
    this.ghostG,
    this.ghostB,
    this.histR = const [],
    this.histG = const [],
    this.histB = const [],
  });

  void _drawSpline(Canvas canvas, Size size, List<double> yPts, Paint paint) {
    final path = Path();
    const steps = 64;
    for (int s = 0; s <= steps; s++) {
      final xFrac = s / steps;
      final yVal = _PsCurvesEngine.evalMonotoneCubic(yPts, xFrac);
      final pt = Offset(xFrac * size.width, (1.0 - yVal) * size.height);
      if (s == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Subtle Background RGB Histogram (just like Photoshop Curves!)
    if (histR.length >= 24 && histG.length >= 24 && histB.length >= 24) {
      final bw = size.width / 24.0;
      final hp = Paint()..color = Colors.white.withAlpha(22);
      for (int i = 0; i < 24; i++) {
        final avg = ((histR[i] + histG[i] + histB[i]) / 3.0).clamp(0.0, 1.0);
        if (avg > 0.01) {
          final hh = avg * size.height * 0.85;
          canvas.drawRect(
            Rect.fromLTWH(i * bw, size.height - hh, bw - 0.5, hh),
            hp,
          );
        }
      }
    }

    // 2. 4x4 Photoshop Curves Grid + Diagonal Baseline
    final gridP = Paint()
      ..color = Colors.white.withAlpha(24)
      ..strokeWidth = 0.8;
    for (int i = 1; i < 4; i++) {
      final gx = size.width * (i / 4.0);
      final gy = size.height * (i / 4.0);
      canvas.drawLine(Offset(gx, 0), Offset(gx, size.height), gridP);
      canvas.drawLine(Offset(0, gy), Offset(size.width, gy), gridP);
    }
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, 0),
      Paint()
        ..color = Colors.white.withAlpha(40)
        ..strokeWidth = 1.0,
    );

    // 3. Ghost Curves for other edited channels (R, G, B, Master)
    for (final ghost in [
      (ghostMaster, const Color(0x55E5E7EB)),
      (ghostR, const Color(0x66EF4444)),
      (ghostG, const Color(0x6622C55E)),
      (ghostB, const Color(0x663B82F6)),
    ]) {
      final gp = ghost.$1;
      if (gp != null && _PsCurvesEngine.isCurveActive(gp)) {
        _drawSpline(
          canvas,
          size,
          gp,
          Paint()
            ..color = ghost.$2
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.25,
        );
      }
    }

    // 4. Active Monotone Cubic Spline (passes EXACTLY through all 5 control dots!)
    _drawSpline(
      canvas,
      size,
      points,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.1,
    );

    // 5. 5 Draggable Control Nodes (Blacks 0%, Shadows 25%, Midtones 50%, Highlights 75%, Whites 100%)
    for (int i = 0; i < 5; i++) {
      final pt = Offset((i / 4.0) * size.width, (1.0 - points[i]) * size.height);
      final isAct = activeIndex == i;
      final rad = isAct ? 5.6 : 4.2;
      canvas.drawCircle(
        pt,
        rad,
        Paint()..color = isAct ? Colors.white : lineColor,
      );
      canvas.drawCircle(
        pt,
        rad,
        Paint()
          ..color = isAct ? const Color(0xFF3B82F6) : Colors.black
          ..style = PaintingStyle.stroke
          ..strokeWidth = isAct ? 1.8 : 1.2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PsCurvesPainter old) => true;
}

/// Persistent Brand Kit Storage (Colors + Logo + 4 Brand Typography Fonts!)
class _PsBrandKitData {
  final String brandName;
  final Color primaryColor;
  final Color secondaryColor;
  final Color accentColor;
  final String? logoPath;
  final String headlineFontName;
  final String? headlineFontPath;
  final String subheadingFontName;
  final String? subheadingFontPath;
  final String bodyFontName;
  final String? bodyFontPath;
  final String accentFontName;
  final String? accentFontPath;

  const _PsBrandKitData({
    this.brandName = 'My Brand',
    this.primaryColor = const Color(0xFF0F172A),
    this.secondaryColor = const Color(0xFF1E3A8A),
    this.accentColor = const Color(0xFFFACC15),
    this.logoPath,
    this.headlineFontName = 'Segoe UI',
    this.headlineFontPath,
    this.subheadingFontName = 'Segoe UI',
    this.subheadingFontPath,
    this.bodyFontName = 'Segoe UI',
    this.bodyFontPath,
    this.accentFontName = 'Segoe UI',
    this.accentFontPath,
  });
}

class _PsBrandKitStore {
  static File get _file {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(appData, 'FFmpegStudioPro'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'image_studio_brand_kit.json'));
  }

  static _PsBrandKitData load() {
    try {
      final f = _file;
      if (!f.existsSync()) return const _PsBrandKitData();
      final m = jsonDecode(f.readAsStringSync());
      if (m is Map) {
        return _PsBrandKitData(
          brandName: (m['brandName'] ?? 'My Brand').toString(),
          primaryColor: Color((m['primaryColor'] as num?)?.toInt() ?? 0xFF0F172A),
          secondaryColor: Color((m['secondaryColor'] as num?)?.toInt() ?? 0xFF1E3A8A),
          accentColor: Color((m['accentColor'] as num?)?.toInt() ?? 0xFFFACC15),
          logoPath: m['logoPath']?.toString(),
          headlineFontName: (m['headlineFontName'] ?? 'Segoe UI').toString(),
          headlineFontPath: m['headlineFontPath']?.toString(),
          subheadingFontName: (m['subheadingFontName'] ?? 'Segoe UI').toString(),
          subheadingFontPath: m['subheadingFontPath']?.toString(),
          bodyFontName: (m['bodyFontName'] ?? 'Segoe UI').toString(),
          bodyFontPath: m['bodyFontPath']?.toString(),
          accentFontName: (m['accentFontName'] ?? 'Segoe UI').toString(),
          accentFontPath: m['accentFontPath']?.toString(),
        );
      }
    } catch (_) {}
    return const _PsBrandKitData();
  }

  static void save(_PsBrandKitData kit) {
    try {
      _file.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'brandName': kit.brandName,
          'primaryColor': kit.primaryColor.value,
          'secondaryColor': kit.secondaryColor.value,
          'accentColor': kit.accentColor.value,
          'logoPath': kit.logoPath,
          'headlineFontName': kit.headlineFontName,
          'headlineFontPath': kit.headlineFontPath,
          'subheadingFontName': kit.subheadingFontName,
          'subheadingFontPath': kit.subheadingFontPath,
          'bodyFontName': kit.bodyFontName,
          'bodyFontPath': kit.bodyFontPath,
          'accentFontName': kit.accentFontName,
          'accentFontPath': kit.accentFontPath,
        }),
        flush: true,
      );
    } catch (_) {}
  }
}

/// Persistent User-Customizable Left Toolbar Order Storage!
/// Default order places ALL 5 flyout/dropdown tools (Marquee, Pen, Path Select, Text, Shape)
/// in the RIGHT COLUMN (odd indices 1, 3, 5, 7, 9) so moving your cursor right into any
/// dropdown menu NEVER crosses another dropdown tool!
class _PsToolbarOrderStore {
  static const Set<PsTool> flyoutTools = {
    PsTool.marquee,
    PsTool.pen,
    PsTool.pathSelect,
    PsTool.text,
    PsTool.shape,
    PsTool.spotHealing,
  };

  static const List<PsTool> defaultOrder = [
    // Row 0: Left = Move (no flyout), Right = Marquee (flyout!)
    PsTool.move,
    PsTool.marquee,
    // Row 1: Left = Lasso, Right = Healing / Remove / Patch / Move (flyout!)
    PsTool.lasso,
    PsTool.spotHealing,
    // Row 2: Left = Magic Wand, Right = Pen & Curvature (flyout!)
    PsTool.magicWand,
    PsTool.pen,
    // Row 3: Left = Brush, Right = Path & Direct Select (flyout!)
    PsTool.brush,
    PsTool.pathSelect,
    // Row 4: Left = Eraser, Right = Horizontal & Vertical Type (flyout!)
    PsTool.eraser,
    PsTool.text,
    // Row 5: Left = Remove Tool (Dedicated Photoshop Object Remover!), Right = Shapes (flyout!)
    PsTool.removeTool,
    PsTool.shape,
    // Remaining single-click tools (balanced pairs)
    PsTool.crop,
    PsTool.frame,
    PsTool.eyedropper,
    PsTool.measure,
    PsTool.cloneStamp,
    PsTool.gradient,
    PsTool.paintBucket,
    PsTool.blurBrush,
    PsTool.smudge,
    PsTool.liquify,
    PsTool.dodge,
    PsTool.burn,
    PsTool.sponge,
    PsTool.hand,
    PsTool.zoom,
  ];

  static File get _file {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(appData, 'FFmpegStudioPro'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'image_studio_toolbar_order.json'));
  }

  /// Re-arranges any order so all flyout tools sit cleanly in the Right Column (odd indices)
  static List<PsTool> arrangeFlyoutsInRightColumn(List<PsTool> current) {
    final nonFlyout = current.where((t) => !flyoutTools.contains(t)).toList();
    final flyouts = current.where((t) => flyoutTools.contains(t)).toList();
    final out = <PsTool>[];
    int nf = 0, fl = 0;
    while (nf < nonFlyout.length || fl < flyouts.length) {
      if (nf < nonFlyout.length) {
        out.add(nonFlyout[nf++]); // Left column (even index)
      }
      if (fl < flyouts.length) {
        out.add(flyouts[fl++]);   // Right column (odd index)
      } else if (nf < nonFlyout.length) {
        out.add(nonFlyout[nf++]); // Right column (odd index)
      }
    }
    return out;
  }

  static List<PsTool> load() {
    try {
      final f = _file;
      if (!f.existsSync()) return List<PsTool>.from(defaultOrder);
      final raw = jsonDecode(f.readAsStringSync());
      if (raw is List) {
        final byName = {for (final t in defaultOrder) t.name: t};
        final loaded = <PsTool>[];
        for (final item in raw) {
          final hit = byName[item.toString()];
          if (hit != null && !loaded.contains(hit)) loaded.add(hit);
        }
        for (final t in defaultOrder) {
          if (!loaded.contains(t)) loaded.add(t);
        }
        return loaded;
      }
    } catch (_) {}
    return List<PsTool>.from(defaultOrder);
  }

  static void save(List<PsTool> order) {
    try {
      _file.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(order.map((e) => e.name).toList()),
        flush: true,
      );
    } catch (_) {}
  }
}

/// Real Standards-Compliant Pure-Dart QR Code Encoder (ISO/IEC 18004, Versions 1..6, EC Level M, GF(256) Reed-Solomon!)
class _PsQrMatrixGenerator {
  // Version 1..6 Level M specs: (version, size, totalDataCw, ecCwPerBlock, numBlocks)
  static const List<({int v, int sz, int dataCw, int ecPerBlk, int blocks})> _specs = [
    (v: 1, sz: 21, dataCw: 16, ecPerBlk: 10, blocks: 1),
    (v: 2, sz: 25, dataCw: 28, ecPerBlk: 16, blocks: 1),
    (v: 3, sz: 29, dataCw: 44, ecPerBlk: 26, blocks: 1),
    (v: 4, sz: 33, dataCw: 64, ecPerBlk: 18, blocks: 2),
    (v: 5, sz: 37, dataCw: 86, ecPerBlk: 24, blocks: 2),
    (v: 6, sz: 41, dataCw: 108, ecPerBlk: 16, blocks: 4),
  ];

  static const Map<int, List<int>> _alignCenters = {
    2: [6, 18],
    3: [6, 22],
    4: [6, 26],
    5: [6, 30],
    6: [6, 34],
  };

  static int _gfMul(int a, int b) {
    int res = 0;
    int aa = a;
    int bb = b;
    while (bb > 0) {
      if ((bb & 1) != 0) res ^= aa;
      aa <<= 1;
      if ((aa & 0x100) != 0) aa ^= 0x11D;
      bb >>= 1;
    }
    return res & 0xFF;
  }

  static List<int> _rsComputeEc(List<int> data, int ecLen) {
    List<int> gen = [1];
    int alphaPow = 1;
    for (int i = 0; i < ecLen; i++) {
      final next = List<int>.filled(gen.length + 1, 0);
      for (int j = 0; j < gen.length; j++) {
        next[j] ^= gen[j];
        next[j + 1] ^= _gfMul(gen[j], alphaPow);
      }
      gen = next;
      alphaPow = _gfMul(alphaPow, 2);
    }
    final rem = List<int>.filled(ecLen, 0);
    for (final b in data) {
      final factor = b ^ rem[0];
      for (int j = 0; j < ecLen - 1; j++) {
        rem[j] = rem[j + 1] ^ _gfMul(gen[j + 1], factor);
      }
      rem[ecLen - 1] = _gfMul(gen[ecLen], factor);
    }
    return rem;
  }

  /// Computes 15-bit BCH format info for Level M (00) + mask (0..7) XOR 0x5412
  static int _formatBitsLevelM(int mask) {
    final int data5 = (0x00 << 3) | (mask & 7); // Level M = 00
    int rem = data5 << 10;
    const int poly = 0x537;
    for (int bit = 14; bit >= 10; bit--) {
      if (((rem >> bit) & 1) != 0) {
        rem ^= poly << (bit - 10);
      }
    }
    return (((data5 << 10) | rem) ^ 0x5412) & 0x7FFF;
  }

  static Future<ui.Image> renderQrImage({
    required String data,
    required int sizePx,
    required Color fgColor,
    required Color bgColor,
  }) async {
    var payload = utf8.encode(data.isEmpty ? 'https://studio.pro' : data);
    // Max Level M capacity for Version 6 Byte Mode is 106 bytes
    if (payload.length > 106) {
      payload = payload.sublist(0, 106);
    }

    // Pick smallest QR Version 1..6 that fits Byte Mode (4-bit mode + 8-bit count + payload)
    var spec = _specs.last;
    for (final s in _specs) {
      if (payload.length + 2 <= s.dataCw) {
        spec = s;
        break;
      }
    }

    // 1. Build Byte Mode Bitstream (0100 + 8-bit length + bytes + terminator + pad bytes)
    final bits = <int>[];
    void pushBits(int val, int count) {
      for (int i = count - 1; i >= 0; i--) {
        bits.add((val >> i) & 1);
      }
    }
    pushBits(0x4, 4); // Byte mode indicator
    pushBits(payload.length, 8);
    for (final b in payload) {
      pushBits(b, 8);
    }
    final capBits = spec.dataCw * 8;
    final termLen = math.min(4, capBits - bits.length);
    pushBits(0, termLen);
    while (bits.length % 8 != 0) {
      bits.add(0);
    }
    final dataCodewords = <int>[];
    for (int i = 0; i < bits.length; i += 8) {
      int byte = 0;
      for (int j = 0; j < 8; j++) {
        byte = (byte << 1) | bits[i + j];
      }
      dataCodewords.add(byte);
    }
    const padSeq = [0xEC, 0x11];
    int padIdx = 0;
    while (dataCodewords.length < spec.dataCw) {
      dataCodewords.add(padSeq[padIdx++ & 1]);
    }

    // 2. Split into RS Blocks, compute Reed-Solomon EC codewords & interleave!
    final int blkDataLen = spec.dataCw ~/ spec.blocks;
    final dataBlocks = <List<int>>[];
    final ecBlocks = <List<int>>[];
    for (int b = 0; b < spec.blocks; b++) {
      final chunk = dataCodewords.sublist(b * blkDataLen, (b + 1) * blkDataLen);
      dataBlocks.add(chunk);
      ecBlocks.add(_rsComputeEc(chunk, spec.ecPerBlk));
    }
    final finalBytes = <int>[];
    for (int i = 0; i < blkDataLen; i++) {
      for (final blk in dataBlocks) {
        finalBytes.add(blk[i]);
      }
    }
    for (int i = 0; i < spec.ecPerBlk; i++) {
      for (final ec in ecBlocks) {
        finalBytes.add(ec[i]);
      }
    }

    // 3. Build Function Pattern Matrix (Finders, Separators, Alignment, Timing, Dark Module)
    final int n = spec.sz;
    final baseGrid = List.generate(n, (_) => List<bool>.filled(n, false));
    final isFunc = List.generate(n, (_) => List<bool>.filled(n, false));

    void setFunc(int x, int y, bool dark) {
      if (x < 0 || y < 0 || x >= n || y >= n) return;
      isFunc[y][x] = true;
      baseGrid[y][x] = dark;
    }

    void placeFinder(int ox, int oy) {
      for (int dy = -1; dy <= 7; dy++) {
        for (int dx = -1; dx <= 7; dx++) {
          final x = ox + dx;
          final y = oy + dy;
          if (x < 0 || y < 0 || x >= n || y >= n) continue;
          final inBox = dx >= 0 && dx <= 6 && dy >= 0 && dy <= 6;
          final border = dx == 0 || dx == 6 || dy == 0 || dy == 6;
          final core = dx >= 2 && dx <= 4 && dy >= 2 && dy <= 4;
          setFunc(x, y, inBox && (border || core));
        }
      }
    }

    placeFinder(0, 0);
    placeFinder(n - 7, 0);
    placeFinder(0, n - 7);

    // Alignment patterns for Version 2..6
    final centers = _alignCenters[spec.v];
    if (centers != null) {
      for (final cy in centers) {
        for (final cx in centers) {
          if (isFunc[cy][cx]) continue;
          for (int dy = -2; dy <= 2; dy++) {
            for (int dx = -2; dx <= 2; dx++) {
              final dark = dx.abs() == 2 || dy.abs() == 2 || (dx == 0 && dy == 0);
              setFunc(cx + dx, cy + dy, dark);
            }
          }
        }
      }
    }

    // Timing patterns
    for (int i = 8; i < n - 8; i++) {
      if (!isFunc[6][i]) setFunc(i, 6, i.isEven);
      if (!isFunc[i][6]) setFunc(6, i, i.isEven);
    }

    // Reserve Format Info areas + Dark Module
    for (int i = 0; i <= 8; i++) {
      if (i != 6) {
        isFunc[8][i] = true;
        isFunc[i][8] = true;
      }
    }
    for (int i = 0; i < 8; i++) {
      isFunc[8][n - 1 - i] = true;
      isFunc[n - 1 - i][8] = true;
    }
    setFunc(8, n - 8, true); // Dark module

    // 4. Zig-Zag Data Placement
    final rawBits = <bool>[];
    for (final byte in finalBytes) {
      for (int bit = 7; bit >= 0; bit--) {
        rawBits.add(((byte >> bit) & 1) == 1);
      }
    }
    int bitPtr = 0;
    bool goingUp = true;
    for (int right = n - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5;
      for (int step = 0; step < n; step++) {
        final y = goingUp ? (n - 1 - step) : step;
        for (int dx = 0; dx < 2; dx++) {
          final x = right - dx;
          if (!isFunc[y][x]) {
            baseGrid[y][x] = bitPtr < rawBits.length ? rawBits[bitPtr++] : false;
          }
        }
      }
      goingUp = !goingUp;
    }

    // 5. Evaluate All 8 Standard QR Masks & Pick Lowest Penalty
    bool maskCond(int mask, int r, int c) => switch (mask) {
          0 => (r + c) % 2 == 0,
          1 => r % 2 == 0,
          2 => c % 3 == 0,
          3 => (r + c) % 3 == 0,
          4 => ((r ~/ 2) + (c ~/ 3)) % 2 == 0,
          5 => ((r * c) % 2) + ((r * c) % 3) == 0,
          6 => (((r * c) % 2) + ((r * c) % 3)) % 2 == 0,
          _ => (((r + c) % 2) + ((r * c) % 3)) % 2 == 0,
        };

    void writeFormat(List<List<bool>> g, int mask) {
      final fmt = _formatBitsLevelM(mask);
      for (int i = 0; i < 6; i++) {
        g[8][i] = ((fmt >> (14 - i)) & 1) == 1;
      }
      g[8][7] = ((fmt >> 8) & 1) == 1;
      g[8][8] = ((fmt >> 7) & 1) == 1;
      g[7][8] = ((fmt >> 6) & 1) == 1;
      for (int i = 0; i < 6; i++) {
        g[5 - i][8] = ((fmt >> (5 - i)) & 1) == 1;
      }
      for (int i = 0; i < 8; i++) {
        g[8][n - 1 - i] = ((fmt >> i) & 1) == 1;
      }
      for (int i = 0; i < 7; i++) {
        g[n - 1 - i][8] = ((fmt >> (14 - i)) & 1) == 1;
      }
    }

    int scoreGrid(List<List<bool>> g) {
      int pen = 0;
      int darkCount = 0;
      for (int r = 0; r < n; r++) {
        int run = 1;
        for (int c = 0; c < n; c++) {
          if (g[r][c]) darkCount++;
          if (c > 0 && g[r][c] == g[r][c - 1]) {
            run++;
            if (run == 5) {
              pen += 3;
            } else if (run > 5) {
              pen += 1;
            }
          } else {
            run = 1;
          }
        }
      }
      for (int c = 0; c < n; c++) {
        int run = 1;
        for (int r = 1; r < n; r++) {
          if (g[r][c] == g[r - 1][c]) {
            run++;
            if (run == 5) {
              pen += 3;
            } else if (run > 5) {
              pen += 1;
            }
          } else {
            run = 1;
          }
        }
      }
      for (int r = 0; r < n - 1; r++) {
        for (int c = 0; c < n - 1; c++) {
          final v = g[r][c];
          if (g[r][c + 1] == v && g[r + 1][c] == v && g[r + 1][c + 1] == v) {
            pen += 3;
          }
        }
      }
      final pct = (darkCount * 100) ~/ (n * n);
      pen += ((pct - 50).abs() ~/ 5) * 10;
      return pen;
    }

    List<List<bool>> bestGrid = baseGrid;
    int bestPen = 1 << 30;
    for (int m = 0; m < 8; m++) {
      final g = List.generate(
        n,
        (r) => List.generate(
          n,
          (c) => isFunc[r][c] ? baseGrid[r][c] : (baseGrid[r][c] ^ maskCond(m, r, c)),
        ),
      );
      writeFormat(g, m);
      final sc = scoreGrid(g);
      if (sc < bestPen) {
        bestPen = sc;
        bestGrid = g;
      }
    }

    // 6. Render with Standard 4-Module Quiet Zone for Instant Camera Scanning!
    final rec = ui.PictureRecorder();
    final rect = Rect.fromLTWH(0, 0, sizePx.toDouble(), sizePx.toDouble());
    final c = Canvas(rec, rect);
    c.drawRect(rect, Paint()..color = bgColor);
    const int quiet = 4;
    final cell = sizePx / (n + quiet * 2);
    final fgP = Paint()..color = fgColor;
    for (int y = 0; y < n; y++) {
      for (int x = 0; x < n; x++) {
        if (bestGrid[y][x]) {
          c.drawRect(
            Rect.fromLTWH(
              (x + quiet) * cell,
              (y + quiet) * cell,
              cell + 0.35,
              cell + 0.35,
            ),
            fgP,
          );
        }
      }
    }
    final pic = rec.endRecording();
    final img = await pic.toImage(sizePx, sizePx);
    pic.dispose();
    return img;
  }
}

/// Pro Seal & Rubber Stamp Renderer (6 Styles: Classic Ring, Wax Scallop, Vintage Distressed, Office Rect, Royal Ribbon, Shield Crest!)
class _PsCircularSealRenderer {
  static Future<ui.Image> renderSeal({
    String style = 'classic_ring',
    required String topText,
    required String bottomText,
    required String centerText,
    required Color color,
    required int sizePx,
    double centerTextScale = 1.0,
    double arcTextScale = 1.0,
  }) async {
    final rec = ui.PictureRecorder();
    final sz = sizePx.toDouble();
    final c = Canvas(rec, Rect.fromLTWH(0, 0, sz, sz));
    final center = Offset(sz * 0.5, sz * 0.5);
    final outerR = sz * 0.44;
    final innerR = sz * 0.30;
    final safeCenterScale = centerTextScale.clamp(0.4, 1.8).toDouble();
    final safeArcScale = arcTextScale.clamp(0.5, 1.6).toDouble();

    void drawArcText(String txt, double radius, double startCenterAngle,
        bool flipBottom, {Color? col, double fontRatio = 0.068}) {
      if (txt.isEmpty) return;
      final chars = txt.split('');
      final lengthShrink = chars.length > 22
          ? (22.0 / chars.length).clamp(0.62, 1.0).toDouble()
          : 1.0;
      final double step = (math.pi * 0.80) / math.max(chars.length, 6);
      final double totalSpan = step * (chars.length - 1);
      final double startAngle = flipBottom
          ? startCenterAngle + totalSpan * 0.5
          : startCenterAngle - totalSpan * 0.5;
      for (int i = 0; i < chars.length; i++) {
        final ang =
            flipBottom ? (startAngle - i * step) : (startAngle + i * step);
        c.save();
        c.translate(center.dx + radius * math.cos(ang),
            center.dy + radius * math.sin(ang));
        c.rotate(ang + (flipBottom ? -math.pi * 0.5 : math.pi * 0.5));
        final tp = TextPainter(
          text: TextSpan(
            text: chars[i],
            style: TextStyle(
              fontSize: sz * fontRatio * safeArcScale * lengthShrink,
              fontWeight: FontWeight.w900,
              color: col ?? color,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(c, Offset(-tp.width * 0.5, -tp.height * 0.5));
        tp.dispose();
        c.restore();
      }
    }

    void drawCenterLabel(
      String txt, {
      Offset? pos,
      Color? col,
      double ratio = 0.13,
      double maxW = 0,
      bool isMainCenter = false,
    }) {
      if (txt.isEmpty) return;
      final p = pos ?? center;
      final isRtl = RegExp(r'[\u0600-\u06FF]').hasMatch(txt);
      final scaleMult = isMainCenter ? safeCenterScale : safeArcScale;
      final allowedMaxW = maxW > 0 ? maxW : innerR * 1.78;
      double fontSize = sz * ratio * scaleMult;
      double letterSp = isRtl ? 0.0 : (isMainCenter ? 1.2 : 0.8);

      TextPainter buildPainter(double fs, double ls) => TextPainter(
            text: TextSpan(
              text: txt,
              style: TextStyle(
                fontSize: fs,
                fontWeight: FontWeight.w900,
                letterSpacing: ls,
                color: col ?? color,
              ),
            ),
            textAlign: TextAlign.center,
            maxLines: 1,
            textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
          )..layout();

      // Always fit cleanly on ONE single line inside allowedMaxW (never wraps "APPROVED"!)
      var tp = buildPainter(fontSize, letterSp);
      if (tp.width > allowedMaxW && tp.width > 1.0) {
        final fitRatio = (allowedMaxW / tp.width) * 0.95;
        tp.dispose();
        fontSize = math.max<double>(8.0, fontSize * fitRatio);
        letterSp = letterSp * fitRatio;
        tp = buildPainter(fontSize, letterSp);
      }

      tp.paint(c, Offset(p.dx - tp.width * 0.5, p.dy - tp.height * 0.5));
      tp.dispose();
    }

    void drawMiniStar(Offset pt, double r, Color col) {
      final path = Path();
      for (int i = 0; i < 10; i++) {
        final rad = i.isEven ? r : r * 0.42;
        final a = -math.pi * 0.5 + i * math.pi / 5.0;
        final p = Offset(pt.dx + rad * math.cos(a), pt.dy + rad * math.sin(a));
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      path.close();
      c.drawPath(path, Paint()..color = col);
    }

    if (style == 'rect_office') {
      c.save();
      c.translate(center.dx, center.dy);
      c.rotate(-0.14);
      final rw = sz * 0.84;
      final rh = sz * 0.46;
      final outer = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: rw, height: rh),
          Radius.circular(sz * 0.03));
      final inner = RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset.zero, width: rw - sz * 0.045, height: rh - sz * 0.045),
          Radius.circular(sz * 0.018));
      c.drawRRect(
          outer,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = sz * 0.024);
      c.drawRRect(
          inner,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = sz * 0.008);
      if (topText.isNotEmpty) {
        drawCenterLabel(topText.toUpperCase(),
            pos: Offset(0, -rh * 0.28), ratio: 0.052, maxW: rw * 0.84);
      }
      drawCenterLabel(centerText.toUpperCase(),
          pos: Offset.zero,
          ratio: 0.135,
          maxW: rw * 0.86,
          isMainCenter: true);
      if (bottomText.isNotEmpty) {
        drawCenterLabel(bottomText.toUpperCase(),
            pos: Offset(0, rh * 0.29), ratio: 0.048, maxW: rw * 0.84);
      }
      c.restore();
    } else if (style == 'wax_scallop') {
      final teeth = 36;
      final burst = Path();
      for (int i = 0; i < teeth * 2; i++) {
        final rad = i.isEven ? sz * 0.46 : sz * 0.415;
        final a = i * math.pi / teeth;
        final pt = Offset(center.dx + rad * math.cos(a), center.dy + rad * math.sin(a));
        if (i == 0) {
          burst.moveTo(pt.dx, pt.dy);
        } else {
          burst.lineTo(pt.dx, pt.dy);
        }
      }
      burst.close();
      c.drawPath(burst, Paint()..color = color);
      c.drawCircle(
        center,
        sz * 0.37,
        Paint()
          ..color = Colors.white.withAlpha(220)
          ..style = PaintingStyle.stroke
          ..strokeWidth = sz * 0.012,
      );
      c.drawCircle(
        center,
        sz * 0.25,
        Paint()
          ..color = Colors.white.withAlpha(190)
          ..style = PaintingStyle.stroke
          ..strokeWidth = sz * 0.008,
      );
      drawArcText(topText.toUpperCase(), sz * 0.31, -math.pi * 0.5, false,
          col: Colors.white, fontRatio: 0.056);
      drawArcText(bottomText.toUpperCase(), sz * 0.31, math.pi * 0.5, true,
          col: Colors.white, fontRatio: 0.056);
      drawCenterLabel(centerText.toUpperCase(),
          col: Colors.white,
          ratio: 0.115,
          maxW: sz * 0.44,
          isMainCenter: true);
    } else if (style == 'royal_ribbon') {
      final ribCenter = Offset(center.dx, sz * 0.40);
      final leftRib = Path()
        ..moveTo(ribCenter.dx - sz * 0.16, ribCenter.dy + sz * 0.20)
        ..lineTo(ribCenter.dx - sz * 0.26, sz * 0.94)
        ..lineTo(ribCenter.dx - sz * 0.13, sz * 0.84)
        ..lineTo(ribCenter.dx - sz * 0.02, sz * 0.94)
        ..lineTo(ribCenter.dx + sz * 0.02, ribCenter.dy + sz * 0.20)
        ..close();
      final rightRib = Path()
        ..moveTo(ribCenter.dx - sz * 0.02, ribCenter.dy + sz * 0.20)
        ..lineTo(ribCenter.dx + sz * 0.02, sz * 0.94)
        ..lineTo(ribCenter.dx + sz * 0.13, sz * 0.84)
        ..lineTo(ribCenter.dx + sz * 0.26, sz * 0.94)
        ..lineTo(ribCenter.dx + sz * 0.16, ribCenter.dy + sz * 0.20)
        ..close();
      c.drawPath(leftRib, Paint()..color = color.withAlpha(220));
      c.drawPath(rightRib, Paint()..color = color.withAlpha(235));
      c.drawCircle(ribCenter, sz * 0.34, Paint()..color = color);
      c.drawCircle(
          ribCenter,
          sz * 0.30,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = sz * 0.012);
      c.drawCircle(
          ribCenter,
          sz * 0.20,
          Paint()
            ..color = Colors.white.withAlpha(200)
            ..style = PaintingStyle.stroke
            ..strokeWidth = sz * 0.008);
      drawCenterLabel(topText.toUpperCase(),
          pos: Offset(ribCenter.dx, ribCenter.dy - sz * 0.11),
          col: Colors.white,
          ratio: 0.044,
          maxW: sz * 0.40);
      drawCenterLabel(centerText.toUpperCase(),
          pos: ribCenter,
          col: Colors.white,
          ratio: 0.105,
          maxW: sz * 0.36,
          isMainCenter: true);
      drawCenterLabel(bottomText.toUpperCase(),
          pos: Offset(ribCenter.dx, ribCenter.dy + sz * 0.11),
          col: Colors.white,
          ratio: 0.042,
          maxW: sz * 0.40);
    } else if (style == 'shield_crest') {
      final sh = Path()
        ..moveTo(sz * 0.14, sz * 0.14)
        ..lineTo(sz * 0.86, sz * 0.14)
        ..lineTo(sz * 0.84, sz * 0.56)
        ..quadraticBezierTo(sz * 0.80, sz * 0.80, sz * 0.50, sz * 0.92)
        ..quadraticBezierTo(sz * 0.20, sz * 0.80, sz * 0.16, sz * 0.56)
        ..close();
      c.drawPath(sh, Paint()..color = color.withAlpha(26));
      c.drawPath(
        sh,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = sz * 0.026
          ..strokeJoin = StrokeJoin.round,
      );
      c.drawLine(
        Offset(sz * 0.22, sz * 0.34),
        Offset(sz * 0.78, sz * 0.34),
        Paint()
          ..color = color
          ..strokeWidth = sz * 0.010,
      );
      drawMiniStar(Offset(sz * 0.50, sz * 0.24), sz * 0.045, color);
      drawCenterLabel(topText.toUpperCase(),
          pos: Offset(sz * 0.50, sz * 0.42), ratio: 0.048, maxW: sz * 0.56);
      drawCenterLabel(centerText.toUpperCase(),
          pos: Offset(sz * 0.50, sz * 0.56),
          ratio: 0.115,
          maxW: sz * 0.56,
          isMainCenter: true);
      drawCenterLabel(bottomText.toUpperCase(),
          pos: Offset(sz * 0.50, sz * 0.72), ratio: 0.045, maxW: sz * 0.44);
    } else {
      final isVintage = style == 'vintage_distressed';
      c.saveLayer(Rect.fromLTWH(0, 0, sz, sz), Paint());
      c.drawCircle(
        center,
        outerR,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = sz * (isVintage ? 0.030 : 0.022),
      );
      c.drawCircle(
        center,
        outerR - sz * 0.034,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = sz * 0.008,
      );
      c.drawCircle(
        center,
        innerR,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = sz * 0.014,
      );
      final textR = (outerR + innerR) * 0.49;
      drawArcText(topText.toUpperCase(), textR, -math.pi * 0.5, false);
      drawArcText(bottomText.toUpperCase(), textR, math.pi * 0.5, true);
      drawMiniStar(Offset(center.dx - textR, center.dy), sz * 0.024, color);
      drawMiniStar(Offset(center.dx + textR, center.dy), sz * 0.024, color);
      drawCenterLabel(
        centerText.toUpperCase(),
        ratio: 0.118,
        maxW: innerR * 1.76,
        isMainCenter: true,
      );
      if (isVintage) {
        final rng = math.Random(77);
        final clearP = Paint()..blendMode = BlendMode.clear;
        for (int i = 0; i < 620; i++) {
          c.drawCircle(
            Offset(rng.nextDouble() * sz, rng.nextDouble() * sz),
            1.0 + rng.nextDouble() * (sz * 0.009),
            clearP,
          );
        }
      }
      c.restore();
    }

    final pic = rec.endRecording();
    final img = await pic.toImage(sizePx, sizePx);
    pic.dispose();
    return img;
  }
}

/// Pure-Dart Print-Ready PDF 1.4 Writer & PDF-to-Canvas Importer (Zero External Packages!)
class _PsPdfCodec {
  /// Builds a valid, standards-compliant PDF 1.4 document embedding [jpegBytes] at exact page dimensions!
  static Uint8List buildSinglePagePdfFromJpeg({
    required Uint8List jpegBytes,
    required int imgW,
    required int imgH,
  }) {
    final bb = BytesBuilder();
    final offsets = <int>[0]; // obj 0

    void writeStr(String s) => bb.add(latin1.encode(s));

    writeStr('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n');

    // 1: Catalog
    offsets.add(bb.length);
    writeStr('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');

    // 2: Pages
    offsets.add(bb.length);
    writeStr('2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n');

    // Scale page points proportionally to 72 DPI preserving exact aspect ratio!
    double ptW = math.max(1.0, imgW * 0.75);
    double ptH = math.max(1.0, imgH * 0.75);
    final maxSide = math.max(ptW, ptH);
    if (maxSide > 2400.0) {
      final k = 2400.0 / maxSide;
      ptW *= k;
      ptH *= k;
    } else if (maxSide < 72.0) {
      final k = 72.0 / maxSide;
      ptW *= k;
      ptH *= k;
    }

    // 3: Page
    offsets.add(bb.length);
    writeStr(
      '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${ptW.toStringAsFixed(2)} ${ptH.toStringAsFixed(2)}] '
      '/Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >>\nendobj\n',
    );

    // 4: Image XObject (DCTDecode = native JPEG)
    offsets.add(bb.length);
    writeStr(
      '4 0 obj\n<< /Type /XObject /Subtype /Image /Width $imgW /Height $imgH '
      '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${jpegBytes.length} >>\nstream\n',
    );
    bb.add(jpegBytes);
    writeStr('\nendstream\nendobj\n');

    // 5: Page Content Stream
    final content = 'q\n${ptW.toStringAsFixed(2)} 0 0 ${ptH.toStringAsFixed(2)} 0 0 cm\n/Im0 Do\nQ\n';
    offsets.add(bb.length);
    writeStr('5 0 obj\n<< /Length ${content.length} >>\nstream\n$content\nendstream\nendobj\n');

    // XRef Table
    final xrefOffset = bb.length;
    writeStr('xref\n0 ${offsets.length}\n');
    writeStr('0000000000 65535 f \n');
    for (int i = 1; i < offsets.length; i++) {
      writeStr('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
    }
    writeStr('trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\nstartxref\n$xrefOffset\n%%EOF\n');
    return bb.toBytes();
  }

  /// Imports a PDF for editing:
  /// 1) Tries `pdftoppm` (if installed) to render pages cleanly at 200 DPI
  /// 2) Falls back to pure-Dart embedded JPEG image extraction (works on all PDFs created by Image Studio & scanners!)
  static Future<List<String>> extractImagesOrRenderPdf(String pdfPath) async {
    final outPaths = <String>[];
    final tmpDir = Directory.systemTemp.path;
    final prefix = p.join(tmpDir, 'ps_pdf_in_${DateTime.now().microsecondsSinceEpoch}');

    // Method 1: Try pdftoppm if present in PATH
    try {
      final res = await Process.run('pdftoppm', ['-png', '-r', '200', pdfPath, prefix]);
      if (res.exitCode == 0) {
        final dir = Directory(tmpDir);
        final base = p.basename(prefix);
        final hits = dir
            .listSync()
            .whereType<File>()
            .where((f) => p.basename(f.path).startsWith(base) && f.path.endsWith('.png'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
        if (hits.isNotEmpty) {
          return hits.take(5).map((f) => f.path).toList();
        }
      }
    } catch (_) {}

    // Method 2: Marker-Aware Pure-Dart Embedded JPEG Stream Extractor (Skips EXIF thumbnails safely!)
    try {
      final bytes = await File(pdfPath).readAsBytes();
      int idx = 0;
      int imgCount = 0;
      while (idx < bytes.length - 4 && imgCount < 5) {
        if (bytes[idx] == 0xFF && bytes[idx + 1] == 0xD8 && bytes[idx + 2] == 0xFF) {
          int pos = idx + 2;
          int? eoiEnd;
          while (pos + 1 < bytes.length) {
            if (bytes[pos] != 0xFF) {
              pos++;
              continue;
            }
            while (pos < bytes.length && bytes[pos] == 0xFF) {
              pos++;
            }
            if (pos >= bytes.length) break;
            final marker = bytes[pos++];
            if (marker == 0xD9) {
              eoiEnd = pos;
              break;
            }
            if (marker == 0x00 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8)) {
              continue;
            }
            if (pos + 1 >= bytes.length) break;
            final segLen = (bytes[pos] << 8) | bytes[pos + 1];
            if (segLen < 2 || pos + segLen > bytes.length) break;
            pos += segLen;
            if (marker == 0xDA) {
              // Start of Scan: skip entropy-coded data until real unescaped marker (FF followed by non-00 & non-RST)
              while (pos + 1 < bytes.length) {
                if (bytes[pos] == 0xFF) {
                  final nextB = bytes[pos + 1];
                  if (nextB == 0x00 || (nextB >= 0xD0 && nextB <= 0xD7) || nextB == 0xFF) {
                    pos += 2;
                    continue;
                  }
                  break;
                }
                pos++;
              }
            }
          }
          final end = eoiEnd ?? pos;
          if (eoiEnd != null && end - idx > 2048) {
            final jpgOut = '${prefix}_$imgCount.jpg';
            await File(jpgOut).writeAsBytes(bytes.sublist(idx, end), flush: true);
            outPaths.add(jpgOut);
            imgCount++;
            idx = end;
          } else {
            idx += 3;
          }
        } else {
          idx++;
        }
      }
    } catch (_) {}

    return outPaths;
  }
}


/// Pure-Dart Offline Pro FX Engine (Color Harmonize, Creative FX Filters, Selective Color Replace & Pattern Renderer)
class _PsProStudioFxEngine {
  static Future<ui.Image> _decodeRgba(Uint8List rgba, int w, int h) {
    final comp = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      w,
      h,
      ui.PixelFormat.rgba8888,
      (img) => comp.complete(img),
    );
    return comp.future;
  }

  /// Harmonizes [foreground] lighting & color warmth to match [backgroundSample] (Isolate.run!)
  static Future<ui.Image> applyColorHarmonize({
    required ui.Image foreground,
    required ui.Image backgroundSample,
    double strength = 0.42,
  }) async {
    final bgBd = await backgroundSample.toByteData(format: ui.ImageByteFormat.rawRgba);
    final fgBd = await foreground.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bgBd == null || fgBd == null) return foreground;

    final bgBytes = Uint8List.fromList(bgBd.buffer.asUint8List());
    final fgBytes = Uint8List.fromList(fgBd.buffer.asUint8List());
    final out = await Isolate.run(() {
      double bgR = 0, bgG = 0, bgB = 0;
      int bgCnt = 0;
      for (int i = 0; i < bgBytes.length; i += 4) {
        final a = bgBytes[i + 3];
        if (a < 20) continue;
        bgR += (bgBytes[i] * 255) / a;
        bgG += (bgBytes[i + 1] * 255) / a;
        bgB += (bgBytes[i + 2] * 255) / a;
        bgCnt++;
      }
      if (bgCnt == 0) return fgBytes;
      bgR /= bgCnt;
      bgG /= bgCnt;
      bgB /= bgCnt;

      double fgR = 0, fgG = 0, fgB = 0;
      int fgCnt = 0;
      for (int i = 0; i < fgBytes.length; i += 4) {
        final a = fgBytes[i + 3];
        if (a < 20) continue;
        fgR += (fgBytes[i] * 255) / a;
        fgG += (fgBytes[i + 1] * 255) / a;
        fgB += (fgBytes[i + 2] * 255) / a;
        fgCnt++;
      }
      if (fgCnt == 0) return fgBytes;
      fgR /= fgCnt;
      fgG /= fgCnt;
      fgB /= fgCnt;

      final dR = (bgR - fgR) * strength;
      final dG = (bgG - fgG) * strength;
      final dB = (bgB - fgB) * strength;
      for (int i = 0; i < fgBytes.length; i += 4) {
        final a = fgBytes[i + 3];
        if (a == 0) continue;
        if (a == 255) {
          fgBytes[i] = (fgBytes[i] + dR).round().clamp(0, 255);
          fgBytes[i + 1] = (fgBytes[i + 1] + dG).round().clamp(0, 255);
          fgBytes[i + 2] = (fgBytes[i + 2] + dB).round().clamp(0, 255);
        } else {
          final ur = ((fgBytes[i] * 255) / a + dR).clamp(0.0, 255.0);
          final ug = ((fgBytes[i + 1] * 255) / a + dG).clamp(0.0, 255.0);
          final ub = ((fgBytes[i + 2] * 255) / a + dB).clamp(0.0, 255.0);
          fgBytes[i] = ((ur * a + 127) ~/ 255).clamp(0, a);
          fgBytes[i + 1] = ((ug * a + 127) ~/ 255).clamp(0, a);
          fgBytes[i + 2] = ((ub * a + 127) ~/ 255).clamp(0, a);
        }
      }
      return fgBytes;
    });
    return _decodeRgba(out, foreground.width, foreground.height);
  }

  /// Offline Creative FX Filters (Isolate.run for Glitch, Pixelate, Motion Blur & Zoom Blur!)
  static Future<ui.Image> applyCreativeFilter({
    required ui.Image sourceImage,
    required String kind,
    required double strength,
  }) async {
    final w = sourceImage.width;
    final h = sourceImage.height;
    final bd = await sourceImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return sourceImage;
    final src = Uint8List.fromList(bd.buffer.asUint8List());

    if (kind == 'halftone') {
      final step = (math.max(w, h) * 0.018 * strength).round().clamp(6, 26);
      final rec = ui.PictureRecorder();
      final c = Canvas(rec, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
      c.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
          Paint()..color = const Color(0xFF0F172A));
      for (int y = step ~/ 2; y < h; y += step) {
        for (int x = step ~/ 2; x < w; x += step) {
          final off = (y * w + x) * 4;
          final r = src[off], g = src[off + 1], b = src[off + 2];
          final lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0;
          final dotR = (step * 0.48 * lum).clamp(0.8, step * 0.5);
          c.drawCircle(
            Offset(x.toDouble(), y.toDouble()),
            dotR,
            Paint()..color = Color.fromARGB(255, r, g, b),
          );
        }
      }
      final pic = rec.endRecording();
      final outImg = await pic.toImage(w, h);
      pic.dispose();
      return outImg;
    }

    final dst = await Isolate.run(() {
      final out = Uint8List.fromList(src);
      if (kind == 'glitch') {
        final shift = (w * 0.028 * strength).round().clamp(3, 60);
        for (int y = 0; y < h; y++) {
          for (int x = 0; x < w; x++) {
            final rx = (x - shift).clamp(0, w - 1);
            final bx = (x + shift).clamp(0, w - 1);
            final rOff = (y * w + rx) * 4;
            final bOff = (y * w + bx) * 4;
            final dOff = (y * w + x) * 4;
            out[dOff] = src[rOff];
            out[dOff + 1] = src[dOff + 1];
            out[dOff + 2] = src[bOff + 2];
            out[dOff + 3] = math.max(
              src[dOff + 3],
              math.max(src[rOff + 3], src[bOff + 3]),
            );
          }
        }
      } else if (kind == 'pixelate') {
        final cell = (math.max(w, h) * 0.032 * strength).round().clamp(6, 72);
        for (int by = 0; by < h; by += cell) {
          for (int bx = 0; bx < w; bx += cell) {
            final cx = (bx + cell ~/ 2).clamp(0, w - 1);
            final cy = (by + cell ~/ 2).clamp(0, h - 1);
            final cOff = (cy * w + cx) * 4;
            final r = src[cOff], g = src[cOff + 1], b = src[cOff + 2], a = src[cOff + 3];
            for (int y = by; y < math.min(h, by + cell); y++) {
              for (int x = bx; x < math.min(w, bx + cell); x++) {
                final dOff = (y * w + x) * 4;
                out[dOff] = r;
                out[dOff + 1] = g;
                out[dOff + 2] = b;
                out[dOff + 3] = a;
              }
            }
          }
        }
      } else if (kind == 'motion_blur') {
        final span = (w * 0.025 * strength).round().clamp(3, 36);
        const samples = 9;
        for (int y = 0; y < h; y++) {
          for (int x = 0; x < w; x++) {
            int sr = 0, sg = 0, sb = 0, sa = 0;
            for (int s = 0; s < samples; s++) {
              final ox = (x + ((s - samples ~/ 2) * span) ~/ samples).clamp(0, w - 1);
              final off = (y * w + ox) * 4;
              sr += src[off];
              sg += src[off + 1];
              sb += src[off + 2];
              sa += src[off + 3];
            }
            final dOff = (y * w + x) * 4;
            out[dOff] = sr ~/ samples;
            out[dOff + 1] = sg ~/ samples;
            out[dOff + 2] = sb ~/ samples;
            out[dOff + 3] = sa ~/ samples;
          }
        }
      } else if (kind == 'zoom_blur') {
        final cx = w * 0.5;
        final cy = h * 0.5;
        const samples = 8;
        final factor = 0.14 * strength;
        for (int y = 0; y < h; y++) {
          for (int x = 0; x < w; x++) {
            int sr = 0, sg = 0, sb = 0, sa = 0;
            for (int s = 0; s < samples; s++) {
              final t = 1.0 - (s / samples) * factor;
              final sx = (cx + (x - cx) * t).round().clamp(0, w - 1);
              final sy = (cy + (y - cy) * t).round().clamp(0, h - 1);
              final off = (sy * w + sx) * 4;
              sr += src[off];
              sg += src[off + 1];
              sb += src[off + 2];
              sa += src[off + 3];
            }
            final dOff = (y * w + x) * 4;
            out[dOff] = sr ~/ samples;
            out[dOff + 1] = sg ~/ samples;
            out[dOff + 2] = sb ~/ samples;
            out[dOff + 3] = sa ~/ samples;
          }
        }
      }
      return out;
    });
    return _decodeRgba(dst, w, h);
  }

  /// Selective Color / Color Range Replace (Isolate.run pure-math HSL!)
  static Future<ui.Image> applySelectiveColorReplace({
    required ui.Image sourceImage,
    required Color targetColor,
    required double tolerance,
    required double hueShiftDeg,
    required double satShift,
    required double lightShift,
  }) async {
    final w = sourceImage.width;
    final h = sourceImage.height;
    final bd = await sourceImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return sourceImage;
    final raw = Uint8List.fromList(bd.buffer.asUint8List());
    final tr = targetColor.red;
    final tg = targetColor.green;
    final tb = targetColor.blue;

    final dst = await Isolate.run(() {
      final maxDist = tolerance.clamp(8.0, 200.0) * 1.9;
      double hueToRgb(double p, double q, double t) {
        var tt = t;
        if (tt < 0) tt += 1;
        if (tt > 1) tt -= 1;
        if (tt < 1 / 6) return p + (q - p) * 6 * tt;
        if (tt < 0.5) return q;
        if (tt < 2 / 3) return p + (q - p) * (2 / 3 - tt) * 6;
        return p;
      }

      for (int i = 0; i < raw.length; i += 4) {
        final a = raw[i + 3];
        if (a < 10) continue;
        final sr = a == 255 ? raw[i] : ((raw[i] * 255) ~/ a).clamp(0, 255);
        final sg = a == 255 ? raw[i + 1] : ((raw[i + 1] * 255) ~/ a).clamp(0, 255);
        final sb = a == 255 ? raw[i + 2] : ((raw[i + 2] * 255) ~/ a).clamp(0, 255);
        final dr = sr - tr;
        final dg = sg - tg;
        final db = sb - tb;
        final dist = math.sqrt((dr * dr + dg * dg + db * db).toDouble());
        if (dist >= maxDist) continue;

        final weight = (1.0 - (dist / maxDist)).clamp(0.0, 1.0);
        final r = sr / 255.0;
        final g = sg / 255.0;
        final b = sb / 255.0;
        final cMax = math.max(r, math.max(g, b));
        final cMin = math.min(r, math.min(g, b));
        final d = cMax - cMin;
        double hh = 0.0;
        final ll = (cMax + cMin) * 0.5;
        final ss = d == 0 ? 0.0 : (d / (1.0 - (2.0 * ll - 1.0).abs()));
        if (d > 0) {
          if (cMax == r) {
            hh = ((g - b) / d + (g < b ? 6.0 : 0.0)) / 6.0;
          } else if (cMax == g) {
            hh = ((b - r) / d + 2.0) / 6.0;
          } else {
            hh = ((r - g) / d + 4.0) / 6.0;
          }
        }
        var nextH = (hh + (hueShiftDeg * weight) / 360.0) % 1.0;
        if (nextH < 0) nextH += 1.0;
        final nextS = (ss + satShift * weight).clamp(0.0, 1.0);
        final nextL = (ll + lightShift * weight).clamp(0.0, 1.0);

        double or, og, ob;
        if (nextS == 0) {
          or = og = ob = nextL;
        } else {
          final q = nextL < 0.5 ? nextL * (1.0 + nextS) : nextL + nextS - nextL * nextS;
          final p = 2.0 * nextL - q;
          or = hueToRgb(p, q, nextH + 1 / 3);
          og = hueToRgb(p, q, nextH);
          ob = hueToRgb(p, q, nextH - 1 / 3);
        }
        if (a == 255) {
          raw[i] = (or * 255.0).round().clamp(0, 255);
          raw[i + 1] = (og * 255.0).round().clamp(0, 255);
          raw[i + 2] = (ob * 255.0).round().clamp(0, 255);
        } else {
          raw[i] = ((or * 255.0 * a + 127) ~/ 255).clamp(0, a);
          raw[i + 1] = ((og * 255.0 * a + 127) ~/ 255).clamp(0, a);
          raw[i + 2] = ((ob * 255.0 * a + 127) ~/ 255).clamp(0, a);
        }
      }
      return raw;
    });
    return _decodeRgba(dst, w, h);
  }

  static const List<({String id, String label, String cat})> patternCatalog = [
    (id: 'dots', label: '01. Polka Dots', cat: 'Dots'),
    (id: 'dots_offset', label: '02. Staggered Polka Dots', cat: 'Dots'),
    (id: 'dots_micro', label: '03. Micro Pin Dots', cat: 'Dots'),
    (id: 'halftone', label: '04. Halftone Gradient', cat: 'Dots'),
    (id: 'rings', label: '05. Circle Rings', cat: 'Dots'),
    (id: 'concentric', label: '06. Concentric Ripples', cat: 'Dots'),
    (id: 'scales', label: '07. Mermaid Scales', cat: 'Dots'),
    (id: 'seigaiha', label: '08. Japanese Seigaiha Waves', cat: 'Dots'),
    (id: 'stripes', label: '09. Vertical Stripes', cat: 'Lines'),
    (id: 'stripes_h', label: '10. Horizontal Stripes', cat: 'Lines'),
    (id: 'pinstripes', label: '11. Classic Pinstripes', cat: 'Lines'),
    (id: 'double_stripe', label: '12. Double Track Stripes', cat: 'Lines'),
    (id: 'diagonal', label: '13. Diagonal Stripes 45°', cat: 'Lines'),
    (id: 'diagonal_rev', label: '14. Reverse Diagonal -45°', cat: 'Lines'),
    (id: 'diagonal_bold', label: '15. Hazard / Barber Stripes', cat: 'Lines'),
    (id: 'crosshatch', label: '16. Fine Crosshatch', cat: 'Lines'),
    (id: 'diag_cross', label: '17. Diagonal Crosshatch', cat: 'Lines'),
    (id: 'grid', label: '18. Blueprint Grid', cat: 'Grid'),
    (id: 'dot_grid', label: '19. Dotted Notebook Grid', cat: 'Grid'),
    (id: 'checker', label: '20. Checkerboard', cat: 'Grid'),
    (id: 'mini_checker', label: '21. Pixel Mini Checker', cat: 'Grid'),
    (id: 'plaid', label: '22. Scottish Plaid Tartan', cat: 'Grid'),
    (id: 'gingham', label: '23. Soft Gingham Weave', cat: 'Grid'),
    (id: 'diamond_grid', label: '24. Diamond Lattice', cat: 'Geometric'),
    (id: 'argyle', label: '25. Classic Argyle', cat: 'Geometric'),
    (id: 'chevron', label: '26. Chevron Zigzag', cat: 'Geometric'),
    (id: 'zigzag_v', label: '27. Vertical Zigzag', cat: 'Geometric'),
    (id: 'herringbone', label: '28. Herringbone Parquet', cat: 'Geometric'),
    (id: 'basket', label: '29. Basket Weave', cat: 'Geometric'),
    (id: 'houndstooth', label: '30. Houndstooth Checks', cat: 'Geometric'),
    (id: 'brick', label: '31. Classic Brick Wall', cat: 'Geometric'),
    (id: 'subway', label: '32. Subway Tiles', cat: 'Geometric'),
    (id: 'honeycomb', label: '33. Honeycomb Hexagons', cat: 'Geometric'),
    (id: 'triangles', label: '34. Triangle Mosaic', cat: 'Geometric'),
    (id: 'isometric', label: '35. 3D Isometric Cubes', cat: 'Geometric'),
    (id: 'plus', label: '36. Swiss Plus Crosses', cat: 'Geometric'),
    (id: 'x_marks', label: '37. X-Cross Pattern', cat: 'Geometric'),
    (id: 'stars', label: '38. Starfield Pattern', cat: 'Ornament'),
    (id: 'sparkles', label: '39. 4-Point Sparkles', cat: 'Ornament'),
    (id: 'islamic_star', label: '40. Islamic 8-Point Star', cat: 'Ornament'),
    (id: 'moroccan', label: '41. Moroccan Quatrefoil', cat: 'Ornament'),
    (id: 'waves', label: '42. Smooth Sine Waves', cat: 'Organic'),
    (id: 'topo', label: '43. Topographic Contours', cat: 'Organic'),
    (id: 'circuit', label: '44. Tech Circuit Board', cat: 'Tech'),
    (id: 'carbon', label: '45. Carbon Fiber Weave', cat: 'Tech'),
    (id: 'linen', label: '46. Fine Linen Fabric', cat: 'Texture'),
    (id: 'canvas_weave', label: '47. Painter Canvas Weave', cat: 'Texture'),
    (id: 'paper', label: '48. Fine Paper Grain', cat: 'Texture'),
    (id: 'stipple', label: '49. Film Stipple Noise', cat: 'Texture'),
    (id: 'wood', label: '50. Wood Grain Lines', cat: 'Texture'),
    (id: 'terrazzo', label: '51. Terrazzo Stone Chips', cat: 'Art'),
    (id: 'confetti', label: '52. Festive Confetti', cat: 'Art'),
  ];

  /// Synchronous 52-Pattern + Custom Image Tile Renderer (Shared by fx Pattern Overlay, Pattern Layers & Swatch Previews!)
  static void drawPatternOnCanvas(
    Canvas c,
    Rect bounds, {
    required String kind,
    required Color fg,
    Color bg = const Color(0x00000000),
    required double step,
    double opacity = 1.0,
    bool isSwatchPreview = false,
  }) {
    if (bounds.width <= 0 || bounds.height <= 0) return;
    final normKind = kind == 'diag_stripes' ? 'diagonal' : kind;

    c.save();
    c.clipRect(bounds);
    c.translate(bounds.left, bounds.top);
    final double w = bounds.width;
    final double h = bounds.height;
    final localRect = Rect.fromLTWH(0, 0, w, h);

    if (bg.alpha > 0) {
      c.drawRect(localRect, Paint()..color = bg);
    }

    // CUSTOM UPLOADED / DEFINED IMAGE PATTERN (Seamless GPU Repeated Shader!)
    if (normKind.startsWith('custom:')) {
      final tileImg = _PsCustomPatternStore.getCachedImageByKind(normKind);
      if (tileImg != null && tileImg.width > 0 && tileImg.height > 0) {
        final double targetTile = isSwatchPreview
            ? math.max(18.0, math.min(w, h) * 0.65)
            : (step.clamp(8.0, 200.0) * 2.8);
        final double scaleFactor =
            (targetTile / math.max(1, tileImg.width)).clamp(0.05, 8.0);
        final mat = Float64List.fromList(<double>[
          scaleFactor, 0, 0, 0,
          0, scaleFactor, 0, 0,
          0, 0, 1, 0,
          0, 0, 0, 1,
        ]);
        final shader = ui.ImageShader(
          tileImg,
          TileMode.repeated,
          TileMode.repeated,
          mat,
        );
        final pTile = Paint()
          ..shader = shader
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(255, 255, 255, opacity.clamp(0.0, 1.0));
        c.drawRect(localRect, pTile);
      }
      c.restore();
      return;
    }

    final st = isSwatchPreview
        ? step.clamp(8.0, 36.0)
        : step.clamp(8.0, 200.0);
    final sw = (st * 0.10).clamp(1.0, 14.0);
    final pFill = Paint()..color = fg;
    final pStroke = Paint()
      ..color = fg
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw;
    final pSoft = Paint()
      ..color = fg.withOpacity((fg.opacity * 0.43).clamp(0.0, 1.0))
      ..style = PaintingStyle.fill;

    switch (normKind) {
      case 'dots':
        for (double y = st * 0.5; y < h + st; y += st) {
          for (double x = st * 0.5; x < w + st; x += st) {
            c.drawCircle(Offset(x, y), st * 0.22, pFill);
          }
        }
        break;
      case 'dots_offset':
        int row = 0;
        for (double y = st * 0.5; y < h + st; y += st * 0.85) {
          final ox = row.isOdd ? st * 0.5 : 0.0;
          for (double x = ox; x < w + st; x += st) {
            c.drawCircle(Offset(x, y), st * 0.20, pFill);
          }
          row++;
        }
        break;
      case 'dots_micro':
        final ms = (st * 0.45).clamp(8.0, 60.0);
        for (double y = ms * 0.5; y < h + ms; y += ms) {
          for (double x = ms * 0.5; x < w + ms; x += ms) {
            c.drawCircle(Offset(x, y), (ms * 0.14).clamp(1.2, 6.0), pFill);
          }
        }
        break;
      case 'halftone':
        for (double y = st * 0.5; y < h + st; y += st * 0.75) {
          final frac = (y / math.max(1.0, h)).clamp(0.0, 1.0);
          final rad = (st * 0.34 * frac).clamp(1.0, st * 0.36);
          for (double x = st * 0.5; x < w + st; x += st * 0.75) {
            c.drawCircle(Offset(x, y), rad, pFill);
          }
        }
        break;
      case 'rings':
        for (double y = st * 0.5; y < h + st; y += st) {
          for (double x = st * 0.5; x < w + st; x += st) {
            c.drawCircle(Offset(x, y), st * 0.34, pStroke);
          }
        }
        break;
      case 'concentric':
        for (double y = 0; y < h + st; y += st * 1.4) {
          for (double x = 0; x < w + st; x += st * 1.4) {
            for (final f in const [0.22, 0.44, 0.66]) {
              c.drawCircle(Offset(x, y), st * f, pStroke..strokeWidth = sw * 0.75);
            }
          }
        }
        break;
      case 'scales':
      case 'seigaiha':
        final isSeigaiha = kind == 'seigaiha';
        int row = 0;
        for (double y = 0; y < h + st; y += st * 0.5) {
          final ox = row.isOdd ? st * 0.5 : 0.0;
          for (double x = -st + ox; x < w + st; x += st) {
            final cen = Offset(x, y);
            c.drawCircle(cen, st * 0.5, Paint()..color = bg.alpha > 0 ? bg : Colors.transparent);
            c.drawCircle(cen, st * 0.5, pStroke);
            if (isSeigaiha) {
              c.drawCircle(cen, st * 0.34, pStroke..strokeWidth = sw * 0.65);
              c.drawCircle(cen, st * 0.18, pStroke..strokeWidth = sw * 0.55);
            }
          }
          row++;
        }
        break;
      case 'stripes':
        for (double x = 0; x < w; x += st) {
          c.drawRect(Rect.fromLTWH(x, 0, st * 0.44, h.toDouble()), pFill);
        }
        break;
      case 'stripes_h':
        for (double y = 0; y < h; y += st) {
          c.drawRect(Rect.fromLTWH(0, y, w.toDouble(), st * 0.44), pFill);
        }
        break;
      case 'pinstripes':
        for (double x = 0; x < w; x += st * 0.55) {
          c.drawLine(Offset(x, 0), Offset(x, h.toDouble()),
              pStroke..strokeWidth = (sw * 0.45).clamp(1.0, 4.0));
        }
        break;
      case 'double_stripe':
        for (double x = 0; x < w; x += st) {
          c.drawRect(Rect.fromLTWH(x, 0, st * 0.18, h.toDouble()), pFill);
          c.drawRect(Rect.fromLTWH(x + st * 0.28, 0, st * 0.09, h.toDouble()), pFill);
        }
        break;
      case 'diagonal':
        for (double x = -h.toDouble(); x < w + h; x += st) {
          c.drawLine(Offset(x, 0), Offset(x + h, h.toDouble()), pStroke);
        }
        break;
      case 'diagonal_rev':
        for (double x = -h.toDouble(); x < w + h; x += st) {
          c.drawLine(Offset(x + h, 0), Offset(x, h.toDouble()), pStroke);
        }
        break;
      case 'diagonal_bold':
        final pWide = Paint()
          ..color = fg
          ..strokeWidth = st * 0.44;
        for (double x = -h.toDouble(); x < w + h; x += st) {
          c.drawLine(Offset(x, 0), Offset(x + h, h.toDouble()), pWide);
        }
        break;
      case 'crosshatch':
        final hs = st * 0.5;
        final pFine = pStroke..strokeWidth = (sw * 0.5).clamp(1.0, 5.0);
        for (double x = 0; x < w; x += hs) {
          c.drawLine(Offset(x, 0), Offset(x, h.toDouble()), pFine);
        }
        for (double y = 0; y < h; y += hs) {
          c.drawLine(Offset(0, y), Offset(w.toDouble(), y), pFine);
        }
        break;
      case 'diag_cross':
        for (double x = -h.toDouble(); x < w + h; x += st) {
          c.drawLine(Offset(x, 0), Offset(x + h, h.toDouble()), pStroke);
          c.drawLine(Offset(x + h, 0), Offset(x, h.toDouble()), pStroke);
        }
        break;
      case 'grid':
        for (double x = 0; x < w; x += st) {
          c.drawLine(Offset(x, 0), Offset(x, h.toDouble()), pStroke);
        }
        for (double y = 0; y < h; y += st) {
          c.drawLine(Offset(0, y), Offset(w.toDouble(), y), pStroke);
        }
        break;
      case 'dot_grid':
        for (double y = st * 0.5; y < h; y += st) {
          for (double x = st * 0.5; x < w; x += st) {
            c.drawCircle(Offset(x, y), (st * 0.08).clamp(1.5, 5.0), pFill);
          }
        }
        break;
      case 'checker':
      case 'mini_checker':
        final cs = kind == 'mini_checker' ? st * 0.45 : st;
        int r = 0;
        for (double y = 0; y < h; y += cs) {
          int col = 0;
          for (double x = 0; x < w; x += cs) {
            if ((r + col).isEven) {
              c.drawRect(Rect.fromLTWH(x, y, cs, cs), pFill);
            }
            col++;
          }
          r++;
        }
        break;
      case 'plaid':
      case 'gingham':
        final p1 = Paint()..color = fg.withAlpha(kind == 'plaid' ? 120 : 90);
        final p2 = Paint()..color = fg.withAlpha(kind == 'plaid' ? 185 : 110);
        for (double x = 0; x < w; x += st) {
          c.drawRect(Rect.fromLTWH(x, 0, st * 0.45, h.toDouble()), p1);
          if (kind == 'plaid') {
            c.drawRect(Rect.fromLTWH(x + st * 0.62, 0, st * 0.12, h.toDouble()), p2);
          }
        }
        for (double y = 0; y < h; y += st) {
          c.drawRect(Rect.fromLTWH(0, y, w.toDouble(), st * 0.45), p1);
          if (kind == 'plaid') {
            c.drawRect(Rect.fromLTWH(0, y + st * 0.62, w.toDouble(), st * 0.12), p2);
          }
        }
        break;
      case 'diamond_grid':
      case 'argyle':
        for (double y = 0; y < h + st; y += st) {
          for (double x = 0; x < w + st; x += st) {
            final d = Path()
              ..moveTo(x, y - st * 0.5)
              ..lineTo(x + st * 0.5, y)
              ..lineTo(x, y + st * 0.5)
              ..lineTo(x - st * 0.5, y)
              ..close();
            if (kind == 'argyle') {
              c.drawPath(d, pSoft);
              c.drawLine(Offset(x - st * 0.5, y - st * 0.5),
                  Offset(x + st * 0.5, y + st * 0.5), pStroke..strokeWidth = sw * 0.5);
            } else {
              c.drawPath(d, pStroke);
            }
          }
        }
        break;
      case 'chevron':
        for (double y = 0; y < h + st; y += st * 0.75) {
          final p = Path()..moveTo(0, y);
          bool up = true;
          for (double x = 0; x <= w + st; x += st * 0.5) {
            p.lineTo(x, up ? y : y - st * 0.38);
            up = !up;
          }
          c.drawPath(p, pStroke);
        }
        break;
      case 'zigzag_v':
        for (double x = 0; x < w + st; x += st * 0.75) {
          final p = Path()..moveTo(x, 0);
          bool left = true;
          for (double y = 0; y <= h + st; y += st * 0.5) {
            p.lineTo(left ? x : x + st * 0.38, y);
            left = !left;
          }
          c.drawPath(p, pStroke);
        }
        break;
      case 'herringbone':
        for (double y = -st; y < h + st; y += st * 0.5) {
          for (double x = -st; x < w + st; x += st) {
            c.drawLine(Offset(x, y), Offset(x + st * 0.5, y + st * 0.5), pStroke);
            c.drawLine(Offset(x + st * 0.5, y + st * 0.5), Offset(x + st, y), pStroke);
            c.drawLine(Offset(x + st * 0.5, y), Offset(x + st * 0.5, y + st * 0.5), pStroke);
          }
        }
        break;
      case 'basket':
        int row = 0;
        for (double y = 0; y < h + st; y += st) {
          int col = 0;
          for (double x = 0; x < w + st; x += st) {
            final horiz = (row + col).isEven;
            for (int k = 0; k < 3; k++) {
              if (horiz) {
                c.drawRect(
                    Rect.fromLTWH(x + 2, y + k * (st / 3) + 2, st - 4, st / 3 - 4),
                    pFill);
              } else {
                c.drawRect(
                    Rect.fromLTWH(x + k * (st / 3) + 2, y + 2, st / 3 - 4, st - 4),
                    pFill);
              }
            }
            col++;
          }
          row++;
        }
        break;
      case 'houndstooth':
        for (double y = 0; y < h + st; y += st) {
          for (double x = 0; x < w + st; x += st) {
            final p = Path()
              ..moveTo(x, y)
              ..lineTo(x + st * 0.5, y)
              ..lineTo(x + st * 0.5, y + st * 0.25)
              ..lineTo(x + st * 0.75, y)
              ..lineTo(x + st, y)
              ..lineTo(x + st * 0.5, y + st * 0.5)
              ..lineTo(x + st * 0.5, y + st * 0.75)
              ..lineTo(x + st * 0.25, y + st * 0.5)
              ..lineTo(x, y + st * 0.5)
              ..close();
            c.drawPath(p, pFill);
          }
        }
        break;
      case 'brick':
      case 'subway':
        final bw = kind == 'subway' ? st * 1.6 : st * 1.3;
        final bh = st * 0.58;
        int row = 0;
        for (double y = 0; y < h + bh; y += bh) {
          final ox = row.isOdd ? bw * 0.5 : 0.0;
          c.drawLine(Offset(0, y), Offset(w.toDouble(), y), pStroke);
          for (double x = -bw + ox; x < w + bw; x += bw) {
            c.drawLine(Offset(x, y), Offset(x, y + bh), pStroke);
          }
          row++;
        }
        break;
      case 'honeycomb':
        final r = st * 0.55;
        final dx = r * 1.5;
        final dy = r * math.sqrt(3);
        int col = 0;
        for (double x = 0; x < w + r * 2; x += dx) {
          final oy = col.isOdd ? dy * 0.5 : 0.0;
          for (double y = -dy + oy; y < h + dy; y += dy) {
            final hex = Path();
            for (int i = 0; i < 6; i++) {
              final a = i * math.pi / 3.0;
              final pt = Offset(x + r * math.cos(a), y + r * math.sin(a));
              if (i == 0) {
                hex.moveTo(pt.dx, pt.dy);
              } else {
                hex.lineTo(pt.dx, pt.dy);
              }
            }
            hex.close();
            c.drawPath(hex, pStroke);
          }
          col++;
        }
        break;
      case 'triangles':
        final th = st * 0.866;
        int row = 0;
        for (double y = 0; y < h + th; y += th) {
          final ox = row.isOdd ? st * 0.5 : 0.0;
          for (double x = -st + ox; x < w + st; x += st) {
            final tri = Path()
              ..moveTo(x, y + th)
              ..lineTo(x + st * 0.5, y)
              ..lineTo(x + st, y + th)
              ..close();
            c.drawPath(tri, pStroke);
          }
          row++;
        }
        break;
      case 'isometric':
        final r = st * 0.6;
        final dx = r * math.sqrt(3);
        final dy = r * 1.5;
        int row = 0;
        for (double y = -dy; y < h + dy * 2; y += dy) {
          final ox = row.isOdd ? dx * 0.5 : 0.0;
          for (double x = -dx + ox; x < w + dx; x += dx) {
            final top = Path()
              ..moveTo(x, y - r)
              ..lineTo(x + dx * 0.5, y - r * 0.5)
              ..lineTo(x, y)
              ..lineTo(x - dx * 0.5, y - r * 0.5)
              ..close();
            final left = Path()
              ..moveTo(x - dx * 0.5, y - r * 0.5)
              ..lineTo(x, y)
              ..lineTo(x, y + r)
              ..lineTo(x - dx * 0.5, y + r * 0.5)
              ..close();
            c.drawPath(top, Paint()..color = fg.withAlpha(180));
            c.drawPath(left, Paint()..color = fg.withAlpha(90));
            c.drawPath(top, pStroke..strokeWidth = sw * 0.5);
            c.drawPath(left, pStroke..strokeWidth = sw * 0.5);
          }
          row++;
        }
        break;
      case 'plus':
      case 'x_marks':
        final arm = st * 0.22;
        for (double y = st * 0.5; y < h + st; y += st) {
          for (double x = st * 0.5; x < w + st; x += st) {
            if (kind == 'plus') {
              c.drawLine(Offset(x - arm, y), Offset(x + arm, y), pStroke);
              c.drawLine(Offset(x, y - arm), Offset(x, y + arm), pStroke);
            } else {
              c.drawLine(Offset(x - arm, y - arm), Offset(x + arm, y + arm), pStroke);
              c.drawLine(Offset(x + arm, y - arm), Offset(x - arm, y + arm), pStroke);
            }
          }
        }
        break;
      case 'stars':
      case 'sparkles':
        final isSpk = kind == 'sparkles';
        final ptsN = isSpk ? 4 : 5;
        for (double y = st * 0.5; y < h + st; y += st) {
          for (double x = st * 0.5; x < w + st; x += st) {
            final sp = Path();
            for (int i = 0; i < ptsN * 2; i++) {
              final rad = i.isEven ? st * 0.28 : st * (isSpk ? 0.08 : 0.12);
              final a = -math.pi * 0.5 + i * math.pi / ptsN;
              final pt = Offset(x + rad * math.cos(a), y + rad * math.sin(a));
              if (i == 0) {
                sp.moveTo(pt.dx, pt.dy);
              } else {
                sp.lineTo(pt.dx, pt.dy);
              }
            }
            sp.close();
            c.drawPath(sp, pFill);
          }
        }
        break;
      case 'islamic_star':
        for (double y = st * 0.5; y < h + st; y += st) {
          for (double x = st * 0.5; x < w + st; x += st) {
            final r = st * 0.38;
            c.drawRect(Rect.fromCenter(center: Offset(x, y), width: r * 1.4, height: r * 1.4), pStroke);
            c.save();
            c.translate(x, y);
            c.rotate(math.pi / 4.0);
            c.drawRect(Rect.fromCenter(center: Offset.zero, width: r * 1.4, height: r * 1.4), pStroke);
            c.restore();
          }
        }
        break;
      case 'moroccan':
        for (double y = 0; y < h + st; y += st) {
          for (double x = 0; x < w + st; x += st) {
            c.drawCircle(Offset(x, y), st * 0.42, pStroke);
            c.drawCircle(Offset(x + st * 0.5, y + st * 0.5), st * 0.24, pStroke);
          }
        }
        break;
      case 'waves':
      case 'topo':
        final amp = kind == 'topo' ? st * 0.36 : st * 0.24;
        for (double y = 0; y < h + st; y += st * 0.65) {
          final p = Path()..moveTo(0, y);
          for (double x = 0; x <= w + 16; x += 12) {
            final dy = math.sin(x / st * math.pi * 2) * amp +
                (kind == 'topo' ? math.cos(x / (st * 1.7) + y * 0.02) * amp * 0.5 : 0.0);
            p.lineTo(x, y + dy);
          }
          c.drawPath(p, pStroke);
        }
        break;
      case 'circuit':
        final rng = math.Random(42);
        for (double y = st * 0.5; y < h; y += st) {
          for (double x = st * 0.5; x < w; x += st) {
            final dir = rng.nextInt(4);
            final end = switch (dir) {
              0 => Offset(x + st, y),
              1 => Offset(x, y + st),
              2 => Offset(x + st * 0.7, y + st * 0.7),
              _ => Offset(x - st * 0.6, y + st * 0.6),
            };
            c.drawLine(Offset(x, y), end, pStroke..strokeWidth = sw * 0.65);
            c.drawCircle(Offset(x, y), sw * 0.9, pFill);
          }
        }
        break;
      case 'carbon':
        final cs = (st * 0.45).clamp(10.0, 48.0);
        int row = 0;
        for (double y = 0; y < h + cs; y += cs * 0.5) {
          final ox = row.isOdd ? cs * 0.5 : 0.0;
          for (double x = -cs + ox; x < w + cs; x += cs) {
            final r = Rect.fromLTWH(x + 1, y + 1, cs * 0.45, cs * 0.42);
            c.drawRect(
              r,
              Paint()
                ..shader = ui.Gradient.linear(
                  r.topLeft,
                  r.bottomRight,
                  [fg.withAlpha(220), fg.withAlpha(55)],
                ),
            );
          }
          row++;
        }
        break;
      case 'linen':
      case 'canvas_weave':
        final rng = math.Random(19);
        final stepF = (st * 0.22).clamp(4.0, 20.0);
        for (double y = 0; y < h; y += stepF) {
          c.drawLine(
            Offset(0, y),
            Offset(w.toDouble(), y),
            Paint()
              ..color = fg.withAlpha(35 + rng.nextInt(55))
              ..strokeWidth = kind == 'canvas_weave' ? 1.8 : 1.0,
          );
        }
        for (double x = 0; x < w; x += stepF) {
          c.drawLine(
            Offset(x, 0),
            Offset(x, h.toDouble()),
            Paint()
              ..color = fg.withAlpha(30 + rng.nextInt(50))
              ..strokeWidth = kind == 'canvas_weave' ? 1.8 : 1.0,
          );
        }
        break;
      case 'wood':
        for (double y = 0; y < h + st; y += (st * 0.26).clamp(6.0, 28.0)) {
          final p = Path()..moveTo(0, y);
          for (double x = 0; x <= w + 24; x += 24) {
            final wave = math.sin(x * 0.008 + y * 0.03) * (st * 0.18) +
                math.sin(x * 0.022) * (st * 0.06);
            p.lineTo(x, y + wave);
          }
          c.drawPath(p, pStroke..strokeWidth = (sw * 0.45).clamp(1.0, 4.0));
        }
        break;
      case 'terrazzo':
      case 'confetti':
        final rng = math.Random(kind == 'confetti' ? 777 : 313);
        final count = ((w * h) / (st * st * 2.2)).round().clamp(80, 1200);
        final palette = kind == 'confetti'
            ? [
                fg,
                const Color(0xFFFACC15),
                const Color(0xFF38BDF8),
                const Color(0xFFF472B6),
                const Color(0xFF4ADE80),
              ]
            : [fg, fg.withAlpha(180), fg.withAlpha(115), fg.withAlpha(75)];
        for (int i = 0; i < count; i++) {
          final cx = rng.nextDouble() * w;
          final cy = rng.nextDouble() * h;
          final rad = st * (0.14 + rng.nextDouble() * 0.24);
          final col = palette[i % palette.length];
          if (kind == 'confetti') {
            c.save();
            c.translate(cx, cy);
            c.rotate(rng.nextDouble() * math.pi);
            c.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromCenter(center: Offset.zero, width: rad * 1.4, height: rad * 0.55),
                const Radius.circular(2),
              ),
              Paint()..color = col,
            );
            c.restore();
          } else {
            final chip = Path();
            final sides = 4 + rng.nextInt(3);
            for (int k = 0; k < sides; k++) {
              final a = (k / sides) * math.pi * 2 + rng.nextDouble() * 0.5;
              final rr = rad * (0.55 + rng.nextDouble() * 0.55);
              final pt = Offset(cx + rr * math.cos(a), cy + rr * math.sin(a));
              if (k == 0) {
                chip.moveTo(pt.dx, pt.dy);
              } else {
                chip.lineTo(pt.dx, pt.dy);
              }
            }
            chip.close();
            c.drawPath(chip, Paint()..color = col);
          }
        }
        break;
      default:
        final rng = math.Random(normKind == 'stipple' ? 123 : 99);
        final pts = <Offset>[];
        final areaFactor = ((w * h) / (1920.0 * 1080.0)).clamp(0.04, 1.0);
        final baseCnt = normKind == 'stipple' ? 9000 : 5200;
        final cnt = isSwatchPreview
            ? 240
            : (baseCnt * areaFactor).round().clamp(180, 7000);
        for (int i = 0; i < cnt; i++) {
          pts.add(Offset(rng.nextDouble() * w, rng.nextDouble() * h));
        }
        c.drawPoints(
          ui.PointMode.points,
          pts,
          Paint()
            ..color = fg.withOpacity(
                (fg.opacity * (normKind == 'stipple' ? 0.55 : 0.36))
                    .clamp(0.0, 1.0))
            ..strokeWidth = normKind == 'stipple' ? 1.8 : 2.0,
        );
        break;
    }
    c.restore();
  }

  /// 52-Pattern & Custom Texture Full-Resolution Layer Renderer
  static Future<ui.Image> renderPatternLayer({
    required int w,
    required int h,
    required String kind,
    required Color fg,
    required Color bg,
    required double step,
  }) async {
    final rec = ui.PictureRecorder();
    final rect = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
    final c = Canvas(rec, rect);
    drawPatternOnCanvas(
      c,
      rect,
      kind: kind,
      fg: fg,
      bg: bg,
      step: step,
      opacity: 1.0,
    );
    final pic = rec.endRecording();
    final img = await pic.toImage(w, h);
    pic.dispose();
    return img;
  }
}

/// LRU GPU Tile Cache for ALL 52 Procedural Patterns — turns 2,000-27,000 draw calls/frame into ONE 0.05ms ImageShader!
class _PsPatternTileCache {
  static const int _maxEntries = 24;
  static final Map<String, ui.Image> _tiles = {};
  static final List<String> _lruOrder = [];
  static final Set<String> _building = {};

  static ui.Image? getTile({
    required String kind,
    required Color fg,
    required double step,
    VoidCallback? onReady,
  }) {
    final normKind = kind == 'diag_stripes' ? 'diagonal' : kind;
    final st = step.clamp(8.0, 180.0);
    final key = '$normKind|${fg.value}|${st.round()}';
    final existing = _tiles[key];
    if (existing != null) {
      _lruOrder.remove(key);
      _lruOrder.add(key);
      return existing;
    }
    if (_building.add(key)) {
      _bakeTileAsync(key, normKind, fg, st, onReady);
    }
    return null;
  }

  static Future<void> _bakeTileAsync(
    String key,
    String normKind,
    Color fg,
    double st,
    VoidCallback? onReady,
  ) async {
    try {
      // Exact integer multiple of step so stripes, diagonals, grids, dots & waves tile 100% seamlessly!
      final int mult = math.max(2, (256.0 / math.max(8.0, st)).round());
      final int sz = (st * mult).round().clamp(64, 448);
      final rec = ui.PictureRecorder();
      final rect = Rect.fromLTWH(0, 0, sz.toDouble(), sz.toDouble());
      final c = Canvas(rec, rect);
      _PsProStudioFxEngine.drawPatternOnCanvas(
        c,
        rect,
        kind: normKind,
        fg: fg.withOpacity(1.0),
        bg: const Color(0x00000000),
        step: st,
        opacity: 1.0,
      );
      final pic = rec.endRecording();
      final img = await pic.toImage(sz, sz);
      pic.dispose();

      _tiles[key] = img;
      _lruOrder.remove(key);
      _lruOrder.add(key);
      while (_lruOrder.length > _maxEntries) {
        final evictKey = _lruOrder.removeAt(0);
        try {
          _tiles.remove(evictKey)?.dispose();
        } catch (_) {}
      }
      _building.remove(key);
      onReady?.call();
    } catch (_) {
      _building.remove(key);
    }
  }
}

/// One Persistent User Custom Pattern Tile (Imported Image OR Defined from Layer/Canvas!)
class _PsCustomPatternItem {
  final String id;
  final String name;
  final String filePath;

  const _PsCustomPatternItem({
    required this.id,
    required this.name,
    required this.filePath,
  });

  String get patternKindId => 'custom:$id';

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'filePath': filePath,
      };

  factory _PsCustomPatternItem.fromJson(Map<String, dynamic> m) =>
      _PsCustomPatternItem(
        id: (m['id'] ?? '').toString(),
        name: (m['name'] ?? 'Custom Pattern').toString(),
        filePath: (m['filePath'] ?? '').toString(),
      );
}

/// Persistent Custom Patterns Library & Decoded GPU Tile Cache (Shared by fx Pattern Overlay & Top-Bar Pattern Tool!)
class _PsCustomPatternStore {
  static final List<_PsCustomPatternItem> _items = [];
  static final Map<String, ui.Image> _decodedCache = {};
  static bool _loaded = false;

  static List<_PsCustomPatternItem> get items => List.unmodifiable(_items);

  static Directory get _dir {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final d = Directory(p.join(appData, 'FFmpegStudioPro', 'custom_patterns'));
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static File get _manifestFile => File(p.join(_dir.path, 'patterns.json'));

  static ui.Image? getCachedImageByKind(String kindId) {
    if (!kindId.startsWith('custom:')) return null;
    final id = kindId.substring(7);
    return _decodedCache[id];
  }

  static Future<ui.Image?> _decodeTileImage(String path) async {
    try {
      if (!File(path).existsSync()) return null;
      final bytes = await File(path).readAsBytes();
      final probe = await ui.instantiateImageCodec(bytes);
      final f = await probe.getNextFrame();
      probe.dispose();
      final img = f.image;
      if (img.width <= 512 && img.height <= 512) return img;
      final s = 512.0 / math.max(img.width, img.height);
      final tw = (img.width * s).round().clamp(32, 512);
      final th = (img.height * s).round().clamp(32, 512);
      img.dispose();
      final safe = await ui.instantiateImageCodec(
        bytes,
        targetWidth: tw,
        targetHeight: th,
      );
      final sf = await safe.getNextFrame();
      safe.dispose();
      return sf.image;
    } catch (_) {
      return null;
    }
  }

  static Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = _manifestFile;
      if (!f.existsSync()) return;
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is List) {
        _items.clear();
        for (final entry in decoded) {
          if (entry is Map) {
            final item = _PsCustomPatternItem.fromJson(
              Map<String, dynamic>.from(entry),
            );
            if (item.id.isNotEmpty && File(item.filePath).existsSync()) {
              _items.add(item);
              final img = await _decodeTileImage(item.filePath);
              if (img != null) _decodedCache[item.id] = img;
            }
          }
        }
      }
    } catch (_) {}
  }

  static void _saveManifest() {
    try {
      _manifestFile.writeAsStringSync(
        const JsonEncoder.withIndent('  ')
            .convert(_items.map((e) => e.toJson()).toList()),
        flush: true,
      );
    } catch (_) {}
  }

  static Future<_PsCustomPatternItem?> importFromFile(String srcPath) async {
    await ensureLoaded();
    try {
      final img = await _decodeTileImage(srcPath);
      if (img == null) return null;
      final id = 'cp_${DateTime.now().microsecondsSinceEpoch}';
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) {
        img.dispose();
        return null;
      }
      final savedPath = p.join(_dir.path, '$id.png');
      await File(savedPath)
          .writeAsBytes(bd.buffer.asUint8List(), flush: true);
      final item = _PsCustomPatternItem(
        id: id,
        name: p.basenameWithoutExtension(srcPath),
        filePath: savedPath,
      );
      _items.insert(0, item);
      _decodedCache[id] = img;
      _saveManifest();
      return item;
    } catch (_) {
      return null;
    }
  }

  static Future<_PsCustomPatternItem?> savePngBytesAsPattern(
      Uint8List pngBytes, String name) async {
    await ensureLoaded();
    try {
      final id = 'cp_${DateTime.now().microsecondsSinceEpoch}';
      final savedPath = p.join(_dir.path, '$id.png');
      await File(savedPath).writeAsBytes(pngBytes, flush: true);
      final img = await _decodeTileImage(savedPath);
      if (img == null) return null;
      final item = _PsCustomPatternItem(
        id: id,
        name: name.trim().isEmpty ? 'Custom Pattern' : name.trim(),
        filePath: savedPath,
      );
      _items.insert(0, item);
      _decodedCache[id] = img;
      _saveManifest();
      return item;
    } catch (_) {
      return null;
    }
  }

  static void deletePattern(String id) {
    final idx = _items.indexWhere((e) => e.id == id);
    if (idx != -1) {
      final item = _items.removeAt(idx);
      try {
        final f = File(item.filePath);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
      _saveManifest();
    }
    try {
      _decodedCache.remove(id)?.dispose();
    } catch (_) {}
  }
}

/// Crisp Mini Visual Swatch Preview Painter for ALL 52 Built-In & Custom Patterns!
class _PsPatternSwatchPainter extends CustomPainter {
  final String kind;
  final Color fg;
  final Color bg;

  const _PsPatternSwatchPainter({
    required this.kind,
    required this.fg,
    required this.bg,
  });

  @override
  void paint(Canvas canvas, Size size) {
    _PsProStudioFxEngine.drawPatternOnCanvas(
      canvas,
      Offset.zero & size,
      kind: kind,
      fg: fg,
      bg: bg,
      step: 16.0,
      opacity: 1.0,
      isSwatchPreview: true,
    );
  }

  @override
  bool shouldRepaint(covariant _PsPatternSwatchPainter old) =>
      old.kind != kind || old.fg != fg || old.bg != bg;
}

/// Live RGB Histogram Painter for Color Tab
class _PsHistogramPainter extends CustomPainter {
  final List<double> r;
  final List<double> g;
  final List<double> b;

  const _PsHistogramPainter({required this.r, required this.g, required this.b});

  @override
  void paint(Canvas canvas, Size size) {
    final int n = r.length;
    if (n == 0) return;
    final bw = size.width / n;
    void drawChan(List<double> bins, Color col) {
      final path = Path()..moveTo(0, size.height);
      for (int i = 0; i < n; i++) {
        final x = (i + 0.5) * bw;
        final y = size.height - (bins[i].clamp(0.0, 1.0) * (size.height - 4));
        path.lineTo(x, y);
      }
      path.lineTo(size.width, size.height);
      path.close();
      canvas.drawPath(path, Paint()..color = col.withAlpha(95));
      canvas.drawPath(
        path,
        Paint()
          ..color = col.withAlpha(190)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
    }

    drawChan(r, const Color(0xFFEF4444));
    drawChan(g, const Color(0xFF22C55E));
    drawChan(b, const Color(0xFF3B82F6));
  }

  @override
  bool shouldRepaint(covariant _PsHistogramPainter old) =>
      !identical(old.r, r) || !identical(old.g, g) || !identical(old.b, b);
}

/// ============================================================================
/// REAL TEXTURE-PRESERVING PHOTOSHOP HEALING, REMOVE, PATCH & CONTENT-AWARE ENGINE
/// (Zero Blur! Uses Concentric Exemplar Patch Matching + Seamless Boundary Tone Blending!)
/// ============================================================================
class _PsContentAwareHealingEngine {
  static Future<ui.Image> rgbaToUiImagePublic(Uint8List straightRgba, int w, int h) =>
      _rgbaToUiImage(straightRgba, w, h);

  /// Extracts ONLY the newly retouched/healed/removed pixels from [compositeAfter] vs [compositeBefore]
  /// and composites them cleanly onto [existingLayerCanvasImg] (or a 100% transparent layer if null!).
  /// Enables authentic Photoshop non-destructive retouching with Sample: Current & Below / All Layers!
  static Future<ui.Image> compositeRetouchDeltaOntoLayer({
    required ui.Image compositeBefore,
    required ui.Image compositeAfter,
    required ui.Image? existingLayerCanvasImg,
    Uint8List? restrictToMask,
  }) async {
    final w = compositeAfter.width;
    final h = compositeAfter.height;
    final afterRgba = await _extractStraightRgba(compositeAfter);
    if (afterRgba == null) return compositeAfter;
    final beforeRgba = (compositeBefore.width == w && compositeBefore.height == h)
        ? await _extractStraightRgba(compositeBefore)
        : null;
    final existingRgba = (existingLayerCanvasImg != null &&
            existingLayerCanvasImg.width == w &&
            existingLayerCanvasImg.height == h)
        ? await _extractStraightRgba(existingLayerCanvasImg)
        : null;

    final out = existingRgba != null
        ? Uint8List.fromList(existingRgba)
        : Uint8List(w * h * 4); // Starts 100% transparent when on an empty/new retouch layer!

    final useMask = restrictToMask != null && restrictToMask.length == w * h;
    for (int i = 0; i < w * h; i++) {
      final o = i * 4;
      final bool copyPixel;
      if (useMask) {
        copyPixel = restrictToMask[i] != 0;
      } else if (beforeRgba != null) {
        copyPixel = afterRgba[o] != beforeRgba[o] ||
            afterRgba[o + 1] != beforeRgba[o + 1] ||
            afterRgba[o + 2] != beforeRgba[o + 2] ||
            afterRgba[o + 3] != beforeRgba[o + 3];
      } else {
        copyPixel = true;
      }
      if (copyPixel) {
        out[o] = afterRgba[o];
        out[o + 1] = afterRgba[o + 1];
        out[o + 2] = afterRgba[o + 2];
        out[o + 3] = afterRgba[o + 3];
      }
    }
    return _rgbaToUiImage(out, w, h);
  }

  /// Morphological dilation (grows mask by [radiusPx] to completely eat anti-aliased edge halos!)
  static ({Uint8List mask, int minX, int minY, int maxX, int maxY}) dilateBinaryMask({
    required Uint8List mask,
    required int w,
    required int h,
    required int minX,
    required int minY,
    required int maxX,
    required int maxY,
    int radiusPx = 3,
  }) {
    if (radiusPx <= 0 || maxX < minX || maxY < minY) {
      return (mask: mask, minX: minX, minY: minY, maxX: maxX, maxY: maxY);
    }
    final out = Uint8List.fromList(mask);
    final r = radiusPx.clamp(1, 8);
    final r2 = r * r;
    for (int y = minY; y <= maxY; y++) {
      final row = y * w;
      for (int x = minX; x <= maxX; x++) {
        if (mask[row + x] == 0) continue;
        // Only dilate boundary pixels for O(perimeter) ultra-fast speed!
        final isBorder = x == 0 ||
            x == w - 1 ||
            y == 0 ||
            y == h - 1 ||
            mask[row + x - 1] == 0 ||
            mask[row + x + 1] == 0 ||
            mask[row - w + x] == 0 ||
            mask[row + w + x] == 0;
        if (!isBorder) continue;
        for (int dy = -r; dy <= r; dy++) {
          final ny = y + dy;
          if (ny < 0 || ny >= h) continue;
          final nr = ny * w;
          for (int dx = -r; dx <= r; dx++) {
            if (dx * dx + dy * dy > r2) continue;
            final nx = x + dx;
            if (nx >= 0 && nx < w) out[nr + nx] = 1;
          }
        }
      }
    }
    return (
      mask: out,
      minX: (minX - r).clamp(0, w - 1),
      minY: (minY - r).clamp(0, h - 1),
      maxX: (maxX + r).clamp(0, w - 1),
      maxY: (maxY + r).clamp(0, h - 1),
    );
  }

  static Future<ui.Image> _rgbaToUiImage(Uint8List straightRgba, int w, int h) async {
    // Convert straight RGBA to premultiplied RGBA for ui.ImageDescriptor.raw
    final premul = Uint8List(straightRgba.length);
    for (int i = 0; i < straightRgba.length; i += 4) {
      final a = straightRgba[i + 3];
      if (a == 255) {
        premul[i] = straightRgba[i];
        premul[i + 1] = straightRgba[i + 1];
        premul[i + 2] = straightRgba[i + 2];
        premul[i + 3] = 255;
      } else if (a == 0) {
        premul[i] = 0;
        premul[i + 1] = 0;
        premul[i + 2] = 0;
        premul[i + 3] = 0;
      } else {
        premul[i] = (straightRgba[i] * a) ~/ 255;
        premul[i + 1] = (straightRgba[i + 1] * a) ~/ 255;
        premul[i + 2] = (straightRgba[i + 2] * a) ~/ 255;
        premul[i + 3] = a;
      }
    }
    final buf = await ui.ImmutableBuffer.fromUint8List(premul);
    final desc = ui.ImageDescriptor.raw(
      buf,
      width: w,
      height: h,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await desc.instantiateCodec();
    final frame = await codec.getNextFrame();
    codec.dispose();
    desc.dispose();
    buf.dispose();
    return frame.image;
  }

  static Future<Uint8List?> _extractStraightRgba(ui.Image img) async {
    final bd = await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    if (bd != null) return Uint8List.fromList(bd.buffer.asUint8List());
    final raw = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (raw == null) return null;
    final out = Uint8List.fromList(raw.buffer.asUint8List());
    for (int i = 0; i < out.length; i += 4) {
      final a = out[i + 3];
      if (a > 0 && a < 255) {
        out[i] = ((out[i] * 255) ~/ a).clamp(0, 255);
        out[i + 1] = ((out[i + 1] * 255) ~/ a).clamp(0, 255);
        out[i + 2] = ((out[i + 2] * 255) ~/ a).clamp(0, 255);
      }
    }
    return out;
  }

  /// Rasterizes brush stroke points into a tight binary mask (1 = masked pixel, 0 = clean pixel)
  static ({Uint8List mask, int minX, int minY, int maxX, int maxY}) buildStrokeMask({
    required int w,
    required int h,
    required List<Offset> points,
    required double radiusPx,
  }) {
    final mask = Uint8List(w * h);
    final r = radiusPx.clamp(2.0, 260.0);
    final r2 = r * r;
    int minX = w, minY = h, maxX = -1, maxY = -1;

    void stampCircle(double cx, double cy) {
      final x0 = (cx - r).floor().clamp(0, w - 1);
      final x1 = (cx + r).ceil().clamp(0, w - 1);
      final y0 = (cy - r).floor().clamp(0, h - 1);
      final y1 = (cy + r).ceil().clamp(0, h - 1);
      if (x0 < minX) minX = x0;
      if (y0 < minY) minY = y0;
      if (x1 > maxX) maxX = x1;
      if (y1 > maxY) maxY = y1;
      for (int y = y0; y <= y1; y++) {
        final dy = y - cy;
        final dy2 = dy * dy;
        final row = y * w;
        for (int x = x0; x <= x1; x++) {
          final dx = x - cx;
          if (dx * dx + dy2 <= r2) {
            mask[row + x] = 1;
          }
        }
      }
    }

    if (points.length == 1) {
      stampCircle(points.first.dx, points.first.dy);
    } else {
      final step = math.max(1.5, r * 0.35);
      for (int i = 1; i < points.length; i++) {
        final a = points[i - 1];
        final b = points[i];
        final d = (b - a).distance;
        final steps = math.max(1, (d / step).ceil());
        for (int s = 0; s <= steps; s++) {
          final t = s / steps;
          stampCircle(a.dx + (b.dx - a.dx) * t, a.dy + (b.dy - a.dy) * t);
        }
      }
    }
    return (mask: mask, minX: minX, minY: minY, maxX: maxX, maxY: maxY);
  }

  /// Rasterizes a closed polygon into a tight binary mask (scanline even-odd fill)
  static ({Uint8List mask, int minX, int minY, int maxX, int maxY}) buildPolygonMask({
    required int w,
    required int h,
    required List<Offset> poly,
  }) {
    final mask = Uint8List(w * h);
    if (poly.length < 3) {
      return (mask: mask, minX: 0, minY: 0, maxX: -1, maxY: -1);
    }
    double fMinX = double.infinity, fMinY = double.infinity;
    double fMaxX = -double.infinity, fMaxY = -double.infinity;
    for (final pt in poly) {
      if (pt.dx < fMinX) fMinX = pt.dx;
      if (pt.dy < fMinY) fMinY = pt.dy;
      if (pt.dx > fMaxX) fMaxX = pt.dx;
      if (pt.dy > fMaxY) fMaxY = pt.dy;
    }
    final minX = fMinX.floor().clamp(0, w - 1);
    final minY = fMinY.floor().clamp(0, h - 1);
    final maxX = fMaxX.ceil().clamp(0, w - 1);
    final maxY = fMaxY.ceil().clamp(0, h - 1);
    final n = poly.length;
    final xs = <double>[];

    for (int y = minY; y <= maxY; y++) {
      final fy = y + 0.5;
      xs.clear();
      for (int i = 0, j = n - 1; i < n; j = i++) {
        final yi = poly[i].dy, yj = poly[j].dy;
        if ((yi > fy) != (yj > fy)) {
          final xInt =
              poly[i].dx + (fy - yi) * (poly[j].dx - poly[i].dx) / (yj - yi);
          xs.add(xInt);
        }
      }
      if (xs.length < 2) continue;
      xs.sort();
      final row = y * w;
      for (int k = 0; k + 1 < xs.length; k += 2) {
        final sx = xs[k].ceil().clamp(minX, maxX);
        final ex = xs[k + 1].floor().clamp(minX, maxX);
        for (int x = sx; x <= ex; x++) {
          mask[row + x] = 1;
        }
      }
    }
    return (mask: mask, minX: minX, minY: minY, maxX: maxX, maxY: maxY);
  }

  /// CORE TEXTURE-PRESERVING EXEMPLAR INPAINTING (Used by Spot Healing, Remove Tool & Content-Aware Fill!)
  /// Copies REAL crisp surrounding texture patches from outside the mask inward + seamless edge tone matching!
  static void _inpaintExemplarInPlace({
    required Uint8List rgba,
    required Uint8List mask,
    required int w,
    required int h,
    required int minX,
    required int minY,
    required int maxX,
    required int maxY,
    int extraSearchRadius = 48,
  }) {
    if (maxX < minX || maxY < minY) return;
    final maskW = maxX - minX + 1;
    final maskH = maxY - minY + 1;
    final maxSide = math.max(maskW, maskH);

    // Choose crisp patch half-size based on region size (keeps textures & edges razor-sharp!)
    final int minDim = math.min(w, h);
    if (minDim < 5) return;
    final int rawHalfP = maxSide > 140 ? 6 : (maxSide > 50 ? 5 : 4);
    final int halfP = math.min(rawHalfP, (minDim - 3) ~/ 2).clamp(1, 6);
    final int tileStep = math.max(2, halfP);

    // Working validity map: 1 = clean/filled valid pixel, 0 = still unfilled
    final valid = Uint8List(w * h);
    int remaining = 0;
    for (int i = 0; i < w * h; i++) {
      if (mask[i] == 0) {
        valid[i] = 1;
      } else {
        remaining++;
      }
    }
    if (remaining == 0) return;

    // Build clean candidate source patch centers strictly OUTSIDE the original mask!
    final int pad = (extraSearchRadius + maxSide ~/ 2).clamp(32, 160);
    final sMinX = (minX - pad).clamp(halfP, w - 1 - halfP);
    final sMaxX = (maxX + pad).clamp(halfP, w - 1 - halfP);
    final sMinY = (minY - pad).clamp(halfP, h - 1 - halfP);
    final sMaxY = (maxY + pad).clamp(halfP, h - 1 - halfP);

    final int candStride =
        ((sMaxX - sMinX) * (sMaxY - sMinY) > 120000) ? 7 : ((sMaxX - sMinX) * (sMaxY - sMinY) > 40000 ? 5 : 3);
    final candX = <int>[];
    final candY = <int>[];

    for (int cy = sMinY; cy <= sMaxY; cy += candStride) {
      for (int cx = sMinX; cx <= sMaxX; cx += candStride) {
        // Check that this entire candidate patch lies strictly OUTSIDE original mask!
        bool clean = true;
        for (int dy = -halfP; dy <= halfP && clean; dy += 2) {
          final r = (cy + dy) * w;
          for (int dx = -halfP; dx <= halfP; dx += 2) {
            if (mask[r + cx + dx] != 0) {
              clean = false;
              break;
            }
          }
        }
        if (clean) {
          candX.add(cx);
          candY.add(cy);
        }
      }
    }

    // Fallback if mask touches image edge tightly: relax to single-pixel outside mask check
    if (candX.isEmpty) {
      for (int cy = halfP; cy < h - halfP; cy += 6) {
        for (int cx = halfP; cx < w - halfP; cx += 6) {
          if (mask[cy * w + cx] == 0) {
            candX.add(cx);
            candY.add(cy);
          }
        }
      }
    }
    if (candX.isEmpty) return;

    // Cap candidates evenly to keep execution super snappy (< 250ms even on big 4K images!)
    const int maxCandidates = 420;
    if (candX.length > maxCandidates) {
      final step = candX.length / maxCandidates;
      final fx = <int>[];
      final fy = <int>[];
      for (int i = 0; i < maxCandidates; i++) {
        final idx = (i * step).floor().clamp(0, candX.length - 1);
        fx.add(candX[idx]);
        fy.add(candY[idx]);
      }
      candX
        ..clear()
        ..addAll(fx);
      candY
        ..clear()
        ..addAll(fy);
    }

    // Concentric Onion-Peel Exemplar Patch Synthesis (Outside -> Inward!)
    int safetyPasses = 0;
    while (remaining > 0 && safetyPasses < 60) {
      safetyPasses++;
      final frontierX = <int>[];
      final frontierY = <int>[];
      final frontierScore = <int>[];

      for (int y = minY; y <= maxY; y += tileStep) {
        for (int x = minX; x <= maxX; x += tileStep) {
          final idx = y * w + x;
          if (valid[idx] != 0) continue;
          // Count known neighbors around (x, y) — fill patches with MOST known context first!
          int known = 0;
          for (int dy = -halfP; dy <= halfP; dy += 2) {
            final ny = y + dy;
            if (ny < 0 || ny >= h) continue;
            final nr = ny * w;
            for (int dx = -halfP; dx <= halfP; dx += 2) {
              final nx = x + dx;
              if (nx >= 0 && nx < w && valid[nr + nx] != 0) known++;
            }
          }
          if (known > 0) {
            frontierX.add(x);
            frontierY.add(y);
            frontierScore.add(known);
          }
        }
      }

      // If strided grid missed thin leftover pixels, scan every single remaining pixel!
      if (frontierX.isEmpty) {
        for (int y = minY; y <= maxY; y++) {
          final r = y * w;
          for (int x = minX; x <= maxX; x++) {
            if (valid[r + x] == 0) {
              frontierX.add(x);
              frontierY.add(y);
              frontierScore.add(1);
            }
          }
        }
      }
      if (frontierX.isEmpty) break;

      // Sort frontier descending by known neighbor count (strongest structure context first!)
      final order = List<int>.generate(frontierX.length, (i) => i);
      order.sort((a, b) => frontierScore[b].compareTo(frontierScore[a]));

      int filledThisPass = 0;
      for (final oi in order) {
        final px = frontierX[oi];
        final py = frontierY[oi];
        if (valid[py * w + px] != 0) continue;

        // Gather known offsets inside patch (px, py) for fast SSD comparison
        final kDx = <int>[];
        final kDy = <int>[];
        final kR = <int>[];
        final kG = <int>[];
        final kB = <int>[];
        for (int dy = -halfP; dy <= halfP; dy += 2) {
          final ny = py + dy;
          if (ny < 0 || ny >= h) continue;
          final nr = ny * w;
          for (int dx = -halfP; dx <= halfP; dx += 2) {
            final nx = px + dx;
            if (nx < 0 || nx >= w) continue;
            if (valid[nr + nx] != 0) {
              final o = (nr + nx) * 4;
              kDx.add(dx);
              kDy.add(dy);
              kR.add(rgba[o]);
              kG.add(rgba[o + 1]);
              kB.add(rgba[o + 2]);
            }
          }
        }

        int bestIdx = 0;
        double bestCost = double.infinity;
        final kLen = kDx.length;

        for (int ci = 0; ci < candX.length; ci++) {
          final cx = candX[ci];
          final cy = candY[ci];
          // Prefer spatially nearby patches slightly so gradient/lighting matches naturally!
          final distBias = ((cx - px) * (cx - px) + (cy - py) * (cy - py)) * 0.015;
          double ssd = distBias;
          for (int k = 0; k < kLen; k++) {
            final sx = cx + kDx[k];
            final sy = cy + kDy[k];
            final so = (sy * w + sx) * 4;
            final dr = rgba[so] - kR[k];
            final dg = rgba[so + 1] - kG[k];
            final db = rgba[so + 2] - kB[k];
            ssd += dr * dr + dg * dg + db * db;
            if (ssd >= bestCost) break;
          }
          if (ssd < bestCost) {
            bestCost = ssd;
            bestIdx = ci;
          }
        }

        final bx = candX[bestIdx];
        final by = candY[bestIdx];

        // Compute gentle color-tone alignment offset between known border of target & source patch!
        double dMeanR = 0, dMeanG = 0, dMeanB = 0;
        if (kLen > 0) {
          for (int k = 0; k < kLen; k++) {
            final so = ((by + kDy[k]) * w + (bx + kDx[k])) * 4;
            dMeanR += (kR[k] - rgba[so]);
            dMeanG += (kG[k] - rgba[so + 1]);
            dMeanB += (kB[k] - rgba[so + 2]);
          }
          // Dampen shift (45%) so we match background gradient without washing out texture!
          dMeanR = (dMeanR / kLen * 0.45).clamp(-36.0, 36.0);
          dMeanG = (dMeanG / kLen * 0.45).clamp(-36.0, 36.0);
          dMeanB = (dMeanB / kLen * 0.45).clamp(-36.0, 36.0);
        }

        // Copy crisp source pixels into ALL unfilled pixels inside this patch!
        for (int dy = -halfP; dy <= halfP; dy++) {
          final ny = py + dy;
          if (ny < 0 || ny >= h) continue;
          final nr = ny * w;
          final sy = (by + dy).clamp(0, h - 1);
          final sr = sy * w;
          for (int dx = -halfP; dx <= halfP; dx++) {
            final nx = px + dx;
            if (nx < 0 || nx >= w) continue;
            final nIdx = nr + nx;
            if (valid[nIdx] == 0) {
              final sx = (bx + dx).clamp(0, w - 1);
              final so = (sr + sx) * 4;
              final no = nIdx * 4;
              rgba[no] = (rgba[so] + dMeanR).round().clamp(0, 255);
              rgba[no + 1] = (rgba[so + 1] + dMeanG).round().clamp(0, 255);
              rgba[no + 2] = (rgba[so + 2] + dMeanB).round().clamp(0, 255);
              rgba[no + 3] = math.max(rgba[no + 3], rgba[so + 3]);
              valid[nIdx] = 1;
              remaining--;
              filledThisPass++;
            }
          }
        }
      }
      if (filledThisPass == 0) break;
    }

    // Ultra-subtle 1-pixel edge anti-seam pass strictly on the outer 2px border of the mask
    // (keeps 100% of interior texture razor-sharp while hiding boundary transitions!)
    final copyRgba = Uint8List.fromList(rgba);
    for (int y = math.max(1, minY - 1); y <= math.min(h - 2, maxY + 1); y++) {
      final r = y * w;
      for (int x = math.max(1, minX - 1); x <= math.min(w - 2, maxX + 1); x++) {
        final idx = r + x;
        if (mask[idx] == 0) continue;
        // Only smooth pixels directly touching the clean exterior boundary!
        final touchesOuter = mask[idx - 1] == 0 ||
            mask[idx + 1] == 0 ||
            mask[idx - w] == 0 ||
            mask[idx + w] == 0;
        if (!touchesOuter) continue;
        final o = idx * 4;
        for (int ch = 0; ch < 3; ch++) {
          final avg = (copyRgba[o + ch] * 4 +
                  copyRgba[(idx - 1) * 4 + ch] +
                  copyRgba[(idx + 1) * 4 + ch] +
                  copyRgba[(idx - w) * 4 + ch] +
                  copyRgba[(idx + w) * 4 + ch]) ~/
              8;
          rgba[o + ch] = avg;
        }
      }
    }
  }

  /// 1. Crisp Texture-Preserving Spot Healing Brush & Remove Tool (NO BLUR!)
  static Future<ui.Image> applyTextureSpotHealing({
    required ui.Image sourceImage,
    required List<Offset> points,
    required double radiusImgPx,
    bool isRemoveTool = false,
  }) async {
    final w = sourceImage.width;
    final h = sourceImage.height;
    final rgba = await _extractStraightRgba(sourceImage);
    if (rgba == null) return sourceImage;

    final m = buildStrokeMask(w: w, h: h, points: points, radiusPx: radiusImgPx);
    _inpaintExemplarInPlace(
      rgba: rgba,
      mask: m.mask,
      w: w,
      h: h,
      minX: m.minX,
      minY: m.minY,
      maxX: m.maxX,
      maxY: m.maxY,
      extraSearchRadius: isRemoveTool ? 88 : 48,
    );
    return _rgbaToUiImage(rgba, w, h);
  }

  /// 2. 1-Click Content-Aware Fill for ANY Selection Mask (Watermarks, Logos, Objects!)
  static Future<ui.Image> applyContentAwareFill({
    required ui.Image sourceImage,
    required Uint8List binaryMask,
    required int minX,
    required int minY,
    required int maxX,
    required int maxY,
  }) async {
    final w = sourceImage.width;
    final h = sourceImage.height;
    final rgba = await _extractStraightRgba(sourceImage);
    if (rgba == null) return sourceImage;

    _inpaintExemplarInPlace(
      rgba: rgba,
      mask: binaryMask,
      w: w,
      h: h,
      minX: minX,
      minY: minY,
      maxX: maxX,
      maxY: maxY,
      extraSearchRadius: 96,
    );
    return _rgbaToUiImage(rgba, w, h);
  }

  /// 3. Photoshop Healing Brush Tool (Alt+Click Source -> Crisp Texture Transfer + Auto Lighting/Color Match!)
  static Future<ui.Image> applyHealingBrush({
    required ui.Image sourceImage,
    required List<Offset> strokePoints,
    required Offset deltaImg, // strokeStart - altSource
    required double radiusImgPx,
    required double hardness,
  }) async {
    final w = sourceImage.width;
    final h = sourceImage.height;
    final srcRgba = await _extractStraightRgba(sourceImage);
    if (srcRgba == null) return sourceImage;
    final outRgba = Uint8List.fromList(srcRgba);

    final m = buildStrokeMask(w: w, h: h, points: strokePoints, radiusPx: radiusImgPx);
    if (m.maxX < m.minX || m.maxY < m.minY) return sourceImage;

    final dxOff = deltaImg.dx.round();
    final dyOff = deltaImg.dy.round();

    // Measure average lighting/color on the clean perimeter ring around destination vs. source perimeter!
    double dstRingR = 0, dstRingG = 0, dstRingB = 0;
    double srcRingR = 0, srcRingG = 0, srcRingB = 0;
    int ringCount = 0;

    final pMinX = (m.minX - 6).clamp(0, w - 1);
    final pMaxX = (m.maxX + 6).clamp(0, w - 1);
    final pMinY = (m.minY - 6).clamp(0, h - 1);
    final pMaxY = (m.maxY + 6).clamp(0, h - 1);

    for (int y = pMinY; y <= pMaxY; y++) {
      final r = y * w;
      for (int x = pMinX; x <= pMaxX; x++) {
        if (m.mask[r + x] != 0) continue;
        // Check if within 4px outside the mask
        bool near = false;
        for (int oy = -3; oy <= 3 && !near; oy += 3) {
          final ny = (y + oy).clamp(0, h - 1);
          for (int ox = -3; ox <= 3; ox += 3) {
            final nx = (x + ox).clamp(0, w - 1);
            if (m.mask[ny * w + nx] != 0) {
              near = true;
              break;
            }
          }
        }
        if (!near) continue;
        final sx = x - dxOff;
        final sy = y - dyOff;
        if (sx < 0 || sx >= w || sy < 0 || sy >= h) continue;
        final doff = (r + x) * 4;
        final soff = (sy * w + sx) * 4;
        dstRingR += srcRgba[doff];
        dstRingG += srcRgba[doff + 1];
        dstRingB += srcRgba[doff + 2];
        srcRingR += srcRgba[soff];
        srcRingG += srcRgba[soff + 1];
        srcRingB += srcRgba[soff + 2];
        ringCount++;
      }
    }

    final double shiftR = ringCount > 0 ? (dstRingR - srcRingR) / ringCount : 0.0;
    final double shiftG = ringCount > 0 ? (dstRingG - srcRingG) / ringCount : 0.0;
    final double shiftB = ringCount > 0 ? (dstRingB - srcRingB) / ringCount : 0.0;

    // Build smooth feather weight map inside stroke for seamless Photoshop edges!
    final featherPx = math.max(2.0, radiusImgPx * (1.0 - hardness.clamp(0.0, 0.92)) * 0.65);
    final distMap = Float32List(w * h);
    for (int y = m.minY; y <= m.maxY; y++) {
      final r = y * w;
      for (int x = m.minX; x <= m.maxX; x++) {
        if (m.mask[r + x] == 0) continue;
        double minD = featherPx;
        final checkR = featherPx.ceil().clamp(1, 14);
        for (int oy = -checkR; oy <= checkR; oy += 2) {
          final ny = y + oy;
          for (int ox = -checkR; ox <= checkR; ox += 2) {
            final nx = x + ox;
            if (nx < 0 || nx >= w || ny < 0 || ny >= h || m.mask[ny * w + nx] == 0) {
              final d = math.sqrt((ox * ox + oy * oy).toDouble());
              if (d < minD) minD = d;
            }
          }
        }
        distMap[r + x] = (minD / featherPx).clamp(0.0, 1.0);
      }
    }

    for (int y = m.minY; y <= m.maxY; y++) {
      final r = y * w;
      for (int x = m.minX; x <= m.maxX; x++) {
        final idx = r + x;
        if (m.mask[idx] == 0) continue;
        final sx = x - dxOff;
        final sy = y - dyOff;
        if (sx < 0 || sx >= w || sy < 0 || sy >= h) continue;
        final t = distMap[idx];
        final smoothT = t * t * (3.0 - 2.0 * t); // Hermite smoothstep feather
        final doff = idx * 4;
        final soff = (sy * w + sx) * 4;
        final healedR = (srcRgba[soff] + shiftR).clamp(0.0, 255.0);
        final healedG = (srcRgba[soff + 1] + shiftG).clamp(0.0, 255.0);
        final healedB = (srcRgba[soff + 2] + shiftB).clamp(0.0, 255.0);
        outRgba[doff] = (srcRgba[doff] * (1.0 - smoothT) + healedR * smoothT).round().clamp(0, 255);
        outRgba[doff + 1] = (srcRgba[doff + 1] * (1.0 - smoothT) + healedG * smoothT).round().clamp(0, 255);
        outRgba[doff + 2] = (srcRgba[doff + 2] * (1.0 - smoothT) + healedB * smoothT).round().clamp(0, 255);
      }
    }

    return _rgbaToUiImage(outRgba, w, h);
  }

  /// 4. Photoshop Patch Tool (Draw Loop around unwanted area -> Drag onto clean area -> Seamless Patch!)
  static Future<ui.Image> applyPatchTool({
    required ui.Image sourceImage,
    required List<Offset> loopPointsImg,
    required Offset dragOffsetImg,
  }) async {
    final w = sourceImage.width;
    final h = sourceImage.height;
    final srcRgba = await _extractStraightRgba(sourceImage);
    if (srcRgba == null) return sourceImage;
    final outRgba = Uint8List.fromList(srcRgba);

    final m = buildPolygonMask(w: w, h: h, poly: loopPointsImg);
    if (m.maxX < m.minX || m.maxY < m.minY) return sourceImage;

    final dxOff = dragOffsetImg.dx.round();
    final dyOff = dragOffsetImg.dy.round();

    // Measure color/lighting difference between target boundary & clean dragged source boundary!
    double dstR = 0, dstG = 0, dstB = 0;
    double srcR = 0, srcG = 0, srcB = 0;
    int cnt = 0;
    for (int y = math.max(1, m.minY - 3); y <= math.min(h - 2, m.maxY + 3); y++) {
      final r = y * w;
      for (int x = math.max(1, m.minX - 3); x <= math.min(w - 2, m.maxX + 3); x++) {
        if (m.mask[r + x] != 0) continue;
        final near = m.mask[r + x - 1] != 0 ||
            m.mask[r + x + 1] != 0 ||
            m.mask[r - w + x] != 0 ||
            m.mask[r + w + x] != 0;
        if (!near) continue;
        final sx = (x + dxOff).clamp(0, w - 1);
        final sy = (y + dyOff).clamp(0, h - 1);
        final doff = (r + x) * 4;
        final soff = (sy * w + sx) * 4;
        dstR += srcRgba[doff];
        dstG += srcRgba[doff + 1];
        dstB += srcRgba[doff + 2];
        srcR += srcRgba[soff];
        srcG += srcRgba[soff + 1];
        srcB += srcRgba[soff + 2];
        cnt++;
      }
    }
    final shiftR = cnt > 0 ? (dstR - srcR) / cnt : 0.0;
    final shiftG = cnt > 0 ? (dstG - srcG) / cnt : 0.0;
    final shiftB = cnt > 0 ? (dstB - srcB) / cnt : 0.0;

    // Copy crisp dragged texture + tone-matched seamless 5px edge feather
    const int featherR = 5;
    for (int y = m.minY; y <= m.maxY; y++) {
      final r = y * w;
      for (int x = m.minX; x <= m.maxX; x++) {
        final idx = r + x;
        if (m.mask[idx] == 0) continue;
        final sx = (x + dxOff).clamp(0, w - 1);
        final sy = (y + dyOff).clamp(0, h - 1);
        double minD = featherR.toDouble();
        for (int oy = -featherR; oy <= featherR; oy += 2) {
          final ny = y + oy;
          for (int ox = -featherR; ox <= featherR; ox += 2) {
            final nx = x + ox;
            if (nx < 0 || nx >= w || ny < 0 || ny >= h || m.mask[ny * w + nx] == 0) {
              final d = math.sqrt((ox * ox + oy * oy).toDouble());
              if (d < minD) minD = d;
            }
          }
        }
        final t = (minD / featherR).clamp(0.0, 1.0);
        final sm = t * t * (3.0 - 2.0 * t);
        final doff = idx * 4;
        final soff = (sy * w + sx) * 4;
        final pr = (srcRgba[soff] + shiftR).clamp(0.0, 255.0);
        final pg = (srcRgba[soff + 1] + shiftG).clamp(0.0, 255.0);
        final pb = (srcRgba[soff + 2] + shiftB).clamp(0.0, 255.0);
        outRgba[doff] = (srcRgba[doff] * (1.0 - sm) + pr * sm).round().clamp(0, 255);
        outRgba[doff + 1] = (srcRgba[doff + 1] * (1.0 - sm) + pg * sm).round().clamp(0, 255);
        outRgba[doff + 2] = (srcRgba[doff + 2] * (1.0 - sm) + pb * sm).round().clamp(0, 255);
      }
    }
    return _rgbaToUiImage(outRgba, w, h);
  }

  /// 5. Photoshop Content-Aware Move Tool (Move Object to New Location + Auto Content-Aware Fill Old Hole!)
  static Future<ui.Image> applyContentAwareMove({
    required ui.Image sourceImage,
    required List<Offset> loopPointsImg,
    required Offset moveOffsetImg,
  }) async {
    final w = sourceImage.width;
    final h = sourceImage.height;
    final srcRgba = await _extractStraightRgba(sourceImage);
    if (srcRgba == null) return sourceImage;
    final outRgba = Uint8List.fromList(srcRgba);

    final m = buildPolygonMask(w: w, h: h, poly: loopPointsImg);
    if (m.maxX < m.minX || m.maxY < m.minY) return sourceImage;

    // Step 1: Content-Aware Fill the original hole left behind!
    _inpaintExemplarInPlace(
      rgba: outRgba,
      mask: m.mask,
      w: w,
      h: h,
      minX: m.minX,
      minY: m.minY,
      maxX: m.maxX,
      maxY: m.maxY,
      extraSearchRadius: 72,
    );

    // Step 2: Paste the moved object at the new position with seamless feathered edges!
    final dxOff = moveOffsetImg.dx.round();
    final dyOff = moveOffsetImg.dy.round();
    const int featherR = 4;
    for (int y = m.minY; y <= m.maxY; y++) {
      final r = y * w;
      for (int x = m.minX; x <= m.maxX; x++) {
        final idx = r + x;
        if (m.mask[idx] == 0) continue;
        final nx = x + dxOff;
        final ny = y + dyOff;
        if (nx < 0 || nx >= w || ny < 0 || ny >= h) continue;
        double minD = featherR.toDouble();
        for (int oy = -featherR; oy <= featherR; oy += 2) {
          final cy = y + oy;
          for (int ox = -featherR; ox <= featherR; ox += 2) {
            final cx = x + ox;
            if (cx < 0 || cx >= w || cy < 0 || cy >= h || m.mask[cy * w + cx] == 0) {
              final d = math.sqrt((ox * ox + oy * oy).toDouble());
              if (d < minD) minD = d;
            }
          }
        }
        final t = (minD / featherR).clamp(0.0, 1.0);
        final sm = t * t * (3.0 - 2.0 * t);
        final soff = idx * 4;
        final doff = (ny * w + nx) * 4;
        outRgba[doff] = (outRgba[doff] * (1.0 - sm) + srcRgba[soff] * sm).round().clamp(0, 255);
        outRgba[doff + 1] = (outRgba[doff + 1] * (1.0 - sm) + srcRgba[soff + 1] * sm).round().clamp(0, 255);
        outRgba[doff + 2] = (outRgba[doff + 2] * (1.0 - sm) + srcRgba[soff + 2] * sm).round().clamp(0, 255);
      }
    }

    return _rgbaToUiImage(outRgba, w, h);
  }
}

