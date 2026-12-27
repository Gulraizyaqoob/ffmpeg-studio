import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../services/ai_image_service.dart';
import '../services/ffmpeg_service.dart';
import 'color_picker_dialog.dart';

/// Represents an uploaded image or AI subject cutout layer placed on the thumbnail canvas.
class _ThumbImageLayer {
  final String id;
  String name;
  String filePath;
  ui.Image image;
  double x; // normalized 0.0..1.0 center X
  double y; // normalized 0.0..1.0 center Y
  double scale; // fraction of canvas height (0.15..1.6)
  double rotationDeg; // -45..+45
  double opacity; // 0.1..1.0
  bool flipX;
  bool aboveText; // false = behind headline, true = in front of headline (Text Behind Subject!)
  bool isCutout;
  double outlineWidth; // 0..18 px sticker outline around cutout
  Color outlineColor;

  _ThumbImageLayer({
    required this.id,
    required this.name,
    required this.filePath,
    required this.image,
    this.x = 0.72,
    this.y = 0.56,
    this.scale = 0.72,
    this.rotationDeg = 0.0,
    this.opacity = 1.0,
    this.flipX = false,
    this.aboveText = true,
    this.isCutout = false,
    this.outlineWidth = 0.0,
    this.outlineColor = const Color(0xFFFFFFFF),
  });
}

/// Interactive YouTube 16:9 & Reels/Shorts 9:16 Pro Thumbnail & Cover Frame Designer!
/// Features:
/// - Text Direction (Auto / Left-to-Right LTR / Right-to-Left RTL) & Alignment (Left / Center / Right)
/// - Full Font Picker (Windows + Pro Fonts + Custom .TTF/.OTF)
/// - Free Text & Badge Positioning (9-point quick grid, X/Y sliders, AND direct canvas drag)
/// - Multi-Image Upload + Background Image Swap + Layer Reordering + Above/Behind Text toggle
/// - 1-Click AI Subject Cutout (for uploaded images OR extracting the base video subject) + Cutout Glow Outline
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

  // Canvas aspect & background
  String _ratio = '16:9';
  late String _bgImagePath = widget.baseFramePath;
  ui.Image? _decodedFrame;

  // Sidebar tab: 0 = Text & Position, 1 = Images & Cutout, 2 = Style & FX
  int _sidebarTab = 0;

  // Text direction, alignment, font & position
  String _textDirectionMode = 'ltr'; // 'ltr' | 'rtl' | 'auto'
  TextAlign _textAlign = TextAlign.center;
  double _textX = 0.50; // normalized 0.05..0.95
  double _textY = 0.78; // normalized 0.08..0.92
  double _badgeX = 0.12; // normalized 0.04..0.96
  double _badgeY = 0.10; // normalized 0.04..0.96

  String _selectedFontName = 'Impact';
  String? _selectedFontPath;
  String? _loadedFontFamily;
  Map<String, String> _fontsMap = const {};

  // Text & background colors/effects
  Color _textColor = const Color(0xFFFFFFFF);
  Color _outlineColor = const Color(0xFF000000);
  Color _accentColor = const Color(0xFFFACC15);
  Color _accentTextColor = const Color(0xFF000000);
  Color _badgeColor = const Color(0xFFEF4444);
  double _fontScale = 1.0;
  double _outlineThickness = 12.0;
  double _vignette = 0.55;
  double _contrastBoost = 0.25;

  // Multi-image & AI Cutout layers
  final List<_ThumbImageLayer> _layers = [];
  String? _selectedLayerId;
  String _dragTarget = 'text'; // 'text' | 'badge' | 'layer'
  bool _isDraggingOnCanvas = false;

  // Hit rects in live preview coordinates for smooth direct drag
  Rect _lastTextBlockRect = Rect.zero;
  Rect _lastBadgeRect = Rect.zero;
  final Map<String, Rect> _lastLayerRects = {};

  // Async state
  bool _isSaving = false;
  bool _isRunningCutout = false;
  String _busyStatus = '';

  @override
  void initState() {
    super.initState();
    _ratio = widget.initialRatio == '9:16' ? '9:16' : '16:9';
    _initFonts();
    _loadBackgroundImage(_bgImagePath);
  }

  void _initFonts() {
    StudioFontManager.init();
    _fontsMap = Map<String, String>.from(StudioFontManager.availableFontsMap);
    // Prefer a bold display font if available on Windows
    const preferredOrder = [
      'Impact',
      'Arial Bold',
      'Segoe UI Bold',
      'Arial',
      'Segoe UI',
    ];
    String chosenName = _fontsMap.isNotEmpty ? _fontsMap.keys.first : 'Default';
    for (final pName in preferredOrder) {
      if (_fontsMap.containsKey(pName)) {
        chosenName = pName;
        break;
      }
    }
    _selectedFontName = chosenName;
    _selectedFontPath = _fontsMap[chosenName];
    if (_selectedFontPath != null) {
      _activateFontPath(_selectedFontPath!, chosenName);
    }
  }

  Future<void> _activateFontPath(String path, String displayName) async {
    final fam = await StudioFontManager.loadFontFamily(path);
    if (!mounted) return;
    setState(() {
      _selectedFontName = displayName;
      _selectedFontPath = path;
      _loadedFontFamily = fam;
    });
  }

  Future<void> _pickCustomFontFile() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Select Custom Font (.ttf / .otf)',
      type: FileType.custom,
      allowedExtensions: ['ttf', 'otf'],
    );
    final path = res?.files.single.path;
    if (path == null || !File(path).existsSync()) return;
    final name = p.basenameWithoutExtension(path).replaceAll('_', ' ');
    _fontsMap[name] = path;
    await _activateFontPath(path, name);
  }

  Future<void> _loadBackgroundImage(String filePath) async {
    try {
      final bytes = await File(filePath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (mounted) {
        final old = _decodedFrame;
        setState(() {
          _bgImagePath = filePath;
          _decodedFrame = frame.image;
        });
        old?.dispose();
      } else {
        frame.image.dispose();
      }
    } catch (_) {}
  }

  Future<ui.Image?> _decodeImageFile(String filePath) async {
    try {
      final bytes = await File(filePath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  Future<void> _replaceBackgroundImage() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Choose Background Image',
      type: FileType.image,
    );
    final path = res?.files.single.path;
    if (path != null && File(path).existsSync()) {
      await _loadBackgroundImage(path);
    }
  }

  Future<void> _addOverlayImages({bool autoCutout = false}) async {
    if (_isRunningCutout) return;
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: autoCutout
          ? 'Select Image(s) for AI Cutout'
          : 'Upload One or More Images to Thumbnail',
      type: FileType.image,
      allowMultiple: true,
    );
    if (res == null || res.files.isEmpty) return;

    final paths = res.files
        .map((f) => f.path)
        .whereType<String>()
        .where((pth) => File(pth).existsSync())
        .toList();
    if (paths.isEmpty) return;

    if (autoCutout) {
      setState(() {
        _isRunningCutout = true;
        _busyStatus = 'Running AI Subject Cutout...';
      });
    }

    try {
      for (int i = 0; i < paths.length; i++) {
        String targetPath = paths[i];
        bool cutoutApplied = false;

        if (autoCutout) {
          if (mounted) {
            setState(() {
              _busyStatus =
                  'AI Cutout (${i + 1}/${paths.length}): ${p.basename(targetPath)}...';
            });
          }
          targetPath = await AiImageService.smartSelectSubjectCutout(
            targetPath,
            onProgress: (msg, _) {
              if (mounted) setState(() => _busyStatus = msg);
            },
          );
          cutoutApplied = true;
        }

        final decoded = await _decodeImageFile(targetPath);
        if (decoded == null) continue;

        final layerIndex = _layers.length;
        // Stagger positions neatly when adding multiple images
        final initX = (0.72 - (layerIndex % 3) * 0.22).clamp(0.18, 0.85).toDouble();
        final initY = (0.55 + ((layerIndex ~/ 3) % 2) * 0.10).clamp(0.20, 0.82).toDouble();

        final layer = _ThumbImageLayer(
          id: 'img_${DateTime.now().microsecondsSinceEpoch}_$i',
          name: cutoutApplied
              ? 'Cutout: ${p.basenameWithoutExtension(paths[i])}'
              : p.basenameWithoutExtension(paths[i]),
          filePath: targetPath,
          image: decoded,
          x: initX,
          y: initY,
          scale: cutoutApplied ? 0.78 : 0.45,
          aboveText: cutoutApplied,
          isCutout: cutoutApplied,
          outlineWidth: cutoutApplied ? 8.0 : 0.0,
          outlineColor: const Color(0xFFFFFFFF),
        );

        if (mounted) {
          setState(() {
            _layers.add(layer);
            _selectedLayerId = layer.id;
            _dragTarget = 'layer';
            _sidebarTab = 1;
          });
        } else {
          decoded.dispose();
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Image / Cutout Error: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isRunningCutout = false;
          _busyStatus = '';
        });
      }
    }
  }

  Future<void> _cutoutBaseFrameSubject() async {
    if (_isRunningCutout || !File(_bgImagePath).existsSync()) return;
    setState(() {
      _isRunningCutout = true;
      _busyStatus = 'Extracting foreground subject cutout from background...';
    });
    try {
      final cutoutPath = await AiImageService.smartSelectSubjectCutout(
        _bgImagePath,
        onProgress: (msg, _) {
          if (mounted) setState(() => _busyStatus = msg);
        },
      );
      final decoded = await _decodeImageFile(cutoutPath);
      if (decoded == null) {
        throw Exception('Could not decode subject cutout PNG.');
      }
      final layer = _ThumbImageLayer(
        id: 'base_cutout_${DateTime.now().microsecondsSinceEpoch}',
        name: 'Subject Cutout (Base)',
        filePath: cutoutPath,
        image: decoded,
        x: 0.50,
        y: 0.50,
        scale: 1.0,
        aboveText: true,
        isCutout: true,
        outlineWidth: 6.0,
        outlineColor: const Color(0xFFFFFFFF),
      );
      if (mounted) {
        setState(() {
          _layers.add(layer);
          _selectedLayerId = layer.id;
          _dragTarget = 'layer';
          _sidebarTab = 1;
        });
      } else {
        decoded.dispose();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Subject Cutout Error: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isRunningCutout = false;
          _busyStatus = '';
        });
      }
    }
  }

  Future<void> _convertSelectedLayerToCutout() async {
    final layer = _selectedLayer;
    if (layer == null || _isRunningCutout) return;
    setState(() {
      _isRunningCutout = true;
      _busyStatus = 'Removing background from ${layer.name}...';
    });
    try {
      final cutoutPath = await AiImageService.smartSelectSubjectCutout(
        layer.filePath,
        onProgress: (msg, _) {
          if (mounted) setState(() => _busyStatus = msg);
        },
      );
      final decoded = await _decodeImageFile(cutoutPath);
      if (decoded == null) {
        throw Exception('Failed to decode cutout image.');
      }
      if (mounted) {
        final oldImg = layer.image;
        setState(() {
          layer.filePath = cutoutPath;
          layer.image = decoded;
          layer.isCutout = true;
          if (!layer.name.startsWith('Cutout:')) {
            layer.name = 'Cutout: ${layer.name}';
          }
          if (layer.outlineWidth < 1.0) {
            layer.outlineWidth = 8.0;
          }
        });
        oldImg.dispose();
      } else {
        decoded.dispose();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Remove BG Error: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isRunningCutout = false;
          _busyStatus = '';
        });
      }
    }
  }

  _ThumbImageLayer? get _selectedLayer {
    if (_selectedLayerId == null) return null;
    for (final l in _layers) {
      if (l.id == _selectedLayerId) return l;
    }
    return null;
  }

  void _deleteLayer(String id) {
    final idx = _layers.indexWhere((l) => l.id == id);
    if (idx < 0) return;
    final removed = _layers.removeAt(idx);
    removed.image.dispose();
    _lastLayerRects.remove(id);
    setState(() {
      if (_selectedLayerId == id) {
        _selectedLayerId = _layers.isNotEmpty ? _layers.last.id : null;
      }
    });
  }

  void _moveLayerOrder(String id, int delta) {
    final idx = _layers.indexWhere((l) => l.id == id);
    if (idx < 0) return;
    final next = (idx + delta).clamp(0, _layers.length - 1).toInt();
    if (next == idx) return;
    setState(() {
      final item = _layers.removeAt(idx);
      _layers.insert(next, item);
    });
  }

  TextDirection _resolveDirection(String text) {
    if (_textDirectionMode == 'rtl') return TextDirection.rtl;
    if (_textDirectionMode == 'ltr') return TextDirection.ltr;
    // Auto-detect Arabic/Urdu script
    final hasRtl = RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]')
        .hasMatch(text);
    return hasRtl ? TextDirection.rtl : TextDirection.ltr;
  }

  void _applyQuickTextPreset(double x, double y, TextAlign align) {
    setState(() {
      _textX = x;
      _textY = y;
      _textAlign = align;
      _dragTarget = 'text';
    });
  }

  @override
  void dispose() {
    _headlineCtrl.dispose();
    _subCtrl.dispose();
    _badgeCtrl.dispose();
    _decodedFrame?.dispose();
    for (final l in _layers) {
      l.image.dispose();
    }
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
        isPreview: false,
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

  void _paintImageLayer({
    required Canvas canvas,
    required Size size,
    required _ThumbImageLayer layer,
    required double unit,
    required bool isPreview,
  }) {
    final imgW = layer.image.width.toDouble();
    final imgH = layer.image.height.toDouble();
    if (imgW <= 0 || imgH <= 0) return;

    final drawH = size.height * layer.scale;
    final drawW = drawH * (imgW / imgH);
    final cx = size.width * layer.x;
    final cy = size.height * layer.y;

    final layerBounds = Rect.fromCenter(
      center: Offset(cx, cy),
      width: drawW,
      height: drawH,
    );
    if (isPreview) {
      _lastLayerRects[layer.id] = layerBounds;
    }

    canvas.save();
    canvas.translate(cx, cy);
    if (layer.rotationDeg.abs() > 0.01) {
      canvas.rotate(layer.rotationDeg * math.pi / 180.0);
    }
    if (layer.flipX) {
      canvas.scale(-1.0, 1.0);
    }

    final srcRect = Rect.fromLTWH(0, 0, imgW, imgH);
    final localDst = Rect.fromCenter(
      center: Offset.zero,
      width: drawW,
      height: drawH,
    );

    // Optional crisp sticker/cutout glow outline (popular YouTube thumbnail look)
    if (layer.outlineWidth > 0.5) {
      final rad = (layer.outlineWidth * unit).clamp(1.0, 26.0).toDouble();
      final outlinePaint = Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = ColorFilter.mode(
          layer.outlineColor.withOpacity(layer.opacity.clamp(0.0, 1.0).toDouble()),
          BlendMode.srcIn,
        );
      const steps = 12;
      for (int s = 0; s < steps; s++) {
        final angle = (2 * math.pi * s) / steps;
        final dx = math.cos(angle) * rad;
        final dy = math.sin(angle) * rad;
        canvas.drawImageRect(
          layer.image,
          srcRect,
          localDst.shift(Offset(dx, dy)),
          outlinePaint,
        );
      }
    }

    final imgPaint = Paint()
      ..filterQuality = FilterQuality.high
      ..color = Colors.white.withOpacity(layer.opacity.clamp(0.0, 1.0).toDouble());
    canvas.drawImageRect(layer.image, srcRect, localDst, imgPaint);

    // Subtle selection frame in preview only (never baked into exported PNG)
    if (isPreview && _dragTarget == 'layer' && _selectedLayerId == layer.id) {
      canvas.drawRect(
        localDst,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = const Color(0xFF22D3EE),
      );
    }
    canvas.restore();
  }

  void _paintThumbnail({
    required Canvas canvas,
    required Size size,
    required ui.Image frameImage,
    required bool isPreview,
  }) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    final unit = math.min(w, h) / 720.0;

    if (isPreview) {
      _lastLayerRects.clear();
    }

    // 1. Cover-fit background frame with contrast/vibrancy boost
    final imgW = frameImage.width.toDouble();
    final imgH = frameImage.height.toDouble();
    final scale = math.max(w / math.max(1.0, imgW), h / math.max(1.0, imgH));
    final drawW = imgW * scale;
    final drawH = imgH * scale;
    final dstRect =
        Rect.fromLTWH((w - drawW) * 0.5, (h - drawH) * 0.5, drawW, drawH);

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

    // 2. Cinema Vignette & Text Readability Scrim
    if (_vignette > 0.02) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            radius: 0.95,
            colors: [
              Colors.transparent,
              Colors.black
                  .withOpacity((_vignette * 0.85).clamp(0.0, 0.90).toDouble()),
            ],
            stops: const [0.42, 1.0],
          ).createShader(rect),
      );
    }
    final scrimGrad = _textY < 0.38
        ? LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black.withOpacity(0.72), Colors.transparent],
            stops: const [0.0, 0.55],
          )
        : LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [Colors.black.withOpacity(0.78), Colors.transparent],
            stops: const [0.0, 0.58],
          );
    canvas.drawRect(rect, Paint()..shader = scrimGrad.createShader(rect));

    // 3. Image / Cutout layers placed BEHIND text
    for (final layer in _layers.where((l) => !l.aboveText)) {
      _paintImageLayer(
        canvas: canvas,
        size: size,
        layer: layer,
        unit: unit,
        isPreview: isPreview,
      );
    }

    // 4. Headline + Highlight Banner (with custom Font, Direction, Alignment & Free X/Y!)
    final headTxt = _headlineCtrl.text.trim();
    final subTxt = _subCtrl.text.trim();
    final maxW = w * 0.88;
    final headDir = _resolveDirection(headTxt);
    final subDir = _resolveDirection(subTxt);
    final bool headIsRtl = headDir == TextDirection.rtl;
    final bool subIsRtl = subDir == TextDirection.rtl;
    final fontFam = _loadedFontFamily;

    TextPainter? headFill;
    TextPainter? headStroke;
    if (headTxt.isNotEmpty) {
      final fSize = (86.0 * _fontScale * unit).clamp(22.0, 230.0).toDouble();
      final strokeW =
          (_outlineThickness * unit).clamp(0.0, 28.0).toDouble();
      if (strokeW > 0.2) {
        headStroke = TextPainter(
          text: TextSpan(
            text: headTxt,
            style: TextStyle(
              fontFamily: fontFam,
              fontSize: fSize,
              fontWeight: FontWeight.w900,
              height: headIsRtl ? 1.38 : 1.06,
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = strokeW
                ..strokeJoin = StrokeJoin.round
                ..color = _outlineColor,
            ),
          ),
          textAlign: _textAlign,
          textDirection: headDir,
        )..layout(maxWidth: maxW);
      }

      headFill = TextPainter(
        text: TextSpan(
          text: headTxt,
          style: TextStyle(
            fontFamily: fontFam,
            fontSize: fSize,
            fontWeight: FontWeight.w900,
            height: headIsRtl ? 1.38 : 1.06,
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
        textAlign: _textAlign,
        textDirection: headDir,
      )..layout(maxWidth: maxW);
    }

    TextPainter? subTp;
    if (subTxt.isNotEmpty) {
      final sf = (40.0 * _fontScale * unit).clamp(14.0, 120.0).toDouble();
      subTp = TextPainter(
        text: TextSpan(
          text: subTxt,
          style: TextStyle(
            fontFamily: fontFam,
            fontSize: sf,
            fontWeight: FontWeight.w900,
            color: _accentTextColor,
            height: subIsRtl ? 1.38 : 1.15,
          ),
        ),
        textAlign: _textAlign,
        textDirection: subDir,
      )..layout(maxWidth: maxW * 0.92);
    }

    final double headW = headFill?.width ?? 0.0;
    final double headH = headFill?.height ?? 0.0;
    final double padX = 24.0 * unit;
    final double padY = 10.0 * unit;
    final double subBoxW = subTp != null ? (subTp.width + padX * 2) : 0.0;
    final double subBoxH = subTp != null ? (subTp.height + padY * 2) : 0.0;
    final double gap =
        (headFill != null && subTp != null) ? (14.0 * unit) : 0.0;
    final double totalW = math.max(headW, subBoxW);
    final double totalH = headH + gap + subBoxH;

    if (totalW > 0 && totalH > 0) {
      final anchorX = w * _textX;
      final centerY = h * _textY;

      double blockLeft;
      if (_textAlign == TextAlign.left) {
        blockLeft = anchorX;
      } else if (_textAlign == TextAlign.right) {
        blockLeft = anchorX - totalW;
      } else {
        blockLeft = anchorX - totalW * 0.5;
      }
      final double maxLeft = math.max(8.0 * unit, w - totalW - 8.0 * unit);
      blockLeft = blockLeft.clamp(8.0 * unit, maxLeft).toDouble();

      double startY = centerY - totalH * 0.5;
      final double maxTop = math.max(8.0 * unit, h - totalH - 8.0 * unit);
      startY = startY.clamp(8.0 * unit, maxTop).toDouble();

      final blockRect = Rect.fromLTWH(blockLeft, startY, totalW, totalH);
      if (isPreview) {
        _lastTextBlockRect = blockRect;
      }

      if (headFill != null) {
        double hx;
        if (_textAlign == TextAlign.left) {
          hx = blockLeft;
        } else if (_textAlign == TextAlign.right) {
          hx = blockLeft + (totalW - headW);
        } else {
          hx = blockLeft + (totalW - headW) * 0.5;
        }
        if (headStroke != null) {
          headStroke.paint(canvas, Offset(hx, startY));
        }
        headFill.paint(canvas, Offset(hx, startY));
      }

      if (subTp != null) {
        double bx;
        if (_textAlign == TextAlign.left) {
          bx = blockLeft;
        } else if (_textAlign == TextAlign.right) {
          bx = blockLeft + (totalW - subBoxW);
        } else {
          bx = blockLeft + (totalW - subBoxW) * 0.5;
        }
        final sy = startY + headH + gap;
        final sRect = Rect.fromLTWH(bx, sy, subBoxW, subBoxH);
        canvas.drawRRect(
          RRect.fromRectAndRadius(sRect, Radius.circular(12.0 * unit)),
          Paint()..color = _accentColor,
        );
        subTp.paint(canvas, Offset(bx + padX, sy + padY));
      }

      if (isPreview && _dragTarget == 'text' && _isDraggingOnCanvas) {
        canvas.drawRect(
          blockRect.inflate(6),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8
            ..color = const Color(0xFFFACC15),
        );
      }
    } else if (isPreview) {
      _lastTextBlockRect = Rect.zero;
    }

    // 5. Image / Cutout layers placed ABOVE text (e.g. Text Behind Subject!)
    for (final layer in _layers.where((l) => l.aboveText)) {
      _paintImageLayer(
        canvas: canvas,
        size: size,
        layer: layer,
        unit: unit,
        isPreview: isPreview,
      );
    }

    // 6. Movable Viral Badge (always on top, draggable anywhere!)
    final badgeTxt = _badgeCtrl.text.trim();
    if (badgeTxt.isNotEmpty) {
      final badgeDir = _resolveDirection(badgeTxt);
      final badgeIsRtl = badgeDir == TextDirection.rtl;
      final bTp = TextPainter(
        text: TextSpan(
          text: badgeTxt,
          style: TextStyle(
            fontFamily: fontFam,
            fontSize: (32.0 * unit).clamp(13.0, 80.0).toDouble(),
            fontWeight: FontWeight.w900,
            color: Colors.white,
            letterSpacing: badgeIsRtl ? 0.0 : 1.3,
          ),
        ),
        textDirection: badgeDir,
      )..layout();
      final padH = 20.0 * unit;
      final padV = 9.0 * unit;
      final bw = bTp.width + padH * 2;
      final bh = bTp.height + padV * 2;
      final bx = (w * _badgeX - bw * 0.5)
          .clamp(10.0 * unit, math.max(10.0 * unit, w - bw - 10.0 * unit))
          .toDouble();
      final by = (h * _badgeY - bh * 0.5)
          .clamp(10.0 * unit, math.max(10.0 * unit, h - bh - 10.0 * unit))
          .toDouble();
      final bRect = Rect.fromLTWH(bx, by, bw, bh);
      if (isPreview) {
        _lastBadgeRect = bRect;
      }

      canvas.drawRRect(
        RRect.fromRectAndRadius(bRect, Radius.circular(14.0 * unit)),
        Paint()..color = _badgeColor,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(bRect, Radius.circular(14.0 * unit)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2 * unit
          ..color = Colors.white,
      );
      bTp.paint(canvas, Offset(bRect.left + padH, bRect.top + padV));

      if (isPreview && _dragTarget == 'badge' && _isDraggingOnCanvas) {
        canvas.drawRect(
          bRect.inflate(5),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8
            ..color = const Color(0xFFF87171),
        );
      }
    } else if (isPreview) {
      _lastBadgeRect = Rect.zero;
    }
  }

  void _handleCanvasPanStart(Offset localPos) {
    // Hit test top-down: Badge -> Above-Text Layers -> Text Block -> Behind-Text Layers
    if (_lastBadgeRect.inflate(8).contains(localPos)) {
      setState(() {
        _dragTarget = 'badge';
        _isDraggingOnCanvas = true;
      });
      return;
    }

    for (final layer in _layers.where((l) => l.aboveText).toList().reversed) {
      final r = _lastLayerRects[layer.id];
      if (r != null && r.contains(localPos)) {
        setState(() {
          _selectedLayerId = layer.id;
          _dragTarget = 'layer';
          _isDraggingOnCanvas = true;
          _sidebarTab = 1;
        });
        return;
      }
    }

    if (_lastTextBlockRect.inflate(10).contains(localPos)) {
      setState(() {
        _dragTarget = 'text';
        _isDraggingOnCanvas = true;
      });
      return;
    }

    for (final layer in _layers.where((l) => !l.aboveText).toList().reversed) {
      final r = _lastLayerRects[layer.id];
      if (r != null && r.contains(localPos)) {
        setState(() {
          _selectedLayerId = layer.id;
          _dragTarget = 'layer';
          _isDraggingOnCanvas = true;
          _sidebarTab = 1;
        });
        return;
      }
    }

    // Default to dragging text if tapping open area
    setState(() {
      _dragTarget = 'text';
      _isDraggingOnCanvas = true;
    });
  }

  void _handleCanvasPanUpdate(DragUpdateDetails d, Size canvasSize) {
    if (canvasSize.width <= 0 || canvasSize.height <= 0) return;
    final dx = d.delta.dx / canvasSize.width;
    final dy = d.delta.dy / canvasSize.height;
    setState(() {
      if (_dragTarget == 'badge') {
        _badgeX = (_badgeX + dx).clamp(0.04, 0.96).toDouble();
        _badgeY = (_badgeY + dy).clamp(0.04, 0.96).toDouble();
      } else if (_dragTarget == 'layer') {
        final layer = _selectedLayer;
        if (layer != null) {
          layer.x = (layer.x + dx).clamp(0.02, 0.98).toDouble();
          layer.y = (layer.y + dy).clamp(0.02, 0.98).toDouble();
        }
      } else {
        _textX = (_textX + dx).clamp(0.04, 0.96).toDouble();
        _textY = (_textY + dy).clamp(0.06, 0.94).toDouble();
      }
    });
  }

  Widget _buildSidebarTabBtn(int idx, IconData icon, String label) {
    final active = _sidebarTab == idx;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _sidebarTab = idx),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFFFACC15).withAlpha(32)
                : const Color(0xFF111827),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: active ? const Color(0xFFFACC15) : Colors.white12,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 13,
                color: active ? const Color(0xFFFACC15) : Colors.white60,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: active ? FontWeight.bold : FontWeight.w500,
                    color: active ? const Color(0xFFFDE047) : Colors.white70,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTextAndPositionTab() {
    final activeDir = _resolveDirection(_headlineCtrl.text);
    final fontNames = _fontsMap.keys.toList();
    if (!fontNames.contains(_selectedFontName)) {
      fontNames.insert(0, _selectedFontName);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _headlineCtrl,
          maxLines: 2,
          textDirection: activeDir,
          style: const TextStyle(fontSize: 12),
          decoration: const InputDecoration(
            labelText: 'Big Headline (Line 1)',
            isDense: true,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 7),
        TextField(
          controller: _subCtrl,
          textDirection: _resolveDirection(_subCtrl.text),
          style: const TextStyle(fontSize: 12),
          decoration: const InputDecoration(
            labelText: 'Highlight Banner (Line 2)',
            isDense: true,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 7),
        TextField(
          controller: _badgeCtrl,
          textDirection: _resolveDirection(_badgeCtrl.text),
          style: const TextStyle(fontSize: 12),
          decoration: const InputDecoration(
            labelText: 'Corner Badge (NEW! / اردو)',
            isDense: true,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 9),

        // Text Direction: Left-to-Right / Right-to-Left / Auto
        const Text(
          'Text Direction (LTR / RTL)',
          style: TextStyle(fontSize: 10.5, color: Colors.white70),
        ),
        const SizedBox(height: 4),
        SegmentedButton<String>(
          style: ButtonStyle(
            visualDensity: VisualDensity.compact,
            textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 10.5)),
          ),
          segments: const [
            ButtonSegment(value: 'ltr', label: Text('Left → Right')),
            ButtonSegment(value: 'rtl', label: Text('Right → Left')),
            ButtonSegment(value: 'auto', label: Text('Auto')),
          ],
          selected: {_textDirectionMode},
          onSelectionChanged: (s) =>
              setState(() => _textDirectionMode = s.first),
        ),
        const SizedBox(height: 8),

        // Text Alignment: Left / Center / Right
        const Text(
          'Text Alignment',
          style: TextStyle(fontSize: 10.5, color: Colors.white70),
        ),
        const SizedBox(height: 4),
        SegmentedButton<TextAlign>(
          style: ButtonStyle(
            visualDensity: VisualDensity.compact,
            textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 10.5)),
          ),
          segments: const [
            ButtonSegment(
              value: TextAlign.left,
              icon: Icon(Icons.format_align_left_rounded, size: 14),
              label: Text('Left'),
            ),
            ButtonSegment(
              value: TextAlign.center,
              icon: Icon(Icons.format_align_center_rounded, size: 14),
              label: Text('Center'),
            ),
            ButtonSegment(
              value: TextAlign.right,
              icon: Icon(Icons.format_align_right_rounded, size: 14),
              label: Text('Right'),
            ),
          ],
          selected: {_textAlign},
          onSelectionChanged: (s) => setState(() => _textAlign = s.first),
        ),
        const SizedBox(height: 9),

        // Font Picker + Custom .TTF/.OTF Upload
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _selectedFontName,
                isExpanded: true,
                isDense: true,
                decoration: const InputDecoration(
                  labelText: 'Text Font',
                  isDense: true,
                ),
                items: fontNames
                    .map(
                      (fn) => DropdownMenuItem(
                        value: fn,
                        child: Text(
                          fn,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  final path = _fontsMap[v];
                  if (path != null) {
                    _activateFontPath(path, v);
                  } else {
                    setState(() => _selectedFontName = v);
                  }
                },
              ),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: _pickCustomFontFile,
              style: OutlinedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                minimumSize: Size.zero,
              ),
              icon: const Icon(Icons.font_download_rounded, size: 14),
              label: const Text('+ TTF', style: TextStyle(fontSize: 10.5)),
            ),
          ],
        ),
        const SizedBox(height: 9),

        // 9-Point Quick Text Position Grid
        const Text(
          'Quick Text Position (or Drag Directly on Preview)',
          style: TextStyle(fontSize: 10.5, color: Colors.white70),
        ),
        const SizedBox(height: 5),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 4,
          mainAxisSpacing: 4,
          childAspectRatio: 3.1,
          children: [
            _posChip('Top Left', 0.06, 0.22, TextAlign.left),
            _posChip('Top Center', 0.50, 0.22, TextAlign.center),
            _posChip('Top Right', 0.94, 0.22, TextAlign.right),
            _posChip('Mid Left', 0.06, 0.50, TextAlign.left),
            _posChip('Center', 0.50, 0.50, TextAlign.center),
            _posChip('Mid Right', 0.94, 0.50, TextAlign.right),
            _posChip('Bottom Left', 0.06, 0.78, TextAlign.left),
            _posChip('Bottom Center', 0.50, 0.78, TextAlign.center),
            _posChip('Bottom Right', 0.94, 0.78, TextAlign.right),
          ],
        ),
        const SizedBox(height: 6),

        // Fine X / Y Position Sliders
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Text X: ${(_textX * 100).round()}%',
                      style: const TextStyle(
                          fontSize: 10, color: Colors.white70)),
                  Slider(
                    value: _textX,
                    min: 0.04,
                    max: 0.96,
                    activeColor: const Color(0xFFFACC15),
                    onChanged: (v) => setState(() => _textX = v),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Text Y: ${(_textY * 100).round()}%',
                      style: const TextStyle(
                          fontSize: 10, color: Colors.white70)),
                  Slider(
                    value: _textY,
                    min: 0.06,
                    max: 0.94,
                    activeColor: const Color(0xFFFACC15),
                    onChanged: (v) => setState(() => _textY = v),
                  ),
                ],
              ),
            ),
          ],
        ),
        Text('Text Size: ${(_fontScale * 100).round()}%',
            style: const TextStyle(fontSize: 10.5, color: Colors.white70)),
        Slider(
          value: _fontScale,
          min: 0.5,
          max: 1.8,
          activeColor: const Color(0xFFFACC15),
          onChanged: (v) => setState(() => _fontScale = v),
        ),
      ],
    );
  }

  Widget _posChip(String label, double x, double y, TextAlign align) {
    final isClose =
        (_textX - x).abs() < 0.08 && (_textY - y).abs() < 0.08 && _textAlign == align;
    return InkWell(
      onTap: () => _applyQuickTextPreset(x, y, align),
      borderRadius: BorderRadius.circular(5),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isClose
              ? const Color(0xFFFACC15).withAlpha(42)
              : const Color(0xFF111827),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: isClose ? const Color(0xFFFACC15) : Colors.white12,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: isClose ? FontWeight.bold : FontWeight.normal,
            color: isClose ? const Color(0xFFFDE047) : Colors.white70,
          ),
        ),
      ),
    );
  }

  Widget _buildImagesAndCutoutTab() {
    final sel = _selectedLayer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Upload Multiple Images & AI Cutout Action Buttons
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _isRunningCutout
                    ? null
                    : () => _addOverlayImages(autoCutout: false),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                ),
                icon: const Icon(Icons.add_photo_alternate_rounded, size: 15),
                label: const Text('+ Add Images',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _isRunningCutout
                    ? null
                    : () => _addOverlayImages(autoCutout: true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF7C3AED),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                ),
                icon: const Icon(Icons.content_cut_rounded, size: 15),
                label: const Text('+ Add Cutout',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _isRunningCutout ? null : _cutoutBaseFrameSubject,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
                icon: const Icon(Icons.auto_fix_high_rounded,
                    size: 14, color: Color(0xFFC084FC)),
                label: const Text('Cutout BG Subject',
                    style: TextStyle(fontSize: 10)),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _isRunningCutout ? null : _replaceBackgroundImage,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
                icon: const Icon(Icons.wallpaper_rounded,
                    size: 14, color: Color(0xFF38BDF8)),
                label: const Text('Change BG Photo',
                    style: TextStyle(fontSize: 10)),
              ),
            ),
          ],
        ),

        if (_bgImagePath != widget.baseFramePath) ...[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => _loadBackgroundImage(widget.baseFramePath),
              icon: const Icon(Icons.restore_rounded, size: 13),
              label: const Text('Reset to Video Frame',
                  style: TextStyle(fontSize: 10)),
            ),
          ),
        ],

        if (_isRunningCutout) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF4C1D95).withAlpha(90),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFA855F7)),
            ),
            child: Row(
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _busyStatus.isNotEmpty
                        ? _busyStatus
                        : 'Processing AI Cutout...',
                    style:
                        const TextStyle(fontSize: 10.5, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 8),
        Text(
          'Uploaded Images & Cutout Layers (${_layers.length})',
          style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.bold,
              color: Colors.white70),
        ),
        const SizedBox(height: 4),

        if (_layers.isEmpty)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF111827),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: Colors.white12),
            ),
            child: const Text(
              'No extra images added yet.\nUse "+ Add Images" to upload multiple photos or "+ Add Cutout" to automatically remove backgrounds & place cutouts above or behind your headline!',
              style: TextStyle(fontSize: 10.5, color: Colors.white60, height: 1.4),
            ),
          )
        else ...[
          for (int i = _layers.length - 1; i >= 0; i--) ...[
            Builder(builder: (_) {
              final l = _layers[i];
              final isSel = l.id == _selectedLayerId;
              return InkWell(
                onTap: () => setState(() {
                  _selectedLayerId = l.id;
                  _dragTarget = 'layer';
                }),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                  decoration: BoxDecoration(
                    color: isSel
                        ? const Color(0xFF06B6D4).withAlpha(36)
                        : const Color(0xFF111827),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isSel ? const Color(0xFF22D3EE) : Colors.white12,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        l.isCutout
                            ? Icons.content_cut_rounded
                            : Icons.image_rounded,
                        size: 14,
                        color: l.isCutout
                            ? const Color(0xFFC084FC)
                            : const Color(0xFF38BDF8),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white),
                            ),
                            Text(
                              l.aboveText ? 'Above Text' : 'Behind Text',
                              style: const TextStyle(
                                  fontSize: 9, color: Colors.white54),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Move Layer Up',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                            minWidth: 24, minHeight: 24),
                        onPressed: () => _moveLayerOrder(l.id, 1),
                        icon: const Icon(Icons.arrow_upward_rounded, size: 13),
                      ),
                      IconButton(
                        tooltip: 'Move Layer Down',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                            minWidth: 24, minHeight: 24),
                        onPressed: () => _moveLayerOrder(l.id, -1),
                        icon:
                            const Icon(Icons.arrow_downward_rounded, size: 13),
                      ),
                      IconButton(
                        tooltip: 'Delete Layer',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                            minWidth: 24, minHeight: 24),
                        onPressed: () => _deleteLayer(l.id),
                        icon: const Icon(Icons.delete_outline_rounded,
                            size: 14, color: Colors.redAccent),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ],

        // Selected Image / Cutout Controls
        if (sel != null) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF22D3EE).withAlpha(90)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Selected: ${sel.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF67E8F9)),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _isRunningCutout
                          ? null
                          : _convertSelectedLayerToCutout,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        minimumSize: Size.zero,
                      ),
                      icon: const Icon(Icons.content_cut_rounded,
                          size: 12, color: Color(0xFFC084FC)),
                      label: const Text('Remove BG',
                          style: TextStyle(
                              fontSize: 10, color: Color(0xFFD8B4FE))),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Above Text',
                        value: sel.aboveText,
                        activeColor: const Color(0xFF22D3EE),
                        boxed: true,
                        onChanged: (v) => setState(() => sel.aboveText = v),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Flip H',
                        value: sel.flipX,
                        activeColor: const Color(0xFFA855F7),
                        boxed: true,
                        onChanged: (v) => setState(() => sel.flipX = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text('Size: ${(sel.scale * 100).round()}%',
                    style:
                        const TextStyle(fontSize: 10, color: Colors.white70)),
                Slider(
                  value: sel.scale,
                  min: 0.12,
                  max: 1.60,
                  activeColor: const Color(0xFF22D3EE),
                  onChanged: (v) => setState(() => sel.scale = v),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('X: ${(sel.x * 100).round()}%',
                              style: const TextStyle(
                                  fontSize: 10, color: Colors.white70)),
                          Slider(
                            value: sel.x,
                            min: 0.02,
                            max: 0.98,
                            activeColor: const Color(0xFF22D3EE),
                            onChanged: (v) => setState(() => sel.x = v),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Y: ${(sel.y * 100).round()}%',
                              style: const TextStyle(
                                  fontSize: 10, color: Colors.white70)),
                          Slider(
                            value: sel.y,
                            min: 0.02,
                            max: 0.98,
                            activeColor: const Color(0xFF22D3EE),
                            onChanged: (v) => setState(() => sel.y = v),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Rotate: ${sel.rotationDeg.round()}°',
                              style: const TextStyle(
                                  fontSize: 10, color: Colors.white70)),
                          Slider(
                            value: sel.rotationDeg,
                            min: -45.0,
                            max: 45.0,
                            activeColor: const Color(0xFFA855F7),
                            onChanged: (v) =>
                                setState(() => sel.rotationDeg = v),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Opacity: ${(sel.opacity * 100).round()}%',
                              style: const TextStyle(
                                  fontSize: 10, color: Colors.white70)),
                          Slider(
                            value: sel.opacity,
                            min: 0.1,
                            max: 1.0,
                            activeColor: const Color(0xFF34D399),
                            onChanged: (v) => setState(() => sel.opacity = v),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              'Cutout Outline: ${sel.outlineWidth.round()}px',
                              style: const TextStyle(
                                  fontSize: 10, color: Colors.white70)),
                          Slider(
                            value: sel.outlineWidth,
                            min: 0.0,
                            max: 18.0,
                            activeColor: const Color(0xFFFACC15),
                            onChanged: (v) =>
                                setState(() => sel.outlineWidth = v),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Border',
                        color: sel.outlineColor,
                        onColorPicked: (c) =>
                            setState(() => sel.outlineColor = c),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildStyleAndFxTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: StudioColorSwatchButton(
                label: 'Headline Color',
                color: _textColor,
                onColorPicked: (c) => setState(() => _textColor = c),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: StudioColorSwatchButton(
                label: 'Outline Color',
                color: _outlineColor,
                onColorPicked: (c) => setState(() => _outlineColor = c),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: StudioColorSwatchButton(
                label: 'Banner Fill',
                color: _accentColor,
                onColorPicked: (c) => setState(() => _accentColor = c),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: StudioColorSwatchButton(
                label: 'Banner Text',
                color: _accentTextColor,
                onColorPicked: (c) => setState(() => _accentTextColor = c),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        StudioColorSwatchButton(
          label: 'Corner Badge Color',
          color: _badgeColor,
          onColorPicked: (c) => setState(() => _badgeColor = c),
        ),
        const SizedBox(height: 8),
        Text('Headline Outline Thickness: ${_outlineThickness.round()}px',
            style: const TextStyle(fontSize: 10.5, color: Colors.white70)),
        Slider(
          value: _outlineThickness,
          min: 0.0,
          max: 24.0,
          activeColor: const Color(0xFFFACC15),
          onChanged: (v) => setState(() => _outlineThickness = v),
        ),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Badge X: ${(_badgeX * 100).round()}%',
                      style: const TextStyle(
                          fontSize: 10, color: Colors.white70)),
                  Slider(
                    value: _badgeX,
                    min: 0.04,
                    max: 0.96,
                    activeColor: const Color(0xFFEF4444),
                    onChanged: (v) => setState(() => _badgeX = v),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Badge Y: ${(_badgeY * 100).round()}%',
                      style: const TextStyle(
                          fontSize: 10, color: Colors.white70)),
                  Slider(
                    value: _badgeY,
                    min: 0.04,
                    max: 0.96,
                    activeColor: const Color(0xFFEF4444),
                    onChanged: (v) => setState(() => _badgeY = v),
                  ),
                ],
              ),
            ),
          ],
        ),
        Text('Color Pop / Contrast: ${(_contrastBoost * 100).round()}%',
            style: const TextStyle(fontSize: 10.5, color: Colors.white70)),
        Slider(
          value: _contrastBoost,
          min: 0.0,
          max: 1.0,
          activeColor: const Color(0xFF06B6D4),
          onChanged: (v) => setState(() => _contrastBoost = v),
        ),
        Text('Vignette: ${(_vignette * 100).round()}%',
            style: const TextStyle(fontSize: 10.5, color: Colors.white70)),
        Slider(
          value: _vignette,
          min: 0.0,
          max: 1.0,
          activeColor: const Color(0xFFA855F7),
          onChanged: (v) => setState(() => _vignette = v),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final aspect = _ratio == '9:16' ? (9.0 / 16.0) : (16.0 / 9.0);

    return Dialog(
      backgroundColor: th.bgPanel,
      insetPadding: const EdgeInsets.all(16),
      child: SizedBox(
        width: 1080,
        height: 700,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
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
                    // Live Draggable Thumbnail Canvas Preview
                    Expanded(
                      flex: 6,
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF060913),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: Column(
                          children: [
                            Expanded(
                              child: Center(
                                child: _decodedFrame == null
                                    ? const CircularProgressIndicator()
                                    : AspectRatio(
                                        aspectRatio: aspect,
                                        child: LayoutBuilder(
                                          builder: (ctx, constraints) {
                                            final canvasSize = Size(
                                              constraints.maxWidth,
                                              constraints.maxHeight,
                                            );
                                            return GestureDetector(
                                              onPanStart: (d) =>
                                                  _handleCanvasPanStart(
                                                      d.localPosition),
                                              onPanUpdate: (d) =>
                                                  _handleCanvasPanUpdate(
                                                      d, canvasSize),
                                              onPanEnd: (_) => setState(() =>
                                                  _isDraggingOnCanvas = false),
                                              child: MouseRegion(
                                                cursor:
                                                    SystemMouseCursors.move,
                                                child: ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                  child: CustomPaint(
                                                    size: canvasSize,
                                                    painter:
                                                        _LiveThumbnailPainter(
                                                      paintFn: (c, s) =>
                                                          _paintThumbnail(
                                                        canvas: c,
                                                        size: s,
                                                        frameImage:
                                                            _decodedFrame!,
                                                        isPreview: true,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Tip: Drag Headline, Badge, or any uploaded Image / Cutout directly on the canvas to reposition!',
                              style: TextStyle(
                                  fontSize: 10, color: Colors.white54),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Right Controls Sidebar (3 Clean Tabs + Fixed Save Button)
                    Expanded(
                      flex: 4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              _buildSidebarTabBtn(
                                  0, Icons.text_fields_rounded, 'Text & Pos'),
                              const SizedBox(width: 5),
                              _buildSidebarTabBtn(
                                  1, Icons.layers_rounded, 'Images (${_layers.length})'),
                              const SizedBox(width: 5),
                              _buildSidebarTabBtn(
                                  2, Icons.palette_rounded, 'Style & FX'),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Expanded(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.only(right: 2),
                              child: _sidebarTab == 0
                                  ? _buildTextAndPositionTab()
                                  : _sidebarTab == 1
                                      ? _buildImagesAndCutoutTab()
                                      : _buildStyleAndFxTab(),
                            ),
                          ),
                          const SizedBox(height: 8),
                          ElevatedButton.icon(
                            onPressed:
                                (_decodedFrame == null || _isSaving || _isRunningCutout)
                                    ? null
                                    : _exportThumbnail,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFFACC15),
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(vertical: 11),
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
                                  fontSize: 11.5, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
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
