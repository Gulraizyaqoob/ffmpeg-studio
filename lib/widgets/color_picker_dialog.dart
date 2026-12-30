import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../services/color_eyedropper_service.dart';

/// Pro Desktop NLE Theme Palette (Obsidian Pro, Premiere Graphite, Midnight Neon)
class StudioThemePalette {
  final String id;
  final String name;
  final String subtitle;
  final Color bgBase;
  final Color bgPanel;
  final Color bgSurface;
  final Color bgHeader;
  final Color bgInput;
  final Color stageBg;
  final Color border;
  final Color borderStrong;
  final Color accent;
  final Color accentSoft;
  final Color accentAlt;
  final Color textPrimary;
  final Color textMuted;

  const StudioThemePalette({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.bgBase,
    required this.bgPanel,
    required this.bgSurface,
    required this.bgHeader,
    required this.bgInput,
    required this.stageBg,
    required this.border,
    required this.borderStrong,
    required this.accent,
    required this.accentSoft,
    required this.accentAlt,
    required this.textPrimary,
    required this.textMuted,
  });
}

/// Global Theme Manager shared across HomeScreen, Resources, Properties & Timeline
class StudioTheme {
  static const StudioThemePalette obsidianPro = StudioThemePalette(
    id: 'obsidian',
    name: 'Obsidian Pro',
    subtitle: 'CapCut / DaVinci matte black + crisp cyan',
    bgBase: Color(0xFF090B10),
    bgPanel: Color(0xFF11141C),
    bgSurface: Color(0xFF171C27),
    bgHeader: Color(0xFF0E1118),
    bgInput: Color(0xFF0C0F15),
    stageBg: Color(0xFF05070B),
    border: Color(0x14FFFFFF),
    borderStrong: Color(0x26FFFFFF),
    accent: Color(0xFF06B6D4),
    accentSoft: Color(0xFF22D3EE),
    accentAlt: Color(0xFF8B5CF6),
    textPrimary: Color(0xFFF1F5F9),
    textMuted: Color(0xFF8A94A6),
  );

  static const StudioThemePalette premiereGraphite = StudioThemePalette(
    id: 'graphite',
    name: 'Premiere Graphite',
    subtitle: 'Soft studio charcoal + cobalt blue (eye-comfort)',
    bgBase: Color(0xFF121316),
    bgPanel: Color(0xFF1B1D22),
    bgSurface: Color(0xFF23262D),
    bgHeader: Color(0xFF181A1F),
    bgInput: Color(0xFF14161A),
    stageBg: Color(0xFF0C0D10),
    border: Color(0x16FFFFFF),
    borderStrong: Color(0x29FFFFFF),
    accent: Color(0xFF3B82F6),
    accentSoft: Color(0xFF60A5FA),
    accentAlt: Color(0xFF818CF8),
    textPrimary: Color(0xFFF3F4F6),
    textMuted: Color(0xFF9CA3AF),
  );

  static const StudioThemePalette midnightNeon = StudioThemePalette(
    id: 'midnight',
    name: 'Midnight Neon',
    subtitle: 'Deep slate navy + cyan & violet studio glow',
    bgBase: Color(0xFF070B14),
    bgPanel: Color(0xFF0F172A),
    bgSurface: Color(0xFF151F35),
    bgHeader: Color(0xFF0D1425),
    bgInput: Color(0xFF0A101F),
    stageBg: Color(0xFF04070E),
    border: Color(0x16FFFFFF),
    borderStrong: Color(0x2AFFFFFF),
    accent: Color(0xFF06B6D4),
    accentSoft: Color(0xFF22D3EE),
    accentAlt: Color(0xFFA855F7),
    textPrimary: Color(0xFFFFFFFF),
    textMuted: Color(0xFF94A3B8),
  );

  static const List<StudioThemePalette> all = [
    obsidianPro,
    premiereGraphite,
    midnightNeon,
  ];

  static StudioThemePalette current = obsidianPro;
  static bool _loaded = false;

  static String get _prefsPath {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        p.dirname(Platform.resolvedExecutable);
    final dir = p.join(appData, 'FFmpegStudioPro');
    Directory(dir).createSync(recursive: true);
    return p.join(dir, 'ui_theme.json');
  }

  static void load() {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = File(_prefsPath);
      if (!f.existsSync()) return;
      final decoded = jsonDecode(f.readAsStringSync());
      if (decoded is Map && decoded['themeId'] is String) {
        final id = decoded['themeId'] as String;
        for (final t in all) {
          if (t.id == id) {
            current = t;
            break;
          }
        }
      }
    } catch (_) {}
  }

  static void setTheme(String id) {
    for (final t in all) {
      if (t.id == id) {
        current = t;
        break;
      }
    }
    try {
      File(_prefsPath).writeAsStringSync(jsonEncode({'themeId': current.id}));
    } catch (_) {}
  }
}

/// Unified color conversion & parsing helper used across Preview, Inspector & FFmpeg Export
class ColorUtils {
  static const Map<String, Color> _namedColors = {
    'white': Color(0xFFFFFFFF),
    'black': Color(0xFF000000),
    'red': Color(0xFFEF4444),
    'green': Color(0xFF22C55E),
    'blue': Color(0xFF3B82F6),
    'yellow': Color(0xFFFACC15),
    'cyan': Color(0xFF06B6D4),
    'purple': Color(0xFFA855F7),
    'orange': Color(0xFFF97316),
    'pink': Color(0xFFEC4899),
    'grey': Color(0xFF94A3B8),
    'gray': Color(0xFF94A3B8),
    'transparent': Colors.transparent,
  };

  static Color parseColor(String raw, {Color fallback = Colors.white}) {
    final clean = raw.trim();
    if (clean.isEmpty) return fallback;
    final lower = clean.toLowerCase();
    if (_namedColors.containsKey(lower)) {
      return _namedColors[lower]!;
    }
    String hex = clean;
    if (hex.startsWith('#')) hex = hex.substring(1);
    if (hex.startsWith('0x') || hex.startsWith('0X')) hex = hex.substring(2);
    if (hex.length == 6) {
      final val = int.tryParse('FF$hex', radix: 16);
      if (val != null) return Color(val);
    } else if (hex.length == 8) {
      final val = int.tryParse(hex, radix: 16);
      if (val != null) return Color(val);
    }
    return fallback;
  }

  static String toHex(Color c) {
    final r = c.red.toRadixString(16).padLeft(2, '0').toUpperCase();
    final g = c.green.toRadixString(16).padLeft(2, '0').toUpperCase();
    final b = c.blue.toRadixString(16).padLeft(2, '0').toUpperCase();
    return '#$r$g$b';
  }

  static String toFfmpegHex(Color c) {
    final r = c.red.toRadixString(16).padLeft(2, '0').toUpperCase();
    final g = c.green.toRadixString(16).padLeft(2, '0').toUpperCase();
    final b = c.blue.toRadixString(16).padLeft(2, '0').toUpperCase();
    return '0x$r$g$b';
  }

  static String toAssColor(Color c) {
    final r = c.red.toRadixString(16).padLeft(2, '0').toUpperCase();
    final g = c.green.toRadixString(16).padLeft(2, '0').toUpperCase();
    final b = c.blue.toRadixString(16).padLeft(2, '0').toUpperCase();
    return '&H00$b$g$r';
  }

  static String toAssColorWithOpacity(Color c, double opacity) {
    final invAlpha = ((1.0 - opacity.clamp(0.0, 1.0)) * 255)
        .round()
        .clamp(0, 255)
        .toRadixString(16)
        .padLeft(2, '0')
        .toUpperCase();
    final r = c.red.toRadixString(16).padLeft(2, '0').toUpperCase();
    final g = c.green.toRadixString(16).padLeft(2, '0').toUpperCase();
    final b = c.blue.toRadixString(16).padLeft(2, '0').toUpperCase();
    return '&H$invAlpha$b$g$r';
  }
}

/// Sleek, desktop-pro compact Toggle Switch (adapts automatically to StudioTheme)
class StudioCompactToggle extends StatelessWidget {
  final String label;
  final String? subtitle;
  final bool value;
  final Color activeColor;
  final bool enabled;
  final bool boxed;
  final void Function(bool)? onChanged;

  const StudioCompactToggle({
    super.key,
    required this.label,
    this.subtitle,
    required this.value,
    this.activeColor = const Color(0xFF06B6D4),
    this.enabled = true,
    this.boxed = false,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final canTap = enabled && onChanged != null;
    final th = StudioTheme.current;
    final effActive =
        activeColor == const Color(0xFF06B6D4) ? th.accent : activeColor;

    final togglePill = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
      width: 30,
      height: 16,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: value
            ? effActive.withAlpha(canTap ? 225 : 110)
            : Colors.white.withAlpha(22),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: value
              ? effActive.withAlpha(canTap ? 255 : 130)
              : Colors.white.withAlpha(30),
          width: 0.9,
        ),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutCubic,
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(
            color: value ? Colors.white : Colors.white60,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );

    final rowContent = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight:
                      subtitle != null ? FontWeight.w600 : FontWeight.w500,
                  color: canTap ? th.textPrimary : Colors.white38,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 1),
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 9, color: th.textMuted),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        togglePill,
      ],
    );

    return MouseRegion(
      cursor: canTap ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: canTap ? () => onChanged!(!value) : null,
        child: boxed
            ? Container(
                height: 29,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: value ? effActive.withAlpha(16) : th.bgInput,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: value ? effActive.withAlpha(90) : th.border,
                  ),
                ),
                child: rowContent,
              )
            : Padding(
                padding: EdgeInsets.symmetric(
                  vertical: subtitle != null ? 4.5 : 3.5,
                  horizontal: 1,
                ),
                child: rowContent,
              ),
      ),
    );
  }
}

/// Sleek, compact desktop color swatch pill (30px height, crisp chip + label + mono hex)
class StudioColorSwatchButton extends StatefulWidget {
  final String label;
  final Color color;
  final bool enabled;
  final void Function(Color color) onColorPicked;

  const StudioColorSwatchButton({
    super.key,
    required this.label,
    required this.color,
    this.enabled = true,
    required this.onColorPicked,
  });

  @override
  State<StudioColorSwatchButton> createState() =>
      _StudioColorSwatchButtonState();
}

class _StudioColorSwatchButtonState extends State<StudioColorSwatchButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final hex = ColorUtils.toHex(widget.color);
    final th = StudioTheme.current;
    return MouseRegion(
      cursor:
          widget.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTap: !widget.enabled
            ? null
            : () async {
                final picked = await showStudioColorPickerDialog(
                  context,
                  initialColor: widget.color,
                  title: widget.label,
                );
                if (picked != null) {
                  widget.onColorPicked(picked);
                }
              },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          decoration: BoxDecoration(
            color: _hovering && widget.enabled ? th.bgSurface : th.bgInput,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: _hovering && widget.enabled
                  ? th.accent.withAlpha(160)
                  : th.border,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 15,
                height: 15,
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: Colors.white.withAlpha(160),
                    width: 1,
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: widget.enabled ? th.textPrimary : Colors.white38,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(10),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  hex,
                  style: TextStyle(
                    fontSize: 8.5,
                    fontFamily: 'Consolas',
                    color: widget.enabled ? th.textMuted : Colors.white30,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.colorize_rounded,
                size: 12,
                color: widget.enabled
                    ? th.accent.withAlpha(_hovering ? 255 : 160)
                    : Colors.white24,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Modern, compact color picker shared by every studio color control.
Future<Color?> showStudioColorPickerDialog(
  BuildContext context, {
  required Color initialColor,
  String title = 'Pick Color',
}) {
  return showGeneralDialog<Color?>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Color picker',
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero,
    pageBuilder: (_, __, ___) => _StudioColorPickerDialog(
      initialColor: initialColor,
      title: title,
    ),
  );
}

class _StudioColorPickerDialog extends StatefulWidget {
  final Color initialColor;
  final String title;

  const _StudioColorPickerDialog({required this.initialColor, required this.title});

  @override
  State<_StudioColorPickerDialog> createState() => _StudioColorPickerDialogState();
}

class _StudioColorPickerDialogState extends State<_StudioColorPickerDialog> {
  static Offset? _rememberedOffset;
  static Size? _rememberedSize;
  static const List<Color> _mainPresets = <Color>[
    Color(0xFFFFFFFF), Color(0xFF000000), Color(0xFFFACC15), Color(0xFF06B6D4),
    Color(0xFFEF4444), Color(0xFF22C55E), Color(0xFF3B82F6), Color(0xFFA855F7),
    Color(0xFFF97316), Color(0xFFEC4899), Color(0xFF84CC16), Color(0xFF14B8A6),
    Color(0xFFF59E0B), Color(0xFF6366F1), Color(0xFF1E293B), Color(0xFF94A3B8),
  ];

  late HSVColor _hsv;
  late final TextEditingController _hexCtrl;
  late final TextEditingController _redCtrl;
  late final TextEditingController _greenCtrl;
  late final TextEditingController _blueCtrl;
  Offset _dialogOffset = Offset.zero;
  final ValueNotifier<Offset> _pickOverlayPosNotifier =
      ValueNotifier<Offset>(const Offset(16, 60));
  Size _dialogSize = const Size(320, 400);
  Size _windowSize = Size.zero;
  final ValueNotifier<Color> _pickPreviewColorNotifier =
      ValueNotifier<Color>(Colors.black);
  ColorEyedropperSession? _eyedropper;
  bool _geometryInitialized = false;
  bool _isPicking = false;
  bool _samplingFallback = false;
  DateTime _lastFallbackSampleAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initialColor);
    _hexCtrl = TextEditingController(text: ColorUtils.toHex(widget.initialColor));
    _redCtrl = TextEditingController(text: '${widget.initialColor.red}');
    _greenCtrl = TextEditingController(text: '${widget.initialColor.green}');
    _blueCtrl = TextEditingController(text: '${widget.initialColor.blue}');
  }

  @override
  void dispose() {
    _eyedropper?.cancel();
    _pickOverlayPosNotifier.dispose();
    _pickPreviewColorNotifier.dispose();
    _hexCtrl.dispose();
    _redCtrl.dispose();
    _greenCtrl.dispose();
    _blueCtrl.dispose();
    super.dispose();
  }

  void _setText(TextEditingController controller, String text) {
    if (controller.text == text) return;
    controller.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }

  void _updateHsv(HSVColor next, {bool syncHex = true}) {
    setState(() {
      _hsv = next;
      final color = next.toColor();
      if (syncHex) _setText(_hexCtrl, ColorUtils.toHex(color));
      _setText(_redCtrl, '${color.red}');
      _setText(_greenCtrl, '${color.green}');
      _setText(_blueCtrl, '${color.blue}');
    });
  }

  void _updateFromHex(String value) {
    var text = value.trim();
    if (text.length == 6 && !text.startsWith('#')) text = '#$text';
    if (text.length != 7 || !text.startsWith('#')) return;
    final color = ColorUtils.parseColor(text, fallback: _hsv.toColor());
    setState(() {
      _hsv = HSVColor.fromColor(color);
      _setText(_redCtrl, '${color.red}');
      _setText(_greenCtrl, '${color.green}');
      _setText(_blueCtrl, '${color.blue}');
    });
  }

  void _updateFromRgb() {
    final current = _hsv.toColor();
    final r =
        (int.tryParse(_redCtrl.text.trim()) ?? current.red).clamp(0, 255).toInt();
    final g =
        (int.tryParse(_greenCtrl.text.trim()) ?? current.green).clamp(0, 255).toInt();
    final b =
        (int.tryParse(_blueCtrl.text.trim()) ?? current.blue).clamp(0, 255).toInt();
    _updateHsv(HSVColor.fromColor(Color.fromARGB(255, r, g, b)));
  }

  Offset _clampOffset(Offset value, Size dialog, Size window) => Offset(
    value.dx.clamp(0.0, math.max(0.0, window.width - dialog.width)).toDouble(),
    value.dy.clamp(0.0, math.max(0.0, window.height - dialog.height)).toDouble(),
  );

  Offset _clampPickPosition(Offset cursorLocal) {
    final size = MediaQuery.sizeOf(context);
    const double cardW = 270.0;
    const double cardH = 56.0;
    const double gap = 20.0;
    double x = cursorLocal.dx + gap;
    double y = cursorLocal.dy + gap;
    if (x + cardW > size.width - 8.0) {
      x = cursorLocal.dx - cardW - gap;
    }
    if (y + cardH > size.height - 8.0) {
      y = cursorLocal.dy - cardH - gap;
    }
    return Offset(
      x.clamp(8.0, math.max(8.0, size.width - cardW - 8.0)).toDouble(),
      y.clamp(8.0, math.max(8.0, size.height - cardH - 8.0)).toDouble(),
    );
  }

  void _onNativeScreenPosition(Offset position) {
    // Intentionally do not overwrite Flutter's exact window-local hover
    // position with un-offset desktop GetCursorPos coordinates (which caused
    // the eyedropper preview card to jump/shake every 20ms on Windows).
  }

  Future<void> _startEyedropper() async {
    if (_isPicking) return;
    _pickPreviewColorNotifier.value = _hsv.toColor();
    setState(() { _isPicking = true; });
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final session = ColorEyedropperService.start(
      onPreview: (color) {
        if (mounted && _isPicking && _pickPreviewColorNotifier.value != color) {
          _pickPreviewColorNotifier.value = color;
        }
      },
      onScreenPosition: _onNativeScreenPosition,
    );
    _eyedropper = session;
    final picked = await session.result;
    if (!mounted || !identical(_eyedropper, session)) return;
    _eyedropper = null;
    setState(() => _isPicking = false);
    if (picked != null) _updateHsv(HSVColor.fromColor(picked));
  }

  void _onPickingHover(PointerHoverEvent event) {
    if (!mounted) return;
    final nextPos = _clampPickPosition(event.localPosition);
    if ((nextPos - _pickOverlayPosNotifier.value).distanceSquared >= 0.5) {
      _pickOverlayPosNotifier.value = nextPos;
    }
    final session = _eyedropper;
    if (session == null || session.usesNativePolling || _samplingFallback) return;
    final now = DateTime.now();
    if (now.difference(_lastFallbackSampleAt) < const Duration(milliseconds: 60)) {
      return;
    }
    _lastFallbackSampleAt = now;
    _samplingFallback = true;
    unawaited(() async {
      final color = await ColorEyedropperService.sampleAppAt(event.position);
      _samplingFallback = false;
      if (color != null && mounted && identical(_eyedropper, session)) session.updateFallbackColor(color);
    }());
  }

  void _onPickingPointerDown(PointerDownEvent event) {
    final session = _eyedropper;
    if (session == null || session.usesNativePolling) return;
    if ((event.buttons & kSecondaryMouseButton) != 0) { session.cancel(); return; }
    if ((event.buttons & kPrimaryMouseButton) == 0) return;
    unawaited(() async {
      final color = await ColorEyedropperService.sampleAppAt(event.position);
      if (!mounted || !identical(_eyedropper, session)) return;
      if (color != null) { session.complete(color); } else { session.completeWithFallback(); }
    }());
  }

  Widget _buildPickingOverlay() => Positioned.fill(
    child: Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
          _eyedropper?.cancel();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Listener(
        onPointerDown: _onPickingPointerDown,
        child: MouseRegion(
          onHover: _onPickingHover,
          child: ColoredBox(
            color: Colors.transparent,
            child: Stack(children: [
              ValueListenableBuilder<Offset>(
                valueListenable: _pickOverlayPosNotifier,
                builder: (_, pos, child) => Positioned(
                  left: pos.dx,
                  top: pos.dy,
                  child: child!,
                ),
                child: IgnorePointer(
                  child: ValueListenableBuilder<Color>(
                    valueListenable: _pickPreviewColorNotifier,
                    builder: (_, previewColor, __) => Container(
                      width: 270,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xF0121722),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF22D3EE)),
                        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12)],
                      ),
                      child: Row(children: [
                        Container(width: 24, height: 24, decoration: BoxDecoration(color: previewColor, borderRadius: BorderRadius.circular(4), border: Border.all(color: Colors.white70))),
                        const SizedBox(width: 8),
                        Expanded(child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(ColorUtils.toHex(previewColor), style: const TextStyle(fontSize: 11, fontFamily: 'Consolas', color: Colors.white, fontWeight: FontWeight.bold)),
                            const Text('Click to pick • Esc/Right-click to cancel', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 9, color: Colors.white70)),
                          ],
                        )),
                      ]),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    ),
  );

  Widget _colorField(String label, TextEditingController controller) => SizedBox(
    height: 34,
    child: TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 10.5, fontFamily: 'Consolas'),
      decoration: InputDecoration(
        isDense: true,
        prefixText: '$label ',
        prefixStyle: TextStyle(fontSize: 10, color: StudioTheme.current.textMuted),
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(5)),
      ),
      onChanged: (_) => _updateFromRgb(),
    ),
  );

  Widget _preset(Color color, Color current, StudioThemePalette th) => Tooltip(
    message: ColorUtils.toHex(color),
    child: GestureDetector(
      onTap: () => _updateHsv(HSVColor.fromColor(color)),
      child: Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: color.value == current.value ? th.accent : Colors.white38, width: color.value == current.value ? 2 : 1),
        ),
      ),
    ),
  );

  Widget _buildPickerWindow(Color current, StudioThemePalette th) => Stack(children: [
    Positioned.fill(
      child: IgnorePointer(
        ignoring: _isPicking,
        child: Opacity(
          opacity: _isPicking ? 0 : 1,
          child: Material(
            color: th.bgPanel,
            borderRadius: BorderRadius.circular(11),
            clipBehavior: Clip.antiAlias,
            child: Container(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(11), border: Border.all(color: th.borderStrong), boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 18)]),
              child: Column(children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (d) => setState(() {
                    _dialogOffset = _clampOffset(_dialogOffset + d.delta, _dialogSize, _windowSize);
                    _rememberedOffset = _dialogOffset;
                  }),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.move,
                    child: Container(
                      height: 42,
                      padding: const EdgeInsets.only(left: 8, right: 3),
                      decoration: BoxDecoration(color: th.bgHeader, border: Border(bottom: BorderSide(color: th.border))),
                      child: Row(children: [
                        Icon(Icons.drag_indicator, size: 17, color: th.textMuted),
                        const SizedBox(width: 4),
                        Icon(Icons.palette_rounded, size: 15, color: th.accentSoft),
                        const SizedBox(width: 7),
                        Expanded(child: Text('Color Picker — ${widget.title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: th.textPrimary))),
                        IconButton(tooltip: 'Close color picker', visualDensity: VisualDensity.compact, splashRadius: 16, iconSize: 16, onPressed: () => Navigator.of(context).pop<Color?>(null), icon: const Icon(Icons.close_rounded)),
                      ]),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 9, 10, 7),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(child: _SvSpectrumBox(
                        hue: _hsv.hue,
                        saturation: _hsv.saturation,
                        value: _hsv.value,
                        onChanged: (s, v) => _updateHsv(_hsv.withSaturation(s).withValue(v)),
                      )),
                      const SizedBox(height: 6),
                      _HueSpectrumBar(hue: _hsv.hue, onChanged: (h) => _updateHsv(_hsv.withHue(h))),
                      const SizedBox(height: 6),
                      SizedBox(height: 36, child: Row(children: [
                        Tooltip(
                          message: 'Current color; click the left half to restore the original',
                          child: Container(
                            width: 46,
                            height: 32,
                            decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), border: Border.all(color: Colors.white54)),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: Row(children: [
                                Expanded(child: GestureDetector(onTap: () => _updateHsv(HSVColor.fromColor(widget.initialColor)), child: ColoredBox(color: widget.initialColor))),
                                Expanded(child: ColoredBox(color: current)),
                              ]),
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        IconButton(tooltip: 'Pick color from screen (Eyedropper)', visualDensity: VisualDensity.compact, splashRadius: 17, onPressed: _startEyedropper, icon: Icon(Icons.colorize, size: 17, color: th.accentSoft)),
                        const SizedBox(width: 2),
                        Expanded(child: SizedBox(height: 36, child: TextField(
                          controller: _hexCtrl,
                          style: const TextStyle(fontSize: 10.5, fontFamily: 'Consolas'),
                          decoration: InputDecoration(isDense: true, labelText: 'Hex Code', hintText: '#RRGGBB', contentPadding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7), border: OutlineInputBorder(borderRadius: BorderRadius.circular(5))),
                          onChanged: _updateFromHex,
                        ))),
                      ])),
                      const SizedBox(height: 4),
                      Row(children: [
                        Expanded(child: _colorField('R', _redCtrl)),
                        const SizedBox(width: 5),
                        Expanded(child: _colorField('G', _greenCtrl)),
                        const SizedBox(width: 5),
                        Expanded(child: _colorField('B', _blueCtrl)),
                      ]),
                      const SizedBox(height: 4),
                      Text('Preset colors', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: th.textMuted)),
                      const SizedBox(height: 3),
                      SizedBox(height: 43, child: SingleChildScrollView(child: Wrap(spacing: 5, runSpacing: 4, children: [for (final c in _mainPresets) _preset(c, current, th)]))),
                    ]),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 24, 5),
                  child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(onPressed: () => Navigator.of(context).pop<Color?>(null), style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 10)), child: const Text('Cancel', style: TextStyle(fontSize: 11))),
                    const SizedBox(width: 5),
                    ElevatedButton(onPressed: () => Navigator.of(context).pop<Color?>(_hsv.toColor()), style: ElevatedButton.styleFrom(backgroundColor: th.accent, foregroundColor: Colors.black, visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 12)), child: const Text('Apply Color', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    ),
    if (!_isPicking) Positioned(right: 1, bottom: 1, child: GestureDetector(
      onPanUpdate: (d) {
        final size = MediaQuery.sizeOf(context);
        final maxW = math.max(1.0, math.min(680.0, size.width - 16));
        final maxH = math.max(1.0, math.min(680.0, size.height - 16));
        setState(() {
          _dialogSize = Size(
            (_dialogSize.width + d.delta.dx).clamp(math.min(260.0, maxW), maxW).toDouble(),
            (_dialogSize.height + d.delta.dy).clamp(math.min(320.0, maxH), maxH).toDouble(),
          );
          _dialogOffset = _clampOffset(_dialogOffset, _dialogSize, _windowSize);
          _rememberedSize = _dialogSize;
          _rememberedOffset = _dialogOffset;
        });
      },
      child: MouseRegion(cursor: SystemMouseCursors.resizeDownRight, child: Tooltip(message: 'Resize color picker', child: Padding(padding: const EdgeInsets.all(3), child: Icon(Icons.drag_handle_rounded, size: 15, color: th.textMuted.withAlpha(190))))),
    )),
  ]);

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final current = _hsv.toColor();
    return SizedBox.expand(
      child: LayoutBuilder(builder: (context, constraints) {
        final fallback = MediaQuery.sizeOf(context);
        final window = Size(constraints.maxWidth.isFinite ? constraints.maxWidth : fallback.width, constraints.maxHeight.isFinite ? constraints.maxHeight : fallback.height);
        final maxW = math.max(1.0, math.min(680.0, window.width - 16));
        final maxH = math.max(1.0, math.min(680.0, window.height - 16));
        final minW = math.min(260.0, maxW);
        final minH = math.min(320.0, maxH);
        if (!_geometryInitialized) {
          _dialogSize = _rememberedSize ?? const Size(320, 400);
          _dialogOffset = _rememberedOffset ?? Offset((window.width - _dialogSize.width) * 0.6, (window.height - _dialogSize.height) * 0.45);
          _geometryInitialized = true;
        }
        _dialogSize = Size(_dialogSize.width.clamp(minW, maxW).toDouble(), _dialogSize.height.clamp(minH, maxH).toDouble());
        _windowSize = window;
        _dialogOffset = _clampOffset(_dialogOffset, _dialogSize, window);
        _rememberedOffset = _dialogOffset;
        _rememberedSize = _dialogSize;
        return Stack(children: [
          if (_isPicking) _buildPickingOverlay(),
          Positioned(left: _dialogOffset.dx, top: _dialogOffset.dy, width: _dialogSize.width, height: _dialogSize.height, child: _buildPickerWindow(current, th)),
        ]);
      }),
    );
  }
}
/// Interactive 2D Saturation (Left->Right) x Brightness (Top->Bottom) Shade Rectangle
class _SvSpectrumBox extends StatelessWidget {
  final double hue;
  final double saturation;
  final double value;
  final void Function(double saturation, double value) onChanged;

  const _SvSpectrumBox({
    required this.hue,
    required this.saturation,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final pureHueColor = HSVColor.fromAHSV(1.0, hue, 1.0, 1.0).toColor();
    final selectedColor =
        HSVColor.fromAHSV(1.0, hue, saturation, value).toColor();

    return LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth.clamp(1.0, 1000.0).toDouble();
          final h = constraints.maxHeight.clamp(1.0, 1000.0).toDouble();

          void handleLocalOffset(Offset pos) {
            final nextSat = (pos.dx / w).clamp(0.0, 1.0).toDouble();
            final nextVal = (1.0 - (pos.dy / h)).clamp(0.0, 1.0).toDouble();
            onChanged(nextSat, nextVal);
          }

          final thumbX = (saturation.clamp(0.0, 1.0).toDouble() * w);
          final thumbY =
              ((1.0 - value.clamp(0.0, 1.0).toDouble()) * h);

          return MouseRegion(
            cursor: SystemMouseCursors.precise,
            child: GestureDetector(
              onPanDown: (d) => handleLocalOffset(d.localPosition),
              onPanUpdate: (d) => handleLocalOffset(d.localPosition),
              onTapDown: (d) => handleLocalOffset(d.localPosition),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.white.withAlpha(45),
                    width: 1.0,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Horizontal Saturation: White -> Pure Hue
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [Colors.white, pureHueColor],
                          ),
                        ),
                      ),
                      // Vertical Brightness: Transparent -> Pure Black
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Colors.black],
                          ),
                        ),
                      ),
                      // Crisp Crosshair Thumb
                      Positioned(
                        left: thumbX - 8,
                        top: thumbY - 8,
                        child: IgnorePointer(
                          child: Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              color: selectedColor,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white,
                                width: 2.2,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black87,
                                  blurRadius: 3,
                                  spreadRadius: 0.6,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
  }
}

/// Interactive Full-Spectrum Rainbow Hue Bar (0° to 360°)
class _HueSpectrumBar extends StatelessWidget {
  final double hue;
  final void Function(double hue) onChanged;

  const _HueSpectrumBar({
    required this.hue,
    required this.onChanged,
  });

  static const List<Color> _rainbowColors = <Color>[
    Color(0xFFFF0000),
    Color(0xFFFFFF00),
    Color(0xFF00FF00),
    Color(0xFF00FFFF),
    Color(0xFF0000FF),
    Color(0xFFFF00FF),
    Color(0xFFFF0000),
  ];

  @override
  Widget build(BuildContext context) {
    final thumbColor = HSVColor.fromAHSV(1.0, hue, 1.0, 1.0).toColor();

    return SizedBox(
      height: 18,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth.clamp(1.0, 1000.0).toDouble();

          void handleLocalOffset(Offset pos) {
            final nextHue =
                (pos.dx / w).clamp(0.0, 1.0).toDouble() * 360.0;
            onChanged(nextHue >= 360.0 ? 359.9 : nextHue);
          }

          final thumbX =
              ((hue.clamp(0.0, 360.0).toDouble() / 360.0) * w)
                  .clamp(7.0, w - 7.0)
                  .toDouble();

          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onPanDown: (d) => handleLocalOffset(d.localPosition),
              onPanUpdate: (d) => handleLocalOffset(d.localPosition),
              onTapDown: (d) => handleLocalOffset(d.localPosition),
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: 13,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: Colors.white.withAlpha(45),
                        width: 0.9,
                      ),
                      gradient: const LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: _rainbowColors,
                      ),
                    ),
                  ),
                  Positioned(
                    left: thumbX - 7,
                    child: IgnorePointer(
                      child: Container(
                        width: 14,
                        height: 18,
                        decoration: BoxDecoration(
                          color: thumbColor,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: Colors.white,
                            width: 2.0,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black87,
                              blurRadius: 3,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}


// =============================================================================
// STUDIO PRO FONT MANAGER (100+ Fonts: 48 Downloadable Pro/Urdu/Hindi/Reels
// Fonts + Automatic Windows System Font Scanner + Real Live Preview Loader)
// =============================================================================

class StudioFontItem {
  final String id;
  final String name;
  final String category; // 'urdu', 'hindi', 'reels', 'cinematic', 'stylish', 'system'
  final String fileName;
  final String? downloadUrl;
  final String? googleFamily;
  final bool isProPack;
  final bool isRtl;
  final String sampleText;
  String? localPath;

  StudioFontItem({
    required this.id,
    required this.name,
    required this.category,
    required this.fileName,
    this.downloadUrl,
    this.googleFamily,
    this.isProPack = false,
    this.isRtl = false,
    this.sampleText = 'Caption Style 123',
    this.localPath,
  });

  bool get isReady {
    final path = localPath;
    if (path == null || path.isEmpty) return false;
    final f = File(path);
    return f.existsSync() && f.lengthSync() > 4096;
  }
}

class StudioFontManager {
  static const Map<String, String> categories = {
    'all': 'All',
    'urdu': 'Urdu / Arabic',
    'hindi': 'Hindi',
    'reels': 'Reels / Viral',
    'cinematic': 'Cinematic',
    'stylish': 'Stylish',
    'system': 'System',
  };

  static const Map<String, String> _coreWindowsAliases = {
    'Arial': r'C:\Windows\Fonts\arial.ttf',
    'Arial Bold': r'C:\Windows\Fonts\arialbd.ttf',
    'Tahoma (Urdu/Arabic)': r'C:\Windows\Fonts\tahoma.ttf',
    'Segoe UI': r'C:\Windows\Fonts\segoeui.ttf',
    'Segoe UI Bold': r'C:\Windows\Fonts\segoeuib.ttf',
    'Impact': r'C:\Windows\Fonts\impact.ttf',
    'Times New Roman': r'C:\Windows\Fonts\times.ttf',
    'Consolas': r'C:\Windows\Fonts\consola.ttf',
  };

  static final List<StudioFontItem> _catalog = [];
  static final Map<String, String> _loadedFamilyCache = {};
  static final Map<String, Future<String?>> _loadingFutures = {};
  static bool _initialized = false;
  static bool _cancelDownload = false;
  static HttpClient? _activeHttpClient;

  static String get proFontsDir {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = p.join(appData, 'FFmpegStudioPro', 'fonts');
    Directory(dir).createSync(recursive: true);
    return dir;
  }

  static void cancelFontDownload() {
    _cancelDownload = true;
    try {
      _activeHttpClient?.close(force: true);
    } catch (_) {}
    _activeHttpClient = null;
  }

  /// Curated 48 Pro Caption Fonts (~15 MB total when downloaded) —
  /// Uses direct full-charset Google Fonts GitHub TTFs with automatic Google Fonts CSS fallback
  static List<StudioFontItem> _buildProCatalogSpecs() {
    const gh = 'https://raw.githubusercontent.com/google/fonts/main';
    return [
      // === URDU / ARABIC (8 Pro Fonts) ===
      StudioFontItem(
        id: 'pro_noto_nastaliq_urdu',
        name: 'Noto Nastaliq Urdu',
        category: 'urdu',
        fileName: 'NotoNastaliqUrdu-Bold.ttf',
        downloadUrl: '$gh/ofl/notonastaliqurdu/NotoNastaliqUrdu%5Bwght%5D.ttf',
        googleFamily: 'Noto Nastaliq Urdu:wght@700',
        isProPack: true,
        isRtl: true,
        sampleText: 'اردو نستعلیق کیپشن',
      ),
      StudioFontItem(
        id: 'pro_gulzar_urdu',
        name: 'Gulzar (Urdu Nastaleeq)',
        category: 'urdu',
        fileName: 'Gulzar-Regular.ttf',
        downloadUrl: '$gh/ofl/gulzar/Gulzar-Regular.ttf',
        googleFamily: 'Gulzar',
        isProPack: true,
        isRtl: true,
        sampleText: 'گلزار اردو کیپشن',
      ),
      StudioFontItem(
        id: 'pro_noto_naskh_arabic',
        name: 'Noto Naskh Arabic Bold',
        category: 'urdu',
        fileName: 'NotoNaskhArabic-Bold.ttf',
        downloadUrl: '$gh/ofl/notonaskharabic/NotoNaskhArabic%5Bwght%5D.ttf',
        googleFamily: 'Noto Naskh Arabic:wght@700',
        isProPack: true,
        isRtl: true,
        sampleText: 'صاف اردو اور عربی کیپشن',
      ),
      StudioFontItem(
        id: 'pro_amiri_bold',
        name: 'Amiri Bold (Urdu/Arabic)',
        category: 'urdu',
        fileName: 'Amiri-Bold.ttf',
        downloadUrl: '$gh/ofl/amiri/Amiri-Bold.ttf',
        googleFamily: 'Amiri:wght@700',
        isProPack: true,
        isRtl: true,
        sampleText: 'امیری کلاسک اردو اسٹائل',
      ),
      StudioFontItem(
        id: 'pro_cairo_bold',
        name: 'Cairo Black (Modern Arabic)',
        category: 'urdu',
        fileName: 'Cairo-Black.ttf',
        downloadUrl: '$gh/ofl/cairo/Cairo%5Bslnt%2Cwght%5D.ttf',
        googleFamily: 'Cairo:wght@800',
        isProPack: true,
        isRtl: true,
        sampleText: 'ماڈرن بولڈ عربی / اردو',
      ),
      StudioFontItem(
        id: 'pro_readex_pro',
        name: 'Readex Pro Bold',
        category: 'urdu',
        fileName: 'ReadexPro-Bold.ttf',
        downloadUrl: '$gh/ofl/readexpro/ReadexPro%5BHEXP%2Cwght%5D.ttf',
        googleFamily: 'Readex Pro:wght@700',
        isProPack: true,
        isRtl: true,
        sampleText: 'جدید اردو اور عربی',
      ),
      StudioFontItem(
        id: 'pro_tajawal_bold',
        name: 'Tajawal Bold',
        category: 'urdu',
        fileName: 'Tajawal-Bold.ttf',
        downloadUrl: '$gh/ofl/tajawal/Tajawal-Bold.ttf',
        googleFamily: 'Tajawal:wght@700',
        isProPack: true,
        isRtl: true,
        sampleText: 'تجوال صاف کیپشنز',
      ),
      StudioFontItem(
        id: 'pro_reem_kufi',
        name: 'Reem Kufi Bold',
        category: 'urdu',
        fileName: 'ReemKufi-Bold.ttf',
        downloadUrl: '$gh/ofl/reemkufi/ReemKufi%5Bwght%5D.ttf',
        googleFamily: 'Reem Kufi:wght@700',
        isProPack: true,
        isRtl: true,
        sampleText: 'ریم کوفی اسٹائلش ٹائٹل',
      ),

      // === HINDI / DEVANAGARI (7 Pro Fonts) ===
      StudioFontItem(
        id: 'pro_noto_devanagari',
        name: 'Noto Sans Devanagari Bold',
        category: 'hindi',
        fileName: 'NotoSansDevanagari-Bold.ttf',
        downloadUrl:
            '$gh/ofl/notosansdevanagari/NotoSansDevanagari%5Bwdth%2Cwght%5D.ttf',
        googleFamily: 'Noto Sans Devanagari:wght@700',
        isProPack: true,
        sampleText: 'हिन्दी क्लियर कैप्शन 123',
      ),
      StudioFontItem(
        id: 'pro_tiro_hindi',
        name: 'Tiro Devanagari Hindi',
        category: 'hindi',
        fileName: 'TiroDevanagariHindi-Regular.ttf',
        downloadUrl:
            '$gh/ofl/tirodevanagarihindi/TiroDevanagariHindi-Regular.ttf',
        googleFamily: 'Tiro Devanagari Hindi',
        isProPack: true,
        sampleText: 'क्लासिक हिन्दी स्टोरी',
      ),
      StudioFontItem(
        id: 'pro_kalam_bold',
        name: 'Kalam Bold (Hindi Hand)',
        category: 'hindi',
        fileName: 'Kalam-Bold.ttf',
        downloadUrl: '$gh/ofl/kalam/Kalam-Bold.ttf',
        googleFamily: 'Kalam:wght@700',
        isProPack: true,
        sampleText: 'कलम हैंडराइटिंग कैप्शन',
      ),
      StudioFontItem(
        id: 'pro_rozha_one',
        name: 'Rozha One (Hindi Headline)',
        category: 'hindi',
        fileName: 'RozhaOne-Regular.ttf',
        downloadUrl: '$gh/ofl/rozhaone/RozhaOne-Regular.ttf',
        googleFamily: 'Rozha One',
        isProPack: true,
        sampleText: 'रोज़हा बोल्ड टाइटल',
      ),
      StudioFontItem(
        id: 'pro_yatra_one',
        name: 'Yatra One (Hindi Display)',
        category: 'hindi',
        fileName: 'YatraOne-Regular.ttf',
        downloadUrl: '$gh/ofl/yatraone/YatraOne-Regular.ttf',
        googleFamily: 'Yatra One',
        isProPack: true,
        sampleText: 'यात्रा स्टाइलिश कैप्शन',
      ),
      StudioFontItem(
        id: 'pro_hind_bold',
        name: 'Hind Bold',
        category: 'hindi',
        fileName: 'Hind-Bold.ttf',
        downloadUrl: '$gh/ofl/hind/Hind-Bold.ttf',
        googleFamily: 'Hind:wght@700',
        isProPack: true,
        sampleText: 'हिन्द मॉडर्न कैप्शन',
      ),
      StudioFontItem(
        id: 'pro_teko_bold',
        name: 'Teko Bold (Hindi/Reels)',
        category: 'hindi',
        fileName: 'Teko-Bold.ttf',
        downloadUrl: '$gh/ofl/teko/Teko%5Bwght%5D.ttf',
        googleFamily: 'Teko:wght@700',
        isProPack: true,
        sampleText: 'टेको रील्स कैप्शन',
      ),

      // === REELS / VIRAL / CAPCUT / HORMOZI (15 Pro Fonts) ===
      StudioFontItem(
        id: 'pro_montserrat_black',
        name: 'Montserrat Black (Hormozi)',
        category: 'reels',
        fileName: 'Montserrat-Black.ttf',
        downloadUrl: '$gh/ofl/montserrat/static/Montserrat-Black.ttf',
        googleFamily: 'Montserrat:wght@900',
        isProPack: true,
        sampleText: 'VIRAL REELS CAPTION',
      ),
      StudioFontItem(
        id: 'pro_montserrat_bold',
        name: 'Montserrat Bold',
        category: 'reels',
        fileName: 'Montserrat-Bold.ttf',
        downloadUrl: '$gh/ofl/montserrat/static/Montserrat-Bold.ttf',
        googleFamily: 'Montserrat:wght@700',
        isProPack: true,
        sampleText: 'Clean Bold Subtitles',
      ),
      StudioFontItem(
        id: 'pro_poppins_extrabold',
        name: 'Poppins ExtraBold (CapCut)',
        category: 'reels',
        fileName: 'Poppins-ExtraBold.ttf',
        downloadUrl: '$gh/ofl/poppins/Poppins-ExtraBold.ttf',
        googleFamily: 'Poppins:wght@800',
        isProPack: true,
        sampleText: 'Modern CapCut Style',
      ),
      StudioFontItem(
        id: 'pro_bebas_neue',
        name: 'Bebas Neue (YouTube)',
        category: 'reels',
        fileName: 'BebasNeue-Regular.ttf',
        downloadUrl: '$gh/ofl/bebasneue/BebasNeue-Regular.ttf',
        googleFamily: 'Bebas Neue',
        isProPack: true,
        sampleText: 'TALL IMPACT HEADLINE',
      ),
      StudioFontItem(
        id: 'pro_anton',
        name: 'Anton (Thumbnail / Reels)',
        category: 'reels',
        fileName: 'Anton-Regular.ttf',
        downloadUrl: '$gh/ofl/anton/Anton-Regular.ttf',
        googleFamily: 'Anton',
        isProPack: true,
        sampleText: 'HEAVY PUNCH CAPTION',
      ),
      StudioFontItem(
        id: 'pro_bangers',
        name: 'Bangers (Comic Viral)',
        category: 'reels',
        fileName: 'Bangers-Regular.ttf',
        downloadUrl: '$gh/ofl/bangers/Bangers-Regular.ttf',
        googleFamily: 'Bangers',
        isProPack: true,
        sampleText: 'BOOM! VIRAL POP!',
      ),
      StudioFontItem(
        id: 'pro_bungee',
        name: 'Bungee (Blocky Shorts)',
        category: 'reels',
        fileName: 'Bungee-Regular.ttf',
        downloadUrl: '$gh/ofl/bungee/Bungee-Regular.ttf',
        googleFamily: 'Bungee',
        isProPack: true,
        sampleText: 'BLOCKY SHORTS TEXT',
      ),
      StudioFontItem(
        id: 'pro_rubik_black',
        name: 'Rubik Black (Rounded Bold)',
        category: 'reels',
        fileName: 'Rubik-Black.ttf',
        downloadUrl: '$gh/ofl/rubik/static/Rubik-Black.ttf',
        googleFamily: 'Rubik:wght@900',
        isProPack: true,
        sampleText: 'Smooth Rounded Viral',
      ),
      StudioFontItem(
        id: 'pro_kanit_extrabold',
        name: 'Kanit ExtraBold',
        category: 'reels',
        fileName: 'Kanit-ExtraBold.ttf',
        downloadUrl: '$gh/ofl/kanit/Kanit-ExtraBold.ttf',
        googleFamily: 'Kanit:wght@800',
        isProPack: true,
        sampleText: 'Fast Sporty Captions',
      ),
      StudioFontItem(
        id: 'pro_archivo_black',
        name: 'Archivo Black',
        category: 'reels',
        fileName: 'ArchivoBlack-Regular.ttf',
        downloadUrl: '$gh/ofl/archivoblack/ArchivoBlack-Regular.ttf',
        googleFamily: 'Archivo Black',
        isProPack: true,
        sampleText: 'WIDE BOLD IMPACT',
      ),
      StudioFontItem(
        id: 'pro_luckiest_guy',
        name: 'Luckiest Guy (MrBeast Style)',
        category: 'reels',
        fileName: 'LuckiestGuy-Regular.ttf',
        downloadUrl: '$gh/apache/luckiestguy/LuckiestGuy-Regular.ttf',
        googleFamily: 'Luckiest Guy',
        isProPack: true,
        sampleText: 'MRBEAST STYLE POP!',
      ),
      StudioFontItem(
        id: 'pro_titan_one',
        name: 'Titan One (Chunky Pop)',
        category: 'reels',
        fileName: 'TitanOne-Regular.ttf',
        downloadUrl: '$gh/ofl/titanone/TitanOne-Regular.ttf',
        googleFamily: 'Titan One',
        isProPack: true,
        sampleText: 'Chunky Fun Captions',
      ),
      StudioFontItem(
        id: 'pro_oswald_bold',
        name: 'Oswald Bold',
        category: 'reels',
        fileName: 'Oswald-Bold.ttf',
        downloadUrl: '$gh/ofl/oswald/static/Oswald-Bold.ttf',
        googleFamily: 'Oswald:wght@700',
        isProPack: true,
        sampleText: 'CONDENSED NEWS STYLE',
      ),
      StudioFontItem(
        id: 'pro_fredoka_bold',
        name: 'Fredoka Bold (Friendly)',
        category: 'reels',
        fileName: 'Fredoka-Bold.ttf',
        downloadUrl: '$gh/ofl/fredoka/static/Fredoka-Bold.ttf',
        googleFamily: 'Fredoka:wght@700',
        isProPack: true,
        sampleText: 'Soft Friendly Style',
      ),
      StudioFontItem(
        id: 'pro_lilita_one',
        name: 'Lilita One (Gaming / Kids)',
        category: 'reels',
        fileName: 'LilitaOne-Regular.ttf',
        downloadUrl: '$gh/ofl/lilitaone/LilitaOne-Regular.ttf',
        googleFamily: 'Lilita One',
        isProPack: true,
        sampleText: 'Playful Bold Titles',
      ),

      // === CINEMATIC / MODERN / TECH (11 Pro Fonts) ===
      StudioFontItem(
        id: 'pro_playfair_bold',
        name: 'Playfair Display Bold',
        category: 'cinematic',
        fileName: 'PlayfairDisplay-Bold.ttf',
        downloadUrl: '$gh/ofl/playfairdisplay/static/PlayfairDisplay-Bold.ttf',
        googleFamily: 'Playfair Display:wght@700',
        isProPack: true,
        sampleText: 'Luxury Editorial Title',
      ),
      StudioFontItem(
        id: 'pro_cinzel_bold',
        name: 'Cinzel Bold (Movie Trailer)',
        category: 'cinematic',
        fileName: 'Cinzel-Bold.ttf',
        downloadUrl: '$gh/ofl/cinzel/static/Cinzel-Bold.ttf',
        googleFamily: 'Cinzel:wght@700',
        isProPack: true,
        sampleText: 'EPIC MOVIE TRAILER',
      ),
      StudioFontItem(
        id: 'pro_abril_fatface',
        name: 'Abril Fatface (Fashion)',
        category: 'cinematic',
        fileName: 'AbrilFatface-Regular.ttf',
        downloadUrl: '$gh/ofl/abrilfatface/AbrilFatface-Regular.ttf',
        googleFamily: 'Abril Fatface',
        isProPack: true,
        sampleText: 'High Fashion Serif',
      ),
      StudioFontItem(
        id: 'pro_inter_bold',
        name: 'Inter Bold (Clean UI)',
        category: 'cinematic',
        fileName: 'Inter-Bold.ttf',
        downloadUrl: '$gh/ofl/inter/Inter%5Bopsz%2Cwght%5D.ttf',
        googleFamily: 'Inter:wght@700',
        isProPack: true,
        sampleText: 'Ultra Clean Subtitles',
      ),
      StudioFontItem(
        id: 'pro_space_grotesk',
        name: 'Space Grotesk Bold',
        category: 'cinematic',
        fileName: 'SpaceGrotesk-Bold.ttf',
        downloadUrl: '$gh/ofl/spacegrotesk/static/SpaceGrotesk-Bold.ttf',
        googleFamily: 'Space Grotesk:wght@700',
        isProPack: true,
        sampleText: 'Modern Tech Documentary',
      ),
      StudioFontItem(
        id: 'pro_syne_extrabold',
        name: 'Syne ExtraBold (Artistic)',
        category: 'cinematic',
        fileName: 'Syne-ExtraBold.ttf',
        downloadUrl: '$gh/ofl/syne/static/Syne-ExtraBold.ttf',
        googleFamily: 'Syne:wght@800',
        isProPack: true,
        sampleText: 'CREATIVE STUDIO LOOK',
      ),
      StudioFontItem(
        id: 'pro_orbitron_bold',
        name: 'Orbitron Bold (Sci-Fi)',
        category: 'cinematic',
        fileName: 'Orbitron-Bold.ttf',
        downloadUrl: '$gh/ofl/orbitron/static/Orbitron-Bold.ttf',
        googleFamily: 'Orbitron:wght@700',
        isProPack: true,
        sampleText: 'CYBER SCI-FI 2099',
      ),
      StudioFontItem(
        id: 'pro_barlow_condensed',
        name: 'Barlow Condensed Bold',
        category: 'cinematic',
        fileName: 'BarlowCondensed-Bold.ttf',
        downloadUrl: '$gh/ofl/barlowcondensed/BarlowCondensed-Bold.ttf',
        googleFamily: 'Barlow Condensed:wght@700',
        isProPack: true,
        sampleText: 'CRISP DOCUMENTARY',
      ),
      StudioFontItem(
        id: 'pro_jetbrains_mono',
        name: 'JetBrains Mono Bold (Code)',
        category: 'cinematic',
        fileName: 'JetBrainsMono-Bold.ttf',
        downloadUrl: '$gh/ofl/jetbrainsmono/fonts/ttf/JetBrainsMono-Bold.ttf',
        googleFamily: 'JetBrains Mono:wght@700',
        isProPack: true,
        sampleText: 'TERMINAL_CODE_STYLE',
      ),
      StudioFontItem(
        id: 'pro_raleway_black',
        name: 'Raleway Black',
        category: 'cinematic',
        fileName: 'Raleway-Black.ttf',
        downloadUrl: '$gh/ofl/raleway/static/Raleway-Black.ttf',
        googleFamily: 'Raleway:wght@900',
        isProPack: true,
        sampleText: 'SLEEK MODERN TITLE',
      ),
      StudioFontItem(
        id: 'pro_chakra_petch',
        name: 'Chakra Petch Bold (Gaming)',
        category: 'cinematic',
        fileName: 'ChakraPetch-Bold.ttf',
        downloadUrl: '$gh/ofl/chakrapetch/ChakraPetch-Bold.ttf',
        googleFamily: 'Chakra Petch:wght@700',
        isProPack: true,
        sampleText: 'ESPORTS GAMING HUD',
      ),

      // === STYLISH / HANDWRITING / CREATIVE (7 Pro Fonts) ===
      StudioFontItem(
        id: 'pro_pacifico',
        name: 'Pacifico (Brush Script)',
        category: 'stylish',
        fileName: 'Pacifico-Regular.ttf',
        downloadUrl: '$gh/ofl/pacifico/Pacifico-Regular.ttf',
        googleFamily: 'Pacifico',
        isProPack: true,
        sampleText: 'Smooth Brush Script',
      ),
      StudioFontItem(
        id: 'pro_lobster',
        name: 'Lobster (Retro Script)',
        category: 'stylish',
        fileName: 'Lobster-Regular.ttf',
        downloadUrl: '$gh/ofl/lobster/Lobster-Regular.ttf',
        googleFamily: 'Lobster',
        isProPack: true,
        sampleText: 'Classic Retro Vibes',
      ),
      StudioFontItem(
        id: 'pro_permanent_marker',
        name: 'Permanent Marker (Vlog)',
        category: 'stylish',
        fileName: 'PermanentMarker-Regular.ttf',
        downloadUrl: '$gh/apache/permanentmarker/PermanentMarker-Regular.ttf',
        googleFamily: 'Permanent Marker',
        isProPack: true,
        sampleText: 'HAND DRAWN MARKER!',
      ),
      StudioFontItem(
        id: 'pro_caveat_bold',
        name: 'Caveat Bold (Storytelling)',
        category: 'stylish',
        fileName: 'Caveat-Bold.ttf',
        downloadUrl: '$gh/ofl/caveat/static/Caveat-Bold.ttf',
        googleFamily: 'Caveat:wght@700',
        isProPack: true,
        sampleText: 'Personal Story Notes',
      ),
      StudioFontItem(
        id: 'pro_dancing_script',
        name: 'Dancing Script Bold',
        category: 'stylish',
        fileName: 'DancingScript-Bold.ttf',
        downloadUrl: '$gh/ofl/dancingscript/static/DancingScript-Bold.ttf',
        googleFamily: 'Dancing Script:wght@700',
        isProPack: true,
        sampleText: 'Elegant Wedding Script',
      ),
      StudioFontItem(
        id: 'pro_satisfy',
        name: 'Satisfy (Signature)',
        category: 'stylish',
        fileName: 'Satisfy-Regular.ttf',
        downloadUrl: '$gh/ofl/satisfy/Satisfy-Regular.ttf',
        googleFamily: 'Satisfy',
        isProPack: true,
        sampleText: 'Signature Caption Style',
      ),
      StudioFontItem(
        id: 'pro_righteous',
        name: 'Righteous (Neon Synth)',
        category: 'stylish',
        fileName: 'Righteous-Regular.ttf',
        downloadUrl: '$gh/ofl/righteous/Righteous-Regular.ttf',
        googleFamily: 'Righteous',
        isProPack: true,
        sampleText: 'RETRO NEON GLOW',
      ),
    ];
  }

  /// Initializes the 48 Pro catalog + scans Windows System Fonts (~60-150+ local fonts)
  static void init({bool forceRescan = false}) {
    if (_initialized && !forceRescan) return;
    _initialized = true;
    _catalog.clear();

    final pDir = proFontsDir;
    final seenNames = <String>{};
    final seenPaths = <String>{};

    // 1. Add all 48 curated Pro Fonts (auto-link any already downloaded in AppData)
    for (final item in _buildProCatalogSpecs()) {
      final candidate = p.join(pDir, item.fileName);
      if (File(candidate).existsSync() && File(candidate).lengthSync() > 4096) {
        item.localPath = candidate;
        seenPaths.add(candidate.toLowerCase());
      }
      _catalog.add(item);
      seenNames.add(item.name.toLowerCase());
    }

    // 2. Add guaranteed core Windows aliases first (for 100% backwards compatibility)
    for (final entry in _coreWindowsAliases.entries) {
      if (!File(entry.value).existsSync()) continue;
      final isUrdu = entry.key.contains('Urdu');
      final cat = isUrdu
          ? 'urdu'
          : (entry.key == 'Impact' ? 'reels' : 'system');
      _catalog.add(StudioFontItem(
        id: 'core_${entry.key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}',
        name: entry.key,
        category: cat,
        fileName: p.basename(entry.value),
        localPath: entry.value,
        isRtl: isUrdu,
        sampleText: isUrdu ? 'اردو / English Preview' : 'Caption Style 123',
      ));
      seenNames.add(entry.key.toLowerCase());
      seenPaths.add(entry.value.toLowerCase());
    }

    // 3. Scan Windows System & Per-User Fonts (detects Jameel Noori Nastaleeq, Mehr, Segoe, Georgia, etc.)
    _scanWindowsFontsDirs(seenNames, seenPaths);
  }

  static void _scanWindowsFontsDirs(
    Set<String> seenNames,
    Set<String> seenPaths,
  ) {
    final dirs = <String>[
      r'C:\Windows\Fonts',
      if ((Platform.environment['LOCALAPPDATA'] ?? '').isNotEmpty)
        p.join(Platform.environment['LOCALAPPDATA']!, 'Microsoft', 'Windows',
            'Fonts'),
    ];

    const skipSubstrings = [
      'wingding',
      'webding',
      'symbol',
      'marlett',
      'holomdl',
      'segmdl',
      'seguisym',
      'seguiemj',
      'mstmc',
      'bookshelf',
      'mtextra',
    ];

    final discovered = <StudioFontItem>[];

    for (final dPath in dirs) {
      final dir = Directory(dPath);
      if (!dir.existsSync()) continue;
      List<FileSystemEntity> entries;
      try {
        entries = dir.listSync();
      } catch (_) {
        continue;
      }

      for (final ent in entries) {
        if (ent is! File) continue;
        final lowerPath = ent.path.toLowerCase();
        if (seenPaths.contains(lowerPath)) continue;
        final ext = p.extension(lowerPath);
        if (ext != '.ttf' && ext != '.otf') continue;
        final baseLower = p.basenameWithoutExtension(lowerPath);
        if (skipSubstrings.any((s) => baseLower.contains(s))) continue;

        final displayName = _readPrettyFontName(ent.path);
        if (displayName.isEmpty) continue;
        final dnLower = displayName.toLowerCase();
        if (skipSubstrings.any((s) => dnLower.contains(s))) continue;
        if (seenNames.contains(dnLower)) continue;

        String cat = 'system';
        bool isRtl = false;
        String sample = 'Caption Style 123';

        if (dnLower.contains('nastaliq') ||
            dnLower.contains('nastaleeq') ||
            dnLower.contains('jameel') ||
            dnLower.contains('mehr') ||
            dnLower.contains('alvi') ||
            dnLower.contains('urdu') ||
            dnLower.contains('arabic') ||
            dnLower.contains('aldhabi') ||
            dnLower.contains('majalla') ||
            dnLower.contains('andalus') ||
            dnLower.contains('naskh')) {
          cat = 'urdu';
          isRtl = true;
          sample = 'اردو کیپشن پری ویو';
        } else if (dnLower.contains('devanagari') ||
            dnLower.contains('hindi') ||
            dnLower.contains('mangal') ||
            dnLower.contains('nirmala') ||
            dnLower.contains('kokila') ||
            dnLower.contains('aparajita') ||
            dnLower.contains('utsaah')) {
          cat = 'hindi';
          sample = 'हिन्दी कैप्शन 123';
        }

        seenNames.add(dnLower);
        seenPaths.add(lowerPath);
        discovered.add(StudioFontItem(
          id: 'sys_${discovered.length}_${baseLower.replaceAll(RegExp(r'[^a-z0-9]'), '_')}',
          name: displayName,
          category: cat,
          fileName: p.basename(ent.path),
          localPath: ent.path,
          isRtl: isRtl,
          sampleText: sample,
        ));
      }
    }

    discovered.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _catalog.addAll(discovered);
  }

  /// Reads clean Full Name (nameId=4) or Family Name (nameId=1) from TTF/OTF binary header
  static String _readPrettyFontName(String fontFilePath) {
    try {
      final file = File(fontFilePath);
      if (!file.existsSync()) return '';
      final raf = file.openSync();
      try {
        final len = raf.lengthSync();
        if (len < 64) return '';
        // Read up to first 128 KB (name table is almost always near start of file)
        final bytes = raf.readSync(len > 262144 ? 262144 : len);
        final bd = ByteData.sublistView(bytes);
        final numTables = bd.getUint16(4, Endian.big);
        for (int i = 0; i < numTables; i++) {
          final recOffset = 12 + i * 16;
          if (recOffset + 16 > bytes.length) break;
          final tag =
              String.fromCharCodes(bytes.sublist(recOffset, recOffset + 4));
          if (tag == 'name') {
            final tableOffset = bd.getUint32(recOffset + 8, Endian.big);
            if (tableOffset + 6 > bytes.length) break;
            final count = bd.getUint16(tableOffset + 2, Endian.big);
            final strStorageOffset =
                tableOffset + bd.getUint16(tableOffset + 4, Endian.big);
            String? fullName;
            String? familyName;
            for (int j = 0; j < count; j++) {
              final nr = tableOffset + 6 + j * 12;
              if (nr + 12 > bytes.length) break;
              final platformId = bd.getUint16(nr, Endian.big);
              final nameId = bd.getUint16(nr + 6, Endian.big);
              final strLen = bd.getUint16(nr + 8, Endian.big);
              final strOffset = bd.getUint16(nr + 10, Endian.big);
              if ((nameId == 4 || nameId == 1) &&
                  strStorageOffset + strOffset + strLen <= bytes.length) {
                final raw = bytes.sublist(strStorageOffset + strOffset,
                    strStorageOffset + strOffset + strLen);
                String decoded = '';
                if (platformId == 3 || platformId == 0) {
                  final units = <int>[];
                  for (int k = 0; k + 1 < raw.length; k += 2) {
                    units.add((raw[k] << 8) | raw[k + 1]);
                  }
                  decoded = String.fromCharCodes(units).trim();
                } else if (platformId == 1) {
                  decoded = latin1.decode(raw, allowInvalid: true).trim();
                }
                if (decoded.isNotEmpty) {
                  if (nameId == 4 && fullName == null) fullName = decoded;
                  if (nameId == 1 && familyName == null) familyName = decoded;
                }
              }
            }
            final picked = fullName ?? familyName;
            if (picked != null && picked.isNotEmpty) return picked;
            break;
          }
        }
      } finally {
        raf.closeSync();
      }
    } catch (_) {}
    return p.basenameWithoutExtension(fontFilePath);
  }

  static List<StudioFontItem> get allFonts {
    init();
    return List.unmodifiable(_catalog);
  }

  static int get proPackTotalCount {
    init();
    return _catalog.where((f) => f.isProPack).length;
  }

  static int get proPackDownloadedCount {
    init();
    return _catalog.where((f) => f.isProPack && f.isReady).length;
  }

  static bool get isProPackFullyDownloaded =>
      proPackTotalCount > 0 && proPackDownloadedCount >= proPackTotalCount;

  /// Map of ALL currently ready fonts (Downloaded Pro Fonts + Windows System Fonts)
  /// Used seamlessly by FFmpegService.windowsFonts & CaptionTrackStyle.effectiveFontPath
  static Map<String, String> get availableFontsMap {
    init();
    final map = <String, String>{};
    for (final f in _catalog) {
      if (f.isReady && f.localPath != null) {
        map[f.name] = f.localPath!;
      }
    }
    if (map.isEmpty) {
      map.addAll(_coreWindowsAliases);
    }
    return map;
  }

  /// Resolves a font display name OR file path to a real on-disk .ttf/.otf path
  static String? resolvePath(String nameOrPath) {
    init();
    final trimmed = nameOrPath.trim();
    if (trimmed.isEmpty) return null;
    if (File(trimmed).existsSync()) return trimmed;
    for (final f in _catalog) {
      if (f.name.toLowerCase() == trimmed.toLowerCase() && f.isReady) {
        return f.localPath;
      }
    }
    if (_coreWindowsAliases.containsKey(trimmed) &&
        File(_coreWindowsAliases[trimmed]!).existsSync()) {
      return _coreWindowsAliases[trimmed];
    }
    return null;
  }

  /// Returns display name for a given path (or filename if custom)
  static String displayNameForPath(String? path, {String fallback = 'Arial'}) {
    init();
    if (path == null || path.isEmpty) return fallback;
    final lower = path.toLowerCase();
    for (final f in _catalog) {
      if (f.localPath != null && f.localPath!.toLowerCase() == lower) {
        return f.name;
      }
    }
    return p.basenameWithoutExtension(path);
  }

  /// Synchronously gets already-loaded Flutter fontFamily for a path (if cached)
  static String? cachedFamilyForPath(String? fontPath) {
    if (fontPath == null || fontPath.isEmpty) return null;
    return _loadedFamilyCache[fontPath.toLowerCase()];
  }

  /// Loads ANY local .ttf / .otf file into Flutter's FontLoader (with permanent in-memory cache)
  /// so Live Preview ALWAYS renders the exact real font!
  static Future<String?> loadFontFamily(String? fontPath) async {
    if (fontPath == null || fontPath.isEmpty) return null;
    final lower = fontPath.toLowerCase();
    if (_loadedFamilyCache.containsKey(lower)) {
      return _loadedFamilyCache[lower];
    }
    if (_loadingFutures.containsKey(lower)) {
      return _loadingFutures[lower];
    }

    final future = () async {
      try {
        final file = File(fontPath);
        if (!file.existsSync()) return null;
        final ext = p.extension(lower);
        if (ext != '.ttf' && ext != '.otf') return null;
        final bytes = await file.readAsBytes();
        if (!_isValidFontBytes(bytes)) return null;
        final fam =
            'studio_fnt_${_loadedFamilyCache.length}_${lower.hashCode.abs()}';
        final loader = FontLoader(fam)
          ..addFont(Future.value(ByteData.view(bytes.buffer)));
        await loader.load();
        _loadedFamilyCache[lower] = fam;
        return fam;
      } catch (_) {
        return null;
      } finally {
        _loadingFutures.remove(lower);
      }
    }();

    _loadingFutures[lower] = future;
    return future;
  }

  static bool _isValidFontBytes(List<int> bytes) {
    if (bytes.length < 1024) return false;
    // TrueType (00 01 00 00), OpenType (OTTO), Apple TrueType (true), TTC (ttcf)
    final b0 = bytes[0], b1 = bytes[1], b2 = bytes[2], b3 = bytes[3];
    if (b0 == 0x00 && b1 == 0x01 && b2 == 0x00 && b3 == 0x00) return true;
    if (b0 == 0x4F && b1 == 0x54 && b2 == 0x54 && b3 == 0x4F) return true; // OTTO
    if (b0 == 0x74 && b1 == 0x72 && b2 == 0x75 && b3 == 0x65) return true; // true
    if (b0 == 0x74 && b1 == 0x74 && b2 == 0x63 && b3 == 0x66) return true; // ttcf
    return false;
  }

  static Future<List<int>?> _fetchBytes(
    HttpClient client,
    String url, {
    Duration timeout = const Duration(seconds: 12),
  }) async {
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(timeout);
      req.headers.set('User-Agent', 'FFmpegStudioPro/1.0');
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200) {
        // CRITICAL: Drain non-200 body so Dart HttpClient releases the keep-alive socket!
        await res.drain<void>().timeout(const Duration(seconds: 3)).catchError((_) {});
        return null;
      }
      final builder = BytesBuilder(copy: false);
      await res
          .forEach((chunk) {
            if (_cancelDownload) throw Exception('Cancelled');
            builder.add(chunk);
          })
          .timeout(timeout);
      return builder.takeBytes();
    } catch (_) {
      return null;
    }
  }

  /// Fast Google Fonts CDN CSS2 lookup -> returns direct fonts.gstatic.com .ttf URL
  static Future<String?> _resolveGoogleFontsCssTtfUrl(
    HttpClient client,
    String googleFamily,
  ) async {
    try {
      final uri = Uri.https('fonts.googleapis.com', '/css2', {
        'family': googleFamily,
      });
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 8));
      // Simple non-WOFF2 User-Agent forces Google Fonts to serve standard .ttf URLs
      req.headers.set('User-Agent', 'FFmpegStudioPro/1.0');
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) {
        await res.drain<void>().timeout(const Duration(seconds: 3)).catchError((_) {});
        return null;
      }
      final css = await res
          .transform(const Utf8Decoder(allowMalformed: true))
          .join()
          .timeout(const Duration(seconds: 8));
      final matches = RegExp(
        r'url\((https://fonts\.gstatic\.com/[^)]+\.(?:ttf|otf))\)',
      ).allMatches(css);
      if (matches.isEmpty) return null;
      return matches.last.group(1);
    } catch (_) {
      return null;
    }
  }

  /// Downloads a single Pro Font:
  /// Tier 1: Fast Google Fonts CDN (fonts.gstatic.com — instant edge cache, never 404s!)
  /// Tier 2: Full-charset GitHub TTF fallback (also preferred for Urdu/Hindi full glyph sets)
  static Future<bool> downloadSingleFont(
    StudioFontItem item, {
    HttpClient? sharedClient,
  }) async {
    init();
    if (item.isReady) return true;
    final targetPath = p.join(proFontsDir, item.fileName);
    if (File(targetPath).existsSync() && File(targetPath).lengthSync() > 4096) {
      item.localPath = targetPath;
      return true;
    }

    final ownsClient = sharedClient == null;
    final client = sharedClient ??
        (HttpClient()
          ..connectionTimeout = const Duration(seconds: 8)
          ..idleTimeout = const Duration(seconds: 10));
    if (ownsClient) _activeHttpClient = client;

    try {
      List<int>? bytes;
      final preferGithubFullCharset =
          item.category == 'urdu' || item.category == 'hindi';

      Future<List<int>?> tryCdn() async {
        if (_cancelDownload ||
            item.googleFamily == null ||
            item.googleFamily!.isEmpty) {
          return null;
        }
        final cdnUrl =
            await _resolveGoogleFontsCssTtfUrl(client, item.googleFamily!);
        if (cdnUrl == null || _cancelDownload) return null;
        final b = await _fetchBytes(client, cdnUrl,
            timeout: const Duration(seconds: 10));
        return (b != null && _isValidFontBytes(b)) ? b : null;
      }

      Future<List<int>?> tryGithub() async {
        if (_cancelDownload ||
            item.downloadUrl == null ||
            item.downloadUrl!.isEmpty) {
          return null;
        }
        final b = await _fetchBytes(client, item.downloadUrl!,
            timeout: const Duration(seconds: 10));
        return (b != null && _isValidFontBytes(b)) ? b : null;
      }

      if (preferGithubFullCharset) {
        bytes = await tryGithub();
        bytes ??= await tryCdn();
      } else {
        bytes = await tryCdn();
        bytes ??= await tryGithub();
      }

      if (bytes == null || !_isValidFontBytes(bytes)) return false;

      final partPath = '$targetPath.part';
      await File(partPath).writeAsBytes(bytes, flush: true);
      if (File(targetPath).existsSync()) {
        try {
          File(targetPath).deleteSync();
        } catch (_) {}
      }
      File(partPath).renameSync(targetPath);
      item.localPath = targetPath;
      return true;
    } catch (_) {
      return false;
    } finally {
      if (ownsClient) {
        if (_activeHttpClient == client) _activeHttpClient = null;
        client.close(force: true);
      }
    }
  }

  /// Ultra-Fast 1-Click Parallel Downloader for ALL 48 Pro Fonts (~15 MB total, resumable, zero-hang!)
  static Future<({int downloaded, int total, int failed, bool cancelled})>
      downloadProFontPack({
    void Function(int done, int total, String currentFontName)? onProgress,
  }) async {
    init();
    _cancelDownload = false;
    final proItems = _catalog.where((f) => f.isProPack).toList();
    final total = proItems.length;
    int doneCount = proItems.where((f) => f.isReady).length;
    int failedCount = 0;

    final pending = proItems.where((f) => !f.isReady).toList();
    onProgress?.call(doneCount, total,
        pending.isEmpty ? 'All Pro Fonts Ready!' : pending.first.name);
    if (pending.isEmpty) {
      return (downloaded: doneCount, total: total, failed: 0, cancelled: false);
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..idleTimeout = const Duration(seconds: 10)
      ..maxConnectionsPerHost = 12;
    _activeHttpClient = client;

    try {
      const concurrency = 6;
      int nextIdx = 0;

      Future<void> worker() async {
        while (!_cancelDownload) {
          if (nextIdx >= pending.length) break;
          final item = pending[nextIdx++];
          final attempted = (doneCount + failedCount).clamp(0, total);
          onProgress?.call(attempted, total, item.name);
          final ok = await downloadSingleFont(item, sharedClient: client)
              .timeout(const Duration(seconds: 18), onTimeout: () => false);
          if (_cancelDownload) break;
          if (ok) {
            doneCount++;
          } else {
            failedCount++;
          }
          final nowProgress = (doneCount + failedCount).clamp(0, total);
          onProgress?.call(nowProgress, total, item.name);
        }
      }

      await Future.wait([
        for (int w = 0; w < concurrency; w++) worker(),
      ]);

      return (
        downloaded: doneCount,
        total: total,
        failed: failedCount,
        cancelled: _cancelDownload,
      );
    } finally {
      if (_activeHttpClient == client) _activeHttpClient = null;
      client.close(force: true);
    }
  }
}

/// Categorized & Searchable 100+ Studio Font Picker Dialog with 1-Click Pro Pack Download & Live Font Preview
Future<StudioFontItem?> showStudioFontPickerDialog(
  BuildContext context, {
  String? currentFontName,
  String? currentFontPath,
  String initialCategory = 'all',
  VoidCallback? onPickCustomTtf,
}) {
  StudioFontManager.init();
  return showDialog<StudioFontItem?>(
    context: context,
    builder: (ctx) => _StudioFontPickerDialog(
      currentFontName: currentFontName,
      currentFontPath: currentFontPath,
      initialCategory: initialCategory,
      onPickCustomTtf: onPickCustomTtf,
    ),
  );
}

class _StudioFontPickerDialog extends StatefulWidget {
  final String? currentFontName;
  final String? currentFontPath;
  final String initialCategory;
  final VoidCallback? onPickCustomTtf;

  const _StudioFontPickerDialog({
    this.currentFontName,
    this.currentFontPath,
    this.initialCategory = 'all',
    this.onPickCustomTtf,
  });

  @override
  State<_StudioFontPickerDialog> createState() =>
      _StudioFontPickerDialogState();
}

class _StudioFontPickerDialogState extends State<_StudioFontPickerDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  late String _activeCat;

  bool _isDownloadingPack = false;
  int _dlDone = 0;
  int _dlTotal = 0;
  String _dlLabel = '';
  String? _downloadingSingleId;

  @override
  void initState() {
    super.initState();
    _activeCat = StudioFontManager.categories.containsKey(widget.initialCategory)
        ? widget.initialCategory
        : 'all';
    _dlDone = StudioFontManager.proPackDownloadedCount;
    _dlTotal = StudioFontManager.proPackTotalCount;
  }

  @override
  void dispose() {
    if (_isDownloadingPack) {
      StudioFontManager.cancelFontDownload();
    }
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _startPackDownload() async {
    if (_isDownloadingPack) return;
    setState(() {
      _isDownloadingPack = true;
      _dlDone = StudioFontManager.proPackDownloadedCount;
      _dlTotal = StudioFontManager.proPackTotalCount;
      _dlLabel = 'Connecting...';
    });

    final res = await StudioFontManager.downloadProFontPack(
      onProgress: (done, total, curName) {
        if (!mounted) return;
        setState(() {
          _dlDone = done;
          _dlTotal = total;
          _dlLabel = 'Downloading $done/$total: $curName';
        });
      },
    );

    if (!mounted) return;
    setState(() {
      _isDownloadingPack = false;
      _dlDone = res.downloaded;
      _dlTotal = res.total;
      _dlLabel = res.cancelled
          ? 'Download paused (${res.downloaded}/${res.total} ready)'
          : (res.failed == 0
              ? 'All ${res.downloaded} Pro Fonts Ready Offline!'
              : 'Downloaded ${res.downloaded}/${res.total} (${res.failed} skipped)');
    });
  }

  Future<void> _selectFontItem(StudioFontItem item) async {
    if (!item.isReady) {
      setState(() => _downloadingSingleId = item.id);
      final ok = await StudioFontManager.downloadSingleFont(item);
      if (!mounted) return;
      setState(() {
        _downloadingSingleId = null;
        _dlDone = StudioFontManager.proPackDownloadedCount;
      });
      if (!ok) {
        setState(() {
          _dlLabel = 'Could not download "${item.name}". Check internet.';
        });
        return;
      }
    }

    await StudioFontManager.loadFontFamily(item.localPath);
    if (!mounted) return;
    Navigator.pop(context, item);
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final all = StudioFontManager.allFonts;
    final q = _searchQuery.trim().toLowerCase();

    final filtered = all.where((f) {
      if (_activeCat != 'all' && f.category != _activeCat) return false;
      if (q.isNotEmpty) {
        return f.name.toLowerCase().contains(q) ||
            f.category.toLowerCase().contains(q) ||
            f.fileName.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    final packReady = StudioFontManager.isProPackFullyDownloaded;
    final proDone = StudioFontManager.proPackDownloadedCount;
    final proTotal = StudioFontManager.proPackTotalCount;

    return AlertDialog(
      backgroundColor: th.bgPanel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: th.borderStrong),
      ),
      titlePadding: const EdgeInsets.fromLTRB(16, 13, 12, 8),
      contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      title: Row(
        children: [
          Icon(Icons.font_download_rounded, size: 18, color: th.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Studio Font Library (${all.length} Fonts)',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: th.textPrimary,
                  ),
                ),
                Text(
                  'Urdu Nastaleeq, Hindi, Viral Reels, Cinematic & Windows System Fonts',
                  style: TextStyle(fontSize: 9.5, color: th.textMuted),
                ),
              ],
            ),
          ),
          if (widget.onPickCustomTtf != null)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                minimumSize: Size.zero,
              ),
              onPressed: () {
                Navigator.pop(context, null);
                widget.onPickCustomTtf!();
              },
              icon: const Icon(Icons.upload_file_rounded, size: 13),
              label: const Text('+ Custom TTF',
                  style: TextStyle(fontSize: 10.5)),
            ),
          const SizedBox(width: 4),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => Navigator.pop(context, null),
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      ),
      content: SizedBox(
        width: 540,
        height: 490,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. 1-Click Pro Font Pack Downloader Banner (~15 MB, keeps installer lightweight!)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: packReady
                    ? const Color(0xFF22C55E).withAlpha(18)
                    : th.accent.withAlpha(18),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: packReady
                      ? const Color(0xFF22C55E).withAlpha(90)
                      : th.accent.withAlpha(90),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        packReady
                            ? Icons.check_circle_rounded
                            : Icons.cloud_download_rounded,
                        size: 16,
                        color: packReady ? const Color(0xFF22C55E) : th.accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              packReady
                                  ? 'Pro Font Pack Ready Offline ($proDone/$proTotal Fonts)'
                                  : 'Pro Caption Font Pack ($proDone/$proTotal installed • ~15 MB)',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: th.textPrimary,
                              ),
                            ),
                            Text(
                              _dlLabel.isNotEmpty
                                  ? _dlLabel
                                  : (packReady
                                      ? 'Urdu Nastaliq, Gulzar, Hindi, Hormozi, CapCut & Cinematic fonts ready!'
                                      : 'Download once to unlock 48 Viral Reels, Urdu Nastaliq & Hindi fonts offline.'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.5,
                                color: th.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_isDownloadingPack)
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.redAccent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            minimumSize: Size.zero,
                          ),
                          onPressed: () =>
                              StudioFontManager.cancelFontDownload(),
                          icon:
                              const Icon(Icons.stop_circle_rounded, size: 13),
                          label: const Text('Stop',
                              style: TextStyle(fontSize: 10.5)),
                        )
                      else if (!packReady)
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: th.accent,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 11, vertical: 6),
                            minimumSize: Size.zero,
                          ),
                          onPressed: _startPackDownload,
                          icon: const Icon(Icons.download_rounded, size: 14),
                          label: Text(
                            proDone > 0 ? 'Download Remaining' : 'Download Pro Fonts',
                            style: const TextStyle(
                                fontSize: 10.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                    ],
                  ),
                  if (_isDownloadingPack && _dlTotal > 0) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        minHeight: 4,
                        value: (_dlDone / _dlTotal).clamp(0.02, 1.0),
                        backgroundColor: Colors.white12,
                        color: th.accent,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 9),

            // 2. Search Bar
            SizedBox(
              height: 32,
              child: TextField(
                controller: _searchCtrl,
                style: const TextStyle(fontSize: 11.5, color: Colors.white),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: th.bgInput,
                  hintText:
                      'Search fonts (e.g. Nastaliq, Urdu, Montserrat, Bebas, Hindi)...',
                  hintStyle: const TextStyle(fontSize: 10.5, color: Colors.white38),
                  prefixIcon: const Icon(Icons.search_rounded,
                      size: 16, color: Colors.white54),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          padding: EdgeInsets.zero,
                          icon: const Icon(Icons.close_rounded, size: 15),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(7),
                    borderSide: BorderSide(color: th.border),
                  ),
                ),
                onChanged: (v) => setState(() => _searchQuery = v),
              ),
            ),
            const SizedBox(height: 8),

            // 3. Category Tabs (All | Urdu/Arabic | Hindi | Reels/Viral | Cinematic | Stylish | System)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in StudioFontManager.categories.entries)
                    () {
                      final isSel = _activeCat == entry.key;
                      final cnt = entry.key == 'all'
                          ? all.length
                          : all.where((f) => f.category == entry.key).length;
                      return Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: InkWell(
                          onTap: () => setState(() => _activeCat = entry.key),
                          borderRadius: BorderRadius.circular(6),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 120),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 4.5),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? th.accent.withAlpha(36)
                                  : th.bgInput,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: isSel ? th.accent : th.border,
                                width: isSel ? 1.2 : 0.9,
                              ),
                            ),
                            child: Text(
                              '${entry.value} ($cnt)',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight:
                                    isSel ? FontWeight.bold : FontWeight.w500,
                                color: isSel ? th.accentSoft : th.textMuted,
                              ),
                            ),
                          ),
                        ),
                      );
                    }(),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // 4. Scrollable Live-Preview Font List
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text(
                        'No fonts match "$_searchQuery"',
                        style: TextStyle(fontSize: 11.5, color: th.textMuted),
                      ),
                    )
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (ctx, i) {
                        final item = filtered[i];
                        final isSelected = (widget.currentFontPath != null &&
                                item.localPath != null &&
                                widget.currentFontPath!.toLowerCase() ==
                                    item.localPath!.toLowerCase()) ||
                            (widget.currentFontName != null &&
                                widget.currentFontName!.toLowerCase() ==
                                    item.name.toLowerCase());
                        final isBusy = _downloadingSingleId == item.id;
                        return _FontPreviewTile(
                          item: item,
                          isSelected: isSelected,
                          isDownloading: isBusy,
                          onTap: isBusy ? null : () => _selectFontItem(item),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Renders each font tile with its REAL live typeface preview (auto-loaded on demand!)
class _FontPreviewTile extends StatefulWidget {
  final StudioFontItem item;
  final bool isSelected;
  final bool isDownloading;
  final VoidCallback? onTap;

  const _FontPreviewTile({
    required this.item,
    required this.isSelected,
    required this.isDownloading,
    required this.onTap,
  });

  @override
  State<_FontPreviewTile> createState() => _FontPreviewTileState();
}

class _FontPreviewTileState extends State<_FontPreviewTile> {
  String? _loadedFamily;

  @override
  void initState() {
    super.initState();
    _ensureLoaded();
  }

  @override
  void didUpdateWidget(covariant _FontPreviewTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.localPath != widget.item.localPath ||
        oldWidget.item.id != widget.item.id) {
      _ensureLoaded();
    }
  }

  void _ensureLoaded() {
    if (!widget.item.isReady) {
      _loadedFamily = null;
      return;
    }
    final cached = StudioFontManager.cachedFamilyForPath(widget.item.localPath);
    if (cached != null) {
      _loadedFamily = cached;
      return;
    }
    StudioFontManager.loadFontFamily(widget.item.localPath).then((fam) {
      if (mounted && fam != null) {
        setState(() => _loadedFamily = fam);
      }
    });
  }

  Color _catColor(String cat) {
    switch (cat) {
      case 'urdu':
        return const Color(0xFF22C55E);
      case 'hindi':
        return const Color(0xFFF97316);
      case 'reels':
        return const Color(0xFF06B6D4);
      case 'cinematic':
        return const Color(0xFFA855F7);
      case 'stylish':
        return const Color(0xFFEC4899);
      default:
        return const Color(0xFF94A3B8);
    }
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final catCol = _catColor(widget.item.category);
    final ready = widget.item.isReady;

    return Container(
      margin: const EdgeInsets.only(bottom: 5),
      decoration: BoxDecoration(
        color: widget.isSelected
            ? th.accent.withAlpha(28)
            : th.bgInput,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: widget.isSelected ? th.accent : th.border,
          width: widget.isSelected ? 1.3 : 0.9,
        ),
      ),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(7),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: [
              // Left: Name + Category pill
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (widget.isSelected) ...[
                          Icon(Icons.check_circle_rounded,
                              size: 12.5, color: th.accent),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            widget.item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: widget.isSelected
                                  ? FontWeight.bold
                                  : FontWeight.w600,
                              color: th.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: catCol.withAlpha(28),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            StudioFontManager
                                    .categories[widget.item.category] ??
                                widget.item.category,
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.bold,
                              color: catCol,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (widget.isDownloading)
                          Text(
                            'Downloading...',
                            style: TextStyle(fontSize: 8.5, color: th.accent),
                          )
                        else if (ready)
                          const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.offline_pin_rounded,
                                  size: 10.5, color: Color(0xFF22C55E)),
                              SizedBox(width: 2.5),
                              Text(
                                'Ready',
                                style: TextStyle(
                                  fontSize: 8.5,
                                  color: Color(0xFF22C55E),
                                ),
                              ),
                            ],
                          )
                        else
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.cloud_download_outlined,
                                  size: 10.5, color: th.accentSoft),
                              const SizedBox(width: 2.5),
                              Text(
                                'Click to Download',
                                style: TextStyle(
                                  fontSize: 8.5,
                                  color: th.accentSoft,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Right: Live Typeface Sample Preview
              Expanded(
                flex: 5,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  alignment: widget.item.isRtl
                      ? Alignment.centerRight
                      : Alignment.centerRight,
                  decoration: BoxDecoration(
                    color: Colors.black.withAlpha(65),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    widget.item.sampleText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: widget.item.isRtl
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    style: TextStyle(
                      fontSize: widget.item.isRtl ? 14.5 : 13.5,
                      fontFamily: _loadedFamily,
                      color: ready ? Colors.white : Colors.white54,
                      height: widget.item.isRtl ? 1.5 : 1.2,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
