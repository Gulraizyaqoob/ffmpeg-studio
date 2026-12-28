import 'dart:ui';

class CanvasSnapResult {
  final Offset position;
  final List<double> verticalGuides;
  final List<double> horizontalGuides;
  final List<Offset> markers;

  const CanvasSnapResult({
    required this.position,
    required this.verticalGuides,
    required this.horizontalGuides,
    required this.markers,
  });
}

class CanvasSmartGuides {
  static const Color guideColor = Color(0xFFFF2D95);

  static CanvasSnapResult snap({
    required Offset targetCenter,
    required Size movingSize,
    required Size canvasSize,
    required double threshold,
    double safeMarginFraction = 0.05,
    Iterable<double> verticalGuides = const [],
    Iterable<double> horizontalGuides = const [],
    Iterable<Rect> otherLayerBounds = const [],
  }) {
    final marginX =
        canvasSize.width * safeMarginFraction.clamp(0.0, 0.45).toDouble();
    final marginY =
        canvasSize.height * safeMarginFraction.clamp(0.0, 0.45).toDouble();
    final xTargets = <double>[
      0,
      canvasSize.width / 2,
      canvasSize.width,
      marginX,
      canvasSize.width - marginX,
      ...verticalGuides,
    ];
    final yTargets = <double>[
      0,
      canvasSize.height / 2,
      canvasSize.height,
      marginY,
      canvasSize.height - marginY,
      ...horizontalGuides,
    ];
    for (final bounds in otherLayerBounds) {
      xTargets.addAll([bounds.left, bounds.center.dx, bounds.right]);
      yTargets.addAll([bounds.top, bounds.center.dy, bounds.bottom]);
    }

    final x = _snapAxis(
      center: targetCenter.dx,
      halfExtent: movingSize.width / 2,
      targets: xTargets,
      threshold: threshold,
    );
    final y = _snapAxis(
      center: targetCenter.dy,
      halfExtent: movingSize.height / 2,
      targets: yTargets,
      threshold: threshold,
    );
    final snapped = Offset(x.position, y.position);
    final markers = <Offset>[
      if (x.guide != null) Offset(x.guide!, snapped.dy),
      if (y.guide != null) Offset(snapped.dx, y.guide!),
    ];
    return CanvasSnapResult(
      position: snapped,
      verticalGuides: x.guide == null ? const [] : [x.guide!],
      horizontalGuides: y.guide == null ? const [] : [y.guide!],
      markers: markers,
    );
  }

  static ({double position, double? guide}) _snapAxis({
    required double center,
    required double halfExtent,
    required Iterable<double> targets,
    required double threshold,
  }) {
    var snapped = center;
    var bestDistance = threshold;
    double? hit;
    for (final target in targets) {
      for (final candidate in <({double position, double edge})>[
        (position: target, edge: center),
        (position: target + halfExtent, edge: center - halfExtent),
        (position: target - halfExtent, edge: center + halfExtent),
      ]) {
        final distance = (candidate.edge - target).abs();
        if (distance < bestDistance) {
          bestDistance = distance;
          snapped = candidate.position;
          hit = target;
        }
      }
    }
    return (position: snapped, guide: hit);
  }
}
