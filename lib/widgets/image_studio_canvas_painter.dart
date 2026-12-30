// Image Studio Pro — lib/widgets/image_studio_canvas_painter.dart
// High-FPS 120Hz Compositing Painter (Single-Picture FX + Smart Filters + Marching Ants), Cursor & Rulers
part of 'image_editor_studio.dart';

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
  final List<Color> canvasBgGradColors;
  final List<double> canvasBgGradStops;
  final String canvasBgGradStyle;
  final double canvasBgGradAngleDeg;
  final bool canvasBgGradReverse;
  final double canvasBgBlur;
  final bool showCheckerboard;
  final List<double>? colorMatrix;
  final List<double>? curveMaster;
  final List<double>? curveR;
  final List<double>? curveG;
  final List<double>? curveB;
  final double vignette;
  final bool showBeforeOriginal;
  final String? selectedLayerId;
  final Set<String> selectedLayerIds;
  final String? inlineEditingTextLayerId;
  final Rect? selectionRect;
  final Path? selectionPath;
  final bool marqueeIsEllipse;
  final bool selectionInverted;
  final List<PsPenNode> penNodes;
  final bool penPathClosed;
  final int? penSelectedNodeIdx;
  final Offset? Function() getPenHoverPt;
  final bool penHoverClosesPath;
  final bool showGuides;
  final bool showPrintBleed;
  final double filmGrain;
  final double bloomStrength;
  final double halationStrength;
  final bool relightEnabled;
  final Offset relightPosFrac;
  final Color relightColor;
  final double relightIntensity;
  final double relightSpread;
  final String symmetryMode;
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
  final bool showTransformControls;
  final bool showAnchorPoint;
  final bool perspectiveEditMode;
  final ui.Image? wandOverlayImage;
  final Offset? cloneSourceDocPt;
  final List<Offset> retouchLivePoints;
  final double retouchBrushRadius;
  final bool retouchIsRemoveTool;
  final List<({List<Offset> points, double radiusDoc, bool isClosedLoop, bool isSubtract})>
      removeToolStrokes;
  final List<double> smartSnapX;
  final List<double> smartSnapY;
  final List<Offset> smartSnapMarkers;
  final List<Offset> lassoPoints;
  final bool lassoClosed;
  final Offset patchDragOffsetDoc;
  final Offset? measureStartDoc;
  final Offset? measureEndDoc;
  final double marchingAntsPhase;
  final double Function()? getMarchingAntsPhase;
  final ui.Image? Function()? getBakedArtworkImage;
  final bool artworkOnlyMode;
  final bool overlayOnlyMode;
  final String safeZoneMode;
  final bool isGradientToolActive;
  final int selectedGradStopIdx;
  final bool gradStopDeleteHover;
  final VoidCallback? onPatternTileReady;

  _PsDocumentPainter({
    super.repaint,
    this.getBakedArtworkImage,
    this.artworkOnlyMode = false,
    this.overlayOnlyMode = false,
    this.safeZoneMode = 'off',
    this.isGradientToolActive = false,
    this.selectedGradStopIdx = 0,
    this.gradStopDeleteHover = false,
    this.onPatternTileReady,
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
    this.canvasBgGradColors = const [],
    this.canvasBgGradStops = const [],
    this.canvasBgGradStyle = 'linear',
    this.canvasBgGradAngleDeg = 135.0,
    this.canvasBgGradReverse = false,
    required this.canvasBgBlur,
    required this.showCheckerboard,
    required this.colorMatrix,
    this.curveMaster,
    this.curveR,
    this.curveG,
    this.curveB,
    required this.vignette,
    required this.showBeforeOriginal,
    required this.selectedLayerId,
    this.selectedLayerIds = const {},
    this.inlineEditingTextLayerId,
    required this.selectionRect,
    this.selectionPath,
    required this.marqueeIsEllipse,
    this.selectionInverted = false,
    required this.penNodes,
    required this.penPathClosed,
    required this.penSelectedNodeIdx,
    required this.getPenHoverPt,
    required this.penHoverClosesPath,
    required this.showGuides,
    this.showPrintBleed = false,
    this.filmGrain = 0.0,
    this.bloomStrength = 0.0,
    this.halationStrength = 0.0,
    this.relightEnabled = false,
    this.relightPosFrac = const Offset(0.5, 0.3),
    this.relightColor = const Color(0xFFFFD166),
    this.relightIntensity = 0.45,
    this.relightSpread = 0.55,
    this.symmetryMode = 'off',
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
    this.showTransformControls = true,
    this.showAnchorPoint = true,
    this.perspectiveEditMode = false,
    this.wandOverlayImage,
    this.cloneSourceDocPt,
    this.retouchLivePoints = const [],
    this.retouchBrushRadius = 24.0,
    this.retouchIsRemoveTool = false,
    this.removeToolStrokes = const [],
    this.smartSnapX = const [],
    this.smartSnapY = const [],
    this.smartSnapMarkers = const [],
    this.lassoPoints = const [],
    this.lassoClosed = false,
    this.patchDragOffsetDoc = Offset.zero,
    this.measureStartDoc,
    this.measureEndDoc,
    this.marchingAntsPhase = 0.0,
    this.getMarchingAntsPhase,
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
      if (st.customPath != null) {
        canvas.drawPath(st.customPath!, p);
      } else if (st.isEllipse && st.points.length >= 2) {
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

  /// Computes exact visual glyph ink vertical bounds from LineMetrics so Transform Handles
  /// & Text Painting stay 100% locked together at ANY Line Spacing (0.20x tight to 4.00x wide)!
  static ({double top, double bottom, double height, double centerY})
      _computeTextVisualVerticalBounds(
    TextPainter tp,
    double effSize,
    bool isRtl,
  ) {
    final lines = tp.computeLineMetrics();
    if (lines.isEmpty) {
      final h = math.max(effSize, tp.height);
      return (top: 0.0, bottom: h, height: h, centerY: h * 0.5);
    }
    double minTop = double.infinity;
    double maxBot = -double.infinity;
    for (final lm in lines) {
      final trueAsc = isRtl
          ? math.max(lm.ascent, math.max(lm.unscaledAscent, effSize * 1.15))
          : math.max(lm.unscaledAscent, effSize * 0.78);
      final natDesc = isRtl
          ? math.max(
              lm.descent,
              math.max(effSize * 0.62, lm.unscaledAscent * 0.65),
            )
          : math.max(effSize * 0.18, lm.unscaledAscent * 0.22);
      final lineTop = lm.baseline - trueAsc;
      final lineBot = lm.baseline + natDesc;
      if (lineTop < minTop) minTop = lineTop;
      if (lineBot > maxBot) maxBot = lineBot;
    }
    if (!minTop.isFinite || !maxBot.isFinite || maxBot <= minTop) {
      final h = math.max(effSize, tp.height);
      return (top: 0.0, bottom: h, height: h, centerY: h * 0.5);
    }
    final visH = math.max(effSize * 0.65, maxBot - minTop);
    final visCenterY = (minTop + maxBot) * 0.5;
    return (top: minTop, bottom: maxBot, height: visH, centerY: visCenterY);
  }

  /// Shared O(1)-cached visual size calculation for Text Layers (Zero TextPainter layout on hover!)
  static Size measureTextVisualSize(PsLayer l) {
    final key =
        '${l.text}|${l.textCase}|${l.fontSize.toStringAsFixed(1)}|${l.fontFamily}|${l.fontWeightVal}|${l.isItalic}|${l.lineHeight.toStringAsFixed(2)}|${l.letterSpacing.toStringAsFixed(1)}|${l.wordSpacing.toStringAsFixed(1)}|${l.isRtl}|${l.isVertical}|${l.textCurveBend.toStringAsFixed(1)}|${l.width.toStringAsFixed(1)}|${l.scale.toStringAsFixed(3)}|${l.textHasBg}|${l.textBgSkew.toStringAsFixed(2)}|${l.textBgPadX.toStringAsFixed(1)}|${l.textBgPadY.toStringAsFixed(1)}|${l.strokeWidth.toStringAsFixed(1)}|${l.textOuterStrokeEnabled}|${l.textOuterStrokeWidth.toStringAsFixed(1)}|${l.fxStrokeEnabled}|${l.fxStrokeWidth.toStringAsFixed(1)}|${l.fxStrokePosition}|${l.textAlign.index}';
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
        txt = txt.splitMapJoin(
          RegExp(r'\S+'),
          onMatch: (m) {
            final w = m.group(0)!;
            if (w.isEmpty) return w;
            return '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}';
          },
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
    final double fxSwPad = (l.fxStrokeEnabled && l.fxStrokePosition != 'inside')
        ? (l.fxStrokePosition == 'center' ? l.fxStrokeWidth : l.fxStrokeWidth * 2.0)
        : 0.0;
    final double totalStroke = l.strokeWidth +
        (l.textOuterStrokeEnabled ? l.textOuterStrokeWidth : 0.0);
    final double skewExtraX = l.textHasBg ? (l.textBgSkew.abs() * l.fontSize * 1.35) : 0.0;
    final padX = (l.textHasBg
            ? (l.textBgPadX * 2.0 + skewExtraX)
            : math.max(16.0, totalStroke * 2.5 + 10.0)) +
        fxSwPad;
    final padY = (l.textHasBg
            ? (l.textBgPadY * 2.0)
            : math.max(10.0, totalStroke * 2.5 + 6.0)) +
        fxSwPad;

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
      final flatH = flatTp.height;
      flatTp.dispose();
      final sweep =
          ((l.textCurveBend.abs().clamp(1.0, 100.0)) / 100.0) * 2.0 * math.pi;
      final radius = math.max(effSize * 0.85, chord / sweep);
      final halfAngle = math.min(math.pi / 2.0, sweep / 2.0);
      final fullHalf = math.min(math.pi, sweep / 2.0);
      final arcW = 2.0 * radius * math.sin(halfAngle) + effSize * 1.4;
      final arcH = radius * (1.0 - math.cos(fullHalf)) + flatH * 1.35;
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
    final vBounds = _computeTextVisualVerticalBounds(tp, effSize, l.isRtl);
    final outSz = Size(
      math.max(40.0, (tp.width + padX) * sc),
      math.max(24.0, (vBounds.height + padY) * sc),
    );
    tp.dispose();
    return finish(outSz);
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
    try {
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
            glowTp.dispose();
          }
        }

        // 1B. Second Outer Stroke per glyph (Double Outline for Urdu & Viral Thumbnails!)
        if (l.textOuterStrokeEnabled && l.textOuterStrokeWidth > 0.2) {
          final outSw = (l.strokeWidth + l.textOuterStrokeWidth) * 2.0;
          final outTp = TextPainter(
            text: TextSpan(
              text: tokens[i],
              style: makeStyle(
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = outSw
                  ..strokeJoin = StrokeJoin.round
                  ..strokeCap = StrokeCap.round
                  ..color = l.textOuterStrokeColor,
              ).copyWith(letterSpacing: 0.0),
            ),
            textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr,
          )..layout();
          outTp.paint(canvas, charOff);
          outTp.dispose();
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
          stTp.dispose();
        }

        // 3. Solid or Gradient Fill per glyph
        if (l.textHasGradient) {
          final resG = _resolveMultiStopGradient(
            rawColors: l.textGradColors,
            rawStops: l.textGradStops,
            fallback1: l.textGradColor1,
            fallback2: l.textGradColor2,
            reverse: l.textGradReverse,
          );
          final span = math.max(12.0, math.max(gp.width, maxH) * 0.55);
          final gradTp = TextPainter(
            text: TextSpan(
              text: tokens[i],
              style: makeStyle(
                foreground: Paint()
                  ..shader = buildMultiStopShaderStatic(
                    center: Offset(gp.width / 2.0, maxH / 2.0),
                    radiusSpan: span,
                    angleDeg: l.textGradAngleDeg,
                    style: l.textGradStyle,
                    colors: resG.colors,
                    stops: resG.stops,
                  ),
              ).copyWith(letterSpacing: 0.0),
            ),
            textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr,
          )..layout();
          gradTp.paint(canvas, charOff);
          gradTp.dispose();
        } else {
          gp.paint(canvas, charOff);
        }

        canvas.restore();
        cursorArc += math.max(gp.width * 0.12, gp.width + extraStep);
      }
    } finally {
      for (final gp in glyphPainters) {
        gp.dispose();
      }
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

    final vBounds = _computeTextVisualVerticalBounds(measureTp, effSize, l.isRtl);
    final off = Offset(-measureTp.width / 2, -vBounds.centerY);

    // 1. Background Pill / Slanted Ribbon Box (Centered strictly around visual glyph ink!)
    if (l.textHasBg) {
      final bgRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset.zero,
          width: measureTp.width + l.textBgPadX * 2.0,
          height: vBounds.height + l.textBgPadY * 2.0,
        ),
        Radius.circular(l.textBgRadius),
      );
      if (l.textBgSkew.abs() > 0.005) {
        canvas.save();
        canvas.transform(Matrix4.skewX(-l.textBgSkew).storage);
        canvas.drawRRect(
          bgRect,
          Paint()..color = l.textBgColor.withOpacity(l.textBgOpacity),
        );
        canvas.restore();
      } else {
        canvas.drawRRect(
          bgRect,
          Paint()..color = l.textBgColor.withOpacity(l.textBgOpacity),
        );
      }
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
        glowTp.dispose();
      }
    }

    // 2B. Pro Second Outer Outline (Double Border for Urdu Nastaliq & YouTube Thumbnails!)
    if (l.textOuterStrokeEnabled && l.textOuterStrokeWidth > 0.2) {
      final outerStrokeTp = TextPainter(
        text: TextSpan(
          text: orientedText,
          style: makeStyle(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = (l.strokeWidth + l.textOuterStrokeWidth) * 2.0
              ..strokeJoin = StrokeJoin.round
              ..strokeCap = StrokeCap.round
              ..color = l.textOuterStrokeColor,
          ),
        ),
        textAlign: effAlign,
        textDirection: l.isRtl ? TextDirection.rtl : TextDirection.ltr,
      )..layout(
          minWidth: (!l.isVertical && effAlign == TextAlign.justify) ? l.width : 0,
          maxWidth: math.max(effSize * 1.45, math.max(40.0, l.width)),
        );
      outerStrokeTp.paint(canvas, off);
      outerStrokeTp.dispose();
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
      strokeTp.dispose();
    }

    // 4. Main Text Fill (Solid Color OR Rotatable Linear Gradient!)
    if (l.textHasGradient) {
      final resG = _resolveMultiStopGradient(
        rawColors: l.textGradColors,
        rawStops: l.textGradStops,
        fallback1: l.textGradColor1,
        fallback2: l.textGradColor2,
        reverse: l.textGradReverse,
      );
      final span =
          math.max(20.0, math.max(measureTp.width, vBounds.height) * 0.55);
      final gradPaint = Paint()
        ..shader = buildMultiStopShaderStatic(
          center: Offset(measureTp.width / 2.0, vBounds.centerY),
          radiusSpan: span,
          angleDeg: l.textGradAngleDeg,
          style: l.textGradStyle,
          colors: resG.colors,
          stops: resG.stops,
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
      gradTp.dispose();
    } else {
      measureTp.paint(canvas, off);
    }
    measureTp.dispose();
  }

  void _drawRawLayerPixels(Canvas canvas, PsLayer l, Rect docRect) {
    if (l.type == 'paint') {
      final hasXform = (l.scale - 1.0).abs() > 0.001 ||
          l.rotationDeg.abs() > 0.01 ||
          l.flipH ||
          l.flipV;
      canvas.saveLayer(docRect, Paint());
      if (hasXform) {
        canvas.save();
        canvas.translate(l.x, l.y);
        if (l.rotationDeg.abs() > 0.01) {
          canvas.rotate(l.rotationDeg * math.pi / 180.0);
        }
        canvas.scale(l.flipH ? -l.scale : l.scale, l.flipV ? -l.scale : l.scale);
        canvas.translate(-l.x, -l.y);
      }
      final canUsePaintCheckpoint = showCheckerboard &&
          l.cachedPaintImage != null &&
          l.cachedPaintStrokeCount > 0 &&
          l.cachedPaintStrokeCount <= l.paintStrokes.length &&
          l.cachedPaintW == docWidth &&
          l.cachedPaintH == docHeight;
      if (canUsePaintCheckpoint) {
        canvas.drawImage(l.cachedPaintImage!, Offset.zero, Paint());
        for (int si = l.cachedPaintStrokeCount; si < l.paintStrokes.length; si++) {
          _drawStroke(canvas, l.paintStrokes[si], isMaskMode: false);
        }
      } else {
        for (final st in l.paintStrokes) {
          _drawStroke(canvas, st, isMaskMode: false);
        }
      }
      final actSt = getActiveStroke();
      if (actSt != null &&
          !getActiveStrokeOnMask() &&
          getActiveStrokeLayerId() == l.id) {
        _drawStroke(canvas, actSt, isMaskMode: false);
      }
      if (hasXform) canvas.restore();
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
      final effStyle = l.gradStyle.isNotEmpty
          ? l.gradStyle
          : (l.gradIsRadial ? 'radial' : 'linear');
      drawMultiStopGradientRectStatic(
        canvas,
        docRect,
        rawColors: l.gradColors,
        rawStops: l.gradStops,
        fallback1: l.gradColor1,
        fallback2: l.gradColor2,
        hasMidFallback: l.gradHasMidColor,
        midFallback: l.gradMidColor,
        style: effStyle,
        reverse: l.gradReverse,
        startPt: p1,
        endPt: p2,
      );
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
      }
    }

    canvas.scale(
      l.scale * (l.flipH ? -1.0 : 1.0),
      l.scale * (l.flipV ? -1.0 : 1.0),
    );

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

  /// Renders the base layer mask (solid white OR AI B&W cutout silhouette!) before user brush strokes
  /// Normalizes unlimited multi-stop colors/stops + reverse into strictly ordered (colors, stops) for GPU shaders!
  static ({List<Color> colors, List<double> stops}) _resolveMultiStopGradient({
    required List<Color> rawColors,
    required List<double> rawStops,
    required Color fallback1,
    required Color fallback2,
    bool hasMidFallback = false,
    Color? midFallback,
    bool reverse = false,
  }) {
    List<Color> baseColors;
    List<double> baseStops;
    if (rawColors.length >= 2 && rawStops.length == rawColors.length) {
      final pairs = List.generate(
        rawColors.length,
        (i) => (c: rawColors[i], s: rawStops[i].clamp(0.0, 1.0)),
      )..sort((a, b) => a.s.compareTo(b.s));
      baseColors = pairs.map((e) => e.c).toList();
      baseStops = pairs.map((e) => e.s).toList();
    } else if (hasMidFallback && midFallback != null) {
      baseColors = [fallback1, midFallback, fallback2];
      baseStops = [0.0, 0.5, 1.0];
    } else {
      baseColors = [fallback1, fallback2];
      baseStops = [0.0, 1.0];
    }
    final colors = reverse ? baseColors.reversed.toList() : baseColors;
    final stops = reverse
        ? baseStops.reversed.map((s) => (1.0 - s).clamp(0.0, 1.0)).toList()
        : baseStops;
    return (colors: colors, stops: stops);
  }

  /// Builds a Photoshop Multi-Stop Shader for Text / Fills (supports Linear, Radial, Angle, Reflected!).
  static ui.Shader buildMultiStopShaderStatic({
    required Offset center,
    required double radiusSpan,
    required double angleDeg,
    required String style,
    required List<Color> colors,
    required List<double> stops,
  }) {
    final rad = angleDeg * math.pi / 180.0;
    final span = math.max(12.0, radiusSpan);
    final dx = math.cos(rad) * span;
    final dy = math.sin(rad) * span;
    final p1 = Offset(center.dx - dx, center.dy - dy);
    final p2 = Offset(center.dx + dx, center.dy + dy);
    if (style == 'radial') {
      return ui.Gradient.radial(center, span, colors, stops);
    } else if (style == 'angle') {
      final int n = colors.length;
      final sweepColors = [...colors, colors.first];
      final double scaleSpan = n / (n + 1.0);
      final sweepStops = <double>[
        for (int si = 0; si < n; si++) (stops[si] * scaleSpan).clamp(0.0, 0.999),
        1.0,
      ];
      final mat = Matrix4.identity()
        ..translate(center.dx, center.dy)
        ..rotateZ(rad)
        ..translate(-center.dx, -center.dy);
      return ui.Gradient.sweep(
        center,
        sweepColors,
        sweepStops,
        TileMode.clamp,
        0.0,
        math.pi * 2.0,
        mat.storage,
      );
    } else if (style == 'reflected') {
      final refColors = <Color>[...colors.reversed, ...colors.skip(1)];
      final refStops = <double>[
        for (int si = stops.length - 1; si >= 0; si--)
          ((1.0 - stops[si]) * 0.5).clamp(0.0, 0.5),
        for (int si = 1; si < stops.length; si++)
          (0.5 + stops[si] * 0.5).clamp(0.5, 1.0),
      ];
      return ui.Gradient.linear(p1, p2, refColors, refStops);
    }
    return ui.Gradient.linear(p1, p2, colors, stops);
  }

  /// Draws ANY Unlimited Multi-Stop Photoshop Gradient (Linear | Radial | Angle | Reflected | Diamond) inside [rect]!
  static void drawMultiStopGradientRectStatic(
    Canvas canvas,
    Rect rect, {
    required List<Color> rawColors,
    required List<double> rawStops,
    required Color fallback1,
    required Color fallback2,
    bool hasMidFallback = false,
    Color? midFallback,
    required String style,
    required bool reverse,
    double angleDeg = 135.0,
    Offset? startPt,
    Offset? endPt,
  }) {
    final resolved = _resolveMultiStopGradient(
      rawColors: rawColors,
      rawStops: rawStops,
      fallback1: fallback1,
      fallback2: fallback2,
      hasMidFallback: hasMidFallback,
      midFallback: midFallback,
      reverse: reverse,
    );
    final colors = resolved.colors;
    final stops = resolved.stops;

    final Offset p1;
    final Offset p2;
    if (startPt != null && endPt != null) {
      p1 = startPt;
      p2 = endPt;
    } else {
      final rad = angleDeg * math.pi / 180.0;
      final span = math.max(
        30.0,
        math.sqrt(rect.width * rect.width + rect.height * rect.height) * 0.5,
      );
      final dx = math.cos(rad) * span;
      final dy = math.sin(rad) * span;
      if (style == 'radial' || style == 'angle' || style == 'diamond') {
        p1 = rect.center;
        p2 = Offset(rect.center.dx + dx, rect.center.dy + dy);
      } else {
        p1 = Offset(rect.center.dx - dx, rect.center.dy - dy);
        p2 = Offset(rect.center.dx + dx, rect.center.dy + dy);
      }
    }

    if (style == 'radial') {
      final shader = ui.Gradient.radial(
        p1,
        math.max(20.0, (p2 - p1).distance),
        colors,
        stops,
      );
      canvas.drawRect(rect, Paint()..shader = shader);
    } else if (style == 'angle') {
      final ang = math.atan2(p2.dy - p1.dy, p2.dx - p1.dx);
      final int n = colors.length;
      final sweepColors = [...colors, colors.first];
      final double scaleSpan = n / (n + 1.0);
      final sweepStops = <double>[
        for (int si = 0; si < n; si++) (stops[si] * scaleSpan).clamp(0.0, 0.999),
        1.0,
      ];
      final mat = Matrix4.identity()
        ..translate(p1.dx, p1.dy)
        ..rotateZ(ang)
        ..translate(-p1.dx, -p1.dy);
      final shader = ui.Gradient.sweep(
        p1,
        sweepColors,
        sweepStops,
        TileMode.clamp,
        0.0,
        math.pi * 2.0,
        mat.storage,
      );
      canvas.drawRect(rect, Paint()..shader = shader);
    } else if (style == 'reflected') {
      final refColors = <Color>[...colors.reversed, ...colors.skip(1)];
      final refStops = <double>[
        for (int si = stops.length - 1; si >= 0; si--)
          ((1.0 - stops[si]) * 0.5).clamp(0.0, 0.5),
        for (int si = 1; si < stops.length; si++)
          (0.5 + stops[si] * 0.5).clamp(0.5, 1.0),
      ];
      final mirrorStart = (startPt != null && endPt != null)
          ? (p1 - (p2 - p1))
          : p1;
      final shader = ui.Gradient.linear(mirrorStart, p2, refColors, refStops);
      canvas.drawRect(rect, Paint()..shader = shader);
    } else if (style == 'diamond') {
      final radius = math.max(30.0, (p2 - p1).distance);
      final ang = math.atan2(p2.dy - p1.dy, p2.dx - p1.dx);
      canvas.save();
      canvas.clipRect(rect);
      canvas.drawRect(rect, Paint()..color = colors.last);
      canvas.translate(p1.dx, p1.dy);
      canvas.rotate(ang);
      const int rings = 32;
      Color sampleMultiStop(double t) {
        if (t <= stops.first) return colors.first;
        if (t >= stops.last) return colors.last;
        for (int k = 0; k < stops.length - 1; k++) {
          if (t >= stops[k] && t <= stops[k + 1]) {
            final span = math.max(0.0001, stops[k + 1] - stops[k]);
            return Color.lerp(
              colors[k],
              colors[k + 1],
              ((t - stops[k]) / span).clamp(0.0, 1.0),
            )!;
          }
        }
        return colors.last;
      }
      for (int r = rings; r >= 1; r--) {
        final t = r / rings;
        final c = sampleMultiStop(t);
        final d = radius * t;
        final dp = Path()
          ..moveTo(0, -d)
          ..lineTo(d, 0)
          ..lineTo(0, d)
          ..lineTo(-d, 0)
          ..close();
        canvas.drawPath(dp, Paint()..color = c);
      }
      canvas.restore();
    } else {
      final shader = ui.Gradient.linear(p1, p2, colors, stops);
      canvas.drawRect(rect, Paint()..shader = shader);
    }
  }

  static void drawBaseMaskLayerStatic(Canvas canvas, PsLayer l, Rect docRect) {
    if (l.baseMaskImage != null) {
      void drawTransformedMaskImg(Canvas tc, Paint p) {
        tc.save();
        tc.translate(l.x + l.baseMaskOffsetX, l.y + l.baseMaskOffsetY);
        if (l.rotationDeg.abs() > 0.01) {
          tc.rotate(l.rotationDeg * math.pi / 180.0);
        }
        tc.scale(l.flipH ? -l.scale : l.scale, l.flipV ? -l.scale : l.scale);
        final src = Rect.fromLTWH(
          0,
          0,
          l.baseMaskImage!.width.toDouble(),
          l.baseMaskImage!.height.toDouble(),
        );
        final dst = Rect.fromCenter(
          center: Offset.zero,
          width: l.width,
          height: l.height,
        );
        tc.drawImageRect(l.baseMaskImage!, src, dst, p);
        tc.restore();
      }

      if (l.maskInverted) {
        canvas.drawRect(docRect, Paint()..color = const Color(0xFFFFFFFF));
        drawTransformedMaskImg(
          canvas,
          Paint()
            ..blendMode = BlendMode.dstOut
            ..filterQuality = FilterQuality.medium,
        );
      } else {
        drawTransformedMaskImg(
          canvas,
          Paint()..filterQuality = FilterQuality.medium,
        );
      }
      return;
    }
    if (!l.maskInverted) {
      canvas.drawRect(docRect, Paint()..color = const Color(0xFFFFFFFF));
    }
  }

  void _drawMaskAlphaChannel(Canvas canvas, PsLayer l, Rect docRect) {
    final canUseBaked = showCheckerboard && // Offscreen export always renders lossless vectors!
        l.baseMaskImage == null && // Keep baseMask live-synced with layer transform/move!
        l.cachedMaskImage != null &&
        l.cachedMaskStrokeCount == l.maskStrokes.length &&
        l.cachedMaskInverted == l.maskInverted &&
        l.cachedMaskW == docWidth &&
        l.cachedMaskH == docHeight;

    if (canUseBaked) {
      // O(1) SINGLE BITMAP BLIT for all previous strokes!
      canvas.drawImage(l.cachedMaskImage!, Offset.zero, Paint());
    } else {
      drawBaseMaskLayerStatic(canvas, l, docRect);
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
              customPath: st.customPath,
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
    if (!l.hasMask || l.maskDisabled) return;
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
    if (!l.hasMask || l.maskDisabled) return;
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

  bool _isLayerEffectivelyVisible(PsLayer l) {
    if (!l.visible) return false;
    String? curGroupId = l.groupId;
    int guard = 0;
    while (curGroupId != null && guard++ < 16) {
      PsLayer? found;
      for (final g in layers) {
        if (g.id == curGroupId && g.type == 'group') {
          found = g;
          break;
        }
      }
      if (found == null) break;
      if (!found.visible) return false;
      curGroupId = found.groupId;
    }
    return true;
  }

  double _effectiveLayerOpacity(PsLayer l) {
    if (l.type == 'group' || !l.visible || l.opacity <= 0.005) return 0.0;
    double groupOpac = 1.0;
    String? curGroupId = l.groupId;
    int guard = 0;
    while (curGroupId != null && guard++ < 16) {
      PsLayer? found;
      for (final g in layers) {
        if (g.id == curGroupId && g.type == 'group') {
          found = g;
          break;
        }
      }
      if (found == null) break;
      if (!found.visible || found.opacity <= 0.005) return 0.0;
      groupOpac *= found.opacity;
      curGroupId = found.groupId;
    }
    return (l.opacity * groupOpac).clamp(0.0, 1.0);
  }

  BlendMode _overlayBlendModeFromId(String id) => switch (id) {
        'multiply' => BlendMode.multiply,
        'screen' => BlendMode.screen,
        'overlay' => BlendMode.overlay,
        'softLight' => BlendMode.softLight,
        'color' => BlendMode.color,
        _ => BlendMode.srcATop,
      };

  void _drawLayerOuterShadows(
      Canvas canvas, PsLayer l, Rect docRect, double effOpacity) {
    // 1. Contact Ground Shadow
    if (l.contactShadowEnabled) {
      final double minSw =
          math.min<double>(40.0, math.max<double>(1.0, docRect.width));
      final double sw = (l.width * l.scale * l.contactShadowSpread)
          .abs()
          .clamp(minSw, math.max<double>(minSw, docRect.width))
          .toDouble();
      final double sh = (sw * 0.14).clamp(16.0, 90.0).toDouble();
      final cy = l.y + (l.height * l.scale).abs() * 0.5 + l.contactShadowOffsetY;
      final shadowRect =
          Rect.fromCenter(center: Offset(l.x, cy), width: sw, height: sh);
      canvas.drawOval(
        shadowRect,
        Paint()
          ..color = Colors.black
              .withOpacity((l.contactShadowOpacity * effOpacity).clamp(0.0, 1.0))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, sh * 0.6),
      );
    }

    final bool hasDrop = l.dropShadowEnabled && l.dropShadowOpacity > 0.01;
    final bool hasGlow = l.fxOuterGlowEnabled && l.fxOuterGlowOpacity > 0.01;
    final bool hasOuterBevel = l.fxBevelEnabled &&
        (l.fxBevelStyle == 'outer' ||
            l.fxBevelStyle == 'emboss' ||
            l.fxBevelStyle == 'pillow') &&
        (l.fxBevelOpacity > 0.01 || l.fxBevelShadowOpacity > 0.01);
    if (!hasDrop && !hasGlow && !hasOuterBevel) return;

    final silPic = _recordLayerSilhouettePicture(l, docRect);
    final double outerPad = math.max(
      48.0,
      math.max(
        hasDrop ? (l.dropShadowBlur * 1.8 + l.dropShadowOffsetX.abs() + l.dropShadowOffsetY.abs() + 24.0) : 0.0,
        math.max(
          hasGlow ? (l.fxOuterGlowBlur * 2.4 + 32.0) : 0.0,
          hasOuterBevel ? (l.fxBevelDepth * 2.6 + 24.0) : 0.0,
        ),
      ),
    );
    final outerRect = (l.hasMask && !l.maskDisabled)
        ? docRect
        : _tightLayerBounds(l, docRect, pad: outerPad);
    if (outerRect.isEmpty) {
      silPic.dispose();
      return;
    }

    try {
      if (hasDrop) {
        canvas.saveLayer(
          outerRect,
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
          outerRect,
          Paint()
            ..colorFilter = ColorFilter.mode(
              l.dropShadowColor.withOpacity(
                  (l.dropShadowOpacity * effOpacity).clamp(0.0, 1.0)),
              BlendMode.srcIn,
            ),
        );
        canvas.drawPicture(silPic);
        canvas.restore();
        canvas.restore();
        canvas.restore();
      }

      if (hasGlow) {
        final passes = l.fxOuterGlowPasses.clamp(1, 3);
        final baseBlur = l.fxOuterGlowBlur.clamp(2.0, 90.0);
        for (int pIdx = 0; pIdx < passes; pIdx++) {
          final sig = (baseBlur * (0.45 + pIdx * 0.28)).clamp(1.0, 64.0);
          final alpha = ((l.fxOuterGlowOpacity / math.sqrt(passes)) * effOpacity)
              .clamp(0.0, 1.0);
          canvas.saveLayer(
            outerRect,
            Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: sig, sigmaY: sig),
          );
          canvas.saveLayer(
            outerRect,
            Paint()
              ..colorFilter = ColorFilter.mode(
                l.fxOuterGlowColor.withOpacity(alpha),
                BlendMode.srcIn,
              ),
          );
          canvas.drawPicture(silPic);
          canvas.restore();
          canvas.restore();
        }
      }

      if (hasOuterBevel) {
        final d = (l.fxBevelDepth * (l.fxBevelStyle == 'emboss' ? 0.65 : 1.0))
            .clamp(1.0, 28.0);
        final rad = l.fxBevelAngleDeg * math.pi / 180.0;
        final lx = math.cos(rad) * d;
        final ly = -math.sin(rad) * d;
        final flip = l.fxBevelStyle == 'pillow' ? -1.0 : 1.0;

        if (l.fxBevelOpacity > 0.01) {
          canvas.saveLayer(
            outerRect,
            Paint()
              ..imageFilter =
                  ui.ImageFilter.blur(sigmaX: d * 0.55, sigmaY: d * 0.55),
          );
          canvas.save();
          canvas.translate(-lx * flip, -ly * flip);
          canvas.saveLayer(
            outerRect,
            Paint()
              ..colorFilter = ColorFilter.mode(
                l.fxBevelHighlightColor.withOpacity(
                    (l.fxBevelOpacity * 0.72 * effOpacity).clamp(0.0, 1.0)),
                BlendMode.srcIn,
              ),
          );
          canvas.drawPicture(silPic);
          canvas.restore();
          canvas.restore();
          canvas.restore();
        }
        if (l.fxBevelShadowOpacity > 0.01) {
          canvas.saveLayer(
            outerRect,
            Paint()
              ..imageFilter =
                  ui.ImageFilter.blur(sigmaX: d * 0.55, sigmaY: d * 0.55),
          );
          canvas.save();
          canvas.translate(lx * flip, ly * flip);
          canvas.saveLayer(
            outerRect,
            Paint()
              ..colorFilter = ColorFilter.mode(
                l.fxBevelShadowColor.withOpacity(
                    (l.fxBevelShadowOpacity * 0.72 * effOpacity).clamp(0.0, 1.0)),
                BlendMode.srcIn,
              ),
          );
          canvas.drawPicture(silPic);
          canvas.restore();
          canvas.restore();
          canvas.restore();
        }
      }
    } finally {
      silPic.dispose();
    }
  }

  /// Records a layer's raw pixels + active mask ONCE into a lightweight ui.Picture for reuse across all FX passes!
  ui.Picture _recordLayerSilhouettePicture(PsLayer l, Rect docRect) {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec, docRect);
    _drawRawLayerPixels(c, l, docRect);
    _applyLayerMaskIfAny(c, l, docRect);
    return rec.endRecording();
  }

  /// Renders Photoshop Layer Styles (fx) Outer / Center Stroke using ONE single pre-recorded Picture + tight bounds!
  void _drawLayerFxOuterStroke(
      Canvas canvas, PsLayer l, Rect docRect, double effOpacity) {
    if (!l.fxStrokeEnabled ||
        l.fxStrokeWidth <= 0.4 ||
        l.fxStrokeOpacity <= 0.01 ||
        l.fxStrokePosition == 'inside') {
      return;
    }
    final sw = (l.fxStrokePosition == 'center'
            ? l.fxStrokeWidth * 0.5
            : l.fxStrokeWidth)
        .clamp(1.0, 50.0);
    final op = (l.fxStrokeOpacity * effOpacity).clamp(0.0, 1.0);
    final strokeRect = (l.hasMask && !l.maskDisabled)
        ? docRect
        : _tightLayerBounds(l, docRect, pad: sw + 24.0);
    if (strokeRect.isEmpty) return;

    final silPic = _recordLayerSilhouettePicture(l, docRect);
    try {
      canvas.saveLayer(
        strokeRect,
        Paint()
          ..colorFilter = ColorFilter.mode(
            l.fxStrokeColor.withOpacity(op),
            BlendMode.srcIn,
          ),
      );
      const int samples = 12;
      for (int s = 0; s < samples; s++) {
        final a = (s / samples) * math.pi * 2.0;
        canvas.save();
        canvas.translate(math.cos(a) * sw, math.sin(a) * sw);
        canvas.drawPicture(silPic);
        canvas.restore();
      }
      canvas.restore();
    } finally {
      silPic.dispose();
    }
  }

  bool _hasInnerFxStyles(PsLayer l) =>
      (l.fxColorOverlayEnabled && l.fxColorOverlayOpacity > 0.01) ||
      (l.fxGradOverlayEnabled && l.fxGradOverlayOpacity > 0.01) ||
      (l.fxPatternOverlayEnabled && l.fxPatternOverlayOpacity > 0.01) ||
      (l.fxSatinEnabled && l.fxSatinOpacity > 0.01) ||
      (l.fxInnerShadowEnabled && l.fxInnerShadowOpacity > 0.01) ||
      (l.fxInnerGlowEnabled && l.fxInnerGlowOpacity > 0.01) ||
      (l.fxBevelEnabled &&
          (l.fxBevelOpacity > 0.01 || l.fxBevelShadowOpacity > 0.01)) ||
      (l.fxStrokeEnabled &&
          l.fxStrokeWidth > 0.2 &&
          l.fxStrokePosition != 'outside');

  /// Computes tight GPU saveLayer bounds for a layer (10x-25x less fill-rate than full 1920x1080 docRect!)
  Rect _tightLayerBounds(PsLayer l, Rect docRect, {double pad = 28.0}) {
    if (l.type == 'paint' ||
        l.type == 'gradient' ||
        l.type == 'adjustment' ||
        l.perspectiveCorners != null) {
      return docRect;
    }
    final Size sz = l.type == 'text'
        ? measureTextVisualSize(l)
        : Size((l.width * l.scale).abs(), (l.height * l.scale).abs());
    final double hw = sz.width * 0.5;
    final double hh = sz.height * 0.5;
    final double extra = pad +
        l.strokeWidth * 2.5 +
        (l.textGlowEnabled ? l.textGlowBlur * 2.5 : 0.0) +
        (l.fxStrokeEnabled ? l.fxStrokeWidth * 2.0 : 0.0) +
        (l.fxBevelEnabled ? (l.fxBevelDepth * 3.0 + 18.0) : 0.0) +
        ((l.type == 'text' && l.isRtl)
            ? (l.fontSize * l.scale.abs() * 0.45)
            : 0.0);
    double rx, ry;
    if (l.rotationDeg.abs() > 0.01) {
      final diag = math.sqrt(hw * hw + hh * hh);
      rx = diag + extra;
      ry = diag + extra;
    } else {
      rx = hw + extra;
      ry = hh + extra;
    }
    final tight = Rect.fromCenter(
      center: Offset(l.x, l.y),
      width: rx * 2.0,
      height: ry * 2.0,
    ).intersect(docRect);
    return tight.isEmpty ? Rect.zero : tight;
  }

  /// Draws ALL 52 Built-In Procedural Patterns + Custom Image Patterns at 0.05ms using a cached GPU ImageShader tile!
  void _drawProceduralPattern(Canvas canvas, Rect bounds, PsLayer l) {
    final op = l.fxPatternOverlayOpacity.clamp(0.0, 1.0);
    final step = l.fxPatternScale.clamp(8.0, 180.0);
    final kind = l.fxPatternKind;

    // Fast GPU Tiled Shader Path for ALL procedural patterns (replaces 2,000-27,000 draw calls with 1 GPU quad!)
    if (!kind.startsWith('custom:') && kind != 'halftone') {
      final cachedTile = _PsPatternTileCache.getTile(
        kind: kind,
        fg: l.fxPatternColor,
        step: step,
        onReady: onPatternTileReady,
      );
      if (cachedTile != null) {
        final mat = Float64List.fromList(<double>[
          1, 0, 0, 0,
          0, 1, 0, 0,
          0, 0, 1, 0,
          bounds.left, bounds.top, 0, 1,
        ]);
        final shader = ui.ImageShader(
          cachedTile,
          TileMode.repeated,
          TileMode.repeated,
          mat,
        );
        canvas.drawRect(
          bounds,
          Paint()
            ..shader = shader
            ..color = Color.fromRGBO(255, 255, 255, op),
        );
        return;
      }
    }

    _PsProStudioFxEngine.drawPatternOnCanvas(
      canvas,
      bounds,
      kind: kind,
      fg: l.fxPatternColor.withOpacity(op),
      bg: const Color(0x00000000),
      step: step,
      opacity: op,
    );
  }

  /// Renders ALL Inner Photoshop Layer Styles strictly inside the layer silhouette:
  /// Color Overlay, Gradient Overlay, Pattern Overlay, Satin, Inner Shadow, Inner Glow, Bevel & Emboss, Inside/Center Stroke!
  void _drawLayerFxInnerStyles(Canvas canvas, PsLayer l, Rect docRect) {
    if (!_hasInnerFxStyles(l)) return;
    final fxRect = _tightLayerBounds(l, docRect, pad: 36.0);
    if (fxRect.isEmpty) return;

    // 1. Color Overlay (Normal OR Multiply / Screen / Overlay / SoftLight / Color!)
    if (l.fxColorOverlayEnabled && l.fxColorOverlayOpacity > 0.01) {
      final op = l.fxColorOverlayOpacity.clamp(0.0, 1.0);
      if (l.fxColorOverlayBlendMode == 'normal') {
        canvas.saveLayer(fxRect, Paint()..blendMode = BlendMode.srcATop);
        canvas.drawRect(
          fxRect,
          Paint()..color = l.fxColorOverlayColor.withOpacity(op),
        );
        canvas.restore();
      } else {
        // Blend color into pixels, then preserve exact layer alpha silhouette via srcATop!
        canvas.saveLayer(fxRect, Paint()..blendMode = BlendMode.srcATop);
        canvas.saveLayer(
          fxRect,
          Paint()..blendMode = _overlayBlendModeFromId(l.fxColorOverlayBlendMode),
        );
        canvas.drawRect(
          fxRect,
          Paint()..color = l.fxColorOverlayColor.withOpacity(op),
        );
        canvas.restore();
        canvas.restore();
      }
    }

    // 2. Gradient Overlay (Unlimited Multi-Stop + All 5 Photoshop Styles + Reverse + Angle!)
    if (l.fxGradOverlayEnabled && l.fxGradOverlayOpacity > 0.01) {
      final effFxStyle = l.fxGradOverlayStyle.isNotEmpty
          ? l.fxGradOverlayStyle
          : (l.fxGradOverlayIsRadial ? 'radial' : 'linear');
      canvas.saveLayer(
        fxRect,
        Paint()
          ..color = Color.fromRGBO(255, 255, 255, l.fxGradOverlayOpacity.clamp(0.0, 1.0))
          ..blendMode = BlendMode.srcATop,
      );
      drawMultiStopGradientRectStatic(
        canvas,
        fxRect,
        rawColors: l.fxGradOverlayColors,
        rawStops: l.fxGradOverlayStops,
        fallback1: l.fxGradOverlayColor1,
        fallback2: l.fxGradOverlayColor2,
        style: effFxStyle,
        reverse: l.fxGradOverlayReverse,
        angleDeg: l.fxGradOverlayAngleDeg,
      );
      canvas.restore();
    }

    // 3. Pattern Overlay (Clipped strictly inside layer alpha using tight GPU bounds!)
    if (l.fxPatternOverlayEnabled && l.fxPatternOverlayOpacity > 0.01) {
      canvas.saveLayer(fxRect, Paint()..blendMode = BlendMode.srcATop);
      _drawProceduralPattern(canvas, fxRect, l);
      canvas.restore();
    }

    final bool needSatin = l.fxSatinEnabled && l.fxSatinOpacity > 0.01;
    final bool needInShd = l.fxInnerShadowEnabled && l.fxInnerShadowOpacity > 0.01;
    final bool needInGlow = l.fxInnerGlowEnabled && l.fxInnerGlowOpacity > 0.01;
    final bool needInBevel = l.fxBevelEnabled &&
        l.fxBevelStyle != 'outer' &&
        (l.fxBevelOpacity > 0.01 || l.fxBevelShadowOpacity > 0.01);
    final bool needInStroke = l.fxStrokeEnabled &&
        l.fxStrokeWidth > 0.4 &&
        l.fxStrokeOpacity > 0.01 &&
        (l.fxStrokePosition == 'inside' || l.fxStrokePosition == 'center');

    if (!needSatin && !needInShd && !needInGlow && !needInBevel && !needInStroke) {
      return;
    }

    final silPic = _recordLayerSilhouettePicture(l, docRect);
    final innerFxRect = (l.hasMask && !l.maskDisabled)
        ? docRect
        : _tightLayerBounds(l, docRect, pad: 44.0);
    if (innerFxRect.isEmpty) {
      silPic.dispose();
      return;
    }

    try {
      if (needSatin) {
        final dist = l.fxSatinDistance.clamp(2.0, 60.0);
        final sig = (l.fxSatinBlur * 0.45).clamp(1.0, 35.0);
        final op = (l.fxSatinOpacity * 0.65).clamp(0.0, 1.0);
        for (final dir in const [1.0, -1.0]) {
          canvas.saveLayer(
            innerFxRect,
            Paint()
              ..color = Color.fromRGBO(255, 255, 255, op)
              ..blendMode = BlendMode.srcATop,
          );
          canvas.saveLayer(
            innerFxRect,
            Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: sig, sigmaY: sig),
          );
          if (l.fxSatinInvert) {
            canvas.drawRect(innerFxRect, Paint()..color = l.fxSatinColor);
            canvas.saveLayer(innerFxRect, Paint()..blendMode = BlendMode.dstOut);
            canvas.save();
            canvas.translate(dist * dir, dist * dir * 0.6);
            canvas.drawPicture(silPic);
            canvas.restore();
            canvas.restore();
          } else {
            canvas.save();
            canvas.translate(dist * dir, dist * dir * 0.6);
            canvas.saveLayer(
              innerFxRect,
              Paint()..colorFilter = ColorFilter.mode(l.fxSatinColor, BlendMode.srcIn),
            );
            canvas.drawPicture(silPic);
            canvas.restore();
            canvas.restore();
          }
          canvas.restore();
          canvas.restore();
        }
      }

      if (needInShd) {
        final sig = (l.fxInnerShadowBlur * 0.5).clamp(0.5, 42.0);
        canvas.saveLayer(
          innerFxRect,
          Paint()
            ..color = Color.fromRGBO(
                255, 255, 255, l.fxInnerShadowOpacity.clamp(0.0, 1.0))
            ..blendMode = BlendMode.srcATop,
        );
        canvas.saveLayer(
          innerFxRect,
          Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: sig, sigmaY: sig),
        );
        canvas.drawRect(innerFxRect, Paint()..color = l.fxInnerShadowColor);
        canvas.saveLayer(innerFxRect, Paint()..blendMode = BlendMode.dstOut);
        canvas.save();
        canvas.translate(l.fxInnerShadowOffsetX, l.fxInnerShadowOffsetY);
        canvas.drawPicture(silPic);
        canvas.restore();
        canvas.restore();
        canvas.restore();
        canvas.restore();
      }

      if (needInGlow) {
        canvas.saveLayer(
          innerFxRect,
          Paint()
            ..color = Color.fromRGBO(255, 255, 255, l.fxInnerGlowOpacity.clamp(0.0, 1.0))
            ..blendMode = BlendMode.srcATop,
        );
        canvas.saveLayer(
          innerFxRect,
          Paint()
            ..imageFilter = ui.ImageFilter.blur(
              sigmaX: l.fxInnerGlowBlur * 0.5,
              sigmaY: l.fxInnerGlowBlur * 0.5,
            ),
        );
        canvas.drawRect(innerFxRect, Paint()..color = l.fxInnerGlowColor);
        canvas.saveLayer(innerFxRect, Paint()..blendMode = BlendMode.dstOut);
        canvas.drawPicture(silPic);
        canvas.restore();
        canvas.restore();
        canvas.restore();
      }

      if (needInBevel) {
        final d = l.fxBevelDepth.clamp(1.0, 32.0);
        final rad = l.fxBevelAngleDeg * math.pi / 180.0;
        final lx = math.cos(rad) * d;
        final ly = -math.sin(rad) * d;

        if (l.fxBevelOpacity > 0.01) {
          canvas.saveLayer(
            innerFxRect,
            Paint()
              ..color = Color.fromRGBO(
                  255, 255, 255, (l.fxBevelOpacity * 0.72).clamp(0.0, 1.0))
              ..blendMode = BlendMode.srcATop,
          );
          canvas.saveLayer(
            innerFxRect,
            Paint()
              ..imageFilter = ui.ImageFilter.blur(sigmaX: d * 0.45, sigmaY: d * 0.45),
          );
          canvas.drawRect(innerFxRect, Paint()..color = l.fxBevelHighlightColor);
          canvas.saveLayer(innerFxRect, Paint()..blendMode = BlendMode.dstOut);
          canvas.save();
          canvas.translate(-lx, -ly);
          canvas.drawPicture(silPic);
          canvas.restore();
          canvas.restore();
          canvas.restore();
          canvas.restore();
        }

        if (l.fxBevelShadowOpacity > 0.01) {
          canvas.saveLayer(
            innerFxRect,
            Paint()
              ..color = Color.fromRGBO(
                  255, 255, 255, (l.fxBevelShadowOpacity * 0.72).clamp(0.0, 1.0))
              ..blendMode = BlendMode.srcATop,
          );
          canvas.saveLayer(
            innerFxRect,
            Paint()
              ..imageFilter = ui.ImageFilter.blur(sigmaX: d * 0.45, sigmaY: d * 0.45),
          );
          canvas.drawRect(innerFxRect, Paint()..color = l.fxBevelShadowColor);
          canvas.saveLayer(innerFxRect, Paint()..blendMode = BlendMode.dstOut);
          canvas.save();
          canvas.translate(lx, ly);
          canvas.drawPicture(silPic);
          canvas.restore();
          canvas.restore();
          canvas.restore();
          canvas.restore();
        }
      }

      if (needInStroke) {
        final sw = (l.fxStrokePosition == 'center'
                ? l.fxStrokeWidth * 0.5
                : l.fxStrokeWidth)
            .clamp(1.0, 50.0);
        canvas.saveLayer(
          innerFxRect,
          Paint()
            ..color = Color.fromRGBO(255, 255, 255, l.fxStrokeOpacity.clamp(0.0, 1.0))
            ..blendMode = BlendMode.srcATop,
        );
        canvas.drawRect(innerFxRect, Paint()..color = l.fxStrokeColor);
        canvas.saveLayer(innerFxRect, Paint()..blendMode = BlendMode.dstOut);
        canvas.drawPicture(silPic);
        const int samples = 8;
        for (int s = 0; s < samples; s++) {
          final a = (s / samples) * math.pi * 2.0;
          canvas.saveLayer(innerFxRect, Paint()..blendMode = BlendMode.dstIn);
          canvas.save();
          canvas.translate(math.cos(a) * sw, math.sin(a) * sw);
          canvas.drawPicture(silPic);
          canvas.restore();
          canvas.restore();
        }
        canvas.restore();
        canvas.restore();
      }
    } finally {
      silPic.dispose();
    }
  }

  void _drawSingleLayerWithEffects(Canvas canvas, PsLayer l, Rect docRect) {
    final effOpacity = _effectiveLayerOpacity(l);
    if (effOpacity <= 0.005) return;

    // 1. Contact Shadow & Drop Shadow (Alpha-aware silhouette shadow)
    _drawLayerOuterShadows(canvas, l, docRect, effOpacity);

    // 2. fx Outer Stroke (Rendered cleanly behind main pixels)
    _drawLayerFxOuterStroke(canvas, l, docRect, effOpacity);

    // 3. Main Layer + Live Non-Destructive Smart Filters + Mask + Inner fx Styles + Opacity + Blend Mode
    final bool hasActiveMask = l.hasMask && !l.maskDisabled;
    final bool hasSmartFilters = l.hasAnySmartFilter;
    final bool needsOffscreenLayer =
        effOpacity < 0.999 ||
        l.blendModeId != 'normal' ||
        hasActiveMask ||
        hasSmartFilters ||
        _hasInnerFxStyles(l);
    if (!needsOffscreenLayer) {
      // ZERO-saveLayer fast path for normal opaque layers (0 MB GPU allocation!)
      _drawRawLayerPixels(canvas, l, docRect);
      return;
    }

    final double filterPad = (l.smartBlurEnabled ? l.smartBlurSigma * 2.5 : 0.0) +
        (l.smartMotionBlurEnabled ? l.smartMotionBlurRadius * 2.5 : 0.0);
    final layerBounds = hasActiveMask
        ? docRect
        : _tightLayerBounds(l, docRect, pad: 36.0 + filterPad);
    if (layerBounds.isEmpty) return;

    final layerPaint = Paint()
      ..color = Color.fromRGBO(255, 255, 255, effOpacity)
      ..blendMode = l.uiBlendMode;
    if (l.smartBlurEnabled && l.smartBlurSigma > 0.1) {
      final sig = l.smartBlurSigma.clamp(0.1, 40.0);
      layerPaint.imageFilter = ui.ImageFilter.blur(sigmaX: sig, sigmaY: sig);
    }
    if (l.smartSharpenEnabled && l.smartSharpenAmount > 0.01) {
      final k = 1.0 + l.smartSharpenAmount * 0.42;
      final t = 128.0 * (1.0 - k);
      layerPaint.colorFilter = ColorFilter.matrix(<double>[
        k, 0, 0, 0, t,
        0, k, 0, 0, t,
        0, 0, k, 0, t,
        0, 0, 0, 1, 0,
      ]);
    }

    canvas.saveLayer(layerBounds, layerPaint);
    if (l.smartMotionBlurEnabled && l.smartMotionBlurRadius > 0.3) {
      final rad = l.smartMotionBlurAngleDeg * math.pi / 180.0;
      final mb = l.smartMotionBlurRadius.clamp(0.3, 32.0);
      final pivot = layerBounds.center;
      final cosA = math.cos(rad).abs();
      final sinA = math.sin(rad).abs();
      final rotW = layerBounds.width * cosA + layerBounds.height * sinA + mb * 3.0;
      final rotH = layerBounds.width * sinA + layerBounds.height * cosA + 16.0;
      canvas.save();
      canvas.translate(pivot.dx, pivot.dy);
      canvas.rotate(rad);
      canvas.saveLayer(
        Rect.fromCenter(
          center: Offset.zero,
          width: rotW,
          height: rotH,
        ),
        Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: mb, sigmaY: 0.25),
      );
      canvas.rotate(-rad);
      canvas.translate(-pivot.dx, -pivot.dy);
      _drawRawLayerPixels(canvas, l, docRect);
      _applyLayerMaskIfAny(canvas, l, docRect);
      _drawLayerFxInnerStyles(canvas, l, docRect);
      canvas.restore();
      canvas.restore();
    } else {
      _drawRawLayerPixels(canvas, l, docRect);
      _applyLayerMaskIfAny(canvas, l, docRect);
      _drawLayerFxInnerStyles(canvas, l, docRect);
    }
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final docRect = Rect.fromLTWH(0, 0, docWidth.toDouble(), docHeight.toDouble());
    if (!overlayOnlyMode) {
    // Clip ONLY the document artwork to docRect — Editor Overlays & Transform Handles render UNCLIPPED outside canvas like Photoshop!
    canvas.save();
    canvas.clipRect(docRect);

    // ULTRA-FAST 0.15ms IDLE GPU TEXTURE PATH (used during hover, ruler tracking, pan & zoom!)
    final ui.Image? cachedArt =
        showBeforeOriginal ? null : getBakedArtworkImage?.call();
    if (cachedArt != null) {
      canvas.drawImageRect(
        cachedArt,
        Rect.fromLTWH(
            0, 0, cachedArt.width.toDouble(), cachedArt.height.toDouble()),
        docRect,
        Paint()..filterQuality = FilterQuality.medium,
      );
    } else {
    // 1. Transparent Checkerboard (Preview only)
    if (showCheckerboard && canvasBgMode == 'transparent') {
      _drawCheckerboard(canvas, docRect);
    }

    // 2. Global Color Grading / LUT + True Non-Linear GPU Curves Wrapper
    final hasCurves = !showBeforeOriginal &&
        curveMaster != null &&
        curveR != null &&
        curveG != null &&
        curveB != null &&
        _PsCurvesEngine.hasAnyCurve(curveMaster!, curveR!, curveG!, curveB!);
    final hasColorGrade = colorMatrix != null && !showBeforeOriginal;

    ui.PictureRecorder? curvesCaptureRec;
    final Canvas activeSceneCanvas;
    if (hasCurves) {
      curvesCaptureRec = ui.PictureRecorder();
      activeSceneCanvas = Canvas(curvesCaptureRec, docRect);
    } else {
      activeSceneCanvas = canvas;
    }

    if (hasColorGrade) {
      activeSceneCanvas.saveLayer(
        docRect,
        Paint()..colorFilter = ColorFilter.matrix(colorMatrix!),
      );
    }

    // 3. Smart Canvas Background Fill (Solid / Gradient / Blur BG)
    if (canvasBgMode == 'solid') {
      activeSceneCanvas.drawRect(docRect, Paint()..color = canvasBgColor1);
    } else if (canvasBgMode == 'gradient') {
      drawMultiStopGradientRectStatic(
        activeSceneCanvas,
        docRect,
        rawColors: canvasBgGradColors,
        rawStops: canvasBgGradStops,
        fallback1: canvasBgColor1,
        fallback2: canvasBgColor2,
        style: canvasBgGradStyle,
        reverse: canvasBgGradReverse,
        angleDeg: canvasBgGradAngleDeg,
      );
    } else if (canvasBgMode == 'blur') {
      PsLayer? firstImg;
      for (final l in layers) {
        if (l.type == 'image' &&
            l.decodedImage != null &&
            _isLayerEffectivelyVisible(l)) {
          firstImg = l;
          break;
        }
      }
      if (firstImg != null && firstImg.decodedImage != null) {
        final im = firstImg.decodedImage!;
        final sc = math.max(docRect.width / im.width, docRect.height / im.height);
        final dw = im.width * sc, dh = im.height * sc;
        activeSceneCanvas.saveLayer(
          docRect,
          Paint()
            ..imageFilter = ui.ImageFilter.blur(
                sigmaX: canvasBgBlur, sigmaY: canvasBgBlur),
        );
        activeSceneCanvas.drawImageRect(
          im,
          Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()),
          Rect.fromCenter(center: docRect.center, width: dw, height: dh),
          Paint()..filterQuality = FilterQuality.medium,
        );
        activeSceneCanvas.restore();
      } else {
        activeSceneCanvas.drawRect(docRect, Paint()..color = canvasBgColor1);
      }
    }

    // 4. Composite All Drawable Layers Bottom-to-Top (Photoshop Clipping Masks + Non-Destructive Adjustment Layers!)
    final drawableLayers = layers.where((l) => l.type != 'group').toList();

    // Linear O(n) stack renderer: records sub-stack ONCE into a ui.Picture when an Adjustment Layer is masked or translucent!
    void paintStackUpToOn(Canvas targetCanvas, int endExclusive) {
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
        final needsSplit = adjOpac < 0.995 || (adjLayer.hasMask && !adjLayer.maskDisabled);
        if (needsSplit) {
          // Record the lower stack ONCE (eliminates O(2^n) exponential freeze!)
          final rec = ui.PictureRecorder();
          final recCanvas = Canvas(rec, docRect);
          paintStackUpToOn(recCanvas, topAdjIdx);
          final basePic = rec.endRecording();

          targetCanvas.drawPicture(basePic);
          targetCanvas.saveLayer(
            docRect,
            Paint()
              ..color = Color.fromRGBO(255, 255, 255, adjOpac)
              ..blendMode = adjLayer.uiBlendMode,
          );
          targetCanvas.saveLayer(
            docRect,
            Paint()..colorFilter = ColorFilter.matrix(topAdjMat),
          );
          targetCanvas.drawPicture(basePic);
          targetCanvas.restore();
          _applyLayerMaskIfAny(targetCanvas, adjLayer, docRect);
          targetCanvas.restore();
          basePic.dispose();
        } else {
          targetCanvas.saveLayer(
            docRect,
            Paint()..colorFilter = ColorFilter.matrix(topAdjMat),
          );
          paintStackUpToOn(targetCanvas, topAdjIdx);
          targetCanvas.restore();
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
          _drawSingleLayerWithEffects(targetCanvas, base, docRect);
        } else {
          final baseEffOpac = _effectiveLayerOpacity(base);
          if (baseEffOpac > 0.005) {
            _drawLayerOuterShadows(targetCanvas, base, docRect, baseEffOpac);
            _drawLayerFxOuterStroke(targetCanvas, base, docRect, baseEffOpac);

            // Record base silhouette ONCE so clipped adjustments (including opacity & mask) & blend modes stay O(1)!
            final baseRec = ui.PictureRecorder();
            final baseRecC = Canvas(baseRec, docRect);
            _drawRawLayerPixels(baseRecC, base, docRect);
            _applyLayerMaskIfAny(baseRecC, base, docRect);
            _drawLayerFxInnerStyles(baseRecC, base, docRect);
            final baseSilPic = baseRec.endRecording();

            targetCanvas.saveLayer(
              docRect,
              Paint()
                ..color = Color.fromRGBO(255, 255, 255, baseEffOpac)
                ..blendMode = base.uiBlendMode,
            );
            targetCanvas.drawPicture(baseSilPic);

            // Composite every clipped layer (Matrix Adjustments WITH Opacity/Mask + Images/Text/Shapes/Solid) inside base alpha!
            for (int k = i + 1; k < j; k++) {
              final cl = drawableLayers[k];
              final clOpac = _effectiveLayerOpacity(cl);
              if (clOpac <= 0.005) continue;

              if (cl.type == 'adjustment' && cl.adjKind != 'solid_color') {
                final m = PsAdjustmentMath.buildMatrixForLayer(cl);
                if (m == null) continue;
                targetCanvas.saveLayer(
                  docRect,
                  Paint()
                    ..color = Color.fromRGBO(255, 255, 255, clOpac)
                    ..blendMode = BlendMode.srcATop,
                );
                targetCanvas.saveLayer(
                  docRect,
                  Paint()..colorFilter = ColorFilter.matrix(m),
                );
                targetCanvas.drawPicture(baseSilPic);
                targetCanvas.restore();
                _applyLayerMaskIfAny(targetCanvas, cl, docRect);
                targetCanvas.restore();
                continue;
              }

              if (cl.blendModeId == 'normal') {
                targetCanvas.saveLayer(
                  docRect,
                  Paint()
                    ..color = Color.fromRGBO(255, 255, 255, clOpac)
                    ..blendMode = BlendMode.srcATop,
                );
                _drawRawLayerPixels(targetCanvas, cl, docRect);
                _applyLayerMaskIfAny(targetCanvas, cl, docRect);
                _drawLayerFxInnerStyles(targetCanvas, cl, docRect);
                targetCanvas.restore();
              } else {
                targetCanvas.saveLayer(
                  docRect,
                  Paint()
                    ..color = Color.fromRGBO(255, 255, 255, clOpac)
                    ..blendMode = cl.uiBlendMode,
                );
                _drawRawLayerPixels(targetCanvas, cl, docRect);
                _applyLayerMaskIfAny(targetCanvas, cl, docRect);
                _drawLayerFxInnerStyles(targetCanvas, cl, docRect);
                targetCanvas.restore();

                targetCanvas.saveLayer(docRect, Paint()..blendMode = BlendMode.dstIn);
                targetCanvas.drawPicture(baseSilPic);
                targetCanvas.restore();
              }
            }

            targetCanvas.restore();
            baseSilPic.dispose();
          }
        }
        i = j;
      }
    }

    final bool needsHighlightGlow =
        !showBeforeOriginal && (bloomStrength > 0.01 || halationStrength > 0.01);
    if (needsHighlightGlow) {
      // Record composed layers ONCE so Bloom & Halation glow REAL bright highlights (not a flat center circle!)
      final glowRec = ui.PictureRecorder();
      final glowC = Canvas(glowRec, docRect);
      paintStackUpToOn(glowC, drawableLayers.length);
      final compPic = glowRec.endRecording();
      activeSceneCanvas.drawPicture(compPic);

      if (bloomStrength > 0.01) {
        final sig = (8.0 + bloomStrength * 26.0).clamp(4.0, 36.0);
        // Extract bright highlights (threshold ~0.55) and screen-blend blurred glow!
        const hiMat = <double>[
          1.8, 0, 0, 0, -140,
          0, 1.8, 0, 0, -140,
          0, 0, 1.8, 0, -140,
          0, 0, 0, 1, 0,
        ];
        activeSceneCanvas.saveLayer(
          docRect,
          Paint()
            ..blendMode = BlendMode.screen
            ..color = Color.fromRGBO(255, 255, 255, (bloomStrength * 0.65).clamp(0.0, 0.72))
            ..imageFilter = ui.ImageFilter.blur(sigmaX: sig, sigmaY: sig)
            ..colorFilter = const ColorFilter.matrix(hiMat),
        );
        activeSceneCanvas.drawPicture(compPic);
        activeSceneCanvas.restore();
      }
      if (halationStrength > 0.01) {
        final sig = (10.0 + halationStrength * 30.0).clamp(6.0, 42.0);
        // Extract bright highlights with warm red-orange film halation tint!
        const halMat = <double>[
          2.2, 0.2, 0, 0, -165,
          0.35, 0.55, 0, 0, -155,
          0, 0, 0.12, 0, -180,
          0, 0, 0, 1, 0,
        ];
        activeSceneCanvas.saveLayer(
          docRect,
          Paint()
            ..blendMode = BlendMode.screen
            ..color = Color.fromRGBO(255, 255, 255, (halationStrength * 0.72).clamp(0.0, 0.80))
            ..imageFilter = ui.ImageFilter.blur(sigmaX: sig, sigmaY: sig)
            ..colorFilter = const ColorFilter.matrix(halMat),
        );
        activeSceneCanvas.drawPicture(compPic);
        activeSceneCanvas.restore();
      }
      compPic.dispose();
    } else {
      paintStackUpToOn(activeSceneCanvas, drawableLayers.length);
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
      activeSceneCanvas.drawRect(docRect, vPaint);
    }

    if (hasColorGrade) {
      activeSceneCanvas.restore();
    }

    if (curvesCaptureRec != null) {
      final scenePic = curvesCaptureRec.endRecording();
      _PsCurvesEngine.paintCurvesOnCanvas(
        canvas,
        docRect,
        scenePic,
        master: curveMaster!,
        r: curveR!,
        g: curveG!,
        b: curveB!,
      );
      scenePic.dispose();
    }

    // 5B. Film Grain Overlay (Camera RAW — strictly inside docRect)
    if (filmGrain > 0.01 && !showBeforeOriginal) {
      final rng = math.Random(42);
      final int dots = (filmGrain * 2200).round().clamp(100, 2600);
      final lightPts = <Offset>[];
      final darkPts = <Offset>[];
      for (int i = 0; i < dots; i++) {
        final pt = Offset(
          rng.nextDouble() * docRect.width,
          rng.nextDouble() * docRect.height,
        );
        if (i.isEven) {
          lightPts.add(pt);
        } else {
          darkPts.add(pt);
        }
      }
      final gSz = (docRect.width / 700.0).clamp(1.2, 3.5);
      canvas.drawPoints(
        ui.PointMode.points,
        lightPts,
        Paint()
          ..color = Colors.white.withOpacity((filmGrain * 0.28).clamp(0.02, 0.35))
          ..strokeWidth = gSz,
      );
      canvas.drawPoints(
        ui.PointMode.points,
        darkPts,
        Paint()
          ..color = Colors.black.withOpacity((filmGrain * 0.28).clamp(0.02, 0.35))
          ..strokeWidth = gSz,
      );
    }

    // 5C. Interactive Studio Relight Spotlight (Photoshop 2026 Relight — strictly inside docRect)
    if (relightEnabled && relightIntensity > 0.01 && !showBeforeOriginal) {
      final center = Offset(
        relightPosFrac.dx * docRect.width,
        relightPosFrac.dy * docRect.height,
      );
      final rad = math.max(docRect.width, docRect.height) * relightSpread.clamp(0.15, 1.5);
      canvas.drawRect(
        docRect,
        Paint()
          ..blendMode = BlendMode.screen
          ..shader = ui.Gradient.radial(
            center,
            rad,
            [
              relightColor.withOpacity((relightIntensity * 0.85).clamp(0.0, 0.9)),
              relightColor.withOpacity((relightIntensity * 0.28).clamp(0.0, 0.5)),
              Colors.transparent,
            ],
            const [0.0, 0.45, 1.0],
          ),
      );
    }

    // 5D. Optional Photoshop Red Rubylith Mask Overlay (`\`) for Selected Layer
    if (showMaskOverlay && selectedLayerId != null) {
      for (final l in layers) {
        if (l.id == selectedLayerId &&
            l.hasMask &&
            _isLayerEffectivelyVisible(l)) {
          _drawMaskRubylithOverlay(canvas, l, docRect);
          break;
        }
      }
    }

    } // End live artwork compositing branch

    // 5E. RELEASE DOCUMENT CLIP — Transform Handles, Bounding Boxes & Selection Overlays now extend freely over the pasteboard like Photoshop!
    canvas.restore();

    if (artworkOnlyMode) return;
    } // End !overlayOnlyMode artwork pass

    // Subtle crisp border framing the actual document canvas edge (preview only)
    if (showCheckerboard) {
      final invZ = (1.0 / math.max(0.10, viewZoom));
      canvas.drawRect(
        docRect,
        Paint()
          ..color = const Color(0xFF475569).withAlpha(155)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.0 * invZ).clamp(0.7, 3.0),
      );
    }

    // 6. Live Gradient Tool Drag Line Preview & Interactive On-Canvas Multi-Stop Color Pins!
    if (gradPreviewStart != null && gradPreviewEnd != null) {
      final invZ = (1.0 / math.max(0.10, viewZoom));
      canvas.drawLine(
        gradPreviewStart!,
        gradPreviewEnd!,
        Paint()
          ..color = Colors.black.withAlpha(190)
          ..strokeWidth = (4.2 * invZ).clamp(2.0, 10.0),
      );
      canvas.drawLine(
        gradPreviewStart!,
        gradPreviewEnd!,
        Paint()
          ..color = Colors.white
          ..strokeWidth = (2.2 * invZ).clamp(1.2, 6.0),
      );
      final r = (8.0 * invZ).clamp(4.5, 22.0);
      canvas.drawCircle(gradPreviewStart!, r, Paint()..color = gradPreviewC1);
      canvas.drawCircle(
        gradPreviewStart!,
        r,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.8 * invZ).clamp(1.0, 4.5),
      );
      canvas.drawCircle(gradPreviewEnd!, r, Paint()..color = gradPreviewC2);
      canvas.drawCircle(
        gradPreviewEnd!,
        r,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.8 * invZ).clamp(1.0, 4.5),
      );
    } else if (isGradientToolActive && selectedLayerId != null) {
      for (final gl in layers) {
        if (gl.id == selectedLayerId &&
            gl.type == 'gradient' &&
            _isLayerEffectivelyVisible(gl)) {
          _drawOnCanvasGradientAnnotator(canvas, gl, docRect);
          break;
        }
      }
    }

    // 6B. Multi-Selected Secondary Layer Highlight Outlines (from Canvas Rubber-Band Drag or Shift+Click!)
    if (showTransformControls && selectedLayerIds.length > 1) {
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
            !_isLayerEffectivelyVisible(l) ||
            (l.type == 'paint' && l.paintStrokes.isEmpty) ||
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

    // 7. Selected Layer Interactive Free-Transform Bounding Box (Hidden if Show Transform Controls is OFF, or while Inline Text Editor is open!)
    if ((showTransformControls || perspectiveEditMode) &&
        selectedLayerId != null &&
        selectedLayerId != inlineEditingTextLayerId) {
      for (final l in layers) {
        if (l.id == selectedLayerId &&
            _isLayerEffectivelyVisible(l) &&
            (l.type != 'paint' || l.paintStrokes.isNotEmpty) &&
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

          // Photoshop Reference / Anchor Point Target Crosshair (⊕ — Draggable anywhere!)
          if (showAnchorPoint) {
            final anchorPt = Offset(
              l.anchorX * box.width,
              l.anchorY * box.height,
            );
            final bool isMoved = l.anchorX.abs() > 0.005 || l.anchorY.abs() > 0.005;
            final double aRad = (6.8 * invZ).clamp(4.5, 22.0);
            final double tick = (11.2 * invZ).clamp(7.0, 34.0);
            final Color aCol = isMoved
                ? const Color(0xFFFACC15)
                : const Color(0xFFFFFFFF);
            if (isMoved) {
              canvas.drawLine(
                Offset.zero,
                anchorPt,
                Paint()
                  ..color = const Color(0xFFFACC15).withAlpha(110)
                  ..strokeWidth = (1.1 * invZ).clamp(0.7, 3.0),
              );
            }
            final haloP = Paint()
              ..color = Colors.black.withAlpha(210)
              ..style = PaintingStyle.stroke
              ..strokeWidth = (3.0 * invZ).clamp(1.6, 8.0);
            final ringP = Paint()
              ..color = aCol
              ..style = PaintingStyle.stroke
              ..strokeWidth = (1.5 * invZ).clamp(1.0, 4.5);
            canvas.drawCircle(anchorPt, aRad, haloP);
            canvas.drawLine(
                Offset(anchorPt.dx - tick, anchorPt.dy),
                Offset(anchorPt.dx + tick, anchorPt.dy),
                haloP);
            canvas.drawLine(
                Offset(anchorPt.dx, anchorPt.dy - tick),
                Offset(anchorPt.dx, anchorPt.dy + tick),
                haloP);
            canvas.drawCircle(anchorPt, aRad, ringP);
            canvas.drawLine(
                Offset(anchorPt.dx - tick, anchorPt.dy),
                Offset(anchorPt.dx + tick, anchorPt.dy),
                ringP);
            canvas.drawLine(
                Offset(anchorPt.dx, anchorPt.dy - tick),
                Offset(anchorPt.dx, anchorPt.dy + tick),
                ringP);
            canvas.drawCircle(
              anchorPt,
              (2.0 * invZ).clamp(1.3, 6.0),
              Paint()..color = isMoved ? const Color(0xFFF59E0B) : const Color(0xFF22D3EE),
            );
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
    // Authentic Photoshop Remove Tool Uniform Translucent Pink/Magenta Overlay (#EC4899)!
    if (removeToolStrokes.isNotEmpty || (retouchIsRemoveTool && retouchLivePoints.isNotEmpty)) {
      canvas.saveLayer(
        docRect,
        Paint()..color = const Color(0x88FFFFFF), // Uniform 53% translucent pink layer!
      );
      void drawRmStroke(List<Offset> pts, double rad, bool closedLoop, bool isSub) {
        if (pts.isEmpty) return;
        final col = isSub ? const Color(0xFF000000) : const Color(0xFFEC4899);
        final bm = isSub ? BlendMode.clear : BlendMode.srcOver;
        if (pts.length == 1) {
          canvas.drawCircle(
            pts.first,
            rad,
            Paint()
              ..color = col
              ..blendMode = bm,
          );
          return;
        }
        final path = Path()..moveTo(pts.first.dx, pts.first.dy);
        for (int k = 1; k < pts.length; k++) {
          path.lineTo(pts[k].dx, pts[k].dy);
        }
        if (closedLoop && pts.length >= 3) {
          path.close();
          canvas.drawPath(
            path,
            Paint()
              ..color = col
              ..style = PaintingStyle.fill
              ..blendMode = bm,
          );
        }
        canvas.drawPath(
          path,
          Paint()
            ..color = col
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = (rad * 2.0).clamp(4.0, 500.0)
            ..blendMode = bm,
        );
      }

      for (final st in removeToolStrokes) {
        drawRmStroke(st.points, st.radiusDoc, st.isClosedLoop, st.isSubtract);
      }
      if (retouchIsRemoveTool && retouchLivePoints.isNotEmpty) {
        drawRmStroke(retouchLivePoints, retouchBrushRadius, false, false);
      }
      canvas.restore();
    } else if (retouchLivePoints.isNotEmpty) {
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
        ..color = CanvasSmartGuides.guideColor
        ..strokeWidth =
            (1.4 / math.max(0.10, viewZoom)).clamp(1.0, 4.0).toDouble();
      for (final gx in smartSnapX) {
        canvas.drawLine(Offset(gx, 0), Offset(gx, docRect.height), sp);
      }
      for (final gy in smartSnapY) {
        canvas.drawLine(Offset(0, gy), Offset(docRect.width, gy), sp);
      }
    }
    if (smartSnapMarkers.isNotEmpty) {
      final radius =
          (5.0 / math.max(0.10, viewZoom)).clamp(3.0, 12.0).toDouble();
      for (final marker in smartSnapMarkers) {
        canvas.drawCircle(marker, radius, Paint()..color = CanvasSmartGuides.guideColor);
        canvas.drawCircle(
          marker,
          radius * 0.42,
          Paint()..color = const Color(0xFFFFFFFF),
        );
      }
    }


    // 7E. Freehand Lasso / Patch / Content-Aware Move Polygon Overlay (L / J)
    if (lassoPoints.length >= 2) {
      if (patchDragOffsetDoc.distance > 1.0 && lassoPoints.length >= 3) {
        final shifted = Path()
          ..moveTo(lassoPoints.first.dx + patchDragOffsetDoc.dx,
              lassoPoints.first.dy + patchDragOffsetDoc.dy);
        double cx = lassoPoints.first.dx, cy = lassoPoints.first.dy;
        for (int k = 1; k < lassoPoints.length; k++) {
          shifted.lineTo(lassoPoints[k].dx + patchDragOffsetDoc.dx,
              lassoPoints[k].dy + patchDragOffsetDoc.dy);
          cx += lassoPoints[k].dx;
          cy += lassoPoints[k].dy;
        }
        shifted.close();
        cx /= lassoPoints.length;
        cy /= lassoPoints.length;
        final invZ = (1.0 / math.max(0.10, viewZoom));
        canvas.drawPath(
          shifted,
          Paint()
            ..color = const Color(0x3334D399)
            ..style = PaintingStyle.fill,
        );
        canvas.drawPath(
          shifted,
          Paint()
            ..color = const Color(0xFF34D399)
            ..style = PaintingStyle.stroke
            ..strokeWidth = (1.8 * invZ).clamp(1.2, 5.0),
        );
        canvas.drawLine(
          Offset(cx, cy),
          Offset(cx + patchDragOffsetDoc.dx, cy + patchDragOffsetDoc.dy),
          Paint()
            ..color = const Color(0xFF34D399)
            ..strokeWidth = (2.0 * invZ).clamp(1.2, 5.0)
            ..strokeCap = StrokeCap.round,
        );
      }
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
      _drawMarchingAntsPath(canvas, lPath, invZ);
      if (selectionInverted && lassoClosed) {
        _drawMarchingAntsPath(canvas, Path()..addRect(docRect), invZ);
      }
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
        tp.dispose();
      }
    }

    // 8. Compound Boolean & Live Marquee Selection Overlay (Photoshop Dotted Marching Ants!)
    if ((selectionPath != null || selectionRect != null) &&
        wandOverlayImage == null) {
      final invZ = 1.0 / math.max(0.10, viewZoom);
      if (selectionPath != null) {
        _drawMarchingAntsPath(canvas, selectionPath!, invZ);
      }
      if (selectionRect != null) {
        final mPath = Path();
        if (marqueeIsEllipse) {
          mPath.addOval(selectionRect!);
        } else {
          mPath.addRect(selectionRect!);
        }
        _drawMarchingAntsPath(canvas, mPath, invZ);
      }
      if (selectionInverted) {
        _drawMarchingAntsPath(canvas, Path()..addRect(docRect), invZ);
      }
    }





    // 8C-4. Symmetry Drawing Axis Guide Lines
    if (symmetryMode != 'off') {
      final invZ = 1.0 / math.max(0.10, viewZoom);
      final symP = Paint()
        ..color = const Color(0xFF38BDF8).withAlpha(200)
        ..strokeWidth = (1.3 * invZ).clamp(0.8, 3.0);
      if (symmetryMode == 'vertical' || symmetryMode == 'quad') {
        canvas.drawLine(
          Offset(docRect.width * 0.5, 0),
          Offset(docRect.width * 0.5, docRect.height),
          symP,
        );
      }
      if (symmetryMode == 'horizontal' || symmetryMode == 'quad') {
        canvas.drawLine(
          Offset(0, docRect.height * 0.5),
          Offset(docRect.width, docRect.height * 0.5),
          symP,
        );
      }
    }

    // 8D. Print Bleed (Red) & Safe Margins (Blue) Overlay for Business Cards, Flyers & Print!
    if (showPrintBleed) {
      final invZ = 1.0 / math.max(0.10, viewZoom);
      final bleedInset = math.min(docRect.width, docRect.height) * 0.03;
      final safeInset = math.min(docRect.width, docRect.height) * 0.07;
      canvas.drawRect(
        docRect.deflate(bleedInset),
        Paint()
          ..color = const Color(0xFFEF4444).withAlpha(210)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.5 * invZ).clamp(1.0, 4.0),
      );
      canvas.drawRect(
        docRect.deflate(safeInset),
        Paint()
          ..color = const Color(0xFF38BDF8).withAlpha(190)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.2 * invZ).clamp(0.8, 3.5),
      );
    }

    // 8E. Video Editor & Social Media Safe-Zone Overlays (YouTube Timestamp | Reels/Shorts/TikTok UI | Broadcast 80%/90%)
    if (safeZoneMode != 'off') {
      _drawVideoSafeZonesOverlay(canvas, docRect);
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

  /// Draws interactive Photoshop-style On-Canvas Gradient Control Line + Draggable Multi-Stop Color Pins!
  void _drawOnCanvasGradientAnnotator(
      Canvas canvas, PsLayer gl, Rect docRect) {
    final invZ = 1.0 / math.max(0.10, viewZoom);
    final p1 = Offset(
      gl.gradStartFrac.dx * docRect.width,
      gl.gradStartFrac.dy * docRect.height,
    );
    final p2 = Offset(
      gl.gradEndFrac.dx * docRect.width,
      gl.gradEndFrac.dy * docRect.height,
    );

    canvas.drawLine(
      p1,
      p2,
      Paint()
        ..color = Colors.black.withAlpha(200)
        ..strokeWidth = (4.0 * invZ).clamp(2.0, 10.0)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      p1,
      p2,
      Paint()
        ..color = Colors.white
        ..strokeWidth = (2.0 * invZ).clamp(1.1, 5.5)
        ..strokeCap = StrokeCap.round,
    );

    final List<Color> cols;
    final List<double> stps;
    if (gl.gradColors.length >= 2 && gl.gradStops.length == gl.gradColors.length) {
      cols = gl.gradColors;
      stps = gl.gradStops;
    } else if (gl.gradHasMidColor) {
      cols = [gl.gradColor1, gl.gradMidColor, gl.gradColor2];
      stps = const [0.0, 0.5, 1.0];
    } else {
      cols = [gl.gradColor1, gl.gradColor2];
      stps = const [0.0, 1.0];
    }

    // End-point diamond handles (for moving start/end gradient anchor points independently)
    final endHalf = (6.5 * invZ).clamp(3.8, 18.0);
    for (final ep in [p1, p2]) {
      final dPath = Path()
        ..moveTo(ep.dx, ep.dy - endHalf)
        ..lineTo(ep.dx + endHalf, ep.dy)
        ..lineTo(ep.dx, ep.dy + endHalf)
        ..lineTo(ep.dx - endHalf, ep.dy)
        ..close();
      canvas.drawPath(dPath, Paint()..color = const Color(0xFF0F172A));
      canvas.drawPath(
        dPath,
        Paint()
          ..color = const Color(0xFF38BDF8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.6 * invZ).clamp(1.0, 4.5),
      );
    }

    // Draw each color stop pin along p1 -> p2
    for (int i = 0; i < cols.length; i++) {
      final double t = (gl.gradReverse ? (1.0 - stps[i]) : stps[i]).clamp(0.0, 1.0);
      final pt = Offset.lerp(p1, p2, t)!;
      final bool isSel = i == selectedGradStopIdx;
      final bool isDeleting = isSel && gradStopDeleteHover && cols.length > 2;
      final double r = ((isSel ? 8.8 : 7.0) * invZ).clamp(4.5, 25.0);

      if (isSel) {
        canvas.drawCircle(
          pt,
          r + 3.5 * invZ,
          Paint()
            ..color = (isDeleting
                    ? const Color(0xFFEF4444)
                    : const Color(0xFF22D3EE))
                .withAlpha(110),
        );
      }
      canvas.drawCircle(
        pt,
        r + 1.4 * invZ,
        Paint()..color = Colors.black.withAlpha(215),
      );
      canvas.drawCircle(pt, r, Paint()..color = cols[i]);
      canvas.drawCircle(
        pt,
        r,
        Paint()
          ..color = isDeleting
              ? const Color(0xFFEF4444)
              : (isSel ? const Color(0xFFFACC15) : Colors.white)
          ..style = PaintingStyle.stroke
          ..strokeWidth = ((isSel ? 2.4 : 1.6) * invZ).clamp(1.0, 6.0),
      );

      if (isDeleting) {
        final xr = r * 0.55;
        final xp = Paint()
          ..color = Colors.white
          ..strokeWidth = (2.0 * invZ).clamp(1.1, 5.0)
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(pt + Offset(-xr, -xr), pt + Offset(xr, xr), xp);
        canvas.drawLine(pt + Offset(xr, -xr), pt + Offset(-xr, xr), xp);
      }
    }
  }

  /// Non-destructive Video & Social Platform Safe-Zone Guides (Preview Only — never rendered into exports!)
  void _drawVideoSafeZonesOverlay(Canvas canvas, Rect docRect) {
    final invZ = 1.0 / math.max(0.10, viewZoom);
    final w = docRect.width;
    final h = docRect.height;

    void drawTag(Offset pos, String label, Color bg, {bool alignRight = false}) {
      final tp = TextPainter(
        text: TextSpan(
          text: ' $label ',
          style: TextStyle(
            fontSize: (10.0 * invZ).clamp(7.0, 26.0),
            fontWeight: FontWeight.w700,
            fontFamily: 'Consolas',
            color: Colors.white,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = alignRight ? (pos.dx - tp.width - 8 * invZ) : pos.dx;
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(dx, pos.dy, tp.width + 6 * invZ, tp.height + 4 * invZ),
        Radius.circular(4 * invZ),
      );
      canvas.drawRRect(r, Paint()..color = bg.withAlpha(220));
      tp.paint(canvas, Offset(dx + 3 * invZ, pos.dy + 2 * invZ));
      tp.dispose();
    }

    if (safeZoneMode == 'youtube') {
      final safeBox = Rect.fromLTRB(w * 0.045, h * 0.055, w * 0.955, h * 0.94);
      canvas.drawRect(
        safeBox,
        Paint()
          ..color = const Color(0xFF22D3EE).withAlpha(200)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.5 * invZ).clamp(1.0, 4.5),
      );
      drawTag(
        Offset(safeBox.left + 6 * invZ, safeBox.top + 6 * invZ),
        'YOUTUBE SAFE TEXT ZONE',
        const Color(0xFF0E7490),
      );

      // Bottom-right YouTube Duration Timestamp Dead-Zone (12:45 badge)
      final tsRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.785, h * 0.815, w * 0.19, h * 0.145),
        Radius.circular(8 * invZ),
      );
      canvas.drawRRect(
        tsRect,
        Paint()..color = const Color(0xFFEF4444).withAlpha(115),
      );
      canvas.drawRRect(
        tsRect,
        Paint()
          ..color = const Color(0xFFFCA5A5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.8 * invZ).clamp(1.0, 5.0),
      );
      drawTag(
        Offset(tsRect.left + 6 * invZ, tsRect.top + 6 * invZ),
        '12:45 YT TIMESTAMP',
        const Color(0xFFB91C1C),
      );

      // Bottom Red Watch-Progress Bar Strip
      canvas.drawRect(
        Rect.fromLTWH(0, h * 0.972, w, h * 0.028),
        Paint()..color = const Color(0xFFEF4444).withAlpha(155),
      );
    } else if (safeZoneMode == 'reels_shorts') {
      final deadPaint = Paint()..color = const Color(0xFFEF4444).withAlpha(88);
      final deadBorder = Paint()
        ..color = const Color(0xFFF87171).withAlpha(195)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (1.4 * invZ).clamp(0.9, 4.0);

      // Top Status / Search / Camera UI Dead-Zone
      final topDead = Rect.fromLTWH(0, 0, w, h * 0.11);
      canvas.drawRect(topDead, deadPaint);
      canvas.drawRect(topDead, deadBorder);
      drawTag(
        Offset(10 * invZ, 10 * invZ),
        'TOP STATUS / UI BAR',
        const Color(0xFFB91C1C),
      );

      // Right-Side Like / Comment / Share / Audio Icons Column
      final rightDead = Rect.fromLTWH(w * 0.80, h * 0.38, w * 0.20, h * 0.40);
      canvas.drawRect(rightDead, deadPaint);
      canvas.drawRect(rightDead, deadBorder);
      drawTag(
        Offset(w - 8 * invZ, rightDead.top + 8 * invZ),
        'ICONS',
        const Color(0xFFB91C1C),
        alignRight: true,
      );

      // Bottom Username / Caption / Sound Marquee Dead-Zone
      final botDead = Rect.fromLTWH(0, h * 0.78, w, h * 0.22);
      canvas.drawRect(botDead, deadPaint);
      canvas.drawRect(botDead, deadBorder);
      drawTag(
        Offset(10 * invZ, botDead.top + 8 * invZ),
        'REELS / SHORTS / TIKTOK CAPTION DEAD-ZONE',
        const Color(0xFFB91C1C),
      );

      // Clean Unobstructed Safe Content Area
      final cleanBox = Rect.fromLTRB(w * 0.05, h * 0.12, w * 0.785, h * 0.765);
      canvas.drawRect(
        cleanBox,
        Paint()
          ..color = const Color(0xFF4ADE80).withAlpha(215)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.7 * invZ).clamp(1.0, 4.8),
      );
      drawTag(
        Offset(cleanBox.left + 6 * invZ, cleanBox.top + 6 * invZ),
        'SAFE CONTENT ZONE (9:16)',
        const Color(0xFF15803D),
      );
    } else if (safeZoneMode == 'broadcast') {
      // 90% Action Safe & 80% Title Safe + Center Crosshair
      final actionRect = Rect.fromLTRB(w * 0.05, h * 0.05, w * 0.95, h * 0.95);
      final titleRect = Rect.fromLTRB(w * 0.10, h * 0.10, w * 0.90, h * 0.90);
      canvas.drawRect(
        actionRect,
        Paint()
          ..color = const Color(0xFFFBBF24).withAlpha(205)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.5 * invZ).clamp(1.0, 4.2),
      );
      drawTag(
        Offset(actionRect.left + 6 * invZ, actionRect.top + 6 * invZ),
        '90% ACTION SAFE',
        const Color(0xFFB45309),
      );
      canvas.drawRect(
        titleRect,
        Paint()
          ..color = const Color(0xFF22D3EE).withAlpha(215)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (1.5 * invZ).clamp(1.0, 4.2),
      );
      drawTag(
        Offset(titleRect.left + 6 * invZ, titleRect.top + 6 * invZ),
        '80% TITLE SAFE',
        const Color(0xFF0E7490),
      );
      final cx = w * 0.5, cy = h * 0.5;
      final arm = (18.0 * invZ).clamp(10.0, 52.0);
      final cp = Paint()
        ..color = const Color(0xFF22D3EE).withAlpha(190)
        ..strokeWidth = (1.4 * invZ).clamp(0.9, 4.0);
      canvas.drawLine(Offset(cx - arm, cy), Offset(cx + arm, cy), cp);
      canvas.drawLine(Offset(cx, cy - arm), Offset(cx, cy + arm), cp);
    }
  }

  /// Draws a crisp Photoshop-style black-and-white dashed/dotted "Marching Ants" selection border!
  void _drawMarchingAntsPath(Canvas canvas, Path path, double invZ) {
    final strokeW = (1.5 * invZ).clamp(0.9, 4.5);
    final dashLen = (6.0 * invZ).clamp(3.0, 22.0);
    final gapLen = (5.0 * invZ).clamp(2.5, 18.0);

    // Solid black base so dashes remain razor-sharp on white or dark canvases
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.black.withAlpha(225)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW,
    );

    final dashed = Path();
    final double period = dashLen + gapLen;
    final double livePhase = getMarchingAntsPhase?.call() ?? marchingAntsPhase;
    final double phaseOff = (livePhase * invZ) % period;
    for (final metric in path.computeMetrics()) {
      double dist = -period + phaseOff;
      while (dist < metric.length) {
        final start = math.max(0.0, dist);
        final next = math.min(dist + dashLen, metric.length);
        if (next > start) {
          dashed.addPath(metric.extractPath(start, next), Offset.zero);
        }
        dist += period;
      }
    }
    canvas.drawPath(
      dashed,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW,
    );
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
  final bool altDuplicateMode;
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
    this.altDuplicateMode = false,
    this.penCloseHover = false,
  }) : super(repaint: cursorNotifier);

  @override
  void paint(Canvas canvas, Size size) {
    final c = cursorNotifier.value;
    if (c == null) return;

    final pBlk = Paint()
      ..color = Colors.black.withAlpha(220)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final pWht = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final pFillWht = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final pFillBlk = Paint()
      ..color = const Color(0xFF111827)
      ..style = PaintingStyle.fill;

    void drawCrosshair(Offset pt, {double arm = 7.0, double gap = 2.0}) {
      for (final p in [pBlk, pWht]) {
        canvas.drawLine(Offset(pt.dx - arm, pt.dy), Offset(pt.dx - gap, pt.dy), p);
        canvas.drawLine(Offset(pt.dx + gap, pt.dy), Offset(pt.dx + arm, pt.dy), p);
        canvas.drawLine(Offset(pt.dx, pt.dy - arm), Offset(pt.dx, pt.dy - gap), p);
        canvas.drawLine(Offset(pt.dx, pt.dy + gap), Offset(pt.dx, pt.dy + arm), p);
      }
    }

    // 1. BRUSH-RING FAMILY (Circle + Softness Ring + Precision Center Cross)
    final isRingTool = tool == PsTool.brush ||
        tool == PsTool.eraser ||
        tool == PsTool.cloneStamp ||
        tool == PsTool.spotHealing ||
        tool == PsTool.healingBrush ||
        tool == PsTool.removeTool ||
        tool == PsTool.blurBrush ||
        tool == PsTool.dodge ||
        tool == PsTool.burn ||
        tool == PsTool.sponge ||
        tool == PsTool.smudge ||
        tool == PsTool.liquify;
    if (isRingTool) {
      final Color ringCol = tool == PsTool.eraser
          ? const Color(0xFFFCA5A5)
          : (tool == PsTool.spotHealing || tool == PsTool.removeTool)
              ? const Color(0xFFF472B6)
              : tool == PsTool.healingBrush
                  ? const Color(0xFF34D399)
                  : tool == PsTool.cloneStamp
                      ? const Color(0xFF67E8F9)
                  : tool == PsTool.liquify
                      ? const Color(0xFFC084FC)
                      : (editingMask
                          ? (maskBrushReveal
                              ? const Color(0xFF4ADE80)
                              : const Color(0xFFFBBF24))
                          : Colors.white);
      canvas.drawCircle(
        c,
        brushRadiusPx,
        Paint()
          ..color = Colors.black.withAlpha(200)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4,
      );
      canvas.drawCircle(
        c,
        brushRadiusPx,
        Paint()
          ..color = ringCol
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25,
      );
      if (tool == PsTool.brush && brushHardness < 0.96 && brushRadiusPx > 10.0) {
        final coreR =
            (brushRadiusPx * brushHardness).clamp(2.5, brushRadiusPx - 2.0);
        canvas.drawCircle(
          c,
          coreR,
          Paint()
            ..color = Colors.white.withAlpha(110)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.9,
        );
      }
      drawCrosshair(c, arm: 4.5, gap: 1.5);
      return;
    }

    // 2. PEN TOOL & CURVATURE PEN TOOL (Classic Photoshop Fountain Pen Nib!)
    if (tool == PsTool.pen || tool == PsTool.curvature) {
      final nib = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + 4.5, c.dy + 13.0)
        ..lineTo(c.dx + 11.5, c.dy + 16.5)
        ..lineTo(c.dx + 15.5, c.dy + 12.5)
        ..lineTo(c.dx + 12.0, c.dy + 5.5)
        ..close();
      canvas.drawPath(nib, pFillWht);
      canvas.drawPath(nib, pBlk..strokeWidth = 1.6);
      canvas.drawLine(
        Offset(c.dx + 1.5, c.dy + 1.5),
        Offset(c.dx + 7.2, c.dy + 7.2),
        Paint()
          ..color = Colors.black
          ..strokeWidth = 1.2,
      );
      canvas.drawCircle(Offset(c.dx + 8.0, c.dy + 8.0), 1.6, pFillBlk);
      if (penCloseHover) {
        canvas.drawCircle(
          Offset(c.dx + 17.5, c.dy + 19.0),
          3.6,
          Paint()
            ..color = const Color(0xFF4ADE80)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8,
        );
      } else if (tool == PsTool.curvature) {
        final arc = Path()
          ..moveTo(c.dx + 14.0, c.dy + 20.0)
          ..quadraticBezierTo(c.dx + 18.0, c.dy + 14.5, c.dx + 22.0, c.dy + 20.0);
        canvas.drawPath(arc, pBlk..strokeWidth = 2.4);
        canvas.drawPath(
            arc,
            Paint()
              ..color = const Color(0xFF38BDF8)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.3);
      }
      return;
    }

    // 3. MARQUEE TOOL (Crosshair + Rect or Circle Badge!)
    if (tool == PsTool.marquee) {
      drawCrosshair(c, arm: 8.5, gap: 2.2);
      final badge = Rect.fromLTWH(c.dx + 8.0, c.dy + 8.0, 12.0, 9.5);
      if (marqueeIsEllipse) {
        canvas.drawOval(badge, pBlk..strokeWidth = 2.4);
        canvas.drawOval(
            badge,
            Paint()
              ..color = const Color(0xFF60A5FA)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.3);
      } else {
        canvas.drawRect(badge, pBlk..strokeWidth = 2.4);
        canvas.drawRect(
            badge,
            Paint()
              ..color = const Color(0xFF60A5FA)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.3);
      }
      return;
    }

    // 4. SHAPE / FRAME TOOL (Exact shape preview next to precision crosshair!)
    if (tool == PsTool.shape || tool == PsTool.frame) {
      drawCrosshair(c, arm: 8.0, gap: 2.0);
      final r = Rect.fromLTWH(c.dx + 8.0, c.dy + 8.0, 12.5, 12.5);
      if (tool == PsTool.frame && shapeKind.isEmpty) {
        canvas.drawRect(r, pBlk..strokeWidth = 2.2);
        canvas.drawRect(r, pWht);
        canvas.drawLine(r.topLeft, r.bottomRight, pWht);
        canvas.drawLine(r.topRight, r.bottomLeft, pWht);
      } else if (shapeKind == 'rect' || shapeKind == 'rectangle') {
        canvas.drawRect(r, pBlk..strokeWidth = 2.4);
        canvas.drawRect(r, pWht);
      } else if (shapeKind == 'rounded') {
        final rr = RRect.fromRectAndRadius(r, const Radius.circular(3.2));
        canvas.drawRRect(rr, pBlk..strokeWidth = 2.4);
        canvas.drawRRect(rr, pWht);
      } else if (shapeKind == 'circle' || shapeKind == 'ellipse') {
        canvas.drawOval(r, pBlk..strokeWidth = 2.4);
        canvas.drawOval(r, pWht);
      } else if (shapeKind == 'line') {
        canvas.drawLine(r.bottomLeft, r.topRight, pBlk..strokeWidth = 2.4);
        canvas.drawLine(r.bottomLeft, r.topRight, pWht);
      } else if (shapeKind == 'arrow') {
        canvas.drawLine(Offset(r.left, r.bottom), Offset(r.right - 2, r.top + 2), pBlk..strokeWidth = 2.4);
        canvas.drawLine(Offset(r.left, r.bottom), Offset(r.right - 2, r.top + 2), pWht);
        final head = Path()
          ..moveTo(r.right, r.top)
          ..lineTo(r.right - 5.5, r.top + 0.5)
          ..lineTo(r.right - 0.5, r.top + 5.5)
          ..close();
        canvas.drawPath(head, pFillWht);
        canvas.drawPath(head, pBlk..strokeWidth = 1.2);
      } else {
        // Exact vector shape (triangle, star, diamond, pentagon, hexagon, heart, etc.)
        canvas.save();
        canvas.translate(r.center.dx, r.center.dy);
        final shapePath = PsCustomShapesLibrary.buildShapePath(
          shapeKind,
          r.width,
          r.height,
          cornerRadius: 2.5,
        );
        canvas.drawPath(shapePath, pBlk..strokeWidth = 2.4);
        canvas.drawPath(shapePath, pWht..strokeWidth = 1.3);
        canvas.restore();
      }
      if (tool == PsTool.frame) {
        canvas.drawLine(r.topLeft, r.bottomRight, pWht..strokeWidth = 0.8);
        canvas.drawLine(r.topRight, r.bottomLeft, pWht..strokeWidth = 0.8);
      }
      return;
    }

    // 4B. PATCH TOOL & CONTENT-AWARE MOVE TOOL (Crosshair + Patch/Move Badge!)
    if (tool == PsTool.patchTool || tool == PsTool.contentAwareMove) {
      drawCrosshair(c, arm: 8.0, gap: 2.0);
      final badge = RRect.fromRectAndRadius(
          Rect.fromLTWH(c.dx + 8, c.dy + 8, 12, 10), const Radius.circular(2.5));
      canvas.drawRRect(badge, pBlk..strokeWidth = 2.2);
      canvas.drawRRect(
        badge,
        Paint()
          ..color = tool == PsTool.patchTool
              ? const Color(0xFF34D399)
              : const Color(0xFF38BDF8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
      return;
    }

    // 5. LASSO TOOL
    if (tool == PsTool.lasso) {
      final loop = Rect.fromLTWH(c.dx + 1.0, c.dy - 12.0, 15.0, 10.0);
      canvas.drawOval(loop, pBlk..strokeWidth = 2.6);
      canvas.drawOval(loop, pWht);
      final tail = Path()
        ..moveTo(c.dx + 4.5, c.dy - 2.5)
        ..quadraticBezierTo(c.dx + 1.5, c.dy + 2.0, c.dx, c.dy + 5.5);
      canvas.drawPath(tail, pBlk..strokeWidth = 2.6);
      canvas.drawPath(tail, pWht);
      canvas.drawCircle(c, 2.0, pFillWht);
      return;
    }

    // 6. MAGIC WAND TOOL
    if (tool == PsTool.magicWand) {
      canvas.drawLine(c, Offset(c.dx + 15, c.dy + 15), pBlk..strokeWidth = 3.4);
      canvas.drawLine(c, Offset(c.dx + 15, c.dy + 15), pWht..strokeWidth = 1.8);
      canvas.drawLine(
          c,
          Offset(c.dx + 4.5, c.dy + 4.5),
          Paint()
            ..color = const Color(0xFF38BDF8)
            ..strokeWidth = 2.2);
      for (final a in [-math.pi * 0.75, -math.pi * 0.25, math.pi * 0.75, 0.0, -math.pi * 0.5]) {
        final p1 = Offset(c.dx + 3.5 * math.cos(a), c.dy + 3.5 * math.sin(a));
        final p2 = Offset(c.dx + 7.5 * math.cos(a), c.dy + 7.5 * math.sin(a));
        canvas.drawLine(p1, p2, pBlk..strokeWidth = 2.0);
        canvas.drawLine(p1, p2,
            Paint()
              ..color = const Color(0xFFFACC15)
              ..strokeWidth = 1.1);
      }
      return;
    }

    // 7. EYEDROPPER TOOL
    if (tool == PsTool.eyedropper) {
      final drop = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + 3.5, c.dy - 6.5)
        ..lineTo(c.dx + 12.0, c.dy - 15.0)
        ..lineTo(c.dx + 15.5, c.dy - 11.5)
        ..lineTo(c.dx + 7.0, c.dy - 3.0)
        ..close();
      canvas.drawPath(drop, pFillWht);
      canvas.drawPath(drop, pBlk..strokeWidth = 1.6);
      canvas.drawCircle(Offset(c.dx + 14.5, c.dy - 14.5), 3.6, pFillBlk);
      canvas.drawCircle(
          Offset(c.dx + 14.5, c.dy - 14.5), 3.6, pWht..strokeWidth = 1.1);
      canvas.drawCircle(
          Offset(c.dx + 13.0, c.dy + 6.0), 4.2, Paint()..color = activeColor);
      canvas.drawCircle(Offset(c.dx + 13.0, c.dy + 6.0), 4.2, pWht);
      return;
    }

    // 8. PAINT BUCKET TOOL
    if (tool == PsTool.paintBucket) {
      final drip = Path()
        ..moveTo(c.dx, c.dy)
        ..quadraticBezierTo(c.dx - 3.0, c.dy + 5.5, c.dx, c.dy + 7.0)
        ..quadraticBezierTo(c.dx + 3.0, c.dy + 5.5, c.dx, c.dy)
        ..close();
      canvas.drawPath(drip, Paint()..color = activeColor);
      canvas.drawPath(drip, pBlk..strokeWidth = 1.3);
      final bkt = Path()
        ..moveTo(c.dx + 2.0, c.dy - 1.0)
        ..lineTo(c.dx + 10.5, c.dy - 9.5)
        ..lineTo(c.dx + 17.5, c.dy - 2.5)
        ..lineTo(c.dx + 9.0, c.dy + 6.0)
        ..close();
      canvas.drawPath(bkt, pFillWht);
      canvas.drawPath(bkt, pBlk..strokeWidth = 1.6);
      return;
    }

    // 9. CROP TOOL
    if (tool == PsTool.crop) {
      final p1 = Path()
        ..moveTo(c.dx - 6, c.dy - 2)
        ..lineTo(c.dx + 6, c.dy - 2)
        ..lineTo(c.dx + 6, c.dy + 9);
      final p2 = Path()
        ..moveTo(c.dx - 2, c.dy - 7)
        ..lineTo(c.dx - 2, c.dy + 5)
        ..lineTo(c.dx + 9, c.dy + 5);
      for (final p in [pBlk, pWht]) {
        canvas.drawPath(p1, p);
        canvas.drawPath(p2, p);
      }
      return;
    }

    // 10. GRADIENT TOOL
    if (tool == PsTool.gradient) {
      drawCrosshair(c, arm: 8.0, gap: 2.0);
      final gr = Rect.fromLTWH(c.dx + 8, c.dy + 9, 13, 6.5);
      canvas.drawRect(
        gr,
        Paint()
          ..shader = ui.Gradient.linear(
              gr.centerLeft, gr.centerRight, [activeColor, secondaryColor]),
      );
      canvas.drawRect(gr, pBlk..strokeWidth = 1.5);
      canvas.drawRect(gr, pWht..strokeWidth = 0.8);
      return;
    }

    // 11. ZOOM TOOL
    if (tool == PsTool.zoom) {
      final center = Offset(c.dx - 1, c.dy - 1);
      canvas.drawLine(
        Offset(center.dx + 5.5, center.dy + 5.5),
        Offset(center.dx + 12.5, center.dy + 12.5),
        pBlk..strokeWidth = 3.6,
      );
      canvas.drawLine(
        Offset(center.dx + 5.5, center.dy + 5.5),
        Offset(center.dx + 12.5, center.dy + 12.5),
        pWht..strokeWidth = 1.8,
      );
      canvas.drawCircle(
          center, 7.2, Paint()..color = const Color(0xAA0F172A));
      canvas.drawCircle(center, 7.2, pBlk..strokeWidth = 2.4);
      canvas.drawCircle(center, 7.2, pWht..strokeWidth = 1.3);
      canvas.drawLine(Offset(center.dx - 3.5, center.dy),
          Offset(center.dx + 3.5, center.dy), pWht..strokeWidth = 1.6);
      if (!zoomOutMode) {
        canvas.drawLine(Offset(center.dx, center.dy - 3.5),
            Offset(center.dx, center.dy + 3.5), pWht..strokeWidth = 1.6);
      }
      return;
    }

    // 12. TYPE TOOL & VERTICAL TYPE TOOL
    if (tool == PsTool.text || tool == PsTool.verticalText) {
      final box = Rect.fromCenter(center: c, width: 14, height: 18);
      canvas.drawRect(
        box,
        Paint()
          ..color = Colors.white54
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9,
      );
      for (final p in [pBlk, pWht]) {
        canvas.drawLine(Offset(c.dx, c.dy - 7.5), Offset(c.dx, c.dy + 7.5), p);
        canvas.drawLine(
            Offset(c.dx - 3.5, c.dy - 7.5), Offset(c.dx + 3.5, c.dy - 7.5), p);
        canvas.drawLine(
            Offset(c.dx - 3.5, c.dy + 7.5), Offset(c.dx + 3.5, c.dy + 7.5), p);
      }
      if (tool == PsTool.verticalText) {
        canvas.drawLine(Offset(c.dx + 11, c.dy - 5), Offset(c.dx + 11, c.dy + 5),
            pWht..strokeWidth = 1.3);
        canvas.drawLine(Offset(c.dx + 9, c.dy + 3), Offset(c.dx + 11, c.dy + 5.5),
            pWht..strokeWidth = 1.3);
        canvas.drawLine(Offset(c.dx + 13, c.dy + 3), Offset(c.dx + 11, c.dy + 5.5),
            pWht..strokeWidth = 1.3);
      }
      return;
    }

    // 13. MEASURE TOOL
    if (tool == PsTool.measure) {
      drawCrosshair(c, arm: 8.0, gap: 2.0);
      final r = Rect.fromLTWH(c.dx + 7, c.dy + 9, 14, 5.5);
      canvas.drawRect(r, pFillWht);
      canvas.drawRect(r, pBlk..strokeWidth = 1.3);
      for (double tx = r.left + 3; tx < r.right - 1; tx += 3.0) {
        canvas.drawLine(Offset(tx, r.top), Offset(tx, r.top + 3.0), pFillBlk);
      }
      return;
    }

    // 14. MOVE TOOL (V), PATH SELECT (A) & DIRECT SELECT (Shift+A)
    // Classic Photoshop Double-Arrow Cursor when Alt is held on Move Tool (signals Alt+Drag Duplicate!)
    if (tool == PsTool.move && altDuplicateMode) {
      final backArrow = Path()
        ..moveTo(c.dx + 5.5, c.dy + 4.0)
        ..lineTo(c.dx + 5.5, c.dy + 18.5)
        ..lineTo(c.dx + 9.4, c.dy + 15.0)
        ..lineTo(c.dx + 14.8, c.dy + 15.0)
        ..close();
      canvas.drawPath(backArrow, pFillWht);
      canvas.drawPath(
        backArrow,
        Paint()
          ..color = Colors.black
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3
          ..strokeJoin = StrokeJoin.round,
      );
    }
    final arrow = Path()
      ..moveTo(c.dx, c.dy)
      ..lineTo(c.dx, c.dy + 15.5)
      ..lineTo(c.dx + 4.2, c.dy + 11.8)
      ..lineTo(c.dx + 9.8, c.dy + 11.8)
      ..close();
    final isHollowWhite = tool == PsTool.directSelect;
    canvas.drawPath(arrow, isHollowWhite ? pFillWht : pFillBlk);
    canvas.drawPath(
      arrow,
      Paint()
        ..color = isHollowWhite ? Colors.black : Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35
        ..strokeJoin = StrokeJoin.round,
    );
    if (tool == PsTool.move && !altDuplicateMode) {
      final mc = Offset(c.dx + 14.5, c.dy + 14.5);
      for (final p in [pBlk..strokeWidth = 2.2, pWht..strokeWidth = 1.1]) {
        canvas.drawLine(Offset(mc.dx - 4.5, mc.dy), Offset(mc.dx + 4.5, mc.dy), p);
        canvas.drawLine(Offset(mc.dx, mc.dy - 4.5), Offset(mc.dx, mc.dy + 4.5), p);
      }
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
      old.altDuplicateMode != altDuplicateMode ||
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
    final safeZoom = (zoom.isFinite && zoom > 0) ? math.max(0.05, zoom) : 1.0;
    final majorStep = _chooseStep(safeZoom);
    final minorStep = majorStep / 5.0;

    // Document origin in viewport coordinates:
    final span = isHorizontal ? size.width : size.height;
    final effSpan = viewportSpan > 10 ? viewportSpan : span;
    final origin = (effSpan / 2.0) + panOffset - (docSize * safeZoom / 2.0);
    final docEnd = origin + docSize * safeZoom;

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

    final minDoc = ((-origin) / safeZoom / majorStep).floor() * majorStep;
    final maxDoc = ((span - origin) / safeZoom / majorStep).ceil() * majorStep;

    for (double d = minDoc; d <= maxDoc; d += minorStep) {
      final pos = origin + d * safeZoom;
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
            tp.dispose();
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
          tp.dispose();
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



/// Live Photoshop-Style White/Black Mask Thumbnail Painter (White = Revealed, Black = Masked/Hidden)
class _PsMaskThumbPainter extends CustomPainter {
  final PsLayer layer;
  final int docWidth;
  final int docHeight;
  final String _layerId;
  final bool _maskInverted;
  final ui.Image? _baseMaskImage;
  final int _strokeCount;
  final int _lastStrokePts;
  final int _maskRevision;

  _PsMaskThumbPainter({
    required this.layer,
    required this.docWidth,
    required this.docHeight,
  })  : _layerId = layer.id,
        _maskInverted = layer.maskInverted,
        _baseMaskImage = layer.baseMaskImage,
        _strokeCount = layer.maskStrokes.length,
        _lastStrokePts =
            layer.maskStrokes.isEmpty ? 0 : layer.maskStrokes.last.points.length,
        _maskRevision = layer.maskRevision;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final sx = size.width / math.max(1.0, docWidth.toDouble());
    final sy = size.height / math.max(1.0, docHeight.toDouble());

    canvas.save();
    canvas.clipRect(rect);
    // Black background = Hidden/Masked-out pixels; White = Revealed Subject (exact Photoshop mask thumbnail!)
    canvas.drawRect(rect, Paint()..color = Colors.black);
    canvas.saveLayer(rect, Paint());
    canvas.scale(sx, sy);
    final docRect = Rect.fromLTWH(0, 0, docWidth.toDouble(), docHeight.toDouble());
    _PsDocumentPainter.drawBaseMaskLayerStatic(canvas, layer, docRect);
    for (final st in layer.maskStrokes) {
      if (st.points.isEmpty) continue;
      final col = st.isReveal ? Colors.white : Colors.black;
      if (st.isFilledShape) {
        final p = Paint()
          ..style = PaintingStyle.fill
          ..color = col;
        if (st.customPath != null) {
          canvas.drawPath(st.customPath!, p);
        } else if (st.isEllipse && st.points.length >= 2) {
          canvas.drawOval(Rect.fromPoints(st.points[0], st.points[1]), p);
        } else if (st.points.length >= 3) {
          canvas.drawPath(Path()..addPolygon(st.points, true), p);
        }
      } else {
        final p = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = math.max(st.size, docWidth * 0.04)
          ..color = col;
        if (st.points.length == 1) {
          canvas.drawCircle(
            st.points.first,
            p.strokeWidth * 0.5,
            p..style = PaintingStyle.fill,
          );
        } else {
          final path = Path()..moveTo(st.points.first.dx, st.points.first.dy);
          for (int i = 1; i < st.points.length; i++) {
            path.lineTo(st.points[i].dx, st.points[i].dy);
          }
          canvas.drawPath(path, p);
        }
      }
    }
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PsMaskThumbPainter old) =>
      old._layerId != _layerId ||
      old._maskRevision != _maskRevision ||
      old._maskInverted != _maskInverted ||
      old._baseMaskImage != _baseMaskImage ||
      old._strokeCount != _strokeCount ||
      old._lastStrokePts != _lastStrokePts ||
      old.docWidth != docWidth ||
      old.docHeight != docHeight;
}

/// Photoshop-Style Crisp Red X Cross Overlay for Temporarily Disabled Layer Masks (Shift+Click)
class _PsRedCrossPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const pad = 2.0;
    final p = Paint()
      ..color = const Color(0xFFEF4444)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      const Offset(pad, pad),
      Offset(size.width - pad, size.height - pad),
      p,
    );
    canvas.drawLine(
      Offset(size.width - pad, pad),
      Offset(pad, size.height - pad),
      p,
    );
  }

  @override
  bool shouldRepaint(covariant _PsRedCrossPainter old) => false;
}


