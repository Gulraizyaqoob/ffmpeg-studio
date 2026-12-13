import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import 'ffmpeg_service.dart';

class AiToolsService {
  static Process? _activeProcess;
  static bool _cancelRequested = false;

  static bool get isCancelRequested => _cancelRequested;

  static void cancelActiveTask() {
    _cancelRequested = true;
    try {
      _activeProcess?.kill(ProcessSignal.sigkill);
    } catch (_) {}
    _activeProcess = null;
  }

  static const Map<String, String> supportedLanguages = {
    'auto': 'Auto Detect',
    'ur': 'Urdu (اردو)',
    'hi': 'Hindi (हिन्दी)',
    'en': 'English',
    'ar': 'Arabic (العربية)',
    'it': 'Italian',
    'es': 'Spanish',
    'fr': 'French',
    'de': 'German',
  };

  static const Map<String, String> whisperModels = {
    'base': 'Base (~148 MB — Bundled & Fastest)',
    'small': 'Small (~488 MB — Balanced)',
    'medium-q5_0': 'Medium Q5_0 (~540 MB — Fast & Accurate)',
    'medium': 'Medium (~1.5 GB — High Accuracy)',
    'large-v3-turbo': 'Large-v3-Turbo (~1.6 GB — Best)',
  };

  static const Map<String, String> _whisperModelUrls = {
    'base':
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin',
    'small':
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin',
    'medium-q5_0':
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-medium-q5_0.bin',
    'medium':
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-medium.bin',
    'large-v3-turbo':
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin',
  };

  /// Edge-TTS Voices (Fixed Male & Female Urdu / Hindi / English)
  static const Map<String, String> edgeTtsVoices = {
    'ur-PK-AsadNeural': 'Urdu (Pakistan) — Asad (Male)',
    'ur-PK-UzmaNeural': 'Urdu (Pakistan) — Uzma (Female)',
    'ur-IN-SalmanNeural': 'Urdu (India) — Salman (Male)',
    'ur-IN-GulNeural': 'Urdu (India) — Gul (Female)',
    'hi-IN-MadhurNeural': 'Hindi — Madhur (Male)',
    'hi-IN-SwaraNeural': 'Hindi — Swara (Female)',
    'en-US-AndrewNeural': 'English (US) — Andrew (Male)',
    'en-US-AriaNeural': 'English (US) — Aria (Female)',
    'en-GB-RyanNeural': 'English (UK) — Ryan (Male)',
    'en-GB-SoniaNeural': 'English (UK) — Sonia (Female)',
  };

  /// Kokoro-TTS Offline English Neural Voices
  static const Map<String, String> kokoroVoices = {
    'af_heart': 'Kokoro US — Heart (Female • Natural)',
    'af_bella': 'Kokoro US — Bella (Female • Warm)',
    'af_sarah': 'Kokoro US — Sarah (Female • Clear)',
    'am_adam': 'Kokoro US — Adam (Male • Deep)',
    'am_michael': 'Kokoro US — Michael (Male • Narrator)',
    'bf_emma': 'Kokoro UK — Emma (Female • British)',
    'bm_george': 'Kokoro UK — George (Male • British)',
  };

  static String get _exeDir => p.dirname(Platform.resolvedExecutable);

  static String get modelsDir {
    final localModels = p.join(_exeDir, 'models');
    if (Directory(localModels).existsSync()) return localModels;
    final appData = Platform.environment['LOCALAPPDATA'] ?? _exeDir;
    final fallback = p.join(appData, 'FFmpegStudioPro', 'models');
    Directory(fallback).createSync(recursive: true);
    return fallback;
  }

  static String get whisperPath {
    for (final name in ['whisper-cli.exe', 'main.exe']) {
      final candidate = p.join(_exeDir, name);
      if (File(candidate).existsSync()) return candidate;
    }
    return 'whisper-cli';
  }

  static String get ytDlpPath {
    final candidate = p.join(_exeDir, 'yt-dlp.exe');
    if (File(candidate).existsSync()) return candidate;
    return 'yt-dlp';
  }

  static String _modelFilePath(String modelSize) {
    final fileName = 'ggml-$modelSize.bin';
    final inExe = p.join(_exeDir, 'models', fileName);
    if (File(inExe).existsSync()) return inExe;
    final appData = Platform.environment['LOCALAPPDATA'] ?? _exeDir;
    final dir = p.join(appData, 'FFmpegStudioPro', 'models');
    Directory(dir).createSync(recursive: true);
    return p.join(dir, fileName);
  }

  static bool isModelReady(String modelSize) {
    final f = File(_modelFilePath(modelSize));
    return f.existsSync() && f.lengthSync() > 10 * 1024 * 1024;
  }

  static Future<void> downloadWhisperModel(
    String modelSize, {
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final url = _whisperModelUrls[modelSize] ?? _whisperModelUrls['base']!;
    final targetPath = _modelFilePath(modelSize);
    final tempPath = '$targetPath.part';

    onProgress?.call('Downloading Whisper $modelSize...', 0.02);
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close();
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode} while downloading $modelSize');
      }
      final totalBytes = res.contentLength;
      int received = 0;
      final sink = File(tempPath).openWrite();

      await for (final chunk in res) {
        if (_cancelRequested) {
          await sink.close();
          if (File(tempPath).existsSync()) File(tempPath).deleteSync();
          throw Exception('Cancelled by user.');
        }
        sink.add(chunk);
        received += chunk.length;
        if (totalBytes > 0) {
          final pct = (received / totalBytes).clamp(0.02, 0.99);
          final mb = (received / (1024 * 1024)).toStringAsFixed(0);
          final totMb = (totalBytes / (1024 * 1024)).toStringAsFixed(0);
          onProgress?.call('Downloading $modelSize ($mb / $totMb MB)...', pct);
        }
      }
      await sink.close();
      if (File(targetPath).existsSync()) File(targetPath).deleteSync();
      File(tempPath).renameSync(targetPath);
      onProgress?.call('Whisper $modelSize ready offline!', 1.0);
    } finally {
      client.close(force: true);
    }
  }

  static String _sanitizeFileName(String name) {
    final clean = name.replaceAll(RegExp(r'[^\w\-]+'), '_');
    return clean.isEmpty ? 'video' : clean;
  }

  static Future<double> probeFps(String videoPath) async {
    try {
      final res = await Process.run(FFmpegService.ffmpegPath, ['-i', videoPath]);
      final m = RegExp(r'(\d+(?:\.\d+)?)\s*fps').firstMatch(res.stderr.toString());
      if (m != null) {
        final fps = double.tryParse(m.group(1)!);
        if (fps != null && fps > 1 && fps < 240) return fps;
      }
    } catch (_) {}
    return 30.0;
  }

  /// Fast Multi-Core & Cancellable Auto-Caption Generator (Beam = 2 + Word Chunker)
  static Future<String> generateAutoCaptions(
    String videoPath, {
    String language = 'auto',
    String modelSize = 'base',
    bool burnIntoVideo = false,
    int maxWordsPerCaption = 4,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;

    if (!isModelReady(modelSize)) {
      await downloadWhisperModel(modelSize, onProgress: onProgress);
    }
    if (_cancelRequested) throw Exception('Cancelled by user.');

    final resolvedWhisper = whisperPath;
    if (resolvedWhisper != 'whisper-cli' && !File(resolvedWhisper).existsSync()) {
      throw Exception('whisper-cli.exe not found at $resolvedWhisper');
    }

    final outDir = FFmpegService.customOutputDir ?? p.dirname(videoPath);
    final safeBaseName = _sanitizeFileName(p.basenameWithoutExtension(videoPath));
    final finalSrtPath = p.join(outDir, '${safeBaseName}_auto.srt');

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
      await wavProc.stderr.drain();
      final wavCode = await wavProc.exitCode;
      _activeProcess = null;
      if (_cancelRequested) throw Exception('Cancelled by user.');
      if (wavCode != 0) throw Exception('Audio extraction failed ($wavCode).');

      onProgress?.call('Step 2/2: Transcribing ($modelSize, Beam=2)...', 0.30);
      final threads = (Platform.numberOfProcessors - 1).clamp(2, 8);
      final args = <String>[
        '-m',
        _modelFilePath(modelSize),
        '-f',
        tempWavPath,
        '-osrt',
        '-of',
        tempOutPrefix,
        '-t',
        '$threads',
        '-bs',
        '2',
        '-pp',
      ];
      if (language != 'auto') {
        args.addAll(['-l', language]);
      }

      final wProc = await Process.start(resolvedWhisper, args);
      _activeProcess = wProc;
      final progRx = RegExp(r'progress\s*=\s*(\d+)%');

      await for (final line in wProc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())) {
        final m = progRx.firstMatch(line);
        if (m != null) {
          final pct = (int.tryParse(m.group(1)!) ?? 0) / 100.0;
          onProgress?.call(
            'Transcribing ($modelSize): ${(pct * 100).round()}%',
            (0.30 + pct * 0.65).clamp(0.30, 0.96),
          );
        }
      }

      final wCode = await wProc.exitCode;
      _activeProcess = null;
      if (_cancelRequested) throw Exception('Cancelled by user.');
      if (wCode != 0 || !File(tempSrtPath).existsSync()) {
        throw Exception('Whisper transcription failed (code $wCode).');
      }

      await File(tempSrtPath).copy(finalSrtPath);
      if (maxWordsPerCaption > 0) {
        await _rechunkSrtByWords(finalSrtPath, maxWordsPerCaption);
      }
      onProgress?.call('Captions ready!', 1.0);
      return finalSrtPath;
    } finally {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// Fixed Urdu / Hindi / English Neural Voiceover (Edge-TTS with exact Male/Female Voice ID)
  static Future<String> generateEdgeVoiceover({
    required String text,
    required String voiceId,
    double ratePercent = 0.0,
    String? outputDir,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final cleanText = text.trim();
    if (cleanText.isEmpty) throw Exception('Please enter text for voiceover.');

    final outFolder = outputDir ??
        FFmpegService.customOutputDir ??
        p.join(Platform.environment['USERPROFILE'] ?? _exeDir, 'Downloads');
    Directory(outFolder).createSync(recursive: true);

    final stamp = DateTime.now().millisecondsSinceEpoch;
    final safeVoice = voiceId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final outPath = p.join(outFolder, 'voice_${safeVoice}_$stamp.mp3');

    final tempDir = await Directory.systemTemp.createTemp('ff_tts_');
    final textFile = File(p.join(tempDir.path, 'script.txt'));
    await textFile.writeAsString(cleanText, encoding: utf8);

    final rateStr = ratePercent >= 0
        ? '+${ratePercent.round()}%'
        : '${ratePercent.round()}%';

    try {
      onProgress?.call('Generating voice ($voiceId)...', 0.25);

      // Direct Python edge_tts call ensures exact voiceId (Male/Female) is always respected
      final pyScript = '''
import asyncio, sys, edge_tts
async def main():
    with open(sys.argv[1], "r", encoding="utf-8") as f:
        txt = f.read().strip()
    comm = edge_tts.Communicate(txt, voice=sys.argv[2], rate=sys.argv[3])
    await comm.save(sys.argv[4])
asyncio.run(main())
''';
      final scriptFile = File(p.join(tempDir.path, 'run_edge.py'));
      await scriptFile.writeAsString(pyScript, encoding: utf8);

      var proc = await Process.start('python', [
        scriptFile.path,
        textFile.path,
        voiceId,
        rateStr,
        outPath,
      ]);
      _activeProcess = proc;
      final errBuf = StringBuffer();
      proc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .listen(errBuf.write);
      var code = await proc.exitCode;
      _activeProcess = null;

      if (code != 0 && errBuf.toString().contains('No module named')) {
        onProgress?.call('Installing edge-tts once...', 0.45);
        final pip = await Process.run('python', ['-m', 'pip', 'install', 'edge-tts']);
        if (pip.exitCode != 0) {
          throw Exception('Please install Python 3 & run: pip install edge-tts');
        }
        onProgress?.call('Generating voice ($voiceId)...', 0.70);
        proc = await Process.start('python', [
          scriptFile.path,
          textFile.path,
          voiceId,
          rateStr,
          outPath,
        ]);
        _activeProcess = proc;
        code = await proc.exitCode;
        _activeProcess = null;
      }

      if (_cancelRequested) throw Exception('Cancelled by user.');
      if (code != 0 || !File(outPath).existsSync()) {
        throw Exception('Voiceover failed: ${errBuf.toString().trim()}');
      }

      onProgress?.call('Voiceover saved!', 1.0);
      return outPath;
    } finally {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// Kokoro-TTS Offline English Neural Voiceover (Runs locally on PC CPU)
  static Future<String> generateKokoroVoiceover({
    required String text,
    required String voiceId,
    double speed = 1.0,
    String? outputDir,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final cleanText = text.trim();
    if (cleanText.isEmpty) throw Exception('Please enter English text for Kokoro.');

    final kokoroDir = p.join(modelsDir, 'kokoro');
    Directory(kokoroDir).createSync(recursive: true);
    final onnxPath = p.join(kokoroDir, 'kokoro-v1.0.onnx');
    final voicesPath = p.join(kokoroDir, 'voices-v1.0.bin');

    if (!File(onnxPath).existsSync()) {
      await _downloadFile(
        'https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/kokoro-v1.0.onnx',
        onnxPath,
        'Downloading Kokoro model (~310 MB)...',
        onProgress,
      );
    }
    if (!File(voicesPath).existsSync()) {
      await _downloadFile(
        'https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/voices-v1.0.bin',
        voicesPath,
        'Downloading Kokoro voices (~27 MB)...',
        onProgress,
      );
    }
    if (_cancelRequested) throw Exception('Cancelled by user.');

    final outFolder = outputDir ??
        FFmpegService.customOutputDir ??
        p.join(Platform.environment['USERPROFILE'] ?? _exeDir, 'Downloads');
    Directory(outFolder).createSync(recursive: true);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final outPath = p.join(outFolder, 'kokoro_${voiceId}_$stamp.wav');

    final tempDir = await Directory.systemTemp.createTemp('ff_kokoro_');
    final textFile = File(p.join(tempDir.path, 'script.txt'));
    await textFile.writeAsString(cleanText, encoding: utf8);

    final pyScript = '''
import sys, soundfile as sf
from kokoro_onnx import Kokoro
with open(sys.argv[1], "r", encoding="utf-8") as f:
    txt = f.read().strip()
kokoro = Kokoro(sys.argv[2], sys.argv[3])
lang = "en-gb" if sys.argv[4].startswith("b") else "en-us"
samples, sr = kokoro.create(txt, voice=sys.argv[4], speed=float(sys.argv[5]), lang=lang)
sf.write(sys.argv[6], samples, sr)
''';
    final scriptFile = File(p.join(tempDir.path, 'run_kokoro.py'));
    await scriptFile.writeAsString(pyScript, encoding: utf8);

    try {
      onProgress?.call('Synthesizing Kokoro ($voiceId)...', 0.45);
      var proc = await Process.start('python', [
        scriptFile.path,
        textFile.path,
        onnxPath,
        voicesPath,
        voiceId,
        speed.toStringAsFixed(2),
        outPath,
      ]);
      _activeProcess = proc;
      final errBuf = StringBuffer();
      proc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .listen(errBuf.write);
      var code = await proc.exitCode;
      _activeProcess = null;

      if (code != 0 && errBuf.toString().contains('No module named')) {
        onProgress?.call('Installing kokoro-onnx & soundfile once...', 0.55);
        final pip = await Process.run(
            'python', ['-m', 'pip', 'install', 'kokoro-onnx', 'soundfile']);
        if (pip.exitCode != 0) {
          throw Exception(
              'Install Python 3 & run: pip install kokoro-onnx soundfile');
        }
        onProgress?.call('Synthesizing Kokoro ($voiceId)...', 0.78);
        proc = await Process.start('python', [
          scriptFile.path,
          textFile.path,
          onnxPath,
          voicesPath,
          voiceId,
          speed.toStringAsFixed(2),
          outPath,
        ]);
        _activeProcess = proc;
        code = await proc.exitCode;
        _activeProcess = null;
      }

      if (_cancelRequested) throw Exception('Cancelled by user.');
      if (code != 0 || !File(outPath).existsSync()) {
        throw Exception('Kokoro TTS failed: ${errBuf.toString().trim()}');
      }

      onProgress?.call('Kokoro voiceover ready!', 1.0);
      return outPath;
    } finally {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  static Future<void> _downloadFile(
    String url,
    String targetPath,
    String label,
    void Function(String msg, double progress)? onProgress,
  ) async {
    final tempPath = '$targetPath.part';
    final client = HttpClient();
    try {
      onProgress?.call(label, 0.05);
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close();
      if (res.statusCode != 200) {
        throw Exception('Download failed (HTTP ${res.statusCode})');
      }
      final total = res.contentLength;
      int rec = 0;
      final sink = File(tempPath).openWrite();
      await for (final chunk in res) {
        if (_cancelRequested) {
          await sink.close();
          if (File(tempPath).existsSync()) File(tempPath).deleteSync();
          throw Exception('Cancelled by user.');
        }
        sink.add(chunk);
        rec += chunk.length;
        if (total > 0) {
          onProgress?.call(label, (rec / total).clamp(0.05, 0.95));
        }
      }
      await sink.close();
      if (File(targetPath).existsSync()) File(targetPath).deleteSync();
      File(tempPath).renameSync(targetPath);
    } finally {
      client.close(force: true);
    }
  }

  /// AI Voice Noise Removal (RNNoise bd.rnnn with built-in fallback)
  static Future<String> removeVoiceNoise(
    String inputPath, {
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final outDir = FFmpegService.customOutputDir ?? p.dirname(inputPath);
    final base = p.basenameWithoutExtension(inputPath);
    final ext = p.extension(inputPath);
    final outPath = p.join(outDir, '${base}_clean$ext');

    final rnnoiseModel = p.join(modelsDir, 'bd.rnnn');
    final hasModel = File(rnnoiseModel).existsSync();
    final filter = hasModel
        ? "arnndn=m='${rnnoiseModel.replaceAll('\\', '/').replaceAll(':', '\\:')}'"
        : 'highpass=f=120,lowpass=f=8000,afftdn=nf=-25';

    onProgress?.call('Cleaning voice noise...', 0.35);
    final proc = await Process.start(FFmpegService.ffmpegPath, [
      '-y',
      '-i',
      inputPath,
      '-c:v',
      'copy',
      '-af',
      filter,
      outPath,
    ]);
    _activeProcess = proc;
    await proc.stderr.drain();
    final code = await proc.exitCode;
    _activeProcess = null;
    if (_cancelRequested) throw Exception('Cancelled by user.');
    if (code != 0) throw Exception('Noise removal failed ($code).');
    onProgress?.call('Noise removed!', 1.0);
    return outPath;
  }

  /// Download Video via yt-dlp
  static Future<String> downloadVideoUrl(
    String url, {
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final outDir = FFmpegService.customOutputDir ??
        p.join(Platform.environment['USERPROFILE'] ?? _exeDir, 'Downloads');
    Directory(outDir).createSync(recursive: true);
    final outTemplate = p.join(outDir, '%(title).60s.%(ext)s');

    onProgress?.call('Downloading video...', 0.15);
    final proc = await Process.start(ytDlpPath, [
      '-f',
      'bestvideo[ext=mp4]+bestaudio[ext=m4a]/best[ext=mp4]/best',
      '--merge-output-format',
      'mp4',
      '-o',
      outTemplate,
      '--print',
      'after_move:filepath',
      url,
    ]);
    _activeProcess = proc;
    String? savedPath;
    proc.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) {
      if (line.trim().isNotEmpty && File(line.trim()).existsSync()) {
        savedPath = line.trim();
      }
    });
    await proc.stderr.drain();
    final code = await proc.exitCode;
    _activeProcess = null;
    if (_cancelRequested) throw Exception('Cancelled by user.');
    if (code != 0 || savedPath == null) {
      throw Exception('Video download failed ($code).');
    }
    onProgress?.call('Download complete!', 1.0);
    return savedPath!;
  }

  /// Load SRT file into CaptionItem list
  static Future<List<CaptionItem>> loadCaptionsFromSrt(String srtPath) async {
    final file = File(srtPath);
    if (!file.existsSync()) return [];
    final content = await file.readAsString(encoding: utf8);
    final blocks = content.replaceAll('\r\n', '\n').trim().split(RegExp(r'\n\s*\n'));
    final items = <CaptionItem>[];
    final timeRx = RegExp(
      r'(\d{2}):(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*(\d{2}):(\d{2}):(\d{2})[,.](\d{3})',
    );

    int idx = 1;
    for (final block in blocks) {
      final lines = block.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
      if (lines.length < 2) continue;
      int timeLineIdx = lines.indexWhere((l) => timeRx.hasMatch(l));
      if (timeLineIdx == -1 || timeLineIdx + 1 >= lines.length) continue;

      final m = timeRx.firstMatch(lines[timeLineIdx])!;
      final start = int.parse(m.group(1)!) * 3600 +
          int.parse(m.group(2)!) * 60 +
          int.parse(m.group(3)!) +
          int.parse(m.group(4)!) / 1000.0;
      final end = int.parse(m.group(5)!) * 3600 +
          int.parse(m.group(6)!) * 60 +
          int.parse(m.group(7)!) +
          int.parse(m.group(8)!) / 1000.0;
      final txt = lines.sublist(timeLineIdx + 1).join('\n');

      items.add(CaptionItem(
        id: 'cap_${DateTime.now().microsecondsSinceEpoch}_${idx++}',
        startSec: start,
        endSec: end > start ? end : start + 0.5,
        text: txt,
      ));
    }
    return items;
  }

  static String _fmtSrtTime(double sec) {
    final msTotal = (sec.clamp(0.0, 999999.0) * 1000).round();
    final h = (msTotal ~/ 3600000).toString().padLeft(2, '0');
    final m = ((msTotal % 3600000) ~/ 60000).toString().padLeft(2, '0');
    final s = ((msTotal % 60000) ~/ 1000).toString().padLeft(2, '0');
    final ms = (msTotal % 1000).toString().padLeft(3, '0');
    return '$h:$m:$s,$ms';
  }

  /// Save CaptionItem list back to SRT
  static Future<void> saveCaptionsToSrt(
      String srtPath, List<CaptionItem> captions) async {
    final buf = StringBuffer();
    for (int i = 0; i < captions.length; i++) {
      final c = captions[i];
      buf.writeln('${i + 1}');
      buf.writeln('${_fmtSrtTime(c.startSec)} --> ${_fmtSrtTime(c.endSec)}');
      buf.writeln(c.text.trim());
      buf.writeln();
    }
    await File(srtPath).writeAsString(buf.toString(), encoding: utf8);
  }

  /// Splits long SRT subtitle blocks into punchy 2-6 word captions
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
