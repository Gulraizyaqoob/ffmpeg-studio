import 'dart:io';
import 'dart:math' as math;

import '../data/motion_text_presets.dart';
import '../models/editor_models.dart';
import '../models/motion_text_template.dart';
import '../models/style_blueprint.dart';

/// One cut segment that will be placed consecutively on V1 at [timelineStartSec].
class StyledSegment {
  final String sourcePath;
  final double trimStartSec;
  final double durationSec;
  final double timelineStartSec;
  final double sourceDurationSec;

  const StyledSegment({
    required this.sourcePath,
    required this.trimStartSec,
    required this.durationSec,
    required this.timelineStartSec,
    required this.sourceDurationSec,
  });

  double get timelineEndSec => timelineStartSec + durationSec;
}

/// Non-transparent, safe-defaults motion template overlay derived from a
/// blueprint's `suggestedHyperFramesTemplateId`.
class StyledOverlaySpec {
  final MotionTextTemplate template;
  final double startSec;
  final double durationSec;
  final double fontScale;
  final int fontSizePx;
  final double xPos;
  final double yPos;
  final double opacity;
  final String preferredPosition;

  const StyledOverlaySpec({
    required this.template,
    required this.startSec,
    required this.durationSec,
    required this.fontScale,
    required this.fontSizePx,
    required this.xPos,
    required this.yPos,
    required this.opacity,
    required this.preferredPosition,
  });
}

class StyledMarkerSpec {
  final double timeSec;
  final String label;
  final String note;
  final String colorHex;

  const StyledMarkerSpec({
    required this.timeSec,
    required this.label,
    required this.note,
    required this.colorHex,
  });
}

/// Complete, side-effect-free plan for applying a [StyleBlueprint] to raw clips.
class StyledTimelinePlan {
  final StyleBlueprint blueprint;
  final List<StyledSegment> segments;
  final double totalDurationSec;
  final bool applyPacing;
  final bool applyHyperFrames;
  final bool matchAudio;
  final bool addSfxMarkers;
  final StyledOverlaySpec? overlay;
  final String? loudnormFilter;
  final double bgmVolumeDb;
  final double bgmLinearGain;
  final String? bgmPath;
  final double bgmStartSec;
  final double bgmEndSec;
  final List<StyledMarkerSpec> markers;
  final String captionAnimationTemplate;
  final String captionPosition;
  final double captionY;
  final double captionFontSize;
  final String captionAccentColor;

  const StyledTimelinePlan({
    required this.blueprint,
    required this.segments,
    required this.totalDurationSec,
    required this.applyPacing,
    required this.applyHyperFrames,
    required this.matchAudio,
    required this.addSfxMarkers,
    required this.overlay,
    required this.loudnormFilter,
    required this.bgmVolumeDb,
    required this.bgmLinearGain,
    required this.bgmPath,
    required this.bgmStartSec,
    required this.bgmEndSec,
    required this.markers,
    required this.captionAnimationTemplate,
    required this.captionPosition,
    required this.captionY,
    required this.captionFontSize,
    required this.captionAccentColor,
  });
}

/// Applies a saved REA Style Blueprint to the user's own raw clips.
///
/// Produces gapless V1 segments starting at 0, optional non-transparent V2
/// motion-template overlay, SFX markers from energy spikes, BGM gain, and a
/// `loudnorm` filter target for export.
class StyleBlueprintApplier {
  StyleBlueprintApplier._();

  static const double minSegmentSec = 0.8;
  static const int maxSegments = 600;

  static Future<StyledTimelinePlan> buildPlan({
    required StyleBlueprint blueprint,
    required List<String> rawClipPaths,
    String? bgmPath,
    bool applyPacing = true,
    bool applyHyperFrames = true,
    bool matchAudio = true,
    bool addSfxMarkers = true,
  }) async {
    final clips = rawClipPaths
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && File(e).existsSync())
        .toList();
    if (clips.isEmpty) {
      throw ArgumentError('Add at least one existing raw video clip.');
    }

    // 1. Probe source durations.
    final probed = <({String path, double duration})>[];
    for (final path in clips) {
      final d = await ClipService.probeDurationSec(path);
      final safe = (d.isFinite && d > 0.05) ? d : 0.0;
      if (safe > 0.05) {
        probed.add((path: path, duration: safe));
      }
    }
    if (probed.isEmpty) {
      throw ArgumentError('Could not read durations from the selected clips.');
    }

    // 2. Build consecutive V1 segments with blueprint pacing.
    final avgCut = blueprint.pacing.avgCutDurationSec
        .clamp(minSegmentSec, 120.0)
        .toDouble();
    final hookRate = blueprint.pacing.hookWindowCutsPerMin;
    final hookCut = hookRate > 0.1
        ? (60.0 / hookRate).clamp(minSegmentSec, 120.0).toDouble()
        : avgCut;
    final effectiveHookCut = math.min(hookCut, avgCut * 1.25);

    final segments = <StyledSegment>[];
    double cursor = 0.0;
    int segCounter = 0;
    bool limitReached = false;

    for (final clip in probed) {
      if (limitReached) {
        // Keep the remaining clips intact once the safety cap is reached.
        final d = clip.duration;
        if (d > 0.05) {
          segments.add(StyledSegment(
            sourcePath: clip.path,
            trimStartSec: 0.0,
            durationSec: d,
            timelineStartSec: cursor,
            sourceDurationSec: clip.duration,
          ));
          cursor += d;
        }
        continue;
      }

      double offset = 0.0;
      while (offset < clip.duration - 0.02) {
        double remaining = clip.duration - offset;
        double take;
        if (!applyPacing) {
          take = remaining;
        } else {
          final desired = cursor < 10.0 ? effectiveHookCut : avgCut;
          take = math.min(desired, remaining);
          // Avoid tiny tail fragments shorter than minSegmentSec by absorbing
          // them into this final segment of the clip (never exceeds clip length).
          if (remaining - take < minSegmentSec) {
            take = remaining;
          }
          if (take < minSegmentSec && remaining >= minSegmentSec) {
            take = minSegmentSec;
          }
        }
        // Never exceed the source clip duration (guard against float drift).
        take = math.min(take, remaining);
        if (take < 0.05) break;
        if (offset + take > clip.duration) {
          take = math.max(0.0, clip.duration - offset);
        }
        if (take < 0.05) break;

        if (segments.length >= maxSegments) {
          limitReached = true;
          // Append remainder of this clip as one final segment.
          final rest = clip.duration - offset;
          if (rest >= 0.05) {
            segments.add(StyledSegment(
              sourcePath: clip.path,
              trimStartSec: offset,
              durationSec: rest,
              timelineStartSec: cursor,
              sourceDurationSec: clip.duration,
            ));
            cursor += rest;
          }
          break;
        }

        segments.add(StyledSegment(
          sourcePath: clip.path,
          trimStartSec: offset,
          durationSec: take,
          timelineStartSec: cursor,
          sourceDurationSec: clip.duration,
        ));
        cursor += take;
        offset += take;
        segCounter++;
        if (segCounter > maxSegments * 2) break;
      }
    }

    if (segments.isEmpty) {
      throw ArgumentError('Selected clips are too short to build a timeline.');
    }

    final totalDuration = segments.fold<double>(0.0, (s, e) => s + e.durationSec);

    // 3. Optional BGM layer (attenuated by the blueprint's suggested BGM gain).
    double bgmDb = blueprint.audio.suggestedBgmVolumeDb.clamp(-40.0, 0.0).toDouble();
    double bgmGain =
        math.pow(10.0, bgmDb / 20.0).toDouble().clamp(0.0, 3.0).toDouble();
    String? bgmFile;
    double bgmStart = 0.0;
    double bgmEnd = 0.0;
    if (bgmPath != null && bgmPath.trim().isNotEmpty && File(bgmPath).existsSync()) {
      bgmFile = bgmPath.trim();
      final bgmDur = await ClipService.probeDurationSec(bgmFile);
      final usable = (bgmDur.isFinite && bgmDur > 0.1) ? bgmDur : totalDuration;
      bgmStart = 0.0;
      bgmEnd = math.min(totalDuration, usable);
      if (bgmEnd <= 0.1) {
        bgmFile = null;
        bgmEnd = 0.0;
      }
    }

    // 4. Export loudness target.
    final targetLufs =
        blueprint.audio.integratedLufs.clamp(-60.0, 0.0).toDouble();
    final loudnormFilter = matchAudio
        ? 'loudnorm=I=${targetLufs.toStringAsFixed(1)}:TP=-1.5:LRA=11'
        : null;

    // 5. HyperFrames / motion-text template overlay + caption style mapping.
    final template = resolveTemplate(
      blueprint.textStyle.suggestedHyperFramesTemplateId,
    );
    final fontScale = blueprint.textStyle.suggestedFontScale.clamp(0.8, 1.5);
    final position = _safePosition(blueprint.textStyle.preferredPosition);
    final yPos = switch (position) {
      'top' => 0.16,
      'center' => 0.50,
      _ => 0.84,
    };
    StyledOverlaySpec? overlay;
    if (applyHyperFrames && template != null) {
      final firstSegDur = segments.first.durationSec;
      final desiredOverlay = math.max(firstSegDur, math.min(avgCut, 3.2));
      final safeMin = math.min(0.5, totalDuration);
      final overlayDur =
          desiredOverlay.clamp(safeMin, totalDuration).toDouble();
      final scaledFont = (template.fontSize * fontScale).round().clamp(18, 220);
      // Never allow a fully transparent / invisible overlay or blank text.
      final safeText = template.text.trim().isEmpty ? 'STYLE' : template.text;
      final safeTemplate = template.copyWith(
        text: safeText,
        hasBackground: template.hasBackground,
        backgroundOpacity: template.hasBackground
            ? math.max(template.backgroundOpacity, 0.72)
            : template.backgroundOpacity,
        opacity: math.max(template.opacity, 0.92),
        fontSize: scaledFont,
        x: 0.5,
        y: yPos,
      );
      overlay = StyledOverlaySpec(
        template: safeTemplate,
        startSec: 0.0,
        durationSec: overlayDur,
        fontScale: fontScale,
        fontSizePx: scaledFont,
        xPos: 0.5,
        yPos: yPos,
        opacity: math.max(template.opacity, 0.92),
        preferredPosition: position,
      );
    }

    final captionAnimation = mapCaptionAnimation(template?.id ?? '');
    final captionFontSize =
        (28.0 * fontScale).clamp(20.0, 64.0).toDouble();
    final captionY = switch (position) {
      'top' => 0.14,
      'center' => 0.50,
      _ => 0.86,
    };
    final accent = _pickAccentColor(blueprint.visual.dominantColorsHex);

    // 6. SFX cut markers from normalized energy spikes.
    final markers = <StyledMarkerSpec>[];
    if (addSfxMarkers && blueprint.audio.energySpikeTimestamps.isNotEmpty) {
      final seen = <double>[];
      int idx = 0;
      for (final norm in blueprint.audio.energySpikeTimestamps) {
        if (!norm.isFinite) continue;
        final t = (norm.clamp(0.0, 1.0) * totalDuration).clamp(0.0, totalDuration);
        if (seen.any((p) => (p - t).abs() < 0.05)) continue;
        seen.add(t);
        idx++;
        markers.add(StyledMarkerSpec(
          timeSec: t.toDouble(),
          label: 'SFX Cut $idx',
          note: 'Energy spike from style "${blueprint.name}"',
          colorHex: '#F97316',
        ));
        if (markers.length >= 24) break;
      }
      markers.sort((a, b) => a.timeSec.compareTo(b.timeSec));
    }

    return StyledTimelinePlan(
      blueprint: blueprint,
      segments: segments,
      totalDurationSec: totalDuration,
      applyPacing: applyPacing,
      applyHyperFrames: applyHyperFrames,
      matchAudio: matchAudio,
      addSfxMarkers: addSfxMarkers,
      overlay: overlay,
      loudnormFilter: loudnormFilter,
      bgmVolumeDb: bgmDb,
      bgmLinearGain: bgmGain,
      bgmPath: bgmFile,
      bgmStartSec: bgmStart,
      bgmEndSec: bgmEnd,
      markers: markers,
      captionAnimationTemplate: captionAnimation,
      captionPosition: position,
      captionY: captionY,
      captionFontSize: captionFontSize,
      captionAccentColor: accent,
    );
  }

  /// Resolves an ID to a real motion-text template present in the repo.
  static MotionTextTemplate? resolveTemplate(String rawId) {
    final id = rawId.trim();
    if (id.isNotEmpty) {
      final direct = motionTextPresetsById[id];
      if (direct != null) return direct;
      // Common HyperFrames-style IDs (e.g. `kinetic_2_cyber_cyan`) are mapped
      // to compatible timeline motion-text template IDs.
      final lower = id.toLowerCase();
      if (lower.startsWith('kinetic') ||
          lower.startsWith('promo') ||
          lower.startsWith('stingers')) {
        final t = motionTextPresetsById['mg_bold_impact_slam'];
        if (t != null) return t;
      } else if (lower.startsWith('lower_thirds') ||
          lower.startsWith('callouts') ||
          lower.startsWith('chapters')) {
        final t = motionTextPresetsById['mg_modern_accent_bar'];
        if (t != null) return t;
      } else if (lower.startsWith('quotes') || lower.startsWith('outros')) {
        final t = motionTextPresetsById['mg_cinematic_tracking_fade'];
        if (t != null) return t;
      } else if (lower.startsWith('alerts')) {
        final t = motionTextPresetsById['mg_hormozi_box_highlight'];
        if (t != null) return t;
      }
    }
    for (final fallback in const [
      'mg_pop_bounce_highlight',
      'mg_hormozi_box_highlight',
      'mg_bold_impact_slam',
      'mg_modern_accent_bar',
    ]) {
      final t = motionTextPresetsById[fallback];
      if (t != null) return t;
    }
    return motionTextPresets.isEmpty ? null : motionTextPresets.first;
  }

  /// Maps a motion template ID to a real C1 caption animation ID.
  static String mapCaptionAnimation(String templateId) {
    final id = templateId.toLowerCase();
    String pick(String candidate) =>
        CaptionTrackStyle.animationTemplates.containsKey(candidate)
            ? candidate
            : 'karaoke';

    if (id.contains('glitch') || id.contains('shake')) {
      return pick('shake_impact');
    }
    if (id.contains('zoom') || id.contains('punch') || id.contains('impact')) {
      return pick('zoom_out_punch');
    }
    if (id.contains('hormozi') ||
        id.contains('pop_bounce') ||
        id.contains('sticker') ||
        id.contains('kinetic') ||
        id.contains('wave') ||
        id.contains('split')) {
      return pick('word_pop');
    }
    if (id.contains('box') || id.contains('highlight')) {
      return pick('word_box');
    }
    if (id.contains('accent_bar') ||
        id.contains('slide') ||
        id.contains('news') ||
        id.contains('lower')) {
      return pick('highlight_pill');
    }
    if (id.contains('typewriter')) return pick('typewriter');
    if (id.contains('staggered')) return pick('word_reveal');
    if (id.contains('tracking') ||
        id.contains('cinematic') ||
        id.contains('film') ||
        id.contains('editorial')) {
      return pick('fade');
    }
    if (id.contains('neon')) return pick('neon_glow');
    return pick('karaoke');
  }

  static String _safePosition(String raw) {
    final p = raw.trim().toLowerCase();
    return (p == 'top' || p == 'center' || p == 'bottom') ? p : 'bottom';
  }

  static String _pickAccentColor(List<String> colors) {
    for (final raw in colors) {
      final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(raw.trim());
      if (m == null) continue;
      final hex = m.group(1)!;
      final r = int.parse(hex.substring(0, 2), radix: 16);
      final g = int.parse(hex.substring(2, 4), radix: 16);
      final b = int.parse(hex.substring(4, 6), radix: 16);
      final luma = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0;
      if (luma >= 0.35 && luma <= 0.9) return '#$hex';
    }
    return '#06B6D4';
  }
}
