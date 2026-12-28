import 'dart:math' as math;

class KeyframeEasing {
  KeyframeEasing._();

  static const List<String> presets = [
    'linear',
    'ease_in',
    'ease_out',
    'ease_in_out',
    'bounce',
    'custom_bezier',
  ];

  static double evaluate(
    double progress, {
    required String type,
    double x1 = 0.25,
    double y1 = 0.1,
    double x2 = 0.25,
    double y2 = 1.0,
  }) {
    final x = progress.clamp(0.0, 1.0).toDouble();
    switch (type) {
      case 'ease_in':
        return x * x * x;
      case 'ease_out':
        final inverse = 1.0 - x;
        return 1.0 - inverse * inverse * inverse;
      case 'ease_in_out':
        return x * x * (3.0 - 2.0 * x);
      case 'bounce':
        final decay = math.pow(1.0 - x, 2).toDouble();
        return (1.0 - (math.cos(x * 3.5 * math.pi).abs() * decay))
            .clamp(0.0, 1.0)
            .toDouble();
      case 'custom_bezier':
        return _cubicBezierYForX(x, x1, y1, x2, y2);
      case 'linear':
      default:
        return x;
    }
  }

  static String ffmpegProgressExpression(
    String progress, {
    required String type,
    double x1 = 0.25,
    double y1 = 0.1,
    double x2 = 0.25,
    double y2 = 1.0,
  }) {
    switch (type) {
      case 'ease_in':
        return 'pow($progress,3)';
      case 'ease_out':
        return '(1-pow(1-$progress,3))';
      case 'ease_in_out':
        return '(3*pow($progress,2)-2*pow($progress,3))';
      case 'bounce':
        return '(1-abs(cos($progress*10.9955742876))*pow(1-$progress,2))';
      case 'custom_bezier':
        return _sampledBezierExpression(progress, x1, y1, x2, y2);
      case 'linear':
      default:
        return progress;
    }
  }

  static double _cubic(double t, double a, double b) {
    final inverse = 1.0 - t;
    return 3.0 * inverse * inverse * t * a +
        3.0 * inverse * t * t * b +
        t * t * t;
  }

  static double _cubicBezierYForX(
    double x,
    double x1,
    double y1,
    double x2,
    double y2,
  ) {
    var low = 0.0;
    var high = 1.0;
    for (int i = 0; i < 24; i++) {
      final mid = (low + high) * 0.5;
      if (_cubic(mid, x1, x2) < x) {
        low = mid;
      } else {
        high = mid;
      }
    }
    return _cubic((low + high) * 0.5, y1, y2)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  static String _sampledBezierExpression(
    String progress,
    double x1,
    double y1,
    double x2,
    double y2,
  ) {
    const samples = 8;
    final points = <(double x, double y)>[
      for (int i = 0; i <= samples; i++)
        (
          i / samples,
          _cubicBezierYForX(i / samples, x1, y1, x2, y2),
        ),
    ];
    var expression = points.last.$2.toStringAsFixed(5);
    for (int i = samples - 1; i >= 0; i--) {
      final a = points[i];
      final b = points[i + 1];
      final x0 = a.$1.toStringAsFixed(3);
      final dx = (b.$1 - a.$1).toStringAsFixed(3);
      final y0 = a.$2.toStringAsFixed(5);
      final dy = (b.$2 - a.$2).toStringAsFixed(5);
      expression =
          'if(lte($progress,${b.$1.toStringAsFixed(3)}),'
          '($y0+$dy*(($progress-$x0)/$dx)),$expression)';
    }
    return 'if(lte($progress,0),0,if(gte($progress,1),1,$expression))';
  }
}
