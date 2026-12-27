import 'dart:convert';
import 'dart:math' as math;

/// 6 smooth anti-jitter FFmpeg Ken Burns camera motion presets.
enum DocumentaryMotionPreset {
  slowZoomIn,
  slowZoomOut,
  panLeftToRight,
  panRightToLeft,
  diagonalDrift,
  dramaticPush,
}

extension DocumentaryMotionPresetMeta on DocumentaryMotionPreset {
  String get id => switch (this) {
        DocumentaryMotionPreset.slowZoomIn => 'slow_zoom_in',
        DocumentaryMotionPreset.slowZoomOut => 'slow_zoom_out',
        DocumentaryMotionPreset.panLeftToRight => 'pan_left_to_right',
        DocumentaryMotionPreset.panRightToLeft => 'pan_right_to_left',
        DocumentaryMotionPreset.diagonalDrift => 'diagonal_drift',
        DocumentaryMotionPreset.dramaticPush => 'dramatic_push',
      };

  String get label => switch (this) {
        DocumentaryMotionPreset.slowZoomIn => 'Slow Zoom In (1.0 -> 1.12)',
        DocumentaryMotionPreset.slowZoomOut => 'Slow Zoom Out (1.12 -> 1.0)',
        DocumentaryMotionPreset.panLeftToRight => 'Pan Left -> Right',
        DocumentaryMotionPreset.panRightToLeft => 'Pan Right -> Left',
        DocumentaryMotionPreset.diagonalDrift => 'Diagonal Drift',
        DocumentaryMotionPreset.dramaticPush => 'Dramatic Push + Vignette',
      };

  static DocumentaryMotionPreset fromId(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final p in DocumentaryMotionPreset.values) {
      if (p.id == clean || p.name.toLowerCase() == clean) return p;
    }
    return DocumentaryMotionPreset.slowZoomIn;
  }

  /// Auto-alternates cleanly across consecutive scenes to maintain visual variety.
  static DocumentaryMotionPreset autoForIndex(int zeroBasedIndex) {
    const order = DocumentaryMotionPreset.values;
    return order[zeroBasedIndex.abs() % order.length];
  }
}

enum DocumentaryOutputResolution {
  hd1080Fast,
  uhd4kMaster,
}

extension DocumentaryOutputResolutionMeta on DocumentaryOutputResolution {
  String get id => switch (this) {
        DocumentaryOutputResolution.hd1080Fast => '1080p',
        DocumentaryOutputResolution.uhd4kMaster => '4k',
      };

  String get label => switch (this) {
        DocumentaryOutputResolution.hd1080Fast => '1080p Fast (1920x1080)',
        DocumentaryOutputResolution.uhd4kMaster => '4K UHD Master (3840x2160)',
      };

  int get width => switch (this) {
        DocumentaryOutputResolution.hd1080Fast => 1920,
        DocumentaryOutputResolution.uhd4kMaster => 3840,
      };

  int get height => switch (this) {
        DocumentaryOutputResolution.hd1080Fast => 1080,
        DocumentaryOutputResolution.uhd4kMaster => 2160,
      };

  static DocumentaryOutputResolution fromId(String? raw) {
    if ((raw ?? '').trim().toLowerCase() == '4k') {
      return DocumentaryOutputResolution.uhd4kMaster;
    }
    return DocumentaryOutputResolution.hd1080Fast;
  }
}

enum PollinationsMode {
  freeClassic,
  apiKey,
}

extension PollinationsModeMeta on PollinationsMode {
  String get id => switch (this) {
        PollinationsMode.freeClassic => 'free_classic',
        PollinationsMode.apiKey => 'api_key',
      };

  String get label => switch (this) {
        PollinationsMode.freeClassic => 'Free Classic (No API Key, 46s Queue)',
        PollinationsMode.apiKey => 'API Key Mode (Faster, No Watermark)',
      };

  static PollinationsMode fromId(String? raw) {
    if ((raw ?? '').trim().toLowerCase() == 'api_key') {
      return PollinationsMode.apiKey;
    }
    return PollinationsMode.freeClassic;
  }
}

class DocumentaryTitleIdea {
  final String title;
  final String hook;

  const DocumentaryTitleIdea({
    required this.title,
    required this.hook,
  });

  Map<String, dynamic> toJson() => {
        'title': title,
        'hook': hook,
      };

  factory DocumentaryTitleIdea.fromJson(Map<String, dynamic> json) =>
      DocumentaryTitleIdea(
        title: '${json['title'] ?? ''}'.trim(),
        hook: '${json['hook'] ?? ''}'.trim(),
      );
}

class ContinuityBible {
  final List<String> bullets;

  const ContinuityBible({this.bullets = const []});

  String toPromptDescriptor() {
    final clean = bullets.map((b) => b.trim()).where((b) => b.isNotEmpty).toList();
    if (clean.isEmpty) return '';
    return clean.join(', ');
  }

  Map<String, dynamic> toJson() => {'bullets': bullets};

  factory ContinuityBible.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ContinuityBible();
    return ContinuityBible(
      bullets: [
        for (final item in (json['bullets'] as List? ?? const []))
          if ('$item'.trim().isNotEmpty) '$item'.trim(),
      ],
    );
  }
}

class DocumentaryScene {
  final int sceneNumber; // 1..N
  String timestamp; // e.g. "00:00 - 00:09"
  double startSec;
  double endSec;
  String narrationLine;
  String visualPlan;
  String imagePrompt; // Always strictly English
  DocumentaryMotionPreset motionPreset;
  int seed;
  String? rawImagePath;
  String? upscaled4kImagePath;
  String? renderedClipPath;
  String status; // pending | generating | image_ready | upscaled_4k | clip_ready | error
  String? errorMessage;

  DocumentaryScene({
    required this.sceneNumber,
    required this.timestamp,
    required this.startSec,
    required this.endSec,
    required this.narrationLine,
    required this.visualPlan,
    required this.imagePrompt,
    required this.motionPreset,
    required this.seed,
    this.rawImagePath,
    this.upscaled4kImagePath,
    this.renderedClipPath,
    this.status = 'pending',
    this.errorMessage,
  });

  double get durationSec =>
      math.max<double>(2.0, endSec - startSec).clamp(2.0, 60.0).toDouble();

  String get paddedNum => sceneNumber.toString().padLeft(2, '0');
  String get upscaledFileName => '${paddedNum}_scene_$paddedNum.png';
  String get clipFileName => '${paddedNum}_clip.mp4';
  String? get bestPreviewImagePath => upscaled4kImagePath ?? rawImagePath;

  void updateTiming(double nextStartSec, double nextEndSec) {
    startSec = math.max<double>(0.0, nextStartSec);
    endSec = math.max<double>(startSec + 2.0, nextEndSec);
    timestamp = '${_fmtMmSs(startSec)} - ${_fmtMmSs(endSec)}';
  }

  static String _fmtMmSs(double sec) {
    final s = math.max<double>(0.0, sec).round();
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final rem = (s % 60).toString().padLeft(2, '0');
    return '$m:$rem';
  }

  Map<String, dynamic> toJson() => {
        'sceneNumber': sceneNumber,
        'timestamp': timestamp,
        'startSec': double.parse(startSec.toStringAsFixed(2)),
        'endSec': double.parse(endSec.toStringAsFixed(2)),
        'narrationLine': narrationLine,
        'visualPlan': visualPlan,
        'imagePrompt': imagePrompt,
        'motionPreset': motionPreset.id,
        'seed': seed,
        if (rawImagePath != null) 'rawImagePath': rawImagePath,
        if (upscaled4kImagePath != null)
          'upscaled4kImagePath': upscaled4kImagePath,
        if (renderedClipPath != null) 'renderedClipPath': renderedClipPath,
        'status': status,
        if (errorMessage != null) 'errorMessage': errorMessage,
      };

  factory DocumentaryScene.fromJson(Map<String, dynamic> json, int fallbackNum) {
    final numVal = (json['sceneNumber'] as num?)?.round() ?? fallbackNum;
    final st = (json['startSec'] as num?)?.toDouble() ?? ((numVal - 1) * 9.0);
    final en = (json['endSec'] as num?)?.toDouble() ?? (st + 9.0);
    return DocumentaryScene(
      sceneNumber: numVal,
      timestamp: '${json['timestamp'] ?? '${_fmtMmSs(st)} - ${_fmtMmSs(en)}'}',
      startSec: st,
      endSec: math.max<double>(st + 2.0, en),
      narrationLine: '${json['narrationLine'] ?? ''}'.trim(),
      visualPlan: '${json['visualPlan'] ?? ''}'.trim(),
      imagePrompt: '${json['imagePrompt'] ?? ''}'.trim(),
      motionPreset: json['motionPreset'] != null
          ? DocumentaryMotionPresetMeta.fromId('${json['motionPreset']}')
          : DocumentaryMotionPresetMeta.autoForIndex(numVal - 1),
      seed: (json['seed'] as num?)?.round() ?? (42000 + numVal),
      rawImagePath: json['rawImagePath'] as String?,
      upscaled4kImagePath: json['upscaled4kImagePath'] as String?,
      renderedClipPath: json['renderedClipPath'] as String?,
      status: '${json['status'] ?? 'pending'}',
      errorMessage: json['errorMessage'] as String?,
    );
  }
}

/// Imported SKILL.md / .zip workflow template saved locally as JSON.
class WorkflowSkillTemplate {
  final String id;
  final String name;
  final String description;
  final String lockedVisualStyle;
  final List<String> stepInstructions;
  final List<String> rules;
  final String sourceFileName;
  final String importedAtIso;

  const WorkflowSkillTemplate({
    required this.id,
    required this.name,
    required this.description,
    required this.lockedVisualStyle,
    required this.stepInstructions,
    required this.rules,
    this.sourceFileName = 'SKILL.md',
    this.importedAtIso = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'lockedVisualStyle': lockedVisualStyle,
        'stepInstructions': stepInstructions,
        'rules': rules,
        'sourceFileName': sourceFileName,
        'importedAtIso': importedAtIso,
      };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  factory WorkflowSkillTemplate.fromJson(Map<String, dynamic> json) =>
      WorkflowSkillTemplate(
        id: '${json['id'] ?? 'custom_skill'}',
        name: '${json['name'] ?? 'Imported Skill'}',
        description: '${json['description'] ?? ''}',
        lockedVisualStyle: '${json['lockedVisualStyle'] ?? ''}',
        stepInstructions: [
          for (final s in (json['stepInstructions'] as List? ?? const []))
            if ('$s'.trim().isNotEmpty) '$s'.trim(),
        ],
        rules: [
          for (final r in (json['rules'] as List? ?? const []))
            if ('$r'.trim().isNotEmpty) '$r'.trim(),
        ],
        sourceFileName: '${json['sourceFileName'] ?? 'SKILL.md'}',
        importedAtIso: '${json['importedAtIso'] ?? ''}',
      );

  /// Formats the template for LLM prompts while strictly overriding narration language.
  String toPromptInstructions({required String narrationLanguage}) {
    final b = StringBuffer();
    b.writeln('IMPORTED WORKFLOW SKILL: $name');
    if (description.isNotEmpty) b.writeln('Description: $description');
    b.writeln(
      'MANDATORY LANGUAGE OVERRIDE: Write spoken narration and titles strictly in $narrationLanguage. '
      'Keep ALL visual descriptions, Continuity Bible bullets, and image prompts strictly in English.',
    );
    if (stepInstructions.isNotEmpty) {
      b.writeln('Skill Step Guidelines:');
      for (final s in stepInstructions.take(8)) {
        b.writeln('- $s');
      }
    }
    if (rules.isNotEmpty) {
      b.writeln('Skill Rules:');
      for (final r in rules.take(10)) {
        b.writeln('- $r');
      }
    }
    return b.toString().trimRight();
  }
}

/// Complete state of a 5-step Documentary Studio project.
class DocumentaryProject {
  static const String defaultLockedVisualStyle =
      'Photorealistic historical cinema still, 16:9 widescreen, 35mm anamorphic film lens, '
      'period-authentic architecture, props, and attire, rich textures, shallow depth of field, '
      'subtle atmospheric dust and natural film grain, cinematic documentary realism, '
      'no text, no subtitles, no watermarks.';

  final String id;
  String topic;
  String narrationLanguage; // 'English' (default) | 'Urdu' | 'Custom'
  String customLanguageName;
  double targetDurationMin;
  int sceneCount;
  int baseSeed;
  int currentStep; // 1..5
  List<DocumentaryTitleIdea> titleIdeas;
  String selectedTitle;
  String selectedHook;
  String ttsScript;
  String? voiceoverAudioPath;
  String? backgroundMusicPath;
  ContinuityBible continuityBible;
  String lockedVisualStyle;
  List<DocumentaryScene> scenes;
  String? activeSkillTemplateId;
  DocumentaryOutputResolution outputResolution;
  PollinationsMode pollinationsMode;
  bool autoCropWatermark;
  bool subtleFilmGrain;
  bool useCrossfade;

  DocumentaryProject({
    required this.id,
    this.topic = '',
    this.narrationLanguage = 'English',
    this.customLanguageName = '',
    this.targetDurationMin = 2.0,
    this.sceneCount = 12,
    int? baseSeed,
    this.currentStep = 1,
    List<DocumentaryTitleIdea>? titleIdeas,
    this.selectedTitle = '',
    this.selectedHook = '',
    this.ttsScript = '',
    this.voiceoverAudioPath,
    this.backgroundMusicPath,
    this.continuityBible = const ContinuityBible(),
    this.lockedVisualStyle = defaultLockedVisualStyle,
    List<DocumentaryScene>? scenes,
    this.activeSkillTemplateId,
    this.outputResolution = DocumentaryOutputResolution.hd1080Fast,
    this.pollinationsMode = PollinationsMode.freeClassic,
    this.autoCropWatermark = true,
    this.subtleFilmGrain = true,
    this.useCrossfade = true,
  })  : baseSeed = baseSeed ?? (100000 + (DateTime.now().millisecondsSinceEpoch % 800000)),
        titleIdeas = titleIdeas ?? [],
        scenes = scenes ?? [];

  String get effectiveNarrationLanguage {
    if (narrationLanguage == 'Custom' && customLanguageName.trim().isNotEmpty) {
      return customLanguageName.trim();
    }
    return narrationLanguage == 'Custom' ? 'English' : narrationLanguage;
  }

  int get targetWordCount =>
      (targetDurationMin.clamp(0.5, 30.0).toDouble() * 142.0).round();

  int get recommendedSceneCount =>
      ((targetDurationMin.clamp(0.5, 30.0).toDouble() * 60.0) / 9.0)
          .round()
          .clamp(4, 120)
          .toInt();

  int get scriptWordCount {
    final trimmed = ttsScript.trim();
    if (trimmed.isEmpty) return 0;
    return trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'topic': topic,
        'narrationLanguage': narrationLanguage,
        'customLanguageName': customLanguageName,
        'targetDurationMin': targetDurationMin,
        'sceneCount': sceneCount,
        'baseSeed': baseSeed,
        'currentStep': currentStep,
        'titleIdeas': [for (final t in titleIdeas) t.toJson()],
        'selectedTitle': selectedTitle,
        'selectedHook': selectedHook,
        'ttsScript': ttsScript,
        if (voiceoverAudioPath != null) 'voiceoverAudioPath': voiceoverAudioPath,
        if (backgroundMusicPath != null)
          'backgroundMusicPath': backgroundMusicPath,
        'continuityBible': continuityBible.toJson(),
        'lockedVisualStyle': lockedVisualStyle,
        'scenes': [for (final s in scenes) s.toJson()],
        if (activeSkillTemplateId != null)
          'activeSkillTemplateId': activeSkillTemplateId,
        'outputResolution': outputResolution.id,
        'pollinationsMode': pollinationsMode.id,
        'autoCropWatermark': autoCropWatermark,
        'subtleFilmGrain': subtleFilmGrain,
        'useCrossfade': useCrossfade,
      };
}
