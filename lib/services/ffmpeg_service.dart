import '../widgets/properties_panel.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../data/gemini_models.dart';
import '../models/editor_models.dart';
import '../models/keyframe_easing.dart';
import '../models/video_effect_presets.dart';
import '../widgets/color_picker_dialog.dart';
import 'text_motion_engine.dart';
import 'motion_text_export_service.dart';
import 'sticker_renderer.dart';
import 'audio_spectrum_service.dart';

class TimelineLayer {
  final String id;
  String type; // 'text', 'image', 'shape', 'audio', 'nest', 'video'
  String name;
  String content; // text string, file path, or shape key ('rectangle', 'circle', 'rounded_box', 'line')
  double startSec;
  double endSec;
  String position;
  double xPos;
  double yPos;
  int size;
  String color; // Named color or #RRGGBB hex
  String fontPath;
  bool isVisible;

  // Extended Typography & Shape Properties
  String align; // 'left', 'center', 'right'
  String textCase; // 'normal', 'upper', 'lower', 'title'
  double letterSpacing;
  double lineSpacing;
  double bgOpacity;
  bool isBold;
  double adjustmentBrightness;
  double adjustmentContrast;
  double adjustmentSaturation;
  double adjustmentBlur;
  double adjustmentGrain;
  double adjustmentOpacity;

  // Child layers when type == 'nest' (Premiere Pro-style Nested Sequence Layer)
  final List<TimelineLayer> nestedChildren;

  // Persistent track lane index (0 = V2 / A2, 1 = V3 / A3, etc.) so multiple clips share one track!
  static final Map<String, int> savedTrackLanes = {};
  int _trackLane;
  int get trackLane => _trackLane;
  set trackLane(int v) {
    final safe = v.clamp(0, 12).toInt();
    _trackLane = safe;
    savedTrackLanes[id] = safe;
  }

  // Non-Destructive Source In-Point & Source Duration for Split/Trimmed Audio & Video Layers!
  static final Map<String, double> savedSourceOffsets = {};
  static final Map<String, double> savedSourceDurations = {};
  double get sourceOffsetSec => savedSourceOffsets[id] ?? 0.0;
  set sourceOffsetSec(double v) =>
      savedSourceOffsets[id] = v.clamp(0.0, 99999.0).toDouble();
  double get sourceDurationSec =>
      savedSourceDurations[id] ?? (endSec - startSec).clamp(0.1, 99999.0).toDouble();
  set sourceDurationSec(double v) =>
      savedSourceDurations[id] = v.clamp(0.1, 99999.0).toDouble();

  TimelineLayer({
    required this.id,
    required this.type,
    required this.name,
    required this.content,
    this.startSec = 0.0,
    this.endSec = 5.0,
    this.position = 'center',
    double? xPos,
    double? yPos,
    this.size = 48,
    this.color = '#FFFFFF',
    this.fontPath = r'C:\Windows\Fonts\arial.ttf',
    this.isVisible = true,
    this.align = 'center',
    this.textCase = 'normal',
    this.letterSpacing = 0.0,
    this.lineSpacing = 1.2,
    this.bgOpacity = 0.55,
    this.isBold = true,
    this.adjustmentBrightness = 0.0,
    this.adjustmentContrast = 1.0,
    this.adjustmentSaturation = 1.0,
    this.adjustmentBlur = 0.0,
    this.adjustmentGrain = 0.0,
    this.adjustmentOpacity = 1.0,
    int? trackLane,
    List<TimelineLayer>? nestedChildren,
  })  : xPos = xPos ?? presetToXY(position).$1,
        yPos = yPos ?? presetToXY(position).$2,
        _trackLane = (trackLane ?? savedTrackLanes[id] ?? 0).clamp(0, 12).toInt(),
        nestedChildren = nestedChildren ?? [] {
    savedTrackLanes[id] = _trackLane;
  }

  /// Recursively flattens visible layers (expanding visible 'nest' containers) for Preview & FFmpeg Export
  static List<TimelineLayer> flattenVisible(List<TimelineLayer> input) {
    final result = <TimelineLayer>[];
    for (final l in input) {
      if (!l.isVisible) continue;
      if (l.type == 'empty_video' || l.type == 'empty_audio') continue;
      if (l.type == 'nest') {
        result.addAll(flattenVisible(l.nestedChildren));
      } else {
        result.add(l);
      }
    }

    return result;
  }

  /// Shifts this layer AND all nested children (+ their keyframes) by deltaSec
  void shiftTiming(double deltaSec) {
    if (deltaSec.abs() < 0.0001) return;
    startSec = (startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
    endSec = (endSec + deltaSec).clamp(startSec + 0.2, 99999.0).toDouble();
    final fx = EffectsStore.of(id);
    if (fx.keyframes.isNotEmpty) {
      for (int i = 0; i < fx.keyframes.length; i++) {
        final k = fx.keyframes[i];
        fx.keyframes[i] = k.copyWith(
          timeSec: (k.timeSec + deltaSec).clamp(0.0, 99999.0).toDouble(),
        );
      }
    }
    for (final child in nestedChildren) {
      child.shiftTiming(deltaSec);
    }
  }

  String get formattedText {
    String out = content;
    switch (textCase) {
      case 'upper':
        out = out.toUpperCase();
        break;
      case 'lower':
        out = out.toLowerCase();
        break;
      case 'title':
        out = out
            .split(' ')
            .map((w) => w.isEmpty
                ? w
                : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
            .join(' ');
        break;
    }
    if (letterSpacing >= 1.5 && out.isNotEmpty) {
      final pad = ' ' * (letterSpacing / 2.5).round().clamp(1, 4);
      out = out
          .split('\n')
          .map((line) => line.split('').join(pad))
          .join('\n');
    }
    return out;
  }

  static (double, double) presetToXY(String preset) {
    switch (preset) {
      case 'top_left':
        return (0.15, 0.15);
      case 'top':
        return (0.50, 0.12);
      case 'top_right':
        return (0.85, 0.15);
      case 'bottom_left':
        return (0.15, 0.85);
      case 'bottom':
        return (0.50, 0.88);
      case 'bottom_right':
        return (0.85, 0.85);
      default:
        return (0.50, 0.50);
    }
  }
}

class AdjustmentLayer extends TimelineLayer {
  AdjustmentLayer({
    required String id,
    required double startSec,
    required double endSec,
    String name = 'Adjustment Layer',
    int? trackLane,
    bool isVisible = true,
    double adjustmentBrightness = 0.0,
    double adjustmentContrast = 1.0,
    double adjustmentSaturation = 1.0,
    double adjustmentBlur = 0.0,
    double adjustmentGrain = 0.0,
    double adjustmentOpacity = 1.0,
  }) : super(
          id: id,
          type: 'adjustment',
          name: name,
          content: '',
          startSec: startSec,
          endSec: endSec,
          position: 'center',
          trackLane: trackLane,
          isVisible: isVisible,
          adjustmentBrightness: adjustmentBrightness,
          adjustmentContrast: adjustmentContrast,
          adjustmentSaturation: adjustmentSaturation,
          adjustmentBlur: adjustmentBlur,
          adjustmentGrain: adjustmentGrain,
          adjustmentOpacity: adjustmentOpacity,
        );
}

class FFmpegService {
  static String? customOutputDir;
  static String gpuMode = 'cpu'; // 'cpu', 'nvenc', 'qsv'
  static bool _gpuAutoChecked = false;
  static bool _cancelRequested = false;
  static int _taskGeneration = 0;
  static Process? _activeProcess;

  /// Optional final audio loudness filter applied by [exportTimeline] (e.g.
  /// set by REA Video's "Match Audio Loudness" for `loudnorm=I=-14:TP=-1.5:LRA=11`).
  static String? reaLoudnormFilter;

  /// Sets (or clears when null/empty) the REA loudnorm filter target.
  static void setReaLoudnormTarget(String? filter) {
    final clean = filter?.trim();
    reaLoudnormFilter = (clean == null || clean.isEmpty) ? null : clean;
  }

  static bool get isCancelRequested => _cancelRequested;
  static bool get isTaskRunning => _activeProcess != null;

  static List<String> buildChromaKeyFilterParts(AdvancedEffectsData fx) {
    final keyHex = fx.chromaKeyColor == 'blue' ? '0x0000FF' : '0x00FF00';
    final spillType = fx.chromaKeyColor == 'blue' ? 'blue' : 'green';
    final parts = <String>[
      'format=rgba',
      'colorkey=$keyHex:'
          '${fx.chromaSimilarity.clamp(0.05, 0.80).toStringAsFixed(2)}:'
          '${fx.chromaBlend.clamp(0.0, 0.60).toStringAsFixed(2)}',
    ];
    final spillMix = fx.chromaSpillSuppression.clamp(0.0, 1.0).toDouble();
    if (fx.chromaDespill && spillMix > 0.0) {
      parts.add(
        'despill=type=$spillType:mix=${spillMix.toStringAsFixed(2)}:expand=0',
      );
    }
    final feather = fx.chromaEdgeFeather.clamp(0.0, 20.0).toDouble();
    if (feather > 0.0) {
      parts.add(
        'boxblur=lr=0:lp=1:cr=0:cp=1:ar=${feather.toStringAsFixed(1)}:ap=1',
      );
    }
    parts.add('format=rgba');
    return parts;
  }

  static String get defaultFontPath {
    if (Platform.isWindows) return r'C:\Windows\Fonts\arial.ttf';
    if (Platform.isMacOS) return '/System/Library/Fonts/Supplemental/Arial.ttf';
    return '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';
  }

  /// Immediately stops any active FFmpeg Export / Render / Merge / Emoji-Prep task!
  static void cancelActiveTask() {
    _taskGeneration++;
    _cancelRequested = true;
    final proc = _activeProcess;
    _activeProcess = null;
    if (proc != null) {
      try {
        proc.kill(ProcessSignal.sigkill);
      } catch (_) {}
      if (Platform.isWindows) {
        try {
          Process.run('taskkill', ['/F', '/T', '/PID', '${proc.pid}']);
        } catch (_) {}
      }
    }
  }

  static void resetCancelFlag() {
    _taskGeneration++;
    _cancelRequested = false;
  }

  /// Dynamic map of ALL ready fonts (Downloaded Pro/Urdu/Hindi/Reels Pack + Windows System Fonts)
  static Map<String, String> get windowsFonts =>
      StudioFontManager.availableFontsMap;

  static String? resolveCaptionFontPath(CaptionTrackStyle style) {
    if (style.customFontPath != null &&
        style.customFontPath!.isNotEmpty &&
        File(style.customFontPath!).existsSync()) {
      return style.customFontPath;
    }
    return StudioFontManager.resolvePath(style.fontPresetName) ??
        style.effectiveFontPath;
  }

  static const Map<String, ({double brightness, double contrast, double saturation})>
      colorPresets = {
    'Default (Reset)': (brightness: 0.0, contrast: 1.0, saturation: 1.0),
    'Cinematic Warm': (brightness: 0.03, contrast: 1.15, saturation: 1.25),
    'Dark Moody': (brightness: -0.06, contrast: 1.28, saturation: 0.85),
    'Vibrant Pop': (brightness: 0.04, contrast: 1.18, saturation: 1.45),
    'Vintage Film': (brightness: 0.02, contrast: 0.92, saturation: 0.75),
    'Black & White': (brightness: 0.02, contrast: 1.25, saturation: 0.0),
  };

  static bool isImageFile(String path) {
    final ext = p.extension(path).toLowerCase();
    return const {'.png', '.jpg', '.jpeg', '.webp', '.bmp'}.contains(ext);
  }

  static String get ffmpegPath {
    final exeDir = p.dirname(Platform.resolvedExecutable);
    final exeName = Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
    final bundledSubdir = p.join(exeDir, 'ffmpeg', exeName);
    if (File(bundledSubdir).existsSync()) return bundledSubdir;
    final bundled = p.join(exeDir, exeName);
    if (File(bundled).existsSync()) return bundled;
    return 'ffmpeg';
  }

  /// Automatically detects working Hardware GPU Encoder (NVENC / Intel QSV)
  static Future<String> autoDetectGpu() async {
    if (_gpuAutoChecked) return gpuMode;
    _gpuAutoChecked = true;
    for (final candidate in const [
      (mode: 'nvenc', codec: 'h264_nvenc'),
      (mode: 'qsv', codec: 'h264_qsv'),
    ]) {
      try {
        final test = await Process.run(ffmpegPath, [
          '-hide_banner',
          '-loglevel',
          'error',
          '-f',
          'lavfi',
          '-i',
          'nullsrc=s=256x256:d=0.05',
          '-c:v',
          candidate.codec,
          '-f',
          'null',
          '-',
        ]).timeout(const Duration(seconds: 4));
        if (test.exitCode == 0) {
          gpuMode = candidate.mode;
          return gpuMode;
        }
      } catch (_) {}
    }
    return gpuMode;
  }

  /// Ensures user exports never silently overwrite an existing file on disk.
  static String uniqueOutputPath(
    String desiredPath, {
    bool avoidOverwrite = true,
  }) {
    if (!avoidOverwrite || !File(desiredPath).existsSync()) {
      return desiredPath;
    }
    final dir = p.dirname(desiredPath);
    final base = p.basenameWithoutExtension(desiredPath);
    final ext = p.extension(desiredPath);
    for (int idx = 2; idx <= 9999; idx++) {
      final candidate = p.join(dir, '${base}_$idx$ext');
      if (!File(candidate).existsSync()) return candidate;
    }
    final stamp = DateTime.now().millisecondsSinceEpoch;
    return p.join(dir, '${base}_$stamp$ext');
  }

  /// Chains FFmpeg `atempo` filters safely for any speed in 0.25x .. 4.0x.
  static String buildAtempoFilterChain(double speed) {
    double rem = speed.clamp(0.25, 4.0).toDouble();
    final parts = <String>[];
    while (rem > 2.0 + 0.0001) {
      parts.add('atempo=2.0');
      rem /= 2.0;
    }
    while (rem < 0.5 - 0.0001) {
      parts.add('atempo=0.5');
      rem /= 0.5;
    }
    parts.add('atempo=${rem.toStringAsFixed(4)}');
    return parts.join(',');
  }

  /// Maps a timeline timestamp `t` into the stitched V1 stream when xfade transitions overlap clips.
  static double mapTimeThroughTransitionOverlaps(
    double t,
    List<({double seamSec, double overlapSec})> overlaps,
  ) {
    double shifted = t;
    for (final ov in overlaps) {
      if (t >= ov.seamSec) {
        shifted -= ov.overlapSec;
      } else if (t > ov.seamSec - ov.overlapSec) {
        final frac = ((t - (ov.seamSec - ov.overlapSec)) / ov.overlapSec)
            .clamp(0.0, 1.0);
        shifted -= ov.overlapSec * frac;
      }
    }
    return shifted.clamp(0.0, 359999.0).toDouble();
  }

  static String _outPath(
    String inputPath,
    String suffix, [
    String? newExt,
    bool avoidOverwrite = true,
  ]) {
    final dir = customOutputDir ?? p.dirname(inputPath);
    final base = p.basenameWithoutExtension(inputPath);
    final ext = newExt ?? p.extension(inputPath);
    return uniqueOutputPath(
      p.join(dir, '$base$suffix$ext'),
      avoidOverwrite: avoidOverwrite,
    );
  }

  static String _toFfmpegColor(String raw) {
    final c = ColorUtils.parseColor(raw);
    return ColorUtils.toFfmpegHex(c);
  }

  /// Resolves final (width, height) when an explicit Aspect Ratio (16:9, 9:16, 1:1) is chosen
  static ({int width, int height})? resolveTargetCanvas(
    int? targetHeight,
    String aspectRatioMode,
  ) {
    if (aspectRatioMode == 'auto') return null;
    final shortEdge = ((targetHeight ?? 1080) ~/ 2) * 2;
    switch (aspectRatioMode) {
      case '9:16':
        final w = shortEdge;
        final h = (((shortEdge * 16.0 / 9.0).round()) ~/ 2) * 2;
        return (width: w, height: h);
      case '1:1':
        return (width: shortEdge, height: shortEdge);
      case '16:9':
      default:
        final h = shortEdge;
        final w = (((shortEdge * 16.0 / 9.0).round()) ~/ 2) * 2;
        return (width: w, height: h);
    }
  }

  /// Builds FFmpeg filter stage(s) to convert video into target aspect ratio canvas
  /// fitMode: 'fit' (letterbox/black bars like preview), 'crop' (fill screen), 'blur' (Reels blurred bg)
  static List<String> buildAspectRatioFilters(
    String inputLabel,
    String outputLabel, {
    required int width,
    required int height,
    String fitMode = 'fit',
  }) {
    if (fitMode == 'crop') {
      return [
        '[$inputLabel]scale=$width:$height:force_original_aspect_ratio=increase:flags=bilinear,'
            'crop=$width:$height,setsar=1[$outputLabel]',
      ];
    }
    if (fitMode == 'blur') {
      return [
        '[$inputLabel]split=2[ar_bg_in][ar_fg_in]',
        '[ar_bg_in]scale=$width:$height:force_original_aspect_ratio=increase:flags=bilinear,'
            'crop=$width:$height,boxblur=25:10[ar_bg]',
        '[ar_fg_in]scale=$width:$height:force_original_aspect_ratio=decrease:flags=bilinear[ar_fg]',
        '[ar_bg][ar_fg]overlay=(W-w)/2:(H-h)/2,setsar=1[$outputLabel]',
      ];
    }
    // Default: 'fit' (preserves full frame with black padding, exact match with editor preview)
    return [
      '[$inputLabel]scale=$width:$height:force_original_aspect_ratio=decrease:flags=bilinear,'
          'pad=$width:$height:(ow-iw)/2:(oh-ih)/2:black,setsar=1[$outputLabel]',
    ];
  }

  /// Builds a piecewise FFmpeg expression over frame time (`T` for geq, `t` for drawtext/overlay)
  /// Supports smooth easing curves: 'linear', 'ease_in', 'ease_out', 'ease_in_out'
  static String _buildKeyframeExpr(
    List<({double t, double v})> pts, {
    String timeVar = 'T',
    String easing = 'linear',
    List<KeyframePoint>? keyframes,
  }) {
    if (pts.isEmpty) return '0.500';
    if (pts.length == 1) return pts.first.v.toStringAsFixed(3);
    String expr = pts.last.v.toStringAsFixed(3);
    for (int i = pts.length - 2; i >= 0; i--) {
      final a = pts[i];
      final b = pts[i + 1];
      final dt = (b.t - a.t).abs() < 0.05 ? 0.05 : (b.t - a.t);
      final t1 = b.t.toStringAsFixed(3);
      final t0 = a.t.toStringAsFixed(3);
      final v0 = a.v.toStringAsFixed(3);
      final dv = (b.v - a.v).toStringAsFixed(3);
      final dtStr = dt.toStringAsFixed(3);
      final u = '(($timeVar-$t0)/$dtStr)';

      final keyframe =
          keyframes != null && i < keyframes.length ? keyframes[i] : null;
      final easingType = keyframe == null || keyframe.easingType == 'inherit'
          ? easing
          : keyframe.easingType;
      final easedU = KeyframeEasing.ffmpegProgressExpression(
        u,
        type: easingType,
        x1: keyframe?.bezierX1 ?? 0.25,
        y1: keyframe?.bezierY1 ?? 0.1,
        x2: keyframe?.bezierX2 ?? 0.25,
        y2: keyframe?.bezierY2 ?? 1.0,
      );

      final seg = (b.v - a.v).abs() < 0.001
          ? v0
          : '($v0+($dv)*$easedU)';
      expr = 'if(lte($timeVar,$t1),$seg,$expr)';
    }
    final firstT = pts.first.t.toStringAsFixed(3);
    final firstV = pts.first.v.toStringAsFixed(3);
    return 'if(lte($timeVar,$firstT),$firstV,$expr)';
  }

  static bool _hasAnimatedMaskKeyframes(AdvancedEffectsData? fx) {
    if (fx == null || fx.maskType == 'none' || fx.keyframes.length < 2) {
      return false;
    }
    final first = fx.keyframes.first;
    for (final k in fx.keyframes) {
      if ((k.maskSize - first.maskSize).abs() > 0.005 ||
          (k.maskX - first.maskX).abs() > 0.005 ||
          (k.maskY - first.maskY).abs() > 0.005 ||
          (k.maskRadius - first.maskRadius).abs() > 0.005) {
        return true;
      }
    }
    return false;
  }

  /// Builds fast FFmpeg video filter chain for Resolution, Blur, Static Rect/Split Masks
  static List<String> buildAdvancedExportFilters({
    int? targetHeight,
    AdvancedEffectsData? fx,
  }) {
    final filters = <String>[];

    // 1. Fast Bilinear Resolution Scaling (4K / 2K / 1080p / 720p / 480p)
    if (targetHeight != null && targetHeight > 0) {
      filters.add('scale=-2:$targetHeight:flags=bilinear');
    }

    if (fx == null) return filters;

    // 1b. Non-Destructive Video Crop (Left / Right / Top / Bottom)
    if (fx.hasCrop) {
      final l = fx.cropLeft.clamp(0.0, 0.85);
      final r = fx.cropRight.clamp(0.0, (0.90 - l).clamp(0.0, 0.85));
      final t = fx.cropTop.clamp(0.0, 0.85);
      final b = fx.cropBottom.clamp(0.0, (0.90 - t).clamp(0.0, 0.85));
      final wFrac = (1.0 - l - r).clamp(0.08, 1.0);
      final hFrac = (1.0 - t - b).clamp(0.08, 1.0);
      if (fx.cropZoomFill) {
        filters.add(
          'crop=max(2\,trunc(iw*${wFrac.toStringAsFixed(4)}/2)*2):'
          'max(2\,trunc(ih*${hFrac.toStringAsFixed(4)}/2)*2):'
          'trunc(iw*${l.toStringAsFixed(4)}/2)*2:'
          'trunc(ih*${t.toStringAsFixed(4)}/2)*2',
        );
      } else {
        if (l > 0.002) {
          filters.add('drawbox=x=0:y=0:w=iw*${l.toStringAsFixed(4)}:h=ih:color=black:t=fill');
        }
        if (r > 0.002) {
          filters.add('drawbox=x=iw*${(1.0 - r).toStringAsFixed(4)}:y=0:w=iw:h=ih:color=black:t=fill');
        }
        if (t > 0.002) {
          filters.add('drawbox=x=0:y=0:w=iw:h=ih*${t.toStringAsFixed(4)}:color=black:t=fill');
        }
        if (b > 0.002) {
          filters.add('drawbox=x=0:y=ih*${(1.0 - b).toStringAsFixed(4)}:w=iw:h=ih:color=black:t=fill');
        }
      }
    }

    // 2. Blur (Gaussian / Box / Motion) — Keyframe ya static value
    final blurVal = fx.keyframes.isNotEmpty
        ? fx.keyframes.last.blur
        : fx.blurStrength;
    if (blurVal > 0.1) {
      if (fx.blurType == 'box') {
        final r = blurVal.round().clamp(1, 20);
        filters.add('boxblur=$r:1');
      } else if (fx.blurType == 'motion') {
        filters.add('gblur=sigma=${blurVal.toStringAsFixed(1)}:sigmaV=0.5');
      } else {
        filters.add('gblur=sigma=${blurVal.toStringAsFixed(1)}');
      }
    }

    // 3. Fast Static Rectangular & Split Masks (Circle, Rounded Rect & Animated Keyframe Masks use scale2ref overlay)
    if (fx.maskType != 'none' &&
        fx.maskType != 'circle' &&
        fx.maskType != 'rounded_rect' &&
        !_hasAnimatedMaskKeyframes(fx)) {
      final s = (fx.keyframes.isNotEmpty
              ? fx.keyframes.last.maskSize
              : fx.maskSize)
          .clamp(0.1, 1.0);
      final mx = (fx.keyframes.isNotEmpty
              ? fx.keyframes.last.maskX
              : fx.maskX)
          .clamp(0.0, 1.0);
      final my = (fx.keyframes.isNotEmpty
              ? fx.keyframes.last.maskY
              : fx.maskY)
          .clamp(0.0, 1.0);
      final sStr = s.toStringAsFixed(3);
      final x0 = (mx - s / 2.0).clamp(0.0, 1.0).toStringAsFixed(3);
      final y0 = (my - s / 2.0).clamp(0.0, 1.0).toStringAsFixed(3);
      final x1 = (mx + s / 2.0).clamp(0.0, 1.0).toStringAsFixed(3);
      final y1 = (my + s / 2.0).clamp(0.0, 1.0).toStringAsFixed(3);

      if (fx.maskType == 'split_h') {
        if (fx.maskInvert) {
          filters.add('drawbox=x=0:y=0:w=iw:h=ih*$sStr:color=black:t=fill');
        } else {
          filters.add('drawbox=x=0:y=ih*$sStr:w=iw:h=ih:color=black:t=fill');
        }
      } else if (fx.maskType == 'split_v') {
        if (fx.maskInvert) {
          filters.add('drawbox=x=0:y=0:w=iw*$sStr:h=ih:color=black:t=fill');
        } else {
          filters.add('drawbox=x=iw*$sStr:y=0:w=iw:h=ih:color=black:t=fill');
        }
      } else {
        // Rectangle mask with custom center (maskX, maskY)
        if (fx.maskInvert) {
          filters.add(
            'drawbox=x=iw*$x0:y=ih*$y0:'
            'w=iw*$sStr:h=ih*$sStr:color=black:t=fill',
          );
        } else {
          filters.add(
            'drawbox=x=0:y=0:w=iw:h=ih*$y0:color=black:t=fill,'
            'drawbox=x=0:y=ih*$y1:w=iw:h=ih:color=black:t=fill,'
            'drawbox=x=0:y=0:w=iw*$x0:h=ih:color=black:t=fill,'
            'drawbox=x=iw*$x1:y=0:w=iw:h=ih:color=black:t=fill',
          );
        }
      }
    }

    return filters;
  }

  /// Reads the internal Font Family Name from a .ttf / .otf file for libass
  static String extractFontFamilyName(String fontFilePath) {
    try {
      final file = File(fontFilePath);
      if (file.existsSync()) {
        final bytes = file.readAsBytesSync();
        if (bytes.length > 12) {
          final bd = ByteData.sublistView(bytes);
          final numTables = bd.getUint16(4, Endian.big);
          for (int i = 0; i < numTables; i++) {
            final recOffset = 12 + i * 16;
            if (recOffset + 16 > bytes.length) break;
            final tag =
                String.fromCharCodes(bytes.sublist(recOffset, recOffset + 4));
            if (tag == 'name') {
              final tableOffset = bd.getUint32(recOffset + 8, Endian.big);
              if (tableOffset + 6 > bytes.length) break;
              final count = bd.getUint16(tableOffset + 2, Endian.big);
              final strStorageOffset =
                  tableOffset + bd.getUint16(tableOffset + 4, Endian.big);
              String? macFallback;
              for (int j = 0; j < count; j++) {
                final nr = tableOffset + 6 + j * 12;
                if (nr + 12 > bytes.length) break;
                final platformId = bd.getUint16(nr, Endian.big);
                final nameId = bd.getUint16(nr + 6, Endian.big);
                final length = bd.getUint16(nr + 8, Endian.big);
                final strOffset = bd.getUint16(nr + 10, Endian.big);
                if (nameId == 1 &&
                    strStorageOffset + strOffset + length <= bytes.length) {
                  final raw = bytes.sublist(strStorageOffset + strOffset,
                      strStorageOffset + strOffset + length);
                  if (platformId == 3 || platformId == 0) {
                    final codeUnits = <int>[];
                    for (int k = 0; k + 1 < raw.length; k += 2) {
                      codeUnits.add((raw[k] << 8) | raw[k + 1]);
                    }
                    final decoded = String.fromCharCodes(codeUnits).trim();
                    if (decoded.isNotEmpty) return decoded;
                  } else if (platformId == 1 && macFallback == null) {
                    final decoded =
                        latin1.decode(raw, allowInvalid: true).trim();
                    if (decoded.isNotEmpty) macFallback = decoded;
                  }
                }
              }
              if (macFallback != null) return macFallback;
            }
          }
        }
      }
    } catch (_) {}
    return p.basenameWithoutExtension(fontFilePath);
  }

  /// High-speed encoding arguments across NVIDIA NVENC, Intel QSV, and Multi-Core CPU
  static List<String> _videoEncodeArgs([String? overrideGpu, int crf = 20]) {
    final mode = overrideGpu ?? gpuMode;
    switch (mode) {
      case 'nvenc':
        return [
          '-c:v',
          'h264_nvenc',
          '-preset',
          'p2',
          '-rc',
          'vbr',
          '-cq',
          '$crf',
          '-b:v',
          '0',
        ];
      case 'qsv':
        return [
          '-c:v',
          'h264_qsv',
          '-preset',
          'veryfast',
          '-global_quality',
          '$crf',
        ];
      default:
        return [
          '-c:v',
          'libx264',
          '-preset',
          'veryfast',
          '-threads',
          '0',
          '-crf',
          '$crf',
        ];
    }
  }

  static Future<double> _probeDuration(String inputPath) async {
    try {
      final res = await Process.run(ffmpegPath, ['-i', inputPath]);
      final m = RegExp(r'Duration:\s(\d+):(\d+):(\d+\.\d+)')
          .firstMatch(res.stderr.toString());
      if (m != null) {
        return (double.parse(m.group(1)!) * 3600) +
            (double.parse(m.group(2)!) * 60) +
            double.parse(m.group(3)!);
      }
    } catch (_) {}
    return 0.0;
  }

  static Future<bool> probeHasAudio(String inputPath) =>
      _probeHasAudio(inputPath);

  static Future<bool> _probeHasAudio(String inputPath) async {
    try {
      final res = await Process.run(ffmpegPath, ['-i', inputPath]);
      return res.stderr.toString().contains('Audio:');
    } catch (_) {
      return false;
    }
  }

  /// Probes video dimensions so ASS PlayRes matches target aspect ratio (Auto, 16:9, 9:16, 1:1)
  static Future<({int playResX, int playResY})> _probeAssPlayRes(
    String inputPath, {
    String aspectRatioMode = 'auto',
  }) async {
    if (aspectRatioMode == '9:16') return (playResX: 1080, playResY: 1920);
    if (aspectRatioMode == '16:9') return (playResX: 1920, playResY: 1080);
    if (aspectRatioMode == '1:1') return (playResX: 1080, playResY: 1080);
    try {
      final res = await Process.run(ffmpegPath, ['-i', inputPath]);
      final err = res.stderr.toString();
      final m = RegExp(r'Video:.*?,\s*(\d{2,5})x(\d{2,5})').firstMatch(err);
      if (m != null) {
        final w = int.tryParse(m.group(1)!) ?? 1920;
        final h = int.tryParse(m.group(2)!) ?? 1080;
        if (w > 0 && h > 0) {
          final isRotated =
              RegExp(r'rotation of\s+-?(?:90|270)', caseSensitive: false)
                  .hasMatch(err);
          final effW = isRotated ? h : w;
          final effH = isRotated ? w : h;
          if (effW >= effH) {
            return (
              playResX: (1080.0 * effW / effH).round().clamp(1080, 3240),
              playResY: 1080,
            );
          } else {
            return (
              playResX: 1080,
              playResY: (1080.0 * effH / effW).round().clamp(1080, 3240),
            );
          }
        }
      }
    } catch (_) {}
    return (playResX: 1920, playResY: 1080);
  }

  /// Probes exact source video pixel dimensions (respecting 90/270 rotation metadata)
  static Future<({int width, int height})> _probeVideoPixelSize(
      String inputPath) async {
    try {
      final res = await Process.run(ffmpegPath, ['-i', inputPath]);
      final err = res.stderr.toString();
      final m = RegExp(r'Video:.*?,\s*(\d{2,5})x(\d{2,5})').firstMatch(err);
      if (m != null) {
        final w = int.tryParse(m.group(1)!) ?? 1920;
        final h = int.tryParse(m.group(2)!) ?? 1080;
        if (w > 0 && h > 0) {
          final isRotated =
              RegExp(r'rotation of\s+-?(?:90|270)', caseSensitive: false)
                  .hasMatch(err);
          final effW = ((isRotated ? h : w) ~/ 2) * 2;
          final effH = ((isRotated ? w : h) ~/ 2) * 2;
          return (
            width: effW.clamp(64, 7680),
            height: effH.clamp(64, 7680),
          );
        }
      }
    } catch (_) {}
    return (width: 1920, height: 1080);
  }

  static Future<({int width, int height})> _resolveOutputPixelSize(
    String inputPath, {
    int? targetHeight,
    String aspectRatioMode = 'auto',
  }) async {
    final canvas = resolveTargetCanvas(targetHeight, aspectRatioMode);
    if (canvas != null) return canvas;
    final src = await _probeVideoPixelSize(inputPath);
    if (targetHeight != null && targetHeight > 0 && src.height > 0) {
      final h = (targetHeight ~/ 2) * 2;
      final w = (((src.width * h) / src.height).round() ~/ 2) * 2;
      return (width: w.clamp(64, 7680), height: h.clamp(64, 7680));
    }
    return src;
  }

  static final RegExp _captionEmojiRx = RegExp(
    r'(?:[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{2300}-\u{23FF}\u{2B00}-\u{2BFF}\u{1F1E6}-\u{1F1FF}][\u{1F3FB}-\u{1F3FF}]?(?:\uFE0F)?(?:\u200D[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{2300}-\u{23FF}\u{2B00}-\u{2BFF}][\u{1F3FB}-\u{1F3FF}]?\uFE0F?)*|[0-9#*]\uFE0F?\u20E3)',
    unicode: true,
  );

  static final RegExp _rtlScriptRx =
      RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');

  /// Wraps Urdu/RTL lines in Unicode RLE (\u202B) ... PDF (\u202C) so brackets like
  /// [موسیقی] or (موسیقی) stay properly centered around the Urdu word on export!
  static String _fixUrduBracketsBidi(String text, bool isRtl) {
    if (!isRtl && !_rtlScriptRx.hasMatch(text)) return text;
    return text
        .split('\n')
        .map((line) => '\u202B${line.trim()}\u202C')
        .join('\n');
  }

  /// Renders ALL emoji-containing captions across C1/C2/C3 into 100% Full-Color RGBA PNGs
  /// (using Windows native DirectWrite COLR/CPAL Segoe UI Emoji + exact track fonts, boxes,
  /// strokes, shadows & word-by-word highlights) and builds a single FFmpeg concat demuxer stream!
  static Future<({
    String concatPath,
    bool hasNonEmojiAssCaptions,
    int bandTopPx,
    int bandHeightPx,
    int canvasWidthPx,
  })?> _buildColorEmojiOverlayConcat(
    List<({String tag, List<CaptionItem> captions, CaptionTrackStyle style})>
        tracks,
    String tempDirPath, {
    required int playResX,
    required int playResY,
    void Function(String msg, double frac)? onStatus,
  }) async {
    try {
      bool anyEmoji = false;
      bool anyNonEmoji = false;

      // Pre-load Flutter font families for each track that has emoji captions
      final trackFontFamilies = <int, String?>{};
      final slices = <({
        int trackIdx,
        int startCs,
        int endCs,
        String text,
        CaptionTrackStyle style,
        String? fontFamily,
        int activeWordIdx,
        String animTemplate,
      })>[];

      const wordAnimTemplates = {
        'karaoke',
        'word_pop',
        'word_box',
        'word_glow',
        'word_reveal',
        'word_underline',
      };

      for (int tIdx = 0; tIdx < tracks.length; tIdx++) {
        final tr = tracks[tIdx];
        if (!tr.style.isVisible || tr.captions.isEmpty) continue;
        final cleanCaps = _sanitizeCaptionsForAss(tr.captions);

        bool trackHasEmoji = false;
        for (final c in cleanCaps) {
          if (_captionEmojiRx.hasMatch(c.text)) {
            anyEmoji = true;
            trackHasEmoji = true;
          } else {
            anyNonEmoji = true;
          }
        }
        if (!trackHasEmoji) continue;

        final fPath = resolveCaptionFontPath(tr.style);
        if (fPath != null && fPath.isNotEmpty && File(fPath).existsSync()) {
          trackFontFamilies[tIdx] =
              await StudioFontManager.loadFontFamily(fPath);
        }

        final tpl = tr.style.animationTemplate;
        final isWordAnim = wordAnimTemplates.contains(tpl);

        for (final cap in cleanCaps) {
          if (!_captionEmojiRx.hasMatch(cap.text)) continue;
          final totalCs = (cap.endCs - cap.startCs).clamp(1, 3599999);

          if (isWordAnim) {
            final words = cap.text
                .replaceAll('\n', ' ')
                .trim()
                .split(RegExp(r'\s+'))
                .where((w) => w.isNotEmpty)
                .toList();
            if (words.isEmpty) continue;
            int prevCs = cap.startCs;
            for (int wi = 0; wi < words.length; wi++) {
              final nextCs = (wi == words.length - 1)
                  ? cap.endCs
                  : (cap.startCs + ((totalCs * (wi + 1)) / words.length).round())
                      .clamp(prevCs + 1, cap.endCs);
              if (nextCs <= prevCs) continue;
              slices.add((
                trackIdx: tIdx,
                startCs: prevCs,
                endCs: nextCs,
                text: cap.text.replaceAll('\n', ' ').trim(),
                style: tr.style,
                fontFamily: trackFontFamilies[tIdx],
                activeWordIdx: wi,
                animTemplate: tpl,
              ));
              prevCs = nextCs;
            }
          } else {
            slices.add((
              trackIdx: tIdx,
              startCs: cap.startCs,
              endCs: cap.endCs,
              text: cap.text,
              style: tr.style,
              fontFamily: trackFontFamilies[tIdx],
              activeWordIdx: -1,
              animTemplate: tpl,
            ));
          }
        }
      }

      if (!anyEmoji || slices.isEmpty) return null;
      if (_cancelRequested) throw Exception('Cancelled');

      // Compute tight vertical band covering ALL emoji tracks + cap raster width to 1280px
      // (3x fewer pixels + parallel Isolate fast level-1 PNG -> 20x-30x faster than Skia libpng!)
      final shortRef = math.min(playResX, playResY) / 1080.0;
      double minY = playResY.toDouble();
      double maxY = 0.0;
      for (final s in slices) {
        final cy = s.style.yPosition.clamp(0.0, 1.0) * playResY;
        final fontPx = (s.style.fontSize * 2.15 * shortRef).clamp(24.0, 420.0);
        final pad = fontPx * 1.55;
        if (cy - pad < minY) minY = cy - pad;
        if (cy + pad > maxY) maxY = cy + pad;
      }
      final int bandTopPx =
          ((minY.floor().clamp(0, math.max(0, playResY - 64))) ~/ 2) * 2;
      final int bandBottomPx =
          ((maxY.ceil().clamp(bandTopPx + 64, playResY)) ~/ 2) * 2;
      final int bandHeightPx = (bandBottomPx - bandTopPx).clamp(64, playResY);

      double renderScale = math.min(1.0, 1280.0 / math.max(1, playResX));
      if ((playResX * renderScale) * (bandHeightPx * renderScale) > 340000) {
        renderScale = math.min(renderScale, 0.5);
      }
      final int pngW = (((playResX * renderScale).round()) ~/ 2) * 2;
      final int pngH = (((bandHeightPx * renderScale).round()) ~/ 2) * 2;

      final emojiDir = Directory(p.join(tempDirPath, 'color_emojis'));
      emojiDir.createSync(recursive: true);

      // 1. Write reusable fully transparent PNG instantly via fast RGBA PNG encoder (zero GPU wait!)
      final emptyPngPath = p.join(emojiDir.path, 'empty.png');
      await _writeFastRgbaPngFile(
        emptyPngPath,
        Uint8List(pngW * pngH * 4),
        pngW,
        pngH,
      );

      // 2. Collect sorted sweep-line time boundaries (in centiseconds)
      final boundarySet = <int>{0};
      for (final s in slices) {
        boundarySet.add(s.startCs);
        boundarySet.add(s.endCs);
      }
      final boundaries = boundarySet.toList()..sort();

      final frameCache = <String, String>{};
      final concatBuf = StringBuffer();
      int frameIdx = 0;
      final totalIntervals = math.max(1, boundaries.length - 1);
      int lastStatusMs = 0;

      // Parallel multi-core PNG compression workers (keeps all CPU cores busy!)
      final int maxWorkers =
          (Platform.numberOfProcessors - 1).clamp(2, 6).toInt();
      final pendingWrites = <Future<void>>[];

      Future<void> flushOneWriteIfBusy() async {
        if (pendingWrites.length >= maxWorkers) {
          await pendingWrites.removeAt(0);
        }
      }

      String ffConcatPath(String path) =>
          path.replaceAll('\\', '/').replaceAll("'", "'\\''");

      for (int i = 0; i < boundaries.length - 1; i++) {
        if (_cancelRequested) throw Exception('Cancelled');
        final t0 = boundaries[i];
        final t1 = boundaries[i + 1];
        if (t1 <= t0) continue;
        final midCs = (t0 + t1) ~/ 2;
        final durSec = (t1 - t0) / 100.0;

        final active = slices
            .where((s) => s.startCs <= midCs && s.endCs > midCs)
            .toList()
          ..sort((a, b) => a.trackIdx.compareTo(b.trackIdx));

        String pngPath;
        if (active.isEmpty) {
          pngPath = emptyPngPath;
        } else {
          final cacheKey = active
              .map((a) => '${a.trackIdx}|${a.activeWordIdx}|${a.text}')
              .join('||');
          final cached = frameCache[cacheKey];
          if (cached != null) {
            pngPath = cached;
          } else {
            pngPath = p.join(emojiDir.path, 'emo_${frameIdx++}.png');
            final rawRgba = await _rasterizeColorEmojiFrameRgba(
              active,
              playResX: playResX,
              playResY: playResY,
              bandTopPx: bandTopPx,
              pngWidth: pngW,
              pngHeight: pngH,
              renderScale: renderScale,
            );
            if (rawRgba == null) return null;
            frameCache[cacheKey] = pngPath;

            await flushOneWriteIfBusy();
            final targetPath = pngPath;
            final bytesCopy = rawRgba;
            pendingWrites.add(
              _writeFastRgbaPngFile(
                targetPath,
                bytesCopy,
                pngW,
                pngH,
              ),
            );

            // Keep UI & Cancel button silky responsive without adding heavy sleep overhead
            final nowMs = DateTime.now().millisecondsSinceEpoch;
            if (nowMs - lastStatusMs >= 160) {
              lastStatusMs = nowMs;
              final frac = ((i + 1) / totalIntervals).clamp(0.0, 1.0);
              onStatus?.call(
                'Preparing Color Emoji Captions (${(frac * 100).round()}%)...',
                frac,
              );
              await Future<void>.delayed(const Duration(milliseconds: 1));
            }
          }
        }

        concatBuf.writeln("file '${ffConcatPath(pngPath)}'");
        concatBuf.writeln('duration ${durSec.toStringAsFixed(3)}');
      }

      if (pendingWrites.isNotEmpty) {
        await Future.wait(pendingWrites);
      }
      if (_cancelRequested) throw Exception('Cancelled');

      // Trailing transparent frame + mandatory duplicate last line for FFmpeg concat demuxer
      concatBuf.writeln("file '${ffConcatPath(emptyPngPath)}'");
      concatBuf.writeln('duration 0.250');
      concatBuf.writeln("file '${ffConcatPath(emptyPngPath)}'");

      final concatPath = p.join(emojiDir.path, 'emoji_concat.txt');
      await File(concatPath).writeAsString(concatBuf.toString(), encoding: utf8);
      return (
        concatPath: concatPath,
        hasNonEmojiAssCaptions: anyNonEmoji,
        bandTopPx: bandTopPx,
        bandHeightPx: bandHeightPx,
        canvasWidthPx: playResX,
      );
    } catch (e) {
      if (_cancelRequested) rethrow;
      return null;
    }
  }

  /// Splits a string into alternating normal-text runs and emoji runs so stroke outlines
  /// apply ONLY to letters while emojis render in 100% pure Windows Full Color!
  static List<({String text, bool isEmoji})> _splitTextAndEmojiRuns(
      String input) {
    final runs = <({String text, bool isEmoji})>[];
    int cursor = 0;
    for (final m in _captionEmojiRx.allMatches(input)) {
      if (m.start > cursor) {
        runs.add((text: input.substring(cursor, m.start), isEmoji: false));
      }
      runs.add((text: m.group(0)!, isEmoji: true));
      cursor = m.end;
    }
    if (cursor < input.length) {
      runs.add((text: input.substring(cursor), isEmoji: false));
    }
    return runs;
  }

  static final List<int> _pngCrcTable = List<int>.generate(256, (n) {
    int c = n;
    for (int k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
    }
    return c & 0xFFFFFFFF;
  });

  static int _pngCrc32(List<int> bytes) {
    int c = 0xFFFFFFFF;
    for (int i = 0; i < bytes.length; i++) {
      c = _pngCrcTable[(c ^ bytes[i]) & 0xFF] ^ (c >>> 8);
    }
    return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  /// Ultra-fast RFC-2083 RGBA PNG encoder (filter=None, native C ZLib level 1)
  /// Runs ~25x faster than Skia libpng & safe to call inside parallel Isolate.run workers!
  static void _writeFastRgbaPngFileSync(
    String outPath,
    Uint8List rgba,
    int width,
    int height,
  ) {
    final rowBytes = width * 4;
    final raw = Uint8List(height * (rowBytes + 1));
    for (int y = 0; y < height; y++) {
      final dst = y * (rowBytes + 1);
      raw[dst] = 0; // PNG Filter type 0 (None)
      raw.setRange(dst + 1, dst + 1 + rowBytes, rgba, y * rowBytes);
    }

    final compressed = ZLibCodec(level: 1).encode(raw);

    Uint8List makeChunk(String tag, List<int> data) {
      final tagBytes = tag.codeUnits;
      final crcInput = Uint8List(4 + data.length)
        ..setRange(0, 4, tagBytes)
        ..setRange(4, 4 + data.length, data);
      final crc = _pngCrc32(crcInput);
      final chunk = Uint8List(12 + data.length);
      final bd = ByteData.sublistView(chunk);
      bd.setUint32(0, data.length, Endian.big);
      chunk.setRange(4, 8 + data.length, crcInput);
      bd.setUint32(8 + data.length, crc, Endian.big);
      return chunk;
    }

    final ihdrData = Uint8List(13);
    final ihdrBd = ByteData.sublistView(ihdrData);
    ihdrBd.setUint32(0, width, Endian.big);
    ihdrBd.setUint32(4, height, Endian.big);
    ihdrData[8] = 8; // 8-bit depth
    ihdrData[9] = 6; // RGBA color type

    final ihdr = makeChunk('IHDR', ihdrData);
    final idat = makeChunk('IDAT', compressed);
    final iend = makeChunk('IEND', const []);

    final out = Uint8List(8 + ihdr.length + idat.length + iend.length);
    out.setRange(0, 8, const [137, 80, 78, 71, 13, 10, 26, 10]);
    int off = 8;
    out.setRange(off, off + ihdr.length, ihdr);
    off += ihdr.length;
    out.setRange(off, off + idat.length, idat);
    off += idat.length;
    out.setRange(off, off + iend.length, iend);

    File(outPath).writeAsBytesSync(out);
  }

  static Future<void> _writeFastRgbaPngFile(
    String outPath,
    Uint8List rgba,
    int width,
    int height,
  ) =>
      Isolate.run(() => _writeFastRgbaPngFileSync(outPath, rgba, width, height));

  /// Rasterizes one transparent RGBA caption frame (skips slow Skia libpng compression!)
  static Future<Uint8List?> _rasterizeColorEmojiFrameRgba(
    List<({
      int trackIdx,
      int startCs,
      int endCs,
      String text,
      CaptionTrackStyle style,
      String? fontFamily,
      int activeWordIdx,
      String animTemplate,
    })> activeSlices, {
    required int playResX,
    required int playResY,
    required int bandTopPx,
    required int pngWidth,
    required int pngHeight,
    double renderScale = 1.0,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, pngWidth.toDouble(), pngHeight.toDouble()),
    );
    if (renderScale != 1.0) {
      canvas.scale(renderScale, renderScale);
    }
    if (bandTopPx > 0) {
      canvas.translate(0.0, -bandTopPx.toDouble());
    }
    final shortRef = math.min(playResX, playResY) / 1080.0;

    for (final item in activeSlices) {
      final style = item.style;
      final fontSizePx =
          (style.fontSize * 2.15 * shortRef).clamp(16.0, 420.0).toDouble();
      final maxTextW =
          (playResX * 0.86).clamp(320.0, playResX - 48.0).toDouble();
      final textDir = style.isRtl ? TextDirection.rtl : TextDirection.ltr;

      final primaryCol = ColorUtils.parseColor(style.textColorHex);
      final hiHex = style.karaokeHighlightColorHex.trim().isEmpty
          ? '#06B6D4'
          : style.karaokeHighlightColorHex;
      final hiCol = ColorUtils.parseColor(hiHex);
      final strokeCol = ColorUtils.parseColor(style.strokeColorHex);
      final bgCol = ColorUtils.parseColor(style.bgColorHex);
      final shadowCol = ColorUtils.parseColor(style.shadowColorHex);

      final strokeW = style.hasStroke
          ? (style.strokeWidth * 3.2 * shortRef).clamp(1.2, 40.0).toDouble()
          : 0.0;
      final dropShadows = style.hasShadow
          ? <Shadow>[
              Shadow(
                color: shadowCol.withAlpha(
                    (style.shadowOpacity.clamp(0.0, 1.0) * 255).round()),
                blurRadius:
                    (style.shadowBlur * 2.0 * shortRef).clamp(0.0, 48.0),
                offset: Offset(
                  (style.shadowDistance * 2.0 * shortRef).clamp(0.0, 32.0),
                  (style.shadowDistance * 2.0 * shortRef).clamp(0.0, 32.0),
                ),
              ),
            ]
          : null;

      List<InlineSpan> buildSpans({required bool strokePass}) {
        final spans = <InlineSpan>[];
        final fw = style.isBold ? FontWeight.bold : FontWeight.normal;
        final fs = style.isItalic ? FontStyle.italic : FontStyle.normal;
        final lineH = style.isRtl ? 1.40 : 1.25;

        void emitSegment(
          String segText, {
          required Color fillCol,
          bool underline = false,
          bool wordBoxBg = false,
          bool wordGlow = false,
        }) {
          for (final run in _splitTextAndEmojiRuns(segText)) {
            if (run.isEmoji) {
              // On stroke pass, keep emoji transparent so text layout matches 100% without dark strokes on emoji!
              spans.add(TextSpan(
                text: run.text,
                style: TextStyle(
                  fontSize: fontSizePx * 1.04,
                  fontFamily: 'Segoe UI Emoji',
                  height: lineH,
                  color: strokePass ? const Color(0x00000000) : null,
                  shadows: strokePass ? null : dropShadows,
                ),
              ));
            } else {
              if (strokePass) {
                spans.add(TextSpan(
                  text: run.text,
                  style: TextStyle(
                    fontSize: fontSizePx,
                    fontWeight: fw,
                    fontStyle: fs,
                    height: lineH,
                    fontFamily: item.fontFamily,
                    fontFamilyFallback: const [
                      'Nirmala UI',
                      'Tahoma',
                      'Arial',
                    ],
                    foreground: Paint()
                      ..style = PaintingStyle.stroke
                      ..strokeWidth = strokeW
                      ..strokeJoin = StrokeJoin.round
                      ..color = strokeCol,
                  ),
                ));
              } else {
                final segShadows = <Shadow>[
                  if (dropShadows != null) ...dropShadows,
                  if (wordGlow) ...[
                    Shadow(color: hiCol, blurRadius: 18 * shortRef),
                    Shadow(
                        color: hiCol.withAlpha(200), blurRadius: 34 * shortRef),
                  ],
                ];
                spans.add(TextSpan(
                  text: run.text,
                  style: TextStyle(
                    fontSize: fontSizePx,
                    fontWeight: fw,
                    fontStyle: fs,
                    height: lineH,
                    fontFamily: item.fontFamily,
                    fontFamilyFallback: const [
                      'Nirmala UI',
                      'Tahoma',
                      'Arial',
                    ],
                    color: fillCol,
                    decoration: underline
                        ? TextDecoration.underline
                        : TextDecoration.none,
                    decorationColor: fillCol,
                    background: wordBoxBg ? (Paint()..color = hiCol) : null,
                    shadows: segShadows.isEmpty ? null : segShadows,
                  ),
                ));
              }
            }
          }
        }

        final bidiText = _fixUrduBracketsBidi(item.text, style.isRtl);
        if (item.activeWordIdx >= 0) {
          final words = bidiText
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty)
              .toList();
          final tpl = item.animTemplate;
          final limit = tpl == 'word_reveal'
              ? (item.activeWordIdx + 1).clamp(0, words.length)
              : words.length;
          for (int wi = 0; wi < limit; wi++) {
            final isActive = wi == item.activeWordIdx;
            final isSpoken = wi <= item.activeWordIdx;
            Color wCol = primaryCol;
            bool under = false;
            bool boxBg = false;
            bool glow = false;

            switch (tpl) {
              case 'karaoke':
                wCol = isSpoken ? hiCol : primaryCol;
                break;
              case 'word_pop':
                wCol = isActive ? hiCol : primaryCol;
                break;
              case 'word_box':
                wCol = isActive ? Colors.white : primaryCol;
                boxBg = isActive;
                break;
              case 'word_glow':
                wCol = isActive ? hiCol : primaryCol;
                glow = isActive;
                break;
              case 'word_reveal':
                wCol = hiCol;
                break;
              case 'word_underline':
                wCol = isActive ? hiCol : primaryCol;
                under = isActive;
                break;
            }
            emitSegment(
              words[wi],
              fillCol: wCol,
              underline: under,
              wordBoxBg: boxBg,
              wordGlow: glow,
            );
            if (wi < limit - 1) {
              spans.add(TextSpan(
                text: ' ',
                style: TextStyle(fontSize: fontSizePx, height: lineH),
              ));
            }
          }
        } else {
          emitSegment(
            bidiText,
            fillCol: primaryCol,
            wordGlow: item.animTemplate == 'neon_glow',
          );
        }
        return spans;
      }

      final fillPainter = TextPainter(
        text: TextSpan(children: buildSpans(strokePass: false)),
        textAlign: TextAlign.center,
        textDirection: textDir,
      )..layout(maxWidth: maxTextW);

      final centerX = style.xPosition.clamp(-2.0, 3.0) * playResX;
      final centerY = style.yPosition.clamp(-2.0, 3.0) * playResY;
      final topLeft = Offset(
        centerX - fillPainter.width / 2.0,
        centerY - fillPainter.height / 2.0,
      );

      // 1. Optional Rounded / Pill Background Box
      if (style.hasBackgroundBox && style.bgOpacity > 0.02) {
        final isPill = item.animTemplate == 'highlight_pill';
        final padX = fontSizePx * (isPill ? 0.58 : 0.40);
        final padY = fontSizePx * (isPill ? 0.24 : 0.18);
        final boxRect = Rect.fromLTWH(
          topLeft.dx - padX,
          topLeft.dy - padY,
          fillPainter.width + padX * 2,
          fillPainter.height + padY * 2,
        );
        final radius = isPill ? (boxRect.height / 2.0) : (18.0 * shortRef);
        canvas.drawRRect(
          RRect.fromRectAndRadius(boxRect, Radius.circular(radius)),
          Paint()
            ..color = bgCol.withAlpha(
                (style.bgOpacity.clamp(0.0, 1.0) * 255).round()),
        );
      }

      // 2. Stroke Outline Pass (letters only — emojis stay transparent on this pass)
      if (style.hasStroke && strokeW >= 0.6) {
        final strokePainter = TextPainter(
          text: TextSpan(children: buildSpans(strokePass: true)),
          textAlign: TextAlign.center,
          textDirection: textDir,
        )..layout(maxWidth: maxTextW);
        strokePainter.paint(canvas, topLeft);
      }

      // 3. Crisp Fill + 100% Full-Color Emoji Pass
      fillPainter.paint(canvas, topLeft);
    }

    final pic = recorder.endRecording();
    final img = await pic.toImage(pngWidth, pngHeight);
    final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    img.dispose();
    pic.dispose();
    if (bd == null) return null;
    return Uint8List.fromList(
      bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes),
    );
  }

  static String _toAssInlineBgr(dynamic color) {
    final b = (color.blue as int).toRadixString(16).padLeft(2, '0').toUpperCase();
    final g = (color.green as int).toRadixString(16).padLeft(2, '0').toUpperCase();
    final r = (color.red as int).toRadixString(16).padLeft(2, '0').toUpperCase();
    return '&H$b$g$r&';
  }

  static String _toAssInlineAlpha(double opacity) {
    final a = ((1.0 - opacity.clamp(0.0, 1.0)) * 255)
        .round()
        .clamp(0, 255)
        .toRadixString(16)
        .padLeft(2, '0')
        .toUpperCase();
    return '&H$a&';
  }

  /// Builds a clean ASS vector drawing rounded rectangle path (0..w, 0..h)
  /// Replaces libass BorderStyle=3 so Urdu/Nastaleeq boxes are 100% smooth & unbroken
  static String _buildRoundedRectAssPath(int w, int h, int radius) {
    final r = math.min(radius, math.min(w ~/ 2, h ~/ 2)).clamp(0, 200);
    if (r <= 1) {
      return 'm 0 0 l $w 0 l $w $h l 0 $h';
    }
    final k = (r * 0.448).round();
    return 'm $r 0 '
        'l ${w - r} 0 '
        'b ${w - k} 0 $w $k $w $r '
        'l $w ${h - r} '
        'b $w ${h - k} ${w - k} $h ${w - r} $h '
        'l $r $h '
        'b $k $h 0 ${h - k} 0 ${h - r} '
        'l 0 $r '
        'b 0 $k $k 0 $r 0';
  }

  static Future<void> _runWithProgress(
    List<String> args, {
    double? totalDurationSec,
    void Function(double progress)? onProgress,
  }) async {
    final int runGen = _taskGeneration;
    if (_cancelRequested) throw Exception('Cancelled');
    final process = await Process.start(ffmpegPath, args);
    if (_cancelRequested || runGen != _taskGeneration) {
      try {
        process.kill(ProcessSignal.sigkill);
      } catch (_) {}
      throw Exception('Cancelled');
    }
    _activeProcess = process;
    // Drain stdout asynchronously so FFmpeg can NEVER deadlock on a full Windows pipe buffer!
    final stdoutDrain = process.stdout.drain<void>().catchError((_) {});
    final timeReg = RegExp(r'time=(\d+):(\d+):(\d+\.\d+)');
    final errBuf = StringBuffer();

    try {
      await for (final line in process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())) {
        if (_cancelRequested || runGen != _taskGeneration) {
          try {
            process.kill(ProcessSignal.sigkill);
          } catch (_) {}
          throw Exception('Cancelled');
        }
        errBuf.writeln(line);
        if (totalDurationSec != null &&
            totalDurationSec > 0 &&
            onProgress != null) {
          final tm = timeReg.firstMatch(line);
          if (tm != null) {
            final cur = (double.parse(tm.group(1)!) * 3600) +
                (double.parse(tm.group(2)!) * 60) +
                double.parse(tm.group(3)!);
            onProgress((cur / totalDurationSec).clamp(0.0, 0.99));
          }
        }
      }

      final code = await process.exitCode;
      await stdoutDrain;
      if (_cancelRequested || runGen != _taskGeneration) {
        throw Exception('Cancelled');
      }
      if (code != 0) {
        // Auto-fallback for legacy FFmpeg (<7.0) if `-/filter_complex` is unrecognized
        if (code == -1414549496 && args.contains('-/filter_complex')) {
          final legacyArgs = args
              .map((a) => a == '-/filter_complex' ? '-filter_complex_script' : a)
              .toList();
          await _runWithProgress(
            legacyArgs,
            totalDurationSec: totalDurationSec,
            onProgress: onProgress,
          );
          return;
        }
        // Strip verbose FFmpeg version/configuration banner so popup shows the REAL error!
        final meaningful = errBuf
            .toString()
            .split('\n')
            .map((l) => l.trim())
            .where((l) =>
                l.isNotEmpty &&
                !l.startsWith('ffmpeg version ') &&
                !l.startsWith('built with ') &&
                !l.startsWith('configuration:') &&
                !RegExp(r'^lib(av|sw|postproc)').hasMatch(l))
            .toList();
        final tail = meaningful.length > 10
            ? meaningful.sublist(meaningful.length - 10)
            : meaningful;
        final summary =
            tail.isNotEmpty ? tail.join('\n') : errBuf.toString().trim();
        throw Exception('FFmpeg Error (exit $code):\n$summary');
      }
      onProgress?.call(1.0);
    } finally {
      if (_activeProcess == process) _activeProcess = null;
    }
  }

  static Future<void> _runWithGpuFallback(
    List<String> Function(String activeGpu) buildArgs, {
    double? totalDurationSec,
    void Function(double progress)? onProgress,
  }) async {
    if (_cancelRequested) throw Exception('Cancelled');
    if (gpuMode == 'cpu' && !_gpuAutoChecked) {
      await autoDetectGpu();
    }
    try {
      await _runWithProgress(
        buildArgs(gpuMode),
        totalDurationSec: totalDurationSec,
        onProgress: onProgress,
      );
    } catch (e) {
      if (_cancelRequested) rethrow;
      if (gpuMode != 'cpu') {
        gpuMode = 'cpu';
        await _runWithProgress(
          buildArgs('cpu'),
          totalDurationSec: totalDurationSec,
          onProgress: onProgress,
        );
      } else {
        rethrow;
      }
    }
  }

  /// Generates an animated .ASS subtitle file supporting ALL 6 animation templates
  /// (including CapCut Word-by-Word Karaoke), smooth rounded vector background boxes
  /// (fixes broken Urdu/Nastaleeq boxes), custom colors, stroke outline & RTL fonts
  /// Formats integer centiseconds (1/100s) directly to ASS time `H:MM:SS.CC`
  static String _formatCsToAssTime(int totalCs) {
    final safe = totalCs.clamp(0, 3599999);
    final hours = safe ~/ 360000;
    final mins = (safe % 360000) ~/ 6000;
    final secs = (safe % 6000) ~/ 100;
    final cs = safe % 100;
    return '$hours:'
        '${mins.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')}.'
        '${cs.toString().padLeft(2, '0')}';
  }

  /// Strict De-Overlap & De-Duplicate Sanitizer for ASS Export:
  /// Guarantees captions are strictly sorted, non-overlapping at centisecond precision,
  /// and never emit duplicate back-to-back lines that flash twice in libass!
  static List<({int startCs, int endCs, String text})> _sanitizeCaptionsForAss(
    List<CaptionItem> captions,
  ) {
    final sorted = captions
        .map((c) => (
              startCs: (c.startSec.clamp(0.0, 35999.0) * 100).round(),
              endCs: (c.endSec.clamp(0.0, 35999.0) * 100).round(),
              text: c.text
                  .trim()
                  .replaceAll('{', '(')
                  .replaceAll('}', ')')
                  .replaceAll('\r\n', '\n'),
            ))
        .where((e) => e.text.isNotEmpty)
        .toList()
      ..sort((a, b) {
        final cmp = a.startCs.compareTo(b.startCs);
        return cmp != 0 ? cmp : a.endCs.compareTo(b.endCs);
      });

    final clean = <({int startCs, int endCs, String text})>[];
    for (final item in sorted) {
      int st = item.startCs;
      int en = item.endCs > st + 4 ? item.endCs : st + 15;

      if (clean.isNotEmpty) {
        final prev = clean.last;
        // Skip accidental near-duplicate identical text emitted back-to-back (< 250ms apart)
        if (prev.text == item.text && (st - prev.endCs).abs() <= 25) {
          clean[clean.length - 1] = (
            startCs: prev.startCs,
            endCs: math.max(prev.endCs, en),
            text: prev.text,
          );
          continue;
        }
        // Strictly eliminate ANY overlap so libass NEVER draws two captions on the same frame
        if (prev.endCs > st) {
          if (st - prev.startCs >= 10) {
            clean[clean.length - 1] = (
              startCs: prev.startCs,
              endCs: st,
              text: prev.text,
            );
          } else {
            st = prev.endCs;
            if (en <= st + 4) en = st + 15;
          }
        }
      }
      if (en > st) {
        clean.add((startCs: st, endCs: en, text: item.text));
      }
    }
    return clean;
  }

  /// Generates an animated .ASS subtitle file supporting ALL 26 animation templates:
  /// - Uses NATIVE Single-Dialogue ASS Karaoke (`KaraokeStyle` + `\k`) for Word-by-Word Karaoke
  ///   so exported lines NEVER flicker, blink, or appear twice!
  /// - Uses strict centisecond De-Overlap + Exact Boundary Lock for all other word animations
  /// - Smooth rounded vector background boxes (fixes broken Urdu/Nastaleeq boxes), stroke & RTL
  /// Copies all unique .ttf / .otf fonts used across C1, C2, C3 into a single temporary
  /// fonts folder so FFmpeg's libass (`:fontsdir='...'`) renders ALL tracks' different fonts
  /// simultaneously (e.g., C1 Urdu Nastaleeq + C2 English Montserrat + C3 Pashto Amiri)!
  static Future<String> _prepareMultiTrackFontsDir(
    List<CaptionTrackStyle> styles,
    String tempDirPath,
  ) async {
    final fontsDir = Directory(p.join(tempDirPath, 'fonts'));
    final copied = <String>{};
    for (final st in styles) {
      final fPath = resolveCaptionFontPath(st);
      if (fPath == null || fPath.isEmpty) continue;
      final src = File(fPath);
      if (!src.existsSync()) continue;
      final lower = fPath.toLowerCase();
      if (copied.contains(lower)) continue;
      try {
        if (!fontsDir.existsSync()) fontsDir.createSync(recursive: true);
        final destName = '${copied.length}_${p.basename(fPath)}';
        await src.copy(p.join(fontsDir.path, destName));
        copied.add(lower);
      } catch (_) {}
    }
    if (copied.isEmpty || !fontsDir.existsSync()) return '';
    final safeDir = fontsDir.path.replaceAll('\\', '/').replaceAll(':', '\\:');
    return ":fontsdir='$safeDir'";
  }

  /// Single-track wrapper (backwards-compatible) -> delegates to Multi-Track ASS Generator
  static Future<String> generateAnimatedAssFile(
    List<CaptionItem> captions,
    CaptionTrackStyle style,
    String outputAssPath, {
    int playResX = 1920,
    int playResY = 1080,
  }) {
    return generateMultiTrackAnimatedAssFile(
      [(tag: 'C1', captions: captions, style: style)],
      outputAssPath,
      playResX: playResX,
      playResY: playResY,
    );
  }

  /// World-Class Multi-Track Animated .ASS Generator (C1 + C2 + C3 Simultaneously!):
  /// - Each track gets its OWN namespaced ASS styles (BoxDraw_C1/C2/C3, TextStyle_C1/C2/C3,
  ///   KaraokeStyle_C1/C2/C3, GlowStyle_C1/C2/C3) with independent Font, Colors, Y-Pos, RTL & Animation!
  /// - Uses Native Single-Dialogue ASS Karaoke (`\k`) for zero flicker & zero double lines!
  static Future<String> generateMultiTrackAnimatedAssFile(
    List<({String tag, List<CaptionItem> captions, CaptionTrackStyle style})>
        tracks,
    String outputAssPath, {
    int playResX = 1920,
    int playResY = 1080,
    bool skipEmojiCaptions = false,
  }) async {
    final rtlRx =
        RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');
    const sliceWordTemplates = {
      'word_pop',
      'word_box',
      'word_glow',
      'word_reveal',
      'word_underline',
    };

    final stylesBuf = StringBuffer();
    final eventsBuf = StringBuffer();

    for (int tIdx = 0; tIdx < tracks.length; tIdx++) {
      final track = tracks[tIdx];
      final style = track.style;
      if (!style.isVisible || track.captions.isEmpty) continue;

      final safeTag = track.tag.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
      final suffix = safeTag.isEmpty ? 'T$tIdx' : safeTag;
      final layerBase = tIdx * 3; // C1: 0,1,2 | C2: 3,4,5 | C3: 6,7,8

      String fontName = 'Arial';
      final fPath = resolveCaptionFontPath(style);
      if (fPath != null && fPath.isNotEmpty && File(fPath).existsSync()) {
        fontName = extractFontFamilyName(fPath);
      }

      final primaryCol = ColorUtils.parseColor(style.textColorHex);
      final hiHex = style.karaokeHighlightColorHex.trim().isEmpty
          ? '#06B6D4'
          : style.karaokeHighlightColorHex;
      final hiCol = ColorUtils.parseColor(hiHex);
      final strokeCol = ColorUtils.parseColor(style.strokeColorHex);
      final bgCol = ColorUtils.parseColor(style.bgColorHex);
      final shadowCol = ColorUtils.parseColor(style.shadowColorHex);

      final primaryAss = ColorUtils.toAssColor(primaryCol);
      final hiAss = ColorUtils.toAssColor(hiCol);
      final strokeAss = ColorUtils.toAssColor(strokeCol);
      final bgAss = ColorUtils.toAssColorWithOpacity(bgCol, style.bgOpacity);
      final shadowAss = style.hasShadow
          ? ColorUtils.toAssColorWithOpacity(shadowCol, style.shadowOpacity)
          : '&HFF000000';

      final baseBgr = _toAssInlineBgr(primaryCol);
      final hiBgr = _toAssInlineBgr(hiCol);
      final bgBgr = _toAssInlineBgr(bgCol);
      final bgAlpha = _toAssInlineAlpha(style.bgOpacity);

      final assFontSize = (style.fontSize * 2.4).round().clamp(16, 650);
      final assStroke =
          style.hasStroke ? (style.strokeWidth * 1.8).clamp(0.5, 24.0) : 0.0;
      final assShadowDepth = style.hasShadow
          ? (style.shadowDistance * 1.6).clamp(0.5, 24.0)
          : 0.0;
      final shadowBlurTag = (style.hasShadow &&
              style.shadowBlur >= 0.8 &&
              style.animationTemplate != 'blur_focus')
          ? '\\blur${(style.shadowBlur * (style.hasStroke ? 0.35 : 0.14)).toStringAsFixed(1)}'
          : '';
      final boldFlag = style.isBold ? -1 : 0;
      final italicFlag = style.isItalic ? -1 : 0;
      final centerX = (style.xPosition.clamp(-2.0, 3.0) * playResX).round();
      final yPx = (style.yPosition.clamp(-2.0, 3.0) * playResY).round();
      final tpl = style.animationTemplate;
      final isPill = tpl == 'highlight_pill';
      final isSliceWordAnim = sliceWordTemplates.contains(tpl);
      final isGlowStyle = tpl == 'neon_glow' || tpl == 'word_glow';
      final drawBox = style.hasBackgroundBox && style.bgOpacity > 0.02;
      final maxBoxW = (playResX * 0.88).round().clamp(320, playResX - 40).toInt();

      stylesBuf.writeln(
          'Style: BoxDraw_$suffix,Arial,20,$bgAss,&HFF000000,&HFF000000,&HFF000000,0,0,0,0,100,100,0,0,1,0,0,5,0,0,0,1');
      stylesBuf.writeln(
          'Style: GlowStyle_$suffix,$fontName,$assFontSize,$primaryAss,&H000000FF,$primaryAss,&H00000000,$boldFlag,$italicFlag,0,0,100,100,0,0,1,0,0,5,60,60,40,1');
      stylesBuf.writeln(
          'Style: TextStyle_$suffix,$fontName,$assFontSize,$primaryAss,&H000000FF,$strokeAss,$shadowAss,$boldFlag,$italicFlag,0,0,100,100,0,0,1,${assStroke.toStringAsFixed(1)},${assShadowDepth.toStringAsFixed(1)},5,60,60,40,1');
      stylesBuf.writeln(
          'Style: KaraokeStyle_$suffix,$fontName,$assFontSize,$hiAss,$primaryAss,$strokeAss,$shadowAss,$boldFlag,$italicFlag,0,0,100,100,0,0,1,${assStroke.toStringAsFixed(1)},${assShadowDepth.toStringAsFixed(1)},5,60,60,40,1');

      ({int w, int h, int r}) estimateBoxSize(String rawText) {
        final hasRtlScript = style.isRtl || rtlRx.hasMatch(rawText);
        final padX = (assFontSize * (isPill ? 0.90 : 0.65)).round();
        final padY = (assFontSize * (isPill ? 0.36 : 0.28)).round();
        final maxInnerW = (maxBoxW - padX * 2).clamp(200, maxBoxW);

        final rawLines = rawText.split('\n');
        double maxLineW = 0.0;
        int totalVisualLines = 0;

        for (final ln in rawLines) {
          final t = ln.trim();
          if (t.isEmpty) continue;
          double lw = 0.0;
          for (final rune in t.runes) {
            final ch = String.fromCharCode(rune);
            if (ch == ' ') {
              lw += assFontSize * 0.32;
            } else if (rtlRx.hasMatch(ch)) {
              lw += assFontSize * 0.50;
            } else if (RegExp(r'[A-ZMW@#%]').hasMatch(ch)) {
              lw += assFontSize * 0.64;
            } else if (RegExp(r'[ilI1.,!|:\x27]').hasMatch(ch)) {
              lw += assFontSize * 0.30;
            } else {
              lw += assFontSize * 0.56;
            }
          }
          if (style.isBold) lw *= 1.05;
          final wrappedLines = math.max(1, (lw / maxInnerW).ceil());
          totalVisualLines += wrappedLines;
          final clampedW = math.min(lw, maxInnerW.toDouble());
          if (clampedW > maxLineW) maxLineW = clampedW;
        }

        if (totalVisualLines == 0) totalVisualLines = 1;
        final lineH = assFontSize * (hasRtlScript ? 1.52 : 1.26);
        final int minBoxW = math.min((assFontSize * 2.2).round(), maxBoxW);
        final int boxW = (maxLineW + padX * 2)
            .round()
            .clamp(minBoxW, math.max(minBoxW, maxBoxW))
            .toInt();
        final int maxBoxH = (playResY * 0.95).round();
        final int minBoxH = math.min((assFontSize * 1.35).round(), maxBoxH);
        final int boxH = (totalVisualLines * lineH + padY * 2)
            .round()
            .clamp(minBoxH, math.max(minBoxH, maxBoxH))
            .toInt();
        final int radius = isPill ? (boxH ~/ 2) : 22;
        return (w: boxW, h: boxH, r: radius);
      }

      String buildAnimInnerTag() {
        switch (tpl) {
          case 'pop_up':
            return r'\an5\pos(' '$centerX,$yPx' r')\fscx65\fscy65\t(0,110,\fscx112\fscy112)\t(110,200,\fscx100\fscy100)';
          case 'elastic_bounce':
            return r'\an5\pos(' '$centerX,$yPx' r')\fscx45\fscy45\t(0,110,\fscx118\fscy118)\t(110,190,\fscx93\fscy93)\t(190,260,\fscx105\fscy105)\t(260,320,\fscx100\fscy100)';
          case 'zoom_in':
            return r'\an5\pos(' '$centerX,$yPx' r')\fscx82\fscy82\t(0,220,\fscx100\fscy100)\fad(120,100)';
          case 'zoom_out_punch':
            return r'\an5\pos(' '$centerX,$yPx' r')\fscx138\fscy138\t(0,180,\fscx97\fscy97)\t(180,250,\fscx100\fscy100)\fad(70,80)';
          case 'heartbeat_pulse':
            return r'\an5\pos(' '$centerX,$yPx' r')\t(0,140,\fscx109\fscy109)\t(140,280,\fscx100\fscy100)\t(420,560,\fscx106\fscy106)\t(560,720,\fscx100\fscy100)';
          case 'stretch_pop':
            return r'\an5\pos(' '$centerX,$yPx' r')\fscx145\fscy62\t(0,130,\fscx94\fscy108)\t(130,230,\fscx100\fscy100)';
          case 'slide_up':
            final startY = yPx + 54;
            return r'\an5\move(' '$centerX,$startY,$centerX,$yPx,0,180' r')\fad(140,100)';
          case 'slide_down':
            final startY = yPx - 54;
            return r'\an5\move(' '$centerX,$startY,$centerX,$yPx,0,180' r')\fad(140,100)';
          case 'slide_left':
            final startX = centerX - 110;
            return r'\an5\move(' '$startX,$yPx,$centerX,$yPx,0,200' r')\fad(140,100)';
          case 'slide_right':
            final startX = centerX + 110;
            return r'\an5\move(' '$startX,$yPx,$centerX,$yPx,0,200' r')\fad(140,100)';
          case 'tilt_swing':
            return r'\an5\pos(' '$centerX,$yPx' r')\frz-8\fscx80\fscy80\t(0,140,\frz3\fscx105\fscy105)\t(140,240,\frz0\fscx100\fscy100)';
          case 'flip_in':
            return r'\an5\pos(' '$centerX,$yPx' r')\fscy10\t(0,170,\fscy108)\t(170,250,\fscy100)\fad(80,80)';
          case 'fade':
            return r'\an5\pos(' '$centerX,$yPx' r')\fad(220,220)';
          case 'highlight_pill':
            return r'\an5\pos(' '$centerX,$yPx' r')\fscx92\fscy92\t(0,130,\fscx100\fscy100)';
          case 'blur_focus':
            return r'\an5\pos(' '$centerX,$yPx' r')\blur14\fscx110\fscy110\t(0,260,\blur0\fscx100\fscy100)\fad(140,120)';
          case 'neon_glow':
            return r'\an5\pos(' '$centerX,$yPx' r')\fscx95\fscy95\t(0,180,\fscx100\fscy100)\fad(120,120)';
          case 'cinematic_spread':
            return r'\an5\pos(' '$centerX,$yPx' r')\fsp16\t(0,280,\fsp1)\fad(180,150)';
          case 'glitch_flicker':
            return r'\an5\pos(' '$centerX,$yPx' r')\fscx106\fscy96\1a&H90&\t(0,45,\1a&H00&\fscx97\fscy103)\t(45,95,\1a&H70&\fscx104\fscy98)\t(95,150,\1a&H00&\fscx100\fscy100)';
          case 'shake_impact':
            return r'\an5\pos(' '$centerX,$yPx' r')\frz-4\fscx114\fscy114\t(0,55,\frz4\fscx106\fscy106)\t(55,110,\frz-2\fscx103\fscy103)\t(110,170,\frz0\fscx100\fscy100)';
          default:
            return r'\an5\pos(' '$centerX,$yPx' r')';
        }
      }

      // Ensures emojis inside burned captions NEVER turn into missing-glyph boxes (□)
      // when using Urdu/English fonts (Montserrat, Nastaliq, etc.) in Windows libass!
      final assEmojiRx = _captionEmojiRx;
      String styleAssEmojis(String text) {
        if (!assEmojiRx.hasMatch(text)) return text;
        return text.replaceAllMapped(
          assEmojiRx,
          (m) => '{\\fnSegoe UI Emoji}${m.group(0)}{\\fn$fontName}',
        );
      }

      final animInner = buildAnimInnerTag();
      final animTag = '{$animInner$shadowBlurTag}';
      final cleanCaps = _sanitizeCaptionsForAss(track.captions);

      for (final cap in cleanCaps) {
        final safeRaw = _fixUrduBracketsBidi(cap.text, style.isRtl);
        if (skipEmojiCaptions && assEmojiRx.hasMatch(safeRaw)) {
          continue;
        }
        final startCs = cap.startCs;
        final endCs = cap.endCs;
        final totalCs = (endCs - startCs).clamp(1, 3599999);
        final startStr = _formatCsToAssTime(startCs);
        final endStr = _formatCsToAssTime(endCs);
        final rtlPrefix = style.isRtl ? '\u200F' : '';

        if (drawBox) {
          final box = estimateBoxSize(safeRaw);
          final rectPath = _buildRoundedRectAssPath(box.w, box.h, box.r);
          eventsBuf.writeln(
            'Dialogue: $layerBase,$startStr,$endStr,BoxDraw_$suffix,,0,0,0,,'
            '{$animInner\\bord0\\shad0\\1c$bgBgr\\1a$bgAlpha\\p1}$rectPath{\\p0}',
          );
        }

        if (tpl == 'karaoke') {
          final words = safeRaw
              .replaceAll('\n', ' ')
              .trim()
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty)
              .toList();
          if (words.isEmpty) continue;

          final kBuf = StringBuffer('{\\an5\\pos($centerX,$yPx)$shadowBlurTag}$rtlPrefix');
          int usedCs = 0;
          for (int i = 0; i < words.length; i++) {
            final nextUsedCs = (i == words.length - 1)
                ? totalCs
                : ((totalCs * (i + 1)) / words.length)
                    .round()
                    .clamp(usedCs + 1, totalCs);
            final durCs = (nextUsedCs - usedCs).clamp(1, totalCs);
            usedCs = nextUsedCs;
            final sep = i == words.length - 1 ? '' : ' ';
            kBuf.write('{\\k$durCs}${styleAssEmojis(words[i])}$sep');
          }
          eventsBuf.writeln(
            'Dialogue: ${layerBase + 2},$startStr,$endStr,KaraokeStyle_$suffix,,0,0,0,,$kBuf',
          );
        } else if (tpl == 'typewriter') {
          final hasRtl = style.isRtl || rtlRx.hasMatch(safeRaw);
          if (hasRtl) {
            final words = safeRaw
                .replaceAll('\n', ' ')
                .trim()
                .split(RegExp(r'\s+'))
                .where((w) => w.isNotEmpty)
                .toList();
            if (words.isEmpty) continue;
            int prevCs = startCs;
            for (int i = 0; i < words.length; i++) {
              final nextCs = (i == words.length - 1)
                  ? endCs
                  : (startCs + ((totalCs * (i + 1)) / words.length).round())
                      .clamp(prevCs + 1, endCs);
              if (nextCs <= prevCs) continue;
              final sStart = _formatCsToAssTime(prevCs);
              final sEnd = _formatCsToAssTime(nextCs);
              prevCs = nextCs;
              final shown = words.sublist(0, i + 1).join(' ');
              eventsBuf.writeln(
                'Dialogue: ${layerBase + 2},$sStart,$sEnd,TextStyle_$suffix,,0,0,0,,'
                '{\\an5\\pos($centerX,$yPx)}$rtlPrefix${styleAssEmojis(shown)}',
              );
            }
          } else {
            final flat = safeRaw.replaceAll('\n', ' ');
            final chars =
                flat.runes.map((r) => String.fromCharCode(r)).toList();
            if (chars.isEmpty) continue;
            final typeCs = math.min(
                (totalCs * 0.85).round(), math.max(25, chars.length * 4));
            final stepCount = chars.length.clamp(1, 48);
            int prevCs = startCs;
            for (int k = 1; k <= stepCount; k++) {
              final charEnd =
                  ((k / stepCount) * chars.length).ceil().clamp(1, chars.length);
              final nextCs = (k == stepCount)
                  ? endCs
                  : (startCs + ((typeCs * k) / stepCount).round())
                      .clamp(prevCs + 1, endCs);
              if (nextCs <= prevCs) continue;
              final sStart = _formatCsToAssTime(prevCs);
              final sEnd = _formatCsToAssTime(nextCs);
              prevCs = nextCs;
              final shown = chars.sublist(0, charEnd).join();
              eventsBuf.writeln(
                'Dialogue: ${layerBase + 2},$sStart,$sEnd,TextStyle_$suffix,,0,0,0,,'
                '{\\an5\\pos($centerX,$yPx)}${styleAssEmojis(shown)}',
              );
            }
          }
        } else if (isSliceWordAnim) {
          final words = safeRaw
              .replaceAll('\n', ' ')
              .trim()
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty)
              .toList();
          if (words.isEmpty) continue;
          int prevCs = startCs;

          for (int i = 0; i < words.length; i++) {
            final nextCs = (i == words.length - 1)
                ? endCs
                : (startCs + ((totalCs * (i + 1)) / words.length).round())
                    .clamp(prevCs + 1, endCs);
            if (nextCs <= prevCs) continue;
            final sStartStr = _formatCsToAssTime(prevCs);
            final sEndStr = _formatCsToAssTime(nextCs);
            prevCs = nextCs;

            String buildWordSliceLine() {
              final before =
                  i > 0 ? styleAssEmojis(words.sublist(0, i).join(' ')) : '';
              final cur = styleAssEmojis(words[i]);
              final after = (i + 1 < words.length)
                  ? styleAssEmojis(words.sublist(i + 1).join(' '))
                  : '';
              switch (tpl) {
                case 'word_pop':
                  final bStr = before.isEmpty ? '' : '{\\1c$baseBgr}$before ';
                  final aStr = after.isEmpty ? '' : ' {\\1c$baseBgr}$after';
                  return '{\\an5\\pos($centerX,$yPx)}$rtlPrefix$bStr{\\1c$hiBgr\\fscx116\\fscy116\\t(0,110,\\fscx108\\fscy108)}$cur{\\fscx100\\fscy100}$aStr';
                case 'word_box':
                  final bStr = before.isEmpty ? '' : '{\\1c$baseBgr}$before ';
                  final aStr = after.isEmpty ? '' : ' {\\1c$baseBgr}$after';
                  return '{\\an5\\pos($centerX,$yPx)}$rtlPrefix$bStr{\\1c&HFFFFFF&\\3c$hiBgr\\bord9\\blur1\\fscx108\\fscy108}$cur{\\1c$baseBgr\\3c${_toAssInlineBgr(strokeCol)}\\bord${assStroke.toStringAsFixed(1)}\\blur0\\fscx100\\fscy100}$aStr';
                case 'word_glow':
                  final bStr = before.isEmpty ? '' : '{\\1c$baseBgr}$before ';
                  final aStr = after.isEmpty ? '' : ' {\\1c$baseBgr}$after';
                  return '{\\an5\\pos($centerX,$yPx)}$rtlPrefix$bStr{\\1c$hiBgr\\3c$hiBgr\\bord7\\blur6\\fscx110\\fscy110}$cur{\\1c$baseBgr\\3c${_toAssInlineBgr(strokeCol)}\\bord${assStroke.toStringAsFixed(1)}\\blur0\\fscx100\\fscy100}$aStr';
                case 'word_reveal':
                  final revealed =
                      styleAssEmojis(words.sublist(0, i + 1).join(' '));
                  return '{\\an5\\pos($centerX,$yPx)\\fscx92\\fscy92\\t(0,95,\\fscx103\\fscy103)\\t(95,160,\\fscx100\\fscy100)}$rtlPrefix{\\1c$hiBgr}$revealed';
                case 'word_underline':
                default:
                  final bStr =
                      before.isEmpty ? '' : '{\\1c$baseBgr\\u0}$before ';
                  final aStr =
                      after.isEmpty ? '' : ' {\\1c$baseBgr\\u0}$after';
                  return '{\\an5\\pos($centerX,$yPx)}$rtlPrefix$bStr{\\1c$hiBgr\\u1\\fscx106\\fscy106}$cur{\\u0\\fscx100\\fscy100}$aStr';
              }
            }

            eventsBuf.writeln(
              'Dialogue: ${layerBase + 2},$sStartStr,$sEndStr,TextStyle_$suffix,,0,0,0,,${buildWordSliceLine()}',
            );
          }
        } else {
          final cleanText = styleAssEmojis(safeRaw.replaceAll('\n', r'\N'));
          if (isGlowStyle) {
            eventsBuf.writeln(
              'Dialogue: ${layerBase + 1},$startStr,$endStr,GlowStyle_$suffix,,0,0,0,,'
              '{$animInner\\1c$hiBgr\\3c$hiBgr\\bord10\\blur9\\1a&H75&\\3a&H55&}$rtlPrefix$cleanText',
            );
          } else if (tpl == 'glitch_flicker') {
            final gEndStr = _formatCsToAssTime(math.min(endCs, startCs + 16));
            eventsBuf.writeln(
              'Dialogue: ${layerBase + 1},$startStr,$gEndStr,GlowStyle_$suffix,,0,0,0,,'
              '{\\an5\\pos(${centerX + 5},${yPx - 2})\\1c$hiBgr\\bord0\\shad0\\1a&H55&}$rtlPrefix$cleanText',
            );
          }
          eventsBuf.writeln(
            'Dialogue: ${layerBase + 2},$startStr,$endStr,TextStyle_$suffix,,0,0,0,,$animTag$rtlPrefix$cleanText',
          );
        }
      }
    }

    final buf = StringBuffer();
    buf.writeln('[Script Info]');
    buf.writeln('Title: FFmpeg Studio Multi-Track Captions');
    buf.writeln('ScriptType: v4.00+');
    buf.writeln('PlayResX: $playResX');
    buf.writeln('PlayResY: $playResY');
    buf.writeln('ScaledBorderAndShadow: yes');
    buf.writeln('WrapStyle: 0');
    buf.writeln();
    buf.writeln('[V4+ Styles]');
    buf.writeln(
        'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding');
    buf.write(stylesBuf.toString());
    buf.writeln();
    buf.writeln('[Events]');
    buf.writeln(
        'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text');
    buf.write(eventsBuf.toString());

    await File(outputAssPath).writeAsString(buf.toString(), encoding: utf8);
    return outputAssPath;
  }

  /// Direct burn of C1 Captions with custom animations, stroke, colors, Nastaleeq font & Aspect Ratio
  static Future<String> burnCaptionItems(
    String inputPath,
    List<CaptionItem> captions,
    CaptionTrackStyle style, {
    List<CaptionTrackData>? extraCaptionTracks,
    String aspectRatioMode = 'auto',
    String aspectFitMode = 'fit',
    int? targetHeight,
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    final ratioSuffix = aspectRatioMode != 'auto'
        ? '_${aspectRatioMode.replaceAll(':', 'x')}'
        : '';
    final out = _outPath(inputPath, '${ratioSuffix}_captioned', '.mp4');

    final tempDir = await Directory.systemTemp.createTemp('ff_cap_burn_');
    final tempAssPath = p.join(tempDir.path, 'captions.ass');

    try {
      final playRes = await _probeAssPlayRes(
        inputPath,
        aspectRatioMode: aspectRatioMode,
      );
      final allTracks = <({
        String tag,
        List<CaptionItem> captions,
        CaptionTrackStyle style,
      })>[
        if (captions.isNotEmpty && style.isVisible)
          (tag: 'C1', captions: captions, style: style),
        if (extraCaptionTracks != null)
          for (final t in extraCaptionTracks)
            if (t.captions.isNotEmpty && t.style.isVisible)
              (tag: t.id, captions: t.captions, style: t.style),
      ];
      final colorEmojiOverlay = await _buildColorEmojiOverlayConcat(
        allTracks,
        tempDir.path,
        playResX: playRes.playResX,
        playResY: playRes.playResY,
      );
      final useAss = colorEmojiOverlay == null ||
          colorEmojiOverlay.hasNonEmojiAssCaptions;

      if (useAss) {
        await generateMultiTrackAnimatedAssFile(
          allTracks,
          tempAssPath,
          playResX: playRes.playResX,
          playResY: playRes.playResY,
          skipEmojiCaptions: colorEmojiOverlay != null,
        );
      }
      final safeAss = tempAssPath.replaceAll('\\', '/').replaceAll(':', '\\:');
      final fontsDirParam = useAss
          ? await _prepareMultiTrackFontsDir(
              allTracks.map((t) => t.style).toList(),
              tempDir.path,
            )
          : '';

      final canvas = resolveTargetCanvas(targetHeight, aspectRatioMode);
      final outPx = await _resolveOutputPixelSize(
        inputPath,
        targetHeight: targetHeight,
        aspectRatioMode: aspectRatioMode,
      );

      await _runWithGpuFallback(
        (activeGpu) {
          if (canvas == null && colorEmojiOverlay == null) {
            return [
              '-y',
              '-i',
              inputPath,
              '-vf',
              "ass='$safeAss'$fontsDirParam",
              ..._videoEncodeArgs(activeGpu, 20),
              '-c:a',
              'copy',
              out,
            ];
          }
          final fc = <String>[];
          String vLbl = '0:v';
          if (canvas != null) {
            fc.addAll(buildAspectRatioFilters(
              vLbl,
              'v_ar',
              width: canvas.width,
              height: canvas.height,
              fitMode: aspectFitMode,
            ));
            vLbl = 'v_ar';
          }
          if (useAss) {
            fc.add("[$vLbl]ass='$safeAss'$fontsDirParam[v_ass]");
            vLbl = 'v_ass';
          }
          if (colorEmojiOverlay != null) {
            final scaleY = outPx.height / playRes.playResY;
            final dstW = outPx.width;
            final dstBandH = (((colorEmojiOverlay.bandHeightPx * scaleY).round()) ~/ 2) * 2;
            final dstBandTop = (colorEmojiOverlay.bandTopPx * scaleY).round();
            fc.add(
              '[1:v]scale=$dstW:${math.max(2, dstBandH)}:flags=bilinear,format=rgba[emo_s]',
            );
            fc.add(
              '[$vLbl][emo_s]overlay=0:$dstBandTop:eof_action=pass:shortest=0:format=auto[v_emo]',
            );
            vLbl = 'v_emo';
          }
          return [
            '-y',
            '-i',
            inputPath,
            if (colorEmojiOverlay != null) ...[
              '-f',
              'concat',
              '-safe',
              '0',
              '-i',
              colorEmojiOverlay.concatPath,
            ],
            '-filter_complex',
            fc.join(';'),
            '-map',
            '[$vLbl]',
            '-map',
            '0:a?',
            ..._videoEncodeArgs(activeGpu, 20),
            '-c:a',
            'copy',
            out,
          ];
        },
        totalDurationSec: dur,
        onProgress: onProgress,
      );
      return out;
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  /// Generates a fast, ultra-lightweight Black Video (or Color Matte) clip
  /// that can be stretched to any length on the timeline (Premiere Pro style)
  static Future<String> createBlackVideo({
    int width = 1920,
    int height = 1080,
    int fps = 24,
    double sourceClipSec = 5.0,
    String colorHex = 'black',
    String? customName,
  }) async {
    final safeW = (width ~/ 2) * 2;
    final safeH = (height ~/ 2) * 2;
    final safeFps = fps.clamp(12, 60);
    final safeDur = sourceClipSec.clamp(1.0, 60.0);

    final appData = Platform.environment['LOCALAPPDATA'] ??
        p.dirname(Platform.resolvedExecutable);
    final dir = customOutputDir ??
        p.join(appData, 'FFmpegStudioPro', 'black_videos');
    Directory(dir).createSync(recursive: true);

    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final cleanName = (customName ?? 'black_video_${safeW}x${safeH}')
        .replaceAll(RegExp(r'[^\w\-]+'), '_');
    final outPath = p.join(dir, '${cleanName}_$stamp.mp4');
    final ffColor = colorHex == 'black' ? 'black' : _toFfmpegColor(colorHex);

    await _runWithProgress([
      '-y',
      '-f',
      'lavfi',
      '-i',
      'color=c=$ffColor:s=${safeW}x$safeH:r=$safeFps:d=${safeDur.toStringAsFixed(2)}',
      '-c:v',
      'libx264',
      '-preset',
      'ultrafast',
      '-crf',
      '32',
      '-pix_fmt',
      'yuv420p',
      '-movflags',
      '+faststart',
      outPath,
    ]);

    return outPath;
  }

  /// Batch Runner (resets cancel flag and stops cleanly if cancelled mid-batch)
  static Future<List<String>> runBatch(
    List<String> inputs,
    Future<String> Function(String path) singleTask, {
    void Function(int current, int total, String fileName)? onProgress,
  }) async {
    resetCancelFlag();
    final outputs = <String>[];
    for (int i = 0; i < inputs.length; i++) {
      if (_cancelRequested) throw Exception('Cancelled');
      onProgress?.call(i + 1, inputs.length, p.basename(inputs[i]));
      final out = await singleTask(inputs[i]);
      outputs.add(out);
    }
    return outputs;
  }

  /// Blade / Split at Timestamp
  static Future<List<String>> bladeSplitAt(
    String inputPath,
    String splitTime, {
    void Function(double progress)? onProgress,
  }) async {
    final part1 = _outPath(inputPath, '_part1');
    final part2 = _outPath(inputPath, '_part2');

    await _runWithProgress([
      '-y',
      '-i',
      inputPath,
      '-t',
      splitTime,
      '-c',
      'copy',
      part1,
    ]);
    onProgress?.call(0.5);

    await _runWithProgress([
      '-y',
      '-ss',
      splitTime,
      '-i',
      inputPath,
      '-c',
      'copy',
      part2,
    ]);
    onProgress?.call(1.0);

    return [part1, part2];
  }

  /// Ready-Made Export Presets (YouTube 1080p, Reels 9:16 Blur BG, Balanced, Small)
  static Future<String> exportWithPreset(
    String inputPath, {
    required String preset,
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    final out = _outPath(inputPath, '_$preset', '.mp4');

    await _runWithGpuFallback(
      (activeGpu) {
        switch (preset) {
          case 'youtube_1080p':
            return [
              '-y',
              '-i',
              inputPath,
              '-vf',
              'scale=-2:1080:flags=bilinear',
              ..._videoEncodeArgs(activeGpu, 18),
              '-c:a',
              'aac',
              '-b:a',
              '256k',
              out,
            ];
          case 'reels_9_16':
            return [
              '-y',
              '-i',
              inputPath,
              '-filter_complex',
              '[0:v]scale=1080:1920:force_original_aspect_ratio=increase:flags=bilinear,crop=1080:1920,boxblur=25:10[bg];'
                  '[0:v]scale=1080:-2:flags=bilinear[fg];'
                  '[bg][fg]overlay=(W-w)/2:(H-h)/2[v]',
              '-map',
              '[v]',
              '-map',
              '0:a?',
              ..._videoEncodeArgs(activeGpu, 20),
              '-c:a',
              'aac',
              '-b:a',
              '192k',
              out,
            ];
          case 'small_size':
            return [
              '-y',
              '-i',
              inputPath,
              '-vf',
              'scale=-2:720:flags=bilinear',
              ..._videoEncodeArgs(activeGpu, 29),
              '-c:a',
              'aac',
              '-b:a',
              '128k',
              out,
            ];
          default: // balanced_1080p
            return [
              '-y',
              '-i',
              inputPath,
              ..._videoEncodeArgs(activeGpu, 22),
              '-c:a',
              'aac',
              '-b:a',
              '192k',
              out,
            ];
        }
      },
      totalDurationSec: dur,
      onProgress: onProgress,
    );

    return out;
  }

  /// High-Speed Multi-Layer Timeline Export (Auto GPU, Smart Stream Copy,
  /// Fast Bilinear Scaling, Fast Alpha Circle Mask, Overlays, Captions & Audio)
  /// Builds Pixel-Perfect, Subject-Safe Cinematic Black Bars (Top & Bottom ONLY — ZERO 1-2px Bottom Leak!)
  /// Physically CROPS the video to the exact even-pixel visible window and centers it on a 100% pure black canvas,
  /// eliminating float-rounding pixel slivers & YUV 4:2:0 chroma bleed at the very bottom/top edges!
  /// subjectFocus: +1.0 = 100% Head/Cap Safe, +0.80 = Default Headroom Safe, 0.0 = Center, -1.0 = Bottom Safe.
  static List<String> buildCinematicBarsFilters(
    String inLabel,
    String outLabel, {
    required double barRatio,
    double subjectFocus = 0.80,
    String tagPrefix = 'cb',
  }) {
    final bh = barRatio.clamp(0.04, 0.22);
    final visRatioStr = (1.0 - 2.0 * bh).clamp(0.40, 0.92).toStringAsFixed(4);
    final focus = subjectFocus.clamp(-1.0, 1.0);
    // +1.0 (Head Safe) -> cropFrac 0.00 (keeps top edge intact, head/cap never cut)
    //  0.0 (Center)    -> cropFrac 0.50 (equal crop top & bottom)
    // -1.0 (Bottom)    -> cropFrac 1.00 (keeps bottom edge intact)
    final cropFracStr = ((1.0 - focus) / 2.0).clamp(0.0, 1.0).toStringAsFixed(4);

    return [
      '[$inLabel]split=2[${tagPrefix}_bg][${tagPrefix}_fg]',
      '[${tagPrefix}_bg]drawbox=x=0:y=0:w=iw:h=ih:color=black:t=fill[${tagPrefix}_blk]',
      '[${tagPrefix}_fg]crop=iw:trunc(ih*$visRatioStr/2)*2:0:'
          'trunc((ih-oh)*$cropFracStr/2)*2[${tagPrefix}_crop]',
      '[${tagPrefix}_blk][${tagPrefix}_crop]overlay=x=0:y=trunc((H-h)/4)*2:shortest=1[$outLabel]',
    ];
  }

  /// Parses ANY 3D .CUBE LUT file (Built-in OR external Premiere/Resolve/CapCut/FCP .cube)
  /// into a 20-element Flutter ColorFilter.matrix for 60 FPS GPU Live Preview!
  static Future<List<double>?> parseCubeLutPreviewMatrix(String lutPath) async {
    try {
      final f = File(lutPath);
      if (!f.existsSync()) return null;
      final lines = await f.readAsLines(encoding: utf8);
      int size = 0;
      final data = <List<double>>[];

      for (final raw in lines) {
        final ln = raw.trim();
        if (ln.isEmpty || ln.startsWith('#')) continue;
        if (ln.startsWith('LUT_3D_SIZE')) {
          final parts = ln.split(RegExp(r'\s+'));
          if (parts.length >= 2) {
            size = int.tryParse(parts[1]) ?? 0;
          }
          continue;
        }
        if (ln.startsWith('TITLE') ||
            ln.startsWith('DOMAIN_') ||
            ln.startsWith('LUT_1D_SIZE')) {
          continue;
        }
        final parts = ln.split(RegExp(r'\s+'));
        if (parts.length >= 3) {
          final r = double.tryParse(parts[0]);
          final g = double.tryParse(parts[1]);
          final b = double.tryParse(parts[2]);
          if (r != null && g != null && b != null) {
            data.add([r, g, b]);
          }
        }
      }

      if (size < 2 || data.length < size * size * size) return null;

      List<double> sample3d(double r, double g, double b) {
        final rx = (r.clamp(0.0, 1.0) * (size - 1));
        final gx = (g.clamp(0.0, 1.0) * (size - 1));
        final bx = (b.clamp(0.0, 1.0) * (size - 1));
        final r0 = rx.floor().clamp(0, size - 1);
        final g0 = gx.floor().clamp(0, size - 1);
        final b0 = bx.floor().clamp(0, size - 1);
        final r1 = math.min(r0 + 1, size - 1);
        final g1 = math.min(g0 + 1, size - 1);
        final b1 = math.min(b0 + 1, size - 1);
        final fr = rx - r0;
        final fg = gx - g0;
        final fb = bx - b0;

        List<double> at(int ri, int gi, int bi) =>
            data[bi * size * size + gi * size + ri];

        final c000 = at(r0, g0, b0);
        final c100 = at(r1, g0, b0);
        final c010 = at(r0, g1, b0);
        final c110 = at(r1, g1, b0);
        final c001 = at(r0, g0, b1);
        final c101 = at(r1, g0, b1);
        final c011 = at(r0, g1, b1);
        final c111 = at(r1, g1, b1);

        final out = [0.0, 0.0, 0.0];
        for (int ch = 0; ch < 3; ch++) {
          final c00 = c000[ch] * (1 - fr) + c100[ch] * fr;
          final c10 = c010[ch] * (1 - fr) + c110[ch] * fr;
          final c01 = c001[ch] * (1 - fr) + c101[ch] * fr;
          final c11 = c011[ch] * (1 - fr) + c111[ch] * fr;
          final c0 = c00 * (1 - fg) + c10 * fg;
          final c1 = c01 * (1 - fg) + c11 * fg;
          out[ch] = c0 * (1 - fb) + c1 * fb;
        }
        return out;
      }

      // 4-point Jacobian fit over the video midtone/highlight/shadow core [0.20 .. 0.80]
      final p0 = sample3d(0.20, 0.20, 0.20);
      final pr = sample3d(0.80, 0.20, 0.20);
      final pg = sample3d(0.20, 0.80, 0.20);
      final pb = sample3d(0.20, 0.20, 0.80);

      final mRR = (pr[0] - p0[0]) / 0.60;
      final mGR = (pr[1] - p0[1]) / 0.60;
      final mBR = (pr[2] - p0[2]) / 0.60;

      final mRG = (pg[0] - p0[0]) / 0.60;
      final mGG = (pg[1] - p0[1]) / 0.60;
      final mBG = (pg[2] - p0[2]) / 0.60;

      final mRB = (pb[0] - p0[0]) / 0.60;
      final mGB = (pb[1] - p0[1]) / 0.60;
      final mBB = (pb[2] - p0[2]) / 0.60;

      final tR = (p0[0] - 0.20 * (mRR + mRG + mRB)) * 255.0;
      final tG = (p0[1] - 0.20 * (mGR + mGG + mGB)) * 255.0;
      final tB = (p0[2] - 0.20 * (mBR + mBG + mBB)) * 255.0;

      return [
        mRR, mRG, mRB, 0.0, tR,
        mGR, mGG, mGB, 0.0, tG,
        mBR, mBG, mBB, 0.0, tB,
        0.0, 0.0, 0.0, 1.0, 0.0,
      ];
    } catch (_) {
      return null;
    }
  }

  /// Rasterizes ANY Shape, PNG Image, or Text TimelineLayer into a full-canvas RGBA PNG
  /// stencil matching Live Preview 1-to-1 so FFmpeg `alphamerge` exports exact Clipping Masks!
  static Future<String?> _rasterizeClippingMaskPng(
    TimelineLayer maskLayer,
    LayerStyle style,
    String outPath, {
    required int width,
    required int height,
  }) async {
    try {
      final w = width.clamp(64, 3840).toDouble();
      final h = height.clamp(64, 3840).toDouble();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, w, h));

      final lFx = EffectsStore.of(maskLayer.id);
      final effX =
          lFx.keyframes.isNotEmpty ? lFx.keyframes.last.xPos : maskLayer.xPos;
      final effY =
          lFx.keyframes.isNotEmpty ? lFx.keyframes.last.yPos : maskLayer.yPos;
      final effScale =
          lFx.keyframes.isNotEmpty ? lFx.keyframes.last.scale : style.scale;
      final effRot = lFx.keyframes.isNotEmpty
          ? lFx.keyframes.last.rotation
          : style.rotation;

      final cx = effX * w + (style.anchorX * (w / 640.0));
      final cy = effY * h + (style.anchorY * (h / 360.0));

      canvas.save();
      canvas.translate(cx, cy);
      if (effRot.abs() > 0.05) {
        canvas.rotate(effRot * math.pi / 180.0);
      }

      if (maskLayer.type == 'shape') {
        final unit = (h / 1080.0).clamp(0.08, 4.0);
        final hPx = (maskLayer.size * unit * effScale)
            .clamp(12.0, h * 6.0)
            .toDouble();
        final aspectW = (hPx * (w / h)).clamp(12.0, w * 6.0).toDouble();
        final paint = Paint()
          ..color = const Color(0xFFFFFFFF)
          ..style = PaintingStyle.fill
          ..isAntiAlias = true;
        final kind = maskLayer.content.toLowerCase();

        if (kind.contains('full')) {
          canvas.drawRect(
            Rect.fromCenter(
                center: Offset.zero, width: w * effScale, height: h * effScale),
            paint,
          );
        } else if (kind.contains('circle')) {
          canvas.drawOval(
            Rect.fromCenter(center: Offset.zero, width: hPx, height: hPx),
            paint,
          );
        } else if (kind.contains('round')) {
          final r = (18.0 * unit * 1.6 * effScale).clamp(4.0, hPx / 2.0);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset.zero, width: aspectW, height: hPx),
              Radius.circular(r),
            ),
            paint,
          );
        } else if (kind.contains('line')) {
          final lh = math.max(8.0 * unit * effScale, 4.0);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset.zero, width: aspectW, height: lh),
              Radius.circular(3.0 * unit),
            ),
            paint,
          );
        } else {
          canvas.drawRect(
            Rect.fromCenter(center: Offset.zero, width: aspectW, height: hPx),
            paint,
          );
        }
      } else if (maskLayer.type == 'text') {
        String? fontFam;
        if (maskLayer.fontPath.isNotEmpty &&
            File(maskLayer.fontPath).existsSync()) {
          fontFam = await StudioFontManager.loadFontFamily(maskLayer.fontPath);
        }
        final fontSizePx =
            (maskLayer.size * 0.45 * (h / 360.0) * effScale).clamp(12.0, 900.0);
        final tp = TextPainter(
          text: TextSpan(
            text: _fixUrduBracketsBidi(maskLayer.formattedText, style.isRtl),
            style: TextStyle(
              fontSize: fontSizePx,
              fontWeight: maskLayer.isBold ? FontWeight.bold : FontWeight.normal,
              fontStyle: style.isItalic ? FontStyle.italic : FontStyle.normal,
              decoration: style.isUnderline
                  ? TextDecoration.underline
                  : TextDecoration.none,
              letterSpacing: maskLayer.letterSpacing * 0.5 * (h / 360.0),
              height: maskLayer.lineSpacing,
              fontFamily: fontFam,
              fontFamilyFallback: const ['Nirmala UI', 'Tahoma', 'Arial'],
              color: const Color(0xFFFFFFFF),
            ),
          ),
          textAlign: maskLayer.align == 'left'
              ? TextAlign.left
              : maskLayer.align == 'right'
                  ? TextAlign.right
                  : TextAlign.center,
          textDirection: style.isRtl ? TextDirection.rtl : TextDirection.ltr,
        )..layout(maxWidth: w * 0.94 * effScale.clamp(1.0, 4.0));
        tp.paint(canvas, Offset(-tp.width / 2.0, -tp.height / 2.0));
      } else if (maskLayer.type == 'image' &&
          maskLayer.content.isNotEmpty &&
          File(maskLayer.content).existsSync()) {
        final bytes = await File(maskLayer.content).readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        final uiImg = frame.image;
        try {
          final imgSizeFactor =
              (maskLayer.size / 500.0).clamp(0.05, 12.0).toDouble();
          final zoom = imgSizeFactor * effScale.clamp(0.05, 12.0).toDouble();
          final boxW = w * zoom;
          final boxH = h * zoom;
          final srcW = uiImg.width.toDouble();
          final srcH = uiImg.height.toDouble();
          final fitScale = math.min(
              boxW / math.max(1.0, srcW), boxH / math.max(1.0, srcH));
          final dstW = srcW * fitScale;
          final dstH = srcH * fitScale;
          canvas.drawImageRect(
            uiImg,
            Rect.fromLTWH(0, 0, srcW, srcH),
            Rect.fromCenter(center: Offset.zero, width: dstW, height: dstH),
            Paint()..filterQuality = FilterQuality.high,
          );
        } finally {
          uiImg.dispose();
        }
      }

      canvas.restore();
      final pic = recorder.endRecording();
      final img = await pic.toImage(width, height);
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      pic.dispose();
      if (bd == null) return null;
      final rgba = Uint8List.fromList(
        bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes),
      );
      await _writeFastRgbaPngFile(outPath, rgba, width, height);
      return outPath;
    } catch (_) {
      return null;
    }
  }

  static Future<String> exportTimeline(
    String baseVideo,
    List<TimelineLayer> layers, {
    Map<String, LayerStyle>? layerStyles,
    List<CaptionItem>? captions,
    CaptionTrackStyle? captionStyle,
    List<CaptionTrackData>? extraCaptionTracks,
    bool autoDucking = false,
    int? targetHeight,
    String aspectRatioMode = 'auto',
    String aspectFitMode = 'fit',
    double? baseClipDurationSec,
    double baseClipTrimStartSec = 0.0,
    double baseClipSpeed = 1.0,
    double baseClipStartOffsetSec = 0.0,
    double baseClipScale = 1.0,
    double baseClipRotation = 0.0,
    double baseClipOpacity = 1.0,
    bool baseAudioMuted = false,
    double baseAudioVolume = 1.0,
    double baseAudioFadeInSec = 0.0,
    double baseAudioFadeOutSec = 0.0,
    AdvancedEffectsData? clipEffects,
    double brightness = 0.0,
    double contrast = 1.0,
    double saturation = 1.0,
    double warmth = 0.0,
    double vignette = 0.0,
    double sharpen = 0.0,
    String? lutPath,
    double lutIntensity = 1.0,
    bool cinematicBars = false,
    double cinematicBarHeight = 0.10,
    double cinematicBarFocus = 0.80,
    double filmGrain = 0.0,
    double softGlow = 0.0,
    double rgbSplit = 0.0,
    String activeVideoEffect = 'none',
    double videoEffectIntensity = 0.80,
    double fadeInSec = 0.0,
    double fadeOutSec = 0.0,
    String fadeColor = 'black',
    String? customOutputPath,
    bool avoidOverwrite = true,
    void Function(double progress)? onProgress,
    void Function(String status)? onStatus,
  }) async {
    resetCancelFlag();
    final reaTarget = reaLoudnormFilter?.trim();
    final hasReaTarget = reaTarget != null && reaTarget.isNotEmpty;
    final isBaseImage = isImageFile(baseVideo);
    final safeSpeed = baseClipSpeed.clamp(0.25, 4.0).toDouble();
    final hasSpeedChange = !isBaseImage && (safeSpeed - 1.0).abs() > 0.01;
    final hasLeadingGap = baseClipStartOffsetSec > 0.05;
    final hasBaseTransform = (baseClipScale - 1.0).abs() > 0.01 ||
        baseClipRotation.abs() > 0.1 ||
        baseClipOpacity < 0.99;

    final probedDur = isBaseImage ? 0.0 : await _probeDuration(baseVideo);
    final effectiveSourceReadSec = baseClipDurationSec != null
        ? (hasSpeedChange
            ? (baseClipDurationSec * safeSpeed)
            : baseClipDurationSec)
        : null;
    final isStretchedLoop = !isBaseImage &&
        effectiveSourceReadSec != null &&
        effectiveSourceReadSec > (probedDur + 0.25);
    final isShortenedTrim = !isBaseImage &&
        effectiveSourceReadSec != null &&
        effectiveSourceReadSec > 0.1 &&
        (baseClipTrimStartSec > 0.01 ||
            effectiveSourceReadSec < (probedDur - 0.05));
    final clipTimelineDur = isBaseImage
        ? (baseClipDurationSec != null && baseClipDurationSec > 0.1
            ? baseClipDurationSec
            : 5.0)
        : ((isStretchedLoop || isShortenedTrim || hasSpeedChange) &&
                baseClipDurationSec != null &&
                baseClipDurationSec > 0.1
            ? baseClipDurationSec
            : (hasSpeedChange ? (probedDur / safeSpeed) : probedDur));
    final dur =
        clipTimelineDur + (hasLeadingGap ? baseClipStartOffsetSec : 0.0);
    final hasBaseAudio =
        (isBaseImage || baseAudioMuted || baseAudioVolume <= 0.005)
            ? false
            : await _probeHasAudio(baseVideo);
    final ratioSuffix = aspectRatioMode != 'auto'
        ? '_${aspectRatioMode.replaceAll(':', 'x')}'
        : '';
    final resSuffix = targetHeight != null
        ? '_timeline${ratioSuffix}_${targetHeight}p'
        : '_timeline$ratioSuffix';
    final out = customOutputPath != null
        ? uniqueOutputPath(customOutputPath, avoidOverwrite: avoidOverwrite)
        : _outPath(baseVideo, resSuffix, '.mp4', avoidOverwrite);

    final visibleLayers = TimelineLayer.flattenVisible(layers);
    final visibleLayerById = <String, TimelineLayer>{
      for (final l in visibleLayers) l.id: l,
    };

    // Detect active Photoshop-style Clipping Mask layers (consumed as alpha stencils, not drawn opaque!)
    final consumedMaskLayerIds = <String>{};
    TimelineLayer? baseClipMaskLayer;
    if (clipEffects != null && clipEffects.hasClippingMask) {
      final candidate = visibleLayerById[clipEffects.clippingMaskLayerId!];
      if (candidate != null &&
          (candidate.type == 'shape' ||
              candidate.type == 'image' ||
              candidate.type == 'text')) {
        baseClipMaskLayer = candidate;
        consumedMaskLayerIds.add(candidate.id);
      }
    }
    final layerClipMaskMap = <String, TimelineLayer>{};
    for (final l in visibleLayers) {
      if (l.type != 'video' && l.type != 'image') continue;
      final lFx = EffectsStore.of(l.id);
      if (lFx.hasClippingMask) {
        final ml = visibleLayerById[lFx.clippingMaskLayerId!];
        if (ml != null &&
            ml.id != l.id &&
            (ml.type == 'shape' || ml.type == 'image' || ml.type == 'text')) {
          layerClipMaskMap[l.id] = ml;
          consumedMaskLayerIds.add(ml.id);
        }
      }
    }

    final imageLayers = visibleLayers
        .where((l) =>
            !consumedMaskLayerIds.contains(l.id) &&
            (l.type == 'image' || l.type == 'video') &&
            ((l.type == 'image' &&
                    (layerStyles?[l.id]?.isEditableSticker ?? false)) ||
                (l.content.isNotEmpty && File(l.content).existsSync())))
        .toList()
      ..sort((a, b) => a.trackLane.compareTo(b.trackLane));
    final allShapeLayers = visibleLayers
        .where((l) => l.type == 'shape' && !consumedMaskLayerIds.contains(l.id))
        .toList();
    final spectrumLayers = allShapeLayers
        .where((l) => layerStyles?[l.id]?.isAudioSpectrum ?? false)
        .toList();
    final shapeLayers = allShapeLayers
        .where((l) => !(layerStyles?[l.id]?.isAudioSpectrum ?? false))
        .toList();
    final allTextLayers = visibleLayers
        .where((l) => l.type == 'text' && !consumedMaskLayerIds.contains(l.id))
        .toList();
    final textLayers = allTextLayers
        .where((l) => !(layerStyles?[l.id]?.hasMotionPreset ?? false))
        .toList();
    final motionTextLayers = allTextLayers
        .where((l) => layerStyles?[l.id]?.hasMotionPreset ?? false)
        .toList();
    final adjustmentLayers = visibleLayers
        .where((layer) => layer.type == 'adjustment')
        .toList()
      ..sort((a, b) => a.trackLane.compareTo(b.trackLane));
    final rawAudioLayers = visibleLayers
        .where((l) =>
            l.type == 'audio' &&
            l.content.isNotEmpty &&
            File(l.content).existsSync())
        .toList();
    final audioLayers = <TimelineLayer>[];
    for (final aud in rawAudioLayers) {
      if (await _probeHasAudio(aud.content)) {
        audioLayers.add(aud);
      }
    }

    final allCaptionTracks = <({
      String tag,
      List<CaptionItem> captions,
      CaptionTrackStyle style,
    })>[
      if (captions != null &&
          captions.isNotEmpty &&
          (captionStyle?.isVisible ?? true))
        (
          tag: 'C1',
          captions: captions,
          style: captionStyle ?? CaptionTrackStyle(),
        ),
      if (extraCaptionTracks != null)
        for (final t in extraCaptionTracks)
          if (t.captions.isNotEmpty && t.style.isVisible)
            (tag: t.id, captions: t.captions, style: t.style),
    ];
    final hasCaptions = allCaptionTracks.isNotEmpty;

    Directory? tempAssDir;
    String? tempAssPath;
    String fontsDirParam = '';
    ({
      String concatPath,
      bool hasNonEmojiAssCaptions,
      int bandTopPx,
      int bandHeightPx,
      int canvasWidthPx,
    })? colorEmojiOverlay;
    ({int playResX, int playResY})? captionPlayRes;
    ({int width, int height})? outPxSize;

    if (hasCaptions) {
      final playRes = await _probeAssPlayRes(
        baseVideo,
        aspectRatioMode: aspectRatioMode,
      );
      captionPlayRes = playRes;
      tempAssDir = await Directory.systemTemp.createTemp('ff_tl_ass_');
      colorEmojiOverlay = await _buildColorEmojiOverlayConcat(
        allCaptionTracks,
        tempAssDir.path,
        playResX: playRes.playResX,
        playResY: playRes.playResY,
        onStatus: (msg, frac) {
          onStatus?.call(msg);
          onProgress?.call((frac * 0.14).clamp(0.01, 0.14));
        },
      );
      if (_cancelRequested) throw Exception('Cancelled');
      if (colorEmojiOverlay != null) {
        outPxSize = await _resolveOutputPixelSize(
          baseVideo,
          targetHeight: targetHeight,
          aspectRatioMode: aspectRatioMode,
        );
      }
      final useAss = colorEmojiOverlay == null ||
          colorEmojiOverlay.hasNonEmojiAssCaptions;
      if (useAss) {
        tempAssPath = p.join(tempAssDir.path, 'captions.ass');
        await generateMultiTrackAnimatedAssFile(
          allCaptionTracks,
          tempAssPath,
          playResX: playRes.playResX,
          playResY: playRes.playResY,
          skipEmojiCaptions: colorEmojiOverlay != null,
        );

        fontsDirParam = await _prepareMultiTrackFontsDir(
          allCaptionTracks.map((t) => t.style).toList(),
          tempAssDir.path,
        );
      }
    }

    final bool needsOutPx = imageLayers.isNotEmpty ||
        motionTextLayers.isNotEmpty ||
        spectrumLayers.isNotEmpty ||
        hasLeadingGap ||
        baseClipMaskLayer != null ||
        layerClipMaskMap.isNotEmpty ||
        (clipEffects != null && clipEffects.maskType != 'none');
    if (outPxSize == null && needsOutPx) {
      outPxSize = await _resolveOutputPixelSize(
        baseVideo,
        targetHeight: targetHeight,
        aspectRatioMode: aspectRatioMode,
      );
    }

    // Re-render any live-edited stickers to fresh HD RGBA PNGs matching PropertiesPanel!
    final resolvedImagePaths = <String, String>{};
    for (final img in imageLayers) {
      final st = layerStyles?[img.id];
      if (img.type == 'image' && st != null && st.isEditableSticker) {
        resolvedImagePaths[img.id] =
            await StickerRenderer.renderEditableStickerToPngFile(st);
      } else {
        resolvedImagePaths[img.id] = img.content;
      }
    }

    Directory? tempMotionTextDir;
    final tickerExportAssets = <TickerExportAssets>[];
    final motionTextConcatAssets = <MotionTextConcatAsset>[];
    if (motionTextLayers.isNotEmpty) {
      tempMotionTextDir = await Directory.systemTemp.createTemp('ff_motion_txt_');
      final mtW = outPxSize?.width ?? 1920;
      final mtH = outPxSize?.height ?? 1080;
      for (int mIdx = 0; mIdx < motionTextLayers.length; mIdx++) {
        if (_cancelRequested) throw Exception('Cancelled');
        final mt = motionTextLayers[mIdx];
        final st = layerStyles?[mt.id] ?? LayerStyle();
        onStatus?.call('Preparing Motion Text ${mIdx + 1}/${motionTextLayers.length}: ${mt.name}...');
        final spec = MotionTextSpec(
          text: mt.formattedText,
          xPos: mt.xPos,
          yPos: mt.yPos,
          fontSize: mt.size,
          colorHex: mt.color,
          align: mt.align,
          letterSpacing: mt.letterSpacing,
          lineSpacing: mt.lineSpacing,
          bgOpacity: mt.bgOpacity,
          isBold: mt.isBold,
          fontPath: mt.fontPath,
          fontFamily:
              st.motionFontFamily.isEmpty ? null : st.motionFontFamily,
          style: st,
          isCounter: st.motionCounterEnabled,
          counterStart: st.motionCounterStart,
          counterEnd: st.motionCounterEnd,
          counterPrefix: st.motionCounterPrefix,
          counterSuffix: st.motionCounterSuffix,
        );
        if (st.motionTemplateId.isNotEmpty) {
          motionTextConcatAssets.add(
            await MotionTextExportService.prepareOverlay(
              spec: spec,
              tempDirPath: tempMotionTextDir.path,
              prefix: 'mg_$mIdx',
              outputWidth: mtW,
              outputHeight: mtH,
              startSec: mt.startSec,
              endSec: mt.endSec,
            ),
          );
        } else if (st.tickerEnabled) {
          tickerExportAssets.add(
            await TextMotionExportHelper.prepareTickerExportAssets(
              spec: spec,
              tempDirPath: tempMotionTextDir.path,
              prefix: 'tk_$mIdx',
              outW: mtW,
              outH: mtH,
              startSec: mt.startSec,
              endSec: mt.endSec,
            ),
          );
        } else {
          motionTextConcatAssets.add(
            await TextMotionExportHelper.prepareAnimatedTextConcat(
              spec: spec,
              tempDirPath: tempMotionTextDir.path,
              prefix: 'mt_$mIdx',
              outW: mtW,
              outH: mtH,
              startSec: mt.startSec,
              endSec: mt.endSec,
            ),
          );
        }
      }
    }

    Directory? tempSpectrumDir;
    final spectrumConcatAssets =
        <({String concatPath, double startSec, double endSec})>[];
    if (spectrumLayers.isNotEmpty) {
      tempSpectrumDir = await Directory.systemTemp.createTemp('ff_spectrum_');
      final spW = outPxSize?.width ?? 1920;
      final spH = outPxSize?.height ?? 1080;
      for (int sIdx = 0; sIdx < spectrumLayers.length; sIdx++) {
        if (_cancelRequested) throw Exception('Cancelled');
        final sp = spectrumLayers[sIdx];
        final st = layerStyles?[sp.id] ?? LayerStyle();
        onStatus?.call(
          'Rendering Audio Spectrum ${sIdx + 1}/${spectrumLayers.length}: ${sp.name}...',
        );
        String? resolvedAudioPath;
        if (st.spectrumSourcePath.isNotEmpty &&
            File(st.spectrumSourcePath).existsSync()) {
          resolvedAudioPath = st.spectrumSourcePath;
        } else if (audioLayers.isNotEmpty) {
          resolvedAudioPath = audioLayers.first.content;
        } else if (hasBaseAudio) {
          resolvedAudioPath = baseVideo;
        } else if (!isBaseImage && File(baseVideo).existsSync()) {
          resolvedAudioPath = baseVideo;
        }
        spectrumConcatAssets.add(
          await AudioSpectrumExportHelper.prepareSpectrumConcat(
            style: st,
            audioPath: resolvedAudioPath,
            ffmpegExePath: ffmpegPath,
            tempDirPath: tempSpectrumDir.path,
            prefix: 'sp_$sIdx',
            outW: spW,
            outH: spH,
            xPos: sp.xPos,
            yPos: sp.yPos,
            layerSize: sp.size,
            startSec: sp.startSec,
            endSec: sp.endSec,
            onStatus: onStatus,
          ),
        );
      }
    }

    Directory? tempClipMaskDir;
    String? baseClipMaskPngPath;
    final layerClipMaskPngPaths = <String, String>{};
    if (baseClipMaskLayer != null || layerClipMaskMap.isNotEmpty) {
      tempClipMaskDir = await Directory.systemTemp.createTemp('ff_clipmask_');
      final cmW = outPxSize?.width ?? 1920;
      final cmH = outPxSize?.height ?? 1080;
      if (baseClipMaskLayer != null) {
        final st = layerStyles?[baseClipMaskLayer.id] ?? LayerStyle();
        baseClipMaskPngPath = await _rasterizeClippingMaskPng(
          baseClipMaskLayer,
          st,
          p.join(tempClipMaskDir.path, 'cm_base.png'),
          width: cmW,
          height: cmH,
        );
      }
      int cmIdx = 0;
      for (final entry in layerClipMaskMap.entries) {
        final ml = entry.value;
        final st = layerStyles?[ml.id] ?? LayerStyle();
        final pth = await _rasterizeClippingMaskPng(
          ml,
          st,
          p.join(tempClipMaskDir.path, 'cm_l_${cmIdx++}.png'),
          width: cmW,
          height: cmH,
        );
        if (pth != null) {
          layerClipMaskPngPaths[entry.key] = pth;
        }
      }
    }

    Directory? tempTlLutDir;
    Directory? tempFilterScriptDir;
    String? safeTlLut;
    final hasTlLut =
        lutPath != null && lutPath.isNotEmpty && File(lutPath).existsSync();
    if (hasTlLut) {
      tempTlLutDir = await Directory.systemTemp.createTemp('ff_tl_lut_');
      final ext = p.extension(lutPath).toLowerCase();
      final copiedLut = p.join(
        tempTlLutDir.path,
        ext == '.3dl' ? 'tl_custom.3dl' : 'tl_custom.cube',
      );
      await File(lutPath).copy(copiedLut);
      safeTlLut = copiedLut.replaceAll('\\', '/').replaceAll(':', '\\:');
    }

    try {
      await _runWithGpuFallback(
        (activeGpu) {
          final args = <String>[
            '-y',
            if (isBaseImage) ...[
              '-loop',
              '1',
              '-framerate',
              '30',
              '-t',
              dur.toStringAsFixed(3),
            ] else if (isStretchedLoop) ...[
              '-stream_loop',
              '-1',
              '-t',
              effectiveSourceReadSec.toStringAsFixed(3),
            ] else if (isShortenedTrim ||
                baseClipTrimStartSec > 0.01 ||
                (hasSpeedChange && effectiveSourceReadSec != null)) ...[
              if (baseClipTrimStartSec > 0.01) ...[
                '-ss',
                baseClipTrimStartSec.toStringAsFixed(3),
              ],
              if (effectiveSourceReadSec != null &&
                  effectiveSourceReadSec > 0.1) ...[
                '-t',
                effectiveSourceReadSec.toStringAsFixed(3),
              ],
            ],
            '-i',
            baseVideo,
          ];
          for (final img in imageLayers) {
            if (img.type == 'video') {
              final lowerOv = img.content.toLowerCase();
              // CRITICAL: FFmpeg requires explicit libvpx-vp9/libvpx input decoder to read WebM Alpha!
              if (lowerOv.endsWith('.webm')) {
                args.addAll([
                  '-c:v',
                  lowerOv.contains('_vp8.webm') ? 'libvpx' : 'libvpx-vp9',
                ]);
              }
              if (img.sourceOffsetSec > 0.02) {
                args.addAll(['-ss', img.sourceOffsetSec.toStringAsFixed(3)]);
              }
              final ovDur = (img.endSec - img.startSec).clamp(0.1, 99999.0).toDouble();
              args.addAll(['-t', ovDur.toStringAsFixed(3)]);
            }
            args.addAll(['-i', resolvedImagePaths[img.id] ?? img.content]);
          }
          for (final aud in audioLayers) {
            final audOffset = aud.sourceOffsetSec;
            final audDur = (aud.endSec - aud.startSec).clamp(0.1, 99999.0).toDouble();
            if (audOffset > 0.02) {
              args.addAll(['-ss', audOffset.toStringAsFixed(3)]);
            }
            args.addAll(['-t', audDur.toStringAsFixed(3), '-i', aud.content]);
          }
          int nextExtraInputIdx = 1 + imageLayers.length + audioLayers.length;
          final int? emojiInputIdx =
              colorEmojiOverlay != null ? nextExtraInputIdx++ : null;
          if (colorEmojiOverlay != null) {
            args.addAll([
              '-f',
              'concat',
              '-safe',
              '0',
              '-i',
              colorEmojiOverlay.concatPath,
            ]);
          }
          final int? baseClipMaskInputIdx =
              baseClipMaskPngPath != null ? nextExtraInputIdx++ : null;
          if (baseClipMaskPngPath != null) {
            args.addAll(['-loop', '1', '-i', baseClipMaskPngPath]);
          }
          final layerClipMaskInputIdx = <String, int>{};
          for (final img in imageLayers) {
            final pth = layerClipMaskPngPaths[img.id];
            if (pth != null) {
              layerClipMaskInputIdx[img.id] = nextExtraInputIdx++;
              args.addAll(['-loop', '1', '-i', pth]);
            }
          }
          final motionConcatInputIndices = <int>[];
          for (final mtAsset in motionTextConcatAssets) {
            motionConcatInputIndices.add(nextExtraInputIdx++);
            args.addAll([
              '-f',
              'concat',
              '-safe',
              '0',
              '-i',
              mtAsset.concatFilePath,
            ]);
          }
          final tickerInputIndices =
              <({int barIdx, int stripIdx, int? badgeIdx})>[];
          for (final tk in tickerExportAssets) {
            final bIdx = nextExtraInputIdx++;
            args.addAll(['-loop', '1', '-i', tk.barPngPath]);
            final sIdx = nextExtraInputIdx++;
            args.addAll(['-loop', '1', '-i', tk.stripPngPath]);
            int? bgIdx;
            if (tk.badgePngPath != null) {
              bgIdx = nextExtraInputIdx++;
              args.addAll(['-loop', '1', '-i', tk.badgePngPath!]);
            }
            tickerInputIndices
                .add((barIdx: bIdx, stripIdx: sIdx, badgeIdx: bgIdx));
          }
          final spectrumInputIndices = <int>[];
          for (final spAsset in spectrumConcatAssets) {
            spectrumInputIndices.add(nextExtraInputIdx++);
            args.addAll([
              '-f',
              'concat',
              '-safe',
              '0',
              '-i',
              spAsset.concatPath,
            ]);
          }

          final filters = <String>[];
          String vLabel = '0:v';
          int inputIdx = 1;

          // 0. Base Clip Speed + Transform (Scale / Rotation / Opacity)
          if (hasSpeedChange || hasBaseTransform) {
            final baseVParts = <String>[];
            if (hasSpeedChange) {
              baseVParts.add(
                'setpts=${(1.0 / safeSpeed).toStringAsFixed(4)}*PTS,fps=30',
              );
            }
            if ((baseClipScale - 1.0).abs() > 0.01) {
              final sStr = baseClipScale.clamp(0.1, 5.0).toStringAsFixed(3);
              baseVParts.add('scale=trunc(iw*$sStr/2)*2:trunc(ih*$sStr/2)*2');
            }
            if (baseClipRotation.abs() > 0.1) {
              final rad =
                  (baseClipRotation * math.pi / 180.0).toStringAsFixed(5);
              baseVParts.add('rotate=$rad:ow=rotw($rad):oh=roth($rad):c=black');
            }
            if (baseClipOpacity < 0.99) {
              baseVParts.add(
                'format=rgba,colorchannelmixer=aa=${baseClipOpacity.clamp(0.0, 1.0).toStringAsFixed(2)},format=yuv420p',
              );
            }
            if (baseVParts.isNotEmpty) {
              filters.add('[$vLabel]${baseVParts.join(',')}[v_bsp]');
              vLabel = 'v_bsp';
            }
          }

          // 0a-canvas. Target Aspect Ratio Canvas (16:9 / 9:16 / 1:1) — applied BEFORE overlays & captions
          final targetCanvas =
              resolveTargetCanvas(targetHeight, aspectRatioMode);
          if (targetCanvas != null) {
            filters.addAll(buildAspectRatioFilters(
              vLabel,
              'v_ar',
              width: targetCanvas.width,
              height: targetCanvas.height,
              fitMode: aspectFitMode,
            ));
            vLabel = 'v_ar';
          }

          // 0a. Fast Resolution Scaling (only when Auto ratio), Blur, Rectangular & Split Masks
          final advFilters = buildAdvancedExportFilters(
            targetHeight: targetCanvas == null ? targetHeight : null,
            fx: clipEffects,
          );
          if (advFilters.isNotEmpty) {
            filters.add('[$vLabel]${advFilters.join(',')}[v_fx]');
            vLabel = 'v_fx';
          }

          // 0b. Chroma Key (Exact RGB Green / Blue Screen Removal + Optional Despill)
          if (clipEffects != null && clipEffects.chromaKeyEnabled) {
            filters.add(
                '[$vLabel]${buildChromaKeyFilterParts(clipEffects).join(',')}[v_ck_alpha]');
            filters.add('color=c=black:s=16x16[ck_bg_raw]');
            filters.add('[ck_bg_raw][v_ck_alpha]scale2ref[ck_bg_s][v_ck_ref]');
            filters.add(
                '[ck_bg_s][v_ck_ref]overlay=0:0:shortest=1:format=auto[v_ck_out]');
            vLabel = 'v_ck_out';
          }

          // 0c. Animated Keyframe Masks (All Shapes) OR Static Circle / Rounded Rectangle Mask
          if (clipEffects != null &&
              clipEffects.maskType != 'none' &&
              (clipEffects.maskType == 'circle' ||
                  clipEffects.maskType == 'rounded_rect' ||
                  _hasAnimatedMaskKeyframes(clipEffects))) {
            final isAnimated = _hasAnimatedMaskKeyframes(clipEffects);
            final innerAlpha = clipEffects.maskInvert ? '255' : '0';
            final outerAlpha = clipEffects.maskInvert ? '0' : '255';

            String sExpr;
            String xExpr;
            String yExpr;
            String rExpr;
            if (isAnimated) {
              sExpr = _buildKeyframeExpr([
                for (final k in clipEffects.keyframes)
                  (t: k.timeSec, v: k.maskSize.clamp(0.05, 1.0)),
              ], easing: clipEffects.easing, keyframes: clipEffects.keyframes);
              xExpr = _buildKeyframeExpr([
                for (final k in clipEffects.keyframes)
                  (t: k.timeSec, v: k.maskX.clamp(0.0, 1.0)),
              ], easing: clipEffects.easing, keyframes: clipEffects.keyframes);
              yExpr = _buildKeyframeExpr([
                for (final k in clipEffects.keyframes)
                  (t: k.timeSec, v: k.maskY.clamp(0.0, 1.0)),
              ], easing: clipEffects.easing, keyframes: clipEffects.keyframes);
              rExpr = _buildKeyframeExpr([
                for (final k in clipEffects.keyframes)
                  (t: k.timeSec, v: k.maskRadius.clamp(0.0, 0.50)),
              ], easing: clipEffects.easing, keyframes: clipEffects.keyframes);
            } else {
              final s = (clipEffects.keyframes.isNotEmpty
                      ? clipEffects.keyframes.last.maskSize
                      : clipEffects.maskSize)
                  .clamp(0.1, 1.0);
              final mx = (clipEffects.keyframes.isNotEmpty
                      ? clipEffects.keyframes.last.maskX
                      : clipEffects.maskX)
                  .clamp(0.0, 1.0);
              final my = (clipEffects.keyframes.isNotEmpty
                      ? clipEffects.keyframes.last.maskY
                      : clipEffects.maskY)
                  .clamp(0.0, 1.0);
              final mr = (clipEffects.keyframes.isNotEmpty
                      ? clipEffects.keyframes.last.maskRadius
                      : clipEffects.maskRadius)
                  .clamp(0.0, 0.50);
              sExpr = s.toStringAsFixed(3);
              xExpr = mx.toStringAsFixed(3);
              yExpr = my.toStringAsFixed(3);
              rExpr = mr.toStringAsFixed(3);
            }

            String insideCond;
            switch (clipEffects.maskType) {
              case 'circle':
                insideCond =
                    'lte(hypot((X-W*($xExpr))/(W*($sExpr)/2),(Y-H*($yExpr))/(H*($sExpr)/2)),1)';
                break;
              case 'rounded_rect':
                final cr = 'min(W*($sExpr),H*($sExpr))*($rExpr)';
                insideCond =
                    'lte(hypot(max(0,abs(X-W*($xExpr))-(W*($sExpr)/2-$cr)),max(0,abs(Y-H*($yExpr))-(H*($sExpr)/2-$cr))),$cr)';
                break;
              case 'split_h':
                insideCond = 'lte(Y,H*($sExpr))';
                break;
              case 'split_v':
                insideCond = 'lte(X,W*($sExpr))';
                break;
              default: // rectangle
                insideCond =
                    'lte(abs(X-W*($xExpr)),W*($sExpr)/2)*lte(abs(Y-H*($yExpr)),H*($sExpr)/2)';
                break;
            }

            final mRefW = outPxSize?.width ?? targetCanvas?.width ?? 1920;
            final mRefH = outPxSize?.height ?? targetCanvas?.height ?? 1080;
            final int mScaleLong = isAnimated ? 240 : 320;
            final int maskW = mRefW >= mRefH
                ? mScaleLong
                : ((((mScaleLong * mRefW) / math.max(1, mRefH)).round() ~/ 2) * 2)
                    .clamp(64, mScaleLong);
            final int maskH = mRefH > mRefW
                ? mScaleLong
                : ((((mScaleLong * mRefH) / math.max(1, mRefW)).round() ~/ 2) * 2)
                    .clamp(64, mScaleLong);
            final featherBlur = clipEffects.maskFeather > 1.5
                ? ',gblur=sigma=${(clipEffects.maskFeather * 0.14).clamp(0.4, 8.0).toStringAsFixed(2)}'
                : '';

            if (isAnimated) {
              final safeDur = (dur > 0.5 ? dur : 60.0).toStringAsFixed(2);
              filters.add(
                "color=c=black:s=${maskW}x$maskH:d=$safeDur:r=25,format=rgba,"
                "geq=r='0':g='0':b='0':"
                "a='if($insideCond,$innerAlpha,$outerAlpha)'$featherBlur[msk_raw]",
              );
            } else {
              filters.add(
                "color=c=black:s=${maskW}x$maskH:d=0.04,format=rgba,"
                "geq=r='0':g='0':b='0':"
                "a='if($insideCond,$innerAlpha,$outerAlpha)'$featherBlur,"
                "loop=loop=-1:size=1:start=0[msk_raw]",
              );
            }
            filters.add('[msk_raw][$vLabel]scale2ref[msk_s][v_mref]');
            filters.add('[v_mref][msk_s]overlay=0:0:shortest=1[v_cmask]');
            vLabel = 'v_cmask';
          }

          // 0c-clip. Photoshop-Style Clipping Mask on Base V1 Video (Shape / PNG Image / Text!)
          if (baseClipMaskLayer != null && baseClipMaskInputIdx != null) {
            final cmW = outPxSize?.width ?? targetCanvas?.width ?? 1920;
            final cmH = outPxSize?.height ?? targetCanvas?.height ?? 1080;
            final invPart =
                (clipEffects?.clippingMaskInvert ?? false) ? ',negate' : '';
            filters.add('[$vLabel]split=2[v_cm_orig][v_cm_src]');
            filters.add(
              '[$baseClipMaskInputIdx:v]format=rgba,scale=$cmW:$cmH:flags=bilinear,alphaextract$invPart[cm_base_a]',
            );
            filters.add('[v_cm_src]format=rgba[v_cm_rgba]');
            filters.add('[v_cm_rgba][cm_base_a]alphamerge[v_cm_cut]');
            filters.add('color=c=black:s=${cmW}x$cmH:r=30[cm_base_blk]');
            filters.add(
              '[cm_base_blk][v_cm_cut]overlay=0:0:shortest=1:format=auto[v_cm_comp]',
            );
            filters.add(
              "[v_cm_orig][v_cm_comp]overlay=0:0:shortest=1:"
              "enable='between(t,${baseClipMaskLayer.startSec.toStringAsFixed(3)},${baseClipMaskLayer.endSec.toStringAsFixed(3)})'[v_clipmasked]",
            );
            vLabel = 'v_clipmasked';
          }

          // 0d. Non-Destructive Edit Tab Pro Color Grading + Built-In/Custom .CUBE LUT + Subject-Safe Cinematic Bars
          final hasBasicColor = brightness.abs() > 0.005 ||
              (contrast - 1.0).abs() > 0.005 ||
              (saturation - 1.0).abs() > 0.005 ||
              warmth.abs() > 0.01;
          if (hasBasicColor) {
            final eqParts = <String>[
              'eq=brightness=${brightness.toStringAsFixed(3)}:contrast=${contrast.toStringAsFixed(3)}:saturation=${saturation.toStringAsFixed(3)}',
            ];
            if (warmth.abs() > 0.01) {
              final w = (warmth * 0.35).clamp(-0.4, 0.4);
              final rs = w.toStringAsFixed(3);
              final bs = (-w).toStringAsFixed(3);
              eqParts.add('colorbalance=rs=$rs:bs=$bs:rm=$rs:bm=$bs');
            }
            filters.add('[$vLabel]${eqParts.join(',')}[v_grade]');
            vLabel = 'v_grade';
          }

          if (hasTlLut && safeTlLut != null) {
            final lutStr = lutIntensity.clamp(0.05, 1.0);
            if (lutStr >= 0.98) {
              filters.add("[$vLabel]lut3d=file='$safeTlLut'[v_lut]");
              vLabel = 'v_lut';
            } else {
              filters.add('[$vLabel]split=2[tl_lut_b][tl_lut_s]');
              filters.add(
                "[tl_lut_s]lut3d=file='$safeTlLut',format=rgba,"
                "colorchannelmixer=aa=${lutStr.toStringAsFixed(2)}[tl_lut_ov]",
              );
              filters.add(
                '[tl_lut_b][tl_lut_ov]overlay=0:0:format=auto[v_lut]',
              );
              vLabel = 'v_lut';
            }
          }

          final postColorParts = <String>[];
          if (sharpen > 0.01) {
            final amt = sharpen.clamp(0.0, 2.5).toStringAsFixed(2);
            postColorParts.add('unsharp=5:5:$amt:5:5:0.0');
          }
          if (vignette > 0.01) {
            final ang = (vignette.clamp(0.0, 1.0) * 1.15).toStringAsFixed(3);
            postColorParts.add('vignette=angle=$ang');
          }
          if (postColorParts.isNotEmpty) {
            filters.add('[$vLabel]${postColorParts.join(',')}[v_postcol]');
            vLabel = 'v_postcol';
          }

          if (softGlow > 0.02) {
            final gSigma = (8.0 + softGlow.clamp(0.0, 1.0) * 14.0).toStringAsFixed(1);
            final gOp = (softGlow.clamp(0.0, 1.0) * 0.45).clamp(0.04, 0.48).toStringAsFixed(2);
            filters.add('[$vLabel]split=2[tl_gl_b][tl_gl_s]');
            filters.add('[tl_gl_s]gblur=sigma=$gSigma[tl_gl_blur]');
            filters.add('[tl_gl_b][tl_gl_blur]blend=all_mode=screen:all_opacity=$gOp[v_glow]');
            vLabel = 'v_glow';
          }

          if (rgbSplit > 0.02) {
            final pxShift = (rgbSplit.clamp(0.0, 1.0) * 8.0).round().clamp(1, 10);
            filters.add(
              '[$vLabel]format=rgba,rgbashift=rh=$pxShift:bh=-$pxShift,format=yuv420p[v_rgbs]',
            );
            vLabel = 'v_rgbs';
          }

          if (filmGrain > 0.02) {
            final grainAmt = (filmGrain.clamp(0.0, 1.0) * 22.0).round().clamp(1, 25);
            filters.add('[$vLabel]noise=alls=$grainAmt:allf=t+u[v_grain]');
            vLabel = 'v_grain';
          }

          if (activeVideoEffect != 'none' && videoEffectIntensity > 0.02) {
            final vfxFilters = buildVideoEffectFilters(
              vLabel,
              'v_vidfx',
              effectId: activeVideoEffect,
              intensity: videoEffectIntensity,
            );
            if (vfxFilters.isNotEmpty) {
              filters.addAll(vfxFilters);
              vLabel = 'v_vidfx';
            }
          }

          if (cinematicBars && cinematicBarHeight > 0.01) {
            filters.addAll(buildCinematicBarsFilters(
              vLabel,
              'v_cbars',
              barRatio: cinematicBarHeight,
              subjectFocus: cinematicBarFocus,
              tagPrefix: 'tlcb',
            ));
            vLabel = 'v_cbars';
          }

          // 0e. Leading Timeline Gap (if single V1 clip starts after 0.0s — preserves exact overlay/caption sync)
          if (hasLeadingGap) {
            final gapPx =
                targetCanvas ?? outPxSize ?? (width: 1920, height: 1080);
            final gapStr = baseClipStartOffsetSec.toStringAsFixed(3);
            filters.add(
              'color=c=black:s=${gapPx.width}x${gapPx.height}:r=30:d=$gapStr,'
              'format=yuv420p,setsar=1,settb=AVTB[v_lead_gap]',
            );
            filters.add(
              '[$vLabel]scale=${gapPx.width}:${gapPx.height}:force_original_aspect_ratio=decrease:flags=bilinear,'
              'pad=${gapPx.width}:${gapPx.height}:(ow-iw)/2:(oh-ih)/2:black,'
              'fps=30,format=yuv420p,setsar=1,settb=AVTB[v_lead_main]',
            );
            filters.add(
              '[v_lead_gap][v_lead_main]concat=n=2:v=1:a=0[v_with_lead]',
            );
            vLabel = 'v_with_lead';
          }

          // 1. Image / Logo Overlays (Full-Frame Fit + Unlimited Zoom Beyond Edges + Opacity/Rotation/ChromaKey!)
          final refOutW = outPxSize?.width ?? targetCanvas?.width ?? 1920;
          final refOutH = outPxSize?.height ?? targetCanvas?.height ?? 1080;
          for (int i = 0; i < imageLayers.length; i++) {
            final img = imageLayers[i];
            final st = layerStyles?[img.id] ?? LayerStyle();
            final imgFx = EffectsStore.of(img.id);
            final scaledTag = 'img_s$i';
            final nextV = 'v_img$i';
            final effScaleVal = (st.isEditableSticker || imgFx.keyframes.isEmpty)
                ? st.scale
                : imgFx.keyframes.last.scale;
            final effZoom = (img.size / 500.0).clamp(0.05, 12.0).toDouble() *
                effScaleVal.clamp(0.05, 12.0).toDouble();
            final fitBoxW =
                (((refOutW * effZoom).round() ~/ 2) * 2).clamp(16, 12000);
            final fitBoxH =
                (((refOutH * effZoom).round() ~/ 2) * 2).clamp(16, 12000);
            final imgChain = <String>[
              if (img.type == 'video')
                'setpts=PTS-STARTPTS+${img.startSec.toStringAsFixed(3)}/TB',
              'format=rgba',
              'scale=$fitBoxW:$fitBoxH:force_original_aspect_ratio=decrease:flags=bilinear',
            ];
            double cropShiftXFrac = 0.0;
            double cropShiftYFrac = 0.0;
            if (imgFx.hasCrop) {
              final l = imgFx.cropLeft.clamp(0.0, 0.85);
              final r = imgFx.cropRight.clamp(0.0, (0.90 - l).clamp(0.0, 0.85));
              final t = imgFx.cropTop.clamp(0.0, 0.85);
              final b = imgFx.cropBottom.clamp(0.0, (0.90 - t).clamp(0.0, 0.85));
              final wFrac = (1.0 - l - r).clamp(0.08, 1.0);
              final hFrac = (1.0 - t - b).clamp(0.08, 1.0);
              imgChain.add(
                'crop=max(2\,trunc(iw*${wFrac.toStringAsFixed(4)}/2)*2):'
                'max(2\,trunc(ih*${hFrac.toStringAsFixed(4)}/2)*2):'
                'trunc(iw*${l.toStringAsFixed(4)}/2)*2:'
                'trunc(ih*${t.toStringAsFixed(4)}/2)*2',
              );
              if (imgFx.cropZoomFill) {
                imgChain.add(
                  'scale=$fitBoxW:$fitBoxH:force_original_aspect_ratio=decrease:flags=bilinear',
                );
              } else {
                cropShiftXFrac = (l - r) * 0.5;
                cropShiftYFrac = (t - b) * 0.5;
              }
            }
            if (imgFx.chromaKeyEnabled) {
              imgChain.addAll(buildChromaKeyFilterParts(imgFx));
            }
            if (st.rotation.abs() > 0.1) {
              final rad = (st.rotation * math.pi / 180.0).toStringAsFixed(4);
              imgChain.add('format=rgba,rotate=$rad:c=none:ow=rotw(iw):oh=roth(ih)');
            }
            if (st.opacity < 0.99) {
              imgChain.add(
                  'format=rgba,colorchannelmixer=aa=${st.opacity.clamp(0.0, 1.0).toStringAsFixed(2)}');
            }
            filters.add('[$inputIdx:v]${imgChain.join(',')}[$scaledTag]');
            final cxShiftPart = cropShiftXFrac.abs() > 0.001
                ? '+${(cropShiftXFrac * fitBoxW).toStringAsFixed(1)}'
                : '';
            final cyShiftPart = cropShiftYFrac.abs() > 0.001
                ? '+${(cropShiftYFrac * fitBoxH).toStringAsFixed(1)}'
                : '';
            final xPosExpr = imgFx.keyframes.isNotEmpty
                ? 'W*(${_buildKeyframeExpr([
                    for (final k in imgFx.keyframes) (t: k.timeSec, v: k.xPos)
                  ], timeVar: 't', easing: imgFx.easing, keyframes: imgFx.keyframes)})-w/2$cxShiftPart'
                : 'W*${img.xPos.toStringAsFixed(3)}-w/2$cxShiftPart';
            final yPosExpr = imgFx.keyframes.isNotEmpty
                ? 'H*(${_buildKeyframeExpr([
                    for (final k in imgFx.keyframes) (t: k.timeSec, v: k.yPos)
                  ], timeVar: 't', easing: imgFx.easing, keyframes: imgFx.keyframes)})-h/2$cyShiftPart'
                : 'H*${img.yPos.toStringAsFixed(3)}-h/2$cyShiftPart';
            final eofAction =
                img.type == 'video' ? ':eof_action=pass:shortest=0' : '';
            final lMaskIdx = layerClipMaskInputIdx[img.id];
            final lMaskObj = layerClipMaskMap[img.id];
            if (lMaskIdx != null && lMaskObj != null) {
              final invPart = imgFx.clippingMaskInvert ? ',negate' : '';
              final effStart = math.max(img.startSec, lMaskObj.startSec);
              final effEnd = math.min(img.endSec, lMaskObj.endSec);
              filters.add(
                'color=c=black@0.0:s=${refOutW}x$refOutH:r=30,format=rgba[cm_lbg$i]',
              );
              filters.add(
                "[cm_lbg$i][$scaledTag]overlay=x='$xPosExpr':y='$yPosExpr':shortest=1:format=auto[cm_lpos$i]",
              );
              filters.add(
                '[$lMaskIdx:v]format=rgba,scale=$refOutW:$refOutH:flags=bilinear,alphaextract$invPart[cm_la$i]',
              );
              filters.add('[cm_lpos$i][cm_la$i]alphamerge[cm_lcut$i]');
              filters.add(
                "[$vLabel][cm_lcut$i]overlay=0:0$eofAction:format=auto:"
                "enable='between(t,${effStart.toStringAsFixed(3)},${effEnd.toStringAsFixed(3)})'[$nextV]",
              );
            } else {
              filters.add(
                "[$vLabel][$scaledTag]overlay="
                "x='$xPosExpr':"
                "y='$yPosExpr'$eofAction:format=auto:"
                "enable='between(t,${img.startSec},${img.endSec})'[$nextV]",
              );
            }
            vLabel = nextV;
            inputIdx++;
          }

          // 2. Shape Overlays with Custom Fill Color, Fill Opacity & Optional Stroke
          for (int i = 0; i < shapeLayers.length; i++) {
            final shp = shapeLayers[i];
            final st = layerStyles?[shp.id] ?? LayerStyle();
            final nextV = 'v_shp$i';
            final kind = shp.content.toLowerCase();
            final s = (shp.size * st.scale).round().clamp(20, 4000);
            final fillColor = ColorUtils.parseColor(shp.color);
            final fillHex = ColorUtils.toFfmpegHex(fillColor);
            final alpha = shp.bgOpacity.clamp(0.0, 1.0);
            final alpha255 = (alpha * 255).round();

            final hasStroke = st.hasStroke && st.strokeWidth >= 0.5;
            final strokeColor = ColorUtils.parseColor(st.strokeColor);
            final strokeHex = ColorUtils.toFfmpegHex(strokeColor);
            final sw = st.strokeWidth.round().clamp(1, 30);

            if (kind.contains('full')) {
              if (hasStroke) {
                final midV = 'v_shpm$i';
                filters.add(
                  "[$vLabel]drawbox="
                  "x=0:y=0:w=iw:h=ih:color=$fillHex@${alpha.toStringAsFixed(2)}:t=fill:"
                  "enable='between(t,${shp.startSec},${shp.endSec})'[$midV]",
                );
                filters.add(
                  "[$midV]drawbox="
                  "x=0:y=0:w=iw:h=ih:color=$strokeHex:t=$sw:"
                  "enable='between(t,${shp.startSec},${shp.endSec})'[$nextV]",
                );
              } else {
                filters.add(
                  "[$vLabel]drawbox="
                  "x=0:y=0:w=iw:h=ih:color=$fillHex@${alpha.toStringAsFixed(2)}:t=fill:"
                  "enable='between(t,${shp.startSec},${shp.endSec})'[$nextV]",
                );
              }
            } else if (kind.contains('circle')) {
              final srcTag = 'shp_c$i';
              final rOuter = s / 2.0;
              final rOuterSq = (rOuter * rOuter).round();
              final rInner =
                  hasStroke ? (rOuter - sw).clamp(1.0, rOuter) : rOuter;
              final rInnerSq = (rInner * rInner).round();
              final distExpr = '(X-W/2)*(X-W/2)+(Y-H/2)*(Y-H/2)';

              if (hasStroke) {
                filters.add(
                  "color=c=black:s=${s}x$s:d=0.04,format=rgba,"
                  "geq=r='if(lte($distExpr,$rInnerSq),${fillColor.red},${strokeColor.red})':"
                  "g='if(lte($distExpr,$rInnerSq),${fillColor.green},${strokeColor.green})':"
                  "b='if(lte($distExpr,$rInnerSq),${fillColor.blue},${strokeColor.blue})':"
                  "a='if(lte($distExpr,$rInnerSq),$alpha255,if(lte($distExpr,$rOuterSq),255,0))',"
                  "loop=loop=-1:size=1:start=0[$srcTag]",
                );
              } else {
                filters.add(
                  "color=c=$fillHex:s=${s}x$s:d=0.04,format=rgba,"
                  "geq=r='r(X,Y)':g='g(X,Y)':b='b(X,Y)':"
                  "a='if(lte($distExpr,$rOuterSq),$alpha255,0)',"
                  "loop=loop=-1:size=1:start=0[$srcTag]",
                );
              }
              filters.add(
                "[$vLabel][$srcTag]overlay="
                "x='(W-w)*${shp.xPos.toStringAsFixed(3)}':"
                "y='(H-h)*${shp.yPos.toStringAsFixed(3)}':"
                "shortest=1:enable='between(t,${shp.startSec},${shp.endSec})'[$nextV]",
              );
            } else if (kind.contains('round')) {
              final srcTag = 'shp_r$i';
              final w = (s * 16 / 9).round();
              final h = s;
              const cr = 24;
              const crOuterSq = cr * cr;
              final crInner = (cr - sw).clamp(2, cr);
              final crInnerSq = crInner * crInner;
              const cornerDist =
                  'pow(max(0,max(24-X,X-(W-24))),2)+pow(max(0,max(24-Y,Y-(H-24))),2)';

              if (hasStroke) {
                final insideInner =
                    'gte(X,$sw)*lte(X,W-$sw)*gte(Y,$sw)*lte(Y,H-$sw)*lte($cornerDist,$crInnerSq)';
                filters.add(
                  "color=c=black:s=${w}x$h:d=0.04,format=rgba,"
                  "geq=r='if($insideInner,${fillColor.red},${strokeColor.red})':"
                  "g='if($insideInner,${fillColor.green},${strokeColor.green})':"
                  "b='if($insideInner,${fillColor.blue},${strokeColor.blue})':"
                  "a='if($insideInner,$alpha255,if(lte($cornerDist,$crOuterSq),255,0))',"
                  "loop=loop=-1:size=1:start=0[$srcTag]",
                );
              } else {
                filters.add(
                  "color=c=$fillHex:s=${w}x$h:d=0.04,format=rgba,"
                  "geq=r='r(X,Y)':g='g(X,Y)':b='b(X,Y)':"
                  "a='if(lte($cornerDist,$crOuterSq),$alpha255,0)',"
                  "loop=loop=-1:size=1:start=0[$srcTag]",
                );
              }
              filters.add(
                "[$vLabel][$srcTag]overlay="
                "x='(W-w)*${shp.xPos.toStringAsFixed(3)}':"
                "y='(H-h)*${shp.yPos.toStringAsFixed(3)}':"
                "shortest=1:enable='between(t,${shp.startSec},${shp.endSec})'[$nextV]",
              );
            } else if (kind.contains('line')) {
              final w = (s * 2.2).round();
              final h = hasStroke ? (8 + sw) : 8;
              if (hasStroke) {
                final midV = 'v_shpm$i';
                filters.add(
                  "[$vLabel]drawbox="
                  "x='(iw-$w)*${shp.xPos.toStringAsFixed(3)}':"
                  "y='(ih-$h)*${shp.yPos.toStringAsFixed(3)}':"
                  "w=$w:h=$h:color=$fillHex@${alpha.toStringAsFixed(2)}:t=fill:"
                  "enable='between(t,${shp.startSec},${shp.endSec})'[$midV]",
                );
                filters.add(
                  "[$midV]drawbox="
                  "x='(iw-$w)*${shp.xPos.toStringAsFixed(3)}':"
                  "y='(ih-$h)*${shp.yPos.toStringAsFixed(3)}':"
                  "w=$w:h=$h:color=$strokeHex:t=${sw.clamp(1, 6)}:"
                  "enable='between(t,${shp.startSec},${shp.endSec})'[$nextV]",
                );
              } else {
                filters.add(
                  "[$vLabel]drawbox="
                  "x='(iw-$w)*${shp.xPos.toStringAsFixed(3)}':"
                  "y='(ih-8)*${shp.yPos.toStringAsFixed(3)}':"
                  "w=$w:h=8:color=$fillHex@${alpha.toStringAsFixed(2)}:t=fill:"
                  "enable='between(t,${shp.startSec},${shp.endSec})'[$nextV]",
                );
              }
            } else {
              // Default: Rectangle
              final w = (s * 16 / 9).round();
              final h = s;
              if (hasStroke) {
                final midV = 'v_shpm$i';
                filters.add(
                  "[$vLabel]drawbox="
                  "x='(iw-$w)*${shp.xPos.toStringAsFixed(3)}':"
                  "y='(ih-$h)*${shp.yPos.toStringAsFixed(3)}':"
                  "w=$w:h=$h:color=$fillHex@${alpha.toStringAsFixed(2)}:t=fill:"
                  "enable='between(t,${shp.startSec},${shp.endSec})'[$midV]",
                );
                filters.add(
                  "[$midV]drawbox="
                  "x='(iw-$w)*${shp.xPos.toStringAsFixed(3)}':"
                  "y='(ih-$h)*${shp.yPos.toStringAsFixed(3)}':"
                  "w=$w:h=$h:color=$strokeHex:t=$sw:"
                  "enable='between(t,${shp.startSec},${shp.endSec})'[$nextV]",
                );
              } else {
                filters.add(
                  "[$vLabel]drawbox="
                  "x='(iw-$w)*${shp.xPos.toStringAsFixed(3)}':"
                  "y='(ih-$h)*${shp.yPos.toStringAsFixed(3)}':"
                  "w=$w:h=$h:color=$fillHex@${alpha.toStringAsFixed(2)}:t=fill:"
                  "enable='between(t,${shp.startSec},${shp.endSec})'[$nextV]",
                );
              }
            }
            vLabel = nextV;
          }

          // 3. Styled Text Overlays (Premiere Pro Styling + Keyframe X/Y/Opacity + Off-Screen Slide-In!)
          for (int i = 0; i < textLayers.length; i++) {
            final txt = textLayers[i];
            final st = layerStyles?[txt.id] ?? LayerStyle();
            final txtFx = EffectsStore.of(txt.id);
            final nextV = 'v_txt$i';
            final safeFont =
                txt.fontPath.replaceAll('\\', '/').replaceAll(':', '\\:');
            final safeText = txt.formattedText
                .replaceAll('\\', '\\\\')
                .replaceAll("'", "\\'")
                .replaceAll(':', '\\:');
            final txtHex = st.hasFill
                ? _toFfmpegColor(txt.color)
                : '0x000000@0.00';
            final effFontSize = (txt.size * st.scale).round().clamp(10, 420);
            final lineGap = ((txt.lineSpacing - 1.0) * 24).round().clamp(0, 60);
            final bgHex = _toFfmpegColor(st.bgColor);
            final padPx = ((st.bgPaddingH + st.bgPaddingV) / 2.0).round().clamp(0, 60);
            final boxPart = (st.hasBackground && txt.bgOpacity > 0.02)
                ? "box=1:boxcolor=$bgHex@${txt.bgOpacity.toStringAsFixed(2)}:boxborderw=$padPx:"
                : "box=0:";
            final strokePart = st.hasStroke && st.strokeWidth >= 0.5
                ? "borderw=${st.strokeWidth.round().clamp(1, 20)}:bordercolor=${_toFfmpegColor(st.strokeColor)}:"
                : "";
            final shadowPart = st.hasShadow
                ? "shadowcolor=${_toFfmpegColor(st.shadowColor)}@${st.shadowOpacity.toStringAsFixed(2)}:shadowx=${st.shadowOffsetX.round()}:shadowy=${st.shadowOffsetY.round()}:"
                : "";

            // Center-anchored X/Y coordinates (supports negative / >100% off-screen animation + Easing!)
            final xExpr = txtFx.keyframes.isNotEmpty
                ? 'w*(${_buildKeyframeExpr([
                    for (final k in txtFx.keyframes) (t: k.timeSec, v: k.xPos)
                  ], timeVar: 't', easing: txtFx.easing, keyframes: txtFx.keyframes)})-text_w/2'
                : 'w*${txt.xPos.toStringAsFixed(3)}-text_w/2';
            final yExpr = txtFx.keyframes.isNotEmpty
                ? 'h*(${_buildKeyframeExpr([
                    for (final k in txtFx.keyframes) (t: k.timeSec, v: k.yPos)
                  ], timeVar: 't', easing: txtFx.easing, keyframes: txtFx.keyframes)})-text_h/2'
                : 'h*${txt.yPos.toStringAsFixed(3)}-text_h/2';
            final alphaPart = txtFx.keyframes.isNotEmpty
                ? "alpha='${_buildKeyframeExpr([
                    for (final k in txtFx.keyframes)
                      (t: k.timeSec, v: k.opacity.clamp(0.0, 1.0))
                  ], timeVar: 't', easing: txtFx.easing, keyframes: txtFx.keyframes)}'"
                : "alpha='${st.opacity.clamp(0.0, 1.0).toStringAsFixed(2)}'";

            filters.add(
              "[$vLabel]drawtext=fontfile='$safeFont':text='$safeText':"
              "fontcolor=$txtHex:fontsize=$effFontSize:line_spacing=$lineGap:"
              "x='$xExpr':y='$yExpr':$alphaPart:"
              "$strokePart$shadowPart$boxPart"
              "enable='between(t,${txt.startSec},${txt.endSec})'[$nextV]",
            );
            vLabel = nextV;
          }

          // 3b. Animated Motion Text Overlays (Lower Thirds, Chapters, Intros, Outros, Kinetic, Neon, Glitch)
          for (int i = 0; i < motionTextConcatAssets.length; i++) {
            final mtAsset = motionTextConcatAssets[i];
            final mtInIdx = motionConcatInputIndices[i];
            final mtTag = 'mt_seq$i';
            final nextV = 'v_mt$i';
            filters.add(
              '[$mtInIdx:v]setpts=PTS-STARTPTS+${mtAsset.startSec.toStringAsFixed(3)}/TB,format=rgba[$mtTag]',
            );
            filters.add(
              "[$vLabel][$mtTag]overlay=${mtAsset.offsetX}:${mtAsset.offsetY}:"
              "eof_action=pass:shortest=0:format=auto:"
              "enable='between(t,${mtAsset.startSec.toStringAsFixed(3)},${mtAsset.endSec.toStringAsFixed(3)})'[$nextV]",
            );
            vLabel = nextV;
          }

          // 3c. Scrolling News Ticker Strips (پٹی — 60fps Infinite Scroll, Urdu RTL & English LTR!)
          for (int i = 0; i < tickerExportAssets.length; i++) {
            final tk = tickerExportAssets[i];
            final idx = tickerInputIndices[i];
            final en =
                "between(t,${tk.startSec.toStringAsFixed(3)},${tk.endSec.toStringAsFixed(3)})";
            final afterBar = 'v_tkb$i';
            filters.add(
              "[$vLabel][${idx.barIdx}:v]overlay=0:${tk.barY}:shortest=1:format=auto:enable='$en'[$afterBar]",
            );
            vLabel = afterBar;

            final tLocal = 'max(0,t-${tk.startSec.toStringAsFixed(3)})';
            final spd = tk.speedPxPerSec.toStringAsFixed(2);
            final cyc = tk.cycleWidthPx;
            final xScrollExpr = tk.scrollRightToLeft
                ? '-mod($tLocal*$spd,$cyc)'
                : 'mod($tLocal*$spd,$cyc)-$cyc';
            final afterStrip = 'v_tks$i';
            filters.add(
              "[$vLabel][${idx.stripIdx}:v]overlay=x='$xScrollExpr':y=${tk.barY}:shortest=1:format=auto:enable='$en'[$afterStrip]",
            );
            vLabel = afterStrip;

            if (idx.badgeIdx != null) {
              final afterBadge = 'v_tkd$i';
              filters.add(
                "[$vLabel][${idx.badgeIdx}:v]overlay=${tk.badgeX}:${tk.barY}:shortest=1:format=auto:enable='$en'[$afterBadge]",
              );
              vLabel = afterBadge;
            }
          }

          // 3d. Audio-Reactive Spectrum Visualizers (20 Designs synced to audio!)
          for (int i = 0; i < spectrumConcatAssets.length; i++) {
            final spAsset = spectrumConcatAssets[i];
            final spInIdx = spectrumInputIndices[i];
            final spTag = 'sp_seq$i';
            final nextV = 'v_sp$i';
            filters.add(
              '[$spInIdx:v]setpts=PTS-STARTPTS+${spAsset.startSec.toStringAsFixed(3)}/TB,format=rgba[$spTag]',
            );
            filters.add(
              "[$vLabel][$spTag]overlay=0:0:eof_action=pass:shortest=0:format=auto:"
              "enable='between(t,${spAsset.startSec.toStringAsFixed(3)},${spAsset.endSec.toStringAsFixed(3)})'[$nextV]",
            );
            vLabel = nextV;
          }

          // 4. Non-Destructive Multi-Track Animated Captions (ASS + 100% Full-Color Emoji PNG Overlay)
          if (hasCaptions && tempAssPath != null) {
            final safeAss =
                tempAssPath.replaceAll('\\', '/').replaceAll(':', '\\:');
            filters.add("[$vLabel]ass='$safeAss'$fontsDirParam[v_cap]");
            vLabel = 'v_cap';
          }
          if (colorEmojiOverlay != null &&
              emojiInputIdx != null &&
              captionPlayRes != null &&
              outPxSize != null) {
            final scaleY = outPxSize.height / captionPlayRes.playResY;
            final dstW = outPxSize.width;
            final dstBandH =
                (((colorEmojiOverlay.bandHeightPx * scaleY).round()) ~/ 2) * 2;
            final dstBandTop = (colorEmojiOverlay.bandTopPx * scaleY).round();
            filters.add(
              '[$emojiInputIdx:v]scale=$dstW:${math.max(2, dstBandH)}:flags=bilinear,format=rgba[emo_s]',
            );
            filters.add(
              '[$vLabel][emo_s]overlay=0:$dstBandTop:eof_action=pass:shortest=0:format=auto[v_emo]',
            );
            vLabel = 'v_emo';
          }

          for (int i = 0; i < adjustmentLayers.length; i++) {
            final layer = adjustmentLayers[i];
            final intensity = layer.adjustmentOpacity.clamp(0.0, 1.0);
            final enable =
                "enable='between(t,${layer.startSec.toStringAsFixed(3)},${layer.endSec.toStringAsFixed(3)})'";
            final parts = <String>[];
            final brightness =
                layer.adjustmentBrightness.clamp(-1.0, 1.0) * intensity;
            final contrast =
                1.0 + (layer.adjustmentContrast.clamp(0.0, 2.0) - 1.0) * intensity;
            final saturation =
                1.0 + (layer.adjustmentSaturation.clamp(0.0, 2.0) - 1.0) * intensity;
            if (brightness.abs() > 0.001 ||
                (contrast - 1.0).abs() > 0.001 ||
                (saturation - 1.0).abs() > 0.001) {
              parts.add(
                'eq=brightness=${brightness.toStringAsFixed(4)}:'
                'contrast=${contrast.toStringAsFixed(4)}:'
                'saturation=${saturation.toStringAsFixed(4)}:$enable',
              );
            }
            final blur = layer.adjustmentBlur.clamp(0.0, 20.0) * intensity;
            if (blur > 0.05) {
              parts.add('gblur=sigma=${blur.toStringAsFixed(2)}:$enable');
            }
            final grain =
                layer.adjustmentGrain.clamp(0.0, 100.0) * intensity;
            if (grain > 0.1) {
              parts.add(
                  'noise=alls=${grain.toStringAsFixed(1)}:allf=t+u:$enable');
            }
            if (parts.isEmpty) continue;
            final nextV = 'v_adj_layer$i';
            filters.add('[$vLabel]${parts.join(',')}[$nextV]');
            vLabel = nextV;
          }

          // 5. Audio Mixing + Base Clip Speed, Volume, Fades, Leading Gap + Optional Auto-Ducking
          String? aLabel;
          String baseAudioTag = '0:a';
          if (hasBaseAudio) {
            final baseAParts = <String>[];
            if (hasSpeedChange) {
              baseAParts.add(buildAtempoFilterChain(safeSpeed));
            }
            if ((baseAudioVolume - 1.0).abs() > 0.01) {
              baseAParts.add(
                'volume=${baseAudioVolume.clamp(0.0, 3.0).toStringAsFixed(2)}',
              );
            }
            if (baseAudioFadeInSec > 0.05) {
              baseAParts.add(
                'afade=t=in:st=0:d=${baseAudioFadeInSec.clamp(0.05, 10.0).toStringAsFixed(2)}',
              );
            }
            if (baseAudioFadeOutSec > 0.05 &&
                clipTimelineDur > baseAudioFadeOutSec + 0.05) {
              final fSt = (clipTimelineDur - baseAudioFadeOutSec)
                  .clamp(0.0, clipTimelineDur)
                  .toStringAsFixed(2);
              baseAParts.add(
                'afade=t=out:st=$fSt:d=${baseAudioFadeOutSec.clamp(0.05, 10.0).toStringAsFixed(2)}',
              );
            }
            if (hasLeadingGap) {
              final delayMs = (baseClipStartOffsetSec * 1000).round();
              baseAParts.add('adelay=$delayMs|$delayMs');
            }
            if (baseAParts.isNotEmpty) {
              filters.add('[0:a]${baseAParts.join(',')}[a_bproc]');
              baseAudioTag = 'a_bproc';
            }
          }
          if (audioLayers.isEmpty) {
            if (hasBaseAudio) aLabel = baseAudioTag;
          } else {
            final delayedTags = <String>[];
            for (int i = 0; i < audioLayers.length; i++) {
              final aud = audioLayers[i];
              final audStyle = layerStyles?[aud.id];
              final audVol = (audStyle?.scale ?? 1.0).clamp(0.0, 3.0).toDouble();
              final audFi = audStyle?.fadeInSec ?? 0.0;
              final audFo = audStyle?.fadeOutSec ?? 0.0;
              final audDur =
                  (aud.endSec - aud.startSec).clamp(0.1, 99999.0).toDouble();
              final delayMs = (aud.startSec * 1000).round();
              final tag = 'aud_d$i';
              final aChain = <String>[];
              if ((audVol - 1.0).abs() > 0.01) {
                aChain.add('volume=${audVol.toStringAsFixed(2)}');
              }
              if (audFi > 0.05) {
                aChain.add(
                  'afade=t=in:st=0:d=${audFi.clamp(0.05, audDur).toStringAsFixed(2)}',
                );
              }
              if (audFo > 0.05 && audDur > audFo + 0.05) {
                final fSt = (audDur - audFo).clamp(0.0, audDur).toStringAsFixed(2);
                aChain.add(
                  'afade=t=out:st=$fSt:d=${audFo.clamp(0.05, audDur).toStringAsFixed(2)}',
                );
              }
              aChain.add('aformat=sample_rates=44100:channel_layouts=stereo');
              if (delayMs > 0) {
                aChain.add('adelay=$delayMs:all=1');
              }
              filters.add('[$inputIdx:a]${aChain.join(',')}[$tag]');
              delayedTags.add('[$tag]');
              inputIdx++;
            }

            if (hasBaseAudio) {
              if (delayedTags.length == 1) {
                if (autoDucking) {
                  filters.add('[$baseAudioTag]asplit=2[voice_main][voice_sc]');
                  filters.add(
                    '${delayedTags.first}[voice_sc]sidechaincompress='
                    'threshold=0.03:ratio=8:attack=20:release=300[bg_ducked]',
                  );
                  filters.add(
                    '[voice_main][bg_ducked]amix=inputs=2:duration=first:normalize=0[a_out]',
                  );
                } else {
                  filters.add(
                    '[$baseAudioTag]${delayedTags.first}amix=inputs=2:duration=first:normalize=0[a_out]',
                  );
                }
              } else {
                final allMusic = delayedTags.join('');
                filters.add(
                  '${allMusic}amix=inputs=${delayedTags.length}:duration=longest:normalize=0[bg_mix]',
                );
                if (autoDucking) {
                  filters.add('[$baseAudioTag]asplit=2[voice_main][voice_sc]');
                  filters.add(
                    '[bg_mix][voice_sc]sidechaincompress='
                    'threshold=0.03:ratio=8:attack=20:release=300[bg_ducked]',
                  );
                  filters.add(
                    '[voice_main][bg_ducked]amix=inputs=2:duration=first:normalize=0[a_out]',
                  );
                } else {
                  filters.add(
                    '[$baseAudioTag][bg_mix]amix=inputs=2:duration=first:normalize=0[a_out]',
                  );
                }
              }
            } else if (delayedTags.length == 1) {
              aLabel = 'aud_d0';
            } else {
              filters.add(
                '${delayedTags.join('')}amix=inputs=${delayedTags.length}:duration=longest:normalize=0[a_out]',
              );
              aLabel = 'a_out';
            }
            if (hasBaseAudio) aLabel = 'a_out';
          }

          // 6. Synced Video + Audio Fade In / Fade Out (Black or White Flash)
          final hasFadeIn = fadeInSec > 0.05;
          final hasFadeOut = fadeOutSec > 0.05 && dur > (fadeOutSec + 0.10);
          if (hasFadeIn || hasFadeOut) {
            final fCol = fadeColor == 'white' ? 'white' : 'black';
            final vFadeParts = <String>[];
            if (hasFadeIn) {
              vFadeParts.add(
                'fade=t=in:st=0:d=${fadeInSec.clamp(0.1, 6.0).toStringAsFixed(2)}:color=$fCol',
              );
            }
            if (hasFadeOut) {
              final fOutStart = (dur - fadeOutSec).clamp(0.0, dur).toStringAsFixed(2);
              vFadeParts.add(
                'fade=t=out:st=$fOutStart:d=${fadeOutSec.clamp(0.1, 6.0).toStringAsFixed(2)}:color=$fCol',
              );
            }
            filters.add('[$vLabel]${vFadeParts.join(',')}[v_fade]');
            vLabel = 'v_fade';

            if (aLabel != null) {
              final aFadeParts = <String>[];
              if (hasFadeIn) {
                aFadeParts.add(
                  'afade=t=in:st=0:d=${fadeInSec.clamp(0.1, 6.0).toStringAsFixed(2)}',
                );
              }
              if (hasFadeOut) {
                final fOutStart = (dur - fadeOutSec).clamp(0.0, dur).toStringAsFixed(2);
                aFadeParts.add(
                  'afade=t=out:st=$fOutStart:d=${fadeOutSec.clamp(0.1, 6.0).toStringAsFixed(2)}',
                );
              }
              filters.add('[$aLabel]${aFadeParts.join(',')}[a_fade]');
              aLabel = 'a_fade';
            }
          }

          // 6b. REA Video target loudness (loudnorm) applied on export.
          if (hasReaTarget && aLabel != null) {
            filters.add('[$aLabel]$reaTarget[a_rea_loud]');
            aLabel = 'a_rea_loud';
          }

          if (filters.isNotEmpty) {
            final fcInline = filters.join(';');
            if (fcInline.length > 16000) {
              final fcDir = tempFilterScriptDir ??=
                  Directory.systemTemp.createTempSync('ff_tl_fc_');
              final fcFile = File(p.join(fcDir.path, 'filtergraph.txt'));
              fcFile.writeAsStringSync(filters.join(';\n'), encoding: utf8);
              args.addAll(['-/filter_complex', fcFile.path]);
            } else {
              args.addAll(['-filter_complex', fcInline]);
            }
          }

          // Smart Stream Copy when video has zero visual filters (skip copy for images, stretched loop, or range/non-destructive trim)
          if (vLabel == '0:v' &&
              !isStretchedLoop &&
              !isBaseImage &&
              !hasSpeedChange &&
              !hasLeadingGap &&
              !hasBaseTransform &&
              baseClipTrimStartSec <= 0.01 &&
              !isShortenedTrim) {
            args.addAll(['-map', '0:v', '-c:v', 'copy']);
          } else if (vLabel == '0:v' && isBaseImage) {
            args.addAll([
              '-map',
              '0:v',
              '-vf',
              'scale=trunc(iw/2)*2:trunc(ih/2)*2,fps=30,format=yuv420p',
              ..._videoEncodeArgs(activeGpu, 20),
              '-pix_fmt',
              'yuv420p',
              '-movflags',
              '+faststart',
            ]);
          } else {
            args.addAll([
              '-map',
              vLabel == '0:v' ? '0:v' : '[$vLabel]',
              ..._videoEncodeArgs(activeGpu, 20),
              '-pix_fmt',
              'yuv420p',
              '-movflags',
              '+faststart',
            ]);
          }

          // Smart Audio Stream Copy when no extra audio layers are mixed and no range trim is active
          if (aLabel != null) {
            final canCopyAudio = aLabel == '0:a' &&
                !hasReaTarget &&
                !isStretchedLoop &&
                !hasSpeedChange &&
                !hasLeadingGap &&
                baseClipTrimStartSec <= 0.01 &&
                !isShortenedTrim;
            if (canCopyAudio) {
              args.addAll(['-map', '0:a', '-c:a', 'copy']);
            } else {
              args.addAll([
                '-map',
                aLabel == '0:a' ? '0:a' : '[$aLabel]',
                '-c:a',
                'aac',
                '-b:a',
                '192k',
              ]);
            }
          }

          args.add(out);
          return args;
        },
        totalDurationSec: dur,
        onProgress: (pVal) {
          if (colorEmojiOverlay != null) {
            onProgress?.call((0.14 + pVal * 0.86).clamp(0.14, 1.0));
          } else {
            onProgress?.call(pVal);
          }
        },
      );

      return out;
    } finally {
      if (tempAssDir != null && await tempAssDir.exists()) {
        await tempAssDir.delete(recursive: true);
      }
      if (tempTlLutDir != null && await tempTlLutDir.exists()) {
        try {
          await tempTlLutDir.delete(recursive: true);
        } catch (_) {}
      }
      final fcDir = tempFilterScriptDir;
      if (fcDir != null && await fcDir.exists()) {
        try {
          await fcDir.delete(recursive: true);
        } catch (_) {}
      }
      final cmDir = tempClipMaskDir;
      if (cmDir != null && await cmDir.exists()) {
        try {
          await cmDir.delete(recursive: true);
        } catch (_) {}
      }
      final mtDir = tempMotionTextDir;
      if (mtDir != null && await mtDir.exists()) {
        try {
          await mtDir.delete(recursive: true);
        } catch (_) {}
      }
      final spDir = tempSpectrumDir;
      if (spDir != null && await spDir.exists()) {
        try {
          await spDir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  /// Compiles any of the 34 Pro Video Effects into native FFmpeg filtergraph chains!
  static List<String> buildVideoEffectFilters(
    String inLabel,
    String outLabel, {
    required String effectId,
    required double intensity,
  }) {
    final fx = VideoEffectLibrary.byId(effectId);
    final k = intensity.clamp(0.0, 1.0);
    if (fx == null || k <= 0.01) return const [];

    final chain = <String>[];
    String cur = inLabel;
    int idx = 0;
    String nextTag() => 'vfx_s${idx++}';

    // 1. Basic Tone / Color EQ + Warmth / Green Tint
    final bVal = (fx.brightness * k).clamp(-0.5, 0.5);
    final cVal = (1.0 + (fx.contrast - 1.0) * k).clamp(0.4, 2.0);
    final sVal = (1.0 + (fx.saturation - 1.0) * k).clamp(0.0, 2.5);
    if (bVal.abs() > 0.005 ||
        (cVal - 1.0).abs() > 0.01 ||
        (sVal - 1.0).abs() > 0.01) {
      final nt = nextTag();
      chain.add(
        '[$cur]eq=brightness=${bVal.toStringAsFixed(3)}:'
        'contrast=${cVal.toStringAsFixed(3)}:'
        'saturation=${sVal.toStringAsFixed(3)}[$nt]',
      );
      cur = nt;
    }

    final wVal = (fx.warmth * k).clamp(-0.85, 0.85);
    final gVal = (fx.tintGreen * k).clamp(-0.65, 0.65);
    if (wVal.abs() > 0.01 || gVal.abs() > 0.01) {
      final rs = (wVal * 0.25).clamp(-0.5, 0.5).toStringAsFixed(3);
      final rm = (wVal * 0.32).clamp(-0.5, 0.5).toStringAsFixed(3);
      final rh = (wVal * 0.28).clamp(-0.5, 0.5).toStringAsFixed(3);
      final bs = (-wVal * 0.25).clamp(-0.5, 0.5).toStringAsFixed(3);
      final bm = (-wVal * 0.30).clamp(-0.5, 0.5).toStringAsFixed(3);
      final bh = (-wVal * 0.22).clamp(-0.5, 0.5).toStringAsFixed(3);
      final gm = (gVal * 0.28).clamp(-0.5, 0.5).toStringAsFixed(3);
      final nt = nextTag();
      chain.add(
        '[$cur]colorbalance=rs=$rs:rm=$rm:rh=$rh:gm=$gm:bs=$bs:bm=$bm:bh=$bh[$nt]',
      );
      cur = nt;
    }

    // 2. Stylistic Duotone / Cinema Grade Modes
    if (fx.duotoneMode != 'none') {
      String? modeFilter;
      switch (fx.duotoneMode) {
        case 'noir':
          modeFilter =
              'colorchannelmixer=.32:.62:.14:0:.32:.62:.14:0:.32:.62:.14';
          break;
        case 'nvg':
          modeFilter =
              'colorchannelmixer=.08:.18:.04:0:.32:.92:.20:0:.05:.22:.08';
          break;
        case 'thermal':
          modeFilter =
              'colorchannelmixer=1.35:-.30:-.20:0:.25:.85:-.55:0:-.75:-.20:1.55';
          break;
        case 'cyber':
          modeFilter =
              'colorchannelmixer=.85:.35:.18:0:.12:.58:.42:0:.35:.28:1.15';
          break;
        case 'gold':
          modeFilter =
              'colorchannelmixer=.82:.56:.18:0:.52:.54:.14:0:.14:.16:.26';
          break;
        case 'teal_orange':
          final amt = (k * 0.22).clamp(0.02, 0.26).toStringAsFixed(3);
          final neg = (-k * 0.18).clamp(-0.24, -0.02).toStringAsFixed(3);
          modeFilter =
              'colorbalance=rs=$neg:gs=0.03:bs=$amt:rh=$amt:gh=0.04:bh=$neg';
          break;
        case 'horror':
          final nR = (-k * 0.16).clamp(-0.22, -0.02).toStringAsFixed(3);
          final pG = (k * 0.10).clamp(0.02, 0.16).toStringAsFixed(3);
          modeFilter = 'colorbalance=rs=$nR:rm=$nR:gs=$pG:gm=$pG:bs=$pG';
          break;
      }
      if (modeFilter != null) {
        final nt = nextTag();
        if (k < 0.96 &&
            fx.duotoneMode != 'teal_orange' &&
            fx.duotoneMode != 'horror') {
          final aTag = '${nt}_a';
          final bTag = '${nt}_b';
          final cTag = '${nt}_c';
          chain.add('[$cur]split=2[$aTag][$bTag]');
          chain.add('[$bTag]$modeFilter[$cTag]');
          chain.add(
            '[$aTag][$cTag]blend=all_mode=normal:all_opacity=${k.toStringAsFixed(2)}[$nt]',
          );
        } else {
          chain.add('[$cur]$modeFilter[$nt]');
        }
        cur = nt;
      }
    }

    // 3. X-Ray Negative
    if (fx.invertColors) {
      final nt = nextTag();
      if (k < 0.96) {
        final aTag = '${nt}_a';
        final bTag = '${nt}_b';
        final cTag = '${nt}_c';
        chain.add('[$cur]split=2[$aTag][$bTag]');
        chain.add('[$bTag]negate[$cTag]');
        chain.add(
          '[$aTag][$cTag]blend=all_mode=normal:all_opacity=${k.toStringAsFixed(2)}[$nt]',
        );
      } else {
        chain.add('[$cur]negate[$nt]');
      }
      cur = nt;
    }

    // 4. Comic Ink Sketch Edges
    if (fx.sketchEdges) {
      final nt = nextTag();
      final aTag = '${nt}_a';
      final bTag = '${nt}_b';
      final cTag = '${nt}_c';
      final op = (0.48 * k).clamp(0.08, 0.55).toStringAsFixed(2);
      chain.add('[$cur]split=2[$aTag][$bTag]');
      chain.add('[$bTag]edgedetect=low=0.10:high=0.32:mode=colormix[$cTag]');
      chain.add('[$aTag][$cTag]blend=all_mode=screen:all_opacity=$op[$nt]');
      cur = nt;
    }

    // 5. Soft Optical Focus Blur
    if (fx.blurAll > 0.02) {
      final sig = (fx.blurAll * k * 6.5).clamp(0.4, 8.0).toStringAsFixed(2);
      final nt = nextTag();
      chain.add('[$cur]gblur=sigma=$sig[$nt]');
      cur = nt;
    }

    // 6. Tilt-Shift Miniature (Top & Bottom Optical Blur)
    if (fx.tiltShift > 0.02) {
      final sig = (fx.tiltShift * k * 12.0).clamp(1.5, 16.0).toStringAsFixed(1);
      final nt = nextTag();
      final mTag = '${nt}_m';
      final tTag = '${nt}_t';
      final bTag = '${nt}_b';
      final tbTag = '${nt}_tb';
      final bbTag = '${nt}_bb';
      final midTag = '${nt}_mid';
      chain.add('[$cur]split=3[$mTag][$tTag][$bTag]');
      chain.add(
        '[$tTag]crop=iw:max(4\\,trunc(ih*0.25/2)*2):0:0,gblur=sigma=$sig[$tbTag]',
      );
      chain.add(
        '[$bTag]crop=iw:max(4\\,trunc(ih*0.25/2)*2):0:ih-max(4\\,trunc(ih*0.25/2)*2),gblur=sigma=$sig[$bbTag]',
      );
      chain.add('[$mTag][$tbTag]overlay=0:0[$midTag]');
      chain.add('[$midTag][$bbTag]overlay=0:H-h[$nt]');
      cur = nt;
    }

    // 7. Dreamy Edge Blur (Soft Peripheral Bokeh Diffusion)
    if (fx.edgeBlur > 0.02) {
      final sig = (fx.edgeBlur * k * 14.0).clamp(2.0, 18.0).toStringAsFixed(1);
      final op = (fx.edgeBlur * k * 0.42).clamp(0.08, 0.48).toStringAsFixed(2);
      final nt = nextTag();
      final aTag = '${nt}_a';
      final bTag = '${nt}_b';
      final cTag = '${nt}_c';
      chain.add('[$cur]split=2[$aTag][$bTag]');
      chain.add('[$bTag]gblur=sigma=$sig[$cTag]');
      chain.add('[$aTag][$cTag]blend=all_mode=softlight:all_opacity=$op[$nt]');
      cur = nt;
    }

    // 8. Ultra Crisp HDR / Sharpen
    if (fx.sharpen > 0.02) {
      final amt = (fx.sharpen * k * 2.1).clamp(0.2, 2.4).toStringAsFixed(2);
      final nt = nextTag();
      chain.add('[$cur]unsharp=5:5:$amt:5:5:0.0[$nt]');
      cur = nt;
    }

    // 9. Dreamy Halation / Neon / Angel Glow
    if (fx.glow > 0.02) {
      final gSig = (8.0 + fx.glow * k * 16.0).toStringAsFixed(1);
      final gOp = (fx.glow * k * 0.48).clamp(0.05, 0.52).toStringAsFixed(2);
      final nt = nextTag();
      final aTag = '${nt}_a';
      final bTag = '${nt}_b';
      final cTag = '${nt}_c';
      chain.add('[$cur]split=2[$aTag][$bTag]');
      chain.add('[$bTag]gblur=sigma=$gSig[$cTag]');
      chain.add('[$aTag][$cTag]blend=all_mode=screen:all_opacity=$gOp[$nt]');
      cur = nt;
    }

    // 10. Warm Film Light Leak (Feathered Edge Burn)
    if (fx.lightLeak > 0.02) {
      final lOp =
          (fx.lightLeak * k * 0.50).clamp(0.06, 0.55).toStringAsFixed(2);
      final hex = ColorUtils.toFfmpegHex(fx.lightLeakColor);
      final nt = nextTag();
      final aTag = '${nt}_a';
      final bTag = '${nt}_b';
      final cTag = '${nt}_c';
      chain.add('[$cur]split=2[$aTag][$bTag]');
      chain.add(
        '[$bTag]drawbox=x=0:y=0:w=iw*0.30:h=ih:color=$hex@0.75:t=fill,gblur=sigma=42[$cTag]',
      );
      chain.add('[$aTag][$cTag]blend=all_mode=screen:all_opacity=$lOp[$nt]');
      cur = nt;
    }

    // 11. Anamorphic Sci-Fi Cyan Lens Flare
    if (fx.anamorphicFlare > 0.02) {
      final fOp =
          (fx.anamorphicFlare * k * 0.50).clamp(0.06, 0.55).toStringAsFixed(2);
      final nt = nextTag();
      final aTag = '${nt}_a';
      final bTag = '${nt}_b';
      final cTag = '${nt}_c';
      chain.add('[$cur]split=2[$aTag][$bTag]');
      chain.add(
        '[$bTag]drawbox=x=0:y=ih*0.46:w=iw:h=ih*0.08:color=0x22D3EE@0.78:t=fill,gblur=sigma=26[$cTag]',
      );
      chain.add('[$aTag][$cTag]blend=all_mode=screen:all_opacity=$fOp[$nt]');
      cur = nt;
    }

    // 12. RGB Chromatic Split
    if (fx.rgbSplit > 0.02) {
      final pxShift = (fx.rgbSplit * k * 9.0).round().clamp(1, 12);
      final nt = nextTag();
      chain.add(
        '[$cur]format=rgba,rgbashift=rh=$pxShift:bh=-$pxShift,format=yuv420p[$nt]',
      );
      cur = nt;
    }

    // 13. CRT / VHS / CCTV Scanlines
    if (fx.scanlines > 0.02) {
      final sOp =
          (fx.scanlines * k * 0.42).clamp(0.06, 0.48).toStringAsFixed(2);
      final nt = nextTag();
      chain.add('[$cur]drawgrid=w=0:h=4:t=1:c=black@$sOp[$nt]');
      cur = nt;
    }

    // 14. Dynamic Action Handheld Camera Shake (Preserves Exact Resolution!)
    if (fx.shake > 0.02) {
      final zoom = (1.0 + fx.shake * k * 0.06).clamp(1.01, 1.07);
      final zStr = zoom.toStringAsFixed(4);
      final nt = nextTag();
      chain.add(
        '[$cur]scale=trunc(iw*$zStr/2)*2:trunc(ih*$zStr/2)*2:flags=bilinear,'
        "crop=trunc(iw/$zStr/2)*2:trunc(ih/$zStr/2)*2:"
        "x='(iw-ow)/2+sin(t*13)*(iw-ow)*0.42':"
        "y='(ih-oh)/2+cos(t*17)*(ih-oh)*0.42'[$nt]",
      );
      cur = nt;
    }

    // 15. Organic Film Grain Noise
    if (fx.grain > 0.02) {
      final gAmt = (fx.grain * k * 24.0).round().clamp(2, 28);
      final nt = nextTag();
      chain.add('[$cur]noise=alls=$gAmt:allf=t+u[$nt]');
      cur = nt;
    }

    // 16. Cinema Vignette
    if (fx.vignette > 0.02) {
      final ang = (fx.vignette * k * 1.18).clamp(0.08, 1.35).toStringAsFixed(3);
      final nt = nextTag();
      chain.add('[$cur]vignette=angle=$ang[$nt]');
      cur = nt;
    }

    if (chain.isEmpty) return const [];
    // Ensure output pixel format is yuv420p and binds cleanly to [outLabel]
    chain.add('[$cur]format=yuv420p[$outLabel]');
    return chain;
  }

  /// Merge Videos (Lossless when contiguous/unmodified; auto-encodes seamlessly for images, trims, gaps, speed, volume, or mute)
  static Future<String> mergeVideos(
    List<String> paths, {
    List<double>? clipStartSecs,
    List<double>? clipDurations,
    List<double>? clipTrimStarts,
    List<double>? clipSpeeds,
    List<double>? clipVolumes,
    List<bool>? clipAudioMuted,
    bool avoidOverwrite = true,
    void Function(double progress)? onProgress,
  }) async {
    final hasNonDestructiveTrim =
        clipTrimStarts != null && clipTrimStarts.any((t) => t > 0.02);
    final hasSpeedMod =
        clipSpeeds != null && clipSpeeds.any((s) => (s - 1.0).abs() > 0.01);
    final hasVolMod =
        clipVolumes != null && clipVolumes.any((v) => (v - 1.0).abs() > 0.01);
    final hasMute = clipAudioMuted != null && clipAudioMuted.any((m) => m);
    bool hasGaps = false;
    if (clipStartSecs != null &&
        clipDurations != null &&
        clipStartSecs.length == paths.length &&
        clipDurations.length == paths.length) {
      if (clipStartSecs.isNotEmpty && clipStartSecs.first > 0.05) {
        hasGaps = true;
      }
      for (int i = 1; i < paths.length; i++) {
        if ((clipStartSecs[i] - (clipStartSecs[i - 1] + clipDurations[i - 1])) >
            0.05) {
          hasGaps = true;
          break;
        }
      }
    }
    if (paths.any(isImageFile) ||
        hasNonDestructiveTrim ||
        hasSpeedMod ||
        hasVolMod ||
        hasMute ||
        hasGaps) {
      return mergeWithTransition(
        paths,
        transition: 'none',
        duration: 0.0,
        clipStartSecs: clipStartSecs,
        clipDurations: clipDurations,
        clipTrimStarts: clipTrimStarts,
        clipSpeeds: clipSpeeds,
        clipVolumes: clipVolumes,
        clipAudioMuted: clipAudioMuted,
        avoidOverwrite: avoidOverwrite,
        onProgress: onProgress,
      );
    }
    final out = _outPath(paths.first, '_merged', '.mp4', avoidOverwrite);
    final tempList = File(
      p.join(
        Directory.systemTemp.path,
        'ff_merge_list_${DateTime.now().microsecondsSinceEpoch}.txt',
      ),
    );
    final content =
        paths.map((f) => "file '${f.replaceAll("'", "'\\''")}'").join('\n');
    await tempList.writeAsString(content);

    try {
      await _runWithProgress(
        [
          '-y',
          '-f',
          'concat',
          '-safe',
          '0',
          '-i',
          tempList.path,
          '-c',
          'copy',
          out,
        ],
        onProgress: onProgress,
      );
      return out;
    } finally {
      if (await tempList.exists()) await tempList.delete();
    }
  }

  /// Merge Videos with Per-Cut xfade Transitions, Timeline Gaps, Per-Clip Speed/Volume/Fades/Transforms/Effects,
  /// Zero-Drift Hard Cuts (true concat), and Transition Overlap Reporting!
  static Future<String> mergeWithTransition(
    List<String> paths, {
    String transition = 'dissolve',
    double duration = 1.0,
    List<String>? perCutTransitions,
    List<double>? perCutDurations,
    List<double>? clipStartSecs,
    List<double>? clipDurations,
    List<double>? clipTrimStarts,
    List<double>? clipSpeeds,
    List<double>? clipVolumes,
    List<double>? clipFadeIns,
    List<double>? clipFadeOuts,
    List<double>? clipScales,
    List<double>? clipRotations,
    List<double>? clipOpacities,
    List<AdvancedEffectsData?>? clipEffectsList,
    List<bool>? clipAudioMuted,
    String? customOutputPath,
    bool avoidOverwrite = true,
    void Function(List<({double seamSec, double overlapSec})> overlaps)?
        onTransitionsComputed,
    void Function(double progress)? onProgress,
  }) async {
    if (paths.length < 2) return paths.first;
    final hasCustomCuts =
        perCutTransitions != null && perCutTransitions.isNotEmpty;
    final out = customOutputPath != null
        ? uniqueOutputPath(customOutputPath, avoidOverwrite: avoidOverwrite)
        : _outPath(
            paths.first,
            hasCustomCuts ? '_transitions' : '_$transition',
            '.mp4',
            avoidOverwrite,
          );

    // If first clip is an image, use crisp 1920x1080 (or its probed size if larger)
    final probedFirst = await _probeVideoPixelSize(paths.first);
    final basePx = isImageFile(paths.first) &&
            (probedFirst.width < 640 || probedFirst.height < 360)
        ? (width: 1920, height: 1080)
        : probedFirst;

    final durs = <double>[];
    final speeds = <double>[];
    final volumes = <double>[];
    final hasAudios = <bool>[];
    final isImgs = <bool>[];

    for (int i = 0; i < paths.length; i++) {
      final path = paths[i];
      final img = isImageFile(path);
      isImgs.add(img);
      final sp = (!img && clipSpeeds != null && i < clipSpeeds.length)
          ? clipSpeeds[i].clamp(0.25, 4.0).toDouble()
          : 1.0;
      speeds.add(sp);

      final vol = (clipVolumes != null && i < clipVolumes.length)
          ? clipVolumes[i].clamp(0.0, 3.0).toDouble()
          : 1.0;
      volumes.add(vol);

      final customDur = (clipDurations != null &&
              i < clipDurations.length &&
              clipDurations[i] > 0.2)
          ? clipDurations[i]
          : null;
      if (img) {
        durs.add(customDur ?? 5.0);
        hasAudios.add(false);
      } else {
        final rawD = customDur ?? (await _probeDuration(path) / sp);
        durs.add(rawD > 0.2 ? rawD : 3.0);
        final isMuted = (clipAudioMuted != null &&
                i < clipAudioMuted.length &&
                clipAudioMuted[i]) ||
            vol <= 0.005;
        hasAudios.add(isMuted ? false : await _probeHasAudio(path));
      }
    }
    final anyAudio = hasAudios.any((h) => h);

    final double leadingGapSec =
        (clipStartSecs != null && clipStartSecs.isNotEmpty && clipStartSecs[0] > 0.05)
            ? clipStartSecs[0]
            : 0.0;

    // Pre-compute gaps, cut specs, expected total duration, and exact xfade overlap shifts
    double expectedTotalDur = leadingGapSec + durs[0];
    final cutSpecs = <({
      String trans,
      double dur,
      bool isHardCut,
      double gapSec,
    })>[];
    final transitionOverlaps = <({double seamSec, double overlapSec})>[];

    for (int i = 1; i < paths.length; i++) {
      final cutIdx = i - 1;
      final double gapSec = (clipStartSecs != null &&
              i < clipStartSecs.length &&
              cutIdx < clipStartSecs.length)
          ? (clipStartSecs[i] - (clipStartSecs[cutIdx] + durs[cutIdx]))
          : 0.0;
      final bool hasGap = gapSec > 0.05;

      final rawTrans = (perCutTransitions != null &&
              cutIdx < perCutTransitions.length &&
              perCutTransitions[cutIdx].isNotEmpty)
          ? perCutTransitions[cutIdx]
          : transition;
      final bool isHardCut = hasGap || rawTrans == 'none';
      final rawDur = (perCutDurations != null && cutIdx < perCutDurations.length)
          ? perCutDurations[cutIdx]
          : duration;
      final maxAllowed = math.min(durs[i - 1], durs[i]) * 0.45;
      final cutDur = isHardCut
          ? 0.0
          : rawDur.clamp(0.20, maxAllowed.clamp(0.20, 3.0)).toDouble();

      cutSpecs.add((
        trans: isHardCut ? 'none' : rawTrans,
        dur: cutDur,
        isHardCut: isHardCut,
        gapSec: hasGap ? gapSec : 0.0,
      ));

      if (hasGap) {
        expectedTotalDur += gapSec + durs[i];
      } else if (isHardCut) {
        expectedTotalDur += durs[i];
      } else {
        final seamOnTimeline = (clipStartSecs != null && i < clipStartSecs.length)
            ? clipStartSecs[i]
            : expectedTotalDur;
        transitionOverlaps.add((seamSec: seamOnTimeline, overlapSec: cutDur));
        expectedTotalDur =
            (expectedTotalDur - cutDur).clamp(0.1, 99999.0) + durs[i];
      }
    }

    onTransitionsComputed?.call(transitionOverlaps);

    Directory? tempFilterScriptDir;
    try {
      await _runWithGpuFallback(
        (activeGpu) {
          final args = <String>['-y'];
          for (int i = 0; i < paths.length; i++) {
            if (isImgs[i]) {
              args.addAll([
                '-loop',
                '1',
                '-framerate',
                '30',
                '-t',
                durs[i].toStringAsFixed(3),
                '-i',
                paths[i],
              ]);
            } else {
              final tStart = (clipTrimStarts != null &&
                      i < clipTrimStarts.length &&
                      clipTrimStarts[i] > 0.02)
                  ? clipTrimStarts[i]
                  : 0.0;
              if (tStart > 0.02) {
                args.addAll(['-ss', tStart.toStringAsFixed(3)]);
              }
              if (clipDurations != null &&
                  i < clipDurations.length &&
                  clipDurations[i] > 0.2) {
                final srcReadSec = (durs[i] * speeds[i]).clamp(0.1, 99999.0);
                args.addAll(['-t', srcReadSec.toStringAsFixed(3)]);
              }
              args.addAll(['-i', paths[i]]);
            }
          }

          final filters = <String>[];
          // 1. Normalize ALL clips individually (Speed, Per-Clip Transform, Per-Clip Effects, Scale/Pad, Volume, Fades)
          for (int i = 0; i < paths.length; i++) {
            final vParts = <String>[];
            if (!isImgs[i] && (speeds[i] - 1.0).abs() > 0.01) {
              vParts.add(
                'setpts=${(1.0 / speeds[i]).toStringAsFixed(4)}*PTS',
              );
            }
            final clipFx =
                (clipEffectsList != null && i < clipEffectsList.length)
                    ? clipEffectsList[i]
                    : null;
            if (clipFx != null) {
              vParts.addAll(buildAdvancedExportFilters(fx: clipFx));
              if (clipFx.chromaKeyEnabled) {
                vParts.addAll(buildChromaKeyFilterParts(clipFx));
              }
            }
            final cScale = (clipScales != null && i < clipScales.length)
                ? clipScales[i]
                : 1.0;
            if ((cScale - 1.0).abs() > 0.01) {
              final sStr = cScale.clamp(0.1, 5.0).toStringAsFixed(3);
              vParts.add('scale=trunc(iw*$sStr/2)*2:trunc(ih*$sStr/2)*2');
            }
            final cRot = (clipRotations != null && i < clipRotations.length)
                ? clipRotations[i]
                : 0.0;
            if (cRot.abs() > 0.1) {
              final rad = (cRot * math.pi / 180.0).toStringAsFixed(5);
              vParts.add('rotate=$rad:ow=rotw($rad):oh=roth($rad):c=black');
            }
            final cOp = (clipOpacities != null && i < clipOpacities.length)
                ? clipOpacities[i]
                : 1.0;
            if (cOp < 0.99) {
              vParts.add(
                'format=rgba,colorchannelmixer=aa=${cOp.clamp(0.0, 1.0).toStringAsFixed(2)}',
              );
            }
            vParts.addAll([
              'scale=${basePx.width}:${basePx.height}:force_original_aspect_ratio=decrease:flags=bilinear',
              'pad=${basePx.width}:${basePx.height}:(ow-iw)/2:(oh-ih)/2:black',
              'fps=30',
              'format=yuv420p',
              'setsar=1',
              'trim=0:${durs[i].toStringAsFixed(3)}',
              'setpts=PTS-STARTPTS',
              'settb=AVTB',
            ]);
            filters.add('[$i:v]${vParts.join(',')}[vn$i]');

            if (anyAudio) {
              if (hasAudios[i]) {
                final aParts = <String>[
                  'aresample=48000',
                  'aformat=sample_fmts=fltp:channel_layouts=stereo',
                ];
                if ((speeds[i] - 1.0).abs() > 0.01) {
                  aParts.add(buildAtempoFilterChain(speeds[i]));
                }
                if ((volumes[i] - 1.0).abs() > 0.01) {
                  aParts.add('volume=${volumes[i].toStringAsFixed(2)}');
                }
                final fIn = (clipFadeIns != null && i < clipFadeIns.length)
                    ? clipFadeIns[i]
                    : 0.0;
                if (fIn > 0.05) {
                  aParts.add(
                    'afade=t=in:st=0:d=${fIn.clamp(0.05, 10.0).toStringAsFixed(2)}',
                  );
                }
                final fOut = (clipFadeOuts != null && i < clipFadeOuts.length)
                    ? clipFadeOuts[i]
                    : 0.0;
                if (fOut > 0.05 && durs[i] > fOut + 0.05) {
                  final fSt = (durs[i] - fOut).clamp(0.0, durs[i]).toStringAsFixed(2);
                  aParts.add(
                    'afade=t=out:st=$fSt:d=${fOut.clamp(0.05, 10.0).toStringAsFixed(2)}',
                  );
                }
                aParts.addAll([
                  'atrim=0:${durs[i].toStringAsFixed(3)}',
                  'asetpts=PTS-STARTPTS',
                ]);
                filters.add('[$i:a]${aParts.join(',')}[an$i]');
              } else {
                filters.add(
                  'anullsrc=r=48000:cl=stereo,'
                  'atrim=0:${durs[i].toStringAsFixed(3)},asetpts=PTS-STARTPTS[an$i]',
                );
              }
            }
          }

          // 2. Optional leading gap before Clip 0
          String prevV = 'vn0';
          String prevA = 'an0';
          double totalSoFar = durs[0];

          if (leadingGapSec > 0.05) {
            final lg = leadingGapSec.toStringAsFixed(3);
            filters.add(
              'color=c=black:s=${basePx.width}x${basePx.height}:r=30:d=$lg,'
              'format=yuv420p,setsar=1,settb=AVTB[v_lgap]',
            );
            if (anyAudio) {
              filters.add(
                'anullsrc=r=48000:cl=stereo,atrim=0:$lg,asetpts=PTS-STARTPTS[a_lgap]',
              );
              filters.add(
                '[v_lgap][a_lgap][vn0][an0]concat=n=2:v=1:a=1[v_init_raw][a_init]',
              );
              filters.add('[v_init_raw]settb=AVTB[v_init]');
              prevA = 'a_init';
            } else {
              filters.add(
                '[v_lgap][vn0]concat=n=2:v=1:a=0[v_init_raw]',
              );
              filters.add('[v_init_raw]settb=AVTB[v_init]');
            }
            prevV = 'v_init';
            totalSoFar = leadingGapSec + durs[0];
          }

          // 3. Chain Gaps (black+silence concat), Hard Cuts (zero-overlap concat), and xfade Transitions
          for (int i = 1; i < paths.length; i++) {
            final spec = cutSpecs[i - 1];
            final nextV = 'v$i';
            final nextA = 'a$i';

            if (spec.gapSec > 0.05) {
              final gStr = spec.gapSec.toStringAsFixed(3);
              filters.add(
                'color=c=black:s=${basePx.width}x${basePx.height}:r=30:d=$gStr,'
                'format=yuv420p,setsar=1,settb=AVTB[v_gap_$i]',
              );
              if (anyAudio) {
                filters.add(
                  'anullsrc=r=48000:cl=stereo,atrim=0:$gStr,asetpts=PTS-STARTPTS[a_gap_$i]',
                );
                filters.add(
                  '[$prevV][$prevA][v_gap_$i][a_gap_$i][vn$i][an$i]'
                  'concat=n=3:v=1:a=1[${nextV}_raw][$nextA]',
                );
                filters.add('[${nextV}_raw]settb=AVTB[$nextV]');
                prevA = nextA;
              } else {
                filters.add(
                  '[$prevV][v_gap_$i][vn$i]concat=n=3:v=1:a=0[${nextV}_raw]',
                );
                filters.add('[${nextV}_raw]settb=AVTB[$nextV]');
              }
              prevV = nextV;
              totalSoFar += spec.gapSec + durs[i];
            } else if (spec.isHardCut) {
              if (anyAudio) {
                filters.add(
                  '[$prevV][$prevA][vn$i][an$i]'
                  'concat=n=2:v=1:a=1[${nextV}_raw][$nextA]',
                );
                filters.add('[${nextV}_raw]settb=AVTB[$nextV]');
                prevA = nextA;
              } else {
                filters.add(
                  '[$prevV][vn$i]concat=n=2:v=1:a=0[${nextV}_raw]',
                );
                filters.add('[${nextV}_raw]settb=AVTB[$nextV]');
              }
              prevV = nextV;
              totalSoFar += durs[i];
            } else {
              final offset = (totalSoFar - spec.dur).clamp(0.05, 99999.0);
              filters.add(
                '[$prevV][vn$i]xfade=transition=${spec.trans}:'
                'duration=${spec.dur.toStringAsFixed(3)}:offset=${offset.toStringAsFixed(3)}[$nextV]',
              );
              prevV = nextV;

              if (anyAudio) {
                filters.add(
                  '[$prevA][an$i]acrossfade=d=${spec.dur.toStringAsFixed(3)}:c1=tri:c2=tri[$nextA]',
                );
                prevA = nextA;
              }
              totalSoFar = offset + durs[i];
            }
          }

          final fcInline = filters.join(';');
          if (fcInline.length > 16000) {
            final fcDir = tempFilterScriptDir ??=
                Directory.systemTemp.createTempSync('ff_merge_fc_');
            final fcFile = File(p.join(fcDir.path, 'merge_filtergraph.txt'));
            fcFile.writeAsStringSync(filters.join(';\n'), encoding: utf8);
            args.addAll(['-/filter_complex', fcFile.path]);
          } else {
            args.addAll(['-filter_complex', fcInline]);
          }

          args.addAll([
            '-map',
            '[$prevV]',
            if (anyAudio) ...['-map', '[$prevA]'],
            ..._videoEncodeArgs(activeGpu, 20),
            '-pix_fmt',
            'yuv420p',
            '-movflags',
            '+faststart',
            if (anyAudio) ...['-c:a', 'aac', '-b:a', '192k'],
            out,
          ]);
          return args;
        },
        totalDurationSec: expectedTotalDur,
        onProgress: onProgress,
      );

      return out;
    } finally {
      final fcDir = tempFilterScriptDir;
      if (fcDir != null && await fcDir.exists()) {
        try {
          await fcDir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  /// Add Text Overlay
  static Future<String> addTextOverlay(
    String inputPath,
    String text, {
    String fontPath = r'C:\Windows\Fonts\arial.ttf',
    int fontSize = 48,
    String fontColor = 'white',
    String position = 'bottom',
    double startSec = 0,
    double endSec = 10,
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    final out = _outPath(inputPath, '_text');
    final safeFont = fontPath.replaceAll('\\', '/').replaceAll(':', '\\:');
    final safeText = text
        .replaceAll('\\', '\\\\')
        .replaceAll("'", "\\'")
        .replaceAll(':', '\\:');
    final colorHex = _toFfmpegColor(fontColor);
    final xy = TimelineLayer.presetToXY(position);

    await _runWithGpuFallback(
      (activeGpu) => [
        '-y',
        '-i',
        inputPath,
        '-vf',
        "drawtext=fontfile='$safeFont':text='$safeText':fontcolor=$colorHex:"
            "fontsize=$fontSize:x='(w-text_w)*${xy.$1}':y='(h-text_h)*${xy.$2}':"
            "enable='between(t,$startSec,$endSec)'",
        ..._videoEncodeArgs(activeGpu, 20),
        '-c:a',
        'copy',
        out,
      ],
      totalDurationSec: dur,
      onProgress: onProgress,
    );
    return out;
  }

  /// 10 Built-In Professional Cinematic 3D .CUBE LUTs (100% Offline, Cached in AppData)
  static const List<({String id, String name, int c1, int c2})> builtInLutPack = [
    (id: 'teal_orange', name: 'Teal & Orange', c1: 0xFF0E7490, c2: 0xFFF97316),
    (id: 'kodak_2383', name: 'Kodak 2383', c1: 0xFF1E293B, c2: 0xFFEAB308),
    (id: 'moody_doc', name: 'Moody Doc', c1: 0xFF0F172A, c2: 0xFF475569),
    (id: 'golden_hour', name: 'Golden Hour', c1: 0xFFB45309, c2: 0xFFFDE047),
    (id: 'cyberpunk', name: 'Cyberpunk', c1: 0xFF312E81, c2: 0xFFEC4899),
    (id: 'clean_vlog', name: 'Clean Vlog', c1: 0xFF38BDF8, c2: 0xFFF8FAFC),
    (id: 'vintage_70s', name: 'Vintage 70s', c1: 0xFF78350F, c2: 0xFFFCD34D),
    (id: 'arctic_cold', name: 'Arctic Cold', c1: 0xFF0284C7, c2: 0xFFBAE6FD),
    (id: 'emerald_cinema', name: 'Emerald Film', c1: 0xFF065F46, c2: 0xFF34D399),
    (id: 'noir_bw', name: 'Noir B&W', c1: 0xFF09090B, c2: 0xFFE4E4E7),
  ];

  /// Generates & caches a genuine 17x17x17 3D .CUBE LUT file on disk (compatible with FFmpeg lut3d)
  static Future<String> ensureBuiltInLutFile(String lutId) async {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final lutDir = Directory(p.join(appData, 'FFmpegStudioPro', 'luts'));
    if (!lutDir.existsSync()) lutDir.createSync(recursive: true);

    final outFile = File(p.join(lutDir.path, 'builtin_${lutId}_v1.cube'));
    if (outFile.existsSync() && outFile.lengthSync() > 10000) {
      return outFile.path;
    }

    const size = 17;
    final buf = StringBuffer();
    buf.writeln('TITLE "FFmpeg Studio - $lutId"');
    buf.writeln('LUT_3D_SIZE $size');
    buf.writeln('DOMAIN_MIN 0.0 0.0 0.0');
    buf.writeln('DOMAIN_MAX 1.0 1.0 1.0');

    double sCurve(double x, double strength) {
      final c = x.clamp(0.0, 1.0);
      final s = c * c * (3.0 - 2.0 * c);
      return (c * (1.0 - strength) + s * strength).clamp(0.0, 1.0);
    }

    // Standard .cube order: R fastest, then G, then B
    for (int bi = 0; bi < size; bi++) {
      final b0 = bi / (size - 1);
      for (int gi = 0; gi < size; gi++) {
        final g0 = gi / (size - 1);
        for (int ri = 0; ri < size; ri++) {
          final r0 = ri / (size - 1);
          double r = r0;
          double g = g0;
          double b = b0;
          final luma = 0.2126 * r0 + 0.7152 * g0 + 0.0722 * b0;
          final sh = (1.0 - luma).clamp(0.0, 1.0);
          final hi = luma.clamp(0.0, 1.0);

          switch (lutId) {
            case 'teal_orange':
              r = sCurve(r0, 0.35) + 0.11 * hi - 0.06 * sh;
              g = sCurve(g0, 0.30) + 0.02 * sh + 0.02 * hi;
              b = sCurve(b0, 0.35) + 0.12 * sh - 0.09 * hi;
              break;
            case 'kodak_2383':
              r = sCurve(r0, 0.50) + 0.05 * hi - 0.02 * sh;
              g = sCurve(g0, 0.45) + 0.01 * hi;
              b = sCurve(b0, 0.50) + 0.04 * sh - 0.05 * hi;
              final kL = 0.2126 * r + 0.7152 * g + 0.0722 * b;
              r = kL + (r - kL) * 1.12;
              g = kL + (g - kL) * 1.04;
              b = kL + (b - kL) * 1.08;
              break;
            case 'moody_doc':
              r = sCurve(r0, 0.45) * 0.94 - 0.03 * sh;
              g = sCurve(g0, 0.45) * 0.96;
              b = sCurve(b0, 0.45) * 1.02 + 0.04 * sh;
              final mL = 0.2126 * r + 0.7152 * g + 0.0722 * b;
              r = mL + (r - mL) * 0.78;
              g = mL + (g - mL) * 0.78;
              b = mL + (b - mL) * 0.84;
              break;
            case 'golden_hour':
              r = sCurve(r0, 0.25) + 0.12 * hi + 0.04 * sh;
              g = sCurve(g0, 0.22) + 0.05 * hi + 0.02 * sh;
              b = sCurve(b0, 0.25) - 0.10 * hi + 0.02 * sh;
              break;
            case 'cyberpunk':
              r = sCurve(r0, 0.55) + 0.10 * hi + 0.05 * sh;
              g = sCurve(g0, 0.45) - 0.05 * sh + 0.04 * hi;
              b = sCurve(b0, 0.55) + 0.14 * sh + 0.08 * hi;
              final cL = 0.2126 * r + 0.7152 * g + 0.0722 * b;
              r = cL + (r - cL) * 1.25;
              g = cL + (g - cL) * 1.15;
              b = cL + (b - cL) * 1.30;
              break;
            case 'clean_vlog':
              r = sCurve(r0 * 1.04 + 0.015, 0.22);
              g = sCurve(g0 * 1.03 + 0.015, 0.22);
              b = sCurve(b0 * 1.02 + 0.015, 0.22);
              final vL = 0.2126 * r + 0.7152 * g + 0.0722 * b;
              r = vL + (r - vL) * 1.12;
              g = vL + (g - vL) * 1.10;
              b = vL + (b - vL) * 1.08;
              break;
            case 'vintage_70s':
              r = (r0 * 0.88 + 0.07) + 0.06 * hi;
              g = (g0 * 0.86 + 0.06) + 0.03 * hi;
              b = (b0 * 0.80 + 0.05) - 0.06 * hi;
              break;
            case 'arctic_cold':
              r = sCurve(r0, 0.35) - 0.07 * sh - 0.02 * hi;
              g = sCurve(g0, 0.35) + 0.02 * hi;
              b = sCurve(b0, 0.35) + 0.12 * sh + 0.06 * hi;
              break;
            case 'emerald_cinema':
              r = sCurve(r0, 0.40) + 0.04 * hi - 0.05 * sh;
              g = sCurve(g0, 0.40) + 0.07 * sh + 0.03 * hi;
              b = sCurve(b0, 0.40) + 0.04 * sh - 0.05 * hi;
              break;
            case 'noir_bw':
              final mono = sCurve(luma, 0.70);
              r = mono;
              g = mono;
              b = mono;
              break;
          }

          buf.writeln(
            '${r.clamp(0.0, 1.0).toStringAsFixed(5)} '
            '${g.clamp(0.0, 1.0).toStringAsFixed(5)} '
            '${b.clamp(0.0, 1.0).toStringAsFixed(5)}',
          );
        }
      }
    }

    await outFile.writeAsString(buf.toString(), encoding: utf8);
    return outFile.path;
  }

  /// Smart Auto Color Grading Analyzer (100% Offline via FFmpeg signalstats)
  /// Samples representative frames across the clip and measures Exposure (YAVG),
  /// Dynamic Range / Contrast (YHIGH - YLOW), Saturation (SATAVG), and White Balance (UAVG/VAVG).
  static Future<({
    double brightness,
    double contrast,
    double saturation,
    double warmth,
    double sharpen,
    String summary,
  })> analyzeAutoColorGrade(String inputPath) async {
    final res = await Process.run(ffmpegPath, [
      '-hide_banner',
      '-t',
      '18',
      '-i',
      inputPath,
      '-vf',
      'fps=0.7,scale=240:-1:flags=bilinear,signalstats,metadata=mode=print',
      '-frames:v',
      '10',
      '-f',
      'null',
      '-',
    ]).timeout(const Duration(seconds: 25));

    final output = '${res.stderr}\n${res.stdout}';

    List<double> extractMetric(String key) {
      final rx = RegExp('lavfi\\.signalstats\\.$key=([0-9.]+)');
      final vals = <double>[];
      for (final m in rx.allMatches(output)) {
        final v = double.tryParse(m.group(1)!);
        if (v != null) vals.add(v);
      }
      return vals;
    }

    double avgOr(List<double> list, double fallback) {
      if (list.isEmpty) return fallback;
      return list.reduce((a, b) => a + b) / list.length;
    }

    final yAvgList = extractMetric('YAVG');
    if (yAvgList.isEmpty) {
      throw Exception('Could not read video frames for color analysis.');
    }

    final yAvg = avgOr(yAvgList, 122.0);
    final yLow = avgOr(extractMetric('YLOW'), 35.0);
    final yHigh = avgOr(extractMetric('YHIGH'), 200.0);
    final satAvg = avgOr(extractMetric('SATAVG'), 40.0);
    final uAvg = avgOr(extractMetric('UAVG'), 128.0);
    final vAvg = avgOr(extractMetric('VAVG'), 128.0);

    // 1. Exposure / Brightness (ideal Rec.709 balanced mid-luma ~ 122)
    double brightness = 0.0;
    final yDiff = 122.0 - yAvg;
    if (yDiff.abs() > 8.0) {
      brightness = ((yDiff / 255.0) * 0.65).clamp(-0.22, 0.22);
    }

    // 2. Dynamic Range / Contrast (ideal 10th-90th percentile spread ~ 142)
    final ySpread = (yHigh - yLow).clamp(15.0, 230.0);
    double contrast = 1.0 + ((142.0 - ySpread) / 250.0);
    contrast = contrast.clamp(0.90, 1.38);
    if ((contrast - 1.0).abs() < 0.03) contrast = 1.04;

    // 3. Saturation (ideal vivid-yet-natural SATAVG ~ 44; preserve B&W if satAvg < 4)
    double saturation = 1.0;
    if (satAvg >= 4.0) {
      saturation = (1.0 + ((44.0 - satAvg) / 72.0)).clamp(0.82, 1.45);
      if ((saturation - 1.0).abs() < 0.03) saturation = 1.06;
    }

    // 4. White Balance / Warmth Correction (neutral gray: UAVG=128, VAVG=128)
    final colorCast = vAvg - uAvg; // >0 warm/reddish cast, <0 cool/blueish cast
    double warmth = 0.0;
    if (colorCast.abs() > 4.5) {
      warmth = (-colorCast / 42.0).clamp(-0.45, 0.45);
    }

    // 5. Crisp Clarity / Sharpen
    final sharpen = ySpread < 105.0 ? 0.35 : 0.22;

    // Build clear human-readable diagnosis
    final notes = <String>[];
    if (brightness > 0.025) {
      notes.add('Dark -> Bright +${(brightness * 100).round()}%');
    } else if (brightness < -0.025) {
      notes.add('Overbright -> Bright ${(brightness * 100).round()}%');
    } else {
      notes.add('Exposure Balanced');
    }

    if (contrast > 1.08) {
      notes.add('Flat -> Contrast ${contrast.toStringAsFixed(2)}x');
    } else if (contrast < 0.96) {
      notes.add('Harsh -> Contrast ${contrast.toStringAsFixed(2)}x');
    }

    if (satAvg >= 4.0) {
      if (saturation > 1.08) {
        notes.add('Dull -> Sat ${saturation.toStringAsFixed(2)}x');
      } else if (saturation < 0.94) {
        notes.add('Oversat -> Sat ${saturation.toStringAsFixed(2)}x');
      }
    }

    if (warmth > 0.05) {
      notes.add('Cool Cast -> Warm +${(warmth * 100).round()}%');
    } else if (warmth < -0.05) {
      notes.add('Warm Cast -> Cool ${(warmth * 100).round()}%');
    }

    return (
      brightness: double.parse(brightness.toStringAsFixed(2)),
      contrast: double.parse(contrast.toStringAsFixed(2)),
      saturation: double.parse(saturation.toStringAsFixed(2)),
      warmth: double.parse(warmth.toStringAsFixed(2)),
      sharpen: double.parse(sharpen.toStringAsFixed(2)),
      summary: notes.join(' • '),
    );
  }

  /// Adjust Colors / Pro Color Grading + Optional Custom .cube/.3dl LUT
  static Future<String> adjustColors(
    String inputPath, {
    double brightness = 0.0,
    double contrast = 1.0,
    double saturation = 1.0,
    double warmth = 0.0,
    double vignette = 0.0,
    double sharpen = 0.0,
    bool cinematicBars = false,
    double cinematicBarHeight = 0.10,
    double cinematicBarFocus = 0.80,
    String? lutPath,
    double lutIntensity = 1.0,
    double filmGrain = 0.0,
    double softGlow = 0.0,
    double rgbSplit = 0.0,
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    final hasLut = lutPath != null &&
        lutPath.isNotEmpty &&
        File(lutPath).existsSync();
    final out = _outPath(inputPath, hasLut ? '_lut_graded' : '_graded');

    Directory? tempLutDir;
    String? safeLut;
    try {
      if (hasLut) {
        tempLutDir = await Directory.systemTemp.createTemp('ff_lut_');
        final ext = p.extension(lutPath).toLowerCase();
        final copiedLut = p.join(
          tempLutDir.path,
          ext == '.3dl' ? 'custom.3dl' : 'custom.cube',
        );
        await File(lutPath).copy(copiedLut);
        safeLut = copiedLut.replaceAll('\\', '/').replaceAll(':', '\\:');
      }

      final preParts = <String>[
        'eq=brightness=${brightness.toStringAsFixed(3)}:contrast=${contrast.toStringAsFixed(3)}:saturation=${saturation.toStringAsFixed(3)}',
      ];
      if (warmth.abs() > 0.01) {
        final w = (warmth * 0.35).clamp(-0.4, 0.4);
        final rs = w.toStringAsFixed(3);
        final bs = (-w).toStringAsFixed(3);
        preParts.add('colorbalance=rs=$rs:bs=$bs:rm=$rs:bm=$bs');
      }

      final postParts = <String>[];
      if (sharpen > 0.01) {
        final amt = sharpen.clamp(0.0, 2.5).toStringAsFixed(2);
        postParts.add('unsharp=5:5:$amt:5:5:0.0');
      }
      if (vignette > 0.01) {
        final ang = (vignette.clamp(0.0, 1.0) * 1.15).toStringAsFixed(3);
        postParts.add('vignette=angle=$ang');
      }
      final clampedLutStrength = lutIntensity.clamp(0.05, 1.0);
      final useBlendedLut =
          hasLut && safeLut != null && clampedLutStrength < 0.98;
      final useShiftedBars = cinematicBars && cinematicBarHeight > 0.01;
      final useFilmFx = filmGrain > 0.02 || softGlow > 0.02 || rgbSplit > 0.02;

      if (!useBlendedLut && !useShiftedBars && !useFilmFx) {
        final vfParts = <String>[
          ...preParts,
          if (hasLut && safeLut != null) "lut3d=file='$safeLut'",
          ...postParts,
        ];
        await _runWithGpuFallback(
          (activeGpu) => [
            '-y',
            '-i',
            inputPath,
            '-vf',
            vfParts.join(','),
            ..._videoEncodeArgs(activeGpu, 20),
            '-c:a',
            'copy',
            out,
          ],
          totalDurationSec: dur,
          onProgress: onProgress,
        );
      } else {
        final fc = <String>[];
        String curLbl = '0:v';

        if (useBlendedLut) {
          fc.add('[$curLbl]${preParts.join(',')},split=2[lut_base][lut_src]');
          fc.add(
            "[lut_src]lut3d=file='$safeLut',format=rgba,"
            "colorchannelmixer=aa=${clampedLutStrength.toStringAsFixed(2)}[lut_ov]",
          );
          fc.add('[lut_base][lut_ov]overlay=0:0:format=auto[lut_blended]');
          curLbl = 'lut_blended';
        } else {
          final chain = <String>[
            ...preParts,
            if (hasLut && safeLut != null) "lut3d=file='$safeLut'",
          ];
          fc.add('[$curLbl]${chain.join(',')}[v_col]');
          curLbl = 'v_col';
        }

        if (postParts.isNotEmpty) {
          fc.add('[$curLbl]${postParts.join(',')}[v_post]');
          curLbl = 'v_post';
        }

        if (softGlow > 0.02) {
          final gSigma = (8.0 + softGlow.clamp(0.0, 1.0) * 14.0).toStringAsFixed(1);
          final gOp = (softGlow.clamp(0.0, 1.0) * 0.45).clamp(0.04, 0.48).toStringAsFixed(2);
          fc.add('[$curLbl]split=2[adj_gl_b][adj_gl_s]');
          fc.add('[adj_gl_s]gblur=sigma=$gSigma[adj_gl_blur]');
          fc.add('[adj_gl_b][adj_gl_blur]blend=all_mode=screen:all_opacity=$gOp[v_adj_glow]');
          curLbl = 'v_adj_glow';
        }

        if (rgbSplit > 0.02) {
          final pxShift = (rgbSplit.clamp(0.0, 1.0) * 8.0).round().clamp(1, 10);
          fc.add('[$curLbl]format=rgba,rgbashift=rh=$pxShift:bh=-$pxShift,format=yuv420p[v_adj_rgb]');
          curLbl = 'v_adj_rgb';
        }

        if (filmGrain > 0.02) {
          final grainAmt = (filmGrain.clamp(0.0, 1.0) * 22.0).round().clamp(1, 25);
          fc.add('[$curLbl]noise=alls=$grainAmt:allf=t+u[v_adj_grain]');
          curLbl = 'v_adj_grain';
        }

        if (useShiftedBars) {
          fc.addAll(buildCinematicBarsFilters(
            curLbl,
            'v_out',
            barRatio: cinematicBarHeight,
            subjectFocus: cinematicBarFocus,
            tagPrefix: 'adjcb',
          ));
          curLbl = 'v_out';
        }

        await _runWithGpuFallback(
          (activeGpu) => [
            '-y',
            '-i',
            inputPath,
            '-filter_complex',
            fc.join(';'),
            '-map',
            '[$curLbl]',
            '-map',
            '0:a?',
            ..._videoEncodeArgs(activeGpu, 20),
            '-c:a',
            'copy',
            out,
          ],
          totalDurationSec: dur,
          onProgress: onProgress,
        );
      }
      return out;
    } finally {
      try {
        if (tempLutDir != null && tempLutDir.existsSync()) {
          tempLutDir.deleteSync(recursive: true);
        }
      } catch (_) {}
    }
  }

  /// 1-Click Ken Burns / Smooth Slow Motion Zoom (Zoom In, Zoom Out, Pan Right, Pan Left)
  static Future<String> applyKenBurnsZoom(
    String inputPath, {
    String mode = 'zoom_in', // 'zoom_in', 'zoom_out', 'pan_right', 'pan_left'
    double zoomPercent = 15.0, // 5.0 .. 35.0
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    if (dur <= 0.2) {
      throw Exception('Video is too short for Ken Burns motion.');
    }
    final px = await _probeVideoPixelSize(inputPath);

    // Probe FPS cleanly so output matches source frame rate 1-to-1
    double fps = 30.0;
    try {
      final res = await Process.run(ffmpegPath, ['-i', inputPath]);
      final fm = RegExp(r'(\d+(?:\.\d+)?)\s*fps').firstMatch(res.stderr.toString());
      if (fm != null) {
        final parsed = double.tryParse(fm.group(1)!);
        if (parsed != null && parsed >= 10 && parsed <= 120) fps = parsed;
      }
    } catch (_) {}

    final totalFrames = math.max(1, (dur * fps).round());
    final amt = (zoomPercent.clamp(5.0, 40.0) / 100.0);
    final amtStr = amt.toStringAsFixed(3);
    final maxZStr = (1.0 + amt).toStringAsFixed(3);
    final pExpr = 'min(on/$totalFrames,1)';

    late String zExpr;
    late String xExpr;
    late String yExpr;

    switch (mode) {
      case 'zoom_out':
        zExpr = '$maxZStr-$amtStr*$pExpr';
        xExpr = 'iw/2-(iw/zoom/2)';
        yExpr = 'ih/2-(ih/zoom/2)';
        break;
      case 'pan_right':
        zExpr = maxZStr;
        xExpr = '(iw-iw/zoom)*$pExpr';
        yExpr = 'ih/2-(ih/zoom/2)';
        break;
      case 'pan_left':
        zExpr = maxZStr;
        xExpr = '(iw-iw/zoom)*(1-$pExpr)';
        yExpr = 'ih/2-(ih/zoom/2)';
        break;
      case 'zoom_in':
      default:
        zExpr = '1+$amtStr*$pExpr';
        xExpr = 'iw/2-(iw/zoom/2)';
        yExpr = 'ih/2-(ih/zoom/2)';
        break;
    }

    final out = _outPath(inputPath, '_kb_$mode', '.mp4');
    // 2x pre-scale before zoompan eliminates sub-pixel jitter on 1080p/4K video!
    final vf =
        "scale=iw*2:ih*2:flags=bilinear,"
        "zoompan=z='$zExpr':x='$xExpr':y='$yExpr':d=1:s=${px.width}x${px.height}:fps=${fps.toStringAsFixed(2)},"
        "setsar=1,format=yuv420p";

    await _runWithGpuFallback(
      (activeGpu) => [
        '-y',
        '-i',
        inputPath,
        '-vf',
        vf,
        ..._videoEncodeArgs(activeGpu, 20),
        '-pix_fmt',
        'yuv420p',
        '-movflags',
        '+faststart',
        '-c:a',
        'copy',
        out,
      ],
      totalDurationSec: dur,
      onProgress: onProgress,
    );
    return out;
  }

  /// 1-Click Ken Burns Motion on a Static IMAGE (PNG/JPG/WEBP -> Smooth Animated MP4 Clip!)
  /// Supports Zoom In, Zoom Out, Pan Right, Pan Left at 2x oversampling (zero jitter, zero black edges).
  static Future<String> applyKenBurnsToImage(
    String imagePath, {
    double durationSec = 5.0,
    String mode = 'zoom_in',
    double zoomPercent = 15.0,
    int width = 1920,
    int height = 1080,
    int fps = 30,
    void Function(double progress)? onProgress,
  }) async {
    final safeW = (width ~/ 2) * 2;
    final safeH = (height ~/ 2) * 2;
    final safeFps = fps.clamp(24, 60);
    final dur = durationSec.clamp(1.0, 60.0);
    final totalFrames = math.max(24, (dur * safeFps).round());
    final denom = math.max(1, totalFrames - 1);

    final amt = (zoomPercent.clamp(5.0, 40.0) / 100.0);
    final amtStr = amt.toStringAsFixed(3);
    final maxZStr = (1.0 + amt).toStringAsFixed(3);
    final pExpr = 'min(on/$denom,1)';

    late String zExpr;
    late String xExpr;
    late String yExpr;

    switch (mode) {
      case 'zoom_out':
        zExpr = '$maxZStr-$amtStr*$pExpr';
        xExpr = 'iw/2-(iw/zoom/2)';
        yExpr = 'ih/2-(ih/zoom/2)';
        break;
      case 'pan_right':
        zExpr = maxZStr;
        xExpr = '(iw-iw/zoom)*$pExpr';
        yExpr = 'ih/2-(ih/zoom/2)';
        break;
      case 'pan_left':
        zExpr = maxZStr;
        xExpr = '(iw-iw/zoom)*(1-$pExpr)';
        yExpr = 'ih/2-(ih/zoom/2)';
        break;
      case 'zoom_in':
      default:
        zExpr = '1+$amtStr*$pExpr';
        xExpr = 'iw/2-(iw/zoom/2)';
        yExpr = 'ih/2-(ih/zoom/2)';
        break;
    }

    final out = _outPath(imagePath, '_kb_${mode}_${dur.round()}s', '.mp4');
    // 2x oversampled cover-crop ensures crisp sub-pixel smoothness & fills canvas cleanly!
    final overW = safeW * 2;
    final overH = safeH * 2;
    final vf =
        "scale=$overW:$overH:force_original_aspect_ratio=increase:flags=lanczos,"
        "crop=$overW:$overH,"
        "zoompan=z='$zExpr':x='$xExpr':y='$yExpr':d=$totalFrames:s=${safeW}x${safeH}:fps=$safeFps,"
        "setsar=1,format=yuv420p";

    await _runWithGpuFallback(
      (activeGpu) => [
        '-y',
        '-i',
        imagePath,
        '-vf',
        vf,
        '-frames:v',
        '$totalFrames',
        ..._videoEncodeArgs(activeGpu, 19),
        '-pix_fmt',
        'yuv420p',
        '-movflags',
        '+faststart',
        out,
      ],
      totalDurationSec: dur,
      onProgress: onProgress,
    );
    return out;
  }

  /// 1-Click Insert Freeze Frame at exact Playhead timestamp (holds frame for holdDurationSec)
  static Future<String> insertFreezeFrame(
    String inputPath, {
    required double atSec,
    double holdDurationSec = 2.0,
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    if (dur <= 0.3) {
      throw Exception('Video is too short to insert a Freeze Frame.');
    }
    final hasAudio = await _probeHasAudio(inputPath);
    final t = atSec.clamp(0.1, math.max<double>(0.15, dur - 0.10)).toDouble();
    final hold = holdDurationSec.clamp(0.5, 10.0);
    final tStr = t.toStringAsFixed(3);
    final grabEndStr = math.min(dur, t + 0.25).toStringAsFixed(3);
    final holdStr = hold.toStringAsFixed(3);
    final out = _outPath(inputPath, '_freeze_${hold.round()}s', '.mp4');

    final fc = <String>[
      '[0:v]trim=start=0:end=$tStr,setpts=PTS-STARTPTS[v1]',
      "[0:v]trim=start=$tStr:end=$grabEndStr,select='eq(n,0)',"
          "tpad=stop_mode=clone:stop_duration=$holdStr,"
          "trim=start=0:end=$holdStr,setpts=PTS-STARTPTS[vf]",
      '[0:v]trim=start=$tStr,setpts=PTS-STARTPTS[v2]',
    ];

    if (hasAudio) {
      fc.addAll([
        '[0:a]atrim=start=0:end=$tStr,asetpts=PTS-STARTPTS[a1]',
        'anullsrc=r=44100:cl=stereo,atrim=start=0:end=$holdStr,asetpts=PTS-STARTPTS[af]',
        '[0:a]atrim=start=$tStr,asetpts=PTS-STARTPTS[a2]',
        '[v1][a1][vf][af][v2][a2]concat=n=3:v=1:a=1[outv][outa]',
      ]);
    } else {
      fc.add('[v1][vf][v2]concat=n=3:v=1:a=0[outv]');
    }

    await _runWithGpuFallback(
      (activeGpu) => [
        '-y',
        '-i',
        inputPath,
        '-filter_complex',
        fc.join(';'),
        '-map',
        '[outv]',
        if (hasAudio) ...['-map', '[outa]'],
        ..._videoEncodeArgs(activeGpu, 20),
        if (hasAudio) ...['-c:a', 'aac', '-b:a', '192k'],
        out,
      ],
      totalDurationSec: dur + hold,
      onProgress: onProgress,
    );
    return out;
  }

  /// 1-Click Synced Video + Audio Fade In / Fade Out (Black or White Flash)
  static Future<String> applyFadeInOut(
    String inputPath, {
    double fadeInSec = 1.0,
    double fadeOutSec = 1.0,
    String fadeColor = 'black',
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    if (dur <= 0.3) {
      throw Exception('Video is too short for Fade In/Out.');
    }
    final hasAudio = await _probeHasAudio(inputPath);
    final hasIn = fadeInSec > 0.05;
    final hasOut = fadeOutSec > 0.05 && dur > (fadeOutSec + 0.1);
    if (!hasIn && !hasOut) {
      throw Exception('Set Fade In or Fade Out duration above 0.0s.');
    }
    final fCol = fadeColor == 'white' ? 'white' : 'black';
    final vParts = <String>[];
    final aParts = <String>[];
    if (hasIn) {
      final dStr = fadeInSec.clamp(0.1, 6.0).toStringAsFixed(2);
      vParts.add('fade=t=in:st=0:d=$dStr:color=$fCol');
      aParts.add('afade=t=in:st=0:d=$dStr');
    }
    if (hasOut) {
      final dStr = fadeOutSec.clamp(0.1, 6.0).toStringAsFixed(2);
      final stStr = (dur - fadeOutSec).clamp(0.0, dur).toStringAsFixed(2);
      vParts.add('fade=t=out:st=$stStr:d=$dStr:color=$fCol');
      aParts.add('afade=t=out:st=$stStr:d=$dStr');
    }
    final out = _outPath(inputPath, '_faded', '.mp4');
    await _runWithGpuFallback(
      (activeGpu) => [
        '-y',
        '-i',
        inputPath,
        '-vf',
        vParts.join(','),
        if (hasAudio) ...['-af', aParts.join(',')],
        ..._videoEncodeArgs(activeGpu, 20),
        if (hasAudio) ...['-c:a', 'aac', '-b:a', '192k'],
        out,
      ],
      totalDurationSec: dur,
      onProgress: onProgress,
    );
    return out;
  }

  /// 1-Click Auto Retention Punch-In Zoom (YouTube Retention Boost!)
  /// Alternates 100% <-> (100+zoomPercent)% every [intervalSec] seconds with Head-Safe framing.
  /// Instant mode uses ultra-fast split+overlay (10x realtime, zero jitter); Smooth mode uses breathing zoom.
  static Future<String> applyRetentionPunchZoom(
    String inputPath, {
    double intervalSec = 8.0,
    double zoomPercent = 12.0,
    bool smooth = false,
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    if (dur <= 1.0) {
      throw Exception('Video is too short for Retention Punch-In Zoom.');
    }
    final px = await _probeVideoPixelSize(inputPath);
    final interval = intervalSec.clamp(2.0, 30.0);
    final zoomFactor = 1.0 + (zoomPercent.clamp(5.0, 30.0) / 100.0);
    final out = _outPath(
      inputPath,
      '_punch_${interval.round()}s_${zoomPercent.round()}pct',
      '.mp4',
    );

    if (!smooth) {
      final zoomW = (((px.width * zoomFactor).round()) ~/ 2) * 2;
      final zoomH = (((px.height * zoomFactor).round()) ~/ 2) * 2;
      final cycleStr = (interval * 2.0).toStringAsFixed(2);
      final intStr = interval.toStringAsFixed(2);
      // 0.28 vertical offset keeps subject's head/cap comfortably inside frame when punching in!
      final fc = [
        '[0:v]split=2[rp_base][rp_zsrc]',
        '[rp_zsrc]scale=$zoomW:$zoomH:flags=bilinear,'
            'crop=${px.width}:${px.height}:(iw-${px.width})/2:(ih-${px.height})*0.28,'
            'setsar=1[rp_zoomed]',
        "[rp_base][rp_zoomed]overlay=0:0:enable='gte(mod(t,$cycleStr),$intStr)'[v_rp]",
      ];
      await _runWithGpuFallback(
        (activeGpu) => [
          '-y',
          '-i',
          inputPath,
          '-filter_complex',
          fc.join(';'),
          '-map',
          '[v_rp]',
          '-map',
          '0:a?',
          ..._videoEncodeArgs(activeGpu, 20),
          '-c:a',
          'copy',
          out,
        ],
        totalDurationSec: dur,
        onProgress: onProgress,
      );
      return out;
    }

    // Smooth breathing retention zoom
    double fps = 30.0;
    try {
      final res = await Process.run(ffmpegPath, ['-i', inputPath]);
      final fm = RegExp(r'(\d+(?:\.\d+)?)\s*fps').firstMatch(res.stderr.toString());
      if (fm != null) {
        final parsed = double.tryParse(fm.group(1)!);
        if (parsed != null && parsed >= 10 && parsed <= 120) fps = parsed;
      }
    } catch (_) {}

    final cycleFrames = math.max(30, (interval * 2.0 * fps).round());
    final amtStr = (zoomFactor - 1.0).toStringAsFixed(3);
    final zExpr = '1+$amtStr*(0.5-0.5*cos(2*PI*on/$cycleFrames))';
    final vf =
        "scale=iw*2:ih*2:flags=bilinear,"
        "zoompan=z='$zExpr':x='iw/2-(iw/zoom/2)':y='(ih-ih/zoom)*0.30':d=1:s=${px.width}x${px.height}:fps=${fps.toStringAsFixed(2)},"
        "setsar=1";

    await _runWithGpuFallback(
      (activeGpu) => [
        '-y',
        '-i',
        inputPath,
        '-vf',
        vf,
        ..._videoEncodeArgs(activeGpu, 20),
        '-c:a',
        'copy',
        out,
      ],
      totalDurationSec: dur,
      onProgress: onProgress,
    );
    return out;
  }

  /// 1-Click Subject-Safe Cinematic Black Bars (Top & Bottom ONLY — ZERO Left/Right Bars!)
  static Future<String> applyCinematicBars(
    String inputPath, {
    double barRatio = 0.10,
    double subjectFocus = 0.80,
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    final out = _outPath(inputPath, '_cinematic');
    final fc = buildCinematicBarsFilters(
      '0:v',
      'v_cb',
      barRatio: barRatio,
      subjectFocus: subjectFocus,
      tagPrefix: 'cb',
    );
    await _runWithGpuFallback(
      (activeGpu) => [
        '-y',
        '-i',
        inputPath,
        '-filter_complex',
        fc.join(';'),
        '-map',
        '[v_cb]',
        '-map',
        '0:a?',
        ..._videoEncodeArgs(activeGpu, 20),
        '-c:a',
        'copy',
        out,
      ],
      totalDurationSec: dur,
      onProgress: onProgress,
    );
    return out;
  }

  /// Runs FFmpeg `silencedetect` + `volumedetect` AND fast 50ms windowed RMS
  /// energy analysis on [inputPath], returning exact millisecond timestamps for
  /// silences, volume statistics, and RMS curve samples.
  static Future<({
    List<({int startMs, int endMs, int durationMs})> silences,
    List<({int timeMs, double rmsDb})> rmsSamples,
    double meanVolumeDb,
    double maxVolumeDb,
    int durationMs,
  })> analyzeAudioSilencesAndRms(
    String inputPath, {
    double silenceNoiseDb = -34.0,
    double minSilenceDurationSec = 0.22,
    int rmsWindowMs = 50,
    void Function(double progress)? onProgress,
  }) async {
    final totalDurSec = await _probeDuration(inputPath);
    final durationMs = (totalDurSec * 1000.0).round().clamp(0, 86400000).toInt();
    if (durationMs <= 100) {
      return (
        silences: const <({int startMs, int endMs, int durationMs})>[],
        rmsSamples: const <({int timeMs, double rmsDb})>[],
        meanVolumeDb: -60.0,
        maxVolumeDb: -60.0,
        durationMs: durationMs,
      );
    }
    final hasAud = await _probeHasAudio(inputPath);
    if (!hasAud) {
      return (
        silences: const <({int startMs, int endMs, int durationMs})>[],
        rmsSamples: const <({int timeMs, double rmsDb})>[],
        meanVolumeDb: -90.0,
        maxVolumeDb: -90.0,
        durationMs: durationMs,
      );
    }

    onProgress?.call(0.10);

    // Pass 1: FFmpeg silencedetect + volumedetect (exact millisecond timestamps)
    final safeNoise = silenceNoiseDb.clamp(-70.0, -10.0).toDouble();
    final safeMinDur = minSilenceDurationSec.clamp(0.08, 10.0).toDouble();
    final detectRes = await Process.run(ffmpegPath, [
      '-hide_banner',
      '-nostats',
      '-i',
      inputPath,
      '-vn',
      '-af',
      'silencedetect=noise=${safeNoise.toStringAsFixed(1)}dB:d=${safeMinDur.toStringAsFixed(3)},volumedetect',
      '-f',
      'null',
      '-',
    ]);
    final stderrStr = detectRes.stderr.toString();

    final startRx = RegExp(r'silence_start:\s*([-0-9.]+)');
    final endRx = RegExp(r'silence_end:\s*([-0-9.]+)');
    final meanRx = RegExp(r'mean_volume:\s*([-0-9.]+)\s*dB');
    final maxRx = RegExp(r'max_volume:\s*([-0-9.]+)\s*dB');

    final silences = <({int startMs, int endMs, int durationMs})>[];
    int? pendingStartMs;
    double meanVolDb = -24.0;
    double maxVolDb = -3.0;

    for (final line in stderrStr.split('\n')) {
      final sm = startRx.firstMatch(line);
      if (sm != null) {
        final sVal = double.tryParse(sm.group(1)!) ?? 0.0;
        pendingStartMs = (sVal * 1000.0).round().clamp(0, durationMs).toInt();
      }
      final em = endRx.firstMatch(line);
      if (em != null) {
        final eVal = double.tryParse(em.group(1)!) ?? 0.0;
        final endMs = (eVal * 1000.0).round().clamp(0, durationMs).toInt();
        final startMs = (pendingStartMs ?? 0).clamp(0, endMs).toInt();
        final durMs = endMs - startMs;
        if (durMs >= 80) {
          silences.add((startMs: startMs, endMs: endMs, durationMs: durMs));
        }
        pendingStartMs = null;
      }
      final mm = meanRx.firstMatch(line);
      if (mm != null) {
        meanVolDb = double.tryParse(mm.group(1)!) ?? meanVolDb;
      }
      final xm = maxRx.firstMatch(line);
      if (xm != null) {
        maxVolDb = double.tryParse(xm.group(1)!) ?? maxVolDb;
      }
    }
    if (pendingStartMs != null && durationMs - pendingStartMs >= 80) {
      silences.add((
        startMs: pendingStartMs,
        endMs: durationMs,
        durationMs: durationMs - pendingStartMs,
      ));
    }

    onProgress?.call(0.55);

    // Pass 2: Fast windowed RMS dBFS envelope via FFmpeg 8kHz mono PCM pipe
    const int sampleRate = 8000;
    final winMs = rmsWindowMs.clamp(20, 200).toInt();
    final samplesPerWin = ((sampleRate * winMs) / 1000.0).round().clamp(80, 4000).toInt();
    final bytesPerWin = samplesPerWin * 2; // s16le = 2 bytes per sample
    final rmsSamples = <({int timeMs, double rmsDb})>[];

    try {
      final proc = await Process.start(ffmpegPath, [
        '-v',
        'error',
        '-i',
        inputPath,
        '-vn',
        '-ac',
        '1',
        '-ar',
        '$sampleRate',
        '-f',
        's16le',
        'pipe:1',
      ]);
      final errDrain = proc.stderr.drain<void>().catchError((_) {});
      final carry = BytesBuilder(copy: false);
      int windowIndex = 0;

      await for (final chunk in proc.stdout) {
        if (isCancelRequested) {
          try {
            proc.kill(ProcessSignal.sigkill);
          } catch (_) {}
          break;
        }
        carry.add(chunk);
        if (carry.length >= bytesPerWin) {
          final allBytes = carry.takeBytes();
          final bd = ByteData.sublistView(allBytes);
          int offset = 0;
          while (offset + bytesPerWin <= allBytes.length) {
            double sumSq = 0.0;
            for (int i = 0; i < samplesPerWin; i++) {
              final sample = bd.getInt16(offset + i * 2, Endian.little);
              final norm = sample / 32768.0;
              sumSq += norm * norm;
            }
            final rms = math.sqrt(sumSq / samplesPerWin);
            final db = rms > 1e-6
                ? (20.0 * math.log(rms) / math.ln10).clamp(-96.0, 0.0).toDouble()
                : -96.0;
            rmsSamples.add((timeMs: windowIndex * winMs, rmsDb: db));
            windowIndex++;
            offset += bytesPerWin;
          }
          if (offset < allBytes.length) {
            carry.add(allBytes.sublist(offset));
          }
        }
      }
      await proc.exitCode;
      await errDrain;
    } catch (_) {
      // Non-fatal: silencedetect results still usable even if PCM stream fails
    }

    onProgress?.call(1.0);
    return (
      silences: silences,
      rmsSamples: rmsSamples,
      meanVolumeDb: meanVolDb,
      maxVolumeDb: maxVolDb,
      durationMs: durationMs,
    );
  }

  /// 1-Click Auto Remove Silence (Jump-Cut) using FFmpeg silencedetect + concat
  static Future<({String outputPath, int cutsRemoved, double secondsSaved})>
      removeSilenceJumpCut(
    String inputPath, {
    double noiseDb = -35.0,
    double minSilenceSec = 0.60,
    double paddingSec = 0.08,
    void Function(double progress)? onProgress,
  }) async {
    final totalDur = await _probeDuration(inputPath);
    if (totalDur <= 0.5) {
      throw Exception('Video is too short for silence detection.');
    }
    onProgress?.call(0.12);

    final detectRes = await Process.run(ffmpegPath, [
      '-i',
      inputPath,
      '-af',
      'silencedetect=noise=${noiseDb.toStringAsFixed(0)}dB:d=${minSilenceSec.toStringAsFixed(2)}',
      '-f',
      'null',
      '-',
    ]);
    final stderrStr = detectRes.stderr.toString();

    final startRx = RegExp(r'silence_start:\s*([0-9.]+)');
    final endRx = RegExp(r'silence_end:\s*([0-9.]+)');
    final silences = <({double start, double end})>[];
    double? pendingStart;

    for (final line in stderrStr.split('\n')) {
      final sm = startRx.firstMatch(line);
      if (sm != null) {
        pendingStart = double.tryParse(sm.group(1)!);
      }
      final em = endRx.firstMatch(line);
      if (em != null) {
        final endVal = double.tryParse(em.group(1)!) ?? 0.0;
        silences.add((start: pendingStart ?? 0.0, end: endVal));
        pendingStart = null;
      }
    }
    if (pendingStart != null && pendingStart < totalDur) {
      silences.add((start: pendingStart, end: totalDur));
    }

    if (silences.isEmpty) {
      throw Exception(
        'No silent pauses found (threshold ${noiseDb.round()}dB, min ${minSilenceSec.toStringAsFixed(1)}s). Try raising threshold closer to -28dB.',
      );
    }

    // Build non-silent speech segments with tiny breath padding so words are never clipped
    final keepSpans = <({double start, double end})>[];
    double cursor = 0.0;
    for (final s in silences) {
      final speechEnd = (s.start + paddingSec).clamp(cursor, totalDur);
      if (speechEnd - cursor >= 0.12) {
        keepSpans.add((start: cursor, end: speechEnd));
      }
      cursor = (s.end - paddingSec).clamp(speechEnd, totalDur);
    }
    if (totalDur - cursor >= 0.12) {
      keepSpans.add((start: cursor, end: totalDur));
    }

    if (keepSpans.isEmpty) {
      throw Exception(
        'Entire clip was detected as silent at ${noiseDb.round()}dB. Lower threshold (e.g. -42dB).',
      );
    }

    final keptDur =
        keepSpans.fold<double>(0.0, (sum, sp) => sum + (sp.end - sp.start));
    final savedSec = (totalDur - keptDur).clamp(0.0, totalDur);
    if (savedSec < 0.15) {
      throw Exception('Clip already has almost no dead silence.');
    }

    onProgress?.call(0.28);
    final out = _outPath(inputPath, '_jumpcut', '.mp4');
    final tempDir = await Directory.systemTemp.createTemp('ff_jumpcut_');
    final filterScriptFile = File(p.join(tempDir.path, 'jumpcut_filter.txt'));

    try {
      final hasAudio = stderrStr.contains('Audio:');
      final filterBuf = StringBuffer();
      final concatInputs = StringBuffer();

      for (int i = 0; i < keepSpans.length; i++) {
        final sp = keepSpans[i];
        final sStr = sp.start.toStringAsFixed(3);
        final eStr = sp.end.toStringAsFixed(3);
        filterBuf.writeln(
          '[0:v]trim=start=$sStr:end=$eStr,setpts=PTS-STARTPTS[v$i];',
        );
        if (hasAudio) {
          filterBuf.writeln(
            '[0:a]atrim=start=$sStr:end=$eStr,asetpts=PTS-STARTPTS[a$i];',
          );
          concatInputs.write('[v$i][a$i]');
        } else {
          concatInputs.write('[v$i]');
        }
      }

      if (hasAudio) {
        filterBuf.write(
          '${concatInputs.toString()}concat=n=${keepSpans.length}:v=1:a=1[outv][outa]',
        );
      } else {
        filterBuf.write(
          '${concatInputs.toString()}concat=n=${keepSpans.length}:v=1:a=0[outv]',
        );
      }
      await filterScriptFile.writeAsString(filterBuf.toString(), encoding: utf8);

      await _runWithGpuFallback(
        (activeGpu) => [
          '-y',
          '-i',
          inputPath,
          '-/filter_complex',
          filterScriptFile.path,
          '-map',
          '[outv]',
          if (hasAudio) ...['-map', '[outa]'],
          ..._videoEncodeArgs(activeGpu, 20),
          if (hasAudio) ...['-c:a', 'aac', '-b:a', '192k'],
          out,
        ],
        totalDurationSec: keptDur,
        onProgress: (pVal) =>
            onProgress?.call((0.28 + pVal * 0.72).clamp(0.28, 1.0)),
      );

      return (
        outputPath: out,
        cutsRemoved: silences.length,
        secondsSaved: savedSec,
      );
    } finally {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// Trim Video (Lossless Stream Copy)
  static Future<String> trimVideo(
    String inputPath,
    String start,
    String end, {
    void Function(double progress)? onProgress,
  }) async {
    final out = _outPath(inputPath, '_trimmed');
    await _runWithProgress(
      ['-y', '-ss', start, '-to', end, '-i', inputPath, '-c', 'copy', out],
      onProgress: onProgress,
    );
    return out;
  }

  /// Remove Middle Section (Lossless Stream Copy using isolated temp directory)
  static Future<String> removeSection(
    String inputPath,
    String cutStart,
    String cutEnd, {
    void Function(double progress)? onProgress,
  }) async {
    final ext = p.extension(inputPath);
    final out = _outPath(inputPath, '_cut');
    final tempDir = await Directory.systemTemp.createTemp('ff_remsec_');
    final p1 = p.join(tempDir.path, 'sec1$ext');
    final p2 = p.join(tempDir.path, 'sec2$ext');

    try {
      await _runWithProgress(
          ['-y', '-i', inputPath, '-to', cutStart, '-c', 'copy', p1]);
      onProgress?.call(0.4);
      await _runWithProgress(
          ['-y', '-ss', cutEnd, '-i', inputPath, '-c', 'copy', p2]);
      onProgress?.call(0.7);

      final merged = await mergeVideos([p1, p2], avoidOverwrite: false);
      await File(merged).copy(out);
      if (await File(merged).exists()) await File(merged).delete();
      onProgress?.call(1.0);
      return out;
    } finally {
      try {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// Split Video into Equal Segments (Lossless Stream Copy)
  static Future<String> splitVideo(
    String inputPath,
    int segmentSeconds, {
    void Function(double progress)? onProgress,
  }) async {
    final dir = customOutputDir ?? p.dirname(inputPath);
    final base = p.basenameWithoutExtension(inputPath);
    final ext = p.extension(inputPath);
    final pattern = p.join(dir, '${base}_part_%03d$ext');

    await _runWithProgress(
      [
        '-y',
        '-i',
        inputPath,
        '-c',
        'copy',
        '-map',
        '0',
        '-segment_time',
        '$segmentSeconds',
        '-f',
        'segment',
        '-reset_timestamps',
        '1',
        pattern,
      ],
      onProgress: onProgress,
    );
    return p.join(dir, '${base}_part_000$ext');
  }

  /// Change Video Speed (Supports 0.25x .. 4.0x with chained atempo + silent video safety)
  static Future<String> changeSpeed(
    String inputPath,
    double speed, {
    void Function(double progress)? onProgress,
  }) async {
    final safeSpeed = speed.clamp(0.25, 4.0).toDouble();
    final dur = await _probeDuration(inputPath);
    final hasAudio = await _probeHasAudio(inputPath);
    final out = _outPath(inputPath, '_${safeSpeed}x');
    final vPts = (1.0 / safeSpeed).toStringAsFixed(4);
    final aTempoChain = buildAtempoFilterChain(safeSpeed);

    await _runWithGpuFallback(
      (activeGpu) => [
        '-y',
        '-i',
        inputPath,
        '-vf',
        'setpts=$vPts*PTS',
        if (hasAudio) ...['-af', aTempoChain],
        ..._videoEncodeArgs(activeGpu, 20),
        if (hasAudio) ...['-c:a', 'aac', '-b:a', '192k'] else '-an',
        out,
      ],
      totalDurationSec: dur / safeSpeed,
      onProgress: onProgress,
    );
    return out;
  }

  /// Fast Resize Video Resolution
  static Future<String> resizeVideo(
    String inputPath,
    int height, {
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    final out = _outPath(inputPath, '_${height}p');
    await _runWithGpuFallback(
      (activeGpu) => [
        '-y',
        '-i',
        inputPath,
        '-vf',
        'scale=-2:$height:flags=bilinear',
        ..._videoEncodeArgs(activeGpu, 20),
        '-c:a',
        'copy',
        out,
      ],
      totalDurationSec: dur,
      onProgress: onProgress,
    );
    return out;
  }

  /// Rotate / Flip Video
  static Future<String> rotateFlipVideo(
    String inputPath,
    String mode, {
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    final out = _outPath(inputPath, '_$mode');
    String vf;
    switch (mode) {
      case '90_cw':
        vf = 'transpose=1';
        break;
      case '90_ccw':
        vf = 'transpose=2';
        break;
      case '180':
        vf = 'transpose=1,transpose=1';
        break;
      case 'hflip':
        vf = 'hflip';
        break;
      default:
        vf = 'vflip';
        break;
    }
    await _runWithGpuFallback(
      (activeGpu) => [
        '-y',
        '-i',
        inputPath,
        '-vf',
        vf,
        ..._videoEncodeArgs(activeGpu, 20),
        '-c:a',
        'copy',
        out,
      ],
      totalDurationSec: dur,
      onProgress: onProgress,
    );
    return out;
  }

  static bool? _hasVidstabSupport;

  static Future<bool> hasVidstabFilter() async {
    if (_hasVidstabSupport != null) return _hasVidstabSupport!;
    try {
      final res = await Process.run(ffmpegPath, ['-hide_banner', '-filters']);
      final txt = '${res.stdout}\n${res.stderr}';
      _hasVidstabSupport =
          txt.contains('vidstabdetect') && txt.contains('vidstabtransform');
    } catch (_) {
      _hasVidstabSupport = false;
    }
    return _hasVidstabSupport!;
  }

  /// Stabilizes Shaky Handheld Video using Pro 2-Pass libvidstab (with automatic built-in FFmpeg deshake fallback!).
  /// strength: 'light' | 'medium' | 'strong' | 'tripod'
  /// borderMode: 'zoom' (Auto Zoom - Clean Edges) | 'keep' (Keep Full Frame)
  static Future<String> stabilizeVideo(
    String inputPath, {
    String strength = 'medium',
    String borderMode = 'zoom',
    void Function(double progress)? onProgress,
    void Function(String status)? onStatus,
  }) async {
    resetCancelFlag();
    final dur = await _probeDuration(inputPath);
    final out = _outPath(inputPath, '_stabilized_$strength');
    final useVidstab = await hasVidstabFilter();

    if (useVidstab) {
      final tempDir = await Directory.systemTemp.createTemp('ff_vidstab_');
      try {
        final trfPath = p.join(tempDir.path, 'transforms.trf');
        final safeTrf = trfPath.replaceAll('\\', '/').replaceAll(':', '\\:');

        final int shakiness;
        final int accuracy;
        final int smoothing;
        final int zoomPct;
        final bool isTripod;
        switch (strength) {
          case 'light':
            shakiness = 4;
            accuracy = 10;
            smoothing = 10;
            zoomPct = 2;
            isTripod = false;
            break;
          case 'strong':
            shakiness = 8;
            accuracy = 15;
            smoothing = 32;
            zoomPct = 6;
            isTripod = false;
            break;
          case 'tripod':
            shakiness = 9;
            accuracy = 15;
            smoothing = 45;
            zoomPct = 5;
            isTripod = true;
            break;
          case 'medium':
          default:
            shakiness = 6;
            accuracy = 12;
            smoothing = 20;
            zoomPct = 4;
            isTripod = false;
            break;
        }

        // Pass 1: Analyze camera shake vectors
        onStatus?.call('Stabilizing (Pass 1/2): Analyzing camera shake...');
        await _runWithProgress(
          [
            '-y',
            '-i',
            inputPath,
            '-vf',
            "vidstabdetect=shakiness=$shakiness:accuracy=$accuracy:result='$safeTrf'",
            '-f',
            'null',
            '-',
          ],
          totalDurationSec: dur,
          onProgress: (v) => onProgress?.call((v * 0.42).clamp(0.01, 0.42)),
        );
        if (_cancelRequested) throw Exception('Cancelled');

        if (File(trfPath).existsSync()) {
          // Pass 2: Smooth motion + crisp subtle unsharp restoration
          onStatus?.call('Stabilizing (Pass 2/2): Smoothing & rendering video...');
          final borderOpts = borderMode == 'keep'
              ? 'optzoom=0:zoom=0:crop=keep'
              : 'optzoom=1:zoom=$zoomPct:crop=black';
          final tripodOpt = isTripod ? ':tripod=1' : '';
          final vf =
              "vidstabtransform=input='$safeTrf':smoothing=$smoothing:interpol=bicubic:$borderOpts$tripodOpt,"
              'unsharp=5:5:0.45:3:3:0.2';

          await _runWithGpuFallback(
            (activeGpu) => [
              '-y',
              '-i',
              inputPath,
              '-vf',
              vf,
              ..._videoEncodeArgs(activeGpu, 19),
              '-c:a',
              'copy',
              out,
            ],
            totalDurationSec: dur,
            onProgress: (v) =>
                onProgress?.call((0.42 + v * 0.58).clamp(0.42, 1.0)),
          );
          return out;
        }
      } catch (e) {
        if (_cancelRequested) rethrow;
        // Fall through cleanly to universal built-in FFmpeg deshake filter!
      } finally {
        try {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        } catch (_) {}
      }
    }

    // Universal Built-In FFmpeg Deshake Fallback (works on 100% of Windows FFmpeg builds!)
    onStatus?.call('Stabilizing shaky video (Deshake engine)...');
    final int radius;
    final double zoomFactor;
    switch (strength) {
      case 'light':
        radius = 16;
        zoomFactor = 1.04;
        break;
      case 'strong':
        radius = 48;
        zoomFactor = 1.08;
        break;
      case 'tripod':
        radius = 64;
        zoomFactor = 1.10;
        break;
      case 'medium':
      default:
        radius = 32;
        zoomFactor = 1.06;
        break;
    }

    final vfParts = <String>[
      'deshake=x=-1:y=-1:w=-1:h=-1:rx=$radius:ry=$radius:edge=mirror:blocksize=8:contrast=125:search=exhaustive',
    ];
    if (borderMode != 'keep') {
      final invZ = (1.0 / zoomFactor).toStringAsFixed(4);
      final zStr = zoomFactor.toStringAsFixed(4);
      vfParts.add(
        'crop=trunc(iw*$invZ/2)*2:trunc(ih*$invZ/2)*2:(iw-ow)/2:(ih-oh)/2,'
        'scale=trunc(iw*$zStr/2)*2:trunc(ih*$zStr/2)*2:flags=lanczos',
      );
    }
    vfParts.add('unsharp=5:5:0.35:3:3:0.15');

    await _runWithGpuFallback(
      (activeGpu) => [
        '-y',
        '-i',
        inputPath,
        '-vf',
        vfParts.join(','),
        ..._videoEncodeArgs(activeGpu, 19),
        '-c:a',
        'copy',
        out,
      ],
      totalDurationSec: dur,
      onProgress: onProgress,
    );
    return out;
  }

  /// Remove Audio (Lossless)
  static Future<String> removeAudio(
    String inputPath, {
    void Function(double progress)? onProgress,
  }) async {
    final out = _outPath(inputPath, '_noaudio');
    await _runWithProgress(
      ['-y', '-i', inputPath, '-c:v', 'copy', '-an', out],
      onProgress: onProgress,
    );
    return out;
  }

  /// Extract Audio
  static Future<String> extractAudio(
    String inputPath, {
    String format = 'mp3',
    void Function(double progress)? onProgress,
  }) async {
    final out = _outPath(inputPath, '_audio', '.$format');
    await _runWithProgress(
      ['-y', '-i', inputPath, '-vn', out],
      onProgress: onProgress,
    );
    return out;
  }

  /// Replace Audio (Lossless Video Stream Copy)
  static Future<String> replaceAudio(
    String inputPath,
    String audioPath, {
    void Function(double progress)? onProgress,
  }) async {
    final out = _outPath(inputPath, '_newaudio');
    await _runWithProgress(
      [
        '-y',
        '-i',
        inputPath,
        '-i',
        audioPath,
        '-c:v',
        'copy',
        '-map',
        '0:v:0',
        '-map',
        '1:a:0',
        '-shortest',
        out,
      ],
      onProgress: onProgress,
    );
    return out;
  }

  /// Adjust Volume (Lossless Video Stream Copy)
  static Future<String> adjustVolume(
    String inputPath,
    double volume, {
    void Function(double progress)? onProgress,
  }) async {
    final out = _outPath(inputPath, '_vol');
    await _runWithProgress(
      [
        '-y',
        '-i',
        inputPath,
        '-c:v',
        'copy',
        '-af',
        'volume=$volume',
        out,
      ],
      onProgress: onProgress,
    );
    return out;
  }

  /// Smart Compress
  static Future<String> compressVideo(
    String inputPath, {
    int crf = 28,
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    final out = _outPath(inputPath, '_compressed', '.mp4');
    await _runWithGpuFallback(
      (activeGpu) => [
        '-y',
        '-i',
        inputPath,
        ..._videoEncodeArgs(activeGpu, crf),
        '-c:a',
        'aac',
        '-b:a',
        '128k',
        out,
      ],
      totalDurationSec: dur,
      onProgress: onProgress,
    );
    return out;
  }

  /// Convert Format
  static Future<String> convertFormat(
    String inputPath,
    String format, {
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    final out = _outPath(inputPath, '_converted', '.$format');
    await _runWithProgress(
      ['-y', '-i', inputPath, out],
      totalDurationSec: dur,
      onProgress: onProgress,
    );
    return out;
  }

  /// Video to GIF
  static Future<String> videoToGif(
    String inputPath, {
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    final out = _outPath(inputPath, '', '.gif');
    await _runWithProgress(
      [
        '-y',
        '-i',
        inputPath,
        '-vf',
        'fps=15,scale=480:-1:flags=lanczos',
        out,
      ],
      totalDurationSec: dur,
      onProgress: onProgress,
    );
    return out;
  }

  /// Image Watermark
  static Future<String> addWatermark(
    String inputPath,
    String logoPath, {
    String position = 'bottom_right',
    int logoWidth = 150,
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    final out = _outPath(inputPath, '_logo');
    final xy = TimelineLayer.presetToXY(position);

    await _runWithGpuFallback(
      (activeGpu) => [
        '-y',
        '-i',
        inputPath,
        '-i',
        logoPath,
        '-filter_complex',
        "[1:v]scale=$logoWidth:-1:flags=bilinear[lg];[0:v][lg]overlay=x='(W-w)*${xy.$1}':y='(H-h)*${xy.$2}'",
        ..._videoEncodeArgs(activeGpu, 20),
        '-c:a',
        'copy',
        out,
      ],
      totalDurationSec: dur,
      onProgress: onProgress,
    );
    return out;
  }

  /// Text Watermark
  static Future<String> addTextWatermark(
    String inputPath,
    String text, {
    String fontPath = r'C:\Windows\Fonts\arial.ttf',
    int fontSize = 36,
    String fontColor = 'white',
    double opacity = 0.6,
    String position = 'bottom_right',
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    final out = _outPath(inputPath, '_wm');
    final safeFont = fontPath.replaceAll('\\', '/').replaceAll(':', '\\:');
    final safeText = text
        .replaceAll('\\', '\\\\')
        .replaceAll("'", "\\'")
        .replaceAll(':', '\\:');
    final colorHex = _toFfmpegColor(fontColor);
    final xy = TimelineLayer.presetToXY(position);

    await _runWithGpuFallback(
      (activeGpu) => [
        '-y',
        '-i',
        inputPath,
        '-vf',
        "drawtext=fontfile='$safeFont':text='$safeText':"
            "fontcolor=$colorHex@$opacity:fontsize=$fontSize:"
            "x='(w-text_w)*${xy.$1}':y='(h-text_h)*${xy.$2}'",
        ..._videoEncodeArgs(activeGpu, 20),
        '-c:a',
        'copy',
        out,
      ],
      totalDurationSec: dur,
      onProgress: onProgress,
    );
    return out;
  }

  /// Extract Subtitles
  static Future<String> extractSubtitles(
    String inputPath, {
    void Function(double progress)? onProgress,
  }) async {
    final out = _outPath(inputPath, '_subs', '.srt');
    await _runWithProgress(
      ['-y', '-i', inputPath, '-map', '0:s:0', out],
      onProgress: onProgress,
    );
    return out;
  }

  /// Burn Subtitles from .SRT File (Supports Custom Font/Nastaleeq, Stroke & Opacity)
  static Future<String> burnSubtitles(
    String inputPath,
    String srtPath, {
    bool styledPopUp = true,
    String primaryColor = '&H0000FFFF',
    int fontSize = 24,
    String? customFontPath,
    double bgOpacity = 0.65,
    bool hasStroke = true,
    String strokeColorHex = '#000000',
    double strokeWidth = 2.0,
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    final out = _outPath(inputPath, '_subtitled');

    final tempDir = await Directory.systemTemp.createTemp('ff_burn_');
    final tempSrt = File(p.join(tempDir.path, 'subs.srt'));
    await File(srtPath).copy(tempSrt.path);

    try {
      final safeSrt = tempSrt.path.replaceAll('\\', '/').replaceAll(':', '\\:');

      String fontName = 'Arial';
      String fontsDirParam = '';
      if (customFontPath != null &&
          customFontPath.isNotEmpty &&
          File(customFontPath).existsSync()) {
        fontName = extractFontFamilyName(customFontPath);
        final fDir = p
            .dirname(customFontPath)
            .replaceAll('\\', '/')
            .replaceAll(':', '\\:');
        fontsDirParam = ":fontsdir='$fDir'";
      }

      final primaryAss = primaryColor.startsWith('&H')
          ? primaryColor
          : ColorUtils.toAssColor(ColorUtils.parseColor(primaryColor));
      final strokeAss =
          ColorUtils.toAssColor(ColorUtils.parseColor(strokeColorHex));

      final clampedOpacity = bgOpacity.clamp(0.0, 1.0);
      final alphaHex = ((1.0 - clampedOpacity) * 255)
          .round()
          .toRadixString(16)
          .padLeft(2, '0')
          .toUpperCase();

      final useBox = styledPopUp && clampedOpacity > 0.05;
      final styleParts = <String>[
        'FontName=$fontName',
        'FontSize=$fontSize',
        'Bold=1',
        'PrimaryColour=$primaryAss',
        if (useBox) ...[
          'OutlineColour=&H${alphaHex}000000',
          'BackColour=&H${alphaHex}000000',
          'BorderStyle=3',
          'Outline=1',
          'Shadow=0',
        ] else ...[
          'OutlineColour=$strokeAss',
          'BorderStyle=1',
          'Outline=${hasStroke ? strokeWidth.toStringAsFixed(1) : "0"}',
          'Shadow=1',
        ],
        'MarginV=32',
      ];

      final vf =
          "subtitles='$safeSrt'$fontsDirParam:force_style='${styleParts.join(',')}'";

      await _runWithGpuFallback(
        (activeGpu) => [
          '-y',
          '-i',
          inputPath,
          '-vf',
          vf,
          ..._videoEncodeArgs(activeGpu, 20),
          '-c:a',
          'copy',
          out,
        ],
        totalDurationSec: dur,
        onProgress: onProgress,
      );
      return out;
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }



  // Real FFmpeg Audio Waveform Cache (path -> normalized 0.0..1.0 peaks)
  static final Map<String, List<double>> _waveformCache = {};
  static final Map<String, Future<List<double>>> _waveformInFlight = {};
  static final Map<String, List<double>> _peakEnvelopeCache = {};
  static final Map<String, Future<List<double>>> _peakEnvelopeInFlight = {};

  /// Synchronous lookup for cached real audio waveform peaks
  static List<double>? getCachedWaveformPeaks(String mediaPath) =>
      _waveformCache[mediaPath];

  /// Extracts unnormalized peak amplitudes per time bin for an accurate dBFS meter.
  static Future<List<double>> extractAudioPeakEnvelope(
    String mediaPath, {
    int barCount = 360,
  }) async {
    final cached = _peakEnvelopeCache[mediaPath];
    if (cached != null) return cached;
    final inFlight = _peakEnvelopeInFlight[mediaPath];
    if (inFlight != null) return inFlight;

    final future = () async {
      try {
        if (mediaPath.isEmpty ||
            isImageFile(mediaPath) ||
            !File(mediaPath).existsSync()) {
          _peakEnvelopeCache[mediaPath] = const <double>[];
          return const <double>[];
        }
        final pcm = await _extractMonoPcmSamples(
          mediaPath,
          sampleRate: 2000,
          maxSec: 600.0,
        );
        if (pcm.length < 40) {
          _peakEnvelopeCache[mediaPath] = const <double>[];
          return const <double>[];
        }
        final count = barCount.clamp(60, 720).toInt();
        final result = List<double>.filled(count, 0.0);
        final samplesPerBin = pcm.length / count;
        for (int bin = 0; bin < count; bin++) {
          final start =
              (bin * samplesPerBin).floor().clamp(0, pcm.length - 1).toInt();
          final end = ((bin + 1) * samplesPerBin)
              .ceil()
              .clamp(start + 1, pcm.length)
              .toInt();
          var peak = 0.0;
          for (int i = start; i < end; i++) {
            peak = math.max(peak, pcm[i].abs());
          }
          result[bin] = peak;
        }
        _peakEnvelopeCache[mediaPath] = result;
        return result;
      } catch (error) {
        debugPrint('Audio peak envelope extraction failed for "$mediaPath": $error');
        _peakEnvelopeCache[mediaPath] = const <double>[];
        return const <double>[];
      } finally {
        _peakEnvelopeInFlight.remove(mediaPath);
      }
    }();
    _peakEnvelopeInFlight[mediaPath] = future;
    return future;
  }

  /// Extracts real audio waveform peaks asynchronously via FFmpeg (cached in memory per file).
  static Future<List<double>> extractAudioWaveformPeaks(
    String mediaPath, {
    int barCount = 360,
  }) async {
    final cached = _waveformCache[mediaPath];
    if (cached != null) return cached;

    final inflight = _waveformInFlight[mediaPath];
    if (inflight != null) return inflight;

    final future = () async {
      try {
        if (mediaPath.isEmpty ||
            isImageFile(mediaPath) ||
            !File(mediaPath).existsSync()) {
          _waveformCache[mediaPath] = const <double>[];
          return const <double>[];
        }
        final pcm = await _extractMonoPcmSamples(
          mediaPath,
          sampleRate: 2000,
          maxSec: 600.0,
        );
        if (pcm.length < 40) {
          _waveformCache[mediaPath] = const <double>[];
          return const <double>[];
        }

        final targetBars = barCount.clamp(60, 720);
        final peaks = List<double>.filled(targetBars, 0.0);
        final samplesPerBar = pcm.length / targetBars;
        double maxPeak = 0.001;

        for (int b = 0; b < targetBars; b++) {
          final start = (b * samplesPerBar).floor().clamp(0, pcm.length - 1);
          final end =
              ((b + 1) * samplesPerBar).ceil().clamp(start + 1, pcm.length);
          double peak = 0.0;
          for (int i = start; i < end; i++) {
            final v = pcm[i].abs();
            if (v > peak) peak = v;
          }
          peaks[b] = peak;
          if (peak > maxPeak) maxPeak = peak;
        }

        for (int b = 0; b < targetBars; b++) {
          final norm = (peaks[b] / maxPeak).clamp(0.0, 1.0);
          peaks[b] = (norm * 0.55 + math.sqrt(norm) * 0.45).clamp(0.04, 1.0);
        }

        _waveformCache[mediaPath] = peaks;
        return peaks;
      } catch (_) {
        _waveformCache[mediaPath] = const <double>[];
        return const <double>[];
      } finally {
        _waveformInFlight.remove(mediaPath);
      }
    }();

    _waveformInFlight[mediaPath] = future;
    return future;
  }

  /// Extracts mono 16-bit signed PCM samples at [sampleRate] Hz (capped at [maxSec]) via FFmpeg.
  static Future<Float64List> _extractMonoPcmSamples(
    String mediaPath, {
    int sampleRate = 2000,
    double maxSec = 300.0,
  }) async {
    final res = await Process.run(
      ffmpegPath,
      [
        '-v',
        'error',
        '-i',
        mediaPath,
        '-vn',
        '-t',
        maxSec.toStringAsFixed(1),
        '-ac',
        '1',
        '-ar',
        '$sampleRate',
        '-f',
        's16le',
        'pipe:1',
      ],
      stdoutEncoding: null,
    ).timeout(const Duration(seconds: 30));

    if (res.exitCode != 0 || res.stdout is! List<int>) {
      return Float64List(0);
    }
    final rawBytes = res.stdout is Uint8List
        ? res.stdout as Uint8List
        : Uint8List.fromList(res.stdout as List<int>);
    final sampleCount = rawBytes.length ~/ 2;
    if (sampleCount < 20) return Float64List(0);

    final bd = ByteData.sublistView(rawBytes);
    final out = Float64List(sampleCount);
    for (int i = 0; i < sampleCount; i++) {
      out[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return out;
  }

  static Float64List _computeZeroMeanRmsEnvelope(Float64List samples, int win) {
    final n = samples.length ~/ win;
    if (n <= 0) return Float64List(0);
    final out = Float64List(n);
    double sum = 0.0;
    for (int i = 0; i < n; i++) {
      double acc = 0.0;
      final base = i * win;
      for (int j = 0; j < win; j++) {
        final v = samples[base + j];
        acc += v * v;
      }
      final rms = math.sqrt(acc / win);
      out[i] = rms;
      sum += rms;
    }
    final mean = sum / n;
    for (int i = 0; i < n; i++) {
      out[i] -= mean;
    }
    return out;
  }

  static double _normalizedCorrAtLag(Float64List a, Float64List b, int lag) {
    final startA = lag > 0 ? lag : 0;
    final endA = math.min(a.length, b.length + lag);
    final overlap = endA - startA;
    if (overlap < 5) return -1.0;

    double dot = 0.0;
    double na = 0.0;
    double nb = 0.0;
    for (int i = startA; i < endA; i++) {
      final va = a[i];
      final vb = b[i - lag];
      dot += va * vb;
      na += va * va;
      nb += vb * vb;
    }
    final denom = math.sqrt(na * nb);
    return denom > 1e-9 ? (dot / denom) : 0.0;
  }

  /// Premiere Pro-Style Audio Waveform Auto-Synchronization (100% Offline, 2ms precision!)
  /// Compares [referenceMediaPath] (e.g. V1 Video) against [targetMediaPath] (e.g. A1/A2 Audio)
  /// using a fast 3-stage coarse-to-fine normalized RMS cross-correlation pyramid (10Hz -> 50Hz -> 500Hz).
  /// Returns `offsetSec` such that `ref[t]` matches `target[t - offsetSec]`, meaning on the timeline:
  /// `target.startSec = ref.startSec - ref.trimStartSec + offsetSec`.
  static Future<({
    double offsetSec,
    double confidence,
    bool hasReferenceAudio,
    bool hasTargetAudio,
  })> findAudioSyncOffsetSec(
    String referenceMediaPath,
    String targetMediaPath, {
    double maxAnalyzeSec = 300.0,
    void Function(double progress)? onProgress,
  }) async {
    if (isImageFile(referenceMediaPath)) {
      return (
        offsetSec: 0.0,
        confidence: 0.0,
        hasReferenceAudio: false,
        hasTargetAudio: await _probeHasAudio(targetMediaPath),
      );
    }
    onProgress?.call(0.10);
    final hasRef = await _probeHasAudio(referenceMediaPath);
    final hasTgt = await _probeHasAudio(targetMediaPath);
    if (!hasRef || !hasTgt) {
      return (
        offsetSec: 0.0,
        confidence: 0.0,
        hasReferenceAudio: hasRef,
        hasTargetAudio: hasTgt,
      );
    }

    const int sr = 2000;
    onProgress?.call(0.25);
    final refPcm = await _extractMonoPcmSamples(
      referenceMediaPath,
      sampleRate: sr,
      maxSec: maxAnalyzeSec,
    );
    onProgress?.call(0.50);
    final tgtPcm = await _extractMonoPcmSamples(
      targetMediaPath,
      sampleRate: sr,
      maxSec: maxAnalyzeSec,
    );

    if (refPcm.length < 400 || tgtPcm.length < 400) {
      return (
        offsetSec: 0.0,
        confidence: 0.0,
        hasReferenceAudio: refPcm.length >= 400,
        hasTargetAudio: tgtPcm.length >= 400,
      );
    }

    // Stage 1: 10 Hz RMS envelope (100ms per bin) — full-timeline coarse search
    onProgress?.call(0.65);
    final e1Ref = _computeZeroMeanRmsEnvelope(refPcm, 200);
    final e1Tgt = _computeZeroMeanRmsEnvelope(tgtPcm, 200);
    final minOv1 = math.max(5, (math.min(e1Ref.length, e1Tgt.length) * 0.15).round());
    final minLag1 = -(e1Tgt.length - minOv1);
    final maxLag1 = e1Ref.length - minOv1;

    final topCandidates = <({double score, int lag})>[];
    for (int lag = minLag1; lag <= maxLag1; lag++) {
      final score = _normalizedCorrAtLag(e1Ref, e1Tgt, lag);
      if (topCandidates.length < 6 || score > topCandidates.last.score) {
        topCandidates.add((score: score, lag: lag));
        topCandidates.sort((a, b) => b.score.compareTo(a.score));
        if (topCandidates.length > 6) topCandidates.removeLast();
      }
    }

    if (topCandidates.isEmpty) {
      return (
        offsetSec: 0.0,
        confidence: 0.0,
        hasReferenceAudio: true,
        hasTargetAudio: true,
      );
    }

    // Stage 2: 50 Hz RMS envelope (20ms per bin) — refine around top 6 coarse peaks
    onProgress?.call(0.82);
    final e2Ref = _computeZeroMeanRmsEnvelope(refPcm, 40);
    final e2Tgt = _computeZeroMeanRmsEnvelope(tgtPcm, 40);
    double bestScore2 = -2.0;
    int bestLag2 = 0;
    for (final cand in topCandidates) {
      final center = cand.lag * 5;
      for (int lag = center - 15; lag <= center + 15; lag++) {
        final s = _normalizedCorrAtLag(e2Ref, e2Tgt, lag);
        if (s > bestScore2) {
          bestScore2 = s;
          bestLag2 = lag;
        }
      }
    }

    // Stage 3: 500 Hz RMS envelope (2ms per bin — better than 1/15th of a 30fps video frame!)
    onProgress?.call(0.94);
    final e3Ref = _computeZeroMeanRmsEnvelope(refPcm, 4);
    final e3Tgt = _computeZeroMeanRmsEnvelope(tgtPcm, 4);
    double bestScore3 = -2.0;
    int bestLag3 = bestLag2 * 10;
    final center3 = bestLag2 * 10;
    for (int lag = center3 - 25; lag <= center3 + 25; lag++) {
      final s = _normalizedCorrAtLag(e3Ref, e3Tgt, lag);
      if (s > bestScore3) {
        bestScore3 = s;
        bestLag3 = lag;
      }
    }

    onProgress?.call(1.0);
    final offsetSec = bestLag3 * (4.0 / sr);
    final confidence = math.max(bestScore2, bestScore3).clamp(0.0, 1.0).toDouble();
    return (
      offsetSec: offsetSec,
      confidence: confidence,
      hasReferenceAudio: true,
      hasTargetAudio: true,
    );
  }


  /// Samples corner pixels of an imported video via a tiny 16x16 raw RGB frame
  /// to auto-detect the EXACT chroma green shade (e.g. #00FF00, #00B140, #04F404, studio green).
  static Future<String> _detectCornerGreenScreenHex(String inputPath) async {
    try {
      final dur = await _probeDuration(inputPath);
      final probeSec = dur > 1.2 ? 0.5 : 0.0;
      final res = await Process.run(
        ffmpegPath,
        [
          '-v',
          'error',
          if (probeSec > 0) ...['-ss', probeSec.toStringAsFixed(2)],
          '-i',
          inputPath,
          '-frames:v',
          '1',
          '-vf',
          'scale=16:16:flags=bilinear,format=rgb24',
          '-f',
          'rawvideo',
          'pipe:1',
        ],
        stdoutEncoding: null,
      ).timeout(const Duration(seconds: 8));

      if (res.exitCode != 0 || res.stdout is! List<int>) return '0x00FF00';
      final bytes = res.stdout as List<int>;
      if (bytes.length < 16 * 16 * 3) return '0x00FF00';

      // Sample 4 corner pixels (slightly inset from very border to dodge compression edges)
      const sampleCoords = <(int, int)>[(1, 1), (14, 1), (1, 14), (14, 14)];
      int sumR = 0, sumG = 0, sumB = 0, greenHits = 0;

      for (final (x, y) in sampleCoords) {
        final off = (y * 16 + x) * 3;
        final r = bytes[off];
        final g = bytes[off + 1];
        final b = bytes[off + 2];
        // Clear green screen pixel: green dominates both red & blue strongly
        if (g >= 80 && g > r + 30 && g > b + 30) {
          sumR += r;
          sumG += g;
          sumB += b;
          greenHits++;
        }
      }

      if (greenHits >= 2) {
        final avgR = (sumR ~/ greenHits).clamp(0, 255);
        final avgG = (sumG ~/ greenHits).clamp(0, 255);
        final avgB = (sumB ~/ greenHits).clamp(0, 255);
        String h2(int v) => v.toRadixString(16).padLeft(2, '0').toUpperCase();
        return '0x${h2(avgR)}${h2(avgG)}${h2(avgB)}';
      }
    } catch (_) {}
    return '0x00FF00';
  }

  /// 1-Click Remove Green Screen for ANY externally imported green screen video!
  /// Auto-detects the exact green shade, applies exact RGB FFmpeg colorkey + despill,
  /// preserves audio (if present), and exports a 100% transparent RGBA `.mov` overlay!
  static Future<({String outputPath, String detectedHex})>
      removeVideoGreenScreen(
    String inputPath, {
    String? keyColorHex,
    double similarity = 0.30,
    double blend = 0.08,
    bool despill = true,
    void Function(double progress)? onProgress,
  }) async {
    final dur = await _probeDuration(inputPath);
    final hasAudio = await _probeHasAudio(inputPath);
    final hex = (keyColorHex != null && keyColorHex.isNotEmpty)
        ? keyColorHex
        : await _detectCornerGreenScreenHex(inputPath);
    final out = _outPath(inputPath, '_transparent', '.webm');
    final simStr = similarity.clamp(0.08, 0.70).toStringAsFixed(2);
    final blendStr = blend.clamp(0.0, 0.40).toStringAsFixed(2);

    final vfPrimary = despill
        ? 'format=rgba,colorkey=$hex:$simStr:$blendStr,despill=type=green:mix=0.45:expand=0,format=yuva420p'
        : 'format=rgba,colorkey=$hex:$simStr:$blendStr,format=yuva420p';

    try {
      await _runWithProgress(
        [
          '-y',
          '-i',
          inputPath,
          '-vf',
          vfPrimary,
          '-c:v',
          'libvpx-vp9',
          '-pix_fmt',
          'yuva420p',
          '-auto-alt-ref',
          '0',
          '-b:v',
          '0',
          '-crf',
          '24',
          '-deadline',
          'realtime',
          '-cpu-used',
          '4',
          '-row-mt',
          '1',
          if (hasAudio) ...['-c:a', 'libopus', '-b:a', '128k'] else '-an',
          out,
        ],
        totalDurationSec: dur > 0.1 ? dur : null,
        onProgress: onProgress,
      );
    } catch (_) {
      // Compatibility fallback without despill
      await _runWithProgress(
        [
          '-y',
          '-i',
          inputPath,
          '-vf',
          'format=rgba,colorkey=$hex:$simStr:$blendStr,format=yuva420p',
          '-c:v',
          'libvpx-vp9',
          '-pix_fmt',
          'yuva420p',
          '-auto-alt-ref',
          '0',
          '-b:v',
          '0',
          '-crf',
          '24',
          '-deadline',
          'realtime',
          '-cpu-used',
          '5',
          if (hasAudio) ...['-c:a', 'libopus', '-b:a', '128k'] else '-an',
          out,
        ],
        totalDurationSec: dur > 0.1 ? dur : null,
        onProgress: onProgress,
      );
    }

    if (!File(out).existsSync() || File(out).lengthSync() < 1024) {
      throw Exception('Failed to generate transparent overlay video.');
    }

    return (outputPath: out, detectedHex: hex);
  }

  /// 1-Click Offline Smart Auto-Reframe (9:16 Reels/Shorts or 1:1 Square):
  /// Samples frames across the clip to compute edge/saliency center-of-mass so the
  /// main speaker/subject stays framed cleanly instead of blindly center-cropping!
  static Future<({String outputPath, double focusX, double focusY})>
      autoReframeVideo(
    String inputPath, {
    String targetRatio = '9:16',
    int targetHeight = 1080,
    void Function(double progress)? onProgress,
  }) async {
    resetCancelFlag();
    final dur = await _probeDuration(inputPath);
    final srcPx = await _probeVideoPixelSize(inputPath);
    final canvas = resolveTargetCanvas(targetHeight, targetRatio) ??
        (width: 1080, height: 1920);

    onProgress?.call(0.08);
    // Analyze 5 representative frames at 64x36 RGB to find horizontal/vertical subject energy center
    double focusX = 0.50;
    double focusY = 0.42;
    try {
      const sw = 64;
      const sh = 36;
      final sampleTimes = dur > 1.0
          ? [dur * 0.12, dur * 0.30, dur * 0.50, dur * 0.70, dur * 0.88]
          : [0.0];
      double sumX = 0.0;
      double sumY = 0.0;
      double totalWeight = 0.0;

      for (final ts in sampleTimes) {
        if (_cancelRequested) throw Exception('Cancelled');
        final res = await Process.run(
          ffmpegPath,
          [
            '-v',
            'error',
            '-ss',
            ts.toStringAsFixed(2),
            '-i',
            inputPath,
            '-frames:v',
            '1',
            '-vf',
            'scale=${sw}x$sh:flags=bilinear,format=rgb24',
            '-f',
            'rawvideo',
            'pipe:1',
          ],
          stdoutEncoding: null,
        ).timeout(const Duration(seconds: 6));

        if (res.exitCode != 0 || res.stdout is! List<int>) continue;
        final bytes = res.stdout as List<int>;
        if (bytes.length < sw * sh * 3) continue;

        double lumaAt(int x, int y) {
          final off = (y * sw + x) * 3;
          return 0.299 * bytes[off] +
              0.587 * bytes[off + 1] +
              0.114 * bytes[off + 2];
        }

        for (int y = 2; y < sh - 2; y++) {
          for (int x = 2; x < sw - 2; x++) {
            final gx = (lumaAt(x + 1, y) - lumaAt(x - 1, y)).abs();
            final gy = (lumaAt(x, y + 1) - lumaAt(x, y - 1)).abs();
            // Slight skin-tone & upper-center portrait bias so talking heads stay centered!
            final off = (y * sw + x) * 3;
            final r = bytes[off];
            final g = bytes[off + 1];
            final b = bytes[off + 2];
            final skinBonus =
                (r > 95 && g > 40 && b > 20 && r > g && r > b && (r - g) > 12)
                    ? 1.65
                    : 1.0;
            final edgeEnergy = (gx + gy) * skinBonus;
            if (edgeEnergy > 18.0) {
              sumX += (x / sw) * edgeEnergy;
              sumY += (y / sh) * edgeEnergy;
              totalWeight += edgeEnergy;
            }
          }
        }
      }

      if (totalWeight > 1.0) {
        // Blend 75% detected subject center + 25% center-safe anchor to avoid extreme edge jitter
        focusX = ((sumX / totalWeight) * 0.75 + 0.50 * 0.25)
            .clamp(0.18, 0.82)
            .toDouble();
        focusY = ((sumY / totalWeight) * 0.70 + 0.42 * 0.30)
            .clamp(0.18, 0.78)
            .toDouble();
      }
    } catch (e) {
      if (_cancelRequested) rethrow;
    }

    onProgress?.call(0.18);
    // Compute exact even-pixel crop window matching targetRatio centered on (focusX, focusY)
    final targetAspect = canvas.width / canvas.height;
    final srcAspect = srcPx.width / math.max(1, srcPx.height);
    int cropW;
    int cropH;
    if (srcAspect > targetAspect) {
      cropH = srcPx.height;
      cropW = (((cropH * targetAspect).round()) ~/ 2) * 2;
    } else {
      cropW = srcPx.width;
      cropH = (((cropW / targetAspect).round()) ~/ 2) * 2;
    }
    cropW = cropW.clamp(32, srcPx.width);
    cropH = cropH.clamp(32, srcPx.height);

    final maxOffX = math.max(0, srcPx.width - cropW);
    final maxOffY = math.max(0, srcPx.height - cropH);
    final cropX = (((srcPx.width * focusX) - (cropW / 2.0))
            .round()
            .clamp(0, maxOffX) ~/
        2) *
        2;
    final cropY = (((srcPx.height * focusY) - (cropH / 2.0))
            .round()
            .clamp(0, maxOffY) ~/
        2) *
        2;

    final ratioTag = targetRatio.replaceAll(':', 'x');
    final out = _outPath(inputPath, '_reframe_$ratioTag', '.mp4');

    await _runWithGpuFallback(
      (activeGpu) => [
        '-y',
        '-i',
        inputPath,
        '-vf',
        'crop=$cropW:$cropH:$cropX:$cropY,'
            'scale=${canvas.width}:${canvas.height}:flags=lanczos,'
            'setsar=1,format=yuv420p',
        ..._videoEncodeArgs(activeGpu, 19),
        '-pix_fmt',
        'yuv420p',
        '-movflags',
        '+faststart',
        '-c:a',
        'copy',
        out,
      ],
      totalDurationSec: dur > 0.1 ? dur : null,
      onProgress: (pVal) =>
          onProgress?.call((0.18 + pVal * 0.82).clamp(0.18, 1.0)),
    );

    return (outputPath: out, focusX: focusX, focusY: focusY);
  }

  /// Builds ONE ultra-lightweight 720p Multi-Cam Synced Grid Preview video (2x1 for 2 cams, 2x2 for 3-4 cams).
  /// Playing a SINGLE proxy stream guarantees 100% smooth 60 FPS Playhead with ZERO stutter or A/V drift!
  static Future<String> buildMultiCamSyncGridProxy({
    required List<String> cameraPaths,
    required List<double> cameraOffsetsSec,
    required double totalDurationSec,
    String? masterAudioPath,
    double masterAudioOffsetSec = 0.0,
    List<String?>? cameraMicPaths,
    List<double>? cameraMicOffsetsSec,
    void Function(double progress)? onProgress,
  }) async {
    if (cameraPaths.length < 2) {
      throw Exception('Need at least 2 camera videos to build a Multi-Cam Grid.');
    }
    resetCancelFlag();

    final camCount = cameraPaths.length.clamp(2, 4);
    final safeDur = totalDurationSec.clamp(1.0, 14400.0);
    final isTwoCam = camCount == 2;
    final tileW = 640;
    final tileH = isTwoCam ? 720 : 360;

    final cacheDir = Directory(
      p.join(Directory.systemTemp.path, 'ff_studio_multicam'),
    );
    if (!cacheDir.existsSync()) cacheDir.createSync(recursive: true);
    final outPath = p.join(
      cacheDir.path,
      'mc_grid_${DateTime.now().millisecondsSinceEpoch}.mp4',
    );

    final hasMasterAud = masterAudioPath != null &&
        masterAudioPath.isNotEmpty &&
        File(masterAudioPath).existsSync() &&
        await _probeHasAudio(masterAudioPath);

    final linkedMics = <({String path, double offsetSec})>[];
    if (!hasMasterAud && cameraMicPaths != null) {
      for (int i = 0; i < camCount && i < cameraMicPaths.length; i++) {
        final mp = cameraMicPaths[i];
        if (mp != null && mp.isNotEmpty && File(mp).existsSync()) {
          if (await _probeHasAudio(mp)) {
            final off = (cameraMicOffsetsSec != null &&
                    i < cameraMicOffsetsSec.length)
                ? cameraMicOffsetsSec[i]
                : (i < cameraOffsetsSec.length ? cameraOffsetsSec[i] : 0.0);
            linkedMics.add((path: mp, offsetSec: off.clamp(0.0, 99999.0)));
          }
        }
      }
    }

    int audioSourceCamIdx = -1;
    if (!hasMasterAud && linkedMics.isEmpty) {
      for (int i = 0; i < camCount; i++) {
        if (await _probeHasAudio(cameraPaths[i])) {
          audioSourceCamIdx = i;
          break;
        }
      }
    }

    await _runWithGpuFallback(
      (activeGpu) {
        final args = <String>['-y'];
        for (int i = 0; i < camCount; i++) {
          args.addAll(['-i', cameraPaths[i]]);
        }
        final int extraStartIdx = camCount;
        if (hasMasterAud) {
          args.addAll(['-i', masterAudioPath]);
        } else {
          for (final lm in linkedMics) {
            args.addAll(['-i', lm.path]);
          }
        }

        final fc = <String>[];
        for (int i = 0; i < camCount; i++) {
          final off = (i < cameraOffsetsSec.length ? cameraOffsetsSec[i] : 0.0)
              .clamp(0.0, 99999.0);
          final padStart = off > 0.02
              ? 'tpad=start_duration=${off.toStringAsFixed(3)}:start_mode=add:color=black,'
              : '';
          fc.add(
            '[$i:v]scale=$tileW:$tileH:force_original_aspect_ratio=decrease:flags=bilinear,'
            'pad=$tileW:$tileH:(ow-iw)/2:(oh-ih)/2:black,'
            'fps=25,setsar=1,$padStart'
            'tpad=stop_mode=add:stop_duration=${safeDur.toStringAsFixed(2)}:color=black,'
            'trim=0:${safeDur.toStringAsFixed(3)},setpts=PTS-STARTPTS[mc$i]',
          );
        }

        if (isTwoCam) {
          fc.add('[mc0][mc1]hstack=inputs=2[v_grid]');
        } else {
          if (camCount == 3) {
            fc.add(
              'color=c=black:s=${tileW}x$tileH:r=25:d=${safeDur.toStringAsFixed(3)}[mc3]',
            );
          }
          fc.add(
            '[mc0][mc1][mc2][mc3]xstack=inputs=4:layout=0_0|w0_0|0_h0|w0_h0[v_grid]',
          );
        }

        String? aOut;
        if (hasMasterAud) {
          final dMs = (masterAudioOffsetSec.clamp(0.0, 99999.0) * 1000).round();
          fc.add(
            '[$extraStartIdx:a]adelay=$dMs|$dMs,atrim=0:${safeDur.toStringAsFixed(3)},asetpts=PTS-STARTPTS[a_mc]',
          );
          aOut = '[a_mc]';
        } else if (linkedMics.isNotEmpty) {
          final tags = <String>[];
          for (int m = 0; m < linkedMics.length; m++) {
            final dMs = (linkedMics[m].offsetSec * 1000).round();
            final inIdx = extraStartIdx + m;
            fc.add(
              '[$inIdx:a]adelay=$dMs|$dMs,atrim=0:${safeDur.toStringAsFixed(3)},asetpts=PTS-STARTPTS[lm$m]',
            );
            tags.add('[lm$m]');
          }
          if (tags.length == 1) {
            aOut = tags.first;
          } else {
            fc.add(
              '${tags.join('')}amix=inputs=${tags.length}:duration=longest:normalize=0[a_mc]',
            );
            aOut = '[a_mc]';
          }
        } else if (audioSourceCamIdx >= 0) {
          final off = (audioSourceCamIdx < cameraOffsetsSec.length
                  ? cameraOffsetsSec[audioSourceCamIdx]
                  : 0.0)
              .clamp(0.0, 99999.0);
          final dMs = (off * 1000).round();
          fc.add(
            '[$audioSourceCamIdx:a]adelay=$dMs|$dMs,atrim=0:${safeDur.toStringAsFixed(3)},asetpts=PTS-STARTPTS[a_mc]',
          );
          aOut = '[a_mc]';
        }

        args.addAll([
          '-filter_complex',
          fc.join(';'),
          '-map',
          '[v_grid]',
          if (aOut != null) ...['-map', aOut],
          ..._videoEncodeArgs(activeGpu, 27),
          '-pix_fmt',
          'yuv420p',
          '-movflags',
          '+faststart',
          if (aOut != null) ...['-c:a', 'aac', '-b:a', '128k'] else '-an',
          outPath,
        ]);
        return args;
      },
      totalDurationSec: safeDur,
      onProgress: onProgress,
    );

    return outPath;
  }

  /// Offline Visual Speaker Motion Analyzer:
  /// Samples 2 FPS tiny 64x36 grayscale frames from the synced Multi-Cam Grid Proxy and measures
  /// normalized face/mouth/head/gesture motion inside each camera quadrant — works 100% OFFLINE
  /// even when cameras have NO audio or only 1 shared room mic!
  static Future<List<Float64List>> _extractMultiCamVisualMotionEnvelopes({
    required String gridProxyPath,
    required int camCount,
    required int totalBins,
    required double stepSec,
    bool lipSyncOnly = false,
  }) async {
    final envelopes = List<Float64List>.generate(
      camCount,
      (_) => Float64List(totalBins),
    );
    if (gridProxyPath.isEmpty || !File(gridProxyPath).existsSync()) {
      return envelopes;
    }

    final int w = lipSyncOnly ? 96 : 64;
    final int h = lipSyncOnly ? 54 : 36;
    final double fps = lipSyncOnly ? 4.0 : 2.0;

    try {
      final res = await Process.run(
        ffmpegPath,
        [
          '-v',
          'error',
          '-i',
          gridProxyPath,
          '-vf',
          'fps=$fps,scale=${w}x$h:flags=bilinear,format=gray',
          '-f',
          'rawvideo',
          'pipe:1',
        ],
        stdoutEncoding: null,
      ).timeout(const Duration(seconds: 45));

      if (res.exitCode != 0 || res.stdout is! List<int>) return envelopes;
      final bytes = res.stdout is Uint8List
          ? res.stdout as Uint8List
          : Uint8List.fromList(res.stdout as List<int>);
      final frameSize = w * h;
      final frameCount = bytes.length ~/ frameSize;
      if (frameCount < 3) return envelopes;

      final isTwoCam = camCount == 2;
      final rawMotion = List<List<double>>.generate(
        camCount,
        (_) => List<double>.filled(frameCount, 0.0),
      );

      for (int f = 1; f < frameCount; f++) {
        final curOff = f * frameSize;
        final prevOff = (f - 1) * frameSize;
        for (int c = 0; c < camCount; c++) {
          final int tileX0 = isTwoCam ? (c == 0 ? 0 : w ~/ 2) : ((c % 2) * (w ~/ 2));
          final int tileY0 = isTwoCam ? 0 : ((c ~/ 2) * (h ~/ 2));
          final int tileW = w ~/ 2;
          final int tileH = isTwoCam ? h : (h ~/ 2);

          // Lip-Sync mode tightens ROI onto central face/mouth area; default covers upper face/shoulders
          final int rx0 = tileX0 + (tileW * (lipSyncOnly ? 0.22 : 0.15)).floor();
          final int rx1 = tileX0 + (tileW * (lipSyncOnly ? 0.78 : 0.85)).ceil();
          final int ry0 = tileY0 + (tileH * (lipSyncOnly ? 0.18 : 0.12)).floor();
          final int ry1 = tileY0 + (tileH * (lipSyncOnly ? 0.62 : 0.82)).ceil();

          double diffSum = 0.0;
          int pxCount = 0;
          for (int y = ry0; y < ry1; y++) {
            final rowBase = y * w;
            for (int x = rx0; x < rx1; x++) {
              final d = (bytes[curOff + rowBase + x] -
                      bytes[prevOff + rowBase + x])
                  .abs();
              if (d > 5) diffSum += d;
              pxCount++;
            }
          }
          rawMotion[c][f] = pxCount > 0 ? (diffSum / pxCount) : 0.0;
        }
      }

      for (int c = 0; c < camCount; c++) {
        final nonZero = rawMotion[c].where((v) => v > 0.3).toList()..sort();
        if (nonZero.length < 3) continue;
        final p90 = nonZero[(nonZero.length * 0.90)
                .floor()
                .clamp(0, nonZero.length - 1)]
            .clamp(0.5, 255.0);
        for (int b = 0; b < totalBins; b++) {
          final tSec = b * stepSec;
          final fIdx = (tSec * fps).floor().clamp(0, frameCount - 1);
          envelopes[c][b] = (rawMotion[c][fIdx] / p90).clamp(0.0, 2.0);
        }
      }
    } catch (_) {}
    return envelopes;
  }

  /// Offline Hybrid AutoPod + Visual Face/Mouth Motion Speaker Auto-Cut Engine:
  /// - Uses per-camera external Mic tracks (if linked!) OR camera audio tracks
  /// - Automatically detects if camera audio is missing or identical room audio and blends
  ///   Offline Visual Speaker Motion from the Grid Proxy so cuts STILL follow who is speaking!
  /// - Supports Wide Shot auto-cut when 2+ speakers talk/react together.
  static Future<List<({double startSec, double endSec, int camIndex, String reason})>>
      analyzeMultiCamAiSpeakerCuts({
    required List<String> cameraPaths,
    required List<double> cameraOffsetsSec,
    required double totalDurationSec,
    List<String?>? cameraMicPaths,
    List<double>? cameraMicOffsetsSec,
    String? gridProxyPath,
    bool useVisualMotion = true,
    bool lipSyncOnly = false,
    double minHoldSec = 2.5,
    double sensitivity = 0.55,
    int? wideCameraIndex,
    void Function(double progress)? onProgress,
  }) async {
    final camCount = cameraPaths.length;
    final safeTotal = totalDurationSec.clamp(0.5, 14400.0);
    if (camCount < 2) {
      return [
        (startSec: 0.0, endSec: safeTotal, camIndex: 0, reason: 'Single Camera'),
      ];
    }

    const int sr = 2000;
    const int winSamples = 100; // 20 Hz (50ms per step)
    const double stepSec = winSamples / sr;
    final int totalBins = math.max(1, (safeTotal / stepSec).ceil());

    final audioEnvs = List<Float64List>.generate(
      camCount,
      (_) => Float64List(totalBins),
    );
    final hasUsableAudio = List<bool>.filled(camCount, false);

    final hasGridProxy =
        gridProxyPath != null && File(gridProxyPath).existsSync();

    // 1. Extract 20Hz normalized voice loudness from linked Mic (if set) or Camera Audio
    if (!lipSyncOnly || !hasGridProxy) {
      for (int i = 0; i < camCount; i++) {
        onProgress?.call((0.08 + (i / camCount) * 0.48).clamp(0.08, 0.56));
        final linkedMic = (cameraMicPaths != null && i < cameraMicPaths.length)
            ? cameraMicPaths[i]
            : null;
        final hasLinkedMic = linkedMic != null &&
            linkedMic.isNotEmpty &&
            File(linkedMic).existsSync();
        final srcPath = hasLinkedMic ? linkedMic : cameraPaths[i];
        final srcOffset = hasLinkedMic
            ? ((cameraMicOffsetsSec != null && i < cameraMicOffsetsSec.length)
                ? cameraMicOffsetsSec[i]
                : (i < cameraOffsetsSec.length ? cameraOffsetsSec[i] : 0.0))
            : (i < cameraOffsetsSec.length ? cameraOffsetsSec[i] : 0.0);

        final pcm = await _extractMonoPcmSamples(
          srcPath,
          sampleRate: sr,
          maxSec: safeTotal + 10.0,
        );
        if (pcm.length < winSamples * 4) continue;

        final nBins = pcm.length ~/ winSamples;
        final rms = Float64List(nBins);
        final nonZero = <double>[];
        for (int b = 0; b < nBins; b++) {
          double acc = 0.0;
          final base = b * winSamples;
          for (int j = 0; j < winSamples; j++) {
            final v = pcm[base + j];
            acc += v * v;
          }
          final val = math.sqrt(acc / winSamples);
          rms[b] = val;
          if (val > 0.003) nonZero.add(val);
        }

        if (nonZero.length < 5) continue;
        hasUsableAudio[i] = true;
        nonZero.sort();
        final p90 = nonZero[(nonZero.length * 0.90)
                .floor()
                .clamp(0, nonZero.length - 1)]
            .clamp(0.01, 1.0);
        final offBins = (srcOffset / stepSec).round();

        for (int b = 0; b < nBins; b++) {
          final dst = b + offBins;
          if (dst >= 0 && dst < totalBins) {
            audioEnvs[i][dst] = (rms[b] / p90).clamp(0.0, 2.0);
          }
        }
      }
    }

    // 2. Check if camera audio channels are distinct (separate mics) or nearly identical room audio
    final audibleCount = hasUsableAudio.where((b) => b).length;
    bool audioIsIdenticalRoomBleed = false;
    if (audibleCount >= 2) {
      double avgDiff = 0.0;
      int diffSamples = 0;
      for (int b = 0; b < totalBins; b += 4) {
        if (hasUsableAudio[0] && hasUsableAudio[1]) {
          avgDiff += (audioEnvs[0][b] - audioEnvs[1][b]).abs();
          diffSamples++;
        }
      }
      if (diffSamples > 10 && (avgDiff / diffSamples) < 0.06) {
        audioIsIdenticalRoomBleed = true;
      }
    }

    // 3. Extract Offline Visual Face/Mouth/Gesture Motion if Lip-Sync / Hybrid mode is ON (or audio missing)
    List<Float64List>? visualEnvs;
    bool hasUsableVisual = false;
    if ((lipSyncOnly ||
            useVisualMotion ||
            audibleCount < 2 ||
            audioIsIdenticalRoomBleed) &&
        hasGridProxy) {
      onProgress?.call(0.64);
      visualEnvs = await _extractMultiCamVisualMotionEnvelopes(
        gridProxyPath: gridProxyPath,
        camCount: camCount,
        totalBins: totalBins,
        stepSec: stepSec,
        lipSyncOnly: lipSyncOnly,
      );
      for (final env in visualEnvs) {
        if (env.any((v) => v > 0.25)) {
          hasUsableVisual = true;
          break;
        }
      }
    }

    onProgress?.call(0.84);

    if (audibleCount == 0 && !hasUsableVisual) {
      final pace = math.max(minHoldSec, 4.0);
      final fallback =
          <({double startSec, double endSec, int camIndex, String reason})>[];
      double t = 0.0;
      int cam = 0;
      while (t < safeTotal - 0.1) {
        final nextT = math.min(safeTotal, t + pace);
        fallback.add((
          startSec: t,
          endSec: nextT,
          camIndex: cam % camCount,
          reason: 'Auto Paced Switch',
        ));
        t = nextT;
        cam++;
      }
      onProgress?.call(1.0);
      return fallback;
    }

    // 4. Fuse Audio + Visual Motion Intelligently!
    final double audioWeight = (lipSyncOnly && hasUsableVisual)
        ? 0.0
        : (audibleCount >= 2 && !audioIsIdenticalRoomBleed)
            ? (hasUsableVisual && useVisualMotion ? 0.75 : 1.0)
            : (hasUsableVisual ? 0.20 : 1.0);
    final double visualWeight = hasUsableVisual ? (1.0 - audioWeight) : 0.0;

    final fusedEnvs = List<Float64List>.generate(camCount, (ci) {
      final dst = Float64List(totalBins);
      for (int b = 0; b < totalBins; b++) {
        final a = audioEnvs[ci][b];
        final v = visualEnvs != null ? visualEnvs[ci][b] : 0.0;
        dst[b] = a * audioWeight + v * visualWeight;
      }
      return dst;
    });

    const smoothRadius = 4;
    final smoothEnvs = List<Float64List>.generate(camCount, (ci) {
      final src = fusedEnvs[ci];
      final dst = Float64List(totalBins);
      for (int b = 0; b < totalBins; b++) {
        double sum = 0.0;
        int cnt = 0;
        final lo = math.max(0, b - smoothRadius);
        final hi = math.min(totalBins - 1, b + smoothRadius);
        for (int k = lo; k <= hi; k++) {
          sum += src[k];
          cnt++;
        }
        dst[b] = cnt > 0 ? (sum / cnt) : 0.0;
      }
      return dst;
    });

    final int minHoldBins = math.max(6, (minHoldSec / stepSec).round());
    final double activityGate = 0.14;
    final double switchRatio = (1.52 - (sensitivity.clamp(0.1, 0.95) * 0.42));

    final cuts =
        <({double startSec, double endSec, int camIndex, String reason})>[];
    int activeCam = 0;
    String activeReason = visualWeight > 0.5
        ? (lipSyncOnly ? 'Lip-Sync Speaker' : 'Face/Motion Speaker')
        : (visualWeight > 0.0 ? 'Hybrid Mic+Face' : 'Active Mic');
    int segStartBin = 0;
    int candidateCam = 0;
    String candidateReason = activeReason;
    int candidateStreak = 0;
    const int confirmBins = 6; // 300ms sustained activity

    for (int b = 0; b < totalBins; b++) {
      int loudestCam = activeCam;
      double bestLvl = -1.0;
      int activeSpeakers = 0;

      for (int c = 0; c < camCount; c++) {
        if (wideCameraIndex != null && c == wideCameraIndex) continue;
        final lvl = smoothEnvs[c][b];
        if (lvl >= activityGate) activeSpeakers++;
        if (lvl > bestLvl) {
          bestLvl = lvl;
          loudestCam = c;
        }
      }

      int desiredCam = activeCam;
      String desiredReason = activeReason;
      if (wideCameraIndex != null && activeSpeakers >= 2) {
        desiredCam = wideCameraIndex;
        desiredReason = 'Multi-Speaker Wide Shot';
      } else if (bestLvl >= activityGate) {
        final curLvl = smoothEnvs[activeCam][b];
        if (loudestCam != activeCam &&
            (activeCam == wideCameraIndex || bestLvl >= curLvl * switchRatio)) {
          desiredCam = loudestCam;
          desiredReason = visualWeight > 0.5
              ? (lipSyncOnly ? 'Lip-Sync Speaker' : 'Visual Speaker Motion')
              : (visualWeight > 0.0 ? 'Hybrid Mic + Face' : 'Active Speaker Mic');
        }
      }

      final heldLongEnough = (b - segStartBin) >= minHoldBins;
      if (desiredCam != activeCam && heldLongEnough) {
        if (desiredCam == candidateCam) {
          candidateStreak++;
        } else {
          candidateCam = desiredCam;
          candidateReason = desiredReason;
          candidateStreak = 1;
        }
        if (candidateStreak >= confirmBins) {
          final cutTime = (b * stepSec).clamp(0.0, safeTotal).toDouble();
          final prevStart =
              (segStartBin * stepSec).clamp(0.0, safeTotal).toDouble();
          if (cutTime - prevStart >= 0.25) {
            cuts.add((
              startSec: prevStart,
              endSec: cutTime,
              camIndex: activeCam,
              reason: activeReason,
            ));
            activeCam = candidateCam;
            activeReason = candidateReason;
            segStartBin = b;
          }
          candidateStreak = 0;
        }
      } else {
        candidateStreak = 0;
      }
    }

    final lastStart = (segStartBin * stepSec).clamp(0.0, safeTotal).toDouble();
    if (safeTotal - lastStart > 0.05 || cuts.isEmpty) {
      cuts.add((
        startSec: lastStart,
        endSec: safeTotal,
        camIndex: activeCam,
        reason: activeReason,
      ));
    }

    onProgress?.call(1.0);
    return cuts;
  }

  /// TRUE GEMINI VISION AI PODCAST DIRECTOR:
  /// Extracts lightweight labeled contact-sheet frames from the synced Multi-Cam Grid Proxy
  /// (showing CAM 1..4 side-by-side every ~2s with timestamps) and sends them to Gemini Vision
  /// (gemini-3.8-flash -> gemini-2.5-flash fallback) via pure dart:io HttpClient (zero extra packages!)
  /// to direct smart podcast camera cuts!
  static Future<List<({double startSec, double endSec, int camIndex, String reason})>>
      analyzeMultiCamWithGeminiVision({
    required String apiKey,
    required String gridProxyPath,
    required int camCount,
    required double totalDurationSec,
    required List<String> cameraLabels,
    int? wideCameraIndex,
    double minHoldSec = 2.5,
    String? audioSummaryHint,
    void Function(String status, double progress)? onProgress,
  }) async {
    final cleanKey = apiKey.trim();
    if (cleanKey.isEmpty) {
      throw Exception('Gemini API Key is empty. Enter your free Gemini API Key first.');
    }
    if (!File(gridProxyPath).existsSync()) {
      throw Exception('Build the Multi-Cam Grid Proxy first before running Gemini Vision AI.');
    }

    resetCancelFlag();
    final safeTotal = totalDurationSec.clamp(1.0, 14400.0);

    final double sampleIntervalSec = safeTotal <= 30.0
        ? 2.0
        : safeTotal <= 90.0
            ? 3.0
            : safeTotal <= 300.0
                ? 5.0
                : (safeTotal / 48.0).clamp(6.0, 20.0);

    final tempDir =
        await Directory.systemTemp.createTemp('ff_mc_gemini_sheets_');
    try {
      onProgress?.call(
          'Gemini AI: Extracting timestamped Multi-Cam contact sheets...', 0.14);

      final sheetPattern = p.join(tempDir.path, 'sheet_%02d.jpg');
      final fpsExpr = (1.0 / sampleIntervalSec).toStringAsFixed(4);
      final vf =
          'fps=$fpsExpr,scale=480:270:flags=bilinear,'
          'drawbox=x=0:y=0:w=115:h=24:color=black@0.72:t=fill,'
          "drawtext=text='%{pts\\:hms}':x=6:y=5:fontsize=15:fontcolor=yellow,"
          'tile=2x2';

      await _runWithProgress([
        '-y',
        '-i',
        gridProxyPath,
        '-vf',
        vf,
        '-frames:v',
        '6',
        '-q:v',
        '6',
        sheetPattern,
      ]);

      final sheets = tempDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.jpg'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

      if (sheets.isEmpty) {
        throw Exception('Could not extract Multi-Cam frames for Gemini Vision.');
      }

      onProgress?.call(
        'Gemini Vision AI Director: Watching ${sheets.length} Multi-Cam sheet(s) & directing cuts...',
        0.48,
      );

      final layoutDesc = camCount == 2
          ? 'Each snapshot is a 2-camera split screen: LEFT = CAM 1, RIGHT = CAM 2.'
          : 'Each snapshot is a 2x2 grid: TOP-LEFT = CAM 1, TOP-RIGHT = CAM 2, BOTTOM-LEFT = CAM 3${camCount >= 4 ? ", BOTTOM-RIGHT = CAM 4" : ""}.';
      final wideNote = wideCameraIndex != null
          ? 'CAM ${wideCameraIndex + 1} is the Wide / Group Shot — cut to it during intros, laughter, or when multiple people speak/react together.'
          : '';

      final prompt = '''
You are a professional YouTube Podcast & Multi-Camera Video Editor (like AutoPod / Premiere Pro director).
You are viewing ${sheets.length} contact-sheet image(s) from a synced ${safeTotal.toStringAsFixed(1)}-second multi-camera video.
Each contact sheet contains up to 4 chronological snapshots (left-to-right, top-to-bottom), sampled every ${sampleIntervalSec.toStringAsFixed(1)}s, with the exact yellow timestamp (HH:MM:SS) printed at the top-left of each snapshot.
$layoutDesc
Cameras: ${cameraLabels.asMap().entries.map((e) => "CAM ${e.key + 1} (${e.value})").join(", ")}.
$wideNote
${audioSummaryHint != null && audioSummaryHint.isNotEmpty ? "Audio activity hint: $audioSummaryHint" : ""}

TASK:
Observe who is actively speaking (open mouth, talking posture, gesturing, looking at guest/camera), reacting, or laughing at each timestamp, and direct clean, engaging podcast camera switches covering 0.0s to ${safeTotal.toStringAsFixed(1)}s.
RULES:
1. Keep every cut at least ${minHoldSec.toStringAsFixed(1)} seconds long (no frantic jitter cuts).
2. Cover the entire duration continuously from 0.0 to ${safeTotal.toStringAsFixed(1)} without gaps or overlaps.
3. "cam" MUST be an integer from 1 to $camCount.
4. Return ONLY valid JSON (no markdown fences, no commentary) in this exact schema:
{"cuts":[{"start":0.0,"end":4.5,"cam":1,"reason":"Host speaking"},{"start":4.5,"end":9.2,"cam":2,"reason":"Guest responding"}]}
''';

      final parts = <Map<String, dynamic>>[
        {'text': prompt},
        for (final sf in sheets)
          {
            'inline_data': {
              'mime_type': 'image/jpeg',
              'data': base64Encode(await sf.readAsBytes()),
            },
          },
      ];

      final payload = jsonEncode({
        'contents': [
          {'parts': parts},
        ],
        'generationConfig': {
          'temperature': 0.25,
          'responseMimeType': 'application/json',
        },
      });

      String? rawResponseText;
      String lastErr = '';
      for (final model in const [kGeminiFlashModel, 'gemini-2.5-flash']) {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 25);
        try {
          final uri = Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$cleanKey',
          );
          final req = await client.postUrl(uri);
          req.headers.contentType = ContentType.json;
          req.add(utf8.encode(payload));
          final resp = await req.close().timeout(const Duration(seconds: 60));
          final body = await resp.transform(utf8.decoder).join();
          if (resp.statusCode >= 200 && resp.statusCode < 300) {
            final decoded = jsonDecode(body);
            final cands = decoded['candidates'];
            if (cands is List && cands.isNotEmpty) {
              final cParts = cands[0]?['content']?['parts'];
              if (cParts is List && cParts.isNotEmpty) {
                rawResponseText = cParts
                    .whereType<Map>()
                    .map((m) => (m['text'] ?? '').toString())
                    .join('\n')
                    .trim();
                break;
              }
            }
          } else {
            lastErr =
                'HTTP ${resp.statusCode}: ${body.length > 180 ? body.substring(0, 180) : body}';
          }
        } catch (e) {
          lastErr = e.toString();
        } finally {
          client.close(force: true);
        }
      }

      if (rawResponseText == null || rawResponseText.isEmpty) {
        throw Exception('Gemini API failed ($lastErr)');
      }

      onProgress?.call('Gemini AI: Building smart timeline cuts...', 0.88);

      String jsonText = rawResponseText
          .replaceAll(RegExp(r'^```json\s*', multiLine: true), '')
          .replaceAll(RegExp(r'^```\s*', multiLine: true), '')
          .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
          .trim();
      final firstBrace = jsonText.indexOf('{');
      final lastBrace = jsonText.lastIndexOf('}');
      if (firstBrace != -1 && lastBrace > firstBrace) {
        jsonText = jsonText.substring(firstBrace, lastBrace + 1);
      }

      final parsed = jsonDecode(jsonText);
      final rawCuts = (parsed is Map ? parsed['cuts'] : parsed) as List? ?? [];
      final rawSegments =
          <({double startSec, double endSec, int camIndex, String reason})>[];

      for (final item in rawCuts) {
        if (item is! Map) continue;
        final st = (item['start'] is num)
            ? (item['start'] as num).toDouble()
            : double.tryParse('${item['start']}') ?? -1.0;
        final en = (item['end'] is num)
            ? (item['end'] as num).toDouble()
            : double.tryParse('${item['end']}') ?? -1.0;
        final camRaw = (item['cam'] is num)
            ? (item['cam'] as num).round()
            : int.tryParse('${item['cam']}') ?? 1;
        final reason =
            (item['reason'] ?? 'Gemini Vision Director').toString().trim();
        if (st >= 0.0 && en > st + 0.15) {
          rawSegments.add((
            startSec: st.clamp(0.0, safeTotal).toDouble(),
            endSec: en.clamp(0.0, safeTotal).toDouble(),
            camIndex: (camRaw - 1).clamp(0, camCount - 1),
            reason: reason.isEmpty ? 'Gemini AI Cut' : reason,
          ));
        }
      }

      if (rawSegments.isEmpty) {
        throw Exception('Gemini returned no usable cuts.');
      }

      rawSegments.sort((a, b) => a.startSec.compareTo(b.startSec));
      final clean =
          <({double startSec, double endSec, int camIndex, String reason})>[];
      double cursor = 0.0;
      for (int i = 0; i < rawSegments.length; i++) {
        final seg = rawSegments[i];
        final s = cursor;
        final e = (i == rawSegments.length - 1)
            ? safeTotal
            : seg.endSec.clamp(s + 0.25, safeTotal).toDouble();
        if (e <= s + 0.1) continue;
        if (clean.isNotEmpty && clean.last.camIndex == seg.camIndex) {
          final prev = clean.removeLast();
          clean.add((
            startSec: prev.startSec,
            endSec: e,
            camIndex: prev.camIndex,
            reason: prev.reason,
          ));
        } else {
          clean.add((
            startSec: s,
            endSec: e,
            camIndex: seg.camIndex,
            reason: seg.reason,
          ));
        }
        cursor = e;
        if (cursor >= safeTotal - 0.05) break;
      }

      if (clean.isEmpty) {
        clean.add((
          startSec: 0.0,
          endSec: safeTotal,
          camIndex: 0,
          reason: 'Gemini AI Default',
        ));
      } else if (clean.last.endSec < safeTotal - 0.05) {
        final last = clean.removeLast();
        clean.add((
          startSec: last.startSec,
          endSec: safeTotal,
          camIndex: last.camIndex,
          reason: last.reason,
        ));
      }

      onProgress?.call('Gemini Vision AI Complete!', 1.0);
      return clean;
    } finally {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// Extract Frame (JPG)
  static Future<String> extractFrame(
    String inputPath,
    String timestamp, {
    void Function(double progress)? onProgress,
  }) async {
    final out = _outPath(inputPath, '_frame', '.jpg');
    await _runWithProgress(
      [
        '-y',
        '-ss',
        timestamp,
        '-i',
        inputPath,
        '-frames:v',
        '1',
        '-q:v',
        '2',
        out
      ],
      onProgress: onProgress,
    );
    return out;
  }
}