import 'package:flutter/material.dart';

/// Shared color conversion helpers for UI, FFmpeg drawbox/drawtext, and ASS subtitles
class ColorUtils {
  static Color parseColor(String raw, {Color fallback = Colors.white}) {
    final s = raw.trim().toLowerCase();
    switch (s) {
      case 'white':
        return Colors.white;
      case 'yellow':
        return const Color(0xFFFFFF00);
      case 'cyan':
        return const Color(0xFF06B6D4);
      case 'red':
        return const Color(0xFFEF4444);
      case 'green':
        return const Color(0xFF22C55E);
      case 'purple':
        return const Color(0xFFA855F7);
      case 'orange':
        return const Color(0xFFF97316);
      case 'blue':
        return const Color(0xFF3B82F6);
      case 'pink':
        return const Color(0xFFEC4899);
      case 'black':
        return Colors.black;
    }

    // ASS format: &HAABBGGRR or &HBBGGRR
    if (s.startsWith('&h')) {
      final hex = s.substring(2).replaceAll('&', '');
      if (hex.length == 8) {
        final b = int.tryParse(hex.substring(2, 4), radix: 16);
        final g = int.tryParse(hex.substring(4, 6), radix: 16);
        final r = int.tryParse(hex.substring(6, 8), radix: 16);
        if (r != null && g != null && b != null) {
          return Color.fromARGB(255, r, g, b);
        }
      } else if (hex.length == 6) {
        final b = int.tryParse(hex.substring(0, 2), radix: 16);
        final g = int.tryParse(hex.substring(2, 4), radix: 16);
        final r = int.tryParse(hex.substring(4, 6), radix: 16);
        if (r != null && g != null && b != null) {
          return Color.fromARGB(255, r, g, b);
        }
      }
    }

    // #RRGGBB, #AARRGGBB, or 0xRRGGBB
    String clean = s;
    if (clean.startsWith('#')) clean = clean.substring(1);
    if (clean.startsWith('0x')) clean = clean.substring(2);
    if (clean.length == 6) {
      final val = int.tryParse('FF$clean', radix: 16);
      if (val != null) return Color(val);
    } else if (clean.length == 8) {
      final val = int.tryParse(clean, radix: 16);
      if (val != null) return Color(val);
    }

    return fallback;
  }

  /// Standard #RRGGBB hex string
  static String toHex(Color c) {
    final r = c.red.toRadixString(16).padLeft(2, '0').toUpperCase();
    final g = c.green.toRadixString(16).padLeft(2, '0').toUpperCase();
    final b = c.blue.toRadixString(16).padLeft(2, '0').toUpperCase();
    return '#$r$g$b';
  }

  /// FFmpeg 0xRRGGBB format (for drawbox, drawtext, color source)
  static String toFfmpegHex(Color c) {
    final r = c.red.toRadixString(16).padLeft(2, '0').toUpperCase();
    final g = c.green.toRadixString(16).padLeft(2, '0').toUpperCase();
    final b = c.blue.toRadixString(16).padLeft(2, '0').toUpperCase();
    return '0x$r$g$b';
  }

  /// ASS &H00BBGGRR opaque color format
  static String toAssColor(Color c) {
    final r = c.red.toRadixString(16).padLeft(2, '0').toUpperCase();
    final g = c.green.toRadixString(16).padLeft(2, '0').toUpperCase();
    final b = c.blue.toRadixString(16).padLeft(2, '0').toUpperCase();
    return '&H00$b$g$r';
  }

  /// ASS &HAABBGGRR color with opacity (0.0 transparent -> 1.0 opaque)
  static String toAssColorWithOpacity(Color c, double opacity) {
    final clamped = opacity.clamp(0.0, 1.0);
    final alphaHex = ((1.0 - clamped) * 255)
        .round()
        .toRadixString(16)
        .padLeft(2, '0')
        .toUpperCase();
    final r = c.red.toRadixString(16).padLeft(2, '0').toUpperCase();
    final g = c.green.toRadixString(16).padLeft(2, '0').toUpperCase();
    final b = c.blue.toRadixString(16).padLeft(2, '0').toUpperCase();
    return '&H$alphaHex$b$g$r';
  }
}

/// Opens a full Premiere-style HSV spectrum rectangle color picker dialog
Future<Color?> showStudioColorPicker(
  BuildContext context, {
  required Color initialColor,
  String title = 'Select Color',
}) {
  return showDialog<Color>(
    context: context,
    builder: (_) => _StudioColorPickerDialog(
      initialColor: initialColor,
      title: title,
    ),
  );
}

/// Compact clickable color swatch field that opens the full HSV Color Picker
class StudioColorSwatchButton extends StatelessWidget {
  final String label;
  final Color color;
  final bool enabled;
  final void Function(Color picked) onColorPicked;

  const StudioColorSwatchButton({
    super.key,
    required this.label,
    required this.color,
    this.enabled = true,
    required this.onColorPicked,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: !enabled
          ? null
          : () async {
              final picked = await showStudioColorPicker(
                context,
                initialColor: color,
                title: label,
              );
              if (picked != null) onColorPicked(picked);
            },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF0B1120),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white.withAlpha(28)),
        ),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: Colors.white70, width: 1.2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10.5, color: Colors.white60),
                  ),
                  Text(
                    ColorUtils.toHex(color),
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontFamily: 'Consolas',
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.colorize_rounded,
                size: 15, color: Color(0xFF06B6D4)),
          ],
        ),
      ),
    );
  }
}

class _StudioColorPickerDialog extends StatefulWidget {
  final Color initialColor;
  final String title;

  const _StudioColorPickerDialog({
    required this.initialColor,
    required this.title,
  });

  @override
  State<_StudioColorPickerDialog> createState() =>
      _StudioColorPickerDialogState();
}

class _StudioColorPickerDialogState extends State<_StudioColorPickerDialog> {
  late HSVColor _hsv;
  late TextEditingController _hexCtrl;

  static const List<Color> _quickSwatches = [
    Color(0xFFFFFFFF),
    Color(0xFF000000),
    Color(0xFFFFFF00),
    Color(0xFF06B6D4),
    Color(0xFFA855F7),
    Color(0xFFEF4444),
    Color(0xFF22C55E),
    Color(0xFFF97316),
    Color(0xFF3B82F6),
    Color(0xFFEC4899),
    Color(0xFFFACC15),
    Color(0xFF94A3B8),
  ];

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initialColor);
    _hexCtrl = TextEditingController(text: ColorUtils.toHex(widget.initialColor));
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  void _updateHsv(HSVColor next) {
    setState(() {
      _hsv = next;
      _hexCtrl.text = ColorUtils.toHex(next.toColor());
    });
  }

  void _onHexSubmitted(String value) {
    final parsed = ColorUtils.parseColor(value, fallback: _hsv.toColor());
    setState(() {
      _hsv = HSVColor.fromColor(parsed);
      _hexCtrl.text = ColorUtils.toHex(parsed);
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentColor = _hsv.toColor();

    return AlertDialog(
      backgroundColor: const Color(0xFF151E32),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.white.withAlpha(25)),
      ),
      title: Row(
        children: [
          const Icon(Icons.palette_rounded, size: 18, color: Color(0xFF06B6D4)),
          const SizedBox(width: 8),
          Text(widget.title, style: const TextStyle(fontSize: 15)),
        ],
      ),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. 2D Saturation / Brightness Spectrum Rectangle
            SizedBox(
              height: 185,
              child: LayoutBuilder(
                builder: (ctx, box) {
                  void handlePos(Offset local) {
                    final s = (local.dx / box.maxWidth).clamp(0.0, 1.0);
                    final v = (1.0 - (local.dy / box.maxHeight)).clamp(0.0, 1.0);
                    _updateHsv(_hsv.withSaturation(s).withValue(v));
                  }

                  return GestureDetector(
                    onPanDown: (d) => handlePos(d.localPosition),
                    onPanUpdate: (d) => handlePos(d.localPosition),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CustomPaint(
                            painter: _SvSpectrumPainter(hue: _hsv.hue),
                          ),
                          Positioned(
                            left: (_hsv.saturation * box.maxWidth - 8)
                                .clamp(0.0, box.maxWidth - 16),
                            top: ((1.0 - _hsv.value) * box.maxHeight - 8)
                                .clamp(0.0, box.maxHeight - 16),
                            child: IgnorePointer(
                              child: Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: currentColor,
                                  border: Border.all(
                                      color: Colors.white, width: 2.2),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Colors.black54,
                                      blurRadius: 4,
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
            ),
            const SizedBox(height: 12),

            // 2. Rainbow Hue Slider Bar
            SizedBox(
              height: 22,
              child: LayoutBuilder(
                builder: (ctx, box) {
                  void handleHue(Offset local) {
                    final h = ((local.dx / box.maxWidth) * 360.0)
                        .clamp(0.0, 359.9);
                    _updateHsv(_hsv.withHue(h));
                  }

                  return GestureDetector(
                    onPanDown: (d) => handleHue(d.localPosition),
                    onPanUpdate: (d) => handleHue(d.localPosition),
                    child: Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        Container(
                          height: 14,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(7),
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFFFF0000),
                                Color(0xFFFFFF00),
                                Color(0xFF00FF00),
                                Color(0xFF00FFFF),
                                Color(0xFF0000FF),
                                Color(0xFFFF00FF),
                                Color(0xFFFF0000),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          left: ((_hsv.hue / 360.0) * box.maxWidth - 8)
                              .clamp(0.0, box.maxWidth - 16),
                          child: IgnorePointer(
                            child: Container(
                              width: 16,
                              height: 16,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: HSVColor.fromAHSV(1, _hsv.hue, 1, 1)
                                    .toColor(),
                                border:
                                    Border.all(color: Colors.white, width: 2),
                                boxShadow: const [
                                  BoxShadow(
                                      color: Colors.black54, blurRadius: 3),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),

            // 3. Preview Comparison + Hex Code Input
            Row(
              children: [
                Container(
                  width: 48,
                  height: 36,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white30),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: widget.initialColor,
                            borderRadius: const BorderRadius.horizontal(
                                left: Radius.circular(7)),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: currentColor,
                            borderRadius: const BorderRadius.horizontal(
                                right: Radius.circular(7)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _hexCtrl,
                    style: const TextStyle(
                        fontSize: 12.5, fontFamily: 'Consolas'),
                    decoration: const InputDecoration(
                      labelText: 'Hex Color',
                      isDense: true,
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    ),
                    onSubmitted: _onHexSubmitted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 4. Quick Studio Swatches
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _quickSwatches.map((swatch) {
                final selected =
                    ColorUtils.toHex(swatch) == ColorUtils.toHex(currentColor);
                return InkWell(
                  onTap: () => _updateHsv(HSVColor.fromColor(swatch)),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: swatch,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: selected
                            ? const Color(0xFF06B6D4)
                            : Colors.white30,
                        width: selected ? 2.2 : 1,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, currentColor),
          child: const Text('Apply Color'),
        ),
      ],
    );
  }
}

class _SvSpectrumPainter extends CustomPainter {
  final double hue;

  _SvSpectrumPainter({required this.hue});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final pureHue = HSVColor.fromAHSV(1.0, hue, 1.0, 1.0).toColor();

    final satGrad = LinearGradient(
      colors: [Colors.white, pureHue],
    );
    canvas.drawRect(rect, Paint()..shader = satGrad.createShader(rect));

    const valGrad = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Colors.transparent, Colors.black],
    );
    canvas.drawRect(rect, Paint()..shader = valGrad.createShader(rect));
  }

  @override
  bool shouldRepaint(covariant _SvSpectrumPainter oldDelegate) =>
      oldDelegate.hue != hue;
}
