// Image Studio Pro — lib/widgets/image_editor_studio.dart (Verified Clean Build)
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import '../models/text_style_presets.dart';
import '../services/ai_image_service.dart';
import '../services/ai_tools_service.dart';
import '../services/ffmpeg_service.dart';
import '../services/project_recovery_service.dart';
import 'color_picker_dialog.dart';
import 'image_studio_pro_tools.dart';
import 'image_studio_stock_panel.dart';
import 'image_studio_extra_tools.dart';

/// Active Photoshop-style tool inside ImageEditorStudio
enum PsTool {
  move,       // V - Select, move, scale, rotate layers
  marquee,    // M - Rectangular / Elliptical selection
  brush,      // B - Paint brush OR Mask brush (Black=Hide, White=Reveal)
  eraser,     // E - Paint eraser OR Non-destructive Mask hide brush
  pen,        // P - Classic Pen Tool (click = corner, drag = Bezier handles, click start = close)
  curvature,  // Shift+P - Curvature Pen Tool (auto smooth curves + drag any segment to bend!)
  shape,      // U - Rectangle, Rounded Rect, Circle, Line, Arrow, Star
  gradient,     // G - Drag-to-draw Linear or Radial Gradient layer
  text,         // T - Horizontal Type Tool (Click/Drag on canvas to type & select!)
  verticalText, // Shift+T - Vertical Type Tool (Top-to-Bottom stacked text)
  crop,         // C - 4-side Crop + Aspect Locks
  hand,       // H - Pan zoomed canvas
  magicWand,   // W - Magic Wand Selection (Tolerance + Contiguous)
  lasso,       // L - Freehand Lasso Selection
  cloneStamp,  // S - Clone Stamp (Alt+Click source, paint to clone)
  spotHealing, // J - Spot Healing Brush (Instant offline blemish/wire removal)
  paintBucket, // K - Paint Bucket Flood Fill (Tolerance + Contiguous)
  blurBrush,   // R - Local Blur / Sharpen Brush
  dodge,       // O - Dodge Tool (Brighten / Highlights Brush)
  burn,        // Shift+O - Burn Tool (Darken / Shadows Brush)
  sponge,      // Shift+S - Sponge Tool (Saturate / Desaturate Brush)
  smudge,      // N - Smudge Tool (Finger Blend / Smooth Brush)
  frame,       // F - Clipping Frame Placeholder Tool
  measure,     // Shift+I - Ruler / Measure & Straighten Tool
  eyedropper,  // I - Sample exact pixel color from canvas
  zoom,        // Z - Click = Zoom In, Shift+Click = Zoom Out
}

/// One Anchor Node for Pen Tool (P) & Curvature Pen Tool (Shift+P)
class PsPenNode {
  Offset pos;
  Offset? handleIn;   // Relative offset from pos (null = auto smooth or corner)
  Offset? handleOut;  // Relative offset from pos (null = auto smooth or corner)
  bool isSmooth;      // true = Curvature smooth curve, false = sharp corner

  PsPenNode({
    required this.pos,
    this.handleIn,
    this.handleOut,
    this.isSmooth = false,
  });

  PsPenNode copy() => PsPenNode(
        pos: pos,
        handleIn: handleIn,
        handleOut: handleOut,
        isSmooth: isSmooth,
      );
}

/// Shared Smooth Cubic Bezier / Catmull-Rom Path Builder for Pen & Curvature Tools
class PsPenPathHelper {
  static ({Offset c1, Offset c2}) segmentControls(
    List<PsPenNode> nodes,
    int i,
    int j,
    bool closed,
  ) {
    final n = nodes.length;
    final a = nodes[i];
    final b = nodes[j];

    Offset c1;
    if (a.handleOut != null) {
      c1 = a.pos + a.handleOut!;
    } else if (a.isSmooth && n >= 2) {
      final prevIdx = i > 0 ? i - 1 : (closed ? n - 1 : i);
      final prevPos = nodes[prevIdx].pos;
      final tangent = (b.pos - prevPos) * (1.0 / 6.0);
      c1 = a.pos + tangent;
    } else {
      c1 = Offset.lerp(a.pos, b.pos, 1.0 / 3.0)!;
    }

    Offset c2;
    if (b.handleIn != null) {
      c2 = b.pos + b.handleIn!;
    } else if (b.isSmooth && n >= 2) {
      final nextIdx = j + 1 < n ? j + 1 : (closed ? 0 : j);
      final nextPos = nodes[nextIdx].pos;
      final tangent = (nextPos - a.pos) * (1.0 / 6.0);
      c2 = b.pos - tangent;
    } else {
      c2 = Offset.lerp(a.pos, b.pos, 2.0 / 3.0)!;
    }

    return (c1: c1, c2: c2);
  }

  static Path buildUiPath(List<PsPenNode> nodes, {required bool closed}) {
    final path = Path();
    if (nodes.isEmpty) return path;
    path.moveTo(nodes.first.pos.dx, nodes.first.pos.dy);
    if (nodes.length == 1) return path;

    final segCount = closed ? nodes.length : nodes.length - 1;
    for (int i = 0; i < segCount; i++) {
      final j = (i + 1) % nodes.length;
      final a = nodes[i];
      final b = nodes[j];
      final hasCurve = a.isSmooth ||
          b.isSmooth ||
          a.handleOut != null ||
          b.handleIn != null;
      if (!hasCurve) {
        path.lineTo(b.pos.dx, b.pos.dy);
      } else {
        final ctrl = segmentControls(nodes, i, j, closed);
        path.cubicTo(
          ctrl.c1.dx,
          ctrl.c1.dy,
          ctrl.c2.dx,
          ctrl.c2.dy,
          b.pos.dx,
          b.pos.dy,
        );
      }
    }
    if (closed) path.close();
    return path;
  }

  static Offset evalCubic(
      Offset p0, Offset c1, Offset c2, Offset p3, double t) {
    final mt = 1.0 - t;
    final mt2 = mt * mt;
    final t2 = t * t;
    final x = mt2 * mt * p0.dx +
        3 * mt2 * t * c1.dx +
        3 * mt * t2 * c2.dx +
        t2 * t * p3.dx;
    final y = mt2 * mt * p0.dy +
        3 * mt2 * t * c1.dy +
        3 * mt * t2 * c2.dy +
        t2 * t * p3.dy;
    return Offset(x, y);
  }

  /// Densely samples the smooth Bezier/Curvature path into polygon points for Shapes & Masks!
  static List<Offset> sampleSmoothPoints(
    List<PsPenNode> nodes, {
    required bool closed,
    int stepsPerCurve = 18,
  }) {
    if (nodes.length < 2) return nodes.map((e) => e.pos).toList();
    final pts = <Offset>[];
    final segCount = closed ? nodes.length : nodes.length - 1;
    for (int i = 0; i < segCount; i++) {
      final j = (i + 1) % nodes.length;
      final a = nodes[i];
      final b = nodes[j];
      final hasCurve = a.isSmooth ||
          b.isSmooth ||
          a.handleOut != null ||
          b.handleIn != null;
      if (i == 0) pts.add(a.pos);
      if (!hasCurve) {
        pts.add(b.pos);
      } else {
        final ctrl = segmentControls(nodes, i, j, closed);
        for (int s = 1; s <= stepsPerCurve; s++) {
          pts.add(evalCubic(a.pos, ctrl.c1, ctrl.c2, b.pos, s / stepsPerCurve));
        }
      }
    }
    return pts;
  }

  /// Finds the closest curve segment index to [pt] (for Curvature Tool drag-to-bend!).
  static ({int insertAfterIndex, double distance})? hitTestSegment(
    List<PsPenNode> nodes,
    Offset pt, {
    required bool closed,
  }) {
    if (nodes.length < 2) return null;
    double bestDist = double.infinity;
    int bestSeg = -1;
    final segCount = closed ? nodes.length : nodes.length - 1;
    for (int i = 0; i < segCount; i++) {
      final j = (i + 1) % nodes.length;
      final a = nodes[i];
      final b = nodes[j];
      final ctrl = segmentControls(nodes, i, j, closed);
      const samples = 20;
      for (int s = 1; s < samples; s++) {
        final samplePt = evalCubic(a.pos, ctrl.c1, ctrl.c2, b.pos, s / samples);
        final d = (samplePt - pt).distance;
        if (d < bestDist) {
          bestDist = d;
          bestSeg = i;
        }
      }
    }
    if (bestSeg == -1) return null;
    return (insertAfterIndex: bestSeg, distance: bestDist);
  }
}

/// Pre-rendered circular brush tip sprite cache (eliminates per-dab radial shader cost!)
class _PsBrushSpriteCache {
  static const int spriteSize = 128;
  static final Map<int, ui.Image> _tips = {};
  static final Set<int> _building = {};

  static int bucketForHardness(double h) => (h.clamp(0.0, 1.0) * 20).round();

  static ui.Image? getTip(double hardness, {VoidCallback? onReady}) {
    final b = bucketForHardness(hardness);
    final existing = _tips[b];
    if (existing != null) return existing;
    if (_building.add(b)) {
      _buildTipAsync(b, b / 20.0, onReady);
    }
    return null;
  }

  static void prewarm(double hardness, {VoidCallback? onReady}) {
    getTip(hardness, onReady: onReady);
  }

  static Future<void> _buildTipAsync(
      int bucket, double hardness, VoidCallback? onReady) async {
    try {
      const double sz = 128.0;
      const double r = sz / 2.0;
      const center = Offset(r, r);
      final rec = ui.PictureRecorder();
      final c = Canvas(rec, const Rect.fromLTWH(0, 0, sz, sz));
      if (hardness >= 0.96) {
        c.drawCircle(center, r - 0.5, Paint()..color = const Color(0xFFFFFFFF));
      } else {
        final midStop = (hardness + 1.0) * 0.5;
        final p = Paint()
          ..shader = ui.Gradient.radial(
            center,
            r,
            const [
              Color(0xFFFFFFFF),
              Color(0xFFFFFFFF),
              Color(0x5CFFFFFF),
              Color(0x00FFFFFF),
            ],
            [0.0, hardness, midStop, 1.0],
          );
        c.drawCircle(center, r, p);
      }
      final pic = rec.endRecording();
      final img = await pic.toImage(spriteSize, spriteSize);
      pic.dispose();
      _tips[bucket] = img;
      onReady?.call();
    } catch (_) {
      _building.remove(bucket);
    }
  }
}

/// Cached checkerboard ui.Picture so background alpha grid costs ~0.05ms per frame!
class _PsCheckerboardCache {
  static ui.Picture? _pic;
  static int _w = 0;
  static int _h = 0;

  static ui.Picture getPicture(int w, int h) {
    if (_pic != null && _w == w && _h == h) return _pic!;
    try {
      _pic?.dispose();
    } catch (_) {}
    final rec = ui.PictureRecorder();
    final rect = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
    final canvas = Canvas(rec, rect);
    canvas.drawRect(rect, Paint()..color = const Color(0xFF1F2430));
    const double step = 32.0;
    final light = Paint()..color = const Color(0xFF2B3242);
    for (double y = 0; y < rect.height; y += step) {
      final row = (y ~/ step);
      for (double x = (row.isEven ? 0 : step); x < rect.width; x += step * 2) {
        canvas.drawRect(
          Rect.fromLTWH(
            x,
            y,
            math.min(step, rect.width - x),
            math.min(step, rect.height - y),
          ),
          light,
        );
      }
    }
    _pic = rec.endRecording();
    _w = w;
    _h = h;
    return _pic!;
  }
}

/// Single vector/freehand stroke used for Paint Layers AND Non-Destructive Layer Masks
/// Includes an incremental Catmull-Rom smoothed dab buffer for locked 120-240Hz brush performance!
class PsStroke {
  final List<Offset> points;
  final Color color;
  final double size;
  final double opacity;
  final double hardness;    // 0.0 (Very Soft Airbrush) .. 1.0 (Hard 1-Swipe Complete)
  final double flow;        // 0.05 .. 1.0 per-pass buildup strength
  final double feather;     // Used for Pen/Selection filled masks
  final bool isEraser;      // Paint layer: BlendMode.clear
  final bool isReveal;      // Mask: true = White (Reveal), false = Black (Hide)
  final bool isFilledShape; // Filled polygon / ellipse (from Pen or Selection)
  final bool isEllipse;     // If isFilledShape && isEllipse -> oval in bounds(p0, p1)

  // Transient O(1) incremental dab cache (eliminates per-frame polyline resampling!)
  final List<Offset> _cachedDabs = [];
  int _sampledPointCount = 0;
  double _dabCarry = 0.0;
  Offset? _emaPt;

  PsStroke({
    required this.points,
    this.color = Colors.white,
    this.size = 28.0,
    this.opacity = 1.0,
    this.hardness = 0.85,
    this.flow = 1.0,
    this.feather = 0.0,
    this.isEraser = false,
    this.isReveal = false,
    this.isFilledShape = false,
    this.isEllipse = false,
  });

  double get dabStep => math.max(1.8, (size / 2.0) * 0.24).clamp(1.8, 120.0);

  /// Appends a live pointer sample with gentle EMA stabilization so trackpad/mouse strokes feel like Photoshop!
  bool appendSmoothPoint(Offset rawPt) {
    if (points.isEmpty) {
      _emaPt = rawPt;
      points.add(rawPt);
      _cachedDabs.add(rawPt);
      _sampledPointCount = 1;
      _dabCarry = 0.0;
      return true;
    }
    // Gentle 72% responsive / 28% stabilized EMA removes trackpad jitter without trailing lag
    final prevEma = _emaPt ?? points.last;
    final smoothed = Offset(
      prevEma.dx * 0.26 + rawPt.dx * 0.74,
      prevEma.dy * 0.26 + rawPt.dy * 0.74,
    );
    _emaPt = smoothed;
    final minStep = math.max(0.8, size * 0.025).clamp(0.8, 6.0);
    if ((points.last - smoothed).distance < minStep) return false;
    points.add(smoothed);
    _sampleNewPointsIntoDabs();
    return true;
  }

  void _sampleNewPointsIntoDabs() {
    if (points.isEmpty) return;
    if (_sampledPointCount == 0) {
      _cachedDabs.add(points.first);
      _sampledPointCount = 1;
      _dabCarry = 0.0;
    }
    final step = dabStep;
    while (_sampledPointCount < points.length) {
      final i = _sampledPointCount;
      final a = points[i - 1];
      final b = points[i];
      // Catmull-Rom midpoint smoothing when 3+ points exist
      final segVec = b - a;
      final segLen = segVec.distance;
      if (segLen >= 0.001) {
        final p0 = (i >= 2) ? points[i - 2] : a;
        final p3 = (i + 1 < points.length) ? points[i + 1] : b;
        double dist = step - _dabCarry;
        while (dist <= segLen) {
          final t = (dist / segLen).clamp(0.0, 1.0);
          final t2 = t * t;
          final t3 = t2 * t;
          final cx = 0.5 *
              ((2 * a.dx) +
                  (-p0.dx + b.dx) * t +
                  (2 * p0.dx - 5 * a.dx + 4 * b.dx - p3.dx) * t2 +
                  (-p0.dx + 3 * a.dx - 3 * b.dx + p3.dx) * t3);
          final cy = 0.5 *
              ((2 * a.dy) +
                  (-p0.dy + b.dy) * t +
                  (2 * p0.dy - 5 * a.dy + 4 * b.dy - p3.dy) * t2 +
                  (-p0.dy + 3 * a.dy - 3 * b.dy + p3.dy) * t3);
          _cachedDabs.add(Offset(cx, cy));
          dist += step;
        }
        _dabCarry = segLen - (dist - step);
      }
      _sampledPointCount++;
    }
  }

  List<Offset> getDabs() {
    if (_sampledPointCount != points.length) {
      _sampleNewPointsIntoDabs();
    }
    return _cachedDabs;
  }

  PsStroke copy() => PsStroke(
        points: List<Offset>.from(points),
        color: color,
        size: size,
        opacity: opacity,
        hardness: hardness,
        flow: flow,
        feather: feather,
        isEraser: isEraser,
        isReveal: isReveal,
        isFilledShape: isFilledShape,
        isEllipse: isEllipse,
      );
}

/// One Photoshop Layer inside ImageEditorStudio
class PsLayer {
  final String id;
  String name;
  /// 'image' | 'paint' | 'shape' | 'text' | 'gradient' | 'group'
  String type;
  bool visible;
  bool locked;
  double opacity;
  String blendModeId;
  bool clippedToBelow;
  String? groupId;      // Parent Group Folder ID (null = top-level layer)
  bool groupExpanded;   // For type == 'group': expanded/collapsed folder state

  // Transform in Document Canvas Coordinates (center-anchored)
  double x;
  double y;
  double width;
  double height;
  double scale;
  double rotationDeg;
  bool flipH;
  bool flipV;

  // Image Layer Data
  String? imagePath;
  String? originalImagePath;
  ui.Image? decodedImage;

  // Paint Layer Strokes (in canvas coordinates)
  List<PsStroke> paintStrokes;

  // Non-Destructive Layer Mask (Photoshop Style!)
  bool hasMask;
  bool maskLinked;   // true = Layer & Mask move together; false = Move independently!
  bool maskInverted; // false = White (Reveal All), true = Black (Hide All)
  List<PsStroke> maskStrokes;
  double maskFeather; // Global mask softness
  double edgeSmooth;  // Edge smoothing / refinement
  double spillClean;  // Color spill suppression (green/cyan halo cleanup)

  // Transient Offscreen Baked Mask Cache (1-blit O(1) painting speed on Intel laptops!)
  ui.Image? cachedMaskImage;
  int cachedMaskStrokeCount = -1;
  bool cachedMaskInverted = false;
  int cachedMaskW = 0;
  int cachedMaskH = 0;

  void invalidateMaskCache() {
    cachedMaskImage = null;
    cachedMaskStrokeCount = -1;
  }

  // Transient O(1) Text Visual Bounds Cache (eliminates per-hover TextPainter layout!)
  String? cachedTextMeasureKey;
  Size? cachedTextMeasureSize;

  // Shape Layer Properties
  String shapeKind; // 'rect', 'rounded', 'circle', 'line', 'arrow', 'star', 'polygon'
  Color fillColor;
  bool hasFill;
  Color strokeColor;
  double strokeWidth;
  double cornerRadius;
  List<Offset> customPolygonPts; // For Pen -> Vector Shape

  // Text Layer Properties (Full Photoshop Character + Type Options + Paragraph)
  String text;
  double fontSize;
  String fontFamily;       // Loaded Flutter fontFamily key
  String fontDisplayName;  // Human-readable font name (e.g. Noto Nastaliq Urdu, Montserrat Bold)
  String? fontPath;        // Local .ttf / .otf path if loaded from App Pack or Windows Fonts
  int fontWeightVal;       // 300..900 (Light..Black)
  bool isBold;
  bool isItalic;
  bool isUnderline;
  bool isStrikethrough;
  bool isOverline;
  String textCase;         // 'normal', 'upper', 'lower', 'title', 'small_caps'
  double lineHeight;       // Line spacing / Leading multiplier (0.20..4.00)
  double letterSpacing;    // Character spacing / Tracking (-100..150 px)
  double wordSpacing;      // Extra word spacing (-100..150 px)
  bool isRtl;
  bool isVertical;         // Vertical stacked text orientation (Shift+T)
  double textCurveBend;    // -100 (Down/Smile) .. 0 (Straight) .. +100 (Up/Arch/Circle)
  TextAlign textAlign;
  Color textColor;
  String? appliedTextStyleId;
  bool textHasGradient;
  Color textGradColor1;
  Color textGradColor2;
  double textGradAngleDeg;
  bool textGlowEnabled;
  Color textGlowColor;
  double textGlowBlur;
  double textGlowOpacity;
  int textGlowPasses;
  bool textHasBg;
  Color textBgColor;
  double textBgOpacity;
  double textBgRadius;

  // Gradient Layer Properties
  Color gradColor1;
  Color gradColor2;
  bool gradIsRadial;
  Offset gradStartFrac; // 0..1 relative to canvas
  Offset gradEndFrac;

  // Layer Styles: Drop Shadow & Contact Shadow
  bool dropShadowEnabled;
  Color dropShadowColor;
  double dropShadowBlur;
  double dropShadowOffsetX;
  double dropShadowOffsetY;
  double dropShadowOpacity;

  bool contactShadowEnabled;
  double contactShadowOpacity;
  double contactShadowSpread;
  double contactShadowOffsetY;

  // Extended Photoshop Layer Styles (fx) — works on ANY layer (PNG Cutout, Text, Shape, Smart Object!)
  bool fxStrokeEnabled;
  Color fxStrokeColor;
  double fxStrokeWidth;

  bool fxColorOverlayEnabled;
  Color fxColorOverlayColor;
  double fxColorOverlayOpacity;

  bool fxGradOverlayEnabled;
  Color fxGradOverlayColor1;
  Color fxGradOverlayColor2;
  double fxGradOverlayAngleDeg;
  double fxGradOverlayOpacity;

  bool fxInnerGlowEnabled;
  Color fxInnerGlowColor;
  double fxInnerGlowBlur;
  double fxInnerGlowOpacity;

  bool fxBevelEnabled;
  double fxBevelDepth;
  double fxBevelOpacity;

  // Non-Destructive Adjustment Layer Properties (type == 'adjustment')
  /// 'brightness_contrast' | 'hue_saturation' | 'color_balance' | 'curves_levels' | 'solid_color'
  String adjKind;
  double adjBrightness;
  double adjContrast;
  double adjHue;
  double adjSaturation;
  double adjLightness;
  double adjRed;
  double adjGreen;
  double adjBlue;
  double adjBlack;
  double adjWhite;
  double adjGamma;
  Color adjColor;

  // Perspective / Free Distort 4-Corner Offsets (relative to layer center: TL, TR, BR, BL)
  List<Offset>? perspectiveCorners;

  // Smart Object Embedded Source Layers (type == 'smart_object')
  List<PsLayer> smartChildren;

  bool get hasAnyFx =>
      dropShadowEnabled ||
      contactShadowEnabled ||
      fxStrokeEnabled ||
      fxColorOverlayEnabled ||
      fxGradOverlayEnabled ||
      fxInnerGlowEnabled ||
      fxBevelEnabled;

  PsLayer({
    required this.id,
    required this.name,
    required this.type,
    this.visible = true,
    this.locked = false,
    this.opacity = 1.0,
    this.blendModeId = 'normal',
    this.clippedToBelow = false,
    this.groupId,
    this.groupExpanded = true,
    this.x = 960,
    this.y = 540,
    this.width = 600,
    this.height = 600,
    this.scale = 1.0,
    this.rotationDeg = 0.0,
    this.flipH = false,
    this.flipV = false,
    this.imagePath,
    this.originalImagePath,
    this.decodedImage,
    List<PsStroke>? paintStrokes,
    this.hasMask = false,
    this.maskLinked = true,
    this.maskInverted = false,
    List<PsStroke>? maskStrokes,
    this.maskFeather = 0.0,
    this.edgeSmooth = 0.0,
    this.spillClean = 0.0,
    this.shapeKind = 'rounded',
    this.fillColor = const Color(0xFF06B6D4),
    this.hasFill = true,
    this.strokeColor = const Color(0xFFFFFFFF),
    this.strokeWidth = 4.0,
    this.cornerRadius = 24.0,
    List<Offset>? customPolygonPts,
    this.text = 'Your Heading',
    this.fontSize = 86.0,
    this.fontFamily = 'Segoe UI',
    this.fontDisplayName = 'Segoe UI',
    this.fontPath,
    this.fontWeightVal = 700,
    this.isBold = true,
    this.isItalic = false,
    this.isUnderline = false,
    this.isStrikethrough = false,
    this.isOverline = false,
    this.textCase = 'normal',
    this.lineHeight = 1.20,
    this.letterSpacing = 0.0,
    this.wordSpacing = 0.0,
    this.isRtl = false,
    this.isVertical = false,
    this.textCurveBend = 0.0,
    this.textAlign = TextAlign.center,
    this.textColor = const Color(0xFFFFFFFF),
    this.appliedTextStyleId,
    this.textHasGradient = false,
    this.textGradColor1 = const Color(0xFFFACC15),
    this.textGradColor2 = const Color(0xFFF97316),
    this.textGradAngleDeg = 90.0,
    this.textGlowEnabled = false,
    this.textGlowColor = const Color(0xFF22D3EE),
    this.textGlowBlur = 24.0,
    this.textGlowOpacity = 0.85,
    this.textGlowPasses = 2,
    this.textHasBg = false,
    this.textBgColor = const Color(0xFF0B1120),
    this.textBgOpacity = 0.72,
    this.textBgRadius = 16.0,
    this.gradColor1 = const Color(0xFF06B6D4),
    this.gradColor2 = const Color(0xFFA855F7),
    this.gradIsRadial = false,
    this.gradStartFrac = const Offset(0.0, 0.0),
    this.gradEndFrac = const Offset(1.0, 1.0),
    this.dropShadowEnabled = false,
    this.dropShadowColor = const Color(0xFF000000),
    this.dropShadowBlur = 24.0,
    this.dropShadowOffsetX = 0.0,
    this.dropShadowOffsetY = 14.0,
    this.dropShadowOpacity = 0.65,
    this.contactShadowEnabled = false,
    this.contactShadowOpacity = 0.55,
    this.contactShadowSpread = 0.72,
    this.contactShadowOffsetY = 18.0,
    this.fxStrokeEnabled = false,
    this.fxStrokeColor = const Color(0xFFFFFFFF),
    this.fxStrokeWidth = 8.0,
    this.fxColorOverlayEnabled = false,
    this.fxColorOverlayColor = const Color(0xFF3B82F6),
    this.fxColorOverlayOpacity = 0.75,
    this.fxGradOverlayEnabled = false,
    this.fxGradOverlayColor1 = const Color(0xFF06B6D4),
    this.fxGradOverlayColor2 = const Color(0xFFA855F7),
    this.fxGradOverlayAngleDeg = 90.0,
    this.fxGradOverlayOpacity = 0.80,
    this.fxInnerGlowEnabled = false,
    this.fxInnerGlowColor = const Color(0xFF22D3EE),
    this.fxInnerGlowBlur = 18.0,
    this.fxInnerGlowOpacity = 0.70,
    this.fxBevelEnabled = false,
    this.fxBevelDepth = 5.0,
    this.fxBevelOpacity = 0.65,
    this.adjKind = 'brightness_contrast',
    this.adjBrightness = 0.0,
    this.adjContrast = 0.0,
    this.adjHue = 0.0,
    this.adjSaturation = 0.0,
    this.adjLightness = 0.0,
    this.adjRed = 0.0,
    this.adjGreen = 0.0,
    this.adjBlue = 0.0,
    this.adjBlack = 0.0,
    this.adjWhite = 1.0,
    this.adjGamma = 0.0,
    this.adjColor = const Color(0xFF3B82F6),
    List<Offset>? perspectiveCorners,
    List<PsLayer>? smartChildren,
  })  : paintStrokes = paintStrokes ?? [],
        maskStrokes = maskStrokes ?? [],
        customPolygonPts = customPolygonPts ?? [],
        perspectiveCorners = perspectiveCorners == null
            ? null
            : List<Offset>.from(perspectiveCorners),
        smartChildren = smartChildren ?? [];

  PsLayer copy() => PsLayer(
        id: id,
        name: name,
        type: type,
        visible: visible,
        locked: locked,
        opacity: opacity,
        blendModeId: blendModeId,
        clippedToBelow: clippedToBelow,
        groupId: groupId,
        groupExpanded: groupExpanded,
        x: x,
        y: y,
        width: width,
        height: height,
        scale: scale,
        rotationDeg: rotationDeg,
        flipH: flipH,
        flipV: flipV,
        imagePath: imagePath,
        originalImagePath: originalImagePath,
        decodedImage: decodedImage,
        paintStrokes: paintStrokes.map((s) => s.copy()).toList(),
        hasMask: hasMask,
        maskLinked: maskLinked,
        maskInverted: maskInverted,
        maskStrokes: maskStrokes.map((s) => s.copy()).toList(),
        maskFeather: maskFeather,
        edgeSmooth: edgeSmooth,
        spillClean: spillClean,
        shapeKind: shapeKind,
        fillColor: fillColor,
        hasFill: hasFill,
        strokeColor: strokeColor,
        strokeWidth: strokeWidth,
        cornerRadius: cornerRadius,
        customPolygonPts: List<Offset>.from(customPolygonPts),
        text: text,
        fontSize: fontSize,
        fontFamily: fontFamily,
        fontDisplayName: fontDisplayName,
        fontPath: fontPath,
        fontWeightVal: fontWeightVal,
        isBold: isBold,
        isItalic: isItalic,
        isUnderline: isUnderline,
        isStrikethrough: isStrikethrough,
        isOverline: isOverline,
        textCase: textCase,
        lineHeight: lineHeight,
        letterSpacing: letterSpacing,
        wordSpacing: wordSpacing,
        isRtl: isRtl,
        isVertical: isVertical,
        textCurveBend: textCurveBend,
        textAlign: textAlign,
        textColor: textColor,
        appliedTextStyleId: appliedTextStyleId,
        textHasGradient: textHasGradient,
        textGradColor1: textGradColor1,
        textGradColor2: textGradColor2,
        textGradAngleDeg: textGradAngleDeg,
        textGlowEnabled: textGlowEnabled,
        textGlowColor: textGlowColor,
        textGlowBlur: textGlowBlur,
        textGlowOpacity: textGlowOpacity,
        textGlowPasses: textGlowPasses,
        textHasBg: textHasBg,
        textBgColor: textBgColor,
        textBgOpacity: textBgOpacity,
        textBgRadius: textBgRadius,
        gradColor1: gradColor1,
        gradColor2: gradColor2,
        gradIsRadial: gradIsRadial,
        gradStartFrac: gradStartFrac,
        gradEndFrac: gradEndFrac,
        dropShadowEnabled: dropShadowEnabled,
        dropShadowColor: dropShadowColor,
        dropShadowBlur: dropShadowBlur,
        dropShadowOffsetX: dropShadowOffsetX,
        dropShadowOffsetY: dropShadowOffsetY,
        dropShadowOpacity: dropShadowOpacity,
        contactShadowEnabled: contactShadowEnabled,
        contactShadowOpacity: contactShadowOpacity,
        contactShadowSpread: contactShadowSpread,
        contactShadowOffsetY: contactShadowOffsetY,
        fxStrokeEnabled: fxStrokeEnabled,
        fxStrokeColor: fxStrokeColor,
        fxStrokeWidth: fxStrokeWidth,
        fxColorOverlayEnabled: fxColorOverlayEnabled,
        fxColorOverlayColor: fxColorOverlayColor,
        fxColorOverlayOpacity: fxColorOverlayOpacity,
        fxGradOverlayEnabled: fxGradOverlayEnabled,
        fxGradOverlayColor1: fxGradOverlayColor1,
        fxGradOverlayColor2: fxGradOverlayColor2,
        fxGradOverlayAngleDeg: fxGradOverlayAngleDeg,
        fxGradOverlayOpacity: fxGradOverlayOpacity,
        fxInnerGlowEnabled: fxInnerGlowEnabled,
        fxInnerGlowColor: fxInnerGlowColor,
        fxInnerGlowBlur: fxInnerGlowBlur,
        fxInnerGlowOpacity: fxInnerGlowOpacity,
        fxBevelEnabled: fxBevelEnabled,
        fxBevelDepth: fxBevelDepth,
        fxBevelOpacity: fxBevelOpacity,
        adjKind: adjKind,
        adjBrightness: adjBrightness,
        adjContrast: adjContrast,
        adjHue: adjHue,
        adjSaturation: adjSaturation,
        adjLightness: adjLightness,
        adjRed: adjRed,
        adjGreen: adjGreen,
        adjBlue: adjBlue,
        adjBlack: adjBlack,
        adjWhite: adjWhite,
        adjGamma: adjGamma,
        adjColor: adjColor,
        perspectiveCorners: perspectiveCorners == null
            ? null
            : List<Offset>.from(perspectiveCorners!),
        smartChildren: smartChildren.map((c) => c.copy()).toList(),
      );

  static const Map<String, ({String label, BlendMode mode})> blendModes = {
    'normal': (label: 'Normal', mode: BlendMode.srcOver),
    'multiply': (label: 'Multiply', mode: BlendMode.multiply),
    'screen': (label: 'Screen', mode: BlendMode.screen),
    'overlay': (label: 'Overlay', mode: BlendMode.overlay),
    'darken': (label: 'Darken', mode: BlendMode.darken),
    'lighten': (label: 'Lighten', mode: BlendMode.lighten),
    'softLight': (label: 'Soft Light', mode: BlendMode.softLight),
    'difference': (label: 'Difference', mode: BlendMode.difference),
    'plus': (label: 'Linear Dodge (Add)', mode: BlendMode.plus),
  };

  BlendMode get uiBlendMode =>
      blendModes[blendModeId]?.mode ?? BlendMode.srcOver;
}

class _PsHistorySnapshot {
  final String label;
  final DateTime timestamp;
  final int docWidth;
  final int docHeight;
  final List<PsLayer> layers;
  final String? selectedLayerId;
  final Set<String> selectedLayerIds;
  final bool editingMask;
  final String canvasBgMode;
  final Color canvasBgColor1;
  final Color canvasBgColor2;
  final double canvasBgBlur;
  final double brightness;
  final double contrast;
  final double saturation;
  final double warmth;
  final double highlights;
  final double shadows;
  final double vignette;
  final double sharpen;
  final String? selectedLutId;
  final String? customLutPath;
  final List<double>? activeLutMatrix;
  final double lutIntensity;
  final List<double> hGuides;
  final List<double> vGuides;
  final double cropTop;
  final double cropBottom;
  final double cropLeft;
  final double cropRight;
  final String cropAspectLock;

  _PsHistorySnapshot({
    required this.label,
    required this.timestamp,
    required this.docWidth,
    required this.docHeight,
    required this.layers,
    required this.selectedLayerId,
    required this.selectedLayerIds,
    required this.editingMask,
    required this.canvasBgMode,
    required this.canvasBgColor1,
    required this.canvasBgColor2,
    required this.canvasBgBlur,
    required this.brightness,
    required this.contrast,
    required this.saturation,
    required this.warmth,
    required this.highlights,
    required this.shadows,
    required this.vignette,
    required this.sharpen,
    required this.selectedLutId,
    required this.customLutPath,
    required this.activeLutMatrix,
    required this.lutIntensity,
    required this.hGuides,
    required this.vGuides,
    required this.cropTop,
    required this.cropBottom,
    required this.cropLeft,
    required this.cropRight,
    required this.cropAspectLock,
  });
}

/// One customizable Keyboard Shortcut binding (Key + Ctrl/Shift/Alt modifiers)
class PsShortcutBinding {
  final int keyId;
  final bool ctrl;
  final bool shift;
  final bool alt;

  const PsShortcutBinding({
    required this.keyId,
    this.ctrl = false,
    this.shift = false,
    this.alt = false,
  });

  bool sameAs(PsShortcutBinding other) =>
      keyId == other.keyId &&
      ctrl == other.ctrl &&
      shift == other.shift &&
      alt == other.alt;

  bool matches(
    LogicalKeyboardKey pressedKey, {
    required bool isCtrl,
    required bool isShift,
    required bool isAlt,
  }) {
    if (ctrl != isCtrl || shift != isShift || alt != isAlt) return false;
    if (pressedKey.keyId == keyId) return true;
    // Friendly Numpad & '+'/'-' equivalents
    if (keyId == LogicalKeyboardKey.equal.keyId &&
        (pressedKey == LogicalKeyboardKey.add ||
            pressedKey == LogicalKeyboardKey.numpadAdd)) {
      return true;
    }
    if (keyId == LogicalKeyboardKey.minus.keyId &&
        (pressedKey == LogicalKeyboardKey.numpadSubtract)) {
      return true;
    }
    if (keyId == LogicalKeyboardKey.digit0.keyId &&
        pressedKey == LogicalKeyboardKey.numpad0) {
      return true;
    }
    return false;
  }

  Map<String, dynamic> toJson() => {
        'keyId': keyId,
        'ctrl': ctrl,
        'shift': shift,
        'alt': alt,
      };

  factory PsShortcutBinding.fromJson(Map<String, dynamic> json) =>
      PsShortcutBinding(
        keyId: (json['keyId'] is num)
            ? (json['keyId'] as num).toInt()
            : LogicalKeyboardKey.keyV.keyId,
        ctrl: json['ctrl'] == true,
        shift: json['shift'] == true,
        alt: json['alt'] == true,
      );

  static bool isModifierKey(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.shiftLeft ||
      k == LogicalKeyboardKey.shiftRight ||
      k == LogicalKeyboardKey.shift ||
      k == LogicalKeyboardKey.controlLeft ||
      k == LogicalKeyboardKey.controlRight ||
      k == LogicalKeyboardKey.control ||
      k == LogicalKeyboardKey.altLeft ||
      k == LogicalKeyboardKey.altRight ||
      k == LogicalKeyboardKey.alt ||
      k == LogicalKeyboardKey.metaLeft ||
      k == LogicalKeyboardKey.metaRight ||
      k == LogicalKeyboardKey.meta;

  static String keyNameForId(int id) {
    final k = LogicalKeyboardKey.findKeyByKeyId(id);
    if (k == null) return 'Key';
    if (k == LogicalKeyboardKey.backspace) return 'Backspace';
    if (k == LogicalKeyboardKey.delete) return 'Del';
    if (k == LogicalKeyboardKey.escape) return 'Esc';
    if (k == LogicalKeyboardKey.space) return 'Space';
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      return 'Enter';
    }
    if (k == LogicalKeyboardKey.tab) return 'Tab';
    if (k == LogicalKeyboardKey.bracketLeft) return '[';
    if (k == LogicalKeyboardKey.bracketRight) return ']';
    if (k == LogicalKeyboardKey.backslash) return r'\';
    if (k == LogicalKeyboardKey.semicolon) return ';';
    if (k == LogicalKeyboardKey.equal || k == LogicalKeyboardKey.numpadAdd) {
      return '+';
    }
    if (k == LogicalKeyboardKey.minus ||
        k == LogicalKeyboardKey.numpadSubtract) {
      return '-';
    }
    if (k == LogicalKeyboardKey.arrowUp) return '↑';
    if (k == LogicalKeyboardKey.arrowDown) return '↓';
    if (k == LogicalKeyboardKey.arrowLeft) return '←';
    if (k == LogicalKeyboardKey.arrowRight) return '→';
    final lbl = k.keyLabel.trim();
    if (lbl.isNotEmpty) {
      return lbl.length == 1 ? lbl.toUpperCase() : lbl;
    }
    return k.debugName ?? 'Key';
  }

  String get displayLabel {
    final parts = <String>[
      if (ctrl) 'Ctrl',
      if (shift) 'Shift',
      if (alt) 'Alt',
      keyNameForId(keyId),
    ];
    return parts.join('+');
  }
}

/// Metadata & Default Binding for one Image Studio Shortcut Action
class PsShortcutSpec {
  final String id;
  final String category; // 'Tools' | 'Edit & History' | 'Layers' | 'Brush & Color' | 'Canvas & View'
  final String title;
  final String subtitle;
  final IconData icon;
  final PsShortcutBinding defaultBinding;

  const PsShortcutSpec({
    required this.id,
    required this.category,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.defaultBinding,
  });
}

/// Complete Registry & Persistent JSON Storage for ALL Image Studio Keyboard Shortcuts
class _PsShortcutStore {
  static const List<String> categories = [
    'All',
    'Tools',
    'Edit & History',
    'Layers',
    'Brush & Color',
    'Canvas & View',
  ];

  static final List<PsShortcutSpec> allSpecs = [
    // --- TOOLS ---
    PsShortcutSpec(
      id: 'tool_move',
      category: 'Tools',
      title: 'Move / Transform Tool',
      subtitle: 'Select, drag, resize & rotate layers',
      icon: Icons.open_with_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyV.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_marquee',
      category: 'Tools',
      title: 'Marquee Selection Tool',
      subtitle: 'Draw rectangular or elliptical selection',
      icon: Icons.select_all_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyM.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_brush',
      category: 'Tools',
      title: 'Brush / Mask Brush',
      subtitle: 'Paint strokes or refine layer mask',
      icon: Icons.brush_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyB.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_eraser',
      category: 'Tools',
      title: 'Eraser / Mask Erase',
      subtitle: 'Erase paint or hide parts of layer mask',
      icon: Icons.auto_fix_normal_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyE.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_pen',
      category: 'Tools',
      title: 'Pen Tool',
      subtitle: 'Draw sharp corners & Bezier cutout paths',
      icon: Icons.edit_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyP.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_curvature',
      category: 'Tools',
      title: 'Curvature Pen Tool',
      subtitle: 'Auto smooth curves & drag edges to bend',
      icon: Icons.gesture_rounded,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.keyP.keyId, shift: true),
    ),
    PsShortcutSpec(
      id: 'tool_shape',
      category: 'Tools',
      title: 'Shape Tool',
      subtitle: 'Draw rectangles, circles, arrows & stars',
      icon: Icons.category_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyU.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_gradient',
      category: 'Tools',
      title: 'Gradient Tool',
      subtitle: 'Drag linear or radial gradient fills',
      icon: Icons.gradient_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyG.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_text',
      category: 'Tools',
      title: 'Horizontal Type Tool',
      subtitle: 'Click on canvas to type & edit text directly',
      icon: Icons.title_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyT.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_vertical_text',
      category: 'Tools',
      title: 'Vertical Type Tool',
      subtitle: 'Create top-to-bottom stacked text layer',
      icon: Icons.text_rotate_vertical_rounded,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.keyT.keyId, shift: true),
    ),
    PsShortcutSpec(
      id: 'tool_crop',
      category: 'Tools',
      title: 'Crop Tool',
      subtitle: 'Crop canvas & apply aspect locks',
      icon: Icons.crop_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyC.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_hand',
      category: 'Tools',
      title: 'Hand / Pan Tool',
      subtitle: 'Drag to pan around zoomed canvas',
      icon: Icons.pan_tool_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyH.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_zoom',
      category: 'Tools',
      title: 'Zoom Tool',
      subtitle: 'Click to zoom in, Shift+Click to zoom out',
      icon: Icons.search_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyZ.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_magic_wand',
      category: 'Tools',
      title: 'Magic Wand Selection Tool',
      subtitle: '1-click color-similarity selection with tolerance',
      icon: Icons.auto_fix_high_outlined,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyW.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_clone_stamp',
      category: 'Tools',
      title: 'Clone Stamp Tool',
      subtitle: 'Alt+Click to sample source, paint to clone pixels',
      icon: Icons.approval_outlined,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyS.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_spot_healing',
      category: 'Tools',
      title: 'Spot Healing Brush',
      subtitle: 'Paint over blemishes, wires or marks to heal offline',
      icon: Icons.healing_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyJ.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_lasso',
      category: 'Tools',
      title: 'Lasso Freehand Selection',
      subtitle: 'Draw freehand selection to mask or cut out',
      icon: Icons.draw_outlined,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyL.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_paint_bucket',
      category: 'Tools',
      title: 'Paint Bucket Flood Fill',
      subtitle: '1-click fill color regions with tolerance',
      icon: Icons.format_color_fill_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyK.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_blur_brush',
      category: 'Tools',
      title: 'Blur / Sharpen Brush',
      subtitle: 'Locally blur or crisp-sharpen brushed areas',
      icon: Icons.blur_on_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyR.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_dodge',
      category: 'Tools',
      title: 'Dodge Tool (Brighten Brush)',
      subtitle: 'Lift highlights & studio shine locally',
      icon: Icons.wb_sunny_outlined,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyO.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_burn',
      category: 'Tools',
      title: 'Burn Tool (Darken Brush)',
      subtitle: 'Deepen shadows & contrast locally',
      icon: Icons.dark_mode_outlined,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.keyO.keyId, shift: true),
    ),
    PsShortcutSpec(
      id: 'tool_sponge',
      category: 'Tools',
      title: 'Sponge Tool (Color Pop / B&W)',
      subtitle: 'Locally boost saturation or desaturate to B&W',
      icon: Icons.invert_colors_rounded,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.keyS.keyId, shift: true),
    ),
    PsShortcutSpec(
      id: 'tool_smudge',
      category: 'Tools',
      title: 'Smudge Blend Brush',
      subtitle: 'Softly smear and blend colors & edges',
      icon: Icons.fingerprint_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyN.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_frame',
      category: 'Tools',
      title: 'Frame / Clipping Placeholder Tool',
      subtitle: 'Draw Circle/Rect/Shape frame & place photo inside',
      icon: Icons.crop_free_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyF.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_measure',
      category: 'Tools',
      title: 'Ruler / Measure & Straighten Tool',
      subtitle: 'Measure distance/angle & 1-click straighten horizon',
      icon: Icons.architecture_rounded,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.keyI.keyId, shift: true),
    ),
    PsShortcutSpec(
      id: 'tool_eyedropper',
      category: 'Tools',
      title: 'Eyedropper Color Picker',
      subtitle: 'Sample exact pixel color from canvas',
      icon: Icons.colorize_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyI.keyId),
    ),

    // --- EDIT & HISTORY ---
    PsShortcutSpec(
      id: 'edit_undo',
      category: 'Edit & History',
      title: 'Undo',
      subtitle: 'Step backward through 250-step micro history',
      icon: Icons.undo_rounded,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.keyZ.keyId, ctrl: true),
    ),
    PsShortcutSpec(
      id: 'edit_redo',
      category: 'Edit & History',
      title: 'Redo',
      subtitle: 'Step forward through history',
      icon: Icons.redo_rounded,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.keyY.keyId, ctrl: true),
    ),
    PsShortcutSpec(
      id: 'edit_delete',
      category: 'Edit & History',
      title: 'Delete Layer / Pen Anchor',
      subtitle: 'Remove selected layer(s) or active pen node',
      icon: Icons.delete_outline_rounded,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.backspace.keyId),
    ),
    PsShortcutSpec(
      id: 'edit_clear_cancel',
      category: 'Edit & History',
      title: 'Clear Path / Deselect',
      subtitle: 'Cancel active pen path, selection or flyout',
      icon: Icons.close_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.escape.keyId),
    ),
    PsShortcutSpec(
      id: 'edit_open_image',
      category: 'Edit & History',
      title: 'Open Image Layer',
      subtitle: 'Import PNG, JPG or WEBP image into canvas',
      icon: Icons.add_photo_alternate_outlined,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.keyO.keyId, ctrl: true),
    ),
    PsShortcutSpec(
      id: 'edit_export',
      category: 'Edit & History',
      title: 'Export Image Copy',
      subtitle: 'Save full-resolution PNG / JPG / WEBP copy',
      icon: Icons.save_alt_rounded,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.keyS.keyId, ctrl: true),
    ),

    // --- LAYERS ---
    PsShortcutSpec(
      id: 'layer_select_all',
      category: 'Layers',
      title: 'Select All Layers',
      subtitle: 'Select every layer in the Layers Panel',
      icon: Icons.checklist_rounded,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.keyA.keyId, ctrl: true),
    ),
    PsShortcutSpec(
      id: 'layer_group',
      category: 'Layers',
      title: 'Group Selected Layers',
      subtitle: 'Wrap selected layer(s) into a Group folder',
      icon: Icons.create_new_folder_outlined,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.keyG.keyId, ctrl: true),
    ),
    PsShortcutSpec(
      id: 'layer_new_empty',
      category: 'Layers',
      title: 'New Empty Layer',
      subtitle: 'Insert a blank transparent layer',
      icon: Icons.add_box_outlined,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.keyN.keyId, ctrl: true, shift: true),
    ),
    PsShortcutSpec(
      id: 'layer_duplicate',
      category: 'Layers',
      title: 'Duplicate Selected Layer',
      subtitle: 'Create an instant editable copy of active layer',
      icon: Icons.copy_outlined,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.keyJ.keyId, ctrl: true),
    ),
    PsShortcutSpec(
      id: 'layer_toggle_mask',
      category: 'Layers',
      title: 'Add / Edit Layer Mask',
      subtitle: 'Attach Photoshop Layer Mask to selected layer',
      icon: Icons.masks_outlined,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.keyM.keyId, ctrl: true),
    ),
    PsShortcutSpec(
      id: 'layer_clipping_mask',
      category: 'Layers',
      title: 'Create / Release Clipping Mask',
      subtitle: 'Clip active layer to layer below (or Alt+Click between layers)',
      icon: Icons.subdirectory_arrow_right_rounded,
      defaultBinding: PsShortcutBinding(
        keyId: LogicalKeyboardKey.keyG.keyId,
        ctrl: true,
        alt: true,
      ),
    ),
    PsShortcutSpec(
      id: 'layer_merge_selected',
      category: 'Layers',
      title: 'Merge Selected Layers',
      subtitle: 'Flatten selected layers into one raster image layer',
      icon: Icons.merge_type_rounded,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.keyE.keyId, ctrl: true),
    ),
    PsShortcutSpec(
      id: 'layer_stamp_visible',
      category: 'Layers',
      title: 'Stamp Visible Layers',
      subtitle: 'Create merged top snapshot while keeping all layers',
      icon: Icons.layers_outlined,
      defaultBinding: PsShortcutBinding(
        keyId: LogicalKeyboardKey.keyE.keyId,
        ctrl: true,
        shift: true,
        alt: true,
      ),
    ),
    PsShortcutSpec(
      id: 'layer_smart_object',
      category: 'Layers',
      title: 'Convert to / Unpack Smart Object',
      subtitle: 'Bundle selected layers into a non-destructive Smart Object',
      icon: Icons.inventory_2_outlined,
      defaultBinding: PsShortcutBinding(
        keyId: LogicalKeyboardKey.keyO.keyId,
        ctrl: true,
        shift: true,
      ),
    ),
    PsShortcutSpec(
      id: 'layer_perspective',
      category: 'Layers',
      title: 'Perspective / Free Distort Mode',
      subtitle: 'Drag all 4 layer corners independently for perspective',
      icon: Icons.transform_rounded,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.keyT.keyId, ctrl: true),
    ),
    PsShortcutSpec(
      id: 'proj_save',
      category: 'Edit & History',
      title: 'Save Editable Project (.fspimg)',
      subtitle: 'Save all layers, masks, text & styles for later editing',
      icon: Icons.save_outlined,
      defaultBinding: PsShortcutBinding(
        keyId: LogicalKeyboardKey.keyS.keyId,
        ctrl: true,
        shift: true,
      ),
    ),

    // --- BRUSH & COLOR ---
    PsShortcutSpec(
      id: 'brush_decrease',
      category: 'Brush & Color',
      title: 'Decrease Brush Size',
      subtitle: 'Shrink brush / eraser radius smoothly',
      icon: Icons.remove_circle_outline_rounded,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.bracketLeft.keyId),
    ),
    PsShortcutSpec(
      id: 'brush_increase',
      category: 'Brush & Color',
      title: 'Increase Brush Size',
      subtitle: 'Enlarge brush / eraser radius smoothly',
      icon: Icons.add_circle_outline_rounded,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.bracketRight.keyId),
    ),
    PsShortcutSpec(
      id: 'color_default_bw',
      category: 'Brush & Color',
      title: 'Default Black & White Colors',
      subtitle: 'Reset foreground to Black & background to White',
      icon: Icons.contrast_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyD.keyId),
    ),
    PsShortcutSpec(
      id: 'color_swap',
      category: 'Brush & Color',
      title: 'Swap Colors / Mask Hide-Reveal',
      subtitle: 'Swap foreground/background or mask Black/White',
      icon: Icons.swap_horiz_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyX.keyId),
    ),
    PsShortcutSpec(
      id: 'color_fill_foreground',
      category: 'Brush & Color',
      title: 'Fill with Foreground Color',
      subtitle: 'Fill active layer, selection, shape, text or mask with Foreground color',
      icon: Icons.format_color_fill_rounded,
      defaultBinding: PsShortcutBinding(
        keyId: LogicalKeyboardKey.backspace.keyId,
        alt: true,
      ),
    ),
    PsShortcutSpec(
      id: 'color_fill_background',
      category: 'Brush & Color',
      title: 'Fill with Background Color',
      subtitle: 'Fill active layer, selection, shape, text or mask with Background color',
      icon: Icons.format_color_fill_outlined,
      defaultBinding: PsShortcutBinding(
        keyId: LogicalKeyboardKey.backspace.keyId,
        ctrl: true,
      ),
    ),
    PsShortcutSpec(
      id: 'mask_red_overlay',
      category: 'Brush & Color',
      title: 'Toggle Red Mask Overlay',
      subtitle: 'Show or hide Rubylith red mask preview',
      icon: Icons.layers_clear_outlined,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.backslash.keyId),
    ),

    // --- CANVAS & VIEW ---
    PsShortcutSpec(
      id: 'view_rulers',
      category: 'Canvas & View',
      title: 'Show / Hide Rulers',
      subtitle: 'Toggle top, left & bottom pixel rulers',
      icon: Icons.straighten_rounded,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.keyR.keyId, ctrl: true),
    ),
    PsShortcutSpec(
      id: 'view_guides',
      category: 'Canvas & View',
      title: 'Show / Hide Guides',
      subtitle: 'Toggle alignment guide lines on canvas',
      icon: Icons.grid_goldenratio_rounded,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.semicolon.keyId, ctrl: true),
    ),
    PsShortcutSpec(
      id: 'view_fit_screen',
      category: 'Canvas & View',
      title: 'Fit Canvas to Screen',
      subtitle: 'Reset zoom & center document inside viewport',
      icon: Icons.fit_screen_rounded,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.digit0.keyId, ctrl: true),
    ),
    PsShortcutSpec(
      id: 'view_zoom_in',
      category: 'Canvas & View',
      title: 'Zoom In Canvas',
      subtitle: 'Increase viewport magnification',
      icon: Icons.zoom_in_rounded,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.equal.keyId, ctrl: true),
    ),
    PsShortcutSpec(
      id: 'view_zoom_out',
      category: 'Canvas & View',
      title: 'Zoom Out Canvas',
      subtitle: 'Decrease viewport magnification',
      icon: Icons.zoom_out_rounded,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.minus.keyId, ctrl: true),
    ),
  ];

  static File get _file {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(appData, 'FFmpegStudioPro'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'image_studio_shortcuts.json'));
  }

  static Map<String, PsShortcutBinding> defaultsMap() => {
        for (final s in allSpecs) s.id: s.defaultBinding,
      };

  static Map<String, PsShortcutBinding> load() {
    final map = defaultsMap();
    try {
      final f = _file;
      if (!f.existsSync()) return map;
      final decoded = jsonDecode(f.readAsStringSync());
      if (decoded is Map) {
        for (final entry in decoded.entries) {
          final id = entry.key.toString();
          if (map.containsKey(id) && entry.value is Map) {
            map[id] = PsShortcutBinding.fromJson(
              Map<String, dynamic>.from(entry.value as Map),
            );
          }
        }
      }
    } catch (_) {}
    return map;
  }

  static void save(Map<String, PsShortcutBinding> bindings) {
    try {
      final overrides = <String, dynamic>{};
      for (final spec in allSpecs) {
        final cur = bindings[spec.id];
        if (cur != null && !cur.sameAs(spec.defaultBinding)) {
          overrides[spec.id] = cur.toJson();
        }
      }
      _file.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(overrides),
        flush: true,
      );
    } catch (_) {}
  }
}

/// Full-Window Photoshop-Style Image Editor Studio built directly inside the Video Editor!
class ImageEditorStudio extends StatefulWidget {
  final String? initialImagePath;
  final List<String> projectImagePaths;
  final VoidCallback onClose;
  final Future<void> Function(String imagePath, {bool addAsOverlay})
      onSendToTimeline;
  final void Function(String savedPath) onImageExported;
  final void Function(String message)? onStatusMessage;

  const ImageEditorStudio({
    super.key,
    this.initialImagePath,
    this.projectImagePaths = const [],
    required this.onClose,
    required this.onSendToTimeline,
    required this.onImageExported,
    this.onStatusMessage,
  });

  @override
  State<ImageEditorStudio> createState() => _ImageEditorStudioState();
}

class _ImageEditorStudioState extends State<ImageEditorStudio> {
  // Document Canvas Dimensions & Background
  int _docWidth = 1920;
  int _docHeight = 1080;
  String _docPresetId = 'yt_thumb';
  String _canvasBgMode = 'transparent'; // 'transparent', 'solid', 'gradient', 'blur'
  Color _canvasBgColor1 = const Color(0xFF0F172A);
  Color _canvasBgColor2 = const Color(0xFF1E1B4B);
  double _canvasBgBlur = 24.0;
  bool _showCheckerboard = true;
  bool _showBeforeOriginal = false;

  // Viewport Zoom & Pan
  double _zoom = 0.55;
  Offset _panOffset = Offset.zero;
  Size _viewportSize = const Size(900, 600);
  bool _autoFitPending = true;

  // Layer Stack (index 0 = bottom, last = top — rendered bottom-to-top, displayed top-to-bottom like Photoshop!)
  final List<PsLayer> _layers = [];
  String? _selectedLayerId;
  final Set<String> _selectedLayerIds = <String>{};
  String? _layerSelectionAnchorId;
  String? _draggingLayerId;
  String? _dragHoverLayerId;
  /// 'above' | 'below' | 'into'
  String? _dragHoverPlacement;
  bool _editingMask = false; // TRUE = Brush/Eraser paints the Layer Mask (Black=Hide, White=Reveal)!

  // Unified Pro-Studio Neutral Dark Palette (Photoshop CC / DaVinci Resolve aesthetic)
  static const Color _proBgCanvas = Color(0xFF141518);
  static const Color _proBgHeader = Color(0xFF18191C);
  static const Color _proBgPanel = Color(0xFF1E1F23);
  static const Color _proBgCard = Color(0xFF25272C);
  static const Color _proBgControl = Color(0xFF2D3036);
  static const Color _proBorder = Color(0xFF32353D);
  static const Color _proBorderSubtle = Color(0xFF2A2D34);
  static const Color _proAccent = Color(0xFF3B82F6);
  static const Color _proAccentLight = Color(0xFF60A5FA);
  static const Color _proText = Color(0xFFE5E7EB);
  static const Color _proTextMuted = Color(0xFF9CA3AF);
  static const Color _proTextDim = Color(0xFF6B7280);
  static const Color _proDanger = Color(0xFFEF4444);

  // Active Photoshop Tool & Tool Settings
  PsTool _activeTool = PsTool.move;
  double _brushSize = 60.0;
  double _brushHardness = 0.85; // 0.0 = Very Soft (gradual rub), 1.0 = Hard (1-swipe full remove)
  double _brushFlow = 1.0;      // 0.10 .. 1.0 buildup flow
  double _brushFeather = 6.0;   // Selection/Pen mask feather
  double _brushOpacity = 1.0;
  bool _showMaskOverlay = false; // Photoshop Rubylith red mask view (\)
  Color _activeColor = const Color(0xFF000000);    // Photoshop Default Foreground = Black
  Color _secondaryColor = const Color(0xFFFFFFFF); // Photoshop Default Background = White
  bool _maskBrushReveal = false; // false = Black (Hide), true = White (Reveal)
  Offset? _hoverCanvasPos;
  bool _isHandDragging = false;
  bool _shiftHeld = false;
  bool _altHeld = false;
  String? _altHoverClipLayerId;
  bool _isDirectBrushing = false;
  bool _activeStrokeTargetsMask = false;
  String? _activeStrokeTargetLayerId;

  // High-FPS Repaint Notifiers (Zero full-tree rebuilds while moving mouse or rubbing brush!)
  final ValueNotifier<Offset?> _cursorPosNotifier = ValueNotifier<Offset?>(null);
  final ValueNotifier<int> _canvasTickNotifier = ValueNotifier<int>(0);
  bool _canvasTickScheduled = false;
  bool _isBakingMask = false;
  final TextEditingController _brushSizeCtrl = TextEditingController(text: '60');
  final FocusNode _brushSizeFocusNode = FocusNode(debugLabel: 'BrushSizeInput');

  // AI Image Studio, Contextual Bar (with Embedded AI Generate/Edit Prompt) & Split Compare State
  bool _showContextualBar = true;
  bool _ctxAiPromptOpen = false;
  /// 'edit' (Gemini Edit Canvas/Selection) | 'generate' (Gemini New Image Layer) | 'fx' (Instant Offline Sliders/FX)
  String _ctxAiMode = 'edit';
  bool _splitCompareActive = false;
  final ValueNotifier<double> _splitCompareFracNotifier = ValueNotifier<double>(0.50);
  bool _isDraggingSplitDivider = false;
  ui.Image? _beforeCompareImage;
  bool _toolbarTwoColumns = true;
  double _dragLastDocX = 0.0;
  double _dragLastDocY = 0.0;
  bool _draggingMaskOnly = false;
  Offset? _moveRubberBandStartScreen;
  Offset? _moveRubberBandEndScreen;
  final Map<String, Offset> _multiDragOrigPositions = {};
  int _lastArrowUndoMs = 0;
  double _depthBokehSigma = 18.0;
  AiThumbnailSuggestion? _lastThumbSuggestion;
  String? _downloadingModelId;
  double _modelDownloadProgress = 0.0;
  final TextEditingController _aiCmdCtrl = TextEditingController();
  final FocusNode _aiCmdFocusNode = FocusNode(debugLabel: 'AiCommandInput');
  final TextEditingController _genFillPromptCtrl = TextEditingController();
  final FocusNode _genFillFocusNode = FocusNode(debugLabel: 'GenFillInput');
  final TextEditingController _studioBgPromptCtrl = TextEditingController(
      text: 'moody dark luxury studio spotlight with soft cyan rim light');
  final FocusNode _studioBgFocusNode = FocusNode(debugLabel: 'StudioBgInput');

  // Customizable Keyboard Shortcuts Map (Persistent across restarts!)
  Map<String, PsShortcutBinding> _shortcuts = _PsShortcutStore.defaultsMap();

  // Photoshop-Style Action Recorder & F1..F12 Hotkeys State
  List<PsRecordedAction> _recordedActions = [];
  bool _isRecordingAction = false;
  String _recordingActionName = '';
  String? _recordingActionHotkey;
  final List<PsActionStep> _recordingSteps = [];
  bool _isPlayingAction = false;

  // Shape Tool Defaults
  String _newShapeKind = 'rounded';
  bool _newShapeHasFill = true;
  double _newShapeStrokeWidth = 5.0;
  double _newShapeCornerRadius = 24.0;

  // Text Tool Defaults (used immediately when Text Tool is selected or new Text Layer added!)
  String _defaultFontFamily = 'Segoe UI';
  String _defaultFontDisplayName = 'Segoe UI';
  String? _defaultFontPath;
  double _defaultFontSize = 86.0;
  int _defaultFontWeightVal = 700;
  bool _defaultTextItalic = false;
  bool _defaultTextUnderline = false;
  bool _defaultTextStrikethrough = false;
  bool _defaultTextOverline = false;
  String _defaultTextCase = 'normal';
  double _defaultLineHeight = 1.20;
  double _defaultLetterSpacing = 0.0;
  double _defaultWordSpacing = 0.0;
  TextAlign _defaultTextAlign = TextAlign.center;
  bool _defaultTextRtl = false;

  // Dynamic FontLoader cache (path -> Flutter fontFamily) & Scanned Windows System Fonts
  static final Map<String, String> _fontPathFamilyCache = {};
  List<({String name, String path, bool isUrdu})>? _scannedSystemFonts;
  final ScrollController _rightPropsScrollCtrl = ScrollController();

  // Text Styles Tab (160+ Presets) Filter, Search & Live Editable Style Properties
  String _styleCategoryFilter = 'all';
  String _styleSearchQuery = '';
  bool _showStyleLiveEditor = true;
  final TextEditingController _styleSearchCtrl = TextEditingController();
  final FocusNode _styleSearchFocusNode =
      FocusNode(debugLabel: 'TextStyleSearchInput');

  // Marquee Selection State (in Document Coordinates)
  bool _marqueeIsEllipse = false;
  Rect? _selectionRect;
  Offset? _marqueeAnchor;

  // Pen & Curvature Tool Path State (in Document Coordinates)
  final List<PsPenNode> _penNodes = [];
  bool _penPathClosed = false;
  int? _penSelectedNodeIdx;
  int? _penDraggingNodeIdx;
  bool _penDraggingNewHandle = false;
  bool _penHoverClosesPath = false;
  Offset? _penHoverDocPt;
  PsTool _lastPenSubTool = PsTool.pen;
  bool _showPenFlyout = false;
  PsTool _lastTextSubTool = PsTool.text;
  bool _showTextFlyout = false;
  bool _showShapeFlyout = false;
  String _shapeCategoryFilter = 'All';

  // New 9 Photoshop Tools State
  final List<Offset> _lassoPoints = [];
  bool _lassoClosed = false;
  int _bucketTolerance = 34;
  bool _bucketContiguous = true;
  bool _blurBrushIsSharpen = false;
  double _pixelBrushStrength = 0.55;
  String _dodgeBurnRange = 'midtones'; // 'shadows' | 'midtones' | 'highlights'
  bool _spongeSaturate = true; // true = Color Pop, false = Desaturate B&W
  String _frameShapeKind = 'circle';
  Offset? _measureStartDoc;
  Offset? _measureEndDoc;
  int _lastTextUndoMs = 0;

  // Direct On-Canvas Inline Text Editor State (Photoshop WYSIWYG typing & mouse drag-select!)
  String? _inlineEditingTextLayerId;
  final FocusNode _inlineCanvasTextFocusNode =
      FocusNode(debugLabel: 'InlineCanvasTextInput');

  // Rulers & Guides State (Photoshop Style: Ctrl+R, Ctrl+;, Drag from Rulers, Snap!)
  bool _showRulers = true;
  bool _showGuides = true;
  bool _lockGuides = false;
  bool _snapToGuides = true;
  final List<double> _hGuides = [];
  final List<double> _vGuides = [];
  ({bool isHorizontal, int index})? _draggingGuide;
  static const double _rulerThickness = 10.0;

  // Interactive Gradient Drag State
  Offset? _gradDragStart;
  Offset? _gradDragEnd;

  // Interactive 4-Side Crop State (0..1 fractions)
  double _cropTop = 0.0;
  double _cropBottom = 0.0;
  double _cropLeft = 0.0;
  double _cropRight = 0.0;
  String _cropAspectLock = 'free'; // 'free', '1:1', '4:5', '9:16', '16:9'

  // Live Color Grading & LUT State
  double _brightness = 0.0;
  double _contrast = 1.0;
  double _saturation = 1.0;
  double _warmth = 0.0;
  double _highlights = 0.0;
  double _shadows = 0.0;
  double _vignette = 0.0;
  double _sharpen = 0.0;
  String? _selectedLutId;
  String? _customLutPath;
  List<double>? _activeLutMatrix;
  double _lutIntensity = 1.0;

  // Export Settings
  String _exportFormat = 'png'; // 'png', 'jpg', 'webp'
  int _exportQuality = 92;

  // Photoshop-Style Independent Right Panels (Properties Side-by-Side + Standalone Layers Panel!)
  int _rightPanelTab = 0;
  bool _showPropsPanel = true;
  bool _showLayersPanel = true;
  double _propsPanelWidth = 326.0;
  double _layersPanelWidth = 268.0;
  /// Layer Row Size: 0 = Small (Ultra Compact), 1 = Medium (Compact), 2 = Large
  int _layerRowSizeMode = 0;

  /// Photoshop Align Target: 'selection' (Between Selected Layers) | 'canvas' (Relative to Full Canvas)
  String _alignTargetMode = 'selection';

  /// Inline Layer Rename State (Double-click name, Right-click → Rename, or Pencil icon)
  String? _renamingLayerId;
  final TextEditingController _layerRenameCtrl = TextEditingController();
  final FocusNode _layerRenameFocusNode = FocusNode(debugLabel: 'LayerRenameInput');
  final TextEditingController _fontSizeCtrl = TextEditingController(text: '86');
  final FocusNode _fontSizeFocusNode = FocusNode(debugLabel: 'FontSizeInput');

  // Magic Wand (W), Clone Stamp (S), Spot Healing (J), Smart Magenta Snap & Perspective State
  int _wandTolerance = 32;
  bool _wandContiguous = true;
  PsMagicWandResult? _wandResult;
  Offset? _cloneSourceDocPt;
  Offset? _cloneStrokeStartDocPt;
  final List<Offset> _retouchLivePoints = [];
  bool _perspectiveEditMode = false;
  final List<double> _smartSnapX = [];
  final List<double> _smartSnapY = [];

  // Interactive Free-Transform Bounding Box Handle State (Corners, Edges & Rotate!)
  /// null | 'tl' | 'tr' | 'bl' | 'br' | 'mt' | 'mb' | 'ml' | 'mr' | 'rot' | 'p0'..'p3'
  String? _activeTransformHandle;
  String? _hoverTransformHandle;
  double _tfOrigX = 0;
  double _tfOrigY = 0;
  double _tfOrigW = 0;
  double _tfOrigH = 0;
  double _tfOrigScale = 1.0;
  double _tfOrigFontSize = 86.0;
  double _tfOrigRotDeg = 0.0;
  double _tfStartAngleRad = 0.0;
  Offset _tfAnchorDoc = Offset.zero;
  double _tfStartDist = 1.0;

  // Batch Enhancer State
  final List<String> _batchImagePaths = [];
  String _batchResizePreset = 'keep'; // 'keep', '1920x1080', '1080x1080', '1080x1920', '1080x1350'
  bool _batchApplyRemoveBg = false;
  bool _batchApplyColorGrade = true;
  bool _batchApplyWatermark = false;
  String _batchWatermarkText = '© Studio';
  String? _batchWatermarkLogoPath;

  // Active Drag / Drawing Transient State
  PsStroke? _activeStroke;
  Offset? _dragStartDoc;
  double _dragLayerOrigX = 0;
  double _dragLayerOrigY = 0;
  Offset? _handDragStartScreen;
  Offset _handPanStart = Offset.zero;
  bool _isDraggingShapeCreate = false;
  PsLayer? _creatingShapeLayer;
  Offset? _shapeDragOrigin;

  // Undo / Redo Stack
  final List<_PsHistorySnapshot> _undoStack = [];
  final List<_PsHistorySnapshot> _redoStack = [];

  // 60-Second Auto-Save, Crash Recovery & Unsaved-Changes Close Guard (Linked with ProjectRecoveryService!)
  late final AppLifecycleListener _lifecycleListener;
  Timer? _autosaveTimer;
  bool _hasUnsavedChanges = false;
  bool _isAutosaving = false;
  bool _isClosePromptOpen = false;
  String? _currentProjectPath;
  DateTime? _lastAutosaveAt;
  bool _hasImageAutosaveRecovery = false;
  DateTime? _imageAutosaveTime;

  bool get _hasEditableCanvasContent =>
      _layers.isNotEmpty || _canvasBgMode != 'transparent';

  // Processing / Busy Indicator
  bool _isBusy = false;
  double _busyProgress = 0.0;
  String _statusText = 'Ready — Import an image or pick a tool on the left.';

  // Text Layer Inspector Controllers & Dedicated FocusNodes (100% isolated from tool shortcuts!)
  final TextEditingController _textEditCtrl = TextEditingController();
  final TextEditingController _customWCtrl = TextEditingController(text: '1920');
  final TextEditingController _customHCtrl = TextEditingController(text: '1080');
  final TextEditingController _wmStampCtrl = TextEditingController(text: '© My Brand');
  final FocusNode _studioFocusNode = FocusNode(debugLabel: 'ImageStudioCanvas');
  final FocusNode _textEditFocusNode = FocusNode(debugLabel: 'LayerTextInput');
  final FocusNode _customWFocusNode = FocusNode(debugLabel: 'CanvasWInput');
  final FocusNode _customHFocusNode = FocusNode(debugLabel: 'CanvasHInput');
  final FocusNode _wmStampFocusNode = FocusNode(debugLabel: 'WmStampInput');
  final FocusNode _batchWmFocusNode = FocusNode(debugLabel: 'BatchWmInput');

  String? _lastAutoLoadedInitialPath;

  static const List<({String id, String label, int w, int h})> _docPresets = [
    (id: 'yt_thumb', label: 'YouTube Thumbnail (1920×1080)', w: 1920, h: 1080),
    (id: 'reels_916', label: 'Reels / Shorts (1080×1920)', w: 1080, h: 1920),
    (id: 'product_11', label: 'Product Card (1080×1080)', w: 1080, h: 1080),
    (id: 'insta_45', label: 'Portrait Post (1080×1350)', w: 1080, h: 1350),
    (id: 'hd_720', label: 'Overlay HD (1280×720)', w: 1280, h: 720),
    (id: 'custom', label: 'Custom Size...', w: 1920, h: 1080),
  ];

  PsLayer? get _selectedLayer {
    if (_selectedLayerId == null) return null;
    for (final l in _layers) {
      if (l.id == _selectedLayerId) return l;
    }
    return null;
  }

  bool _onGlobalHardwareKey(KeyEvent event) {
    final nowAlt = HardwareKeyboard.instance.isAltPressed;
    final nowShift = HardwareKeyboard.instance.isShiftPressed || nowAlt;
    if (mounted && (nowAlt != _altHeld || nowShift != _shiftHeld)) {
      setState(() {
        _altHeld = nowAlt;
        _shiftHeld = nowShift;
        if (!nowAlt) _altHoverClipLayerId = null;
      });
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onGlobalHardwareKey);
    _lifecycleListener = AppLifecycleListener(
      onExitRequested: _handleWindowCloseRequest,
    );
    _shortcuts = _PsShortcutStore.load();
    _recordedActions = PsActionStorage.loadActions();
    // Prewarm brush sprite tip for instant first-frame GPU/Skia drawAtlas!
    _PsBrushSpriteCache.prewarm(_brushHardness);

    // Check for unsaved crash / power-cut auto-save recovery snapshot!
    _hasImageAutosaveRecovery = ProjectRecoveryService.hasImageAutosave();
    _imageAutosaveTime = ProjectRecoveryService.imageAutosaveLastModified();

    // Automatic 60-Second Background Auto-Save (Non-blocking, Atomic Write + 5 Rolling Backups)
    _autosaveTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      _runBackgroundImageAutosave();
    });

    if (widget.initialImagePath != null &&
        File(widget.initialImagePath!).existsSync()) {
      _lastAutoLoadedInitialPath = widget.initialImagePath;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _importImageFileAsLayer(widget.initialImagePath!, matchCanvasIfEmpty: true);
      });
    } else if (_hasImageAutosaveRecovery) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _hasImageAutosaveRecovery && _layers.isEmpty) {
          _promptRecoverUnsavedImageSession();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant ImageEditorStudio oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialImagePath != null &&
        widget.initialImagePath != _lastAutoLoadedInitialPath &&
        _layers.isEmpty &&
        File(widget.initialImagePath!).existsSync()) {
      _lastAutoLoadedInitialPath = widget.initialImagePath;
      _importImageFileAsLayer(widget.initialImagePath!, matchCanvasIfEmpty: true);
    }
  }

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    _lifecycleListener.dispose();
    HardwareKeyboard.instance.removeHandler(_onGlobalHardwareKey);
    _textEditCtrl.dispose();
    _customWCtrl.dispose();
    _customHCtrl.dispose();
    _wmStampCtrl.dispose();
    _studioFocusNode.dispose();
    _textEditFocusNode.dispose();
    _inlineCanvasTextFocusNode.dispose();
    _layerRenameCtrl.dispose();
    _layerRenameFocusNode.dispose();
    _fontSizeCtrl.dispose();
    _fontSizeFocusNode.dispose();
    _customWFocusNode.dispose();
    _customHFocusNode.dispose();
    _wmStampFocusNode.dispose();
    _batchWmFocusNode.dispose();
    _brushSizeCtrl.dispose();
    _brushSizeFocusNode.dispose();
    _aiCmdCtrl.dispose();
    _aiCmdFocusNode.dispose();
    _genFillPromptCtrl.dispose();
    _genFillFocusNode.dispose();
    _studioBgPromptCtrl.dispose();
    _studioBgFocusNode.dispose();
    _styleSearchCtrl.dispose();
    _styleSearchFocusNode.dispose();
    _cursorPosNotifier.dispose();
    _canvasTickNotifier.dispose();
    _splitCompareFracNotifier.dispose();
    _rightPropsScrollCtrl.dispose();
    super.dispose();
  }

  // ===========================================================================
  // 100-STEP VISUAL HISTORY (UNDO / REDO / JUMP TO ANY STEP)
  // ===========================================================================
  static const int _maxHistorySteps = 250;

  _PsHistorySnapshot _captureHistory({String label = 'Edit'}) =>
      _PsHistorySnapshot(
        label: label,
        timestamp: DateTime.now(),
        docWidth: _docWidth,
        docHeight: _docHeight,
        layers: _layers.map((l) => l.copy()).toList(),
        selectedLayerId: _selectedLayerId,
        selectedLayerIds: Set<String>.from(_selectedLayerIds),
        editingMask: _editingMask,
        canvasBgMode: _canvasBgMode,
        canvasBgColor1: _canvasBgColor1,
        canvasBgColor2: _canvasBgColor2,
        canvasBgBlur: _canvasBgBlur,
        brightness: _brightness,
        contrast: _contrast,
        saturation: _saturation,
        warmth: _warmth,
        highlights: _highlights,
        shadows: _shadows,
        vignette: _vignette,
        sharpen: _sharpen,
        selectedLutId: _selectedLutId,
        customLutPath: _customLutPath,
        activeLutMatrix: _activeLutMatrix == null
            ? null
            : List<double>.from(_activeLutMatrix!),
        lutIntensity: _lutIntensity,
        hGuides: List<double>.from(_hGuides),
        vGuides: List<double>.from(_vGuides),
        cropTop: _cropTop,
        cropBottom: _cropBottom,
        cropLeft: _cropLeft,
        cropRight: _cropRight,
        cropAspectLock: _cropAspectLock,
      );

  void _pushUndo([String label = 'Edit']) {
    _hasUnsavedChanges = true;
    _undoStack.add(_captureHistory(label: label));
    if (_undoStack.length > _maxHistorySteps) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  /// Debounced micro-undo for live text typing (saves 1 snapshot at start of each typing burst)
  void _pushDebouncedTextUndo([String label = 'Edit Text']) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastTextUndoMs > 900) {
      _pushUndo(label);
    }
    _lastTextUndoMs = now;
  }

  void _restoreHistory(_PsHistorySnapshot snap) {
    setState(() {
      _hasUnsavedChanges = true;
      _docWidth = snap.docWidth;
      _docHeight = snap.docHeight;
      _customWCtrl.text = '$_docWidth';
      _customHCtrl.text = '$_docHeight';
      _layers
        ..clear()
        ..addAll(snap.layers.map((l) => l.copy()));
      _selectedLayerId = snap.selectedLayerId;
      _selectedLayerIds
        ..clear()
        ..addAll(snap.selectedLayerIds.isNotEmpty
            ? snap.selectedLayerIds
            : (snap.selectedLayerId != null ? [snap.selectedLayerId!] : const []));
      _layerSelectionAnchorId = snap.selectedLayerId;
      _editingMask = snap.editingMask;
      _canvasBgMode = snap.canvasBgMode;
      _canvasBgColor1 = snap.canvasBgColor1;
      _canvasBgColor2 = snap.canvasBgColor2;
      _canvasBgBlur = snap.canvasBgBlur;
      _brightness = snap.brightness;
      _contrast = snap.contrast;
      _saturation = snap.saturation;
      _warmth = snap.warmth;
      _highlights = snap.highlights;
      _shadows = snap.shadows;
      _vignette = snap.vignette;
      _sharpen = snap.sharpen;
      _selectedLutId = snap.selectedLutId;
      _customLutPath = snap.customLutPath;
      _activeLutMatrix = snap.activeLutMatrix == null
          ? null
          : List<double>.from(snap.activeLutMatrix!);
      _lutIntensity = snap.lutIntensity;
      _hGuides
        ..clear()
        ..addAll(snap.hGuides);
      _vGuides
        ..clear()
        ..addAll(snap.vGuides);
      _cropTop = snap.cropTop;
      _cropBottom = snap.cropBottom;
      _cropLeft = snap.cropLeft;
      _cropRight = snap.cropRight;
      _cropAspectLock = snap.cropAspectLock;
      final sel = _selectedLayer;
      if (sel != null && sel.type == 'text') {
        _textEditCtrl.text = sel.text;
      }
    });
    _canvasTickNotifier.value++;
    final sel = _selectedLayer;
    if (sel != null && sel.hasMask) {
      _bakeLayerMaskCache(sel);
    }
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    final prev = _undoStack.removeLast();
    _redoStack.add(_captureHistory(label: prev.label));
    if (_redoStack.length > _maxHistorySteps) {
      _redoStack.removeAt(0);
    }
    _restoreHistory(prev);
    _setStatus('Undo "${prev.label}" (${_undoStack.length}/$_maxHistorySteps)');
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    final next = _redoStack.removeLast();
    _undoStack.add(_captureHistory(label: next.label));
    if (_undoStack.length > _maxHistorySteps) {
      _undoStack.removeAt(0);
    }
    _restoreHistory(next);
    _setStatus('Redo "${next.label}" (${_undoStack.length}/$_maxHistorySteps)');
  }

  /// Jumps directly to ANY state in the 100-Step History Panel (backward or forward!)
  void _jumpToHistoryIndex(int targetIndex) {
    final curIdx = _undoStack.length;
    if (targetIndex == curIdx) return;
    if (targetIndex < curIdx) {
      final stepsBack = curIdx - targetIndex;
      for (int i = 0; i < stepsBack && _undoStack.isNotEmpty; i++) {
        final prev = _undoStack.removeLast();
        _redoStack.add(_captureHistory(label: prev.label));
        if (i == stepsBack - 1) {
          _restoreHistory(prev);
        } else {
          // Fast silent restore for intermediate steps
          _layers
            ..clear()
            ..addAll(prev.layers.map((l) => l.copy()));
          _docWidth = prev.docWidth;
          _docHeight = prev.docHeight;
          _selectedLayerId = prev.selectedLayerId;
          _editingMask = prev.editingMask;
          _canvasBgMode = prev.canvasBgMode;
          _canvasBgColor1 = prev.canvasBgColor1;
          _canvasBgColor2 = prev.canvasBgColor2;
          _brightness = prev.brightness;
          _contrast = prev.contrast;
          _saturation = prev.saturation;
          _warmth = prev.warmth;
          _highlights = prev.highlights;
          _shadows = prev.shadows;
          _vignette = prev.vignette;
          _sharpen = prev.sharpen;
          _selectedLutId = prev.selectedLutId;
          _lutIntensity = prev.lutIntensity;
        }
      }
      _setStatus('Jumped back to History Step #$targetIndex');
    } else {
      final stepsFwd = targetIndex - curIdx;
      for (int i = 0; i < stepsFwd && _redoStack.isNotEmpty; i++) {
        final next = _redoStack.removeLast();
        _undoStack.add(_captureHistory(label: next.label));
        if (i == stepsFwd - 1) {
          _restoreHistory(next);
        } else {
          _layers
            ..clear()
            ..addAll(next.layers.map((l) => l.copy()));
          _docWidth = next.docWidth;
          _docHeight = next.docHeight;
          _selectedLayerId = next.selectedLayerId;
          _editingMask = next.editingMask;
          _canvasBgMode = next.canvasBgMode;
          _canvasBgColor1 = next.canvasBgColor1;
          _canvasBgColor2 = next.canvasBgColor2;
          _brightness = next.brightness;
          _contrast = next.contrast;
          _saturation = next.saturation;
          _warmth = next.warmth;
          _highlights = next.highlights;
          _shadows = next.shadows;
          _vignette = next.vignette;
          _sharpen = next.sharpen;
          _selectedLutId = next.selectedLutId;
          _lutIntensity = next.lutIntensity;
        }
      }
      _setStatus('Jumped forward to History Step #$targetIndex');
    }
  }

  /// VSync Frame-Coalesced Repaint Scheduler (silky 120-240Hz trackpad/mouse brush!)
  void _scheduleCanvasTick() {
    if (_canvasTickScheduled) return;
    _canvasTickScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _canvasTickScheduled = false;
      if (mounted) _canvasTickNotifier.value++;
    });
  }

  /// Asynchronously bakes ALL completed mask strokes of [layer] into ONE single GPU ui.Image
  /// so painting new mask strokes is ALWAYS O(1) constant-time — zero lag even after 200 strokes!
  Future<void> _bakeLayerMaskCache(PsLayer layer) async {
    if (!layer.hasMask || _isBakingMask) return;
    final strokeCount = layer.maskStrokes.length;
    final inverted = layer.maskInverted;
    final w = _docWidth.clamp(64, 4096);
    final h = _docHeight.clamp(64, 4096);
    if (layer.cachedMaskImage != null &&
        layer.cachedMaskStrokeCount == strokeCount &&
        layer.cachedMaskInverted == inverted &&
        layer.cachedMaskW == w &&
        layer.cachedMaskH == h) {
      return;
    }

    _isBakingMask = true;
    try {
      final rec = ui.PictureRecorder();
      final docRect = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
      final c = Canvas(rec, docRect);
      if (!inverted) {
        c.drawRect(docRect, Paint()..color = const Color(0xFFFFFFFF));
      }
      final snapshotStrokes = List<PsStroke>.from(layer.maskStrokes);
      for (final st in snapshotStrokes) {
        _PsDocumentPainter.drawStrokeStatic(c, st, isMaskMode: true);
      }
      final pic = rec.endRecording();
      final baked = await pic.toImage(w, h);
      pic.dispose();
      if (!mounted) {
        baked.dispose();
        return;
      }
      if (layer.maskStrokes.length == strokeCount &&
          layer.maskInverted == inverted) {
        layer.cachedMaskImage = baked;
        layer.cachedMaskStrokeCount = strokeCount;
        layer.cachedMaskInverted = inverted;
        layer.cachedMaskW = w;
        layer.cachedMaskH = h;
        _scheduleCanvasTick();
      } else {
        baked.dispose();
      }
    } catch (_) {
    } finally {
      _isBakingMask = false;
    }
  }

  // ===========================================================================
  // PHOTOSHOP-STYLE ACTION RECORDER & HOTKEY AUTOMATION (F1..F12)
  // ===========================================================================
  void _recordActionStep(
    String type,
    String label, [
    Map<String, dynamic> params = const {},
  ]) {
    if (!_isRecordingAction || _isPlayingAction) return;
    setState(() {
      _recordingSteps.add(PsActionStep(type: type, label: label, params: params));
      _statusText = '● REC "${_recordingActionName}" (${_recordingSteps.length} steps): $label';
    });
  }

  void _startRecordingNewAction(String name, String? hotkey) {
    setState(() {
      _isRecordingAction = true;
      _recordingActionName = name.trim().isEmpty
          ? 'Action ${_recordedActions.length + 1}'
          : name.trim();
      _recordingActionHotkey = hotkey;
      _recordingSteps.clear();
      _statusText =
          '● RECORDING "$_recordingActionName"${hotkey != null ? " [$hotkey]" : ""} — Perform your edits now, then click Stop!';
    });
  }

  void _stopAndSaveRecordedAction() {
    if (!_isRecordingAction) return;
    if (_recordingSteps.isEmpty) {
      setState(() {
        _isRecordingAction = false;
        _statusText = 'Recording stopped (0 steps recorded).';
      });
      return;
    }
    final hk = _recordingActionHotkey;
    setState(() {
      // Unbind same hotkey from any previous action so F1..F12 stays unique
      if (hk != null) {
        for (final a in _recordedActions) {
          if (a.hotkey == hk) a.hotkey = null;
        }
      }
      final act = PsRecordedAction(
        id: 'act_${DateTime.now().microsecondsSinceEpoch}',
        name: _recordingActionName,
        hotkey: hk,
        steps: List<PsActionStep>.from(_recordingSteps),
      );
      _recordedActions.insert(0, act);
      PsActionStorage.saveActions(_recordedActions);
      _isRecordingAction = false;
      _recordingSteps.clear();
      _statusText =
          'Saved Action "${act.name}" (${act.steps.length} steps)${hk != null ? " — Press $hk anytime to run!" : ""}';
    });
  }

  Future<void> _playRecordedAction(PsRecordedAction action) async {
    if (_isBusy || _isPlayingAction) return;
    if (action.steps.isEmpty) {
      _setStatus('Action "${action.name}" has no steps.');
      return;
    }
    _isPlayingAction = true;
    _pushUndo('Action: ${action.name}');
    _setStatus('▶ Running Action "${action.name}" (${action.steps.length} steps)...');
    try {
      for (int i = 0; i < action.steps.length; i++) {
        if (!mounted) break;
        final st = action.steps[i];
        _setStatus('▶ [${i + 1}/${action.steps.length}] ${action.name}: ${st.label}...');
        final pm = st.params;
        switch (st.type) {
          case 'select_image':
            final imgL = _targetImageLayer;
            if (imgL != null) setState(() => _selectedLayerId = imgL.id);
            break;
          case 'remove_bg':
            await _handleRemoveBackgroundOnSelected();
            break;
          case 'add_mask':
            _addOrToggleLayerMask(inverted: pm['inverted'] == true);
            break;
          case 'invert_mask':
            final sel = _selectedLayer ?? _targetImageLayer;
            if (sel != null && sel.hasMask) {
              setState(() {
                sel.maskInverted = !sel.maskInverted;
                sel.invalidateMaskCache();
              });
            }
            break;
          case 'auto_enhance':
            await _handleOneTapAutoEnhance();
            break;
          case 'ai_relight':
            await _handleAiLowLightRelight();
            break;
          case 'ai_upscale':
            final sc = (pm['scale'] is num) ? (pm['scale'] as num).toInt() : 2;
            await _handleAiUpscale(sc);
            break;
          case 'ai_smart_select':
            await _handleAiSmartSelect();
            break;
          case 'ai_depth_bokeh':
            await _handleAiTextBehindSubject();
            break;
          case 'ai_studio_bg':
            await _handleAiStudioBackground(
                customPrompt: pm['prompt']?.toString());
            break;
          case 'ai_gen_expand':
            final ew = (pm['w'] is num) ? (pm['w'] as num).toInt() : 1920;
            final eh = (pm['h'] is num) ? (pm['h'] as num).toInt() : 1080;
            await _handleAiGenerativeExpand(ew, eh,
                customPrompt: pm['prompt']?.toString() ?? '');
            break;
          case 'apply_lut':
            final lid = pm['lutId']?.toString();
            final lname = pm['lutName']?.toString() ?? 'LUT';
            if (lid != null) await _selectBuiltInLut(lid, lname);
            break;
          case 'canvas_resize':
            final rw = (pm['w'] is num) ? (pm['w'] as num).toInt() : _docWidth;
            final rh = (pm['h'] is num) ? (pm['h'] as num).toInt() : _docHeight;
            _applyCanvasSize(rw, rh);
            break;
          case 'canvas_bg_mode':
            final m = pm['mode']?.toString();
            if (m != null) setState(() => _canvasBgMode = m);
            break;
          case 'layer_fit_fill':
            _fitOrFillSelectedLayer(fill: pm['fill'] == true);
            break;
          case 'layer_flip':
            final sel = _selectedLayer;
            if (sel != null) {
              setState(() {
                if (pm['horizontal'] == true) {
                  sel.flipH = !sel.flipH;
                } else {
                  sel.flipV = !sel.flipV;
                }
              });
            }
            break;
          case 'layer_rotate90':
            final sel = _selectedLayer;
            if (sel != null) {
              setState(() => sel.rotationDeg = (sel.rotationDeg + 90) % 360);
            }
            break;
          case 'layer_shadow':
            final sel = _selectedLayer;
            if (sel != null) {
              setState(() {
                if (pm.containsKey('drop')) sel.dropShadowEnabled = pm['drop'] == true;
                if (pm.containsKey('contact')) {
                  sel.contactShadowEnabled = pm['contact'] == true;
                }
              });
            }
            break;
          case 'apply_text_style':
            final sid = pm['styleId']?.toString();
            if (sid != null) {
              final hit = PsTextStyleLibrary.allStyles
                  .where((e) => e.id == sid)
                  .firstOrNull;
              if (hit != null) await _applyTextStylePreset(hit);
            }
            break;
          case 'add_watermark':
            _addWatermarkStampLayer(isLogo: pm['isLogo'] == true);
            break;
          case 'export_image':
            final prevFmt = _exportFormat;
            final reqFmt = pm['format']?.toString();
            if (reqFmt != null && reqFmt.isNotEmpty) _exportFormat = reqFmt;
            final toTl = pm['sendToTimeline'] == true;
            await _exportDocument(sendToTimeline: toTl, saveAsDialog: false);
            _exportFormat = prevFmt;
            break;
        }
      }
      _setStatus('✓ Completed Action "${action.name}" (${action.steps.length} steps)!');
    } catch (e) {
      _setStatus('Action "${action.name}" Error: $e');
    } finally {
      _isPlayingAction = false;
    }
  }

  void _setStatus(String msg) {
    if (!mounted) return;
    setState(() => _statusText = msg);
    widget.onStatusMessage?.call(msg);
  }

  // ===========================================================================
  // IMAGE DECODING & LAYER CREATION
  // ===========================================================================
  Future<ui.Image?> _decodeFileToUiImage(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  Future<void> _pickAndImportImage() async {
    if (_isBusy) return;
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Open Image Layer (PNG, JPG, WEBP)',
      type: FileType.image,
      allowMultiple: true,
    );
    if (res == null) return;
    for (final pth in res.paths.whereType<String>()) {
      await _importImageFileAsLayer(pth, matchCanvasIfEmpty: _layers.isEmpty);
    }
  }

  Future<void> _importImageFileAsLayer(
    String path, {
    bool matchCanvasIfEmpty = false,
  }) async {
    if (!File(path).existsSync()) return;
    final img = await _decodeFileToUiImage(path);
    if (img == null || !mounted) {
      _setStatus('Could not decode image: ${p.basename(path)}');
      return;
    }
    _pushUndo();
    setState(() {
      if (matchCanvasIfEmpty && _layers.isEmpty) {
        final iw = img.width.clamp(128, 4096);
        final ih = img.height.clamp(128, 4096);
        _docWidth = iw;
        _docHeight = ih;
        _docPresetId = 'custom';
        _customWCtrl.text = '$_docWidth';
        _customHCtrl.text = '$_docHeight';
        _autoFitPending = true;
      }
      final fitScale = math.min(
        _docWidth / math.max(1, img.width),
        _docHeight / math.max(1, img.height),
      );
      final w = (img.width * fitScale).clamp(64.0, _docWidth.toDouble());
      final h = (img.height * fitScale).clamp(64.0, _docHeight.toDouble());
      final layer = PsLayer(
        id: 'img_${DateTime.now().microsecondsSinceEpoch}',
        name: p.basenameWithoutExtension(path),
        type: 'image',
        x: _docWidth / 2.0,
        y: _docHeight / 2.0,
        width: w,
        height: h,
        imagePath: path,
        originalImagePath: path,
        decodedImage: img,
      );
      _layers.add(layer);
      _setSingleLayerSelection(layer.id);
      _editingMask = false;
      _statusText = 'Added Image Layer: ${p.basename(path)} (${img.width}×${img.height})';
    });
    _recordActionStep('select_image', 'Select Image Layer');
  }

  bool _isLayerSelected(String id) =>
      _selectedLayerIds.contains(id) || _selectedLayerId == id;

  void _setSingleLayerSelection(String? id, {bool clearMaskMode = false}) {
    _selectedLayerId = id;
    _selectedLayerIds.clear();
    if (id != null) {
      _selectedLayerIds.add(id);
    }
    _layerSelectionAnchorId = id;
    if (clearMaskMode) _editingMask = false;
  }

  /// Returns the drawable (non-group) layer directly beneath [layer] in `_layers`, or null.
  PsLayer? _drawableLayerBelow(PsLayer layer) {
    if (layer.type == 'group') return null;
    final idx = _layers.indexOf(layer);
    if (idx <= 0) return null;
    for (int i = idx - 1; i >= 0; i--) {
      if (_layers[i].type != 'group') return _layers[i];
    }
    return null;
  }

  bool _canClipLayerToBelow(PsLayer? layer) =>
      layer != null && _drawableLayerBelow(layer) != null;

  /// True if [layer] is the base layer of a Photoshop Clipping Mask (has >=1 clipped layer above it).
  bool _isBaseOfClippingMask(PsLayer layer) {
    if (layer.type == 'group' || layer.clippedToBelow) return false;
    final idx = _layers.indexOf(layer);
    if (idx == -1) return false;
    for (int i = idx + 1; i < _layers.length; i++) {
      final above = _layers[i];
      if (above.type == 'group') continue;
      return above.clippedToBelow;
    }
    return false;
  }

  /// Ensures no group header or bottom-most drawable layer is ever left in an invalid clipped state.
  void _sanitizeClippingMasks() {
    bool hasValidBase = false;
    for (final l in _layers) {
      if (l.type == 'group') {
        l.clippedToBelow = false;
        continue;
      }
      if (!hasValidBase) {
        l.clippedToBelow = false;
      }
      hasValidBase = true;
    }
  }

  /// Creates or Releases a Photoshop-style Clipping Mask on [target] (or active selected layer).
  void _toggleClippingMask([PsLayer? target]) {
    final l = target ?? _selectedLayer;
    if (l == null || l.type == 'group') {
      _setStatus('Select an image, text, shape, gradient, or paint layer to clip.');
      return;
    }
    final below = _drawableLayerBelow(l);
    if (!l.clippedToBelow && below == null) {
      _setStatus('Place another layer below "${l.name}" first to create a Clipping Mask.');
      return;
    }
    final nextVal = !l.clippedToBelow;
    _pushUndo(nextVal ? 'Create Clipping Mask' : 'Release Clipping Mask');
    setState(() {
      l.clippedToBelow = nextVal;
      _sanitizeClippingMasks();
      _statusText = nextVal
          ? 'Clipped "${l.name}" to "${below?.name ?? 'layer below'}" (${_sc('layer_clipping_mask')} or Alt+Click to release)'
          : 'Released Clipping Mask on "${l.name}"';
    });
    _studioFocusNode.requestFocus();
    _scheduleCanvasTick();
  }

  /// Starts inline renaming for ANY layer (Image, Text, Shape, Group, Smart Object, Adjustment)
  void _startRenamingLayer(PsLayer layer) {
    _layerRenameCtrl.value = TextEditingValue(
      text: layer.name,
      selection: TextSelection(baseOffset: 0, extentOffset: layer.name.length),
    );
    setState(() {
      _renamingLayerId = layer.id;
      if (!_isLayerSelected(layer.id)) {
        _setSingleLayerSelection(layer.id);
      }
      _statusText = 'Renaming "${layer.name}" — Press Enter to save or Esc to cancel';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _layerRenameFocusNode.requestFocus();
    });
  }

  /// Commits or cancels the active inline layer rename (with full Undo support!)
  void _commitLayerRename({bool cancel = false}) {
    final targetId = _renamingLayerId;
    if (targetId == null) return;
    final layer = _layers.where((l) => l.id == targetId).firstOrNull;
    final trimmed = _layerRenameCtrl.text.trim();
    if (!cancel && layer != null && trimmed.isNotEmpty && trimmed != layer.name) {
      _pushUndo('Rename Layer');
      setState(() {
        layer.name = trimmed;
        _renamingLayerId = null;
        _statusText = 'Renamed layer to "$trimmed"';
      });
    } else {
      setState(() {
        _renamingLayerId = null;
        if (cancel) _statusText = 'Layer rename cancelled.';
      });
    }
    _studioFocusNode.requestFocus();
  }

  /// Shows Photoshop-Style Right-Click Context Menu on any Layer Row (Create/Release Clipping Mask, Mask, Duplicate, Delete)
  Future<void> _showLayerContextMenu(PsLayer layer, Offset globalPos) async {
    final canClip = _canClipLayerToBelow(layer);
    final isGroup = layer.type == 'group';
    final chosen = await showMenu<String>(
      context: context,
      color: _proBgPanel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(7),
        side: const BorderSide(color: _proBorder),
      ),
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        globalPos.dx + 1,
        globalPos.dy + 1,
      ),
      items: [
        const PopupMenuItem<String>(
          value: 'rename',
          height: 32,
          child: Row(
            children: [
              Icon(Icons.drive_file_rename_outline_rounded,
                  size: 14, color: _proAccentLight),
              SizedBox(width: 8),
              Expanded(
                child: Text('Rename Layer',
                    style: TextStyle(fontSize: 11, color: _proText)),
              ),
              Text(
                'Dbl-Click',
                style: TextStyle(
                    fontSize: 9.2,
                    fontFamily: 'Consolas',
                    color: _proTextDim),
              ),
            ],
          ),
        ),
        if (!isGroup)
          PopupMenuItem<String>(
            value: 'clip',
            enabled: canClip || layer.clippedToBelow,
            height: 32,
            child: Row(
              children: [
                Icon(
                  Icons.subdirectory_arrow_right_rounded,
                  size: 14,
                  color: (canClip || layer.clippedToBelow)
                      ? _proAccentLight
                      : _proTextDim,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    layer.clippedToBelow
                        ? 'Release Clipping Mask'
                        : 'Create Clipping Mask',
                    style: TextStyle(
                      fontSize: 11,
                      color: (canClip || layer.clippedToBelow)
                          ? _proText
                          : _proTextDim,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  _sc('layer_clipping_mask'),
                  style: const TextStyle(
                      fontSize: 9.5,
                      fontFamily: 'Consolas',
                      color: _proTextDim),
                ),
              ],
            ),
          ),
        if (!isGroup)
          PopupMenuItem<String>(
            value: 'mask',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.masks_outlined,
                    size: 14, color: _proTextMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    layer.hasMask ? 'Paint Layer Mask' : 'Add Layer Mask',
                    style: const TextStyle(fontSize: 11, color: _proText),
                  ),
                ),
                Text(
                  _sc('layer_toggle_mask'),
                  style: const TextStyle(
                      fontSize: 9.5,
                      fontFamily: 'Consolas',
                      color: _proTextDim),
                ),
              ],
            ),
          ),
        if (!isGroup && layer.hasMask)
          PopupMenuItem<String>(
            value: 'toggle_mask_link',
            height: 32,
            child: Row(
              children: [
                Icon(
                  layer.maskLinked ? Icons.link_off_rounded : Icons.link_rounded,
                  size: 14,
                  color: _proAccentLight,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    layer.maskLinked
                        ? 'Unlink Mask from Layer'
                        : 'Link Mask to Layer',
                    style: const TextStyle(fontSize: 11, color: _proText),
                  ),
                ),
              ],
            ),
          ),
        if (!isGroup && layer.hasMask)
          const PopupMenuItem<String>(
            value: 'del_mask_only',
            height: 32,
            child: Row(
              children: [
                Icon(Icons.layers_clear_outlined,
                    size: 14, color: _proDanger),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Delete Layer Mask Only',
                    style: TextStyle(fontSize: 11, color: _proDanger),
                  ),
                ),
              ],
            ),
          ),
        if (!isGroup)
          PopupMenuItem<String>(
            value: 'dup',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.copy_outlined,
                    size: 14, color: _proTextMuted),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Duplicate Layer',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
                Text(
                  _sc('layer_duplicate'),
                  style: const TextStyle(
                      fontSize: 9.5,
                      fontFamily: 'Consolas',
                      color: _proTextDim),
                ),
              ],
            ),
          ),
        if (!isGroup && layer.type != 'adjustment')
          PopupMenuItem<String>(
            value: 'fx',
            height: 32,
            child: Row(
              children: [
                const Text('fx',
                    style: TextStyle(
                        fontSize: 11,
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.w800,
                        color: _proAccentLight)),
                const SizedBox(width: 9),
                const Expanded(
                  child: Text('Layer Styles (Stroke, Glow, Bevel...)',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
              ],
            ),
          ),
        if (!isGroup)
          PopupMenuItem<String>(
            value: layer.type == 'smart_object' ? 'unpack_smart' : 'to_smart',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.inventory_2_outlined,
                    size: 14, color: _proAccentLight),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    layer.type == 'smart_object'
                        ? 'Unpack / Edit Smart Object'
                        : 'Convert to Smart Object',
                    style: const TextStyle(fontSize: 11, color: _proText),
                  ),
                ),
              ],
            ),
          ),
        if (!isGroup)
          PopupMenuItem<String>(
            value: 'merge',
            height: 32,
            child: Row(
              children: [
                const Icon(Icons.merge_type_rounded,
                    size: 14, color: _proTextMuted),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Merge Selected / Down',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
                Text(
                  _sc('layer_merge_selected'),
                  style: const TextStyle(
                      fontSize: 9.5,
                      fontFamily: 'Consolas',
                      color: _proTextDim),
                ),
              ],
            ),
          ),
        if (!isGroup)
          PopupMenuItem<String>(
            value: 'export_layer',
            height: 32,
            child: const Row(
              children: [
                Icon(Icons.save_alt_rounded, size: 14, color: _proAccentLight),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Export This Layer As...',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
              ],
            ),
          ),
        const PopupMenuDivider(height: 6),
        PopupMenuItem<String>(
          value: 'del',
          height: 32,
          child: Row(
            children: [
              const Icon(Icons.delete_outline_rounded,
                  size: 14, color: _proDanger),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Delete Layer',
                    style: TextStyle(fontSize: 11, color: _proDanger)),
              ),
              Text(
                _sc('edit_delete'),
                style: const TextStyle(
                    fontSize: 9.5,
                    fontFamily: 'Consolas',
                    color: _proTextDim),
              ),
            ],
          ),
        ),
      ],
    );
    if (!mounted || chosen == null) return;
    if (!_isLayerSelected(layer.id)) {
      setState(() => _setSingleLayerSelection(layer.id));
    }
    switch (chosen) {
      case 'rename':
        _startRenamingLayer(layer);
        break;
      case 'clip':
        _toggleClippingMask(layer);
        break;
      case 'mask':
        _addOrToggleLayerMask();
        break;
      case 'toggle_mask_link':
        setState(() {
          layer.maskLinked = !layer.maskLinked;
          _statusText = layer.maskLinked
              ? 'Linked Mask to "${layer.name}"'
              : 'Unlinked Mask from "${layer.name}" — move layer or mask independently!';
        });
        break;
      case 'del_mask_only':
        _deleteLayerMaskOnly(layer);
        break;
      case 'dup':
        _duplicateSelectedLayer();
        break;
      case 'fx':
        _showLayerStylesFxDialog(layer);
        break;
      case 'to_smart':
        _convertSelectedToSmartObject();
        break;
      case 'unpack_smart':
        _unpackSmartObject(layer);
        break;
      case 'merge':
        _mergeOrStampLayers(stampAllVisible: false);
        break;
      case 'export_layer':
        _openProExportDialogAndSave(defaultSelectedLayerOnly: true);
        break;
      case 'del':
        _deleteSelectedLayers();
        break;
    }
  }

  /// Photoshop-Style Layer Row Click:
  /// - Shift + Click: selects continuous range from anchor layer to clicked layer (inclusive!)
  /// - Ctrl / Cmd + Click: toggles individual layer in/out of multi-selection
  /// - Normal Click: selects single layer & updates anchor
  void _handleLayerRowClick(PsLayer layer, {bool fromMaskThumb = false}) {
    final pressed = HardwareKeyboard.instance.logicalKeysPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed ||
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final isCtrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final isAlt = HardwareKeyboard.instance.isAltPressed ||
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    final isGroup = layer.type == 'group';

    // Photoshop Alt+Click on upper layer -> instant Clip / Unclip to layer below!
    if (isAlt && !isCtrl && !isShift && !fromMaskThumb && !isGroup) {
      _toggleClippingMask(layer);
      return;
    }

    setState(() {
      if (isShift && !fromMaskThumb) {
        final rows = _buildVisibleLayerDisplayRows();
        final anchorId = _layerSelectionAnchorId ?? _selectedLayerId ?? layer.id;
        final idxA = rows.indexWhere((r) => r.layer.id == anchorId);
        final idxB = rows.indexWhere((r) => r.layer.id == layer.id);
        if (idxA != -1 && idxB != -1) {
          final lo = math.min(idxA, idxB);
          final hi = math.max(idxA, idxB);
          _selectedLayerIds.clear();
          for (int k = lo; k <= hi; k++) {
            _selectedLayerIds.add(rows[k].layer.id);
          }
          // Keep full range in _selectedLayerIds and preserve original anchor!
          _selectedLayerId = layer.id;
          _layerSelectionAnchorId ??= anchorId;
          _editingMask = false;
          _statusText =
              'Selected ${_selectedLayerIds.length} layers (Press Backspace / Delete to remove)';
        } else {
          _setSingleLayerSelection(layer.id, clearMaskMode: true);
        }
      } else if (isCtrl && !fromMaskThumb) {
        if (_selectedLayerIds.isEmpty && _selectedLayerId != null) {
          _selectedLayerIds.add(_selectedLayerId!);
        }
        if (_selectedLayerIds.contains(layer.id)) {
          _selectedLayerIds.remove(layer.id);
          if (_selectedLayerId == layer.id) {
            _selectedLayerId =
                _selectedLayerIds.isNotEmpty ? _selectedLayerIds.last : null;
          }
        } else {
          _selectedLayerIds.add(layer.id);
          // Do NOT clear _selectedLayerIds — keep multi-selection intact!
          _selectedLayerId = layer.id;
          _layerSelectionAnchorId = layer.id;
        }
        _editingMask = false;
        _statusText = _selectedLayerIds.length > 1
            ? 'Selected ${_selectedLayerIds.length} layers (Backspace to delete)'
            : 'Selected "${layer.name}"';
      } else {
        _setSingleLayerSelection(layer.id);
        if (fromMaskThumb && layer.hasMask && !isGroup) {
          _editingMask = true;
          _activeTool = PsTool.brush;
        } else if (layer.hasMask &&
            layer.type != 'paint' &&
            !isGroup &&
            (_activeTool == PsTool.brush || _activeTool == PsTool.eraser)) {
          _editingMask = true;
        } else {
          _editingMask = false;
        }
      }

      if (layer.type == 'text') {
        _textEditCtrl.text = layer.text;
      }
    });
    _studioFocusNode.requestFocus();
    _scheduleCanvasTick();
  }

  /// Selects ALL layers in the document (e.g. for instant bulk Delete or Grouping)
  void _selectAllLayers() {
    if (_layers.isEmpty) return;
    setState(() {
      _selectedLayerIds
        ..clear()
        ..addAll(_layers.map((l) => l.id));
      _selectedLayerId = _layers.last.id;
      _layerSelectionAnchorId = _layers.first.id;
      _editingMask = false;
      _statusText =
          'Selected all ${_selectedLayerIds.length} layers (Press Backspace to delete all)';
    });
    _studioFocusNode.requestFocus();
    _scheduleCanvasTick();
  }

  /// Reorders one dragged layer (or ALL Shift/Ctrl multi-selected layers, plus any group children!)
  /// relative to [targetLayerId] with placement: 'above' | 'below' | 'into' (for groups).
  void _reorderDraggedLayers({
    required String draggedId,
    required String targetLayerId,
    required String placement, // 'above' | 'below' | 'into'
  }) {
    if (draggedId == targetLayerId) return;
    final targetLayer =
        _layers.where((l) => l.id == targetLayerId).firstOrNull;
    if (targetLayer == null) return;

    // Determine exact set of layer IDs to move (multi-select block OR single layer)
    final moveIds = <String>{};
    if (_selectedLayerIds.contains(draggedId) && _selectedLayerIds.length > 1) {
      moveIds.addAll(_selectedLayerIds);
    } else {
      moveIds.add(draggedId);
    }

    // If any moved item is a Group folder, bring all of its child layers along so the group stays intact!
    final movedGroupIds = _layers
        .where((l) => moveIds.contains(l.id) && l.type == 'group')
        .map((l) => l.id)
        .toSet();
    if (movedGroupIds.isNotEmpty) {
      for (final l in _layers) {
        if (l.groupId != null && movedGroupIds.contains(l.groupId)) {
          moveIds.add(l.id);
        }
      }
    }

    // Never allow dropping onto one of the dragged layers themselves
    if (moveIds.contains(targetLayerId)) return;

    // Extract moved layers preserving their existing relative z-order in _layers
    final movedLayers =
        _layers.where((l) => moveIds.contains(l.id)).toList();
    if (movedLayers.isEmpty) return;

    final movingAnyGroup = movedLayers.any((l) => l.type == 'group');
    final draggedPrimary =
        movedLayers.where((l) => l.id == draggedId).firstOrNull ??
            movedLayers.first;

    _pushUndo(movedLayers.length == 1
        ? 'Move "${draggedPrimary.name}"'
        : 'Reorder ${movedLayers.length} Layers');

    setState(() {
      _layers.removeWhere((l) => moveIds.contains(l.id));

      final tIdx = _layers.indexWhere((l) => l.id == targetLayerId);
      if (tIdx == -1) {
        _layers.addAll(movedLayers);
      } else {
        // Update group membership cleanly for non-group dragged layers
        if (!movingAnyGroup) {
          if (targetLayer.type == 'group' && placement == 'into') {
            for (final ml in movedLayers) {
              ml.groupId = targetLayer.id;
            }
            targetLayer.groupExpanded = true;
          } else if (targetLayer.type == 'group' &&
              placement == 'below' &&
              targetLayer.groupExpanded) {
            for (final ml in movedLayers) {
              ml.groupId = targetLayer.id;
            }
          } else if (targetLayer.type != 'group' &&
              targetLayer.groupId != null) {
            for (final ml in movedLayers) {
              ml.groupId = targetLayer.groupId;
            }
          } else {
            for (final ml in movedLayers) {
              ml.groupId = null;
            }
          }
        }

        // Remember: _layers is bottom-to-top (0 = back, length = front),
        // while the Layers Panel displays top-to-bottom!
        // So 'above' in display => HIGHER index (tIdx + 1) in _layers.
        // And 'below' / 'into' in display => LOWER index (tIdx) in _layers.
        final int insertIdx =
            (placement == 'above') ? (tIdx + 1) : tIdx;
        _layers.insertAll(insertIdx.clamp(0, _layers.length), movedLayers);
      }

      _sanitizeClippingMasks();

      // Keep selection focused on the dragged layer(s)
      if (movedLayers.length == 1) {
        _setSingleLayerSelection(draggedPrimary.id);
      } else {
        _selectedLayerId = draggedPrimary.id;
      }

      _draggingLayerId = null;
      _dragHoverLayerId = null;
      _dragHoverPlacement = null;

      final posWord = placement == 'into'
          ? 'into "${targetLayer.name}"'
          : (placement == 'above'
              ? 'above "${targetLayer.name}"'
              : 'below "${targetLayer.name}"');
      _statusText = movedLayers.length == 1
          ? 'Moved "${draggedPrimary.name}" $posWord'
          : 'Moved ${movedLayers.length} layers $posWord';
    });
    _studioFocusNode.requestFocus();
    _scheduleCanvasTick();
  }

  /// Deselects active layer(s) and hides Free-Transform bounding box (just like Photoshop!)
  void _deselectActiveLayer() {
    if (_selectedLayerId == null &&
        _selectedLayerIds.isEmpty &&
        !_editingMask &&
        !_perspectiveEditMode &&
        _inlineEditingTextLayerId == null) {
      return;
    }
    setState(() {
      _selectedLayerId = null;
      _selectedLayerIds.clear();
      _layerSelectionAnchorId = null;
      _editingMask = false;
      _perspectiveEditMode = false;
      _hoverTransformHandle = null;
      _activeTransformHandle = null;
      _inlineEditingTextLayerId = null;
    });
    _scheduleCanvasTick();
  }

  /// Deletes ONLY the Layer Mask on [target] without deleting the Layer itself!
  void _deleteLayerMaskOnly([PsLayer? target]) {
    final l = target ?? _selectedLayer;
    if (l == null || !l.hasMask) {
      _setStatus('Selected layer has no mask to delete.');
      return;
    }
    _pushUndo('Delete Layer Mask');
    setState(() {
      l.hasMask = false;
      l.maskInverted = false;
      l.maskLinked = true;
      l.maskStrokes.clear();
      l.invalidateMaskCache();
      _editingMask = false;
      _statusText = 'Deleted Layer Mask only — "${l.name}" layer kept intact (Ctrl+Z Undo)';
    });
    _studioFocusNode.requestFocus();
    _scheduleCanvasTick();
  }

  /// Shifts all stroke points of a layer's mask by (dx, dy) in document coordinates
  void _shiftLayerMaskStrokes(PsLayer layer, double dx, double dy) {
    if (!layer.hasMask || (dx.abs() < 0.001 && dy.abs() < 0.001)) return;
    for (final st in layer.maskStrokes) {
      for (int i = 0; i < st.points.length; i++) {
        st.points[i] = Offset(st.points[i].dx + dx, st.points[i].dy + dy);
      }
      st._cachedDabs.clear();
      st._sampledPointCount = 0;
      st._dabCarry = 0.0;
    }
    layer.invalidateMaskCache();
  }

  /// Deletes 1 selected layer, a Shift-selected range, OR all selected layers in one Undo step!
  void _deleteSelectedLayers() {
    final targetIds = <String>{..._selectedLayerIds};
    if (targetIds.isEmpty && _selectedLayerId != null) {
      targetIds.add(_selectedLayerId!);
    }
    if (targetIds.isEmpty) return;

    final toDelete = _layers.where((l) => targetIds.contains(l.id)).toList();
    if (toDelete.isEmpty) return;

    final delCount = toDelete.length;
    _pushUndo(delCount == 1 ? 'Delete ${toDelete.first.name}' : 'Delete $delCount Layers');

    setState(() {
      // If any deleted item is a group folder, release remaining children to top-level
      final deletedGroupIds =
          toDelete.where((l) => l.type == 'group').map((l) => l.id).toSet();
      if (deletedGroupIds.isNotEmpty) {
        for (final l in _layers) {
          if (l.groupId != null && deletedGroupIds.contains(l.groupId)) {
            l.groupId = null;
          }
        }
      }
      _layers.removeWhere((l) => targetIds.contains(l.id));
      _sanitizeClippingMasks();
      _selectedLayerIds.clear();
      if (_layers.isNotEmpty) {
        _selectedLayerId = _layers.last.id;
        _selectedLayerIds.add(_layers.last.id);
        _layerSelectionAnchorId = _layers.last.id;
      } else {
        _selectedLayerId = null;
        _layerSelectionAnchorId = null;
      }
      _editingMask = false;
      _inlineEditingTextLayerId = null;
      _statusText = delCount == 1
          ? 'Deleted "${toDelete.first.name}" (Ctrl+Z Undo)'
          : 'Deleted $delCount layers (Ctrl+Z Undo)';
    });
    _scheduleCanvasTick();
  }

  /// Creates a classic Photoshop Single Empty Transparent Layer (`Layer 1`, `Layer 2`...)
  void _addNewEmptyLayer({String? targetGroupId}) {
    _pushUndo('New Empty Layer');
    final nextNum = _layers.where((l) => l.type == 'paint').length + 1;
    final parentGrp = targetGroupId ??
        (_selectedLayer?.type == 'group'
            ? _selectedLayer!.id
            : _selectedLayer?.groupId);
    final layer = PsLayer(
      id: 'layer_${DateTime.now().microsecondsSinceEpoch}',
      name: 'Layer $nextNum',
      type: 'paint',
      groupId: parentGrp,
      x: _docWidth / 2.0,
      y: _docHeight / 2.0,
      width: _docWidth.toDouble(),
      height: _docHeight.toDouble(),
    );
    setState(() {
      if (parentGrp != null) {
        final gIdx = _layers.indexWhere((e) => e.id == parentGrp);
        if (gIdx != -1) {
          _layers.insert(gIdx, layer);
        } else {
          _layers.add(layer);
        }
      } else {
        _layers.add(layer);
      }
      _setSingleLayerSelection(layer.id);
      _editingMask = false;
      _statusText = 'Added Empty Layer "${layer.name}" — ready to paint, mask, or fill!';
    });
  }

  /// Creates a Photoshop Layer Group Folder (and optionally wraps the selected layer inside it!)
  void _addLayerGroup({bool wrapSelected = false}) {
    _pushUndo('New Layer Group');
    final grpNum = _layers.where((l) => l.type == 'group').length + 1;
    final grp = PsLayer(
      id: 'grp_${DateTime.now().microsecondsSinceEpoch}',
      name: 'Group $grpNum',
      type: 'group',
      groupExpanded: true,
      x: _docWidth / 2.0,
      y: _docHeight / 2.0,
      width: _docWidth.toDouble(),
      height: _docHeight.toDouble(),
    );
    setState(() {
      final targetIds = <String>{..._selectedLayerIds};
      if (targetIds.isEmpty && _selectedLayerId != null) {
        targetIds.add(_selectedLayerId!);
      }
      final targets = _layers
          .where((l) => targetIds.contains(l.id) && l.type != 'group')
          .toList();
      if (wrapSelected && targets.isNotEmpty) {
        int topIdx = 0;
        for (final t in targets) {
          t.groupId = grp.id;
          final i = _layers.indexOf(t);
          if (i > topIdx) topIdx = i;
        }
        _layers.insert((topIdx + 1).clamp(0, _layers.length), grp);
        _setSingleLayerSelection(grp.id);
        _statusText = targets.length == 1
            ? 'Grouped "${targets.first.name}" inside "${grp.name}"!'
            : 'Grouped ${targets.length} layers inside "${grp.name}"!';
      } else {
        _layers.add(grp);
        _setSingleLayerSelection(grp.id);
        _statusText =
            'Created "${grp.name}" — Shift+Select layers & click Group to organize!';
      }
    });
  }

  /// Toggles moving [layer] into an existing Group or back out to Top Level
  void _toggleLayerGroupMembership(PsLayer layer) {
    if (layer.type == 'group') return;
    final groups = _layers.where((l) => l.type == 'group').toList();
    if (layer.groupId != null) {
      _pushUndo('Ungroup Layer');
      setState(() {
        layer.groupId = null;
        _statusText = 'Moved "${layer.name}" out of group.';
      });
      return;
    }
    if (groups.isEmpty) {
      _addLayerGroup(wrapSelected: false);
      final created = _layers.lastWhere((l) => l.type == 'group');
      setState(() {
        layer.groupId = created.id;
        _statusText = 'Moved "${layer.name}" into "${created.name}".';
      });
      return;
    }
    _pushUndo('Add to Group');
    final targetGrp = groups.last;
    setState(() {
      layer.groupId = targetGrp.id;
      targetGrp.groupExpanded = true;
      _statusText = 'Moved "${layer.name}" into "${targetGrp.name}".';
    });
  }

  void _addEmptyPaintLayer() => _addNewEmptyLayer();

  void _addShapeLayer({String? kind}) {
    _pushUndo();
    final k = kind ?? _newShapeKind;
    final sz = math.min(_docWidth, _docHeight) * 0.34;
    final layer = PsLayer(
      id: 'shp_${DateTime.now().microsecondsSinceEpoch}',
      name: '${k[0].toUpperCase()}${k.substring(1)} Shape',
      type: 'shape',
      x: _docWidth / 2.0,
      y: _docHeight / 2.0,
      width: k == 'line' || k == 'arrow' ? sz * 1.4 : sz,
      height: k == 'line' || k == 'arrow' ? sz * 0.25 : sz,
      shapeKind: k,
      fillColor: _activeColor,
      hasFill: _newShapeHasFill,
      strokeColor: _secondaryColor,
      strokeWidth: _newShapeStrokeWidth,
      cornerRadius: _newShapeCornerRadius,
    );
    setState(() {
      _layers.add(layer);
      _setSingleLayerSelection(layer.id);
      _editingMask = false;
      _activeTool = PsTool.move;
      _statusText = 'Added ${layer.name}';
    });
  }

  /// Selects a tool and immediately opens & scrolls its Properties panel to the top!
  void _selectTool(PsTool tool, {bool hideFlyout = true}) {
    setState(() {
      _activeTool = tool;
      if (tool == PsTool.pen || tool == PsTool.curvature) {
        _lastPenSubTool = tool;
      }
      if (tool == PsTool.text || tool == PsTool.verticalText) {
        _lastTextSubTool = tool;
      }
      if (hideFlyout) {
        _showPenFlyout = false;
        _showTextFlyout = false;
        _showShapeFlyout = false;
      }
      if (tool != PsTool.text && tool != PsTool.verticalText) {
        _inlineEditingTextLayerId = null;
      }
      _rightPanelTab = 0;
      _showPropsPanel = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _rightPropsScrollCtrl.hasClients) {
        _rightPropsScrollCtrl.jumpTo(0);
      }
    });
  }

  /// Dynamically loads ANY `.ttf` / `.otf` file (App Pack, Urdu Nastaleeq, or Windows System Font)
  Future<String?> _loadFontFamilyFromFile(String fontPath) async {
    if (!File(fontPath).existsSync()) return null;
    if (_fontPathFamilyCache.containsKey(fontPath)) {
      return _fontPathFamilyCache[fontPath];
    }
    // Try StudioFontManager first (shares cache with Video Editor)
    try {
      final studioFam = await StudioFontManager.loadFontFamily(fontPath);
      if (studioFam != null && studioFam.isNotEmpty) {
        _fontPathFamilyCache[fontPath] = studioFam;
        return studioFam;
      }
    } catch (_) {}

    // Direct Flutter FontLoader fallback for ANY Windows / User font file
    try {
      final bytes = await File(fontPath).readAsBytes();
      final familyName =
          'ps_font_${fontPath.toLowerCase().hashCode.abs()}';
      final loader = FontLoader(familyName)
        ..addFont(Future.value(ByteData.view(bytes.buffer)));
      await loader.load();
      _fontPathFamilyCache[fontPath] = familyName;
      return familyName;
    } catch (e) {
      _setStatus('Could not load font ${p.basename(fontPath)}: $e');
      return null;
    }
  }

  /// Scans ALL installed Windows System Fonts + User Installed Fonts + App Pro Fonts!
  List<({String name, String path, bool isUrdu})> _getAvailableSystemAndAppFonts() {
    if (_scannedSystemFonts != null) return _scannedSystemFonts!;
    final seenPaths = <String>{};
    final list = <({String name, String path, bool isUrdu})>[];

    bool looksUrdu(String nameLower) {
      return nameLower.contains('urdu') ||
          nameLower.contains('nastaliq') ||
          nameLower.contains('nastaleeq') ||
          nameLower.contains('jameel') ||
          nameLower.contains('noori') ||
          nameLower.contains('mehr') ||
          nameLower.contains('alvi') ||
          nameLower.contains('gulzar') ||
          nameLower.contains('amiri') ||
          nameLower.contains('cairo') ||
          nameLower.contains('tajawal') ||
          nameLower.contains('arabic') ||
          nameLower.contains('kufi') ||
          nameLower.contains('scheherazade') ||
          nameLower.contains('lateef') ||
          nameLower.contains('tahoma');
    }

    String cleanFontDisplayName(String filePath) {
      final base = p.basenameWithoutExtension(filePath);
      final spaced = base
          .replaceAll('_', ' ')
          .replaceAll('-', ' ')
          .replaceAllMapped(
              RegExp(r'([a-z])([A-Z])'), (m) => '${m.group(1)} ${m.group(2)}')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      return spaced.isEmpty ? base : spaced;
    }

    // 1. Add App StudioFontManager fonts first (Pro Pack + Urdu Nastaleeq + Viral Fonts)
    try {
      for (final f in StudioFontManager.allFonts) {
        final lp = f.localPath;
        if (lp != null && File(lp).existsSync()) {
          final norm = lp.toLowerCase();
          if (seenPaths.add(norm)) {
            list.add((
              name: f.name,
              path: lp,
              isUrdu: looksUrdu(f.name.toLowerCase()),
            ));
          }
        }
      }
    } catch (_) {}

    // 2. Scan Windows System Fonts + User AppData Fonts (captures Jameel Noori Nastaleeq, etc.!)
    final fontDirs = <String>[
      r'C:\Windows\Fonts',
      if (Platform.environment['LOCALAPPDATA'] != null)
        p.join(
          Platform.environment['LOCALAPPDATA']!,
          'Microsoft',
          'Windows',
          'Fonts',
        ),
      if (Platform.environment['LOCALAPPDATA'] != null)
        p.join(Platform.environment['LOCALAPPDATA']!, 'FFmpegStudioPro', 'fonts'),
    ];

    for (final dirPath in fontDirs) {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) continue;
      try {
        for (final ent in dir.listSync(followLinks: false)) {
          if (ent is! File) continue;
          final ext = p.extension(ent.path).toLowerCase();
          if (ext != '.ttf' && ext != '.otf') continue;
          final norm = ent.path.toLowerCase();
          if (!seenPaths.add(norm)) continue;
          final disp = cleanFontDisplayName(ent.path);
          list.add((
            name: disp,
            path: ent.path,
            isUrdu: looksUrdu(disp.toLowerCase()),
          ));
        }
      } catch (_) {}
    }

    list.sort((a, b) {
      if (a.isUrdu != b.isUrdu) return a.isUrdu ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    _scannedSystemFonts = list;
    return list;
  }

  /// Applies a picked font (name + file path) to the selected Text Layer AND saves as active default!
  Future<void> _applyFontToActiveText({
    required String displayName,
    required String fontPath,
    PsLayer? targetLayer,
  }) async {
    final fam = await _loadFontFamilyFromFile(fontPath);
    if (fam == null || !mounted) return;
    final sel = targetLayer ??
        (_selectedLayer?.type == 'text' ? _selectedLayer : null);
    if (sel != null) _pushUndo();
    setState(() {
      _defaultFontFamily = fam;
      _defaultFontDisplayName = displayName;
      _defaultFontPath = fontPath;
      if (sel != null && sel.type == 'text') {
        sel.fontFamily = fam;
        sel.fontDisplayName = displayName;
        sel.fontPath = fontPath;
      }
      _statusText = 'Font applied: $displayName';
    });
  }

  /// Opens the Video Editor's built-in Studio Pro Font Picker (48+ Pro Fonts + Urdu Nastaleeq + Viral Fonts)
  Future<void> _openAppStudioFontPicker() async {
    final sel = _selectedLayer?.type == 'text' ? _selectedLayer : null;
    final curName = sel?.fontDisplayName ?? _defaultFontDisplayName;
    final curPath = sel?.fontPath ?? _defaultFontPath;
    final isRtl = sel?.isRtl ?? _defaultTextRtl;

    final picked = await showStudioFontPickerDialog(
      context,
      currentFontName: curName,
      currentFontPath: curPath,
      initialCategory: isRtl ? 'urdu' : 'all',
      onPickCustomTtf: _pickCustomFontFile,
    );
    if (picked == null || picked.localPath == null || !mounted) return;
    await _applyFontToActiveText(
      displayName: picked.name,
      fontPath: picked.localPath!,
      targetLayer: sel,
    );
  }

  /// Opens a Searchable Browser of ALL Windows Laptop Fonts + Urdu Nastaleeq + App Fonts!
  Future<void> _openSystemFontsDialog() async {
    final allFonts = _getAvailableSystemAndAppFonts();
    final sel = _selectedLayer?.type == 'text' ? _selectedLayer : null;
    final currentPath = (sel?.fontPath ?? _defaultFontPath ?? '').toLowerCase();
    final searchCtrl = TextEditingController();
    String query = '';
    bool onlyUrdu = false;

    final chosen = await showDialog<({String name, String path})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final th = StudioTheme.current;
          final q = query.trim().toLowerCase();
          final filtered = allFonts.where((f) {
            if (onlyUrdu && !f.isUrdu) return false;
            if (q.isEmpty) return true;
            return f.name.toLowerCase().contains(q) ||
                p.basename(f.path).toLowerCase().contains(q);
          }).toList();

          return AlertDialog(
            backgroundColor: th.bgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: th.borderStrong),
            ),
            title: Row(
              children: [
                const Icon(Icons.font_download_rounded,
                    size: 18, color: Color(0xFF22D3EE)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'All System & App Fonts (${allFonts.length})',
                    style: const TextStyle(fontSize: 13.5),
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx, null);
                    _pickCustomFontFile();
                  },
                  icon: const Icon(Icons.folder_open_rounded, size: 14),
                  label: const Text('+ .TTF/.OTF', style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              height: 410,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: searchCtrl,
                          autofocus: true,
                          style: const TextStyle(
                              fontSize: 11.5, color: Colors.white),
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText:
                                'Search font (e.g. Nastaliq, Jameel, Urdu, Impact, Arial, Bold)...',
                            prefixIcon: Icon(Icons.search_rounded, size: 16),
                          ),
                          onChanged: (v) => setDlg(() => query = v),
                        ),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('Urdu / Arabic',
                            style: TextStyle(fontSize: 10)),
                        selected: onlyUrdu,
                        selectedColor: _proAccent,
                        onSelected: (v) => setDlg(() => onlyUrdu = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(
                            child: Text(
                              'No matching fonts found — click + .TTF/.OTF to load any font file.',
                              style: TextStyle(
                                  fontSize: 11, color: Colors.white54),
                            ),
                          )
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (_, idx) {
                              final item = filtered[idx];
                              final isCur =
                                  item.path.toLowerCase() == currentPath;
                              return InkWell(
                                onTap: () => Navigator.pop(
                                  ctx,
                                  (name: item.name, path: item.path),
                                ),
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 4),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: isCur
                                        ? const Color(0xFF06B6D4).withAlpha(38)
                                        : th.bgInput,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: isCur
                                          ? const Color(0xFF22D3EE)
                                          : th.border,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: Colors.white,
                                              ),
                                            ),
                                            Text(
                                              p.basename(item.path),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 9.2,
                                                fontFamily: 'Consolas',
                                                color: Colors.white38,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (item.isUrdu)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF10B981)
                                                .withAlpha(36),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: const Text(
                                            'URDU / RTL',
                                            style: TextStyle(
                                              fontSize: 8.8,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF4ADE80),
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
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
    searchCtrl.dispose();
    if (chosen != null && mounted) {
      await _applyFontToActiveText(
        displayName: chosen.name,
        fontPath: chosen.path,
        targetLayer: sel,
      );
    }
  }

  /// Picks any custom `.ttf` / `.otf` font from PC
  Future<void> _pickCustomFontFile() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Load Custom Font (.ttf / .otf)',
      type: FileType.custom,
      allowedExtensions: ['ttf', 'otf'],
    );
    final pth = res?.files.single.path;
    if (pth == null || !File(pth).existsSync()) return;
    final name = p.basenameWithoutExtension(pth).replaceAll('_', ' ');
    await _applyFontToActiveText(displayName: name, fontPath: pth);
  }

  /// Applies ANY of the 160+ Editable Text Style Presets & auto-opens its live editable properties!
  Future<void> _applyTextStylePreset(PsTextStylePreset preset) async {
    PsLayer? sel = _selectedLayer?.type == 'text' ? _selectedLayer : null;
    if (sel == null) {
      _addTextLayerAt(
        Offset(_docWidth / 2.0, _docHeight / 2.0),
        initialText: preset.sampleText,
      );
      sel = _selectedLayer;
    }
    if (sel == null) return;
    _pushUndo('Text Style: ${preset.name}');

    // Auto-match best installed System / App font for this preset
    String? preferredFontPath;
    String? preferredFontName;
    final allFonts = _getAvailableSystemAndAppFonts();
    for (final kw in preset.fontHints) {
      final hit = allFonts
          .where((f) => f.name.toLowerCase().contains(kw.toLowerCase()))
          .firstOrNull;
      if (hit != null) {
        preferredFontPath = hit.path;
        preferredFontName = hit.name;
        break;
      }
    }

    setState(() {
      sel!.appliedTextStyleId = preset.id;
      sel.isRtl = preset.isRtl || RegExp(r'[\u0600-\u06FF]').hasMatch(sel.text);
      sel.textCase = preset.textCase;
      sel.fontSize = preset.fontSize;
      sel.fontWeightVal = preset.fontWeightVal;
      sel.isBold = preset.fontWeightVal >= 600;
      sel.isItalic = preset.isItalic;
      sel.isUnderline = preset.isUnderline;
      sel.lineHeight = preset.lineHeight;
      sel.letterSpacing = preset.letterSpacing;

      sel.textColor = preset.textColor;
      sel.textHasGradient = preset.hasGradient;
      sel.textGradColor1 = preset.gradColor1;
      sel.textGradColor2 = preset.gradColor2;
      sel.textGradAngleDeg = preset.gradAngleDeg;

      sel.strokeColor = preset.strokeColor;
      sel.strokeWidth = preset.strokeWidth;

      sel.textGlowEnabled = preset.glowEnabled;
      sel.textGlowColor = preset.glowColor;
      sel.textGlowBlur = preset.glowBlur;
      sel.textGlowOpacity = preset.glowOpacity;
      sel.textGlowPasses = preset.glowPasses;

      sel.dropShadowEnabled = preset.dropShadowEnabled;
      sel.dropShadowColor = preset.dropShadowColor;
      sel.dropShadowBlur = preset.dropShadowBlur;
      sel.dropShadowOffsetX = preset.dropShadowOffsetX;
      sel.dropShadowOffsetY = preset.dropShadowOffsetY;
      sel.dropShadowOpacity = preset.dropShadowOpacity;

      sel.textHasBg = preset.textHasBg;
      sel.textBgColor = preset.textBgColor;
      sel.textBgOpacity = preset.textBgOpacity;
      sel.textBgRadius = preset.textBgRadius;

      _showStyleLiveEditor = true;
      _statusText =
          'Applied "${preset.name}" — Edit Glow, Shadow, Stroke, Font & Colors live below!';
    });

    if (preferredFontPath != null && preferredFontName != null) {
      await _applyFontToActiveText(
        displayName: preferredFontName,
        fontPath: preferredFontPath,
        targetLayer: sel,
      );
    }

    _recordActionStep(
      'apply_text_style',
      'Text Style: ${preset.name}',
      {'styleId': preset.id},
    );
    _scheduleCanvasTick();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _rightPropsScrollCtrl.hasClients) {
        _rightPropsScrollCtrl.animateTo(
          0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// 1-Click Thumbnail Typography Presets (YouTube Bold, Urdu Nastaleeq, Outlined Pop)
  Future<void> _applyThumbnailTextPreset(String presetId) async {
    PsLayer? sel = _selectedLayer?.type == 'text' ? _selectedLayer : null;
    if (sel == null) {
      _addTextLayerAt(
        Offset(_docWidth / 2.0, _docHeight / 2.0),
        initialText: presetId == 'urdu' ? 'خوبصورت اردو تھمب نیل' : 'VIRAL THUMBNAIL',
      );
      sel = _selectedLayer;
    }
    if (sel == null) return;
    _pushUndo();

    String? preferredFontPath;
    String? preferredFontName;
    if (presetId == 'urdu') {
      final all = _getAvailableSystemAndAppFonts();
      for (final kw in ['jameel', 'nastaliq', 'nastaleeq', 'gulzar', 'amiri']) {
        final hit = all.where((f) => f.name.toLowerCase().contains(kw)).firstOrNull;
        if (hit != null) {
          preferredFontPath = hit.path;
          preferredFontName = hit.name;
          break;
        }
      }
      setState(() {
        sel!.isRtl = true;
        sel.textCase = 'normal';
        sel.fontSize = 96;
        sel.lineHeight = 1.65;
        sel.letterSpacing = 0.0;
        sel.fontWeightVal = 700;
        sel.isBold = true;
        sel.textColor = Colors.white;
        sel.strokeColor = Colors.black;
        sel.strokeWidth = 5.0;
        sel.dropShadowEnabled = true;
        sel.dropShadowBlur = 16;
        sel.dropShadowOpacity = 0.80;
        sel.textHasBg = true;
        sel.textBgColor = const Color(0xFF0B1120);
        sel.textBgOpacity = 0.72;
      });
    } else if (presetId == 'youtube') {
      final all = _getAvailableSystemAndAppFonts();
      for (final kw in ['montserrat black', 'anton', 'impact', 'poppins extrabold', 'arial black']) {
        final hit = all.where((f) => f.name.toLowerCase().contains(kw)).firstOrNull;
        if (hit != null) {
          preferredFontPath = hit.path;
          preferredFontName = hit.name;
          break;
        }
      }
      setState(() {
        sel!.isRtl = false;
        sel.textCase = 'upper';
        sel.fontSize = 118;
        sel.lineHeight = 1.05;
        sel.letterSpacing = 2.0;
        sel.fontWeightVal = 900;
        sel.isBold = true;
        sel.textColor = const Color(0xFFFACC15);
        sel.strokeColor = Colors.black;
        sel.strokeWidth = 7.0;
        sel.dropShadowEnabled = true;
        sel.dropShadowBlur = 22;
        sel.dropShadowOffsetY = 10;
        sel.dropShadowOpacity = 0.85;
        sel.textHasBg = false;
      });
    } else {
      setState(() {
        sel!.textCase = 'upper';
        sel.fontSize = 104;
        sel.lineHeight = 1.12;
        sel.letterSpacing = 1.5;
        sel.fontWeightVal = 800;
        sel.isBold = true;
        sel.textColor = Colors.white;
        sel.strokeColor = const Color(0xFF06B6D4);
        sel.strokeWidth = 4.0;
        sel.textGlowEnabled = true;
        sel.textGlowColor = const Color(0xFF22D3EE);
        sel.textGlowBlur = 32.0;
        sel.textGlowOpacity = 0.92;
        sel.textGlowPasses = 3;
        sel.dropShadowEnabled = true;
        sel.dropShadowBlur = 16;
        sel.dropShadowOpacity = 0.75;
        sel.textHasBg = false;
      });
    }

    if (preferredFontPath != null && preferredFontName != null) {
      await _applyFontToActiveText(
        displayName: preferredFontName,
        fontPath: preferredFontPath,
        targetLayer: sel,
      );
    }
  }

  /// Opens the Direct On-Canvas Inline Text Editor right over [layer] (Photoshop Style!)
  void _openInlineCanvasTextEditor(PsLayer layer, {bool selectAll = false}) {
    if (layer.type != 'text' || layer.locked) return;
    _textEditCtrl.value = TextEditingValue(
      text: layer.text,
      selection: selectAll
          ? TextSelection(baseOffset: 0, extentOffset: layer.text.length)
          : TextSelection.collapsed(offset: layer.text.length),
    );
    setState(() {
      _setSingleLayerSelection(layer.id);
      _inlineEditingTextLayerId = layer.id;
      _editingMask = false;
      _showTextFlyout = false;
      _showPenFlyout = false;
      _statusText =
          'Editing Text on Canvas — drag across text to select, type to edit, or press Esc / ✓ Done';
    });
    _scheduleCanvasTick();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inlineCanvasTextFocusNode.requestFocus();
    });
  }

  /// Commits & closes the Direct On-Canvas Inline Text Editor
  void _commitInlineCanvasTextEditor({bool restoreCanvasFocus = true}) {
    if (_inlineEditingTextLayerId == null) return;
    setState(() {
      _inlineEditingTextLayerId = null;
      _statusText = 'Text updated.';
    });
    _scheduleCanvasTick();
    if (restoreCanvasFocus) {
      _studioFocusNode.requestFocus();
    }
  }

  void _addTextLayerAt(
    Offset docPos, {
    String? initialText,
    bool? forceVertical,
    bool openInlineOnCanvas = true,
  }) {
    _pushUndo('Add Text Layer');
    final txt = initialText ?? 'NEW TEXT';
    final isRtl = _defaultTextRtl || RegExp(r'[\u0600-\u06FF]').hasMatch(txt);
    final vert = forceVertical ?? (_activeTool == PsTool.verticalText);
    final layer = PsLayer(
      id: 'txt_${DateTime.now().microsecondsSinceEpoch}',
      name: txt.length > 20 ? '${txt.substring(0, 19)}…' : txt,
      type: 'text',
      x: docPos.dx.clamp(60.0, _docWidth - 60.0),
      y: docPos.dy.clamp(60.0, _docHeight - 60.0),
      width: (_docWidth * 0.65).clamp(240.0, _docWidth.toDouble()),
      height: 160.0,
      text: txt,
      fontSize: _defaultFontSize.clamp(8.0, 4000.0),
      fontFamily: _defaultFontFamily,
      fontDisplayName: _defaultFontDisplayName,
      fontPath: _defaultFontPath,
      fontWeightVal: _defaultFontWeightVal,
      isBold: _defaultFontWeightVal >= 600,
      isItalic: _defaultTextItalic,
      isUnderline: _defaultTextUnderline,
      isStrikethrough: _defaultTextStrikethrough,
      isOverline: _defaultTextOverline,
      textCase: _defaultTextCase,
      lineHeight: _defaultLineHeight,
      letterSpacing: _defaultLetterSpacing,
      wordSpacing: _defaultWordSpacing,
      textAlign: _defaultTextAlign,
      isRtl: isRtl,
      isVertical: vert,
      textColor: _activeColor,
      strokeColor: _secondaryColor,
      strokeWidth: 0.0,
      dropShadowEnabled: false,
    );
    _textEditCtrl.value = TextEditingValue(
      text: txt,
      selection: TextSelection(baseOffset: 0, extentOffset: txt.length),
    );
    setState(() {
      _layers.add(layer);
      _setSingleLayerSelection(layer.id);
      _editingMask = false;
      _rightPanelTab = 0;
      if (openInlineOnCanvas) {
        _inlineEditingTextLayerId = layer.id;
        _statusText =
            'Type directly on canvas (drag text to select • Backspace to remove • Esc when done)';
      } else {
        _statusText = 'Added Text Layer "${layer.name}"';
      }
    });
    _scheduleCanvasTick();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        if (_rightPropsScrollCtrl.hasClients) _rightPropsScrollCtrl.jumpTo(0);
        if (openInlineOnCanvas) {
          _inlineCanvasTextFocusNode.requestFocus();
        } else {
          _textEditFocusNode.requestFocus();
        }
      }
    });
  }

  void _addGradientLayer({
    Offset? startFrac,
    Offset? endFrac,
  }) {
    _pushUndo();
    final layer = PsLayer(
      id: 'grad_${DateTime.now().microsecondsSinceEpoch}',
      name: 'Gradient Fill ${_layers.where((l) => l.type == 'gradient').length + 1}',
      type: 'gradient',
      x: _docWidth / 2.0,
      y: _docHeight / 2.0,
      width: _docWidth.toDouble(),
      height: _docHeight.toDouble(),
      opacity: 0.85,
      gradColor1: _activeColor,
      gradColor2: _secondaryColor,
      gradStartFrac: startFrac ?? const Offset(0.0, 0.0),
      gradEndFrac: endFrac ?? const Offset(1.0, 1.0),
    );
    setState(() {
      _layers.add(layer);
      _setSingleLayerSelection(layer.id);
      _editingMask = false;
      _statusText = 'Added Gradient Layer';
    });
  }

  void _addWatermarkStampLayer({bool isLogo = false}) async {
    if (isLogo) {
      final res = await FilePicker.platform.pickFiles(
        dialogTitle: 'Select Watermark Logo (PNG)',
        type: FileType.image,
      );
      final pth = res?.files.single.path;
      if (pth == null || !File(pth).existsSync()) return;
      final img = await _decodeFileToUiImage(pth);
      if (img == null || !mounted) return;
      _pushUndo();
      final targetW = (_docWidth * 0.16).clamp(80.0, 420.0);
      final targetH = targetW * (img.height / math.max(1, img.width));
      final layer = PsLayer(
        id: 'wm_${DateTime.now().microsecondsSinceEpoch}',
        name: 'Watermark Logo',
        type: 'image',
        x: _docWidth - targetW / 2 - 48,
        y: _docHeight - targetH / 2 - 48,
        width: targetW,
        height: targetH,
        opacity: 0.78,
        imagePath: pth,
        originalImagePath: pth,
        decodedImage: img,
      );
      setState(() {
        _layers.add(layer);
        _setSingleLayerSelection(layer.id);
        _editingMask = false;
        _statusText = 'Added Logo Watermark Stamp (drag to reposition!)';
      });
    } else {
      final txt = _wmStampCtrl.text.trim().isEmpty
          ? '© My Brand'
          : _wmStampCtrl.text.trim();
      _pushUndo();
      final layer = PsLayer(
        id: 'wmt_${DateTime.now().microsecondsSinceEpoch}',
        name: 'Watermark: $txt',
        type: 'text',
        x: _docWidth * 0.82,
        y: _docHeight * 0.92,
        width: _docWidth * 0.34,
        height: 80,
        opacity: 0.72,
        text: txt,
        fontSize: (math.min(_docWidth, _docHeight) * 0.036).clamp(18.0, 56.0),
        isBold: true,
        textColor: Colors.white,
        strokeColor: Colors.black,
        strokeWidth: 2.0,
        dropShadowEnabled: true,
      );
      _textEditCtrl.text = txt;
      setState(() {
        _layers.add(layer);
        _setSingleLayerSelection(layer.id);
        _editingMask = false;
        _statusText = 'Added Text Watermark Stamp!';
      });
      _recordActionStep('add_watermark', 'Add Text Watermark', {'isLogo': false});
    }
  }

  // ===========================================================================
  // 1-CLICK AI BACKGROUND REMOVAL + PHOTOSHOP LAYER MASK ACTIONS
  // ===========================================================================
  PsLayer? get _targetImageLayer {
    final sel = _selectedLayer;
    if (sel != null && sel.type == 'image' && sel.imagePath != null) {
      return sel;
    }
    for (final l in _layers.reversed) {
      if (l.type == 'image' && l.imagePath != null) return l;
    }
    return null;
  }

  Future<void> _handleRemoveBackgroundOnSelected() async {
    final layer = _targetImageLayer;
    if (_isBusy || layer == null || layer.imagePath == null) {
      _setStatus('Open an image first to run 1-Click AI Background Removal.');
      return;
    }
    setState(() {
      _setSingleLayerSelection(layer.id);
      _isBusy = true;
      _busyProgress = 0.12;
      _statusText = '1-Click AI Background Removal: ${layer.name}...';
    });
    try {
      final outPath = await AiToolsService.removeImageBackground(
        layer.imagePath!,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusText = msg;
              _busyProgress = prog;
            });
          }
        },
      );
      final newImg = await _decodeFileToUiImage(outPath);
      if (newImg != null && mounted) {
        _pushUndo('Remove Background');
        setState(() {
          layer.imagePath = outPath;
          layer.decodedImage = newImg;
          layer.hasMask = true; // Auto-attach editable Photoshop Layer Mask for instant brush touch-up!
          layer.invalidateMaskCache();
          _showCheckerboard = true;
          _statusText =
              'Background Removed! Use Brush (B) in Mask Mode (Black=Hide, White=Reveal) to refine edges!';
        });
        _recordActionStep('remove_bg', '1-Click Remove Background');
      }
    } catch (e) {
      _setStatus('Remove BG Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _addOrToggleLayerMask({bool inverted = false}) {
    final layer = _selectedLayer ?? _targetImageLayer;
    if (layer == null) {
      _setStatus('Open an image or add a layer first to attach a Photoshop Layer Mask.');
      return;
    }
    _pushUndo(inverted ? 'Add Black Mask' : 'Add Layer Mask');
    setState(() {
      _setSingleLayerSelection(layer.id);
      layer.hasMask = true;
      layer.maskInverted = inverted;
      layer.invalidateMaskCache();
      _editingMask = true;
      _activeTool = PsTool.brush;
      _maskBrushReveal = inverted; // If Black Mask (Hide All), default brush to White (Reveal)!
      _statusText = inverted
          ? 'Added Black Mask (Hide All) — Paint with WHITE brush to reveal!'
          : 'Added Layer Mask — Paint with BLACK brush to erase/hide, WHITE to restore!';
    });
  }

  void _clearPenPath() {
    setState(() {
      _penNodes.clear();
      _penPathClosed = false;
      _penSelectedNodeIdx = null;
      _penDraggingNodeIdx = null;
      _penDraggingNewHandle = false;
      _penHoverClosesPath = false;
      _penHoverDocPt = null;
    });
  }

  void _applyPathOrSelectionAsMask({required bool keepInside}) {
    final layer = _selectedLayer ?? _targetImageLayer;
    if (layer == null) {
      _setStatus('Open an image or select a layer first.');
      return;
    }
    List<Offset> pts = [];
    bool isOval = false;
    if (_penNodes.length >= 3) {
      pts = PsPenPathHelper.sampleSmoothPoints(_penNodes, closed: true);
    } else if (_selectionRect != null &&
        _selectionRect!.width.abs() > 4 &&
        _selectionRect!.height.abs() > 4) {
      final r = _selectionRect!;
      if (_marqueeIsEllipse) {
        pts = [r.topLeft, r.bottomRight];
        isOval = true;
      } else {
        pts = [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft];
      }
    } else {
      _setStatus('Draw a Pen / Curvature Path (P / Shift+P) or Selection (M) first.');
      return;
    }

    _pushUndo();
    setState(() {
      _setSingleLayerSelection(layer.id);
      layer.hasMask = true;
      if (keepInside) {
        layer.maskInverted = true;
        layer.maskStrokes.clear();
        layer.maskStrokes.add(PsStroke(
          points: pts,
          isReveal: true,
          isFilledShape: true,
          isEllipse: isOval,
          feather: _brushFeather,
        ));
      } else {
        layer.maskStrokes.add(PsStroke(
          points: pts,
          isReveal: false,
          isFilledShape: true,
          isEllipse: isOval,
          feather: _brushFeather,
        ));
      }
      _penNodes.clear();
      _penPathClosed = false;
      _penSelectedNodeIdx = null;
      _penHoverClosesPath = false;
      _selectionRect = null;
      _editingMask = true;
      _statusText = keepInside
          ? 'Applied Smooth Cutout Mask (Kept Inside) — refine edges with Brush (B)!'
          : 'Masked Out Selected Area (Non-Destructive)!';
    });
  }

  void _convertPenPathToVectorShape() {
    if (_penNodes.length < 3) {
      _setStatus('Place at least 3 Pen / Curvature points on canvas first.');
      return;
    }
    final sampled = PsPenPathHelper.sampleSmoothPoints(_penNodes, closed: true);
    if (sampled.length < 3) return;
    _pushUndo();
    double minX = sampled.first.dx, maxX = minX;
    double minY = sampled.first.dy, maxY = minY;
    for (final pt in sampled) {
      if (pt.dx < minX) minX = pt.dx;
      if (pt.dx > maxX) maxX = pt.dx;
      if (pt.dy < minY) minY = pt.dy;
      if (pt.dy > maxY) maxY = pt.dy;
    }
    final cx = (minX + maxX) / 2.0;
    final cy = (minY + maxY) / 2.0;
    final relPts = sampled.map((pt) => Offset(pt.dx - cx, pt.dy - cy)).toList();

    final layer = PsLayer(
      id: 'pen_${DateTime.now().microsecondsSinceEpoch}',
      name: _activeTool == PsTool.curvature
          ? 'Curvature Vector Shape'
          : 'Pen Vector Shape',
      type: 'shape',
      x: cx,
      y: cy,
      width: math.max(20.0, maxX - minX),
      height: math.max(20.0, maxY - minY),
      shapeKind: 'polygon',
      fillColor: _activeColor,
      hasFill: _newShapeHasFill,
      strokeColor: _secondaryColor,
      strokeWidth: _newShapeStrokeWidth,
      customPolygonPts: relPts,
    );
    setState(() {
      _layers.add(layer);
      _setSingleLayerSelection(layer.id);
      _editingMask = false;
      _penNodes.clear();
      _penPathClosed = false;
      _penSelectedNodeIdx = null;
      _penHoverClosesPath = false;
      _activeTool = PsTool.move;
      _statusText = 'Created Smooth Vector Shape from Closed Path!';
    });
  }

  // ===========================================================================
  // RULERS & GUIDES ACTIONS (Add Guide, Center Crosshair, Snap Helper)
  // ===========================================================================
  Future<void> _showAddNewGuideDialog() async {
    bool isHorizontal = true;
    bool usePercent = true;
    final posCtrl = TextEditingController(text: '50');
    final th = StudioTheme.current;

    final res = await showDialog<({bool horizontal, double docCoord})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: th.bgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: th.borderStrong),
          ),
          title: const Row(
            children: [
              Icon(Icons.straighten_rounded,
                  size: 17, color: Color(0xFF22D3EE)),
              SizedBox(width: 8),
              Text('New Guide', style: TextStyle(fontSize: 13.5)),
            ],
          ),
          content: SizedBox(
            width: 300,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(
                            child: Text('Horizontal',
                                style: TextStyle(fontSize: 10.5))),
                        selected: isHorizontal,
                        selectedColor: _proAccent,
                        onSelected: (_) =>
                            setDlg(() => isHorizontal = true),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(
                            child: Text('Vertical',
                                style: TextStyle(fontSize: 10.5))),
                        selected: !isHorizontal,
                        selectedColor: _proAccent,
                        onSelected: (_) =>
                            setDlg(() => isHorizontal = false),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: posCtrl,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        style: const TextStyle(
                            fontSize: 12, fontFamily: 'Consolas'),
                        decoration: InputDecoration(
                          labelText: usePercent ? 'Position (%)' : 'Position (px)',
                          hintText: usePercent ? '50' : '540',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ToggleButtons(
                      isSelected: [usePercent, !usePercent],
                      onPressed: (idx) => setDlg(() => usePercent = idx == 0),
                      constraints:
                          const BoxConstraints(minWidth: 36, minHeight: 32),
                      borderRadius: BorderRadius.circular(6),
                      children: const [
                        Text('%', style: TextStyle(fontSize: 11)),
                        Text('px', style: TextStyle(fontSize: 11)),
                      ],
                    ),
                  ],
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
              onPressed: () {
                final v = double.tryParse(posCtrl.text.trim()) ?? 50.0;
                final maxDim =
                    isHorizontal ? _docHeight.toDouble() : _docWidth.toDouble();
                final coord = usePercent
                    ? (v.clamp(0.0, 100.0) / 100.0) * maxDim
                    : v.clamp(0.0, maxDim);
                Navigator.pop(ctx, (horizontal: isHorizontal, docCoord: coord));
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF06B6D4),
                foregroundColor: Colors.black,
              ),
              child: const Text('Add Guide',
                  style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
    posCtrl.dispose();
    if (res != null && mounted) {
      _pushUndo('Add Guide');
      setState(() {
        _showGuides = true;
        if (res.horizontal) {
          _hGuides.add(res.docCoord);
        } else {
          _vGuides.add(res.docCoord);
        }
        _statusText =
            'Added ${res.horizontal ? "Horizontal" : "Vertical"} Guide at ${res.docCoord.round()}px';
      });
    }
  }

  void _addCenterCrosshairGuides() {
    _pushUndo('Center Guides');
    setState(() {
      _showGuides = true;
      final cx = _docWidth / 2.0;
      final cy = _docHeight / 2.0;
      if (!_vGuides.any((g) => (g - cx).abs() < 2)) _vGuides.add(cx);
      if (!_hGuides.any((g) => (g - cy).abs() < 2)) _hGuides.add(cy);
      _statusText = 'Added 50% Center Horizontal & Vertical Guides!';
    });
  }

  Offset _snapLayerPositionToGuides(PsLayer layer, double targetX, double targetY) {
    _smartSnapX.clear();
    _smartSnapY.clear();
    if (!_snapToGuides) return Offset(targetX, targetY);

    final thresh = (10.0 / _zoom).clamp(4.0, 26.0);
    final effSz = _getEffectiveLayerBoxSize(layer);
    final halfW = effSz.width * 0.5;
    final halfH = effSz.height * 0.5;

    // Collect vertical & horizontal targets: Canvas edges/center + User Guides + Other Visible Layers!
    final xTargets = <double>[
      0.0,
      _docWidth / 2.0,
      _docWidth.toDouble(),
      if (_showGuides) ..._vGuides,
    ];
    final yTargets = <double>[
      0.0,
      _docHeight / 2.0,
      _docHeight.toDouble(),
      if (_showGuides) ..._hGuides,
    ];
    for (final other in _layers) {
      if (other.id == layer.id ||
          !other.visible ||
          other.type == 'group' ||
          other.type == 'adjustment' ||
          other.type == 'paint' ||
          other.type == 'gradient') {
        continue;
      }
      final osz = _getEffectiveLayerBoxSize(other);
      xTargets.addAll([other.x - osz.width * 0.5, other.x, other.x + osz.width * 0.5]);
      yTargets.addAll([other.y - osz.height * 0.5, other.y, other.y + osz.height * 0.5]);
    }

    double sx = targetX;
    double bestDx = thresh;
    double? hitX;
    for (final gx in xTargets) {
      final dCenter = (targetX - gx).abs();
      if (dCenter < bestDx) {
        bestDx = dCenter;
        sx = gx;
        hitX = gx;
      }
      final dLeft = ((targetX - halfW) - gx).abs();
      if (dLeft < bestDx) {
        bestDx = dLeft;
        sx = gx + halfW;
        hitX = gx;
      }
      final dRight = ((targetX + halfW) - gx).abs();
      if (dRight < bestDx) {
        bestDx = dRight;
        sx = gx - halfW;
        hitX = gx;
      }
    }
    if (hitX != null) _smartSnapX.add(hitX);

    double sy = targetY;
    double bestDy = thresh;
    double? hitY;
    for (final gy in yTargets) {
      final dCenter = (targetY - gy).abs();
      if (dCenter < bestDy) {
        bestDy = dCenter;
        sy = gy;
        hitY = gy;
      }
      final dTop = ((targetY - halfH) - gy).abs();
      if (dTop < bestDy) {
        bestDy = dTop;
        sy = gy + halfH;
        hitY = gy;
      }
      final dBottom = ((targetY + halfH) - gy).abs();
      if (dBottom < bestDy) {
        bestDy = dBottom;
        sy = gy - halfH;
        hitY = gy;
      }
    }
    if (hitY != null) _smartSnapY.add(hitY);

    return Offset(sx, sy);
  }

  // ===========================================================================
  // CROP & CANVAS PRESET OPERATIONS
  // ===========================================================================
  void _applyCropAspectPreset(String lock) {
    setState(() {
      _cropAspectLock = lock;
      if (lock == 'free') return;
      final targetRatio = switch (lock) {
        '1:1' => 1.0,
        '4:5' => 4.0 / 5.0,
        '9:16' => 9.0 / 16.0,
        '16:9' => 16.0 / 9.0,
        _ => _docWidth / math.max(1, _docHeight),
      };
      final curRatio = _docWidth / math.max(1, _docHeight);
      if (curRatio > targetRatio) {
        final keepW = targetRatio / curRatio;
        final trim = ((1.0 - keepW) / 2.0).clamp(0.0, 0.45);
        _cropLeft = trim;
        _cropRight = trim;
        _cropTop = 0.0;
        _cropBottom = 0.0;
      } else {
        final keepH = curRatio / targetRatio;
        final trim = ((1.0 - keepH) / 2.0).clamp(0.0, 0.45);
        _cropTop = trim;
        _cropBottom = trim;
        _cropLeft = 0.0;
        _cropRight = 0.0;
      }
    });
  }

  void _commitCropToCanvas() {
    final l = _cropLeft.clamp(0.0, 0.85);
    final r = _cropRight.clamp(0.0, (0.90 - l).clamp(0.0, 0.85));
    final t = _cropTop.clamp(0.0, 0.85);
    final b = _cropBottom.clamp(0.0, (0.90 - t).clamp(0.0, 0.85));
    if (l < 0.002 && r < 0.002 && t < 0.002 && b < 0.002) {
      _setStatus('Adjust Top/Bottom/Left/Right crop sliders first.');
      return;
    }
    _pushUndo();
    final offX = _docWidth * l;
    final offY = _docHeight * t;
    final newW = (_docWidth * (1.0 - l - r)).round().clamp(64, 4096);
    final newH = (_docHeight * (1.0 - t - b)).round().clamp(64, 4096);

    setState(() {
      for (final layer in _layers) {
        layer.x -= offX;
        layer.y -= offY;
        for (final st in layer.paintStrokes) {
          for (int i = 0; i < st.points.length; i++) {
            st.points[i] = Offset(st.points[i].dx - offX, st.points[i].dy - offY);
          }
        }
        for (final st in layer.maskStrokes) {
          for (int i = 0; i < st.points.length; i++) {
            st.points[i] = Offset(st.points[i].dx - offX, st.points[i].dy - offY);
          }
        }
      }
      _docWidth = newW;
      _docHeight = newH;
      _docPresetId = 'custom';
      _customWCtrl.text = '$newW';
      _customHCtrl.text = '$newH';
      _cropTop = _cropBottom = _cropLeft = _cropRight = 0.0;
      _autoFitPending = true;
      _statusText = 'Cropped Canvas to ${newW}×$newH (Ctrl+Z Undo)';
    });
  }

  void _applyCanvasSize(int newW, int newH, {String? presetId}) {
    final safeW = newW.clamp(64, 4096);
    final safeH = newH.clamp(64, 4096);
    _pushUndo();
    final dx = (safeW - _docWidth) / 2.0;
    final dy = (safeH - _docHeight) / 2.0;
    setState(() {
      for (final layer in _layers) {
        layer.x += dx;
        layer.y += dy;
      }
      _docWidth = safeW;
      _docHeight = safeH;
      if (presetId != null) _docPresetId = presetId;
      _customWCtrl.text = '$safeW';
      _customHCtrl.text = '$safeH';
      _autoFitPending = true;
      _statusText = 'Canvas resized to ${safeW}×$safeH';
    });
    _recordActionStep('canvas_resize', 'Resize Canvas ${safeW}×$safeH', {'w': safeW, 'h': safeH});
  }

  void _fitOrFillSelectedLayer({required bool fill}) {
    final l = _selectedLayer;
    if (l == null) return;
    _pushUndo();
    final sx = _docWidth / math.max(1.0, l.width);
    final sy = _docHeight / math.max(1.0, l.height);
    setState(() {
      l.x = _docWidth / 2.0;
      l.y = _docHeight / 2.0;
      l.scale = fill ? math.max(sx, sy) : math.min(sx, sy);
      l.rotationDeg = 0.0;
      _statusText = fill ? 'Filled "${l.name}" to canvas' : 'Fit "${l.name}" inside canvas';
    });
    _recordActionStep('layer_fit_fill', fill ? 'Fill Canvas' : 'Fit Canvas', {'fill': fill});
  }

  // ===========================================================================
  // COLOR GRADING, AUTO ENHANCE & LUT ENGINE
  // ===========================================================================
  List<double> _multiplyMatrices(List<double> a, List<double> b) {
    final out = List<double>.filled(20, 0.0);
    for (int row = 0; row < 4; row++) {
      for (int col = 0; col < 4; col++) {
        out[row * 5 + col] = a[row * 5 + 0] * b[0 * 5 + col] +
            a[row * 5 + 1] * b[1 * 5 + col] +
            a[row * 5 + 2] * b[2 * 5 + col] +
            a[row * 5 + 3] * b[3 * 5 + col];
      }
      out[row * 5 + 4] = a[row * 5 + 0] * b[4] +
          a[row * 5 + 1] * b[9] +
          a[row * 5 + 2] * b[14] +
          a[row * 5 + 3] * b[19] +
          a[row * 5 + 4];
    }
    return out;
  }

  List<double>? _buildGlobalColorMatrix() {
    if (_showBeforeOriginal) return null;
    final hasCore = _brightness.abs() > 0.005 ||
        (_contrast - 1.0).abs() > 0.005 ||
        (_saturation - 1.0).abs() > 0.005 ||
        _warmth.abs() > 0.005 ||
        _highlights.abs() > 0.005 ||
        _shadows.abs() > 0.005;
    final hasLut = _activeLutMatrix != null && _lutIntensity > 0.01;
    if (!hasCore && !hasLut) return null;

    const identity = <double>[
      1, 0, 0, 0, 0,
      0, 1, 0, 0, 0,
      0, 0, 1, 0, 0,
      0, 0, 0, 1, 0,
    ];
    final effB = (_brightness + _shadows * 0.14 + _highlights * 0.08) * 255.0;
    final effC = (_contrast + _highlights * 0.18 - _shadows * 0.10).clamp(0.4, 2.2);
    final s = _saturation;
    final sr = (1.0 - s) * 0.2126;
    final sg = (1.0 - s) * 0.7152;
    final sb = (1.0 - s) * 0.0722;
    final t = 128.0 * (1.0 - effC) + effB;
    final wShift = _warmth * 28.0;
    final baseMat = <double>[
      (sr + s) * effC, sg * effC, sb * effC, 0, t + wShift,
      sr * effC, (sg + s) * effC, sb * effC, 0, t + wShift * 0.15,
      sr * effC, sg * effC, (sb + s) * effC, 0, t - wShift,
      0, 0, 0, 1, 0,
    ];

    if (!hasLut) return baseMat;
    final a = _lutIntensity.clamp(0.0, 1.0);
    final blended = List<double>.generate(
      20,
      (i) => identity[i] * (1.0 - a) + _activeLutMatrix![i] * a,
    );
    return _multiplyMatrices(blended, baseMat);
  }

  Future<void> _handleOneTapAutoEnhance() async {
    if (_isBusy) return;
    PsLayer? imgLayer = _selectedLayer;
    if (imgLayer == null || imgLayer.imagePath == null) {
      for (final l in _layers.reversed) {
        if (l.type == 'image' && l.imagePath != null) {
          imgLayer = l;
          break;
        }
      }
    }
    if (imgLayer == null || imgLayer.imagePath == null) {
      _setStatus('Import an image layer first to run One-Tap Auto Enhance.');
      return;
    }
    setState(() {
      _isBusy = true;
      _busyProgress = 0.35;
      _statusText = 'Analyzing exposure, contrast & white balance...';
    });
    try {
      final res = await FFmpegService.analyzeAutoColorGrade(imgLayer.imagePath!);
      if (!mounted) return;
      _pushUndo('Auto Enhance');
      setState(() {
        _brightness = res.brightness;
        _contrast = res.contrast;
        _saturation = res.saturation;
        _warmth = res.warmth;
        _sharpen = res.sharpen;
        _statusText = 'Auto Enhanced! ${res.summary}';
      });
      _recordActionStep('auto_enhance', 'One-Tap Auto Enhance');
    } catch (e) {
      _setStatus('Auto Enhance Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _selectBuiltInLut(String lutId, String lutName) async {
    if (_isBusy) return;
    if (_selectedLutId == lutId) {
      _pushUndo();
      setState(() {
        _selectedLutId = null;
        _customLutPath = null;
        _activeLutMatrix = null;
        _statusText = 'Cleared LUT filter';
      });
      return;
    }
    try {
      final lutPath = await FFmpegService.ensureBuiltInLutFile(lutId);
      final mat = await FFmpegService.parseCubeLutPreviewMatrix(lutPath);
      if (!mounted) return;
      _pushUndo('LUT: $lutName');
      setState(() {
        _selectedLutId = lutId;
        _customLutPath = lutPath;
        _activeLutMatrix = mat;
        _statusText = 'Applied LUT: $lutName';
      });
      _recordActionStep('apply_lut', 'LUT: $lutName', {'lutId': lutId, 'lutName': lutName});
    } catch (e) {
      _setStatus('LUT Error: $e');
    }
  }

  Future<void> _pickCustomLut() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import Custom LUT (.cube)',
      type: FileType.custom,
      allowedExtensions: ['cube', '3dl'],
    );
    final pth = res?.files.single.path;
    if (pth == null) return;
    final mat = await FFmpegService.parseCubeLutPreviewMatrix(pth);
    if (!mounted) return;
    _pushUndo();
    setState(() {
      _selectedLutId = 'custom';
      _customLutPath = pth;
      _activeLutMatrix = mat;
      _statusText = 'Loaded Custom LUT: ${p.basename(pth)}';
    });
  }

  void _resetAllColorGrading() {
    _pushUndo();
    setState(() {
      _brightness = 0.0;
      _contrast = 1.0;
      _saturation = 1.0;
      _warmth = 0.0;
      _highlights = 0.0;
      _shadows = 0.0;
      _vignette = 0.0;
      _sharpen = 0.0;
      _selectedLutId = null;
      _customLutPath = null;
      _activeLutMatrix = null;
      _lutIntensity = 1.0;
      _statusText = 'Color grading reset.';
    });
  }

  // ===========================================================================
  // FULL-RESOLUTION NON-DESTRUCTIVE RENDER & EXPORT (PNG / JPG / WEBP + TIMELINE)
  // ===========================================================================
  Future<Uint8List> _renderDocumentToPngBytes({
    int? overrideW,
    int? overrideH,
    List<PsLayer>? overrideLayers,
    String? overrideBgMode,
    bool includeGlobalColorGrade = true,
  }) async {
    final w = overrideW ?? _docWidth;
    final h = overrideH ?? _docHeight;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    );
    if (w != _docWidth || h != _docHeight) {
      canvas.scale(w / _docWidth, h / _docHeight);
    }

    final painter = _PsDocumentPainter(
      docWidth: _docWidth,
      docHeight: _docHeight,
      layers: overrideLayers ?? _layers,
      getActiveStroke: () => null,
      getActiveStrokeLayerId: () => null,
      getActiveStrokeOnMask: () => false,
      showMaskOverlay: false,
      canvasBgMode: overrideBgMode ?? _canvasBgMode,
      canvasBgColor1: _canvasBgColor1,
      canvasBgColor2: _canvasBgColor2,
      canvasBgBlur: _canvasBgBlur,
      showCheckerboard: false, // NEVER bake checkerboard into exported image!
      colorMatrix: includeGlobalColorGrade ? _buildGlobalColorMatrix() : null,
      vignette: (includeGlobalColorGrade && !_showBeforeOriginal) ? _vignette : 0.0,
      showBeforeOriginal: _showBeforeOriginal,
      selectedLayerId: null,
      selectionRect: null,
      marqueeIsEllipse: false,
      penNodes: const [],
      penPathClosed: false,
      penSelectedNodeIdx: null,
      getPenHoverPt: () => null,
      penHoverClosesPath: false,
      showGuides: false,
      hGuides: const [],
      vGuides: const [],
      showCropOverlay: false,
      cropTop: 0,
      cropBottom: 0,
      cropLeft: 0,
      cropRight: 0,
      gradPreviewStart: null,
      gradPreviewEnd: null,
      gradPreviewC1: _activeColor,
      gradPreviewC2: _secondaryColor,
    );
    painter.paint(canvas, Size(_docWidth.toDouble(), _docHeight.toDouble()));
    final picture = recorder.endRecording();
    final uiImage = await picture.toImage(w, h);
    final byteData = await uiImage.toByteData(format: ui.ImageByteFormat.png);
    uiImage.dispose();
    picture.dispose();
    return byteData!.buffer.asUint8List();
  }

  /// Opens the Full Pro Export Dialog (PNG/JPG/WEBP/GIF/MPG/BMP + Quality + Dimensions + Layer Scope!)
  Future<String?> _openProExportDialogAndSave({
    bool defaultSelectedLayerOnly = false,
  }) async {
    if (_isBusy) return null;
    if (_layers.isEmpty && _canvasBgMode == 'transparent') {
      _setStatus('Canvas is empty — import an image or add a layer first.');
      return null;
    }
    final sel = _selectedLayer;
    final hasSel = sel != null && sel.type != 'group';
    final cfg = await showPsProExportDialog(
      context,
      docWidth: _docWidth,
      docHeight: _docHeight,
      initialFormat: _exportFormat,
      initialQuality: _exportQuality,
      hasSelectedLayer: hasSel,
      selectedLayerName: sel?.name,
      defaultSelectedLayerOnly: defaultSelectedLayerOnly,
    );
    if (cfg == null || !mounted) return null;
    setState(() {
      _exportFormat = cfg.format;
      _exportQuality = cfg.qualityValue;
    });
    return _exportDocument(
      sendToTimeline: false,
      saveAsDialog: true,
      configOverride: cfg,
    );
  }

  Future<String?> _exportDocument({
    required bool sendToTimeline,
    bool saveAsDialog = false,
    PsExportConfig? configOverride,
  }) async {
    if (_isBusy) return null;
    if (_layers.isEmpty && _canvasBgMode == 'transparent') {
      _setStatus('Canvas is empty — import an image or add a layer first.');
      return null;
    }

    final fmt = sendToTimeline
        ? 'png'
        : (configOverride?.format ?? _exportFormat);
    final qVal = configOverride?.qualityValue ?? _exportQuality;
    final outW = configOverride?.width ?? _docWidth;
    final outH = configOverride?.height ?? _docHeight;
    final layerOnly = configOverride?.selectedLayerOnly == true;

    String outPath;
    if (saveAsDialog) {
      final baseName = layerOnly && _selectedLayer != null
          ? _selectedLayer!.name.replaceAll(RegExp(r'[^\w\- ]'), '_')
          : 'studio_image_${DateTime.now().millisecondsSinceEpoch % 100000}';
      final chosen = await FilePicker.platform.saveFile(
        dialogTitle: 'Export ${fmt.toUpperCase()} ($outW×$outH)',
        fileName: '$baseName.$fmt',
        type: FileType.custom,
        allowedExtensions: [fmt, if (fmt == 'jpg') 'jpeg', if (fmt == 'mpg') 'mpeg'],
      );
      if (chosen == null) return null;
      outPath = chosen.toLowerCase().endsWith('.$fmt') ? chosen : '$chosen.$fmt';
    } else {
      final baseDir = FFmpegService.customOutputDir ??
          (_layers.where((l) => l.imagePath != null).firstOrNull?.imagePath != null
              ? p.dirname(
                  _layers.where((l) => l.imagePath != null).first.imagePath!)
              : Directory.systemTemp.path);
      outPath = FFmpegService.uniqueOutputPath(
        p.join(
          baseDir,
          'studio_img_${DateTime.now().millisecondsSinceEpoch % 100000}.$fmt',
        ),
      );
    }

    setState(() {
      _isBusy = true;
      _busyProgress = 0.25;
      _statusText =
          'Exporting ${layerOnly ? "Selected Layer" : "Canvas"} $outW×$outH (${fmt.toUpperCase()} • Q:$qVal%)...';
    });

    try {
      List<PsLayer>? targetLayers;
      if (layerOnly && _selectedLayer != null) {
        final sel = _selectedLayer!;
        final selIdx = _layers.indexOf(sel);
        final list = <PsLayer>[sel];
        // Include any layers clipped directly to this selected base layer!
        if (selIdx != -1) {
          for (int k = selIdx + 1; k < _layers.length; k++) {
            if (_layers[k].type == 'group') continue;
            if (_layers[k].clippedToBelow) {
              list.add(_layers[k]);
            } else {
              break;
            }
          }
        }
        targetLayers = list;
      }

      final pngBytes = await _renderDocumentToPngBytes(
        overrideW: outW,
        overrideH: outH,
        overrideLayers: targetLayers,
        overrideBgMode: layerOnly ? 'transparent' : _canvasBgMode,
        includeGlobalColorGrade: !layerOnly,
      );
      final needsFfmpegPost =
          fmt != 'png' || _sharpen > 0.02 || _layers.any((l) => l.spillClean > 0.02);

      if (!needsFfmpegPost) {
        await File(outPath).writeAsBytes(pngBytes, flush: true);
      } else {
        final tmpPng = p.join(
          Directory.systemTemp.path,
          'ps_export_${DateTime.now().microsecondsSinceEpoch}.png',
        );
        await File(tmpPng).writeAsBytes(pngBytes, flush: true);
        final vfParts = <String>[];
        if (!layerOnly && _sharpen > 0.02) {
          final amt = (_sharpen * 1.6).toStringAsFixed(2);
          vfParts.add('unsharp=5:5:$amt:5:5:0.0');
        }
        final maxSpill = _layers.fold<double>(
            0.0, (m, l) => l.spillClean > m ? l.spillClean : m);
        if (maxSpill > 0.02) {
          vfParts.add(
              'despill=type=green:mix=${(maxSpill * 0.85).toStringAsFixed(2)}:expand=0');
        }

        final args = <String>['-y'];
        if (fmt == 'mpg') {
          // Export clean 3-second MPEG-2 video still (even dimensions required by MPEG)
          args.addAll(['-loop', '1', '-i', tmpPng, '-t', '3', '-r', '30']);
          vfParts.add('scale=trunc(iw/2)*2:trunc(ih/2)*2');
          args.addAll(['-vf', vfParts.join(',')]);
          final qMpg = ((100 - qVal) * 0.25 + 2).round().clamp(2, 28);
          args.addAll(['-c:v', 'mpeg2video', '-q:v', '$qMpg', outPath]);
        } else if (fmt == 'gif') {
          args.addAll(['-i', tmpPng]);
          final pre = vfParts.isEmpty ? '' : '${vfParts.join(',')},';
          args.addAll([
            '-vf',
            '${pre}split[s0][s1];[s0]palettegen=reserve_transparent=on[p];[s1][p]paletteuse',
            outPath,
          ]);
        } else {
          args.addAll(['-i', tmpPng]);
          if (vfParts.isNotEmpty) {
            args.addAll(['-vf', vfParts.join(',')]);
          }
          if (fmt == 'jpg') {
            final q = ((100 - qVal) * 0.28 + 2).round().clamp(2, 31);
            args.addAll(['-q:v', '$q']);
          } else if (fmt == 'webp') {
            args.addAll(['-quality', '$qVal']);
          }
          args.add(outPath);
        }

        final res = await Process.run(FFmpegService.ffmpegPath, args);
        try {
          if (File(tmpPng).existsSync()) File(tmpPng).deleteSync();
        } catch (_) {}
        if (res.exitCode != 0 || !File(outPath).existsSync()) {
          await File(outPath).writeAsBytes(pngBytes, flush: true);
        }
      }

      widget.onImageExported(outPath);
      _recordActionStep(
        'export_image',
        sendToTimeline
            ? 'Send PNG to Timeline'
            : 'Export ${fmt.toUpperCase()} Copy',
        {'format': fmt, 'sendToTimeline': sendToTimeline},
      );
      if (sendToTimeline) {
        final hasAlpha = _canvasBgMode == 'transparent';
        await widget.onSendToTimeline(outPath, addAsOverlay: hasAlpha);
        _setStatus('Sent "${p.basename(outPath)}" to Video Timeline!');
      } else {
        _setStatus('Exported: ${p.basename(outPath)} ($outW×$outH • ${fmt.toUpperCase()} • Q:$qVal%)');
      }
      return outPath;
    } catch (e) {
      _setStatus('Export Error: $e');
      return null;
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  // ===========================================================================
  // BATCH IMAGE ENHANCER (Resize + Remove BG + Color/LUT + Watermark -> Export)
  // ===========================================================================
  Future<void> _runBatchImageEnhancer() async {
    if (_isBusy || _batchImagePaths.isEmpty) {
      _setStatus('Add at least 1 image to the Batch queue first.');
      return;
    }
    final outDir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Select Output Folder for Batch Enhanced Images',
    );
    if (outDir == null) return;

    setState(() {
      _isBusy = true;
      _busyProgress = 0.04;
      _statusText = 'Starting Batch Enhancer (${_batchImagePaths.length} images)...';
    });

    int doneCount = 0;
    String? lastSaved;
    try {
      for (int i = 0; i < _batchImagePaths.length; i++) {
        final src = _batchImagePaths[i];
        if (!File(src).existsSync()) continue;
        setState(() {
          _busyProgress = ((i + 0.2) / _batchImagePaths.length).clamp(0.05, 0.98);
          _statusText = 'Batch (${i + 1}/${_batchImagePaths.length}): ${p.basename(src)}...';
        });

        String workPath = src;
        if (_batchApplyRemoveBg) {
          try {
            workPath = await AiToolsService.removeImageBackground(src, onProgress: (_, __) {});
          } catch (_) {}
        }

        final img = await _decodeFileToUiImage(workPath);
        if (img == null) continue;

        int tw = img.width, th = img.height;
        if (_batchResizePreset == '1920x1080') {
          tw = 1920; th = 1080;
        } else if (_batchResizePreset == '1080x1080') {
          tw = 1080; th = 1080;
        } else if (_batchResizePreset == '1080x1920') {
          tw = 1080; th = 1920;
        } else if (_batchResizePreset == '1080x1350') {
          tw = 1080; th = 1350;
        }

        final fitScale = math.min(tw / math.max(1, img.width), th / math.max(1, img.height));
        final batchLayers = <PsLayer>[
          PsLayer(
            id: 'b_img',
            name: 'Base',
            type: 'image',
            x: tw / 2.0,
            y: th / 2.0,
            width: img.width * fitScale,
            height: img.height * fitScale,
            decodedImage: img,
            imagePath: workPath,
          ),
        ];

        if (_batchApplyWatermark) {
          if (_batchWatermarkLogoPath != null &&
              File(_batchWatermarkLogoPath!).existsSync()) {
            final logoImg = await _decodeFileToUiImage(_batchWatermarkLogoPath!);
            if (logoImg != null) {
              final lw = (tw * 0.16).clamp(60.0, 360.0);
              final lh = lw * (logoImg.height / math.max(1, logoImg.width));
              batchLayers.add(PsLayer(
                id: 'b_wm',
                name: 'Logo',
                type: 'image',
                x: tw - lw / 2 - 36,
                y: th - lh / 2 - 36,
                width: lw,
                height: lh,
                opacity: 0.78,
                decodedImage: logoImg,
              ));
            }
          } else if (_batchWatermarkText.trim().isNotEmpty) {
            batchLayers.add(PsLayer(
              id: 'b_wmt',
              name: 'Watermark',
              type: 'text',
              x: tw * 0.80,
              y: th * 0.92,
              width: tw * 0.36,
              height: 80,
              opacity: 0.75,
              text: _batchWatermarkText.trim(),
              fontSize: (math.min(tw, th) * 0.036).clamp(18.0, 56.0),
              textColor: Colors.white,
              strokeColor: Colors.black,
              strokeWidth: 2.0,
              dropShadowEnabled: true,
            ));
          }
        }

        final rec = ui.PictureRecorder();
        final c = Canvas(rec, Rect.fromLTWH(0, 0, tw.toDouble(), th.toDouble()));
        final painter = _PsDocumentPainter(
          docWidth: tw,
          docHeight: th,
          layers: batchLayers,
          getActiveStroke: () => null,
          getActiveStrokeLayerId: () => null,
          getActiveStrokeOnMask: () => false,
          showMaskOverlay: false,
          canvasBgMode: _batchApplyRemoveBg ? 'transparent' : _canvasBgMode,
          canvasBgColor1: _canvasBgColor1,
          canvasBgColor2: _canvasBgColor2,
          canvasBgBlur: _canvasBgBlur,
          showCheckerboard: false,
          colorMatrix: _batchApplyColorGrade ? _buildGlobalColorMatrix() : null,
          vignette: _batchApplyColorGrade ? _vignette : 0.0,
          showBeforeOriginal: false,
          selectedLayerId: null,
          selectionRect: null,
          marqueeIsEllipse: false,
          penNodes: const [],
          penPathClosed: false,
          penSelectedNodeIdx: null,
          getPenHoverPt: () => null,
          penHoverClosesPath: false,
          showGuides: false,
          hGuides: const [],
          vGuides: const [],
          showCropOverlay: false,
          cropTop: 0,
          cropBottom: 0,
          cropLeft: 0,
          cropRight: 0,
          gradPreviewStart: null,
          gradPreviewEnd: null,
          gradPreviewC1: _activeColor,
          gradPreviewC2: _secondaryColor,
        );
        painter.paint(c, Size(tw.toDouble(), th.toDouble()));
        final pic = rec.endRecording();
        final outImg = await pic.toImage(tw, th);
        final bd = await outImg.toByteData(format: ui.ImageByteFormat.png);
        outImg.dispose();
        pic.dispose();
        img.dispose();

        final outName = '${p.basenameWithoutExtension(src)}_enhanced.$_exportFormat';
        final outPath = FFmpegService.uniqueOutputPath(p.join(outDir, outName));
        if (_exportFormat == 'png' && _sharpen <= 0.02) {
          await File(outPath).writeAsBytes(bd!.buffer.asUint8List(), flush: true);
        } else {
          final tmp = p.join(Directory.systemTemp.path, 'ps_b_$i.png');
          await File(tmp).writeAsBytes(bd!.buffer.asUint8List(), flush: true);
          final args = <String>['-y', '-i', tmp];
          if (_batchApplyColorGrade && _sharpen > 0.02) {
            args.addAll(['-vf', 'unsharp=5:5:${(_sharpen * 1.5).toStringAsFixed(2)}:5:5:0.0']);
          }
          if (_exportFormat == 'jpg') {
            final q = ((100 - _exportQuality) * 0.28 + 2).round().clamp(2, 31);
            args.addAll(['-q:v', '$q']);
          } else if (_exportFormat == 'webp') {
            args.addAll(['-quality', '$_exportQuality']);
          }
          args.add(outPath);
          await Process.run(FFmpegService.ffmpegPath, args);
          try {
            if (File(tmp).existsSync()) File(tmp).deleteSync();
          } catch (_) {}
        }
        doneCount++;
        lastSaved = outPath;
      }

      if (lastSaved != null) widget.onImageExported(lastSaved);
      _setStatus('Batch Done! Enhanced $doneCount image(s) saved to $outDir');
    } catch (e) {
      _setStatus('Batch Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  // ===========================================================================
  // PRO PHOTOSHOP FEATURES: SMART OBJECTS, MERGE/STAMP, .FSPIMG PROJECT IO,
  // ADJUSTMENT LAYERS, LAYER STYLES (fx), ALIGN/DISTRIBUTE, MAGIC WAND,
  // CLONE STAMP, SPOT HEALING & PERSPECTIVE FREE DISTORT
  // ===========================================================================

  /// Adds a Non-Destructive Adjustment Layer (Brightness/Contrast, Hue/Sat, Color Balance, Curves/Levels, Solid Color)
  void _addAdjustmentLayer(String adjKind) {
    _pushUndo('Add Adjustment Layer');
    final titles = <String, String>{
      'brightness_contrast': 'Brightness / Contrast',
      'hue_saturation': 'Hue / Saturation',
      'color_balance': 'Color Balance',
      'curves_levels': 'Curves / Levels',
      'solid_color': 'Solid Color Fill',
    };
    final layer = PsLayer(
      id: 'adj_${DateTime.now().microsecondsSinceEpoch}',
      name: titles[adjKind] ?? 'Adjustment',
      type: 'adjustment',
      adjKind: adjKind,
      adjColor: _activeColor,
      x: _docWidth / 2.0,
      y: _docHeight / 2.0,
      width: _docWidth.toDouble(),
      height: _docHeight.toDouble(),
    );
    setState(() {
      final sel = _selectedLayer;
      final idx = sel != null ? _layers.indexOf(sel) : -1;
      if (idx != -1) {
        _layers.insert(idx + 1, layer);
      } else {
        _layers.add(layer);
      }
      _setSingleLayerSelection(layer.id);
      _rightPanelTab = 0;
      _showPropsPanel = true;
      _statusText =
          'Added ${layer.name} — Alt+Click below to clip to 1 layer only!';
    });
    _scheduleCanvasTick();
  }

  /// Converts 1 or multiple selected layers into a Non-Destructive SMART OBJECT (with embedded smartChildren!)
  Future<void> _convertSelectedToSmartObject() async {
    if (_isBusy) return;
    final targetIds = <String>{..._selectedLayerIds};
    if (targetIds.isEmpty && _selectedLayerId != null) {
      targetIds.add(_selectedLayerId!);
    }
    final picked = _layers
        .where((l) => targetIds.contains(l.id) && l.type != 'group')
        .toList();
    if (picked.isEmpty) {
      _setStatus('Select 1 or more layers (Shift+Click / Ctrl+Click) to Convert to Smart Object.');
      return;
    }
    // If a single Smart Object is selected, unpack it instead!
    if (picked.length == 1 && picked.first.type == 'smart_object') {
      _unpackSmartObject(picked.first);
      return;
    }

    setState(() {
      _isBusy = true;
      _busyProgress = 0.35;
      _statusText = 'Creating Smart Object (${picked.length} layer(s))...';
    });
    try {
      final pngBytes = await _renderDocumentToPngBytes(
        overrideLayers: picked,
        overrideBgMode: 'transparent',
        includeGlobalColorGrade: false,
      );
      final outPath = p.join(
        Directory.systemTemp.path,
        'ps_smart_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(outPath).writeAsBytes(pngBytes, flush: true);
      final uiImg = await _decodeFileToUiImage(outPath);
      if (uiImg == null || !mounted) return;

      _pushUndo('Convert to Smart Object');
      final insertIdx = _layers.indexOf(picked.first).clamp(0, _layers.length);
      final smartName = picked.length == 1
          ? '${picked.first.name} (Smart)'
          : 'Smart Object (${picked.length} Layers)';
      final smartLayer = PsLayer(
        id: 'smart_${DateTime.now().microsecondsSinceEpoch}',
        name: smartName,
        type: 'smart_object',
        x: _docWidth / 2.0,
        y: _docHeight / 2.0,
        width: _docWidth.toDouble(),
        height: _docHeight.toDouble(),
        imagePath: outPath,
        originalImagePath: outPath,
        decodedImage: uiImg,
        smartChildren: picked.map((l) => l.copy()).toList(),
      );

      setState(() {
        _layers.removeWhere((l) => targetIds.contains(l.id));
        _layers.insert(insertIdx.clamp(0, _layers.length), smartLayer);
        _sanitizeClippingMasks();
        _setSingleLayerSelection(smartLayer.id);
        _statusText =
            'Created Smart Object ($smartName) — Right-Click → Unpack anytime to edit original layers!';
      });
      _scheduleCanvasTick();
    } catch (e) {
      _setStatus('Smart Object Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Unpacks a Smart Object back into its original individual editable layers!
  void _unpackSmartObject(PsLayer smartLayer) {
    if (smartLayer.type != 'smart_object' || smartLayer.smartChildren.isEmpty) {
      _setStatus('No embedded layers inside "${smartLayer.name}".');
      return;
    }
    _pushUndo('Unpack Smart Object');
    final idx = _layers.indexOf(smartLayer);
    if (idx == -1) return;
    final restored = smartLayer.smartChildren.map((c) => c.copy()).toList();
    setState(() {
      _layers.removeAt(idx);
      _layers.insertAll(idx, restored);
      _sanitizeClippingMasks();
      _selectedLayerIds
        ..clear()
        ..addAll(restored.map((r) => r.id));
      _selectedLayerId = restored.last.id;
      _statusText =
          'Unpacked "${smartLayer.name}" → restored ${restored.length} editable layer(s)!';
    });
    _scheduleCanvasTick();
  }

  /// Merges selected layers (Ctrl+E) OR Stamps all visible layers (Ctrl+Shift+Alt+E) into 1 raster layer!
  Future<void> _mergeOrStampLayers({required bool stampAllVisible}) async {
    if (_isBusy) return;
    List<PsLayer> targets;
    if (stampAllVisible) {
      targets = _layers.where((l) => l.visible && l.type != 'group').toList();
      if (targets.isEmpty) {
        _setStatus('No visible layers to Stamp.');
        return;
      }
    } else {
      final ids = <String>{..._selectedLayerIds};
      if (ids.isEmpty && _selectedLayerId != null) ids.add(_selectedLayerId!);
      targets = _layers.where((l) => ids.contains(l.id) && l.type != 'group').toList();
      if (targets.length < 2) {
        // If only 1 layer selected, merge it down with the layer directly below it (classic Photoshop Ctrl+E!)
        if (targets.length == 1) {
          final below = _drawableLayerBelow(targets.first);
          if (below != null) {
            targets = [below, targets.first];
          } else {
            _setStatus('Select 2+ layers (or select a layer above another) to Merge (Ctrl+E).');
            return;
          }
        } else {
          return;
        }
      }
    }

    setState(() {
      _isBusy = true;
      _busyProgress = 0.35;
      _statusText = stampAllVisible
          ? 'Stamping ${targets.length} visible layers...'
          : 'Merging ${targets.length} layers...';
    });
    try {
      final pngBytes = await _renderDocumentToPngBytes(
        overrideLayers: targets,
        overrideBgMode: stampAllVisible ? _canvasBgMode : 'transparent',
        includeGlobalColorGrade: stampAllVisible,
      );
      final outPath = p.join(
        Directory.systemTemp.path,
        'ps_${stampAllVisible ? "stamp" : "merge"}_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(outPath).writeAsBytes(pngBytes, flush: true);
      final uiImg = await _decodeFileToUiImage(outPath);
      if (uiImg == null || !mounted) return;

      _pushUndo(stampAllVisible ? 'Stamp Visible' : 'Merge Layers');
      final mergedLayer = PsLayer(
        id: 'mrg_${DateTime.now().microsecondsSinceEpoch}',
        name: stampAllVisible
            ? 'Stamped Visible'
            : 'Merged (${targets.length} Layers)',
        type: 'image',
        x: _docWidth / 2.0,
        y: _docHeight / 2.0,
        width: _docWidth.toDouble(),
        height: _docHeight.toDouble(),
        imagePath: outPath,
        originalImagePath: outPath,
        decodedImage: uiImg,
      );

      setState(() {
        if (stampAllVisible) {
          _layers.add(mergedLayer);
        } else {
          final tIds = targets.map((e) => e.id).toSet();
          final insertIdx = _layers.indexOf(targets.first).clamp(0, _layers.length);
          _layers.removeWhere((l) => tIds.contains(l.id));
          _layers.insert(insertIdx.clamp(0, _layers.length), mergedLayer);
        }
        _sanitizeClippingMasks();
        _setSingleLayerSelection(mergedLayer.id);
        _statusText = stampAllVisible
            ? 'Stamped all visible layers onto top layer!'
            : 'Merged ${targets.length} layers into 1 layer (Ctrl+Z Undo)';
      });
      _scheduleCanvasTick();
    } catch (e) {
      _setStatus('Merge Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Serializes the complete Image Studio project (layers, masks, fonts, guides, grades, LUTs) to [targetPath].
  Future<void> _writeProjectFileToPath(String targetPath) async {
    final snapshotLayers = List<PsLayer>.from(_layers);
    final layersJson = <Map<String, dynamic>>[];
    for (final l in snapshotLayers) {
      layersJson.add(await PsProjectCodec.layerToJson(l));
    }
    final payload = {
      'version': 2,
      'savedAt': DateTime.now().toIso8601String(),
      'docWidth': _docWidth,
      'docHeight': _docHeight,
      'canvasBgMode': _canvasBgMode,
      'canvasBgColor1': _canvasBgColor1.value,
      'canvasBgColor2': _canvasBgColor2.value,
      'canvasBgBlur': _canvasBgBlur,
      'brightness': _brightness,
      'contrast': _contrast,
      'saturation': _saturation,
      'warmth': _warmth,
      'highlights': _highlights,
      'shadows': _shadows,
      'vignette': _vignette,
      'sharpen': _sharpen,
      'selectedLutId': _selectedLutId,
      'customLutPath': _customLutPath,
      'lutIntensity': _lutIntensity,
      'hGuides': List<double>.from(_hGuides),
      'vGuides': List<double>.from(_vGuides),
      'layers': layersJson,
    };
    await File(targetPath).writeAsString(
      const JsonEncoder.withIndent('  ').convert(payload),
      flush: true,
    );
  }

  /// Runs silently every 60 seconds (or on manual click) to protect all layers against crashes & power outages!
  Future<void> _runBackgroundImageAutosave({bool manualTrigger = false}) async {
    if (!mounted || _isBusy || _isAutosaving) return;
    if (!_hasEditableCanvasContent) return;
    if (!manualTrigger && !_hasUnsavedChanges) return;

    setState(() => _isAutosaving = true);
    try {
      await ProjectRecoveryService.saveImageAutosaveSnapshot(
        _writeProjectFileToPath,
        maxVersions: 5,
      );
      if (mounted) {
        final now = DateTime.now();
        final hh = now.hour.toString().padLeft(2, '0');
        final mm = now.minute.toString().padLeft(2, '0');
        setState(() {
          _lastAutosaveAt = now;
          _imageAutosaveTime = now;
          if (manualTrigger) {
            _statusText = 'Auto-Save backup updated ($hh:$mm) — ${_layers.length} layer(s) protected!';
          }
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isAutosaving = false);
    }
  }

  /// Saves full editable multi-layer project to `.fspimg` file! Returns true if saved successfully.
  Future<bool> _saveEditableProject({bool forceSaveAs = false}) async {
    if (_isBusy) return false;
    String? savePath = forceSaveAs ? null : _currentProjectPath;
    if (savePath == null) {
      savePath = await FilePicker.platform.saveFile(
        dialogTitle: 'Save Editable Image Studio Project (.fspimg)',
        fileName: 'project_${DateTime.now().millisecondsSinceEpoch % 100000}.fspimg',
        type: FileType.custom,
        allowedExtensions: ['fspimg'],
      );
      if (savePath == null) return false;
    }
    final outPath = savePath.toLowerCase().endsWith('.fspimg')
        ? savePath
        : '$savePath.fspimg';

    setState(() {
      _isBusy = true;
      _busyProgress = 0.25;
      _statusText = 'Saving editable project (${_layers.length} layers)...';
    });
    try {
      await _writeProjectFileToPath(outPath);
      ProjectRecoveryService.clearImageAutosave();
      if (mounted) {
        setState(() {
          _currentProjectPath = outPath;
          _hasUnsavedChanges = false;
          _hasImageAutosaveRecovery = false;
          _lastAutosaveAt = DateTime.now();
          _statusText =
              'Saved Editable Project: ${p.basename(outPath)} (${_layers.length} layers)';
        });
      }
      return true;
    } catch (e) {
      _setStatus('Project Save Error: $e');
      return false;
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Opens file picker and loads an editable `.fspimg` multi-layer project file!
  Future<void> _loadEditableProject() async {
    if (_isBusy) return;
    if (_hasUnsavedChanges && _hasEditableCanvasContent) {
      final decision = await _showUnsavedCloseDialog(
        title: 'Unsaved Changes Before Opening',
        message:
            'Your current canvas (${_layers.length} layer(s)) has unsaved edits. Save before opening another project?',
        primaryCloseLabel: 'Discard & Open',
        showExport: false,
      );
      if (decision == 'cancel' || decision == null) return;
      if (decision == 'save') {
        final ok = await _saveEditableProject();
        if (!ok) return;
      }
    }
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Open Editable Image Studio Project (.fspimg)',
      type: FileType.custom,
      allowedExtensions: ['fspimg'],
    );
    final pth = res?.files.single.path;
    if (pth == null || !File(pth).existsSync()) return;
    await _loadEditableProjectFromPath(pth, isRecovery: false);
  }

  /// Loads any `.fspimg` file (manual project OR crash auto-save recovery snapshot)!
  Future<void> _loadEditableProjectFromPath(
    String pth, {
    bool isRecovery = false,
  }) async {
    if (_isBusy || !File(pth).existsSync()) return;
    setState(() {
      _isBusy = true;
      _busyProgress = 0.25;
      _statusText = isRecovery
          ? 'Recovering auto-saved Image Studio project...'
          : 'Opening project ${p.basename(pth)}...';
    });
    try {
      final raw = jsonDecode(await File(pth).readAsString());
      if (raw is! Map) throw Exception('Invalid .fspimg project format.');
      final loadedLayers = <PsLayer>[];
      if (raw['layers'] is List) {
        for (final item in (raw['layers'] as List)) {
          if (item is Map) {
            final l = await PsProjectCodec.layerFromJson(
              Map<String, dynamic>.from(item),
              decodeFile: _decodeFileToUiImage,
            );
            if (l.fontPath != null && File(l.fontPath!).existsSync()) {
              final fam = await _loadFontFamilyFromFile(l.fontPath!);
              if (fam != null) l.fontFamily = fam;
            }
            loadedLayers.add(l);
          }
        }
      }
      String? loadedLutId = raw['selectedLutId']?.toString();
      String? loadedLutPath = raw['customLutPath']?.toString();
      List<double>? loadedLutMat;
      if (loadedLutId != null &&
          loadedLutId.isNotEmpty &&
          loadedLutId != 'custom') {
        try {
          loadedLutPath = await FFmpegService.ensureBuiltInLutFile(loadedLutId);
        } catch (_) {}
      }
      if (loadedLutPath != null &&
          loadedLutPath.isNotEmpty &&
          File(loadedLutPath).existsSync()) {
        loadedLutMat = await FFmpegService.parseCubeLutPreviewMatrix(loadedLutPath);
      } else {
        loadedLutPath = null;
      }

      if (!mounted) return;
      _pushUndo(isRecovery ? 'Recover Auto-Save' : 'Load Project');
      setState(() {
        _docWidth = ((raw['docWidth'] as num?)?.toInt() ?? 1920).clamp(64, 4096);
        _docHeight = ((raw['docHeight'] as num?)?.toInt() ?? 1080).clamp(64, 4096);
        _customWCtrl.text = '$_docWidth';
        _customHCtrl.text = '$_docHeight';
        _canvasBgMode = (raw['canvasBgMode'] ?? 'transparent').toString();
        _canvasBgColor1 = Color((raw['canvasBgColor1'] as num?)?.toInt() ?? 0xFF0F172A);
        _canvasBgColor2 = Color((raw['canvasBgColor2'] as num?)?.toInt() ?? 0xFF1E1B4B);
        _canvasBgBlur = (raw['canvasBgBlur'] as num?)?.toDouble() ?? 24.0;
        _brightness = (raw['brightness'] as num?)?.toDouble() ?? 0.0;
        _contrast = (raw['contrast'] as num?)?.toDouble() ?? 1.0;
        _saturation = (raw['saturation'] as num?)?.toDouble() ?? 1.0;
        _warmth = (raw['warmth'] as num?)?.toDouble() ?? 0.0;
        _highlights = (raw['highlights'] as num?)?.toDouble() ?? 0.0;
        _shadows = (raw['shadows'] as num?)?.toDouble() ?? 0.0;
        _vignette = (raw['vignette'] as num?)?.toDouble() ?? 0.0;
        _sharpen = (raw['sharpen'] as num?)?.toDouble() ?? 0.0;
        _selectedLutId = loadedLutId;
        _customLutPath = loadedLutPath;
        _activeLutMatrix = loadedLutMat;
        _lutIntensity = (raw['lutIntensity'] as num?)?.toDouble() ?? 1.0;
        _hGuides
          ..clear()
          ..addAll(((raw['hGuides'] as List?) ?? const [])
              .whereType<num>()
              .map((n) => n.toDouble()));
        _vGuides
          ..clear()
          ..addAll(((raw['vGuides'] as List?) ?? const [])
              .whereType<num>()
              .map((n) => n.toDouble()));
        _layers
          ..clear()
          ..addAll(loadedLayers);
        _sanitizeClippingMasks();
        _setSingleLayerSelection(_layers.isNotEmpty ? _layers.last.id : null);
        _autoFitPending = true;
        _hasImageAutosaveRecovery = false;
        if (isRecovery) {
          _hasUnsavedChanges = true;
          _statusText =
              'Recovered auto-saved session (${_layers.length} layer(s)) — Save Project (.fspimg) to keep permanently!';
        } else {
          _currentProjectPath = pth;
          _hasUnsavedChanges = false;
          _statusText =
              'Opened Project "${p.basename(pth)}" (${_layers.length} layers)!';
        }
      });
      _scheduleCanvasTick();
    } catch (e) {
      _setStatus('Project Open Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Startup Crash / Power-Cut Recovery Dialog when an unsaved Image Studio auto-save is detected!
  Future<void> _promptRecoverUnsavedImageSession() async {
    if (!mounted || !_hasImageAutosaveRecovery) return;
    final dt = _imageAutosaveTime;
    String timeStr = 'recent session';
    if (dt != null) {
      String two(int n) => n.toString().padLeft(2, '0');
      timeStr =
          '${dt.year}-${two(dt.month)}-${two(dt.day)} at ${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
    }

    final action = await showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        backgroundColor: _proBgPanel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: _proBorder),
        ),
        title: const Row(
          children: [
            Icon(Icons.restore_rounded, size: 20, color: Color(0xFFFBBF24)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Recover Unsaved Image Project?',
                style: TextStyle(fontSize: 13.5, color: _proText),
              ),
            ),
          ],
        ),
        content: Text(
          'An auto-saved Image Studio session from $timeStr was found (possibly from a crash or power cut).\n\nWould you like to restore all your layers and edits?',
          style: const TextStyle(fontSize: 11.5, color: _proTextMuted, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'discard'),
            style: TextButton.styleFrom(foregroundColor: _proDanger),
            child: const Text('Discard'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'versions'),
            child: const Text('All Backups', style: TextStyle(color: _proTextMuted)),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, 'recover'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _proAccent,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.restore_rounded, size: 15),
            label: const Text('Recover Layers'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (action == 'recover') {
      await _loadEditableProjectFromPath(
        ProjectRecoveryService.imageAutosavePath,
        isRecovery: true,
      );
    } else if (action == 'versions') {
      await _showImageAutosaveVersionsDialog();
    } else if (action == 'discard') {
      ProjectRecoveryService.clearImageAutosave();
      setState(() {
        _hasImageAutosaveRecovery = false;
        _statusText = 'Discarded previous auto-save recovery.';
      });
    }
  }

  /// Rolling 5-Version Image Studio Auto-Save History Restore Dialog (Matches Video Editor!)
  Future<void> _showImageAutosaveVersionsDialog() async {
    final versions = ProjectRecoveryService.listImageAutosaveVersions();
    if (versions.isEmpty) {
      _setStatus('No Image Studio auto-save backups available yet (auto-saves every 60s).');
      return;
    }
    String fmtDate(DateTime dt) {
      String two(int n) => n.toString().padLeft(2, '0');
      return '${dt.year}-${two(dt.month)}-${two(dt.day)}  ${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
    }

    final chosen = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _proBgPanel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: _proBorder),
        ),
        title: const Row(
          children: [
            Icon(Icons.history_rounded, size: 18, color: _proAccentLight),
            SizedBox(width: 8),
            Text('Restore Image Auto-Save Version',
                style: TextStyle(fontSize: 13.5, color: _proText)),
          ],
        ),
        content: SizedBox(
          width: 410,
          height: 265,
          child: ListView.separated(
            itemCount: versions.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (_, i) {
              final v = versions[i];
              return InkWell(
                onTap: () => Navigator.pop(ctx, v.path),
                borderRadius: BorderRadius.circular(7),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: _proBgCard,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: i == 0 ? _proAccent : _proBorder,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        i == 0 ? Icons.restore_rounded : Icons.schedule_rounded,
                        size: 16,
                        color: i == 0 ? _proAccentLight : _proTextMuted,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              i == 0
                                  ? 'Latest Backup (${fmtDate(v.savedAt)})'
                                  : 'Backup #${i + 1} (${fmtDate(v.savedAt)})',
                              style: const TextStyle(
                                fontSize: 11.2,
                                fontWeight: FontWeight.w600,
                                color: _proText,
                              ),
                            ),
                            Text(
                              'Size: ${v.formattedSize}',
                              style: const TextStyle(
                                fontSize: 10.2,
                                color: _proTextMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded,
                          size: 16, color: _proTextMuted),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Close', style: TextStyle(color: _proTextMuted)),
          ),
        ],
      ),
    );
    if (chosen != null && mounted) {
      await _loadEditableProjectFromPath(chosen, isRecovery: true);
    }
  }

  /// Unified Photoshop-Style Unsaved Changes Confirmation Dialog!
  Future<String?> _showUnsavedCloseDialog({
    required String title,
    required String message,
    String primaryCloseLabel = "Don't Save",
    bool showExport = true,
  }) async {
    if (!mounted || _isClosePromptOpen) return 'cancel';
    _isClosePromptOpen = true;
    try {
      return await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          backgroundColor: _proBgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: _proBorder),
          ),
          title: Row(
            children: [
              const Icon(Icons.warning_amber_rounded,
                  color: Color(0xFFFBBF24), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title,
                    style: const TextStyle(fontSize: 13.5, color: _proText)),
              ),
            ],
          ),
          content: Text(
            message,
            style: const TextStyle(
                fontSize: 11.8, color: _proTextMuted, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: const Text('Cancel', style: TextStyle(color: _proTextMuted)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'close'),
              style: TextButton.styleFrom(foregroundColor: _proDanger),
              child: Text(primaryCloseLabel),
            ),
            if (showExport)
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, 'export'),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: _proBorder),
                  foregroundColor: _proText,
                ),
                child: const Text('Export Image'),
              ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(ctx, 'save'),
              style: ElevatedButton.styleFrom(
                backgroundColor: _proAccent,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.save_outlined, size: 15),
              label: const Text('Save Project & Close'),
            ),
          ],
        ),
      );
    } finally {
      _isClosePromptOpen = false;
    }
  }

  /// Intercepts Windows Main Window [X] Close Button when user has unsaved Image Studio layers!
  Future<ui.AppExitResponse> _handleWindowCloseRequest() async {
    if (!_hasEditableCanvasContent || !_hasUnsavedChanges) {
      return ui.AppExitResponse.exit;
    }
    if (!mounted) return ui.AppExitResponse.exit;

    final action = await _showUnsavedCloseDialog(
      title: 'Unsaved Image Studio Project',
      message:
          'You have unsaved edits (${_layers.length} layer(s)) in Image Studio.\nWould you like to Save Project (.fspimg) or Export before closing?',
      primaryCloseLabel: 'Close Anyway',
      showExport: true,
    );

    if (action == 'close') {
      ProjectRecoveryService.clearImageAutosave();
      return ui.AppExitResponse.exit;
    }
    if (action == 'save') {
      final saved = await _saveEditableProject();
      return saved ? ui.AppExitResponse.exit : ui.AppExitResponse.cancel;
    }
    if (action == 'export') {
      await _openProExportDialogAndSave();
      return ui.AppExitResponse.cancel;
    }
    return ui.AppExitResponse.cancel;
  }

  /// Intercepts Image Studio's Top-Right [X] Button so accidental clicks never lose layers!
  Future<void> _handleStudioCloseButton() async {
    if (_isBusy) return;
    if (!_hasEditableCanvasContent || !_hasUnsavedChanges) {
      widget.onClose();
      return;
    }

    final action = await _showUnsavedCloseDialog(
      title: 'Save Image Project Before Closing?',
      message:
          'You have unsaved work (${_layers.length} layer(s)) in Image Studio.\nSave as editable project (.fspimg) so you can continue editing later?',
      primaryCloseLabel: "Don't Save",
      showExport: true,
    );

    if (!mounted) return;
    if (action == 'close') {
      ProjectRecoveryService.clearImageAutosave();
      widget.onClose();
    } else if (action == 'save') {
      final saved = await _saveEditableProject();
      if (saved && mounted) widget.onClose();
    } else if (action == 'export') {
      await _openProExportDialogAndSave();
    }
  }

  /// Photoshop-Exact Alignment & Distribution Engine:
  /// Honors user choice `_alignTargetMode`:
  /// - `'canvas'`: Aligns & distributes ALL selected layers relative to the full Document Canvas!
  /// - `'selection'`: Aligns & distributes 2+ selected layers relative to each other (1 layer falls back to Canvas).
  void _alignSelectedLayers(String mode) {
    final ids = <String>{..._selectedLayerIds};
    if (ids.isEmpty && _selectedLayerId != null) ids.add(_selectedLayerId!);
    final targets = _layers
        .where((l) =>
            ids.contains(l.id) &&
            !l.locked &&
            l.type != 'group' &&
            l.type != 'adjustment' &&
            l.type != 'paint' &&
            l.type != 'gradient')
        .toList();
    if (targets.isEmpty) {
      _setStatus('Select 1 or more layers to Align / Distribute.');
      return;
    }

    final bool alignToCanvas =
        _alignTargetMode == 'canvas' || targets.length == 1;

    if ((mode == 'dist_h' || mode == 'dist_v') &&
        !alignToCanvas &&
        targets.length < 3) {
      _setStatus(
          'Select 3+ layers to distribute between layers, or switch "Align To: Canvas" for 2 layers.');
      return;
    }
    if ((mode == 'dist_h' || mode == 'dist_v') &&
        alignToCanvas &&
        targets.length < 2) {
      _setStatus('Select 2+ layers (Shift+Click / Ctrl+Click) to distribute across Canvas.');
      return;
    }

    _pushUndo('Align: $mode (${alignToCanvas ? "Canvas" : "Layers"})');
    setState(() {
      if (alignToCanvas) {
        // ALIGN / DISTRIBUTE RELATIVE TO FULL CANVAS (0.._docWidth, 0.._docHeight)
        if (mode == 'dist_h') {
          targets.sort((a, b) => a.x.compareTo(b.x));
          double sumW = 0.0;
          final widths = <double>[];
          for (final l in targets) {
            final w = _getEffectiveLayerBoxSize(l).width;
            widths.add(w);
            sumW += w;
          }
          final gap = (_docWidth - sumW) / (targets.length + 1);
          double cursor = gap;
          for (int k = 0; k < targets.length; k++) {
            targets[k].x = cursor + widths[k] * 0.5;
            cursor += widths[k] + gap;
          }
        } else if (mode == 'dist_v') {
          targets.sort((a, b) => a.y.compareTo(b.y));
          double sumH = 0.0;
          final heights = <double>[];
          for (final l in targets) {
            final h = _getEffectiveLayerBoxSize(l).height;
            heights.add(h);
            sumH += h;
          }
          final gap = (_docHeight - sumH) / (targets.length + 1);
          double cursor = gap;
          for (int k = 0; k < targets.length; k++) {
            targets[k].y = cursor + heights[k] * 0.5;
            cursor += heights[k] + gap;
          }
        } else {
          for (final l in targets) {
            final sz = _getEffectiveLayerBoxSize(l);
            switch (mode) {
              case 'left':
                l.x = sz.width * 0.5;
                break;
              case 'center_h':
                l.x = _docWidth * 0.5;
                break;
              case 'right':
                l.x = _docWidth - sz.width * 0.5;
                break;
              case 'top':
                l.y = sz.height * 0.5;
                break;
              case 'center_v':
                l.y = _docHeight * 0.5;
                break;
              case 'bottom':
                l.y = _docHeight - sz.height * 0.5;
                break;
            }
          }
        }
      } else {
        // ALIGN / DISTRIBUTE RELATIVE TO SELECTED LAYERS BOUNDING BOX
        double minL = double.infinity, maxR = -double.infinity;
        double minT = double.infinity, maxB = -double.infinity;
        for (final l in targets) {
          final sz = _getEffectiveLayerBoxSize(l);
          minL = math.min(minL, l.x - sz.width * 0.5);
          maxR = math.max(maxR, l.x + sz.width * 0.5);
          minT = math.min(minT, l.y - sz.height * 0.5);
          maxB = math.max(maxB, l.y + sz.height * 0.5);
        }
        final midX = (minL + maxR) * 0.5;
        final midY = (minT + maxB) * 0.5;

        if (mode == 'dist_h' && targets.length >= 3) {
          targets.sort((a, b) => a.x.compareTo(b.x));
          final startX = targets.first.x;
          final endX = targets.last.x;
          final step = (endX - startX) / (targets.length - 1);
          for (int k = 1; k < targets.length - 1; k++) {
            targets[k].x = startX + step * k;
          }
        } else if (mode == 'dist_v' && targets.length >= 3) {
          targets.sort((a, b) => a.y.compareTo(b.y));
          final startY = targets.first.y;
          final endY = targets.last.y;
          final step = (endY - startY) / (targets.length - 1);
          for (int k = 1; k < targets.length - 1; k++) {
            targets[k].y = startY + step * k;
          }
        } else {
          for (final l in targets) {
            final sz = _getEffectiveLayerBoxSize(l);
            switch (mode) {
              case 'left':
                l.x = minL + sz.width * 0.5;
                break;
              case 'center_h':
                l.x = midX;
                break;
              case 'right':
                l.x = maxR - sz.width * 0.5;
                break;
              case 'top':
                l.y = minT + sz.height * 0.5;
                break;
              case 'center_v':
                l.y = midY;
                break;
              case 'bottom':
                l.y = maxB - sz.height * 0.5;
                break;
            }
          }
        }
      }
      final refLabel = alignToCanvas ? 'Canvas' : 'Selected Layers';
      _statusText = 'Aligned ${targets.length} layer(s) to $refLabel ($mode)';
    });
    _scheduleCanvasTick();
  }

  /// Toggles Perspective / Free Distort Mode (Ctrl+T) on the selected layer!
  void _togglePerspectiveMode([PsLayer? target]) {
    final l = target ?? _selectedLayer;
    if (l == null ||
        l.type == 'group' ||
        l.type == 'paint' ||
        l.type == 'gradient' ||
        l.type == 'adjustment') {
      _setStatus('Select an Image, Text, Shape, or Smart Object layer for Perspective / Free Distort.');
      return;
    }
    setState(() {
      _setSingleLayerSelection(l.id);
      _activeTool = PsTool.move;
      _perspectiveEditMode = !_perspectiveEditMode;
      if (_perspectiveEditMode && l.perspectiveCorners == null) {
        final sz = _getEffectiveLayerBoxSize(l);
        final hw = sz.width * 0.5;
        final hh = sz.height * 0.5;
        l.perspectiveCorners = [
          Offset(-hw, -hh), // TL
          Offset(hw, -hh),  // TR
          Offset(hw, hh),   // BR
          Offset(-hw, hh),  // BL
        ];
      }
      _statusText = _perspectiveEditMode
          ? 'Perspective / Free Distort ON — Drag any of the 4 golden corners independently!'
          : 'Perspective / Free Distort Mode OFF';
    });
    _scheduleCanvasTick();
  }

  /// Magic Wand Click Handler (W)
  Future<void> _runMagicWandAt(Offset docPt) async {
    if (_isBusy || _layers.isEmpty) return;
    try {
      const sampleW = 512;
      final sampleH = math
          .max(64, (sampleW * _docHeight / math.max(1, _docWidth)).round())
          .clamp(64, 1024);
      final rec = ui.PictureRecorder();
      final c = Canvas(rec, Rect.fromLTWH(0, 0, sampleW.toDouble(), sampleH.toDouble()));
      c.scale(sampleW / _docWidth, sampleH / _docHeight);
      final painter = _PsDocumentPainter(
        docWidth: _docWidth,
        docHeight: _docHeight,
        layers: _layers,
        getActiveStroke: () => null,
        getActiveStrokeLayerId: () => null,
        getActiveStrokeOnMask: () => false,
        showMaskOverlay: false,
        canvasBgMode: _canvasBgMode,
        canvasBgColor1: _canvasBgColor1,
        canvasBgColor2: _canvasBgColor2,
        canvasBgBlur: _canvasBgBlur,
        showCheckerboard: false,
        colorMatrix: _buildGlobalColorMatrix(),
        vignette: 0.0,
        showBeforeOriginal: false,
        selectedLayerId: null,
        selectionRect: null,
        marqueeIsEllipse: false,
        penNodes: const [],
        penPathClosed: false,
        penSelectedNodeIdx: null,
        getPenHoverPt: () => null,
        penHoverClosesPath: false,
        showGuides: false,
        hGuides: const [],
        vGuides: const [],
        showCropOverlay: false,
        cropTop: 0,
        cropBottom: 0,
        cropLeft: 0,
        cropRight: 0,
        gradPreviewStart: null,
        gradPreviewEnd: null,
        gradPreviewC1: _activeColor,
        gradPreviewC2: _secondaryColor,
      );
      painter.paint(c, Size(_docWidth.toDouble(), _docHeight.toDouble()));
      final pic = rec.endRecording();
      final img = await pic.toImage(sampleW, sampleH);
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      pic.dispose();
      if (bd == null) return;

      final res = await PsMagicWandEngine.selectAt(
        rgbaPixels: bd,
        sampleW: sampleW,
        sampleH: sampleH,
        docWidth: _docWidth,
        docHeight: _docHeight,
        docPoint: docPt,
        tolerance: _wandTolerance,
        contiguous: _wandContiguous,
      );
      if (mounted) {
        setState(() {
          _wandResult = res;
          _selectionRect = res?.docBounds;
          _statusText = res == null
              ? 'Magic Wand: No matching region found.'
              : 'Magic Wand selected region (Tolerance: $_wandTolerance) — Mask Inside, Cut Out, or Clear!';
        });
        _scheduleCanvasTick();
      }
    } catch (e) {
      _setStatus('Magic Wand Error: $e');
    }
  }

  /// Applies active Magic Wand pixel selection as a crisp Non-Destructive Layer Mask!
  Future<void> _applyMagicWandAsMask({required bool keepInside}) async {
    final wand = _wandResult;
    final layer = _selectedLayer ?? _targetImageLayer;
    if (wand == null || layer == null || layer.type == 'group') {
      _setStatus('Click on canvas with Magic Wand (W) first.');
      return;
    }
    _pushUndo(keepInside ? 'Magic Wand Keep Inside' : 'Magic Wand Cut Out');
    try {
      // Bake exact pixel-accurate mask bitmap from wand.maskImage directly into layer's baked mask!
      final w = _docWidth.clamp(64, 4096);
      final h = _docHeight.clamp(64, 4096);
      final rec = ui.PictureRecorder();
      final docRect = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
      final c = Canvas(rec, docRect);
      if (keepInside) {
        // Reveal ONLY inside wand selection
        c.drawImageRect(
          wand.maskImage,
          Rect.fromLTWH(0, 0, wand.maskImage.width.toDouble(),
              wand.maskImage.height.toDouble()),
          docRect,
          Paint()..filterQuality = FilterQuality.medium,
        );
      } else {
        // White everywhere EXCEPT erase inside wand selection
        c.drawRect(docRect, Paint()..color = const Color(0xFFFFFFFF));
        c.drawImageRect(
          wand.maskImage,
          Rect.fromLTWH(0, 0, wand.maskImage.width.toDouble(),
              wand.maskImage.height.toDouble()),
          docRect,
          Paint()
            ..blendMode = BlendMode.dstOut
            ..filterQuality = FilterQuality.medium,
        );
      }
      final pic = rec.endRecording();
      final baked = await pic.toImage(w, h);
      pic.dispose();
      final bd = await baked.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) return;

      // Apply directly onto the layer's raster image so it stays 100% crisp even across Undo/Export!
      final renderedBytes = await _renderDocumentToPngBytes(
        overrideLayers: [layer],
        overrideBgMode: 'transparent',
        includeGlobalColorGrade: false,
      );
      final codec = await ui.instantiateImageCodec(renderedBytes);
      final baseFrame = await codec.getNextFrame();

      final compRec = ui.PictureRecorder();
      final compC = Canvas(compRec, docRect);
      compC.saveLayer(docRect, Paint());
      compC.drawImage(baseFrame.image, Offset.zero, Paint());
      compC.saveLayer(docRect, Paint()..blendMode = BlendMode.dstIn);
      compC.drawImage(baked, Offset.zero, Paint());
      compC.restore();
      compC.restore();
      final compPic = compRec.endRecording();
      final finalImg = await compPic.toImage(w, h);
      final finalBd = await finalImg.toByteData(format: ui.ImageByteFormat.png);
      baseFrame.image.dispose();
      baked.dispose();
      compPic.dispose();

      if (finalBd != null && mounted) {
        final outPath = p.join(
          Directory.systemTemp.path,
          'ps_wand_${DateTime.now().microsecondsSinceEpoch}.png',
        );
        await File(outPath).writeAsBytes(finalBd.buffer.asUint8List(), flush: true);
        setState(() {
          layer.type = 'image';
          layer.imagePath = outPath;
          layer.decodedImage = finalImg;
          layer.x = _docWidth / 2.0;
          layer.y = _docHeight / 2.0;
          layer.width = _docWidth.toDouble();
          layer.height = _docHeight.toDouble();
          layer.scale = 1.0;
          layer.rotationDeg = 0.0;
          layer.maskStrokes.clear();
          layer.invalidateMaskCache();
          _wandResult = null;
          _selectionRect = null;
          _statusText = keepInside
              ? 'Magic Wand Kept Selected Area!'
              : 'Magic Wand Cut Out Selected Area!';
        });
        _scheduleCanvasTick();
      }
    } catch (e) {
      _setStatus('Magic Wand Apply Error: $e');
    }
  }


  // ===========================================================================
  // 9 NEW PHOTOSHOP TOOLS HANDLERS (Lasso, Paint Bucket, Blur/Sharpen, Dodge,
  // Burn, Sponge, Smudge, Clipping Frame Placeholder & Measure/Straighten!)
  // ===========================================================================
  bool get _isExtraPixelBrushTool =>
      _activeTool == PsTool.blurBrush ||
      _activeTool == PsTool.dodge ||
      _activeTool == PsTool.burn ||
      _activeTool == PsTool.sponge ||
      _activeTool == PsTool.smudge;

  /// Applies Freehand Lasso polygon (_lassoPoints) as a Non-Destructive Layer Mask!
  void _applyLassoAsMask({required bool keepInside}) {
    final layer = _selectedLayer ?? _targetImageLayer;
    if (layer == null) {
      _setStatus('Open an image or select a layer first.');
      return;
    }
    if (_lassoPoints.length < 3) {
      _setStatus('Draw a Freehand Lasso selection (L) on canvas first.');
      return;
    }
    _pushUndo(keepInside ? 'Lasso Keep Inside' : 'Lasso Cut Out');
    final pts = List<Offset>.from(_lassoPoints);
    setState(() {
      _setSingleLayerSelection(layer.id);
      layer.hasMask = true;
      if (keepInside) {
        layer.maskInverted = true;
        layer.maskStrokes.clear();
        layer.maskStrokes.add(PsStroke(
          points: pts,
          isReveal: true,
          isFilledShape: true,
          feather: _brushFeather,
        ));
      } else {
        layer.maskStrokes.add(PsStroke(
          points: pts,
          isReveal: false,
          isFilledShape: true,
          feather: _brushFeather,
        ));
      }
      layer.invalidateMaskCache();
      _lassoPoints.clear();
      _lassoClosed = false;
      _editingMask = true;
      _statusText = keepInside
          ? 'Applied Lasso Cutout Mask (Kept Inside)!'
          : 'Masked Out Lasso Region (Non-Destructive)!';
    });
    _scheduleCanvasTick();
  }

  /// Converts active Lasso polygon into a solid editable Vector Shape Layer!
  void _convertLassoToShape() {
    if (_lassoPoints.length < 3) return;
    _pushUndo('Lasso to Shape');
    double minX = _lassoPoints.first.dx, maxX = minX;
    double minY = _lassoPoints.first.dy, maxY = minY;
    for (final pt in _lassoPoints) {
      if (pt.dx < minX) minX = pt.dx;
      if (pt.dx > maxX) maxX = pt.dx;
      if (pt.dy < minY) minY = pt.dy;
      if (pt.dy > maxY) maxY = pt.dy;
    }
    final cx = (minX + maxX) / 2.0;
    final cy = (minY + maxY) / 2.0;
    final relPts =
        _lassoPoints.map((pt) => Offset(pt.dx - cx, pt.dy - cy)).toList();
    final shp = PsLayer(
      id: 'lasso_${DateTime.now().microsecondsSinceEpoch}',
      name: 'Lasso Shape',
      type: 'shape',
      x: cx,
      y: cy,
      width: math.max(20.0, maxX - minX),
      height: math.max(20.0, maxY - minY),
      shapeKind: 'polygon',
      fillColor: _activeColor,
      hasFill: true,
      strokeColor: _secondaryColor,
      strokeWidth: _newShapeStrokeWidth,
      customPolygonPts: relPts,
    );
    setState(() {
      _layers.add(shp);
      _setSingleLayerSelection(shp.id);
      _lassoPoints.clear();
      _lassoClosed = false;
      _activeTool = PsTool.move;
      _statusText = 'Created Vector Shape from Lasso Selection!';
    });
    _scheduleCanvasTick();
  }

  /// Paint Bucket Flood Fill (K): fills matching pixel region on selected Image Layer,
  /// OR fills selected Shape Layer, OR creates a filled raster layer if canvas is empty!
  Future<void> _runPaintBucketAt(Offset docPt) async {
    if (_isBusy) return;
    final sel = _selectedLayer;
    if (sel != null && sel.type == 'shape' && !sel.locked) {
      _pushUndo('Paint Bucket Fill Shape');
      setState(() {
        sel.fillColor = _activeColor;
        sel.hasFill = true;
        _statusText =
            'Filled "${sel.name}" with ${ColorUtils.toHex(_activeColor)}!';
      });
      _scheduleCanvasTick();
      return;
    }

    final target = _targetImageLayer;
    if (target == null || target.decodedImage == null) {
      _pushUndo('Paint Bucket Fill Canvas');
      final rec = ui.PictureRecorder();
      final r = Rect.fromLTWH(0, 0, _docWidth.toDouble(), _docHeight.toDouble());
      Canvas(rec, r).drawRect(
        r,
        Paint()..color = _activeColor.withOpacity(_brushOpacity.clamp(0.05, 1.0)),
      );
      final pic = rec.endRecording();
      final img = await pic.toImage(_docWidth, _docHeight);
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      pic.dispose();
      if (bd != null && mounted) {
        final outPath = p.join(
          Directory.systemTemp.path,
          'ps_fill_${DateTime.now().microsecondsSinceEpoch}.png',
        );
        await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
        final layer = PsLayer(
          id: 'fill_${DateTime.now().microsecondsSinceEpoch}',
          name: 'Color Fill (${ColorUtils.toHex(_activeColor)})',
          type: 'image',
          x: _docWidth / 2.0,
          y: _docHeight / 2.0,
          width: _docWidth.toDouble(),
          height: _docHeight.toDouble(),
          imagePath: outPath,
          originalImagePath: outPath,
          decodedImage: img,
        );
        setState(() {
          _layers.add(layer);
          _setSingleLayerSelection(layer.id);
          _statusText = 'Filled new layer with ${ColorUtils.toHex(_activeColor)}!';
        });
        _scheduleCanvasTick();
      }
      return;
    }

    final srcImg = target.decodedImage!;
    final sx = srcImg.width / math.max(1.0, target.width * target.scale.abs());
    final sy = srcImg.height / math.max(1.0, target.height * target.scale.abs());
    final loc = _docToLayerLocal(target, docPt);
    final lx = target.flipH ? -loc.dx : loc.dx;
    final ly = target.flipV ? -loc.dy : loc.dy;
    final imgPt = Offset(
      (lx + target.width * target.scale.abs() * 0.5) * sx,
      (ly + target.height * target.scale.abs() * 0.5) * sy,
    );

    setState(() {
      _isBusy = true;
      _busyProgress = 0.45;
      _statusText = 'Paint Bucket filling region...';
    });
    try {
      final updated = await PsExtraPixelToolsEngine.applyPaintBucket(
        sourceImage: srcImg,
        imgPixelPoint: imgPt,
        fillColor: _activeColor,
        tolerance: _bucketTolerance,
        contiguous: _bucketContiguous,
        opacity: _brushOpacity,
      );
      final bd = await updated.toByteData(format: ui.ImageByteFormat.png);
      if (bd != null && mounted) {
        final outPath = p.join(
          Directory.systemTemp.path,
          'ps_bucket_${DateTime.now().microsecondsSinceEpoch}.png',
        );
        await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
        _pushUndo('Paint Bucket Fill');
        setState(() {
          target.imagePath = outPath;
          target.decodedImage = updated;
          _statusText =
              'Paint Bucket filled with ${ColorUtils.toHex(_activeColor)} (Ctrl+Z Undo)';
        });
        _scheduleCanvasTick();
      }
    } catch (e) {
      _setStatus('Paint Bucket Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Commits Blur/Sharpen (R), Dodge (O), Burn (Shift+O), Sponge (Shift+S), or Smudge (N) brush stroke!
  Future<void> _commitExtraPixelBrushStroke() async {
    if (_retouchLivePoints.isEmpty) return;
    final pts = List<Offset>.from(_retouchLivePoints);
    _retouchLivePoints.clear();

    final target = _targetImageLayer;
    if (target == null || target.decodedImage == null) {
      _setStatus('Open or select an Image layer first to use this brush tool.');
      return;
    }

    final srcImg = target.decodedImage!;
    final sx = srcImg.width / math.max(1.0, target.width * target.scale.abs());
    final sy = srcImg.height / math.max(1.0, target.height * target.scale.abs());
    final imgPts = pts.map((docPt) {
      final loc = _docToLayerLocal(target, docPt);
      final lx = target.flipH ? -loc.dx : loc.dx;
      final ly = target.flipV ? -loc.dy : loc.dy;
      return Offset(
        (lx + target.width * target.scale.abs() * 0.5) * sx,
        (ly + target.height * target.scale.abs() * 0.5) * sy,
      );
    }).toList();
    final radiusImgPx = (_brushSize * 0.5) * ((sx + sy) * 0.5);

    final toolLabel = switch (_activeTool) {
      PsTool.blurBrush => _blurBrushIsSharpen ? 'Sharpen Brush' : 'Blur Brush',
      PsTool.dodge => 'Dodge Brush',
      PsTool.burn => 'Burn Brush',
      PsTool.sponge => _spongeSaturate ? 'Sponge Saturate' : 'Sponge Desaturate',
      PsTool.smudge => 'Smudge Brush',
      _ => 'Retouch Brush',
    };

    setState(() {
      _isBusy = true;
      _busyProgress = 0.45;
      _statusText = 'Applying $toolLabel...';
    });
    try {
      ui.Image updated;
      switch (_activeTool) {
        case PsTool.blurBrush:
          updated = await PsExtraPixelToolsEngine.applyBlurOrSharpenBrush(
            sourceImage: srcImg,
            points: imgPts,
            radiusImgPx: radiusImgPx,
            strength: _pixelBrushStrength,
            isSharpen: _blurBrushIsSharpen,
          );
          break;
        case PsTool.dodge:
        case PsTool.burn:
          updated = await PsExtraPixelToolsEngine.applyDodgeOrBurnBrush(
            sourceImage: srcImg,
            points: imgPts,
            radiusImgPx: radiusImgPx,
            exposure: _pixelBrushStrength,
            isBurn: _activeTool == PsTool.burn,
            range: _dodgeBurnRange,
          );
          break;
        case PsTool.sponge:
          updated = await PsExtraPixelToolsEngine.applySpongeBrush(
            sourceImage: srcImg,
            points: imgPts,
            radiusImgPx: radiusImgPx,
            strength: _pixelBrushStrength,
            saturate: _spongeSaturate,
          );
          break;
        case PsTool.smudge:
          updated = await PsExtraPixelToolsEngine.applySmudgeBrush(
            sourceImage: srcImg,
            points: imgPts,
            radiusImgPx: radiusImgPx,
            strength: _pixelBrushStrength,
          );
          break;
        default:
          return;
      }

      final bd = await updated.toByteData(format: ui.ImageByteFormat.png);
      if (bd != null && mounted) {
        final outPath = p.join(
          Directory.systemTemp.path,
          'ps_pxtool_${DateTime.now().microsecondsSinceEpoch}.png',
        );
        await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
        _pushUndo(toolLabel);
        setState(() {
          target.imagePath = outPath;
          target.decodedImage = updated;
          _statusText = '$toolLabel applied! (Ctrl+Z Undo)';
        });
        _scheduleCanvasTick();
      }
    } catch (e) {
      _setStatus('$toolLabel Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Frame Tool (F): Imports any photo and auto-clips it cleanly inside the selected Frame Shape layer!
  Future<void> _placePhotoIntoSelectedFrame([PsLayer? frameLayer]) async {
    final targetFrame = frameLayer ?? _selectedLayer;
    if (targetFrame == null || targetFrame.type != 'shape') {
      _setStatus('Draw or select a Frame Shape layer first (Frame Tool F).');
      return;
    }
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Place Photo Inside "${targetFrame.name}"',
      type: FileType.image,
    );
    final pth = res?.files.single.path;
    if (pth == null || !File(pth).existsSync()) return;
    final img = await _decodeFileToUiImage(pth);
    if (img == null || !mounted) return;

    _pushUndo('Place Photo in Frame');
    final fW = (targetFrame.width * targetFrame.scale).abs();
    final fH = (targetFrame.height * targetFrame.scale).abs();
    final coverScale = math.max(
      fW / math.max(1, img.width),
      fH / math.max(1, img.height),
    );
    final photoLayer = PsLayer(
      id: 'frmimg_${DateTime.now().microsecondsSinceEpoch}',
      name: '${p.basenameWithoutExtension(pth)} (In Frame)',
      type: 'image',
      clippedToBelow: true,
      x: targetFrame.x,
      y: targetFrame.y,
      width: img.width * coverScale,
      height: img.height * coverScale,
      imagePath: pth,
      originalImagePath: pth,
      decodedImage: img,
    );
    setState(() {
      final fIdx = _layers.indexOf(targetFrame);
      if (fIdx != -1) {
        _layers.insert(fIdx + 1, photoLayer);
      } else {
        _layers.add(photoLayer);
      }
      _sanitizeClippingMasks();
      _setSingleLayerSelection(photoLayer.id);
      _activeTool = PsTool.move;
      _statusText =
          'Placed photo inside "${targetFrame.name}"! Drag or resize photo freely inside the frame.';
    });
    _scheduleCanvasTick();
  }

  /// Ruler / Measure Tool (Shift+I): 1-Click Straighten active layer by measured horizon angle!
  void _straightenLayerFromMeasure() {
    if (_measureStartDoc == null || _measureEndDoc == null) {
      _setStatus('Drag along a tilted horizon line with Measure Tool (Shift+I) first.');
      return;
    }
    final delta = _measureEndDoc! - _measureStartDoc!;
    if (delta.distance < 6.0) return;
    double angleDeg = math.atan2(delta.dy, delta.dx) * 180.0 / math.pi;
    if (angleDeg > 45 && angleDeg <= 135) {
      angleDeg -= 90.0;
    } else if (angleDeg < -45 && angleDeg >= -135) {
      angleDeg += 90.0;
    } else if (angleDeg > 135) {
      angleDeg -= 180.0;
    } else if (angleDeg < -135) {
      angleDeg += 180.0;
    }
    final sel = _selectedLayer ?? _targetImageLayer;
    if (sel == null || sel.locked) {
      _setStatus('Select a layer to straighten.');
      return;
    }
    _pushUndo('Straighten Layer');
    setState(() {
      sel.rotationDeg = ((sel.rotationDeg - angleDeg + 180) % 360) - 180;
      _measureStartDoc = null;
      _measureEndDoc = null;
      _statusText =
          'Straightened "${sel.name}" by ${(-angleDeg).toStringAsFixed(1)}°!';
    });
    _scheduleCanvasTick();
  }

  /// Commits a Clone Stamp (S) or Spot Healing Brush (J) stroke onto the target image layer!
  Future<void> _commitRetouchStroke({required bool isCloneStamp}) async {
    if (_retouchLivePoints.isEmpty) return;
    final pts = List<Offset>.from(_retouchLivePoints);
    _retouchLivePoints.clear();

    final target = _targetImageLayer;
    if (target == null || target.decodedImage == null) {
      _setStatus('Open or select an Image layer first for ${isCloneStamp ? "Clone Stamp" : "Spot Healing"}.');
      return;
    }

    final srcImg = target.decodedImage!;
    final sx = srcImg.width / math.max(1.0, target.width * target.scale.abs());
    final sy = srcImg.height / math.max(1.0, target.height * target.scale.abs());

    Offset docToImgPx(Offset docPt) {
      final loc = _docToLayerLocal(target, docPt);
      final lx = target.flipH ? -loc.dx : loc.dx;
      final ly = target.flipV ? -loc.dy : loc.dy;
      return Offset(
        (lx + target.width * target.scale.abs() * 0.5) * sx,
        (ly + target.height * target.scale.abs() * 0.5) * sy,
      );
    }

    final imgPts = pts.map(docToImgPx).toList();
    final radiusImgPx = (_brushSize * 0.5) * ((sx + sy) * 0.5);

    setState(() {
      _isBusy = true;
      _busyProgress = 0.4;
      _statusText = isCloneStamp
          ? 'Applying Clone Stamp...'
          : 'Healing brushed spot...';
    });

    try {
      ui.Image updated;
      if (isCloneStamp) {
        if (_cloneSourceDocPt == null || _cloneStrokeStartDocPt == null) {
          _setStatus('Hold Alt + Click on canvas first to pick a Clone Stamp source point!');
          return;
        }
        final deltaImg = docToImgPx(_cloneStrokeStartDocPt!) - docToImgPx(_cloneSourceDocPt!);
        updated = await PsRetouchEngine.applyCloneStamp(
          sourceImage: srcImg,
          layerLocalStrokePoints: imgPts,
          layerLocalDelta: deltaImg,
          radiusImgPx: radiusImgPx,
          hardness: _brushHardness,
          opacity: _brushOpacity,
        );
      } else {
        updated = await PsRetouchEngine.applySpotHealing(
          sourceImage: srcImg,
          layerLocalStrokePoints: imgPts,
          radiusImgPx: radiusImgPx,
        );
      }

      final bd = await updated.toByteData(format: ui.ImageByteFormat.png);
      if (bd != null && mounted) {
        final outPath = p.join(
          Directory.systemTemp.path,
          'ps_${isCloneStamp ? "clone" : "heal"}_${DateTime.now().microsecondsSinceEpoch}.png',
        );
        await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
        _pushUndo(isCloneStamp ? 'Clone Stamp' : 'Spot Healing');
        setState(() {
          target.imagePath = outPath;
          target.decodedImage = updated;
          _statusText = isCloneStamp
              ? 'Clone Stamp applied! (Alt+Click to pick new source)'
              : 'Spot Healed cleanly! (Ctrl+Z Undo)';
        });
        _scheduleCanvasTick();
      }
    } catch (e) {
      _setStatus('Retouch Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Full Photoshop-Style Layer Styles (`fx`) Dialog: Outer Stroke, Color/Gradient Overlay, Inner Glow, Bevel & Emboss, Drop Shadow!
  Future<void> _showLayerStylesFxDialog([PsLayer? target]) async {
    final l = target ?? _selectedLayer;
    if (l == null || l.type == 'group' || l.type == 'adjustment') {
      _setStatus('Select an Image, Text, Shape, Paint, or Smart Object layer for fx Layer Styles.');
      return;
    }
    _pushUndo('Layer Styles (fx)');
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          void upd(VoidCallback fn) {
            setState(fn);
            setDlg(() {});
            _scheduleCanvasTick();
          }

          Widget fxCard({
            required String title,
            required bool enabled,
            required ValueChanged<bool> onToggle,
            required List<Widget> children,
          }) {
            return Container(
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _proBgCard,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: enabled ? _proAccent.withAlpha(150) : _proBorderSubtle,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: Checkbox(
                          value: enabled,
                          activeColor: _proAccent,
                          onChanged: (v) => onToggle(v == true),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: enabled ? _proText : _proTextMuted,
                        ),
                      ),
                    ],
                  ),
                  if (enabled) ...[
                    const SizedBox(height: 6),
                    ...children,
                  ],
                ],
              ),
            );
          }

          return AlertDialog(
            backgroundColor: _proBgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: _proBorder),
            ),
            titlePadding: const EdgeInsets.fromLTRB(16, 12, 10, 6),
            contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: _proAccent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text('fx',
                      style: TextStyle(
                          fontSize: 11,
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w800,
                          color: Colors.white)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Layer Styles — ${l.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w700, color: _proText),
                  ),
                ),
                TextButton(
                  onPressed: () => upd(() {
                    l.fxStrokeEnabled = false;
                    l.fxColorOverlayEnabled = false;
                    l.fxGradOverlayEnabled = false;
                    l.fxInnerGlowEnabled = false;
                    l.fxBevelEnabled = false;
                    l.dropShadowEnabled = false;
                    l.contactShadowEnabled = false;
                  }),
                  child: const Text('Clear All',
                      style: TextStyle(fontSize: 10.5, color: _proTextMuted)),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close_rounded,
                      size: 17, color: _proTextMuted),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              height: 460,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. OUTER STROKE (Instant White / Neon YouTube Cutout Outline!)
                    fxCard(
                      title: 'Outer Stroke (Cutout / Subject Outline)',
                      enabled: l.fxStrokeEnabled,
                      onToggle: (v) => upd(() => l.fxStrokeEnabled = v),
                      children: [
                        StudioColorSwatchButton(
                          label: 'Stroke Color',
                          color: l.fxStrokeColor,
                          onColorPicked: (c) => upd(() => l.fxStrokeColor = c),
                        ),
                        const SizedBox(height: 4),
                        _miniSlider('Width', l.fxStrokeWidth, 1, 45,
                            (v) => upd(() => l.fxStrokeWidth = v),
                            suffix: 'px'),
                      ],
                    ),

                    // 2. COLOR OVERLAY
                    fxCard(
                      title: 'Color Overlay',
                      enabled: l.fxColorOverlayEnabled,
                      onToggle: (v) => upd(() => l.fxColorOverlayEnabled = v),
                      children: [
                        StudioColorSwatchButton(
                          label: 'Overlay Color',
                          color: l.fxColorOverlayColor,
                          onColorPicked: (c) =>
                              upd(() => l.fxColorOverlayColor = c),
                        ),
                        const SizedBox(height: 4),
                        _miniSlider('Opacity', l.fxColorOverlayOpacity, 0.05, 1.0,
                            (v) => upd(() => l.fxColorOverlayOpacity = v),
                            suffix: '%'),
                      ],
                    ),

                    // 3. GRADIENT OVERLAY
                    fxCard(
                      title: 'Gradient Overlay',
                      enabled: l.fxGradOverlayEnabled,
                      onToggle: (v) => upd(() => l.fxGradOverlayEnabled = v),
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: StudioColorSwatchButton(
                                label: 'Color 1',
                                color: l.fxGradOverlayColor1,
                                onColorPicked: (c) =>
                                    upd(() => l.fxGradOverlayColor1 = c),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: StudioColorSwatchButton(
                                label: 'Color 2',
                                color: l.fxGradOverlayColor2,
                                onColorPicked: (c) =>
                                    upd(() => l.fxGradOverlayColor2 = c),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        _miniSlider('Angle', l.fxGradOverlayAngleDeg, 0, 360,
                            (v) => upd(() => l.fxGradOverlayAngleDeg = v),
                            suffix: '°'),
                        _miniSlider('Opacity', l.fxGradOverlayOpacity, 0.05, 1.0,
                            (v) => upd(() => l.fxGradOverlayOpacity = v),
                            suffix: '%'),
                      ],
                    ),

                    // 4. INNER GLOW
                    fxCard(
                      title: 'Inner Glow',
                      enabled: l.fxInnerGlowEnabled,
                      onToggle: (v) => upd(() => l.fxInnerGlowEnabled = v),
                      children: [
                        StudioColorSwatchButton(
                          label: 'Glow Color',
                          color: l.fxInnerGlowColor,
                          onColorPicked: (c) =>
                              upd(() => l.fxInnerGlowColor = c),
                        ),
                        const SizedBox(height: 4),
                        _miniSlider('Blur', l.fxInnerGlowBlur, 2, 60,
                            (v) => upd(() => l.fxInnerGlowBlur = v),
                            suffix: 'px'),
                        _miniSlider('Opacity', l.fxInnerGlowOpacity, 0.05, 1.0,
                            (v) => upd(() => l.fxInnerGlowOpacity = v),
                            suffix: '%'),
                      ],
                    ),

                    // 5. BEVEL & EMBOSS
                    fxCard(
                      title: 'Bevel & Emboss (3D Edge Highlight)',
                      enabled: l.fxBevelEnabled,
                      onToggle: (v) => upd(() => l.fxBevelEnabled = v),
                      children: [
                        _miniSlider('Depth', l.fxBevelDepth, 1, 24,
                            (v) => upd(() => l.fxBevelDepth = v),
                            suffix: 'px'),
                        _miniSlider('Strength', l.fxBevelOpacity, 0.1, 1.0,
                            (v) => upd(() => l.fxBevelOpacity = v),
                            suffix: '%'),
                      ],
                    ),

                    // 6. DROP SHADOW
                    fxCard(
                      title: 'Drop Shadow',
                      enabled: l.dropShadowEnabled,
                      onToggle: (v) => upd(() => l.dropShadowEnabled = v),
                      children: [
                        StudioColorSwatchButton(
                          label: 'Shadow Color',
                          color: l.dropShadowColor,
                          onColorPicked: (c) =>
                              upd(() => l.dropShadowColor = c),
                        ),
                        const SizedBox(height: 4),
                        _miniSlider('Blur', l.dropShadowBlur, 0, 80,
                            (v) => upd(() => l.dropShadowBlur = v),
                            suffix: 'px'),
                        _miniSlider('Offset X', l.dropShadowOffsetX, -80, 80,
                            (v) => upd(() => l.dropShadowOffsetX = v),
                            suffix: 'px'),
                        _miniSlider('Offset Y', l.dropShadowOffsetY, -80, 80,
                            (v) => upd(() => l.dropShadowOffsetY = v),
                            suffix: 'px'),
                        _miniSlider('Opacity', l.dropShadowOpacity, 0.05, 1.0,
                            (v) => upd(() => l.dropShadowOpacity = v),
                            suffix: '%'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                  elevation: 0,
                ),
                child: const Text('Done',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
              ),
            ],
          );
        },
      ),
    );
    if (mounted) _studioFocusNode.requestFocus();
  }

  // ===========================================================================
  // EYEDROPPER PIXEL SAMPLER
  // ===========================================================================
  Future<void> _sampleEyedropperAt(Offset docPt) async {
    try {
      const sampleW = 256;
      final sampleH = math.max(64, (sampleW * _docHeight / math.max(1, _docWidth)).round());
      final rec = ui.PictureRecorder();
      final c = Canvas(rec, Rect.fromLTWH(0, 0, sampleW.toDouble(), sampleH.toDouble()));
      c.scale(sampleW / _docWidth, sampleH / _docHeight);
      final painter = _PsDocumentPainter(
        docWidth: _docWidth,
        docHeight: _docHeight,
        layers: _layers,
        getActiveStroke: () => null,
        getActiveStrokeLayerId: () => null,
        getActiveStrokeOnMask: () => false,
        showMaskOverlay: false,
        canvasBgMode: _canvasBgMode,
        canvasBgColor1: _canvasBgColor1,
        canvasBgColor2: _canvasBgColor2,
        canvasBgBlur: _canvasBgBlur,
        showCheckerboard: false,
        colorMatrix: _buildGlobalColorMatrix(),
        vignette: _vignette,
        showBeforeOriginal: _showBeforeOriginal,
        selectedLayerId: null,
        selectionRect: null,
        marqueeIsEllipse: false,
        penNodes: const [],
        penPathClosed: false,
        penSelectedNodeIdx: null,
        getPenHoverPt: () => null,
        penHoverClosesPath: false,
        showGuides: false,
        hGuides: const [],
        vGuides: const [],
        showCropOverlay: false,
        cropTop: 0,
        cropBottom: 0,
        cropLeft: 0,
        cropRight: 0,
        gradPreviewStart: null,
        gradPreviewEnd: null,
        gradPreviewC1: _activeColor,
        gradPreviewC2: _secondaryColor,
      );
      painter.paint(c, Size(_docWidth.toDouble(), _docHeight.toDouble()));
      final pic = rec.endRecording();
      final img = await pic.toImage(sampleW, sampleH);
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      pic.dispose();
      if (bd == null) return;
      final px = (docPt.dx / _docWidth * sampleW).round().clamp(0, sampleW - 1);
      final py = (docPt.dy / _docHeight * sampleH).round().clamp(0, sampleH - 1);
      final off = (py * sampleW + px) * 4;
      final r = bd.getUint8(off);
      final g = bd.getUint8(off + 1);
      final b = bd.getUint8(off + 2);
      final picked = Color.fromARGB(255, r, g, b);
      if (mounted) {
        setState(() {
          _activeColor = picked;
          _statusText = 'Sampled Color: ${ColorUtils.toHex(picked)}';
        });
      }
    } catch (_) {}
  }

  // ===========================================================================
  // CANVAS COORDINATE MAPPING & POINTER INTERACTIONS
  // ===========================================================================
  void _fitCanvasToViewport() {
    if (_viewportSize.width < 80 || _viewportSize.height < 80) return;
    final z = math.min(
      (_viewportSize.width - 56) / math.max(1, _docWidth),
      (_viewportSize.height - 56) / math.max(1, _docHeight),
    ).clamp(0.10, 3.0);
    setState(() {
      _zoom = z;
      _panOffset = Offset.zero;
    });
  }

  Offset _screenToDoc(Offset localPos) {
    final center = Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    final rel = localPos - center - _panOffset;
    return Offset(
      (rel.dx / _zoom) + (_docWidth / 2.0),
      (rel.dy / _zoom) + (_docHeight / 2.0),
    );
  }

  /// Returns the live document-space bounding box size (width, height) for any layer
  /// (for Text layers, computes exact rendered text bounds so the 4 corners hug the text tightly!)
  Size _getEffectiveLayerBoxSize(PsLayer l) {
    if (l.type == 'text') {
      return _PsDocumentPainter.measureTextVisualSize(l);
    }
    return Size((l.width * l.scale).abs(), (l.height * l.scale).abs());
  }

  /// Transforms a document-space point into [l]'s unrotated local frame centered at (0,0)
  Offset _docToLayerLocal(PsLayer l, Offset docPt) {
    final dx = docPt.dx - l.x;
    final dy = docPt.dy - l.y;
    if (l.rotationDeg.abs() <= 0.01) return Offset(dx, dy);
    final rad = -l.rotationDeg * math.pi / 180.0;
    final cosA = math.cos(rad);
    final sinA = math.sin(rad);
    return Offset(dx * cosA - dy * sinA, dx * sinA + dy * cosA);
  }

  /// Transforms a local offset in [l]'s frame back into document coordinates
  Offset _layerLocalToDoc(PsLayer l, Offset localPt) {
    if (l.rotationDeg.abs() <= 0.01) {
      return Offset(l.x + localPt.dx, l.y + localPt.dy);
    }
    final rad = l.rotationDeg * math.pi / 180.0;
    final cosA = math.cos(rad);
    final sinA = math.sin(rad);
    return Offset(
      l.x + (localPt.dx * cosA - localPt.dy * sinA),
      l.y + (localPt.dx * sinA + localPt.dy * cosA),
    );
  }

  /// Hit-tests Perspective 4 corners (when Perspective Mode is ON) OR the 8 resize handles + top rotation knob!
  String? _hitTestTransformHandle(PsLayer l, Offset docPt) {
    if (!l.visible ||
        l.locked ||
        l.type == 'paint' ||
        l.type == 'gradient' ||
        l.type == 'group' ||
        l.type == 'adjustment') {
      return null;
    }
    final local = _docToLayerLocal(l, docPt);
    final hitR = (16.0 / _zoom).clamp(8.0, 42.0);

    // Priority: 4 independent golden Perspective / Free-Distort corners!
    if (_perspectiveEditMode && l.perspectiveCorners != null && l.perspectiveCorners!.length == 4) {
      String? bestP;
      double bestD = hitR * 1.15;
      for (int i = 0; i < 4; i++) {
        final d = (local - l.perspectiveCorners![i]).distance;
        if (d <= bestD) {
          bestD = d;
          bestP = 'p$i';
        }
      }
      if (bestP != null) return bestP;
    }

    final sz = _getEffectiveLayerBoxSize(l);
    final hw = math.max(12.0, sz.width / 2.0);
    final hh = math.max(12.0, sz.height / 2.0);
    final rotStem = (28.0 / _zoom).clamp(16.0, 64.0);

    final handles = <String, Offset>{
      'tl': Offset(-hw, -hh),
      'tr': Offset(hw, -hh),
      'bl': Offset(-hw, hh),
      'br': Offset(hw, hh),
      'mt': Offset(0, -hh),
      'mb': Offset(0, hh),
      'ml': Offset(-hw, 0),
      'mr': Offset(hw, 0),
      'rot': Offset(0, -hh - rotStem),
    };
    String? bestKey;
    double bestDist = hitR;
    for (final e in handles.entries) {
      final d = (local - e.value).distance;
      if (d <= bestDist) {
        bestDist = d;
        bestKey = e.key;
      }
    }
    return bestKey;
  }

  MouseCursor _cursorForTransformHandle(String handle) => switch (handle) {
        'tl' || 'br' => SystemMouseCursors.resizeUpLeftDownRight,
        'tr' || 'bl' => SystemMouseCursors.resizeUpRightDownLeft,
        'ml' || 'mr' => SystemMouseCursors.resizeLeftRight,
        'mt' || 'mb' => SystemMouseCursors.resizeUpDown,
        'rot' => SystemMouseCursors.grab,
        'p0' || 'p1' || 'p2' || 'p3' => SystemMouseCursors.grab,
        _ => SystemMouseCursors.move,
      };

  /// Returns the axis-aligned document-space bounding box of [l] (accounts for scale & rotation!)
  Rect _getLayerDocBoundingRect(PsLayer l) {
    final sz = _getEffectiveLayerBoxSize(l);
    final hw = sz.width * 0.5;
    final hh = sz.height * 0.5;
    if (l.rotationDeg.abs() <= 0.01) {
      return Rect.fromLTRB(l.x - hw, l.y - hh, l.x + hw, l.y + hh);
    }
    final rad = l.rotationDeg * math.pi / 180.0;
    final c = math.cos(rad).abs();
    final s = math.sin(rad).abs();
    final rotHalfW = hw * c + hh * s;
    final rotHalfH = hw * s + hh * c;
    return Rect.fromLTRB(
      l.x - rotHalfW,
      l.y - rotHalfH,
      l.x + rotHalfW,
      l.y + rotHalfH,
    );
  }

  /// Debounced micro-undo for Keyboard Arrow nudging (groups rapid arrow holds cleanly)
  void _pushDebouncedArrowUndo(String label) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastArrowUndoMs > 850) {
      _pushUndo(label);
    }
    _lastArrowUndoMs = now;
  }

  /// Nudges ALL selected unlocked layers (or unlinked mask) by (dx, dy) via Keyboard Arrow keys!
  bool _nudgeSelectedLayersByArrow(double dx, double dy) {
    final ids = <String>{..._selectedLayerIds};
    if (ids.isEmpty && _selectedLayerId != null) {
      ids.add(_selectedLayerId!);
    }
    if (ids.isEmpty) return false;

    final curSel = _selectedLayer;
    if (_editingMask &&
        curSel != null &&
        !curSel.locked &&
        curSel.hasMask &&
        !curSel.maskLinked) {
      _pushDebouncedArrowUndo('Nudge Mask');
      setState(() {
        _shiftLayerMaskStrokes(curSel, dx, dy);
        _statusText =
            'Nudged Mask of "${curSel.name}" (${dx.round() >= 0 ? "+${dx.round()}" : "${dx.round()}"}, ${dy.round() >= 0 ? "+${dy.round()}" : "${dy.round()}"} px)';
      });
      _scheduleCanvasTick();
      return true;
    }

    final targets = _layers
        .where((l) =>
            ids.contains(l.id) &&
            !l.locked &&
            l.type != 'group' &&
            l.type != 'adjustment' &&
            l.type != 'paint' &&
            l.type != 'gradient')
        .toList();
    if (targets.isEmpty) return false;

    _pushDebouncedArrowUndo(
      targets.length == 1
          ? 'Nudge "${targets.first.name}"'
          : 'Nudge ${targets.length} Layers',
    );
    setState(() {
      for (final l in targets) {
        l.x += dx;
        l.y += dy;
        if (l.hasMask && l.maskLinked) {
          _shiftLayerMaskStrokes(l, dx, dy);
        }
      }
      if (targets.length == 1) {
        final t = targets.first;
        _statusText =
            'Moved "${t.name}" → X: ${t.x.round()}, Y: ${t.y.round()} (Hold Shift+Arrow for 10px)';
      } else {
        _statusText =
            'Nudged ${targets.length} layers (${dx.round()}px, ${dy.round()}px • Shift+Arrow = 10px)';
      }
    });
    _scheduleCanvasTick();
    return true;
  }

  PsLayer? _hitTestLayer(Offset docPt) {
    for (int i = _layers.length - 1; i >= 0; i--) {
      final l = _layers[i];
      if (!l.visible || l.locked) continue;
      if (l.type == 'paint' || l.type == 'gradient' || l.type == 'group' || l.type == 'adjustment') continue;
      final sz = _getEffectiveLayerBoxSize(l);
      final local = _docToLayerLocal(l, docPt);
      final halfW = sz.width * 0.5 + (10.0 / _zoom).clamp(4.0, 22.0);
      final halfH = sz.height * 0.5 + (10.0 / _zoom).clamp(4.0, 22.0);
      if (local.dx.abs() <= halfW && local.dy.abs() <= halfH) {
        return l;
      }
    }
    return null;
  }

  void _setBrushSize(double nextSize) {
    final clamped = nextSize.clamp(1.0, 3000.0);
    setState(() {
      _brushSize = clamped;
      final txt = clamped.round().toString();
      if (_brushSizeCtrl.text != txt) {
        _brushSizeCtrl.value = TextEditingValue(
          text: txt,
          selection: TextSelection.collapsed(offset: txt.length),
        );
      }
    });
    _cursorPosNotifier.value = _cursorPosNotifier.value;
  }

  /// Resolves whether Brush/Eraser should paint the Layer Mask on [target]
  PsLayer? _resolveMaskOrPaintTarget() {
    PsLayer? target = _selectedLayer;
    if (target != null) return target;
    for (final l in _layers.reversed) {
      if (l.hasMask && !l.locked) return l;
    }
    return null;
  }

  void _startDirectBrushStroke(Offset localPos) {
    if (_activeTool != PsTool.brush && _activeTool != PsTool.eraser) return;
    _studioFocusNode.requestFocus();
    if (_showPenFlyout || _showTextFlyout) {
      setState(() {
        _showPenFlyout = false;
        _showTextFlyout = false;
      });
    }

    _PsBrushSpriteCache.prewarm(_brushHardness, onReady: _scheduleCanvasTick);
    _hoverCanvasPos = localPos;
    _cursorPosNotifier.value = localPos;
    final docPt = _screenToDoc(localPos);

    PsLayer? target = _resolveMaskOrPaintTarget();
    if (target != null && target.locked) {
      _setStatus('Layer "${target.name}" is locked.');
      return;
    }

    final shouldPaintMask = target != null &&
        target.type != 'paint' &&
        (target.hasMask || _editingMask || _activeTool == PsTool.eraser);

    if (shouldPaintMask) {
      final isReveal = _activeTool == PsTool.eraser ? false : _maskBrushReveal;
      _pushUndo(isReveal ? 'Mask Reveal Brush' : 'Mask Hide Brush');
      final needsUiSync =
          _selectedLayerId != target.id || !_editingMask || !target.hasMask;
      _selectedLayerId = target.id;
      if (!target.hasMask) {
        target.hasMask = true;
        target.maskInverted = false;
      }
      _editingMask = true;

      // Ensure previous strokes are baked into 1 single bitmap so painting is O(1) ultra-smooth!
      if (target.maskStrokes.isNotEmpty && target.cachedMaskImage == null) {
        _bakeLayerMaskCache(target);
      }

      _activeStrokeTargetsMask = true;
      _activeStrokeTargetLayerId = target.id;
      final stroke = PsStroke(
        points: [],
        color: isReveal ? Colors.white : Colors.black,
        size: _brushSize,
        opacity: _brushOpacity,
        hardness: _brushHardness,
        flow: _brushFlow,
        isReveal: isReveal,
      );
      stroke.appendSmoothPoint(docPt);
      _activeStroke = stroke;
      _isDirectBrushing = true;
      _scheduleCanvasTick();
      if (needsUiSync) setState(() {});
      return;
    }

    if (target == null || target.type != 'paint') {
      _pushUndo('Paint Brush');
      final newPaint = PsLayer(
        id: 'paint_${DateTime.now().microsecondsSinceEpoch}',
        name: 'Paint Layer ${_layers.where((l) => l.type == 'paint').length + 1}',
        type: 'paint',
        x: _docWidth / 2.0,
        y: _docHeight / 2.0,
        width: _docWidth.toDouble(),
        height: _docHeight.toDouble(),
      );
      _layers.add(newPaint);
      _setSingleLayerSelection(newPaint.id);
      _editingMask = false;
      target = newPaint;
      setState(() {});
    } else {
      _pushUndo(_activeTool == PsTool.eraser ? 'Eraser Stroke' : 'Paint Brush');
    }

    _activeStrokeTargetsMask = false;
    _activeStrokeTargetLayerId = target.id;
    final stroke = PsStroke(
      points: [],
      color: _activeColor,
      size: _brushSize,
      opacity: _brushOpacity,
      hardness: _brushHardness,
      flow: _brushFlow,
      isEraser: _activeTool == PsTool.eraser,
    );
    stroke.appendSmoothPoint(docPt);
    _activeStroke = stroke;
    _isDirectBrushing = true;
    _scheduleCanvasTick();
  }

  void _moveDirectBrushStroke(Offset localPos) {
    if (!_isDirectBrushing || _activeStroke == null) return;
    _hoverCanvasPos = localPos;
    _cursorPosNotifier.value = localPos;
    final docPt = _screenToDoc(localPos);

    if (_activeStroke!.appendSmoothPoint(docPt)) {
      // Incremental chunk bake on super-long continuous rubs (> 240 dabs) so FPS stays locked forever!
      if (_activeStrokeTargetsMask &&
          !_isBakingMask &&
          _activeStroke!.getDabs().length > 240) {
        final targetId = _activeStrokeTargetLayerId ?? _selectedLayerId;
        PsLayer? target;
        for (final l in _layers) {
          if (l.id == targetId) {
            target = l;
            break;
          }
        }
        if (target != null) {
          final lastPt = _activeStroke!.points.last;
          target.maskStrokes.add(_activeStroke!);
          final cont = PsStroke(
            points: [],
            color: _activeStroke!.color,
            size: _activeStroke!.size,
            opacity: _activeStroke!.opacity,
            hardness: _activeStroke!.hardness,
            flow: _activeStroke!.flow,
            isReveal: _activeStroke!.isReveal,
          );
          cont.appendSmoothPoint(lastPt);
          _activeStroke = cont;
          _bakeLayerMaskCache(target);
        }
      }
      _scheduleCanvasTick();
    }
  }

  void _endDirectBrushStroke() {
    if (!_isDirectBrushing) return;
    _isDirectBrushing = false;
    final finished = _activeStroke;
    final targetId = _activeStrokeTargetLayerId ?? _selectedLayerId;
    final onMask = _activeStrokeTargetsMask;
    _activeStroke = null;
    _activeStrokeTargetLayerId = null;

    if (finished != null && targetId != null) {
      PsLayer? target;
      for (final l in _layers) {
        if (l.id == targetId) {
          target = l;
          break;
        }
      }
      if (target != null) {
        if (onMask) {
          target.maskStrokes.add(finished);
          _bakeLayerMaskCache(target);
        } else {
          target.paintStrokes.add(finished);
        }
      }
    }
    _scheduleCanvasTick();
    if (mounted) setState(() {});
  }

  void _onCanvasPanStart(DragStartDetails d) {
    if (_isDraggingSplitDivider) return;
    if (_activeTool != PsTool.text) {
      _studioFocusNode.requestFocus();
    }
    _hoverCanvasPos = d.localPosition;
    _cursorPosNotifier.value = d.localPosition;
    final docPt = _screenToDoc(d.localPosition);

    if (_activeTool == PsTool.hand) {
      _handDragStartScreen = d.localPosition;
      _handPanStart = _panOffset;
      setState(() => _isHandDragging = true);
      return;
    }

    if (_activeTool == PsTool.zoom) {
      return;
    }

    if (_activeTool == PsTool.eyedropper) {
      _sampleEyedropperAt(docPt);
      return;
    }

    if (_activeTool == PsTool.magicWand) {
      _runMagicWandAt(docPt);
      return;
    }

    if (_activeTool == PsTool.cloneStamp) {
      if (HardwareKeyboard.instance.isAltPressed) {
        setState(() {
          _cloneSourceDocPt = docPt;
          _statusText =
              'Clone Stamp Source set at (${docPt.dx.round()}, ${docPt.dy.round()}) — now paint to clone!';
        });
        _scheduleCanvasTick();
        return;
      }
      if (_cloneSourceDocPt == null) {
        _setStatus('Hold Alt + Click on canvas first to sample a Clone Stamp source point!');
        return;
      }
      _cloneStrokeStartDocPt = docPt;
      _retouchLivePoints
        ..clear()
        ..add(docPt);
      _scheduleCanvasTick();
      return;
    }

    if (_activeTool == PsTool.spotHealing || _isExtraPixelBrushTool) {
      _retouchLivePoints
        ..clear()
        ..add(docPt);
      _scheduleCanvasTick();
      return;
    }

    if (_activeTool == PsTool.paintBucket) {
      _runPaintBucketAt(docPt);
      return;
    }

    if (_activeTool == PsTool.lasso) {
      setState(() {
        _lassoPoints
          ..clear()
          ..add(docPt);
        _lassoClosed = false;
      });
      _scheduleCanvasTick();
      return;
    }

    if (_activeTool == PsTool.measure) {
      setState(() {
        _measureStartDoc = docPt;
        _measureEndDoc = docPt;
      });
      _scheduleCanvasTick();
      return;
    }

    if (_activeTool == PsTool.frame) {
      _pushUndo('Add Clipping Frame');
      final frm = PsLayer(
        id: 'frm_${DateTime.now().microsecondsSinceEpoch}',
        name: 'Frame (${PsCustomShapesLibrary.displayName(_frameShapeKind)})',
        type: 'shape',
        x: docPt.dx,
        y: docPt.dy,
        width: 16,
        height: 16,
        shapeKind: _frameShapeKind,
        fillColor: const Color(0xFF2D3036),
        hasFill: true,
        strokeColor: _proAccentLight,
        strokeWidth: 4.0,
        cornerRadius: _frameShapeKind == 'rounded' ? 28.0 : 0.0,
      );
      setState(() {
        _layers.add(frm);
        _setSingleLayerSelection(frm.id);
        _editingMask = false;
        _creatingShapeLayer = frm;
        _shapeDragOrigin = docPt;
        _isDraggingShapeCreate = true;
      });
      return;
    }

    if (_showPenFlyout || _showTextFlyout || _showShapeFlyout) {
      setState(() {
        _showPenFlyout = false;
        _showTextFlyout = false;
        _showShapeFlyout = false;
      });
    }

    // Grab existing Guide line with Move Tool (V)
    if (_activeTool == PsTool.move && _showGuides && !_lockGuides) {
      final gThresh = (10.0 / _zoom).clamp(4.0, 24.0);
      for (int i = 0; i < _hGuides.length; i++) {
        if ((docPt.dy - _hGuides[i]).abs() <= gThresh) {
          setState(() => _draggingGuide = (isHorizontal: true, index: i));
          return;
        }
      }
      for (int i = 0; i < _vGuides.length; i++) {
        if ((docPt.dx - _vGuides[i]).abs() <= gThresh) {
          setState(() => _draggingGuide = (isHorizontal: false, index: i));
          return;
        }
      }
    }

    // PEN TOOL (P) & CURVATURE PEN TOOL (Shift+P) PAN INTERACTIONS
    if (_activeTool == PsTool.pen || _activeTool == PsTool.curvature) {
      final hitR = (16.0 / _zoom).clamp(8.0, 36.0);

      int hitNode = -1;
      for (int i = 0; i < _penNodes.length; i++) {
        if ((_penNodes[i].pos - docPt).distance <= hitR) {
          hitNode = i;
          break;
        }
      }

      if (hitNode == 0 && _penNodes.length >= 3 && !_penPathClosed) {
        setState(() {
          _penPathClosed = true;
          _penHoverClosesPath = false;
          _penSelectedNodeIdx = 0;
          _penDraggingNodeIdx = _activeTool == PsTool.curvature ? 0 : null;
          _statusText =
              'Shape Closed! Click "Create Shape" or "Mask Subject" — or drag points/edges to refine curve!';
        });
        return;
      }

      if (hitNode != -1) {
        setState(() {
          _penSelectedNodeIdx = hitNode;
          _penDraggingNodeIdx = hitNode;
          _penDraggingNewHandle = false;
        });
        return;
      }

      // CURVATURE TOOL: drag ANY segment to insert a new smooth curve point & bend live!
      if (_activeTool == PsTool.curvature && _penNodes.length >= 2) {
        final segHit = PsPenPathHelper.hitTestSegment(
          _penNodes,
          docPt,
          closed: _penPathClosed,
        );
        if (segHit != null && segHit.distance <= (18.0 / _zoom).clamp(8.0, 36.0)) {
          final insertIdx = segHit.insertAfterIndex + 1;
          setState(() {
            _penNodes.insert(
              insertIdx,
              PsPenNode(pos: docPt, isSmooth: true),
            );
            _penSelectedNodeIdx = insertIdx;
            _penDraggingNodeIdx = insertIdx;
            _penDraggingNewHandle = false;
            _statusText =
                'Curvature Tool: Bending curve (${_penNodes.length} pts) — drag to sculpt!';
          });
          return;
        }
      }

      // CLASSIC PEN TOOL: click & drag pulls out symmetric Bezier handles
      if (_activeTool == PsTool.pen && !_penPathClosed) {
        final node = PsPenNode(pos: docPt, isSmooth: false);
        setState(() {
          _penNodes.add(node);
          _penSelectedNodeIdx = _penNodes.length - 1;
          _penDraggingNodeIdx = _penNodes.length - 1;
          _penDraggingNewHandle = true;
          _statusText =
              'Pen Tool (${_penNodes.length} pts): Drag for Bezier curve • Click starting green anchor to close!';
        });
        return;
      }

      // CURVATURE TOOL on open canvas: add smooth anchor & drag live
      if (_activeTool == PsTool.curvature && !_penPathClosed) {
        final node = PsPenNode(pos: docPt, isSmooth: true);
        setState(() {
          _penNodes.add(node);
          _penSelectedNodeIdx = _penNodes.length - 1;
          _penDraggingNodeIdx = _penNodes.length - 1;
          _penDraggingNewHandle = false;
          _statusText =
              'Curvature Tool (${_penNodes.length} pts): Click starting green anchor to close shape!';
        });
        return;
      }
      return;
    }

    // PHOTOSHOP FREE-TRANSFORM HANDLE DRAG (Works in Move V, Text T & Vertical Text Shift+T!)
    if (_activeTool == PsTool.move ||
        _activeTool == PsTool.text ||
        _activeTool == PsTool.verticalText) {
      final sel = _selectedLayer;
      if (sel != null) {
        final handle = _hitTestTransformHandle(sel, docPt);
        if (handle != null) {
          _pushUndo(handle == 'rot' ? 'Rotate Layer' : 'Resize Layer');
          final effSz = _getEffectiveLayerBoxSize(sel);
          final hw = math.max(12.0, effSz.width / 2.0);
          final hh = math.max(12.0, effSz.height / 2.0);
          final anchorLocal = switch (handle) {
            'tl' => Offset(hw, hh),
            'tr' => Offset(-hw, hh),
            'bl' => Offset(hw, -hh),
            'br' => Offset(-hw, -hh),
            'ml' => Offset(hw, 0),
            'mr' => Offset(-hw, 0),
            'mt' => Offset(0, hh),
            'mb' => Offset(0, -hh),
            _ => Offset.zero,
          };
          _activeTransformHandle = handle;
          _tfOrigX = sel.x;
          _tfOrigY = sel.y;
          _tfOrigW = effSz.width;
          _tfOrigH = effSz.height;
          _tfOrigScale = sel.scale;
          _tfOrigFontSize = sel.fontSize;
          _tfOrigRotDeg = sel.rotationDeg;
          _tfAnchorDoc = _layerLocalToDoc(sel, anchorLocal);
          _tfStartDist = math.max(12.0, (docPt - _tfAnchorDoc).distance);
          _tfStartAngleRad = math.atan2(docPt.dy - sel.y, docPt.dx - sel.x);
          _dragStartDoc = docPt;
          setState(() {});
          return;
        }
      }
    }

    // TEXT TOOL DRAG ON CANVAS: Selects the text layer & opens On-Canvas Inline Editor with all text highlighted!
    if (_activeTool == PsTool.text || _activeTool == PsTool.verticalText) {
      final hit = _hitTestLayer(docPt);
      if (hit != null && hit.type == 'text') {
        _openInlineCanvasTextEditor(hit, selectAll: true);
      } else if (_inlineEditingTextLayerId != null) {
        _commitInlineCanvasTextEditor(restoreCanvasFocus: false);
      }
      return;
    }

    if (_activeTool == PsTool.move) {
      // If user explicitly selected an UNLINKED Mask thumbnail and drags -> move ONLY the mask!
      final curSel = _selectedLayer;
      if (_editingMask &&
          curSel != null &&
          !curSel.locked &&
          curSel.hasMask &&
          !curSel.maskLinked) {
        _pushUndo('Move Layer Mask');
        _draggingMaskOnly = true;
        _dragStartDoc = docPt;
        _dragLastDocX = docPt.dx;
        _dragLastDocY = docPt.dy;
        return;
      }

      _draggingMaskOnly = false;
      _multiDragOrigPositions.clear();

      final isCtrl = HardwareKeyboard.instance.isControlPressed ||
          HardwareKeyboard.instance.isMetaPressed;
      final isShift = HardwareKeyboard.instance.isShiftPressed;
      final startedOutsideDoc = docPt.dx < 0 ||
          docPt.dx > _docWidth ||
          docPt.dy < 0 ||
          docPt.dy > _docHeight;

      // Start Photoshop Rubber-Band Drag-Select if:
      // 1) Drag starts outside canvas pasteboard, OR
      // 2) Holding Ctrl (forces drag-select even over an unlocked background), OR
      // 3) Drag starts on empty space / locked background layer!
      final hit = (startedOutsideDoc || isCtrl) ? null : _hitTestLayer(docPt);

      if (hit != null && !hit.locked && hit.type != 'group') {
        final alreadyInMulti =
            _selectedLayerIds.contains(hit.id) && _selectedLayerIds.length > 1;
        final keepMaskFocus = _editingMask && hit.id == curSel?.id && hit.hasMask;

        setState(() {
          if (isShift) {
            if (_selectedLayerIds.isEmpty && _selectedLayerId != null) {
              _selectedLayerIds.add(_selectedLayerId!);
            }
            _selectedLayerIds.add(hit.id);
            _selectedLayerId = hit.id;
            _editingMask = false;
          } else if (alreadyInMulti) {
            _selectedLayerId = hit.id;
            _editingMask = false;
          } else {
            _setSingleLayerSelection(hit.id);
            _editingMask = keepMaskFocus;
          }
          if (hit.type == 'text') _textEditCtrl.text = hit.text;
        });

        final moveIds = <String>{..._selectedLayerIds};
        if (moveIds.isEmpty) moveIds.add(hit.id);
        for (final l in _layers) {
          if (moveIds.contains(l.id) &&
              !l.locked &&
              l.type != 'group' &&
              l.type != 'adjustment' &&
              l.type != 'paint' &&
              l.type != 'gradient') {
            _multiDragOrigPositions[l.id] = Offset(l.x, l.y);
          }
        }
        _pushUndo(_multiDragOrigPositions.length > 1
            ? 'Move ${_multiDragOrigPositions.length} Layers'
            : 'Move ${hit.name}');
        _dragStartDoc = docPt;
        _dragLayerOrigX = hit.x;
        _dragLayerOrigY = hit.y;
        _dragLastDocX = hit.x;
        _dragLastDocY = hit.y;
      } else {
        setState(() {
          _moveRubberBandStartScreen = d.localPosition;
          _moveRubberBandEndScreen = d.localPosition;
          if (!isShift) {
            _selectedLayerId = null;
            _selectedLayerIds.clear();
            _layerSelectionAnchorId = null;
            _editingMask = false;
            _perspectiveEditMode = false;
            _inlineEditingTextLayerId = null;
          }
        });
        _scheduleCanvasTick();
      }
      return;
    }

    if (_activeTool == PsTool.marquee) {
      setState(() {
        _marqueeAnchor = docPt;
        _selectionRect = Rect.fromPoints(docPt, docPt);
      });
      return;
    }

    if (_activeTool == PsTool.gradient) {
      setState(() {
        _gradDragStart = docPt;
        _gradDragEnd = docPt;
      });
      return;
    }

    if (_activeTool == PsTool.shape) {
      _pushUndo();
      final shp = PsLayer(
        id: 'shp_${DateTime.now().microsecondsSinceEpoch}',
        name: PsCustomShapesLibrary.displayName(_newShapeKind),
        type: 'shape',
        x: docPt.dx,
        y: docPt.dy,
        width: 12,
        height: 12,
        shapeKind: _newShapeKind,
        fillColor: _activeColor,
        hasFill: _newShapeHasFill,
        strokeColor: _secondaryColor,
        strokeWidth: _newShapeStrokeWidth,
        cornerRadius: _newShapeCornerRadius,
      );
      setState(() {
        _layers.add(shp);
        _setSingleLayerSelection(shp.id);
        _editingMask = false;
        _creatingShapeLayer = shp;
        _shapeDragOrigin = docPt;
        _isDraggingShapeCreate = true;
      });
      return;
    }

    // Brush & Eraser strokes are handled directly via zero-lag Listener (onPointerDown/Move/Up)
    // so there is ZERO GestureArena drag-slop delay and 60-120 FPS smooth trackpad/mouse painting!
    if (_activeTool == PsTool.brush || _activeTool == PsTool.eraser) {
      return;
    }
  }

  void _onCanvasPanUpdate(DragUpdateDetails d) {
    if (_isDirectBrushing || _isDraggingSplitDivider) return;
    _hoverCanvasPos = d.localPosition;
    _cursorPosNotifier.value = d.localPosition;
    final docPt = _screenToDoc(d.localPosition);

    if (_activeTool == PsTool.hand && _handDragStartScreen != null) {
      setState(() {
        _panOffset = _handPanStart + (d.localPosition - _handDragStartScreen!);
      });
      return;
    }

    if (_draggingGuide != null) {
      final g = _draggingGuide!;
      setState(() {
        if (g.isHorizontal && g.index < _hGuides.length) {
          _hGuides[g.index] = docPt.dy;
          _statusText = 'Horizontal Guide: ${docPt.dy.round()}px (drag off-canvas to remove)';
        } else if (!g.isHorizontal && g.index < _vGuides.length) {
          _vGuides[g.index] = docPt.dx;
          _statusText = 'Vertical Guide: ${docPt.dx.round()}px (drag off-canvas to remove)';
        }
      });
      return;
    }

    if ((_activeTool == PsTool.pen || _activeTool == PsTool.curvature) &&
        _penDraggingNodeIdx != null &&
        _penDraggingNodeIdx! < _penNodes.length) {
      final idx = _penDraggingNodeIdx!;
      setState(() {
        final node = _penNodes[idx];
        if (_penDraggingNewHandle) {
          final delta = docPt - node.pos;
          if (delta.distance > 4.0) {
            node.handleOut = delta;
            node.handleIn = -delta;
            node.isSmooth = true;
          }
        } else {
          node.pos = docPt;
        }
      });
      return;
    }

    // LIVE CLONE STAMP / SPOT HEALING / BLUR / DODGE / BURN / SPONGE / SMUDGE STROKE TRACKING
    if ((_activeTool == PsTool.cloneStamp ||
            _activeTool == PsTool.spotHealing ||
            _isExtraPixelBrushTool) &&
        _retouchLivePoints.isNotEmpty) {
      if ((_retouchLivePoints.last - docPt).distance >= 2.0) {
        _retouchLivePoints.add(docPt);
        _scheduleCanvasTick();
      }
      return;
    }

    if (_activeTool == PsTool.lasso && _lassoPoints.isNotEmpty && !_lassoClosed) {
      if ((_lassoPoints.last - docPt).distance >= 3.0) {
        _lassoPoints.add(docPt);
        _scheduleCanvasTick();
      }
      return;
    }

    if (_activeTool == PsTool.measure && _measureStartDoc != null) {
      final delta = docPt - _measureStartDoc!;
      final dist = delta.distance;
      final ang = math.atan2(delta.dy, delta.dx) * 180.0 / math.pi;
      setState(() {
        _measureEndDoc = docPt;
        _statusText =
            'Measure: ${dist.toStringAsFixed(1)} px  |  ΔX: ${delta.dx.round()}  ΔY: ${delta.dy.round()}  |  Angle: ${ang.toStringAsFixed(1)}°';
      });
      _scheduleCanvasTick();
      return;
    }

    // LIVE FREE-TRANSFORM RESIZE / ROTATE / PERSPECTIVE CORNER WARP!
    if (_activeTransformHandle != null) {
      final sel = _selectedLayer;
      if (sel != null && !sel.locked) {
        final h = _activeTransformHandle!;
        if ((h == 'p0' || h == 'p1' || h == 'p2' || h == 'p3') &&
            sel.perspectiveCorners != null &&
            sel.perspectiveCorners!.length == 4) {
          final pIdx = int.parse(h.substring(1));
          final localPt = _docToLayerLocal(sel, docPt);
          setState(() {
            sel.perspectiveCorners![pIdx] = localPt;
            _statusText =
                'Perspective Corner #${pIdx + 1}: (${localPt.dx.round()}, ${localPt.dy.round()})';
          });
          _scheduleCanvasTick();
          return;
        }
        if (h == 'rot') {
          final curAngle = math.atan2(docPt.dy - sel.y, docPt.dx - sel.x);
          double nextDeg =
              _tfOrigRotDeg + (curAngle - _tfStartAngleRad) * 180.0 / math.pi;
          if (HardwareKeyboard.instance.isShiftPressed) {
            nextDeg = (nextDeg / 15.0).round() * 15.0;
          }
          setState(() {
            sel.rotationDeg = ((nextDeg + 180) % 360) - 180;
            _statusText =
                'Rotate "${sel.name}": ${sel.rotationDeg.round()}° (Hold Shift for 15° snap)';
          });
          _scheduleCanvasTick();
          return;
        }

        // Corner Proportional Resize (Anchors opposite corner just like Photoshop!)
        if (h == 'tl' || h == 'tr' || h == 'bl' || h == 'br') {
          final curDist = math.max(12.0, (docPt - _tfAnchorDoc).distance);
          final ratio = (curDist / _tfStartDist).clamp(0.08, 8.0);
          setState(() {
            if (sel.type == 'text') {
              final nextFs = (_tfOrigFontSize * ratio).clamp(8.0, 4000.0);
              final effRatio = nextFs / math.max(1.0, _tfOrigFontSize);
              sel.fontSize = nextFs;
              final sc = sel.scale.abs().clamp(0.05, 10.0);
              sel.width = ((_tfOrigW / sc) * effRatio).clamp(80.0, _docWidth * 2.0);
              sel.x = _tfAnchorDoc.dx + (_tfOrigX - _tfAnchorDoc.dx) * effRatio;
              sel.y = _tfAnchorDoc.dy + (_tfOrigY - _tfAnchorDoc.dy) * effRatio;
              _statusText =
                  'Resize Text "${sel.name}": ${sel.fontSize.round()}pt';
            } else {
              final nextSc = (_tfOrigScale * ratio).clamp(0.05, 8.0);
              final effRatio = nextSc / math.max(0.01, _tfOrigScale);
              sel.scale = nextSc;
              sel.x = _tfAnchorDoc.dx + (_tfOrigX - _tfAnchorDoc.dx) * effRatio;
              sel.y = _tfAnchorDoc.dy + (_tfOrigY - _tfAnchorDoc.dy) * effRatio;
              _statusText =
                  'Resize "${sel.name}": ${(sel.width * sel.scale).round()}×${(sel.height * sel.scale).round()}px (${(sel.scale * 100).round()}%)';
            }
          });
          _scheduleCanvasTick();
          return;
        }

        // Left / Right Side Handle (Adjusts Text Wrap Width OR Layer Width!)
        if (h == 'ml' || h == 'mr') {
          final sign = (h == 'mr') ? 1.0 : -1.0;
          final localPt = _docToLayerLocal(sel, docPt);
          final origHalfW = _tfOrigW / 2.0;
          final anchorLocalX = -sign * origHalfW;
          final newW = ((localPt.dx - anchorLocalX) * sign).clamp(80.0, _docWidth * 2.2);
          final shiftLocal = Offset((newW - _tfOrigW) * 0.5 * sign, 0);
          final rad = sel.rotationDeg * math.pi / 180.0;
          final cosA = math.cos(rad);
          final sinA = math.sin(rad);
          setState(() {
            if (sel.type == 'text') {
              sel.width = (newW / math.max(0.05, sel.scale.abs())).clamp(80.0, _docWidth * 2.4);
            } else {
              sel.width = (newW / math.max(0.05, sel.scale)).clamp(20.0, 6000.0);
            }
            sel.x = _tfOrigX + (shiftLocal.dx * cosA - shiftLocal.dy * sinA);
            sel.y = _tfOrigY + (shiftLocal.dx * sinA + shiftLocal.dy * cosA);
            _statusText = 'Width "${sel.name}": ${newW.round()}px';
          });
          _scheduleCanvasTick();
          return;
        }

        // Top / Bottom Side Handle (Adjusts Text FontSize OR Layer Height!)
        if (h == 'mt' || h == 'mb') {
          final sign = (h == 'mb') ? 1.0 : -1.0;
          final localPt = _docToLayerLocal(sel, docPt);
          final origHalfH = _tfOrigH / 2.0;
          final anchorLocalY = -sign * origHalfH;
          final newH = ((localPt.dy - anchorLocalY) * sign).clamp(24.0, _docHeight * 2.2);
          final ratio = (newH / math.max(12.0, _tfOrigH)).clamp(0.10, 8.0);
          setState(() {
            if (sel.type == 'text') {
              sel.fontSize = (_tfOrigFontSize * ratio).clamp(8.0, 4000.0);
              _statusText = 'Text Size "${sel.name}": ${sel.fontSize.round()}pt';
            } else {
              sel.height = (newH / math.max(0.05, sel.scale)).clamp(20.0, 6000.0);
              final shiftLocal = Offset(0, (newH - _tfOrigH) * 0.5 * sign);
              final rad = sel.rotationDeg * math.pi / 180.0;
              sel.x = _tfOrigX - shiftLocal.dy * math.sin(rad);
              sel.y = _tfOrigY + shiftLocal.dy * math.cos(rad);
              _statusText = 'Height "${sel.name}": ${newH.round()}px';
            }
          });
          _scheduleCanvasTick();
          return;
        }
      }
      return;
    }

    if (_activeTool == PsTool.move && _moveRubberBandStartScreen != null) {
      final docA = _screenToDoc(_moveRubberBandStartScreen!);
      final docB = docPt;
      final dragDocRect = Rect.fromPoints(docA, docB);
      final hitIds = <String>{};
      PsLayer? topHit;
      if ((d.localPosition - _moveRubberBandStartScreen!).distance >= 4.0) {
        for (final l in _layers) {
          if (!l.visible || l.locked) continue;
          if (l.type == 'group' ||
              l.type == 'adjustment' ||
              l.type == 'paint' ||
              l.type == 'gradient') {
            continue;
          }
          if (_getLayerDocBoundingRect(l).overlaps(dragDocRect)) {
            hitIds.add(l.id);
            topHit = l;
          }
        }
      }
      setState(() {
        _moveRubberBandEndScreen = d.localPosition;
        if (!HardwareKeyboard.instance.isShiftPressed) {
          _selectedLayerIds
            ..clear()
            ..addAll(hitIds);
        } else {
          _selectedLayerIds.addAll(hitIds);
        }
        _selectedLayerId = topHit?.id ??
            (_selectedLayerIds.isNotEmpty ? _selectedLayerIds.last : null);
        _statusText = _selectedLayerIds.isEmpty
            ? 'Drag box across unlocked layers to select them...'
            : 'Selecting ${_selectedLayerIds.length} layer(s) — release to move or nudge with Arrow keys';
      });
      _scheduleCanvasTick();
      return;
    }

    if (_activeTool == PsTool.move && _dragStartDoc != null) {
      final sel = _selectedLayer;
      if (sel != null && !sel.locked && sel.type != 'group') {
        if (_draggingMaskOnly && sel.hasMask) {
          final stepDx = docPt.dx - _dragLastDocX;
          final stepDy = docPt.dy - _dragLastDocY;
          _dragLastDocX = docPt.dx;
          _dragLastDocY = docPt.dy;
          _shiftLayerMaskStrokes(sel, stepDx, stepDy);
          _scheduleCanvasTick();
          return;
        }
        final delta = docPt - _dragStartDoc!;
        final snapped = _snapLayerPositionToGuides(
          sel,
          _dragLayerOrigX + delta.dx,
          _dragLayerOrigY + delta.dy,
        );
        final moveDx = snapped.dx - _dragLastDocX;
        final moveDy = snapped.dy - _dragLastDocY;
        _dragLastDocX = snapped.dx;
        _dragLastDocY = snapped.dy;
        setState(() {
          if (_multiDragOrigPositions.length > 1) {
            for (final l in _layers) {
              if (_multiDragOrigPositions.containsKey(l.id)) {
                l.x += moveDx;
                l.y += moveDy;
                if (l.hasMask && l.maskLinked) {
                  _shiftLayerMaskStrokes(l, moveDx, moveDy);
                }
              }
            }
          } else {
            sel.x = snapped.dx;
            sel.y = snapped.dy;
            if (sel.hasMask && sel.maskLinked) {
              _shiftLayerMaskStrokes(sel, moveDx, moveDy);
            }
          }
        });
        _scheduleCanvasTick();
      }
      return;
    }

    if (_activeTool == PsTool.marquee && _marqueeAnchor != null) {
      setState(() {
        _selectionRect = Rect.fromPoints(_marqueeAnchor!, docPt);
      });
      return;
    }

    if (_activeTool == PsTool.gradient && _gradDragStart != null) {
      setState(() => _gradDragEnd = docPt);
      return;
    }

    if (_isDraggingShapeCreate &&
        _creatingShapeLayer != null &&
        _shapeDragOrigin != null) {
      final r = Rect.fromPoints(_shapeDragOrigin!, docPt);
      setState(() {
        _creatingShapeLayer!
          ..x = r.center.dx
          ..y = r.center.dy
          ..width = math.max(12.0, r.width)
          ..height = math.max(12.0, r.height);
      });
      return;
    }

    if (_activeStroke != null) {
      setState(() {
        _activeStroke!.points.add(docPt);
      });
    }
  }

  void _onCanvasPanEnd(DragEndDetails d) {
    if (_isDirectBrushing || _isDraggingSplitDivider) return;
    if (_isHandDragging) setState(() => _isHandDragging = false);
    if (_smartSnapX.isNotEmpty || _smartSnapY.isNotEmpty) {
      _smartSnapX.clear();
      _smartSnapY.clear();
      _scheduleCanvasTick();
    }
    if ((_activeTool == PsTool.cloneStamp || _activeTool == PsTool.spotHealing) &&
        _retouchLivePoints.isNotEmpty) {
      _commitRetouchStroke(isCloneStamp: _activeTool == PsTool.cloneStamp);
      return;
    }
    if (_isExtraPixelBrushTool && _retouchLivePoints.isNotEmpty) {
      _commitExtraPixelBrushStroke();
      return;
    }
    if (_activeTool == PsTool.lasso && _lassoPoints.length >= 3 && !_lassoClosed) {
      setState(() {
        _lassoClosed = true;
        _statusText =
            'Lasso Closed (${_lassoPoints.length} pts) — Click Keep Inside, Cut Out, or To Shape!';
      });
      _scheduleCanvasTick();
      return;
    }
    if (_activeTransformHandle != null) {
      setState(() => _activeTransformHandle = null);
    }
    if (_moveRubberBandStartScreen != null) {
      final count = _selectedLayerIds.length;
      setState(() {
        _moveRubberBandStartScreen = null;
        _moveRubberBandEndScreen = null;
        if (count == 0) {
          _selectedLayerId = null;
          _statusText = 'Deselected layers.';
        } else if (count == 1) {
          final only = _selectedLayer;
          if (only != null && only.type == 'text') _textEditCtrl.text = only.text;
          _statusText =
              'Selected "${only?.name ?? "Layer"}" — Drag or use Arrow keys (↑↓←→) to move!';
        } else {
          _statusText =
              'Selected $count layers — Drag any selected layer or press Arrow keys (↑↓←→) to move all together!';
        }
      });
      _scheduleCanvasTick();
    }
    if (_dragStartDoc != null) {
      for (final l in _layers) {
        if ((l.id == _selectedLayerId ||
                _multiDragOrigPositions.containsKey(l.id)) &&
            l.hasMask &&
            l.cachedMaskImage == null) {
          _bakeLayerMaskCache(l);
        }
      }
    }
    _multiDragOrigPositions.clear();
    _draggingMaskOnly = false;
    _handDragStartScreen = null;
    _dragStartDoc = null;

    if (_draggingGuide != null) {
      final g = _draggingGuide!;
      setState(() {
        if (g.isHorizontal && g.index < _hGuides.length) {
          final v = _hGuides[g.index];
          if (v < -15 || v > _docHeight + 15) {
            _hGuides.removeAt(g.index);
            _statusText = 'Removed Horizontal Guide.';
          }
        } else if (!g.isHorizontal && g.index < _vGuides.length) {
          final v = _vGuides[g.index];
          if (v < -15 || v > _docWidth + 15) {
            _vGuides.removeAt(g.index);
            _statusText = 'Removed Vertical Guide.';
          }
        }
        _draggingGuide = null;
      });
      return;
    }

    if (_penDraggingNodeIdx != null) {
      setState(() {
        _penDraggingNodeIdx = null;
        _penDraggingNewHandle = false;
      });
      return;
    }

    if (_activeTool == PsTool.gradient &&
        _gradDragStart != null &&
        _gradDragEnd != null) {
      final dist = (_gradDragEnd! - _gradDragStart!).distance;
      if (dist > 12) {
        final sf = Offset(
          (_gradDragStart!.dx / _docWidth).clamp(-0.5, 1.5),
          (_gradDragStart!.dy / _docHeight).clamp(-0.5, 1.5),
        );
        final ef = Offset(
          (_gradDragEnd!.dx / _docWidth).clamp(-0.5, 1.5),
          (_gradDragEnd!.dy / _docHeight).clamp(-0.5, 1.5),
        );
        final sel = _selectedLayer;
        if (sel != null && sel.type == 'gradient' && !sel.locked) {
          _pushUndo();
          setState(() {
            sel.gradStartFrac = sf;
            sel.gradEndFrac = ef;
            sel.gradColor1 = _activeColor;
            sel.gradColor2 = _secondaryColor;
          });
        } else {
          _addGradientLayer(startFrac: sf, endFrac: ef);
        }
      }
      setState(() {
        _gradDragStart = null;
        _gradDragEnd = null;
      });
      return;
    }

    if (_isDraggingShapeCreate) {
      _isDraggingShapeCreate = false;
      _creatingShapeLayer = null;
      _shapeDragOrigin = null;
      return;
    }

    if (_activeStroke != null) {
      final sel = _selectedLayer;
      if (sel != null) {
        final isMaskStroke =
            _editingMask || (_activeTool == PsTool.eraser && sel.type != 'paint');
        setState(() {
          if (isMaskStroke) {
            sel.maskStrokes.add(_activeStroke!);
          } else {
            sel.paintStrokes.add(_activeStroke!);
          }
          _activeStroke = null;
        });
      } else {
        setState(() => _activeStroke = null);
      }
    }
  }

  /// Zooms in or out smoothly anchored around a clicked screen position on the canvas
  void _zoomAtScreenPoint(Offset localPos, {required bool zoomOut}) {
    final oldZoom = _zoom;
    final newZoom = (zoomOut ? oldZoom / 1.28 : oldZoom * 1.28).clamp(0.10, 8.0);
    if ((newZoom - oldZoom).abs() < 0.0001) return;
    final center = Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    final rel = localPos - center - _panOffset;
    final scaleRatio = newZoom / oldZoom;
    final nextPan = _panOffset + rel * (1.0 - scaleRatio);
    setState(() {
      _zoom = newZoom;
      _panOffset = nextPan;
      _statusText =
          'Zoom ${zoomOut ? "Out" : "In"}: ${(_zoom * 100).round()}% (Click = In • Shift+Click = Out)';
    });
  }

  /// Photoshop-style Foreground / Background Color Picker Dialog with 2D Spectrum Rectangle,
  /// Hue bar, Hex (#RRGGBB) input, RGB sliders, and Quick Swatches!
  Future<void> _showPsColorPickerDialog({
    required String title,
    required Color initialColor,
    required ValueChanged<Color> onPicked,
  }) async {
    HSVColor hsv = HSVColor.fromColor(initialColor);
    Color current = initialColor;
    final hexCtrl = TextEditingController(
      text: ColorUtils.toHex(initialColor).toUpperCase(),
    );
    final rCtrl = TextEditingController(text: '${initialColor.red}');
    final gCtrl = TextEditingController(text: '${initialColor.green}');
    final bCtrl = TextEditingController(text: '${initialColor.blue}');

    void syncFields(Color c) {
      hexCtrl.text = ColorUtils.toHex(c).toUpperCase();
      rCtrl.text = '${c.red}';
      gCtrl.text = '${c.green}';
      bCtrl.text = '${c.blue}';
    }

    const swatches = <Color>[
      Color(0xFF000000),
      Color(0xFFFFFFFF),
      Color(0xFFEF4444),
      Color(0xFFF97316),
      Color(0xFFFACC15),
      Color(0xFF22C55E),
      Color(0xFF06B6D4),
      Color(0xFF3B82F6),
      Color(0xFF8B5CF6),
      Color(0xFFEC4899),
      Color(0xFF64748B),
      Color(0xFF1E293B),
    ];

    final chosen = await showDialog<Color?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final th = StudioTheme.current;
          void updateFromHsv(HSVColor next) {
            setDlg(() {
              hsv = next;
              current = hsv.toColor();
              syncFields(current);
            });
          }

          void updateFromRgbFields() {
            final r = (int.tryParse(rCtrl.text.trim()) ?? current.red).clamp(0, 255);
            final g = (int.tryParse(gCtrl.text.trim()) ?? current.green).clamp(0, 255);
            final b = (int.tryParse(bCtrl.text.trim()) ?? current.blue).clamp(0, 255);
            final c = Color.fromARGB(255, r, g, b);
            setDlg(() {
              current = c;
              hsv = HSVColor.fromColor(c);
              hexCtrl.text = ColorUtils.toHex(c).toUpperCase();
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
                const Icon(Icons.palette_rounded,
                    size: 18, color: Color(0xFF22D3EE)),
                const SizedBox(width: 8),
                Text('Color Picker — $title',
                    style: const TextStyle(fontSize: 13.5)),
              ],
            ),
            content: SizedBox(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 2D Saturation / Brightness Spectrum Rectangle
                  SizedBox(
                    height: 175,
                    child: LayoutBuilder(
                      builder: (_, box) {
                        void pickAt(Offset local) {
                          final sat = (local.dx / box.maxWidth).clamp(0.0, 1.0);
                          final val =
                              (1.0 - (local.dy / box.maxHeight)).clamp(0.0, 1.0);
                          updateFromHsv(
                              hsv.withSaturation(sat).withValue(val));
                        }

                        final handleX = hsv.saturation * box.maxWidth;
                        final handleY = (1.0 - hsv.value) * box.maxHeight;
                        return GestureDetector(
                          onPanStart: (d) => pickAt(d.localPosition),
                          onPanUpdate: (d) => pickAt(d.localPosition),
                          onTapDown: (d) => pickAt(d.localPosition),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: Container(
                                    color: HSVColor.fromAHSV(1, hsv.hue, 1, 1)
                                        .toColor(),
                                  ),
                                ),
                                Positioned.fill(
                                  child: Container(
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.centerLeft,
                                        end: Alignment.centerRight,
                                        colors: [
                                          Colors.white,
                                          Colors.transparent,
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned.fill(
                                  child: Container(
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.transparent,
                                          Colors.black,
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  left: handleX - 8,
                                  top: handleY - 8,
                                  child: Container(
                                    width: 16,
                                    height: 16,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: current,
                                      border: Border.all(
                                          color: Colors.white, width: 2.2),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Colors.black87,
                                          blurRadius: 3,
                                        ),
                                      ],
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
                  const SizedBox(height: 10),

                  // Hue Rainbow Bar
                  SizedBox(
                    height: 20,
                    child: LayoutBuilder(
                      builder: (_, box) {
                        void pickHue(double dx) {
                          final h = (dx / box.maxWidth).clamp(0.0, 1.0) * 360.0;
                          updateFromHsv(hsv.withHue(h == 360.0 ? 359.9 : h));
                        }

                        final hx = (hsv.hue / 360.0) * box.maxWidth;
                        return GestureDetector(
                          onPanStart: (d) => pickHue(d.localPosition.dx),
                          onPanUpdate: (d) => pickHue(d.localPosition.dx),
                          onTapDown: (d) => pickHue(d.localPosition.dx),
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
                                left: (hx - 6).clamp(0.0, box.maxWidth - 12),
                                child: Container(
                                  width: 12,
                                  height: 18,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                        color: Colors.black, width: 1.5),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Old vs New Preview + Hex Code Input + RGB Inputs
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Column(
                          children: [
                            Container(width: 44, height: 22, color: current),
                            Container(
                                width: 44, height: 18, color: initialColor),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: hexCtrl,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontFamily: 'Consolas',
                            color: Colors.white,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Hex Code',
                            hintText: '#000000',
                            isDense: true,
                          ),
                          onChanged: (raw) {
                            final clean = raw.replaceAll('#', '').trim();
                            if (clean.length == 6) {
                              final parsed = int.tryParse('FF$clean', radix: 16);
                              if (parsed != null) {
                                final c = Color(parsed);
                                setDlg(() {
                                  current = c;
                                  hsv = HSVColor.fromColor(c);
                                  rCtrl.text = '${c.red}';
                                  gCtrl.text = '${c.green}';
                                  bCtrl.text = '${c.blue}';
                                });
                              }
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: rCtrl,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(
                              fontSize: 10.5, fontFamily: 'Consolas'),
                          decoration: const InputDecoration(
                              labelText: 'R', isDense: true),
                          onChanged: (_) => updateFromRgbFields(),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: gCtrl,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(
                              fontSize: 10.5, fontFamily: 'Consolas'),
                          decoration: const InputDecoration(
                              labelText: 'G', isDense: true),
                          onChanged: (_) => updateFromRgbFields(),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: bCtrl,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(
                              fontSize: 10.5, fontFamily: 'Consolas'),
                          decoration: const InputDecoration(
                              labelText: 'B', isDense: true),
                          onChanged: (_) => updateFromRgbFields(),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Quick Color Swatches
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final sw in swatches)
                        InkWell(
                          onTap: () => updateFromHsv(HSVColor.fromColor(sw)),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: sw,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: current.value == sw.value
                                    ? const Color(0xFF22D3EE)
                                    : Colors.white38,
                                width: current.value == sw.value ? 2.0 : 1.0,
                              ),
                            ),
                          ),
                        ),
                    ],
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
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Apply Color',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );

    hexCtrl.dispose();
    rCtrl.dispose();
    gCtrl.dispose();
    bCtrl.dispose();
    if (chosen != null && mounted) {
      onPicked(chosen);
      _studioFocusNode.requestFocus();
    }
  }

  void _onCanvasTapUp(TapUpDetails d) {
    final docPt = _screenToDoc(d.localPosition);

    if (_activeTool == PsTool.zoom) {
      _studioFocusNode.requestFocus();
      final isOut = HardwareKeyboard.instance.isShiftPressed ||
          HardwareKeyboard.instance.isAltPressed;
      _zoomAtScreenPoint(d.localPosition, zoomOut: isOut);
      return;
    }

    if (_activeTool == PsTool.eyedropper) {
      _studioFocusNode.requestFocus();
      _sampleEyedropperAt(docPt);
      return;
    }

    if (_activeTool == PsTool.magicWand) {
      _studioFocusNode.requestFocus();
      _runMagicWandAt(docPt);
      return;
    }

    if (_activeTool == PsTool.cloneStamp) {
      _studioFocusNode.requestFocus();
      if (HardwareKeyboard.instance.isAltPressed) {
        setState(() {
          _cloneSourceDocPt = docPt;
          _statusText =
              'Clone Stamp Source set at (${docPt.dx.round()}, ${docPt.dy.round()}) — now paint to clone!';
        });
        _scheduleCanvasTick();
      } else if (_cloneSourceDocPt != null) {
        _cloneStrokeStartDocPt = docPt;
        _retouchLivePoints
          ..clear()
          ..add(docPt);
        _commitRetouchStroke(isCloneStamp: true);
      } else {
        _setStatus('Hold Alt + Click on canvas first to sample a Clone Stamp source point!');
      }
      return;
    }

    if (_activeTool == PsTool.spotHealing) {
      _studioFocusNode.requestFocus();
      _retouchLivePoints
        ..clear()
        ..add(docPt);
      _commitRetouchStroke(isCloneStamp: false);
      return;
    }

    if (_activeTool == PsTool.paintBucket) {
      _studioFocusNode.requestFocus();
      _runPaintBucketAt(docPt);
      return;
    }

    if (_isExtraPixelBrushTool) {
      _studioFocusNode.requestFocus();
      _retouchLivePoints
        ..clear()
        ..add(docPt);
      _commitExtraPixelBrushStroke();
      return;
    }

    if (_activeTool == PsTool.text || _activeTool == PsTool.verticalText) {
      final outsideDoc = docPt.dx < 0 ||
          docPt.dx > _docWidth ||
          docPt.dy < 0 ||
          docPt.dy > _docHeight;
      if (outsideDoc) {
        if (_inlineEditingTextLayerId != null) {
          _commitInlineCanvasTextEditor();
        }
        _deselectActiveLayer();
        return;
      }
      final hit = _hitTestLayer(docPt);
      if (hit != null && hit.type == 'text') {
        _openInlineCanvasTextEditor(hit, selectAll: false);
        return;
      }
      if (_inlineEditingTextLayerId != null) {
        _commitInlineCanvasTextEditor();
        _deselectActiveLayer();
        return;
      }
      _addTextLayerAt(
        docPt,
        forceVertical: _activeTool == PsTool.verticalText,
        openInlineOnCanvas: true,
      );
      return;
    }

    if (_inlineEditingTextLayerId != null) {
      _commitInlineCanvasTextEditor();
    }

    _studioFocusNode.requestFocus();

    if (_showPenFlyout || _showTextFlyout) {
      setState(() {
        _showPenFlyout = false;
        _showTextFlyout = false;
      });
    }

    if (_activeTool == PsTool.pen || _activeTool == PsTool.curvature) {
      final closeRadius = (22.0 / _zoom).clamp(10.0, 44.0);

      // 1. Clicking back on STARTING ANCHOR POINT closes the shape cleanly!
      if (_penNodes.length >= 3 &&
          !_penPathClosed &&
          (_penNodes.first.pos - docPt).distance <= closeRadius) {
        setState(() {
          _penPathClosed = true;
          _penHoverClosesPath = false;
          _penSelectedNodeIdx = 0;
          _statusText =
              'Shape Closed! Click "Create Shape" or "Mask Subject" — or drag points/edges to adjust!';
        });
        return;
      }

      // 2. Clicking an existing anchor selects it (re-click in Curvature toggles Smooth/Corner!)
      final hitR = (16.0 / _zoom).clamp(8.0, 36.0);
      for (int i = 0; i < _penNodes.length; i++) {
        if ((_penNodes[i].pos - docPt).distance <= hitR) {
          setState(() {
            if (_penSelectedNodeIdx == i && _activeTool == PsTool.curvature) {
              _penNodes[i].isSmooth = !_penNodes[i].isSmooth;
              _penNodes[i].handleIn = null;
              _penNodes[i].handleOut = null;
              _statusText = _penNodes[i].isSmooth
                  ? 'Anchor #${i + 1}: Smooth Curve Point'
                  : 'Anchor #${i + 1}: Sharp Corner Point';
            } else {
              _penSelectedNodeIdx = i;
              _statusText =
                  'Selected Anchor #${i + 1} (Drag to move • Click again in Curvature to toggle Smooth/Corner)';
            }
          });
          return;
        }
      }

      // 3. In Curvature mode, clicking on any segment inserts a smooth curve point right on the edge!
      if (_activeTool == PsTool.curvature && _penNodes.length >= 2) {
        final segHit = PsPenPathHelper.hitTestSegment(
          _penNodes,
          docPt,
          closed: _penPathClosed,
        );
        if (segHit != null && segHit.distance <= (16.0 / _zoom).clamp(8.0, 34.0)) {
          final ins = segHit.insertAfterIndex + 1;
          setState(() {
            _penNodes.insert(ins, PsPenNode(pos: docPt, isSmooth: true));
            _penSelectedNodeIdx = ins;
            _statusText =
                'Inserted Curve Point on Edge (${_penNodes.length} pts) — drag it to bend!';
          });
          return;
        }
      }

      // 4. If path is already closed, keep it closed (don't add stray points outside)
      if (_penPathClosed) {
        _setStatus('Path is closed — drag points/edges, click Create Shape / Mask, or New Path.');
        return;
      }

      // 5. Add new anchor point (Straight for Pen, Smooth Curve for Curvature)
      final isCurve = _activeTool == PsTool.curvature;
      setState(() {
        _penNodes.add(PsPenNode(pos: docPt, isSmooth: isCurve));
        _penSelectedNodeIdx = _penNodes.length - 1;
        _statusText = isCurve
            ? 'Curvature Tool (${_penNodes.length} pts) — click starting green point to close shape!'
            : 'Pen Tool (${_penNodes.length} pts) — click starting green point to close shape!';
      });
      return;
    }

    if (_activeTool == PsTool.move) {
      final hit = _hitTestLayer(docPt);
      final isShift = HardwareKeyboard.instance.isShiftPressed;
      if (hit != null) {
        setState(() {
          if (isShift) {
            if (_selectedLayerIds.isEmpty && _selectedLayerId != null) {
              _selectedLayerIds.add(_selectedLayerId!);
            }
            if (_selectedLayerIds.contains(hit.id)) {
              _selectedLayerIds.remove(hit.id);
              if (_selectedLayerId == hit.id) {
                _selectedLayerId = _selectedLayerIds.isNotEmpty
                    ? _selectedLayerIds.last
                    : null;
              }
            } else {
              _selectedLayerIds.add(hit.id);
              _selectedLayerId = hit.id;
            }
            _statusText = _selectedLayerIds.length > 1
                ? 'Selected ${_selectedLayerIds.length} layers (Drag or use Arrow keys ↑↓←→ to move together!)'
                : 'Selected "${_selectedLayer?.name ?? hit.name}"';
          } else {
            _setSingleLayerSelection(hit.id);
          }
          if (hit.type == 'text') _textEditCtrl.text = hit.text;
        });
        _scheduleCanvasTick();
      } else if (!isShift) {
        _deselectActiveLayer();
      }
    }
  }

  // ===========================================================================
  // STRICT SEPARATION: TEXT TYPING vs KEYBOARD SHORTCUTS
  // ===========================================================================
  bool _isTypingInTextField() {
    if (_textEditFocusNode.hasFocus ||
        _inlineCanvasTextFocusNode.hasFocus ||
        _layerRenameFocusNode.hasFocus ||
        _fontSizeFocusNode.hasFocus ||
        _renamingLayerId != null ||
        _customWFocusNode.hasFocus ||
        _customHFocusNode.hasFocus ||
        _wmStampFocusNode.hasFocus ||
        _batchWmFocusNode.hasFocus ||
        _brushSizeFocusNode.hasFocus ||
        _aiCmdFocusNode.hasFocus ||
        _genFillFocusNode.hasFocus ||
        _studioBgFocusNode.hasFocus ||
        _styleSearchFocusNode.hasFocus) {
      return true;
    }
    final pf = FocusManager.instance.primaryFocus;
    if (pf == null) return false;
    // If any modal dialog (e.g. Color Picker) is open on top, never trigger canvas shortcuts!
    if (ModalRoute.of(context)?.isCurrent != true) return true;
    final ctx = pf.context;
    if (ctx != null) {
      if (ctx.widget is EditableText) return true;
      if (ctx.findAncestorWidgetOfExactType<EditableText>() != null) return true;
      if (ctx.findAncestorWidgetOfExactType<TextField>() != null) return true;
      if (ctx.findAncestorWidgetOfExactType<TextFormField>() != null) return true;
    }
    return false;
  }

  String _sc(String actionId) {
    final b = _shortcuts[actionId];
    if (b != null) return b.displayLabel;
    final spec = _PsShortcutStore.allSpecs
        .where((s) => s.id == actionId)
        .firstOrNull;
    return spec?.defaultBinding.displayLabel ?? '';
  }

  /// Photoshop-Exact Color Fill:
  /// - Alt+Backspace  -> Fill with Foreground Color (_activeColor)
  /// - Ctrl+Backspace -> Fill with Background Color (_secondaryColor)
  /// Works on Layer Masks, Active Selections (Marquee/Lasso/Pen), Paint/Empty Layers,
  /// Shapes, Text Layers, Solid Color Adjustments, and Empty Canvas!
  void _fillCanvasOrLayerWithColor({required bool useBackground}) {
    final Color fillColor = useBackground ? _secondaryColor : _activeColor;
    final String roleLabel = useBackground ? 'Background' : 'Foreground';
    final String hexLabel = ColorUtils.toHex(fillColor);
    final String shortcutHint =
        useBackground ? _sc('color_fill_background') : _sc('color_fill_foreground');

    final double w = _docWidth.toDouble();
    final double h = _docHeight.toDouble();

    // 1. Resolve active selection area (Marquee / Lasso / Closed Pen Path) OR full canvas!
    List<Offset> fillPts = [
      const Offset(0, 0),
      Offset(w, 0),
      Offset(w, h),
      Offset(0, h),
    ];
    bool isOval = false;
    bool hasSelection = false;

    if (_selectionRect != null &&
        _selectionRect!.width.abs() > 2.0 &&
        _selectionRect!.height.abs() > 2.0) {
      final r = _selectionRect!;
      hasSelection = true;
      if (_marqueeIsEllipse) {
        fillPts = [r.topLeft, r.bottomRight];
        isOval = true;
      } else {
        fillPts = [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft];
      }
    } else if (_lassoPoints.length >= 3) {
      hasSelection = true;
      fillPts = List<Offset>.from(_lassoPoints);
    } else if (_penNodes.length >= 3) {
      hasSelection = true;
      fillPts = PsPenPathHelper.sampleSmoothPoints(_penNodes, closed: true);
    }

    final sel = _selectedLayer;

    // Case A: Editing a Layer Mask -> White reveals, Black hides (exact Photoshop behavior!)
    if (_editingMask && sel != null && sel.hasMask && !sel.locked) {
      final bool shouldReveal =
          useBackground ? !_maskBrushReveal : _maskBrushReveal;
      _pushUndo(shouldReveal
          ? 'Fill Mask White (Reveal)'
          : 'Fill Mask Black (Hide)');
      setState(() {
        if (!hasSelection) {
          sel.maskInverted = !shouldReveal;
          sel.maskStrokes.clear();
        } else {
          sel.maskStrokes.add(PsStroke(
            points: fillPts,
            color: shouldReveal ? Colors.white : Colors.black,
            opacity: 1.0,
            isReveal: shouldReveal,
            isFilledShape: true,
            isEllipse: isOval,
            feather: _brushFeather,
          ));
        }
        sel.invalidateMaskCache();
        _statusText =
            'Filled Mask of "${sel.name}" with ${shouldReveal ? "WHITE (Reveal)" : "BLACK (Hide)"} ($shortcutHint)';
      });
      _bakeLayerMaskCache(sel);
      _scheduleCanvasTick();
      return;
    }

    // Case B: Shape Layer selected (no active marquee/lasso/pen selection)
    if (sel != null && !sel.locked && sel.type == 'shape' && !hasSelection) {
      _pushUndo('Fill Shape ($roleLabel)');
      setState(() {
        sel.fillColor = fillColor;
        sel.hasFill = true;
        _statusText =
            'Filled "${sel.name}" with $roleLabel Color $hexLabel ($shortcutHint)';
      });
      _scheduleCanvasTick();
      return;
    }

    // Case C: Text Layer selected (no active marquee/lasso/pen selection)
    if (sel != null && !sel.locked && sel.type == 'text' && !hasSelection) {
      _pushUndo('Fill Text ($roleLabel)');
      setState(() {
        sel.textColor = fillColor;
        sel.textHasGradient = false;
        _statusText =
            'Filled Text "${sel.name}" with $roleLabel Color $hexLabel ($shortcutHint)';
      });
      _scheduleCanvasTick();
      return;
    }

    // Case D: Solid Color Adjustment Layer selected
    if (sel != null &&
        !sel.locked &&
        sel.type == 'adjustment' &&
        sel.adjKind == 'solid_color' &&
        !hasSelection) {
      _pushUndo('Fill Solid Color ($roleLabel)');
      setState(() {
        sel.adjColor = fillColor;
        _statusText =
            'Updated Solid Color Layer to $roleLabel $hexLabel ($shortcutHint)';
      });
      _scheduleCanvasTick();
      return;
    }

    // Case E: Paint / Empty Layer selected -> fill directly inside that layer!
    if (sel != null && !sel.locked && sel.type == 'paint') {
      _pushUndo('Fill Layer ($roleLabel)');
      setState(() {
        if (!hasSelection) {
          sel.paintStrokes.clear();
        }
        sel.paintStrokes.add(PsStroke(
          points: fillPts,
          color: fillColor,
          opacity: 1.0,
          isFilledShape: true,
          isEllipse: isOval,
        ));
        _statusText =
            'Filled "${sel.name}"${hasSelection ? " selection" : ""} with $roleLabel Color $hexLabel ($shortcutHint)';
      });
      _scheduleCanvasTick();
      return;
    }

    // Case F: Empty Canvas, No Layer Selected, or Image/Group/Locked Layer ->
    // Create a clean non-destructive Fill Layer filled with Foreground / Background color!
    _pushUndo('Fill Canvas ($roleLabel)');
    final nextNum = _layers.where((l) => l.type == 'paint').length + 1;
    final fillLayer = PsLayer(
      id: 'fill_${DateTime.now().microsecondsSinceEpoch}',
      name: hasSelection
          ? 'Selection Fill $nextNum'
          : 'Color Fill $nextNum',
      type: 'paint',
      groupId: sel?.type == 'group' ? sel!.id : sel?.groupId,
      x: _docWidth / 2.0,
      y: _docHeight / 2.0,
      width: w,
      height: h,
      paintStrokes: [
        PsStroke(
          points: fillPts,
          color: fillColor,
          opacity: 1.0,
          isFilledShape: true,
          isEllipse: isOval,
        ),
      ],
    );

    setState(() {
      if (sel != null) {
        final idx = _layers.indexOf(sel);
        if (idx != -1 && sel.type != 'group') {
          _layers.insert((idx + 1).clamp(0, _layers.length), fillLayer);
        } else {
          _layers.add(fillLayer);
        }
      } else {
        _layers.add(fillLayer);
      }
      _setSingleLayerSelection(fillLayer.id);
      _editingMask = false;
      _statusText =
          'Filled ${hasSelection ? "Selection" : "Canvas"} with $roleLabel Color $hexLabel ($shortcutHint)';
    });
    _scheduleCanvasTick();
  }

  void _duplicateSelectedLayer() {
    final sel = _selectedLayer;
    if (sel == null || sel.type == 'group') return;
    _pushUndo('Duplicate Layer');
    final dup = sel.copy();
    final copyLayer = PsLayer(
      id: 'dup_${DateTime.now().microsecondsSinceEpoch}',
      name: '${dup.name} Copy',
      type: dup.type,
      groupId: dup.groupId,
      x: dup.x + 24,
      y: dup.y + 24,
      width: dup.width,
      height: dup.height,
      scale: dup.scale,
      rotationDeg: dup.rotationDeg,
      flipH: dup.flipH,
      flipV: dup.flipV,
      opacity: dup.opacity,
      blendModeId: dup.blendModeId,
      imagePath: dup.imagePath,
      originalImagePath: dup.originalImagePath,
      decodedImage: dup.decodedImage,
      paintStrokes: dup.paintStrokes,
      hasMask: dup.hasMask,
      maskInverted: dup.maskInverted,
      maskStrokes: dup.maskStrokes,
      shapeKind: dup.shapeKind,
      fillColor: dup.fillColor,
      hasFill: dup.hasFill,
      strokeColor: dup.strokeColor,
      strokeWidth: dup.strokeWidth,
      cornerRadius: dup.cornerRadius,
      text: dup.text,
      fontSize: dup.fontSize,
      fontFamily: dup.fontFamily,
      fontDisplayName: dup.fontDisplayName,
      fontPath: dup.fontPath,
      fontWeightVal: dup.fontWeightVal,
      textColor: dup.textColor,
      appliedTextStyleId: dup.appliedTextStyleId,
      textHasGradient: dup.textHasGradient,
      textGradColor1: dup.textGradColor1,
      textGradColor2: dup.textGradColor2,
      textGradAngleDeg: dup.textGradAngleDeg,
      textGlowEnabled: dup.textGlowEnabled,
      textGlowColor: dup.textGlowColor,
      textGlowBlur: dup.textGlowBlur,
      textGlowOpacity: dup.textGlowOpacity,
      textGlowPasses: dup.textGlowPasses,
      isBold: dup.isBold,
      isItalic: dup.isItalic,
      isUnderline: dup.isUnderline,
      isStrikethrough: dup.isStrikethrough,
      isOverline: dup.isOverline,
      textCase: dup.textCase,
      lineHeight: dup.lineHeight,
      letterSpacing: dup.letterSpacing,
      wordSpacing: dup.wordSpacing,
      textAlign: dup.textAlign,
      textHasBg: dup.textHasBg,
      textBgColor: dup.textBgColor,
      textBgOpacity: dup.textBgOpacity,
      textBgRadius: dup.textBgRadius,
      isRtl: dup.isRtl,
      isVertical: dup.isVertical,
      textCurveBend: dup.textCurveBend,
      gradColor1: dup.gradColor1,
      gradColor2: dup.gradColor2,
      gradIsRadial: dup.gradIsRadial,
      gradStartFrac: dup.gradStartFrac,
      gradEndFrac: dup.gradEndFrac,
      dropShadowEnabled: dup.dropShadowEnabled,
      dropShadowColor: dup.dropShadowColor,
      dropShadowBlur: dup.dropShadowBlur,
      dropShadowOffsetX: dup.dropShadowOffsetX,
      dropShadowOffsetY: dup.dropShadowOffsetY,
      dropShadowOpacity: dup.dropShadowOpacity,
      contactShadowEnabled: dup.contactShadowEnabled,
    );
    setState(() {
      _layers.add(copyLayer);
      _setSingleLayerSelection(copyLayer.id);
      _statusText = 'Duplicated "${sel.name}"';
    });
    _scheduleCanvasTick();
  }

  bool _executeShortcutAction(String id) {
    switch (id) {
      case 'tool_move':
        _selectTool(PsTool.move);
        return true;
      case 'tool_marquee':
        _selectTool(PsTool.marquee);
        return true;
      case 'tool_brush':
        _selectTool(PsTool.brush);
        return true;
      case 'tool_eraser':
        _selectTool(PsTool.eraser);
        return true;
      case 'tool_pen':
        _selectTool(PsTool.pen);
        _setStatus(
            'Pen Tool (${_sc('tool_pen')}) — click for corners, drag for Bezier handles, click start to close!');
        return true;
      case 'tool_curvature':
        _selectTool(PsTool.curvature);
        _setStatus(
            'Curvature Pen Tool (${_sc('tool_curvature')}) — click points for smooth curves, drag edges to bend!');
        return true;
      case 'tool_shape':
        _selectTool(PsTool.shape);
        return true;
      case 'tool_gradient':
        _selectTool(PsTool.gradient);
        return true;
      case 'tool_text':
        _selectTool(PsTool.text);
        _setStatus(
            'Horizontal Type Tool (${_sc('tool_text')}) — click or drag text on canvas to type & edit directly!');
        return true;
      case 'tool_vertical_text':
        _selectTool(PsTool.verticalText);
        _setStatus(
            'Vertical Type Tool (${_sc('tool_vertical_text')}) — click on canvas to type vertical text!');
        return true;
      case 'tool_crop':
        _selectTool(PsTool.crop);
        return true;
      case 'tool_hand':
        _selectTool(PsTool.hand);
        return true;
      case 'tool_zoom':
        _selectTool(PsTool.zoom);
        return true;
      case 'tool_magic_wand':
        _selectTool(PsTool.magicWand);
        _setStatus('Magic Wand (${_sc('tool_magic_wand')}) — Click any color region on canvas to select!');
        return true;
      case 'tool_clone_stamp':
        _selectTool(PsTool.cloneStamp);
        _setStatus('Clone Stamp (${_sc('tool_clone_stamp')}) — Hold Alt+Click to pick source, then paint to clone!');
        return true;
      case 'tool_spot_healing':
        _selectTool(PsTool.spotHealing);
        _setStatus('Spot Healing Brush (${_sc('tool_spot_healing')}) — Paint directly over blemishes or wires to heal!');
        return true;
      case 'tool_lasso':
        _selectTool(PsTool.lasso);
        _setStatus('Lasso Tool (${_sc('tool_lasso')}) — Drag freehand around subject to select!');
        return true;
      case 'tool_paint_bucket':
        _selectTool(PsTool.paintBucket);
        _setStatus('Paint Bucket (${_sc('tool_paint_bucket')}) — Click any region on canvas to flood fill!');
        return true;
      case 'tool_blur_brush':
        _selectTool(PsTool.blurBrush);
        _setStatus('Blur / Sharpen Brush (${_sc('tool_blur_brush')}) — Paint on image to locally blur or sharpen!');
        return true;
      case 'tool_dodge':
        _selectTool(PsTool.dodge);
        _setStatus('Dodge Tool (${_sc('tool_dodge')}) — Paint on image to brighten highlights!');
        return true;
      case 'tool_burn':
        _selectTool(PsTool.burn);
        _setStatus('Burn Tool (${_sc('tool_burn')}) — Paint on image to deepen shadows!');
        return true;
      case 'tool_sponge':
        _selectTool(PsTool.sponge);
        _setStatus('Sponge Tool (${_sc('tool_sponge')}) — Paint to boost color or desaturate to B&W!');
        return true;
      case 'tool_smudge':
        _selectTool(PsTool.smudge);
        _setStatus('Smudge Tool (${_sc('tool_smudge')}) — Drag across colors to softly blend & smooth!');
        return true;
      case 'tool_frame':
        _selectTool(PsTool.frame);
        _setStatus('Frame Tool (${_sc('tool_frame')}) — Drag on canvas to create a Clipping Photo Frame!');
        return true;
      case 'tool_measure':
        _selectTool(PsTool.measure);
        _setStatus('Measure / Ruler Tool (${_sc('tool_measure')}) — Drag between 2 points to measure distance & angle!');
        return true;
      case 'tool_eyedropper':
        _selectTool(PsTool.eyedropper);
        return true;

      case 'edit_undo':
        _undo();
        return true;
      case 'edit_redo':
        _redo();
        return true;
      case 'edit_delete':
        if ((_activeTool == PsTool.pen || _activeTool == PsTool.curvature) &&
            _penNodes.isNotEmpty) {
          setState(() {
            if (_penSelectedNodeIdx != null &&
                _penSelectedNodeIdx! < _penNodes.length) {
              _penNodes.removeAt(_penSelectedNodeIdx!);
              _penSelectedNodeIdx =
                  _penNodes.isNotEmpty ? _penNodes.length - 1 : null;
            } else {
              _penNodes.removeLast();
            }
            if (_penNodes.length < 3) _penPathClosed = false;
          });
          return true;
        }
        if (_editingMask && _selectedLayer != null && _selectedLayer!.hasMask) {
          _deleteLayerMaskOnly(_selectedLayer);
          return true;
        }
        if (_selectedLayerIds.isNotEmpty || _selectedLayerId != null) {
          _deleteSelectedLayers();
          return true;
        }
        return false;
      case 'edit_clear_cancel':
        if (_showPenFlyout || _showTextFlyout || _showShapeFlyout) {
          setState(() {
            _showPenFlyout = false;
            _showTextFlyout = false;
            _showShapeFlyout = false;
          });
          return true;
        }
        if (_lassoPoints.isNotEmpty || _measureStartDoc != null) {
          setState(() {
            _lassoPoints.clear();
            _lassoClosed = false;
            _measureStartDoc = null;
            _measureEndDoc = null;
          });
          _scheduleCanvasTick();
          return true;
        }
        if (_penNodes.isNotEmpty) {
          _clearPenPath();
          _setStatus('Cleared Pen Path.');
          return true;
        }
        if (_wandResult != null || _selectionRect != null) {
          setState(() {
            _wandResult = null;
            _selectionRect = null;
          });
          _scheduleCanvasTick();
          return true;
        }
        if (_perspectiveEditMode) {
          setState(() => _perspectiveEditMode = false);
          return true;
        }
        return false;
      case 'edit_open_image':
        _pickAndImportImage();
        return true;
      case 'edit_export':
        _openProExportDialogAndSave();
        return true;
      case 'proj_save':
        _saveEditableProject();
        return true;

      case 'layer_select_all':
        _selectAllLayers();
        return true;
      case 'layer_group':
        _addLayerGroup(wrapSelected: true);
        return true;
      case 'layer_new_empty':
        _addNewEmptyLayer();
        return true;
      case 'layer_duplicate':
        _duplicateSelectedLayer();
        return true;
      case 'layer_toggle_mask':
        _addOrToggleLayerMask();
        return true;
      case 'layer_clipping_mask':
        _toggleClippingMask();
        return true;
      case 'layer_merge_selected':
        _mergeOrStampLayers(stampAllVisible: false);
        return true;
      case 'layer_stamp_visible':
        _mergeOrStampLayers(stampAllVisible: true);
        return true;
      case 'layer_smart_object':
        _convertSelectedToSmartObject();
        return true;
      case 'layer_perspective':
        _togglePerspectiveMode();
        return true;

      case 'brush_decrease':
        _setBrushSize((_brushSize * 0.82).clamp(2.0, 3000.0));
        return true;
      case 'brush_increase':
        _setBrushSize((_brushSize * 1.25).clamp(2.0, 3000.0));
        return true;
      case 'color_default_bw':
        setState(() {
          _activeColor = const Color(0xFF000000);
          _secondaryColor = const Color(0xFFFFFFFF);
          _statusText =
              'Reset Foreground/Background to Default Black & White (${_sc('color_default_bw')})';
        });
        return true;
      case 'color_swap':
        setState(() {
          if (_editingMask) {
            _maskBrushReveal = !_maskBrushReveal;
            _statusText = _maskBrushReveal
                ? 'Mask Brush: WHITE (Reveal)'
                : 'Mask Brush: BLACK (Hide / Erase)';
          } else {
            final tmp = _activeColor;
            _activeColor = _secondaryColor;
            _secondaryColor = tmp;
            _statusText =
                'Swapped Foreground & Background Colors (${_sc('color_swap')})';
          }
        });
        return true;
      case 'color_fill_foreground':
        _fillCanvasOrLayerWithColor(useBackground: false);
        return true;
      case 'color_fill_background':
        _fillCanvasOrLayerWithColor(useBackground: true);
        return true;
      case 'mask_red_overlay':
        setState(() {
          _showMaskOverlay = !_showMaskOverlay;
          _statusText = _showMaskOverlay
              ? 'Red Mask Overlay ON (Press ${_sc('mask_red_overlay')} to hide)'
              : 'Red Mask Overlay OFF';
        });
        _scheduleCanvasTick();
        return true;

      case 'view_rulers':
        setState(() {
          _showRulers = !_showRulers;
          _statusText = _showRulers
              ? 'Rulers Shown (${_sc('view_rulers')})'
              : 'Rulers Hidden (${_sc('view_rulers')})';
        });
        return true;
      case 'view_guides':
        setState(() {
          _showGuides = !_showGuides;
          _statusText = _showGuides
              ? 'Guides Shown (${_sc('view_guides')})'
              : 'Guides Hidden (${_sc('view_guides')})';
        });
        return true;
      case 'view_fit_screen':
        _fitCanvasToViewport();
        _setStatus('Fit Canvas to Screen (${_sc('view_fit_screen')})');
        return true;
      case 'view_zoom_in':
        setState(() => _zoom = (_zoom * 1.18).clamp(0.10, 5.0));
        return true;
      case 'view_zoom_out':
        setState(() => _zoom = (_zoom * 0.85).clamp(0.10, 5.0));
        return true;
    }
    return false;
  }

  /// Keyboard Shortcuts inside Image Studio — 100% Customizable & Isolated from Text Typing!
  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    // Track live Shift/Alt modifier so Zoom cursor toggles cleanly between (+) and (-)
    final nowShift = HardwareKeyboard.instance.isShiftPressed ||
        HardwareKeyboard.instance.isAltPressed;
    if (nowShift != _shiftHeld) {
      setState(() => _shiftHeld = nowShift);
    }

    final bool isKeyDown = event is KeyDownEvent;
    final bool isKeyRepeat = event is KeyRepeatEvent;
    if (!isKeyDown && !isKeyRepeat) return KeyEventResult.ignored;
    final key = event.logicalKey;

    // 1. STRICT TYPING ISOLATION: When typing inside ANY TextField, NEVER switch tools or steal Arrow keys!
    if (_isTypingInTextField()) {
      if (isKeyDown && key == LogicalKeyboardKey.escape) {
        if (_renamingLayerId != null) {
          _commitLayerRename(cancel: true);
        } else if (_inlineEditingTextLayerId != null) {
          _commitInlineCanvasTextEditor();
        } else {
          _studioFocusNode.requestFocus();
          _setStatus('Finished typing — tool shortcuts active again.');
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (PsShortcutBinding.isModifierKey(key)) return KeyEventResult.ignored;

    final isCtrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    final isAlt = HardwareKeyboard.instance.isAltPressed;

    // 1B. PHOTOSHOP KEYBOARD ARROW NUDGE (↑ ↓ ← → = 1px, Shift+Arrow = 10px, smooth KeyRepeat!)
    if (!isCtrl && !isAlt) {
      final double step = isShift ? 10.0 : 1.0;
      if (key == LogicalKeyboardKey.arrowLeft) {
        if (_nudgeSelectedLayersByArrow(-step, 0)) return KeyEventResult.handled;
      } else if (key == LogicalKeyboardKey.arrowRight) {
        if (_nudgeSelectedLayersByArrow(step, 0)) return KeyEventResult.handled;
      } else if (key == LogicalKeyboardKey.arrowUp) {
        if (_nudgeSelectedLayersByArrow(0, -step)) return KeyEventResult.handled;
      } else if (key == LogicalKeyboardKey.arrowDown) {
        if (_nudgeSelectedLayersByArrow(0, step)) return KeyEventResult.handled;
      }
    }

    // All other shortcuts fire only on initial KeyDownEvent (never repeat!)
    if (!isKeyDown) return KeyEventResult.ignored;

    // 2. Match against User-Customizable Shortcuts Map (exact modifier combo first!)
    for (final spec in _PsShortcutStore.allSpecs) {
      final binding = _shortcuts[spec.id] ?? spec.defaultBinding;
      if (binding.matches(
        key,
        isCtrl: isCtrl,
        isShift: isShift,
        isAlt: isAlt,
      )) {
        if (_executeShortcutAction(spec.id)) {
          return KeyEventResult.handled;
        }
      }
    }

    // 3. Secondary friendly Delete key fallbacks (Delete = Remove, Alt+Delete = Fill FG, Ctrl+Delete = Fill BG)
    if (key == LogicalKeyboardKey.delete) {
      if (!isCtrl && !isShift && !isAlt) {
        if (_executeShortcutAction('edit_delete')) {
          return KeyEventResult.handled;
        }
      } else if (isAlt && !isCtrl && !isShift) {
        if (_executeShortcutAction('color_fill_foreground')) {
          return KeyEventResult.handled;
        }
      } else if (isCtrl && !isAlt && !isShift) {
        if (_executeShortcutAction('color_fill_background')) {
          return KeyEventResult.handled;
        }
      }
    }

    // 4. F1..F12 Recorded Photoshop Action Hotkeys!
    if (!isCtrl && !isShift && !isAlt) {
      final fKeyMap = <LogicalKeyboardKey, String>{
        LogicalKeyboardKey.f1: 'F1',
        LogicalKeyboardKey.f2: 'F2',
        LogicalKeyboardKey.f3: 'F3',
        LogicalKeyboardKey.f4: 'F4',
        LogicalKeyboardKey.f5: 'F5',
        LogicalKeyboardKey.f6: 'F6',
        LogicalKeyboardKey.f7: 'F7',
        LogicalKeyboardKey.f8: 'F8',
        LogicalKeyboardKey.f9: 'F9',
        LogicalKeyboardKey.f10: 'F10',
        LogicalKeyboardKey.f11: 'F11',
        LogicalKeyboardKey.f12: 'F12',
      };
      if (fKeyMap.containsKey(key)) {
        final hk = fKeyMap[key]!;
        final match = _recordedActions.where((a) => a.hotkey == hk).firstOrNull;
        if (match != null) {
          _playRecordedAction(match);
          return KeyEventResult.handled;
        }
      }
    }

    return KeyEventResult.ignored;
  }

  // ===========================================================================
  // AI IMAGE STUDIO HANDLERS (OFFLINE + CLOUD GENERATIVE + SPLIT COMPARE)
  // ===========================================================================
  Future<void> _captureBeforeCompareSnapshot({bool uneditedOriginal = false}) async {
    try {
      final prevBefore = _showBeforeOriginal;
      if (uneditedOriginal) _showBeforeOriginal = true;
      final pngBytes = await _renderDocumentToPngBytes(
        includeGlobalColorGrade: !uneditedOriginal,
      );
      if (uneditedOriginal) _showBeforeOriginal = prevBefore;
      final codec = await ui.instantiateImageCodec(pngBytes);
      final frame = await codec.getNextFrame();
      if (mounted) {
        setState(() {
          _beforeCompareImage = frame.image;
        });
      }
    } catch (_) {}
  }

  /// Renders active Marquee Selection, Closed Pen Path, OR Mask Strokes into a binary White/Black PNG mask!
  Future<String?> _exportSelectionOrMaskToBinaryPng() async {
    final hasSelRect = _selectionRect != null &&
        _selectionRect!.width.abs() > 4 &&
        _selectionRect!.height.abs() > 4;
    final hasPen = _penNodes.length >= 3;
    final sel = _selectedLayer;
    final hasMaskStrokes =
        sel != null && sel.hasMask && sel.maskStrokes.isNotEmpty;

    if (!hasSelRect && !hasPen && !hasMaskStrokes) return null;

    final rec = ui.PictureRecorder();
    final rect = Rect.fromLTWH(0, 0, _docWidth.toDouble(), _docHeight.toDouble());
    final c = Canvas(rec, rect);
    c.drawRect(rect, Paint()..color = const Color(0xFF000000));

    final whiteP = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.fill;

    if (hasPen) {
      final pts = PsPenPathHelper.sampleSmoothPoints(_penNodes, closed: true);
      if (pts.length >= 3) {
        c.drawPath(Path()..addPolygon(pts, true), whiteP);
      }
    } else if (hasSelRect) {
      if (_marqueeIsEllipse) {
        c.drawOval(_selectionRect!, whiteP);
      } else {
        c.drawRect(_selectionRect!, whiteP);
      }
    } else if (hasMaskStrokes) {
      for (final st in sel.maskStrokes) {
        if (!st.isReveal) {
          _PsDocumentPainter.drawStrokeStatic(
            c,
            PsStroke(
              points: st.points,
              color: Colors.white,
              size: st.size,
              opacity: 1.0,
              hardness: 1.0,
              flow: 1.0,
              isFilledShape: st.isFilledShape,
              isEllipse: st.isEllipse,
            ),
            isMaskMode: false,
          );
        }
      }
    }

    final pic = rec.endRecording();
    final img = await pic.toImage(_docWidth, _docHeight);
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    pic.dispose();
    if (bd == null) return null;
    final outPath = p.join(
      Directory.systemTemp.path,
      'ps_ai_mask_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
    return outPath;
  }

  Future<String> _exportCurrentCanvasTempPng() async {
    final pngBytes = await _renderDocumentToPngBytes();
    final outPath = p.join(
      Directory.systemTemp.path,
      'ps_ai_canvas_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await File(outPath).writeAsBytes(pngBytes, flush: true);
    return outPath;
  }

  /// 1. AI Magic Eraser (Object / Blemish / Wire / Watermark Remove)
  Future<void> _handleAiMagicEraser() async {
    if (_isBusy) return;
    final imgLayer = _targetImageLayer;
    if (imgLayer == null) {
      _setStatus('Open an image first, then select the unwanted object (Marquee M / Pen P / Mask Brush B).');
      return;
    }
    final maskPng = await _exportSelectionOrMaskToBinaryPng();
    if (maskPng == null) {
      _setStatus(
          'Select the object to erase first using Marquee (M), Pen (P), or Mask Brush (B)!');
      return;
    }

    await _captureBeforeCompareSnapshot();
    setState(() {
      _isBusy = true;
      _busyProgress = 0.15;
      _statusText = 'AI Magic Eraser: Removing selected object...';
    });

    try {
      final canvasPng = await _exportCurrentCanvasTempPng();
      final res = await AiImageService.magicEraseObject(
        canvasPng,
        maskPng,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final newImg = await _decodeFileToUiImage(res.outputPath);
      if (newImg != null && mounted) {
        _pushUndo('AI Magic Eraser');
        setState(() {
          imgLayer.imagePath = res.outputPath;
          imgLayer.decodedImage = newImg;
          imgLayer.x = _docWidth / 2.0;
          imgLayer.y = _docHeight / 2.0;
          imgLayer.width = _docWidth.toDouble();
          imgLayer.height = _docHeight.toDouble();
          imgLayer.scale = 1.0;
          imgLayer.maskStrokes.clear();
          imgLayer.invalidateMaskCache();
          _selectionRect = null;
          _penNodes.clear();
          _penPathClosed = false;
          _statusText = 'AI Magic Eraser Done (${res.engineLabel}) (Click "Split" in top bar anytime to compare Before/After)';
        });
        _recordActionStep('ai_magic_erase', 'AI Magic Eraser');
      }
    } catch (e) {
      _setStatus('AI Magic Eraser Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 2. 1-Click Smart Select Subject (Creates Instant Editable Cutout & Mask!)
  Future<void> _handleAiSmartSelect() async {
    if (_isBusy) return;
    final imgLayer = _targetImageLayer;
    if (imgLayer == null || imgLayer.imagePath == null) {
      _setStatus('Open an image first to run 1-Click Smart Select.');
      return;
    }
    await _captureBeforeCompareSnapshot();
    setState(() {
      _isBusy = true;
      _busyProgress = 0.15;
      _statusText = 'AI Smart Select: Extracting subject mask...';
    });
    try {
      final outPath = await AiImageService.smartSelectSubjectCutout(
        imgLayer.imagePath!,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final newImg = await _decodeFileToUiImage(outPath);
      if (newImg != null && mounted) {
        _pushUndo('AI Smart Select');
        final subjectLayer = PsLayer(
          id: 'subj_${DateTime.now().microsecondsSinceEpoch}',
          name: '${imgLayer.name} (Smart Subject)',
          type: 'image',
          x: imgLayer.x,
          y: imgLayer.y,
          width: imgLayer.width,
          height: imgLayer.height,
          scale: imgLayer.scale,
          rotationDeg: imgLayer.rotationDeg,
          imagePath: outPath,
          originalImagePath: outPath,
          decodedImage: newImg,
          hasMask: true,
        );
        setState(() {
          _layers.add(subjectLayer);
          _setSingleLayerSelection(subjectLayer.id);
          _editingMask = true;
          _activeTool = PsTool.brush;
          _statusText =
              'Smart Subject Layer Created! Move it, add Shadow, or refine Mask with Brush (B)!';
        });
        _recordActionStep('ai_smart_select', 'AI Smart Select Subject');
      }
    } catch (e) {
      _setStatus('Smart Select Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 3. Text Behind Subject + DSLR Depth Bokeh (Creates Background Bokeh -> Text -> Foreground Subject Stack!)
  Future<void> _handleAiTextBehindSubject() async {
    if (_isBusy) return;
    final imgLayer = _targetImageLayer;
    if (imgLayer == null || imgLayer.imagePath == null) {
      _setStatus('Open an image first for Text Behind Subject & DSLR Depth Bokeh.');
      return;
    }
    await _captureBeforeCompareSnapshot();
    setState(() {
      _isBusy = true;
      _busyProgress = 0.12;
      _statusText = 'Building DSLR Depth Bokeh + Subject Layer Split...';
    });
    try {
      final split = await AiImageService.buildDepthBokehAndSubjectSplit(
        imgLayer.imagePath!,
        bokehSigma: _depthBokehSigma,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final bgImg = await _decodeFileToUiImage(split.blurredBgPath);
      final fgImg = await _decodeFileToUiImage(split.foregroundSubjectPath);
      if (bgImg != null && fgImg != null && mounted) {
        _pushUndo('Text Behind Subject + Bokeh');
        final existingText =
            _layers.where((l) => l.type == 'text').lastOrNull;
        setState(() {
          imgLayer.imagePath = split.blurredBgPath;
          imgLayer.decodedImage = bgImg;
          imgLayer.name = '${imgLayer.name} (DSLR Bokeh BG)';

          final txtLayer = existingText ??
              PsLayer(
                id: 'txt_behind_${DateTime.now().microsecondsSinceEpoch}',
                name: 'BEHIND TEXT',
                type: 'text',
                x: _docWidth / 2.0,
                y: _docHeight * 0.34,
                width: _docWidth * 0.85,
                height: 220,
                text: 'STUDIO PRO',
                fontSize: (math.min(_docWidth, _docHeight) * 0.18).clamp(72.0, 260.0),
                fontFamily: _defaultFontFamily,
                fontDisplayName: _defaultFontDisplayName,
                fontPath: _defaultFontPath,
                fontWeightVal: 900,
                isBold: true,
                textCase: 'upper',
                textColor: const Color(0xFFFACC15),
                strokeColor: Colors.black,
                strokeWidth: 4.0,
                dropShadowEnabled: true,
                dropShadowBlur: 24,
              );
          if (existingText != null) {
            _layers.remove(existingText);
          }

          final fgLayer = PsLayer(
            id: 'fg_subj_${DateTime.now().microsecondsSinceEpoch}',
            name: 'Foreground Subject (Front)',
            type: 'image',
            x: imgLayer.x,
            y: imgLayer.y,
            width: imgLayer.width,
            height: imgLayer.height,
            scale: imgLayer.scale,
            rotationDeg: imgLayer.rotationDeg,
            imagePath: split.foregroundSubjectPath,
            originalImagePath: split.foregroundSubjectPath,
            decodedImage: fgImg,
            hasMask: true,
          );

          _layers.add(txtLayer);
          _layers.add(fgLayer);
          _setSingleLayerSelection(txtLayer.id);
          _textEditCtrl.text = txtLayer.text;
          _activeTool = PsTool.move;
          _statusText =
              'Text Behind Subject + DSLR Bokeh Ready! Drag or edit the text — it stays behind the subject!';
        });
        _recordActionStep('ai_depth_bokeh', 'Text Behind Subject + Depth Bokeh');
      }
    } catch (e) {
      _setStatus('Depth Bokeh Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 4. AI 2x / 4x Upscaler & Detail Sharpen
  Future<void> _handleAiUpscale(int scale) async {
    if (_isBusy) return;
    final imgLayer = _targetImageLayer;
    if (imgLayer == null || imgLayer.imagePath == null) {
      _setStatus('Open an image first to run AI ${scale}x Upscale.');
      return;
    }
    await _captureBeforeCompareSnapshot();
    setState(() {
      _isBusy = true;
      _busyProgress = 0.15;
      _statusText = 'AI Upscaling ${scale}x (${imgLayer.name})...';
    });
    try {
      final res = await AiImageService.upscaleImage(
        imgLayer.imagePath!,
        scale: scale,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final upImg = await _decodeFileToUiImage(res.outputPath);
      if (upImg != null && mounted) {
        _pushUndo('AI Upscale ${scale}x');
        setState(() {
          imgLayer.imagePath = res.outputPath;
          imgLayer.decodedImage = upImg;
          _statusText =
              '${res.usedNeuralModel ? "Real-ESRGAN" : "Pro Lanczos"} ${scale}x Upscale Done (${upImg.width}×${upImg.height})!';
        });
        _recordActionStep('ai_upscale', 'AI ${scale}x Upscale', {'scale': scale});
      }
    } catch (e) {
      _setStatus('Upscale Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 5. AI Low-Light & Studio Auto Relight
  Future<void> _handleAiLowLightRelight() async {
    if (_isBusy) return;
    final imgLayer = _targetImageLayer;
    if (imgLayer == null || imgLayer.imagePath == null) {
      _setStatus('Open an image first for AI Low-Light Studio Relight.');
      return;
    }
    await _captureBeforeCompareSnapshot();
    setState(() {
      _isBusy = true;
      _busyProgress = 0.18;
      _statusText = 'AI Low-Light Studio Relight running...';
    });
    try {
      final outPath = await AiImageService.aiLowLightRelight(
        imgLayer.imagePath!,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final newImg = await _decodeFileToUiImage(outPath);
      if (newImg != null && mounted) {
        _pushUndo('AI Studio Relight');
        setState(() {
          imgLayer.imagePath = outPath;
          imgLayer.decodedImage = newImg;
          _statusText = 'AI Studio Relight Applied! Click "Split" in top bar anytime to compare Before/After.';
        });
        _recordActionStep('ai_relight', 'AI Low-Light Studio Relight');
      }
    } catch (e) {
      _setStatus('AI Relight Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 6. Cloud AI Generative Fill (Firefly Style)
  Future<void> _handleAiGenerativeFill({String? promptOverride}) async {
    if (_isBusy) return;
    final maskPng = await _exportSelectionOrMaskToBinaryPng();
    if (maskPng == null) {
      _setStatus(
          'Draw a Marquee Selection (M), Pen Path (P), or Mask Brush (B) over the area to Generative Fill!');
      return;
    }
    String prompt = (promptOverride ?? _genFillPromptCtrl.text).trim();
    if (prompt.isEmpty) {
      final ctrl = TextEditingController();
      final entered = await showDialog<String?>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: StudioTheme.current.bgPanel,
          title: const Text('AI Generative Fill Prompt',
              style: TextStyle(fontSize: 13.5)),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'e.g. "add luxury dark marble table with warm rim light"',
              isDense: true,
            ),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF06B6D4),
                foregroundColor: Colors.black,
              ),
              child: const Text('Generate',
                  style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
      ctrl.dispose();
      if (entered == null || entered.trim().isEmpty) return;
      prompt = entered.trim();
      _genFillPromptCtrl.text = prompt;
    }

    await _captureBeforeCompareSnapshot();
    setState(() {
      _isBusy = true;
      _busyProgress = 0.22;
      _statusText = 'AI Generative Fill: "$prompt"...';
    });
    try {
      final canvasPng = await _exportCurrentCanvasTempPng();
      final outPath = await AiImageService.generativeFill(
        canvasPng,
        maskPng,
        prompt: prompt,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final newImg = await _decodeFileToUiImage(outPath);
      if (newImg != null && mounted) {
        _pushUndo('AI Generative Fill');
        final genLayer = PsLayer(
          id: 'genfill_${DateTime.now().microsecondsSinceEpoch}',
          name: 'Gen Fill: ${prompt.length > 16 ? "${prompt.substring(0, 15)}…" : prompt}',
          type: 'image',
          x: _docWidth / 2.0,
          y: _docHeight / 2.0,
          width: _docWidth.toDouble(),
          height: _docHeight.toDouble(),
          imagePath: outPath,
          originalImagePath: outPath,
          decodedImage: newImg,
        );
        setState(() {
          _layers.add(genLayer);
          _setSingleLayerSelection(genLayer.id);
          _selectionRect = null;
          _penNodes.clear();
          _penPathClosed = false;
          _statusText = 'AI Generative Fill Complete (Added on new non-destructive layer)!';
        });
      }
    } catch (e) {
      _setStatus('Generative Fill: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 7. AI Generative Expand / Outpainting (1:1 -> 16:9 / 9:16)
  Future<void> _handleAiGenerativeExpand(int tw, int th,
      {String customPrompt = ''}) async {
    if (_isBusy) return;
    final imgLayer = _targetImageLayer;
    if (imgLayer == null || imgLayer.imagePath == null) {
      _setStatus('Open an image first to Generative Expand.');
      return;
    }
    await _captureBeforeCompareSnapshot();
    setState(() {
      _isBusy = true;
      _busyProgress = 0.16;
      _statusText = 'AI Generative Expand to ${tw}×$th...';
    });
    try {
      final res = await AiImageService.generativeExpand(
        imgLayer.imagePath!,
        targetWidth: tw,
        targetHeight: th,
        prompt: customPrompt,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final expImg = await _decodeFileToUiImage(res.outputPath);
      if (expImg != null && mounted) {
        _pushUndo('AI Expand ${tw}×$th');
        setState(() {
          _docWidth = tw;
          _docHeight = th;
          _docPresetId = 'custom';
          _customWCtrl.text = '$tw';
          _customHCtrl.text = '$th';
          imgLayer.imagePath = res.outputPath;
          imgLayer.decodedImage = expImg;
          imgLayer.x = tw / 2.0;
          imgLayer.y = th / 2.0;
          imgLayer.width = tw.toDouble();
          imgLayer.height = th.toDouble();
          imgLayer.scale = 1.0;
          imgLayer.invalidateMaskCache();
          _autoFitPending = true;
          _statusText =
              'Expanded to ${tw}×$th (${res.usedCloudAi ? "Cloud AI Outpaint" : "Smart Studio Ambient Fill"})!';
        });
        _recordActionStep('ai_gen_expand', 'AI Expand ${tw}×$th',
            {'w': tw, 'h': th, 'prompt': customPrompt});
      }
    } catch (e) {
      _setStatus('Expand Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 8. AI Studio Background Generator (Places freshly generated studio backdrop behind subject!)
  Future<void> _handleAiStudioBackground({String? customPrompt}) async {
    if (_isBusy) return;
    final prompt = (customPrompt ?? _studioBgPromptCtrl.text).trim();
    await _captureBeforeCompareSnapshot();
    setState(() {
      _isBusy = true;
      _busyProgress = 0.18;
      _statusText = 'Generating AI Studio Background...';
    });
    try {
      final res = await AiImageService.generateStudioBackground(
        prompt: prompt,
        width: _docWidth,
        height: _docHeight,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      final bgImg = await _decodeFileToUiImage(res.outputPath);
      if (bgImg != null && mounted) {
        _pushUndo('AI Studio Background');
        final bgLayer = PsLayer(
          id: 'stbg_${DateTime.now().microsecondsSinceEpoch}',
          name: 'AI Studio BG',
          type: 'image',
          x: _docWidth / 2.0,
          y: _docHeight / 2.0,
          width: _docWidth.toDouble(),
          height: _docHeight.toDouble(),
          imagePath: res.outputPath,
          originalImagePath: res.outputPath,
          decodedImage: bgImg,
        );
        setState(() {
          // Insert at bottom (index 0) behind subject cutouts!
          _layers.insert(0, bgLayer);
          final topSubj = _layers.where((l) => l.id != bgLayer.id && l.type == 'image').lastOrNull;
          if (topSubj != null) {
            topSubj.contactShadowEnabled = true;
          }
          _statusText =
              'AI Studio Background Added (${res.usedCloudAi ? "Cloud AI" : "Studio Lighting Engine"})!';
        });
        _recordActionStep('ai_studio_bg', 'AI Studio Background', {'prompt': prompt});
      }
    } catch (e) {
      _setStatus('Studio BG Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 9. AI Thumbnail & Layout Assistant (Suggests Urdu + EN Viral Titles & Palette)
  Future<void> _handleAiThumbnailAssistant() async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _busyProgress = 0.25;
      _statusText = 'AI Thumbnail Assistant: Creating viral English & Urdu ideas...';
    });
    try {
      final canvasPng = await _exportCurrentCanvasTempPng();
      final sug = await AiImageService.analyzeThumbnailAssistant(
        canvasPng,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      if (mounted) {
        setState(() {
          _lastThumbSuggestion = sug;
          _rightPanelTab = 2; // Jump to AI Studio tab so clickable titles are visible immediately!
          _statusText = 'AI Thumbnail Titles Ready — Click any Urdu or English title to place on canvas!';
        });
      }
    } catch (e) {
      _setStatus('Thumbnail Assistant Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 10. AI Edit Text Inside Image (OCR Detect -> Erase Old -> Spawn Editable PsLayer Text!)
  Future<void> _handleAiEditTextInsideImage() async {
    if (_isBusy) return;
    final imgLayer = _targetImageLayer;
    if (imgLayer == null || imgLayer.imagePath == null) {
      _setStatus('Open an image containing text first.');
      return;
    }
    setState(() {
      _isBusy = true;
      _busyProgress = 0.20;
      _statusText = 'AI OCR: Detecting text inside image...';
    });
    try {
      final blocks = await AiImageService.detectTextRegionsForEdit(
        imgLayer.imagePath!,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      if (blocks.isEmpty) {
        _setStatus('No readable text detected inside this image.');
        return;
      }

      // Build binary mask covering detected text boxes to erase old baked text cleanly
      final rec = ui.PictureRecorder();
      final rect = Rect.fromLTWH(0, 0, _docWidth.toDouble(), _docHeight.toDouble());
      final c = Canvas(rec, rect);
      c.drawRect(rect, Paint()..color = const Color(0xFF000000));
      final wp = Paint()..color = const Color(0xFFFFFFFF);
      for (final b in blocks) {
        final r = Rect.fromCenter(
          center: Offset(b.xFrac * _docWidth, b.yFrac * _docHeight),
          width: (b.wFrac * _docWidth) + 18,
          height: (b.hFrac * _docHeight) + 14,
        );
        c.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(6)), wp);
      }
      final pic = rec.endRecording();
      final mImg = await pic.toImage(_docWidth, _docHeight);
      final bd = await mImg.toByteData(format: ui.ImageByteFormat.png);
      mImg.dispose();
      pic.dispose();
      final maskPath = p.join(
        Directory.systemTemp.path,
        'ps_ocr_mask_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(maskPath).writeAsBytes(bd!.buffer.asUint8List(), flush: true);

      final canvasPng = await _exportCurrentCanvasTempPng();
      final erased = await AiImageService.magicEraseObject(
        canvasPng,
        maskPath,
        promptHint: 'Cleanly remove baked text while keeping background seamless',
      );
      final cleanedImg = await _decodeFileToUiImage(erased.outputPath);

      if (mounted) {
        _pushUndo('AI Edit Image Text (OCR)');
        setState(() {
          if (cleanedImg != null) {
            imgLayer.imagePath = erased.outputPath;
            imgLayer.decodedImage = cleanedImg;
          }
          PsLayer? lastTxt;
          for (final b in blocks) {
            final l = PsLayer(
              id: 'ocr_${DateTime.now().microsecondsSinceEpoch}_${b.text.hashCode.abs()}',
              name: b.text.length > 18 ? '${b.text.substring(0, 17)}…' : b.text,
              type: 'text',
              x: b.xFrac * _docWidth,
              y: b.yFrac * _docHeight,
              width: (b.wFrac * _docWidth * 1.15).clamp(160.0, _docWidth.toDouble()),
              height: (b.hFrac * _docHeight).clamp(48.0, 360.0),
              text: b.text,
              fontSize: (b.hFrac * _docHeight * 0.72).clamp(24.0, 180.0),
              fontFamily: _defaultFontFamily,
              fontDisplayName: _defaultFontDisplayName,
              fontPath: _defaultFontPath,
              isRtl: b.isRtl,
              textColor: Color(b.colorValue),
              isBold: true,
              fontWeightVal: 800,
            );
            _layers.add(l);
            lastTxt = l;
          }
          if (lastTxt != null) {
            _setSingleLayerSelection(lastTxt.id);
            _textEditCtrl.text = lastTxt.text;
            _activeTool = PsTool.text;
          }
          _statusText =
              'Converted ${blocks.length} detected text block(s) into Editable Text Layers!';
        });
      }
    } catch (e) {
      _setStatus('AI OCR Edit Error: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Unified Contextual Bar AI Prompt Runner (Gemini Generate New Image | Gemini Edit Canvas/Selection | Offline FX)
  Future<void> _runContextualAiPrompt([String? overridePrompt]) async {
    if (_isBusy) return;
    final raw = (overridePrompt ?? _aiCmdCtrl.text).trim();
    if (raw.isEmpty) {
      _setStatus('Type what you want to generate or edit (English or Urdu).');
      return;
    }
    _studioFocusNode.requestFocus();

    // 1. Offline FX mode -> run instant local sliders/cutout/upscale command bar
    if (_ctxAiMode == 'fx') {
      await _runAiCommandBar(raw);
      return;
    }

    // 2. Gemini API modes ('generate' or 'edit'): ensure Gemini API Key is set!
    if (AiToolsService.geminiApiKey.trim().isEmpty) {
      _setStatus('Add your Gemini API Key to generate or edit images with AI.');
      await _showGeminiKeyDialog();
      if (AiToolsService.geminiApiKey.trim().isEmpty) return;
    }

    final bool doGenerateNew = _ctxAiMode == 'generate' || _layers.isEmpty;
    await _captureBeforeCompareSnapshot();
    setState(() {
      _isBusy = true;
      _busyProgress = 0.18;
      _statusText = doGenerateNew
          ? 'Gemini AI: Generating "$raw"...'
          : 'Gemini AI: Editing canvas "$raw"...';
    });

    try {
      String? baseImgPath;
      String? maskPngPath;
      if (!doGenerateNew) {
        baseImgPath = await _exportCurrentCanvasTempPng();
        maskPngPath = await _exportSelectionOrMaskToBinaryPng();
      }

      final outPath = await AiImageService.generateOrEditWithGemini(
        prompt: raw,
        baseImagePath: baseImgPath,
        maskPngPath: maskPngPath,
        targetWidth: _docWidth,
        targetHeight: _docHeight,
        onProgress: (m, pr) {
          if (mounted) {
            setState(() {
              _statusText = m;
              _busyProgress = pr;
            });
          }
        },
      );

      final uiImg = await _decodeFileToUiImage(outPath);
      if (uiImg != null && mounted) {
        _pushUndo(doGenerateNew ? 'Gemini AI Generate' : 'Gemini AI Edit');
        final fitScale = math.min(
          _docWidth / math.max(1, uiImg.width),
          _docHeight / math.max(1, uiImg.height),
        );
        final lw = (uiImg.width * fitScale).clamp(64.0, _docWidth.toDouble());
        final lh = (uiImg.height * fitScale).clamp(64.0, _docHeight.toDouble());
        final shortName = raw.length > 18 ? '${raw.substring(0, 17)}…' : raw;
        final newLayer = PsLayer(
          id: 'ai_${DateTime.now().microsecondsSinceEpoch}',
          name: doGenerateNew ? 'AI Gen: $shortName' : 'AI Edit: $shortName',
          type: 'image',
          x: _docWidth / 2.0,
          y: _docHeight / 2.0,
          width: doGenerateNew ? lw : _docWidth.toDouble(),
          height: doGenerateNew ? lh : _docHeight.toDouble(),
          imagePath: outPath,
          originalImagePath: outPath,
          decodedImage: uiImg,
        );
        setState(() {
          _layers.add(newLayer);
          _setSingleLayerSelection(newLayer.id);
          _selectionRect = null;
          _penNodes.clear();
          _penPathClosed = false;
          _aiCmdCtrl.clear();
          _statusText = doGenerateNew
              ? 'Gemini AI Image Generated (Added as new layer)!'
              : 'Gemini AI Edit Complete (Click "Split" in top bar anytime to compare Before/After)';
        });
        _scheduleCanvasTick();
      }
    } catch (e) {
      _setStatus('Gemini AI: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// 11. AI Prompt Command Bar Runner (Natural-Language Urdu & English Editing!)
  Future<void> _runAiCommandBar([String? overridePrompt]) async {
    if (_isBusy) return;
    final raw = (overridePrompt ?? _aiCmdCtrl.text).trim();
    if (raw.isEmpty) return;
    _studioFocusNode.requestFocus();

    await _captureBeforeCompareSnapshot();
    setState(() {
      _isBusy = true;
      _busyProgress = 0.25;
      _statusText = 'AI Command: "$raw"...';
    });
    try {
      final plan = await AiImageService.interpretCommandBarPrompt(
        raw,
        onProgress: (m, pr) {
          if (mounted) setState(() { _statusText = m; _busyProgress = pr; });
        },
      );
      if (!mounted) return;
      _pushUndo('AI Command: ${raw.length > 18 ? "${raw.substring(0, 17)}…" : raw}');

      setState(() {
        if (plan.brightness != null) _brightness = plan.brightness!;
        if (plan.contrast != null) _contrast = plan.contrast!;
        if (plan.saturation != null) _saturation = plan.saturation!;
        if (plan.warmth != null) _warmth = plan.warmth!;
        if (plan.highlights != null) _highlights = plan.highlights!;
        if (plan.shadows != null) _shadows = plan.shadows!;
        if (plan.vignette != null) _vignette = plan.vignette!;
        if (plan.sharpen != null) _sharpen = plan.sharpen!;
        if (plan.canvasBgMode != null) _canvasBgMode = plan.canvasBgMode!;
        if (plan.canvasBgBlur != null) _canvasBgBlur = plan.canvasBgBlur!;
        final sel = _selectedLayer ?? _targetImageLayer;
        if (sel != null) {
          if (plan.enableDropShadow) sel.dropShadowEnabled = true;
          if (plan.enableContactShadow) sel.contactShadowEnabled = true;
        }
        _isBusy = false;
      });

      if (plan.lutId != null) {
        final hit = FFmpegService.builtInLutPack
            .where((e) => e.id == plan.lutId)
            .firstOrNull;
        if (hit != null) await _selectBuiltInLut(hit.id, hit.name);
      }
      if (plan.runRemoveBg) await _handleRemoveBackgroundOnSelected();
      if (plan.runAutoEnhance) await _handleOneTapAutoEnhance();
      if (plan.runRelight) await _handleAiLowLightRelight();
      if (plan.runTextBehindSubject) await _handleAiTextBehindSubject();
      if (plan.upscaleFactor > 0) await _handleAiUpscale(plan.upscaleFactor);
      if (plan.studioBgPrompt != null && plan.studioBgPrompt!.isNotEmpty) {
        await _handleAiStudioBackground(customPrompt: plan.studioBgPrompt);
      }
      if (plan.addTextHeadline != null && plan.addTextHeadline!.isNotEmpty) {
        _addTextLayerAt(
          Offset(_docWidth / 2.0, _docHeight * 0.24),
          initialText: plan.addTextHeadline,
        );
      }
      if (mounted) {
        setState(() {
          _statusText = 'AI Command Applied: ${plan.summary}';
        });
      }
    } catch (e) {
      _setStatus('AI Command Error: $e');
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Downloads an On-Demand Offline AI Image Model from AI Studio Tab
  Future<void> _downloadOfflineAiModel(String modelId) async {
    if (_downloadingModelId != null) return;
    setState(() {
      _downloadingModelId = modelId;
      _modelDownloadProgress = 0.05;
    });
    try {
      await AiImageService.downloadModel(
        modelId,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusText = msg;
              _modelDownloadProgress = prog;
            });
          }
        },
      );
    } catch (e) {
      _setStatus('Model Download: $e');
    } finally {
      if (mounted) {
        setState(() {
          _downloadingModelId = null;
          _modelDownloadProgress = 0.0;
        });
      }
    }
  }

  Future<void> _showGeminiKeyDialog() async {
    final ctrl = TextEditingController(text: AiToolsService.geminiApiKey);
    final res = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioTheme.current.bgPanel,
        title: const Row(
          children: [
            Icon(Icons.key_rounded, size: 17, color: Color(0xFF22D3EE)),
            SizedBox(width: 8),
            Text('Gemini Cloud AI Key', style: TextStyle(fontSize: 13.5)),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Powers Cloud Generative Fill, Generative Expand, AI Studio Backgrounds, Vision OCR & AI Thumbnail Assistant (zero laptop CPU load).',
                style: TextStyle(fontSize: 10.5, color: Colors.white60),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                autofocus: true,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Gemini API Key (AIza...)',
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF06B6D4),
              foregroundColor: Colors.black,
            ),
            child: const Text('Save Key',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (res != null && mounted) {
      AiToolsService.geminiApiKey = res;
      AiToolsService.saveGeminiSettings();
      setState(() {
        _statusText = res.isEmpty
            ? 'Cleared Gemini API Key (Offline mode active).'
            : 'Saved Gemini API Key — Cloud Generative AI unlocked!';
      });
    }
  }

  /// 100-Step Visual Photoshop History Browser Dialog (Jump to ANY step!)
  Future<void> _showHistoryPanelDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final th = StudioTheme.current;
          final curIdx = _undoStack.length;
          final futureList = _redoStack.reversed.toList();
          final totalCount = curIdx + 1 + futureList.length;

          return AlertDialog(
            backgroundColor: th.bgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: th.borderStrong),
            ),
            title: Row(
              children: [
                const Icon(Icons.history_rounded,
                    size: 18, color: Color(0xFF22D3EE)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'History States (${_undoStack.length} / $_maxHistorySteps)',
                    style: const TextStyle(fontSize: 13.5),
                  ),
                ),
                IconButton(
                  tooltip: 'Undo (Ctrl+Z)',
                  onPressed: _undoStack.isEmpty
                      ? null
                      : () {
                          _undo();
                          setDlg(() {});
                        },
                  icon: const Icon(Icons.undo_rounded, size: 17),
                ),
                IconButton(
                  tooltip: 'Redo (Ctrl+Y)',
                  onPressed: _redoStack.isEmpty
                      ? null
                      : () {
                          _redo();
                          setDlg(() {});
                        },
                  icon: const Icon(Icons.redo_rounded, size: 17),
                ),
              ],
            ),
            content: SizedBox(
              width: 390,
              height: 410,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Click any recorded step below to jump directly backward or forward (up to $_maxHistorySteps steps kept).',
                    style: TextStyle(fontSize: 10.2, color: Colors.white60),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.builder(
                      itemCount: totalCount,
                      itemBuilder: (_, idx) {
                        final isCurrent = idx == curIdx;
                        final isFuture = idx > curIdx;
                        String title;
                        String timeStr = '';
                        if (idx == 0) {
                          title = '0. Initial Canvas State';
                        } else if (idx <= curIdx) {
                          final snap = _undoStack[idx - 1];
                          title = '$idx. ${snap.label}';
                          timeStr =
                              '${snap.timestamp.hour.toString().padLeft(2, '0')}:${snap.timestamp.minute.toString().padLeft(2, '0')}:${snap.timestamp.second.toString().padLeft(2, '0')}';
                        } else {
                          final snap = futureList[idx - curIdx - 1];
                          title = '$idx. ${snap.label} (Redo)';
                        }
                        return InkWell(
                          onTap: () {
                            _jumpToHistoryIndex(idx);
                            setDlg(() {});
                          },
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 3),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 6.5),
                            decoration: BoxDecoration(
                              color: isCurrent
                                  ? const Color(0xFF06B6D4).withAlpha(46)
                                  : th.bgInput,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: isCurrent
                                    ? const Color(0xFF22D3EE)
                                    : th.border,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isCurrent
                                      ? Icons.play_arrow_rounded
                                      : (isFuture
                                          ? Icons.redo_rounded
                                          : Icons.check_circle_outline_rounded),
                                  size: 13.5,
                                  color: isCurrent
                                      ? const Color(0xFF67E8F9)
                                      : (isFuture
                                          ? Colors.white30
                                          : const Color(0xFF4ADE80)),
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: isCurrent
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                      color: isFuture
                                          ? Colors.white38
                                          : Colors.white,
                                    ),
                                  ),
                                ),
                                if (timeStr.isNotEmpty)
                                  Text(
                                    timeStr,
                                    style: const TextStyle(
                                      fontSize: 9.2,
                                      fontFamily: 'Consolas',
                                      color: Colors.white38,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Photoshop-Style Action Recorder & Hotkey (F1..F12) Manager Dialog
  Future<void> _showActionsStudioDialog() async {
    final nameCtrl = TextEditingController(
      text: _isRecordingAction
          ? _recordingActionName
          : 'My Action ${_recordedActions.length + 1}',
    );
    String? chosenHotkey = _isRecordingAction ? _recordingActionHotkey : 'F3';
    const hotkeys = <String?>[
      null,
      'F1',
      'F2',
      'F3',
      'F4',
      'F5',
      'F6',
      'F7',
      'F8',
      'F9',
      'F10',
      'F11',
      'F12',
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final th = StudioTheme.current;
          return AlertDialog(
            backgroundColor: th.bgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: th.borderStrong),
            ),
            title: Row(
              children: [
                Icon(
                  _isRecordingAction
                      ? Icons.fiber_manual_record_rounded
                      : Icons.bolt_rounded,
                  size: 18,
                  color: _isRecordingAction
                      ? Colors.redAccent
                      : const Color(0xFFFACC15),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Actions Recorder & F1–F12 Automation',
                      style: TextStyle(fontSize: 13.5)),
                ),
              ],
            ),
            content: SizedBox(
              width: 470,
              height: 450,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Recording Control Card
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: th.bgInput,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _isRecordingAction
                            ? Colors.redAccent
                            : const Color(0xFF22D3EE).withAlpha(110),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_isRecordingAction) ...[
                          Row(
                            children: [
                              const Icon(Icons.fiber_manual_record_rounded,
                                  size: 13, color: Colors.redAccent),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'RECORDING: "$_recordingActionName" (${_recordingSteps.length} steps)',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFFCA5A5),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          if (_recordingSteps.isNotEmpty)
                            Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              children: [
                                for (int i = 0; i < _recordingSteps.length; i++)
                                  Chip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                        '${i + 1}. ${_recordingSteps[i].label}',
                                        style: const TextStyle(fontSize: 9.2)),
                                  ),
                              ],
                            )
                          else
                            const Text(
                              'Close this window, perform your steps (Remove BG, Enhance, Upscale, Export...), then click Stop & Save!',
                              style: TextStyle(
                                  fontSize: 9.8, color: Colors.white60),
                            ),
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: () {
                                    _stopAndSaveRecordedAction();
                                    setDlg(() {});
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF10B981),
                                    foregroundColor: Colors.black,
                                  ),
                                  icon: const Icon(Icons.stop_rounded, size: 15),
                                  label: const Text('Stop & Save Action',
                                      style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.bold)),
                                ),
                              ),
                              const SizedBox(width: 6),
                              OutlinedButton(
                                onPressed: () {
                                  setState(() {
                                    _isRecordingAction = false;
                                    _recordingSteps.clear();
                                  });
                                  setDlg(() {});
                                },
                                child: const Text('Discard',
                                    style: TextStyle(
                                        fontSize: 10, color: Colors.redAccent)),
                              ),
                            ],
                          ),
                        ] else ...[
                          const Text(
                            'Record once (e.g. Select Image → Remove BG → Export PNG), bind to F1–F12, and replay in 1 keypress!',
                            style: TextStyle(fontSize: 10, color: Colors.white60),
                          ),
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextField(
                                  controller: nameCtrl,
                                  style: const TextStyle(fontSize: 11),
                                  decoration: const InputDecoration(
                                    labelText: 'Action Name',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                flex: 2,
                                child: DropdownButtonFormField<String?>(
                                  value: chosenHotkey,
                                  isDense: true,
                                  dropdownColor: th.bgPanel,
                                  style: const TextStyle(
                                      fontSize: 11, color: Colors.white),
                                  decoration: const InputDecoration(
                                      labelText: 'Hotkey', isDense: true),
                                  items: [
                                    for (final hk in hotkeys)
                                      DropdownMenuItem(
                                        value: hk,
                                        child: Text(hk ?? 'None'),
                                      ),
                                  ],
                                  onChanged: (v) =>
                                      setDlg(() => chosenHotkey = v),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          ElevatedButton.icon(
                            onPressed: () {
                              _startRecordingNewAction(
                                  nameCtrl.text, chosenHotkey);
                              Navigator.pop(ctx);
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.redAccent,
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.fiber_manual_record_rounded,
                                size: 14),
                            label: const Text('Start Recording Action',
                                style: TextStyle(
                                    fontSize: 10.8,
                                    fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'SAVED ACTIONS (Press F1–F12 Anytime to Run!)',
                    style: TextStyle(
                      fontSize: 9.8,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                      color: Colors.white60,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Expanded(
                    child: ListView.builder(
                      itemCount: _recordedActions.length,
                      itemBuilder: (_, idx) {
                        final act = _recordedActions[idx];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: th.bgInput,
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(color: th.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      act.name,
                                      style: const TextStyle(
                                        fontSize: 11.2,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 72,
                                    height: 24,
                                    child: DropdownButton<String?>(
                                      value: act.hotkey,
                                      isDense: true,
                                      isExpanded: true,
                                      underline: const SizedBox.shrink(),
                                      dropdownColor: th.bgPanel,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontFamily: 'Consolas',
                                        color: Color(0xFFFACC15),
                                      ),
                                      items: [
                                        for (final hk in hotkeys)
                                          DropdownMenuItem(
                                            value: hk,
                                            child: Text(hk ?? 'No Key'),
                                          ),
                                      ],
                                      onChanged: (newHk) {
                                        setState(() {
                                          if (newHk != null) {
                                            for (final other in _recordedActions) {
                                              if (other.hotkey == newHk) {
                                                other.hotkey = null;
                                              }
                                            }
                                          }
                                          act.hotkey = newHk;
                                          PsActionStorage.saveActions(
                                              _recordedActions);
                                        });
                                        setDlg(() {});
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  ElevatedButton.icon(
                                    onPressed: () {
                                      Navigator.pop(ctx);
                                      _playRecordedAction(act);
                                    },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF06B6D4),
                                      foregroundColor: Colors.black,
                                      minimumSize: const Size(0, 26),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8),
                                    ),
                                    icon: const Icon(Icons.play_arrow_rounded,
                                        size: 14),
                                    label: const Text('Play',
                                        style: TextStyle(
                                            fontSize: 9.8,
                                            fontWeight: FontWeight.bold)),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete Action',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () {
                                      setState(() {
                                        _recordedActions.removeAt(idx);
                                        PsActionStorage.saveActions(
                                            _recordedActions);
                                      });
                                      setDlg(() {});
                                    },
                                    icon: const Icon(Icons.delete_outline_rounded,
                                        size: 15, color: Colors.redAccent),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                act.steps.map((s) => s.label).join('  →  '),
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  color: Colors.white54,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
    nameCtrl.dispose();
  }

  /// Full Customizable Keyboard Shortcuts Panel (View, Search, Rebind Any Shortcut Live & Save!)
  Future<void> _showKeyboardShortcutsDialog() async {
    final searchCtrl = TextEditingController();
    final captureFocus = FocusNode(debugLabel: 'ShortcutCaptureFocus');
    String query = '';
    String selectedCat = 'All';
    String? capturingId;
    String? noticeMsg;
    bool noticeIsWarning = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final q = query.trim().toLowerCase();
          final customCount = _PsShortcutStore.allSpecs.where((s) {
            final cur = _shortcuts[s.id] ?? s.defaultBinding;
            return !cur.sameAs(s.defaultBinding);
          }).length;

          final filtered = _PsShortcutStore.allSpecs.where((s) {
            if (selectedCat != 'All' && s.category != selectedCat) return false;
            if (q.isEmpty) return true;
            final b = _shortcuts[s.id] ?? s.defaultBinding;
            return s.title.toLowerCase().contains(q) ||
                s.subtitle.toLowerCase().contains(q) ||
                s.category.toLowerCase().contains(q) ||
                b.displayLabel.toLowerCase().contains(q);
          }).toList();

          void applyCapturedBinding(String actionId, PsShortcutBinding next) {
            String? conflictTitle;
            final prevBinding = _shortcuts[actionId];
            // If another action already uses this exact combo, swap cleanly so no conflict remains!
            for (final other in _PsShortcutStore.allSpecs) {
              if (other.id == actionId) continue;
              final ob = _shortcuts[other.id] ?? other.defaultBinding;
              if (ob.sameAs(next)) {
                conflictTitle = other.title;
                if (prevBinding != null) {
                  _shortcuts[other.id] = prevBinding;
                }
                break;
              }
            }
            _shortcuts[actionId] = next;
            _PsShortcutStore.save(_shortcuts);
            setState(() {});
            setDlg(() {
              capturingId = null;
              if (conflictTitle != null) {
                noticeIsWarning = true;
                noticeMsg =
                    'Saved ${next.displayLabel} (swapped with "$conflictTitle" to prevent conflict)';
              } else {
                noticeIsWarning = false;
                final spec = _PsShortcutStore.allSpecs
                    .firstWhere((s) => s.id == actionId);
                noticeMsg =
                    'Updated "${spec.title}" → ${next.displayLabel} (Saved)';
              }
            });
          }

          return Focus(
            focusNode: captureFocus,
            onKeyEvent: (_, ev) {
              if (capturingId == null) return KeyEventResult.ignored;
              if (ev is! KeyDownEvent) return KeyEventResult.handled;
              final k = ev.logicalKey;
              if (PsShortcutBinding.isModifierKey(k)) {
                return KeyEventResult.handled;
              }
              if (k == LogicalKeyboardKey.escape) {
                setDlg(() {
                  capturingId = null;
                  noticeIsWarning = false;
                  noticeMsg = 'Shortcut edit cancelled.';
                });
                return KeyEventResult.handled;
              }
              final isCtrl = HardwareKeyboard.instance.isControlPressed ||
                  HardwareKeyboard.instance.isMetaPressed;
              final isShift = HardwareKeyboard.instance.isShiftPressed;
              final isAlt = HardwareKeyboard.instance.isAltPressed;
              applyCapturedBinding(
                capturingId!,
                PsShortcutBinding(
                  keyId: k.keyId,
                  ctrl: isCtrl,
                  shift: isShift,
                  alt: isAlt,
                ),
              );
              return KeyEventResult.handled;
            },
            child: AlertDialog(
              backgroundColor: _proBgPanel,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: const BorderSide(color: _proBorder),
              ),
              titlePadding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
              contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              title: Row(
                children: [
                  const Icon(Icons.keyboard_rounded,
                      size: 18, color: _proAccentLight),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Keyboard Shortcuts',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: _proText,
                          ),
                        ),
                        Text(
                          '${_PsShortcutStore.allSpecs.length} shortcuts • ${customCount == 0 ? "All defaults" : "$customCount customized"} — Click any key badge to edit',
                          style: const TextStyle(
                            fontSize: 9.8,
                            fontWeight: FontWeight.normal,
                            color: _proTextMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (customCount > 0)
                    TextButton.icon(
                      onPressed: () {
                        setState(() {
                          _shortcuts = _PsShortcutStore.defaultsMap();
                          _PsShortcutStore.save(_shortcuts);
                        });
                        setDlg(() {
                          capturingId = null;
                          noticeIsWarning = false;
                          noticeMsg = 'All shortcuts restored to default keys.';
                        });
                      },
                      icon: const Icon(Icons.restart_alt_rounded,
                          size: 14, color: _proAccentLight),
                      label: const Text(
                        'Reset All',
                        style: TextStyle(fontSize: 10.5, color: _proAccentLight),
                      ),
                    ),
                  IconButton(
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded,
                        size: 17, color: _proTextMuted),
                  ),
                ],
              ),
              content: SizedBox(
                width: 600,
                height: 490,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Search Box
                    TextField(
                      controller: searchCtrl,
                      style: const TextStyle(fontSize: 11.5, color: _proText),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: _proBgCard,
                        hintText:
                            'Search shortcut by name or key (e.g. Brush, Undo, Mask, Ctrl+Z, Pen)...',
                        hintStyle:
                            const TextStyle(fontSize: 10.5, color: _proTextDim),
                        prefixIcon: const Icon(Icons.search_rounded,
                            size: 16, color: _proTextMuted),
                        suffixIcon: query.isEmpty
                            ? null
                            : IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  searchCtrl.clear();
                                  setDlg(() => query = '');
                                },
                                icon: const Icon(Icons.close_rounded,
                                    size: 14, color: _proTextMuted),
                              ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(6),
                          borderSide: const BorderSide(color: _proBorder),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(6),
                          borderSide: const BorderSide(color: _proBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(6),
                          borderSide: const BorderSide(color: _proAccent),
                        ),
                      ),
                      onChanged: (v) => setDlg(() => query = v),
                    ),
                    const SizedBox(height: 8),

                    // Category Filter Strip
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final cat in _PsShortcutStore.categories)
                            Padding(
                              padding: const EdgeInsets.only(right: 5),
                              child: InkWell(
                                onTap: () => setDlg(() => selectedCat = cat),
                                borderRadius: BorderRadius.circular(5),
                                child: Container(
                                  height: 25,
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 9),
                                  decoration: BoxDecoration(
                                    color: selectedCat == cat
                                        ? _proAccent
                                        : _proBgCard,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: selectedCat == cat
                                          ? _proAccent
                                          : _proBorder,
                                    ),
                                  ),
                                  child: Center(
                                    widthFactor: 1.0,
                                    child: Text(
                                      cat,
                                      style: TextStyle(
                                        fontSize: 10.2,
                                        fontWeight: selectedCat == cat
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: selectedCat == cat
                                            ? Colors.white
                                            : _proTextMuted,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),

                    // Live Capture / Conflict / Saved Notice Banner
                    if (capturingId != null || noticeMsg != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: capturingId != null
                              ? _proAccent.withAlpha(38)
                              : (noticeIsWarning
                                  ? const Color(0xFFF59E0B).withAlpha(32)
                                  : const Color(0xFF10B981).withAlpha(30)),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: capturingId != null
                                ? _proAccent
                                : (noticeIsWarning
                                    ? const Color(0xFFF59E0B)
                                    : const Color(0xFF10B981)),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              capturingId != null
                                  ? Icons.radio_button_checked_rounded
                                  : (noticeIsWarning
                                      ? Icons.swap_horiz_rounded
                                      : Icons.check_circle_outline_rounded),
                              size: 14,
                              color: capturingId != null
                                  ? _proAccentLight
                                  : (noticeIsWarning
                                      ? const Color(0xFFFBBF24)
                                      : const Color(0xFF4ADE80)),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                capturingId != null
                                    ? 'Listening... Press your new key or combo (e.g. Q, Ctrl+D, Shift+B) — Press Esc to cancel'
                                    : noticeMsg!,
                                style: const TextStyle(
                                    fontSize: 10.4, color: _proText),
                              ),
                            ),
                            if (capturingId != null)
                              InkWell(
                                onTap: () => setDlg(() => capturingId = null),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 6),
                                  child: Text(
                                    'Cancel',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: _proTextMuted,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),

                    // Shortcuts List
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(
                              child: Text(
                                'No shortcuts match your search.',
                                style: TextStyle(
                                    fontSize: 11, color: _proTextDim),
                              ),
                            )
                          : ListView.builder(
                              itemCount: filtered.length,
                              itemBuilder: (_, idx) {
                                final spec = filtered[idx];
                                final cur =
                                    _shortcuts[spec.id] ?? spec.defaultBinding;
                                final isModified =
                                    !cur.sameAs(spec.defaultBinding);
                                final isCap = capturingId == spec.id;
                                final showCatHeader = selectedCat == 'All' &&
                                    (idx == 0 ||
                                        filtered[idx - 1].category !=
                                            spec.category);

                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (showCatHeader)
                                      Padding(
                                        padding: EdgeInsets.only(
                                            top: idx == 0 ? 0 : 8, bottom: 4),
                                        child: Text(
                                          spec.category.toUpperCase(),
                                          style: const TextStyle(
                                            fontSize: 9.2,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.7,
                                            color: _proTextDim,
                                          ),
                                        ),
                                      ),
                                    Container(
                                      margin: const EdgeInsets.only(bottom: 4),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 6.5),
                                      decoration: BoxDecoration(
                                        color: isCap
                                            ? _proAccent.withAlpha(36)
                                            : _proBgCard,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: isCap
                                              ? _proAccentLight
                                              : (isModified
                                                  ? _proAccent.withAlpha(115)
                                                  : _proBorderSubtle),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(spec.icon,
                                              size: 15, color: _proTextMuted),
                                          const SizedBox(width: 9),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  spec.title,
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: _proText,
                                                  ),
                                                ),
                                                Text(
                                                  spec.subtitle,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 9.4,
                                                    color: _proTextDim,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),

                                          // Clickable Keycap Badge to Rebind Live
                                          Tooltip(
                                            message: isCap
                                                ? 'Press new key combo...'
                                                : 'Click to change shortcut',
                                            child: InkWell(
                                              onTap: () {
                                                setDlg(() {
                                                  capturingId =
                                                      isCap ? null : spec.id;
                                                  noticeMsg = null;
                                                });
                                                if (!isCap) {
                                                  captureFocus.requestFocus();
                                                }
                                              },
                                              borderRadius:
                                                  BorderRadius.circular(5),
                                              child: Container(
                                                height: 26,
                                                constraints:
                                                    const BoxConstraints(
                                                        minWidth: 74),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 10),
                                                decoration: BoxDecoration(
                                                  color: isCap
                                                      ? _proAccent
                                                      : (isModified
                                                          ? _proAccent
                                                              .withAlpha(45)
                                                          : _proBgHeader),
                                                  borderRadius:
                                                      BorderRadius.circular(5),
                                                  border: Border.all(
                                                    color: isCap
                                                        ? _proAccentLight
                                                        : (isModified
                                                            ? _proAccent
                                                            : _proBorder),
                                                  ),
                                                ),
                                                child: Center(
                                                  widthFactor: 1.0,
                                                  child: Text(
                                                    isCap
                                                        ? 'Press Key...'
                                                        : cur.displayLabel,
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      fontFamily: 'Consolas',
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: isCap
                                                          ? Colors.white
                                                          : (isModified
                                                              ? _proAccentLight
                                                              : _proText),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),

                                          // Reset Individual Shortcut Button
                                          if (isModified) ...[
                                            const SizedBox(width: 4),
                                            Tooltip(
                                              message:
                                                  'Reset to default (${spec.defaultBinding.displayLabel})',
                                              child: InkWell(
                                                onTap: () {
                                                  setState(() {
                                                    _shortcuts[spec.id] =
                                                        spec.defaultBinding;
                                                    _PsShortcutStore.save(
                                                        _shortcuts);
                                                  });
                                                  setDlg(() {
                                                    if (capturingId ==
                                                        spec.id) {
                                                      capturingId = null;
                                                    }
                                                    noticeIsWarning = false;
                                                    noticeMsg =
                                                        'Reset "${spec.title}" to ${spec.defaultBinding.displayLabel}';
                                                  });
                                                },
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                                child: const SizedBox(
                                                  width: 24,
                                                  height: 24,
                                                  child: Icon(
                                                      Icons.restart_alt_rounded,
                                                      size: 14,
                                                      color: _proTextMuted),
                                                ),
                                              ),
                                            ),
                                          ] else
                                            const SizedBox(width: 28),
                                        ],
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showActionsStudioDialog();
                  },
                  icon: const Icon(Icons.bolt_rounded,
                      size: 14, color: _proTextMuted),
                  label: const Text(
                    'F1–F12 Actions',
                    style: TextStyle(fontSize: 10.5, color: _proTextMuted),
                  ),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _proAccent,
                    foregroundColor: Colors.white,
                    elevation: 0,
                  ),
                  child: const Text('Done',
                      style:
                          TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          );
        },
      ),
    );
    searchCtrl.dispose();
    captureFocus.dispose();
    if (mounted) _studioFocusNode.requestFocus();
  }

  // ===========================================================================
  // UI BUILDERS
  // ===========================================================================
  Widget _buildTopBar(StudioThemePalette th) {
    Widget barChip({
      required Widget child,
      VoidCallback? onTap,
      bool active = false,
      bool danger = false,
      String? tip,
    }) {
      final w = InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: danger
                ? _proDanger.withAlpha(38)
                : (active ? _proAccent.withAlpha(42) : _proBgControl),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: danger
                  ? _proDanger.withAlpha(140)
                  : (active ? _proAccent : _proBorder),
            ),
          ),
          child: Center(widthFactor: 1.0, child: child),
        ),
      );
      return tip == null ? w : Tooltip(message: tip, child: w);
    }

    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(
        color: _proBgHeader,
        border: Border(bottom: BorderSide(color: _proBorder)),
      ),
      child: Row(
        children: [
          // Clean Subtle Brand Mark (No loud neon gradient)
          Container(
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: _proBgCard,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: _proBorder),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.layers_rounded, size: 13.5, color: _proAccentLight),
                SizedBox(width: 5),
                Text(
                  'Image Studio',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    color: _proText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),

          // Open Image
          barChip(
            onTap: _isBusy ? null : _pickAndImportImage,
            tip: 'Open Image from Computer (${_sc('edit_open_image')})',
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add_photo_alternate_outlined,
                    size: 14, color: _proText),
                SizedBox(width: 5),
                Text('Open', style: TextStyle(fontSize: 10.5, color: _proText)),
              ],
            ),
          ),
          const SizedBox(width: 4),
          // Free Stock Photos / Free PNGs / Icons Quick Button
          barChip(
            active: _showPropsPanel && _rightPanelTab == 6,
            onTap: () => setState(() {
              _rightPanelTab = 6;
              _showPropsPanel = true;
            }),
            tip: 'Search Free Stock Photos, Transparent PNGs & 200k+ Icons',
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.image_search_rounded,
                    size: 13.5, color: _proAccentLight),
                SizedBox(width: 4),
                Text('Stock', style: TextStyle(fontSize: 10.2, color: _proText)),
              ],
            ),
          ),
          const SizedBox(width: 4),
          // Save / Load / Auto-Save Recovery Editable .fspimg Project Menu
          PopupMenuButton<String>(
            tooltip: _lastAutosaveAt != null
                ? 'Editable Project (.fspimg) • Auto-Saves every 60s (Last: ${_lastAutosaveAt!.hour.toString().padLeft(2, '0')}:${_lastAutosaveAt!.minute.toString().padLeft(2, '0')})'
                : 'Save, Open or Recover Editable Layered Project (.fspimg) • Auto-Saves every 60s',
            color: _proBgPanel,
            onSelected: (v) {
              if (v == 'save') _saveEditableProject();
              if (v == 'save_as') _saveEditableProject(forceSaveAs: true);
              if (v == 'load') _loadEditableProject();
              if (v == 'autosave_now') _runBackgroundImageAutosave(manualTrigger: true);
              if (v == 'recover_versions') _showImageAutosaveVersionsDialog();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'save',
                height: 30,
                child: Row(
                  children: [
                    const Icon(Icons.save_outlined,
                        size: 14, color: _proAccentLight),
                    const SizedBox(width: 7),
                    Text('Save Project (.fspimg)  ${_sc('proj_save')}',
                        style: const TextStyle(fontSize: 11, color: _proText)),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'save_as',
                height: 30,
                child: Row(
                  children: [
                    Icon(Icons.save_as_outlined,
                        size: 14, color: _proTextMuted),
                    SizedBox(width: 7),
                    Text('Save Project As...',
                        style: TextStyle(fontSize: 11, color: _proText)),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'load',
                height: 30,
                child: Row(
                  children: [
                    Icon(Icons.folder_open_rounded,
                        size: 14, color: _proTextMuted),
                    SizedBox(width: 7),
                    Text('Open Project (.fspimg)...',
                        style: TextStyle(fontSize: 11, color: _proText)),
                  ],
                ),
              ),
              const PopupMenuDivider(height: 6),
              const PopupMenuItem(
                value: 'autosave_now',
                height: 30,
                child: Row(
                  children: [
                    Icon(Icons.backup_outlined,
                        size: 14, color: Color(0xFF4ADE80)),
                    SizedBox(width: 7),
                    Text('Auto-Save Backup Now (Every 60s)',
                        style: TextStyle(fontSize: 11, color: _proText)),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'recover_versions',
                height: 30,
                child: Row(
                  children: [
                    Icon(Icons.history_rounded,
                        size: 14, color: Color(0xFFFBBF24)),
                    SizedBox(width: 7),
                    Text('Restore Auto-Save Version...',
                        style: TextStyle(fontSize: 11, color: _proText)),
                  ],
                ),
              ),
            ],
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 7),
              decoration: BoxDecoration(
                color: _proBgControl,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: _hasUnsavedChanges && _hasEditableCanvasContent
                      ? const Color(0xFFFBBF24).withAlpha(140)
                      : _proBorder,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _isAutosaving
                        ? Icons.sync_rounded
                        : Icons.save_outlined,
                    size: 13,
                    color: _isAutosaving
                        ? const Color(0xFF4ADE80)
                        : _proTextMuted,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _isAutosaving ? 'Saving...' : 'Project',
                    style: const TextStyle(fontSize: 10.2, color: _proText),
                  ),
                  if (_hasUnsavedChanges &&
                      _hasEditableCanvasContent &&
                      !_isAutosaving) ...[
                    const SizedBox(width: 4),
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Color(0xFFFBBF24),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                  const Icon(Icons.arrow_drop_down_rounded,
                      size: 14, color: _proTextMuted),
                ],
              ),
            ),
          ),
          if (_hasImageAutosaveRecovery) ...[
            const SizedBox(width: 4),
            barChip(
              onTap: _promptRecoverUnsavedImageSession,
              active: true,
              tip: 'Recover auto-saved Image Studio layers from last session',
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.restore_rounded,
                      size: 13, color: Color(0xFFFBBF24)),
                  SizedBox(width: 4),
                  Text('Recover',
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Colors.white)),
                ],
              ),
            ),
          ],

          // Project Images Picker
          if (widget.projectImagePaths.isNotEmpty) ...[
            const SizedBox(width: 5),
            PopupMenuButton<String>(
              tooltip: 'Load image from Video Project Resources',
              color: _proBgPanel,
              onSelected: (pth) => _importImageFileAsLayer(pth,
                  matchCanvasIfEmpty: _layers.isEmpty),
              itemBuilder: (_) => [
                for (final pth in widget.projectImagePaths)
                  PopupMenuItem(
                    value: pth,
                    height: 30,
                    child: Text(
                      p.basename(pth),
                      style: const TextStyle(fontSize: 11, color: _proText),
                    ),
                  ),
              ],
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: _proBgControl,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: _proBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.folder_outlined,
                        size: 13, color: _proTextMuted),
                    const SizedBox(width: 4),
                    Text(
                      'Project (${widget.projectImagePaths.length})',
                      style: const TextStyle(fontSize: 10.5, color: _proText),
                    ),
                    const Icon(Icons.arrow_drop_down_rounded,
                        size: 15, color: _proTextMuted),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(width: 6),
          // Document Size Preset
          PopupMenuButton<String>(
            tooltip: 'Canvas Size Preset',
            color: _proBgPanel,
            onSelected: (id) {
              final pr = _docPresets.firstWhere((e) => e.id == id);
              if (id != 'custom') {
                _applyCanvasSize(pr.w, pr.h, presetId: id);
              } else {
                setState(() {
                  _rightPanelTab = 0;
                  _showPropsPanel = true;
                });
              }
            },
            itemBuilder: (_) => [
              for (final pr in _docPresets)
                PopupMenuItem(
                  value: pr.id,
                  height: 30,
                  child: Text(pr.label,
                      style: const TextStyle(fontSize: 11, color: _proText)),
                ),
            ],
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: _proBgControl,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: _proBorder),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.aspect_ratio_rounded,
                      size: 13, color: _proTextMuted),
                  const SizedBox(width: 5),
                  Text(
                    '$_docWidth×$_docHeight',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'Consolas',
                      color: _proText,
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(width: 8),
          Container(width: 1, height: 18, color: _proBorder),
          const SizedBox(width: 6),

          // Undo / Redo / History
          IconButton(
            tooltip: 'Undo (${_sc('edit_undo')})',
            visualDensity: VisualDensity.compact,
            onPressed: _undoStack.isEmpty ? null : _undo,
            icon: Icon(Icons.undo_rounded,
                size: 15.5,
                color: _undoStack.isEmpty ? _proTextDim : _proText),
          ),
          IconButton(
            tooltip: 'Redo (${_sc('edit_redo')})',
            visualDensity: VisualDensity.compact,
            onPressed: _redoStack.isEmpty ? null : _redo,
            icon: Icon(Icons.redo_rounded,
                size: 15.5,
                color: _redoStack.isEmpty ? _proTextDim : _proText),
          ),
          barChip(
            onTap: _showHistoryPanelDialog,
            tip: 'Open 100-Step Visual History',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.history_rounded,
                    size: 13, color: _proTextMuted),
                const SizedBox(width: 4),
                Text(
                  '${_undoStack.length}',
                  style: const TextStyle(
                      fontSize: 10, fontFamily: 'Consolas', color: _proText),
                ),
              ],
            ),
          ),

          const SizedBox(width: 6),
          Container(width: 1, height: 18, color: _proBorder),
          const SizedBox(width: 4),

          // Zoom Group
          IconButton(
            tooltip: 'Zoom Out',
            visualDensity: VisualDensity.compact,
            onPressed: () =>
                setState(() => _zoom = (_zoom * 0.85).clamp(0.10, 5.0)),
            icon: const Icon(Icons.remove_rounded, size: 15, color: _proTextMuted),
          ),
          InkWell(
            onTap: _fitCanvasToViewport,
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              child: Text(
                '${(_zoom * 100).round()}%',
                style: const TextStyle(
                  fontSize: 10.5,
                  fontFamily: 'Consolas',
                  color: _proText,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Zoom In',
            visualDensity: VisualDensity.compact,
            onPressed: () =>
                setState(() => _zoom = (_zoom * 1.18).clamp(0.10, 5.0)),
            icon: const Icon(Icons.add_rounded, size: 15, color: _proTextMuted),
          ),

          const SizedBox(width: 4),
          // Utility Toggles (Grid, Split Compare, Actions, AI Bar)
          barChip(
            onTap: () => setState(() => _showCheckerboard = !_showCheckerboard),
            active: _showCheckerboard,
            tip: 'Toggle Transparent Grid',
            child: const Icon(Icons.grid_on_rounded, size: 13.5, color: _proText),
          ),
          const SizedBox(width: 4),
          barChip(
            onTap: () async {
              if (_splitCompareActive) {
                setState(() {
                  _splitCompareActive = false;
                  _isDraggingSplitDivider = false;
                });
                return;
              }
              if (_beforeCompareImage == null) {
                await _captureBeforeCompareSnapshot(uneditedOriginal: true);
              }
              if (mounted) {
                _splitCompareFracNotifier.value = 0.50;
                setState(() => _splitCompareActive = true);
              }
            },
            active: _splitCompareActive,
            tip: 'Before / After Split Compare (Manual Toggle)',
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.compare_rounded, size: 13, color: _proText),
                SizedBox(width: 4),
                Text('Split', style: TextStyle(fontSize: 10, color: _proText)),
              ],
            ),
          ),
          const SizedBox(width: 4),
          barChip(
            onTap: _isRecordingAction
                ? _stopAndSaveRecordedAction
                : _showActionsStudioDialog,
            danger: _isRecordingAction,
            tip: _isRecordingAction
                ? 'Stop & Save Recorded Action'
                : 'Photoshop Actions & F1–F12 Hotkeys',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _isRecordingAction
                      ? Icons.stop_circle_rounded
                      : Icons.bolt_rounded,
                  size: 13,
                  color: _isRecordingAction ? _proDanger : _proTextMuted,
                ),
                const SizedBox(width: 3),
                Text(
                  _isRecordingAction
                      ? 'Stop (${_recordingSteps.length})'
                      : 'Actions',
                  style: const TextStyle(fontSize: 10, color: _proText),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          barChip(
            onTap: _showKeyboardShortcutsDialog,
            tip: 'View & Customize All Keyboard Shortcuts',
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.keyboard_outlined, size: 13.5, color: _proTextMuted),
                SizedBox(width: 4),
                Text('Shortcuts', style: TextStyle(fontSize: 10, color: _proText)),
              ],
            ),
          ),

          const Spacer(),

          // Send to Timeline (Clean Secondary Button)
          barChip(
            onTap: _isBusy
                ? null
                : () async {
                    final out = await _exportDocument(sendToTimeline: true);
                    if (out != null && mounted) widget.onClose();
                  },
            tip: 'Render & Send Directly to Video Timeline',
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.send_rounded, size: 13, color: _proAccentLight),
                SizedBox(width: 5),
                Text(
                  'To Timeline',
                  style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: _proText),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),

          // Primary Export Button -> Opens Pro Export Dialog (PNG/JPG/WEBP/GIF/MPG/BMP + Quality + Size + Layer!)
          SizedBox(
            height: 28,
            child: ElevatedButton.icon(
              onPressed: _isBusy ? null : () => _openProExportDialogAndSave(),
              style: ElevatedButton.styleFrom(
                backgroundColor: _proAccent,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              icon: const Icon(Icons.save_alt_rounded, size: 13.5),
              label: const Text(
                'Export...',
                style: TextStyle(
                    fontSize: 10.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(width: 6),

          // Close back to Timeline (Protected by Unsaved Changes Prompt!)
          barChip(
            onTap: _handleStudioCloseButton,
            tip: 'Close Image Studio (Prompts to Save if Unsaved)',
            child: const Icon(Icons.close_rounded, size: 15, color: _proTextMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildLeftPhotoshopToolbar(StudioThemePalette th) {
    final tools = <({PsTool tool, IconData icon, String tip, String key})>[
      (tool: PsTool.move, icon: Icons.open_with_rounded, tip: 'Move / Transform', key: _sc('tool_move')),
      (tool: PsTool.marquee, icon: Icons.select_all_rounded, tip: 'Marquee Selection', key: _sc('tool_marquee')),
      (tool: PsTool.lasso, icon: Icons.draw_outlined, tip: 'Lasso Freehand Selection', key: _sc('tool_lasso')),
      (tool: PsTool.magicWand, icon: Icons.auto_fix_high_outlined, tip: 'Magic Wand Selection', key: _sc('tool_magic_wand')),
      (tool: PsTool.crop, icon: Icons.crop_rounded, tip: 'Crop Tool', key: _sc('tool_crop')),
      (tool: PsTool.frame, icon: Icons.crop_free_rounded, tip: 'Frame / Photo Placeholder', key: _sc('tool_frame')),
      (tool: PsTool.eyedropper, icon: Icons.colorize_rounded, tip: 'Eyedropper Color Picker', key: _sc('tool_eyedropper')),
      (tool: PsTool.measure, icon: Icons.architecture_rounded, tip: 'Ruler / Measure & Straighten', key: _sc('tool_measure')),
      (tool: PsTool.spotHealing, icon: Icons.healing_rounded, tip: 'Spot Healing Brush', key: _sc('tool_spot_healing')),
      (tool: PsTool.brush, icon: Icons.brush_rounded, tip: 'Brush / Mask Brush', key: _sc('tool_brush')),
      (tool: PsTool.cloneStamp, icon: Icons.approval_outlined, tip: 'Clone Stamp (Alt+Click Source)', key: _sc('tool_clone_stamp')),
      (tool: PsTool.eraser, icon: Icons.auto_fix_normal_rounded, tip: 'Eraser / Mask Erase', key: _sc('tool_eraser')),
      (tool: PsTool.gradient, icon: Icons.gradient_rounded, tip: 'Gradient Tool', key: _sc('tool_gradient')),
      (tool: PsTool.paintBucket, icon: Icons.format_color_fill_rounded, tip: 'Paint Bucket Flood Fill', key: _sc('tool_paint_bucket')),
      (tool: PsTool.blurBrush, icon: Icons.blur_on_rounded, tip: 'Blur / Sharpen Brush', key: _sc('tool_blur_brush')),
      (tool: PsTool.smudge, icon: Icons.fingerprint_rounded, tip: 'Smudge Blend Brush', key: _sc('tool_smudge')),
      (tool: PsTool.dodge, icon: Icons.wb_sunny_outlined, tip: 'Dodge Tool (Brighten)', key: _sc('tool_dodge')),
      (tool: PsTool.burn, icon: Icons.dark_mode_outlined, tip: 'Burn Tool (Darken)', key: _sc('tool_burn')),
      (tool: PsTool.sponge, icon: Icons.invert_colors_rounded, tip: 'Sponge (Color Pop / B&W)', key: _sc('tool_sponge')),
      (tool: PsTool.pen, icon: Icons.edit_rounded, tip: 'Pen & Curvature Tool', key: _sc('tool_pen')),
      (tool: PsTool.text, icon: Icons.title_rounded, tip: 'Horizontal & Vertical Type', key: _sc('tool_text')),
      (tool: PsTool.shape, icon: Icons.category_rounded, tip: 'Shapes & Custom Shapes (38+)', key: _sc('tool_shape')),
      (tool: PsTool.hand, icon: Icons.pan_tool_rounded, tip: 'Hand / Pan Tool', key: _sc('tool_hand')),
      (tool: PsTool.zoom, icon: Icons.search_rounded, tip: 'Zoom Tool (Click=In, Shift+Click=Out)', key: _sc('tool_zoom')),
    ];

    Widget buildToolButton(({PsTool tool, IconData icon, String tip, String key}) t) {
      final isPenGroup = t.tool == PsTool.pen;
      final isTextGroup = t.tool == PsTool.text;
      final isShapeGroup = t.tool == PsTool.shape;
      final hasFlyout = isPenGroup || isTextGroup || isShapeGroup;
      final isActive = isPenGroup
          ? (_activeTool == PsTool.pen || _activeTool == PsTool.curvature)
          : (isTextGroup
              ? (_activeTool == PsTool.text ||
                  _activeTool == PsTool.verticalText)
              : _activeTool == t.tool);
      final effIcon = isPenGroup && _lastPenSubTool == PsTool.curvature
          ? Icons.gesture_rounded
          : (isTextGroup && _lastTextSubTool == PsTool.verticalText
              ? Icons.text_rotate_vertical_rounded
              : t.icon);
      final effTip = isPenGroup
          ? 'Pen Tool (${_sc('tool_pen')}) & Curvature Tool (${_sc('tool_curvature')}) — Hover / Click for both tools'
          : (isTextGroup
              ? 'Horizontal Type Tool (${_sc('tool_text')}) & Vertical Type Tool (${_sc('tool_vertical_text')}) — Hover / Click for both'
              : (isShapeGroup
                  ? 'Shape Tool (${_sc('tool_shape')}) — Hover / Click for Rect, Circle, Arrows, Trees, Animals & Custom Shapes!'
                  : '${t.tip} (${t.key})'));

      final btnW = _toolbarTwoColumns ? 32.0 : 34.0;
      final btnH = _toolbarTwoColumns ? 28.0 : 28.0;

      return MouseRegion(
        onEnter: (_) {
          if (isPenGroup) {
            if (!_showPenFlyout || _showTextFlyout || _showShapeFlyout) {
              setState(() {
                _showPenFlyout = true;
                _showTextFlyout = false;
                _showShapeFlyout = false;
              });
            }
          } else if (isTextGroup) {
            if (!_showTextFlyout || _showPenFlyout || _showShapeFlyout) {
              setState(() {
                _showTextFlyout = true;
                _showPenFlyout = false;
                _showShapeFlyout = false;
              });
            }
          } else if (isShapeGroup) {
            if (!_showShapeFlyout || _showPenFlyout || _showTextFlyout) {
              setState(() {
                _showShapeFlyout = true;
                _showPenFlyout = false;
                _showTextFlyout = false;
              });
            }
          } else if (_showPenFlyout || _showTextFlyout || _showShapeFlyout) {
            setState(() {
              _showPenFlyout = false;
              _showTextFlyout = false;
              _showShapeFlyout = false;
            });
          }
        },
        child: Tooltip(
          message: effTip,
          child: GestureDetector(
            onSecondaryTap: isPenGroup
                ? () => setState(() {
                      _showPenFlyout = !_showPenFlyout;
                      _showTextFlyout = false;
                      _showShapeFlyout = false;
                    })
                : (isTextGroup
                    ? () => setState(() {
                          _showTextFlyout = !_showTextFlyout;
                          _showPenFlyout = false;
                          _showShapeFlyout = false;
                        })
                    : (isShapeGroup
                        ? () => setState(() {
                              _showShapeFlyout = !_showShapeFlyout;
                              _showPenFlyout = false;
                              _showTextFlyout = false;
                            })
                        : null)),
            child: InkWell(
              onTap: () {
                _studioFocusNode.requestFocus();
                if (isPenGroup) {
                  _selectTool(_lastPenSubTool, hideFlyout: false);
                  setState(() {
                    _showPenFlyout = !_showPenFlyout;
                    _showTextFlyout = false;
                    _showShapeFlyout = false;
                  });
                } else if (isTextGroup) {
                  _selectTool(_lastTextSubTool, hideFlyout: false);
                  setState(() {
                    _showTextFlyout = !_showTextFlyout;
                    _showPenFlyout = false;
                    _showShapeFlyout = false;
                  });
                } else if (isShapeGroup) {
                  _selectTool(PsTool.shape, hideFlyout: false);
                  setState(() {
                    _showShapeFlyout = !_showShapeFlyout;
                    _showPenFlyout = false;
                    _showTextFlyout = false;
                  });
                } else {
                  _selectTool(t.tool);
                }
              },
              borderRadius: BorderRadius.circular(5),
              child: Container(
                width: btnW,
                height: btnH,
                decoration: BoxDecoration(
                  color: isActive ? _proAccent.withAlpha(48) : Colors.transparent,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: isActive ? _proAccent : Colors.transparent,
                    width: 1.0,
                  ),
                ),
                child: Stack(
                  children: [
                    Center(
                      child: Icon(
                        effIcon,
                        size: 16.5,
                        color: isActive ? Colors.white : _proTextMuted,
                      ),
                    ),
                    if (hasFlyout)
                      const Positioned(
                        right: 2.0,
                        bottom: 2.0,
                        child: Icon(
                          Icons.signal_cellular_4_bar_rounded,
                          size: 6.0,
                          color: _proAccentLight,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Authentic Photoshop Swatch Colors:
    // In Mask Mode, Top-Left (Foreground) is ALWAYS the ACTIVE brush color (Black=Hide OR White=Reveal)
    // and pressing X / Swap physically moves the active color to the TOP-LEFT Foreground position!
    final Color fgDisplayColor = _editingMask
        ? (_maskBrushReveal ? Colors.white : Colors.black)
        : _activeColor;
    final Color bgDisplayColor = _editingMask
        ? (_maskBrushReveal ? Colors.black : Colors.white)
        : _secondaryColor;

    final double barWidth = _toolbarTwoColumns ? 76.0 : 46.0;

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: barWidth,
          padding: const EdgeInsets.only(top: 3, bottom: 6),
          decoration: const BoxDecoration(
            color: _proBgHeader,
          ),
          child: Column(
            children: [
              // Photoshop Top Double-Chevron Toggle (Switch 1-Column <-> 2-Column Stacked!)
              Tooltip(
                message: _toolbarTwoColumns
                    ? 'Switch to 1-Column Toolbar (or drag edge)'
                    : 'Expand to 2-Column Stacked Toolbar (show all tools at once!)',
                child: InkWell(
                  onTap: () =>
                      setState(() => _toolbarTwoColumns = !_toolbarTwoColumns),
                  borderRadius: BorderRadius.circular(3),
                  child: Container(
                    height: 16,
                    margin:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: _proBgCard,
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: _proBorderSubtle),
                    ),
                    child: Center(
                      child: Icon(
                        _toolbarTwoColumns
                            ? Icons.keyboard_double_arrow_left_rounded
                            : Icons.keyboard_double_arrow_right_rounded,
                        size: 12,
                        color: _proTextMuted,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 3),

              // Tools Grid (2-Column Stacked = ALL tools visible with zero scroll! 1-Column = narrow strip)
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: _toolbarTwoColumns
                      ? Wrap(
                          spacing: 3,
                          runSpacing: 3,
                          alignment: WrapAlignment.center,
                          children: [
                            for (final t in tools) buildToolButton(t),
                          ],
                        )
                      : Column(
                          children: [
                            for (final t in tools)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 3),
                                child: buildToolButton(t),
                              ),
                          ],
                        ),
                ),
              ),
              const Divider(height: 8),

              // Authentic Photoshop Overlapping Foreground (Top-Left) & Background (Bottom-Right) Swatches
              // Pressing X / Swap moves the selected color physically to Top-Left Foreground!
              SizedBox(
                width: 40,
                height: 38,
                child: Stack(
                  children: [
                    // Background Swatch (Bottom-Right, Behind)
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: Tooltip(
                        message: _editingMask
                            ? (_maskBrushReveal
                                ? 'Mask BLACK (Hide) — Click or press X to bring to Foreground'
                                : 'Mask WHITE (Reveal) — Click or press X to bring to Foreground')
                            : 'Background Color (${ColorUtils.toHex(_secondaryColor)}) — Click to pick • ${_sc('color_fill_background')} to Fill',
                        child: InkWell(
                          onTap: () {
                            if (_editingMask) {
                              setState(() {
                                _maskBrushReveal = !_maskBrushReveal;
                                _activeTool = PsTool.brush;
                                _statusText = _maskBrushReveal
                                    ? 'Mask Foreground: WHITE (Reveal / Restore)'
                                    : 'Mask Foreground: BLACK (Hide / Erase)';
                              });
                            } else {
                              _showPsColorPickerDialog(
                                title: 'Background Color',
                                initialColor: _secondaryColor,
                                onPicked: (c) => setState(() {
                                  _secondaryColor = c;
                                  _statusText =
                                      'Background Color: ${ColorUtils.toHex(c)}';
                                }),
                              );
                            }
                          },
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: bgDisplayColor,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: Colors.white54,
                                width: 1.3,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Foreground Swatch (Top-Left, On Top — ALWAYS the active color!)
                    Positioned(
                      left: 2,
                      top: 2,
                      child: Tooltip(
                        message: _editingMask
                            ? (_maskBrushReveal
                                ? 'Active Mask Brush: WHITE (Reveal) — Press X to swap to Black'
                                : 'Active Mask Brush: BLACK (Hide / Erase) — Press X to swap to White')
                            : 'Foreground Color (${ColorUtils.toHex(_activeColor)}) — Click to pick • ${_sc('color_fill_foreground')} to Fill',
                        child: InkWell(
                          onTap: () {
                            if (_editingMask) {
                              setState(() {
                                _activeTool = PsTool.brush;
                                _statusText = _maskBrushReveal
                                    ? 'Mask Foreground: WHITE (Reveal / Restore)'
                                    : 'Mask Foreground: BLACK (Hide / Erase)';
                              });
                            } else {
                              _showPsColorPickerDialog(
                                title: 'Foreground Color',
                                initialColor: _activeColor,
                                onPicked: (c) {
                                  setState(() {
                                    _activeColor = c;
                                    final sel = _selectedLayer;
                                    if (sel != null && !sel.locked) {
                                      if (sel.type == 'text') {
                                        sel.textColor = c;
                                        sel.textHasGradient = false;
                                      } else if (sel.type == 'shape') {
                                        sel.fillColor = c;
                                      }
                                    }
                                    _statusText =
                                        'Foreground Color: ${ColorUtils.toHex(c)}';
                                  });
                                  _scheduleCanvasTick();
                                },
                              );
                            }
                          },
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            width: 23,
                            height: 23,
                            decoration: BoxDecoration(
                              color: fgDisplayColor,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: _editingMask
                                    ? _proAccentLight
                                    : Colors.white,
                                width: 1.9,
                              ),
                              boxShadow: const [
                                BoxShadow(color: Colors.black87, blurRadius: 4),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),

              // Dedicated Photoshop Default (D) & Swap (X) Mini Controls
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Tooltip(
                    message: 'Default Black & White (${_sc('color_default_bw')})',
                    child: InkWell(
                      onTap: () => setState(() {
                        if (_editingMask) {
                          _maskBrushReveal = false;
                        } else {
                          _activeColor = const Color(0xFF000000);
                          _secondaryColor = const Color(0xFFFFFFFF);
                        }
                        _statusText = 'Reset to Default Black & White (D)';
                      }),
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        width: 19,
                        height: 17,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _proBgControl,
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: _proBorder),
                        ),
                        child: const Stack(
                          children: [
                            Positioned(
                              right: 2.5,
                              bottom: 2,
                              child: SizedBox(
                                width: 7.5,
                                height: 7.5,
                                child: ColoredBox(color: Colors.white),
                              ),
                            ),
                            Positioned(
                              left: 2.5,
                              top: 2,
                              child: SizedBox(
                                width: 7.5,
                                height: 7.5,
                                child: ColoredBox(color: Colors.black),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: 'Swap Foreground & Background (${_sc('color_swap')})',
                    child: InkWell(
                      onTap: () => setState(() {
                        if (_editingMask) {
                          _maskBrushReveal = !_maskBrushReveal;
                          _statusText = _maskBrushReveal
                              ? 'Mask Foreground: WHITE (Reveal)'
                              : 'Mask Foreground: BLACK (Hide)';
                        } else {
                          final tmp = _activeColor;
                          _activeColor = _secondaryColor;
                          _secondaryColor = tmp;
                          _statusText = 'Swapped Foreground & Background Colors (X)';
                        }
                      }),
                      borderRadius: BorderRadius.circular(3),
                      child: Container(
                        width: 19,
                        height: 17,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _proBgControl,
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: _proBorder),
                        ),
                        child: const Icon(
                          Icons.swap_horiz_rounded,
                          size: 12.5,
                          color: _proText,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_editingMask) ...[
                const SizedBox(height: 3),
                Text(
                  _maskBrushReveal ? 'REVEAL' : 'HIDE',
                  style: TextStyle(
                    fontSize: 7.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: _maskBrushReveal
                        ? const Color(0xFF4ADE80)
                        : const Color(0xFFFBBF24),
                  ),
                ),
              ],
            ],
          ),
        ),
        // Draggable Right Edge Handle: drag right to expand to 2 columns, drag left to collapse to 1 column!
        MouseRegion(
          cursor: SystemMouseCursors.resizeColumn,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: () =>
                setState(() => _toolbarTwoColumns = !_toolbarTwoColumns),
            onHorizontalDragUpdate: (d) {
              if (d.delta.dx > 2.5 && !_toolbarTwoColumns) {
                setState(() => _toolbarTwoColumns = true);
              } else if (d.delta.dx < -2.5 && _toolbarTwoColumns) {
                setState(() => _toolbarTwoColumns = false);
              }
            },
            child: Container(
              width: 4,
              decoration: const BoxDecoration(
                color: _proBgHeader,
                border: Border(right: BorderSide(color: _proBorder)),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCenterCanvas(StudioThemePalette th) {
    final activeHandleForCursor = _activeTransformHandle ?? _hoverTransformHandle;
    // Use 0ms Native Windows Hardware Cursors for ALL tools (eliminates software-cursor lag!)
    final MouseCursor cursor = activeHandleForCursor != null
        ? _cursorForTransformHandle(activeHandleForCursor)
        : switch (_activeTool) {
            PsTool.hand => _isHandDragging
                ? SystemMouseCursors.grabbing
                : SystemMouseCursors.grab,
            PsTool.move => SystemMouseCursors.basic,
            PsTool.text || PsTool.verticalText => SystemMouseCursors.text,
            PsTool.zoom => _shiftHeld
                ? SystemMouseCursors.zoomOut
                : SystemMouseCursors.zoomIn,
            PsTool.brush ||
            PsTool.eraser ||
            PsTool.marquee ||
            PsTool.magicWand ||
            PsTool.lasso ||
            PsTool.cloneStamp ||
            PsTool.spotHealing ||
            PsTool.paintBucket ||
            PsTool.blurBrush ||
            PsTool.dodge ||
            PsTool.burn ||
            PsTool.sponge ||
            PsTool.smudge ||
            PsTool.frame ||
            PsTool.measure ||
            PsTool.pen ||
            PsTool.curvature ||
            PsTool.shape ||
            PsTool.gradient ||
            PsTool.crop ||
            PsTool.eyedropper =>
              SystemMouseCursors.precise,
          };
    final bool showBrushRingOverlay = (_activeTool == PsTool.brush ||
            _activeTool == PsTool.eraser ||
            _activeTool == PsTool.cloneStamp ||
            _activeTool == PsTool.spotHealing ||
            _isExtraPixelBrushTool) &&
        activeHandleForCursor == null;

    final viewportWidget = LayoutBuilder(
      builder: (context, constraints) {
        final nextSize = Size(constraints.maxWidth, constraints.maxHeight);
        if (_viewportSize != nextSize) {
          _viewportSize = nextSize;
        }
        if (_autoFitPending && nextSize.width > 80 && nextSize.height > 80) {
          _autoFitPending = false;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _fitCanvasToViewport();
          });
        }

        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerSignal: (sig) {
            if (sig is PointerScrollEvent) {
              final zoomOut = sig.scrollDelta.dy > 0;
              _zoomAtScreenPoint(sig.localPosition, zoomOut: zoomOut);
            }
          },
          onPointerDown: (ev) {
            if (_splitCompareActive &&
                _beforeCompareImage != null &&
                (ev.buttons & kPrimaryMouseButton) != 0 &&
                _viewportSize.width > 40) {
              final divX = (_splitCompareFracNotifier.value * _viewportSize.width)
                  .clamp(20.0, _viewportSize.width - 20.0);
              if ((ev.localPosition.dx - divX).abs() <= 28.0) {
                _isDraggingSplitDivider = true;
                _splitCompareFracNotifier.value =
                    (ev.localPosition.dx / _viewportSize.width)
                        .clamp(0.02, 0.98);
                return;
              }
            }
            if ((ev.buttons & kPrimaryMouseButton) != 0 &&
                (_activeTool == PsTool.brush || _activeTool == PsTool.eraser)) {
              _startDirectBrushStroke(ev.localPosition);
            }
          },
          onPointerMove: (ev) {
            if (_isDraggingSplitDivider && _viewportSize.width > 40) {
              _splitCompareFracNotifier.value =
                  (ev.localPosition.dx / _viewportSize.width)
                      .clamp(0.02, 0.98);
              return;
            }
            if (_isDirectBrushing) {
              _moveDirectBrushStroke(ev.localPosition);
            }
          },
          onPointerUp: (_) {
            if (_isDraggingSplitDivider) {
              _isDraggingSplitDivider = false;
              return;
            }
            if (_isDirectBrushing) {
              _endDirectBrushStroke();
            }
          },
          onPointerCancel: (_) {
            if (_isDraggingSplitDivider) {
              _isDraggingSplitDivider = false;
              return;
            }
            if (_isDirectBrushing) {
              _endDirectBrushStroke();
            }
          },
          child: MouseRegion(
            cursor: cursor,
            onHover: (ev) {
              // ZERO-REBUILD cursor & ruler update (silky 60-120 FPS on Intel laptops!)
              _hoverCanvasPos = ev.localPosition;
              _cursorPosNotifier.value = ev.localPosition;

              // Detect hover on Free-Transform corner/edge/rotation handles (O(1) cached bounds!)
              if (_activeTransformHandle == null &&
                  (_activeTool == PsTool.move ||
                      _activeTool == PsTool.text ||
                      _activeTool == PsTool.verticalText)) {
                final sel = _selectedLayer;
                final hHit = sel == null
                    ? null
                    : _hitTestTransformHandle(sel, _screenToDoc(ev.localPosition));
                if (hHit != _hoverTransformHandle) {
                  setState(() => _hoverTransformHandle = hHit);
                }
              } else if (_activeTransformHandle == null &&
                  _hoverTransformHandle != null) {
                setState(() => _hoverTransformHandle = null);
              }

              final isPenOrCurve =
                  _activeTool == PsTool.pen || _activeTool == PsTool.curvature;
              if (isPenOrCurve && _penNodes.isNotEmpty && !_penPathClosed) {
                final docPt = _screenToDoc(ev.localPosition);
                final nearFirst = _penNodes.length >= 3 &&
                    (_penNodes.first.pos - docPt).distance <=
                        (22.0 / _zoom).clamp(10.0, 44.0);
                _penHoverDocPt = docPt;
                if (nearFirst != _penHoverClosesPath) {
                  setState(() => _penHoverClosesPath = nearFirst);
                } else {
                  _canvasTickNotifier.value++;
                }
              } else if (_penHoverClosesPath) {
                setState(() => _penHoverClosesPath = false);
              }
            },
            onExit: (_) {
              _hoverCanvasPos = null;
              _cursorPosNotifier.value = null;
              if (_penHoverClosesPath) {
                setState(() => _penHoverClosesPath = false);
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTapDown: (d) {
                final docPt = _screenToDoc(d.localPosition);
                final hit = _hitTestLayer(docPt);
                if (hit != null && hit.type == 'text' && !hit.locked) {
                  _openInlineCanvasTextEditor(hit, selectAll: true);
                }
              },
              onPanStart: _onCanvasPanStart,
              onPanUpdate: _onCanvasPanUpdate,
              onPanEnd: _onCanvasPanEnd,
              onTapUp: _onCanvasTapUp,
              onSecondaryTapUp: (d) {
                if (_activeTool == PsTool.zoom) {
                  _zoomAtScreenPoint(d.localPosition, zoomOut: true);
                }
              },
              child: Container(
                color: _proBgCanvas,
                child: Stack(
                  children: [
                    // Centered Zoomable & Pannable Document Surface (Isolated in RepaintBoundary!)
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: ClipRect(
                          child: Transform.translate(
                            offset: Offset(
                              (_viewportSize.width / 2) + _panOffset.dx,
                              (_viewportSize.height / 2) + _panOffset.dy,
                            ),
                            child: Transform.scale(
                              scale: _zoom,
                              alignment: Alignment.topLeft,
                              child: Transform.translate(
                                offset:
                                    Offset(-_docWidth / 2.0, -_docHeight / 2.0),
                                child: SizedBox(
                                  width: _docWidth.toDouble(),
                                  height: _docHeight.toDouble(),
                                  child: CustomPaint(
                                    size: Size(_docWidth.toDouble(),
                                        _docHeight.toDouble()),
                                    painter: _PsDocumentPainter(
                                      repaint: _canvasTickNotifier,
                                      docWidth: _docWidth,
                                      docHeight: _docHeight,
                                      layers: _layers,
                                      getActiveStroke: () => _activeStroke,
                                      getActiveStrokeLayerId: () =>
                                          _activeStrokeTargetLayerId ??
                                          _selectedLayerId,
                                      getActiveStrokeOnMask: () =>
                                          _activeStrokeTargetsMask ||
                                          _editingMask ||
                                          (_activeTool == PsTool.eraser &&
                                              (_selectedLayer?.type != 'paint')),
                                      showMaskOverlay: _showMaskOverlay,
                                      canvasBgMode: _canvasBgMode,
                                      canvasBgColor1: _canvasBgColor1,
                                      canvasBgColor2: _canvasBgColor2,
                                      canvasBgBlur: _canvasBgBlur,
                                      showCheckerboard: _showCheckerboard,
                                      colorMatrix: _buildGlobalColorMatrix(),
                                      vignette:
                                          _showBeforeOriginal ? 0.0 : _vignette,
                                      showBeforeOriginal: _showBeforeOriginal,
                                      selectedLayerId: _selectedLayerId,
                                      selectedLayerIds: _selectedLayerIds,
                                      inlineEditingTextLayerId:
                                          _inlineEditingTextLayerId,
                                      selectionRect: _selectionRect,
                                      marqueeIsEllipse: _marqueeIsEllipse,
                                      penNodes: _penNodes,
                                      penPathClosed: _penPathClosed,
                                      penSelectedNodeIdx: _penSelectedNodeIdx,
                                      getPenHoverPt: () => _penPathClosed
                                          ? null
                                          : _penHoverDocPt,
                                      penHoverClosesPath: _penHoverClosesPath,
                                      showGuides: _showGuides,
                                      hGuides: _hGuides,
                                      vGuides: _vGuides,
                                      showCropOverlay:
                                          _activeTool == PsTool.crop ||
                                              _cropTop > 0 ||
                                              _cropBottom > 0 ||
                                              _cropLeft > 0 ||
                                              _cropRight > 0,
                                      cropTop: _cropTop,
                                      cropBottom: _cropBottom,
                                      cropLeft: _cropLeft,
                                      cropRight: _cropRight,
                                      gradPreviewStart: _gradDragStart,
                                      gradPreviewEnd: _gradDragEnd,
                                      gradPreviewC1: _activeColor,
                                      gradPreviewC2: _secondaryColor,
                                      viewZoom: _zoom,
                                      perspectiveEditMode: _perspectiveEditMode,
                                      wandOverlayImage: _wandResult?.overlayImage,
                                      cloneSourceDocPt: _activeTool == PsTool.cloneStamp
                                          ? _cloneSourceDocPt
                                          : null,
                                      retouchLivePoints: _retouchLivePoints,
                                      retouchBrushRadius: _brushSize * 0.5,
                                      smartSnapX: _smartSnapX,
                                      smartSnapY: _smartSnapY,
                                      lassoPoints: _lassoPoints,
                                      lassoClosed: _lassoClosed,
                                      measureStartDoc: _measureStartDoc,
                                      measureEndDoc: _measureEndDoc,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // DIRECT ON-CANVAS INLINE TEXT EDITOR (Clean Photoshop Transparent Typing + Properly Fitted Toolbar!)
                    if (_inlineEditingTextLayerId != null)
                      ...() {
                        final editLayer = _layers
                            .where((l) =>
                                l.id == _inlineEditingTextLayerId &&
                                l.type == 'text')
                            .firstOrNull;
                        if (editLayer == null) return const <Widget>[];

                        final effSz = _getEffectiveLayerBoxSize(editLayer);
                        final screenCenter = Offset(
                          (_viewportSize.width / 2) +
                              _panOffset.dx +
                              (editLayer.x - _docWidth / 2.0) * _zoom,
                          (_viewportSize.height / 2) +
                              _panOffset.dy +
                              (editLayer.y - _docHeight / 2.0) * _zoom,
                        );
                        final boxW = (effSz.width * _zoom + 24.0)
                            .clamp(140.0, _viewportSize.width * 0.90);
                        final boxH = (effSz.height * _zoom + 16.0)
                            .clamp(38.0, _viewportSize.height * 0.80);
                        final scaledFontSz =
                            (editLayer.fontSize * editLayer.scale.abs() * _zoom)
                                .clamp(13.0, 220.0);

                        // Toolbar sits independently above the text box & is clamped inside viewport so it NEVER clips!
                        const double barW = 246.0;
                        final double barLeft = (screenCenter.dx - barW / 2.0)
                            .clamp(8.0, math.max(8.0, _viewportSize.width - barW - 8.0));
                        final double barTop = (screenCenter.dy - boxH / 2.0 - 38.0)
                            .clamp(8.0, math.max(8.0, _viewportSize.height - 80.0));

                        Widget txtBarBtn(String label, VoidCallback onTap,
                            {bool primary = false, bool danger = false}) {
                          return InkWell(
                            onTap: onTap,
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              height: 22,
                              padding: const EdgeInsets.symmetric(horizontal: 7),
                              decoration: BoxDecoration(
                                color: primary ? _proAccent : Colors.transparent,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Center(
                                widthFactor: 1.0,
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 9.8,
                                    fontWeight: primary
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: primary
                                        ? Colors.white
                                        : (danger ? _proDanger : _proText),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }

                        return <Widget>[
                          // 1. Clean Transparent WYSIWYG TextField Directly Over Canvas
                          Positioned(
                            left: screenCenter.dx - boxW / 2.0,
                            top: screenCenter.dy - boxH / 2.0,
                            width: boxW,
                            child: Transform.rotate(
                              angle: editLayer.rotationDeg * math.pi / 180.0,
                              child: Container(
                                constraints: BoxConstraints(minHeight: boxH),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.black.withAlpha(32),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: _proAccent,
                                    width: 1.2,
                                  ),
                                ),
                                child: TextSelectionTheme(
                                  data: TextSelectionThemeData(
                                    cursorColor: _proAccentLight,
                                    selectionColor: _proAccent.withAlpha(115),
                                    selectionHandleColor: _proAccent,
                                  ),
                                  child: TextField(
                                    controller: _textEditCtrl,
                                    focusNode: _inlineCanvasTextFocusNode,
                                    autofocus: true,
                                    maxLines: null,
                                    textAlign: editLayer.textAlign,
                                    textDirection: editLayer.isRtl
                                        ? TextDirection.rtl
                                        : TextDirection.ltr,
                                    cursorColor: _proAccentLight,
                                    cursorWidth: 2.0,
                                    style: TextStyle(
                                      fontSize: scaledFontSz,
                                      fontFamily: editLayer.fontFamily,
                                      fontWeight: editLayer.isBold
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                      fontStyle: editLayer.isItalic
                                          ? FontStyle.italic
                                          : FontStyle.normal,
                                      color: editLayer.textColor,
                                      height: editLayer.lineHeight
                                          .clamp(0.20, 4.0),
                                      letterSpacing: (editLayer.isRtl ||
                                              editLayer.isVertical)
                                          ? null
                                          : (editLayer.letterSpacing *
                                              editLayer.scale.abs() *
                                              _zoom),
                                      wordSpacing:
                                          editLayer.wordSpacing.abs() > 0.05
                                              ? (editLayer.wordSpacing *
                                                  editLayer.scale.abs() *
                                                  _zoom)
                                              : null,
                                    ),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      filled: false,
                                      fillColor: Colors.transparent,
                                      hoverColor: Colors.transparent,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      contentPadding: EdgeInsets.zero,
                                      hintText: 'Type here...',
                                      hintStyle: TextStyle(color: Colors.white38),
                                    ),
                                    onChanged: (v) {
                                      setState(() {
                                        editLayer.text = v;
                                        editLayer.name = v.trim().isEmpty
                                            ? 'Text'
                                            : (v.trim().length > 20
                                                ? '${v.trim().substring(0, 19)}…'
                                                : v.trim());
                                        if (RegExp(r'[\u0600-\u06FF]')
                                            .hasMatch(v)) {
                                          editLayer.isRtl = true;
                                        }
                                      });
                                      _scheduleCanvasTick();
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // 2. Independent Non-Clipping Floating Action Bar cleanly positioned above the text
                          Positioned(
                            left: barLeft,
                            top: barTop,
                            child: Container(
                              height: 30,
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(
                                color: _proBgHeader.withAlpha(246),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: _proBorder),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Colors.black54,
                                    blurRadius: 8,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  txtBarBtn('Select All', () {
                                    _textEditCtrl.selection = TextSelection(
                                      baseOffset: 0,
                                      extentOffset: _textEditCtrl.text.length,
                                    );
                                    _inlineCanvasTextFocusNode.requestFocus();
                                  }),
                                  Container(
                                      width: 1,
                                      height: 13,
                                      margin: const EdgeInsets.symmetric(
                                          horizontal: 2),
                                      color: _proBorder),
                                  txtBarBtn('Clear', () {
                                    _textEditCtrl.clear();
                                    setState(() {
                                      editLayer.text = '';
                                      editLayer.name = 'Text';
                                    });
                                    _inlineCanvasTextFocusNode.requestFocus();
                                  }),
                                  Container(
                                      width: 1,
                                      height: 13,
                                      margin: const EdgeInsets.symmetric(
                                          horizontal: 2),
                                      color: _proBorder),
                                  txtBarBtn(
                                    'Delete',
                                    () {
                                      _pushUndo('Delete Text Layer');
                                      setState(() {
                                        _layers.removeWhere(
                                            (l) => l.id == editLayer.id);
                                        _inlineEditingTextLayerId = null;
                                        if (_layers.isNotEmpty) {
                                          _setSingleLayerSelection(
                                              _layers.last.id);
                                        } else {
                                          _setSingleLayerSelection(null);
                                        }
                                      });
                                      _studioFocusNode.requestFocus();
                                      _scheduleCanvasTick();
                                    },
                                    danger: true,
                                  ),
                                  const SizedBox(width: 4),
                                  txtBarBtn(
                                    'Done',
                                    _commitInlineCanvasTextEditor,
                                    primary: true,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ];
                      }(),

                    // Lightweight Brush/Eraser Size Ring Overlay (All other tools use 0ms OS hardware cursor!)
                    // Live Photoshop Move Tool Rubber-Band Drag-Select Box (Works starting outside & inside canvas!)
                    if (_moveRubberBandStartScreen != null &&
                        _moveRubberBandEndScreen != null)
                      Builder(
                        builder: (_) {
                          final r = Rect.fromPoints(
                            _moveRubberBandStartScreen!,
                            _moveRubberBandEndScreen!,
                          );
                          return Positioned(
                            left: r.left,
                            top: r.top,
                            width: math.max(1.0, r.width),
                            height: math.max(1.0, r.height),
                            child: IgnorePointer(
                              child: Container(
                                decoration: BoxDecoration(
                                  color: _proAccent.withAlpha(36),
                                  border: Border.all(
                                    color: _proAccentLight,
                                    width: 1.2,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),

                    if (showBrushRingOverlay)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _PsToolCursorPainter(
                                cursorNotifier: _cursorPosNotifier,
                                tool: _activeTool,
                                brushRadiusPx: (_brushSize * _zoom / 2.0)
                                    .clamp(3.0, 2000.0),
                                brushHardness: _brushHardness,
                                activeColor: _editingMask
                                    ? (_maskBrushReveal
                                        ? Colors.white
                                        : Colors.black)
                                    : _activeColor,
                                secondaryColor: _secondaryColor,
                                editingMask: _editingMask,
                                maskBrushReveal: _maskBrushReveal,
                                marqueeIsEllipse: _marqueeIsEllipse,
                                shapeKind: _newShapeKind,
                                zoomOutMode: _shiftHeld,
                                penCloseHover: _penHoverClosesPath,
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Live Close-Path Hint Pill when hovering over Starting Anchor Point!
                    if (_penHoverClosesPath && !_penPathClosed)
                      Positioned(
                        top: 10,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF065F46).withAlpha(235),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: const Color(0xFF34D399)),
                            ),
                            child: const Text(
                              'Click Starting Anchor Point to Close Shape',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Closed Path Quick Action Bar right at Top-Center of Canvas
                    if (_penPathClosed && _penNodes.length >= 3)
                      Positioned(
                        top: 10,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F172A).withAlpha(242),
                              borderRadius: BorderRadius.circular(16),
                              border:
                                  Border.all(color: const Color(0xFF22D3EE)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.check_circle_rounded,
                                    size: 13, color: Color(0xFF4ADE80)),
                                const SizedBox(width: 5),
                                const Text(
                                  'Shape Closed:',
                                  style: TextStyle(
                                    fontSize: 10.2,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: _convertPenPathToVectorShape,
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2.5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF06B6D4),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Text(
                                      'Create Shape',
                                      style: TextStyle(
                                        fontSize: 9.8,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.black,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                InkWell(
                                  onTap: () => _applyPathOrSelectionAsMask(
                                      keepInside: true),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2.5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF10B981),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Text(
                                      'Mask Subject',
                                      style: TextStyle(
                                        fontSize: 9.8,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.black,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                InkWell(
                                  onTap: _clearPenPath,
                                  child: const Icon(Icons.close_rounded,
                                      size: 14, color: Colors.white60),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                    // Active Mask Mode Indicator Pill at Top-Center of Canvas
                    if (_editingMask && _selectedLayer != null)
                      Positioned(
                        top: 10,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 11, vertical: 4.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F172A).withAlpha(238),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: _maskBrushReveal
                                    ? const Color(0xFF4ADE80)
                                    : const Color(0xFFF59E0B),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.masks_rounded,
                                  size: 13,
                                  color: _maskBrushReveal
                                      ? const Color(0xFF4ADE80)
                                      : const Color(0xFFFBBF24),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'MASK MODE (${_selectedLayer!.name}): ${_maskBrushReveal ? "WHITE = Reveal" : "BLACK = Hide/Erase"}  •  Press X to Swap',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                    // BUTTER-SMOOTH 240Hz ZERO-REBUILD BEFORE / AFTER SPLIT SLIDER OVERLAY
                    if (_splitCompareActive && _beforeCompareImage != null)
                      Positioned.fill(
                        child: LayoutBuilder(
                          builder: (_, box) {
                            final beforeLayerWidget = RepaintBoundary(
                              child: Transform.translate(
                                offset: Offset(
                                  (_viewportSize.width / 2) + _panOffset.dx,
                                  (_viewportSize.height / 2) + _panOffset.dy,
                                ),
                                child: Transform.scale(
                                  scale: _zoom,
                                  alignment: Alignment.topLeft,
                                  child: Transform.translate(
                                    offset: Offset(
                                        -_docWidth / 2.0, -_docHeight / 2.0),
                                    child: RawImage(
                                      image: _beforeCompareImage,
                                      width: _docWidth.toDouble(),
                                      height: _docHeight.toDouble(),
                                      fit: BoxFit.fill,
                                    ),
                                  ),
                                ),
                              ),
                            );

                            return ValueListenableBuilder<double>(
                              valueListenable: _splitCompareFracNotifier,
                              child: beforeLayerWidget,
                              builder: (_, frac, cachedBefore) {
                                final divX = (frac * box.maxWidth)
                                    .clamp(20.0, box.maxWidth - 20.0);
                                return Stack(
                                  children: [
                                    // Left Clipped BEFORE Snapshot (GPU-cached child!)
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: ClipRect(
                                          clipper: _LeftSplitClipper(divX),
                                          child: cachedBefore!,
                                        ),
                                      ),
                                    ),
                                    // Wide Grab-Zone Vertical Split Line & Handle (driven by zero-lag top Listener!)
                                    Positioned(
                                      left: divX - 24,
                                      top: 0,
                                      bottom: 0,
                                      width: 48,
                                      child: MouseRegion(
                                        cursor: SystemMouseCursors.resizeColumn,
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            Container(
                                              width: 2.0,
                                              color: _proAccentLight,
                                            ),
                                            Container(
                                              width: 28,
                                              height: 28,
                                              decoration: BoxDecoration(
                                                color: _proBgHeader,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                    color: _proAccentLight,
                                                    width: 2.0),
                                                boxShadow: const [
                                                  BoxShadow(
                                                      color: Colors.black87,
                                                      blurRadius: 6),
                                                ],
                                              ),
                                              child: const Icon(
                                                Icons.compare_arrows_rounded,
                                                size: 15,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    // BEFORE Badge + 1-Click Refresh Snapshot Button
                                    Positioned(
                                      left: 12,
                                      top: 10,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withAlpha(185),
                                              borderRadius: BorderRadius.circular(5),
                                            ),
                                            child: const Text('BEFORE',
                                                style: TextStyle(
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFFFDE68A))),
                                          ),
                                          const SizedBox(width: 5),
                                          Tooltip(
                                            message: 'Snapshot current canvas as Before reference',
                                            child: InkWell(
                                              onTap: () =>
                                                  _captureBeforeCompareSnapshot(),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withAlpha(185),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                  border: Border.all(
                                                      color: _proBorder),
                                                ),
                                                child: const Text('Set Before',
                                                    style: TextStyle(
                                                        fontSize: 8.8,
                                                        color: _proTextMuted)),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    // AFTER Badge + Close Split Button
                                    Positioned(
                                      right: 12,
                                      top: 10,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withAlpha(185),
                                              borderRadius: BorderRadius.circular(5),
                                            ),
                                            child: const Text('AFTER',
                                                style: TextStyle(
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFF4ADE80))),
                                          ),
                                          const SizedBox(width: 5),
                                          InkWell(
                                            onTap: () => setState(() {
                                              _splitCompareActive = false;
                                              _isDraggingSplitDivider = false;
                                            }),
                                            child: Container(
                                              padding: const EdgeInsets.all(3),
                                              decoration: BoxDecoration(
                                                color: Colors.black.withAlpha(200),
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Icon(
                                                  Icons.close_rounded,
                                                  size: 13,
                                                  color: Colors.white),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                );
                              },
                            );
                          },
                        ),
                      ),

                    // SIMPLE PHOTOSHOP CONTEXTUAL TASKBAR (Includes Embedded Gemini AI Generate / Edit Prompt!)
                    if (true)
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 36,
                        child: Center(
                          child: _showContextualBar
                              ? SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: _buildContextualFloatingAiBar(th),
                                )
                              : InkWell(
                                  onTap: () =>
                                      setState(() => _showContextualBar = true),
                                  borderRadius: BorderRadius.circular(5),
                                  child: Container(
                                    height: 24,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                    decoration: BoxDecoration(
                                      color: _proBgHeader.withAlpha(220),
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(color: _proBorder),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.tune_rounded,
                                            size: 12, color: _proTextMuted),
                                        SizedBox(width: 4),
                                        Text('Quick Actions',
                                            style: TextStyle(
                                                fontSize: 9.5,
                                                color: _proTextMuted)),
                                      ],
                                    ),
                                  ),
                                ),
                        ),
                      ),

                    // Bottom Compact Status Strip inside Canvas
                    Positioned(
                      left: 10,
                      bottom: 8,
                      right: 10,
                      child: Row(
                        children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: th.bgPanel.withAlpha(225),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: th.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_isBusy) ...[
                                    const SizedBox(
                                      width: 11,
                                      height: 11,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 1.8,
                                        color: Color(0xFF22D3EE),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  Flexible(
                                    child: Text(
                                      _statusText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: Colors.white70,
                                      ),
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
          ),
        );
      },
    );

    if (!_showRulers) return viewportWidget;

    double snapGuideCoord(double raw, int maxDim) {
      final thresh = (8.0 / _zoom).clamp(3.0, 20.0);
      for (final target in [0.0, maxDim * 0.25, maxDim * 0.5, maxDim * 0.75, maxDim.toDouble()]) {
        if ((raw - target).abs() <= thresh) return target;
      }
      return raw;
    }

    // Wrap viewport with Full Photoshop-Style Top, Left & Bottom Interactive Rulers!
    // Pull Horizontal Guides from Top OR Bottom, and Vertical Guides from Left!
    return Column(
      children: [
        // TOP ROW: Origin Corner Box + Top Horizontal Pixel Ruler
        SizedBox(
          height: _rulerThickness,
          child: Row(
            children: [
              Tooltip(
                message:
                    'Click = Toggle Guides (Ctrl+;) • Double-Click = Add 50% Center Crosshair',
                child: GestureDetector(
                  onTap: () => setState(() => _showGuides = !_showGuides),
                  onDoubleTap: _addCenterCrosshairGuides,
                  child: Container(
                    width: _rulerThickness,
                    height: _rulerThickness,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E2433),
                      border: Border(
                        right: BorderSide(color: th.borderStrong),
                        bottom: BorderSide(color: th.borderStrong),
                      ),
                    ),
                    child: Icon(
                      Icons.straighten_rounded,
                      size: 7.0,
                      color: _showGuides
                          ? const Color(0xFF22D3EE)
                          : Colors.white38,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Tooltip(
                  message:
                      'Drag DOWN from Top Ruler to pull a Horizontal Guide • Double-click to add Guide',
                  waitDuration: const Duration(milliseconds: 900),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeRow,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onDoubleTap: _showAddNewGuideDialog,
                      onPanStart: (d) {
                        if (_lockGuides) {
                          _setStatus('Guides are locked — unlock to add/move.');
                          return;
                        }
                        final docPt = _screenToDoc(Offset(d.localPosition.dx, 0));
                        setState(() {
                          _showGuides = true;
                          _hGuides.add(docPt.dy.clamp(0.0, _docHeight.toDouble()));
                          _draggingGuide = (
                            isHorizontal: true,
                            index: _hGuides.length - 1,
                          );
                        });
                        _scheduleCanvasTick();
                      },
                      onPanUpdate: (d) {
                        if (_draggingGuide == null || !_draggingGuide!.isHorizontal) {
                          return;
                        }
                        final yInViewport = d.localPosition.dy - _rulerThickness;
                        final rawDoc = _screenToDoc(
                            Offset(d.localPosition.dx, yInViewport));
                        final snappedY = snapGuideCoord(rawDoc.dy, _docHeight);
                        final pct = ((snappedY / math.max(1, _docHeight)) * 100).round();
                        setState(() {
                          _hGuides[_draggingGuide!.index] = snappedY;
                          _statusText =
                              'Horizontal Guide: ${snappedY.round()}px ($pct%) — release to place';
                        });
                        _scheduleCanvasTick();
                      },
                      onPanEnd: (_) {
                        if (_draggingGuide != null && _draggingGuide!.isHorizontal) {
                          final idx = _draggingGuide!.index;
                          setState(() {
                            if (idx < _hGuides.length &&
                                (_hGuides[idx] < -12 ||
                                    _hGuides[idx] > _docHeight + 12)) {
                              _hGuides.removeAt(idx);
                            }
                            _draggingGuide = null;
                          });
                          _scheduleCanvasTick();
                        }
                      },
                      child: ClipRect(
                        child: Container(
                          width: double.infinity,
                          height: double.infinity,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1A202E),
                            border: Border(
                                bottom: BorderSide(color: th.borderStrong)),
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RepaintBoundary(
                                child: CustomPaint(
                                  size: Size.infinite,
                                  painter: _PsRulerPainter(
                                    isHorizontal: true,
                                    docSize: _docWidth,
                                    viewportSpan: _viewportSize.width,
                                    zoom: _zoom,
                                    panOffset: _panOffset.dx,
                                  ),
                                ),
                              ),
                              IgnorePointer(
                                child: CustomPaint(
                                  size: Size.infinite,
                                  painter: _PsRulerTrackerPainter(
                                    isHorizontal: true,
                                    cursorNotifier: _cursorPosNotifier,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // MIDDLE ROW: Left Vertical Pixel Ruler + Main Canvas Viewport
        Expanded(
          child: Row(
            children: [
              SizedBox(
                width: _rulerThickness,
                height: double.infinity,
                child: Tooltip(
                  message:
                      'Drag RIGHT from Left Ruler to pull a Vertical Guide • Double-click to add Guide',
                  waitDuration: const Duration(milliseconds: 900),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onDoubleTap: _showAddNewGuideDialog,
                      onPanStart: (d) {
                        if (_lockGuides) {
                          _setStatus('Guides are locked — unlock to add/move.');
                          return;
                        }
                        final docPt = _screenToDoc(Offset(0, d.localPosition.dy));
                        setState(() {
                          _showGuides = true;
                          _vGuides.add(docPt.dx.clamp(0.0, _docWidth.toDouble()));
                          _draggingGuide = (
                            isHorizontal: false,
                            index: _vGuides.length - 1,
                          );
                        });
                        _scheduleCanvasTick();
                      },
                      onPanUpdate: (d) {
                        if (_draggingGuide == null || _draggingGuide!.isHorizontal) {
                          return;
                        }
                        final xInViewport = d.localPosition.dx - _rulerThickness;
                        final rawDoc = _screenToDoc(
                            Offset(xInViewport, d.localPosition.dy));
                        final snappedX = snapGuideCoord(rawDoc.dx, _docWidth);
                        final pct = ((snappedX / math.max(1, _docWidth)) * 100).round();
                        setState(() {
                          _vGuides[_draggingGuide!.index] = snappedX;
                          _statusText =
                              'Vertical Guide: ${snappedX.round()}px ($pct%) — release to place';
                        });
                        _scheduleCanvasTick();
                      },
                      onPanEnd: (_) {
                        if (_draggingGuide != null && !_draggingGuide!.isHorizontal) {
                          final idx = _draggingGuide!.index;
                          setState(() {
                            if (idx < _vGuides.length &&
                                (_vGuides[idx] < -12 ||
                                    _vGuides[idx] > _docWidth + 12)) {
                              _vGuides.removeAt(idx);
                            }
                            _draggingGuide = null;
                          });
                          _scheduleCanvasTick();
                        }
                      },
                      child: ClipRect(
                        child: Container(
                          width: double.infinity,
                          height: double.infinity,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1A202E),
                            border: Border(
                                right: BorderSide(color: th.borderStrong)),
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RepaintBoundary(
                                child: CustomPaint(
                                  size: Size.infinite,
                                  painter: _PsRulerPainter(
                                    isHorizontal: false,
                                    docSize: _docHeight,
                                    viewportSpan: _viewportSize.height,
                                    zoom: _zoom,
                                    panOffset: _panOffset.dy,
                                  ),
                                ),
                              ),
                              IgnorePointer(
                                child: CustomPaint(
                                  size: Size.infinite,
                                  painter: _PsRulerTrackerPainter(
                                    isHorizontal: false,
                                    cursorNotifier: _cursorPosNotifier,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(child: viewportWidget),
            ],
          ),
        ),

        // BOTTOM GUIDE-PULL RULER STRIP (Ultra-Slim 6px!)
        SizedBox(
          height: 6,
          child: Row(
            children: [
              Container(
                width: _rulerThickness,
                height: 6,
                decoration: BoxDecoration(
                  color: const Color(0xFF1E2433),
                  border: Border(
                    top: BorderSide(color: th.border),
                    right: BorderSide(color: th.borderStrong),
                  ),
                ),
              ),
              Expanded(
                child: Tooltip(
                  message: 'Drag UP from Bottom Ruler to pull a Horizontal Guide',
                  waitDuration: const Duration(milliseconds: 900),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeRow,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (d) {
                        if (_lockGuides) {
                          _setStatus('Guides are locked — unlock to add/move.');
                          return;
                        }
                        final docPt = _screenToDoc(
                            Offset(d.localPosition.dx, _viewportSize.height));
                        setState(() {
                          _showGuides = true;
                          _hGuides.add(docPt.dy.clamp(0.0, _docHeight.toDouble()));
                          _draggingGuide = (
                            isHorizontal: true,
                            index: _hGuides.length - 1,
                          );
                        });
                        _scheduleCanvasTick();
                      },
                      onPanUpdate: (d) {
                        if (_draggingGuide == null || !_draggingGuide!.isHorizontal) {
                          return;
                        }
                        final yInViewport = _viewportSize.height + d.localPosition.dy;
                        final rawDoc = _screenToDoc(
                            Offset(d.localPosition.dx, yInViewport));
                        final snappedY = snapGuideCoord(rawDoc.dy, _docHeight);
                        final pct = ((snappedY / math.max(1, _docHeight)) * 100).round();
                        setState(() {
                          _hGuides[_draggingGuide!.index] = snappedY;
                          _statusText =
                              'Horizontal Guide: ${snappedY.round()}px ($pct%) — release to place';
                        });
                        _scheduleCanvasTick();
                      },
                      onPanEnd: (_) {
                        if (_draggingGuide != null && _draggingGuide!.isHorizontal) {
                          final idx = _draggingGuide!.index;
                          setState(() {
                            if (idx < _hGuides.length &&
                                (_hGuides[idx] < -12 ||
                                    _hGuides[idx] > _docHeight + 12)) {
                              _hGuides.removeAt(idx);
                            }
                            _draggingGuide = null;
                          });
                          _scheduleCanvasTick();
                        }
                      },
                      child: ClipRect(
                        child: Container(
                          width: double.infinity,
                          height: double.infinity,
                          decoration: BoxDecoration(
                            color: const Color(0xFF151B28),
                            border: Border(top: BorderSide(color: th.border)),
                          ),
                          child: RepaintBoundary(
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: _PsRulerPainter(
                                isHorizontal: true,
                                docSize: _docWidth,
                                viewportSpan: _viewportSize.width,
                                zoom: _zoom,
                                panOffset: _panOffset.dx,
                                compactBottom: true,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _miniSlider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged, {
    String? suffix,
    Color activeColor = _proAccent,
    bool recordUndo = true,
  }) {
    final valStr = suffix == '%'
        ? '${(value * 100).round()}%'
        : '${value.toStringAsFixed(value.abs() < 10 && suffix != 'px' ? 2 : 0)}${suffix ?? ''}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: SizedBox(
        height: 22,
        child: Row(
          children: [
            SizedBox(
              width: 72,
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.2, color: _proTextMuted),
              ),
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.0,
                  activeTrackColor: _proAccent,
                  inactiveTrackColor: const Color(0xFF3A3E48),
                  thumbColor: const Color(0xFFF3F4F6),
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 4.5),
                  overlayShape: SliderComponentShape.noOverlay,
                ),
                child: Slider(
                  value: value.clamp(min, max),
                  min: min,
                  max: max,
                  onChangeStart: recordUndo
                      ? (_) => _pushUndo('Adjust $label')
                      : null,
                  onChanged: onChanged,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              width: 50,
              height: 20,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: _proBgHeader,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: _proBorderSubtle),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  valStr,
                  style: const TextStyle(
                    fontSize: 9.8,
                    fontFamily: 'Consolas',
                    color: _proText,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRightToolsTab(StudioThemePalette th) {
    final sel = _selectedLayer;
    final imgTarget = _targetImageLayer;
    final maskTarget = sel ?? imgTarget;

    final activeHeaderLabel = (_activeTool == PsTool.text || sel?.type == 'text')
        ? 'TYPE LAYER PROPERTIES'
        : 'PROPERTIES • ${_activeTool.name.toUpperCase()} TOOL';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. ACTIVE TOOL / LAYER PROPERTIES ALWAYS AT THE VERY TOP (Photoshop Style!)
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _proBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    (_activeTool == PsTool.text || sel?.type == 'text')
                        ? Icons.title_rounded
                        : Icons.tune_rounded,
                    size: 14,
                    color: const Color(0xFF22D3EE),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      activeHeaderLabel,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.4,
                        color: _proText,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              // BRUSH, ERASER & NON-DESTRUCTIVE MASK CONTROLS (Unlimited Size + Hardness + Flow!)
              if (_activeTool == PsTool.brush || _activeTool == PsTool.eraser) ...[
                if (sel != null && sel.hasMask && sel.type != 'paint') ...[
                  Container(
                    padding: const EdgeInsets.all(6),
                    margin: const EdgeInsets.only(bottom: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: _maskBrushReveal
                            ? const Color(0xFF10B981).withAlpha(140)
                            : const Color(0xFFF59E0B).withAlpha(150),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                label: const Center(
                                  child: Text('Hide / Erase (Black)',
                                      style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold)),
                                ),
                                selected: !_maskBrushReveal,
                                selectedColor: _proAccent,
                                onSelected: (_) => setState(() {
                                  _editingMask = true;
                                  _maskBrushReveal = false;
                                  _activeTool = PsTool.brush;
                                  _statusText =
                                      'Mask Brush: BLACK (Hide / Erase) — rub on canvas to hide!';
                                }),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: ChoiceChip(
                                label: const Center(
                                  child: Text('Reveal (White)',
                                      style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold)),
                                ),
                                selected: _maskBrushReveal,
                                selectedColor: _proAccent,
                                onSelected: (_) => setState(() {
                                  _editingMask = true;
                                  _maskBrushReveal = true;
                                  _activeTool = PsTool.brush;
                                  _statusText =
                                      'Mask Brush: WHITE (Reveal) — rub on canvas to restore!';
                                }),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        StudioCompactToggle(
                          label: 'Show Red Mask Overlay (\\)',
                          value: _showMaskOverlay,
                          activeColor: const Color(0xFFEF4444),
                          onChanged: (v) {
                            setState(() => _showMaskOverlay = v);
                            _canvasTickNotifier.value++;
                          },
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () {
                                  _pushUndo();
                                  setState(() {
                                    sel.maskInverted = !sel.maskInverted;
                                    sel.invalidateMaskCache();
                                  });
                                  _canvasTickNotifier.value++;
                                },
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 24),
                                  padding: EdgeInsets.zero,
                                ),
                                child: const Text('Invert Mask',
                                    style: TextStyle(fontSize: 9.2)),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () {
                                  _pushUndo();
                                  setState(() { sel.maskStrokes.clear(); sel.invalidateMaskCache(); });
                                  _canvasTickNotifier.value++;
                                },
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 24),
                                  padding: EdgeInsets.zero,
                                ),
                                child: const Text('Reset Mask',
                                    style: TextStyle(fontSize: 9.2)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],

                // UNLIMITED BRUSH SIZE (Slider 1..1500px + Direct Custom PX Input up to 3000px + Quick Pills!)
                Row(
                  children: [
                    const SizedBox(
                      width: 64,
                      child: Text('Size',
                          style: TextStyle(fontSize: 10.2, color: Colors.white70)),
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2.4,
                          thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5.0),
                          overlayShape: SliderComponentShape.noOverlay,
                        ),
                        child: Slider(
                          value: _brushSize.clamp(1.0, 1500.0),
                          min: 1.0,
                          max: 1500.0,
                          activeColor: const Color(0xFF06B6D4),
                          onChanged: (v) => _setBrushSize(v),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    SizedBox(
                      width: 58,
                      height: 24,
                      child: TextField(
                        controller: _brushSizeCtrl,
                        focusNode: _brushSizeFocusNode,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 10.2,
                          fontFamily: 'Consolas',
                          color: Color(0xFF67E8F9),
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          suffixText: 'px',
                          suffixStyle:
                              TextStyle(fontSize: 8.5, color: Colors.white38),
                          contentPadding:
                              EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                        ),
                        onSubmitted: (raw) {
                          final v = double.tryParse(raw.trim());
                          if (v != null) _setBrushSize(v);
                          _studioFocusNode.requestFocus();
                        },
                        onChanged: (raw) {
                          final v = double.tryParse(raw.trim());
                          if (v != null && v >= 1 && v <= 3000) {
                            setState(() => _brushSize = v);
                            _cursorPosNotifier.value = _cursorPosNotifier.value;
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  runSpacing: 3,
                  children: [
                    for (final sz in const [20, 80, 200, 500, 1000])
                      InkWell(
                        onTap: () => _setBrushSize(sz.toDouble()),
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: (_brushSize - sz).abs() < 4
                                ? const Color(0xFF06B6D4).withAlpha(50)
                                : th.bgSurface,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: (_brushSize - sz).abs() < 4
                                  ? const Color(0xFF22D3EE)
                                  : th.border,
                            ),
                          ),
                          child: Text('${sz}px',
                              style: const TextStyle(
                                  fontSize: 8.8,
                                  fontFamily: 'Consolas',
                                  color: Colors.white70)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 7),

                // PHOTOSHOP BRUSH HARDNESS (0% = Soft Gradual Rub, 100% = Hard 1-Swipe Complete Remove!)
                _miniSlider(
                  'Hardness',
                  _brushHardness,
                  0.0,
                  1.0,
                  (v) {
                    _PsBrushSpriteCache.prewarm(v);
                    setState(() => _brushHardness = v);
                  },
                  suffix: '%',
                  activeColor: const Color(0xFFF59E0B),
                ),
                Row(
                  children: [
                    for (final hp in const [
                      (0.0, '0% Soft'),
                      (0.5, '50% Med'),
                      (1.0, '100% Hard'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: InkWell(
                            onTap: () => setState(() => _brushHardness = hp.$1),
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: (_brushHardness - hp.$1).abs() < 0.04
                                    ? const Color(0xFFF59E0B).withAlpha(55)
                                    : th.bgSurface,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: (_brushHardness - hp.$1).abs() < 0.04
                                      ? const Color(0xFFFBBF24)
                                      : th.border,
                                ),
                              ),
                              child: Text(hp.$2,
                                  style: const TextStyle(
                                      fontSize: 8.8,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white70)),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),

                _miniSlider('Opacity', _brushOpacity, 0.05, 1.0,
                    (v) => setState(() => _brushOpacity = v),
                    suffix: '%'),
                _miniSlider('Flow', _brushFlow, 0.10, 1.0,
                    (v) => setState(() => _brushFlow = v),
                    suffix: '%', activeColor: const Color(0xFFA855F7)),
                if (!_editingMask &&
                    !(sel != null && sel.hasMask && sel.type != 'paint') &&
                    _activeTool == PsTool.brush)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: StudioColorSwatchButton(
                      label: 'Brush Color',
                      color: _activeColor,
                      onColorPicked: (c) => setState(() => _activeColor = c),
                    ),
                  ),
              ],

              // PEN TOOL (P) & CURVATURE PEN TOOL (Shift+P) CONTROLS
              if (_activeTool == PsTool.pen || _activeTool == PsTool.curvature) ...[
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(
                            child: Text('Pen (P)', style: TextStyle(fontSize: 9.8))),
                        selected: _activeTool == PsTool.pen,
                        selectedColor: _proAccent,
                        onSelected: (_) => setState(() {
                          _activeTool = PsTool.pen;
                          _lastPenSubTool = PsTool.pen;
                        }),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(
                            child: Text('Curvature (Shift+P)',
                                style: TextStyle(fontSize: 9.5))),
                        selected: _activeTool == PsTool.curvature,
                        selectedColor: _proAccent,
                        onSelected: (_) => setState(() {
                          _activeTool = PsTool.curvature;
                          _lastPenSubTool = PsTool.curvature;
                        }),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  _activeTool == PsTool.curvature
                      ? 'Curvature (${_penNodes.length} pts • ${_penPathClosed ? "CLOSED" : "Open"}): Drag any edge to bend smoothly • Click green start anchor to close!'
                      : 'Pen (${_penNodes.length} pts • ${_penPathClosed ? "CLOSED" : "Open"}): Click=Corner, Drag=Curve • Click green start anchor to close!',
                  style: const TextStyle(fontSize: 9.6, color: Colors.white60),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _penNodes.length < 3
                            ? null
                            : () => _applyPathOrSelectionAsMask(keepInside: true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _proAccent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        child: const Text('Mask Keep Inside',
                            style: TextStyle(
                                fontSize: 9.8, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _penNodes.length < 3
                            ? null
                            : () => _applyPathOrSelectionAsMask(keepInside: false),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        child: const Text('Cut Out Inside',
                            style: TextStyle(fontSize: 9.8)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _penNodes.length < 3
                            ? null
                            : _convertPenPathToVectorShape,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF06B6D4),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        child: const Text('Create Shape',
                            style: TextStyle(
                                fontSize: 9.8, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    if (_penNodes.length >= 3 && !_penPathClosed)
                      OutlinedButton(
                        onPressed: () => setState(() {
                          _penPathClosed = true;
                          _statusText = 'Path Closed!';
                        }),
                        child: const Text('Close',
                            style: TextStyle(fontSize: 9.6)),
                      ),
                    const SizedBox(width: 4),
                    OutlinedButton(
                      onPressed: _penNodes.isEmpty ? null : _clearPenPath,
                      child: const Text('New', style: TextStyle(fontSize: 9.6)),
                    ),
                  ],
                ),
              ],

              // MARQUEE SELECTION TOOL CONTROLS
              if (_activeTool == PsTool.marquee) ...[
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(
                            child: Text('Rectangle', style: TextStyle(fontSize: 10))),
                        selected: !_marqueeIsEllipse,
                        onSelected: (_) =>
                            setState(() => _marqueeIsEllipse = false),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(
                            child: Text('Ellipse', style: TextStyle(fontSize: 10))),
                        selected: _marqueeIsEllipse,
                        onSelected: (_) =>
                            setState(() => _marqueeIsEllipse = true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _selectionRect == null
                            ? null
                            : () => _applyPathOrSelectionAsMask(keepInside: true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF06B6D4),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        child: const Text('Mask Inside',
                            style: TextStyle(fontSize: 9.8, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _selectionRect == null
                            ? null
                            : () => _applyPathOrSelectionAsMask(keepInside: false),
                        child: const Text('Hide Inside',
                            style: TextStyle(fontSize: 9.8)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Clear Selection',
                      visualDensity: VisualDensity.compact,
                      onPressed: _selectionRect == null
                          ? null
                          : () => setState(() => _selectionRect = null),
                      icon: const Icon(Icons.close_rounded, size: 15),
                    ),
                  ],
                ),
              ],

              // SHAPE TOOL CONTROLS (Fill, Stroke, Corner Radius, Shape Kind)
              if (_activeTool == PsTool.shape ||
                  (sel != null && sel.type == 'shape')) ...[
                // Photoshop Custom Shapes Category Tabs (Basic, Arrows, Nature & Trees, Animals, Badges)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final cat in PsCustomShapesLibrary.categories)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: InkWell(
                            onTap: () =>
                                setState(() => _shapeCategoryFilter = cat),
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: _shapeCategoryFilter == cat
                                    ? _proAccent
                                    : _proBgControl,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: _shapeCategoryFilter == cat
                                      ? _proAccent
                                      : _proBorder,
                                ),
                              ),
                              child: Text(
                                cat,
                                style: TextStyle(
                                  fontSize: 8.8,
                                  fontWeight: FontWeight.w600,
                                  color: _shapeCategoryFilter == cat
                                      ? Colors.white
                                      : _proTextMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                // Visual Silhouette Grid of 38 Photoshop Custom Shapes (Trees, Animals, Arrows, Stars, Badges!)
                Builder(
                  builder: (_) {
                    final curKind = sel?.type == 'shape'
                        ? sel!.shapeKind
                        : _newShapeKind;
                    final filtered = _shapeCategoryFilter == 'All'
                        ? PsCustomShapesLibrary.allShapes
                        : PsCustomShapesLibrary.allShapes
                            .where((s) => s.category == _shapeCategoryFilter)
                            .toList();
                    return ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 168),
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            for (final sp in filtered)
                              Tooltip(
                                message: '${sp.label} (${sp.category})',
                                child: InkWell(
                                  onTap: () {
                                    setState(() {
                                      _newShapeKind = sp.id;
                                      if (sel != null && sel.type == 'shape') {
                                        _pushUndo('Shape: ${sp.label}');
                                        sel.shapeKind = sp.id;
                                      }
                                    });
                                    _scheduleCanvasTick();
                                  },
                                  borderRadius: BorderRadius.circular(5),
                                  child: Container(
                                    width: 44,
                                    height: 40,
                                    padding: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(
                                      color: curKind == sp.id
                                          ? _proAccent.withAlpha(55)
                                          : _proBgHeader,
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(
                                        color: curKind == sp.id
                                            ? _proAccentLight
                                            : _proBorder,
                                      ),
                                    ),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        PsCustomShapeThumb(
                                          shapeKind: sp.id,
                                          size: 20,
                                          color: curKind == sp.id
                                              ? Colors.white
                                              : _proTextMuted,
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          sp.label.split(' ').first,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 7.2,
                                              color: _proTextDim),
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
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Fill',
                        color: sel?.type == 'shape' ? sel!.fillColor : _activeColor,
                        onColorPicked: (c) => setState(() {
                          _activeColor = c;
                          if (sel != null && sel.type == 'shape') {
                            _pushUndo();
                            sel.fillColor = c;
                            sel.hasFill = true;
                          }
                        }),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Stroke',
                        color: sel?.type == 'shape'
                            ? sel!.strokeColor
                            : _secondaryColor,
                        onColorPicked: (c) => setState(() {
                          _secondaryColor = c;
                          if (sel != null && sel.type == 'shape') {
                            _pushUndo();
                            sel.strokeColor = c;
                          }
                        }),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                _miniSlider(
                  'Stroke W',
                  sel?.type == 'shape' ? sel!.strokeWidth : _newShapeStrokeWidth,
                  0,
                  40,
                  (v) => setState(() {
                    _newShapeStrokeWidth = v;
                    if (sel != null && sel.type == 'shape') sel.strokeWidth = v;
                  }),
                  suffix: 'px',
                ),
                _miniSlider(
                  'Radius',
                  sel?.type == 'shape' ? sel!.cornerRadius : _newShapeCornerRadius,
                  0,
                  180,
                  (v) => setState(() {
                    _newShapeCornerRadius = v;
                    if (sel != null && sel.type == 'shape') sel.cornerRadius = v;
                  }),
                  suffix: 'px',
                ),
                if (_activeTool == PsTool.shape)
                  ElevatedButton.icon(
                    onPressed: () => _addShapeLayer(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _proAccent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 14),
                    label: const Text('Insert Shape Layer (or Drag on Canvas)',
                        style: TextStyle(fontSize: 9.8, fontWeight: FontWeight.bold)),
                  ),
              ],

              // GRADIENT TOOL CONTROLS
              if (_activeTool == PsTool.gradient ||
                  (sel != null && sel.type == 'gradient')) ...[
                const Text(
                  'Drag on canvas from Start to End to draw gradient!',
                  style: TextStyle(fontSize: 9.8, color: Colors.white60),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Color 1',
                        color: sel?.type == 'gradient'
                            ? sel!.gradColor1
                            : _activeColor,
                        onColorPicked: (c) => setState(() {
                          _activeColor = c;
                          if (sel != null && sel.type == 'gradient') {
                            sel.gradColor1 = c;
                          }
                        }),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Color 2',
                        color: sel?.type == 'gradient'
                            ? sel!.gradColor2
                            : _secondaryColor,
                        onColorPicked: (c) => setState(() {
                          _secondaryColor = c;
                          if (sel != null && sel.type == 'gradient') {
                            sel.gradColor2 = c;
                          }
                        }),
                      ),
                    ),
                  ],
                ),
                if (sel != null && sel.type == 'gradient') ...[
                  const SizedBox(height: 4),
                  StudioCompactToggle(
                    label: 'Radial Gradient (Circle)',
                    value: sel.gradIsRadial,
                    onChanged: (v) => setState(() => sel.gradIsRadial = v),
                  ),
                ],
              ],

              // COMPLETE PHOTOSHOP TYPE LAYER PROPERTIES (Character + Type Options + Curve/Warp + Paragraph + Fonts!)
              if (_activeTool == PsTool.text ||
                  _activeTool == PsTool.verticalText ||
                  (_activeTool == PsTool.move && sel != null && sel.type == 'text')) ...() {
                final txtL = (sel != null && sel.type == 'text') ? sel : null;
                final curFontDisp =
                    txtL?.fontDisplayName ?? _defaultFontDisplayName;
                final curFontSize = txtL?.fontSize ?? _defaultFontSize;
                final curWeight = txtL?.fontWeightVal ?? _defaultFontWeightVal;
                final curItalic = txtL?.isItalic ?? _defaultTextItalic;
                final curUnder = txtL?.isUnderline ?? _defaultTextUnderline;
                final curStrike =
                    txtL?.isStrikethrough ?? _defaultTextStrikethrough;
                final curOver = txtL?.isOverline ?? _defaultTextOverline;
                final curCase = txtL?.textCase ?? _defaultTextCase;
                final curLeading = txtL?.lineHeight ?? _defaultLineHeight;
                final curTracking =
                    txtL?.letterSpacing ?? _defaultLetterSpacing;
                final curWordSp = txtL?.wordSpacing ?? _defaultWordSpacing;
                final curAlign = txtL?.textAlign ?? _defaultTextAlign;
                final curRtl = txtL?.isRtl ?? _defaultTextRtl;

                Widget typeOptBtn({
                  required String label,
                  required String tip,
                  required bool active,
                  required VoidCallback onTap,
                  TextDecoration? deco,
                  FontStyle? fStyle,
                }) {
                  return Tooltip(
                    message: tip,
                    child: InkWell(
                      onTap: onTap,
                      borderRadius: BorderRadius.circular(5),
                      child: Container(
                        width: 34,
                        height: 27,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0xFF06B6D4).withAlpha(56)
                              : th.bgSurface,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: active
                                ? const Color(0xFF22D3EE)
                                : th.border,
                            width: active ? 1.3 : 0.9,
                          ),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            fontStyle: fStyle,
                            decoration: deco,
                            color: active
                                ? const Color(0xFF67E8F9)
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ),
                  );
                }

                Widget alignBtn(TextAlign align, IconData icon, String tip) {
                  final active = curAlign == align;
                  return Expanded(
                    child: Tooltip(
                      message: tip,
                      child: InkWell(
                        onTap: () => setState(() {
                          _defaultTextAlign = align;
                          if (txtL != null) txtL.textAlign = align;
                        }),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          height: 27,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: active
                                ? const Color(0xFF06B6D4).withAlpha(56)
                                : th.bgSurface,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: active
                                  ? const Color(0xFF22D3EE)
                                  : th.border,
                            ),
                          ),
                          child: Icon(
                            icon,
                            size: 15,
                            color: active
                                ? const Color(0xFF67E8F9)
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ),
                  );
                }

                return <Widget>[
                  if (txtL != null) ...[
                    TextField(
                      controller: _textEditCtrl,
                      focusNode: _textEditFocusNode,
                      maxLines: 3,
                      minLines: 1,
                      textDirection:
                          txtL.isRtl ? TextDirection.rtl : TextDirection.ltr,
                      style:
                          const TextStyle(fontSize: 11.5, color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Type Text (English / Urdu • Press Enter for multi-line)',
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() {
                        txtL.text = v;
                        txtL.name = v.trim().isEmpty
                            ? 'Text'
                            : (v.trim().length > 20
                                ? '${v.trim().substring(0, 19)}…'
                                : v.trim());
                        if (RegExp(r'[\u0600-\u06FF]').hasMatch(v)) {
                          txtL.isRtl = true;
                        }
                      }),
                    ),
                    const SizedBox(height: 6),
                  ] else ...[
                    ElevatedButton.icon(
                      onPressed: () => _addTextLayerAt(
                          Offset(_docWidth / 2.0, _docHeight / 2.0)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF06B6D4),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 7),
                      ),
                      icon: const Icon(Icons.title_rounded, size: 14),
                      label: const Text('Add Text Layer (or Click Canvas)',
                          style: TextStyle(
                              fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 7),
                  ],

                  // 1-Click Thumbnail Text Presets Strip
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _applyThumbnailTextPreset('youtube'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 24),
                            padding: EdgeInsets.zero,
                          ),
                          child: const Text('YT Bold',
                              style: TextStyle(
                                  fontSize: 9.2, color: Color(0xFFFACC15))),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _applyThumbnailTextPreset('urdu'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 24),
                            padding: EdgeInsets.zero,
                          ),
                          child: const Text('Urdu Nastaleeq',
                              style: TextStyle(
                                  fontSize: 9.2, color: Color(0xFF4ADE80))),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _applyThumbnailTextPreset('pop'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 24),
                            padding: EdgeInsets.zero,
                          ),
                          child: const Text('Neon Pop',
                              style: TextStyle(
                                  fontSize: 9.2, color: Color(0xFF67E8F9))),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _rightPanelTab = 1),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFFACC15),
                      side: BorderSide(
                          color: const Color(0xFFF59E0B).withAlpha(140)),
                      minimumSize: const Size(0, 26),
                    ),
                    icon: const Icon(Icons.style_rounded, size: 13.5),
                    label: Text(
                      'Browse All ${PsTextStyleLibrary.allStyles.length} Editable Text Styles →',
                      style: const TextStyle(
                          fontSize: 9.6, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const Divider(height: 12),

                  // CHARACTER SECTION (Font Family + Weight/Style + Size + Leading + Tracking + Color)
                  const Text(
                    'CHARACTER',
                    style: TextStyle(
                      fontSize: 9.6,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.6,
                      color: Colors.white60,
                    ),
                  ),
                  const SizedBox(height: 5),

                  // Active Font Display Selector (Click -> System & App Fonts Browser!)
                  InkWell(
                    onTap: _openSystemFontsDialog,
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 7),
                      decoration: BoxDecoration(
                        color: th.bgSurface,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                            color: const Color(0xFF22D3EE).withAlpha(110)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.font_download_rounded,
                              size: 14, color: Color(0xFF22D3EE)),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              curFontDisp,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.2,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const Icon(Icons.arrow_drop_down_rounded,
                              size: 18, color: Colors.white70),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),

                  // 3 Font Access Buttons: All System/Urdu Fonts, App Pro Fonts, + Load .TTF/.OTF
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _openSystemFontsDialog,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 25),
                            padding: EdgeInsets.zero,
                          ),
                          child: const Text('System / Urdu',
                              style: TextStyle(fontSize: 9.2)),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _openAppStudioFontPicker,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 25),
                            padding: EdgeInsets.zero,
                          ),
                          child: const Text('App Pro Fonts',
                              style: TextStyle(fontSize: 9.2)),
                        ),
                      ),
                      const SizedBox(width: 4),
                      OutlinedButton(
                        onPressed: _pickCustomFontFile,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 25),
                          padding: const EdgeInsets.symmetric(horizontal: 7),
                        ),
                        child: const Text('+.TTF',
                            style: TextStyle(fontSize: 9.2)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Font Weight / Style Dropdown + Italic Toggle
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: curWeight,
                          isDense: true,
                          dropdownColor: th.bgPanel,
                          style: const TextStyle(
                              fontSize: 10.8, color: Colors.white),
                          decoration: const InputDecoration(
                            labelText: 'Style / Weight',
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 300, child: Text('Light')),
                            DropdownMenuItem(value: 400, child: Text('Regular')),
                            DropdownMenuItem(value: 500, child: Text('Medium')),
                            DropdownMenuItem(value: 600, child: Text('SemiBold')),
                            DropdownMenuItem(value: 700, child: Text('Bold')),
                            DropdownMenuItem(value: 800, child: Text('ExtraBold')),
                            DropdownMenuItem(value: 900, child: Text('Black')),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() {
                              _defaultFontWeightVal = v;
                              if (txtL != null) {
                                txtL.fontWeightVal = v;
                                txtL.isBold = v >= 600;
                              }
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      typeOptBtn(
                        label: 'I',
                        tip: 'Italic',
                        active: curItalic,
                        fStyle: FontStyle.italic,
                        onTap: () => setState(() {
                          _defaultTextItalic = !curItalic;
                          if (txtL != null) txtL.isItalic = !curItalic;
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Unlimited Text Size (8px .. 4000px! Slider up to 1800px + Direct Typing up to 4000px!)
                  Builder(
                    builder: (_) {
                      final fsTxt = curFontSize.round().toString();
                      if (!_fontSizeFocusNode.hasFocus &&
                          _fontSizeCtrl.text != fsTxt) {
                        _fontSizeCtrl.text = fsTxt;
                      }
                      void applyFontSize(double nextSize) {
                        final clamped = nextSize.clamp(8.0, 4000.0);
                        setState(() {
                          _defaultFontSize = clamped;
                          if (txtL != null) {
                            txtL.fontSize = clamped;
                            if (txtL.width < clamped * 1.4) {
                              txtL.width = (clamped * 1.6)
                                  .clamp(txtL.width, math.max(_docWidth * 2.5, 4500.0));
                            }
                            txtL.cachedTextMeasureKey = null;
                          }
                        });
                        _scheduleCanvasTick();
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const SizedBox(
                                width: 62,
                                child: Text(
                                  'Size (pt)',
                                  style: TextStyle(
                                      fontSize: 9.8, color: _proTextMuted),
                                ),
                              ),
                              Expanded(
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 2.2,
                                    activeTrackColor: _proAccent,
                                    inactiveTrackColor: const Color(0xFF3A3E48),
                                    thumbColor: Colors.white,
                                    thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 4.8),
                                    overlayShape: const RoundSliderOverlayShape(
                                        overlayRadius: 9),
                                  ),
                                  child: Slider(
                                    value: curFontSize.clamp(8.0, 1800.0),
                                    min: 8.0,
                                    max: 1800.0,
                                    onChangeStart: (_) => _pushUndo('Text Size'),
                                    onChanged: (v) {
                                      _fontSizeCtrl.text = '${v.round()}';
                                      applyFontSize(v);
                                    },
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 58,
                                height: 24,
                                child: TextField(
                                  controller: _fontSizeCtrl,
                                  focusNode: _fontSizeFocusNode,
                                  keyboardType: TextInputType.number,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 10.2,
                                    fontFamily: 'Consolas',
                                    color: _proText,
                                  ),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    suffixText: 'px',
                                    suffixStyle: TextStyle(
                                        fontSize: 8.5, color: _proTextDim),
                                    contentPadding: EdgeInsets.symmetric(
                                        horizontal: 4, vertical: 4),
                                  ),
                                  onChanged: (val) {
                                    final parsed = double.tryParse(val.trim());
                                    if (parsed != null && parsed >= 8) {
                                      applyFontSize(parsed);
                                    }
                                  },
                                  onSubmitted: (val) {
                                    final parsed = double.tryParse(val.trim());
                                    if (parsed != null) applyFontSize(parsed);
                                    _studioFocusNode.requestFocus();
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              for (final pSz in const [48, 120, 300, 700, 1400, 2200])
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 1.5),
                                    child: InkWell(
                                      onTap: () {
                                        _pushUndo('Text Size ${pSz}px');
                                        _fontSizeCtrl.text = '$pSz';
                                        applyFontSize(pSz.toDouble());
                                      },
                                      borderRadius: BorderRadius.circular(3),
                                      child: Container(
                                        height: 19,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: (curFontSize - pSz).abs() < 12
                                              ? _proAccent
                                              : _proBgControl,
                                          borderRadius:
                                              BorderRadius.circular(3),
                                          border: Border.all(
                                              color: _proBorderSubtle),
                                        ),
                                        child: Text(
                                          '$pSz',
                                          style: TextStyle(
                                            fontSize: 8.4,
                                            fontFamily: 'Consolas',
                                            color:
                                                (curFontSize - pSz).abs() < 12
                                                    ? Colors.white
                                                    : _proTextMuted,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                        ],
                      );
                    },
                  ),
                  _miniSlider(
                    'Line Space',
                    curLeading,
                    0.20,
                    4.00,
                    (v) {
                      setState(() {
                        _defaultLineHeight = v;
                        if (txtL != null) {
                          txtL.lineHeight = v;
                          txtL.cachedTextMeasureKey = null;
                        }
                      });
                      _scheduleCanvasTick();
                    },
                    suffix: 'x',
                  ),
                  _miniSlider(
                    'Char Space',
                    curTracking,
                    -100.0,
                    150.0,
                    (v) {
                      setState(() {
                        _defaultLetterSpacing = v;
                        if (txtL != null) {
                          txtL.letterSpacing = v;
                          txtL.cachedTextMeasureKey = null;
                        }
                      });
                      _scheduleCanvasTick();
                    },
                    suffix: 'px',
                  ),
                  _miniSlider(
                    'Word Space',
                    curWordSp,
                    -100.0,
                    150.0,
                    (v) {
                      setState(() {
                        _defaultWordSpacing = v;
                        if (txtL != null) {
                          txtL.wordSpacing = v;
                          txtL.cachedTextMeasureKey = null;
                        }
                      });
                      _scheduleCanvasTick();
                    },
                    suffix: 'px',
                  ),
                  if (txtL != null)
                    _miniSlider(
                      'Wrap Width',
                      txtL.width.clamp(120.0, math.max(_docWidth * 2.5, 4500.0)),
                      120.0,
                      math.max(_docWidth * 2.5, 4500.0),
                      (v) {
                        setState(() {
                          txtL.width = v;
                          txtL.cachedTextMeasureKey = null;
                        });
                        _scheduleCanvasTick();
                      },
                      suffix: 'px',
                    ),

                  const SizedBox(height: 4),
                  // Complete Editable Text FX (Opacity, Fill/Gradient, Stroke, OUTER GLOW, DROP SHADOW, BG Box!)
                  if (txtL != null)
                    _buildTextEffectsEditorControls(txtL, th),

                  const Divider(height: 12),

                  // TEXT ORIENTATION (Horizontal vs Vertical) + CURVED / ROUND TEXT (Arch Up, Smile Down, Circle!)
                  const Text(
                    'ORIENTATION & CURVED TEXT',
                    style: TextStyle(
                      fontSize: 9.6,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.6,
                      color: Color(0xFF67E8F9),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(
                            child: Text('Horizontal (→)',
                                style: TextStyle(fontSize: 9.5)),
                          ),
                          selected: !(txtL?.isVertical ??
                              (_activeTool == PsTool.verticalText)),
                          selectedColor: _proAccent,
                          onSelected: (_) => setState(() {
                            _activeTool = PsTool.text;
                            _lastTextSubTool = PsTool.text;
                            if (txtL != null) {
                              _pushUndo('Horizontal Text');
                              txtL.isVertical = false;
                            }
                          }),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(
                            child: Text('Vertical (↓)',
                                style: TextStyle(fontSize: 9.5)),
                          ),
                          selected: txtL?.isVertical ??
                              (_activeTool == PsTool.verticalText),
                          selectedColor: _proAccent,
                          onSelected: (_) => setState(() {
                            _activeTool = PsTool.verticalText;
                            _lastTextSubTool = PsTool.verticalText;
                            if (txtL != null) {
                              _pushUndo('Vertical Text');
                              txtL.isVertical = true;
                            }
                          }),
                        ),
                      ),
                    ],
                  ),
                  if (txtL != null) ...[
                    const SizedBox(height: 6),
                    _miniSlider(
                      'Curve Bend',
                      txtL.textCurveBend,
                      -100.0,
                      100.0,
                      (v) {
                        setState(() => txtL.textCurveBend = v);
                        _scheduleCanvasTick();
                      },
                      suffix: '%',
                      activeColor: const Color(0xFFF59E0B),
                    ),
                    Row(
                      children: [
                        for (final cp in const [
                          (0.0, 'Straight'),
                          (45.0, 'Arch Up'),
                          (-45.0, 'Smile ↓'),
                          (100.0, 'Circle'),
                        ])
                          Expanded(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 2),
                              child: InkWell(
                                onTap: () {
                                  _pushUndo('Curve Text ${cp.$2}');
                                  setState(() => txtL.textCurveBend = cp.$1);
                                  _scheduleCanvasTick();
                                },
                                borderRadius: BorderRadius.circular(4),
                                child: Container(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 3.5),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: (txtL.textCurveBend - cp.$1).abs() <
                                            2.0
                                        ? const Color(0xFFF59E0B).withAlpha(60)
                                        : th.bgSurface,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color:
                                          (txtL.textCurveBend - cp.$1).abs() <
                                                  2.0
                                              ? const Color(0xFFFACC15)
                                              : th.border,
                                    ),
                                  ),
                                  child: Text(
                                    cp.$2,
                                    style: const TextStyle(
                                        fontSize: 8.8,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white70),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],

                  const Divider(height: 12),

                  // TYPE OPTIONS (All Caps TT, Lowercase tt, Title Tt, Small Caps, Underline, Strikethrough, Overline, RTL)
                  const Text(
                    'TYPE OPTIONS',
                    style: TextStyle(
                      fontSize: 9.6,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.6,
                      color: Colors.white60,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      typeOptBtn(
                        label: 'TT',
                        tip: 'ALL CAPS (Uppercase)',
                        active: curCase == 'upper',
                        onTap: () => setState(() {
                          final next = curCase == 'upper' ? 'normal' : 'upper';
                          _defaultTextCase = next;
                          if (txtL != null) txtL.textCase = next;
                        }),
                      ),
                      typeOptBtn(
                        label: 'tt',
                        tip: 'lowercase',
                        active: curCase == 'lower',
                        onTap: () => setState(() {
                          final next = curCase == 'lower' ? 'normal' : 'lower';
                          _defaultTextCase = next;
                          if (txtL != null) txtL.textCase = next;
                        }),
                      ),
                      typeOptBtn(
                        label: 'Tt',
                        tip: 'Title Case (Capitalize Words)',
                        active: curCase == 'title',
                        onTap: () => setState(() {
                          final next = curCase == 'title' ? 'normal' : 'title';
                          _defaultTextCase = next;
                          if (txtL != null) txtL.textCase = next;
                        }),
                      ),
                      typeOptBtn(
                        label: 'Tᴛ',
                        tip: 'Small Caps',
                        active: curCase == 'small_caps',
                        onTap: () => setState(() {
                          final next = curCase == 'small_caps'
                              ? 'normal'
                              : 'small_caps';
                          _defaultTextCase = next;
                          if (txtL != null) txtL.textCase = next;
                        }),
                      ),
                      typeOptBtn(
                        label: 'U',
                        tip: 'Underline',
                        active: curUnder,
                        deco: TextDecoration.underline,
                        onTap: () => setState(() {
                          _defaultTextUnderline = !curUnder;
                          if (txtL != null) txtL.isUnderline = !curUnder;
                        }),
                      ),
                      typeOptBtn(
                        label: 'S',
                        tip: 'Strikethrough',
                        active: curStrike,
                        deco: TextDecoration.lineThrough,
                        onTap: () => setState(() {
                          _defaultTextStrikethrough = !curStrike;
                          if (txtL != null) txtL.isStrikethrough = !curStrike;
                        }),
                      ),
                      typeOptBtn(
                        label: 'T̄',
                        tip: 'Overline',
                        active: curOver,
                        deco: TextDecoration.overline,
                        onTap: () => setState(() {
                          _defaultTextOverline = !curOver;
                          if (txtL != null) txtL.isOverline = !curOver;
                        }),
                      ),
                      typeOptBtn(
                        label: curRtl ? 'RTL' : 'LTR',
                        tip: 'Toggle Right-to-Left (Urdu / Arabic) vs Left-to-Right',
                        active: curRtl,
                        onTap: () => setState(() {
                          _defaultTextRtl = !curRtl;
                          if (txtL != null) txtL.isRtl = !curRtl;
                        }),
                      ),
                    ],
                  ),
                  const Divider(height: 12),

                  // PARAGRAPH ALIGNMENT (Left, Center, Right, Justify)
                  const Text(
                    'PARAGRAPH ALIGNMENT',
                    style: TextStyle(
                      fontSize: 9.6,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.6,
                      color: Colors.white60,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      alignBtn(TextAlign.left, Icons.format_align_left_rounded,
                          'Align Left'),
                      const SizedBox(width: 4),
                      alignBtn(TextAlign.center,
                          Icons.format_align_center_rounded, 'Align Center'),
                      const SizedBox(width: 4),
                      alignBtn(TextAlign.right,
                          Icons.format_align_right_rounded, 'Align Right'),
                      const SizedBox(width: 4),
                      alignBtn(TextAlign.justify,
                          Icons.format_align_justify_rounded, 'Justify'),
                    ],
                  ),
                ];
              }(), 

              // CROP TOOL CONTROLS (4-Side Crop + Aspect Locks)
              if (_activeTool == PsTool.crop) ...[
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final a in const ['free', '1:1', '4:5', '9:16', '16:9'])
                      InkWell(
                        onTap: () => _applyCropAspectPreset(a),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3.5),
                          decoration: BoxDecoration(
                            color: _cropAspectLock == a
                                ? const Color(0xFF06B6D4).withAlpha(50)
                                : th.bgSurface,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: _cropAspectLock == a
                                  ? const Color(0xFF22D3EE)
                                  : th.border,
                            ),
                          ),
                          child: Text(a.toUpperCase(),
                              style: const TextStyle(
                                  fontSize: 9.5, fontWeight: FontWeight.bold)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                _miniSlider('Top', _cropTop, 0, 0.45,
                    (v) => setState(() => _cropTop = v),
                    suffix: '%'),
                _miniSlider('Bottom', _cropBottom, 0, 0.45,
                    (v) => setState(() => _cropBottom = v),
                    suffix: '%'),
                _miniSlider('Left', _cropLeft, 0, 0.45,
                    (v) => setState(() => _cropLeft = v),
                    suffix: '%'),
                _miniSlider('Right', _cropRight, 0, 0.45,
                    (v) => setState(() => _cropRight = v),
                    suffix: '%'),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _commitCropToCanvas,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _proAccent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        icon: const Icon(Icons.crop_rounded, size: 14),
                        label: const Text('Apply Crop',
                            style: TextStyle(
                                fontSize: 10, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    OutlinedButton(
                      onPressed: () => setState(() {
                        _cropTop = _cropBottom = _cropLeft = _cropRight = 0.0;
                        _cropAspectLock = 'free';
                      }),
                      child: const Text('Reset', style: TextStyle(fontSize: 10)),
                    ),
                  ],
                ),
              ],

              // MAGIC WAND SELECTION TOOL (W) CONTROLS
              if (_activeTool == PsTool.magicWand) ...[
                const Text(
                  'Click anywhere on canvas to select matching colors.',
                  style: TextStyle(fontSize: 9.8, color: _proTextMuted),
                ),
                const SizedBox(height: 5),
                _miniSlider('Tolerance', _wandTolerance.toDouble(), 1, 140,
                    (v) => setState(() => _wandTolerance = v.round())),
                StudioCompactToggle(
                  label: 'Contiguous (Connected Area Only)',
                  value: _wandContiguous,
                  onChanged: (v) => setState(() => _wandContiguous = v),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _wandResult == null
                            ? null
                            : () => _applyMagicWandAsMask(keepInside: true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _proAccent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        child: const Text('Keep Inside',
                            style: TextStyle(
                                fontSize: 9.8, fontWeight: FontWeight.w600)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _wandResult == null
                            ? null
                            : () => _applyMagicWandAsMask(keepInside: false),
                        child: const Text('Cut Out / Erase',
                            style: TextStyle(fontSize: 9.8)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Clear Magic Wand Selection',
                      visualDensity: VisualDensity.compact,
                      onPressed: _wandResult == null
                          ? null
                          : () {
                              setState(() {
                                _wandResult = null;
                                _selectionRect = null;
                              });
                              _scheduleCanvasTick();
                            },
                      icon: const Icon(Icons.close_rounded, size: 15),
                    ),
                  ],
                ),
              ],

              // CLONE STAMP (S) & SPOT HEALING BRUSH (J) CONTROLS
              if (_activeTool == PsTool.cloneStamp ||
                  _activeTool == PsTool.spotHealing) ...[
                Text(
                  _activeTool == PsTool.cloneStamp
                      ? (_cloneSourceDocPt == null
                          ? 'Step 1: Hold Alt + Click canvas to pick source area.\nStep 2: Paint anywhere to clone pixels!'
                          : 'Source set at (${_cloneSourceDocPt!.dx.round()}, ${_cloneSourceDocPt!.dy.round()}) — Paint to clone • Alt+Click to resample.')
                      : 'Paint directly over spots, blemishes, dust or wires — heals offline in 1 stroke!',
                  style: const TextStyle(fontSize: 9.6, color: _proTextMuted),
                ),
                const SizedBox(height: 6),
                _miniSlider('Brush Size', _brushSize.clamp(4.0, 400.0), 4, 400,
                    (v) => _setBrushSize(v),
                    suffix: 'px'),
                if (_activeTool == PsTool.cloneStamp) ...[
                  _miniSlider('Hardness', _brushHardness, 0.0, 1.0,
                      (v) => setState(() => _brushHardness = v),
                      suffix: '%', recordUndo: false),
                  _miniSlider('Opacity', _brushOpacity, 0.1, 1.0,
                      (v) => setState(() => _brushOpacity = v),
                      suffix: '%', recordUndo: false),
                ],
              ],
              // LASSO FREEHAND SELECTION TOOL (L) CONTROLS
              if (_activeTool == PsTool.lasso) ...[
                Text(
                  _lassoPoints.length < 3
                      ? 'Drag freely on canvas around any subject or region to create a custom selection!'
                      : 'Lasso Selection ready (${_lassoPoints.length} points) — Mask, Cut Out, or convert to Shape:',
                  style: const TextStyle(fontSize: 9.8, color: _proTextMuted),
                ),
                const SizedBox(height: 6),
                _miniSlider('Feather', _brushFeather, 0, 40,
                    (v) => setState(() => _brushFeather = v),
                    suffix: 'px', recordUndo: false),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _lassoPoints.length < 3
                            ? null
                            : () => _applyLassoAsMask(keepInside: true),
                        child: const Text('Keep Inside',
                            style: TextStyle(fontSize: 9.6)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _lassoPoints.length < 3
                            ? null
                            : () => _applyLassoAsMask(keepInside: false),
                        child: const Text('Cut Out',
                            style: TextStyle(fontSize: 9.6)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    OutlinedButton(
                      onPressed: _lassoPoints.length < 3
                          ? null
                          : _convertLassoToShape,
                      child: const Text('Shape',
                          style: TextStyle(fontSize: 9.6)),
                    ),
                  ],
                ),
              ],

              // PAINT BUCKET FLOOD FILL TOOL (K) CONTROLS
              if (_activeTool == PsTool.paintBucket) ...[
                const Text(
                  'Click anywhere on canvas to flood-fill matching pixels with Foreground Color.',
                  style: TextStyle(fontSize: 9.8, color: _proTextMuted),
                ),
                const SizedBox(height: 6),
                StudioColorSwatchButton(
                  label: 'Fill Color',
                  color: _activeColor,
                  onColorPicked: (c) => setState(() => _activeColor = c),
                ),
                const SizedBox(height: 4),
                _miniSlider('Tolerance', _bucketTolerance.toDouble(), 1, 160,
                    (v) => setState(() => _bucketTolerance = v.round()),
                    recordUndo: false),
                _miniSlider('Opacity', _brushOpacity, 0.1, 1.0,
                    (v) => setState(() => _brushOpacity = v),
                    suffix: '%', recordUndo: false),
                StudioCompactToggle(
                  label: 'Contiguous (Connected Area Only)',
                  value: _bucketContiguous,
                  onChanged: (v) => setState(() => _bucketContiguous = v),
                ),
              ],

              // BLUR / SHARPEN (R), DODGE (O), BURN (Shift+O), SPONGE (Shift+S), SMUDGE (N) CONTROLS
              if (_isExtraPixelBrushTool) ...[
                if (_activeTool == PsTool.blurBrush)
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(
                              child: Text('Blur Brush',
                                  style: TextStyle(fontSize: 9.8))),
                          selected: !_blurBrushIsSharpen,
                          selectedColor: _proAccent,
                          onSelected: (_) =>
                              setState(() => _blurBrushIsSharpen = false),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(
                              child: Text('Sharpen Brush',
                                  style: TextStyle(fontSize: 9.8))),
                          selected: _blurBrushIsSharpen,
                          selectedColor: _proAccent,
                          onSelected: (_) =>
                              setState(() => _blurBrushIsSharpen = true),
                        ),
                      ),
                    ],
                  ),
                if (_activeTool == PsTool.sponge)
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(
                              child: Text('Saturate (Pop)',
                                  style: TextStyle(fontSize: 9.6))),
                          selected: _spongeSaturate,
                          selectedColor: _proAccent,
                          onSelected: (_) =>
                              setState(() => _spongeSaturate = true),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(
                              child: Text('Desaturate (B&W)',
                                  style: TextStyle(fontSize: 9.6))),
                          selected: !_spongeSaturate,
                          selectedColor: _proAccent,
                          onSelected: (_) =>
                              setState(() => _spongeSaturate = false),
                        ),
                      ),
                    ],
                  ),
                if (_activeTool == PsTool.dodge || _activeTool == PsTool.burn) ...[
                  Row(
                    children: [
                      for (final rg in const [
                        ('shadows', 'Shadows'),
                        ('midtones', 'Midtones'),
                        ('highlights', 'Highlights'),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: ChoiceChip(
                              label: Center(
                                  child: Text(rg.$2,
                                      style: const TextStyle(fontSize: 8.8))),
                              selected: _dodgeBurnRange == rg.$1,
                              selectedColor: _proAccent,
                              onSelected: (_) =>
                                  setState(() => _dodgeBurnRange = rg.$1),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 6),
                _miniSlider('Brush Size', _brushSize.clamp(6.0, 400.0), 6, 400,
                    (v) => _setBrushSize(v),
                    suffix: 'px', recordUndo: false),
                _miniSlider(
                    (_activeTool == PsTool.dodge || _activeTool == PsTool.burn)
                        ? 'Exposure'
                        : 'Strength',
                    _pixelBrushStrength,
                    0.08,
                    1.0,
                    (v) => setState(() => _pixelBrushStrength = v),
                    suffix: '%',
                    recordUndo: false),
              ],

              // FRAME / CLIPPING PLACEHOLDER TOOL (F) CONTROLS
              if (_activeTool == PsTool.frame) ...[
                const Text(
                  'Drag on canvas to create a Photo Frame, then click Place Photo to auto-clip any image inside!',
                  style: TextStyle(fontSize: 9.6, color: _proTextMuted),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final fk in const [
                      'circle',
                      'rounded',
                      'rect',
                      'arch',
                      'hexagon',
                      'star',
                      'heart',
                      'shield',
                    ])
                      InkWell(
                        onTap: () => setState(() => _frameShapeKind = fk),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          width: 34,
                          height: 30,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _frameShapeKind == fk
                                ? _proAccent.withAlpha(55)
                                : _proBgHeader,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: _frameShapeKind == fk
                                  ? _proAccentLight
                                  : _proBorder,
                            ),
                          ),
                          child: PsCustomShapeThumb(
                            shapeKind: fk,
                            size: 18,
                            color: _frameShapeKind == fk
                                ? Colors.white
                                : _proTextMuted,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 7),
                ElevatedButton.icon(
                  onPressed: (sel != null && sel.type == 'shape')
                      ? () => _placePhotoIntoSelectedFrame(sel)
                      : null,
                  icon: const Icon(Icons.add_photo_alternate_outlined, size: 14),
                  label: const Text('Place Photo Inside Selected Frame',
                      style: TextStyle(fontSize: 9.8)),
                ),
              ],

              // RULER / MEASURE & HORIZON STRAIGHTEN TOOL (Shift+I) CONTROLS
              if (_activeTool == PsTool.measure) ...[
                Builder(
                  builder: (_) {
                    final hasM =
                        _measureStartDoc != null && _measureEndDoc != null;
                    final d = hasM
                        ? (_measureEndDoc! - _measureStartDoc!)
                        : Offset.zero;
                    final ang = hasM
                        ? (math.atan2(d.dy, d.dx) * 180.0 / math.pi)
                        : 0.0;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: _proBgHeader,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(color: _proBorder),
                          ),
                          child: Text(
                            hasM
                                ? 'Distance: ${d.distance.toStringAsFixed(1)} px\nΔX: ${d.dx.round()} px   •   ΔY: ${d.dy.round()} px\nAngle: ${ang.toStringAsFixed(2)}°'
                                : 'Drag between any 2 points on canvas to measure distance (px) & angle (°).',
                            style: const TextStyle(
                              fontSize: 10.0,
                              fontFamily: 'Consolas',
                              color: _proText,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed:
                                    hasM ? _straightenLayerFromMeasure : null,
                                icon: const Icon(
                                    Icons.rotate_90_degrees_ccw_rounded,
                                    size: 14),
                                label: const Text('Straighten Layer',
                                    style: TextStyle(fontSize: 9.8)),
                              ),
                            ),
                            const SizedBox(width: 5),
                            OutlinedButton(
                              onPressed: hasM
                                  ? () {
                                      setState(() {
                                        _measureStartDoc = null;
                                        _measureEndDoc = null;
                                      });
                                      _scheduleCanvasTick();
                                    }
                                  : null,
                              child: const Text('Clear',
                                  style: TextStyle(fontSize: 9.8)),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ],


              // NON-DESTRUCTIVE ADJUSTMENT LAYER LIVE CONTROLS
              if (sel != null && sel.type == 'adjustment') ...[
                Container(
                  padding: const EdgeInsets.all(7),
                  margin: const EdgeInsets.only(bottom: 4),
                  decoration: BoxDecoration(
                    color: _proBgHeader,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: _proBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.contrast_rounded,
                              size: 13.5, color: _proAccentLight),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              'ADJUSTMENT • ${sel.name.toUpperCase()}',
                              style: const TextStyle(
                                  fontSize: 9.8,
                                  fontWeight: FontWeight.w700,
                                  color: _proText),
                            ),
                          ),
                          InkWell(
                            onTap: () => _toggleClippingMask(sel),
                            child: Text(
                              sel.clippedToBelow ? 'Clipped ✓' : 'Clip Below',
                              style: const TextStyle(
                                  fontSize: 9.2,
                                  fontWeight: FontWeight.w600,
                                  color: _proAccentLight),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      if (sel.adjKind == 'brightness_contrast') ...[
                        _miniSlider('Brightness', sel.adjBrightness, -0.8, 0.8,
                            (v) {
                          setState(() => sel.adjBrightness = v);
                          _scheduleCanvasTick();
                        }),
                        _miniSlider('Contrast', sel.adjContrast, -0.7, 1.2, (v) {
                          setState(() => sel.adjContrast = v);
                          _scheduleCanvasTick();
                        }),
                      ] else if (sel.adjKind == 'hue_saturation') ...[
                        _miniSlider('Hue', sel.adjHue, -180, 180, (v) {
                          setState(() => sel.adjHue = v);
                          _scheduleCanvasTick();
                        }, suffix: '°'),
                        _miniSlider('Saturation', sel.adjSaturation, -1.0, 1.2,
                            (v) {
                          setState(() => sel.adjSaturation = v);
                          _scheduleCanvasTick();
                        }),
                        _miniSlider('Lightness', sel.adjLightness, -0.7, 0.7,
                            (v) {
                          setState(() => sel.adjLightness = v);
                          _scheduleCanvasTick();
                        }),
                      ] else if (sel.adjKind == 'color_balance') ...[
                        _miniSlider('Cyan / Red', sel.adjRed, -1.0, 1.0, (v) {
                          setState(() => sel.adjRed = v);
                          _scheduleCanvasTick();
                        }),
                        _miniSlider('Mag / Green', sel.adjGreen, -1.0, 1.0, (v) {
                          setState(() => sel.adjGreen = v);
                          _scheduleCanvasTick();
                        }),
                        _miniSlider('Yel / Blue', sel.adjBlue, -1.0, 1.0, (v) {
                          setState(() => sel.adjBlue = v);
                          _scheduleCanvasTick();
                        }),
                      ] else if (sel.adjKind == 'curves_levels') ...[
                        _miniSlider('Blacks', sel.adjBlack, 0.0, 0.45, (v) {
                          setState(() => sel.adjBlack = v);
                          _scheduleCanvasTick();
                        }),
                        _miniSlider('Whites', sel.adjWhite, 0.55, 1.0, (v) {
                          setState(() => sel.adjWhite = v);
                          _scheduleCanvasTick();
                        }),
                        _miniSlider('Midtones', sel.adjGamma, -0.5, 0.5, (v) {
                          setState(() => sel.adjGamma = v);
                          _scheduleCanvasTick();
                        }),
                      ] else if (sel.adjKind == 'solid_color') ...[
                        StudioColorSwatchButton(
                          label: 'Solid Fill Color',
                          color: sel.adjColor,
                          onColorPicked: (c) {
                            setState(() => sel.adjColor = c);
                            _scheduleCanvasTick();
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],

              // SMART OBJECT QUICK BAR
              if (sel != null && sel.type == 'smart_object') ...[
                Container(
                  padding: const EdgeInsets.all(7),
                  margin: const EdgeInsets.only(bottom: 4),
                  decoration: BoxDecoration(
                    color: _proBgHeader,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: _proAccent.withAlpha(120)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.inventory_2_outlined,
                          size: 14, color: _proAccentLight),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Smart Object (${sel.smartChildren.length} embedded layers)',
                          style:
                              const TextStyle(fontSize: 9.8, color: _proText),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () => _unpackSmartObject(sel),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 24),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('Unpack / Edit',
                            style: TextStyle(fontSize: 9.2)),
                      ),
                    ],
                  ),
                ),
              ],

              // ZOOM TOOL CONTROLS (Click = Zoom In, Shift+Click = Zoom Out)
              if (_activeTool == PsTool.zoom) ...[
                const Text(
                  'Click canvas = Zoom In  •  Shift + Click (or Right-Click) = Zoom Out',
                  style: TextStyle(fontSize: 9.8, color: Colors.white70),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => setState(
                            () => _zoom = (_zoom * 1.28).clamp(0.10, 8.0)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF06B6D4),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        icon: const Icon(Icons.zoom_in_rounded, size: 14),
                        label: const Text('Zoom In',
                            style: TextStyle(
                                fontSize: 9.8, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => setState(
                            () => _zoom = (_zoom / 1.28).clamp(0.10, 8.0)),
                        icon: const Icon(Icons.zoom_out_rounded, size: 14),
                        label: const Text('Zoom Out',
                            style: TextStyle(fontSize: 9.8)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _fitCanvasToViewport,
                        child: const Text('Fit Screen',
                            style: TextStyle(fontSize: 9.8)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => setState(() {
                          _zoom = 1.0;
                          _panOffset = Offset.zero;
                        }),
                        child: const Text('100% Actual',
                            style: TextStyle(fontSize: 9.8)),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 2. ALIGN & DISTRIBUTE + PERSPECTIVE + LAYER STYLES (fx) BAR
        if (sel != null) ...[
          Container(
            padding: const EdgeInsets.all(8),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: _proBgCard,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: _proBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Text(
                      'ALIGN TO:',
                      style: TextStyle(
                          fontSize: 9.2,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: _proTextMuted),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      height: 21,
                      padding: const EdgeInsets.all(1.5),
                      decoration: BoxDecoration(
                        color: _proBgHeader,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: _proBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final opt in const [
                            ('selection', 'Layers', 'Align selected layers relative to each other'),
                            ('canvas', 'Canvas', 'Align selected layer(s) relative to full Canvas'),
                          ])
                            Tooltip(
                              message: opt.$3,
                              child: InkWell(
                                onTap: () => setState(() {
                                  _alignTargetMode = opt.$1;
                                  _statusText = opt.$1 == 'canvas'
                                      ? 'Align To: Full Canvas'
                                      : 'Align To: Selected Layers';
                                }),
                                borderRadius: BorderRadius.circular(3),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _alignTargetMode == opt.$1
                                        ? _proAccent
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(
                                    opt.$2,
                                    style: TextStyle(
                                      fontSize: 9.2,
                                      fontWeight: FontWeight.w600,
                                      color: _alignTargetMode == opt.$1
                                          ? Colors.white
                                          : _proTextMuted,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _selectedLayerIds.length > 1
                          ? '${_selectedLayerIds.length} sel'
                          : '1 sel',
                      style: const TextStyle(
                        fontSize: 8.8,
                        fontFamily: 'Consolas',
                        color: _proTextDim,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final al in const [
                      ('left', Icons.align_horizontal_left_rounded, 'Align Left'),
                      ('center_h', Icons.align_horizontal_center_rounded, 'Align Center H'),
                      ('right', Icons.align_horizontal_right_rounded, 'Align Right'),
                      ('top', Icons.align_vertical_top_rounded, 'Align Top'),
                      ('center_v', Icons.align_vertical_center_rounded, 'Align Middle V'),
                      ('bottom', Icons.align_vertical_bottom_rounded, 'Align Bottom'),
                      ('dist_h', Icons.horizontal_distribute_rounded, 'Distribute Horizontal (3+ Layers)'),
                      ('dist_v', Icons.vertical_distribute_rounded, 'Distribute Vertical (3+ Layers)'),
                    ])
                      Tooltip(
                        message: al.$3,
                        child: InkWell(
                          onTap: () => _alignSelectedLayers(al.$1),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            width: 28,
                            height: 25,
                            decoration: BoxDecoration(
                              color: _proBgControl,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: _proBorderSubtle),
                            ),
                            child: Icon(al.$2, size: 13.5, color: _proText),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _togglePerspectiveMode(sel),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: _perspectiveEditMode
                              ? _proAccent.withAlpha(48)
                              : Colors.transparent,
                          side: BorderSide(
                            color: _perspectiveEditMode
                                ? _proAccent
                                : _proBorder,
                          ),
                          minimumSize: const Size(0, 26),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        icon: Icon(Icons.transform_rounded,
                            size: 13,
                            color: _perspectiveEditMode
                                ? _proAccentLight
                                : _proTextMuted),
                        label: Text(
                          _perspectiveEditMode ? 'Distort ON' : 'Perspective',
                          style: const TextStyle(
                              fontSize: 9.5, color: _proText),
                        ),
                      ),
                    ),
                    if (sel.perspectiveCorners != null) ...[
                      const SizedBox(width: 4),
                      Tooltip(
                        message: 'Reset Perspective Corners',
                        child: OutlinedButton(
                          onPressed: () {
                            _pushUndo('Reset Perspective');
                            setState(() {
                              sel.perspectiveCorners = null;
                              _perspectiveEditMode = false;
                            });
                            _scheduleCanvasTick();
                          },
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(26, 26),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          child: const Icon(Icons.restart_alt_rounded,
                              size: 13, color: _proTextMuted),
                        ),
                      ),
                    ],
                    const SizedBox(width: 4),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _showLayerStylesFxDialog(sel),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: sel.hasAnyFx
                              ? _proAccent.withAlpha(42)
                              : Colors.transparent,
                          side: BorderSide(
                            color: sel.hasAnyFx ? _proAccent : _proBorder,
                          ),
                          minimumSize: const Size(0, 26),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        icon: const Text('fx',
                            style: TextStyle(
                                fontSize: 10.5,
                                fontStyle: FontStyle.italic,
                                fontWeight: FontWeight.w800,
                                color: _proAccentLight)),
                        label: const Text('Layer Styles',
                            style:
                                TextStyle(fontSize: 9.5, color: _proText)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

        // 2B. QUICK TRANSFORM STRIP (Flip H/V, Rotate ±90°, Scale, Fit/Fill, Reset)
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: th.bgInput,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: th.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Text('TRANSFORM',
                        style: TextStyle(
                            fontSize: 10.2,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
                            color: Color(0xFF67E8F9))),
                    const Spacer(),
                    Text(
                      'X:${sel.x.round()} Y:${sel.y.round()} • ${(sel.width * sel.scale).round()}×${(sel.height * sel.scale).round()}px',
                      style: const TextStyle(
                        fontSize: 9.2,
                        fontFamily: 'Consolas',
                        color: Colors.white54,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _pushUndo('Flip Horizontal');
                          setState(() => sel.flipH = !sel.flipH);
                          _recordActionStep('layer_flip', 'Flip Horizontal', {'horizontal': true});
                        },
                        style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 26)),
                        child: const Text('Flip H', style: TextStyle(fontSize: 9.5)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _pushUndo('Flip Vertical');
                          setState(() => sel.flipV = !sel.flipV);
                          _recordActionStep('layer_flip', 'Flip Vertical', {'horizontal': false});
                        },
                        style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 26)),
                        child: const Text('Flip V', style: TextStyle(fontSize: 9.5)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _pushUndo('Rotate +90°');
                          setState(() => sel.rotationDeg = (sel.rotationDeg + 90) % 360);
                          _recordActionStep('layer_rotate90', 'Rotate +90°');
                        },
                        style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 26)),
                        child: const Text('+90°', style: TextStyle(fontSize: 9.5)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _pushUndo();
                          setState(() {
                            sel.x = _docWidth / 2.0;
                            sel.y = _docHeight / 2.0;
                            sel.scale = 1.0;
                            sel.rotationDeg = 0.0;
                            sel.flipH = false;
                            sel.flipV = false;
                          });
                        },
                        style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 26)),
                        child: const Text('Reset', style: TextStyle(fontSize: 9.5)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                _miniSlider('Scale', sel.scale, 0.10, 4.0,
                    (v) => setState(() => sel.scale = v),
                    suffix: '%'),
                _miniSlider('Rotate', sel.rotationDeg, -180, 180,
                    (v) => setState(() => sel.rotationDeg = v),
                    suffix: '°'),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _fitOrFillSelectedLayer(fill: false),
                        style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 25)),
                        child: const Text('Fit Canvas', style: TextStyle(fontSize: 9.6)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _fitOrFillSelectedLayer(fill: true),
                        style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 25)),
                        child: const Text('Fill Canvas', style: TextStyle(fontSize: 9.6)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],

        // 2B. 1-CLICK AI BACKGROUND REMOVAL & LAYER MASK
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _proBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.auto_fix_high_rounded,
                      size: 13.5, color: Color(0xFF4ADE80)),
                  SizedBox(width: 5),
                  Text(
                    'IMAGE CUTOUT & MASK',
                    style: TextStyle(
                      fontSize: 10.2,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                      color: _proText,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ElevatedButton.icon(
                onPressed: (_isBusy || imgTarget == null)
                    ? null
                    : _handleRemoveBackgroundOnSelected,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
                icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                label: Text(
                  imgTarget == null
                      ? '1-Click Remove Background (Open Image)'
                      : '1-Click Remove Background',
                  style: const TextStyle(
                      fontSize: 10.5, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: maskTarget == null
                          ? null
                          : () => _addOrToggleLayerMask(inverted: false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFFBBF24),
                        side: BorderSide(
                            color: const Color(0xFFF59E0B).withAlpha(150)),
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      icon: const Icon(Icons.masks_rounded, size: 13.5),
                      label: Text(
                        maskTarget?.hasMask == true
                            ? 'Refine Mask (B)'
                            : '+ Add Mask',
                        style: const TextStyle(
                            fontSize: 9.8, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: (maskTarget == null || !maskTarget.hasMask)
                          ? null
                          : () {
                              _pushUndo('Invert Mask');
                              setState(() {
                                maskTarget.maskInverted = !maskTarget.maskInverted;
                                maskTarget.invalidateMaskCache();
                              });
                              _recordActionStep('invert_mask', 'Invert Mask');
                            },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      child: const Text('Invert Mask',
                          style: TextStyle(fontSize: 9.8)),
                    ),
                  ),
                ],
              ),
              if (maskTarget != null && maskTarget.hasMask) ...[
                const SizedBox(height: 5),
                _miniSlider(
                  'Feather',
                  maskTarget.maskFeather,
                  0,
                  30,
                  (v) => setState(() => maskTarget.maskFeather = v),
                  suffix: 'px',
                  activeColor: const Color(0xFF10B981),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 2C. RULERS & GUIDES (Photoshop Controls: Show Rulers, Show Guides, Lock, Snap, + Add Guide)
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.straighten_rounded,
                      size: 13.5, color: Color(0xFF22D3EE)),
                  const SizedBox(width: 5),
                  const Expanded(
                    child: Text(
                      'RULERS & GUIDES',
                      style: TextStyle(
                        fontSize: 10.2,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                        color: _proText,
                      ),
                    ),
                  ),
                  if (_hGuides.isNotEmpty || _vGuides.isNotEmpty)
                    InkWell(
                      onTap: () => setState(() {
                        _hGuides.clear();
                        _vGuides.clear();
                        _statusText = 'Cleared all guides.';
                      }),
                      child: const Text(
                        'Clear',
                        style: TextStyle(fontSize: 9.5, color: Colors.redAccent),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: StudioCompactToggle(
                      label: 'Rulers (Ctrl+R)',
                      value: _showRulers,
                      onChanged: (v) => setState(() => _showRulers = v),
                    ),
                  ),
                  Expanded(
                    child: StudioCompactToggle(
                      label: 'Guides (Ctrl+;)',
                      value: _showGuides,
                      onChanged: (v) => setState(() => _showGuides = v),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: StudioCompactToggle(
                      label: 'Lock Guides',
                      value: _lockGuides,
                      activeColor: const Color(0xFFF59E0B),
                      onChanged: (v) => setState(() => _lockGuides = v),
                    ),
                  ),
                  Expanded(
                    child: StudioCompactToggle(
                      label: 'Snap to Guides',
                      value: _snapToGuides,
                      activeColor: const Color(0xFF10B981),
                      onChanged: (v) => setState(() => _snapToGuides = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _showAddNewGuideDialog,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 26),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 13),
                      label: const Text('Add Guide',
                          style: TextStyle(fontSize: 9.6)),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _addCenterCrosshairGuides,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 26),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      icon: const Icon(Icons.center_focus_strong_rounded,
                          size: 12.5),
                      label: const Text('50% Center',
                          style: TextStyle(fontSize: 9.6)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 3. SMART CANVAS FILL & CUSTOM RESOLUTION
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Canvas Background & Size',
                  style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
              const SizedBox(height: 5),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final m in const [
                    ('transparent', 'Alpha'),
                    ('blur', 'Blur BG'),
                    ('solid', 'Solid'),
                    ('gradient', 'Gradient'),
                  ])
                    InkWell(
                      onTap: () {
                        _pushUndo('Canvas BG: ${m.$2}');
                        setState(() => _canvasBgMode = m.$1);
                        _recordActionStep('canvas_bg_mode', 'Canvas BG: ${m.$2}', {'mode': m.$1});
                      },
                      borderRadius: BorderRadius.circular(5),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: _canvasBgMode == m.$1
                              ? const Color(0xFF06B6D4).withAlpha(48)
                              : th.bgSurface,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: _canvasBgMode == m.$1
                                ? const Color(0xFF22D3EE)
                                : th.border,
                          ),
                        ),
                        child: Text(m.$2,
                            style: const TextStyle(
                                fontSize: 9.6, color: Colors.white)),
                      ),
                    ),
                ],
              ),
              if (_canvasBgMode == 'solid' || _canvasBgMode == 'gradient') ...[
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'BG 1',
                        color: _canvasBgColor1,
                        onColorPicked: (c) =>
                            setState(() => _canvasBgColor1 = c),
                      ),
                    ),
                    if (_canvasBgMode == 'gradient') ...[
                      const SizedBox(width: 5),
                      Expanded(
                        child: StudioColorSwatchButton(
                          label: 'BG 2',
                          color: _canvasBgColor2,
                          onColorPicked: (c) =>
                              setState(() => _canvasBgColor2 = c),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
              if (_canvasBgMode == 'blur')
                _miniSlider('BG Blur', _canvasBgBlur, 4, 60,
                    (v) => setState(() => _canvasBgBlur = v),
                    suffix: 'px'),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _customWCtrl,
                      focusNode: _customWFocusNode,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(
                          fontSize: 10.5, fontFamily: 'Consolas'),
                      decoration: const InputDecoration(
                          labelText: 'W', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: TextField(
                      controller: _customHCtrl,
                      focusNode: _customHFocusNode,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(
                          fontSize: 10.5, fontFamily: 'Consolas'),
                      decoration: const InputDecoration(
                          labelText: 'H', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 5),
                  OutlinedButton(
                    onPressed: () {
                      final w = int.tryParse(_customWCtrl.text.trim()) ?? _docWidth;
                      final h = int.tryParse(_customHCtrl.text.trim()) ?? _docHeight;
                      _applyCanvasSize(w, h, presetId: 'custom');
                    },
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 30)),
                    child: const Text('Set', style: TextStyle(fontSize: 10)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRightCutoutTab(StudioThemePalette th) {
    final sel = _selectedLayer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. 1-CLICK AI BACKGROUND REMOVAL + EDGE REFINE
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _proBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ElevatedButton.icon(
                onPressed: (_isBusy || sel == null || sel.type != 'image')
                    ? null
                    : _handleRemoveBackgroundOnSelected,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
                icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                label: const Text('1-Click AI Background Removal',
                    style:
                        TextStyle(fontSize: 10.8, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 6),
              if (sel != null) ...[
                _miniSlider('Mask Feather', sel.maskFeather, 0, 30,
                    (v) => setState(() => sel.maskFeather = v),
                    suffix: 'px', activeColor: const Color(0xFF10B981)),
                _miniSlider('Edge Smooth', sel.edgeSmooth, 0, 12,
                    (v) => setState(() => sel.edgeSmooth = v),
                    suffix: 'px', activeColor: const Color(0xFF10B981)),
                _miniSlider('Spill Clean', sel.spillClean, 0, 1.0,
                    (v) => setState(() => sel.spillClean = v),
                    suffix: '%', activeColor: const Color(0xFF10B981)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 2. PHOTOSHOP LAYER MASK STUDIO
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _proBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.masks_rounded, size: 14, color: Color(0xFFFBBF24)),
                  SizedBox(width: 5),
                  Text('Photoshop Layer Mask (Brush Refine)',
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white)),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: sel == null
                          ? null
                          : () => _addOrToggleLayerMask(inverted: false),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _proAccent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                      ),
                      child: Text(
                        sel?.hasMask == true ? 'Paint Mask (B)' : '+ Add Mask',
                        style: const TextStyle(
                            fontSize: 9.8, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: (sel == null || !sel.hasMask)
                          ? null
                          : () {
                              _pushUndo();
                              setState(() {
                                sel.maskInverted = !sel.maskInverted;
                                sel.invalidateMaskCache();
                              });
                            },
                      child: const Text('Invert Mask',
                          style: TextStyle(fontSize: 9.8)),
                    ),
                  ),
                ],
              ),
              if (sel != null && sel.hasMask) ...[
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _pushUndo();
                          setState(() { sel.maskStrokes.clear(); sel.invalidateMaskCache(); });
                        },
                        style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 26)),
                        child: const Text('Clear Strokes',
                            style: TextStyle(fontSize: 9.5)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _pushUndo();
                          setState(() {
                            sel.hasMask = false;
                            sel.maskStrokes.clear();
                            _editingMask = false;
                          });
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.redAccent,
                          minimumSize: const Size(0, 26),
                        ),
                        child: const Text('Remove Mask',
                            style: TextStyle(fontSize: 9.5)),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 3. DROP SHADOW & CONTACT SHADOW (Thumbnails & E-Commerce)
        if (sel != null)
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: th.bgInput,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: th.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StudioCompactToggle(
                  label: 'Drop Shadow (Cutout / Logo / Text)',
                  value: sel.dropShadowEnabled,
                  activeColor: const Color(0xFFA855F7),
                  onChanged: (v) {
                    _pushUndo();
                    setState(() => sel.dropShadowEnabled = v);
                  },
                ),
                if (sel.dropShadowEnabled) ...[
                  _miniSlider('Blur', sel.dropShadowBlur, 0, 80,
                      (v) => setState(() => sel.dropShadowBlur = v),
                      suffix: 'px', activeColor: const Color(0xFFA855F7)),
                  _miniSlider('Opacity', sel.dropShadowOpacity, 0.05, 1.0,
                      (v) => setState(() => sel.dropShadowOpacity = v),
                      suffix: '%', activeColor: const Color(0xFFA855F7)),
                  _miniSlider('Offset X', sel.dropShadowOffsetX, -80, 80,
                      (v) => setState(() => sel.dropShadowOffsetX = v),
                      suffix: 'px', activeColor: const Color(0xFFA855F7)),
                  _miniSlider('Offset Y', sel.dropShadowOffsetY, -80, 80,
                      (v) => setState(() => sel.dropShadowOffsetY = v),
                      suffix: 'px', activeColor: const Color(0xFFA855F7)),
                  StudioColorSwatchButton(
                    label: 'Shadow Color',
                    color: sel.dropShadowColor,
                    onColorPicked: (c) =>
                        setState(() => sel.dropShadowColor = c),
                  ),
                ],
                const Divider(height: 12),
                StudioCompactToggle(
                  label: 'Contact Shadow (Product Grounding)',
                  value: sel.contactShadowEnabled,
                  activeColor: const Color(0xFF06B6D4),
                  onChanged: (v) {
                    _pushUndo();
                    setState(() => sel.contactShadowEnabled = v);
                  },
                ),
                if (sel.contactShadowEnabled) ...[
                  _miniSlider('Strength', sel.contactShadowOpacity, 0.05, 0.95,
                      (v) => setState(() => sel.contactShadowOpacity = v),
                      suffix: '%'),
                  _miniSlider('Spread', sel.contactShadowSpread, 0.25, 1.25,
                      (v) => setState(() => sel.contactShadowSpread = v),
                      suffix: '%'),
                ],
              ],
            ),
          ),
        const SizedBox(height: 8),

        // 4. QUICK WATERMARK / BRAND STAMP
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Quick Brand Watermark Stamp',
                  style: TextStyle(
                      fontSize: 10.4,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
              const SizedBox(height: 5),
              TextField(
                controller: _wmStampCtrl,
                focusNode: _wmStampFocusNode,
                style: const TextStyle(fontSize: 11),
                decoration: const InputDecoration(
                    labelText: 'Stamp Text', isDense: true),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _addWatermarkStampLayer(isLogo: false),
                      icon: const Icon(Icons.text_fields_rounded, size: 13),
                      label: const Text('+ Text Stamp',
                          style: TextStyle(fontSize: 9.8)),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _addWatermarkStampLayer(isLogo: true),
                      icon: const Icon(Icons.verified_rounded, size: 13),
                      label: const Text('+ Logo Stamp',
                          style: TextStyle(fontSize: 9.8)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRightColorTab(StudioThemePalette th) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _isBusy ? null : _handleOneTapAutoEnhance,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
                icon: const Icon(Icons.auto_awesome_rounded, size: 14),
                label: const Text('One-Tap Auto Enhance',
                    style:
                        TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(width: 5),
            OutlinedButton(
              onPressed: _resetAllColorGrading,
              child: const Text('Reset', style: TextStyle(fontSize: 10)),
            ),
          ],
        ),
        const SizedBox(height: 7),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            children: [
              _miniSlider('Brightness', _brightness, -0.5, 0.5,
                  (v) => setState(() => _brightness = v)),
              _miniSlider('Contrast', _contrast, 0.5, 1.8,
                  (v) => setState(() => _contrast = v)),
              _miniSlider('Saturation', _saturation, 0.0, 2.2,
                  (v) => setState(() => _saturation = v)),
              _miniSlider('Warmth', _warmth, -1.0, 1.0,
                  (v) => setState(() => _warmth = v)),
              _miniSlider('Highlights', _highlights, -1.0, 1.0,
                  (v) => setState(() => _highlights = v)),
              _miniSlider('Shadows', _shadows, -1.0, 1.0,
                  (v) => setState(() => _shadows = v)),
              _miniSlider('Vignette', _vignette, 0.0, 1.0,
                  (v) => setState(() => _vignette = v),
                  suffix: '%'),
              _miniSlider('Sharpen', _sharpen, 0.0, 1.0,
                  (v) => setState(() => _sharpen = v),
                  suffix: '%'),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // LUT & Film Presets Strip
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Text('LUT & Film Presets',
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white)),
                  const Spacer(),
                  InkWell(
                    onTap: _pickCustomLut,
                    child: const Text('+ .CUBE',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF22D3EE))),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final lut in FFmpegService.builtInLutPack)
                    InkWell(
                      onTap: () => _selectBuiltInLut(lut.id, lut.name),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 4),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Color(lut.c1).withAlpha(140),
                              Color(lut.c2).withAlpha(140),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: _selectedLutId == lut.id
                                ? Colors.white
                                : Colors.white24,
                            width: _selectedLutId == lut.id ? 1.6 : 0.8,
                          ),
                        ),
                        child: Text(
                          lut.name,
                          style: const TextStyle(
                            fontSize: 9.2,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (_activeLutMatrix != null) ...[
                const SizedBox(height: 6),
                _miniSlider('LUT Mix', _lutIntensity, 0.0, 1.0,
                    (v) => setState(() => _lutIntensity = v),
                    suffix: '%', activeColor: const Color(0xFFA855F7)),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRightBatchAndExportTab(StudioThemePalette th) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Export Format & Quality Settings
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Export Format & Quality (Save As Copy)',
                  style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (final f in const [
                    ('png', 'PNG (Alpha)'),
                    ('jpg', 'JPG'),
                    ('webp', 'WEBP'),
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: InkWell(
                          onTap: () => setState(() => _exportFormat = f.$1),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _exportFormat == f.$1
                                  ? const Color(0xFF06B6D4).withAlpha(50)
                                  : th.bgSurface,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: _exportFormat == f.$1
                                    ? const Color(0xFF22D3EE)
                                    : th.border,
                              ),
                            ),
                            child: Text(f.$2,
                                style: const TextStyle(
                                    fontSize: 9.5, fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (_exportFormat != 'png') ...[
                const SizedBox(height: 5),
                _miniSlider('Quality', _exportQuality.toDouble(), 50, 100,
                    (v) => setState(() => _exportQuality = v.round()),
                    suffix: '%'),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Batch Image Enhancer
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _proBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.burst_mode_rounded,
                      size: 14, color: Color(0xFFC084FC)),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'Batch Image Enhancer (${_batchImagePaths.length})',
                      style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                  ),
                  if (_batchImagePaths.isNotEmpty)
                    InkWell(
                      onTap: () => setState(() => _batchImagePaths.clear()),
                      child: const Text('Clear',
                          style: TextStyle(fontSize: 9.5, color: Colors.redAccent)),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isBusy
                          ? null
                          : () async {
                              final res = await FilePicker.platform.pickFiles(
                                dialogTitle: 'Select Multiple Images for Batch',
                                type: FileType.image,
                                allowMultiple: true,
                              );
                              if (res == null) return;
                              setState(() {
                                for (final pth in res.paths.whereType<String>()) {
                                  if (!_batchImagePaths.contains(pth)) {
                                    _batchImagePaths.add(pth);
                                  }
                                }
                              });
                            },
                      icon: const Icon(Icons.add_rounded, size: 13),
                      label: const Text('+ Pick Images',
                          style: TextStyle(fontSize: 9.8)),
                    ),
                  ),
                  if (widget.projectImagePaths.isNotEmpty) ...[
                    const SizedBox(width: 5),
                    OutlinedButton(
                      onPressed: () => setState(() {
                        for (final pth in widget.projectImagePaths) {
                          if (!_batchImagePaths.contains(pth)) {
                            _batchImagePaths.add(pth);
                          }
                        }
                      }),
                      child: const Text('+ Project',
                          style: TextStyle(fontSize: 9.8)),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                value: _batchResizePreset,
                isDense: true,
                dropdownColor: th.bgPanel,
                style: const TextStyle(fontSize: 10.8, color: Colors.white),
                decoration:
                    const InputDecoration(labelText: 'Batch Resize', isDense: true),
                items: const [
                  DropdownMenuItem(value: 'keep', child: Text('Keep Original Size')),
                  DropdownMenuItem(value: '1920x1080', child: Text('1920×1080 (16:9)')),
                  DropdownMenuItem(value: '1080x1080', child: Text('1080×1080 (1:1 Product)')),
                  DropdownMenuItem(value: '1080x1920', child: Text('1080×1920 (9:16 Reels)')),
                  DropdownMenuItem(value: '1080x1350', child: Text('1080×1350 (4:5 Post)')),
                ],
                onChanged: (v) =>
                    setState(() => _batchResizePreset = v ?? 'keep'),
              ),
              const SizedBox(height: 4),
              StudioCompactToggle(
                label: 'Apply Current Color Grade & LUT',
                value: _batchApplyColorGrade,
                onChanged: (v) => setState(() => _batchApplyColorGrade = v),
              ),
              StudioCompactToggle(
                label: '1-Click AI Background Removal',
                value: _batchApplyRemoveBg,
                activeColor: const Color(0xFF10B981),
                onChanged: (v) => setState(() => _batchApplyRemoveBg = v),
              ),
              StudioCompactToggle(
                label: 'Apply Brand Watermark Stamp',
                value: _batchApplyWatermark,
                activeColor: const Color(0xFFA855F7),
                onChanged: (v) => setState(() => _batchApplyWatermark = v),
              ),
              if (_batchApplyWatermark) ...[
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        focusNode: _batchWmFocusNode,
                        style: const TextStyle(fontSize: 10.5),
                        decoration: InputDecoration(
                          labelText: 'Watermark Text',
                          hintText: _batchWatermarkText,
                          isDense: true,
                        ),
                        onChanged: (v) => _batchWatermarkText = v,
                      ),
                    ),
                    const SizedBox(width: 5),
                    OutlinedButton(
                      onPressed: () async {
                        final r = await FilePicker.platform
                            .pickFiles(type: FileType.image);
                        if (r?.files.single.path != null) {
                          setState(() =>
                              _batchWatermarkLogoPath = r!.files.single.path);
                        }
                      },
                      child: Text(
                        _batchWatermarkLogoPath == null ? 'Logo' : 'Logo ✓',
                        style: const TextStyle(fontSize: 9.8),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 6),
              ElevatedButton.icon(
                onPressed: (_isBusy || _batchImagePaths.isEmpty)
                    ? null
                    : _runBatchImageEnhancer,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 15),
                label: Text(
                  'Run Batch on ${_batchImagePaths.length} Image(s)',
                  style: const TextStyle(
                      fontSize: 10.5, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Builds visible top-to-bottom display list honoring collapsed Layer Group folders!
  List<({PsLayer layer, bool isChild})> _buildVisibleLayerDisplayRows() {
    final rows = <({PsLayer layer, bool isChild})>[];
    final groups = <String, PsLayer>{
      for (final l in _layers)
        if (l.type == 'group') l.id: l,
    };

    for (int i = _layers.length - 1; i >= 0; i--) {
      final l = _layers[i];
      if (l.type == 'group') {
        rows.add((layer: l, isChild: false));
        if (l.groupExpanded) {
          for (int cIdx = _layers.length - 1; cIdx >= 0; cIdx--) {
            final child = _layers[cIdx];
            if (child.type != 'group' && child.groupId == l.id) {
              rows.add((layer: child, isChild: true));
            }
          }
        }
      } else if (l.groupId == null || !groups.containsKey(l.groupId)) {
        rows.add((layer: l, isChild: false));
      }
    }
    return rows;
  }

  Widget _buildPhotoshopLayersPanel(StudioThemePalette th) {
    final sel = _selectedLayer;
    final displayRows = _buildVisibleLayerDisplayRows();
    final selCount = _selectedLayerIds.isNotEmpty
        ? _selectedLayerIds.length
        : (sel != null ? 1 : 0);

    // Ultra-Compact Photoshop Row / Thumbnail sizing for S | M | L
    final double thumbSize = _layerRowSizeMode == 0
        ? 15.0
        : (_layerRowSizeMode == 1 ? 21.0 : 28.0);
    final double rowVPad = _layerRowSizeMode == 0
        ? 1.5
        : (_layerRowSizeMode == 1 ? 2.5 : 3.5);
    final double titleFontSz = _layerRowSizeMode == 0
        ? 9.4
        : (_layerRowSizeMode == 1 ? 9.9 : 10.4);
    final double rowIconSz = _layerRowSizeMode == 0 ? 11.5 : 12.5;

    return Container(
      width: _layersPanelWidth,
      decoration: const BoxDecoration(
        color: _proBgPanel,
        border: Border(left: BorderSide(color: _proBorder)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Header: Clean Neutral Photoshop Layers Header + S|M|L + Select All
          Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: const BoxDecoration(
              color: _proBgHeader,
              border: Border(bottom: BorderSide(color: _proBorder)),
            ),
            child: Row(
              children: [
                const Text(
                  'LAYERS',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: _proText,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: selCount > 1
                        ? _proAccent.withAlpha(45)
                        : _proBgControl,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    selCount > 1
                        ? '$selCount sel'
                        : '${_layers.length}',
                    style: TextStyle(
                      fontSize: 9.2,
                      fontFamily: 'Consolas',
                      color: selCount > 1 ? _proAccentLight : _proTextMuted,
                    ),
                  ),
                ),
                const Spacer(),
                if (_layers.length > 1)
                  Tooltip(
                    message: 'Select All Layers (Ctrl+A) • Shift+Click for Range',
                    child: InkWell(
                      onTap: _selectAllLayers,
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        height: 20,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: _proBgControl,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: _proBorder),
                        ),
                        child: const Center(
                          widthFactor: 1.0,
                          child: Text(
                            'All',
                            style: TextStyle(fontSize: 9, color: _proTextMuted),
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 5),
                // Layer Thumbnail Size (S | M | L)
                Container(
                  height: 20,
                  padding: const EdgeInsets.all(1.5),
                  decoration: BoxDecoration(
                    color: _proBgCard,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: _proBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final sz in const [(0, 'S'), (1, 'M'), (2, 'L')])
                        Tooltip(
                          message: sz.$1 == 0
                              ? 'Small Rows'
                              : (sz.$1 == 1 ? 'Medium Rows' : 'Large Thumbnails'),
                          child: InkWell(
                            onTap: () =>
                                setState(() => _layerRowSizeMode = sz.$1),
                            borderRadius: BorderRadius.circular(3),
                            child: Container(
                              width: 18,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _layerRowSizeMode == sz.$1
                                    ? _proAccent
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: Text(
                                sz.$2,
                                style: TextStyle(
                                  fontSize: 8.6,
                                  fontWeight: FontWeight.w700,
                                  color: _layerRowSizeMode == sz.$1
                                      ? Colors.white
                                      : _proTextMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Collapse Layers Panel',
                  child: InkWell(
                    onTap: () => setState(() => _showLayersPanel = false),
                    borderRadius: BorderRadius.circular(4),
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(Icons.chevron_right_rounded,
                          size: 16, color: _proTextMuted),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Blend Mode + Opacity Strip (Clean Photoshop Sub-Header)
          if (sel != null)
            Container(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
              decoration: const BoxDecoration(
                color: _proBgPanel,
                border: Border(bottom: BorderSide(color: _proBorderSubtle)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 26,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: _proBgControl,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: _proBorder),
                    ),
                    child: DropdownButton<String>(
                      value: sel.blendModeId,
                      isDense: true,
                      isExpanded: true,
                      underline: const SizedBox.shrink(),
                      dropdownColor: _proBgCard,
                      style: const TextStyle(fontSize: 10.5, color: _proText),
                      items: [
                        for (final e in PsLayer.blendModes.entries)
                          DropdownMenuItem(
                            value: e.key,
                            child: Text(e.value.label),
                          ),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        _pushUndo('Blend Mode');
                        setState(() => sel.blendModeId = v);
                      },
                    ),
                  ),
                  const SizedBox(height: 4),
                  _miniSlider(
                    'Opacity',
                    sel.opacity,
                    0.0,
                    1.0,
                    (v) => setState(() => sel.opacity = v),
                    suffix: '%',
                  ),
                ],
              ),
            ),

          // Full-Height Layer List (Shift+Click Range, Ctrl+Click Toggle, Backspace Delete!)
          Expanded(
            child: displayRows.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'No layers yet\nClick + New Layer, Group, or Open Image',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 10.5, color: _proTextDim),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 5, vertical: 3),
                    itemCount: displayRows.length,
                    itemBuilder: (_, rIdx) {
                      final entry = displayRows[rIdx];
                      final l = entry.layer;
                      final isChild = entry.isChild;
                      final isGroup = l.type == 'group';
                      final isSel = _isLayerSelected(l.id);
                      final isPrimarySel = l.id == _selectedLayerId;
                      final childCount = isGroup
                          ? _layers
                              .where((c) => c.type != 'group' && c.groupId == l.id)
                              .length
                          : 0;
                      final icon = switch (l.type) {
                        'group' => l.groupExpanded
                            ? Icons.folder_open_rounded
                            : Icons.folder_rounded,
                        'image' => Icons.image_outlined,
                        'paint' => Icons.brush_outlined,
                        'shape' => Icons.category_outlined,
                        'text' => Icons.title_rounded,
                        'gradient' => Icons.gradient_rounded,
                        'smart_object' => Icons.inventory_2_outlined,
                        'adjustment' => Icons.contrast_rounded,
                        _ => Icons.layers_outlined,
                      };

                      Widget buildLayerThumb() {
                        if ((l.type == 'image' || l.type == 'smart_object') &&
                            l.decodedImage != null) {
                          return ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: RawImage(
                              image: l.decodedImage,
                              width: thumbSize,
                              height: thumbSize,
                              fit: BoxFit.cover,
                            ),
                          );
                        }
                        if (l.type == 'gradient') {
                          return Container(
                            width: thumbSize,
                            height: thumbSize,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(3),
                              gradient: LinearGradient(
                                colors: [l.gradColor1, l.gradColor2],
                              ),
                            ),
                          );
                        }
                        if (l.type == 'text') {
                          return Center(
                            child: Text(
                              'T',
                              style: TextStyle(
                                fontSize: thumbSize * 0.52,
                                fontWeight: FontWeight.w800,
                                color: _proText,
                              ),
                            ),
                          );
                        }
                        if (l.type == 'shape') {
                          return Icon(icon,
                              size: thumbSize * 0.54, color: l.fillColor);
                        }
                        return Icon(
                          icon,
                          size: thumbSize * 0.54,
                          color: _proTextMuted,
                        );
                      }

                      final isBeingDragged = _draggingLayerId != null &&
                          (_draggingLayerId == l.id ||
                              (_selectedLayerIds.contains(_draggingLayerId) &&
                                  _selectedLayerIds.contains(l.id)));
                      final isDropTarget = _dragHoverLayerId == l.id;
                      final showDropAbove =
                          isDropTarget && _dragHoverPlacement == 'above';
                      final showDropBelow =
                          isDropTarget && _dragHoverPlacement == 'below';
                      final showDropInto =
                          isDropTarget && _dragHoverPlacement == 'into';

                      Widget dropLine() => Container(
                            height: 2.5,
                            margin: EdgeInsets.only(
                              left: isChild ? 16.0 : 2.0,
                              right: 2.0,
                              top: 1,
                              bottom: 1,
                            ),
                            decoration: BoxDecoration(
                              color: _proAccentLight,
                              borderRadius: BorderRadius.circular(2),
                              boxShadow: [
                                BoxShadow(
                                  color: _proAccent.withAlpha(160),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                          );

                      final dragCount = (_selectedLayerIds.contains(l.id) &&
                              _selectedLayerIds.length > 1)
                          ? _selectedLayerIds.length
                          : 1;

                      final isBaseClipped = _isBaseOfClippingMask(l);
                      final double rowLeftIndent =
                          (isChild ? 14.0 : 0.0) +
                              (l.clippedToBelow && !isGroup ? 12.0 : 0.0);

                      final rowCard = GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _handleLayerRowClick(l),
                        onSecondaryTapUp: (d) =>
                            _showLayerContextMenu(l, d.globalPosition),
                        child: Container(
                          margin: EdgeInsets.only(
                            bottom: _layerRowSizeMode == 0 ? 0.5 : 1.0,
                            left: rowLeftIndent,
                          ),
                          padding: EdgeInsets.symmetric(
                              horizontal: 4, vertical: rowVPad),
                          decoration: BoxDecoration(
                            color: showDropInto
                                ? _proAccent.withAlpha(72)
                                : (isSel
                                    ? _proAccent.withAlpha(42)
                                    : (isGroup ? _proBgControl : _proBgCard)),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: showDropInto
                                  ? _proAccentLight
                                  : (isSel
                                      ? (isPrimarySel
                                          ? _proAccent
                                          : _proAccent.withAlpha(155))
                                      : _proBorderSubtle),
                              width: showDropInto
                                  ? 1.5
                                  : (isPrimarySel ? 1.1 : 0.8),
                            ),
                          ),
                          child: Row(
                            children: [
                              // Subtle Drag Handle Grip Indicator
                              Padding(
                                padding: const EdgeInsets.only(right: 1),
                                child: Icon(
                                  Icons.drag_indicator_rounded,
                                  size: _layerRowSizeMode == 0 ? 10.5 : 11.5,
                                  color: _proTextDim,
                                ),
                              ),
                              // Visibility Eye
                              InkWell(
                                onTap: () {
                                  _pushUndo('Toggle Visibility');
                                  setState(() => l.visible = !l.visible);
                                  _scheduleCanvasTick();
                                },
                                child: Padding(
                                  padding: EdgeInsets.all(
                                      _layerRowSizeMode == 0 ? 1 : 1.5),
                                  child: Icon(
                                    l.visible
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                    size: rowIconSz,
                                    color: l.visible
                                        ? _proTextMuted
                                        : _proTextDim.withAlpha(120),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 3),

                              // Group Expand/Collapse Chevron
                              if (isGroup) ...[
                                InkWell(
                                  onTap: () => setState(
                                      () => l.groupExpanded = !l.groupExpanded),
                                  child: Icon(
                                    l.groupExpanded
                                        ? Icons.keyboard_arrow_down_rounded
                                        : Icons.keyboard_arrow_right_rounded,
                                    size: 15,
                                    color: _proTextMuted,
                                  ),
                                ),
                                const SizedBox(width: 2),
                              ],

                              if (l.clippedToBelow && !isGroup)
                                Tooltip(
                                  message:
                                      'Clipped to layer below — Click or Alt+Click to release',
                                  child: InkWell(
                                    onTap: () => _toggleClippingMask(l),
                                    borderRadius: BorderRadius.circular(3),
                                    child: const Padding(
                                      padding: EdgeInsets.only(
                                          right: 4, top: 2, bottom: 2),
                                      child: Icon(
                                        Icons.subdirectory_arrow_right_rounded,
                                        size: 14,
                                        color: _proAccentLight,
                                      ),
                                    ),
                                  ),
                                ),

                              // Layer Content Thumbnail
                              GestureDetector(
                                onTap: () => _handleLayerRowClick(l),
                                child: Container(
                                  width: thumbSize,
                                  height: thumbSize,
                                  decoration: BoxDecoration(
                                    color: _proBgHeader,
                                    borderRadius: BorderRadius.circular(3),
                                    border: Border.all(
                                      color: (isPrimarySel && !_editingMask)
                                          ? Colors.white70
                                          : _proBorder,
                                      width: (isPrimarySel && !_editingMask)
                                          ? 1.2
                                          : 0.8,
                                    ),
                                  ),
                                  child: buildLayerThumb(),
                                ),
                              ),

                              // Photoshop Mask Link/Unlink Chain + Mask Thumbnail (Click Mask -> Press Delete to delete MASK ONLY!)
                              if (l.hasMask && !isGroup) ...[
                                const SizedBox(width: 2),
                                Tooltip(
                                  message: l.maskLinked
                                      ? 'Mask Linked to Layer (Click to Unlink)'
                                      : 'Mask Unlinked (Click to Re-Link)',
                                  child: InkWell(
                                    onTap: () {
                                      setState(() {
                                        l.maskLinked = !l.maskLinked;
                                        _statusText = l.maskLinked
                                            ? 'Linked Mask to "${l.name}"'
                                            : 'Unlinked Mask from "${l.name}" — move layer/mask independently!';
                                      });
                                    },
                                    borderRadius: BorderRadius.circular(3),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 1.5, vertical: 2),
                                      child: Icon(
                                        l.maskLinked
                                            ? Icons.link_rounded
                                            : Icons.link_off_rounded,
                                        size: _layerRowSizeMode == 0
                                            ? 10.5
                                            : 12.0,
                                        color: l.maskLinked
                                            ? _proAccentLight
                                            : _proTextDim,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Tooltip(
                                  message:
                                      'Click to Select Mask (Paint with B • Press Backspace/Trash to delete Mask ONLY!)',
                                  child: GestureDetector(
                                    onTap: () => _handleLayerRowClick(l,
                                        fromMaskThumb: true),
                                    onSecondaryTapUp: (d) =>
                                        _showLayerContextMenu(
                                            l, d.globalPosition),
                                    child: Container(
                                      width:
                                          (thumbSize * 0.88).clamp(13.0, 24.0),
                                      height:
                                          (thumbSize * 0.88).clamp(13.0, 24.0),
                                      decoration: BoxDecoration(
                                        color: l.maskInverted
                                            ? Colors.black
                                            : Colors.white,
                                        borderRadius: BorderRadius.circular(3),
                                        border: Border.all(
                                          color: (isPrimarySel && _editingMask)
                                              ? _proAccentLight
                                              : Colors.white54,
                                          width: (isPrimarySel && _editingMask)
                                              ? 2.0
                                              : 0.9,
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.masks_rounded,
                                        size: _layerRowSizeMode == 0
                                            ? 9.5
                                            : 11.5,
                                        color: l.maskInverted
                                            ? Colors.white70
                                            : Colors.black87,
                                      ),
                                    ),
                                  ),
                                ),
                              ],

                              const SizedBox(width: 5),
                              Expanded(
                                child: _renamingLayerId == l.id
                                    ? SizedBox(
                                        height: _layerRowSizeMode == 0 ? 18 : 20,
                                        child: TextField(
                                          controller: _layerRenameCtrl,
                                          focusNode: _layerRenameFocusNode,
                                          autofocus: true,
                                          style: TextStyle(
                                            fontSize: titleFontSz,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                          ),
                                          cursorColor: _proAccentLight,
                                          decoration: InputDecoration(
                                            isDense: true,
                                            filled: true,
                                            fillColor: _proBgHeader,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                    horizontal: 5, vertical: 2),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                              borderSide: const BorderSide(
                                                  color: _proAccent),
                                            ),
                                            focusedBorder: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                              borderSide: const BorderSide(
                                                  color: _proAccentLight,
                                                  width: 1.2),
                                            ),
                                          ),
                                          onSubmitted: (_) =>
                                              _commitLayerRename(),
                                          onTapOutside: (_) =>
                                              _commitLayerRename(),
                                        ),
                                      )
                                    : GestureDetector(
                                        behavior: HitTestBehavior.translucent,
                                        onDoubleTap: () =>
                                            _startRenamingLayer(l),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              l.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: titleFontSz,
                                                height: 1.12,
                                                fontWeight: isSel
                                                    ? FontWeight.w600
                                                    : FontWeight.w500,
                                                decoration: isBaseClipped
                                                    ? TextDecoration.underline
                                                    : TextDecoration.none,
                                                decorationColor:
                                                    _proAccentLight,
                                                color: _proText,
                                              ),
                                            ),
                                            if (_layerRowSizeMode > 0)
                                              Text(
                                                isGroup
                                                    ? 'Group ($childCount) • ${(l.opacity * 100).round()}%'
                                                    : '${l.type[0].toUpperCase()}${l.type.substring(1)}${l.clippedToBelow ? " • Clipped" : ""}${l.hasMask ? " • Mask" : ""} • ${(l.opacity * 100).round()}%',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize:
                                                      _layerRowSizeMode == 1
                                                          ? 7.9
                                                          : 8.3,
                                                  height: 1.08,
                                                  color: _proTextDim,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                              ),

                              // Quick Rename Pencil on Primary Selected Layer (or Confirm Tick while renaming)
                              if (_renamingLayerId == l.id)
                                Tooltip(
                                  message: 'Save Layer Name (Enter)',
                                  child: InkWell(
                                    onTap: () => _commitLayerRename(),
                                    child: const Padding(
                                      padding: EdgeInsets.only(left: 3, right: 3),
                                      child: Icon(Icons.check_rounded,
                                          size: 13, color: Color(0xFF4ADE80)),
                                    ),
                                  ),
                                )
                              else if (isPrimarySel)
                                Tooltip(
                                  message: 'Rename Layer (or Double-Click Name)',
                                  child: InkWell(
                                    onTap: () => _startRenamingLayer(l),
                                    child: Padding(
                                      padding: const EdgeInsets.only(
                                          left: 2, right: 3),
                                      child: Icon(
                                        Icons.edit_outlined,
                                        size: _layerRowSizeMode == 0
                                            ? 11.0
                                            : 12.0,
                                        color: _proTextMuted,
                                      ),
                                    ),
                                  ),
                                ),

                              // Live fx Badge (Click to open Layer Styles)
                              if (!isGroup && l.hasAnyFx)
                                Tooltip(
                                  message: 'Edit Layer Styles (fx)',
                                  child: InkWell(
                                    onTap: () => _showLayerStylesFxDialog(l),
                                    borderRadius: BorderRadius.circular(3),
                                    child: Container(
                                      margin: const EdgeInsets.only(right: 4),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 4, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: _proAccent.withAlpha(45),
                                        borderRadius: BorderRadius.circular(3),
                                        border: Border.all(
                                            color: _proAccent.withAlpha(130)),
                                      ),
                                      child: const Text(
                                        'fx',
                                        style: TextStyle(
                                          fontSize: 8.8,
                                          fontStyle: FontStyle.italic,
                                          fontWeight: FontWeight.w800,
                                          color: _proAccentLight,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                              // Group / Ungroup Quick Toggle
                              if (!isGroup)
                                Tooltip(
                                  message: l.groupId != null
                                      ? 'Remove from Group'
                                      : 'Add to Group Folder',
                                  child: InkWell(
                                    onTap: () => _toggleLayerGroupMembership(l),
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 4),
                                      child: Icon(
                                        l.groupId != null
                                            ? Icons.drive_file_move_rtl_outlined
                                            : Icons.create_new_folder_outlined,
                                        size: 13,
                                        color: l.groupId != null
                                            ? _proAccentLight
                                            : _proTextDim,
                                      ),
                                    ),
                                  ),
                                ),

                              // Lock Toggle
                              InkWell(
                                onTap: () {
                                  _pushUndo(l.locked ? 'Unlock Layer' : 'Lock Layer');
                                  setState(() => l.locked = !l.locked);
                                },
                                child: Icon(
                                  l.locked
                                      ? Icons.lock_rounded
                                      : Icons.lock_open_rounded,
                                  size: 12.5,
                                  color: l.locked ? _proText : _proTextDim,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );

                      return Builder(
                        builder: (rowCtx) => DragTarget<String>(
                          onWillAcceptWithDetails: (details) =>
                              details.data != l.id,
                          onMove: (details) {
                            final box =
                                rowCtx.findRenderObject() as RenderBox?;
                            if (box == null) return;
                            final localY =
                                box.globalToLocal(details.offset).dy;
                            final h = math.max(1.0, box.size.height);
                            final draggedIsGroup = _layers.any((x) =>
                                x.id == details.data && x.type == 'group');
                            String nextPlace;
                            if (isGroup && !draggedIsGroup) {
                              if (localY < h * 0.28) {
                                nextPlace = 'above';
                              } else if (localY > h * 0.72) {
                                nextPlace = 'below';
                              } else {
                                nextPlace = 'into';
                              }
                            } else {
                              nextPlace =
                                  (localY < h * 0.5) ? 'above' : 'below';
                            }
                            if (_dragHoverLayerId != l.id ||
                                _dragHoverPlacement != nextPlace) {
                              setState(() {
                                _dragHoverLayerId = l.id;
                                _dragHoverPlacement = nextPlace;
                              });
                            }
                          },
                          onLeave: (_) {
                            if (_dragHoverLayerId == l.id) {
                              setState(() {
                                _dragHoverLayerId = null;
                                _dragHoverPlacement = null;
                              });
                            }
                          },
                          onAcceptWithDetails: (details) {
                            final place = (_dragHoverLayerId == l.id &&
                                    _dragHoverPlacement != null)
                                ? _dragHoverPlacement!
                                : 'above';
                            _reorderDraggedLayers(
                              draggedId: details.data,
                              targetLayerId: l.id,
                              placement: place,
                            );
                          },
                          builder: (_, __, ___) => Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (showDropAbove) dropLine(),
                              Draggable<String>(
                                data: l.id,
                                axis: Axis.vertical,
                                maxSimultaneousDrags:
                                    _renamingLayerId == l.id ? 0 : 1,
                                dragAnchorStrategy: pointerDragAnchorStrategy,
                                onDragStarted: () => setState(() {
                                  _draggingLayerId = l.id;
                                }),
                                onDragEnd: (_) {
                                  if (_draggingLayerId != null ||
                                      _dragHoverLayerId != null) {
                                    setState(() {
                                      _draggingLayerId = null;
                                      _dragHoverLayerId = null;
                                      _dragHoverPlacement = null;
                                    });
                                  }
                                },
                                onDraggableCanceled: (_, __) {
                                  if (_draggingLayerId != null ||
                                      _dragHoverLayerId != null) {
                                    setState(() {
                                      _draggingLayerId = null;
                                      _dragHoverLayerId = null;
                                      _dragHoverPlacement = null;
                                    });
                                  }
                                },
                                feedback: Transform.translate(
                                  offset: const Offset(10, -14),
                                  child: Material(
                                    color: Colors.transparent,
                                    elevation: 8,
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      height: 30,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10),
                                      decoration: BoxDecoration(
                                        color: _proBgHeader.withAlpha(245),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                            color: _proAccentLight, width: 1.2),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(icon,
                                              size: 14,
                                              color: _proAccentLight),
                                          const SizedBox(width: 6),
                                          Text(
                                            dragCount > 1
                                                ? 'Moving $dragCount Layers'
                                                : l.name,
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w600,
                                              color: _proText,
                                              decoration: TextDecoration.none,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                childWhenDragging: Opacity(
                                  opacity: 0.35,
                                  child: rowCard,
                                ),
                                child: isBeingDragged
                                    ? Opacity(opacity: 0.35, child: rowCard)
                                    : rowCard,
                              ),
                              if (showDropBelow) dropLine(),
                              // PHOTOSHOP ALT+CLICK SEAM BETWEEN TWO LAYERS (Hover + Click while holding Alt to Clip / Unclip!)
                              if (!isGroup &&
                                  rIdx < displayRows.length - 1 &&
                                  _canClipLayerToBelow(l))
                                MouseRegion(
                                  cursor: _altHeld
                                      ? SystemMouseCursors.click
                                      : SystemMouseCursors.basic,
                                  onEnter: (_) {
                                    if (_altHeld ||
                                        HardwareKeyboard
                                            .instance.isAltPressed) {
                                      setState(() {
                                        _altHeld = true;
                                        _altHoverClipLayerId = l.id;
                                      });
                                    }
                                  },
                                  onHover: (_) {
                                    final altNow = HardwareKeyboard
                                        .instance.isAltPressed;
                                    if (altNow &&
                                        _altHoverClipLayerId != l.id) {
                                      setState(() {
                                        _altHeld = true;
                                        _altHoverClipLayerId = l.id;
                                      });
                                    } else if (!altNow &&
                                        _altHoverClipLayerId == l.id) {
                                      setState(() {
                                        _altHeld = false;
                                        _altHoverClipLayerId = null;
                                      });
                                    }
                                  },
                                  onExit: (_) {
                                    if (_altHoverClipLayerId == l.id) {
                                      setState(
                                          () => _altHoverClipLayerId = null);
                                    }
                                  },
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      if (_altHeld ||
                                          HardwareKeyboard
                                              .instance.isAltPressed) {
                                        _toggleClippingMask(l);
                                      }
                                    },
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 90),
                                      height: _altHoverClipLayerId == l.id
                                          ? 18
                                          : (_altHeld ? 8 : 1.5),
                                      alignment: Alignment.center,
                                      child: _altHoverClipLayerId == l.id
                                          ? Row(
                                              children: [
                                                Expanded(
                                                  child: Container(
                                                    height: 1.5,
                                                    color: _proAccentLight,
                                                  ),
                                                ),
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 6,
                                                      vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: _proAccent,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            4),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      const Icon(
                                                        Icons
                                                            .subdirectory_arrow_right_rounded,
                                                        size: 11,
                                                        color: Colors.white,
                                                      ),
                                                      const SizedBox(width: 3),
                                                      Text(
                                                        l.clippedToBelow
                                                            ? 'Release Clip'
                                                            : 'Clip to Below',
                                                        style: const TextStyle(
                                                          fontSize: 8.8,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: Colors.white,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                Expanded(
                                                  child: Container(
                                                    height: 1.5,
                                                    color: _proAccentLight,
                                                  ),
                                                ),
                                              ],
                                            )
                                          : (_altHeld
                                              ? Container(
                                                  height: 1.0,
                                                  margin: const EdgeInsets
                                                      .symmetric(horizontal: 6),
                                                  color: _proAccent
                                                      .withAlpha(110),
                                                )
                                              : const SizedBox.shrink()),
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

          // Responsive Auto-Wrapping Photoshop Layers Footer Bar
          // Single line when panel is wide; wraps neatly onto 2 rows when dragged narrower so NO tool ever hides!
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            decoration: const BoxDecoration(
              color: _proBgHeader,
              border: Border(top: BorderSide(color: _proBorder)),
            ),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _layerIconBtn(
                  Icons.add_box_outlined,
                  'New Empty Layer (+)',
                  () => _addNewEmptyLayer(),
                ),
                _layerIconBtn(
                  Icons.create_new_folder_outlined,
                  'New Group Folder (Ctrl+G • Wraps Selected)',
                  () => _addLayerGroup(wrapSelected: selCount > 0),
                ),
                _layerIconBtn(
                  Icons.add_photo_alternate_outlined,
                  'Import Image Layer',
                  _pickAndImportImage,
                ),
                _layerIconBtn(
                  Icons.title_rounded,
                  'Add Text Layer',
                  () => _addTextLayerAt(
                      Offset(_docWidth / 2.0, _docHeight / 2.0)),
                ),
                _layerIconBtn(
                  Icons.auto_awesome_outlined,
                  'Layer Styles (fx: Stroke, Glow, Overlay, Bevel)',
                  (sel == null ||
                          sel.type == 'group' ||
                          sel.type == 'adjustment')
                      ? null
                      : () => _showLayerStylesFxDialog(sel),
                  color: (sel != null && sel.hasAnyFx) ? _proAccentLight : null,
                ),
                PopupMenuButton<String>(
                  tooltip: 'Add Adjustment Layer (Brightness, Hue/Sat, Levels, Color)',
                  color: _proBgPanel,
                  onSelected: _addAdjustmentLayer,
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'brightness_contrast',
                      height: 30,
                      child: Text('Brightness / Contrast',
                          style: TextStyle(fontSize: 11, color: _proText)),
                    ),
                    PopupMenuItem(
                      value: 'hue_saturation',
                      height: 30,
                      child: Text('Hue / Saturation',
                          style: TextStyle(fontSize: 11, color: _proText)),
                    ),
                    PopupMenuItem(
                      value: 'color_balance',
                      height: 30,
                      child: Text('Color Balance (RGB)',
                          style: TextStyle(fontSize: 11, color: _proText)),
                    ),
                    PopupMenuItem(
                      value: 'curves_levels',
                      height: 30,
                      child: Text('Curves / Levels',
                          style: TextStyle(fontSize: 11, color: _proText)),
                    ),
                    PopupMenuItem(
                      value: 'solid_color',
                      height: 30,
                      child: Text('Solid Color Fill',
                          style: TextStyle(fontSize: 11, color: _proText)),
                    ),
                  ],
                  child: const SizedBox(
                    width: 24,
                    height: 24,
                    child: Icon(Icons.contrast_rounded,
                        size: 14.5, color: _proTextMuted),
                  ),
                ),
                _layerIconBtn(
                  Icons.inventory_2_outlined,
                  sel != null && sel.type == 'smart_object'
                      ? 'Unpack Smart Object'
                      : 'Convert Selected to Smart Object (${_sc('layer_smart_object')})',
                  selCount == 0 ? null : _convertSelectedToSmartObject,
                  color: (sel != null && sel.type == 'smart_object')
                      ? _proAccentLight
                      : null,
                ),
                _layerIconBtn(
                  Icons.masks_outlined,
                  'Add / Paint Layer Mask (${_sc('layer_toggle_mask')})',
                  (sel == null || sel.type == 'group')
                      ? null
                      : () => _addOrToggleLayerMask(),
                ),
                _layerIconBtn(
                  Icons.subdirectory_arrow_right_rounded,
                  sel != null && sel.clippedToBelow
                      ? 'Release Clipping Mask (${_sc('layer_clipping_mask')} or Alt+Click between layers)'
                      : 'Create Clipping Mask (${_sc('layer_clipping_mask')} or Alt+Click between layers)',
                  (sel != null &&
                          (_canClipLayerToBelow(sel) || sel.clippedToBelow))
                      ? () => _toggleClippingMask(sel)
                      : null,
                  color: (sel != null && sel.clippedToBelow)
                      ? _proAccentLight
                      : null,
                ),
                _layerIconBtn(
                  Icons.arrow_upward_rounded,
                  'Move Layer Up',
                  (sel == null || _layers.indexOf(sel) >= _layers.length - 1)
                      ? null
                      : () {
                          final idx = _layers.indexOf(sel);
                          _pushUndo('Move Layer Up');
                          setState(() {
                            final item = _layers.removeAt(idx);
                            _layers.insert(idx + 1, item);
                            _sanitizeClippingMasks();
                          });
                          _scheduleCanvasTick();
                        },
                ),
                _layerIconBtn(
                  Icons.arrow_downward_rounded,
                  'Move Layer Down',
                  (sel == null || _layers.indexOf(sel) <= 0)
                      ? null
                      : () {
                          final idx = _layers.indexOf(sel);
                          _pushUndo('Move Layer Down');
                          setState(() {
                            final item = _layers.removeAt(idx);
                            _layers.insert(idx - 1, item);
                            _sanitizeClippingMasks();
                          });
                          _scheduleCanvasTick();
                        },
                ),
                _layerIconBtn(
                  Icons.copy_outlined,
                  'Duplicate Selected Layer (${_sc('layer_duplicate')})',
                  (sel == null || sel.type == 'group')
                      ? null
                      : _duplicateSelectedLayer,
                ),
                _layerIconBtn(
                  (_editingMask && sel != null && sel.hasMask)
                      ? Icons.layers_clear_outlined
                      : Icons.delete_outline_rounded,
                  (_editingMask && sel != null && sel.hasMask)
                      ? 'Delete Layer Mask ONLY (Keeps "${sel.name}" intact • Backspace)'
                      : (selCount > 1
                          ? 'Delete $selCount Selected Layers (Backspace)'
                          : 'Delete Selected Layer (Backspace)'),
                  selCount == 0
                      ? null
                      : () {
                          if (_editingMask && sel != null && sel.hasMask) {
                            _deleteLayerMaskOnly(sel);
                          } else {
                            _deleteSelectedLayers();
                          }
                        },
                  color: _proDanger,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _layerIconBtn(IconData icon, String tip, VoidCallback? onTap,
      {Color? color}) {
    return Tooltip(
      message: tip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          width: 24,
          height: 24,
          child: Icon(
            icon,
            size: 15,
            color: onTap == null
                ? _proTextDim.withAlpha(100)
                : (color ?? _proTextMuted),
          ),
        ),
      ),
    );
  }

  /// Unified Photoshop-Style Contextual Task Bar with Embedded Gemini AI Generate / Edit / FX!
  Widget _buildContextualFloatingAiBar(StudioThemePalette th) {
    final hasSelection = (_selectionRect != null &&
            _selectionRect!.width.abs() > 4 &&
            _selectionRect!.height.abs() > 4) ||
        _penNodes.length >= 3;
    final sel = _selectedLayer;
    final isText = sel != null && sel.type == 'text';
    final hasKey = AiToolsService.geminiApiKey.trim().isNotEmpty;

    Widget btn(String label, IconData icon, VoidCallback? onTap,
        {bool primary = false}) {
      return InkWell(
        onTap: _isBusy ? null : onTap,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: primary ? _proAccent : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(icon,
                  size: 12.5, color: primary ? Colors.white : _proTextMuted),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10.2,
                  fontWeight: primary ? FontWeight.w600 : FontWeight.w500,
                  color: primary ? Colors.white : _proText,
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget modeTab(String id, String label, String tip) {
      final active = _ctxAiMode == id;
      return Tooltip(
        message: tip,
        child: InkWell(
          onTap: () => setState(() => _ctxAiMode = id),
          borderRadius: BorderRadius.circular(4),
          child: Container(
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            decoration: BoxDecoration(
              color: active ? _proAccent : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Center(
              widthFactor: 1.0,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 9.6,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? Colors.white : _proTextMuted,
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget vSep() => Container(
          width: 1,
          height: 14,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          color: _proBorder,
        );

    // EXPANDED AI PROMPT MODE (Direct Gemini Generate / Gemini Edit / Offline FX right in Contextual Bar!)
    if (_ctxAiPromptOpen) {
      final hint = switch (_ctxAiMode) {
        'generate' => 'Describe new image to generate with Gemini (EN / Urdu)...',
        'fx' => 'Quick FX: e.g. "blur bg", "warm cinematic", "upscale 2x"...',
        _ => hasSelection
            ? 'Describe what to generate inside selection (Gemini AI)...'
            : 'Describe how to edit this image with Gemini (EN / Urdu)...',
      };
      final runLabel = _ctxAiMode == 'generate'
          ? 'Generate'
          : (_ctxAiMode == 'fx' ? 'Apply' : 'Edit');

      return Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: _proBgHeader.withAlpha(248),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: _proAccent.withAlpha(155)),
          boxShadow: const [
            BoxShadow(
                color: Colors.black54, blurRadius: 12, offset: Offset(0, 3)),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Tooltip(
              message: 'Back to Quick Tools',
              child: InkWell(
                onTap: () => setState(() => _ctxAiPromptOpen = false),
                borderRadius: BorderRadius.circular(4),
                child: const SizedBox(
                  width: 24,
                  height: 24,
                  child: Icon(Icons.arrow_back_rounded,
                      size: 14.5, color: _proTextMuted),
                ),
              ),
            ),
            const SizedBox(width: 3),
            // 3 Clear Modes: Generate (New Image) | Edit (Current Canvas/Selection) | FX (Offline)
            Container(
              height: 24,
              padding: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                color: _proBgCard,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: _proBorder),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  modeTab('generate', 'Generate',
                      'Generate a brand-new image layer with Gemini AI'),
                  modeTab('edit', 'Edit',
                      'Edit current image or selected area with Gemini AI'),
                  modeTab('fx', 'FX',
                      'Fast offline color, blur & cutout commands (no API key needed)'),
                ],
              ),
            ),
            const SizedBox(width: 7),
            SizedBox(
              width: 270,
              height: 26,
              child: TextField(
                controller: _aiCmdCtrl,
                focusNode: _aiCmdFocusNode,
                style: const TextStyle(fontSize: 10.8, color: _proText),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: _proBgCard,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  hintText: hint,
                  hintStyle: const TextStyle(fontSize: 9.8, color: _proTextDim),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(4),
                    borderSide: const BorderSide(color: _proBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(4),
                    borderSide: const BorderSide(color: _proBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(4),
                    borderSide: const BorderSide(color: _proAccent),
                  ),
                ),
                onSubmitted: (_) => _runContextualAiPrompt(),
              ),
            ),
            const SizedBox(width: 6),
            btn(
              _isBusy ? 'Working...' : runLabel,
              Icons.auto_awesome_rounded,
              _isBusy ? null : _runContextualAiPrompt,
              primary: true,
            ),
            if (!hasKey && _ctxAiMode != 'fx') ...[
              const SizedBox(width: 4),
              Tooltip(
                message: 'Add your Gemini API Key to enable AI Generate & Edit',
                child: InkWell(
                  onTap: _showGeminiKeyDialog,
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    height: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    decoration: BoxDecoration(
                      color: _proBgControl,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: _proBorder),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.key_rounded,
                            size: 12, color: _proAccentLight),
                        SizedBox(width: 4),
                        Text('API Key',
                            style: TextStyle(fontSize: 9.6, color: _proText)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            vSep(),
            Tooltip(
              message: 'Hide Contextual Bar',
              child: InkWell(
                onTap: () => setState(() {
                  _ctxAiPromptOpen = false;
                  _showContextualBar = false;
                }),
                borderRadius: BorderRadius.circular(4),
                child: const SizedBox(
                  width: 22,
                  height: 22,
                  child: Icon(Icons.close_rounded,
                      size: 13.5, color: _proTextDim),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // COMPACT QUICK-ACTION CONTEXTUAL BAR (Single Clean Row!)
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: _proBgHeader.withAlpha(242),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: _proBorder),
        boxShadow: const [
          BoxShadow(
              color: Colors.black45, blurRadius: 10, offset: Offset(0, 3)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_layers.isEmpty) ...[
            btn(
              'AI Generate',
              Icons.auto_awesome_rounded,
              () {
                setState(() {
                  _ctxAiMode = 'generate';
                  _ctxAiPromptOpen = true;
                });
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _aiCmdFocusNode.requestFocus();
                });
              },
              primary: true,
            ),
            vSep(),
            btn('Open Image', Icons.add_photo_alternate_outlined,
                _pickAndImportImage),
            btn(
              'Add Text',
              Icons.title_rounded,
              () => _addTextLayerAt(Offset(_docWidth / 2.0, _docHeight / 2.0)),
            ),
          ] else if (hasSelection) ...[
            btn(
              'AI Fill / Edit',
              Icons.auto_awesome_rounded,
              () {
                setState(() {
                  _ctxAiMode = 'edit';
                  _ctxAiPromptOpen = true;
                });
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _aiCmdFocusNode.requestFocus();
                });
              },
              primary: true,
            ),
            vSep(),
            btn('Erase', Icons.auto_fix_normal_outlined, _handleAiMagicEraser),
            btn('Mask', Icons.masks_outlined,
                () => _applyPathOrSelectionAsMask(keepInside: true)),
          ] else if (isText) ...[
            btn(
              'Edit Text',
              Icons.edit_outlined,
              () => _openInlineCanvasTextEditor(sel, selectAll: true),
              primary: true,
            ),
            vSep(),
            btn('AI Prompt', Icons.auto_awesome_outlined, () {
              setState(() {
                _ctxAiMode = 'generate';
                _ctxAiPromptOpen = true;
              });
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _aiCmdFocusNode.requestFocus();
              });
            }),
            btn('Behind Subject', Icons.flip_to_back_rounded,
                _handleAiTextBehindSubject),
            PopupMenuButton<String>(
              tooltip: 'More Text Actions',
              color: _proBgPanel,
              onSelected: (v) {
                if (v == 'titles') _handleAiThumbnailAssistant();
                if (v == 'contrast') {
                  setState(() {
                    sel.textColor = const Color(0xFFFACC15);
                    sel.strokeColor = Colors.black;
                    sel.strokeWidth = 6.0;
                    sel.dropShadowEnabled = true;
                  });
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'titles',
                  height: 30,
                  child: Text('AI Viral Titles',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
                PopupMenuItem(
                  value: 'contrast',
                  height: 30,
                  child: Text('Auto High Contrast',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
              ],
              child: const SizedBox(
                width: 24,
                height: 24,
                child: Icon(Icons.more_horiz_rounded,
                    size: 15, color: _proTextMuted),
              ),
            ),
          ] else ...[
            btn(
              'AI Generate / Edit',
              Icons.auto_awesome_rounded,
              () {
                setState(() {
                  _ctxAiMode = 'edit';
                  _ctxAiPromptOpen = true;
                });
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _aiCmdFocusNode.requestFocus();
                });
              },
              primary: true,
            ),
            vSep(),
            btn('Remove BG', Icons.auto_fix_high_rounded,
                _handleRemoveBackgroundOnSelected),
            btn('Select Subject', Icons.ads_click_rounded,
                _handleAiSmartSelect),
            PopupMenuButton<String>(
              tooltip: 'More AI Tools',
              color: _proBgPanel,
              onSelected: (v) {
                if (v == 'upscale2') _handleAiUpscale(2);
                if (v == 'behind') _handleAiTextBehindSubject();
                if (v == 'relight') _handleAiLowLightRelight();
                if (v == 'studiobg') _handleAiStudioBackground();
                if (v == 'apikey') _showGeminiKeyDialog();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'upscale2',
                  height: 30,
                  child: Text('Upscale 2x (HD)',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
                PopupMenuItem(
                  value: 'relight',
                  height: 30,
                  child: Text('Auto Studio Relight',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
                PopupMenuItem(
                  value: 'behind',
                  height: 30,
                  child: Text('Text Behind Subject',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
                PopupMenuItem(
                  value: 'studiobg',
                  height: 30,
                  child: Text('Generate Studio BG',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
                PopupMenuItem(
                  value: 'apikey',
                  height: 30,
                  child: Text('Gemini API Key Settings',
                      style: TextStyle(fontSize: 11, color: _proAccentLight)),
                ),
              ],
              child: const SizedBox(
                width: 24,
                height: 24,
                child: Icon(Icons.more_horiz_rounded,
                    size: 15, color: _proTextMuted),
              ),
            ),
          ],
          vSep(),
          Tooltip(
            message: 'Hide Contextual Bar',
            child: InkWell(
              onTap: () => setState(() => _showContextualBar = false),
              borderRadius: BorderRadius.circular(4),
              child: const SizedBox(
                width: 22,
                height: 22,
                child: Icon(Icons.close_rounded,
                    size: 13.5, color: _proTextDim),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRightAiStudioTab(StudioThemePalette th) {
    final hasKey = AiToolsService.geminiApiKey.trim().isNotEmpty;
    final hasSelection = (_selectionRect != null &&
            _selectionRect!.width.abs() > 4 &&
            _selectionRect!.height.abs() > 4) ||
        _penNodes.length >= 3 ||
        (_selectedLayer?.hasMask == true &&
            (_selectedLayer?.maskStrokes.isNotEmpty ?? false));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 0. Cloud Gemini API Key Status Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: hasKey
                  ? const Color(0xFF10B981).withAlpha(130)
                  : const Color(0xFFF59E0B).withAlpha(130),
            ),
          ),
          child: Row(
            children: [
              Icon(
                hasKey ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                size: 14,
                color: hasKey
                    ? const Color(0xFF4ADE80)
                    : const Color(0xFFFBBF24),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  hasKey
                      ? 'Cloud Generative AI Ready (Gemini)'
                      : 'Offline AI Active • Add Gemini Key for Cloud Gen',
                  style: const TextStyle(
                      fontSize: 9.6,
                      fontWeight: FontWeight.bold,
                      color: Colors.white),
                ),
              ),
              TextButton(
                onPressed: _showGeminiKeyDialog,
                style: TextButton.styleFrom(
                    minimumSize: const Size(0, 24),
                    padding: const EdgeInsets.symmetric(horizontal: 6)),
                child: Text(hasKey ? 'Edit Key' : '+ Key',
                    style: const TextStyle(fontSize: 9.6)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 1. OFFLINE / HYBRID CPU-FRIENDLY AI TOOLS
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _proBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.memory_rounded,
                      size: 13.5, color: Color(0xFF22D3EE)),
                  SizedBox(width: 5),
                  Text('OFFLINE / FAST AI IMAGE TOOLS',
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.4,
                          color: Color(0xFF67E8F9))),
                ],
              ),
              const SizedBox(height: 6),
              ElevatedButton.icon(
                onPressed: _isBusy ? null : _handleAiMagicEraser,
                style: ElevatedButton.styleFrom(
                  backgroundColor: hasSelection
                      ? const Color(0xFFF59E0B)
                      : th.bgSurface,
                  foregroundColor: hasSelection ? Colors.black : Colors.white70,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                ),
                icon: const Icon(Icons.auto_fix_normal_rounded, size: 14),
                label: Text(
                  hasSelection
                      ? 'AI Magic Eraser (Erase Selected Area)'
                      : 'AI Magic Eraser (Select M / P / Mask First)',
                  style: const TextStyle(
                      fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isBusy ? null : _handleAiSmartSelect,
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 28),
                          padding: const EdgeInsets.symmetric(horizontal: 5)),
                      icon: const Icon(Icons.ads_click_rounded,
                          size: 13, color: Color(0xFF38BDF8)),
                      label: const Text('Smart Select',
                          style: TextStyle(fontSize: 9.5)),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isBusy ? null : _handleAiLowLightRelight,
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 28),
                          padding: const EdgeInsets.symmetric(horizontal: 5)),
                      icon: const Icon(Icons.wb_sunny_rounded,
                          size: 13, color: Color(0xFFFBBF24)),
                      label: const Text('AI Relight',
                          style: TextStyle(fontSize: 9.5)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _isBusy ? null : () => _handleAiUpscale(2),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF06B6D4),
                        foregroundColor: Colors.black,
                        minimumSize: const Size(0, 28),
                        padding: EdgeInsets.zero,
                      ),
                      icon: const Icon(Icons.hd_rounded, size: 14),
                      label: const Text('Upscale 2x',
                          style: TextStyle(
                              fontSize: 9.8, fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isBusy ? null : () => _handleAiUpscale(4),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 28),
                        padding: EdgeInsets.zero,
                      ),
                      icon: const Icon(Icons.four_k_rounded, size: 14),
                      label: const Text('Upscale 4x',
                          style: TextStyle(fontSize: 9.8)),
                    ),
                  ),
                ],
              ),
              const Divider(height: 12),
              _miniSlider('DSLR Bokeh', _depthBokehSigma, 4, 42,
                  (v) => setState(() => _depthBokehSigma = v),
                  suffix: 'px', activeColor: const Color(0xFFC084FC)),
              ElevatedButton.icon(
                onPressed: _isBusy ? null : _handleAiTextBehindSubject,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                ),
                icon: const Icon(Icons.flip_to_back_rounded, size: 14),
                label: const Text('Text Behind Subject + Depth Bokeh',
                    style:
                        TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 2. CLOUD GENERATIVE AI (FIREFLY LEVEL)
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _proBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.auto_awesome_rounded,
                      size: 13.5, color: Color(0xFFD8B4FE)),
                  SizedBox(width: 5),
                  Text('GENERATIVE AI (FILL / EXPAND / BG / OCR)',
                      style: TextStyle(
                          fontSize: 9.8,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.3,
                          color: _proText)),
                ],
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _genFillPromptCtrl,
                focusNode: _genFillFocusNode,
                style: const TextStyle(fontSize: 10.8),
                decoration: const InputDecoration(
                  labelText: 'Generative Fill Prompt (Select area first)',
                  hintText: 'e.g. dark marble podium with warm rim light',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 5),
              ElevatedButton.icon(
                onPressed: _isBusy ? null : _handleAiGenerativeFill,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                ),
                icon: const Icon(Icons.auto_awesome_rounded, size: 14),
                label: const Text('AI Generative Fill (In Selection)',
                    style:
                        TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 7),
              const Text('AI Generative Expand (Outpainting):',
                  style: TextStyle(fontSize: 9.6, color: Colors.white60)),
              const SizedBox(height: 4),
              Row(
                children: [
                  for (final ex in const [
                    ('16:9', 1920, 1080),
                    ('9:16', 1080, 1920),
                    ('1:1', 1080, 1080),
                    ('4:5', 1080, 1350),
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: OutlinedButton(
                          onPressed: _isBusy
                              ? null
                              : () => _handleAiGenerativeExpand(ex.$2, ex.$3),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 25),
                            padding: EdgeInsets.zero,
                          ),
                          child: Text(ex.$1,
                              style: const TextStyle(fontSize: 9.4)),
                        ),
                      ),
                    ),
                ],
              ),
              const Divider(height: 12),
              TextField(
                controller: _studioBgPromptCtrl,
                focusNode: _studioBgFocusNode,
                style: const TextStyle(fontSize: 10.6),
                decoration: const InputDecoration(
                  labelText: 'AI Studio Background Prompt',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isBusy ? null : _handleAiStudioBackground,
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 27),
                          padding: const EdgeInsets.symmetric(horizontal: 5)),
                      icon: const Icon(Icons.wallpaper_rounded,
                          size: 13, color: Color(0xFFF472B6)),
                      label: const Text('Gen Studio BG',
                          style: TextStyle(fontSize: 9.4)),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isBusy ? null : _handleAiEditTextInsideImage,
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 27),
                          padding: const EdgeInsets.symmetric(horizontal: 5)),
                      icon: const Icon(Icons.document_scanner_rounded,
                          size: 13, color: Color(0xFF4ADE80)),
                      label: const Text('Edit Image Text',
                          style: TextStyle(fontSize: 9.4)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              ElevatedButton.icon(
                onPressed: _isBusy ? null : _handleAiThumbnailAssistant,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                ),
                icon: const Icon(Icons.tips_and_updates_rounded, size: 14),
                label: const Text('AI Thumbnail Assistant (Urdu + EN Titles)',
                    style:
                        TextStyle(fontSize: 9.8, fontWeight: FontWeight.bold)),
              ),
              if (_lastThumbSuggestion != null) ...[
                const SizedBox(height: 7),
                Text(
                  _lastThumbSuggestion!.layoutTip,
                  style: const TextStyle(
                      fontSize: 9.4, color: Color(0xFF67E8F9)),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final t in [
                      ..._lastThumbSuggestion!.englishTitles,
                      ..._lastThumbSuggestion!.urduTitles,
                    ])
                      InkWell(
                        onTap: () {
                          _addTextLayerAt(
                            Offset(_docWidth / 2.0, _docHeight * 0.25),
                            initialText: t,
                          );
                          final sel = _selectedLayer;
                          if (sel != null && sel.type == 'text') {
                            setState(() {
                              sel.textColor =
                                  Color(_lastThumbSuggestion!.textColorValue);
                              sel.strokeColor =
                                  Color(_lastThumbSuggestion!.strokeColorValue);
                              sel.strokeWidth = 6.0;
                              sel.dropShadowEnabled = true;
                            });
                          }
                        },
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3.5),
                          decoration: BoxDecoration(
                            color: th.bgSurface,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                                color: const Color(0xFF22D3EE).withAlpha(110)),
                          ),
                          child: Text(t,
                              style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white)),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 3. ON-DEMAND OFFLINE AI MODEL MANAGER (Zero bloat until downloaded!)
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.download_for_offline_rounded,
                      size: 13.5, color: Color(0xFF4ADE80)),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'OFFLINE AI MODELS (${AiImageService.installedModelCount}/${AiImageService.allModels.length})',
                      style: const TextStyle(
                        fontSize: 9.8,
                        fontWeight: FontWeight.bold,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              for (final m in AiImageService.allModels)
                () {
                  final installed = AiImageService.isModelInstalled(m.id);
                  final isDl = _downloadingModelId == m.id;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 7, vertical: 5),
                    decoration: BoxDecoration(
                      color: th.bgSurface,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: installed
                            ? const Color(0xFF10B981).withAlpha(110)
                            : th.border,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${m.name} (${m.sizeLabel})',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 9.8,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Text(
                                    m.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 8.6,
                                      color: Colors.white54,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 5),
                            if (m.isBuiltIn)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: _proBgControl,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: _proBorder),
                                ),
                                child: const Text(
                                  'Ready',
                                  style: TextStyle(
                                    fontSize: 8.8,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF4ADE80),
                                  ),
                                ),
                              )
                            else if (installed)
                              InkWell(
                                onTap: () {
                                  AiImageService.deleteModel(m.id);
                                  setState(() => _statusText =
                                      'Removed ${m.name} from disk.');
                                },
                                child: const Icon(Icons.check_circle_rounded,
                                    size: 16, color: Color(0xFF4ADE80)),
                              )
                            else if (isDl)
                              InkWell(
                                onTap: AiImageService.cancelActiveTask,
                                child: const Icon(Icons.cancel_rounded,
                                    size: 16, color: Colors.redAccent),
                              )
                            else
                              OutlinedButton(
                                onPressed: _downloadingModelId != null
                                    ? null
                                    : () => _downloadOfflineAiModel(m.id),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 22),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7),
                                ),
                                child: const Text('Get',
                                    style: TextStyle(fontSize: 9)),
                              ),
                          ],
                        ),
                        if (isDl) ...[
                          const SizedBox(height: 4),
                          LinearProgressIndicator(
                            value: _modelDownloadProgress,
                            minHeight: 2.5,
                            color: const Color(0xFF22D3EE),
                          ),
                        ],
                      ],
                    ),
                  );
                }(),
            ],
          ),
        ),
      ],
    );
  }

  /// Reusable Full Live Editable Text Layer Effects Panel
  /// (Layer Opacity, Solid/Gradient Fill, Stroke, OUTER GLOW, DROP SHADOW, BG Box)
  Widget _buildTextEffectsEditorControls(PsLayer txtL, StudioThemePalette th) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Layer Opacity
        _miniSlider(
          'Opacity',
          txtL.opacity,
          0.05,
          1.0,
          (v) => setState(() => txtL.opacity = v),
          suffix: '%',
        ),

        // Text Color + Outline Color (Explicit Visible Labels + Direct Spectrum Picker + Instant Repaint!)
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'TEXT COLOR',
                    style: TextStyle(
                      fontSize: 8.6,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                      color: _proAccentLight,
                    ),
                  ),
                  const SizedBox(height: 3),
                  InkWell(
                    onTap: () => _showPsColorPickerDialog(
                      title: 'Text Color',
                      initialColor: txtL.textColor,
                      onPicked: (c) {
                        _pushUndo('Text Color');
                        setState(() {
                          txtL.textColor = c;
                          txtL.textHasGradient = false;
                          _activeColor = c;
                          _statusText = 'Text Color: ${ColorUtils.toHex(c)}';
                        });
                        _scheduleCanvasTick();
                      },
                    ),
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: BoxDecoration(
                        color: _proBgHeader,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: _proAccent.withAlpha(130)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 17,
                            height: 17,
                            decoration: BoxDecoration(
                              color: txtL.textColor,
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(color: Colors.white54),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              ColorUtils.toHex(txtL.textColor).toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 9.8,
                                fontFamily: 'Consolas',
                                color: _proText,
                              ),
                            ),
                          ),
                          const Icon(Icons.colorize_rounded,
                              size: 13, color: _proAccentLight),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    txtL.strokeWidth > 0.2
                        ? 'OUTLINE COLOR'
                        : 'OUTLINE (0px)',
                    style: const TextStyle(
                      fontSize: 8.6,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                      color: _proTextMuted,
                    ),
                  ),
                  const SizedBox(height: 3),
                  InkWell(
                    onTap: () => _showPsColorPickerDialog(
                      title: 'Outline / Stroke Color',
                      initialColor: txtL.strokeColor,
                      onPicked: (c) {
                        _pushUndo('Outline Color');
                        setState(() {
                          txtL.strokeColor = c;
                          if (txtL.strokeWidth < 0.5) {
                            txtL.strokeWidth = 3.0;
                          }
                          _statusText =
                              'Outline Color: ${ColorUtils.toHex(c)} (${txtL.strokeWidth.round()}px)';
                        });
                        _scheduleCanvasTick();
                      },
                    ),
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: BoxDecoration(
                        color: _proBgHeader,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: _proBorder),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 17,
                            height: 17,
                            decoration: BoxDecoration(
                              color: txtL.strokeColor,
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(color: Colors.white54),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              ColorUtils.toHex(txtL.strokeColor).toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 9.8,
                                fontFamily: 'Consolas',
                                color: _proText,
                              ),
                            ),
                          ),
                          const Icon(Icons.border_color_rounded,
                              size: 12.5, color: _proTextMuted),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        // 1-Click Quick Text Color Swatches
        Row(
          children: [
            for (final sw in const [
              Color(0xFFFFFFFF),
              Color(0xFF000000),
              Color(0xFF981919),
              Color(0xFFEF4444),
              Color(0xFFFACC15),
              Color(0xFF22C55E),
              Color(0xFF06B6D4),
              Color(0xFF3B82F6),
              Color(0xFFA855F7),
              Color(0xFFF97316),
            ])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.5),
                  child: InkWell(
                    onTap: () {
                      _pushUndo('Text Color');
                      setState(() {
                        txtL.textColor = sw;
                        txtL.textHasGradient = false;
                        _activeColor = sw;
                        _statusText = 'Text Color: ${ColorUtils.toHex(sw)}';
                      });
                      _scheduleCanvasTick();
                    },
                    borderRadius: BorderRadius.circular(3),
                    child: Container(
                      height: 17,
                      decoration: BoxDecoration(
                        color: sw,
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(
                          color: txtL.textColor.value == sw.value
                              ? _proAccentLight
                              : Colors.white30,
                          width: txtL.textColor.value == sw.value ? 1.8 : 0.8,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        _miniSlider(
          'Outline',
          txtL.strokeWidth,
          0,
          28,
          (v) => setState(() => txtL.strokeWidth = v),
          suffix: 'px',
        ),

        // Gradient Text Fill (Toggle + 2 Colors + Angle)
        StudioCompactToggle(
          label: 'Gradient Text Fill',
          value: txtL.textHasGradient,
          activeColor: const Color(0xFFF59E0B),
          onChanged: (v) { _pushUndo('Toggle Text Gradient'); setState(() => txtL.textHasGradient = v); },
        ),
        if (txtL.textHasGradient) ...[
          Row(
            children: [
              Expanded(
                child: StudioColorSwatchButton(
                  label: 'Grad 1',
                  color: txtL.textGradColor1,
                  onColorPicked: (c) { _pushUndo('Text Grad Color 1'); setState(() => txtL.textGradColor1 = c); },
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: StudioColorSwatchButton(
                  label: 'Grad 2',
                  color: txtL.textGradColor2,
                  onColorPicked: (c) { _pushUndo('Text Grad Color 2'); setState(() => txtL.textGradColor2 = c); },
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _miniSlider(
            'Angle',
            txtL.textGradAngleDeg,
            0,
            360,
            (v) => setState(() => txtL.textGradAngleDeg = v),
            suffix: '°',
            activeColor: const Color(0xFFF59E0B),
          ),
        ],

        // OUTER GLOW (Color + Blur + Opacity + Intensity 1x/2x/3x!)
        StudioCompactToggle(
          label: 'Outer Glow',
          value: txtL.textGlowEnabled,
          activeColor: const Color(0xFF22D3EE),
          onChanged: (v) { _pushUndo('Toggle Outer Glow'); setState(() => txtL.textGlowEnabled = v); },
        ),
        if (txtL.textGlowEnabled) ...[
          Container(
            padding: const EdgeInsets.all(6),
            margin: const EdgeInsets.only(bottom: 5),
            decoration: BoxDecoration(
              color: th.bgSurface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                  color: txtL.textGlowColor.withAlpha(115)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Glow Color',
                        color: txtL.textGlowColor,
                        onColorPicked: (c) =>
                            setState(() => txtL.textGlowColor = c),
                      ),
                    ),
                    const SizedBox(width: 6),
                    for (final pass in const [1, 2, 3])
                      Padding(
                        padding: const EdgeInsets.only(left: 3),
                        child: InkWell(
                          onTap: () =>
                              setState(() => txtL.textGlowPasses = pass),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 4),
                            decoration: BoxDecoration(
                              color: txtL.textGlowPasses == pass
                                  ? const Color(0xFF22D3EE).withAlpha(60)
                                  : th.bgInput,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: txtL.textGlowPasses == pass
                                    ? const Color(0xFF22D3EE)
                                    : th.border,
                              ),
                            ),
                            child: Text(
                              '${pass}x',
                              style: const TextStyle(
                                  fontSize: 9.2,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                _miniSlider(
                  'Glow Blur',
                  txtL.textGlowBlur,
                  0,
                  80,
                  (v) => setState(() => txtL.textGlowBlur = v),
                  suffix: 'px',
                  activeColor: const Color(0xFF22D3EE),
                ),
                _miniSlider(
                  'Glow Opac',
                  txtL.textGlowOpacity,
                  0.05,
                  1.0,
                  (v) => setState(() => txtL.textGlowOpacity = v),
                  suffix: '%',
                  activeColor: const Color(0xFF22D3EE),
                ),
              ],
            ),
          ),
        ],

        // DROP SHADOW (Color + Blur + Opacity + Offset X / Y!)
        StudioCompactToggle(
          label: 'Drop Shadow',
          value: txtL.dropShadowEnabled,
          activeColor: const Color(0xFFA855F7),
          onChanged: (v) { _pushUndo('Toggle Drop Shadow'); setState(() => txtL.dropShadowEnabled = v); },
        ),
        if (txtL.dropShadowEnabled) ...[
          Container(
            padding: const EdgeInsets.all(6),
            margin: const EdgeInsets.only(bottom: 5),
            decoration: BoxDecoration(
              color: th.bgSurface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                  color: const Color(0xFFA855F7).withAlpha(110)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StudioColorSwatchButton(
                  label: 'Shadow Color',
                  color: txtL.dropShadowColor,
                  onColorPicked: (c) =>
                      setState(() => txtL.dropShadowColor = c),
                ),
                const SizedBox(height: 4),
                _miniSlider(
                  'Shad Blur',
                  txtL.dropShadowBlur,
                  0,
                  80,
                  (v) => setState(() => txtL.dropShadowBlur = v),
                  suffix: 'px',
                  activeColor: const Color(0xFFA855F7),
                ),
                _miniSlider(
                  'Shad Opac',
                  txtL.dropShadowOpacity,
                  0.05,
                  1.0,
                  (v) => setState(() => txtL.dropShadowOpacity = v),
                  suffix: '%',
                  activeColor: const Color(0xFFA855F7),
                ),
                _miniSlider(
                  'Offset X',
                  txtL.dropShadowOffsetX,
                  -60,
                  60,
                  (v) => setState(() => txtL.dropShadowOffsetX = v),
                  suffix: 'px',
                  activeColor: const Color(0xFFA855F7),
                ),
                _miniSlider(
                  'Offset Y',
                  txtL.dropShadowOffsetY,
                  -60,
                  60,
                  (v) => setState(() => txtL.dropShadowOffsetY = v),
                  suffix: 'px',
                  activeColor: const Color(0xFFA855F7),
                ),
              ],
            ),
          ),
        ],

        // BACKGROUND BOX (Color + Opacity + Radius)
        StudioCompactToggle(
          label: 'Background Pill / Box',
          value: txtL.textHasBg,
          activeColor: const Color(0xFF10B981),
          onChanged: (v) { _pushUndo('Toggle Text Background'); setState(() => txtL.textHasBg = v); },
        ),
        if (txtL.textHasBg) ...[
          Container(
            padding: const EdgeInsets.all(6),
            margin: const EdgeInsets.only(bottom: 4),
            decoration: BoxDecoration(
              color: th.bgSurface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                  color: const Color(0xFF10B981).withAlpha(105)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StudioColorSwatchButton(
                  label: 'BG Color',
                  color: txtL.textBgColor,
                  onColorPicked: (c) { _pushUndo('Text BG Color'); setState(() => txtL.textBgColor = c); },
                ),
                const SizedBox(height: 4),
                _miniSlider(
                  'BG Opac',
                  txtL.textBgOpacity,
                  0.05,
                  1.0,
                  (v) => setState(() => txtL.textBgOpacity = v),
                  suffix: '%',
                  activeColor: const Color(0xFF10B981),
                ),
                _miniSlider(
                  'BG Radius',
                  txtL.textBgRadius,
                  0,
                  48,
                  (v) => setState(() => txtL.textBgRadius = v),
                  suffix: 'px',
                  activeColor: const Color(0xFF10B981),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Dedicated Right-Sidebar Tab: 160+ Editable Text Styles Library + Auto-Open Live Style Inspector!
  Widget _buildRightTextStylesTab(StudioThemePalette th) {
    final sel = _selectedLayer;
    final txtL = (sel != null && sel.type == 'text') ? sel : null;

    final q = _styleSearchQuery.trim().toLowerCase();
    final filtered = PsTextStyleLibrary.allStyles.where((s) {
      if (_styleCategoryFilter != 'all' && s.category != _styleCategoryFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return s.name.toLowerCase().contains(q) ||
          s.category.toLowerCase().contains(q) ||
          s.sampleText.toLowerCase().contains(q);
    }).toList();

    PsTextStylePreset? activePreset;
    if (txtL?.appliedTextStyleId != null) {
      activePreset = PsTextStyleLibrary.allStyles
          .where((e) => e.id == txtL!.appliedTextStyleId)
          .firstOrNull;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. AUTO-OPENING LIVE EDITABLE STYLE PROPERTIES INSPECTOR (Font, Size, Glow, Shadow, Stroke, Gradient, Opacity!)
        if (txtL != null) ...[
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: th.bgInput,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                  color: const Color(0xFFF59E0B).withAlpha(140)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: () => setState(
                      () => _showStyleLiveEditor = !_showStyleLiveEditor),
                  child: Row(
                    children: [
                      const Icon(Icons.tune_rounded,
                          size: 14, color: Color(0xFFFACC15)),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          activePreset != null
                              ? 'EDIT: ${activePreset.name.toUpperCase()}'
                              : 'ACTIVE TEXT STYLE PROPERTIES',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.3,
                            color: _proText,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () => setState(() => _rightPanelTab = 0),
                        child: const Text(
                          'Full Props',
                          style: TextStyle(
                              fontSize: 9.2,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF22D3EE)),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _showStyleLiveEditor
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 16,
                        color: Colors.white70,
                      ),
                    ],
                  ),
                ),
                if (_showStyleLiveEditor) ...[
                  const SizedBox(height: 6),
                  // Quick Text Edit + Font Selector + Size
                  TextField(
                    controller: _textEditCtrl,
                    focusNode: _textEditFocusNode,
                    maxLines: 2,
                    minLines: 1,
                    textDirection:
                        txtL.isRtl ? TextDirection.rtl : TextDirection.ltr,
                    style: const TextStyle(fontSize: 11, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Text (EN / Urdu)',
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() {
                      txtL.text = v;
                      txtL.name = v.trim().isEmpty
                          ? 'Text'
                          : (v.trim().length > 20
                              ? '${v.trim().substring(0, 19)}…'
                              : v.trim());
                      if (RegExp(r'[\u0600-\u06FF]').hasMatch(v)) {
                        txtL.isRtl = true;
                      }
                    }),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: _openSystemFontsDialog,
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 5),
                            decoration: BoxDecoration(
                              color: th.bgSurface,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                  color: const Color(0xFF22D3EE).withAlpha(110)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.font_download_rounded,
                                    size: 12.5, color: Color(0xFF22D3EE)),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    txtL.fontDisplayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 10.2,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white),
                                  ),
                                ),
                                const Icon(Icons.arrow_drop_down_rounded,
                                    size: 15, color: Colors.white70),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      OutlinedButton(
                        onPressed: _openAppStudioFontPicker,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 26),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        child: const Text('Pro',
                            style: TextStyle(fontSize: 9.2)),
                      ),
                      const SizedBox(width: 3),
                      OutlinedButton(
                        onPressed: _pickCustomFontFile,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 26),
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                        ),
                        child: const Text('+.TTF',
                            style: TextStyle(fontSize: 9)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  _miniSlider(
                    'Size',
                    txtL.fontSize,
                    12,
                    320,
                    (v) => setState(() => txtL.fontSize = v),
                    suffix: 'px',
                  ),
                  _buildTextEffectsEditorControls(txtL, th),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(7),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: _proBorder),
            ),
            child: const Text(
              'Click ANY of the 160 styles below to create & style a Text Layer — its live Glow, Shadow, Stroke & Font sliders will open here immediately!',
              style: TextStyle(fontSize: 9.6, color: Color(0xFFBAE6FD)),
            ),
          ),
        ],

        // 2. SEARCH + CATEGORY FILTER CHIPS (160 Styles!)
        Row(
          children: [
            const Icon(Icons.style_rounded,
                size: 14, color: Color(0xFFFACC15)),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                'TEXT STYLES LIBRARY (${filtered.length} / ${PsTextStyleLibrary.allStyles.length})',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.4,
                  color: _proText,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        TextField(
          controller: _styleSearchCtrl,
          focusNode: _styleSearchFocusNode,
          style: const TextStyle(fontSize: 11, color: Colors.white),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Search 160 styles (Urdu, Gold, Neon, YouTube, Sale...)',
            hintStyle: const TextStyle(fontSize: 10, color: Colors.white38),
            prefixIcon: const Icon(Icons.search_rounded, size: 15),
            suffixIcon: _styleSearchQuery.isNotEmpty
                ? InkWell(
                    onTap: () {
                      _styleSearchCtrl.clear();
                      setState(() => _styleSearchQuery = '');
                    },
                    child: const Icon(Icons.close_rounded, size: 14),
                  )
                : null,
          ),
          onChanged: (v) => setState(() => _styleSearchQuery = v),
        ),
        const SizedBox(height: 6),

        // Category Chips
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final cat in PsTextStyleLibrary.categories)
              InkWell(
                onTap: () => setState(() => _styleCategoryFilter = cat.id),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: _styleCategoryFilter == cat.id
                        ? const Color(0xFFF59E0B).withAlpha(65)
                        : th.bgInput,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _styleCategoryFilter == cat.id
                          ? const Color(0xFFFACC15)
                          : th.border,
                    ),
                  ),
                  child: Text(
                    cat.label,
                    style: TextStyle(
                      fontSize: 9.2,
                      fontWeight: _styleCategoryFilter == cat.id
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: _styleCategoryFilter == cat.id
                          ? const Color(0xFFFEF08A)
                          : Colors.white70,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),

        // 3. 2-COLUMN LIVE VISUAL PREVIEW GRID OF ALL 160 TEXT STYLES!
        if (filtered.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: Text(
                'No matching text styles found.',
                style: TextStyle(fontSize: 10.5, color: Colors.white54),
              ),
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 6,
              mainAxisSpacing: 6,
              childAspectRatio: 1.82,
            ),
            itemCount: filtered.length,
            itemBuilder: (_, idx) {
              final st = filtered[idx];
              final isSelected = txtL?.appliedTextStyleId == st.id;
              final previewShadows = <Shadow>[
                if (st.glowEnabled)
                  Shadow(
                    color: st.glowColor.withOpacity(st.glowOpacity),
                    blurRadius: (st.glowBlur * 0.55).clamp(4.0, 20.0),
                  ),
                if (st.glowEnabled && st.glowPasses >= 2)
                  Shadow(
                    color: st.glowColor.withOpacity(st.glowOpacity * 0.85),
                    blurRadius: (st.glowBlur * 0.30).clamp(2.0, 12.0),
                  ),
                if (st.dropShadowEnabled)
                  Shadow(
                    color: st.dropShadowColor
                        .withOpacity(st.dropShadowOpacity * 0.9),
                    offset: Offset(
                      (st.dropShadowOffsetX * 0.25).clamp(-3.0, 3.0),
                      (st.dropShadowOffsetY * 0.25).clamp(-3.0, 4.0),
                    ),
                    blurRadius: (st.dropShadowBlur * 0.35).clamp(2.0, 10.0),
                  ),
                if (st.strokeWidth > 0.5) ...[
                  Shadow(color: st.strokeColor, offset: const Offset(-1.1, -1.1)),
                  Shadow(color: st.strokeColor, offset: const Offset(1.1, -1.1)),
                  Shadow(color: st.strokeColor, offset: const Offset(-1.1, 1.1)),
                  Shadow(color: st.strokeColor, offset: const Offset(1.1, 1.1)),
                ],
              ];

              final previewTextWidget = Text(
                st.sampleText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                textDirection: st.isRtl ? TextDirection.rtl : TextDirection.ltr,
                style: TextStyle(
                  fontSize: st.isRtl ? 12.5 : 12.2,
                  fontWeight: st.fontWeightVal >= 700
                      ? FontWeight.w900
                      : (st.fontWeightVal >= 500
                          ? FontWeight.w600
                          : FontWeight.w400),
                  fontStyle:
                      st.isItalic ? FontStyle.italic : FontStyle.normal,
                  letterSpacing: st.isRtl
                      ? 0
                      : (st.letterSpacing * 0.22).clamp(0.0, 2.2),
                  color: st.hasGradient ? Colors.white : st.textColor,
                  shadows: previewShadows,
                ),
              );

              return InkWell(
                onTap: () => _applyTextStylePreset(st),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(6, 5, 6, 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0E1422),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFFFACC15)
                          : th.border,
                      width: isSelected ? 1.8 : 0.9,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Center(
                          child: Container(
                            padding: st.textHasBg
                                ? const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 3)
                                : EdgeInsets.zero,
                            decoration: st.textHasBg
                                ? BoxDecoration(
                                    color: st.textBgColor
                                        .withOpacity(st.textBgOpacity),
                                    borderRadius: BorderRadius.circular(
                                        (st.textBgRadius * 0.45)
                                            .clamp(2.0, 12.0)),
                                  )
                                : null,
                            child: st.hasGradient
                                ? ShaderMask(
                                    blendMode: BlendMode.srcIn,
                                    shaderCallback: (bounds) => LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [st.gradColor1, st.gradColor2],
                                    ).createShader(bounds),
                                    child: previewTextWidget,
                                  )
                                : previewTextWidget,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              st.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 8.6,
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: isSelected
                                    ? const Color(0xFFFDE68A)
                                    : Colors.white60,
                              ),
                            ),
                          ),
                          if (st.glowEnabled)
                            const Icon(Icons.flare_rounded,
                                size: 9.5, color: Color(0xFF22D3EE)),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildVerticalPanelSplitter({
    required ValueChanged<double> onDelta,
    required StudioThemePalette th,
  }) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (d) => onDelta(d.delta.dx),
        child: Container(
          width: 4,
          color: th.border,
        ),
      ),
    );
  }

  /// Photoshop-Style Right Workspace:
  /// - Collapsible & Resizable Properties/Styles/AI Panel opens ALONGSIDE Layers
  /// - Vertical Photoshop Dock Strip lets you toggle any panel in 1 click
  /// - Standalone Full-Height Layers Panel sits independently on the far right!
  /// Photoshop-Style Clean Pro Right Workspace:
  /// - Uniform Neutral Dark Theme (no rainbow neon borders or giant uneven chips!)
  /// - Resizable Properties Panel alongside Standalone Full-Height Layers Panel
  /// - Clean Vertical Monochrome Panel Dock Strip
  Widget _buildRightSidebar(StudioThemePalette th) {
    Widget tabBtn(int idx, String label) {
      final active = _rightPanelTab == idx;
      return Expanded(
        child: InkWell(
          onTap: () => setState(() {
            _rightPanelTab = idx;
            _showPropsPanel = true;
          }),
          child: Container(
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: active ? _proAccent : Colors.transparent,
                  width: 2.0,
                ),
              ),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.0,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? _proText : _proTextMuted,
              ),
            ),
          ),
        ),
      );
    }

    Widget dockIconBtn({
      required IconData icon,
      required String tip,
      required bool active,
      required VoidCallback onTap,
    }) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Tooltip(
          message: tip,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(5),
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: active ? _proAccent.withAlpha(42) : Colors.transparent,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: active ? _proAccent : Colors.transparent,
                ),
              ),
              child: Icon(
                icon,
                size: 15,
                color: active ? _proAccentLight : _proTextMuted,
              ),
            ),
          ),
        ),
      );
    }

    // Scoped Pro Dark Theme so ALL buttons, inputs, dividers, and chips inside Properties stay crisp & uniform!
    final baseTheme = Theme.of(context);
    final proPanelTheme = baseTheme.copyWith(
      dividerTheme: const DividerThemeData(
        color: _proBorderSubtle,
        thickness: 1.0,
        space: 12,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: _proAccent,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(0, 29),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          textStyle: const TextStyle(fontSize: 10.2, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: _proBgControl,
          foregroundColor: _proText,
          side: const BorderSide(color: _proBorder),
          minimumSize: const Size(0, 27),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          textStyle: const TextStyle(fontSize: 9.8, fontWeight: FontWeight.w500),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        ),
      ),
      chipTheme: baseTheme.chipTheme.copyWith(
        backgroundColor: _proBgControl,
        selectedColor: _proAccent.withAlpha(55),
        side: const BorderSide(color: _proBorder),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
        labelPadding: const EdgeInsets.symmetric(horizontal: 2),
        labelStyle: const TextStyle(fontSize: 9.8, color: _proText),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        showCheckmark: false,
      ),
      inputDecorationTheme: baseTheme.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: _proBgHeader,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        labelStyle: const TextStyle(fontSize: 10, color: _proTextMuted),
        hintStyle: const TextStyle(fontSize: 10, color: _proTextDim),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(5),
          borderSide: const BorderSide(color: _proBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(5),
          borderSide: const BorderSide(color: _proBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(5),
          borderSide: const BorderSide(color: _proAccent, width: 1.2),
        ),
      ),
    );

    return Theme(
      data: proPanelTheme,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. SIDE-BY-SIDE PROPERTIES / STYLES / AI / CUTOUT / COLOR / BATCH PANEL
          if (_showPropsPanel) ...[
            _buildVerticalPanelSplitter(
              th: th,
              onDelta: (dx) => setState(() {
                _propsPanelWidth = (_propsPanelWidth - dx).clamp(256.0, 480.0);
              }),
            ),
            Container(
              width: _propsPanelWidth,
              decoration: const BoxDecoration(
                color: _proBgPanel,
                border: Border(right: BorderSide(color: _proBorder)),
              ),
              child: Column(
                children: [
                  Container(
                    height: 34,
                    padding: const EdgeInsets.only(left: 4, right: 4),
                    decoration: const BoxDecoration(
                      color: _proBgHeader,
                      border: Border(bottom: BorderSide(color: _proBorder)),
                    ),
                    child: Row(
                      children: [
                        tabBtn(0, 'Props'),
                        tabBtn(1, 'Styles'),
                        tabBtn(2, 'AI'),
                        tabBtn(6, 'Stock'),
                        tabBtn(3, 'Cut'),
                        tabBtn(4, 'Color'),
                        tabBtn(5, 'Batch'),
                        Tooltip(
                          message: 'Collapse Properties Panel',
                          child: InkWell(
                            onTap: () =>
                                setState(() => _showPropsPanel = false),
                            borderRadius: BorderRadius.circular(4),
                            child: const Padding(
                              padding: EdgeInsets.all(3),
                              child: Icon(
                                Icons.chevron_right_rounded,
                                size: 15,
                                color: _proTextMuted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _rightPropsScrollCtrl,
                      padding: const EdgeInsets.all(10),
                      child: _rightPanelTab == 0
                          ? _buildRightToolsTab(th)
                          : _rightPanelTab == 1
                              ? _buildRightTextStylesTab(th)
                              : _rightPanelTab == 2
                                  ? _buildRightAiStudioTab(th)
                                  : _rightPanelTab == 3
                                      ? _buildRightCutoutTab(th)
                                      : _rightPanelTab == 4
                                          ? _buildRightColorTab(th)
                                          : _rightPanelTab == 6
                                              ? ImageStudioStockPanel(
                                                  scrollController:
                                                      _rightPropsScrollCtrl,
                                                  onAddToCanvas: (localPath) =>
                                                      _importImageFileAsLayer(
                                                    localPath,
                                                    matchCanvasIfEmpty: false,
                                                  ),
                                                  onStatus: _setStatus,
                                                )
                                              : _buildRightBatchAndExportTab(th),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // 2. MONOCHROME PHOTOSHOP VERTICAL PANEL DOCK STRIP
          Container(
            width: 36,
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: const BoxDecoration(
              color: _proBgHeader,
              border: Border(left: BorderSide(color: _proBorder)),
            ),
            child: Column(
              children: [
                dockIconBtn(
                  icon: Icons.tune_rounded,
                  tip: 'Properties',
                  active: _showPropsPanel && _rightPanelTab == 0,
                  onTap: () => setState(() {
                    if (_showPropsPanel && _rightPanelTab == 0) {
                      _showPropsPanel = false;
                    } else {
                      _rightPanelTab = 0;
                      _showPropsPanel = true;
                    }
                  }),
                ),
                dockIconBtn(
                  icon: Icons.style_outlined,
                  tip: 'Text Styles (160)',
                  active: _showPropsPanel && _rightPanelTab == 1,
                  onTap: () => setState(() {
                    if (_showPropsPanel && _rightPanelTab == 1) {
                      _showPropsPanel = false;
                    } else {
                      _rightPanelTab = 1;
                      _showPropsPanel = true;
                    }
                  }),
                ),
                dockIconBtn(
                  icon: Icons.auto_awesome_outlined,
                  tip: 'AI Image Studio',
                  active: _showPropsPanel && _rightPanelTab == 2,
                  onTap: () => setState(() {
                    if (_showPropsPanel && _rightPanelTab == 2) {
                      _showPropsPanel = false;
                    } else {
                      _rightPanelTab = 2;
                      _showPropsPanel = true;
                    }
                  }),
                ),
                dockIconBtn(
                  icon: Icons.photo_library_outlined,
                  tip: 'Free Stock Photos, PNGs & Icons',
                  active: _showPropsPanel && _rightPanelTab == 6,
                  onTap: () => setState(() {
                    if (_showPropsPanel && _rightPanelTab == 6) {
                      _showPropsPanel = false;
                    } else {
                      _rightPanelTab = 6;
                      _showPropsPanel = true;
                    }
                  }),
                ),
                dockIconBtn(
                  icon: Icons.masks_outlined,
                  tip: 'Cutout & Mask',
                  active: _showPropsPanel && _rightPanelTab == 3,
                  onTap: () => setState(() {
                    if (_showPropsPanel && _rightPanelTab == 3) {
                      _showPropsPanel = false;
                    } else {
                      _rightPanelTab = 3;
                      _showPropsPanel = true;
                    }
                  }),
                ),
                dockIconBtn(
                  icon: Icons.palette_outlined,
                  tip: 'Color & LUTs',
                  active: _showPropsPanel && _rightPanelTab == 4,
                  onTap: () => setState(() {
                    if (_showPropsPanel && _rightPanelTab == 4) {
                      _showPropsPanel = false;
                    } else {
                      _rightPanelTab = 4;
                      _showPropsPanel = true;
                    }
                  }),
                ),
                dockIconBtn(
                  icon: Icons.dynamic_feed_outlined,
                  tip: 'Batch & Export',
                  active: _showPropsPanel && _rightPanelTab == 5,
                  onTap: () => setState(() {
                    if (_showPropsPanel && _rightPanelTab == 5) {
                      _showPropsPanel = false;
                    } else {
                      _rightPanelTab = 5;
                      _showPropsPanel = true;
                    }
                  }),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Divider(height: 1),
                ),
                dockIconBtn(
                  icon: Icons.layers_outlined,
                  tip: 'Toggle Layers Panel',
                  active: _showLayersPanel,
                  onTap: () =>
                      setState(() => _showLayersPanel = !_showLayersPanel),
                ),
              ],
            ),
          ),

          // 3. STANDALONE FULL-HEIGHT PHOTOSHOP LAYERS PANEL
          if (_showLayersPanel) ...[
            _buildVerticalPanelSplitter(
              th: th,
              onDelta: (dx) => setState(() {
                _layersPanelWidth =
                    (_layersPanelWidth - dx).clamp(175.0, 440.0);
              }),
            ),
            _buildPhotoshopLayersPanel(th),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    return Focus(
      focusNode: _studioFocusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Material(
        color: th.bgBase,
        child: Column(
          children: [
            _buildTopBar(th),
            if (_isBusy)
              LinearProgressIndicator(
                minHeight: 2.5,
                value: _busyProgress > 0 ? _busyProgress : null,
                backgroundColor: th.bgSurface,
                color: const Color(0xFF22D3EE),
              ),
            Expanded(
              child: Stack(
                children: [
                  Row(
                    children: [
                      _buildLeftPhotoshopToolbar(th),
                      Expanded(child: _buildCenterCanvas(th)),
                      _buildRightSidebar(th),
                    ],
                  ),

                  // Photoshop Flyout Sub-Menu for Pen Tool (P) + Curvature Tool (Shift+P)
                  if (_showPenFlyout)
                    Positioned(
                      left: _toolbarTwoColumns ? 82 : 52,
                      top: 152,
                      child: MouseRegion(
                        onExit: (_) => setState(() => _showPenFlyout = false),
                        child: Material(
                          elevation: 10,
                          color: th.bgPanel,
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            width: 215,
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: th.bgPanel,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: const Color(0xFF22D3EE).withAlpha(140)),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                InkWell(
                                  onTap: () {
                                    _studioFocusNode.requestFocus();
                                    setState(() {
                                      _activeTool = PsTool.pen;
                                      _lastPenSubTool = PsTool.pen;
                                      _showPenFlyout = false;
                                      _rightPanelTab = 0;
                                      _statusText =
                                          'Pen Tool (P) — click for corners, drag for curves, click start to close!';
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: _activeTool == PsTool.pen
                                          ? const Color(0xFF06B6D4).withAlpha(42)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Row(
                                      children: [
                                        Icon(Icons.edit_rounded,
                                            size: 15, color: Color(0xFF67E8F9)),
                                        SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Pen Tool',
                                            style: TextStyle(
                                              fontSize: 11.2,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        Text('P',
                                            style: TextStyle(
                                                fontSize: 10,
                                                fontFamily: 'Consolas',
                                                color: Colors.white54)),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                InkWell(
                                  onTap: () {
                                    _studioFocusNode.requestFocus();
                                    setState(() {
                                      _activeTool = PsTool.curvature;
                                      _lastPenSubTool = PsTool.curvature;
                                      _showPenFlyout = false;
                                      _rightPanelTab = 0;
                                      _statusText =
                                          'Curvature Pen Tool (Shift+P) — click for smooth curves & drag edges to bend!';
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: _activeTool == PsTool.curvature
                                          ? const Color(0xFFA855F7).withAlpha(46)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Row(
                                      children: [
                                        Icon(Icons.gesture_rounded,
                                            size: 15, color: Color(0xFFD8B4FE)),
                                        SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Curvature Pen Tool',
                                            style: TextStyle(
                                              fontSize: 11.2,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        Text('Shift+P',
                                            style: TextStyle(
                                                fontSize: 9.8,
                                                fontFamily: 'Consolas',
                                                color: Colors.white54)),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Photoshop Flyout Sub-Menu for Horizontal Type Tool (T) + Vertical Type Tool (Shift+T)
                  if (_showTextFlyout)
                    Positioned(
                      left: _toolbarTwoColumns ? 82 : 52,
                      top: 266,
                      child: MouseRegion(
                        onExit: (_) => setState(() => _showTextFlyout = false),
                        child: Material(
                          elevation: 10,
                          color: th.bgPanel,
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            width: 225,
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: th.bgPanel,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: const Color(0xFF22D3EE).withAlpha(140)),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                InkWell(
                                  onTap: () {
                                    _studioFocusNode.requestFocus();
                                    setState(() {
                                      _activeTool = PsTool.text;
                                      _lastTextSubTool = PsTool.text;
                                      _showTextFlyout = false;
                                      _rightPanelTab = 0;
                                      _showPropsPanel = true;
                                      final sel = _selectedLayer;
                                      if (sel != null && sel.type == 'text') {
                                        sel.isVertical = false;
                                      }
                                      _statusText =
                                          'Horizontal Type Tool (T) — click or drag text on canvas to type & select!';
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: _activeTool == PsTool.text
                                          ? const Color(0xFF06B6D4).withAlpha(42)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Row(
                                      children: [
                                        Icon(Icons.title_rounded,
                                            size: 15, color: Color(0xFF67E8F9)),
                                        SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Horizontal Type Tool',
                                            style: TextStyle(
                                              fontSize: 11.2,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        Text('T',
                                            style: TextStyle(
                                                fontSize: 10,
                                                fontFamily: 'Consolas',
                                                color: Colors.white54)),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                InkWell(
                                  onTap: () {
                                    _studioFocusNode.requestFocus();
                                    setState(() {
                                      _activeTool = PsTool.verticalText;
                                      _lastTextSubTool = PsTool.verticalText;
                                      _showTextFlyout = false;
                                      _rightPanelTab = 0;
                                      _showPropsPanel = true;
                                      final sel = _selectedLayer;
                                      if (sel != null && sel.type == 'text') {
                                        sel.isVertical = true;
                                      }
                                      _statusText =
                                          'Vertical Type Tool (Shift+T) — click on canvas to type vertical text!';
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: _activeTool == PsTool.verticalText
                                          ? const Color(0xFFA855F7).withAlpha(46)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Row(
                                      children: [
                                        Icon(Icons.text_rotate_vertical_rounded,
                                            size: 15, color: Color(0xFFD8B4FE)),
                                        SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Vertical Type Tool',
                                            style: TextStyle(
                                              fontSize: 11.2,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        Text('Shift+T',
                                            style: TextStyle(
                                                fontSize: 9.8,
                                                fontFamily: 'Consolas',
                                                color: Colors.white54)),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Photoshop Flyout Sub-Menu for Shape Tool (U): Rect, Rounded, Circle, Line, Arrow, Star & Custom Shapes!
                  if (_showShapeFlyout)
                    Positioned(
                      left: _toolbarTwoColumns ? 82 : 52,
                      top: _toolbarTwoColumns ? 268 : 340,
                      child: MouseRegion(
                        onExit: (_) => setState(() => _showShapeFlyout = false),
                        child: Material(
                          elevation: 10,
                          color: _proBgPanel,
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            width: 245,
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: _proBgPanel,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: _proAccent.withAlpha(160)),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final item in const [
                                  ('rect', 'Rectangle Tool', 'Sharp corners'),
                                  ('rounded', 'Rounded Rectangle', 'Smooth corners'),
                                  ('circle', 'Ellipse / Circle Tool', 'Oval & Circle'),
                                  ('triangle', 'Triangle / Polygon', 'Geometric'),
                                  ('line', 'Line Tool', 'Straight line'),
                                  ('arrow', 'Arrow Tool', 'Pointer arrow'),
                                  ('arrow_block', 'Block & Curved Arrows', 'Arrows pack'),
                                  ('star', 'Star & Starburst', 'Badges'),
                                  ('tree_pine', 'Nature & Trees Pack', 'Pine, Oak, Palm...'),
                                  ('animal_butterfly', 'Animals Pack', 'Bird, Cat, Paw...'),
                                ])
                                  InkWell(
                                    onTap: () {
                                      _studioFocusNode.requestFocus();
                                      setState(() {
                                        _activeTool = PsTool.shape;
                                        _newShapeKind = item.$1;
                                        if (item.$1 == 'tree_pine') {
                                          _shapeCategoryFilter = 'Nature & Trees';
                                        } else if (item.$1 == 'animal_butterfly') {
                                          _shapeCategoryFilter = 'Animals';
                                        } else if (item.$1 == 'arrow_block' || item.$1 == 'arrow') {
                                          _shapeCategoryFilter = 'Arrows';
                                        } else if (item.$1 == 'star') {
                                          _shapeCategoryFilter = 'Badges & Symbols';
                                        } else {
                                          _shapeCategoryFilter = 'All';
                                        }
                                        _showShapeFlyout = false;
                                        _rightPanelTab = 0;
                                        _showPropsPanel = true;
                                        final sel = _selectedLayer;
                                        if (sel != null && sel.type == 'shape') {
                                          _pushUndo('Change Shape');
                                          sel.shapeKind = item.$1;
                                        }
                                        _statusText =
                                            'Shape Tool: ${PsCustomShapesLibrary.displayName(item.$1)} — Drag on canvas to draw!';
                                      });
                                      _scheduleCanvasTick();
                                    },
                                    borderRadius: BorderRadius.circular(5),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 5.5),
                                      decoration: BoxDecoration(
                                        color: (_activeTool == PsTool.shape &&
                                                _newShapeKind == item.$1)
                                            ? _proAccent.withAlpha(46)
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Row(
                                        children: [
                                          PsCustomShapeThumb(
                                            shapeKind: item.$1,
                                            size: 16,
                                            color: (_activeTool == PsTool.shape &&
                                                    _newShapeKind == item.$1)
                                                ? _proAccentLight
                                                : _proText,
                                          ),
                                          const SizedBox(width: 9),
                                          Expanded(
                                            child: Text(
                                              item.$2,
                                              style: const TextStyle(
                                                fontSize: 10.8,
                                                fontWeight: FontWeight.w600,
                                                color: _proText,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            item.$3,
                                            style: const TextStyle(
                                              fontSize: 8.8,
                                              color: _proTextDim,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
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
}

// =============================================================================
// HIGH-PRECISION PHOTOSHOP COMPOSITING PAINTER (Layers + Masks + Shadows + LUT)
// =============================================================================
class _PsDocumentPainter extends CustomPainter {
  final int docWidth;
  final int docHeight;
  final List<PsLayer> layers;
  final PsStroke? Function() getActiveStroke;
  final String? Function() getActiveStrokeLayerId;
  final bool Function() getActiveStrokeOnMask;
  final bool showMaskOverlay;
  final String canvasBgMode;
  final Color canvasBgColor1;
  final Color canvasBgColor2;
  final double canvasBgBlur;
  final bool showCheckerboard;
  final List<double>? colorMatrix;
  final double vignette;
  final bool showBeforeOriginal;
  final String? selectedLayerId;
  final Set<String> selectedLayerIds;
  final String? inlineEditingTextLayerId;
  final Rect? selectionRect;
  final bool marqueeIsEllipse;
  final List<PsPenNode> penNodes;
  final bool penPathClosed;
  final int? penSelectedNodeIdx;
  final Offset? Function() getPenHoverPt;
  final bool penHoverClosesPath;
  final bool showGuides;
  final List<double> hGuides;
  final List<double> vGuides;
  final bool showCropOverlay;
  final double cropTop;
  final double cropBottom;
  final double cropLeft;
  final double cropRight;
  final Offset? gradPreviewStart;
  final Offset? gradPreviewEnd;
  final Color gradPreviewC1;
  final Color gradPreviewC2;
  final double viewZoom;
  final bool perspectiveEditMode;
  final ui.Image? wandOverlayImage;
  final Offset? cloneSourceDocPt;
  final List<Offset> retouchLivePoints;
  final double retouchBrushRadius;
  final List<double> smartSnapX;
  final List<double> smartSnapY;
  final List<Offset> lassoPoints;
  final bool lassoClosed;
  final Offset? measureStartDoc;
  final Offset? measureEndDoc;

  _PsDocumentPainter({
    super.repaint,
    required this.docWidth,
    required this.docHeight,
    required this.layers,
    required this.getActiveStroke,
    required this.getActiveStrokeLayerId,
    required this.getActiveStrokeOnMask,
    required this.showMaskOverlay,
    required this.canvasBgMode,
    required this.canvasBgColor1,
    required this.canvasBgColor2,
    required this.canvasBgBlur,
    required this.showCheckerboard,
    required this.colorMatrix,
    required this.vignette,
    required this.showBeforeOriginal,
    required this.selectedLayerId,
    this.selectedLayerIds = const {},
    this.inlineEditingTextLayerId,
    required this.selectionRect,
    required this.marqueeIsEllipse,
    required this.penNodes,
    required this.penPathClosed,
    required this.penSelectedNodeIdx,
    required this.getPenHoverPt,
    required this.penHoverClosesPath,
    required this.showGuides,
    required this.hGuides,
    required this.vGuides,
    required this.showCropOverlay,
    required this.cropTop,
    required this.cropBottom,
    required this.cropLeft,
    required this.cropRight,
    required this.gradPreviewStart,
    required this.gradPreviewEnd,
    required this.gradPreviewC1,
    required this.gradPreviewC2,
    this.viewZoom = 1.0,
    this.perspectiveEditMode = false,
    this.wandOverlayImage,
    this.cloneSourceDocPt,
    this.retouchLivePoints = const [],
    this.retouchBrushRadius = 24.0,
    this.smartSnapX = const [],
    this.smartSnapY = const [],
    this.lassoPoints = const [],
    this.lassoClosed = false,
    this.measureStartDoc,
    this.measureEndDoc,
  });

  void _drawCheckerboard(Canvas canvas, Rect rect) {
    canvas.drawPicture(
      _PsCheckerboardCache.getPicture(rect.width.round(), rect.height.round()),
    );
  }

  static void drawStrokeStatic(
    Canvas canvas,
    PsStroke st, {
    required bool isMaskMode,
  }) {
    if (st.points.isEmpty) return;
    final blend = isMaskMode
        ? (st.isReveal ? BlendMode.srcOver : BlendMode.dstOut)
        : (st.isEraser ? BlendMode.clear : BlendMode.srcOver);
    final baseCol = isMaskMode ? const Color(0xFFFFFFFF) : st.color;

    if (st.isFilledShape) {
      final p = Paint()
        ..style = PaintingStyle.fill
        ..color = baseCol.withOpacity(st.opacity.clamp(0.0, 1.0))
        ..blendMode = blend;
      if (st.feather > 0.5) {
        p.maskFilter = MaskFilter.blur(BlurStyle.normal, st.feather);
      }
      if (st.isEllipse && st.points.length >= 2) {
        canvas.drawOval(Rect.fromPoints(st.points[0], st.points[1]), p);
      } else if (st.points.length >= 3) {
        final path = Path()..addPolygon(st.points, true);
        canvas.drawPath(path, p);
      }
      return;
    }

    final radius = (st.size / 2.0).clamp(0.5, 2000.0);
    final hardness = st.hardness.clamp(0.0, 1.0);
    final strength = (st.opacity * st.flow).clamp(0.02, 1.0);

    // 1. HARD BRUSH (Hardness >= 96%): Crisp single-path stroke — removes 100% in ONE swipe!
    if (hardness >= 0.96) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = st.size
        ..color = baseCol.withOpacity(strength)
        ..blendMode = blend;

      if (st.points.length == 1) {
        canvas.drawCircle(
          st.points.first,
          radius,
          paint..style = PaintingStyle.fill,
        );
        return;
      }

      final path = Path()..moveTo(st.points.first.dx, st.points.first.dy);
      for (int i = 1; i < st.points.length; i++) {
        final prev = st.points[i - 1];
        final cur = st.points[i];
        final mid = Offset((prev.dx + cur.dx) / 2, (prev.dy + cur.dy) / 2);
        path.quadraticBezierTo(prev.dx, prev.dy, mid.dx, mid.dy);
      }
      path.lineTo(st.points.last.dx, st.points.last.dy);
      canvas.drawPath(path, paint);
      return;
    }

    // 2. SOFT / HARDNESS-CONTROLLED PHOTOSHOP BRUSH (0% .. 95%):
    // Uses Pre-Rendered Brush Tip Sprite + SINGLE GPU/Skia `canvas.drawAtlas` batch call!
    final dabs = st.getDabs();
    if (dabs.isEmpty) return;

    final double targetRemove =
        ((0.22 + 0.78 * math.pow(hardness, 0.85)) * strength).clamp(0.02, 0.995);
    final double effOverlaps = 2.0 * (hardness + (1.0 - hardness) * 0.5) / 0.24;
    final double dabAlpha = (dabs.length == 1)
        ? targetRemove
        : (1.0 - math.pow(1.0 - targetRemove, 1.0 / math.max(1.0, effOverlaps)))
            .clamp(0.02, 1.0)
            .toDouble();

    final tipImg = _PsBrushSpriteCache.getTip(hardness);
    if (tipImg != null) {
      const double tipSz = 128.0;
      const double halfTip = 64.0;
      const srcRect = Rect.fromLTWH(0, 0, tipSz, tipSz);
      final scale = (st.size / tipSz).clamp(0.01, 40.0);
      final tint = baseCol.withOpacity(dabAlpha);

      final transforms = List<RSTransform>.generate(
        dabs.length,
        (idx) {
          final pt = dabs[idx];
          return RSTransform.fromComponents(
            rotation: 0.0,
            scale: scale,
            anchorX: halfTip,
            anchorY: halfTip,
            translateX: pt.dx,
            translateY: pt.dy,
          );
        },
        growable: false,
      );
      final rects = List<Rect>.filled(dabs.length, srcRect, growable: false);
      final colors = List<Color>.filled(dabs.length, tint, growable: false);

      canvas.drawAtlas(
        tipImg,
        transforms,
        rects,
        colors,
        BlendMode.modulate,
        null,
        Paint()
          ..blendMode = blend
          ..filterQuality = FilterQuality.low,
      );
      return;
    }

    // Instant radial fallback on first frame while 128px tip sprite finishes baking (<1ms)
    final double midStop = (hardness + 1.0) * 0.5;
    final dabColors = <Color>[
      baseCol.withOpacity(dabAlpha),
      baseCol.withOpacity(dabAlpha),
      baseCol.withOpacity(dabAlpha * 0.36),
      baseCol.withOpacity(0.0),
    ];
    final dabStops = <double>[0.0, hardness, midStop, 1.0];
    for (final pt in dabs) {
      final p = Paint()
        ..style = PaintingStyle.fill
        ..blendMode = blend
        ..shader = ui.Gradient.radial(pt, radius, dabColors, dabStops);
      canvas.drawCircle(pt, radius, p);
    }
  }

  void _drawStroke(Canvas canvas, PsStroke st, {required bool isMaskMode}) {
    drawStrokeStatic(canvas, st, isMaskMode: isMaskMode);
  }

  void _drawShapeContent(Canvas canvas, PsLayer l) {
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: l.width,
      height: l.height,
    );
    final fillP = Paint()
      ..color = l.fillColor
      ..style = PaintingStyle.fill;
    final strokeP = Paint()
      ..color = l.strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = l.strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (l.shapeKind) {
      case 'circle':
        if (l.hasFill) canvas.drawOval(rect, fillP);
        if (l.strokeWidth > 0.2) canvas.drawOval(rect, strokeP);
        break;
      case 'rect':
        if (l.hasFill) canvas.drawRect(rect, fillP);
        if (l.strokeWidth > 0.2) canvas.drawRect(rect, strokeP);
        break;
      case 'line':
        final p = Paint()
          ..color = l.hasFill ? l.fillColor : l.strokeColor
          ..strokeWidth = math.max(4.0, l.strokeWidth)
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          Offset(-l.width / 2, 0),
          Offset(l.width / 2, 0),
          p,
        );
        break;
      case 'arrow':
        final col = l.hasFill ? l.fillColor : l.strokeColor;
        final sw = math.max(6.0, l.strokeWidth);
        final p = Paint()
          ..color = col
          ..strokeWidth = sw
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke;
        final x1 = -l.width / 2, x2 = l.width / 2;
        final head = math.min(l.width * 0.28, 48.0);
        canvas.drawLine(Offset(x1, 0), Offset(x2 - head * 0.4, 0), p);
        final headPath = Path()
          ..moveTo(x2, 0)
          ..lineTo(x2 - head, -head * 0.7)
          ..lineTo(x2 - head, head * 0.7)
          ..close();
        canvas.drawPath(headPath, Paint()..color = col);
        break;
      case 'star':
        final rOut = math.min(l.width, l.height) / 2.0;
        final rIn = rOut * 0.45;
        final star = Path();
        for (int i = 0; i < 10; i++) {
          final rad = (i.isEven ? rOut : rIn);
          final ang = -math.pi / 2 + (i * math.pi / 5);
          final pt = Offset(math.cos(ang) * rad, math.sin(ang) * rad);
          if (i == 0) {
            star.moveTo(pt.dx, pt.dy);
          } else {
            star.lineTo(pt.dx, pt.dy);
          }
        }
        star.close();
        if (l.hasFill) canvas.drawPath(star, fillP);
        if (l.strokeWidth > 0.2) canvas.drawPath(star, strokeP);
        break;
      case 'polygon':
        if (l.customPolygonPts.length >= 3) {
          final poly = Path()..addPolygon(l.customPolygonPts, true);
          if (l.hasFill) canvas.drawPath(poly, fillP);
          if (l.strokeWidth > 0.2) canvas.drawPath(poly, strokeP);
        }
        break;
      case 'rounded':
        final rr = RRect.fromRectAndRadius(rect, Radius.circular(l.cornerRadius));
        if (l.hasFill) canvas.drawRRect(rr, fillP);
        if (l.strokeWidth > 0.2) canvas.drawRRect(rr, strokeP);
        break;
      default:
        final customPath = PsCustomShapesLibrary.buildShapePath(
          l.shapeKind,
          l.width,
          l.height,
          cornerRadius: l.cornerRadius,
        );
        if (l.hasFill) canvas.drawPath(customPath, fillP);
        if (l.strokeWidth > 0.2) canvas.drawPath(customPath, strokeP);
        break;
    }
  }

  FontWeight _resolveFontWeight(int wVal, bool fallbackBold) {
    switch (wVal) {
      case 100: return FontWeight.w100;
      case 200: return FontWeight.w200;
      case 300: return FontWeight.w300;
      case 400: return FontWeight.w400;
      case 500: return FontWeight.w500;
      case 600: return FontWeight.w600;
      case 700: return FontWeight.w700;
      case 800: return FontWeight.w800;
      case 900: return FontWeight.w900;
      default: return fallbackBold ? FontWeight.w800 : FontWeight.w400;
    }
  }

  String _applyTextCase(String raw, String mode) {
    switch (mode) {
      case 'upper':
      case 'small_caps':
        return raw.toUpperCase();
      case 'lower':
        return raw.toLowerCase();
      case 'title':
        return raw.splitMapJoin(
          RegExp(r'\S+'),
          onMatch: (m) {
            final w = m.group(0)!;
            if (w.isEmpty) return w;
            return '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}';
          },
        );
      default:
        return raw;
    }
  }

  static String _formatTextForOrientation(String raw, bool isVertical, bool isRtl) {
    if (!isVertical) return raw;
    // Stack characters vertically top-to-bottom (preserving Urdu words intact if RTL)
    final lines = raw.split('\n');
    final outLines = <String>[];
    for (final line in lines) {
      if (isRtl) {
        outLines.addAll(line.split(' ').where((w) => w.isNotEmpty));
      } else {
        for (final rune in line.runes) {
          outLines.add(String.fromCharCode(rune));
        }
      }
    }
    return outLines.isEmpty ? raw : outLines.join('\n');
  }

  /// Shared O(1)-cached visual size calculation for Text Layers (Zero TextPainter layout on hover!)
  static Size measureTextVisualSize(PsLayer l) {
    final key =
        '${l.text}|${l.textCase}|${l.fontSize.toStringAsFixed(1)}|${l.fontFamily}|${l.fontWeightVal}|${l.isItalic}|${l.lineHeight.toStringAsFixed(2)}|${l.letterSpacing.toStringAsFixed(1)}|${l.wordSpacing.toStringAsFixed(1)}|${l.isRtl}|${l.isVertical}|${l.textCurveBend.toStringAsFixed(1)}|${l.width.toStringAsFixed(1)}|${l.scale.toStringAsFixed(3)}|${l.textHasBg}|${l.strokeWidth.toStringAsFixed(1)}|${l.textAlign.index}';
    if (l.cachedTextMeasureKey == key && l.cachedTextMeasureSize != null) {
      return l.cachedTextMeasureSize!;
    }
    Size finish(Size sz) {
      l.cachedTextMeasureKey = key;
      l.cachedTextMeasureSize = sz;
      return sz;
    }
    String txt = l.text;
    switch (l.textCase) {
      case 'upper':
      case 'small_caps':
        txt = txt.toUpperCase();
        break;
      case 'lower':
        txt = txt.toLowerCase();
        break;
      case 'title':
        txt = txt.replaceAllMapped(
          RegExp(r'(\b\w)'),
          (m) => m.group(0)!.toUpperCase(),
        );
        break;
    }
    final effSize = l.textCase == 'small_caps' ? (l.fontSize * 0.84) : l.fontSize;
    final fw = switch (l.fontWeightVal) {
      <= 300 => FontWeight.w300,
      <= 400 => FontWeight.w400,
      <= 500 => FontWeight.w500,
      <= 600 => FontWeight.w600,
      <= 700 => FontWeight.w700,
      <= 800 => FontWeight.w800,
      _ => FontWeight.w900,
    };
    final sc = l.scale.abs().clamp(0.05, 10.0);
    final padX = l.textHasBg ? 48.0 : math.max(16.0, l.strokeWidth * 2.5 + 10.0);
    final padY = l.textHasBg ? 28.0 : math.max(10.0, l.strokeWidth * 2.5 + 6.0);

    // Curved / Round Text Bounding Box
    if (!l.isVertical && l.textCurveBend.abs() > 0.5) {
      final flat = txt.replaceAll('\n', ' ');
      final flatTp = TextPainter(
        text: TextSpan(
          text: flat.isEmpty ? ' ' : flat,
          style: TextStyle(
            fontSize: effSize,
            fontWeight: fw,
            fontStyle: l.isItalic ? FontStyle.italic : FontStyle.normal,
            fontFamily: l.fontFamily,
            letterSpacing: l.isRtl ? null : l.letterSpacing,
          ),
        ),
        textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr,
      )..layout();
      final chord = math.max(40.0, flatTp.width);
      final sweep =
          ((l.textCurveBend.abs().clamp(1.0, 100.0)) / 100.0) * 2.0 * math.pi;
      final radius = math.max(effSize * 0.85, chord / sweep);
      final halfAngle = math.min(math.pi / 2.0, sweep / 2.0);
      final fullHalf = math.min(math.pi, sweep / 2.0);
      final arcW = 2.0 * radius * math.sin(halfAngle) + effSize * 1.4;
      final arcH = radius * (1.0 - math.cos(fullHalf)) + flatTp.height * 1.35;
      return finish(Size(
        math.max(48.0, (arcW + padX) * sc),
        math.max(32.0, (arcH + padY) * sc),
      ));
    }

    final oriented = _formatTextForOrientation(txt, l.isVertical, l.isRtl);
    final tp = TextPainter(
      text: TextSpan(
        text: oriented.isEmpty ? ' ' : oriented,
        style: TextStyle(
          fontSize: effSize,
          fontWeight: fw,
          fontStyle: l.isItalic ? FontStyle.italic : FontStyle.normal,
          fontFamily: l.fontFamily,
          height: (l.isVertical ? (l.lineHeight * 0.88) : l.lineHeight)
              .clamp(0.20, 4.5),
          letterSpacing: (l.isRtl || l.isVertical) ? null : l.letterSpacing,
          wordSpacing: l.wordSpacing.abs() > 0.05 ? l.wordSpacing : null,
        ),
      ),
      textAlign: l.isVertical ? TextAlign.center : l.textAlign,
      textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr,
    )..layout(
        minWidth: (!l.isVertical && l.textAlign == TextAlign.justify)
            ? l.width
            : 0,
        maxWidth: math.max(effSize * 1.45, math.max(40.0, l.width)),
      );
    return finish(Size(
      math.max(40.0, (tp.width + padX) * sc),
      math.max(24.0, (tp.height + padY) * sc),
    ));
  }

  void _drawCurvedTextContent(
    Canvas canvas,
    PsLayer l,
    String renderedText,
    TextStyle Function({Color? color, Paint? foreground}) makeStyle,
  ) {
    final flat = renderedText.replaceAll('\n', ' ');
    if (flat.trim().isEmpty) return;

    // Split into words for joined Urdu/Arabic RTL script so cursive ligatures never break;
    // split into individual characters for English/Latin so arches & circles are ultra-smooth!
    final tokens = l.isRtl
        ? flat
            .split(' ')
            .where((w) => w.isNotEmpty)
            .map((w) => '$w ')
            .toList()
            .reversed
            .toList()
        : flat.runes.map((r) => String.fromCharCode(r)).toList();

    final glyphPainters = <TextPainter>[];
    double totalChord = 0.0;
    final extraStep = l.isRtl ? 0.0 : l.letterSpacing;
    for (int i = 0; i < tokens.length; i++) {
      final gp = TextPainter(
        text: TextSpan(
          text: tokens[i],
          style: makeStyle(color: l.textColor).copyWith(letterSpacing: 0.0),
        ),
        textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr,
      )..layout();
      glyphPainters.add(gp);
      final stepW = i < tokens.length - 1
          ? math.max(gp.width * 0.12, gp.width + extraStep)
          : gp.width;
      totalChord += stepW;
    }
    if (totalChord <= 1.0) return;

    final isUpward = l.textCurveBend > 0;
    final sweep =
        ((l.textCurveBend.abs().clamp(1.0, 100.0)) / 100.0) * 2.0 * math.pi;
    final effSize =
        l.textCase == 'small_caps' ? (l.fontSize * 0.84) : l.fontSize;
    final radius = math.max(effSize * 0.85, totalChord / sweep);
    final maxH = glyphPainters.fold<double>(
        effSize, (m, p) => p.height > m ? p.height : m);
    final fullHalf = math.min(math.pi, sweep / 2.0);
    final sagitta = radius * (1.0 - math.cos(fullHalf));
    final yCenterShift = isUpward ? (sagitta * 0.5) : (-sagitta * 0.5);

    double cursorArc = -totalChord / 2.0;
    for (int i = 0; i < tokens.length; i++) {
      final gp = glyphPainters[i];
      final midArc = cursorArc + gp.width / 2.0;
      final theta = midArc / radius;
      final gx = radius * math.sin(theta);
      final gy = isUpward
          ? (-radius * (1.0 - math.cos(theta)) + yCenterShift)
          : (radius * (1.0 - math.cos(theta)) + yCenterShift);
      final rot = isUpward ? theta : -theta;
      final charOff = Offset(-gp.width / 2.0, -maxH / 2.0);

      canvas.save();
      canvas.translate(gx, gy);
      canvas.rotate(rot);

      // 1. Outer Glow per glyph
      if (l.textGlowEnabled &&
          l.textGlowBlur > 0.3 &&
          l.textGlowOpacity > 0.02) {
        final passes = l.textGlowPasses.clamp(1, 3);
        for (int pIdx = passes; pIdx >= 1; pIdx--) {
          final sigma =
              (l.textGlowBlur * (0.45 + 0.35 * pIdx)).clamp(1.0, 90.0);
          final alpha = (l.textGlowOpacity / (0.85 + 0.25 * (pIdx - 1)))
              .clamp(0.05, 1.0);
          final glowTp = TextPainter(
            text: TextSpan(
              text: tokens[i],
              style: makeStyle(
                foreground: Paint()
                  ..color = l.textGlowColor.withOpacity(alpha)
                  ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma),
              ).copyWith(letterSpacing: 0.0),
            ),
            textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr,
          )..layout();
          glowTp.paint(canvas, charOff);
        }
      }

      // 2. Stroke / Outline per glyph
      if (l.strokeWidth > 0.2) {
        final stTp = TextPainter(
          text: TextSpan(
            text: tokens[i],
            style: makeStyle(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = l.strokeWidth * 2
                ..strokeJoin = StrokeJoin.round
                ..color = l.strokeColor,
            ).copyWith(letterSpacing: 0.0),
          ),
          textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr,
        )..layout();
        stTp.paint(canvas, charOff);
      }

      // 3. Solid or Gradient Fill per glyph
      if (l.textHasGradient) {
        final rad = l.textGradAngleDeg * math.pi / 180.0;
        final cx = gp.width / 2.0;
        final cy = maxH / 2.0;
        final span = math.max(12.0, math.max(gp.width, maxH) * 0.55);
        final dx = math.cos(rad) * span;
        final dy = math.sin(rad) * span;
        final gradTp = TextPainter(
          text: TextSpan(
            text: tokens[i],
            style: makeStyle(
              foreground: Paint()
                ..shader = ui.Gradient.linear(
                  Offset(cx - dx, cy - dy),
                  Offset(cx + dx, cy + dy),
                  [l.textGradColor1, l.textGradColor2],
                ),
            ).copyWith(letterSpacing: 0.0),
          ),
          textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr,
        )..layout();
        gradTp.paint(canvas, charOff);
      } else {
        gp.paint(canvas, charOff);
      }

      canvas.restore();
      cursorArc += math.max(gp.width * 0.12, gp.width + extraStep);
    }
  }

  void _drawTextContent(Canvas canvas, PsLayer l) {
    // Skip drawing static text while the user is actively typing/selecting in the live On-Canvas Editor!
    if (inlineEditingTextLayerId != null && l.id == inlineEditingTextLayerId) {
      return;
    }

    final renderedText = _applyTextCase(l.text, l.textCase);
    final decos = <TextDecoration>[
      if (l.isUnderline) TextDecoration.underline,
      if (l.isStrikethrough) TextDecoration.lineThrough,
      if (l.isOverline) TextDecoration.overline,
    ];
    final combinedDeco = decos.isEmpty
        ? TextDecoration.none
        : TextDecoration.combine(decos);

    final effSize = l.textCase == 'small_caps' ? (l.fontSize * 0.84) : l.fontSize;

    TextStyle makeStyle({Color? color, Paint? foreground}) => TextStyle(
          fontSize: effSize,
          fontWeight: _resolveFontWeight(l.fontWeightVal, l.isBold),
          fontStyle: l.isItalic ? FontStyle.italic : FontStyle.normal,
          fontFamily: l.fontFamily,
          color: foreground == null ? color : null,
          foreground: foreground,
          height: (l.isVertical ? (l.lineHeight * 0.88) : l.lineHeight)
              .clamp(0.20, 4.5),
          letterSpacing: (l.isRtl || l.isVertical) ? null : l.letterSpacing,
          wordSpacing: l.wordSpacing.abs() > 0.05 ? l.wordSpacing : null,
          decoration: combinedDeco,
          decorationColor: l.textColor,
          decorationThickness: 1.6,
        );

    // Curved / Round Text Path Renderer (Upward Arch, Downward Smile, Full Circle!)
    if (!l.isVertical && l.textCurveBend.abs() > 0.5) {
      _drawCurvedTextContent(canvas, l, renderedText, makeStyle);
      return;
    }

    final orientedText =
        _formatTextForOrientation(renderedText, l.isVertical, l.isRtl);
    final effAlign = l.isVertical ? TextAlign.center : l.textAlign;

    final measureTp = TextPainter(
      text: TextSpan(text: orientedText, style: makeStyle(color: l.textColor)),
      textAlign: effAlign,
      textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr,
    )..layout(
        minWidth: (!l.isVertical && effAlign == TextAlign.justify) ? l.width : 0,
        maxWidth: math.max(effSize * 1.45, math.max(40.0, l.width)),
      );

    final off = Offset(-measureTp.width / 2, -measureTp.height / 2);

    // 1. Background Pill / Box
    if (l.textHasBg) {
      final bgRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
            off.dx - 24, off.dy - 14, measureTp.width + 48, measureTp.height + 28),
        Radius.circular(l.textBgRadius),
      );
      canvas.drawRRect(
        bgRect,
        Paint()..color = l.textBgColor.withOpacity(l.textBgOpacity),
      );
    }

    // 2. Photoshop-Style OUTER GLOW (1..3 soft glow passes behind stroke & fill!)
    if (l.textGlowEnabled && l.textGlowBlur > 0.3 && l.textGlowOpacity > 0.02) {
      final passes = l.textGlowPasses.clamp(1, 3);
      for (int pIdx = passes; pIdx >= 1; pIdx--) {
        final sigma = (l.textGlowBlur * (0.45 + 0.35 * pIdx)).clamp(1.0, 90.0);
        final alpha =
            (l.textGlowOpacity / (0.85 + 0.25 * (pIdx - 1))).clamp(0.05, 1.0);
        final glowPaint = Paint()
          ..color = l.textGlowColor.withOpacity(alpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);
        final glowTp = TextPainter(
          text: TextSpan(
            text: orientedText,
            style: makeStyle(foreground: glowPaint),
          ),
          textAlign: effAlign,
          textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr,
        )..layout(
            minWidth: (!l.isVertical && effAlign == TextAlign.justify) ? l.width : 0,
            maxWidth: math.max(effSize * 1.45, math.max(40.0, l.width)),
          );
        glowTp.paint(canvas, off);
      }
    }

    // 3. Crisp Stroke / Outline
    if (l.strokeWidth > 0.2) {
      final strokeTp = TextPainter(
        text: TextSpan(
          text: orientedText,
          style: makeStyle(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = l.strokeWidth * 2
              ..strokeJoin = StrokeJoin.round
              ..color = l.strokeColor,
          ),
        ),
        textAlign: effAlign,
        textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr,
      )..layout(
          minWidth: (!l.isVertical && effAlign == TextAlign.justify) ? l.width : 0,
          maxWidth: math.max(effSize * 1.45, math.max(40.0, l.width)),
        );
      strokeTp.paint(canvas, off);
    }

    // 4. Main Text Fill (Solid Color OR Rotatable Linear Gradient!)
    if (l.textHasGradient) {
      final rad = l.textGradAngleDeg * math.pi / 180.0;
      final cx = measureTp.width / 2.0;
      final cy = measureTp.height / 2.0;
      final span =
          math.max(20.0, math.max(measureTp.width, measureTp.height) * 0.55);
      final dx = math.cos(rad) * span;
      final dy = math.sin(rad) * span;
      final gradPaint = Paint()
        ..shader = ui.Gradient.linear(
          Offset(cx - dx, cy - dy),
          Offset(cx + dx, cy + dy),
          [l.textGradColor1, l.textGradColor2],
        );
      final gradTp = TextPainter(
        text: TextSpan(
          text: orientedText,
          style: makeStyle(foreground: gradPaint),
        ),
        textAlign: effAlign,
        textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr,
      )..layout(
          minWidth: (!l.isVertical && effAlign == TextAlign.justify) ? l.width : 0,
          maxWidth: math.max(effSize * 1.45, math.max(40.0, l.width)),
        );
      gradTp.paint(canvas, off);
    } else {
      measureTp.paint(canvas, off);
    }
  }

  void _drawRawLayerPixels(Canvas canvas, PsLayer l, Rect docRect) {
    if (l.type == 'paint') {
      canvas.saveLayer(docRect, Paint());
      for (final st in l.paintStrokes) {
        _drawStroke(canvas, st, isMaskMode: false);
      }
      final actSt = getActiveStroke();
      if (actSt != null &&
          !getActiveStrokeOnMask() &&
          getActiveStrokeLayerId() == l.id) {
        _drawStroke(canvas, actSt, isMaskMode: false);
      }
      canvas.restore();
      return;
    }

    if (l.type == 'gradient') {
      final p1 = Offset(
        l.gradStartFrac.dx * docRect.width,
        l.gradStartFrac.dy * docRect.height,
      );
      final p2 = Offset(
        l.gradEndFrac.dx * docRect.width,
        l.gradEndFrac.dy * docRect.height,
      );
      final shader = l.gradIsRadial
          ? ui.Gradient.radial(
              p1,
              math.max(20.0, (p2 - p1).distance),
              [l.gradColor1, l.gradColor2],
            )
          : ui.Gradient.linear(p1, p2, [l.gradColor1, l.gradColor2]);
      canvas.drawRect(docRect, Paint()..shader = shader);
      return;
    }

    if (l.type == 'adjustment') {
      if (l.adjKind == 'solid_color') {
        canvas.drawRect(docRect, Paint()..color = l.adjColor);
      }
      return;
    }

    canvas.save();
    canvas.translate(l.x, l.y);
    if (l.rotationDeg.abs() > 0.01) {
      canvas.rotate(l.rotationDeg * math.pi / 180.0);
    }

    bool appliedPersp = false;
    if (l.perspectiveCorners != null && l.perspectiveCorners!.length == 4) {
      final Size effSz = l.type == 'text'
          ? measureTextVisualSize(l)
          : Size((l.width * l.scale).abs(), (l.height * l.scale).abs());
      final hw = math.max(12.0, effSz.width * 0.5);
      final hh = math.max(12.0, effSz.height * 0.5);
      final srcCorners = [
        Offset(-hw, -hh),
        Offset(hw, -hh),
        Offset(hw, hh),
        Offset(-hw, hh),
      ];
      final m4 = PsPerspectiveMath.computeHomographyMatrix4(
        srcCorners,
        l.perspectiveCorners!,
      );
      if (m4 != null) {
        canvas.transform(m4);
        appliedPersp = true;
      }
    }

    canvas.scale(
      l.scale * (l.flipH ? -1.0 : 1.0),
      l.scale * (l.flipV ? -1.0 : 1.0),
    );
    // Avoid unused warning when perspective applied
    if (appliedPersp) {}

    if ((l.type == 'image' || l.type == 'smart_object') &&
        l.decodedImage != null) {
      final src = Rect.fromLTWH(
        0,
        0,
        l.decodedImage!.width.toDouble(),
        l.decodedImage!.height.toDouble(),
      );
      final dst = Rect.fromCenter(
        center: Offset.zero,
        width: l.width,
        height: l.height,
      );
      final imgPaint = Paint()..filterQuality = FilterQuality.high;
      if (l.edgeSmooth > 0.2) {
        imgPaint.imageFilter = ui.ImageFilter.blur(
          sigmaX: l.edgeSmooth * 0.25,
          sigmaY: l.edgeSmooth * 0.25,
        );
      }
      canvas.drawImageRect(l.decodedImage!, src, dst, imgPaint);
    } else if (l.type == 'shape') {
      _drawShapeContent(canvas, l);
    } else if (l.type == 'text') {
      _drawTextContent(canvas, l);
    }
    canvas.restore();
  }

  void _drawMaskAlphaChannel(Canvas canvas, PsLayer l, Rect docRect) {
    final canUseBaked = showCheckerboard && // Offscreen export always renders lossless vectors!
        l.cachedMaskImage != null &&
        l.cachedMaskStrokeCount == l.maskStrokes.length &&
        l.cachedMaskInverted == l.maskInverted &&
        l.cachedMaskW == docWidth &&
        l.cachedMaskH == docHeight;

    if (canUseBaked) {
      // O(1) SINGLE BITMAP BLIT for all previous strokes!
      canvas.drawImage(l.cachedMaskImage!, Offset.zero, Paint());
    } else {
      if (!l.maskInverted) {
        canvas.drawRect(docRect, Paint()..color = const Color(0xFFFFFFFF));
      }
      for (final st in l.maskStrokes) {
        if (st.isFilledShape && l.maskFeather > st.feather) {
          _drawStroke(
            canvas,
            PsStroke(
              points: st.points,
              color: st.color,
              size: st.size,
              opacity: st.opacity,
              hardness: st.hardness,
              flow: st.flow,
              feather: l.maskFeather,
              isReveal: st.isReveal,
              isFilledShape: true,
              isEllipse: st.isEllipse,
            ),
            isMaskMode: true,
          );
        } else {
          _drawStroke(canvas, st, isMaskMode: true);
        }
      }
    }

    final actSt = getActiveStroke();
    if (actSt != null &&
        getActiveStrokeOnMask() &&
        getActiveStrokeLayerId() == l.id) {
      _drawStroke(canvas, actSt, isMaskMode: true);
    }
  }

  void _applyLayerMaskIfAny(Canvas canvas, PsLayer l, Rect docRect) {
    if (!l.hasMask) return;
    final maskPaint = Paint()..blendMode = BlendMode.dstIn;
    if (l.maskFeather > 0.5) {
      maskPaint.imageFilter = ui.ImageFilter.blur(
        sigmaX: l.maskFeather * 0.5,
        sigmaY: l.maskFeather * 0.5,
      );
    }
    canvas.saveLayer(docRect, maskPaint);
    _drawMaskAlphaChannel(canvas, l, docRect);
    canvas.restore();
  }

  /// Photoshop Rubylith Red Mask Overlay: highlights masked-out (hidden) areas in translucent red!
  void _drawMaskRubylithOverlay(Canvas canvas, PsLayer l, Rect docRect) {
    if (!l.hasMask) return;
    canvas.saveLayer(docRect, Paint());
    canvas.drawRect(docRect, Paint()..color = const Color(0x78EF4444));
    canvas.saveLayer(docRect, Paint()..blendMode = BlendMode.dstOut);
    _drawMaskAlphaChannel(canvas, l, docRect);
    canvas.restore();
    canvas.restore();
  }

  static List<double> _combineMat(List<double> a, List<double> b) {
    final out = List<double>.filled(20, 0.0);
    for (int r = 0; r < 4; r++) {
      for (int c = 0; c < 4; c++) {
        out[r * 5 + c] = a[r * 5 + 0] * b[0 * 5 + c] +
            a[r * 5 + 1] * b[1 * 5 + c] +
            a[r * 5 + 2] * b[2 * 5 + c] +
            a[r * 5 + 3] * b[3 * 5 + c];
      }
      out[r * 5 + 4] = a[r * 5 + 0] * b[4] +
          a[r * 5 + 1] * b[9] +
          a[r * 5 + 2] * b[14] +
          a[r * 5 + 3] * b[19] +
          a[r * 5 + 4];
    }
    return out;
  }

  double _effectiveLayerOpacity(PsLayer l) {
    if (l.type == 'group' || !l.visible || l.opacity <= 0.005) return 0.0;
    double groupOpac = 1.0;
    if (l.groupId != null) {
      for (final g in layers) {
        if (g.id == l.groupId && g.type == 'group') {
          if (!g.visible || g.opacity <= 0.005) return 0.0;
          groupOpac = g.opacity;
          break;
        }
      }
    }
    return (l.opacity * groupOpac).clamp(0.0, 1.0);
  }

  void _drawLayerOuterShadows(
      Canvas canvas, PsLayer l, Rect docRect, double effOpacity) {
    if (l.contactShadowEnabled) {
      final sw = (l.width * l.scale * l.contactShadowSpread)
          .abs()
          .clamp(40.0, docRect.width);
      final sh = (sw * 0.14).clamp(16.0, 90.0);
      final cy = l.y + (l.height * l.scale).abs() * 0.5 + l.contactShadowOffsetY;
      final shadowRect =
          Rect.fromCenter(center: Offset(l.x, cy), width: sw, height: sh);
      canvas.drawOval(
        shadowRect,
        Paint()
          ..color =
              Colors.black.withOpacity((l.contactShadowOpacity * effOpacity).clamp(0.0, 1.0))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, sh * 0.6),
      );
    }

    if (l.dropShadowEnabled) {
      canvas.saveLayer(
        docRect,
        Paint()
          ..imageFilter = l.dropShadowBlur > 0.5
              ? ui.ImageFilter.blur(
                  sigmaX: l.dropShadowBlur * 0.6,
                  sigmaY: l.dropShadowBlur * 0.6,
                )
              : null,
      );
      canvas.save();
      canvas.translate(l.dropShadowOffsetX, l.dropShadowOffsetY);
      canvas.saveLayer(
        docRect,
        Paint()
          ..colorFilter = ColorFilter.mode(
            l.dropShadowColor
                .withOpacity((l.dropShadowOpacity * effOpacity).clamp(0.0, 1.0)),
            BlendMode.srcIn,
          ),
      );
      _drawRawLayerPixels(canvas, l, docRect);
      _applyLayerMaskIfAny(canvas, l, docRect);
      canvas.restore();
      canvas.restore();
      canvas.restore();
    }
  }

  /// Renders Photoshop Layer Styles (fx) Outer Stroke around ANY layer's alpha silhouette (PNG cutouts, text, shapes, smart objects!)
  void _drawLayerFxOuterStroke(
      Canvas canvas, PsLayer l, Rect docRect, double effOpacity) {
    if (!l.fxStrokeEnabled || l.fxStrokeWidth <= 0.4) return;
    final sw = l.fxStrokeWidth.clamp(1.0, 48.0);
    canvas.saveLayer(
      docRect,
      Paint()
        ..colorFilter = ColorFilter.mode(
          l.fxStrokeColor.withOpacity(effOpacity),
          BlendMode.srcIn,
        ),
    );
    const int samples = 12;
    for (int s = 0; s < samples; s++) {
      final a = (s / samples) * math.pi * 2.0;
      canvas.save();
      canvas.translate(math.cos(a) * sw, math.sin(a) * sw);
      _drawRawLayerPixels(canvas, l, docRect);
      _applyLayerMaskIfAny(canvas, l, docRect);
      canvas.restore();
    }
    canvas.restore();
  }

  /// Renders Inner Layer Styles (Color Overlay, Gradient Overlay, Inner Glow, Bevel & Emboss) strictly inside the layer silhouette!
  void _drawLayerFxInnerStyles(Canvas canvas, PsLayer l, Rect docRect) {
    if (l.fxColorOverlayEnabled && l.fxColorOverlayOpacity > 0.01) {
      canvas.saveLayer(docRect, Paint()..blendMode = BlendMode.srcATop);
      canvas.drawRect(
        docRect,
        Paint()
          ..color = l.fxColorOverlayColor
              .withOpacity(l.fxColorOverlayOpacity.clamp(0.0, 1.0)),
      );
      canvas.restore();
    }

    if (l.fxGradOverlayEnabled && l.fxGradOverlayOpacity > 0.01) {
      final rad = l.fxGradOverlayAngleDeg * math.pi / 180.0;
      final cx = l.x;
      final cy = l.y;
      final span = math.max(
        60.0,
        math.max((l.width * l.scale).abs(), (l.height * l.scale).abs()) * 0.55,
      );
      final p1 = Offset(cx - math.cos(rad) * span, cy - math.sin(rad) * span);
      final p2 = Offset(cx + math.cos(rad) * span, cy + math.sin(rad) * span);
      canvas.saveLayer(
        docRect,
        Paint()
          ..color = Color.fromRGBO(255, 255, 255, l.fxGradOverlayOpacity)
          ..blendMode = BlendMode.srcATop,
      );
      canvas.drawRect(
        docRect,
        Paint()
          ..shader = ui.Gradient.linear(
            p1,
            p2,
            [l.fxGradOverlayColor1, l.fxGradOverlayColor2],
          ),
      );
      canvas.restore();
    }

    if (l.fxInnerGlowEnabled && l.fxInnerGlowOpacity > 0.01) {
      // Inverted alpha mask blurred inward -> genuine Photoshop Inner Glow!
      canvas.saveLayer(
        docRect,
        Paint()
          ..color = Color.fromRGBO(255, 255, 255, l.fxInnerGlowOpacity)
          ..blendMode = BlendMode.srcATop,
      );
      canvas.saveLayer(
        docRect,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: l.fxInnerGlowBlur * 0.5,
            sigmaY: l.fxInnerGlowBlur * 0.5,
          ),
      );
      canvas.drawRect(docRect, Paint()..color = l.fxInnerGlowColor);
      canvas.saveLayer(docRect, Paint()..blendMode = BlendMode.dstOut);
      _drawRawLayerPixels(canvas, l, docRect);
      _applyLayerMaskIfAny(canvas, l, docRect);
      canvas.restore();
      canvas.restore();
      canvas.restore();
    }

    if (l.fxBevelEnabled && l.fxBevelOpacity > 0.01) {
      final d = l.fxBevelDepth.clamp(1.0, 24.0);
      // Top-left bright highlight bevel
      canvas.saveLayer(
        docRect,
        Paint()
          ..color = Color.fromRGBO(255, 255, 255, l.fxBevelOpacity * 0.65)
          ..blendMode = BlendMode.srcATop,
      );
      canvas.saveLayer(
        docRect,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(sigmaX: d * 0.5, sigmaY: d * 0.5),
      );
      canvas.drawRect(docRect, Paint()..color = Colors.white);
      canvas.saveLayer(docRect, Paint()..blendMode = BlendMode.dstOut);
      canvas.save();
      canvas.translate(d, d);
      _drawRawLayerPixels(canvas, l, docRect);
      _applyLayerMaskIfAny(canvas, l, docRect);
      canvas.restore();
      canvas.restore();
      canvas.restore();
      canvas.restore();

      // Bottom-right dark shadow bevel
      canvas.saveLayer(
        docRect,
        Paint()
          ..color = Color.fromRGBO(255, 255, 255, l.fxBevelOpacity * 0.65)
          ..blendMode = BlendMode.srcATop,
      );
      canvas.saveLayer(
        docRect,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(sigmaX: d * 0.5, sigmaY: d * 0.5),
      );
      canvas.drawRect(docRect, Paint()..color = Colors.black);
      canvas.saveLayer(docRect, Paint()..blendMode = BlendMode.dstOut);
      canvas.save();
      canvas.translate(-d, -d);
      _drawRawLayerPixels(canvas, l, docRect);
      _applyLayerMaskIfAny(canvas, l, docRect);
      canvas.restore();
      canvas.restore();
      canvas.restore();
      canvas.restore();
    }
  }

  void _drawSingleLayerWithEffects(Canvas canvas, PsLayer l, Rect docRect) {
    final effOpacity = _effectiveLayerOpacity(l);
    if (effOpacity <= 0.005) return;

    // 1. Contact Shadow & Drop Shadow (Alpha-aware silhouette shadow)
    _drawLayerOuterShadows(canvas, l, docRect, effOpacity);

    // 2. fx Outer Stroke (Rendered cleanly behind main pixels)
    _drawLayerFxOuterStroke(canvas, l, docRect, effOpacity);

    // 3. Main Layer + Non-Destructive Mask + Inner fx Styles + Opacity + Blend Mode
    canvas.saveLayer(
      docRect,
      Paint()
        ..color = Color.fromRGBO(255, 255, 255, effOpacity)
        ..blendMode = l.uiBlendMode,
    );
    _drawRawLayerPixels(canvas, l, docRect);
    _applyLayerMaskIfAny(canvas, l, docRect);
    _drawLayerFxInnerStyles(canvas, l, docRect);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final docRect = Rect.fromLTWH(0, 0, docWidth.toDouble(), docHeight.toDouble());
    canvas.clipRect(docRect);

    // 1. Transparent Checkerboard (Preview only)
    if (showCheckerboard && canvasBgMode == 'transparent') {
      _drawCheckerboard(canvas, docRect);
    }

    // 2. Global Color Grading / LUT Wrapper
    final hasColorGrade = colorMatrix != null && !showBeforeOriginal;
    if (hasColorGrade) {
      canvas.saveLayer(
        docRect,
        Paint()..colorFilter = ColorFilter.matrix(colorMatrix!),
      );
    }

    // 3. Smart Canvas Background Fill (Solid / Gradient / Blur BG)
    if (canvasBgMode == 'solid') {
      canvas.drawRect(docRect, Paint()..color = canvasBgColor1);
    } else if (canvasBgMode == 'gradient') {
      canvas.drawRect(
        docRect,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(docRect.width, docRect.height),
            [canvasBgColor1, canvasBgColor2],
          ),
      );
    } else if (canvasBgMode == 'blur') {
      PsLayer? firstImg;
      for (final l in layers) {
        if (l.type == 'image' && l.decodedImage != null) {
          firstImg = l;
          break;
        }
      }
      if (firstImg != null && firstImg.decodedImage != null) {
        final im = firstImg.decodedImage!;
        final sc = math.max(docRect.width / im.width, docRect.height / im.height);
        final dw = im.width * sc, dh = im.height * sc;
        canvas.saveLayer(
          docRect,
          Paint()
            ..imageFilter = ui.ImageFilter.blur(
                sigmaX: canvasBgBlur, sigmaY: canvasBgBlur),
        );
        canvas.drawImageRect(
          im,
          Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()),
          Rect.fromCenter(center: docRect.center, width: dw, height: dh),
          Paint()..filterQuality = FilterQuality.medium,
        );
        canvas.restore();
      } else {
        canvas.drawRect(docRect, Paint()..color = canvasBgColor1);
      }
    }

    // 4. Composite All Drawable Layers Bottom-to-Top (Photoshop Clipping Masks + Non-Destructive Adjustment Layers!)
    final drawableLayers = layers.where((l) => l.type != 'group').toList();

    void paintStackUpTo(int endExclusive) {
      // Find topmost visible unclipped ColorMatrix Adjustment Layer below endExclusive!
      int topAdjIdx = -1;
      List<double>? topAdjMat;
      for (int m = endExclusive - 1; m >= 0; m--) {
        final cand = drawableLayers[m];
        if (cand.type == 'adjustment' &&
            !cand.clippedToBelow &&
            cand.adjKind != 'solid_color' &&
            _effectiveLayerOpacity(cand) > 0.005) {
          final mat = PsAdjustmentMath.buildMatrixForLayer(cand);
          if (mat != null) {
            topAdjIdx = m;
            topAdjMat = mat;
            break;
          }
        }
      }

      int startIdx = 0;
      if (topAdjIdx != -1 && topAdjMat != null) {
        final adjLayer = drawableLayers[topAdjIdx];
        final adjOpac = _effectiveLayerOpacity(adjLayer);
        // If opacity < 1 or masked, draw unadjusted base first, then masked/blended adjusted pass!
        if (adjOpac < 0.995 || adjLayer.hasMask) {
          paintStackUpTo(topAdjIdx);
          canvas.saveLayer(
            docRect,
            Paint()
              ..color = Color.fromRGBO(255, 255, 255, adjOpac)
              ..blendMode = adjLayer.uiBlendMode,
          );
          canvas.saveLayer(
            docRect,
            Paint()..colorFilter = ColorFilter.matrix(topAdjMat),
          );
          paintStackUpTo(topAdjIdx);
          canvas.restore();
          _applyLayerMaskIfAny(canvas, adjLayer, docRect);
          canvas.restore();
        } else {
          canvas.saveLayer(
            docRect,
            Paint()..colorFilter = ColorFilter.matrix(topAdjMat),
          );
          paintStackUpTo(topAdjIdx);
          canvas.restore();
        }
        startIdx = topAdjIdx + 1;
      }

      int i = startIdx;
      while (i < endExclusive) {
        final base = drawableLayers[i];
        int j = i + 1;
        while (j < endExclusive && drawableLayers[j].clippedToBelow) {
          j++;
        }
        if (j == i + 1) {
          _drawSingleLayerWithEffects(canvas, base, docRect);
        } else {
          // Photoshop Clipping Mask Group: supports Images, Text, Shapes, Smart Objects AND Clipped Adjustment Layers!
          final baseEffOpac = _effectiveLayerOpacity(base);
          if (baseEffOpac > 0.005) {
            _drawLayerOuterShadows(canvas, base, docRect, baseEffOpac);
            _drawLayerFxOuterStroke(canvas, base, docRect, baseEffOpac);

            // Collect any clipped ColorMatrix adjustment layers attached to this base layer!
            List<double>? combinedClipAdj;
            for (int k = i + 1; k < j; k++) {
              final cl = drawableLayers[k];
              if (cl.type == 'adjustment' &&
                  cl.adjKind != 'solid_color' &&
                  _effectiveLayerOpacity(cl) > 0.005) {
                final m = PsAdjustmentMath.buildMatrixForLayer(cl);
                if (m != null) {
                  combinedClipAdj = combinedClipAdj == null
                      ? m
                      : _combineMat(m, combinedClipAdj);
                }
              }
            }

            canvas.saveLayer(
              docRect,
              Paint()
                ..color = Color.fromRGBO(255, 255, 255, baseEffOpac)
                ..blendMode = base.uiBlendMode,
            );

            // Draw base layer silhouette (with any clipped Adjustment Layer ColorFilter applied strictly to base!)
            canvas.saveLayer(
              docRect,
              combinedClipAdj != null
                  ? (Paint()..colorFilter = ColorFilter.matrix(combinedClipAdj))
                  : Paint(),
            );
            _drawRawLayerPixels(canvas, base, docRect);
            _applyLayerMaskIfAny(canvas, base, docRect);
            _drawLayerFxInnerStyles(canvas, base, docRect);
            canvas.restore();

            // Composite every non-matrix clipped layer (Image, Gradient, Solid Color, Paint, Text, Shape) inside base alpha!
            for (int k = i + 1; k < j; k++) {
              final cl = drawableLayers[k];
              if (cl.type == 'adjustment' && cl.adjKind != 'solid_color') {
                continue;
              }
              final clOpac = _effectiveLayerOpacity(cl);
              if (clOpac <= 0.005) continue;

              if (cl.blendModeId == 'normal') {
                canvas.saveLayer(
                  docRect,
                  Paint()
                    ..color = Color.fromRGBO(255, 255, 255, clOpac)
                    ..blendMode = BlendMode.srcATop,
                );
                _drawRawLayerPixels(canvas, cl, docRect);
                _applyLayerMaskIfAny(canvas, cl, docRect);
                _drawLayerFxInnerStyles(canvas, cl, docRect);
                canvas.restore();
              } else {
                canvas.saveLayer(
                  docRect,
                  Paint()
                    ..color = Color.fromRGBO(255, 255, 255, clOpac)
                    ..blendMode = cl.uiBlendMode,
                );
                _drawRawLayerPixels(canvas, cl, docRect);
                _applyLayerMaskIfAny(canvas, cl, docRect);
                _drawLayerFxInnerStyles(canvas, cl, docRect);
                canvas.restore();

                canvas.saveLayer(docRect, Paint()..blendMode = BlendMode.dstIn);
                _drawRawLayerPixels(canvas, base, docRect);
                _applyLayerMaskIfAny(canvas, base, docRect);
                canvas.restore();
              }
            }

            canvas.restore();
          }
        }
        i = j;
      }
    }

    paintStackUpTo(drawableLayers.length);

    // 5. Vignette Overlay
    if (vignette > 0.01 && !showBeforeOriginal) {
      final vPaint = Paint()
        ..shader = ui.Gradient.radial(
          docRect.center,
          docRect.longestSide * 0.72,
          [
            Colors.transparent,
            Colors.black.withOpacity((vignette * 0.85).clamp(0.0, 0.90)),
          ],
          const [0.48, 1.0],
        );
      canvas.drawRect(docRect, vPaint);
    }

    if (hasColorGrade) {
      canvas.restore();
    }

    // 5B. Optional Photoshop Red Rubylith Mask Overlay (`\`) for Selected Layer
    if (showMaskOverlay && selectedLayerId != null) {
      for (final l in layers) {
        if (l.id == selectedLayerId && l.hasMask && l.visible) {
          _drawMaskRubylithOverlay(canvas, l, docRect);
          break;
        }
      }
    }

    // 6. Live Gradient Tool Drag Line Preview
    if (gradPreviewStart != null && gradPreviewEnd != null) {
      final gp = Paint()
        ..color = Colors.white
        ..strokeWidth = 3.0;
      canvas.drawLine(gradPreviewStart!, gradPreviewEnd!, gp);
      canvas.drawCircle(gradPreviewStart!, 8, Paint()..color = gradPreviewC1);
      canvas.drawCircle(gradPreviewEnd!, 8, Paint()..color = gradPreviewC2);
    }

    // 6B. Multi-Selected Secondary Layer Highlight Outlines (from Canvas Rubber-Band Drag or Shift+Click!)
    if (selectedLayerIds.length > 1) {
      final invZ = (1.0 / math.max(0.10, viewZoom));
      final multiStroke = Paint()
        ..color = const Color(0xFF60A5FA).withAlpha(220)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (1.4 * invZ).clamp(1.0, 5.0);
      final multiFill = Paint()
        ..color = const Color(0xFF3B82F6).withAlpha(18)
        ..style = PaintingStyle.fill;
      for (final l in layers) {
        if (!selectedLayerIds.contains(l.id) ||
            l.id == selectedLayerId ||
            !l.visible ||
            l.type == 'paint' ||
            l.type == 'gradient' ||
            l.type == 'group' ||
            l.type == 'adjustment') {
          continue;
        }
        canvas.save();
        canvas.translate(l.x, l.y);
        if (l.rotationDeg.abs() > 0.01) {
          canvas.rotate(l.rotationDeg * math.pi / 180.0);
        }
        final effSz = l.type == 'text'
            ? measureTextVisualSize(l)
            : Size((l.width * l.scale).abs(), (l.height * l.scale).abs());
        final box = Rect.fromCenter(
          center: Offset.zero,
          width: math.max(24.0, effSz.width),
          height: math.max(24.0, effSz.height),
        );
        canvas.drawRect(box, multiFill);
        canvas.drawRect(box, multiStroke);
        canvas.restore();
      }
    }

    // 7. Selected Layer Interactive Free-Transform Bounding Box (Hidden while live Inline Text Editor is open!)
    if (selectedLayerId != null && selectedLayerId != inlineEditingTextLayerId) {
      for (final l in layers) {
        if (l.id == selectedLayerId &&
            l.visible &&
            l.type != 'paint' &&
            l.type != 'gradient' &&
            l.type != 'group' &&
            l.type != 'adjustment') {
          canvas.save();
          canvas.translate(l.x, l.y);
          if (l.rotationDeg.abs() > 0.01) {
            canvas.rotate(l.rotationDeg * math.pi / 180.0);
          }
          final Size effSz = l.type == 'text'
              ? measureTextVisualSize(l)
              : Size((l.width * l.scale).abs(), (l.height * l.scale).abs());
          final box = Rect.fromCenter(
            center: Offset.zero,
            width: math.max(24.0, effSz.width),
            height: math.max(24.0, effSz.height),
          );
          final invZ = (1.0 / math.max(0.10, viewZoom));
          final strokeW = (1.6 * invZ).clamp(1.0, 8.0);
          final hSize = (10.5 * invZ).clamp(6.0, 34.0);
          final rotStem = (28.0 * invZ).clamp(16.0, 64.0);
          final rotRad = (5.5 * invZ).clamp(4.0, 18.0);

          if (perspectiveEditMode &&
              l.perspectiveCorners != null &&
              l.perspectiveCorners!.length == 4) {
            final pPts = l.perspectiveCorners!;
            final quadPath = Path()
              ..moveTo(pPts[0].dx, pPts[0].dy)
              ..lineTo(pPts[1].dx, pPts[1].dy)
              ..lineTo(pPts[2].dx, pPts[2].dy)
              ..lineTo(pPts[3].dx, pPts[3].dy)
              ..close();
            canvas.drawPath(
              quadPath,
              Paint()
                ..color = const Color(0xFFF59E0B)
                ..style = PaintingStyle.stroke
                ..strokeWidth = strokeW * 1.25,
            );
            for (final pt in pPts) {
              final hr = Rect.fromCenter(
                  center: pt, width: hSize * 1.15, height: hSize * 1.15);
              canvas.drawRect(hr, Paint()..color = const Color(0xFFFACC15));
              canvas.drawRect(
                hr,
                Paint()
                  ..color = Colors.black
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = strokeW,
              );
            }
            canvas.restore();
            break;
          }

          canvas.drawRect(
            box,
            Paint()
              ..color = const Color(0xFF22D3EE)
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeW,
          );

          // Top Rotation Handle Stem + Circle
          final rotCenter = Offset(0, box.top - rotStem);
          canvas.drawLine(
            Offset(0, box.top),
            rotCenter,
            Paint()
              ..color = const Color(0xFF22D3EE)
              ..strokeWidth = strokeW,
          );
          final handleFill = Paint()..color = Colors.white;
          final handleStroke = Paint()
            ..color = const Color(0xFF06B6D4)
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeW;

          canvas.drawCircle(rotCenter, rotRad, handleFill);
          canvas.drawCircle(rotCenter, rotRad, handleStroke);

          // 8 Draggable Resize Handles (4 Corners + 4 Edge Midpoints)
          for (final pt in [
            box.topLeft,
            box.topRight,
            box.bottomLeft,
            box.bottomRight,
            box.topCenter,
            box.bottomCenter,
            box.centerLeft,
            box.centerRight,
          ]) {
            final hr = Rect.fromCenter(center: pt, width: hSize, height: hSize);
            canvas.drawRect(hr, handleFill);
            canvas.drawRect(hr, handleStroke);
          }
          canvas.restore();
          break;
        }
      }
    }

    // 7B. Magic Wand Live Pixel Selection Overlay
    if (wandOverlayImage != null) {
      canvas.drawImageRect(
        wandOverlayImage!,
        Rect.fromLTWH(0, 0, wandOverlayImage!.width.toDouble(),
            wandOverlayImage!.height.toDouble()),
        docRect,
        Paint()..filterQuality = FilterQuality.low,
      );
    }

    // 7C. Clone Stamp Source Crosshair Marker & Live Retouch Preview Stroke
    if (cloneSourceDocPt != null) {
      final invZ = (1.0 / math.max(0.10, viewZoom));
      final r = (12.0 * invZ).clamp(7.0, 32.0);
      final cp = Paint()
        ..color = const Color(0xFF22D3EE)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (1.8 * invZ).clamp(1.2, 5.0);
      canvas.drawCircle(cloneSourceDocPt!, r, cp);
      canvas.drawLine(
        cloneSourceDocPt! - Offset(r * 1.4, 0),
        cloneSourceDocPt! + Offset(r * 1.4, 0),
        cp,
      );
      canvas.drawLine(
        cloneSourceDocPt! - Offset(0, r * 1.4),
        cloneSourceDocPt! + Offset(0, r * 1.4),
        cp,
      );
    }
    if (retouchLivePoints.isNotEmpty) {
      final rp = Paint()
        ..color = const Color(0x66EF4444)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = (retouchBrushRadius * 2.0).clamp(4.0, 400.0);
      if (retouchLivePoints.length == 1) {
        canvas.drawCircle(
            retouchLivePoints.first, retouchBrushRadius, Paint()..color = const Color(0x66EF4444));
      } else {
        final path = Path()
          ..moveTo(retouchLivePoints.first.dx, retouchLivePoints.first.dy);
        for (int k = 1; k < retouchLivePoints.length; k++) {
          path.lineTo(retouchLivePoints[k].dx, retouchLivePoints[k].dy);
        }
        canvas.drawPath(path, rp);
      }
    }

    // 7D. Photoshop Smart Magenta Snap Lines (active while dragging layers!)
    if (smartSnapX.isNotEmpty || smartSnapY.isNotEmpty) {
      final sp = Paint()
        ..color = const Color(0xFFFF2D95)
        ..strokeWidth = (1.4 / math.max(0.10, viewZoom)).clamp(1.0, 4.0);
      for (final gx in smartSnapX) {
        canvas.drawLine(Offset(gx, 0), Offset(gx, docRect.height), sp);
      }
      for (final gy in smartSnapY) {
        canvas.drawLine(Offset(0, gy), Offset(docRect.width, gy), sp);
      }
    }


    // 7E. Freehand Lasso Selection Polygon Overlay (L)
    if (lassoPoints.length >= 2) {
      final invZ = 1.0 / math.max(0.10, viewZoom);
      final lPath = Path()
        ..moveTo(lassoPoints.first.dx, lassoPoints.first.dy);
      for (int i = 1; i < lassoPoints.length; i++) {
        lPath.lineTo(lassoPoints[i].dx, lassoPoints[i].dy);
      }
      if (lassoClosed) lPath.close();
      if (lassoClosed) {
        canvas.drawPath(
          lPath,
          Paint()
            ..color = const Color(0xFF3B82F6).withAlpha(46)
            ..style = PaintingStyle.fill,
        );
      }
      canvas.drawPath(
        lPath,
        Paint()
          ..color = Colors.black.withAlpha(180)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (2.6 * invZ).clamp(1.2, 6.0),
      );
      canvas.drawPath(
        lPath,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.4 * invZ).clamp(0.8, 4.0),
      );
    }

    // 7F. Ruler / Measure & Straighten Tool Line + Live HUD Pill (Shift+I)
    if (measureStartDoc != null && measureEndDoc != null) {
      final invZ = 1.0 / math.max(0.10, viewZoom);
      final a = measureStartDoc!;
      final b = measureEndDoc!;
      final d = b - a;
      final dist = d.distance;
      final ang = math.atan2(d.dy, d.dx) * 180.0 / math.pi;

      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = Colors.black.withAlpha(190)
          ..strokeWidth = (3.2 * invZ).clamp(1.5, 8.0),
      );
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = const Color(0xFF22D3EE)
          ..strokeWidth = (1.6 * invZ).clamp(1.0, 4.5),
      );
      final endR = (5.0 * invZ).clamp(3.0, 14.0);
      for (final pEnd in [a, b]) {
        canvas.drawCircle(pEnd, endR, Paint()..color = const Color(0xFF22D3EE));
        canvas.drawCircle(
          pEnd,
          endR,
          Paint()
            ..color = Colors.black
            ..style = PaintingStyle.stroke
            ..strokeWidth = (1.4 * invZ).clamp(0.8, 3.0),
        );
      }
      if (dist > 8) {
        final mid = Offset((a.dx + b.dx) * 0.5, (a.dy + b.dy) * 0.5);
        final tp = TextPainter(
          text: TextSpan(
            text: ' ${dist.toStringAsFixed(0)} px  •  ${ang.toStringAsFixed(1)}° ',
            style: TextStyle(
              fontSize: (11.5 * invZ).clamp(8.0, 32.0),
              fontFamily: 'Consolas',
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final bgR = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: mid - Offset(0, 18 * invZ),
            width: tp.width + 10 * invZ,
            height: tp.height + 6 * invZ,
          ),
          Radius.circular(5 * invZ),
        );
        canvas.drawRRect(bgR, Paint()..color = Colors.black.withAlpha(215));
        tp.paint(
          canvas,
          Offset(bgR.left + 5 * invZ, bgR.top + 3 * invZ),
        );
      }
    }

    // 8. Marquee Selection Overlay
    if (selectionRect != null && wandOverlayImage == null) {
      final p1 = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;
      final p2 = Paint()
        ..color = const Color(0xFF06B6D4).withAlpha(40)
        ..style = PaintingStyle.fill;
      if (marqueeIsEllipse) {
        canvas.drawOval(selectionRect!, p2);
        canvas.drawOval(selectionRect!, p1);
      } else {
        canvas.drawRect(selectionRect!, p2);
        canvas.drawRect(selectionRect!, p1);
      }
    }

    // 8B. Photoshop Guides (Zoom-Invariant Crisp Cyan Horizontal & Vertical Guide Lines)
    if (showGuides && (hGuides.isNotEmpty || vGuides.isNotEmpty)) {
      final invZ = 1.0 / math.max(0.10, viewZoom);
      final guideShadow = Paint()
        ..color = Colors.black.withAlpha(125)
        ..strokeWidth = (2.6 * invZ).clamp(1.2, 8.0);
      final guideLine = Paint()
        ..color = const Color(0xFF00E5FF)
        ..strokeWidth = (1.3 * invZ).clamp(0.8, 5.0);
      for (final gy in hGuides) {
        canvas.drawLine(Offset(0, gy), Offset(docRect.width, gy), guideShadow);
        canvas.drawLine(Offset(0, gy), Offset(docRect.width, gy), guideLine);
      }
      for (final gx in vGuides) {
        canvas.drawLine(Offset(gx, 0), Offset(gx, docRect.height), guideShadow);
        canvas.drawLine(Offset(gx, 0), Offset(gx, docRect.height), guideLine);
      }
    }

    // 9. Pen & Curvature Tool Live Smooth Bezier Path, Handles, & Close-Shape Indicator
    if (penNodes.isNotEmpty) {
      final mainPath =
          PsPenPathHelper.buildUiPath(penNodes, closed: penPathClosed);

      if (penPathClosed && penNodes.length >= 3) {
        canvas.drawPath(
          mainPath,
          Paint()
            ..color = const Color(0xFF22D3EE).withAlpha(42)
            ..style = PaintingStyle.fill,
        );
      }

      // Rubber-band preview line to cursor when path is still open
      final curPenHover = getPenHoverPt();
      if (!penPathClosed && curPenHover != null) {
        final targetPt =
            penHoverClosesPath ? penNodes.first.pos : curPenHover;
        final lastNode = penNodes.last;
        final previewPath = Path()
          ..moveTo(lastNode.pos.dx, lastNode.pos.dy);
        if (lastNode.handleOut != null) {
          final c1 = lastNode.pos + lastNode.handleOut!;
          previewPath.quadraticBezierTo(c1.dx, c1.dy, targetPt.dx, targetPt.dy);
        } else {
          previewPath.lineTo(targetPt.dx, targetPt.dy);
        }
        canvas.drawPath(
          previewPath,
          Paint()
            ..color = penHoverClosesPath
                ? const Color(0xFF4ADE80)
                : const Color(0xFF67E8F9).withAlpha(190)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6,
        );
      }

      // Main Path Stroke (High-Contrast Double Stroke)
      canvas.drawPath(
        mainPath,
        Paint()
          ..color = Colors.black.withAlpha(170)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5.0,
      );
      canvas.drawPath(
        mainPath,
        Paint()
          ..color = penPathClosed
              ? const Color(0xFF34D399)
              : const Color(0xFF38BDF8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.8,
      );

      // Draw explicit Bezier Handles for nodes
      final handleLineP = Paint()
        ..color = const Color(0xFF38BDF8)
        ..strokeWidth = 1.8;
      for (int k = 0; k < penNodes.length; k++) {
        final node = penNodes[k];
        if (node.handleIn != null) {
          final hi = node.pos + node.handleIn!;
          canvas.drawLine(node.pos, hi, handleLineP);
          canvas.drawCircle(hi, 5.5, Paint()..color = const Color(0xFF38BDF8));
        }
        if (node.handleOut != null) {
          final ho = node.pos + node.handleOut!;
          canvas.drawLine(node.pos, ho, handleLineP);
          canvas.drawCircle(ho, 5.5, Paint()..color = const Color(0xFF38BDF8));
        }
      }

      // Draw Anchor Nodes (Circle = Smooth Curve, Square = Sharp Corner, Glowing Green = Start Close Target!)
      for (int k = 0; k < penNodes.length; k++) {
        final node = penNodes[k];
        final isStart = k == 0;
        final isSel = k == penSelectedNodeIdx;
        final r = isStart ? (penHoverClosesPath ? 13.0 : 10.0) : 7.5;
        final fillCol = isStart
            ? const Color(0xFF4ADE80)
            : (isSel ? const Color(0xFF38BDF8) : Colors.white);

        if (isStart && penHoverClosesPath) {
          canvas.drawCircle(
            node.pos,
            r + 7,
            Paint()
              ..color = const Color(0xFF4ADE80).withAlpha(90)
              ..style = PaintingStyle.fill,
          );
        }

        if (node.isSmooth || isStart) {
          canvas.drawCircle(node.pos, r, Paint()..color = fillCol);
          canvas.drawCircle(
            node.pos,
            r,
            Paint()
              ..color = Colors.black
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.2,
          );
        } else {
          final sq = Rect.fromCenter(center: node.pos, width: r * 2, height: r * 2);
          canvas.drawRect(sq, Paint()..color = fillCol);
          canvas.drawRect(
            sq,
            Paint()
              ..color = Colors.black
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.2,
          );
        }
      }
    }

    // 10. Live 4-Side Crop Shade Overlay
    if (showCropOverlay) {
      final keepRect = Rect.fromLTRB(
        docRect.width * cropLeft,
        docRect.height * cropTop,
        docRect.width * (1.0 - cropRight),
        docRect.height * (1.0 - cropBottom),
      );
      final shade = Paint()..color = Colors.black.withAlpha(155);
      canvas.drawRect(
          Rect.fromLTRB(0, 0, docRect.width, keepRect.top), shade);
      canvas.drawRect(
          Rect.fromLTRB(0, keepRect.bottom, docRect.width, docRect.height),
          shade);
      canvas.drawRect(
          Rect.fromLTRB(0, keepRect.top, keepRect.left, keepRect.bottom),
          shade);
      canvas.drawRect(
          Rect.fromLTRB(
              keepRect.right, keepRect.top, docRect.width, keepRect.bottom),
          shade);
      canvas.drawRect(
        keepRect,
        Paint()
          ..color = const Color(0xFF22D3EE)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PsDocumentPainter oldDelegate) => true;
}


// =============================================================================
// DYNAMIC PHOTOSHOP-STYLE CUSTOM TOOL CURSOR PAINTER
// =============================================================================
class _PsToolCursorPainter extends CustomPainter {
  final ValueNotifier<Offset?> cursorNotifier;
  final PsTool tool;
  final double brushRadiusPx;
  final double brushHardness;
  final Color activeColor;
  final Color secondaryColor;
  final bool editingMask;
  final bool maskBrushReveal;
  final bool marqueeIsEllipse;
  final String shapeKind;
  final bool zoomOutMode;
  final bool penCloseHover;

  _PsToolCursorPainter({
    required this.cursorNotifier,
    required this.tool,
    required this.brushRadiusPx,
    required this.brushHardness,
    required this.activeColor,
    required this.secondaryColor,
    required this.editingMask,
    required this.maskBrushReveal,
    required this.marqueeIsEllipse,
    required this.shapeKind,
    required this.zoomOutMode,
    this.penCloseHover = false,
  }) : super(repaint: cursorNotifier);

  void _drawCrosshair(Canvas canvas, Offset c, {double arm = 9.0, double gap = 3.0}) {
    final outer = Paint()
      ..color = Colors.black.withAlpha(220)
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;
    final inner = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;

    for (final p in [outer, inner]) {
      canvas.drawLine(Offset(c.dx - arm, c.dy), Offset(c.dx - gap, c.dy), p);
      canvas.drawLine(Offset(c.dx + gap, c.dy), Offset(c.dx + arm, c.dy), p);
      canvas.drawLine(Offset(c.dx, c.dy - arm), Offset(c.dx, c.dy - gap), p);
      canvas.drawLine(Offset(c.dx, c.dy + gap), Offset(c.dx, c.dy + arm), p);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = cursorNotifier.value;
    if (c == null) return;
    if (tool != PsTool.brush &&
        tool != PsTool.eraser &&
        tool != PsTool.cloneStamp &&
        tool != PsTool.spotHealing) {
      return;
    }

    // Ultra-fast 2-call GPU brush radius ring (OS hardware crosshair stays 0ms instant in center!)
    canvas.drawCircle(
      c,
      brushRadiusPx,
      Paint()
        ..color = Colors.black.withAlpha(190)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
    canvas.drawCircle(
      c,
      brushRadiusPx,
      Paint()
        ..color = tool == PsTool.eraser
            ? const Color(0xFFFCA5A5)
            : tool == PsTool.spotHealing
                ? const Color(0xFFFDA4AF)
                : tool == PsTool.cloneStamp
                    ? const Color(0xFF67E8F9)
            : (editingMask
                ? (maskBrushReveal
                    ? const Color(0xFF4ADE80)
                    : const Color(0xFFFBBF24))
                : Colors.white)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15,
    );
    if (tool == PsTool.brush && brushHardness < 0.96 && brushRadiusPx > 10.0) {
      final coreR =
          (brushRadiusPx * brushHardness).clamp(2.5, brushRadiusPx - 2.0);
      canvas.drawCircle(
        c,
        coreR,
        Paint()
          ..color = Colors.white.withAlpha(95)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PsToolCursorPainter old) =>
      old.tool != tool ||
      old.brushRadiusPx != brushRadiusPx ||
      old.brushHardness != brushHardness ||
      old.activeColor != activeColor ||
      old.secondaryColor != secondaryColor ||
      old.editingMask != editingMask ||
      old.maskBrushReveal != maskBrushReveal ||
      old.marqueeIsEllipse != marqueeIsEllipse ||
      old.shapeKind != shapeKind ||
      old.zoomOutMode != zoomOutMode ||
      old.penCloseHover != penCloseHover;
}


// =============================================================================
// PHOTOSHOP-STYLE HORIZONTAL & VERTICAL PIXEL RULER PAINTER
// =============================================================================
class _PsRulerPainter extends CustomPainter {
  final bool isHorizontal;
  final int docSize;
  final double viewportSpan;
  final double zoom;
  final double panOffset;
  final bool compactBottom;

  const _PsRulerPainter({
    required this.isHorizontal,
    required this.docSize,
    required this.viewportSpan,
    required this.zoom,
    required this.panOffset,
    this.compactBottom = false,
  });

  double _chooseStep(double z) {
    final raw = 75.0 / math.max(0.05, z);
    const steps = [10.0, 25.0, 50.0, 100.0, 200.0, 250.0, 500.0, 1000.0];
    for (final s in steps) {
      if (s >= raw) return s;
    }
    return 1000.0;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final majorStep = _chooseStep(zoom);
    final minorStep = majorStep / 5.0;

    // Document origin in viewport coordinates:
    final span = isHorizontal ? size.width : size.height;
    final effSpan = viewportSpan > 10 ? viewportSpan : span;
    final origin = (effSpan / 2.0) + panOffset - (docSize * zoom / 2.0);
    final docEnd = origin + docSize * zoom;

    // Highlight active document span (0 .. docSize) like Adobe Photoshop!
    final activeBg = Paint()..color = const Color(0xFF262F42);
    if (isHorizontal) {
      canvas.drawRect(
        Rect.fromLTRB(
          origin.clamp(0.0, size.width),
          0,
          docEnd.clamp(0.0, size.width),
          size.height,
        ),
        activeBg,
      );
    } else {
      canvas.drawRect(
        Rect.fromLTRB(
          0,
          origin.clamp(0.0, size.height),
          size.width,
          docEnd.clamp(0.0, size.height),
        ),
        activeBg,
      );
    }

    final tickMajorP = Paint()
      ..color = Colors.white70
      ..strokeWidth = 1.0;
    final tickMidP = Paint()
      ..color = Colors.white38
      ..strokeWidth = 0.9;
    final tickMinorP = Paint()
      ..color = Colors.white24
      ..strokeWidth = 0.75;

    final minDoc = ((-origin) / zoom / majorStep).floor() * majorStep;
    final maxDoc = ((span - origin) / zoom / majorStep).ceil() * majorStep;

    for (double d = minDoc; d <= maxDoc; d += minorStep) {
      final pos = origin + d * zoom;
      if (pos < -2 || pos > span + 2) continue;
      final isMajor = ((d / majorStep).round() * majorStep - d).abs() < 0.01;
      final isHalf = !isMajor &&
          (((d / (majorStep * 0.5)).round() * (majorStep * 0.5) - d).abs() <
              0.01);
      final pTick = isMajor ? tickMajorP : (isHalf ? tickMidP : tickMinorP);

      if (isHorizontal) {
        if (compactBottom) {
          canvas.drawLine(
            Offset(pos, 0),
            Offset(pos, isMajor ? 5.5 : (isHalf ? 3.5 : 2.0)),
            pTick,
          );
        } else {
          final h = size.height;
          canvas.drawLine(
            Offset(pos, isMajor ? 1.5 : (isHalf ? h - 5.0 : h - 3.0)),
            Offset(pos, h),
            pTick,
          );
          if (isMajor) {
            final tp = TextPainter(
              text: TextSpan(
                text: '${d.round()}',
                style: const TextStyle(
                  fontSize: 5.8,
                  fontFamily: 'Consolas',
                  color: Colors.white54,
                ),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            tp.paint(canvas, Offset(pos + 1.5, 0.2));
          }
        }
      } else {
        final w = size.width;
        canvas.drawLine(
          Offset(isMajor ? 1.5 : (isHalf ? w - 5.0 : w - 3.0), pos),
          Offset(w, pos),
          pTick,
        );
        if (isMajor) {
          final tp = TextPainter(
            text: TextSpan(
              text: '${d.round()}',
              style: const TextStyle(
                fontSize: 5.6,
                fontFamily: 'Consolas',
                color: Colors.white54,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          canvas.save();
          canvas.translate(0.5, pos + tp.width + 1.5);
          canvas.rotate(-math.pi / 2);
          tp.paint(canvas, Offset.zero);
          canvas.restore();
        }
      }
    }

  }

  @override
  bool shouldRepaint(covariant _PsRulerPainter old) =>
      old.docSize != docSize ||
      old.viewportSpan != viewportSpan ||
      old.zoom != zoom ||
      old.panOffset != panOffset ||
      old.compactBottom != compactBottom;
}

/// Ultra-lightweight single-line ruler mouse position tracker (<0.01ms per move, zero TextPainter!)
class _PsRulerTrackerPainter extends CustomPainter {
  final bool isHorizontal;
  final ValueNotifier<Offset?> cursorNotifier;

  _PsRulerTrackerPainter({
    required this.isHorizontal,
    required this.cursorNotifier,
  }) : super(repaint: cursorNotifier);

  @override
  void paint(Canvas canvas, Size size) {
    final raw = cursorNotifier.value;
    if (raw == null) return;
    final pos = isHorizontal ? raw.dx : raw.dy;
    final span = isHorizontal ? size.width : size.height;
    if (pos < 0 || pos > span) return;
    final cp = Paint()
      ..color = const Color(0xFF3B82F6)
      ..strokeWidth = 1.5;
    if (isHorizontal) {
      canvas.drawLine(Offset(pos, 0), Offset(pos, size.height), cp);
    } else {
      canvas.drawLine(Offset(0, pos), Offset(size.width, pos), cp);
    }
  }

  @override
  bool shouldRepaint(covariant _PsRulerTrackerPainter old) =>
      old.isHorizontal != isHorizontal;
}


// =============================================================================
// LEFT-SIDE CLIPPER FOR DRAGGABLE BEFORE / AFTER SPLIT SLIDER
// =============================================================================
class _LeftSplitClipper extends CustomClipper<Rect> {
  final double splitX;
  const _LeftSplitClipper(this.splitX);

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, splitX.clamp(0.0, size.width), size.height);

  @override
  bool shouldReclip(covariant _LeftSplitClipper oldClipper) =>
      oldClipper.splitX != splitX;
}
