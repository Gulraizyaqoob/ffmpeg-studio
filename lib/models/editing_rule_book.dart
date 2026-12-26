import 'dart:convert';

/// Audio engineering constraints stored inside an [EditingRuleBook].
class AudioRuleBookConfig {
  final double voiceDb; // Target dialogue loudness / level in dB (e.g. -14.0)
  final double musicDb; // Target background music level in dB (e.g. -24.0)
  final double maxNoiseReductionLevel; // 0.0 (off) .. 1.0 (heavy); caps NR to avoid robotic artifacts

  const AudioRuleBookConfig({
    this.voiceDb = -14.0,
    this.musicDb = -24.0,
    this.maxNoiseReductionLevel = 0.35,
  });

  AudioRuleBookConfig copyWith({
    double? voiceDb,
    double? musicDb,
    double? maxNoiseReductionLevel,
  }) =>
      AudioRuleBookConfig(
        voiceDb: voiceDb ?? this.voiceDb,
        musicDb: musicDb ?? this.musicDb,
        maxNoiseReductionLevel:
            maxNoiseReductionLevel ?? this.maxNoiseReductionLevel,
      );

  Map<String, dynamic> toJson() => {
        'voiceDb': double.parse(voiceDb.toStringAsFixed(1)),
        'musicDb': double.parse(musicDb.toStringAsFixed(1)),
        'maxNoiseReductionLevel':
            double.parse(maxNoiseReductionLevel.toStringAsFixed(2)),
      };

  factory AudioRuleBookConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const AudioRuleBookConfig();
    return AudioRuleBookConfig(
      voiceDb: ((json['voiceDb'] as num?)?.toDouble() ?? -14.0)
          .clamp(-30.0, -6.0)
          .toDouble(),
      musicDb: ((json['musicDb'] as num?)?.toDouble() ?? -24.0)
          .clamp(-48.0, -8.0)
          .toDouble(),
      maxNoiseReductionLevel:
          ((json['maxNoiseReductionLevel'] as num?)?.toDouble() ?? 0.35)
              .clamp(0.0, 1.0)
              .toDouble(),
    );
  }
}

/// Multi-camera shot distribution rules for interviews & podcasts.
class MultiCamRuleBookConfig {
  final double hostRatio; // 0.0..1.0
  final double guestRatio; // 0.0..1.0
  final double wideShotRatio; // 0.0..1.0

  const MultiCamRuleBookConfig({
    this.hostRatio = 0.50,
    this.guestRatio = 0.35,
    this.wideShotRatio = 0.15,
  });

  MultiCamRuleBookConfig normalized() {
    final sum = hostRatio + guestRatio + wideShotRatio;
    if (sum <= 0.001) return const MultiCamRuleBookConfig();
    return MultiCamRuleBookConfig(
      hostRatio: (hostRatio / sum).clamp(0.0, 1.0).toDouble(),
      guestRatio: (guestRatio / sum).clamp(0.0, 1.0).toDouble(),
      wideShotRatio: (wideShotRatio / sum).clamp(0.0, 1.0).toDouble(),
    );
  }

  MultiCamRuleBookConfig copyWith({
    double? hostRatio,
    double? guestRatio,
    double? wideShotRatio,
  }) =>
      MultiCamRuleBookConfig(
        hostRatio: hostRatio ?? this.hostRatio,
        guestRatio: guestRatio ?? this.guestRatio,
        wideShotRatio: wideShotRatio ?? this.wideShotRatio,
      );

  Map<String, dynamic> toJson() => {
        'hostRatio': double.parse(hostRatio.toStringAsFixed(2)),
        'guestRatio': double.parse(guestRatio.toStringAsFixed(2)),
        'wideShotRatio': double.parse(wideShotRatio.toStringAsFixed(2)),
      };

  factory MultiCamRuleBookConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const MultiCamRuleBookConfig();
    return MultiCamRuleBookConfig(
      hostRatio: ((json['hostRatio'] as num?)?.toDouble() ?? 0.50)
          .clamp(0.0, 1.0)
          .toDouble(),
      guestRatio: ((json['guestRatio'] as num?)?.toDouble() ?? 0.35)
          .clamp(0.0, 1.0)
          .toDouble(),
      wideShotRatio: ((json['wideShotRatio'] as num?)?.toDouble() ?? 0.15)
          .clamp(0.0, 1.0)
          .toDouble(),
    );
  }
}

/// Editorial rhythm, pause handling & cut pacing rules.
class PacingRuleBookConfig {
  final double targetCutCadenceSec; // Ideal average seconds between cuts/visual changes
  final double maxPauseSec; // Silence/pause longer than this may be trimmed
  final bool jumpCutDeadAir; // Whether long silences should be jump-cut
  final bool preserveNaturalBreaths; // Keep [BREATH] & dramatic pauses intact
  final double brollIntervalSec; // Visual B-roll refresh cadence (0 = disabled)
  final String energyProfile; // 'calm' | 'conversational' | 'punchy' | 'cinematic'

  const PacingRuleBookConfig({
    this.targetCutCadenceSec = 4.5,
    this.maxPauseSec = 0.85,
    this.jumpCutDeadAir = true,
    this.preserveNaturalBreaths = true,
    this.brollIntervalSec = 8.0,
    this.energyProfile = 'conversational',
  });

  static const List<String> allowedEnergyProfiles = [
    'calm',
    'conversational',
    'punchy',
    'cinematic',
  ];

  PacingRuleBookConfig copyWith({
    double? targetCutCadenceSec,
    double? maxPauseSec,
    bool? jumpCutDeadAir,
    bool? preserveNaturalBreaths,
    double? brollIntervalSec,
    String? energyProfile,
  }) =>
      PacingRuleBookConfig(
        targetCutCadenceSec: targetCutCadenceSec ?? this.targetCutCadenceSec,
        maxPauseSec: maxPauseSec ?? this.maxPauseSec,
        jumpCutDeadAir: jumpCutDeadAir ?? this.jumpCutDeadAir,
        preserveNaturalBreaths:
            preserveNaturalBreaths ?? this.preserveNaturalBreaths,
        brollIntervalSec: brollIntervalSec ?? this.brollIntervalSec,
        energyProfile: energyProfile ?? this.energyProfile,
      );

  Map<String, dynamic> toJson() => {
        'targetCutCadenceSec':
            double.parse(targetCutCadenceSec.toStringAsFixed(1)),
        'maxPauseSec': double.parse(maxPauseSec.toStringAsFixed(2)),
        'jumpCutDeadAir': jumpCutDeadAir,
        'preserveNaturalBreaths': preserveNaturalBreaths,
        'brollIntervalSec': double.parse(brollIntervalSec.toStringAsFixed(1)),
        'energyProfile': energyProfile,
      };

  factory PacingRuleBookConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PacingRuleBookConfig();
    final rawEnergy = '${json['energyProfile'] ?? 'conversational'}';
    return PacingRuleBookConfig(
      targetCutCadenceSec:
          ((json['targetCutCadenceSec'] as num?)?.toDouble() ?? 4.5)
              .clamp(1.0, 30.0)
              .toDouble(),
      maxPauseSec: ((json['maxPauseSec'] as num?)?.toDouble() ?? 0.85)
          .clamp(0.25, 5.0)
          .toDouble(),
      jumpCutDeadAir: json['jumpCutDeadAir'] is bool
          ? json['jumpCutDeadAir'] as bool
          : true,
      preserveNaturalBreaths: json['preserveNaturalBreaths'] is bool
          ? json['preserveNaturalBreaths'] as bool
          : true,
      brollIntervalSec: ((json['brollIntervalSec'] as num?)?.toDouble() ?? 8.0)
          .clamp(0.0, 60.0)
          .toDouble(),
      energyProfile:
          allowedEnergyProfiles.contains(rawEnergy) ? rawEnergy : 'conversational',
    );
  }
}

/// Persistent caption & subtitle styling preferences per channel/client.
class CaptionRuleBookConfig {
  final String preset; // hormozi | capcut_neon | urdu_nastaleeq | cinematic_dual | mrbeast_pop | podcast_pill | minimal_clean
  final String fontName;
  final int fontSize;
  final double yPosition;
  final int wordsPerLine;
  final String highlightColorHex;
  final bool isRtl;

  const CaptionRuleBookConfig({
    this.preset = 'urdu_nastaleeq',
    this.fontName = 'Noto Nastaliq Urdu',
    this.fontSize = 52,
    this.yPosition = 0.80,
    this.wordsPerLine = 4,
    this.highlightColorHex = '#FACC15',
    this.isRtl = true,
  });

  static const List<String> allowedPresets = [
    'urdu_nastaleeq',
    'hormozi',
    'capcut_neon',
    'cinematic_dual',
    'mrbeast_pop',
    'podcast_pill',
    'glitch_tech',
    'minimal_clean',
  ];

  CaptionRuleBookConfig copyWith({
    String? preset,
    String? fontName,
    int? fontSize,
    double? yPosition,
    int? wordsPerLine,
    String? highlightColorHex,
    bool? isRtl,
  }) =>
      CaptionRuleBookConfig(
        preset: preset ?? this.preset,
        fontName: fontName ?? this.fontName,
        fontSize: fontSize ?? this.fontSize,
        yPosition: yPosition ?? this.yPosition,
        wordsPerLine: wordsPerLine ?? this.wordsPerLine,
        highlightColorHex: highlightColorHex ?? this.highlightColorHex,
        isRtl: isRtl ?? this.isRtl,
      );

  Map<String, dynamic> toJson() => {
        'preset': preset,
        'fontName': fontName,
        'fontSize': fontSize,
        'yPosition': double.parse(yPosition.toStringAsFixed(2)),
        'wordsPerLine': wordsPerLine,
        'highlightColorHex': highlightColorHex,
        'isRtl': isRtl,
      };

  factory CaptionRuleBookConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const CaptionRuleBookConfig();
    final rawPreset = '${json['preset'] ?? 'urdu_nastaleeq'}';
    return CaptionRuleBookConfig(
      preset: allowedPresets.contains(rawPreset) ? rawPreset : 'urdu_nastaleeq',
      fontName: '${json['fontName'] ?? 'Noto Nastaliq Urdu'}',
      fontSize: ((json['fontSize'] as num?)?.round() ?? 52).clamp(20, 120).toInt(),
      yPosition: ((json['yPosition'] as num?)?.toDouble() ?? 0.80)
          .clamp(0.10, 0.95)
          .toDouble(),
      wordsPerLine:
          ((json['wordsPerLine'] as num?)?.round() ?? 4).clamp(1, 12).toInt(),
      highlightColorHex: '${json['highlightColorHex'] ?? '#FACC15'}',
      isRtl: json['isRtl'] is bool ? json['isRtl'] as bool : true,
    );
  }
}

/// Every custom rule MUST include both the directive (`rule`) and the rationale (`reason`).
class CustomEditingRule {
  final String rule;
  final String reason;

  const CustomEditingRule({
    required this.rule,
    required this.reason,
  });

  CustomEditingRule copyWith({String? rule, String? reason}) =>
      CustomEditingRule(
        rule: rule ?? this.rule,
        reason: reason ?? this.reason,
      );

  Map<String, dynamic> toJson() => {
        'rule': rule.trim(),
        'reason': reason.trim(),
      };

  factory CustomEditingRule.fromJson(Map<String, dynamic> json) =>
      CustomEditingRule(
        rule: '${json['rule'] ?? ''}'.trim(),
        reason: '${json['reason'] ?? ''}'.trim(),
      );
}

/// Per-channel / per-client persistent Editing Style Rule Book stored as local JSON.
class EditingRuleBook {
  final String id;
  final String profileName;
  final String description;
  final String preferredSkillId; // 'auto' | TalkingHeadSkill | EmotionalReelSkill | PodcastMultiCamSkill | TextStorySkill
  final AudioRuleBookConfig audioRules;
  final MultiCamRuleBookConfig multiCamRules;
  final PacingRuleBookConfig pacingRules;
  final CaptionRuleBookConfig captionStyle;
  final List<CustomEditingRule> customRules;
  final String updatedAtIso;

  const EditingRuleBook({
    required this.id,
    required this.profileName,
    this.description = '',
    this.preferredSkillId = 'auto',
    this.audioRules = const AudioRuleBookConfig(),
    this.multiCamRules = const MultiCamRuleBookConfig(),
    this.pacingRules = const PacingRuleBookConfig(),
    this.captionStyle = const CaptionRuleBookConfig(),
    this.customRules = const [],
    this.updatedAtIso = '',
  });

  EditingRuleBook copyWith({
    String? id,
    String? profileName,
    String? description,
    String? preferredSkillId,
    AudioRuleBookConfig? audioRules,
    MultiCamRuleBookConfig? multiCamRules,
    PacingRuleBookConfig? pacingRules,
    CaptionRuleBookConfig? captionStyle,
    List<CustomEditingRule>? customRules,
    String? updatedAtIso,
  }) =>
      EditingRuleBook(
        id: id ?? this.id,
        profileName: profileName ?? this.profileName,
        description: description ?? this.description,
        preferredSkillId: preferredSkillId ?? this.preferredSkillId,
        audioRules: audioRules ?? this.audioRules,
        multiCamRules: multiCamRules ?? this.multiCamRules,
        pacingRules: pacingRules ?? this.pacingRules,
        captionStyle: captionStyle ?? this.captionStyle,
        customRules: customRules ?? this.customRules,
        updatedAtIso: updatedAtIso ?? DateTime.now().toIso8601String(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'profileName': profileName,
        'description': description,
        'preferredSkillId': preferredSkillId,
        'audioRules': audioRules.toJson(),
        'multiCamRules': multiCamRules.toJson(),
        'pacingRules': pacingRules.toJson(),
        'captionStyle': captionStyle.toJson(),
        'customRules': [for (final r in customRules) r.toJson()],
        'updatedAtIso': updatedAtIso,
      };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  factory EditingRuleBook.fromJson(Map<String, dynamic> json) {
    final rawRules = json['customRules'] as List? ?? const [];
    final parsedRules = <CustomEditingRule>[
      for (final item in rawRules)
        if (item is Map)
          CustomEditingRule.fromJson(Map<String, dynamic>.from(item)),
    ];
    final name = '${json['profileName'] ?? 'Untitled Channel'}'.trim();
    final rawId = '${json['id'] ?? ''}'.trim();
    return EditingRuleBook(
      id: rawId.isNotEmpty ? rawId : slugifyProfileId(name),
      profileName: name.isEmpty ? 'Untitled Channel' : name,
      description: '${json['description'] ?? ''}'.trim(),
      preferredSkillId: '${json['preferredSkillId'] ?? 'auto'}'.trim(),
      audioRules: AudioRuleBookConfig.fromJson(
        json['audioRules'] is Map
            ? Map<String, dynamic>.from(json['audioRules'] as Map)
            : null,
      ),
      multiCamRules: MultiCamRuleBookConfig.fromJson(
        json['multiCamRules'] is Map
            ? Map<String, dynamic>.from(json['multiCamRules'] as Map)
            : null,
      ),
      pacingRules: PacingRuleBookConfig.fromJson(
        json['pacingRules'] is Map
            ? Map<String, dynamic>.from(json['pacingRules'] as Map)
            : null,
      ),
      captionStyle: CaptionRuleBookConfig.fromJson(
        json['captionStyle'] is Map
            ? Map<String, dynamic>.from(json['captionStyle'] as Map)
            : null,
      ),
      customRules: parsedRules,
      updatedAtIso: '${json['updatedAtIso'] ?? ''}',
    );
  }

  /// Compact structured text block injected into Manager, Specialist & Chat AI prompts.
  String toPromptBlock() {
    final normCam = multiCamRules.normalized();
    final b = StringBuffer();
    b.writeln('ACTIVE RULE BOOK: "$profileName" (id=$id, preferredSkill=$preferredSkillId)');
    if (description.isNotEmpty) {
      b.writeln('  Channel Notes: $description');
    }
    b.writeln(
      '  Audio Rules: voiceDb=${audioRules.voiceDb.toStringAsFixed(1)}dB, '
      'musicDb=${audioRules.musicDb.toStringAsFixed(1)}dB, '
      'maxNoiseReduction=${(audioRules.maxNoiseReductionLevel * 100).round()}%',
    );
    b.writeln(
      '  MultiCam Ratios: host=${(normCam.hostRatio * 100).round()}%, '
      'guest=${(normCam.guestRatio * 100).round()}%, '
      'wide=${(normCam.wideShotRatio * 100).round()}%',
    );
    b.writeln(
      '  Pacing Rules: energy=${pacingRules.energyProfile}, '
      'cutCadence=${pacingRules.targetCutCadenceSec.toStringAsFixed(1)}s, '
      'maxPause=${pacingRules.maxPauseSec.toStringAsFixed(2)}s, '
      'jumpCutDeadAir=${pacingRules.jumpCutDeadAir}, '
      'preserveNaturalBreaths=${pacingRules.preserveNaturalBreaths}, '
      'brollEvery=${pacingRules.brollIntervalSec.toStringAsFixed(1)}s',
    );
    b.writeln(
      '  Caption Style: preset=${captionStyle.preset}, '
      'font=${captionStyle.fontName}, size=${captionStyle.fontSize}px, '
      'wordsPerLine=${captionStyle.wordsPerLine}, y=${captionStyle.yPosition.toStringAsFixed(2)}, '
      'highlight=${captionStyle.highlightColorHex}, rtl=${captionStyle.isRtl}',
    );
    if (customRules.isNotEmpty) {
      b.writeln('  Custom Rules (MUST FOLLOW + WHY):');
      for (int i = 0; i < customRules.length; i++) {
        final r = customRules[i];
        if (r.rule.isEmpty) continue;
        b.writeln('    ${i + 1}. RULE: ${r.rule} | REASON: ${r.reason}');
      }
    }
    return b.toString().trimRight();
  }

  static String slugifyProfileId(String name) {
    final cleaned = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) {
      return 'channel_${DateTime.now().millisecondsSinceEpoch}';
    }
    return cleaned;
  }
}
