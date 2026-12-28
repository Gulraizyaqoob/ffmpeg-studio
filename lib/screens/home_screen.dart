import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart' hide ShortcutRegistry;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import '../models/text_motion_presets.dart';
import '../models/sticker_presets.dart';
import '../models/audio_spectrum_presets.dart';
import '../models/video_effect_presets.dart';
import '../models/keyframe_easing.dart';
import '../services/ffmpeg_service.dart';
import '../services/stock_video_service.dart';
import '../services/pro_studio_service.dart';
import '../services/audio_studio_service.dart';
import '../services/audio_cue_analyzer_service.dart';
import '../services/rule_book_service.dart';
import '../services/agent_router_service.dart';
import '../services/style_trainer_service.dart';
import '../services/self_frame_overlay_service.dart';
import '../services/asset_library_service.dart';
import '../services/batch_guard_service.dart';
import '../services/pollinations_image_service.dart';
import '../services/free_image_provider_service.dart';
import '../services/documentary_motion_service.dart';
import '../services/auto_documentary_orchestrator.dart';
import '../services/auto_doc_workspace.dart';
import '../services/multi_source_stock_router.dart';
import '../services/post_export_cleanup_service.dart';
import '../services/text_motion_engine.dart';
import '../services/sticker_renderer.dart';
import '../services/audio_spectrum_service.dart';
import '../services/online_ai_video_service.dart';
import '../services/ai_tools_service.dart';
import '../services/hyperframes_service.dart';
import '../services/sfx_service.dart';
import '../services/offline_ai_service.dart';
import '../services/project_recovery_service.dart';
import '../services/retention_editor_service.dart';
import '../services/tool_command_registry.dart';
import '../widgets/welcome_quick_start.dart';
import '../widgets/color_picker_dialog.dart';
import '../widgets/properties_panel.dart';
import '../widgets/timeline_panel.dart';
import '../widgets/multicam_studio_dialog.dart';
import '../widgets/ai_tools_tab.dart';
import '../widgets/stock_video_card.dart';
import '../widgets/text_motion_browser.dart';
import '../widgets/stickers_studio_card.dart';
import '../widgets/audio_spectrum_card.dart';
import '../widgets/video_effects_card.dart';
import '../widgets/pro_studio_panel.dart';
import '../widgets/audio_studio_panel.dart';
import '../widgets/transcription_engine_settings_card.dart';
import '../widgets/rule_book_skills_card.dart';
import '../widgets/learning_mode_panel.dart';
import '../widgets/flag_frame_dialog.dart';
import '../widgets/asset_library_panel.dart';
import '../widgets/self_frame_overlay_card.dart';
import '../widgets/batch_guard_settings_dialog.dart';
import '../widgets/documentary_studio_panel.dart';
import '../widgets/auto_documentary_from_url_panel.dart';
import '../widgets/online_ai_video_card.dart';
import '../widgets/hyperframes_card.dart';
import '../widgets/sfx_studio_card.dart';
import '../widgets/offline_ai_studio_card.dart';
import '../widgets/image_editor_studio.dart';
import '../widgets/shortcut_handler.dart';
import '../services/agent_service.dart';
import '../services/agent_brand_service.dart';
import '../services/agent_vision_thumb_service.dart';
import '../services/broll_stock_service.dart';
import '../services/quran_html.dart';
import '../services/reel_html.dart';
import '../widgets/agent_panel.dart';
import '../widgets/command_palette_dialog.dart';
import '../widgets/collapsible_tool_card.dart';
import '../widgets/in_app_help_viewer.dart';
import '../widgets/player_pro_controls.dart';

part 'agent_bridge.dart';
part 'agent_podcast.dart';
part 'agent_power_tools.dart';

part 'resources_bin_panel.dart';
part 'captions_editor_panel.dart';
part 'preview_player_panel.dart';

class _MediaPoolItem {
  final String id;
  final String path;
  final String name;
  final String kind; // video, audio, image, srt, black_video, sequence
  String binName;
  double? durationSec;
  String resolution;
  double? fps;
  int fileSizeBytes;
  String extraInfo;

  _MediaPoolItem({
    required this.id,
    required this.path,
    required this.name,
    required this.kind,
    required this.binName,
    this.durationSec,
    this.resolution = '',
    this.fps,
    this.fileSizeBytes = 0,
    this.extraInfo = '',
  });

  String get formattedDuration {
    if (kind == 'image') return 'IMG';
    if (kind == 'srt') return 'SRT';
    if (durationSec == null) {
      return kind == 'sequence' ? '00:00' : '--:--';
    }
    final totalSec = durationSec!.round().clamp(0, 359999);
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  String get formattedSize {
    if (fileSizeBytes <= 0) return '—';
    if (fileSizeBytes < 1024) return '${fileSizeBytes}B';
    if (fileSizeBytes < 1024 * 1024) {
      return '${(fileSizeBytes / 1024).toStringAsFixed(0)} KB';
    }
    if (fileSizeBytes < 1024 * 1024 * 1024) {
      return '${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(fileSizeBytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String get specsSummary {
    final parts = <String>[];
    if (resolution.isNotEmpty) parts.add(resolution);
    if (fps != null && fps! > 0) parts.add('${fps!.round()}fps');
    if (extraInfo.isNotEmpty) parts.add(extraInfo);
    if (parts.isEmpty) return kind.toUpperCase();
    return parts.join(' • ');
  }

  /// Human-friendly clean display name for clutter-free Resources listing
  /// (e.g. `broll_01_counter_625224_transparent.webm` -> `B-Roll 01 • Counter`)
  String get displayName {
    String capWords(String raw) {
      return raw
          .split(RegExp(r'[_\-\s]+'))
          .where((w) => w.isNotEmpty)
          .map((w) => w.length == 1
              ? w.toUpperCase()
              : '${w[0].toUpperCase()}${w.substring(1)}')
          .join(' ');
    }

    final lower = name.toLowerCase();
    // 1. Auto B-Rolls: broll_01_counter_625224_transparent.webm
    final brollM = RegExp(
      r'^broll[_\-](\d+)[_\-]([a-z0-9_\-]+?)(?:[_\-]\d{4,})?(?:[_\-]transparent(?:_vp8)?)?\.[a-z0-9]+$',
      caseSensitive: false,
    ).firstMatch(name);
    if (brollM != null) {
      final numStr = brollM.group(1)!.padLeft(2, '0');
      final kindStr = capWords(brollM.group(2)!);
      return 'B-Roll $numStr • $kindStr';
    }

    // 2. 2D Cartoon Scenes: cartoon_scene_01_123456.mp4
    final cartM = RegExp(
      r'^cartoon[_\-]?scene[_\-]?(\d+)(?:[_\-]([a-z0-9_\-]+?))?(?:[_\-]\d{4,})?\.[a-z0-9]+$',
      caseSensitive: false,
    ).firstMatch(name);
    if (cartM != null) {
      final numStr = cartM.group(1)!.padLeft(2, '0');
      final sub = (cartM.group(2) ?? '').trim();
      return sub.isEmpty
          ? 'Cartoon Scene $numStr'
          : 'Scene $numStr • ${capWords(sub)}';
    }

    // 3. HyperFrames Graphics: hf_subscribe_123456_transparent.webm
    final hfM = RegExp(
      r'^hf[_\-]([a-z0-9_\-]+?)(?:[_\-]\d{4,})?(?:[_\-]transparent(?:_vp8)?)?\.[a-z0-9]+$',
      caseSensitive: false,
    ).firstMatch(name);
    if (hfM != null) {
      return 'HF • ${capWords(hfM.group(1)!)}';
    }

    // 4. SFX Studio files: sfx_synth_whoosh_12345.wav / sfx_click_12345.mp3
    final sfxM = RegExp(
      r'^sfx[_\-](?:synth[_\-])?([a-z0-9_\-]+?)(?:[_\-]\d{4,})?\.[a-z0-9]+$',
      caseSensitive: false,
    ).firstMatch(name);
    if (sfxM != null) {
      return 'SFX • ${capWords(sfxM.group(1)!)}';
    }

    // 5. Transparent green-screen stripped videos: clip_transparent.webm -> clip (Alpha)
    if (lower.endsWith('_transparent_vp8.webm') ||
        lower.endsWith('_transparent.webm') ||
        lower.endsWith('_transparent.mov')) {
      final cleaned = name.replaceFirst(
        RegExp(r'_transparent(?:_vp8)?\.(?:webm|mov)$', caseSensitive: false),
        '',
      );
      return '$cleaned (Alpha)';
    }

    return name;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'path': path,
        'name': name,
        'kind': kind,
        'binName': binName,
        'durationSec': durationSec,
        'resolution': resolution,
        'fps': fps,
        'fileSizeBytes': fileSizeBytes,
        'extraInfo': extraInfo,
      };

  factory _MediaPoolItem.fromJson(Map<String, dynamic> j) => _MediaPoolItem(
        id: (j['id'] ?? DateTime.now().microsecondsSinceEpoch.toString())
            .toString(),
        path: (j['path'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        kind: (j['kind'] ?? 'video').toString(),
        binName: (j['binName'] ?? 'Videos').toString(),
        durationSec:
            j['durationSec'] is num ? (j['durationSec'] as num).toDouble() : null,
        resolution: (j['resolution'] ?? '').toString(),
        fps: j['fps'] is num ? (j['fps'] as num).toDouble() : null,
        fileSizeBytes: j['fileSizeBytes'] is num
            ? (j['fileSizeBytes'] as num).round()
            : 0,
        extraInfo: (j['extraInfo'] ?? '').toString(),
      );
}

class _SequenceData {
  final String id;
  String name;
  List<VideoClipItem> clips;
  String? selectedClipId;
  String selectedClipTarget;
  List<TimelineLayer> layers;
  Map<String, LayerStyle> layerStyles;
  Map<String, String> layerFontFamilies;
  String? selectedLayerId;
  List<CaptionItem> captions;
  List<CaptionItem> rawCaptions;
  String? selectedCaptionId;
  CaptionTrackStyle captionStyle;
  List<CaptionTrackData> extraCaptionTracks;
  String activeCaptionTrackId;
  int maxWordsPerCaption;
  List<TimelineMarker> markers;
  Map<String, String> cutTransitionsByClipId;
  Map<String, double> cutDurationsByClipId;
  String? selectedCutClipId;
  String? activeSrtPath;
  String aspectRatioMode;
  String aspectFitMode;
  bool autoDucking;
  double fps;
  double videoAspectRatio;
  String resolutionBadge;
  String? previewPath;
  Duration currentPos;
  Duration totalDur;
  double brightness;
  double contrast;
  double saturation;
  double warmth;
  double vignette;
  double sharpen;
  double filmGrain;
  double softGlow;
  double rgbSplit;
  String activeVideoEffect;
  double videoEffectIntensity;
  String selectedColorPreset;
  String? customLutPath;
  String? selectedBuiltInLutId;
  double lutIntensity;
  bool cinematicBarsEnabled;
  double cinematicBarsRatio;
  double cinematicBarsFocus;
  double fadeInSec;
  double fadeOutSec;
  String fadeColor;
  List<ProjectSnapshot> undoStack;
  List<ProjectSnapshot> redoStack;

  _SequenceData({
    required this.id,
    required this.name,
    List<VideoClipItem>? clips,
    this.selectedClipId,
    this.selectedClipTarget = 'video',
    List<TimelineLayer>? layers,
    Map<String, LayerStyle>? layerStyles,
    Map<String, String>? layerFontFamilies,
    this.selectedLayerId,
    List<CaptionItem>? captions,
    List<CaptionItem>? rawCaptions,
    this.selectedCaptionId,
    CaptionTrackStyle? captionStyle,
    List<CaptionTrackData>? extraCaptionTracks,
    this.activeCaptionTrackId = 'C1',
    this.maxWordsPerCaption = 4,
    List<TimelineMarker>? markers,
    Map<String, String>? cutTransitionsByClipId,
    Map<String, double>? cutDurationsByClipId,
    this.selectedCutClipId,
    this.activeSrtPath,
    this.aspectRatioMode = 'auto',
    this.aspectFitMode = 'fit',
    this.autoDucking = true,
    this.fps = 30.0,
    this.videoAspectRatio = 16.0 / 9.0,
    this.resolutionBadge = '',
    this.previewPath,
    this.currentPos = Duration.zero,
    this.totalDur = const Duration(seconds: 30),
    this.brightness = 0.0,
    this.contrast = 1.0,
    this.saturation = 1.0,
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
    List<ProjectSnapshot>? undoStack,
    List<ProjectSnapshot>? redoStack,
  })  : clips = clips ?? [],
        layers = layers ?? [],
        layerStyles = layerStyles ?? {},
        layerFontFamilies = layerFontFamilies ?? {},
        captions = captions ?? [],
        rawCaptions = rawCaptions ?? [],
        captionStyle = captionStyle ?? CaptionTrackStyle(),
        extraCaptionTracks = extraCaptionTracks ?? [],
        markers = markers ?? [],
        cutTransitionsByClipId = cutTransitionsByClipId ?? {},
        cutDurationsByClipId = cutDurationsByClipId ?? {},
        undoStack = undoStack ?? [],
        redoStack = redoStack ?? [];

  JsonMap toJson() => {
        'id': id,
        'name': name,
        'clips': clips.map((c) => c.toJson()).toList(),
        'layers': layers.map(ProjectFileService.layerToJson).toList(),
        'layerStyles': layerStyles.map((k, v) => MapEntry(k, v.toJson())),
        'captions': captions.map((c) => c.toJson()).toList(),
        'rawCaptions': rawCaptions.map((c) => c.toJson()).toList(),
        'captionStyle': captionStyle.toJson(),
        'extraCaptionTracks':
            extraCaptionTracks.map((t) => t.toJson()).toList(),
        'activeCaptionTrackId': activeCaptionTrackId,
        'maxWordsPerCaption': maxWordsPerCaption,
        'markers': markers.map((m) => m.toJson()).toList(),
        'cutTransitionsByClipId': cutTransitionsByClipId,
        'cutDurationsByClipId': cutDurationsByClipId,
        'activeSrtPath': activeSrtPath,
        'aspectRatioMode': aspectRatioMode,
        'aspectFitMode': aspectFitMode,
        'autoDucking': autoDucking,
        'fps': fps,
        'videoAspectRatio': videoAspectRatio,
        'resolutionBadge': resolutionBadge,
        'previewPath': previewPath,
        'currentPosMs': currentPos.inMilliseconds,
        'totalDurMs': totalDur.inMilliseconds,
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
        'cinematicBarsEnabled': cinematicBarsEnabled,
        'cinematicBarsRatio': cinematicBarsRatio,
        'cinematicBarsFocus': cinematicBarsFocus,
        'fadeInSec': fadeInSec,
        'fadeOutSec': fadeOutSec,
        'fadeColor': fadeColor,
      };

  factory _SequenceData.fromJson(JsonMap j) {
    final cutTr = <String, String>{};
    if (j['cutTransitionsByClipId'] is Map) {
      (j['cutTransitionsByClipId'] as Map).forEach((k, v) {
        if (k != null && v != null) cutTr[k.toString()] = v.toString();
      });
    }
    final cutDur = <String, double>{};
    if (j['cutDurationsByClipId'] is Map) {
      (j['cutDurationsByClipId'] as Map).forEach((k, v) {
        if (k != null && v is num) cutDur[k.toString()] = v.toDouble();
      });
    }
    final stylesMap = <String, LayerStyle>{};
    if (j['layerStyles'] is Map) {
      (j['layerStyles'] as Map).forEach((k, v) {
        if (v is Map) stylesMap[k.toString()] = LayerStyle.fromJson(JsonMap.from(v));
      });
    }
    final loadedClips = (j['clips'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => VideoClipItem.fromJson(JsonMap.from(e)))
        .where((c) => c.path.isNotEmpty && File(c.path).existsSync())
        .toList();
    return _SequenceData(
      id: (j['id'] ?? 'seq_${DateTime.now().microsecondsSinceEpoch}').toString(),
      name: (j['name'] ?? 'Sequence').toString(),
      clips: loadedClips,
      layers: (j['layers'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => ProjectFileService.layerFromJson(JsonMap.from(e)))
          .toList(),
      layerStyles: stylesMap,
      captions: (j['captions'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => CaptionItem.fromJson(JsonMap.from(e)))
          .toList(),
      rawCaptions: (j['rawCaptions'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => CaptionItem.fromJson(JsonMap.from(e)))
          .toList(),
      captionStyle: j['captionStyle'] is Map
          ? CaptionTrackStyle.fromJson(JsonMap.from(j['captionStyle'] as Map))
          : CaptionTrackStyle(),
      extraCaptionTracks: (j['extraCaptionTracks'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => CaptionTrackData.fromJson(JsonMap.from(e)))
          .toList(),
      activeCaptionTrackId: (j['activeCaptionTrackId'] ?? 'C1').toString(),
      maxWordsPerCaption:
          j['maxWordsPerCaption'] is num ? (j['maxWordsPerCaption'] as num).round() : 4,
      markers: (j['markers'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => TimelineMarker.fromJson(JsonMap.from(e)))
          .toList(),
      cutTransitionsByClipId: cutTr,
      cutDurationsByClipId: cutDur,
      activeSrtPath: j['activeSrtPath']?.toString(),
      aspectRatioMode: (j['aspectRatioMode'] ?? 'auto').toString(),
      aspectFitMode: (j['aspectFitMode'] ?? 'fit').toString(),
      autoDucking: j['autoDucking'] ?? true,
      fps: j['fps'] is num ? (j['fps'] as num).toDouble() : 30.0,
      videoAspectRatio: j['videoAspectRatio'] is num
          ? (j['videoAspectRatio'] as num).toDouble()
          : 16.0 / 9.0,
      resolutionBadge: (j['resolutionBadge'] ?? '').toString(),
      previewPath: j['previewPath']?.toString(),
      currentPos: Duration(
          milliseconds: j['currentPosMs'] is num
              ? (j['currentPosMs'] as num).round()
              : 0),
      totalDur: Duration(
          milliseconds: j['totalDurMs'] is num
              ? (j['totalDurMs'] as num).round()
              : 30000),
      brightness: j['brightness'] is num ? (j['brightness'] as num).toDouble() : 0.0,
      contrast: j['contrast'] is num ? (j['contrast'] as num).toDouble() : 1.0,
      saturation: j['saturation'] is num ? (j['saturation'] as num).toDouble() : 1.0,
      warmth: j['warmth'] is num ? (j['warmth'] as num).toDouble() : 0.0,
      vignette: j['vignette'] is num ? (j['vignette'] as num).toDouble() : 0.0,
      sharpen: j['sharpen'] is num ? (j['sharpen'] as num).toDouble() : 0.0,
      filmGrain: j['filmGrain'] is num ? (j['filmGrain'] as num).toDouble() : 0.0,
      softGlow: j['softGlow'] is num ? (j['softGlow'] as num).toDouble() : 0.0,
      rgbSplit: j['rgbSplit'] is num ? (j['rgbSplit'] as num).toDouble() : 0.0,
      activeVideoEffect: (j['activeVideoEffect'] ?? 'none').toString(),
      videoEffectIntensity: j['videoEffectIntensity'] is num
          ? (j['videoEffectIntensity'] as num).toDouble()
          : 0.80,
      selectedColorPreset:
          (j['selectedColorPreset'] ?? 'Default (Reset)').toString(),
      customLutPath: j['customLutPath']?.toString(),
      selectedBuiltInLutId: j['selectedBuiltInLutId']?.toString(),
      lutIntensity:
          j['lutIntensity'] is num ? (j['lutIntensity'] as num).toDouble() : 1.0,
      cinematicBarsEnabled: j['cinematicBarsEnabled'] == true,
      cinematicBarsRatio: j['cinematicBarsRatio'] is num
          ? (j['cinematicBarsRatio'] as num).toDouble()
          : 0.10,
      cinematicBarsFocus: j['cinematicBarsFocus'] is num
          ? (j['cinematicBarsFocus'] as num).toDouble()
          : 0.80,
      fadeInSec: j['fadeInSec'] is num ? (j['fadeInSec'] as num).toDouble() : 0.0,
      fadeOutSec: j['fadeOutSec'] is num ? (j['fadeOutSec'] as num).toDouble() : 0.0,
      fadeColor: (j['fadeColor'] ?? 'black').toString(),
    );
  }
}


class _CustomCaptionPreset {
  final String id;
  String name;
  CaptionTrackStyle style;

  _CustomCaptionPreset({
    required this.id,
    required this.name,
    required this.style,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'style': style.toJson(),
      };

  factory _CustomCaptionPreset.fromJson(Map<String, dynamic> j) =>
      _CustomCaptionPreset(
        id: (j['id'] ?? DateTime.now().microsecondsSinceEpoch.toString())
            .toString(),
        name: (j['name'] ?? 'Custom Preset').toString(),
        style: j['style'] is Map
            ? CaptionTrackStyle.fromJson(
                Map<String, dynamic>.from(j['style'] as Map),
              )
            : CaptionTrackStyle(),
      );
}

class _CustomColorGradePreset {
  final String id;
  String name;
  double brightness;
  double contrast;
  double saturation;
  double warmth;
  double vignette;
  double sharpen;
  double filmGrain;
  double softGlow;
  double rgbSplit;
  String? lutPath;
  String? builtInLutId;
  double lutIntensity;

  _CustomColorGradePreset({
    required this.id,
    required this.name,
    this.brightness = 0.0,
    this.contrast = 1.0,
    this.saturation = 1.0,
    this.warmth = 0.0,
    this.vignette = 0.0,
    this.sharpen = 0.0,
    this.filmGrain = 0.0,
    this.softGlow = 0.0,
    this.rgbSplit = 0.0,
    this.lutPath,
    this.builtInLutId,
    this.lutIntensity = 1.0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'brightness': brightness,
        'contrast': contrast,
        'saturation': saturation,
        'warmth': warmth,
        'vignette': vignette,
        'sharpen': sharpen,
        'filmGrain': filmGrain,
        'softGlow': softGlow,
        'rgbSplit': rgbSplit,
        'lutPath': lutPath,
        'builtInLutId': builtInLutId,
        'lutIntensity': lutIntensity,
      };

  factory _CustomColorGradePreset.fromJson(Map<String, dynamic> j) =>
      _CustomColorGradePreset(
        id: (j['id'] ?? DateTime.now().microsecondsSinceEpoch.toString())
            .toString(),
        name: (j['name'] ?? 'My Grade').toString(),
        brightness: ((j['brightness'] ?? 0.0) as num).toDouble(),
        contrast: ((j['contrast'] ?? 1.0) as num).toDouble(),
        saturation: ((j['saturation'] ?? 1.0) as num).toDouble(),
        warmth: ((j['warmth'] ?? 0.0) as num).toDouble(),
        vignette: ((j['vignette'] ?? 0.0) as num).toDouble(),
        sharpen: ((j['sharpen'] ?? 0.0) as num).toDouble(),
        filmGrain: ((j['filmGrain'] ?? 0.0) as num).toDouble(),
        softGlow: ((j['softGlow'] ?? 0.0) as num).toDouble(),
        rgbSplit: ((j['rgbSplit'] ?? 0.0) as num).toDouble(),
        lutPath: j['lutPath']?.toString(),
        builtInLutId: j['builtInLutId']?.toString(),
        lutIntensity: ((j['lutIntensity'] ?? 1.0) as num).toDouble(),
      );
}

class _ExportQueueJob {
  final String id;
  final String label;
  final String ratioMode;
  final String fitMode;
  final int? targetHeight;
  final bool exportInOutOnly;
  final bool cleanupAutoDocAssets;
  final double estimatedMb;
  String status; // 'pending', 'running', 'done', 'error', 'cancelled'
  double progress;
  String? outputPath;
  String? error;

  _ExportQueueJob({
    required this.id,
    required this.label,
    required this.ratioMode,
    required this.fitMode,
    required this.targetHeight,
    required this.exportInOutOnly,
    required this.estimatedMb,
    this.cleanupAutoDocAssets = false,
    this.status = 'pending',
    this.progress = 0.0,
    this.outputPath,
    this.error,
  });
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  final List<VideoClipItem> _clips = [];
  String? _selectedClipId;
  String _selectedClipTarget = 'video';

  final List<TimelineLayer> _layers = [];
  final Map<String, LayerStyle> _layerStyles = {};
  final Map<String, String> _layerFontFamilies = {};
  String? _selectedLayerId;

  // Isolated Project Media Pool (Resources Panel) & Smart Auto-Folders (Premiere Pro Style)
  static const List<String> _autoFolderOrder = [
    'Videos',
    'Auto B-Rolls',
    'Motion Graphics',
    'Audio & SFX',
    'Images & SRT',
    'Main Bin',
  ];
  final List<_MediaPoolItem> _mediaPool = [];
  final List<String> _bins = [
    'Videos',
    'Auto B-Rolls',
    'Motion Graphics',
    'Audio & SFX',
    'Images & SRT',
    'Main Bin',
  ];
  String _activeBinFilter = 'ALL';
  bool _resourceFolderView = true; // Root shows clean Auto-Folders vs Flat list
  bool _resourcesExpanded = false; // 1-Click Expand full top width (Premiere ~ style)
  String? _hoveredResourceId;
  final TextEditingController _resourceSearchController =
      TextEditingController();
  String _resourceSearchQuery = '';
  String _resourceKindFilter = 'all'; // all, video, audio, image, srt, sequence
  String _resourceSortBy = 'name'; // name, duration, size, kind
  bool _resourceSortAsc = true;
  String _resourceViewMode = 'list'; // list, grid
  double _resourceZoom = 0.35; // 0.0..1.0 scales row height or grid card size
  String? _selectedResourceId;
  final Set<String> _selectedResourceIds = {};

  // Timeline Clipboard for Ctrl+C / Ctrl+V & Ctrl+D Duplicate
  VideoClipItem? _copiedClip;
  AdvancedEffectsData? _copiedClipFx;
  TimelineLayer? _copiedLayer;
  LayerStyle? _copiedLayerStyle;
  AdvancedEffectsData? _copiedLayerFx;
  CaptionItem? _copiedCaption;
  double _resourcesPanelWidth = 360.0;
  double _inspectorPanelWidth = 365.0;
  final ScrollController _resourceVerticalScrollCtrl = ScrollController();
  final ScrollController _resourceHorizontalScrollCtrl = ScrollController();
  final TimelineController _timelineController = TimelineController();
  double? _timelineInSec;
  double? _timelineOutSec;

  // Non-Destructive C1 Captions Track & Timeline Markers
  final List<CaptionItem> _captions = [];
  final List<CaptionItem> _rawCaptions = [];
  final Set<String> _autoDocWorkspacePaths = {};
  bool _isDownloadingFonts = false;
  String? _selectedCaptionId;
  int _captionListRev = 0;
  final List<TimelineMarker> _markers = [];
  int _nestCounter = 1;
  CaptionTrackStyle _captionStyle = CaptionTrackStyle();
  String? _activeSrtPath;
  String? _loadedCaptionFontFamily;
  final List<CaptionTrackData> _extraCaptionTracks = [];
  String _activeCaptionTrackId = 'C1';
  final Map<String, String> _extraCaptionFontFamilies = {};
  final Map<String, String> _activeCaptionPresetByTrack = {};
  final List<_CustomCaptionPreset> _customCaptionPresets = [];
  bool _showCaptionFindReplace = false;
  bool _capFindCaseSensitive = false;
  bool _capFindWholeWord = false;
  bool _capFindAllTracks = false;
  bool _capFindFilterOnlyMatches = false;
  final TextEditingController _capFindController = TextEditingController();
  final TextEditingController _capReplaceController = TextEditingController();
  bool _showCaptionTimingShift = false;
  bool _capShiftAllTracks = false;
  bool _capCleanupAllTracks = false;
  bool _copiedTranscriptJustNow = false;
  bool _ytChaptersAutoIntro = true;
  bool _ytChaptersIncludeNotes = false;
  bool _copiedChaptersJustNow = false;
  final TextEditingController _capShiftController =
      TextEditingController(text: '0.25');
  String? _loadedTextFontFamily;

  final List<ProjectSnapshot> _undoStack = [];
  final List<ProjectSnapshot> _redoStack = [];
  ProjectSnapshot? _committedBaseline;
  String _committedSig = '';
  Timer? _historyCoalesceTimer;
  bool _isRestoringHistory = false;
  bool _hasPendingHistoryChange = false;

  bool _isProcessing = false;
  bool _isCaptioning = false;
  bool _isDragging = false;
  bool _batchMode = true;
  bool _autoDucking = true;
  bool _v1TrackVisible = true;
  bool _isFullScreen = false;
  bool _showImageStudio = false;
  bool _imageStudioMounted = false;
  bool _showResourcesPanel = true;
  bool _showStatusCard = false;
  Timer? _statusAutoHideTimer;
  String _lastAutoHideStatusKey = '';
  bool _statusManualPinned = false;
  final Set<String> _collapsedToolCards = {};
  String _gpuMode = 'cpu';

  double _progress = 0.0;
  int _selectedTab = 0;
  String? _outputFolder;
  String? _lastOutputPath;
  String? _previewPath;
  String _statusMessage = 'Ready.';

  late final AnimationController _spinCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );

  late final Player _player = Player();
  late final VideoController _videoController = VideoController(_player);
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;
  StreamSubscription<bool>? _playSub;
  StreamSubscription<bool>? _compSub;
  String? _playingClipId;
  bool _isSwitchingClip = false;
  int _clipSwitchGen = 0;
  DateTime _ignorePlayerPauseUntil = DateTime.fromMillisecondsSinceEpoch(0);

  Duration _currentPos = Duration.zero;
  final ValueNotifier<Duration> _playheadPosNotifier = ValueNotifier<Duration>(Duration.zero);
  Duration _totalDur = const Duration(seconds: 30);
  double _currentVideoFps = 30.0;
  double _videoAspectRatio = 16.0 / 9.0;
  String _aspectRatioMode = 'auto'; // auto, 16:9, 9:16, 1:1
  String _aspectFitMode = 'fit'; // fit (black bars), crop (fill), blur (reels bg)
  final List<_SequenceData> _sequences = [];
  int _activeSequenceIndex = 0;
  String _activeSequenceName = 'Sequence 01';
  int _sequenceCounter = 1;
  String _videoResolutionBadge = '';
  bool _isPlaying = false;
  double _previewPlaybackRate = 1.0;
  String _previewQuality = 'Full';
  DateTime _seekLockUntil = DateTime.fromMillisecondsSinceEpoch(0);
  int _lastPosUiMs = 0;
  Timer? _virtualPlayTimer;
  Stopwatch? _virtualPlayWatch;
  double _virtualPlayStartSec = 0.0;
  int _projectResetToken = 0;
  int _activeTaskToken = 0;
  bool _isCancellingTask = false;
  String _safeZoneMode = 'off'; // 'off', 'reels', 'youtube', 'thirds'
  final List<_ExportQueueJob> _exportQueue = [];
  bool _isRunningExportQueue = false;
  Stopwatch? _exportStopwatch;
  double _volume = 100.0;
  double _lastVolume = 100.0;
  double _pixelsPerSecond = 24.0;
  double _timelineHeightFraction = 0.36;

  final _propTextController = TextEditingController();
  final _startController = TextEditingController(text: '00:00:00');
  final _endController = TextEditingController(text: '00:00:10');
  final _cutStartController = TextEditingController(text: '00:00:05');
  final _cutEndController = TextEditingController(text: '00:00:10');
  final _splitController = TextEditingController(text: '60');
  final _frameTimeController = TextEditingController(text: '00:00:05');

  String _selectedTransition = 'dissolve';
  double _transitionDuration = 1.0;
  String _defaultTransitionId = 'dissolve';
  double _defaultTransitionDuration = 1.0;
  String? _selectedCutClipId;
  String _transitionCategory = 'all'; // all, fades, slides, wipes, zoom, creative
  bool _isDraggingTransition = false;
  final Map<String, String> _cutTransitionsByClipId = {};
  final Map<String, double> _cutDurationsByClipId = {};
  final Map<String, String> _transitionSeamFrameCache = {};
  final Set<String> _transitionSeamFrameLoading = {};
  final Map<String, ({List<String> frames, double fps, String sig})>
      _v2OverlayPreviewCache = {};
  final Set<String> _v2OverlayPreviewLoading = {};
  final Set<String> _v2OverlayPreviewFailed = {};
  final List<({TimelineLayer layer, AdvancedEffectsData fx, String sig, String loadKey})>
      _v2OverlayPreviewQueue = [];
  int _v2OverlayPreviewActiveWorkers = 0;
  final Map<String, ({Player player, VideoController controller, String path})>
      _v2VideoPlayers = {};
  final Map<String, int> _v2VideoLastSyncMs = {};
  final Map<String, _AudioLayerPlayerEntry> _audioLayerPlayers = {};
  final Map<String, int> _audioLayerLastSyncMs = {};
  int _lastAudioSyncTickMs = 0;

  final _textController = TextEditingController(text: 'FFmpeg Studio');
  String _textPosition = 'bottom';
  String _textColor = '#FFFFFF';
  double _textSize = 48;
  String _selectedFontName = 'Arial';
  String? _customFontPath;
  String _textAlign = 'center';
  String _textCase = 'normal';
  double _letterSpacing = 0.0;
  double _lineSpacing = 1.2;
  double _textBgOpacity = 0.55;
  bool _textIsBold = true;
  bool _textHasStroke = false;
  String _textStrokeColor = '#000000';
  double _textStrokeWidth = 2.0;

  String _whisperLang = 'auto';
  String _whisperModel = 'small';
  int _maxWordsPerCaption = 4;
  String _karaokeHighlightColor = '#06B6D4';

  bool _geminiProofread = false;
  bool _autoEmojis = false;
  String _autoEmojiDensity = 'every'; // 'low', 'medium', 'every'
  final TextEditingController _geminiKeyController =
      TextEditingController(text: AiToolsService.geminiApiKey);

  String _selectedColorPreset = 'Default (Reset)';
  double _brightness = 0.0;
  double _contrast = 1.0;
  double _saturation = 1.0;
  double _colorWarmth = 0.0;
  double _colorVignette = 0.0;
  double _colorSharpen = 0.0;
  bool _colorBeforeAfter = false;
  bool _colorSplitScreen = false;
  double _colorSplitPos = 0.50;
  bool _isAutoAnalyzingColor = false;
  String? _autoColorDiagnosis;
  final List<_CustomColorGradePreset> _customColorPresets = [];
  String? _activeCustomColorPresetId;
  double _filmGrain = 0.0;
  double _softGlow = 0.0;
  double _rgbSplit = 0.0;
  String _activeVideoEffect = 'none';
  double _videoEffectIntensity = 0.80;
  double _fadeInSec = 0.0;
  double _fadeOutSec = 0.0;
  String _fadeColor = 'black'; // 'black' or 'white'
  double _punchZoomIntervalSec = 8.0;
  double _punchZoomPercent = 12.0;
  bool _punchZoomSmooth = false;
  bool _cinematicBarsEnabled = false;
  double _cinematicBarsRatio = 0.10;
  double _cinematicBarsFocus = 0.80; // +0.80 = Headroom Safe (+1.0 = Full Head Safe, 0.0 = Center, -1.0 = Bottom)
  double _silenceThresholdDb = -35.0;
  double _silenceMinDurSec = 0.60;
  String? _customLutPath;
  String? _selectedBuiltInLutId;
  List<double>? _activeLutPreviewMatrix;
  double _lutIntensity = 1.0;
  String _kenBurnsMode = 'zoom_in';
  double _kenBurnsAmount = 15.0;
  double _kenBurnsImageDurSec = 5.0;
  double _freezeHoldSec = 2.0;

  double _selectedSpeed = 2.0;
  int _selectedHeight = 720;
  String _selectedRotate = '90_cw';
  String _stabilizeStrength = 'medium'; // 'light', 'medium', 'strong', 'tripod'
  String _stabilizeBorders = 'zoom'; // 'zoom', 'keep'
  bool _stabilizeReplaceClip = true;
  String _selectedAudioFormat = 'mp3';
  double _selectedVolume = 2.0;
  int _compressCrf = 28;
  String _targetFormat = 'mp4';
  String _selectedExportPreset = 'youtube_1080p';

  bool _isTextWatermark = false;
  String? _watermarkPath;
  String _watermarkPosition = 'bottom_right';
  double _logoWidth = 150;
  final _wmTextController = TextEditingController(text: '© My Channel');
  double _wmTextSize = 36;
  double _wmOpacity = 0.6;
  String _wmTextColor = '#FFFFFF';

  String? _replaceAudioPath;
  final Set<String> _spectrumAnalysisRequested = {};
  bool _proxyModeEnabled = false;
  final Map<String, String> _proxyOriginalByClipId = {};
  final Map<String, String> _proxyPathByClipId = {};

  bool get _isAnyBusy => _isProcessing || _isCaptioning || _isDownloadingFonts;

  double get _effectivePreviewRatio {
    switch (_aspectRatioMode) {
      case '16:9':
        return 16.0 / 9.0;
      case '9:16':
        return 9.0 / 16.0;
      case '1:1':
        return 1.0;
      default:
        return _videoAspectRatio;
    }
  }

  bool get _isAudioOnlyPreview {
    if (_clips.isNotEmpty || _previewPath == null) return false;
    final ext = p.extension(_previewPath!).toLowerCase();
    return const {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac'}
        .contains(ext);
  }

  bool get _hasTimelineContent =>
      _clips.isNotEmpty ||
      _layers.any((l) => l.type != 'empty_video' && l.type != 'empty_audio') ||
      _captions.isNotEmpty ||
      _extraCaptionTracks.any((t) => t.captions.isNotEmpty);

  bool _isImagePath(String path) => FFmpegService.isImageFile(path);

  bool _isImageClip(VideoClipItem clip) => FFmpegService.isImageFile(clip.path);

  bool _isBlackVideoClip(VideoClipItem clip) {
    final lower = p.basename(clip.path).toLowerCase();
    return lower.startsWith('black_video_') ||
        lower.startsWith('color_matte_') ||
        clip.name.toLowerCase().startsWith('black video');
  }

  /// Smart Ken Burns target:
  /// 1) If an Image Layer is selected -> animate that Image!
  /// 2) If there is NO real video clip (empty V1 or only a Black Video canvas) and an Image Layer exists -> animate that Image!
  /// 3) Otherwise -> returns null so Ken Burns targets the selected V1 Video Clip.
  TimelineLayer? get _activeKenBurnsImageLayer {
    final sel = _selectedLayer;
    if (sel != null && sel.type == 'image' && File(sel.content).existsSync()) {
      return sel;
    }
    final activeClip = _activePreviewClip;
    final onlyBlackOrEmpty =
        activeClip == null || _isBlackVideoClip(activeClip);
    if (onlyBlackOrEmpty) {
      for (final l in _layers.reversed) {
        if (l.type == 'image' && File(l.content).existsSync()) {
          return l;
        }
      }
    }
    return null;
  }

  void _syncSpinner() {
    if (_isAnyBusy) {
      if (!_spinCtrl.isAnimating) _spinCtrl.repeat();
    } else {
      if (_spinCtrl.isAnimating) {
        _spinCtrl.stop();
        _spinCtrl.reset();
      }
    }
  }

  Future<String?> _registerLocalFont(String fontPath) async {
    try {
      final file = File(fontPath);
      if (!file.existsSync()) return null;
      final bytes = await file.readAsBytes();
      final familyName = 'custom_font_${DateTime.now().microsecondsSinceEpoch}';
      final loader = FontLoader(familyName)
        ..addFont(Future.value(ByteData.view(bytes.buffer)));
      await loader.load();
      return familyName;
    } catch (e) {
      _setStatus('Font load error: $e');
      return null;
    }
  }

  CaptionTrackData? _findExtraCaptionTrack(String trackId) {
    for (final t in _extraCaptionTracks) {
      if (t.id == trackId) return t;
    }
    return null;
  }

  CaptionTrackData? get _activeExtraCaptionTrack =>
      _activeCaptionTrackId == 'C1'
          ? null
          : _findExtraCaptionTrack(_activeCaptionTrackId);

  List<CaptionItem> get _editingCaptions =>
      _activeExtraCaptionTrack?.captions ?? _captions;

  List<CaptionItem> get _editingRawCaptions =>
      _activeExtraCaptionTrack?.rawCaptions ?? _rawCaptions;

  CaptionTrackStyle get _editingCaptionStyle =>
      _activeExtraCaptionTrack?.style ?? _captionStyle;

  String? get _editingCaptionFontFamily => _activeCaptionTrackId == 'C1'
      ? _loadedCaptionFontFamily
      : _extraCaptionFontFamilies[_activeCaptionTrackId];

  String get _editingCaptionLang =>
      _activeExtraCaptionTrack?.languageCode ?? _whisperLang;

  int get _editingMaxWords =>
      _activeExtraCaptionTrack?.maxWordsPerLine ?? _maxWordsPerCaption;

  Color _captionTrackColor(String trackId) {
    if (trackId == 'C3') return const Color(0xFFF472B6);
    if (trackId == 'C2') return const Color(0xFF22D3EE);
    return const Color(0xFFFACC15);
  }

  Future<void> _syncCaptionFontPreview({String? trackId}) async {
    Future<void> loadFor(String tid, CaptionTrackStyle st) async {
      final fPath = st.customFontPath ??
          StudioFontManager.resolvePath(st.fontPresetName);
      if (fPath == null || fPath.isEmpty) return;
      final fam = await StudioFontManager.loadFontFamily(fPath);
      if (mounted && fam != null) {
        setState(() {
          if (tid == 'C1') {
            _loadedCaptionFontFamily = fam;
          } else {
            _extraCaptionFontFamilies[tid] = fam;
          }
        });
      }
    }

    if (trackId == null || trackId == 'C1') {
      await loadFor('C1', _captionStyle);
    }
    for (final t in _extraCaptionTracks) {
      if (trackId == null || trackId == t.id) {
        await loadFor(t.id, t.style);
      }
    }
  }

  Future<void> _syncTextFontPreview({TimelineLayer? layer}) async {
    final fPath = layer?.fontPath ??
        _customFontPath ??
        StudioFontManager.resolvePath(_selectedFontName);
    if (fPath == null || fPath.isEmpty) return;
    final fam = await StudioFontManager.loadFontFamily(fPath);
    if (mounted && fam != null) {
      setState(() {
        if (layer != null) {
          _layerFontFamilies[layer.id] = fam;
        } else {
          _loadedTextFontFamily = fam;
          final sel = _selectedLayer;
          if (sel != null && sel.type == 'text') {
            _layerFontFamilies[sel.id] = fam;
          }
        }
      });
    }
  }

  Future<void> _loadCustomCaptionFont(String fontPath) async {
    final fam = await StudioFontManager.loadFontFamily(fontPath) ??
        await _registerLocalFont(fontPath);
    if (fam != null && mounted) {
      final tid = _activeCaptionTrackId;
      final st = _editingCaptionStyle;
      _pushHistory();
      setState(() {
        st.customFontPath = fontPath;
        st.fontPresetName = StudioFontManager.displayNameForPath(fontPath);
        if (tid == 'C1') {
          _loadedCaptionFontFamily = fam;
        } else {
          _extraCaptionFontFamilies[tid] = fam;
        }
        _statusMessage = '$tid font loaded: ${p.basename(fontPath)}';
      });
    }
  }

  Future<void> _loadCustomTextFont(String fontPath) async {
    final fam = await StudioFontManager.loadFontFamily(fontPath) ??
        await _registerLocalFont(fontPath);
    if (fam != null && mounted) {
      _pushHistory();
      setState(() {
        _customFontPath = fontPath;
        _selectedFontName = StudioFontManager.displayNameForPath(fontPath);
        _loadedTextFontFamily = fam;
        final sel = _selectedLayer;
        if (sel != null && sel.type == 'text') {
          sel.fontPath = fontPath;
          _layerFontFamilies[sel.id] = fam;
        }
        _statusMessage = 'Text font loaded: ${p.basename(fontPath)}';
      });
    }
  }

  Future<void> _openCaptionFontPicker() async {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final st = _editingCaptionStyle;
    final lang = _editingCaptionLang;
    final initialCat = st.isRtl
        ? 'urdu'
        : (AiToolsService.isDevanagariLanguage(lang) ? 'hindi' : 'all');
    final picked = await showStudioFontPickerDialog(
      context,
      currentFontName: st.fontPresetName,
      currentFontPath:
          st.customFontPath ?? StudioFontManager.resolvePath(st.fontPresetName),
      initialCategory: initialCat,
      onPickCustomTtf: () => _pickSingleFile(
        FileType.custom,
        ['ttf', 'otf'],
        (path) => _loadCustomCaptionFont(path),
      ),
    );
    if (picked == null || picked.localPath == null) return;
    final fam = await StudioFontManager.loadFontFamily(picked.localPath);
    if (!mounted) return;
    _pushHistory();
    setState(() {
      st.fontPresetName = picked.name;
      st.customFontPath = picked.localPath;
      if (tid == 'C1') {
        _loadedCaptionFontFamily = fam;
      } else if (fam != null) {
        _extraCaptionFontFamilies[tid] = fam;
      }
      _statusMessage = '$tid font: ${picked.name} (Live Preview Ready)';
    });
  }

  Future<String?> _pickLanguageDialog({
    String? currentCode,
    String title = 'Caption Language',
    bool excludeAuto = false,
  }) async {
    final th = StudioTheme.current;
    final searchCtrl = TextEditingController();
    String query = '';
    String tab = 'popular'; // 'popular', 'regional', 'roman', 'all'
    final activeCode = currentCode ?? _editingCaptionLang;

    final picked = await showDialog<String?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final entries = AiToolsService.supportedLanguages.entries
              .where((e) => !excludeAuto || e.key != 'auto')
              .toList();
          final q = query.trim().toLowerCase();

          final filtered = entries.where((e) {
            if (q.isNotEmpty) {
              return e.key.toLowerCase().contains(q) ||
                  e.value.toLowerCase().contains(q);
            }
            if (tab == 'popular') {
              return AiToolsService.popularLanguageCodes.contains(e.key);
            }
            if (tab == 'regional') {
              return AiToolsService.regionalLanguageCodes.contains(e.key);
            }
            if (tab == 'roman') {
              return AiToolsService.isRomanMode(e.key);
            }
            return true;
          }).toList();

          return AlertDialog(
            backgroundColor: th.bgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: th.borderStrong),
            ),
            titlePadding: const EdgeInsets.fromLTRB(16, 13, 12, 8),
            contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            title: Row(
              children: [
                Icon(Icons.translate_rounded, size: 18, color: th.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$title (${entries.length} Modes)',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: th.textPrimary,
                        ),
                      ),
                      Text(
                        'All 99 Whisper Languages + Saraiki, Pashto, Sindhi, Punjabi, Bengali, Marathi & Roman Modes',
                        style: TextStyle(fontSize: 11.0, color: th.textMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.pop(ctx, null),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
            content: SizedBox(
              width: 470,
              height: 440,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 32,
                    child: TextField(
                      controller: searchCtrl,
                      autofocus: true,
                      style: const TextStyle(fontSize: 11.5, color: Colors.white),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: th.bgInput,
                        hintText:
                            'Search language (e.g. Saraiki, Pashto, Sindhi, Roman, Bengali, Japanese)...',
                        hintStyle: const TextStyle(
                            fontSize: 11.5, color: Colors.white38),
                        prefixIcon: const Icon(Icons.search_rounded,
                            size: 16, color: Colors.white54),
                        suffixIcon: query.isNotEmpty
                            ? IconButton(
                                tooltip: 'Clear search',
                                padding: EdgeInsets.zero,
                                icon: const Icon(Icons.close_rounded, size: 15),
                                onPressed: () {
                                  searchCtrl.clear();
                                  setDialogState(() => query = '');
                                },
                              )
                            : null,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(7),
                          borderSide: BorderSide(color: th.border),
                        ),
                      ),
                      onChanged: (v) => setDialogState(() => query = v),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final opt in const [
                        (id: 'popular', label: 'Popular'),
                        (id: 'regional', label: 'Regional (South Asia)'),
                        (id: 'roman', label: 'Roman (ABC)'),
                        (id: 'all', label: 'All 99+'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: InkWell(
                            onTap: () => setDialogState(() => tab = opt.id),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4.5),
                              decoration: BoxDecoration(
                                color: tab == opt.id
                                    ? th.accent.withAlpha(36)
                                    : th.bgInput,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: tab == opt.id ? th.accent : th.border,
                                  width: tab == opt.id ? 1.2 : 0.9,
                                ),
                              ),
                              child: Text(
                                opt.label,
                                style: TextStyle(
                                  fontSize: 11.0,
                                  fontWeight: tab == opt.id
                                      ? FontWeight.bold
                                      : FontWeight.w500,
                                  color: tab == opt.id
                                      ? th.accentSoft
                                      : th.textMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Text(
                              'No language matches "$query"',
                              style: TextStyle(
                                  fontSize: 11.5, color: th.textMuted),
                            ),
                          )
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (c, i) {
                              final item = filtered[i];
                              final isSel = item.key == activeCode;
                              final isRoman =
                                  AiToolsService.isRomanMode(item.key);
                              final isRtl =
                                  AiToolsService.isRtlLanguage(item.key);
                              return Container(
                                margin: const EdgeInsets.only(bottom: 4),
                                decoration: BoxDecoration(
                                  color: isSel
                                      ? th.accent.withAlpha(28)
                                      : th.bgInput,
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(
                                    color: isSel ? th.accent : th.border,
                                    width: isSel ? 1.3 : 0.85,
                                  ),
                                ),
                                child: InkWell(
                                  onTap: () => Navigator.pop(ctx, item.key),
                                  borderRadius: BorderRadius.circular(7),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 7),
                                    child: Row(
                                      children: [
                                        if (isSel) ...[
                                          Icon(Icons.check_circle_rounded,
                                              size: 13.5, color: th.accent),
                                          const SizedBox(width: 6),
                                        ],
                                        Expanded(
                                          child: Text(
                                            item.value,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: isSel
                                                  ? FontWeight.bold
                                                  : FontWeight.w500,
                                              color: th.textPrimary,
                                            ),
                                          ),
                                        ),
                                        if (isRoman)
                                          Container(
                                            margin:
                                                const EdgeInsets.only(right: 5),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 5, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF06B6D4)
                                                  .withAlpha(32),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: const Text(
                                              'ROMAN',
                                              style: TextStyle(
                                                fontSize: 11.0,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF22D3EE),
                                              ),
                                            ),
                                          ),
                                        if (isRtl)
                                          Container(
                                            margin:
                                                const EdgeInsets.only(right: 5),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 5, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF22C55E)
                                                  .withAlpha(32),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: const Text(
                                              'RTL',
                                              style: TextStyle(
                                                fontSize: 11.0,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF4ADE80),
                                              ),
                                            ),
                                          ),
                                        Text(
                                          item.key,
                                          style: TextStyle(
                                            fontSize: 11.0,
                                            fontFamily: 'Consolas',
                                            color: th.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    searchCtrl.dispose();
    return picked;
  }

  void _applySmartFontForLanguage(CaptionTrackStyle st, String langCode) {
    final isRtl = AiToolsService.isRtlLanguage(langCode);
    st.isRtl = isRtl;
    if (isRtl) {
      final nastaliq = StudioFontManager.resolvePath('Noto Nastaliq Urdu');
      final amiri = StudioFontManager.resolvePath('Amiri Bold (Urdu/Arabic)');
      final preferred = (langCode == 'ar' || langCode == 'ps')
          ? (amiri ?? nastaliq)
          : (nastaliq ?? amiri);
      st.fontPresetName = preferred != null
          ? StudioFontManager.displayNameForPath(preferred)
          : 'Tahoma (Urdu/Arabic)';
      st.customFontPath = preferred;
    } else if (AiToolsService.isGurmukhiLanguage(langCode)) {
      // Auto-select Windows Gurmukhi-capable font (Nirmala UI / Raavi) so Indian Punjabi (ਪੰਜਾਬੀ) renders cleanly
      const gurmukhiCandidates = [
        (name: 'Nirmala UI Bold', path: r'C:\Windows\Fonts\NirmalaB.ttf'),
        (name: 'Nirmala UI', path: r'C:\Windows\Fonts\Nirmala.ttf'),
        (name: 'Raavi Bold (Punjabi)', path: r'C:\Windows\Fonts\raavib.ttf'),
        (name: 'Raavi (Punjabi)', path: r'C:\Windows\Fonts\raavi.ttf'),
      ];
      String? foundPath;
      String foundName = 'Nirmala UI';
      for (final cand in gurmukhiCandidates) {
        if (File(cand.path).existsSync()) {
          foundPath = cand.path;
          foundName = cand.name;
          break;
        }
      }
      st.fontPresetName = foundName;
      st.customFontPath = foundPath;
    } else if (AiToolsService.isDevanagariLanguage(langCode)) {
      final dev = StudioFontManager.resolvePath('Noto Sans Devanagari Bold');
      st.fontPresetName =
          dev != null ? 'Noto Sans Devanagari Bold' : 'Tahoma (Urdu/Arabic)';
      st.customFontPath = dev;
    } else {
      final mont = StudioFontManager.resolvePath('Montserrat Bold') ??
          StudioFontManager.resolvePath('Poppins ExtraBold (CapCut)');
      if (mont != null) {
        st.fontPresetName = StudioFontManager.displayNameForPath(mont);
        st.customFontPath = mont;
      } else {
        st.fontPresetName = 'Arial Bold';
        st.customFontPath = StudioFontManager.resolvePath('Arial Bold');
      }
    }
  }


  /// Picks the first locally available font from a preferred cascade (Pro Pack -> Windows System)
  void _applyPresetFontCascade(
    CaptionTrackStyle st,
    List<String> preferredFonts, {
    String fallbackName = 'Arial Bold',
  }) {
    for (final name in preferredFonts) {
      final resolved = StudioFontManager.resolvePath(name);
      if (resolved != null && resolved.isNotEmpty) {
        st.fontPresetName = name;
        st.customFontPath = resolved;
        return;
      }
    }
    st.fontPresetName = fallbackName;
    st.customFontPath = StudioFontManager.resolvePath(fallbackName);
  }

  /// 1-Click Viral Caption Style Presets (Hormozi, CapCut Neon, Urdu Nastaleeq Box,
  /// Cinematic Dual, MrBeast Pop, Highlight Pill, Glitch Tech, Minimal Clean)
  Future<void> _applyViralCaptionPreset(String presetId) async {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final st = _editingCaptionStyle;
    final lang = _editingCaptionLang;

    _pushHistory();
    String appliedLabel = presetId;
    bool styleAllDual = false;

    setState(() {
      _activeCaptionPresetByTrack[tid] = presetId;
      st.isItalic = false;
      st.hasShadow = presetId != 'podcast_pill';
      st.shadowColorHex = '#000000';
      st.shadowOpacity = 0.82;
      st.shadowBlur = 4.5;
      st.shadowDistance = 3.0;

      switch (presetId) {
        case 'hormozi':
          appliedLabel = 'Hormozi Viral';
          _applyPresetFontCascade(st, [
            if (st.isRtl) 'Cairo Black (Modern Arabic)',
            'Montserrat Black (Hormozi)',
            'Montserrat Bold',
            'Impact',
            'Arial Bold',
          ]);
          st.animationTemplate = 'word_pop';
          st.textColorHex = '#FFFFFF';
          st.karaokeHighlightColorHex = '#22C55E';
          st.isBold = true;
          st.hasStroke = true;
          st.strokeColorHex = '#000000';
          st.strokeWidth = 4.2;
          st.hasBackgroundBox = false;
          st.bgOpacity = 0.0;
          st.fontSize = 42.0;
          st.xPosition = 0.50;
          st.yPosition = 0.78;
          if (tid == 'C1') _karaokeHighlightColor = '#22C55E';
          break;

        case 'capcut_neon':
          appliedLabel = 'CapCut Neon';
          _applyPresetFontCascade(st, [
            if (st.isRtl) 'Tajawal Bold',
            'Poppins ExtraBold (CapCut)',
            'Rubik Black (Rounded Bold)',
            'Arial Bold',
          ]);
          st.animationTemplate = 'word_glow';
          st.textColorHex = '#FFFFFF';
          st.karaokeHighlightColorHex = '#06B6D4';
          st.isBold = true;
          st.hasStroke = true;
          st.strokeColorHex = '#000000';
          st.strokeWidth = 2.4;
          st.hasBackgroundBox = false;
          st.bgOpacity = 0.0;
          st.fontSize = 38.0;
          st.xPosition = 0.50;
          st.yPosition = 0.82;
          if (tid == 'C1') _karaokeHighlightColor = '#06B6D4';
          break;

        case 'urdu_nastaleeq':
          appliedLabel = 'Urdu Nastaleeq Box';
          _applyPresetFontCascade(
            st,
            [
              'Noto Nastaliq Urdu',
              'Gulzar (Urdu Nastaleeq)',
              'Amiri Bold (Urdu/Arabic)',
              'Tahoma (Urdu/Arabic)',
            ],
            fallbackName: 'Tahoma (Urdu/Arabic)',
          );
          st.isRtl = true;
          st.animationTemplate = 'karaoke';
          st.textColorHex = '#FFFFFF';
          st.karaokeHighlightColorHex = '#FACC15';
          st.isBold = true;
          st.hasStroke = true;
          st.strokeColorHex = '#000000';
          st.strokeWidth = 2.0;
          st.hasBackgroundBox = true;
          st.bgColorHex = '#000000';
          st.bgOpacity = 0.74;
          st.fontSize = 34.0;
          st.xPosition = 0.50;
          st.yPosition = 0.84;
          if (tid == 'C1') _karaokeHighlightColor = '#FACC15';
          break;

        case 'cinematic_dual':
          appliedLabel = 'Cinematic Dual';
          styleAllDual = true;
          // Primary C1: Clean Documentary / Netflix bottom subtitle
          final c1Rtl =
              _captionStyle.isRtl || AiToolsService.isRtlLanguage(_whisperLang);
          _captionStyle.isRtl = c1Rtl;
          _applyPresetFontCascade(
            _captionStyle,
            c1Rtl
                ? [
                    'Noto Nastaliq Urdu',
                    'Amiri Bold (Urdu/Arabic)',
                    'Tahoma (Urdu/Arabic)',
                  ]
                : [
                    'Inter Bold (Clean UI)',
                    'Cinzel Bold (Movie Trailer)',
                    'Montserrat Bold',
                    'Segoe UI',
                  ],
            fallbackName: c1Rtl ? 'Tahoma (Urdu/Arabic)' : 'Arial Bold',
          );
          _captionStyle.animationTemplate = 'fade';
          _captionStyle.textColorHex = '#FFFFFF';
          _captionStyle.karaokeHighlightColorHex = '#FDE047';
          _captionStyle.isBold = true;
          _captionStyle.hasStroke = true;
          _captionStyle.strokeColorHex = '#000000';
          _captionStyle.strokeWidth = 1.6;
          _captionStyle.hasBackgroundBox = true;
          _captionStyle.bgColorHex = '#000000';
          _captionStyle.bgOpacity = 0.52;
          _captionStyle.fontSize = 30.0;
          _captionStyle.xPosition = 0.50;
          _captionStyle.yPosition = 0.87;
          _activeCaptionPresetByTrack['C1'] = 'cinematic_dual';

          // Secondary C2 & C3 (if active): Auto-stacked non-overlapping Cinema layout!
          for (final extra in _extraCaptionTracks) {
            final isC3 = extra.id == 'C3';
            final eRtl = extra.style.isRtl ||
                AiToolsService.isRtlLanguage(extra.languageCode);
            extra.style.isRtl = eRtl;
            _applyPresetFontCascade(
              extra.style,
              eRtl
                  ? [
                      'Amiri Bold (Urdu/Arabic)',
                      'Noto Nastaliq Urdu',
                      'Tahoma (Urdu/Arabic)',
                    ]
                  : [
                      'Inter Bold (Clean UI)',
                      'Montserrat Bold',
                      'Arial Bold',
                    ],
              fallbackName: eRtl ? 'Tahoma (Urdu/Arabic)' : 'Arial Bold',
            );
            extra.style.animationTemplate = 'fade';
            extra.style.textColorHex = isC3 ? '#BAE6FD' : '#FDE047';
            extra.style.karaokeHighlightColorHex =
                isC3 ? '#38BDF8' : '#FFFFFF';
            extra.style.isBold = true;
            extra.style.hasStroke = true;
            extra.style.strokeColorHex = '#000000';
            extra.style.strokeWidth = 1.5;
            extra.style.hasBackgroundBox = true;
            extra.style.bgColorHex = '#000000';
            extra.style.bgOpacity = 0.55;
            extra.style.fontSize = isC3 ? 22.0 : 24.0;
            extra.style.xPosition = 0.50;
            extra.style.yPosition = isC3 ? 0.12 : 0.74;
            _activeCaptionPresetByTrack[extra.id] = 'cinematic_dual';
          }
          break;

        case 'mrbeast_pop':
          appliedLabel = 'MrBeast Pop';
          _applyPresetFontCascade(st, [
            if (st.isRtl) 'Cairo Black (Modern Arabic)',
            'Luckiest Guy (MrBeast Style)',
            'Anton (Thumbnail / Reels)',
            'Bangers (Comic Viral)',
            'Impact',
          ]);
          st.animationTemplate = 'word_box';
          st.textColorHex = '#FACC15';
          st.karaokeHighlightColorHex = '#EF4444';
          st.isBold = true;
          st.hasStroke = true;
          st.strokeColorHex = '#000000';
          st.strokeWidth = 4.5;
          st.hasBackgroundBox = false;
          st.bgOpacity = 0.0;
          st.fontSize = 44.0;
          st.xPosition = 0.50;
          st.yPosition = 0.74;
          if (tid == 'C1') _karaokeHighlightColor = '#EF4444';
          break;

        case 'podcast_pill':
          appliedLabel = 'Highlight Pill';
          _applyPresetFontCascade(st, [
            if (st.isRtl) 'Tajawal Bold',
            'Montserrat Bold',
            'Poppins ExtraBold (CapCut)',
            'Arial Bold',
          ]);
          st.animationTemplate = 'highlight_pill';
          st.textColorHex = '#0B1120';
          st.karaokeHighlightColorHex = '#FACC15';
          st.isBold = true;
          st.hasStroke = false;
          st.strokeWidth = 0.0;
          st.hasBackgroundBox = true;
          st.bgColorHex = '#FACC15';
          st.bgOpacity = 0.95;
          st.fontSize = 32.0;
          st.xPosition = 0.50;
          st.yPosition = 0.84;
          break;

        case 'glitch_tech':
          appliedLabel = 'Glitch Tech';
          _applyPresetFontCascade(st, [
            if (st.isRtl) 'Reem Kufi Bold',
            'Orbitron Bold (Sci-Fi)',
            'Space Grotesk Bold',
            'Montserrat Bold',
          ]);
          st.animationTemplate = 'glitch_flicker';
          st.textColorHex = '#E0F2FE';
          st.karaokeHighlightColorHex = '#EC4899';
          st.isBold = true;
          st.hasStroke = true;
          st.strokeColorHex = '#000000';
          st.strokeWidth = 2.5;
          st.hasBackgroundBox = true;
          st.bgColorHex = '#090E1A';
          st.bgOpacity = 0.65;
          st.fontSize = 34.0;
          st.xPosition = 0.50;
          st.yPosition = 0.82;
          if (tid == 'C1') _karaokeHighlightColor = '#EC4899';
          break;

        case 'minimal_clean':
        default:
          appliedLabel = 'Minimal Clean';
          final isRtl = st.isRtl || AiToolsService.isRtlLanguage(lang);
          _applyPresetFontCascade(
            st,
            isRtl
                ? ['Tajawal Bold', 'Amiri Bold (Urdu/Arabic)', 'Tahoma (Urdu/Arabic)']
                : ['Inter Bold (Clean UI)', 'Montserrat Bold', 'Segoe UI'],
          );
          st.animationTemplate = 'slide_up';
          st.textColorHex = '#FFFFFF';
          st.karaokeHighlightColorHex = '#38BDF8';
          st.isBold = true;
          st.hasStroke = true;
          st.strokeColorHex = '#000000';
          st.strokeWidth = 1.8;
          st.hasBackgroundBox = false;
          st.bgOpacity = 0.0;
          st.fontSize = 30.0;
          st.xPosition = 0.50;
          st.yPosition = 0.86;
          break;
      }

      final dualHint = (presetId == 'cinematic_dual' &&
              _extraCaptionTracks.isEmpty)
          ? ' (add +C2 to auto-stack dual languages!)'
          : '';
      final fontPackHint = !StudioFontManager.isProPackFullyDownloaded
          ? ' • Tip: Download Pro Font Pack for exact viral fonts'
          : '';
      _statusMessage =
          'Applied "$appliedLabel" preset to ${styleAllDual && _extraCaptionTracks.isNotEmpty ? "C1+${_extraCaptionTracks.map((t) => t.id).join("+")}" : tid}$dualHint$fontPackHint';
      _showStatusCard = true;
    });

    await _syncCaptionFontPreview(trackId: styleAllDual ? null : tid);
  }


  String get _customCaptionPresetsFilePath {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = p.join(appData, 'FFmpegStudioPro');
    Directory(dir).createSync(recursive: true);
    return p.join(dir, 'custom_caption_presets.json');
  }

  void _loadCustomCaptionPresets() {
    try {
      final f = File(_customCaptionPresetsFilePath);
      if (!f.existsSync()) return;
      final decoded = jsonDecode(f.readAsStringSync(encoding: utf8));
      if (decoded is List) {
        final loaded = <_CustomCaptionPreset>[];
        for (final item in decoded) {
          if (item is Map) {
            loaded.add(_CustomCaptionPreset.fromJson(
                Map<String, dynamic>.from(item)));
          }
        }
        if (mounted) {
          setState(() {
            _customCaptionPresets
              ..clear()
              ..addAll(loaded);
          });
        } else {
          _customCaptionPresets
            ..clear()
            ..addAll(loaded);
        }
      }
    } catch (_) {}
  }

  void _persistCustomCaptionPresets() {
    try {
      final f = File(_customCaptionPresetsFilePath);
      f.writeAsStringSync(
        const JsonEncoder.withIndent('  ')
            .convert(_customCaptionPresets.map((e) => e.toJson()).toList()),
        encoding: utf8,
      );
    } catch (_) {}
  }

  Future<void> _showSaveCustomCaptionPresetDialog() async {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final curStyle = _editingCaptionStyle;
    final nameCtrl = TextEditingController(
      text: 'My $tid Style ${_customCaptionPresets.length + 1}',
    );
    final boxOn = curStyle.hasBackgroundBox && curStyle.bgOpacity > 0.02;

    final savedName = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioTheme.current.bgPanel,
        title: Row(
          children: [
            const Icon(Icons.bookmark_add_rounded,
                size: 17, color: Color(0xFF06B6D4)),
            const SizedBox(width: 7),
            Text('Save $tid Custom Style Preset',
                style: const TextStyle(fontSize: 13)),
          ],
        ),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Live summary of what is being saved
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: StudioTheme.current.bgInput,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: Colors.white.withAlpha(20)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        padding: boxOn
                            ? const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4)
                            : EdgeInsets.zero,
                        decoration: boxOn
                            ? BoxDecoration(
                                color: ColorUtils.parseColor(
                                        curStyle.bgColorHex,
                                        fallback: Colors.black)
                                    .withOpacity(
                                        curStyle.bgOpacity.clamp(0.0, 1.0)),
                                borderRadius: BorderRadius.circular(6),
                              )
                            : null,
                        child: Text(
                          curStyle.isRtl
                              ? 'یہ آپ کا کسٹم اسٹائل ہے'
                              : 'Sample Custom Style',
                          textDirection: curStyle.isRtl
                              ? TextDirection.rtl
                              : TextDirection.ltr,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: curStyle.isBold
                                ? FontWeight.bold
                                : FontWeight.normal,
                            fontStyle: curStyle.isItalic
                                ? FontStyle.italic
                                : FontStyle.normal,
                            fontFamily: _editingCaptionFontFamily,
                            color: ColorUtils.parseColor(curStyle.textColorHex,
                                fallback: Colors.white),
                            shadows: curStyle.hasShadow
                                ? [
                                    Shadow(
                                      color: ColorUtils.parseColor(
                                              curStyle.shadowColorHex,
                                              fallback: Colors.black)
                                          .withOpacity(curStyle.shadowOpacity
                                              .clamp(0.0, 1.0)),
                                      blurRadius: curStyle.shadowBlur,
                                      offset: Offset(curStyle.shadowDistance,
                                          curStyle.shadowDistance),
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      'Font: ${curStyle.fontPresetName} • ${curStyle.fontSize.round()}px '
                      '${curStyle.isBold ? "[B]" : ""}${curStyle.isItalic ? "[I]" : ""}\n'
                      'Anim: ${CaptionTrackStyle.animationTemplates[curStyle.animationTemplate] ?? curStyle.animationTemplate}\n'
                      'BG Box: ${boxOn ? "ON (${(curStyle.bgOpacity * 100).round()}%)" : "OFF"} • '
                      'Shadow: ${curStyle.hasShadow ? "ON" : "OFF"} • '
                      'Stroke: ${curStyle.hasStroke ? "ON" : "OFF"}',
                      style: const TextStyle(
                        fontSize: 11.0,
                        color: Colors.white60,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameCtrl,
                autofocus: true,
                style: const TextStyle(fontSize: 12),
                decoration: const InputDecoration(
                  labelText: 'Preset Name (e.g. Trailer Clean, My Urdu Reels)',
                  isDense: true,
                ),
                onSubmitted: (v) {
                  final clean = v.trim();
                  if (clean.isNotEmpty) Navigator.pop(ctx, clean);
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              final clean = nameCtrl.text.trim();
              if (clean.isEmpty) return;
              Navigator.pop(ctx, clean);
            },
            icon: const Icon(Icons.save_rounded, size: 14),
            label: const Text('Save Preset'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (savedName == null || savedName.isEmpty || !mounted) return;

    final existingIdx = _customCaptionPresets.indexWhere(
        (p) => p.name.toLowerCase() == savedName.toLowerCase());
    final snapshotStyle = curStyle.copy();
    late String presetId;

    setState(() {
      if (existingIdx != -1) {
        presetId = _customCaptionPresets[existingIdx].id;
        _customCaptionPresets[existingIdx]
          ..name = savedName
          ..style = snapshotStyle;
      } else {
        presetId = 'custom_${DateTime.now().microsecondsSinceEpoch}';
        _customCaptionPresets.add(_CustomCaptionPreset(
          id: presetId,
          name: savedName,
          style: snapshotStyle,
        ));
      }
      _activeCaptionPresetByTrack[tid] = presetId;
      _statusMessage = 'Saved Custom Caption Preset: "$savedName"';
      _showStatusCard = true;
    });
    _persistCustomCaptionPresets();
  }

  Future<void> _applyCustomCaptionPreset(_CustomCaptionPreset preset) async {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final dst = _editingCaptionStyle;
    final src = preset.style;

    _pushHistory();
    setState(() {
      dst.fontPresetName = src.fontPresetName;
      dst.customFontPath = src.customFontPath;
      dst.fontSize = src.fontSize;
      dst.textColorHex = src.textColorHex;
      dst.isBold = src.isBold;
      dst.isItalic = src.isItalic;
      dst.hasShadow = src.hasShadow;
      dst.shadowColorHex = src.shadowColorHex;
      dst.shadowOpacity = src.shadowOpacity;
      dst.shadowBlur = src.shadowBlur;
      dst.shadowDistance = src.shadowDistance;
      dst.hasStroke = src.hasStroke;
      dst.strokeColorHex = src.strokeColorHex;
      dst.strokeWidth = src.strokeWidth;
      dst.hasBackgroundBox = src.hasBackgroundBox;
      dst.bgColorHex = src.bgColorHex;
      dst.bgOpacity = src.bgOpacity;
      dst.animationTemplate = src.animationTemplate;
      dst.karaokeHighlightColorHex = src.karaokeHighlightColorHex;
      dst.isRtl = src.isRtl;
      dst.xPosition = src.xPosition;
      dst.yPosition = src.yPosition;
      if (tid == 'C1') {
        _karaokeHighlightColor = src.karaokeHighlightColorHex;
      }
      _activeCaptionPresetByTrack[tid] = preset.id;
      _statusMessage = 'Applied custom preset "${preset.name}" to $tid';
      _showStatusCard = true;
    });
    await _syncCaptionFontPreview(trackId: tid);
  }

  void _deleteCustomCaptionPreset(_CustomCaptionPreset preset) {
    setState(() {
      _customCaptionPresets.removeWhere((p) => p.id == preset.id);
      _activeCaptionPresetByTrack.removeWhere((_, v) => v == preset.id);
      _statusMessage = 'Deleted custom preset "${preset.name}"';
    });
    _persistCustomCaptionPresets();
  }

  /// Builds a safe, Unicode/Urdu-aware RegExp for Caption Bulk Find & Replace
  RegExp? _buildCaptionSearchRegex(String rawQuery) {
    if (rawQuery.isEmpty) return null;
    final escaped = RegExp.escape(rawQuery);
    if (!_capFindWholeWord) {
      return RegExp(escaped, caseSensitive: _capFindCaseSensitive, unicode: true);
    }
    const boundary = r'[\s\.,!?;:\-\u2014\u2013\(\)\[\]\{\}،۔؟«»"\x27]';
    try {
      return RegExp(
        '(?:^|(?<=$boundary))$escaped(?=\$|$boundary)',
        caseSensitive: _capFindCaseSensitive,
        unicode: true,
      );
    } catch (_) {
      return RegExp(escaped, caseSensitive: _capFindCaseSensitive);
    }
  }

  /// Collects all caption blocks (with track ID) matching the current Find query
  List<({String trackId, CaptionItem cap, int count})> _findCaptionMatches() {
    final rx = _buildCaptionSearchRegex(_capFindController.text);
    if (rx == null) return const [];
    final results = <({String trackId, CaptionItem cap, int count})>[];

    void scan(String tid, List<CaptionItem> list) {
      for (final cap in list) {
        final cnt = rx.allMatches(cap.text).length;
        if (cnt > 0) {
          results.add((trackId: tid, cap: cap, count: cnt));
        }
      }
    }

    if (_capFindAllTracks && _extraCaptionTracks.isNotEmpty) {
      scan('C1', _captions);
      for (final t in _extraCaptionTracks) {
        scan(t.id, t.captions);
      }
    } else {
      scan(_activeCaptionTrackId, _editingCaptions);
    }
    return results;
  }

  /// Jumps playhead & selection to Previous (-1) or Next (+1) matching caption block
  void _jumpCaptionSearchMatch(int delta) {
    final matches = _findCaptionMatches();
    if (matches.isEmpty) {
      _setStatus('No matching captions found for "${_capFindController.text}".');
      return;
    }
    int curIdx = matches.indexWhere((m) => m.cap.id == _selectedCaptionId);
    int nextIdx;
    if (curIdx == -1) {
      nextIdx = delta >= 0 ? 0 : matches.length - 1;
    } else {
      nextIdx = (curIdx + delta) % matches.length;
      if (nextIdx < 0) nextIdx += matches.length;
    }
    final target = matches[nextIdx];
    _selectCaption(target.cap, trackId: target.trackId);
    _seekToSeconds(target.cap.startSec + 0.05);
    setState(() {
      _statusMessage =
          'Match ${nextIdx + 1}/${matches.length} (${target.trackId} • ${target.cap.timecode})';
    });
  }

  String _applyCaptionReplacement(String source, RegExp rx, String replacement) {
    String updated = source.replaceAllMapped(rx, (_) => replacement);
    if (replacement.isEmpty) {
      updated = updated.replaceAll(RegExp(r' {2,}'), ' ').trim();
    }
    return updated;
  }

  /// Replaces matches in the currently selected (or first matching) caption block, then advances to the next match
  void _replaceCurrentCaptionMatch() {
    if (_isAnyBusy) return;
    final query = _capFindController.text;
    final rx = _buildCaptionSearchRegex(query);
    if (rx == null) return;
    final matches = _findCaptionMatches();
    if (matches.isEmpty) {
      _setStatus('No matches found for "$query".');
      return;
    }

    int idx = matches.indexWhere((m) => m.cap.id == _selectedCaptionId);
    if (idx == -1) idx = 0;
    final target = matches[idx];
    final replacement = _capReplaceController.text;

    _pushHistory();
    setState(() {
      target.cap.text =
          _applyCaptionReplacement(target.cap.text, rx, replacement);
      // Keep raw base captions synchronized so live Words/Line switching preserves the edit
      final extra = target.trackId == 'C1'
          ? null
          : _findExtraCaptionTrack(target.trackId);
      final targetCaps = extra?.captions ?? _captions;
      final targetRaw = extra?.rawCaptions ?? _rawCaptions;
      targetRaw
        ..clear()
        ..addAll(_buildRawBaseCaptions(targetCaps));
      _captionListRev++;
      _statusMessage =
          'Replaced ${target.count} match(es) in ${target.trackId} block (Ctrl+Z to Undo)';
      _showStatusCard = true;
    });

    final srtOut = target.trackId == 'C1'
        ? _activeSrtPath
        : _findExtraCaptionTrack(target.trackId)?.srtPath;
    if (srtOut != null) {
      final list = target.trackId == 'C1'
          ? _captions
          : (_findExtraCaptionTrack(target.trackId)?.captions ?? _captions);
      AiToolsService.saveCaptionsToSrt(srtOut, list).catchError((_) {});
    }

    // Automatically jump to the next remaining match if any exist
    final remaining = _findCaptionMatches();
    if (remaining.isNotEmpty) {
      final nextTarget = remaining[idx.clamp(0, remaining.length - 1)];
      _selectCaption(nextTarget.cap, trackId: nextTarget.trackId);
      _seekToSeconds(nextTarget.cap.startSec + 0.05);
    }
  }

  /// 1-Click Bulk Replace All across active caption track (or ALL C1/C2/C3 tracks!)
  void _replaceAllCaptionMatches() {
    if (_isAnyBusy) return;
    final query = _capFindController.text;
    final rx = _buildCaptionSearchRegex(query);
    if (rx == null) {
      _setStatus('Enter a word or phrase to Find first.');
      return;
    }

    final replacement = _capReplaceController.text;
    final tracksToProcess = <({
      String id,
      List<CaptionItem> caps,
      List<CaptionItem> raw,
      String? srtPath,
    })>[];

    if (_capFindAllTracks && _extraCaptionTracks.isNotEmpty) {
      tracksToProcess.add((
        id: 'C1',
        caps: _captions,
        raw: _rawCaptions,
        srtPath: _activeSrtPath,
      ));
      for (final t in _extraCaptionTracks) {
        tracksToProcess.add((
          id: t.id,
          caps: t.captions,
          raw: t.rawCaptions,
          srtPath: t.srtPath,
        ));
      }
    } else {
      final extra = _activeExtraCaptionTrack;
      tracksToProcess.add((
        id: _activeCaptionTrackId,
        caps: extra?.captions ?? _captions,
        raw: extra?.rawCaptions ?? _rawCaptions,
        srtPath: extra != null ? extra.srtPath : _activeSrtPath,
      ));
    }

    int totalReplacements = 0;
    int affectedBlocks = 0;
    final touchedTracks = <String>{};

    // Dry-check before pushing Undo history
    for (final tr in tracksToProcess) {
      for (final cap in tr.caps) {
        final cnt = rx.allMatches(cap.text).length;
        if (cnt > 0) {
          totalReplacements += cnt;
          affectedBlocks++;
          touchedTracks.add(tr.id);
        }
      }
    }

    if (totalReplacements == 0) {
      _setStatus('No occurrences of "$query" found.');
      return;
    }

    _pushHistory();
    setState(() {
      for (final tr in tracksToProcess) {
        if (!touchedTracks.contains(tr.id)) continue;
        for (final cap in tr.caps) {
          if (rx.hasMatch(cap.text)) {
            cap.text = _applyCaptionReplacement(cap.text, rx, replacement);
          }
        }
        // Also replace in raw base captions so Words/Line switching stays 100% synced
        if (tr.raw.isNotEmpty) {
          for (final rc in tr.raw) {
            if (rx.hasMatch(rc.text)) {
              rc.text = _applyCaptionReplacement(rc.text, rx, replacement);
            }
          }
        } else {
          tr.raw.addAll(_buildRawBaseCaptions(tr.caps));
        }
      }
      _captionListRev++;
      final scopeLabel = touchedTracks.join('+');
      final actionDesc = replacement.isEmpty
          ? 'Removed "$query"'
          : 'Replaced "$query" -> "$replacement"';
      _statusMessage =
          '$actionDesc: $totalReplacements fix(es) across $affectedBlocks block(s) in $scopeLabel (Ctrl+Z Undo)';
      _showStatusCard = true;
    });

    for (final tr in tracksToProcess) {
      if (touchedTracks.contains(tr.id) && tr.srtPath != null) {
        AiToolsService.saveCaptionsToSrt(tr.srtPath!, tr.caps)
            .catchError((_) {});
      }
    }
  }


  /// Shifts all captions in the active track (or C1+C2+C3 together) by [deltaSec] seconds.
  /// Keeps durations valid, syncs raw base captions, supports Ctrl+Z Undo & auto-saves SRT.
  void _shiftCaptionTimings(double deltaSec, {String? customReason}) {
    if (_isAnyBusy) return;
    if (deltaSec.abs() < 0.001) {
      _setStatus('Offset is 0.00s — no timing change needed.');
      return;
    }

    final tracksToShift = <({
      String id,
      List<CaptionItem> caps,
      List<CaptionItem> raw,
      String? srtPath,
    })>[];

    if (_capShiftAllTracks && _extraCaptionTracks.isNotEmpty) {
      tracksToShift.add((
        id: 'C1',
        caps: _captions,
        raw: _rawCaptions,
        srtPath: _activeSrtPath,
      ));
      for (final t in _extraCaptionTracks) {
        tracksToShift.add((
          id: t.id,
          caps: t.captions,
          raw: t.rawCaptions,
          srtPath: t.srtPath,
        ));
      }
    } else {
      final extra = _activeExtraCaptionTrack;
      tracksToShift.add((
        id: _activeCaptionTrackId,
        caps: extra?.captions ?? _captions,
        raw: extra?.rawCaptions ?? _rawCaptions,
        srtPath: extra != null ? extra.srtPath : _activeSrtPath,
      ));
    }

    int totalBlocks = 0;
    final touchedTracks = <String>[];
    for (final tr in tracksToShift) {
      if (tr.caps.isNotEmpty) {
        totalBlocks += tr.caps.length;
        touchedTracks.add(tr.id);
      }
    }
    if (totalBlocks == 0) {
      _setStatus('No captions available to shift.');
      return;
    }

    void shiftList(List<CaptionItem> list) {
      for (final cap in list) {
        final origDur = (cap.endSec - cap.startSec).clamp(0.10, 99999.0);
        final rawStart = cap.startSec + deltaSec;
        final rawEnd = cap.endSec + deltaSec;
        if (rawStart < 0.0) {
          cap.startSec = 0.0;
          cap.endSec = rawEnd > 0.12 ? rawEnd : math.min(origDur, 0.25);
        } else {
          cap.startSec = rawStart;
          cap.endSec = rawEnd > rawStart + 0.08 ? rawEnd : (rawStart + origDur);
        }
      }
    }

    _pushHistory();
    setState(() {
      for (final tr in tracksToShift) {
        if (tr.caps.isEmpty) continue;
        shiftList(tr.caps);
        if (tr.raw.isNotEmpty) {
          shiftList(tr.raw);
        }
      }
      _captionListRev++;
      final signStr = deltaSec >= 0 ? '+' : '';
      final deltaStr = '$signStr${deltaSec.toStringAsFixed(2)}s';
      final scopeStr = touchedTracks.join('+');
      _statusMessage = customReason != null
          ? '$customReason ($deltaStr on $scopeStr • $totalBlocks blocks • Ctrl+Z Undo)'
          : 'Shifted $scopeStr by $deltaStr ($totalBlocks blocks • Ctrl+Z Undo)';
      _showStatusCard = true;
    });

    for (final tr in tracksToShift) {
      if (tr.caps.isNotEmpty && tr.srtPath != null) {
        AiToolsService.saveCaptionsToSrt(tr.srtPath!, tr.caps)
            .catchError((_) {});
      }
    }
  }

  void _applyCustomCaptionShift({double? multiplier}) {
    final cleaned = _capShiftController.text
        .trim()
        .replaceAll('s', '')
        .replaceAll('S', '')
        .replaceAll(',', '.')
        .trim();
    final parsed = double.tryParse(cleaned);
    if (parsed == null) {
      _setStatus('Enter a valid number of seconds (e.g. -0.35 or +0.50).');
      return;
    }
    final delta = multiplier != null ? (parsed.abs() * multiplier) : parsed;
    _shiftCaptionTimings(delta);
  }

  /// Aligns the selected caption (or first caption) to start at the current Playhead position
  void _snapCaptionTrackToPlayhead() {
    if (_isAnyBusy) return;
    final caps = _editingCaptions;
    if (caps.isEmpty) return;
    CaptionItem anchor = caps.first;
    if (_selectedCaptionId != null) {
      for (final c in caps) {
        if (c.id == _selectedCaptionId) {
          anchor = c;
          break;
        }
      }
    }
    final delta = _currentSec - anchor.startSec;
    _shiftCaptionTimings(
      delta,
      customReason: 'Snapped to playhead ${_currentSec.toStringAsFixed(2)}s',
    );
  }


  /// Finds the target caption block in the active track:
  /// Priority: explicit [cap] -> caption at current Playhead -> currently selected caption -> first caption
  CaptionItem? _resolveCaptionForSplitOrMerge({CaptionItem? explicitCap}) {
    if (explicitCap != null) return explicitCap;
    final caps = _editingCaptions;
    if (caps.isEmpty) return null;
    final t = _currentSec;
    for (final c in caps) {
      if (t >= c.startSec && t <= c.endSec) return c;
    }
    if (_selectedCaptionId != null) {
      for (final c in caps) {
        if (c.id == _selectedCaptionId) return c;
      }
    }
    return caps.first;
  }

  /// 1-Click Split Caption Block at Playhead (or midpoint if playhead is outside the block).
  /// Proportionally splits words (Urdu/Arabic/English safe), preserves Ctrl+Z Undo & auto-saves SRT.
  void _splitCaptionAtPlayhead({CaptionItem? targetCap}) {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final caps = extra?.captions ?? _captions;
    final rawCaps = extra?.rawCaptions ?? _rawCaptions;
    if (caps.isEmpty) {
      _setStatus('No captions on $tid to split.');
      return;
    }

    final cap = _resolveCaptionForSplitOrMerge(explicitCap: targetCap);
    if (cap == null) return;
    final idx = caps.indexWhere((c) => c.id == cap.id);
    if (idx == -1) return;

    final dur = cap.endSec - cap.startSec;
    if (dur < 0.24) {
      _setStatus('Caption block is too short (${dur.toStringAsFixed(2)}s) to split.');
      return;
    }

    // Use exact Playhead position if it lies inside this caption; otherwise split cleanly at midpoint
    final playheadInside =
        _currentSec >= (cap.startSec + 0.10) && _currentSec <= (cap.endSec - 0.10);
    final splitSec = playheadInside
        ? _currentSec
        : (cap.startSec + (dur / 2.0));
    final ratio = ((splitSec - cap.startSec) / dur).clamp(0.15, 0.85);

    final words = cap.text
        .replaceAll('\n', ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();

    String leftText;
    String rightText;
    if (words.length >= 2) {
      // Character-weighted proportional split matching the exact time ratio
      final weights = [for (final w in words) (w.length + 1).toDouble()];
      final totalW = weights.fold<double>(0.0, (a, b) => a + b);
      final targetW = totalW * ratio;
      double acc = 0.0;
      int splitWordIdx = 1;
      double bestDiff = double.infinity;
      for (int i = 1; i < words.length; i++) {
        acc += weights[i - 1];
        final diff = (acc - targetW).abs();
        if (diff < bestDiff) {
          bestDiff = diff;
          splitWordIdx = i;
        }
      }
      leftText = words.sublist(0, splitWordIdx).join(' ');
      rightText = words.sublist(splitWordIdx).join(' ');
    } else {
      leftText = cap.text.trim();
      rightText = cap.text.trim();
    }

    final origEnd = cap.endSec;
    final newSecond = CaptionItem(
      id: 'cap_${tid}_sp_${DateTime.now().microsecondsSinceEpoch}',
      startSec: splitSec,
      endSec: origEnd,
      text: rightText,
    );

    _pushHistory();
    setState(() {
      cap.endSec = splitSec;
      cap.text = leftText;
      caps.insert(idx + 1, newSecond);
      rawCaps
        ..clear()
        ..addAll(_buildRawBaseCaptions(caps));
      _selectedCaptionId = newSecond.id;
      _captionListRev++;
      final whereLabel = playheadInside
          ? 'at Playhead ${splitSec.toStringAsFixed(2)}s'
          : 'at Midpoint ${splitSec.toStringAsFixed(2)}s';
      _statusMessage =
          'Split $tid #${idx + 1} $whereLabel -> 2 blocks (Ctrl+Z Undo)';
      _showStatusCard = true;
    });

    final srtOut = extra != null ? extra.srtPath : _activeSrtPath;
    if (srtOut != null) {
      AiToolsService.saveCaptionsToSrt(srtOut, caps).catchError((_) {});
    }
  }

  /// 1-Click Merge Caption Block with the immediately following block (#i + #i+1 -> 1 block).
  /// Preserves full timing span, combines text cleanly, supports Ctrl+Z Undo & auto-saves SRT.
  void _mergeCaptionWithNext({CaptionItem? targetCap}) {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final caps = extra?.captions ?? _captions;
    final rawCaps = extra?.rawCaptions ?? _rawCaptions;
    if (caps.length < 2) {
      _setStatus('Need at least 2 caption blocks on $tid to merge.');
      return;
    }

    final cap = _resolveCaptionForSplitOrMerge(explicitCap: targetCap);
    if (cap == null) return;
    int idx = caps.indexWhere((c) => c.id == cap.id);
    if (idx == -1) return;

    // If the user selected the very last block, automatically merge it with the previous block!
    if (idx >= caps.length - 1) {
      idx = caps.length - 2;
    }
    final first = caps[idx];
    final second = caps[idx + 1];

    final t1 = first.text.trim();
    final t2 = second.text.trim();
    final mergedText = (t1.isNotEmpty && t2.isNotEmpty)
        ? '$t1 $t2'
        : (t1.isNotEmpty ? t1 : t2);

    _pushHistory();
    setState(() {
      first.startSec = math.min(first.startSec, second.startSec);
      first.endSec = math.max(first.endSec, second.endSec);
      first.text = mergedText;
      caps.removeAt(idx + 1);
      rawCaps
        ..clear()
        ..addAll(_buildRawBaseCaptions(caps));
      _selectedCaptionId = first.id;
      _captionListRev++;
      _statusMessage =
          'Merged $tid #${idx + 1} + #${idx + 2} into 1 block (Ctrl+Z Undo)';
      _showStatusCard = true;
    });

    final srtOut = extra != null ? extra.srtPath : _activeSrtPath;
    if (srtOut != null) {
      AiToolsService.saveCaptionsToSrt(srtOut, caps).catchError((_) {});
    }
  }


  /// Scans a caption list for Overlaps, Tiny Micro-Gaps (<= 0.30s), Empty/Short/Unsorted blocks
  ({int overlaps, int tinyGaps, int badBlocks, int total})
      _analyzeCaptionTrackIssues(List<CaptionItem> list) {
    if (list.isEmpty) {
      return (overlaps: 0, tinyGaps: 0, badBlocks: 0, total: 0);
    }
    int overlaps = 0;
    int tinyGaps = 0;
    int badBlocks = 0;
    const double tinyGapMaxSec = 0.30;

    for (int i = 0; i < list.length; i++) {
      final c = list[i];
      if (c.text.trim().isEmpty || c.startSec < 0.0 || (c.endSec - c.startSec) < 0.20) {
        badBlocks++;
      }
      if (i + 1 < list.length) {
        final next = list[i + 1];
        if (next.startSec < c.startSec - 0.005) {
          badBlocks++;
        }
        final gap = next.startSec - c.endSec;
        if (gap < -0.005) {
          overlaps++;
        } else if (gap > 0.005 && gap <= tinyGapMaxSec) {
          tinyGaps++;
        }
      }
    }
    return (
      overlaps: overlaps,
      tinyGaps: tinyGaps,
      badBlocks: badBlocks,
      total: overlaps + tinyGaps + badBlocks,
    );
  }

  /// Aggregates live issue counts across active track or all C1/C2/C3 tracks
  ({int overlaps, int tinyGaps, int badBlocks, int total})
      _analyzeActiveCleanupScope() {
    if (_capCleanupAllTracks && _extraCaptionTracks.isNotEmpty) {
      int ov = 0, gp = 0, bd = 0;
      final c1 = _analyzeCaptionTrackIssues(_captions);
      ov += c1.overlaps;
      gp += c1.tinyGaps;
      bd += c1.badBlocks;
      for (final t in _extraCaptionTracks) {
        final st = _analyzeCaptionTrackIssues(t.captions);
        ov += st.overlaps;
        gp += st.tinyGaps;
        bd += st.badBlocks;
      }
      return (overlaps: ov, tinyGaps: gp, badBlocks: bd, total: ov + gp + bd);
    }
    return _analyzeCaptionTrackIssues(_editingCaptions);
  }

  /// 1-Click Auto-Cleanup: Removes empty blocks, sorts chronologically, fixes ultra-short
  /// durations, eliminates all overlaps, and closes tiny flicker gaps (<= 0.30s) cleanly!
  void _autoCleanupCaptionOverlapsAndGaps() {
    if (_isAnyBusy) return;

    final tracksToClean = <({
      String id,
      List<CaptionItem> caps,
      List<CaptionItem> raw,
      String? srtPath,
    })>[];

    if (_capCleanupAllTracks && _extraCaptionTracks.isNotEmpty) {
      tracksToClean.add((
        id: 'C1',
        caps: _captions,
        raw: _rawCaptions,
        srtPath: _activeSrtPath,
      ));
      for (final t in _extraCaptionTracks) {
        tracksToClean.add((
          id: t.id,
          caps: t.captions,
          raw: t.rawCaptions,
          srtPath: t.srtPath,
        ));
      }
    } else {
      final extra = _activeExtraCaptionTrack;
      tracksToClean.add((
        id: _activeCaptionTrackId,
        caps: extra?.captions ?? _captions,
        raw: extra?.rawCaptions ?? _rawCaptions,
        srtPath: extra != null ? extra.srtPath : _activeSrtPath,
      ));
    }

    final nonEmptyTracks =
        tracksToClean.where((t) => t.caps.isNotEmpty).toList();
    if (nonEmptyTracks.isEmpty) {
      _setStatus('No captions available to clean up.');
      return;
    }

    const double minDurSec = 0.25;
    const double tinyGapMaxSec = 0.30;

    int totalOverlapsFixed = 0;
    int totalGapsClosed = 0;
    int totalEmptyRemoved = 0;
    int totalDurationFixed = 0;
    int totalReordered = 0;
    final touchedTracks = <String>[];

    // Pre-compute cleaned copies so we only push Undo history if something actually changed
    final cleanedResults = <String, List<CaptionItem>>{};

    for (final tr in nonEmptyTracks) {
      final orig = tr.caps;
      final working = <CaptionItem>[];
      int emptyRemoved = 0;
      int durFixed = 0;
      int reordered = 0;
      int overlapsFixed = 0;
      int gapsClosed = 0;

      // 1. Remove empty blocks & sanitize whitespace / negative starts
      for (final c in orig) {
        final cleanedText = c.text
            .replaceAll('\r\n', '\n')
            .split('\n')
            .map((ln) => ln.trim().replaceAll(RegExp(r' {2,}'), ' '))
            .where((ln) => ln.isNotEmpty)
            .join('\n');
        if (cleanedText.isEmpty) {
          emptyRemoved++;
          continue;
        }
        final copy = c.copy();
        copy.text = cleanedText;
        if (copy.startSec < 0.0) {
          copy.startSec = 0.0;
          durFixed++;
        }
        if (copy.endSec <= copy.startSec + 0.05) {
          copy.endSec = copy.startSec + minDurSec;
          durFixed++;
        }
        working.add(copy);
      }

      // 2. Check chronological order & sort
      for (int i = 0; i + 1 < working.length; i++) {
        if (working[i + 1].startSec < working[i].startSec - 0.005) {
          reordered++;
        }
      }
      working.sort((a, b) {
        final cmp = a.startSec.compareTo(b.startSec);
        return cmp != 0 ? cmp : a.endSec.compareTo(b.endSec);
      });

      // 3. Fix overlaps, ultra-short durations & tiny micro-gaps (<= 0.30s)
      for (int i = 0; i < working.length; i++) {
        final cur = working[i];
        if (i + 1 < working.length) {
          final next = working[i + 1];
          final gap = next.startSec - cur.endSec;

          if (gap < -0.005) {
            // Overlap detected!
            overlapsFixed++;
            if (next.startSec - cur.startSec >= minDurSec) {
              // Trim current end exactly to next start (zero overlap, exact cut)
              cur.endSec = next.startSec;
            } else {
              // Both captions start nearly simultaneously: split their combined span cleanly
              final combinedEnd =
                  math.max(cur.endSec, next.endSec);
              final span = combinedEnd - cur.startSec;
              if (span >= minDurSec * 2) {
                final mid = cur.startSec + (span / 2.0);
                cur.endSec = mid;
                next.startSec = mid;
              } else {
                cur.endSec = cur.startSec + minDurSec;
                next.startSec = cur.endSec;
                if (next.endSec < next.startSec + minDurSec) {
                  next.endSec = next.startSec + minDurSec;
                }
              }
            }
          } else if (gap > 0.005 && gap <= tinyGapMaxSec) {
            // Tiny micro-gap (flicker/blink between captions) -> snap smoothly!
            cur.endSec = next.startSec;
            gapsClosed++;
          }

          // Ensure current duration isn't ultra-short (< 0.20s) if room exists before next
          if ((cur.endSec - cur.startSec) < 0.20) {
            final roomEnd = math.min(cur.startSec + minDurSec, next.startSec);
            if (roomEnd > cur.endSec + 0.005) {
              cur.endSec = roomEnd;
              durFixed++;
            }
          }
        } else {
          // Very last block: ensure minimum readable duration
          if ((cur.endSec - cur.startSec) < 0.20) {
            cur.endSec = cur.startSec + minDurSec;
            durFixed++;
          }
        }
      }

      final trackFixes =
          overlapsFixed + gapsClosed + emptyRemoved + durFixed + reordered;
      if (trackFixes > 0) {
        cleanedResults[tr.id] = working;
        touchedTracks.add(tr.id);
        totalOverlapsFixed += overlapsFixed;
        totalGapsClosed += gapsClosed;
        totalEmptyRemoved += emptyRemoved;
        totalDurationFixed += durFixed;
        totalReordered += reordered;
      }
    }

    if (cleanedResults.isEmpty) {
      final scopeName = nonEmptyTracks.map((t) => t.id).join('+');
      _setStatus(
          '$scopeName track is already clean — 0 overlaps, 0 tiny gaps!');
      return;
    }

    _pushHistory();
    setState(() {
      for (final tr in nonEmptyTracks) {
        final updated = cleanedResults[tr.id];
        if (updated == null) continue;
        tr.caps
          ..clear()
          ..addAll(updated);
        tr.raw
          ..clear()
          ..addAll(_buildRawBaseCaptions(updated));
      }
      if (_selectedCaptionId != null && _selectedCaption == null) {
        final curList = _editingCaptions;
        _selectedCaptionId = curList.isNotEmpty ? curList.first.id : null;
      }
      _captionListRev++;

      final details = <String>[
        if (totalOverlapsFixed > 0) '$totalOverlapsFixed overlap(s) fixed',
        if (totalGapsClosed > 0) '$totalGapsClosed tiny gap(s) closed',
        if (totalEmptyRemoved > 0) '$totalEmptyRemoved empty removed',
        if (totalDurationFixed > 0) '$totalDurationFixed timing(s) fixed',
        if (totalReordered > 0) '$totalReordered reordered',
      ];
      _statusMessage =
          'Auto-Cleanup (${touchedTracks.join("+")}): ${details.join(", ")} (Ctrl+Z Undo)';
      _showStatusCard = true;
    });

    for (final tr in nonEmptyTracks) {
      if (cleanedResults.containsKey(tr.id) && tr.srtPath != null) {
        AiToolsService.saveCaptionsToSrt(tr.srtPath!, tr.caps)
            .catchError((_) {});
      }
    }
  }

  Future<void> _openLanguagePicker() async {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final picked = await _pickLanguageDialog(
      currentCode: _editingCaptionLang,
      title: '$tid Caption Language',
      excludeAuto: tid != 'C1',
    );
    if (picked == null || !mounted) return;

    setState(() {
      final extra = _activeExtraCaptionTrack;
      if (extra != null) {
        extra.languageCode = picked;
        _applySmartFontForLanguage(extra.style, picked);
      } else {
        _whisperLang = picked;
        _applySmartFontForLanguage(_captionStyle, picked);
      }
      final label = AiToolsService.supportedLanguages[picked] ?? picked;
      _statusMessage = '$tid language: $label';
    });
    await _syncCaptionFontPreview(trackId: tid);
  }

  /// Adds an empty extra caption track (C2 or C3) and switches to it
  void _addExtraCaptionTrack({String? preferredId}) {
    if (_extraCaptionTracks.length >= 2) {
      _setStatus('Maximum 3 caption tracks (C1, C2, C3) are active.');
      return;
    }
    final nextId = preferredId ??
        (_findExtraCaptionTrack('C2') == null ? 'C2' : 'C3');
    if (_findExtraCaptionTrack(nextId) != null) {
      setState(() => _activeCaptionTrackId = nextId);
      return;
    }
    final defaultLang = nextId == 'C2'
        ? (_whisperLang == 'en' ? 'ur' : 'en')
        : (_whisperLang == 'ps' ? 'ar' : 'ps');
    final newTrack =
        CaptionTrackData.createExtra(nextId, languageCode: defaultLang);
    _applySmartFontForLanguage(newTrack.style, defaultLang);

    _pushHistory();
    setState(() {
      _extraCaptionTracks.add(newTrack);
      _extraCaptionTracks.sort((a, b) => a.id.compareTo(b.id));
      _activeCaptionTrackId = nextId;
      _statusMessage =
          'Added $nextId Track — Translate from C1 or import .SRT anytime!';
      _showStatusCard = true;
    });
    _syncCaptionFontPreview(trackId: nextId);
  }

  void _deleteExtraCaptionTrack(String trackId) {
    final track = _findExtraCaptionTrack(trackId);
    if (track == null) return;
    _pushHistory();
    setState(() {
      if (_selectedCaptionId != null &&
          track.captions.any((c) => c.id == _selectedCaptionId)) {
        _selectedCaptionId = null;
      }
      _extraCaptionTracks.removeWhere((t) => t.id == trackId);
      _extraCaptionFontFamilies.remove(trackId);
      if (_activeCaptionTrackId == trackId) {
        _activeCaptionTrackId = 'C1';
      }
      _captionListRev++;
      _statusMessage = 'Removed $trackId caption track.';
    });
  }

  /// 1-Click Multi-Language Auto-Translate (e.g., C1 Urdu -> C2 English -> C3 Pashto!)
  /// Creates C2/C3 automatically if needed, translates with exact 1-to-1 sync, sets smart font & Y-Pos!
  Future<void> _handleTranslateToTrack({String? targetTrackId}) async {
    if (_isAnyBusy) return;
    if (_captions.isEmpty) {
      _setStatus('Generate C1 captions or import an .SRT file first.');
      return;
    }

    // Decide target track: explicit -> active extra track -> first unused slot (C2 then C3)
    String destId = targetTrackId ??
        (_activeCaptionTrackId != 'C1'
            ? _activeCaptionTrackId
            : (_findExtraCaptionTrack('C2') == null
                ? 'C2'
                : (_findExtraCaptionTrack('C3') == null ? 'C3' : 'C2')));

    final existingTrack = _findExtraCaptionTrack(destId);
    final suggestedLang = existingTrack?.languageCode ??
        (destId == 'C2'
            ? (_whisperLang == 'en' ? 'ur' : 'en')
            : (_whisperLang == 'ps' ? 'ar' : 'ps'));

    final targetLang = await _pickLanguageDialog(
      currentCode: suggestedLang,
      title: 'Translate C1 -> $destId Language',
      excludeAuto: true,
    );
    if (targetLang == null || !mounted) return;

    final typedKey = _geminiKeyController.text.trim();
    if (typedKey.isNotEmpty) {
      AiToolsService.geminiApiKey = typedKey;
      AiToolsService.saveGeminiSettings();
    }

    final targetLabel =
        AiToolsService.supportedLanguages[targetLang] ?? targetLang;

    setState(() {
      _isCaptioning = true;
      _showStatusCard = true;
      _progress = 0.08;
      _statusMessage = 'Translating C1 -> $destId ($targetLabel)...';
    });
    _syncSpinner();

    try {
      final res = await AiToolsService.translateCaptionsToLanguage(
        _captions,
        targetLanguageCode: targetLang,
        sourceLanguageCode: _whisperLang,
        includeEmojis: _autoEmojis,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusMessage = msg;
              _progress = prog;
            });
          }
        },
      );

      if (!mounted) return;
      if (res.success && res.captions.isNotEmpty) {
        _pushHistory();
        late CaptionTrackData track;
        setState(() {
          var found = _findExtraCaptionTrack(destId);
          if (found == null) {
            found = CaptionTrackData.createExtra(destId,
                languageCode: targetLang);
            _extraCaptionTracks.add(found);
            _extraCaptionTracks.sort((a, b) => a.id.compareTo(b.id));
          }
          track = found;
          track.languageCode = targetLang;
          track.captions
            ..clear()
            ..addAll(res.captions);
          track.rawCaptions
            ..clear()
            ..addAll(_buildRawBaseCaptions(res.captions));
          track.style.isVisible = true;
          _applySmartFontForLanguage(track.style, targetLang);
          _activeCaptionTrackId = destId;
          _selectedCaptionId = track.captions.first.id;
          _captionListRev++;
          _statusMessage = '$destId Ready! ${res.report}';
          _showStatusCard = true;
        });
        await _syncCaptionFontPreview(trackId: destId);
      } else if (!AiToolsService.isCancelRequested) {
        _setStatus(res.report);
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        _setStatus('Translation Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isCaptioning = false);
        _syncSpinner();
      }
    }
  }

  Future<void> _openTextFontPicker({TimelineLayer? targetLayer}) async {
    if (_isProcessing) return;
    final curPath = targetLayer?.fontPath ??
        _customFontPath ??
        StudioFontManager.resolvePath(_selectedFontName);
    final curName = targetLayer != null
        ? StudioFontManager.displayNameForPath(targetLayer.fontPath)
        : _selectedFontName;
    final picked = await showStudioFontPickerDialog(
      context,
      currentFontName: curName,
      currentFontPath: curPath,
      onPickCustomTtf: () => _pickSingleFile(
        FileType.custom,
        ['ttf', 'otf'],
        (path) async {
          if (targetLayer != null) {
            final fam = await StudioFontManager.loadFontFamily(path) ??
                await _registerLocalFont(path);
            if (fam != null && mounted) {
              _pushHistory();
              setState(() {
                targetLayer.fontPath = path;
                _layerFontFamilies[targetLayer.id] = fam;
                _statusMessage =
                    'Font loaded for "${targetLayer.name}": ${p.basename(path)}';
              });
            }
          } else {
            await _loadCustomTextFont(path);
          }
        },
      ),
    );
    if (picked == null || picked.localPath == null) return;
    final fam = await StudioFontManager.loadFontFamily(picked.localPath);
    if (!mounted) return;
    _pushHistory();
    setState(() {
      if (targetLayer != null) {
        targetLayer.fontPath = picked.localPath!;
        if (fam != null) _layerFontFamilies[targetLayer.id] = fam;
      } else {
        _selectedFontName = picked.name;
        _customFontPath = picked.localPath;
        _loadedTextFontFamily = fam;
        final sel = _selectedLayer;
        if (sel != null && sel.type == 'text') {
          sel.fontPath = picked.localPath!;
          if (fam != null) _layerFontFamilies[sel.id] = fam;
        }
      }
      _statusMessage = 'Text font: ${picked.name} (Live Preview Ready)';
    });
  }

  Future<void> _handleDownloadProFontsFromTab() async {
    if (_isDownloadingFonts) {
      StudioFontManager.cancelFontDownload();
      return;
    }
    setState(() {
      _isDownloadingFonts = true;
      _showStatusCard = true;
      _progress = 0.04;
      _statusMessage = 'Downloading Pro Font Pack (48 Fonts • ~15 MB)...';
    });
    _syncSpinner();

    try {
      final res = await StudioFontManager.downloadProFontPack(
        onProgress: (done, total, curName) {
          if (!mounted) return;
          setState(() {
            _progress = total > 0 ? (done / total).clamp(0.02, 0.99) : 0.2;
            _statusMessage = 'Downloading Fonts ($done/$total): $curName';
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _progress = 1.0;
        _statusMessage = res.cancelled
            ? 'Font download paused (${res.downloaded}/${res.total} installed)'
            : 'Pro Font Pack Ready! (${res.downloaded}/${res.total} fonts installed offline)';
        _showStatusCard = true;
      });
    } finally {
      if (mounted) {
        setState(() => _isDownloadingFonts = false);
        _syncSpinner();
      }
    }
  }

  /// Smartly builds sentence-level base captions from an imported or pre-chunked SRT
  /// so post-generation Words/Line switching can BOTH expand (e.g. 2W -> 6W) and shrink (6W -> 1W)!
  List<CaptionItem> _buildRawBaseCaptions(List<CaptionItem> source) {
    if (source.isEmpty) return [];
    final sorted = source.map((c) => c.copy()).toList()
      ..sort((a, b) => a.startSec.compareTo(b.startSec));

    final merged = <CaptionItem>[];
    for (final cap in sorted) {
      final cleanText = cap.text.replaceAll('\n', ' ').trim();
      if (cleanText.isEmpty) continue;
      if (merged.isEmpty) {
        merged.add(CaptionItem(
          id: 'raw_${merged.length}_${cap.startSec.round()}',
          startSec: cap.startSec,
          endSec: cap.endSec,
          text: cleanText,
        ));
        continue;
      }
      final prev = merged.last;
      final gap = cap.startSec - prev.endSec;
      final combinedDur = cap.endSec - prev.startSec;
      final prevEndsSentence =
          RegExp(r'[\.\!\?؟۔]$').hasMatch(prev.text.trim());
      final combinedWords =
          '${prev.text} $cleanText'.split(RegExp(r'\s+')).length;

      if (!prevEndsSentence &&
          gap <= 0.35 &&
          gap >= -0.15 &&
          combinedDur <= 7.5 &&
          combinedWords <= 14) {
        prev.endSec = math.max(prev.endSec, cap.endSec);
        prev.text = '${prev.text} $cleanText';
      } else {
        merged.add(CaptionItem(
          id: 'raw_${merged.length}_${cap.startSec.round()}',
          startSec: cap.startSec,
          endSec: cap.endSec,
          text: cleanText,
        ));
      }
    }
    return merged;
  }

  /// Lossless, character-weighted proportional re-chunker for Instant Live Words/Line switching!
  /// maxWords == 0 -> Original full sentences; 1..6 -> exact words per caption block.
  List<CaptionItem> _rechunkCaptionsList(
    List<CaptionItem> baseList,
    int maxWords,
  ) {
    if (baseList.isEmpty) return [];
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final out = <CaptionItem>[];
    int idx = 1;

    for (final cap in baseList) {
      final clean = cap.text.replaceAll('\n', ' ').trim();
      if (clean.isEmpty) continue;
      final words =
          clean.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      if (words.isEmpty) continue;

      if (maxWords <= 0 || words.length <= maxWords) {
        out.add(CaptionItem(
          id: 'cap_${stamp}_${idx++}',
          startSec: cap.startSec,
          endSec: cap.endSec,
          text: words.join(' '),
        ));
        continue;
      }

      final totalDur = (cap.endSec - cap.startSec).clamp(0.15, 9999.0);
      final weights = [for (final w in words) (w.length + 1).toDouble()];
      final totalWeight = weights.fold<double>(0.0, (sum, w) => sum + w);
      double cursor = cap.startSec;

      for (int i = 0; i < words.length; i += maxWords) {
        final endIdx = (i + maxWords).clamp(0, words.length);
        final sliceWords = words.sublist(i, endIdx);
        double sliceWeight = 0.0;
        for (int k = i; k < endIdx; k++) {
          sliceWeight += weights[k];
        }
        final sliceDur = totalWeight > 0
            ? totalDur * (sliceWeight / totalWeight)
            : totalDur * (sliceWords.length / words.length);
        final rawEnd =
            (endIdx == words.length) ? cap.endSec : (cursor + sliceDur);
        final actualEnd = rawEnd > cursor + 0.04
            ? rawEnd
            : math.min(cap.endSec, cursor + 0.04);
        final safeEnd = actualEnd > cursor ? actualEnd : (cursor + 0.02);

        out.add(CaptionItem(
          id: 'cap_${stamp}_${idx++}',
          startSec: cursor,
          endSec: safeEnd,
          text: sliceWords.join(' '),
        ));
        cursor = safeEnd;
      }
    }
    return out;
  }

  /// Live Post-Generation Words/Line Switcher (1W..6W or Original Full — works on C1, C2 & C3!)
  void _applyLiveWordsPerLine(int newMaxWords) {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final targetCaps = extra != null ? extra.captions : _captions;
    final targetRaw = extra != null ? extra.rawCaptions : _rawCaptions;

    setState(() {
      if (extra != null) {
        extra.maxWordsPerLine = newMaxWords;
      } else {
        _maxWordsPerCaption = newMaxWords;
      }
    });
    if (targetCaps.isEmpty && targetRaw.isEmpty) return;

    if (targetRaw.isEmpty && targetCaps.isNotEmpty) {
      targetRaw.addAll(_buildRawBaseCaptions(targetCaps));
    }

    final rechunked = _rechunkCaptionsList(targetRaw, newMaxWords);
    if (rechunked.isEmpty) return;
    if (_autoEmojis) {
      for (final c in rechunked) {
        c.text = AiToolsService.stripEmojisFromLine(c.text);
      }
      AiToolsService.applySmartEmojisToCaptions(
        rechunked,
        density: _autoEmojiDensity,
      );
    }

    _pushHistory();
    setState(() {
      targetCaps
        ..clear()
        ..addAll(rechunked);
      _captionListRev++;
      if (_selectedCaptionId != null &&
          !targetCaps.any((c) => c.id == _selectedCaptionId)) {
        _selectedCaptionId = targetCaps.isNotEmpty ? targetCaps.first.id : null;
      }
      final label = newMaxWords == 0
          ? 'Original (Full)'
          : '$newMaxWords ${newMaxWords == 1 ? "Word" : "Words"}/Line';
      _statusMessage =
          'Updated $tid layout live -> $label (${targetCaps.length} blocks)';
      _showStatusCard = true;
    });

    final srtOut = extra != null ? extra.srtPath : _activeSrtPath;
    if (srtOut != null) {
      AiToolsService.saveCaptionsToSrt(srtOut, targetCaps).catchError((_) {});
    }
  }

  List<String> get _videoPaths => _clips.map((c) => c.path).toList();

  List<TimelineLayer> get _exportableLayers =>
      TimelineLayer.flattenVisible(_layers);

  VideoClipItem? get _selectedClip {
    if (_selectedClipId == null) return null;
    for (final c in _clips) {
      if (c.id == _selectedClipId) return c;
    }
    return null;
  }

  VideoClipItem? get _activePreviewClip {
    if (_selectedClip != null) return _selectedClip;
    if (_previewPath != null) {
      for (final c in _clips) {
        if (c.path == _previewPath) return c;
      }
    }
    return _clips.isNotEmpty ? _clips.first : null;
  }

  TimelineLayer? get _selectedLayer {
    if (_selectedLayerId == null) return null;
    for (final l in _layers) {
      if (l.id == _selectedLayerId) return l;
    }
    return null;
  }

  CaptionItem? get _selectedCaption {
    if (_selectedCaptionId == null) return null;
    for (final c in _captions) {
      if (c.id == _selectedCaptionId) return c;
    }
    for (final t in _extraCaptionTracks) {
      for (final c in t.captions) {
        if (c.id == _selectedCaptionId) return c;
      }
    }
    return null;
  }

  String get _selectedCaptionTrackId {
    if (_selectedCaptionId != null) {
      if (_captions.any((c) => c.id == _selectedCaptionId)) return 'C1';
      for (final t in _extraCaptionTracks) {
        if (t.captions.any((c) => c.id == _selectedCaptionId)) return t.id;
      }
    }
    return _activeCaptionTrackId;
  }

  CaptionTrackStyle get _selectedCaptionTrackStyle {
    final tid = _selectedCaptionTrackId;
    if (tid == 'C1') return _captionStyle;
    return _findExtraCaptionTrack(tid)?.style ?? _captionStyle;
  }

  CaptionItem? _activeCaptionForList(List<CaptionItem> list, bool isVisible) {
    if (!isVisible || list.isEmpty) return null;
    final t = _currentSec;
    for (final cap in list) {
      if (t >= cap.startSec && t <= cap.endSec) {
        return cap;
      }
    }
    return null;
  }

  CaptionItem? get _activeCaptionAtPlayhead =>
      _activeCaptionForList(_captions, _captionStyle.isVisible);

  String get _activeFontPath =>
      _customFontPath ??
      FFmpegService.windowsFonts[_selectedFontName] ??
      FFmpegService.defaultFontPath;

  double get _currentSec => _currentPos.inMilliseconds / 1000.0;

  double get _totalSec {
    double maxSec = _hasTimelineContent
        ? (_totalDur.inMilliseconds / 1000.0)
        : 300.0; // Empty timeline: 5-minute open canvas (no 30s limit!)
    if (_hasTimelineContent && maxSec < 15.0) maxSec = 15.0;
    for (final c in _clips) {
      if (c.endSec > maxSec) maxSec = c.endSec + 5;
    }
    for (final l in _layers) {
      if (l.type != 'empty_video' &&
          l.type != 'empty_audio' &&
          l.endSec > maxSec) {
        maxSec = l.endSec + 5;
      }
    }
    for (final cap in _captions) {
      if (cap.endSec > maxSec) maxSec = cap.endSec + 5;
    }
    for (final t in _extraCaptionTracks) {
      for (final cap in t.captions) {
        if (cap.endSec > maxSec) maxSec = cap.endSec + 5;
      }
    }
    for (final mk in _markers) {
      if (mk.timeSec > maxSec) maxSec = mk.timeSec + 5;
    }
    if (_currentSec + 15.0 > maxSec) {
      maxSec = _currentSec + 15.0;
    }
    return maxSec;
  }

  /// Resolves active Mark In (I) -> Mark Out (O) work area range if set on Timeline
  ({double start, double end})? _resolvedInOutRange() {
    final inPt = _timelineInSec ?? _timelineController.inPointSec;
    final outPt = _timelineOutSec ?? _timelineController.outPointSec;
    if (inPt == null && outPt == null) return null;
    final maxEnd = _playableTimelineEndSec;
    final s = (inPt ?? 0.0).clamp(0.0, maxEnd).toDouble();
    final e = (outPt ?? maxEnd).clamp(0.0, maxEnd).toDouble();
    if (e - s < 0.15) return null;
    return (start: s, end: e);
  }

  /// Synchronizes the Preview Player & Transport State after any clip/layer deletion,
  /// ripple delete, track move, or Undo/Redo so deleted videos NEVER keep playing or showing!
  void _syncPreviewAfterTimelineEdit() {
    if (!mounted) return;

    // 1. Completely empty timeline -> full reset of player, preview, duration, playhead & In/Out
    if (!_hasTimelineContent) {
      _stopVirtualPlayback();
      _player.stop();
      setState(() {
        _isPlaying = false;
        _playingClipId = null;
        _selectedClipId = null;
        _previewPath = null;
        _videoResolutionBadge = '';
        _currentPos = Duration.zero;
        _totalDur = const Duration(seconds: 30);
        _timelineInSec = null;
        _timelineOutSec = null;
        _cutTransitionsByClipId.clear();
        _cutDurationsByClipId.clear();
        _selectedCutClipId = null;
      });
      _playheadPosNotifier.value = Duration.zero;
      _timelineController.clearInOut();
      return;
    }

    // 2. No V1 clips left (only captions/text/shapes/audio remain) -> stop V1 video player cleanly
    if (_clips.isEmpty) {
      _stopVirtualPlayback();
      _player.stop();
      final remEndSec = _playableTimelineEndSec.clamp(15.0, 99999.0).toDouble();
      final nextPosSec = _currentSec.clamp(0.0, remEndSec).toDouble();
      final nextPos = Duration(milliseconds: (nextPosSec * 1000).round());
      setState(() {
        _isPlaying = false;
        _playingClipId = null;
        _selectedClipId = null;
        _previewPath = null;
        _videoResolutionBadge = '';
        _totalDur = Duration(milliseconds: (remEndSec * 1000).round());
        _currentPos = nextPos;
      });
      _playheadPosNotifier.value = nextPos;
      return;
    }

    // 3. V1 still has clips -> if the previously playing/previewed clip was removed, switch cleanly
    final playingStillExists =
        _playingClipId != null && _clips.any((c) => c.id == _playingClipId);
    final previewStillExists =
        _previewPath != null && _clips.any((c) => c.path == _previewPath);
    if (!playingStillExists || !previewStillExists) {
      _stopVirtualPlayback();
      _player.pause();
      final target = _clipAtTime(_currentSec) ?? _clips.first;
      final remEndSec = _playableTimelineEndSec.clamp(1.0, 99999.0).toDouble();
      final clampedSec = _currentSec.clamp(0.0, remEndSec).toDouble();
      final nextPos = Duration(milliseconds: (clampedSec * 1000).round());
      setState(() {
        _isPlaying = false;
        _selectedClipId ??= target.id;
        _totalDur = Duration(milliseconds: (remEndSec * 1000).round());
        _currentPos = nextPos;
      });
      _playheadPosNotifier.value = nextPos;
      final sp = target.speed > 0.05 ? target.speed : 1.0;
      final localSec =
          (((clampedSec - target.startSec) * sp) + target.trimStartSec)
              .clamp(0.0, math.max<double>(0.0, target.sourceDurationSec - 0.05))
              .toDouble();
      _loadPreview(
        target.path,
        autoPlay: false,
        clipId: target.id,
        seekLocalSec: localSec,
      );
    }
  }

  /// Syncs raw base captions after any delete, split, paste, or ripple edit
  /// so live Words/Line switching never resurrects deleted captions or stale timing!
  void _syncRawCaptionsAfterEdit({String? trackId}) {
    if (trackId == null || trackId == 'C1') {
      _rawCaptions
        ..clear()
        ..addAll(_buildRawBaseCaptions(_captions));
    }
    for (final t in _extraCaptionTracks) {
      if (trackId == null || trackId == t.id) {
        t.rawCaptions
          ..clear()
          ..addAll(_buildRawBaseCaptions(t.captions));
      }
    }
  }

  /// Removes orphaned transition entries whose left clip no longer exists
  void _pruneOrphanedTransitions() {
    final validIds = _clips.map((c) => c.id).toSet();
    _cutTransitionsByClipId.removeWhere((id, _) => !validIds.contains(id));
    _cutDurationsByClipId.removeWhere((id, _) => !validIds.contains(id));
    if (_selectedCutClipId != null && !validIds.contains(_selectedCutClipId)) {
      _selectedCutClipId = null;
    }
  }

  /// Applies master volume respecting the active clip's mute & volume settings
  void _syncActivePlayerVolume() {
    final activeClip = _currentPlayingClip() ?? _activePreviewClip;
    final effVol = (activeClip != null &&
            (!activeClip.hasAudio || activeClip.isAudioMuted))
        ? 0.0
        : (_volume * (activeClip?.volume ?? 1.0)).clamp(0.0, 100.0).toDouble();
    _player.setVolume(effVol);
    _syncAudioLayerPlayers(_currentSec);
  }

  /// Prompts confirmation before discarding unsaved project edits
  Future<bool> _confirmDiscardUnsavedChanges(String actionLabel) async {
    if (!_hasTimelineContent || !_hasUnsavedChanges || !mounted) return true;
    final res = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioTheme.current.bgPanel,
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded,
                color: Color(0xFFFBBF24), size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Unsaved Changes Before $actionLabel',
                  style: const TextStyle(fontSize: 13.5)),
            ),
          ],
        ),
        content: const Text(
          'Your current project has unsaved edits. Save before continuing?',
          style: TextStyle(fontSize: 12, color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'discard'),
            style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
            child: const Text('Discard'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF06B6D4),
              foregroundColor: Colors.black,
            ),
            child: const Text('Save First'),
          ),
        ],
      ),
    );
    if (res == 'discard') return true;
    if (res == 'save') {
      return await _saveProject();
    }
    return false;
  }

  /// Single unified reset used by Load Project, Clear Timeline, and New Sequence
  Future<void> _resetProjectState({
    bool clearMediaPool = false,
    bool resetSequences = false,
    bool resetHistory = true,
  }) async {
    _stopVirtualPlayback();
    _historyCoalesceTimer?.cancel();
    await _player.stop();
    if (!mounted) return;
    setState(() {
      _clips.clear();
      _selectedClipId = null;
      _selectedClipTarget = 'video';
      _playingClipId = null;
      _isPlaying = false;
      _layers.clear();
      _disposeAllAudioLayerPlayers();
      _layerStyles.clear();
      _layerFontFamilies.clear();
      _selectedLayerId = null;
      _captions.clear();
      _rawCaptions.clear();
      _extraCaptionTracks.clear();
      _extraCaptionFontFamilies.clear();
      _activeCaptionTrackId = 'C1';
      _selectedCaptionId = null;
      _captionStyle = CaptionTrackStyle();
      _captionListRev++;
      _markers.clear();
      _activeSrtPath = null;
      _cutTransitionsByClipId.clear();
      _cutDurationsByClipId.clear();
      _selectedCutClipId = null;
      _previewPath = null;
      _videoResolutionBadge = '';
      _currentPos = Duration.zero;
      _totalDur = const Duration(seconds: 30);
      _timelineInSec = null;
      _timelineOutSec = null;
      _selectedColorPreset = 'Default (Reset)';
      _activeCustomColorPresetId = null;
      _brightness = 0.0;
      _contrast = 1.0;
      _saturation = 1.0;
      _colorWarmth = 0.0;
      _colorVignette = 0.0;
      _colorSharpen = 0.0;
      _filmGrain = 0.0;
      _softGlow = 0.0;
      _rgbSplit = 0.0;
      _activeVideoEffect = 'none';
      _videoEffectIntensity = 0.80;
      _colorBeforeAfter = false;
      _colorSplitScreen = false;
      _customLutPath = null;
      _selectedBuiltInLutId = null;
      _activeLutPreviewMatrix = null;
      _lutIntensity = 1.0;
      _autoColorDiagnosis = null;
      _cinematicBarsEnabled = false;
      _cinematicBarsRatio = 0.10;
      _cinematicBarsFocus = 0.80;
      _fadeInSec = 0.0;
      _fadeOutSec = 0.0;
      _fadeColor = 'black';
      _aspectRatioMode = 'auto';
      _aspectFitMode = 'fit';
      _autoDucking = true;
      _maxWordsPerCaption = 4;
      _projectResetToken++;
      if (clearMediaPool) {
        _mediaPool.clear();
        _selectedResourceId = null;
        _selectedResourceIds.clear();
        _activeBinFilter = 'ALL';
      }
      if (resetSequences) {
        _sequences
          ..clear()
          ..add(_SequenceData(id: 'seq_1', name: 'Sequence 01'));
        _activeSequenceIndex = 0;
        _activeSequenceName = 'Sequence 01';
        _sequenceCounter = 1;
        _currentProjectPath = null;
      }
      if (resetHistory) {
        _undoStack.clear();
        _redoStack.clear();
        _hasPendingHistoryChange = false;
        _hasUnsavedChanges = false;
        _hasExportedSinceLastEdit = true;
      }
    });
    _playheadPosNotifier.value = Duration.zero;
    _timelineController.clearInOut();
    if (resetHistory) {
      _syncHistoryBaseline();
    }
  }

  late final AppLifecycleListener _lifecycleListener;
  bool _hasUnsavedChanges = false;
  bool _hasExportedSinceLastEdit = true;
  String? _currentProjectPath;
  Timer? _autosaveTimer;
  List<RecentProjectEntry> _recentProjects = const [];
  bool _hasAutosaveRecovery = false;
  DateTime? _autosaveTime;

  Future<ui.AppExitResponse> _handleWindowCloseRequest() async {
    if (!_hasTimelineContent || !_hasUnsavedChanges) {
      return ui.AppExitResponse.exit;
    }
    if (!mounted) return ui.AppExitResponse.exit;

    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioTheme.current.bgPanel,
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFFBBF24), size: 20),
            SizedBox(width: 8),
            Text('Unsaved Project Changes', style: TextStyle(fontSize: 14)),
          ],
        ),
        content: const Text(
          'Your timeline has unsaved edits. Would you like to Save or Export before closing?',
          style: TextStyle(fontSize: 12, color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'close'),
            style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
            child: const Text('Close Anyway'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: const Text('Save & Close'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, 'export'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF06B6D4),
              foregroundColor: Colors.black,
            ),
            child: const Text('Export Video'),
          ),
        ],
      ),
    );

    if (action == 'close') return ui.AppExitResponse.exit;
    if (action == 'save') {
      final saved = await _saveProject();
      return saved ? ui.AppExitResponse.exit : ui.AppExitResponse.cancel;
    }
    if (action == 'export') {
      _exportTimeline();
      return ui.AppExitResponse.cancel;
    }
    return ui.AppExitResponse.cancel;
  }

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onExitRequested: _handleWindowCloseRequest,
    );
    _recentProjects = ProjectRecoveryService.loadRecentProjects();
    _hasAutosaveRecovery = ProjectRecoveryService.hasAutosave();
    _autosaveTime = ProjectRecoveryService.autosaveLastModified();
    HardwareKeyboard.instance.addHandler(_handleGlobalPhase2Key);
    _autosaveTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (!mounted ||
          !_hasTimelineContent ||
          !_hasUnsavedChanges ||
          _isAnyBusy) {
        return;
      }
      ProjectRecoveryService.saveAutosaveSnapshot(_writeCompleteProjectFile)
          .catchError((_) {});
    });
    _sequences.add(_SequenceData(id: 'seq_1', name: 'Sequence 01'));
    StudioTheme.load();
    StudioFontManager.init();
    ShortcutRegistry.load();
    _loadCustomCaptionPresets();
    _loadCustomColorPresets();
    _loadDefaultTransitionPrefs();
    _syncCaptionFontPreview();
    _syncTextFontPreview();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncHistoryBaseline();
    });
    AiToolsService.loadGeminiSettings();
    RuleBookService.ensureInitialized();
    AssetLibraryService.ensureLoaded();
    BatchGuardService.loadSettings();
    _geminiProofread = AiToolsService.enableGeminiProofread;
    _autoEmojis = AiToolsService.enableAutoEmojis;
    _autoEmojiDensity = AiToolsService.autoEmojiDensity;
    _geminiKeyController.text = AiToolsService.geminiApiKey;

    _posSub = _player.stream.position.listen((pos) {
      if (!mounted) return;
      if (_isSwitchingClip) return;
      if (DateTime.now().isBefore(_seekLockUntil)) return;
      if (_virtualPlayTimer != null && _virtualPlayTimer!.isActive) return;
      if (!_isPlaying) return;

      if (_clips.isNotEmpty) {
        final curClip = _currentPlayingClip();
        if (curClip != null) {
          final sp = curClip.speed > 0.05 ? curClip.speed : 1.0;
          final localSec = pos.inMilliseconds / 1000.0;
          final globalSec =
              (curClip.startSec + ((localSec - curClip.trimStartSec) / sp))
                  .clamp(curClip.startSec, curClip.endSec)
                  .toDouble();
          final nextDur = Duration(milliseconds: (globalSec * 1000).round());
          _currentPos = nextDur;
          _playheadPosNotifier.value = nextDur;
          _syncAudioLayerPlayers(globalSec);
          if (globalSec >= curClip.endSec - 0.08) {
            _advancePlaybackAfterClip(curClip);
          }
          return;
        }
      }
      _currentPos = pos;
      _playheadPosNotifier.value = pos;
      _syncAudioLayerPlayers(pos.inMilliseconds / 1000.0);
    });
    _durSub = _player.stream.duration.listen((dur) {
      if (mounted &&
          dur.inMilliseconds > 0 &&
          (_clips.isNotEmpty || _previewPath != null)) {
        setState(() => _totalDur = dur);
      }
    });
    _playSub = _player.stream.playing.listen((playing) {
      if (!mounted) return;
      if (_isSwitchingClip) return;
      if (!playing &&
          _virtualPlayTimer != null &&
          _virtualPlayTimer!.isActive) {
        return;
      }
      // Guard against transient mpv `playing=false` events during clip switches & clip EOF handoffs!
      if (!playing) {
        if (DateTime.now().isBefore(_ignorePlayerPauseUntil)) return;
        if (_isPlaying && _clips.isNotEmpty) {
          final curClip = _currentPlayingClip();
          if (curClip != null) {
            final nextClip = _nextClipAfter(
              curClip.endSec,
              excludeId: curClip.id,
            );
            final nearEnd = _currentSec >= curClip.endSec - 0.55;
            final playerCompleted = _player.state.completed;
            final timelineContinues =
                nextClip != null || _playableTimelineEndSec > curClip.endSec + 0.25;
            if (playerCompleted || (nearEnd && timelineContinues)) {
              // media_kit emits `playing=false` BEFORE `completed=true` on Windows!
              // Hand off immediately instead of killing `_isPlaying` at the transition cut!
              _advancePlaybackAfterClip(curClip);
              return;
            }
            if (nextClip != null) {
              // If mpv briefly stalled/ended early on a jumpcut/short clip, still advance smoothly
              final mpvDurMs = _player.state.duration.inMilliseconds;
              final mpvPosMs = _player.state.position.inMilliseconds;
              if (mpvDurMs > 0 && mpvPosMs >= mpvDurMs - 350) {
                _advancePlaybackAfterClip(curClip);
                return;
              }
            }
          }
        }
      }
      if (!playing) {
        _pauseAllAudioLayerPlayers();
      }
      setState(() => _isPlaying = playing);
    });
    _compSub = _player.stream.completed.listen((completed) {
      if (!mounted || !completed || _isSwitchingClip) return;
      if (!_isPlaying && DateTime.now().isAfter(_ignorePlayerPauseUntil)) return;
      if (_clips.isNotEmpty) {
        final curClip = _currentPlayingClip();
        if (curClip != null) {
          _advancePlaybackAfterClip(curClip);
        }
      }
    });
  }

  bool _handleGlobalPhase2Key(KeyEvent event) {
    if (!mounted || _showImageStudio || event is! KeyDownEvent) return false;
    final isCtrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    if (isCtrl &&
        (isShift && event.logicalKey == LogicalKeyboardKey.keyP ||
            !isShift &&
                (event.logicalKey == LogicalKeyboardKey.keyK ||
                    event.logicalKey == LogicalKeyboardKey.keyP)) &&
        !_isTextInputFocused()) {
      _showCommandPaletteDialog();
      return true;
    }
    return false;
  }

  bool _isTextInputFocused() {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    if (context.widget is EditableText) return true;
    var foundTextInput = false;
    context.visitAncestorElements((element) {
      if (element.widget is EditableText) {
        foundTextInput = true;
        return false;
      }
      return true;
    });
    return foundTextInput;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalPhase2Key);
    FFmpegService.cancelActiveTask();
    AiToolsService.cancelActiveTask();
    HyperFramesService.cancelActiveTask();
    SfxService.cancelActiveTask();
    OfflineAiService.cancelActiveTask();
    StockVideoService.cancelDownload();
    ProStudioService.cancelActiveTask();
    AudioStudioService.cancelActiveTask();
    AudioStudioService.stopMicRecording();
    AudioCueAnalyzerService.cancelActiveTask();
    AgentRouterService.cancelActiveTask();
    StyleTrainerService.cancelActiveTask();
    SelfFrameOverlayService.cancelActiveTask();
    BatchGuardService.cancelGuardWait();
    PollinationsImageService.cancelActiveTask();
    FreeImageProviderService.cancelActiveTask();
    DocumentaryMotionService.cancelActiveTask();
    OnlineAiVideoService.cancelActiveGeneration();
    _autosaveTimer?.cancel();
    _statusAutoHideTimer?.cancel();
    _playheadPosNotifier.dispose();
    _lifecycleListener.dispose();
    _historyCoalesceTimer?.cancel();
    _spinCtrl.dispose();
    _virtualPlayTimer?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _playSub?.cancel();
    _compSub?.cancel();
    _disposeAllV2VideoPlayers();
    _disposeAllAudioLayerPlayers();
    _player.dispose();
    _propTextController.dispose();
    _startController.dispose();
    _endController.dispose();
    _cutStartController.dispose();
    _cutEndController.dispose();
    _splitController.dispose();
    _frameTimeController.dispose();
    _textController.dispose();
    _geminiKeyController.dispose();
    _capFindController.dispose();
    _capReplaceController.dispose();
    _capShiftController.dispose();
    _wmTextController.dispose();
    _resourceSearchController.dispose();
    _resourceVerticalScrollCtrl.dispose();
    _resourceHorizontalScrollCtrl.dispose();
    super.dispose();
  }

  void _setStatus(String msg) {
    if (!mounted) return;
    setState(() {
      _statusMessage = msg;
      _showStatusCard = true;
    });
  }

  /// Add or Edit a Colored Timeline Marker with Title & Detailed Note
  Future<void> _showMarkerDialog({
    TimelineMarker? existing,
    double? atSec,
  }) async {
    final isEdit = existing != null;
    final initialTime = existing?.timeSec ?? atSec ?? _currentSec;
    final labelCtrl = TextEditingController(
      text: existing?.label ?? 'Marker ${_markers.length + 1}',
    );
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    final timeCtrl = TextEditingController(text: initialTime.toStringAsFixed(2));
    String chosenHex = existing?.colorHex ?? '#22C55E';

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final previewCol = ColorUtils.parseColor(chosenHex,
              fallback: const Color(0xFF22C55E));
          return AlertDialog(
            backgroundColor: StudioTheme.current.bgPanel,
            title: Row(
              children: [
                Icon(Icons.bookmark_rounded, size: 17, color: previewCol),
                const SizedBox(width: 7),
                Text(
                  isEdit ? 'Edit Timeline Marker' : 'Add Timeline Marker',
                  style: const TextStyle(fontSize: 13.5),
                ),
              ],
            ),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: labelCtrl,
                          autofocus: true,
                          style: const TextStyle(fontSize: 12),
                          decoration: const InputDecoration(
                            labelText: 'Marker Name / Label',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: timeCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          style: const TextStyle(
                              fontSize: 12, fontFamily: 'Consolas'),
                          decoration: const InputDecoration(
                            labelText: 'Time (sec)',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    maxLines: 3,
                    style: const TextStyle(fontSize: 12),
                    decoration: const InputDecoration(
                      labelText: 'Note / Comment (Optional)',
                      hintText: 'e.g. Cut here, add SFX, check audio...',
                      alignLabelWithHint: true,
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Marker Color:',
                    style: TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final entry in TimelineMarker.colorPresets.entries)
                        Tooltip(
                          message: entry.value,
                          child: InkWell(
                            onTap: () =>
                                setDialogState(() => chosenHex = entry.key),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: ColorUtils.parseColor(entry.key),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: chosenHex == entry.key
                                      ? Colors.white
                                      : Colors.black54,
                                  width: chosenHex == entry.key ? 2.5 : 1.0,
                                ),
                                boxShadow: chosenHex == entry.key
                                    ? [
                                        BoxShadow(
                                          color: ColorUtils.parseColor(entry.key)
                                              .withAlpha(140),
                                          blurRadius: 7,
                                        )
                                      ]
                                    : null,
                              ),
                              child: chosenHex == entry.key
                                  ? const Icon(Icons.check_rounded,
                                      size: 14, color: Colors.black)
                                  : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              if (isEdit)
                TextButton.icon(
                  onPressed: () => Navigator.pop(ctx, 'delete'),
                  style:
                      TextButton.styleFrom(foregroundColor: Colors.redAccent),
                  icon: const Icon(Icons.delete_outline_rounded, size: 15),
                  label: const Text('Delete'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                onPressed: () => Navigator.pop(ctx, 'save'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: previewCol,
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.check_rounded, size: 14),
                label: Text(isEdit ? 'Save Marker' : 'Add Marker'),
              ),
            ],
          );
        },
      ),
    );

    final rawTimeStr = timeCtrl.text.trim();
    final rawLabelStr = labelCtrl.text.trim();
    final rawNoteStr = noteCtrl.text.trim();
    labelCtrl.dispose();
    noteCtrl.dispose();
    timeCtrl.dispose();

    if (action == null) return;
    if (action == 'delete' && existing != null) {
      _deleteMarker(existing);
      return;
    }

    final parsedTime =
        (double.tryParse(rawTimeStr) ?? initialTime)
            .clamp(0.0, 99999.0)
            .toDouble();
    final cleanLabel = rawLabelStr.isEmpty ? 'Marker' : rawLabelStr;
    final cleanNote = rawNoteStr;

    _pushHistory();
    setState(() {
      if (isEdit) {
        existing.label = cleanLabel;
        existing.note = cleanNote;
        existing.timeSec = parsedTime;
        existing.colorHex = chosenHex;
        _markers.sort((a, b) => a.timeSec.compareTo(b.timeSec));
        _statusMessage = 'Updated marker "$cleanLabel" at ${existing.formattedTime}';
      } else {
        final mk = TimelineMarker(
          id: 'mk_${DateTime.now().microsecondsSinceEpoch}',
          timeSec: parsedTime,
          label: cleanLabel,
          note: cleanNote,
          colorHex: chosenHex,
        );
        _markers.add(mk);
        _markers.sort((a, b) => a.timeSec.compareTo(b.timeSec));
        _statusMessage = 'Added marker "$cleanLabel" at ${mk.formattedTime}';
      }
      _showStatusCard = true;
    });
  }

  void _deleteMarker(TimelineMarker marker) {
    _pushHistory();
    setState(() {
      _markers.removeWhere((m) => m.id == marker.id);
      _statusMessage = 'Deleted marker "${marker.label}"';
    });
  }

  void _jumpToPrevMarker() {
    if (_markers.isEmpty) {
      _setStatus('No timeline markers yet. Press Shift+M or + Marker to add one.');
      return;
    }
    final sorted = List<TimelineMarker>.from(_markers)
      ..sort((a, b) => a.timeSec.compareTo(b.timeSec));
    TimelineMarker? prev;
    for (final m in sorted) {
      if (m.timeSec < _currentSec - 0.15) {
        prev = m;
      }
    }
    prev ??= sorted.last;
    _seekToSeconds(prev.timeSec);
    _setStatus('Jumped to marker "${prev.label}" (${prev.formattedTime})');
  }

  void _jumpToNextMarker() {
    if (_markers.isEmpty) {
      _setStatus('No timeline markers yet. Press Shift+M or + Marker to add one.');
      return;
    }
    final sorted = List<TimelineMarker>.from(_markers)
      ..sort((a, b) => a.timeSec.compareTo(b.timeSec));
    TimelineMarker? next;
    for (final m in sorted) {
      if (m.timeSec > _currentSec + 0.15) {
        next = m;
        break;
      }
    }
    next ??= sorted.first;
    _seekToSeconds(next.timeSec);
    _setStatus('Jumped to marker "${next.label}" (${next.formattedTime})');
  }

  /// Opens Premiere Pro-style Nest Layers Dialog (group 2+ layers into 1 clean Nest block)
  Future<void> _showNestLayersDialog({List<String>? preselectedIds}) async {
    final eligible = _layers
        .where((l) => l.type != 'empty_video' && l.type != 'empty_audio')
        .toList();

    if (eligible.length < 2) {
      _setStatus('Add at least 2 layers on the timeline before creating a Nest.');
      return;
    }

    final selectedIds = <String>{};
    if (preselectedIds != null && preselectedIds.length >= 2) {
      for (final id in preselectedIds) {
        if (eligible.any((l) => l.id == id)) selectedIds.add(id);
      }
    }
    if (selectedIds.length < 2) {
      selectedIds.addAll(eligible.map((l) => l.id));
    }

    final nameCtrl = TextEditingController(
      text: 'Nested Sequence ${_nestCounter.toString().padLeft(2, '0')}',
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: StudioTheme.current.bgPanel,
          title: const Row(
            children: [
              Icon(Icons.folder_copy_rounded,
                  size: 17, color: Color(0xFF10B981)),
              SizedBox(width: 8),
              Text('Nest Layers (Group into 1 Track)',
                  style: TextStyle(fontSize: 13.5)),
            ],
          ),
          content: SizedBox(
            width: 370,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Nested Sequence Name',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      'Select layers to Nest (${selectedIds.length}/${eligible.length}):',
                      style:
                          const TextStyle(fontSize: 11.5, color: Colors.white70),
                    ),
                    const Spacer(),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: Size.zero,
                      ),
                      onPressed: () => setDialogState(() {
                        selectedIds
                          ..clear()
                          ..addAll(eligible.map((l) => l.id));
                      }),
                      child:
                          const Text('All', style: TextStyle(fontSize: 11.5)),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: Size.zero,
                      ),
                      onPressed: () =>
                          setDialogState(() => selectedIds.clear()),
                      child:
                          const Text('None', style: TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 210),
                  child: Container(
                    decoration: BoxDecoration(
                      color: StudioTheme.current.bgInput,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: Colors.white.withAlpha(18)),
                    ),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final l in eligible)
                          CheckboxListTile(
                            dense: true,
                            visualDensity: VisualDensity.compact,
                            activeColor: const Color(0xFF10B981),
                            value: selectedIds.contains(l.id),
                            title: Text(
                              l.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            subtitle: Text(
                              '${l.type.toUpperCase()} • ${l.startSec.toStringAsFixed(1)}s – ${l.endSec.toStringAsFixed(1)}s',
                              style: const TextStyle(
                                  fontSize: 11.0,
                                  fontFamily: 'Consolas',
                                  color: Colors.white54),
                            ),
                            onChanged: (v) {
                              setDialogState(() {
                                if (v == true) {
                                  selectedIds.add(l.id);
                                } else {
                                  selectedIds.remove(l.id);
                                }
                              });
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: selectedIds.length < 2
                  ? null
                  : () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.black,
              ),
              icon: const Icon(Icons.folder_copy_rounded, size: 14),
              label: Text('Nest (${selectedIds.length} Layers)'),
            ),
          ],
        ),
      ),
    );

    final rawNestName = nameCtrl.text.trim();
    nameCtrl.dispose();
    if (confirmed != true || selectedIds.length < 2) return;

    final children = <TimelineLayer>[];
    int firstIdx = -1;
    for (int i = 0; i < _layers.length; i++) {
      if (selectedIds.contains(_layers[i].id)) {
        if (firstIdx == -1) firstIdx = i;
        children.add(_layers[i]);
      }
    }
    if (children.length < 2) return;

    double minStart = children.first.startSec;
    double maxEnd = children.first.endSec;
    for (final c in children) {
      if (c.startSec < minStart) minStart = c.startSec;
      if (c.endSec > maxEnd) maxEnd = c.endSec;
    }

    final nestName = rawNestName.isEmpty
        ? 'Nested Sequence ${_nestCounter.toString().padLeft(2, '0')}'
        : rawNestName;

    final nestLayer = TimelineLayer(
      id: 'nest_${DateTime.now().microsecondsSinceEpoch}',
      type: 'nest',
      name: nestName,
      content: 'nest',
      startSec: minStart,
      endSec: math.max(maxEnd, minStart + 0.5),
      nestedChildren: children,
    );

    _pushHistory();
    setState(() {
      _nestCounter++;
      _layers.removeWhere((l) => selectedIds.contains(l.id));
      final insertPos = firstIdx.clamp(0, _layers.length);
      _layers.insert(insertPos, nestLayer);
      _layerStyles[nestLayer.id] = LayerStyle();
      _selectedLayerId = nestLayer.id;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _selectedTab = 0;
      _statusMessage =
          'Nested ${children.length} layers into "$nestName" (click Nest to manage or Un-Nest anytime)';
      _showStatusCard = true;
    });
  }

  /// Expands a Nested Sequence layer back into its original individual layers on the Timeline
  void _unnestLayer(TimelineLayer nestLayer) {
    final idx = _layers.indexWhere((l) => l.id == nestLayer.id);
    if (idx == -1 || nestLayer.type != 'nest') return;
    final restored = List<TimelineLayer>.from(nestLayer.nestedChildren);
    _pushHistory();
    setState(() {
      _layers.removeAt(idx);
      _layerStyles.remove(nestLayer.id);
      _layers.insertAll(idx, restored);
      _selectedLayerId = restored.isNotEmpty ? restored.first.id : null;
      _statusMessage =
          'Un-Nested "${nestLayer.name}" (${restored.length} layers expanded back to Timeline)';
      _showStatusCard = true;
    });
  }

  /// Extracts a single child layer out of a Nest back onto the main Timeline
  void _extractChildFromNest(TimelineLayer nestLayer, String childId) {
    final nestIdx = _layers.indexWhere((l) => l.id == nestLayer.id);
    if (nestIdx == -1 || nestLayer.type != 'nest') return;
    final childIdx =
        nestLayer.nestedChildren.indexWhere((c) => c.id == childId);
    if (childIdx == -1) return;

    _pushHistory();
    setState(() {
      final extracted = nestLayer.nestedChildren.removeAt(childIdx);
      _layers.insert(nestIdx + 1, extracted);
      if (nestLayer.nestedChildren.isEmpty) {
        _layers.removeAt(nestIdx);
        _layerStyles.remove(nestLayer.id);
        _selectedLayerId = extracted.id;
      } else {
        double minS = nestLayer.nestedChildren.first.startSec;
        double maxE = nestLayer.nestedChildren.first.endSec;
        for (final c in nestLayer.nestedChildren) {
          if (c.startSec < minS) minS = c.startSec;
          if (c.endSec > maxE) maxE = c.endSec;
        }
        nestLayer.startSec = minS;
        nestLayer.endSec = math.max(maxE, minS + 0.5);
      }
      _statusMessage =
          'Extracted "${extracted.name}" out of "${nestLayer.name}"';
    });
  }

  Future<void> _showCreateBinDialog({String? defaultParent}) async {
    final nameCtrl = TextEditingController();
    String selectedParent = defaultParent ??
        (_activeBinFilter != 'ALL' ? _activeBinFilter : '');

    final createdPath = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: StudioTheme.current.bgPanel,
          title: Row(
            children: [
              const Icon(Icons.create_new_folder_rounded,
                  size: 16, color: Colors.amberAccent),
              const SizedBox(width: 7),
              Text(
                selectedParent.isEmpty
                    ? 'New Resource Bin'
                    : 'New Sub-Bin inside "${selectedParent.split('/').last}"',
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: (_bins.contains(selectedParent)) ? selectedParent : '',
                  isDense: true,
                  dropdownColor: StudioTheme.current.bgPanel,
                  style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Parent Folder (Location)',
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Top Level (Root Resources)'),
                    ),
                    for (final b in _bins)
                      DropdownMenuItem(
                        value: b,
                        child: Text('Inside: ${b.replaceAll('/', ' / ')}'),
                      ),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => selectedParent = v ?? ''),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Bin Name (e.g. Voiceovers, Urdu, Music)',
                    isDense: true,
                  ),
                  onSubmitted: (v) {
                    final clean = v.trim().replaceAll('/', '-');
                    if (clean.isEmpty) return;
                    final full = selectedParent.isEmpty
                        ? clean
                        : '$selectedParent/$clean';
                    Navigator.pop(ctx, full);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final clean = nameCtrl.text.trim().replaceAll('/', '-');
                if (clean.isEmpty) return;
                final full = selectedParent.isEmpty
                    ? clean
                    : '$selectedParent/$clean';
                Navigator.pop(ctx, full);
              },
              child: const Text('Create Bin'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    if (createdPath != null &&
        createdPath.isNotEmpty &&
        !_bins.contains(createdPath)) {
      setState(() {
        // Insert right after parent bin if nested so tree order stays clean
        final slashIdx = createdPath.lastIndexOf('/');
        if (slashIdx != -1) {
          final parent = createdPath.substring(0, slashIdx);
          final pIdx = _bins.indexOf(parent);
          if (pIdx != -1) {
            int insertAt = pIdx + 1;
            while (insertAt < _bins.length &&
                _bins[insertAt].startsWith('$parent/')) {
              insertAt++;
            }
            _bins.insert(insertAt, createdPath);
          } else {
            _bins.add(createdPath);
          }
        } else {
          _bins.add(createdPath);
        }
        _activeBinFilter = createdPath;
        _statusMessage =
            'Created bin: ${createdPath.replaceAll('/', ' > ')}';
      });
    }
  }

  void _deleteBin(String binPath) {
    if (binPath == 'ALL' || _autoFolderOrder.contains(binPath)) return;
    setState(() {
      // Safely move any media items inside this bin or its sub-bins to Main Bin
      int movedCount = 0;
      for (final item in _mediaPool) {
        if (item.binName == binPath ||
            item.binName.startsWith('$binPath/')) {
          item.binName = 'Main Bin';
          movedCount++;
        }
      }
      _bins.removeWhere((b) => b == binPath || b.startsWith('$binPath/'));
      if (_activeBinFilter == binPath ||
          _activeBinFilter.startsWith('$binPath/')) {
        final slashIdx = binPath.lastIndexOf('/');
        if (slashIdx != -1) {
          final parent = binPath.substring(0, slashIdx);
          _activeBinFilter = _bins.contains(parent) ? parent : 'ALL';
        } else {
          _activeBinFilter = 'ALL';
        }
      }
      final shortName = binPath.split('/').last;
      _statusMessage = movedCount > 0
          ? 'Deleted bin "$shortName" ($movedCount item(s) moved to Main Bin)'
          : 'Deleted bin "$shortName"';
    });
  }

  /// Saves the active timeline state into the currently selected sequence slot
  void _saveCurrentSequenceState() {
    if (_sequences.isEmpty ||
        _activeSequenceIndex < 0 ||
        _activeSequenceIndex >= _sequences.length) {
      return;
    }
    final cur = _sequences[_activeSequenceIndex];
    cur
      ..name = _activeSequenceName
      ..clips = List<VideoClipItem>.from(_clips)
      ..selectedClipId = _selectedClipId
      ..selectedClipTarget = _selectedClipTarget
      ..layers = List<TimelineLayer>.from(_layers)
      ..layerStyles = Map<String, LayerStyle>.from(_layerStyles)
      ..layerFontFamilies = Map<String, String>.from(_layerFontFamilies)
      ..selectedLayerId = _selectedLayerId
      ..captions = List<CaptionItem>.from(_captions)
      ..rawCaptions = List<CaptionItem>.from(_rawCaptions)
      ..selectedCaptionId = _selectedCaptionId
      ..captionStyle = _captionStyle.copy()
      ..extraCaptionTracks = _extraCaptionTracks.map((t) => t.copy()).toList()
      ..activeCaptionTrackId = _activeCaptionTrackId
      ..maxWordsPerCaption = _maxWordsPerCaption
      ..markers = List<TimelineMarker>.from(_markers)
      ..cutTransitionsByClipId = Map<String, String>.from(_cutTransitionsByClipId)
      ..cutDurationsByClipId = Map<String, double>.from(_cutDurationsByClipId)
      ..selectedCutClipId = _selectedCutClipId
      ..activeSrtPath = _activeSrtPath
      ..aspectRatioMode = _aspectRatioMode
      ..aspectFitMode = _aspectFitMode
      ..autoDucking = _autoDucking
      ..fps = _currentVideoFps
      ..videoAspectRatio = _videoAspectRatio
      ..resolutionBadge = _videoResolutionBadge
      ..previewPath = _previewPath
      ..currentPos = _currentPos
      ..totalDur = _totalDur
      ..brightness = _brightness
      ..contrast = _contrast
      ..saturation = _saturation
      ..warmth = _colorWarmth
      ..vignette = _colorVignette
      ..sharpen = _colorSharpen
      ..filmGrain = _filmGrain
      ..softGlow = _softGlow
      ..rgbSplit = _rgbSplit
      ..activeVideoEffect = _activeVideoEffect
      ..videoEffectIntensity = _videoEffectIntensity
      ..selectedColorPreset = _selectedColorPreset
      ..customLutPath = _customLutPath
      ..selectedBuiltInLutId = _selectedBuiltInLutId
      ..lutIntensity = _lutIntensity
      ..cinematicBarsEnabled = _cinematicBarsEnabled
      ..cinematicBarsRatio = _cinematicBarsRatio
      ..cinematicBarsFocus = _cinematicBarsFocus
      ..fadeInSec = _fadeInSec
      ..fadeOutSec = _fadeOutSec
      ..fadeColor = _fadeColor
      ..undoStack = List<ProjectSnapshot>.from(_undoStack)
      ..redoStack = List<ProjectSnapshot>.from(_redoStack);
  }

  /// Switches seamlessly between multiple open Sequence Tabs (Premiere Pro style)
  Future<void> _switchToSequence(int targetIndex) async {
    if (_isAnyBusy ||
        targetIndex < 0 ||
        targetIndex >= _sequences.length ||
        targetIndex == _activeSequenceIndex) {
      return;
    }

    _flushPendingHistory();
    _saveCurrentSequenceState();
    _stopVirtualPlayback();
    await _player.pause();

    final next = _sequences[targetIndex];
    List<double>? nextLutMat;
    if (next.customLutPath != null &&
        next.customLutPath!.isNotEmpty &&
        File(next.customLutPath!).existsSync()) {
      nextLutMat =
          await FFmpegService.parseCubeLutPreviewMatrix(next.customLutPath!);
    }
    if (!mounted) return;

    setState(() {
      _activeSequenceIndex = targetIndex;
      _activeSequenceName = next.name;
      _clips
        ..clear()
        ..addAll(next.clips);
      _selectedClipId = next.selectedClipId;
      _selectedClipTarget = next.selectedClipTarget;
      _layers
        ..clear()
        ..addAll(next.layers);
      _layerStyles
        ..clear()
        ..addAll(next.layerStyles);
      _layerFontFamilies
        ..clear()
        ..addAll(next.layerFontFamilies);
      _selectedLayerId = next.selectedLayerId;
      _captions
        ..clear()
        ..addAll(next.captions);
      _rawCaptions
        ..clear()
        ..addAll(next.rawCaptions);
      _selectedCaptionId = next.selectedCaptionId;
      _captionStyle = next.captionStyle.copy();
      _extraCaptionTracks
        ..clear()
        ..addAll(next.extraCaptionTracks.map((t) => t.copy()));
      _activeCaptionTrackId = next.activeCaptionTrackId;
      _maxWordsPerCaption = next.maxWordsPerCaption;
      _markers
        ..clear()
        ..addAll(next.markers);
      _cutTransitionsByClipId
        ..clear()
        ..addAll(next.cutTransitionsByClipId);
      _cutDurationsByClipId
        ..clear()
        ..addAll(next.cutDurationsByClipId);
      _selectedCutClipId = next.selectedCutClipId;
      _activeSrtPath = next.activeSrtPath;
      _aspectRatioMode = next.aspectRatioMode;
      _aspectFitMode = next.aspectFitMode;
      _autoDucking = next.autoDucking;
      _currentVideoFps = next.fps;
      _videoAspectRatio = next.videoAspectRatio;
      _videoResolutionBadge = next.resolutionBadge;
      _previewPath = next.previewPath;
      _currentPos = next.currentPos;
      _playheadPosNotifier.value = next.currentPos;
      _totalDur = next.totalDur;
      _timelineInSec = null;
      _timelineOutSec = null;
      _brightness = next.brightness;
      _contrast = next.contrast;
      _saturation = next.saturation;
      _colorWarmth = next.warmth;
      _colorVignette = next.vignette;
      _colorSharpen = next.sharpen;
      _filmGrain = next.filmGrain;
      _softGlow = next.softGlow;
      _rgbSplit = next.rgbSplit;
      _activeVideoEffect = next.activeVideoEffect;
      _videoEffectIntensity = next.videoEffectIntensity;
      _selectedColorPreset = next.selectedColorPreset;
      _customLutPath = next.customLutPath;
      _selectedBuiltInLutId = next.selectedBuiltInLutId;
      _activeLutPreviewMatrix = nextLutMat;
      _lutIntensity = next.lutIntensity;
      _cinematicBarsEnabled = next.cinematicBarsEnabled;
      _cinematicBarsRatio = next.cinematicBarsRatio;
      _cinematicBarsFocus = next.cinematicBarsFocus;
      _fadeInSec = next.fadeInSec;
      _fadeOutSec = next.fadeOutSec;
      _fadeColor = next.fadeColor;
      _undoStack
        ..clear()
        ..addAll(next.undoStack);
      _redoStack
        ..clear()
        ..addAll(next.redoStack);
      _captionListRev++;
      _statusMessage = 'Switched to ${next.name}';
    });
    _timelineController.clearInOut();
    _disposeAllAudioLayerPlayers();
    _syncHistoryBaseline();
    await _syncCaptionFontPreview();

    final reloadPath = next.previewPath ??
        (next.clips.isNotEmpty ? next.clips.first.path : null);
    if (reloadPath != null && File(reloadPath).existsSync()) {
      await _loadPreview(reloadPath, autoPlay: false);
      if (next.currentPos.inMilliseconds > 0) {
        await _seekToSeconds(next.currentPos.inMilliseconds / 1000.0);
      }
    } else {
      await _player.stop();
    }
  }

  Future<void> _openSequenceById(String seqId) async {
    final idx = _sequences.indexWhere((s) => s.id == seqId);
    if (idx != -1) {
      await _switchToSequence(idx);
    }
  }

  Future<void> _closeSequenceTab(int idx) async {
    if (_isAnyBusy || _sequences.length <= 1) {
      _setStatus('At least one sequence must remain open.');
      return;
    }
    if (idx < 0 || idx >= _sequences.length) return;

    final closing = _sequences[idx];
    final hasContent = idx == _activeSequenceIndex
        ? _hasTimelineContent
        : (closing.clips.isNotEmpty ||
            closing.layers.isNotEmpty ||
            closing.captions.isNotEmpty);
    if (hasContent && mounted) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: StudioTheme.current.bgPanel,
          title: Row(
            children: [
              const Icon(Icons.warning_amber_rounded,
                  color: Color(0xFFFBBF24), size: 19),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Close "${closing.name}"?',
                    style: const TextStyle(fontSize: 13.5)),
              ),
            ],
          ),
          content: const Text(
            'Closing this sequence tab will permanently remove its clips, layers, and captions from this session.',
            style: TextStyle(fontSize: 12, color: Colors.white70),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Close Sequence'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    if (idx != _activeSequenceIndex) {
      setState(() {
        _sequences.removeAt(idx);
        if (idx < _activeSequenceIndex) _activeSequenceIndex--;
        _mediaPool.removeWhere((m) => m.path == 'sequence://${closing.id}');
        _hasUnsavedChanges = true;
        _statusMessage = 'Closed ${closing.name}';
      });
      return;
    }

    // Closing the active sequence -> switch to neighbor first
    final nextIdx = idx > 0 ? idx - 1 : 1;
    await _switchToSequence(nextIdx);
    final removeIdx = _sequences.indexWhere((s) => s.id == closing.id);
    if (removeIdx != -1) {
      setState(() {
        _sequences.removeAt(removeIdx);
        if (removeIdx < _activeSequenceIndex) _activeSequenceIndex--;
        _mediaPool.removeWhere((m) => m.path == 'sequence://${closing.id}');
        _hasUnsavedChanges = true;
        _statusMessage = 'Closed ${closing.name}';
      });
    }
  }

  Future<void> _renameSequenceDialog(int idx) async {
    if (idx < 0 || idx >= _sequences.length) return;
    final currentName =
        idx == _activeSequenceIndex ? _activeSequenceName : _sequences[idx].name;
    final ctrl = TextEditingController(text: currentName);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioTheme.current.bgPanel,
        title: const Text('Rename Sequence', style: TextStyle(fontSize: 13)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(fontSize: 12),
          decoration: const InputDecoration(
            labelText: 'Sequence Name',
            isDense: true,
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Rename')),
        ],
      ),
    );
    ctrl.dispose();
    if (newName != null && newName.isNotEmpty) {
      setState(() {
        _sequences[idx].name = newName;
        if (idx == _activeSequenceIndex) {
          _activeSequenceName = newName;
        }
        _statusMessage = 'Renamed sequence to "$newName"';
      });
    }
  }

  /// Creates a Photoshop-Style Clipping Mask: puts a V1 Video Clip (or V2 Video/Image Layer)
  /// inside a Shape, PNG Image, or Text layer above it!
  void _handleCreateClippingMask(
    List<String> selectedClipIds,
    List<String> selectedLayerIds,
  ) {
    if (_isProcessing) return;

    TimelineLayer? maskLayer;
    for (final lid in selectedLayerIds.reversed) {
      for (final l in _layers) {
        if (l.id == lid &&
            (l.type == 'shape' || l.type == 'image' || l.type == 'text')) {
          maskLayer = l;
          break;
        }
      }
      if (maskLayer != null) break;
    }
    if (maskLayer == null) {
      _setStatus(
          'Select a Shape, PNG Image, or Text layer together with a Video clip to create a Clipping Mask.');
      return;
    }

    String? targetId;
    String targetName = 'Video';
    for (final lid in selectedLayerIds) {
      if (lid == maskLayer.id) continue;
      for (final l in _layers) {
        if (l.id == lid && (l.type == 'video' || l.type == 'image')) {
          targetId = l.id;
          targetName = l.name;
          break;
        }
      }
      if (targetId != null) break;
    }
    if (targetId == null && selectedClipIds.isNotEmpty) {
      for (final c in _clips) {
        if (selectedClipIds.contains(c.id)) {
          targetId = c.id;
          targetName = c.name;
          break;
        }
      }
    }
    if (targetId == null && _clips.isNotEmpty) {
      final atMask = _clipAtTime((maskLayer.startSec + maskLayer.endSec) / 2.0) ??
          _activePreviewClip ??
          _clips.first;
      targetId = atMask.id;
      targetName = atMask.name;
    }

    if (targetId == null) {
      _setStatus('Add a video clip on V1 (or V2) first to put it inside "${maskLayer.name}".');
      return;
    }

    _pushHistory();
    EffectsStore.releaseMaskLayer(maskLayer.id);
    final fx = EffectsStore.of(targetId);
    setState(() {
      fx.clippingMaskLayerId = maskLayer!.id;
      fx.clippingMaskInvert = false;
      maskLayer.isVisible = true;
      _selectedLayerId = maskLayer.id;
      _selectedClipId = null;
      _statusMessage =
          'Clipping Mask created: "$targetName" is now inside "${maskLayer.name}" (Drag mask on preview to move!)';
      _showStatusCard = true;
    });
  }

  void _handleUseLayerAsClippingMask(TimelineLayer maskLayer) {
    final cIds = _selectedClipId != null ? <String>[_selectedClipId!] : <String>[];
    _handleCreateClippingMask(cIds, <String>[maskLayer.id]);
  }

  void _handleReleaseClippingMask(String targetOrMaskId) {
    if (_isProcessing) return;
    _pushHistory();
    setState(() {
      final directFx = EffectsStore.of(targetOrMaskId);
      if (directFx.hasClippingMask) {
        directFx.clippingMaskLayerId = null;
        directFx.clippingMaskInvert = false;
      }
      EffectsStore.releaseMaskLayer(targetOrMaskId);
      _statusMessage = 'Clipping Mask released.';
      _showStatusCard = true;
    });
  }

  /// Opens the Lag-Free Multi-Cam Podcast Studio (2-4 Cameras + AI Auto-Switch)
  Future<void> _openMultiCamStudio() async {
    if (_isAnyBusy) return;
    await _player.pause();
    _stopVirtualPlayback();

    final videoSet = <String>{};
    for (final c in _clips) {
      if (!_isImageClip(c) &&
          !_isBlackVideoClip(c) &&
          File(c.path).existsSync()) {
        videoSet.add(c.path);
      }
    }
    for (final m in _mediaPool) {
      if (m.kind == 'video' && File(m.path).existsSync()) {
        videoSet.add(m.path);
      }
    }
    final audioSet = <String>{};
    for (final m in _mediaPool) {
      if (m.kind == 'audio' && File(m.path).existsSync()) {
        audioSet.add(m.path);
      }
    }
    for (final l in _layers) {
      if (l.type == 'audio' && File(l.content).existsSync()) {
        audioSet.add(l.content);
      }
    }

    if (!mounted) return;
    final result = await showMultiCamStudioDialog(
      context,
      availableProjectVideos: videoSet.toList(),
      availableProjectAudios: audioSet.toList(),
    );
    if (result == null || !mounted) return;
    await _applyMultiCamResultToTimeline(result);
  }

  /// Applies Multi-Cam Studio cuts (V1 Auto-Cut OR V1–V4 Stacked Layers) using ORIGINAL full-res files!
  Future<void> _applyMultiCamResultToTimeline(MultiCamApplyResult res) async {
    if (res.cameras.isEmpty) return;

    for (final cam in res.cameras) {
      _addFileToMediaPool(cam.videoPath, silent: true);
      if (cam.micPath != null && File(cam.micPath!).existsSync()) {
        _addFileToMediaPool(cam.micPath!, silent: true);
      }
    }
    if (res.masterAudioPath != null &&
        File(res.masterAudioPath!).existsSync()) {
      _addFileToMediaPool(res.masterAudioPath!, silent: true);
    }

    _pushHistory();
    final stamp = DateTime.now().microsecondsSinceEpoch;

    if (res.applyMode == 'stacked_layers') {
      // STACKED MULTI-LAYER MODE: Cam 1 on V1, Cams 2-4 on V2/V3/V4 (Synced & Ready for Crop Split-Screen!)
      final cam0 = res.cameras.first;
      final baseClip = VideoClipItem(
        id: 'mc_v1_$stamp',
        path: cam0.videoPath,
        name: '${cam0.label} • ${p.basename(cam0.videoPath)}',
        startSec: cam0.offsetSec,
        durationSec: cam0.durationSec,
        sourceDurationSec: cam0.durationSec,
        hasAudio: true,
        isAudioLinked: true,
        isAudioMuted: res.masterAudioPath != null,
      );

      final stackedLayers = <TimelineLayer>[];
      for (int i = 1; i < res.cameras.length; i++) {
        final cam = res.cameras[i];
        final lid = 'mc_v${i + 1}_${stamp}_$i';
        final layer = TimelineLayer(
          id: lid,
          type: 'video',
          name: '${cam.label} • ${p.basename(cam.videoPath)}',
          content: cam.videoPath,
          startSec: cam.offsetSec,
          endSec: cam.offsetSec + cam.durationSec,
          position: 'center',
          size: 500,
          trackLane: i - 1,
        )..sourceDurationSec = cam.durationSec;
        stackedLayers.add(layer);
      }

      TimelineLayer? masterAudLayer;
      if (res.masterAudioPath != null &&
          File(res.masterAudioPath!).existsSync()) {
        final mDur = await ClipService.probeDurationSec(res.masterAudioPath!);
        masterAudLayer = TimelineLayer(
          id: 'mc_aud_$stamp',
          type: 'audio',
          name: 'Podcast Master Audio',
          content: res.masterAudioPath!,
          startSec: res.masterAudioOffsetSec,
          endSec: res.masterAudioOffsetSec + mDur,
          position: 'a2',
          trackLane: 0,
        )..sourceDurationSec = mDur;
      }

      if (!mounted) return;
      setState(() {
        _clips
          ..clear()
          ..add(baseClip);
        for (final l in stackedLayers) {
          _layers.add(l);
          _layerStyles[l.id] = LayerStyle();
        }
        if (masterAudLayer != null) {
          _layers.add(masterAudLayer);
          _layerStyles[masterAudLayer.id] = LayerStyle();
        }
        _selectedClipId = baseClip.id;
        _selectedLayerId = null;
        _selectedCaptionId = null;
        _currentPos = Duration.zero;
        _playheadPosNotifier.value = Duration.zero;
        _statusMessage =
            'Multi-Cam Stacked Ready! ${res.cameras.length} synced angles on V1–V${res.cameras.length} (Use Properties → Crop Video for Split-Screen!)';
        _showStatusCard = true;
      });
      for (final l in stackedLayers) {
        _ensureV2OverlayPreviewFrames(l, EffectsStore.of(l.id));
      }
      await _loadPreview(baseClip.path, autoPlay: false, clipId: baseClip.id);
      return;
    }

    // CLEAN PODCAST AUTO-CUT MODE (V1 Sequential Cuts + Smooth Continuous Audio Bed on A2!)
    final cutClips = <VideoClipItem>[];
    final useContinuousBed = res.continuousAudioBed;
    final bedAudioPath = (res.masterAudioPath != null &&
            File(res.masterAudioPath!).existsSync())
        ? res.masterAudioPath!
        : res.cameras.first.videoPath;
    final bedOffsetSec = (res.masterAudioPath != null &&
            File(res.masterAudioPath!).existsSync())
        ? res.masterAudioOffsetSec
        : res.cameras.first.offsetSec;

    for (int i = 0; i < res.cuts.length; i++) {
      final seg = res.cuts[i];
      final cam = res.cameras[seg.cameraIndex.clamp(0, res.cameras.length - 1)];
      final segDur = seg.durationSec;
      if (segDur < 0.12) continue;

      final trimStart = (seg.startSec - cam.offsetSec)
          .clamp(0.0, math.max<double>(0.0, cam.durationSec - 0.15))
          .toDouble();
      final clampedDur = math
          .min(segDur, math.max<double>(0.15, cam.durationSec - trimStart))
          .toDouble();

      cutClips.add(VideoClipItem(
        id: 'mc_cut_${stamp}_$i',
        path: cam.videoPath,
        name: '${cam.label} • ${p.basename(cam.videoPath)}',
        startSec: seg.startSec,
        durationSec: clampedDur,
        trimStartSec: trimStart,
        sourceDurationSec: cam.durationSec,
        hasAudio: true,
        isAudioLinked: true,
        isAudioMuted: useContinuousBed,
      ));
    }

    if (cutClips.isEmpty) return;

    final audioBedLayers = <TimelineLayer>[];
    if (useContinuousBed) {
      final hasExplicitMaster = res.masterAudioPath != null &&
          File(res.masterAudioPath!).existsSync();
      final linkedMicCams = res.cameras
          .where((c) => c.micPath != null && File(c.micPath!).existsSync())
          .toList();

      if (!hasExplicitMaster && linkedMicCams.isNotEmpty) {
        for (int m = 0; m < linkedMicCams.length; m++) {
          final cam = linkedMicCams[m];
          final mDur = await ClipService.probeDurationSec(cam.micPath!);
          if (mDur > 0.2) {
            audioBedLayers.add(TimelineLayer(
              id: 'mc_mic_${stamp}_$m',
              type: 'audio',
              name: '${cam.label} Mic • ${p.basename(cam.micPath!)}',
              content: cam.micPath!,
              startSec: cam.micOffsetSec,
              endSec: cam.micOffsetSec + mDur,
              position: 'a2',
              trackLane: m,
            )..sourceDurationSec = mDur);
          }
        }
      } else if (File(bedAudioPath).existsSync()) {
        final bedDur = await ClipService.probeDurationSec(bedAudioPath);
        if (bedDur > 0.2) {
          audioBedLayers.add(TimelineLayer(
            id: 'mc_bed_$stamp',
            type: 'audio',
            name: 'Multi-Cam Master Audio (Synced)',
            content: bedAudioPath,
            startSec: bedOffsetSec,
            endSec: bedOffsetSec + bedDur,
            position: 'a2',
            trackLane: 0,
          )..sourceDurationSec = bedDur);
        }
      }
    }

    if (!mounted) return;
    setState(() {
      _clips
        ..clear()
        ..addAll(cutClips);
      _cutTransitionsByClipId.clear();
      _cutDurationsByClipId.clear();
      for (final al in audioBedLayers) {
        _layers.add(al);
        _layerStyles[al.id] = LayerStyle();
      }
      _selectedClipId = cutClips.first.id;
      _playingClipId = cutClips.first.id;
      _selectedLayerId = null;
      _selectedCaptionId = null;
      _currentPos = Duration.zero;
      _playheadPosNotifier.value = Duration.zero;
      _statusMessage =
          'Multi-Cam Podcast Applied! ${cutClips.length} full-resolution angle cuts on V1${audioBedLayers.isNotEmpty ? " + ${audioBedLayers.length} synced audio track(s) on A2+" : ""} (Ctrl+Z Undo)';
      _showStatusCard = true;
    });
    await _loadPreview(
      cutClips.first.path,
      autoPlay: false,
      clipId: cutClips.first.id,
      seekLocalSec: cutClips.first.trimStartSec,
    );
  }

  /// Descript-Style Text-Based Video Editing:
  /// Non-destructively slices & ripple-deletes struck-through transcript time ranges across
  /// V1 Clips, V2+/A2+ Layers, C1/C2/C3 Captions, and Markers (100% Undoable with Ctrl+Z!).
  void _applyTextBasedRippleCuts(List<({double start, double end})> rawRanges) {
    if (_isProcessing || rawRanges.isEmpty) return;

    final sorted = List<({double start, double end})>.from(rawRanges)
      ..sort((a, b) => a.start.compareTo(b.start));
    final merged = <({double start, double end})>[];
    for (final r in sorted) {
      if (r.end - r.start < 0.06) continue;
      if (merged.isEmpty || r.start > merged.last.end + 0.08) {
        merged.add(r);
      } else {
        final prev = merged.removeLast();
        merged.add((start: prev.start, end: math.max(prev.end, r.end)));
      }
    }
    if (merged.isEmpty) return;

    double totalCutSec = 0.0;
    for (final r in merged) {
      totalCutSec += (r.end - r.start);
    }

    _pushHistory();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    int splitSeq = 0;

    setState(() {
      for (final cut in merged.reversed) {
        final cutS = cut.start;
        final cutE = cut.end;
        final cutDur = cutE - cutS;

        // A. Slice & Ripple V1 Clips
        final nextClips = <VideoClipItem>[];
        for (final c in _clips) {
          if (c.endSec <= cutS + 0.02) {
            nextClips.add(c);
          } else if (c.startSec >= cutE - 0.02) {
            c.startSec = (c.startSec - cutDur).clamp(0.0, 99999.0).toDouble();
            nextClips.add(c);
          } else if (c.startSec >= cutS - 0.02 && c.endSec <= cutE + 0.02) {
            continue;
          } else {
            final sp = c.speed > 0.05 ? c.speed : 1.0;
            final isStatic = _isImageClip(c) || _isBlackVideoClip(c);
            if (cutS - c.startSec >= 0.12) {
              final leftDur =
                  (cutS - c.startSec).clamp(0.1, c.durationSec).toDouble();
              final leftClip = c.copy(newId: c.id, newStartSec: c.startSec);
              leftClip.durationSec = leftDur;
              nextClips.add(leftClip);
            }
            if (c.endSec - cutE >= 0.12) {
              final rightDur =
                  (c.endSec - cutE).clamp(0.1, c.durationSec).toDouble();
              final rightId = '${c.id}_tc_${stamp}_${splitSeq++}';
              final rightClip = c.copy(
                newId: rightId,
                newStartSec: (cutE - cutDur).clamp(0.0, 99999.0).toDouble(),
              );
              rightClip.durationSec = rightDur;
              if (!isStatic) {
                final elapsedSrc = (cutE - c.startSec) * sp;
                rightClip.trimStartSec = (c.trimStartSec + elapsedSrc)
                    .clamp(0.0, math.max<double>(0.0, c.sourceDurationSec - 0.1))
                    .toDouble();
              }
              _copyEffectsTo(c.id, rightId);
              nextClips.add(rightClip);
            }
          }
        }
        _clips
          ..clear()
          ..addAll(nextClips);

        // B. Ripple Layers
        final nextLayers = <TimelineLayer>[];
        for (final l in _layers) {
          if (l.type == 'empty_video' || l.type == 'empty_audio') {
            nextLayers.add(l);
            continue;
          }
          if (l.endSec <= cutS + 0.02) {
            nextLayers.add(l);
          } else if (l.startSec >= cutE - 0.02) {
            if (l.type == 'nest') {
              l.shiftTiming(-cutDur);
            } else {
              final dur = l.endSec - l.startSec;
              l.startSec = (l.startSec - cutDur).clamp(0.0, 99999.0).toDouble();
              l.endSec = l.startSec + dur;
            }
            nextLayers.add(l);
          } else if (l.startSec >= cutS - 0.02 && l.endSec <= cutE + 0.02) {
            _layerStyles.remove(l.id);
            continue;
          } else {
            final ov = (math.min(l.endSec, cutE) - math.max(l.startSec, cutS))
                .clamp(0.0, cutDur);
            final newDur = ((l.endSec - l.startSec) - ov).clamp(0.2, 99999.0);
            if (l.startSec > cutS) l.startSec = cutS;
            l.endSec = l.startSec + newDur;
            nextLayers.add(l);
          }
        }
        _layers
          ..clear()
          ..addAll(nextLayers);

        // C. Ripple Captions across C1 + Extra Tracks
        void rippleCapList(List<CaptionItem> list) {
          final kept = <CaptionItem>[];
          for (final cap in list) {
            final mid = (cap.startSec + cap.endSec) * 0.5;
            if (mid >= cutS - 0.02 && mid <= cutE + 0.02) continue;
            if (cap.startSec >= cutE - 0.02) {
              final d = cap.endSec - cap.startSec;
              cap.startSec =
                  (cap.startSec - cutDur).clamp(0.0, 99999.0).toDouble();
              cap.endSec = cap.startSec + d;
            } else if (cap.endSec > cutS) {
              cap.endSec = math.max(cap.startSec + 0.15, cutS);
            }
            kept.add(cap);
          }
          list
            ..clear()
            ..addAll(kept);
        }

        rippleCapList(_captions);
        for (final tr in _extraCaptionTracks) {
          rippleCapList(tr.captions);
        }

        // D. Ripple Timeline Markers
        _markers.removeWhere((m) => m.timeSec >= cutS && m.timeSec <= cutE);
        for (final m in _markers) {
          if (m.timeSec > cutE) {
            m.timeSec = (m.timeSec - cutDur).clamp(0.0, 99999.0).toDouble();
          }
        }
      }

      _pruneOrphanedTransitions();
      _syncRawCaptionsAfterEdit();
      _captionListRev++;
      _selectedCaptionId = null;
      _statusMessage =
          'Text-Based Edit Applied: Cut ${merged.length} section(s), saved ${totalCutSec.toStringAsFixed(1)}s (Ctrl+Z Undo)';
      _showStatusCard = true;
    });
    _syncPreviewAfterTimelineEdit();
  }

  /// Adds AI-detected Chapters or Beat Markers cleanly onto the Timeline ruler
  void _addOfflineAiMarkers(
    List<TimelineMarker> newMarkers, {
    String statusPrefix = 'AI Markers',
    bool replaceExistingBeatMarkers = false,
  }) {
    if (newMarkers.isEmpty) return;
    _pushHistory();
    setState(() {
      if (replaceExistingBeatMarkers) {
        _markers.removeWhere((m) => m.id.startsWith('beat_'));
      }
      _markers.addAll(newMarkers);
      _markers.sort((a, b) => a.timeSec.compareTo(b.timeSec));
      _statusMessage = replaceExistingBeatMarkers
          ? '$statusPrefix: Placed ${newMarkers.length} Beat Marker(s) on Timeline — ready for Auto-Cut or Beat-Sync!'
          : '$statusPrefix: Added ${newMarkers.length} marker(s) on Timeline (Use YT Chapters button to copy/export!)';
      _showStatusCard = true;
    });
  }

  /// Opens a 1-Click 9:16 Viral Short Sequence Tab pre-trimmed to the AI-detected highlight + synced captions!
  Future<void> _createViralShortSequence({
    required String title,
    required double startSec,
    required double endSec,
  }) async {
    final activeClip =
        _clipAtTime((startSec + endSec) * 0.5) ?? _activePreviewClip;
    if (activeClip == null || !File(activeClip.path).existsSync()) {
      _setStatus('Add a video clip on V1 first.');
      return;
    }

    _flushPendingHistory();
    _saveCurrentSequenceState();
    _stopVirtualPlayback();
    await _player.pause();

    final clipDur = (endSec - startSec).clamp(1.0, 180.0).toDouble();
    final sp = activeClip.speed > 0.05 ? activeClip.speed : 1.0;
    final relStart =
        (startSec - activeClip.startSec).clamp(0.0, activeClip.durationSec);
    final newTrimStart = (activeClip.trimStartSec + relStart * sp)
        .clamp(0.0, math.max<double>(0.0, activeClip.sourceDurationSec - 0.5))
        .toDouble();
    final safeDur = math
        .min(
          clipDur,
          math.max<double>(
              0.5, (activeClip.sourceDurationSec - newTrimStart) / sp),
        )
        .toDouble();

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final shortClip = VideoClipItem(
      id: 'short_v1_$stamp',
      path: activeClip.path,
      name: p.basename(activeClip.path),
      startSec: 0.0,
      durationSec: safeDur,
      trimStartSec: newTrimStart,
      sourceDurationSec: activeClip.sourceDurationSec,
      speed: activeClip.speed,
      hasAudio: activeClip.hasAudio,
      isAudioLinked: activeClip.isAudioLinked,
      isAudioMuted: activeClip.isAudioMuted,
      volume: activeClip.volume,
    );

    final shortCaps = <CaptionItem>[];
    for (final c in _captions) {
      if (c.endSec <= startSec + 0.05 || c.startSec >= endSec - 0.05) continue;
      final ns = (c.startSec - startSec).clamp(0.0, safeDur).toDouble();
      final ne = (c.endSec - startSec).clamp(ns + 0.15, safeDur).toDouble();
      shortCaps.add(CaptionItem(
        id: 'sc_${stamp}_${shortCaps.length}',
        startSec: ns,
        endSec: ne,
        text: c.text,
      ));
    }

    final shortStyle = _captionStyle.copy()
      ..yPosition = 0.72
      ..xPosition = 0.50
      ..fontSize = 36.0;

    final cleanTitle =
        title.length > 26 ? '${title.substring(0, 25)}…' : title;
    final newSeqId = 'seq_short_$stamp';
    final newSeq = _SequenceData(
      id: newSeqId,
      name: cleanTitle,
      clips: [shortClip],
      selectedClipId: shortClip.id,
      captions: shortCaps,
      rawCaptions: _buildRawBaseCaptions(shortCaps),
      captionStyle: shortStyle,
      aspectRatioMode: '9:16',
      aspectFitMode: 'crop',
      fps: _currentVideoFps,
      videoAspectRatio: 9.0 / 16.0,
      resolutionBadge: '1080x1920',
      previewPath: shortClip.path,
    );

    setState(() {
      _sequenceCounter++;
      _sequences.add(newSeq);
      _activeSequenceIndex = _sequences.length - 1;
      _activeSequenceName = newSeq.name;
      _aspectRatioMode = '9:16';
      _aspectFitMode = 'crop';
      _safeZoneMode = 'reels';
      _videoAspectRatio = 9.0 / 16.0;
      _videoResolutionBadge = '1080x1920';
      _clips
        ..clear()
        ..add(shortClip);
      _selectedClipId = shortClip.id;
      _playingClipId = shortClip.id;
      _layers.clear();
      _disposeAllAudioLayerPlayers();
      _layerStyles.clear();
      _captions
        ..clear()
        ..addAll(shortCaps);
      _rawCaptions
        ..clear()
        ..addAll(newSeq.rawCaptions);
      _extraCaptionTracks.clear();
      _activeCaptionTrackId = 'C1';
      _captionStyle = shortStyle;
      _markers.clear();
      _cutTransitionsByClipId.clear();
      _cutDurationsByClipId.clear();
      _currentPos = Duration.zero;
      _playheadPosNotifier.value = Duration.zero;
      _captionListRev++;
      _hasUnsavedChanges = true;
      _undoStack.clear();
      _redoStack.clear();
      _statusMessage =
          'Opened Viral 9:16 Short Tab "$cleanTitle" (${safeDur.toStringAsFixed(1)}s + ${shortCaps.length} synced captions)!';
      _showStatusCard = true;
    });
    _syncHistoryBaseline();
    await _loadPreview(
      shortClip.path,
      autoPlay: false,
      clipId: shortClip.id,
      seekLocalSec: shortClip.trimStartSec,
    );
  }

  /// Auto Beat-Sync V1 Clips/Photos: aligns & trims V1 clips cleanly onto detected music beats!
  void _autoBeatSyncV1Clips(List<double> beatsSec, int beatsPerCut) {
    if (_isProcessing || _clips.isEmpty || beatsSec.length < 2) {
      _setStatus('Add clips/photos to V1 and detect beats first.');
      return;
    }
    final step = beatsPerCut.clamp(1, 16);
    final beatCuts = <double>[0.0];
    for (int i = step; i < beatsSec.length; i += step) {
      if (beatsSec[i] - beatCuts.last >= 0.35) {
        beatCuts.add(beatsSec[i]);
      }
    }
    if (beatCuts.length < 2) return;

    _pushHistory();
    setState(() {
      _clips.sort((a, b) => a.startSec.compareTo(b.startSec));
      for (int i = 0; i < _clips.length && i < beatCuts.length - 1; i++) {
        final clip = _clips[i];
        final targetStart = beatCuts[i];
        final targetDur = (beatCuts[i + 1] - targetStart).clamp(0.35, 9999.0);
        clip.startSec = targetStart;
        if (_isImageClip(clip) || _isBlackVideoClip(clip)) {
          clip.durationSec = targetDur;
        } else {
          final maxDur = math.max<double>(
            0.35,
            (clip.sourceDurationSec - clip.trimStartSec) /
                (clip.speed > 0.05 ? clip.speed : 1.0),
          );
          clip.durationSec = math.min(targetDur, maxDur);
        }
      }
      _statusMessage =
          'Beat-Synced ${_clips.length} V1 clip(s) cleanly onto every $step beats! (Ctrl+Z Undo)';
      _showStatusCard = true;
    });
  }

  /// Auto-Cut / Razor-Split V1 Video directly on every Beat Marker (100% Non-Destructive + Ctrl+Z Undo!)
  void _autoCutV1OnBeats(List<double> beatTimes, {bool addBeatFlash = false}) {
    if (_isProcessing || _clips.isEmpty || beatTimes.isEmpty) {
      _setStatus('Add a video on V1 and mark beats first.');
      return;
    }

    final sortedBeats = List<double>.from(beatTimes)..sort();
    _pushHistory();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    int splitSeq = 0;
    int cutsApplied = 0;

    setState(() {
      for (final beatSec in sortedBeats) {
        final idx = _clips.indexWhere(
          (c) => beatSec > c.startSec + 0.18 && beatSec < c.endSec - 0.18,
        );
        if (idx == -1) continue;

        final c = _clips[idx];
        final sp = c.speed > 0.05 ? c.speed : 1.0;
        final isStatic = _isImageClip(c) || _isBlackVideoClip(c);
        final leftDur = (beatSec - c.startSec).clamp(0.15, c.durationSec).toDouble();
        final rightDur = (c.endSec - beatSec).clamp(0.15, c.durationSec).toDouble();

        final rightId = '${c.id}_bc_${stamp}_${splitSeq++}';
        final rightClip = c.copy(newId: rightId, newStartSec: beatSec);
        rightClip.durationSec = rightDur;
        if (!isStatic) {
          final elapsedSrc = leftDur * sp;
          rightClip.trimStartSec = (c.trimStartSec + elapsedSrc)
              .clamp(0.0, math.max<double>(0.0, c.sourceDurationSec - 0.1))
              .toDouble();
        }
        c.durationSec = leftDur;
        _copyEffectsTo(c.id, rightId);

        final oldRightTr = _cutTransitionsByClipId.remove(c.id);
        final oldRightDur = _cutDurationsByClipId.remove(c.id);
        if (oldRightTr != null) {
          _cutTransitionsByClipId[rightId] = oldRightTr;
          if (oldRightDur != null) _cutDurationsByClipId[rightId] = oldRightDur;
        }
        if (addBeatFlash) {
          _cutTransitionsByClipId[c.id] = 'fadewhite';
          _cutDurationsByClipId[c.id] = 0.22;
        }

        _clips.insert(idx + 1, rightClip);
        cutsApplied++;
      }
      _clips.sort((a, b) => a.startSec.compareTo(b.startSec));
      _statusMessage = cutsApplied > 0
          ? 'Auto-Cut V1 on $cutsApplied Beat Marker(s)${addBeatFlash ? " + Flash Transitions" : ""}! (Ctrl+Z Undo)'
          : 'No Beat Markers fell inside V1 clips (make sure V1 spans the beat markers).';
      _showStatusCard = true;
    });
  }

  /// Compact Premiere Pro-style Multi-Sequence Tab Strip right above the Timeline
  Widget _buildSequenceTabBar() {
    final th = StudioTheme.current;
    return Container(
      height: 27,
      margin: const EdgeInsets.fromLTRB(10, 2, 10, 0),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: th.bgInput,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(9)),
        border: Border(
          top: BorderSide(color: th.border),
          left: BorderSide(color: th.border),
          right: BorderSide(color: th.border),
        ),
      ),
      child: Row(
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 4, right: 6),
            child: Icon(Icons.view_timeline_rounded,
                size: 12.5, color: Color(0xFF06B6D4)),
          ),
          Expanded(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: _sequences.length,
              itemBuilder: (ctx, i) {
                final isActive = i == _activeSequenceIndex;
                final seq = _sequences[i];
                final title = isActive ? _activeSequenceName : seq.name;
                final ratio =
                    isActive ? _aspectRatioMode : seq.aspectRatioMode;
                final clipCount = isActive ? _clips.length : seq.clips.length;

                return GestureDetector(
                  onTap: () => _switchToSequence(i),
                  onDoubleTap: () => _renameSequenceDialog(i),
                  child: Container(
                    margin: const EdgeInsets.only(right: 4, top: 3),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: isActive ? th.bgHeader : Colors.transparent,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(6),
                      ),
                      border: Border(
                        top: BorderSide(
                          color: isActive ? th.accent : Colors.transparent,
                          width: isActive ? 2.0 : 1.0,
                        ),
                        left: BorderSide(
                          color: isActive ? th.border : Colors.transparent,
                        ),
                        right: BorderSide(
                          color: isActive ? th.border : Colors.transparent,
                        ),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 11.0,
                            fontWeight:
                                isActive ? FontWeight.bold : FontWeight.w500,
                            color: isActive
                                ? const Color(0xFF06B6D4)
                                : Colors.white60,
                          ),
                        ),
                        if (ratio != 'auto') ...[
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 0.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFFA855F7).withAlpha(35),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              ratio,
                              style: const TextStyle(
                                fontSize: 11.0,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFD8B4FE),
                              ),
                            ),
                          ),
                        ],
                        if (clipCount > 0) ...[
                          const SizedBox(width: 4),
                          Text(
                            '($clipCount)',
                            style: const TextStyle(
                              fontSize: 11.0,
                              color: Colors.white38,
                            ),
                          ),
                        ],
                        if (_sequences.length > 1) ...[
                          const SizedBox(width: 5),
                          Tooltip(
                            message: 'Close $title',
                            child: InkWell(
                              onTap: () => _closeSequenceTab(i),
                              child: const Icon(
                                Icons.close_rounded,
                                size: 11,
                                color: Colors.white38,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          if (_markers.isNotEmpty)
            Tooltip(
              message:
                  '1-Click YouTube Chapters Preview, Copy & Export .TXT (${_markers.length} markers)',
              child: InkWell(
                onTap: _isAnyBusy ? null : _showYouTubeChaptersDialog,
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  margin: const EdgeInsets.only(left: 4),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withAlpha(32),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                        color: const Color(0xFFEF4444).withAlpha(125)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.bookmarks_rounded,
                          size: 11, color: Color(0xFFFCA5A5)),
                      const SizedBox(width: 3),
                      Text(
                        'YT Chapters (${_markers.length})',
                        style: const TextStyle(
                          fontSize: 11.0,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFFECACA),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Tooltip(
            message: 'New Sequence Tab (Double-click tab to rename)',
            child: InkWell(
              onTap: _isAnyBusy ? null : _showNewSequenceDialog,
              borderRadius: BorderRadius.circular(4),
              child: Container(
                margin: const EdgeInsets.only(left: 4),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF06B6D4).withAlpha(28),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                      color: const Color(0xFF06B6D4).withAlpha(110)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_rounded, size: 12, color: Color(0xFF06B6D4)),
                    SizedBox(width: 2),
                    Text(
                      'New Seq',
                      style: TextStyle(
                        fontSize: 11.0,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF06B6D4),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Premiere Pro style: Create a New Sequence (Resolution, Ratio, FPS + optional default Black Video)
  Future<void> _showNewSequenceDialog() async {
    final nameCtrl =
        TextEditingController(text: 'Sequence 0${_sequenceCounter + 1}');
    String seqRatio = _aspectRatioMode == 'auto' ? '16:9' : _aspectRatioMode;
    int seqHeight = 1080;
    int seqFps = 30;
    bool includeBlackVideo = true;
    double blackDurSec = 30.0;

    final result = await showDialog<
        ({
          String name,
          String ratio,
          int height,
          int fps,
          bool addBlack,
          double blackDur,
        })?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: StudioTheme.current.bgPanel,
          title: const Row(
            children: [
              Icon(Icons.video_settings_rounded,
                  size: 17, color: Color(0xFF06B6D4)),
              SizedBox(width: 8),
              Text('New Sequence Settings', style: TextStyle(fontSize: 13.5)),
            ],
          ),
          content: SizedBox(
            width: 350,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nameCtrl,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Sequence Name',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: seqRatio,
                  isDense: true,
                  dropdownColor: StudioTheme.current.bgPanel,
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Aspect Ratio'),
                  items: const [
                    DropdownMenuItem(
                        value: '16:9', child: Text('16:9 Horizontal (YouTube)')),
                    DropdownMenuItem(
                        value: '9:16',
                        child: Text('9:16 Vertical (Shorts / Reels)')),
                    DropdownMenuItem(
                        value: '1:1', child: Text('1:1 Square (Instagram)')),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => seqRatio = v ?? '16:9'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: seqHeight,
                        isDense: true,
                        dropdownColor: StudioTheme.current.bgPanel,
                        style:
                            const TextStyle(fontSize: 12, color: Colors.white),
                        decoration:
                            const InputDecoration(labelText: 'Resolution'),
                        items: const [
                          DropdownMenuItem(value: 2160, child: Text('4K (2160p)')),
                          DropdownMenuItem(value: 1080, child: Text('1080p HD')),
                          DropdownMenuItem(value: 720, child: Text('720p HD')),
                        ],
                        onChanged: (v) =>
                            setDialogState(() => seqHeight = v ?? 1080),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: seqFps,
                        isDense: true,
                        dropdownColor: StudioTheme.current.bgPanel,
                        style:
                            const TextStyle(fontSize: 12, color: Colors.white),
                        decoration: const InputDecoration(labelText: 'FPS'),
                        items: const [
                          DropdownMenuItem(value: 24, child: Text('24 fps')),
                          DropdownMenuItem(value: 30, child: Text('30 fps')),
                          DropdownMenuItem(value: 60, child: Text('60 fps')),
                        ],
                        onChanged: (v) =>
                            setDialogState(() => seqFps = v ?? 30),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                StudioCompactToggle(
                  label: 'Include Default Black Video Track',
                  subtitle: 'Stretchable black canvas on V1 (drag edge to extend)',
                  value: includeBlackVideo,
                  activeColor: const Color(0xFF06B6D4),
                  onChanged: (v) =>
                      setDialogState(() => includeBlackVideo = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(
                ctx,
                (
                  name: nameCtrl.text.trim().isEmpty
                      ? 'Sequence 0${_sequenceCounter + 1}'
                      : nameCtrl.text.trim(),
                  ratio: seqRatio,
                  height: seqHeight,
                  fps: seqFps,
                  addBlack: includeBlackVideo,
                  blackDur: blackDurSec,
                ),
              ),
              icon: const Icon(Icons.add_to_queue_rounded, size: 14),
              label: const Text('Create Sequence'),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    if (result == null) return;

    // Preserve everything in the current sequence tab before creating the new tab!
    _flushPendingHistory();
    _saveCurrentSequenceState();
    await _player.pause();

    final canvas =
        FFmpegService.resolveTargetCanvas(result.height, result.ratio);
    final w = canvas?.width ?? 1920;
    final h = canvas?.height ?? 1080;
    final newSeqId = 'seq_${DateTime.now().microsecondsSinceEpoch}';

    final newSeq = _SequenceData(
      id: newSeqId,
      name: result.name,
      aspectRatioMode: result.ratio,
      fps: result.fps.toDouble(),
      videoAspectRatio: w / h,
      resolutionBadge: '${w}x$h',
    );

    setState(() {
      _sequenceCounter++;
      _sequences.add(newSeq);
      _activeSequenceIndex = _sequences.length - 1;
      _activeSequenceName = newSeq.name;
      _aspectRatioMode = newSeq.aspectRatioMode;
      _aspectFitMode = newSeq.aspectFitMode;
      _currentVideoFps = newSeq.fps;
      _videoAspectRatio = newSeq.videoAspectRatio;
      _videoResolutionBadge = newSeq.resolutionBadge;
      _clips.clear();
      _selectedClipId = null;
      _layers.clear();
      _disposeAllAudioLayerPlayers();
      _layerStyles.clear();
      _layerFontFamilies.clear();
      _selectedLayerId = null;
      _captions.clear();
      _rawCaptions.clear();
      _extraCaptionTracks.clear();
      _extraCaptionFontFamilies.clear();
      _activeCaptionTrackId = 'C1';
      _selectedCaptionId = null;
      _markers.clear();
      _cutTransitionsByClipId.clear();
      _cutDurationsByClipId.clear();
      _selectedCutClipId = null;
      _activeSrtPath = null;
      _previewPath = null;
      _playingClipId = null;
      _isPlaying = false;
      _currentPos = Duration.zero;
      _playheadPosNotifier.value = Duration.zero;
      _totalDur = const Duration(seconds: 30);
      _timelineInSec = null;
      _timelineOutSec = null;
      _brightness = 0.0;
      _contrast = 1.0;
      _saturation = 1.0;
      _colorWarmth = 0.0;
      _colorVignette = 0.0;
      _colorSharpen = 0.0;
      _filmGrain = 0.0;
      _softGlow = 0.0;
      _rgbSplit = 0.0;
      _activeVideoEffect = 'none';
      _videoEffectIntensity = 0.80;
      _selectedColorPreset = 'Default (Reset)';
      _customLutPath = null;
      _selectedBuiltInLutId = null;
      _activeLutPreviewMatrix = null;
      _lutIntensity = 1.0;
      _cinematicBarsEnabled = false;
      _fadeInSec = 0.0;
      _fadeOutSec = 0.0;
      _hasUnsavedChanges = true;
      _undoStack.clear();
      _redoStack.clear();
      _hasPendingHistoryChange = false;
      _historyCoalesceTimer?.cancel();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncHistoryBaseline();
      });
      _mediaPool.add(_MediaPoolItem(
        id: 'pool_$newSeqId',
        path: 'sequence://$newSeqId',
        name: result.name,
        kind: 'sequence',
        binName: _activeBinFilter == 'ALL' ? _bins.first : _activeBinFilter,
        durationSec: result.addBlack ? result.blackDur : 0.0,
        resolution: '${w}×$h',
        fps: result.fps.toDouble(),
        extraInfo: result.ratio,
      ));
      _statusMessage =
          'Created & opened "${result.name}" (${w}x$h @ ${result.fps}fps) — previous sequence preserved!';
      _showStatusCard = true;
    });

    if (result.addBlack) {
      await _generateAndAddBlackVideo(
        width: w,
        height: h,
        fps: result.fps,
        initialDurationSec: result.blackDur,
        colorHex: 'black',
        displayName: 'Black Video (${result.ratio})',
        addToTimelineImmediately: true,
      );
    }
  }

  /// Premiere Pro style: Create a stretchable Black Video / Color Matte
  Future<void> _showCreateBlackVideoDialog() async {
    String ratio = _aspectRatioMode == 'auto' ? '16:9' : _aspectRatioMode;
    double durSec = 30.0;
    String colorKey = 'black';
    bool addToTimeline = true;

    final picked = await showDialog<
        ({
          String ratio,
          double durSec,
          String colorKey,
          bool addToTimeline,
        })?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: StudioTheme.current.bgPanel,
          title: const Row(
            children: [
              Icon(Icons.crop_din_rounded, size: 17, color: Colors.white),
              SizedBox(width: 8),
              Text('New Black Video / Matte',
                  style: TextStyle(fontSize: 13.5)),
            ],
          ),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Adds a solid black canvas clip you can stretch to any duration on the timeline (drag right edge).',
                  style: TextStyle(fontSize: 11.5, color: Colors.white60),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: ratio,
                  isDense: true,
                  dropdownColor: StudioTheme.current.bgPanel,
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Aspect Ratio'),
                  items: const [
                    DropdownMenuItem(
                        value: '16:9', child: Text('16:9 Horizontal (1920×1080)')),
                    DropdownMenuItem(
                        value: '9:16', child: Text('9:16 Vertical (1080×1920)')),
                    DropdownMenuItem(
                        value: '1:1', child: Text('1:1 Square (1080×1080)')),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => ratio = v ?? '16:9'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: colorKey,
                  isDense: true,
                  dropdownColor: StudioTheme.current.bgPanel,
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Matte Color'),
                  items: const [
                    DropdownMenuItem(
                        value: 'black', child: Text('Pure Black (#000000)')),
                    DropdownMenuItem(
                        value: '#0F172A', child: Text('Dark Slate (#0F172A)')),
                    DropdownMenuItem(
                        value: '#FFFFFF', child: Text('Pure White (#FFFFFF)')),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => colorKey = v ?? 'black'),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Initial Length (Stretchable):',
                        style: TextStyle(fontSize: 11, color: Colors.white70)),
                    Text(
                      '${durSec.round()}s',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Consolas',
                        color: Color(0xFF06B6D4),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: durSec,
                  min: 5,
                  max: 300,
                  divisions: 59,
                  activeColor: const Color(0xFF06B6D4),
                  onChanged: (v) => setDialogState(() => durSec = v),
                ),
                StudioCompactToggle(
                  label: 'Add Directly to Timeline (V1)',
                  value: addToTimeline,
                  activeColor: const Color(0xFF06B6D4),
                  boxed: true,
                  onChanged: (v) =>
                      setDialogState(() => addToTimeline = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(
                ctx,
                (
                  ratio: ratio,
                  durSec: durSec,
                  colorKey: colorKey,
                  addToTimeline: addToTimeline,
                ),
              ),
              icon: const Icon(Icons.add_rounded, size: 14),
              label: const Text('Create Black Video'),
            ),
          ],
        ),
      ),
    );

    if (picked == null) return;
    final canvas = FFmpegService.resolveTargetCanvas(1080, picked.ratio);
    final w = canvas?.width ?? 1920;
    final h = canvas?.height ?? 1080;

    await _generateAndAddBlackVideo(
      width: w,
      height: h,
      fps: _currentVideoFps.round().clamp(24, 60),
      initialDurationSec: picked.durSec,
      colorHex: picked.colorKey,
      displayName: picked.colorKey == 'black'
          ? 'Black Video (${picked.ratio})'
          : 'Color Matte (${picked.ratio})',
      addToTimelineImmediately: picked.addToTimeline,
    );
  }

  Future<void> _generateAndAddBlackVideo({
    required int width,
    required int height,
    required int fps,
    required double initialDurationSec,
    required String colorHex,
    required String displayName,
    required bool addToTimelineImmediately,
  }) async {
    if (_isProcessing) return;
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.25;
      _statusMessage = 'Creating $displayName (${width}x$height)...';
    });
    _syncSpinner();
    try {
      final path = await FFmpegService.createBlackVideo(
        width: width,
        height: height,
        fps: fps,
        sourceClipSec: 5.0,
        colorHex: colorHex,
        customName:
            colorHex == 'black' ? 'black_video_${width}x$height' : 'color_matte_${width}x$height',
      );

      final targetBin =
          _activeBinFilter == 'ALL' ? _bins.first : _activeBinFilter;
      int blkBytes = 0;
      try {
        blkBytes = File(path).lengthSync();
      } catch (_) {}
      setState(() {
        _mediaPool.add(_MediaPoolItem(
          id: 'blk_${DateTime.now().microsecondsSinceEpoch}',
          path: path,
          name: displayName,
          kind: 'black_video',
          binName: targetBin,
          durationSec: initialDurationSec,
          resolution: '${width}×$height',
          fps: fps.toDouble(),
          fileSizeBytes: blkBytes,
          extraInfo: 'Stretchable',
        ));
      });

      if (addToTimelineImmediately) {
        _pushHistory();
        double startAt = 0.0;
        for (final c in _clips) {
          if (c.endSec > startAt) startAt = c.endSec;
        }
        final clip = VideoClipItem(
          id: 'blkclip_${DateTime.now().microsecondsSinceEpoch}',
          path: path,
          name: displayName,
          startSec: startAt,
          durationSec: initialDurationSec,
          sourceDurationSec: 36000.0, // Stretchable up to 10 hours!
          hasAudio: false,
          isAudioLinked: false,
        );
        setState(() {
          _clips.add(clip);
          _selectedClipId = clip.id;
          _selectedClipTarget = 'video';
          _selectedLayerId = null;
          _selectedCaptionId = null;
          _selectedTab = 0;
          _statusMessage =
              'Added $displayName (${initialDurationSec.round()}s) — drag right edge to stretch!';
        });
        await _loadPreview(path, autoPlay: false);
      } else {
        setState(() {
          _statusMessage =
              'Created $displayName in Resources (Drag to Timeline & stretch freely)';
        });
      }
    } catch (e) {
      _setStatus('Error creating Black Video: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  /// 1-Click Remove Green Screen for ANY externally imported green screen video
  /// (works from Resources Panel, V1 Video Clips, AND V2+ Video Layers!).
  Future<void> _handleRemoveVideoGreenScreen(
    String videoPath, {
    VideoClipItem? targetClip,
    TimelineLayer? targetLayer,
  }) async {
    if (_isAnyBusy || !File(videoPath).existsSync()) return;
    if (_isImagePath(videoPath)) {
      await _handleRemoveImageBackground(videoPath, targetLayer: targetLayer);
      return;
    }

    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.06;
      _statusMessage =
          'Detecting green shade & removing Green Screen: ${p.basename(videoPath)}...';
    });
    _syncSpinner();

    try {
      final res = await FFmpegService.removeVideoGreenScreen(
        videoPath,
        onProgress: (prog) {
          if (mounted) {
            setState(() {
              _progress = (0.06 + prog * 0.92).clamp(0.06, 0.99);
              _statusMessage =
                  'Removing Green Screen (${(prog * 100).round()}%): ${p.basename(videoPath)}...';
            });
          }
        },
      );

      if (!mounted) return;
      final outPath = res.outputPath;
      _addFileToMediaPool(outPath);

      if (targetLayer != null) {
        // Case 1: V2+ Video Layer -> update in-place to transparent RGBA .mov & refresh Live Preview!
        _pushHistory();
        final fx = EffectsStore.of(targetLayer.id);
        fx.chromaKeyEnabled = false; // Already 100% transparent RGBA!
        _v2OverlayPreviewCache.remove(targetLayer.id);
        setState(() {
          targetLayer.content = outPath;
          targetLayer.name = p.basename(outPath);
          _lastOutputPath = outPath;
          _statusMessage =
              'Green Screen Removed (${res.detectedHex}) -> V2 Layer is now Transparent! (Ctrl+Z Undo)';
          _showStatusCard = true;
        });
        _ensureV2OverlayPreviewFrames(targetLayer, fx);
      } else if (targetClip != null) {
        // Case 2: V1 Video Clip
        final dur = await ClipService.probeDurationSec(outPath);
        if (!mounted) return;
        if (_clips.length >= 2) {
          // Another video exists on V1 -> automatically promote transparent clip onto V2 right over V1!
          _pushHistory();
          final remainingClips =
              _clips.where((c) => c.id != targetClip.id).toList()
                ..sort((a, b) => a.startSec.compareTo(b.startSec));
          final firstV1 = remainingClips.first;
          final placeAt = (_currentSec >= firstV1.startSec &&
                  _currentSec < firstV1.endSec)
              ? _currentSec
              : firstV1.startSec;

          final layerId = 'gs_v2_${DateTime.now().microsecondsSinceEpoch}';
          final newLayer = TimelineLayer(
            id: layerId,
            type: 'video',
            name: p.basename(outPath),
            content: outPath,
            startSec: placeAt,
            endSec: placeAt + dur,
            position: 'center',
            size: 500,
            trackLane: 0,
          )..sourceDurationSec = dur;

          final fx = EffectsStore.of(layerId);
          fx.chromaKeyEnabled = false;

          setState(() {
            _clips.removeWhere((c) => c.id == targetClip.id);
            _layers.add(newLayer);
            _layerStyles[layerId] = LayerStyle();
            _selectedLayerId = layerId;
            _selectedClipId = null;
            _selectedCaptionId = null;
            _lastOutputPath = outPath;
            _statusMessage =
                'Green Screen Removed (${res.detectedHex}) & moved to V2 Overlay (${placeAt.toStringAsFixed(1)}s) — Live Transparent Preview Ready!';
            _showStatusCard = true;
          });
          _ensureV2OverlayPreviewFrames(newLayer, fx);
          await _loadPreview(firstV1.path, autoPlay: false, clipId: firstV1.id);
        } else {
          // Only clip on V1 -> replace cleanly in-place with transparent .mov
          await _replaceClipInTimeline(targetClip, outPath, autoPlay: false);
          if (mounted) {
            setState(() {
              _lastOutputPath = outPath;
              _statusMessage =
                  'Green Screen Removed (${res.detectedHex}): ${p.basename(outPath)} — Move to V2 above any footage! (Ctrl+Z Undo)';
              _showStatusCard = true;
            });
          }
        }
      } else {
        // Case 3: Clicked "NoGreen" in Resources Panel
        if (_clips.isNotEmpty) {
          // V1 already has video -> place transparent overlay directly on V2 at Playhead!
          final dur = await ClipService.probeDurationSec(outPath);
          if (!mounted) return;
          _pushHistory();
          final layerId = 'gs_v2_${DateTime.now().microsecondsSinceEpoch}';
          final startAt = _currentSec.clamp(0.0, 99999.0).toDouble();
          final newLayer = TimelineLayer(
            id: layerId,
            type: 'video',
            name: p.basename(outPath),
            content: outPath,
            startSec: startAt,
            endSec: startAt + dur,
            position: 'center',
            size: 500,
            trackLane: 0,
          )..sourceDurationSec = dur;

          final fx = EffectsStore.of(layerId);
          fx.chromaKeyEnabled = false;

          setState(() {
            _layers.add(newLayer);
            _layerStyles[layerId] = LayerStyle();
            _selectedLayerId = layerId;
            _selectedClipId = null;
            _selectedCaptionId = null;
            _selectedTab = 0;
            _lastOutputPath = outPath;
            _statusMessage =
                'Green Screen Removed (${res.detectedHex}) & added on V2 (${startAt.toStringAsFixed(1)}s) — Live Transparent Preview Ready!';
            _showStatusCard = true;
          });
          _ensureV2OverlayPreviewFrames(newLayer, fx);
        } else {
          setState(() {
            _lastOutputPath = outPath;
            _statusMessage =
                'Green Screen Removed (${res.detectedHex})! Saved to Resources: ${p.basename(outPath)}';
            _showStatusCard = true;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        _setStatus('Remove Green Screen Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  /// 1-Click AI Background Removal for any imported Image (Resources or Timeline Layer)
  Future<void> _handleRemoveImageBackground(
    String imagePath, {
    TimelineLayer? targetLayer,
  }) async {
    if (_isAnyBusy || !File(imagePath).existsSync()) return;
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.12;
      _statusMessage =
          'Removing background: ${p.basename(imagePath)}...';
    });
    _syncSpinner();

    try {
      final outPath = await AiToolsService.removeImageBackground(
        imagePath,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusMessage = msg;
              _progress = prog;
            });
          }
        },
      );

      if (!mounted) return;
      _addFileToMediaPool(outPath);

      if (targetLayer != null) {
        _pushHistory();
        setState(() {
          targetLayer.content = outPath;
          targetLayer.name = p.basename(outPath);
          _lastOutputPath = outPath;
          _statusMessage =
              'Background removed & updated layer: ${p.basename(outPath)}';
          _showStatusCard = true;
        });
      } else {
        setState(() {
          _lastOutputPath = outPath;
          _statusMessage =
              'Background removed! Saved to Resources: ${p.basename(outPath)}';
          _showStatusCard = true;
        });
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        _setStatus('Remove BG Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  Future<({double ratio, String badge})> _probeVideoDimensions(
      String path) async {
    try {
      final res = await Process.run(FFmpegService.ffmpegPath, ['-i', path]);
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
          final ratio = (effW / effH).clamp(0.35, 3.0);
          return (ratio: ratio, badge: '${effW}x$effH');
        }
      }
    } catch (_) {}
    return (ratio: 16.0 / 9.0, badge: '');
  }

  ProjectSnapshot _captureSnapshot() {
    return ProjectSnapshot(
      clips: _clips.map((c) => c.copy()).toList(),
      layersData: _layers.map(ProjectFileService.layerToJson).toList(),
      layerStyles: _layerStyles.map((k, v) => MapEntry(k, v.copy())),
      advancedEffectsData: EffectsStore.toJson(),
      captions: _captions.map((c) => c.copy()).toList(),
      rawCaptions: _rawCaptions.map((c) => c.copy()).toList(),
      captionStyle: _captionStyle.copy(),
      extraCaptionTracks: _extraCaptionTracks.map((t) => t.copy()).toList(),
      activeCaptionTrackId: _activeCaptionTrackId,
      markers: _markers.map((m) => m.copy()).toList(),
      cutTransitionsByClipId: Map<String, String>.from(_cutTransitionsByClipId),
      cutDurationsByClipId: Map<String, double>.from(_cutDurationsByClipId),
      brightness: _brightness,
      contrast: _contrast,
      saturation: _saturation,
      warmth: _colorWarmth,
      vignette: _colorVignette,
      sharpen: _colorSharpen,
      filmGrain: _filmGrain,
      softGlow: _softGlow,
      rgbSplit: _rgbSplit,
      activeVideoEffect: _activeVideoEffect,
      videoEffectIntensity: _videoEffectIntensity,
      selectedColorPreset: _selectedColorPreset,
      customLutPath: _customLutPath,
      selectedBuiltInLutId: _selectedBuiltInLutId,
      lutIntensity: _lutIntensity,
      cinematicBarsEnabled: _cinematicBarsEnabled,
      cinematicBarsRatio: _cinematicBarsRatio,
      cinematicBarsFocus: _cinematicBarsFocus,
      fadeInSec: _fadeInSec,
      fadeOutSec: _fadeOutSec,
      fadeColor: _fadeColor,
      aspectRatioMode: _aspectRatioMode,
      aspectFitMode: _aspectFitMode,
      autoDucking: _autoDucking,
      maxWordsPerCaption: _maxWordsPerCaption,
    );
  }

  void _syncHistoryBaseline() {
    _historyCoalesceTimer?.cancel();
    final snap = _captureSnapshot();
    _committedBaseline = snap;
    _committedSig = snap.signatureJson();
    _hasPendingHistoryChange = false;
  }

  /// Records ANY small or continuous edit (slider drag, opacity, position, font, color,
  /// toggle, text typing, canvas drag, timeline trim) cleanly into Undo/Redo with smart
  /// 350ms coalescing so 1 drag = 1 crisp Undo step!
  void _markHistoryDirty({bool immediate = false}) {
    if (_isRestoringHistory) return;
    _hasUnsavedChanges = true;
    _hasExportedSinceLastEdit = false;
    if (_committedBaseline == null) {
      _syncHistoryBaseline();
      return;
    }
    if (!_hasPendingHistoryChange) {
      _hasPendingHistoryChange = true;
    }
    _historyCoalesceTimer?.cancel();
    if (immediate) {
      _flushPendingHistory();
    } else {
      _historyCoalesceTimer = Timer(
        const Duration(milliseconds: 350),
        _flushPendingHistory,
      );
    }
  }

  void _flushPendingHistory() {
    _historyCoalesceTimer?.cancel();
    if (_isRestoringHistory) return;
    final current = _captureSnapshot();
    final curSig = current.signatureJson();
    if (_committedBaseline != null && curSig != _committedSig) {
      _undoStack.add(_committedBaseline!);
      if (_undoStack.length > 100) {
        _undoStack.removeAt(0);
      }
      _redoStack.clear();
      _committedBaseline = current;
      _committedSig = curSig;
      _hasPendingHistoryChange = false;
      if (mounted) setState(() {});
    } else {
      _committedBaseline ??= current;
      if (_committedSig.isEmpty) _committedSig = curSig;
      if (_hasPendingHistoryChange) {
        _hasPendingHistoryChange = false;
        if (mounted) setState(() {});
      }
    }
  }

  void _pushHistory() {
    if (_isRestoringHistory) return;
    _hasUnsavedChanges = true;
    _hasExportedSinceLastEdit = false;
    // Commit any preceding slider/position/opacity edit as its own Undo step first!
    _flushPendingHistory();
    _undoStack.add(_captureSnapshot());
    if (_undoStack.length > 100) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
    _hasPendingHistoryChange = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isRestoringHistory && !_hasPendingHistoryChange) {
        _syncHistoryBaseline();
      }
    });
  }

  void _restoreSnapshot(ProjectSnapshot snap) {
    _isRestoringHistory = true;
    _historyCoalesceTimer?.cancel();
    try {
      EffectsStore.restoreJson(snap.advancedEffectsData);
      setState(() {
        _clips
          ..clear()
          ..addAll(snap.clips.map((c) => c.copy()));
        _layers
          ..clear()
          ..addAll(snap.layersData.map(ProjectFileService.layerFromJson));
        _layerStyles
          ..clear()
          ..addAll(snap.layerStyles.map((k, v) => MapEntry(k, v.copy())));
        _captions
          ..clear()
          ..addAll(snap.captions.map((c) => c.copy()));
        _rawCaptions
          ..clear()
          ..addAll(snap.rawCaptions.map((c) => c.copy()));
        _captionListRev++;
        _captionStyle = snap.captionStyle.copy();
        _extraCaptionTracks
          ..clear()
          ..addAll(snap.extraCaptionTracks.map((t) => t.copy()));
        _activeCaptionTrackId = snap.activeCaptionTrackId;
        if (_activeCaptionTrackId != 'C1' &&
            _findExtraCaptionTrack(_activeCaptionTrackId) == null) {
          _activeCaptionTrackId = 'C1';
        }
        _markers
          ..clear()
          ..addAll(snap.markers.map((m) => m.copy()));
        _cutTransitionsByClipId
          ..clear()
          ..addAll(snap.cutTransitionsByClipId);
        _cutDurationsByClipId
          ..clear()
          ..addAll(snap.cutDurationsByClipId);
        _pruneOrphanedTransitions();
        _brightness = snap.brightness;
        _contrast = snap.contrast;
        _saturation = snap.saturation;
        _colorWarmth = snap.warmth;
        _colorVignette = snap.vignette;
        _colorSharpen = snap.sharpen;
        _filmGrain = snap.filmGrain;
        _softGlow = snap.softGlow;
        _rgbSplit = snap.rgbSplit;
        _activeVideoEffect = snap.activeVideoEffect;
        _videoEffectIntensity = snap.videoEffectIntensity;
        _selectedColorPreset = snap.selectedColorPreset;
        _customLutPath = snap.customLutPath;
        _selectedBuiltInLutId = snap.selectedBuiltInLutId;
        _lutIntensity = snap.lutIntensity;
        _cinematicBarsEnabled = snap.cinematicBarsEnabled;
        _cinematicBarsRatio = snap.cinematicBarsRatio;
        _cinematicBarsFocus = snap.cinematicBarsFocus;
        _fadeInSec = snap.fadeInSec;
        _fadeOutSec = snap.fadeOutSec;
        _fadeColor = snap.fadeColor;
        _aspectRatioMode = snap.aspectRatioMode;
        _aspectFitMode = snap.aspectFitMode;
        _autoDucking = snap.autoDucking;
        _maxWordsPerCaption = snap.maxWordsPerCaption;
        _hasUnsavedChanges = true;
        _hasExportedSinceLastEdit = false;

        if (_selectedClipId != null &&
            !_clips.any((c) => c.id == _selectedClipId)) {
          _selectedClipId = _clips.isNotEmpty ? _clips.last.id : null;
        }
        if (_selectedLayerId != null &&
            !_layers.any((l) => l.id == _selectedLayerId)) {
          _selectedLayerId = null;
        }
        if (_selectedCaptionId != null && _selectedCaption == null) {
          _selectedCaptionId = null;
        }
        // Keep Properties text field synchronized with undone caption/layer text
        if (_selectedCaption != null) {
          _propTextController.text = _selectedCaption!.text;
        } else if (_selectedLayer != null && _selectedLayer!.type == 'text') {
          _propTextController.text = _selectedLayer!.content;
        }
      });

      if (_customLutPath != null && File(_customLutPath!).existsSync()) {
        final lutPathSnap = _customLutPath!;
        FFmpegService.parseCubeLutPreviewMatrix(lutPathSnap).then((mat) {
          if (mounted && _customLutPath == lutPathSnap) {
            setState(() => _activeLutPreviewMatrix = mat);
          }
        });
      } else {
        _activeLutPreviewMatrix = null;
      }

      final c = _selectedClip;
      if (c != null) {
        _syncActivePlayerVolume();
        _player.setRate(c.speed);
      }
      _syncHistoryBaseline();
      _syncCaptionFontPreview();
      _syncPreviewAfterTimelineEdit();
    } finally {
      _isRestoringHistory = false;
    }
  }

  void _undo() {
    if (_isProcessing) return;
    // Flush any active slider/drag edit immediately so Ctrl+Z undoes THAT edit (not whole captions!)
    _flushPendingHistory();
    if (_undoStack.isEmpty) return;
    _redoStack.add(_captureSnapshot());
    if (_redoStack.length > 100) {
      _redoStack.removeAt(0);
    }
    final prev = _undoStack.removeLast();
    _restoreSnapshot(prev);
    _setStatus('Undo applied (${_undoStack.length} left).');
  }

  void _redo() {
    if (_isProcessing) return;
    _flushPendingHistory();
    if (_redoStack.isEmpty) return;
    _undoStack.add(_captureSnapshot());
    if (_undoStack.length > 100) {
      _undoStack.removeAt(0);
    }
    final next = _redoStack.removeLast();
    _restoreSnapshot(next);
    _setStatus('Redo applied (${_redoStack.length} left).');
  }

  Future<void> _writeCompleteProjectFile(String filePath) async {
    _saveCurrentSequenceState();
    await ProjectFileService.saveProject(
      filePath: filePath,
      clips: _clips,
      layers: _layers,
      layerStyles: _layerStyles,
      captions: _captions,
      rawCaptions: _rawCaptions,
      captionStyle: _captionStyle,
      extraCaptionTracks: _extraCaptionTracks,
      activeCaptionTrackId: _activeCaptionTrackId,
      maxWordsPerCaption: _maxWordsPerCaption,
      activeSrtPath: _activeSrtPath,
      markers: _markers,
      cutTransitionsByClipId: _cutTransitionsByClipId,
      cutDurationsByClipId: _cutDurationsByClipId,
      brightness: _brightness,
      contrast: _contrast,
      saturation: _saturation,
      warmth: _colorWarmth,
      vignette: _colorVignette,
      sharpen: _colorSharpen,
      filmGrain: _filmGrain,
      softGlow: _softGlow,
      rgbSplit: _rgbSplit,
      activeVideoEffect: _activeVideoEffect,
      videoEffectIntensity: _videoEffectIntensity,
      selectedColorPreset: _selectedColorPreset,
      customLutPath: _customLutPath,
      selectedBuiltInLutId: _selectedBuiltInLutId,
      lutIntensity: _lutIntensity,
      cinematicBarsEnabled: _cinematicBarsEnabled,
      cinematicBarsRatio: _cinematicBarsRatio,
      cinematicBarsFocus: _cinematicBarsFocus,
      fadeInSec: _fadeInSec,
      fadeOutSec: _fadeOutSec,
      fadeColor: _fadeColor,
      aspectRatioMode: _aspectRatioMode,
      aspectFitMode: _aspectFitMode,
      autoDucking: _autoDucking,
      sequencesData: _sequences.map((s) => s.toJson()).toList(),
      activeSequenceIndex: _activeSequenceIndex,
      mediaPoolData: _mediaPool
          .where((m) => m.kind != 'sequence')
          .map((m) => m.toJson())
          .toList(),
      advancedEffects: EffectsStore.toJson(),
    );
  }

  Future<bool> _saveProject({bool forceSaveAs = false}) async {
    String? savePath = forceSaveAs ? null : _currentProjectPath;
    if (savePath == null) {
      final chosen = await FilePicker.platform.saveFile(
        dialogTitle: 'Save FFmpeg Studio Project',
        fileName: 'project.ffproj',
        type: FileType.custom,
        allowedExtensions: ['ffproj'],
      );
      if (chosen == null) return false;
      savePath = chosen.toLowerCase().endsWith('.ffproj')
          ? chosen
          : '$chosen.ffproj';
    }

    try {
      await _writeCompleteProjectFile(savePath);
      ProjectRecoveryService.recordRecentProject(savePath);
      ProjectRecoveryService.clearAutosave();
      if (!mounted) return true;
      setState(() {
        _currentProjectPath = savePath;
        _hasUnsavedChanges = false;
        _recentProjects = ProjectRecoveryService.loadRecentProjects();
        _hasAutosaveRecovery = false;
        _lastOutputPath = savePath;
        _statusMessage = 'Project saved: ${p.basename(savePath!)}';
        _showStatusCard = true;
      });
      return true;
    } catch (e) {
      _setStatus('Failed to save project: $e');
      return false;
    }
  }

  Future<void> _loadProject() async {
    if (!await _confirmDiscardUnsavedChanges('Opening Project')) return;
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Open FFmpeg Studio Project',
      type: FileType.custom,
      allowedExtensions: ['ffproj'],
    );
    if (res == null || res.files.single.path == null) return;
    await _loadProjectFromPath(res.files.single.path!);
  }

  Future<void> _loadProjectFromPath(String projPath,
      {bool isRecovery = false}) async {
    if (!File(projPath).existsSync()) {
      _setStatus('Project file not found: $projPath');
      return;
    }
    try {
      final loaded = await ProjectFileService.loadProject(projPath);
      await _resetProjectState(
        clearMediaPool: true,
        resetSequences: true,
        resetHistory: true,
      );
      if (!mounted) return;
      EffectsStore.restoreJson(loaded['advancedEffects']);

      final loadedClips = loaded['clips'] as List<VideoClipItem>;
      final allRawClips =
          (loaded['allClips'] as List<VideoClipItem>?) ?? loadedClips;
      final loadedLayers = loaded['layers'] as List<TimelineLayer>;
      final loadedStyles = loaded['layerStyles'] as Map<String, LayerStyle>;
      final loadedCaptions = loaded['captions'] as List<CaptionItem>? ?? [];
      final loadedRawCaptions =
          loaded['rawCaptions'] as List<CaptionItem>? ?? [];
      final loadedCapStyle =
          loaded['captionStyle'] as CaptionTrackStyle? ?? CaptionTrackStyle();
      final loadedExtraTracks =
          loaded['extraCaptionTracks'] as List<CaptionTrackData>? ?? [];
      final loadedMarkers =
          loaded['markers'] as List<TimelineMarker>? ?? [];
      final loadedCutTr =
          loaded['cutTransitionsByClipId'] as Map<String, String>? ?? {};
      final loadedCutDur =
          loaded['cutDurationsByClipId'] as Map<String, double>? ?? {};
      final loadedSeqJson =
          loaded['sequences'] as List<JsonMap>? ?? const [];
      final loadedMediaPoolJson =
          loaded['mediaPool'] as List<JsonMap>? ?? const [];
      final missingFiles = loaded['missingFiles'] as List<String>? ?? const [];

      String? loadedLut = loaded['customLutPath'] as String?;
      final loadedBuiltInLut = loaded['selectedBuiltInLutId'] as String?;
      if (loadedBuiltInLut != null && loadedBuiltInLut.isNotEmpty) {
        try {
          loadedLut = await FFmpegService.ensureBuiltInLutFile(loadedBuiltInLut);
        } catch (_) {}
      }
      List<double>? lutMat;
      if (loadedLut != null &&
          loadedLut.isNotEmpty &&
          File(loadedLut).existsSync()) {
        lutMat = await FFmpegService.parseCubeLutPreviewMatrix(loadedLut);
      } else {
        loadedLut = null;
      }

      if (!mounted) return;
      setState(() {
        if (loadedSeqJson.isNotEmpty) {
          final parsedSeqs =
              loadedSeqJson.map(_SequenceData.fromJson).toList();
          if (parsedSeqs.isNotEmpty) {
            _sequences
              ..clear()
              ..addAll(parsedSeqs);
            final rawIdx = (loaded['activeSequenceIndex'] as int? ?? 0)
                .clamp(0, _sequences.length - 1);
            _activeSequenceIndex = rawIdx;
            _activeSequenceName = _sequences[rawIdx].name;
            _sequenceCounter = _sequences.length;
          }
        }

        _clips
          ..clear()
          ..addAll(loadedClips);
        _layers
          ..clear()
          ..addAll(loadedLayers);
        _layerStyles
          ..clear()
          ..addAll(loadedStyles);
        _captions
          ..clear()
          ..addAll(loadedCaptions);
        _rawCaptions
          ..clear()
          ..addAll(loadedRawCaptions.isNotEmpty
              ? loadedRawCaptions
              : _buildRawBaseCaptions(loadedCaptions));
        _captionStyle = loadedCapStyle;
        _extraCaptionTracks
          ..clear()
          ..addAll(loadedExtraTracks);
        _activeCaptionTrackId =
            (loaded['activeCaptionTrackId'] as String?) ?? 'C1';
        if (_activeCaptionTrackId != 'C1' &&
            _findExtraCaptionTrack(_activeCaptionTrackId) == null) {
          _activeCaptionTrackId = 'C1';
        }
        _maxWordsPerCaption = loaded['maxWordsPerCaption'] as int? ?? 4;
        _activeSrtPath = loaded['activeSrtPath'] as String?;
        _markers
          ..clear()
          ..addAll(loadedMarkers);
        _cutTransitionsByClipId
          ..clear()
          ..addAll(loadedCutTr);
        _cutDurationsByClipId
          ..clear()
          ..addAll(loadedCutDur);
        _pruneOrphanedTransitions();

        _brightness = loaded['brightness'] as double;
        _contrast = loaded['contrast'] as double;
        _saturation = loaded['saturation'] as double;
        _colorWarmth = loaded['warmth'] as double? ?? 0.0;
        _colorVignette = loaded['vignette'] as double? ?? 0.0;
        _colorSharpen = loaded['sharpen'] as double? ?? 0.0;
        _filmGrain = loaded['filmGrain'] as double? ?? 0.0;
        _softGlow = loaded['softGlow'] as double? ?? 0.0;
        _rgbSplit = loaded['rgbSplit'] as double? ?? 0.0;
        _activeVideoEffect = loaded['activeVideoEffect'] as String? ?? 'none';
        _videoEffectIntensity =
            loaded['videoEffectIntensity'] as double? ?? 0.80;
        _selectedColorPreset =
            loaded['selectedColorPreset'] as String? ?? 'Default (Reset)';
        _customLutPath = loadedLut;
        _selectedBuiltInLutId = loadedBuiltInLut;
        _activeLutPreviewMatrix = lutMat;
        _lutIntensity = loaded['lutIntensity'] as double? ?? 1.0;
        _cinematicBarsEnabled =
            loaded['cinematicBarsEnabled'] as bool? ?? false;
        _cinematicBarsRatio = loaded['cinematicBarsRatio'] as double? ?? 0.10;
        _cinematicBarsFocus = loaded['cinematicBarsFocus'] as double? ?? 0.80;
        _fadeInSec = loaded['fadeInSec'] as double? ?? 0.0;
        _fadeOutSec = loaded['fadeOutSec'] as double? ?? 0.0;
        _fadeColor = loaded['fadeColor'] as String? ?? 'black';
        _aspectRatioMode = loaded['aspectRatioMode'] as String? ?? 'auto';
        _aspectFitMode = loaded['aspectFitMode'] as String? ?? 'fit';
        _autoDucking = loaded['autoDucking'] as bool? ?? true;

        _selectedClipId = _clips.isNotEmpty ? _clips.first.id : null;
        _selectedLayerId = null;
        _selectedCaptionId = null;
        _captionListRev++;
        _hasUnsavedChanges = isRecovery;
        _hasExportedSinceLastEdit = !isRecovery;

        for (final mpJson in loadedMediaPoolJson) {
          final item = _MediaPoolItem.fromJson(mpJson);
          if (item.path.isNotEmpty &&
              File(item.path).existsSync() &&
              !_mediaPool.any((m) => m.path == item.path)) {
            if (!_bins.contains(item.binName)) _bins.add(item.binName);
            _mediaPool.add(item);
          }
        }

        if (!isRecovery) {
          _currentProjectPath = projPath;
          ProjectRecoveryService.recordRecentProject(projPath);
          _recentProjects = ProjectRecoveryService.loadRecentProjects();
        } else {
          _hasAutosaveRecovery = false;
        }
        final missingNote = missingFiles.isNotEmpty
            ? ' (${missingFiles.length} missing media file(s) skipped)'
            : '';
        _statusMessage = isRecovery
            ? 'Recovered last auto-saved session!$missingNote'
            : 'Project loaded: ${p.basename(projPath)}$missingNote';
        _showStatusCard = true;
      });
      _syncHistoryBaseline();
      _restoreMediaPoolFromTimeline();
      await _syncCaptionFontPreview();
      if (_clips.isNotEmpty) {
        await _loadPreview(_clips.first.path, autoPlay: false);
      }
      if (missingFiles.isNotEmpty && mounted) {
        final droppedClips = allRawClips
            .where((c) => c.path.isNotEmpty && !File(c.path).existsSync())
            .toList();
        await _showRelinkMissingMediaDialog(
          initialMissingPaths: missingFiles,
          droppedClips: droppedClips,
        );
      }
    } catch (e) {
      _setStatus('Error loading project: $e');
    }
  }

  /// Phase 2 Feature 1: Relink Missing Media Screen (single file Browse OR 1-Click Locate Folder)
  Future<void> _showRelinkMissingMediaDialog({
    List<String>? initialMissingPaths,
    List<VideoClipItem> droppedClips = const [],
  }) async {
    final missingSet = <String>{
      ...?initialMissingPaths,
      for (final c in _clips)
        if (c.path.isNotEmpty && !File(c.path).existsSync()) c.path,
      for (final l in _layers)
        if ((l.type == 'video' || l.type == 'image' || l.type == 'audio') &&
            l.content.isNotEmpty &&
            !File(l.content).existsSync())
          l.content,
    };
    if (missingSet.isEmpty) {
      _setStatus('All project media files are linked and present on disk!');
      return;
    }

    final missingList = missingSet.toList();
    final relinkMap = <String, String>{};
    final th = StudioTheme.current;

    final apply = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: th.bgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: th.borderStrong),
          ),
          title: Row(
            children: [
              const Icon(Icons.link_off_rounded,
                  size: 19, color: Color(0xFFFBBF24)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Relink Missing Media (${relinkMap.length}/${missingList.length} linked)',
                  style: const TextStyle(fontSize: 13.5),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 500,
            height: 330,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Some media files were moved or renamed. Relink individually or pick a folder to auto-match.',
                        style: TextStyle(fontSize: 11, color: Colors.white70),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final dir = await FilePicker.platform.getDirectoryPath(
                          dialogTitle: 'Select Folder Containing Missing Media',
                        );
                        if (dir == null) return;
                        try {
                          final filesInDir = Directory(dir)
                              .listSync(recursive: true)
                              .whereType<File>()
                              .toList();
                          final byName = <String, String>{};
                          for (final f in filesInDir) {
                            byName[p.basename(f.path).toLowerCase()] = f.path;
                          }
                          setDlg(() {
                            for (final mPath in missingList) {
                              final match =
                                  byName[p.basename(mPath).toLowerCase()];
                              if (match != null) {
                                relinkMap[mPath] = match;
                              }
                            }
                          });
                        } catch (_) {}
                      },
                      icon: const Icon(Icons.folder_open_rounded, size: 14),
                      label: const Text('Auto-Match Folder',
                          style: TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView.separated(
                    itemCount: missingList.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (_, idx) {
                      final oldPath = missingList[idx];
                      final linkedPath = relinkMap[oldPath];
                      final isLinked = linkedPath != null;
                      return Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(
                          color: isLinked
                              ? const Color(0xFF10B981).withAlpha(26)
                              : const Color(0xFFEF4444).withAlpha(20),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isLinked
                                ? const Color(0xFF34D399).withAlpha(120)
                                : Colors.redAccent.withAlpha(100),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isLinked
                                  ? Icons.check_circle_rounded
                                  : Icons.error_outline_rounded,
                              size: 16,
                              color: isLinked
                                  ? const Color(0xFF4ADE80)
                                  : Colors.redAccent,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    p.basename(oldPath),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Text(
                                    isLinked ? '→ $linkedPath' : oldPath,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.0,
                                      color: isLinked
                                          ? const Color(0xFF86EFAC)
                                          : Colors.white54,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            TextButton.icon(
                              onPressed: () async {
                                final res = await FilePicker.platform.pickFiles(
                                  dialogTitle:
                                      'Locate ${p.basename(oldPath)}',
                                );
                                final newP = res?.files.single.path;
                                if (newP != null && File(newP).existsSync()) {
                                  setDlg(() => relinkMap[oldPath] = newP);
                                }
                              },
                              icon: const Icon(Icons.search_rounded, size: 14),
                              label: Text(
                                isLinked ? 'Change' : 'Browse',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Skip Missing'),
            ),
            ElevatedButton.icon(
              onPressed: relinkMap.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF06B6D4),
                foregroundColor: Colors.black,
              ),
              icon: const Icon(Icons.link_rounded, size: 15),
              label: Text('Relink (${relinkMap.length})'),
            ),
          ],
        ),
      ),
    );

    if (apply != true || relinkMap.isEmpty || !mounted) return;
    _pushHistory();
    setState(() {
      for (final c in _clips) {
        final repl = relinkMap[c.path];
        if (repl != null) {
          c.path = repl;
          c.name = p.basename(repl);
        }
      }
      for (final dc in droppedClips) {
        final repl = relinkMap[dc.path];
        if (repl != null && !_clips.any((c) => c.id == dc.id)) {
          dc.path = repl;
          dc.name = p.basename(repl);
          _clips.add(dc);
        }
      }
      _clips.sort((a, b) => a.startSec.compareTo(b.startSec));

      void relinkLayers(List<TimelineLayer> list) {
        for (final l in list) {
          if (l.type == 'nest') {
            relinkLayers(l.nestedChildren);
          } else {
            final repl = relinkMap[l.content];
            if (repl != null) {
              l.content = repl;
              l.name = p.basename(repl);
            }
          }
        }
      }
      relinkLayers(_layers);
      _selectedClipId ??= _clips.isNotEmpty ? _clips.first.id : null;
      _statusMessage = 'Relinked ${relinkMap.length} media file(s) successfully!';
      _showStatusCard = true;
    });
    _restoreMediaPoolFromTimeline();
    if (_clips.isNotEmpty && _previewPath == null) {
      await _loadPreview(_clips.first.path, autoPlay: false);
    }
  }

  /// Phase 2 Feature 2: Multi-Version Auto-Save History Restore Dialog
  Future<void> _showAutosaveVersionsDialog() async {
    final versions = ProjectRecoveryService.listAutosaveVersions();
    if (versions.isEmpty) {
      _setStatus('No auto-save history snapshots available yet.');
      return;
    }
    final th = StudioTheme.current;
    String fmtDate(DateTime dt) {
      String two(int n) => n.toString().padLeft(2, '0');
      return '${dt.year}-${two(dt.month)}-${two(dt.day)}  ${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
    }

    final chosen = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: th.bgPanel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: th.borderStrong),
        ),
        title: const Row(
          children: [
            Icon(Icons.history_rounded, size: 18, color: Color(0xFF22D3EE)),
            SizedBox(width: 8),
            Text('Restore Auto-Save Version', style: TextStyle(fontSize: 13.5)),
          ],
        ),
        content: SizedBox(
          width: 400,
          height: 260,
          child: ListView.separated(
            itemCount: versions.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (_, i) {
              final v = versions[i];
              return InkWell(
                onTap: () => Navigator.pop(ctx, v.path),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: th.bgInput,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: i == 0
                          ? const Color(0xFF22D3EE).withAlpha(130)
                          : th.border,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        i == 0
                            ? Icons.restore_rounded
                            : Icons.schedule_rounded,
                        size: 16,
                        color: i == 0 ? const Color(0xFF22D3EE) : Colors.white54,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              i == 0
                                  ? 'Latest Snapshot (${fmtDate(v.savedAt)})'
                                  : 'Snapshot #${i + 1} (${fmtDate(v.savedAt)})',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              'Size: ${v.formattedSize}',
                              style: const TextStyle(
                                fontSize: 11.0,
                                color: Colors.white54,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded,
                          size: 16, color: Colors.white54),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (chosen != null && mounted) {
      await _loadProjectFromPath(chosen, isRecovery: true);
    }
  }

  /// Phase 2 Feature 6: 1-Click Reels / Shorts 9:16 Quick Template
  void _applyReelsShortsTemplate() {
    _pushHistory();
    setState(() {
      _aspectRatioMode = '9:16';
      _aspectFitMode = 'crop';
      _safeZoneMode = 'reels';
      _captionStyle.yPosition = 0.72;
      _captionStyle.xPosition = 0.50;
      _captionStyle.fontSize = 36.0;
      _statusMessage =
          'Reels / Shorts 9:16 Template applied (Safe-Zone Guides ON, Caption Y=72%)';
      _showStatusCard = true;
    });
  }

  /// Phase 2 Feature 7: 1-Click Offline Smart Auto-Reframe Dialog (9:16 or 1:1)
  Future<void> _showAutoReframeDialog() async {
    final activeClip = _activePreviewClip;
    if (_isAnyBusy || activeClip == null || _isImageClip(activeClip)) {
      _setStatus('Select a video clip on V1 to run Smart Auto-Reframe.');
      return;
    }
    String targetRatio = '9:16';
    int targetHeight = 1080;
    bool replaceInPlace = true;
    final th = StudioTheme.current;

    final picked = await showDialog<
        ({String ratio, int height, bool replaceInPlace})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: th.bgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: th.borderStrong),
          ),
          title: const Row(
            children: [
              Icon(Icons.center_focus_strong_rounded,
                  size: 18, color: Color(0xFF22D3EE)),
              SizedBox(width: 8),
              Text('Smart Auto-Reframe (Subject Tracker)',
                  style: TextStyle(fontSize: 13.5)),
            ],
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Automatically analyzes where the main speaker/subject sits in the frame and crops smoothly to keep them centered.',
                  style: TextStyle(fontSize: 11, color: Colors.white70),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: targetRatio,
                  isDense: true,
                  dropdownColor: StudioTheme.current.bgPanel,
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Target Format'),
                  items: const [
                    DropdownMenuItem(
                        value: '9:16',
                        child: Text('9:16 Vertical (Reels / Shorts / TikTok)')),
                    DropdownMenuItem(
                        value: '1:1', child: Text('1:1 Square (Instagram)')),
                  ],
                  onChanged: (v) => setDlg(() => targetRatio = v ?? '9:16'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  value: targetHeight,
                  isDense: true,
                  dropdownColor: StudioTheme.current.bgPanel,
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Resolution'),
                  items: const [
                    DropdownMenuItem(value: 1080, child: Text('1080p Full HD')),
                    DropdownMenuItem(value: 720, child: Text('720p HD (Fast)')),
                  ],
                  onChanged: (v) => setDlg(() => targetHeight = v ?? 1080),
                ),
                const SizedBox(height: 8),
                StudioCompactToggle(
                  label: 'Replace Clip In-Place on V1',
                  subtitle: 'Original stays safe in Resources + Ctrl+Z Undo',
                  value: replaceInPlace,
                  activeColor: const Color(0xFF06B6D4),
                  boxed: true,
                  onChanged: (v) => setDlg(() => replaceInPlace = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(
                ctx,
                (
                  ratio: targetRatio,
                  height: targetHeight,
                  replaceInPlace: replaceInPlace,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF06B6D4),
                foregroundColor: Colors.black,
              ),
              icon: const Icon(Icons.auto_awesome_rounded, size: 15),
              label: const Text('Auto-Reframe Now'),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;

    final int myToken = ++_activeTaskToken;
    setState(() {
      _isProcessing = true;
      _isCancellingTask = false;
      _showStatusCard = true;
      _progress = 0.04;
      _statusMessage = 'Analyzing subject framing for ${picked.ratio}...';
    });
    _syncSpinner();

    try {
      final res = await FFmpegService.autoReframeVideo(
        ProjectRecoveryService.resolveOriginalForExport(activeClip.path),
        targetRatio: picked.ratio,
        targetHeight: picked.height,
        onProgress: (v) {
          if (mounted && myToken == _activeTaskToken) {
            setState(() {
              _progress = v;
              _statusMessage = v < 0.2
                  ? 'Analyzing subject position...'
                  : 'Auto-Reframing ${picked.ratio} (${(v * 100).round()}%)...';
            });
          }
        },
      );
      if (!mounted) return;
      _addFileToMediaPool(res.outputPath);
      if (picked.replaceInPlace) {
        await _replaceClipInTimeline(activeClip, res.outputPath, autoPlay: true);
      }
      if (mounted) {
        setState(() {
          _aspectRatioMode = picked.ratio;
          if (picked.ratio == '9:16') _safeZoneMode = 'reels';
          _lastOutputPath = res.outputPath;
          _statusMessage =
              'Auto-Reframed ${picked.ratio} (Subject X=${(res.focusX * 100).round()}%, Y=${(res.focusY * 100).round()}%): ${p.basename(res.outputPath)}';
          _showStatusCard = true;
        });
      }
    } catch (e) {
      if (FFmpegService.isCancelRequested) {
        _setStatus('Auto-Reframe cancelled.');
      } else {
        _setStatus('Auto-Reframe Error: $e');
      }
    } finally {
      if (mounted && myToken == _activeTaskToken) {
        setState(() {
          _isProcessing = false;
          _isCancellingTask = false;
        });
        _syncSpinner();
      }
    }
  }

  /// Phase 2 Feature 5: Command Palette (Ctrl+Shift+P) for instant tool & action search
  Future<void> _showCommandPaletteDialog() async {
    final commands = <({
      String title,
      String subtitle,
      String shortcut,
      IconData icon,
      VoidCallback action,
    })>[
      (
        title: 'Export Video...',
        subtitle: 'Open Export dialog with estimated file size & queue',
        shortcut: 'Ctrl+E',
        icon: Icons.movie_creation_rounded,
        action: _exportTimeline,
      ),
      (
        title: 'Open Export Queue',
        subtitle: 'Batch export 16:9 + 9:16 with live ETA',
        shortcut: '',
        icon: Icons.queue_play_next_rounded,
        action: _showExportQueueDialog,
      ),
      (
        title: 'Queue 16:9 + 9:16 Dual Export',
        subtitle: 'Add both YouTube 1080p & Reels/Shorts 1080p to Queue',
        shortcut: '',
        icon: Icons.dynamic_feed_rounded,
        action: _queueDualYoutubeAndReels,
      ),
      (
        title: 'Multi-Cam Podcast Studio (2–4 Cameras + AI Auto-Switch)',
        subtitle: 'Sync 2–4 cameras, lag-free grid preview & automatic speaker cuts',
        shortcut: '',
        icon: Icons.grid_view_rounded,
        action: _openMultiCamStudio,
      ),
      (
        title: 'Smart Auto-Reframe (9:16 / 1:1)',
        subtitle: 'Detect subject position and reframe video automatically',
        shortcut: '',
        icon: Icons.center_focus_strong_rounded,
        action: _showAutoReframeDialog,
      ),
      (
        title: 'Apply Reels / Shorts 9:16 Template',
        subtitle: 'Set 9:16 Crop + Reels Safe-Zone Guides + viral caption layout',
        shortcut: '',
        icon: Icons.smartphone_rounded,
        action: _applyReelsShortsTemplate,
      ),
      (
        title: 'Toggle Reels / Shorts Safe-Zone Guide',
        subtitle: 'Overlay TikTok/Reels/Shorts UI safe areas on preview',
        shortcut: '',
        icon: Icons.crop_free_rounded,
        action: () => setState(() {
          _safeZoneMode = _safeZoneMode == 'reels' ? 'off' : 'reels';
        }),
      ),
      (
        title: 'Relink Missing Media...',
        subtitle: 'Locate moved or renamed clips and layers',
        shortcut: '',
        icon: Icons.link_rounded,
        action: () => _showRelinkMissingMediaDialog(),
      ),
      (
        title: 'Restore Auto-Save Version...',
        subtitle: 'Pick from rolling auto-save recovery snapshots',
        shortcut: '',
        icon: Icons.history_rounded,
        action: _showAutosaveVersionsDialog,
      ),
      (
        title: 'Import Media to Resources',
        subtitle: 'Add videos, audio, images, or SRT subtitles',
        shortcut: '',
        icon: Icons.add_photo_alternate_rounded,
        action: _importAnyResource,
      ),
      (
        title: 'Save Project (.ffproj)',
        subtitle: 'Save all sequences, transitions, grades & layers',
        shortcut: 'Ctrl+S',
        icon: Icons.save_rounded,
        action: () => _saveProject(),
      ),
      (
        title: 'Save Project As...',
        subtitle: 'Save a new copy of the project file',
        shortcut: '',
        icon: Icons.save_as_rounded,
        action: () => _saveProject(forceSaveAs: true),
      ),
      (
        title: 'Open Project (.ffproj)',
        subtitle: 'Load an existing saved project',
        shortcut: 'Ctrl+O',
        icon: Icons.folder_open_rounded,
        action: _loadProject,
      ),
      (
        title: 'Split / Razor at Playhead',
        subtitle: 'Non-destructive instant split on V1/V2/C1',
        shortcut: 'Ctrl+B',
        icon: Icons.content_cut_rounded,
        action: _runBladeSplit,
      ),
      (
        title: 'New Sequence Tab...',
        subtitle: 'Create a new timeline sequence (16:9, 9:16, 1:1)',
        shortcut: '',
        icon: Icons.view_timeline_rounded,
        action: _showNewSequenceDialog,
      ),
      (
        title: 'Create Black Video / Color Matte',
        subtitle: 'Add a stretchable background canvas clip',
        shortcut: '',
        icon: Icons.crop_din_rounded,
        action: _showCreateBlackVideoDialog,
      ),
      (
        title: 'Auto Color Enhance (Offline)',
        subtitle: 'Analyze exposure, contrast, saturation & white balance',
        shortcut: '',
        icon: Icons.auto_fix_high_rounded,
        action: () {
          if (!_isAnyBusy) _handleAutoColorEnhance();
        },
      ),
      (
        title: 'Insert Freeze Frame at Playhead',
        subtitle: 'Hold current frame seamlessly on V1',
        shortcut: '',
        icon: Icons.pause_presentation_rounded,
        action: () {
          if (!_isAnyBusy) _handleInsertFreezeFrame();
        },
      ),
      (
        title: 'Synchronize Audio & Video...',
        subtitle: 'Offline waveform auto-sync or start/end alignment',
        shortcut: '',
        icon: Icons.sync_rounded,
        action: () {
          if (!_isAnyBusy) {
            _handleTimelineSynchronize(
              _timelineController.selectedClipIds,
              _timelineController.selectedLayerIds,
            );
          }
        },
      ),
      (
        title: 'Add Timeline Marker at Playhead',
        subtitle: 'Place a colored marker with note',
        shortcut: 'Shift+M',
        icon: Icons.bookmark_add_rounded,
        action: () {
          if (!_isProcessing) _showMarkerDialog(atSec: _currentSec);
        },
      ),
      (
        title: 'Keyboard Shortcuts Manager',
        subtitle: 'View and customize all editor hotkeys',
        shortcut: '',
        icon: Icons.keyboard_rounded,
        action: () => showShortcutManagerDialog(
          context,
          onUpdated: () => setState(() {}),
        ),
      ),
      (
        title: 'Fit Timeline to Screen',
        subtitle: 'Zoom timeline to show full duration',
        shortcut: 'Backslash',
        icon: Icons.fit_screen_rounded,
        action: () => _timelineController.fitToScreen(),
      ),
      (
        title: 'Undo Last Edit',
        subtitle: 'Revert previous timeline/effect/caption change',
        shortcut: 'Ctrl+Z',
        icon: Icons.undo_rounded,
        action: _undo,
      ),
      (
        title: 'Redo Edit',
        subtitle: 'Re-apply undone change',
        shortcut: 'Ctrl+Y',
        icon: Icons.redo_rounded,
        action: _redo,
      ),
    ];

    final legacyCommands = commands.map((command) => ToolCommand(
          id: 'action-${ToolCommandRegistry.idFromTitle(command.title)}',
          title: command.title,
          description: command.subtitle,
          keywords: [command.title, command.subtitle],
          tabIndex: _selectedTab,
          icon: command.icon,
          shortcut: command.shortcut.isEmpty ? null : command.shortcut,
          action: command.action,
        ));
    final allCommands = [
      ...ToolCommandRegistry.commands,
      ...legacyCommands,
    ];
    final chosenCommand = await showDialog<ToolCommand>(
      context: context,
      builder: (_) => CommandPaletteDialog(commands: allCommands),
    );
    if (chosenCommand != null && mounted) {
      if (chosenCommand.action != null) {
        await chosenCommand.action!();
      } else {
        await _activateToolCommand(chosenCommand);
      }
    }
  }

  Future<void> _activateToolCommand(ToolCommand command) async {
    if (command.id == 'auto-dynamic-edit') {
      setState(() => _selectedTab = command.tabIndex);
      await _runAutoDynamicEdit();
      return;
    }
    if (command.id == 'keyframe-graph-editor' ||
        command.id == 'chroma-key') {
      setState(() {
        _selectedTab = 0;
        if (command.id == 'keyframe-graph-editor') {
          final selectedClipHasKeys = _selectedClip != null &&
              EffectsStore.of(_selectedClip!.id).keyframes.length >= 2;
          final selectedLayerHasKeys = _selectedLayer != null &&
              EffectsStore.of(_selectedLayer!.id).keyframes.length >= 2;
          if (!selectedClipHasKeys && !selectedLayerHasKeys) {
            final keyedClips = _clips
                .where((clip) => EffectsStore.of(clip.id).keyframes.length >= 2)
                .toList();
            final keyedLayers = _layers
                .where((layer) =>
                    EffectsStore.of(layer.id).keyframes.length >= 2)
                .toList();
            if (keyedClips.isNotEmpty) {
              _selectedClipId = keyedClips.first.id;
              _selectedClipTarget = 'video';
              _selectedLayerId = null;
            } else if (keyedLayers.isNotEmpty) {
              _selectedLayerId = keyedLayers.first.id;
              _selectedClipId = null;
            } else if (_activePreviewClip != null) {
              _selectedClipId = _activePreviewClip!.id;
              _selectedClipTarget = 'video';
              _selectedLayerId = null;
            }
          }
        } else {
          final selectedLayer = _selectedLayer;
          if (selectedLayer == null ||
              (selectedLayer.type != 'video' &&
                  selectedLayer.type != 'image')) {
            final effectLayers = _layers
                .where((layer) =>
                    (layer.type == 'video' || layer.type == 'image') &&
                    layer.isVisible)
                .toList();
            if (effectLayers.isNotEmpty) {
              _selectedLayerId = effectLayers.last.id;
              _selectedClipId = null;
            } else if (_activePreviewClip != null) {
              _selectedClipId = _activePreviewClip!.id;
              _selectedClipTarget = 'video';
              _selectedLayerId = null;
            }
          }
        }
      });
      ToolCommandRegistry.requestFocus(command.id);
      return;
    }
    if (command.id == 'adjustment-layer-track') {
      setState(() => _selectedTab = command.tabIndex);
      _handleAddLayerAction('adjustment_layer');
      return;
    }
    if (command.opensImageStudio) {
      setState(() {
        _selectedTab = 5;
        _showImageStudio = true;
      });
      return;
    }
    setState(() => _selectedTab = command.tabIndex);
    ToolCommandRegistry.requestFocus(command.id);
  }

  /// Determines the cleanest Smart Auto-Folder for any imported, generated, or reloaded file
  String _resolveAutoBinForPath(String path, String kind) {
    final baseLower = p.basename(path).toLowerCase();
    final fullLower = path.toLowerCase();
    if (baseLower.startsWith('broll_') || baseLower.contains('_broll_')) {
      return 'Auto B-Rolls';
    }
    if (kind == 'audio' || baseLower.startsWith('sfx_')) {
      return 'Audio & SFX';
    }
    if (kind == 'image' || kind == 'srt') {
      return 'Images & SRT';
    }
    if (baseLower.startsWith('hf_') ||
        baseLower.startsWith('cartoon_') ||
        baseLower.startsWith('scene_') ||
        baseLower.startsWith('hyperframes_') ||
        fullLower.contains('hyperframes')) {
      return 'Motion Graphics';
    }
    return 'Videos';
  }

  /// Collects all media file paths currently used anywhere on the active Timeline (V1, V2+, A1+, Nests, SRT)
  Set<String> _collectTimelineUsedPaths() {
    final used = <String>{};
    for (final c in _clips) {
      if (c.path.isNotEmpty) used.add(c.path);
    }
    void collectLayers(List<TimelineLayer> list) {
      for (final l in list) {
        if (l.type == 'nest') {
          collectLayers(l.nestedChildren);
        } else if ((l.type == 'video' || l.type == 'image' || l.type == 'audio') &&
            l.content.isNotEmpty) {
          used.add(l.content);
        }
      }
    }
    collectLayers(_layers);
    if (_activeSrtPath != null && _activeSrtPath!.isNotEmpty) {
      used.add(_activeSrtPath!);
    }
    for (final tr in _extraCaptionTracks) {
      if (tr.srtPath != null && tr.srtPath!.isNotEmpty) {
        used.add(tr.srtPath!);
      }
    }
    return used;
  }

  /// Auto-Restores all project files from V1 Clips, V2+/A2+ Layers (including Nests), and SRTs
  /// into their Smart Auto-Folders whenever a saved `.ffproj` project is reloaded!
  void _restoreMediaPoolFromTimeline() {
    final pathsToRestore = <String>[];
    final seen = <String>{};
    void queuePath(String? raw) {
      if (raw == null || raw.isEmpty) return;
      if (seen.add(raw) && File(raw).existsSync()) {
        pathsToRestore.add(raw);
      }
    }

    for (final c in _clips) {
      queuePath(c.path);
    }
    void scanLayers(List<TimelineLayer> list) {
      for (final l in list) {
        if (l.type == 'nest') {
          scanLayers(l.nestedChildren);
        } else if (l.type == 'video' || l.type == 'image' || l.type == 'audio') {
          queuePath(l.content);
        }
      }
    }
    scanLayers(_layers);
    queuePath(_activeSrtPath);
    for (final tr in _extraCaptionTracks) {
      queuePath(tr.srtPath);
    }

    if (pathsToRestore.isEmpty) return;
    int restored = 0;
    for (final path in pathsToRestore) {
      if (!_mediaPool.any((m) => m.path == path)) {
        _addFileToMediaPool(path, silent: true, forceAutoBin: true);
        restored++;
      }
    }
    if (restored > 0 && mounted) {
      setState(() {
        _activeBinFilter = 'ALL';
        _resourceFolderView = true;
        _statusMessage =
            'Project loaded & restored $restored file(s) into Auto-Folders!';
        _showStatusCard = true;
      });
    }
  }

  /// Adds media ONLY to the Resources Media Pool (does NOT auto-insert into Timeline)
  void _addFileToMediaPool(
    String path, {
    bool silent = false,
    bool forceAutoBin = false,
  }) {
    if (!File(path).existsSync()) return;
    if (_mediaPool.any((m) => m.path == path)) return;

    final ext = p.extension(path).toLowerCase();
    const audioExts = {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac'};
    const imageExts = {'.png', '.jpg', '.jpeg', '.webp'};
    final baseLower = p.basename(path).toLowerCase();
    final isBlackMatte = baseLower.startsWith('black_video_') ||
        baseLower.startsWith('color_matte_');
    final kind = ext == '.srt'
        ? 'srt'
        : audioExts.contains(ext)
            ? 'audio'
            : imageExts.contains(ext)
                ? 'image'
                : isBlackMatte
                    ? 'black_video'
                    : 'video';

    int fileBytes = 0;
    try {
      fileBytes = File(path).lengthSync();
    } catch (_) {}

    final autoBin = _resolveAutoBinForPath(path, kind);
    final isGeneratedAutoAsset = autoBin == 'Auto B-Rolls' ||
        autoBin == 'Motion Graphics' ||
        baseLower.startsWith('sfx_');
    final isInsideCustomUserBin = _activeBinFilter != 'ALL' &&
        !_autoFolderOrder.contains(_activeBinFilter);

    final targetBin = (forceAutoBin || isGeneratedAutoAsset || !isInsideCustomUserBin)
        ? autoBin
        : _activeBinFilter;

    if (!_bins.contains(targetBin)) {
      _bins.add(targetBin);
    }

    final newItem = _MediaPoolItem(
      id: 'res_${DateTime.now().microsecondsSinceEpoch}_${_mediaPool.length}',
      path: path,
      name: p.basename(path),
      kind: kind,
      binName: targetBin,
      fileSizeBytes: fileBytes,
    );
    setState(() {
      _mediaPool.add(newItem);
      if (!silent) {
        _statusMessage =
            'Imported to "$targetBin": ${newItem.displayName} (Drag to Timeline)';
      }
    });
    _probeMediaPoolMetadata(newItem);
  }

  /// Background non-blocking metadata probe (Duration, Resolution, FPS, Audio info)
  Future<void> _probeMediaPoolMetadata(_MediaPoolItem item) async {
    try {
      if (item.kind == 'srt') {
        final raw = const Utf8Decoder(allowMalformed: true)
            .convert(await File(item.path).readAsBytes());
        final blocks = raw.trim().split(RegExp(r'\r?\n\s*\r?\n'));
        if (mounted) {
          setState(() => item.extraInfo = '${blocks.length} captions');
        }
        return;
      }
      if (item.kind == 'sequence') return;

      final res =
          await Process.run(FFmpegService.ffmpegPath, ['-i', item.path]);
      final err = res.stderr.toString();

      double? durSec;
      final durMatch =
          RegExp(r'Duration:\s*(\d+):(\d+):(\d+\.\d+)').firstMatch(err);
      if (durMatch != null && item.kind != 'image') {
        durSec = int.parse(durMatch.group(1)!) * 3600 +
            int.parse(durMatch.group(2)!) * 60 +
            double.parse(durMatch.group(3)!);
      }

      String resolution = item.resolution;
      final dimMatch =
          RegExp(r'Video:.*?,\s*(\d{2,5})x(\d{2,5})').firstMatch(err);
      if (dimMatch != null) {
        int w = int.tryParse(dimMatch.group(1)!) ?? 0;
        int h = int.tryParse(dimMatch.group(2)!) ?? 0;
        if (w > 0 && h > 0) {
          final isRot = RegExp(r'rotation of\s+-?(?:90|270)',
                  caseSensitive: false)
              .hasMatch(err);
          if (isRot) {
            final tmp = w;
            w = h;
            h = tmp;
          }
          resolution = '${w}×$h';
        }
      }

      double? fps;
      if (item.kind == 'video' || item.kind == 'black_video') {
        final fpsMatch = RegExp(r'(\d+(?:\.\d+)?)\s*fps').firstMatch(err);
        if (fpsMatch != null) {
          final f = double.tryParse(fpsMatch.group(1)!);
          if (f != null && f > 1 && f < 240) fps = f;
        }
      }

      String extra = item.extraInfo;
      if (item.kind == 'audio') {
        final srMatch = RegExp(r'(\d{4,6})\s*Hz').firstMatch(err);
        if (srMatch != null) {
          final khz = (int.parse(srMatch.group(1)!) / 1000.0).toStringAsFixed(1);
          extra = '$khz kHz';
        }
      }

      if (mounted) {
        setState(() {
          if (durSec != null) item.durationSec = durSec;
          if (resolution.isNotEmpty) item.resolution = resolution;
          if (fps != null) item.fps = fps;
          if (extra.isNotEmpty) item.extraInfo = extra;
        });
      }
    } catch (_) {}
  }

  Future<void> _importAnyResource() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import Media to Resources Bin (Video, Audio, Image, SRT)',
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: [
        'mp4',
        'mov',
        'mkv',
        'avi',
        'webm',
        'mp3',
        'wav',
        'm4a',
        'aac',
        'ogg',
        'flac',
        'png',
        'jpg',
        'jpeg',
        'webp',
        'srt',
      ],
    );
    if (res == null) return;
    for (final path in res.paths.whereType<String>()) {
      _addFileToMediaPool(path);
    }
  }

  Future<void> _importSpecificMedia(String kind) async {
    FileType pickerType = FileType.custom;
    List<String>? exts;
    String title = 'Import Media';
    switch (kind) {
      case 'video':
        title = 'Import Video Files';
        exts = ['mp4', 'mov', 'mkv', 'avi', 'webm', 'flv', 'wmv'];
        break;
      case 'audio':
        title = 'Import Audio / Music / Voiceover';
        exts = ['mp3', 'wav', 'm4a', 'aac', 'ogg', 'flac'];
        break;
      case 'image':
        title = 'Import Images / Logos';
        exts = ['png', 'jpg', 'jpeg', 'webp'];
        break;
      case 'srt':
        title = 'Import .SRT Subtitles';
        exts = ['srt'];
        break;
      default:
        await _importAnyResource();
        return;
    }
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: title,
      allowMultiple: true,
      type: pickerType,
      allowedExtensions: exts,
    );
    if (res == null) return;
    for (final path in res.paths.whereType<String>()) {
      _addFileToMediaPool(path);
    }
  }

  /// Adds 1 or MANY media files (Images, Videos, Audio, SRT) sequentially to the Timeline!
  /// Images & Videos line up cleanly in sequence on V1 so Drag & Drop Transitions work immediately!
  Future<void> _addMultipleMediaToTimeline(
    List<String> paths, {
    bool autoPlay = false,
  }) async {
    final validPaths =
        paths.where((pth) => pth.isNotEmpty && File(pth).existsSync()).toList();
    if (validPaths.isEmpty) return;

    if (validPaths.length == 1) {
      await _addMediaToTimeline(validPaths.first, autoPlay: autoPlay);
      return;
    }

    _pushHistory();
    double v1Cursor = 0.0;
    for (final c in _clips) {
      if (c.endSec > v1Cursor) v1Cursor = c.endSec;
    }
    if (_currentSec > v1Cursor + 0.05) {
      v1Cursor = _currentSec;
    }
    double audioCursor = _currentSec;

    VideoClipItem? firstAddedClip;
    int addedCount = 0;

    for (final path in validPaths) {
      _addFileToMediaPool(path);
      final ext = p.extension(path).toLowerCase();
      const audioExts = {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac', '.opus', '.wma'};

      if (ext == '.srt') {
        await _loadSrtIntoCaptionsTrack(path);
        addedCount++;
        continue;
      }

      if (audioExts.contains(ext)) {
        final dur = await ClipService.probeDurationSec(path);
        final targetLane = _clips.isEmpty ? 'a1' : 'a2';
        final newLayer = TimelineLayer(
          id: 'aud_${DateTime.now().microsecondsSinceEpoch}_$addedCount',
          type: 'audio',
          name: p.basename(path),
          content: path,
          startSec: audioCursor,
          endSec: audioCursor + dur,
          position: targetLane,
          trackLane: 0,
        )..sourceDurationSec = dur;
        audioCursor += dur;
        setState(() {
          _layers.add(newLayer);
          _layerStyles.putIfAbsent(newLayer.id, () => LayerStyle());
        });
        addedCount++;
        continue;
      }

      final isImg = _isImagePath(path);
      final baseLower = p.basename(path).toLowerCase();
      final isBlackMatte = !isImg &&
          (baseLower.startsWith('black_video_') ||
              baseLower.startsWith('color_matte_') ||
              _mediaPool.any((m) => m.path == path && m.kind == 'black_video'));

      final double initialDur;
      final double maxStretchDur;
      if (isImg) {
        initialDur = 5.0;
        maxStretchDur = 36000.0;
      } else {
        final probedDur = await ClipService.probeDurationSec(path);
        initialDur = isBlackMatte ? math.max(probedDur, 30.0) : probedDur;
        maxStretchDur = isBlackMatte ? 36000.0 : probedDur;
      }

      final newClip = VideoClipItem(
        id: 'clip_${DateTime.now().microsecondsSinceEpoch}_$addedCount',
        path: path,
        name: isBlackMatte ? 'Black Video' : p.basename(path),
        startSec: v1Cursor,
        durationSec: initialDur,
        sourceDurationSec: maxStretchDur,
        hasAudio: !isImg && !isBlackMatte,
        isAudioLinked: !isImg && !isBlackMatte,
      );
      v1Cursor += initialDur;
      firstAddedClip ??= newClip;
      setState(() {
        _clips.add(newClip);
      });
      addedCount++;
    }

    if (firstAddedClip != null) {
      setState(() {
        _selectedClipId = firstAddedClip!.id;
        _playingClipId = firstAddedClip.id;
        _selectedClipTarget = 'video';
        _selectedLayerId = null;
        _selectedCaptionId = null;
        _selectedTab = 0;
        _currentPos =
            Duration(milliseconds: (firstAddedClip.startSec * 1000).round());
        _statusMessage =
            'Added $addedCount items sequentially onto V1! Drop Transitions between any two clips.';
        _showStatusCard = true;
      });
      await _loadPreview(
        firstAddedClip.path,
        autoPlay: autoPlay,
        clipId: firstAddedClip.id,
      );
    }
  }

  Future<void> _addMediaToTimeline(
    String path, {
    bool autoPlay = false,
    bool switchToPropertiesTab = true,
    bool forceA2 = false,
  }) async {
    if (path.startsWith('multi:')) {
      try {
        final decoded = (jsonDecode(path.substring(6)) as List)
            .map((e) => e.toString())
            .toList();
        await _addMultipleMediaToTimeline(decoded, autoPlay: autoPlay);
      } catch (_) {}
      return;
    }

    if (!File(path).existsSync()) return;
    _addFileToMediaPool(path);

    final ext = p.extension(path).toLowerCase();
    const audioExts = {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac', '.opus', '.wma'};

    if (ext == '.srt') {
      await _loadSrtIntoCaptionsTrack(path);
      return;
    }

    if (audioExts.contains(ext)) {
      final dur = await ClipService.probeDurationSec(path);
      if (!mounted) return;
      _pushHistory();
      final baseLower = p.basename(path).toLowerCase();
      final isSfxFile = forceA2 || baseLower.startsWith('sfx_');
      final targetLane = isSfxFile ? 'a2' : (_clips.isEmpty ? 'a1' : 'a2');
      final newLayer = TimelineLayer(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        type: 'audio',
        name: p.basename(path),
        content: path,
        startSec: _currentSec,
        endSec: _currentSec + dur,
        position: targetLane,
        trackLane: 0,
      )..sourceDurationSec = dur;
      setState(() {
        _layers.add(newLayer);
        _layerStyles.putIfAbsent(newLayer.id, () => LayerStyle());
        _selectedLayerId = newLayer.id;
        _selectedClipId = null;
        _selectedCaptionId = null;
        if (switchToPropertiesTab) _selectedTab = 0;
        _statusMessage =
            'Added Audio to Timeline (${targetLane.toUpperCase()}): ${p.basename(path)}';
      });
      _syncAudioLayerPlayers(_currentSec, forceSeek: true);
      return;
    }

    final isImg = _isImagePath(path);
    final baseLower = p.basename(path).toLowerCase();
    final isBlackMatte = !isImg &&
        (baseLower.startsWith('black_video_') ||
            baseLower.startsWith('color_matte_') ||
            _mediaPool.any((m) => m.path == path && m.kind == 'black_video'));

    final double initialDur;
    final double maxStretchDur;
    if (isImg) {
      initialDur = 5.0;
      maxStretchDur = 36000.0; // Drag right edge to stretch image duration freely!
    } else {
      final probedDur = await ClipService.probeDurationSec(path);
      if (!mounted) return;
      initialDur = isBlackMatte ? math.max(probedDur, 30.0) : probedDur;
      maxStretchDur = isBlackMatte ? 36000.0 : probedDur;
    }

    _pushHistory();
    double maxEnd = 0.0;
    for (final c in _clips) {
      if (c.endSec > maxEnd) maxEnd = c.endSec;
    }
    // Place at Playhead if Playhead is beyond existing V1 clips; otherwise append cleanly in sequence!
    final startAt = _clips.isEmpty
        ? (_currentSec >= 0.05 ? _currentSec : 0.0)
        : (_currentSec > maxEnd + 0.05 ? _currentSec : maxEnd);

    final isSilentTransparentOverlay = baseLower.contains('_transparent.') ||
        baseLower.endsWith('_transparent_vp8.webm');
    final newClip = VideoClipItem(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      path: path,
      name: isBlackMatte ? 'Black Video' : p.basename(path),
      startSec: startAt,
      durationSec: initialDur,
      sourceDurationSec: maxStretchDur,
      hasAudio: !isImg && !isBlackMatte && !isSilentTransparentOverlay,
      isAudioLinked: !isImg && !isBlackMatte && !isSilentTransparentOverlay,
    );

    setState(() {
      _clips.add(newClip);
      _selectedClipId = newClip.id;
      _playingClipId = newClip.id;
      _selectedClipTarget = 'video';
      _selectedLayerId = null;
      _selectedCaptionId = null;
      _selectedTab = 0;
      _currentPos = Duration(milliseconds: (newClip.startSec * 1000).round());
      _statusMessage = isImg
          ? 'Added Image to V1 (${initialDur.round()}s): ${newClip.name} — drag right edge to resize or add more for Transitions!'
          : 'Added to Timeline (V1 + A1): ${newClip.name}';
    });

    await _loadPreview(path, autoPlay: autoPlay, clipId: newClip.id);
  }

  /// Replaces an existing V1 clip IN-PLACE with a newly processed video (e.g. Punch Zoom,
  /// Ken Burns, Freeze Frame, Auto Jump-Cut) while keeping BOTH original & new clips in Resources,
  /// shifting any following clips cleanly, and preserving 1-Click Ctrl+Z Undo!
  Future<void> _replaceClipInTimeline(
    VideoClipItem targetClip,
    String newPath, {
    bool autoPlay = true,
  }) async {
    if (!File(newPath).existsSync()) return;
    _addFileToMediaPool(newPath);

    final newDur = await ClipService.probeDurationSec(newPath);
    if (!mounted) return;

    final idx = _clips.indexWhere((c) => c.id == targetClip.id);
    if (idx == -1) {
      await _addMediaToTimeline(newPath, autoPlay: autoPlay);
      return;
    }

    _pushHistory();
    final oldEnd = targetClip.endSec;
    final deltaDur = newDur - targetClip.durationSec;

    setState(() {
      final clip = _clips[idx];
      clip.path = newPath;
      clip.name = p.basename(newPath);
      clip.trimStartSec = 0.0;
      clip.durationSec = newDur;
      clip.sourceDurationSec = newDur;

      // Shift subsequent clips cleanly so there is never an overlap or broken gap
      if (deltaDur.abs() > 0.02) {
        for (int i = 0; i < _clips.length; i++) {
          if (i == idx) continue;
          if (_clips[i].startSec >= oldEnd - 0.05) {
            _clips[i].startSec =
                (_clips[i].startSec + deltaDur).clamp(0.0, 99999.0);
          }
        }
      }

      _selectedClipId = clip.id;
      _playingClipId = clip.id;
      _selectedClipTarget = 'video';
      _selectedLayerId = null;
      _selectedCaptionId = null;
      _currentPos = Duration(milliseconds: (clip.startSec * 1000).round());
    });

    await _loadPreview(newPath, autoPlay: autoPlay, clipId: targetClip.id);
  }

  bool _needsAlphaPngPreview(TimelineLayer layer, AdvancedEffectsData fx) {
    if (fx.chromaKeyEnabled) return true;
    final lower = layer.content.toLowerCase();
    return lower.endsWith('.webm') ||
        lower.endsWith('.mov') ||
        lower.contains('_transparent');
  }

  VideoController? _v2VideoControllerFor(TimelineLayer layer) {
    if (layer.type != 'video' || !File(layer.content).existsSync()) {
      return null;
    }
    if (_needsAlphaPngPreview(layer, EffectsStore.of(layer.id))) {
      return null;
    }
    final existing = _v2VideoPlayers[layer.id];
    final localSec = ((_currentSec - layer.startSec) + layer.sourceOffsetSec)
        .clamp(0.0, 99999.0)
        .toDouble();
    final targetPos = Duration(milliseconds: (localSec * 1000).round());
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    if (existing == null || existing.path != layer.content) {
      if (existing != null) {
        existing.player.dispose();
      }
      final p2 = Player();
      final ctrl = VideoController(p2);
      _v2VideoPlayers[layer.id] = (
        player: p2,
        controller: ctrl,
        path: layer.content,
      );
      _v2VideoLastSyncMs[layer.id] = nowMs;
      p2.setVolume(0.0);
      p2.open(Media(layer.content), play: _isPlaying).then((_) {
        if (!mounted || _v2VideoPlayers[layer.id]?.player != p2) return;
        if (targetPos.inMilliseconds > 50) {
          p2.seek(targetPos);
        }
      });
      return ctrl;
    }

    final p2 = existing.player;
    if (_isPlaying && !p2.state.playing) {
      p2.play();
    } else if (!_isPlaying && p2.state.playing) {
      p2.pause();
    }

    final lastMs = _v2VideoLastSyncMs[layer.id] ?? 0;
    final driftMs =
        (p2.state.position.inMilliseconds - targetPos.inMilliseconds).abs();
    final maxDriftMs = _isPlaying ? 450 : 120;
    if (driftMs > maxDriftMs && (nowMs - lastMs) >= 180) {
      _v2VideoLastSyncMs[layer.id] = nowMs;
      p2.seek(targetPos);
    }
    return existing.controller;
  }

  void _disposeAllV2VideoPlayers() {
    for (final entry in _v2VideoPlayers.values) {
      try {
        entry.player.dispose();
      } catch (_) {}
    }
    _v2VideoPlayers.clear();
    _v2VideoLastSyncMs.clear();
  }

  /// Real-Time Multi-Track Audio Layer Playback Engine (Plays ALL A1, A2, A3, A4+ audio & SFX layers live!)
  /// Supports look-ahead pre-warming (zero latency on short SFX!), V1 gaps, Mute/Solo, Layer Volume, Fades & Auto-Ducking.
  void _syncAudioLayerPlayers(double timelineSec, {bool forceSeek = false}) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (!forceSeek && _isPlaying && (nowMs - _lastAudioSyncTickMs) < 35) {
      return;
    }
    _lastAudioSyncTickMs = nowMs;

    final visibleAudio = TimelineLayer.flattenVisible(_layers)
        .where((l) =>
            l.type == 'audio' &&
            l.content.isNotEmpty &&
            File(l.content).existsSync())
        .toList();

    final visibleById = <String, TimelineLayer>{
      for (final l in visibleAudio) l.id: l,
    };

    // 1. Dispose or pause players whose layers were removed, muted/hidden, or changed path
    final toRemove = <String>[];
    for (final e in _audioLayerPlayers.entries) {
      final layer = visibleById[e.key];
      if (layer == null || layer.content != e.value.path) {
        try {
          e.value.wantsPlay = false;
          e.value.player.pause();
          e.value.player.dispose();
        } catch (_) {}
        toRemove.add(e.key);
      }
    }
    for (final id in toRemove) {
      _audioLayerPlayers.remove(id);
      _audioLayerLastSyncMs.remove(id);
    }

    if (visibleAudio.isEmpty) return;

    // Check if V1 speech/audio is currently playing (for live Auto-Ducking of A2+ layers!)
    bool v1SpeakingNow = false;
    if (_autoDucking && _clips.isNotEmpty) {
      final c = _clipAtTime(timelineSec);
      if (c != null && c.hasAudio && !c.isAudioMuted && c.volume > 0.05) {
        v1SpeakingNow = true;
      }
    }

    // 2. Sync every visible audio layer (A1 independent, A2, A3, A4...)
    for (final layer in visibleAudio) {
      final isActive =
          timelineSec >= layer.startSec - 0.03 && timelineSec < layer.endSec - 0.02;
      final isUpcoming = _isPlaying &&
          layer.startSec > timelineSec &&
          layer.startSec <= timelineSec + 3.0;
      final shouldPlayNow = _isPlaying && isActive;

      final localSec = ((timelineSec - layer.startSec) + layer.sourceOffsetSec)
          .clamp(0.0, 99999.0)
          .toDouble();
      final targetMs = (localSec * 1000).round();

      // Compute exact live volume with Master Volume, Layer Volume, Fade-In/Out & Auto-Ducking
      final st = _layerStyles[layer.id];
      final layerVol = (st?.scale ?? 1.0).clamp(0.0, 2.0).toDouble();
      double fadeGain = 1.0;
      final elapsed = (timelineSec - layer.startSec).clamp(0.0, 99999.0).toDouble();
      final remaining = (layer.endSec - timelineSec).clamp(0.0, 99999.0).toDouble();
      final fi = st?.fadeInSec ?? 0.0;
      final fo = st?.fadeOutSec ?? 0.0;
      if (fi > 0.04 && elapsed < fi) {
        fadeGain = math.min(fadeGain, (elapsed / fi).clamp(0.0, 1.0));
      }
      if (fo > 0.04 && remaining < fo) {
        fadeGain = math.min(fadeGain, (remaining / fo).clamp(0.0, 1.0));
      }
      final duckGain = (v1SpeakingNow && layer.position != 'a1') ? 0.35 : 1.0;
      final effVol = (_volume * layerVol * fadeGain * duckGain)
          .clamp(0.0, 100.0)
          .toDouble();

      var entry = _audioLayerPlayers[layer.id];

      // Only allocate players for active layers or upcoming layers within 3.0s
      if (entry == null) {
        if (!shouldPlayNow && !isUpcoming) continue;
        final pAud = Player();
        entry = _AudioLayerPlayerEntry(
          player: pAud,
          path: layer.content,
          isReady: false,
          isOpening: true,
          wantsPlay: shouldPlayNow,
          lastTargetSec: isActive ? localSec : layer.sourceOffsetSec,
          lastVolume: effVol,
        );
        _audioLayerPlayers[layer.id] = entry;
        _audioLayerLastSyncMs[layer.id] = nowMs;

        final capturedEntry = entry;
        final capturedId = layer.id;
        pAud.setVolume(effVol);
        pAud.open(Media(layer.content), play: false).then((_) async {
          if (!mounted || _audioLayerPlayers[capturedId] != capturedEntry) {
            return;
          }
          capturedEntry.isOpening = false;
          capturedEntry.isReady = true;

          // Re-check live playhead after async open finishes (~60-120ms on Windows mpv)
          final liveLayer = TimelineLayer.flattenVisible(_layers)
              .where((l) => l.id == capturedId && l.type == 'audio')
              .firstOrNull;
          if (liveLayer == null || !capturedEntry.wantsPlay || !_isPlaying) {
            final preSeekMs =
                ((liveLayer?.sourceOffsetSec ?? 0.0) * 1000).round();
            if (preSeekMs > 40) {
              try {
                await capturedEntry.player
                    .seek(Duration(milliseconds: preSeekMs));
              } catch (_) {}
            }
            return;
          }
          final nowLiveSec = _currentSec;
          if (nowLiveSec >= liveLayer.startSec - 0.05 &&
              nowLiveSec < liveLayer.endSec - 0.02) {
            final liveLocal =
                ((nowLiveSec - liveLayer.startSec) + liveLayer.sourceOffsetSec)
                    .clamp(0.0, 99999.0)
                    .toDouble();
            try {
              await capturedEntry.player.setVolume(capturedEntry.lastVolume);
              if (liveLocal > 0.06) {
                await capturedEntry.player
                    .seek(Duration(milliseconds: (liveLocal * 1000).round()));
              }
              await capturedEntry.player.play();
              _audioLayerLastSyncMs[capturedId] =
                  DateTime.now().millisecondsSinceEpoch;
            } catch (_) {}
          }
        }).catchError((_) {
          capturedEntry.isOpening = false;
        });
        continue;
      }

      // Existing player entry
      entry.wantsPlay = shouldPlayNow;
      entry.lastTargetSec = isActive ? localSec : layer.sourceOffsetSec;
      if ((entry.lastVolume - effVol).abs() > 0.8) {
        entry.lastVolume = effVol;
        if (entry.isReady) {
          entry.player.setVolume(effVol);
        }
      }

      if (!entry.isReady || entry.isOpening) continue;

      final lastSyncMs = _audioLayerLastSyncMs[layer.id] ?? 0;
      if (shouldPlayNow) {
        final playerPosMs = entry.player.state.position.inMilliseconds;
        final driftMs = (playerPosMs - targetMs).abs();
        final isStoppedOrDone =
            !entry.player.state.playing || entry.player.state.completed;

        if (forceSeek || isStoppedOrDone) {
          if (forceSeek || (nowMs - lastSyncMs) >= 120) {
            _audioLayerLastSyncMs[layer.id] = nowMs;
            entry.player.setVolume(effVol);
            if (forceSeek ||
                entry.player.state.completed ||
                driftMs > 120 ||
                (targetMs <= 60 && playerPosMs > 80)) {
              entry.player.seek(Duration(milliseconds: targetMs));
            }
            entry.player.play();
          }
        } else if (driftMs > 380 && (nowMs - lastSyncMs) >= 350) {
          _audioLayerLastSyncMs[layer.id] = nowMs;
          entry.player.seek(Duration(milliseconds: targetMs));
        }
      } else {
        if (entry.player.state.playing) {
          entry.player.pause();
        }
        // Keep upcoming pre-warmed SFX parked cleanly at its start offset
        if (isUpcoming && (nowMs - lastSyncMs) >= 400) {
          final startOffMs = (layer.sourceOffsetSec * 1000).round();
          if ((entry.player.state.position.inMilliseconds - startOffMs).abs() >
              90) {
            _audioLayerLastSyncMs[layer.id] = nowMs;
            entry.player.seek(Duration(milliseconds: startOffMs));
          }
        }
      }
    }

    // 3. Keep memory lean when project has many SFX clips (>10 players)
    if (_audioLayerPlayers.length > 10) {
      final staleIds = <String>[];
      for (final e in _audioLayerPlayers.entries) {
        final l = visibleById[e.key];
        if (l == null) continue;
        final dist = timelineSec < l.startSec
            ? (l.startSec - timelineSec)
            : (timelineSec > l.endSec ? (timelineSec - l.endSec) : 0.0);
        if (!e.value.wantsPlay && dist > 6.0) {
          staleIds.add(e.key);
        }
      }
      for (final id in staleIds) {
        try {
          _audioLayerPlayers[id]?.player.dispose();
        } catch (_) {}
        _audioLayerPlayers.remove(id);
        _audioLayerLastSyncMs.remove(id);
        if (_audioLayerPlayers.length <= 8) break;
      }
    }
  }

  void _pauseAllAudioLayerPlayers() {
    for (final entry in _audioLayerPlayers.values) {
      entry.wantsPlay = false;
      try {
        if (entry.player.state.playing) {
          entry.player.pause();
        }
      } catch (_) {}
    }
    _audioLayerLastSyncMs.clear();
  }

  void _disposeAllAudioLayerPlayers() {
    for (final entry in _audioLayerPlayers.values) {
      try {
        entry.wantsPlay = false;
        entry.player.dispose();
      } catch (_) {}
    }
    _audioLayerPlayers.clear();
    _audioLayerLastSyncMs.clear();
  }

  /// Extracts a lightweight 10 FPS transparent RGBA PNG sequence for any V2 video overlay
  /// (transparent `.mov`/`.webm` OR green/blue-screen `.mp4` with Chroma Key ON) so Live Preview
  /// displays the ACTUAL transparent animated graphic directly over V1 video — zero green screen!
  void _ensureV2OverlayPreviewFrames(
    TimelineLayer layer,
    AdvancedEffectsData fx, {
    bool prioritize = false,
  }) {
    if (layer.type != 'video' || !File(layer.content).existsSync()) return;
    final sig =
        '${layer.content}|${layer.sourceOffsetSec.toStringAsFixed(2)}|${fx.chromaKeyEnabled}|${fx.chromaKeyColor}|${fx.chromaSimilarity.toStringAsFixed(2)}|${fx.chromaBlend.toStringAsFixed(2)}|${fx.chromaDespill}';
    final existing = _v2OverlayPreviewCache[layer.id];
    if (existing != null && existing.sig == sig) return;
    final loadKey = '${layer.id}|$sig';

    if (_v2OverlayPreviewLoading.contains(loadKey)) {
      if (prioritize) {
        final qIdx =
            _v2OverlayPreviewQueue.indexWhere((e) => e.loadKey == loadKey);
        if (qIdx > 0) {
          final item = _v2OverlayPreviewQueue.removeAt(qIdx);
          _v2OverlayPreviewQueue.insert(0, item);
        }
      }
      return;
    }

    _v2OverlayPreviewLoading.add(loadKey);
    final task = (layer: layer, fx: fx, sig: sig, loadKey: loadKey);
    if (prioritize) {
      _v2OverlayPreviewQueue.insert(0, task);
    } else {
      _v2OverlayPreviewQueue.add(task);
    }
    _pumpV2OverlayPreviewQueue();
  }

  void _pumpV2OverlayPreviewQueue() {
    while (_v2OverlayPreviewActiveWorkers < 2 &&
        _v2OverlayPreviewQueue.isNotEmpty) {
      final job = _v2OverlayPreviewQueue.removeAt(0);
      _v2OverlayPreviewActiveWorkers++;
      _runV2OverlayPreviewExtraction(job).whenComplete(() {
        _v2OverlayPreviewActiveWorkers =
            math.max(0, _v2OverlayPreviewActiveWorkers - 1);
        _v2OverlayPreviewLoading.remove(job.loadKey);
        if (mounted) _pumpV2OverlayPreviewQueue();
      });
    }
  }

  Future<void> _runV2OverlayPreviewExtraction(
    ({TimelineLayer layer, AdvancedEffectsData fx, String sig, String loadKey})
        job,
  ) async {
    final layer = job.layer;
    final fx = job.fx;
    final sig = job.sig;
    try {
      const previewFps = 10.0;
      final cacheRoot = Directory(
        p.join(
          Directory.systemTemp.path,
          'ff_studio_v2_prev',
          'v2_${sig.hashCode.abs()}',
        ),
      );
      if (!cacheRoot.existsSync()) {
        cacheRoot.createSync(recursive: true);
      }

      List<String> existingPngs = cacheRoot
          .listSync()
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.png'))
          .map((f) => f.path)
          .toList()
        ..sort();

      if (existingPngs.isEmpty) {
        final vfParts = <String>[
          'fps=${previewFps.round()}',
          'scale=640:-2:flags=bilinear',
          'format=rgba',
        ];
        if (fx.chromaKeyEnabled) {
          final ckHex =
              fx.chromaKeyColor == 'blue' ? '0x0000FF' : '0x00FF00';
          final sim =
              fx.chromaSimilarity.clamp(0.05, 0.80).toStringAsFixed(2);
          final blend =
              fx.chromaBlend.clamp(0.0, 0.60).toStringAsFixed(2);
          vfParts.add('colorkey=$ckHex:$sim:$blend');
          if (fx.chromaDespill) {
            final dType = fx.chromaKeyColor == 'blue' ? 'blue' : 'green';
            vfParts.add('despill=type=$dType:mix=0.45:expand=0');
          }
          vfParts.add('format=rgba');
        }

        final outPattern = p.join(cacheRoot.path, 'f_%04d.png');
        final maxDur =
            (layer.endSec - layer.startSec).clamp(0.5, 30.0).toDouble();
        final lowerSrc = layer.content.toLowerCase();
        final webmDecoderArgs = lowerSrc.endsWith('.webm')
            ? <String>[
                '-c:v',
                lowerSrc.contains('_vp8.webm') ? 'libvpx' : 'libvpx-vp9',
              ]
            : const <String>[];
        final offsetArgs = layer.sourceOffsetSec > 0.02
            ? <String>['-ss', layer.sourceOffsetSec.toStringAsFixed(2)]
            : const <String>[];

        var res = await Process.run(FFmpegService.ffmpegPath, [
          '-y',
          ...webmDecoderArgs,
          ...offsetArgs,
          '-t',
          maxDur.toStringAsFixed(2),
          '-i',
          layer.content,
          '-vf',
          vfParts.join(','),
          '-pix_fmt',
          'rgba',
          outPattern,
        ]).timeout(const Duration(seconds: 30));

        // Fallback without despill if needed
        if (res.exitCode != 0 && fx.chromaKeyEnabled && fx.chromaDespill) {
          final simpleVf =
              vfParts.where((s) => !s.startsWith('despill=')).join(',');
          await Process.run(FFmpegService.ffmpegPath, [
            '-y',
            ...webmDecoderArgs,
            ...offsetArgs,
            '-t',
            maxDur.toStringAsFixed(2),
            '-i',
            layer.content,
            '-vf',
            simpleVf,
            '-pix_fmt',
            'rgba',
            outPattern,
          ]).timeout(const Duration(seconds: 30));
        }

        existingPngs = cacheRoot
            .listSync()
            .whereType<File>()
            .where((f) => f.path.toLowerCase().endsWith('.png'))
            .map((f) => f.path)
            .toList()
          ..sort();
      }

      final durKey = (layer.endSec - layer.startSec)
          .clamp(0.5, 60.0)
          .toStringAsFixed(1);
      final failKey =
          '${layer.id}|${layer.content}|${layer.sourceOffsetSec.toStringAsFixed(2)}|$durKey|${fx.chromaKeyEnabled}|${fx.chromaKeyColor}|${fx.chromaSimilarity.toStringAsFixed(2)}|${fx.chromaBlend.toStringAsFixed(2)}|${fx.chromaDespill}';

      if (existingPngs.isNotEmpty && mounted) {
        setState(() {
          _v2OverlayPreviewFailed.remove(failKey);
          _v2OverlayPreviewCache[layer.id] = (
            frames: existingPngs,
            fps: previewFps,
            sig: sig,
          );
        });
      } else if (mounted) {
        setState(() => _v2OverlayPreviewFailed.add(failKey));
      }
    } catch (_) {
      final durKey = (layer.endSec - layer.startSec)
          .clamp(0.5, 60.0)
          .toStringAsFixed(1);
      final failKey =
          '${layer.id}|${layer.content}|${layer.sourceOffsetSec.toStringAsFixed(2)}|$durKey|${fx.chromaKeyEnabled}|${fx.chromaKeyColor}|${fx.chromaSimilarity.toStringAsFixed(2)}|${fx.chromaBlend.toStringAsFixed(2)}|${fx.chromaDespill}';
      if (mounted) {
        setState(() => _v2OverlayPreviewFailed.add(failKey));
      }
    }
  }

  /// Adds a HyperFrames rendered MP4/Transparent MOV to Timeline:
  /// - If Green Screen is ON and V1 already has video, places it directly on V2 at Playhead
  ///   with Chroma Key (#00FF00 + Despill) automatically enabled!
  /// - Otherwise adds normally onto V1.
  Future<void> _addHyperFramesGraphicToTimeline(
    String path, {
    required bool isGreenScreen,
  }) async {
    if (!File(path).existsSync()) return;
    _addFileToMediaPool(path);

    final lowerPath = path.toLowerCase();
    final isAlreadyAlphaMov = lowerPath.endsWith('_transparent.webm') ||
        lowerPath.endsWith('_transparent_vp8.webm') ||
        lowerPath.endsWith('.mov');

    if (!isGreenScreen || _clips.isEmpty) {
      await _addMediaToTimeline(path, autoPlay: true);
      if (isGreenScreen && !isAlreadyAlphaMov && _clips.isNotEmpty) {
        final clip = _clips.last;
        final fx = EffectsStore.of(clip.id);
        setState(() {
          fx.chromaKeyEnabled = true;
          fx.chromaKeyColor = 'green';
          fx.chromaSimilarity = 0.30;
          fx.chromaBlend = 0.08;
          fx.chromaDespill = true;
        });
      }
      return;
    }

    final dur = await ClipService.probeDurationSec(path);
    if (!mounted) return;
    _pushHistory();
    final layerId = 'hf_v2_${DateTime.now().microsecondsSinceEpoch}';
    final startAt = _currentSec.clamp(0.0, 99999.0).toDouble();
    final newLayer = TimelineLayer(
      id: layerId,
      type: 'video',
      name: p.basename(path),
      content: path,
      startSec: startAt,
      endSec: startAt + dur,
      position: 'center',
      size: 500,
      trackLane: 0,
    )..sourceDurationSec = dur;

    final fx = EffectsStore.of(layerId);
    // If HyperFrames already stripped green screen into a transparent RGBA .mov, no double-keying needed!
    fx.chromaKeyEnabled = !isAlreadyAlphaMov;
    fx.chromaKeyColor = 'green';
    fx.chromaSimilarity = 0.30;
    fx.chromaBlend = 0.08;
    fx.chromaDespill = true;

    setState(() {
      _layers.add(newLayer);
      _layerStyles[layerId] = LayerStyle();
      _selectedLayerId = layerId;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _selectedTab = 0;
      _isProcessing = false;
      _progress = 1.0;
      _statusMessage = isAlreadyAlphaMov
          ? 'Transparent Overlay "${newLayer.name}" added on V2 (${startAt.toStringAsFixed(1)}s–${(startAt + dur).toStringAsFixed(1)}s) — Green Screen Removed!'
          : 'Added "${newLayer.name}" on V2 (${startAt.toStringAsFixed(1)}s–${(startAt + dur).toStringAsFixed(1)}s) with Auto Chroma Key ON!';
      _showStatusCard = true;
    });
    _syncSpinner();
    _ensureV2OverlayPreviewFrames(newLayer, fx);
  }

  /// Joins multiple rendered HyperFrames 2D Cartoon scenes sequentially onto V1 Timeline
  /// and optionally applies smooth 0.5s Dissolve transitions between every scene cut!
  Future<void> _addHyperFramesCartoonScenesToTimeline(
    List<String> paths, {
    bool autoTransitions = true,
  }) async {
    final valid =
        paths.where((pth) => pth.isNotEmpty && File(pth).existsSync()).toList();
    if (valid.isEmpty) return;

    final startClipIndex = _clips.length;
    await _addMultipleMediaToTimeline(valid, autoPlay: true);
    if (!mounted) return;

    setState(() {
      if (autoTransitions && valid.length >= 2) {
        final firstCut = startClipIndex;
        final lastCut = math.min(_clips.length - 2, startClipIndex + valid.length - 2);
        for (int cut = firstCut; cut <= lastCut; cut++) {
          final leftId = _clips[cut].id;
          _cutTransitionsByClipId[leftId] = 'dissolve';
          _cutDurationsByClipId[leftId] = 0.5;
        }
        _statusMessage =
            'Joined ${valid.length} 2D Cartoon Scenes on V1 with smooth Dissolve transitions!';
      }
      _isProcessing = false;
      _progress = 1.0;
      _showStatusCard = true;
    });
    _syncSpinner();
  }

  /// Returns existing C1 transcript immediately, OR runs Offline Whisper on the active V1 clip,
  /// saves those captions onto C1, and returns them for the Auto B-Roll Director!
  Future<List<CaptionItem>> _ensureTranscriptForAutoBRoll() async {
    if (_captions.isNotEmpty) {
      await AudioCueAnalyzerService.enrichExistingCaptions(
        captions: _captions,
        mediaPath: _activePreviewClip?.path,
        language: _whisperLang,
        clipOffsetSec: _activePreviewClip?.startSec ?? 0.0,
      );
      return List<CaptionItem>.from(_captions);
    }
    final activeClip = _activePreviewClip;
    if (activeClip == null || !File(activeClip.path).existsSync()) {
      return const [];
    }

    final trRes = await AudioCueAnalyzerService.transcribeWithAudioCues(
      activeClip.path,
      language: _whisperLang,
      modelSize: _whisperModel,
      burnIntoVideo: false,
      maxWordsPerCaption: 0,
      includeEmojis: false,
      clipOffsetSec: activeClip.startSec,
      onProgress: (msg, prog) {
        if (mounted) {
          setState(() {
            _statusMessage = 'Transcribing for B-Roll: $msg';
            _progress = (prog * 0.40).clamp(0.04, 0.40);
            _showStatusCard = true;
          });
        }
      },
    );
    final srtPath = trRes.srtPath;

    final loaded = await AiToolsService.loadCaptionsFromSrt(srtPath);
    final clipStart = activeClip.startSec;
    final clipEnd = activeClip.endSec;
    for (final cap in loaded) {
      cap.startSec += clipStart;
      cap.endSec += clipStart;
      if (_clips.length > 1 && cap.endSec > clipEnd) {
        cap.endSec = clipEnd;
      }
    }
    final valid = loaded.where((c) => c.endSec > c.startSec + 0.05).toList();
    if (valid.isNotEmpty && mounted) {
      _pushHistory();
      setState(() {
        _activeSrtPath = srtPath;
        _rawCaptions
          ..clear()
          ..addAll(valid.map((c) => c.copy()));
        _captions
          ..clear()
          ..addAll(valid);
        _captionStyle.isVisible = true;
        _captionListRev++;
      });
    }
    return valid;
  }

  /// Places all rendered transparent RGBA `.mov` Auto B-Roll overlays onto V2 at their exact
  /// speech timestamps, pre-warms Live Preview frames, and supports 1-Click Ctrl+Z Undo!
  Future<void> _addAutoBRollsToV2Timeline(
    List<({String path, double startSec, double endSec, String title})> brolls,
  ) async {
    final valid = brolls
        .where((b) => b.path.isNotEmpty && File(b.path).existsSync())
        .toList();
    if (valid.isEmpty) return;

    _pushHistory();
    final createdLayers = <({TimelineLayer layer, AdvancedEffectsData fx})>[];
    final stamp = DateTime.now().microsecondsSinceEpoch;

    setState(() {
      for (int i = 0; i < valid.length; i++) {
        final b = valid[i];
        _addFileToMediaPool(b.path);
        final dur = (b.endSec - b.startSec).clamp(1.5, 30.0).toDouble();
        final lowerB = b.path.toLowerCase();
        final isAlreadyAlphaMov = lowerB.endsWith('_transparent.webm') ||
            lowerB.endsWith('_transparent_vp8.webm') ||
            lowerB.endsWith('.mov');
        final layerId = 'broll_v2_${stamp}_$i';
        final layer = TimelineLayer(
          id: layerId,
          type: 'video',
          name: 'B-Roll: ${b.title}',
          content: b.path,
          startSec: b.startSec.clamp(0.0, 99999.0).toDouble(),
          endSec: (b.startSec + dur).clamp(0.5, 99999.0).toDouble(),
          position: 'center',
          size: 500,
          trackLane: 0, // All placed cleanly side-by-side on V2!
        )..sourceDurationSec = dur;

        final fx = EffectsStore.of(layerId);
        fx.chromaKeyEnabled = !isAlreadyAlphaMov;
        fx.chromaKeyColor = 'green';
        fx.chromaSimilarity = 0.30;
        fx.chromaBlend = 0.08;
        fx.chromaDespill = true;

        _layers.add(layer);
        _layerStyles[layerId] = LayerStyle();
        createdLayers.add((layer: layer, fx: fx));
      }

      if (createdLayers.isNotEmpty) {
        _selectedLayerId = createdLayers.first.layer.id;
        _selectedClipId = null;
        _selectedCaptionId = null;
      }
      _isProcessing = false;
      _progress = 1.0;
      _statusMessage =
          'Placed ${createdLayers.length} Transparent English B-Rolls on V2 at Exact Timestamps! (Ctrl+Z Undo)';
      _showStatusCard = true;
    });
    _syncSpinner();

    for (final item in createdLayers) {
      _ensureV2OverlayPreviewFrames(item.layer, item.fx);
    }
  }

  /// Moves a V1 clip (Video or Image) up to V2, or an A1 clip audio down to A2
  void _handleMoveClipTrack(VideoClipItem clip, String target, int direction) {
    _pushHistory();
    if (target == 'video' && direction < 0) {
      final isImg = _isImageClip(clip);
      final newLayer = TimelineLayer(
        id: 'v2_${DateTime.now().microsecondsSinceEpoch}',
        type: isImg ? 'image' : 'video',
        name: clip.name,
        content: clip.path,
        startSec: clip.startSec,
        endSec: clip.endSec,
        position: 'center',
        size: isImg ? 500 : 320,
        trackLane: 0,
      );
      setState(() {
        _clips.removeWhere((c) => c.id == clip.id);
        _layers.add(newLayer);
        _layerStyles[newLayer.id] = LayerStyle(
          scale: clip.scale,
          rotation: clip.rotation,
          opacity: clip.opacity,
        );
        _selectedClipId = null;
        _selectedLayerId = newLayer.id;
        _statusMessage = 'Moved "${clip.name}" from V1 → V2';
      });
      _syncPreviewAfterTimelineEdit();
    } else if (target == 'audio' && direction > 0 && clip.hasAudio) {
      final newAudio = TimelineLayer(
        id: 'a2_${DateTime.now().microsecondsSinceEpoch}',
        type: 'audio',
        name: '${clip.name} (Audio)',
        content: clip.path,
        startSec: clip.startSec,
        endSec: clip.endSec,
        position: 'a2',
        trackLane: 0,
      );
      setState(() {
        clip.hasAudio = false;
        _layers.add(newAudio);
        _layerStyles[newAudio.id] = LayerStyle();
        _selectedClipId = null;
        _selectedLayerId = newAudio.id;
        _statusMessage = 'Moved "${clip.name}" audio from A1 → A2';
      });
      _player.setVolume(0.0);
    }
  }

  /// Directly moves an audio layer to track A1, A2, A3, or A4 without displacing other clips!
  void _handleMoveLayerToAudioTrack(int idx, int targetTrackNum) {
    if (idx < 0 || idx >= _layers.length) return;
    final layer = _layers[idx];
    if (layer.type != 'audio') return;

    _pushHistory();
    setState(() {
      if (targetTrackNum <= 1) {
        layer.position = 'a1';
        layer.trackLane = 0;
        _statusMessage = 'Moved "${layer.name}" → A1';
      } else {
        layer.position = 'a2';
        layer.trackLane = (targetTrackNum - 2).clamp(0, 8).toInt();
        _statusMessage = 'Moved "${layer.name}" → A$targetTrackNum';
      }
    });
  }

  /// Moves a layer cleanly between tracks (V1 <-> V2 <-> V3 <-> V4 / A1 <-> A2 <-> A3)
  /// WITHOUT swapping or pushing other layers on the target track!
  void _handleMoveLayerTrack(int idx, int direction) {
    if (idx < 0 || idx >= _layers.length) return;
    final layer = _layers[idx];
    final isAudio = layer.type == 'audio' || layer.type == 'empty_audio';

    if (isAudio) {
      if (layer.type == 'audio' && layer.position == 'a1' && direction > 0) {
        _pushHistory();
        setState(() {
          layer.position = 'a2';
          layer.trackLane = 0;
          _statusMessage = 'Moved "${layer.name}" from A1 → A2';
        });
        return;
      }
      if (direction > 0) {
        if (layer.trackLane < 6) {
          _pushHistory();
          setState(() {
            layer.trackLane = layer.trackLane + 1;
            _statusMessage = 'Moved "${layer.name}" → A${layer.trackLane + 2}';
          });
        }
        return;
      }
      if (direction < 0) {
        _pushHistory();
        setState(() {
          if (layer.trackLane > 0) {
            layer.trackLane = layer.trackLane - 1;
            _statusMessage = 'Moved "${layer.name}" → A${layer.trackLane + 2}';
          } else if (layer.type == 'audio') {
            layer.position = 'a1';
            _statusMessage = 'Moved "${layer.name}" from A2 → A1';
          }
        });
        return;
      }
      return;
    }

    // Visual layers (V2, V3, V4...): drag UP increments trackLane, drag DOWN decrements trackLane!
    if (direction < 0) {
      if (layer.trackLane < 6) {
        _pushHistory();
        setState(() {
          layer.trackLane = layer.trackLane + 1;
          _statusMessage = 'Moved "${layer.name}" → V${layer.trackLane + 2}';
        });
      }
      return;
    }

    if (direction > 0) {
      if (layer.trackLane > 0) {
        _pushHistory();
        setState(() {
          layer.trackLane = layer.trackLane - 1;
          _statusMessage = 'Moved "${layer.name}" → V${layer.trackLane + 2}';
        });
        return;
      }

      // Already on V2 (trackLane == 0) & dragged DOWN -> move Video OR Image onto V1!
      if (layer.type == 'video' || layer.type == 'image') {
        _pushHistory();
        final dur = (layer.endSec - layer.startSec).clamp(0.5, 99999.0).toDouble();
        final isImg = layer.type == 'image' || _isImagePath(layer.content);
        final prevStyle = _layerStyles[layer.id];
        final restoredClip = VideoClipItem(
          id: 'v1_${DateTime.now().microsecondsSinceEpoch}',
          path: layer.content,
          name: layer.name,
          startSec: layer.startSec,
          durationSec: dur,
          sourceDurationSec: isImg ? 36000.0 : dur,
          hasAudio: !isImg,
          isAudioLinked: !isImg,
          scale: prevStyle?.scale ?? 1.0,
          rotation: prevStyle?.rotation ?? 0.0,
          opacity: prevStyle?.opacity ?? 1.0,
        );
        setState(() {
          _layers.removeAt(idx);
          _layerStyles.remove(layer.id);
          _clips.add(restoredClip);
          _selectedLayerId = null;
          _selectedClipId = restoredClip.id;
          _selectedClipTarget = 'video';
          _statusMessage = 'Moved "${layer.name}" from V2 → V1';
        });
      }
    }
  }

  void _handleAddLayerAction(String type) {
    if (type == 'adjustment_layer') {
      final usedLanes = _layers
          .where((layer) => layer.type != 'audio' && layer.type != 'empty_audio')
          .map((layer) => layer.trackLane)
          .toList();
      final lane = usedLanes.isEmpty
          ? 0
          : (usedLanes.reduce((a, b) => a > b ? a : b) + 1)
              .clamp(0, 12)
              .toInt();
      final start = _currentSec.clamp(0.0, 359999.0).toDouble();
      final end = math.max(start + 5.0, _playableTimelineEndSec).toDouble();
      final layer = AdjustmentLayer(
        id: 'adjustment_${DateTime.now().microsecondsSinceEpoch}',
        name: 'Adjustment Layer',
        startSec: start,
        endSec: end,
        trackLane: lane,
      );
      _pushHistory();
      setState(() {
        _layers.add(layer);
        _layerStyles[layer.id] = LayerStyle();
        _selectedLayerId = layer.id;
        _selectedClipId = null;
        _selectedCaptionId = null;
        _statusMessage =
            'Added Adjustment Layer on V${lane + 2}. Adjust its grade in Properties.';
      });
      return;
    }
    if (type == 'video_track') {
      final usedLanes = _layers
          .where((l) => l.type != 'audio' && l.type != 'empty_audio')
          .map((l) => l.trackLane)
          .toSet();
      int nextLane = 0;
      while (usedLanes.contains(nextLane)) {
        nextLane++;
      }
      _pushHistory();
      setState(() {
        _layers.add(TimelineLayer(
          id: 'open_v_${DateTime.now().microsecondsSinceEpoch}',
          type: 'empty_video',
          name: 'Open Video Layer',
          content: '',
          startSec: 0,
          endSec: 5,
          trackLane: nextLane,
        ));
        _statusMessage = 'Added Video Layer (V${nextLane + 2})';
      });
      return;
    }
    if (type == 'audio_track') {
      final usedLanes = _layers
          .where((l) =>
              (l.type == 'audio' && l.position != 'a1') ||
              l.type == 'empty_audio')
          .map((l) => l.trackLane)
          .toSet();
      int nextLane = 0;
      while (usedLanes.contains(nextLane)) {
        nextLane++;
      }
      _pushHistory();
      setState(() {
        _layers.add(TimelineLayer(
          id: 'open_a_${DateTime.now().microsecondsSinceEpoch}',
          type: 'empty_audio',
          name: 'Open Audio Layer',
          content: '',
          startSec: 0,
          endSec: 5,
          trackLane: nextLane,
        ));
        _statusMessage = 'Added Audio Layer (A${nextLane + 2})';
      });
      return;
    }
    _showAddLayerDialog(type);
  }

  Future<void> _populateEmptyTrack(int idx, String itemType) async {
    if (idx < 0 || idx >= _layers.length) return;
    final id = _layers[idx].id;
    final lane = _layers[idx].trackLane;

    if (itemType == 'video') {
      final res = await FilePicker.platform.pickFiles(type: FileType.video);
      if (res == null || res.files.single.path == null) return;
      final vidPath = res.files.single.path!;
      setState(() => _layers.removeAt(idx));
      await _addMediaToTimeline(vidPath, autoPlay: false);
      return;
    }

    if (itemType == 'audio') {
      final res = await FilePicker.platform.pickFiles(type: FileType.audio);
      if (res == null || res.files.single.path == null) return;
      final audPath = res.files.single.path!;
      final dur = await ClipService.probeDurationSec(audPath);
      _pushHistory();
      final filled = TimelineLayer(
        id: id,
        type: 'audio',
        name: p.basename(audPath),
        content: audPath,
        startSec: _currentSec,
        endSec: _currentSec + dur,
        position: 'a2',
        trackLane: lane,
      );
      setState(() {
        _layers[idx] = filled;
        _layerStyles[id] = LayerStyle();
      });
      _selectLayer(filled);
      return;
    }

    if (itemType == 'image') {
      final res = await FilePicker.platform.pickFiles(type: FileType.image);
      if (res == null || res.files.single.path == null) return;
      final imgPath = res.files.single.path!;
      _pushHistory();
      final filled = TimelineLayer(
        id: id,
        type: 'image',
        name: p.basename(imgPath),
        content: imgPath,
        startSec: _currentSec,
        endSec: _currentSec + 5.0,
        position: 'center',
        size: 500,
        trackLane: lane,
      );
      setState(() {
        _layers[idx] = filled;
        _layerStyles[id] = LayerStyle();
      });
      _selectLayer(filled);
      return;
    }

    if (itemType == 'text') {
      _pushHistory();
      final txt = _textController.text.trim().isEmpty
          ? 'New Text'
          : _textController.text.trim();
      final filled = TimelineLayer(
        id: id,
        type: 'text',
        name: txt,
        content: txt,
        startSec: _currentSec,
        endSec: _currentSec + 5.0,
        position: 'center',
        size: _textSize.round(),
        color: _textColor,
        fontPath: _activeFontPath,
        align: _textAlign,
        textCase: _textCase,
        letterSpacing: _letterSpacing,
        lineSpacing: _lineSpacing,
        bgOpacity: _textBgOpacity,
        isBold: _textIsBold,
      );
      setState(() {
        _layers[idx] = filled;
        _layerStyles[id] = LayerStyle(
          hasStroke: _textHasStroke,
          strokeColor: _textStrokeColor,
          strokeWidth: _textStrokeWidth,
        );
        if (_loadedTextFontFamily != null) {
          _layerFontFamilies[id] = _loadedTextFontFamily!;
        }
      });
      _selectLayer(filled);
      return;
    }

    if (itemType == 'shape') {
      _pushHistory();
      final filled = TimelineLayer(
        id: id,
        type: 'shape',
        name: 'Rectangle Box',
        content: 'rectangle',
        startSec: _currentSec,
        endSec: _currentSec + 5.0,
        position: 'center',
        size: 160,
        color: '#06B6D4',
        bgOpacity: 0.75,
      );
      setState(() {
        _layers[idx] = filled;
        _layerStyles[id] = LayerStyle(
          hasStroke: false,
          strokeColor: '#FFFFFF',
          strokeWidth: 3.0,
        );
      });
      _selectLayer(filled);
    }
  }

  Future<void> _loadSrtIntoCaptionsTrack(
    String srtPath, {
    String? targetTrackId,
  }) async {
    final loaded = await AiToolsService.loadCaptionsFromSrt(srtPath);
    if (loaded.isEmpty) {
      _setStatus('No valid subtitle entries found in SRT.');
      return;
    }
    // Always edit a protected working copy so the user's original external .SRT is never silently overwritten!
    final workingSrtPath =
        await ProjectRecoveryService.createWorkingSrtCopy(srtPath);
    if (!mounted) return;
    final tid = targetTrackId ?? _activeCaptionTrackId;
    final extra = tid == 'C1' ? null : _findExtraCaptionTrack(tid);
    _pushHistory();
    setState(() {
      if (extra != null) {
        extra.srtPath = workingSrtPath;
        extra.rawCaptions
          ..clear()
          ..addAll(_buildRawBaseCaptions(loaded));
        extra.captions
          ..clear()
          ..addAll(loaded);
        extra.style.isVisible = true;
        _selectedCaptionId = extra.captions.first.id;
      } else {
        _activeSrtPath = workingSrtPath;
        _rawCaptions
          ..clear()
          ..addAll(_buildRawBaseCaptions(loaded));
        _captions
          ..clear()
          ..addAll(loaded);
        _captionStyle.isVisible = true;
        _selectedCaptionId = _captions.first.id;
      }
      _captionListRev++;
      _selectedClipId = null;
      _selectedLayerId = null;
      _statusMessage = 'Loaded ${loaded.length} captions onto $tid Track!';
      _showStatusCard = true;
    });
  }

  Future<void> _importSrtToTimeline() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import .SRT Subtitles onto C1 Track',
      type: FileType.custom,
      allowedExtensions: ['srt'],
    );
    if (res == null || res.files.single.path == null) return;
    await _loadSrtIntoCaptionsTrack(res.files.single.path!);
  }

  void _addCaptionAtPlayhead() {
    _pushHistory();
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final st = extra?.style ?? _captionStyle;
    final list = extra?.captions ?? _captions;
    final start = _currentSec;
    final newCap = CaptionItem(
      id: 'cap_${tid}_${DateTime.now().microsecondsSinceEpoch}',
      startSec: start,
      endSec: start + 3.0,
      text: st.isRtl ? 'نیا کیپشن یہاں لکھیں' : 'New Caption Text',
    );
    setState(() {
      list.add(newCap);
      list.sort((a, b) => a.startSec.compareTo(b.startSec));
      _selectedCaptionId = newCap.id;
      _selectedClipId = null;
      _selectedLayerId = null;
      st.isVisible = true;
      _selectedTab = 0;
      _statusMessage =
          'Added caption block on $tid at ${start.toStringAsFixed(1)}s';
    });
  }

  void _selectCaption(CaptionItem cap, {String? trackId}) {
    final resolvedTrack = trackId ??
        (_captions.any((c) => c.id == cap.id)
            ? 'C1'
            : (_extraCaptionTracks
                    .where((t) => t.captions.any((c) => c.id == cap.id))
                    .map((t) => t.id)
                    .firstOrNull ??
                _activeCaptionTrackId));
    setState(() {
      _activeCaptionTrackId = resolvedTrack;
      _selectedCaptionId = cap.id;
      _selectedClipId = null;
      _selectedLayerId = null;
      _selectedTab = 0;
      _statusMessage =
          'Selected $resolvedTrack Caption (${cap.startSec.toStringAsFixed(1)}s–${cap.endSec.toStringAsFixed(1)}s)';
    });
  }

  void _deleteCaption(CaptionItem cap, {String? trackId}) {
    if (_isProcessing) return;
    _pushHistory();
    setState(() {
      String removedFrom = trackId ?? 'C1';
      if (trackId == null || trackId == 'C1') {
        final before = _captions.length;
        _captions.removeWhere((c) => c.id == cap.id);
        if (_captions.length != before) {
          removedFrom = 'C1';
          _syncRawCaptionsAfterEdit(trackId: 'C1');
        }
      }
      for (final t in _extraCaptionTracks) {
        if (trackId == null || trackId == t.id) {
          final before = t.captions.length;
          t.captions.removeWhere((c) => c.id == cap.id);
          if (t.captions.length != before) {
            removedFrom = t.id;
            _syncRawCaptionsAfterEdit(trackId: t.id);
          }
        }
      }
      if (_selectedCaptionId == cap.id) _selectedCaptionId = null;
      _captionListRev++;
      _statusMessage = 'Deleted caption block from $removedFrom Track.';
    });
  }

  void _addShapeLayer(String shapeType) {
    _pushHistory();
    final labels = {
      'rectangle': 'Rectangle Box',
      'circle': 'Circle Shape',
      'rounded_box': 'Rounded Box',
      'line': 'Accent Line',
      'fullscreen': 'Full Screen Overlay',
    };
    final newLayer = TimelineLayer(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      type: 'shape',
      name: labels[shapeType] ?? 'Shape',
      content: shapeType,
      startSec: _currentSec,
      endSec: _currentSec + 5.0,
      position: 'center',
      size: shapeType == 'fullscreen' ? 1080 : 260,
      color: '#06B6D4',
      bgOpacity: 0.75,
    );
    setState(() {
      _layers.add(newLayer);
      _layerStyles[newLayer.id] = LayerStyle(
        hasStroke: false,
        strokeColor: '#FFFFFF',
        strokeWidth: 3.0,
      );
      _selectedLayerId = newLayer.id;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _selectedTab = 0;
      _statusMessage = 'Added ${newLayer.name}';
    });
  }

  void _addPresetTextLayer(String presetKind) {
    _pushHistory();
    String defaultTxt = _textController.text.trim();
    double sizeVal = _textSize;
    String posVal = _textPosition;

    if (presetKind == 'title') {
      defaultTxt = defaultTxt.isEmpty ? 'Main Heading Title' : defaultTxt;
      sizeVal = 64;
      posVal = 'center';
    } else if (presetKind == 'subtitle') {
      defaultTxt = defaultTxt.isEmpty ? 'Subtitle Caption Text' : defaultTxt;
      sizeVal = 42;
      posVal = 'bottom';
    } else if (presetKind == 'body') {
      defaultTxt = defaultTxt.isEmpty ? 'Body description text' : defaultTxt;
      sizeVal = 30;
      posVal = 'bottom_left';
    }

    _textController.text = defaultTxt;
    final newLayer = TimelineLayer(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      type: 'text',
      name: defaultTxt,
      content: defaultTxt,
      startSec: _currentSec,
      endSec: _currentSec + 5.0,
      position: posVal,
      size: sizeVal.round(),
      color: _textColor,
      fontPath: _activeFontPath,
      align: _textAlign,
      textCase: _textCase,
      letterSpacing: _letterSpacing,
      lineSpacing: _lineSpacing,
      bgOpacity: _textBgOpacity,
      isBold: _textIsBold,
    );
    setState(() {
      _layers.add(newLayer);
      _layerStyles[newLayer.id] = LayerStyle(
        hasStroke: _textHasStroke,
        strokeColor: _textStrokeColor,
        strokeWidth: _textStrokeWidth,
      );
      if (_loadedTextFontFamily != null) {
        _layerFontFamilies[newLayer.id] = _loadedTextFontFamily!;
      }
      _selectedLayerId = newLayer.id;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _propTextController.text = defaultTxt;
      _statusMessage = 'Added text layer: $defaultTxt';
    });
  }

  void _selectClip(VideoClipItem clip, String target) async {
    setState(() {
      _selectedClipId = clip.id;
      _selectedClipTarget = target;
      _selectedLayerId = null;
      _selectedCaptionId = null;
      _selectedTab = 0;
      _statusMessage = target == 'audio'
          ? 'Selected Audio (A1): ${clip.name}'
          : 'Selected Video (V1): ${clip.name}';
    });
    final playheadInside =
        _currentSec >= clip.startSec - 0.05 && _currentSec <= clip.endSec + 0.05;
    final targetGlobal = playheadInside ? _currentSec : clip.startSec;
    final sp = clip.speed > 0.05 ? clip.speed : 1.0;
    final localSec =
        (((targetGlobal - clip.startSec) * sp) + clip.trimStartSec)
            .clamp(0.0, math.max<double>(0.0, clip.sourceDurationSec - 0.05))
            .toDouble();
    if (!playheadInside && mounted) {
      final nextDur = Duration(milliseconds: (targetGlobal * 1000).round());
      _playheadPosNotifier.value = nextDur;
      setState(() {
        _currentPos = nextDur;
      });
    }
    if (_isImageClip(clip)) {
      await _player.pause();
      await _loadPreview(clip.path, autoPlay: false, clipId: clip.id);
      return;
    }
    if (_previewPath != clip.path || _playingClipId != clip.id) {
      await _loadPreview(
        clip.path,
        autoPlay: false,
        clipId: clip.id,
        seekLocalSec: localSec,
      );
    } else if (playheadInside) {
      _seekLockUntil = DateTime.now().add(const Duration(milliseconds: 250));
      await _player.seek(Duration(milliseconds: (localSec * 1000).round()));
    }
    _player.setVolume(
        (!clip.hasAudio || clip.isAudioMuted) ? 0.0 : (_volume * clip.volume).clamp(0.0, 100.0).toDouble());
    _player.setRate(clip.speed);
  }

  void _selectLayer(TimelineLayer layer) {
    setState(() {
      _selectedLayerId = layer.id;
      _selectedClipId = null;
      _selectedCaptionId = null;
      final st = _layerStyles.putIfAbsent(layer.id, () => LayerStyle());
      if (layer.type == 'text') {
        _propTextController.text = layer.content;
        _textController.text = layer.content;
        _textSize = layer.size.toDouble();
        _textColor = ColorUtils.toHex(ColorUtils.parseColor(layer.color));
        _textAlign = layer.align;
        _textCase = layer.textCase;
        _letterSpacing = layer.letterSpacing;
        _lineSpacing = layer.lineSpacing;
        _textBgOpacity = layer.bgOpacity;
        _textIsBold = layer.isBold;
        _textHasStroke = st.hasStroke;
        _textStrokeColor = st.strokeColor;
        _textStrokeWidth = st.strokeWidth;
        _selectedTab = 0;
      } else {
        _selectedTab = 0;
      }
      _statusMessage = 'Selected ${layer.type.toUpperCase()}: ${layer.name}';
    });
    if (layer.type == 'audio' &&
        _clips.isEmpty &&
        _previewPath != layer.content &&
        File(layer.content).existsSync()) {
      _loadPreview(layer.content, autoPlay: false);
    }
  }

  void _deleteSelected() {
    if (_isProcessing) return;
    if (_timelineController.deleteMultiSelectedIfAny()) return;
    if (_selectedCaptionId != null) {
      final cap = _selectedCaption;
      if (cap != null) _deleteCaption(cap);
      return;
    }
    if (_selectedLayerId != null) {
      _pushHistory();
      setState(() {
        if (_selectedLayerId != null) {
          EffectsStore.releaseMaskLayer(_selectedLayerId!);
        }
        _layers.removeWhere((l) => l.id == _selectedLayerId);
        _layerStyles.remove(_selectedLayerId);
        _layerFontFamilies.remove(_selectedLayerId);
        _selectedLayerId = null;
        _statusMessage = 'Layer deleted.';
      });
      _syncPreviewAfterTimelineEdit();
      return;
    }
    final clip = _selectedClip;
    if (clip != null) {
      _pushHistory();
      if (_selectedClipTarget == 'audio') {
        setState(() {
          clip.hasAudio = false;
          _selectedClipTarget = 'video';
          _statusMessage = 'Audio track (A1) deleted for ${clip.name}.';
        });
        _player.setVolume(0.0);
      } else {
        setState(() {
          _clips.removeWhere((c) => c.id == clip.id);
          _pruneOrphanedTransitions();
          _selectedClipId = _clips.isNotEmpty ? _clips.last.id : null;
          _statusMessage = 'Video clip deleted from timeline.';
        });
        _syncPreviewAfterTimelineEdit();
      }
    }
  }

  void _copyEffectsTo(String srcId, String dstId) {
    final srcFx = EffectsStore.of(srcId);
    final dstFx = EffectsStore.of(dstId);
    dstFx.blurType = srcFx.blurType;
    dstFx.blurStrength = srcFx.blurStrength;
    dstFx.maskType = srcFx.maskType;
    dstFx.maskSize = srcFx.maskSize;
    dstFx.maskX = srcFx.maskX;
    dstFx.maskY = srcFx.maskY;
    dstFx.maskRadius = srcFx.maskRadius;
    dstFx.maskFeather = srcFx.maskFeather;
    dstFx.maskInvert = srcFx.maskInvert;
    dstFx.cropLeft = srcFx.cropLeft;
    dstFx.cropRight = srcFx.cropRight;
    dstFx.cropTop = srcFx.cropTop;
    dstFx.cropBottom = srcFx.cropBottom;
    dstFx.cropZoomFill = srcFx.cropZoomFill;
    dstFx.blendMode = srcFx.blendMode;
    dstFx.easing = srcFx.easing;
    dstFx.chromaKeyEnabled = srcFx.chromaKeyEnabled;
    dstFx.chromaKeyColor = srcFx.chromaKeyColor;
    dstFx.chromaSimilarity = srcFx.chromaSimilarity;
    dstFx.chromaBlend = srcFx.chromaBlend;
    dstFx.chromaDespill = srcFx.chromaDespill;
  }

  void _copyEffectsShifted(String srcId, String dstId, double shiftSec) {
    _copyEffectsTo(srcId, dstId);
    final srcFx = EffectsStore.of(srcId);
    final dstFx = EffectsStore.of(dstId);
    dstFx.keyframes
      ..clear()
      ..addAll(srcFx.keyframes.map((k) => k.copyWith(
            timeSec: (k.timeSec + shiftSec).clamp(0.0, 99999.0).toDouble(),
          )));
  }

  TimelineLayer _cloneLayerObject(
    TimelineLayer src, {
    required String newId,
    required double newStartSec,
  }) {
    final dur = (src.endSec - src.startSec).clamp(0.4, 99999.0).toDouble();
    final clonedChildren = src.nestedChildren.map((child) {
      final cid = 'ch_${DateTime.now().microsecondsSinceEpoch}_${child.id.hashCode}';
      final childCopy = _cloneLayerObject(
        child,
        newId: cid,
        newStartSec: child.startSec + (newStartSec - src.startSec),
      );
      return childCopy;
    }).toList();
    final cloned = src.type == 'adjustment'
        ? AdjustmentLayer(
            id: newId,
            name: src.name,
            startSec: newStartSec,
            endSec: newStartSec + dur,
            isVisible: src.isVisible,
            trackLane: src.trackLane,
            adjustmentBrightness: src.adjustmentBrightness,
            adjustmentContrast: src.adjustmentContrast,
            adjustmentSaturation: src.adjustmentSaturation,
            adjustmentBlur: src.adjustmentBlur,
            adjustmentGrain: src.adjustmentGrain,
            adjustmentOpacity: src.adjustmentOpacity,
          )
        : TimelineLayer(
            id: newId,
            type: src.type,
            name: src.name,
            content: src.content,
            startSec: newStartSec,
            endSec: newStartSec + dur,
            position: src.position,
            xPos: src.xPos,
            yPos: src.yPos,
            size: src.size,
            color: src.color,
            fontPath: src.fontPath,
            isVisible: src.isVisible,
            align: src.align,
            textCase: src.textCase,
            letterSpacing: src.letterSpacing,
            lineSpacing: src.lineSpacing,
            bgOpacity: src.bgOpacity,
            isBold: src.isBold,
            trackLane: src.trackLane,
            nestedChildren: clonedChildren,
            adjustmentBrightness: src.adjustmentBrightness,
            adjustmentContrast: src.adjustmentContrast,
            adjustmentSaturation: src.adjustmentSaturation,
            adjustmentBlur: src.adjustmentBlur,
            adjustmentGrain: src.adjustmentGrain,
            adjustmentOpacity: src.adjustmentOpacity,
          );
    cloned.sourceOffsetSec = src.sourceOffsetSec;
    cloned.sourceDurationSec = src.sourceDurationSec;
    return cloned;
  }

  void _copySelected() {
    if (_selectedClip != null) {
      final c = _selectedClip!;
      setState(() {
        _copiedClip = c.copy();
        _copiedClipFx = EffectsStore.of(c.id);
        _copiedLayer = null;
        _copiedLayerStyle = null;
        _copiedLayerFx = null;
        _copiedCaption = null;
        _statusMessage = 'Copied "${c.name}" (Press Ctrl+V to paste at Playhead)';
        _showStatusCard = true;
      });
      return;
    }
    if (_selectedLayer != null &&
        _selectedLayer!.type != 'empty_video' &&
        _selectedLayer!.type != 'empty_audio') {
      final l = _selectedLayer!;
      setState(() {
        _copiedLayer = _cloneLayerObject(l, newId: l.id, newStartSec: l.startSec);
        _copiedLayerStyle = (_layerStyles[l.id] ?? LayerStyle()).copy();
        _copiedLayerFx = EffectsStore.of(l.id);
        _copiedClip = null;
        _copiedClipFx = null;
        _copiedCaption = null;
        _statusMessage = 'Copied layer "${l.name}" (Press Ctrl+V to paste at Playhead)';
        _showStatusCard = true;
      });
      return;
    }
    if (_selectedCaption != null) {
      final cap = _selectedCaption!;
      setState(() {
        _copiedCaption = cap.copy();
        _copiedClip = null;
        _copiedLayer = null;
        _statusMessage = 'Copied caption (Press Ctrl+V to paste at Playhead)';
        _showStatusCard = true;
      });
      return;
    }
    _setStatus('Select a clip, image, layer, or caption first to copy (Ctrl+C).');
  }

  void _pasteAtPlayhead() {
    if (_isProcessing) return;

    if (_copiedClip != null) {
      final src = _copiedClip!;
      _pushHistory();
      final newId = 'paste_${DateTime.now().microsecondsSinceEpoch}';
      final pasted = src.copy(newId: newId, newStartSec: _currentSec);
      if (_copiedClipFx != null) {
        _copyEffectsTo(src.id, newId);
      }
      setState(() {
        // Shift following V1 clips right if pasting would overlap an existing clip
        final shiftNeeded = pasted.durationSec;
        for (final existing in _clips) {
          if (existing.startSec < pasted.endSec - 0.02 &&
              existing.endSec > pasted.startSec + 0.02) {
            final push = pasted.endSec - existing.startSec;
            if (push > 0.02) {
              for (final later in _clips) {
                if (later.startSec >= existing.startSec - 0.02) {
                  later.startSec += math.max(push, shiftNeeded);
                }
              }
            }
            break;
          }
        }
        _clips.add(pasted);
        _selectedClipId = pasted.id;
        _selectedClipTarget = 'video';
        _selectedLayerId = null;
        _selectedCaptionId = null;
        final nextPos = Duration(milliseconds: (pasted.endSec * 1000).round());
        _currentPos = nextPos;
        _playheadPosNotifier.value = nextPos;
        _statusMessage =
            'Pasted "${pasted.name}" on V1 at ${pasted.startSec.toStringAsFixed(1)}s (Press Ctrl+V again to chain!)';
        _showStatusCard = true;
      });
      return;
    }

    if (_copiedLayer != null) {
      final src = _copiedLayer!;
      _pushHistory();
      final newId = 'pastel_${DateTime.now().microsecondsSinceEpoch}';
      final pasted = _cloneLayerObject(src, newId: newId, newStartSec: _currentSec);
      if (_copiedLayerFx != null) {
        _copyEffectsTo(src.id, newId);
      }
      setState(() {
        _layers.add(pasted);
        _layerStyles[newId] = (_copiedLayerStyle ?? LayerStyle()).copy();
        final fam = _layerFontFamilies[src.id];
        if (fam != null) _layerFontFamilies[newId] = fam;
        _selectedLayerId = pasted.id;
        _selectedClipId = null;
        _selectedCaptionId = null;
        _currentPos =
            Duration(milliseconds: (pasted.endSec * 1000).round());
        _statusMessage =
            'Pasted "${pasted.name}" on V${pasted.trackLane + 2} at ${pasted.startSec.toStringAsFixed(1)}s';
        _showStatusCard = true;
      });
      return;
    }

    if (_copiedCaption != null) {
      final src = _copiedCaption!;
      final dur = (src.endSec - src.startSec).clamp(0.4, 999.0).toDouble();
      final pasted = CaptionItem(
        id: 'cap_p_${DateTime.now().microsecondsSinceEpoch}',
        startSec: _currentSec,
        endSec: _currentSec + dur,
        text: src.text,
      );
      _pushHistory();
      final list = _editingCaptions;
      setState(() {
        list.add(pasted);
        list.sort((a, b) => a.startSec.compareTo(b.startSec));
        _syncRawCaptionsAfterEdit(trackId: _activeCaptionTrackId);
        _selectedCaptionId = pasted.id;
        final nextPos = Duration(milliseconds: (pasted.endSec * 1000).round());
        _currentPos = nextPos;
        _playheadPosNotifier.value = nextPos;
        _captionListRev++;
        _statusMessage = 'Pasted caption at ${pasted.startSec.toStringAsFixed(1)}s';
      });
      return;
    }

    _setStatus('Clipboard is empty — select any item and press Ctrl+C first.');
  }

  void _duplicateSelected() {
    if (_isProcessing) return;
    if (_selectedClip != null) {
      _duplicateClip(_selectedClip!);
      return;
    }
    if (_selectedLayer != null) {
      final idx = _layers.indexWhere((l) => l.id == _selectedLayer!.id);
      if (idx != -1) _duplicateLayer(idx);
      return;
    }
    if (_selectedCaption != null) {
      _copySelected();
      _seekToSeconds(_selectedCaption!.endSec);
      _pasteAtPlayhead();
    }
  }

  void _duplicateClip(VideoClipItem clip) {
    if (_isProcessing) return;
    _pushHistory();
    final newId = 'dup_${DateTime.now().microsecondsSinceEpoch}';
    final dup = clip.copy(
      newId: newId,
      newStartSec: clip.endSec,
    );
    _copyEffectsTo(clip.id, newId);
    setState(() {
      // Shift downstream V1 clips right so duplicate never overlaps following clips
      for (final other in _clips) {
        if (other.id == clip.id) continue;
        if (other.startSec >= clip.endSec - 0.05) {
          other.startSec += dup.durationSec;
        }
      }
      _clips.add(dup);
      _selectedClipId = dup.id;
      _statusMessage = 'Duplicated "${clip.name}" right after on V1';
      _showStatusCard = true;
    });
  }

  void _duplicateLayer(int idx) {
    if (idx < 0 || idx >= _layers.length) return;
    final src = _layers[idx];
    if (src.type == 'empty_video' || src.type == 'empty_audio') return;
    _pushHistory();
    final newId = 'dupl_${DateTime.now().microsecondsSinceEpoch}';
    final dup = _cloneLayerObject(src, newId: newId, newStartSec: src.endSec);
    _copyEffectsTo(src.id, newId);
    setState(() {
      _layers.add(dup);
      _layerStyles[newId] = (_layerStyles[src.id] ?? LayerStyle()).copy();
      final fam = _layerFontFamilies[src.id];
      if (fam != null) _layerFontFamilies[newId] = fam;
      _selectedLayerId = dup.id;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _statusMessage = 'Duplicated "${src.name}" on same track';
      _showStatusCard = true;
    });
  }

  /// Premiere Pro-Style Audio & Video Synchronization:
  /// - 'audio': Offline FFmpeg PCM + 3-Stage Cross-Correlation Waveform Match (2ms precision!)
  /// - 'start': Aligns selected audio/video clips to exact same start timestamp
  /// - 'end': Aligns selected audio/video clips to exact same end timestamp
  Future<void> _handleTimelineSynchronize(
    List<String> selectedClipIds,
    List<String> selectedLayerIds, {
    String? mode,
  }) async {
    if (_isAnyBusy) return;

    // Resolve target clips & layers: use selection if 2+ items selected, else include all V1 clips + audio layers!
    final selClips = _clips
        .where((c) => selectedClipIds.contains(c.id))
        .toList();
    final selLayers = _layers
        .where((l) =>
            selectedLayerIds.contains(l.id) &&
            l.type != 'empty_video' &&
            l.type != 'empty_audio')
        .toList();

    final useSelection = (selClips.length + selLayers.length) >= 2;
    final targetClips = useSelection ? selClips : List<VideoClipItem>.from(_clips);
    final targetLayers = useSelection
        ? selLayers
        : _layers
            .where((l) => l.type == 'audio')
            .toList();

    final totalItems = targetClips.length + targetLayers.length;
    if (totalItems < 2) {
      _setStatus(
        'Add at least 1 video and 1 audio clip (or 2 clips) on the timeline to synchronize.',
      );
      return;
    }

    String chosenMode = mode ?? 'audio';
    bool muteScratchV1 = false;
    String refClipId = targetClips.isNotEmpty
        ? targetClips.first.id
        : (targetLayers.isNotEmpty ? targetLayers.first.id : '');

    // If opened via "Synchronize..." menu / dialog, show clean Premiere Pro-style Synchronize Dialog
    if (mode == null) {
      final audioLayersCount =
          targetLayers.where((l) => l.type == 'audio').length;
      final defaultMode =
          (targetClips.isNotEmpty && audioLayersCount > 0) ? 'audio' : 'start';
      chosenMode = defaultMode;

      final picked = await showDialog<
          ({String mode, String refId, bool muteV1})?>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) {
            final th = StudioTheme.current;
            return AlertDialog(
              backgroundColor: th.bgPanel,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: th.borderStrong),
              ),
              title: const Row(
                children: [
                  Icon(Icons.sync_rounded, size: 18, color: Color(0xFF22D3EE)),
                  SizedBox(width: 8),
                  Text('Synchronize Audio & Video',
                      style: TextStyle(fontSize: 13.5)),
                ],
              ),
              content: SizedBox(
                width: 380,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF06B6D4).withAlpha(20),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                            color: const Color(0xFF06B6D4).withAlpha(80)),
                      ),
                      child: Text(
                        'Items to Sync: ${targetClips.length} Video Clip(s) + ${targetLayers.length} Track Layer(s)',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF67E8F9),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (targetClips.length > 1) ...[
                      DropdownButtonFormField<String>(
                        value: refClipId,
                        isDense: true,
                        dropdownColor: StudioTheme.current.bgPanel,
                        style:
                            const TextStyle(fontSize: 11.5, color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'Reference Video (Anchor)',
                          isDense: true,
                        ),
                        items: [
                          for (final c in targetClips)
                            DropdownMenuItem(
                              value: c.id,
                              child: Text(
                                '${c.name} (${c.startSec.toStringAsFixed(1)}s)',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) setDialogState(() => refClipId = v);
                        },
                      ),
                      const SizedBox(height: 10),
                    ],
                    const Text(
                      'Synchronize Point:',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.white70),
                    ),
                    const SizedBox(height: 6),
                    RadioListTile<String>(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      contentPadding: EdgeInsets.zero,
                      activeColor: const Color(0xFF22D3EE),
                      value: 'audio',
                      groupValue: chosenMode,
                      title: const Text(
                        'Audio Waveform (Auto Match — Premiere Style)',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Matches camera audio & external mic/voiceover waveform to exact millisecond',
                        style: TextStyle(fontSize: 11.0, color: Colors.white54),
                      ),
                      onChanged: (v) =>
                          setDialogState(() => chosenMode = v ?? 'audio'),
                    ),
                    RadioListTile<String>(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      contentPadding: EdgeInsets.zero,
                      activeColor: const Color(0xFF4ADE80),
                      value: 'start',
                      groupValue: chosenMode,
                      title: const Text(
                        'Clip Start (Snap Directly Under Each Other)',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Aligns all selected video & audio tracks to exact same start time',
                        style: TextStyle(fontSize: 11.0, color: Colors.white54),
                      ),
                      onChanged: (v) =>
                          setDialogState(() => chosenMode = v ?? 'start'),
                    ),
                    RadioListTile<String>(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      contentPadding: EdgeInsets.zero,
                      activeColor: const Color(0xFFA855F7),
                      value: 'end',
                      groupValue: chosenMode,
                      title: const Text(
                        'Clip End (Align Endings Together)',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                      onChanged: (v) =>
                          setDialogState(() => chosenMode = v ?? 'end'),
                    ),
                    if (chosenMode == 'audio' && targetClips.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      StudioCompactToggle(
                        label: 'Mute V1 Camera Audio after Sync',
                        subtitle:
                            'Keeps only your clean external synced audio audible',
                        value: muteScratchV1,
                        activeColor: const Color(0xFF22D3EE),
                        boxed: true,
                        onChanged: (v) =>
                            setDialogState(() => muteScratchV1 = v),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, null),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  onPressed: () => Navigator.pop(
                    ctx,
                    (
                      mode: chosenMode,
                      refId: refClipId,
                      muteV1: muteScratchV1,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF06B6D4),
                    foregroundColor: Colors.black,
                  ),
                  icon: const Icon(Icons.sync_rounded, size: 15),
                  label: const Text('Synchronize'),
                ),
              ],
            );
          },
        ),
      );
      if (picked == null) return;
      chosenMode = picked.mode;
      refClipId = picked.refId;
      muteScratchV1 = picked.muteV1;
    }

    // -------------------------------------------------------------------------
    // MODE 1: Instant Clip Start Alignment (Stack Video & Audio Under Each Other)
    // -------------------------------------------------------------------------
    if (chosenMode == 'start') {
      final VideoClipItem? anchorClip = targetClips.isNotEmpty
          ? targetClips.firstWhere(
              (c) => c.id == refClipId,
              orElse: () => targetClips.first,
            )
          : null;
      final double anchorStart = anchorClip != null
          ? anchorClip.startSec
          : targetLayers.first.startSec;

      _pushHistory();
      setState(() {
        for (final c in targetClips) {
          c.startSec = anchorStart;
        }
        for (final l in targetLayers) {
          final dur = (l.endSec - l.startSec).clamp(0.4, 99999.0).toDouble();
          if (l.type == 'nest') {
            l.shiftTiming(anchorStart - l.startSec);
          } else {
            l.startSec = anchorStart;
            l.endSec = anchorStart + dur;
          }
        }
        _statusMessage =
            'Aligned $totalItems item(s) to exact start ${anchorStart.toStringAsFixed(2)}s (Ctrl+Z Undo)';
        _showStatusCard = true;
      });
      return;
    }

    // -------------------------------------------------------------------------
    // MODE 2: Instant Clip End Alignment
    // -------------------------------------------------------------------------
    if (chosenMode == 'end') {
      final VideoClipItem? anchorClip = targetClips.isNotEmpty
          ? targetClips.firstWhere(
              (c) => c.id == refClipId,
              orElse: () => targetClips.first,
            )
          : null;
      final double anchorEnd = anchorClip != null
          ? anchorClip.endSec
          : targetLayers.first.endSec;

      _pushHistory();
      double minStart = 0.0;
      setState(() {
        for (final c in targetClips) {
          final nextStart = anchorEnd - c.durationSec;
          if (nextStart < minStart) minStart = nextStart;
          c.startSec = nextStart;
        }
        for (final l in targetLayers) {
          final dur = (l.endSec - l.startSec).clamp(0.4, 99999.0).toDouble();
          final nextStart = anchorEnd - dur;
          if (nextStart < minStart) minStart = nextStart;
          if (l.type == 'nest') {
            l.shiftTiming(nextStart - l.startSec);
          } else {
            l.startSec = nextStart;
            l.endSec = anchorEnd;
          }
        }
        if (minStart < 0.0) {
          final shiftRight = -minStart;
          for (final c in targetClips) {
            c.startSec += shiftRight;
          }
          for (final l in targetLayers) {
            if (l.type == 'nest') {
              l.shiftTiming(shiftRight);
            } else {
              l.startSec += shiftRight;
              l.endSec += shiftRight;
            }
          }
        }
        _statusMessage =
            'Aligned $totalItems item(s) to exact end (Ctrl+Z Undo)';
        _showStatusCard = true;
      });
      return;
    }

    // -------------------------------------------------------------------------
    // MODE 3: Audio Waveform Auto-Synchronization (FFmpeg Cross-Correlation!)
    // -------------------------------------------------------------------------
    final audioLayersToSync = targetLayers
        .where((l) =>
            (l.type == 'audio' || l.type == 'video') &&
            File(l.content).existsSync())
        .toList();

    final VideoClipItem? refClip = targetClips.isNotEmpty
        ? targetClips.firstWhere(
            (c) => c.id == refClipId && !_isImageClip(c),
            orElse: () => targetClips.first,
          )
        : null;

    if (refClip == null || _isImageClip(refClip) || audioLayersToSync.isEmpty) {
      // Fallback: if no audio-bearing video clip + external audio pair, align starts cleanly!
      await _handleTimelineSynchronize(
        selectedClipIds,
        selectedLayerIds,
        mode: 'start',
      );
      return;
    }

    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.08;
      _statusMessage =
          'Analyzing audio waveforms to sync ${audioLayersToSync.length} track(s) with "${refClip.name}"...';
    });
    _syncSpinner();

    try {
      final plannedStarts = <TimelineLayer, double>{};
      final confidences = <double>[];
      bool missingRefAudio = false;

      for (int i = 0; i < audioLayersToSync.length; i++) {
        final aud = audioLayersToSync[i];
        final res = await FFmpegService.findAudioSyncOffsetSec(
          refClip.path,
          aud.content,
          onProgress: (pVal) {
            if (mounted) {
              setState(() {
                _progress = ((i + pVal) / audioLayersToSync.length)
                    .clamp(0.05, 0.98)
                    .toDouble();
              });
            }
          },
        );

        if (!res.hasReferenceAudio) {
          missingRefAudio = true;
          break;
        }
        if (!res.hasTargetAudio) continue;

        final targetStart =
            refClip.startSec - refClip.trimStartSec + res.offsetSec;
        plannedStarts[aud] = targetStart;
        confidences.add(res.confidence);
      }

      if (!mounted) return;

      if (missingRefAudio || plannedStarts.isEmpty) {
        // Video has no scratch audio -> snap starts directly underneath each other cleanly!
        _pushHistory();
        setState(() {
          for (final aud in audioLayersToSync) {
            final dur = (aud.endSec - aud.startSec).clamp(0.4, 99999.0).toDouble();
            aud.startSec = refClip.startSec;
            aud.endSec = refClip.startSec + dur;
          }
          _statusMessage =
              'Reference video has no scratch audio — snapped ${audioLayersToSync.length} audio track(s) to exact start of "${refClip.name}" (Ctrl+Z Undo)';
          _showStatusCard = true;
        });
        return;
      }

      // If external audio started BEFORE the video (negative start), shift BOTH forward so nothing clips < 0s!
      double minPlanned = refClip.startSec;
      for (final st in plannedStarts.values) {
        if (st < minPlanned) minPlanned = st;
      }
      final globalShift = minPlanned < 0.0 ? -minPlanned : 0.0;

      _pushHistory();
      setState(() {
        if (globalShift > 0.001) {
          refClip.startSec += globalShift;
        }
        for (final entry in plannedStarts.entries) {
          final aud = entry.key;
          final dur = (aud.endSec - aud.startSec).clamp(0.4, 99999.0).toDouble();
          final newStart = (entry.value + globalShift).clamp(0.0, 99999.0).toDouble();
          aud.startSec = newStart;
          aud.endSec = newStart + dur;
        }
        if (muteScratchV1 && refClip.hasAudio) {
          refClip.isAudioMuted = true;
          if (_activePreviewClip?.id == refClip.id) {
            _player.setVolume(0.0);
          }
        }
        final avgConf = confidences.isEmpty
            ? 0
            : ((confidences.reduce((a, b) => a + b) / confidences.length) * 100)
                .round();
        final firstAud = plannedStarts.keys.first;
        _statusMessage =
            'Synced "${firstAud.name}" with "${refClip.name}" @ ${firstAud.startSec.toStringAsFixed(2)}s ($avgConf% waveform match • Ctrl+Z Undo)';
        _showStatusCard = true;
      });
    } catch (e) {
      if (mounted) _setStatus('Synchronize Error: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  /// Premiere Pro Alt+Drag Duplicate: leaves an exact stationary copy behind while user drags the clip!
  void _altDuplicateClip(VideoClipItem clip) {
    _pushHistory();
    final cloneId = 'altc_${DateTime.now().microsecondsSinceEpoch}';
    final stationaryCopy = clip.copy(newId: cloneId, newStartSec: clip.startSec);
    _copyEffectsTo(clip.id, cloneId);
    setState(() {
      _clips.add(stationaryCopy);
      _selectedClipId = clip.id;
      _statusMessage = 'Alt+Drag Duplicated "${clip.name}"';
    });
  }

  /// Premiere Pro Alt+Drag Duplicate for V2+/A1+ Layers: leaves a stationary copy behind on same trackLane!
  void _altDuplicateLayer(TimelineLayer layer) {
    _pushHistory();
    final cloneId = 'altl_${DateTime.now().microsecondsSinceEpoch}';
    final stationaryCopy =
        _cloneLayerObject(layer, newId: cloneId, newStartSec: layer.startSec);
    _copyEffectsTo(layer.id, cloneId);
    setState(() {
      _layers.add(stationaryCopy);
      _layerStyles[cloneId] = (_layerStyles[layer.id] ?? LayerStyle()).copy();
      final fam = _layerFontFamilies[layer.id];
      if (fam != null) _layerFontFamilies[cloneId] = fam;
      _selectedLayerId = layer.id;
      _statusMessage = 'Alt+Drag Duplicated "${layer.name}"';
    });
  }

  void _changeClipSpeed(VideoClipItem clip, double speed) {
    _pushHistory();
    setState(() {
      clip.speed = speed;
      _statusMessage = 'Set clip speed to ${speed.toStringAsFixed(1)}x';
    });
    if (_activePreviewClip?.id == clip.id) {
      _player.setRate(speed);
    }
  }

  void _toggleClipMute(VideoClipItem clip) {
    _pushHistory();
    setState(() {
      clip.isAudioMuted = !clip.isAudioMuted;
      _statusMessage = clip.isAudioMuted
          ? 'Muted audio (A1) for ${clip.name}'
          : 'Unmuted audio (A1) for ${clip.name}';
    });
    if (_activePreviewClip?.id == clip.id) {
      _player.setVolume(
          (!clip.hasAudio || clip.isAudioMuted) ? 0.0 : _volume * clip.volume);
    }
  }

  void _toggleMute() {
    setState(() {
      if (_volume > 0) {
        _lastVolume = _volume;
        _volume = 0;
      } else {
        _volume = _lastVolume > 0 ? _lastVolume : 100.0;
      }
    });
    _syncActivePlayerVolume();
  }

  String _formatDuration(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final mins = two(d.inMinutes.remainder(60));
    final secs = two(d.inSeconds.remainder(60));
    return d.inHours > 0 ? '${two(d.inHours)}:$mins:$secs' : '$mins:$secs';
  }

  String _formatFfmpegDuration(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes.remainder(60))}:${two(d.inSeconds.remainder(60))}';
  }

  /// Applies Premiere/CapCut-style easing curve (linear, ease_in, ease_out, ease_in_out)
  double _applyEasing(double p, String easing, {KeyframePoint? keyframe}) =>
      KeyframeEasing.evaluate(
        p,
        type: keyframe == null || keyframe.easingType == 'inherit'
            ? easing
            : keyframe.easingType,
        x1: keyframe?.bezierX1 ?? 0.25,
        y1: keyframe?.bezierY1 ?? 0.1,
        x2: keyframe?.bezierX2 ?? 0.25,
        y2: keyframe?.bezierY2 ?? 1.0,
      );

  /// Interpolates Keyframes smoothly between two points using the selected Easing Curve
  KeyframePoint? _evalKeyframes(AdvancedEffectsData fx, double t) {
    if (fx.keyframes.isEmpty) return null;
    if (fx.keyframes.length == 1 || t <= fx.keyframes.first.timeSec) {
      return fx.keyframes.first;
    }
    if (t >= fx.keyframes.last.timeSec) {
      return fx.keyframes.last;
    }
    for (int i = 0; i < fx.keyframes.length - 1; i++) {
      final a = fx.keyframes[i];
      final b = fx.keyframes[i + 1];
      if (t >= a.timeSec && t <= b.timeSec) {
        final span = (b.timeSec - a.timeSec).clamp(0.001, 99999.0);
        final rawP = ((t - a.timeSec) / span).clamp(0.0, 1.0);
        final e = _applyEasing(rawP, fx.easing, keyframe: a);
        double lerp(double v1, double v2) => v1 + (v2 - v1) * e;
        return KeyframePoint(
          timeSec: t,
          scale: lerp(a.scale, b.scale),
          rotation: lerp(a.rotation, b.rotation),
          xPos: lerp(a.xPos, b.xPos),
          yPos: lerp(a.yPos, b.yPos),
          opacity: lerp(a.opacity, b.opacity),
          blur: lerp(a.blur, b.blur),
          maskSize: lerp(a.maskSize, b.maskSize),
          maskX: lerp(a.maskX, b.maskX),
          maskY: lerp(a.maskY, b.maskY),
          maskRadius: lerp(a.maskRadius, b.maskRadius),
        );
      }
    }
    return fx.keyframes.last;
  }

  /// Applies Live Blur, Animated Mask & Blending Mode to Preview Widget
  Widget _applyLiveEffects({
    required Widget child,
    required AdvancedEffectsData? fx,
    required double blurSigma,
    required double maskSize,
    double maskX = 0.5,
    double maskY = 0.5,
    double maskRadius = 0.20,
  }) {
    Widget result = child;

    // 0. Live Non-Destructive Crop (Left / Right / Top / Bottom + optional Zoom to Fill)
    if (fx != null && fx.hasCrop) {
      final l = fx.cropLeft.clamp(0.0, 0.85);
      final r = fx.cropRight.clamp(0.0, (0.90 - l).clamp(0.0, 0.85));
      final t = fx.cropTop.clamp(0.0, 0.85);
      final b = fx.cropBottom.clamp(0.0, (0.90 - t).clamp(0.0, 0.85));
      result = ClipRect(
        clipper: _StudioCropClipper(left: l, right: r, top: t, bottom: b),
        child: result,
      );
      if (fx.cropZoomFill) {
        final wFrac = (1.0 - l - r).clamp(0.10, 1.0);
        final hFrac = (1.0 - t - b).clamp(0.10, 1.0);
        final zoom = (1.0 / math.max(wFrac, hFrac)).clamp(1.0, 8.0);
        final shiftX = (r - l) * 0.5;
        final shiftY = (b - t) * 0.5;
        result = Transform.scale(
          scale: zoom,
          child: FractionalTranslation(
            translation: Offset(shiftX, shiftY),
            child: result,
          ),
        );
      }
    }

    // 1. Live Blur (Gaussian / Box / Motion)
    if (blurSigma > 0.1) {
      final isMotion = fx?.blurType == 'motion';
      result = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(
          sigmaX: blurSigma,
          sigmaY: isMotion ? (blurSigma * 0.15) : blurSigma,
          tileMode: TileMode.decal,
        ),
        child: result,
      );
    }

    // 2. Live Mask (Rectangle / Rounded Rect / Circle / Split H / Split V + Position X/Y + Corner Radius + Invert)
    if (fx != null && fx.maskType != 'none') {
      result = ClipPath(
        clipper: _StudioMaskClipper(
          maskType: fx.maskType,
          maskSize: maskSize,
          maskX: maskX,
          maskY: maskY,
          maskRadius: maskRadius,
          invert: fx.maskInvert,
        ),
        child: result,
      );
    }

    // 3. Live Blending Mode
    if (fx != null && fx.blendMode != 'normal') {
      const modeMap = {
        'multiply': BlendMode.multiply,
        'screen': BlendMode.screen,
        'overlay': BlendMode.overlay,
        'darken': BlendMode.darken,
        'lighten': BlendMode.lighten,
        'addition': BlendMode.plus,
        'difference': BlendMode.difference,
      };
      final mode = modeMap[fx.blendMode];
      if (mode != null) {
        result = ColorFiltered(
          colorFilter: ColorFilter.mode(Colors.white.withAlpha(235), mode),
          child: result,
        );
      }
    }

    return result;
  }

  List<double> _multiplyColorMatrices(List<double> a, List<double> b) {
    final out = List<double>.filled(20, 0.0);
    for (int row = 0; row < 4; row++) {
      for (int col = 0; col < 4; col++) {
        out[row * 5 + col] = a[row * 5 + 0] * b[0 * 5 + col] +
            a[row * 5 + 1] * b[1 * 5 + col] +
            a[row * 5 + 2] * b[2 * 5 + col] +
            a[row * 5 + 3] * b[3 * 5 + col];
      }
      out[row * 5 + 4] = a[row * 5 + 0] * b[4] +
          a[row * 5 + 1] * b[9] +
          a[row * 5 + 2] * b[14] +
          a[row * 5 + 3] * b[19] +
          a[row * 5 + 4];
    }
    return out;
  }

  List<double> _adjustmentLayerColorMatrix(TimelineLayer layer) {
    final intensity = layer.adjustmentOpacity.clamp(0.0, 1.0).toDouble();
    final saturation =
        1.0 + (layer.adjustmentSaturation.clamp(0.0, 2.0).toDouble() - 1.0) * intensity;
    final contrast =
        1.0 + (layer.adjustmentContrast.clamp(0.0, 2.0).toDouble() - 1.0) * intensity;
    final brightness =
        layer.adjustmentBrightness.clamp(-1.0, 1.0).toDouble() *
            intensity *
            255.0;
    final sr = (1.0 - saturation) * 0.2126;
    final sg = (1.0 - saturation) * 0.7152;
    final sb = (1.0 - saturation) * 0.0722;
    final offset = 128.0 * (1.0 - contrast) + brightness;
    return [
      (sr + saturation) * contrast, sg * contrast, sb * contrast, 0, offset,
      sr * contrast, (sg + saturation) * contrast, sb * contrast, 0, offset,
      sr * contrast, sg * contrast, (sb + saturation) * contrast, 0, offset,
      0, 0, 0, 1, 0,
    ];
  }

  List<double> _withActiveAdjustmentLayers(
    List<double> input, {
    TimelineLayer? targetLayer,
  }) {
    var result = List<double>.from(input);
    final active = TimelineLayer.flattenVisible(_layers)
        .where((layer) =>
            layer.type == 'adjustment' &&
            _currentSec >= layer.startSec &&
            _currentSec <= layer.endSec &&
            (targetLayer == null || layer.trackLane > targetLayer.trackLane))
        .toList()
      ..sort((a, b) => a.trackLane.compareTo(b.trackLane));
    for (final layer in active) {
      result = _multiplyColorMatrices(
        _adjustmentLayerColorMatrix(layer),
        result,
      );
    }
    return result;
  }

  List<double> _buildColorMatrix() {
    const identity = <double>[
      1, 0, 0, 0, 0,
      0, 1, 0, 0, 0,
      0, 0, 1, 0, 0,
      0, 0, 0, 1, 0,
    ];
    if (_colorBeforeAfter) return identity;

    final s = _saturation, c = _contrast, b = _brightness * 255.0;
    final sr = (1.0 - s) * 0.2126,
        sg = (1.0 - s) * 0.7152,
        sb = (1.0 - s) * 0.0722;
    final t = 128.0 * (1.0 - c) + b;
    final wShift = _colorWarmth * 28.0;
    final baseMat = <double>[
      (sr + s) * c, sg * c, sb * c, 0, t + wShift,
      sr * c, (sg + s) * c, sb * c, 0, t + (wShift * 0.15),
      sr * c, sg * c, (sb + s) * c, 0, t - wShift,
      0, 0, 0, 1, 0,
    ];

    List<double> resultMat = baseMat;
    final lutMat = _activeLutPreviewMatrix;
    if (lutMat != null && lutMat.length == 20) {
      final alpha = _lutIntensity.clamp(0.0, 1.0);
      final blendedLut = List<double>.generate(
        20,
        (i) => identity[i] * (1.0 - alpha) + lutMat[i] * alpha,
      );
      resultMat = _multiplyColorMatrices(blendedLut, resultMat);
    }

    final vfxPreset = VideoEffectLibrary.byId(_activeVideoEffect);
    if (vfxPreset != null && _videoEffectIntensity > 0.01) {
      final vfxMat = VideoEffectLibrary.buildPreviewMatrix(
        vfxPreset,
        _videoEffectIntensity,
      );
      resultMat = _multiplyColorMatrices(vfxMat, resultMat);
    }
    return _withActiveAdjustmentLayers(resultMat);
  }


  /// Extracts & caches a fast still frame from a video clip's start or end seam
  /// so even Video-to-Video transitions play smoothly in real-time Live Preview!
  void _ensureVideoSeamFrame(VideoClipItem clip, {required bool isEndFrame}) {
    if (_isImageClip(clip) || !File(clip.path).existsSync()) return;
    final sampleSec = isEndFrame
        ? (clip.trimStartSec + clip.durationSec - 0.08)
            .clamp(0.0, math.max<double>(0.0, clip.sourceDurationSec - 0.05))
            .toDouble()
        : clip.trimStartSec.clamp(0.0, math.max<double>(0.0, clip.sourceDurationSec - 0.05)).toDouble();
    final key = '${clip.id}_${isEndFrame ? "end" : "start"}_${sampleSec.toStringAsFixed(2)}';
    if (_transitionSeamFrameCache.containsKey(key) ||
        _transitionSeamFrameLoading.contains(key)) {
      return;
    }
    _transitionSeamFrameLoading.add(key);
    () async {
      try {
        final cacheDir = Directory(
          p.join(Directory.systemTemp.path, 'ff_studio_tr_frames'),
        );
        if (!cacheDir.existsSync()) cacheDir.createSync(recursive: true);
        final outFile = p.join(
          cacheDir.path,
          'tr_${key.hashCode.abs()}.jpg',
        );
        final res = await Process.run(FFmpegService.ffmpegPath, [
          '-y',
          '-ss',
          sampleSec.toStringAsFixed(3),
          '-i',
          clip.path,
          '-frames:v',
          '1',
          '-vf',
          'scale=720:-2:flags=bilinear',
          '-q:v',
          '4',
          outFile,
        ]).timeout(const Duration(seconds: 6));
        if (res.exitCode == 0 && File(outFile).existsSync()) {
          _transitionSeamFrameCache[key] = outFile;
          if (mounted) setState(() {});
        }
      } catch (_) {
      } finally {
        _transitionSeamFrameLoading.remove(key);
      }
    }();
  }

  /// Detects if playhead [t] is currently inside an assigned Cut Transition zone between two V1 clips!
  ({
    int cutIdx,
    VideoClipItem clipA,
    VideoClipItem clipB,
    String trId,
    double progress,
  })? _activeTransitionAtTime(double t) {
    if (_clips.length < 2 || _cutTransitionsByClipId.isEmpty) return null;
    final sorted = List<VideoClipItem>.from(_clips)
      ..sort((a, b) => a.startSec.compareTo(b.startSec));

    for (int i = 0; i < sorted.length - 1; i++) {
      final clipA = sorted[i];
      final clipB = sorted[i + 1];
      final trId = _cutTransitionsByClipId[clipA.id];
      if (trId == null || trId.isEmpty || trId == 'none') continue;
      final gapSec = clipB.startSec - clipA.endSec;
      if (gapSec > 2.5 || gapSec < -0.5) continue;

      final seamSec = (gapSec >= -0.2 && gapSec <= 2.5)
          ? ((clipA.endSec + clipB.startSec) / 2.0)
          : clipA.endSec;
      final rawDur = _cutDurationsByClipId[clipA.id] ?? _transitionDuration;
      final maxAllowed =
          math.min(clipA.durationSec, clipB.durationSec) * 0.90;
      final dur = rawDur.clamp(0.15, maxAllowed.clamp(0.15, 4.0)).toDouble();
      final start = seamSec - (dur / 2.0);
      final end = seamSec + (dur / 2.0);

      if (t >= start && t <= end) {
        final pVal = ((t - start) / dur).clamp(0.0, 1.0).toDouble();
        return (
          cutIdx: i,
          clipA: clipA,
          clipB: clipB,
          trId: trId,
          progress: pVal,
        );
      }
    }
    return null;
  }

  /// Builds a single V1 media widget (Image or active Video / cached seam still) for live transition compositing
  Widget _buildTransitionMediaSide(
    VideoClipItem clip,
    BoxFit fitMode, {
    required bool isEndFrame,
  }) {
    if (!File(clip.path).existsSync()) {
      return const ColoredBox(color: Colors.black);
    }
    if (_isImageClip(clip)) {
      return SizedBox.expand(
        child: Image.file(
          File(clip.path),
          fit: fitMode,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
        ),
      );
    }
    if (_playingClipId == clip.id && _previewPath == clip.path) {
      return SizedBox.expand(
        child: Video(
          controller: _videoController,
          fit: fitMode,
          controls: (state) => const SizedBox.shrink(),
        ),
      );
    }
    final sampleSec = isEndFrame
        ? (clip.trimStartSec + clip.durationSec - 0.08)
            .clamp(0.0, math.max<double>(0.0, clip.sourceDurationSec - 0.05))
            .toDouble()
        : clip.trimStartSec
            .clamp(0.0, math.max<double>(0.0, clip.sourceDurationSec - 0.05))
            .toDouble();
    final key =
        '${clip.id}_${isEndFrame ? "end" : "start"}_${sampleSec.toStringAsFixed(2)}';
    final cachedPath = _transitionSeamFrameCache[key];
    if (cachedPath != null && File(cachedPath).existsSync()) {
      return SizedBox.expand(
        child: Image.file(
          File(cachedPath),
          fit: fitMode,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
        ),
      );
    }
    _ensureVideoSeamFrame(clip, isEndFrame: isEndFrame);
    return const ColoredBox(color: Colors.black);
  }

  /// Renders REAL-TIME 60 FPS GPU Live Transition Preview for ALL 44 FFmpeg xfade transition types!
  VideoClipItem? _clipAtTime(double t) {
    for (final c in _clips) {
      if (t >= c.startSec - 0.02 && t < c.endSec - 0.01) {
        return c;
      }
    }
    for (final c in _clips) {
      if (t >= c.startSec - 0.02 && t <= c.endSec + 0.02) {
        return c;
      }
    }
    return null;
  }

  VideoClipItem? _currentPlayingClip() {
    if (_playingClipId != null) {
      for (final c in _clips) {
        if (c.id == _playingClipId) return c;
      }
    }
    final atPlayhead = _clipAtTime(_currentSec);
    if (atPlayhead != null) return atPlayhead;
    if (_previewPath != null) {
      for (final c in _clips) {
        if (c.path == _previewPath) return c;
      }
    }
    return _clips.isNotEmpty ? _clips.first : null;
  }

  VideoClipItem? _nextClipAfter(double afterSec, {String? excludeId}) {
    final sorted = List<VideoClipItem>.from(_clips)
      ..sort((a, b) => a.startSec.compareTo(b.startSec));
    if (excludeId != null) {
      final idx = sorted.indexWhere((c) => c.id == excludeId);
      if (idx != -1 && idx + 1 < sorted.length) {
        return sorted[idx + 1];
      }
    }
    for (final c in sorted) {
      if (excludeId != null && c.id == excludeId) continue;
      if (c.startSec >= afterSec - 0.15) return c;
    }
    return null;
  }

  Future<void> _advancePlaybackAfterClip(VideoClipItem finishedClip) async {
    if (_isSwitchingClip || !mounted || !_isPlaying) return;
    final nextClip = _nextClipAfter(finishedClip.endSec, excludeId: finishedClip.id);
    if (nextClip != null) {
      // Seamless handoff if next clip sits immediately after finishedClip (or overlaps slightly at a transition!)
      if (nextClip.startSec <= finishedClip.endSec + 0.25) {
        _ignorePlayerPauseUntil =
            DateTime.now().add(const Duration(milliseconds: 1100));
        final nextDur =
            Duration(milliseconds: (nextClip.startSec * 1000).round());
        _playheadPosNotifier.value = nextDur;
        setState(() {
          _currentPos = nextDur;
          _isPlaying = true;
        });
        await _loadPreview(
          nextClip.path,
          autoPlay: true,
          clipId: nextClip.id,
          seekLocalSec: nextClip.trimStartSec,
        );
        return;
      }
      // Gap between clips -> pause video and let virtual timer cross the gap into nextClip
      _ignorePlayerPauseUntil =
          DateTime.now().add(const Duration(milliseconds: 600));
      await _player.pause();
      final gapDur =
          Duration(milliseconds: (finishedClip.endSec * 1000).round());
      _playheadPosNotifier.value = gapDur;
      setState(() {
        _currentPos = gapDur;
      });
      _startVirtualPlayback();
      return;
    }

    // No more clips on V1 -> if captions/layers extend further, finish with virtual timer
    final endSec = _playableTimelineEndSec;
    if (endSec > finishedClip.endSec + 0.25) {
      _ignorePlayerPauseUntil =
          DateTime.now().add(const Duration(milliseconds: 600));
      await _player.pause();
      _startVirtualPlayback();
      return;
    }

    _stopVirtualPlayback();
    _pauseAllAudioLayerPlayers();
    _ignorePlayerPauseUntil = DateTime.fromMillisecondsSinceEpoch(0);
    await _player.pause();
    if (mounted) {
      final endDur =
          Duration(milliseconds: (finishedClip.endSec * 1000).round());
      _playheadPosNotifier.value = endDur;
      setState(() {
        _currentPos = endDur;
        _isPlaying = false;
      });
    }
  }

  Future<void> _loadPreview(
    String path, {
    bool autoPlay = false,
    String? clipId,
    double seekLocalSec = 0.0,
  }) async {
    if (!File(path).existsSync()) {
      _setStatus('Media file missing on disk: ${p.basename(path)}');
      return;
    }
    final wasEmpty = _previewPath == null;
    final myGen = ++_clipSwitchGen;
    _isSwitchingClip = true;
    _seekLockUntil = DateTime.now().add(
      Duration(milliseconds: seekLocalSec > 0.05 ? 380 : 180),
    );
    if (autoPlay) {
      _ignorePlayerPauseUntil =
          DateTime.now().add(const Duration(milliseconds: 1100));
    }
    setState(() {
      _previewPath = path;
      if (clipId != null) {
        _playingClipId = clipId;
      } else {
        for (final c in _clips) {
          if (c.path == path) {
            _playingClipId = c.id;
            break;
          }
        }
      }
      if (autoPlay) _isPlaying = true;
    });

    AiToolsService.probeFps(path).then((fps) {
      if (mounted && _previewPath == path) {
        setState(() => _currentVideoFps = fps);
      }
    });

    _probeVideoDimensions(path).then((dim) {
      if (mounted && _previewPath == path) {
        setState(() {
          _videoAspectRatio = dim.ratio;
          _videoResolutionBadge = dim.badge;
        });
      }
    });

    if (_isImagePath(path)) {
      try {
        await _player.pause();
        if (autoPlay && mounted && _clipSwitchGen == myGen) {
          _startVirtualPlayback();
        }
      } finally {
        if (_clipSwitchGen == myGen) _isSwitchingClip = false;
      }
      return;
    }

    try {
      await WidgetsBinding.instance.endOfFrame;
      if (wasEmpty) {
        await Future.delayed(const Duration(milliseconds: 120));
      }
      if (!mounted || _clipSwitchGen != myGen) return;

      await _player.open(Media(path), play: autoPlay);
      if (!mounted || _clipSwitchGen != myGen) return;

      final activeClip = _currentPlayingClip();
      final effVol = (activeClip != null &&
              (!activeClip.hasAudio || activeClip.isAudioMuted))
          ? 0.0
          : (_volume * (activeClip?.volume ?? 1.0)).clamp(0.0, 100.0).toDouble();
      await _player.setVolume(effVol);
      await _player.setRate(activeClip?.speed ?? 1.0);
      if (seekLocalSec > 0.05) {
        await Future.delayed(const Duration(milliseconds: 55));
        if (!mounted || _clipSwitchGen != myGen) return;
        await _player.seek(Duration(milliseconds: (seekLocalSec * 1000).round()));
      }
      if (autoPlay && mounted && _clipSwitchGen == myGen) {
        // Explicit play() ensures mpv on Windows always unpauses after a prior clip's EOF
        await _player.play();
        setState(() => _isPlaying = true);
        _syncAudioLayerPlayers(_currentSec, forceSeek: true);
        // Safety kick if Windows mpv decoder buffered briefly and stayed paused
        Future.delayed(const Duration(milliseconds: 200), () {
          if (!mounted || _clipSwitchGen != myGen || !_isPlaying) return;
          if (!_player.state.playing &&
              !_player.state.completed &&
              (_virtualPlayTimer == null || !_virtualPlayTimer!.isActive)) {
            _player.play();
          }
        });
      }
    } finally {
      if (_clipSwitchGen == myGen) _isSwitchingClip = false;
    }
  }

  void _stopVirtualPlayback() {
    _virtualPlayTimer?.cancel();
    _virtualPlayTimer = null;
    _virtualPlayWatch?.stop();
    _virtualPlayWatch = null;
  }

  double get _playableTimelineEndSec {
    double maxEnd = (_clips.isEmpty && _previewPath != null)
        ? (_totalDur.inMilliseconds / 1000.0)
        : 0.0;
    for (final c in _clips) {
      if (c.endSec > maxEnd) maxEnd = c.endSec;
    }
    for (final l in _layers) {
      if (l.type != 'empty_video' &&
          l.type != 'empty_audio' &&
          l.endSec > maxEnd) {
        maxEnd = l.endSec;
      }
    }
    for (final cap in _captions) {
      if (cap.endSec > maxEnd) maxEnd = cap.endSec;
    }
    for (final tr in _extraCaptionTracks) {
      for (final cap in tr.captions) {
        if (cap.endSec > maxEnd) maxEnd = cap.endSec;
      }
    }
    return maxEnd > 0.1 ? maxEnd : 5.0;
  }

  void _startVirtualPlayback() {
    _stopVirtualPlayback();
    final endSec = _playableTimelineEndSec;
    if (_currentSec >= endSec - 0.05) {
      _currentPos = Duration.zero;
      _playheadPosNotifier.value = Duration.zero;
    }
    _virtualPlayStartSec = _currentSec;
    final watch = Stopwatch()..start();
    _virtualPlayWatch = watch;
    setState(() => _isPlaying = true);
    _syncAudioLayerPlayers(_currentSec, forceSeek: true);

    _virtualPlayTimer =
        Timer.periodic(const Duration(milliseconds: 16), (timer) {
      if (!mounted || !_isPlaying) {
        timer.cancel();
        watch.stop();
        return;
      }
      final nextSec = _virtualPlayStartSec + (watch.elapsedMilliseconds / 1000.0);
      final nextMs = (nextSec * 1000).round();
      final maxMs = (endSec * 1000).round();

      // Hand off to real video player when entering a V1 VIDEO clip; keep virtual timer for V1 IMAGE / Black Video clips!
      if (_clips.isNotEmpty && !_isSwitchingClip) {
        final enteredClip = _clipAtTime(nextSec);
        if (enteredClip != null) {
          if (_isImageClip(enteredClip) || _isBlackVideoClip(enteredClip)) {
            if (_playingClipId != enteredClip.id ||
                _previewPath != enteredClip.path) {
              _playingClipId = enteredClip.id;
              _previewPath = enteredClip.path;
            }
          } else {
            final sp = enteredClip.speed > 0.05 ? enteredClip.speed : 1.0;
            final neededSrcDur = enteredClip.durationSec * sp;
            if (enteredClip.sourceDurationSec >= neededSrcDur - 0.15) {
              _stopVirtualPlayback();
              final handoffDur = Duration(milliseconds: nextMs);
              _currentPos = handoffDur;
              _playheadPosNotifier.value = handoffDur;
              final localSec =
                  (((nextSec - enteredClip.startSec) * sp) +
                          enteredClip.trimStartSec)
                      .clamp(
                          0.0,
                          math.max<double>(
                              0.0, enteredClip.sourceDurationSec - 0.05))
                      .toDouble();
              _loadPreview(
                enteredClip.path,
                autoPlay: true,
                clipId: enteredClip.id,
                seekLocalSec: localSec,
              );
              return;
            }
          }
        }
      }

      if (nextMs >= maxMs) {
        _stopVirtualPlayback();
        _pauseAllAudioLayerPlayers();
        _player.pause();
        final endDur = Duration(milliseconds: maxMs);
        _currentPos = endDur;
        _playheadPosNotifier.value = endDur;
        if (mounted) {
          setState(() => _isPlaying = false);
        }
      } else {
        // Zero full-screen rebuild: ValueListenableBuilder in Preview + Timeline updates at 60 FPS!
        final stepDur = Duration(milliseconds: nextMs);
        _currentPos = stepDur;
        _playheadPosNotifier.value = stepDur;
        _syncAudioLayerPlayers(nextSec);
      }
    });
  }

  Future<void> _togglePlayPause() async {
    if (_isPlaying) {
      _stopVirtualPlayback();
      _pauseAllAudioLayerPlayers();
      _ignorePlayerPauseUntil = DateTime.fromMillisecondsSinceEpoch(0);
      _seekLockUntil = DateTime.now().add(const Duration(milliseconds: 250));
      setState(() => _isPlaying = false);
      for (final entry in _v2VideoPlayers.values) {
        entry.player.pause();
      }
      await _player.pause();
      return;
    }

    // Pre-warm transition seam frames in background so cuts/transitions play smoothly without flashing black!
    if (_clips.length >= 2 && _cutTransitionsByClipId.isNotEmpty) {
      final sortedWarm = List<VideoClipItem>.from(_clips)
        ..sort((a, b) => a.startSec.compareTo(b.startSec));
      for (int i = 0; i < sortedWarm.length - 1; i++) {
        final tr = _cutTransitionsByClipId[sortedWarm[i].id];
        if (tr != null && tr.isNotEmpty && tr != 'none') {
          _ensureVideoSeamFrame(sortedWarm[i], isEndFrame: true);
          _ensureVideoSeamFrame(sortedWarm[i + 1], isEndFrame: false);
        }
      }
    }

    // 1. Multi-Clip V1 Timeline Playback (Handles 1, 2, or N sequential clips + gaps!)
    if (_clips.isNotEmpty) {
      final endSec = _playableTimelineEndSec;
      double playAtSec = _currentSec;
      if (playAtSec >= endSec - 0.08) {
        playAtSec = 0.0;
        _playheadPosNotifier.value = Duration.zero;
        setState(() => _currentPos = Duration.zero);
      }

      final clip = _clipAtTime(playAtSec);
      if (clip != null) {
        if (_isImageClip(clip)) {
          await _player.pause();
          setState(() {
            _playingClipId = clip.id;
            _previewPath = clip.path;
          });
          _startVirtualPlayback();
          return;
        }
        final sp = clip.speed > 0.05 ? clip.speed : 1.0;
        final isStretchedBlack =
            (clip.durationSec * sp) > clip.sourceDurationSec + 0.35;
        final rawLocal = ((playAtSec - clip.startSec) * sp) + clip.trimStartSec;
        final localSec = (isStretchedBlack && clip.sourceDurationSec > 0.2
            ? (rawLocal % clip.sourceDurationSec)
            : rawLocal.clamp(0.0, math.max<double>(0.0, clip.sourceDurationSec - 0.05)))
            .toDouble();

        final needsSwitch = _previewPath != clip.path ||
            _playingClipId != clip.id ||
            _player.state.playlist.medias.isEmpty;

        if (isStretchedBlack) {
          _startVirtualPlayback();
        }
        if (needsSwitch) {
          await _loadPreview(
            clip.path,
            autoPlay: true,
            clipId: clip.id,
            seekLocalSec: localSec,
          );
        } else {
          _ignorePlayerPauseUntil =
              DateTime.now().add(const Duration(milliseconds: 500));
          _seekLockUntil = DateTime.now().add(const Duration(milliseconds: 250));
          await _player.seek(Duration(milliseconds: (localSec * 1000).round()));
          final effVol = (!clip.hasAudio || clip.isAudioMuted)
              ? 0.0
              : (_volume * clip.volume).clamp(0.0, 100.0).toDouble();
          await _player.setVolume(effVol);
          await _player.setRate(clip.speed);
          setState(() => _isPlaying = true);
          _syncAudioLayerPlayers(playAtSec, forceSeek: true);
          await _player.play();
        }
        return;
      }

      // Playhead is in a gap between clips -> run virtual timer until next clip
      _startVirtualPlayback();
      return;
    }

    // 2. Audio-layer / Layer-only Timeline (A1/A2/A3 tracks play at exact timeline timestamps!)
    final hasTimelineAudioLayers = TimelineLayer.flattenVisible(_layers)
        .any((l) => l.type == 'audio' && File(l.content).existsSync());
    if (hasTimelineAudioLayers) {
      await _player.pause();
      _startVirtualPlayback();
      return;
    }

    // 3. Fallback: Single standalone preview file without V1 clips or audio layers
    String? targetPath = _previewPath;
    if (targetPath == null) {
      for (final l in _layers) {
        if (l.type == 'audio' && File(l.content).existsSync()) {
          targetPath = l.content;
          break;
        }
      }
    }
    if (targetPath == null || !File(targetPath).existsSync()) {
      if (_hasTimelineContent) {
        _startVirtualPlayback();
      }
      return;
    }

    final hasLoadedMedia = _player.state.playlist.medias.isNotEmpty;
    if (!hasLoadedMedia) {
      await _loadPreview(targetPath, autoPlay: true);
      return;
    }

    if (_player.state.completed) {
      await _player.seek(Duration.zero);
      setState(() => _currentPos = Duration.zero);
    }
    await _player.play();
  }

  Future<void> _seekToSeconds(double sec) async {
    final playerMaxSec =
        (_totalDur.inMilliseconds / 1000.0).clamp(0.1, 359999.0);
    final clamped = sec.clamp(0.0, 359999.0).toDouble();
    final wasPlaying = _isPlaying;
    _seekLockUntil = DateTime.now().add(const Duration(milliseconds: 350));
    final seekDur = Duration(milliseconds: (clamped * 1000).round());
    _playheadPosNotifier.value = seekDur;
    if (mounted) {
      setState(() {
        _currentPos = seekDur;
      });
    }
    if (wasPlaying) {
      _syncAudioLayerPlayers(clamped, forceSeek: true);
    } else {
      _pauseAllAudioLayerPlayers();
    }

    if (_clips.isNotEmpty) {
      final clip = _clipAtTime(clamped);
      if (clip != null) {
        if (_isImageClip(clip)) {
          await _player.pause();
          if (mounted) {
            setState(() {
              _playingClipId = clip.id;
              _previewPath = clip.path;
            });
          }
          return;
        }
        final sp = clip.speed > 0.05 ? clip.speed : 1.0;
        final rawLocal = ((clamped - clip.startSec) * sp) + clip.trimStartSec;
        final localSec = (((clip.durationSec * sp) > clip.sourceDurationSec + 0.35 &&
                clip.sourceDurationSec > 0.2)
            ? (rawLocal % clip.sourceDurationSec)
            : rawLocal.clamp(0.0, math.max<double>(0.0, clip.sourceDurationSec - 0.05)))
            .toDouble();

        if (_previewPath != clip.path ||
            _playingClipId != clip.id ||
            _player.state.playlist.medias.isEmpty) {
          await _loadPreview(
            clip.path,
            autoPlay: wasPlaying,
            clipId: clip.id,
            seekLocalSec: localSec,
          );
        } else {
          await _player.seek(Duration(milliseconds: (localSec * 1000).round()));
        }
        return;
      } else {
        await _player.pause();
        return;
      }
    }

    if (_previewPath != null && _player.state.playlist.medias.isNotEmpty) {
      final playerTargetSec = clamped <= playerMaxSec
          ? clamped
          : (playerMaxSec > 0.2 ? (clamped % playerMaxSec) : 0.0);
      await _player
          .seek(Duration(milliseconds: (playerTargetSec * 1000).round()));
    }
  }

  Future<void> _stepFrames(int frames) async {
    if (_isPlaying) {
      await _player.pause();
    }
    final fps = _currentVideoFps > 0 ? _currentVideoFps : 30.0;
    final stepSec = frames / fps;
    await _seekToSeconds(_currentSec + stepSec);
  }

  Future<void> _pickVideos() async {
    await _importAnyResource();
  }

  Future<void> _pickOutputFolder() async {
    final dir = await FilePicker.platform
        .getDirectoryPath(dialogTitle: 'Select Output Folder');
    if (dir != null) {
      setState(() {
        _outputFolder = dir;
        FFmpegService.customOutputDir = dir;
        _statusMessage = 'Output folder set to: $dir';
        _showStatusCard = true;
      });
    }
  }

  void _clearOutputFolder() {
    setState(() {
      _outputFolder = null;
      FFmpegService.customOutputDir = null;
      _statusMessage = 'Output folder reset to original video folder.';
    });
  }

  Future<void> _openOutputFolder() async {
    final target = _lastOutputPath ?? _outputFolder;
    if (target == null) return;
    try {
      if (Platform.isWindows) {
        if (FileSystemEntity.isDirectorySync(target)) {
          await Process.run('explorer', [target]);
        } else if (FileSystemEntity.isFileSync(target)) {
          await Process.run('explorer', ['/select,', target]);
        } else {
          await Process.run('explorer', [p.dirname(target)]);
        }
      } else if (Platform.isMacOS) {
        if (FileSystemEntity.isFileSync(target)) {
          await Process.run('open', ['-R', target]);
        } else {
          await Process.run('open', [
            FileSystemEntity.isDirectorySync(target) ? target : p.dirname(target)
          ]);
        }
      } else {
        await Process.run('xdg-open', [
          FileSystemEntity.isDirectorySync(target) ? target : p.dirname(target)
        ]);
      }
    } catch (e) {
      _setStatus('Could not open folder: $e');
    }
  }

  Future<void> _pickSingleFile(FileType type, List<String>? exts,
      void Function(String) onPicked) async {
    final result = await FilePicker.platform.pickFiles(
      type: exts != null ? FileType.custom : type,
      allowedExtensions: exts,
    );
    if (result != null && result.files.single.path != null) {
      onPicked(result.files.single.path!);
    }
  }

  /// Instant 0-Second Non-Destructive Split at current Playhead (`Ctrl+B` or Toolbar Split)!
  Future<void> _runBladeSplit() async {
    if (_isProcessing) return;
    final splitSec = _currentSec;
    if (_selectedLayer != null &&
        _selectedLayer!.type != 'empty_video' &&
        _selectedLayer!.type != 'empty_audio' &&
        splitSec > _selectedLayer!.startSec + 0.15 &&
        splitSec < _selectedLayer!.endSec - 0.15) {
      _handleRazorSplitAt(splitSec, targetLayerId: _selectedLayer!.id);
      return;
    }
    if (_selectedCaption != null &&
        splitSec > _selectedCaption!.startSec + 0.15 &&
        splitSec < _selectedCaption!.endSec - 0.15) {
      _handleRazorSplitAt(splitSec, targetCaptionId: _selectedCaption!.id);
      return;
    }
    VideoClipItem? targetClip;
    if (_selectedClip != null &&
        splitSec > _selectedClip!.startSec + 0.15 &&
        splitSec < _selectedClip!.endSec - 0.15) {
      targetClip = _selectedClip;
    } else {
      for (final c in _clips) {
        if (splitSec > c.startSec + 0.15 && splitSec < c.endSec - 0.15) {
          targetClip = c;
          break;
        }
      }
    }
    if (targetClip != null) {
      _handleRazorSplitAt(splitSec, targetClipId: targetClip.id);
      return;
    }
    for (final l in _layers) {
      if (l.type != 'empty_video' &&
          l.type != 'empty_audio' &&
          splitSec > l.startSec + 0.15 &&
          splitSec < l.endSec - 0.15) {
        _handleRazorSplitAt(splitSec, targetLayerId: l.id);
        return;
      }
    }
    _setStatus(
      'Move Playhead inside a clip (or select Razor Tool [C] and click anywhere on a clip to cut instantly!).',
    );
  }

  /// Premiere Pro-Style Instant 0-Second Non-Destructive Razor Split!
  void _handleRazorSplitAt(
    double splitSec, {
    String? targetClipId,
    String? targetLayerId,
    String? targetCaptionId,
    bool cutAllTracks = false,
  }) {
    if (_isProcessing) return;
    const minSlice = 0.15;
    int cutCount = 0;
    String? newlySelectedClipId;
    String? newlySelectedLayerId;

    final clipsToCut = _clips.where((c) {
      if (!cutAllTracks && targetClipId != null && c.id != targetClipId) {
        return false;
      }
      if (!cutAllTracks && targetClipId == null) return false;
      return splitSec > (c.startSec + minSlice) &&
          splitSec < (c.endSec - minSlice);
    }).toList();

    final layersToCut = _layers.where((l) {
      if (l.type == 'empty_video' || l.type == 'empty_audio' || l.type == 'nest') {
        return false;
      }
      if (!cutAllTracks && targetLayerId != null && l.id != targetLayerId) {
        return false;
      }
      if (!cutAllTracks && targetLayerId == null) return false;
      return splitSec > (l.startSec + minSlice) &&
          splitSec < (l.endSec - minSlice);
    }).toList();

    final capsToCut = <({List<CaptionItem> list, CaptionItem cap})>[];
    void scanCapList(List<CaptionItem> list) {
      for (final cap in list) {
        if (!cutAllTracks &&
            targetCaptionId != null &&
            cap.id != targetCaptionId) {
          continue;
        }
        if (!cutAllTracks && targetCaptionId == null) continue;
        if (splitSec > (cap.startSec + 0.12) &&
            splitSec < (cap.endSec - 0.12)) {
          capsToCut.add((list: list, cap: cap));
        }
      }
    }
    scanCapList(_captions);
    for (final tr in _extraCaptionTracks) {
      scanCapList(tr.captions);
    }

    if (clipsToCut.isEmpty && layersToCut.isEmpty && capsToCut.isEmpty) {
      _setStatus(
        'Click further inside the clip (at least 0.15s away from clip edges) to split.',
      );
      return;
    }

    _pushHistory();
    final stamp = DateTime.now().microsecondsSinceEpoch;

    setState(() {
      for (int i = 0; i < clipsToCut.length; i++) {
        final orig = clipsToCut[i];
        final idx = _clips.indexWhere((c) => c.id == orig.id);
        if (idx == -1) continue;

        final leftDur = (splitSec - orig.startSec)
            .clamp(0.1, orig.durationSec - 0.1)
            .toDouble();
        final rightDur = (orig.durationSec - leftDur)
            .clamp(0.1, 99999.0)
            .toDouble();
        final isImgOrBlack = _isImageClip(orig) || _isBlackVideoClip(orig);

        final rightId = '${orig.id}_r_${stamp}_$i';
        final rightClip = orig.copy(
          newId: rightId,
          newStartSec: splitSec,
        );
        final sp = orig.speed > 0.05 ? orig.speed : 1.0;
        rightClip.durationSec = rightDur;
        rightClip.trimStartSec = isImgOrBlack
            ? 0.0
            : (orig.trimStartSec + (leftDur * sp))
                .clamp(0.0, math.max<double>(0.0, orig.sourceDurationSec - 0.1))
                .toDouble();
        rightClip.sourceDurationSec = orig.sourceDurationSec;

        // Transfer any outgoing cut transition from orig -> rightClip so it stays between rightClip and the next clip!
        if (_cutTransitionsByClipId.containsKey(orig.id)) {
          _cutTransitionsByClipId[rightId] =
              _cutTransitionsByClipId.remove(orig.id)!;
          if (_cutDurationsByClipId.containsKey(orig.id)) {
            _cutDurationsByClipId[rightId] =
                _cutDurationsByClipId.remove(orig.id)!;
          }
          if (_selectedCutClipId == orig.id) {
            _selectedCutClipId = rightId;
          }
        }

        orig.durationSec = leftDur;
        _copyEffectsTo(orig.id, rightId);
        _clips.insert(idx + 1, rightClip);
        newlySelectedClipId = rightId;
        cutCount++;
      }

      for (int i = 0; i < layersToCut.length; i++) {
        final orig = layersToCut[i];
        final idx = _layers.indexWhere((l) => l.id == orig.id);
        if (idx == -1) continue;

        final origEnd = orig.endSec;
        final leftDur = (splitSec - orig.startSec).clamp(0.05, 99999.0).toDouble();
        final rightId = '${orig.id}_lr_${stamp}_$i';
        final rightLayer = _cloneLayerObject(
          orig,
          newId: rightId,
          newStartSec: splitSec,
        );
        rightLayer.startSec = splitSec;
        rightLayer.endSec = origEnd;
        rightLayer.sourceOffsetSec = orig.sourceOffsetSec + leftDur;
        rightLayer.sourceDurationSec = orig.sourceDurationSec;
        orig.endSec = splitSec;

        _layerStyles[rightId] = (_layerStyles[orig.id] ?? LayerStyle()).copy();
        final fam = _layerFontFamilies[orig.id];
        if (fam != null) _layerFontFamilies[rightId] = fam;
        _copyEffectsTo(orig.id, rightId);

        _layers.insert(idx + 1, rightLayer);
        newlySelectedLayerId = rightId;
        cutCount++;
      }

      for (int i = 0; i < capsToCut.length; i++) {
        final item = capsToCut[i];
        final cap = item.cap;
        final list = item.list;
        final idx = list.indexWhere((c) => c.id == cap.id);
        if (idx == -1) continue;

        final dur = (cap.endSec - cap.startSec).clamp(0.1, 99999.0);
        final ratio = ((splitSec - cap.startSec) / dur).clamp(0.15, 0.85);
        final words = cap.text
            .replaceAll('\n', ' ')
            .trim()
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .toList();
        String leftText = cap.text.trim();
        String rightText = cap.text.trim();
        if (words.length >= 2) {
          final splitW = (words.length * ratio).round().clamp(1, words.length - 1);
          leftText = words.sublist(0, splitW).join(' ');
          rightText = words.sublist(splitW).join(' ');
        }
        final origEnd = cap.endSec;
        cap.endSec = splitSec;
        cap.text = leftText;
        list.insert(
          idx + 1,
          CaptionItem(
            id: 'cap_rz_${stamp}_$i',
            startSec: splitSec,
            endSec: origEnd,
            text: rightText,
          ),
        );
        _captionListRev++;
        cutCount++;
      }
      if (capsToCut.isNotEmpty) {
        _syncRawCaptionsAfterEdit();
      }

      if (newlySelectedClipId != null) {
        _selectedClipId = newlySelectedClipId;
        _selectedLayerId = null;
        _selectedCaptionId = null;
      } else if (newlySelectedLayerId != null) {
        _selectedLayerId = newlySelectedLayerId;
        _selectedClipId = null;
        _selectedCaptionId = null;
      }

      final tStr = _formatDuration(
        Duration(milliseconds: (splitSec * 1000).round()),
      );
      _statusMessage = cutAllTracks
          ? 'Split all tracks at $tStr ($cutCount cuts)'
          : 'Split at $tStr ($cutCount cut)';
      _showStatusCard = true;
    });
  }

  /// Premiere Pro-Style Ripple Delete for V1 Clip (removes clip & closes gap across downstream tracks!)
  void _rippleDeleteClip(VideoClipItem clip) {
    if (_isProcessing) return;
    final idx = _clips.indexWhere((c) => c.id == clip.id);
    if (idx == -1) return;

    final delStart = clip.startSec;
    final delEnd = clip.endSec;
    final shiftDur = (delEnd - delStart).clamp(0.0, 99999.0).toDouble();

    _pushHistory();
    setState(() {
      _clips.removeAt(idx);
      _pruneOrphanedTransitions();
      for (final c in _clips) {
        if (c.startSec >= delEnd - 0.05) {
          c.startSec = (c.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
        }
      }
      // Remove layers strictly inside the deleted span, trim overlapping ones, and shift downstream layers left!
      final removedLayerIds = <String>{};
      for (int i = _layers.length - 1; i >= 0; i--) {
        final l = _layers[i];
        if (l.type == 'empty_video' || l.type == 'empty_audio') continue;
        if (l.startSec >= delStart - 0.05 && l.endSec <= delEnd + 0.05) {
          removedLayerIds.add(l.id);
          _layers.removeAt(i);
          _layerStyles.remove(l.id);
          _layerFontFamilies.remove(l.id);
        } else if (l.startSec >= delEnd - 0.05) {
          if (l.type == 'nest') {
            l.shiftTiming(-shiftDur);
          } else {
            final dur = l.endSec - l.startSec;
            l.startSec = (l.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
            l.endSec = l.startSec + dur;
          }
        } else if (l.startSec < delStart && l.endSec > delEnd) {
          l.endSec = math.max(l.startSec + 0.2, l.endSec - shiftDur);
        } else if (l.startSec < delStart && l.endSec > delStart + 0.05) {
          l.endSec = math.max(l.startSec + 0.2, delStart);
        } else if (l.startSec >= delStart - 0.05 &&
            l.startSec < delEnd &&
            l.endSec > delEnd) {
          final cutFront = delEnd - l.startSec;
          if (l.type == 'audio' || l.type == 'video') {
            l.sourceOffsetSec =
                (l.sourceOffsetSec + cutFront).clamp(0.0, 99999.0).toDouble();
          }
          l.startSec = delStart;
          l.endSec = math.max(delStart + 0.2, l.endSec - shiftDur);
        }
      }
      if (_selectedLayerId != null &&
          removedLayerIds.contains(_selectedLayerId)) {
        _selectedLayerId = null;
      }

      void rippleCaps(List<CaptionItem> list) {
        list.removeWhere(
            (cap) => cap.startSec >= delStart - 0.05 && cap.endSec <= delEnd + 0.05);
        for (final cap in list) {
          if (cap.startSec >= delEnd - 0.05) {
            final dur = cap.endSec - cap.startSec;
            cap.startSec =
                (cap.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
            cap.endSec = cap.startSec + dur;
          } else if (cap.startSec < delStart && cap.endSec > delEnd) {
            cap.endSec = math.max(cap.startSec + 0.15, cap.endSec - shiftDur);
          } else if (cap.startSec < delStart && cap.endSec > delStart + 0.05) {
            cap.endSec = math.max(cap.startSec + 0.15, delStart);
          } else if (cap.startSec >= delStart - 0.05 &&
              cap.startSec < delEnd &&
              cap.endSec > delEnd) {
            cap.startSec = delStart;
            cap.endSec = math.max(delStart + 0.15, cap.endSec - shiftDur);
          }
        }
      }

      rippleCaps(_captions);
      for (final tr in _extraCaptionTracks) {
        rippleCaps(tr.captions);
      }
      _syncRawCaptionsAfterEdit();

      _markers.removeWhere(
          (mk) => mk.timeSec >= delStart - 0.05 && mk.timeSec <= delEnd + 0.05);
      for (final mk in _markers) {
        if (mk.timeSec >= delEnd - 0.05) {
          mk.timeSec = (mk.timeSec - shiftDur).clamp(0.0, 99999.0).toDouble();
        }
      }

      if (_selectedClipId == clip.id) {
        _selectedClipId = _clips.isNotEmpty ? _clips.first.id : null;
      }
      if (_selectedCaptionId != null && _selectedCaption == null) {
        _selectedCaptionId = null;
      }
      _captionListRev++;
      _statusMessage =
          'Ripple Deleted "${clip.name}" — closed ${shiftDur.toStringAsFixed(1)}s gap (Ctrl+Z Undo)';
      _showStatusCard = true;
    });
    _syncPreviewAfterTimelineEdit();
  }

  /// Premiere Pro-Style Ripple Delete for V2+/A1/A2+ Layer
  void _rippleDeleteLayer(int idx) {
    if (_isProcessing || idx < 0 || idx >= _layers.length) return;
    final target = _layers[idx];
    if (target.type == 'empty_video' || target.type == 'empty_audio') return;

    final delEnd = target.endSec;
    final shiftDur = (target.endSec - target.startSec).clamp(0.0, 99999.0).toDouble();
    final isAudio = target.type == 'audio';
    final isA1 = isAudio && target.position == 'a1';
    final lane = target.trackLane;

    _pushHistory();
    setState(() {
      _layers.removeAt(idx);
      _layerStyles.remove(target.id);
      _layerFontFamilies.remove(target.id);
      if (_selectedLayerId == target.id) _selectedLayerId = null;

      for (final l in _layers) {
        if (l.type == 'empty_video' || l.type == 'empty_audio') continue;
        final lIsAudio = l.type == 'audio';
        final lIsA1 = lIsAudio && l.position == 'a1';
        final sameTrack = (isA1 && lIsA1) ||
            (!isA1 && !lIsA1 && lIsAudio == isAudio && l.trackLane == lane);
        if (sameTrack && l.startSec >= delEnd - 0.05) {
          if (l.type == 'nest') {
            l.shiftTiming(-shiftDur);
          } else {
            final dur = l.endSec - l.startSec;
            l.startSec = (l.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
            l.endSec = l.startSec + dur;
          }
        }
      }
      _statusMessage =
          'Ripple Deleted "${target.name}" — closed ${shiftDur.toStringAsFixed(1)}s gap (Ctrl+Z Undo)';
      _showStatusCard = true;
    });
  }

  /// Premiere Pro-Style "Ripple Delete Gap" — right-click empty gap on V1 to close it instantly!
  void _rippleDeleteGap(double gapStartSec, double gapEndSec) {
    if (_isProcessing) return;
    final shiftDur = (gapEndSec - gapStartSec).clamp(0.0, 99999.0).toDouble();
    if (shiftDur < 0.05) return;

    _pushHistory();
    setState(() {
      for (final c in _clips) {
        if (c.startSec >= gapEndSec - 0.05) {
          c.startSec = (c.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
        }
      }
      for (final l in _layers) {
        if (l.type == 'empty_video' || l.type == 'empty_audio') continue;
        if (l.startSec >= gapEndSec - 0.05) {
          if (l.type == 'nest') {
            l.shiftTiming(-shiftDur);
          } else {
            final dur = l.endSec - l.startSec;
            l.startSec = (l.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
            l.endSec = l.startSec + dur;
          }
        }
      }
      for (final cap in _captions) {
        if (cap.startSec >= gapEndSec - 0.05) {
          final dur = cap.endSec - cap.startSec;
          cap.startSec =
              (cap.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
          cap.endSec = cap.startSec + dur;
        }
      }
      for (final tr in _extraCaptionTracks) {
        for (final cap in tr.captions) {
          if (cap.startSec >= gapEndSec - 0.05) {
            final dur = cap.endSec - cap.startSec;
            cap.startSec =
                (cap.startSec - shiftDur).clamp(0.0, 99999.0).toDouble();
            cap.endSec = cap.startSec + dur;
          }
        }
      }
      for (final mk in _markers) {
        if (mk.timeSec >= gapEndSec - 0.05) {
          mk.timeSec = (mk.timeSec - shiftDur).clamp(0.0, 99999.0).toDouble();
        }
      }
      _syncRawCaptionsAfterEdit();
      _captionListRev++;
      _statusMessage =
          'Closed ${shiftDur.toStringAsFixed(1)}s empty gap on Timeline (Ctrl+Z Undo)';
      _showStatusCard = true;
    });
  }


  /// Premiere Pro-Style Ripple Edit Shift (Tool [B]):
  /// Shifts all downstream clips/layers/captions/markers by [deltaSec] when trimming in Ripple Edit mode!
  void _rippleShiftDownstream(
    double afterSec,
    double deltaSec, {
    String? excludeClipId,
    String? excludeLayerId,
    String? excludeCaptionId,
    bool rippleAllTracks = true,
  }) {
    if (deltaSec.abs() < 0.0005) return;
    setState(() {
      if (rippleAllTracks || excludeClipId != null) {
        for (final c in _clips) {
          if (c.id == excludeClipId) continue;
          if (c.startSec >= afterSec - 0.06) {
            c.startSec = (c.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
          }
        }
      }
      for (final l in _layers) {
        if (l.id == excludeLayerId ||
            l.type == 'empty_video' ||
            l.type == 'empty_audio') {
          continue;
        }
        if (rippleAllTracks && l.startSec >= afterSec - 0.06) {
          if (l.type == 'nest') {
            l.shiftTiming(deltaSec);
          } else {
            final dur = l.endSec - l.startSec;
            l.startSec = (l.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
            l.endSec = l.startSec + dur;
          }
        }
      }
      if (rippleAllTracks || excludeCaptionId != null) {
        void shiftCaps(List<CaptionItem> list) {
          for (final cap in list) {
            if (cap.id == excludeCaptionId) continue;
            if (cap.startSec >= afterSec - 0.06) {
              final dur = cap.endSec - cap.startSec;
              cap.startSec =
                  (cap.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
              cap.endSec = cap.startSec + dur;
            }
          }
        }
        shiftCaps(_captions);
        for (final tr in _extraCaptionTracks) {
          shiftCaps(tr.captions);
        }
      }
      if (rippleAllTracks) {
        for (final mk in _markers) {
          if (mk.timeSec >= afterSec - 0.06) {
            mk.timeSec = (mk.timeSec + deltaSec).clamp(0.0, 99999.0).toDouble();
          }
        }
      }
    });
    _markHistoryDirty();
  }

  /// Drops a fresh Text Layer right at [atSec] when clicking with the Type Tool (T)
  void _addTextLayerAtTime(double atSec) {
    if (_isProcessing) return;
    _pushHistory();
    final defaultTxt = _textController.text.trim().isEmpty
        ? 'New Title Text'
        : _textController.text.trim();
    final newLayer = TimelineLayer(
      id: 'txt_${DateTime.now().microsecondsSinceEpoch}',
      type: 'text',
      name: defaultTxt,
      content: defaultTxt,
      startSec: atSec.clamp(0.0, 99999.0).toDouble(),
      endSec: (atSec + 4.0).clamp(0.5, 99999.0).toDouble(),
      position: 'center',
      size: _textSize.round(),
      color: _textColor,
      fontPath: _activeFontPath,
      align: _textAlign,
      textCase: _textCase,
      letterSpacing: _letterSpacing,
      lineSpacing: _lineSpacing,
      bgOpacity: _textBgOpacity,
      isBold: _textIsBold,
    );
    setState(() {
      _layers.add(newLayer);
      _layerStyles[newLayer.id] = LayerStyle(
        hasStroke: _textHasStroke,
        strokeColor: _textStrokeColor,
        strokeWidth: _textStrokeWidth,
      );
      if (_loadedTextFontFamily != null) {
        _layerFontFamilies[newLayer.id] = _loadedTextFontFamily!;
      }
      _selectedLayerId = newLayer.id;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _propTextController.text = defaultTxt;
      _statusMessage =
          'Added Text "$defaultTxt" at ${atSec.toStringAsFixed(1)}s';
    });
  }

  Future<void> _applySelectedClipEdits() async {
    final clip = _selectedClip;
    if (clip == null || _isProcessing) return;
    _pushHistory();
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.2;
      _statusMessage = 'Rendering clip edits ($_gpuMode)...';
    });
    _syncSpinner();
    try {
      final out = await ClipService.renderClipEdits(
        clip,
        gpuMode: _gpuMode,
        onProgress: (v) {
          if (mounted) setState(() => _progress = v);
        },
      );
      final newDur = await ClipService.probeDurationSec(out);
      if (!mounted) return;
      setState(() {
        clip.path = out;
        clip.name = p.basename(out);
        clip.trimStartSec = 0.0;
        clip.durationSec = newDur;
        clip.sourceDurationSec = newDur;
        clip.scale = 1.0;
        clip.rotation = 0.0;
        clip.opacity = 1.0;
        clip.xPos = 0.5;
        clip.yPos = 0.5;
        clip.speed = 1.0;
        clip.fadeInSec = 0.0;
        clip.fadeOutSec = 0.0;
        _lastOutputPath = out;
        _statusMessage = 'Clip edits saved: ${p.basename(out)}';
      });
      await _loadPreview(out, autoPlay: true);
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  Future<void> _showAddLayerDialog(String type) async {
    final startCtrl = TextEditingController(text: _currentSec.toStringAsFixed(0));
    final endCtrl =
        TextEditingController(text: (_currentSec + 5).toStringAsFixed(0));
    final textCtrl = TextEditingController(text: _textController.text);
    String? pickedFile;
    String pos = 'center';
    double size = type == 'image' ? 500 : 48;

    if (type == 'image') {
      final res = await FilePicker.platform.pickFiles(type: FileType.image);
      if (res == null || res.files.single.path == null) return;
      pickedFile = res.files.single.path!;
    } else if (type == 'audio') {
      final res = await FilePicker.platform.pickFiles(type: FileType.audio);
      if (res == null || res.files.single.path == null) return;
      pickedFile = res.files.single.path!;
      final dur = await ClipService.probeDurationSec(pickedFile);
      endCtrl.text = (_currentSec + dur).toStringAsFixed(1);
    }

    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: StudioTheme.current.bgPanel,
          title: Text(
              type == 'audio'
                  ? 'Add Audio Layer'
                  : 'Add ${type.toUpperCase()} Layer',
              style: const TextStyle(fontSize: 13)),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (type == 'text') ...[
                  TextField(
                      controller: textCtrl,
                      style: const TextStyle(fontSize: 12),
                      decoration:
                          const InputDecoration(labelText: 'Layer Text')),
                  const SizedBox(height: 8),
                ] else ...[
                  Text('File: ${p.basename(pickedFile!)}',
                      style: const TextStyle(
                          fontSize: 11.5, color: Color(0xFF06B6D4))),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: startCtrl,
                        style: const TextStyle(fontSize: 12),
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Start (sec)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: endCtrl,
                        style: const TextStyle(fontSize: 12),
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'End (sec)'),
                      ),
                    ),
                  ],
                ),
                if (type != 'audio') ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: pos,
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                    decoration: const InputDecoration(labelText: 'Position'),
                    items: const [
                      DropdownMenuItem(
                          value: 'top_left', child: Text('Top Left')),
                      DropdownMenuItem(value: 'top', child: Text('Top Center')),
                      DropdownMenuItem(
                          value: 'top_right', child: Text('Top Right')),
                      DropdownMenuItem(value: 'center', child: Text('Center')),
                      DropdownMenuItem(
                          value: 'bottom_left', child: Text('Bottom Left')),
                      DropdownMenuItem(
                          value: 'bottom', child: Text('Bottom Center')),
                      DropdownMenuItem(
                          value: 'bottom_right', child: Text('Bottom Right')),
                    ],
                    onChanged: (v) =>
                        setDialogState(() => pos = v ?? 'center'),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(type == 'image' ? 'Size (500 = Full Frame):' : 'Font Size:',
                          style: const TextStyle(fontSize: 11)),
                      Text('${size.round()}',
                          style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                  Slider(
                    value: size,
                    min: type == 'image' ? 50 : 20,
                    max: type == 'image' ? 2000 : 120,
                    activeColor: const Color(0xFF06B6D4),
                    onChanged: (v) => setDialogState(() => size = v),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                _pushHistory();
                final newLayer = TimelineLayer(
                  id: DateTime.now().microsecondsSinceEpoch.toString(),
                  type: type,
                  name: type == 'text'
                      ? textCtrl.text
                      : p.basename(pickedFile!),
                  content: type == 'text' ? textCtrl.text : pickedFile!,
                  startSec: double.tryParse(startCtrl.text) ?? 0,
                  endSec: double.tryParse(endCtrl.text) ?? 5,
                  position:
                      type == 'audio' ? (_clips.isEmpty ? 'a1' : 'a2') : pos,
                  size: size.round(),
                  color: _textColor,
                  fontPath: _activeFontPath,
                  align: _textAlign,
                  textCase: _textCase,
                  letterSpacing: _letterSpacing,
                  lineSpacing: _lineSpacing,
                  bgOpacity: _textBgOpacity,
                  isBold: _textIsBold,
                );
                setState(() {
                  _layers.add(newLayer);
                  _layerStyles[newLayer.id] = LayerStyle(
                    hasStroke: type == 'text' ? _textHasStroke : false,
                    strokeColor: _textStrokeColor,
                    strokeWidth: _textStrokeWidth,
                  );
                  if (type == 'text' && _loadedTextFontFamily != null) {
                    _layerFontFamilies[newLayer.id] = _loadedTextFontFamily!;
                  }
                });
                _selectLayer(newLayer);
                Navigator.pop(ctx);
              },
              child: const Text('Add Layer'),
            ),
          ],
        ),
      ),
    );
    startCtrl.dispose();
    endCtrl.dispose();
    textCtrl.dispose();
  }

  double _estimateExportSizeMb(double durSec, int? targetHeight) {
    final h = targetHeight ?? 1080;
    // Realistic H.264 CRF-20 + 192kbps AAC bitrate estimates in Mbps
    final videoMbps = h >= 2160
        ? 22.0
        : (h >= 1440
            ? 12.0
            : (h >= 1080 ? 6.5 : (h >= 720 ? 3.4 : 1.6)));
    final totalMbps = videoMbps + 0.192;
    return ((durSec.clamp(0.5, 36000.0) * totalMbps) / 8.0);
  }

  String _formatEtaString(double progress, Stopwatch? sw) {
    if (sw == null || progress <= 0.03 || progress >= 0.995) return '';
    final elapsedSec = sw.elapsedMilliseconds / 1000.0;
    if (elapsedSec < 1.0) return '';
    final remSec = ((elapsedSec / progress) - elapsedSec)
        .clamp(1.0, 86400.0)
        .round();
    final m = remSec ~/ 60;
    final s = remSec % 60;
    return m > 0 ? ' • ETA ${m}m ${s}s' : ' • ETA ${s}s';
  }

  void _queueDualYoutubeAndReels({
    bool cleanupAutoDocAssets = false,
  }) {
    if (_activePreviewClip == null) {
      _setStatus('Add a video clip to Timeline first.');
      return;
    }
    final dur = _playableTimelineEndSec;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    setState(() {
      _exportQueue.add(_ExportQueueJob(
        id: 'q_${stamp}_169',
        label: 'YouTube 16:9 • 1080p',
        ratioMode: '16:9',
        fitMode: 'fit',
        targetHeight: 1080,
        exportInOutOnly: false,
        estimatedMb: _estimateExportSizeMb(dur, 1080),
        cleanupAutoDocAssets: cleanupAutoDocAssets,
      ));
      _exportQueue.add(_ExportQueueJob(
        id: 'q_${stamp}_916',
        label: 'Reels / Shorts 9:16 • 1080p',
        ratioMode: '9:16',
        fitMode: 'crop',
        targetHeight: 1080,
        exportInOutOnly: false,
        estimatedMb: _estimateExportSizeMb(dur, 1080),
        cleanupAutoDocAssets: cleanupAutoDocAssets,
      ));
      _statusMessage = 'Queued 16:9 (YouTube) + 9:16 (Reels/Shorts) — Ready to render!';
      _showStatusCard = true;
    });
    _showExportQueueDialog();
  }

  /// Phase 2 Feature 3: Export Queue Manager Dialog (Batch 16:9 + 9:16 + Estimated Size + Live ETA)
  Future<void> _showExportQueueDialog() async {
    final th = StudioTheme.current;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final pendingCount =
              _exportQueue.where((j) => j.status == 'pending').length;
          final totalEstMb = _exportQueue
              .where((j) => j.status == 'pending' || j.status == 'running')
              .fold<double>(0.0, (sum, j) => sum + j.estimatedMb);
          return AlertDialog(
            backgroundColor: th.bgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: th.borderStrong),
            ),
            title: Row(
              children: [
                const Icon(Icons.queue_play_next_rounded,
                    size: 18, color: Color(0xFF22D3EE)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Export Queue (${_exportQueue.length} jobs • ~${totalEstMb.toStringAsFixed(1)} MB)',
                    style: const TextStyle(fontSize: 13.5),
                  ),
                ),
                if (_exportQueue.isNotEmpty && !_isRunningExportQueue)
                  TextButton(
                    onPressed: () {
                      setState(() => _exportQueue.clear());
                      setDlg(() {});
                    },
                    child: const Text('Clear',
                        style: TextStyle(fontSize: 11, color: Colors.redAccent)),
                  ),
              ],
            ),
            content: SizedBox(
              width: 470,
              height: 310,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: _activePreviewClip == null
                            ? null
                            : () {
                                final dur = _playableTimelineEndSec;
                                final stamp =
                                    DateTime.now().microsecondsSinceEpoch;
                                setState(() {
                                  _exportQueue.add(_ExportQueueJob(
                                    id: 'q_${stamp}_169',
                                    label: 'YouTube 16:9 • 1080p',
                                    ratioMode: '16:9',
                                    fitMode: 'fit',
                                    targetHeight: 1080,
                                    exportInOutOnly: false,
                                    estimatedMb: _estimateExportSizeMb(dur, 1080),
                                  ));
                                  _exportQueue.add(_ExportQueueJob(
                                    id: 'q_${stamp}_916',
                                    label: 'Reels / Shorts 9:16 • 1080p',
                                    ratioMode: '9:16',
                                    fitMode: 'crop',
                                    targetHeight: 1080,
                                    exportInOutOnly: false,
                                    estimatedMb: _estimateExportSizeMb(dur, 1080),
                                  ));
                                });
                                setDlg(() {});
                              },
                        icon: const Icon(Icons.add_rounded, size: 14),
                        label: const Text('+ Add 16:9 & 9:16 Pair',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        onPressed: _activePreviewClip == null
                            ? null
                            : () {
                                final dur = _playableTimelineEndSec;
                                setState(() {
                                  _exportQueue.add(_ExportQueueJob(
                                    id: 'q_${DateTime.now().microsecondsSinceEpoch}',
                                    label: 'Square 1:1 • 1080p',
                                    ratioMode: '1:1',
                                    fitMode: 'crop',
                                    targetHeight: 1080,
                                    exportInOutOnly: false,
                                    estimatedMb: _estimateExportSizeMb(dur, 1080),
                                  ));
                                });
                                setDlg(() {});
                              },
                        icon: const Icon(Icons.crop_square_rounded, size: 14),
                        label: const Text('+ 1:1 Square',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: _exportQueue.isEmpty
                        ? const Center(
                            child: Text(
                              'Queue is empty. Add 16:9 + 9:16 above or click "+ Queue" inside the Export dialog.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 11.5, color: Colors.white54),
                            ),
                          )
                        : ListView.separated(
                            itemCount: _exportQueue.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 6),
                            itemBuilder: (_, i) {
                              final job = _exportQueue[i];
                              final statusCol = job.status == 'done'
                                  ? const Color(0xFF4ADE80)
                                  : job.status == 'error'
                                      ? Colors.redAccent
                                      : job.status == 'running'
                                          ? const Color(0xFF22D3EE)
                                          : Colors.white60;
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 7),
                                decoration: BoxDecoration(
                                  color: th.bgInput,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: job.status == 'running'
                                        ? const Color(0xFF22D3EE)
                                        : th.border,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      job.status == 'done'
                                          ? Icons.check_circle_rounded
                                          : job.status == 'error'
                                              ? Icons.error_rounded
                                              : job.status == 'running'
                                                  ? Icons.downloading_rounded
                                                  : Icons.schedule_rounded,
                                      size: 16,
                                      color: statusCol,
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            job.label,
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white,
                                            ),
                                          ),
                                          Text(
                                            job.status == 'done' &&
                                                    job.outputPath != null
                                                ? 'Saved: ${p.basename(job.outputPath!)}'
                                                : job.status == 'error'
                                                    ? (job.error ?? 'Failed')
                                                    : '~${job.estimatedMb.toStringAsFixed(1)} MB • Fit: ${job.fitMode}${job.exportInOutOnly ? " • In→Out" : ""}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.0,
                                              color: statusCol,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (job.status == 'pending' &&
                                        !_isRunningExportQueue)
                                      IconButton(
                                        tooltip: 'Remove from Export Queue',
                                        visualDensity: VisualDensity.compact,
                                        icon: const Icon(Icons.close_rounded,
                                            size: 14, color: Colors.white54),
                                        onPressed: () {
                                          setState(
                                              () => _exportQueue.removeAt(i));
                                          setDlg(() {});
                                        },
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () {
                  final outDir = _outputFolder ??
                      (_activePreviewClip != null
                          ? p.dirname(_activePreviewClip!.path)
                          : (Platform.environment['USERPROFILE'] ??
                              Directory.systemTemp.path));
                  BatchGuardSettingsDialog.show(
                    context,
                    activeOutputDirectory: outDir,
                    protectedSourcePaths: {
                      for (final c in _clips) c.path,
                      for (final l in _layers)
                        if (l.content.isNotEmpty) l.content,
                      for (final m in _mediaPool) m.path,
                    },
                  );
                },
                icon: const Icon(Icons.shield_rounded,
                    size: 14, color: Color(0xFF22D3EE)),
                label: const Text('Guard Settings'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
              ElevatedButton.icon(
                onPressed: (pendingCount == 0 || _isProcessing || _isRunningExportQueue)
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _runExportQueue();
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF06B6D4),
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 16),
                label: Text('Start Queue ($pendingCount)'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _runExportQueue() async {
    if (_isRunningExportQueue || _isProcessing) return;
    final pending =
        _exportQueue.where((j) => j.status == 'pending').toList();
    if (pending.isEmpty) return;

    setState(() => _isRunningExportQueue = true);
    BatchGuardService.resetSessionFlags();
    int completedCount = 0;
    final completedOutputs = <String>{};
    String? lastSuccessfulOutput;
    final cleanupRequested =
        pending.any((job) => job.cleanupAutoDocAssets);
    final protectedSources = <String>{
      for (final c in _clips) c.path,
      for (final l in _layers)
        if (l.content.isNotEmpty) l.content,
      for (final m in _mediaPool) m.path,
    };
    final outDir = _outputFolder ??
        (_activePreviewClip != null
            ? p.dirname(_activePreviewClip!.path)
            : (Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path));

    try {
      for (int i = 0; i < pending.length; i++) {
        if (!mounted) break;
        final job = pending[i];

        // Batch Render Guard: Storage Auto-Cleanup + Thermal Cooldown check before each item
        final okToContinue = await BatchGuardService.guardBeforeBatchItem(
          outputDirectory: outDir,
          protectedSourcePaths: protectedSources,
          completedOutputPaths: completedOutputs,
          onStatus: (msg) {
            if (mounted) _setStatus(msg);
          },
        );
        if (!okToContinue || !mounted) {
          setState(() => job.status = 'cancelled');
          break;
        }

        setState(() {
          job.status = 'running';
          job.progress = 0.0;
        });
        final jobWatch = Stopwatch()..start();
        final out = await _executeSingleExportJob(
          targetHeight: job.targetHeight,
          chosenRatio: job.ratioMode,
          chosenFit: job.fitMode,
          exportInOutOnly: job.exportInOutOnly,
          queuePrefix: '[Queue ${i + 1}/${pending.length}] ',
          onJobProgress: (pVal) => job.progress = pVal,
        );
        jobWatch.stop();
        BatchGuardService.recordJobRenderDuration(jobWatch.elapsed);

        if (!mounted) break;
        if (out != null) {
          completedOutputs.add(out);
          lastSuccessfulOutput = out;
          setState(() {
            job.status = 'done';
            job.progress = 1.0;
            job.outputPath = out;
          });
          completedCount++;
        } else if (FFmpegService.isCancelRequested) {
          setState(() => job.status = 'cancelled');
          break;
        } else {
          setState(() {
            job.status = 'error';
            job.error = _statusMessage;
          });
        }
      }
      if (mounted && completedCount > 0) {
        _setStatus('Export Queue finished: $completedCount/${pending.length} video(s) saved!');
      }
      if (mounted &&
          cleanupRequested &&
          completedCount == pending.length &&
          lastSuccessfulOutput != null) {
        await _cleanupAutoDocAfterExport(lastSuccessfulOutput);
      }
    } finally {
      if (mounted) setState(() => _isRunningExportQueue = false);
    }
  }

  /// Export se pehle Aspect Ratio, Fit Mode, Resolution, Estimated Size, Queue aur Mark In/Out Range dialog
  Future<
      ({
        int? height,
        String ratioMode,
        String fitMode,
        bool exportInOutOnly,
        bool cleanupAutoDocAssets,
        bool addToQueue,
        bool queueDualPair,
      })?> _showExportResolutionDialog() async {
    int? chosenHeight = 1080; // Default: 1080p Full HD
    String chosenRatio = _aspectRatioMode;
    String chosenFit = _aspectFitMode;
    final ioRange = _resolvedInOutRange();
    bool exportInOutOnly = ioRange != null;
    bool cleanupAutoDocAssets = _autoDocWorkspacePaths.isNotEmpty;

    String dimHint(int h, String ratio) {
      if (ratio == '9:16') {
        final longEdge = (((h * 16.0 / 9.0).round()) ~/ 2) * 2;
        return '$h × $longEdge';
      }
      if (ratio == '1:1') {
        return '$h × $h';
      }
      final w = (((h * 16.0 / 9.0).round()) ~/ 2) * 2;
      return '$w × $h';
    }

    return await showDialog<
        ({
          int? height,
          String ratioMode,
          String fitMode,
          bool exportInOutOnly,
          bool cleanupAutoDocAssets,
          bool addToQueue,
          bool queueDualPair,
        })?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: StudioTheme.current.bgPanel,
          title: const Row(
            children: [
              Icon(Icons.high_quality_rounded,
                  size: 18, color: Color(0xFF06B6D4)),
              SizedBox(width: 8),
              Text('Export Ratio, Range & Resolution',
                  style: TextStyle(fontSize: 13.5)),
            ],
          ),
          content: SizedBox(
            width: 375,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: cleanupAutoDocAssets,
                  onChanged: _autoDocWorkspacePaths.isEmpty
                      ? null
                      : (value) => setDialogState(
                            () => cleanupAutoDocAssets = value ?? false,
                          ),
                  title: const Text(
                    'Auto-delete temporary documentary assets after export',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  subtitle: Text(
                    _autoDocWorkspacePaths.isEmpty
                        ? 'Available for active Auto Documentary jobs.'
                        : 'Only after a successful export larger than 500 KB.',
                    style: const TextStyle(fontSize: 10.5, color: Colors.white54),
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
                if (ioRange != null) ...[
                  DropdownButtonFormField<bool>(
                    value: exportInOutOnly,
                    isDense: true,
                    dropdownColor: StudioTheme.current.bgPanel,
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Source Range (Mark In / Out)',
                    ),
                    items: [
                      DropdownMenuItem(
                        value: true,
                        child: Text(
                          'In to Out (${_formatDuration(Duration(milliseconds: (ioRange.start * 1000).round()))} → ${_formatDuration(Duration(milliseconds: (ioRange.end * 1000).round()))} • ${(ioRange.end - ioRange.start).toStringAsFixed(1)}s)',
                          style: const TextStyle(
                            color: Color(0xFF67E8F9),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const DropdownMenuItem(
                        value: false,
                        child: Text('Entire Timeline (Full Video)'),
                      ),
                    ],
                    onChanged: (v) =>
                        setDialogState(() => exportInOutOnly = v ?? true),
                  ),
                  const SizedBox(height: 10),
                ],
                DropdownButtonFormField<String>(
                  value: chosenRatio,
                  isDense: true,
                  dropdownColor: StudioTheme.current.bgPanel,
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Aspect Ratio (Dimensions)',
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: 'auto', child: Text('Original (Auto Source Ratio)')),
                    DropdownMenuItem(
                        value: '16:9',
                        child: Text('16:9 Horizontal (YouTube / Landscape)')),
                    DropdownMenuItem(
                        value: '9:16',
                        child: Text('9:16 Vertical (Reels / Shorts / TikTok)')),
                    DropdownMenuItem(
                        value: '1:1', child: Text('1:1 Square (Instagram)')),
                  ],
                  onChanged: (v) => setDialogState(() {
                    chosenRatio = v ?? 'auto';
                    if (chosenRatio != 'auto' && chosenHeight == null) {
                      chosenHeight = 1080;
                    }
                  }),
                ),
                if (chosenRatio != 'auto') ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: chosenFit,
                    isDense: true,
                    dropdownColor: StudioTheme.current.bgPanel,
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Frame Fit Mode',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'fit',
                        child: Text('Fit Inside (Black Bars — Same as Preview)'),
                      ),
                      DropdownMenuItem(
                        value: 'crop',
                        child: Text('Fill Screen (Center Crop — No Black Bars)'),
                      ),
                      DropdownMenuItem(
                        value: 'blur',
                        child: Text('Blur Background (Reels / Shorts Style)'),
                      ),
                    ],
                    onChanged: (v) =>
                        setDialogState(() => chosenFit = v ?? 'fit'),
                  ),
                ],
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  value: (chosenRatio != 'auto' && chosenHeight == null)
                      ? 1080
                      : (chosenHeight ?? 0),
                  isDense: true,
                  dropdownColor: StudioTheme.current.bgPanel,
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  decoration:
                      const InputDecoration(labelText: 'Output Resolution'),
                  items: [
                    if (chosenRatio == 'auto')
                      const DropdownMenuItem(
                          value: 0,
                          child: Text('Original (Source Resolution)')),
                    DropdownMenuItem(
                        value: 2160,
                        child: Text(
                            '4K Ultra HD (${dimHint(2160, chosenRatio)})')),
                    DropdownMenuItem(
                        value: 1440,
                        child: Text('2K QHD (${dimHint(1440, chosenRatio)})')),
                    DropdownMenuItem(
                        value: 1080,
                        child: Text(
                            '1080p Full HD (${dimHint(1080, chosenRatio)}) — Recommended')),
                    DropdownMenuItem(
                        value: 720,
                        child: Text(
                            '720p HD (${dimHint(720, chosenRatio)} — Fast)')),
                    DropdownMenuItem(
                        value: 480,
                        child: Text(
                            '480p SD (${dimHint(480, chosenRatio)} — Small Size)')),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => chosenHeight = (v == 0) ? null : v),
                ),
                () {
                  final activeEditFx = <String>[
                    if (ioRange != null && exportInOutOnly)
                      'Work Area (${(ioRange.end - ioRange.start).toStringAsFixed(1)}s)',
                    if (_brightness.abs() > 0.005 ||
                        (_contrast - 1.0).abs() > 0.005 ||
                        (_saturation - 1.0).abs() > 0.005 ||
                        _colorWarmth.abs() > 0.01 ||
                        _colorVignette > 0.01 ||
                        _colorSharpen > 0.01)
                      'Pro Color Grade',
                    if (_customLutPath != null)
                      'LUT (${(_lutIntensity * 100).round()}%)',
                    if (_filmGrain > 0.02 || _softGlow > 0.02 || _rgbSplit > 0.02)
                      'Cinematic Film FX',
                    if (_activeVideoEffect != 'none')
                      'Video Effect (${VideoEffectLibrary.byId(_activeVideoEffect)?.name ?? _activeVideoEffect})',
                    if (_cinematicBarsEnabled)
                      'Cinematic Bars (${(_cinematicBarsRatio * 100).round()}%)',
                    if (_fadeInSec > 0.05 || _fadeOutSec > 0.05)
                      'Fade In/Out',
                    if (_clips.length >= 2 && _cutTransitionsByClipId.isNotEmpty)
                      '${_cutTransitionsByClipId.length} Transition(s)',
                  ];
                  if (activeEditFx.isEmpty) return const SizedBox.shrink();
                  return Container(
                    margin: const EdgeInsets.only(top: 10),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF06B6D4).withAlpha(24),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                          color: const Color(0xFF06B6D4).withAlpha(110)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_rounded,
                            size: 13.5, color: Color(0xFF22D3EE)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Auto-Included: ${activeEditFx.join(' • ')}',
                            style: const TextStyle(
                              fontSize: 11.0,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFA5F3FC),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }(),
                const SizedBox(height: 8),
                () {
                  final estDur = (ioRange != null && exportInOutOnly)
                      ? (ioRange.end - ioRange.start)
                      : _playableTimelineEndSec;
                  final effH = (chosenRatio != 'auto' && chosenHeight == null)
                      ? 1080
                      : chosenHeight;
                  final estMb = _estimateExportSizeMb(estDur, effH);
                  return Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(10),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.white.withAlpha(22)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.storage_rounded,
                            size: 13.5, color: Color(0xFFFACC15)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Duration: ${estDur.toStringAsFixed(1)}s  •  Est. Size: ~${estMb.toStringAsFixed(1)} MB',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontFamily: 'Consolas',
                              color: Colors.white70,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }(),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel'),
            ),
            Tooltip(
              message: 'Add both 16:9 (YouTube) and 9:16 (Reels/Shorts) to Export Queue',
              child: OutlinedButton(
                onPressed: () => Navigator.pop(
                  ctx,
                  (
                    height: (chosenRatio != 'auto' && chosenHeight == null)
                        ? 1080
                        : chosenHeight,
                    ratioMode: chosenRatio,
                    fitMode: chosenFit,
                    exportInOutOnly: exportInOutOnly,
                    cleanupAutoDocAssets: cleanupAutoDocAssets,
                    addToQueue: true,
                    queueDualPair: true,
                  ),
                ),
                child: const Text('16:9 + 9:16',
                    style: TextStyle(fontSize: 11)),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(
                ctx,
                (
                  height: (chosenRatio != 'auto' && chosenHeight == null)
                      ? 1080
                      : chosenHeight,
                  ratioMode: chosenRatio,
                  fitMode: chosenFit,
                  exportInOutOnly: exportInOutOnly,
                  cleanupAutoDocAssets: cleanupAutoDocAssets,
                  addToQueue: true,
                  queueDualPair: false,
                ),
              ),
              icon: const Icon(Icons.queue_play_next_rounded, size: 13.5),
              label: const Text('+ Queue', style: TextStyle(fontSize: 11)),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(
                ctx,
                (
                  height: (chosenRatio != 'auto' && chosenHeight == null)
                      ? 1080
                      : chosenHeight,
                  ratioMode: chosenRatio,
                  fitMode: chosenFit,
                  exportInOutOnly: exportInOutOnly,
                  cleanupAutoDocAssets: cleanupAutoDocAssets,
                  addToQueue: false,
                  queueDualPair: false,
                ),
              ),
              icon: const Icon(Icons.movie_creation_rounded, size: 14),
              label: Text(
                (ioRange != null && exportInOutOnly)
                    ? 'Export In → Out'
                    : 'Start Export',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportTimeline() async {
    final activeClip = _activePreviewClip;
    if (_isProcessing || activeClip == null) {
      return;
    }

    final picked = await _showExportResolutionDialog();
    if (picked == null) return;

    if (picked.addToQueue) {
      if (picked.queueDualPair) {
        _queueDualYoutubeAndReels(
          cleanupAutoDocAssets: picked.cleanupAutoDocAssets,
        );
        return;
      }
      final ioRange = picked.exportInOutOnly ? _resolvedInOutRange() : null;
      final dur = ioRange != null
          ? (ioRange.end - ioRange.start)
          : _playableTimelineEndSec;
      final resTxt =
          picked.height == null ? 'Original' : '${picked.height}p';
      final ratioTxt = picked.ratioMode == 'auto' ? 'Auto' : picked.ratioMode;
      setState(() {
        _exportQueue.add(_ExportQueueJob(
          id: 'q_${DateTime.now().microsecondsSinceEpoch}',
          label: '$ratioTxt • $resTxt',
          ratioMode: picked.ratioMode,
          fitMode: picked.fitMode,
          targetHeight: picked.height,
          exportInOutOnly: picked.exportInOutOnly,
          estimatedMb: _estimateExportSizeMb(dur, picked.height),
          cleanupAutoDocAssets: picked.cleanupAutoDocAssets,
        ));
        _statusMessage = 'Added "$ratioTxt • $resTxt" to Export Queue (${_exportQueue.length} total)';
        _showStatusCard = true;
      });
      await _showExportQueueDialog();
      return;
    }

    await _executeSingleExportJob(
      targetHeight: picked.height,
      chosenRatio: picked.ratioMode,
      chosenFit: picked.fitMode,
      exportInOutOnly: picked.exportInOutOnly,
      cleanupAutoDocAssets: picked.cleanupAutoDocAssets,
    );
  }

  Future<String?> _executeSingleExportJob({
    required int? targetHeight,
    required String chosenRatio,
    required String chosenFit,
    required bool exportInOutOnly,
    bool cleanupAutoDocAssets = false,
    String queuePrefix = '',
    void Function(double)? onJobProgress,
  }) async {
    final activeLayers = _exportableLayers;
    final activeClip = _activePreviewClip;
    final activeFx = activeClip != null ? EffectsStore.of(activeClip.id) : null;
    if (_isProcessing || activeClip == null) return null;
    final ioRange = exportInOutOnly ? _resolvedInOutRange() : null;

    // Pro Proxy Workflow Guarantee: ALWAYS export from original full-resolution 4K/HD source files!
    final bool swappedFromProxies = _proxyModeEnabled;
    if (swappedFromProxies) {
      for (final c in _clips) {
        final orig = _proxyOriginalByClipId[c.id];
        if (orig != null && File(orig).existsSync()) {
          c.path = orig;
        }
      }
    }

    if (ioRange != null && _clips.length == 1) {
      final ovStart = math.max(activeClip.startSec, ioRange.start);
      final ovEnd = math.min(activeClip.endSec, ioRange.end);
      if (ovEnd - ovStart < 0.1) {
        _setStatus(
          'Selected Mark In / Out range does not overlap the V1 clip. Adjust I/O or choose Entire Timeline.',
        );
        return null;
      }
    }

    setState(() {
      _aspectRatioMode = chosenRatio;
      _aspectFitMode = chosenFit;
    });

    final ratioLabel = chosenRatio == 'auto' ? '' : '$chosenRatio • ';
    final rangeTagLabel = ioRange != null
        ? 'In→Out (${(ioRange.end - ioRange.start).toStringAsFixed(1)}s) • '
        : '';
    final resLabel =
        '$rangeTagLabel$ratioLabel${targetHeight == null ? 'Original' : '${targetHeight}p'}';

    FFmpegService.resetCancelFlag();
    final int myTaskToken = ++_activeTaskToken;
    final expWatch = Stopwatch()..start();
    _exportStopwatch = expWatch;
    setState(() {
      _isProcessing = true;
      _isCancellingTask = false;
      _showStatusCard = true;
      _progress = 0.0;
      _statusMessage = _clips.length > 1
          ? '${queuePrefix}Stitching ${_clips.length} V1 clips + transitions...'
          : '${queuePrefix}Exporting ($resLabel)...';
    });
    _syncSpinner();
    Directory? tempStitchDir;
    final tempExportIds = <String>[];
    try {
      final isMultiClip = _clips.length >= 2;
      String baseVideoPath =
          ProjectRecoveryService.resolveOriginalForExport(activeClip.path);
      double? baseDurOverride = activeClip.durationSec;
      double baseTrimStartOverride = activeClip.trimStartSec;
      double baseSpeedOverride = isMultiClip ? 1.0 : activeClip.speed;
      double baseStartOffsetOverride =
          (!isMultiClip && ioRange == null) ? activeClip.startSec : 0.0;
      double effectiveRangeStart = 0.0;
      double? effectiveRangeEnd;
      List<({double seamSec, double overlapSec})> transitionOverlaps = const [];
      VideoClipItem? firstSortedClip;

      if (isMultiClip) {
        final sortedClips = List<VideoClipItem>.from(_clips)
          ..sort((a, b) => a.startSec.compareTo(b.startSec));
        firstSortedClip = sortedClips.first;
        final cutCount = sortedClips.length - 1;
        final cutTransList = [
          for (int i = 0; i < cutCount; i++)
            _cutTransitionsByClipId[sortedClips[i].id] ?? 'none'
        ];
        final cutDurList = [
          for (int i = 0; i < cutCount; i++)
            _cutDurationsByClipId[sortedClips[i].id] ?? _transitionDuration
        ];
        tempStitchDir = await Directory.systemTemp.createTemp('ff_stitch_');
        final tempStitchedPath = p.join(tempStitchDir.path, 'stitched_v1.mp4');
        baseVideoPath = await FFmpegService.mergeWithTransition(
          sortedClips
              .map((c) => ProjectRecoveryService.resolveOriginalForExport(c.path))
              .toList(),
          transition: 'none',
          duration: _transitionDuration,
          perCutTransitions: cutTransList,
          perCutDurations: cutDurList,
          clipStartSecs: sortedClips.map((c) => c.startSec).toList(),
          clipDurations: sortedClips.map((c) => c.durationSec).toList(),
          clipTrimStarts: sortedClips.map((c) => c.trimStartSec).toList(),
          clipSpeeds: sortedClips.map((c) => c.speed).toList(),
          clipVolumes: sortedClips.map((c) => c.volume).toList(),
          clipFadeIns: sortedClips.map((c) => c.fadeInSec).toList(),
          clipFadeOuts: sortedClips.map((c) => c.fadeOutSec).toList(),
          clipScales: sortedClips.map((c) => c.scale).toList(),
          clipRotations: sortedClips.map((c) => c.rotation).toList(),
          clipOpacities: sortedClips.map((c) => c.opacity).toList(),
          clipEffectsList:
              sortedClips.map((c) => EffectsStore.of(c.id)).toList(),
          clipAudioMuted: sortedClips
              .map((c) => !c.hasAudio || c.isAudioMuted)
              .toList(),
          customOutputPath: tempStitchedPath,
          avoidOverwrite: false,
          onTransitionsComputed: (ov) => transitionOverlaps = ov,
          onProgress: (val) {
            if (mounted && myTaskToken == _activeTaskToken) {
              setState(() {
                _progress = (val * 0.45).clamp(0.0, 0.45);
                _statusMessage =
                    'Rendering ${sortedClips.length} clips + transitions (${(val * 100).round()}%)...';
              });
            }
          },
        );
        if (ioRange != null) {
          effectiveRangeStart = ioRange.start;
          effectiveRangeEnd = ioRange.end;
          final mappedStart = FFmpegService.mapTimeThroughTransitionOverlaps(
              effectiveRangeStart, transitionOverlaps);
          final mappedEnd = FFmpegService.mapTimeThroughTransitionOverlaps(
              effectiveRangeEnd, transitionOverlaps);
          baseTrimStartOverride = mappedStart.clamp(0.0, 99999.0).toDouble();
          baseDurOverride =
              (mappedEnd - mappedStart).clamp(0.1, 99999.0).toDouble();
        } else {
          baseDurOverride = null;
          baseTrimStartOverride = 0.0;
        }
        if (mounted && myTaskToken == _activeTaskToken) {
          setState(() => _statusMessage = 'Finalizing Export ($resLabel)...');
        }
      } else if (ioRange != null) {
        // Single V1 clip with Mark In -> Mark Out Work Area Range!
        final clipOvStart = math.max(activeClip.startSec, ioRange.start);
        final clipOvEnd = math.min(activeClip.endSec, ioRange.end);
        effectiveRangeStart = clipOvStart;
        effectiveRangeEnd = clipOvEnd;
        final sp = activeClip.speed > 0.05 ? activeClip.speed : 1.0;
        baseTrimStartOverride = activeClip.trimStartSec +
            ((effectiveRangeStart - activeClip.startSec) * sp);
        baseDurOverride =
            (effectiveRangeEnd - effectiveRangeStart).clamp(0.1, 99999.0).toDouble();
      }

      // Build range-shifted AND xfade-overlap-compensated copies of layers, captions, styles & keyframes
      List<TimelineLayer> exportLayers = activeLayers;
      Map<String, LayerStyle> exportLayerStyles = _layerStyles;
      List<CaptionItem> exportCaptions = _captions;
      List<CaptionTrackData> exportExtraTracks = _extraCaptionTracks;
      // In multi-clip mode, each clip's own effects were already baked per-clip in mergeWithTransition!
      AdvancedEffectsData? exportClipFx = isMultiClip ? null : activeFx;

      final needsTimeRemap =
          effectiveRangeEnd != null || transitionOverlaps.isNotEmpty;
      if (needsTimeRemap) {
        final rStart = effectiveRangeEnd != null ? effectiveRangeStart : 0.0;
        final rEnd = effectiveRangeEnd ?? 359999.0;
        final mappedRangeOrigin = FFmpegService.mapTimeThroughTransitionOverlaps(
            rStart, transitionOverlaps);
        double mapOutTime(double timelineSec) =>
            (FFmpegService.mapTimeThroughTransitionOverlaps(
                        timelineSec, transitionOverlaps) -
                    mappedRangeOrigin)
                .clamp(0.0, 359999.0)
                .toDouble();

        final stamp = DateTime.now().microsecondsSinceEpoch;

        // 1. Remap V2+ visual & A2+ audio layers cleanly without mutating live timeline
        final shiftedLayers = <TimelineLayer>[];
        final shiftedStyles = <String, LayerStyle>{..._layerStyles};
        for (int i = 0; i < activeLayers.length; i++) {
          final l = activeLayers[i];
          if (l.endSec <= rStart + 0.02 || l.startSec >= rEnd - 0.02) continue;
          final clippedStart = math.max(l.startSec, rStart);
          final clippedEnd = math.min(l.endSec, rEnd);
          if (clippedEnd - clippedStart < 0.05) continue;

          final outStart = mapOutTime(clippedStart);
          final outEnd =
              math.max(outStart + 0.05, mapOutTime(clippedEnd)).toDouble();

          final tmpId = 'exp_rng_${stamp}_$i';
          tempExportIds.add(tmpId);
          final shifted = l.type == 'adjustment'
              ? AdjustmentLayer(
                  id: tmpId,
                  name: l.name,
                  startSec: outStart,
                  endSec: outEnd,
                  isVisible: l.isVisible,
                  trackLane: l.trackLane,
                  adjustmentBrightness: l.adjustmentBrightness,
                  adjustmentContrast: l.adjustmentContrast,
                  adjustmentSaturation: l.adjustmentSaturation,
                  adjustmentBlur: l.adjustmentBlur,
                  adjustmentGrain: l.adjustmentGrain,
                  adjustmentOpacity: l.adjustmentOpacity,
                )
              : TimelineLayer(
                  id: tmpId,
                  type: l.type,
                  name: l.name,
                  content: l.content,
                  startSec: outStart,
                  endSec: outEnd,
                  position: l.position,
                  xPos: l.xPos,
                  yPos: l.yPos,
                  size: l.size,
                  color: l.color,
                  fontPath: l.fontPath,
                  isVisible: l.isVisible,
                  align: l.align,
                  textCase: l.textCase,
                  letterSpacing: l.letterSpacing,
                  lineSpacing: l.lineSpacing,
                  bgOpacity: l.bgOpacity,
                  isBold: l.isBold,
                  trackLane: l.trackLane,
                  adjustmentBrightness: l.adjustmentBrightness,
                  adjustmentContrast: l.adjustmentContrast,
                  adjustmentSaturation: l.adjustmentSaturation,
                  adjustmentBlur: l.adjustmentBlur,
                  adjustmentGrain: l.adjustmentGrain,
                  adjustmentOpacity: l.adjustmentOpacity,
                );
          if (l.type == 'audio' || l.type == 'video') {
            shifted.sourceOffsetSec =
                (l.sourceOffsetSec + (clippedStart - l.startSec))
                    .clamp(0.0, 99999.0)
                    .toDouble();
            shifted.sourceDurationSec = l.sourceDurationSec;
          }
          shiftedStyles[tmpId] = (_layerStyles[l.id] ?? LayerStyle()).copy();
          _copyEffectsShifted(l.id, tmpId, outStart - clippedStart);
          shiftedLayers.add(shifted);
        }
        exportLayers = shiftedLayers;
        exportLayerStyles = shiftedStyles;

        // 2. Remap C1 + extra caption tracks
        List<CaptionItem> clipCapList(List<CaptionItem> src) {
          final outCaps = <CaptionItem>[];
          for (final c in src) {
            if (c.endSec <= rStart + 0.02 || c.startSec >= rEnd - 0.02) {
              continue;
            }
            final ns = mapOutTime(math.max(c.startSec, rStart));
            final ne = math
                .max(ns + 0.05, mapOutTime(math.min(c.endSec, rEnd)))
                .toDouble();
            outCaps.add(CaptionItem(
              id: c.id,
              startSec: ns,
              endSec: ne,
              text: c.text,
            ));
          }
          return outCaps;
        }

        exportCaptions = clipCapList(_captions);
        exportExtraTracks = _extraCaptionTracks.map((t) {
          final copyTrack = t.copy();
          copyTrack.captions
            ..clear()
            ..addAll(clipCapList(t.captions));
          return copyTrack;
        }).toList();

        // 3. Shift V1 clipEffects keyframes (single-clip mode only)
        if (!isMultiClip && activeFx != null && activeFx.keyframes.isNotEmpty) {
          final tmpClipFxId = 'exp_clipfx_$stamp';
          tempExportIds.add(tmpClipFxId);
          _copyEffectsShifted(activeClip.id, tmpClipFxId, -rStart);
          exportClipFx = EffectsStore.of(tmpClipFxId);
        }
      }

      // Always write final exported MP4 to user's output folder (or source clip's folder), NEVER inside tempStitchDir!
      final refClipForDir = firstSortedClip ?? activeClip;
      final exportDir =
          FFmpegService.customOutputDir ?? p.dirname(refClipForDir.path);
      final seqSafeName = _activeSequenceName
          .trim()
          .replaceAll(RegExp(r'[^\w\-]+'), '_')
          .replaceAll(RegExp(r'_+'), '_');
      final exportBase = isMultiClip && seqSafeName.isNotEmpty
          ? seqSafeName
          : p.basenameWithoutExtension(refClipForDir.path);
      final exportRatioTag = chosenRatio != 'auto'
          ? '_${chosenRatio.replaceAll(':', 'x')}'
          : '';
      final exportRangeSuffix = effectiveRangeEnd != null ? '_range' : '';
      final exportResTag = targetHeight != null
          ? '_timeline$exportRangeSuffix${exportRatioTag}_${targetHeight}p'
          : '_timeline$exportRangeSuffix$exportRatioTag';
      final finalExportPath = FFmpegService.uniqueOutputPath(
        p.join(exportDir, '$exportBase$exportResTag.mp4'),
        avoidOverwrite: true,
      );

      final out = await FFmpegService.exportTimeline(
        baseVideoPath,
        exportLayers,
        layerStyles: exportLayerStyles,
        captions: exportCaptions,
        captionStyle: _captionStyle,
        extraCaptionTracks: exportExtraTracks,
        autoDucking: _autoDucking,
        targetHeight: targetHeight,
        aspectRatioMode: chosenRatio,
        aspectFitMode: chosenFit,
        baseClipDurationSec: baseDurOverride,
        baseClipTrimStartSec: baseTrimStartOverride,
        baseClipSpeed: baseSpeedOverride,
        baseClipStartOffsetSec: baseStartOffsetOverride,
        baseClipScale: isMultiClip ? 1.0 : activeClip.scale,
        baseClipRotation: isMultiClip ? 0.0 : activeClip.rotation,
        baseClipOpacity: isMultiClip ? 1.0 : activeClip.opacity,
        baseAudioMuted:
            !isMultiClip && (!activeClip.hasAudio || activeClip.isAudioMuted),
        baseAudioVolume: isMultiClip ? 1.0 : activeClip.volume,
        baseAudioFadeInSec: isMultiClip ? 0.0 : activeClip.fadeInSec,
        baseAudioFadeOutSec: isMultiClip ? 0.0 : activeClip.fadeOutSec,
        clipEffects: exportClipFx,
        brightness: _brightness,
        contrast: _contrast,
        saturation: _saturation,
        warmth: _colorWarmth,
        vignette: _colorVignette,
        sharpen: _colorSharpen,
        lutPath: _customLutPath,
        lutIntensity: _lutIntensity,
        cinematicBars: _cinematicBarsEnabled,
        cinematicBarHeight: _cinematicBarsRatio,
        cinematicBarFocus: _cinematicBarsFocus,
        filmGrain: _filmGrain,
        softGlow: _softGlow,
        rgbSplit: _rgbSplit,
        activeVideoEffect: _activeVideoEffect,
        videoEffectIntensity: _videoEffectIntensity,
        fadeInSec: _fadeInSec,
        fadeOutSec: _fadeOutSec,
        fadeColor: _fadeColor,
        customOutputPath: finalExportPath,
        avoidOverwrite: true,
        onStatus: (msg) {
          if (mounted && myTaskToken == _activeTaskToken) {
            setState(() => _statusMessage = msg);
          }
        },
        onProgress: (val) {
          if (!mounted || myTaskToken != _activeTaskToken) return;
          final totalP =
              isMultiClip ? (0.45 + val * 0.55).clamp(0.45, 1.0) : val;
          onJobProgress?.call(totalP);
          final etaStr = _formatEtaString(totalP, expWatch);
          setState(() {
            _progress = totalP;
            if (val > 0.14 || !_statusMessage.startsWith('Preparing Color Emoji')) {
              _statusMessage =
                  '${queuePrefix}Exporting ($resLabel) ${(totalP * 100).round()}%$etaStr';
            }
          });
        },
      );
      if (!mounted) return out;
      setState(() {
        _hasExportedSinceLastEdit = true;
        _lastOutputPath = out;
        _statusMessage = '${queuePrefix}Exported ($resLabel): ${p.basename(out)}';
        _showStatusCard = true;
      });
      if (cleanupAutoDocAssets && _autoDocWorkspacePaths.isNotEmpty) {
        await _cleanupAutoDocAfterExport(out);
      }
      return out;
    } catch (e) {
      if (FFmpegService.isCancelRequested) {
        _setStatus('Export cancelled.');
      } else {
        _setStatus('Error: $e');
      }
      return null;
    } finally {
      expWatch.stop();
      if (_exportStopwatch == expWatch) _exportStopwatch = null;
      for (final tmpId in tempExportIds) {
        TimelineLayer.savedTrackLanes.remove(tmpId);
        TimelineLayer.savedSourceOffsets.remove(tmpId);
        TimelineLayer.savedSourceDurations.remove(tmpId);
      }
      try {
        if (tempStitchDir != null && tempStitchDir.existsSync()) {
          tempStitchDir.deleteSync(recursive: true);
        }
      } catch (_) {}
      if (swappedFromProxies && _proxyModeEnabled) {
        for (final c in _clips) {
          final prx = _proxyPathByClipId[c.id];
          if (prx != null && File(prx).existsSync()) {
            c.path = prx;
          }
        }
      }
      if (mounted && myTaskToken == _activeTaskToken) {
        setState(() {
          _isProcessing = false;
          _isCancellingTask = false;
        });
        _syncSpinner();
      }
    }
  }

  Future<void> _runTool(
    Future<String> Function(String path, void Function(double) onProg)
        singleTask,
    String label,
  ) async {
    if (_isProcessing) return;
    final active = _activePreviewClip;
    final targets = _batchMode
        ? _videoPaths.where((pth) => File(pth).existsSync()).toList()
        : (active != null && File(active.path).existsSync()
            ? [active.path]
            : const <String>[]);
    if (targets.isEmpty) {
      _setStatus('No valid video clip available for $label.');
      return;
    }

    FFmpegService.resetCancelFlag();
    final int myTaskToken = ++_activeTaskToken;
    setState(() {
      _isProcessing = true;
      _isCancellingTask = false;
      _showStatusCard = true;
      _progress = 0.0;
      _statusMessage = '$label started...';
    });
    _syncSpinner();
    try {
      final outputs = await FFmpegService.runBatch(
        targets,
        (path) => singleTask(path, (val) {
          if (mounted && myTaskToken == _activeTaskToken) {
            setState(() => _progress = val);
          }
        }),
        onProgress: (current, total, fileName) {
          if (mounted && myTaskToken == _activeTaskToken) {
            setState(() {
              _progress = 0.0;
              _statusMessage = '$label ($current/$total): $fileName';
            });
          }
        },
      );
      if (mounted && outputs.isNotEmpty) {
        setState(() {
          _lastOutputPath = outputs.last;
          _statusMessage = 'Done! Saved: ${p.basename(outputs.last)}';
          _showStatusCard = true;
        });
      }
    } catch (e) {
      if (FFmpegService.isCancelRequested) {
        _setStatus('$label cancelled.');
      } else {
        _setStatus('Error: $e');
      }
    } finally {
      if (mounted && myTaskToken == _activeTaskToken) {
        setState(() {
          _isProcessing = false;
          _isCancellingTask = false;
        });
        _syncSpinner();
      }
    }
  }

  String get _defaultTransitionPrefsPath {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = p.join(appData, 'FFmpegStudioPro');
    Directory(dir).createSync(recursive: true);
    return p.join(dir, 'default_transition.json');
  }

  void _loadDefaultTransitionPrefs() {
    try {
      final f = File(_defaultTransitionPrefsPath);
      if (!f.existsSync()) return;
      final decoded = jsonDecode(f.readAsStringSync(encoding: utf8));
      if (decoded is! Map) return;
      final savedId = decoded['transitionId']?.toString().trim();
      final savedDur = decoded['durationSec'];
      final validId =
          (savedId != null && savedId.isNotEmpty && savedId != 'none')
              ? savedId
              : 'dissolve';
      final validDur = (savedDur is num)
          ? savedDur.toDouble().clamp(0.3, 3.0).toDouble()
          : 1.0;
      _defaultTransitionId = validId;
      _defaultTransitionDuration = validDur;
      _selectedTransition = validId;
      _transitionDuration = validDur;
    } catch (_) {}
  }

  void _saveDefaultTransitionPrefs({
    required String transitionId,
    required double durationSec,
    String? displayName,
  }) {
    final cleanId =
        (transitionId.isEmpty || transitionId == 'none') ? 'dissolve' : transitionId;
    final cleanDur = durationSec.clamp(0.3, 3.0).toDouble();
    setState(() {
      _defaultTransitionId = cleanId;
      _defaultTransitionDuration = cleanDur;
      _selectedTransition = cleanId;
      _transitionDuration = cleanDur;
      final keyLabel = ShortcutRegistry.labelFor('apply_default_transition');
      final niceKey = keyLabel.isNotEmpty ? keyLabel : 'Ctrl + D';
      _statusMessage =
          'Saved Default Transition ($niceKey): "${displayName ?? cleanId}" (${cleanDur.toStringAsFixed(1)}s) — Remembered after restart!';
      _showStatusCard = true;
    });
    try {
      File(_defaultTransitionPrefsPath).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'transitionId': cleanId,
          'durationSec': double.parse(cleanDur.toStringAsFixed(2)),
        }),
        encoding: utf8,
      );
    } catch (_) {}
  }

  /// Premiere Pro-Style Ctrl+D: Applies your saved Default Transition (`_defaultTransitionId`
  /// & `_defaultTransitionDuration`) cleanly between 2+ selected clips on V1, OR at the cut
  /// seam nearest the Playhead / selected clip!
  void _applyDefaultTransitionShortcut() {
    if (_isProcessing) return;
    final keyLabel = ShortcutRegistry.labelFor('apply_default_transition');
    final niceKey = keyLabel.isNotEmpty ? keyLabel : 'Ctrl + D';
    if (_clips.length < 2) {
      _setStatus(
        'Add at least 2 clips on V1 Timeline to apply Default Transition ($niceKey).',
      );
      return;
    }

    final sorted = List<VideoClipItem>.from(_clips)
      ..sort((a, b) => a.startSec.compareTo(b.startSec));
    final trId = (_defaultTransitionId.isEmpty || _defaultTransitionId == 'none')
        ? 'dissolve'
        : _defaultTransitionId;
    final dur = _defaultTransitionDuration.clamp(0.3, 3.0).toDouble();

    final multiClipIds = _timelineController.selectedClipIds.toSet();
    final targetCuts = <int>[];

    // 1. If 2+ clips are selected on Timeline -> apply to every cut between those selected clips!
    if (multiClipIds.length >= 2) {
      for (int i = 0; i < sorted.length - 1; i++) {
        if (multiClipIds.contains(sorted[i].id) &&
            multiClipIds.contains(sorted[i + 1].id)) {
          targetCuts.add(i);
        }
      }
    }

    // 2. Otherwise check if Playhead is near any cut seam (within 2.5s)
    if (targetCuts.isEmpty) {
      int bestIdx = -1;
      double bestDist = 2.5;
      for (int i = 0; i < sorted.length - 1; i++) {
        final seam = (sorted[i].endSec + sorted[i + 1].startSec) / 2.0;
        final d = (_currentSec - seam).abs();
        if (d <= bestDist) {
          bestDist = d;
          bestIdx = i;
        }
      }
      if (bestIdx != -1) {
        targetCuts.add(bestIdx);
      }
    }

    // 3. Otherwise if a single V1 clip is selected -> apply right after it (or before it if last)
    if (targetCuts.isEmpty && _selectedClipId != null) {
      final selIdx = sorted.indexWhere((c) => c.id == _selectedClipId);
      if (selIdx != -1) {
        targetCuts.add(
          selIdx < sorted.length - 1 ? selIdx : (sorted.length - 2),
        );
      }
    }

    // 4. Fallback: pick the cut seam closest to current Playhead
    if (targetCuts.isEmpty) {
      int closestIdx = 0;
      double minDist = double.infinity;
      for (int i = 0; i < sorted.length - 1; i++) {
        final seam = (sorted[i].endSec + sorted[i + 1].startSec) / 2.0;
        final d = (_currentSec - seam).abs();
        if (d < minDist) {
          minDist = d;
          closestIdx = i;
        }
      }
      targetCuts.add(closestIdx);
    }

    _pushHistory();
    setState(() {
      for (final cutIdx in targetCuts) {
        final leftClipId = sorted[cutIdx].id;
        _cutTransitionsByClipId[leftClipId] = trId;
        _cutDurationsByClipId[leftClipId] = dur;
        _selectedCutClipId = leftClipId;
      }
      final cutDesc = targetCuts.length == 1
          ? 'Cut ${targetCuts.first + 1}↔${targetCuts.first + 2}'
          : '${targetCuts.length} Cuts';
      _statusMessage =
          'Applied Default Transition "$trId" (${dur.toStringAsFixed(1)}s) on $cutDesc ($niceKey)';
      _showStatusCard = true;
    });
  }

  /// Triggered by Ctrl+Shift+G (or custom shortcut): 1-Click Remove Green Screen on selected V1/V2 video
  void _triggerRemoveGreenScreenShortcut() {
    if (_isAnyBusy) return;
    final selLayer = _selectedLayer;
    if (selLayer != null && selLayer.type == 'video') {
      _handleRemoveVideoGreenScreen(selLayer.content, targetLayer: selLayer);
      return;
    }
    if (selLayer != null && selLayer.type == 'image') {
      _handleRemoveImageBackground(selLayer.content, targetLayer: selLayer);
      return;
    }
    final selClip = _selectedClip;
    if (selClip != null && !_isImageClip(selClip)) {
      _handleRemoveVideoGreenScreen(selClip.path, targetClip: selClip);
      return;
    }
    _setStatus(
      'Select any Video Clip (V1 or V2) first to 1-Click Remove Green Screen.',
    );
  }

  Future<void> _runMerge({bool withTransition = false}) async {
    if (_isProcessing || _clips.length < 2) return;
    final sortedClips = List<VideoClipItem>.from(_clips)
      ..sort((a, b) => a.startSec.compareTo(b.startSec));
    final sortedPaths = sortedClips
        .map((c) => ProjectRecoveryService.resolveOriginalForExport(c.path))
        .toList();
    final cutCount = math.max(0, sortedClips.length - 1);
    final hasAnyAssigned = _cutTransitionsByClipId.values
        .any((v) => v.isNotEmpty && v != 'none');
    final cutTransList = withTransition && cutCount > 0
        ? [
            for (int i = 0; i < cutCount; i++)
              hasAnyAssigned
                  ? (_cutTransitionsByClipId[sortedClips[i].id] ?? 'none')
                  : _selectedTransition
          ]
        : null;
    final cutDurList = withTransition && cutCount > 0
        ? [
            for (int i = 0; i < cutCount; i++)
              _cutDurationsByClipId[sortedClips[i].id] ?? _transitionDuration
          ]
        : null;
    final activeTrCount = cutTransList == null
        ? 0
        : cutTransList.where((t) => t != 'none').length;

    FFmpegService.resetCancelFlag();
    final int myTaskToken = ++_activeTaskToken;
    setState(() {
      _isProcessing = true;
      _isCancellingTask = false;
      _showStatusCard = true;
      _progress = 0.0;
      _statusMessage = withTransition
          ? 'Rendering ${sortedClips.length} clips with $activeTrCount transition(s)...'
          : 'Merging ${sortedClips.length} videos...';
    });
    _syncSpinner();
    try {
      final clipStarts = sortedClips.map((c) => c.startSec).toList();
      final clipDurs = sortedClips.map((c) => c.durationSec).toList();
      final clipTrims = sortedClips.map((c) => c.trimStartSec).toList();
      final clipSpeeds = sortedClips.map((c) => c.speed).toList();
      final clipVolumes = sortedClips.map((c) => c.volume).toList();
      final clipMuted =
          sortedClips.map((c) => !c.hasAudio || c.isAudioMuted).toList();
      final output = withTransition
          ? await FFmpegService.mergeWithTransition(
              sortedPaths,
              transition: _selectedTransition,
              duration: _transitionDuration,
              perCutTransitions: cutTransList,
              perCutDurations: cutDurList,
              clipStartSecs: clipStarts,
              clipDurations: clipDurs,
              clipTrimStarts: clipTrims,
              clipSpeeds: clipSpeeds,
              clipVolumes: clipVolumes,
              clipEffectsList:
                  sortedClips.map((c) => EffectsStore.of(c.id)).toList(),
              clipAudioMuted: clipMuted,
              onProgress: (val) {
                if (mounted && myTaskToken == _activeTaskToken) {
                  setState(() => _progress = val);
                }
              },
            )
          : await FFmpegService.mergeVideos(
              sortedPaths,
              clipStartSecs: clipStarts,
              clipDurations: clipDurs,
              clipTrimStarts: clipTrims,
              clipSpeeds: clipSpeeds,
              clipVolumes: clipVolumes,
              clipAudioMuted: clipMuted,
              onProgress: (val) {
                if (mounted && myTaskToken == _activeTaskToken) {
                  setState(() => _progress = val);
                }
              },
            );
      if (!mounted) return;
      _addFileToMediaPool(output);
      setState(() {
        _lastOutputPath = output;
        _statusMessage =
            'Done! Saved & added to Resources: ${p.basename(output)}';
        _showStatusCard = true;
      });
    } catch (e) {
      if (FFmpegService.isCancelRequested) {
        _setStatus('Merge cancelled.');
      } else {
        _setStatus('Error: $e');
      }
    } finally {
      if (mounted && myTaskToken == _activeTaskToken) {
        setState(() {
          _isProcessing = false;
          _isCancellingTask = false;
        });
        _syncSpinner();
      }
    }
  }

  String get _customColorPresetsFilePath {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = p.join(appData, 'FFmpegStudioPro');
    Directory(dir).createSync(recursive: true);
    return p.join(dir, 'custom_color_presets.json');
  }

  void _loadCustomColorPresets() {
    try {
      final f = File(_customColorPresetsFilePath);
      if (!f.existsSync()) return;
      final decoded = jsonDecode(f.readAsStringSync(encoding: utf8));
      if (decoded is List) {
        final loaded = <_CustomColorGradePreset>[];
        for (final item in decoded) {
          if (item is Map) {
            loaded.add(_CustomColorGradePreset.fromJson(
              Map<String, dynamic>.from(item),
            ));
          }
        }
        if (mounted) {
          setState(() {
            _customColorPresets
              ..clear()
              ..addAll(loaded);
          });
        } else {
          _customColorPresets
            ..clear()
            ..addAll(loaded);
        }
      }
    } catch (_) {}
  }

  void _persistCustomColorPresets() {
    try {
      final f = File(_customColorPresetsFilePath);
      f.writeAsStringSync(
        const JsonEncoder.withIndent('  ')
            .convert(_customColorPresets.map((e) => e.toJson()).toList()),
        encoding: utf8,
      );
    } catch (_) {}
  }

  Future<void> _showSaveCustomColorPresetDialog() async {
    if (_isAnyBusy) return;
    final nameCtrl = TextEditingController(
      text: 'My Grade ${_customColorPresets.length + 1}',
    );
    final savedName = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioTheme.current.bgPanel,
        title: const Row(
          children: [
            Icon(Icons.bookmark_add_rounded,
                size: 17, color: Color(0xFF06B6D4)),
            SizedBox(width: 7),
            Text('Save Custom Color Grade Preset',
                style: TextStyle(fontSize: 13)),
          ],
        ),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: StudioTheme.current.bgInput,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: Colors.white.withAlpha(20)),
                ),
                child: Text(
                  'Bright: ${_brightness.toStringAsFixed(2)} • Contrast: ${_contrast.toStringAsFixed(2)} • Sat: ${_saturation.toStringAsFixed(2)}\n'
                  'Warmth: ${(_colorWarmth * 100).round()}% • Vignette: ${(_colorVignette * 100).round()}% • Sharpen: ${_colorSharpen.toStringAsFixed(2)}\n'
                  'Film FX: Grain ${(_filmGrain * 100).round()}% • Glow ${(_softGlow * 100).round()}% • RGB ${(_rgbSplit * 100).round()}%\n'
                  'LUT: ${_customLutPath != null ? "${p.basename(_customLutPath!)} (${(_lutIntensity * 100).round()}%)" : "None"}',
                  style: const TextStyle(
                    fontSize: 11.0,
                    color: Colors.white70,
                    height: 1.4,
                    fontFamily: 'Consolas',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameCtrl,
                autofocus: true,
                style: const TextStyle(fontSize: 12),
                decoration: const InputDecoration(
                  labelText: 'Grade Name (e.g. Channel Look, Dark Mystery)',
                  isDense: true,
                ),
                onSubmitted: (v) {
                  final clean = v.trim();
                  if (clean.isNotEmpty) Navigator.pop(ctx, clean);
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              final clean = nameCtrl.text.trim();
              if (clean.isEmpty) return;
              Navigator.pop(ctx, clean);
            },
            icon: const Icon(Icons.save_rounded, size: 14),
            label: const Text('Save Grade'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (savedName == null || savedName.isEmpty || !mounted) return;

    final existingIdx = _customColorPresets.indexWhere(
      (p) => p.name.toLowerCase() == savedName.toLowerCase(),
    );
    late String presetId;
    final item = _CustomColorGradePreset(
      id: existingIdx != -1
          ? _customColorPresets[existingIdx].id
          : 'cgrade_${DateTime.now().microsecondsSinceEpoch}',
      name: savedName,
      brightness: _brightness,
      contrast: _contrast,
      saturation: _saturation,
      warmth: _colorWarmth,
      vignette: _colorVignette,
      sharpen: _colorSharpen,
      filmGrain: _filmGrain,
      softGlow: _softGlow,
      rgbSplit: _rgbSplit,
      lutPath: _customLutPath,
      builtInLutId: _selectedBuiltInLutId,
      lutIntensity: _lutIntensity,
    );
    presetId = item.id;

    setState(() {
      if (existingIdx != -1) {
        _customColorPresets[existingIdx] = item;
      } else {
        _customColorPresets.add(item);
      }
      _activeCustomColorPresetId = presetId;
      _statusMessage = 'Saved Custom Color Grade: "$savedName"';
      _showStatusCard = true;
    });
    _persistCustomColorPresets();
  }

  Future<void> _applyCustomColorPreset(_CustomColorGradePreset pr) async {
    if (_isProcessing) return;
    String? resolvedLut = pr.lutPath;
    if (pr.builtInLutId != null && pr.builtInLutId!.isNotEmpty) {
      try {
        resolvedLut = await FFmpegService.ensureBuiltInLutFile(pr.builtInLutId!);
      } catch (_) {}
    }
    List<double>? mat;
    if (resolvedLut != null &&
        resolvedLut.isNotEmpty &&
        File(resolvedLut).existsSync()) {
      mat = await FFmpegService.parseCubeLutPreviewMatrix(resolvedLut);
    } else {
      resolvedLut = null;
    }
    if (!mounted) return;
    _pushHistory();
    setState(() {
      _activeCustomColorPresetId = pr.id;
      _selectedColorPreset = 'Default (Reset)';
      _brightness = pr.brightness;
      _contrast = pr.contrast;
      _saturation = pr.saturation;
      _colorWarmth = pr.warmth;
      _colorVignette = pr.vignette;
      _colorSharpen = pr.sharpen;
      _filmGrain = pr.filmGrain;
      _softGlow = pr.softGlow;
      _rgbSplit = pr.rgbSplit;
      _customLutPath = resolvedLut;
      _selectedBuiltInLutId = pr.builtInLutId;
      _activeLutPreviewMatrix = mat;
      _lutIntensity = pr.lutIntensity;
      _colorBeforeAfter = false;
      _statusMessage = 'Applied Custom Grade "${pr.name}" (Live Preview + Export Ready)';
      _showStatusCard = true;
    });
  }

  void _deleteCustomColorPreset(_CustomColorGradePreset pr) {
    setState(() {
      _customColorPresets.removeWhere((e) => e.id == pr.id);
      if (_activeCustomColorPresetId == pr.id) {
        _activeCustomColorPresetId = null;
      }
      _statusMessage = 'Deleted Custom Grade "${pr.name}"';
    });
    _persistCustomColorPresets();
  }

  Future<void> _handleApplyRetentionPunchZoom() async {
    final activeClip = _activePreviewClip;
    if (activeClip == null || _isAnyBusy) return;
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.05;
      _statusMessage =
          'Applying Auto Retention Punch-In (${_punchZoomIntervalSec.round()}s • +${_punchZoomPercent.round()}%)...';
    });
    _syncSpinner();
    try {
      final out = await FFmpegService.applyRetentionPunchZoom(
        activeClip.path,
        intervalSec: _punchZoomIntervalSec,
        zoomPercent: _punchZoomPercent,
        smooth: _punchZoomSmooth,
        onProgress: (v) {
          if (mounted) setState(() => _progress = v);
        },
      );
      if (!mounted) return;
      _addFileToMediaPool(out);
      setState(() {
        _lastOutputPath = out;
        _statusMessage = 'Retention Punch-In applied: ${p.basename(out)} (Original kept in Resources • Ctrl+Z Undo)';
        _showStatusCard = true;
      });
      await _replaceClipInTimeline(activeClip, out, autoPlay: true);
    } catch (e) {
      if (mounted) _setStatus('Retention Punch-In Error: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  Future<void> _runAutoDynamicEdit() async {
    if (_isAnyBusy) return;
    var transcript = List<CaptionItem>.from(_captions);
    if (transcript.isEmpty) {
      transcript = await _ensureTranscriptForAutoBRoll();
    }
    final highlights = RetentionEditorService.analyze(transcript);
    if (!mounted) return;
    if (highlights.isEmpty) {
      _setStatus('Auto Dynamic Edit needs captions with strong phrases or key facts.');
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF111827),
        title: const Text('Auto Dynamic Edit'),
        content: Text(
          'Found ${highlights.length} high-impact moments. '
          'Add smooth punch-in zooms, synthesized transition SFX, and up to '
          '${math.min(4, highlights.length)} relevant stock B-roll overlays?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.auto_awesome_rounded),
            label: const Text('Build Dynamic Edit'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isProcessing = true;
      _progress = 0.02;
      _showStatusCard = true;
      _statusMessage = 'Adding highlight zooms and SFX...';
    });
    _syncSpinner();

    final addedBrolls = <({TimelineLayer layer, String title})>[];
    final addedSfx = <TimelineLayer>[];
    AutoDocWorkspace? workspace;
    try {
      _pushHistory();
      for (final highlight in highlights) {
        final matchingClips = _clips
            .where((clip) =>
                highlight.startSec < clip.endSec &&
                highlight.endSec > clip.startSec)
            .toList();
        if (matchingClips.isEmpty) continue;
        final targetClip = matchingClips.first;
        final effects = EffectsStore.of(targetClip.id);
        final start =
            math.max(highlight.startSec, targetClip.startSec).toDouble();
        final zoomAt =
            math.min(start + 0.22, targetClip.endSec - 0.05).toDouble();
        final releaseAt =
            math.min(start + 1.55, targetClip.endSec - 0.01).toDouble();
        final restoreAt =
            math.min(releaseAt + 0.24, targetClip.endSec).toDouble();
        if (restoreAt <= zoomAt ||
            effects.keyframes.any((point) =>
                (point.timeSec - start).abs() < 0.08 ||
                (point.timeSec - zoomAt).abs() < 0.08)) {
          continue;
        }
        for (final point in [
          KeyframePoint(
            timeSec: start,
            scale: targetClip.scale,
            rotation: targetClip.rotation,
            xPos: targetClip.xPos,
            yPos: targetClip.yPos,
            opacity: targetClip.opacity,
            blur: effects.blurStrength,
            easingType: 'ease_out',
          ),
          KeyframePoint(
            timeSec: zoomAt,
            scale: targetClip.scale * 1.16,
            rotation: targetClip.rotation,
            xPos: targetClip.xPos,
            yPos: targetClip.yPos,
            opacity: targetClip.opacity,
            blur: effects.blurStrength,
            easingType: 'ease_out',
          ),
          KeyframePoint(
            timeSec: releaseAt,
            scale: targetClip.scale * 1.16,
            rotation: targetClip.rotation,
            xPos: targetClip.xPos,
            yPos: targetClip.yPos,
            opacity: targetClip.opacity,
            blur: effects.blurStrength,
            easingType: 'ease_in',
          ),
          KeyframePoint(
            timeSec: restoreAt,
            scale: targetClip.scale,
            rotation: targetClip.rotation,
            xPos: targetClip.xPos,
            yPos: targetClip.yPos,
            opacity: targetClip.opacity,
            blur: effects.blurStrength,
          ),
        ]) {
          effects.keyframes.removeWhere(
              (existing) => (existing.timeSec - point.timeSec).abs() < 0.04);
          effects.keyframes.add(point);
        }
        effects.keyframes.sort((a, b) => a.timeSec.compareTo(b.timeSec));
      }

      final jobWorkspace = await AutoDocWorkspace.create();
      workspace = jobWorkspace;
      final router = MultiSourceStockRouter(workspace: jobWorkspace);
      final brollCount = math.min(4, highlights.length).toInt();
      for (int i = 0; i < brollCount; i++) {
        final highlight = highlights[i];
        if (mounted) {
          setState(() {
            _progress = 0.08 + (i / brollCount) * 0.52;
            _statusMessage =
                'Finding B-roll ${i + 1} of $brollCount: ${highlight.keywords}...';
          });
        }
        try {
          final duration =
              (highlight.endSec - highlight.startSec).clamp(2.0, 8.0).toDouble();
          final asset = await router.findSceneMedia(
            sceneNumber: i + 1,
            keywords: highlight.keywords,
            durationSec: duration,
          );
          if (asset == null || !File(asset.path).existsSync()) continue;
          final layer = TimelineLayer(
            id: 'retention_broll_${DateTime.now().microsecondsSinceEpoch}_$i',
            type: 'video',
            name: 'Auto B-Roll: ${highlight.keywords}',
            content: asset.path,
            startSec: highlight.startSec,
            endSec: highlight.startSec + duration,
            trackLane: 12,
            size: 500,
          );
          _layers.add(layer);
          _layerStyles[layer.id] = LayerStyle();
          _addFileToMediaPool(asset.path);
          addedBrolls.add((layer: layer, title: highlight.keywords));
        } catch (_) {
          // A failed stock lookup should not prevent local zoom and SFX edits.
        }
      }

      for (int i = 0; i < highlights.length; i++) {
        final highlight = highlights[i];
        try {
          final isWhoosh = i.isEven;
          final sfx = await SfxService.generateInstantSynthSfx(
            presetId: isWhoosh ? 'whoosh' : 'pop',
            durationSec: isWhoosh ? 0.7 : 0.25,
          );
          final targetPath = p.join(
            jobWorkspace.voiceoverPath,
            'highlight_${(i + 1).toString().padLeft(3, '0')}_${p.basename(sfx)}',
          );
          await File(sfx).copy(targetPath);
          final layer = TimelineLayer(
            id: 'retention_sfx_${DateTime.now().microsecondsSinceEpoch}_$i',
            type: 'audio',
            name: 'Auto ${isWhoosh ? 'Whoosh' : 'Pop'} SFX',
            content: targetPath,
            startSec: highlight.startSec,
            endSec: highlight.startSec + (isWhoosh ? 0.7 : 0.25),
            position: 'a2',
            trackLane: 12,
          );
          _layers.add(layer);
          addedSfx.add(layer);
        } catch (_) {
          // Synthesized SFX are optional; retain zooms and any B-roll already added.
        }
      }

      if (addedBrolls.isNotEmpty || addedSfx.isNotEmpty) {
        _autoDocWorkspacePaths.add(jobWorkspace.root.path);
      } else {
        await jobWorkspace.root.delete(recursive: true);
      }
      if (!mounted) return;
      setState(() {
        if (addedBrolls.isNotEmpty) {
          _selectedLayerId = addedBrolls.first.layer.id;
          _selectedClipId = null;
          _selectedCaptionId = null;
        }
        _progress = 1.0;
        _statusMessage =
            'Auto Dynamic Edit added ${highlights.length} highlight zooms, '
            '${addedSfx.length} SFX clips, and ${addedBrolls.length} B-roll overlays.';
      });
      _syncPreviewAfterTimelineEdit();
    } catch (e) {
      if (workspace != null &&
          addedBrolls.isEmpty &&
          addedSfx.isEmpty &&
          workspace.root.existsSync()) {
        try {
          await workspace.root.delete(recursive: true);
        } catch (_) {}
      }
      if (mounted) _setStatus('Auto Dynamic Edit failed: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  double _computeLiveFadeOpacity() {
    final dur = _clips.isNotEmpty
        ? _playableTimelineEndSec
        : (_totalDur.inMilliseconds / 1000.0);
    if (dur <= 0.1) return 0.0;
    double fadeOp = 0.0;
    if (_fadeInSec > 0.05 && _currentSec < _fadeInSec) {
      fadeOp = math.max(fadeOp, (1.0 - (_currentSec / _fadeInSec)).clamp(0.0, 1.0));
    }
    if (_fadeOutSec > 0.05 && dur > _fadeOutSec && _currentSec > (dur - _fadeOutSec)) {
      fadeOp = math.max(
        fadeOp,
        ((_currentSec - (dur - _fadeOutSec)) / _fadeOutSec).clamp(0.0, 1.0),
      );
    }
    return fadeOp;
  }

  Future<void> _handleAutoColorEnhance() async {
    final activeClip = _activePreviewClip;
    if (activeClip == null || _isAnyBusy || _isAutoAnalyzingColor) return;
    setState(() {
      _isAutoAnalyzingColor = true;
      _statusMessage = 'Analyzing clip exposure, contrast, saturation & white balance...';
      _showStatusCard = true;
    });
    try {
      final res = await FFmpegService.analyzeAutoColorGrade(activeClip.path);
      if (!mounted) return;
      _pushHistory();
      setState(() {
        _selectedColorPreset = 'Default (Reset)';
        _brightness = res.brightness;
        _contrast = res.contrast;
        _saturation = res.saturation;
        _colorWarmth = res.warmth;
        _colorSharpen = res.sharpen;
        _colorBeforeAfter = false;
        _autoColorDiagnosis = res.summary;
        _statusMessage = 'Auto Color Enhanced! ${res.summary} (Preview updated live)';
        _showStatusCard = true;
      });
    } catch (e) {
      if (mounted) _setStatus('Auto Color Enhance Error: $e');
    } finally {
      if (mounted) setState(() => _isAutoAnalyzingColor = false);
    }
  }

  Future<void> _handlePickCustomLut() async {
    if (_isProcessing) return;
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import Custom Color LUT (.cube / .3dl)',
      type: FileType.custom,
      allowedExtensions: ['cube', '3dl'],
    );
    if (res == null || res.files.single.path == null) return;
    final lut = res.files.single.path!;
    final mat = await FFmpegService.parseCubeLutPreviewMatrix(lut);
    if (!mounted) return;
    setState(() {
      _customLutPath = lut;
      _selectedBuiltInLutId = null;
      _activeLutPreviewMatrix = mat;
      _colorBeforeAfter = false;
      _statusMessage = mat != null
          ? 'Live LUT Preview Active: ${p.basename(lut)} (Auto-included in Export!)'
          : 'Loaded LUT: ${p.basename(lut)} (Auto-included in Export!)';
      _showStatusCard = true;
    });
  }

  Future<void> _handleSelectBuiltInLut(String lutId, String lutName) async {
    if (_isProcessing) return;
    if (_selectedBuiltInLutId == lutId) {
      setState(() {
        _selectedBuiltInLutId = null;
        _customLutPath = null;
        _activeLutPreviewMatrix = null;
        _statusMessage = 'Cleared built-in LUT.';
      });
      return;
    }
    try {
      final path = await FFmpegService.ensureBuiltInLutFile(lutId);
      final mat = await FFmpegService.parseCubeLutPreviewMatrix(path);
      if (!mounted) return;
      setState(() {
        _selectedBuiltInLutId = lutId;
        _customLutPath = path;
        _activeLutPreviewMatrix = mat;
        _colorBeforeAfter = false;
        _statusMessage =
            'Live LUT Preview: "$lutName" • Adjust Strength & hit Export when ready!';
        _showStatusCard = true;
      });
    } catch (e) {
      if (mounted) _setStatus('LUT Error: $e');
    }
  }

  Future<void> _handleApplyKenBurnsZoom() async {
    if (_isAnyBusy) return;
    final imgLayer = _activeKenBurnsImageLayer;
    final activeClip = _activePreviewClip;
    if (imgLayer == null && activeClip == null) return;

    // 1. IMAGE KEN BURNS (Turns any static Image Layer into a smooth 30fps animated MP4 clip!)
    if (imgLayer != null) {
      final targetDur =
          (imgLayer.endSec - imgLayer.startSec).clamp(1.0, 60.0).toDouble();
      final canvas = FFmpegService.resolveTargetCanvas(
        1080,
        _aspectRatioMode == 'auto' ? '16:9' : _aspectRatioMode,
      );
      final outW = canvas?.width ?? 1920;
      final outH = canvas?.height ?? 1080;

      setState(() {
        _isProcessing = true;
        _showStatusCard = true;
        _progress = 0.05;
        _statusMessage =
            'Animating Image "${imgLayer.name}" ($_kenBurnsMode • ${targetDur.toStringAsFixed(1)}s)...';
      });
      _syncSpinner();
      try {
        final out = await FFmpegService.applyKenBurnsToImage(
          imgLayer.content,
          durationSec: targetDur,
          mode: _kenBurnsMode,
          zoomPercent: _kenBurnsAmount,
          width: outW,
          height: outH,
          fps: 30,
          onProgress: (v) {
            if (mounted) setState(() => _progress = v);
          },
        );
        if (!mounted) return;
        _addFileToMediaPool(out);

        // Remove the static Image layer and place/replace the animated Ken Burns MP4 on V1!
        final singleBlackClip =
            (_clips.length == 1 && _isBlackVideoClip(_clips.first))
                ? _clips.first
                : null;
        final imgStart = imgLayer.startSec;

        _pushHistory();
        setState(() {
          _layers.removeWhere((l) => l.id == imgLayer.id);
          _layerStyles.remove(imgLayer.id);
          if (_selectedLayerId == imgLayer.id) _selectedLayerId = null;
          _lastOutputPath = out;
          _statusMessage =
              'Image Ken Burns Ready (${targetDur.toStringAsFixed(1)}s): ${p.basename(out)} (Ctrl+Z Undo)';
          _showStatusCard = true;
        });

        if (singleBlackClip != null) {
          await _replaceClipInTimeline(singleBlackClip, out, autoPlay: true);
        } else {
          final probedDur = await ClipService.probeDurationSec(out);
          final newClip = VideoClipItem(
            id: 'kbimg_${DateTime.now().microsecondsSinceEpoch}',
            path: out,
            name: p.basename(out),
            startSec: _clips.isEmpty
                ? imgStart
                : _clips.fold<double>(
                    0.0, (m, c) => c.endSec > m ? c.endSec : m),
            durationSec: probedDur,
            sourceDurationSec: probedDur,
            hasAudio: false,
            isAudioLinked: false,
          );
          setState(() {
            _clips.add(newClip);
            _selectedClipId = newClip.id;
            _playingClipId = newClip.id;
            _selectedClipTarget = 'video';
            _currentPos =
                Duration(milliseconds: (newClip.startSec * 1000).round());
          });
          await _loadPreview(out, autoPlay: true, clipId: newClip.id);
        }
      } catch (e) {
        if (mounted) _setStatus('Image Ken Burns Error: $e');
      } finally {
        if (mounted) {
          setState(() => _isProcessing = false);
          _syncSpinner();
        }
      }
      return;
    }

    // 2. V1 IMAGE CLIP OR VIDEO CLIP KEN BURNS!
    if (activeClip == null) return;
    if (_isBlackVideoClip(activeClip)) {
      _setStatus(
        'Select an Image or real Video clip first — Ken Burns on a blank Black Video stays black!',
      );
      return;
    }
    final isV1Img = _isImageClip(activeClip);
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.05;
      _statusMessage = isV1Img
          ? 'Animating V1 Image "${activeClip.name}" ($_kenBurnsMode • ${activeClip.durationSec.toStringAsFixed(1)}s)...'
          : 'Applying Ken Burns ($_kenBurnsMode • ${_kenBurnsAmount.round()}%)...';
    });
    _syncSpinner();
    try {
      final String out;
      if (isV1Img) {
        final canvas = FFmpegService.resolveTargetCanvas(
          1080,
          _aspectRatioMode == 'auto' ? '16:9' : _aspectRatioMode,
        );
        out = await FFmpegService.applyKenBurnsToImage(
          activeClip.path,
          durationSec: activeClip.durationSec.clamp(1.0, 60.0).toDouble(),
          mode: _kenBurnsMode,
          zoomPercent: _kenBurnsAmount,
          width: canvas?.width ?? 1920,
          height: canvas?.height ?? 1080,
          fps: 30,
          onProgress: (v) {
            if (mounted) setState(() => _progress = v);
          },
        );
      } else {
        out = await FFmpegService.applyKenBurnsZoom(
          activeClip.path,
          mode: _kenBurnsMode,
          zoomPercent: _kenBurnsAmount,
          onProgress: (v) {
            if (mounted) setState(() => _progress = v);
          },
        );
      }
      if (!mounted) return;
      _addFileToMediaPool(out);
      setState(() {
        _lastOutputPath = out;
        _statusMessage =
            'Ken Burns Zoom applied: ${p.basename(out)} (Original kept in Resources • Ctrl+Z Undo)';
        _showStatusCard = true;
      });
      await _replaceClipInTimeline(activeClip, out, autoPlay: true);
    } catch (e) {
      if (mounted) _setStatus('Ken Burns Error: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  Future<void> _handleInsertFreezeFrame() async {
    final activeClip = _activePreviewClip;
    if (activeClip == null || _isAnyBusy) return;
    final sp = activeClip.speed > 0.05 ? activeClip.speed : 1.0;
    final atSec = (((_currentSec - activeClip.startSec) * sp) +
            activeClip.trimStartSec)
        .clamp(0.1, math.max<double>(0.2, activeClip.sourceDurationSec - 0.1))
        .toDouble();
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.08;
      _statusMessage =
          'Inserting ${_freezeHoldSec.toStringAsFixed(1)}s Freeze Frame at ${atSec.toStringAsFixed(1)}s...';
    });
    _syncSpinner();
    try {
      final out = await FFmpegService.insertFreezeFrame(
        activeClip.path,
        atSec: atSec,
        holdDurationSec: _freezeHoldSec,
        onProgress: (v) {
          if (mounted) setState(() => _progress = v);
        },
      );
      if (!mounted) return;
      _addFileToMediaPool(out);
      setState(() {
        _lastOutputPath = out;
        _statusMessage =
            'Freeze Frame (${_freezeHoldSec.toStringAsFixed(1)}s) inserted at ${atSec.toStringAsFixed(1)}s: ${p.basename(out)} (Ctrl+Z Undo)';
        _showStatusCard = true;
      });
      await _replaceClipInTimeline(activeClip, out, autoPlay: true);
    } catch (e) {
      if (mounted) _setStatus('Freeze Frame Error: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  Future<void> _handleAutoRemoveSilence() async {
    final activeClip = _activePreviewClip;
    if (activeClip == null || _isAnyBusy) return;
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.05;
      _statusMessage = 'Detecting silent pauses in ${activeClip.name}...';
    });
    _syncSpinner();
    try {
      final res = await FFmpegService.removeSilenceJumpCut(
        activeClip.path,
        noiseDb: _silenceThresholdDb,
        minSilenceSec: _silenceMinDurSec,
        onProgress: (v) {
          if (mounted) {
            setState(() {
              _progress = v;
              _statusMessage = v < 0.28
                  ? 'Scanning audio for silence...'
                  : 'Jump-cutting silent pauses (${(v * 100).round()}%)...';
            });
          }
        },
      );
      if (!mounted) return;
      _addFileToMediaPool(res.outputPath);
      setState(() {
        _lastOutputPath = res.outputPath;
        _statusMessage =
            'Jump-Cut Done! Removed ${res.cutsRemoved} pause(s) • Saved ${res.secondsSaved.toStringAsFixed(1)}s (${p.basename(res.outputPath)} • Ctrl+Z Undo)';
        _showStatusCard = true;
      });
      await _replaceClipInTimeline(activeClip, res.outputPath, autoPlay: true);
    } catch (e) {
      if (mounted) _setStatus('Auto Jump-Cut: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  void _handleCancelActiveAiTask() {
    FFmpegService.cancelActiveTask();
    AiToolsService.cancelActiveTask();
    HyperFramesService.cancelActiveTask();
    SfxService.cancelActiveTask();
    OfflineAiService.cancelActiveTask();
    StockVideoService.cancelDownload();
    ProStudioService.cancelActiveTask();
    AudioStudioService.cancelActiveTask();
    AudioStudioService.stopMicRecording();
    AudioCueAnalyzerService.cancelActiveTask();
    AgentRouterService.cancelActiveTask();
    StyleTrainerService.cancelActiveTask();
    SelfFrameOverlayService.cancelActiveTask();
    BatchGuardService.cancelGuardWait();
    PollinationsImageService.cancelActiveTask();
    FreeImageProviderService.cancelActiveTask();
    DocumentaryMotionService.cancelActiveTask();
    OnlineAiVideoService.cancelActiveGeneration();
    StudioFontManager.cancelFontDownload();
    if (_isCancellingTask) {
      // Force-clear UI only if user clicks Cancel a second time
      _activeTaskToken++;
      setState(() {
        _isCancellingTask = false;
        _isDownloadingFonts = false;
        _isCaptioning = false;
        _isProcessing = false;
        _progress = 0.0;
        _statusMessage = 'Task cancelled.';
        _showStatusCard = true;
      });
      _syncSpinner();
      return;
    }
    setState(() {
      _isCancellingTask = true;
      _statusMessage = 'Cancelling active task...';
      _showStatusCard = true;
    });
    // Safety fallback if a third-party task doesn't invoke finally within 2.5s
    final cancelSnapToken = _activeTaskToken;
    Future.delayed(const Duration(milliseconds: 2500), () {
      if (!mounted || !_isCancellingTask || cancelSnapToken != _activeTaskToken) {
        return;
      }
      if (!FFmpegService.isTaskRunning) {
        setState(() {
          _isCancellingTask = false;
          _isDownloadingFonts = false;
          _isCaptioning = false;
          _isProcessing = false;
          _progress = 0.0;
          _statusMessage = 'Task cancelled.';
        });
        _syncSpinner();
      }
    });
  }

  Future<void> _handleDownloadWhisperModelOnly() async {
    if (_isAnyBusy) return;
    setState(() {
      _isCaptioning = true;
      _showStatusCard = true;
      _progress = 0.02;
      _statusMessage = 'Downloading Whisper $_whisperModel model...';
    });
    _syncSpinner();
    try {
      await AiToolsService.downloadWhisperModel(
        _whisperModel,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusMessage = msg;
              _progress = prog;
            });
          }
        },
      );
      if (mounted) {
        _setStatus('Whisper $_whisperModel model ready offline!');
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        _setStatus('Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isCaptioning = false);
        _syncSpinner();
      }
    }
  }

  Future<void> _handleGenerateCaptionsToTrack() async {
    final activeClip = _activePreviewClip;
    final activeVid = activeClip?.path;
    if (activeClip == null || activeVid == null || _isAnyBusy) return;
    setState(() {
      _isCaptioning = true;
      _showStatusCard = true;
      _progress = 0.05;
      _statusMessage =
          'Starting fast whisper.cpp ($_whisperModel) for "${activeClip.name}"...';
    });
    _syncSpinner();
    try {
      final deferEmojisAfterChunk = _autoEmojis && _maxWordsPerCaption > 0;
      final trRes = await AudioCueAnalyzerService.transcribeWithAudioCues(
        activeVid,
        language: _whisperLang,
        modelSize: _whisperModel,
        burnIntoVideo: false,
        maxWordsPerCaption: 0,
        includeEmojis: _autoEmojis && !deferEmojisAfterChunk,
        clipOffsetSec: activeClip.startSec,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusMessage = msg;
              _progress = prog;
            });
          }
        },
      );
      final srtPath = trRes.srtPath;
      final loaded = await AiToolsService.loadCaptionsFromSrt(srtPath);
      if (mounted) {
        // Offset newly generated captions to the selected clip's timeline position
        final clipStart = activeClip.startSec;
        final clipEnd = activeClip.endSec;
        for (final cap in loaded) {
          cap.startSec += clipStart;
          cap.endSec += clipStart;
          if (_clips.length > 1 && cap.endSec > clipEnd) {
            cap.endSec = clipEnd;
          }
        }
        final validLoaded =
            loaded.where((c) => c.endSec > c.startSec + 0.05).toList();

        List<CaptionItem> chunkedNew =
            _rechunkCaptionsList(validLoaded, _maxWordsPerCaption);

        // Apply Smart Context Emojis onto the FINAL split lines (1 emoji per line!)
        if (_autoEmojis && chunkedNew.isNotEmpty) {
          if (deferEmojisAfterChunk) {
            final emoRes = await AiToolsService.addSmartEmojisToExistingCaptions(
              chunkedNew,
              languageCode: _whisperLang,
              density: _autoEmojiDensity,
              onProgress: (msg, prog) {
                if (mounted) {
                  setState(() {
                    _statusMessage = msg;
                    _progress = (0.92 + prog * 0.07).clamp(0.92, 0.99);
                  });
                }
              },
            );
            if (!mounted) return;
            if (emoRes.success && emoRes.captions.isNotEmpty) {
              chunkedNew = emoRes.captions;
            } else {
              AiToolsService.applySmartEmojisToCaptions(
                chunkedNew,
                density: _autoEmojiDensity,
              );
            }
          } else if (_autoEmojiDensity == 'every') {
            AiToolsService.applySmartEmojisToCaptions(
              chunkedNew,
              density: _autoEmojiDensity,
            );
          }
        }

        _pushHistory();
        setState(() {
          _activeSrtPath = srtPath;
          _lastOutputPath = srtPath;

          // Non-destructive partial regeneration on both raw base & chunked C1 captions:
          final keptRawOutside = _rawCaptions.where((existing) {
            final mid = (existing.startSec + existing.endSec) / 2.0;
            return mid < (clipStart - 0.05) || mid > (clipEnd + 0.05);
          }).toList();

          _rawCaptions
            ..clear()
            ..addAll(keptRawOutside)
            ..addAll(validLoaded.map((c) => c.copy()))
            ..sort((a, b) => a.startSec.compareTo(b.startSec));

          final keptOutside = _captions.where((existing) {
            final mid = (existing.startSec + existing.endSec) / 2.0;
            return mid < (clipStart - 0.05) || mid > (clipEnd + 0.05);
          }).toList();

          _captions
            ..clear()
            ..addAll(keptOutside)
            ..addAll(chunkedNew)
            ..sort((a, b) => a.startSec.compareTo(b.startSec));
          _captionListRev++;

          _selectedCaptionId =
              chunkedNew.isNotEmpty ? chunkedNew.first.id : null;
          _captionStyle.isVisible = true;
          _captionStyle.isRtl = AiToolsService.isRtlLanguage(_whisperLang);
          final reportSuffix = AiToolsService.lastCaptionReport.isNotEmpty
              ? ' • ${AiToolsService.lastCaptionReport}'
              : '';
          _statusMessage = keptOutside.isNotEmpty
              ? 'Updated ${chunkedNew.length} captions$reportSuffix'
              : 'Added ${chunkedNew.length} captions$reportSuffix';
          _showStatusCard = true;
        });
        await AiToolsService.saveCaptionsToSrt(srtPath, _captions);
        await _syncCaptionFontPreview();
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        _setStatus('Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isCaptioning = false);
        _syncSpinner();
      }
    }
  }

  Future<void> _handleFixC1WithGemini() async {
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final targetCaps = extra?.captions ?? _captions;
    final targetRaw = extra?.rawCaptions ?? _rawCaptions;
    final targetLang = extra?.languageCode ?? _whisperLang;
    final targetStyle = extra?.style ?? _captionStyle;
    if (targetCaps.isEmpty || _isAnyBusy) return;

    final typedKey = _geminiKeyController.text.trim();
    if (typedKey.isNotEmpty) {
      AiToolsService.geminiApiKey = typedKey;
      AiToolsService.saveGeminiSettings();
    }

    if (AiToolsService.geminiApiKey.trim().isEmpty) {
      setState(() {
        _geminiProofread = true;
        AiToolsService.enableGeminiProofread = true;
        _statusMessage =
            'Gemini API key is empty — paste your AIza... key first.';
        _showStatusCard = true;
      });
      return;
    }

    setState(() {
      _isCaptioning = true;
      _showStatusCard = true;
      _progress = 0.12;
      _statusMessage =
          'Fixing ${targetCaps.length} $tid captions with Gemini (No Whisper)...';
    });
    _syncSpinner();

    try {
      // If a single video clip starts at 0s, pass it so Gemini hears the actual speaker audio!
      String? audioSourcePath;
      if (_clips.length == 1 &&
          _clips.first.startSec.abs() < 0.15 &&
          File(_clips.first.path).existsSync()) {
        audioSourcePath = _clips.first.path;
      }

      final prevSelectedIdx = _selectedCaptionId == null
          ? -1
          : targetCaps.indexWhere((c) => c.id == _selectedCaptionId);

      final res = await AiToolsService.fixExistingCaptionsWithGemini(
        targetCaps,
        languageCode: targetLang,
        videoPath: audioSourcePath,
        includeEmojis: _autoEmojis,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusMessage = msg;
              _progress = prog;
            });
          }
        },
      );

      if (!mounted) return;

      if (res.success) {
        _pushHistory();
        setState(() {
          targetCaps
            ..clear()
            ..addAll(res.captions);
          targetRaw
            ..clear()
            ..addAll(_buildRawBaseCaptions(res.captions));
          _captionListRev++;
          if (prevSelectedIdx >= 0 && prevSelectedIdx < targetCaps.length) {
            _selectedCaptionId = targetCaps[prevSelectedIdx].id;
          } else if (targetCaps.isNotEmpty) {
            _selectedCaptionId = targetCaps.first.id;
          }
          targetStyle.isVisible = true;
          targetStyle.isRtl = AiToolsService.isRtlLanguage(targetLang);
          _statusMessage =
              'Fixed ${targetCaps.length} $tid captions • ${res.report}';
          _showStatusCard = true;
        });
        final saveSrt = extra != null ? extra.srtPath : _activeSrtPath;
        if (saveSrt != null) {
          try {
            await AiToolsService.saveCaptionsToSrt(saveSrt, targetCaps);
          } catch (_) {}
        }
      } else if (!AiToolsService.isCancelRequested) {
        _setStatus(res.report);
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        _setStatus('Gemini Fix Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isCaptioning = false);
        _syncSpinner();
      }
    }
  }

  /// 1-Click Context Emojis (Kalakar.io style) on existing captions (C1/C2/C3) — Offline or Gemini AI!
  Future<void> _handleAddEmojisToActiveTrack() async {
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final targetCaps = extra?.captions ?? _captions;
    final targetRaw = extra?.rawCaptions ?? _rawCaptions;
    final targetLang = extra?.languageCode ?? _whisperLang;
    if (targetCaps.isEmpty || _isAnyBusy) return;

    final typedKey = _geminiKeyController.text.trim();
    if (typedKey.isNotEmpty) {
      AiToolsService.geminiApiKey = typedKey;
      AiToolsService.saveGeminiSettings();
    }

    final willUseGemini =
        _geminiProofread && AiToolsService.geminiApiKey.trim().isNotEmpty;
    setState(() {
      _isCaptioning = true;
      _showStatusCard = true;
      _progress = 0.15;
      _statusMessage = willUseGemini
          ? 'Adding Gemini Smart Emojis to $tid (${targetCaps.length} lines)...'
          : 'Adding Smart Context Emojis to $tid (${targetCaps.length} lines)...';
    });
    _syncSpinner();

    try {
      final res = await AiToolsService.addSmartEmojisToExistingCaptions(
        targetCaps,
        languageCode: targetLang,
        density: _autoEmojiDensity,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusMessage = msg;
              _progress = prog;
            });
          }
        },
      );
      if (!mounted) return;
      if (res.success) {
        _pushHistory();
        setState(() {
          targetCaps
            ..clear()
            ..addAll(res.captions);
          targetRaw
            ..clear()
            ..addAll(_buildRawBaseCaptions(res.captions));
          _captionListRev++;
          _statusMessage = '$tid: ${res.report} (Ctrl+Z Undo)';
          _showStatusCard = true;
        });
        final saveSrt = extra != null ? extra.srtPath : _activeSrtPath;
        if (saveSrt != null) {
          AiToolsService.saveCaptionsToSrt(saveSrt, targetCaps)
              .catchError((_) {});
        }
      } else if (!AiToolsService.isCancelRequested) {
        _setStatus(res.report);
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        _setStatus('Auto Emoji Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isCaptioning = false);
        _syncSpinner();
      }
    }
  }

  /// 1-Click Cleanly Strips All Emojis from active caption track (Ctrl+Z Undo)
  void _handleStripEmojisFromActiveTrack() {
    if (_isAnyBusy) return;
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final targetCaps = extra?.captions ?? _captions;
    final targetRaw = extra?.rawCaptions ?? _rawCaptions;
    if (targetCaps.isEmpty) return;

    int removedLines = 0;
    for (final c in targetCaps) {
      if (AiToolsService.hasAnyEmoji(c.text)) removedLines++;
    }
    if (removedLines == 0) {
      _setStatus('No emojis found on $tid track.');
      return;
    }

    _pushHistory();
    setState(() {
      for (final c in targetCaps) {
        c.text = AiToolsService.stripEmojisFromLine(c.text);
      }
      for (final rc in targetRaw) {
        rc.text = AiToolsService.stripEmojisFromLine(rc.text);
      }
      _captionListRev++;
      _statusMessage =
          'Removed emojis from $removedLines line(s) on $tid (Ctrl+Z Undo)';
      _showStatusCard = true;
    });
    final saveSrt = extra != null ? extra.srtPath : _activeSrtPath;
    if (saveSrt != null) {
      AiToolsService.saveCaptionsToSrt(saveSrt, targetCaps).catchError((_) {});
    }
  }

  String _captionExportBaseName(String trackId) {
    final vidPath = _activePreviewClip?.path;
    final base = (vidPath != null && vidPath.isNotEmpty)
        ? p.basenameWithoutExtension(vidPath)
        : 'captions';
    return '${base}_${trackId.toLowerCase()}';
  }

  String _formatSecToVttTime(double sec) {
    final safe = sec.clamp(0.0, 359999.0);
    final totalMs = (safe * 1000).round();
    final hours = totalMs ~/ 3600000;
    final mins = (totalMs % 3600000) ~/ 60000;
    final secs = (totalMs % 60000) ~/ 1000;
    final ms = totalMs % 1000;
    return '${hours.toString().padLeft(2, '0')}:'
        '${mins.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')}.'
        '${ms.toString().padLeft(3, '0')}';
  }

  String _formatShortCaptionTime(double sec) {
    final totalSec = sec.clamp(0.0, 359999.0).floor();
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  String _buildWebVttContent(List<CaptionItem> list) {
    final sorted = list.map((c) => c.copy()).toList()
      ..sort((a, b) => a.startSec.compareTo(b.startSec));
    final buf = StringBuffer('WEBVTT\n\n');
    int cueNum = 1;
    for (final cap in sorted) {
      final cleanText = cap.text.trim();
      if (cleanText.isEmpty) continue;
      final start = _formatSecToVttTime(cap.startSec);
      final end = _formatSecToVttTime(
        cap.endSec > cap.startSec + 0.02 ? cap.endSec : cap.startSec + 0.5,
      );
      buf.writeln('${cueNum++}');
      buf.writeln('$start --> $end');
      buf.writeln(cleanText);
      buf.writeln();
    }
    return buf.toString();
  }

  String _buildCleanTranscriptContent(
    List<CaptionItem> list, {
    bool includeTimestamps = false,
  }) {
    final sorted = list.map((c) => c.copy()).toList()
      ..sort((a, b) => a.startSec.compareTo(b.startSec));
    final nonEmpty = sorted.where((c) => c.text.trim().isNotEmpty).toList();
    if (nonEmpty.isEmpty) return '';

    if (includeTimestamps) {
      final buf = StringBuffer();
      for (final cap in nonEmpty) {
        final cleanLine = cap.text
            .replaceAll('\r\n', '\n')
            .replaceAll('\n', ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        buf.writeln('[${_formatShortCaptionTime(cap.startSec)}] $cleanLine');
      }
      return buf.toString().trimRight();
    }

    // Group continuous speech into natural paragraphs (new paragraph on pause > 1.8s)
    final paragraphs = <String>[];
    final curPara = StringBuffer();
    double? prevEnd;
    for (final cap in nonEmpty) {
      final chunk = cap.text
          .replaceAll('\r\n', '\n')
          .replaceAll('\n', ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (chunk.isEmpty) continue;
      if (prevEnd != null &&
          (cap.startSec - prevEnd) > 1.8 &&
          curPara.isNotEmpty) {
        paragraphs.add(curPara.toString().trim());
        curPara.clear();
      }
      if (curPara.isNotEmpty) curPara.write(' ');
      curPara.write(chunk);
      prevEnd = cap.endSec;
    }
    if (curPara.isNotEmpty) {
      paragraphs.add(curPara.toString().trim());
    }
    return paragraphs.join('\n\n');
  }

  Future<void> _handleSaveC1ToSrt({bool forceSaveAs = false}) async {
    final tid = _activeCaptionTrackId;
    final extra = _activeExtraCaptionTrack;
    final list = extra?.captions ?? _captions;
    if (list.isEmpty) return;
    final workingPath = extra != null ? extra.srtPath : _activeSrtPath;
    String? targetPath = forceSaveAs
        ? null
        : (ProjectRecoveryService.resolveOriginalSrtPath(workingPath) ??
            workingPath);
    if (targetPath == null) {
      final chosen = await FilePicker.platform.saveFile(
        dialogTitle: 'Export $tid Captions as .SRT',
        fileName: '${_captionExportBaseName(tid)}.srt',
        type: FileType.custom,
        allowedExtensions: ['srt'],
      );
      if (chosen == null) return;
      targetPath =
          chosen.toLowerCase().endsWith('.srt') ? chosen : '$chosen.srt';
    }
    await AiToolsService.saveCaptionsToSrt(targetPath, list);
    if (workingPath != null && workingPath != targetPath) {
      await AiToolsService.saveCaptionsToSrt(workingPath, list)
          .catchError((_) {});
    }
    if (!mounted) return;
    setState(() {
      _lastOutputPath = targetPath;
      _statusMessage = 'Saved $tid SRT: ${p.basename(targetPath!)}';
      _showStatusCard = true;
    });
  }

  Future<void> _handleSaveCaptionsToVtt() async {
    final tid = _activeCaptionTrackId;
    final list = _editingCaptions;
    if (list.isEmpty) return;
    final chosen = await FilePicker.platform.saveFile(
      dialogTitle: 'Export $tid Captions as WebVTT (.VTT)',
      fileName: '${_captionExportBaseName(tid)}.vtt',
      type: FileType.custom,
      allowedExtensions: ['vtt'],
    );
    if (chosen == null) return;
    final targetPath =
        chosen.toLowerCase().endsWith('.vtt') ? chosen : '$chosen.vtt';
    final vttText = _buildWebVttContent(list);
    await File(targetPath).writeAsString(vttText, encoding: utf8);
    if (!mounted) return;
    setState(() {
      _lastOutputPath = targetPath;
      _statusMessage = 'Exported $tid WebVTT: ${p.basename(targetPath)}';
      _showStatusCard = true;
    });
  }

  Future<void> _handleSaveCaptionsToTxt({bool includeTimestamps = false}) async {
    final tid = _activeCaptionTrackId;
    final list = _editingCaptions;
    if (list.isEmpty) return;
    final suffix = includeTimestamps ? 'timestamped' : 'transcript';
    final chosen = await FilePicker.platform.saveFile(
      dialogTitle: includeTimestamps
          ? 'Export $tid Timestamped Transcript (.TXT)'
          : 'Export $tid Clean Transcript (.TXT)',
      fileName: '${_captionExportBaseName(tid)}_$suffix.txt',
      type: FileType.custom,
      allowedExtensions: ['txt'],
    );
    if (chosen == null) return;
    final targetPath =
        chosen.toLowerCase().endsWith('.txt') ? chosen : '$chosen.txt';
    final txt = _buildCleanTranscriptContent(
      list,
      includeTimestamps: includeTimestamps,
    );
    await File(targetPath).writeAsString(txt, encoding: utf8);
    if (!mounted) return;
    setState(() {
      _lastOutputPath = targetPath;
      _statusMessage =
          'Exported $tid ${includeTimestamps ? "Timestamped " : ""}Transcript: ${p.basename(targetPath)}';
      _showStatusCard = true;
    });
  }

  Future<void> _handleCopyCaptionsTranscript({
    bool includeTimestamps = false,
    bool asWebVtt = false,
  }) async {
    final tid = _activeCaptionTrackId;
    final list = _editingCaptions;
    if (list.isEmpty) return;

    final String content;
    final String label;
    if (asWebVtt) {
      content = _buildWebVttContent(list);
      label = '$tid WebVTT (.vtt)';
    } else {
      content = _buildCleanTranscriptContent(
        list,
        includeTimestamps: includeTimestamps,
      );
      label = includeTimestamps
          ? '$tid timestamped transcript'
          : '$tid clean transcript';
    }
    if (content.trim().isEmpty) {
      _setStatus('No text available on $tid to copy.');
      return;
    }

    await Clipboard.setData(ClipboardData(text: content));
    if (!mounted) return;
    final words =
        content.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    setState(() {
      _copiedTranscriptJustNow = true;
      _statusMessage =
          'Copied $label to clipboard ($words words • ${content.length} chars)';
      _showStatusCard = true;
    });
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (mounted && _copiedTranscriptJustNow) {
        setState(() => _copiedTranscriptJustNow = false);
      }
    });
  }

  /// Exports ALL active caption tracks (C1/C2/C3) as .SRT + .VTT + .TXT into one folder in 1 click!
  Future<void> _handleExportAllCaptionTracksBundle() async {
    final allTracks = <({String id, List<CaptionItem> caps})>[
      if (_captions.isNotEmpty) (id: 'C1', caps: _captions),
      for (final t in _extraCaptionTracks)
        if (t.captions.isNotEmpty) (id: t.id, caps: t.captions),
    ];
    if (allTracks.isEmpty) return;

    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Select Folder to Export All Caption Files (.SRT + .VTT + .TXT)',
    );
    if (dir == null) return;

    int fileCount = 0;
    String? firstSaved;
    for (final tr in allTracks) {
      final base = _captionExportBaseName(tr.id);
      final srtPath = p.join(dir, '$base.srt');
      final vttPath = p.join(dir, '$base.vtt');
      final txtPath = p.join(dir, '${base}_transcript.txt');
      await AiToolsService.saveCaptionsToSrt(srtPath, tr.caps);
      await File(vttPath)
          .writeAsString(_buildWebVttContent(tr.caps), encoding: utf8);
      await File(txtPath).writeAsString(
          _buildCleanTranscriptContent(tr.caps), encoding: utf8);
      firstSaved ??= srtPath;
      fileCount += 3;
    }
    if (!mounted) return;
    setState(() {
      _lastOutputPath = firstSaved ?? dir;
      _statusMessage =
          'Exported $fileCount files (.SRT + .VTT + .TXT) for ${allTracks.map((t) => t.id).join("+")}!';
      _showStatusCard = true;
    });
  }


  String _formatYouTubeChapterTime(int totalSec, {required bool useHours}) {
    final safe = totalSec.clamp(0, 359999);
    final h = safe ~/ 3600;
    final m = (safe % 3600) ~/ 60;
    final s = safe % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return useHours ? '${two(h)}:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  /// Builds YouTube-ready chapter entries & formatted text from Timeline Markers
  ({
    List<({int sec, String timeStr, String title, TimelineMarker? marker})>
        entries,
    String text,
    bool startsAtZero,
    bool hasMinThree,
    bool hasShortGap,
    bool isYoutubeReady,
  }) _buildYouTubeChaptersData({
    bool? autoIntroOverride,
    bool? includeNotesOverride,
  }) {
    final autoIntro = autoIntroOverride ?? _ytChaptersAutoIntro;
    final includeNotes = includeNotesOverride ?? _ytChaptersIncludeNotes;

    if (_markers.isEmpty) {
      return (
        entries: const [],
        text: '',
        startsAtZero: false,
        hasMinThree: false,
        hasShortGap: false,
        isYoutubeReady: false,
      );
    }

    final sorted = List<TimelineMarker>.from(_markers)
      ..sort((a, b) => a.timeSec.compareTo(b.timeSec));

    final maxSec = math.max(
      sorted.last.timeSec.floor(),
      _totalDur.inSeconds,
    );
    final useHours = maxSec >= 3600;

    final entries =
        <({int sec, String timeStr, String title, TimelineMarker? marker})>[];

    final firstSec = sorted.first.timeSec.floor().clamp(0, 359999);
    if (autoIntro && firstSec > 0) {
      entries.add((
        sec: 0,
        timeStr: _formatYouTubeChapterTime(0, useHours: useHours),
        title: 'Intro',
        marker: null,
      ));
    }

    for (final mk in sorted) {
      final sec = mk.timeSec.floor().clamp(0, 359999);
      final cleanLabel =
          mk.label.trim().isEmpty ? 'Chapter' : mk.label.trim();
      final cleanNote = mk.note.trim().replaceAll(RegExp(r'\s+'), ' ');
      final fullTitle = (includeNotes && cleanNote.isNotEmpty)
          ? '$cleanLabel - $cleanNote'
          : cleanLabel;
      entries.add((
        sec: sec,
        timeStr: _formatYouTubeChapterTime(sec, useHours: useHours),
        title: fullTitle,
        marker: mk,
      ));
    }

    final startsAtZero = entries.isNotEmpty && entries.first.sec == 0;
    final hasMinThree = entries.length >= 3;
    bool hasShortGap = false;
    for (int i = 0; i + 1 < entries.length; i++) {
      if ((entries[i + 1].sec - entries[i].sec) < 10) {
        hasShortGap = true;
        break;
      }
    }

    final formatted =
        entries.map((e) => '${e.timeStr} ${e.title}').join('\n');

    return (
      entries: entries,
      text: formatted,
      startsAtZero: startsAtZero,
      hasMinThree: hasMinThree,
      hasShortGap: hasShortGap,
      isYoutubeReady: startsAtZero && hasMinThree && !hasShortGap,
    );
  }

  Future<void> _handleCopyYouTubeChapters({
    bool? autoIntroOverride,
    bool? includeNotesOverride,
  }) async {
    final data = _buildYouTubeChaptersData(
      autoIntroOverride: autoIntroOverride,
      includeNotesOverride: includeNotesOverride,
    );
    if (data.text.isEmpty) {
      _setStatus(
          'No Timeline Markers yet — press Shift+M or "+ Marker" to add chapter markers.');
      return;
    }
    await Clipboard.setData(ClipboardData(text: data.text));
    if (!mounted) return;
    setState(() {
      _copiedChaptersJustNow = true;
      _statusMessage =
          'Copied ${data.entries.length} YouTube Chapters to clipboard (ready to paste in Description!)';
      _showStatusCard = true;
    });
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (mounted && _copiedChaptersJustNow) {
        setState(() => _copiedChaptersJustNow = false);
      }
    });
  }

  Future<void> _handleExportYouTubeChaptersTxt({
    bool? autoIntroOverride,
    bool? includeNotesOverride,
  }) async {
    final data = _buildYouTubeChaptersData(
      autoIntroOverride: autoIntroOverride,
      includeNotesOverride: includeNotesOverride,
    );
    if (data.text.isEmpty) {
      _setStatus(
          'No Timeline Markers yet — add markers before exporting YouTube Chapters.');
      return;
    }

    final vidPath = _activePreviewClip?.path;
    final baseName = (vidPath != null && vidPath.isNotEmpty)
        ? p.basenameWithoutExtension(vidPath)
        : _activeSequenceName.replaceAll(RegExp(r'[^\w\-]+'), '_');

    final chosen = await FilePicker.platform.saveFile(
      dialogTitle: 'Export YouTube Chapters (.TXT)',
      fileName: '${baseName}_youtube_chapters.txt',
      type: FileType.custom,
      allowedExtensions: ['txt'],
    );
    if (chosen == null) return;
    final targetPath =
        chosen.toLowerCase().endsWith('.txt') ? chosen : '$chosen.txt';
    await File(targetPath).writeAsString('${data.text}\n', encoding: utf8);
    if (!mounted) return;
    setState(() {
      _lastOutputPath = targetPath;
      _statusMessage =
          'Exported ${data.entries.length} YouTube Chapters: ${p.basename(targetPath)}';
      _showStatusCard = true;
    });
  }

  Future<void> _showYouTubeChaptersDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final data = _buildYouTubeChaptersData();
          final statusCol = data.isYoutubeReady
              ? const Color(0xFF4ADE80)
              : const Color(0xFFFBBF24);
          final statusLabel = data.entries.isEmpty
              ? 'No Markers'
              : (data.isYoutubeReady
                  ? 'YouTube Ready ✓'
                  : (!data.startsAtZero
                      ? 'Enable Auto 00:00 Intro'
                      : (!data.hasMinThree
                          ? 'Need 3+ chapters for YT'
                          : 'Gap < 10s between chapters')));

          return AlertDialog(
            backgroundColor: StudioTheme.current.bgPanel,
            title: Row(
              children: [
                const Icon(Icons.bookmarks_rounded,
                    size: 17, color: Color(0xFFEF4444)),
                const SizedBox(width: 7),
                const Expanded(
                  child: Text('YouTube Chapters (Markers)',
                      style: TextStyle(fontSize: 13.5)),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: statusCol.withAlpha(32),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    statusLabel,
                    style: TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.bold,
                      color: statusCol,
                    ),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 390,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: StudioCompactToggle(
                          label: 'Auto 00:00 Intro',
                          value: _ytChaptersAutoIntro,
                          activeColor: const Color(0xFF22C55E),
                          boxed: true,
                          onChanged: (v) {
                            setState(() => _ytChaptersAutoIntro = v);
                            setDialogState(() {});
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: StudioCompactToggle(
                          label: 'Include Notes',
                          value: _ytChaptersIncludeNotes,
                          activeColor: const Color(0xFF06B6D4),
                          boxed: true,
                          onChanged: (v) {
                            setState(() => _ytChaptersIncludeNotes = v);
                            setDialogState(() {});
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    constraints:
                        const BoxConstraints(minHeight: 110, maxHeight: 240),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: StudioTheme.current.bgInput,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: Colors.white.withAlpha(20)),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        data.text.isEmpty
                            ? 'Add Timeline Markers (Shift+M) to generate YouTube Chapters automatically.'
                            : data.text,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontFamily: 'Consolas',
                          height: 1.5,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () {
                  final outDir = _outputFolder ??
                      (_activePreviewClip != null
                          ? p.dirname(_activePreviewClip!.path)
                          : (Platform.environment['USERPROFILE'] ??
                              Directory.systemTemp.path));
                  BatchGuardSettingsDialog.show(
                    context,
                    activeOutputDirectory: outDir,
                    protectedSourcePaths: {
                      for (final c in _clips) c.path,
                      for (final l in _layers)
                        if (l.content.isNotEmpty) l.content,
                      for (final m in _mediaPool) m.path,
                    },
                  );
                },
                icon: const Icon(Icons.shield_rounded,
                    size: 14, color: Color(0xFF22D3EE)),
                label: const Text('Guard Settings'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
              OutlinedButton.icon(
                onPressed: data.entries.isEmpty
                    ? null
                    : () async {
                        await _handleExportYouTubeChaptersTxt();
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                icon: const Icon(Icons.description_rounded, size: 13.5),
                label: const Text('Export .TXT'),
              ),
              ElevatedButton.icon(
                onPressed: data.entries.isEmpty
                    ? null
                    : () async {
                        await _handleCopyYouTubeChapters();
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF22C55E),
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.copy_rounded, size: 13.5),
                label: Text('Copy (${data.entries.length})'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Compact YouTube Chapters Generator Card inside the Text Tab
  Widget _buildYouTubeChaptersCard() {
    final data = _buildYouTubeChaptersData();
    final hasMarkers = _markers.isNotEmpty;
    final badgeCol = !hasMarkers
        ? Colors.white54
        : (data.isYoutubeReady
            ? const Color(0xFF4ADE80)
            : const Color(0xFFFBBF24));
    final badgeText = !hasMarkers
        ? '0 Markers'
        : (data.isYoutubeReady
            ? 'YT Ready ✓'
            : (!data.startsAtZero
                ? 'Need 00:00'
                : (!data.hasMinThree ? '${data.entries.length}/3 min' : '<10s gap')));

    Widget chipOpt({
      required String label,
      required bool active,
      required Color color,
      required VoidCallback onTap,
    }) {
      return InkWell(
        onTap: _isAnyBusy ? null : onTap,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 3),
          decoration: BoxDecoration(
            color: active ? color.withAlpha(32) : StudioTheme.current.bgInput,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: active ? color : StudioTheme.current.border,
              width: active ? 1.1 : 0.85,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.0,
              fontWeight: active ? FontWeight.bold : FontWeight.w500,
              color: active ? Colors.white : Colors.white60,
            ),
          ),
        ),
      );
    }

    return _buildToolCard(
      'YouTube Chapters (Markers)',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeCol.withAlpha(30),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: badgeCol.withAlpha(110), width: 0.8),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    fontSize: 11.0,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Consolas',
                    color: badgeCol,
                  ),
                ),
              ),
              const Spacer(),
              Tooltip(
                message: 'Add Timeline Marker at Playhead (Shift+M)',
                child: InkWell(
                  onTap: _isAnyBusy
                      ? null
                      : () => _showMarkerDialog(atSec: _currentSec),
                  borderRadius: BorderRadius.circular(5),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6.5, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF22C55E).withAlpha(28),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                          color: const Color(0xFF22C55E).withAlpha(125)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_location_alt_rounded,
                            size: 11, color: Color(0xFF4ADE80)),
                        SizedBox(width: 3),
                        Text(
                          '+ Marker',
                          style: TextStyle(
                            fontSize: 11.0,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF86EFAC),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (!hasMarkers)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              decoration: BoxDecoration(
                color: StudioTheme.current.bgInput,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.white.withAlpha(14)),
              ),
              child: const Text(
                'Add Timeline Markers (Shift+M or "+ Marker") to auto-generate YouTube Chapters (00:00 Intro, 01:20 Topic...) for 1-click Copy & .TXT Export.',
                style: TextStyle(
                  fontSize: 11.0,
                  color: Colors.white54,
                  height: 1.35,
                ),
              ),
            )
          else ...[
            // Options Row
            Wrap(
              spacing: 5,
              runSpacing: 4,
              children: [
                chipOpt(
                  label: 'Auto 00:00 Intro',
                  active: _ytChaptersAutoIntro,
                  color: const Color(0xFF22C55E),
                  onTap: () => setState(
                      () => _ytChaptersAutoIntro = !_ytChaptersAutoIntro),
                ),
                chipOpt(
                  label: 'Include Notes',
                  active: _ytChaptersIncludeNotes,
                  color: const Color(0xFF06B6D4),
                  onTap: () => setState(
                      () => _ytChaptersIncludeNotes = !_ytChaptersIncludeNotes),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // Live Chapter Preview List (Click any line to seek; edit icon to rename)
            Container(
              constraints: const BoxConstraints(maxHeight: 120),
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: StudioTheme.current.bgInput,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.white.withAlpha(18)),
              ),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: data.entries.length,
                itemBuilder: (ctx, i) {
                  final e = data.entries[i];
                  final mk = e.marker;
                  final dotCol = mk != null
                      ? ColorUtils.parseColor(mk.colorHex,
                          fallback: const Color(0xFF22C55E))
                      : Colors.white38;
                  return InkWell(
                    onTap: () => _seekToSeconds(mk?.timeSec ?? e.sec.toDouble()),
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 3, vertical: 2.5),
                      child: Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: dotCol,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            e.timeStr,
                            style: const TextStyle(
                              fontSize: 11.0,
                              fontFamily: 'Consolas',
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF22D3EE),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              e.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.0,
                                fontStyle: mk == null
                                    ? FontStyle.italic
                                    : FontStyle.normal,
                                color: mk == null
                                    ? Colors.white60
                                    : Colors.white,
                              ),
                            ),
                          ),
                          if (mk != null)
                            Tooltip(
                              message: 'Edit Marker "${mk.label}"',
                              child: InkWell(
                                onTap: _isAnyBusy
                                    ? null
                                    : () => _showMarkerDialog(existing: mk),
                                child: const Padding(
                                  padding: EdgeInsets.all(2),
                                  child: Icon(Icons.edit_rounded,
                                      size: 11, color: Colors.white38),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            // 1-Click Copy & Export .TXT Buttons
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: ElevatedButton.icon(
                    onPressed: _isAnyBusy
                        ? null
                        : () => _handleCopyYouTubeChapters(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _copiedChaptersJustNow
                          ? const Color(0xFF22C55E)
                          : const Color(0xFFEF4444),
                      foregroundColor: _copiedChaptersJustNow
                          ? Colors.black
                          : Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 5),
                      minimumSize: const Size(0, 27),
                    ),
                    icon: Icon(
                      _copiedChaptersJustNow
                          ? Icons.check_rounded
                          : Icons.copy_rounded,
                      size: 12.5,
                    ),
                    label: Text(
                      _copiedChaptersJustNow
                          ? 'Copied ✓'
                          : 'Copy Chapters (${data.entries.length})',
                      style: const TextStyle(
                          fontSize: 11.0, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  flex: 2,
                  child: OutlinedButton.icon(
                    onPressed: _isAnyBusy
                        ? null
                        : () => _handleExportYouTubeChaptersTxt(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFE9D5FF),
                      side: BorderSide(
                          color: const Color(0xFFA855F7).withAlpha(125)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 5),
                      minimumSize: const Size(0, 27),
                    ),
                    icon: const Icon(Icons.description_rounded,
                        size: 12, color: Color(0xFFD8B4FE)),
                    label: const Text(
                      'Export .TXT',
                      style:
                          TextStyle(fontSize: 11.0, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      accent: const Color(0xFFEF4444),
    );
  }

  Future<void> _handleDirectBurnC1Captions() async {
    final activeVid = _activePreviewClip?.path;
    final hasAnyCaps = _captions.isNotEmpty ||
        _extraCaptionTracks.any((t) => t.captions.isNotEmpty);
    if (activeVid == null || !hasAnyCaps || _isAnyBusy) return;
    final trackNames = <String>[
      if (_captions.isNotEmpty && _captionStyle.isVisible) 'C1',
      for (final t in _extraCaptionTracks)
        if (t.captions.isNotEmpty && t.style.isVisible) t.id,
    ].join('+');
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.08;
      _statusMessage = 'Direct-burning $trackNames animated captions...';
    });
    _syncSpinner();
    try {
      final out = await FFmpegService.burnCaptionItems(
        activeVid,
        _captions,
        _captionStyle,
        extraCaptionTracks: _extraCaptionTracks,
        aspectRatioMode: _aspectRatioMode,
        aspectFitMode: _aspectFitMode,
        onProgress: (v) {
          if (mounted) setState(() => _progress = v);
        },
      );
      if (!mounted) return;
      setState(() {
        _lastOutputPath = out;
        _captionStyle.isVisible = false;
        for (final t in _extraCaptionTracks) {
          t.style.isVisible = false;
        }
        _statusMessage =
            'Burned $trackNames captions: ${p.basename(out)} (tracks hidden to avoid double-burn)';
        _showStatusCard = true;
      });
      await _addMediaToTimeline(out, autoPlay: true);
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  bool get _canPreviewLastOutput {
    if (_lastOutputPath == null || !File(_lastOutputPath!).existsSync()) {
      return false;
    }
    const playable = {'.mp4', '.mov', '.mkv', '.avi', '.webm', '.mp3', '.wav'};
    return playable.contains(p.extension(_lastOutputPath!).toLowerCase());
  }

  ({String? path, double sampleSec}) _resolveSpectrumAudioAt(
    LayerStyle style,
    double timelineSec,
  ) {
    if (style.spectrumSourcePath.isNotEmpty &&
        File(style.spectrumSourcePath).existsSync()) {
      return (
        path: style.spectrumSourcePath,
        sampleSec: timelineSec.clamp(0.0, 99999.0).toDouble(),
      );
    }
    final audioLayers = TimelineLayer.flattenVisible(_layers)
        .where((l) =>
            l.type == 'audio' &&
            l.content.isNotEmpty &&
            File(l.content).existsSync())
        .toList();
    for (final aud in audioLayers) {
      if (timelineSec >= aud.startSec && timelineSec <= aud.endSec) {
        final s = (timelineSec - aud.startSec + aud.sourceOffsetSec)
            .clamp(0.0, 99999.0)
            .toDouble();
        return (path: aud.content, sampleSec: s);
      }
    }
    if (audioLayers.isNotEmpty) {
      final aud = audioLayers.first;
      return (
        path: aud.content,
        sampleSec:
            (timelineSec - aud.startSec + aud.sourceOffsetSec).clamp(0.0, 99999.0).toDouble(),
      );
    }
    final v1Clip = _clipAtTime(timelineSec) ?? _activePreviewClip ?? (_clips.isNotEmpty ? _clips.first : null);
    if (v1Clip != null &&
        !_isImageClip(v1Clip) &&
        File(v1Clip.path).existsSync()) {
      final clipLocal = ((timelineSec - v1Clip.startSec) * v1Clip.speed +
              v1Clip.trimStartSec)
          .clamp(0.0, 99999.0)
          .toDouble();
      return (path: v1Clip.path, sampleSec: clipLocal);
    }
    if (_previewPath != null && File(_previewPath!).existsSync()) {
      return (
        path: _previewPath,
        sampleSec: timelineSec.clamp(0.0, 99999.0).toDouble(),
      );
    }
    return (path: null, sampleSec: timelineSec);
  }

  String? get _activeSpectrumAudioLabel {
    final res = _resolveSpectrumAudioAt(LayerStyle(), _currentSec);
    if (res.path == null || res.path!.isEmpty) return null;
    return p.basename(res.path!);
  }

  Widget _buildShapePreviewWidget(
    TimelineLayer layer,
    LayerStyle style,
    double canvasW,
    double canvasH,
  ) {
    final unit = (canvasH / 1080.0).clamp(0.08, 4.0);
    if (style.isAudioSpectrum) {
      final boxH = (layer.size * unit)
          .clamp(28.0, math.max(28.0, canvasH * 0.96))
          .toDouble();
      final preset = AudioSpectrumLibrary.byId(style.spectrumPresetId);
      final isRound = preset?.category == 'round';
      final boxW = isRound
          ? boxH
          : (boxH * 2.35)
              .clamp(64.0, math.max(64.0, canvasW * 0.98))
              .toDouble();
      final resolved = _resolveSpectrumAudioAt(style, _currentSec);
      final srcPath = resolved.path;
      final analysis = AudioSpectrumAnalyzer.cachedFor(srcPath);
      if (analysis == null &&
          srcPath != null &&
          srcPath.isNotEmpty &&
          !_spectrumAnalysisRequested.contains(srcPath)) {
        _spectrumAnalysisRequested.add(srcPath);
        AudioSpectrumAnalyzer.analyzeFile(
          srcPath,
          ffmpegExePath: FFmpegService.ffmpegPath,
        ).then((_) {
          if (mounted) setState(() {});
        });
      }
      final bands = analysis != null
          ? analysis.sampleAt(
              resolved.sampleSec,
              outBars: style.spectrumBarCount,
              sensitivity: style.spectrumSensitivity,
            )
          : AudioSpectrumAnalyzer.previewBands(
              _currentSec,
              count: style.spectrumBarCount,
            );
      return SizedBox(
        width: boxW,
        height: boxH,
        child: CustomPaint(
          painter: AudioSpectrumPainter(
            style: style,
            bands: bands,
            timeSec: _currentSec,
            opacity: 1.0,
          ),
        ),
      );
    }
    final hPx = (layer.size * unit).clamp(12.0, canvasH * 4.0).toDouble();
    final aspectW = (hPx * (canvasW / canvasH)).clamp(12.0, canvasW * 4.0).toDouble();
    final fillCol = ColorUtils.parseColor(layer.color,
            fallback: const Color(0xFF06B6D4))
        .withOpacity(layer.bgOpacity.clamp(0.0, 1.0));
    final strokePx = (style.strokeWidth * unit * 1.5).clamp(1.0, 24.0).toDouble();
    final border = style.hasStroke && style.strokeWidth >= 0.5
        ? Border.all(
            color: ColorUtils.parseColor(style.strokeColor,
                fallback: Colors.white),
            width: strokePx,
          )
        : null;
    final kind = layer.content.toLowerCase();

    if (kind.contains('full')) {
      return Container(
        width: canvasW,
        height: canvasH,
        decoration: BoxDecoration(
          color: fillCol,
          border: border,
        ),
      );
    } else if (kind.contains('circle')) {
      return Container(
        width: hPx,
        height: hPx,
        decoration: BoxDecoration(
          color: fillCol,
          shape: BoxShape.circle,
          border: border,
        ),
      );
    } else if (kind.contains('round')) {
      return Container(
        width: aspectW,
        height: hPx,
        decoration: BoxDecoration(
          color: fillCol,
          borderRadius: BorderRadius.circular((18.0 * unit * 1.6).clamp(4.0, 32.0)),
          border: border,
        ),
      );
    } else if (kind.contains('line')) {
      return Container(
        width: aspectW,
        height: (style.hasStroke ? (8.0 + style.strokeWidth) : 8.0) * unit < 3.0
            ? 3.0
            : ((style.hasStroke ? (8.0 + style.strokeWidth) : 8.0) * unit),
        decoration: BoxDecoration(
          color: fillCol,
          borderRadius: BorderRadius.circular(3),
          border: border,
        ),
      );
    }
    return Container(
      width: aspectW,
      height: hPx,
      decoration: BoxDecoration(
        color: fillCol,
        border: border,
      ),
    );
  }

  Widget _buildStrokedText({
    required String text,
    required TextAlign textAlign,
    required TextDirection textDirection,
    required double fontSize,
    required Color fillColor,
    required bool isBold,
    bool isItalic = false,
    bool isUnderline = false,
    bool hasFill = true,
    double letterSpacing = 0.0,
    required double lineHeight,
    required bool hasStroke,
    required Color strokeColor,
    required double strokeWidth,
    List<Shadow>? shadows,
    String? fontFamily,
  }) {
    final baseStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
      fontStyle: isItalic ? FontStyle.italic : FontStyle.normal,
      decoration: isUnderline ? TextDecoration.underline : TextDecoration.none,
      decorationColor: fillColor,
      letterSpacing: letterSpacing,
      height: lineHeight,
      fontFamily: fontFamily,
      shadows: shadows,
    );

    final effectiveFill = hasFill ? fillColor : Colors.transparent;

    if (!hasStroke || strokeWidth < 0.4) {
      return Text(
        text,
        textAlign: textAlign,
        textDirection: textDirection,
        style: baseStyle.copyWith(color: effectiveFill),
      );
    }

    return Stack(
      alignment: Alignment.center,
      children: [
        if (shadows != null && shadows.isNotEmpty)
          Text(
            text,
            textAlign: textAlign,
            textDirection: textDirection,
            style: baseStyle.copyWith(
              color: hasFill ? fillColor : Colors.transparent,
              shadows: shadows,
            ),
          ),
        Text(
          text,
          textAlign: textAlign,
          textDirection: textDirection,
          style: baseStyle.copyWith(
            shadows: const [],
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeWidth * 1.8
              ..strokeJoin = StrokeJoin.round
              ..color = strokeColor,
          ),
        ),
        if (hasFill)
          Text(
            text,
            textAlign: textAlign,
            textDirection: textDirection,
            style: baseStyle.copyWith(color: fillColor, shadows: const []),
          ),
      ],
    );
  }

  /// Returns Premiere Pro-style label color & icon for each media item kind
  ({IconData icon, Color accent, Color labelBox}) _mediaItemVisuals(String kind) {
    switch (kind) {
      case 'sequence':
        return (
          icon: Icons.video_settings_rounded,
          accent: const Color(0xFF22D3EE),
          labelBox: const Color(0xFF84CC16),
        );
      case 'black_video':
        return (
          icon: Icons.crop_din_rounded,
          accent: Colors.white70,
          labelBox: const Color(0xFF64748B),
        );
      case 'video':
        return (
          icon: Icons.videocam_rounded,
          accent: const Color(0xFF06B6D4),
          labelBox: const Color(0xFF0EA5E9),
        );
      case 'audio':
        return (
          icon: Icons.audiotrack_rounded,
          accent: Colors.greenAccent,
          labelBox: const Color(0xFF10B981),
        );
      case 'image':
        return (
          icon: Icons.image_rounded,
          accent: const Color(0xFFA855F7),
          labelBox: const Color(0xFFA855F7),
        );
      default:
        return (
          icon: Icons.closed_caption_rounded,
          accent: const Color(0xFFFACC15),
          labelBox: const Color(0xFFEAB308),
        );
    }
  }

  void _toggleResourceSort(String column) {
    setState(() {
      if (_resourceSortBy == column) {
        _resourceSortAsc = !_resourceSortAsc;
      } else {
        _resourceSortBy = column;
        _resourceSortAsc = true;
      }
    });
  }

  Widget _resourceSortHeaderCell(
    String label,
    String sortKey, {
    required double width,
    Alignment align = Alignment.centerLeft,
  }) {
    final active = _resourceSortBy == sortKey;
    return InkWell(
      onTap: () => _toggleResourceSort(sortKey),
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
        alignment: align,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.0,
                  fontWeight: active ? FontWeight.bold : FontWeight.w600,
                  color: active ? const Color(0xFF06B6D4) : Colors.white60,
                ),
              ),
            ),
            if (active) ...[
              const SizedBox(width: 2),
              Icon(
                _resourceSortAsc
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded,
                size: 10,
                color: const Color(0xFF06B6D4),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _kindFilterPill(String key, String label, Color color) {
    final active = _resourceKindFilter == key;
    final th = StudioTheme.current;
    return InkWell(
      onTap: () => setState(() => _resourceKindFilter = key),
      borderRadius: BorderRadius.circular(5),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2.5),
        decoration: BoxDecoration(
          color: active ? th.accent.withAlpha(32) : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: active ? th.accent.withAlpha(120) : th.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.0,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? th.accentSoft : th.textMuted,
          ),
        ),
      ),
    );
  }

  /// Premiere Pro-Inspired Project Resources Panel:
  /// Search Bar, Clip Details (Duration, Resolution, FPS, File Size),
  /// Sortable List View + Icon/Grid View, Horizontal & Vertical Scrollbars,
  /// Zoom Slider, Nested Bins, + Sequence & + Black Video.
  ({IconData icon, Color accent}) _folderVisuals(String binPath) {
    final name = binPath.split('/').last;
    switch (name) {
      case 'Videos':
        return (icon: Icons.video_library_rounded, accent: const Color(0xFF06B6D4));
      case 'Auto B-Rolls':
        return (icon: Icons.auto_awesome_motion_rounded, accent: const Color(0xFF4ADE80));
      case 'Motion Graphics':
        return (icon: Icons.animation_rounded, accent: const Color(0xFFA855F7));
      case 'Audio & SFX':
        return (icon: Icons.library_music_rounded, accent: const Color(0xFF34D399));
      case 'Images & SRT':
        return (icon: Icons.collections_rounded, accent: const Color(0xFFFACC15));
      default:
        return (icon: Icons.folder_rounded, accent: Colors.amberAccent);
    }
  }

  void _handleResourceTap(
    _MediaPoolItem item,
    List<_MediaPoolItem> visibleItems,
  ) {
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    final isCtrl = HardwareKeyboard.instance.isControlPressed;
    setState(() {
      if (isShift && _selectedResourceId != null) {
        final anchorIdx =
            visibleItems.indexWhere((m) => m.id == _selectedResourceId);
        final clickedIdx = visibleItems.indexWhere((m) => m.id == item.id);
        if (anchorIdx != -1 && clickedIdx != -1) {
          final start = math.min(anchorIdx, clickedIdx);
          final end = math.max(anchorIdx, clickedIdx);
          if (!isCtrl) _selectedResourceIds.clear();
          for (int i = start; i <= end; i++) {
            _selectedResourceIds.add(visibleItems[i].id);
          }
          return;
        }
      }
      if (isCtrl) {
        if (_selectedResourceIds.contains(item.id)) {
          _selectedResourceIds.remove(item.id);
          if (_selectedResourceId == item.id) {
            _selectedResourceId = _selectedResourceIds.isNotEmpty
                ? _selectedResourceIds.last
                : null;
          }
        } else {
          _selectedResourceIds.add(item.id);
          _selectedResourceId = item.id;
        }
      } else {
        _selectedResourceIds
          ..clear()
          ..add(item.id);
        _selectedResourceId = item.id;
      }
    });
  }

  ({String payload, int count}) _buildResourceDragPayload(
    _MediaPoolItem item,
    List<_MediaPoolItem> visibleItems,
  ) {
    if (_selectedResourceIds.length > 1 &&
        _selectedResourceIds.contains(item.id)) {
      final paths = visibleItems
          .where((m) =>
              _selectedResourceIds.contains(m.id) && m.kind != 'sequence')
          .map((m) => m.path)
          .toList();
      if (paths.length > 1) {
        return (payload: 'multi:${jsonEncode(paths)}', count: paths.length);
      }
    }
    return (payload: item.path, count: 1);
  }

  Widget _draggableMediaRow(
    _MediaPoolItem item,
    int rowIndex,
    double padV,
    List<_MediaPoolItem> visibleItems, {
    double tableWidth = 350.0,
    required Set<String> usedPaths,
    bool showFolderColumn = false,
  }) {
    final vis = _mediaItemVisuals(item.kind);
    final isSelected =
        _selectedResourceIds.contains(item.id) || _selectedResourceId == item.id;
    final isHovered = _hoveredResourceId == item.id;
    final isUsed = usedPaths.contains(item.path);
    final showHoverActions = isHovered || isSelected;
    final isTransparentOverlay =
        item.name.toLowerCase().endsWith('_transparent.mov') ||
            item.name.toLowerCase().endsWith('_transparent.webm') ||
            item.name.toLowerCase().endsWith('_transparent_vp8.webm');

    final rowContent = MouseRegion(
      onEnter: (_) {
        if (_hoveredResourceId != item.id) {
          setState(() => _hoveredResourceId = item.id);
        }
      },
      onExit: (_) {
        if (_hoveredResourceId == item.id) {
          setState(() => _hoveredResourceId = null);
        }
      },
      child: GestureDetector(
        onTap: () => _handleResourceTap(item, visibleItems),
        onDoubleTap: () {
          if (item.kind == 'sequence') {
            final id = item.path.replaceFirst('sequence://', '');
            _openSequenceById(id);
          } else if (!_isProcessing) {
            _addMediaToTimeline(item.path, autoPlay: false);
          }
        },
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 6, vertical: padV),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFF06B6D4).withAlpha(36)
                : isHovered
                    ? Colors.white.withAlpha(14)
                    : (rowIndex.isEven
                        ? StudioTheme.current.bgPanel
                        : const Color(0xFF121B2E)),
            border: Border(
              bottom: BorderSide(color: Colors.white.withAlpha(10)),
              left: BorderSide(
                color:
                    isSelected ? const Color(0xFF06B6D4) : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Row(
            children: [
              // 1. Color Label + Icon + Clean Display Name + Used Green Dot
              Expanded(
                flex: 5,
                child: Row(
                  children: [
                    Container(
                      width: 7.5,
                      height: 7.5,
                      decoration: BoxDecoration(
                        color: vis.labelBox.withAlpha(215),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Icon(vis.icon, size: 13, color: vis.accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Tooltip(
                        message:
                            '${item.displayName}\nFile: ${item.name}\n${item.formattedDuration} • ${item.specsSummary} • ${item.formattedSize}\nFolder: ${item.binName}${isUsed ? " • Used on Timeline" : ""}',
                        child: Text(
                          item.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight:
                                isSelected ? FontWeight.bold : FontWeight.w500,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    if (isUsed)
                      const Tooltip(
                        message: 'Used on Timeline',
                        child: Padding(
                          padding: EdgeInsets.only(left: 5, right: 2),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Color(0xFF4ADE80),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Color(0x884ADE80),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                            child: SizedBox(width: 6.5, height: 6.5),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // 2. Folder Tag (only in Flat wide view when not hovered)
              if (showFolderColumn && tableWidth >= 460 && !showHoverActions)
                SizedBox(
                  width: 88,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      item.binName.split('/').last,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.0,
                        color: _folderVisuals(item.binName).accent.withAlpha(210),
                      ),
                    ),
                  ),
                ),

              // 3. Hover-Only Actions OR Clean Duration/Specs/Size Metadata!
              if (showHoverActions)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (item.kind == 'image')
                      Tooltip(
                        message: 'Remove Background (HD AI)',
                        child: InkWell(
                          onTap: _isAnyBusy
                              ? null
                              : () => _handleRemoveImageBackground(item.path),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            margin: const EdgeInsets.only(right: 3),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFFA855F7).withAlpha(42),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                  color: const Color(0xFFA855F7).withAlpha(130)),
                            ),
                            child: const Text(
                              'NoBG',
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (item.kind == 'video' && !isTransparentOverlay)
                      Tooltip(
                        message:
                            '1-Click Remove Green Screen (Auto Transparent V2)',
                        child: InkWell(
                          onTap: _isAnyBusy
                              ? null
                              : () => _handleRemoveVideoGreenScreen(item.path),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            margin: const EdgeInsets.only(right: 3),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF22C55E).withAlpha(42),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                  color: const Color(0xFF4ADE80).withAlpha(140)),
                            ),
                            child: const Text(
                              'NoGreen',
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF86EFAC),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (item.kind == 'video' && !item.name.contains('_proxy720_'))
                      Tooltip(
                        message:
                            '1-Click 720p Proxy (Smooth editing on i5; exports original high-res automatically)',
                        child: InkWell(
                          onTap: _isAnyBusy
                              ? null
                              : () => _handleCreateProxy720p(item),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            margin: const EdgeInsets.only(right: 3),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF38BDF8).withAlpha(36),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                  color: const Color(0xFF38BDF8).withAlpha(135)),
                            ),
                            child: const Text(
                              'Proxy',
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF7DD3FC),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (item.kind == 'sequence')
                      Tooltip(
                        message: 'Open / Switch to this Sequence Tab',
                        child: InkWell(
                          onTap: _isAnyBusy
                              ? null
                              : () {
                                  final id =
                                      item.path.replaceFirst('sequence://', '');
                                  _openSequenceById(id);
                                },
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            margin: const EdgeInsets.only(right: 3),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF06B6D4).withAlpha(32),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                  color: const Color(0xFF06B6D4).withAlpha(120)),
                            ),
                            child: const Text(
                              'Open',
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF06B6D4),
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      Tooltip(
                        message: 'Add to Timeline',
                        child: InkWell(
                          onTap: _isProcessing
                              ? null
                              : () => _addMediaToTimeline(item.path,
                                  autoPlay: false),
                          child: const Padding(
                            padding: EdgeInsets.all(2),
                            child: Icon(Icons.add_circle_outline_rounded,
                                size: 13.5, color: Color(0xFF06B6D4)),
                          ),
                        ),
                      ),
                    PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      tooltip: 'Move to Folder',
                      color: StudioTheme.current.bgPanel,
                      icon: const Icon(Icons.drive_file_move_rounded,
                          size: 12.5, color: Colors.amberAccent),
                      onSelected: (targetBin) =>
                          setState(() => item.binName = targetBin),
                      itemBuilder: (_) => _bins
                          .map((b) => PopupMenuItem(
                                value: b,
                                child: Text('Move to "$b"',
                                    style: const TextStyle(fontSize: 11)),
                              ))
                          .toList(),
                    ),
                    Tooltip(
                      message: 'Remove from Resources',
                      child: InkWell(
                        onTap: _isProcessing
                            ? null
                            : () => setState(() {
                                  _mediaPool
                                      .removeWhere((m) => m.id == item.id);
                                  _selectedResourceIds.remove(item.id);
                                  if (_selectedResourceId == item.id) {
                                    _selectedResourceId = null;
                                  }
                                }),
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(Icons.close_rounded,
                              size: 12.5, color: Colors.white54),
                        ),
                      ),
                    ),
                  ],
                )
              else ...[
                SizedBox(
                  width: 46,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Text(
                      item.formattedDuration,
                      maxLines: 1,
                      textAlign: TextAlign.right,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.0,
                        fontFamily: 'Consolas',
                        color: Colors.white60,
                      ),
                    ),
                  ),
                ),
                if (tableWidth >= 430)
                  SizedBox(
                    width: 92,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        item.specsSummary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.0,
                          color: Colors.white54,
                        ),
                      ),
                    ),
                  ),
                if (tableWidth >= 540)
                  SizedBox(
                    width: 54,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        item.formattedSize,
                        maxLines: 1,
                        textAlign: TextAlign.right,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.0,
                          fontFamily: 'Consolas',
                          color: Colors.white54,
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );

    if (item.kind == 'sequence') return rowContent;

    final dragInfo = _buildResourceDragPayload(item, visibleItems);
    return Draggable<String>(
      data: dragInfo.payload,
      feedback: _dragFeedbackBadge(item, vis.icon, vis.accent,
          multiCount: dragInfo.count),
      childWhenDragging: Opacity(opacity: 0.35, child: rowContent),
      child: rowContent,
    );
  }

  Widget _draggableMediaCard(
    _MediaPoolItem item,
    List<_MediaPoolItem> visibleItems, {
    required Set<String> usedPaths,
  }) {
    final vis = _mediaItemVisuals(item.kind);
    final isSelected =
        _selectedResourceIds.contains(item.id) || _selectedResourceId == item.id;
    final isHovered = _hoveredResourceId == item.id;
    final isUsed = usedPaths.contains(item.path);
    final showHoverActions = isHovered || isSelected;
    final canPreviewImage =
        item.kind == 'image' && File(item.path).existsSync();
    final isTransparentOverlay =
        item.name.toLowerCase().endsWith('_transparent.mov') ||
            item.name.toLowerCase().endsWith('_transparent.webm') ||
            item.name.toLowerCase().endsWith('_transparent_vp8.webm');

    final cardContent = MouseRegion(
      onEnter: (_) {
        if (_hoveredResourceId != item.id) {
          setState(() => _hoveredResourceId = item.id);
        }
      },
      onExit: (_) {
        if (_hoveredResourceId == item.id) {
          setState(() => _hoveredResourceId = null);
        }
      },
      child: GestureDetector(
        onTap: () => _handleResourceTap(item, visibleItems),
        onDoubleTap: () {
          if (item.kind == 'sequence') {
            final id = item.path.replaceFirst('sequence://', '');
            _openSequenceById(id);
          } else if (!_isProcessing) {
            _addMediaToTimeline(item.path, autoPlay: false);
          }
        },
        child: Container(
          decoration: BoxDecoration(
            color: StudioTheme.current.bgPanel,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF06B6D4)
                  : isHovered
                      ? Colors.white38
                      : Colors.white.withAlpha(18),
              width: isSelected ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(6)),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (canPreviewImage)
                        Image.file(File(item.path), fit: BoxFit.cover)
                      else
                        Container(
                          color: const Color(0xFF090E1A),
                          alignment: Alignment.center,
                          child: Icon(vis.icon, size: 26, color: vis.accent),
                        ),
                      // Top-left label dot
                      Positioned(
                        left: 5,
                        top: 5,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: vis.labelBox,
                            borderRadius: BorderRadius.circular(2),
                            border:
                                Border.all(color: Colors.black54, width: 0.7),
                          ),
                        ),
                      ),
                      // Top-right Used Green Dot
                      if (isUsed)
                        const Positioned(
                          right: 5,
                          top: 5,
                          child: Tooltip(
                            message: 'Used on Timeline',
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Color(0xFF4ADE80),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Color(0xAA4ADE80),
                                    blurRadius: 5,
                                  ),
                                ],
                              ),
                              child: SizedBox(width: 8, height: 8),
                            ),
                          ),
                        ),
                      // Bottom-right duration / type badge
                      Positioned(
                        right: 4,
                        bottom: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4.5, vertical: 1),
                          decoration: BoxDecoration(
                            color: Colors.black.withAlpha(195),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            item.formattedDuration,
                            style: const TextStyle(
                              fontSize: 11.0,
                              fontFamily: 'Consolas',
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 5, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Tooltip(
                      message: '${item.displayName}\n${item.name}',
                      child: Text(
                        item.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.0,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 1.5),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.specsSummary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11.0, color: Colors.white54),
                          ),
                        ),
                        if (showHoverActions) ...[
                          if (item.kind == 'image')
                            InkWell(
                              onTap: _isAnyBusy
                                  ? null
                                  : () =>
                                      _handleRemoveImageBackground(item.path),
                              child: Container(
                                margin: const EdgeInsets.only(right: 3),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 3.5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFA855F7).withAlpha(45),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                                child: const Text('NoBG',
                                    style: TextStyle(
                                        fontSize: 11.0,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white)),
                              ),
                            ),
                          if (item.kind == 'video' && !isTransparentOverlay)
                            Tooltip(
                              message: '1-Click Remove Green Screen',
                              child: InkWell(
                                onTap: _isAnyBusy
                                    ? null
                                    : () => _handleRemoveVideoGreenScreen(
                                        item.path),
                                child: Container(
                                  margin: const EdgeInsets.only(right: 3),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 3.5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color:
                                        const Color(0xFF22C55E).withAlpha(46),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: const Text('NoGreen',
                                      style: TextStyle(
                                          fontSize: 11.0,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF86EFAC))),
                                ),
                              ),
                            ),
                          if (item.kind == 'video' &&
                              !item.name.contains('_proxy720_'))
                            Tooltip(
                              message:
                                  '1-Click 720p Proxy (Smooth editing; exports original automatically)',
                              child: InkWell(
                                onTap: _isAnyBusy
                                    ? null
                                    : () => _handleCreateProxy720p(item),
                                child: Container(
                                  margin: const EdgeInsets.only(right: 3),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 3.5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color:
                                        const Color(0xFF38BDF8).withAlpha(40),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: const Text('Proxy',
                                      style: TextStyle(
                                          fontSize: 11.0,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF7DD3FC))),
                                ),
                              ),
                            ),
                          if (item.kind != 'sequence')
                            InkWell(
                              onTap: _isProcessing
                                  ? null
                                  : () => _addMediaToTimeline(item.path,
                                      autoPlay: false),
                              child: const Icon(
                                  Icons.add_circle_outline_rounded,
                                  size: 12.5,
                                  color: Color(0xFF06B6D4)),
                            ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (item.kind == 'sequence') return cardContent;

    final dragInfo = _buildResourceDragPayload(item, visibleItems);
    return Draggable<String>(
      data: dragInfo.payload,
      feedback: _dragFeedbackBadge(item, vis.icon, vis.accent,
          multiCount: dragInfo.count),
      childWhenDragging: Opacity(opacity: 0.35, child: cardContent),
      child: cardContent,
    );
  }

  Widget _dragFeedbackBadge(
    _MediaPoolItem item,
    IconData icon,
    Color accent, {
    int multiCount = 1,
  }) {
    return Material(
      color: Colors.transparent,
      child: Container(
        width: 225,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: StudioTheme.current.bgPanel.withAlpha(245),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: multiCount > 1 ? const Color(0xFF06B6D4) : accent,
            width: 1.5,
          ),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)],
        ),
        child: Row(
          children: [
            Icon(
              multiCount > 1 ? Icons.filter_none_rounded : icon,
              size: 14,
              color: multiCount > 1 ? const Color(0xFF22D3EE) : accent,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                multiCount > 1
                    ? '$multiCount Selected Items → Timeline'
                    : '${item.displayName} (${item.formattedDuration})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _quickImportBtn({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3.5),
        decoration: BoxDecoration(
          color: StudioTheme.current.bgSurface,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: StudioTheme.current.border),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 11, color: color.withAlpha(210)),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.0,
                  fontWeight: FontWeight.w500,
                  color: StudioTheme.current.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _subBinFolderTile(
    String subBinPath, {
    Set<String> usedPaths = const {},
    bool compactGridCard = false,
  }) {
    final shortName = subBinPath.split('/').last;
    final binItems = _mediaPool
        .where((m) =>
            m.binName == subBinPath || m.binName.startsWith('$subBinPath/'))
        .toList();
    final count = binItems.length;
    final usedCount =
        binItems.where((m) => usedPaths.contains(m.path)).length;
    final fv = _folderVisuals(subBinPath);
    final isProtectedAuto = _autoFolderOrder.contains(subBinPath);

    return Container(
      margin: compactGridCard ? EdgeInsets.zero : const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: fv.accent.withAlpha(18),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: fv.accent.withAlpha(72)),
      ),
      child: InkWell(
        onTap: () => setState(() => _activeBinFilter = subBinPath),
        borderRadius: BorderRadius.circular(7),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: fv.accent.withAlpha(32),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(fv.icon, size: 14, color: fv.accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shortName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      '$count ${count == 1 ? "item" : "items"}${usedCount > 0 ? " • $usedCount on timeline" : ""}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.0,
                        color: usedCount > 0
                            ? const Color(0xFF86EFAC)
                            : Colors.white54,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: fv.accent.withAlpha(34),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 11.0,
                    fontFamily: 'Consolas',
                    fontWeight: FontWeight.bold,
                    color: fv.accent,
                  ),
                ),
              ),
              if (!isProtectedAuto) ...[
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Delete Folder "$shortName"',
                  child: InkWell(
                    onTap: () => _deleteBin(subBinPath),
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(Icons.delete_outline_rounded,
                          size: 12.5, color: Colors.redAccent),
                    ),
                  ),
                ),
              ] else ...[
                const SizedBox(width: 3),
                Icon(Icons.chevron_right_rounded,
                    size: 15, color: fv.accent.withAlpha(180)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _binChip(String key, String label) {
    final active = _activeBinFilter == key;
    final canDelete = key != 'ALL' && key != 'Main Bin';
    return GestureDetector(
      onSecondaryTapUp: key == 'ALL'
          ? null
          : (d) async {
              final choice = await showMenu<String>(
                context: context,
                color: StudioTheme.current.bgPanel,
                position: RelativeRect.fromLTRB(
                  d.globalPosition.dx,
                  d.globalPosition.dy,
                  d.globalPosition.dx + 1,
                  d.globalPosition.dy + 1,
                ),
                items: [
                  PopupMenuItem(
                    value: 'sub_bin',
                    child: Row(children: [
                      const Icon(Icons.create_new_folder_rounded,
                          size: 14, color: Color(0xFF06B6D4)),
                      const SizedBox(width: 7),
                      Text('New Sub-Bin inside "${key.split('/').last}"',
                          style: const TextStyle(fontSize: 11.5)),
                    ]),
                  ),
                  if (canDelete)
                    PopupMenuItem(
                      value: 'delete_bin',
                      child: Row(children: [
                        const Icon(Icons.delete_outline_rounded,
                            size: 14, color: Colors.redAccent),
                        const SizedBox(width: 7),
                        Text('Delete Bin "${key.split('/').last}"',
                            style: const TextStyle(
                                fontSize: 11.5, color: Colors.redAccent)),
                      ]),
                    ),
                ],
              );
              if (choice == 'sub_bin') {
                await _showCreateBinDialog(defaultParent: key);
              } else if (choice == 'delete_bin') {
                _deleteBin(key);
              }
            },
      child: InkWell(
        onTap: () => setState(() => _activeBinFilter = key),
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFF06B6D4).withAlpha(40)
                : Colors.white.withAlpha(8),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: active ? const Color(0xFF06B6D4) : Colors.white12,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.0,
                  fontWeight: active ? FontWeight.bold : FontWeight.normal,
                  color: active ? const Color(0xFF06B6D4) : Colors.white60,
                ),
              ),
              if (canDelete) ...[
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Delete Bin',
                  child: InkWell(
                    onTap: () => _deleteBin(key),
                    child: const Icon(Icons.close_rounded,
                        size: 10.5, color: Colors.redAccent),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCornerProgressWidget() {
    if (_isFullScreen) return const SizedBox.shrink();
    final th = StudioTheme.current;
    final lowerMsg = _statusMessage.toLowerCase();
    final isErrorMsg = lowerMsg.contains('error') || lowerMsg.contains('failed');

    // Auto-collapse normal (non-busy, non-error) status toast back to tiny pill after 3.5s
    // so it NEVER blocks the timeline or forces repetitive clicking of 'X'!
    if (_showStatusCard && !_isAnyBusy && !isErrorMsg) {
      if (_statusMessage != _lastAutoHideStatusKey) {
        _lastAutoHideStatusKey = _statusMessage;
        _statusManualPinned = false;
        _statusAutoHideTimer?.cancel();
        _statusAutoHideTimer = Timer(const Duration(milliseconds: 3500), () {
          if (mounted &&
              !_isAnyBusy &&
              !_statusManualPinned &&
              _showStatusCard) {
            setState(() => _showStatusCard = false);
          }
        });
      }
    } else if (_isAnyBusy || isErrorMsg) {
      _statusAutoHideTimer?.cancel();
      _lastAutoHideStatusKey = _statusMessage;
    }

    Widget microIconBtn({
      required IconData icon,
      required String tooltip,
      required Color color,
      required VoidCallback onTap,
    }) {
      return Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: Padding(
            padding: const EdgeInsets.all(2.5),
            child: Icon(icon, size: 13, color: color),
          ),
        ),
      );
    }

    // 1. Collapsed Tiny Chip (takes almost zero space at bottom-right corner)
    if (!_showStatusCard && !_isAnyBusy) {
      return Positioned(
        right: 10,
        bottom: 6,
        child: Tooltip(
          message: '$_statusMessage\n(Click to view status)',
          child: InkWell(
            onTap: () {
              _statusAutoHideTimer?.cancel();
              setState(() {
                _statusManualPinned = true;
                _showStatusCard = true;
              });
            },
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: th.bgPanel.withAlpha(228),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isErrorMsg
                      ? Colors.redAccent.withAlpha(150)
                      : th.accent.withAlpha(95),
                  width: 0.9,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isErrorMsg
                        ? Icons.error_outline_rounded
                        : Icons.info_outline_rounded,
                    size: 11.5,
                    color: isErrorMsg ? Colors.redAccent : th.accentSoft,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Status',
                    style: TextStyle(fontSize: 10.5, color: th.textPrimary),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final canQuickUndo = !_isAnyBusy && !isErrorMsg && _undoStack.isNotEmpty;

    // 2. Compact Error Toast (readable & copyable, still compact so timeline stays clear)
    if (isErrorMsg && !_isAnyBusy) {
      return Positioned(
        right: 10,
        bottom: 6,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340, minWidth: 190),
          child: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: th.bgPanel.withAlpha(245),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: Colors.redAccent.withAlpha(185),
                  width: 1.1,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black54,
                    blurRadius: 10,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.error_outline_rounded,
                      size: 13.5,
                      color: Colors.redAccent,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: SelectableText(
                      _statusMessage,
                      maxLines: 3,
                      style: const TextStyle(
                        fontSize: 10.8,
                        height: 1.25,
                        color: Color(0xFFFCA5A5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  microIconBtn(
                    icon: Icons.copy_rounded,
                    tooltip: 'Copy full error',
                    color: Colors.white60,
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: _statusMessage));
                    },
                  ),
                  microIconBtn(
                    icon: Icons.close_rounded,
                    tooltip: 'Dismiss',
                    color: th.textMuted,
                    onTap: () {
                      _statusAutoHideTimer?.cancel();
                      setState(() {
                        _statusManualPinned = false;
                        _showStatusCard = false;
                      });
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    // 3. Ultra-Slim Single-Line Status Pill (Never covers the timeline!)
    return Positioned(
      right: 10,
      bottom: 6,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320, minWidth: 140),
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
            decoration: BoxDecoration(
              color: th.bgPanel.withAlpha(238),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _isAnyBusy
                    ? th.accent.withAlpha(180)
                    : th.borderStrong.withAlpha(180),
                width: _isAnyBusy ? 1.15 : 0.9,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black45,
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _isAnyBusy
                        ? RotationTransition(
                            turns: _spinCtrl,
                            child: Icon(
                              Icons.sync_rounded,
                              size: 12.5,
                              color: _isCaptioning ? th.accentAlt : th.accent,
                            ),
                          )
                        : Icon(
                            Icons.check_circle_outline_rounded,
                            size: 12.5,
                            color: th.accentSoft,
                          ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Tooltip(
                        message: _statusMessage,
                        child: Text(
                          _statusMessage,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.8,
                            color: th.textPrimary,
                          ),
                        ),
                      ),
                    ),
                    if (_isAnyBusy) ...[
                      if (_progress > 0) ...[
                        const SizedBox(width: 5),
                        Text(
                          '${(_progress * 100).toStringAsFixed(0)}%',
                          style: TextStyle(
                            fontSize: 10.2,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Consolas',
                            color: th.accentSoft,
                          ),
                        ),
                      ],
                      const SizedBox(width: 5),
                      Tooltip(
                        message: 'Cancel active task',
                        child: InkWell(
                          onTap: _handleCancelActiveAiTask,
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: Colors.redAccent.withAlpha(210),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.stop_rounded,
                                    size: 11, color: Colors.white),
                                SizedBox(width: 2),
                                Text(
                                  'Stop',
                                  style: TextStyle(
                                    fontSize: 9.8,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ] else ...[
                      const SizedBox(width: 4),
                      if (canQuickUndo)
                        microIconBtn(
                          icon: Icons.undo_rounded,
                          tooltip: 'Undo (Ctrl+Z)',
                          color: const Color(0xFFFBBF24),
                          onTap: _undo,
                        ),
                      if (_canPreviewLastOutput)
                        microIconBtn(
                          icon: Icons.play_arrow_rounded,
                          tooltip: 'Load Output to Timeline',
                          color: th.accentAlt,
                          onTap: () => _addMediaToTimeline(
                            _lastOutputPath!,
                            autoPlay: true,
                          ),
                        ),
                      if (_lastOutputPath != null || _outputFolder != null)
                        microIconBtn(
                          icon: Icons.folder_open_rounded,
                          tooltip: 'Open Output Folder',
                          color: th.accentSoft,
                          onTap: _openOutputFolder,
                        ),
                      microIconBtn(
                        icon: Icons.close_rounded,
                        tooltip: 'Hide',
                        color: th.textMuted,
                        onTap: () {
                          _statusAutoHideTimer?.cancel();
                          setState(() {
                            _statusManualPinned = false;
                            _showStatusCard = false;
                          });
                        },
                      ),
                    ],
                  ],
                ),
                if (_isAnyBusy) ...[
                  const SizedBox(height: 3.5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      minHeight: 2.5,
                      value: _progress > 0 ? _progress : null,
                      backgroundColor: th.bgSurface,
                      color: _isCaptioning ? th.accentAlt : th.accent,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
  ThemeData _buildCompactInspectorTheme(BuildContext context) {
    final base = Theme.of(context);
    final th = StudioTheme.current;
    final borderSide = BorderSide(color: th.border, width: 1);
    final focusBorder = BorderSide(color: th.accent, width: 1.2);
    final radius = BorderRadius.circular(6);

    return base.copyWith(
      focusColor: th.accent.withAlpha(65),
      hoverColor: th.accent.withAlpha(24),
      highlightColor: th.accent.withAlpha(32),
      textTheme: base.textTheme.copyWith(
        titleMedium: TextStyle(
            fontSize: 13, color: th.textPrimary, fontWeight: FontWeight.w600),
        bodyLarge: TextStyle(fontSize: 12.5, color: th.textPrimary),
        bodyMedium: TextStyle(fontSize: 12, color: th.textPrimary),
        bodySmall: TextStyle(fontSize: 11, color: th.textMuted),
        labelLarge:
            const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: th.bgInput,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        labelStyle: TextStyle(fontSize: 11.5, color: th.textMuted),
        floatingLabelStyle:
            TextStyle(fontSize: 11.5, color: th.accentSoft),
        border: OutlineInputBorder(borderRadius: radius, borderSide: borderSide),
        enabledBorder:
            OutlineInputBorder(borderRadius: radius, borderSide: borderSide),
        focusedBorder:
            OutlineInputBorder(borderRadius: radius, borderSide: focusBorder),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          minimumSize: const Size(0, 30),
          textStyle:
              const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          minimumSize: const Size(0, 30),
          textStyle:
              const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500),
          side: BorderSide(color: th.borderStrong),
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      sliderTheme: base.sliderTheme.copyWith(
        trackHeight: 2.4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4.5),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
        inactiveTrackColor: Colors.white12,
      ),
      switchTheme: SwitchThemeData(
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        trackOutlineWidth: WidgetStateProperty.all(1.0),
      ),
    );
  }

  String? get _activeImageForStudio {
    final selL = _selectedLayer;
    if (selL != null && selL.type == 'image' && File(selL.content).existsSync()) {
      return selL.content;
    }
    final activeC = _activePreviewClip;
    if (activeC != null &&
        _isImageClip(activeC) &&
        File(activeC.path).existsSync()) {
      return activeC.path;
    }
    for (final m in _mediaPool) {
      if (m.kind == 'image' && File(m.path).existsSync()) return m.path;
    }
    return null;
  }

  List<String> get _projectImagePaths {
    final seen = <String>{};
    final out = <String>[];
    void addIfImg(String? path) {
      if (path == null || path.isEmpty) return;
      if (_isImagePath(path) && File(path).existsSync() && seen.add(path)) {
        out.add(path);
      }
    }
    for (final m in _mediaPool) {
      if (m.kind == 'image') addIfImg(m.path);
    }
    for (final l in _layers) {
      if (l.type == 'image') addIfImg(l.content);
    }
    for (final c in _clips) {
      if (_isImageClip(c)) addIfImg(c.path);
    }
    return out;
  }

  void _openImageEditorStudio() {
    if (_isPlaying) {
      _stopVirtualPlayback();
      _player.pause();
    }
    setState(() {
      _isPlaying = false;
      _imageStudioMounted = true;
      _showImageStudio = true;
    });
  }

  Future<void> _handleSendFromImageStudio(
    String imgPath, {
    bool addAsOverlay = false,
  }) async {
    if (!File(imgPath).existsSync()) return;
    _addFileToMediaPool(imgPath);
    if (addAsOverlay && _clips.isNotEmpty) {
      _pushHistory();
      final startAt = _currentSec.clamp(0.0, 99999.0).toDouble();
      final newLayer = TimelineLayer(
        id: 'img_studio_${DateTime.now().microsecondsSinceEpoch}',
        type: 'image',
        name: p.basename(imgPath),
        content: imgPath,
        startSec: startAt,
        endSec: startAt + 5.0,
        position: 'center',
        size: 500,
        trackLane: 0,
      );
      setState(() {
        _layers.add(newLayer);
        _layerStyles[newLayer.id] = LayerStyle();
        _selectedLayerId = newLayer.id;
        _selectedClipId = null;
        _selectedCaptionId = null;
        _selectedTab = 0;
        _lastOutputPath = imgPath;
        _statusMessage =
            'Added Image Studio overlay "${p.basename(imgPath)}" on V2!';
        _showStatusCard = true;
      });
    } else {
      await _addMediaToTimeline(imgPath, autoPlay: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasVideos = _clips.isNotEmpty;
    final activeClip = _activePreviewClip;
    final activeCaption = _activeCaptionAtPlayhead;

    return Stack(
      children: [
        IgnorePointer(
          ignoring: _showImageStudio,
          child: ShortcutHandler(
      onPlayPause: _togglePlayPause,
      onBladeSplit: _runBladeSplit,
      onDeleteSelected: _deleteSelected,
      onSeekBackward: () => _stepFrames(-1),
      onSeekForward: () => _stepFrames(1),
      onStepFrames: _stepFrames,
      onToggleMute: _toggleMute,
      onExportTimeline: _exportTimeline,
      onZoomIn: () => setState(
          () => _pixelsPerSecond = (_pixelsPerSecond * 1.25).clamp(0.5, 150.0)),
      onZoomOut: () => setState(
          () => _pixelsPerSecond = (_pixelsPerSecond * 0.80).clamp(0.5, 150.0)),
      onUndo: _undo,
      onRedo: _redo,
      onToggleFullScreen: () =>
          setState(() => _isFullScreen = !_isFullScreen),
      onExitFullScreen: () {
        if (_isFullScreen) setState(() => _isFullScreen = false);
      },
      onAddMarker: () {
        if (!_isProcessing) _showMarkerDialog(atSec: _currentSec);
      },
      onPrevMarker: _jumpToPrevMarker,
      onNextMarker: _jumpToNextMarker,
      onNestLayers: () {
        if (!_isProcessing) {
          final pre = _timelineController.selectedLayerIds;
          _timelineController.clearMultiSelection();
          _showNestLayersDialog(preselectedIds: pre.isNotEmpty ? pre : null);
        }
      },
      onSelectTimelineTool: (toolId) {
        _timelineController.setTool(toolId);
        const toolNames = <String, String>{
          'select': 'Selection / Move Tool (V)',
          'trackForward': 'Track Select Forward Tool (A)',
          'rippleEdit': 'Ripple Edit Tool (B)',
          'razor': 'Razor / Blade Tool (C)',
          'hand': 'Hand / Pan Tool (H)',
          'type': 'Type / Text Tool (T)',
        };
        setState(() => _statusMessage = 'Active Tool: ${toolNames[toolId] ?? toolId}');
      },
      onApplyDefaultTransition: _applyDefaultTransitionShortcut,
      onRippleDelete: () {
        if (!_isProcessing) _timelineController.triggerRippleDelete();
      },
      onCopySelected: _copySelected,
      onPasteAtPlayhead: _pasteAtPlayhead,
      onDuplicateSelected: _duplicateSelected,
      onToggleSnap: () {
        _timelineController.toggleSnap();
        setState(() => _statusMessage = 'Toggled Magnetic Snap');
      },
      onSynchronizeTracks: () {
        if (!_isAnyBusy) {
          _handleTimelineSynchronize(
            _timelineController.selectedClipIds,
            _timelineController.selectedLayerIds,
          );
        }
      },
      onSelectAllTimeline: () => _timelineController.toggleSelectAll(),
      onFitTimeline: () => _timelineController.fitToScreen(),
      onRemoveGreenScreen: _triggerRemoveGreenScreenShortcut,
      onAutoColorEnhance: () {
        if (!_isAnyBusy) _handleAutoColorEnhance();
      },
      onToggleCinematicBars: () {
        if (_isProcessing) return;
        _pushHistory();
        setState(() {
          _cinematicBarsEnabled = !_cinematicBarsEnabled;
          _statusMessage = _cinematicBarsEnabled
              ? 'Cinematic Black Bars ON'
              : 'Cinematic Black Bars OFF';
        });
      },
      onInsertFreezeFrame: () {
        if (!_isAnyBusy) _handleInsertFreezeFrame();
      },
      onSaveProject: () {
        if (!_isProcessing) _saveProject();
      },
      onLoadProject: () {
        if (!_isProcessing) _loadProject();
      },
      child: Builder(builder: (context) {
        final th = StudioTheme.current;
        return Scaffold(
        backgroundColor: th.bgBase,
        appBar: _isFullScreen
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(42),
                child: Container(
                  height: 42,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: th.bgHeader,
                    border: Border(bottom: BorderSide(color: th.border)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // LEFT ZONE: Brand + Project Menu + Quick Workspace Pills (Overflow-Safe)
                      Flexible(
                        flex: 4,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [th.accent, th.accentAlt],
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Icon(Icons.bolt_rounded,
                                    color: Colors.white, size: 14),
                              ),
                              const SizedBox(width: 8),
                              // Project Menu (File / Save / Open / Recovery)
                              PopupMenuButton<String>(
                                enabled: !_isProcessing,
                                tooltip: 'Project Menu (New, Open, Save, Relink, Recovery)',
                                color: th.bgPanel,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  side: BorderSide(color: th.borderStrong),
                                ),
                                onSelected: (act) async {
                                  switch (act) {
                                    case 'new_seq':
                                      await _showNewSequenceDialog();
                                      break;
                                    case 'open':
                                      await _loadProject();
                                      break;
                                    case 'save':
                                      await _saveProject();
                                      break;
                                    case 'save_as':
                                      await _saveProject(forceSaveAs: true);
                                      break;
                                    case 'relink':
                                      await _showRelinkMissingMediaDialog();
                                      break;
                                    case 'autosave':
                                      await _showAutosaveVersionsDialog();
                                      break;
                                    case 'shortcuts':
                                      showShortcutManagerDialog(
                                        context,
                                        onUpdated: () => setState(() {}),
                                      );
                                      break;
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'new_seq',
                                    child: Row(children: [
                                      Icon(Icons.view_timeline_rounded, size: 15, color: Color(0xFF22D3EE)),
                                      SizedBox(width: 8),
                                      Text('New Sequence...', style: TextStyle(fontSize: 12)),
                                    ]),
                                  ),
                                  PopupMenuItem(
                                    value: 'open',
                                    child: Row(children: [
                                      Icon(Icons.folder_open_rounded, size: 15, color: Colors.white70),
                                      SizedBox(width: 8),
                                      Text('Open Project (Ctrl+O)', style: TextStyle(fontSize: 12)),
                                    ]),
                                  ),
                                  PopupMenuItem(
                                    value: 'save',
                                    child: Row(children: [
                                      Icon(Icons.save_rounded, size: 15, color: Color(0xFF4ADE80)),
                                      SizedBox(width: 8),
                                      Text('Save Project (Ctrl+S)', style: TextStyle(fontSize: 12)),
                                    ]),
                                  ),
                                  PopupMenuItem(
                                    value: 'save_as',
                                    child: Row(children: [
                                      Icon(Icons.save_as_rounded, size: 15, color: Colors.white70),
                                      SizedBox(width: 8),
                                      Text('Save Project As...', style: TextStyle(fontSize: 12)),
                                    ]),
                                  ),
                                  PopupMenuDivider(),
                                  PopupMenuItem(
                                    value: 'relink',
                                    child: Row(children: [
                                      Icon(Icons.link_rounded, size: 15, color: Color(0xFFFBBF24)),
                                      SizedBox(width: 8),
                                      Text('Relink Missing Media...', style: TextStyle(fontSize: 12)),
                                    ]),
                                  ),
                                  PopupMenuItem(
                                    value: 'autosave',
                                    child: Row(children: [
                                      Icon(Icons.history_rounded, size: 15, color: Color(0xFF22D3EE)),
                                      SizedBox(width: 8),
                                      Text('Restore Auto-Save Version...', style: TextStyle(fontSize: 12)),
                                    ]),
                                  ),
                                  PopupMenuDivider(),
                                  PopupMenuItem(
                                    value: 'shortcuts',
                                    child: Row(children: [
                                      Icon(Icons.keyboard_rounded, size: 15, color: Colors.white70),
                                      SizedBox(width: 8),
                                      Text('Keyboard Shortcuts...', style: TextStyle(fontSize: 12)),
                                    ]),
                                  ),
                                ],
                                child: Container(
                                  height: 28,
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                  decoration: BoxDecoration(
                                    color: th.bgSurface,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: th.border),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Project',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: th.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      Icon(Icons.keyboard_arrow_down_rounded,
                                          size: 15, color: th.textMuted),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Tooltip(
                                message: 'Show or Hide Project Resources Panel',
                                child: InkWell(
                                  onTap: () => setState(() =>
                                      _showResourcesPanel = !_showResourcesPanel),
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    height: 28,
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    decoration: BoxDecoration(
                                      color: _showResourcesPanel
                                          ? th.accent.withAlpha(26)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: _showResourcesPanel
                                            ? th.accent.withAlpha(90)
                                            : th.border,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.perm_media_rounded,
                                            size: 13,
                                            color: _showResourcesPanel
                                                ? th.accentSoft
                                                : th.textMuted),
                                        const SizedBox(width: 5),
                                        Text(
                                          'Resources',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w500,
                                            color: _showResourcesPanel
                                                ? th.textPrimary
                                                : th.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Tooltip(
                                message: 'Command Palette — Search Any Tool or Action (Ctrl+K / Ctrl+P)',
                                child: InkWell(
                                  onTap: _showCommandPaletteDialog,
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    height: 28,
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    decoration: BoxDecoration(
                                      color: th.bgSurface,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: th.border),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.search_rounded,
                                            size: 13.5, color: th.accentSoft),
                                        const SizedBox(width: 5),
                                        Text(
                                          'Commands',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w500,
                                            color: th.textPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Tooltip(
                                message: 'Searchable Help Guide',
                                child: InkWell(
                                  onTap: () => showDialog<void>(
                                    context: context,
                                    builder: (_) => const InAppHelpViewer(),
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    height: 28,
                                    padding: const EdgeInsets.symmetric(horizontal: 7),
                                    decoration: BoxDecoration(
                                      color: th.bgSurface,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: th.border),
                                    ),
                                    child: Icon(Icons.help_outline_rounded,
                                        size: 15, color: th.accentSoft),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Tooltip(
                                message: 'Multi-Cam Podcast Studio (2–4 Cameras + AI Auto-Switch • Zero-Lag Grid)',
                                child: InkWell(
                                  onTap: _isAnyBusy ? null : _openMultiCamStudio,
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    height: 28,
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFA855F7).withAlpha(28),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: const Color(0xFFA855F7).withAlpha(115),
                                      ),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.grid_view_rounded,
                                            size: 13, color: Color(0xFFD8B4FE)),
                                        SizedBox(width: 5),
                                        Text(
                                          'Multi-Cam',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFFE9D5FF),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (_exportQueue.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Tooltip(
                                  message: 'Open Export Queue (${_exportQueue.length} jobs)',
                                  child: InkWell(
                                    onTap: _showExportQueueDialog,
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      height: 28,
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                      decoration: BoxDecoration(
                                        color: th.accent.withAlpha(32),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: th.accent.withAlpha(135),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.queue_play_next_rounded,
                                              size: 13.5, color: th.accentSoft),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Queue (${_exportQueue.length})',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.bold,
                                              color: th.accentSoft,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(width: 8),

                      // CENTER ZONE: Project Name + Sequence Specs + Saved / Unsaved Status Badge
                      Expanded(
                        flex: 4,
                        child: Center(
                          child: Container(
                            height: 28,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: th.bgInput,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: th.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: !_hasTimelineContent
                                        ? th.textMuted.withAlpha(140)
                                        : (_hasUnsavedChanges
                                            ? const Color(0xFFFBBF24)
                                            : const Color(0xFF22C55E)),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    '${_currentProjectPath != null ? p.basenameWithoutExtension(_currentProjectPath!) : _activeSequenceName}'
                                    '${_videoResolutionBadge.isNotEmpty ? "  •  $_videoResolutionBadge" : ""}'
                                    '  •  ${_currentVideoFps.round()}fps',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontFamily: 'Consolas',
                                      color: th.textPrimary,
                                    ),
                                  ),
                                ),
                                if (_hasTimelineContent) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 1.5),
                                    decoration: BoxDecoration(
                                      color: _hasUnsavedChanges
                                          ? const Color(0xFFFBBF24).withAlpha(32)
                                          : const Color(0xFF22C55E).withAlpha(28),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      _hasUnsavedChanges ? 'Unsaved' : 'Saved',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: _hasUnsavedChanges
                                            ? const Color(0xFFFBBF24)
                                            : const Color(0xFF4ADE80),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(width: 8),

                      IconButton(
                        tooltip: 'AI Editing Agent',
                        icon: const Icon(Icons.smart_toy, size: 18),
                        onPressed: _openAgent,
                      ),
                      // 3-Theme Live Switcher (Obsidian Pro / Premiere Graphite / Midnight Neon)
                      PopupMenuButton<String>(
                        tooltip: 'Switch Studio Theme (${th.name})',
                        color: th.bgPanel,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(color: th.borderStrong),
                        ),
                        onSelected: (themeId) {
                          setState(() {
                            StudioTheme.setTheme(themeId);
                            _statusMessage =
                                'Theme switched to ${StudioTheme.current.name}';
                          });
                        },
                        itemBuilder: (_) => [
                          for (final item in StudioTheme.all)
                            PopupMenuItem(
                              value: item.id,
                              child: Row(
                                children: [
                                  Container(
                                    width: 14,
                                    height: 14,
                                    decoration: BoxDecoration(
                                      color: item.bgPanel,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: item.accent,
                                        width: 2.5,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          item.name,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: item.id == th.id
                                                ? FontWeight.bold
                                                : FontWeight.w500,
                                            color: Colors.white,
                                          ),
                                        ),
                                        Text(
                                          item.subtitle,
                                          style: const TextStyle(
                                            fontSize: 11.0,
                                            color: Colors.white54,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (item.id == th.id)
                                    Icon(Icons.check_rounded,
                                        size: 14, color: item.accent),
                                ],
                              ),
                            ),
                        ],
                        child: Container(
                          height: 25,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: th.bgSurface,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: th.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.palette_outlined,
                                  size: 12.5, color: th.accentSoft),
                              const SizedBox(width: 4.5),
                              Text(
                                th.name.split(' ').first,
                                style: TextStyle(
                                  fontSize: 11.0,
                                  fontWeight: FontWeight.w500,
                                  color: th.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),

                      // Clean Studio Settings Popover (GPU Engine, Output Folder, Batch Mode & Clear)
                      PopupMenuButton<String>(
                        enabled: !_isProcessing,
                        tooltip:
                            'Studio Settings (GPU: ${_gpuMode.toUpperCase()} • Output: ${_outputFolder == null ? "Auto" : p.basename(_outputFolder!)} • Batch: ${_batchMode ? "ON" : "OFF"})',
                        color: th.bgPanel,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(color: th.borderStrong),
                        ),
                        onSelected: (action) async {
                          if (action == 'gpu_cpu' ||
                              action == 'gpu_nvenc' ||
                              action == 'gpu_qsv') {
                            final mode = action.replaceFirst('gpu_', '');
                            setState(() {
                              _gpuMode = mode;
                              FFmpegService.gpuMode = _gpuMode;
                              _statusMessage =
                                  'Encoder: ${_gpuMode.toUpperCase()}';
                            });
                          } else if (action == 'pick_output') {
                            await _pickOutputFolder();
                          } else if (action == 'reset_output') {
                            _clearOutputFolder();
                          } else if (action == 'toggle_batch') {
                            setState(() => _batchMode = !_batchMode);
                          } else if (action == 'open_palette') {
                            await _showCommandPaletteDialog();
                          } else if (action == 'open_queue') {
                            await _showExportQueueDialog();
                          } else if (action == 'batch_guard_settings') {
                            final guardDir = _outputFolder ??
                                (_activePreviewClip != null
                                    ? p.dirname(_activePreviewClip!.path)
                                    : (Platform.environment['USERPROFILE'] ??
                                        Directory.systemTemp.path));
                            await BatchGuardSettingsDialog.show(
                              context,
                              activeOutputDirectory: guardDir,
                              protectedSourcePaths: {
                                for (final c in _clips) c.path,
                                for (final l in _layers)
                                  if (l.content.isNotEmpty) l.content,
                                for (final m in _mediaPool) m.path,
                              },
                            );
                          } else if (action == 'auto_reframe') {
                            await _showAutoReframeDialog();
                          } else if (action == 'relink_media') {
                            await _showRelinkMissingMediaDialog();
                          } else if (action == 'autosave_versions') {
                            await _showAutosaveVersionsDialog();
                          } else if (action == 'clear_timeline') {
                            _pushHistory();
                            await _resetProjectState(
                              clearMediaPool: false,
                              resetSequences: false,
                              resetHistory: false,
                            );
                            _setStatus('Timeline cleared (Ctrl+Z to Undo).');
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'gpu_cpu',
                            child: Row(children: [
                              Icon(
                                _gpuMode == 'cpu'
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_off_rounded,
                                size: 14,
                                color: _gpuMode == 'cpu'
                                    ? th.accent
                                    : Colors.white54,
                              ),
                              const SizedBox(width: 8),
                              const Text('Render: CPU (x264)',
                                  style: TextStyle(fontSize: 11.5)),
                            ]),
                          ),
                          PopupMenuItem(
                            value: 'gpu_nvenc',
                            child: Row(children: [
                              Icon(
                                _gpuMode == 'nvenc'
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_off_rounded,
                                size: 14,
                                color: _gpuMode == 'nvenc'
                                    ? Colors.greenAccent
                                    : Colors.white54,
                              ),
                              const SizedBox(width: 8),
                              const Text('GPU: NVIDIA NVENC',
                                  style: TextStyle(fontSize: 11.5)),
                            ]),
                          ),
                          PopupMenuItem(
                            value: 'gpu_qsv',
                            child: Row(children: [
                              Icon(
                                _gpuMode == 'qsv'
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_off_rounded,
                                size: 14,
                                color: _gpuMode == 'qsv'
                                    ? Colors.greenAccent
                                    : Colors.white54,
                              ),
                              const SizedBox(width: 8),
                              const Text('GPU: Intel QSV',
                                  style: TextStyle(fontSize: 11.5)),
                            ]),
                          ),
                          const PopupMenuDivider(),
                          PopupMenuItem(
                            value: 'pick_output',
                            child: Row(children: [
                              Icon(Icons.folder_open_rounded,
                                  size: 14, color: th.accentSoft),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _outputFolder == null
                                      ? 'Output Folder: Auto (Choose...)'
                                      : 'Output: ${p.basename(_outputFolder!)} (Change)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                              ),
                            ]),
                          ),
                          if (_outputFolder != null)
                            const PopupMenuItem(
                              value: 'reset_output',
                              child: Row(children: [
                                Icon(Icons.restart_alt_rounded,
                                    size: 14, color: Colors.white60),
                                SizedBox(width: 8),
                                Text('Reset Output to Auto',
                                    style: TextStyle(fontSize: 11.5)),
                              ]),
                            ),
                          PopupMenuItem(
                            value: 'toggle_batch',
                            child: Row(children: [
                              Icon(
                                _batchMode
                                    ? Icons.check_box_rounded
                                    : Icons.check_box_outline_blank_rounded,
                                size: 14,
                                color: _batchMode ? th.accent : Colors.white54,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Batch Mode (${_batchMode ? "ON" : "OFF"})',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ]),
                          ),
                          const PopupMenuDivider(),
                          const PopupMenuItem(
                            value: 'open_palette',
                            child: Row(children: [
                              Icon(Icons.search_rounded,
                                  size: 14, color: Color(0xFF22D3EE)),
                              SizedBox(width: 8),
                              Text('Command Palette (Ctrl+Shift+P)',
                                  style: TextStyle(fontSize: 11.5)),
                            ]),
                          ),
                          const PopupMenuItem(
                            value: 'open_queue',
                            child: Row(children: [
                              Icon(Icons.queue_play_next_rounded,
                                  size: 14, color: Color(0xFF22D3EE)),
                              SizedBox(width: 8),
                              Text('Export Queue (16:9 + 9:16)',
                                  style: TextStyle(fontSize: 11.5)),
                            ]),
                          ),
                          const PopupMenuItem(
                            value: 'batch_guard_settings',
                            child: Row(children: [
                              Icon(Icons.shield_rounded,
                                  size: 14, color: Color(0xFFFBBF24)),
                              SizedBox(width: 8),
                              Text('Batch Render Guard (Disk & Thermal)',
                                  style: TextStyle(fontSize: 11.5)),
                            ]),
                          ),
                          const PopupMenuItem(
                            value: 'auto_reframe',
                            child: Row(children: [
                              Icon(Icons.center_focus_strong_rounded,
                                  size: 14, color: Color(0xFFA855F7)),
                              SizedBox(width: 8),
                              Text('Smart Auto-Reframe (9:16 / 1:1)',
                                  style: TextStyle(fontSize: 11.5)),
                            ]),
                          ),
                          const PopupMenuItem(
                            value: 'relink_media',
                            child: Row(children: [
                              Icon(Icons.link_rounded,
                                  size: 14, color: Color(0xFFFBBF24)),
                              SizedBox(width: 8),
                              Text('Relink Missing Media...',
                                  style: TextStyle(fontSize: 11.5)),
                            ]),
                          ),
                          const PopupMenuItem(
                            value: 'autosave_versions',
                            child: Row(children: [
                              Icon(Icons.history_rounded,
                                  size: 14, color: Color(0xFF4ADE80)),
                              SizedBox(width: 8),
                              Text('Restore Auto-Save Version...',
                                  style: TextStyle(fontSize: 11.5)),
                            ]),
                          ),
                          if (hasVideos ||
                              _layers.isNotEmpty ||
                              _mediaPool.isNotEmpty) ...[
                            const PopupMenuDivider(),
                            const PopupMenuItem(
                              value: 'clear_timeline',
                              child: Row(children: [
                                Icon(Icons.delete_sweep_rounded,
                                    size: 14, color: Colors.redAccent),
                                SizedBox(width: 8),
                                Text('Clear Timeline',
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        color: Colors.redAccent)),
                              ]),
                            ),
                          ],
                        ],
                        child: Container(
                          height: 25,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: th.bgSurface,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: th.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.tune_rounded,
                                  size: 12.5, color: th.textMuted),
                              if (_gpuMode != 'cpu' ||
                                  _outputFolder != null) ...[
                                const SizedBox(width: 4),
                                Container(
                                  width: 5,
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: th.accent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),

                      // Clean Ghost Import Button
                      Tooltip(
                        message: 'Import Video, Audio, Image or SRT Media',
                        child: InkWell(
                          onTap: _isProcessing ? null : _pickVideos,
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            height: 28,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: th.bgSurface,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: th.borderStrong),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.add_rounded,
                                    size: 14, color: th.textPrimary),
                                const SizedBox(width: 4),
                                Text(
                                  'Import',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: th.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Primary Hero CTA: Export Button (Prominent Focal Accent!)
                      const SizedBox(width: 8),
                      Tooltip(
                        message: hasVideos
                            ? 'Export Video or Add to Export Queue (Ctrl+E)'
                            : 'Add a video clip to timeline to enable Export',
                        child: InkWell(
                          onTap: (_isProcessing || !hasVideos)
                              ? null
                              : _exportTimeline,
                          borderRadius: BorderRadius.circular(6),
                          child: Opacity(
                            opacity: hasVideos ? 1.0 : 0.45,
                            child: Container(
                              height: 28,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(
                                color: th.accent,
                                borderRadius: BorderRadius.circular(6),
                                boxShadow: hasVideos
                                    ? [
                                        BoxShadow(
                                          color: th.accent.withAlpha(75),
                                          blurRadius: 8,
                                          offset: const Offset(0, 1),
                                        ),
                                      ]
                                    : null,
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.movie_creation_rounded,
                                      size: 13.5, color: Colors.black),
                                  SizedBox(width: 5),
                                  Text(
                                    'Export',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.black,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        body: DropTarget(
          onDragEntered: (_) => setState(() => _isDragging = true),
          onDragExited: (_) => setState(() => _isDragging = false),
          onDragDone: (details) async {
            const validExts = {
              '.mp4',
              '.mov',
              '.mkv',
              '.avi',
              '.webm',
              '.flv',
              '.wmv',
              '.mp3',
              '.wav',
              '.m4a',
              '.aac',
              '.ogg',
              '.flac',
              '.png',
              '.jpg',
              '.jpeg',
              '.webp',
              '.srt',
            };
            final dropped = details.files
                .map((f) => f.path)
                .where(
                    (path) => validExts.contains(p.extension(path).toLowerCase()))
                .toList();
            setState(() => _isDragging = false);
            for (final path in dropped) {
              _addFileToMediaPool(path);
            }
          },
          child: Stack(
            children: [
              LayoutBuilder(
                builder: (context, bodyConstraints) {
                  final totalH = bodyConstraints.maxHeight.clamp(300.0, 4000.0);
                  final timelineFlex = (_timelineHeightFraction * 1000).round();
                  final topFlex =
                      ((1.0 - _timelineHeightFraction) * 1000).round();

                  return Column(
                    children: [
                      const BatchCooldownBanner(),
                      Expanded(
                        flex: _isFullScreen ? 1000 : topFlex,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!_isFullScreen &&
                                _showResourcesPanel &&
                                _resourcesExpanded)
                              Expanded(
                                child: _buildProjectResourcesPanel(
                                  isExpandedMode: true,
                                  availableWidth:
                                      (bodyConstraints.maxWidth - 20.0)
                                          .clamp(400.0, 3840.0),
                                ),
                              ),
                            if (!_isFullScreen &&
                                _showResourcesPanel &&
                                !_resourcesExpanded) ...[
                              _buildProjectResourcesPanel(),
                              MouseRegion(
                                cursor: SystemMouseCursors.resizeLeftRight,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onHorizontalDragUpdate: (d) {
                                    setState(() {
                                      _resourcesPanelWidth =
                                          (_resourcesPanelWidth + d.delta.dx)
                                              .clamp(240.0, 640.0);
                                    });
                                  },
                                  child: Container(
                                    width: 6,
                                    margin:
                                        const EdgeInsets.fromLTRB(0, 8, 0, 2),
                                    alignment: Alignment.center,
                                    color: Colors.transparent,
                                    child: Container(
                                      width: 2.2,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: Colors.white.withAlpha(45),
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],

                            if (_isFullScreen ||
                                !_showResourcesPanel ||
                                !_resourcesExpanded)
                              Expanded(
                              child: _buildCenterPreviewPanel(context),
                            ),

                            if (!_isFullScreen &&
                                !(_showResourcesPanel &&
                                    _resourcesExpanded)) ...[
                              MouseRegion(
                                cursor: SystemMouseCursors.resizeLeftRight,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onHorizontalDragUpdate: (d) {
                                    final maxAllowed =
                                        (bodyConstraints.maxWidth * 0.55)
                                            .clamp(280.0, 680.0);
                                    setState(() {
                                      _inspectorPanelWidth =
                                          (_inspectorPanelWidth - d.delta.dx)
                                              .clamp(260.0, maxAllowed)
                                              .toDouble();
                                    });
                                  },
                                  child: Container(
                                    width: 6,
                                    margin:
                                        const EdgeInsets.fromLTRB(0, 8, 0, 2),
                                    alignment: Alignment.center,
                                    color: Colors.transparent,
                                    child: Container(
                                      width: 2.2,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: Colors.white.withAlpha(45),
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: _inspectorPanelWidth
                                    .clamp(
                                      260.0,
                                      (bodyConstraints.maxWidth * 0.55)
                                          .clamp(280.0, 680.0),
                                    )
                                    .toDouble(),
                                child: Container(
                                  margin:
                                      const EdgeInsets.fromLTRB(0, 8, 10, 2),
                                  decoration: BoxDecoration(
                                    color: th.bgPanel,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: th.border),
                                  ),
                                  child: Column(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.fromLTRB(
                                            4, 4, 4, 0),
                                        decoration: BoxDecoration(
                                          color: th.bgHeader,
                                          borderRadius:
                                              const BorderRadius.vertical(
                                                  top: Radius.circular(10)),
                                        ),
                                        child: Row(
                                          children: [
                                            _buildTabButton(0,
                                                Icons.tune_rounded, 'Props'),
                                            _buildTabButton(
                                                1,
                                                Icons.text_fields_rounded,
                                                'Text'),
                                            _buildTabButton(
                                                2,
                                                Icons.auto_fix_high_rounded,
                                                'Edit'),
                                            _buildTabButton(
                                                3,
                                                Icons.movie_filter_rounded,
                                                'Video'),
                                            _buildTabButton(
                                                4,
                                                Icons.audiotrack_rounded,
                                                'Audio'),
                                            _buildTabButton(
                                                5,
                                                Icons.photo_library_rounded,
                                                'Images'),
                                            _buildTabButton(
                                                6,
                                                Icons.auto_awesome_rounded,
                                                'Pro'),
                                            _buildTabButton(7,
                                                Icons.smart_toy_rounded, 'AI'),
                                          ],
                                        ),
                                      ),
                                      Divider(
                                          height: 1,
                                          color: Colors.white.withAlpha(18)),
                                      Expanded(
                                        child: Theme(
                                          data: _buildCompactInspectorTheme(
                                              context),
                                          child: SingleChildScrollView(
                                            padding: const EdgeInsets.all(8),
                                            child: _buildSelectedTabContent(
                                                hasVideos),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (!_isFullScreen)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeUpDown,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onVerticalDragUpdate: (d) {
                              setState(() {
                                _timelineHeightFraction =
                                    (_timelineHeightFraction -
                                            (d.delta.dy / totalH))
                                        .clamp(0.22, 0.72);
                              });
                            },
                            child: Container(
                              height: 6,
                              width: double.infinity,
                              alignment: Alignment.center,
                              color: Colors.transparent,
                              child: Container(
                                width: 42,
                                height: 2.5,
                                decoration: BoxDecoration(
                                  color: Colors.white.withAlpha(50),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                          ),
                        ),

                      if (!_isFullScreen)
                        Expanded(
                          flex: timelineFlex,
                          child: Column(
                            children: [
                              _buildSequenceTabBar(),
                              Expanded(
                                child: TimelinePanel(
                            controller: _timelineController,
                            clips: _clips,
                            selectedClipId: _selectedClipId,
                            selectedClipTarget: _selectedClipTarget,
                            layers: _layers,
                            selectedLayerId: _selectedLayerId,
                            captions: _captions,
                            selectedCaptionId: _selectedCaptionId,
                            captionTrackVisible: _captionStyle.isVisible,
                            extraCaptionTracks: _extraCaptionTracks,
                            activeCaptionTrackId: _activeCaptionTrackId,
                            markers: _markers,
                            previewPath: _previewPath,
                            sequenceId: _sequences.isNotEmpty &&
                                    _activeSequenceIndex >= 0 &&
                                    _activeSequenceIndex < _sequences.length
                                ? _sequences[_activeSequenceIndex].id
                                : null,
                            projectResetToken: _projectResetToken,
                            currentPos: _currentPos,
                            playheadPosListenable: _playheadPosNotifier,
                            totalDur: _totalDur,
                            totalSec: _totalSec,
                            isPlaying: _isPlaying,
                            isProcessing: _isProcessing,
                            pixelsPerSecond: _pixelsPerSecond,
                            selectedTransition: _selectedTransition,
                            cutTransitionsByClipId: _cutTransitionsByClipId,
                            cutDurationsByClipId: _cutDurationsByClipId,
                            selectedCutClipId: _selectedCutClipId,
                            isDraggingTransition: _isDraggingTransition,
                            onDropCutTransition: (leftClipId, trId) {
                              _pushHistory();
                              setState(() {
                                _cutTransitionsByClipId[leftClipId] = trId;
                                _cutDurationsByClipId.putIfAbsent(
                                    leftClipId, () => _transitionDuration);
                                _selectedCutClipId = leftClipId;
                                _selectedTransition = trId;
                                _isDraggingTransition = false;
                                _statusMessage =
                                    'Dropped "$trId" onto cut (${(_cutDurationsByClipId[leftClipId] ?? _transitionDuration).toStringAsFixed(1)}s • Ctrl+Z Undo)';
                                _showStatusCard = true;
                              });
                            },
                            onSelectCutTransition: (leftClipId) {
                              setState(() {
                                _selectedCutClipId = leftClipId;
                                _selectedTab = 2; // Open Edit Tab right on Transitions!
                                final existing =
                                    _cutTransitionsByClipId[leftClipId];
                                if (existing != null && existing != 'none') {
                                  _selectedTransition = existing;
                                }
                                _statusMessage = 'Editing cut transition';
                              });
                            },
                            onRemoveCutTransition: (leftClipId) {
                              _pushHistory();
                              setState(() {
                                _cutTransitionsByClipId.remove(leftClipId);
                                _cutDurationsByClipId.remove(leftClipId);
                                if (_selectedCutClipId == leftClipId) {
                                  _selectedCutClipId = null;
                                }
                                _statusMessage =
                                    'Removed cut transition (Ctrl+Z Undo)';
                                _showStatusCard = true;
                              });
                            },
                            canUndo: _undoStack.isNotEmpty || _hasPendingHistoryChange,
                            canRedo: _redoStack.isNotEmpty,
                            autoDucking: _autoDucking,
                            onPlayPause: _togglePlayPause,
                            onBladeSplit: _runBladeSplit,
                            onAddLayer: _handleAddLayerAction,
                            onPopulateEmptyTrack: _populateEmptyTrack,
                            onAddShape: _addShapeLayer,
                            onImportSrt: _importSrtToTimeline,
                            onAddCaptionAtPlayhead: _addCaptionAtPlayhead,
                            onSelectCaption: (cap) =>
                                _selectCaption(cap, trackId: 'C1'),
                            onDeleteCaption: (cap) =>
                                _deleteCaption(cap, trackId: 'C1'),
                            onToggleCaptionTrackVisibility: () {
                              _pushHistory();
                              setState(() {
                                _captionStyle.isVisible =
                                    !_captionStyle.isVisible;
                              });
                            },
                            onSelectCaptionTrack: (tid) => setState(() {
                              _activeCaptionTrackId = tid;
                              _selectedTab = 1;
                            }),
                            onSelectExtraCaption: (tid, cap) =>
                                _selectCaption(cap, trackId: tid),
                            onDeleteExtraCaption: (tid, cap) =>
                                _deleteCaption(cap, trackId: tid),
                            onToggleExtraCaptionTrackVisibility: (tid) {
                              _pushHistory();
                              setState(() {
                                final t = _findExtraCaptionTrack(tid);
                                if (t != null) {
                                  t.style.isVisible = !t.style.isVisible;
                                }
                              });
                            },
                            onDeleteExtraCaptionTrack: _deleteExtraCaptionTrack,
                            onExportTimeline: _exportTimeline,
                            onZoomChanged: (v) =>
                                setState(() => _pixelsPerSecond = v),
                            onZoomIn: () => setState(() => _pixelsPerSecond =
                                (_pixelsPerSecond * 1.25).clamp(0.5, 150.0)),
                            onZoomOut: () => setState(() => _pixelsPerSecond =
                                (_pixelsPerSecond * 0.80).clamp(0.5, 150.0)),
                            onSeek: _seekToSeconds,
                            onSelectClip: _selectClip,
                            onToggleClipLink: (clip) {
                              _pushHistory();
                              setState(() {
                                clip.isAudioLinked = !clip.isAudioLinked;
                                _statusMessage = clip.isAudioLinked
                                    ? 'Linked V1 Video & A1 Audio'
                                    : 'Unlinked A1 Audio';
                              });
                            },
                            onDeleteClip: (clip) {
                              if (_isProcessing) return;
                              _pushHistory();
                              setState(() {
                                _clips.removeWhere((c) => c.id == clip.id);
                                _pruneOrphanedTransitions();
                                if (_selectedClipId == clip.id) {
                                  _selectedClipId = _clips.isNotEmpty
                                      ? _clips.first.id
                                      : null;
                                }
                                _statusMessage = 'Deleted clip: ${clip.name}';
                              });
                              _syncPreviewAfterTimelineEdit();
                            },
                            onDeleteClipAudio: (clip) {
                              _pushHistory();
                              setState(() {
                                clip.hasAudio = false;
                                _selectedClipTarget = 'video';
                                _statusMessage =
                                    'Removed A1 Audio from ${clip.name}';
                              });
                              _player.setVolume(0.0);
                            },
                            onDuplicateClip: _duplicateClip,
                            onChangeClipSpeed: _changeClipSpeed,
                            onToggleClipMute: _toggleClipMute,
                            onSelectLayer: _selectLayer,
                            onToggleVisibility: (idx) {
                              _pushHistory();
                              setState(() => _layers[idx].isVisible =
                                  !_layers[idx].isVisible);
                              _syncAudioLayerPlayers(_currentSec);
                            },
                            onDeleteLayer: (idx) {
                              _pushHistory();
                              setState(() {
                                final id = _layers[idx].id;
                                if (_selectedLayerId == id) {
                                  _selectedLayerId = null;
                                }
                                _layerStyles.remove(id);
                                _layerFontFamilies.remove(id);
                                _layers.removeAt(idx);
                              });
                              _syncPreviewAfterTimelineEdit();
                            },
                            onLayerChanged: () {
                              setState(() {});
                              _syncAudioLayerPlayers(_currentSec);
                              _markHistoryDirty();
                            },
                            onDropResource: (path) =>
                                _addMediaToTimeline(path, autoPlay: false),
                            onMoveClipTrack: _handleMoveClipTrack,
                            onMoveLayerTrack: _handleMoveLayerTrack,
                            onMoveLayerToAudioTrack:
                                _handleMoveLayerToAudioTrack,
                            onUndo: _undo,
                            onRedo: _redo,
                            onSaveProject: _saveProject,
                            onLoadProject: _loadProject,
                            onToggleAutoDucking: (v) {
                              _pushHistory();
                              setState(() {
                                _autoDucking = v;
                                _statusMessage =
                                    v ? 'Auto-Ducking ON' : 'Auto-Ducking OFF';
                              });
                            },
                            onAddMarker: (tSec) =>
                                _showMarkerDialog(atSec: tSec),
                            onEditMarker: (mk) =>
                                _showMarkerDialog(existing: mk),
                            onDeleteMarker: _deleteMarker,
                            onNestLayers: (ids) =>
                                _showNestLayersDialog(preselectedIds: ids),
                            onUnnestLayer: (idx) {
                              if (idx >= 0 && idx < _layers.length) {
                                _unnestLayer(_layers[idx]);
                              }
                            },
                            onCopySelected: _copySelected,
                            onPasteAtPlayhead: _pasteAtPlayhead,
                            onDuplicateSelected: _duplicateSelected,
                            onDuplicateLayer: _duplicateLayer,
                            onAltDuplicateClip: _altDuplicateClip,
                            onAltDuplicateLayer: _altDuplicateLayer,
                            onSynchronize: _handleTimelineSynchronize,
                            onCreateClippingMask: _handleCreateClippingMask,
                            onReleaseClippingMask: _handleReleaseClippingMask,
                            onOpenMultiCam: _openMultiCamStudio,
                            onRazorSplitAt: _handleRazorSplitAt,
                            onRippleDeleteClip: _rippleDeleteClip,
                            onRippleDeleteLayer: _rippleDeleteLayer,
                            onRemoveClipGreenScreen: (clip) =>
                                _handleRemoveVideoGreenScreen(
                              clip.path,
                              targetClip: clip,
                            ),
                            onRemoveLayerGreenScreen: (idx) {
                              if (idx >= 0 && idx < _layers.length) {
                                _handleRemoveVideoGreenScreen(
                                  _layers[idx].content,
                                  targetLayer: _layers[idx],
                                );
                              }
                            },
                            onRippleDeleteGap: _rippleDeleteGap,
                            onRippleShift: _rippleShiftDownstream,
                            onAddTextAtTime: _addTextLayerAtTime,
                            v1TrackVisible: _v1TrackVisible,
                            onToggleV1Visibility: () {
                              setState(() => _v1TrackVisible = !_v1TrackVisible);
                            },
                            fps: _currentVideoFps,
                            onInteractionEnd: _flushPendingHistory,
                            onInOutChanged: (inSec, outSec) {
                              setState(() {
                                _timelineInSec = inSec;
                                _timelineOutSec = outSec;
                                if (inSec != null || outSec != null) {
                                  final r = _resolvedInOutRange();
                                  _statusMessage = r != null
                                      ? 'Work Area Set: ${_formatDuration(Duration(milliseconds: (r.start * 1000).round()))} → ${_formatDuration(Duration(milliseconds: (r.end * 1000).round()))} (${(r.end - r.start).toStringAsFixed(1)}s) — Ready for Range Export!'
                                      : 'Mark In / Out updated.';
                                  _showStatusCard = true;
                                } else {
                                  _statusMessage = 'Cleared Mark In / Out range.';
                                }
                              });
                            },
                            onClipVolumeChanged: (clip, vol) {
                              if (_activePreviewClip?.id == clip.id) {
                                final effVol =
                                    (!clip.hasAudio || clip.isAudioMuted)
                                        ? 0.0
                                        : (_volume * vol)
                                            .clamp(0.0, 100.0)
                                            .toDouble();
                                _player.setVolume(effVol);
                              }
                            },
                          ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
              _buildCornerProgressWidget(),
            ],
          ),
        ),
      );
      }),
        ),
        ),
        if (_imageStudioMounted)
          Positioned.fill(
            child: Offstage(
              offstage: !_showImageStudio,
              child: ImageEditorStudio(
                initialImagePath: _activeImageForStudio,
                projectImagePaths: _projectImagePaths,
                onClose: () => setState(() {
                  _showImageStudio = false;
                  if (_selectedTab == 5) _selectedTab = 0;
                }),
                onSendToTimeline: _handleSendFromImageStudio,
                onImageExported: (savedPath) {
                  _addFileToMediaPool(savedPath);
                  setState(() {
                    _lastOutputPath = savedPath;
                    _statusMessage =
                        'Image Studio saved: ${p.basename(savedPath)}';
                    _showStatusCard = true;
                  });
                },
                onStatusMessage: (m) {
                  if (mounted) _statusMessage = m;
                },
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTabButton(int index, IconData icon, String label) {
    final isSelected = _selectedTab == index;
    final th = StudioTheme.current;
    final int tabFlex = label.length >= 6
        ? 14
        : (label.length >= 5 ? 12 : (label.length <= 3 ? 8 : 10));
    return Expanded(
      flex: tabFlex,
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: () {
            if (index == 5) {
              setState(() => _selectedTab = 5);
              _openImageEditorStudio();
              return;
            }
            setState(() => _selectedTab = index);
          },
          borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.fromLTRB(1, 5, 1, 5),
            decoration: BoxDecoration(
              color: isSelected ? th.accent.withAlpha(16) : Colors.transparent,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(6)),
              border: Border(
                bottom: BorderSide(
                  color: isSelected ? th.accent : Colors.transparent,
                  width: 2.0,
                ),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon,
                    size: 13, color: isSelected ? th.accentSoft : th.textMuted),
                const SizedBox(height: 2.5),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected ? th.textPrimary : th.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _resetColorGradingGroup() {
    if (_isProcessing) return;
    _pushHistory();
    setState(() {
      _selectedColorPreset = 'Default (Reset)';
      _activeCustomColorPresetId = null;
      _brightness = 0.0;
      _contrast = 1.0;
      _saturation = 1.0;
      _colorWarmth = 0.0;
      _colorVignette = 0.0;
      _colorSharpen = 0.0;
      _colorBeforeAfter = false;
      _colorSplitScreen = false;
      _customLutPath = null;
      _selectedBuiltInLutId = null;
      _activeLutPreviewMatrix = null;
      _lutIntensity = 1.0;
      _autoColorDiagnosis = null;
      _statusMessage = 'Color Grading reset to default.';
      _showStatusCard = true;
    });
  }

  void _resetFilmFxGroup() {
    if (_isProcessing) return;
    _pushHistory();
    setState(() {
      _filmGrain = 0.0;
      _softGlow = 0.0;
      _rgbSplit = 0.0;
      _statusMessage = 'Film FX reset to default.';
      _showStatusCard = true;
    });
  }

  void _resetCinematicBarsGroup() {
    if (_isProcessing) return;
    _pushHistory();
    setState(() {
      _cinematicBarsEnabled = false;
      _cinematicBarsRatio = 0.10;
      _cinematicBarsFocus = 0.80;
      _statusMessage = 'Cinematic Bars reset to default.';
      _showStatusCard = true;
    });
  }

  void _resetFadeGroup() {
    if (_isProcessing) return;
    _pushHistory();
    setState(() {
      _fadeInSec = 0.0;
      _fadeOutSec = 0.0;
      _fadeColor = 'black';
      _statusMessage = 'Fade In/Out reset to default.';
      _showStatusCard = true;
    });
  }

  Widget _buildToolCard(
    String title,
    Widget child, {
    Color accent = const Color(0xFF22D3EE),
    VoidCallback? onReset,
    bool collapsible = true,
  }) {
    final th = StudioTheme.current;
    final effAccent =
        accent == const Color(0xFF22D3EE) ? th.accentSoft : accent;
    final isCollapsed = collapsible && _collapsedToolCards.contains(title);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: EdgeInsets.fromLTRB(12, 8, 12, isCollapsed ? 8 : 12),
      decoration: BoxDecoration(
        color: th.bgSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: th.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: collapsible
                      ? () => setState(() {
                            if (isCollapsed) {
                              _collapsedToolCards.remove(title);
                            } else {
                              _collapsedToolCards.add(title);
                            }
                          })
                      : null,
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Container(
                          width: 3,
                          height: 13,
                          decoration: BoxDecoration(
                            color: effAccent,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.15,
                              color: th.textPrimary,
                            ),
                          ),
                        ),
                        if (collapsible)
                          Icon(
                            isCollapsed
                                ? Icons.keyboard_arrow_right_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: th.textMuted,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (onReset != null) ...[
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Reset $title',
                  child: InkWell(
                    onTap: _isProcessing ? null : onReset,
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: th.bgInput,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: th.border),
                      ),
                      child: Text(
                        'Reset',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: th.textMuted,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (!isCollapsed) ...[
            const SizedBox(height: 8),
            child,
          ],
        ],
      ),
    );
  }

  Widget _buildFontSelector() {
    final th = StudioTheme.current;
    final displayFont = _customFontPath != null
        ? StudioFontManager.displayNameForPath(_customFontPath,
            fallback: _selectedFontName)
        : _selectedFontName;
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: _isProcessing ? null : () => _openTextFontPicker(),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: th.bgInput,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: th.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.font_download_rounded,
                      size: 13.5, color: th.accentSoft),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      displayFont,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontFamily: _loadedTextFontFamily,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: th.accent.withAlpha(28),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${StudioFontManager.allFonts.length}+',
                      style: TextStyle(
                        fontSize: 11.0,
                        fontWeight: FontWeight.bold,
                        color: th.accentSoft,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        OutlinedButton.icon(
          onPressed: _isProcessing
              ? null
              : () => _pickSingleFile(FileType.custom, ['ttf', 'otf'],
                  (path) => _loadCustomTextFont(path)),
          icon: const Icon(Icons.upload_file_rounded, size: 12.5),
          label: const Text('TTF', style: TextStyle(fontSize: 11.0)),
        ),
      ],
    );
  }

  Widget _buildSelectedTabContent(bool hasVideos) {
    switch (_selectedTab) {
      case 0:
        return PropertiesPanel(
          selectedClip: _selectedClip,
          selectedClipTarget: _selectedClipTarget,
          selectedLayer: _selectedLayer,
          selectedLayerStyle: _selectedLayerId != null
              ? _layerStyles[_selectedLayerId!]
              : null,
          selectedCaption: _selectedCaption,
          captionStyle: _selectedCaptionTrackStyle,
          selectedCaptionTrackId: _selectedCaptionTrackId,
          totalSec: _totalSec,
          currentSec: _currentSec,
          isProcessing: _isProcessing,
          textController: _propTextController,
          onChanged: () {
            setState(() {});
            final c = _selectedClip;
            if (c != null) {
              _player.setVolume(
                  (!c.hasAudio || c.isAudioMuted) ? 0.0 : _volume * c.volume);
              _player.setRate(c.speed);
            }
            _markHistoryDirty();
          },
          onDeleteClip: _deleteSelected,
          onDeleteClipAudio: () {
            final c = _selectedClip;
            if (c != null) {
              _pushHistory();
              setState(() {
                c.hasAudio = false;
                _selectedClipTarget = 'video';
                _statusMessage = 'Audio track (A1) deleted.';
              });
              _player.setVolume(0.0);
            }
          },
          onToggleClipLink: () {
            final c = _selectedClip;
            if (c != null) {
              _pushHistory();
              setState(() => c.isAudioLinked = !c.isAudioLinked);
            }
          },
          onSplitClip: _runBladeSplit,
          onApplyClipEdits: _applySelectedClipEdits,
          onDeleteLayer: _deleteSelected,
          onDeleteCaption: _selectedCaption != null
              ? () => _deleteCaption(_selectedCaption!)
              : null,
          onAddLayer: _handleAddLayerAction,
          onAddShape: _addShapeLayer,
          onSeek: _seekToSeconds,
          onRemoveImageBackground: (layer) =>
              _handleRemoveImageBackground(layer.content, targetLayer: layer),
          onPickLayerCustomFont: (layer) => _pickSingleFile(
            FileType.custom,
            ['ttf', 'otf'],
            (path) async {
              final fam = await StudioFontManager.loadFontFamily(path) ??
                  await _registerLocalFont(path);
              if (fam != null && mounted) {
                _pushHistory();
                setState(() {
                  layer.fontPath = path;
                  _layerFontFamilies[layer.id] = fam;
                  _statusMessage =
                      'Font loaded for "${layer.name}": ${p.basename(path)}';
                });
              }
            },
          ),
          onPickCaptionFont: _openCaptionFontPicker,
          onPickLayerFont: (layer) => _openTextFontPicker(targetLayer: layer),
          loadedCaptionFontFamily: _selectedCaptionTrackId == 'C1'
              ? _loadedCaptionFontFamily
              : _extraCaptionFontFamilies[_selectedCaptionTrackId],
          getLayerFontFamily: (id) => _layerFontFamilies[id],
          onUnnestLayer: _unnestLayer,
          onExtractFromNest: _extractChildFromNest,
          availableMaskLayers: TimelineLayer.flattenVisible(_layers)
              .where((l) =>
                  l.type == 'shape' || l.type == 'image' || l.type == 'text')
              .toList(),
          onUseLayerAsClippingMask: _handleUseLayerAsClippingMask,
          onReleaseClippingMask: _handleReleaseClippingMask,
        );
      case 1:
        return _buildTextAndCaptionsTab(hasVideos);
      case 2:
        return _buildEditTab(hasVideos);
      case 3:
        return _buildVideoTab(hasVideos);
      case 4:
        return _buildAudioTab(hasVideos);
      case 5:
        return _buildImagesLauncherTab();
      case 6:
        return _buildProTab(hasVideos);
      default:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AutoDocumentaryFromUrlPanel(
              isProcessing: _isAnyBusy,
              whisperModel: _whisperModel,
              onStatusUpdate: (busy, status, prog) {
                if (!mounted) return;
                setState(() {
                  _isProcessing = busy;
                  _statusMessage = status;
                  _progress = prog;
                  _showStatusCard = true;
                });
                _syncSpinner();
              },
              onComplete: _addAutoDocumentaryToTimeline,
            ),
            const SizedBox(height: 8),
            DocumentaryStudioPanel(
              isProcessing: _isAnyBusy,
              whisperModel: _whisperModel,
              protectedSourcePaths: {
                for (final c in _clips) c.path,
                for (final l in _layers)
                  if (l.content.isNotEmpty) l.content,
                for (final m in _mediaPool) m.path,
              },
              onStatusUpdate: (busy, status, prog) {
                setState(() {
                  _isProcessing = busy;
                  _statusMessage = status;
                  _progress = prog;
                  _showStatusCard = true;
                });
                _syncSpinner();
              },
              onAssembleToTimeline: ({
                required List<String> clipPaths,
                required bool useCrossfade,
                String? voiceoverPath,
                String? duckedMusicPath,
              }) async {
                final startClipIdx = _clips.length;
                final startSec = _clips.isEmpty ? 0.0 : _clips.last.endSec;
                await _addMultipleMediaToTimeline(clipPaths, autoPlay: false);
                if (!mounted) return;
                if (useCrossfade && clipPaths.length >= 2) {
                  setState(() {
                    final lastCut = math.min(
                      _clips.length - 2,
                      startClipIdx + clipPaths.length - 2,
                    );
                    for (int cIdx = startClipIdx; cIdx <= lastCut; cIdx++) {
                      final leftId = _clips[cIdx].id;
                      _cutTransitionsByClipId[leftId] = 'dissolve';
                      _cutDurationsByClipId[leftId] = 0.4;
                    }
                  });
                }
                if (voiceoverPath != null && File(voiceoverPath).existsSync()) {
                  _addFileToMediaPool(voiceoverPath);
                  final voDur = await ClipService.probeDurationSec(voiceoverPath);
                  if (mounted) {
                    final voLayer = TimelineLayer(
                      id: 'doc_vo_${DateTime.now().microsecondsSinceEpoch}',
                      type: 'audio',
                      name: p.basename(voiceoverPath),
                      content: voiceoverPath,
                      startSec: startSec,
                      endSec: startSec + voDur,
                      position: 'a1',
                      trackLane: 0,
                    )..sourceDurationSec = voDur;
                    setState(() {
                      _layers.add(voLayer);
                      _layerStyles.putIfAbsent(voLayer.id, () => LayerStyle());
                    });
                  }
                }
                if (duckedMusicPath != null && File(duckedMusicPath).existsSync()) {
                  _addFileToMediaPool(duckedMusicPath);
                  final bgmDur =
                      await ClipService.probeDurationSec(duckedMusicPath);
                  if (mounted) {
                    final bgmLayer = TimelineLayer(
                      id: 'doc_bgm_${DateTime.now().microsecondsSinceEpoch}',
                      type: 'audio',
                      name: p.basename(duckedMusicPath),
                      content: duckedMusicPath,
                      startSec: startSec,
                      endSec: startSec + bgmDur,
                      position: 'a2',
                      trackLane: 0,
                    )..sourceDurationSec = bgmDur;
                    setState(() {
                      _layers.add(bgmLayer);
                      _layerStyles.putIfAbsent(bgmLayer.id, () => LayerStyle());
                      _autoDucking = true;
                    });
                  }
                }
                _syncAudioLayerPlayers(_currentSec, forceSeek: true);
              },
              onRenderedVideoReady: (path) async =>
                  await _addMediaToTimeline(path, autoPlay: true),
              onOutputReady: (path) => setState(() {
                _lastOutputPath = path;
                _showStatusCard = true;
              }),
            ),
            const SizedBox(height: 8),
            TranscriptionEngineSettingsCard(
              isBusy: _isAnyBusy,
              onStatus: _setStatus,
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: 8),
            RuleBookSkillsCard(
              isProcessing: _isAnyBusy,
              activeVideoPath: _activePreviewClip?.path,
              activeClipName: _activePreviewClip?.name ?? _activeSequenceName,
              activeDurationSec: _activePreviewClip?.durationSec ??
                  (_playableTimelineEndSec > 0.5 ? _playableTimelineEndSec : 0.0),
              aspectRatioMode: _aspectRatioMode,
              cameraCount: math.max(
                1,
                _layers.where((l) => l.type == 'video').length + 1,
              ),
              captions: _captions,
              onEnsureTranscript: _ensureTranscriptForAutoBRoll,
              onStatusUpdate: (busy, status, prog) {
                setState(() {
                  _isProcessing = busy;
                  _statusMessage = status;
                  _progress = prog;
                  _showStatusCard = true;
                });
                _syncSpinner();
              },
              onVideoReady: (path, {required replaceInPlace}) async {
                final cur = _activePreviewClip;
                if (replaceInPlace && cur != null) {
                  await _replaceClipInTimeline(cur, path, autoPlay: true);
                } else {
                  await _addMediaToTimeline(path, autoPlay: true);
                }
              },
              onOutputReady: (path) => setState(() {
                _lastOutputPath = path;
                _showStatusCard = true;
              }),
              onRuleBookChanged: () => setState(() {}),
            ),
            const SizedBox(height: 8),
            LearningModePanel(
              isProcessing: _isAnyBusy,
              whisperModel: _whisperModel,
              whisperLanguage: _whisperLang,
              onStatusUpdate: (busy, status, prog) {
                setState(() {
                  _isProcessing = busy;
                  _statusMessage = status;
                  _progress = prog;
                  _showStatusCard = true;
                });
                _syncSpinner();
              },
              onRuleBookTrained: () => setState(() {}),
            ),
            const SizedBox(height: 8),
            SelfFrameOverlayCard(
              isProcessing: _isAnyBusy,
              activeVideoPath: _activePreviewClip?.path,
              currentLocalSec: _activePreviewClip != null
                  ? (_currentSec - _activePreviewClip!.startSec)
                      .clamp(0.0, _activePreviewClip!.durationSec)
                      .toDouble()
                  : _currentSec,
              onStatusUpdate: (busy, status, prog) {
                setState(() {
                  _isProcessing = busy;
                  _statusMessage = status;
                  _progress = prog;
                  _showStatusCard = true;
                });
                _syncSpinner();
              },
              onCardPngReady: (pngPath) async {
                _addFileToMediaPool(pngPath);
                final startAt = _currentSec;
                final newLayer = TimelineLayer(
                  id: 'sf_card_${DateTime.now().microsecondsSinceEpoch}',
                  type: 'image',
                  name: p.basename(pngPath),
                  content: pngPath,
                  startSec: startAt,
                  endSec: startAt + 3.5,
                  position: 'top_right',
                  size: 38,
                );
                _pushHistory();
                setState(() {
                  _layers.add(newLayer);
                  _layerStyles[newLayer.id] = LayerStyle(scale: 0.42);
                  _selectedLayerId = newLayer.id;
                  _selectedClipId = null;
                  _hasUnsavedChanges = true;
                });
              },
              onPipVideoReady: (path, {required replaceInPlace}) async {
                final cur = _activePreviewClip;
                if (replaceInPlace && cur != null) {
                  await _replaceClipInTimeline(cur, path, autoPlay: true);
                } else {
                  await _addMediaToTimeline(path, autoPlay: true);
                }
              },
              onOutputReady: (path) => setState(() {
                _lastOutputPath = path;
                _showStatusCard = true;
              }),
            ),
            const SizedBox(height: 8),
            AssetLibraryPanel(
              isProcessing: _isAnyBusy,
              onStatus: _setStatus,
              onUseAsset: (asset) async {
                if (!File(asset.path).existsSync()) {
                  _setStatus('Asset file not found on disk: ${asset.name}');
                  return;
                }
                if (asset.kind == LocalAssetKind.font) {
                  final fam = await StudioFontManager.loadFontFamily(asset.path);
                  if (mounted) {
                    setState(() {
                      _customFontPath = asset.path;
                      _selectedFontName =
                          StudioFontManager.displayNameForPath(asset.path);
                      if (fam != null) _loadedTextFontFamily = fam;
                      _statusMessage = 'Loaded Local Font: ${asset.name}';
                      _showStatusCard = true;
                    });
                  }
                  return;
                }
                await _addMediaToTimeline(
                  asset.path,
                  autoPlay: false,
                  switchToPropertiesTab: false,
                  forceA2: asset.kind == LocalAssetKind.sfx ||
                      asset.kind == LocalAssetKind.music,
                );
              },
            ),
            const SizedBox(height: 8),
            HyperFramesCard(
              isProcessing: _isAnyBusy,
              projectAspectRatio: _aspectRatioMode,
              activeVideoPath: _activePreviewClip?.path,
              activeVideoDurationSec: _clips.isNotEmpty
                  ? _playableTimelineEndSec
                  : (_totalDur.inMilliseconds / 1000.0).clamp(10.0, 7200.0),
              existingCaptions: _captions,
              onEnsureTranscript: _ensureTranscriptForAutoBRoll,
              onAutoBRollsReady: _addAutoBRollsToV2Timeline,
              onStatusUpdate: (busy, status, prog) {
                setState(() {
                  _isProcessing = busy;
                  _statusMessage = status;
                  _progress = prog;
                  _showStatusCard = true;
                });
                _syncSpinner();
              },
              onVideoReady: (path, isGreen) async =>
                  await _addHyperFramesGraphicToTimeline(
                    path,
                    isGreenScreen: isGreen,
                  ),
              onMultiVideosReady: (paths, autoTransitions) async =>
                  await _addHyperFramesCartoonScenesToTimeline(
                    paths,
                    autoTransitions: autoTransitions,
                  ),
              onOutputReady: (path) => setState(() {
                _lastOutputPath = path;
                _showStatusCard = true;
              }),
            ),
            const SizedBox(height: 10),
            _buildToolCard(
              'Free Online Open-Source AI Video Generator',
              OnlineAiVideoCard(
                isProcessing: _isAnyBusy,
                onStatusUpdate: (busy, status, prog) {
                  setState(() {
                    _isProcessing = busy;
                    _statusMessage = status;
                    _progress = prog;
                    _showStatusCard = true;
                  });
                  _syncSpinner();
                },
                onVideoGenerated: (path, {required asOverlayV2}) async {
                  await _addVideoToTimelineTarget(
                    path,
                    asOverlayV2: asOverlayV2,
                  );
                },
              ),
              accent: const Color(0xFFA855F7),
            ),
            const SizedBox(height: 10),
            OfflineAiStudioCard(
              isProcessing: _isAnyBusy,
              activeVideoPath: _activePreviewClip?.path,
              activeAudioPath: () {
                final selL = _selectedLayer;
                if (selL != null &&
                    selL.type == 'audio' &&
                    File(selL.content).existsSync()) {
                  return selL.content;
                }
                for (final l in _layers) {
                  if (l.type == 'audio' && File(l.content).existsSync()) {
                    return l.content;
                  }
                }
                return null;
              }(),
              totalDurationSec: _clips.isNotEmpty
                  ? _playableTimelineEndSec
                  : (_totalDur.inMilliseconds / 1000.0).clamp(10.0, 7200.0),
              captions: _captions,
              markers: _markers,
              onEnsureTranscript: _ensureTranscriptForAutoBRoll,
              onStatusUpdate: (busy, status, prog) {
                setState(() {
                  _isProcessing = busy;
                  _statusMessage = status;
                  _progress = prog;
                  _showStatusCard = true;
                });
                _syncSpinner();
              },
              onApplyTextCuts: _applyTextBasedRippleCuts,
              onAddTimelineMarkers: _addOfflineAiMarkers,
              onCreateViralShortSequence: _createViralShortSequence,
              onAutoBeatSyncV1Clips: _autoBeatSyncV1Clips,
              onAutoCutVideoOnBeats: _autoCutV1OnBeats,
              onVideoReady: (path, {replaceInPlace = false}) async {
                final cur = _activePreviewClip;
                if (replaceInPlace && cur != null) {
                  await _replaceClipInTimeline(cur, path, autoPlay: true);
                } else {
                  await _addMediaToTimeline(path, autoPlay: true);
                }
              },
              onAudioReady: (audioPath, {removeActiveVideoClip = false}) async {
                if (removeActiveVideoClip) {
                  final cur = _activePreviewClip;
                  if (cur != null) {
                    _pushHistory();
                    setState(() {
                      _clips.removeWhere((c) => c.id == cur.id);
                      _pruneOrphanedTransitions();
                      if (_selectedClipId == cur.id) {
                        _selectedClipId = _clips.isNotEmpty ? _clips.first.id : null;
                      }
                    });
                    _syncPreviewAfterTimelineEdit();
                  }
                }
                await _addMediaToTimeline(
                  audioPath,
                  autoPlay: false,
                  switchToPropertiesTab: false,
                );
              },
              onOutputReady: (path) => setState(() {
                _lastOutputPath = path;
                _showStatusCard = true;
              }),
              onSeekTo: _seekToSeconds,
            ),
            const SizedBox(height: 10),
            AiToolsTab(
              hasVideos: hasVideos,
              isProcessing: _isAnyBusy,
              activeVideoPath: _activePreviewClip?.path,
              activeFontPath: _activeFontPath,
              hideAudioTools: true,
              onStatusUpdate: (busy, status, prog) {
                setState(() {
                  _isProcessing = busy;
                  _statusMessage = status;
                  _progress = prog;
                  _showStatusCard = true;
                });
                _syncSpinner();
              },
              onVideoReady: (path) async =>
                  await _addMediaToTimeline(path, autoPlay: true),
              onOutputReady: (path) => setState(() {
                _lastOutputPath = path;
                _showStatusCard = true;
              }),
            ),
          ],
        );
    }
  }

  Widget _buildEditTab(bool hasVideos) {
    final sortedCutClips = List<VideoClipItem>.from(_clips)
      ..sort((a, b) => a.startSec.compareTo(b.startSec));
    final cutCount = math.max(0, sortedCutClips.length - 1);
    int activeCutIdx = 0;
    if (cutCount > 0 && _selectedCutClipId != null) {
      final foundIdx = sortedCutClips
          .take(cutCount)
          .toList()
          .indexWhere((c) => c.id == _selectedCutClipId);
      if (foundIdx != -1) activeCutIdx = foundIdx;
    }
    final activeCutLeftId =
        cutCount > 0 ? sortedCutClips[activeCutIdx].id : null;
    final activeCutTrans = activeCutLeftId != null
        ? (_cutTransitionsByClipId[activeCutLeftId] ?? _selectedTransition)
        : _selectedTransition;
    final activeCutDur = activeCutLeftId != null
        ? (_cutDurationsByClipId[activeCutLeftId] ?? _transitionDuration)
        : _transitionDuration;

    const transitionCards = <({
      String id,
      String label,
      String cat,
      IconData icon,
    })>[
      // Fades (5)
      (id: 'dissolve', label: 'Dissolve', cat: 'fades', icon: Icons.blur_on_rounded),
      (id: 'fade', label: 'Crossfade', cat: 'fades', icon: Icons.gradient_rounded),
      (id: 'fadeblack', label: 'Fade Black', cat: 'fades', icon: Icons.brightness_2_rounded),
      (id: 'fadewhite', label: 'Flash White', cat: 'fades', icon: Icons.wb_sunny_rounded),
      (id: 'fadegrays', label: 'Fade Grays', cat: 'fades', icon: Icons.contrast_rounded),
      // Slides & Smooth Pan (8)
      (id: 'slideleft', label: 'Slide Left', cat: 'slides', icon: Icons.west_rounded),
      (id: 'slideright', label: 'Slide Right', cat: 'slides', icon: Icons.east_rounded),
      (id: 'slideup', label: 'Slide Up', cat: 'slides', icon: Icons.north_rounded),
      (id: 'slidedown', label: 'Slide Down', cat: 'slides', icon: Icons.south_rounded),
      (id: 'smoothleft', label: 'Smooth Left', cat: 'slides', icon: Icons.waves_rounded),
      (id: 'smoothright', label: 'Smooth Right', cat: 'slides', icon: Icons.waves_rounded),
      (id: 'smoothup', label: 'Smooth Up', cat: 'slides', icon: Icons.arrow_upward_rounded),
      (id: 'smoothdown', label: 'Smooth Down', cat: 'slides', icon: Icons.arrow_downward_rounded),
      // Wipes & Diagonals (12)
      (id: 'wipeleft', label: 'Wipe Left', cat: 'wipes', icon: Icons.swipe_left_rounded),
      (id: 'wiperight', label: 'Wipe Right', cat: 'wipes', icon: Icons.swipe_right_rounded),
      (id: 'wipeup', label: 'Wipe Up', cat: 'wipes', icon: Icons.swipe_up_rounded),
      (id: 'wipedown', label: 'Wipe Down', cat: 'wipes', icon: Icons.swipe_down_rounded),
      (id: 'wipetl', label: 'Wipe Top-L', cat: 'wipes', icon: Icons.north_west_rounded),
      (id: 'wipetr', label: 'Wipe Top-R', cat: 'wipes', icon: Icons.north_east_rounded),
      (id: 'wipebl', label: 'Wipe Bot-L', cat: 'wipes', icon: Icons.south_west_rounded),
      (id: 'wipebr', label: 'Wipe Bot-R', cat: 'wipes', icon: Icons.south_east_rounded),
      (id: 'diagtl', label: 'Diagonal TL', cat: 'wipes', icon: Icons.call_made_rounded),
      (id: 'diagtr', label: 'Diagonal TR', cat: 'wipes', icon: Icons.call_received_rounded),
      (id: 'diagbl', label: 'Diagonal BL', cat: 'wipes', icon: Icons.south_west_rounded),
      (id: 'diagbr', label: 'Diagonal BR', cat: 'wipes', icon: Icons.south_east_rounded),
      // Zoom & Geometric Shapes (10)
      (id: 'zoomin', label: 'Zoom In', cat: 'zoom', icon: Icons.zoom_in_rounded),
      (id: 'circleopen', label: 'Circle Open', cat: 'zoom', icon: Icons.adjust_rounded),
      (id: 'circleclose', label: 'Circle Close', cat: 'zoom', icon: Icons.circle_outlined),
      (id: 'circlecrop', label: 'Circle Crop', cat: 'zoom', icon: Icons.vignette_rounded),
      (id: 'rectcrop', label: 'Rect Crop', cat: 'zoom', icon: Icons.crop_square_rounded),
      (id: 'radial', label: 'Radial Sweep', cat: 'zoom', icon: Icons.radar_rounded),
      (id: 'horzopen', label: 'Horz Open', cat: 'zoom', icon: Icons.unfold_more_rounded),
      (id: 'horzclose', label: 'Horz Close', cat: 'zoom', icon: Icons.unfold_less_rounded),
      (id: 'vertopen', label: 'Vert Open', cat: 'zoom', icon: Icons.swap_horiz_rounded),
      (id: 'vertclose', label: 'Vert Close', cat: 'zoom', icon: Icons.compress_rounded),
      // Creative & Cinema Motion (9)
      (id: 'pixelize', label: 'Pixelize', cat: 'creative', icon: Icons.grid_on_rounded),
      (id: 'hblur', label: 'Blur Morph', cat: 'creative', icon: Icons.blur_linear_rounded),
      (id: 'distance', label: 'Color Morph', cat: 'creative', icon: Icons.auto_fix_high_rounded),
      (id: 'squeezeh', label: 'Squeeze H', cat: 'creative', icon: Icons.fit_screen_rounded),
      (id: 'squeezev', label: 'Squeeze V', cat: 'creative', icon: Icons.height_rounded),
      (id: 'hlslice', label: 'Slice Left', cat: 'creative', icon: Icons.view_week_rounded),
      (id: 'hrslice', label: 'Slice Right', cat: 'creative', icon: Icons.view_column_rounded),
      (id: 'hlwind', label: 'Wind Left', cat: 'creative', icon: Icons.air_rounded),
      (id: 'hrwind', label: 'Wind Right', cat: 'creative', icon: Icons.air_rounded),
    ];

    final filteredTransitions = _transitionCategory == 'all'
        ? transitionCards
        : transitionCards.where((t) => t.cat == _transitionCategory).toList();
    String labelForTransitionId(String id) {
      for (final t in transitionCards) {
        if (t.id == id) return t.label;
      }
      return id;
    }
    final defaultTrLabel = labelForTransitionId(_defaultTransitionId);
    final activeTrLabel = labelForTransitionId(activeCutTrans);
    final defaultShortcutBadge = () {
      final raw = ShortcutRegistry.labelFor('apply_default_transition');
      return raw.isNotEmpty ? raw : 'Ctrl + D';
    }();
    final isCurrentAlreadyDefault = activeCutTrans == _defaultTransitionId &&
        (activeCutDur - _defaultTransitionDuration).abs() < 0.05;

    const visualColorPresets = <({
      String key,
      String label,
      List<Color> swatch,
      double b,
      double c,
      double s,
      double w,
      double v,
      double sh,
    })>[
      (
        key: 'Default (Reset)',
        label: 'Original',
        swatch: [Color(0xFF475569), Color(0xFF94A3B8)],
        b: 0.0,
        c: 1.0,
        s: 1.0,
        w: 0.0,
        v: 0.0,
        sh: 0.0,
      ),
      (
        key: 'Cinematic Warm',
        label: 'Teal & Warm',
        swatch: [Color(0xFF0E7490), Color(0xFFF59E0B)],
        b: 0.02,
        c: 1.15,
        s: 1.22,
        w: 0.35,
        v: 0.25,
        sh: 0.40,
      ),
      (
        key: 'Dark Moody',
        label: 'Dark Moody',
        swatch: [Color(0xFF0F172A), Color(0xFF334155)],
        b: -0.06,
        c: 1.28,
        s: 0.82,
        w: -0.22,
        v: 0.45,
        sh: 0.35,
      ),
      (
        key: 'Vibrant Pop',
        label: 'Vibrant Pop',
        swatch: [Color(0xFF06B6D4), Color(0xFFEC4899)],
        b: 0.04,
        c: 1.18,
        s: 1.42,
        w: 0.12,
        v: 0.10,
        sh: 0.55,
      ),
      (
        key: 'Vintage Film',
        label: 'Vintage Film',
        swatch: [Color(0xFF78350F), Color(0xFFD97706)],
        b: 0.02,
        c: 0.94,
        s: 0.78,
        w: 0.45,
        v: 0.35,
        sh: 0.0,
      ),
      (
        key: 'Black & White',
        label: 'B&W Noir',
        swatch: [Color(0xFF111827), Color(0xFFE5E7EB)],
        b: 0.01,
        c: 1.30,
        s: 0.0,
        w: 0.0,
        v: 0.40,
        sh: 0.45,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. PER-CUT SMART TRANSITIONS
        _buildToolCard(
          'Transitions (44 Pro • Drag & Drop)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 4.5),
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF06B6D4).withAlpha(20),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                      color: const Color(0xFF06B6D4).withAlpha(90)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.drag_indicator_rounded,
                        size: 13, color: Color(0xFF22D3EE)),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        cutCount > 0
                            ? 'Drag any transition & drop between clips on V1 (or click a cut below).'
                            : 'Add or Split 2+ clips on V1, then Drag & Drop transitions between cuts!',
                        style: const TextStyle(
                          fontSize: 11.0,
                          color: Color(0xFFA5F3FC),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Saved Persistent Default Transition (Ctrl+D) Banner
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 4.5),
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFFACC15).withAlpha(18),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                      color: const Color(0xFFFACC15).withAlpha(95)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.star_rounded,
                        size: 13, color: Color(0xFFFACC15)),
                    const SizedBox(width: 4.5),
                    Expanded(
                      child: Text(
                        'Default ($defaultShortcutBadge): $defaultTrLabel • ${_defaultTransitionDuration.toStringAsFixed(1)}s',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.0,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFFEF08A),
                        ),
                      ),
                    ),
                    if (cutCount > 0)
                      Tooltip(
                        message:
                            'Apply Saved Default ($defaultTrLabel • ${_defaultTransitionDuration.toStringAsFixed(1)}s) Now ($defaultShortcutBadge)',
                        child: InkWell(
                          onTap: _isProcessing
                              ? null
                              : _applyDefaultTransitionShortcut,
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFACC15).withAlpha(42),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                  color: const Color(0xFFFACC15).withAlpha(140)),
                            ),
                            child: const Text(
                              'Apply',
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFFEF08A),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (cutCount > 0) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (int i = 0; i < cutCount; i++)
                        () {
                          final leftId = sortedCutClips[i].id;
                          final assigned = _cutTransitionsByClipId[leftId];
                          final hasTr = assigned != null &&
                              assigned.isNotEmpty &&
                              assigned != 'none';
                          final isCur = activeCutIdx == i;
                          return Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: InkWell(
                              onTap: _isProcessing
                                  ? null
                                  : () => setState(
                                      () => _selectedCutClipId = leftId),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(7, 3.5, 5, 3.5),
                                decoration: BoxDecoration(
                                  color: isCur
                                      ? const Color(0xFF06B6D4).withAlpha(42)
                                      : (hasTr
                                          ? const Color(0xFF7C3AED).withAlpha(32)
                                          : StudioTheme.current.bgInput),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: isCur
                                        ? const Color(0xFF06B6D4)
                                        : (hasTr
                                            ? const Color(0xFFA855F7)
                                            : Colors.white24),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Cut ${i + 1}↔${i + 2}: ${hasTr ? assigned : "None"}',
                                      style: TextStyle(
                                        fontSize: 11.0,
                                        fontWeight: isCur || hasTr
                                            ? FontWeight.bold
                                            : FontWeight.w500,
                                        color: isCur
                                            ? const Color(0xFF22D3EE)
                                            : (hasTr
                                                ? const Color(0xFFE9D5FF)
                                                : Colors.white54),
                                      ),
                                    ),
                                    if (hasTr) ...[
                                      const SizedBox(width: 4),
                                      InkWell(
                                        onTap: _isProcessing
                                            ? null
                                            : () {
                                                _pushHistory();
                                                setState(() {
                                                  _cutTransitionsByClipId
                                                      .remove(leftId);
                                                  _cutDurationsByClipId
                                                      .remove(leftId);
                                                });
                                              },
                                        child: const Icon(Icons.close_rounded,
                                            size: 11, color: Colors.white60),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        }(),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
              ],
              // Category Tabs: All (44) | Fades | Slides | Wipes | Zoom | Creative
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final cat in const [
                      (id: 'all', label: 'All (44)'),
                      (id: 'fades', label: 'Fades'),
                      (id: 'slides', label: 'Slides'),
                      (id: 'wipes', label: 'Wipes'),
                      (id: 'zoom', label: 'Zoom & Shapes'),
                      (id: 'creative', label: 'Creative'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: InkWell(
                          onTap: () =>
                              setState(() => _transitionCategory = cat.id),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 3.5),
                            decoration: BoxDecoration(
                              color: _transitionCategory == cat.id
                                  ? const Color(0xFF06B6D4).withAlpha(42)
                                  : StudioTheme.current.bgInput,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: _transitionCategory == cat.id
                                    ? const Color(0xFF06B6D4)
                                    : Colors.white24,
                              ),
                            ),
                            child: Text(
                              cat.label,
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight: _transitionCategory == cat.id
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: _transitionCategory == cat.id
                                    ? const Color(0xFF67E8F9)
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              // Scrollable Grid of 44 Draggable Transitions!
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 225),
                child: GridView.builder(
                  shrinkWrap: true,
                  itemCount: filteredTransitions.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 5,
                    crossAxisSpacing: 5,
                    childAspectRatio: 3.05,
                  ),
                  itemBuilder: (ctx, idx) {
                    final tr = filteredTransitions[idx];
                    final isSel = activeCutTrans == tr.id;
                    final isDef = _defaultTransitionId == tr.id;
                    final cardChild = Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6.5),
                      decoration: BoxDecoration(
                        color: isSel
                            ? const Color(0xFF06B6D4).withAlpha(38)
                            : (isDef
                                ? const Color(0xFFFACC15).withAlpha(18)
                                : StudioTheme.current.bgInput),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isSel
                              ? const Color(0xFF06B6D4)
                              : (isDef
                                  ? const Color(0xFFFACC15).withAlpha(140)
                                  : Colors.white.withAlpha(24)),
                          width: isSel || isDef ? 1.2 : 0.85,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            tr.icon,
                            size: 12.5,
                            color: isSel
                                ? const Color(0xFF22D3EE)
                                : (isDef
                                    ? const Color(0xFFFACC15)
                                    : Colors.white60),
                          ),
                          const SizedBox(width: 4.5),
                          Expanded(
                            child: Text(
                              tr.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight: isSel || isDef
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: isSel
                                    ? Colors.white
                                    : (isDef
                                        ? const Color(0xFFFEF08A)
                                        : Colors.white70),
                              ),
                            ),
                          ),
                          if (isDef)
                            const Padding(
                              padding: EdgeInsets.only(right: 2),
                              child: Icon(
                                Icons.star_rounded,
                                size: 11,
                                color: Color(0xFFFACC15),
                              ),
                            ),
                          const Icon(
                            Icons.drag_indicator_rounded,
                            size: 11,
                            color: Colors.white24,
                          ),
                        ],
                      ),
                    );

                    return Draggable<String>(
                      data: 'transition:${tr.id}',
                      onDragStarted: () =>
                          setState(() => _isDraggingTransition = true),
                      onDragEnd: (_) =>
                          setState(() => _isDraggingTransition = false),
                      onDraggableCanceled: (_, __) =>
                          setState(() => _isDraggingTransition = false),
                      feedback: Material(
                        color: Colors.transparent,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF06B6D4), Color(0xFF8B5CF6)],
                            ),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.white, width: 1.4),
                            boxShadow: const [
                              BoxShadow(color: Colors.black54, blurRadius: 10),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(tr.icon, size: 14, color: Colors.white),
                              const SizedBox(width: 5),
                              Text(
                                '${tr.label} — Drop between clips on V1',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      childWhenDragging: Opacity(opacity: 0.35, child: cardChild),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: Tooltip(
                          message:
                              '${tr.label}${isDef ? " ★ Saved Default ($defaultShortcutBadge)" : ""}\nClick: Select/Apply • Drag: Drop on V1 cut • Right-Click: Set as Default ($defaultShortcutBadge)',
                          waitDuration: const Duration(milliseconds: 450),
                          child: InkWell(
                            onTap: _isProcessing
                                ? null
                                : () {
                                    if (activeCutLeftId != null) {
                                      _pushHistory();
                                    }
                                    setState(() {
                                      _selectedTransition = tr.id;
                                      if (activeCutLeftId != null) {
                                        _cutTransitionsByClipId[activeCutLeftId] =
                                            tr.id;
                                        _cutDurationsByClipId.putIfAbsent(
                                            activeCutLeftId,
                                            () => _transitionDuration);
                                        _selectedCutClipId = activeCutLeftId;
                                        _statusMessage =
                                            'Applied "${tr.label}" to Cut ${activeCutIdx + 1}↔${activeCutIdx + 2}';
                                      }
                                    });
                                  },
                            onSecondaryTap: _isProcessing
                                ? null
                                : () => _saveDefaultTransitionPrefs(
                                      transitionId: tr.id,
                                      durationSec: activeCutDur,
                                      displayName: tr.label,
                                    ),
                            borderRadius: BorderRadius.circular(6),
                            child: cardChild,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    cutCount > 0
                        ? 'Cut ${activeCutIdx + 1}↔${activeCutIdx + 2} Duration:'
                        : 'Duration:',
                    style: const TextStyle(fontSize: 11.0, color: Colors.white70),
                  ),
                  Text(
                    '${activeCutDur.toStringAsFixed(1)}s',
                    style: const TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFF22D3EE),
                    ),
                  ),
                ],
              ),
              Slider(
                value: activeCutDur.clamp(0.3, 3.0),
                min: 0.3,
                max: 3.0,
                divisions: 27,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        setState(() {
                          _transitionDuration = v;
                          if (activeCutLeftId != null) {
                            _cutDurationsByClipId[activeCutLeftId] = v;
                          }
                        });
                        _markHistoryDirty();
                      },
              ),
              // 1-Click Save Current Transition + Duration as Persistent Default (Ctrl+D)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Tooltip(
                  message:
                      'Save "$activeTrLabel" (${activeCutDur.toStringAsFixed(1)}s) permanently for $defaultShortcutBadge (survives app restart)',
                  child: OutlinedButton.icon(
                    onPressed: _isProcessing
                        ? null
                        : () => _saveDefaultTransitionPrefs(
                              transitionId: activeCutTrans,
                              durationSec: activeCutDur,
                              displayName: activeTrLabel,
                            ),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: isCurrentAlreadyDefault
                          ? const Color(0xFF22C55E).withAlpha(24)
                          : const Color(0xFFFACC15).withAlpha(24),
                      foregroundColor: isCurrentAlreadyDefault
                          ? const Color(0xFF86EFAC)
                          : const Color(0xFFFEF08A),
                      side: BorderSide(
                        color: isCurrentAlreadyDefault
                            ? const Color(0xFF4ADE80).withAlpha(140)
                            : const Color(0xFFFACC15).withAlpha(155),
                      ),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      minimumSize: const Size(double.infinity, 28),
                    ),
                    icon: Icon(
                      isCurrentAlreadyDefault
                          ? Icons.check_circle_rounded
                          : Icons.star_rounded,
                      size: 13.5,
                    ),
                    label: Text(
                      isCurrentAlreadyDefault
                          ? 'Saved as Default ($defaultShortcutBadge): $activeTrLabel • ${activeCutDur.toStringAsFixed(1)}s'
                          : 'Set as Default ($defaultShortcutBadge): $activeTrLabel (${activeCutDur.toStringAsFixed(1)}s)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.0,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
              if (cutCount > 0) ...[
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isProcessing
                            ? null
                            : () {
                                _pushHistory();
                                final rng = math.Random();
                                setState(() {
                                  for (int i = 0; i < cutCount; i++) {
                                    final lid = sortedCutClips[i].id;
                                    _cutTransitionsByClipId[lid] = transitionCards[
                                            rng.nextInt(transitionCards.length)]
                                        .id;
                                    _cutDurationsByClipId[lid] =
                                        _transitionDuration;
                                  }
                                  _statusMessage =
                                      'Randomized $cutCount cut transitions!';
                                });
                              },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 5),
                          minimumSize: const Size(0, 26),
                        ),
                        icon: const Icon(Icons.shuffle_rounded, size: 12),
                        label: const Text('Random',
                            style: TextStyle(fontSize: 11.0)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isProcessing
                            ? null
                            : () {
                                _pushHistory();
                                setState(() {
                                  for (int i = 0; i < cutCount; i++) {
                                    final lid = sortedCutClips[i].id;
                                    _cutTransitionsByClipId[lid] = activeCutTrans;
                                    _cutDurationsByClipId[lid] = activeCutDur;
                                  }
                                  _statusMessage =
                                      'Applied "$activeCutTrans" to all $cutCount cuts.';
                                });
                              },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 5),
                          minimumSize: const Size(0, 26),
                        ),
                        icon: const Icon(Icons.done_all_rounded, size: 12),
                        label: const Text('Apply All',
                            style: TextStyle(fontSize: 11.0)),
                      ),
                    ),
                    if (_cutTransitionsByClipId.isNotEmpty) ...[
                      const SizedBox(width: 4),
                      Tooltip(
                        message: 'Clear All Cut Transitions',
                        child: OutlinedButton(
                          onPressed: _isProcessing
                              ? null
                              : () {
                                  _pushHistory();
                                  setState(() {
                                    _cutTransitionsByClipId.clear();
                                    _cutDurationsByClipId.clear();
                                    _selectedCutClipId = null;
                                    _statusMessage =
                                        'Cleared all cut transitions (Ctrl+Z Undo).';
                                  });
                                },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 5),
                            minimumSize: const Size(0, 26),
                          ),
                          child: const Icon(Icons.clear_all_rounded, size: 13),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
              ],
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withAlpha(20),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                      color: const Color(0xFF10B981).withAlpha(90)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.play_circle_filled_rounded,
                        size: 13, color: Color(0xFF34D399)),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Live Preview Active! Hit Play to watch transitions live — they render automatically on Export.',
                        style: TextStyle(
                          fontSize: 11.0,
                          color: Color(0xFFA7F3D0),
                          height: 1.25,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: (_isProcessing || _clips.length < 2)
                          ? null
                          : () async {
                              final sorted = List<VideoClipItem>.from(_clips)
                                ..sort((a, b) => a.startSec.compareTo(b.startSec));
                              int cIdx = 0;
                              if (_selectedCutClipId != null) {
                                final fIdx = sorted
                                    .indexWhere((c) => c.id == _selectedCutClipId);
                                if (fIdx != -1 && fIdx < sorted.length - 1) {
                                  cIdx = fIdx;
                                }
                              }
                              final seam = sorted[cIdx].endSec;
                              final jumpSec = (seam - 1.2)
                                  .clamp(0.0, _playableTimelineEndSec)
                                  .toDouble();
                              await _seekToSeconds(jumpSec);
                              if (!_isPlaying) {
                                await _togglePlayPause();
                              }
                            },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF22D3EE),
                        side: BorderSide(
                            color: const Color(0xFF06B6D4).withAlpha(140)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 7),
                        minimumSize: const Size(0, 30),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 15),
                      label: const Text(
                        'Preview Cut',
                        style: TextStyle(
                            fontSize: 11.0, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: (_isProcessing || _clips.length < 2)
                          ? null
                          : _exportTimeline,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 7),
                        minimumSize: const Size(0, 30),
                      ),
                      icon: const Icon(Icons.movie_creation_rounded, size: 14),
                      label: const Text(
                        'Export Video',
                        style: TextStyle(
                            fontSize: 11.0, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // 2. PRO COLOR GRADING (Visual Presets + Warmth + Vignette + Sharpen + Before/After)
        _buildToolCard(
          'Pro Color Grading',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ElevatedButton.icon(
                onPressed: (_isAnyBusy || _isAutoAnalyzingColor || !hasVideos)
                    ? null
                    : _handleAutoColorEnhance,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF06B6D4),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  minimumSize: const Size(0, 32),
                ),
                icon: _isAutoAnalyzingColor
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black,
                        ),
                      )
                    : const Icon(Icons.auto_fix_high_rounded, size: 15),
                label: Text(
                  _isAutoAnalyzingColor
                      ? 'Analyzing Video Colors...'
                      : 'AI Auto Color Enhance (1-Click)',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (_autoColorDiagnosis != null) ...[
                const SizedBox(height: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 7, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF06B6D4).withAlpha(24),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: const Color(0xFF06B6D4).withAlpha(110),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.analytics_rounded,
                          size: 12.5, color: Color(0xFF22D3EE)),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          _autoColorDiagnosis!,
                          style: const TextStyle(
                            fontSize: 11.0,
                            color: Color(0xFFA5F3FC),
                            height: 1.25,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Tooltip(
                      message: 'Draggable Split-Screen Curtain (Left: Original | Right: Graded)',
                      child: InkWell(
                        onTap: () => setState(() {
                          _colorSplitScreen = !_colorSplitScreen;
                          if (_colorSplitScreen) _colorBeforeAfter = false;
                        }),
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 4.5),
                          decoration: BoxDecoration(
                            color: _colorSplitScreen
                                ? const Color(0xFF06B6D4).withAlpha(42)
                                : StudioTheme.current.bgInput,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: _colorSplitScreen
                                  ? const Color(0xFF06B6D4)
                                  : Colors.white24,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.vertical_split_rounded,
                                size: 12.5,
                                color: _colorSplitScreen
                                    ? const Color(0xFF22D3EE)
                                    : Colors.white70,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _colorSplitScreen ? 'Split ON' : 'Split View',
                                style: TextStyle(
                                  fontSize: 11.0,
                                  fontWeight: FontWeight.bold,
                                  color: _colorSplitScreen
                                      ? const Color(0xFF67E8F9)
                                      : Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() {
                        _colorBeforeAfter = !_colorBeforeAfter;
                        if (_colorBeforeAfter) _colorSplitScreen = false;
                      }),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 4.5),
                        decoration: BoxDecoration(
                          color: _colorBeforeAfter
                              ? const Color(0xFFFACC15).withAlpha(38)
                              : StudioTheme.current.bgInput,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: _colorBeforeAfter
                                ? const Color(0xFFFACC15)
                                : Colors.white24,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _colorBeforeAfter
                                  ? Icons.visibility_off_rounded
                                  : Icons.compare_rounded,
                              size: 12.5,
                              color: _colorBeforeAfter
                                  ? const Color(0xFFFDE047)
                                  : Colors.white70,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              _colorBeforeAfter ? 'Original' : 'Before/After',
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight: FontWeight.bold,
                                color: _colorBeforeAfter
                                    ? const Color(0xFFFDE047)
                                    : Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: 'Reset all Color Grading, LUT & Film FX',
                    child: OutlinedButton(
                      onPressed: _isProcessing
                          ? null
                          : () {
                              _pushHistory();
                              setState(() {
                                _selectedColorPreset = 'Default (Reset)';
                                _activeCustomColorPresetId = null;
                                _brightness = 0.0;
                                _contrast = 1.0;
                                _saturation = 1.0;
                                _colorWarmth = 0.0;
                                _colorVignette = 0.0;
                                _colorSharpen = 0.0;
                                _filmGrain = 0.0;
                                _softGlow = 0.0;
                                _rgbSplit = 0.0;
                                _activeVideoEffect = 'none';
                                _videoEffectIntensity = 0.80;
                                _colorBeforeAfter = false;
                                _colorSplitScreen = false;
                                _customLutPath = null;
                                _selectedBuiltInLutId = null;
                                _activeLutPreviewMatrix = null;
                                _lutIntensity = 1.0;
                                _autoColorDiagnosis = null;
                              });
                            },
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 4.5),
                        minimumSize: const Size(0, 26),
                      ),
                      child: const Icon(Icons.refresh_rounded, size: 13),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.bookmarks_rounded,
                      size: 11.5, color: Color(0xFF22D3EE)),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      _customColorPresets.isEmpty
                          ? 'My Saved Grades'
                          : 'My Saved Grades (${_customColorPresets.length})',
                      style: const TextStyle(
                        fontSize: 11.0,
                        fontWeight: FontWeight.bold,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: _isAnyBusy ? null : _showSaveCustomColorPresetDialog,
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF06B6D4).withAlpha(34),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                            color: const Color(0xFF06B6D4).withAlpha(140)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.bookmark_add_rounded,
                              size: 10.5, color: Color(0xFF22D3EE)),
                          SizedBox(width: 3),
                          Text(
                            '+ Save Grade',
                            style: TextStyle(
                              fontSize: 11.0,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF67E8F9),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (_customColorPresets.isNotEmpty) ...[
                const SizedBox(height: 5),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final cp in _customColorPresets)
                      () {
                        final isSel = _activeCustomColorPresetId == cp.id;
                        return InkWell(
                          onTap: _isProcessing
                              ? null
                              : () => _applyCustomColorPreset(cp),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(6, 3.5, 4, 3.5),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? const Color(0xFF06B6D4).withAlpha(42)
                                  : StudioTheme.current.bgInput,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: isSel
                                    ? const Color(0xFF06B6D4)
                                    : Colors.white24,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.palette_rounded,
                                  size: 10.5,
                                  color: isSel
                                      ? const Color(0xFF22D3EE)
                                      : Colors.white54,
                                ),
                                const SizedBox(width: 4),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 105),
                                  child: Text(
                                    cp.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.0,
                                      fontWeight: isSel
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 3),
                                InkWell(
                                  onTap: _isProcessing
                                      ? null
                                      : () => _deleteCustomColorPreset(cp),
                                  child: const Icon(Icons.close_rounded,
                                      size: 10.5, color: Colors.white54),
                                ),
                              ],
                            ),
                          ),
                        );
                      }(),
                  ],
                ),
              ],
              const SizedBox(height: 7),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: visualColorPresets.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 5,
                  crossAxisSpacing: 5,
                  childAspectRatio: 2.9,
                ),
                itemBuilder: (ctx, i) {
                  final pItem = visualColorPresets[i];
                  final isSel = _selectedColorPreset == pItem.key;
                  return InkWell(
                    onTap: _isProcessing
                        ? null
                        : () {
                            _pushHistory();
                            setState(() {
                              _selectedColorPreset = pItem.key;
                              _brightness = pItem.b;
                              _contrast = pItem.c;
                              _saturation = pItem.s;
                              _colorWarmth = pItem.w;
                              _colorVignette = pItem.v;
                              _colorSharpen = pItem.sh;
                              _colorBeforeAfter = false;
                            });
                          },
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: isSel
                            ? const Color(0xFF06B6D4).withAlpha(32)
                            : StudioTheme.current.bgInput,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isSel
                              ? const Color(0xFF06B6D4)
                              : Colors.white.withAlpha(24),
                          width: isSel ? 1.3 : 0.85,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              gradient: LinearGradient(
                                colors: pItem.swatch,
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              border: Border.all(color: Colors.white24),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              pItem.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight:
                                    isSel ? FontWeight.bold : FontWeight.w500,
                                color: isSel ? Colors.white : Colors.white70,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
              Text('Brightness: ${_brightness.toStringAsFixed(2)}',
                  style: const TextStyle(fontSize: 11.0)),
              Slider(
                value: _brightness,
                min: -0.5,
                max: 0.5,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        setState(() => _brightness = v);
                        _markHistoryDirty();
                      },
              ),
              Text('Contrast: ${_contrast.toStringAsFixed(2)}',
                  style: const TextStyle(fontSize: 11.0)),
              Slider(
                value: _contrast,
                min: 0.5,
                max: 2.0,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        setState(() => _contrast = v);
                        _markHistoryDirty();
                      },
              ),
              Text('Saturation: ${_saturation.toStringAsFixed(2)}',
                  style: const TextStyle(fontSize: 11.0)),
              Slider(
                value: _saturation,
                min: 0.0,
                max: 2.5,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        setState(() => _saturation = v);
                        _markHistoryDirty();
                      },
              ),
              Text(
                'Warmth / Temp: ${_colorWarmth >= 0 ? "+" : ""}${(_colorWarmth * 100).round()}%',
                style: const TextStyle(fontSize: 11.0),
              ),
              Slider(
                value: _colorWarmth,
                min: -1.0,
                max: 1.0,
                activeColor: const Color(0xFFF59E0B),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        setState(() => _colorWarmth = v);
                        _markHistoryDirty();
                      },
              ),
              Text(
                'Vignette (Cinematic Edges): ${(_colorVignette * 100).round()}%',
                style: const TextStyle(fontSize: 11.0),
              ),
              Slider(
                value: _colorVignette,
                min: 0.0,
                max: 1.0,
                activeColor: const Color(0xFFA855F7),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        setState(() => _colorVignette = v);
                        _markHistoryDirty();
                      },
              ),
              Text(
                'Sharpen / Clarity: ${_colorSharpen.toStringAsFixed(2)}',
                style: const TextStyle(fontSize: 11.0),
              ),
              Slider(
                value: _colorSharpen,
                min: 0.0,
                max: 2.0,
                activeColor: const Color(0xFF22C55E),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        setState(() => _colorSharpen = v);
                        _markHistoryDirty();
                      },
              ),
              Container(
                padding: const EdgeInsets.all(7),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: StudioTheme.current.bgInput,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: _customLutPath != null
                        ? const Color(0xFF06B6D4).withAlpha(140)
                        : Colors.white.withAlpha(24),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.auto_awesome_rounded,
                            size: 11.5, color: Color(0xFF22D3EE)),
                        const SizedBox(width: 4),
                        const Text(
                          'Built-In Cinematic .CUBE LUTs (10)',
                          style: TextStyle(
                            fontSize: 11.0,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF67E8F9),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: FFmpegService.builtInLutPack.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 4,
                        crossAxisSpacing: 4,
                        childAspectRatio: 3.1,
                      ),
                      itemBuilder: (ctx, i) {
                        final lut = FFmpegService.builtInLutPack[i];
                        final isSel = _selectedBuiltInLutId == lut.id;
                        return InkWell(
                          onTap: _isProcessing
                              ? null
                              : () =>
                                  _handleSelectBuiltInLut(lut.id, lut.name),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? const Color(0xFF06B6D4).withAlpha(40)
                                  : StudioTheme.current.bgPanel,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: isSel
                                    ? const Color(0xFF06B6D4)
                                    : Colors.white.withAlpha(20),
                                width: isSel ? 1.2 : 0.8,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(3),
                                    gradient: LinearGradient(
                                      colors: [Color(lut.c1), Color(lut.c2)],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                    border: Border.all(color: Colors.white24),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    lut.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.0,
                                      fontWeight: isSel
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                      color: isSel
                                          ? Colors.white
                                          : Colors.white70,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed:
                                _isProcessing ? null : _handlePickCustomLut,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 5),
                              minimumSize: const Size(0, 27),
                            ),
                            icon: const Icon(Icons.color_lens_rounded,
                                size: 13),
                            label: Text(
                              _customLutPath != null
                                  ? 'LUT: ${p.basename(_customLutPath!)}'
                                  : 'Import Custom .CUBE LUT',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11.0),
                            ),
                          ),
                        ),
                        if (_customLutPath != null) ...[
                          const SizedBox(width: 4),
                          Tooltip(
                            message: 'Remove Custom LUT',
                            child: InkWell(
                              onTap: _isProcessing
                                  ? null
                                  : () => setState(() {
                                        _customLutPath = null;
                                        _selectedBuiltInLutId = null;
                                        _activeLutPreviewMatrix = null;
                                        _lutIntensity = 1.0;
                                      }),
                              borderRadius: BorderRadius.circular(5),
                              child: Container(
                                padding: const EdgeInsets.all(5),
                                decoration: BoxDecoration(
                                  color: Colors.redAccent.withAlpha(32),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: const Icon(Icons.close_rounded,
                                    size: 13, color: Colors.redAccent),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (_customLutPath != null) ...[
                      const SizedBox(height: 5),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('LUT Strength:',
                              style: TextStyle(
                                  fontSize: 11.0, color: Colors.white70)),
                          Text(
                            '${(_lutIntensity * 100).round()}%',
                            style: const TextStyle(
                              fontSize: 11.0,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Consolas',
                              color: Color(0xFF22D3EE),
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: _lutIntensity,
                        min: 0.1,
                        max: 1.0,
                        divisions: 18,
                        activeColor: const Color(0xFF06B6D4),
                        onChanged: _isProcessing
                            ? null
                            : (v) => setState(() => _lutIntensity = v),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_outline_rounded,
                        size: 11.5, color: Color(0xFF4ADE80)),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        _customLutPath != null
                            ? 'Live LUT + Grading auto-included when you click Export!'
                            : 'Live Grading auto-included when you click Export!',
                        style: const TextStyle(
                          fontSize: 11.0,
                          color: Color(0xFF86EFAC),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.adjustColors(
                            path,
                            brightness: _brightness,
                            contrast: _contrast,
                            saturation: _saturation,
                            warmth: _colorWarmth,
                            vignette: _colorVignette,
                            sharpen: _colorSharpen,
                            cinematicBars: _cinematicBarsEnabled,
                            cinematicBarHeight: _cinematicBarsRatio,
                            cinematicBarFocus: _cinematicBarsFocus,
                            lutPath: _customLutPath,
                            lutIntensity: _lutIntensity,
                            filmGrain: _filmGrain,
                            softGlow: _softGlow,
                            rgbSplit: _rgbSplit,
                            onProgress: onProg,
                          ),
                          _customLutPath != null
                              ? 'Bake LUT + Color Grading'
                              : 'Bake Color Grading',
                        ),
                icon: const Icon(Icons.tune_rounded, size: 14),
                label: Text(_customLutPath != null
                    ? 'Bake LUT + Grading to Clip (Optional)'
                    : 'Bake Grading to Clip (Optional)'),
              ),
            ],
          ),
          onReset: _resetColorGradingGroup,
        ),

        // 2B. CINEMATIC FILM FX (Film Grain + Dreamy Soft Glow + RGB Chromatic Split)
        _buildToolCard(
          'Cinematic Film FX',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Film Grain (35mm Texture):',
                      style: TextStyle(fontSize: 11.0, color: Colors.white70)),
                  Text(
                    '${(_filmGrain * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFFFBBF24),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _filmGrain,
                min: 0.0,
                max: 1.0,
                activeColor: const Color(0xFFF59E0B),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        setState(() => _filmGrain = v);
                        _markHistoryDirty();
                      },
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Soft Glow / Dreamy Bloom:',
                      style: TextStyle(fontSize: 11.0, color: Colors.white70)),
                  Text(
                    '${(_softGlow * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFFFDE047),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _softGlow,
                min: 0.0,
                max: 1.0,
                activeColor: const Color(0xFFFACC15),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        setState(() => _softGlow = v);
                        _markHistoryDirty();
                      },
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('RGB Split (Chromatic Fringe):',
                      style: TextStyle(fontSize: 11.0, color: Colors.white70)),
                  Text(
                    '${(_rgbSplit * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFFF472B6),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _rgbSplit,
                min: 0.0,
                max: 1.0,
                activeColor: const Color(0xFFEC4899),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        setState(() => _rgbSplit = v);
                        _markHistoryDirty();
                      },
              ),
              Row(
                children: [
                  const Icon(Icons.check_circle_outline_rounded,
                      size: 11.5, color: Color(0xFF4ADE80)),
                  const SizedBox(width: 4),
                  const Expanded(
                    child: Text(
                      'Live Preview + Auto-Included in Main Export',
                      style: TextStyle(fontSize: 11.0, color: Color(0xFF86EFAC)),
                    ),
                  ),
                  if (_filmGrain > 0.01 || _softGlow > 0.01 || _rgbSplit > 0.01)
                    InkWell(
                      onTap: _isProcessing
                          ? null
                          : () => setState(() {
                                _filmGrain = 0.0;
                                _softGlow = 0.0;
                                _rgbSplit = 0.0;
                              }),
                      child: const Text(
                        'Reset FX',
                        style: TextStyle(
                          fontSize: 11.0,
                          fontWeight: FontWeight.bold,
                          color: Colors.redAccent,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          accent: const Color(0xFFEC4899),
          onReset: _resetFilmFxGroup,
        ),

        // 3. SUBJECT-SAFE CINEMATIC BLACK BARS (TOP & BOTTOM ONLY)
        _buildToolCard(
          'Cinematic Bars (Top & Bottom)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioCompactToggle(
                label: 'Live Cinematic Black Bars',
                subtitle: 'Top & Bottom only • Auto-included in Main Export',
                value: _cinematicBarsEnabled,
                activeColor: const Color(0xFFA855F7),
                enabled: !_isProcessing,
                onChanged: (v) {
                  _pushHistory();
                  setState(() => _cinematicBarsEnabled = v);
                },
              ),
              if (_cinematicBarsEnabled) ...[
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Bar Thickness:',
                        style: TextStyle(fontSize: 11.0, color: Colors.white70)),
                    Text(
                      '${(_cinematicBarsRatio * 100).round()}%',
                      style: const TextStyle(
                        fontSize: 11.0,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Consolas',
                        color: Color(0xFFD8B4FE),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _cinematicBarsRatio,
                  min: 0.05,
                  max: 0.22,
                  activeColor: const Color(0xFFA855F7),
                  onChanged: _isProcessing
                      ? null
                      : (v) => setState(() => _cinematicBarsRatio = v),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Subject Framing (No Head Cut):',
                        style: TextStyle(fontSize: 11.0, color: Colors.white70)),
                    Text(
                      _cinematicBarsFocus >= 0.45
                          ? 'Head Safe'
                          : (_cinematicBarsFocus <= -0.45
                              ? 'Bottom'
                              : 'Center'),
                      style: const TextStyle(
                        fontSize: 11.0,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF4ADE80),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    for (final opt in const [
                      (label: 'Head Safe', val: 1.0),
                      (label: 'Balanced', val: 0.65),
                      (label: 'Center', val: 0.0),
                      (label: 'Bottom', val: -1.0),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1.5),
                          child: InkWell(
                            onTap: _isProcessing
                                ? null
                                : () => setState(
                                    () => _cinematicBarsFocus = opt.val),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: (_cinematicBarsFocus - opt.val).abs() < 0.12
                                    ? const Color(0xFFA855F7).withAlpha(42)
                                    : StudioTheme.current.bgInput,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: (_cinematicBarsFocus - opt.val).abs() < 0.12
                                      ? const Color(0xFFA855F7)
                                      : Colors.white24,
                                ),
                              ),
                              child: Text(
                                opt.label,
                                style: TextStyle(
                                  fontSize: 11.0,
                                  fontWeight:
                                      (_cinematicBarsFocus - opt.val).abs() < 0.12
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                  color: (_cinematicBarsFocus - opt.val).abs() < 0.12
                                      ? Colors.white
                                      : Colors.white70,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                Slider(
                  value: _cinematicBarsFocus,
                  min: -1.0,
                  max: 1.0,
                  divisions: 20,
                  activeColor: const Color(0xFF22C55E),
                  onChanged: _isProcessing
                      ? null
                      : (v) => setState(() => _cinematicBarsFocus = v),
                ),
              ],
              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.applyCinematicBars(
                            path,
                            barRatio: _cinematicBarsRatio,
                            subjectFocus: _cinematicBarsFocus,
                            onProgress: onProg,
                          ),
                          'Cinematic Bars',
                        ),
                icon: const Icon(Icons.theaters_rounded, size: 14),
                label: const Text('Bake Bars to Clip (Optional)'),
              ),
            ],
          ),
          accent: const Color(0xFFA855F7),
          onReset: _resetCinematicBarsGroup,
        ),

        // 4. AUTO REMOVE SILENCE (JUMP-CUT)
        _buildToolCard(
          'Auto Remove Silence (Jump-Cut)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Automatically detects and cuts out dead silent pauses from talking-head or voiceover videos.',
                style: TextStyle(fontSize: 11.0, color: Colors.white60),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Silence Threshold:',
                      style: TextStyle(fontSize: 11.0)),
                  Text(
                    '${_silenceThresholdDb.round()} dB',
                    style: const TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFF4ADE80),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _silenceThresholdDb,
                min: -45.0,
                max: -20.0,
                divisions: 25,
                activeColor: const Color(0xFF22C55E),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _silenceThresholdDb = v),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Min Pause Length:',
                      style: TextStyle(fontSize: 11.0)),
                  Text(
                    '${_silenceMinDurSec.toStringAsFixed(1)}s',
                    style: const TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFF4ADE80),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _silenceMinDurSec,
                min: 0.3,
                max: 2.0,
                divisions: 17,
                activeColor: const Color(0xFF22C55E),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _silenceMinDurSec = v),
              ),
              ElevatedButton.icon(
                onPressed: (_isAnyBusy || !hasVideos)
                    ? null
                    : _handleAutoRemoveSilence,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF22C55E),
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.content_cut_rounded, size: 14),
                label: const Text(
                  'Auto Jump-Cut (Remove Silence)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          accent: const Color(0xFF22C55E),
        ),

        // 5. KEN BURNS / SMOOTH SLOW ZOOM
        _buildToolCard(
          'Ken Burns / Slow Zoom (Image & Video)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              () {
                final kbImg = _activeKenBurnsImageLayer;
                final kbVid = kbImg == null ? _activePreviewClip : null;
                final isImg = kbImg != null;
                final targetLabel = isImg
                    ? 'Image: ${kbImg.name} (${(kbImg.endSec - kbImg.startSec).toStringAsFixed(1)}s)'
                    : (kbVid != null
                        ? (_isBlackVideoClip(kbVid)
                            ? 'Add an Image or Video to animate'
                            : 'Video: ${kbVid.name}')
                        : 'Select an Image or Video clip');
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4.5),
                  margin: const EdgeInsets.only(bottom: 6),
                  decoration: BoxDecoration(
                    color: (isImg
                            ? const Color(0xFF06B6D4)
                            : const Color(0xFFF59E0B))
                        .withAlpha(24),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: (isImg
                              ? const Color(0xFF06B6D4)
                              : const Color(0xFFF59E0B))
                          .withAlpha(110),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isImg ? Icons.image_rounded : Icons.videocam_rounded,
                        size: 12.5,
                        color: isImg
                            ? const Color(0xFF22D3EE)
                            : const Color(0xFFFBBF24),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          targetLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.0,
                            fontWeight: FontWeight.bold,
                            color: isImg
                                ? const Color(0xFFA5F3FC)
                                : const Color(0xFFFDE68A),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }(),
              const Text(
                'Works on BOTH Photos/Images (converts to smooth 30fps video) AND Videos (documentary zoom/pan).',
                style: TextStyle(fontSize: 11.0, color: Colors.white60),
              ),
              const SizedBox(height: 6),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: 4,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 5,
                  crossAxisSpacing: 5,
                  childAspectRatio: 3.1,
                ),
                itemBuilder: (ctx, i) {
                  const kbModes = [
                    (id: 'zoom_in', label: 'Zoom In', icon: Icons.zoom_in_rounded),
                    (id: 'zoom_out', label: 'Zoom Out', icon: Icons.zoom_out_rounded),
                    (id: 'pan_right', label: 'Pan Right', icon: Icons.east_rounded),
                    (id: 'pan_left', label: 'Pan Left', icon: Icons.west_rounded),
                  ];
                  final m = kbModes[i];
                  final isSel = _kenBurnsMode == m.id;
                  return InkWell(
                    onTap: _isProcessing
                        ? null
                        : () => setState(() => _kenBurnsMode = m.id),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: BoxDecoration(
                        color: isSel
                            ? const Color(0xFFF59E0B).withAlpha(36)
                            : StudioTheme.current.bgInput,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isSel
                              ? const Color(0xFFF59E0B)
                              : Colors.white.withAlpha(24),
                          width: isSel ? 1.2 : 0.85,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            m.icon,
                            size: 13,
                            color: isSel
                                ? const Color(0xFFFBBF24)
                                : Colors.white54,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              m.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight:
                                    isSel ? FontWeight.bold : FontWeight.w500,
                                color: isSel ? Colors.white : Colors.white70,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Zoom Strength:',
                      style: TextStyle(fontSize: 11.0)),
                  Text(
                    '+${_kenBurnsAmount.round()}%',
                    style: const TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFFFBBF24),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _kenBurnsAmount,
                min: 5.0,
                max: 35.0,
                divisions: 15,
                activeColor: const Color(0xFFF59E0B),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _kenBurnsAmount = v),
              ),
              () {
                final kbImg = _activeKenBurnsImageLayer;
                final canRunKb = kbImg != null ||
                    (_activePreviewClip != null &&
                        !_isBlackVideoClip(_activePreviewClip!));
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (kbImg != null) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Image Motion Duration:',
                              style: TextStyle(fontSize: 11.0)),
                          Text(
                            '${(kbImg.endSec - kbImg.startSec).clamp(1.0, 60.0).toStringAsFixed(1)}s',
                            style: const TextStyle(
                              fontSize: 11.0,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Consolas',
                              color: Color(0xFF22D3EE),
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: (kbImg.endSec - kbImg.startSec).clamp(2.0, 30.0),
                        min: 2.0,
                        max: 30.0,
                        divisions: 28,
                        activeColor: const Color(0xFF06B6D4),
                        onChanged: _isProcessing
                            ? null
                            : (v) {
                                setState(() {
                                  kbImg.endSec = kbImg.startSec + v;
                                  _kenBurnsImageDurSec = v;
                                });
                              },
                      ),
                    ],
                    ElevatedButton.icon(
                      onPressed: (_isAnyBusy || !canRunKb)
                          ? null
                          : _handleApplyKenBurnsZoom,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kbImg != null
                            ? const Color(0xFF06B6D4)
                            : const Color(0xFFF59E0B),
                        foregroundColor: Colors.black,
                      ),
                      icon: Icon(
                        kbImg != null
                            ? Icons.auto_awesome_motion_rounded
                            : Icons.motion_photos_on_rounded,
                        size: 14,
                      ),
                      label: Text(
                        kbImg != null
                            ? 'Animate Image (${(kbImg.endSec - kbImg.startSec).clamp(1.0, 60.0).toStringAsFixed(1)}s Ken Burns)'
                            : 'Apply Ken Burns to Video',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                );
              }(),
            ],
          ),
          accent: const Color(0xFFF59E0B),
        ),

        // 6. 1-CLICK FREEZE FRAME (AT PLAYHEAD)
        _buildToolCard(
          'Freeze Frame (At Playhead)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.pause_circle_outline_rounded,
                      size: 13, color: Color(0xFF38BDF8)),
                  const SizedBox(width: 5),
                  Text(
                    'Playhead Position: ${_formatDuration(_currentPos)}',
                    style: const TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFF38BDF8),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (final sec in const [1.0, 2.0, 3.0, 5.0])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: InkWell(
                          onTap: _isProcessing
                              ? null
                              : () => setState(() => _freezeHoldSec = sec),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: (_freezeHoldSec - sec).abs() < 0.05
                                  ? const Color(0xFF38BDF8).withAlpha(38)
                                  : StudioTheme.current.bgInput,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: (_freezeHoldSec - sec).abs() < 0.05
                                    ? const Color(0xFF38BDF8)
                                    : Colors.white24,
                              ),
                            ),
                            child: Text(
                              '${sec.round()}s',
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight: (_freezeHoldSec - sec).abs() < 0.05
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: (_freezeHoldSec - sec).abs() < 0.05
                                    ? const Color(0xFF7DD3FC)
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Hold Duration:',
                      style: TextStyle(fontSize: 11.0)),
                  Text(
                    '${_freezeHoldSec.toStringAsFixed(1)}s',
                    style: const TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFF7DD3FC),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _freezeHoldSec,
                min: 0.5,
                max: 6.0,
                divisions: 11,
                activeColor: const Color(0xFF38BDF8),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _freezeHoldSec = v),
              ),
              ElevatedButton.icon(
                onPressed: (_isAnyBusy || !hasVideos)
                    ? null
                    : _handleInsertFreezeFrame,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF38BDF8),
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.ac_unit_rounded, size: 14),
                label: Text(
                  'Insert ${_freezeHoldSec.toStringAsFixed(1)}s Freeze Frame',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          accent: const Color(0xFF38BDF8),
        ),

        // 7. 1-CLICK FADE IN / FADE OUT (VIDEO + AUDIO SYNC)
        _buildToolCard(
          'Fade In / Fade Out (Video + Audio)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  for (final colOpt in const [
                    (id: 'black', label: 'Fade Black'),
                    (id: 'white', label: 'Flash White'),
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: InkWell(
                          onTap: _isProcessing
                              ? null
                              : () => setState(() => _fadeColor = colOpt.id),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 4.5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _fadeColor == colOpt.id
                                  ? const Color(0xFF818CF8).withAlpha(42)
                                  : StudioTheme.current.bgInput,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: _fadeColor == colOpt.id
                                    ? const Color(0xFF818CF8)
                                    : Colors.white24,
                              ),
                            ),
                            child: Text(
                              colOpt.label,
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight: _fadeColor == colOpt.id
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: _fadeColor == colOpt.id
                                    ? Colors.white
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Fade In (Start):',
                      style: TextStyle(fontSize: 11.0)),
                  Text(
                    '${_fadeInSec.toStringAsFixed(1)}s',
                    style: const TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFFA5B4FC),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _fadeInSec,
                min: 0.0,
                max: 4.0,
                divisions: 16,
                activeColor: const Color(0xFF818CF8),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        setState(() => _fadeInSec = v);
                        _markHistoryDirty();
                      },
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Fade Out (End):',
                      style: TextStyle(fontSize: 11.0)),
                  Text(
                    '${_fadeOutSec.toStringAsFixed(1)}s',
                    style: const TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFFA5B4FC),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _fadeOutSec,
                min: 0.0,
                max: 4.0,
                divisions: 16,
                activeColor: const Color(0xFF818CF8),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        setState(() => _fadeOutSec = v);
                        _markHistoryDirty();
                      },
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_outline_rounded,
                        size: 11.5, color: Color(0xFF4ADE80)),
                    const SizedBox(width: 4),
                    const Expanded(
                      child: Text(
                        'Live Preview + Auto-Included in Main Export',
                        style: TextStyle(fontSize: 11.0, color: Color(0xFF86EFAC)),
                      ),
                    ),
                    if (_fadeInSec > 0.01 || _fadeOutSec > 0.01)
                      InkWell(
                        onTap: _isProcessing
                            ? null
                            : () => setState(() {
                                  _fadeInSec = 0.0;
                                  _fadeOutSec = 0.0;
                                }),
                        child: const Text(
                          'Reset',
                          style: TextStyle(
                            fontSize: 11.0,
                            fontWeight: FontWeight.bold,
                            color: Colors.redAccent,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: (_isProcessing ||
                        !hasVideos ||
                        (_fadeInSec <= 0.05 && _fadeOutSec <= 0.05))
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.applyFadeInOut(
                            path,
                            fadeInSec: _fadeInSec,
                            fadeOutSec: _fadeOutSec,
                            fadeColor: _fadeColor,
                            onProgress: onProg,
                          ),
                          'Fade In/Out',
                        ),
                icon: const Icon(Icons.gradient_rounded, size: 14),
                label: const Text('Bake Fade to Clip (Optional)'),
              ),
            ],
          ),
          accent: const Color(0xFF818CF8),
          onReset: _resetFadeGroup,
        ),

        // 8. AUTO RETENTION PUNCH-IN ZOOM (YOUTUBE RETENTION BOOST)
        _buildToolCard(
          'Auto Retention Punch-In Zoom',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Automatically alternates 100% <-> Zoomed shots every few seconds (Head-Safe) to keep YouTube & Reels viewers hooked.',
                style: TextStyle(fontSize: 11.0, color: Colors.white60),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (final sec in const [5.0, 8.0, 12.0, 15.0])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: InkWell(
                          onTap: _isProcessing
                              ? null
                              : () => setState(() => _punchZoomIntervalSec = sec),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 4.5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: (_punchZoomIntervalSec - sec).abs() < 0.1
                                  ? const Color(0xFFFB7185).withAlpha(40)
                                  : StudioTheme.current.bgInput,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: (_punchZoomIntervalSec - sec).abs() < 0.1
                                    ? const Color(0xFFFB7185)
                                    : Colors.white24,
                              ),
                            ),
                            child: Text(
                              'Every ${sec.round()}s',
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight:
                                    (_punchZoomIntervalSec - sec).abs() < 0.1
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                color: (_punchZoomIntervalSec - sec).abs() < 0.1
                                    ? const Color(0xFFFDA4AF)
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Punch Zoom Depth:',
                      style: TextStyle(fontSize: 11.0)),
                  Text(
                    '${(100 + _punchZoomPercent).round()}%',
                    style: const TextStyle(
                      fontSize: 11.0,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Consolas',
                      color: Color(0xFFFDA4AF),
                    ),
                  ),
                ],
              ),
              Slider(
                value: _punchZoomPercent,
                min: 6.0,
                max: 24.0,
                divisions: 9,
                activeColor: const Color(0xFFFB7185),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _punchZoomPercent = v),
              ),
              StudioCompactToggle(
                label: 'Smooth Breathing Zoom (instead of Cut)',
                subtitle: 'OFF = Fast YouTube Punch-Cut • ON = Smooth Wave',
                value: _punchZoomSmooth,
                activeColor: const Color(0xFFFB7185),
                enabled: !_isProcessing,
                onChanged: (v) => setState(() => _punchZoomSmooth = v),
              ),
              const SizedBox(height: 6),
              ElevatedButton.icon(
                onPressed: (_isAnyBusy || !hasVideos)
                    ? null
                    : _handleApplyRetentionPunchZoom,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFB7185),
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.center_focus_strong_rounded, size: 14),
                label: Text(
                  'Apply Retention Punch-In (${_punchZoomIntervalSec.round()}s)',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          accent: const Color(0xFFFB7185),
        ),
      ],
    );
  }

  /// Adds any downloaded stock video or generated AI video to V1 Timeline or V2 B-Roll Overlay.
  Future<void> _addVideoToTimelineTarget(
    String path, {
    required bool asOverlayV2,
    double? startAtSec,
    double? maxDurationSec,
  }) async {
    if (!File(path).existsSync()) return;
    _addFileToMediaPool(path);

    if (!asOverlayV2 || _clips.isEmpty) {
      await _addMediaToTimeline(path, autoPlay: true);
      if (mounted) {
        setState(() {
          _lastOutputPath = path;
          _showStatusCard = true;
        });
      }
      return;
    }

    final probedDur = await ClipService.probeDurationSec(path);
    if (!mounted) return;
    final dur = (maxDurationSec != null && maxDurationSec > 0.3)
        ? math.min(probedDur, maxDurationSec)
        : probedDur;
    final startAt = (startAtSec ?? _currentSec).clamp(0.0, 99999.0).toDouble();
    final layerId = 'v2_vid_${DateTime.now().microsecondsSinceEpoch}';

    _pushHistory();
    final newLayer = TimelineLayer(
      id: layerId,
      type: 'video',
      name: p.basename(path),
      content: path,
      startSec: startAt,
      endSec: startAt + dur,
      position: 'center',
      size: 500,
      trackLane: 0,
    )..sourceDurationSec = probedDur;

    final fx = EffectsStore.of(layerId);
    setState(() {
      _layers.add(newLayer);
      _layerStyles[layerId] = LayerStyle();
      _selectedLayerId = layerId;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _lastOutputPath = path;
      _statusMessage =
          'Added "${newLayer.name}" on V2 (${startAt.toStringAsFixed(1)}s–${(startAt + dur).toStringAsFixed(1)}s)';
      _showStatusCard = true;
    });
    _ensureV2OverlayPreviewFrames(newLayer, fx);
  }

  /// Adds an HD Transparent PNG Sticker onto V2 Timeline with live-editable Properties metadata + Pop/Pulse/Slide animation!
  Future<void> _addStickerPngToTimeline(
    String pngPath, {
    required String label,
    String animMode = 'pop',
    StudioStickerPreset? stickerPreset,
    String? customPrimaryText,
    String? customSecondaryText,
    double? startAtSec,
    double durationSec = 4.0,
    double xPos = 0.78,
    double yPos = 0.22,
    int size = 230,
  }) async {
    if (!File(pngPath).existsSync()) return;
    _addFileToMediaPool(pngPath, silent: true);

    final startAt = (startAtSec ?? _currentSec).clamp(0.0, 99999.0).toDouble();
    final dur = durationSec.clamp(0.8, 3600.0).toDouble();
    final endAt = startAt + dur;
    final layerId = 'stk_${DateTime.now().microsecondsSinceEpoch}';

    _pushHistory();
    final newLayer = TimelineLayer(
      id: layerId,
      type: 'image',
      name: label,
      content: pngPath,
      startSec: startAt,
      endSec: endAt,
      position: 'custom',
      xPos: xPos,
      yPos: yPos,
      size: size,
      trackLane: 0,
    );

    final newStyle = LayerStyle();
    if (stickerPreset != null) {
      newStyle.stickerPresetId = stickerPreset.id;
      newStyle.stickerPrimaryText =
          (customPrimaryText != null && customPrimaryText.trim().isNotEmpty)
              ? customPrimaryText.trim()
              : stickerPreset.primaryText;
      newStyle.stickerSecondaryText =
          (customSecondaryText != null && customSecondaryText.trim().isNotEmpty)
              ? customSecondaryText.trim()
              : stickerPreset.secondaryText;
      newStyle.stickerBgColor1 = stickerPreset.bgColor1;
      newStyle.stickerBgColor2 = stickerPreset.bgColor2;
      newStyle.stickerTextColor = stickerPreset.textColor;
      newStyle.stickerAccentColor = stickerPreset.accentColor;
      newStyle.stickerBorderColor = stickerPreset.borderColor;
      newStyle.stickerShape = stickerPreset.shape;
      newStyle.stickerIconKind = stickerPreset.iconKind;
      newStyle.stickerIsRtl = stickerPreset.isRtl ||
          TextMotionRenderer.hasRtlChars(newStyle.stickerPrimaryText) ||
          TextMotionRenderer.hasRtlChars(newStyle.stickerSecondaryText);
    }

    final fx = EffectsStore.of(layerId);
    fx.keyframes.clear();
    if (animMode == 'pop') {
      fx.easing = 'ease_out';
      fx.keyframes.addAll([
        KeyframePoint(
          timeSec: startAt,
          scale: 0.25,
          rotation: -8,
          xPos: xPos,
          yPos: yPos,
          opacity: 0.0,
          blur: 0,
        ),
        KeyframePoint(
          timeSec: startAt + 0.24,
          scale: 1.12,
          rotation: 2,
          xPos: xPos,
          yPos: yPos,
          opacity: 1.0,
          blur: 0,
        ),
        KeyframePoint(
          timeSec: startAt + 0.40,
          scale: 1.0,
          rotation: 0,
          xPos: xPos,
          yPos: yPos,
          opacity: 1.0,
          blur: 0,
        ),
        if (dur > 0.9)
          KeyframePoint(
            timeSec: endAt - 0.25,
            scale: 1.0,
            rotation: 0,
            xPos: xPos,
            yPos: yPos,
            opacity: 1.0,
            blur: 0,
          ),
        if (dur > 0.9)
          KeyframePoint(
            timeSec: endAt,
            scale: 0.65,
            rotation: 0,
            xPos: xPos,
            yPos: yPos,
            opacity: 0.0,
            blur: 0,
          ),
      ]);
    } else if (animMode == 'pulse') {
      fx.easing = 'ease_in_out';
      fx.keyframes.add(KeyframePoint(
        timeSec: startAt,
        scale: 0.65,
        rotation: 0,
        xPos: xPos,
        yPos: yPos,
        opacity: 0.0,
        blur: 0,
      ));
      double t = startAt + 0.30;
      bool up = true;
      while (t < endAt - 0.35) {
        fx.keyframes.add(KeyframePoint(
          timeSec: t,
          scale: up ? 1.09 : 0.96,
          rotation: 0,
          xPos: xPos,
          yPos: yPos,
          opacity: 1.0,
          blur: 0,
        ));
        up = !up;
        t += 0.45;
      }
      fx.keyframes.add(KeyframePoint(
        timeSec: endAt,
        scale: 0.92,
        rotation: 0,
        xPos: xPos,
        yPos: yPos,
        opacity: 0.0,
        blur: 0,
      ));
    } else if (animMode == 'slide') {
      fx.easing = 'ease_out';
      fx.keyframes.addAll([
        KeyframePoint(
          timeSec: startAt,
          scale: 1.0,
          rotation: 0,
          xPos: xPos,
          yPos: (yPos + 0.14).clamp(0.05, 1.15),
          opacity: 0.0,
          blur: 0,
        ),
        KeyframePoint(
          timeSec: startAt + 0.32,
          scale: 1.0,
          rotation: 0,
          xPos: xPos,
          yPos: yPos,
          opacity: 1.0,
          blur: 0,
        ),
      ]);
    }

    setState(() {
      _layers.add(newLayer);
      _layerStyles[layerId] = newStyle;
      _selectedLayerId = layerId;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _statusMessage = newStyle.isEditableSticker
          ? 'Added Editable Sticker "$label" — edit Line 1/Line 2 & colors in Properties!'
          : 'Added Sticker "$label" on V2 (drag/resize on Preview!)';
      _showStatusCard = true;
    });
  }

  /// Adds an Audio-Reactive Spectrum Visualizer Layer onto V2+ Timeline synced to the video/audio track!
  Future<void> _addAudioSpectrumToTimeline(
    AudioSpectrumPreset preset, {
    String? customAudioPath,
    String? color1Override,
    String? color2Override,
    double? startAtSec,
    double? durationSec,
    double? xPos,
    double? yPos,
    int? size,
  }) async {
    final startAt = (startAtSec ?? _currentSec).clamp(0.0, 99999.0).toDouble();
    final remaining = (_playableTimelineEndSec - startAt).clamp(6.0, 600.0).toDouble();
    final dur = (durationSec ?? remaining).clamp(1.0, 3600.0).toDouble();
    final layerId = 'spec_${DateTime.now().microsecondsSinceEpoch}';

    _pushHistory();
    final newLayer = TimelineLayer(
      id: layerId,
      type: 'shape',
      name: 'Spectrum: ${preset.name}',
      content: 'audio_spectrum',
      startSec: startAt,
      endSec: startAt + dur,
      position: 'custom',
      xPos: xPos ?? preset.defaultX,
      yPos: yPos ?? preset.defaultY,
      size: size ?? preset.defaultSize,
      color: color1Override ?? preset.color1,
      bgOpacity: 1.0,
      trackLane: 0,
    );
    final newStyle = LayerStyle(
      spectrumPresetId: preset.id,
      spectrumSourcePath: customAudioPath ?? '',
      spectrumColor1: color1Override ?? preset.color1,
      spectrumColor2: color2Override ?? preset.color2,
      spectrumBarCount: preset.defaultBarCount,
      spectrumSensitivity: preset.defaultSensitivity,
      spectrumThickness: preset.defaultThickness,
      spectrumGlow: preset.defaultGlow,
      spectrumMirror: preset.defaultMirror,
    );

    setState(() {
      _layers.add(newLayer);
      _layerStyles[layerId] = newStyle;
      _selectedLayerId = layerId;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _statusMessage =
          'Added Audio Spectrum "${preset.name}" — syncing with audio track...';
      _showStatusCard = true;
    });

    final resolved = _resolveSpectrumAudioAt(newStyle, startAt);
    final srcPath = resolved.path;
    if (srcPath != null && srcPath.isNotEmpty && File(srcPath).existsSync()) {
      _spectrumAnalysisRequested.add(srcPath);
      final data = await AudioSpectrumAnalyzer.analyzeFile(
        srcPath,
        ffmpegExePath: FFmpegService.ffmpegPath,
      );
      if (mounted) {
        setState(() {
          _statusMessage = data != null
              ? 'Audio Spectrum "${preset.name}" synced to ${p.basename(srcPath)}!'
              : 'Audio Spectrum "${preset.name}" ready (edit colors & bars in Properties!)';
        });
      }
    }
  }

  /// Adds OR applies any of the 276+ Motion Text Presets & News Tickers (پٹی) onto the Timeline!
  Future<void> _applyOrAddMotionTextPreset(
    TextMotionPreset preset, {
    required bool applyToSelected,
    String? textOverride,
    String? subtitleOverride,
    String? badgeOverride,
    String? directionOverride,
    String? positionOverride,
    double? speedOverride,
    double? startAtSec,
    double? durationSec,
  }) async {
    final effectiveText = (textOverride != null && textOverride.trim().isNotEmpty)
        ? textOverride.trim()
        : preset.sampleTitle;
    final effectiveSub =
        subtitleOverride != null ? subtitleOverride.trim() : preset.sampleSubtitle;
    final effectiveBadge =
        badgeOverride != null ? badgeOverride.trim() : preset.sampleBadge;
    final isRtl = preset.isRtl || TextMotionRenderer.hasRtlChars(effectiveText);

    String fontPath = _activeFontPath;
    if (isRtl) {
      fontPath = StudioFontManager.resolvePath('Jameel Noori Nastaleeq') ??
          StudioFontManager.resolvePath('Noto Nastaliq Urdu') ??
          StudioFontManager.resolvePath('Tahoma (Urdu/Arabic)') ??
          fontPath;
    }
    final fam = await StudioFontManager.loadFontFamily(fontPath) ??
        _loadedTextFontFamily;
    if (!mounted) return;

    final sel = _selectedLayer;
    if (applyToSelected && sel != null && sel.type == 'text') {
      _pushHistory();
      final st = _layerStyles.putIfAbsent(sel.id, () => LayerStyle());
      setState(() {
        st.textAnimId = preset.id;
        st.tickerEnabled = preset.isTicker;
        st.accentColor = preset.accentColor;
        st.accentColor2 = preset.accentColor2;
        st.bgColor = preset.bgColor;
        st.hasBackground = preset.hasBg;
        st.bgCornerRadius = preset.cornerRadius;
        st.hasStroke = preset.hasStroke;
        st.strokeColor = preset.strokeColor;
        st.strokeWidth = preset.strokeWidth;
        st.hasShadow = preset.hasShadow;
        st.isItalic = preset.isItalic;
        st.isRtl = isRtl;
        if (effectiveSub.isNotEmpty || subtitleOverride != null) {
          st.textSubtitle = effectiveSub;
        }
        if (effectiveBadge.isNotEmpty || badgeOverride != null) {
          st.textBadge = effectiveBadge;
        }
        if (preset.isTicker) {
          st.tickerDirection = directionOverride ?? preset.tickerDirection;
          st.tickerPosition = positionOverride ?? preset.tickerPosition;
          st.tickerSpeed = speedOverride ?? preset.tickerSpeed;
          st.tickerHeight = preset.tickerHeight;
        }
        sel.color = preset.textColor;
        sel.bgOpacity = preset.bgOpacity;
        sel.isBold = preset.isBold;
        sel.letterSpacing = preset.letterSpacing;
        if (isRtl) sel.fontPath = fontPath;
        if (fam != null) _layerFontFamilies[sel.id] = fam;
        _statusMessage = 'Applied "${preset.name}" to "${sel.name}"';
        _showStatusCard = true;
      });
      return;
    }

    _pushHistory();
    final startAt = (startAtSec ?? _currentSec).clamp(0.0, 99999.0).toDouble();
    final defaultDur = preset.isTicker
        ? math.max(8.0, (_playableTimelineEndSec - startAt).clamp(8.0, 60.0))
        : 5.0;
    final dur = (durationSec ?? defaultDur).clamp(0.8, 3600.0).toDouble();
    final layerId = 'mtxt_${DateTime.now().microsecondsSinceEpoch}';
    final shortName = effectiveText.length > 26
        ? '${effectiveText.substring(0, 26)}…'
        : effectiveText;

    final newLayer = TimelineLayer(
      id: layerId,
      type: 'text',
      name: preset.isTicker ? 'Ticker: $shortName' : shortName,
      content: effectiveText,
      startSec: startAt,
      endSec: startAt + dur,
      position: 'custom',
      xPos: preset.xPos,
      yPos: (positionOverride == 'top')
          ? 0.05
          : (positionOverride == 'bottom' ? 0.94 : preset.yPos),
      size: preset.fontSize,
      color: preset.textColor,
      fontPath: fontPath,
      align: preset.align,
      textCase: 'normal',
      letterSpacing: preset.letterSpacing,
      lineSpacing: isRtl ? 1.45 : 1.2,
      bgOpacity: preset.bgOpacity,
      isBold: preset.isBold,
    );

    final newStyle = LayerStyle(
      hasBackground: preset.hasBg,
      bgColor: preset.bgColor,
      bgCornerRadius: preset.cornerRadius,
      hasStroke: preset.hasStroke,
      strokeColor: preset.strokeColor,
      strokeWidth: preset.strokeWidth,
      hasShadow: preset.hasShadow,
      isItalic: preset.isItalic,
      isRtl: isRtl,
      textAnimId: preset.id,
      textSubtitle: effectiveSub,
      textBadge: effectiveBadge,
      accentColor: preset.accentColor,
      accentColor2: preset.accentColor2,
      tickerEnabled: preset.isTicker,
      tickerDirection: directionOverride ?? preset.tickerDirection,
      tickerPosition: positionOverride ?? preset.tickerPosition,
      tickerSpeed: speedOverride ?? preset.tickerSpeed,
      tickerHeight: preset.tickerHeight,
    );

    setState(() {
      _layers.add(newLayer);
      _layerStyles[layerId] = newStyle;
      if (fam != null) _layerFontFamilies[layerId] = fam;
      _selectedLayerId = layerId;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _textController.text = effectiveText;
      _propTextController.text = effectiveText;
      _statusMessage = preset.isTicker
          ? 'Added Scrolling Ticker Strip (پٹی): "${preset.name}"'
          : 'Added Motion Text "${preset.name}" on Timeline!';
      _showStatusCard = true;
    });
  }

  /// Stabilizes the active/selected shaky V1 video clip (2-Pass Vidstab + Deshake fallback)
  Future<void> _runStabilizeActiveVideo({
    String? strengthOverride,
    String? borderModeOverride,
    bool? replaceClipOverride,
  }) async {
    final targetClip = _selectedClip ?? _activePreviewClip;
    if (targetClip == null || !File(targetClip.path).existsSync()) {
      _setStatus('Add or select a shaky video clip on V1 first.');
      return;
    }
    if (_isImageClip(targetClip)) {
      _setStatus('Video Stabilizer works on video clips (not static images).');
      return;
    }
    if (_isAnyBusy) return;

    final effStrength = strengthOverride ?? _stabilizeStrength;
    final effBorders = borderModeOverride ?? _stabilizeBorders;
    final effReplace = replaceClipOverride ?? _stabilizeReplaceClip;

    setState(() {
      _isProcessing = true;
      _progress = 0.03;
      _statusMessage = 'Stabilizing "${targetClip.name}" ($effStrength)...';
      _showStatusCard = true;
    });
    _syncSpinner();

    try {
      final outPath = await FFmpegService.stabilizeVideo(
        targetClip.path,
        strength: effStrength,
        borderMode: effBorders,
        onStatus: (msg) {
          if (mounted) setState(() => _statusMessage = msg);
        },
        onProgress: (v) {
          if (mounted) {
            setState(() {
              _progress = v.clamp(0.02, 0.99);
            });
          }
        },
      );
      if (!mounted) return;
      _lastOutputPath = outPath;
      if (effReplace) {
        await _replaceClipInTimeline(targetClip, outPath, autoPlay: true);
      } else {
        await _addMediaToTimeline(outPath, autoPlay: true);
      }
      if (!mounted) return;
      setState(() {
        _progress = 1.0;
        _statusMessage = effReplace
            ? 'Video Stabilized ($effStrength) & replaced on V1: ${p.basename(outPath)} (Ctrl+Z Undo)'
            : 'Video Stabilized ($effStrength): ${p.basename(outPath)}';
        _showStatusCard = true;
      });
    } catch (e) {
      if (!mounted) return;
      _setStatus(
        FFmpegService.isCancelRequested
            ? 'Stabilization cancelled.'
            : 'Stabilize Error: $e',
      );
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  Widget _buildVideoTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Video Effects Studio (Film Grain • 34 Pro FX)',
          VideoEffectsCard(
            isProcessing: _isAnyBusy,
            activeEffectId: _activeVideoEffect,
            effectIntensity: _videoEffectIntensity,
            filmGrain: _filmGrain,
            beforeAfter: _colorBeforeAfter,
            onSelectEffect: (effectId) {
              _pushHistory();
              final pr = VideoEffectLibrary.byId(effectId);
              setState(() {
                _activeVideoEffect = effectId;
                _colorBeforeAfter = false;
                _statusMessage = pr != null
                    ? 'Applied Video Effect: ${pr.name} (${(_videoEffectIntensity * 100).round()}%)'
                    : 'Video Effect removed (Original)';
                _showStatusCard = true;
              });
            },
            onChangeIntensity: (v) {
              setState(() => _videoEffectIntensity = v);
              _markHistoryDirty();
            },
            onChangeFilmGrain: (v) {
              setState(() {
                _filmGrain = v;
                _colorBeforeAfter = false;
              });
              _markHistoryDirty();
            },
            onToggleBeforeAfter: (ba) {
              setState(() => _colorBeforeAfter = ba);
            },
            onResetEffects: () {
              _pushHistory();
              setState(() {
                _activeVideoEffect = 'none';
                _videoEffectIntensity = 0.80;
                _filmGrain = 0.0;
                _colorBeforeAfter = false;
                _statusMessage = 'Video Effects & Film Grain reset.';
                _showStatusCard = true;
              });
            },
          ),
          accent: const Color(0xFFEC4899),
        ),
        _buildToolCard(
          'Video Stabilizer (Fix Shaky Video)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _stabilizeStrength,
                      isDense: true,
                      isExpanded: true,
                      style: const TextStyle(fontSize: 11, color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Smoothness',
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                            value: 'light', child: Text('Light (Subtle)')),
                        DropdownMenuItem(
                            value: 'medium', child: Text('Medium (Balanced)')),
                        DropdownMenuItem(
                            value: 'strong', child: Text('Strong (Heavy Shake)')),
                        DropdownMenuItem(
                            value: 'tripod', child: Text('Tripod Lock (Max)')),
                      ],
                      onChanged: _isAnyBusy
                          ? null
                          : (v) => setState(
                              () => _stabilizeStrength = v ?? 'medium'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _stabilizeBorders,
                      isDense: true,
                      isExpanded: true,
                      style: const TextStyle(fontSize: 11, color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Edges',
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                            value: 'zoom', child: Text('Auto Zoom (Clean)')),
                        DropdownMenuItem(
                            value: 'keep', child: Text('Keep Borders')),
                      ],
                      onChanged: _isAnyBusy
                          ? null
                          : (v) =>
                              setState(() => _stabilizeBorders = v ?? 'zoom'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              StudioCompactToggle(
                label: 'Replace Active Clip on Timeline',
                value: _stabilizeReplaceClip,
                activeColor: const Color(0xFF22C55E),
                enabled: !_isAnyBusy,
                boxed: true,
                onChanged: (v) => setState(() => _stabilizeReplaceClip = v),
              ),
              const SizedBox(height: 6),
              ElevatedButton.icon(
                onPressed: (_isAnyBusy || !hasVideos)
                    ? null
                    : () => _runStabilizeActiveVideo(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.video_stable_rounded, size: 15),
                label: const Text(
                  'Stabilize Shaky Video',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          accent: const Color(0xFF22C55E),
        ),
        _buildToolCard(
          'Stock Videos (Search & Download)',
          StockVideoCard(
            isProcessing: _isAnyBusy,
            onStatusUpdate: (busy, status, prog) {
              setState(() {
                _isProcessing = busy;
                _statusMessage = status;
                _progress = prog;
                _showStatusCard = true;
              });
              _syncSpinner();
            },
            onStockVideoReady: (path, {required asOverlayV2}) async {
              await _addVideoToTimelineTarget(
                path,
                asOverlayV2: asOverlayV2,
              );
            },
          ),
          accent: const Color(0xFF06B6D4),
        ),
        _buildToolCard(
          'Stickers Studio (Subscribe • Sale • Buy Now)',
          StickersStudioCard(
            isProcessing: _isAnyBusy,
            onStatusUpdate: (busy, status, prog) {
              setState(() {
                _isProcessing = busy;
                _statusMessage = status;
                _progress = prog;
                _showStatusCard = true;
              });
              _syncSpinner();
            },
            onStickerReady: (pngPath,
                {required label,
                required animMode,
                stickerPreset,
                customPrimaryText,
                customSecondaryText}) async {
              await _addStickerPngToTimeline(
                pngPath,
                label: label,
                animMode: animMode,
                stickerPreset: stickerPreset,
                customPrimaryText: customPrimaryText,
                customSecondaryText: customSecondaryText,
              );
            },
          ),
          accent: const Color(0xFFFACC15),
        ),
        _buildToolCard(
          'Free Online Open-Source AI Video Generator',
          OnlineAiVideoCard(
            isProcessing: _isAnyBusy,
            onStatusUpdate: (busy, status, prog) {
              setState(() {
                _isProcessing = busy;
                _statusMessage = status;
                _progress = prog;
                _showStatusCard = true;
              });
              _syncSpinner();
            },
            onVideoGenerated: (path, {required asOverlayV2}) async {
              await _addVideoToTimelineTarget(
                path,
                asOverlayV2: asOverlayV2,
              );
            },
          ),
          accent: const Color(0xFFA855F7),
        ),
        _buildToolCard(
          'Merge Videos',
          ElevatedButton.icon(
            onPressed:
                (_isProcessing || _clips.length < 2) ? null : () => _runMerge(),
            icon: const Icon(Icons.merge_type_rounded, size: 14),
            label: Text('Merge (${_clips.length})'),
          ),
        ),
        _buildToolCard(
          'Trim Video',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _startController,
                        style: const TextStyle(fontSize: 11.5),
                        decoration:
                            const InputDecoration(labelText: 'Start'))),
                const SizedBox(width: 6),
                Expanded(
                    child: TextField(
                        controller: _endController,
                        style: const TextStyle(fontSize: 11.5),
                        decoration: const InputDecoration(labelText: 'End'))),
              ]),
              const SizedBox(height: 6),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.trimVideo(
                              path, _startController.text, _endController.text,
                              onProgress: onProg),
                          'Trimming',
                        ),
                child: const Text('Trim'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Remove Middle Section',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _cutStartController,
                        style: const TextStyle(fontSize: 11.5),
                        decoration: const InputDecoration(labelText: 'From'))),
                const SizedBox(width: 6),
                Expanded(
                    child: TextField(
                        controller: _cutEndController,
                        style: const TextStyle(fontSize: 11.5),
                        decoration: const InputDecoration(labelText: 'To'))),
              ]),
              const SizedBox(height: 6),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.removeSection(path,
                              _cutStartController.text, _cutEndController.text,
                              onProgress: onProg),
                          'Removing Section',
                        ),
                child: const Text('Remove Part'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Split / Speed / Resize / Rotate',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _splitController,
                        style: const TextStyle(fontSize: 11.5),
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Split (sec)'))),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.splitVideo(path,
                                int.tryParse(_splitController.text) ?? 60,
                                onProgress: onProg),
                            'Splitting',
                          ),
                  child: const Text('Split'),
                ),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<double>(
                    value: _selectedSpeed,
                    isDense: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    items: const [
                      DropdownMenuItem(value: 0.5, child: Text('0.5x')),
                      DropdownMenuItem(value: 1.25, child: Text('1.25x')),
                      DropdownMenuItem(value: 1.5, child: Text('1.5x')),
                      DropdownMenuItem(value: 2.0, child: Text('2.0x')),
                    ],
                    onChanged: _isProcessing
                        ? null
                        : (v) => setState(() => _selectedSpeed = v ?? 2.0),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.changeSpeed(
                                path, _selectedSpeed,
                                onProgress: onProg),
                            'Speed',
                          ),
                  child: const Text('Speed'),
                ),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    value: _selectedHeight,
                    isDense: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    items: const [
                      DropdownMenuItem(value: 1080, child: Text('1080p')),
                      DropdownMenuItem(value: 720, child: Text('720p')),
                      DropdownMenuItem(value: 480, child: Text('480p')),
                    ],
                    onChanged: _isProcessing
                        ? null
                        : (v) => setState(() => _selectedHeight = v ?? 720),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.resizeVideo(
                                path, _selectedHeight,
                                onProgress: onProg),
                            'Resize',
                          ),
                  child: const Text('Resize'),
                ),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _selectedRotate,
                    isDense: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    items: const [
                      DropdownMenuItem(
                          value: '90_cw', child: Text('Rotate 90°')),
                      DropdownMenuItem(
                          value: '90_ccw', child: Text('Rotate -90°')),
                      DropdownMenuItem(value: '180', child: Text('180°')),
                      DropdownMenuItem(value: 'hflip', child: Text('Mirror')),
                      DropdownMenuItem(value: 'vflip', child: Text('Flip')),
                    ],
                    onChanged: _isProcessing
                        ? null
                        : (v) =>
                            setState(() => _selectedRotate = v ?? '90_cw'),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.rotateFlipVideo(
                                path, _selectedRotate,
                                onProgress: onProg),
                            'Rotate',
                          ),
                  child: const Text('Rotate'),
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAudioTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Audio Spectrum Visualizers (20 Designs)',
          AudioSpectrumCard(
            isProcessing: _isAnyBusy,
            activeAudioSourceLabel: _activeSpectrumAudioLabel,
            onAddSpectrum: (preset,
                {customAudioPath, color1Override, color2Override}) async {
              await _addAudioSpectrumToTimeline(
                preset,
                customAudioPath: customAudioPath,
                color1Override: color1Override,
                color2Override: color2Override,
              );
            },
          ),
          accent: const Color(0xFF06B6D4),
        ),
        SfxStudioCard(
          isProcessing: _isAnyBusy,
          onStatusUpdate: (busy, status, prog) {
            setState(() {
              _isProcessing = busy;
              _statusMessage = status;
              _progress = prog;
              _showStatusCard = true;
            });
            _syncSpinner();
          },
          onAudioReady: (audioPath) async => await _addMediaToTimeline(
            audioPath,
            autoPlay: false,
            switchToPropertiesTab: false,
            forceA2: true,
          ),
          onOutputReady: (path) => setState(() {
            _lastOutputPath = path;
            _showStatusCard = true;
          }),
        ),
        const SizedBox(height: 8),
        AiToolsTab(
          hasVideos: hasVideos,
          isProcessing: _isAnyBusy,
          activeVideoPath: _activePreviewClip?.path,
          activeFontPath: _activeFontPath,
          audioToolsOnly: true,
          onStatusUpdate: (busy, status, prog) {
            setState(() {
              _isProcessing = busy;
              _statusMessage = status;
              _progress = prog;
              _showStatusCard = true;
            });
            _syncSpinner();
          },
          onVideoReady: (path) async =>
              await _addMediaToTimeline(path, autoPlay: true),
          onOutputReady: (path) => setState(() {
            _lastOutputPath = path;
            _showStatusCard = true;
          }),
        ),
        const SizedBox(height: 8),
        AudioStudioPanel(
          isProcessing: _isAnyBusy,
          activeVideoPath: _activePreviewClip?.path,
          selectedAudioLayer:
              (_selectedLayer != null && _selectedLayer!.type == 'audio')
                  ? _selectedLayer
                  : null,
          timelineDurationSec: _playableTimelineEndSec,
          currentPlayheadSec: _currentSec,
          isPlaying: _isPlaying,
          onStatusUpdate: (busy, status, prog) {
            setState(() {
              _isProcessing = busy;
              _statusMessage = status;
              _progress = prog;
              _showStatusCard = true;
            });
            _syncSpinner();
          },
          onMediaProcessed: (
            outPath, {
            required bool isAudioOnly,
            required bool replaceTarget,
            bool removeActiveVideoClip = false,
          }) async {
            if (isAudioOnly) {
              if (removeActiveVideoClip) {
                final cur = _activePreviewClip;
                if (cur != null) {
                  _pushHistory();
                  setState(() {
                    _clips.removeWhere((c) => c.id == cur.id);
                    _pruneOrphanedTransitions();
                    if (_selectedClipId == cur.id) {
                      _selectedClipId =
                          _clips.isNotEmpty ? _clips.first.id : null;
                    }
                  });
                  _syncPreviewAfterTimelineEdit();
                }
              }
              final sel = _selectedLayer;
              if (replaceTarget && sel != null && sel.type == 'audio') {
                final dur = await ClipService.probeDurationSec(outPath);
                if (!mounted) return;
                _pushHistory();
                _addFileToMediaPool(outPath);
                setState(() {
                  sel.content = outPath;
                  sel.name = p.basename(outPath);
                  sel.sourceDurationSec = dur;
                  sel.endSec = sel.startSec + dur;
                  _hasUnsavedChanges = true;
                });
                _syncAudioLayerPlayers(_currentSec, forceSeek: true);
              } else {
                await _addMediaToTimeline(
                  outPath,
                  autoPlay: false,
                  switchToPropertiesTab: false,
                  forceA2: true,
                );
              }
            } else {
              final cur = _activePreviewClip;
              if (replaceTarget && cur != null) {
                await _replaceClipInTimeline(cur, outPath, autoPlay: true);
              } else {
                await _addMediaToTimeline(outPath, autoPlay: true);
              }
            }
          },
          onBgmOrMicReady: (
            audioPath, {
            double? placeAtSec,
            bool enableAutoDucking = false,
          }) async {
            if (!File(audioPath).existsSync()) return;
            _addFileToMediaPool(audioPath);
            final dur = await ClipService.probeDurationSec(audioPath);
            if (!mounted) return;
            _pushHistory();
            final startAt = (placeAtSec ?? _currentSec)
                .clamp(0.0, 36000.0)
                .toDouble();
            final newLayer = TimelineLayer(
              id: DateTime.now().microsecondsSinceEpoch.toString(),
              type: 'audio',
              name: p.basename(audioPath),
              content: audioPath,
              startSec: startAt,
              endSec: startAt + dur,
              position: 'a2',
              trackLane: 0,
            )..sourceDurationSec = dur;
            setState(() {
              _layers.add(newLayer);
              _layerStyles.putIfAbsent(newLayer.id, () => LayerStyle());
              _selectedLayerId = newLayer.id;
              _selectedClipId = null;
              _selectedCaptionId = null;
              if (enableAutoDucking) _autoDucking = true;
              _hasUnsavedChanges = true;
              _statusMessage =
                  'Added to A2: ${p.basename(audioPath)}${enableAutoDucking ? " (Auto-Ducking ON)" : ""}';
            });
            _syncAudioLayerPlayers(_currentSec, forceSeek: true);
          },
          onTogglePlaybackForMic: (shouldPlay) {
            if (shouldPlay && !_isPlaying) {
              _togglePlayPause();
            } else if (!shouldPlay && _isPlaying) {
              _togglePlayPause();
            }
          },
          onAddTimelineMarkers: _addOfflineAiMarkers,
          onAutoCutVideoOnBeats: _autoCutV1OnBeats,
          onAutoBeatSyncV1Clips: _autoBeatSyncV1Clips,
          onOutputReady: (path) => setState(() {
            _lastOutputPath = path;
            _showStatusCard = true;
          }),
        ),
        _buildToolCard(
          'Audio Tools',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ElevatedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) =>
                              FFmpegService.removeAudio(path, onProgress: onProg),
                          'Removing Audio',
                        ),
                icon: const Icon(Icons.volume_off_rounded, size: 14),
                label: const Text('Mute / Remove Audio'),
              ),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _selectedAudioFormat,
                    isDense: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    items: const [
                      DropdownMenuItem(value: 'mp3', child: Text('MP3')),
                      DropdownMenuItem(value: 'wav', child: Text('WAV')),
                    ],
                    onChanged: _isProcessing
                        ? null
                        : (v) =>
                            setState(() => _selectedAudioFormat = v ?? 'mp3'),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.extractAudio(path,
                                format: _selectedAudioFormat,
                                onProgress: onProg),
                            'Extracting Audio',
                          ),
                  child: const Text('Extract'),
                ),
              ]),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: _isProcessing
                    ? null
                    : () => _pickSingleFile(FileType.audio, null,
                        (path) => setState(() => _replaceAudioPath = path)),
                icon: const Icon(Icons.music_note_rounded, size: 13.5),
                label: Text(
                  _replaceAudioPath == null
                      ? 'Pick Audio'
                      : p.basename(_replaceAudioPath!),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 4),
              ElevatedButton(
                onPressed:
                    (_isProcessing || !hasVideos || _replaceAudioPath == null)
                        ? null
                        : () => _runTool(
                              (path, onProg) => FFmpegService.replaceAudio(
                                  path, _replaceAudioPath!,
                                  onProgress: onProg),
                              'Replacing Audio',
                            ),
                child: const Text('Replace Audio'),
              ),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<double>(
                    value: _selectedVolume,
                    isDense: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    items: const [
                      DropdownMenuItem(value: 0.5, child: Text('50%')),
                      DropdownMenuItem(value: 1.5, child: Text('150%')),
                      DropdownMenuItem(value: 2.0, child: Text('200%')),
                      DropdownMenuItem(value: 3.0, child: Text('300%')),
                    ],
                    onChanged: _isProcessing
                        ? null
                        : (v) => setState(() => _selectedVolume = v ?? 2.0),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.adjustVolume(
                                path, _selectedVolume,
                                onProgress: onProg),
                            'Volume',
                          ),
                  child: const Text('Volume'),
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildImagesLauncherTab() {
    final th = StudioTheme.current;
    final projImgs = _projectImagePaths;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Photoshop-Style Image Studio',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Full-window Image Editor with Layers, Non-Destructive Layer Masks (Black/White Brush), Pen Tool, Shapes, Gradients, Text, Crop, 1-Click BG Removal, Color/LUTs & Batch Enhancer.',
                style: TextStyle(fontSize: 11, color: Colors.white70, height: 1.35),
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: _openImageEditorStudio,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF06B6D4),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                icon: const Icon(Icons.brush_rounded, size: 16),
                label: const Text(
                  'Open Image Studio (Full Workspace)',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                ),
              ),
              if (projImgs.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  'Project Images (${projImgs.length}) — click to edit:',
                  style: TextStyle(fontSize: 10.5, color: th.textMuted),
                ),
                const SizedBox(height: 6),
                for (final pth in projImgs.take(6))
                  Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    child: InkWell(
                      onTap: () {
                        setState(() => _selectedLayerId = _layers
                            .where((l) => l.content == pth)
                            .firstOrNull
                            ?.id);
                        _openImageEditorStudio();
                      },
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: th.bgInput,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: th.border),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.image_rounded,
                                size: 14, color: Color(0xFF22D3EE)),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                p.basename(pth),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 11, color: Colors.white),
                              ),
                            ),
                            const Icon(Icons.open_in_new_rounded,
                                size: 13, color: Colors.white54),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  void _applyMotionTrackToSelectedLayer(
    List<({double timeSec, double x, double y})> trackPoints,
  ) {
    final layer = _selectedLayer;
    if (layer == null || trackPoints.isEmpty) return;
    _pushHistory();
    final fx = EffectsStore.of(layer.id);
    final st = _layerStyles.putIfAbsent(layer.id, () => LayerStyle());
    final clipOffset = (_selectedClip ?? _activePreviewClip)?.startSec ?? 0.0;
    fx.keyframes.clear();
    fx.easing = 'linear';
    for (final pt in trackPoints) {
      final globalT = double.parse((clipOffset + pt.timeSec).toStringAsFixed(2));
      if (globalT < layer.startSec - 0.1 || globalT > layer.endSec + 0.1) continue;
      fx.keyframes.add(KeyframePoint(
        timeSec: globalT,
        scale: st.scale,
        rotation: st.rotation,
        xPos: pt.x,
        yPos: pt.y,
        opacity: st.opacity,
        blur: fx.blurStrength,
        maskSize: fx.maskSize,
        maskX: fx.maskX,
        maskY: fx.maskY,
        maskRadius: fx.maskRadius,
      ));
    }
    if (fx.keyframes.isNotEmpty) {
      layer.xPos = fx.keyframes.first.xPos;
      layer.yPos = fx.keyframes.first.yPos;
      layer.position = 'custom';
    }
    setState(() {
      _statusMessage =
          'Attached ${fx.keyframes.length} Motion Track keyframes to "${layer.name}"!';
      _showStatusCard = true;
    });
  }

  void _applyDetectedScenes(
    List<double> sceneSecs, {
    required bool splitClips,
  }) {
    final activeClip = _selectedClip ?? _activePreviewClip;
    if (activeClip == null || sceneSecs.isEmpty) return;
    _pushHistory();

    if (!splitClips) {
      setState(() {
        for (int i = 0; i < sceneSecs.length; i++) {
          final tGlobal = activeClip.startSec + sceneSecs[i];
          if (tGlobal >= activeClip.endSec - 0.1) continue;
          _markers.add(TimelineMarker(
            id: 'scn_${DateTime.now().microsecondsSinceEpoch}_$i',
            timeSec: tGlobal,
            label: 'Scene ${i + 2}',
            note: 'Auto-detected scene cut',
            colorHex: '#06B6D4',
          ));
        }
        _markers.sort((a, b) => a.timeSec.compareTo(b.timeSec));
        _statusMessage = 'Added ${sceneSecs.length} Scene Markers on Timeline!';
        _showStatusCard = true;
      });
      return;
    }

    // Non-destructive Auto-Split V1 Clip at every detected scene timestamp!
    final clipIdx = _clips.indexWhere((c) => c.id == activeClip.id);
    if (clipIdx == -1) return;
    final sp = activeClip.speed > 0.05 ? activeClip.speed : 1.0;
    final validLocalCuts = sceneSecs
        .where((s) => s > 0.3 && s < activeClip.durationSec - 0.3)
        .toList()
      ..sort();
    if (validLocalCuts.isEmpty) {
      _setStatus('No scene cuts inside the active clip duration.');
      return;
    }

    final boundaries = <double>[0.0, ...validLocalCuts, activeClip.durationSec];
    final newClips = <VideoClipItem>[];
    final stamp = DateTime.now().microsecondsSinceEpoch;
    for (int i = 0; i < boundaries.length - 1; i++) {
      final segStart = boundaries[i];
      final segDur = boundaries[i + 1] - segStart;
      if (segDur < 0.15) continue;
      newClips.add(VideoClipItem(
        id: i == 0 ? activeClip.id : 'scn_${stamp}_$i',
        path: activeClip.path,
        name: '${p.basenameWithoutExtension(activeClip.name)}_S${i + 1}',
        startSec: activeClip.startSec + segStart,
        trimStartSec: activeClip.trimStartSec + (segStart * sp),
        durationSec: segDur,
        sourceDurationSec: activeClip.sourceDurationSec,
        hasAudio: activeClip.hasAudio,
        isAudioLinked: activeClip.isAudioLinked,
        isAudioMuted: activeClip.isAudioMuted,
        scale: activeClip.scale,
        rotation: activeClip.rotation,
        xPos: activeClip.xPos,
        yPos: activeClip.yPos,
        opacity: activeClip.opacity,
        volume: activeClip.volume,
        speed: activeClip.speed,
        fadeInSec: i == 0 ? activeClip.fadeInSec : 0.0,
        fadeOutSec: i == boundaries.length - 2 ? activeClip.fadeOutSec : 0.0,
      ));
    }

    setState(() {
      _clips.removeAt(clipIdx);
      _clips.insertAll(clipIdx, newClips);
      _statusMessage =
          'Auto-Split "${activeClip.name}" into ${newClips.length} Scene Clips! (Ctrl+Z Undo)';
      _showStatusCard = true;
    });
  }

  Future<void> _generateProxiesForTimeline({required int proxyHeight}) async {
    if (_isAnyBusy || _clips.isEmpty) return;
    final videoClips = _clips.where((c) => !_isImageClip(c)).toList();
    if (videoClips.isEmpty) {
      _setStatus('No video clips on V1 to generate proxies for.');
      return;
    }
    setState(() {
      _isProcessing = true;
      _progress = 0.05;
      _statusMessage = 'Generating fast ${proxyHeight}p proxies for ${videoClips.length} clip(s)...';
      _showStatusCard = true;
    });
    _syncSpinner();

    try {
      for (int i = 0; i < videoClips.length; i++) {
        final c = videoClips[i];
        final origPath = _proxyOriginalByClipId[c.id] ?? c.path;
        if (!File(origPath).existsSync()) continue;
        _proxyOriginalByClipId[c.id] = origPath;
        final prxPath = await ProStudioService.generateProxyVideo(
          origPath,
          proxyHeight: proxyHeight,
          onStatus: (m) {
            if (mounted) {
              setState(() => _statusMessage = '[${i + 1}/${videoClips.length}] $m');
            }
          },
          onProgress: (v) {
            if (mounted) {
              final total = ((i + v) / videoClips.length).clamp(0.05, 0.99).toDouble();
              setState(() => _progress = total);
            }
          },
        );
        _proxyPathByClipId[c.id] = prxPath;
      }
      if (!mounted) return;
      setState(() => _isProcessing = false);
      _syncSpinner();
      await _toggleProxyMode(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _statusMessage = ProStudioService.isCancelRequested
              ? 'Proxy build cancelled.'
              : 'Proxy Error: $e';
        });
        _syncSpinner();
      }
    }
  }

  Future<void> _toggleProxyMode(bool enabled) async {
    if (_clips.isEmpty) return;
    int swapped = 0;
    for (final c in _clips) {
      final target = enabled
          ? _proxyPathByClipId[c.id]
          : _proxyOriginalByClipId[c.id];
      if (target != null && File(target).existsSync()) {
        c.path = target;
        swapped++;
      }
    }
    setState(() {
      _proxyModeEnabled = enabled && swapped > 0;
      _statusMessage = _proxyModeEnabled
          ? 'Proxy Mode ON ($swapped clips lag-free • Export always uses ORIGINAL 4K!)'
          : 'Proxy Mode OFF (Viewing original full-resolution clips)';
      _showStatusCard = true;
    });
    final cur = _activePreviewClip;
    if (cur != null && File(cur.path).existsSync()) {
      await _loadPreview(cur.path, autoPlay: false, clipId: cur.id);
    }
  }

  void _clearProxyCache() {
    if (_proxyModeEnabled) {
      _toggleProxyMode(false);
    }
    final count = ProStudioService.clearProxyCache();
    setState(() {
      _proxyPathByClipId.clear();
      _proxyOriginalByClipId.clear();
      _proxyModeEnabled = false;
      _statusMessage = 'Cleared $count cached proxy file(s).';
      _showStatusCard = true;
    });
  }

  Future<void> _runBatchMultiRatioExport({
    required List<String> ratios,
    required int targetHeight,
  }) async {
    if (_isProcessing || _clips.isEmpty || ratios.isEmpty) return;
    final origRatio = _aspectRatioMode;
    final origFit = _aspectFitMode;
    final exported = <String>[];
    for (int i = 0; i < ratios.length; i++) {
      final r = ratios[i];
      final fitMode = r == '9:16' ? 'blur' : 'fit';
      final out = await _executeSingleExportJob(
        targetHeight: targetHeight,
        chosenRatio: r,
        chosenFit: fitMode,
        exportInOutOnly: false,
        queuePrefix: '[${i + 1}/${ratios.length} $r] ',
      );
      if (out != null) exported.add(p.basename(out));
      if (FFmpegService.isCancelRequested || !mounted) break;
    }
    if (mounted) {
      setState(() {
        _aspectRatioMode = origRatio;
        _aspectFitMode = origFit;
        _statusMessage = exported.isEmpty
            ? 'Multi-Ratio Batch Export cancelled.'
            : 'Batch Exported ${exported.length} formats: ${exported.join(" • ")}';
        _showStatusCard = true;
      });
    }
  }

  Future<void> _addAutoDocumentaryToTimeline(
    AutoDocumentaryResult result,
  ) async {
    if (!mounted || result.scenes.isEmpty) {
      throw StateError('The Auto Documentary result contains no scenes.');
    }

    final clips = <VideoClipItem>[];
    for (final scene in result.scenes) {
      final path = scene.media.path;
      if (!File(path).existsSync()) {
        throw FileSystemException('Auto Documentary media is missing', path);
      }
      final duration =
          (scene.endSec - scene.startSec).clamp(0.1, 99999.0).toDouble();
      clips.add(VideoClipItem(
        id: 'autodoc_${result.workspace.jobId}_${scene.sceneNumber}',
        path: path,
        name: 'Scene ${scene.sceneNumber} • ${scene.media.provider}',
        startSec: scene.startSec,
        durationSec: duration,
        sourceDurationSec: duration,
        hasAudio: false,
        isAudioLinked: false,
        isAudioMuted: true,
      ));
    }
    if (clips.isEmpty) {
      throw StateError('No usable Auto Documentary scenes were produced.');
    }
    if (!File(result.voiceoverPath).existsSync()) {
      throw FileSystemException(
        'Auto Documentary voiceover is missing',
        result.voiceoverPath,
      );
    }

    _pushHistory();
    _isPlaying = false;
    _pauseAllAudioLayerPlayers();
    _disposeAllAudioLayerPlayers();
    _disposeAllV2VideoPlayers();
    await _player.pause();
    await _player.stop();

    final voiceoverDuration =
        await ClipService.probeDurationSec(result.voiceoverPath);
    final voiceoverLayer = TimelineLayer(
      id: 'autodoc_vo_${result.workspace.jobId}',
      type: 'audio',
      name: 'Auto Documentary Voiceover',
      content: result.voiceoverPath,
      startSec: 0,
      endSec: math.max(voiceoverDuration, result.durationSec).toDouble(),
      position: 'a1',
      trackLane: 0,
    )..sourceDurationSec = voiceoverDuration;

    setState(() {
      _clips
        ..clear()
        ..addAll(clips);
      _layers
        ..clear()
        ..add(voiceoverLayer);
      _layerStyles
        ..clear()
        ..[voiceoverLayer.id] = LayerStyle();
      _captions
        ..clear()
        ..addAll(result.captions.map((caption) => caption.copy()));
      _rawCaptions
        ..clear()
        ..addAll(result.captions.map((caption) => caption.copy()));
      _autoDocWorkspacePaths
        ..clear()
        ..add(result.workspace.root.path);
      _selectedClipId = clips.first.id;
      _playingClipId = clips.first.id;
      _selectedClipTarget = 'video';
      _selectedLayerId = null;
      _selectedCaptionId = null;
      _currentPos = Duration.zero;
      _selectedTab = 0;
      _isProcessing = false;
      _captionListRev++;
      _statusMessage =
          'Auto Documentary timeline populated with ${clips.length} scenes.';
      _showStatusCard = true;
    });

    for (final clip in clips) {
      _addFileToMediaPool(clip.path, silent: true);
    }
    _addFileToMediaPool(result.voiceoverPath, silent: true);
    await _applyViralCaptionPreset(
      const [
        'hormozi',
        'capcut_neon',
        'urdu_nastaleeq',
        'cinematic_dual',
        'mrbeast_pop',
        'podcast_pill',
        'glitch_tech',
        'minimal_clean',
      ][math.Random().nextInt(8)],
    );
    if (!mounted) return;
    await _loadPreview(clips.first.path, autoPlay: false, clipId: clips.first.id);
  }

  Future<bool> _replaceAutoDocTimelineWithExport(String outputPath) async {
    final duration = await ClipService.probeDurationSec(outputPath);
    if (!mounted || duration <= 0) return false;

    _isPlaying = false;
    _pauseAllAudioLayerPlayers();
    _disposeAllAudioLayerPlayers();
    _disposeAllV2VideoPlayers();
    await _player.pause();
    await _player.stop();
    final clip = VideoClipItem(
      id: 'autodoc_export_${DateTime.now().microsecondsSinceEpoch}',
      path: outputPath,
      name: p.basename(outputPath),
      durationSec: duration,
      sourceDurationSec: duration,
      hasAudio: true,
      isAudioLinked: true,
    );
    setState(() {
      _clips
        ..clear()
        ..add(clip);
      _layers.clear();
      _layerStyles.clear();
      _captions.clear();
      _rawCaptions.clear();
      _mediaPool.removeWhere(
        (item) => _autoDocWorkspacePaths.any(
          (root) => p.isWithin(root, item.path),
        ),
      );
      _captionListRev++;
      _selectedClipId = clip.id;
      _playingClipId = clip.id;
      _selectedClipTarget = 'video';
      _selectedLayerId = null;
      _selectedCaptionId = null;
      _currentPos = Duration.zero;
    });
    await _loadPreview(outputPath, autoPlay: false, clipId: clip.id);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    return true;
  }

  Future<void> _cleanupAutoDocAfterExport(String outputPath) async {
    if (_autoDocWorkspacePaths.isEmpty) return;
    if (!PostExportCleanupService.isValidExport(outputPath)) {
      _setStatus(
        'Export is complete, but AutoDoc assets were kept because the MP4 is missing or smaller than 500 KB.',
      );
      return;
    }
    if (!await _replaceAutoDocTimelineWithExport(outputPath)) {
      _setStatus(
        'AutoDoc assets were kept because the exported MP4 could not be loaded into the timeline.',
      );
      return;
    }
    final paths = _autoDocWorkspacePaths.toList();
    var allDeleted = true;
    for (int i = 0; i < paths.length; i++) {
      final deleted = await PostExportCleanupService.cleanupJobDirectory(
        paths[i],
        outputPath: outputPath,
        ffmpegExitCode: 0,
        beforeDelete: i == 0
            ? () async {
                await _player.pause();
                await _player.stop();
                _disposeAllAudioLayerPlayers();
                _disposeAllV2VideoPlayers();
              }
            : null,
      );
      allDeleted = allDeleted && deleted;
    }
    _autoDocWorkspacePaths.clear();
    _setStatus(
      allDeleted
          ? 'AutoDoc temporary assets cleaned after successful export.'
          : 'Export succeeded; locked AutoDoc assets will be retried on next startup.',
    );
  }

  Widget _buildProTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ProStudioPanel(
          isProcessing: _isAnyBusy,
          hasVideos: hasVideos,
          activeVideoPath: _activePreviewClip?.path,
          activeVideoName: _activePreviewClip?.name ?? _activeSequenceName,
          currentSec: _currentSec,
          aspectRatioMode: _aspectRatioMode,
          clips: _clips,
          markers: _markers,
          captions: _captions,
          selectedLayer: _selectedLayer,
          proxyModeEnabled: _proxyModeEnabled,
          proxiedClipsCount: _proxyPathByClipId.length,
          onStatusUpdate: (busy, status, prog) {
            setState(() {
              _isProcessing = busy;
              _statusMessage = status;
              _progress = prog;
              _showStatusCard = true;
            });
            _syncSpinner();
          },
          onVideoOutputReady: (outPath, {required replaceActiveClip}) async {
            final cur = _selectedClip ?? _activePreviewClip;
            if (replaceActiveClip && cur != null) {
              await _replaceClipInTimeline(cur, outPath, autoPlay: true);
            } else {
              await _addMediaToTimeline(outPath, autoPlay: true);
            }
          },
          onThumbnailSaved: (imgPath) {
            _addFileToMediaPool(imgPath);
            setState(() {
              _lastOutputPath = imgPath;
              _statusMessage =
                  'HD Thumbnail Saved: ${p.basename(imgPath)} (Added to Media Pool!)';
              _showStatusCard = true;
            });
          },
          onApplyMotionTrackToSelectedLayer: _applyMotionTrackToSelectedLayer,
          onApplyDetectedScenes: _applyDetectedScenes,
          onGenerateProxies: _generateProxiesForTimeline,
          onToggleProxyMode: _toggleProxyMode,
          onClearProxyCache: _clearProxyCache,
          onBatchMultiRatioExport: _runBatchMultiRatioExport,
          onAutoDynamicEdit: _runAutoDynamicEdit,
        ),
        const SizedBox(height: 6),
        _buildToolCard(
          'Export Presets & Compress',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: _selectedExportPreset,
                isDense: true,
                style: const TextStyle(fontSize: 11.5, color: Colors.white),
                items: const [
                  DropdownMenuItem(
                      value: 'youtube_1080p', child: Text('YouTube 1080p')),
                  DropdownMenuItem(
                      value: 'reels_9_16', child: Text('Reels / Shorts 9:16')),
                  DropdownMenuItem(
                      value: 'balanced_1080p', child: Text('Balanced 1080p')),
                  DropdownMenuItem(
                      value: 'small_size', child: Text('Small 720p')),
                ],
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(
                        () => _selectedExportPreset = v ?? 'youtube_1080p'),
              ),
              const SizedBox(height: 6),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.exportWithPreset(
                              path,
                              preset: _selectedExportPreset,
                              onProgress: onProg),
                          'Export Preset',
                        ),
                child: const Text('Export Preset'),
              ),
              const SizedBox(height: 6),
              Text('CRF: $_compressCrf',
                  style: const TextStyle(fontSize: 11.0)),
              Slider(
                value: _compressCrf.toDouble(),
                min: 18,
                max: 35,
                divisions: 17,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _compressCrf = v.round()),
              ),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.compressVideo(path,
                              crf: _compressCrf, onProgress: onProg),
                          'Compressing',
                        ),
                child: const Text('Compress'),
              ),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _targetFormat,
                    isDense: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    items: const [
                      DropdownMenuItem(value: 'mp4', child: Text('MP4')),
                      DropdownMenuItem(value: 'mkv', child: Text('MKV')),
                      DropdownMenuItem(value: 'mov', child: Text('MOV')),
                      DropdownMenuItem(value: 'avi', child: Text('AVI')),
                      DropdownMenuItem(value: 'webm', child: Text('WEBM')),
                    ],
                    onChanged: _isProcessing
                        ? null
                        : (v) => setState(() => _targetFormat = v ?? 'mp4'),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.convertFormat(
                                path, _targetFormat,
                                onProgress: onProg),
                            'Converting',
                          ),
                  child: const Text('Convert'),
                ),
              ]),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) =>
                              FFmpegService.videoToGif(path, onProgress: onProg),
                          'GIF',
                        ),
                icon: const Icon(Icons.gif_box_rounded, size: 14),
                label: const Text('To GIF'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _buildToolCard(
          'Watermark & Frame',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                  child: ChoiceChip(
                    label: const Center(
                        child: Text('Logo', style: TextStyle(fontSize: 11.5))),
                    selected: !_isTextWatermark,
                    selectedColor: const Color(0xFF06B6D4),
                    onSelected: (_) =>
                        setState(() => _isTextWatermark = false),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: ChoiceChip(
                    label: const Center(
                        child: Text('Text', style: TextStyle(fontSize: 11.5))),
                    selected: _isTextWatermark,
                    selectedColor: const Color(0xFFA855F7),
                    onSelected: (_) => setState(() => _isTextWatermark = true),
                  ),
                ),
              ]),
              const SizedBox(height: 6),
              if (!_isTextWatermark) ...[
                OutlinedButton.icon(
                  onPressed: _isProcessing
                      ? null
                      : () => _pickSingleFile(FileType.image, null,
                          (path) => setState(() => _watermarkPath = path)),
                  icon: const Icon(Icons.image_rounded, size: 13.5),
                  label: Text(
                    _watermarkPath == null
                        ? 'Select Logo'
                        : p.basename(_watermarkPath!),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Slider(
                  value: _logoWidth,
                  min: 40,
                  max: 500,
                  activeColor: const Color(0xFFA855F7),
                  onChanged: _isProcessing
                      ? null
                      : (v) => setState(() => _logoWidth = v),
                ),
              ] else ...[
                TextField(
                    controller: _wmTextController,
                    style: const TextStyle(fontSize: 11.5),
                    decoration:
                        const InputDecoration(labelText: 'Watermark Text')),
                const SizedBox(height: 6),
                StudioColorSwatchButton(
                  label: 'Color',
                  color: ColorUtils.parseColor(_wmTextColor),
                  enabled: !_isProcessing,
                  onColorPicked: (c) =>
                      setState(() => _wmTextColor = ColorUtils.toHex(c)),
                ),
              ],
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _watermarkPosition,
                    isDense: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    items: const [
                      DropdownMenuItem(
                          value: 'top_left', child: Text('Top Left')),
                      DropdownMenuItem(
                          value: 'top_right', child: Text('Top Right')),
                      DropdownMenuItem(
                          value: 'bottom_left', child: Text('Bottom Left')),
                      DropdownMenuItem(
                          value: 'bottom_right', child: Text('Bottom Right')),
                      DropdownMenuItem(value: 'center', child: Text('Center')),
                    ],
                    onChanged: _isProcessing
                        ? null
                        : (v) => setState(
                            () => _watermarkPosition = v ?? 'bottom_right'),
                  ),
                ),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing ||
                          !hasVideos ||
                          (!_isTextWatermark && _watermarkPath == null))
                      ? null
                      : () => _isTextWatermark
                          ? _runTool(
                              (path, onProg) => FFmpegService.addTextWatermark(
                                path,
                                _wmTextController.text,
                                fontPath: _activeFontPath,
                                fontSize: _wmTextSize.round(),
                                fontColor: _wmTextColor,
                                opacity: _wmOpacity,
                                position: _watermarkPosition,
                                onProgress: onProg,
                              ),
                              'Text Watermark',
                            )
                          : _runTool(
                              (path, onProg) => FFmpegService.addWatermark(
                                path,
                                _watermarkPath!,
                                position: _watermarkPosition,
                                logoWidth: _logoWidth.round(),
                                onProgress: onProg,
                              ),
                              'Logo',
                            ),
                  child: const Text('Apply'),
                ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _frameTimeController,
                        style: const TextStyle(fontSize: 11.5),
                        decoration:
                            const InputDecoration(labelText: 'Frame Time'))),
                const SizedBox(width: 6),
                ElevatedButton(
                  onPressed: (_isProcessing || !hasVideos)
                      ? null
                      : () => _runTool(
                            (path, onProg) => FFmpegService.extractFrame(
                                path, _frameTimeController.text,
                                onProgress: onProg),
                            'Frame',
                          ),
                  child: const Text('JPG'),
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }
}

class _StudioCropClipper extends CustomClipper<Rect> {
  final double left;
  final double right;
  final double top;
  final double bottom;

  const _StudioCropClipper({
    this.left = 0.0,
    this.right = 0.0,
    this.top = 0.0,
    this.bottom = 0.0,
  });

  @override
  Rect getClip(Size size) {
    final l = (size.width * left).clamp(0.0, size.width);
    final r = (size.width * (1.0 - right)).clamp(l + 1.0, size.width);
    final t = (size.height * top).clamp(0.0, size.height);
    final b = (size.height * (1.0 - bottom)).clamp(t + 1.0, size.height);
    return Rect.fromLTRB(l, t, r, b);
  }

  @override
  bool shouldReclip(covariant _StudioCropClipper oldClipper) {
    return oldClipper.left != left ||
        oldClipper.right != right ||
        oldClipper.top != top ||
        oldClipper.bottom != bottom;
  }
}

class _StudioMaskClipper extends CustomClipper<Path> {
  final String maskType;
  final double maskSize;
  final double maskX;
  final double maskY;
  final double maskRadius;
  final bool invert;

  _StudioMaskClipper({
    required this.maskType,
    required this.maskSize,
    this.maskX = 0.5,
    this.maskY = 0.5,
    this.maskRadius = 0.20,
    required this.invert,
  });

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final s = maskSize.clamp(0.1, 1.0);
    final cx = w * maskX.clamp(0.0, 1.0);
    final cy = h * maskY.clamp(0.0, 1.0);
    final shape = Path();

    switch (maskType) {
      case 'circle':
        final rw = w * s;
        final rh = h * s;
        shape.addOval(Rect.fromCenter(
          center: Offset(cx, cy),
          width: rw,
          height: rh,
        ));
        break;
      case 'rounded_rect':
        final rw = w * s;
        final rh = h * s;
        final radiusPx = math.min(rw, rh) * maskRadius.clamp(0.0, 0.50);
        shape.addRRect(RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(cx, cy),
            width: rw,
            height: rh,
          ),
          Radius.circular(radiusPx),
        ));
        break;
      case 'split_h':
        shape.addRect(Rect.fromLTWH(0, 0, w, h * s));
        break;
      case 'split_v':
        shape.addRect(Rect.fromLTWH(0, 0, w * s, h));
        break;
      default: // rectangle
        final rw = w * s;
        final rh = h * s;
        shape.addRect(Rect.fromCenter(
          center: Offset(cx, cy),
          width: rw,
          height: rh,
        ));
        break;
    }

    if (!invert) return shape;
    final full = Path()..addRect(Rect.fromLTWH(0, 0, w, h));
    return Path.combine(PathOperation.difference, full, shape);
  }

  @override
  bool shouldReclip(covariant _StudioMaskClipper oldClipper) {
    return oldClipper.maskType != maskType ||
        oldClipper.maskSize != maskSize ||
        oldClipper.maskX != maskX ||
        oldClipper.maskY != maskY ||
        oldClipper.maskRadius != maskRadius ||
        oldClipper.invert != invert;
  }
}

/// GPU Offscreen SaveLayer container for Photoshop-style Live Clipping Masks (`BlendMode.dstIn` / `dstOut`)
class _SaveLayerBox extends SingleChildRenderObjectWidget {
  const _SaveLayerBox({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSaveLayerBox();
}

class _RenderSaveLayerBox extends RenderProxyBox {
  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    context.canvas.saveLayer(offset & size, Paint());
    super.paint(context, offset);
    context.canvas.restore();
  }
}

/// Applies an arbitrary Porter-Duff BlendMode (`dstIn` / `dstOut`) to a child mask stencil
class _BlendModeBox extends SingleChildRenderObjectWidget {
  final BlendMode blendMode;

  const _BlendModeBox({required this.blendMode, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBlendModeBox(blendMode);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderBlendModeBox renderObject,
  ) {
    renderObject.blendMode = blendMode;
  }
}

class _RenderBlendModeBox extends RenderProxyBox {
  BlendMode _blendMode;

  _RenderBlendModeBox(this._blendMode);

  set blendMode(BlendMode value) {
    if (_blendMode == value) return;
    _blendMode = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    context.canvas.saveLayer(offset & size, Paint()..blendMode = _blendMode);
    super.paint(context, offset);
    context.canvas.restore();
  }
}

class _AudioLayerPlayerEntry {
  final Player player;
  String path;
  bool isReady;
  bool isOpening;
  bool wantsPlay;
  double lastTargetSec;
  double lastVolume;

  _AudioLayerPlayerEntry({
    required this.player,
    required this.path,
    this.isReady = false,
    this.isOpening = false,
    this.wantsPlay = false,
    this.lastTargetSec = 0.0,
    this.lastVolume = 100.0,
  });
}

class _FilmGrainPainter extends CustomPainter {
  final double intensity;
  final int seed;

  const _FilmGrainPainter({
    required this.intensity,
    required this.seed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (intensity <= 0.02 || size.width <= 1 || size.height <= 1) return;
    final rng = math.Random(seed * 7919 + 13);
    final count = (intensity.clamp(0.0, 1.0) * 900).round().clamp(40, 900);
    final lightPts = <Offset>[];
    final darkPts = <Offset>[];
    for (int i = 0; i < count; i++) {
      final pt = Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height);
      if (i.isEven) {
        lightPts.add(pt);
      } else {
        darkPts.add(pt);
      }
    }
    final alpha = (intensity.clamp(0.0, 1.0) * 95).round().clamp(12, 110);
    canvas.drawPoints(
      ui.PointMode.points,
      lightPts,
      Paint()
        ..color = Colors.white.withAlpha(alpha)
        ..strokeWidth = 1.3,
    );
    canvas.drawPoints(
      ui.PointMode.points,
      darkPts,
      Paint()
        ..color = Colors.black.withAlpha(alpha)
        ..strokeWidth = 1.3,
    );
  }

  @override
  bool shouldRepaint(covariant _FilmGrainPainter oldDelegate) {
    return oldDelegate.intensity != intensity || oldDelegate.seed != seed;
  }
}

/// Real-Time Live Preview Painter for Video Effects Studio (Scanlines, VHS/Cyber Glitch Bars,
/// Warm Film Light Leaks, Anamorphic Sci-Fi Flare & Comic Sketch Texture)
class _VideoEffectOverlayPainter extends CustomPainter {
  final VideoEffectPreset effect;
  final double intensity;
  final int seed;

  const _VideoEffectOverlayPainter({
    required this.effect,
    required this.intensity,
    required this.seed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final k = intensity.clamp(0.0, 1.0);
    if (k <= 0.01 || size.width <= 1 || size.height <= 1) return;
    final rect = Offset.zero & size;

    // 1. Warm Film Light Leak (Feathered Edge Burn)
    if (effect.lightLeak > 0.02) {
      final op = (effect.lightLeak * k * 0.52).clamp(0.0, 0.60);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.92, -0.25),
            radius: 1.05,
            colors: [
              effect.lightLeakColor.withOpacity(op),
              effect.lightLeakColor.withOpacity(op * 0.42),
              Colors.transparent,
            ],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(rect),
      );
    }

    // 2. Anamorphic Sci-Fi Cyan Lens Flare
    if (effect.anamorphicFlare > 0.02) {
      final op = (effect.anamorphicFlare * k * 0.55).clamp(0.0, 0.65);
      final cy = size.height * 0.48;
      final bandRect = Rect.fromCenter(
        center: Offset(size.width * 0.5, cy),
        width: size.width,
        height: size.height * 0.14,
      );
      canvas.drawRect(
        bandRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              const Color(0xFF22D3EE).withOpacity(op * 0.55),
              Colors.white.withOpacity(op * 0.72),
              const Color(0xFF22D3EE).withOpacity(op * 0.55),
              Colors.transparent,
            ],
          ).createShader(bandRect),
      );
    }

    // 3. CRT / VHS / CCTV / NVG Scanlines
    if (effect.scanlines > 0.02) {
      final alpha = (effect.scanlines * k * 105).round().clamp(10, 125);
      final linePaint = Paint()
        ..color = Colors.black.withAlpha(alpha)
        ..strokeWidth = 1.2;
      for (double y = 0; y < size.height; y += 3.5) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
      }
    }

    // 4. VHS / Cyber Glitch Horizontal Distortion Bars
    if (effect.glitchBars > 0.02) {
      final rng = math.Random(seed * 3571 + 41);
      final bars = (effect.glitchBars * k * 7).round().clamp(1, 9);
      for (int i = 0; i < bars; i++) {
        final y = rng.nextDouble() * size.height;
        final h = (2.0 + rng.nextDouble() * 8.0).clamp(1.5, 12.0);
        final col = i.isEven
            ? const Color(0xFF06B6D4)
            : (i % 3 == 0 ? const Color(0xFFEC4899) : Colors.white);
        canvas.drawRect(
          Rect.fromLTWH(0, y, size.width, h),
          Paint()..color = col.withOpacity((0.18 * effect.glitchBars * k).clamp(0.03, 0.28)),
        );
      }
    }

    // 5. Comic Ink Sketch Frame Contrast Border Accent
    if (effect.sketchEdges) {
      canvas.drawRect(
        rect.deflate(2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (3.0 * k).clamp(1.0, 4.0)
          ..color = Colors.black.withOpacity((0.55 * k).clamp(0.1, 0.65)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VideoEffectOverlayPainter oldDelegate) =>
      oldDelegate.effect.id != effect.id ||
      oldDelegate.intensity != intensity ||
      oldDelegate.seed != seed;
}


/// Real-Time Live Transition Geometric Path Clipper (Wipes, Diagonals, Circles, Barn Doors, Slices & Radial)
class _TransitionClipper extends CustomClipper<Path> {
  final String trId;
  final double progress;

  _TransitionClipper({required this.trId, required this.progress});

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final p = progress.clamp(0.0, 1.0);
    final path = Path();

    switch (trId) {
      case 'wipeleft':
      case 'hlslice':
      case 'hlwind':
        path.addRect(Rect.fromLTWH(w * (1.0 - p), 0, w * p, h));
        break;
      case 'wiperight':
      case 'hrslice':
      case 'hrwind':
        path.addRect(Rect.fromLTWH(0, 0, w * p, h));
        break;
      case 'wipeup':
        path.addRect(Rect.fromLTWH(0, h * (1.0 - p), w, h * p));
        break;
      case 'wipedown':
        path.addRect(Rect.fromLTWH(0, 0, w, h * p));
        break;
      case 'wipetl':
      case 'diagtl':
        path.moveTo(0, 0);
        path.lineTo(w * 2.0 * p, 0);
        path.lineTo(0, h * 2.0 * p);
        path.close();
        break;
      case 'wipetr':
      case 'diagtr':
        path.moveTo(w, 0);
        path.lineTo(w - (w * 2.0 * p), 0);
        path.lineTo(w, h * 2.0 * p);
        path.close();
        break;
      case 'wipebl':
      case 'diagbl':
        path.moveTo(0, h);
        path.lineTo(w * 2.0 * p, h);
        path.lineTo(0, h - (h * 2.0 * p));
        path.close();
        break;
      case 'wipebr':
      case 'diagbr':
        path.moveTo(w, h);
        path.lineTo(w - (w * 2.0 * p), h);
        path.lineTo(w, h - (h * 2.0 * p));
        path.close();
        break;
      case 'horzopen':
        final halfH = (h * p) / 2.0;
        path.addRect(Rect.fromLTWH(0, (h / 2.0) - halfH, w, halfH * 2.0));
        break;
      case 'horzclose':
        final stripH = (h * p) / 2.0;
        path.addRect(Rect.fromLTWH(0, 0, w, stripH));
        path.addRect(Rect.fromLTWH(0, h - stripH, w, stripH));
        break;
      case 'vertopen':
        final halfW = (w * p) / 2.0;
        path.addRect(Rect.fromLTWH((w / 2.0) - halfW, 0, halfW * 2.0, h));
        break;
      case 'vertclose':
        final stripW = (w * p) / 2.0;
        path.addRect(Rect.fromLTWH(0, 0, stripW, h));
        path.addRect(Rect.fromLTWH(w - stripW, 0, stripW, h));
        break;
      case 'rectcrop':
        final rw = w * p;
        final rh = h * p;
        path.addRect(
          Rect.fromCenter(center: Offset(w / 2.0, h / 2.0), width: rw, height: rh),
        );
        break;
      case 'circleopen':
      case 'circlecrop':
        final maxR = math.sqrt((w * w) + (h * h)) * 0.55;
        path.addOval(
          Rect.fromCircle(center: Offset(w / 2.0, h / 2.0), radius: maxR * p),
        );
        break;
      case 'circleclose':
        final maxR = math.sqrt((w * w) + (h * h)) * 0.55;
        final outer = Path()..addRect(Rect.fromLTWH(0, 0, w, h));
        final inner = Path()
          ..addOval(
            Rect.fromCircle(
              center: Offset(w / 2.0, h / 2.0),
              radius: (maxR * (1.0 - p)).clamp(0.0, maxR),
            ),
          );
        return Path.combine(PathOperation.difference, outer, inner);
      case 'radial':
        final maxR = math.sqrt((w * w) + (h * h));
        final sweep = (p * math.pi * 2.0).clamp(0.001, math.pi * 2.0 - 0.001);
        if (p >= 0.995) {
          path.addRect(Rect.fromLTWH(0, 0, w, h));
        } else {
          path.moveTo(w / 2.0, h / 2.0);
          path.arcTo(
            Rect.fromCircle(center: Offset(w / 2.0, h / 2.0), radius: maxR),
            -math.pi / 2.0,
            sweep,
            false,
          );
          path.close();
        }
        break;
      default:
        path.addRect(Rect.fromLTWH(0, 0, w * p, h));
    }
    return path;
  }

  @override
  bool shouldReclip(covariant _TransitionClipper oldDelegate) =>
      oldDelegate.trId != trId || oldDelegate.progress != progress;
}


/// Phase 2 Feature 6: Non-destructive Safe-Zone & Composition Grid Overlay for Preview Player
class _SafeZoneGuidePainter extends CustomPainter {
  final String mode; // 'reels', 'youtube', 'thirds'

  _SafeZoneGuidePainter({required this.mode});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    if (mode == 'thirds') {
      final gridPaint = Paint()
        ..color = Colors.white.withAlpha(110)
        ..strokeWidth = 1.0;
      canvas.drawLine(Offset(w / 3, 0), Offset(w / 3, h), gridPaint);
      canvas.drawLine(Offset(w * 2 / 3, 0), Offset(w * 2 / 3, h), gridPaint);
      canvas.drawLine(Offset(0, h / 3), Offset(w, h / 3), gridPaint);
      canvas.drawLine(Offset(0, h * 2 / 3), Offset(w, h * 2 / 3), gridPaint);
      return;
    }

    if (mode == 'youtube') {
      final actionPaint = Paint()
        ..color = const Color(0xFF22D3EE).withAlpha(150)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0;
      final titlePaint = Paint()
        ..color = const Color(0xFFFACC15).withAlpha(170)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0;
      canvas.drawRect(
        Rect.fromLTRB(w * 0.035, h * 0.035, w * 0.965, h * 0.965),
        actionPaint,
      );
      canvas.drawRect(
        Rect.fromLTRB(w * 0.075, h * 0.075, w * 0.925, h * 0.925),
        titlePaint,
      );
      // Bottom YouTube player progress bar danger strip
      canvas.drawRect(
        Rect.fromLTRB(0, h * 0.88, w, h),
        Paint()..color = const Color(0xFFEF4444).withAlpha(42),
      );
      return;
    }

    if (mode == 'reels') {
      final dangerFill = Paint()..color = const Color(0xFFEF4444).withAlpha(48);
      final safeBorder = Paint()
        ..color = const Color(0xFF22D3EE).withAlpha(195)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;

      // Top status / Following-ForYou bar (top 12%)
      canvas.drawRect(Rect.fromLTRB(0, 0, w, h * 0.12), dangerFill);
      // Bottom username, caption & audio ticker (bottom 22%)
      canvas.drawRect(Rect.fromLTRB(0, h * 0.78, w, h), dangerFill);
      // Right-side Like / Comment / Share / Remix buttons column (right 17%, middle-bottom)
      canvas.drawRect(Rect.fromLTRB(w * 0.83, h * 0.44, w, h * 0.78), dangerFill);

      // Safe content box outline
      canvas.drawRect(
        Rect.fromLTRB(w * 0.04, h * 0.12, w * 0.83, h * 0.78),
        safeBorder,
      );

      final tp = TextPainter(
        text: const TextSpan(
          text: 'SAFE ZONE (REELS / SHORTS)',
          style: TextStyle(
            fontSize: 11.0,
            fontWeight: FontWeight.bold,
            color: Color(0xFF67E8F9),
            backgroundColor: Color(0xAA000000),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(w * 0.05, h * 0.13));
    }
  }

  @override
  bool shouldRepaint(covariant _SafeZoneGuidePainter oldDelegate) =>
      oldDelegate.mode != mode;
}
