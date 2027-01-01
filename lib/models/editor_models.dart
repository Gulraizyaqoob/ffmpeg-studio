import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path/path.dart' as p;
import '../services/ffmpeg_service.dart';

typedef JsonMap = Map<String, dynamic>;

class VideoClipItem {
  final String id;
  String path;
  String name;
  double startSec;
  double trimStartSec;
  double durationSec;
  double sourceDurationSec;
  bool hasAudio;
  bool isAudioLinked;
  bool isAudioMuted;
  double scale;
  double rotation; // degrees (-180 to 180)
  double xPos; // 0.0 to 1.0 (0.5 = center)
  double yPos; // 0.0 to 1.0 (0.5 = center)
  double opacity; // 0.0 to 1.0
  double volume; // 0.0 to 3.0
  double speed; // 0.25 to 4.0
  double fadeInSec; // Audio fade-in seconds
  double fadeOutSec; // Audio fade-out seconds

  VideoClipItem({
    required this.id,
    required this.path,
    required this.name,
    this.startSec = 0.0,
    this.trimStartSec = 0.0,
    required this.durationSec,
    required this.sourceDurationSec,
    this.hasAudio = true,
    this.isAudioLinked = true,
    this.isAudioMuted = false,
    this.scale = 1.0,
    this.rotation = 0.0,
    this.xPos = 0.5,
    this.yPos = 0.5,
    this.opacity = 1.0,
    this.volume = 1.0,
    this.speed = 1.0,
    this.fadeInSec = 0.0,
    this.fadeOutSec = 0.0,
  });

  double get endSec => startSec + durationSec;

  VideoClipItem copy({String? newId, double? newStartSec}) => VideoClipItem(
        id: newId ?? id,
        path: path,
        name: name,
        startSec: newStartSec ?? startSec,
        trimStartSec: trimStartSec,
        durationSec: durationSec,
        sourceDurationSec: sourceDurationSec,
        hasAudio: hasAudio,
        isAudioLinked: isAudioLinked,
        isAudioMuted: isAudioMuted,
        scale: scale,
        rotation: rotation,
        xPos: xPos,
        yPos: yPos,
        opacity: opacity,
        volume: volume,
        speed: speed,
        fadeInSec: fadeInSec,
        fadeOutSec: fadeOutSec,
      );

  JsonMap toJson() => {
        'id': id,
        'path': path,
        'name': name,
        'startSec': startSec,
        'trimStartSec': trimStartSec,
        'durationSec': durationSec,
        'sourceDurationSec': sourceDurationSec,
        'hasAudio': hasAudio,
        'isAudioLinked': isAudioLinked,
        'isAudioMuted': isAudioMuted,
        'scale': scale,
        'rotation': rotation,
        'xPos': xPos,
        'yPos': yPos,
        'opacity': opacity,
        'volume': volume,
        'speed': speed,
        'fadeInSec': fadeInSec,
        'fadeOutSec': fadeOutSec,
      };

  factory VideoClipItem.fromJson(JsonMap j) => VideoClipItem(
        id: j['id'] ?? DateTime.now().microsecondsSinceEpoch.toString(),
        path: j['path'] ?? '',
        name: j['name'] ?? 'Clip',
        startSec: (j['startSec'] ?? 0.0).toDouble(),
        trimStartSec: (j['trimStartSec'] ?? 0.0).toDouble(),
        durationSec: (j['durationSec'] ?? 10.0).toDouble(),
        sourceDurationSec: (j['sourceDurationSec'] ?? 10.0).toDouble(),
        hasAudio: j['hasAudio'] ?? true,
        isAudioLinked: j['isAudioLinked'] ?? true,
        isAudioMuted: j['isAudioMuted'] ?? false,
        scale: (j['scale'] ?? 1.0).toDouble(),
        rotation: (j['rotation'] ?? 0.0).toDouble(),
        xPos: (j['xPos'] ?? 0.5).toDouble(),
        yPos: (j['yPos'] ?? 0.5).toDouble(),
        opacity: (j['opacity'] ?? 1.0).toDouble(),
        volume: (j['volume'] ?? 1.0).toDouble(),
        speed: (j['speed'] ?? 1.0).toDouble(),
        fadeInSec: (j['fadeInSec'] ?? 0.0).toDouble(),
        fadeOutSec: (j['fadeOutSec'] ?? 0.0).toDouble(),
      );
}

class LayerStyle {
  double scale;
  double rotation;
  double opacity;
  double fadeInSec;
  double fadeOutSec;
  double anchorX;
  double anchorY;

  // Premiere Pro Text Formatting & Typography
  bool isItalic;
  bool isUnderline;
  bool isRtl;
  String verticalAlign; // 'top', 'middle', 'bottom'

  // Appearance: Fill, Stroke, Background Box, Drop Shadow
  bool hasFill;
  bool hasStroke;
  String strokeColor; // #RRGGBB
  double strokeWidth; // px
  bool hasBackground;
  String bgColor; // #RRGGBB
  double bgPaddingH;
  double bgPaddingV;
  double bgCornerRadius;
  bool hasShadow;
  String shadowColor; // #RRGGBB
  double shadowBlur;
  double shadowOffsetX;
  double shadowOffsetY;
  double shadowOpacity;

  // Motion Text Animation & Scrolling News Ticker (پٹی) Properties
  String textAnimId; // 'none' or preset ID from TextMotionLibrary (270+ presets)
  String motionTemplateId;
  String motionLayout;
  String motionPrimitive;
  String motionFontFamily;
  String motionEasing;
  bool motionCounterEnabled;
  double motionCounterStart;
  double motionCounterEnd;
  String motionCounterPrefix;
  String motionCounterSuffix;
  String textSubtitle; // Optional 2nd line (Lower Third, Name Card, Chapter, Outro)
  String textBadge; // Optional badge label ('BREAKING', 'تازہ ترین', 'CH 01', 'LIVE')
  String accentColor; // Primary accent color (#RRGGBB)
  String accentColor2; // Secondary gradient accent color (#RRGGBB)
  double animSpeed; // 0.4 .. 2.5
  double animInSec; // Entrance duration in seconds
  double animOutSec; // Exit duration in seconds
  bool tickerEnabled; // True when scrolling news ticker strip (پٹی) is active
  String tickerDirection; // 'auto' | 'rtl' (Right->Left) | 'ltr' (Left->Right)
  double tickerSpeed; // Scroll speed px/sec on 1080p canvas
  double tickerHeight; // Strip height px on 1080p canvas
  String tickerPosition; // 'bottom' | 'top' | 'custom'
  String tickerSeparator; // Separator between repeated ticker loops

  // Live-Editable Vector Sticker Properties (Properties Panel + Live Preview + Export)
  String stickerPresetId; // Non-empty when image layer is a live-editable Vector Sticker
  String stickerPrimaryText; // Line 1 (Big text, e.g. 'Instagram', 'SALE NOW')
  String stickerSecondaryText; // Line 2 (Small sub-text, e.g. '@YourHandle', 'BIG OFFER')
  String stickerBgColor1;
  String stickerBgColor2;
  String stickerTextColor;
  String stickerAccentColor;
  String stickerBorderColor;
  String stickerShape;
  String stickerIconKind;
  bool stickerIsRtl;

  // Audio-Reactive Spectrum Visualizer Properties (Audio Tab + Live Preview + Export)
  String spectrumPresetId; // Non-empty when shape layer is a live Audio Spectrum Visualizer
  String spectrumSourcePath; // Empty = Auto-link to V1/A1/A2 timeline audio, or specific file
  String spectrumColor1;
  String spectrumColor2;
  int spectrumBarCount; // 16..64
  double spectrumSensitivity; // 0.4..2.5
  double spectrumThickness; // 0.3..2.0
  double spectrumGlow; // 0.0..1.0
  bool spectrumMirror;

  LayerStyle({
    this.scale = 1.0,
    this.rotation = 0.0,
    this.opacity = 1.0,
    this.fadeInSec = 0.0,
    this.fadeOutSec = 0.0,
    this.anchorX = 0.0,
    this.anchorY = 0.0,
    this.isItalic = false,
    this.isUnderline = false,
    this.isRtl = false,
    this.verticalAlign = 'middle',
    this.hasFill = true,
    this.hasStroke = false,
    this.strokeColor = '#000000',
    this.strokeWidth = 3.0,
    this.hasBackground = true,
    this.bgColor = '#000000',
    this.bgPaddingH = 12.0,
    this.bgPaddingV = 6.0,
    this.bgCornerRadius = 6.0,
    this.hasShadow = false,
    this.shadowColor = '#000000',
    this.shadowBlur = 6.0,
    this.shadowOffsetX = 3.0,
    this.shadowOffsetY = 3.0,
    this.shadowOpacity = 0.75,
    this.textAnimId = 'none',
    this.motionTemplateId = '',
    this.motionLayout = '',
    this.motionPrimitive = '',
    this.motionFontFamily = '',
    this.motionEasing = 'linear',
    this.motionCounterEnabled = false,
    this.motionCounterStart = 0.0,
    this.motionCounterEnd = 100.0,
    this.motionCounterPrefix = '',
    this.motionCounterSuffix = '',
    this.textSubtitle = '',
    this.textBadge = '',
    this.accentColor = '#06B6D4',
    this.accentColor2 = '#8B5CF6',
    this.animSpeed = 1.0,
    this.animInSec = 0.65,
    this.animOutSec = 0.45,
    this.tickerEnabled = false,
    this.tickerDirection = 'auto',
    this.tickerSpeed = 165.0,
    this.tickerHeight = 74.0,
    this.tickerPosition = 'bottom',
    this.tickerSeparator = '   ✦   ',
    this.stickerPresetId = '',
    this.stickerPrimaryText = '',
    this.stickerSecondaryText = '',
    this.stickerBgColor1 = '#EF4444',
    this.stickerBgColor2 = '#B91C1C',
    this.stickerTextColor = '#FFFFFF',
    this.stickerAccentColor = '#FACC15',
    this.stickerBorderColor = '#FFFFFF',
    this.stickerShape = 'pill',
    this.stickerIconKind = 'none',
    this.stickerIsRtl = false,
    this.spectrumPresetId = '',
    this.spectrumSourcePath = '',
    this.spectrumColor1 = '#06B6D4',
    this.spectrumColor2 = '#A855F7',
    this.spectrumBarCount = 32,
    this.spectrumSensitivity = 1.15,
    this.spectrumThickness = 1.0,
    this.spectrumGlow = 0.55,
    this.spectrumMirror = true,
  });

  bool get hasMotionPreset =>
      tickerEnabled || (textAnimId.isNotEmpty && textAnimId != 'none');

  bool get isEditableSticker => stickerPresetId.isNotEmpty;

  bool get isAudioSpectrum => spectrumPresetId.isNotEmpty;

  LayerStyle copy() => LayerStyle(
        scale: scale,
        rotation: rotation,
        opacity: opacity,
        fadeInSec: fadeInSec,
        fadeOutSec: fadeOutSec,
        anchorX: anchorX,
        anchorY: anchorY,
        isItalic: isItalic,
        isUnderline: isUnderline,
        isRtl: isRtl,
        verticalAlign: verticalAlign,
        hasFill: hasFill,
        hasStroke: hasStroke,
        strokeColor: strokeColor,
        strokeWidth: strokeWidth,
        hasBackground: hasBackground,
        bgColor: bgColor,
        bgPaddingH: bgPaddingH,
        bgPaddingV: bgPaddingV,
        bgCornerRadius: bgCornerRadius,
        hasShadow: hasShadow,
        shadowColor: shadowColor,
        shadowBlur: shadowBlur,
        shadowOffsetX: shadowOffsetX,
        shadowOffsetY: shadowOffsetY,
        shadowOpacity: shadowOpacity,
        textAnimId: textAnimId,
        motionTemplateId: motionTemplateId,
        motionLayout: motionLayout,
        motionPrimitive: motionPrimitive,
        motionFontFamily: motionFontFamily,
        motionEasing: motionEasing,
        motionCounterEnabled: motionCounterEnabled,
        motionCounterStart: motionCounterStart,
        motionCounterEnd: motionCounterEnd,
        motionCounterPrefix: motionCounterPrefix,
        motionCounterSuffix: motionCounterSuffix,
        textSubtitle: textSubtitle,
        textBadge: textBadge,
        accentColor: accentColor,
        accentColor2: accentColor2,
        animSpeed: animSpeed,
        animInSec: animInSec,
        animOutSec: animOutSec,
        tickerEnabled: tickerEnabled,
        tickerDirection: tickerDirection,
        tickerSpeed: tickerSpeed,
        tickerHeight: tickerHeight,
        tickerPosition: tickerPosition,
        tickerSeparator: tickerSeparator,
        stickerPresetId: stickerPresetId,
        stickerPrimaryText: stickerPrimaryText,
        stickerSecondaryText: stickerSecondaryText,
        stickerBgColor1: stickerBgColor1,
        stickerBgColor2: stickerBgColor2,
        stickerTextColor: stickerTextColor,
        stickerAccentColor: stickerAccentColor,
        stickerBorderColor: stickerBorderColor,
        stickerShape: stickerShape,
        stickerIconKind: stickerIconKind,
        stickerIsRtl: stickerIsRtl,
        spectrumPresetId: spectrumPresetId,
        spectrumSourcePath: spectrumSourcePath,
        spectrumColor1: spectrumColor1,
        spectrumColor2: spectrumColor2,
        spectrumBarCount: spectrumBarCount,
        spectrumSensitivity: spectrumSensitivity,
        spectrumThickness: spectrumThickness,
        spectrumGlow: spectrumGlow,
        spectrumMirror: spectrumMirror,
      );

  JsonMap toJson() => {
        'scale': scale,
        'rotation': rotation,
        'opacity': opacity,
        'fadeInSec': fadeInSec,
        'fadeOutSec': fadeOutSec,
        'anchorX': anchorX,
        'anchorY': anchorY,
        'isItalic': isItalic,
        'isUnderline': isUnderline,
        'isRtl': isRtl,
        'verticalAlign': verticalAlign,
        'hasFill': hasFill,
        'hasStroke': hasStroke,
        'strokeColor': strokeColor,
        'strokeWidth': strokeWidth,
        'hasBackground': hasBackground,
        'bgColor': bgColor,
        'bgPaddingH': bgPaddingH,
        'bgPaddingV': bgPaddingV,
        'bgCornerRadius': bgCornerRadius,
        'hasShadow': hasShadow,
        'shadowColor': shadowColor,
        'shadowBlur': shadowBlur,
        'shadowOffsetX': shadowOffsetX,
        'shadowOffsetY': shadowOffsetY,
        'shadowOpacity': shadowOpacity,
        'textAnimId': textAnimId,
        'motionTemplateId': motionTemplateId,
        'motionLayout': motionLayout,
        'motionPrimitive': motionPrimitive,
        'motionFontFamily': motionFontFamily,
        'motionEasing': motionEasing,
        'motionCounterEnabled': motionCounterEnabled,
        'motionCounterStart': motionCounterStart,
        'motionCounterEnd': motionCounterEnd,
        'motionCounterPrefix': motionCounterPrefix,
        'motionCounterSuffix': motionCounterSuffix,
        'textSubtitle': textSubtitle,
        'textBadge': textBadge,
        'accentColor': accentColor,
        'accentColor2': accentColor2,
        'animSpeed': animSpeed,
        'animInSec': animInSec,
        'animOutSec': animOutSec,
        'tickerEnabled': tickerEnabled,
        'tickerDirection': tickerDirection,
        'tickerSpeed': tickerSpeed,
        'tickerHeight': tickerHeight,
        'tickerPosition': tickerPosition,
        'tickerSeparator': tickerSeparator,
        'stickerPresetId': stickerPresetId,
        'stickerPrimaryText': stickerPrimaryText,
        'stickerSecondaryText': stickerSecondaryText,
        'stickerBgColor1': stickerBgColor1,
        'stickerBgColor2': stickerBgColor2,
        'stickerTextColor': stickerTextColor,
        'stickerAccentColor': stickerAccentColor,
        'stickerBorderColor': stickerBorderColor,
        'stickerShape': stickerShape,
        'stickerIconKind': stickerIconKind,
        'stickerIsRtl': stickerIsRtl,
        'spectrumPresetId': spectrumPresetId,
        'spectrumSourcePath': spectrumSourcePath,
        'spectrumColor1': spectrumColor1,
        'spectrumColor2': spectrumColor2,
        'spectrumBarCount': spectrumBarCount,
        'spectrumSensitivity': spectrumSensitivity,
        'spectrumThickness': spectrumThickness,
        'spectrumGlow': spectrumGlow,
        'spectrumMirror': spectrumMirror,
      };

  factory LayerStyle.fromJson(JsonMap j) => LayerStyle(
        scale: (j['scale'] ?? 1.0).toDouble(),
        rotation: (j['rotation'] ?? 0.0).toDouble(),
        opacity: (j['opacity'] ?? 1.0).toDouble(),
        fadeInSec: (j['fadeInSec'] ?? 0.0).toDouble(),
        fadeOutSec: (j['fadeOutSec'] ?? 0.0).toDouble(),
        anchorX: (j['anchorX'] ?? 0.0).toDouble(),
        anchorY: (j['anchorY'] ?? 0.0).toDouble(),
        isItalic: j['isItalic'] ?? false,
        isUnderline: j['isUnderline'] ?? false,
        isRtl: j['isRtl'] ?? false,
        verticalAlign: j['verticalAlign'] ?? 'middle',
        hasFill: j['hasFill'] ?? true,
        hasStroke: j['hasStroke'] ?? false,
        strokeColor: j['strokeColor'] ?? '#000000',
        strokeWidth: (j['strokeWidth'] ?? 3.0).toDouble(),
        hasBackground: j['hasBackground'] ?? true,
        bgColor: j['bgColor'] ?? '#000000',
        bgPaddingH: (j['bgPaddingH'] ?? 12.0).toDouble(),
        bgPaddingV: (j['bgPaddingV'] ?? 6.0).toDouble(),
        bgCornerRadius: (j['bgCornerRadius'] ?? 6.0).toDouble(),
        hasShadow: j['hasShadow'] ?? false,
        shadowColor: j['shadowColor'] ?? '#000000',
        shadowBlur: (j['shadowBlur'] ?? 6.0).toDouble(),
        shadowOffsetX: (j['shadowOffsetX'] ?? 3.0).toDouble(),
        shadowOffsetY: (j['shadowOffsetY'] ?? 3.0).toDouble(),
        shadowOpacity: (j['shadowOpacity'] ?? 0.75).toDouble(),
        textAnimId: (j['textAnimId'] ?? 'none').toString(),
        motionTemplateId: (j['motionTemplateId'] ?? '').toString(),
        motionLayout: (j['motionLayout'] ?? '').toString(),
        motionPrimitive: (j['motionPrimitive'] ?? '').toString(),
        motionFontFamily: (j['motionFontFamily'] ?? '').toString(),
        motionEasing: (j['motionEasing'] ?? 'linear').toString(),
        motionCounterEnabled: j['motionCounterEnabled'] == true,
        motionCounterStart: (j['motionCounterStart'] ?? 0.0).toDouble(),
        motionCounterEnd: (j['motionCounterEnd'] ?? 100.0).toDouble(),
        motionCounterPrefix: (j['motionCounterPrefix'] ?? '').toString(),
        motionCounterSuffix: (j['motionCounterSuffix'] ?? '').toString(),
        textSubtitle: (j['textSubtitle'] ?? '').toString(),
        textBadge: (j['textBadge'] ?? '').toString(),
        accentColor: (j['accentColor'] ?? '#06B6D4').toString(),
        accentColor2: (j['accentColor2'] ?? '#8B5CF6').toString(),
        animSpeed: (j['animSpeed'] ?? 1.0).toDouble(),
        animInSec: (j['animInSec'] ?? 0.65).toDouble(),
        animOutSec: (j['animOutSec'] ?? 0.45).toDouble(),
        tickerEnabled: j['tickerEnabled'] == true,
        tickerDirection: (j['tickerDirection'] ?? 'auto').toString(),
        tickerSpeed: (j['tickerSpeed'] ?? 165.0).toDouble(),
        tickerHeight: (j['tickerHeight'] ?? 74.0).toDouble(),
        tickerPosition: (j['tickerPosition'] ?? 'bottom').toString(),
        tickerSeparator: (j['tickerSeparator'] ?? '   ✦   ').toString(),
        stickerPresetId: (j['stickerPresetId'] ?? '').toString(),
        stickerPrimaryText: (j['stickerPrimaryText'] ?? '').toString(),
        stickerSecondaryText: (j['stickerSecondaryText'] ?? '').toString(),
        stickerBgColor1: (j['stickerBgColor1'] ?? '#EF4444').toString(),
        stickerBgColor2: (j['stickerBgColor2'] ?? '#B91C1C').toString(),
        stickerTextColor: (j['stickerTextColor'] ?? '#FFFFFF').toString(),
        stickerAccentColor: (j['stickerAccentColor'] ?? '#FACC15').toString(),
        stickerBorderColor: (j['stickerBorderColor'] ?? '#FFFFFF').toString(),
        stickerShape: (j['stickerShape'] ?? 'pill').toString(),
        stickerIconKind: (j['stickerIconKind'] ?? 'none').toString(),
        stickerIsRtl: j['stickerIsRtl'] == true,
        spectrumPresetId: (j['spectrumPresetId'] ?? '').toString(),
        spectrumSourcePath: (j['spectrumSourcePath'] ?? '').toString(),
        spectrumColor1: (j['spectrumColor1'] ?? '#06B6D4').toString(),
        spectrumColor2: (j['spectrumColor2'] ?? '#A855F7').toString(),
        spectrumBarCount: (j['spectrumBarCount'] is num)
            ? (j['spectrumBarCount'] as num).round().clamp(12, 64)
            : 32,
        spectrumSensitivity: (j['spectrumSensitivity'] ?? 1.15).toDouble(),
        spectrumThickness: (j['spectrumThickness'] ?? 1.0).toDouble(),
        spectrumGlow: (j['spectrumGlow'] ?? 0.55).toDouble(),
        spectrumMirror: j['spectrumMirror'] ?? true,
      );
}

/// Non-destructive caption block on the C1 Timeline Captions Track
class CaptionItem {
  final String id;
  double startSec;
  double endSec;
  String text;

  CaptionItem({
    required this.id,
    required this.startSec,
    required this.endSec,
    required this.text,
  });

  double get durationSec => (endSec - startSec).clamp(0.1, 9999.0);

  String get timecode =>
      '${formatSecToSrtTime(startSec)} --> ${formatSecToSrtTime(endSec)}';

  CaptionItem copy() => CaptionItem(
        id: id,
        startSec: startSec,
        endSec: endSec,
        text: text,
      );

  JsonMap toJson() => {
        'id': id,
        'startSec': startSec,
        'endSec': endSec,
        'text': text,
      };

  factory CaptionItem.fromJson(JsonMap j) => CaptionItem(
        id: j['id'] ?? DateTime.now().microsecondsSinceEpoch.toString(),
        startSec: (j['startSec'] ?? 0.0).toDouble(),
        endSec: (j['endSec'] ?? 2.0).toDouble(),
        text: j['text'] ?? '',
      );

  static double parseSrtTimeToSec(String raw) {
    final clean = raw.trim().replaceAll(',', '.');
    final parts = clean.split(':');
    if (parts.length == 3) {
      final h = double.tryParse(parts[0]) ?? 0.0;
      final m = double.tryParse(parts[1]) ?? 0.0;
      final s = double.tryParse(parts[2]) ?? 0.0;
      return h * 3600.0 + m * 60.0 + s;
    } else if (parts.length == 2) {
      final m = double.tryParse(parts[0]) ?? 0.0;
      final s = double.tryParse(parts[1]) ?? 0.0;
      return m * 60.0 + s;
    }
    return double.tryParse(clean) ?? 0.0;
  }

  static String formatSecToSrtTime(double sec) {
    final safe = sec.clamp(0.0, 359999.0);
    final totalMs = (safe * 1000).round();
    final hours = totalMs ~/ 3600000;
    final mins = (totalMs % 3600000) ~/ 60000;
    final secs = (totalMs % 60000) ~/ 1000;
    final ms = totalMs % 1000;
    return '${hours.toString().padLeft(2, '0')}:'
        '${mins.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')},'
        '${ms.toString().padLeft(3, '0')}';
  }

  static String formatSecToAssTime(double sec) {
    final safe = sec.clamp(0.0, 35999.0);
    final totalCs = (safe * 100).round();
    final hours = totalCs ~/ 360000;
    final mins = (totalCs % 360000) ~/ 6000;
    final secs = (totalCs % 6000) ~/ 100;
    final cs = totalCs % 100;
    return '$hours:'
        '${mins.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')}.'
        '${cs.toString().padLeft(2, '0')}';
  }

  static (double, double) parseTimecodeRange(String timecode) {
    final parts = timecode.split('-->');
    if (parts.length >= 2) {
      final start = parseSrtTimeToSec(parts[0]);
      final end = parseSrtTimeToSec(parts[1]);
      return (start, end > start ? end : start + 1.5);
    }
    return (0.0, 2.0);
  }
}

/// Global Styling & Animation Templates for the C1 Captions Track
class CaptionTrackStyle {
  static const Map<String, String> animationTemplates = {
    // Word-by-Word & Viral Reels/Shorts Styles
    'karaoke': 'Word-by-Word Karaoke (CapCut)',
    'word_pop': 'Hormozi Word Pop (Viral)',
    'word_box': 'Active Word Box Highlight',
    'word_glow': 'Neon Word Glow',
    'word_reveal': 'Word-by-Word Reveal',
    'word_underline': 'Word Underline Sweep',
    'typewriter': 'Typewriter Reveal',
    // Pop, Bounce & Scale Styles
    'pop_up': 'Pop-Up Bounce',
    'elastic_bounce': 'Elastic Spring Bounce',
    'zoom_in': 'Smooth Zoom In',
    'zoom_out_punch': 'Punch Zoom Out (Impact)',
    'heartbeat_pulse': 'Heartbeat Pulse',
    'stretch_pop': 'Elastic Stretch Pop',
    // Directional Slide & Motion Styles
    'slide_up': 'Slide Up',
    'slide_down': 'Slide Down Drop',
    'slide_left': 'Slide From Left',
    'slide_right': 'Slide From Right',
    'tilt_swing': 'Swing Tilt Pop',
    'flip_in': '3D Flip In',
    // Cinematic, Glow & FX Styles
    'fade': 'Clean Fade',
    'highlight_pill': 'Highlight Pill Box',
    'blur_focus': 'Cinematic Blur Focus',
    'neon_glow': 'Neon Glow Aura',
    'cinematic_spread': 'Cinematic Letter Spread',
    'glitch_flicker': 'Glitch Flicker (Tech)',
    'shake_impact': 'Impact Shake Punch',
  };

  static const Set<String> accentColorTemplates = {
    'karaoke',
    'word_pop',
    'word_box',
    'word_glow',
    'word_reveal',
    'word_underline',
    'neon_glow',
    'glitch_flicker',
  };

  bool get usesHighlightColor =>
      accentColorTemplates.contains(animationTemplate);

  String fontPresetName;
  String? customFontPath;
  double fontSize;
  String textColorHex;
  bool isBold;
  bool isItalic;
  bool hasShadow;
  String shadowColorHex;
  double shadowOpacity;
  double shadowBlur;
  double shadowDistance;
  bool hasStroke;
  String strokeColorHex;
  double strokeWidth;
  bool hasBackgroundBox;
  String bgColorHex;
  double bgOpacity;
  String animationTemplate;
  String karaokeHighlightColorHex;
  bool isRtl;
  double xPosition; // 0.5 = center (allows edges & off-screen: -2.0..3.0)
  double yPosition; // 0.86 = bottom (allows edges & off-screen: -2.0..3.0)
  bool isVisible;

  CaptionTrackStyle({
    this.fontPresetName = 'Tahoma (Urdu/Arabic)',
    this.customFontPath,
    this.fontSize = 28.0,
    this.textColorHex = '#FFFF00',
    this.isBold = true,
    this.isItalic = false,
    this.hasShadow = true,
    this.shadowColorHex = '#000000',
    this.shadowOpacity = 0.80,
    this.shadowBlur = 4.0,
    this.shadowDistance = 3.0,
    this.hasStroke = true,
    this.strokeColorHex = '#000000',
    this.strokeWidth = 2.5,
    this.hasBackgroundBox = true,
    this.bgColorHex = '#000000',
    this.bgOpacity = 0.65,
    this.animationTemplate = 'karaoke',
    this.karaokeHighlightColorHex = '#06B6D4',
    this.isRtl = false,
    this.xPosition = 0.50,
    this.yPosition = 0.86,
    this.isVisible = true,
  });

  String? get effectiveFontPath =>
      customFontPath ?? FFmpegService.windowsFonts[fontPresetName];

  CaptionTrackStyle copy() => CaptionTrackStyle(
        fontPresetName: fontPresetName,
        customFontPath: customFontPath,
        fontSize: fontSize,
        textColorHex: textColorHex,
        isBold: isBold,
        isItalic: isItalic,
        hasShadow: hasShadow,
        shadowColorHex: shadowColorHex,
        shadowOpacity: shadowOpacity,
        shadowBlur: shadowBlur,
        shadowDistance: shadowDistance,
        hasStroke: hasStroke,
        strokeColorHex: strokeColorHex,
        strokeWidth: strokeWidth,
        hasBackgroundBox: hasBackgroundBox,
        bgColorHex: bgColorHex,
        bgOpacity: bgOpacity,
        animationTemplate: animationTemplate,
        karaokeHighlightColorHex: karaokeHighlightColorHex,
        isRtl: isRtl,
        xPosition: xPosition,
        yPosition: yPosition,
        isVisible: isVisible,
      );

  JsonMap toJson() => {
        'fontPresetName': fontPresetName,
        'customFontPath': customFontPath,
        'fontSize': fontSize,
        'textColorHex': textColorHex,
        'isBold': isBold,
        'isItalic': isItalic,
        'hasShadow': hasShadow,
        'shadowColorHex': shadowColorHex,
        'shadowOpacity': shadowOpacity,
        'shadowBlur': shadowBlur,
        'shadowDistance': shadowDistance,
        'hasStroke': hasStroke,
        'strokeColorHex': strokeColorHex,
        'strokeWidth': strokeWidth,
        'hasBackgroundBox': hasBackgroundBox,
        'bgColorHex': bgColorHex,
        'bgOpacity': bgOpacity,
        'animationTemplate': animationTemplate,
        'karaokeHighlightColorHex': karaokeHighlightColorHex,
        'isRtl': isRtl,
        'xPosition': xPosition,
        'yPosition': yPosition,
        'isVisible': isVisible,
      };

  factory CaptionTrackStyle.fromJson(JsonMap j) => CaptionTrackStyle(
        fontPresetName: j['fontPresetName'] ?? 'Tahoma (Urdu/Arabic)',
        customFontPath: j['customFontPath'],
        fontSize: (j['fontSize'] ?? 28.0).toDouble(),
        textColorHex: j['textColorHex'] ?? '#FFFF00',
        isBold: j['isBold'] ?? true,
        isItalic: j['isItalic'] ?? false,
        hasShadow: j['hasShadow'] ?? true,
        shadowColorHex: j['shadowColorHex'] ?? '#000000',
        shadowOpacity: (j['shadowOpacity'] ?? 0.80).toDouble(),
        shadowBlur: (j['shadowBlur'] ?? 4.0).toDouble(),
        shadowDistance: (j['shadowDistance'] ?? 3.0).toDouble(),
        hasStroke: j['hasStroke'] ?? true,
        strokeColorHex: j['strokeColorHex'] ?? '#000000',
        strokeWidth: (j['strokeWidth'] ?? 2.5).toDouble(),
        hasBackgroundBox: j['hasBackgroundBox'] ?? true,
        bgColorHex: j['bgColorHex'] ?? '#000000',
        bgOpacity: (j['bgOpacity'] ?? 0.65).toDouble(),
        animationTemplate: j['animationTemplate'] ?? 'karaoke',
        karaokeHighlightColorHex: j['karaokeHighlightColorHex'] ?? '#06B6D4',
        isRtl: j['isRtl'] ?? false,
        xPosition: (j['xPosition'] ?? 0.50).toDouble(),
        yPosition: (j['yPosition'] ?? 0.86).toDouble(),
        isVisible: j['isVisible'] ?? true,
      );
}


/// Independent Caption Track Data for Multi-Language Captions (C1, C2, C3)
/// Each track has its OWN language, font, colors, Y-Position, RTL, animation & captions!
class CaptionTrackData {
  final String id; // 'C1', 'C2', 'C3'
  String label;
  String languageCode;
  List<CaptionItem> captions;
  List<CaptionItem> rawCaptions;
  CaptionTrackStyle style;
  String? srtPath;
  int maxWordsPerLine;

  CaptionTrackData({
    required this.id,
    String? label,
    this.languageCode = 'en',
    List<CaptionItem>? captions,
    List<CaptionItem>? rawCaptions,
    CaptionTrackStyle? style,
    this.srtPath,
    this.maxWordsPerLine = 4,
  })  : label = label ?? id,
        captions = captions ?? [],
        rawCaptions = rawCaptions ?? [],
        style = style ?? CaptionTrackStyle();

  /// Creates smart non-overlapping defaults for C2 (Cyan) and C3 (Pink/Top)
  factory CaptionTrackData.createExtra(String trackId, {String languageCode = 'en'}) {
    final isC3 = trackId.toUpperCase() == 'C3';
    return CaptionTrackData(
      id: trackId,
      label: trackId,
      languageCode: languageCode,
      style: CaptionTrackStyle(
        fontPresetName: 'Arial Bold',
        fontSize: 24.0,
        textColorHex: isC3 ? '#E0F2FE' : '#FFFFFF',
        isBold: true,
        hasStroke: true,
        strokeColorHex: '#000000',
        strokeWidth: 2.2,
        hasBackgroundBox: true,
        bgColorHex: '#000000',
        bgOpacity: 0.60,
        animationTemplate: 'fade',
        karaokeHighlightColorHex: isC3 ? '#EC4899' : '#FACC15',
        isRtl: false,
        yPosition: isC3 ? 0.14 : 0.72,
        isVisible: true,
      ),
    );
  }

  CaptionTrackData copy() => CaptionTrackData(
        id: id,
        label: label,
        languageCode: languageCode,
        captions: captions.map((c) => c.copy()).toList(),
        rawCaptions: rawCaptions.map((c) => c.copy()).toList(),
        style: style.copy(),
        srtPath: srtPath,
        maxWordsPerLine: maxWordsPerLine,
      );

  JsonMap toJson() => {
        'id': id,
        'label': label,
        'languageCode': languageCode,
        'captions': captions.map((c) => c.toJson()).toList(),
        'rawCaptions': rawCaptions.map((c) => c.toJson()).toList(),
        'style': style.toJson(),
        'srtPath': srtPath,
        'maxWordsPerLine': maxWordsPerLine,
      };

  factory CaptionTrackData.fromJson(JsonMap j) => CaptionTrackData(
        id: j['id'] ?? 'C2',
        label: j['label'] ?? j['id'] ?? 'C2',
        languageCode: j['languageCode'] ?? 'en',
        captions: (j['captions'] as List<dynamic>? ?? [])
            .map((e) => CaptionItem.fromJson(JsonMap.from(e)))
            .toList(),
        rawCaptions: (j['rawCaptions'] as List<dynamic>? ?? [])
            .map((e) => CaptionItem.fromJson(JsonMap.from(e)))
            .toList(),
        style: j['style'] != null
            ? CaptionTrackStyle.fromJson(JsonMap.from(j['style']))
            : CaptionTrackStyle(),
        srtPath: j['srtPath'],
        maxWordsPerLine: (j['maxWordsPerLine'] ?? 4) as int,
      );
}

/// Timeline Marker with custom Color, Title & Detailed Note (Premiere Pro style)
class TimelineMarker {
  static const Map<String, String> colorPresets = {
    '#22C55E': 'Green',
    '#FACC15': 'Yellow',
    '#06B6D4': 'Cyan',
    '#EF4444': 'Red',
    '#A855F7': 'Purple',
    '#F97316': 'Orange',
    '#EC4899': 'Pink',
    '#FFFFFF': 'White',
  };

  final String id;
  double timeSec;
  String label;
  String note;
  String colorHex;

  TimelineMarker({
    required this.id,
    required this.timeSec,
    this.label = 'Marker',
    this.note = '',
    this.colorHex = '#22C55E',
  });

  String get formattedTime {
    final safe = timeSec.clamp(0.0, 359999.0);
    final mins = (safe ~/ 60).toString().padLeft(2, '0');
    final secs = (safe % 60).toStringAsFixed(1).padLeft(4, '0');
    return '$mins:$secs';
  }

  TimelineMarker copy() => TimelineMarker(
        id: id,
        timeSec: timeSec,
        label: label,
        note: note,
        colorHex: colorHex,
      );

  JsonMap toJson() => {
        'id': id,
        'timeSec': timeSec,
        'label': label,
        'note': note,
        'colorHex': colorHex,
      };

  factory TimelineMarker.fromJson(JsonMap j) => TimelineMarker(
        id: j['id'] ?? DateTime.now().microsecondsSinceEpoch.toString(),
        timeSec: (j['timeSec'] ?? 0.0).toDouble(),
        label: j['label'] ?? 'Marker',
        note: j['note'] ?? '',
        colorHex: j['colorHex'] ?? '#22C55E',
      );
}

/// Snapshot for Universal Undo / Redo History (captures EVERY small & big edit!)
class ProjectSnapshot {
  final List<VideoClipItem> clips;
  final List<JsonMap> layersData;
  final Map<String, LayerStyle> layerStyles;
  final Map<String, JsonMap> advancedEffectsData;
  final List<CaptionItem> captions;
  final List<CaptionItem> rawCaptions;
  final CaptionTrackStyle captionStyle;
  final List<CaptionTrackData> extraCaptionTracks;
  final String activeCaptionTrackId;
  final List<TimelineMarker> markers;
  final Map<String, String> cutTransitionsByClipId;
  final Map<String, double> cutDurationsByClipId;
  final double brightness;
  final double contrast;
  final double saturation;
  final double warmth;
  final double vignette;
  final double sharpen;
  final double filmGrain;
  final double softGlow;
  final double rgbSplit;
  final String activeVideoEffect;
  final double videoEffectIntensity;
  final String selectedColorPreset;
  final String? customLutPath;
  final String? selectedBuiltInLutId;
  final double lutIntensity;
  final bool cinematicBarsEnabled;
  final double cinematicBarsRatio;
  final double cinematicBarsFocus;
  final double fadeInSec;
  final double fadeOutSec;
  final String fadeColor;
  final String aspectRatioMode;
  final String aspectFitMode;
  final bool autoDucking;
  final int maxWordsPerCaption;
  final Map<String, String> trackLabels;
  final String? reaLoudnormFilter;

  ProjectSnapshot({
    required this.clips,
    required this.layersData,
    required this.layerStyles,
    Map<String, JsonMap>? advancedEffectsData,
    List<CaptionItem>? captions,
    List<CaptionItem>? rawCaptions,
    CaptionTrackStyle? captionStyle,
    List<CaptionTrackData>? extraCaptionTracks,
    this.activeCaptionTrackId = 'C1',
    List<TimelineMarker>? markers,
    Map<String, String>? cutTransitionsByClipId,
    Map<String, double>? cutDurationsByClipId,
    required this.brightness,
    required this.contrast,
    required this.saturation,
    this.warmth = 0.0,
    this.vignette = 0.0,
    this.sharpen = 0.0,
    this.filmGrain = 0.0,
    this.softGlow = 0.0,
    this.rgbSplit = 0.0,
    this.activeVideoEffect = 'none',
    this.videoEffectIntensity = 0.80,
    this.selectedColorPreset = 'Default (Reset)',
    this.customLutPath,
    this.selectedBuiltInLutId,
    this.lutIntensity = 1.0,
    this.cinematicBarsEnabled = false,
    this.cinematicBarsRatio = 0.10,
    this.cinematicBarsFocus = 0.80,
    this.fadeInSec = 0.0,
    this.fadeOutSec = 0.0,
    this.fadeColor = 'black',
    this.aspectRatioMode = 'auto',
    this.aspectFitMode = 'fit',
    this.autoDucking = true,
    this.maxWordsPerCaption = 4,
    Map<String, String>? trackLabels,
    this.reaLoudnormFilter,
  })  : advancedEffectsData = Map<String, JsonMap>.from(
            advancedEffectsData ?? const {}),
        captions = captions ?? const [],
        rawCaptions = rawCaptions ?? const [],
        captionStyle = captionStyle ?? CaptionTrackStyle(),
        extraCaptionTracks = extraCaptionTracks ?? const [],
        markers = markers ?? const [],
        cutTransitionsByClipId =
            Map<String, String>.from(cutTransitionsByClipId ?? const {}),
        cutDurationsByClipId =
            Map<String, double>.from(cutDurationsByClipId ?? const {}),
        trackLabels = Map<String, String>.from(trackLabels ?? const {});

  String signatureJson() => jsonEncode({
        'clips': clips.map((c) => c.toJson()).toList(),
        'layers': layersData,
        'styles': layerStyles.map((k, v) => MapEntry(k, v.toJson())),
        'advancedEffects': advancedEffectsData,
        'captions': captions.map((c) => c.toJson()).toList(),
        'rawCaptions': rawCaptions.map((c) => c.toJson()).toList(),
        'captionStyle': captionStyle.toJson(),
        'extraTracks': extraCaptionTracks.map((t) => t.toJson()).toList(),
        'activeTrack': activeCaptionTrackId,
        'markers': markers.map((m) => m.toJson()).toList(),
        'cutTr': cutTransitionsByClipId,
        'cutDur': cutDurationsByClipId,
        'b': brightness,
        'c': contrast,
        's': saturation,
        'w': warmth,
        'v': vignette,
        'sh': sharpen,
        'fg': filmGrain,
        'sg': softGlow,
        'rgb': rgbSplit,
        'vfx': activeVideoEffect,
        'vfxi': videoEffectIntensity,
        'cp': selectedColorPreset,
        'lut': customLutPath,
        'blut': selectedBuiltInLutId,
        'luti': lutIntensity,
        'cb': cinematicBarsEnabled,
        'cbh': cinematicBarsRatio,
        'cbf': cinematicBarsFocus,
        'fi': fadeInSec,
        'fo': fadeOutSec,
        'fc': fadeColor,
        'ar': aspectRatioMode,
        'af': aspectFitMode,
        'ad': autoDucking,
        'mw': maxWordsPerCaption,
        'tl': trackLabels,
        'reaLoud': reaLoudnormFilter,
      });
}

/// Save & Load .ffproj Project Files (Complete Project State + Atomic Write)
class ProjectFileService {
  static JsonMap layerToJson(TimelineLayer l) => {
        'id': l.id,
        'type': l.type,
        'name': l.name,
        'content': l.content,
        'startSec': l.startSec,
        'endSec': l.endSec,
        'position': l.position,
        'xPos': l.xPos,
        'yPos': l.yPos,
        'size': l.size,
        'color': l.color,
        'fontPath': l.fontPath,
        'isVisible': l.isVisible,
        'align': l.align,
        'textCase': l.textCase,
        'letterSpacing': l.letterSpacing,
        'lineSpacing': l.lineSpacing,
        'bgOpacity': l.bgOpacity,
        'isBold': l.isBold,
        'adjustmentBrightness': l.adjustmentBrightness,
        'adjustmentContrast': l.adjustmentContrast,
        'adjustmentSaturation': l.adjustmentSaturation,
        'adjustmentBlur': l.adjustmentBlur,
        'adjustmentGrain': l.adjustmentGrain,
        'adjustmentOpacity': l.adjustmentOpacity,
        'trackLane': l.trackLane,
        'sourceOffsetSec': l.sourceOffsetSec,
        'sourceDurationSec': l.sourceDurationSec,
        if (l.nestedChildren.isNotEmpty)
          'nestedChildren': l.nestedChildren.map(layerToJson).toList(),
      };

  static TimelineLayer layerFromJson(JsonMap j) {
    final nestedRaw = j['nestedChildren'] as List<dynamic>? ?? const [];
    final nestedList =
        nestedRaw.map((e) => layerFromJson(JsonMap.from(e))).toList();
    final id =
        (j['id'] ?? DateTime.now().microsecondsSinceEpoch.toString()).toString();
    final type = (j['type'] ?? 'text').toString();
    final startSec = (j['startSec'] ?? 0.0).toDouble();
    final endSec = (j['endSec'] ?? 5.0).toDouble();
    final lane =
        j['trackLane'] is num ? (j['trackLane'] as num).round() : null;
    final l = type == 'adjustment'
        ? AdjustmentLayer(
            id: id,
            name: (j['name'] ?? 'Adjustment Layer').toString(),
            startSec: startSec,
            endSec: endSec,
            trackLane: lane,
            isVisible: j['isVisible'] != false,
            adjustmentBrightness:
                (j['adjustmentBrightness'] ?? 0.0).toDouble(),
            adjustmentContrast: (j['adjustmentContrast'] ?? 1.0).toDouble(),
            adjustmentSaturation:
                (j['adjustmentSaturation'] ?? 1.0).toDouble(),
            adjustmentBlur: (j['adjustmentBlur'] ?? 0.0).toDouble(),
            adjustmentGrain: (j['adjustmentGrain'] ?? 0.0).toDouble(),
            adjustmentOpacity: (j['adjustmentOpacity'] ?? 1.0).toDouble(),
          )
        : TimelineLayer(
            id: id,
            type: type,
            name: j['name'] ?? 'Layer',
            content: j['content'] ?? '',
            startSec: startSec,
            endSec: endSec,
            position: j['position'] ?? 'center',
            size: (j['size'] ?? 48) is int
                ? j['size']
                : (j['size'] as num).round(),
            color: j['color'] ?? 'white',
            fontPath: j['fontPath'] ?? FFmpegService.defaultFontPath,
            align: j['align'] ?? 'center',
            textCase: j['textCase'] ?? 'normal',
            letterSpacing: (j['letterSpacing'] ?? 0.0).toDouble(),
            lineSpacing: (j['lineSpacing'] ?? 1.2).toDouble(),
            bgOpacity: (j['bgOpacity'] ?? 0.55).toDouble(),
            isBold: j['isBold'] ?? true,
            trackLane: lane,
            nestedChildren: nestedList,
            adjustmentBrightness:
                (j['adjustmentBrightness'] ?? 0.0).toDouble(),
            adjustmentContrast: (j['adjustmentContrast'] ?? 1.0).toDouble(),
            adjustmentSaturation:
                (j['adjustmentSaturation'] ?? 1.0).toDouble(),
            adjustmentBlur: (j['adjustmentBlur'] ?? 0.0).toDouble(),
            adjustmentGrain: (j['adjustmentGrain'] ?? 0.0).toDouble(),
            adjustmentOpacity: (j['adjustmentOpacity'] ?? 1.0).toDouble(),
          );
    l.xPos = (j['xPos'] ?? 0.5).toDouble();
    l.yPos = (j['yPos'] ?? 0.5).toDouble();
    l.isVisible = j['isVisible'] ?? true;
    if (j['sourceOffsetSec'] is num) {
      l.sourceOffsetSec = (j['sourceOffsetSec'] as num).toDouble();
    }
    if (j['sourceDurationSec'] is num) {
      l.sourceDurationSec = (j['sourceDurationSec'] as num).toDouble();
    }
    return l;
  }

  static Future<void> saveProject({
    required String filePath,
    required List<VideoClipItem> clips,
    required List<TimelineLayer> layers,
    required Map<String, LayerStyle> layerStyles,
    List<CaptionItem> captions = const [],
    List<CaptionItem> rawCaptions = const [],
    CaptionTrackStyle? captionStyle,
    List<CaptionTrackData> extraCaptionTracks = const [],
    String activeCaptionTrackId = 'C1',
    int maxWordsPerCaption = 4,
    String? activeSrtPath,
    List<TimelineMarker> markers = const [],
    Map<String, String> cutTransitionsByClipId = const {},
    Map<String, double> cutDurationsByClipId = const {},
    required double brightness,
    required double contrast,
    required double saturation,
    double warmth = 0.0,
    double vignette = 0.0,
    double sharpen = 0.0,
    double filmGrain = 0.0,
    double softGlow = 0.0,
    double rgbSplit = 0.0,
    String activeVideoEffect = 'none',
    double videoEffectIntensity = 0.80,
    String selectedColorPreset = 'Default (Reset)',
    String? customLutPath,
    String? selectedBuiltInLutId,
    double lutIntensity = 1.0,
    bool cinematicBarsEnabled = false,
    double cinematicBarsRatio = 0.10,
    double cinematicBarsFocus = 0.80,
    double fadeInSec = 0.0,
    double fadeOutSec = 0.0,
    String fadeColor = 'black',
    String aspectRatioMode = 'auto',
    String aspectFitMode = 'fit',
    bool autoDucking = true,
    List<JsonMap> sequencesData = const [],
    int activeSequenceIndex = 0,
    List<JsonMap> mediaPoolData = const [],
    Map<String, JsonMap>? advancedEffects,
  }) async {
    final data = {
      'version': 4,
      'savedAt': DateTime.now().toIso8601String(),
      'clips': clips.map((c) => c.toJson()).toList(),
      'layers': layers.map(layerToJson).toList(),
      'layerStyles': layerStyles.map((k, v) => MapEntry(k, v.toJson())),
      'advancedEffects': advancedEffects ?? const <String, JsonMap>{},
      'captions': captions.map((c) => c.toJson()).toList(),
      'rawCaptions': rawCaptions.map((c) => c.toJson()).toList(),
      'captionStyle': (captionStyle ?? CaptionTrackStyle()).toJson(),
      'extraCaptionTracks': extraCaptionTracks.map((t) => t.toJson()).toList(),
      'activeCaptionTrackId': activeCaptionTrackId,
      'maxWordsPerCaption': maxWordsPerCaption,
      'activeSrtPath': activeSrtPath,
      'markers': markers.map((m) => m.toJson()).toList(),
      'cutTransitionsByClipId': cutTransitionsByClipId,
      'cutDurationsByClipId': cutDurationsByClipId,
      'color': {
        'brightness': brightness,
        'contrast': contrast,
        'saturation': saturation,
        'warmth': warmth,
        'vignette': vignette,
        'sharpen': sharpen,
        'filmGrain': filmGrain,
        'softGlow': softGlow,
        'rgbSplit': rgbSplit,
        'activeVideoEffect': activeVideoEffect,
        'videoEffectIntensity': videoEffectIntensity,
        'selectedColorPreset': selectedColorPreset,
        'customLutPath': customLutPath,
        'selectedBuiltInLutId': selectedBuiltInLutId,
        'lutIntensity': lutIntensity,
      },
      'effects': {
        'cinematicBarsEnabled': cinematicBarsEnabled,
        'cinematicBarsRatio': cinematicBarsRatio,
        'cinematicBarsFocus': cinematicBarsFocus,
        'fadeInSec': fadeInSec,
        'fadeOutSec': fadeOutSec,
        'fadeColor': fadeColor,
      },
      'projectSettings': {
        'aspectRatioMode': aspectRatioMode,
        'aspectFitMode': aspectFitMode,
        'autoDucking': autoDucking,
      },
      'sequences': sequencesData,
      'activeSequenceIndex': activeSequenceIndex,
      'mediaPool': mediaPoolData,
    };

    final targetFile = File(filePath);
    await targetFile.parent.create(recursive: true);
    final tmpFile = File('$filePath.tmp');
    await tmpFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(data),
      encoding: utf8,
      flush: true,
    );
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await tmpFile.rename(filePath);
  }

  static Future<JsonMap> loadProject(String filePath) async {
    final raw = await File(filePath).readAsString(encoding: utf8);
    final decoded = jsonDecode(raw) as JsonMap;

    final missingFiles = <String>[];
    final rawClips = (decoded['clips'] as List<dynamic>? ?? [])
        .map((e) => VideoClipItem.fromJson(JsonMap.from(e)))
        .toList();
    final clipsList = <VideoClipItem>[];
    for (final c in rawClips) {
      if (c.path.isNotEmpty && File(c.path).existsSync()) {
        clipsList.add(c);
      } else if (c.path.isNotEmpty) {
        missingFiles.add(c.path);
      }
    }

    final layersList = (decoded['layers'] as List<dynamic>? ?? [])
        .map((e) => layerFromJson(JsonMap.from(e)))
        .toList();
    for (final l in layersList) {
      if ((l.type == 'video' || l.type == 'image' || l.type == 'audio') &&
          l.content.isNotEmpty &&
          !File(l.content).existsSync()) {
        missingFiles.add(l.content);
      }
    }

    final stylesMap = <String, LayerStyle>{};
    final rawStyles = decoded['layerStyles'] as JsonMap? ?? {};
    rawStyles.forEach((key, val) {
      stylesMap[key] = LayerStyle.fromJson(JsonMap.from(val));
    });

    final captionsList = (decoded['captions'] as List<dynamic>? ?? [])
        .map((e) => CaptionItem.fromJson(JsonMap.from(e)))
        .toList();

    final rawCaptionsList = (decoded['rawCaptions'] as List<dynamic>? ?? [])
        .map((e) => CaptionItem.fromJson(JsonMap.from(e)))
        .toList();

    final rawCaptionStyle = decoded['captionStyle'] as JsonMap?;
    final captionStyle = rawCaptionStyle != null
        ? CaptionTrackStyle.fromJson(rawCaptionStyle)
        : CaptionTrackStyle();

    final extraTracksList =
        (decoded['extraCaptionTracks'] as List<dynamic>? ?? [])
            .map((e) => CaptionTrackData.fromJson(JsonMap.from(e)))
            .toList();

    final markersList = (decoded['markers'] as List<dynamic>? ?? [])
        .map((e) => TimelineMarker.fromJson(JsonMap.from(e)))
        .toList();

    final cutTransMap = <String, String>{};
    final rawCutTrans = decoded['cutTransitionsByClipId'];
    if (rawCutTrans is Map) {
      rawCutTrans.forEach((k, v) {
        if (k != null && v != null) cutTransMap[k.toString()] = v.toString();
      });
    }

    final cutDurMap = <String, double>{};
    final rawCutDur = decoded['cutDurationsByClipId'];
    if (rawCutDur is Map) {
      rawCutDur.forEach((k, v) {
        if (k != null && v is num) cutDurMap[k.toString()] = v.toDouble();
      });
    }

    final colorMap = decoded['color'] as JsonMap? ?? {};
    final effectsMap = decoded['effects'] as JsonMap? ?? {};
    final settingsMap = decoded['projectSettings'] as JsonMap? ?? {};

    return {
      'clips': clipsList,
      'allClips': rawClips,
      'layers': layersList,
      'layerStyles': stylesMap,
      'advancedEffects': decoded['advancedEffects'] is Map
          ? JsonMap.from(decoded['advancedEffects'] as Map)
          : <String, dynamic>{},
      'captions': captionsList,
      'rawCaptions': rawCaptionsList,
      'captionStyle': captionStyle,
      'extraCaptionTracks': extraTracksList,
      'activeCaptionTrackId':
          (decoded['activeCaptionTrackId'] ?? 'C1').toString(),
      'maxWordsPerCaption': (decoded['maxWordsPerCaption'] ?? 4) as int,
      'activeSrtPath': decoded['activeSrtPath']?.toString(),
      'markers': markersList,
      'cutTransitionsByClipId': cutTransMap,
      'cutDurationsByClipId': cutDurMap,
      'brightness': (colorMap['brightness'] ?? 0.0).toDouble(),
      'contrast': (colorMap['contrast'] ?? 1.0).toDouble(),
      'saturation': (colorMap['saturation'] ?? 1.0).toDouble(),
      'warmth': (colorMap['warmth'] ?? 0.0).toDouble(),
      'vignette': (colorMap['vignette'] ?? 0.0).toDouble(),
      'sharpen': (colorMap['sharpen'] ?? 0.0).toDouble(),
      'filmGrain': (colorMap['filmGrain'] ?? 0.0).toDouble(),
      'softGlow': (colorMap['softGlow'] ?? 0.0).toDouble(),
      'rgbSplit': (colorMap['rgbSplit'] ?? 0.0).toDouble(),
      'activeVideoEffect':
          (colorMap['activeVideoEffect'] ?? 'none').toString(),
      'videoEffectIntensity':
          (colorMap['videoEffectIntensity'] ?? 0.80).toDouble(),
      'selectedColorPreset':
          (colorMap['selectedColorPreset'] ?? 'Default (Reset)').toString(),
      'customLutPath': colorMap['customLutPath']?.toString(),
      'selectedBuiltInLutId': colorMap['selectedBuiltInLutId']?.toString(),
      'lutIntensity': (colorMap['lutIntensity'] ?? 1.0).toDouble(),
      'cinematicBarsEnabled': effectsMap['cinematicBarsEnabled'] == true,
      'cinematicBarsRatio':
          (effectsMap['cinematicBarsRatio'] ?? 0.10).toDouble(),
      'cinematicBarsFocus':
          (effectsMap['cinematicBarsFocus'] ?? 0.80).toDouble(),
      'fadeInSec': (effectsMap['fadeInSec'] ?? 0.0).toDouble(),
      'fadeOutSec': (effectsMap['fadeOutSec'] ?? 0.0).toDouble(),
      'fadeColor': (effectsMap['fadeColor'] ?? 'black').toString(),
      'aspectRatioMode':
          (settingsMap['aspectRatioMode'] ?? 'auto').toString(),
      'aspectFitMode': (settingsMap['aspectFitMode'] ?? 'fit').toString(),
      'autoDucking': settingsMap['autoDucking'] ?? true,
      'sequences': (decoded['sequences'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => JsonMap.from(e))
          .toList(),
      'activeSequenceIndex': (decoded['activeSequenceIndex'] ?? 0) as int,
      'mediaPool': (decoded['mediaPool'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => JsonMap.from(e))
          .toList(),
      'missingFiles': missingFiles,
    };
  }
}

class ClipService {
  static Future<double> probeDurationSec(String filePath) async {
    try {
      final res = await Process.run(FFmpegService.ffmpegPath, ['-i', filePath]);
      final m = RegExp(r'Duration:\s(\d+):(\d+):(\d+\.\d+)')
          .firstMatch(res.stderr.toString());
      if (m != null) {
        final sec = (double.parse(m.group(1)!) * 3600) +
            (double.parse(m.group(2)!) * 60) +
            double.parse(m.group(3)!);
        if (sec > 0.1) return sec;
      }
    } catch (_) {}
    return 15.0;
  }

  static List<String> videoEncoderArgs(String gpuMode) {
    switch (gpuMode) {
      case 'nvenc':
        return ['-c:v', 'h264_nvenc', '-preset', 'p4', '-cq', '21'];
      case 'qsv':
        return ['-c:v', 'h264_qsv', '-global_quality', '21'];
      default:
        return ['-c:v', 'libx264', '-preset', 'fast', '-crf', '20'];
    }
  }

  static Future<String> renderClipEdits(
    VideoClipItem clip, {
    String gpuMode = 'cpu',
    void Function(double progress)? onProgress,
  }) async {
    final outDir = FFmpegService.customOutputDir ?? p.dirname(clip.path);
    final baseName = p.basenameWithoutExtension(clip.path);
    final outputPath = p.join(
      outDir,
      '${baseName}_edited_${DateTime.now().millisecondsSinceEpoch % 10000}.mp4',
    );

    final vFilters = <String>[];
    if ((clip.speed - 1.0).abs() > 0.01) {
      vFilters.add('setpts=${(1.0 / clip.speed).toStringAsFixed(4)}*PTS');
    }
    if ((clip.scale - 1.0).abs() > 0.01) {
      final s = clip.scale.toStringAsFixed(3);
      vFilters.add('scale=trunc(iw*$s/2)*2:trunc(ih*$s/2)*2');
    }
    if (clip.rotation.abs() > 0.1) {
      final rad = (clip.rotation * math.pi / 180.0).toStringAsFixed(5);
      vFilters.add('rotate=$rad:ow=rotw($rad):oh=roth($rad):c=black');
    }
    if (clip.opacity < 0.99) {
      vFilters.add(
          'format=rgba,colorchannelmixer=aa=${clip.opacity.toStringAsFixed(2)}');
    }

    Future<int> runRender(String encoder) async {
      final args = <String>[
        '-y',
        '-ss',
        clip.trimStartSec.toStringAsFixed(3),
        '-t',
        (clip.durationSec * clip.speed).toStringAsFixed(3),
        '-i',
        clip.path,
      ];

      if (vFilters.isNotEmpty) {
        args.addAll(['-vf', vFilters.join(',')]);
      }

      if (!clip.hasAudio || clip.isAudioMuted || clip.volume <= 0.01) {
        args.add('-an');
      } else {
        final aFilters = <String>[];
        if ((clip.speed - 1.0).abs() > 0.01) {
          aFilters.add(FFmpegService.buildAtempoFilterChain(clip.speed));
        }
        if ((clip.volume - 1.0).abs() > 0.01) {
          aFilters.add('volume=${clip.volume.toStringAsFixed(2)}');
        }
        if (clip.fadeInSec > 0.05) {
          aFilters.add('afade=t=in:st=0:d=${clip.fadeInSec.toStringAsFixed(2)}');
        }
        if (clip.fadeOutSec > 0.05 && clip.durationSec > clip.fadeOutSec) {
          final st = (clip.durationSec - clip.fadeOutSec).toStringAsFixed(2);
          aFilters.add('afade=t=out:st=$st:d=${clip.fadeOutSec.toStringAsFixed(2)}');
        }
        if (aFilters.isNotEmpty) {
          args.addAll(['-af', aFilters.join(',')]);
        }
        args.addAll(['-c:a', 'aac', '-b:a', '192k']);
      }

      args.addAll([...videoEncoderArgs(encoder), outputPath]);

      final process = await Process.start(FFmpegService.ffmpegPath, args);
      await process.stderr.drain();
      return await process.exitCode;
    }

    int code = await runRender(gpuMode);
    if (code != 0 && gpuMode != 'cpu') {
      code = await runRender('cpu');
    }
    if (code != 0) {
      throw Exception('Clip Render Error (exit code $code)');
    }
    onProgress?.call(1.0);
    return outputPath;
  }
}
