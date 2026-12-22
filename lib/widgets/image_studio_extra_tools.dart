// Image Studio Pro — Photoshop Custom Shapes Library & Extra Pixel Tools Engine
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

// =============================================================================
// 1. PHOTOSHOP CUSTOM SHAPES LIBRARY (Arrows, Trees/Nature, Animals, Badges, Basic)
// =============================================================================
class PsCustomShapeSpec {
  final String id;
  final String label;
  final String category; // 'Basic' | 'Arrows' | 'Nature & Trees' | 'Animals' | 'Badges & Symbols'

  const PsCustomShapeSpec({
    required this.id,
    required this.label,
    required this.category,
  });
}

class PsCustomShapesLibrary {
  static const List<String> categories = [
    'All',
    'Basic',
    'Arrows',
    'Nature & Trees',
    'Animals',
    'Badges & Symbols',
  ];

  static const List<PsCustomShapeSpec> allShapes = [
    // Basic
    PsCustomShapeSpec(id: 'rect', label: 'Rectangle', category: 'Basic'),
    PsCustomShapeSpec(id: 'rounded', label: 'Rounded Rect', category: 'Basic'),
    PsCustomShapeSpec(id: 'circle', label: 'Circle / Oval', category: 'Basic'),
    PsCustomShapeSpec(id: 'triangle', label: 'Triangle', category: 'Basic'),
    PsCustomShapeSpec(id: 'hexagon', label: 'Hexagon', category: 'Basic'),
    PsCustomShapeSpec(id: 'diamond', label: 'Diamond', category: 'Basic'),
    PsCustomShapeSpec(id: 'arch', label: 'Arch / Dome', category: 'Basic'),
    PsCustomShapeSpec(id: 'line', label: 'Line', category: 'Basic'),

    // Arrows
    PsCustomShapeSpec(id: 'arrow', label: 'Simple Arrow', category: 'Arrows'),
    PsCustomShapeSpec(id: 'arrow_block', label: 'Block Arrow', category: 'Arrows'),
    PsCustomShapeSpec(id: 'arrow_double', label: 'Double Arrow', category: 'Arrows'),
    PsCustomShapeSpec(id: 'arrow_curved', label: 'Curved Arrow', category: 'Arrows'),
    PsCustomShapeSpec(id: 'chevron', label: 'Chevron', category: 'Arrows'),

    // Nature & Trees
    PsCustomShapeSpec(id: 'tree_pine', label: 'Pine Tree', category: 'Nature & Trees'),
    PsCustomShapeSpec(id: 'tree_oak', label: 'Oak Tree', category: 'Nature & Trees'),
    PsCustomShapeSpec(id: 'tree_palm', label: 'Palm Tree', category: 'Nature & Trees'),
    PsCustomShapeSpec(id: 'leaf', label: 'Leaf', category: 'Nature & Trees'),
    PsCustomShapeSpec(id: 'cloud', label: 'Cloud', category: 'Nature & Trees'),
    PsCustomShapeSpec(id: 'sun', label: 'Sun', category: 'Nature & Trees'),
    PsCustomShapeSpec(id: 'moon', label: 'Crescent Moon', category: 'Nature & Trees'),
    PsCustomShapeSpec(id: 'mountain', label: 'Mountains', category: 'Nature & Trees'),
    PsCustomShapeSpec(id: 'flame', label: 'Fire Flame', category: 'Nature & Trees'),
    PsCustomShapeSpec(id: 'water_drop', label: 'Water Drop', category: 'Nature & Trees'),

    // Animals
    PsCustomShapeSpec(id: 'animal_butterfly', label: 'Butterfly', category: 'Animals'),
    PsCustomShapeSpec(id: 'animal_paw', label: 'Paw Print', category: 'Animals'),
    PsCustomShapeSpec(id: 'animal_bird', label: 'Flying Bird', category: 'Animals'),
    PsCustomShapeSpec(id: 'animal_fish', label: 'Fish', category: 'Animals'),
    PsCustomShapeSpec(id: 'animal_cat', label: 'Cat Silhouette', category: 'Animals'),
    PsCustomShapeSpec(id: 'animal_dolphin', label: 'Dolphin', category: 'Animals'),

    // Badges & Symbols
    PsCustomShapeSpec(id: 'star', label: '5-Point Star', category: 'Badges & Symbols'),
    PsCustomShapeSpec(id: 'starburst', label: 'Starburst Seal', category: 'Badges & Symbols'),
    PsCustomShapeSpec(id: 'heart', label: 'Heart', category: 'Badges & Symbols'),
    PsCustomShapeSpec(id: 'crown', label: 'Crown', category: 'Badges & Symbols'),
    PsCustomShapeSpec(id: 'shield', label: 'Shield Badge', category: 'Badges & Symbols'),
    PsCustomShapeSpec(id: 'speech_bubble', label: 'Speech Bubble', category: 'Badges & Symbols'),
    PsCustomShapeSpec(id: 'ribbon', label: 'Ribbon Banner', category: 'Badges & Symbols'),
    PsCustomShapeSpec(id: 'lightning', label: 'Lightning Bolt', category: 'Badges & Symbols'),
    PsCustomShapeSpec(id: 'checkmark', label: 'Checkmark', category: 'Badges & Symbols'),
  ];

  static String displayName(String kind) {
    for (final s in allShapes) {
      if (s.id == kind) return s.label;
    }
    return kind.isEmpty ? 'Shape' : '${kind[0].toUpperCase()}${kind.substring(1)}';
  }

  /// Builds a crisp vector [Path] centered at (0,0) spanning [-w/2..w/2, -h/2..h/2].
  /// Helper maps normalized [0..1, 0..1] coordinates directly into layer box!
  static Path buildShapePath(
    String kind,
    double w,
    double h, {
    double cornerRadius = 24.0,
  }) {
    final hw = w / 2.0;
    final hh = h / 2.0;
    Offset pt(double nx, double ny) => Offset((nx - 0.5) * w, (ny - 0.5) * h);
    Rect box(double x1, double y1, double x2, double y2) =>
        Rect.fromPoints(pt(x1, y1), pt(x2, y2));

    Path poly(List<List<double>> coords, {bool close = true}) {
      final p = Path();
      if (coords.isEmpty) return p;
      final first = pt(coords.first[0], coords.first[1]);
      p.moveTo(first.dx, first.dy);
      for (int i = 1; i < coords.length; i++) {
        final q = pt(coords[i][0], coords[i][1]);
        p.lineTo(q.dx, q.dy);
      }
      if (close) p.close();
      return p;
    }

    switch (kind) {
      case 'rect':
        return Path()..addRect(Rect.fromCenter(center: Offset.zero, width: w, height: h));
      case 'circle':
        return Path()..addOval(Rect.fromCenter(center: Offset.zero, width: w, height: h));
      case 'rounded':
        return Path()
          ..addRRect(RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: w, height: h),
            Radius.circular(cornerRadius.clamp(0.0, math.min(hw, hh))),
          ));
      case 'triangle':
        return poly([
          [0.50, 0.04],
          [0.96, 0.94],
          [0.04, 0.94],
        ]);
      case 'diamond':
        return poly([
          [0.50, 0.03],
          [0.97, 0.50],
          [0.50, 0.97],
          [0.03, 0.50],
        ]);
      case 'hexagon':
        final p = Path();
        for (int i = 0; i < 6; i++) {
          final a = -math.pi / 2 + i * math.pi / 3;
          final o = Offset(math.cos(a) * hw * 0.95, math.sin(a) * hh * 0.95);
          if (i == 0) {
            p.moveTo(o.dx, o.dy);
          } else {
            p.lineTo(o.dx, o.dy);
          }
        }
        return p..close();
      case 'arch':
        final p = Path();
        p.moveTo(-hw, hh);
        p.lineTo(-hw, 0);
        p.arcTo(
          Rect.fromLTWH(-hw, -hh, w, h),
          math.pi,
          math.pi,
          false,
        );
        p.lineTo(hw, hh);
        p.close();
        return p;

      // --- ARROWS ---
      case 'arrow_block':
        return poly([
          [0.04, 0.32],
          [0.58, 0.32],
          [0.58, 0.12],
          [0.96, 0.50],
          [0.58, 0.88],
          [0.58, 0.68],
          [0.04, 0.68],
        ]);
      case 'arrow_double':
        return poly([
          [0.04, 0.50],
          [0.28, 0.16],
          [0.28, 0.35],
          [0.72, 0.35],
          [0.72, 0.16],
          [0.96, 0.50],
          [0.72, 0.84],
          [0.72, 0.65],
          [0.28, 0.65],
          [0.28, 0.84],
        ]);
      case 'arrow_curved':
        final p = Path();
        final s = pt(0.10, 0.84);
        final c1 = pt(0.12, 0.32);
        final c2 = pt(0.40, 0.24);
        final m1 = pt(0.64, 0.26);
        p.moveTo(s.dx, s.dy);
        p.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, m1.dx, m1.dy);
        final hTop = pt(0.64, 0.08);
        final tip = pt(0.95, 0.36);
        final hBot = pt(0.64, 0.62);
        final m2 = pt(0.64, 0.44);
        p.lineTo(hTop.dx, hTop.dy);
        p.lineTo(tip.dx, tip.dy);
        p.lineTo(hBot.dx, hBot.dy);
        p.lineTo(m2.dx, m2.dy);
        final c3 = pt(0.42, 0.44);
        final c4 = pt(0.26, 0.54);
        final endB = pt(0.24, 0.84);
        p.cubicTo(c3.dx, c3.dy, c4.dx, c4.dy, endB.dx, endB.dy);
        p.close();
        return p;
      case 'chevron':
        return poly([
          [0.10, 0.14],
          [0.54, 0.14],
          [0.90, 0.50],
          [0.54, 0.86],
          [0.10, 0.86],
          [0.46, 0.50],
        ]);

      // --- NATURE & TREES ---
      case 'tree_pine':
        return poly([
          [0.50, 0.04],
          [0.74, 0.32],
          [0.62, 0.32],
          [0.84, 0.58],
          [0.68, 0.58],
          [0.90, 0.80],
          [0.58, 0.80],
          [0.58, 0.96],
          [0.42, 0.96],
          [0.42, 0.80],
          [0.10, 0.80],
          [0.32, 0.58],
          [0.16, 0.58],
          [0.38, 0.32],
          [0.26, 0.32],
        ]);
      case 'tree_oak':
        final canopy = Path()
          ..addOval(box(0.26, 0.05, 0.74, 0.45))
          ..addOval(box(0.08, 0.22, 0.52, 0.66))
          ..addOval(box(0.48, 0.22, 0.92, 0.66))
          ..addOval(box(0.22, 0.34, 0.78, 0.72));
        final trunk = poly([
          [0.43, 0.62],
          [0.57, 0.62],
          [0.61, 0.96],
          [0.39, 0.96],
        ]);
        return Path.combine(PathOperation.union, canopy, trunk);
      case 'tree_palm':
        final trunk = Path();
        trunk.moveTo(pt(0.44, 0.96).dx, pt(0.44, 0.96).dy);
        trunk.quadraticBezierTo(
          pt(0.46, 0.64).dx,
          pt(0.46, 0.64).dy,
          pt(0.50, 0.36).dx,
          pt(0.50, 0.36).dy,
        );
        trunk.lineTo(pt(0.57, 0.36).dx, pt(0.57, 0.36).dy);
        trunk.quadraticBezierTo(
          pt(0.55, 0.66).dx,
          pt(0.55, 0.66).dy,
          pt(0.60, 0.96).dx,
          pt(0.60, 0.96).dy,
        );
        trunk.close();
        // Clean symmetric 5 palm fronds
        Path frondCurve(double c1x, double c1y, double tipX, double tipY, double c2x, double c2y) {
          return Path()
            ..moveTo(pt(0.53, 0.36).dx, pt(0.53, 0.36).dy)
            ..quadraticBezierTo(pt(c1x, c1y).dx, pt(c1x, c1y).dy, pt(tipX, tipY).dx, pt(tipX, tipY).dy)
            ..quadraticBezierTo(pt(c2x, c2y).dx, pt(c2x, c2y).dy, pt(0.53, 0.41).dx, pt(0.53, 0.41).dy)
            ..close();
        }
        var palm = trunk;
        for (final fr in [
          frondCurve(0.28, 0.16, 0.06, 0.44, 0.30, 0.34),
          frondCurve(0.32, 0.04, 0.14, 0.16, 0.38, 0.22),
          frondCurve(0.54, 0.02, 0.58, 0.06, 0.50, 0.20),
          frondCurve(0.76, 0.06, 0.90, 0.20, 0.70, 0.24),
          frondCurve(0.80, 0.22, 0.94, 0.48, 0.72, 0.36),
        ]) {
          palm = Path.combine(PathOperation.union, palm, fr);
        }
        return palm;
      case 'leaf':
        final p = Path();
        p.moveTo(pt(0.10, 0.90).dx, pt(0.10, 0.90).dy);
        p.cubicTo(
          pt(0.08, 0.36).dx,
          pt(0.08, 0.36).dy,
          pt(0.46, 0.08).dx,
          pt(0.46, 0.08).dy,
          pt(0.92, 0.08).dx,
          pt(0.92, 0.08).dy,
        );
        p.cubicTo(
          pt(0.92, 0.56).dx,
          pt(0.92, 0.56).dy,
          pt(0.64, 0.92).dx,
          pt(0.64, 0.92).dy,
          pt(0.10, 0.90).dx,
          pt(0.10, 0.90).dy,
        );
        p.close();
        return p;
      case 'cloud':
        final c1 = Path()..addOval(box(0.10, 0.42, 0.46, 0.82));
        final c2 = Path()..addOval(box(0.28, 0.16, 0.70, 0.66));
        final c3 = Path()..addOval(box(0.54, 0.34, 0.92, 0.82));
        final base = Path()..addRect(box(0.26, 0.54, 0.74, 0.82));
        var cl = Path.combine(PathOperation.union, c1, c2);
        cl = Path.combine(PathOperation.union, cl, c3);
        return Path.combine(PathOperation.union, cl, base);
      case 'sun':
        final rays = 16;
        final p = Path();
        for (int i = 0; i < rays * 2; i++) {
          final radX = (i.isEven ? 0.96 : 0.64) * hw;
          final radY = (i.isEven ? 0.96 : 0.64) * hh;
          final a = -math.pi / 2 + i * math.pi / rays;
          final o = Offset(math.cos(a) * radX, math.sin(a) * radY);
          if (i == 0) {
            p.moveTo(o.dx, o.dy);
          } else {
            p.lineTo(o.dx, o.dy);
          }
        }
        return p..close();
      case 'moon':
        final full = Path()..addOval(box(0.08, 0.08, 0.92, 0.92));
        final cut = Path()..addOval(box(0.32, 0.04, 1.04, 0.78));
        return Path.combine(PathOperation.difference, full, cut);
      case 'mountain':
        return poly([
          [0.03, 0.90],
          [0.36, 0.20],
          [0.56, 0.56],
          [0.72, 0.32],
          [0.97, 0.90],
        ]);
      case 'flame':
        final p = Path();
        p.moveTo(pt(0.50, 0.04).dx, pt(0.50, 0.04).dy);
        p.cubicTo(
          pt(0.84, 0.34).dx,
          pt(0.84, 0.34).dy,
          pt(0.92, 0.68).dx,
          pt(0.92, 0.68).dy,
          pt(0.72, 0.90).dx,
          pt(0.72, 0.90).dy,
        );
        p.quadraticBezierTo(
          pt(0.50, 1.00).dx,
          pt(0.50, 1.00).dy,
          pt(0.28, 0.90).dx,
          pt(0.28, 0.90).dy,
        );
        p.cubicTo(
          pt(0.06, 0.68).dx,
          pt(0.06, 0.68).dy,
          pt(0.18, 0.36).dx,
          pt(0.18, 0.36).dy,
          pt(0.42, 0.22).dx,
          pt(0.42, 0.22).dy,
        );
        p.quadraticBezierTo(
          pt(0.36, 0.42).dx,
          pt(0.36, 0.42).dy,
          pt(0.50, 0.04).dx,
          pt(0.50, 0.04).dy,
        );
        p.close();
        return p;
      case 'water_drop':
        final p = Path();
        p.moveTo(pt(0.50, 0.04).dx, pt(0.50, 0.04).dy);
        p.cubicTo(
          pt(0.82, 0.44).dx,
          pt(0.82, 0.44).dy,
          pt(0.88, 0.92).dx,
          pt(0.88, 0.92).dy,
          pt(0.50, 0.95).dx,
          pt(0.50, 0.95).dy,
        );
        p.cubicTo(
          pt(0.12, 0.92).dx,
          pt(0.12, 0.92).dy,
          pt(0.18, 0.44).dx,
          pt(0.18, 0.44).dy,
          pt(0.50, 0.04).dx,
          pt(0.50, 0.04).dy,
        );
        p.close();
        return p;

      // --- ANIMALS ---
      case 'animal_butterfly':
        final lTop = Path()
          ..moveTo(pt(0.50, 0.44).dx, pt(0.50, 0.44).dy)
          ..cubicTo(pt(0.34, 0.04).dx, pt(0.34, 0.04).dy, pt(0.02, 0.12).dx, pt(0.02, 0.12).dy, pt(0.08, 0.46).dx, pt(0.08, 0.46).dy)
          ..cubicTo(pt(0.14, 0.62).dx, pt(0.14, 0.62).dy, pt(0.36, 0.56).dx, pt(0.36, 0.56).dy, pt(0.50, 0.52).dx, pt(0.50, 0.52).dy)
          ..close();
        final rTop = Path()
          ..moveTo(pt(0.50, 0.44).dx, pt(0.50, 0.44).dy)
          ..cubicTo(pt(0.66, 0.04).dx, pt(0.66, 0.04).dy, pt(0.98, 0.12).dx, pt(0.98, 0.12).dy, pt(0.92, 0.46).dx, pt(0.92, 0.46).dy)
          ..cubicTo(pt(0.86, 0.62).dx, pt(0.86, 0.62).dy, pt(0.64, 0.56).dx, pt(0.64, 0.56).dy, pt(0.50, 0.52).dx, pt(0.50, 0.52).dy)
          ..close();
        final lBot = Path()
          ..moveTo(pt(0.48, 0.54).dx, pt(0.48, 0.54).dy)
          ..cubicTo(pt(0.20, 0.54).dx, pt(0.20, 0.54).dy, pt(0.12, 0.90).dx, pt(0.12, 0.90).dy, pt(0.36, 0.90).dx, pt(0.36, 0.90).dy)
          ..cubicTo(pt(0.46, 0.88).dx, pt(0.46, 0.88).dy, pt(0.48, 0.72).dx, pt(0.48, 0.72).dy, pt(0.48, 0.54).dx, pt(0.48, 0.54).dy)
          ..close();
        final rBot = Path()
          ..moveTo(pt(0.52, 0.54).dx, pt(0.52, 0.54).dy)
          ..cubicTo(pt(0.80, 0.54).dx, pt(0.80, 0.54).dy, pt(0.88, 0.90).dx, pt(0.88, 0.90).dy, pt(0.64, 0.90).dx, pt(0.64, 0.90).dy)
          ..cubicTo(pt(0.54, 0.88).dx, pt(0.54, 0.88).dy, pt(0.52, 0.72).dx, pt(0.52, 0.72).dy, pt(0.52, 0.54).dx, pt(0.52, 0.54).dy)
          ..close();
        final body = Path()
          ..addRRect(RRect.fromRectAndRadius(box(0.46, 0.24, 0.54, 0.84), Radius.circular(w * 0.04)));
        var bf = Path.combine(PathOperation.union, lTop, rTop);
        bf = Path.combine(PathOperation.union, bf, lBot);
        bf = Path.combine(PathOperation.union, bf, rBot);
        return Path.combine(PathOperation.union, bf, body);
      case 'animal_paw':
        final p = Path()
          ..addOval(box(0.26, 0.48, 0.74, 0.92))
          ..addOval(box(0.08, 0.26, 0.28, 0.52))
          ..addOval(box(0.28, 0.10, 0.48, 0.38))
          ..addOval(box(0.52, 0.10, 0.72, 0.38))
          ..addOval(box(0.72, 0.26, 0.92, 0.52));
        return p;
      case 'animal_bird':
        final p = Path();
        p.moveTo(pt(0.05, 0.36).dx, pt(0.05, 0.36).dy);
        p.quadraticBezierTo(pt(0.30, 0.10).dx, pt(0.30, 0.10).dy, pt(0.50, 0.44).dx, pt(0.50, 0.44).dy);
        p.quadraticBezierTo(pt(0.68, 0.10).dx, pt(0.68, 0.10).dy, pt(0.95, 0.26).dx, pt(0.95, 0.26).dy);
        p.quadraticBezierTo(pt(0.72, 0.38).dx, pt(0.72, 0.38).dy, pt(0.64, 0.62).dx, pt(0.64, 0.62).dy);
        p.quadraticBezierTo(pt(0.72, 0.76).dx, pt(0.72, 0.76).dy, pt(0.84, 0.78).dx, pt(0.84, 0.78).dy);
        p.quadraticBezierTo(pt(0.60, 0.88).dx, pt(0.60, 0.88).dy, pt(0.44, 0.74).dx, pt(0.44, 0.74).dy);
        p.quadraticBezierTo(pt(0.26, 0.82).dx, pt(0.26, 0.82).dy, pt(0.10, 0.72).dx, pt(0.10, 0.72).dy);
        p.quadraticBezierTo(pt(0.32, 0.58).dx, pt(0.32, 0.58).dy, pt(0.36, 0.46).dx, pt(0.36, 0.46).dy);
        p.quadraticBezierTo(pt(0.20, 0.36).dx, pt(0.20, 0.36).dy, pt(0.05, 0.36).dx, pt(0.05, 0.36).dy);
        p.close();
        return p;
      case 'animal_fish':
        final body = Path();
        body.moveTo(pt(0.95, 0.50).dx, pt(0.95, 0.50).dy);
        body.cubicTo(pt(0.78, 0.14).dx, pt(0.78, 0.14).dy, pt(0.42, 0.18).dx, pt(0.42, 0.18).dy, pt(0.24, 0.50).dx, pt(0.24, 0.50).dy);
        body.cubicTo(pt(0.42, 0.82).dx, pt(0.42, 0.82).dy, pt(0.78, 0.86).dx, pt(0.78, 0.86).dy, pt(0.95, 0.50).dx, pt(0.95, 0.50).dy);
        body.close();
        final tail = poly([
          [0.28, 0.50],
          [0.05, 0.20],
          [0.12, 0.50],
          [0.05, 0.80],
        ]);
        final fin = poly([
          [0.48, 0.24],
          [0.62, 0.08],
          [0.66, 0.26],
        ]);
        var f = Path.combine(PathOperation.union, body, tail);
        return Path.combine(PathOperation.union, f, fin);
      case 'animal_cat':
        final head = Path()..addOval(box(0.14, 0.28, 0.86, 0.92));
        final earL = poly([
          [0.18, 0.50],
          [0.16, 0.08],
          [0.44, 0.34],
        ]);
        final earR = poly([
          [0.82, 0.50],
          [0.84, 0.08],
          [0.56, 0.34],
        ]);
        var c = Path.combine(PathOperation.union, head, earL);
        return Path.combine(PathOperation.union, c, earR);
      case 'animal_dolphin':
        final p = Path();
        p.moveTo(pt(0.10, 0.80).dx, pt(0.10, 0.80).dy);
        p.cubicTo(pt(0.16, 0.24).dx, pt(0.16, 0.24).dy, pt(0.62, 0.08).dx, pt(0.08, 0.08).dy, pt(0.88, 0.44).dx, pt(0.88, 0.44).dy);
        p.lineTo(pt(0.96, 0.52).dx, pt(0.96, 0.52).dy);
        p.quadraticBezierTo(pt(0.84, 0.56).dx, pt(0.84, 0.56).dy, pt(0.76, 0.54).dx, pt(0.76, 0.54).dy);
        p.cubicTo(pt(0.56, 0.44).dx, pt(0.56, 0.44).dy, pt(0.36, 0.54).dx, pt(0.36, 0.54).dy, pt(0.24, 0.78).dx, pt(0.24, 0.78).dy);
        p.lineTo(pt(0.30, 0.92).dx, pt(0.30, 0.92).dy);
        p.lineTo(pt(0.14, 0.86).dx, pt(0.14, 0.86).dy);
        p.lineTo(pt(0.04, 0.90).dx, pt(0.04, 0.90).dy);
        p.close();
        return p;

      // --- BADGES & SYMBOLS ---
      case 'star':
        final rOut = math.min(hw, hh);
        final rIn = rOut * 0.44;
        final star = Path();
        for (int i = 0; i < 10; i++) {
          final rad = (i.isEven ? rOut : rIn);
          final ang = -math.pi / 2 + (i * math.pi / 5);
          final o = Offset(math.cos(ang) * rad, math.sin(ang) * rad);
          if (i == 0) {
            star.moveTo(o.dx, o.dy);
          } else {
            star.lineTo(o.dx, o.dy);
          }
        }
        return star..close();
      case 'starburst':
        const pts = 24;
        final sb = Path();
        for (int i = 0; i < pts * 2; i++) {
          final mult = i.isEven ? 0.98 : 0.76;
          final ang = -math.pi / 2 + i * math.pi / pts;
          final o = Offset(math.cos(ang) * hw * mult, math.sin(ang) * hh * mult);
          if (i == 0) {
            sb.moveTo(o.dx, o.dy);
          } else {
            sb.lineTo(o.dx, o.dy);
          }
        }
        return sb..close();
      case 'heart':
        final p = Path();
        p.moveTo(pt(0.50, 0.92).dx, pt(0.50, 0.92).dy);
        p.cubicTo(pt(0.04, 0.62).dx, pt(0.04, 0.62).dy, pt(0.02, 0.14).dx, pt(0.02, 0.14).dy, pt(0.28, 0.10).dx, pt(0.28, 0.10).dy);
        p.cubicTo(pt(0.42, 0.08).dx, pt(0.42, 0.08).dy, pt(0.49, 0.22).dx, pt(0.49, 0.22).dy, pt(0.50, 0.30).dx, pt(0.50, 0.30).dy);
        p.cubicTo(pt(0.51, 0.22).dx, pt(0.51, 0.22).dy, pt(0.58, 0.08).dx, pt(0.58, 0.08).dy, pt(0.72, 0.10).dx, pt(0.72, 0.10).dy);
        p.cubicTo(pt(0.98, 0.14).dx, pt(0.98, 0.14).dy, pt(0.96, 0.62).dx, pt(0.96, 0.62).dy, pt(0.50, 0.92).dx, pt(0.50, 0.92).dy);
        p.close();
        return p;
      case 'crown':
        return poly([
          [0.08, 0.84],
          [0.04, 0.24],
          [0.30, 0.52],
          [0.50, 0.14],
          [0.70, 0.52],
          [0.96, 0.24],
          [0.92, 0.84],
        ]);
      case 'shield':
        final p = Path();
        p.moveTo(pt(0.50, 0.04).dx, pt(0.50, 0.04).dy);
        p.lineTo(pt(0.90, 0.18).dx, pt(0.90, 0.18).dy);
        p.cubicTo(pt(0.90, 0.58).dx, pt(0.90, 0.58).dy, pt(0.72, 0.82).dx, pt(0.72, 0.82).dy, pt(0.50, 0.96).dx, pt(0.50, 0.96).dy);
        p.cubicTo(pt(0.28, 0.82).dx, pt(0.28, 0.82).dy, pt(0.10, 0.58).dx, pt(0.10, 0.58).dy, pt(0.10, 0.18).dx, pt(0.10, 0.18).dy);
        p.close();
        return p;
      case 'speech_bubble':
        final bub = Path()
          ..addRRect(RRect.fromRectAndRadius(
            box(0.05, 0.08, 0.95, 0.74),
            Radius.circular(math.min(w, h) * 0.16),
          ));
        final tail = poly([
          [0.24, 0.68],
          [0.18, 0.94],
          [0.44, 0.70],
        ]);
        return Path.combine(PathOperation.union, bub, tail);
      case 'ribbon':
        return poly([
          [0.03, 0.28],
          [0.16, 0.28],
          [0.16, 0.18],
          [0.84, 0.18],
          [0.84, 0.28],
          [0.97, 0.28],
          [0.89, 0.52],
          [0.97, 0.76],
          [0.80, 0.76],
          [0.80, 0.68],
          [0.20, 0.68],
          [0.20, 0.76],
          [0.03, 0.76],
          [0.11, 0.52],
        ]);
      case 'lightning':
        return poly([
          [0.58, 0.04],
          [0.16, 0.54],
          [0.46, 0.54],
          [0.36, 0.96],
          [0.84, 0.42],
          [0.54, 0.42],
        ]);
      case 'checkmark':
        return poly([
          [0.10, 0.52],
          [0.22, 0.40],
          [0.40, 0.60],
          [0.78, 0.18],
          [0.90, 0.30],
          [0.40, 0.84],
        ]);
      default:
        return Path()
          ..addRRect(RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: w, height: h),
            Radius.circular(cornerRadius.clamp(0.0, math.min(hw, hh))),
          ));
    }
  }
}

/// Lightweight Vector Preview Widget for Custom Shape Cards & Flyout Menu!
class PsCustomShapeThumb extends StatelessWidget {
  final String shapeKind;
  final double size;
  final Color color;

  const PsCustomShapeThumb({
    super.key,
    required this.shapeKind,
    this.size = 24,
    this.color = const Color(0xFFE5E7EB),
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _PsCustomShapeThumbPainter(shapeKind: shapeKind, color: color),
    );
  }
}

class _PsCustomShapeThumbPainter extends CustomPainter {
  final String shapeKind;
  final Color color;

  const _PsCustomShapeThumbPainter({
    required this.shapeKind,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    final w = size.width * 0.84;
    final h = size.height * 0.84;
    if (shapeKind == 'line') {
      canvas.drawLine(
        Offset(-w / 2, h / 3),
        Offset(w / 2, -h / 3),
        Paint()
          ..color = color
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round,
      );
    } else if (shapeKind == 'arrow') {
      final p = Paint()
        ..color = color
        ..strokeWidth = 1.9
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(-w / 2, 0), Offset(w / 2 - 4, 0), p);
      final hp = Path()
        ..moveTo(w / 2, 0)
        ..lineTo(w / 2 - 6, -4.5)
        ..lineTo(w / 2 - 6, 4.5)
        ..close();
      canvas.drawPath(hp, Paint()..color = color);
    } else {
      final path = PsCustomShapesLibrary.buildShapePath(
        shapeKind,
        w,
        h,
        cornerRadius: size.width * 0.18,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PsCustomShapeThumbPainter old) =>
      old.shapeKind != shapeKind || old.color != color;
}

// =============================================================================
// 2. OFFLINE PIXEL TOOLS ENGINE FOR THE NEW PHOTOSHOP TOOLS:
//    - Paint Bucket Flood Fill (K)
//    - Blur / Sharpen Brush (R)
//    - Dodge (O) & Burn (Shift+O) Brushes
//    - Sponge Saturate / Desaturate Brush (Shift+S)
//    - Smudge Blend Brush (N)
// =============================================================================
class PsExtraPixelToolsEngine {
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

  static List<Offset> _sampleDabs(List<Offset> pts, double step) {
    if (pts.isEmpty) return const [];
    final out = <Offset>[pts.first];
    for (int i = 1; i < pts.length; i++) {
      final a = pts[i - 1];
      final b = pts[i];
      final dist = (b - a).distance;
      if (dist < 0.5) continue;
      final n = math.max(1, (dist / step).ceil());
      for (int k = 1; k <= n; k++) {
        out.add(Offset.lerp(a, b, k / n)!);
      }
    }
    return out;
  }

  /// 1. PAINT BUCKET FLOOD FILL (Contiguous BFS or Global Color Replace!)
  static Future<ui.Image> applyPaintBucket({
    required ui.Image sourceImage,
    required Offset imgPixelPoint,
    required Color fillColor,
    required int tolerance,
    required bool contiguous,
    double opacity = 1.0,
  }) async {
    final w = sourceImage.width;
    final h = sourceImage.height;
    final bd = await sourceImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return sourceImage;

    final out = Uint8List.fromList(
      bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes),
    );
    final sx = imgPixelPoint.dx.round().clamp(0, w - 1);
    final sy = imgPixelPoint.dy.round().clamp(0, h - 1);
    final seedOff = (sy * w + sx) * 4;
    final sr = out[seedOff];
    final sg = out[seedOff + 1];
    final sb = out[seedOff + 2];
    final sa = out[seedOff + 3];

    final fr = fillColor.red;
    final fg = fillColor.green;
    final fb = fillColor.blue;
    final fa = (fillColor.alpha * opacity.clamp(0.05, 1.0)).round().clamp(0, 255);
    final blendA = opacity.clamp(0.05, 1.0);

    final tol = tolerance.clamp(1, 200);
    final tolSq = tol * tol * 3;
    final total = w * h;

    bool matches(int idx) {
      final o = idx * 4;
      if ((out[o + 3] - sa).abs() > tol + 20) return false;
      final dr = out[o] - sr;
      final dg = out[o + 1] - sg;
      final db = out[o + 2] - sb;
      return (dr * dr + dg * dg + db * db) <= tolSq;
    }

    void paintPx(int idx) {
      final o = idx * 4;
      if (blendA >= 0.99) {
        out[o] = fr;
        out[o + 1] = fg;
        out[o + 2] = fb;
        out[o + 3] = fa;
      } else {
        out[o] = (out[o] * (1.0 - blendA) + fr * blendA).round();
        out[o + 1] = (out[o + 1] * (1.0 - blendA) + fg * blendA).round();
        out[o + 2] = (out[o + 2] * (1.0 - blendA) + fb * blendA).round();
        out[o + 3] = math.max(out[o + 3], fa);
      }
    }

    if (contiguous) {
      final visited = Uint8List(total);
      final queue = Int32List(total);
      int head = 0, tail = 0;
      final start = sy * w + sx;
      visited[start] = 1;
      queue[tail++] = start;
      while (head < tail) {
        final cur = queue[head++];
        paintPx(cur);
        final cx = cur % w;
        final cy = cur ~/ w;
        if (cx > 0) {
          final n = cur - 1;
          if (visited[n] == 0 && matches(n)) {
            visited[n] = 1;
            queue[tail++] = n;
          }
        }
        if (cx + 1 < w) {
          final n = cur + 1;
          if (visited[n] == 0 && matches(n)) {
            visited[n] = 1;
            queue[tail++] = n;
          }
        }
        if (cy > 0) {
          final n = cur - w;
          if (visited[n] == 0 && matches(n)) {
            visited[n] = 1;
            queue[tail++] = n;
          }
        }
        if (cy + 1 < h) {
          final n = cur + w;
          if (visited[n] == 0 && matches(n)) {
            visited[n] = 1;
            queue[tail++] = n;
          }
        }
      }
    } else {
      for (int i = 0; i < total; i++) {
        if (matches(i)) paintPx(i);
      }
    }
    return _rgbaToUiImage(out, w, h);
  }

  /// Builds a soft stroke weight map (0..1) inside the bounding box of [points]
  static ({int minX, int minY, int bw, int bh, Float32List weights})?
      _buildStrokeWeightMap(
    int w,
    int h,
    List<Offset> points,
    double radiusPx, {
    double hardness = 0.35,
  }) {
    final r = radiusPx.clamp(3.0, 360.0);
    final rInt = r.ceil();
    final dabs = _sampleDabs(points, math.max(2.0, r * 0.25));
    if (dabs.isEmpty) return null;

    int minX = w - 1, maxX = 0, minY = h - 1, maxY = 0;
    for (final pt in dabs) {
      minX = math.min(minX, math.max(0, (pt.dx - rInt).floor()));
      maxX = math.max(maxX, math.min(w - 1, (pt.dx + rInt).ceil()));
      minY = math.min(minY, math.max(0, (pt.dy - rInt).floor()));
      maxY = math.max(maxY, math.min(h - 1, (pt.dy + rInt).ceil()));
    }
    if (maxX <= minX || maxY <= minY) return null;

    final bw = maxX - minX + 1;
    final bh = maxY - minY + 1;
    final weights = Float32List(bw * bh);
    final hard = hardness.clamp(0.0, 0.98);

    for (final pt in dabs) {
      final x0 = math.max(minX, (pt.dx - rInt).floor());
      final x1 = math.min(maxX, (pt.dx + rInt).ceil());
      final y0 = math.max(minY, (pt.dy - rInt).floor());
      final y1 = math.min(maxY, (pt.dy + rInt).ceil());
      for (int y = y0; y <= y1; y++) {
        final dy = y - pt.dy;
        final rowOff = (y - minY) * bw;
        for (int x = x0; x <= x1; x++) {
          final dx = x - pt.dx;
          final dist = math.sqrt(dx * dx + dy * dy);
          if (dist > r) continue;
          final norm = dist / r;
          final wVal = norm <= hard
              ? 1.0
              : (1.0 - ((norm - hard) / math.max(0.01, 1.0 - hard)))
                  .clamp(0.0, 1.0);
          final smooth = wVal * wVal * (3.0 - 2.0 * wVal);
          final idx = rowOff + (x - minX);
          if (smooth > weights[idx]) weights[idx] = smooth;
        }
      }
    }
    return (minX: minX, minY: minY, bw: bw, bh: bh, weights: weights);
  }

  /// 2. LOCAL BLUR / SHARPEN BRUSH (R)
  static Future<ui.Image> applyBlurOrSharpenBrush({
    required ui.Image sourceImage,
    required List<Offset> points,
    required double radiusImgPx,
    required double strength, // 0.1..1.0
    required bool isSharpen,
  }) async {
    final w = sourceImage.width;
    final h = sourceImage.height;
    final bd = await sourceImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return sourceImage;

    final orig = Uint8List.fromList(
      bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes),
    );
    final out = Uint8List.fromList(orig);
    final map = _buildStrokeWeightMap(w, h, points, radiusImgPx);
    if (map == null) return sourceImage;

    final st = strength.clamp(0.08, 1.0);
    final kRad = isSharpen ? 1 : (2 + (st * 4).round()).clamp(2, 6);

    for (int ly = 0; ly < map.bh; ly++) {
      final y = map.minY + ly;
      final rowOff = ly * map.bw;
      for (int lx = 0; lx < map.bw; lx++) {
        final wt = map.weights[rowOff + lx];
        if (wt <= 0.005) continue;
        final x = map.minX + lx;

        int sumR = 0, sumG = 0, sumB = 0, cnt = 0;
        final ny0 = math.max(0, y - kRad);
        final ny1 = math.min(h - 1, y + kRad);
        final nx0 = math.max(0, x - kRad);
        final nx1 = math.min(w - 1, x + kRad);
        final step = kRad >= 4 ? 2 : 1;
        for (int ny = ny0; ny <= ny1; ny += step) {
          final rBase = ny * w;
          for (int nx = nx0; nx <= nx1; nx += step) {
            final o = (rBase + nx) * 4;
            sumR += orig[o];
            sumG += orig[o + 1];
            sumB += orig[o + 2];
            cnt++;
          }
        }
        if (cnt == 0) continue;
        final avgR = sumR / cnt;
        final avgG = sumG / cnt;
        final avgB = sumB / cnt;

        final dOff = (y * w + x) * 4;
        final eff = (wt * st).clamp(0.0, 1.0);
        if (isSharpen) {
          final amt = eff * 1.45;
          out[dOff] = (orig[dOff] + (orig[dOff] - avgR) * amt).round().clamp(0, 255);
          out[dOff + 1] = (orig[dOff + 1] + (orig[dOff + 1] - avgG) * amt).round().clamp(0, 255);
          out[dOff + 2] = (orig[dOff + 2] + (orig[dOff + 2] - avgB) * amt).round().clamp(0, 255);
        } else {
          out[dOff] = (orig[dOff] * (1.0 - eff) + avgR * eff).round().clamp(0, 255);
          out[dOff + 1] = (orig[dOff + 1] * (1.0 - eff) + avgG * eff).round().clamp(0, 255);
          out[dOff + 2] = (orig[dOff + 2] * (1.0 - eff) + avgB * eff).round().clamp(0, 255);
        }
      }
    }
    return _rgbaToUiImage(out, w, h);
  }

  /// 3. DODGE (Brighten) & BURN (Darken) BRUSHES (O / Shift+O)
  static Future<ui.Image> applyDodgeOrBurnBrush({
    required ui.Image sourceImage,
    required List<Offset> points,
    required double radiusImgPx,
    required double exposure, // 0.05..1.0
    required bool isBurn,
    String range = 'midtones', // 'shadows' | 'midtones' | 'highlights'
  }) async {
    final w = sourceImage.width;
    final h = sourceImage.height;
    final bd = await sourceImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return sourceImage;

    final out = Uint8List.fromList(
      bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes),
    );
    final map = _buildStrokeWeightMap(w, h, points, radiusImgPx, hardness: 0.2);
    if (map == null) return sourceImage;

    final exp = exposure.clamp(0.05, 1.0) * 0.55;
    for (int ly = 0; ly < map.bh; ly++) {
      final y = map.minY + ly;
      final rowOff = ly * map.bw;
      for (int lx = 0; lx < map.bw; lx++) {
        final wt = map.weights[rowOff + lx];
        if (wt <= 0.005) continue;
        final x = map.minX + lx;
        final o = (y * w + x) * 4;
        if (out[o + 3] == 0) continue;

        final r = out[o] / 255.0;
        final g = out[o + 1] / 255.0;
        final b = out[o + 2] / 255.0;
        final lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;

        double rangeW = 1.0;
        if (range == 'shadows') {
          rangeW = (1.0 - lum).clamp(0.15, 1.0);
        } else if (range == 'highlights') {
          rangeW = lum.clamp(0.15, 1.0);
        } else {
          rangeW = (1.0 - (lum - 0.5).abs() * 1.4).clamp(0.25, 1.0);
        }

        final amt = wt * exp * rangeW;
        if (isBurn) {
          final factor = (1.0 - amt).clamp(0.15, 1.0);
          out[o] = (out[o] * factor).round().clamp(0, 255);
          out[o + 1] = (out[o + 1] * factor).round().clamp(0, 255);
          out[o + 2] = (out[o + 2] * factor).round().clamp(0, 255);
        } else {
          final factor = 1.0 + amt * 1.25;
          out[o] = (out[o] * factor + amt * 36.0).round().clamp(0, 255);
          out[o + 1] = (out[o + 1] * factor + amt * 36.0).round().clamp(0, 255);
          out[o + 2] = (out[o + 2] * factor + amt * 36.0).round().clamp(0, 255);
        }
      }
    }
    return _rgbaToUiImage(out, w, h);
  }

  /// 4. SPONGE BRUSH (Shift+S: Saturate Color Pop OR Desaturate to B&W)
  static Future<ui.Image> applySpongeBrush({
    required ui.Image sourceImage,
    required List<Offset> points,
    required double radiusImgPx,
    required double strength, // 0.1..1.0
    required bool saturate, // true = Color Pop, false = Desaturate B&W
  }) async {
    final w = sourceImage.width;
    final h = sourceImage.height;
    final bd = await sourceImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return sourceImage;

    final out = Uint8List.fromList(
      bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes),
    );
    final map = _buildStrokeWeightMap(w, h, points, radiusImgPx, hardness: 0.25);
    if (map == null) return sourceImage;

    final st = strength.clamp(0.08, 1.0);
    for (int ly = 0; ly < map.bh; ly++) {
      final y = map.minY + ly;
      final rowOff = ly * map.bw;
      for (int lx = 0; lx < map.bw; lx++) {
        final wt = map.weights[rowOff + lx];
        if (wt <= 0.005) continue;
        final x = map.minX + lx;
        final o = (y * w + x) * 4;
        if (out[o + 3] == 0) continue;

        final r = out[o].toDouble();
        final g = out[o + 1].toDouble();
        final b = out[o + 2].toDouble();
        final lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        final eff = wt * st;
        final satMult = saturate ? (1.0 + eff * 1.1) : (1.0 - eff).clamp(0.0, 1.0);

        out[o] = (lum + (r - lum) * satMult).round().clamp(0, 255);
        out[o + 1] = (lum + (g - lum) * satMult).round().clamp(0, 255);
        out[o + 2] = (lum + (b - lum) * satMult).round().clamp(0, 255);
      }
    }
    return _rgbaToUiImage(out, w, h);
  }

  /// 5. SMUDGE BRUSH (N: Finger-paint color carry & smooth blending along stroke!)
  static Future<ui.Image> applySmudgeBrush({
    required ui.Image sourceImage,
    required List<Offset> points,
    required double radiusImgPx,
    required double strength, // 0.1..0.95
  }) async {
    final w = sourceImage.width;
    final h = sourceImage.height;
    final bd = await sourceImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return sourceImage;

    final out = Uint8List.fromList(
      bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes),
    );
    final r = radiusImgPx.clamp(4.0, 240.0);
    final rInt = r.ceil();
    final dabs = _sampleDabs(points, math.max(1.5, r * 0.16));
    if (dabs.length < 2) return sourceImage;

    final st = strength.clamp(0.10, 0.92);
    final diam = rInt * 2 + 1;
    final carry = Float32List(diam * diam * 3);
    bool hasCarry = false;

    for (final pt in dabs) {
      final cx = pt.dx.round();
      final cy = pt.dy.round();
      if (!hasCarry) {
        // Seed carry buffer at stroke start
        for (int dy = -rInt; dy <= rInt; dy++) {
          final sy = (cy + dy).clamp(0, h - 1);
          for (int dx = -rInt; dx <= rInt; dx++) {
            final sx = (cx + dx).clamp(0, w - 1);
            final o = (sy * w + sx) * 4;
            final ci = ((dy + rInt) * diam + (dx + rInt)) * 3;
            carry[ci] = out[o].toDouble();
            carry[ci + 1] = out[o + 1].toDouble();
            carry[ci + 2] = out[o + 2].toDouble();
          }
        }
        hasCarry = true;
        continue;
      }

      for (int dy = -rInt; dy <= rInt; dy++) {
        final py = cy + dy;
        if (py < 0 || py >= h) continue;
        for (int dx = -rInt; dx <= rInt; dx++) {
          final px = cx + dx;
          if (px < 0 || px >= w) continue;
          final dist = math.sqrt((dx * dx + dy * dy).toDouble());
          if (dist > r) continue;
          final fall = (1.0 - dist / r);
          final alpha = (fall * fall * st).clamp(0.0, 0.95);
          final o = (py * w + px) * 4;
          final ci = ((dy + rInt) * diam + (dx + rInt)) * 3;

          final nr = out[o] * (1.0 - alpha) + carry[ci] * alpha;
          final ng = out[o + 1] * (1.0 - alpha) + carry[ci + 1] * alpha;
          final nb = out[o + 2] * (1.0 - alpha) + carry[ci + 2] * alpha;

          out[o] = nr.round().clamp(0, 255);
          out[o + 1] = ng.round().clamp(0, 255);
          out[o + 2] = nb.round().clamp(0, 255);

          // Update carried pigment softly with canvas under finger
          carry[ci] = carry[ci] * st + nr * (1.0 - st);
          carry[ci + 1] = carry[ci + 1] * st + ng * (1.0 - st);
          carry[ci + 2] = carry[ci + 2] * st + nb * (1.0 - st);
        }
      }
    }
    return _rgbaToUiImage(out, w, h);
  }
}
