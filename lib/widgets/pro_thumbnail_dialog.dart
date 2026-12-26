import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../services/ffmpeg_service.dart';
import 'color_picker_dialog.dart';

/// Interactive YouTube 16:9 & Reels/Shorts 9:16 Pro Thumbnail & Cover Frame Designer!
class ProThumbnailDialog extends StatefulWidget {
  final String baseFramePath;
  final String defaultTitle;
  final String initialRatio; // '16:9' | '9:16'

  const ProThumbnailDialog({
    super.key,
    required this.baseFramePath,
    this.defaultTitle = '',
    this.initialRatio = '16:9',
  });

  @override
  State<ProThumbnailDialog> createState() => _ProThumbnailDialogState();
}

class _ProThumbnailDialogState extends State<ProThumbnailDialog> {
  late final TextEditingController _headlineCtrl = TextEditingController(
    text: widget.defaultTitle.isNotEmpty
        ? widget.defaultTitle.toUpperCase()
        : 'PRO VIDEO EDITING',
  );
  final TextEditingController _subCtrl = TextEditingController(
    text: 'WATCH TILL THE END!',
  );
  final TextEditingController _badgeCtrl = TextEditingController(text: 'NEW!');

  String _ratio = '16:9';
  String _textAlignPos = 'bottom'; // 'top' | 'center' | 'bottom'
  bool _isRtl = false;
  Color _textColor = const Color(0xFFFFFFFF);
  Color _accentColor = const Color(0xFFFACC15);
  Color _badgeColor = const Color(0xFFEF4444);
  double _fontScale = 1.0;
  double _vignette = 0.55;
  double _contrastBoost = 0.25;
  bool _isSaving = false;
  ui.Image? _decodedFrame;

  @override
  void initState() {
    super.initState();
    _ratio = widget.initialRatio == '9:16' ? '9:16' : '16:9';
    _loadDecodedImage();
  }

  Future<void> _loadDecodedImage() async {
    try {
      final bytes = await File(widget.baseFramePath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (mounted) {
        setState(() => _decodedFrame = frame.image);
      } else {
        frame.image.dispose();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _headlineCtrl.dispose();
    _subCtrl.dispose();
    _badgeCtrl.dispose();
    _decodedFrame?.dispose();
    super.dispose();
  }

  Future<void> _exportThumbnail() async {
    final frameImg = _decodedFrame;
    if (frameImg == null || _isSaving) return;
    setState(() => _isSaving = true);
    try {
      final int outW = _ratio == '9:16' ? 1080 : 1280;
      final int outH = _ratio == '9:16' ? 1920 : 720;

      final rec = ui.PictureRecorder();
      final canvas =
          Canvas(rec, Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()));
      _paintThumbnail(
        canvas: canvas,
        size: Size(outW.toDouble(), outH.toDouble()),
        frameImage: frameImg,
      );
      final pic = rec.endRecording();
      final outImg = await pic.toImage(outW, outH);
      final bd = await outImg.toByteData(format: ui.ImageByteFormat.png);
      outImg.dispose();
      pic.dispose();
      if (bd == null) throw Exception('Failed to encode thumbnail PNG.');

      final home =
          Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
      final dir = FFmpegService.customOutputDir ??
          p.join(home, 'Downloads', 'ffmpeg_studio_thumbnails');
      await Directory(dir).create(recursive: true);
      final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
      final ratioTag = _ratio.replaceAll(':', 'x');
      final outPath = p.join(dir, 'thumbnail_${ratioTag}_$stamp.png');
      await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);

      if (mounted) Navigator.pop(context, outPath);
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Thumbnail Export Error: $e')),
        );
      }
    }
  }

  void _paintThumbnail({
    required Canvas canvas,
    required Size size,
    required ui.Image frameImage,
  }) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;

    // 1. Cover-fit background frame with subtle contrast/vibrancy boost
    final imgW = frameImage.width.toDouble();
    final imgH = frameImage.height.toDouble();
    final scale = math.max(w / math.max(1.0, imgW), h / math.max(1.0, imgH));
    final drawW = imgW * scale;
    final drawH = imgH * scale;
    final dstRect = Rect.fromLTWH((w - drawW) * 0.5, (h - drawH) * 0.5, drawW, drawH);

    final c = 1.0 + _contrastBoost * 0.45;
    final t = 128.0 * (1.0 - c);
    final sat = 1.0 + _contrastBoost * 0.35;
    final sr = (1.0 - sat) * 0.2126;
    final sg = (1.0 - sat) * 0.7152;
    final sb = (1.0 - sat) * 0.0722;
    final paint = Paint()
      ..filterQuality = FilterQuality.high
      ..colorFilter = ColorFilter.matrix(<double>[
        (sr + sat) * c, sg * c, sb * c, 0, t,
        sr * c, (sg + sat) * c, sb * c, 0, t,
        sr * c, sg * c, (sb + sat) * c, 0, t,
        0, 0, 0, 1, 0,
      ]);
    canvas.drawImageRect(
      frameImage,
      Rect.fromLTWH(0, 0, imgW, imgH),
      dstRect,
      paint,
    );

    // 2. Cinema Vignette & Text Readability Gradient Scrim
    if (_vignette > 0.02) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            radius: 0.95,
            colors: [
              Colors.transparent,
              Colors.black.withOpacity((_vignette * 0.85).clamp(0.0, 0.90)),
            ],
            stops: const [0.42, 1.0],
          ).createShader(rect),
      );
    }
    final scrimGrad = _textAlignPos == 'top'
        ? LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black.withOpacity(0.75), Colors.transparent],
            stops: const [0.0, 0.55],
          )
        : LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [Colors.black.withOpacity(0.82), Colors.transparent],
            stops: const [0.0, 0.58],
          );
    canvas.drawRect(rect, Paint()..shader = scrimGrad.createShader(rect));

    final unit = math.min(w, h) / 720.0;

    // 3. Corner Viral Badge
    final badgeTxt = _badgeCtrl.text.trim();
    if (badgeTxt.isNotEmpty) {
      final bTp = TextPainter(
        text: TextSpan(
          text: badgeTxt,
          style: TextStyle(
            fontSize: (34.0 * unit).clamp(14.0, 80.0),
            fontWeight: FontWeight.w900,
            color: Colors.white,
            letterSpacing: _isRtl ? 0.0 : 1.5,
          ),
        ),
        textDirection: _isRtl ? TextDirection.rtl : TextDirection.ltr,
      )..layout();
      final padH = 22.0 * unit;
      final padV = 10.0 * unit;
      final bRect = Rect.fromLTWH(
        34.0 * unit,
        30.0 * unit,
        bTp.width + padH * 2,
        bTp.height + padV * 2,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(bRect, Radius.circular(14.0 * unit)),
        Paint()..color = _badgeColor,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(bRect, Radius.circular(14.0 * unit)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5 * unit
          ..color = Colors.white,
      );
      bTp.paint(canvas, Offset(bRect.left + padH, bRect.top + padV));
    }

    // 4. Big Stroked Headline + Highlighted Sub-Headline
    final headTxt = _headlineCtrl.text.trim();
    final subTxt = _subCtrl.text.trim();
    final maxW = w * 0.88;
    final dir = _isRtl ? TextDirection.rtl : TextDirection.ltr;

    TextPainter? headFill;
    TextPainter? headStroke;
    if (headTxt.isNotEmpty) {
      final fSize = (86.0 * _fontScale * unit).clamp(24.0, 220.0);
      headStroke = TextPainter(
        text: TextSpan(
          text: headTxt,
          style: TextStyle(
            fontSize: fSize,
            fontWeight: FontWeight.w900,
            height: _isRtl ? 1.35 : 1.06,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = (12.0 * unit).clamp(3.0, 24.0)
              ..strokeJoin = StrokeJoin.round
              ..color = Colors.black,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: dir,
      )..layout(maxWidth: maxW);

      headFill = TextPainter(
        text: TextSpan(
          text: headTxt,
          style: TextStyle(
            fontSize: fSize,
            fontWeight: FontWeight.w900,
            height: _isRtl ? 1.35 : 1.06,
            color: _textColor,
            shadows: [
              Shadow(
                color: Colors.black.withOpacity(0.85),
                blurRadius: 18.0 * unit,
                offset: Offset(0, 6.0 * unit),
              ),
            ],
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: dir,
      )..layout(maxWidth: maxW);
    }

    TextPainter? subTp;
    if (subTxt.isNotEmpty) {
      final sf = (42.0 * _fontScale * unit).clamp(16.0, 120.0);
      subTp = TextPainter(
        text: TextSpan(
          text: subTxt,
          style: TextStyle(
            fontSize: sf,
            fontWeight: FontWeight.w900,
            color: Colors.black,
            height: _isRtl ? 1.35 : 1.15,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: dir,
      )..layout(maxWidth: maxW * 0.90);
    }

    final double headH = headFill?.height ?? 0.0;
    final double subBoxH = subTp != null ? (subTp.height + 22.0 * unit) : 0.0;
    final double gap = (headFill != null && subTp != null) ? (16.0 * unit) : 0.0;
    final double totalH = headH + gap + subBoxH;

    double startY;
    if (_textAlignPos == 'top') {
      startY = h * 0.16;
    } else if (_textAlignPos == 'center') {
      startY = (h - totalH) * 0.5;
    } else {
      startY = h - totalH - (44.0 * unit);
    }

    if (headFill != null && headStroke != null) {
      final ox = (w - headFill.width) * 0.5;
      headStroke.paint(canvas, Offset(ox, startY));
      headFill.paint(canvas, Offset(ox, startY));
    }

    if (subTp != null) {
      final padX = 24.0 * unit;
      final padY = 10.0 * unit;
      final bw = subTp.width + padX * 2;
      final bh = subTp.height + padY * 2;
      final sy = startY + headH + gap;
      final bx = (w - bw) * 0.5;
      final sRect = Rect.fromLTWH(bx, sy, bw, bh);
      canvas.drawRRect(
        RRect.fromRectAndRadius(sRect, Radius.circular(12.0 * unit)),
        Paint()..color = _accentColor,
      );
      subTp.paint(canvas, Offset(bx + padX, sy + padY));
    }
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final aspect = _ratio == '9:16' ? (9.0 / 16.0) : (16.0 / 9.0);

    return Dialog(
      backgroundColor: th.bgPanel,
      insetPadding: const EdgeInsets.all(20),
      child: SizedBox(
        width: 960,
        height: 640,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.photo_size_select_large_rounded,
                      size: 19, color: Color(0xFFFACC15)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Pro YouTube Thumbnail & Cover Designer',
                      style:
                          TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                  ),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: '16:9', label: Text('16:9 YT')),
                      ButtonSegment(value: '9:16', label: Text('9:16 Reels')),
                    ],
                    selected: {_ratio},
                    onSelectionChanged: (s) =>
                        setState(() => _ratio = s.first),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: () => Navigator.pop(context, null),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Row(
                  children: [
                    // Live Thumbnail Canvas Preview
                    Expanded(
                      flex: 6,
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF060913),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white12),
                        ),
                        alignment: Alignment.center,
                        child: _decodedFrame == null
                            ? const CircularProgressIndicator()
                            : AspectRatio(
                                aspectRatio: aspect,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: CustomPaint(
                                    painter: _LiveThumbnailPainter(
                                      paintFn: (c, s) => _paintThumbnail(
                                        canvas: c,
                                        size: s,
                                        frameImage: _decodedFrame!,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Controls Sidebar
                    Expanded(
                      flex: 4,
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: _headlineCtrl,
                              textDirection:
                                  _isRtl ? TextDirection.rtl : TextDirection.ltr,
                              style: const TextStyle(fontSize: 12),
                              decoration: const InputDecoration(
                                labelText: 'Big Headline (Line 1)',
                                isDense: true,
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _subCtrl,
                              textDirection:
                                  _isRtl ? TextDirection.rtl : TextDirection.ltr,
                              style: const TextStyle(fontSize: 12),
                              decoration: const InputDecoration(
                                labelText: 'Highlight Banner (Line 2)',
                                isDense: true,
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _badgeCtrl,
                              textDirection:
                                  _isRtl ? TextDirection.rtl : TextDirection.ltr,
                              style: const TextStyle(fontSize: 12),
                              decoration: const InputDecoration(
                                labelText: 'Top-Left Badge (NEW! / اردو)',
                                isDense: true,
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                            const SizedBox(height: 8),
                            DropdownButtonFormField<String>(
                              value: _textAlignPos,
                              isDense: true,
                              decoration: const InputDecoration(
                                labelText: 'Text Position',
                                isDense: true,
                              ),
                              items: const [
                                DropdownMenuItem(
                                    value: 'bottom', child: Text('Bottom')),
                                DropdownMenuItem(
                                    value: 'center', child: Text('Center')),
                                DropdownMenuItem(
                                    value: 'top', child: Text('Top')),
                              ],
                              onChanged: (v) => setState(
                                  () => _textAlignPos = v ?? 'bottom'),
                            ),
                            const SizedBox(height: 8),
                            StudioCompactToggle(
                              label: 'Urdu / Right-to-Left (RTL)',
                              value: _isRtl,
                              activeColor: const Color(0xFFFACC15),
                              boxed: true,
                              onChanged: (v) => setState(() => _isRtl = v),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: StudioColorSwatchButton(
                                    label: 'Text',
                                    color: _textColor,
                                    onColorPicked: (c) =>
                                        setState(() => _textColor = c),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: StudioColorSwatchButton(
                                    label: 'Banner',
                                    color: _accentColor,
                                    onColorPicked: (c) =>
                                        setState(() => _accentColor = c),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            StudioColorSwatchButton(
                              label: 'Corner Badge Color',
                              color: _badgeColor,
                              onColorPicked: (c) =>
                                  setState(() => _badgeColor = c),
                            ),
                            const SizedBox(height: 8),
                            Text('Text Size: ${(_fontScale * 100).round()}%',
                                style: const TextStyle(
                                    fontSize: 10.5, color: Colors.white70)),
                            Slider(
                              value: _fontScale,
                              min: 0.6,
                              max: 1.6,
                              activeColor: const Color(0xFFFACC15),
                              onChanged: (v) => setState(() => _fontScale = v),
                            ),
                            Text(
                                'Color Pop / Contrast: ${(_contrastBoost * 100).round()}%',
                                style: const TextStyle(
                                    fontSize: 10.5, color: Colors.white70)),
                            Slider(
                              value: _contrastBoost,
                              min: 0.0,
                              max: 1.0,
                              activeColor: const Color(0xFF06B6D4),
                              onChanged: (v) =>
                                  setState(() => _contrastBoost = v),
                            ),
                            Text('Vignette: ${(_vignette * 100).round()}%',
                                style: const TextStyle(
                                    fontSize: 10.5, color: Colors.white70)),
                            Slider(
                              value: _vignette,
                              min: 0.0,
                              max: 1.0,
                              activeColor: const Color(0xFFA855F7),
                              onChanged: (v) => setState(() => _vignette = v),
                            ),
                            const SizedBox(height: 8),
                            ElevatedButton.icon(
                              onPressed: (_decodedFrame == null || _isSaving)
                                  ? null
                                  : _exportThumbnail,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFFACC15),
                                foregroundColor: Colors.black,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 11),
                              ),
                              icon: _isSaving
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.black,
                                      ),
                                    )
                                  : const Icon(Icons.download_rounded, size: 16),
                              label: Text(
                                _isSaving
                                    ? 'Saving HD Thumbnail...'
                                    : 'Save HD Thumbnail PNG (${_ratio == "9:16" ? "1080×1920" : "1280×720"})',
                                style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveThumbnailPainter extends CustomPainter {
  final void Function(Canvas canvas, Size size) paintFn;

  const _LiveThumbnailPainter({required this.paintFn});

  @override
  void paint(Canvas canvas, Size size) => paintFn(canvas, size);

  @override
  bool shouldRepaint(covariant _LiveThumbnailPainter oldDelegate) => true;
}
