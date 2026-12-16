import 'package:flutter/material.dart';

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

/// Sleek, desktop-pro compact Toggle Switch (replaces oversized Material 3 switches)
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

    final togglePill = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
      width: 30,
      height: 16,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: value
            ? activeColor.withAlpha(canTap ? 215 : 110)
            : const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: value
              ? activeColor.withAlpha(canTap ? 255 : 130)
              : Colors.white.withAlpha(34),
          width: 0.9,
        ),
        boxShadow: value && canTap
            ? [
                BoxShadow(
                  color: activeColor.withAlpha(75),
                  blurRadius: 6,
                ),
              ]
            : null,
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
                  color: canTap ? Colors.white.withAlpha(225) : Colors.white38,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 1),
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 9, color: Colors.white54),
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
                  color: value
                      ? activeColor.withAlpha(18)
                      : const Color(0xFF0A101F),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: value
                        ? activeColor.withAlpha(95)
                        : Colors.white.withAlpha(18),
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
            color: _hovering && widget.enabled
                ? const Color(0xFF131D33)
                : const Color(0xFF0A101F),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: _hovering && widget.enabled
                  ? const Color(0xFF06B6D4).withAlpha(160)
                  : Colors.white.withAlpha(22),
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
                    color: Colors.white.withAlpha(170),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: widget.color.withAlpha(70),
                      blurRadius: 4,
                    ),
                  ],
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
                    color: widget.enabled
                        ? Colors.white.withAlpha(220)
                        : Colors.white38,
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
                    color: widget.enabled ? Colors.white60 : Colors.white30,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.colorize_rounded,
                size: 12,
                color: widget.enabled
                    ? const Color(0xFF06B6D4).withAlpha(_hovering ? 255 : 170)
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
          backgroundColor: const Color(0xFF111829),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: Colors.white.withAlpha(24)),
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
                // Live Preview Bar + Hex Input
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
                            fillColor: const Color(0xFF0A101F),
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

                // Quick Swatches Grid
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
                                  ? const Color(0xFF06B6D4)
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

                // Hue Slider
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Hue',
                        style: TextStyle(fontSize: 10, color: Colors.white60)),
                    Text('${hsv.hue.round()}°',
                        style: const TextStyle(
                            fontSize: 10,
                            fontFamily: 'Consolas',
                            color: Color(0xFF06B6D4))),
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

                // Saturation Slider
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Saturation',
                        style: TextStyle(fontSize: 10, color: Colors.white60)),
                    Text('${(hsv.saturation * 100).round()}%',
                        style: const TextStyle(
                            fontSize: 10,
                            fontFamily: 'Consolas',
                            color: Color(0xFF06B6D4))),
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

                // Brightness Slider
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Brightness',
                        style: TextStyle(fontSize: 10, color: Colors.white60)),
                    Text('${(hsv.value * 100).round()}%',
                        style: const TextStyle(
                            fontSize: 10,
                            fontFamily: 'Consolas',
                            color: Color(0xFF06B6D4))),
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
                backgroundColor: const Color(0xFF06B6D4),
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
