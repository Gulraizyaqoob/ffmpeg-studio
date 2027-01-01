// Image Studio Pro — Perspective, Adjustment Math, Magic Wand, Retouch (Isolate), Export Dialog & Project Codec
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'image_editor_studio.dart';

// =============================================================================
// 1. PROJECTIVE PERSPECTIVE / FREE DISTORT HOMOGRAPHY ENGINE (4-Corner Warp)
// =============================================================================
class PsPerspectiveMath {
  /// Computes a Flutter-compatible column-major 4x4 projective Matrix4 (16 doubles)
  /// mapping [src] 4 corners (TL, TR, BR, BL) to [dst] 4 corners (TL, TR, BR, BL).
  /// Returns null if the quadrilateral is degenerate.
  static Float64List? computeHomographyMatrix4(
    List<Offset> src,
    List<Offset> dst,
  ) {
    if (src.length != 4 || dst.length != 4) return null;

    // Build 8x9 augmented matrix for Ah = b (where h8 = 1)
    final a = List.generate(8, (_) => List<double>.filled(9, 0.0));
    for (int i = 0; i < 4; i++) {
      final sx = src[i].dx;
      final sy = src[i].dy;
      final dx = dst[i].dx;
      final dy = dst[i].dy;

      final r1 = i * 2;
      a[r1][0] = sx;
      a[r1][1] = sy;
      a[r1][2] = 1.0;
      a[r1][3] = 0.0;
      a[r1][4] = 0.0;
      a[r1][5] = 0.0;
      a[r1][6] = -dx * sx;
      a[r1][7] = -dx * sy;
      a[r1][8] = dx;

      final r2 = r1 + 1;
      a[r2][0] = 0.0;
      a[r2][1] = 0.0;
      a[r2][2] = 0.0;
      a[r2][3] = sx;
      a[r2][4] = sy;
      a[r2][5] = 1.0;
      a[r2][6] = -dy * sx;
      a[r2][7] = -dy * sy;
      a[r2][8] = dy;
    }

    // Gaussian elimination with partial pivoting
    for (int col = 0; col < 8; col++) {
      int pivot = col;
      double maxVal = a[col][col].abs();
      for (int row = col + 1; row < 8; row++) {
        final v = a[row][col].abs();
        if (v > maxVal) {
          maxVal = v;
          pivot = row;
        }
      }
      if (maxVal < 1e-9) return null;
      if (pivot != col) {
        final tmp = a[col];
        a[col] = a[pivot];
        a[pivot] = tmp;
      }
      final div = a[col][col];
      for (int k = col; k < 9; k++) {
        a[col][k] /= div;
      }
      for (int row = 0; row < 8; row++) {
        if (row == col) continue;
        final factor = a[row][col];
        if (factor.abs() < 1e-12) continue;
        for (int k = col; k < 9; k++) {
          a[row][k] -= factor * a[col][k];
        }
      }
    }

    final h00 = a[0][8];
    final h01 = a[1][8];
    final h02 = a[2][8];
    final h10 = a[3][8];
    final h11 = a[4][8];
    final h12 = a[5][8];
    final h20 = a[6][8];
    final h21 = a[7][8];

    // Column-major 4x4 matrix for Skia Canvas.transform()
    return Float64List.fromList(<double>[
      h00, h10, 0.0, h20,
      h01, h11, 0.0, h21,
      0.0, 0.0, 1.0, 0.0,
      h02, h12, 0.0, 1.0,
    ]);
  }
}

// =============================================================================
// 2. NON-DESTRUCTIVE ADJUSTMENT LAYER COLOR MATRIX ENGINE
// =============================================================================
class PsAdjustmentMath {
  static List<double> _mul4x5(List<double> a, List<double> b) {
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

  static List<double> _hueMatrix(double deg) {
    final rad = deg * math.pi / 180.0;
    final cosV = math.cos(rad);
    final sinV = math.sin(rad);
    const lumR = 0.213;
    const lumG = 0.715;
    const lumB = 0.072;
    return <double>[
      lumR + cosV * (1 - lumR) + sinV * (-lumR),
      lumG + cosV * (-lumG) + sinV * (-lumG),
      lumB + cosV * (-lumB) + sinV * (1 - lumB),
      0,
      0,
      lumR + cosV * (-lumR) + sinV * 0.143,
      lumG + cosV * (1 - lumG) + sinV * 0.140,
      lumB + cosV * (-lumB) + sinV * (-0.283),
      0,
      0,
      lumR + cosV * (-lumR) + sinV * (-(1 - lumR)),
      lumG + cosV * (-lumG) + sinV * lumG,
      lumB + cosV * (1 - lumB) + sinV * lumB,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ];
  }

  /// Builds a 4x5 ColorFilter matrix for any PsLayer where `type == 'adjustment'`
  /// (returns null for `'solid_color'` which is drawn as a direct color fill).
  static List<double>? buildMatrixForLayer(PsLayer l) {
    if (l.type != 'adjustment' || l.adjKind == 'solid_color') return null;

    if (l.adjKind == 'brightness_contrast') {
      final b = l.adjBrightness.clamp(-1.0, 1.0) * 180.0;
      final c = (1.0 + l.adjContrast.clamp(-0.85, 1.5)).clamp(0.15, 2.5);
      final t = 128.0 * (1.0 - c) + b;
      return <double>[
        c, 0, 0, 0, t,
        0, c, 0, 0, t,
        0, 0, c, 0, t,
        0, 0, 0, 1, 0,
      ];
    }

    if (l.adjKind == 'hue_saturation') {
      final s = (1.0 + l.adjSaturation.clamp(-1.0, 1.5)).clamp(0.0, 2.5);
      final sr = (1.0 - s) * 0.2126;
      final sg = (1.0 - s) * 0.7152;
      final sb = (1.0 - s) * 0.0722;
      final light = l.adjLightness.clamp(-1.0, 1.0) * 160.0;
      final satMat = <double>[
        sr + s, sg, sb, 0, light,
        sr, sg + s, sb, 0, light,
        sr, sg, sb + s, 0, light,
        0, 0, 0, 1, 0,
      ];
      if (l.adjHue.abs() > 0.5) {
        return _mul4x5(satMat, _hueMatrix(l.adjHue));
      }
      return satMat;
    }

    if (l.adjKind == 'color_balance') {
      final rShift = l.adjRed.clamp(-1.0, 1.0) * 90.0;
      final gShift = l.adjGreen.clamp(-1.0, 1.0) * 90.0;
      final bShift = l.adjBlue.clamp(-1.0, 1.0) * 90.0;
      return <double>[
        1, 0, 0, 0, rShift,
        0, 1, 0, 0, gShift,
        0, 0, 1, 0, bShift,
        0, 0, 0, 1, 0,
      ];
    }

    if (l.adjKind == 'curves_levels') {
      // Levels: Black Point (adjBlack 0..0.45), White Point (adjWhite 0.55..1.0), Midtone Lift (adjGamma -0.5..0.5)
      final bp = l.adjBlack.clamp(0.0, 0.45);
      final wp = l.adjWhite.clamp(0.55, 1.0);
      final span = math.max(0.1, wp - bp);
      final gain = (1.0 / span).clamp(0.5, 4.0);
      final lift = (-bp * gain) * 255.0 + (l.adjGamma.clamp(-0.6, 0.6) * 120.0);
      return <double>[
        gain, 0, 0, 0, lift,
        0, gain, 0, 0, lift,
        0, 0, gain, 0, lift,
        0, 0, 0, 1, 0,
      ];
    }

    return null;
  }
}

// =============================================================================
// 3. MAGIC WAND SELECTION ENGINE (Background Isolate Flood-Fill + Global Tolerance)
// =============================================================================
class PsMagicWandResult {
  final ui.Image maskImage; // White = Selected, Transparent = Unselected (at sample resolution)
  final ui.Image overlayImage; // Semi-transparent cyan + crisp selection edges for viewport preview
  final Rect docBounds;
  final int pixelCount;

  const PsMagicWandResult({
    required this.maskImage,
    required this.overlayImage,
    required this.docBounds,
    required this.pixelCount,
  });
}

class PsMagicWandEngine {
  static Future<PsMagicWandResult?> selectAt({
    required ByteData rgbaPixels,
    required int sampleW,
    required int sampleH,
    required int docWidth,
    required int docHeight,
    required Offset docPoint,
    required int tolerance,
    required bool contiguous,
  }) async {
    final sx = (docPoint.dx / math.max(1, docWidth) * sampleW)
        .round()
        .clamp(0, sampleW - 1);
    final sy = (docPoint.dy / math.max(1, docHeight) * sampleH)
        .round()
        .clamp(0, sampleH - 1);

    final bytes = Uint8List.fromList(
      rgbaPixels.buffer.asUint8List(
        rgbaPixels.offsetInBytes,
        rgbaPixels.lengthInBytes,
      ),
    );
    final tol = tolerance.clamp(1, 180);

    // Run BFS flood-fill & mask/overlay RGBA generation off the UI thread!
    final computed = await Isolate.run(() {
      final total = sampleW * sampleH;
      final seedOff = (sy * sampleW + sx) * 4;
      final sr = bytes[seedOff];
      final sg = bytes[seedOff + 1];
      final sb = bytes[seedOff + 2];
      final sa = bytes[seedOff + 3];

      final tolSq = tol * tol * 3;
      final selected = Uint8List(total);

      bool matches(int idx) {
        final o = idx * 4;
        final da = (bytes[o + 3] - sa).abs();
        if (da > tol + 18) return false;
        if (sa == 0 && bytes[o + 3] == 0) return true;
        final dr = bytes[o] - sr;
        final dg = bytes[o + 1] - sg;
        final db = bytes[o + 2] - sb;
        return (dr * dr + dg * dg + db * db) <= tolSq;
      }

      int count = 0;
      int minX = sampleW, maxX = 0, minY = sampleH, maxY = 0;

      if (contiguous) {
        final queue = Int32List(total);
        int head = 0, tail = 0;
        final startIdx = sy * sampleW + sx;
        selected[startIdx] = 1;
        queue[tail++] = startIdx;

        while (head < tail) {
          final cur = queue[head++];
          final cx = cur % sampleW;
          final cy = cur ~/ sampleW;
          count++;
          if (cx < minX) minX = cx;
          if (cx > maxX) maxX = cx;
          if (cy < minY) minY = cy;
          if (cy > maxY) maxY = cy;

          if (cx > 0) {
            final n = cur - 1;
            if (selected[n] == 0 && matches(n)) {
              selected[n] = 1;
              queue[tail++] = n;
            }
          }
          if (cx + 1 < sampleW) {
            final n = cur + 1;
            if (selected[n] == 0 && matches(n)) {
              selected[n] = 1;
              queue[tail++] = n;
            }
          }
          if (cy > 0) {
            final n = cur - sampleW;
            if (selected[n] == 0 && matches(n)) {
              selected[n] = 1;
              queue[tail++] = n;
            }
          }
          if (cy + 1 < sampleH) {
            final n = cur + sampleW;
            if (selected[n] == 0 && matches(n)) {
              selected[n] = 1;
              queue[tail++] = n;
            }
          }
        }
      } else {
        for (int i = 0; i < total; i++) {
          if (matches(i)) {
            selected[i] = 1;
            count++;
            final cx = i % sampleW;
            final cy = i ~/ sampleW;
            if (cx < minX) minX = cx;
            if (cx > maxX) maxX = cx;
            if (cy < minY) minY = cy;
            if (cy > maxY) maxY = cy;
          }
        }
      }

      if (count == 0) return null;

      final maskRgba = Uint8List(total * 4);
      final overlayRgba = Uint8List(total * 4);

      for (int y = 0; y < sampleH; y++) {
        for (int x = 0; x < sampleW; x++) {
          final idx = y * sampleW + x;
          if (selected[idx] == 0) continue;
          final o = idx * 4;
          maskRgba[o] = 255;
          maskRgba[o + 1] = 255;
          maskRgba[o + 2] = 255;
          maskRgba[o + 3] = 255;

          final isEdge = x == 0 ||
              y == 0 ||
              x == sampleW - 1 ||
              y == sampleH - 1 ||
              selected[idx - 1] == 0 ||
              selected[idx + 1] == 0 ||
              selected[idx - sampleW] == 0 ||
              selected[idx + sampleW] == 0;

          if (isEdge) {
            final dash = ((x + y) ~/ 4).isEven;
            overlayRgba[o] = dash ? 255 : 15;
            overlayRgba[o + 1] = dash ? 255 : 23;
            overlayRgba[o + 2] = dash ? 255 : 42;
            overlayRgba[o + 3] = 245;
          } else {
            overlayRgba[o] = 59;
            overlayRgba[o + 1] = 130;
            overlayRgba[o + 2] = 246;
            overlayRgba[o + 3] = 68;
          }
        }
      }

      return (
        maskRgba: maskRgba,
        overlayRgba: overlayRgba,
        minX: minX,
        maxX: maxX,
        minY: minY,
        maxY: maxY,
        count: count,
      );
    });

    if (computed == null) return null;

    final maskImg = await _rgbaToUiImage(computed.maskRgba, sampleW, sampleH);
    final overlayImg = await _rgbaToUiImage(computed.overlayRgba, sampleW, sampleH);

    final scaleX = docWidth / sampleW;
    final scaleY = docHeight / sampleH;
    final bounds = Rect.fromLTRB(
      computed.minX * scaleX,
      computed.minY * scaleY,
      (computed.maxX + 1) * scaleX,
      (computed.maxY + 1) * scaleY,
    );

    return PsMagicWandResult(
      maskImage: maskImg,
      overlayImage: overlayImg,
      docBounds: bounds,
      pixelCount: computed.count,
    );
  }

  static Future<ui.Image> _rgbaToUiImage(Uint8List rgba, int w, int h) async {
    final buf = await ui.ImmutableBuffer.fromUint8List(rgba);
    final desc = ui.ImageDescriptor.raw(
      buf,
      width: w,
      height: h,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await desc.instantiateCodec();
    final frame = await codec.getNextFrame();
    codec.dispose();
    desc.dispose();
    buf.dispose();
    return frame.image;
  }
}

// =============================================================================
// 4. OFFLINE SPOT HEALING BRUSH & CLONE STAMP PIXEL ENGINE (Isolate.run!)
// =============================================================================
class PsRetouchEngine {
  static List<double> _packPoints(List<Offset> pts) {
    final flat = List<double>.filled(pts.length * 2, 0.0);
    for (int i = 0; i < pts.length; i++) {
      flat[i * 2] = pts[i].dx;
      flat[i * 2 + 1] = pts[i].dy;
    }
    return flat;
  }

  static List<double> _sampleDabsFlat(List<double> flatPts, double step) {
    final count = flatPts.length ~/ 2;
    if (count == 0) return const [];
    final out = <double>[flatPts[0], flatPts[1]];
    for (int i = 1; i < count; i++) {
      final ax = flatPts[(i - 1) * 2];
      final ay = flatPts[(i - 1) * 2 + 1];
      final bx = flatPts[i * 2];
      final by = flatPts[i * 2 + 1];
      final dx = bx - ax;
      final dy = by - ay;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist < 0.5) continue;
      final n = math.max(1, (dist / step).ceil());
      for (int k = 1; k <= n; k++) {
        final t = k / n;
        out.add(ax + dx * t);
        out.add(ay + dy * t);
      }
    }
    return out;
  }

  /// Applies a Clone Stamp stroke directly onto [sourceImage] in a background Isolate,
  /// copying pixels from `(pt - delta)` with soft radial falloff & [opacity].
  static Future<ui.Image> applyCloneStamp({
    required ui.Image sourceImage,
    required List<Offset> layerLocalStrokePoints,
    required Offset layerLocalDelta, // dst - src in image pixel coordinates
    required double radiusImgPx,
    required double hardness,
    required double opacity,
  }) async {
    final w = sourceImage.width;
    final h = sourceImage.height;
    final bd = await sourceImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return sourceImage;

    final orig = Uint8List.fromList(
      bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes),
    );
    final flatPts = _packPoints(layerLocalStrokePoints);
    final deltaX = layerLocalDelta.dx;
    final deltaY = layerLocalDelta.dy;

    final out = await Isolate.run(() {
      final dst = Uint8List.fromList(orig);
      final r = radiusImgPx.clamp(2.0, 500.0);
      final rInt = r.ceil();
      final hard = hardness.clamp(0.0, 0.99);
      final opac = opacity.clamp(0.05, 1.0);

      final dabs = _sampleDabsFlat(flatPts, math.max(1.5, r * 0.25));
      final dabCount = dabs.length ~/ 2;
      for (int di = 0; di < dabCount; di++) {
        final cx = dabs[di * 2];
        final cy = dabs[di * 2 + 1];
        final minX = math.max(0, (cx - rInt).floor());
        final maxX = math.min(w - 1, (cx + rInt).ceil());
        final minY = math.max(0, (cy - rInt).floor());
        final maxY = math.min(h - 1, (cy + rInt).ceil());

        for (int y = minY; y <= maxY; y++) {
          final dy = y - cy;
          for (int x = minX; x <= maxX; x++) {
            final dx = x - cx;
            final dist = math.sqrt(dx * dx + dy * dy);
            if (dist > r) continue;

            final sx = (x - deltaX).round();
            final sy = (y - deltaY).round();
            if (sx < 0 || sx >= w || sy < 0 || sy >= h) continue;

            final norm = dist / r;
            final falloff = norm <= hard
                ? 1.0
                : (1.0 - ((norm - hard) / math.max(0.01, 1.0 - hard)))
                    .clamp(0.0, 1.0);
            final alpha = (falloff * falloff * opac).clamp(0.0, 1.0);

            final dOff = (y * w + x) * 4;
            final sOff = (sy * w + sx) * 4;
            final srcA = (orig[sOff + 3] / 255.0) * alpha;
            if (srcA <= 0.0001) continue;
            final dstA = dst[dOff + 3] / 255.0;
            final outA = srcA + dstA * (1.0 - srcA);
            if (outA <= 0.0001) continue;
            final dstTerm = dstA * (1.0 - srcA);
            dst[dOff] = ((orig[sOff] * srcA + dst[dOff] * dstTerm) / outA)
                .round()
                .clamp(0, 255);
            dst[dOff + 1] =
                ((orig[sOff + 1] * srcA + dst[dOff + 1] * dstTerm) / outA)
                    .round()
                    .clamp(0, 255);
            dst[dOff + 2] =
                ((orig[sOff + 2] * srcA + dst[dOff + 2] * dstTerm) / outA)
                    .round()
                    .clamp(0, 255);
            dst[dOff + 3] = (outA * 255.0).round().clamp(0, 255);
          }
        }
      }
      return dst;
    });

    return PsMagicWandEngine._rgbaToUiImage(out, w, h);
  }

  /// Fast Offline Spot Healing Brush (Isolate.run!): marks brushed region and diffuses clean
  /// surrounding boundary texture inward iteratively (harmonic membrane fill).
  static Future<ui.Image> applySpotHealing({
    required ui.Image sourceImage,
    required List<Offset> layerLocalStrokePoints,
    required double radiusImgPx,
  }) async {
    final w = sourceImage.width;
    final h = sourceImage.height;
    final bd = await sourceImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return sourceImage;

    final raw = Uint8List.fromList(
      bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes),
    );
    final flatPts = _packPoints(layerLocalStrokePoints);

    final out = await Isolate.run(() {
      final r = radiusImgPx.clamp(3.0, 320.0);
      final rInt = r.ceil();
      final dabs = _sampleDabsFlat(flatPts, math.max(2.0, r * 0.35));
      final dabCount = dabs.length ~/ 2;
      if (dabCount == 0) return null;

      int minX = w - 1, maxX = 0, minY = h - 1, maxY = 0;
      for (int i = 0; i < dabCount; i++) {
        final px = dabs[i * 2];
        final py = dabs[i * 2 + 1];
        minX = math.min(minX, math.max(1, (px - rInt).floor()));
        maxX = math.max(maxX, math.min(w - 2, (px + rInt).ceil()));
        minY = math.min(minY, math.max(1, (py - rInt).floor()));
        maxY = math.max(maxY, math.min(h - 2, (py + rInt).ceil()));
      }
      if (maxX <= minX || maxY <= minY) return null;

      final bw = maxX - minX + 1;
      final bh = maxY - minY + 1;
      final mask = Uint8List(bw * bh);
      final rSq = r * r;

      for (int i = 0; i < dabCount; i++) {
        final px = dabs[i * 2];
        final py = dabs[i * 2 + 1];
        final lxMin = math.max(minX, (px - rInt).floor());
        final lxMax = math.min(maxX, (px + rInt).ceil());
        final lyMin = math.max(minY, (py - rInt).floor());
        final lyMax = math.min(maxY, (py + rInt).ceil());
        for (int y = lyMin; y <= lyMax; y++) {
          final dy = y - py;
          for (int x = lxMin; x <= lxMax; x++) {
            final dx = x - px;
            if (dx * dx + dy * dy <= rSq) {
              mask[(y - minY) * bw + (x - minX)] = 1;
            }
          }
        }
      }

      final healPts = <int>[];
      double ringR = 0, ringG = 0, ringB = 0;
      int ringN = 0;

      for (int y = minY; y <= maxY; y++) {
        for (int x = minX; x <= maxX; x++) {
          final mi = (y - minY) * bw + (x - minX);
          if (mask[mi] == 1) {
            healPts.add(y * w + x);
          } else {
            final o = (y * w + x) * 4;
            ringR += raw[o];
            ringG += raw[o + 1];
            ringB += raw[o + 2];
            ringN++;
          }
        }
      }
      if (healPts.isEmpty) return null;

      if (ringN > 0) {
        final avgR = (ringR / ringN).round();
        final avgG = (ringG / ringN).round();
        final avgB = (ringB / ringN).round();
        for (final pIdx in healPts) {
          final o = pIdx * 4;
          raw[o] = avgR;
          raw[o + 1] = avgG;
          raw[o + 2] = avgB;
        }
      }

      final int iterations = (rInt * 2.4).round().clamp(24, 140);
      for (int iter = 0; iter < iterations; iter++) {
        for (int k = 0; k < healPts.length; k++) {
          final pIdx = healPts[k];
          final o = pIdx * 4;
          final oL = (pIdx - 1) * 4;
          final oR = (pIdx + 1) * 4;
          final oU = (pIdx - w) * 4;
          final oD = (pIdx + w) * 4;
          raw[o] = (raw[oL] + raw[oR] + raw[oU] + raw[oD]) >> 2;
          raw[o + 1] = (raw[oL + 1] + raw[oR + 1] + raw[oU + 1] + raw[oD + 1]) >> 2;
          raw[o + 2] = (raw[oL + 2] + raw[oR + 2] + raw[oU + 2] + raw[oD + 2]) >> 2;
        }
      }
      return raw;
    });

    if (out == null) return sourceImage;
    return PsMagicWandEngine._rgbaToUiImage(out, w, h);
  }
}

// =============================================================================
// 5. PRO EXPORT DIALOG (PNG / JPG / WEBP / GIF / MPG / BMP + Quality + Size + Layer Scope!)
// =============================================================================
/// Result of a background export-size calculation.
/// [exact] is true when [bytes] holds the fully encoded payload (reused on export
/// so no second encode is needed); false means [byteCount] is an approximation.
class PsExportEstimate {
  final int byteCount;
  final Uint8List? bytes;
  final bool exact;

  const PsExportEstimate({
    required this.byteCount,
    this.bytes,
    required this.exact,
  });
}

class PsExportConfig {
  final String format;
  final String qualityPreset; // 'maximum' | 'high' | 'medium' | 'low'
  final int qualityValue; // 10..100
  final int width;
  final int height;
  final bool selectedLayerOnly;
  final bool sendToTimeline;
  final bool pdfExportAllPages;
  /// 'canvas' (document background), 'transparent' (force alpha), or 'white'.
  final String backgroundMode;
  /// Exact bytes produced by the live size estimator for these exact settings.
  final Uint8List? precomputedBytes;

  const PsExportConfig({
    required this.format,
    required this.qualityPreset,
    required this.qualityValue,
    required this.width,
    required this.height,
    required this.selectedLayerOnly,
    this.sendToTimeline = false,
    this.pdfExportAllPages = false,
    this.backgroundMode = 'canvas',
    this.precomputedBytes,
  });
}

String _psExportSettingsKey({
  required String format,
  required int qualityValue,
  required int width,
  required int height,
  required bool selectedLayerOnly,
  required bool pdfExportAllPages,
  required String backgroundMode,
}) =>
    '$format|$qualityValue|$width|$height|$selectedLayerOnly|'
    '$pdfExportAllPages|$backgroundMode';

Future<PsExportConfig?> showPsProExportDialog(
  BuildContext context, {
  required int docWidth,
  required int docHeight,
  required String initialFormat,
  required int initialQuality,
  required bool hasSelectedLayer,
  String? selectedLayerName,
  bool defaultSelectedLayerOnly = false,
  bool pdfHasMultiplePages = false,
  int currentPdfPage = 1,
  int pdfPageCount = 0,
  Future<PsExportEstimate?> Function(PsExportConfig config)? estimateExport,
}) async {
  String format = initialFormat;
  if (!const ['png', 'jpg', 'webp', 'gif', 'mpg', 'bmp', 'pdf', 'psd']
      .contains(format)) {
    format = 'png';
  }
  int qualityVal = initialQuality.clamp(10, 100);
  String qualityPreset = qualityVal >= 96
      ? 'maximum'
      : (qualityVal >= 85 ? 'high' : (qualityVal >= 65 ? 'medium' : 'low'));
  bool selectedOnly = defaultSelectedLayerOnly && hasSelectedLayer;
  bool pdfExportAllPages = false;
  String bgChoice = 'canvas'; // 'canvas' | 'transparent' | 'white'
  String? cachedKey;
  Uint8List? cachedBytes;
  bool lockAspect = true;
  int outW = docWidth;
  int outH = docHeight;
  final double aspect = docWidth / math.max(1, docHeight);
  final wCtrl = TextEditingController(text: '$outW');
  final hCtrl = TextEditingController(text: '$outH');

  const formats = <({String id, String label, String desc})>[
    (id: 'png', label: 'PNG', desc: 'Lossless + Transparent Alpha'),
    (id: 'jpg', label: 'JPG', desc: 'Small File • Web & Social'),
    (id: 'webp', label: 'WEBP', desc: 'Modern Crisp + Alpha'),
    (id: 'gif', label: 'GIF', desc: 'Indexed 256-Color Graphic'),
    (id: 'mpg', label: 'MPG', desc: 'MPEG Video Still (3s Clip)'),
    (id: 'bmp', label: 'BMP', desc: 'Uncompressed Bitmap'),
    (id: 'pdf', label: 'PDF', desc: 'Selectable Vector Text'),
    (id: 'psd', label: 'PSD', desc: 'Editable Raster Layers'),
  ];

  const bgPanel = Color(0xFF1E1F23);
  const bgCard = Color(0xFF25272C);
  const bgControl = Color(0xFF2D3036);
  const borderCol = Color(0xFF32353D);
  const accent = Color(0xFF3B82F6);
  const textCol = Color(0xFFE5E7EB);
  const mutedCol = Color(0xFF9CA3AF);

  final res = await showDialog<PsExportConfig?>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) {
        void setScale(double mult) {
          final nw = (docWidth * mult).round().clamp(32, 7680);
          final nh = (docHeight * mult).round().clamp(32, 7680);
          setDlg(() {
            outW = nw;
            outH = nh;
            wCtrl.text = '$nw';
            hCtrl.text = '$nh';
          });
        }

        void applyQualityPreset(String id, int q) {
          setDlg(() {
            qualityPreset = id;
            qualityVal = q;
          });
        }

        final isLossy = format == 'jpg' || format == 'webp' || format == 'mpg';

        return AlertDialog(
          backgroundColor: bgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: borderCol),
          ),
          titlePadding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
          contentPadding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          title: Row(
            children: [
              const Icon(Icons.save_alt_rounded, size: 18, color: Color(0xFF60A5FA)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Export Image / Layer / PDF / PSD',
                  style: TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w700, color: textCol),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => Navigator.pop(ctx, null),
                icon: const Icon(Icons.close_rounded, size: 17, color: mutedCol),
              ),
            ],
          ),
          content: SizedBox(
            width: 470,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Export Scope: Full Document vs Selected Layer Only
                  if (hasSelectedLayer) ...[
                    const Text(
                      'EXPORT SCOPE',
                      style: TextStyle(
                          fontSize: 9.4,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: mutedCol),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => setDlg(() => selectedOnly = false),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              height: 30,
                              decoration: BoxDecoration(
                                color: !selectedOnly ? accent : bgCard,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                    color: !selectedOnly ? accent : borderCol),
                              ),
                              child: Center(
                                child: Text(
                                  'Full Canvas ($docWidth×$docHeight)',
                                  style: TextStyle(
                                    fontSize: 10.2,
                                    fontWeight: FontWeight.w600,
                                    color: !selectedOnly ? Colors.white : textCol,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: InkWell(
                            onTap: () => setDlg(() {
                              selectedOnly = true;
                              pdfExportAllPages = false;
                            }),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              height: 30,
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              decoration: BoxDecoration(
                                color: selectedOnly ? accent : bgCard,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                    color: selectedOnly ? accent : borderCol),
                              ),
                              child: Center(
                                child: Text(
                                  'Selected Layer (${selectedLayerName ?? "Layer"})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.2,
                                    fontWeight: FontWeight.w600,
                                    color: selectedOnly ? Colors.white : textCol,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],

                  // 2. File Format Grid
                  const Text(
                    'FILE FORMAT',
                    style: TextStyle(
                        fontSize: 9.4,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: mutedCol),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final f in formats)
                        InkWell(
                          onTap: () => setDlg(() => format = f.id),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            width: 146,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 7),
                            decoration: BoxDecoration(
                              color: format == f.id
                                  ? accent.withAlpha(46)
                                  : bgCard,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: format == f.id ? accent : borderCol,
                                width: format == f.id ? 1.3 : 0.9,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  f.label,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: format == f.id
                                        ? Colors.white
                                        : textCol,
                                  ),
                                ),
                                Text(
                                  f.desc,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 8.8, color: mutedCol),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (format == 'png' || format == 'webp' || format == 'gif') ...[
                    const SizedBox(height: 12),
                    const Text(
                      'BACKGROUND / TRANSPARENCY',
                      style: TextStyle(
                        fontSize: 9.4,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: mutedCol,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        for (final bg in const [
                          ('canvas', 'Canvas'),
                          ('transparent', 'Transparent'),
                          ('white', 'White'),
                        ])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2),
                              child: InkWell(
                                onTap: () => setDlg(() => bgChoice = bg.$1),
                                borderRadius: BorderRadius.circular(5),
                                child: Container(
                                  height: 27,
                                  decoration: BoxDecoration(
                                    color:
                                        bgChoice == bg.$1 ? accent : bgControl,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: bgChoice == bg.$1
                                          ? accent
                                          : borderCol,
                                    ),
                                  ),
                                  child: Center(
                                    child: Text(
                                      bg.$2,
                                      style: TextStyle(
                                        fontSize: 9.8,
                                        fontWeight: FontWeight.w600,
                                        color: bgChoice == bg.$1
                                            ? Colors.white
                                            : textCol,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),

                  if (format == 'pdf' && pdfHasMultiplePages) ...[
                    const Text(
                      'PDF PAGES',
                      style: TextStyle(
                        fontSize: 9.4,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: mutedCol,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () =>
                                setDlg(() => pdfExportAllPages = false),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              height: 30,
                              decoration: BoxDecoration(
                                color: !pdfExportAllPages ? accent : bgCard,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color:
                                      !pdfExportAllPages ? accent : borderCol,
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  'Current Page ($currentPdfPage)',
                                  style: TextStyle(
                                    fontSize: 10.2,
                                    fontWeight: FontWeight.w600,
                                    color: !pdfExportAllPages
                                        ? Colors.white
                                        : textCol,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: InkWell(
                            onTap: () => setDlg(() {
                              pdfExportAllPages = true;
                              selectedOnly = false;
                            }),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              height: 30,
                              decoration: BoxDecoration(
                                color: pdfExportAllPages ? accent : bgCard,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color:
                                      pdfExportAllPages ? accent : borderCol,
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  'All Pages ($pdfPageCount)',
                                  style: TextStyle(
                                    fontSize: 10.2,
                                    fontWeight: FontWeight.w600,
                                    color: pdfExportAllPages
                                        ? Colors.white
                                        : textCol,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],

                  if (format == 'pdf' || format == 'psd')
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        format == 'pdf'
                            ? 'PDF pages retain their canvas dimensions.'
                            : 'PSD exports the current page at canvas dimensions.',
                        style: const TextStyle(
                          fontSize: 9.2,
                          color: mutedCol,
                        ),
                      ),
                    ),

                  if (format != 'pdf' && format != 'psd') ...[
                  // 3. Quality Presets (Maximum / High / Medium / Low) + Slider
                  Row(
                    children: [
                      const Text(
                        'IMAGE QUALITY',
                        style: TextStyle(
                            fontSize: 9.4,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: mutedCol),
                      ),
                      const Spacer(),
                      Text(
                        isLossy ? '$qualityVal%' : 'Lossless ($qualityVal%)',
                        style: const TextStyle(
                          fontSize: 10.2,
                          fontFamily: 'Consolas',
                          color: Color(0xFF60A5FA),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      for (final qp in const [
                        ('maximum', 'Maximum', 100),
                        ('high', 'High', 90),
                        ('medium', 'Medium', 75),
                        ('low', 'Low', 50),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: InkWell(
                              onTap: () => applyQualityPreset(qp.$1, qp.$3),
                              borderRadius: BorderRadius.circular(5),
                              child: Container(
                                height: 27,
                                decoration: BoxDecoration(
                                  color: qualityPreset == qp.$1
                                      ? accent
                                      : bgControl,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: qualityPreset == qp.$1
                                        ? accent
                                        : borderCol,
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    qp.$2,
                                    style: TextStyle(
                                      fontSize: 9.8,
                                      fontWeight: FontWeight.w600,
                                      color: qualityPreset == qp.$1
                                          ? Colors.white
                                          : textCol,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  SliderTheme(
                    data: SliderTheme.of(ctx).copyWith(
                      trackHeight: 2.2,
                      activeTrackColor: accent,
                      inactiveTrackColor: const Color(0xFF3A3E48),
                      thumbColor: Colors.white,
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 5.0),
                    ),
                    child: Slider(
                      value: qualityVal.toDouble(),
                      min: 10,
                      max: 100,
                      divisions: 90,
                      onChanged: (v) {
                        final q = v.round();
                        setDlg(() {
                          qualityVal = q;
                          qualityPreset = q >= 96
                              ? 'maximum'
                              : (q >= 85 ? 'high' : (q >= 65 ? 'medium' : 'low'));
                        });
                      },
                    ),
                  ),
                  const SizedBox(height: 6),

                  // 4. Output Size (Width x Height + Scale Pills + Aspect Lock)
                  const Text(
                    'OUTPUT DIMENSIONS (PX)',
                    style: TextStyle(
                        fontSize: 9.4,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: mutedCol),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: wCtrl,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(
                              fontSize: 11.2,
                              fontFamily: 'Consolas',
                              color: textCol),
                          decoration: const InputDecoration(
                            labelText: 'Width',
                            isDense: true,
                          ),
                          onChanged: (v) {
                            final nw = int.tryParse(v.trim());
                            if (nw != null && nw >= 32 && nw <= 7680) {
                              setDlg(() {
                                outW = nw;
                                if (lockAspect) {
                                  outH = (nw / aspect).round().clamp(32, 7680);
                                  hCtrl.text = '$outH';
                                }
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Tooltip(
                        message: lockAspect
                            ? 'Aspect Ratio Locked'
                            : 'Aspect Ratio Free',
                        child: IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () =>
                              setDlg(() => lockAspect = !lockAspect),
                          icon: Icon(
                            lockAspect
                                ? Icons.link_rounded
                                : Icons.link_off_rounded,
                            size: 16,
                            color: lockAspect ? const Color(0xFF60A5FA) : mutedCol,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: hCtrl,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(
                              fontSize: 11.2,
                              fontFamily: 'Consolas',
                              color: textCol),
                          decoration: const InputDecoration(
                            labelText: 'Height',
                            isDense: true,
                          ),
                          onChanged: (v) {
                            final nh = int.tryParse(v.trim());
                            if (nh != null && nh >= 32 && nh <= 7680) {
                              setDlg(() {
                                outH = nh;
                                if (lockAspect) {
                                  outW = (nh * aspect).round().clamp(32, 7680);
                                  wCtrl.text = '$outW';
                                }
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      for (final sc in const [
                        (0.5, '0.5x'),
                        (1.0, '1x (Original)'),
                        (2.0, '2x (HD)'),
                        (4.0, '4x (4K)'),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: OutlinedButton(
                              onPressed: () => setScale(sc.$1),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 25),
                                padding: EdgeInsets.zero,
                                side: const BorderSide(color: borderCol),
                              ),
                              child: Text(
                                sc.$2,
                                style: const TextStyle(
                                    fontSize: 9.2, color: mutedCol),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  ],
                  const SizedBox(height: 10),
                  _PsExportSizeReadout(
                    format: format,
                    qualityValue: qualityVal,
                    width: outW.clamp(32, 7680),
                    height: outH.clamp(32, 7680),
                    selectedLayerOnly: selectedOnly,
                    pdfExportAllPages: pdfExportAllPages,
                    backgroundMode: bgChoice,
                    estimateExport: estimateExport,
                    onExactBytes: (key, bytes) {
                      if (bytes == null) {
                        cachedKey = null;
                        cachedBytes = null;
                      } else {
                        cachedKey = key;
                        cachedBytes = bytes;
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel', style: TextStyle(color: mutedCol)),
            ),
            ElevatedButton.icon(
              onPressed: () {
                final cw = outW.clamp(32, 7680);
                final ch = outH.clamp(32, 7680);
                final key = _psExportSettingsKey(
                  format: format,
                  qualityValue: qualityVal,
                  width: cw,
                  height: ch,
                  selectedLayerOnly: selectedOnly,
                  pdfExportAllPages: pdfExportAllPages,
                  backgroundMode: bgChoice,
                );
                final exactBytes = cachedKey == key ? cachedBytes : null;
                Navigator.pop(
                  ctx,
                  PsExportConfig(
                    format: format,
                    qualityPreset: qualityPreset,
                    qualityValue: qualityVal,
                    width: cw,
                    height: ch,
                    selectedLayerOnly: selectedOnly,
                    pdfExportAllPages: pdfExportAllPages,
                    backgroundMode: bgChoice,
                    precomputedBytes: exactBytes,
                  ),
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: Colors.white,
                elevation: 0,
              ),
              icon: const Icon(Icons.save_alt_rounded, size: 14),
              label: Text(
                format == 'pdf' && pdfHasMultiplePages && pdfExportAllPages
                    ? 'Export PDF ($pdfPageCount Pages)'
                    : 'Export ${format.toUpperCase()} ($outW×$outH)',
                style: const TextStyle(
                    fontSize: 10.8, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        );
      },
    ),
  );

  wCtrl.dispose();
  hCtrl.dispose();
  return res;
}

/// Live, debounced export-size readout. When the full-resolution raster encode
/// completes in the background, its exact bytes are reported through
/// [onExactBytes] so the Export button can save them instantly without a
/// second encode. Stale results are discarded via a monotonic request id.
class _PsExportSizeReadout extends StatefulWidget {
  final String format;
  final int qualityValue;
  final int width;
  final int height;
  final bool selectedLayerOnly;
  final bool pdfExportAllPages;
  final String backgroundMode;
  final Future<PsExportEstimate?> Function(PsExportConfig config)? estimateExport;
  final void Function(String key, Uint8List? bytes) onExactBytes;

  const _PsExportSizeReadout({
    required this.format,
    required this.qualityValue,
    required this.width,
    required this.height,
    required this.selectedLayerOnly,
    required this.pdfExportAllPages,
    required this.backgroundMode,
    required this.estimateExport,
    required this.onExactBytes,
  });

  @override
  State<_PsExportSizeReadout> createState() => _PsExportSizeReadoutState();
}

class _PsExportSizeReadoutState extends State<_PsExportSizeReadout> {
  static const Duration _debounce = Duration(milliseconds: 300);

  Timer? _timer;
  int _requestId = 0;
  bool _loading = true;
  PsExportEstimate? _estimate;
  bool _failed = false;
  late String _key;

  String _computeKey() => _psExportSettingsKey(
        format: widget.format,
        qualityValue: widget.qualityValue,
        width: widget.width,
        height: widget.height,
        selectedLayerOnly: widget.selectedLayerOnly,
        pdfExportAllPages: widget.pdfExportAllPages,
        backgroundMode: widget.backgroundMode,
      );

  @override
  void initState() {
    super.initState();
    _key = _computeKey();
    _schedule(notify: false);
  }

  @override
  void didUpdateWidget(covariant _PsExportSizeReadout oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newKey = _computeKey();
    if (newKey != _key) {
      _key = newKey;
      // Invalidate any cached bytes from the previous settings immediately.
      widget.onExactBytes(_key, null);
      _schedule();
    }
  }

  void _schedule({bool notify = true}) {
    _timer?.cancel();
    _requestId++;
    final reqId = _requestId;
    if (notify) {
      setState(() {
        _loading = true;
        _estimate = null;
        _failed = false;
      });
    } else {
      _loading = true;
      _estimate = null;
      _failed = false;
    }
    _timer = Timer(_debounce, () => _runEstimate(reqId));
  }

  Future<void> _runEstimate(int reqId) async {
    final estimator = widget.estimateExport;
    if (estimator == null) {
      if (!mounted || reqId != _requestId) return;
      setState(() {
        _loading = false;
        _estimate = null;
        _failed = false;
      });
      return;
    }
    final cfg = PsExportConfig(
      format: widget.format,
      qualityPreset: 'custom',
      qualityValue: widget.qualityValue,
      width: widget.width,
      height: widget.height,
      selectedLayerOnly: widget.selectedLayerOnly,
      pdfExportAllPages: widget.pdfExportAllPages,
      backgroundMode: widget.backgroundMode,
    );
    final key = _key;
    try {
      final result = await estimator(cfg);
      if (!mounted || reqId != _requestId) return;
      setState(() {
        _loading = false;
        _estimate = result;
        _failed = false;
      });
      if (result != null && result.exact && result.bytes != null) {
        widget.onExactBytes(key, result.bytes);
      } else {
        widget.onExactBytes(key, null);
      }
    } catch (_) {
      if (!mounted || reqId != _requestId) return;
      setState(() {
        _loading = false;
        _estimate = null;
        _failed = true;
      });
      widget.onExactBytes(key, null);
    }
  }

  void _releaseEstimate() {
    _estimate = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _requestId++;
    widget.onExactBytes(_key, null);
    _releaseEstimate();
    super.dispose();
  }

  String _formatBytes(int bytes, {required bool exact}) {
    final prefix = exact ? '' : '~';
    const double kb = 1024.0;
    const double mb = 1024.0 * 1024.0;
    if (bytes >= mb) {
      return '$prefix${(bytes / mb).toStringAsFixed(2)} MB';
    }
    final kbVal = bytes / kb;
    final rounded = kbVal.round();
    return '$prefix${rounded < 1 ? 1 : rounded} KB';
  }

  @override
  Widget build(BuildContext context) {
    final String valueText;
    final bool muted;
    if (_loading) {
      valueText = 'Calculating...';
      muted = true;
    } else if (_failed) {
      valueText = 'Size unavailable';
      muted = true;
    } else if (_estimate == null) {
      valueText = '—';
      muted = true;
    } else {
      valueText = _formatBytes(_estimate!.byteCount, exact: _estimate!.exact);
      muted = false;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF25272C),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF32353D)),
      ),
      child: Row(
        children: [
          const Icon(Icons.data_usage_rounded,
              size: 14, color: Color(0xFF60A5FA)),
          const SizedBox(width: 7),
          const Expanded(
            child: Text(
              'ESTIMATED FILE SIZE',
              style: TextStyle(
                fontSize: 9.4,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: Color(0xFF9CA3AF),
              ),
            ),
          ),
          Text(
            valueText,
            style: TextStyle(
              fontSize: 11,
              fontFamily: 'Consolas',
              fontWeight: FontWeight.w700,
              color: muted ? const Color(0xFF9CA3AF) : const Color(0xFF60A5FA),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// 6. EDITABLE LAYERED PROJECT SAVE / LOAD (.fspimg JSON Codec — Complete Lossless!)
// =============================================================================
class PsProjectCodec {
  /// Serializes an arbitrary compound [Path] (Boolean Union/Subtract/Intersect) into contour polylines.
  static Map<String, dynamic>? _pathToJson(Path? path) {
    if (path == null) return null;
    final contours = <Map<String, dynamic>>[];
    for (final metric in path.computeMetrics()) {
      final len = metric.length;
      if (len < 0.5) continue;
      final int samples = (len / 4.0).ceil().clamp(6, 420);
      final pts = <List<double>>[];
      for (int i = 0; i <= samples; i++) {
        final dist = (len * i / samples).clamp(0.0, len);
        final tan = metric.getTangentForOffset(dist);
        if (tan != null) {
          pts.add([
            double.parse(tan.position.dx.toStringAsFixed(2)),
            double.parse(tan.position.dy.toStringAsFixed(2)),
          ]);
        }
      }
      if (pts.length >= 2) {
        contours.add({
          'closed': metric.isClosed,
          'pts': pts,
        });
      }
    }
    if (contours.isEmpty) return null;
    return {
      'fillType': path.fillType.index,
      'contours': contours,
    };
  }

  static Path? _pathFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final contours = raw['contours'];
    if (contours is! List || contours.isEmpty) return null;
    final path = Path();
    final ftIdx = _int(raw['fillType'], 0).clamp(0, PathFillType.values.length - 1);
    path.fillType = PathFillType.values[ftIdx];
    int added = 0;
    for (final c in contours) {
      if (c is! Map) continue;
      final rawPts = c['pts'];
      if (rawPts is! List || rawPts.length < 2) continue;
      final pts = <Offset>[];
      for (final pItem in rawPts) {
        if (pItem is List && pItem.length >= 2) {
          pts.add(Offset(
            (pItem[0] as num).toDouble(),
            (pItem[1] as num).toDouble(),
          ));
        }
      }
      if (pts.length >= 2) {
        path.addPolygon(pts, c['closed'] != false);
        added++;
      }
    }
    return added > 0 ? path : null;
  }

  static Map<String, dynamic> _strokeToJson(PsStroke s) => {
        'points': [
          for (final pt in s.points) [pt.dx, pt.dy]
        ],
        'color': s.color.value,
        'size': s.size,
        'opacity': s.opacity,
        'hardness': s.hardness,
        'flow': s.flow,
        'feather': s.feather,
        'isEraser': s.isEraser,
        'isReveal': s.isReveal,
        'isFilledShape': s.isFilledShape,
        'isEllipse': s.isEllipse,
        if (s.customPath != null) 'customPath': _pathToJson(s.customPath),
      };

  static PsStroke _strokeFromJson(Map<String, dynamic> j) {
    final rawPts = (j['points'] is List) ? (j['points'] as List) : const [];
    final pts = <Offset>[];
    for (final it in rawPts) {
      if (it is List && it.length >= 2) {
        pts.add(Offset(
          (it[0] as num).toDouble(),
          (it[1] as num).toDouble(),
        ));
      }
    }
    return PsStroke(
      points: pts,
      color: Color(_int(j['color'], 0xFFFFFFFF)),
      size: _dbl(j['size'], 28.0),
      opacity: _dbl(j['opacity'], 1.0),
      hardness: _dbl(j['hardness'], 0.85),
      flow: _dbl(j['flow'], 1.0),
      feather: _dbl(j['feather'], 0.0),
      isEraser: j['isEraser'] == true,
      isReveal: j['isReveal'] == true,
      isFilledShape: j['isFilledShape'] == true,
      isEllipse: j['isEllipse'] == true,
      customPath: _pathFromJson(j['customPath']),
    );
  }

  static Future<Map<String, dynamic>> layerToJson(PsLayer l) async {
    String? imgBase64;
    if (l.imagePath != null && File(l.imagePath!).existsSync()) {
      try {
        final b = await File(l.imagePath!).readAsBytes();
        if (b.length <= 16 * 1024 * 1024) {
          imgBase64 = base64Encode(b);
        }
      } catch (_) {}
    } else if (l.decodedImage != null &&
        (l.type == 'image' || l.type == 'smart_object')) {
      try {
        final bd =
            await l.decodedImage!.toByteData(format: ui.ImageByteFormat.png);
        if (bd != null) {
          imgBase64 = base64Encode(bd.buffer.asUint8List());
        }
      } catch (_) {}
    }

    final smartJson = <Map<String, dynamic>>[];
    for (final ch in l.smartChildren) {
      smartJson.add(await layerToJson(ch));
    }

    return {
      'id': l.id,
      'name': l.name,
      'type': l.type,
      'visible': l.visible,
      'locked': l.locked,
      'opacity': l.opacity,
      'blendModeId': l.blendModeId,
      'clippedToBelow': l.clippedToBelow,
      'groupId': l.groupId,
      'groupExpanded': l.groupExpanded,
      'x': l.x,
      'y': l.y,
      'width': l.width,
      'height': l.height,
      'scale': l.scale,
      'rotationDeg': l.rotationDeg,
      'flipH': l.flipH,
      'flipV': l.flipV,
      'imagePath': l.imagePath,
      'originalImagePath': l.originalImagePath,
      'imageBase64': imgBase64,
      'paintStrokes': [for (final s in l.paintStrokes) _strokeToJson(s)],
      'hasMask': l.hasMask,
      'maskDisabled': l.maskDisabled,
      'maskLinked': l.maskLinked,
      'maskInverted': l.maskInverted,
      'maskStrokes': [for (final s in l.maskStrokes) _strokeToJson(s)],
      'maskFeather': l.maskFeather,
      'edgeSmooth': l.edgeSmooth,
      'spillClean': l.spillClean,
      'shapeKind': l.shapeKind,
      'fillColor': l.fillColor.value,
      'hasFill': l.hasFill,
      'strokeColor': l.strokeColor.value,
      'strokeWidth': l.strokeWidth,
      'cornerRadius': l.cornerRadius,
      'customPolygonPts': [
        for (final pt in l.customPolygonPts) [pt.dx, pt.dy]
      ],
      'text': l.text,
      'fontSize': l.fontSize,
      'fontFamily': l.fontFamily,
      'fontDisplayName': l.fontDisplayName,
      'fontPath': l.fontPath,
      'fontWeightVal': l.fontWeightVal,
      'isBold': l.isBold,
      'isItalic': l.isItalic,
      'isUnderline': l.isUnderline,
      'isStrikethrough': l.isStrikethrough,
      'isOverline': l.isOverline,
      'textCase': l.textCase,
      'lineHeight': l.lineHeight,
      'letterSpacing': l.letterSpacing,
      'wordSpacing': l.wordSpacing,
      'isRtl': l.isRtl,
      'isVertical': l.isVertical,
      'textCurveBend': l.textCurveBend,
      'textAlign': l.textAlign.index,
      'textColor': l.textColor.value,
      'appliedTextStyleId': l.appliedTextStyleId,
      'textHasGradient': l.textHasGradient,
      'textGradColor1': l.textGradColor1.value,
      'textGradColor2': l.textGradColor2.value,
      'textGradAngleDeg': l.textGradAngleDeg,
      'textGlowEnabled': l.textGlowEnabled,
      'textGlowColor': l.textGlowColor.value,
      'textGlowBlur': l.textGlowBlur,
      'textGlowOpacity': l.textGlowOpacity,
      'textGlowPasses': l.textGlowPasses,
      'textHasBg': l.textHasBg,
      'textBgColor': l.textBgColor.value,
      'textBgOpacity': l.textBgOpacity,
      'textBgRadius': l.textBgRadius,
      // Complete Multi-Stop Gradient Properties
      'gradColor1': l.gradColor1.value,
      'gradColor2': l.gradColor2.value,
      'gradHasMidColor': l.gradHasMidColor,
      'gradMidColor': l.gradMidColor.value,
      'gradColors': [for (final c in l.gradColors) c.value],
      'gradStops': List<double>.from(l.gradStops),
      'gradStyle': l.gradStyle,
      'gradReverse': l.gradReverse,
      'gradIsRadial': l.gradIsRadial,
      'gradStartFrac': [l.gradStartFrac.dx, l.gradStartFrac.dy],
      'gradEndFrac': [l.gradEndFrac.dx, l.gradEndFrac.dy],
      'dropShadowEnabled': l.dropShadowEnabled,
      'dropShadowColor': l.dropShadowColor.value,
      'dropShadowBlur': l.dropShadowBlur,
      'dropShadowOffsetX': l.dropShadowOffsetX,
      'dropShadowOffsetY': l.dropShadowOffsetY,
      'dropShadowOpacity': l.dropShadowOpacity,
      'contactShadowEnabled': l.contactShadowEnabled,
      'contactShadowOpacity': l.contactShadowOpacity,
      'contactShadowSpread': l.contactShadowSpread,
      'contactShadowOffsetY': l.contactShadowOffsetY,
      // Layer Styles (fx)
      'fxStrokeEnabled': l.fxStrokeEnabled,
      'fxStrokeColor': l.fxStrokeColor.value,
      'fxStrokeWidth': l.fxStrokeWidth,
      'fxColorOverlayEnabled': l.fxColorOverlayEnabled,
      'fxColorOverlayColor': l.fxColorOverlayColor.value,
      'fxColorOverlayOpacity': l.fxColorOverlayOpacity,
      'fxGradOverlayEnabled': l.fxGradOverlayEnabled,
      'fxGradOverlayColor1': l.fxGradOverlayColor1.value,
      'fxGradOverlayColor2': l.fxGradOverlayColor2.value,
      'fxGradOverlayAngleDeg': l.fxGradOverlayAngleDeg,
      'fxGradOverlayOpacity': l.fxGradOverlayOpacity,
      'fxInnerGlowEnabled': l.fxInnerGlowEnabled,
      'fxInnerGlowColor': l.fxInnerGlowColor.value,
      'fxInnerGlowBlur': l.fxInnerGlowBlur,
      'fxInnerGlowOpacity': l.fxInnerGlowOpacity,
      'fxBevelEnabled': l.fxBevelEnabled,
      'fxBevelDepth': l.fxBevelDepth,
      'fxBevelOpacity': l.fxBevelOpacity,
      // Adjustment Layer
      'adjKind': l.adjKind,
      'adjBrightness': l.adjBrightness,
      'adjContrast': l.adjContrast,
      'adjHue': l.adjHue,
      'adjSaturation': l.adjSaturation,
      'adjLightness': l.adjLightness,
      'adjRed': l.adjRed,
      'adjGreen': l.adjGreen,
      'adjBlue': l.adjBlue,
      'adjBlack': l.adjBlack,
      'adjWhite': l.adjWhite,
      'adjGamma': l.adjGamma,
      'adjColor': l.adjColor.value,
      // Perspective Corners
      'perspectiveCorners': l.perspectiveCorners == null
          ? null
          : [
              for (final pt in l.perspectiveCorners!) [pt.dx, pt.dy]
            ],
      // Smart Object Children
      'smartChildren': smartJson,
    };
  }

  static Future<PsLayer> layerFromJson(
    Map<String, dynamic> j, {
    required Future<ui.Image?> Function(String path) decodeFile,
  }) async {
    String? imgPath = j['imagePath']?.toString();
    ui.Image? decoded;
    if (imgPath != null && File(imgPath).existsSync()) {
      decoded = await decodeFile(imgPath);
    }
    if (decoded == null &&
        j['imageBase64'] is String &&
        (j['imageBase64'] as String).isNotEmpty) {
      try {
        final bytes = base64Decode(j['imageBase64'] as String);
        final restoreDir = Directory(
          p.join(Directory.systemTemp.path, 'studio_fspimg_assets'),
        );
        if (!restoreDir.existsSync()) restoreDir.createSync(recursive: true);
        final outFile = File(p.join(
          restoreDir.path,
          'asset_${DateTime.now().microsecondsSinceEpoch}_${j['id'].hashCode.abs()}.png',
        ));
        await outFile.writeAsBytes(bytes, flush: true);
        imgPath = outFile.path;
        decoded = await decodeFile(outFile.path);
      } catch (_) {}
    }

    final poly = <Offset>[];
    if (j['customPolygonPts'] is List) {
      for (final it in (j['customPolygonPts'] as List)) {
        if (it is List && it.length >= 2) {
          poly.add(Offset((it[0] as num).toDouble(), (it[1] as num).toDouble()));
        }
      }
    }

    List<Offset>? persp;
    if (j['perspectiveCorners'] is List &&
        (j['perspectiveCorners'] as List).length == 4) {
      persp = [
        for (final it in (j['perspectiveCorners'] as List))
          Offset((it[0] as num).toDouble(), (it[1] as num).toDouble()),
      ];
    }

    final smartKids = <PsLayer>[];
    if (j['smartChildren'] is List) {
      for (final ch in (j['smartChildren'] as List)) {
        if (ch is Map) {
          smartKids.add(await layerFromJson(
            Map<String, dynamic>.from(ch),
            decodeFile: decodeFile,
          ));
        }
      }
    }

    final gradCols = <Color>[];
    if (j['gradColors'] is List) {
      for (final cv in (j['gradColors'] as List)) {
        if (cv is num) gradCols.add(Color(cv.toInt()));
      }
    }
    final gradStps = <double>[];
    if (j['gradStops'] is List) {
      for (final sv in (j['gradStops'] as List)) {
        if (sv is num) gradStps.add(sv.toDouble().clamp(0.0, 1.0));
      }
    }

    final gs = (j['gradStartFrac'] is List && (j['gradStartFrac'] as List).length >= 2)
        ? Offset(((j['gradStartFrac'] as List)[0] as num).toDouble(),
            ((j['gradStartFrac'] as List)[1] as num).toDouble())
        : const Offset(0, 0);
    final ge = (j['gradEndFrac'] is List && (j['gradEndFrac'] as List).length >= 2)
        ? Offset(((j['gradEndFrac'] as List)[0] as num).toDouble(),
            ((j['gradEndFrac'] as List)[1] as num).toDouble())
        : const Offset(1, 1);

    final alignIdx = _int(j['textAlign'], TextAlign.center.index)
        .clamp(0, TextAlign.values.length - 1);

    final isRad = j['gradIsRadial'] == true;
    final rawStyle = j['gradStyle']?.toString();

    return PsLayer(
      id: (j['id'] ?? 'l_${DateTime.now().microsecondsSinceEpoch}').toString(),
      name: (j['name'] ?? 'Layer').toString(),
      type: (j['type'] ?? 'image').toString(),
      visible: j['visible'] != false,
      locked: j['locked'] == true,
      opacity: _dbl(j['opacity'], 1.0),
      blendModeId: (j['blendModeId'] ?? 'normal').toString(),
      clippedToBelow: j['clippedToBelow'] == true,
      groupId: j['groupId']?.toString(),
      groupExpanded: j['groupExpanded'] != false,
      x: _dbl(j['x'], 960),
      y: _dbl(j['y'], 540),
      width: _dbl(j['width'], 600),
      height: _dbl(j['height'], 600),
      scale: _dbl(j['scale'], 1.0),
      rotationDeg: _dbl(j['rotationDeg'], 0.0),
      flipH: j['flipH'] == true,
      flipV: j['flipV'] == true,
      imagePath: imgPath,
      originalImagePath: j['originalImagePath']?.toString() ?? imgPath,
      decodedImage: decoded,
      paintStrokes: (j['paintStrokes'] is List)
          ? (j['paintStrokes'] as List)
              .whereType<Map>()
              .map((m) => _strokeFromJson(Map<String, dynamic>.from(m)))
              .toList()
          : [],
      hasMask: j['hasMask'] == true,
      maskDisabled: j['maskDisabled'] == true,
      maskLinked: j['maskLinked'] != false,
      maskInverted: j['maskInverted'] == true,
      maskStrokes: (j['maskStrokes'] is List)
          ? (j['maskStrokes'] as List)
              .whereType<Map>()
              .map((m) => _strokeFromJson(Map<String, dynamic>.from(m)))
              .toList()
          : [],
      maskFeather: _dbl(j['maskFeather'], 0.0),
      edgeSmooth: _dbl(j['edgeSmooth'], 0.0),
      spillClean: _dbl(j['spillClean'], 0.0),
      shapeKind: (j['shapeKind'] ?? 'rounded').toString(),
      fillColor: Color(_int(j['fillColor'], 0xFF06B6D4)),
      hasFill: j['hasFill'] != false,
      strokeColor: Color(_int(j['strokeColor'], 0xFFFFFFFF)),
      strokeWidth: _dbl(j['strokeWidth'], 4.0),
      cornerRadius: _dbl(j['cornerRadius'], 24.0),
      customPolygonPts: poly,
      text: (j['text'] ?? 'Text').toString(),
      fontSize: _dbl(j['fontSize'], 86.0),
      fontFamily: (j['fontFamily'] ?? 'Segoe UI').toString(),
      fontDisplayName: (j['fontDisplayName'] ?? 'Segoe UI').toString(),
      fontPath: j['fontPath']?.toString(),
      fontWeightVal: _int(j['fontWeightVal'], 700),
      isBold: j['isBold'] != false,
      isItalic: j['isItalic'] == true,
      isUnderline: j['isUnderline'] == true,
      isStrikethrough: j['isStrikethrough'] == true,
      isOverline: j['isOverline'] == true,
      textCase: (j['textCase'] ?? 'normal').toString(),
      lineHeight: _dbl(j['lineHeight'], 1.20),
      letterSpacing: _dbl(j['letterSpacing'], 0.0),
      wordSpacing: _dbl(j['wordSpacing'], 0.0),
      isRtl: j['isRtl'] == true,
      isVertical: j['isVertical'] == true,
      textCurveBend: _dbl(j['textCurveBend'], 0.0),
      textAlign: TextAlign.values[alignIdx],
      textColor: Color(_int(j['textColor'], 0xFFFFFFFF)),
      appliedTextStyleId: j['appliedTextStyleId']?.toString(),
      textHasGradient: j['textHasGradient'] == true,
      textGradColor1: Color(_int(j['textGradColor1'], 0xFFFACC15)),
      textGradColor2: Color(_int(j['textGradColor2'], 0xFFF97316)),
      textGradAngleDeg: _dbl(j['textGradAngleDeg'], 90.0),
      textGlowEnabled: j['textGlowEnabled'] == true,
      textGlowColor: Color(_int(j['textGlowColor'], 0xFF22D3EE)),
      textGlowBlur: _dbl(j['textGlowBlur'], 24.0),
      textGlowOpacity: _dbl(j['textGlowOpacity'], 0.85),
      textGlowPasses: _int(j['textGlowPasses'], 2),
      textHasBg: j['textHasBg'] == true,
      textBgColor: Color(_int(j['textBgColor'], 0xFF0B1120)),
      textBgOpacity: _dbl(j['textBgOpacity'], 0.72),
      textBgRadius: _dbl(j['textBgRadius'], 16.0),
      gradColor1: Color(_int(j['gradColor1'], 0xFF06B6D4)),
      gradColor2: Color(_int(j['gradColor2'], 0xFFA855F7)),
      gradHasMidColor: j['gradHasMidColor'] == true,
      gradMidColor: Color(_int(j['gradMidColor'], 0xFF3B82F6)),
      gradColors: gradCols,
      gradStops: gradStps,
      gradStyle: (rawStyle != null && rawStyle.isNotEmpty)
          ? rawStyle
          : (isRad ? 'radial' : 'linear'),
      gradReverse: j['gradReverse'] == true,
      gradIsRadial: isRad,
      gradStartFrac: gs,
      gradEndFrac: ge,
      dropShadowEnabled: j['dropShadowEnabled'] == true,
      dropShadowColor: Color(_int(j['dropShadowColor'], 0xFF000000)),
      dropShadowBlur: _dbl(j['dropShadowBlur'], 24.0),
      dropShadowOffsetX: _dbl(j['dropShadowOffsetX'], 0.0),
      dropShadowOffsetY: _dbl(j['dropShadowOffsetY'], 14.0),
      dropShadowOpacity: _dbl(j['dropShadowOpacity'], 0.65),
      contactShadowEnabled: j['contactShadowEnabled'] == true,
      contactShadowOpacity: _dbl(j['contactShadowOpacity'], 0.55),
      contactShadowSpread: _dbl(j['contactShadowSpread'], 0.72),
      contactShadowOffsetY: _dbl(j['contactShadowOffsetY'], 18.0),
      fxStrokeEnabled: j['fxStrokeEnabled'] == true,
      fxStrokeColor: Color(_int(j['fxStrokeColor'], 0xFFFFFFFF)),
      fxStrokeWidth: _dbl(j['fxStrokeWidth'], 8.0),
      fxColorOverlayEnabled: j['fxColorOverlayEnabled'] == true,
      fxColorOverlayColor: Color(_int(j['fxColorOverlayColor'], 0xFF3B82F6)),
      fxColorOverlayOpacity: _dbl(j['fxColorOverlayOpacity'], 0.75),
      fxGradOverlayEnabled: j['fxGradOverlayEnabled'] == true,
      fxGradOverlayColor1: Color(_int(j['fxGradOverlayColor1'], 0xFF06B6D4)),
      fxGradOverlayColor2: Color(_int(j['fxGradOverlayColor2'], 0xFFA855F7)),
      fxGradOverlayAngleDeg: _dbl(j['fxGradOverlayAngleDeg'], 90.0),
      fxGradOverlayOpacity: _dbl(j['fxGradOverlayOpacity'], 0.80),
      fxInnerGlowEnabled: j['fxInnerGlowEnabled'] == true,
      fxInnerGlowColor: Color(_int(j['fxInnerGlowColor'], 0xFF22D3EE)),
      fxInnerGlowBlur: _dbl(j['fxInnerGlowBlur'], 18.0),
      fxInnerGlowOpacity: _dbl(j['fxInnerGlowOpacity'], 0.70),
      fxBevelEnabled: j['fxBevelEnabled'] == true,
      fxBevelDepth: _dbl(j['fxBevelDepth'], 5.0),
      fxBevelOpacity: _dbl(j['fxBevelOpacity'], 0.65),
      adjKind: (j['adjKind'] ?? 'brightness_contrast').toString(),
      adjBrightness: _dbl(j['adjBrightness'], 0.0),
      adjContrast: _dbl(j['adjContrast'], 0.0),
      adjHue: _dbl(j['adjHue'], 0.0),
      adjSaturation: _dbl(j['adjSaturation'], 0.0),
      adjLightness: _dbl(j['adjLightness'], 0.0),
      adjRed: _dbl(j['adjRed'], 0.0),
      adjGreen: _dbl(j['adjGreen'], 0.0),
      adjBlue: _dbl(j['adjBlue'], 0.0),
      adjBlack: _dbl(j['adjBlack'], 0.0),
      adjWhite: _dbl(j['adjWhite'], 1.0),
      adjGamma: _dbl(j['adjGamma'], 0.0),
      adjColor: Color(_int(j['adjColor'], 0xFF3B82F6)),
      perspectiveCorners: persp,
      smartChildren: smartKids,
    );
  }

  static int _int(dynamic v, int fb) =>
      (v is num) ? v.toInt() : (int.tryParse('$v') ?? fb);
  static double _dbl(dynamic v, double fb) =>
      (v is num) ? v.toDouble() : (double.tryParse('$v') ?? fb);
}
