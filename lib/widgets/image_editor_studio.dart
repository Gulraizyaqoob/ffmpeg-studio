import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import '../services/ai_tools_service.dart';
import '../services/ffmpeg_service.dart';
import 'color_picker_dialog.dart';

/// Active Photoshop-style tool inside ImageEditorStudio
enum PsTool {
  move,       // V - Select, move, scale, rotate layers
  marquee,    // M - Rectangular / Elliptical selection
  brush,      // B - Paint brush OR Mask brush (Black=Hide, White=Reveal)
  eraser,     // E - Paint eraser OR Non-destructive Mask hide brush
  pen,        // P - Classic Pen Tool (click = corner, drag = Bezier handles, click start = close)
  curvature,  // Shift+P - Curvature Pen Tool (auto smooth curves + drag any segment to bend!)
  shape,      // U - Rectangle, Rounded Rect, Circle, Line, Arrow, Star
  gradient,   // G - Drag-to-draw Linear or Radial Gradient layer
  text,       // T - Click to add / edit Typography layers (EN + Urdu RTL)
  crop,       // C - 4-side Crop + Aspect Locks
  hand,       // H - Pan zoomed canvas
  eyedropper, // I - Sample exact pixel color from canvas
  zoom,       // Z - Click = Zoom In, Shift+Click = Zoom Out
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

/// Single vector/freehand stroke used for Paint Layers AND Non-Destructive Layer Masks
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
  /// 'image' | 'paint' | 'shape' | 'text' | 'gradient'
  String type;
  bool visible;
  bool locked;
  double opacity;
  String blendModeId;
  bool clippedToBelow;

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
  bool maskInverted; // false = White (Reveal All), true = Black (Hide All)
  List<PsStroke> maskStrokes;
  double maskFeather; // Global mask softness
  double edgeSmooth;  // Edge smoothing / refinement
  double spillClean;  // Color spill suppression (green/cyan halo cleanup)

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
  double lineHeight;       // Line spacing / Leading multiplier (0.70..3.00)
  double letterSpacing;    // Character spacing / Tracking (-10..40 px)
  double wordSpacing;      // Extra word spacing (-10..40 px)
  bool isRtl;
  TextAlign textAlign;
  Color textColor;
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

  PsLayer({
    required this.id,
    required this.name,
    required this.type,
    this.visible = true,
    this.locked = false,
    this.opacity = 1.0,
    this.blendModeId = 'normal',
    this.clippedToBelow = false,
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
    this.textAlign = TextAlign.center,
    this.textColor = const Color(0xFFFFFFFF),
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
  })  : paintStrokes = paintStrokes ?? [],
        maskStrokes = maskStrokes ?? [],
        customPolygonPts = customPolygonPts ?? [];

  PsLayer copy() => PsLayer(
        id: id,
        name: name,
        type: type,
        visible: visible,
        locked: locked,
        opacity: opacity,
        blendModeId: blendModeId,
        clippedToBelow: clippedToBelow,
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
        textAlign: textAlign,
        textColor: textColor,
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
  final int docWidth;
  final int docHeight;
  final List<PsLayer> layers;
  final String? selectedLayerId;
  final bool editingMask;
  final String canvasBgMode;
  final Color canvasBgColor1;
  final Color canvasBgColor2;
  final double brightness;
  final double contrast;
  final double saturation;
  final double warmth;
  final double highlights;
  final double shadows;
  final double vignette;
  final double sharpen;
  final String? selectedLutId;
  final double lutIntensity;

  _PsHistorySnapshot({
    required this.docWidth,
    required this.docHeight,
    required this.layers,
    required this.selectedLayerId,
    required this.editingMask,
    required this.canvasBgMode,
    required this.canvasBgColor1,
    required this.canvasBgColor2,
    required this.brightness,
    required this.contrast,
    required this.saturation,
    required this.warmth,
    required this.highlights,
    required this.shadows,
    required this.vignette,
    required this.sharpen,
    required this.selectedLutId,
    required this.lutIntensity,
  });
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
  bool _editingMask = false; // TRUE = Brush/Eraser paints the Layer Mask (Black=Hide, White=Reveal)!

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
  bool _isDirectBrushing = false;
  bool _activeStrokeTargetsMask = false;
  String? _activeStrokeTargetLayerId;

  // High-FPS Repaint Notifiers (Zero full-tree rebuilds while moving mouse or rubbing brush!)
  final ValueNotifier<Offset?> _cursorPosNotifier = ValueNotifier<Offset?>(null);
  final ValueNotifier<int> _canvasTickNotifier = ValueNotifier<int>(0);
  final TextEditingController _brushSizeCtrl = TextEditingController(text: '60');
  final FocusNode _brushSizeFocusNode = FocusNode(debugLabel: 'BrushSizeInput');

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

  // Rulers & Guides State (Photoshop Style: Ctrl+R, Ctrl+;, Drag from Rulers, Snap!)
  bool _showRulers = true;
  bool _showGuides = true;
  bool _lockGuides = false;
  bool _snapToGuides = true;
  final List<double> _hGuides = [];
  final List<double> _vGuides = [];
  ({bool isHorizontal, int index})? _draggingGuide;
  static const double _rulerThickness = 22.0;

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

  // Right Panel Sub-Tab: 0 = Tool / Canvas, 1 = Cutout & FX, 2 = Color & LUT, 3 = Batch
  int _rightPanelTab = 0;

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

  @override
  void initState() {
    super.initState();
    if (widget.initialImagePath != null &&
        File(widget.initialImagePath!).existsSync()) {
      _lastAutoLoadedInitialPath = widget.initialImagePath;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _importImageFileAsLayer(widget.initialImagePath!, matchCanvasIfEmpty: true);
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
    _textEditCtrl.dispose();
    _customWCtrl.dispose();
    _customHCtrl.dispose();
    _wmStampCtrl.dispose();
    _studioFocusNode.dispose();
    _textEditFocusNode.dispose();
    _customWFocusNode.dispose();
    _customHFocusNode.dispose();
    _wmStampFocusNode.dispose();
    _batchWmFocusNode.dispose();
    _brushSizeCtrl.dispose();
    _brushSizeFocusNode.dispose();
    _cursorPosNotifier.dispose();
    _canvasTickNotifier.dispose();
    _rightPropsScrollCtrl.dispose();
    super.dispose();
  }

  // ===========================================================================
  // HISTORY (UNDO / REDO)
  // ===========================================================================
  _PsHistorySnapshot _captureHistory() => _PsHistorySnapshot(
        docWidth: _docWidth,
        docHeight: _docHeight,
        layers: _layers.map((l) => l.copy()).toList(),
        selectedLayerId: _selectedLayerId,
        editingMask: _editingMask,
        canvasBgMode: _canvasBgMode,
        canvasBgColor1: _canvasBgColor1,
        canvasBgColor2: _canvasBgColor2,
        brightness: _brightness,
        contrast: _contrast,
        saturation: _saturation,
        warmth: _warmth,
        highlights: _highlights,
        shadows: _shadows,
        vignette: _vignette,
        sharpen: _sharpen,
        selectedLutId: _selectedLutId,
        lutIntensity: _lutIntensity,
      );

  void _pushUndo() {
    _undoStack.add(_captureHistory());
    if (_undoStack.length > 40) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _restoreHistory(_PsHistorySnapshot snap) {
    setState(() {
      _docWidth = snap.docWidth;
      _docHeight = snap.docHeight;
      _customWCtrl.text = '$_docWidth';
      _customHCtrl.text = '$_docHeight';
      _layers
        ..clear()
        ..addAll(snap.layers.map((l) => l.copy()));
      _selectedLayerId = snap.selectedLayerId;
      _editingMask = snap.editingMask;
      _canvasBgMode = snap.canvasBgMode;
      _canvasBgColor1 = snap.canvasBgColor1;
      _canvasBgColor2 = snap.canvasBgColor2;
      _brightness = snap.brightness;
      _contrast = snap.contrast;
      _saturation = snap.saturation;
      _warmth = snap.warmth;
      _highlights = snap.highlights;
      _shadows = snap.shadows;
      _vignette = snap.vignette;
      _sharpen = snap.sharpen;
      _selectedLutId = snap.selectedLutId;
      _lutIntensity = snap.lutIntensity;
      final sel = _selectedLayer;
      if (sel != null && sel.type == 'text') {
        _textEditCtrl.text = sel.text;
      }
    });
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_captureHistory());
    _restoreHistory(_undoStack.removeLast());
    _setStatus('Undo (${_undoStack.length} left)');
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_captureHistory());
    _restoreHistory(_redoStack.removeLast());
    _setStatus('Redo (${_redoStack.length} left)');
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
      _selectedLayerId = layer.id;
      _editingMask = false;
      _statusText = 'Added Image Layer: ${p.basename(path)} (${img.width}×${img.height})';
    });
  }

  void _addEmptyPaintLayer() {
    _pushUndo();
    final layer = PsLayer(
      id: 'paint_${DateTime.now().microsecondsSinceEpoch}',
      name: 'Paint Layer ${_layers.where((l) => l.type == 'paint').length + 1}',
      type: 'paint',
      x: _docWidth / 2.0,
      y: _docHeight / 2.0,
      width: _docWidth.toDouble(),
      height: _docHeight.toDouble(),
    );
    setState(() {
      _layers.add(layer);
      _selectedLayerId = layer.id;
      _editingMask = false;
      _activeTool = PsTool.brush;
      _statusText = 'Added Paint Layer — draw freely on canvas!';
    });
  }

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
      _selectedLayerId = layer.id;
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
      if (hideFlyout) _showPenFlyout = false;
      _rightPanelTab = 0;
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
                        selectedColor: const Color(0xFF10B981),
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
        sel.strokeWidth = 5.0;
        sel.dropShadowEnabled = true;
        sel.dropShadowBlur = 20;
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

  void _addTextLayerAt(Offset docPos, {String? initialText}) {
    _pushUndo();
    final txt = initialText ?? 'NEW TEXT';
    final isRtl = _defaultTextRtl || RegExp(r'[\u0600-\u06FF]').hasMatch(txt);
    final layer = PsLayer(
      id: 'txt_${DateTime.now().microsecondsSinceEpoch}',
      name: txt.length > 20 ? '${txt.substring(0, 19)}…' : txt,
      type: 'text',
      x: docPos.dx.clamp(60.0, _docWidth - 60.0),
      y: docPos.dy.clamp(60.0, _docHeight - 60.0),
      width: (_docWidth * 0.65).clamp(240.0, _docWidth.toDouble()),
      height: 160.0,
      text: txt,
      fontSize: _defaultFontSize.clamp(24.0, 260.0),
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
      _selectedLayerId = layer.id;
      _editingMask = false;
      _rightPanelTab = 0;
      _statusText = 'Typing Text Layer — type directly now (Press Esc when done)';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        if (_rightPropsScrollCtrl.hasClients) _rightPropsScrollCtrl.jumpTo(0);
        _textEditFocusNode.requestFocus();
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
      _selectedLayerId = layer.id;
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
        _selectedLayerId = layer.id;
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
        _selectedLayerId = layer.id;
        _editingMask = false;
        _statusText = 'Added Text Watermark Stamp!';
      });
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
      _selectedLayerId = layer.id;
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
        _pushUndo();
        setState(() {
          layer.imagePath = outPath;
          layer.decodedImage = newImg;
          layer.hasMask = true; // Auto-attach editable Photoshop Layer Mask for instant brush touch-up!
          _showCheckerboard = true;
          _statusText =
              'Background Removed! Use Brush (B) in Mask Mode (Black=Hide, White=Reveal) to refine edges!';
        });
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
    _pushUndo();
    setState(() {
      _selectedLayerId = layer.id;
      layer.hasMask = true;
      layer.maskInverted = inverted;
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
      _selectedLayerId = layer.id;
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
      _selectedLayerId = layer.id;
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
                        selectedColor: const Color(0xFF06B6D4),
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
                        selectedColor: const Color(0xFF06B6D4),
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
    if (!_snapToGuides || !_showGuides) return Offset(targetX, targetY);
    final thresh = (12.0 / _zoom).clamp(4.0, 30.0);
    final halfW = (layer.width * layer.scale).abs() * 0.5;
    final halfH = (layer.height * layer.scale).abs() * 0.5;

    double sx = targetX;
    for (final gx in [..._vGuides, _docWidth / 2.0]) {
      if ((targetX - gx).abs() < thresh) {
        sx = gx;
        break;
      } else if (((targetX - halfW) - gx).abs() < thresh) {
        sx = gx + halfW;
        break;
      } else if (((targetX + halfW) - gx).abs() < thresh) {
        sx = gx - halfW;
        break;
      }
    }

    double sy = targetY;
    for (final gy in [..._hGuides, _docHeight / 2.0]) {
      if ((targetY - gy).abs() < thresh) {
        sy = gy;
        break;
      } else if (((targetY - halfH) - gy).abs() < thresh) {
        sy = gy + halfH;
        break;
      } else if (((targetY + halfH) - gy).abs() < thresh) {
        sy = gy - halfH;
        break;
      }
    }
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
      _pushUndo();
      setState(() {
        _brightness = res.brightness;
        _contrast = res.contrast;
        _saturation = res.saturation;
        _warmth = res.warmth;
        _sharpen = res.sharpen;
        _statusText = 'Auto Enhanced! ${res.summary}';
      });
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
      _pushUndo();
      setState(() {
        _selectedLutId = lutId;
        _customLutPath = lutPath;
        _activeLutMatrix = mat;
        _statusText = 'Applied LUT: $lutName';
      });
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
      layers: _layers,
      getActiveStroke: () => null,
      getActiveStrokeLayerId: () => null,
      getActiveStrokeOnMask: () => false,
      showMaskOverlay: false,
      canvasBgMode: _canvasBgMode,
      canvasBgColor1: _canvasBgColor1,
      canvasBgColor2: _canvasBgColor2,
      canvasBgBlur: _canvasBgBlur,
      showCheckerboard: false, // NEVER bake checkerboard into exported image!
      colorMatrix: _buildGlobalColorMatrix(),
      vignette: _showBeforeOriginal ? 0.0 : _vignette,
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

  Future<String?> _exportDocument({
    required bool sendToTimeline,
    bool saveAsDialog = false,
  }) async {
    if (_isBusy) return null;
    if (_layers.isEmpty && _canvasBgMode == 'transparent') {
      _setStatus('Canvas is empty — import an image or add a layer first.');
      return null;
    }

    final fmt = sendToTimeline ? 'png' : _exportFormat;
    String outPath;
    if (saveAsDialog) {
      final chosen = await FilePicker.platform.saveFile(
        dialogTitle: 'Export Image Copy (${fmt.toUpperCase()})',
        fileName: 'studio_image_${DateTime.now().millisecondsSinceEpoch % 100000}.$fmt',
        type: FileType.custom,
        allowedExtensions: [fmt],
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
      _statusText = 'Rendering full-resolution ${_docWidth}×$_docHeight (${fmt.toUpperCase()})...';
    });

    try {
      final pngBytes = await _renderDocumentToPngBytes();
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
        if (_sharpen > 0.02) {
          final amt = (_sharpen * 1.6).toStringAsFixed(2);
          vfParts.add('unsharp=5:5:$amt:5:5:0.0');
        }
        final maxSpill = _layers.fold<double>(
            0.0, (m, l) => l.spillClean > m ? l.spillClean : m);
        if (maxSpill > 0.02) {
          vfParts.add(
              'despill=type=green:mix=${(maxSpill * 0.85).toStringAsFixed(2)}:expand=0');
        }

        final args = <String>['-y', '-i', tmpPng];
        if (vfParts.isNotEmpty) {
          args.addAll(['-vf', vfParts.join(',')]);
        }
        if (fmt == 'jpg') {
          final q = ((100 - _exportQuality) * 0.28 + 2).round().clamp(2, 31);
          args.addAll(['-q:v', '$q']);
        } else if (fmt == 'webp') {
          args.addAll(['-quality', '$_exportQuality']);
        }
        args.add(outPath);

        final res = await Process.run(FFmpegService.ffmpegPath, args);
        try {
          if (File(tmpPng).existsSync()) File(tmpPng).deleteSync();
        } catch (_) {}
        if (res.exitCode != 0 || !File(outPath).existsSync()) {
          // Graceful fallback: save raw PNG bytes
          await File(outPath).writeAsBytes(pngBytes, flush: true);
        }
      }

      widget.onImageExported(outPath);
      if (sendToTimeline) {
        final hasAlpha = _canvasBgMode == 'transparent';
        await widget.onSendToTimeline(outPath, addAsOverlay: hasAlpha);
        _setStatus('Sent "${p.basename(outPath)}" to Video Timeline!');
      } else {
        _setStatus('Saved copy: ${p.basename(outPath)} (${_docWidth}×$_docHeight)');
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

  PsLayer? _hitTestLayer(Offset docPt) {
    for (int i = _layers.length - 1; i >= 0; i--) {
      final l = _layers[i];
      if (!l.visible || l.locked) continue;
      if (l.type == 'paint' || l.type == 'gradient') continue;
      final halfW = (l.width * l.scale).abs() * 0.5 + 12;
      final halfH = (l.height * l.scale).abs() * 0.5 + 12;
      if ((docPt.dx - l.x).abs() <= halfW && (docPt.dy - l.y).abs() <= halfH) {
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
    // If nothing explicitly selected, prefer topmost masked layer, else topmost non-locked layer
    for (final l in _layers.reversed) {
      if (l.hasMask && !l.locked) return l;
    }
    return null;
  }

  void _startDirectBrushStroke(Offset localPos) {
    if (_activeTool != PsTool.brush && _activeTool != PsTool.eraser) return;
    _studioFocusNode.requestFocus();
    if (_showPenFlyout) {
      setState(() => _showPenFlyout = false);
    }

    _hoverCanvasPos = localPos;
    _cursorPosNotifier.value = localPos;
    final docPt = _screenToDoc(localPos);

    PsLayer? target = _resolveMaskOrPaintTarget();
    if (target != null && target.locked) {
      _setStatus('Layer "${target.name}" is locked.');
      return;
    }

    // PHOTOSHOP MASK PAINTING RULE (100% Intuitive!):
    // Whenever a non-paint layer (Image, Text, Shape, Gradient) ALREADY HAS A MASK,
    // OR _editingMask is active, OR Eraser is used on a non-paint layer -> PAINT ITS LAYER MASK!
    final shouldPaintMask = target != null &&
        target.type != 'paint' &&
        (target.hasMask || _editingMask || _activeTool == PsTool.eraser);

    if (shouldPaintMask) {
      _pushUndo();
      final needsUiSync =
          _selectedLayerId != target.id || !_editingMask || !target.hasMask;
      _selectedLayerId = target.id;
      if (!target.hasMask) {
        target.hasMask = true;
        target.maskInverted = false;
      }
      _editingMask = true;

      final isReveal = _activeTool == PsTool.eraser ? false : _maskBrushReveal;
      _activeStrokeTargetsMask = true;
      _activeStrokeTargetLayerId = target.id;
      _activeStroke = PsStroke(
        points: [docPt],
        color: isReveal ? Colors.white : Colors.black,
        size: _brushSize,
        opacity: _brushOpacity,
        hardness: _brushHardness,
        flow: _brushFlow,
        isReveal: isReveal,
      );
      _isDirectBrushing = true;
      _canvasTickNotifier.value++;
      if (needsUiSync) setState(() {});
      return;
    }

    // NORMAL PAINT MODE on a Paint Layer (auto-creates a Paint Layer only if no masked layer)
    if (target == null || target.type != 'paint') {
      _pushUndo();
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
      _selectedLayerId = newPaint.id;
      _editingMask = false;
      target = newPaint;
      setState(() {});
    } else {
      _pushUndo();
    }

    _activeStrokeTargetsMask = false;
    _activeStrokeTargetLayerId = target.id;
    _activeStroke = PsStroke(
      points: [docPt],
      color: _activeColor,
      size: _brushSize,
      opacity: _brushOpacity,
      hardness: _brushHardness,
      flow: _brushFlow,
      isEraser: _activeTool == PsTool.eraser,
    );
    _isDirectBrushing = true;
    _canvasTickNotifier.value++;
  }

  void _moveDirectBrushStroke(Offset localPos) {
    if (!_isDirectBrushing || _activeStroke == null) return;
    _hoverCanvasPos = localPos;
    _cursorPosNotifier.value = localPos;
    final docPt = _screenToDoc(localPos);

    // Filter redundant sub-pixel points so strokes stay ultra-fast & smooth!
    final pts = _activeStroke!.points;
    final minStep = math.max(1.2, _brushSize * 0.04).clamp(1.2, 12.0);
    if (pts.isEmpty || (pts.last - docPt).distance >= minStep) {
      pts.add(docPt);
      _canvasTickNotifier.value++;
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
        } else {
          target.paintStrokes.add(finished);
        }
      }
    }
    _canvasTickNotifier.value++;
    if (mounted) setState(() {});
  }

  void _onCanvasPanStart(DragStartDetails d) {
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

    if (_showPenFlyout) {
      setState(() => _showPenFlyout = false);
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

    if (_activeTool == PsTool.move) {
      final hit = _hitTestLayer(docPt) ?? _selectedLayer;
      if (hit != null && !hit.locked) {
        _pushUndo();
        setState(() {
          _selectedLayerId = hit.id;
          if (hit.type == 'text') _textEditCtrl.text = hit.text;
        });
        _dragStartDoc = docPt;
        _dragLayerOrigX = hit.x;
        _dragLayerOrigY = hit.y;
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
        name: '${_newShapeKind[0].toUpperCase()}${_newShapeKind.substring(1)} Shape',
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
        _selectedLayerId = shp.id;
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
    if (_isDirectBrushing) return;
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

    if (_activeTool == PsTool.move && _dragStartDoc != null) {
      final sel = _selectedLayer;
      if (sel != null && !sel.locked) {
        final delta = docPt - _dragStartDoc!;
        final snapped = _snapLayerPositionToGuides(
          sel,
          _dragLayerOrigX + delta.dx,
          _dragLayerOrigY + delta.dy,
        );
        setState(() {
          sel.x = snapped.dx;
          sel.y = snapped.dy;
        });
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
    if (_isDirectBrushing) return;
    if (_isHandDragging) setState(() => _isHandDragging = false);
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

    if (_activeTool == PsTool.text) {
      final hit = _hitTestLayer(docPt);
      if (hit != null && hit.type == 'text') {
        setState(() {
          _selectedLayerId = hit.id;
          _rightPanelTab = 0;
          _textEditCtrl.text = hit.text;
          _statusText = 'Editing "${hit.name}" — type directly now (Esc to finish)';
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _textEditFocusNode.requestFocus();
        });
        return;
      }
      _addTextLayerAt(docPt);
      return;
    }

    _studioFocusNode.requestFocus();

    if (_showPenFlyout) {
      setState(() => _showPenFlyout = false);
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
      if (hit != null) {
        setState(() {
          _selectedLayerId = hit.id;
          if (hit.type == 'text') _textEditCtrl.text = hit.text;
        });
      }
    }
  }

  // ===========================================================================
  // STRICT SEPARATION: TEXT TYPING vs KEYBOARD SHORTCUTS
  // ===========================================================================
  bool _isTypingInTextField() {
    if (_textEditFocusNode.hasFocus ||
        _customWFocusNode.hasFocus ||
        _customHFocusNode.hasFocus ||
        _wmStampFocusNode.hasFocus ||
        _batchWmFocusNode.hasFocus ||
        _brushSizeFocusNode.hasFocus) {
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

  /// Keyboard Shortcuts inside Image Studio — 100% isolated from text typing!
  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    // Track live Shift/Alt modifier so Zoom cursor toggles cleanly between (+) and (-)
    final nowShift = HardwareKeyboard.instance.isShiftPressed ||
        HardwareKeyboard.instance.isAltPressed;
    if (nowShift != _shiftHeld) {
      setState(() => _shiftHeld = nowShift);
    }

    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;

    // 1. STRICT TYPING ISOLATION: When typing inside ANY TextField, NEVER switch tools!
    if (_isTypingInTextField()) {
      if (key == LogicalKeyboardKey.escape) {
        _studioFocusNode.requestFocus();
        _setStatus('Finished typing — tool shortcuts active again.');
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    final isCtrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;

    if (isCtrl && key == LogicalKeyboardKey.keyZ) {
      _undo();
      return KeyEventResult.handled;
    }
    if (isCtrl && key == LogicalKeyboardKey.keyY) {
      _redo();
      return KeyEventResult.handled;
    }
    if (isCtrl && key == LogicalKeyboardKey.keyR) {
      setState(() {
        _showRulers = !_showRulers;
        _statusText = _showRulers ? 'Rulers Shown (Ctrl+R)' : 'Rulers Hidden (Ctrl+R)';
      });
      return KeyEventResult.handled;
    }
    if (isCtrl && key == LogicalKeyboardKey.semicolon) {
      setState(() {
        _showGuides = !_showGuides;
        _statusText = _showGuides ? 'Guides Shown (Ctrl+;)' : 'Guides Hidden (Ctrl+;)';
      });
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (_showPenFlyout) {
        setState(() => _showPenFlyout = false);
        return KeyEventResult.handled;
      }
      if (_penNodes.isNotEmpty) {
        _clearPenPath();
        _setStatus('Cleared Pen Path.');
        return KeyEventResult.handled;
      }
      if (_selectionRect != null) {
        setState(() => _selectionRect = null);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if ((key == LogicalKeyboardKey.backspace || key == LogicalKeyboardKey.delete) &&
        (_activeTool == PsTool.pen || _activeTool == PsTool.curvature) &&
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
      return KeyEventResult.handled;
    }
    if (!isCtrl) {
      if (key == LogicalKeyboardKey.keyP) {
        final wantCurve = HardwareKeyboard.instance.isShiftPressed;
        setState(() {
          _activeTool = wantCurve ? PsTool.curvature : PsTool.pen;
          _lastPenSubTool = _activeTool;
          _showPenFlyout = false;
          _rightPanelTab = 0;
          _statusText = wantCurve
              ? 'Curvature Pen Tool (Shift+P) — click points for smooth curves, drag edges to bend!'
              : 'Pen Tool (P) — click for corners, drag for Bezier handles, click start to close!';
        });
        return KeyEventResult.handled;
      }
      final map = <LogicalKeyboardKey, PsTool>{
        LogicalKeyboardKey.keyV: PsTool.move,
        LogicalKeyboardKey.keyM: PsTool.marquee,
        LogicalKeyboardKey.keyB: PsTool.brush,
        LogicalKeyboardKey.keyE: PsTool.eraser,
        LogicalKeyboardKey.keyU: PsTool.shape,
        LogicalKeyboardKey.keyG: PsTool.gradient,
        LogicalKeyboardKey.keyT: PsTool.text,
        LogicalKeyboardKey.keyC: PsTool.crop,
        LogicalKeyboardKey.keyH: PsTool.hand,
        LogicalKeyboardKey.keyI: PsTool.eyedropper,
        LogicalKeyboardKey.keyZ: PsTool.zoom,
      };
      if (map.containsKey(key)) {
        _selectTool(map[key]!);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyD) {
        setState(() {
          _activeColor = const Color(0xFF000000);
          _secondaryColor = const Color(0xFFFFFFFF);
          _statusText = 'Reset Foreground/Background to Default Black & White (D)';
        });
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyX) {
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
            _statusText = 'Swapped Foreground & Background Colors (X)';
          }
        });
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.backslash) {
        setState(() {
          _showMaskOverlay = !_showMaskOverlay;
          _statusText = _showMaskOverlay
              ? 'Red Mask Overlay ON (Press \ to hide)'
              : 'Red Mask Overlay OFF';
        });
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.bracketLeft) {
        _setBrushSize((_brushSize * 0.82).clamp(2.0, 3000.0));
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.bracketRight) {
        _setBrushSize((_brushSize * 1.25).clamp(2.0, 3000.0));
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  // ===========================================================================
  // UI BUILDERS
  // ===========================================================================
  Widget _buildTopBar(StudioThemePalette th) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: th.bgHeader,
        border: Border(bottom: BorderSide(color: th.borderStrong)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF06B6D4), Color(0xFF8B5CF6)],
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.brush_rounded, size: 14, color: Colors.black),
                SizedBox(width: 5),
                Text(
                  'Image Studio PRO',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.black,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),

          // Open Image from PC
          OutlinedButton.icon(
            onPressed: _isBusy ? null : _pickAndImportImage,
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: BorderSide(color: th.borderStrong),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              minimumSize: const Size(0, 28),
            ),
            icon: const Icon(Icons.add_photo_alternate_rounded,
                size: 14, color: Color(0xFF22D3EE)),
            label: const Text('Open Image', style: TextStyle(fontSize: 11)),
          ),

          // Import directly from Video Editor Project Resources
          if (widget.projectImagePaths.isNotEmpty) ...[
            const SizedBox(width: 6),
            PopupMenuButton<String>(
              tooltip: 'Load image from Video Project Resources',
              color: th.bgPanel,
              onSelected: (pth) => _importImageFileAsLayer(pth,
                  matchCanvasIfEmpty: _layers.isEmpty),
              itemBuilder: (_) => [
                for (final pth in widget.projectImagePaths)
                  PopupMenuItem(
                    value: pth,
                    height: 32,
                    child: Text(
                      p.basename(pth),
                      style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    ),
                  ),
              ],
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: th.bgInput,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: th.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.folder_copy_rounded,
                        size: 13, color: Color(0xFFFACC15)),
                    const SizedBox(width: 4),
                    Text(
                      'Project (${widget.projectImagePaths.length})',
                      style: const TextStyle(fontSize: 10.5, color: Colors.white),
                    ),
                    const Icon(Icons.arrow_drop_down_rounded,
                        size: 15, color: Colors.white70),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(width: 8),
          // Canvas Preset Badge
          PopupMenuButton<String>(
            tooltip: 'Canvas Size Preset',
            color: th.bgPanel,
            onSelected: (id) {
              final pr = _docPresets.firstWhere((e) => e.id == id);
              if (id != 'custom') {
                _applyCanvasSize(pr.w, pr.h, presetId: id);
              } else {
                setState(() => _rightPanelTab = 0);
              }
            },
            itemBuilder: (_) => [
              for (final pr in _docPresets)
                PopupMenuItem(
                  value: pr.id,
                  height: 32,
                  child: Text(pr.label,
                      style: const TextStyle(fontSize: 11, color: Colors.white)),
                ),
            ],
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: th.bgInput,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: th.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.aspect_ratio_rounded,
                      size: 13, color: Color(0xFF67E8F9)),
                  const SizedBox(width: 5),
                  Text(
                    '$_docWidth×$_docHeight',
                    style: const TextStyle(
                      fontSize: 10.8,
                      fontFamily: 'Consolas',
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(width: 8),
          // Undo / Redo
          IconButton(
            tooltip: 'Undo (Ctrl+Z)',
            visualDensity: VisualDensity.compact,
            onPressed: _undoStack.isEmpty ? null : _undo,
            icon: const Icon(Icons.undo_rounded, size: 16),
          ),
          IconButton(
            tooltip: 'Redo (Ctrl+Y)',
            visualDensity: VisualDensity.compact,
            onPressed: _redoStack.isEmpty ? null : _redo,
            icon: const Icon(Icons.redo_rounded, size: 16),
          ),

          const SizedBox(width: 4),
          // Zoom Controls
          IconButton(
            tooltip: 'Zoom Out',
            visualDensity: VisualDensity.compact,
            onPressed: () =>
                setState(() => _zoom = (_zoom * 0.85).clamp(0.10, 5.0)),
            icon: const Icon(Icons.zoom_out_rounded, size: 16),
          ),
          InkWell(
            onTap: _fitCanvasToViewport,
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
              child: Text(
                '${(_zoom * 100).round()}%',
                style: const TextStyle(
                  fontSize: 10.8,
                  fontFamily: 'Consolas',
                  color: Color(0xFF67E8F9),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Zoom In',
            visualDensity: VisualDensity.compact,
            onPressed: () =>
                setState(() => _zoom = (_zoom * 1.18).clamp(0.10, 5.0)),
            icon: const Icon(Icons.zoom_in_rounded, size: 16),
          ),

          // Checkerboard Toggle & Before/After
          Tooltip(
            message: 'Toggle Transparent Checkerboard Grid',
            child: InkWell(
              onTap: () =>
                  setState(() => _showCheckerboard = !_showCheckerboard),
              borderRadius: BorderRadius.circular(5),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: _showCheckerboard
                      ? const Color(0xFF06B6D4).withAlpha(36)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: _showCheckerboard
                        ? const Color(0xFF22D3EE)
                        : th.border,
                  ),
                ),
                child: const Icon(Icons.grid_on_rounded,
                    size: 13.5, color: Colors.white),
              ),
            ),
          ),
          const SizedBox(width: 5),
          Tooltip(
            message: 'Hold / Toggle Original Before Color Grading',
            child: InkWell(
              onTap: () =>
                  setState(() => _showBeforeOriginal = !_showBeforeOriginal),
              borderRadius: BorderRadius.circular(5),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: _showBeforeOriginal
                      ? const Color(0xFFF59E0B).withAlpha(48)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: _showBeforeOriginal
                        ? const Color(0xFFFBBF24)
                        : th.border,
                  ),
                ),
                child: Text(
                  _showBeforeOriginal ? 'Original' : 'Compare',
                  style: TextStyle(
                    fontSize: 10.2,
                    fontWeight: FontWeight.bold,
                    color: _showBeforeOriginal
                        ? const Color(0xFFFDE68A)
                        : Colors.white70,
                  ),
                ),
              ),
            ),
          ),

          const Spacer(),

          // Send directly to Video Timeline
          ElevatedButton.icon(
            onPressed: _isBusy
                ? null
                : () async {
                    final out = await _exportDocument(sendToTimeline: true);
                    if (out != null && mounted) widget.onClose();
                  },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              minimumSize: const Size(0, 29),
            ),
            icon: const Icon(Icons.send_to_mobile_rounded, size: 14),
            label: const Text('Send to Timeline',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(width: 6),

          // Save Copy (PNG/JPG/WEBP)
          ElevatedButton.icon(
            onPressed: _isBusy
                ? null
                : () => _exportDocument(
                    sendToTimeline: false, saveAsDialog: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF06B6D4),
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              minimumSize: const Size(0, 29),
            ),
            icon: const Icon(Icons.save_alt_rounded, size: 14),
            label: Text(
              'Save ${_exportFormat.toUpperCase()}',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 8),

          // Close Image Studio -> Return straight to Video Timeline!
          Tooltip(
            message: 'Close Image Studio & Return to Video Timeline (All layers stay saved!)',
            child: InkWell(
              onTap: widget.onClose,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                height: 29,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withAlpha(35),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.redAccent.withAlpha(140)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.close_rounded, size: 15, color: Color(0xFFFCA5A5)),
                    SizedBox(width: 3),
                    Text(
                      'Timeline',
                      style: TextStyle(
                        fontSize: 10.8,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFFECACA),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLeftPhotoshopToolbar(StudioThemePalette th) {
    const tools = <({PsTool tool, IconData icon, String tip, String key})>[
      (tool: PsTool.move, icon: Icons.open_with_rounded, tip: 'Move / Transform', key: 'V'),
      (tool: PsTool.marquee, icon: Icons.select_all_rounded, tip: 'Selection Tool', key: 'M'),
      (tool: PsTool.brush, icon: Icons.brush_rounded, tip: 'Brush / Mask Brush', key: 'B'),
      (tool: PsTool.eraser, icon: Icons.auto_fix_normal_rounded, tip: 'Eraser / Mask Erase', key: 'E'),
      (tool: PsTool.pen, icon: Icons.edit_rounded, tip: 'Pen Tool (Path / Cutout)', key: 'P'),
      (tool: PsTool.shape, icon: Icons.category_rounded, tip: 'Shape Tool (Fill & Stroke)', key: 'U'),
      (tool: PsTool.gradient, icon: Icons.gradient_rounded, tip: 'Gradient Tool', key: 'G'),
      (tool: PsTool.text, icon: Icons.title_rounded, tip: 'Text Tool', key: 'T'),
      (tool: PsTool.crop, icon: Icons.crop_rounded, tip: 'Crop Tool', key: 'C'),
      (tool: PsTool.hand, icon: Icons.pan_tool_rounded, tip: 'Hand / Pan Tool', key: 'H'),
      (tool: PsTool.zoom, icon: Icons.search_rounded, tip: 'Zoom Tool (Click=In, Shift+Click=Out)', key: 'Z'),
      (tool: PsTool.eyedropper, icon: Icons.colorize_rounded, tip: 'Eyedropper Color Picker', key: 'I'),
    ];

    return Container(
      width: 54,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: th.bgPanel,
        border: Border(right: BorderSide(color: th.border)),
      ),
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (final t in tools)
                    () {
                      final isPenGroup = t.tool == PsTool.pen;
                      final isActive = isPenGroup
                          ? (_activeTool == PsTool.pen ||
                              _activeTool == PsTool.curvature)
                          : _activeTool == t.tool;
                      final effIcon = isPenGroup &&
                              _lastPenSubTool == PsTool.curvature
                          ? Icons.gesture_rounded
                          : t.icon;
                      final effTip = isPenGroup
                          ? 'Pen Tool (P) & Curvature Tool (Shift+P) — Hover / Click for both tools'
                          : '${t.tip} (${t.key})';

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: MouseRegion(
                          onEnter: isPenGroup
                              ? (_) {
                                  if (!_showPenFlyout) {
                                    setState(() => _showPenFlyout = true);
                                  }
                                }
                              : (_) {
                                  if (_showPenFlyout) {
                                    setState(() => _showPenFlyout = false);
                                  }
                                },
                          child: Tooltip(
                            message: effTip,
                            child: GestureDetector(
                              onSecondaryTap: isPenGroup
                                  ? () => setState(
                                      () => _showPenFlyout = !_showPenFlyout)
                                  : null,
                              child: InkWell(
                                onTap: () {
                                  _studioFocusNode.requestFocus();
                                  if (isPenGroup) {
                                    _selectTool(_lastPenSubTool, hideFlyout: false);
                                    setState(() => _showPenFlyout = !_showPenFlyout);
                                  } else {
                                    _selectTool(t.tool);
                                  }
                                },
                                borderRadius: BorderRadius.circular(7),
                                child: Container(
                                  width: 38,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: isActive
                                        ? const Color(0xFF06B6D4).withAlpha(48)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(
                                      color: isActive
                                          ? const Color(0xFF22D3EE)
                                          : Colors.transparent,
                                      width: 1.2,
                                    ),
                                  ),
                                  child: Stack(
                                    children: [
                                      Center(
                                        child: Icon(
                                          effIcon,
                                          size: 17.5,
                                          color: isActive
                                              ? const Color(0xFF67E8F9)
                                              : Colors.white70,
                                        ),
                                      ),
                                      if (isPenGroup)
                                        const Positioned(
                                          right: 2.5,
                                          bottom: 2.5,
                                          child: Icon(
                                            Icons.signal_cellular_4_bar_rounded,
                                            size: 6.5,
                                            color: Color(0xFF67E8F9),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }(),
                ],
              ),
            ),
          ),
          const Divider(height: 10),

          // Photoshop-style Foreground & Background Swatches
          // In Mask Mode: Top-Left = BLACK (Hide/Erase), Bottom-Right = WHITE (Reveal/Restore) — Clicking selects that exact mode!
          SizedBox(
            width: 40,
            height: 38,
            child: Stack(
              children: [
                // Background / Reveal Swatch (Bottom-Right)
                Positioned(
                  right: 2,
                  bottom: 2,
                  child: Tooltip(
                    message: _editingMask
                        ? 'Mask WHITE = Reveal / Restore (Click to select Reveal)'
                        : 'Background Color (${ColorUtils.toHex(_secondaryColor)}) — Click to pick color',
                    child: InkWell(
                      onTap: () {
                        if (_editingMask) {
                          setState(() {
                            _maskBrushReveal = true;
                            _activeTool = PsTool.brush;
                            _statusText = 'Mask Brush: WHITE (Reveal / Restore)';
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
                        width: 23,
                        height: 23,
                        decoration: BoxDecoration(
                          color: _editingMask ? Colors.white : _secondaryColor,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: (_editingMask && _maskBrushReveal)
                                ? const Color(0xFF4ADE80)
                                : Colors.white70,
                            width: (_editingMask && _maskBrushReveal) ? 2.4 : 1.4,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // Foreground / Hide Swatch (Top-Left)
                Positioned(
                  left: 2,
                  top: 2,
                  child: Tooltip(
                    message: _editingMask
                        ? 'Mask BLACK = Hide / Erase (Click to select Hide)'
                        : 'Foreground Color (${ColorUtils.toHex(_activeColor)}) — Click to pick color',
                    child: InkWell(
                      onTap: () {
                        if (_editingMask) {
                          setState(() {
                            _maskBrushReveal = false;
                            _activeTool = PsTool.brush;
                            _statusText = 'Mask Brush: BLACK (Hide / Erase)';
                          });
                        } else {
                          _showPsColorPickerDialog(
                            title: 'Foreground Color',
                            initialColor: _activeColor,
                            onPicked: (c) => setState(() {
                              _activeColor = c;
                              _statusText =
                                  'Foreground Color: ${ColorUtils.toHex(c)}';
                            }),
                          );
                        }
                      },
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        width: 23,
                        height: 23,
                        decoration: BoxDecoration(
                          color: _editingMask ? Colors.black : _activeColor,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: (_editingMask && !_maskBrushReveal)
                                ? const Color(0xFFF59E0B)
                                : Colors.white,
                            width: (_editingMask && !_maskBrushReveal) ? 2.4 : 1.7,
                          ),
                          boxShadow: const [
                            BoxShadow(color: Colors.black54, blurRadius: 3),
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

          // Dedicated Photoshop Swap (X) & Default Black/White (D) Mini Controls
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Tooltip(
                message: 'Default Black & White (D)',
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
                    width: 20,
                    height: 18,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: th.bgInput,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: th.border),
                    ),
                    child: const Stack(
                      children: [
                        Positioned(
                          right: 3,
                          bottom: 2,
                          child: SizedBox(
                            width: 8,
                            height: 8,
                            child: ColoredBox(color: Colors.white),
                          ),
                        ),
                        Positioned(
                          left: 3,
                          top: 2,
                          child: SizedBox(
                            width: 8,
                            height: 8,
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
                message: 'Swap Foreground & Background Colors (X)',
                child: InkWell(
                  onTap: () => setState(() {
                    if (_editingMask) {
                      _maskBrushReveal = !_maskBrushReveal;
                      _statusText = _maskBrushReveal
                          ? 'Mask Brush: WHITE (Reveal)'
                          : 'Mask Brush: BLACK (Hide / Erase)';
                    } else {
                      final tmp = _activeColor;
                      _activeColor = _secondaryColor;
                      _secondaryColor = tmp;
                      _statusText = 'Swapped Foreground & Background (X)';
                    }
                  }),
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    width: 20,
                    height: 18,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: th.bgInput,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: th.border),
                    ),
                    child: const Icon(
                      Icons.swap_horiz_rounded,
                      size: 13,
                      color: Color(0xFF67E8F9),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _buildCenterCanvas(StudioThemePalette th) {
    final cursor = _activeTool == PsTool.hand
        ? (_isHandDragging ? SystemMouseCursors.grabbing : SystemMouseCursors.grab)
        : SystemMouseCursors.none;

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
            if ((ev.buttons & kPrimaryMouseButton) != 0 &&
                (_activeTool == PsTool.brush || _activeTool == PsTool.eraser)) {
              _startDirectBrushStroke(ev.localPosition);
            }
          },
          onPointerMove: (ev) {
            if (_isDirectBrushing) {
              _moveDirectBrushStroke(ev.localPosition);
            }
          },
          onPointerUp: (_) {
            if (_isDirectBrushing) {
              _endDirectBrushStroke();
            }
          },
          onPointerCancel: (_) {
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
                color: const Color(0xFF0A0E17),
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
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Dynamic Tool-Specific Custom Canvas Cursor (Zero-Rebuild RepaintBoundary!)
                    if (_activeTool != PsTool.hand)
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

    // Wrap viewport with Interactive Photoshop Top & Left Rulers (Drag out to pull Guides!)
    return Column(
      children: [
        // Top Row: Origin Corner Box + Horizontal Pixel Ruler
        SizedBox(
          height: _rulerThickness,
          child: Row(
            children: [
              Tooltip(
                message: 'Click to toggle Guides (Ctrl+;) • Drag from Rulers to pull Guides',
                child: InkWell(
                  onTap: () => setState(() => _showGuides = !_showGuides),
                  child: Container(
                    width: _rulerThickness,
                    height: _rulerThickness,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: th.bgHeader,
                      border: Border(
                        right: BorderSide(color: th.border),
                        bottom: BorderSide(color: th.border),
                      ),
                    ),
                    child: Icon(
                      Icons.straighten_rounded,
                      size: 11,
                      color: _showGuides
                          ? const Color(0xFF22D3EE)
                          : Colors.white38,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Tooltip(
                  message: 'Drag down from Horizontal Ruler to pull a Guide',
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
                        final docPt = _screenToDoc(Offset(d.localPosition.dx, 0));
                        setState(() {
                          _showGuides = true;
                          _hGuides.add(docPt.dy.clamp(0.0, _docHeight.toDouble()));
                          _draggingGuide = (
                            isHorizontal: true,
                            index: _hGuides.length - 1,
                          );
                        });
                      },
                      onPanUpdate: (d) {
                        if (_draggingGuide == null || !_draggingGuide!.isHorizontal) return;
                        final yInViewport = d.localPosition.dy - _rulerThickness;
                        final docPt = _screenToDoc(Offset(d.localPosition.dx, yInViewport));
                        setState(() {
                          _hGuides[_draggingGuide!.index] = docPt.dy;
                          _statusText = 'Horizontal Guide: ${docPt.dy.round()}px';
                        });
                      },
                      onPanEnd: (_) {
                        if (_draggingGuide != null && _draggingGuide!.isHorizontal) {
                          final idx = _draggingGuide!.index;
                          setState(() {
                            if (idx < _hGuides.length &&
                                (_hGuides[idx] < -10 || _hGuides[idx] > _docHeight + 10)) {
                              _hGuides.removeAt(idx);
                            }
                            _draggingGuide = null;
                          });
                        }
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF131824),
                          border: Border(bottom: BorderSide(color: th.border)),
                        ),
                        child: CustomPaint(
                          painter: _PsRulerPainter(
                            isHorizontal: true,
                            docSize: _docWidth,
                            viewportSpan: _viewportSize.width,
                            zoom: _zoom,
                            panOffset: _panOffset.dx,
                            cursorNotifier: _cursorPosNotifier,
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
        // Bottom Row: Left Vertical Pixel Ruler + Main Canvas Viewport
        Expanded(
          child: Row(
            children: [
              SizedBox(
                width: _rulerThickness,
                child: Tooltip(
                  message: 'Drag right from Vertical Ruler to pull a Guide',
                  waitDuration: const Duration(milliseconds: 900),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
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
                      },
                      onPanUpdate: (d) {
                        if (_draggingGuide == null || _draggingGuide!.isHorizontal) return;
                        final xInViewport = d.localPosition.dx - _rulerThickness;
                        final docPt = _screenToDoc(Offset(xInViewport, d.localPosition.dy));
                        setState(() {
                          _vGuides[_draggingGuide!.index] = docPt.dx;
                          _statusText = 'Vertical Guide: ${docPt.dx.round()}px';
                        });
                      },
                      onPanEnd: (_) {
                        if (_draggingGuide != null && !_draggingGuide!.isHorizontal) {
                          final idx = _draggingGuide!.index;
                          setState(() {
                            if (idx < _vGuides.length &&
                                (_vGuides[idx] < -10 || _vGuides[idx] > _docWidth + 10)) {
                              _vGuides.removeAt(idx);
                            }
                            _draggingGuide = null;
                          });
                        }
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF131824),
                          border: Border(right: BorderSide(color: th.border)),
                        ),
                        child: CustomPaint(
                          painter: _PsRulerPainter(
                            isHorizontal: false,
                            docSize: _docHeight,
                            viewportSpan: _viewportSize.height,
                            zoom: _zoom,
                            panOffset: _panOffset.dy,
                            cursorNotifier: _cursorPosNotifier,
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
    Color activeColor = const Color(0xFF06B6D4),
  }) {
    final valStr = suffix == '%'
        ? '${(value * 100).round()}%'
        : '${value.toStringAsFixed(value.abs() < 10 && suffix != 'px' ? 2 : 0)}${suffix ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text(label,
                style: const TextStyle(fontSize: 10.2, color: Colors.white70)),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2.2,
                thumbShape:
                    const RoundSliderThumbShape(enabledThumbRadius: 4.5),
                overlayShape: SliderComponentShape.noOverlay,
              ),
              child: Slider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                activeColor: activeColor,
                onChanged: onChanged,
              ),
            ),
          ),
          SizedBox(
            width: 44,
            child: Text(
              valStr,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 10,
                fontFamily: 'Consolas',
                color: Color(0xFF67E8F9),
              ),
            ),
          ),
        ],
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
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF06B6D4).withAlpha(115)),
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
                        color: Color(0xFF67E8F9),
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
                                selectedColor: const Color(0xFFF59E0B),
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
                                selectedColor: const Color(0xFF10B981),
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
                                  setState(() =>
                                      sel.maskInverted = !sel.maskInverted);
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
                                  setState(() => sel.maskStrokes.clear());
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
                  (v) => setState(() => _brushHardness = v),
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
                        selectedColor: const Color(0xFF06B6D4),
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
                        selectedColor: const Color(0xFFA855F7),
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
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.black,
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
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final s in const [
                      ('rect', 'Rect'),
                      ('rounded', 'Rounded'),
                      ('circle', 'Circle'),
                      ('line', 'Line'),
                      ('arrow', 'Arrow'),
                      ('star', 'Star'),
                    ])
                      InkWell(
                        onTap: () {
                          setState(() {
                            _newShapeKind = s.$1;
                            if (sel != null && sel.type == 'shape') {
                              _pushUndo();
                              sel.shapeKind = s.$1;
                            }
                          });
                        },
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3.5),
                          decoration: BoxDecoration(
                            color: ((sel?.type == 'shape'
                                        ? sel!.shapeKind
                                        : _newShapeKind) ==
                                    s.$1)
                                ? const Color(0xFF06B6D4).withAlpha(48)
                                : th.bgSurface,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(color: th.border),
                          ),
                          child: Text(s.$2,
                              style: const TextStyle(
                                  fontSize: 9.6, color: Colors.white)),
                        ),
                      ),
                  ],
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
                      backgroundColor: const Color(0xFF06B6D4),
                      foregroundColor: Colors.black,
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

              // COMPLETE PHOTOSHOP TYPE LAYER PROPERTIES (Character + Type Options + Paragraph + Fonts!)
              if (_activeTool == PsTool.text ||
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

                  // Size (pt/px), Line Spacing (Leading), Character Spacing (Tracking), Word Spacing, Box Width
                  _miniSlider(
                    'Size (pt)',
                    curFontSize,
                    12,
                    320,
                    (v) => setState(() {
                      _defaultFontSize = v;
                      if (txtL != null) txtL.fontSize = v;
                    }),
                    suffix: 'px',
                  ),
                  _miniSlider(
                    'Line Space',
                    curLeading,
                    0.70,
                    3.00,
                    (v) => setState(() {
                      _defaultLineHeight = v;
                      if (txtL != null) txtL.lineHeight = v;
                    }),
                    suffix: 'x',
                  ),
                  _miniSlider(
                    'Char Space',
                    curTracking,
                    -10.0,
                    40.0,
                    (v) => setState(() {
                      _defaultLetterSpacing = v;
                      if (txtL != null) txtL.letterSpacing = v;
                    }),
                    suffix: 'px',
                  ),
                  _miniSlider(
                    'Word Space',
                    curWordSp,
                    -10.0,
                    40.0,
                    (v) => setState(() {
                      _defaultWordSpacing = v;
                      if (txtL != null) txtL.wordSpacing = v;
                    }),
                    suffix: 'px',
                  ),
                  if (txtL != null)
                    _miniSlider(
                      'Wrap Width',
                      txtL.width.clamp(120.0, _docWidth.toDouble()),
                      120.0,
                      _docWidth.toDouble(),
                      (v) => setState(() => txtL.width = v),
                      suffix: 'px',
                    ),

                  const SizedBox(height: 4),
                  // Text Color + Stroke Color + Outline + BG Box + Shadow
                  if (txtL != null) ...[
                    Row(
                      children: [
                        Expanded(
                          child: StudioColorSwatchButton(
                            label: 'Text Color',
                            color: txtL.textColor,
                            onColorPicked: (c) =>
                                setState(() => txtL.textColor = c),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: StudioColorSwatchButton(
                            label: 'Stroke',
                            color: txtL.strokeColor,
                            onColorPicked: (c) =>
                                setState(() => txtL.strokeColor = c),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    _miniSlider('Outline', txtL.strokeWidth, 0, 24,
                        (v) => setState(() => txtL.strokeWidth = v),
                        suffix: 'px'),
                    Row(
                      children: [
                        Expanded(
                          child: StudioCompactToggle(
                            label: 'BG Box',
                            value: txtL.textHasBg,
                            onChanged: (v) =>
                                setState(() => txtL.textHasBg = v),
                          ),
                        ),
                        Expanded(
                          child: StudioCompactToggle(
                            label: 'Shadow',
                            value: txtL.dropShadowEnabled,
                            activeColor: const Color(0xFFA855F7),
                            onChanged: (v) =>
                                setState(() => txtL.dropShadowEnabled = v),
                          ),
                        ),
                      ],
                    ),
                    if (txtL.textHasBg) ...[
                      Row(
                        children: [
                          Expanded(
                            child: StudioColorSwatchButton(
                              label: 'BG Color',
                              color: txtL.textBgColor,
                              onColorPicked: (c) =>
                                  setState(() => txtL.textBgColor = c),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      _miniSlider('BG Opacity', txtL.textBgOpacity, 0.05, 1.0,
                          (v) => setState(() => txtL.textBgOpacity = v),
                          suffix: '%'),
                      _miniSlider('BG Radius', txtL.textBgRadius, 0, 48,
                          (v) => setState(() => txtL.textBgRadius = v),
                          suffix: 'px'),
                    ],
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
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.black,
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

        // 2. QUICK TRANSFORM STRIP (Flip H/V, Rotate ±90°, Scale, Fit/Fill, Reset)
        if (sel != null) ...[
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
                          _pushUndo();
                          setState(() => sel.flipH = !sel.flipH);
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
                          _pushUndo();
                          setState(() => sel.flipV = !sel.flipV);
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
                          _pushUndo();
                          setState(() => sel.rotationDeg = (sel.rotationDeg + 90) % 360);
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
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF10B981).withAlpha(115)),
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
                      color: Color(0xFF4ADE80),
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
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.black,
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
                              _pushUndo();
                              setState(() => maskTarget.maskInverted =
                                  !maskTarget.maskInverted);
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
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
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
                        color: Color(0xFF67E8F9),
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
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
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
                        _pushUndo();
                        setState(() => _canvasBgMode = m.$1);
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
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF10B981).withAlpha(110)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ElevatedButton.icon(
                onPressed: (_isBusy || sel == null || sel.type != 'image')
                    ? null
                    : _handleRemoveBackgroundOnSelected,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.black,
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
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFF59E0B).withAlpha(105)),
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
                        backgroundColor: const Color(0xFFF59E0B),
                        foregroundColor: Colors.black,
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
                              setState(
                                  () => sel.maskInverted = !sel.maskInverted);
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
                          setState(() => sel.maskStrokes.clear());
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
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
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
                  backgroundColor: const Color(0xFF06B6D4),
                  foregroundColor: Colors.black,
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
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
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
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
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
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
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
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFA855F7).withAlpha(110)),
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
                  backgroundColor: const Color(0xFFA855F7),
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

  Widget _buildPhotoshopLayersPanel(StudioThemePalette th) {
    final sel = _selectedLayer;
    return Container(
      decoration: BoxDecoration(
        color: th.bgSurface,
        border: Border(top: BorderSide(color: th.borderStrong, width: 1.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header + Blend Mode + Opacity
          Container(
            padding: const EdgeInsets.fromLTRB(9, 6, 9, 5),
            color: th.bgHeader,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.layers_rounded,
                        size: 14, color: Color(0xFF22D3EE)),
                    const SizedBox(width: 5),
                    Text(
                      'Layers (${_layers.length})',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const Spacer(),
                    if (sel != null)
                      SizedBox(
                        width: 115,
                        height: 24,
                        child: DropdownButton<String>(
                          value: sel.blendModeId,
                          isDense: true,
                          isExpanded: true,
                          underline: const SizedBox.shrink(),
                          dropdownColor: th.bgPanel,
                          style: const TextStyle(
                              fontSize: 10, color: Color(0xFF67E8F9)),
                          items: [
                            for (final e in PsLayer.blendModes.entries)
                              DropdownMenuItem(
                                value: e.key,
                                child: Text(e.value.label),
                              ),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            _pushUndo();
                            setState(() => sel.blendModeId = v);
                          },
                        ),
                      ),
                  ],
                ),
                if (sel != null)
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

          // Layer List (Top-to-Bottom like Adobe Photoshop!)
          Expanded(
            child: _layers.isEmpty
                ? const Center(
                    child: Text(
                      'No layers yet — click + Image, + Paint, + Shape or + Text below',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 10.5, color: Colors.white38),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(6),
                    itemCount: _layers.length,
                    itemBuilder: (_, revIdx) {
                      final idx = _layers.length - 1 - revIdx;
                      final l = _layers[idx];
                      final isSel = l.id == _selectedLayerId;
                      final icon = switch (l.type) {
                        'image' => Icons.image_rounded,
                        'paint' => Icons.brush_rounded,
                        'shape' => Icons.category_rounded,
                        'text' => Icons.title_rounded,
                        'gradient' => Icons.gradient_rounded,
                        _ => Icons.layers_rounded,
                      };
                      return Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 5),
                        decoration: BoxDecoration(
                          color: isSel
                              ? const Color(0xFF06B6D4).withAlpha(36)
                              : th.bgInput,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: isSel
                                ? const Color(0xFF22D3EE)
                                : th.border,
                          ),
                        ),
                        child: Row(
                          children: [
                            // Visibility Eye
                            InkWell(
                              onTap: () {
                                _pushUndo();
                                setState(() => l.visible = !l.visible);
                              },
                              child: Icon(
                                l.visible
                                    ? Icons.visibility_rounded
                                    : Icons.visibility_off_rounded,
                                size: 14,
                                color: l.visible
                                    ? const Color(0xFF67E8F9)
                                    : Colors.white24,
                              ),
                            ),
                            const SizedBox(width: 5),
                            if (l.clippedToBelow)
                              const Padding(
                                padding: EdgeInsets.only(right: 4),
                                child: Icon(Icons.subdirectory_arrow_right_rounded,
                                    size: 13, color: Color(0xFFFACC15)),
                              ),

                            // Layer Content Box (click to edit Layer itself)
                            InkWell(
                              onTap: () => setState(() {
                                _selectedLayerId = l.id;
                                _editingMask = false;
                                if (l.type == 'text') _textEditCtrl.text = l.text;
                              }),
                              child: Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: th.bgSurface,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: (isSel && !_editingMask)
                                        ? Colors.white
                                        : Colors.white24,
                                    width: (isSel && !_editingMask) ? 1.5 : 0.8,
                                  ),
                                ),
                                child: Icon(icon, size: 13, color: Colors.white70),
                              ),
                            ),

                            // Photoshop Mask Thumbnail Box (click to paint Layer Mask!)
                            if (l.hasMask) ...[
                              const SizedBox(width: 4),
                              Tooltip(
                                message: 'Click to Paint Layer Mask with Brush (B)',
                                child: InkWell(
                                  onTap: () => setState(() {
                                    _selectedLayerId = l.id;
                                    _editingMask = true;
                                    _activeTool = PsTool.brush;
                                  }),
                                  child: Container(
                                    width: 22,
                                    height: 22,
                                    decoration: BoxDecoration(
                                      color: l.maskInverted
                                          ? Colors.black
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: (isSel && _editingMask)
                                            ? const Color(0xFFF59E0B)
                                            : Colors.white54,
                                        width: (isSel && _editingMask) ? 2.0 : 1.0,
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.masks_rounded,
                                      size: 12,
                                      color: l.maskInverted
                                          ? Colors.white70
                                          : Colors.black87,
                                    ),
                                  ),
                                ),
                              ),
                            ],

                            const SizedBox(width: 7),
                            Expanded(
                              child: GestureDetector(
                                onTap: () => setState(() {
                                  _selectedLayerId = l.id;
                                  if (l.hasMask &&
                                      l.type != 'paint' &&
                                      (_activeTool == PsTool.brush ||
                                          _activeTool == PsTool.eraser)) {
                                    _editingMask = true;
                                  } else if (!l.hasMask) {
                                    _editingMask = false;
                                  }
                                  if (l.type == 'text') {
                                    _textEditCtrl.text = l.text;
                                  }
                                }),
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
                                        color: Colors.white,
                                      ),
                                    ),
                                    Text(
                                      '${l.type.toUpperCase()}${l.hasMask ? " • MASK" : ""} • ${(l.opacity * 100).round()}%',
                                      style: const TextStyle(
                                        fontSize: 8.8,
                                        color: Colors.white54,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // Lock Toggle
                            InkWell(
                              onTap: () => setState(() => l.locked = !l.locked),
                              child: Icon(
                                l.locked
                                    ? Icons.lock_rounded
                                    : Icons.lock_open_rounded,
                                size: 13,
                                color: l.locked
                                    ? const Color(0xFFFBBF24)
                                    : Colors.white24,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),

          // Bottom Photoshop Layer Action Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            decoration: BoxDecoration(
              color: th.bgHeader,
              border: Border(top: BorderSide(color: th.border)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _layerIconBtn(Icons.add_photo_alternate_rounded, '+ Image Layer',
                    _pickAndImportImage),
                _layerIconBtn(Icons.brush_rounded, '+ Paint Layer',
                    _addEmptyPaintLayer),
                _layerIconBtn(Icons.category_rounded, '+ Shape Layer',
                    () => _addShapeLayer()),
                _layerIconBtn(
                    Icons.title_rounded,
                    '+ Text Layer',
                    () => _addTextLayerAt(
                        Offset(_docWidth / 2.0, _docHeight / 2.0))),
                _layerIconBtn(
                  Icons.masks_rounded,
                  'Add / Paint Layer Mask',
                  sel == null ? null : () => _addOrToggleLayerMask(),
                  color: const Color(0xFFFBBF24),
                ),
                _layerIconBtn(
                  Icons.layers_outlined,
                  'Toggle Clipping Mask to Layer Below',
                  (sel == null || _layers.indexOf(sel) == 0)
                      ? null
                      : () {
                          _pushUndo();
                          setState(
                              () => sel.clippedToBelow = !sel.clippedToBelow);
                        },
                  color: sel?.clippedToBelow == true
                      ? const Color(0xFFFACC15)
                      : null,
                ),
                _layerIconBtn(
                  Icons.arrow_upward_rounded,
                  'Move Layer Up',
                  (sel == null || _layers.indexOf(sel) >= _layers.length - 1)
                      ? null
                      : () {
                          final idx = _layers.indexOf(sel);
                          _pushUndo();
                          setState(() {
                            final item = _layers.removeAt(idx);
                            _layers.insert(idx + 1, item);
                          });
                        },
                ),
                _layerIconBtn(
                  Icons.arrow_downward_rounded,
                  'Move Layer Down',
                  (sel == null || _layers.indexOf(sel) <= 0)
                      ? null
                      : () {
                          final idx = _layers.indexOf(sel);
                          _pushUndo();
                          setState(() {
                            final item = _layers.removeAt(idx);
                            _layers.insert(idx - 1, item);
                          });
                        },
                ),
                _layerIconBtn(
                  Icons.copy_rounded,
                  'Duplicate Layer',
                  sel == null
                      ? null
                      : () {
                          _pushUndo();
                          final dup = sel.copy();
                          final copyLayer = PsLayer(
                            id: 'dup_${DateTime.now().microsecondsSinceEpoch}',
                            name: '${dup.name} Copy',
                            type: dup.type,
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
                            _selectedLayerId = copyLayer.id;
                          });
                        },
                ),
                _layerIconBtn(
                  Icons.delete_outline_rounded,
                  'Delete Selected Layer',
                  sel == null
                      ? null
                      : () {
                          _pushUndo();
                          setState(() {
                            _layers.removeWhere((l) => l.id == sel.id);
                            _selectedLayerId =
                                _layers.isNotEmpty ? _layers.last.id : null;
                            _editingMask = false;
                          });
                        },
                  color: Colors.redAccent,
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
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(
            icon,
            size: 15,
            color: onTap == null ? Colors.white24 : (color ?? Colors.white70),
          ),
        ),
      ),
    );
  }

  Widget _buildRightSidebar(StudioThemePalette th) {
    Widget tabBtn(int idx, String label) {
      final active = _rightPanelTab == idx;
      return Expanded(
        child: InkWell(
          onTap: () => setState(() => _rightPanelTab = idx),
          borderRadius: BorderRadius.circular(5),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 5),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active
                  ? const Color(0xFF06B6D4).withAlpha(42)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: active ? const Color(0xFF22D3EE) : Colors.transparent,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: active ? FontWeight.bold : FontWeight.w500,
                color: active ? Colors.white : Colors.white60,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: 340,
      decoration: BoxDecoration(
        color: th.bgPanel,
        border: Border(left: BorderSide(color: th.border)),
      ),
      child: Column(
        children: [
          // Top Half: Tool Options / Cutout / Color / Batch
          Expanded(
            flex: 58,
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: th.bgHeader,
                    border: Border(bottom: BorderSide(color: th.border)),
                  ),
                  child: Row(
                    children: [
                      tabBtn(0, 'Properties'),
                      tabBtn(1, 'Cutout/FX'),
                      tabBtn(2, 'Color/LUT'),
                      tabBtn(3, 'Export/Batch'),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _rightPropsScrollCtrl,
                    padding: const EdgeInsets.all(8),
                    child: _rightPanelTab == 0
                        ? _buildRightToolsTab(th)
                        : _rightPanelTab == 1
                            ? _buildRightCutoutTab(th)
                            : _rightPanelTab == 2
                                ? _buildRightColorTab(th)
                                : _buildRightBatchAndExportTab(th),
                  ),
                ),
              ],
            ),
          ),

          // Bottom Half: Always-Visible Photoshop Layers Panel
          Expanded(
            flex: 42,
            child: _buildPhotoshopLayersPanel(th),
          ),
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
                      left: 56,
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
  });

  void _drawCheckerboard(Canvas canvas, Rect rect) {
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
  }

  void _drawStroke(Canvas canvas, PsStroke st, {required bool isMaskMode}) {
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

    // 1. HARD BRUSH (Hardness >= 96%): Ultra-fast crisp stroke — removes 100% in ONE swipe!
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
    // Uses zero-blur Radial Gradient dabs (60-120 FPS on Intel laptops!).
    // Low Hardness (0%) = gentle feathered removal (~20%/pass); High Hardness (90%) = strong ~94%/pass!
    final double step = math.max(2.0, radius * 0.30);
    final double targetRemove =
        ((0.22 + 0.78 * math.pow(hardness, 0.85)) * strength).clamp(0.02, 0.995);
    final double effOverlaps = 2.0 * (hardness + (1.0 - hardness) * 0.5) / 0.30;
    final double dabAlpha = (st.points.length == 1)
        ? targetRemove
        : (1.0 - math.pow(1.0 - targetRemove, 1.0 / math.max(1.0, effOverlaps)))
            .clamp(0.02, 1.0)
            .toDouble();

    final double midStop = (hardness + 1.0) * 0.5;
    final dabColors = <Color>[
      baseCol.withOpacity(dabAlpha),
      baseCol.withOpacity(dabAlpha),
      baseCol.withOpacity(dabAlpha * 0.36),
      baseCol.withOpacity(0.0),
    ];
    final dabStops = <double>[0.0, hardness, midStop, 1.0];

    void stampDab(Offset pt) {
      final p = Paint()
        ..style = PaintingStyle.fill
        ..blendMode = blend
        ..shader = ui.Gradient.radial(pt, radius, dabColors, dabStops);
      canvas.drawCircle(pt, radius, p);
    }

    stampDab(st.points.first);
    if (st.points.length == 1) return;

    double carry = 0.0;
    for (int i = 1; i < st.points.length; i++) {
      final a = st.points[i - 1];
      final b = st.points[i];
      final segVec = b - a;
      final segLen = segVec.distance;
      if (segLen < 0.001) continue;
      double dist = step - carry;
      while (dist <= segLen) {
        final t = dist / segLen;
        stampDab(Offset(a.dx + segVec.dx * t, a.dy + segVec.dy * t));
        dist += step;
      }
      carry = segLen - (dist - step);
    }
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
      default:
        final rr = RRect.fromRectAndRadius(rect, Radius.circular(l.cornerRadius));
        if (l.hasFill) canvas.drawRRect(rr, fillP);
        if (l.strokeWidth > 0.2) canvas.drawRRect(rr, strokeP);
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

  void _drawTextContent(Canvas canvas, PsLayer l) {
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

    final textStyle = TextStyle(
      fontSize: effSize,
      fontWeight: _resolveFontWeight(l.fontWeightVal, l.isBold),
      fontStyle: l.isItalic ? FontStyle.italic : FontStyle.normal,
      fontFamily: l.fontFamily,
      color: l.textColor,
      height: l.lineHeight.clamp(0.65, 3.5),
      letterSpacing: l.isRtl ? null : l.letterSpacing,
      wordSpacing: l.wordSpacing.abs() > 0.05 ? l.wordSpacing : null,
      decoration: combinedDeco,
      decorationColor: l.textColor,
      decorationThickness: 1.6,
    );

    final tp = TextPainter(
      text: TextSpan(text: renderedText, style: textStyle),
      textAlign: l.textAlign,
      textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr,
    )..layout(
        minWidth: l.textAlign == TextAlign.justify ? l.width : 0,
        maxWidth: math.max(40.0, l.width),
      );

    final off = Offset(-tp.width / 2, -tp.height / 2);
    if (l.textHasBg) {
      final bgRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(off.dx - 24, off.dy - 14, tp.width + 48, tp.height + 28),
        Radius.circular(l.textBgRadius),
      );
      canvas.drawRRect(
        bgRect,
        Paint()..color = l.textBgColor.withOpacity(l.textBgOpacity),
      );
    }

    if (l.strokeWidth > 0.2) {
      final strokeTp = TextPainter(
        text: TextSpan(
          text: renderedText,
          style: textStyle.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = l.strokeWidth * 2
              ..strokeJoin = StrokeJoin.round
              ..color = l.strokeColor,
          ),
        ),
        textAlign: l.textAlign,
        textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr,
      )..layout(
          minWidth: l.textAlign == TextAlign.justify ? l.width : 0,
          maxWidth: math.max(40.0, l.width),
        );
      strokeTp.paint(canvas, off);
    }
    tp.paint(canvas, off);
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

    canvas.save();
    canvas.translate(l.x, l.y);
    if (l.rotationDeg.abs() > 0.01) {
      canvas.rotate(l.rotationDeg * math.pi / 180.0);
    }
    canvas.scale(
      l.scale * (l.flipH ? -1.0 : 1.0),
      l.scale * (l.flipV ? -1.0 : 1.0),
    );

    if (l.type == 'image' && l.decodedImage != null) {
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

  void _drawSingleLayerWithEffects(Canvas canvas, PsLayer l, Rect docRect) {
    if (!l.visible || l.opacity <= 0.005) return;

    // 1. Contact Shadow (Product / Character Grounding)
    if (l.contactShadowEnabled) {
      final sw = (l.width * l.scale * l.contactShadowSpread).abs().clamp(40.0, docRect.width);
      final sh = (sw * 0.14).clamp(16.0, 90.0);
      final cy = l.y + (l.height * l.scale).abs() * 0.5 + l.contactShadowOffsetY;
      final shadowRect = Rect.fromCenter(center: Offset(l.x, cy), width: sw, height: sh);
      canvas.drawOval(
        shadowRect,
        Paint()
          ..color = Colors.black.withOpacity(l.contactShadowOpacity)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, sh * 0.6),
      );
    }

    // 2. Drop Shadow (Alpha-aware silhouette shadow!)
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
            l.dropShadowColor.withOpacity(l.dropShadowOpacity * l.opacity),
            BlendMode.srcIn,
          ),
      );
      _drawRawLayerPixels(canvas, l, docRect);
      _applyLayerMaskIfAny(canvas, l, docRect);
      canvas.restore();
      canvas.restore();
      canvas.restore();
    }

    // 3. Main Layer + Non-Destructive Mask + Opacity + Blend Mode
    canvas.saveLayer(
      docRect,
      Paint()
        ..color = Color.fromRGBO(255, 255, 255, l.opacity.clamp(0.0, 1.0))
        ..blendMode = l.uiBlendMode,
    );
    _drawRawLayerPixels(canvas, l, docRect);
    _applyLayerMaskIfAny(canvas, l, docRect);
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

    // 4. Composite All Layers Bottom-to-Top (supporting Photoshop Clipping Masks!)
    int i = 0;
    while (i < layers.length) {
      final base = layers[i];
      int j = i + 1;
      while (j < layers.length && layers[j].clippedToBelow) {
        j++;
      }
      if (j == i + 1) {
        _drawSingleLayerWithEffects(canvas, base, docRect);
      } else {
        // Group base layer + all clipped layers above it!
        canvas.saveLayer(docRect, Paint());
        _drawSingleLayerWithEffects(canvas, base, docRect);
        for (int k = i + 1; k < j; k++) {
          if (!layers[k].visible) continue;
          canvas.saveLayer(docRect, Paint()..blendMode = BlendMode.srcATop);
          _drawSingleLayerWithEffects(canvas, layers[k], docRect);
          canvas.restore();
        }
        canvas.restore();
      }
      i = j;
    }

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

    // 7. Selected Layer Transform Bounding Box
    if (selectedLayerId != null) {
      for (final l in layers) {
        if (l.id == selectedLayerId &&
            l.visible &&
            l.type != 'paint' &&
            l.type != 'gradient') {
          canvas.save();
          canvas.translate(l.x, l.y);
          if (l.rotationDeg.abs() > 0.01) {
            canvas.rotate(l.rotationDeg * math.pi / 180.0);
          }
          final bw = (l.width * l.scale).abs();
          final bh = (l.height * l.scale).abs();
          final box = Rect.fromCenter(center: Offset.zero, width: bw, height: bh);
          canvas.drawRect(
            box,
            Paint()
              ..color = const Color(0xFF22D3EE)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.5,
          );
          final handleP = Paint()..color = Colors.white;
          final handleB = Paint()
            ..color = const Color(0xFF06B6D4)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0;
          for (final corner in [
            box.topLeft,
            box.topRight,
            box.bottomLeft,
            box.bottomRight,
          ]) {
            final hr = Rect.fromCenter(center: corner, width: 14, height: 14);
            canvas.drawRect(hr, handleP);
            canvas.drawRect(hr, handleB);
          }
          canvas.restore();
          break;
        }
      }
    }

    // 8. Marquee Selection Overlay
    if (selectionRect != null) {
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

    // 8B. Photoshop Guides (Cyan Horizontal & Vertical Guide Lines)
    if (showGuides && (hGuides.isNotEmpty || vGuides.isNotEmpty)) {
      final guideShadow = Paint()
        ..color = Colors.black.withAlpha(110)
        ..strokeWidth = 3.2;
      final guideLine = Paint()
        ..color = const Color(0xFF22D3EE)
        ..strokeWidth = 1.8;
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

    switch (tool) {
      case PsTool.brush:
        // Exact scaled outer circular brush outline (supports huge brushes smoothly!)
        canvas.drawCircle(
          c,
          brushRadiusPx,
          Paint()
            ..color = Colors.black.withAlpha(210)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6,
        );
        canvas.drawCircle(
          c,
          brushRadiusPx,
          Paint()
            ..color = editingMask
                ? (maskBrushReveal
                    ? const Color(0xFF4ADE80)
                    : const Color(0xFFFBBF24))
                : Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3,
        );
        // Inner Hardness Core Indicator Ring (when Soft Brush < 96%)
        if (brushHardness < 0.96 && brushRadiusPx > 8.0) {
          final coreR = (brushRadiusPx * brushHardness).clamp(2.5, brushRadiusPx - 2.0);
          canvas.drawCircle(
            c,
            coreR,
            Paint()
              ..color = Colors.white.withAlpha(115)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.0,
          );
        }
        // Center precision indicator: (-) for Mask Hide, (+) for Mask Reveal, dot for Paint
        if (editingMask) {
          final sp = Paint()
            ..color = Colors.black
            ..strokeWidth = 2.8
            ..strokeCap = StrokeCap.round;
          final sw = Paint()
            ..color = Colors.white
            ..strokeWidth = 1.4
            ..strokeCap = StrokeCap.round;
          for (final p in [sp, sw]) {
            canvas.drawLine(Offset(c.dx - 4, c.dy), Offset(c.dx + 4, c.dy), p);
            if (maskBrushReveal) {
              canvas.drawLine(Offset(c.dx, c.dy - 4), Offset(c.dx, c.dy + 4), p);
            }
          }
        } else {
          canvas.drawCircle(c, 2.2, Paint()..color = Colors.black);
          canvas.drawCircle(c, 1.3, Paint()..color = activeColor);
        }
        break;

      case PsTool.eraser:
        // Scaled circular eraser outline with distinct coral/white contrast ring
        canvas.drawCircle(
          c,
          brushRadiusPx,
          Paint()
            ..color = Colors.black.withAlpha(200)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.8,
        );
        canvas.drawCircle(
          c,
          brushRadiusPx,
          Paint()
            ..color = const Color(0xFFFCA5A5)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
        _drawCrosshair(canvas, c, arm: 5.0, gap: 1.5);
        break;

      case PsTool.move:
        // Classic Photoshop arrow pointer + miniature 4-way move badge
        final arrow = Path()
          ..moveTo(c.dx, c.dy)
          ..lineTo(c.dx, c.dy + 15)
          ..lineTo(c.dx + 4.2, c.dy + 11.4)
          ..lineTo(c.dx + 9.5, c.dy + 11.4)
          ..close();
        canvas.drawPath(arrow, Paint()..color = Colors.black);
        canvas.drawPath(
          arrow,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3,
        );
        final mc = Offset(c.dx + 14, c.dy + 14);
        final mp = Paint()
          ..color = Colors.white
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round;
        final mb = Paint()
          ..color = Colors.black
          ..strokeWidth = 2.8
          ..strokeCap = StrokeCap.round;
        for (final p in [mb, mp]) {
          canvas.drawLine(Offset(mc.dx - 5, mc.dy), Offset(mc.dx + 5, mc.dy), p);
          canvas.drawLine(Offset(mc.dx, mc.dy - 5), Offset(mc.dx, mc.dy + 5), p);
        }
        break;

      case PsTool.marquee:
        _drawCrosshair(canvas, c, arm: 10.0, gap: 3.0);
        final badgeRect = Rect.fromLTWH(c.dx + 7, c.dy + 7, 10, 8);
        final bStroke = Paint()
          ..color = Colors.black
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4;
        final wStroke = Paint()
          ..color = const Color(0xFF22D3EE)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2;
        if (marqueeIsEllipse) {
          canvas.drawOval(badgeRect, bStroke);
          canvas.drawOval(badgeRect, wStroke);
        } else {
          canvas.drawRect(badgeRect, bStroke);
          canvas.drawRect(badgeRect, wStroke);
        }
        break;

      case PsTool.pen:
      case PsTool.curvature:
        // Fountain pen nib with ink point directly at hotspot `c`
        final nib = Path()
          ..moveTo(c.dx, c.dy)
          ..lineTo(c.dx + 12, c.dy + 6)
          ..lineTo(c.dx + 16, c.dy + 14)
          ..lineTo(c.dx + 12, c.dy + 17)
          ..lineTo(c.dx + 5, c.dy + 12)
          ..close();
        canvas.drawPath(nib, Paint()..color = Colors.white);
        canvas.drawPath(
          nib,
          Paint()
            ..color = Colors.black
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
        canvas.drawCircle(
          Offset(c.dx + 8, c.dy + 8),
          1.8,
          Paint()..color = Colors.black,
        );
        // Curvature Tool: curved spline arc badge beside nib
        if (tool == PsTool.curvature) {
          final arc = Path()
            ..moveTo(c.dx + 14, c.dy + 3)
            ..quadraticBezierTo(c.dx + 22, c.dy + 4, c.dx + 21, c.dy + 12);
          canvas.drawPath(
            arc,
            Paint()
              ..color = Colors.black
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3.0,
          );
          canvas.drawPath(
            arc,
            Paint()
              ..color = const Color(0xFFD8B4FE)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5,
          );
        }
        // Close-Path `○` circle badge when hovering over the starting anchor!
        if (penCloseHover) {
          final bc = Offset(c.dx + 20, c.dy + 18);
          canvas.drawCircle(
            bc,
            4.5,
            Paint()
              ..color = Colors.black
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3.0,
          );
          canvas.drawCircle(
            bc,
            4.5,
            Paint()
              ..color = const Color(0xFF4ADE80)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6,
          );
        }
        break;

      case PsTool.shape:
        _drawCrosshair(canvas, c, arm: 9.5, gap: 3.0);
        final sr = Rect.fromLTWH(c.dx + 7, c.dy + 7, 10, 10);
        final fillP = Paint()..color = activeColor;
        final outP = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2;
        if (shapeKind == 'circle') {
          canvas.drawOval(sr, fillP);
          canvas.drawOval(sr, outP);
        } else {
          final rr = RRect.fromRectAndRadius(
            sr,
            Radius.circular(shapeKind == 'rounded' ? 3 : 0),
          );
          canvas.drawRRect(rr, fillP);
          canvas.drawRRect(rr, outP);
        }
        break;

      case PsTool.gradient:
        _drawCrosshair(canvas, c, arm: 9.5, gap: 3.0);
        final gr = Rect.fromLTWH(c.dx + 7, c.dy + 8, 12, 8);
        canvas.drawRect(
          gr,
          Paint()
            ..shader = ui.Gradient.linear(
              gr.centerLeft,
              gr.centerRight,
              [activeColor, secondaryColor],
            ),
        );
        canvas.drawRect(
          gr,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
        break;

      case PsTool.text:
        // Photoshop-style I-beam text cursor inside subtle box
        final box = Rect.fromCenter(center: c, width: 16, height: 20);
        canvas.drawRect(
          box,
          Paint()
            ..color = Colors.black.withAlpha(130)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
        final ibBlack = Paint()
          ..color = Colors.black
          ..strokeWidth = 3.0
          ..strokeCap = StrokeCap.round;
        final ibWhite = Paint()
          ..color = Colors.white
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round;
        for (final p in [ibBlack, ibWhite]) {
          canvas.drawLine(Offset(c.dx, c.dy - 8), Offset(c.dx, c.dy + 8), p);
          canvas.drawLine(Offset(c.dx - 4, c.dy - 8), Offset(c.dx + 4, c.dy - 8), p);
          canvas.drawLine(Offset(c.dx - 4, c.dy + 8), Offset(c.dx + 4, c.dy + 8), p);
        }
        break;

      case PsTool.crop:
        // Interlocking crop brackets
        final cb = Paint()
          ..color = Colors.black
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.square;
        final cw = Paint()
          ..color = Colors.white
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.square;
        for (final p in [cb, cw]) {
          // Top-left L
          canvas.drawLine(Offset(c.dx - 8, c.dy - 3), Offset(c.dx + 5, c.dy - 3), p);
          canvas.drawLine(Offset(c.dx - 3, c.dy - 8), Offset(c.dx - 3, c.dy + 5), p);
          // Bottom-right L
          canvas.drawLine(Offset(c.dx - 5, c.dy + 3), Offset(c.dx + 8, c.dy + 3), p);
          canvas.drawLine(Offset(c.dx + 3, c.dy - 5), Offset(c.dx + 3, c.dy + 8), p);
        }
        break;

      case PsTool.eyedropper:
        // Angled pipette with exact sampling tip at hotspot `c`
        final tip = c;
        final bodyStart = Offset(c.dx + 4, c.dy - 4);
        final bodyEnd = Offset(c.dx + 13, c.dy - 13);
        canvas.drawLine(
          tip,
          bodyEnd,
          Paint()
            ..color = Colors.black
            ..strokeWidth = 5.0
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawLine(
          tip,
          bodyStart,
          Paint()
            ..color = Colors.white
            ..strokeWidth = 2.0
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawLine(
          bodyStart,
          bodyEnd,
          Paint()
            ..color = const Color(0xFF67E8F9)
            ..strokeWidth = 3.2
            ..strokeCap = StrokeCap.round,
        );
        // Active sampled color ring badge
        final swatchCenter = Offset(c.dx + 14, c.dy + 10);
        canvas.drawCircle(swatchCenter, 6, Paint()..color = activeColor);
        canvas.drawCircle(
          swatchCenter,
          6,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
        break;

      case PsTool.zoom:
        // Magnifying glass with (+) for Zoom In and (-) when holding Shift/Alt for Zoom Out!
        const double r = 8.5;
        final handleEnd = Offset(c.dx + 13, c.dy + 13);
        canvas.drawLine(
          Offset(c.dx + 6, c.dy + 6),
          handleEnd,
          Paint()
            ..color = Colors.black
            ..strokeWidth = 4.6
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawLine(
          Offset(c.dx + 6, c.dy + 6),
          handleEnd,
          Paint()
            ..color = Colors.white
            ..strokeWidth = 2.2
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawCircle(
          c,
          r,
          Paint()..color = const Color(0xFF0F172A).withAlpha(185),
        );
        canvas.drawCircle(
          c,
          r,
          Paint()
            ..color = Colors.black
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.0,
        );
        canvas.drawCircle(
          c,
          r,
          Paint()
            ..color = zoomOutMode
                ? const Color(0xFFFBBF24)
                : const Color(0xFF22D3EE)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
        final signP = Paint()
          ..color = Colors.white
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(c.dx - 4, c.dy), Offset(c.dx + 4, c.dy), signP);
        if (!zoomOutMode) {
          canvas.drawLine(Offset(c.dx, c.dy - 4), Offset(c.dx, c.dy + 4), signP);
        }
        break;

      case PsTool.hand:
        break;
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
  final ValueNotifier<Offset?> cursorNotifier;

  _PsRulerPainter({
    required this.isHorizontal,
    required this.docSize,
    required this.viewportSpan,
    required this.zoom,
    required this.panOffset,
    required this.cursorNotifier,
  }) : super(repaint: cursorNotifier);

  double _chooseStep(double z) {
    final raw = 80.0 / math.max(0.05, z);
    const steps = [10.0, 25.0, 50.0, 100.0, 200.0, 250.0, 500.0, 1000.0];
    for (final s in steps) {
      if (s >= raw) return s;
    }
    return 1000.0;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final majorStep = _chooseStep(zoom);
    final minorStep = majorStep / 5.0;

    final tickMajorP = Paint()
      ..color = Colors.white54
      ..strokeWidth = 1.0;
    final tickMinorP = Paint()
      ..color = Colors.white24
      ..strokeWidth = 0.8;

    // Document origin in viewport coordinates:
    final origin = (viewportSpan / 2.0) + panOffset - (docSize * zoom / 2.0);
    final span = isHorizontal ? size.width : size.height;

    final minDoc = ((-origin) / zoom / majorStep).floor() * majorStep;
    final maxDoc = ((span - origin) / zoom / majorStep).ceil() * majorStep;

    for (double d = minDoc; d <= maxDoc; d += minorStep) {
      final pos = origin + d * zoom;
      if (pos < -2 || pos > span + 2) continue;
      final isMajor = ((d / majorStep).round() * majorStep - d).abs() < 0.01;
      if (isHorizontal) {
        canvas.drawLine(
          Offset(pos, isMajor ? 5 : 13),
          Offset(pos, size.height),
          isMajor ? tickMajorP : tickMinorP,
        );
        if (isMajor) {
          final tp = TextPainter(
            text: TextSpan(
              text: '${d.round()}',
              style: const TextStyle(
                fontSize: 8.5,
                fontFamily: 'Consolas',
                color: Colors.white60,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, Offset(pos + 3, 2));
        }
      } else {
        canvas.drawLine(
          Offset(isMajor ? 5 : 13, pos),
          Offset(size.width, pos),
          isMajor ? tickMajorP : tickMinorP,
        );
        if (isMajor) {
          final tp = TextPainter(
            text: TextSpan(
              text: '${d.round()}',
              style: const TextStyle(
                fontSize: 8.0,
                fontFamily: 'Consolas',
                color: Colors.white60,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          canvas.save();
          canvas.translate(2, pos + tp.width + 3);
          canvas.rotate(-math.pi / 2);
          tp.paint(canvas, Offset.zero);
          canvas.restore();
        }
      }
    }

    // Live cyan mouse-position tracker line on the ruler!
    final rawCursor = cursorNotifier.value;
    final cursorPos = rawCursor == null
        ? null
        : (isHorizontal ? rawCursor.dx : rawCursor.dy);
    if (cursorPos != null && cursorPos >= 0 && cursorPos <= span) {
      final cp = Paint()
        ..color = const Color(0xFF22D3EE)
        ..strokeWidth = 1.6;
      if (isHorizontal) {
        canvas.drawLine(
          Offset(cursorPos, 0),
          Offset(cursorPos, size.height),
          cp,
        );
      } else {
        canvas.drawLine(
          Offset(0, cursorPos),
          Offset(size.width, cursorPos),
          cp,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PsRulerPainter old) =>
      old.docSize != docSize ||
      old.viewportSpan != viewportSpan ||
      old.zoom != zoom ||
      old.panOffset != panOffset;
}
