import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import '../models/sticker_presets.dart';
import '../widgets/color_picker_dialog.dart';

/// Crisp Vector Sticker Painter & HD Transparent PNG Generator
/// Powers BOTH live thumbnail previews in the Video Tab AND instant HD RGBA PNG files for V2 Timeline & FFmpeg Export!
class StickerRenderer {
  static Directory get _stickersDir {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(appData, 'FFmpegStudioPro', 'stickers'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// Builds a dynamic [StudioStickerPreset] from a live-edited [LayerStyle] in PropertiesPanel!
  static StudioStickerPreset buildPresetFromStyle(LayerStyle style) {
    final base = StudioStickerLibrary.byId(style.stickerPresetId) ??
        StudioStickerLibrary.allStickers.first;
    final shp = style.stickerShape.isNotEmpty ? style.stickerShape : base.shape;
    // Pick matching aspect ratio when user switches between square/wide shapes
    final bool isSquareShape = shp == 'starburst' ||
        shp == 'medal' ||
        shp == 'circle_ring' ||
        shp == 'arrow_curved';
    final bool isTallShape = shp == 'arrow_down' || shp == 'arrow_up';
    final int wPx = isSquareShape
        ? 700
        : (isTallShape ? 440 : base.widthPx.clamp(560, 1080));
    final int hPx = isSquareShape
        ? 700
        : (isTallShape ? 660 : (base.heightPx > 460 ? 340 : base.heightPx.clamp(240, 420)));
    return StudioStickerPreset(
      id: base.id,
      name: base.name,
      category: base.category,
      shape: shp,
      primaryText: style.stickerPrimaryText,
      secondaryText: style.stickerSecondaryText,
      iconKind: style.stickerIconKind,
      bgColor1: style.stickerBgColor1,
      bgColor2: style.stickerBgColor2,
      textColor: style.stickerTextColor,
      accentColor: style.stickerAccentColor,
      borderColor: style.stickerBorderColor,
      widthPx: wPx,
      heightPx: hPx,
      isRtl: style.stickerIsRtl,
      defaultAnim: base.defaultAnim,
    );
  }

  /// Renders a live-edited Sticker directly from its [LayerStyle] into a crisp HD transparent PNG for FFmpeg Export!
  static Future<String> renderEditableStickerToPngFile(LayerStyle style) async {
    final dynPreset = buildPresetFromStyle(style);
    final hash = [
      dynPreset.id,
      dynPreset.shape,
      dynPreset.primaryText,
      dynPreset.secondaryText,
      dynPreset.iconKind,
      dynPreset.bgColor1,
      dynPreset.bgColor2,
      dynPreset.textColor,
      dynPreset.accentColor,
      dynPreset.borderColor,
      dynPreset.isRtl,
    ].join('|').hashCode.abs();
    final outPath = p.join(_stickersDir.path, 'stk_ed_${dynPreset.id}_$hash.png');
    final f = File(outPath);
    if (f.existsSync() && f.lengthSync() > 1200) {
      return outPath;
    }

    final w = dynPreset.widthPx.clamp(256, 1280);
    final h = dynPreset.heightPx.clamp(200, 1280);
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
    paintSticker(
      canvas: canvas,
      size: Size(w.toDouble(), h.toDouble()),
      preset: dynPreset,
      textOverride: dynPreset.primaryText,
      subTextOverride: dynPreset.secondaryText,
    );
    final pic = rec.endRecording();
    final img = await pic.toImage(w, h);
    try {
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) throw Exception('Failed to encode edited sticker PNG.');
      await f.writeAsBytes(bd.buffer.asUint8List(), flush: true);
      return outPath;
    } finally {
      img.dispose();
      pic.dispose();
    }
  }

  /// Renders any [StudioStickerPreset] (with optional custom text override) to a crisp HD Transparent PNG on disk!
  static Future<String> renderStickerToPngFile(
    StudioStickerPreset preset, {
    String? customText,
    String? customSubText,
  }) async {
    final effText =
        (customText != null && customText.trim().isNotEmpty) ? customText.trim() : preset.primaryText;
    final effSub =
        (customSubText != null && customSubText.trim().isNotEmpty) ? customSubText.trim() : preset.secondaryText;

    final hash = '${preset.id}|$effText|$effSub'.hashCode.abs();
    final outPath = p.join(_stickersDir.path, '${preset.id}_$hash.png');
    final f = File(outPath);
    if (f.existsSync() && f.lengthSync() > 1500) {
      return outPath;
    }

    final w = preset.widthPx.clamp(256, 1280);
    final h = preset.heightPx.clamp(200, 1280);
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
    paintSticker(
      canvas: canvas,
      size: Size(w.toDouble(), h.toDouble()),
      preset: preset,
      textOverride: effText,
      subTextOverride: effSub,
    );
    final pic = rec.endRecording();
    final img = await pic.toImage(w, h);
    try {
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) throw Exception('Failed to encode sticker PNG.');
      await f.writeAsBytes(bd.buffer.asUint8List(), flush: true);
      return outPath;
    } finally {
      img.dispose();
      pic.dispose();
    }
  }

  static void paintSticker({
    required Canvas canvas,
    required Size size,
    required StudioStickerPreset preset,
    String? textOverride,
    String? subTextOverride,
  }) {
    final w = size.width;
    final h = size.height;
    final minSide = math.min(w, h);
    final pad = minSide * 0.08;
    final rect = Rect.fromLTWH(pad, pad, w - pad * 2, h - pad * 2);

    final c1 = ColorUtils.parseColor(preset.bgColor1, fallback: const Color(0xFFEF4444));
    final c2 = ColorUtils.parseColor(preset.bgColor2, fallback: const Color(0xFFB91C1C));
    final txtCol = ColorUtils.parseColor(preset.textColor, fallback: Colors.white);
    final acCol = ColorUtils.parseColor(preset.accentColor, fallback: const Color(0xFFFACC15));
    final bdCol = ColorUtils.parseColor(preset.borderColor, fallback: Colors.white);

    final primary = (textOverride ?? preset.primaryText).trim();
    final secondary = (subTextOverride ?? preset.secondaryText).trim();
    final isRtl = preset.isRtl ||
        RegExp(r'[\u0600-\u06FF\u0750-\u077F]').hasMatch(primary);

    final gradPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [c1, c2],
      ).createShader(rect)
      ..isAntiAlias = true;

    final shadowPaint = Paint()
      ..color = Colors.black.withOpacity(0.42)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, minSide * 0.05)
      ..isAntiAlias = true;

    // -------------------------------------------------------------------------
    // 1. PURE GRAPHIC SHAPES (Arrows, Circle Ring, Focus Box)
    // -------------------------------------------------------------------------
    if (preset.shape == 'arrow_right' ||
        preset.shape == 'arrow_down' ||
        preset.shape == 'arrow_up') {
      _drawBlockArrow(canvas, rect, preset.shape, gradPaint, shadowPaint, bdCol, minSide);
      return;
    }
    if (preset.shape == 'arrow_curved') {
      _drawCurvedArrow(canvas, rect, c1, bdCol, minSide);
      return;
    }
    if (preset.shape == 'circle_ring') {
      final strokeW = (minSide * 0.075).clamp(4.0, 48.0);
      final oval = rect.deflate(strokeW * 0.6);
      canvas.drawOval(oval.shift(Offset(0, minSide * 0.02)), shadowPaint);
      canvas.drawOval(
        oval,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..shader = LinearGradient(colors: [c1, c2]).createShader(oval)
          ..isAntiAlias = true,
      );
      return;
    }
    if (preset.shape == 'focus_box') {
      final strokeW = (minSide * 0.045).clamp(3.0, 26.0);
      final r = rect.deflate(strokeW);
      final cornerLen = minSide * 0.24;
      final pnt = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW
        ..strokeCap = StrokeCap.round
        ..color = c1
        ..isAntiAlias = true;
      // 4 sleek camera viewfinder corners
      final paths = [
        Path()..moveTo(r.left, r.top + cornerLen)..lineTo(r.left, r.top)..lineTo(r.left + cornerLen, r.top),
        Path()..moveTo(r.right - cornerLen, r.top)..lineTo(r.right, r.top)..lineTo(r.right, r.top + cornerLen),
        Path()..moveTo(r.left, r.bottom - cornerLen)..lineTo(r.left, r.bottom)..lineTo(r.left + cornerLen, r.bottom),
        Path()..moveTo(r.right - cornerLen, r.bottom)..lineTo(r.right, r.bottom)..lineTo(r.right, r.bottom - cornerLen),
      ];
      for (final path in paths) {
        canvas.drawPath(path, pnt);
      }
      return;
    }

    // -------------------------------------------------------------------------
    // 2. BADGE / CONTAINER BACKGROUNDS
    // -------------------------------------------------------------------------
    switch (preset.shape) {
      case 'starburst':
        final starPath = _buildStarburstPath(rect.center, minSide * 0.43, minSide * 0.34, 18);
        canvas.drawPath(starPath.shift(Offset(0, minSide * 0.025)), shadowPaint);
        canvas.drawPath(starPath, gradPaint);
        canvas.drawPath(
          starPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (minSide * 0.022).clamp(2.0, 14.0)
            ..color = bdCol
            ..isAntiAlias = true,
        );
        break;

      case 'medal':
        final r = minSide * 0.41;
        canvas.drawCircle(rect.center.translate(0, minSide * 0.025), r, shadowPaint);
        canvas.drawCircle(rect.center, r, gradPaint);
        canvas.drawCircle(
          rect.center,
          r * 0.88,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (minSide * 0.018).clamp(1.5, 10.0)
            ..color = bdCol.withOpacity(0.85)
            ..isAntiAlias = true,
        );
        break;

      case 'stamp':
        canvas.save();
        canvas.translate(w * 0.5, h * 0.5);
        canvas.rotate(-0.10);
        final stRect = Rect.fromCenter(center: Offset.zero, width: rect.width * 0.90, height: rect.height * 0.78);
        final stRR = RRect.fromRectAndRadius(stRect, Radius.circular(minSide * 0.08));
        canvas.drawRRect(stRR, Paint()..color = c1.withOpacity(0.14));
        canvas.drawRRect(
          stRR,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (minSide * 0.055).clamp(3.0, 20.0)
            ..color = bdCol
            ..isAntiAlias = true,
        );
        canvas.drawRRect(
          stRR.deflate(minSide * 0.06),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (minSide * 0.018).clamp(1.5, 8.0)
            ..color = bdCol.withOpacity(0.85)
            ..isAntiAlias = true,
        );
        _drawCenteredTextBlock(
          canvas: canvas,
          bounds: stRect.deflate(minSide * 0.08),
          primary: primary,
          secondary: secondary,
          txtCol: txtCol,
          acCol: acCol,
          isRtl: isRtl,
          hasIcon: false,
        );
        canvas.restore();
        return;

      case 'speech':
        final bodyRect = Rect.fromLTRB(rect.left, rect.top, rect.right, rect.bottom - h * 0.16);
        final rr = RRect.fromRectAndRadius(bodyRect, Radius.circular(minSide * 0.16));
        final tail = Path()
          ..moveTo(bodyRect.left + bodyRect.width * 0.22, bodyRect.bottom - 4)
          ..lineTo(bodyRect.left + bodyRect.width * 0.14, rect.bottom)
          ..lineTo(bodyRect.left + bodyRect.width * 0.36, bodyRect.bottom - 4)
          ..close();
        canvas.drawRRect(rr.shift(Offset(0, minSide * 0.025)), shadowPaint);
        canvas.drawRRect(rr, gradPaint);
        canvas.drawPath(tail, Paint()..color = c2..isAntiAlias = true);
        canvas.drawRRect(
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (minSide * 0.028).clamp(2.0, 12.0)
            ..color = bdCol
            ..isAntiAlias = true,
        );
        _drawContentWithIcon(
          canvas: canvas,
          bounds: bodyRect.deflate(minSide * 0.06),
          preset: preset,
          primary: primary,
          secondary: secondary,
          txtCol: txtCol,
          acCol: acCol,
          isRtl: isRtl,
        );
        return;

      case 'ribbon':
        final cut = rect.height * 0.18;
        final path = Path()
          ..moveTo(rect.left, rect.top)
          ..lineTo(rect.right, rect.top)
          ..lineTo(rect.right - cut, rect.center.dy)
          ..lineTo(rect.right, rect.bottom)
          ..lineTo(rect.left, rect.bottom)
          ..lineTo(rect.left + cut, rect.center.dy)
          ..close();
        canvas.drawPath(path.shift(Offset(0, minSide * 0.03)), shadowPaint);
        canvas.drawPath(path, gradPaint);
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (minSide * 0.025).clamp(2.0, 10.0)
            ..color = bdCol.withOpacity(0.75)
            ..isAntiAlias = true,
        );
        break;

      case 'ticket':
        final notchR = rect.height * 0.18;
        final rr = RRect.fromRectAndRadius(rect, Radius.circular(minSide * 0.10));
        final ticketPath = Path.combine(
          PathOperation.difference,
          Path()..addRRect(rr),
          Path()
            ..addOval(Rect.fromCircle(center: Offset(rect.left, rect.center.dy), radius: notchR))
            ..addOval(Rect.fromCircle(center: Offset(rect.right, rect.center.dy), radius: notchR)),
        );
        canvas.drawPath(ticketPath.shift(Offset(0, minSide * 0.03)), shadowPaint);
        canvas.drawPath(ticketPath, gradPaint);
        canvas.drawPath(
          ticketPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (minSide * 0.024).clamp(2.0, 10.0)
            ..color = acCol
            ..isAntiAlias = true,
        );
        break;

      case 'islamic_arch':
        final rr = RRect.fromRectAndRadius(rect, Radius.circular(rect.height * 0.42));
        canvas.drawRRect(rr.shift(Offset(0, minSide * 0.03)), shadowPaint);
        canvas.drawRRect(rr, gradPaint);
        canvas.drawRRect(
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (minSide * 0.032).clamp(2.0, 12.0)
            ..color = bdCol
            ..isAntiAlias = true,
        );
        canvas.drawRRect(
          rr.deflate(minSide * 0.05),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (minSide * 0.012).clamp(1.0, 5.0)
            ..color = acCol.withOpacity(0.75)
            ..isAntiAlias = true,
        );
        break;

      case 'youtube_btn':
      case 'social_badge':
      case 'pill':
      default:
        final radius = preset.shape == 'pill' ? rect.height * 0.5 : rect.height * 0.24;
        final rr = RRect.fromRectAndRadius(rect, Radius.circular(radius));
        canvas.drawRRect(rr.shift(Offset(0, minSide * 0.03)), shadowPaint);
        canvas.drawRRect(rr, gradPaint);
        // Top glossy highlight strip
        canvas.save();
        canvas.clipRRect(rr);
        canvas.drawRect(
          Rect.fromLTWH(rect.left, rect.top, rect.width, rect.height * 0.46),
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white.withOpacity(0.24),
                Colors.transparent,
              ],
            ).createShader(rect),
        );
        canvas.restore();
        canvas.drawRRect(
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (minSide * 0.025).clamp(1.8, 10.0)
            ..color = bdCol.withOpacity(0.82)
            ..isAntiAlias = true,
        );
        break;
    }

    // -------------------------------------------------------------------------
    // 3. CONTENT (ICON + TEXT)
    // -------------------------------------------------------------------------
    final contentPad = (preset.shape == 'starburst' || preset.shape == 'medal')
        ? minSide * 0.17
        : minSide * 0.09;
    final contentBounds = rect.deflate(contentPad);
    _drawContentWithIcon(
      canvas: canvas,
      bounds: contentBounds,
      preset: preset,
      primary: primary,
      secondary: secondary,
      txtCol: txtCol,
      acCol: acCol,
      isRtl: isRtl,
    );
  }

  static void _drawContentWithIcon({
    required Canvas canvas,
    required Rect bounds,
    required StudioStickerPreset preset,
    required String primary,
    required String secondary,
    required Color txtCol,
    required Color acCol,
    required bool isRtl,
  }) {
    final hasIcon = preset.iconKind != 'none' && preset.iconKind.isNotEmpty;
    final isCircular = preset.shape == 'starburst' || preset.shape == 'medal';

    if (!hasIcon) {
      _drawCenteredTextBlock(
        canvas: canvas,
        bounds: bounds,
        primary: primary,
        secondary: secondary,
        txtCol: txtCol,
        acCol: acCol,
        isRtl: isRtl,
        hasIcon: false,
      );
      return;
    }

    if (isCircular) {
      // Icon on top, text centered below
      final iconSz = bounds.height * 0.28;
      final iconCenter = Offset(bounds.center.dx, bounds.top + iconSz * 0.52);
      _drawVectorIcon(canvas, preset.iconKind, iconCenter, iconSz * 0.5, acCol, txtCol);
      final textBounds = Rect.fromLTRB(
        bounds.left,
        bounds.top + iconSz * 1.05,
        bounds.right,
        bounds.bottom,
      );
      _drawCenteredTextBlock(
        canvas: canvas,
        bounds: textBounds,
        primary: primary,
        secondary: secondary,
        txtCol: txtCol,
        acCol: acCol,
        isRtl: isRtl,
        hasIcon: true,
      );
      return;
    }

    // Horizontal layout: icon on left (LTR) or right (RTL)
    final iconSz = (bounds.height * 0.62).clamp(18.0, bounds.width * 0.24);
    final gap = iconSz * 0.25;
    final iconCenter = isRtl
        ? Offset(bounds.right - iconSz * 0.55, bounds.center.dy)
        : Offset(bounds.left + iconSz * 0.55, bounds.center.dy);
    _drawVectorIcon(canvas, preset.iconKind, iconCenter, iconSz * 0.48, acCol, txtCol);

    final textBounds = isRtl
        ? Rect.fromLTRB(bounds.left, bounds.top, bounds.right - iconSz - gap, bounds.bottom)
        : Rect.fromLTRB(bounds.left + iconSz + gap, bounds.top, bounds.right, bounds.bottom);
    _drawCenteredTextBlock(
      canvas: canvas,
      bounds: textBounds,
      primary: primary,
      secondary: secondary,
      txtCol: txtCol,
      acCol: acCol,
      isRtl: isRtl,
      hasIcon: true,
    );
  }

  static void _drawCenteredTextBlock({
    required Canvas canvas,
    required Rect bounds,
    required String primary,
    required String secondary,
    required Color txtCol,
    required Color acCol,
    required bool isRtl,
    required bool hasIcon,
  }) {
    if (primary.isEmpty) return;

    // Auto-fit font size cleanly inside [bounds]
    double pSize = (bounds.height * (secondary.isEmpty ? 0.56 : 0.42)).clamp(10.0, 180.0);
    TextPainter makePrimary(double fs) => TextPainter(
          text: TextSpan(
            text: primary,
            style: TextStyle(
              fontSize: fs,
              fontWeight: FontWeight.w900,
              color: txtCol,
              letterSpacing: isRtl ? 0.0 : 1.0,
              height: isRtl ? 1.35 : 1.08,
              fontFamilyFallback: isRtl
                  ? const ['Jameel Noori Nastaleeq', 'Noto Nastaliq Urdu', 'Tahoma', 'Arial']
                  : const ['Segoe UI', 'Arial Black', 'Arial'],
              shadows: [
                Shadow(
                  color: Colors.black.withOpacity(0.45),
                  blurRadius: fs * 0.14,
                  offset: Offset(0, fs * 0.06),
                ),
              ],
            ),
          ),
          textAlign: TextAlign.center,
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
          maxLines: 2,
        )..layout(maxWidth: bounds.width);

    var pTp = makePrimary(pSize);
    while ((pTp.width > bounds.width * 0.96 ||
            pTp.height > bounds.height * (secondary.isEmpty ? 0.92 : 0.62)) &&
        pSize > 10.0) {
      pSize *= 0.88;
      pTp = makePrimary(pSize);
    }

    TextPainter? sTp;
    if (secondary.isNotEmpty) {
      double sSize = (pSize * 0.44).clamp(8.0, 84.0);
      TextPainter makeSub(double fs) => TextPainter(
            text: TextSpan(
              text: secondary,
              style: TextStyle(
                fontSize: fs,
                fontWeight: FontWeight.w800,
                color: acCol,
                letterSpacing: isRtl ? 0.0 : 1.2,
                height: isRtl ? 1.35 : 1.1,
                fontFamilyFallback: isRtl
                    ? const ['Jameel Noori Nastaleeq', 'Noto Nastaliq Urdu', 'Tahoma', 'Arial']
                    : const ['Segoe UI', 'Arial'],
              ),
            ),
            textAlign: TextAlign.center,
            textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
            maxLines: 1,
          )..layout(maxWidth: bounds.width);
      var subTp = makeSub(sSize);
      while (subTp.width > bounds.width * 0.94 && sSize > 8.0) {
        sSize *= 0.88;
        subTp = makeSub(sSize);
      }
      sTp = subTp;
    }

    final gap = sTp != null ? pSize * 0.12 : 0.0;
    final totalH = pTp.height + gap + (sTp?.height ?? 0.0);
    final startY = bounds.center.dy - totalH * 0.5;

    pTp.paint(canvas, Offset(bounds.center.dx - pTp.width * 0.5, startY));
    if (sTp != null) {
      sTp.paint(
        canvas,
        Offset(bounds.center.dx - sTp.width * 0.5, startY + pTp.height + gap),
      );
    }
  }

  static void _drawVectorIcon(
    Canvas canvas,
    String kind,
    Offset c,
    double r,
    Color acCol,
    Color txtCol,
  ) {
    final fill = Paint()
      ..color = acCol
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final stroke = Paint()
      ..color = acCol
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.0, r * 0.18)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    switch (kind) {
      case 'play':
        // Crisp rounded white circle/rect with Play triangle
        canvas.drawCircle(c, r, Paint()..color = Colors.white.withOpacity(0.22));
        final tri = Path()
          ..moveTo(c.dx - r * 0.34, c.dy - r * 0.52)
          ..lineTo(c.dx + r * 0.58, c.dy)
          ..lineTo(c.dx - r * 0.34, c.dy + r * 0.52)
          ..close();
        canvas.drawPath(tri, Paint()..color = Colors.white..isAntiAlias = true);
        break;

      case 'bell':
        final bell = Path()
          ..moveTo(c.dx, c.dy - r * 0.85)
          ..quadraticBezierTo(c.dx + r * 0.65, c.dy - r * 0.72, c.dx + r * 0.68, c.dy + r * 0.25)
          ..lineTo(c.dx + r * 0.85, c.dy + r * 0.50)
          ..lineTo(c.dx - r * 0.85, c.dy + r * 0.50)
          ..lineTo(c.dx - r * 0.68, c.dy + r * 0.25)
          ..quadraticBezierTo(c.dx - r * 0.65, c.dy - r * 0.72, c.dx, c.dy - r * 0.85)
          ..close();
        canvas.drawPath(bell, fill);
        canvas.drawCircle(Offset(c.dx, c.dy + r * 0.74), r * 0.22, fill);
        break;

      case 'check':
        canvas.drawCircle(c, r, Paint()..color = acCol.withOpacity(0.22));
        final chk = Path()
          ..moveTo(c.dx - r * 0.52, c.dy + r * 0.02)
          ..lineTo(c.dx - r * 0.12, c.dy + r * 0.44)
          ..lineTo(c.dx + r * 0.56, c.dy - r * 0.42);
        canvas.drawPath(chk, stroke..strokeWidth = math.max(2.5, r * 0.24));
        break;

      case 'dot_live':
        canvas.drawCircle(c, r * 0.85, Paint()..color = Colors.white.withOpacity(0.28));
        canvas.drawCircle(c, r * 0.48, Paint()..color = Colors.white);
        break;

      case 'star':
        canvas.drawPath(_buildStarburstPath(c, r * 0.92, r * 0.40, 5), fill);
        break;

      case 'bolt':
        final bolt = Path()
          ..moveTo(c.dx + r * 0.15, c.dy - r * 0.92)
          ..lineTo(c.dx - r * 0.55, c.dy + r * 0.08)
          ..lineTo(c.dx + r * 0.02, c.dy + r * 0.08)
          ..lineTo(c.dx - r * 0.18, c.dy + r * 0.92)
          ..lineTo(c.dx + r * 0.58, c.dy - r * 0.10)
          ..lineTo(c.dx - r * 0.02, c.dy - r * 0.10)
          ..close();
        canvas.drawPath(bolt, fill);
        break;

      case 'bag':
        final bagRect = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(c.dx, c.dy + r * 0.18), width: r * 1.35, height: r * 1.25),
          Radius.circular(r * 0.20),
        );
        canvas.drawRRect(bagRect, fill);
        canvas.drawArc(
          Rect.fromCenter(center: Offset(c.dx, c.dy - r * 0.42), width: r * 0.72, height: r * 0.72),
          math.pi,
          math.pi,
          false,
          stroke,
        );
        break;

      case 'heart':
        final hPath = Path()
          ..moveTo(c.dx, c.dy + r * 0.75)
          ..cubicTo(c.dx - r * 1.15, c.dy + r * 0.05, c.dx - r * 0.85, c.dy - r * 0.95, c.dx, c.dy - r * 0.30)
          ..cubicTo(c.dx + r * 0.85, c.dy - r * 0.95, c.dx + r * 1.15, c.dy + r * 0.05, c.dx, c.dy + r * 0.75)
          ..close();
        canvas.drawPath(hPath, fill);
        break;

      case 'crown':
        final cr = Path()
          ..moveTo(c.dx - r * 0.80, c.dy + r * 0.55)
          ..lineTo(c.dx - r * 0.85, c.dy - r * 0.35)
          ..lineTo(c.dx - r * 0.32, c.dy + r * 0.08)
          ..lineTo(c.dx, c.dy - r * 0.65)
          ..lineTo(c.dx + r * 0.32, c.dy + r * 0.08)
          ..lineTo(c.dx + r * 0.85, c.dy - r * 0.35)
          ..lineTo(c.dx + r * 0.80, c.dy + r * 0.55)
          ..close();
        canvas.drawPath(cr, fill);
        break;

      case 'crescent':
        final outer = Path()..addOval(Rect.fromCircle(center: c, radius: r * 0.85));
        final inner = Path()
          ..addOval(Rect.fromCircle(center: Offset(c.dx + r * 0.32, c.dy - r * 0.16), radius: r * 0.72));
        canvas.drawPath(Path.combine(PathOperation.difference, outer, inner), fill);
        break;

      case 'warning':
        final tri = Path()
          ..moveTo(c.dx, c.dy - r * 0.85)
          ..lineTo(c.dx + r * 0.88, c.dy + r * 0.72)
          ..lineTo(c.dx - r * 0.88, c.dy + r * 0.72)
          ..close();
        canvas.drawPath(tri, fill);
        canvas.drawLine(
          Offset(c.dx, c.dy - r * 0.25),
          Offset(c.dx, c.dy + r * 0.24),
          Paint()
            ..color = Colors.white
            ..strokeWidth = math.max(2.0, r * 0.20)
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawCircle(Offset(c.dx, c.dy + r * 0.48), r * 0.11, Paint()..color = Colors.white);
        break;

      case 'cursor':
        final ptr = Path()
          ..moveTo(c.dx - r * 0.35, c.dy - r * 0.75)
          ..lineTo(c.dx - r * 0.35, c.dy + r * 0.62)
          ..lineTo(c.dx + r * 0.02, c.dy + r * 0.28)
          ..lineTo(c.dx + r * 0.42, c.dy + r * 0.78)
          ..lineTo(c.dx + r * 0.62, c.dy + r * 0.62)
          ..lineTo(c.dx + r * 0.24, c.dy + r * 0.14)
          ..lineTo(c.dx + r * 0.68, c.dy + r * 0.10)
          ..close();
        canvas.drawPath(ptr, fill);
        break;

      case 'fire':
        final fl = Path()
          ..moveTo(c.dx, c.dy - r * 0.90)
          ..quadraticBezierTo(c.dx + r * 0.85, c.dy - r * 0.15, c.dx + r * 0.55, c.dy + r * 0.65)
          ..quadraticBezierTo(c.dx, c.dy + r * 1.05, c.dx - r * 0.55, c.dy + r * 0.65)
          ..quadraticBezierTo(c.dx - r * 0.85, c.dy - r * 0.10, c.dx, c.dy - r * 0.90)
          ..close();
        canvas.drawPath(fl, fill);
        break;

      case 'truck':
      case 'bulb':
      case 'trophy':
      case 'phone':
      case 'camera':
      case 'music':
      case 'plane':
      default:
        // Clean geometric circle badge emblem
        canvas.drawCircle(c, r * 0.86, Paint()..color = Colors.white.withOpacity(0.20));
        canvas.drawCircle(c, r * 0.52, fill);
        canvas.drawCircle(c, r * 0.22, Paint()..color = txtCol);
        break;
    }
  }

  static Path _buildStarburstPath(Offset center, double outerR, double innerR, int points) {
    final path = Path();
    final step = math.pi / points;
    for (int i = 0; i < points * 2; i++) {
      final rad = i.isEven ? outerR : innerR;
      final angle = (i * step) - math.pi / 2.0;
      final x = center.dx + math.cos(angle) * rad;
      final y = center.dy + math.sin(angle) * rad;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  static void _drawBlockArrow(
    Canvas canvas,
    Rect rect,
    String shape,
    Paint gradPaint,
    Paint shadowPaint,
    Color bdCol,
    double minSide,
  ) {
    final path = Path();
    if (shape == 'arrow_right') {
      final shaftH = rect.height * 0.36;
      final headX = rect.left + rect.width * 0.58;
      path
        ..moveTo(rect.left, rect.center.dy - shaftH / 2)
        ..lineTo(headX, rect.center.dy - shaftH / 2)
        ..lineTo(headX, rect.top)
        ..lineTo(rect.right, rect.center.dy)
        ..lineTo(headX, rect.bottom)
        ..lineTo(headX, rect.center.dy + shaftH / 2)
        ..lineTo(rect.left, rect.center.dy + shaftH / 2)
        ..close();
    } else if (shape == 'arrow_down') {
      final shaftW = rect.width * 0.38;
      final headY = rect.top + rect.height * 0.56;
      path
        ..moveTo(rect.center.dx - shaftW / 2, rect.top)
        ..lineTo(rect.center.dx + shaftW / 2, rect.top)
        ..lineTo(rect.center.dx + shaftW / 2, headY)
        ..lineTo(rect.right, headY)
        ..lineTo(rect.center.dx, rect.bottom)
        ..lineTo(rect.left, headY)
        ..lineTo(rect.center.dx - shaftW / 2, headY)
        ..close();
    } else {
      final shaftW = rect.width * 0.38;
      final headY = rect.top + rect.height * 0.44;
      path
        ..moveTo(rect.center.dx, rect.top)
        ..lineTo(rect.right, headY)
        ..lineTo(rect.center.dx + shaftW / 2, headY)
        ..lineTo(rect.center.dx + shaftW / 2, rect.bottom)
        ..lineTo(rect.center.dx - shaftW / 2, rect.bottom)
        ..lineTo(rect.center.dx - shaftW / 2, headY)
        ..lineTo(rect.left, headY)
        ..close();
    }
    canvas.drawPath(path.shift(Offset(0, minSide * 0.03)), shadowPaint);
    canvas.drawPath(path, gradPaint);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (minSide * 0.03).clamp(2.0, 14.0)
        ..strokeJoin = StrokeJoin.round
        ..color = bdCol
        ..isAntiAlias = true,
    );
  }

  static void _drawCurvedArrow(
    Canvas canvas,
    Rect rect,
    Color col,
    Color bdCol,
    double minSide,
  ) {
    final sw = (minSide * 0.085).clamp(4.0, 36.0);
    final curve = Path()
      ..moveTo(rect.left + rect.width * 0.10, rect.top + rect.height * 0.16)
      ..quadraticBezierTo(
        rect.left + rect.width * 0.82,
        rect.top + rect.height * 0.10,
        rect.right - rect.width * 0.16,
        rect.bottom - rect.height * 0.18,
      );
    canvas.drawPath(
      curve,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw * 1.45
        ..strokeCap = StrokeCap.round
        ..color = col.withOpacity(0.35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, sw * 0.8),
    );
    canvas.drawPath(
      curve,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw
        ..strokeCap = StrokeCap.round
        ..color = col
        ..isAntiAlias = true,
    );
    final tip = Offset(rect.right - rect.width * 0.14, rect.bottom - rect.height * 0.12);
    final head = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(tip.dx - sw * 1.7, tip.dy - sw * 1.1)
      ..lineTo(tip.dx + sw * 0.85, tip.dy - sw * 1.75)
      ..close();
    canvas.drawPath(head, Paint()..color = col..isAntiAlias = true);
    canvas.drawPath(
      head,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (sw * 0.18).clamp(1.5, 6.0)
        ..color = bdCol,
    );
  }
}

/// Live CustomPainter thumbnail widget for the Stickers Studio grid
class StickerPreviewPainter extends CustomPainter {
  final StudioStickerPreset preset;
  final String? textOverride;

  const StickerPreviewPainter({
    required this.preset,
    this.textOverride,
  });

  @override
  void paint(Canvas canvas, Size size) {
    StickerRenderer.paintSticker(
      canvas: canvas,
      size: size,
      preset: preset,
      textOverride: textOverride,
    );
  }

  @override
  bool shouldRepaint(covariant StickerPreviewPainter oldDelegate) =>
      oldDelegate.preset.id != preset.id ||
      oldDelegate.textOverride != textOverride;
}

/// 60 FPS Live-Editable Sticker CustomPainter for Preview Player (instant WYSIWYG updates!)
class EditableStickerPreviewPainter extends CustomPainter {
  final LayerStyle style;

  const EditableStickerPreviewPainter({required this.style});

  @override
  void paint(Canvas canvas, Size size) {
    final dynPreset = StickerRenderer.buildPresetFromStyle(style);
    final aspect = dynPreset.widthPx / math.max(1, dynPreset.heightPx);
    double drawW = size.width;
    double drawH = drawW / aspect;
    if (drawH > size.height) {
      drawH = size.height;
      drawW = drawH * aspect;
    }
    final ox = (size.width - drawW) * 0.5;
    final oy = (size.height - drawH) * 0.5;
    canvas.save();
    canvas.translate(ox, oy);
    StickerRenderer.paintSticker(
      canvas: canvas,
      size: Size(drawW, drawH),
      preset: dynPreset,
      textOverride: dynPreset.primaryText,
      subTextOverride: dynPreset.secondaryText,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant EditableStickerPreviewPainter oldDelegate) => true;
}
