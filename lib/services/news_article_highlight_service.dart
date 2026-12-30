import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import 'ffmpeg_service.dart';

/// Parsed article metadata fetched from a news URL.
class FetchedNewsArticle {
  final String sourceName;
  final String headline;
  final String bodyText;
  final String dateText;
  final String authorText;
  final String categoryBadge;

  const FetchedNewsArticle({
    required this.sourceName,
    required this.headline,
    required this.bodyText,
    required this.dateText,
    this.authorText = '',
    this.categoryBadge = 'NEWS REPORT',
  });
}

/// Complete configuration for rendering a documentary-style animated
/// News Article Highlighter clip (Vox / Johnny Harris / Dhruv Rathee style).
class NewsArticleHighlightConfig {
  final String sourceName;
  final String categoryBadge;
  final String dateText;
  final String authorText;
  final String headline;
  final String bodyText;

  /// One or more exact phrases/lines to animate with the highlighter sweep.
  final List<String> highlightPhrases;

  /// 'classic_newspaper' | 'modern_web' | 'dark_breaking' | 'vintage_archive' | 'urdu_akhbar'
  final String theme;

  /// Hex color e.g. '#FACC15' (yellow), '#FB7185' (red), '#4ADE80' (green), '#38BDF8' (cyan)
  final String highlightColorHex;

  /// 'cinematic_3d_zoom' | 'smooth_zoom_focus' | 'gentle_pan' | 'static_clean'
  final String cameraStyle;

  final bool dimUnselected;
  final bool includeMarkerSfx;
  final String aspectRatio; // '16:9' | '9:16' | '1:1'
  final double durationSec;
  final int fps;
  final bool? forceRtl;

  const NewsArticleHighlightConfig({
    this.sourceName = 'DAWN NEWS',
    this.categoryBadge = 'BREAKING NEWS',
    this.dateText = '',
    this.authorText = 'Staff Correspondent',
    required this.headline,
    required this.bodyText,
    required this.highlightPhrases,
    this.theme = 'classic_newspaper',
    this.highlightColorHex = '#FACC15',
    this.cameraStyle = 'cinematic_3d_zoom',
    this.dimUnselected = true,
    this.includeMarkerSfx = true,
    this.aspectRatio = '16:9',
    this.durationSec = 5.0,
    this.fps = 30,
    this.forceRtl,
  });

  bool get isRtl {
    if (forceRtl != null) return forceRtl!;
    if (theme == 'urdu_akhbar') return true;
    final sample = '$headline $bodyText ${highlightPhrases.join(' ')}';
    return RegExp(r'[\u0600-\u06FF]').hasMatch(sample);
  }

  String get effectiveDateText {
    if (dateText.trim().isNotEmpty) return dateText.trim();
    final now = DateTime.now();
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${months[now.month - 1]} ${now.day}, ${now.year}';
  }

  Color get highlightColor => parseHexColor(highlightColorHex);

  static Color parseHexColor(String raw) {
    final lower = raw.trim().toLowerCase();
    switch (lower) {
      case 'yellow':
      case 'gold':
        return const Color(0xFFFACC15);
      case 'red':
      case 'coral':
      case 'pink':
        return const Color(0xFFFB7185);
      case 'green':
      case 'lime':
        return const Color(0xFF4ADE80);
      case 'cyan':
      case 'blue':
        return const Color(0xFF38BDF8);
      case 'orange':
      case 'amber':
        return const Color(0xFFFB923C);
    }
    final cleaned = lower.replaceAll('#', '');
    if (cleaned.length == 6) {
      final v = int.tryParse('FF$cleaned', radix: 16);
      if (v != null) return Color(v);
    } else if (cleaned.length == 8) {
      final v = int.tryParse(cleaned, radix: 16);
      if (v != null) return Color(v);
    }
    return const Color(0xFFFACC15);
  }

  (int, int) get outputDimensions {
    switch (aspectRatio) {
      case '9:16':
        return (1080, 1920);
      case '1:1':
        return (1080, 1080);
      default:
        return (1920, 1080);
    }
  }
}

class _ThemePalette {
  final Color backdropTop;
  final Color backdropBottom;
  final Color paperColor;
  final Color paperBorder;
  final Color inkPrimary;
  final Color inkSecondary;
  final Color ruleColor;
  final Color badgeBg;
  final Color badgeFg;
  final bool isDark;
  final bool hasPaperGrain;
  final bool useSerif;

  const _ThemePalette({
    required this.backdropTop,
    required this.backdropBottom,
    required this.paperColor,
    required this.paperBorder,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.ruleColor,
    required this.badgeBg,
    required this.badgeFg,
    required this.isDark,
    required this.hasPaperGrain,
    required this.useSerif,
  });

  static _ThemePalette forTheme(String theme) {
    switch (theme) {
      case 'modern_web':
        return const _ThemePalette(
          backdropTop: Color(0xFF0F172A),
          backdropBottom: Color(0xFF020617),
          paperColor: Color(0xFFFFFFFF),
          paperBorder: Color(0xFFE2E8F0),
          inkPrimary: Color(0xFF0F172A),
          inkSecondary: Color(0xFF475569),
          ruleColor: Color(0xFFCBD5E1),
          badgeBg: Color(0xFFDC2626),
          badgeFg: Color(0xFFFFFFFF),
          isDark: false,
          hasPaperGrain: false,
          useSerif: false,
        );
      case 'dark_breaking':
        return const _ThemePalette(
          backdropTop: Color(0xFF020617),
          backdropBottom: Color(0xFF090D16),
          paperColor: Color(0xFF111827),
          paperBorder: Color(0xFF334155),
          inkPrimary: Color(0xFFF8FAFC),
          inkSecondary: Color(0xFF94A3B8),
          ruleColor: Color(0xFF334155),
          badgeBg: Color(0xFFEF4444),
          badgeFg: Color(0xFFFFFFFF),
          isDark: true,
          hasPaperGrain: false,
          useSerif: false,
        );
      case 'vintage_archive':
        return const _ThemePalette(
          backdropTop: Color(0xFF1C1612),
          backdropBottom: Color(0xFF0D0A08),
          paperColor: Color(0xFFEBDCC2),
          paperBorder: Color(0xFFC4AF8B),
          inkPrimary: Color(0xFF231810),
          inkSecondary: Color(0xFF5C4B3B),
          ruleColor: Color(0xFF8C775E),
          badgeBg: Color(0xFF7C2D12),
          badgeFg: Color(0xFFFEF3C7),
          isDark: false,
          hasPaperGrain: true,
          useSerif: true,
        );
      case 'urdu_akhbar':
        return const _ThemePalette(
          backdropTop: Color(0xFF111827),
          backdropBottom: Color(0xFF030712),
          paperColor: Color(0xFFF8F4EA),
          paperBorder: Color(0xFFD6CEBE),
          inkPrimary: Color(0xFF111111),
          inkSecondary: Color(0xFF4B5563),
          ruleColor: Color(0xFF1F2937),
          badgeBg: Color(0xFF047857),
          badgeFg: Color(0xFFFFFFFF),
          isDark: false,
          hasPaperGrain: true,
          useSerif: false,
        );
      case 'classic_newspaper':
      default:
        return const _ThemePalette(
          backdropTop: Color(0xFF18181B),
          backdropBottom: Color(0xFF09090B),
          paperColor: Color(0xFFF5F1E6),
          paperBorder: Color(0xFFD6CFC0),
          inkPrimary: Color(0xFF141414),
          inkSecondary: Color(0xFF52525B),
          ruleColor: Color(0xFF27272A),
          badgeBg: Color(0xFFB91C1C),
          badgeFg: Color(0xFFFFFFFF),
          isDark: false,
          hasPaperGrain: true,
          useSerif: true,
        );
    }
  }
}

class _HighlightRectItem {
  final Rect rect;
  final bool isRtl;
  const _HighlightRectItem(this.rect, this.isRtl);
}

/// Shared Skia/Canvas painter used BOTH for the live interactive preview in the
/// Editing Tab AND for crisp 1080p/4K frame-by-frame video export!
class NewsArticleHighlightPainter extends CustomPainter {
  final NewsArticleHighlightConfig config;

  /// Normalized timeline progress in [0.0, 1.0].
  final double progress;

  const NewsArticleHighlightPainter({
    required this.config,
    required this.progress,
  });

  double _easeOutCubic(double t) {
    final c = t.clamp(0.0, 1.0);
    final inv = 1.0 - c;
    return 1.0 - inv * inv * inv;
  }

  double _easeInOutCubic(double t) {
    final c = t.clamp(0.0, 1.0);
    return c < 0.5 ? 4 * c * c * c : 1 - math.pow(-2 * c + 2, 3) / 2;
  }

  /// Finds all character ranges of [phrases] inside [fullText] (case-insensitive).
  List<(int, int)> _findMatches(String fullText, List<String> phrases) {
    if (fullText.isEmpty || phrases.isEmpty) return const [];
    final lowerFull = fullText.toLowerCase();
    final ranges = <(int, int)>[];
    for (final raw in phrases) {
      final needle = raw.trim();
      if (needle.isEmpty) continue;
      final lowerNeedle = needle.toLowerCase();
      var startSearch = 0;
      while (true) {
        final idx = lowerFull.indexOf(lowerNeedle, startSearch);
        if (idx < 0) break;
        ranges.add((idx, idx + needle.length));
        startSearch = idx + needle.length;
      }
    }
    ranges.sort((a, b) => a.$1.compareTo(b.$1));
    return ranges;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final palette = _ThemePalette.forTheme(config.theme);
    final isRtl = config.isRtl;
    final textDir = isRtl ? TextDirection.rtl : TextDirection.ltr;
    final isPortrait = size.height > size.width * 1.1;
    final isSquare = (size.width - size.height).abs() < size.width * 0.15;

    // 1. Studio Backdrop with subtle spotlight vignette
    final bgPaint = Paint()
      ..shader = ui.Gradient.radial(
        Offset(size.width * 0.5, size.height * 0.45),
        size.longestSide * 0.78,
        [palette.backdropTop, palette.backdropBottom],
      );
    canvas.drawRect(Offset.zero & size, bgPaint);

    // Subtle decorative studio grid / paper desk lines
    final gridPaint = Paint()
      ..color = Colors.white.withAlpha(7)
      ..strokeWidth = math.max(1.0, size.width / 1600.0);
    final gridStep = size.width / 18.0;
    for (double x = gridStep; x < size.width; x += gridStep) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = gridStep; y < size.height; y += gridStep) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // 2. Compute Article Card Geometry in logical canvas space
    final cardW = isPortrait
        ? size.width * 0.88
        : (isSquare ? size.width * 0.82 : size.width * 0.72);
    final cardH = isPortrait
        ? size.height * 0.72
        : (isSquare ? size.height * 0.80 : size.height * 0.82);
    final cardLeft = (size.width - cardW) * 0.5;
    final cardTop = (size.height - cardH) * 0.5;
    final cardRect = Rect.fromLTWH(cardLeft, cardTop, cardW, cardH);
    final padX = cardW * 0.075;
    final padY = cardH * 0.065;
    final contentW = cardW - padX * 2;

    // Scale typography cleanly for any preview/export resolution
    final scale = cardW / 1280.0;
    final serifFamily = palette.useSerif ? 'Georgia' : 'Segoe UI';
    final bodyFamily = isRtl ? 'Segoe UI' : (palette.useSerif ? 'Georgia' : 'Segoe UI');

    // Pre-layout Headline & Body so we know exact highlight box positions for camera focus!
    final mastheadH = 66.0 * scale;
    final metaH = 38.0 * scale;
    final headlineTop = cardTop + padY + mastheadH + metaH + 22.0 * scale;

    final headlineText = config.headline.trim().isEmpty
        ? 'Breaking News Report'
        : config.headline.trim();
    final bodyText = config.bodyText.trim();

    final headlineStyle = TextStyle(
      fontFamily: bodyFamily,
      fontSize: (isPortrait ? 52.0 : 48.0) * scale,
      fontWeight: FontWeight.w900,
      height: isRtl ? 1.45 : 1.18,
      color: palette.inkPrimary,
      letterSpacing: isRtl ? 0.0 : -0.6 * scale,
    );
    final headlineTp = TextPainter(
      text: TextSpan(text: headlineText, style: headlineStyle),
      textDirection: textDir,
      textAlign: isRtl ? TextAlign.right : TextAlign.left,
      maxLines: 4,
      ellipsis: '...',
    )..layout(maxWidth: contentW);

    final bodyTop = headlineTop + headlineTp.height + 28.0 * scale;
    final maxBodyHeight = (cardRect.bottom - padY - bodyTop).clamp(60.0, cardH);
    final bodyFontSize = (isPortrait ? 31.0 : 28.0) * scale;
    final bodyStyle = TextStyle(
      fontFamily: bodyFamily,
      fontSize: bodyFontSize,
      fontWeight: FontWeight.w400,
      height: isRtl ? 1.65 : 1.52,
      color: palette.inkPrimary.withAlpha(232),
    );
    final bodyTp = TextPainter(
      text: TextSpan(text: bodyText, style: bodyStyle),
      textDirection: textDir,
      textAlign: isRtl ? TextAlign.right : TextAlign.left,
      maxLines: math.max(3, (maxBodyHeight / (bodyFontSize * (isRtl ? 1.65 : 1.52))).floor()),
      ellipsis: '...',
    )..layout(maxWidth: contentW);

    // Collect exact bounding boxes for highlighted phrases in Headline and Body
    final highlightBoxes = <_HighlightRectItem>[];
    final phrases = config.highlightPhrases
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    void collectBoxes(
      TextPainter tp,
      String text,
      Offset origin,
      List<(int, int)> ranges,
    ) {
      for (final (start, end) in ranges) {
        final safeStart = start.clamp(0, text.length);
        final safeEnd = end.clamp(safeStart, text.length);
        if (safeEnd <= safeStart) continue;
        final boxes = tp.getBoxesForSelection(
          TextSelection(baseOffset: safeStart, extentOffset: safeEnd),
        );
        for (final b in boxes) {
          if (b.right - b.left < 2.0) continue;
          final r = Rect.fromLTRB(
            origin.dx + b.left - 6.0 * scale,
            origin.dy + b.top - 2.0 * scale,
            origin.dx + b.right + 6.0 * scale,
            origin.dy + b.bottom + 3.0 * scale,
          );
          highlightBoxes.add(
            _HighlightRectItem(r, b.direction == TextDirection.rtl || isRtl),
          );
        }
      }
    }

    final headlineOrigin = Offset(cardLeft + padX, headlineTop);
    final bodyOrigin = Offset(cardLeft + padX, bodyTop);

    final headMatches = _findMatches(headlineText, phrases);
    final bodyMatches = _findMatches(bodyText, phrases);

    collectBoxes(headlineTp, headlineText, headlineOrigin, headMatches);
    collectBoxes(bodyTp, bodyText, bodyOrigin, bodyMatches);

    // Fallback: if user typed a phrase not verbatim in text, highlight the entire headline!
    if (highlightBoxes.isEmpty && headlineText.isNotEmpty) {
      collectBoxes(
        headlineTp,
        headlineText,
        headlineOrigin,
        [(0, headlineText.length)],
      );
    }

    // Compute focus center of highlighted region for camera zoom/pan
    Offset focusCenter = cardRect.center;
    if (highlightBoxes.isNotEmpty) {
      var union = highlightBoxes.first.rect;
      for (final item in highlightBoxes.skip(1)) {
        union = union.expandToInclude(item.rect);
      }
      focusCenter = union.center;
    }

    // 3. Camera Motion & 3D Perspective Transform
    final introT = _easeOutCubic((progress / 0.18).clamp(0.0, 1.0));
    final highlightT = ((progress - 0.18) / 0.50).clamp(0.0, 1.0);
    final cameraT = _easeInOutCubic(((progress - 0.06) / 0.78).clamp(0.0, 1.0));

    canvas.save();
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;

    final m = Matrix4.identity();
    m.translate(cx, cy);

    if (config.cameraStyle == 'cinematic_3d_zoom') {
      m.setEntry(3, 2, 0.00055);
      final rotX = ui.lerpDouble(0.11, 0.02, cameraT)!;
      final rotY = ui.lerpDouble(isRtl ? 0.10 : -0.10, isRtl ? -0.02 : 0.02, cameraT)!;
      final rotZ = ui.lerpDouble(isRtl ? 0.018 : -0.018, 0.0, cameraT)!;
      final zoom = ui.lerpDouble(0.92, 1.16, cameraT)! * ui.lerpDouble(0.95, 1.0, introT)!;
      final panX = ui.lerpDouble(0.0, (cx - focusCenter.dx) * 0.28, cameraT)!;
      final panY = ui.lerpDouble((1.0 - introT) * size.height * 0.06, (cy - focusCenter.dy) * 0.36, cameraT)!;
      m.translate(panX, panY);
      m.rotateX(rotX);
      m.rotateY(rotY);
      m.rotateZ(rotZ);
      m.scale(zoom, zoom);
    } else if (config.cameraStyle == 'smooth_zoom_focus') {
      final zoom = ui.lerpDouble(0.96, 1.18, cameraT)!;
      final panX = ui.lerpDouble(0.0, (cx - focusCenter.dx) * 0.32, cameraT)!;
      final panY = ui.lerpDouble((1.0 - introT) * size.height * 0.04, (cy - focusCenter.dy) * 0.42, cameraT)!;
      m.translate(panX, panY);
      m.scale(zoom, zoom);
    } else if (config.cameraStyle == 'gentle_pan') {
      final zoom = ui.lerpDouble(1.0, 1.08, cameraT)!;
      final panX = ui.lerpDouble(isRtl ? -size.width * 0.02 : size.width * 0.02, 0.0, cameraT)!;
      final panY = ui.lerpDouble(size.height * 0.025, (cy - focusCenter.dy) * 0.20, cameraT)!;
      m.translate(panX, panY);
      m.scale(zoom, zoom);
    } else {
      // static_clean (subtle entrance pop only)
      final zoom = ui.lerpDouble(0.97, 1.0, introT)!;
      m.scale(zoom, zoom);
    }

    m.translate(-cx, -cy);
    canvas.transform(m.storage);

    // 4. Draw Paper Card Shadow + Card Base
    final rrect = RRect.fromRectAndRadius(
      cardRect,
      Radius.circular(palette.hasPaperGrain ? 6.0 * scale : 18.0 * scale),
    );
    canvas.drawShadow(
      Path()..addRRect(rrect),
      Colors.black.withAlpha(210),
      32.0 * scale,
      true,
    );

    final paperPaint = Paint()..color = palette.paperColor;
    canvas.drawRRect(rrect, paperPaint);

    // Subtle aged paper grain / vintage fiber texture
    if (palette.hasPaperGrain) {
      canvas.save();
      canvas.clipRRect(rrect);
      final rng = math.Random(42);
      final grainPaint = Paint();
      for (var i = 0; i < 240; i++) {
        final gx = cardLeft + rng.nextDouble() * cardW;
        final gy = cardTop + rng.nextDouble() * cardH;
        final gr = (0.8 + rng.nextDouble() * 1.8) * scale;
        grainPaint.color = (i % 2 == 0 ? Colors.brown : Colors.black)
            .withAlpha(7 + rng.nextInt(10));
        canvas.drawCircle(Offset(gx, gy), gr, grainPaint);
      }
      // Subtle paper fold gradient near edges
      final edgeShade = Paint()
        ..shader = ui.Gradient.linear(
          cardRect.topLeft,
          cardRect.bottomRight,
          [
            Colors.white.withAlpha(18),
            Colors.transparent,
            Colors.brown.withAlpha(22),
          ],
          const [0.0, 0.55, 1.0],
        );
      canvas.drawRect(cardRect, edgeShade);
      canvas.restore();
    }

    // Crisp card border
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = palette.paperBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0 * scale,
    );

    // 5. Masthead (Newspaper / News Website Header)
    final mastTop = cardTop + padY;
    final mastName = config.sourceName.trim().isEmpty
        ? 'BREAKING NEWS'
        : config.sourceName.trim().toUpperCase();
    final mastTp = TextPainter(
      text: TextSpan(
        text: mastName,
        style: TextStyle(
          fontFamily: serifFamily,
          fontSize: 38.0 * scale,
          fontWeight: FontWeight.w900,
          letterSpacing: isRtl ? 0.0 : 3.2 * scale,
          color: palette.inkPrimary,
        ),
      ),
      textDirection: textDir,
      maxLines: 1,
      ellipsis: '...',
    )..layout(maxWidth: contentW * 0.65);

    final badgeLabel = config.categoryBadge.trim().isEmpty
        ? 'REPORT'
        : config.categoryBadge.trim().toUpperCase();
    final badgeTp = TextPainter(
      text: TextSpan(
        text: badgeLabel,
        style: TextStyle(
          fontFamily: 'Segoe UI',
          fontSize: 16.0 * scale,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2 * scale,
          color: palette.badgeFg,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: contentW * 0.32);

    final badgePadX = 14.0 * scale;
    final badgePadY = 7.0 * scale;
    final badgeW = badgeTp.width + badgePadX * 2;
    final badgeH = badgeTp.height + badgePadY * 2;

    if (isRtl) {
      mastTp.paint(canvas, Offset(cardRect.right - padX - mastTp.width, mastTop));
      final badgeRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(cardLeft + padX, mastTop + 6.0 * scale, badgeW, badgeH),
        Radius.circular(5.0 * scale),
      );
      canvas.drawRRect(badgeRect, Paint()..color = palette.badgeBg);
      badgeTp.paint(
        canvas,
        Offset(badgeRect.left + badgePadX, badgeRect.top + badgePadY),
      );
    } else {
      mastTp.paint(canvas, Offset(cardLeft + padX, mastTop));
      final badgeRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          cardRect.right - padX - badgeW,
          mastTop + 6.0 * scale,
          badgeW,
          badgeH,
        ),
        Radius.circular(5.0 * scale),
      );
      canvas.drawRRect(badgeRect, Paint()..color = palette.badgeBg);
      badgeTp.paint(
        canvas,
        Offset(badgeRect.left + badgePadX, badgeRect.top + badgePadY),
      );
    }

    // Double newspaper rule under masthead
    final ruleY = mastTop + mastheadH - 8.0 * scale;
    canvas.drawLine(
      Offset(cardLeft + padX, ruleY),
      Offset(cardRect.right - padX, ruleY),
      Paint()
        ..color = palette.ruleColor
        ..strokeWidth = 3.2 * scale,
    );
    canvas.drawLine(
      Offset(cardLeft + padX, ruleY + 6.0 * scale),
      Offset(cardRect.right - padX, ruleY + 6.0 * scale),
      Paint()
        ..color = palette.ruleColor.withAlpha(150)
        ..strokeWidth = 1.2 * scale,
    );

    // Date & Byline row
    final metaLine = config.authorText.trim().isNotEmpty
        ? '${config.effectiveDateText}   •   ${config.authorText.trim()}'
        : config.effectiveDateText;
    final metaTp = TextPainter(
      text: TextSpan(
        text: metaLine,
        style: TextStyle(
          fontFamily: 'Segoe UI',
          fontSize: 18.0 * scale,
          fontWeight: FontWeight.w600,
          color: palette.inkSecondary,
        ),
      ),
      textDirection: textDir,
      maxLines: 1,
      ellipsis: '...',
    )..layout(maxWidth: contentW);
    final metaY = ruleY + 14.0 * scale;
    metaTp.paint(
      canvas,
      Offset(
        isRtl ? cardRect.right - padX - metaTp.width : cardLeft + padX,
        metaY,
      ),
    );

    // 6. Draw Animated Highlighter Marker Sweeps BEHIND the text (so text stays 100% razor sharp!)
    final hlColor = config.highlightColor;
    if (highlightBoxes.isNotEmpty && highlightT > 0.0) {
      final totalLines = highlightBoxes.length;
      final sweepProg = _easeInOutCubic(highlightT) * totalLines;

      for (var i = 0; i < totalLines; i++) {
        final lineProg = (sweepProg - i).clamp(0.0, 1.0);
        if (lineProg <= 0.0) continue;
        final item = highlightBoxes[i];
        final fullR = item.rect;
        final drawW = fullR.width * lineProg;
        final activeRect = item.isRtl
            ? Rect.fromLTRB(fullR.right - drawW, fullR.top, fullR.right, fullR.bottom)
            : Rect.fromLTRB(fullR.left, fullR.top, fullR.left + drawW, fullR.bottom);

        final hlRRect = RRect.fromRectAndRadius(
          activeRect,
          Radius.circular(5.0 * scale),
        );

        // Soft glow for dark theme, crisp translucent marker ink for paper themes
        if (palette.isDark) {
          canvas.drawRRect(
            hlRRect,
            Paint()
              ..color = hlColor.withAlpha(75)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, 10.0 * scale),
          );
          canvas.drawRRect(
            hlRRect,
            Paint()..color = hlColor.withAlpha(110),
          );
        } else {
          // Layered realistic highlighter stroke (slightly richer top/bottom edge)
          canvas.drawRRect(
            hlRRect,
            Paint()..color = hlColor.withAlpha(195),
          );
          // Subtle bottom ink pooling accent line
          final inkBar = Rect.fromLTWH(
            activeRect.left + 2.0 * scale,
            activeRect.bottom - 3.5 * scale,
            math.max(0.0, activeRect.width - 4.0 * scale),
            3.0 * scale,
          );
          canvas.drawRect(
            inkBar,
            Paint()..color = hlColor.withAlpha(240),
          );
        }

        // Moving marker tip glint while actively sweeping this line
        if (lineProg > 0.02 && lineProg < 0.98) {
          final tipX = item.isRtl ? activeRect.left : activeRect.right;
          canvas.drawLine(
            Offset(tipX, activeRect.top + 2.0 * scale),
            Offset(tipX, activeRect.bottom - 2.0 * scale),
            Paint()
              ..color = Colors.white.withAlpha(180)
              ..strokeWidth = 3.0 * scale
              ..strokeCap = StrokeCap.round,
          );
        }
      }
    }

    // 7. Paint Headline & Body Text cleanly on top of the highlighter ink
    headlineTp.paint(canvas, headlineOrigin);
    if (bodyText.isNotEmpty) {
      bodyTp.paint(canvas, bodyOrigin);
    }

    // 8. Optional subtle spotlight dim outside the highlighted area so the highlighted line pops!
    if (config.dimUnselected && highlightBoxes.isNotEmpty && highlightT > 0.15) {
      final dimAlpha =
          (_easeOutCubic(((highlightT - 0.15) / 0.55).clamp(0.0, 1.0)) *
                  (palette.isDark ? 70 : 48))
              .round();
      if (dimAlpha > 0) {
        var union = highlightBoxes.first.rect;
        for (final item in highlightBoxes.skip(1)) {
          union = union.expandToInclude(item.rect);
        }
        final focusHole = union.inflate(18.0 * scale);
        final dimPath = Path()
          ..fillType = PathFillType.evenOdd
          ..addRRect(rrect)
          ..addRRect(
            RRect.fromRectAndRadius(focusHole, Radius.circular(10.0 * scale)),
          );
        canvas.drawPath(
          dimPath,
          Paint()..color = Colors.black.withAlpha(dimAlpha),
        );
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant NewsArticleHighlightPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.config != config;
  }
}

/// Service that fetches news article text from URLs and renders HD MP4 clips
/// with animated highlighter marker sweep + optional marker SFX via FFmpeg.
class NewsArticleHighlightService {
  NewsArticleHighlightService._();

  static const List<({String id, String label, Color swatch})> themes = [
    (id: 'classic_newspaper', label: 'Newspaper', swatch: Color(0xFFF5F1E6)),
    (id: 'modern_web', label: 'Web News', swatch: Color(0xFFFFFFFF)),
    (id: 'dark_breaking', label: 'Dark Vox', swatch: Color(0xFF111827)),
    (id: 'vintage_archive', label: 'Vintage', swatch: Color(0xFFEBDCC2)),
    (id: 'urdu_akhbar', label: 'Urdu Akhbar', swatch: Color(0xFF047857)),
  ];

  static const List<({String id, String label, String hex})> highlightColors = [
    (id: 'yellow', label: 'Yellow', hex: '#FACC15'),
    (id: 'red', label: 'Red', hex: '#FB7185'),
    (id: 'green', label: 'Green', hex: '#4ADE80'),
    (id: 'cyan', label: 'Cyan', hex: '#38BDF8'),
    (id: 'orange', label: 'Orange', hex: '#FB923C'),
  ];

  static const List<({String id, String label})> cameraStyles = [
    (id: 'cinematic_3d_zoom', label: '3D Zoom'),
    (id: 'smooth_zoom_focus', label: 'Focus Zoom'),
    (id: 'gentle_pan', label: 'Gentle Pan'),
    (id: 'static_clean', label: 'Static Clean'),
  ];

  /// Fetches a webpage and extracts Source Name, Headline, Date, and clean Body paragraphs.
  static Future<FetchedNewsArticle> fetchArticleFromUrl(String rawUrl) async {
    var url = rawUrl.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) {
      throw Exception('Please enter a valid news article URL.');
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent =
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';
    try {
      final req = await client.getUrl(uri);
      req.headers.set('Accept', 'text/html,application/xhtml+xml,*/*');
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 400) {
        throw Exception('Could not load article (HTTP ${res.statusCode}).');
      }
      final html = await res.transform(const Utf8Decoder(allowMalformed: true)).join();

      String metaContent(String nameOrProp) {
        final r1 = RegExp(
          '<meta[^>]+(?:property|name)=["\']${RegExp.escape(nameOrProp)}["\'][^>]+content=["\']([^"\']+)["\']',
          caseSensitive: false,
        );
        final m1 = r1.firstMatch(html);
        if (m1 != null) return _decodeHtmlEntities(m1.group(1)!).trim();
        final r2 = RegExp(
          '<meta[^>]+content=["\']([^"\']+)["\'][^>]+(?:property|name)=["\']${RegExp.escape(nameOrProp)}["\']',
          caseSensitive: false,
        );
        final m2 = r2.firstMatch(html);
        if (m2 != null) return _decodeHtmlEntities(m2.group(1)!).trim();
        return '';
      }

      // Source name
      var source = metaContent('og:site_name');
      if (source.isEmpty) {
        final hostParts = uri.host.replaceFirst(RegExp(r'^www\.'), '').split('.');
        source = hostParts.isNotEmpty ? hostParts.first.toUpperCase() : 'NEWS';
      }

      // Headline
      var headline = metaContent('og:title');
      if (headline.isEmpty) {
        final h1 = RegExp(r'<h1[^>]*>([\s\S]*?)</h1>', caseSensitive: false).firstMatch(html);
        if (h1 != null) headline = _stripHtml(h1.group(1)!);
      }
      if (headline.isEmpty) {
        final title = RegExp(r'<title[^>]*>([\s\S]*?)</title>', caseSensitive: false).firstMatch(html);
        if (title != null) headline = _stripHtml(title.group(1)!);
      }

      // Date
      var dateStr = metaContent('article:published_time');
      if (dateStr.isEmpty) dateStr = metaContent('pubdate');
      if (dateStr.length >= 10) {
        dateStr = dateStr.substring(0, 10);
      }

      // Clean body paragraphs (prefer <article> or <main> if present)
      var scope = html;
      final artMatch = RegExp(r'<article[^>]*>([\s\S]*?)</article>', caseSensitive: false).firstMatch(html);
      if (artMatch != null && artMatch.group(1)!.length > 200) {
        scope = artMatch.group(1)!;
      }
      scope = scope
          .replaceAll(RegExp(r'<script[^>]*>[\s\S]*?</script>', caseSensitive: false), ' ')
          .replaceAll(RegExp(r'<style[^>]*>[\s\S]*?</style>', caseSensitive: false), ' ')
          .replaceAll(RegExp(r'<nav[^>]*>[\s\S]*?</nav>', caseSensitive: false), ' ');

      final pMatches = RegExp(r'<p[^>]*>([\s\S]*?)</p>', caseSensitive: false).allMatches(scope);
      final paragraphs = <String>[];
      for (final m in pMatches) {
        final txt = _stripHtml(m.group(1)!);
        if (txt.length >= 45) {
          paragraphs.add(txt);
          if (paragraphs.length >= 5) break;
        }
      }

      var body = paragraphs.join('\n\n');
      if (body.isEmpty) {
        body = metaContent('og:description');
      }
      if (body.isEmpty) {
        body = metaContent('description');
      }

      if (headline.isEmpty && body.isEmpty) {
        throw Exception('Could not extract readable article text from that URL.');
      }

      return FetchedNewsArticle(
        sourceName: source,
        headline: headline.isEmpty ? 'News Report' : headline,
        bodyText: body,
        dateText: dateStr,
      );
    } finally {
      client.close(force: true);
    }
  }

  static String _stripHtml(String raw) {
    final noTags = raw.replaceAll(RegExp(r'<[^>]+>'), ' ');
    return _decodeHtmlEntities(noTags).replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&mdash;', '—')
        .replaceAll('&ndash;', '–')
        .replaceAll('&lsquo;', '‘')
        .replaceAll('&rsquo;', '’')
        .replaceAll('&ldquo;', '“')
        .replaceAll('&rdquo;', '”');
  }

  /// Renders the animated News Article Highlighter clip directly to an H.264 MP4
  /// by streaming Skia RGBA frames to FFmpeg stdin (zero external dependencies!).
  static Future<String> renderVideo({
    required NewsArticleHighlightConfig config,
    void Function(String status, double progress)? onProgress,
  }) async {
    final (outW, outH) = config.outputDimensions;
    final fps = config.fps.clamp(24, 60);
    final duration = config.durationSec.clamp(2.5, 15.0);
    final totalFrames = math.max(24, (duration * fps).round());

    final outDir = Directory(p.join(Directory.systemTemp.path, 'ffmpeg_studio_news_highlights'));
    await outDir.create(recursive: true);
    final outPath = p.join(
      outDir.path,
      'news_highlight_${DateTime.now().millisecondsSinceEpoch}.mp4',
    );

    final ffmpeg = FFmpegService.ffmpegPath;
    final args = <String>[
      '-y',
      '-f',
      'rawvideo',
      '-pixel_format',
      'rgba',
      '-video_size',
      '${outW}x$outH',
      '-framerate',
      '$fps',
      '-i',
      'pipe:0',
    ];

    if (config.includeMarkerSfx) {
      // Synthesize a subtle realistic highlighter-marker sweep + paper whoosh SFX
      // timed to the highlight sweep window (18%..68% of clip duration).
      final hlStart = (duration * 0.18).toStringAsFixed(2);
      final hlDur = (duration * 0.42).clamp(0.4, 3.0).toStringAsFixed(2);
      final filterAudio =
          'anoisesrc=d=$hlDur:c=pink:a=0.12,'
          'bandpass=f=1850:width_type=q:w=1.6,'
          'afade=t=in:st=0:d=0.08,'
          'afade=t=out:st=${(double.parse(hlDur) - 0.12).clamp(0.1, 2.8).toStringAsFixed(2)}:d=0.12,'
          'adelay=${(double.parse(hlStart) * 1000).round()}|${(double.parse(hlStart) * 1000).round()},'
          'apad=whole_dur=${duration.toStringAsFixed(2)}';
      args.addAll([
        '-f',
        'lavfi',
        '-i',
        filterAudio,
      ]);
    }

    args.addAll([
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '18',
      '-pix_fmt',
      'yuv420p',
      '-movflags',
      '+faststart',
    ]);

    if (config.includeMarkerSfx) {
      args.addAll(['-c:a', 'aac', '-b:a', '128k', '-shortest']);
    }

    args.add(outPath);

    onProgress?.call('Starting News Article Highlighter render (${outW}x$outH @ ${fps}fps)...', 0.03);

    final proc = await Process.start(ffmpeg, args);
    final stderrBuf = StringBuffer();
    proc.stderr.transform(utf8.decoder).listen(stderrBuf.write);

    try {
      for (var i = 0; i < totalFrames; i++) {
        if (FFmpegService.isCancelRequested) {
          proc.kill();
          throw Exception('Render cancelled.');
        }

        final t = totalFrames <= 1 ? 1.0 : i / (totalFrames - 1);
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(
          recorder,
          Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        );
        final painter = NewsArticleHighlightPainter(
          config: config,
          progress: t,
        );
        painter.paint(canvas, Size(outW.toDouble(), outH.toDouble()));
        final picture = recorder.endRecording();
        final img = await picture.toImage(outW, outH);
        final byteData = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        img.dispose();
        picture.dispose();

        if (byteData == null) {
          throw StateError('Failed to rasterize frame $i.');
        }

        final bytes = Uint8List.view(
          byteData.buffer,
          byteData.offsetInBytes,
          byteData.lengthInBytes,
        );
        proc.stdin.add(bytes);
        // Yield every few frames so UI stays responsive and stdin flushes smoothly
        if (i % 4 == 0) {
          await proc.stdin.flush();
          final pct = 0.05 + 0.88 * (i / totalFrames);
          onProgress?.call(
            'Rendering News Highlight frame ${i + 1}/$totalFrames...',
            pct,
          );
        }
      }

      await proc.stdin.flush();
      await proc.stdin.close();

      onProgress?.call('Finalizing MP4 video...', 0.96);
      final exitCode = await proc.exitCode;
      if (exitCode != 0 || !File(outPath).existsSync()) {
        throw Exception('FFmpeg encode failed (code $exitCode): ${stderrBuf.toString()}');
      }

      onProgress?.call('News Article Highlight ready: ${p.basename(outPath)}', 1.0);
      return outPath;
    } catch (e) {
      try {
        proc.kill();
      } catch (_) {}
      rethrow;
    }
  }
}
