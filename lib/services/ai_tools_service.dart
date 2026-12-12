import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import 'ffmpeg_service.dart';

class SrtCue {
  final int index;
  final String timecode;
  String text;

  SrtCue({
    required this.index,
    required this.timecode,
    required this.text,
  });
}

class VoiceOption {
  final String id;
  final String label;
  final String langCode;

  const VoiceOption({
    required this.id,
    required this.label,
    required this.langCode,
  });
}

class AiToolsService {
  static Process? _activeProcess;
  static HttpClient? _activeHttpClient;
  static bool _cancelRequested = false;

  static bool get isCancelRequested => _cancelRequested;

  /// Immediately cancel any running Whisper transcription, download, or voiceover
  static void cancelActiveTask() {
    _cancelRequested = true;
    try {
      _activeProcess?.kill(ProcessSignal.sigterm);
      _activeProcess?.kill();
    } catch (_) {}
    _activeProcess = null;

    try {
      _activeHttpClient?.close(force: true);
    } catch (_) {}
    _activeHttpClient = null;
  }

  static const Map<String, String> whisperModels = {
    'base': 'Base (~148 MB — Fastest)',
    'small': 'Small (~488 MB — Balanced)',
    'medium-q5_0': 'Medium Q5_0 (~540 MB — Fast & Accurate)',
    'medium': 'Medium (~1.5 GB — High Accuracy)',
    'large-v3-turbo': 'Large-v3-Turbo (~1.6 GB — Best)',
  };
  static const Map<String, String> supportedLanguages = {
    'auto': 'Auto Detect',
    'ur': 'Urdu (اردو)',
    'hi': 'Hindi (हिन्दी)',
    'en': 'English',
    'ar': 'Arabic (العربية)',
    'es': 'Spanish (Español)',
    'it': 'Italian (Italiano)',
    'tr': 'Turkish (Türkçe)',
    'pl': 'Polish (Polski)',
    'fr': 'French (Français)',
    'de': 'German (Deutsch)',
    'pt': 'Portuguese (Português)',
    'ru': 'Russian (Русский)',
  };

  static const List<VoiceOption> neuralVoices = [
    VoiceOption(
        id: 'ur-PK-AsadNeural',
        label: 'Urdu Male — Asad (Pakistan)',
        langCode: 'ur'),
    VoiceOption(
        id: 'ur-PK-UzmaNeural',
        label: 'Urdu Female — Uzma (Pakistan)',
        langCode: 'ur'),
    VoiceOption(
        id: 'ur-IN-SalmanNeural',
        label: 'Urdu Male — Salman',
        langCode: 'ur'),
    VoiceOption(
        id: 'en-US-AndrewNeural',
        label: 'English Male — Andrew (US)',
        langCode: 'en'),
    VoiceOption(
        id: 'en-US-AvaNeural',
        label: 'English Female — Ava (US)',
        langCode: 'en'),
    VoiceOption(
        id: 'en-GB-RyanNeural',
        label: 'English Male — Ryan (UK)',
        langCode: 'en'),
    VoiceOption(
        id: 'hi-IN-MadhurNeural',
        label: 'Hindi Male — Madhur',
        langCode: 'hi'),
    VoiceOption(
        id: 'hi-IN-SwaraNeural',
        label: 'Hindi Female — Swara',
        langCode: 'hi'),
    VoiceOption(
        id: 'ar-SA-HamedNeural',
        label: 'Arabic Male — Hamed',
        langCode: 'ar'),
    VoiceOption(
        id: 'ar-SA-ZariyahNeural',
        label: 'Arabic Female — Zariyah',
        langCode: 'ar'),
    VoiceOption(
        id: 'es-ES-AlvaroNeural',
        label: 'Spanish Male — Alvaro',
        langCode: 'es'),
    VoiceOption(
        id: 'it-IT-DiegoNeural',
        label: 'Italian Male — Diego',
        langCode: 'it'),
    VoiceOption(
        id: 'tr-TR-AhmetNeural',
        label: 'Turkish Male — Ahmet',
        langCode: 'tr'),
    VoiceOption(
        id: 'fr-FR-HenriNeural',
        label: 'French Male — Henri',
        langCode: 'fr'),
    VoiceOption(
        id: 'de-DE-ConradNeural',
        label: 'German Male — Conrad',
        langCode: 'de'),
  ];

  static String get _exeDir => p.dirname(Platform.resolvedExecutable);

  static String get ytDlpPath {
    final bundled = p.join(_exeDir, 'yt-dlp.exe');
    if (File(bundled).existsSync()) return bundled;
    return 'yt-dlp';
  }

  static String get whisperPath {
    final cli = p.join(_exeDir, 'whisper-cli.exe');
    if (File(cli).existsSync()) return cli;
    final mainExe = p.join(_exeDir, 'main.exe');
    if (File(mainExe).existsSync()) return mainExe;
    final dir = Directory(_exeDir);
    if (dir.existsSync()) {
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is File) {
          final name = p.basename(entity.path).toLowerCase();
          if (name == 'whisper-cli.exe' || name == 'main.exe') {
            return entity.path;
          }
        }
      }
    }
    return 'whisper-cli';
  }

  static Future<String?> _resolveFfmpegExe() async {
    final bundled = p.join(_exeDir, 'ffmpeg.exe');
    if (File(bundled).existsSync()) return bundled;

    final servicePath = FFmpegService.ffmpegPath;
    if (servicePath != 'ffmpeg' && File(servicePath).existsSync()) {
      return servicePath;
    }

    final whereRes = await Process.run('where', ['ffmpeg']);
    if (whereRes.exitCode == 0) {
      final firstLine =
          whereRes.stdout.toString().split(RegExp(r'[\r\n]+')).first.trim();
      if (firstLine.isNotEmpty && File(firstLine).existsSync()) {
        return firstLine;
      }
    }
    return null;
  }

  static String getModelPath(String modelSize) {
    final fileName = 'ggml-$modelSize.bin';
    final bundled = p.join(_exeDir, 'models', fileName);
    if (File(bundled).existsSync()) return bundled;
    final localAppData =
        Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
    return p.join(localAppData, 'FFmpegStudio', 'models', fileName);
  }

  static bool isModelReady(String modelSize) =>
      File(getModelPath(modelSize)).existsSync();

  static String get rnnoiseModelPath {
    final bundled = p.join(_exeDir, 'models', 'bd.rnnn');
    if (File(bundled).existsSync()) return bundled;
    final localAppData =
        Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
    return p.join(localAppData, 'FFmpegStudio', 'models', 'bd.rnnn');
  }

  static bool get isRnnoiseReady => File(rnnoiseModelPath).existsSync();

  static String _sanitizeFileName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[^\w\s-]'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .trim();
    return cleaned.isEmpty ? 'output' : cleaned;
  }

  /// Probe exact video FPS for 1-frame / 10-frame stepping (defaults to 30.0)
  static Future<double> probeFps(String inputPath) async {
    try {
      final probe =
          await Process.run(FFmpegService.ffmpegPath, ['-i', inputPath]);
      final fpsMatch = RegExp(r'(\d+(?:\.\d+)?)\s*fps')
          .firstMatch(probe.stderr.toString());
      if (fpsMatch != null) {
        final fps = double.tryParse(fpsMatch.group(1)!);
        if (fps != null && fps >= 10.0 && fps <= 240.0) {
          return fps;
        }
      }
    } catch (_) {}
    return 30.0;
  }

  /// Parse .SRT text into editable cues
  static List<SrtCue> parseSrtContent(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) return [];

    final blocks = normalized.split(RegExp(r'\n\s*\n'));
    final cues = <SrtCue>[];
    int fallbackIdx = 1;

    for (final block in blocks) {
      final lines = block
          .split('\n')
          .map((l) => l.trimRight())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.isEmpty) continue;

      int tcLineIdx = lines.indexWhere((l) => l.contains('-->'));
      if (tcLineIdx == -1) continue;

      final parsedIdx = tcLineIdx > 0
          ? (int.tryParse(lines[0].trim()) ?? fallbackIdx)
          : fallbackIdx;
      final timecode = lines[tcLineIdx].trim();
      final textLines = lines.sublist(tcLineIdx + 1);
      cues.add(SrtCue(
        index: parsedIdx,
        timecode: timecode,
        text: textLines.join('\n'),
      ));
      fallbackIdx++;
    }
    return cues;
  }

  /// Convert edited cues back into clean .SRT string
  static String serializeSrtCues(List<SrtCue> cues) {
    final buf = StringBuffer();
    int counter = 1;
    for (final cue in cues) {
      final cleanText = cue.text.trim();
      if (cleanText.isEmpty) continue;
      buf.writeln(counter);
      buf.writeln(cue.timecode);
      buf.writeln(cleanText);
      buf.writeln();
      counter++;
    }
    return buf.toString();
  }

  static Future<List<SrtCue>> loadSrtFile(String srtPath) async {
    final file = File(srtPath);
    if (!await file.exists()) return [];
    final raw = await file.readAsString(encoding: utf8);
    return parseSrtContent(raw);
  }

  static Future<void> saveSrtCues(String srtPath, List<SrtCue> cues) async {
    final content = serializeSrtCues(cues);
    await File(srtPath).writeAsString(content, encoding: utf8);
  }

  /// Load .SRT file directly into non-destructive C1 Timeline CaptionItems
  static Future<List<CaptionItem>> loadCaptionsFromSrt(String srtPath) async {
    final cues = await loadSrtFile(srtPath);
    final items = <CaptionItem>[];
    final stamp = DateTime.now().microsecondsSinceEpoch;
    for (int i = 0; i < cues.length; i++) {
      final cue = cues[i];
      final range = CaptionItem.parseTimecodeRange(cue.timecode);
      items.add(CaptionItem(
        id: 'cap_${stamp}_$i',
        startSec: range.$1,
        endSec: range.$2,
        text: cue.text,
      ));
    }
    return items;
  }

  /// Save C1 Timeline CaptionItems back to a clean UTF-8 .SRT file
  static Future<void> saveCaptionsToSrt(
    String srtPath,
    List<CaptionItem> captions,
  ) async {
    final sorted = [...captions]..sort((a, b) => a.startSec.compareTo(b.startSec));
    final buf = StringBuffer();
    int counter = 1;
    for (final cap in sorted) {
      final cleanText = cap.text.trim();
      if (cleanText.isEmpty) continue;
      buf.writeln(counter);
      buf.writeln(cap.timecode);
      buf.writeln(cleanText);
      buf.writeln();
      counter++;
    }
    await File(srtPath).writeAsString(buf.toString(), encoding: utf8);
  }

  static Future<double> _probeDuration(String inputPath) async {
    try {
      final probe =
          await Process.run(FFmpegService.ffmpegPath, ['-i', inputPath]);
      final durMatch = RegExp(r'Duration:\s(\d+):(\d+):(\d+\.\d+)')
          .firstMatch(probe.stderr.toString());
      if (durMatch != null) {
        return (double.parse(durMatch.group(1)!) * 3600) +
            (double.parse(durMatch.group(2)!) * 60) +
            double.parse(durMatch.group(3)!);
      }
    } catch (_) {}
    return 0.0;
  }

  static Future<bool> _probeHasAudio(String inputPath) async {
    try {
      final probe =
          await Process.run(FFmpegService.ffmpegPath, ['-i', inputPath]);
      return probe.stderr.toString().contains('Audio:');
    } catch (_) {
      return false;
    }
  }

  /// 0A. Offline AI Voice Noise Removal (FFmpeg arnndn Neural Filter + RNNoise)
  static Future<String> removeVoiceNoise(
    String inputPath, {
    double strength = 0.85,
    bool cutLowRumble = true,
    void Function(String status, double progress)? onProgress,
  }) async {
    onProgress?.call('Initializing AI Voice Noise Removal...', 0.1);
    final totalDur = await _probeDuration(inputPath);

    final modelPath = rnnoiseModelPath;
    final hasNeuralModel = File(modelPath).existsSync();
    final mixVal = strength.clamp(0.1, 1.0).toStringAsFixed(2);

    final afFilters = <String>[];
    if (cutLowRumble) {
      afFilters.add('highpass=f=80');
    }
    if (hasNeuralModel) {
      final safeModel = modelPath.replaceAll('\\', '/').replaceAll(':', '\\:');
      afFilters.add("arnndn=m='$safeModel':mix=$mixVal");
    } else {
      final nrDb = (12 + (strength * 24)).round();
      afFilters.add('afftdn=nr=$nrDb:nf=-25');
    }

    final outDir = FFmpegService.customOutputDir ?? p.dirname(inputPath);
    final name = p.basenameWithoutExtension(inputPath);
    final ext = p.extension(inputPath).toLowerCase();
    const audioExts = {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac'};
    final isAudioOnly = audioExts.contains(ext);
    final outputPath = p.join(outDir, '${name}_clean$ext');

    final args = <String>[
      '-y',
      '-i',
      inputPath,
      if (!isAudioOnly) ...['-c:v', 'copy'],
      '-af',
      afFilters.join(','),
      if (!isAudioOnly) ...['-c:a', 'aac', '-b:a', '192k'],
      outputPath,
    ];

    final process = await Process.start(FFmpegService.ffmpegPath, args);
    final timeReg = RegExp(r'time=(\d+):(\d+):(\d+\.\d+)');
    final errBuf = StringBuffer();

    await for (final line in process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())) {
      errBuf.writeln(line);
      if (totalDur > 0) {
        final tm = timeReg.firstMatch(line);
        if (tm != null) {
          final cur = (double.parse(tm.group(1)!) * 3600) +
              (double.parse(tm.group(2)!) * 60) +
              double.parse(tm.group(3)!);
          final pct = (0.15 + (cur / totalDur) * 0.8).clamp(0.15, 0.95);
          onProgress?.call(
            hasNeuralModel
                ? 'Cleaning voice with AI Neural model...'
                : 'Cleaning background noise...',
            pct,
          );
        }
      }
    }

    final code = await process.exitCode;
    if (code != 0) {
      throw Exception('AI Noise Removal Error:\n$errBuf');
    }

    onProgress?.call('Voice noise removed successfully!', 1.0);
    return outputPath;
  }

  /// 0B. One-Click Studio Voice Enhancer (EQ + Compressor + -14 LUFS Loudness)
  static Future<String> enhanceStudioVoice(
    String inputPath, {
    bool warmBass = true,
    bool crispTreble = true,
    double targetLufs = -14.0,
    void Function(String status, double progress)? onProgress,
  }) async {
    onProgress?.call('Enhancing voice with Studio EQ & Loudness...', 0.15);
    final totalDur = await _probeDuration(inputPath);

    final afFilters = <String>['highpass=f=75'];
    if (warmBass) {
      afFilters.add('equalizer=f=140:t=q:w=1.2:g=3.5');
    }
    if (crispTreble) {
      afFilters.add('equalizer=f=4500:t=q:w=1.5:g=3.0');
    }
    afFilters.add('acompressor=threshold=-20dB:ratio=3:attack=10:release=150');
    afFilters.add(
        'loudnorm=I=${targetLufs.toStringAsFixed(1)}:TP=-1.5:LRA=11');

    final outDir = FFmpegService.customOutputDir ?? p.dirname(inputPath);
    final name = p.basenameWithoutExtension(inputPath);
    final ext = p.extension(inputPath).toLowerCase();
    const audioExts = {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac'};
    final isAudioOnly = audioExts.contains(ext);
    final outputPath = p.join(outDir, '${name}_studio_voice$ext');

    final args = <String>[
      '-y',
      '-i',
      inputPath,
      if (!isAudioOnly) ...['-c:v', 'copy'],
      '-af',
      afFilters.join(','),
      if (!isAudioOnly) ...['-c:a', 'aac', '-b:a', '256k'],
      outputPath,
    ];

    final process = await Process.start(FFmpegService.ffmpegPath, args);
    final timeReg = RegExp(r'time=(\d+):(\d+):(\d+\.\d+)');
    final errBuf = StringBuffer();

    await for (final line in process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())) {
      errBuf.writeln(line);
      if (totalDur > 0) {
        final tm = timeReg.firstMatch(line);
        if (tm != null) {
          final cur = (double.parse(tm.group(1)!) * 3600) +
              (double.parse(tm.group(2)!) * 60) +
              double.parse(tm.group(3)!);
          final pct = (0.2 + (cur / totalDur) * 0.75).clamp(0.2, 0.95);
          onProgress?.call('Mastering Studio Voice (-14 LUFS)...', pct);
        }
      }
    }

    final code = await process.exitCode;
    if (code != 0) {
      throw Exception('Studio Voice Enhancer Error:\n$errBuf');
    }

    onProgress?.call('Studio voice mastered!', 1.0);
    return outputPath;
  }

  /// 0C. Ken Burns Effect (Convert Static Image into Smooth Zoom/Pan Video)
  static Future<String> createKenBurnsVideo(
    String imagePath, {
    double durationSec = 6.0,
    String motion = 'zoom_in',
    int width = 1920,
    int height = 1080,
    void Function(String status, double progress)? onProgress,
  }) async {
    onProgress?.call('Rendering Ken Burns cinematic motion...', 0.15);

    final outDir = FFmpegService.customOutputDir ?? p.dirname(imagePath);
    final name = p.basenameWithoutExtension(imagePath);
    final outputPath = p.join(outDir, '${name}_kenburns.mp4');
    final totalFrames = (durationSec * 30).round().clamp(30, 9000);

    String zoomExpr;
    switch (motion) {
      case 'zoom_out':
        zoomExpr =
            "zoompan=z='if(lte(zoom,1.0),1.25,max(1.001,zoom-0.0012))':"
            "x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':"
            "d=$totalFrames:s=${width}x${height}:fps=30";
        break;
      case 'pan_left':
        zoomExpr =
            "zoompan=z='1.18':x='(iw-iw/zoom)*(1-on/$totalFrames)':"
            "y='(ih-ih/zoom)/2':d=$totalFrames:s=${width}x${height}:fps=30";
        break;
      case 'pan_right':
        zoomExpr =
            "zoompan=z='1.18':x='(iw-iw/zoom)*(on/$totalFrames)':"
            "y='(ih-ih/zoom)/2':d=$totalFrames:s=${width}x${height}:fps=30";
        break;
      default:
        zoomExpr =
            "zoompan=z='min(zoom+0.0012,1.25)':"
            "x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':"
            "d=$totalFrames:s=${width}x${height}:fps=30";
        break;
    }

    final vf =
        "scale=2560:1440:force_original_aspect_ratio=increase,crop=2560:1440,$zoomExpr,format=yuv420p";

    final args = <String>[
      '-y',
      '-loop',
      '1',
      '-i',
      imagePath,
      '-f',
      'lavfi',
      '-i',
      'anullsrc=channel_layout=stereo:sample_rate=44100',
      '-vf',
      vf,
      '-t',
      durationSec.toStringAsFixed(2),
      '-c:v',
      'libx264',
      '-preset',
      'fast',
      '-crf',
      '20',
      '-c:a',
      'aac',
      '-b:a',
      '128k',
      '-shortest',
      outputPath,
    ];

    final res = await Process.run(FFmpegService.ffmpegPath, args);
    if (res.exitCode != 0) {
      throw Exception('Ken Burns Render Error:\n${res.stderr}');
    }

    onProgress?.call('Ken Burns clip created!', 1.0);
    return outputPath;
  }

  /// 0D. Green Screen / Chroma Key Overlay
  static Future<String> applyChromaKeyOverlay(
    String baseVideoPath,
    String greenScreenPath, {
    String keyColor = '0x00FF00',
    double similarity = 0.25,
    double blend = 0.10,
    double startSec = 0.0,
    void Function(String status, double progress)? onProgress,
  }) async {
    onProgress?.call('Keying out green screen background...', 0.15);
    final totalDur = await _probeDuration(baseVideoPath);
    final baseHasAudio = await _probeHasAudio(baseVideoPath);
    final gsHasAudio = await _probeHasAudio(greenScreenPath);

    final outDir = FFmpegService.customOutputDir ?? p.dirname(baseVideoPath);
    final name = p.basenameWithoutExtension(baseVideoPath);
    final outputPath = p.join(outDir, '${name}_chromakey.mp4');

    final simStr = similarity.clamp(0.01, 0.8).toStringAsFixed(2);
    final blendStr = blend.clamp(0.0, 0.5).toStringAsFixed(2);
    final startStr = startSec.clamp(0.0, 9999.0).toStringAsFixed(2);

    final filters = <String>[
      '[1:v]chromakey=$keyColor:$simStr:$blendStr,setpts=PTS-STARTPTS+$startStr/TB[fg]',
      '[0:v][fg]overlay=0:0:eof_action=pass[v_out]',
    ];

    final args = <String>[
      '-y',
      '-i',
      baseVideoPath,
      '-i',
      greenScreenPath,
    ];

    if (baseHasAudio && gsHasAudio) {
      final delayMs = (startSec * 1000).round();
      filters.add('[1:a]adelay=$delayMs|$delayMs[gs_a]');
      filters.add('[0:a][gs_a]amix=inputs=2:duration=first:normalize=0[a_out]');
      args.addAll([
        '-filter_complex',
        filters.join(';'),
        '-map',
        '[v_out]',
        '-map',
        '[a_out]',
        '-c:a',
        'aac',
        '-b:a',
        '192k',
      ]);
    } else {
      args.addAll([
        '-filter_complex',
        filters.join(';'),
        '-map',
        '[v_out]',
        '-map',
        '0:a?',
        '-c:a',
        'copy',
      ]);
    }

    args.addAll(['-c:v', 'libx264', '-preset', 'fast', '-crf', '20', outputPath]);

    final process = await Process.start(FFmpegService.ffmpegPath, args);
    final timeReg = RegExp(r'time=(\d+):(\d+):(\d+\.\d+)');
    final errBuf = StringBuffer();

    await for (final line in process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())) {
      errBuf.writeln(line);
      if (totalDur > 0) {
        final tm = timeReg.firstMatch(line);
        if (tm != null) {
          final cur = (double.parse(tm.group(1)!) * 3600) +
              (double.parse(tm.group(2)!) * 60) +
              double.parse(tm.group(3)!);
          final pct = (0.2 + (cur / totalDur) * 0.75).clamp(0.2, 0.95);
          onProgress?.call('Compositing Chroma Key overlay...', pct);
        }
      }
    }

    final code = await process.exitCode;
    if (code != 0) {
      throw Exception('Chroma Key Error:\n$errBuf');
    }

    onProgress?.call('Chroma Key applied!', 1.0);
    return outputPath;
  }

  /// 1. Auto Silence Remover (Jump-Cut Silent Pauses Automatically)
  static Future<String> removeSilenceFromVideo(
    String inputPath, {
    double thresholdDb = -30.0,
    double minSilenceSec = 0.5,
    double paddingSec = 0.12,
    void Function(String status, double progress)? onProgress,
  }) async {
    onProgress?.call('Analyzing audio levels for silent pauses...', 0.1);

    final totalDur = await _probeDuration(inputPath);
    if (totalDur <= 0) {
      throw Exception('Could not read video duration.');
    }

    final detectRes = await Process.run(FFmpegService.ffmpegPath, [
      '-i',
      inputPath,
      '-af',
      'silencedetect=noise=${thresholdDb.toStringAsFixed(0)}dB:d=${minSilenceSec.toStringAsFixed(2)}',
      '-f',
      'null',
      '-',
    ]);

    final stderrLines = detectRes.stderr.toString().split('\n');
    final startReg = RegExp(r'silence_start:\s*([0-9.]+)');
    final endReg = RegExp(r'silence_end:\s*([0-9.]+)');

    final silences = <(double, double)>[];
    double? pendingStart;
    for (final line in stderrLines) {
      final sm = startReg.firstMatch(line);
      if (sm != null) {
        pendingStart = double.tryParse(sm.group(1)!);
      }
      final em = endReg.firstMatch(line);
      if (em != null && pendingStart != null) {
        final sEnd = double.tryParse(em.group(1)!) ?? pendingStart;
        silences.add((pendingStart, sEnd));
        pendingStart = null;
      }
    }
    if (pendingStart != null) {
      silences.add((pendingStart, totalDur));
    }

    if (silences.isEmpty) {
      throw Exception('No silent pauses found at ${thresholdDb.round()} dB.');
    }

    final speechClips = <(double, double)>[];
    double cursor = 0.0;
    for (final (sStart, sEnd) in silences) {
      final keepStart = (cursor - paddingSec).clamp(0.0, totalDur);
      final keepEnd = (sStart + paddingSec).clamp(0.0, totalDur);
      if (keepEnd - keepStart >= 0.15) {
        speechClips.add((keepStart, keepEnd));
      }
      cursor = sEnd;
    }
    if (totalDur - cursor >= 0.15) {
      final keepStart = (cursor - paddingSec).clamp(0.0, totalDur);
      speechClips.add((keepStart, totalDur));
    }

    if (speechClips.isEmpty) {
      throw Exception(
          'Entire video was below ${thresholdDb.round()} dB. Lower the threshold (e.g. -40 dB).');
    }

    final outDir = FFmpegService.customOutputDir ?? p.dirname(inputPath);
    final name = p.basenameWithoutExtension(inputPath);
    final outputPath = p.join(outDir, '${name}_nosilence.mp4');

    final tempDir = await Directory.systemTemp.createTemp('ffmpeg_nosilence_');
    try {
      final partFiles = <String>[];
      for (int i = 0; i < speechClips.length; i++) {
        final (cStart, cEnd) = speechClips[i];
        final partPath =
            p.join(tempDir.path, 'part_${i.toString().padLeft(4, '0')}.mp4');
        final pct = 0.2 + (0.65 * (i / speechClips.length));
        onProgress?.call(
            'Cutting pause ${i + 1}/${speechClips.length}...', pct);

        final cutRes = await Process.run(FFmpegService.ffmpegPath, [
          '-y',
          '-ss',
          cStart.toStringAsFixed(3),
          '-to',
          cEnd.toStringAsFixed(3),
          '-i',
          inputPath,
          '-c:v',
          'libx264',
          '-preset',
          'ultrafast',
          '-crf',
          '20',
          '-c:a',
          'aac',
          partPath,
        ]);
        if (cutRes.exitCode == 0 && File(partPath).existsSync()) {
          partFiles.add(partPath);
        }
      }

      if (partFiles.isEmpty) {
        throw Exception('Failed to extract speech segments.');
      }

      onProgress?.call('Joining ${partFiles.length} clean clips...', 0.9);
      final listFile = File(p.join(tempDir.path, 'concat.txt'));
      final listContent = partFiles
          .map((f) => "file '${f.replaceAll("'", "'\\''")}'")
          .join('\n');
      await listFile.writeAsString(listContent);

      final mergeRes = await Process.run(FFmpegService.ffmpegPath, [
        '-y',
        '-f',
        'concat',
        '-safe',
        '0',
        '-i',
        listFile.path,
        '-c',
        'copy',
        outputPath,
      ]);
      if (mergeRes.exitCode != 0) {
        throw Exception('Concat error:\n${mergeRes.stderr}');
      }

      onProgress?.call('Removed ${silences.length} silent pauses!', 1.0);
      return outputPath;
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  /// 2. Download Video WITH Audio (or Audio Only) using yt-dlp + FFmpeg
  static Future<String> downloadWithYtDlp(
    String url, {
    bool audioOnly = false,
    void Function(String status, double progress)? onProgress,
  }) async {
    final ffmpegExe = await _resolveFfmpegExe();
    if (ffmpegExe == null) {
      throw Exception(
          'ffmpeg.exe not found! yt-dlp needs FFmpeg to merge video and audio.');
    }

    final outDir = FFmpegService.customOutputDir ??
        p.join(
            Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path,
            'Downloads');
    await Directory(outDir).create(recursive: true);
    final template = p.join(outDir, '%(title).60s_%(id)s.%(ext)s');

    final startTime = DateTime.now().subtract(const Duration(seconds: 2));

    final args = <String>[
      '--no-playlist',
      '--newline',
      '--restrict-filenames',
      '--force-overwrites',
      '--ffmpeg-location',
      ffmpegExe,
      if (audioOnly) ...[
        '-x',
        '--audio-format',
        'mp3',
      ] else ...[
        '-f',
        'bv*[vcodec^=avc1]+ba[acodec^=mp4a]/bv*+ba/b',
        '--merge-output-format',
        'mp4',
        '--postprocessor-args',
        'Merger+ffmpeg:-c:v copy -c:a aac -b:a 192k',
      ],
      '-o',
      template,
      '--print',
      'after_move:filepath',
      url.trim(),
    ];

    final process = await Process.start(ytDlpPath, args);
    final pctRegex = RegExp(r'(\d+(?:\.\d+)?)%');
    final destRegex =
        RegExp(r'(?:Destination:|Merging formats into)\s+"?([^"\r\n]+)"?');
    String? downloadedFile;
    final errBuf = StringBuffer();

    final stdoutDone = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty && File(trimmed).existsSync()) {
        downloadedFile = trimmed;
      } else {
        final dm = destRegex.firstMatch(trimmed);
        if (dm != null) {
          final candidate = dm.group(1)!.trim();
          if (File(candidate).existsSync()) {
            downloadedFile = candidate;
          }
        }
      }
      final m = pctRegex.firstMatch(line);
      if (m != null) {
        final pct = (double.tryParse(m.group(1)!) ?? 0) / 100.0;
        onProgress?.call(
            'Downloading video + audio... ${(pct * 100).toStringAsFixed(0)}%',
            pct.clamp(0.0, 1.0));
      }
    }).asFuture();

    final stderrDone = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) => errBuf.writeln(line))
        .asFuture();

    await Future.wait([stdoutDone, stderrDone]);
    final code = await process.exitCode;
    if (code != 0) {
      throw Exception('yt-dlp Error:\n$errBuf');
    }

    if (downloadedFile == null || !File(downloadedFile!).existsSync()) {
      const mediaExts = {
        '.mp4',
        '.mp3',
        '.mkv',
        '.webm',
        '.mov',
        '.m4a',
        '.wav'
      };
      final unmergedReg = RegExp(r'\.f\d+\.');
      File? newestFile;
      DateTime newestTime = startTime;
      for (final entity in Directory(outDir).listSync()) {
        if (entity is File &&
            !unmergedReg.hasMatch(p.basename(entity.path)) &&
            mediaExts.contains(p.extension(entity.path).toLowerCase())) {
          final modified = entity.statSync().modified;
          if (modified.isAfter(newestTime)) {
            newestTime = modified;
            newestFile = entity;
          }
        }
      }
      if (newestFile != null) {
        downloadedFile = newestFile.path;
      }
    }

    if (downloadedFile == null || !File(downloadedFile!).existsSync()) {
      throw Exception(
          'Download finished, but output file path could not be detected in $outDir.');
    }
    onProgress?.call('Download complete (Video + Audio)!', 1.0);
    return downloadedFile!;
  }

  /// 3A. Download Whisper GGML Model (Base, Small, Medium, Large-v3-Turbo, Large-v3)
  static Future<void> downloadWhisperModel(
    String modelSize, {
    void Function(String status, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final modelFile = File(getModelPath(modelSize));
    await modelFile.parent.create(recursive: true);

    final url =
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-$modelSize.bin';
    final client = HttpClient();
    _activeHttpClient = client;
    IOSink? sink;
    try {
      onProgress?.call('Downloading Whisper $modelSize model...', 0.02);
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close();
      if (res.statusCode != 200) {
        throw Exception('Model download failed (HTTP ${res.statusCode})');
      }
      final total = res.contentLength;
      int received = 0;
      sink = modelFile.openWrite();
      await for (final chunk in res) {
        if (_cancelRequested) {
          throw Exception('Cancelled by user.');
        }
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          final pVal = (received / total).clamp(0.0, 1.0);
          onProgress?.call(
            'Downloading $modelSize model: ${(received / 1048576).toStringAsFixed(1)} MB / ${(total / 1048576).toStringAsFixed(1)} MB',
            pVal,
          );
        }
      }
      await sink.close();
      sink = null;
    } catch (e) {
      try {
        await sink?.close();
        if (await modelFile.exists()) await modelFile.delete();
      } catch (_) {}
      rethrow;
    } finally {
      _activeHttpClient = null;
      client.close();
    }
  }

  /// 3B. Fast Multi-Core & Cancellable Auto-Caption Generator
  static Future<String> generateAutoCaptions(
    String videoPath, {
    String language = 'auto',
    String modelSize = 'medium-q5_0',
    bool burnIntoVideo = false,
    int maxWordsPerCaption = 4,
    bool styledPopUp = true,
    String primaryColor = '&H0000FFFF',
    int fontSize = 24,
    String? customFontPath,
    double bgOpacity = 0.65,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;

    if (!isModelReady(modelSize)) {
      await downloadWhisperModel(modelSize, onProgress: onProgress);
    }
    if (_cancelRequested) throw Exception('Cancelled by user.');

    final resolvedWhisper = whisperPath;
    if (resolvedWhisper != 'whisper-cli' &&
        !File(resolvedWhisper).existsSync()) {
      throw Exception('whisper-cli.exe not found at $resolvedWhisper');
    }

    final outDir = FFmpegService.customOutputDir ?? p.dirname(videoPath);
    final safeBaseName =
        _sanitizeFileName(p.basenameWithoutExtension(videoPath));
    final finalSrtPath = p.join(outDir, '${safeBaseName}_auto.srt');

    // Pure ASCII temp workspace so whisper-cli.exe works with ANY video filename
    final tempDir = await Directory.systemTemp.createTemp('ff_whisper_');
    final tempWavPath = p.join(tempDir.path, 'input_16k.wav');
    final tempOutPrefix = p.join(tempDir.path, 'captions');
    final tempSrtPath = '$tempOutPrefix.srt';

    try {
      onProgress?.call('Step 1/2: Extracting 16kHz audio...', 0.12);
      final wavProc = await Process.start(FFmpegService.ffmpegPath, [
        '-y',
        '-i',
        videoPath,
        '-ar',
        '16000',
        '-ac',
        '1',
        '-c:a',
        'pcm_s16le',
        tempWavPath,
      ]);
      _activeProcess = wavProc;
      final wavErr = StringBuffer();
      await for (final line in wavProc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())) {
        wavErr.writeln(line);
      }
      final wavCode = await wavProc.exitCode;
      _activeProcess = null;

      if (_cancelRequested) throw Exception('Cancelled by user.');
      if (wavCode != 0 || !File(tempWavPath).existsSync()) {
        throw Exception('Audio extraction failed:\n$wavErr');
      }

      // Use all CPU threads + fast greedy decoding (-bs 1 -bo 1) for 4x-5x speedup
      final cpuThreads = Platform.numberOfProcessors.clamp(2, 16);
      onProgress?.call(
          'Step 2/2: Transcribing ($modelSize, $cpuThreads threads)... 0%',
          0.20);

      final wArgs = [
        '-m',
        getModelPath(modelSize),
        '-f',
        tempWavPath,
        '-l',
        language,
        '-t',
        '$cpuThreads',
        '-bs',
        '2',
        '-bo',
        '1',
        '--print-progress',
        '-osrt',
        '-of',
        tempOutPrefix,
      ];

      final workDir = File(resolvedWhisper).existsSync()
          ? p.dirname(resolvedWhisper)
          : _exeDir;

      final wProc = await Process.start(
        resolvedWhisper,
        wArgs,
        workingDirectory: workDir,
      );
      _activeProcess = wProc;

      final progReg = RegExp(r'progress\s*=\s*(\d+)%');
      final logBuf = StringBuffer();

      void handleWhisperLine(String line) {
        logBuf.writeln(line);
        final pm = progReg.firstMatch(line);
        if (pm != null) {
          final rawPct = int.tryParse(pm.group(1)!) ?? 0;
          final mapped = (0.20 + (rawPct / 100.0) * 0.75).clamp(0.20, 0.95);
          onProgress?.call(
            'Transcribing ($modelSize, $cpuThreads cores)... $rawPct%',
            mapped,
          );
        }
      }

      final outSub = wProc.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(handleWhisperLine)
          .asFuture();

      final errSub = wProc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(handleWhisperLine)
          .asFuture();

      await Future.wait([outSub, errSub]);
      final wCode = await wProc.exitCode;
      _activeProcess = null;

      if (_cancelRequested) {
        throw Exception('Cancelled by user.');
      }

      if (wCode != 0) {
        if (wCode == -1073741515) {
          throw Exception(
              'Missing Windows Visual C++ Runtime (vcruntime140.dll). Install Microsoft VC++ Redistributable x64.');
        }
        final details = logBuf.toString().trim();
        throw Exception(
            'whisper.cpp failed (code $wCode): ${details.isEmpty ? "Check whisper-cli.exe DLLs" : details}');
      }

      if (!File(tempSrtPath).existsSync()) {
        throw Exception('Whisper finished, but SRT file was not created.');
      }

      await File(tempSrtPath).copy(finalSrtPath);

      if (maxWordsPerCaption > 0) {
        await _rechunkSrtByWords(finalSrtPath, maxWordsPerCaption);
      }

      if (burnIntoVideo) {
        onProgress?.call('Burning generated subtitles onto video...', 0.96);
        return await FFmpegService.burnSubtitles(
          videoPath,
          finalSrtPath,
          styledPopUp: styledPopUp,
          primaryColor: primaryColor,
          fontSize: fontSize,
          customFontPath: customFontPath,
          bgOpacity: bgOpacity,
          onProgress: (v) =>
              onProgress?.call('Burning subtitles...', 0.96 + v * 0.04),
        );
      }

      onProgress?.call('Auto-captions ready: ${p.basename(finalSrtPath)}', 1.0);
      return finalSrtPath;
    } finally {
      _activeProcess = null;
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  /// 3C. Burn Edited SRT File onto Video
  static Future<String> burnEditedSrt(
    String videoPath,
    String srtPath, {
    bool styledPopUp = true,
    String primaryColor = '&H0000FFFF',
    int fontSize = 24,
    String? customFontPath,
    double bgOpacity = 0.65,
    bool hasStroke = true,
    String strokeColorHex = '#000000',
    double strokeWidth = 2.0,
    void Function(String status, double progress)? onProgress,
  }) async {
    onProgress?.call('Burning edited captions onto video...', 0.15);
    final out = await FFmpegService.burnSubtitles(
      videoPath,
      srtPath,
      styledPopUp: styledPopUp,
      primaryColor: primaryColor,
      fontSize: fontSize,
      customFontPath: customFontPath,
      bgOpacity: bgOpacity,
      hasStroke: hasStroke,
      strokeColorHex: strokeColorHex,
      strokeWidth: strokeWidth,
      onProgress: (v) =>
          onProgress?.call('Burning edited captions...', 0.15 + v * 0.85),
    );
    onProgress?.call('Captions burned: ${p.basename(out)}', 1.0);
    return out;
  }

  /// 4A. Built-in Motion Graphics Templates (100% Offline via FFmpeg)
  static Future<String> applyMotionGraphic(
    String inputPath, {
    required String template,
    required String text,
    String fontPath = r'C:\Windows\Fonts\arialbd.ttf',
    String color = 'white',
    double startSec = 1.0,
    double endSec = 6.0,
    void Function(double progress)? onProgress,
  }) async {
    final outDir = FFmpegService.customOutputDir ?? p.dirname(inputPath);
    final name = p.basenameWithoutExtension(inputPath);
    final ext = p.extension(inputPath);
    final outputPath = p.join(outDir, '${name}_$template$ext');

    final safeFont = fontPath.replaceAll('\\', '/').replaceAll(':', '\\:');
    final safeText = text
        .replaceAll('\\', '\\\\')
        .replaceAll("'", "\\'")
        .replaceAll(':', '\\:');

    String vf;
    switch (template) {
      case 'slide_title':
        vf = "drawtext=fontfile='$safeFont':text='$safeText':fontcolor=$color:fontsize=54:"
            "x='if(lt(t,$startSec+0.6), -text_w + ((w+text_w)/2)*((t-$startSec)/0.6), (w-text_w)/2)':"
            "y=(h-text_h)/2:box=1:boxcolor=black@0.55:boxborderw=14:"
            "enable='between(t,$startSec,$endSec)'";
        break;
      case 'fade_title':
        vf = "drawtext=fontfile='$safeFont':text='$safeText':fontcolor=$color:fontsize=54:"
            "x=(w-text_w)/2:y=(h-text_h)/2:"
            "alpha='if(lt(t,$startSec+0.6),(t-$startSec)/0.6,if(gt(t,$endSec-0.6),($endSec-t)/0.6,1))':"
            "enable='between(t,$startSec,$endSec)'";
        break;
      case 'lower_third':
        vf = "drawbox=x=40:y=ih-130:w=560:h=75:color=0x06B6D4@0.85:t=fill:enable='between(t,$startSec,$endSec)',"
            "drawtext=fontfile='$safeFont':text='$safeText':fontcolor=white:fontsize=34:"
            "x=65:y=h-108:enable='between(t,$startSec,$endSec)'";
        break;
      default:
        final dur = (endSec - startSec).clamp(1.0, 9999.0);
        vf = "drawbox=x=0:y=ih-12:w='iw*min(1,t/$dur)':h=12:color=0x06B6D4@0.95:t=fill";
        break;
    }

    final process = await Process.start(FFmpegService.ffmpegPath, [
      '-y',
      '-i',
      inputPath,
      '-vf',
      vf,
      '-c:a',
      'copy',
      outputPath,
    ]);

    final errBuf = StringBuffer();
    await for (final line in process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      errBuf.writeln(line);
    }
    final code = await process.exitCode;
    if (code != 0) throw Exception('Motion Graphic Error:\n$errBuf');
    onProgress?.call(1.0);
    return outputPath;
  }

  /// 4B. External Remotion CLI Renderer
  static Future<String> renderRemotionProject(
    String projectDir,
    String compositionId, {
    void Function(String status)? onStatus,
  }) async {
    final outDir = FFmpegService.customOutputDir ?? projectDir;
    final outputPath = p.join(
      outDir,
      'remotion_${compositionId}_${DateTime.now().millisecondsSinceEpoch}.mp4',
    );

    onStatus?.call('Running npx remotion render $compositionId...');
    final res = await Process.run(
      'npx.cmd',
      ['remotion', 'render', compositionId, outputPath],
      workingDirectory: projectDir,
      runInShell: true,
    );
    if (res.exitCode != 0) {
      throw Exception(
          'Remotion CLI Error (ensure Node.js & project deps are installed):\n${res.stderr}');
    }
    return outputPath;
  }

  // ===========================================================================
  // 5. HYBRID VOICEOVER GENERATOR (100% Offline Windows TTS + Free Neural TTS)
  // ===========================================================================

  /// List installed offline voices on this Windows PC (SAPI5)
  static Future<List<String>> listOfflineWindowsVoices() async {
    try {
      final res = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        r'Add-Type -AssemblyName System.Speech; '
            r'(New-Object System.Speech.Synthesis.SpeechSynthesizer).GetInstalledVoices() | '
            r'ForEach-Object { $_.VoiceInfo.Name }',
      ]);
      if (res.exitCode == 0) {
        final names = res.stdout
            .toString()
            .split(RegExp(r'[\r\n]+'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (names.isNotEmpty) return names;
      }
    } catch (_) {}
    return ['Default System Voice'];
  }

  /// Generate a clean MP3 Voiceover file (Offline Mode OR Free Neural Urdu/English Mode)
  static Future<String> generateVoiceover({
    required String script,
    required bool offlineMode,
    String neuralVoiceId = 'ur-PK-AsadNeural',
    String? offlineVoiceName,
    double speed = 1.0,
    void Function(String status, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final cleanScript = script.trim();
    if (cleanScript.isEmpty) {
      throw Exception('Please enter a voiceover script first.');
    }

    final outDir = FFmpegService.customOutputDir ??
        p.join(
            Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path,
            'Downloads');
    await Directory(outDir).create(recursive: true);

    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final tag = offlineMode ? 'offline_vo' : 'neural_vo';
    final outputMp3 = p.join(outDir, 'voiceover_${tag}_$stamp.mp3');

    if (offlineMode) {
      return await _generateOfflineWindowsVoiceover(
        script: cleanScript,
        outputMp3: outputMp3,
        voiceName: offlineVoiceName,
        speed: speed,
        onProgress: onProgress,
      );
    } else {
      return await _generateNeuralVoiceover(
        script: cleanScript,
        outputMp3: outputMp3,
        voiceId: neuralVoiceId,
        speed: speed,
        onProgress: onProgress,
      );
    }
  }

  /// Mode A: 100% Offline Voiceover via Windows System.Speech (Zero Internet)
  static Future<String> _generateOfflineWindowsVoiceover({
    required String script,
    required String outputMp3,
    String? voiceName,
    required double speed,
    void Function(String status, double progress)? onProgress,
  }) async {
    onProgress?.call('Synthesizing 100% offline Windows voiceover...', 0.25);

    final tempDir = await Directory.systemTemp.createTemp('ff_vo_offline_');
    final txtFile = File(p.join(tempDir.path, 'script.txt'));
    final wavFile = p.join(tempDir.path, 'raw.wav');

    try {
      // Write UTF-8 with BOM so PowerShell reads Urdu/English cleanly
      final utf8Bytes = utf8.encode(script);
      await txtFile.writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8Bytes]);

      final sapiRate = ((speed - 1.0) * 6.0).round().clamp(-6, 6);
      final safeTxt = txtFile.path.replaceAll("'", "''");
      final safeWav = wavFile.replaceAll("'", "''");
      final selectVoiceCmd = (voiceName != null &&
              voiceName.isNotEmpty &&
              voiceName != 'Default System Voice')
          ? "try { \$s.SelectVoice('${voiceName.replaceAll("'", "''")}'); } catch {}; "
          : '';

      final psCommand =
          "Add-Type -AssemblyName System.Speech; "
          "\$s = New-Object System.Speech.Synthesis.SpeechSynthesizer; "
          "$selectVoiceCmd"
          "\$s.Rate = $sapiRate; "
          "\$s.SetOutputToWaveFile('$safeWav'); "
          "\$text = [System.IO.File]::ReadAllText('$safeTxt', [System.Text.Encoding]::UTF8); "
          "\$s.Speak(\$text); "
          "\$s.Dispose();";

      final proc = await Process.start('powershell', [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        psCommand,
      ]);
      _activeProcess = proc;
      final errBuf = StringBuffer();
      await for (final line in proc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())) {
        errBuf.writeln(line);
      }
      final code = await proc.exitCode;
      _activeProcess = null;

      if (_cancelRequested) throw Exception('Cancelled by user.');
      if (code != 0 || !File(wavFile).existsSync()) {
        throw Exception('Offline TTS Error:\n$errBuf');
      }

      onProgress?.call('Encoding clean MP3 audio for timeline...', 0.75);
      final encRes = await Process.run(FFmpegService.ffmpegPath, [
        '-y',
        '-i',
        wavFile,
        '-ar',
        '44100',
        '-ac',
        '2',
        '-b:a',
        '192k',
        outputMp3,
      ]);
      if (encRes.exitCode != 0 || !File(outputMp3).existsSync()) {
        throw Exception('Voiceover MP3 encode failed:\n${encRes.stderr}');
      }

      onProgress?.call('Offline voiceover ready!', 1.0);
      return outputMp3;
    } finally {
      _activeProcess = null;
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  /// Mode B: Free Neural Urdu/English Voiceover (Edge Neural TTS + Automatic Fallback)
  static Future<String> _generateNeuralVoiceover({
    required String script,
    required String outputMp3,
    required String voiceId,
    required double speed,
    void Function(String status, double progress)? onProgress,
  }) async {
    final tempDir = await Directory.systemTemp.createTemp('ff_vo_neural_');
    final rawMp3 = p.join(tempDir.path, 'neural_raw.mp3');

    final voiceOpt = neuralVoices.firstWhere(
      (v) => v.id == voiceId,
      orElse: () => neuralVoices.first,
    );

    try {
      // Tier 1: Direct Pure-Dart Edge Neural WebSocket Synthesis
      onProgress?.call('Connecting to Neural voice (${voiceOpt.label})...', 0.2);
      bool generated = false;

      try {
        final chunks = _splitTextIntoChunks(script, 1400);
        final chunkFiles = <String>[];

        for (int i = 0; i < chunks.length; i++) {
          if (_cancelRequested) throw Exception('Cancelled by user.');
          final pct = 0.2 + (0.55 * (i / chunks.length));
          onProgress?.call(
              'Generating Neural voice part ${i + 1}/${chunks.length}...', pct);

          final audioBytes = await _fetchEdgeNeuralAudio(
            text: chunks[i],
            voiceId: voiceId,
            speed: speed,
          );
          if (audioBytes.isEmpty) {
            throw Exception('Empty Neural audio chunk');
          }
          final cPath = p.join(tempDir.path, 'chunk_$i.mp3');
          await File(cPath).writeAsBytes(audioBytes);
          chunkFiles.add(cPath);
        }

        if (chunkFiles.length == 1) {
          await File(chunkFiles.first).copy(rawMp3);
        } else {
          final listFile = File(p.join(tempDir.path, 'list.txt'));
          await listFile.writeAsString(
            chunkFiles
                .map((f) => "file '${f.replaceAll("'", "'\\''")}'")
                .join('\n'),
          );
          final cat = await Process.run(FFmpegService.ffmpegPath, [
            '-y',
            '-f',
            'concat',
            '-safe',
            '0',
            '-i',
            listFile.path,
            '-c',
            'copy',
            rawMp3,
          ]);
          if (cat.exitCode != 0) throw Exception('Concat failed');
        }
        generated = File(rawMp3).existsSync() && File(rawMp3).lengthSync() > 200;
      } catch (e) {
        if (_cancelRequested) rethrow;
        generated = false;
      }

      // Tier 2: Automatic Free Online Fallback (Chunked Multilingual TTS)
      if (!generated) {
        onProgress?.call('Using backup online voice engine...', 0.35);
        await _fetchBackupOnlineTts(
          script: script,
          langCode: voiceOpt.langCode,
          outputMp3: rawMp3,
          tempDir: tempDir,
          speed: speed,
          onProgress: onProgress,
        );
      }

      if (_cancelRequested) throw Exception('Cancelled by user.');
      onProgress?.call('Mastering voiceover audio...', 0.88);

      final finalizeArgs = <String>[
        '-y',
        '-i',
        rawMp3,
        '-ar',
        '44100',
        '-ac',
        '2',
        '-b:a',
        '192k',
        outputMp3,
      ];
      final res = await Process.run(FFmpegService.ffmpegPath, finalizeArgs);
      if (res.exitCode != 0 || !File(outputMp3).existsSync()) {
        await File(rawMp3).copy(outputMp3);
      }

      onProgress?.call('Neural voiceover ready & added to timeline!', 1.0);
      return outputMp3;
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  static Future<Uint8List> _fetchEdgeNeuralAudio({
    required String text,
    required String voiceId,
    required double speed,
  }) async {
    const trustedToken = '6A5AA1D4EAFF4E9FB37E23D68491D6F4';
    const secMsGecVersion = '1-130.0.2849.68';

    final unixSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final roundedTicks = ((unixSec + 11644473600) ~/ 300) * 300 * 10000000;
    final secMsGec = _sha256Hex('$roundedTicks$trustedToken').toUpperCase();

    final connId = _randomHex32();
    final reqId = _randomHex32();
    final wsUrl =
        'wss://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1'
        '?TrustedClientToken=$trustedToken'
        '&Sec-MS-GEC=$secMsGec'
        '&Sec-MS-GEC-Version=$secMsGecVersion'
        '&ConnectionId=$connId';

    final socket = await WebSocket.connect(
      wsUrl,
      headers: {
        'Origin': 'chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold',
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36 Edg/130.0.0.0',
        'Pragma': 'no-cache',
        'Cache-Control': 'no-cache',
      },
    ).timeout(const Duration(seconds: 15));

    final audioBuilder = BytesBuilder(copy: false);
    final completer = Completer<Uint8List>();

    final sub = socket.listen(
      (dynamic data) {
        if (_cancelRequested) {
          socket.close();
          if (!completer.isCompleted) {
            completer.completeError(Exception('Cancelled by user.'));
          }
          return;
        }
        if (data is String) {
          if (data.contains('Path:turn.end')) {
            socket.close();
            if (!completer.isCompleted) {
              completer.complete(audioBuilder.toBytes());
            }
          }
        } else if (data is List<int>) {
          if (data.length > 2) {
            final headerLen = (data[0] << 8) | data[1];
            final headerEnd = 2 + headerLen;
            if (headerEnd <= data.length) {
              final headerStr =
                  utf8.decode(data.sublist(2, headerEnd), allowMalformed: true);
              if (headerStr.contains('Path:audio')) {
                audioBuilder.add(data.sublist(headerEnd));
              }
            }
          }
        }
      },
      onError: (Object err) {
        if (!completer.isCompleted) completer.completeError(err);
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.complete(audioBuilder.toBytes());
        }
      },
    );

    try {
      final ts = DateTime.now().toUtc().toIso8601String();
      const configPayload =
          '{"context":{"synthesis":{"audio":{"metadataoptions":{'
          '"sentenceBoundaryEnabled":"false","wordBoundaryEnabled":"false"},'
          '"outputFormat":"audio-24khz-48kbitrate-mono-mp3"}}}}';

      socket.add(
        'X-Timestamp:$ts\r\n'
        'Content-Type:application/json; charset=utf-8\r\n'
        'Path:speech.config\r\n\r\n'
        '$configPayload',
      );

      final ratePct = ((speed - 1.0) * 100).round().clamp(-50, 100);
      final rateStr = ratePct >= 0 ? '+$ratePct%' : '$ratePct%';
      final escaped = text
          .replaceAll('&', '&amp;')
          .replaceAll('<', '&lt;')
          .replaceAll('>', '&gt;')
          .replaceAll('"', '&quot;')
          .replaceAll("'", '&apos;');

      final ssml =
          "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='en-US'>"
          "<voice name='$voiceId'>"
          "<prosody pitch='+0Hz' rate='$rateStr' volume='+0%'>$escaped</prosody>"
          "</voice></speak>";

      socket.add(
        'X-RequestId:$reqId\r\n'
        'Content-Type:application/ssml+xml\r\n'
        'X-Timestamp:$ts\r\n'
        'Path:ssml\r\n\r\n'
        '$ssml',
      );

      return await completer.future.timeout(const Duration(seconds: 45));
    } finally {
      await sub.cancel();
      await socket.close();
    }
  }

  static Future<void> _fetchBackupOnlineTts({
    required String script,
    required String langCode,
    required String outputMp3,
    required Directory tempDir,
    required double speed,
    void Function(String status, double progress)? onProgress,
  }) async {
    final chunks = _splitTextIntoChunks(script, 175);
    final chunkFiles = <String>[];
    final client = HttpClient();
    _activeHttpClient = client;

    try {
      for (int i = 0; i < chunks.length; i++) {
        if (_cancelRequested) throw Exception('Cancelled by user.');
        final pct = 0.35 + (0.45 * (i / chunks.length));
        onProgress?.call(
            'Generating voice part ${i + 1}/${chunks.length}...', pct);

        final uri = Uri.https('translate.google.com', '/translate_tts', {
          'ie': 'UTF-8',
          'client': 'tw-ob',
          'tl': langCode,
          'q': chunks[i],
        });
        final req = await client.getUrl(uri);
        req.headers.set('User-Agent', 'Mozilla/5.0');
        final res = await req.close();
        if (res.statusCode != 200) {
          throw Exception(
              'Online voiceover unavailable (HTTP ${res.statusCode}). Try Offline Mode.');
        }
        final bytes = await consolidateHttpStream(res);
        final cPath = p.join(tempDir.path, 'gt_$i.mp3');
        await File(cPath).writeAsBytes(bytes);
        chunkFiles.add(cPath);
      }

      final listFile = File(p.join(tempDir.path, 'gt_list.txt'));
      await listFile.writeAsString(
        chunkFiles
            .map((f) => "file '${f.replaceAll("'", "'\\''")}'")
            .join('\n'),
      );

      final tempoArg = (speed - 1.0).abs() > 0.04
          ? ['-af', 'atempo=${speed.clamp(0.5, 2.0).toStringAsFixed(2)}']
          : ['-c', 'copy'];

      final cat = await Process.run(FFmpegService.ffmpegPath, [
        '-y',
        '-f',
        'concat',
        '-safe',
        '0',
        '-i',
        listFile.path,
        ...tempoArg,
        outputMp3,
      ]);
      if (cat.exitCode != 0 || !File(outputMp3).existsSync()) {
        throw Exception('Failed to assemble voiceover audio:\n${cat.stderr}');
      }
    } finally {
      _activeHttpClient = null;
      client.close();
    }
  }

  static Future<Uint8List> consolidateHttpStream(HttpClientResponse res) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in res) {
      builder.add(chunk);
    }
    return builder.toBytes();
  }

  static List<String> _splitTextIntoChunks(String text, int maxLen) {
    final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.length <= maxLen) return [normalized];

    final sentences = normalized.split(RegExp(r'(?<=[.!?؟۔\n])\s+'));
    final chunks = <String>[];
    final current = StringBuffer();

    for (final s in sentences) {
      if (s.trim().isEmpty) continue;
      if (current.length + s.length + 1 <= maxLen) {
        if (current.isNotEmpty) current.write(' ');
        current.write(s);
      } else {
        if (current.isNotEmpty) {
          chunks.add(current.toString().trim());
          current.clear();
        }
        if (s.length <= maxLen) {
          current.write(s);
        } else {
          final words = s.split(' ');
          for (final w in words) {
            if (current.length + w.length + 1 > maxLen && current.isNotEmpty) {
              chunks.add(current.toString().trim());
              current.clear();
            }
            if (current.isNotEmpty) current.write(' ');
            current.write(w);
          }
        }
      }
    }
    if (current.isNotEmpty) {
      chunks.add(current.toString().trim());
    }
    return chunks;
  }

  static String _randomHex32() {
    final rng = math.Random.secure();
    final buf = StringBuffer();
    for (int i = 0; i < 16; i++) {
      buf.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }

  /// Pure-Dart SHA-256 (zero external package dependencies)
  static String _sha256Hex(String input) {
    const k = <int>[
      0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
      0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
      0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
      0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
      0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
      0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
      0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
      0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
      0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
      0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
      0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ];

    int rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xffffffff;

    final bytes = utf8.encode(input);
    final bitLen = bytes.length * 8;
    final padLen = ((bytes.length + 9 + 63) ~/ 64) * 64;
    final padded = Uint8List(padLen);
    padded.setRange(0, bytes.length, bytes);
    padded[bytes.length] = 0x80;

    final bd = ByteData.sublistView(padded);
    bd.setUint32(padLen - 8, (bitLen ~/ 0x100000000) & 0xffffffff, Endian.big);
    bd.setUint32(padLen - 4, bitLen & 0xffffffff, Endian.big);

    int h0 = 0x6a09e667;
    int h1 = 0xbb67ae85;
    int h2 = 0x3c6ef372;
    int h3 = 0xa54ff53a;
    int h4 = 0x510e527f;
    int h5 = 0x9b05688c;
    int h6 = 0x1f83d9ab;
    int h7 = 0x5be0cd19;

    final w = Uint32List(64);
    for (int offset = 0; offset < padLen; offset += 64) {
      for (int i = 0; i < 16; i++) {
        w[i] = bd.getUint32(offset + i * 4, Endian.big);
      }
      for (int i = 16; i < 64; i++) {
        final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }

      int a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
      for (int i = 0; i < 64; i++) {
        final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        final ch = (e & f) ^ ((~e & 0xffffffff) & g);
        final temp1 = (h + s1 + ch + k[i] + w[i]) & 0xffffffff;
        final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xffffffff;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }

      h0 = (h0 + a) & 0xffffffff;
      h1 = (h1 + b) & 0xffffffff;
      h2 = (h2 + c) & 0xffffffff;
      h3 = (h3 + d) & 0xffffffff;
      h4 = (h4 + e) & 0xffffffff;
      h5 = (h5 + f) & 0xffffffff;
      h6 = (h6 + g) & 0xffffffff;
      h7 = (h7 + h) & 0xffffffff;
    }

    String hex8(int v) => v.toRadixString(16).padLeft(8, '0');
    return '${hex8(h0)}${hex8(h1)}${hex8(h2)}${hex8(h3)}'
        '${hex8(h4)}${hex8(h5)}${hex8(h6)}${hex8(h7)}';
  }

  static Future<void> _rechunkSrtByWords(String srtPath, int maxWords) async {
    final file = File(srtPath);
    if (!file.existsSync() || maxWords <= 0) return;

    final existing = await loadCaptionsFromSrt(srtPath);
    if (existing.isEmpty) return;

    final chunked = <CaptionItem>[];
    int idCounter = 1;

    for (final cap in existing) {
      final words = cap.text
          .replaceAll('\n', ' ')
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();

      if (words.length <= maxWords) {
        chunked.add(cap);
        continue;
      }

      final totalDur = (cap.endSec - cap.startSec).clamp(0.2, 9999.0);
      final totalWords = words.length;
      double cursor = cap.startSec;

      for (int i = 0; i < totalWords; i += maxWords) {
        final endIdx = (i + maxWords).clamp(0, totalWords);
        final slice = words.sublist(i, endIdx);
        final sliceDur = totalDur * (slice.length / totalWords);
        final nextEnd =
            (endIdx == totalWords) ? cap.endSec : (cursor + sliceDur);

        chunked.add(CaptionItem(
          id: 'cap_${DateTime.now().microsecondsSinceEpoch}_${idCounter++}',
          startSec: cursor,
          endSec: nextEnd,
          text: slice.join(' '),
        ));
        cursor = nextEnd;
      }
    }

    await saveCaptionsToSrt(srtPath, chunked);
  }
}
