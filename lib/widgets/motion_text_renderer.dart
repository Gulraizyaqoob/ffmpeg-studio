import 'package:flutter/material.dart';

import '../models/editor_models.dart';
import '../models/motion_text_template.dart';
import '../services/text_motion_engine.dart';

class MotionTextRenderer extends StatelessWidget {
  final MotionTextTemplate template;
  final double localSec;
  final double durationSec;

  const MotionTextRenderer({
    super.key,
    required this.template,
    required this.localSec,
    required this.durationSec,
  });

  static MotionTextSpec createSpec(MotionTextTemplate template) {
    final style = LayerStyle(
      textAnimId: template.id,
      motionTemplateId: template.id,
      motionLayout: template.layout,
      motionPrimitive: template.motion,
      motionFontFamily: template.fontFamily,
      motionEasing: template.easing,
      motionCounterEnabled: template.isCounter,
      motionCounterStart: template.counterStart,
      motionCounterEnd: template.counterEnd,
      motionCounterPrefix: template.counterPrefix,
      motionCounterSuffix: template.counterSuffix,
      textSubtitle: template.subtitle,
      textBadge: template.badge,
      accentColor: template.accentColor,
      accentColor2: template.accentColor,
      bgColor: template.backgroundColor,
      hasBackground: template.hasBackground,
      bgCornerRadius: template.cornerRadius,
      hasStroke: template.hasStroke,
      hasShadow: template.hasShadow,
      isItalic: template.isItalic,
      isRtl: template.isRtl,
      scale: template.scale,
      opacity: template.opacity,
      animInSec: template.introDuration,
      animOutSec: template.outroDuration,
    );
    return MotionTextSpec(
      text: template.text,
      xPos: template.x,
      yPos: template.y,
      fontSize: template.fontSize,
      colorHex: template.primaryColor,
      align: template.align,
      letterSpacing: template.letterSpacing,
      lineSpacing: template.isRtl ? 1.45 : 1.2,
      bgOpacity: template.backgroundOpacity,
      isBold: template.isBold,
      fontFamily: template.fontFamily,
      style: style,
      isCounter: template.isCounter,
      counterStart: template.counterStart,
      counterEnd: template.counterEnd,
      counterPrefix: template.counterPrefix,
      counterSuffix: template.counterSuffix,
    );
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: MotionTextPainter(
          spec: createSpec(template),
          localSec: localSec,
          durationSec: durationSec,
        ),
      );
}
