import 'package:flutter/material.dart';

import '../models/keyframe_easing.dart';
import 'properties_panel.dart';

class KeyframeGraphEditor extends StatelessWidget {
  final List<KeyframePoint> keyframes;
  final String globalEasing;
  final ValueChanged<List<KeyframePoint>> onChanged;

  const KeyframeGraphEditor({
    super.key,
    required this.keyframes,
    required this.globalEasing,
    required this.onChanged,
  });

  String get _selectedType =>
      keyframes.first.easingType == 'inherit'
          ? globalEasing
          : keyframes.first.easingType;

  void _setCurve({
    String? type,
    double? x1,
    double? y1,
    double? x2,
    double? y2,
  }) {
    onChanged([
      for (final keyframe in keyframes)
        keyframe.copyWith(
          easingType: type ?? keyframe.easingType,
          bezierX1: x1 ?? keyframe.bezierX1,
          bezierY1: y1 ?? keyframe.bezierY1,
          bezierX2: x2 ?? keyframe.bezierX2,
          bezierY2: y2 ?? keyframe.bezierY2,
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedType;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: const Color(0xFF0A1020),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: Colors.white.withAlpha(16)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Easing Graph · all keyframe segments',
              style: TextStyle(
                  color: Colors.white60,
                  fontSize: 9,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final preset in KeyframeEasing.presets)
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(_labelFor(preset),
                      style: const TextStyle(fontSize: 8.5)),
                  selected: selected == preset,
                  onSelected: (_) => _setCurve(type: preset),
                ),
            ],
          ),
          const SizedBox(height: 5),
          SizedBox(
            height: 112,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, constraints.maxHeight);
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (details) {
                    final point = Offset(
                      (details.localPosition.dx / size.width)
                          .clamp(0.0, 1.0)
                          .toDouble(),
                      (1.0 - details.localPosition.dy / size.height)
                          .clamp(0.0, 1.0)
                          .toDouble(),
                    );
                    final frame = keyframes.first;
                    final handle1 = Offset(frame.bezierX1, frame.bezierY1);
                    final handle2 = Offset(frame.bezierX2, frame.bezierY2);
                    if ((point - handle1).distance <= (point - handle2).distance) {
                      _setCurve(
                        type: 'custom_bezier',
                        x1: point.dx,
                        y1: point.dy,
                      );
                    } else {
                      _setCurve(
                        type: 'custom_bezier',
                        x2: point.dx,
                        y2: point.dy,
                      );
                    }
                  },
                  child: CustomPaint(
                    size: size,
                    painter: _KeyframeCurvePainter(
                      type: selected,
                      x1: keyframes.first.bezierX1,
                      y1: keyframes.first.bezierY1,
                      x2: keyframes.first.bezierX2,
                      y2: keyframes.first.bezierY2,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static String _labelFor(String type) {
    switch (type) {
      case 'ease_in':
        return 'Ease In';
      case 'ease_out':
        return 'Ease Out';
      case 'ease_in_out':
        return 'In-Out';
      case 'bounce':
        return 'Bounce';
      case 'custom_bezier':
        return 'Custom';
      default:
        return 'Linear';
    }
  }
}

class _KeyframeCurvePainter extends CustomPainter {
  final String type;
  final double x1;
  final double y1;
  final double x2;
  final double y2;

  const _KeyframeCurvePainter({
    required this.type,
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 10.0;
    final rect = Rect.fromLTWH(
        inset, inset, size.width - inset * 2, size.height - inset * 2);
    final axis = Paint()
      ..color = Colors.white.withAlpha(40)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(rect.left, rect.bottom),
        Offset(rect.right, rect.bottom), axis);
    canvas.drawLine(
        Offset(rect.left, rect.bottom), Offset(rect.left, rect.top), axis);

    Offset map(double x, double y) =>
        Offset(rect.left + x * rect.width, rect.bottom - y * rect.height);
    final curve = Path()..moveTo(rect.left, rect.bottom);
    for (int i = 1; i <= 48; i++) {
      final x = i / 48.0;
      final y = KeyframeEasing.evaluate(
        x,
        type: type,
        x1: x1,
        y1: y1,
        x2: x2,
        y2: y2,
      );
      curve.lineTo(rect.left + x * rect.width, rect.bottom - y * rect.height);
    }
    canvas.drawPath(
      curve,
      Paint()
        ..color = const Color(0xFF22D3EE)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final c1 = map(x1, y1);
    final c2 = map(x2, y2);
    canvas.drawLine(map(0, 0), c1, axis);
    canvas.drawLine(map(1, 1), c2, axis);
    final handlePaint = Paint()..color = const Color(0xFFFBBF24);
    canvas.drawCircle(c1, 4, handlePaint);
    canvas.drawCircle(c2, 4, handlePaint);
  }

  @override
  bool shouldRepaint(covariant _KeyframeCurvePainter oldDelegate) =>
      type != oldDelegate.type ||
      x1 != oldDelegate.x1 ||
      y1 != oldDelegate.y1 ||
      x2 != oldDelegate.x2 ||
      y2 != oldDelegate.y2;
}
