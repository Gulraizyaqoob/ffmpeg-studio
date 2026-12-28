import 'dart:math' as math;
import '../models/editor_models.dart';
import 'agent_service.dart';
import 'ai_tools_service.dart';
import 'audio_cue_analyzer_service.dart';

class RetentionCategoryScore {
  final String title;
  final double score;
  final String summary;
  final List<String> findings;

  const RetentionCategoryScore({
    required this.title,
    required this.score,
    required this.summary,
    required this.findings,
  });
}

class RetentionAuditReport {
  final double score;
  final RetentionCategoryScore hook;
  final RetentionCategoryScore pacing;
  final RetentionCategoryScore captions;
  final bool usedLlm;
  final List<String> notes;

  const RetentionAuditReport({
    required this.score,
    required this.hook,
    required this.pacing,
    required this.captions,
    required this.usedLlm,
    required this.notes,
  });
}

class RetentionAuditorService {
  static List<CaptionItem> splitLongCaption(CaptionItem caption) {
    final normalized = caption.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final words = normalized.split(' ').where((word) => word.isNotEmpty).toList();
    final duration = caption.endSec - caption.startSec;
    if (words.length < 2 || duration < 0.4) {
      return [caption.copy()];
    }

    final groups = <String>[];
    var currentWords = <String>[];
    var currentLength = 0;
    for (final word in words) {
      final nextLength = currentLength + (currentWords.isEmpty ? 0 : 1) + word.length;
      if (currentWords.isNotEmpty &&
          (currentWords.length >= 14 || nextLength > 42)) {
        groups.add(currentWords.join(' '));
        currentWords = <String>[];
        currentLength = 0;
      }
      currentWords.add(word);
      currentLength += (currentWords.length == 1 ? 0 : 1) + word.length;
    }
    if (currentWords.isNotEmpty) groups.add(currentWords.join(' '));
    if (groups.length < 2 || duration < groups.length * 0.15) {
      return [caption.copy()];
    }

    final totalCharacters =
        groups.fold<int>(0, (total, group) => total + group.runes.length);
    var elapsedCharacters = 0;
    var startSec = caption.startSec;
    final result = <CaptionItem>[];
    for (var i = 0; i < groups.length; i++) {
      elapsedCharacters += groups[i].runes.length;
      final endSec = i == groups.length - 1
          ? caption.endSec
          : caption.startSec + duration * elapsedCharacters / totalCharacters;
      result.add(CaptionItem(
        id: i == 0 ? caption.id : '${caption.id}_part${i + 1}',
        startSec: startSec,
        endSec: endSec,
        text: groups[i],
      ));
      startSec = endSec;
    }
    return result;
  }

  static Future<RetentionAuditReport> audit({
    required List<VideoClipItem> clips,
    required List<CaptionItem> captions,
    bool useLlm = false,
    void Function(String message, double progress)? onProgress,
  }) async {
    final notes = <String>[];
    final sortedCaptions = captions.map((caption) => caption.copy()).toList()
      ..sort((a, b) => a.startSec.compareTo(b.startSec));
    onProgress?.call('Scoring the opening hook...', 0.08);
    var hookScore = _scoreHook(sortedCaptions);
    final hookFindings = _hookFindings(sortedCaptions);
    var usedLlm = false;
    if (useLlm && AiToolsService.geminiApiKey.trim().isNotEmpty) {
      try {
        final text = await AiToolsService.agentGemini({
          'contents': [
            {
              'parts': [
                {
                  'text':
                      'Rate the first 10-second video hook from 0 to 10 using only this transcript. Evaluate clarity, curiosity/stakes, and whether there is a dead-air start. Return only JSON: {"score": number, "reason": "short"}.\n\n${_firstTenSeconds(sortedCaptions)}'
                }
              ]
            }
          ],
          'generationConfig': {'temperature': 0.1},
        });
        final decoded = AgentJson.tryDecodeAny(text);
        if (decoded is Map && decoded['score'] is num) {
          hookScore =
              (decoded['score'] as num).toDouble().clamp(0.0, 10.0).toDouble();
          final reason = decoded['reason'];
          if (reason is String && reason.trim().isNotEmpty) {
            hookFindings.add('AI review: ${reason.trim()}');
          }
          usedLlm = true;
        } else {
          notes.add('Optional AI hook scoring returned no valid score; used offline heuristic.');
        }
      } catch (error) {
        notes.add('Optional AI hook scoring failed; used offline heuristic: $error');
      }
    }

    onProgress?.call('Analyzing silence and timeline pacing...', 0.25);
    final silenceDurations = <double>[];
    var analyzedAudio = false;
    final audioCueCache = <String, List<AudioCue>>{};
    for (var i = 0; i < clips.length; i++) {
      final clip = clips[i];
      if (clip.isAudioMuted || clip.path.isEmpty) {
        continue;
      }
      try {
        var cues = audioCueCache[clip.path];
        if (cues == null) {
          final result = await AudioCueAnalyzerService.analyzeAudioCues(
            clip.path,
            silenceThresholdDb: -34.0,
            minPauseMs: 800,
            minSilenceMs: 800,
            onProgress: (message, progress) => onProgress?.call(
              'Clip ${i + 1}/${clips.length}: $message',
              (0.25 + progress * 0.45).clamp(0.25, 0.70).toDouble(),
            ),
          );
          cues = result.cues;
          audioCueCache[clip.path] = cues;
        }
        analyzedAudio = true;
        for (final cue in cues) {
          if (cue.type != AudioCueType.silence) continue;
          final playbackSpeed =
              clip.speed.isFinite && clip.speed > 0.0 ? clip.speed : 1.0;
          final timelineStart =
              clip.startSec + (cue.startSec - clip.trimStartSec) / playbackSpeed;
          final timelineEnd =
              clip.startSec + (cue.endSec - clip.trimStartSec) / playbackSpeed;
          if (timelineEnd - timelineStart <= 0.8) continue;
          if (timelineStart >= clip.startSec - 0.01 &&
              timelineEnd <= clip.endSec + 0.01) {
            silenceDurations.add(timelineEnd - timelineStart);
          }
        }
      } catch (error) {
        notes.add('Audio silence analysis unavailable for ${clip.name}: $error');
      }
    }
    final orderedClips = List<VideoClipItem>.of(clips)
      ..sort((a, b) => a.startSec.compareTo(b.startSec));
    final interClipGapRanges = <({double start, double end})>[];
    for (var i = 1; i < orderedClips.length; i++) {
      final gapStart = orderedClips[i - 1].endSec;
      final gapEnd = orderedClips[i].startSec;
      if (gapEnd - gapStart > 0.8) {
        silenceDurations.add(gapEnd - gapStart);
        interClipGapRanges.add((start: gapStart, end: gapEnd));
      }
    }
    if (!analyzedAudio) {
      for (var i = 1; i < sortedCaptions.length; i++) {
        final gapStart = sortedCaptions[i - 1].endSec;
        final gapEnd = sortedCaptions[i].startSec;
        final gap = gapEnd - gapStart;
        final overlapsClipGap = interClipGapRanges.any(
          (range) => gapStart < range.end && gapEnd > range.start,
        );
        if (gap > 0.8 && !overlapsClipGap) silenceDurations.add(gap);
      }
      notes.add('Pacing fallback: estimated gaps from caption timing because audio analysis was unavailable.');
    }
    final longShots = clips.where((clip) => clip.durationSec > 8.0).length;
    final pacingPenalty = math.min(
      8.0,
      silenceDurations.length * 0.7 +
          longShots * 0.8 +
          (silenceDurations.isEmpty
              ? 0.0
              : silenceDurations.reduce(
                    (a, b) => math.max(a, b).toDouble(),
                  ) *
                  0.15),
    );
    final pacingScore = (10.0 - pacingPenalty).clamp(0.0, 10.0).toDouble();
    final pacingFindings = <String>[
      if (silenceDurations.isNotEmpty)
        '${silenceDurations.length} silence/gap(s) longer than 0.8 s; longest ${silenceDurations.reduce((a, b) => math.max(a, b).toDouble()).toStringAsFixed(1)} s.',
      if (longShots > 0)
        '$longShots timeline clip(s) exceed 8 s without a cut (static-shot proxy).',
      if (silenceDurations.isEmpty && longShots == 0)
        'No long detected silence or uncut clip found.',
    ];

    onProgress?.call('Checking caption readability...', 0.75);
    final readability = _scoreCaptions(sortedCaptions);
    final hook = RetentionCategoryScore(
      title: 'First 10-Second Hook',
      score: hookScore,
      summary: hookScore >= 7
          ? 'The opening is reasonably engaging.'
          : 'The opening needs a clearer promise or faster start.',
      findings: hookFindings,
    );
    final pacing = RetentionCategoryScore(
      title: 'Pacing & Silence',
      score: pacingScore,
      summary: pacingScore >= 7
          ? 'Pacing is generally tight.'
          : 'Long gaps or extended clips may slow retention.',
      findings: pacingFindings,
    );
    final captionScore = readability.$1;
    final captionBreakdown = RetentionCategoryScore(
      title: 'Caption Readability',
      score: captionScore,
      summary: captionScore >= 7
          ? 'Captions are mostly comfortable to read.'
          : 'Some captions are dense or stay on screen too briefly.',
      findings: readability.$2,
    );
    onProgress?.call('Retention audit complete.', 1.0);
    return RetentionAuditReport(
      score: ((hook.score + pacing.score + captionBreakdown.score) / 3.0)
          .clamp(0.0, 10.0)
          .toDouble(),
      hook: hook,
      pacing: pacing,
      captions: captionBreakdown,
      usedLlm: usedLlm,
      notes: notes,
    );
  }

  static double _scoreHook(List<CaptionItem> captions) {
    final firstTen = captions.where((caption) => caption.startSec < 10.0).toList();
    final text = firstTen.map((caption) => caption.text).join(' ').trim();
    if (text.isEmpty) return 1.0;
    final firstStart = firstTen.first.startSec;
    final words = text.split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
    final wordCount = words.length;
    final lower = text.toLowerCase();
    final curiosity = _hasCuriosityCue(lower);
    final stakes = _hasStakesCue(lower);
    var score = 3.2 +
        math.min(2.0, wordCount / 12.0) +
        (curiosity ? 1.8 : 0.0) +
        (stakes ? 1.5 : 0.0);
    if (firstStart > 0.8) score -= math.min(3.0, firstStart);
    if (wordCount < 4) score -= 1.2;
    return score.clamp(0.0, 10.0).toDouble();
  }

  static List<String> _hookFindings(List<CaptionItem> captions) {
    final firstTen = captions.where((caption) => caption.startSec < 10.0).toList();
    if (firstTen.isEmpty) {
      return ['No captions are available in the first 10 seconds.'];
    }
    final findings = <String>[];
    if (firstTen.first.startSec > 0.8) {
      findings.add('First caption begins at ${firstTen.first.startSec.toStringAsFixed(1)} s; check the opening dead air.');
    }
    final text = firstTen.map((caption) => caption.text).join(' ').trim();
    if (text.split(RegExp(r'\s+')).length < 8) {
      findings.add('Opening transcript is very short; state the topic or promise sooner.');
    }
    final lower = text.toLowerCase();
    if (!_hasCuriosityCue(lower)) {
      findings.add('Consider adding a curiosity gap or specific question.');
    }
    if (findings.isEmpty) findings.add('Opening has a prompt start and enough transcript to establish context.');
    return findings;
  }

  static bool _hasCuriosityCue(String text) =>
      RegExp(
        r'\b(why|how|secret|mistake|truth|never|surprising|imagine|what if|because)\b',
      ).hasMatch(text) ||
      const ['کیوں', 'کیسے', 'راز', 'غلطی', 'حقیقت', 'کبھی نہیں', 'کیا ہوگا']
          .any((cue) => text.contains(cue));

  static bool _hasStakesCue(String text) =>
      RegExp(
        r'\b(lose|save|danger|risk|fail|win|change|problem|result|cost|you)\b',
      ).hasMatch(text) ||
      const ['کھو', 'بچ', 'خطر', 'ناکام', 'جیت', 'تبدیل', 'مسئلہ', 'نتیجہ', 'قیمت', 'آپ']
          .any((cue) => text.contains(cue));

  static String _firstTenSeconds(List<CaptionItem> captions) => captions
      .where((caption) => caption.startSec < 10.0)
      .map((caption) =>
          '[${caption.startSec.toStringAsFixed(1)}s] ${caption.text}')
      .join('\n');

  static (double, List<String>) _scoreCaptions(List<CaptionItem> captions) {
    if (captions.isEmpty) {
      return (5.0, ['No captions available; score is provisional.']);
    }
    var longLineCount = 0;
    var fastReadCount = 0;
    var longBlockCount = 0;
    var maxCps = 0.0;
    var maxLineLength = 0;
    for (final caption in captions) {
      final lines = caption.text.split(RegExp(r'\r?\n'));
      final lineLength = lines
          .map((line) => line.trim().length)
          .fold<int>(0, (a, b) => a > b ? a : b);
      maxLineLength = math.max(maxLineLength, lineLength).toInt();
      if (lineLength > 42) longLineCount++;
      final cps = caption.text.runes.length /
          math.max(0.15, caption.durationSec);
      maxCps = math.max(maxCps, cps).toDouble();
      if (cps > 18.0) fastReadCount++;
      if (caption.durationSec > 6.0 || caption.text.split(RegExp(r'\s+')).length > 14) {
        longBlockCount++;
      }
    }
    final penalty = math.min(
      8.0,
      longLineCount * 0.9 + fastReadCount * 0.8 + longBlockCount * 0.7,
    );
    final findings = <String>[
      if (longLineCount > 0)
        '$longLineCount caption(s) have lines over 42 characters (max $maxLineLength).',
      if (fastReadCount > 0)
        '$fastReadCount caption(s) exceed 18 characters per second (max ${maxCps.toStringAsFixed(1)} CPS).',
      if (longBlockCount > 0)
        '$longBlockCount caption block(s) are over 6 s or 14 words.',
      if (longLineCount == 0 && fastReadCount == 0 && longBlockCount == 0)
        'No unusually long lines, fast reading rates, or oversized blocks found.',
    ];
    return ((10.0 - penalty).clamp(0.0, 10.0).toDouble(), findings);
  }
}
