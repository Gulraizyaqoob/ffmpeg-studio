import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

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

/// Modern Pro Color Picker Dialog with Curated Swatches, HSV Sliders & Exact Hex Input
Future<Color?> showStudioColorPickerDialog(
  BuildContext context, {
  required Color initialColor,
  String title = 'Pick Color',
}) async {
  HSVColor hsv = HSVColor.fromColor(initialColor);
  final hexCtrl = TextEditingController(text: ColorUtils.toHex(initialColor));
  final th = StudioTheme.current;

  const presets = <Color>[
    Color(0xFFFFFFFF),
    Color(0xFF000000),
    Color(0xFFFACC15),
    Color(0xFF06B6D4),
    Color(0xFFA855F7),
    Color(0xFF22C55E),
    Color(0xFFEF4444),
    Color(0xFFF97316),
    Color(0xFFEC4899),
    Color(0xFF3B82F6),
    Color(0xFF10B981),
    Color(0xFF0F172A),
    Color(0xFF1E293B),
    Color(0xFF94A3B8),
  ];

  final result = await showDialog<Color?>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final current = hsv.toColor();

        void updateFromHsv(HSVColor next) {
          setDialogState(() {
            hsv = next;
            hexCtrl.text = ColorUtils.toHex(next.toColor());
          });
        }

        return AlertDialog(
          backgroundColor: th.bgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: th.borderStrong),
          ),
          title: Row(
            children: [
              Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: current,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Colors.white70),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 310,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 30,
                      decoration: BoxDecoration(
                        color: current,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.white54),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SizedBox(
                        height: 30,
                        child: TextField(
                          controller: hexCtrl,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontFamily: 'Consolas',
                            color: Colors.white,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            filled: true,
                            fillColor: th.bgInput,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 6),
                            labelText: 'Hex (#RRGGBB)',
                            labelStyle: const TextStyle(fontSize: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          onChanged: (v) {
                            final t = v.trim();
                            if (t.length == 7 && t.startsWith('#')) {
                              final parsed = ColorUtils.parseColor(t,
                                  fallback: current);
                              setDialogState(() {
                                hsv = HSVColor.fromColor(parsed);
                              });
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in presets)
                      InkWell(
                        onTap: () => updateFromHsv(HSVColor.fromColor(c)),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: c,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: ColorUtils.toHex(c) ==
                                      ColorUtils.toHex(current)
                                  ? th.accent
                                  : Colors.white30,
                              width: ColorUtils.toHex(c) ==
                                      ColorUtils.toHex(current)
                                  ? 2.0
                                  : 1.0,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Hue',
                        style: TextStyle(fontSize: 10, color: th.textMuted)),
                    Text('${hsv.hue.round()}°',
                        style: TextStyle(
                            fontSize: 10,
                            fontFamily: 'Consolas',
                            color: th.accent)),
                  ],
                ),
                SliderTheme(
                  data: const SliderThemeData(
                    trackHeight: 3,
                    thumbShape: RoundSliderThumbShape(enabledThumbRadius: 5),
                    overlayShape: RoundSliderOverlayShape(overlayRadius: 9),
                  ),
                  child: Slider(
                    value: hsv.hue,
                    min: 0,
                    max: 360,
                    activeColor: HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor(),
                    inactiveColor: Colors.white12,
                    onChanged: (v) => updateFromHsv(hsv.withHue(v)),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Saturation',
                        style: TextStyle(fontSize: 10, color: th.textMuted)),
                    Text('${(hsv.saturation * 100).round()}%',
                        style: TextStyle(
                            fontSize: 10,
                            fontFamily: 'Consolas',
                            color: th.accent)),
                  ],
                ),
                SliderTheme(
                  data: const SliderThemeData(
                    trackHeight: 3,
                    thumbShape: RoundSliderThumbShape(enabledThumbRadius: 5),
                    overlayShape: RoundSliderOverlayShape(overlayRadius: 9),
                  ),
                  child: Slider(
                    value: hsv.saturation,
                    min: 0,
                    max: 1,
                    activeColor: current,
                    inactiveColor: Colors.white12,
                    onChanged: (v) => updateFromHsv(hsv.withSaturation(v)),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Brightness',
                        style: TextStyle(fontSize: 10, color: th.textMuted)),
                    Text('${(hsv.value * 100).round()}%',
                        style: TextStyle(
                            fontSize: 10,
                            fontFamily: 'Consolas',
                            color: th.accent)),
                  ],
                ),
                SliderTheme(
                  data: const SliderThemeData(
                    trackHeight: 3,
                    thumbShape: RoundSliderThumbShape(enabledThumbRadius: 5),
                    overlayShape: RoundSliderOverlayShape(overlayRadius: 9),
                  ),
                  child: Slider(
                    value: hsv.value,
                    min: 0,
                    max: 1,
                    activeColor: Colors.white,
                    inactiveColor: Colors.white12,
                    onChanged: (v) => updateFromHsv(hsv.withValue(v)),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, current),
              style: ElevatedButton.styleFrom(
                backgroundColor: th.accent,
                foregroundColor: Colors.black,
              ),
              child: const Text('Apply Color',
                  style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    ),
  );

  return result;
}
