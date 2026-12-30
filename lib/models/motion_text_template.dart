import 'package:flutter/material.dart';

import 'text_motion_presets.dart' show TextMotionPreset;

class MotionTextTemplate {
  final String id;
  final String name;
  final String category;
  final String layout;
  final String motion;
  final String text;
  final String subtitle;
  final String badge;
  final String primaryColor;
  final String accentColor;
  final String backgroundColor;
  final double backgroundOpacity;
  final bool hasBackground;
  final bool hasStroke;
  final bool hasShadow;
  final bool isBold;
  final bool isItalic;
  final bool isRtl;
  final int fontSize;
  final String fontFamily;
  final double x;
  final double y;
  final String align;
  final double letterSpacing;
  final double cornerRadius;
  final double scale;
  final double opacity;
  final double introDuration;
  final double outroDuration;
  final String easing;
  final bool isCounter;
  final double counterStart;
  final double counterEnd;
  final String counterPrefix;
  final String counterSuffix;

  const MotionTextTemplate({
    required this.id,
    required this.name,
    required this.category,
    required this.layout,
    required this.motion,
    required this.text,
    this.subtitle = '',
    this.badge = '',
    this.primaryColor = '#FFFFFF',
    this.accentColor = '#06B6D4',
    this.backgroundColor = '#101827',
    this.backgroundOpacity = 0.88,
    this.hasBackground = true,
    this.hasStroke = false,
    this.hasShadow = true,
    this.isBold = true,
    this.isItalic = false,
    this.isRtl = false,
    this.fontSize = 56,
    this.fontFamily = 'Segoe UI',
    this.x = 0.5,
    this.y = 0.5,
    this.align = 'center',
    this.letterSpacing = 0,
    this.cornerRadius = 10,
    this.scale = 1,
    this.opacity = 1,
    this.introDuration = 0.65,
    this.outroDuration = 0.45,
    this.easing = 'ease_out',
    this.isCounter = false,
    this.counterStart = 0,
    this.counterEnd = 100,
    this.counterPrefix = '',
    this.counterSuffix = '',
  });

  MotionTextTemplate copyWith({
    String? id,
    String? name,
    String? category,
    String? layout,
    String? motion,
    String? text,
    String? subtitle,
    String? badge,
    String? primaryColor,
    String? accentColor,
    String? backgroundColor,
    double? backgroundOpacity,
    bool? hasBackground,
    bool? hasStroke,
    bool? hasShadow,
    bool? isBold,
    bool? isItalic,
    bool? isRtl,
    int? fontSize,
    String? fontFamily,
    double? x,
    double? y,
    String? align,
    double? letterSpacing,
    double? cornerRadius,
    double? scale,
    double? opacity,
    double? introDuration,
    double? outroDuration,
    String? easing,
    bool? isCounter,
    double? counterStart,
    double? counterEnd,
    String? counterPrefix,
    String? counterSuffix,
  }) =>
      MotionTextTemplate(
        id: id ?? this.id,
        name: name ?? this.name,
        category: category ?? this.category,
        layout: layout ?? this.layout,
        motion: motion ?? this.motion,
        text: text ?? this.text,
        subtitle: subtitle ?? this.subtitle,
        badge: badge ?? this.badge,
        primaryColor: primaryColor ?? this.primaryColor,
        accentColor: accentColor ?? this.accentColor,
        backgroundColor: backgroundColor ?? this.backgroundColor,
        backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
        hasBackground: hasBackground ?? this.hasBackground,
        hasStroke: hasStroke ?? this.hasStroke,
        hasShadow: hasShadow ?? this.hasShadow,
        isBold: isBold ?? this.isBold,
        isItalic: isItalic ?? this.isItalic,
        isRtl: isRtl ?? this.isRtl,
        fontSize: fontSize ?? this.fontSize,
        fontFamily: fontFamily ?? this.fontFamily,
        x: x ?? this.x,
        y: y ?? this.y,
        align: align ?? this.align,
        letterSpacing: letterSpacing ?? this.letterSpacing,
        cornerRadius: cornerRadius ?? this.cornerRadius,
        scale: scale ?? this.scale,
        opacity: opacity ?? this.opacity,
        introDuration: introDuration ?? this.introDuration,
        outroDuration: outroDuration ?? this.outroDuration,
        easing: easing ?? this.easing,
        isCounter: isCounter ?? this.isCounter,
        counterStart: counterStart ?? this.counterStart,
        counterEnd: counterEnd ?? this.counterEnd,
        counterPrefix: counterPrefix ?? this.counterPrefix,
        counterSuffix: counterSuffix ?? this.counterSuffix,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'layout': layout,
        'motion': motion,
        'text': text,
        'subtitle': subtitle,
        'badge': badge,
        'primaryColor': primaryColor,
        'accentColor': accentColor,
        'backgroundColor': backgroundColor,
        'backgroundOpacity': backgroundOpacity,
        'hasBackground': hasBackground,
        'hasStroke': hasStroke,
        'hasShadow': hasShadow,
        'isBold': isBold,
        'isItalic': isItalic,
        'isRtl': isRtl,
        'fontSize': fontSize,
        'fontFamily': fontFamily,
        'x': x,
        'y': y,
        'align': align,
        'letterSpacing': letterSpacing,
        'cornerRadius': cornerRadius,
        'scale': scale,
        'opacity': opacity,
        'introDuration': introDuration,
        'outroDuration': outroDuration,
        'easing': easing,
        'isCounter': isCounter,
        'counterStart': counterStart,
        'counterEnd': counterEnd,
        'counterPrefix': counterPrefix,
        'counterSuffix': counterSuffix,
      };

  factory MotionTextTemplate.fromJson(Map<String, dynamic> json) =>
      MotionTextTemplate(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? 'Custom Template').toString(),
        category: (json['category'] ?? 'custom').toString(),
        layout: (json['layout'] ?? 'kinetic').toString(),
        motion: (json['motion'] ?? 'pop').toString(),
        text: (json['text'] ?? 'Your Title').toString(),
        subtitle: (json['subtitle'] ?? '').toString(),
        badge: (json['badge'] ?? '').toString(),
        primaryColor: (json['primaryColor'] ?? '#FFFFFF').toString(),
        accentColor: (json['accentColor'] ?? '#06B6D4').toString(),
        backgroundColor: (json['backgroundColor'] ?? '#101827').toString(),
        backgroundOpacity: _number(json['backgroundOpacity'], 0.88)
            .clamp(0.0, 1.0)
            .toDouble(),
        hasBackground: json['hasBackground'] != false,
        hasStroke: json['hasStroke'] == true,
        hasShadow: json['hasShadow'] != false,
        isBold: json['isBold'] != false,
        isItalic: json['isItalic'] == true,
        isRtl: json['isRtl'] == true,
        fontSize: _number(json['fontSize'], 56).round().clamp(8, 256).toInt(),
        fontFamily: (json['fontFamily'] ?? 'Segoe UI').toString(),
        x: _number(json['x'], 0.5).clamp(-0.5, 1.5).toDouble(),
        y: _number(json['y'], 0.5).clamp(-0.5, 1.5).toDouble(),
        align: (json['align'] ?? 'center').toString(),
        letterSpacing: _number(json['letterSpacing'], 0).clamp(-4, 24).toDouble(),
        cornerRadius: _number(json['cornerRadius'], 10).clamp(0, 80).toDouble(),
        scale: _number(json['scale'], 1).clamp(0.2, 5).toDouble(),
        opacity: _number(json['opacity'], 1).clamp(0, 1).toDouble(),
        introDuration:
            _number(json['introDuration'], 0.65).clamp(0.1, 4).toDouble(),
        outroDuration:
            _number(json['outroDuration'], 0.45).clamp(0.1, 4).toDouble(),
        easing: (json['easing'] ?? 'ease_out').toString(),
        isCounter: json['isCounter'] == true,
        counterStart: _number(json['counterStart'], 0),
        counterEnd: _number(json['counterEnd'], 100),
        counterPrefix: (json['counterPrefix'] ?? '').toString(),
        counterSuffix: (json['counterSuffix'] ?? '').toString(),
      );

  TextMotionPreset toTextMotionPreset() => TextMotionPreset(
        id: id,
        name: name,
        category: _legacyCategory(category),
        layout: layout,
        motion: motion,
        sampleTitle: text,
        sampleSubtitle: subtitle,
        sampleBadge: badge,
        textColor: primaryColor,
        accentColor: accentColor,
        accentColor2: accentColor,
        bgColor: backgroundColor,
        bgOpacity: backgroundOpacity,
        hasBg: hasBackground,
        hasStroke: hasStroke,
        hasShadow: hasShadow,
        isBold: isBold,
        isItalic: isItalic,
        isRtl: isRtl,
        fontSize: fontSize,
        xPos: x,
        yPos: y,
        align: align,
        cornerRadius: cornerRadius,
        letterSpacing: letterSpacing,
        isContinuous: const {
          'float',
          'glitch',
          'neon_pulse',
          'heartbeat',
          'shimmer',
          'shake',
        }.contains(motion),
      );

  static String _legacyCategory(String category) {
    switch (category) {
      case 'titles_openers':
        return 'intro';
      case 'viral_hooks':
      case 'neon_kinetic':
        return 'kinetic';
      case 'broadcast_lower_thirds':
        return 'lower_third';
      case 'documentary_history':
      case 'stats_numbers':
        return 'chapter';
      case 'social_badges':
        return 'promo';
      case 'quotes_editorial':
        return 'reveal';
      default:
        return category;
    }
  }

  Color get primaryFlutterColor => _parseColor(primaryColor, Colors.white);

  static Color _parseColor(String hex, Color fallback) {
    final clean = hex.replaceFirst('#', '');
    if (clean.length != 6) return fallback;
    final value = int.tryParse(clean, radix: 16);
    return value == null ? fallback : Color(0xFF000000 | value);
  }

  static double _number(Object? value, double fallback) =>
      value is num ? value.toDouble() : double.tryParse('$value') ?? fallback;
}
