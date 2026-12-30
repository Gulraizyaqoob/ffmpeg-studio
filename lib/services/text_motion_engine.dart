import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../data/motion_text_presets.dart' as motion_data;
import '../models/editor_models.dart';
import '../models/keyframe_easing.dart';
import '../models/text_motion_presets.dart';
import '../widgets/color_picker_dialog.dart';

/// Pure-Flutter Render Data for a Motion Text / News Ticker Layer
/// Decoupled from TimelineLayer so both Preview Player and FFmpegService export use it cleanly!
class MotionTextSpec {
  final String text;
  final double xPos;
  final double yPos;
  final int fontSize;
  final String colorHex;
  final String align; // 'left' | 'center' | 'right'
  final double letterSpacing;
  final double lineSpacing;
  final double bgOpacity;
  final bool isBold;
  final String? fontFamily;
  final String? fontPath;
  final LayerStyle style;
  final bool isCounter;
  final double counterStart;
  final double counterEnd;
  final String counterPrefix;
  final String counterSuffix;

  const MotionTextSpec({
    required this.text,
    required this.xPos,
    required this.yPos,
    required this.fontSize,
    required this.colorHex,
    required this.align,
    required this.letterSpacing,
    required this.lineSpacing,
    required this.bgOpacity,
    required this.isBold,
    required this.style,
    this.fontFamily,
    this.fontPath,
    this.isCounter = false,
    this.counterStart = 0.0,
    this.counterEnd = 100.0,
    this.counterPrefix = '',
    this.counterSuffix = '',
  });

  MotionTextSpec withText(String value) => MotionTextSpec(
        text: value,
        xPos: xPos,
        yPos: yPos,
        fontSize: fontSize,
        colorHex: colorHex,
        align: align,
        letterSpacing: letterSpacing,
        lineSpacing: lineSpacing,
        bgOpacity: bgOpacity,
        isBold: isBold,
        style: style,
        fontFamily: fontFamily,
        fontPath: fontPath,
        isCounter: isCounter,
        counterStart: counterStart,
        counterEnd: counterEnd,
        counterPrefix: counterPrefix,
        counterSuffix: counterSuffix,
      );
}

/// Prepared FFmpeg export assets for a Scrolling News Ticker Strip (پٹی)
/// Uses 3 static transparent PNGs + native FFmpeg overlay scroll math (60fps, instant even for 2-hour videos!)
class TickerExportAssets {
  final String barPngPath;
  final String stripPngPath;
  final String? badgePngPath;
  final int barY;
  final int barHeight;
  final int cycleWidthPx;
  final double speedPxPerSec;
  final bool scrollRightToLeft;
  final int badgeX;
  final double startSec;
  final double endSec;

  const TickerExportAssets({
    required this.barPngPath,
    required this.stripPngPath,
    this.badgePngPath,
    required this.barY,
    required this.barHeight,
    required this.cycleWidthPx,
    required this.speedPxPerSec,
    required this.scrollRightToLeft,
    required this.badgeX,
    required this.startSec,
    required this.endSec,
  });
}

/// Prepared FFmpeg export asset for an Animated Motion Text Layer (Smart Frame Concat)
class MotionTextConcatAsset {
  final String concatFilePath;
  final double startSec;
  final double endSec;
  final int offsetX;
  final int offsetY;

  const MotionTextConcatAsset({
    required this.concatFilePath,
    required this.startSec,
    required this.endSec,
    this.offsetX = 0,
    this.offsetY = 0,
  });
}

/// Unified 60fps Preview & Pixel-Identical FFmpeg Export Motion Text Engine
/// Powers all 276+ Text Animation Presets, Lower Thirds, Chapters, Intros, Outros,
/// Kinetic Typography, Glitch/Neon FX, AND Urdu/English Scrolling News Tickers (پٹی)!
class TextMotionRenderer {
  static final RegExp _rtlRx =
      RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF\u0590-\u05FF]');

  static bool hasRtlChars(String s) => _rtlRx.hasMatch(s);

  /// Resolves scrolling direction for a News Ticker (پٹی):
  /// - 'rtl' -> Right-to-Left (text moves ←)
  /// - 'ltr' -> Left-to-Right (text moves →)
  /// - 'auto' -> Urdu/Arabic text moves Right-to-Left (←); English moves Left-to-Right (→)
  static bool resolveTickerScrollRightToLeft(String text, LayerStyle style) {
    final dir = style.tickerDirection.trim().toLowerCase();
    if (dir == 'rtl') return true;
    if (dir == 'ltr') return false;
    return style.isRtl || hasRtlChars(text);
  }

  static double _easeOutCubic(double t) {
    final c = t.clamp(0.0, 1.0);
    return 1.0 - math.pow(1.0 - c, 3).toDouble();
  }

  static double _easeOutBack(double t) {
    final c = t.clamp(0.0, 1.0);
    const c1 = 1.70158;
    const c3 = c1 + 1.0;
    return 1.0 + c3 * math.pow(c - 1.0, 3).toDouble() + c1 * math.pow(c - 1.0, 2).toDouble();
  }

  static double _easeOutElastic(double t) {
    final c = t.clamp(0.0, 1.0);
    if (c == 0.0 || c == 1.0) return c;
    const c4 = (2.0 * math.pi) / 3.0;
    return math.pow(2.0, -10.0 * c).toDouble() * math.sin((c * 10.0 - 0.75) * c4) + 1.0;
  }

  static TextPainter _makeTextPainter({
    required String text,
    required double fontSize,
    required Color color,
    required bool isBold,
    required bool isItalic,
    required bool isUnderline,
    required bool isRtl,
    required TextAlign align,
    required double letterSpacing,
    required double lineHeight,
    String? fontFamily,
    List<Shadow>? shadows,
    Paint? foregroundPaint,
    double maxWidth = double.infinity,
    int? maxLines,
  }) {
    final effectiveRtl = isRtl || hasRtlChars(text);
    final style = TextStyle(
      fontSize: fontSize.clamp(6.0, 480.0),
      fontWeight: isBold ? FontWeight.w800 : FontWeight.w500,
      fontStyle: isItalic ? FontStyle.italic : FontStyle.normal,
      decoration: isUnderline ? TextDecoration.underline : TextDecoration.none,
      letterSpacing: effectiveRtl ? 0.0 : letterSpacing,
      height: effectiveRtl ? math.max(lineHeight, 1.45) : lineHeight,
      fontFamily: fontFamily,
      fontFamilyFallback: effectiveRtl
          ? const [
              'Jameel Noori Nastaleeq',
              'Noto Nastaliq Urdu',
              'Tahoma',
              'Nirmala UI',
              'Segoe UI',
              'Arial',
            ]
          : const ['Segoe UI', 'Arial', 'Tahoma', 'Nirmala UI'],
      color: foregroundPaint == null ? color : null,
      foreground: foregroundPaint,
      shadows: shadows,
    );
    return TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: align,
      textDirection: effectiveRtl ? TextDirection.rtl : TextDirection.ltr,
      maxLines: maxLines,
    )..layout(maxWidth: maxWidth);
  }

  static void _paintStyledText(
    Canvas canvas,
    Offset offset, {
    required String text,
    required double fontSize,
    required Color fillColor,
    required bool isBold,
    required bool isItalic,
    required bool isUnderline,
    required bool isRtl,
    required TextAlign align,
    required double letterSpacing,
    required double lineHeight,
    required bool hasStroke,
    required Color strokeColor,
    required double strokeWidth,
    String? fontFamily,
    List<Shadow>? shadows,
    double maxWidth = double.infinity,
    int? maxLines,
  }) {
    if (text.isEmpty) return;
    if (hasStroke && strokeWidth >= 0.4) {
      final strokePainter = _makeTextPainter(
        text: text,
        fontSize: fontSize,
        color: strokeColor,
        isBold: isBold,
        isItalic: isItalic,
        isUnderline: isUnderline,
        isRtl: isRtl,
        align: align,
        letterSpacing: letterSpacing,
        lineHeight: lineHeight,
        fontFamily: fontFamily,
        foregroundPaint: Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 2.0
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = strokeColor,
        maxWidth: maxWidth,
        maxLines: maxLines,
      );
      strokePainter.paint(canvas, offset);
    }
    final fillPainter = _makeTextPainter(
      text: text,
      fontSize: fontSize,
      color: fillColor,
      isBold: isBold,
      isItalic: isItalic,
      isUnderline: isUnderline,
      isRtl: isRtl,
      align: align,
      letterSpacing: letterSpacing,
      lineHeight: lineHeight,
      fontFamily: fontFamily,
      shadows: shadows,
      maxWidth: maxWidth,
      maxLines: maxLines,
    );
    fillPainter.paint(canvas, offset);
  }

  /// Paints a complete Motion Text Preset OR Scrolling News Ticker Strip onto [canvas] of [size].
  /// [localSec] is time elapsed since layer.startSec; [durationSec] is total layer duration.
  static void paint({
    required Canvas canvas,
    required Size size,
    required MotionTextSpec spec,
    required double localSec,
    required double durationSec,
    bool skipExit = false,
  }) {
    final style = spec.style;
    var resolvedSpec = spec;
    if (spec.isCounter) {
      final eased = KeyframeEasing.evaluate(
        durationSec <= 0 ? 1.0 : localSec / durationSec,
        type: style.motionEasing,
      );
      final value =
          spec.counterStart + (spec.counterEnd - spec.counterStart) * eased;
      final displayValue = value.roundToDouble() == value
          ? value.round().toString()
          : value.toStringAsFixed(1);
      resolvedSpec = spec.withText(
        '${spec.counterPrefix}$displayValue${spec.counterSuffix}',
      );
    }
    final preset = _presetFor(resolvedSpec);
    final isTicker = style.tickerEnabled || (preset?.isTicker ?? false);

    if (isTicker) {
      _paintNewsTicker(
        canvas: canvas,
        size: size,
        spec: resolvedSpec,
        preset: preset,
        localSec: localSec,
        durationSec: durationSec,
        skipExit: skipExit,
      );
      return;
    }

    _paintMotionTitle(
      canvas: canvas,
      size: size,
      spec: resolvedSpec,
      preset: preset,
      localSec: localSec,
      durationSec: durationSec,
      skipExit: skipExit,
    );
  }

  static TextMotionPreset? _presetFor(MotionTextSpec spec) {
    final style = spec.style;
    final legacy = TextMotionLibrary.byId(style.textAnimId);
    if (legacy != null) return legacy;
    final templateId = style.motionTemplateId;
    final builtIn = motion_data.motionTextPresetsById[templateId];
    if (builtIn != null) return builtIn.toTextMotionPreset();
    if (templateId.isEmpty) return null;
    return TextMotionPreset(
      id: templateId,
      name: templateId,
      category: 'custom',
      layout: style.motionLayout.isEmpty ? 'kinetic' : style.motionLayout,
      motion: style.motionPrimitive.isEmpty ? 'pop' : style.motionPrimitive,
      sampleTitle: spec.text,
      sampleSubtitle: style.textSubtitle,
      sampleBadge: style.textBadge,
      textColor: spec.colorHex,
      accentColor: style.accentColor,
      accentColor2: style.accentColor2,
      bgColor: style.bgColor,
      bgOpacity: spec.bgOpacity,
      hasBg: style.hasBackground,
      hasStroke: style.hasStroke,
      strokeColor: style.strokeColor,
      strokeWidth: style.strokeWidth,
      hasShadow: style.hasShadow,
      isBold: spec.isBold,
      isItalic: style.isItalic,
      isRtl: style.isRtl,
      fontSize: spec.fontSize,
      xPos: spec.xPos,
      yPos: spec.yPos,
      align: spec.align,
      cornerRadius: style.bgCornerRadius,
      letterSpacing: spec.letterSpacing,
    );
  }

  // ===========================================================================
  // A. SCROLLING NEWS TICKER STRIP (پٹی) — Urdu RTL & English LTR
  // ===========================================================================
  static void _paintNewsTicker({
    required Canvas canvas,
    required Size size,
    required MotionTextSpec spec,
    required TextMotionPreset? preset,
    required double localSec,
    required double durationSec,
    required bool skipExit,
  }) {
    final style = spec.style;
    final unit = (size.height / 1080.0).clamp(0.14, 4.0);
    final barH = (style.tickerHeight * unit).clamp(24.0, size.height * 0.35);

    double barTop;
    if (style.tickerPosition == 'top') {
      barTop = 0.0;
    } else if (style.tickerPosition == 'custom') {
      barTop = ((spec.yPos * size.height) - barH / 2.0)
          .clamp(0.0, math.max(0.0, size.height - barH));
    } else {
      barTop = (size.height - barH).clamp(0.0, size.height);
    }

    // Smooth subtle slide-in & fade-out for the strip itself
    final inDur = 0.35;
    final outDur = skipExit ? 0.0 : 0.30;
    final rem = (durationSec - localSec).clamp(0.0, 99999.0);
    final enterP = _easeOutCubic((localSec / inDur).clamp(0.0, 1.0));
    final exitP = (outDur > 0.01 && rem < outDur)
        ? (rem / outDur).clamp(0.0, 1.0)
        : 1.0;
    final masterAlpha = (style.opacity * enterP * exitP).clamp(0.0, 1.0);
    if (masterAlpha <= 0.01) return;

    final slideY = (1.0 - enterP) * (style.tickerPosition == 'top' ? -barH : barH);
    final bgCol = ColorUtils.parseColor(style.bgColor, fallback: const Color(0xFF0F172A))
        .withOpacity((spec.bgOpacity.clamp(0.25, 1.0) * masterAlpha).clamp(0.0, 1.0));
    final ac1 = ColorUtils.parseColor(style.accentColor, fallback: const Color(0xFFDC2626))
        .withOpacity(masterAlpha);
    final ac2 = ColorUtils.parseColor(style.accentColor2, fallback: const Color(0xFFFACC15))
        .withOpacity(masterAlpha);
    final txtCol = ColorUtils.parseColor(spec.colorHex, fallback: Colors.white)
        .withOpacity(masterAlpha);
    final strokeCol = ColorUtils.parseColor(style.strokeColor, fallback: Colors.black)
        .withOpacity(masterAlpha);

    canvas.save();
    canvas.translate(0, slideY);

    final barRect = Rect.fromLTWH(0, barTop, size.width, barH);
    // 1. Strip Background
    canvas.drawRect(barRect, Paint()..color = bgCol);

    // Subtle sheen gradient overlay on ticker strip
    canvas.drawRect(
      barRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withOpacity(0.10 * masterAlpha),
            Colors.transparent,
            Colors.black.withOpacity(0.22 * masterAlpha),
          ],
        ).createShader(barRect),
    );

    // Top & Bottom Accent Border Lines
    final borderH = (4.0 * unit).clamp(1.5, 8.0);
    canvas.drawRect(
      Rect.fromLTWH(0, barTop, size.width, borderH),
      Paint()
        ..shader = LinearGradient(colors: [ac1, ac2, ac1]).createShader(barRect),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, barTop + barH - (2.0 * unit).clamp(1.0, 4.0), size.width,
          (2.0 * unit).clamp(1.0, 4.0)),
      Paint()..color = ac1.withOpacity(0.55 * masterAlpha),
    );

    // 2. Measure scrolling text + separator
    final scrollRtl = resolveTickerScrollRightToLeft(spec.text, style);
    final isRtlText = style.isRtl || hasRtlChars(spec.text);
    final rawText = spec.text.replaceAll('\n', '   •   ').trim();
    final sep = style.tickerSeparator.isEmpty ? '   ✦   ' : style.tickerSeparator;
    final unitString = '${rawText.isEmpty ? "BREAKING NEWS" : rawText}$sep';
    final fSize = (spec.fontSize * unit * style.scale.clamp(0.4, 2.5))
        .clamp(11.0, barH * 0.72);

    final measureTp = _makeTextPainter(
      text: unitString,
      fontSize: fSize,
      color: txtCol,
      isBold: spec.isBold,
      isItalic: style.isItalic,
      isUnderline: style.isUnderline,
      isRtl: isRtlText,
      align: TextAlign.left,
      letterSpacing: spec.letterSpacing * unit * 0.5,
      lineHeight: 1.15,
      fontFamily: spec.fontFamily,
      maxLines: 1,
    );
    final cycleW = math.max(measureTp.width, 160.0 * unit);
    final speedPx = (style.tickerSpeed * style.animSpeed * unit).clamp(15.0, 2000.0);
    final shift = (localSec * speedPx) % cycleW;
    // Urdu / RTL moves Right->Left (decreasing X); English / LTR moves Left->Right (increasing X)
    final double startX = scrollRtl ? -shift : (shift - cycleW);
    final copies = (size.width / cycleW).ceil() + 2;
    final textY = barTop + (barH - measureTp.height) * 0.5;

    final List<Shadow>? shadows = style.hasShadow
        ? [
            Shadow(
              color: ColorUtils.parseColor(style.shadowColor, fallback: Colors.black)
                  .withOpacity((style.shadowOpacity * masterAlpha).clamp(0.0, 1.0)),
              blurRadius: style.shadowBlur * unit,
              offset: Offset(style.shadowOffsetX * unit, style.shadowOffsetY * unit),
            ),
          ]
        : null;

    // 3. Draw scrolling text clipped strictly to ticker bar
    canvas.save();
    canvas.clipRect(barRect);
    for (int i = 0; i < copies; i++) {
      final dx = startX + i * cycleW;
      if (dx > size.width + 20 || dx + cycleW < -20) continue;
      _paintStyledText(
        canvas,
        Offset(dx, textY),
        text: unitString,
        fontSize: fSize,
        fillColor: txtCol,
        isBold: spec.isBold,
        isItalic: style.isItalic,
        isUnderline: style.isUnderline,
        isRtl: isRtlText,
        align: TextAlign.left,
        letterSpacing: spec.letterSpacing * unit * 0.5,
        lineHeight: 1.15,
        hasStroke: style.hasStroke,
        strokeColor: strokeCol,
        strokeWidth: style.strokeWidth * unit * 0.65,
        fontFamily: spec.fontFamily,
        shadows: shadows,
        maxLines: 1,
      );
    }
    canvas.restore();

    // 4. Optional Fixed Broadcast Badge (Right Edge for RTL, Left Edge for LTR)
    final badgeText = style.textBadge.trim();
    if (badgeText.isNotEmpty) {
      final badgeRtl = hasRtlChars(badgeText) || isRtlText;
      final badgeFs = (fSize * 0.86).clamp(10.0, barH * 0.58);
      final badgeTp = _makeTextPainter(
        text: badgeText,
        fontSize: badgeFs,
        color: Colors.white.withOpacity(masterAlpha),
        isBold: true,
        isItalic: false,
        isUnderline: false,
        isRtl: badgeRtl,
        align: TextAlign.center,
        letterSpacing: badgeRtl ? 0.0 : 1.2 * unit,
        lineHeight: 1.1,
        fontFamily: spec.fontFamily,
        maxLines: 1,
      );
      final padH = (26.0 * unit).clamp(10.0, 54.0);
      final badgeW = (badgeTp.width + padH * 2).clamp(60.0 * unit, size.width * 0.36);
      final badgeLeft = scrollRtl ? (size.width - badgeW) : 0.0;
      final badgeRect = Rect.fromLTWH(badgeLeft, barTop, badgeW, barH);

      // Badge shadow separating it cleanly from scrolling text
      canvas.drawRect(
        Rect.fromLTWH(
          scrollRtl ? badgeLeft - 14 * unit : badgeW,
          barTop,
          14 * unit,
          barH,
        ),
        Paint()
          ..shader = LinearGradient(
            begin: scrollRtl ? Alignment.centerRight : Alignment.centerLeft,
            end: scrollRtl ? Alignment.centerLeft : Alignment.centerRight,
            colors: [
              Colors.black.withOpacity(0.55 * masterAlpha),
              Colors.transparent,
            ],
          ).createShader(
            Rect.fromLTWH(
              scrollRtl ? badgeLeft - 14 * unit : badgeW,
              barTop,
              14 * unit,
              barH,
            ),
          ),
      );

      // Badge gradient fill
      canvas.drawRect(
        badgeRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [ac1, Color.lerp(ac1, ac2, 0.45) ?? ac2],
          ).createShader(badgeRect),
      );

      // Pulsing live dot inside badge if it's LIVE / تازہ ترین / BREAKING
      final pulse = 0.55 + 0.45 * math.sin(localSec * 6.5);
      final dotR = (4.5 * unit).clamp(2.0, 9.0);
      final dotX = scrollRtl ? (badgeLeft + 14 * unit) : (badgeLeft + badgeW - 14 * unit);
      canvas.drawCircle(
        Offset(dotX, barTop + barH * 0.5),
        dotR,
        Paint()..color = Colors.white.withOpacity((pulse * masterAlpha).clamp(0.0, 1.0)),
      );

      final badgeTextColor =
          ac1.computeLuminance() > 0.62 ? const Color(0xFF09090B) : Colors.white;
      _paintStyledText(
        canvas,
        Offset(
          badgeLeft + (badgeW - badgeTp.width) * 0.5,
          barTop + (barH - badgeTp.height) * 0.5,
        ),
        text: badgeText,
        fontSize: badgeFs,
        fillColor: badgeTextColor.withOpacity(masterAlpha),
        isBold: true,
        isItalic: false,
        isUnderline: false,
        isRtl: badgeRtl,
        align: TextAlign.center,
        letterSpacing: badgeRtl ? 0.0 : 1.2 * unit,
        lineHeight: 1.1,
        hasStroke: false,
        strokeColor: Colors.black,
        strokeWidth: 0,
        fontFamily: spec.fontFamily,
        maxLines: 1,
      );
    }

    canvas.restore();
  }

  // ===========================================================================
  // B. ALL 252+ ANIMATED MOTION TITLES, LOWER THIRDS, CHAPTERS, INTROS, OUTROS, FX
  // ===========================================================================
  static void _paintMotionTitle({
    required Canvas canvas,
    required Size size,
    required MotionTextSpec spec,
    required TextMotionPreset? preset,
    required double localSec,
    required double durationSec,
    required bool skipExit,
  }) {
    final style = spec.style;
    final layout = preset?.layout ?? 'kinetic';
    final motion = preset?.motion ?? 'pop';
    final unit = (size.height / 1080.0).clamp(0.14, 4.0);
    final spd = style.animSpeed.clamp(0.35, 3.0);

    final inDur = (style.animInSec / spd).clamp(0.18, 2.2);
    final outDur = skipExit ? 0.0 : (style.animOutSec / spd).clamp(0.15, 1.5);
    final rem = (durationSec - localSec).clamp(0.0, 99999.0);

    final double pIn = KeyframeEasing.evaluate(
      localSec / inDur,
      type: style.motionEasing,
    );
    final double pOut = outDur > 0.01 && rem < outDur
        ? KeyframeEasing.evaluate(rem / outDur, type: style.motionEasing)
        : 1.0;

    // Motion transform state
    double dx = 0.0;
    double dy = 0.0;
    double scaleX = 1.0;
    double scaleY = 1.0;
    double rotRad = 0.0;
    double skewX = 0.0;
    double opacity = 1.0;
    double extraLetterSpacing = 0.0;
    double clipFracLeft = 0.0;
    double clipFracRight = 1.0;
    double clipFracTop = 0.0;
    double clipFracBottom = 1.0;
    double glowBoost = 0.0;
    bool rgbGlitchActive = false;
    double glitchShift = 0.0;
    double markerFrac = 0.0;
    double shimmerPos = -1.0;

    String visibleTitle = spec.text;
    final isRtlText = style.isRtl || hasRtlChars(spec.text);

    switch (motion) {
      case 'pop':
        final s = _easeOutBack(pIn);
        scaleX = scaleY = (0.35 + 0.65 * s).clamp(0.05, 1.8);
        opacity = (pIn / 0.35).clamp(0.0, 1.0);
        break;
      case 'elastic':
        final s = _easeOutElastic(pIn);
        scaleX = scaleY = (0.25 + 0.75 * s).clamp(0.05, 1.8);
        opacity = (pIn / 0.25).clamp(0.0, 1.0);
        break;
      case 'rubber_band':
        final e = _easeOutElastic(pIn);
        scaleX = 1.0 + (1.0 - e) * 0.42;
        scaleY = 1.0 - (1.0 - e) * 0.34;
        opacity = (pIn / 0.28).clamp(0.0, 1.0);
        break;
      case 'drop_slam':
        final e = _easeOutCubic(pIn);
        scaleX = scaleY = 2.1 - 1.1 * e;
        opacity = (pIn / 0.22).clamp(0.0, 1.0);
        if (pIn > 0.65 && pIn < 1.0) {
          final decay = 1.0 - ((pIn - 0.65) / 0.35);
          dx = math.sin(localSec * 65.0) * 14.0 * unit * decay;
          dy = math.cos(localSec * 55.0) * 8.0 * unit * decay;
        }
        break;
      case 'zoom_in':
        final e = _easeOutCubic(pIn);
        scaleX = scaleY = 0.68 + 0.32 * e;
        opacity = (pIn / 0.55).clamp(0.0, 1.0);
        break;
      case 'zoom_out':
        final e = _easeOutCubic(pIn);
        scaleX = scaleY = 1.48 - 0.48 * e;
        opacity = (pIn / 0.35).clamp(0.0, 1.0);
        break;
      case 'slide_left':
        final e = _easeOutCubic(pIn);
        dx = -(180.0 * unit) * (1.0 - e);
        opacity = (pIn / 0.45).clamp(0.0, 1.0);
        break;
      case 'slide_right':
        final e = _easeOutCubic(pIn);
        dx = (180.0 * unit) * (1.0 - e);
        opacity = (pIn / 0.45).clamp(0.0, 1.0);
        break;
      case 'slide_up':
        final e = _easeOutCubic(pIn);
        dy = (110.0 * unit) * (1.0 - e);
        opacity = (pIn / 0.45).clamp(0.0, 1.0);
        break;
      case 'slide_down':
        final e = _easeOutCubic(pIn);
        dy = -(110.0 * unit) * (1.0 - e);
        opacity = (pIn / 0.45).clamp(0.0, 1.0);
        break;
      case 'whip_left':
        final e = _easeOutBack(pIn);
        dx = -(size.width * 0.48) * (1.0 - e).clamp(-0.15, 1.0);
        skewX = -0.28 * (1.0 - pIn);
        opacity = (pIn / 0.25).clamp(0.0, 1.0);
        break;
      case 'whip_right':
        final e = _easeOutBack(pIn);
        dx = (size.width * 0.48) * (1.0 - e).clamp(-0.15, 1.0);
        skewX = 0.28 * (1.0 - pIn);
        opacity = (pIn / 0.25).clamp(0.0, 1.0);
        break;
      case 'skew_slide':
        final e = _easeOutCubic(pIn);
        dx = -(240.0 * unit) * (1.0 - e);
        skewX = -0.35 * (1.0 - e);
        opacity = (pIn / 0.30).clamp(0.0, 1.0);
        break;
      case 'wipe_left':
        final e = _easeOutCubic(pIn);
        clipFracRight = e;
        break;
      case 'wipe_right':
        final e = _easeOutCubic(pIn);
        clipFracLeft = 1.0 - e;
        break;
      case 'mask_up':
        final e = _easeOutCubic(pIn);
        clipFracTop = 0.0;
        clipFracBottom = 1.0;
        dy = (90.0 * unit) * (1.0 - e);
        opacity = (pIn / 0.40).clamp(0.0, 1.0);
        break;
      case 'mask_down':
        final e = _easeOutCubic(pIn);
        dy = -(90.0 * unit) * (1.0 - e);
        opacity = (pIn / 0.40).clamp(0.0, 1.0);
        break;
      case 'curtain_open':
        final e = _easeOutCubic(pIn);
        clipFracLeft = 0.5 - 0.5 * e;
        clipFracRight = 0.5 + 0.5 * e;
        break;
      case 'flip_x':
        final e = _easeOutBack(pIn);
        scaleY = (0.04 + 0.96 * e).clamp(0.04, 1.3);
        opacity = (pIn / 0.30).clamp(0.0, 1.0);
        break;
      case 'flip_y':
        final e = _easeOutBack(pIn);
        scaleX = (0.04 + 0.96 * e).clamp(0.04, 1.3);
        opacity = (pIn / 0.30).clamp(0.0, 1.0);
        break;
      case 'tilt_swing':
        final e = _easeOutElastic(pIn);
        rotRad = (-14.0 * (1.0 - e)) * math.pi / 180.0;
        scaleX = scaleY = (0.65 + 0.35 * e).clamp(0.1, 1.4);
        opacity = (pIn / 0.30).clamp(0.0, 1.0);
        break;
      case 'spin_in':
        final e = _easeOutBack(pIn);
        rotRad = (-220.0 * (1.0 - pIn)) * math.pi / 180.0;
        scaleX = scaleY = (0.15 + 0.85 * e).clamp(0.05, 1.4);
        opacity = (pIn / 0.30).clamp(0.0, 1.0);
        break;
      case 'blur_focus':
        final e = _easeOutCubic(pIn);
        scaleX = scaleY = 1.12 - 0.12 * e;
        opacity = e;
        glowBoost = (1.0 - e) * 14.0;
        break;
      case 'spread':
        final e = _easeOutCubic(pIn);
        extraLetterSpacing = isRtlText ? 0.0 : (18.0 * unit * (1.0 - e));
        opacity = (pIn / 0.65).clamp(0.0, 1.0);
        break;
      case 'typewriter':
        final typeDur = math.min(
          math.max(0.55, durationSec * 0.65),
          math.max(0.45, visibleTitle.length * 0.055 / spd),
        );
        final frac = (localSec / typeDur).clamp(0.0, 1.0);
        if (isRtlText) {
          final words = visibleTitle
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty)
              .toList();
          if (words.isNotEmpty) {
            final cnt = (frac * words.length).ceil().clamp(1, words.length);
            visibleTitle = words.sublist(0, cnt).join(' ');
          }
        } else {
          final runes = visibleTitle.runes.toList();
          final cnt = (frac * runes.length).ceil().clamp(0, runes.length);
          final cursor = ((localSec * 3.0).floor().isEven && frac < 1.0) ? '|' : '';
          visibleTitle = '${String.fromCharCodes(runes.take(cnt))}$cursor';
        }
        break;
      case 'word_reveal':
        final words = visibleTitle
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .toList();
        if (words.isNotEmpty) {
          final revDur = math.min(
            math.max(0.65, durationSec * 0.62),
            math.max(0.55, words.length * 0.24 / spd),
          );
          final frac = (localSec / revDur).clamp(0.0, 1.0);
          final cnt = (frac * words.length).ceil().clamp(1, words.length);
          visibleTitle = words.sublist(0, cnt).join(' ');
        }
        break;
      case 'decode':
        if (!isRtlText && visibleTitle.isNotEmpty) {
          const glyphs = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789#@%&*';
          final decDur = (1.35 / spd).clamp(0.45, math.max(0.6, durationSec * 0.6));
          final frac = (localSec / decDur).clamp(0.0, 1.0);
          final locked = (frac * visibleTitle.length).floor();
          final sb = StringBuffer();
          final tick = (localSec * 22.0).floor();
          for (int i = 0; i < visibleTitle.length; i++) {
            final ch = visibleTitle[i];
            if (i < locked || ch == ' ' || ch == '\n') {
              sb.write(ch);
            } else {
              sb.write(glyphs[(i * 7 + tick * 13) % glyphs.length]);
            }
          }
          visibleTitle = sb.toString();
        }
        break;
      case 'glitch':
        final e = _easeOutCubic(pIn);
        opacity = (pIn / 0.22).clamp(0.0, 1.0);
        final phase = (localSec * spd * 1.4) % 2.0;
        final burst = pIn < 0.7 || (phase > 1.45 && phase < 1.78);
        if (burst) {
          rgbGlitchActive = true;
          final step = (localSec * 28.0).floor();
          glitchShift = (step.isEven ? 7.0 : -7.0) * unit;
          dx = (step % 3 == 0 ? 5.0 : -4.0) * unit;
          dy = (step % 2 == 0 ? -2.0 : 2.0) * unit;
          opacity *= (step % 5 == 0 ? 0.72 : 1.0);
        } else {
          scaleX = scaleY = 0.98 + 0.02 * e;
        }
        break;
      case 'neon_pulse':
        final e = _easeOutCubic(pIn);
        scaleX = scaleY = 0.92 + 0.08 * e;
        opacity = e;
        glowBoost = 12.0 + 14.0 * (0.5 + 0.5 * math.sin(localSec * 4.5 * spd));
        break;
      case 'shake':
        opacity = (pIn / 0.15).clamp(0.0, 1.0);
        final decay = (1.0 - (localSec / (0.65 / spd)).clamp(0.0, 1.0));
        if (decay > 0.01) {
          dx = math.sin(localSec * 65.0) * 18.0 * unit * decay;
          dy = math.cos(localSec * 52.0) * 8.0 * unit * decay;
          rotRad = (math.sin(localSec * 60.0) * 4.5 * decay) * math.pi / 180.0;
          scaleX = scaleY = 1.0 + 0.16 * decay;
        }
        break;
      case 'float':
        opacity = _easeOutCubic(pIn);
        dy = math.sin(localSec * 2.4 * spd) * 12.0 * unit;
        rotRad = (math.sin(localSec * 1.6 * spd) * 1.4) * math.pi / 180.0;
        break;
      case 'heartbeat':
        opacity = _easeOutCubic(pIn);
        final beat = math.pow(math.sin(localSec * 4.2 * spd).abs(), 4).toDouble();
        scaleX = scaleY = 1.0 + 0.09 * beat;
        break;
      case 'marker_swipe':
        final e = _easeOutCubic(pIn);
        markerFrac = e;
        opacity = (pIn / 0.45).clamp(0.0, 1.0);
        break;
      case 'shimmer':
        opacity = _easeOutCubic(pIn);
        shimmerPos = ((localSec * 0.65 * spd) % 1.4) - 0.2;
        glowBoost = 8.0;
        break;
    }

    // Apply clean exit fade + slight scale/slide out
    final exitEase = _easeOutCubic(pOut);
    opacity = (opacity * exitEase * style.opacity).clamp(0.0, 1.0);
    if (opacity <= 0.008) return;
    if (pOut < 1.0) {
      dy += (1.0 - exitEase) * 16.0 * unit;
    }

    // Colors & typography
    final txtCol = ColorUtils.parseColor(spec.colorHex, fallback: Colors.white);
    final ac1 = ColorUtils.parseColor(style.accentColor, fallback: const Color(0xFF06B6D4));
    final ac2 = ColorUtils.parseColor(style.accentColor2, fallback: const Color(0xFF8B5CF6));
    final bgCol = ColorUtils.parseColor(style.bgColor, fallback: const Color(0xFF0B1120));
    final strokeCol = ColorUtils.parseColor(style.strokeColor, fallback: Colors.black);

    final baseFs = (spec.fontSize * 0.96 * unit).clamp(12.0, 260.0);
    final subText = style.textSubtitle.trim();
    final badgeText = style.textBadge.trim();
    final subFs = (baseFs * 0.52).clamp(10.0, 110.0);
    final badgeFs = (baseFs * 0.40).clamp(9.0, 72.0);
    final maxTextW = size.width * 0.84;

    final textAlign = spec.align == 'left'
        ? TextAlign.left
        : (spec.align == 'right' ? TextAlign.right : TextAlign.center);

    final titleTp = _makeTextPainter(
      text: visibleTitle.isEmpty ? ' ' : visibleTitle,
      fontSize: baseFs,
      color: txtCol,
      isBold: spec.isBold,
      isItalic: style.isItalic,
      isUnderline: style.isUnderline,
      isRtl: isRtlText,
      align: textAlign,
      letterSpacing: (spec.letterSpacing * 0.6 * unit) + extraLetterSpacing,
      lineHeight: spec.lineSpacing,
      fontFamily: spec.fontFamily,
      maxWidth: maxTextW,
    );

    final TextPainter? subTp = subText.isNotEmpty
        ? _makeTextPainter(
            text: subText,
            fontSize: subFs,
            color: txtCol.withOpacity(0.84),
            isBold: false,
            isItalic: style.isItalic,
            isUnderline: false,
            isRtl: isRtlText || hasRtlChars(subText),
            align: textAlign,
            letterSpacing: (isRtlText || hasRtlChars(subText)) ? 0.0 : 1.0 * unit,
            lineHeight: 1.35,
            fontFamily: spec.fontFamily,
            maxWidth: maxTextW,
          )
        : null;

    final TextPainter? badgeTp = badgeText.isNotEmpty
        ? _makeTextPainter(
            text: badgeText,
            fontSize: badgeFs,
            color: Colors.white,
            isBold: true,
            isItalic: false,
            isUnderline: false,
            isRtl: hasRtlChars(badgeText),
            align: TextAlign.center,
            letterSpacing: hasRtlChars(badgeText) ? 0.0 : 1.6 * unit,
            lineHeight: 1.1,
            fontFamily: spec.fontFamily,
            maxLines: 1,
          )
        : null;

    final padH = (26.0 * unit).clamp(8.0, 80.0);
    final padV = (16.0 * unit).clamp(6.0, 60.0);
    final gap = (8.0 * unit).clamp(3.0, 24.0);
    final badgeH = badgeTp != null ? (badgeTp.height + 10.0 * unit) : 0.0;
    final badgeW = badgeTp != null ? (badgeTp.width + 24.0 * unit) : 0.0;

    final contentW = math.max(
      math.max(titleTp.width, subTp?.width ?? 0.0),
      badgeW,
    );
    final accentBarW = (layout.startsWith('lower_third') || layout == 'name_tag')
        ? (10.0 * unit).clamp(4.0, 22.0)
        : 0.0;

    final boxW = contentW + padH * 2 + (accentBarW > 0 ? accentBarW + 18.0 * unit : 0.0);
    final boxH = (badgeTp != null && layout != 'chapter_big_num' ? badgeH + gap : 0.0) +
        titleTp.height +
        (subTp != null ? gap + subTp.height : 0.0) +
        padV * 2 +
        (layout == 'chapter' || layout == 'lower_third_line' ? 14.0 * unit : 0.0);

    final cx = spec.xPos * size.width + (style.anchorX * (size.width / 640.0));
    final cy = spec.yPos * size.height + (style.anchorY * (size.height / 360.0));

    canvas.save();
    canvas.translate(cx + dx, cy + dy);
    if ((style.rotation.abs() > 0.05) || rotRad.abs() > 0.0005) {
      canvas.rotate((style.rotation * math.pi / 180.0) + rotRad);
    }
    if (skewX.abs() > 0.001) {
      canvas.skew(skewX, 0.0);
    }
    final effScaleX = (style.scale * scaleX).clamp(0.05, 8.0);
    final effScaleY = (style.scale * scaleY).clamp(0.05, 8.0);
    canvas.scale(effScaleX, effScaleY);

    final localRect = Rect.fromCenter(center: Offset.zero, width: boxW, height: boxH);

    // Optional Wipe / Curtain / Mask Clip
    if (clipFracLeft > 0.001 ||
        clipFracRight < 0.999 ||
        clipFracTop > 0.001 ||
        clipFracBottom < 0.999) {
      final padClip = 28.0 * unit;
      final cRect = Rect.fromLTRB(
        localRect.left - padClip + (localRect.width + padClip * 2) * clipFracLeft,
        localRect.top - padClip + (localRect.height + padClip * 2) * clipFracTop,
        localRect.left - padClip + (localRect.width + padClip * 2) * clipFracRight,
        localRect.top - padClip + (localRect.height + padClip * 2) * clipFracBottom,
      );
      canvas.clipRect(cRect);
    }

    final rad = (style.bgCornerRadius * unit * 1.4).clamp(0.0, boxH * 0.48);
    final rrect = RRect.fromRectAndRadius(localRect, Radius.circular(rad));

    // -------------------------------------------------------------------------
    // 1. LAYOUT DECORATIONS (Cards, Lower Third Bars, Neon Frames, Big Numbers)
    // -------------------------------------------------------------------------
    if (layout == 'chapter_big_num' && badgeText.isNotEmpty) {
      final bigTp = _makeTextPainter(
        text: badgeText,
        fontSize: (baseFs * 2.55).clamp(42.0, 360.0),
        color: ac1.withOpacity(0.20 * opacity),
        isBold: true,
        isItalic: false,
        isUnderline: false,
        isRtl: false,
        align: TextAlign.center,
        letterSpacing: 0,
        lineHeight: 1.0,
        fontFamily: spec.fontFamily,
      );
      bigTp.paint(
        canvas,
        Offset(-bigTp.width * 0.5, -bigTp.height * 0.52),
      );
    }

    final showCardBg = style.hasBackground &&
        spec.bgOpacity > 0.04 &&
        layout != 'cinema' &&
        layout != 'lower_third_line';

    if (showCardBg) {
      // Soft drop shadow behind card
      canvas.drawRRect(
        rrect.shift(Offset(0, 8.0 * unit)),
        Paint()
          ..color = Colors.black.withOpacity(0.42 * opacity)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 14.0 * unit),
      );

      final cardAlpha = (spec.bgOpacity * opacity).clamp(0.0, 1.0);
      if (layout == 'lower_third_glass') {
        canvas.drawRRect(
          rrect,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                bgCol.withOpacity((cardAlpha * 0.92).clamp(0.0, 1.0)),
                Color.lerp(bgCol, ac1, 0.14)!.withOpacity((cardAlpha * 0.80).clamp(0.0, 1.0)),
              ],
            ).createShader(localRect),
        );
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (2.0 * unit).clamp(1.0, 4.0)
            ..color = Colors.white.withOpacity(0.24 * opacity),
        );
      } else if (layout == 'neon_box') {
        canvas.drawRRect(rrect, Paint()..color = bgCol.withOpacity(cardAlpha));
        final neonGlow = (14.0 + glowBoost) * unit;
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (4.5 * unit).clamp(1.5, 9.0)
            ..color = ac1.withOpacity(0.75 * opacity)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, neonGlow),
        );
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (2.6 * unit).clamp(1.2, 5.5)
            ..shader = LinearGradient(colors: [ac1, ac2]).createShader(localRect),
        );
      } else if (layout == 'framed') {
        canvas.drawRRect(rrect, Paint()..color = bgCol.withOpacity(cardAlpha));
        canvas.drawRRect(
          rrect.deflate(4.0 * unit),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (2.8 * unit).clamp(1.2, 5.5)
            ..shader = LinearGradient(colors: [ac1, ac2, ac1]).createShader(localRect),
        );
      } else if (layout == 'lower_third_split') {
        canvas.drawRRect(rrect, Paint()..color = bgCol.withOpacity(cardAlpha));
        final stripeH = (6.0 * unit).clamp(2.5, 12.0);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(localRect.left, localRect.bottom - stripeH, localRect.width, stripeH),
            bottomLeft: Radius.circular(rad),
            bottomRight: Radius.circular(rad),
          ),
          Paint()
            ..shader = LinearGradient(colors: [ac1, ac2]).createShader(localRect),
        );
      } else {
        canvas.drawRRect(rrect, Paint()..color = bgCol.withOpacity(cardAlpha));
        if (layout == 'callout' || layout == 'badge' || layout == 'outro' || layout == 'intro') {
          canvas.drawRRect(
            rrect,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = (2.2 * unit).clamp(1.0, 4.5)
              ..color = ac1.withOpacity(0.65 * opacity),
          );
        }
      }
    }

    // Vertical Accent Bar on Lower Thirds & Name Tags (Right side for RTL, Left side for LTR)
    if (accentBarW > 0) {
      final barPad = 10.0 * unit;
      final barLeft = isRtlText
          ? (localRect.right - barPad - accentBarW)
          : (localRect.left + barPad);
      final vBarRect = Rect.fromLTWH(
        barLeft,
        localRect.top + barPad,
        accentBarW,
        math.max(8.0, localRect.height - barPad * 2),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(vBarRect, Radius.circular(accentBarW * 0.5)),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [ac1.withOpacity(opacity), ac2.withOpacity(opacity)],
          ).createShader(vBarRect),
      );
    }

    // Quote decorative quote-mark & left/right bar
    if (layout == 'quote') {
      final qBarW = (6.0 * unit).clamp(2.5, 12.0);
      final qx = isRtlText ? localRect.right - 12 * unit - qBarW : localRect.left + 12 * unit;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(qx, localRect.top + 14 * unit, qBarW, localRect.height - 28 * unit),
          Radius.circular(qBarW * 0.5),
        ),
        Paint()..color = ac1.withOpacity(opacity),
      );
    }

    // Highlighter Marker Swipe bar behind Title
    if (markerFrac > 0.01) {
      final mRect = Rect.fromLTWH(
        localRect.left + padH * 0.5,
        localRect.bottom - padV - titleTp.height * 0.35,
        (localRect.width - padH) * markerFrac,
        titleTp.height * 0.42,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(mRect, Radius.circular(4.0 * unit)),
        Paint()..color = ac1.withOpacity(0.45 * opacity),
      );
    }

    // -------------------------------------------------------------------------
    // 2. POSITION & PAINT BADGE, TITLE, DIVIDER LINE, SUBTITLE
    // -------------------------------------------------------------------------
    final innerLeft = localRect.left + padH + (!isRtlText && accentBarW > 0 ? accentBarW + 14.0 * unit : 0.0);
    final innerRight = localRect.right - padH - (isRtlText && accentBarW > 0 ? accentBarW + 14.0 * unit : 0.0);
    final innerW = math.max(20.0, innerRight - innerLeft);
    double cursorY = localRect.top + padV;

    double alignX(double w) {
      if (textAlign == TextAlign.left) return innerLeft;
      if (textAlign == TextAlign.right) return innerRight - w;
      return innerLeft + (innerW - w) * 0.5;
    }

    // Badge Pill (except chapter_big_num which already drew giant backdrop number)
    if (badgeTp != null && layout != 'chapter_big_num') {
      final bx = alignX(badgeW);
      final bRect = Rect.fromLTWH(bx, cursorY, badgeW, badgeH);
      canvas.drawRRect(
        RRect.fromRectAndRadius(bRect, Radius.circular(badgeH * 0.5)),
        Paint()
          ..shader = LinearGradient(
            colors: [ac1.withOpacity(opacity), ac2.withOpacity(opacity)],
          ).createShader(bRect),
      );
      final badgeFg =
          ac1.computeLuminance() > 0.65 ? const Color(0xFF09090B) : Colors.white;
      _paintStyledText(
        canvas,
        Offset(bx + (badgeW - badgeTp.width) * 0.5, cursorY + (badgeH - badgeTp.height) * 0.5),
        text: badgeText,
        fontSize: badgeFs,
        fillColor: badgeFg.withOpacity(opacity),
        isBold: true,
        isItalic: false,
        isUnderline: false,
        isRtl: hasRtlChars(badgeText),
        align: TextAlign.center,
        letterSpacing: hasRtlChars(badgeText) ? 0.0 : 1.6 * unit,
        lineHeight: 1.1,
        hasStroke: false,
        strokeColor: Colors.black,
        strokeWidth: 0,
        fontFamily: spec.fontFamily,
        maxLines: 1,
      );
      cursorY += badgeH + gap;
    }

    // Shadows & Glow for Main Title
    final List<Shadow> titleShadows = [];
    if (style.hasShadow) {
      titleShadows.add(Shadow(
        color: ColorUtils.parseColor(style.shadowColor, fallback: Colors.black)
            .withOpacity((style.shadowOpacity * opacity).clamp(0.0, 1.0)),
        blurRadius: style.shadowBlur * unit,
        offset: Offset(style.shadowOffsetX * unit, style.shadowOffsetY * unit),
      ));
    }
    if (layout == 'neon_box' || glowBoost > 0.5) {
      final gBlur = ((layout == 'neon_box' ? 16.0 : 0.0) + glowBoost) * unit;
      titleShadows.add(Shadow(
        color: ac1.withOpacity(0.85 * opacity),
        blurRadius: gBlur.clamp(4.0, 48.0),
      ));
      titleShadows.add(Shadow(
        color: ac2.withOpacity(0.55 * opacity),
        blurRadius: (gBlur * 1.6).clamp(8.0, 72.0),
      ));
    }

    final titleX = alignX(titleTp.width);

    // Optional RGB Chromatic Split pass for Glitch presets
    if (rgbGlitchActive) {
      _paintStyledText(
        canvas,
        Offset(titleX + glitchShift, cursorY),
        text: visibleTitle,
        fontSize: baseFs,
        fillColor: ac1.withOpacity(0.75 * opacity),
        isBold: spec.isBold,
        isItalic: style.isItalic,
        isUnderline: style.isUnderline,
        isRtl: isRtlText,
        align: textAlign,
        letterSpacing: (spec.letterSpacing * 0.6 * unit) + extraLetterSpacing,
        lineHeight: spec.lineSpacing,
        hasStroke: false,
        strokeColor: Colors.transparent,
        strokeWidth: 0,
        fontFamily: spec.fontFamily,
        maxWidth: maxTextW,
      );
      _paintStyledText(
        canvas,
        Offset(titleX - glitchShift, cursorY + 1.5 * unit),
        text: visibleTitle,
        fontSize: baseFs,
        fillColor: ac2.withOpacity(0.75 * opacity),
        isBold: spec.isBold,
        isItalic: style.isItalic,
        isUnderline: style.isUnderline,
        isRtl: isRtlText,
        align: textAlign,
        letterSpacing: (spec.letterSpacing * 0.6 * unit) + extraLetterSpacing,
        lineHeight: spec.lineSpacing,
        hasStroke: false,
        strokeColor: Colors.transparent,
        strokeWidth: 0,
        fontFamily: spec.fontFamily,
        maxWidth: maxTextW,
      );
    }

    // Main Title Text
    _paintStyledText(
      canvas,
      Offset(titleX, cursorY),
      text: visibleTitle,
      fontSize: baseFs,
      fillColor: txtCol.withOpacity(opacity),
      isBold: spec.isBold,
      isItalic: style.isItalic,
      isUnderline: style.isUnderline,
      isRtl: isRtlText,
      align: textAlign,
      letterSpacing: (spec.letterSpacing * 0.6 * unit) + extraLetterSpacing,
      lineHeight: spec.lineSpacing,
      hasStroke: style.hasStroke,
      strokeColor: strokeCol.withOpacity(opacity),
      strokeWidth: style.strokeWidth * unit * 0.85,
      fontFamily: spec.fontFamily,
      shadows: titleShadows.isEmpty ? null : titleShadows,
      maxWidth: maxTextW,
    );

    // Optional Light Sheen Sweep for Shimmer presets
    if (shimmerPos >= -0.2 && shimmerPos <= 1.2) {
      final sheenX = localRect.left + localRect.width * shimmerPos;
      final sheenW = localRect.width * 0.22;
      canvas.save();
      canvas.clipRRect(rrect);
      canvas.drawRect(
        Rect.fromLTWH(sheenX, localRect.top, sheenW, localRect.height),
        Paint()
          ..shader = LinearGradient(
            colors: [
              Colors.transparent,
              Colors.white.withOpacity(0.28 * opacity),
              Colors.transparent,
            ],
          ).createShader(Rect.fromLTWH(sheenX, localRect.top, sheenW, localRect.height)),
      );
      canvas.restore();
    }

    cursorY += titleTp.height;

    // Animated Horizontal Divider Line for Chapter & Minimal Line Lower Thirds
    if (layout == 'chapter' || layout == 'lower_third_line' || layout == 'intro' || layout == 'outro') {
      final lineY = cursorY + (5.0 * unit);
      final lineW = innerW * _easeOutCubic(pIn);
      final lx = alignX(lineW);
      final lh = (layout == 'chapter' ? 4.5 : 3.2) * unit;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(lx, lineY, math.max(2.0, lineW), lh.clamp(1.5, 8.0)),
          Radius.circular(lh * 0.5),
        ),
        Paint()
          ..shader = LinearGradient(
            colors: [ac1.withOpacity(opacity), ac2.withOpacity(opacity)],
          ).createShader(Rect.fromLTWH(lx, lineY, math.max(2.0, lineW), lh)),
      );
      cursorY += 12.0 * unit;
    }

    // Subtitle Line
    if (subTp != null) {
      cursorY += gap * 0.6;
      final subX = alignX(subTp.width);
      _paintStyledText(
        canvas,
        Offset(subX, cursorY),
        text: subText,
        fontSize: subFs,
        fillColor: (layout == 'lower_third' || layout == 'name_tag'
                ? Color.lerp(txtCol, ac1, 0.35) ?? txtCol
                : txtCol.withOpacity(0.84))
            .withOpacity(opacity),
        isBold: false,
        isItalic: style.isItalic,
        isUnderline: false,
        isRtl: isRtlText || hasRtlChars(subText),
        align: textAlign,
        letterSpacing: (isRtlText || hasRtlChars(subText)) ? 0.0 : 1.0 * unit,
        lineHeight: 1.35,
        hasStroke: style.hasStroke,
        strokeColor: strokeCol.withOpacity(opacity),
        strokeWidth: style.strokeWidth * unit * 0.45,
        fontFamily: spec.fontFamily,
        shadows: style.hasShadow
            ? [
                Shadow(
                  color: Colors.black.withOpacity(0.65 * opacity),
                  blurRadius: 4.0 * unit,
                  offset: Offset(1.5 * unit, 1.5 * unit),
                ),
              ]
            : null,
        maxWidth: maxTextW,
      );
    }

    canvas.restore();
  }
}

/// CustomPainter wrapper for Live 60fps Preview & Thumbnail Previews
class MotionTextPainter extends CustomPainter {
  final MotionTextSpec spec;
  final double localSec;
  final double durationSec;
  final bool skipExit;

  const MotionTextPainter({
    required this.spec,
    required this.localSec,
    required this.durationSec,
    this.skipExit = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    TextMotionRenderer.paint(
      canvas: canvas,
      size: size,
      spec: spec,
      localSec: localSec,
      durationSec: durationSec,
      skipExit: skipExit,
    );
  }

  @override
  bool shouldRepaint(covariant MotionTextPainter oldDelegate) => true;
}

/// FFmpeg Export Rasterizer for News Tickers (3 static PNGs -> infinite 60fps FFmpeg scroll)
/// AND Animated Motion Text Presets (Smart Frame Concat -> <0.35s render!)
class TextMotionExportHelper {
  static Future<String?> _resolveFontFamily(String? fontPath) async {
    if (fontPath == null || fontPath.isEmpty) return null;
    if (!File(fontPath).existsSync()) return null;
    return StudioFontManager.loadFontFamily(fontPath);
  }

  /// Prepares 3 lightweight transparent PNGs for a Scrolling News Ticker Strip (پٹی)
  /// so FFmpeg scrolls it infinitely at 60 FPS in < 0.05s regardless of video length!
  static Future<TickerExportAssets> prepareTickerExportAssets({
    required MotionTextSpec spec,
    required String tempDirPath,
    required String prefix,
    required int outW,
    required int outH,
    required double startSec,
    required double endSec,
  }) async {
    final fontFam = spec.fontFamily ?? await _resolveFontFamily(spec.fontPath);
    final resolvedSpec = MotionTextSpec(
      text: spec.text,
      xPos: spec.xPos,
      yPos: spec.yPos,
      fontSize: spec.fontSize,
      colorHex: spec.colorHex,
      align: spec.align,
      letterSpacing: spec.letterSpacing,
      lineSpacing: spec.lineSpacing,
      bgOpacity: spec.bgOpacity,
      isBold: spec.isBold,
      style: spec.style,
      fontFamily: fontFam,
      fontPath: spec.fontPath,
      isCounter: spec.isCounter,
      counterStart: spec.counterStart,
      counterEnd: spec.counterEnd,
      counterPrefix: spec.counterPrefix,
      counterSuffix: spec.counterSuffix,
    );

    final style = resolvedSpec.style;
    final unit = (outH / 1080.0).clamp(0.18, 4.0);
    final barH = (style.tickerHeight * unit).round().clamp(28, (outH * 0.35).round());
    final int barY;
    if (style.tickerPosition == 'top') {
      barY = 0;
    } else if (style.tickerPosition == 'custom') {
      barY = ((resolvedSpec.yPos * outH) - barH / 2.0)
          .round()
          .clamp(0, math.max(0, outH - barH));
    } else {
      barY = (outH - barH).clamp(0, outH);
    }

    final masterAlpha = style.opacity.clamp(0.05, 1.0);
    final bgCol = ColorUtils.parseColor(style.bgColor, fallback: const Color(0xFF0F172A))
        .withOpacity((resolvedSpec.bgOpacity.clamp(0.25, 1.0) * masterAlpha).clamp(0.0, 1.0));
    final ac1 = ColorUtils.parseColor(style.accentColor, fallback: const Color(0xFFDC2626))
        .withOpacity(masterAlpha);
    final ac2 = ColorUtils.parseColor(style.accentColor2, fallback: const Color(0xFFFACC15))
        .withOpacity(masterAlpha);
    final txtCol = ColorUtils.parseColor(resolvedSpec.colorHex, fallback: Colors.white)
        .withOpacity(masterAlpha);
    final strokeCol = ColorUtils.parseColor(style.strokeColor, fallback: Colors.black)
        .withOpacity(masterAlpha);

    // 1. Render Bar PNG (outW x barH)
    final barPngPath = p.join(tempDirPath, '${prefix}_bar.png');
    {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec, Rect.fromLTWH(0, 0, outW.toDouble(), barH.toDouble()));
      final rect = Rect.fromLTWH(0, 0, outW.toDouble(), barH.toDouble());
      canvas.drawRect(rect, Paint()..color = bgCol);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withOpacity(0.10 * masterAlpha),
              Colors.transparent,
              Colors.black.withOpacity(0.22 * masterAlpha),
            ],
          ).createShader(rect),
      );
      final borderH = (4.0 * unit).clamp(1.5, 8.0);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, outW.toDouble(), borderH),
        Paint()..shader = LinearGradient(colors: [ac1, ac2, ac1]).createShader(rect),
      );
      canvas.drawRect(
        Rect.fromLTWH(0, barH - (2.0 * unit).clamp(1.0, 4.0), outW.toDouble(),
            (2.0 * unit).clamp(1.0, 4.0)),
        Paint()..color = ac1.withOpacity(0.55 * masterAlpha),
      );
      await _saveRecorderToPng(rec, outW, barH, barPngPath);
    }

    // 2. Render Seamless Tiled Text Strip PNG (stripW x barH)
    final scrollRtl = TextMotionRenderer.resolveTickerScrollRightToLeft(
      resolvedSpec.text,
      style,
    );
    final isRtlText = style.isRtl || TextMotionRenderer.hasRtlChars(resolvedSpec.text);
    final rawText = resolvedSpec.text.replaceAll('\n', '   •   ').trim();
    final sep = style.tickerSeparator.isEmpty ? '   ✦   ' : style.tickerSeparator;
    final unitString = '${rawText.isEmpty ? "BREAKING NEWS" : rawText}$sep';
    final fSize = (resolvedSpec.fontSize * unit * style.scale.clamp(0.4, 2.5))
        .clamp(12.0, barH * 0.72);

    final measureTp = TextMotionRenderer._makeTextPainter(
      text: unitString,
      fontSize: fSize,
      color: txtCol,
      isBold: resolvedSpec.isBold,
      isItalic: style.isItalic,
      isUnderline: style.isUnderline,
      isRtl: isRtlText,
      align: TextAlign.left,
      letterSpacing: resolvedSpec.letterSpacing * unit * 0.5,
      lineHeight: 1.15,
      fontFamily: fontFam,
      maxLines: 1,
    );
    final cycleW = math.max(measureTp.width.ceil(), (160.0 * unit).round());
    final copies = (outW / cycleW).ceil() + 2;
    // Cap texture width safely at 16000px for GPU/CPU memory safety
    final stripW = (cycleW * copies).clamp(outW + cycleW, 16000);
    final stripPngPath = p.join(tempDirPath, '${prefix}_strip.png');
    {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec, Rect.fromLTWH(0, 0, stripW.toDouble(), barH.toDouble()));
      final textY = (barH - measureTp.height) * 0.5;
      final List<Shadow>? shadows = style.hasShadow
          ? [
              Shadow(
                color: ColorUtils.parseColor(style.shadowColor, fallback: Colors.black)
                    .withOpacity((style.shadowOpacity * masterAlpha).clamp(0.0, 1.0)),
                blurRadius: style.shadowBlur * unit,
                offset: Offset(style.shadowOffsetX * unit, style.shadowOffsetY * unit),
              ),
            ]
          : null;
      for (int i = 0; i < copies; i++) {
        final dx = i * cycleW.toDouble();
        if (dx >= stripW) break;
        TextMotionRenderer._paintStyledText(
          canvas,
          Offset(dx, textY),
          text: unitString,
          fontSize: fSize,
          fillColor: txtCol,
          isBold: resolvedSpec.isBold,
          isItalic: style.isItalic,
          isUnderline: style.isUnderline,
          isRtl: isRtlText,
          align: TextAlign.left,
          letterSpacing: resolvedSpec.letterSpacing * unit * 0.5,
          lineHeight: 1.15,
          hasStroke: style.hasStroke,
          strokeColor: strokeCol,
          strokeWidth: style.strokeWidth * unit * 0.65,
          fontFamily: fontFam,
          shadows: shadows,
          maxLines: 1,
        );
      }
      await _saveRecorderToPng(rec, stripW, barH, stripPngPath);
    }

    // 3. Optional Fixed Broadcast Badge PNG
    String? badgePngPath;
    int badgeX = 0;
    final badgeText = style.textBadge.trim();
    if (badgeText.isNotEmpty) {
      final badgeRtl = TextMotionRenderer.hasRtlChars(badgeText) || isRtlText;
      final badgeFs = (fSize * 0.86).clamp(11.0, barH * 0.58);
      final badgeTp = TextMotionRenderer._makeTextPainter(
        text: badgeText,
        fontSize: badgeFs,
        color: Colors.white,
        isBold: true,
        isItalic: false,
        isUnderline: false,
        isRtl: badgeRtl,
        align: TextAlign.center,
        letterSpacing: badgeRtl ? 0.0 : 1.2 * unit,
        lineHeight: 1.1,
        fontFamily: fontFam,
        maxLines: 1,
      );
      final padH = (26.0 * unit).clamp(10.0, 54.0);
      final badgeW = (badgeTp.width + padH * 2)
          .round()
          .clamp((64.0 * unit).round(), (outW * 0.36).round());
      badgeX = scrollRtl ? (outW - badgeW) : 0;
      badgePngPath = p.join(tempDirPath, '${prefix}_badge.png');

      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec, Rect.fromLTWH(0, 0, badgeW.toDouble(), barH.toDouble()));
      final bRect = Rect.fromLTWH(0, 0, badgeW.toDouble(), barH.toDouble());
      canvas.drawRect(
        bRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [ac1, Color.lerp(ac1, ac2, 0.45) ?? ac2],
          ).createShader(bRect),
      );
      final dotR = (4.5 * unit).clamp(2.0, 9.0);
      final dotX = scrollRtl ? (14.0 * unit) : (badgeW - 14.0 * unit);
      canvas.drawCircle(
        Offset(dotX, barH * 0.5),
        dotR,
        Paint()..color = Colors.white.withOpacity(0.90 * masterAlpha),
      );
      final badgeFg =
          ac1.computeLuminance() > 0.62 ? const Color(0xFF09090B) : Colors.white;
      TextMotionRenderer._paintStyledText(
        canvas,
        Offset((badgeW - badgeTp.width) * 0.5, (barH - badgeTp.height) * 0.5),
        text: badgeText,
        fontSize: badgeFs,
        fillColor: badgeFg.withOpacity(masterAlpha),
        isBold: true,
        isItalic: false,
        isUnderline: false,
        isRtl: badgeRtl,
        align: TextAlign.center,
        letterSpacing: badgeRtl ? 0.0 : 1.2 * unit,
        lineHeight: 1.1,
        hasStroke: false,
        strokeColor: Colors.black,
        strokeWidth: 0,
        fontFamily: fontFam,
        maxLines: 1,
      );
      await _saveRecorderToPng(rec, badgeW, barH, badgePngPath);
    }

    final speedPx = (style.tickerSpeed * style.animSpeed * unit).clamp(15.0, 2000.0);
    return TickerExportAssets(
      barPngPath: barPngPath,
      stripPngPath: stripPngPath,
      badgePngPath: badgePngPath,
      barY: barY,
      barHeight: barH,
      cycleWidthPx: cycleW,
      speedPxPerSec: speedPx,
      scrollRightToLeft: scrollRtl,
      badgeX: badgeX,
      startSec: startSec,
      endSec: endSec,
    );
  }

  /// Renders a Motion Text Preset (Lower Third, Chapter, Intro, Outro, Kinetic, FX)
  /// to a smart lightweight FFmpeg concat image sequence (typically only 24-45 PNGs!).
  static Future<MotionTextConcatAsset> prepareAnimatedTextConcat({
    required MotionTextSpec spec,
    required String tempDirPath,
    required String prefix,
    required int outW,
    required int outH,
    required double startSec,
    required double endSec,
  }) async {
    final fontFam = spec.fontFamily ?? await _resolveFontFamily(spec.fontPath);
    final resolvedSpec = MotionTextSpec(
      text: spec.text,
      xPos: spec.xPos,
      yPos: spec.yPos,
      fontSize: spec.fontSize,
      colorHex: spec.colorHex,
      align: spec.align,
      letterSpacing: spec.letterSpacing,
      lineSpacing: spec.lineSpacing,
      bgOpacity: spec.bgOpacity,
      isBold: spec.isBold,
      style: spec.style,
      fontFamily: fontFam,
      fontPath: spec.fontPath,
      isCounter: spec.isCounter,
      counterStart: spec.counterStart,
      counterEnd: spec.counterEnd,
      counterPrefix: spec.counterPrefix,
      counterSuffix: spec.counterSuffix,
    );

    final style = resolvedSpec.style;
    final preset = TextMotionRenderer._presetFor(resolvedSpec);
    final motion = preset?.motion ?? 'pop';
    final isContinuous = preset?.isContinuous ?? false;
    final isProgressive = motion == 'typewriter' || motion == 'word_reveal' || motion == 'decode';

    final dur = (endSec - startSec).clamp(0.3, 3600.0);
    final spd = style.animSpeed.clamp(0.35, 3.0);
    final inDur = math.min((style.animInSec / spd).clamp(0.18, 2.2), dur * 0.45);
    final outDur = math.min((style.animOutSec / spd).clamp(0.15, 1.5), dur * 0.35);

    final concatLines = <String>['ffconcat version 1.0'];
    int frameIdx = 0;

    Future<String> renderFrameAt(double localSec) async {
      final path = p.join(tempDirPath, '${prefix}_f${frameIdx++}.png');
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec, Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()));
      TextMotionRenderer.paint(
        canvas: canvas,
        size: Size(outW.toDouble(), outH.toDouble()),
        spec: resolvedSpec,
        localSec: localSec,
        durationSec: dur,
      );
      await _saveRecorderToPng(rec, outW, outH, path);
      return path;
    }

    String safeConcatPath(String rawPath) =>
        rawPath.replaceAll('\\', '/').replaceAll("'", "'\\''");

    void addEntry(String pngPath, double frameDur) {
      concatLines.add("file '${safeConcatPath(pngPath)}'");
      concatLines.add('duration ${frameDur.clamp(0.02, 3600.0).toStringAsFixed(4)}');
    }

    String? lastFramePath;

    if (isContinuous && !isProgressive) {
      // Cyclic looping animation (neon_pulse, float, heartbeat, shimmer, glitch):
      // Render 1 smooth 2.0s cycle at 18fps (36 frames) and repeat cleanly across duration!
      const fps = 18.0;
      final step = 1.0 / fps;
      final loopPeriod = math.min(2.0, dur);
      final steps = (loopPeriod * fps).ceil().clamp(6, 42);
      final cycleFiles = <String>[];
      for (int i = 0; i < steps; i++) {
        final t = (i * step).clamp(0.0, loopPeriod);
        cycleFiles.add(await renderFrameAt(t));
      }
      double cursor = 0.0;
      int idx = 0;
      while (cursor < dur - 0.01) {
        final remain = dur - cursor;
        final d = math.min(step, remain);
        final fp = cycleFiles[idx % cycleFiles.length];
        addEntry(fp, d);
        lastFramePath = fp;
        cursor += d;
        idx++;
      }
    } else if (isProgressive) {
      // Typewriter / Word Reveal / Decode: animate reveal phase at 15fps, then single static hold frame, then exit!
      const fps = 15.0;
      final step = 1.0 / fps;
      final activeDur = math.min(math.max(inDur, dur * 0.65), math.min(4.0, dur - outDur));
      final steps = (activeDur * fps).ceil().clamp(4, 60);
      for (int i = 0; i < steps; i++) {
        final t = (i * step).clamp(0.0, activeDur);
        final fp = await renderFrameAt(t);
        addEntry(fp, step);
        lastFramePath = fp;
      }
      final holdDur = (dur - activeDur - outDur).clamp(0.0, 3600.0);
      if (holdDur > 0.03) {
        final holdFp = await renderFrameAt(activeDur + holdDur * 0.5);
        addEntry(holdFp, holdDur);
        lastFramePath = holdFp;
      }
      final exitSteps = (outDur * 20.0).ceil().clamp(2, 24);
      final exitStep = outDur / exitSteps;
      for (int i = 0; i < exitSteps; i++) {
        final t = (dur - outDur + i * exitStep).clamp(0.0, dur);
        final fp = await renderFrameAt(t);
        addEntry(fp, exitStep);
        lastFramePath = fp;
      }
    } else {
      // Standard Entrance + Static Hold (1 frame!) + Exit (total ~28 frames -> <0.35s!)
      const fps = 22.0;
      final inSteps = (inDur * fps).ceil().clamp(4, 34);
      final inStep = inDur / inSteps;
      for (int i = 0; i < inSteps; i++) {
        final fp = await renderFrameAt(i * inStep);
        addEntry(fp, inStep);
        lastFramePath = fp;
      }
      final holdDur = (dur - inDur - outDur).clamp(0.0, 3600.0);
      if (holdDur > 0.02) {
        final holdFp = await renderFrameAt(inDur + holdDur * 0.5);
        addEntry(holdFp, holdDur);
        lastFramePath = holdFp;
      }
      final outSteps = (outDur * 20.0).ceil().clamp(2, 24);
      final outStep = outDur / outSteps;
      for (int i = 0; i < outSteps; i++) {
        final t = (dur - outDur + i * outStep).clamp(0.0, dur);
        final fp = await renderFrameAt(t);
        addEntry(fp, outStep);
        lastFramePath = fp;
      }
    }

    if (lastFramePath != null) {
      // FFmpeg concat demuxer quirk: repeat last file entry without duration so final duration applies
      concatLines.add("file '${safeConcatPath(lastFramePath)}'");
    }

    final concatPath = p.join(tempDirPath, '${prefix}_concat.txt');
    await File(concatPath).writeAsString(
      concatLines.join('\n'),
      flush: true,
    );

    return MotionTextConcatAsset(
      concatFilePath: concatPath,
      startSec: startSec,
      endSec: endSec,
    );
  }

  static Future<void> _saveRecorderToPng(
    ui.PictureRecorder rec,
    int w,
    int h,
    String outPath,
  ) async {
    final pic = rec.endRecording();
    final img = await pic.toImage(math.max(2, w), math.max(2, h));
    try {
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bd != null) {
        await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
      }
    } finally {
      img.dispose();
      pic.dispose();
    }
  }
}
