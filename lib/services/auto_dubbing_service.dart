import 'dart:io';
import 'dart:convert';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import 'ai_tools_service.dart';
import 'ffmpeg_service.dart';
import 'piper_tts_service.dart';

class AutoDubbingResult {
  final String audioPath;
  final List<CaptionItem> captions;
  final double durationSec;
  final String targetLanguageCode;
  final String originalAudioMode;

  const AutoDubbingResult({
    required this.audioPath,
    required this.captions,
    required this.durationSec,
    required this.targetLanguageCode,
    required this.originalAudioMode,
  });
}

class AutoDubbingService {
  static bool _cancelRequested = false;
  static Process? _mergeProcess;

  static void cancel() {
    _cancelRequested = true;
    AiToolsService.cancelActiveTask();
    PiperTtsService.cancel();
    _mergeProcess?.kill(ProcessSignal.sigterm);
  }

  static Future<AutoDubbingResult> dubVideo({
    required String videoPath,
    required String sourceLanguageCode,
    required String targetLanguageCode,
    required String voiceId,
    String ttsEngine = 'edge',
    double piperLengthScale = 1.0,
    double piperNoiseScale = 0.667,
    double piperSentenceSilence = 0.2,
    required double durationSec,
    double sourceOffsetSec = 0.0,
    String originalAudioMode = 'duck',
    List<CaptionItem>? timedTranscript,
    void Function(String message, double progress)? onProgress,
  }) async {
    if (sourceLanguageCode == targetLanguageCode) {
      throw ArgumentError('Choose different source and target languages.');
    }
    if (!File(videoPath).existsSync()) {
      throw FileSystemException('Source video does not exist', videoPath);
    }
    if (!durationSec.isFinite || durationSec <= 0.0) {
      throw ArgumentError.value(durationSec, 'durationSec');
    }
    _cancelRequested = false;
    final workDir = await Directory.systemTemp.createTemp('ff_dub_');
    try {
      List<CaptionItem> transcript;
      if (timedTranscript != null && timedTranscript.isNotEmpty) {
        transcript = timedTranscript.map((caption) => caption.copy()).toList();
      } else {
        onProgress?.call('Transcribing source audio with Whisper...', 0.04);
        final trimmedAudioPath = p.join(workDir.path, 'source_trim.wav');
        final extraction = await Process.run(FFmpegService.ffmpegPath, [
          '-y',
          '-ss',
          sourceOffsetSec.clamp(0.0, 99999.0).toStringAsFixed(3),
          '-t',
          durationSec.toStringAsFixed(3),
          '-i',
          videoPath,
          '-vn',
          '-ar',
          '16000',
          '-ac',
          '1',
          '-c:a',
          'pcm_s16le',
          trimmedAudioPath,
        ]);
        if (extraction.exitCode != 0 ||
            !File(trimmedAudioPath).existsSync()) {
          throw ProcessException(
            FFmpegService.ffmpegPath,
            const [],
            'Could not extract the selected clip audio for Whisper.',
            extraction.exitCode,
          );
        }
        final srtPath = await AiToolsService.generateAutoCaptions(
          trimmedAudioPath,
          language: sourceLanguageCode,
          onProgress: onProgress,
        );
        transcript = await AiToolsService.loadCaptionsFromSrt(srtPath);
      }
      _checkCancelled();
      if (transcript.isEmpty) {
        throw StateError('Whisper did not return any timed transcript segments.');
      }

      onProgress?.call('Translating timed transcript...', 0.24);
      final translated = await AiToolsService.translateCaptionsToLanguage(
        transcript,
        sourceLanguageCode: sourceLanguageCode,
        targetLanguageCode: targetLanguageCode,
        onProgress: (message, progress) =>
            onProgress?.call(message, 0.24 + progress * 0.18),
      );
      if (!translated.success || translated.captions.isEmpty) {
        throw StateError('Translation failed: ${translated.report}');
      }
      _checkCancelled();

      final audioSegments = <
          ({String path, double start, double duration, double sourceDuration})>[];
      final usableCaptions = <CaptionItem>[];
      for (var i = 0; i < translated.captions.length; i++) {
        _checkCancelled();
        final caption = translated.captions[i];
        final text = caption.text.trim();
        final start = caption.startSec.clamp(0.0, durationSec).toDouble();
        final end = caption.endSec.clamp(0.0, durationSec).toDouble();
        final targetDuration = end - start;
        if (text.isEmpty || targetDuration < 0.15) continue;
        onProgress?.call(
          'Generating dubbed segment ${i + 1}/${translated.captions.length}...',
          (0.42 + (i / translated.captions.length) * 0.40)
              .clamp(0.42, 0.82)
              .toDouble(),
        );
        final path = ttsEngine == 'piper'
            ? await PiperTtsService.synthesize(
                text: text,
                voiceId: voiceId,
                outputDir: workDir.path,
                lengthScale: piperLengthScale,
                noiseScale: piperNoiseScale,
                sentenceSilence: piperSentenceSilence,
                onProgress: (message, progress) => onProgress?.call(
                  'Piper segment ${i + 1}: $message',
                  (0.42 + (i / translated.captions.length) * 0.40 + progress *
                          0.01)
                      .clamp(0.42, 0.82)
                      .toDouble(),
                ),
              )
            : await AiToolsService.generateEdgeVoiceover(
                text: text,
                voiceId: voiceId,
                outputDir: workDir.path,
              );
        _checkCancelled();
        final generatedDuration = await ClipService.probeDurationSec(path);
        if (!generatedDuration.isFinite || generatedDuration <= 0.0) {
          throw StateError('Could not determine duration of dubbed segment ${i + 1}.');
        }
        audioSegments.add((
          path: path,
          start: start,
          duration: targetDuration,
          sourceDuration: generatedDuration,
        ));
        usableCaptions.add(CaptionItem(
          id: caption.id,
          startSec: start,
          endSec: end,
          text: text,
        ));
      }
      if (audioSegments.isEmpty) {
        throw StateError('No translatable speech segments were produced.');
      }

      final outputDir = FFmpegService.customOutputDir ?? p.dirname(videoPath);
      await Directory(outputDir).create(recursive: true);
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final audioPath = p.join(
        outputDir,
        '${p.basenameWithoutExtension(videoPath)}_dub_${targetLanguageCode}_$stamp.wav',
      );
      onProgress?.call('Mixing dubbed audio against original video timing...', 0.86);
      await _mixSegments(
        segments: audioSegments,
        durationSec: durationSec,
        outputPath: audioPath,
      );
      if (!File(audioPath).existsSync() || File(audioPath).lengthSync() < 128) {
        throw StateError('FFmpeg did not create the dubbed audio track.');
      }
      onProgress?.call('Dubbed audio and synced captions are ready.', 1.0);
      return AutoDubbingResult(
        audioPath: audioPath,
        captions: usableCaptions,
        durationSec: durationSec,
        targetLanguageCode: targetLanguageCode,
        originalAudioMode: originalAudioMode,
      );
    } finally {
      _mergeProcess = null;
      if (await workDir.exists()) await workDir.delete(recursive: true);
    }
  }

  static Future<void> _mixSegments({
    required List<
            ({String path, double start, double duration, double sourceDuration})>
        segments,
    required double durationSec,
    required String outputPath,
  }) async {
    final args = <String>['-y'];
    for (final segment in segments) {
      args
        ..add('-i')
        ..add(segment.path);
    }
    final graph = <String>[];
    for (var i = 0; i < segments.length; i++) {
      final segment = segments[i];
      final target = segment.duration;
      final tempo = segment.sourceDuration / target;
      final delayMs = (segment.start * 1000).round();
      final tempoFilters = _atempoFilters(tempo).join(',');
      graph.add(
        '[$i:a]aresample=48000,asetpts=PTS-STARTPTS,$tempoFilters,'
        'apad=pad_dur=${target.toStringAsFixed(3)},'
        'atrim=duration=${target.toStringAsFixed(3)},'
        'adelay=$delayMs|$delayMs[seg$i]',
      );
    }
    final labels = [for (var i = 0; i < segments.length; i++) '[seg$i]'].join();
    graph.add(
      '$labels'
      'amix=inputs=${segments.length}:duration=longest:dropout_transition=0:normalize=0,'
      'apad=pad_dur=${durationSec.toStringAsFixed(3)},'
      'atrim=duration=${durationSec.toStringAsFixed(3)}[dubbed]',
    );
    final process = await Process.start(FFmpegService.ffmpegPath, [
      ...args,
      '-filter_complex',
      graph.join(';'),
      '-map',
      '[dubbed]',
      '-c:a',
      'pcm_s16le',
      '-ar',
      '48000',
      '-ac',
      '2',
      '-t',
      durationSec.toStringAsFixed(3),
      outputPath,
    ]);
    _mergeProcess = process;
    final stderrFuture = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final stdoutFuture = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final code = await process.exitCode;
    await Future.wait([stderrFuture, stdoutFuture]);
    _mergeProcess = null;
    _checkCancelled();
    if (code != 0) {
      throw ProcessException(
        FFmpegService.ffmpegPath,
        args,
        'FFmpeg audio mix failed (exit $code).',
        code,
      );
    }
  }

  static List<String> _atempoFilters(double tempo) {
    var safeTempo = tempo.isFinite ? tempo : 1.0;
    safeTempo = safeTempo.clamp(0.25, 4.0).toDouble();
    final parts = <String>[];
    while (safeTempo > 2.0) {
      parts.add('atempo=2.0');
      safeTempo /= 2.0;
    }
    while (safeTempo < 0.5) {
      parts.add('atempo=0.5');
      safeTempo /= 0.5;
    }
    parts.add('atempo=${safeTempo.toStringAsFixed(4)}');
    return parts;
  }

  static void _checkCancelled() {
    if (_cancelRequested || AiToolsService.isCancelRequested) {
      throw StateError('Auto-dubbing was cancelled.');
    }
  }
}
