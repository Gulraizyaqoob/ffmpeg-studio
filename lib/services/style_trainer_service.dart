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

/// Input bundle for one-time "Train Style (Learning Mode)" compilation.
/// Strictly separate from any per-project Reference Video.
class StyleTrainingMaterials {
  final List<String> youtubeTutorialUrls; // Curated 2..5 single-style tutorials
  final List<String> bestPerformingVideoPaths; // Local winners (what worked)
  final List<String> poorPerformingVideoPaths; // Local mistakes (what to avoid)
  final String targetProfileName;
  final String? updateExistingRuleBookId; // null = create new Rule Book
  final String whisperModel;
  final String whisperLanguage;

  const StyleTrainingMaterials({
    required this.youtubeTutorialUrls,
    required this.bestPerformingVideoPaths,
    required this.poorPerformingVideoPaths,
    required this.targetProfileName,
    this.updateExistingRuleBookId,
    this.whisperModel = 'small',
    this.whisperLanguage = 'auto',
  });

  int get totalSources =>
      youtubeTutorialUrls.length +
      bestPerformingVideoPaths.length +
      poorPerformingVideoPaths.length;
}

class StyleTrainingResult {
  final EditingRuleBook compiledRuleBook;
  final String llmBackendUsed;
  final int sourcesAnalyzed;
  final List<String> extractedPatterns;
  final List<String> avoidedMistakes;
  final String summary;

  const StyleTrainingResult({
    required this.compiledRuleBook,
    required this.llmBackendUsed,
    required this.sourcesAnalyzed,
    required this.extractedPatterns,
    required this.avoidedMistakes,
    required this.summary,
  });
}

/// Targeted segment patch returned by the AI agent for a flagged preview frame.
class FlaggedFramePatch {
  final double timestampSec;
  final double segmentStartSec;
  final double segmentEndSec;
  final String framePngPath;
  final String diagnosis;
  final String patchAction; // 'filter_segment' | 'trim_out_segment' | 'audio_fix_segment'
  final String videoFilter; // FFmpeg -vf filter for ONLY this segment (empty if none)
  final String audioFilter; // FFmpeg -af filter for ONLY this segment (empty if none)
  final String permanentRule;
  final String permanentReason;
  final String llmBackendUsed;

  const FlaggedFramePatch({
    required this.timestampSec,
    required this.segmentStartSec,
    required this.segmentEndSec,
    required this.framePngPath,
    required this.diagnosis,
    required this.patchAction,
    required this.videoFilter,
    required this.audioFilter,
    required this.permanentRule,
    required this.permanentReason,
    required this.llmBackendUsed,
  });
}

class _AnalyzedSample {
  final String category; // 'tutorial' | 'best_performing' | 'poor_performing'
  final String title;
  final String transcriptExcerpt;
  final double? meanVoiceDb;
  final double? avgPauseSec;
  final int pauseCount;
  final int silenceCount;
  final int breathCount;

  const _AnalyzedSample({
    required this.category,
    required this.title,
    required this.transcriptExcerpt,
    this.meanVoiceDb,
    this.avgPauseSec,
    this.pauseCount = 0,
    this.silenceCount = 0,
    this.breathCount = 0,
  });

  Map<String, dynamic> toJson() => {
        'category': category,
        'title': title,
        if (meanVoiceDb != null)
          'meanVoiceDb': double.parse(meanVoiceDb!.toStringAsFixed(1)),
        if (avgPauseSec != null)
          'avgPauseSec': double.parse(avgPauseSec!.toStringAsFixed(2)),
        'pauses': pauseCount,
        'silences': silenceCount,
        'breaths': breathCount,
        'transcriptExcerpt': transcriptExcerpt,
      };
}

/// One-time Style Trainer (Learning Mode) + Human-in-the-Loop "Flag Frame to AI"
/// targeted segment patcher. Reuses existing `yt-dlp`, Whisper, FFmpeg, Qwen 2.5 & Gemini.
class StyleTrainerService {
  static Process? _activeProc;
  static bool _cancelRequested = false;

  static bool get isCancelRequested => _cancelRequested;

  static void cancelActiveTask() {
    _cancelRequested = true;
    try {
      _activeProc?.kill(ProcessSignal.sigkill);
    } catch (_) {}
    _activeProc = null;
  }

  // ===========================================================================
  // 1. TRAIN STYLE (LEARNING MODE) -> COMPILE ONE-TIME EditingRuleBook JSON
  // ===========================================================================
  static Future<StyleTrainingResult> trainRuleBookFromMaterials(
    StyleTrainingMaterials materials, {
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final cleanUrls = [
      for (final u in materials.youtubeTutorialUrls)
        if (u.trim().isNotEmpty) u.trim(),
    ];
    final bestFiles = [
      for (final f in materials.bestPerformingVideoPaths)
        if (f.trim().isNotEmpty && File(f).existsSync()) f.trim(),
    ];
    final poorFiles = [
      for (final f in materials.poorPerformingVideoPaths)
        if (f.trim().isNotEmpty && File(f).existsSync()) f.trim(),
    ];

    if (cleanUrls.isNotEmpty && (cleanUrls.length < 2 || cleanUrls.length > 5)) {
      throw Exception(
        'Please provide between 2 and 5 focused YouTube tutorial URLs (currently ${cleanUrls.length}).',
      );
    }
    final total = cleanUrls.length + bestFiles.length + poorFiles.length;
    if (total == 0) {
      throw Exception(
        'Add at least 2 YouTube tutorial URLs or local Best/Poor performing videos first.',
      );
    }

    final samples = <_AnalyzedSample>[];
    final tempWorkDir =
        await Directory.systemTemp.createTemp('ff_style_train_');

    try {
      int doneIdx = 0;

      // 1A. Fetch YouTube editing tutorial audio via existing yt-dlp + Whisper transcript
      for (int i = 0; i < cleanUrls.length; i++) {
        if (_cancelRequested) throw Exception('Cancelled');
        final url = cleanUrls[i];
        final baseProg = (doneIdx / math.max(1, total)) * 0.72;
        onProgress?.call(
          'Learning (${doneIdx + 1}/$total): Fetching tutorial #${i + 1} via yt-dlp...',
          (0.05 + baseProg).clamp(0.05, 0.75).toDouble(),
        );
        final audioPath = await _downloadTutorialAudioViaYtDlp(
          url,
          tempWorkDir.path,
          index: i,
        );
        if (_cancelRequested) throw Exception('Cancelled');

        onProgress?.call(
          'Learning (${doneIdx + 1}/$total): Transcribing tutorial #${i + 1} via Whisper...',
          (0.09 + baseProg).clamp(0.09, 0.77).toDouble(),
        );
        final excerpt = await _extractTranscriptExcerpt(
          audioPath,
          modelSize: materials.whisperModel,
          language: materials.whisperLanguage,
          maxChars: 2200,
        );
        samples.add(_AnalyzedSample(
          category: 'tutorial',
          title: p.basenameWithoutExtension(audioPath),
          transcriptExcerpt: excerpt,
        ));
        doneIdx++;
      }

      // 1B. Analyze local Best Performing videos (Whisper transcript + FFmpeg audio cues)
      for (int i = 0; i < bestFiles.length; i++) {
        if (_cancelRequested) throw Exception('Cancelled');
        final path = bestFiles[i];
        final baseProg = (doneIdx / math.max(1, total)) * 0.72;
        onProgress?.call(
          'Learning (${doneIdx + 1}/$total): Analyzing Best Performing "${p.basename(path)}"...',
          (0.06 + baseProg).clamp(0.06, 0.76).toDouble(),
        );
        samples.add(await _analyzeLocalPerformanceVideo(
          path,
          category: 'best_performing',
          modelSize: materials.whisperModel,
          language: materials.whisperLanguage,
        ));
        doneIdx++;
      }

      // 1C. Analyze local Poor Performing videos (Whisper transcript + FFmpeg mistake cues)
      for (int i = 0; i < poorFiles.length; i++) {
        if (_cancelRequested) throw Exception('Cancelled');
        final path = poorFiles[i];
        final baseProg = (doneIdx / math.max(1, total)) * 0.72;
        onProgress?.call(
          'Learning (${doneIdx + 1}/$total): Analyzing Poor Performing "${p.basename(path)}"...',
          (0.06 + baseProg).clamp(0.06, 0.76).toDouble(),
        );
        samples.add(await _analyzeLocalPerformanceVideo(
          path,
          category: 'poor_performing',
          modelSize: materials.whisperModel,
          language: materials.whisperLanguage,
        ));
        doneIdx++;
      }

      // 2. Compile patterns & mistakes into an EditingRuleBook JSON via Qwen 2.5 / Gemini
      onProgress?.call(
        'Compiling learned patterns & mistakes into EditingRuleBook JSON...',
        0.82,
      );

      final baseBook = (materials.updateExistingRuleBookId != null &&
              materials.updateExistingRuleBookId!.isNotEmpty)
          ? RuleBookService.listRuleBooks().firstWhere(
              (b) => b.id == materials.updateExistingRuleBookId,
              orElse: () => RuleBookService.getActiveRuleBook(),
            )
          : RuleBookService.getActiveRuleBook();

      final compiled = await _synthesizeRuleBook(
        samples: samples,
        baseBook: baseBook,
        targetProfileName: materials.targetProfileName,
        updateExisting: materials.updateExistingRuleBookId != null &&
            materials.updateExistingRuleBookId!.isNotEmpty,
        onProgress: onProgress,
      );

      final savedBook = (materials.updateExistingRuleBookId != null &&
              materials.updateExistingRuleBookId!.isNotEmpty)
          ? RuleBookService.saveRuleBook(compiled.ruleBook)
          : RuleBookService.createNewRuleBook(
              profileName: compiled.ruleBook.profileName,
              description: compiled.ruleBook.description,
              template: compiled.ruleBook,
            );
      RuleBookService.setActiveRuleBook(savedBook.id);

      onProgress?.call(
        'Training Complete! Saved Rule Book "${savedBook.profileName}" (${savedBook.customRules.length} rules).',
        1.0,
      );
      return StyleTrainingResult(
        compiledRuleBook: savedBook,
        llmBackendUsed: compiled.backend,
        sourcesAnalyzed: samples.length,
        extractedPatterns: compiled.patterns,
        avoidedMistakes: compiled.mistakes,
        summary: compiled.summary,
      );
    } finally {
      try {
        if (tempWorkDir.existsSync()) tempWorkDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  static Future<String> _downloadTutorialAudioViaYtDlp(
    String url,
    String workDir, {
    required int index,
  }) async {
    final ytDlp = AiToolsService.ytDlpPath;
    final ffmpegExe = FFmpegService.ffmpegPath;
    final subDir = Directory(p.join(workDir, 'yt_$index'))
      ..createSync(recursive: true);
    final outTpl = p.join(subDir.path, '%(title).50s.%(ext)s');

    // Fast audio-only download via existing yt-dlp binary
    final proc = await Process.start(ytDlp, [
      '-f',
      'bestaudio[ext=m4a]/bestaudio/worst',
      '--no-playlist',
      '--no-warnings',
      if (File(ffmpegExe).existsSync()) ...[
        '--ffmpeg-location',
        p.dirname(ffmpegExe),
      ],
      '-o',
      outTpl,
      url,
    ]);
    _activeProc = proc;
    final outDrain = proc.stdout.drain<void>().catchError((_) {});
    final errDrain = proc.stderr.drain<void>().catchError((_) {});
    final code = await proc.exitCode;
    await outDrain;
    await errDrain;
    if (_activeProc == proc) _activeProc = null;
    if (_cancelRequested) throw Exception('Cancelled');

    if (code == 0) {
      for (final ent in subDir.listSync()) {
        if (ent is File && ent.lengthSync() > 4096) {
          return ent.path;
        }
      }
    }

    // Fallback to existing AiToolsService.downloadVideoUrl(maxHeight: 360)
    return AiToolsService.downloadVideoUrl(url, maxHeight: 360);
  }

  static Future<String> _extractTranscriptExcerpt(
    String mediaPath, {
    required String modelSize,
    required String language,
    int maxChars = 2000,
  }) async {
    try {
      final srtPath = await AiToolsService.generateAutoCaptions(
        mediaPath,
        language: language,
        modelSize: modelSize,
        burnIntoVideo: false,
        maxWordsPerCaption: 0,
        includeEmojis: false,
      );
      final caps = await AiToolsService.loadCaptionsFromSrt(srtPath);
      final text = caps.map((c) => c.text.replaceAll('\n', ' ')).join(' ').trim();
      return text.length > maxChars ? '${text.substring(0, maxChars)}...' : text;
    } catch (_) {
      return '(Transcript unavailable — audio metrics analyzed only)';
    }
  }

  static Future<_AnalyzedSample> _analyzeLocalPerformanceVideo(
    String mediaPath, {
    required String category,
    required String modelSize,
    required String language,
  }) async {
    final cues = await AudioCueAnalyzerService.analyzeAudioCues(mediaPath);
    final pauses = cues.cues
        .where((c) => c.type == AudioCueType.pause || c.type == AudioCueType.silence)
        .toList();
    final avgPause = pauses.isEmpty
        ? null
        : pauses.fold<double>(0.0, (s, c) => s + c.durationSec) / pauses.length;
    final excerpt = await _extractTranscriptExcerpt(
      mediaPath,
      modelSize: modelSize,
      language: language,
      maxChars: 1400,
    );
    return _AnalyzedSample(
      category: category,
      title: p.basenameWithoutExtension(mediaPath),
      transcriptExcerpt: excerpt,
      meanVoiceDb: cues.meanVolumeDb,
      avgPauseSec: avgPause,
      pauseCount: cues.cues.where((c) => c.type == AudioCueType.pause).length,
      silenceCount:
          cues.cues.where((c) => c.type == AudioCueType.silence).length,
      breathCount: cues.cues.where((c) => c.type == AudioCueType.breath).length,
    );
  }

  static Future<({
    EditingRuleBook ruleBook,
    String backend,
    List<String> patterns,
    List<String> mistakes,
    String summary,
  })> _synthesizeRuleBook({
    required List<_AnalyzedSample> samples,
    required EditingRuleBook baseBook,
    required String targetProfileName,
    required bool updateExisting,
    void Function(String msg, double progress)? onProgress,
  }) async {
    const sysPrompt =
        'You are a Senior Video Editing Style Trainer. Analyze the provided curated YouTube editing tutorials, Best Performing channel videos, and Poor Performing channel videos. '
        'Compile ONE cohesive, reusable EditingRuleBook JSON so the AI editor never wastes tokens re-learning this style. '
        'EVERY item in customRules MUST include both "rule" and "reason" (explaining WHY). '
        'Return ONLY a valid JSON object matching this schema:\n'
        '{"summary":"2 sentence training summary","patterns":["..."],"avoidedMistakes":["..."],'
        '"ruleBook":{"profileName":"...","description":"...","preferredSkillId":"auto|TalkingHeadSkill|EmotionalReelSkill|PodcastMultiCamSkill|TextStorySkill",'
        '"audioRules":{"voiceDb":-14.0,"musicDb":-25.0,"maxNoiseReductionLevel":0.35},'
        '"multiCamRules":{"hostRatio":0.55,"guestRatio":0.30,"wideShotRatio":0.15},'
        '"pacingRules":{"targetCutCadenceSec":4.0,"maxPauseSec":0.75,"jumpCutDeadAir":true,"preserveNaturalBreaths":true,"brollIntervalSec":6.0,"energyProfile":"calm|conversational|punchy|cinematic"},'
        '"captionStyle":{"preset":"urdu_nastaleeq|hormozi|capcut_neon|cinematic_dual|mrbeast_pop|podcast_pill|minimal_clean","fontName":"Noto Nastaliq Urdu","fontSize":52,"yPosition":0.80,"wordsPerLine":4,"highlightColorHex":"#FACC15","isRtl":true},'
        '"customRules":[{"rule":"...","reason":"..."}]}}';

    final userPrompt = '''
TARGET RULE BOOK NAME: "$targetProfileName"
STARTING BASELINE RULE BOOK:
${baseBook.toPrettyJson()}

LEARNING MATERIALS CORPUS (${samples.length} sources):
${jsonEncode([for (final s in samples) s.toJson()])}''';

    String? rawOut;
    String backend = 'heuristic_trainer';

    if (OfflineAiService.isLocalLlmReady) {
      rawOut = await OfflineAiService.runLocalQwenPrompt(
        systemPrompt: sysPrompt,
        userPrompt: userPrompt,
        maxTokens: 1300,
        onProgress: onProgress,
      );
      if (rawOut != null && rawOut.trim().isNotEmpty) {
        backend = 'qwen25_local';
      }
    }

    if ((rawOut == null || rawOut.trim().isEmpty) &&
        AiToolsService.geminiApiKey.trim().isNotEmpty) {
      try {
        onProgress?.call('Compiling learned style via Gemini AI...', 0.88);
        rawOut = await AiToolsService.agentGemini({
          'systemInstruction': {
            'parts': [
              {'text': sysPrompt}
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
            'temperature': 0.2,
          },
        });
        if (rawOut.trim().isNotEmpty) backend = 'gemini_cloud';
      } catch (_) {}
    }

    if (rawOut != null && rawOut.trim().isNotEmpty) {
      final parsed = AgentJson.decodeMap(rawOut);
      final rbMap = parsed['ruleBook'] is Map
          ? Map<String, dynamic>.from(parsed['ruleBook'] as Map)
          : parsed;
      if (rbMap.containsKey('audioRules') || rbMap.containsKey('customRules')) {
        var built = EditingRuleBook.fromJson(rbMap);
        built = built.copyWith(
          id: updateExisting
              ? baseBook.id
              : EditingRuleBook.slugifyProfileId(targetProfileName),
          profileName: targetProfileName.trim().isNotEmpty
              ? targetProfileName.trim()
              : built.profileName,
        );
        final patterns = [
          for (final x in (parsed['patterns'] as List? ?? const [])) '$x',
        ];
        final mistakes = [
          for (final x in (parsed['avoidedMistakes'] as List? ?? const []))
            '$x',
        ];
        final summary = '${parsed['summary'] ?? ''}'.trim();
        return (
          ruleBook: built,
          backend: backend,
          patterns: patterns,
          mistakes: mistakes,
          summary: summary.isNotEmpty
              ? summary
              : 'Compiled ${built.customRules.length} editing rules from ${samples.length} training sources.',
        );
      }
    }

    // Offline acoustic heuristic fallback (compiles real FFmpeg measurements into rules!)
    final bestSamples =
        samples.where((s) => s.category == 'best_performing').toList();
    final poorSamples =
        samples.where((s) => s.category == 'poor_performing').toList();

    double targetVoiceDb = baseBook.audioRules.voiceDb;
    if (bestSamples.any((s) => s.meanVoiceDb != null)) {
      final vals = bestSamples
          .where((s) => s.meanVoiceDb != null)
          .map((s) => s.meanVoiceDb!)
          .toList();
      final avgDb = vals.reduce((a, b) => a + b) / vals.length;
      targetVoiceDb = avgDb.clamp(-20.0, -11.0).toDouble();
    }

    double maxPause = baseBook.pacingRules.maxPauseSec;
    if (bestSamples.any((s) => s.avgPauseSec != null)) {
      final vals = bestSamples
          .where((s) => s.avgPauseSec != null)
          .map((s) => s.avgPauseSec!)
          .toList();
      final avgP = vals.reduce((a, b) => a + b) / vals.length;
      maxPause = (avgP * 1.15).clamp(0.40, 2.0).toDouble();
    }

    final learnedRules = <CustomEditingRule>[
      ...baseBook.customRules,
      if (bestSamples.isNotEmpty)
        CustomEditingRule(
          rule:
              'Match winning channel voice loudness around ${targetVoiceDb.toStringAsFixed(1)} dB and keep pauses under ${maxPause.toStringAsFixed(2)}s.',
          reason:
              'Measured directly from ${bestSamples.length} Best Performing local reference video(s).',
        ),
      if (poorSamples.isNotEmpty)
        CustomEditingRule(
          rule:
              'Avoid leaving unedited long silences or un-leveled vocal drops found in low-retention uploads.',
          reason:
              'Detected in ${poorSamples.length} Poor Performing video(s) during one-time style training.',
        ),
    ];

    final heuristicBook = baseBook.copyWith(
      id: updateExisting
          ? baseBook.id
          : EditingRuleBook.slugifyProfileId(targetProfileName),
      profileName: targetProfileName.trim().isNotEmpty
          ? targetProfileName.trim()
          : baseBook.profileName,
      description:
          'Trained from ${samples.length} Learning Material source(s) on ${DateTime.now().toIso8601String().substring(0, 10)}.',
      audioRules: baseBook.audioRules.copyWith(voiceDb: targetVoiceDb),
      pacingRules: baseBook.pacingRules.copyWith(maxPauseSec: maxPause),
      customRules: learnedRules,
    );

    return (
      ruleBook: heuristicBook,
      backend: 'offline_acoustic_trainer',
      patterns: [
        'Target Voice Loudness: ${targetVoiceDb.toStringAsFixed(1)} dB',
        'Optimal Max Pause Threshold: ${maxPause.toStringAsFixed(2)}s',
      ],
      avoidedMistakes: poorSamples.isNotEmpty
          ? ['Trim dead-air silences observed in poor-performing uploads']
          : const [],
      summary:
          'Compiled Rule Book "${heuristicBook.profileName}" offline from ${samples.length} source(s).',
    );
  }

  // ===========================================================================
  // 2. HUMAN-IN-THE-LOOP "FLAG FRAME TO AI" (PNG CAPTURE + SEGMENT-ONLY PATCH)
  // ===========================================================================
  /// Captures the exact preview frame at [localSec] as a crisp PNG file.
  static Future<String> captureExactFramePng({
    required String videoPath,
    required double localSec,
  }) async {
    final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
    final dir = Directory(p.join(home, 'Downloads', 'ffmpeg_studio_flagged_frames'))
      ..createSync(recursive: true);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final safeSec = math.max<double>(0.0, localSec);
    final outPath = p.join(
      dir.path,
      'flag_${safeSec.toStringAsFixed(2).replaceAll(".", "_")}s_$stamp.png',
    );

    final res = await Process.run(FFmpegService.ffmpegPath, [
      '-y',
      '-ss',
      safeSec.toStringAsFixed(3),
      '-i',
      videoPath,
      '-frames:v',
      '1',
      '-f',
      'image2',
      '-vcodec',
      'png',
      outPath,
    ]);
    if (res.exitCode != 0 || !File(outPath).existsSync()) {
      throw Exception('Could not capture PNG frame at ${safeSec.toStringAsFixed(2)}s.');
    }
    return outPath;
  }

  /// Sends the captured PNG frame, exact timestamp, issue & reason to the AI agent,
  /// patches ONLY the targeted local segment via FFmpeg (keeping untouched regions
  /// lossless with `-c copy`!), and optionally saves a permanent rule to the active Rule Book.
  static Future<({
    String outputPath,
    FlaggedFramePatch patch,
    EditingRuleBook? updatedRuleBook,
  })> analyzeAndPatchFlaggedFrame({
    required String videoPath,
    required double clipDurationSec,
    required double localTimestampSec,
    required String framePngPath,
    required String whatToFix,
    required String whyReason,
    double patchRadiusSec = 2.0,
    bool saveAsPermanentRule = false,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final safeDur = math.max<double>(0.5, clipDurationSec);
    final segStart =
        (localTimestampSec - patchRadiusSec).clamp(0.0, safeDur).toDouble();
    final segEnd = (localTimestampSec + patchRadiusSec)
        .clamp(math.min<double>(safeDur, segStart + 0.4), safeDur)
        .toDouble();

    final activeBook = RuleBookService.getActiveRuleBook();
    onProgress?.call(
      'AI Agent inspecting flagged frame at ${localTimestampSec.toStringAsFixed(2)}s...',
      0.18,
    );

    final patch = await _planFlaggedFramePatch(
      framePngPath: framePngPath,
      timestampSec: localTimestampSec,
      defaultStartSec: segStart,
      defaultEndSec: segEnd,
      clipDurationSec: safeDur,
      whatToFix: whatToFix,
      whyReason: whyReason,
      ruleBook: activeBook,
      onProgress: onProgress,
    );

    onProgress?.call(
      'Patching ONLY segment ${patch.segmentStartSec.toStringAsFixed(2)}s..${patch.segmentEndSec.toStringAsFixed(2)}s...',
      0.52,
    );

    final outPath = await _applySegmentOnlyFfmpegPatch(
      inputPath: videoPath,
      clipDurationSec: safeDur,
      patch: patch,
      onProgress: onProgress,
    );

    EditingRuleBook? savedBook;
    if (saveAsPermanentRule) {
      final newRule = CustomEditingRule(
        rule: patch.permanentRule.isNotEmpty ? patch.permanentRule : whatToFix.trim(),
        reason: patch.permanentReason.isNotEmpty
            ? patch.permanentReason
            : (whyReason.trim().isNotEmpty
                ? whyReason.trim()
                : 'Flagged by human editor at ${localTimestampSec.toStringAsFixed(2)}s.'),
      );
      savedBook = RuleBookService.saveRuleBook(
        activeBook.copyWith(
          customRules: [...activeBook.customRules, newRule],
        ),
      );
      RuleBookService.setActiveRuleBook(savedBook.id);
    }

    onProgress?.call(
      'Flagged segment patched cleanly${savedBook != null ? ' & saved to Rule Book "${savedBook.profileName}"' : ''}!',
      1.0,
    );
    return (
      outputPath: outPath,
      patch: patch,
      updatedRuleBook: savedBook,
    );
  }

  static Future<FlaggedFramePatch> _planFlaggedFramePatch({
    required String framePngPath,
    required double timestampSec,
    required double defaultStartSec,
    required double defaultEndSec,
    required double clipDurationSec,
    required String whatToFix,
    required String whyReason,
    required EditingRuleBook ruleBook,
    void Function(String msg, double progress)? onProgress,
  }) async {
    const sysPrompt =
        'You are a precision FFmpeg Segment Patch Specialist inside FFmpeg Studio. '
        'The human editor flagged a single video frame at an exact timestamp and explained what to fix and why. '
        'Output ONLY a valid JSON object to patch ONLY that local segment (never alter untouched parts of the video):\n'
        '{"diagnosis":"concise visual/audio diagnosis","patchAction":"filter_segment|trim_out_segment|audio_fix_segment",'
        '"segmentStartSec":10.0,"segmentEndSec":14.0,'
        '"videoFilter":"valid single-chain FFmpeg -vf filter (e.g. eq=brightness=0.07:contrast=1.08:saturation=1.10, unsharp=5:5:0.8, hqdn3d=3:2:4:3) or empty string",'
        '"audioFilter":"valid single-chain FFmpeg -af filter (e.g. volume=4dB, afftdn=nr=12, loudnorm=I=-14) or empty string",'
        '"permanentRule":"clear reusable Rule Book directive","permanentReason":"clear WHY rationale"}';

    final userPrompt = '''
FLAGGED FRAME PATH: $framePngPath
FLAGGED TIMESTAMP: ${timestampSec.toStringAsFixed(2)}s (clip duration ${clipDurationSec.toStringAsFixed(2)}s)
SUGGESTED LOCAL SEGMENT WINDOW: ${defaultStartSec.toStringAsFixed(2)}s .. ${defaultEndSec.toStringAsFixed(2)}s
WHAT NEEDS TO BE FIXED: $whatToFix
WHY (REASON): $whyReason

${ruleBook.toPromptBlock()}''';

    String? raw;
    String backend = 'heuristic_patch';

    // 1. Gemini Vision multimodal call (sends the actual PNG image bytes!) when API key exists
    if (AiToolsService.geminiApiKey.trim().isNotEmpty &&
        File(framePngPath).existsSync()) {
      try {
        onProgress?.call('Inspecting flagged PNG frame with Gemini Vision...', 0.28);
        final imgB64 = base64Encode(await File(framePngPath).readAsBytes());
        raw = await AiToolsService.agentGemini({
          'systemInstruction': {
            'parts': [
              {'text': sysPrompt}
            ]
          },
          'contents': [
            {
              'role': 'user',
              'parts': [
                {'text': userPrompt},
                {
                  'inlineData': {
                    'mimeType': 'image/png',
                    'data': imgB64,
                  }
                }
              ]
            }
          ],
          'generationConfig': {
            'responseMimeType': 'application/json',
            'temperature': 0.15,
          },
        });
        if (raw.trim().isNotEmpty) backend = 'gemini_vision';
      } catch (_) {}
    }

    // 2. Local Qwen 2.5 offline fallback
    if ((raw == null || raw.trim().isEmpty) && OfflineAiService.isLocalLlmReady) {
      raw = await OfflineAiService.runLocalQwenPrompt(
        systemPrompt: sysPrompt,
        userPrompt: userPrompt,
        maxTokens: 450,
        onProgress: onProgress,
      );
      if (raw != null && raw.trim().isNotEmpty) backend = 'qwen25_local';
    }

    if (raw != null && raw.trim().isNotEmpty) {
      final parsed = AgentJson.decodeMap(raw);
      final act = '${parsed['patchAction'] ?? 'filter_segment'}'.trim();
      final vf = '${parsed['videoFilter'] ?? ''}'.trim();
      final af = '${parsed['audioFilter'] ?? ''}'.trim();
      final s = ((parsed['segmentStartSec'] as num?)?.toDouble() ??
              defaultStartSec)
          .clamp(0.0, clipDurationSec)
          .toDouble();
      final e = ((parsed['segmentEndSec'] as num?)?.toDouble() ?? defaultEndSec)
          .clamp(math.min<double>(clipDurationSec, s + 0.3), clipDurationSec)
          .toDouble();
      if (act == 'trim_out_segment' || vf.isNotEmpty || af.isNotEmpty) {
        return FlaggedFramePatch(
          timestampSec: timestampSec,
          segmentStartSec: s,
          segmentEndSec: e,
          framePngPath: framePngPath,
          diagnosis: '${parsed['diagnosis'] ?? whatToFix}'.trim(),
          patchAction: act,
          videoFilter: vf,
          audioFilter: af,
          permanentRule: '${parsed['permanentRule'] ?? whatToFix}'.trim(),
          permanentReason: '${parsed['permanentReason'] ?? whyReason}'.trim(),
          llmBackendUsed: backend,
        );
      }
    }

    // 3. Deterministic local FFmpeg heuristic patcher (works 100% offline!)
    return _heuristicFlagPatch(
      framePngPath: framePngPath,
      timestampSec: timestampSec,
      segStart: defaultStartSec,
      segEnd: defaultEndSec,
      whatToFix: whatToFix,
      whyReason: whyReason,
      ruleBook: ruleBook,
    );
  }

  static FlaggedFramePatch _heuristicFlagPatch({
    required String framePngPath,
    required double timestampSec,
    required double segStart,
    required double segEnd,
    required String whatToFix,
    required String whyReason,
    required EditingRuleBook ruleBook,
  }) {
    final q = '$whatToFix $whyReason'.toLowerCase();
    String action = 'filter_segment';
    String vf = '';
    String af = '';

    if (q.contains('cut') ||
        q.contains('remove') ||
        q.contains('delete') ||
        q.contains('mistake') ||
        q.contains('stumble')) {
      action = 'trim_out_segment';
    } else if (q.contains('dark') ||
        q.contains('bright') ||
        q.contains('exposure') ||
        q.contains('underexpos')) {
      vf = 'eq=brightness=0.08:contrast=1.06:gamma=1.10';
    } else if (q.contains('overexpos') || q.contains('too bright')) {
      vf = 'eq=brightness=-0.07:contrast=1.05:gamma=0.92';
    } else if (q.contains('blur') ||
        q.contains('soft') ||
        q.contains('sharp') ||
        q.contains('focus')) {
      vf = 'unsharp=5:5:0.9:5:5:0.0';
    } else if (q.contains('grain') || q.contains('noisy video')) {
      vf = 'hqdn3d=3.5:2.5:5:4';
    } else if (q.contains('warm') || q.contains('cold') || q.contains('blue')) {
      vf = 'colorbalance=rs=0.06:gs=0.02:bs=-0.05';
    } else if (q.contains('zoom') || q.contains('punch') || q.contains('crop')) {
      vf = 'scale=iw*1.12:ih*1.12,crop=iw/1.12:ih/1.12';
    } else if (q.contains('quiet') || q.contains('low volume') || q.contains('louder')) {
      action = 'audio_fix_segment';
      af = 'volume=5dB,loudnorm=I=${ruleBook.audioRules.voiceDb.toStringAsFixed(1)}:TP=-1.5:LRA=11';
    } else if (q.contains('loud') || q.contains('clip') || q.contains('harsh audio')) {
      action = 'audio_fix_segment';
      af = 'volume=-5dB,loudnorm=I=${ruleBook.audioRules.voiceDb.toStringAsFixed(1)}:TP=-1.5:LRA=11';
    } else if (q.contains('noise') || q.contains('hiss') || q.contains('hum')) {
      action = 'audio_fix_segment';
      final nr = (6.0 + ruleBook.audioRules.maxNoiseReductionLevel * 18.0)
          .clamp(6.0, 24.0)
          .toStringAsFixed(1);
      af = 'highpass=f=80,afftdn=nr=$nr:nf=-28';
    } else {
      // Balanced visual polish fallback
      vf = 'eq=brightness=0.03:contrast=1.06:saturation=1.06,unsharp=3:3:0.5';
    }

    return FlaggedFramePatch(
      timestampSec: timestampSec,
      segmentStartSec: segStart,
      segmentEndSec: segEnd,
      framePngPath: framePngPath,
      diagnosis: 'Local segment patch prepared for "${whatToFix.trim()}".',
      patchAction: action,
      videoFilter: vf,
      audioFilter: af,
      permanentRule: whatToFix.trim(),
      permanentReason: whyReason.trim(),
      llmBackendUsed: 'heuristic_offline',
    );
  }

  /// Patches ONLY `[patch.segmentStartSec .. patch.segmentEndSec]` in [inputPath],
  /// preserving untouched parts before and after via fast `-c copy`!
  static Future<String> _applySegmentOnlyFfmpegPatch({
    required String inputPath,
    required double clipDurationSec,
    required FlaggedFramePatch patch,
    void Function(String msg, double progress)? onProgress,
  }) async {
    final outDir = FFmpegService.customOutputDir ?? p.dirname(inputPath);
    final base = p.basenameWithoutExtension(inputPath);
    final outPath = FFmpegService.uniqueOutputPath(
      p.join(outDir, '${base}_flag_patch.mp4'),
      avoidOverwrite: true,
    );

    final tempDir = await Directory.systemTemp.createTemp('ff_flag_patch_');
    final hasAud = await FFmpegService.probeHasAudio(inputPath);

    try {
      final partsToConcat = <String>[];

      // Part 1: Untouched prefix before flagged segment (lossless -c copy)
      if (patch.segmentStartSec > 0.15) {
        final prePath = p.join(tempDir.path, 'part_pre.mp4');
        onProgress?.call('Copying untouched prefix (-c copy)...', 0.56);
        await _runFfmpeg([
          '-y',
          '-ss',
          '0.000',
          '-to',
          patch.segmentStartSec.toStringAsFixed(3),
          '-i',
          inputPath,
          '-c',
          'copy',
          '-avoid_negative_ts',
          'make_zero',
          prePath,
        ]);
        if (File(prePath).existsSync()) partsToConcat.add(prePath);
      }

      // Part 2: Flagged segment ONLY (either trimmed out OR patched with exact -vf/-af)
      if (patch.patchAction != 'trim_out_segment') {
        final midPath = p.join(tempDir.path, 'part_mid.mp4');
        final hasVf = patch.videoFilter.isNotEmpty;
        final hasAf = hasAud && patch.audioFilter.isNotEmpty;
        onProgress?.call(
          'Applying targeted patch to ${patch.segmentStartSec.toStringAsFixed(2)}s..${patch.segmentEndSec.toStringAsFixed(2)}s...',
          0.70,
        );
        final midArgs = <String>[
          '-y',
          '-ss',
          patch.segmentStartSec.toStringAsFixed(3),
          '-to',
          patch.segmentEndSec.toStringAsFixed(3),
          '-i',
          inputPath,
          if (hasVf) ...[
            '-vf',
            patch.videoFilter,
            '-c:v',
            'libx264',
            '-preset',
            'veryfast',
            '-crf',
            '19',
            '-pix_fmt',
            'yuv420p',
          ] else ...[
            '-c:v',
            'copy',
          ],
          if (hasAf) ...[
            '-af',
            patch.audioFilter,
            '-c:a',
            'aac',
            '-b:a',
            '256k',
          ] else if (hasAud) ...[
            '-c:a',
            'copy',
          ],
          '-avoid_negative_ts',
          'make_zero',
          midPath,
        ];
        await _runFfmpeg(midArgs);
        if (File(midPath).existsSync()) partsToConcat.add(midPath);
      }

      // Part 3: Untouched suffix after flagged segment (lossless -c copy)
      if (clipDurationSec - patch.segmentEndSec > 0.15) {
        final postPath = p.join(tempDir.path, 'part_post.mp4');
        onProgress?.call('Copying untouched suffix (-c copy)...', 0.82);
        await _runFfmpeg([
          '-y',
          '-ss',
          patch.segmentEndSec.toStringAsFixed(3),
          '-i',
          inputPath,
          '-c',
          'copy',
          '-avoid_negative_ts',
          'make_zero',
          postPath,
        ]);
        if (File(postPath).existsSync()) partsToConcat.add(postPath);
      }

      if (partsToConcat.isEmpty) {
        throw Exception('Segment patch produced no playable output.');
      }

      if (partsToConcat.length == 1) {
        await File(partsToConcat.first).copy(outPath);
      } else {
        final listFile = File(p.join(tempDir.path, 'concat.txt'));
        final buf = StringBuffer();
        for (final part in partsToConcat) {
          final esc = part.replaceAll('\\', '/').replaceAll("'", "'\\''");
          buf.writeln("file '$esc'");
        }
        await listFile.writeAsString(buf.toString(), encoding: utf8);
        onProgress?.call('Re-assembling patched segment cleanly...', 0.90);
        await _runFfmpeg([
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
      }

      if (!File(outPath).existsSync()) {
        throw Exception('Patched output file was not created.');
      }
      return outPath;
    } finally {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  static Future<void> _runFfmpeg(List<String> args) async {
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
        throw Exception('FFmpeg patch error ($code): $tail');
      }
    } finally {
      if (_activeProc == proc) _activeProc = null;
    }
  }
}
