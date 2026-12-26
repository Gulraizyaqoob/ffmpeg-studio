import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path/path.dart' as p;
import '../models/editing_rule_book.dart';
import 'agent_service.dart';
import 'ai_tools_service.dart';
import 'audio_cue_analyzer_service.dart';
import 'ffmpeg_service.dart';
import 'offline_ai_service.dart';
import 'rule_book_service.dart';

/// Modular Specialist Skill template persisted as local JSON under
/// `%LOCALAPPDATA%/FFmpegStudioPro/rule_books/skills/<id>.json`.
class SpecialistSkillProfile {
  final String id;
  final String name;
  final String tagline;
  final String whenToUse;
  final String systemPromptTemplate;
  final List<String> editingChecklist;
  final bool preferLosslessCopy;

  const SpecialistSkillProfile({
    required this.id,
    required this.name,
    required this.tagline,
    required this.whenToUse,
    required this.systemPromptTemplate,
    required this.editingChecklist,
    this.preferLosslessCopy = true,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'tagline': tagline,
        'whenToUse': whenToUse,
        'systemPromptTemplate': systemPromptTemplate,
        'editingChecklist': editingChecklist,
        'preferLosslessCopy': preferLosslessCopy,
      };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  factory SpecialistSkillProfile.fromJson(Map<String, dynamic> json) =>
      SpecialistSkillProfile(
        id: '${json['id'] ?? 'TalkingHeadSkill'}',
        name: '${json['name'] ?? 'Talking Head Skill'}',
        tagline: '${json['tagline'] ?? ''}',
        whenToUse: '${json['whenToUse'] ?? ''}',
        systemPromptTemplate: '${json['systemPromptTemplate'] ?? ''}',
        editingChecklist: [
          for (final item in (json['editingChecklist'] as List? ?? const []))
            '$item',
        ],
        preferLosslessCopy: json['preferLosslessCopy'] is bool
            ? json['preferLosslessCopy'] as bool
            : true,
      );
}

/// Snapshot of active video & timeline metadata inspected by the Manager Agent.
class VideoProjectMetadata {
  final String mediaPath;
  final String clipName;
  final double durationSec;
  final int width;
  final int height;
  final double fps;
  final String aspectRatioMode;
  final int cameraCount;
  final bool hasAudio;
  final int captionCount;
  final String userGoal;

  const VideoProjectMetadata({
    required this.mediaPath,
    required this.clipName,
    required this.durationSec,
    this.width = 1920,
    this.height = 1080,
    this.fps = 30.0,
    this.aspectRatioMode = 'auto',
    this.cameraCount = 1,
    this.hasAudio = true,
    this.captionCount = 0,
    this.userGoal = '',
  });

  bool get isVertical =>
      aspectRatioMode == '9:16' || (height > width && width > 0);

  Map<String, dynamic> toJson() => {
        'clipName': clipName,
        'durationSec': double.parse(durationSec.toStringAsFixed(2)),
        'resolution': '${width}x$height',
        'fps': double.parse(fps.toStringAsFixed(1)),
        'aspectRatioMode': aspectRatioMode,
        'isVertical': isVertical,
        'cameraCount': cameraCount,
        'hasAudio': hasAudio,
        'captionCount': captionCount,
        if (userGoal.isNotEmpty) 'userGoal': userGoal,
      };
}

/// Output of Tier-1 Manager Agent routing (selects Specialist Skill only).
class ManagerRoutingDecision {
  final String selectedSkillId;
  final double confidence;
  final String reason;
  final String llmBackendUsed; // qwen25_local | gemini_cloud | rule_book_override | heuristic_offline

  const ManagerRoutingDecision({
    required this.selectedSkillId,
    required this.confidence,
    required this.reason,
    required this.llmBackendUsed,
  });

  Map<String, dynamic> toJson() => {
        'selectedSkillId': selectedSkillId,
        'confidence': double.parse(confidence.toStringAsFixed(2)),
        'reason': reason,
        'llmBackendUsed': llmBackendUsed,
      };
}

/// A single kept timeline span in the Step-1 JSON Edit Decision List (EDL).
class EdlKeepSegment {
  final int index;
  final double startSec;
  final double endSec;
  final int cameraIndex; // 0 = Host/Main, 1 = Guest, 2 = Wide
  final double speed; // 1.0 = lossless copy eligible
  final String reason;
  final String snapCue; // e.g. "[PAUSE 0.8s]", "[SILENCE 1.5s]", "clip_start"

  const EdlKeepSegment({
    required this.index,
    required this.startSec,
    required this.endSec,
    this.cameraIndex = 0,
    this.speed = 1.0,
    this.reason = '',
    this.snapCue = '',
  });

  double get durationSec => math.max<double>(0.0, endSec - startSec);

  Map<String, dynamic> toJson() => {
        'index': index,
        'startSec': double.parse(startSec.toStringAsFixed(3)),
        'endSec': double.parse(endSec.toStringAsFixed(3)),
        'cameraIndex': cameraIndex,
        'speed': double.parse(speed.toStringAsFixed(2)),
        if (snapCue.isNotEmpty) 'snapCue': snapCue,
        if (reason.isNotEmpty) 'reason': reason,
      };

  factory EdlKeepSegment.fromJson(Map<String, dynamic> json, int fallbackIdx) =>
      EdlKeepSegment(
        index: (json['index'] as num?)?.round() ?? fallbackIdx,
        startSec: (json['startSec'] as num?)?.toDouble() ??
            (json['start'] as num?)?.toDouble() ??
            0.0,
        endSec: (json['endSec'] as num?)?.toDouble() ??
            (json['end'] as num?)?.toDouble() ??
            0.0,
        cameraIndex: ((json['cameraIndex'] as num?)?.round() ?? 0)
            .clamp(0, 3)
            .toInt(),
        speed: ((json['speed'] as num?)?.toDouble() ?? 1.0)
            .clamp(0.5, 2.0)
            .toDouble(),
        reason: '${json['reason'] ?? ''}'.trim(),
        snapCue: '${json['snapCue'] ?? ''}'.trim(),
      );
}

class EdlAudioDirective {
  final bool applyAudioFilters;
  final double targetVoiceDb;
  final double targetMusicDb;
  final double noiseReductionLevel; // Capped by RuleBook.audioRules.maxNoiseReductionLevel
  final bool enableAutoDucking;

  const EdlAudioDirective({
    this.applyAudioFilters = false,
    this.targetVoiceDb = -14.0,
    this.targetMusicDb = -24.0,
    this.noiseReductionLevel = 0.0,
    this.enableAutoDucking = true,
  });

  Map<String, dynamic> toJson() => {
        'applyAudioFilters': applyAudioFilters,
        'targetVoiceDb': double.parse(targetVoiceDb.toStringAsFixed(1)),
        'targetMusicDb': double.parse(targetMusicDb.toStringAsFixed(1)),
        'noiseReductionLevel':
            double.parse(noiseReductionLevel.toStringAsFixed(2)),
        'enableAutoDucking': enableAutoDucking,
      };

  factory EdlAudioDirective.fromJson(
    Map<String, dynamic>? json,
    AudioRuleBookConfig rules,
  ) {
    if (json == null) {
      return EdlAudioDirective(
        applyAudioFilters: false,
        targetVoiceDb: rules.voiceDb,
        targetMusicDb: rules.musicDb,
        noiseReductionLevel: 0.0,
        enableAutoDucking: true,
      );
    }
    final rawNr = (json['noiseReductionLevel'] as num?)?.toDouble() ?? 0.0;
    // Hard-enforce the Rule Book's maxNoiseReductionLevel ceiling!
    final cappedNr =
        rawNr.clamp(0.0, rules.maxNoiseReductionLevel).toDouble();
    return EdlAudioDirective(
      applyAudioFilters: json['applyAudioFilters'] is bool
          ? json['applyAudioFilters'] as bool
          : false,
      targetVoiceDb: ((json['targetVoiceDb'] as num?)?.toDouble() ??
              rules.voiceDb)
          .clamp(-30.0, -6.0)
          .toDouble(),
      targetMusicDb: ((json['targetMusicDb'] as num?)?.toDouble() ??
              rules.musicDb)
          .clamp(-48.0, -8.0)
          .toDouble(),
      noiseReductionLevel: cappedNr,
      enableAutoDucking: json['enableAutoDucking'] is bool
          ? json['enableAutoDucking'] as bool
          : true,
    );
  }
}

class EdlCaptionDirective {
  final String preset;
  final int wordsPerLine;
  final int fontSize;
  final double yPosition;
  final bool isRtl;

  const EdlCaptionDirective({
    required this.preset,
    required this.wordsPerLine,
    required this.fontSize,
    required this.yPosition,
    required this.isRtl,
  });

  Map<String, dynamic> toJson() => {
        'preset': preset,
        'wordsPerLine': wordsPerLine,
        'fontSize': fontSize,
        'yPosition': double.parse(yPosition.toStringAsFixed(2)),
        'isRtl': isRtl,
      };

  factory EdlCaptionDirective.fromRuleBook(CaptionRuleBookConfig c) =>
      EdlCaptionDirective(
        preset: c.preset,
        wordsPerLine: c.wordsPerLine,
        fontSize: c.fontSize,
        yPosition: c.yPosition,
        isRtl: c.isRtl,
      );
}

/// Step-1 output: clean structured JSON Edit Decision List (EDL).
class EditDecisionList {
  final String skillId;
  final String ruleBookId;
  final String ruleBookProfileName;
  final String managerReason;
  final String llmBackendUsed;
  final String summary;
  final double sourceDurationSec;
  final List<EdlKeepSegment> keepSegments;
  final EdlAudioDirective audioDirective;
  final EdlCaptionDirective captionDirective;
  final List<String> ruleCompliance;

  const EditDecisionList({
    required this.skillId,
    required this.ruleBookId,
    required this.ruleBookProfileName,
    required this.managerReason,
    required this.llmBackendUsed,
    required this.summary,
    required this.sourceDurationSec,
    required this.keepSegments,
    required this.audioDirective,
    required this.captionDirective,
    required this.ruleCompliance,
  });

  double get outputDurationSec =>
      keepSegments.fold<double>(0.0, (sum, s) => sum + s.durationSec);

  double get secondsTrimmed =>
      math.max<double>(0.0, sourceDurationSec - outputDurationSec);

  bool get needsVideoReencode =>
      keepSegments.any((s) => (s.speed - 1.0).abs() > 0.02);

  bool get canUsePureLosslessCopy =>
      !needsVideoReencode && !audioDirective.applyAudioFilters;

  bool get canUseLosslessVideoCopy => !needsVideoReencode;

  Map<String, dynamic> toJson() => {
        'version': '1.0',
        'skillId': skillId,
        'ruleBookId': ruleBookId,
        'ruleBookProfileName': ruleBookProfileName,
        'managerReason': managerReason,
        'llmBackendUsed': llmBackendUsed,
        'summary': summary,
        'sourceDurationSec': double.parse(sourceDurationSec.toStringAsFixed(2)),
        'outputDurationSec': double.parse(outputDurationSec.toStringAsFixed(2)),
        'secondsTrimmed': double.parse(secondsTrimmed.toStringAsFixed(2)),
        'executionStrategy': canUsePureLosslessCopy
            ? 'lossless_stream_copy'
            : (canUseLosslessVideoCopy
                ? 'lossless_video_copy_with_audio_master'
                : 'filtered_video_audio_render'),
        'keepSegments': [for (final s in keepSegments) s.toJson()],
        'audioDirective': audioDirective.toJson(),
        'captionDirective': captionDirective.toJson(),
        'ruleCompliance': ruleCompliance,
      };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}

/// One executable local FFmpeg command step translated from an [EditDecisionList].
class EdlFfmpegStep {
  final String description;
  final List<String> args;

  const EdlFfmpegStep({
    required this.description,
    required this.args,
  });

  String get commandPreview =>
      'ffmpeg ${args.map((a) => a.contains(' ') ? '"$a"' : a).join(' ')}';
}

class EdlFfmpegExecutionPlan {
  final String modeLabel;
  final bool usesLosslessCopy;
  final String expectedOutputPath;
  final List<EdlFfmpegStep> steps;

  const EdlFfmpegExecutionPlan({
    required this.modeLabel,
    required this.usesLosslessCopy,
    required this.expectedOutputPath,
    required this.steps,
  });
}

/// 2-Tier Multi-Agent Router (Manager + 4 Modular Specialist Skills) and
/// 2-Step Workflow Engine (Step 1: JSON EDL -> Step 2: Fast Local FFmpeg).
class AgentRouterService {
  static const String kTalkingHeadSkill = 'TalkingHeadSkill';
  static const String kEmotionalReelSkill = 'EmotionalReelSkill';
  static const String kPodcastMultiCamSkill = 'PodcastMultiCamSkill';
  static const String kTextStorySkill = 'TextStorySkill';

  static Process? _activeProc;
  static bool _cancelRequested = false;

  static EditDecisionList? lastGeneratedEdl;
  static ManagerRoutingDecision? lastRoutingDecision;

  static bool get isCancelRequested => _cancelRequested;

  static void cancelActiveTask() {
    _cancelRequested = true;
    try {
      _activeProc?.kill(ProcessSignal.sigkill);
    } catch (_) {}
    _activeProc = null;
  }

  static Directory get _skillsDirectory {
    final dir = Directory(p.join(RuleBookService.ruleBooksDirectory.path, 'skills'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// Loads modular Specialist Skill JSON templates (auto-seeding defaults on disk).
  static List<SpecialistSkillProfile> loadSpecialistSkills() {
    final dir = _skillsDirectory;
    final defaults = _defaultSpecialistSkills();
    final loaded = <SpecialistSkillProfile>[];

    for (final def in defaults) {
      final f = File(p.join(dir.path, '${def.id}.json'));
      if (!f.existsSync()) {
        try {
          f.writeAsStringSync(def.toPrettyJson(), encoding: utf8);
        } catch (_) {}
        loaded.add(def);
      } else {
        try {
          final decoded = jsonDecode(f.readAsStringSync(encoding: utf8));
          if (decoded is Map) {
            loaded.add(
              SpecialistSkillProfile.fromJson(
                Map<String, dynamic>.from(decoded),
              ),
            );
            continue;
          }
        } catch (_) {}
        loaded.add(def);
      }
    }
    return loaded;
  }

  static SpecialistSkillProfile skillById(String id) {
    final all = loadSpecialistSkills();
    return all.firstWhere(
      (s) => s.id == id,
      orElse: () => all.first,
    );
  }

  static List<SpecialistSkillProfile> _defaultSpecialistSkills() => const [
        SpecialistSkillProfile(
          id: kTalkingHeadSkill,
          name: 'Talking Head Specialist',
          tagline: 'Clean YouTube, tutorial & commentary editing with breath-safe cuts',
          whenToUse:
              'Single speaker addressing camera, educational explainers, reviews, vlogs, or horizontal commentary.',
          systemPromptTemplate:
              'You are the TalkingHeadSkill Specialist Editor. Produce a tight, natural JSON Edit Decision List (EDL) for a single-speaker video. Trim dead-air [SILENCE] longer than the Rule Book maxPauseSec, snap EVERY cut to [PAUSE] or [SILENCE] midpoints (never mid-word or mid-[BREATH]), and prefer lossless stream copy unless audio filters are needed.',
          editingChecklist: [
            'Trim dead air beyond Rule Book maxPauseSec',
            'Snap cuts to [PAUSE]/[SILENCE] midpoints — never clip [BREATH]',
            'Prefer lossless `-c copy` for pure cut assembly',
            'Honor Rule Book voiceDb & maxNoiseReductionLevel',
          ],
          preferLosslessCopy: true,
        ),
        SpecialistSkillProfile(
          id: kEmotionalReelSkill,
          name: 'Emotional Reel Specialist',
          tagline: 'Cinematic storytelling & Islamic/inspirational reels preserving dramatic pauses',
          whenToUse:
              'Reflective storytelling, emotional monologues, spiritual/Islamic reminders, poetic or cinematic vertical reels.',
          systemPromptTemplate:
              'You are the EmotionalReelSkill Specialist Editor. Produce a cinematic JSON Edit Decision List (EDL) that PRESERVES dramatic [PAUSE] and [BREATH] beats. Only trim extreme awkward dead air (> maxPauseSec) or clear mistakes. Maintain warm vocal presence and never apply harsh rapid jump-cuts.',
          editingChecklist: [
            'Preserve emotional [PAUSE] & [BREATH] beats',
            'Only trim extreme dead air beyond Rule Book maxPauseSec',
            'Keep voice warm; strictly obey low maxNoiseReductionLevel',
            'Maintain cinematic flow & lossless video copy',
          ],
          preferLosslessCopy: true,
        ),
        SpecialistSkillProfile(
          id: kPodcastMultiCamSkill,
          name: 'Podcast Multi-Cam Specialist',
          tagline: '2-4 camera interview switching balancing Host, Guest & Wide ratios',
          whenToUse:
              'Multi-camera interviews, 2+ speaker podcasts, conversations with [LAUGHTER] cues and reaction shots.',
          systemPromptTemplate:
              'You are the PodcastMultiCamSkill Specialist Editor. Produce a JSON Edit Decision List (EDL) assigning cameraIndex (0=Host, 1=Guest, 2=Wide) across segments according to the Rule Book multiCamRules (hostRatio, guestRatio, wideShotRatio). Switch cameras on speaker turn-taking [PAUSE] or [LAUGHTER] cues and hold shots >= 2.5s.',
          editingChecklist: [
            'Honor Rule Book hostRatio / guestRatio / wideShotRatio',
            'Cut camera angles on [PAUSE] or [LAUGHTER] cues',
            'Hold camera shots >= 2.5s to prevent rapid ping-pong',
            'Remove long awkward silences while preserving conversational timing',
          ],
          preferLosslessCopy: true,
        ),
        SpecialistSkillProfile(
          id: kTextStorySkill,
          name: 'Text Story & Viral Shorts Specialist',
          tagline: 'High-retention 9:16 short-form rhythm with zero dead air & bold captions',
          whenToUse:
              'Fast-paced vertical 9:16 Shorts/TikTok/Reels, text stories, narration-driven viral hooks, punchy listicles.',
          systemPromptTemplate:
              'You are the TextStorySkill Specialist Editor. Produce a high-retention JSON Edit Decision List (EDL) for short-form storytelling. Remove all [SILENCE] and pauses longer than Rule Book maxPauseSec with a tiny 40ms safety buffer before words, keep hook energy high, and set bold short-line caption directives.',
          editingChecklist: [
            'Eliminate dead air beyond Rule Book maxPauseSec',
            'Keep 40ms consonant safety margin before speech starts',
            'Optimize for punchy vertical retention & bold captions',
            'Use fast lossless `-c copy` cuts whenever speed is 1.0x',
          ],
          preferLosslessCopy: true,
        ),
      ];

  // ===========================================================================
  // INTERNAL LLM HELPER: Supports Local Qwen 2.5 (llama.cpp) + Gemini Cloud
  // ===========================================================================
  static Future<({String? text, String backend})> _queryAvailableLlm({
    required String systemPrompt,
    required String userPrompt,
    int maxTokens = 900,
    bool preferLocalQwen = true,
    void Function(String msg, double progress)? onProgress,
  }) async {
    // 1. Local Qwen 2.5 3B Instruct (Offline via llama.cpp) if installed & preferred
    if (preferLocalQwen && OfflineAiService.isLocalLlmReady) {
      final localOut = await OfflineAiService.runLocalQwenPrompt(
        systemPrompt: systemPrompt,
        userPrompt: userPrompt,
        maxTokens: maxTokens,
        onProgress: onProgress,
      );
      if (localOut != null && localOut.trim().isNotEmpty) {
        return (text: localOut.trim(), backend: 'qwen25_local');
      }
    }

    // 2. Cloud Gemini fallback (uses existing AiToolsService.agentGemini)
    if (AiToolsService.geminiApiKey.trim().isNotEmpty) {
      try {
        onProgress?.call('AI Agent (Gemini): Reasoning with Rule Book...', 0.35);
        final raw = await AiToolsService.agentGemini({
          'systemInstruction': {
            'parts': [
              {'text': systemPrompt}
            ]
          },
          'contents': [
            {
              'role': 'user',
              'parts': [
                {'text': userPrompt}
              ]
            }
          ],
          'generationConfig': {
            'responseMimeType': 'application/json',
            'temperature': 0.15,
          },
        });
        if (raw.trim().isNotEmpty) {
          return (text: raw.trim(), backend: 'gemini_cloud');
        }
      } catch (_) {}
    }

    // 3. Secondary check: Local Qwen 2.5 if Gemini was preferred first but absent
    if (!preferLocalQwen && OfflineAiService.isLocalLlmReady) {
      final localOut = await OfflineAiService.runLocalQwenPrompt(
        systemPrompt: systemPrompt,
        userPrompt: userPrompt,
        maxTokens: maxTokens,
        onProgress: onProgress,
      );
      if (localOut != null && localOut.trim().isNotEmpty) {
        return (text: localOut.trim(), backend: 'qwen25_local');
      }
    }

    return (text: null, backend: 'heuristic_offline');
  }

  // ===========================================================================
  // TIER 1: MANAGER AGENT (Selects Specialist Skill — Never Does Low-Level Edits)
  // ===========================================================================
  static Future<ManagerRoutingDecision> routeToSpecialist({
    required VideoProjectMetadata metadata,
    required EditingRuleBook ruleBook,
    EnrichedTranscript? enrichedTranscript,
    bool preferLocalQwen = true,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final skills = loadSpecialistSkills();
    final validIds = {for (final s in skills) s.id};

    // Respect explicit channel Rule Book skill lock when set (not 'auto')
    if (ruleBook.preferredSkillId != 'auto' &&
        validIds.contains(ruleBook.preferredSkillId)) {
      final decision = ManagerRoutingDecision(
        selectedSkillId: ruleBook.preferredSkillId,
        confidence: 1.0,
        reason:
            'Active Rule Book "${ruleBook.profileName}" specifies ${ruleBook.preferredSkillId}.',
        llmBackendUsed: 'rule_book_override',
      );
      lastRoutingDecision = decision;
      return decision;
    }

    onProgress?.call('Manager Agent: Inspecting transcript, metadata & Rule Book...', 0.15);

    final skillMenu = skills
        .map((s) => '- ${s.id}: ${s.tagline} (Best when: ${s.whenToUse})')
        .join('\n');

    final transcriptPreview = enrichedTranscript != null
        ? enrichedTranscript.toAgentPromptText(maxSegments: 35)
        : 'No transcript yet (captionCount=${metadata.captionCount}).';

    const managerSystem =
        'You are the Tier-1 Manager Agent inside FFmpeg Studio. '
        'Your ONLY job is to inspect the video metadata, Enriched Transcript cues, and active Rule Book, '
        'and select the SINGLE best Specialist Skill ID. Do NOT output FFmpeg commands or cuts. '
        'Return ONLY a valid JSON object: {"selectedSkillId":"TalkingHeadSkill|EmotionalReelSkill|PodcastMultiCamSkill|TextStorySkill","confidence":0.92,"reason":"1 concise sentence explaining why"}';

    final managerUser = '''
AVAILABLE SPECIALIST SKILLS:
$skillMenu

VIDEO METADATA:
${jsonEncode(metadata.toJson())}

${ruleBook.toPromptBlock()}

ENRICHED TRANSCRIPT PREVIEW:
$transcriptPreview''';

    final llm = await _queryAvailableLlm(
      systemPrompt: managerSystem,
      userPrompt: managerUser,
      maxTokens: 220,
      preferLocalQwen: preferLocalQwen,
      onProgress: onProgress,
    );

    if (llm.text != null) {
      final parsed = AgentJson.decodeMap(llm.text!);
      final chosen = '${parsed['selectedSkillId'] ?? ''}'.trim();
      if (validIds.contains(chosen)) {
        final conf = ((parsed['confidence'] as num?)?.toDouble() ?? 0.88)
            .clamp(0.1, 1.0)
            .toDouble();
        final reason = '${parsed['reason'] ?? ''}'.trim();
        final decision = ManagerRoutingDecision(
          selectedSkillId: chosen,
          confidence: conf,
          reason: reason.isNotEmpty
              ? reason
              : 'Manager Agent routed to $chosen based on transcript cues and Rule Book.',
          llmBackendUsed: llm.backend,
        );
        lastRoutingDecision = decision;
        return decision;
      }
    }

    // Deterministic offline heuristic Manager routing (instant, zero latency!)
    final decision = _heuristicManagerRoute(
      metadata: metadata,
      ruleBook: ruleBook,
      enrichedTranscript: enrichedTranscript,
    );
    lastRoutingDecision = decision;
    return decision;
  }

  static ManagerRoutingDecision _heuristicManagerRoute({
    required VideoProjectMetadata metadata,
    required EditingRuleBook ruleBook,
    EnrichedTranscript? enrichedTranscript,
  }) {
    final goal = metadata.userGoal.toLowerCase();
    final hasLaughter =
        (enrichedTranscript?.cues.any((c) => c.type == AudioCueType.laughter) ??
            false);

    if (metadata.cameraCount >= 2 ||
        goal.contains('podcast') ||
        goal.contains('interview') ||
        goal.contains('multicam') ||
        hasLaughter) {
      return const ManagerRoutingDecision(
        selectedSkillId: kPodcastMultiCamSkill,
        confidence: 0.91,
        reason:
            'Multi-camera setup or conversational cues detected; routed to PodcastMultiCamSkill.',
        llmBackendUsed: 'heuristic_offline',
      );
    }

    if (ruleBook.pacingRules.energyProfile == 'cinematic' ||
        ruleBook.pacingRules.energyProfile == 'calm' ||
        !ruleBook.pacingRules.jumpCutDeadAir ||
        goal.contains('emotion') ||
        goal.contains('islamic') ||
        goal.contains('quran') ||
        goal.contains('cinematic')) {
      return const ManagerRoutingDecision(
        selectedSkillId: kEmotionalReelSkill,
        confidence: 0.89,
        reason:
            'Cinematic/calm pacing and breath-preservation rules match EmotionalReelSkill.',
        llmBackendUsed: 'heuristic_offline',
      );
    }

    if ((metadata.isVertical && metadata.durationSec <= 90.0) ||
        ruleBook.pacingRules.energyProfile == 'punchy' ||
        goal.contains('short') ||
        goal.contains('story') ||
        goal.contains('tiktok') ||
        goal.contains('viral')) {
      return const ManagerRoutingDecision(
        selectedSkillId: kTextStorySkill,
        confidence: 0.87,
        reason:
            'Vertical short-form dimensions or punchy retention pacing match TextStorySkill.',
        llmBackendUsed: 'heuristic_offline',
      );
    }

    return const ManagerRoutingDecision(
      selectedSkillId: kTalkingHeadSkill,
      confidence: 0.86,
      reason:
          'Single-camera spoken video with conversational Rule Book fits TalkingHeadSkill.',
      llmBackendUsed: 'heuristic_offline',
    );
  }

  // ===========================================================================
  // TIER 2 (STEP 1): SPECIALIST AGENT -> CLEAN JSON EDIT DECISION LIST (EDL)
  // ===========================================================================
  static Future<EditDecisionList> generateEditDecisionList({
    required VideoProjectMetadata metadata,
    required EditingRuleBook ruleBook,
    EnrichedTranscript? enrichedTranscript,
    String? forceSkillId,
    bool applyAudioMastering = false,
    bool preferLocalQwen = true,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;

    // 1. Tier-1 Manager Agent selects Specialist Skill
    final routing = (forceSkillId != null && forceSkillId.isNotEmpty)
        ? ManagerRoutingDecision(
            selectedSkillId: forceSkillId,
            confidence: 1.0,
            reason: 'User manually selected $forceSkillId.',
            llmBackendUsed: 'manual_override',
          )
        : await routeToSpecialist(
            metadata: metadata,
            ruleBook: ruleBook,
            enrichedTranscript: enrichedTranscript,
            preferLocalQwen: preferLocalQwen,
            onProgress: onProgress,
          );
    lastRoutingDecision = routing;

    final skill = skillById(routing.selectedSkillId);
    onProgress?.call(
      'Step 1/2 (${skill.name}): Planning JSON Edit Decision List...',
      0.45,
    );

    // 2. Build deterministic baseline segments directly from FFmpeg Audio Cues & Rule Book
    final baselineSegments = _buildRuleCompliantBaselineSegments(
      durationSec: metadata.durationSec,
      ruleBook: ruleBook,
      skill: skill,
      enrichedTranscript: enrichedTranscript,
      cameraCount: metadata.cameraCount,
    );

    final transcriptText = enrichedTranscript != null
        ? enrichedTranscript.toAgentPromptText(maxSegments: 100)
        : 'No speech transcript provided (duration ${metadata.durationSec.toStringAsFixed(2)}s).';

    final specialistSystem = '''
${skill.systemPromptTemplate}

CHECKLIST:
${skill.editingChecklist.map((e) => '- $e').join('\n')}

OUTPUT FORMAT (STRICT JSON ONLY — NO MARKDOWN, NO FFMPEG COMMANDS):
{
  "summary": "1-2 sentence edit summary",
  "keepSegments": [
    {"index": 0, "startSec": 0.0, "endSec": 4.82, "cameraIndex": 0, "speed": 1.0, "snapCue": "[PAUSE 0.8s]", "reason": "Clean intro before dead air"}
  ],
  "audioDirective": {
    "applyAudioFilters": false,
    "targetVoiceDb": ${ruleBook.audioRules.voiceDb.toStringAsFixed(1)},
    "targetMusicDb": ${ruleBook.audioRules.musicDb.toStringAsFixed(1)},
    "noiseReductionLevel": 0.0,
    "enableAutoDucking": true
  },
  "ruleCompliance": ["Cited rule from Rule Book and how it was respected"]
}
RULES:
- Every startSec/endSec MUST stay within 0.0 .. ${metadata.durationSec.toStringAsFixed(2)}.
- Keep segments strictly chronological and non-overlapping.
- Keep speed at 1.0 unless speed ramp is explicitly requested (keeps lossless `-c copy` fast!).
- NEVER exceed maxNoiseReductionLevel=${ruleBook.audioRules.maxNoiseReductionLevel.toStringAsFixed(2)}.''';

    final specialistUser = '''
${ruleBook.toPromptBlock()}

VIDEO METADATA:
${jsonEncode(metadata.toJson())}

ENRICHED TRANSCRIPT WITH AUDIO CUES:
$transcriptText

SUGGESTED CUE-ALIGNED BASELINE SEGMENTS (refine or adopt):
${jsonEncode([for (final s in baselineSegments.take(40)) s.toJson()])}''';

    final llm = await _queryAvailableLlm(
      systemPrompt: specialistSystem,
      userPrompt: specialistUser,
      maxTokens: 1100,
      preferLocalQwen: preferLocalQwen,
      onProgress: onProgress,
    );

    List<EdlKeepSegment> finalSegments = baselineSegments;
    String summary =
        '${skill.name} planned ${baselineSegments.length} clean cue-aligned segment(s) under "${ruleBook.profileName}".';
    EdlAudioDirective audioDir = EdlAudioDirective(
      applyAudioFilters: applyAudioMastering,
      targetVoiceDb: ruleBook.audioRules.voiceDb,
      targetMusicDb: ruleBook.audioRules.musicDb,
      noiseReductionLevel:
          applyAudioMastering ? ruleBook.audioRules.maxNoiseReductionLevel : 0.0,
      enableAutoDucking: true,
    );
    List<String> compliance = _defaultRuleCompliance(ruleBook, skill);

    if (llm.text != null) {
      final parsed = AgentJson.decodeMap(llm.text!);
      final rawSegs = parsed['keepSegments'] as List?;
      if (rawSegs != null && rawSegs.isNotEmpty) {
        final sanitized = _sanitizeEdlSegments(
          rawSegs,
          metadata.durationSec,
        );
        if (sanitized.isNotEmpty) {
          finalSegments = sanitized;
        }
      }
      if (parsed['summary'] is String &&
          (parsed['summary'] as String).trim().isNotEmpty) {
        summary = (parsed['summary'] as String).trim();
      }
      if (parsed['audioDirective'] is Map) {
        final fromLlm = EdlAudioDirective.fromJson(
          Map<String, dynamic>.from(parsed['audioDirective'] as Map),
          ruleBook.audioRules,
        );
        audioDir = EdlAudioDirective(
          applyAudioFilters: applyAudioMastering || fromLlm.applyAudioFilters,
          targetVoiceDb: fromLlm.targetVoiceDb,
          targetMusicDb: fromLlm.targetMusicDb,
          noiseReductionLevel: applyAudioMastering
              ? math.min<double>(
                  ruleBook.audioRules.maxNoiseReductionLevel,
                  math.max<double>(0.15, fromLlm.noiseReductionLevel),
                )
              : fromLlm.noiseReductionLevel,
          enableAutoDucking: fromLlm.enableAutoDucking,
        );
      }
      final rawComp = parsed['ruleCompliance'] as List?;
      if (rawComp != null && rawComp.isNotEmpty) {
        compliance = [
          for (final c in rawComp)
            if ('$c'.trim().isNotEmpty) '$c'.trim(),
        ];
      }
    }

    final edl = EditDecisionList(
      skillId: skill.id,
      ruleBookId: ruleBook.id,
      ruleBookProfileName: ruleBook.profileName,
      managerReason: routing.reason,
      llmBackendUsed: llm.backend,
      summary: summary,
      sourceDurationSec: metadata.durationSec,
      keepSegments: finalSegments,
      audioDirective: audioDir,
      captionDirective: EdlCaptionDirective.fromRuleBook(ruleBook.captionStyle),
      ruleCompliance: compliance,
    );
    lastGeneratedEdl = edl;

    onProgress?.call(
      'Step 1/2 Complete: JSON EDL ready (${edl.keepSegments.length} segments, ${edl.secondsTrimmed.toStringAsFixed(1)}s trimmed).',
      0.95,
    );
    return edl;
  }

  static List<EdlKeepSegment> _buildRuleCompliantBaselineSegments({
    required double durationSec,
    required EditingRuleBook ruleBook,
    required SpecialistSkillProfile skill,
    required EnrichedTranscript? enrichedTranscript,
    required int cameraCount,
  }) {
    final safeDur = math.max<double>(0.5, durationSec);
    final jumpCut = ruleBook.pacingRules.jumpCutDeadAir &&
        skill.id != kEmotionalReelSkill;
    final maxPauseSec = ruleBook.pacingRules.maxPauseSec;
    final preserveBreaths = ruleBook.pacingRules.preserveNaturalBreaths;
    final padSec = preserveBreaths ? 0.12 : 0.04;

    // Collect trimmable dead-air spans from EnrichedTranscript cues
    final trimSpans = <({double start, double end, String cueTag})>[];
    if (jumpCut && enrichedTranscript != null && enrichedTranscript.cues.isNotEmpty) {
      for (final cue in enrichedTranscript.cues) {
        if (cue.type == AudioCueType.breath && preserveBreaths) continue;
        if (cue.type != AudioCueType.silence && cue.type != AudioCueType.pause) {
          continue;
        }
        if (cue.durationSec <= maxPauseSec) continue;
        final cutStart = (cue.startSec + padSec).clamp(0.0, safeDur).toDouble();
        final cutEnd = (cue.endSec - padSec).clamp(cutStart, safeDur).toDouble();
        if (cutEnd - cutStart >= 0.20) {
          trimSpans.add((start: cutStart, end: cutEnd, cueTag: cue.inlineTag));
        }
      }
    }

    final keep = <EdlKeepSegment>[];
    final normCam = ruleBook.multiCamRules.normalized();
    int pickCamera(int segIndex) {
      if (skill.id != kPodcastMultiCamSkill || cameraCount < 2) return 0;
      final cycle = (segIndex % 10) / 10.0;
      if (cycle < normCam.hostRatio) return 0;
      if (cycle < normCam.hostRatio + normCam.guestRatio) return 1;
      return cameraCount >= 3 ? 2 : 0;
    }

    if (trimSpans.isEmpty) {
      keep.add(EdlKeepSegment(
        index: 0,
        startSec: 0.0,
        endSec: safeDur,
        cameraIndex: 0,
        speed: 1.0,
        snapCue: 'full_clip',
        reason: preserveBreaths
            ? 'No excessive dead air exceeding ${maxPauseSec.toStringAsFixed(2)}s; preserving natural pauses & breaths.'
            : 'Keeping full clean clip.',
      ));
      return keep;
    }

    double cursor = 0.0;
    int idx = 0;
    for (final span in trimSpans) {
      if (span.start - cursor >= 0.25) {
        keep.add(EdlKeepSegment(
          index: idx,
          startSec: cursor,
          endSec: span.start,
          cameraIndex: pickCamera(idx),
          speed: 1.0,
          snapCue: span.cueTag,
          reason: 'Cut aligned cleanly at ${span.cueTag} boundary',
        ));
        idx++;
      }
      cursor = math.max<double>(cursor, span.end);
    }
    if (safeDur - cursor >= 0.25) {
      keep.add(EdlKeepSegment(
        index: idx,
        startSec: cursor,
        endSec: safeDur,
        cameraIndex: pickCamera(idx),
        speed: 1.0,
        snapCue: 'clip_end',
        reason: 'Final clean segment to end of clip',
      ));
    }
    return keep.isNotEmpty
        ? keep
        : [
            EdlKeepSegment(
              index: 0,
              startSec: 0.0,
              endSec: safeDur,
              reason: 'Fallback full clip segment',
            ),
          ];
  }

  static List<EdlKeepSegment> _sanitizeEdlSegments(
    List<dynamic> rawList,
    double totalDurSec,
  ) {
    final safeDur = math.max<double>(0.5, totalDurSec);
    final parsed = <EdlKeepSegment>[];
    for (int i = 0; i < rawList.length; i++) {
      final item = rawList[i];
      if (item is! Map) continue;
      final seg = EdlKeepSegment.fromJson(Map<String, dynamic>.from(item), i);
      final s = seg.startSec.clamp(0.0, safeDur).toDouble();
      final e = seg.endSec.clamp(s, safeDur).toDouble();
      if (e - s < 0.15) continue;
      parsed.add(EdlKeepSegment(
        index: parsed.length,
        startSec: s,
        endSec: e,
        cameraIndex: seg.cameraIndex,
        speed: seg.speed,
        reason: seg.reason,
        snapCue: seg.snapCue,
      ));
    }
    parsed.sort((a, b) => a.startSec.compareTo(b.startSec));

    // Remove overlaps strictly while keeping chronological order
    final clean = <EdlKeepSegment>[];
    double prevEnd = 0.0;
    for (final seg in parsed) {
      final start = math.max<double>(prevEnd, seg.startSec);
      if (seg.endSec - start < 0.15) continue;
      clean.add(EdlKeepSegment(
        index: clean.length,
        startSec: start,
        endSec: seg.endSec,
        cameraIndex: seg.cameraIndex,
        speed: seg.speed,
        reason: seg.reason,
        snapCue: seg.snapCue,
      ));
      prevEnd = seg.endSec;
    }
    return clean;
  }

  static List<String> _defaultRuleCompliance(
    EditingRuleBook book,
    SpecialistSkillProfile skill,
  ) {
    final list = <String>[
      'Skill "${skill.id}" selected for "${book.profileName}"',
      'Audio ceiling enforced: voice=${book.audioRules.voiceDb.toStringAsFixed(1)}dB, maxNR=${(book.audioRules.maxNoiseReductionLevel * 100).round()}%',
      'Pacing respected: maxPause=${book.pacingRules.maxPauseSec.toStringAsFixed(2)}s, preserveBreaths=${book.pacingRules.preserveNaturalBreaths}',
    ];
    for (final r in book.customRules.take(3)) {
      if (r.rule.isNotEmpty) {
        list.add('${r.rule} (Why: ${r.reason})');
      }
    }
    return list;
  }

  // ===========================================================================
  // STEP 2: TRANSLATE JSON EDL -> FAST LOCAL FFMPEG COMMANDS (PREFERRING -c copy)
  // ===========================================================================
  static String _buildRuleBookAudioFilterChain(EdlAudioDirective dir) {
    final parts = <String>['highpass=f=75'];
    if (dir.noiseReductionLevel >= 0.05) {
      // Map 0.05..1.0 to gentle-to-strong afftdn noise reduction (6..26 dB)
      final nrDb = (6.0 + dir.noiseReductionLevel * 20.0)
          .clamp(6.0, 26.0)
          .toStringAsFixed(1);
      parts.add('afftdn=nr=$nrDb:nf=-28');
    }
    final targetI = dir.targetVoiceDb.clamp(-24.0, -8.0).toStringAsFixed(1);
    parts.add('loudnorm=I=$targetI:TP=-1.5:LRA=11');
    return parts.join(',');
  }

  /// Translates [edl] into inspectable local FFmpeg commands BEFORE running them.
  static EdlFfmpegExecutionPlan buildFfmpegCommandPlan({
    required EditDecisionList edl,
    required String inputPath,
    bool forceLosslessCopy = false,
  }) {
    final outDir = FFmpegService.customOutputDir ?? p.dirname(inputPath);
    final base = p.basenameWithoutExtension(inputPath);
    final suffix = '_edl_${edl.skillId.toLowerCase()}';
    final outPath = FFmpegService.uniqueOutputPath(
      p.join(outDir, '$base$suffix.mp4'),
      avoidOverwrite: true,
    );

    final segs = edl.keepSegments;
    final pureLossless = forceLosslessCopy || edl.canUsePureLosslessCopy;
    final losslessVideoOnly = !pureLossless && edl.canUseLosslessVideoCopy;
    final steps = <EdlFfmpegStep>[];

    if (segs.length <= 1) {
      final s = segs.isNotEmpty ? segs.first.startSec : 0.0;
      final e = segs.isNotEmpty ? segs.first.endSec : edl.sourceDurationSec;
      if (pureLossless) {
        steps.add(EdlFfmpegStep(
          description: 'Single-pass lossless stream copy (-c copy)',
          args: [
            '-y',
            '-ss',
            s.toStringAsFixed(3),
            '-to',
            e.toStringAsFixed(3),
            '-i',
            inputPath,
            '-c',
            'copy',
            '-avoid_negative_ts',
            'make_zero',
            '-movflags',
            '+faststart',
            outPath,
          ],
        ));
      } else if (losslessVideoOnly) {
        final af = _buildRuleBookAudioFilterChain(edl.audioDirective);
        steps.add(EdlFfmpegStep(
          description: 'Lossless video copy (-c:v copy) + Rule Book audio mastering',
          args: [
            '-y',
            '-ss',
            s.toStringAsFixed(3),
            '-to',
            e.toStringAsFixed(3),
            '-i',
            inputPath,
            '-c:v',
            'copy',
            '-af',
            af,
            '-c:a',
            'aac',
            '-b:a',
            '256k',
            '-movflags',
            '+faststart',
            outPath,
          ],
        ));
      } else {
        final sp = segs.first.speed;
        final af =
            '${FFmpegService.buildAtempoFilterChain(sp)},${_buildRuleBookAudioFilterChain(edl.audioDirective)}';
        steps.add(EdlFfmpegStep(
          description: 'Filtered speed + Rule Book audio render',
          args: [
            '-y',
            '-ss',
            s.toStringAsFixed(3),
            '-to',
            e.toStringAsFixed(3),
            '-i',
            inputPath,
            '-vf',
            'setpts=${(1.0 / sp).toStringAsFixed(4)}*PTS,fps=30',
            '-af',
            af,
            '-c:v',
            'libx264',
            '-preset',
            'veryfast',
            '-crf',
            '19',
            '-pix_fmt',
            'yuv420p',
            '-c:a',
            'aac',
            '-b:a',
            '256k',
            '-movflags',
            '+faststart',
            outPath,
          ],
        ));
      }
    } else if (pureLossless) {
      for (int i = 0; i < segs.length; i++) {
        final seg = segs[i];
        steps.add(EdlFfmpegStep(
          description:
              'Lossless cut segment #${i + 1} (${seg.startSec.toStringAsFixed(2)}s..${seg.endSec.toStringAsFixed(2)}s)',
          args: [
            '-y',
            '-ss',
            seg.startSec.toStringAsFixed(3),
            '-to',
            seg.endSec.toStringAsFixed(3),
            '-i',
            inputPath,
            '-c',
            'copy',
            '-avoid_negative_ts',
            'make_zero',
            'seg_$i.mp4',
          ],
        ));
      }
      steps.add(EdlFfmpegStep(
        description: 'Lossless concat demuxer join (-c copy)',
        args: [
          '-y',
          '-f',
          'concat',
          '-safe',
          '0',
          '-i',
          'concat_list.txt',
          '-c',
          'copy',
          '-movflags',
          '+faststart',
          outPath,
        ],
      ));
    } else {
      final af = edl.audioDirective.applyAudioFilters
          ? _buildRuleBookAudioFilterChain(edl.audioDirective)
          : '';
      steps.add(EdlFfmpegStep(
        description:
            'Multi-segment EDL concat (${segs.length} segments)${af.isNotEmpty ? ' + Rule Book Audio Master' : ''}',
        args: [
          '-y',
          '-i',
          inputPath,
          '-filter_complex',
          '<trim+concat ${segs.length} segments${af.isNotEmpty ? ' + $af' : ''}>',
          '-c:v',
          'libx264',
          '-preset',
          'veryfast',
          '-crf',
          '19',
          '-c:a',
          'aac',
          '-b:a',
          '256k',
          outPath,
        ],
      ));
    }

    return EdlFfmpegExecutionPlan(
      modeLabel: pureLossless
          ? 'Lossless Stream Copy (-c copy)'
          : (losslessVideoOnly
              ? 'Lossless Video Copy (-c:v copy) + Audio Mastering'
              : 'Filtered Multi-Segment Render'),
      usesLosslessCopy: pureLossless || losslessVideoOnly,
      expectedOutputPath: outPath,
      steps: steps,
    );
  }

  /// Executes Step 2 of the workflow: runs the fast local FFmpeg pipeline from [edl].
  static Future<({String outputPath, String modeUsed})> executeEdl({
    required EditDecisionList edl,
    required String inputPath,
    bool forceLosslessCopy = false,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final plan = buildFfmpegCommandPlan(
      edl: edl,
      inputPath: inputPath,
      forceLosslessCopy: forceLosslessCopy,
    );
    final outPath = plan.expectedOutputPath;
    final segs = edl.keepSegments;
    if (segs.isEmpty) {
      throw Exception('EDL contains no kept segments.');
    }

    final pureLossless = forceLosslessCopy || edl.canUsePureLosslessCopy;
    final losslessVideoOnly = !pureLossless && edl.canUseLosslessVideoCopy;

    onProgress?.call('Step 2/2: Executing ${plan.modeLabel}...', 0.12);

    // Fast Path 1: Single segment (pure `-c copy` OR `-c:v copy` + audio master)
    if (segs.length == 1) {
      await _runFfmpegArgs(plan.steps.first.args);
      if (!File(outPath).existsSync()) {
        throw Exception('EDL FFmpeg render failed to create output file.');
      }
      onProgress?.call('EDL Rendered (${plan.modeLabel}): ${p.basename(outPath)}', 1.0);
      return (outputPath: outPath, modeUsed: plan.modeLabel);
    }

    // Fast Path 2: Multi-segment Pure Lossless Stream Copy (`-c copy` + concat demuxer)
    if (pureLossless) {
      final tempDir = await Directory.systemTemp.createTemp('ff_edl_copy_');
      try {
        final listBuf = StringBuffer();
        for (int i = 0; i < segs.length; i++) {
          if (_cancelRequested) throw Exception('Cancelled');
          final seg = segs[i];
          final segPath = p.join(tempDir.path, 'seg_$i.mp4');
          onProgress?.call(
            'Lossless cut segment ${i + 1}/${segs.length} (-c copy)...',
            (0.15 + (i / segs.length) * 0.65).clamp(0.15, 0.80).toDouble(),
          );
          await _runFfmpegArgs([
            '-y',
            '-ss',
            seg.startSec.toStringAsFixed(3),
            '-to',
            seg.endSec.toStringAsFixed(3),
            '-i',
            inputPath,
            '-c',
            'copy',
            '-avoid_negative_ts',
            'make_zero',
            segPath,
          ]);
          final esc = segPath.replaceAll('\\', '/').replaceAll("'", "'\\''");
          listBuf.writeln("file '$esc'");
        }

        final listFile = File(p.join(tempDir.path, 'concat_list.txt'));
        await listFile.writeAsString(listBuf.toString(), encoding: utf8);
        onProgress?.call('Joining ${segs.length} lossless segments (-c copy)...', 0.86);
        await _runFfmpegArgs([
          '-y',
          '-f',
          'concat',
          '-safe',
          '0',
          '-i',
          listFile.path,
          '-c',
          'copy',
          '-movflags',
          '+faststart',
          outPath,
        ]);
        if (!File(outPath).existsSync()) {
          throw Exception('Lossless concat failed to create output file.');
        }
        onProgress?.call('EDL Rendered (${plan.modeLabel}): ${p.basename(outPath)}', 1.0);
        return (outputPath: outPath, modeUsed: plan.modeLabel);
      } finally {
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      }
    }

    // Path 3: Multi-segment with audio mastering or per-segment speed filters
    final hasAud = await FFmpegService.probeHasAudio(inputPath);
    final fc = StringBuffer();
    final concatInputs = StringBuffer();
    for (int i = 0; i < segs.length; i++) {
      final seg = segs[i];
      final s = seg.startSec.toStringAsFixed(3);
      final e = seg.endSec.toStringAsFixed(3);
      final sp = seg.speed;
      final vPts = (sp - 1.0).abs() > 0.02
          ? ',setpts=(PTS-STARTPTS)/${sp.toStringAsFixed(4)}'
          : ',setpts=PTS-STARTPTS';
      fc.write('[0:v]trim=start=$s:end=$e$vPts[v$i];');
      if (hasAud) {
        final aSpd = (sp - 1.0).abs() > 0.02
            ? ',${FFmpegService.buildAtempoFilterChain(sp)}'
            : '';
        fc.write('[0:a]atrim=start=$s:end=$e,asetpts=PTS-STARTPTS$aSpd[a$i];');
        concatInputs.write('[v$i][a$i]');
      } else {
        concatInputs.write('[v$i]');
      }
    }

    if (hasAud) {
      fc.write('${concatInputs}concat=n=${segs.length}:v=1:a=1[vcat][acat]');
      if (edl.audioDirective.applyAudioFilters) {
        final af = _buildRuleBookAudioFilterChain(edl.audioDirective);
        fc.write(';[acat]$af[aout]');
      } else {
        fc.write(';[acat]anull[aout]');
      }
    } else {
      fc.write('${concatInputs}concat=n=${segs.length}:v=1:a=0[vcat]');
    }

    onProgress?.call(
      losslessVideoOnly
          ? 'Rendering ${segs.length} EDL segments + Rule Book audio...'
          : 'Rendering ${segs.length} filtered EDL segments...',
      0.35,
    );

    await _runFfmpegArgs([
      '-y',
      '-i',
      inputPath,
      '-filter_complex',
      fc.toString(),
      '-map',
      '[vcat]',
      if (hasAud) ...['-map', '[aout]'],
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '19',
      '-pix_fmt',
      'yuv420p',
      if (hasAud) ...['-c:a', 'aac', '-b:a', '256k'],
      '-movflags',
      '+faststart',
      outPath,
    ]);

    if (!File(outPath).existsSync()) {
      throw Exception('Filtered EDL render failed to create output file.');
    }
    onProgress?.call('EDL Rendered: ${p.basename(outPath)}', 1.0);
    return (outputPath: outPath, modeUsed: plan.modeLabel);
  }

  static Future<void> _runFfmpegArgs(List<String> args) async {
    if (_cancelRequested) throw Exception('Cancelled');
    final proc = await Process.start(FFmpegService.ffmpegPath, args);
    _activeProc = proc;
    final outDrain = proc.stdout.drain<void>().catchError((_) {});
    final errBuf = StringBuffer();
    try {
      await for (final line in proc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())) {
        if (_cancelRequested) {
          try {
            proc.kill(ProcessSignal.sigkill);
          } catch (_) {}
          throw Exception('Cancelled');
        }
        errBuf.writeln(line);
      }
      final code = await proc.exitCode;
      await outDrain;
      if (code != 0) {
        final lines = errBuf.toString().trim().split('\n');
        final tail = lines.length > 4
            ? lines.sublist(lines.length - 4).join(' | ')
            : lines.join(' | ');
        throw Exception('FFmpeg EDL error ($code): $tail');
      }
    } finally {
      if (_activeProc == proc) _activeProc = null;
    }
  }
}
