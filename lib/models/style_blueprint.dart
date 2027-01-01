/// REA Video (Reference Video Reverse-Engineer) — reusable Style Blueprint model.
///
/// A blueprint captures the measurable editing DNA of a reference video so it
/// can be re-applied later to the user's own raw clips without needing the
/// original reference video again.
library;

double _asDouble(dynamic v, double fallback) {
  if (v is num) {
    final d = v.toDouble();
    return d.isFinite ? d : fallback;
  }
  if (v is String) {
    final d = double.tryParse(v.trim());
    if (d != null && d.isFinite) return d;
  }
  return fallback;
}

bool _asBool(dynamic v, bool fallback) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final s = v.trim().toLowerCase();
    if (s == 'true' || s == '1' || s == 'yes') return true;
    if (s == 'false' || s == '0' || s == 'no') return false;
  }
  return fallback;
}

String _asString(dynamic v, String fallback) {
  if (v == null) return fallback;
  final s = v.toString();
  return s.isEmpty ? fallback : s;
}

List<double> _asDoubleList(dynamic v) {
  if (v is! List) return const [];
  final out = <double>[];
  for (final e in v) {
    final d = e is num
        ? e.toDouble()
        : double.tryParse(e.toString().trim());
    if (d != null && d.isFinite) out.add(d);
  }
  return out;
}

List<String> _asStringList(dynamic v) {
  if (v is! List) return const [];
  final out = <String>[];
  for (final e in v) {
    final s = e?.toString().trim() ?? '';
    if (s.isNotEmpty) out.add(s);
  }
  return out;
}

Map<String, dynamic> _asMap(dynamic v) {
  if (v is Map) return Map<String, dynamic>.from(v);
  return const <String, dynamic>{};
}

class BlueprintPacing {
  final double avgCutDurationSec;
  final double minCutDurationSec;
  final double maxCutDurationSec;
  final double cutsPerMinute;
  final double hookWindowCutsPerMin;
  final List<double> normalizedCutPoints;

  const BlueprintPacing({
    this.avgCutDurationSec = 3.0,
    this.minCutDurationSec = 0.8,
    this.maxCutDurationSec = 6.0,
    this.cutsPerMinute = 20.0,
    this.hookWindowCutsPerMin = 20.0,
    this.normalizedCutPoints = const [],
  });

  Map<String, dynamic> toJson() => {
        'avgCutDurationSec': avgCutDurationSec,
        'minCutDurationSec': minCutDurationSec,
        'maxCutDurationSec': maxCutDurationSec,
        'cutsPerMinute': cutsPerMinute,
        'hookWindowCutsPerMin': hookWindowCutsPerMin,
        'normalizedCutPoints': normalizedCutPoints,
      };

  factory BlueprintPacing.fromJson(Map<String, dynamic> j) {
    final avg = _asDouble(j['avgCutDurationSec'], 3.0).clamp(0.4, 120.0);
    final minCut = _asDouble(j['minCutDurationSec'], 0.8).clamp(0.1, 120.0);
    final maxCut = _asDouble(j['maxCutDurationSec'], 6.0).clamp(0.1, 600.0);
    return BlueprintPacing(
      avgCutDurationSec: avg.toDouble(),
      minCutDurationSec: minCut.toDouble(),
      maxCutDurationSec: maxCut.toDouble(),
      cutsPerMinute: _asDouble(j['cutsPerMinute'], 20.0).clamp(0.0, 600.0),
      hookWindowCutsPerMin:
          _asDouble(j['hookWindowCutsPerMin'], 20.0).clamp(0.0, 600.0),
      normalizedCutPoints: _asDoubleList(j['normalizedCutPoints'])
          .map((e) => e.clamp(0.0, 1.0).toDouble())
          .toList(growable: false),
    );
  }
}

class BlueprintVisual {
  final String aspectRatio;
  final double fps;
  final double avgBrightness;
  final double motionScore;
  final List<String> dominantColorsHex;

  const BlueprintVisual({
    this.aspectRatio = '16:9',
    this.fps = 30.0,
    this.avgBrightness = 0.5,
    this.motionScore = 0.3,
    this.dominantColorsHex = const [],
  });

  Map<String, dynamic> toJson() => {
        'aspectRatio': aspectRatio,
        'fps': fps,
        'avgBrightness': avgBrightness,
        'motionScore': motionScore,
        'dominantColorsHex': dominantColorsHex,
      };

  factory BlueprintVisual.fromJson(Map<String, dynamic> j) {
    return BlueprintVisual(
      aspectRatio: _asString(j['aspectRatio'], '16:9'),
      fps: _asDouble(j['fps'], 30.0).clamp(1.0, 240.0),
      avgBrightness: _asDouble(j['avgBrightness'], 0.5).clamp(0.0, 1.0),
      motionScore: _asDouble(j['motionScore'], 0.3).clamp(0.0, 1.0),
      dominantColorsHex: _asStringList(j['dominantColorsHex']).take(4).toList(),
    );
  }
}

class BlueprintTextStyle {
  final bool hasSubtitles;
  final double wordsPerMinute;
  final double avgCaptionDurationSec;
  final String suggestedHyperFramesTemplateId;
  final String preferredPosition; // 'bottom' | 'center' | 'top'
  final double suggestedFontScale;

  const BlueprintTextStyle({
    this.hasSubtitles = false,
    this.wordsPerMinute = 0.0,
    this.avgCaptionDurationSec = 0.0,
    this.suggestedHyperFramesTemplateId = 'mg_pop_bounce_highlight',
    this.preferredPosition = 'bottom',
    this.suggestedFontScale = 1.0,
  });

  BlueprintTextStyle copyWith({
    bool? hasSubtitles,
    double? wordsPerMinute,
    double? avgCaptionDurationSec,
    String? suggestedHyperFramesTemplateId,
    String? preferredPosition,
    double? suggestedFontScale,
  }) =>
      BlueprintTextStyle(
        hasSubtitles: hasSubtitles ?? this.hasSubtitles,
        wordsPerMinute: wordsPerMinute ?? this.wordsPerMinute,
        avgCaptionDurationSec:
            avgCaptionDurationSec ?? this.avgCaptionDurationSec,
        suggestedHyperFramesTemplateId: suggestedHyperFramesTemplateId ??
            this.suggestedHyperFramesTemplateId,
        preferredPosition: preferredPosition ?? this.preferredPosition,
        suggestedFontScale: suggestedFontScale ?? this.suggestedFontScale,
      );

  Map<String, dynamic> toJson() => {
        'hasSubtitles': hasSubtitles,
        'wordsPerMinute': wordsPerMinute,
        'avgCaptionDurationSec': avgCaptionDurationSec,
        'suggestedHyperFramesTemplateId': suggestedHyperFramesTemplateId,
        'preferredPosition': preferredPosition,
        'suggestedFontScale': suggestedFontScale,
      };

  factory BlueprintTextStyle.fromJson(Map<String, dynamic> j) {
    final pos = _asString(j['preferredPosition'], 'bottom').toLowerCase();
    final safePos = (pos == 'top' || pos == 'center' || pos == 'bottom')
        ? pos
        : 'bottom';
    return BlueprintTextStyle(
      hasSubtitles: _asBool(j['hasSubtitles'], false),
      wordsPerMinute: _asDouble(j['wordsPerMinute'], 0.0).clamp(0.0, 500.0),
      avgCaptionDurationSec:
          _asDouble(j['avgCaptionDurationSec'], 0.0).clamp(0.0, 120.0),
      suggestedHyperFramesTemplateId: _asString(
        j['suggestedHyperFramesTemplateId'],
        'mg_pop_bounce_highlight',
      ),
      preferredPosition: safePos,
      suggestedFontScale:
          _asDouble(j['suggestedFontScale'], 1.0).clamp(0.6, 1.8),
    );
  }
}

class BlueprintAudio {
  final double integratedLufs;
  final double truePeakDb;
  final double silenceRatio;
  final double avgSilenceGapSec;
  final double speechDominanceScore;
  final bool hasMusicBedLikely;
  final List<double> energySpikeTimestamps;
  final double suggestedBgmVolumeDb;

  const BlueprintAudio({
    this.integratedLufs = -14.0,
    this.truePeakDb = -1.0,
    this.silenceRatio = 0.0,
    this.avgSilenceGapSec = 0.0,
    this.speechDominanceScore = 0.6,
    this.hasMusicBedLikely = false,
    this.energySpikeTimestamps = const [],
    this.suggestedBgmVolumeDb = -18.0,
  });

  Map<String, dynamic> toJson() => {
        'integratedLufs': integratedLufs,
        'truePeakDb': truePeakDb,
        'silenceRatio': silenceRatio,
        'avgSilenceGapSec': avgSilenceGapSec,
        'speechDominanceScore': speechDominanceScore,
        'hasMusicBedLikely': hasMusicBedLikely,
        'energySpikeTimestamps': energySpikeTimestamps,
        'suggestedBgmVolumeDb': suggestedBgmVolumeDb,
      };

  factory BlueprintAudio.fromJson(Map<String, dynamic> j) {
    return BlueprintAudio(
      integratedLufs: _asDouble(j['integratedLufs'], -14.0).clamp(-60.0, 0.0),
      truePeakDb: _asDouble(j['truePeakDb'], -1.0).clamp(-30.0, 6.0),
      silenceRatio: _asDouble(j['silenceRatio'], 0.0).clamp(0.0, 1.0),
      avgSilenceGapSec: _asDouble(j['avgSilenceGapSec'], 0.0).clamp(0.0, 600.0),
      speechDominanceScore:
          _asDouble(j['speechDominanceScore'], 0.6).clamp(0.0, 1.0),
      hasMusicBedLikely: _asBool(j['hasMusicBedLikely'], false),
      energySpikeTimestamps: _asDoubleList(j['energySpikeTimestamps'])
          .map((e) => e.clamp(0.0, 1.0).toDouble())
          .toList(growable: false),
      suggestedBgmVolumeDb:
          _asDouble(j['suggestedBgmVolumeDb'], -18.0).clamp(-40.0, 0.0),
    );
  }
}

class StyleBlueprint {
  final String id;
  final String name;
  final String sourceUrl;
  final DateTime createdAt;
  final double durationSec;
  final BlueprintPacing pacing;
  final BlueprintVisual visual;
  final BlueprintTextStyle textStyle;
  final BlueprintAudio audio;

  const StyleBlueprint({
    required this.id,
    required this.name,
    required this.sourceUrl,
    required this.createdAt,
    required this.durationSec,
    required this.pacing,
    required this.visual,
    required this.textStyle,
    required this.audio,
  });

  bool get isFastHook =>
      pacing.hookWindowCutsPerMin >= 12.0 &&
      pacing.hookWindowCutsPerMin >= pacing.cutsPerMinute * 1.15;

  StyleBlueprint copyWith({
    String? id,
    String? name,
    String? sourceUrl,
    DateTime? createdAt,
    double? durationSec,
    BlueprintPacing? pacing,
    BlueprintVisual? visual,
    BlueprintTextStyle? textStyle,
    BlueprintAudio? audio,
  }) =>
      StyleBlueprint(
        id: id ?? this.id,
        name: name ?? this.name,
        sourceUrl: sourceUrl ?? this.sourceUrl,
        createdAt: createdAt ?? this.createdAt,
        durationSec: durationSec ?? this.durationSec,
        pacing: pacing ?? this.pacing,
        visual: visual ?? this.visual,
        textStyle: textStyle ?? this.textStyle,
        audio: audio ?? this.audio,
      );

  Map<String, dynamic> toJson() => {
        'version': 1,
        'id': id,
        'name': name,
        'sourceUrl': sourceUrl,
        'createdAt': createdAt.toIso8601String(),
        'durationSec': durationSec,
        'pacing': pacing.toJson(),
        'visual': visual.toJson(),
        'textStyle': textStyle.toJson(),
        'audio': audio.toJson(),
      };

  factory StyleBlueprint.fromJson(Map<String, dynamic> j) {
    final rawCreated = j['createdAt'];
    DateTime createdAt;
    if (rawCreated is String) {
      createdAt = DateTime.tryParse(rawCreated) ??
          DateTime.fromMillisecondsSinceEpoch(0);
    } else if (rawCreated is num) {
      createdAt = DateTime.fromMillisecondsSinceEpoch(rawCreated.toInt());
    } else {
      createdAt = DateTime.fromMillisecondsSinceEpoch(0);
    }
    return StyleBlueprint(
      id: _asString(j['id'], 'style_${DateTime.now().millisecondsSinceEpoch}'),
      name: _asString(j['name'], 'Untitled Style'),
      sourceUrl: _asString(j['sourceUrl'], ''),
      createdAt: createdAt,
      durationSec: _asDouble(j['durationSec'], 0.0).clamp(0.0, 86400.0),
      pacing: BlueprintPacing.fromJson(_asMap(j['pacing'])),
      visual: BlueprintVisual.fromJson(_asMap(j['visual'])),
      textStyle: BlueprintTextStyle.fromJson(_asMap(j['textStyle'])),
      audio: BlueprintAudio.fromJson(_asMap(j['audio'])),
    );
  }
}
