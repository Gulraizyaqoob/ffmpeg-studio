import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import 'ai_tools_service.dart';
import 'ffmpeg_service.dart';

/// Selectable transcription backend in AI Settings.
enum TranscriptionEngine {
  localWhisperFfmpegCues,
  elevenLabsApi,
}

extension TranscriptionEngineMeta on TranscriptionEngine {
  String get id => switch (this) {
        TranscriptionEngine.localWhisperFfmpegCues => 'local_whisper_ffmpeg',
        TranscriptionEngine.elevenLabsApi => 'elevenlabs_api',
      };

  String get displayName => switch (this) {
        TranscriptionEngine.localWhisperFfmpegCues =>
          'Local Whisper + FFmpeg Audio Cues (Free/Offline)',
        TranscriptionEngine.elevenLabsApi =>
          'ElevenLabs Transcription API (Optional)',
      };

  static TranscriptionEngine fromId(String? raw) {
    if (raw == 'elevenlabs_api') return TranscriptionEngine.elevenLabsApi;
    return TranscriptionEngine.localWhisperFfmpegCues;
  }
}

/// Acoustic / non-speech cue category merged into [EnrichedTranscript].
enum AudioCueType {
  pause,
  silence,
  breath,
  laughter,
  applause,
  music,
  audioEvent,
}

/// A single millisecond-accurate acoustic event or pause/breath gap.
class AudioCue {
  final AudioCueType type;
  final int startMs;
  final int endMs;
  final double? rmsDb;
  final String label;
  final String source; // ffmpeg_silencedetect | ffmpeg_rms | elevenlabs | gap

  const AudioCue({
    required this.type,
    required this.startMs,
    required this.endMs,
    this.rmsDb,
    required this.label,
    required this.source,
  });

  int get durationMs => math.max(0, endMs - startMs);
  double get startSec => startMs / 1000.0;
  double get endSec => endMs / 1000.0;
  double get durationSec => durationMs / 1000.0;
  int get midpointMs => ((startMs + endMs) / 2.0).round();

  /// Inline prompt marker e.g. `[PAUSE 0.8s]`, `[SILENCE 1.5s]`, `[BREATH]`, `[LAUGHTER]`.
  String get inlineTag {
    switch (type) {
      case AudioCueType.pause:
        return '[PAUSE ${durationSec.toStringAsFixed(1)}s]';
      case AudioCueType.silence:
        return '[SILENCE ${durationSec.toStringAsFixed(1)}s]';
      case AudioCueType.breath:
        return '[BREATH]';
      case AudioCueType.laughter:
        return '[LAUGHTER]';
      case AudioCueType.applause:
        return '[APPLAUSE]';
      case AudioCueType.music:
        return '[MUSIC]';
      case AudioCueType.audioEvent:
        final clean = label
            .replaceAll(RegExp(r'[\[\]\(\)]'), '')
            .trim()
            .toUpperCase();
        return '[${clean.isEmpty ? "AUDIO_EVENT" : clean}]';
    }
  }

  AudioCue offsetByMs(int deltaMs) => AudioCue(
        type: type,
        startMs: math.max(0, startMs + deltaMs),
        endMs: math.max(0, endMs + deltaMs),
        rmsDb: rmsDb,
        label: label,
        source: source,
      );

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'tag': inlineTag,
        'startMs': startMs,
        'endMs': endMs,
        'durationMs': durationMs,
        if (rmsDb != null) 'rmsDb': double.parse(rmsDb!.toStringAsFixed(1)),
        'label': label,
        'source': source,
      };

  factory AudioCue.fromJson(Map<String, dynamic> json) {
    final typeName = '${json['type'] ?? 'pause'}';
    final parsedType = AudioCueType.values.firstWhere(
      (e) => e.name == typeName,
      orElse: () => AudioCueType.pause,
    );
    return AudioCue(
      type: parsedType,
      startMs: (json['startMs'] as num?)?.round() ?? 0,
      endMs: (json['endMs'] as num?)?.round() ?? 0,
      rmsDb: (json['rmsDb'] as num?)?.toDouble(),
      label: '${json['label'] ?? ''}',
      source: '${json['source'] ?? 'ffmpeg_silencedetect'}',
    );
  }
}

/// Word-level timestamp from local Whisper (`-ojf`) or ElevenLabs Scribe.
class TranscriptWord {
  final String text;
  final int startMs;
  final int endMs;
  final double? confidence;
  final String? speakerId;

  const TranscriptWord({
    required this.text,
    required this.startMs,
    required this.endMs,
    this.confidence,
    this.speakerId,
  });

  double get startSec => startMs / 1000.0;
  double get endSec => endMs / 1000.0;

  TranscriptWord offsetByMs(int deltaMs) => TranscriptWord(
        text: text,
        startMs: math.max(0, startMs + deltaMs),
        endMs: math.max(0, endMs + deltaMs),
        confidence: confidence,
        speakerId: speakerId,
      );

  Map<String, dynamic> toJson() => {
        'text': text,
        'startMs': startMs,
        'endMs': endMs,
        if (confidence != null)
          'confidence': double.parse(confidence!.toStringAsFixed(3)),
        if (speakerId != null && speakerId!.isNotEmpty) 'speakerId': speakerId,
      };

  factory TranscriptWord.fromJson(Map<String, dynamic> json) => TranscriptWord(
        text: '${json['text'] ?? ''}',
        startMs: (json['startMs'] as num?)?.round() ?? 0,
        endMs: (json['endMs'] as num?)?.round() ?? 0,
        confidence: (json['confidence'] as num?)?.toDouble(),
        speakerId: json['speakerId'] as String?,
      );
}

/// A single timeline-aligned segment combining words + inline acoustic cues
/// and natural safe cut points (before/after speech) to prevent harsh jump cuts.
class EnrichedTranscriptSegment {
  final int index;
  final int startMs;
  final int endMs;
  final String plainText;
  final String enrichedText;
  final List<TranscriptWord> words;
  final List<AudioCue> cues;
  final int? safeCutBeforeMs;
  final int? safeCutAfterMs;

  const EnrichedTranscriptSegment({
    required this.index,
    required this.startMs,
    required this.endMs,
    required this.plainText,
    required this.enrichedText,
    required this.words,
    required this.cues,
    this.safeCutBeforeMs,
    this.safeCutAfterMs,
  });

  double get startSec => startMs / 1000.0;
  double get endSec => endMs / 1000.0;

  EnrichedTranscriptSegment offsetByMs(int deltaMs) =>
      EnrichedTranscriptSegment(
        index: index,
        startMs: math.max(0, startMs + deltaMs),
        endMs: math.max(0, endMs + deltaMs),
        plainText: plainText,
        enrichedText: enrichedText,
        words: [for (final w in words) w.offsetByMs(deltaMs)],
        cues: [for (final c in cues) c.offsetByMs(deltaMs)],
        safeCutBeforeMs:
            safeCutBeforeMs != null ? math.max(0, safeCutBeforeMs! + deltaMs) : null,
        safeCutAfterMs:
            safeCutAfterMs != null ? math.max(0, safeCutAfterMs! + deltaMs) : null,
      );

  Map<String, dynamic> toJson() => {
        'index': index,
        'startMs': startMs,
        'endMs': endMs,
        'plainText': plainText,
        'enrichedText': enrichedText,
        'words': [for (final w in words) w.toJson()],
        'cues': [for (final c in cues) c.toJson()],
        if (safeCutBeforeMs != null) 'safeCutBeforeMs': safeCutBeforeMs,
        if (safeCutAfterMs != null) 'safeCutAfterMs': safeCutAfterMs,
      };

  factory EnrichedTranscriptSegment.fromJson(Map<String, dynamic> json) =>
      EnrichedTranscriptSegment(
        index: (json['index'] as num?)?.round() ?? 0,
        startMs: (json['startMs'] as num?)?.round() ?? 0,
        endMs: (json['endMs'] as num?)?.round() ?? 0,
        plainText: '${json['plainText'] ?? ''}',
        enrichedText: '${json['enrichedText'] ?? ''}',
        words: [
          for (final w in (json['words'] as List? ?? const []))
            if (w is Map) TranscriptWord.fromJson(Map<String, dynamic>.from(w)),
        ],
        cues: [
          for (final c in (json['cues'] as List? ?? const []))
            if (c is Map) AudioCue.fromJson(Map<String, dynamic>.from(c)),
        ],
        safeCutBeforeMs: (json['safeCutBeforeMs'] as num?)?.round(),
        safeCutAfterMs: (json['safeCutAfterMs'] as num?)?.round(),
      );
}

/// Structured transcript merging word-level timestamps with exact millisecond
/// audio cues (`[PAUSE 0.8s]`, `[SILENCE 1.5s]`, `[BREATH]`, `[LAUGHTER]`).
class EnrichedTranscript {
  final String engine;
  final String language;
  final String mediaPath;
  final int durationMs;
  final double meanVolumeDb;
  final double noiseFloorDb;
  final List<TranscriptWord> words;
  final List<AudioCue> cues;
  final List<EnrichedTranscriptSegment> segments;
  final String enrichedText;

  const EnrichedTranscript({
    required this.engine,
    required this.language,
    required this.mediaPath,
    required this.durationMs,
    required this.meanVolumeDb,
    required this.noiseFloorDb,
    required this.words,
    required this.cues,
    required this.segments,
    required this.enrichedText,
  });

  int get pauseCount =>
      cues.where((c) => c.type == AudioCueType.pause).length;
  int get silenceCount =>
      cues.where((c) => c.type == AudioCueType.silence).length;
  int get breathCount =>
      cues.where((c) => c.type == AudioCueType.breath).length;
  int get eventCount => cues
      .where((c) =>
          c.type == AudioCueType.laughter ||
          c.type == AudioCueType.applause ||
          c.type == AudioCueType.music ||
          c.type == AudioCueType.audioEvent)
      .length;

  EnrichedTranscript offsetBySec(double deltaSec) {
    final deltaMs = (deltaSec * 1000.0).round();
    if (deltaMs == 0) return this;
    return EnrichedTranscript(
      engine: engine,
      language: language,
      mediaPath: mediaPath,
      durationMs: durationMs,
      meanVolumeDb: meanVolumeDb,
      noiseFloorDb: noiseFloorDb,
      words: [for (final w in words) w.offsetByMs(deltaMs)],
      cues: [for (final c in cues) c.offsetByMs(deltaMs)],
      segments: [for (final s in segments) s.offsetByMs(deltaMs)],
      enrichedText: enrichedText,
    );
  }

  Map<String, dynamic> toJson() => {
        'engine': engine,
        'language': language,
        'mediaPath': mediaPath,
        'durationMs': durationMs,
        'meanVolumeDb': double.parse(meanVolumeDb.toStringAsFixed(1)),
        'noiseFloorDb': double.parse(noiseFloorDb.toStringAsFixed(1)),
        'summary': {
          'wordCount': words.length,
          'cueCount': cues.length,
          'pauses': pauseCount,
          'silences': silenceCount,
          'breaths': breathCount,
          'audioEvents': eventCount,
        },
        'enrichedText': enrichedText,
        'segments': [for (final s in segments) s.toJson()],
        'cues': [for (final c in cues) c.toJson()],
        'words': [for (final w in words) w.toJson()],
      };

  String toJsonString({bool pretty = false}) => pretty
      ? const JsonEncoder.withIndent('  ').convert(toJson())
      : jsonEncode(toJson());

  factory EnrichedTranscript.fromJson(Map<String, dynamic> json) =>
      EnrichedTranscript(
        engine: '${json['engine'] ?? 'local_whisper_ffmpeg'}',
        language: '${json['language'] ?? 'auto'}',
        mediaPath: '${json['mediaPath'] ?? ''}',
        durationMs: (json['durationMs'] as num?)?.round() ?? 0,
        meanVolumeDb: (json['meanVolumeDb'] as num?)?.toDouble() ?? -24.0,
        noiseFloorDb: (json['noiseFloorDb'] as num?)?.toDouble() ?? -46.0,
        enrichedText: '${json['enrichedText'] ?? ''}',
        words: [
          for (final w in (json['words'] as List? ?? const []))
            if (w is Map) TranscriptWord.fromJson(Map<String, dynamic>.from(w)),
        ],
        cues: [
          for (final c in (json['cues'] as List? ?? const []))
            if (c is Map) AudioCue.fromJson(Map<String, dynamic>.from(c)),
        ],
        segments: [
          for (final s in (json['segments'] as List? ?? const []))
            if (s is Map)
              EnrichedTranscriptSegment.fromJson(Map<String, dynamic>.from(s)),
        ],
      );

  /// Compact, high-signal prompt representation passed to the AI editing agent.
  /// Includes exact timestamps, inline `[PAUSE Xs]` / `[SILENCE Xs]` / `[BREATH]`
  /// markers, and natural cut boundaries so cuts never clip words or breaths.
  String toAgentPromptText({int maxSegments = 140}) {
    final b = StringBuffer();
    b.writeln(
      'Enriched Transcript (engine=$engine | cues: $pauseCount pauses, $silenceCount silences, $breathCount breaths${eventCount > 0 ? ', $eventCount audio events' : ''}):',
    );
    if (segments.length <= maxSegments) {
      for (final seg in segments) {
        final cutHint = (seg.safeCutBeforeMs != null || seg.safeCutAfterMs != null)
            ? ' {safeCut:${seg.safeCutBeforeMs != null ? (seg.safeCutBeforeMs! / 1000.0).toStringAsFixed(2) : '-'}..${seg.safeCutAfterMs != null ? (seg.safeCutAfterMs! / 1000.0).toStringAsFixed(2) : '-'}}'
            : '';
        b.writeln(
          '#${seg.index} [${seg.startSec.toStringAsFixed(2)}-${seg.endSec.toStringAsFixed(2)}] ${seg.enrichedText}$cutHint',
        );
      }
    } else {
      // Group into ~10s blocks for long videos while preserving inline cues
      var blockStart = segments.first.startSec;
      var blockEnd = segments.first.endSec;
      final buf = StringBuffer();
      var count = 0;
      for (final seg in segments) {
        if (seg.startSec - blockStart >= 10.0 && buf.isNotEmpty) {
          b.writeln(
            '[${blockStart.toStringAsFixed(2)}-${blockEnd.toStringAsFixed(2)}] ${buf.toString().trim()}',
          );
          buf.clear();
          blockStart = seg.startSec;
          count++;
          if (count >= 240) {
            b.writeln('... (${segments.length} total segments)');
            break;
          }
        }
        blockEnd = seg.endSec;
        buf.write('${seg.enrichedText} ');
      }
      if (buf.isNotEmpty && count < 240) {
        b.writeln(
          '[${blockStart.toStringAsFixed(2)}-${blockEnd.toStringAsFixed(2)}] ${buf.toString().trim()}',
        );
      }
    }
    return b.toString().trimRight();
  }
}

/// Modular Audio Cue Analyzer, Whisper Word Merger & ElevenLabs Scribe Engine.
class AudioCueAnalyzerService {
  static TranscriptionEngine activeEngine =
      TranscriptionEngine.localWhisperFfmpegCues;
  static String elevenLabsApiKey =
      Platform.environment['ELEVENLABS_API_KEY'] ?? '';

  /// Latest word-level timestamps captured from local Whisper (`-ojf`).
  static List<TranscriptWord> lastWhisperWords = const [];

  /// Latest merged EnrichedTranscript available to the editor & AI agent.
  static EnrichedTranscript? lastEnrichedTranscript;

  static HttpClient? _activeClient;
  static bool _cancelRequested = false;

  static bool get isCancelRequested => _cancelRequested;

  static void cancelActiveTask() {
    _cancelRequested = true;
    try {
      _activeClient?.close(force: true);
    } catch (_) {}
    _activeClient = null;
  }

  static File _settingsFile() {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(appData, 'FFmpegStudioPro'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'ai_settings.json'));
  }

  /// Loads `transcriptionEngine` and `elevenLabsApiKey` from `ai_settings.json`.
  static void loadSettings() {
    try {
      final f = _settingsFile();
      if (!f.existsSync()) return;
      final data = jsonDecode(f.readAsStringSync(encoding: utf8));
      if (data is Map) {
        activeEngine = TranscriptionEngineMeta.fromId(
          data['transcriptionEngine'] as String?,
        );
        if (data['elevenLabsApiKey'] is String &&
            (data['elevenLabsApiKey'] as String).isNotEmpty) {
          elevenLabsApiKey = (data['elevenLabsApiKey'] as String).trim();
        }
      }
    } catch (_) {}
  }

  /// Merges `transcriptionEngine` and `elevenLabsApiKey` into `ai_settings.json`
  /// without disturbing existing Gemini or emoji preferences.
  static void saveSettings() {
    try {
      final f = _settingsFile();
      Map<String, dynamic> existing = {};
      if (f.existsSync()) {
        final decoded = jsonDecode(f.readAsStringSync(encoding: utf8));
        if (decoded is Map) {
          existing = Map<String, dynamic>.from(decoded);
        }
      }
      existing['transcriptionEngine'] = activeEngine.id;
      existing['elevenLabsApiKey'] = elevenLabsApiKey.trim();
      f.writeAsStringSync(jsonEncode(existing), encoding: utf8);
    } catch (_) {}
  }

  // ===========================================================================
  // 1. FFMPEG AUDIO CUE ANALYZER (silencedetect + adaptive RMS breath/pause)
  // ===========================================================================
  static Future<({
    List<AudioCue> cues,
    double meanVolumeDb,
    double noiseFloorDb,
    int durationMs,
  })> analyzeAudioCues(
    String mediaPath, {
    double silenceThresholdDb = -34.0,
    int minPauseMs = 280,
    int minSilenceMs = 1000,
    int minBreathMs = 140,
    int maxBreathMs = 580,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    onProgress?.call('Analyzing audio pauses, silences & breaths (FFmpeg)...', 0.10);

    final raw = await FFmpegService.analyzeAudioSilencesAndRms(
      mediaPath,
      silenceNoiseDb: silenceThresholdDb,
      minSilenceDurationSec: math.max<double>(0.18, minPauseMs / 1000.0),
      rmsWindowMs: 50,
      onProgress: (pVal) => onProgress?.call(
        'Analyzing audio cues (${(pVal * 100).round()}%)...',
        (0.10 + pVal * 0.70).clamp(0.10, 0.80).toDouble(),
      ),
    );

    final cues = <AudioCue>[];

    // Estimate adaptive noise floor & active speech RMS from 50ms RMS samples
    double noiseFloorDb = silenceThresholdDb - 10.0;
    double speechRmsDb = raw.meanVolumeDb.clamp(-32.0, -6.0).toDouble();
    if (raw.rmsSamples.length >= 10) {
      final sorted = [for (final s in raw.rmsSamples) s.rmsDb]..sort();
      final p12 = sorted[(sorted.length * 0.12).floor().clamp(0, sorted.length - 1).toInt()];
      final p80 = sorted[(sorted.length * 0.80).floor().clamp(0, sorted.length - 1).toInt()];
      noiseFloorDb = p12.clamp(-80.0, -28.0).toDouble();
      speechRmsDb = math.max<double>(noiseFloorDb + 12.0, p80).clamp(-34.0, -4.0).toDouble();
    }

    double? avgRmsInRange(int startMs, int endMs) {
      if (raw.rmsSamples.isEmpty) return null;
      double sum = 0.0;
      int cnt = 0;
      for (final s in raw.rmsSamples) {
        if (s.timeMs >= startMs && s.timeMs <= endMs) {
          sum += s.rmsDb;
          cnt++;
        }
      }
      return cnt > 0 ? sum / cnt : null;
    }

    // 1A. Classify FFmpeg silencedetect spans into SILENCE vs PAUSE
    for (final s in raw.silences) {
      if (s.durationMs < minPauseMs) continue;
      final isSilence = s.durationMs >= minSilenceMs;
      final avgDb = avgRmsInRange(s.startMs, s.endMs);
      cues.add(AudioCue(
        type: isSilence ? AudioCueType.silence : AudioCueType.pause,
        startMs: s.startMs,
        endMs: s.endMs,
        rmsDb: avgDb,
        label: isSilence ? 'silence' : 'pause',
        source: 'ffmpeg_silencedetect',
      ));
    }

    // 1B. Detect low-energy BREATH gaps from the 50ms RMS envelope
    // A breath sits clearly above the noise floor yet well below active speech.
    if (raw.rmsSamples.length >= 8) {
      final breathLowDb = math.max<double>(noiseFloorDb + 2.5, -52.0);
      final breathHighDb = math.min<double>(speechRmsDb - 8.5, silenceThresholdDb + 8.0);
      if (breathHighDb > breathLowDb + 2.5) {
        int? runStartMs;
        double runSumDb = 0.0;
        int runCount = 0;

        bool overlapsExisting(int a, int b) {
          for (final c in cues) {
            if (a < c.endMs - 60 && b > c.startMs + 60) return true;
          }
          return false;
        }

        void flushBreath(int endMs) {
          if (runStartMs == null || runCount == 0) return;
          final dur = endMs - runStartMs!;
          if (dur >= minBreathMs &&
              dur <= maxBreathMs &&
              !overlapsExisting(runStartMs!, endMs)) {
            cues.add(AudioCue(
              type: AudioCueType.breath,
              startMs: runStartMs!,
              endMs: endMs,
              rmsDb: runSumDb / runCount,
              label: 'breath',
              source: 'ffmpeg_rms',
            ));
          }
          runStartMs = null;
          runSumDb = 0.0;
          runCount = 0;
        }

        for (int i = 0; i < raw.rmsSamples.length; i++) {
          final sample = raw.rmsSamples[i];
          final inBreathBand =
              sample.rmsDb >= breathLowDb && sample.rmsDb <= breathHighDb;
          if (inBreathBand) {
            runStartMs ??= sample.timeMs;
            runSumDb += sample.rmsDb;
            runCount++;
          } else {
            flushBreath(sample.timeMs);
          }
        }
        if (raw.rmsSamples.isNotEmpty) {
          flushBreath(raw.rmsSamples.last.timeMs + 50);
        }
      }
    }

    cues.sort((a, b) => a.startMs.compareTo(b.startMs));
    onProgress?.call(
      'Audio cue analysis complete (${cues.length} cues detected).',
      1.0,
    );
    return (
      cues: cues,
      meanVolumeDb: raw.meanVolumeDb,
      noiseFloorDb: noiseFloorDb,
      durationMs: raw.durationMs,
    );
  }

  // ===========================================================================
  // 2. WHISPER WORD-LEVEL JSON PARSER (`whisper.cpp -ojf`) + FALLBACK
  // ===========================================================================
  static List<TranscriptWord> parseWhisperJsonWords(String jsonPath) {
    try {
      final f = File(jsonPath);
      if (!f.existsSync()) return const [];
      final rawText = utf8.decode(f.readAsBytesSync(), allowMalformed: true);
      final decoded = jsonDecode(rawText);
      if (decoded is! Map) return const [];
      final transcription = decoded['transcription'] as List?;
      if (transcription == null || transcription.isEmpty) return const [];

      final words = <TranscriptWord>[];
      final specialTokenRx = RegExp(r'^\[_?[A-Za-z0-9_:.]+\]$');

      for (final seg in transcription) {
        if (seg is! Map) continue;
        final tokens = seg['tokens'] as List?;
        if (tokens != null && tokens.isNotEmpty) {
          StringBuffer curText = StringBuffer();
          int? curStartMs;
          int curEndMs = 0;
          double probSum = 0.0;
          int probCnt = 0;

          void flushWord() {
            final w = curText.toString().trim();
            if (w.isNotEmpty && curStartMs != null) {
              words.add(TranscriptWord(
                text: w,
                startMs: curStartMs!,
                endMs: math.max(curStartMs! + 40, curEndMs),
                confidence: probCnt > 0 ? probSum / probCnt : null,
              ));
            }
            curText = StringBuffer();
            curStartMs = null;
            curEndMs = 0;
            probSum = 0.0;
            probCnt = 0;
          }

          for (final tok in tokens) {
            if (tok is! Map) continue;
            final rawTok = '${tok['text'] ?? ''}';
            final trimmed = rawTok.trim();
            if (trimmed.isEmpty || specialTokenRx.hasMatch(trimmed)) continue;

            final offsets = tok['offsets'] as Map?;
            final fromMs = (offsets?['from'] as num?)?.round();
            final toMs = (offsets?['to'] as num?)?.round();
            final pVal = (tok['p'] as num?)?.toDouble();

            final startsNewWord =
                rawTok.startsWith(' ') || rawTok.startsWith('\n');
            if (startsNewWord && curText.isNotEmpty) {
              flushWord();
            }
            if (curStartMs == null && fromMs != null) {
              curStartMs = fromMs;
            }
            if (toMs != null && toMs >= curEndMs) {
              curEndMs = toMs;
            }
            if (pVal != null) {
              probSum += pVal;
              probCnt++;
            }
            curText.write(rawTok);
          }
          flushWord();
        } else {
          // Segment without tokens: interpolate words evenly across segment offsets
          final segText = '${seg['text'] ?? ''}'.trim();
          final offsets = seg['offsets'] as Map?;
          final fromMs = (offsets?['from'] as num?)?.round() ?? 0;
          final toMs = (offsets?['to'] as num?)?.round() ?? (fromMs + 500);
          words.addAll(_interpolateWords(segText, fromMs, toMs));
        }
      }
      return words;
    } catch (_) {
      return const [];
    }
  }

  static List<TranscriptWord> wordsFromCaptionsFallback(
    List<CaptionItem> captions,
  ) {
    final words = <TranscriptWord>[];
    for (final cap in captions) {
      final startMs = (cap.startSec * 1000.0).round();
      final endMs = math.max(startMs + 80, (cap.endSec * 1000.0).round());
      words.addAll(_interpolateWords(cap.text, startMs, endMs));
    }
    return words;
  }

  static List<TranscriptWord> _interpolateWords(
    String text,
    int startMs,
    int endMs,
  ) {
    final parts = text
        .replaceAll('\n', ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (parts.isEmpty) return const [];
    final totalMs = math.max(parts.length * 40, endMs - startMs);
    final totalChars = parts.fold<int>(0, (s, w) => s + math.max(1, w.length));
    final out = <TranscriptWord>[];
    double cursor = startMs.toDouble();
    for (int i = 0; i < parts.length; i++) {
      final share = math.max(1, parts[i].length) / math.max(1, totalChars);
      final wStart = cursor.round();
      final wEnd = i == parts.length - 1
          ? math.max(wStart + 40, endMs)
          : math.max(wStart + 40, (cursor + totalMs * share).round());
      out.add(TranscriptWord(text: parts[i], startMs: wStart, endMs: wEnd));
      cursor += totalMs * share;
    }
    return out;
  }

  // ===========================================================================
  // 3. MERGE WORDS + AUDIO CUES -> STRUCTURED EnrichedTranscript
  // ===========================================================================
  static EnrichedTranscript mergeWordsAndAudioCues({
    required String engine,
    required String language,
    required String mediaPath,
    required int durationMs,
    required List<TranscriptWord> words,
    required List<AudioCue> cues,
    List<CaptionItem> captions = const [],
    double meanVolumeDb = -24.0,
    double noiseFloorDb = -46.0,
  }) {
    final sortedWords = List<TranscriptWord>.from(words)
      ..sort((a, b) => a.startMs.compareTo(b.startMs));

    // De-duplicate & filter cues that overlap the middle of an active spoken word
    final filteredCues = <AudioCue>[];
    final sortedCues = List<AudioCue>.from(cues)
      ..sort((a, b) => a.startMs.compareTo(b.startMs));

    for (final cue in sortedCues) {
      if (cue.source == 'ffmpeg_rms' && cue.type == AudioCueType.breath) {
        // Only keep breaths that sit in a gap or at edge of a word, not mid-vowel
        final mid = cue.midpointMs;
        bool insideWord = false;
        for (final w in sortedWords) {
          if (mid > w.startMs + 50 && mid < w.endMs - 50) {
            insideWord = true;
            break;
          }
        }
        if (insideWord) continue;
      }
      if (filteredCues.isNotEmpty) {
        final prev = filteredCues.last;
        if (cue.startMs < prev.endMs - 40) {
          // Prefer ElevenLabs explicit audio events or longer silences over duplicates
          if (cue.source == 'elevenlabs' || cue.durationMs > prev.durationMs) {
            filteredCues[filteredCues.length - 1] = cue;
          }
          continue;
        }
      }
      filteredCues.add(cue);
    }

    // Build timeline segments either aligned with captions or grouped by pauses/words
    final segments = <EnrichedTranscriptSegment>[];
    final effectiveCaps = captions.isNotEmpty
        ? captions
        : _buildCaptionsFromWords(sortedWords);

    for (int i = 0; i < effectiveCaps.length; i++) {
      final cap = effectiveCaps[i];
      final segStartMs = (cap.startSec * 1000.0).round();
      final segEndMs = math.max(segStartMs + 50, (cap.endSec * 1000.0).round());
      final prevEndMs =
          i > 0 ? (effectiveCaps[i - 1].endSec * 1000.0).round() : 0;
      final nextStartMs = i + 1 < effectiveCaps.length
          ? (effectiveCaps[i + 1].startSec * 1000.0).round()
          : durationMs;

      final segWords = sortedWords
          .where((w) =>
              w.endMs > segStartMs - 40 && w.startMs < segEndMs + 40)
          .toList();

      // Include cues inside the segment AND any gap cues immediately after this segment
      // (up to nextStartMs) so inline markers appear naturally between segments!
      final segCues = <AudioCue>[];
      int? safeBeforeMs;
      int? safeAfterMs;

      for (final c in filteredCues) {
        final mid = c.midpointMs;
        // Cue right before this segment (safe cut-in midpoint)
        if (mid >= prevEndMs - 50 && mid <= segStartMs + 60) {
          if (c.type == AudioCueType.pause ||
              c.type == AudioCueType.silence ||
              c.type == AudioCueType.breath) {
            safeBeforeMs = c.midpointMs;
          }
          if (i == 0 && c.endMs <= segStartMs + 60) {
            segCues.add(c);
          }
        }
        // Cue inside this segment or in the trailing gap before the next segment
        if (mid > segStartMs + 60 && mid <= nextStartMs + 60) {
          segCues.add(c);
          if (mid >= segEndMs - 60 &&
              (c.type == AudioCueType.pause ||
                  c.type == AudioCueType.silence ||
                  c.type == AudioCueType.breath)) {
            safeAfterMs ??= c.midpointMs;
          }
        }
      }

      // Interleave words + cues strictly by millisecond start time
      final tokens = <({int ms, String text})>[];
      if (segWords.isNotEmpty) {
        for (final w in segWords) {
          tokens.add((ms: w.startMs, text: w.text));
        }
      } else {
        tokens.add((ms: segStartMs, text: cap.text.replaceAll('\n', ' ').trim()));
      }
      for (final c in segCues) {
        tokens.add((ms: c.startMs, text: c.inlineTag));
      }
      tokens.sort((a, b) => a.ms.compareTo(b.ms));

      final enrichedLine = tokens.map((t) => t.text).join(' ').trim();
      final plainLine = cap.text.replaceAll('\n', ' ').trim();

      segments.add(EnrichedTranscriptSegment(
        index: i,
        startMs: segStartMs,
        endMs: segEndMs,
        plainText: plainLine,
        enrichedText: enrichedLine.isEmpty ? plainLine : enrichedLine,
        words: segWords,
        cues: segCues,
        safeCutBeforeMs: safeBeforeMs,
        safeCutAfterMs: safeAfterMs,
      ));
    }

    // Build full inline enriched text chronologically
    final fullTokens = <({int ms, String text})>[
      for (final w in sortedWords) (ms: w.startMs, text: w.text),
      for (final c in filteredCues) (ms: c.startMs, text: c.inlineTag),
    ]..sort((a, b) => a.ms.compareTo(b.ms));

    final enrichedText = fullTokens.isNotEmpty
        ? fullTokens.map((t) => t.text).join(' ').trim()
        : segments.map((s) => s.enrichedText).join(' ').trim();

    return EnrichedTranscript(
      engine: engine,
      language: language,
      mediaPath: mediaPath,
      durationMs: durationMs,
      meanVolumeDb: meanVolumeDb,
      noiseFloorDb: noiseFloorDb,
      words: sortedWords,
      cues: filteredCues,
      segments: segments,
      enrichedText: enrichedText,
    );
  }

  static List<CaptionItem> _buildCaptionsFromWords(
    List<TranscriptWord> words, {
    int maxWordsPerLine = 8,
    int maxGapMs = 650,
  }) {
    if (words.isEmpty) return const [];
    final caps = <CaptionItem>[];
    final buf = <TranscriptWord>[];

    void flush() {
      if (buf.isEmpty) return;
      final startSec = buf.first.startSec;
      final endSec = math.max<double>(startSec + 0.15, buf.last.endSec);
      caps.add(CaptionItem(
        id: 'cap_el_${caps.length}_${buf.first.startMs}',
        startSec: startSec,
        endSec: endSec,
        text: buf.map((w) => w.text).join(' ').trim(),
      ));
      buf.clear();
    }

    for (final w in words) {
      if (buf.isNotEmpty) {
        final gapMs = w.startMs - buf.last.endMs;
        final endsSentence = RegExp(r'[.!?؟۔]$').hasMatch(buf.last.text);
        if (gapMs >= maxGapMs || buf.length >= maxWordsPerLine || endsSentence) {
          flush();
        }
      }
      buf.add(w);
    }
    flush();
    return caps;
  }

  // ===========================================================================
  // 4. ELEVENLABS TRANSCRIPTION API (SCRIBE v1 WITH AUDIO EVENT TAGS)
  // ===========================================================================
  static Future<({bool ok, String message})> testElevenLabsApiKey(
    String apiKey,
  ) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      return (ok: false, message: 'ElevenLabs API key is empty.');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(
        Uri.parse('https://api.elevenlabs.io/v1/user'),
      );
      req.headers.set('xi-api-key', key);
      final res = await req.close().timeout(const Duration(seconds: 12));
      final body = await res.transform(const Utf8Decoder(allowMalformed: true)).join();
      if (res.statusCode == 200) {
        return (
          ok: true,
          message: 'Connected to ElevenLabs API! Ready for Scribe Transcription.',
        );
      }
      return (
        ok: false,
        message: 'ElevenLabs API returned HTTP ${res.statusCode}: ${body.length > 180 ? body.substring(0, 180) : body}',
      );
    } catch (e) {
      return (ok: false, message: 'Connection failed: $e');
    } finally {
      client.close(force: true);
    }
  }

  static Future<({
    String srtPath,
    List<CaptionItem> captions,
    EnrichedTranscript enrichedTranscript,
  })> transcribeWithElevenLabs(
    String mediaPath, {
    required String apiKey,
    String language = 'auto',
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final key = apiKey.trim();
    if (key.isEmpty) {
      throw Exception(
        'ElevenLabs API key is empty. Enter your key in AI Settings or switch to Local Whisper + FFmpeg.',
      );
    }

    final tempDir = await Directory.systemTemp.createTemp('ff_elevenlabs_');
    final tempMp3 = p.join(tempDir.path, 'audio_16k.mp3');

    try {
      onProgress?.call('ElevenLabs (1/3): Extracting compact 16kHz audio...', 0.12);
      final proc = await Process.run(FFmpegService.ffmpegPath, [
        '-y',
        '-i',
        mediaPath,
        '-vn',
        '-ar',
        '16000',
        '-ac',
        '1',
        '-b:a',
        '64k',
        tempMp3,
      ]);
      if (_cancelRequested) throw Exception('Cancelled by user.');
      if (proc.exitCode != 0 || !File(tempMp3).existsSync()) {
        throw Exception('Could not extract audio for ElevenLabs API.');
      }

      onProgress?.call(
        'ElevenLabs (2/3): Transcribing with Scribe + Audio Event Tags...',
        0.35,
      );

      final audioBytes = await File(tempMp3).readAsBytes();
      final boundary =
          '----FFmpegStudioBoundary${DateTime.now().millisecondsSinceEpoch}';
      final bodyBuilder = BytesBuilder(copy: false);

      void addField(String name, String value) {
        bodyBuilder.add(utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="$name"\r\n\r\n'
          '$value\r\n',
        ));
      }

      addField('model_id', 'scribe_v1');
      addField('tag_audio_events', 'true');
      addField('timestamps_granularity', 'word');
      if (language != 'auto' && language.isNotEmpty) {
        final iso = AiToolsService.resolveWhisperLangCode(language);
        if (iso != 'auto' && iso.isNotEmpty) {
          addField('language_code', iso);
        }
      }

      bodyBuilder.add(utf8.encode(
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="file"; filename="audio.mp3"\r\n'
        'Content-Type: audio/mpeg\r\n\r\n',
      ));
      bodyBuilder.add(audioBytes);
      bodyBuilder.add(utf8.encode('\r\n--$boundary--\r\n'));

      final payloadBytes = bodyBuilder.takeBytes();
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 25);
      _activeClient = client;

      final req = await client.postUrl(
        Uri.parse('https://api.elevenlabs.io/v1/speech-to-text'),
      );
      req.headers.set('xi-api-key', key);
      req.headers.set(
        HttpHeaders.contentTypeHeader,
        'multipart/form-data; boundary=$boundary',
      );
      req.contentLength = payloadBytes.length;
      req.add(payloadBytes);

      final res = await req.close().timeout(const Duration(minutes: 4));
      final respBody =
          await res.transform(const Utf8Decoder(allowMalformed: true)).join();
      client.close(force: true);
      _activeClient = null;

      if (_cancelRequested) throw Exception('Cancelled by user.');
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception(
          'ElevenLabs API error (${res.statusCode}): ${respBody.length > 260 ? respBody.substring(0, 260) : respBody}',
        );
      }

      onProgress?.call(
        'ElevenLabs (3/3): Mapping audio events (laughter, pauses, breaths)...',
        0.78,
      );

      final parsed = jsonDecode(respBody);
      if (parsed is! Map) {
        throw Exception('Unexpected JSON response from ElevenLabs API.');
      }

      final rawWords = parsed['words'] as List? ?? const [];
      final words = <TranscriptWord>[];
      final cues = <AudioCue>[];
      int maxEndMs = 0;

      for (final item in rawWords) {
        if (item is! Map) continue;
        final type = '${item['type'] ?? 'word'}'.toLowerCase();
        final text = '${item['text'] ?? ''}'.trim();
        final startSec = (item['start'] as num?)?.toDouble() ?? 0.0;
        final endSec = (item['end'] as num?)?.toDouble() ?? startSec;
        final startMs = (startSec * 1000.0).round().clamp(0, 86400000).toInt();
        final endMs = math.max<int>(
          startMs + 20,
          (endSec * 1000.0).round().clamp(0, 86400000).toInt(),
        );
        if (endMs > maxEndMs) maxEndMs = endMs;

        if (type == 'word' && text.isNotEmpty) {
          // Detect natural pause/silence gaps between spoken words
          if (words.isNotEmpty) {
            final gapMs = startMs - words.last.endMs;
            if (gapMs >= 300) {
              cues.add(AudioCue(
                type: gapMs >= 1000 ? AudioCueType.silence : AudioCueType.pause,
                startMs: words.last.endMs,
                endMs: startMs,
                label: gapMs >= 1000 ? 'silence' : 'pause',
                source: 'elevenlabs',
              ));
            }
          }
          words.add(TranscriptWord(
            text: text,
            startMs: startMs,
            endMs: endMs,
            speakerId: item['speaker_id'] as String?,
          ));
        } else if (type == 'audio_event' && text.isNotEmpty) {
          cues.add(_mapElevenLabsAudioEvent(text, startMs, endMs));
        }
      }

      // Fallback if API returned plain text without word array
      if (words.isEmpty && parsed['text'] is String) {
        final fullTxt = (parsed['text'] as String).trim();
        if (fullTxt.isNotEmpty) {
          final durMs = math.max(1000, maxEndMs);
          words.addAll(_interpolateWords(fullTxt, 0, durMs));
        }
      }

      // Also augment with FFmpeg silence/RMS analysis if no pauses/breaths were tagged
      double meanVolDb = -24.0;
      double noiseFloorDb = -46.0;
      try {
        final ffCues = await analyzeAudioCues(mediaPath);
        meanVolDb = ffCues.meanVolumeDb;
        noiseFloorDb = ffCues.noiseFloorDb;
        if (ffCues.durationMs > maxEndMs) maxEndMs = ffCues.durationMs;
        for (final fc in ffCues.cues) {
          final overlaps = cues.any(
            (existing) =>
                fc.startMs < existing.endMs - 60 &&
                fc.endMs > existing.startMs + 60,
          );
          if (!overlaps) {
            cues.add(fc);
          }
        }
      } catch (_) {}

      final captions = _buildCaptionsFromWords(words);
      final outDir = FFmpegService.customOutputDir ?? p.dirname(mediaPath);
      final safeBase = p
          .basenameWithoutExtension(mediaPath)
          .replaceAll(RegExp(r'[^\w\-]'), '_');
      final srtPath = p.join(outDir, '${safeBase}_elevenlabs.srt');
      await AiToolsService.saveCaptionsToSrt(srtPath, captions);

      final detectedLang =
          '${parsed['language_code'] ?? (language == 'auto' ? 'auto' : language)}';
      final enriched = mergeWordsAndAudioCues(
        engine: TranscriptionEngine.elevenLabsApi.id,
        language: detectedLang,
        mediaPath: mediaPath,
        durationMs: math.max(1000, maxEndMs),
        words: words,
        cues: cues,
        captions: captions,
        meanVolumeDb: meanVolDb,
        noiseFloorDb: noiseFloorDb,
      );
      lastEnrichedTranscript = enriched;
      AiToolsService.lastCaptionReport =
          'ElevenLabs Scribe (${words.length} words, ${enriched.cues.length} audio cues)';

      onProgress?.call('ElevenLabs Enriched Transcript ready!', 1.0);
      return (
        srtPath: srtPath,
        captions: captions,
        enrichedTranscript: enriched,
      );
    } finally {
      _activeClient = null;
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  static AudioCue _mapElevenLabsAudioEvent(
    String rawText,
    int startMs,
    int endMs,
  ) {
    final lower = rawText.toLowerCase();
    if (lower.contains('laugh') ||
        lower.contains('chuckle') ||
        lower.contains('giggle')) {
      return AudioCue(
        type: AudioCueType.laughter,
        startMs: startMs,
        endMs: endMs,
        label: rawText,
        source: 'elevenlabs',
      );
    }
    if (lower.contains('breath') ||
        lower.contains('inhale') ||
        lower.contains('exhale') ||
        lower.contains('sigh') ||
        lower.contains('gasp')) {
      return AudioCue(
        type: AudioCueType.breath,
        startMs: startMs,
        endMs: endMs,
        label: rawText,
        source: 'elevenlabs',
      );
    }
    if (lower.contains('applause') || lower.contains('clap')) {
      return AudioCue(
        type: AudioCueType.applause,
        startMs: startMs,
        endMs: endMs,
        label: rawText,
        source: 'elevenlabs',
      );
    }
    if (lower.contains('music') || lower.contains('sing')) {
      return AudioCue(
        type: AudioCueType.music,
        startMs: startMs,
        endMs: endMs,
        label: rawText,
        source: 'elevenlabs',
      );
    }
    if (lower.contains('pause') || lower.contains('silence')) {
      final isSil = (endMs - startMs) >= 1000 || lower.contains('silence');
      return AudioCue(
        type: isSil ? AudioCueType.silence : AudioCueType.pause,
        startMs: startMs,
        endMs: endMs,
        label: rawText,
        source: 'elevenlabs',
      );
    }
    return AudioCue(
      type: AudioCueType.audioEvent,
      startMs: startMs,
      endMs: endMs,
      label: rawText,
      source: 'elevenlabs',
    );
  }

  // ===========================================================================
  // 5. UNIFIED TRANSCRIPTION & ENRICHMENT ENTRY POINT
  // ===========================================================================
  /// Transcribes [mediaPath] using the user's selected [TranscriptionEngine]
  /// (default: Local Whisper + FFmpeg Audio Cues; optional: ElevenLabs API)
  /// and returns both the standard `.srt` path and structured [EnrichedTranscript].
  static Future<({
    String srtPath,
    EnrichedTranscript enrichedTranscript,
  })> transcribeWithAudioCues(
    String mediaPath, {
    String language = 'auto',
    String modelSize = 'small',
    bool burnIntoVideo = false,
    int maxWordsPerCaption = 0,
    bool? includeEmojis,
    double clipOffsetSec = 0.0,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;

    if (activeEngine == TranscriptionEngine.elevenLabsApi) {
      final elRes = await transcribeWithElevenLabs(
        mediaPath,
        apiKey: elevenLabsApiKey,
        language: language,
        onProgress: onProgress,
      );
      final shifted = elRes.enrichedTranscript.offsetBySec(clipOffsetSec);
      lastEnrichedTranscript = shifted;
      return (srtPath: elRes.srtPath, enrichedTranscript: shifted);
    }

    // Default: Local Whisper + FFmpeg Audio Cues (Free/Offline)
    lastWhisperWords = const [];
    final srtPath = await AiToolsService.generateAutoCaptions(
      mediaPath,
      language: language,
      modelSize: modelSize,
      burnIntoVideo: burnIntoVideo,
      maxWordsPerCaption: maxWordsPerCaption,
      includeEmojis: includeEmojis,
      onProgress: (msg, prog) => onProgress?.call(
        msg,
        (prog * 0.86).clamp(0.02, 0.86).toDouble(),
      ),
    );

    final captions = await AiToolsService.loadCaptionsFromSrt(srtPath);
    final words = lastWhisperWords.isNotEmpty
        ? lastWhisperWords
        : wordsFromCaptionsFallback(captions);

    onProgress?.call(
      'Merging FFmpeg audio cues (pauses, silences, breaths)...',
      0.90,
    );
    final cueData = await analyzeAudioCues(
      mediaPath,
      onProgress: (msg, prog) => onProgress?.call(
        msg,
        (0.90 + prog * 0.09).clamp(0.90, 0.99).toDouble(),
      ),
    );

    final enriched = mergeWordsAndAudioCues(
      engine: TranscriptionEngine.localWhisperFfmpegCues.id,
      language: language,
      mediaPath: mediaPath,
      durationMs: cueData.durationMs,
      words: words,
      cues: cueData.cues,
      captions: captions,
      meanVolumeDb: cueData.meanVolumeDb,
      noiseFloorDb: cueData.noiseFloorDb,
    ).offsetBySec(clipOffsetSec);

    lastEnrichedTranscript = enriched;
    onProgress?.call(
      'Enriched Transcript ready (${enriched.cues.length} audio cues)!',
      1.0,
    );
    return (srtPath: srtPath, enrichedTranscript: enriched);
  }

  /// Ensures an [EnrichedTranscript] is available for existing C1 [captions]
  /// even when captions were imported from `.srt` or loaded from a saved project.
  static Future<EnrichedTranscript?> enrichExistingCaptions({
    required List<CaptionItem> captions,
    required String? mediaPath,
    String language = 'auto',
    double clipOffsetSec = 0.0,
  }) async {
    if (captions.isEmpty) return null;
    if (lastEnrichedTranscript != null &&
        lastEnrichedTranscript!.mediaPath == (mediaPath ?? '') &&
        lastEnrichedTranscript!.segments.isNotEmpty) {
      return lastEnrichedTranscript;
    }

    final words = wordsFromCaptionsFallback(captions);
    List<AudioCue> cues = const [];
    double meanVol = -24.0;
    double noiseFloor = -46.0;
    int durMs = (captions.last.endSec * 1000.0).round();

    if (mediaPath != null &&
        mediaPath.isNotEmpty &&
        File(mediaPath).existsSync()) {
      try {
        final analyzed = await analyzeAudioCues(mediaPath);
        cues = clipOffsetSec.abs() > 0.01
            ? [
                for (final c in analyzed.cues)
                  c.offsetByMs((clipOffsetSec * 1000.0).round()),
              ]
            : analyzed.cues;
        meanVol = analyzed.meanVolumeDb;
        noiseFloor = analyzed.noiseFloorDb;
        durMs = math.max(durMs, analyzed.durationMs);
      } catch (_) {}
    }

    final enriched = mergeWordsAndAudioCues(
      engine: activeEngine.id,
      language: language,
      mediaPath: mediaPath ?? '',
      durationMs: durMs,
      words: words,
      cues: cues,
      captions: captions,
      meanVolumeDb: meanVol,
      noiseFloorDb: noiseFloor,
    );
    lastEnrichedTranscript = enriched;
    return enriched;
  }
}
