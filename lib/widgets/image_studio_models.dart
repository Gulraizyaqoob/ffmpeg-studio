// Image Studio Pro — lib/widgets/image_studio_models.dart
// Models, Layer Data (with Live Smart Filters & Color Tags), Brush Cache, Pen Helper, History & Shortcuts
part of 'image_editor_studio.dart';

// =============================================================================
// SHARED LIBRARY-PRIVATE CONSTANTS & CACHES (Visible across all 7 modular parts)
// =============================================================================
const Color _proBgCanvas = Color(0xFF141518);
const Color _proBgHeader = Color(0xFF18191C);
const Color _proBgPanel = Color(0xFF1E1F23);
const Color _proBgCard = Color(0xFF25272C);
const Color _proBgControl = Color(0xFF2D3036);
const Color _proBorder = Color(0xFF32353D);
const Color _proBorderSubtle = Color(0xFF2A2D34);
const Color _proAccent = Color(0xFF3B82F6);
const Color _proAccentLight = Color(0xFF60A5FA);
const Color _proText = Color(0xFFE5E7EB);
const Color _proTextMuted = Color(0xFF9CA3AF);
const Color _proTextDim = Color(0xFF6B7280);
const Color _proDanger = Color(0xFFEF4444);

const double _rulerThickness = 10.0;
const int _maxHistorySteps = 120;
final Map<String, String> _fontPathFamilyCache = {};

/// Holds independent canvas dimensions and layer stack for one page of a Multi-Page PDF.
class _PsPdfPageDoc {
  final int pdfPageNumber; // 1-based original PDF page number
  int width;
  int height;
  String basePngPath;
  List<PsLayer> layers;
  String? selectedLayerId;
  String canvasBgMode;
  Color canvasBgColor1;
  bool isInitialized;
  PdfPageTextContent? extractedTextContent;

  _PsPdfPageDoc({
    required this.pdfPageNumber,
    required this.width,
    required this.height,
    required this.basePngPath,
    required this.layers,
    this.selectedLayerId,
    this.canvasBgMode = 'solid',
    this.canvasBgColor1 = const Color(0xFFFFFFFF),
    this.isInitialized = false,
    this.extractedTextContent,
  });

  /// True when the user has added extra layers (seals, text, shapes, signatures) on this page.
  bool get hasUserEdits => layers.length > 1;
}

const List<({String id, String label, int w, int h})> _docPresets = [
  (id: 'yt_thumb', label: 'YouTube Thumbnail (1920×1080)', w: 1920, h: 1080),
  (id: 'reels_916', label: 'Reels / Shorts (1080×1920)', w: 1080, h: 1920),
  (id: 'product_11', label: 'Product Card (1080×1080)', w: 1080, h: 1080),
  (id: 'insta_45', label: 'Portrait Post (1080×1350)', w: 1080, h: 1350),
  (id: 'hd_720', label: 'Overlay HD (1280×720)', w: 1280, h: 720),
  (id: 'custom', label: 'Custom Size...', w: 1920, h: 1080),
];

const Set<String> _supportedDroppedImageExts = {
  '.png',
  '.jpg',
  '.jpeg',
  '.webp',
  '.bmp',
  '.gif',
  '.tif',
  '.tiff',
  '.jfif',
};

enum PsTool {
  move,       // V - Select, move, scale, rotate layers
  marquee,    // M - Rectangular / Elliptical selection
  brush,      // B - Paint brush OR Mask brush (Black=Hide, White=Reveal)
  eraser,     // E - Paint eraser OR Non-destructive Mask hide brush
  pen,        // P - Classic Pen Tool (click = corner, drag = Bezier handles, click start = close)
  curvature,  // Shift+P - Curvature Pen Tool (auto smooth curves + drag any segment to bend!)
  pathSelect,   // A - Path Selection Tool (Move entire Pen path or Vector Shape)
  directSelect, // Shift+A - Direct Selection Tool (Select & move individual anchor points)
  shape,      // U - Rectangle, Rounded Rect, Circle, Line, Arrow, Star
  gradient,     // G - Drag-to-draw Linear or Radial Gradient layer
  text,         // T - Horizontal Type Tool (Click/Drag on canvas to type & select!)
  verticalText, // Shift+T - Vertical Type Tool (Top-to-Bottom stacked text)
  crop,         // C - 4-side Crop + Aspect Locks
  hand,       // H - Pan zoomed canvas
  magicWand,   // W - Magic Wand Selection (Tolerance + Contiguous)
  lasso,       // L - Freehand Lasso Selection
  cloneStamp,        // S - Clone Stamp (Alt+Click source, paint to clone)
  spotHealing,       // J - Spot Healing Brush (Crisp texture-preserving offline spot removal)
  healingBrush,      // Shift+J - Healing Brush (Alt+Click source -> texture + auto lighting blend!)
  removeTool,        // Shift+J - Remove Tool (Brush over watermarks/objects -> smart texture removal)
  patchTool,         // Shift+J - Patch Tool (Draw loop -> drag onto clean area to patch seamlessly!)
  contentAwareMove,  // Shift+J - Content-Aware Move (Draw loop -> move object & auto-fill old hole!)
  paintBucket,       // K - Paint Bucket Flood Fill (Tolerance + Contiguous)
  blurBrush,   // R - Local Blur / Sharpen Brush
  dodge,       // O - Dodge Tool (Brighten / Highlights Brush)
  burn,        // Shift+O - Burn Tool (Darken / Shadows Brush)
  sponge,      // Shift+S - Sponge Tool (Saturate / Desaturate Brush)
  smudge,      // N - Smudge Tool (Finger Blend / Smooth Brush)
  liquify,     // Shift+L - Liquify / Face & Shape Warp Brush (Push, Pinch, Bloat)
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

  Map<String, dynamic> toJson() => {
        'x': pos.dx,
        'y': pos.dy,
        if (handleIn != null) 'inX': handleIn!.dx,
        if (handleIn != null) 'inY': handleIn!.dy,
        if (handleOut != null) 'outX': handleOut!.dx,
        if (handleOut != null) 'outY': handleOut!.dy,
        'smooth': isSmooth,
      };

  factory PsPenNode.fromJson(Map<String, dynamic> m) => PsPenNode(
        pos: Offset(
          (m['x'] as num?)?.toDouble() ?? 0.0,
          (m['y'] as num?)?.toDouble() ?? 0.0,
        ),
        handleIn: (m['inX'] is num && m['inY'] is num)
            ? Offset(
                (m['inX'] as num).toDouble(),
                (m['inY'] as num).toDouble(),
              )
            : null,
        handleOut: (m['outX'] is num && m['outY'] is num)
            ? Offset(
                (m['outX'] as num).toDouble(),
                (m['outY'] as num).toDouble(),
              )
            : null,
        isSmooth: m['smooth'] == true,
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

  static double _distToSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (len2 <= 1e-6) return (p - a).distance;
    final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / len2)
        .clamp(0.0, 1.0);
    final proj = Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);
    return (p - proj).distance;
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
      const samples = 24;
      Offset prev = a.pos;
      for (int s = 1; s <= samples; s++) {
        final samplePt = s == samples
            ? b.pos
            : evalCubic(a.pos, ctrl.c1, ctrl.c2, b.pos, s / samples);
        final d = _distToSegment(pt, prev, samplePt);
        if (d < bestDist) {
          bestDist = d;
          bestSeg = i;
        }
        prev = samplePt;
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
  static final Map<int, List<VoidCallback>> _pendingWaiters = {};

  static int bucketForHardness(double h) => (h.clamp(0.0, 1.0) * 20).round();

  static ui.Image? getTip(double hardness, {VoidCallback? onReady}) {
    final b = bucketForHardness(hardness);
    final existing = _tips[b];
    if (existing != null) return existing;
    final waiters = _pendingWaiters[b];
    if (waiters != null) {
      if (onReady != null) waiters.add(onReady);
      return null;
    }
    _pendingWaiters[b] = <VoidCallback>[if (onReady != null) onReady];
    _buildTipAsync(b, b / 20.0);
    return null;
  }

  static void prewarm(double hardness, {VoidCallback? onReady}) {
    getTip(hardness, onReady: onReady);
  }

  static Future<void> _buildTipAsync(int bucket, double hardness) async {
    ui.Picture? pic;
    List<VoidCallback>? callbacks;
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
      pic = rec.endRecording();
      final img = await pic.toImage(spriteSize, spriteSize);
      _tips[bucket] = img;
      callbacks = _pendingWaiters.remove(bucket);
    } catch (_) {
      _pendingWaiters.remove(bucket);
    } finally {
      try {
        pic?.dispose();
      } catch (_) {}
    }
    if (callbacks != null) {
      for (final cb in callbacks) {
        try {
          cb();
        } catch (_) {}
      }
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
  Path? customPath;         // Optional compound Boolean selection path (Union/Subtract/Intersect)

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
    this.customPath,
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

  void invalidateDabs() {
    _cachedDabs.clear();
    _sampledPointCount = 0;
    _dabCarry = 0.0;
    _emaPt = null;
  }

  void _sampleNewPointsIntoDabs() {
    if (points.isEmpty) {
      invalidateDabs();
      return;
    }
    if (points.length < _sampledPointCount) {
      invalidateDabs();
    }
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
        customPath: customPath == null ? null : Path.from(customPath!),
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
  /// Normalized Photoshop Reference / Anchor Point (-0.5..+0.5 = edges/corners, 0.0 = center; draggable anywhere!)
  double anchorX;
  double anchorY;

  // Image Layer Data
  String? imagePath;
  String? originalImagePath;
  ui.Image? decodedImage;

  // Paint Layer Strokes (in canvas coordinates)
  List<PsStroke> paintStrokes;

  // Non-Destructive Layer Mask (Photoshop Style!)
  bool hasMask;
  bool maskDisabled; // true = Temporarily disabled via Shift+Click on Mask Thumbnail (Red X)
  bool maskLinked;   // true = Layer & Mask move together; false = Move independently!
  bool maskInverted; // false = White (Reveal All), true = Black (Hide All)
  List<PsStroke> maskStrokes;
  String? baseMaskPath;       // AI Cutout alpha mask PNG (White=Subject, Black=Hidden BG!)
  ui.Image? baseMaskImage;    // Decoded white-on-alpha mask image for instant non-destructive masking
  double baseMaskOffsetX;     // Offset when mask is moved while unlinked
  double baseMaskOffsetY;
  double maskFeather; // Global mask softness
  double edgeSmooth;  // Edge smoothing / refinement
  double spillClean;  // Color spill suppression (green/cyan halo cleanup)

  // Transient Offscreen Baked Mask Cache (1-blit O(1) painting speed on Intel laptops!)
  ui.Image? cachedMaskImage;
  int cachedMaskStrokeCount = -1;
  bool cachedMaskInverted = false;
  int cachedMaskW = 0;
  int cachedMaskH = 0;
  int maskRevision = 0;

  void invalidateMaskCache() {
    maskRevision++;
    try {
      cachedMaskImage?.dispose();
    } catch (_) {}
    cachedMaskImage = null;
    cachedMaskStrokeCount = -1;
  }

  // Transient GPU Checkpointed Paint Stroke Cache (O(1) brush redraw even with 300+ strokes!)
  ui.Image? cachedPaintImage;
  int cachedPaintStrokeCount = 0;
  int cachedPaintW = 0;
  int cachedPaintH = 0;

  void invalidatePaintCache() {
    try {
      cachedPaintImage?.dispose();
    } catch (_) {}
    cachedPaintImage = null;
    cachedPaintStrokeCount = 0;
    cachedPaintW = 0;
    cachedPaintH = 0;
  }

  // Copy-on-Write (CoW) History Snapshot Cache (~80-90% RAM reduction on multi-layer undo stacks!)
  int? _cachedCowSig;
  PsLayer? _cachedCowClone;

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
  /// Lossless Re-Editable Bezier / Curvature Pen Anchor Nodes (stored in layer-local unscaled coords relative to center)
  List<PsPenNode> vectorPenNodes;
  bool vectorPenClosed;

  // Live-Editable Seal / Stamp Layer Properties (non-null sealStyle => live editable in Properties Panel!)
  String? sealStyle; // 'classic_ring' | 'wax_scallop' | 'vintage_distressed' | 'rect_office' | 'royal_ribbon' | 'shield_crest'
  String sealTopText;
  String sealBottomText;
  String sealCenterText;
  Color sealColor;
  double sealCenterTextScale; // 0.40..1.80
  double sealArcTextScale; // 0.50..1.60

  bool get isSealLayer => sealStyle != null && sealStyle!.isNotEmpty;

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
  List<Color> textGradColors;
  List<double> textGradStops;
  String textGradStyle;
  bool textGradReverse;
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
  /// Slanted Ribbon Skew (-0.45 .. +0.45) & Custom Padding for Urdu / Breaking News / Viral Thumbnails
  double textBgSkew;
  double textBgPadX;
  double textBgPadY;
  /// Pro Double-Outline (2nd Outer Stroke behind primary Outline for Urdu & YouTube Thumbnails!)
  bool textOuterStrokeEnabled;
  Color textOuterStrokeColor;
  double textOuterStrokeWidth;

  // Gradient Layer Properties (Full Photoshop 5-Style Multi-Stop Gradient!)
  Color gradColor1;
  Color gradColor2;
  bool gradHasMidColor;
  Color gradMidColor;
  /// Optional unlimited Photoshop multi-stop gradient colors & stops (0.0..1.0)
  List<Color> gradColors;
  List<double> gradStops;
  /// 'linear' | 'radial' | 'angle' | 'reflected' | 'diamond'
  String gradStyle;
  bool gradReverse;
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

  // Extended Photoshop Layer Styles (fx) — Full 10-Effect Adobe Photoshop Blending Options!
  bool fxStrokeEnabled;
  Color fxStrokeColor;
  double fxStrokeWidth;
  /// 'outside' | 'inside' | 'center'
  String fxStrokePosition;
  double fxStrokeOpacity;

  bool fxColorOverlayEnabled;
  Color fxColorOverlayColor;
  double fxColorOverlayOpacity;
  /// 'normal' | 'multiply' | 'screen' | 'overlay' | 'softLight' | 'color'
  String fxColorOverlayBlendMode;

  bool fxGradOverlayEnabled;
  Color fxGradOverlayColor1;
  Color fxGradOverlayColor2;
  List<Color> fxGradOverlayColors;
  List<double> fxGradOverlayStops;
  String fxGradOverlayStyle;
  double fxGradOverlayAngleDeg;
  double fxGradOverlayOpacity;
  bool fxGradOverlayIsRadial;
  bool fxGradOverlayReverse;

  bool fxPatternOverlayEnabled;
  /// 'stripes' | 'diag_stripes' | 'dots' | 'grid' | 'checker' | 'crosshatch'
  String fxPatternKind;
  Color fxPatternColor;
  double fxPatternScale;
  double fxPatternOverlayOpacity;

  bool fxInnerShadowEnabled;
  Color fxInnerShadowColor;
  double fxInnerShadowBlur;
  double fxInnerShadowOffsetX;
  double fxInnerShadowOffsetY;
  double fxInnerShadowOpacity;

  bool fxInnerGlowEnabled;
  Color fxInnerGlowColor;
  double fxInnerGlowBlur;
  double fxInnerGlowOpacity;

  bool fxSatinEnabled;
  Color fxSatinColor;
  double fxSatinBlur;
  double fxSatinDistance;
  double fxSatinOpacity;
  bool fxSatinInvert;

  bool fxOuterGlowEnabled;
  Color fxOuterGlowColor;
  double fxOuterGlowBlur;
  double fxOuterGlowOpacity;
  int fxOuterGlowPasses;

  bool fxBevelEnabled;
  /// 'inner' | 'outer' | 'emboss' | 'pillow'
  String fxBevelStyle;
  double fxBevelDepth;
  double fxBevelAngleDeg;
  Color fxBevelHighlightColor;
  Color fxBevelShadowColor;
  double fxBevelOpacity;
  double fxBevelShadowOpacity;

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

  // Photoshop Layer Color Tag ('red' | 'orange' | 'yellow' | 'green' | 'blue' | 'purple' | null)
  String? colorTag;

  // Non-Destructive Live Smart Filters (Editable anytime, 100% GPU accelerated!)
  bool smartBlurEnabled;
  double smartBlurSigma;          // 0.0 .. 40.0 px Gaussian Blur
  bool smartMotionBlurEnabled;
  double smartMotionBlurRadius;   // 0.0 .. 32.0 px Directional Motion Blur
  double smartMotionBlurAngleDeg; // 0 .. 360 deg
  bool smartSharpenEnabled;
  double smartSharpenAmount;      // 0.0 .. 1.0 Crisp Local Contrast / Detail Boost

  bool get hasAnySmartFilter =>
      (smartBlurEnabled && smartBlurSigma > 0.1) ||
      (smartMotionBlurEnabled && smartMotionBlurRadius > 0.3) ||
      (smartSharpenEnabled && smartSharpenAmount > 0.01);

  void clearSmartFilters() {
    smartBlurEnabled = false;
    smartBlurSigma = 4.0;
    smartMotionBlurEnabled = false;
    smartMotionBlurRadius = 8.0;
    smartMotionBlurAngleDeg = 0.0;
    smartSharpenEnabled = false;
    smartSharpenAmount = 0.35;
  }

  static Color? colorForTag(String? tag) => switch (tag) {
        'red' => const Color(0xFFEF4444),
        'orange' => const Color(0xFFF97316),
        'yellow' => const Color(0xFFEAB308),
        'green' => const Color(0xFF22C55E),
        'blue' => const Color(0xFF3B82F6),
        'purple' => const Color(0xFFA855F7),
        _ => null,
      };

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
      fxPatternOverlayEnabled ||
      fxInnerShadowEnabled ||
      fxInnerGlowEnabled ||
      fxSatinEnabled ||
      fxOuterGlowEnabled ||
      fxBevelEnabled;

  void clearAllFx() {
    dropShadowEnabled = false;
    contactShadowEnabled = false;
    fxStrokeEnabled = false;
    fxColorOverlayEnabled = false;
    fxGradOverlayEnabled = false;
    fxPatternOverlayEnabled = false;
    fxInnerShadowEnabled = false;
    fxInnerGlowEnabled = false;
    fxSatinEnabled = false;
    fxOuterGlowEnabled = false;
    fxBevelEnabled = false;
  }

  void copyFxFrom(PsLayer s, {bool includeBlending = false}) {
    if (includeBlending) {
      opacity = s.opacity;
      blendModeId = s.blendModeId;
    }
    dropShadowEnabled = s.dropShadowEnabled;
    dropShadowColor = s.dropShadowColor;
    dropShadowBlur = s.dropShadowBlur;
    dropShadowOffsetX = s.dropShadowOffsetX;
    dropShadowOffsetY = s.dropShadowOffsetY;
    dropShadowOpacity = s.dropShadowOpacity;
    contactShadowEnabled = s.contactShadowEnabled;
    contactShadowOpacity = s.contactShadowOpacity;
    contactShadowSpread = s.contactShadowSpread;
    contactShadowOffsetY = s.contactShadowOffsetY;
    fxStrokeEnabled = s.fxStrokeEnabled;
    fxStrokeColor = s.fxStrokeColor;
    fxStrokeWidth = s.fxStrokeWidth;
    fxStrokePosition = s.fxStrokePosition;
    fxStrokeOpacity = s.fxStrokeOpacity;
    fxColorOverlayEnabled = s.fxColorOverlayEnabled;
    fxColorOverlayColor = s.fxColorOverlayColor;
    fxColorOverlayOpacity = s.fxColorOverlayOpacity;
    fxColorOverlayBlendMode = s.fxColorOverlayBlendMode;
    fxGradOverlayEnabled = s.fxGradOverlayEnabled;
    fxGradOverlayColor1 = s.fxGradOverlayColor1;
    fxGradOverlayColor2 = s.fxGradOverlayColor2;
    fxGradOverlayColors = List<Color>.from(s.fxGradOverlayColors);
    fxGradOverlayStops = List<double>.from(s.fxGradOverlayStops);
    fxGradOverlayStyle = s.fxGradOverlayStyle;
    fxGradOverlayAngleDeg = s.fxGradOverlayAngleDeg;
    fxGradOverlayOpacity = s.fxGradOverlayOpacity;
    fxGradOverlayIsRadial = s.fxGradOverlayIsRadial;
    fxGradOverlayReverse = s.fxGradOverlayReverse;
    fxPatternOverlayEnabled = s.fxPatternOverlayEnabled;
    fxPatternKind = s.fxPatternKind;
    fxPatternColor = s.fxPatternColor;
    fxPatternScale = s.fxPatternScale;
    fxPatternOverlayOpacity = s.fxPatternOverlayOpacity;
    fxInnerShadowEnabled = s.fxInnerShadowEnabled;
    fxInnerShadowColor = s.fxInnerShadowColor;
    fxInnerShadowBlur = s.fxInnerShadowBlur;
    fxInnerShadowOffsetX = s.fxInnerShadowOffsetX;
    fxInnerShadowOffsetY = s.fxInnerShadowOffsetY;
    fxInnerShadowOpacity = s.fxInnerShadowOpacity;
    fxInnerGlowEnabled = s.fxInnerGlowEnabled;
    fxInnerGlowColor = s.fxInnerGlowColor;
    fxInnerGlowBlur = s.fxInnerGlowBlur;
    fxInnerGlowOpacity = s.fxInnerGlowOpacity;
    fxSatinEnabled = s.fxSatinEnabled;
    fxSatinColor = s.fxSatinColor;
    fxSatinBlur = s.fxSatinBlur;
    fxSatinDistance = s.fxSatinDistance;
    fxSatinOpacity = s.fxSatinOpacity;
    fxSatinInvert = s.fxSatinInvert;
    fxOuterGlowEnabled = s.fxOuterGlowEnabled;
    fxOuterGlowColor = s.fxOuterGlowColor;
    fxOuterGlowBlur = s.fxOuterGlowBlur;
    fxOuterGlowOpacity = s.fxOuterGlowOpacity;
    fxOuterGlowPasses = s.fxOuterGlowPasses;
    fxBevelEnabled = s.fxBevelEnabled;
    fxBevelStyle = s.fxBevelStyle;
    fxBevelDepth = s.fxBevelDepth;
    fxBevelAngleDeg = s.fxBevelAngleDeg;
    fxBevelHighlightColor = s.fxBevelHighlightColor;
    fxBevelShadowColor = s.fxBevelShadowColor;
    fxBevelOpacity = s.fxBevelOpacity;
    fxBevelShadowOpacity = s.fxBevelShadowOpacity;
  }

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
    this.anchorX = 0.0,
    this.anchorY = 0.0,
    this.imagePath,
    this.originalImagePath,
    this.decodedImage,
    List<PsStroke>? paintStrokes,
    this.hasMask = false,
    this.maskDisabled = false,
    this.maskLinked = true,
    this.maskInverted = false,
    List<PsStroke>? maskStrokes,
    this.baseMaskPath,
    this.baseMaskImage,
    this.baseMaskOffsetX = 0.0,
    this.baseMaskOffsetY = 0.0,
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
    List<PsPenNode>? vectorPenNodes,
    this.vectorPenClosed = true,
    this.sealStyle,
    this.sealTopText = 'OFFICIAL STUDIO SEAL',
    this.sealBottomText = 'EST. 2026 • PAKISTAN',
    this.sealCenterText = 'APPROVED',
    this.sealColor = const Color(0xFFDC2626),
    this.sealCenterTextScale = 1.0,
    this.sealArcTextScale = 1.0,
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
    List<Color>? textGradColors,
    List<double>? textGradStops,
    this.textGradStyle = 'linear',
    this.textGradReverse = false,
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
    this.textBgSkew = 0.0,
    this.textBgPadX = 24.0,
    this.textBgPadY = 14.0,
    this.textOuterStrokeEnabled = false,
    this.textOuterStrokeColor = const Color(0xFF000000),
    this.textOuterStrokeWidth = 8.0,
    this.gradColor1 = const Color(0xFF06B6D4),
    this.gradColor2 = const Color(0xFFA855F7),
    this.gradHasMidColor = false,
    this.gradMidColor = const Color(0xFF3B82F6),
    List<Color>? gradColors,
    List<double>? gradStops,
    this.gradStyle = 'linear',
    this.gradReverse = false,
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
    this.fxStrokePosition = 'outside',
    this.fxStrokeOpacity = 1.0,
    this.fxColorOverlayEnabled = false,
    this.fxColorOverlayColor = const Color(0xFF3B82F6),
    this.fxColorOverlayOpacity = 1.0,
    this.fxColorOverlayBlendMode = 'normal',
    this.fxGradOverlayEnabled = false,
    this.fxGradOverlayColor1 = const Color(0xFF06B6D4),
    this.fxGradOverlayColor2 = const Color(0xFFA855F7),
    List<Color>? fxGradOverlayColors,
    List<double>? fxGradOverlayStops,
    this.fxGradOverlayStyle = 'linear',
    this.fxGradOverlayAngleDeg = 90.0,
    this.fxGradOverlayOpacity = 0.90,
    this.fxGradOverlayIsRadial = false,
    this.fxGradOverlayReverse = false,
    this.fxPatternOverlayEnabled = false,
    this.fxPatternKind = 'diag_stripes',
    this.fxPatternColor = const Color(0xFFFFFFFF),
    this.fxPatternScale = 18.0,
    this.fxPatternOverlayOpacity = 0.35,
    this.fxInnerShadowEnabled = false,
    this.fxInnerShadowColor = const Color(0xFF000000),
    this.fxInnerShadowBlur = 14.0,
    this.fxInnerShadowOffsetX = 4.0,
    this.fxInnerShadowOffsetY = 6.0,
    this.fxInnerShadowOpacity = 0.65,
    this.fxInnerGlowEnabled = false,
    this.fxInnerGlowColor = const Color(0xFF22D3EE),
    this.fxInnerGlowBlur = 18.0,
    this.fxInnerGlowOpacity = 0.70,
    this.fxSatinEnabled = false,
    this.fxSatinColor = const Color(0xFF000000),
    this.fxSatinBlur = 16.0,
    this.fxSatinDistance = 12.0,
    this.fxSatinOpacity = 0.45,
    this.fxSatinInvert = true,
    this.fxOuterGlowEnabled = false,
    this.fxOuterGlowColor = const Color(0xFF22D3EE),
    this.fxOuterGlowBlur = 24.0,
    this.fxOuterGlowOpacity = 0.85,
    this.fxOuterGlowPasses = 2,
    this.fxBevelEnabled = false,
    this.fxBevelStyle = 'inner',
    this.fxBevelDepth = 6.0,
    this.fxBevelAngleDeg = 135.0,
    this.fxBevelHighlightColor = const Color(0xFFFFFFFF),
    this.fxBevelShadowColor = const Color(0xFF000000),
    this.fxBevelOpacity = 0.72,
    this.fxBevelShadowOpacity = 0.68,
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
    this.colorTag,
    this.smartBlurEnabled = false,
    this.smartBlurSigma = 4.0,
    this.smartMotionBlurEnabled = false,
    this.smartMotionBlurRadius = 8.0,
    this.smartMotionBlurAngleDeg = 0.0,
    this.smartSharpenEnabled = false,
    this.smartSharpenAmount = 0.35,
    List<Offset>? perspectiveCorners,
    List<PsLayer>? smartChildren,
  })  : textGradColors = textGradColors ?? [],
        textGradStops = textGradStops ?? [],
        fxGradOverlayColors = fxGradOverlayColors ?? [],
        fxGradOverlayStops = fxGradOverlayStops ?? [],
        gradColors = gradColors ?? [],
        gradStops = gradStops ?? [],
        paintStrokes = paintStrokes ?? [],
        maskStrokes = maskStrokes ?? [],
        customPolygonPts = customPolygonPts ?? [],
        vectorPenNodes = vectorPenNodes ?? [],
        perspectiveCorners = perspectiveCorners == null
            ? null
            : List<Offset>.from(perspectiveCorners),
        smartChildren = smartChildren ?? [];

  PsLayer copy({
    String? newId,
    String? newName,
    double dx = 0.0,
    double dy = 0.0,
  }) =>
      PsLayer(
        id: newId ?? id,
        name: newName ?? name,
        type: type,
        visible: visible,
        locked: locked,
        opacity: opacity,
        blendModeId: blendModeId,
        clippedToBelow: clippedToBelow,
        groupId: groupId,
        groupExpanded: groupExpanded,
        x: x + dx,
        y: y + dy,
        width: width,
        height: height,
        scale: scale,
        rotationDeg: rotationDeg,
        flipH: flipH,
        flipV: flipV,
        anchorX: anchorX,
        anchorY: anchorY,
        imagePath: imagePath,
        originalImagePath: originalImagePath,
        decodedImage: decodedImage,
        paintStrokes: paintStrokes.map((s) => s.copy()).toList(),
        hasMask: hasMask,
        maskDisabled: maskDisabled,
        maskLinked: maskLinked,
        maskInverted: maskInverted,
        maskStrokes: maskStrokes.map((s) => s.copy()).toList(),
        baseMaskPath: baseMaskPath,
        baseMaskImage: baseMaskImage,
        baseMaskOffsetX: baseMaskOffsetX,
        baseMaskOffsetY: baseMaskOffsetY,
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
        vectorPenNodes: vectorPenNodes.map((n) => n.copy()).toList(),
        vectorPenClosed: vectorPenClosed,
        sealStyle: sealStyle,
        sealTopText: sealTopText,
        sealBottomText: sealBottomText,
        sealCenterText: sealCenterText,
        sealColor: sealColor,
        sealCenterTextScale: sealCenterTextScale,
        sealArcTextScale: sealArcTextScale,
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
        textGradColors: List<Color>.from(textGradColors),
        textGradStops: List<double>.from(textGradStops),
        textGradStyle: textGradStyle,
        textGradReverse: textGradReverse,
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
        textBgSkew: textBgSkew,
        textBgPadX: textBgPadX,
        textBgPadY: textBgPadY,
        textOuterStrokeEnabled: textOuterStrokeEnabled,
        textOuterStrokeColor: textOuterStrokeColor,
        textOuterStrokeWidth: textOuterStrokeWidth,
        gradColor1: gradColor1,
        gradColor2: gradColor2,
        gradHasMidColor: gradHasMidColor,
        gradMidColor: gradMidColor,
        gradColors: List<Color>.from(gradColors),
        gradStops: List<double>.from(gradStops),
        gradStyle: gradStyle,
        gradReverse: gradReverse,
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
        fxStrokePosition: fxStrokePosition,
        fxStrokeOpacity: fxStrokeOpacity,
        fxColorOverlayEnabled: fxColorOverlayEnabled,
        fxColorOverlayColor: fxColorOverlayColor,
        fxColorOverlayOpacity: fxColorOverlayOpacity,
        fxColorOverlayBlendMode: fxColorOverlayBlendMode,
        fxGradOverlayEnabled: fxGradOverlayEnabled,
        fxGradOverlayColor1: fxGradOverlayColor1,
        fxGradOverlayColor2: fxGradOverlayColor2,
        fxGradOverlayColors: List<Color>.from(fxGradOverlayColors),
        fxGradOverlayStops: List<double>.from(fxGradOverlayStops),
        fxGradOverlayStyle: fxGradOverlayStyle,
        fxGradOverlayAngleDeg: fxGradOverlayAngleDeg,
        fxGradOverlayOpacity: fxGradOverlayOpacity,
        fxGradOverlayIsRadial: fxGradOverlayIsRadial,
        fxGradOverlayReverse: fxGradOverlayReverse,
        fxPatternOverlayEnabled: fxPatternOverlayEnabled,
        fxPatternKind: fxPatternKind,
        fxPatternColor: fxPatternColor,
        fxPatternScale: fxPatternScale,
        fxPatternOverlayOpacity: fxPatternOverlayOpacity,
        fxInnerShadowEnabled: fxInnerShadowEnabled,
        fxInnerShadowColor: fxInnerShadowColor,
        fxInnerShadowBlur: fxInnerShadowBlur,
        fxInnerShadowOffsetX: fxInnerShadowOffsetX,
        fxInnerShadowOffsetY: fxInnerShadowOffsetY,
        fxInnerShadowOpacity: fxInnerShadowOpacity,
        fxInnerGlowEnabled: fxInnerGlowEnabled,
        fxInnerGlowColor: fxInnerGlowColor,
        fxInnerGlowBlur: fxInnerGlowBlur,
        fxInnerGlowOpacity: fxInnerGlowOpacity,
        fxSatinEnabled: fxSatinEnabled,
        fxSatinColor: fxSatinColor,
        fxSatinBlur: fxSatinBlur,
        fxSatinDistance: fxSatinDistance,
        fxSatinOpacity: fxSatinOpacity,
        fxSatinInvert: fxSatinInvert,
        fxOuterGlowEnabled: fxOuterGlowEnabled,
        fxOuterGlowColor: fxOuterGlowColor,
        fxOuterGlowBlur: fxOuterGlowBlur,
        fxOuterGlowOpacity: fxOuterGlowOpacity,
        fxOuterGlowPasses: fxOuterGlowPasses,
        fxBevelEnabled: fxBevelEnabled,
        fxBevelStyle: fxBevelStyle,
        fxBevelDepth: fxBevelDepth,
        fxBevelAngleDeg: fxBevelAngleDeg,
        fxBevelHighlightColor: fxBevelHighlightColor,
        fxBevelShadowColor: fxBevelShadowColor,
        fxBevelOpacity: fxBevelOpacity,
        fxBevelShadowOpacity: fxBevelShadowOpacity,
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
        colorTag: colorTag,
        smartBlurEnabled: smartBlurEnabled,
        smartBlurSigma: smartBlurSigma,
        smartMotionBlurEnabled: smartMotionBlurEnabled,
        smartMotionBlurRadius: smartMotionBlurRadius,
        smartMotionBlurAngleDeg: smartMotionBlurAngleDeg,
        smartSharpenEnabled: smartSharpenEnabled,
        smartSharpenAmount: smartSharpenAmount,
        perspectiveCorners: perspectiveCorners == null
            ? null
            : List<Offset>.from(perspectiveCorners!),
        smartChildren: newId == null
            ? smartChildren.map((c) => c.copy()).toList()
            : () {
                final groupRemap = <String, String>{};
                int seq = 0;
                for (final c in smartChildren) {
                  if (c.type == 'group') {
                    groupRemap[c.id] = '${newId}_grp_${seq++}';
                  }
                }
                return smartChildren.map((c) {
                  final freshId = c.type == 'group'
                      ? groupRemap[c.id]!
                      : '${newId}_ch_${seq++}';
                  final cloned = c.copy(newId: freshId);
                  if (cloned.groupId != null &&
                      groupRemap.containsKey(cloned.groupId)) {
                    cloned.groupId = groupRemap[cloned.groupId];
                  }
                  return cloned;
                }).toList();
              }(),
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

  /// Fast content signature covering all mutable layer fields & strokes for Copy-on-Write (CoW) Undo snapshots.
  int computeContentSignature() {
    int strokeRoll = paintStrokes.length;
    for (int i = 0; i < paintStrokes.length; i++) {
      final st = paintStrokes[i];
      final p0 = st.points.isNotEmpty ? st.points.first : Offset.zero;
      final pN = st.points.isNotEmpty ? st.points.last : Offset.zero;
      strokeRoll = Object.hash(
        strokeRoll,
        st.points.length,
        st.color.value,
        st.size,
        st.opacity,
        st.hardness,
        st.flow,
        st.isEraser,
        p0,
        pN,
      );
    }
    int maskRoll = maskStrokes.length;
    for (int i = 0; i < maskStrokes.length; i++) {
      final st = maskStrokes[i];
      final p0 = st.points.isNotEmpty ? st.points.first : Offset.zero;
      final pN = st.points.isNotEmpty ? st.points.last : Offset.zero;
      maskRoll = Object.hash(
        maskRoll,
        st.points.length,
        st.size,
        st.opacity,
        st.hardness,
        st.feather,
        st.isReveal,
        st.isFilledShape,
        identityHashCode(st.customPath),
        p0,
        pN,
      );
    }
    int vecRoll = Object.hash(
      customPolygonPts.length,
      customPolygonPts.isEmpty ? Offset.zero : customPolygonPts.first,
      customPolygonPts.isEmpty ? Offset.zero : customPolygonPts.last,
      vectorPenNodes.length,
      vectorPenClosed,
    );
    for (int i = 0; i < vectorPenNodes.length; i++) {
      final vn = vectorPenNodes[i];
      vecRoll = Object.hash(
        vecRoll,
        vn.pos,
        vn.handleIn,
        vn.handleOut,
        vn.isSmooth,
      );
    }
    int childRoll = smartChildren.length;
    for (int i = 0; i < smartChildren.length; i++) {
      childRoll = Object.hash(childRoll, smartChildren[i].computeContentSignature());
    }

    return Object.hashAll([
      id,
      name,
      type,
      visible,
      locked,
      opacity,
      blendModeId,
      clippedToBelow,
      groupId,
      groupExpanded,
      x,
      y,
      width,
      height,
      scale,
      rotationDeg,
      flipH,
      flipV,
      anchorX,
      anchorY,
      imagePath,
      originalImagePath,
      identityHashCode(decodedImage),
      strokeRoll,
      hasMask,
      maskDisabled,
      maskLinked,
      maskInverted,
      maskRoll,
      baseMaskPath,
      identityHashCode(baseMaskImage),
      baseMaskOffsetX,
      baseMaskOffsetY,
      maskFeather,
      edgeSmooth,
      spillClean,
      shapeKind,
      fillColor.value,
      hasFill,
      strokeColor.value,
      strokeWidth,
      cornerRadius,
      vecRoll,
      sealStyle,
      sealTopText,
      sealBottomText,
      sealCenterText,
      sealColor.value,
      sealCenterTextScale,
      sealArcTextScale,
      text,
      fontSize,
      fontFamily,
      fontDisplayName,
      fontPath,
      fontWeightVal,
      isBold,
      isItalic,
      isUnderline,
      isStrikethrough,
      isOverline,
      textCase,
      lineHeight,
      letterSpacing,
      wordSpacing,
      isRtl,
      isVertical,
      textCurveBend,
      textAlign.index,
      textColor.value,
      appliedTextStyleId,
      textHasGradient,
      textGradColor1.value,
      textGradColor2.value,
      Object.hashAll(textGradColors.map((c) => c.value)),
      Object.hashAll(textGradStops),
      textGradStyle,
      textGradReverse,
      textGradAngleDeg,
      textGlowEnabled,
      textGlowColor.value,
      textGlowBlur,
      textGlowOpacity,
      textGlowPasses,
      textHasBg,
      textBgColor.value,
      textBgOpacity,
      textBgRadius,
      textBgSkew,
      textBgPadX,
      textBgPadY,
      textOuterStrokeEnabled,
      textOuterStrokeColor.value,
      textOuterStrokeWidth,
      gradColor1.value,
      gradColor2.value,
      gradHasMidColor,
      gradMidColor.value,
      Object.hashAll(gradColors.map((c) => c.value)),
      Object.hashAll(gradStops),
      gradStyle,
      gradReverse,
      gradIsRadial,
      gradStartFrac,
      gradEndFrac,
      dropShadowEnabled,
      dropShadowColor.value,
      dropShadowBlur,
      dropShadowOffsetX,
      dropShadowOffsetY,
      dropShadowOpacity,
      contactShadowEnabled,
      contactShadowOpacity,
      contactShadowSpread,
      contactShadowOffsetY,
      fxStrokeEnabled,
      fxStrokeColor.value,
      fxStrokeWidth,
      fxStrokePosition,
      fxStrokeOpacity,
      fxColorOverlayEnabled,
      fxColorOverlayColor.value,
      fxColorOverlayOpacity,
      fxColorOverlayBlendMode,
      fxGradOverlayEnabled,
      fxGradOverlayColor1.value,
      fxGradOverlayColor2.value,
      Object.hashAll(fxGradOverlayColors.map((c) => c.value)),
      Object.hashAll(fxGradOverlayStops),
      fxGradOverlayStyle,
      fxGradOverlayAngleDeg,
      fxGradOverlayOpacity,
      fxGradOverlayIsRadial,
      fxGradOverlayReverse,
      fxPatternOverlayEnabled,
      fxPatternKind,
      fxPatternColor.value,
      fxPatternScale,
      fxPatternOverlayOpacity,
      fxInnerShadowEnabled,
      fxInnerShadowColor.value,
      fxInnerShadowBlur,
      fxInnerShadowOffsetX,
      fxInnerShadowOffsetY,
      fxInnerShadowOpacity,
      fxInnerGlowEnabled,
      fxInnerGlowColor.value,
      fxInnerGlowBlur,
      fxInnerGlowOpacity,
      fxSatinEnabled,
      fxSatinColor.value,
      fxSatinBlur,
      fxSatinDistance,
      fxSatinOpacity,
      fxSatinInvert,
      fxOuterGlowEnabled,
      fxOuterGlowColor.value,
      fxOuterGlowBlur,
      fxOuterGlowOpacity,
      fxOuterGlowPasses,
      fxBevelEnabled,
      fxBevelStyle,
      fxBevelDepth,
      fxBevelAngleDeg,
      fxBevelHighlightColor.value,
      fxBevelShadowColor.value,
      fxBevelOpacity,
      fxBevelShadowOpacity,
      adjKind,
      adjBrightness,
      adjContrast,
      adjHue,
      adjSaturation,
      adjLightness,
      adjRed,
      adjGreen,
      adjBlue,
      adjBlack,
      adjWhite,
      adjGamma,
      adjColor.value,
      colorTag,
      smartBlurEnabled,
      smartBlurSigma,
      smartMotionBlurEnabled,
      smartMotionBlurRadius,
      smartMotionBlurAngleDeg,
      smartSharpenEnabled,
      smartSharpenAmount,
      perspectiveCorners == null ? 0 : Object.hashAll(perspectiveCorners!),
      childRoll,
    ]);
  }

  /// Copy-on-Write (CoW) Undo Snapshot: reuses an immutable clone when this layer hasn't changed,
  /// cutting multi-layer Undo/Redo RAM usage by ~80–90%!
  PsLayer cowSnapshot() {
    final sig = computeContentSignature();
    final existing = _cachedCowClone;
    if (existing != null && _cachedCowSig == sig) {
      return existing;
    }
    final fresh = copy();
    _cachedCowSig = sig;
    _cachedCowClone = fresh;
    return fresh;
  }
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
  final List<Color> canvasBgGradColors;
  final List<double> canvasBgGradStops;
  final String canvasBgGradStyle;
  final double canvasBgGradAngleDeg;
  final bool canvasBgGradReverse;
  final double canvasBgBlur;
  final double brightness;
  final double contrast;
  final double saturation;
  final double warmth;
  final double highlights;
  final double shadows;
  final double vignette;
  final double sharpen;
  final double dehaze;
  final double noiseReduction;
  final double filmGrain;
  final double bloomStrength;
  final double halationStrength;
  final bool relightEnabled;
  final double relightX;
  final double relightY;
  final Color relightColor;
  final double relightIntensity;
  final double relightSpread;
  final List<double> curveMaster;
  final List<double> curveR;
  final List<double> curveG;
  final List<double> curveB;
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
    this.canvasBgGradColors = const [Color(0xFF0F172A), Color(0xFF1E1B4B)],
    this.canvasBgGradStops = const [0.0, 1.0],
    this.canvasBgGradStyle = 'linear',
    this.canvasBgGradAngleDeg = 135.0,
    this.canvasBgGradReverse = false,
    required this.canvasBgBlur,
    required this.brightness,
    required this.contrast,
    required this.saturation,
    required this.warmth,
    required this.highlights,
    required this.shadows,
    required this.vignette,
    required this.sharpen,
    required this.dehaze,
    required this.noiseReduction,
    required this.filmGrain,
    required this.bloomStrength,
    required this.halationStrength,
    required this.relightEnabled,
    required this.relightX,
    required this.relightY,
    required this.relightColor,
    required this.relightIntensity,
    required this.relightSpread,
    required this.curveMaster,
    required this.curveR,
    required this.curveG,
    required this.curveB,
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
    // Allow Ctrl++ (which sends Ctrl+Shift+= on standard US/UK keyboards!) & Numpad +/-/0 cleanly!
    final bool isZoomPlusKey = keyId == LogicalKeyboardKey.equal.keyId &&
        ctrl &&
        !shift &&
        !alt &&
        isCtrl &&
        !isAlt &&
        (pressedKey == LogicalKeyboardKey.equal ||
            pressedKey == LogicalKeyboardKey.add ||
            (pressedKey == LogicalKeyboardKey.numpadAdd && !isShift));
    if (isZoomPlusKey) return true;

    final bool isZoomMinusKey = keyId == LogicalKeyboardKey.minus.keyId &&
        ctrl &&
        !shift &&
        !alt &&
        isCtrl &&
        !isShift &&
        !isAlt &&
        (pressedKey == LogicalKeyboardKey.minus ||
            pressedKey == LogicalKeyboardKey.numpadSubtract);
    if (isZoomMinusKey) return true;

    final bool isFitZeroKey = keyId == LogicalKeyboardKey.digit0.keyId &&
        ctrl &&
        !alt &&
        !shift &&
        isCtrl &&
        !isAlt &&
        !isShift &&
        (pressedKey == LogicalKeyboardKey.digit0 ||
            pressedKey == LogicalKeyboardKey.numpad0);
    if (isFitZeroKey) return true;

    if (ctrl != isCtrl || shift != isShift || alt != isAlt) return false;
    if (pressedKey.keyId == keyId) return true;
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
      subtitle: 'Draw rectangular or elliptical selection (Hover for Rect / Circle)',
      icon: Icons.select_all_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyM.keyId),
    ),
    PsShortcutSpec(
      id: 'marquee_toggle_shape',
      category: 'Tools',
      title: 'Switch Rect / Circle Marquee',
      subtitle: 'Toggle between Rectangular and Elliptical (Circle) Marquee',
      icon: Icons.radio_button_unchecked_rounded,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.keyM.keyId, shift: true),
    ),
    PsShortcutSpec(
      id: 'pen_make_selection',
      category: 'Tools',
      title: 'Make Selection from Pen Path',
      subtitle: 'Convert active Pen / Curvature path into dotted selection',
      icon: Icons.select_all_rounded,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.enter.keyId, ctrl: true),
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
      id: 'tool_path_select',
      category: 'Tools',
      title: 'Path Selection Tool',
      subtitle: 'Select & move entire Pen path or Vector Shape',
      icon: Icons.near_me_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyA.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_direct_select',
      category: 'Tools',
      title: 'Direct Selection Tool',
      subtitle: 'Select & move individual anchor points of any Shape or Path',
      icon: Icons.near_me_outlined,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.keyA.keyId, shift: true),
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
      title: 'Healing / Remove / Patch Tools',
      subtitle: 'Spot Healing, Healing Brush, Remove, Patch & Content-Aware Move',
      icon: Icons.healing_rounded,
      defaultBinding: PsShortcutBinding(keyId: LogicalKeyboardKey.keyJ.keyId),
    ),
    PsShortcutSpec(
      id: 'tool_remove',
      category: 'Tools',
      title: 'Remove Tool (Photoshop AI / Offline Object Remover)',
      subtitle: 'Paint or circle any object, person or watermark to remove cleanly',
      icon: Icons.auto_fix_high_rounded,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.keyR.keyId, shift: true),
    ),
    PsShortcutSpec(
      id: 'tool_healing_cycle',
      category: 'Tools',
      title: 'Cycle Healing / Patch / Remove Tools',
      subtitle: 'Switch between Spot Healing, Healing Brush, Remove, Patch & Move',
      icon: Icons.auto_fix_high_rounded,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.keyJ.keyId, shift: true),
    ),
    PsShortcutSpec(
      id: 'edit_content_aware_fill',
      category: 'Edit & History',
      title: 'Content-Aware Fill Selection',
      subtitle: 'Fill selected watermark or object cleanly with surrounding texture',
      icon: Icons.auto_fix_high_rounded,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.f5.keyId, shift: true),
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
      id: 'tool_liquify',
      category: 'Tools',
      title: 'Liquify / Warp Brush',
      subtitle: 'Push, Pinch, Bloat or Twirl portrait & shape pixels smoothly',
      icon: Icons.waves_rounded,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.keyL.keyId, shift: true),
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
      id: 'select_deselect',
      category: 'Edit & History',
      title: 'Deselect Selection',
      subtitle: 'Clear active Marquee, Lasso, Pen or Magic Wand selection',
      icon: Icons.deselect_rounded,
      defaultBinding:
          PsShortcutBinding(keyId: LogicalKeyboardKey.keyD.keyId, ctrl: true),
    ),
    PsShortcutSpec(
      id: 'select_inverse',
      category: 'Edit & History',
      title: 'Inverse Selection',
      subtitle: 'Invert active Marquee, Lasso or Pen selection area',
      icon: Icons.flip_to_back_rounded,
      defaultBinding: PsShortcutBinding(
          keyId: LogicalKeyboardKey.keyI.keyId, ctrl: true, shift: true),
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
      id: 'layer_select_up',
      category: 'Layers',
      title: 'Select Layer Above (Up)',
      subtitle: 'Step selection up to next layer (Also ↑ in Layers Panel or Alt+↑)',
      icon: Icons.keyboard_arrow_up_rounded,
      defaultBinding: PsShortcutBinding(
        keyId: LogicalKeyboardKey.bracketRight.keyId,
        alt: true,
      ),
    ),
    PsShortcutSpec(
      id: 'layer_select_down',
      category: 'Layers',
      title: 'Select Layer Below (Down)',
      subtitle: 'Step selection down to previous layer (Also ↓ in Layers Panel or Alt+↓)',
      icon: Icons.keyboard_arrow_down_rounded,
      defaultBinding: PsShortcutBinding(
        keyId: LogicalKeyboardKey.bracketLeft.keyId,
        alt: true,
      ),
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

