import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import 'ffmpeg_service.dart';

class AiToolsService {
  static Process? _activeProcess;
  static WebSocket? _activeSocket;
  static bool _cancelRequested = false;

  static String geminiApiKey = Platform.environment['GEMINI_API_KEY'] ?? '';
  static bool enableGeminiProofread = false;

  static bool get isCancelRequested => _cancelRequested;

  static void cancelActiveTask() {
    _cancelRequested = true;
    try {
      _activeProcess?.kill(ProcessSignal.sigkill);
    } catch (_) {}
    _activeProcess = null;
    try {
      _activeSocket?.close();
    } catch (_) {}
    _activeSocket = null;
  }

  static String get _settingsFilePath {
    final appData = Platform.environment['LOCALAPPDATA'] ?? _exeDir;
    final dir = p.join(appData, 'FFmpegStudioPro');
    Directory(dir).createSync(recursive: true);
    return p.join(dir, 'ai_settings.json');
  }

  static void loadGeminiSettings() {
    try {
      final file = File(_settingsFilePath);
      if (!file.existsSync()) return;
      final data = jsonDecode(file.readAsStringSync(encoding: utf8));
      if (data is Map) {
        if (data['geminiApiKey'] is String &&
            (data['geminiApiKey'] as String).isNotEmpty) {
          geminiApiKey = data['geminiApiKey'] as String;
        }
        if (data['enableGeminiProofread'] is bool) {
          enableGeminiProofread = data['enableGeminiProofread'] as bool;
        }
      }
    } catch (_) {}
  }

  static void saveGeminiSettings() {
    try {
      final file = File(_settingsFilePath);
      file.writeAsStringSync(
        jsonEncode({
          'geminiApiKey': geminiApiKey.trim(),
          'enableGeminiProofread': enableGeminiProofread,
        }),
        encoding: utf8,
      );
    } catch (_) {}
  }

  static const Map<String, String> supportedLanguages = {
    'auto': 'Auto Detect',
    'ur': 'Urdu (اردو)',
    'ur-roman': 'Roman Urdu (ABC)',
    'hi': 'Hindi (हिन्दी)',
    'en': 'English',
    'ar': 'Arabic (العربية)',
    'tr': 'Turkish (Türkçe)',
    'it': 'Italian',
    'es': 'Spanish',
    'fr': 'French',
    'de': 'German',
  };

  static const Map<String, String> whisperModels = {
    'small': 'Small (~488 MB — Fast & Recommended)',
    'base': 'Base (~148 MB — Ultra Fast)',
    'medium-q5_0': 'Medium Q5_0 (~540 MB — Fast & Accurate)',
    'medium': 'Medium (~1.5 GB — High Accuracy)',
    'large-v3-turbo': 'Large-v3-Turbo (~1.6 GB — Best)',
  };

  static const Map<String, String> _whisperModelUrls = {
    'small':
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin',
    'base':
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin',
    'medium-q5_0':
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-medium-q5_0.bin',
    'medium':
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-medium.bin',
    'large-v3-turbo':
        'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin',
  };

  static const Map<String, int> _minModelBytes = {
    'small': 400 * 1024 * 1024,
    'base': 100 * 1024 * 1024,
    'medium-q5_0': 480 * 1024 * 1024,
    'medium': 1300 * 1024 * 1024,
    'large-v3-turbo': 1400 * 1024 * 1024,
  };

  /// Edge-TTS / Neural Voices (Urdu / Hindi / English)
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

  /// Kokoro-TTS v1.0 Offline Neural Voices (English US/UK + Hindi Male/Female)
  static const Map<String, String> kokoroVoices = {
    'af_heart': 'Kokoro US — Heart (Female • Natural)',
    'af_bella': 'Kokoro US — Bella (Female • Warm)',
    'af_sarah': 'Kokoro US — Sarah (Female • Clear)',
    'af_nicole': 'Kokoro US — Nicole (Female • Soft)',
    'af_sky': 'Kokoro US — Sky (Female • Bright)',
    'am_adam': 'Kokoro US — Adam (Male • Deep)',
    'am_michael': 'Kokoro US — Michael (Male • Narrator)',
    'am_fenrir': 'Kokoro US — Fenrir (Male • Strong)',
    'am_liam': 'Kokoro US — Liam (Male • Calm)',
    'bf_emma': 'Kokoro UK — Emma (Female • British)',
    'bf_isabella': 'Kokoro UK — Isabella (Female • British)',
    'bm_george': 'Kokoro UK — George (Male • British)',
    'bm_lewis': 'Kokoro UK — Lewis (Male • British)',
    'hf_alpha': 'Kokoro Hindi — Swara (Female • हिन्दी)',
    'hf_beta': 'Kokoro Hindi — Kavya (Female • हिन्दी)',
    'hm_omega': 'Kokoro Hindi — Ravi (Male • हिन्दी)',
    'hm_psi': 'Kokoro Hindi — Vikram (Male • हिन्दी)',
  };

  static String get _exeDir => p.dirname(Platform.resolvedExecutable);

  /// Always-writable user AppData folder for downloaded AI models (never fails in Program Files!)
  static String get writableModelsDir {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = p.join(appData, 'FFmpegStudioPro', 'models');
    Directory(dir).createSync(recursive: true);
    return dir;
  }

  /// Always-writable folder for on-demand Python AI packages (avoids Program Files Access Denied)
  static String get writablePyLibsDir {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = p.join(appData, 'FFmpegStudioPro', 'py_libs');
    Directory(dir).createSync(recursive: true);
    return dir;
  }

  static String get modelsDir => writableModelsDir;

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
    final minBytes = _minModelBytes[modelSize] ?? (100 * 1024 * 1024);
    return f.existsSync() && f.lengthSync() >= minBytes;
  }

  static Future<void> downloadWhisperModel(
    String modelSize, {
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final url = _whisperModelUrls[modelSize] ?? _whisperModelUrls['small']!;
    final targetPath = _modelFilePath(modelSize);
    final tempPath = '$targetPath.part';

    if (File(tempPath).existsSync()) {
      try {
        File(tempPath).deleteSync();
      } catch (_) {}
    }

    onProgress?.call('Connecting to download $modelSize...', 0.02);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close();
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode} while downloading $modelSize');
      }
      final totalBytes = res.contentLength;
      int received = 0;
      int lastUiUpdateMs = 0;
      final sink = File(tempPath).openWrite();

      await for (final chunk in res) {
        if (_cancelRequested) {
          await sink.close();
          if (File(tempPath).existsSync()) File(tempPath).deleteSync();
          throw Exception('Cancelled by user.');
        }
        sink.add(chunk);
        received += chunk.length;

        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - lastUiUpdateMs >= 200) {
          lastUiUpdateMs = nowMs;
          final mb = (received / (1024 * 1024)).toStringAsFixed(0);
          if (totalBytes > 0) {
            final pct = (received / totalBytes).clamp(0.02, 0.99);
            final totMb = (totalBytes / (1024 * 1024)).toStringAsFixed(0);
            onProgress?.call('Downloading $modelSize ($mb / $totMb MB)...', pct);
          } else {
            onProgress?.call('Downloading $modelSize ($mb MB)...', 0.15);
          }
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
      final m =
          RegExp(r'(\d+(?:\.\d+)?)\s*fps').firstMatch(res.stderr.toString());
      if (m != null) {
        final fps = double.tryParse(m.group(1)!);
        if (fps != null && fps > 1 && fps < 240) return fps;
      }
    } catch (_) {}
    return 30.0;
  }

  static Future<String> generateAutoCaptions(
    String videoPath, {
    String language = 'auto',
    String modelSize = 'small',
    bool burnIntoVideo = false,
    int maxWordsPerCaption = 4,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;

    if (!isModelReady(modelSize)) {
      await downloadWhisperModel(
        modelSize,
        onProgress: (msg, dlProg) {
          onProgress?.call(msg, (0.02 + dlProg * 0.18).clamp(0.02, 0.20));
        },
      );
    }
    if (_cancelRequested) throw Exception('Cancelled by user.');

    final resolvedWhisper = whisperPath;
    if (resolvedWhisper != 'whisper-cli' && !File(resolvedWhisper).existsSync()) {
      throw Exception('whisper-cli.exe not found at $resolvedWhisper');
    }

    final outDir = FFmpegService.customOutputDir ?? p.dirname(videoPath);
    final safeBaseName =
        _sanitizeFileName(p.basenameWithoutExtension(videoPath));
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
        '-vn',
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

      final cpuThreads = Platform.numberOfProcessors.clamp(2, 16);
      onProgress?.call(
        'Step 2/2: Transcribing ($modelSize, $cpuThreads threads)... 0%',
        0.20,
      );

      final isRomanUrdu = language == 'ur-roman';
      final whisperLangArg = isRomanUrdu ? 'ur' : language;

      final wArgs = <String>[
        '-m',
        _modelFilePath(modelSize),
        '-f',
        tempWavPath,
        '-l',
        whisperLangArg,
        '-t',
        '$cpuThreads',
        '-bs',
        '1',
        '-bo',
        '1',
        '-mc',
        '0',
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
          final mapped = (0.20 + (rawPct / 100.0) * 0.65).clamp(0.20, 0.85);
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

      if (_cancelRequested) throw Exception('Cancelled by user.');
      if (wCode != 0) {
        final details = logBuf.toString().trim();
        throw Exception(
            'whisper.cpp failed (code $wCode): ${details.isEmpty ? "Check whisper-cli.exe DLLs" : details}');
      }

      if (!File(tempSrtPath).existsSync()) {
        throw Exception('Whisper finished, but SRT file was not created.');
      }

      await File(tempSrtPath).copy(finalSrtPath);

      onProgress?.call('Aligning captions to speaker voice...', 0.88);
      await _snapCaptionsToSpeech(tempWavPath, finalSrtPath);

      String geminiNote = '';
      final hasGemini = enableGeminiProofread && geminiApiKey.trim().isNotEmpty;

      if (hasGemini) {
        onProgress?.call(
            'Gemini AI listening to audio & correcting words...', 0.93);
        final audioStatus = await _transcribeAudioWithGemini(
          tempWavPath,
          finalSrtPath,
          languageCode: language,
        );
        if (!audioStatus.startsWith('Gemini Error')) {
          geminiNote = ' ($audioStatus)';
        } else {
          final textStatus = await _proofreadSrtWithGemini(
            finalSrtPath,
            toRomanUrdu: isRomanUrdu,
          );
          geminiNote = ' ($textStatus)';
          if (isRomanUrdu && textStatus.startsWith('Gemini Error')) {
            await _convertSrtToRomanUrdu(finalSrtPath);
          }
        }
      } else if (isRomanUrdu) {
        onProgress?.call('Converting captions to Roman Urdu...', 0.94);
        await _convertSrtToRomanUrdu(finalSrtPath);
        if (enableGeminiProofread) {
          geminiNote = ' (Gemini skipped: Key empty)';
        }
      }

      if (maxWordsPerCaption > 0) {
        await _rechunkSrtByWords(finalSrtPath, maxWordsPerCaption);
      }

      onProgress?.call(
          'Ready: ${p.basename(finalSrtPath)}$geminiNote', 1.0);
      return finalSrtPath;
    } finally {
      _activeProcess = null;
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// Sends compressed audio (~32kbps MP3) + Whisper timestamps to Gemini 2.5 Flash
  static Future<String> _transcribeAudioWithGemini(
    String wavPath,
    String srtPath, {
    required String languageCode,
  }) async {
    final key = geminiApiKey.trim();
    if (key.isEmpty) return 'Gemini Error: Empty API Key';

    final captions = await loadCaptionsFromSrt(srtPath);
    if (captions.isEmpty) return 'No captions';

    final tempMp3 = '$wavPath.gemini.mp3';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);

    try {
      final compRes = await Process.run(FFmpegService.ffmpegPath, [
        '-y',
        '-i',
        wavPath,
        '-ac',
        '1',
        '-ar',
        '16000',
        '-b:a',
        '32k',
        tempMp3,
      ]);
      if (compRes.exitCode != 0 || !File(tempMp3).existsSync()) {
        return 'Gemini Error: Audio compression failed';
      }

      final audioBytes = await File(tempMp3).readAsBytes();
      if (audioBytes.length > 14 * 1024 * 1024) {
        return 'Gemini Error: Audio too long for inline upload';
      }

      final base64Audio = base64Encode(audioBytes);
      final isRomanUrdu = languageCode == 'ur-roman';
      final langName = supportedLanguages[languageCode] ?? 'the spoken language';

      final slotList = [
        for (int i = 0; i < captions.length; i++)
          '${i + 1}|${captions[i].startSec.toStringAsFixed(2)}s-${captions[i].endSec.toStringAsFixed(2)}s|${captions[i].text.replaceAll('\n', ' ').trim()}'
      ].join('\n');

      final instruction = isRomanUrdu
          ? 'Listen carefully to the attached audio track. Below are ${captions.length} numbered subtitle time slots with rough speech-to-text drafts that may contain misheard words.\n'
              'Transcribe what the speaker ACTUALLY says in each time slot into natural, accurate Roman Urdu (English alphabet, e.g. "Assalam o Alaikum dosto, aaj ki video mein").\n'
              'Rules:\n'
              '1. Trust the AUDIO over the rough draft whenever the draft misheard a word.\n'
              '2. Keep the exact same ${captions.length} line numbers.\n'
              '3. Return ONLY lines in the exact format: number|||roman urdu text\n'
              'No markdown, no timestamps, no extra commentary.\n\n$slotList'
          : 'Listen carefully to the attached audio track (language: $langName). Below are ${captions.length} numbered subtitle time slots with rough speech-to-text drafts that may contain misheard words.\n'
              'Transcribe what the speaker ACTUALLY says in each time slot in its original spoken language and script.\n'
              'Rules:\n'
              '1. Trust the AUDIO over the rough draft whenever the draft misheard a word.\n'
              '2. Do NOT translate into another language.\n'
              '3. Keep the exact same ${captions.length} line numbers.\n'
              '4. Return ONLY lines in the exact format: number|||accurate spoken text\n'
              'No markdown, no timestamps, no extra commentary.\n\n$slotList';

      final uri = Uri.https(
        'generativelanguage.googleapis.com',
        '/v1beta/models/gemini-2.5-flash:generateContent',
        {'key': key},
      );

      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'contents': [
          {
            'parts': [
              {
                'inline_data': {
                  'mime_type': 'audio/mp3',
                  'data': base64Audio,
                }
              },
              {'text': instruction},
            ]
          }
        ],
        'generationConfig': {
          'temperature': 0.1,
        },
      }));

      final res = await req.close().timeout(const Duration(seconds: 60));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        String detail = 'HTTP ${res.statusCode}';
        try {
          final errJson = jsonDecode(body);
          final msg = errJson['error']?['message'];
          if (msg is String && msg.isNotEmpty) {
            detail = 'HTTP ${res.statusCode}: ${msg.split('\n').first}';
          }
        } catch (_) {}
        return 'Gemini Error: $detail';
      }

      final decoded = jsonDecode(body);
      final text = decoded['candidates']?[0]?['content']?['parts']?[0]?['text'];
      if (text is! String || text.trim().isEmpty) {
        return 'Gemini Error: Empty AI reply';
      }

      int updatedCount = 0;
      for (final raw in text.trim().split('\n')) {
        final idx = raw.indexOf('|||');
        if (idx <= 0) continue;
        final lineNum = int.tryParse(raw.substring(0, idx).trim());
        final fixedText = raw.substring(idx + 3).trim();
        if (lineNum != null &&
            lineNum >= 1 &&
            lineNum <= captions.length &&
            fixedText.isNotEmpty) {
          captions[lineNum - 1].text = fixedText;
          updatedCount++;
        }
      }

      if (updatedCount > 0) {
        await saveCaptionsToSrt(srtPath, captions);
        return 'Gemini Audio AI: $updatedCount/${captions.length} lines transcribed';
      }
      return 'Gemini Error: Could not parse AI lines';
    } catch (e) {
      return 'Gemini Error: $e';
    } finally {
      client.close(force: true);
      try {
        if (File(tempMp3).existsSync()) File(tempMp3).deleteSync();
      } catch (_) {}
    }
  }

  static Future<void> _snapCaptionsToSpeech(
    String wavPath,
    String srtPath,
  ) async {
    final captions = await loadCaptionsFromSrt(srtPath);
    if (captions.isEmpty) return;

    try {
      final res = await Process.run(FFmpegService.ffmpegPath, [
        '-i',
        wavPath,
        '-af',
        'silencedetect=noise=-32dB:d=0.35',
        '-f',
        'null',
        '-',
      ]);
      final err = res.stderr.toString();
      final startRx = RegExp(r'silence_start:\s*([0-9.]+)');
      final endRx = RegExp(r'silence_end:\s*([0-9.]+)');
      final durRx = RegExp(r'Duration:\s*(\d+):(\d+):(\d+\.\d+)');

      double totalDur = captions.last.endSec + 5.0;
      final dm = durRx.firstMatch(err);
      if (dm != null) {
        totalDur = int.parse(dm.group(1)!) * 3600 +
            int.parse(dm.group(2)!) * 60 +
            double.parse(dm.group(3)!);
      }

      final silences = <({double start, double end})>[];
      double? pendingStart;
      for (final line in err.split('\n')) {
        final sm = startRx.firstMatch(line);
        if (sm != null) {
          pendingStart = double.tryParse(sm.group(1)!);
        }
        final em = endRx.firstMatch(line);
        if (em != null) {
          final endVal = double.tryParse(em.group(1)!) ?? 0.0;
          silences.add((start: pendingStart ?? 0.0, end: endVal));
          pendingStart = null;
        }
      }
      if (pendingStart != null) {
        silences.add((start: pendingStart, end: totalDur));
      }

      if (silences.isEmpty) return;

      final speechSpans = <({double start, double end})>[];
      double cursor = 0.0;
      for (final s in silences) {
        if (s.start > cursor + 0.05) {
          speechSpans.add((start: cursor, end: s.start));
        }
        if (s.end > cursor) cursor = s.end;
      }
      if (totalDur > cursor + 0.05) {
        speechSpans.add((start: cursor, end: totalDur));
      }

      if (speechSpans.isEmpty) return;

      bool changed = false;
      for (int i = 0; i < captions.length; i++) {
        final cap = captions[i];
        final capDur = (cap.endSec - cap.startSec).clamp(0.3, 30.0);

        ({double start, double end})? overlapping;
        for (final sp in speechSpans) {
          if (sp.end > cap.startSec + 0.05 && sp.start < cap.endSec - 0.05) {
            overlapping = sp;
            break;
          }
        }

        if (overlapping != null) {
          if (overlapping.start > cap.startSec + 0.15 &&
              overlapping.start < cap.endSec - 0.15) {
            cap.startSec = overlapping.start;
            changed = true;
          }
        } else {
          final prevEnd = i > 0 ? captions[i - 1].endSec : 0.0;
          ({double start, double end})? targetSpan;
          for (final sp in speechSpans) {
            if (sp.end > prevEnd + 0.05 &&
                sp.start >= cap.startSec - 2.0 &&
                sp.start <= cap.startSec + 32.0) {
              targetSpan = sp;
              break;
            }
          }
          if (targetSpan != null) {
            final newStart = math.max(targetSpan.start, prevEnd);
            final maxEnd = math.min(targetSpan.end, newStart + capDur);
            if (maxEnd > newStart + 0.2) {
              cap.startSec = newStart;
              cap.endSec = maxEnd;
              changed = true;
            }
          }
        }
      }

      if (changed) {
        await saveCaptionsToSrt(srtPath, captions);
      }
    } catch (_) {}
  }

  // =========================================================================
  // BUNDLED & SYSTEM PYTHON DETECTOR
  // =========================================================================
  static Future<String?> _findRealPythonExe() async {
    final candidates = <String>[
      // 1. Bundled Portable Python inside app folder (Works on every PC!)
      p.join(_exeDir, 'python_env', 'python.exe'),
    ];
    final localApp = Platform.environment['LOCALAPPDATA'] ?? '';
    final userProf = Platform.environment['USERPROFILE'] ?? '';

    for (final ver in ['313', '312', '311', '310', '39']) {
      if (localApp.isNotEmpty) {
        candidates.add(
            p.join(localApp, 'Programs', 'Python', 'Python$ver', 'python.exe'));
      }
      if (userProf.isNotEmpty) {
        candidates.add(p.join(userProf, 'miniconda3', 'python.exe'));
        candidates.add(p.join(userProf, 'anaconda3', 'python.exe'));
      }
      candidates.add('C:\\Python$ver\\python.exe');
      candidates.add('C:\\Program Files\\Python$ver\\python.exe');
    }
    candidates.addAll(['python', 'python3']);

    for (final exe in candidates) {
      if (exe.contains('\\') && !File(exe).existsSync()) continue;
      if (exe.toLowerCase().contains('windowsapps')) continue;
      try {
        final res =
            await Process.run(exe, ['-c', 'import sys; print(sys.executable)'])
                .timeout(const Duration(seconds: 4));
        if (res.exitCode == 0) {
          final realPath = res.stdout.toString().trim();
          if (realPath.isNotEmpty &&
              !realPath.toLowerCase().contains('windowsapps') &&
              File(realPath).existsSync()) {
            return realPath;
          }
        }
      } catch (_) {}
    }
    return null;
  }

  // =========================================================================
  // URDU / HINDI / ENGLISH VOICEOVER (Bundled Edge-TTS Male/Female + Fallback)
  // =========================================================================
  static List<String> _splitTextIntoTtsChunks(String text, {int maxLen = 170}) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.length <= maxLen) return [clean];

    final sentences = clean.split(RegExp(r'(?<=[۔\.!\?؟،,])\s+'));
    final chunks = <String>[];
    final buf = StringBuffer();

    for (final s in sentences) {
      if (s.isEmpty) continue;
      if (buf.length + s.length + 1 <= maxLen) {
        if (buf.isNotEmpty) buf.write(' ');
        buf.write(s);
      } else {
        if (buf.isNotEmpty) {
          chunks.add(buf.toString().trim());
          buf.clear();
        }
        if (s.length <= maxLen) {
          buf.write(s);
        } else {
          final words = s.split(' ');
          for (final w in words) {
            if (buf.length + w.length + 1 <= maxLen) {
              if (buf.isNotEmpty) buf.write(' ');
              buf.write(w);
            } else {
              if (buf.isNotEmpty) chunks.add(buf.toString().trim());
              buf
                ..clear()
                ..write(w);
            }
          }
        }
      }
    }
    if (buf.isNotEmpty) chunks.add(buf.toString().trim());
    return chunks.where((c) => c.isNotEmpty).toList();
  }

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

    final pyExe = await _findRealPythonExe();
    if (pyExe != null) {
      final rateStr = ratePercent >= 0
          ? '+${ratePercent.round()}%'
          : '${ratePercent.round()}%';
      final tempDir = await Directory.systemTemp.createTemp('ff_edge_');
      final txtFile = File(p.join(tempDir.path, 'voice_input.txt'));
      await txtFile.writeAsString(cleanText, encoding: utf8);

      try {
        onProgress?.call('Generating Edge-TTS ($voiceId)...', 0.30);
        var proc = await Process.start(pyExe, [
          '-m',
          'edge_tts',
          '--voice',
          voiceId,
          '--rate=$rateStr',
          '--file',
          txtFile.path,
          '--write-media',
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
          await Process.run(pyExe, ['-m', 'pip', 'install', '-U', 'edge-tts']);
          proc = await Process.start(pyExe, [
            '-m',
            'edge_tts',
            '--voice',
            voiceId,
            '--rate=$rateStr',
            '--file',
            txtFile.path,
            '--write-media',
            outPath,
          ]);
          _activeProcess = proc;
          code = await proc.exitCode;
          _activeProcess = null;
        }

        if (_cancelRequested) throw Exception('Cancelled by user.');
        if (code == 0 &&
            File(outPath).existsSync() &&
            File(outPath).lengthSync() > 500) {
          onProgress?.call('Edge-TTS Voiceover ($voiceId) saved!', 1.0);
          return outPath;
        }
      } catch (e) {
        if (_cancelRequested) rethrow;
      } finally {
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      }
    }

    // Fallback TTS if Edge-TTS is unreachable
    final langCode = voiceId.startsWith('ur')
        ? 'ur'
        : voiceId.startsWith('hi')
            ? 'hi'
            : voiceId.startsWith('en-GB')
                ? 'en-uk'
                : 'en';

    final chunks = _splitTextIntoTtsChunks(cleanText, maxLen: 165);
    final tempDir = await Directory.systemTemp.createTemp('ff_tts_');
    final partFiles = <String>[];
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);

    try {
      for (int i = 0; i < chunks.length; i++) {
        if (_cancelRequested) throw Exception('Cancelled by user.');
        final pct = (0.15 + ((i + 1) / chunks.length) * 0.65).clamp(0.15, 0.80);
        onProgress?.call(
            'Generating Voice (${i + 1}/${chunks.length})...', pct);

        final uri = Uri.https('translate.google.com', '/translate_tts', {
          'ie': 'UTF-8',
          'client': 'tw-ob',
          'tl': langCode,
          'q': chunks[i],
        });

        final req = await client.getUrl(uri);
        req.headers.set(
          'User-Agent',
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        );
        final res = await req.close().timeout(const Duration(seconds: 20));
        if (res.statusCode != 200) {
          throw Exception('TTS HTTP ${res.statusCode} — check internet connection.');
        }

        final partPath = p.join(tempDir.path, 'part_$i.mp3');
        final sink = File(partPath).openWrite();
        await res.pipe(sink);
        if (File(partPath).existsSync() && File(partPath).lengthSync() > 100) {
          partFiles.add(partPath);
        }
      }

      if (partFiles.isEmpty) {
        throw Exception('No audio generated. Please check internet connection.');
      }

      onProgress?.call('Finalizing voiceover audio...', 0.88);
      final tempo = (1.0 + (ratePercent / 100.0)).clamp(0.7, 1.4);

      if (partFiles.length == 1 && (tempo - 1.0).abs() < 0.02) {
        await File(partFiles.first).copy(outPath);
      } else {
        final listFile = File(p.join(tempDir.path, 'concat.txt'));
        await listFile.writeAsString(
          partFiles
              .map((f) =>
                  "file '${f.replaceAll('\\', '/').replaceAll("'", "'\\''")}'")
              .join('\n'),
        );

        final ffArgs = <String>[
          '-y',
          '-f',
          'concat',
          '-safe',
          '0',
          '-i',
          listFile.path,
          if ((tempo - 1.0).abs() >= 0.02) ...[
            '-af',
            'atempo=${tempo.toStringAsFixed(2)}',
          ],
          '-c:a',
          'libmp3lame',
          '-q:a',
          '2',
          outPath,
        ];
        final ffRes = await Process.run(FFmpegService.ffmpegPath, ffArgs);
        if (ffRes.exitCode != 0 || !File(outPath).existsSync()) {
          await File(partFiles.first).copy(outPath);
        }
      }

      onProgress?.call('Voiceover saved!', 1.0);
      return outPath;
    } finally {
      client.close(force: true);
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  // =========================================================================
  // KOKORO-TTS OFFLINE NEURAL VOICEOVER (English + Hindi • Bundled Python)
  // =========================================================================
  static Future<String> generateKokoroVoiceover({
    required String text,
    required String voiceId,
    double speed = 1.0,
    String? outputDir,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final cleanText = text.trim();
    if (cleanText.isEmpty) {
      throw Exception('Please enter script text for Kokoro.');
    }

    final isHindiVoice = voiceId.startsWith('h');
    if (!isHindiVoice && RegExp(r'[\u0600-\u06FF]').hasMatch(cleanText)) {
      throw Exception(
          'For Urdu script, select "Urdu / Edge-TTS" tab. For Hindi, select a Kokoro Hindi voice.');
    }

    final pyExe = await _findRealPythonExe();
    if (pyExe == null) {
      throw Exception(
          'Bundled Python not found. Reinstall latest build or install Python 3.11+.');
    }

    final kokoroDir = p.join(modelsDir, 'kokoro');
    Directory(kokoroDir).createSync(recursive: true);
    final onnxPath = p.join(kokoroDir, 'kokoro-v1.0.onnx');
    final voicesPath = p.join(kokoroDir, 'voices-v1.0.bin');

    if (!File(onnxPath).existsSync() ||
        File(onnxPath).lengthSync() < 100000000) {
      await _downloadFile(
        'https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/kokoro-v1.0.onnx',
        onnxPath,
        'Downloading Kokoro model (~310 MB)...',
        onProgress,
      );
    }
    if (!File(voicesPath).existsSync() ||
        File(voicesPath).lengthSync() < 1000000) {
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
v = sys.argv[4]
lang = "hi" if v.startswith("h") else ("en-gb" if v.startswith("b") else "en-us")
samples, sr = kokoro.create(txt, voice=v, speed=float(sys.argv[5]), lang=lang)
sf.write(sys.argv[6], samples, sr)
''';
    final scriptFile = File(p.join(tempDir.path, 'run_kokoro.py'));
    await scriptFile.writeAsString(pyScript, encoding: utf8);

    try {
      onProgress?.call('Synthesizing Kokoro ($voiceId)...', 0.45);
      var proc = await Process.start(pyExe, [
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
            pyExe, ['-m', 'pip', 'install', 'kokoro-onnx', 'soundfile']);
        if (pip.exitCode != 0) {
          throw Exception(
              'pip install failed: ${pip.stderr.toString().trim()}');
        }
        errBuf.clear();
        onProgress?.call('Synthesizing Kokoro ($voiceId)...', 0.78);
        proc = await Process.start(pyExe, [
          scriptFile.path,
          textFile.path,
          onnxPath,
          voicesPath,
          voiceId,
          speed.toStringAsFixed(2),
          outPath,
        ]);
        _activeProcess = proc;
        proc.stderr
            .transform(const Utf8Decoder(allowMalformed: true))
            .listen(errBuf.write);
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
    Directory(p.dirname(targetPath)).createSync(recursive: true);
    final tempPath = '$targetPath.part';
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 25);
    try {
      onProgress?.call(label, 0.05);
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close();
      if (res.statusCode != 200) {
        throw Exception('Download failed (HTTP ${res.statusCode})');
      }
      final total = res.contentLength;
      int rec = 0;
      int lastUiMs = 0;
      final sink = File(tempPath).openWrite();
      await for (final chunk in res) {
        if (_cancelRequested) {
          await sink.close();
          if (File(tempPath).existsSync()) File(tempPath).deleteSync();
          throw Exception('Cancelled by user.');
        }
        sink.add(chunk);
        rec += chunk.length;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - lastUiMs >= 200) {
          lastUiMs = nowMs;
          final mb = (rec / (1024 * 1024)).toStringAsFixed(1);
          if (total > 0) {
            final totMb = (total / (1024 * 1024)).toStringAsFixed(0);
            onProgress?.call(
              '$label ($mb / $totMb MB)',
              (rec / total).clamp(0.05, 0.95),
            );
          } else {
            onProgress?.call('$label ($mb MB)', 0.25);
          }
        }
      }
      await sink.close();
      if (File(targetPath).existsSync()) File(targetPath).deleteSync();
      File(tempPath).renameSync(targetPath);
    } finally {
      client.close(force: true);
    }
  }

  /// 1-Click Offline HD AI Image Background Removal (IS-Net General Use • 1024x1024)
  /// 10x higher resolution than u2netp (320x320) -> studio-clean edges around hands,
  /// fur, hair & tight gaps even on complex multi-color backgrounds (~4-7s on CPU).
  static Future<String> removeImageBackground(
    String imagePath, {
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    if (!File(imagePath).existsSync()) {
      throw Exception('Image file not found: $imagePath');
    }

    final pyExe = await _findRealPythonExe();
    if (pyExe == null) {
      throw Exception(
          'Python not found. Install Python 3.11+ or use the bundled build to enable AI Background Removal.');
    }

    // 1. Locate bundled isnet-general-use.onnx OR download once into writable %LOCALAPPDATA%\FFmpegStudioPro\models (~176 MB)
    const modelFileName = 'isnet-general-use.onnx';
    const minModelSizeBytes = 150 * 1024 * 1024;
    final bundledModel = p.join(_exeDir, 'models', modelFileName);
    final userModel = p.join(writableModelsDir, modelFileName);
    final String modelPath = (File(bundledModel).existsSync() &&
            File(bundledModel).lengthSync() >= minModelSizeBytes)
        ? bundledModel
        : userModel;

    if (!File(modelPath).existsSync() ||
        File(modelPath).lengthSync() < minModelSizeBytes) {
      await _downloadFile(
        'https://github.com/danielgatis/rembg/releases/download/v0.0.0/isnet-general-use.onnx',
        modelPath,
        'Downloading HD AI Model (IS-Net)',
        (msg, pVal) =>
            onProgress?.call(msg, (0.05 + pVal * 0.45).clamp(0.05, 0.50)),
      );
    }
    if (_cancelRequested) throw Exception('Cancelled by user.');

    // 2. Verify lightweight Python deps using writable AppData py_libs (safe even inside Program Files!)
    final pyLibsDir = writablePyLibsDir;
    final baseEnv = <String, String>{
      'PYTHONUNBUFFERED': '1',
      'PYTHONIOENCODING': 'utf-8',
      'OMP_NUM_THREADS': '${Platform.numberOfProcessors.clamp(2, 8)}',
      'PYTHONPATH': pyLibsDir,
    };

    onProgress?.call('Checking fast AI runtime...', 0.54);
    final checkRes = await Process.run(
      pyExe,
      [
        '-c',
        'import sys; sys.path.insert(0, sys.argv[1]); import onnxruntime, PIL, numpy; print("OK")',
        pyLibsDir,
      ],
      environment: baseEnv,
    ).timeout(const Duration(seconds: 12));

    if (_cancelRequested) throw Exception('Cancelled by user.');

    if (checkRes.exitCode != 0) {
      onProgress?.call(
          'Installing lightweight AI runtime (~30 MB, one-time)...', 0.56);
      final pipProc = await Process.start(
        pyExe,
        [
          '-m',
          'pip',
          'install',
          '--disable-pip-version-check',
          '--no-input',
          '--progress-bar',
          'off',
          '--target',
          pyLibsDir,
          '--upgrade',
          'onnxruntime',
          'pillow',
          'numpy',
        ],
        environment: baseEnv,
      );
      _activeProcess = pipProc;

      final pipErr = StringBuffer();
      double pipProg = 0.58;

      // Drain BOTH stdout and stderr to prevent Windows pipe buffer deadlock!
      final outFut = pipProc.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) {
        final t = line.trim();
        if (t.isEmpty) return;
        if (t.startsWith('Collecting ') ||
            t.startsWith('Downloading ') ||
            t.startsWith('Installing collected')) {
          pipProg = (pipProg + 0.05).clamp(0.60, 0.78);
          final shortLine = t.length > 52 ? '${t.substring(0, 52)}...' : t;
          onProgress?.call(shortLine, pipProg);
        }
      }).asFuture();

      final errFut = pipProc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) {
        pipErr.writeln(line);
      }).asFuture();

      await Future.wait([outFut, errFut]);
      final pipCode = await pipProc.exitCode;
      _activeProcess = null;

      if (_cancelRequested) throw Exception('Cancelled by user.');
      if (pipCode != 0) {
        throw Exception(
            'Failed to install AI runtime: ${pipErr.toString().trim()}');
      }
    }

    // 3. Pick a guaranteed-writable output folder (falls back to Downloads if image folder is read-only)
    String outDir = FFmpegService.customOutputDir ?? p.dirname(imagePath);
    try {
      Directory(outDir).createSync(recursive: true);
      final probe = File(p.join(
          outDir, '.ff_write_test_${DateTime.now().microsecondsSinceEpoch}'));
      probe.writeAsStringSync('ok');
      probe.deleteSync();
    } catch (_) {
      final userProf = Platform.environment['USERPROFILE'] ??
          Platform.environment['LOCALAPPDATA'] ??
          Directory.systemTemp.path;
      outDir = p.join(userProf, 'Downloads');
      Directory(outDir).createSync(recursive: true);
    }

    final base = p.basenameWithoutExtension(imagePath);
    var outPath = p.join(outDir, '${base}_nobg.png');
    int counter = 1;
    while (File(outPath).existsSync()) {
      outPath = p.join(outDir, '${base}_nobg_$counter.png');
      counter++;
    }

    final tempDir = await Directory.systemTemp.createTemp('ff_isnet_');
    final scriptFile = File(p.join(tempDir.path, 'remove_bg_hd.py'));
    const pyScript = '''
import os, sys
if len(sys.argv) > 4 and sys.argv[4]:
    sys.path.insert(0, sys.argv[4])
import numpy as np
from PIL import Image, ImageOps
import onnxruntime as ort

img_path, model_path, out_path = sys.argv[1], sys.argv[2], sys.argv[3]
orig = ImageOps.exif_transpose(Image.open(img_path)).convert("RGBA")
orig_size = orig.size

# IS-Net General Use (1024x1024 HD input, mean=0.5, std=1.0)
rgb = orig.convert("RGB").resize((1024, 1024), Image.LANCZOS)
arr = np.asarray(rgb, dtype=np.float32)
mx = float(np.max(arr))
if mx > 0:
    arr = arr / mx
arr = arr - 0.5
inp = np.transpose(arr, (2, 0, 1))[None, :, :, :].astype(np.float32)

opts = ort.SessionOptions()
opts.intra_op_num_threads = max(2, min(8, os.cpu_count() or 4))
opts.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
sess = ort.InferenceSession(model_path, sess_options=opts, providers=["CPUExecutionProvider"])
in_name = sess.get_inputs()[0].name
pred = sess.run(None, {in_name: inp})[0][:, 0, :, :]

mi, ma = float(np.min(pred)), float(np.max(pred))
pred = (pred - mi) / (ma - mi + 1e-8)
pred = np.squeeze(pred)

# Edge & halo cleanup: removes faint semi-transparent haze around hands & tight gaps
# while preserving smooth anti-aliased fur/hair edges
pred = np.clip((pred - 0.08) / (0.92 - 0.08), 0.0, 1.0)

mask = Image.fromarray((pred * 255.0).astype(np.uint8), mode="L")
mask = mask.resize(orig_size, Image.LANCZOS)

empty = Image.new("RGBA", orig_size, (0, 0, 0, 0))
cutout = Image.composite(orig, empty, mask)
cutout.save(out_path, "PNG", compress_level=1)
''';
    await scriptFile.writeAsString(pyScript, encoding: utf8);

    try {
      onProgress?.call('Removing background (HD AI — IS-Net 1024px)...', 0.84);
      final proc = await Process.start(
        pyExe,
        [scriptFile.path, imagePath, modelPath, outPath, pyLibsDir],
        environment: baseEnv,
      );
      _activeProcess = proc;

      final errBuf = StringBuffer();
      final outFut = proc.stdout.drain<void>();
      final errFut = proc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .listen(errBuf.write)
          .asFuture();

      await Future.wait([outFut, errFut]);
      final code = await proc.exitCode;
      _activeProcess = null;

      if (_cancelRequested) throw Exception('Cancelled by user.');
      if (code != 0 ||
          !File(outPath).existsSync() ||
          File(outPath).lengthSync() < 100) {
        throw Exception(
            'Background removal failed ($code): ${errBuf.toString().trim()}');
      }

      onProgress?.call('HD Background removed: ${p.basename(outPath)}', 1.0);
      return outPath;
    } finally {
      _activeProcess = null;
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// 1-Click Offline AI Video Background Removal (Robust Video Matting — MobileNetV3)
  /// Universally optimized for ANY laptop/PC:
  /// - Zero Admin required (models & libs stored in %LOCALAPPDATA%\FFmpegStudioPro)
  /// - Auto-selects best available ONNX provider (CUDA / DirectML / CPU multi-core)
  /// - Zero-disk streaming FFmpeg pipe (low RAM ~1 GB, preserves original audio)
  /// - Smart dynamic downsample_ratio for fast, flicker-free portrait cutouts
  static Future<String> removeVideoBackground(
    String videoPath, {
    String bgMode = 'green', // 'green', 'blur', 'black', 'blue', 'image', 'transparent'
    String qualityMode = 'fast', // 'fast' (auto 480p mask), 'high' (auto 640p mask)
    String? customBgImagePath,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    if (!File(videoPath).existsSync()) {
      throw Exception('Video file not found: $videoPath');
    }
    if (bgMode == 'image' &&
        (customBgImagePath == null || !File(customBgImagePath).existsSync())) {
      throw Exception('Please select a background image first.');
    }

    final pyExe = await _findRealPythonExe();
    if (pyExe == null) {
      throw Exception(
          'Python not found. Install Python 3.11+ or use the bundled build to enable AI Video Background Removal.');
    }

    // 1. Locate bundled rvm_mobilenetv3_fp32.onnx OR download once (~14.3 MB) to writable AppData
    const modelFileName = 'rvm_mobilenetv3_fp32.onnx';
    const minModelBytes = 10 * 1024 * 1024;
    final bundledModel = p.join(_exeDir, 'models', modelFileName);
    final userModel = p.join(writableModelsDir, modelFileName);
    final String modelPath = (File(bundledModel).existsSync() &&
            File(bundledModel).lengthSync() >= minModelBytes)
        ? bundledModel
        : userModel;

    if (!File(modelPath).existsSync() ||
        File(modelPath).lengthSync() < minModelBytes) {
      await _downloadFile(
        'https://github.com/PeterL1n/RobustVideoMatting/releases/download/v1.0.0/rvm_mobilenetv3_fp32.onnx',
        modelPath,
        'Downloading Video AI Model (RVM • 14 MB)',
        (msg, pVal) =>
            onProgress?.call(msg, (0.03 + pVal * 0.14).clamp(0.03, 0.17)),
      );
    }
    if (_cancelRequested) throw Exception('Cancelled by user.');

    // 2. Verify lightweight Python runtime in writable AppData py_libs (no Program Files writes!)
    final pyLibsDir = writablePyLibsDir;
    final baseEnv = <String, String>{
      'PYTHONUNBUFFERED': '1',
      'PYTHONIOENCODING': 'utf-8',
      'OMP_NUM_THREADS': '${Platform.numberOfProcessors.clamp(2, 8)}',
      'PYTHONPATH': pyLibsDir,
    };

    onProgress?.call('Checking AI video runtime...', 0.19);
    final checkRes = await Process.run(
      pyExe,
      [
        '-c',
        'import sys; sys.path.insert(0, sys.argv[1]); import onnxruntime, PIL, numpy; print("OK")',
        pyLibsDir,
      ],
      environment: baseEnv,
    ).timeout(const Duration(seconds: 12));

    if (_cancelRequested) throw Exception('Cancelled by user.');

    if (checkRes.exitCode != 0) {
      onProgress?.call(
          'Installing lightweight AI runtime (~30 MB, one-time)...', 0.21);
      final pipProc = await Process.start(
        pyExe,
        [
          '-m',
          'pip',
          'install',
          '--disable-pip-version-check',
          '--no-input',
          '--progress-bar',
          'off',
          '--target',
          pyLibsDir,
          '--upgrade',
          'onnxruntime',
          'pillow',
          'numpy',
        ],
        environment: baseEnv,
      );
      _activeProcess = pipProc;

      final pipErr = StringBuffer();
      double pipProg = 0.22;

      final outFut = pipProc.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) {
        final t = line.trim();
        if (t.isEmpty) return;
        if (t.startsWith('Collecting ') ||
            t.startsWith('Downloading ') ||
            t.startsWith('Installing collected')) {
          pipProg = (pipProg + 0.03).clamp(0.23, 0.34);
          final shortLine = t.length > 52 ? '${t.substring(0, 52)}...' : t;
          onProgress?.call(shortLine, pipProg);
        }
      }).asFuture();

      final errFut = pipProc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) => pipErr.writeln(line))
          .asFuture();

      await Future.wait([outFut, errFut]);
      final pipCode = await pipProc.exitCode;
      _activeProcess = null;

      if (_cancelRequested) throw Exception('Cancelled by user.');
      if (pipCode != 0) {
        throw Exception(
            'Failed to install AI runtime: ${pipErr.toString().trim()}');
      }
    }

    // 3. Probe video dimensions, FPS & duration via FFmpeg
    onProgress?.call('Analyzing video stream...', 0.24);
    final probeRes =
        await Process.run(FFmpegService.ffmpegPath, ['-i', videoPath]);
    final probeErr = probeRes.stderr.toString();

    int vidW = 1280;
    int vidH = 720;
    final dimMatch =
        RegExp(r'Video:.*?,\s*(\d{2,5})x(\d{2,5})').firstMatch(probeErr);
    if (dimMatch != null) {
      vidW = int.tryParse(dimMatch.group(1)!) ?? 1280;
      vidH = int.tryParse(dimMatch.group(2)!) ?? 720;
    }
    final isRotated =
        RegExp(r'rotation of\s+-?(?:90|270)', caseSensitive: false)
            .hasMatch(probeErr);
    if (isRotated) {
      final tmp = vidW;
      vidW = vidH;
      vidH = tmp;
    }
    // Ensure even dimensions for H.264/VP9 compatibility
    vidW = ((vidW ~/ 2) * 2).clamp(64, 3840);
    vidH = ((vidH ~/ 2) * 2).clamp(64, 3840);

    double fps = 30.0;
    final fpsMatch = RegExp(r'(\d+(?:\.\d+)?)\s*fps').firstMatch(probeErr);
    if (fpsMatch != null) {
      final parsedFps = double.tryParse(fpsMatch.group(1)!);
      if (parsedFps != null && parsedFps > 1 && parsedFps < 121) {
        fps = parsedFps;
      }
    }

    double durSec = 0.0;
    final durMatch =
        RegExp(r'Duration:\s*(\d+):(\d+):(\d+\.\d+)').firstMatch(probeErr);
    if (durMatch != null) {
      durSec = int.parse(durMatch.group(1)!) * 3600 +
          int.parse(durMatch.group(2)!) * 60 +
          double.parse(durMatch.group(3)!);
    }
    final estFrames = math.max(1, (durSec * fps).round());

    // 4. Pick guaranteed-writable output folder (fallback to Downloads if read-only)
    String outDir = FFmpegService.customOutputDir ?? p.dirname(videoPath);
    try {
      Directory(outDir).createSync(recursive: true);
      final probe = File(p.join(
          outDir, '.ff_write_test_${DateTime.now().microsecondsSinceEpoch}'));
      probe.writeAsStringSync('ok');
      probe.deleteSync();
    } catch (_) {
      final userProf = Platform.environment['USERPROFILE'] ??
          Platform.environment['LOCALAPPDATA'] ??
          Directory.systemTemp.path;
      outDir = p.join(userProf, 'Downloads');
      Directory(outDir).createSync(recursive: true);
    }

    final baseName = _sanitizeFileName(p.basenameWithoutExtension(videoPath));
    final outExt = bgMode == 'transparent' ? '.webm' : '.mp4';
    var outPath = p.join(outDir, '${baseName}_nobg_$bgMode$outExt');
    int counter = 1;
    while (File(outPath).existsSync()) {
      outPath = p.join(outDir, '${baseName}_nobg_${bgMode}_$counter$outExt');
      counter++;
    }

    // 5. Write universal streaming RVM processor script
    final tempDir = await Directory.systemTemp.createTemp('ff_rvm_');
    final scriptFile = File(p.join(tempDir.path, 'rvm_video_bg.py'));
    const pyScript = r'''
import os, sys, time, subprocess
if len(sys.argv) > 10 and sys.argv[10]:
    sys.path.insert(0, sys.argv[10])

import numpy as np
from PIL import Image, ImageFilter, ImageOps
import onnxruntime as ort

ffmpeg_exe = sys.argv[1]
in_video = sys.argv[2]
out_video = sys.argv[3]
model_path = sys.argv[4]
w = int(sys.argv[5])
h = int(sys.argv[6])
fps_str = sys.argv[7]
bg_mode = sys.argv[8]
quality_mode = sys.argv[9]
# argv[10] = py_libs_dir
bg_img_path = sys.argv[11] if len(sys.argv) > 11 else ""
est_frames = max(1, int(sys.argv[12])) if len(sys.argv) > 12 else 1

# Universal hardware provider auto-selection (GPU if available, else optimized multi-core CPU)
avail = ort.get_available_providers()
providers = []
for p_name in ("CUDAExecutionProvider", "DmlExecutionProvider", "CoreMLExecutionProvider"):
    if p_name in avail:
        providers.append(p_name)
providers.append("CPUExecutionProvider")

opts = ort.SessionOptions()
cpu_cnt = os.cpu_count() or 4
opts.intra_op_num_threads = max(2, min(8, cpu_cnt))
opts.inter_op_num_threads = 1
opts.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL

try:
    sess = ort.InferenceSession(model_path, sess_options=opts, providers=providers)
except Exception:
    sess = ort.InferenceSession(model_path, sess_options=opts, providers=["CPUExecutionProvider"])

# Smart dynamic downsample_ratio for any video resolution (480p / 720p / 1080p / 4K)
max_dim = max(w, h)
target_short = 640.0 if quality_mode == "high" else 480.0
ds_val = min(1.0, max(0.125, target_short / float(max_dim)))
downsample_ratio = np.array([ds_val], dtype=np.float32)

# Pre-build background array if static color or custom image
bg_arr = None
if bg_mode == "green":
    bg_arr = np.array([0.0, 1.0, 0.0], dtype=np.float32).reshape(1, 1, 3)
elif bg_mode == "blue":
    bg_arr = np.array([0.0, 0.0, 1.0], dtype=np.float32).reshape(1, 1, 3)
elif bg_mode == "black":
    bg_arr = np.array([0.0, 0.0, 0.0], dtype=np.float32).reshape(1, 1, 3)
elif bg_mode == "image" and bg_img_path and os.path.exists(bg_img_path):
    bg_pil = ImageOps.exif_transpose(Image.open(bg_img_path)).convert("RGB")
    bg_pil = ImageOps.fit(bg_pil, (w, h), method=Image.LANCZOS)
    bg_arr = (np.asarray(bg_pil, dtype=np.float32) / 255.0)

# Decoder FFmpeg: streams exact WxH RGB24 frames (handles rotation & odd sizes cleanly)
dec_cmd = [
    ffmpeg_exe, "-hide_banner", "-loglevel", "error",
    "-i", in_video,
    "-vf", f"scale={w}:{h}:flags=bilinear",
    "-f", "rawvideo", "-pix_fmt", "rgb24", "-"
]

# Encoder FFmpeg: streams composited frames back & copies original audio
if bg_mode == "transparent":
    enc_cmd = [
        ffmpeg_exe, "-y", "-hide_banner", "-loglevel", "error",
        "-f", "rawvideo", "-pix_fmt", "rgba", "-s", f"{w}x{h}", "-r", fps_str, "-i", "-",
        "-i", in_video,
        "-map", "0:v:0", "-map", "1:a?",
        "-c:v", "libvpx-vp9", "-pix_fmt", "yuva420p", "-crf", "26", "-b:v", "0", "-deadline", "realtime", "-cpu-used", "6",
        "-c:a", "libopus", "-b:a", "128k",
        "-shortest", out_video
    ]
else:
    enc_cmd = [
        ffmpeg_exe, "-y", "-hide_banner", "-loglevel", "error",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{w}x{h}", "-r", fps_str, "-i", "-",
        "-i", in_video,
        "-map", "0:v:0", "-map", "1:a?",
        "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p",
        "-c:a", "copy", "-movflags", "+faststart",
        "-shortest", out_video
    ]

dec = subprocess.Popen(dec_cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
enc = subprocess.Popen(enc_cmd, stdin=subprocess.PIPE, stderr=subprocess.PIPE)

r1 = np.zeros((1, 1, 1, 1), dtype=np.float32)
r2 = np.zeros((1, 1, 1, 1), dtype=np.float32)
r3 = np.zeros((1, 1, 1, 1), dtype=np.float32)
r4 = np.zeros((1, 1, 1, 1), dtype=np.float32)

frame_bytes = w * h * 3
blur_w = max(32, w // 4)
blur_h = max(32, h // 4)
done = 0
t0 = time.time()
last_print = 0.0

try:
    while True:
        raw = dec.stdout.read(frame_bytes)
        if not raw or len(raw) < frame_bytes:
            break

        frame_u8 = np.frombuffer(raw, dtype=np.uint8).reshape((h, w, 3))
        frame_f = frame_u8.astype(np.float32) * (1.0 / 255.0)
        src = np.transpose(frame_f, (2, 0, 1))[None, :, :, :]

        fgr, pha, r1, r2, r3, r4 = sess.run(
            ["fgr", "pha", "r1o", "r2o", "r3o", "r4o"],
            {
                "src": src,
                "r1i": r1,
                "r2i": r2,
                "r3i": r3,
                "r4i": r4,
                "downsample_ratio": downsample_ratio,
            },
        )

        # fgr: [1,3,H,W] -> [H,W,3], pha: [1,1,H,W] -> [H,W,1]
        fgr_hwc = np.transpose(fgr[0], (1, 2, 0))
        pha_hw1 = np.transpose(pha[0], (1, 2, 0))
        # Subtle edge cleanup to eliminate faint background bleed
        pha_hw1 = np.clip((pha_hw1 - 0.04) / 0.94, 0.0, 1.0)

        if bg_mode == "transparent":
            rgba = np.concatenate([
                np.clip(fgr_hwc * 255.0, 0, 255).astype(np.uint8),
                np.clip(pha_hw1 * 255.0, 0, 255).astype(np.uint8),
            ], axis=2)
            enc.stdin.write(rgba.tobytes())
        else:
            if bg_mode == "blur":
                small = Image.fromarray(frame_u8, mode="RGB").resize((blur_w, blur_h), Image.BILINEAR)
                blurred = small.filter(ImageFilter.GaussianBlur(radius=6)).resize((w, h), Image.BILINEAR)
                cur_bg = np.asarray(blurred, dtype=np.float32) * (1.0 / 255.0)
            else:
                cur_bg = bg_arr

            comp = fgr_hwc * pha_hw1 + cur_bg * (1.0 - pha_hw1)
            enc.stdin.write(np.clip(comp * 255.0, 0, 255).astype(np.uint8).tobytes())

        done += 1
        now = time.time()
        if now - last_print >= 0.30 or done == 1:
            last_print = now
            elapsed = max(0.01, now - t0)
            cur_fps = done / elapsed
            print(f"RVMPROG:{done}|{est_frames}|{cur_fps:.1f}", flush=True)

finally:
    try:
        if dec.stdout:
            dec.stdout.close()
    except Exception:
        pass
    try:
        if enc.stdin:
            enc.stdin.close()
    except Exception:
        pass

dec_err = dec.stderr.read().decode("utf-8", errors="ignore") if dec.stderr else ""
enc_err = enc.stderr.read().decode("utf-8", errors="ignore") if enc.stderr else ""
dec.wait()
enc_code = enc.wait()

if done == 0:
    sys.stderr.write(f"No frames decoded. {dec_err}\n")
    sys.exit(2)
if enc_code != 0:
    sys.stderr.write(f"Encoder failed ({enc_code}): {enc_err}\n")
    sys.exit(enc_code)

print(f"RVMPROG:{done}|{done}|DONE", flush=True)
''';
    await scriptFile.writeAsString(pyScript, encoding: utf8);

    try {
      onProgress?.call('Starting AI Video Background Removal (RVM)...', 0.26);
      final proc = await Process.start(
        pyExe,
        [
          scriptFile.path,
          FFmpegService.ffmpegPath,
          videoPath,
          outPath,
          modelPath,
          '$vidW',
          '$vidH',
          fps.toStringAsFixed(2),
          bgMode,
          qualityMode,
          pyLibsDir,
          customBgImagePath ?? '',
          '$estFrames',
        ],
        environment: baseEnv,
      );
      _activeProcess = proc;

      final errBuf = StringBuffer();
      final outFut = proc.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) {
        final t = line.trim();
        if (t.startsWith('RVMPROG:')) {
          final parts = t.substring(8).split('|');
          if (parts.length >= 2) {
            final curF = int.tryParse(parts[0]) ?? 0;
            final totF = math.max(1, int.tryParse(parts[1]) ?? estFrames);
            final fpsTag =
                (parts.length >= 3 && parts[2] != 'DONE') ? ' • ${parts[2]} fps' : '';
            final ratio = (curF / totF).clamp(0.0, 1.0);
            final mapped = (0.26 + ratio * 0.72).clamp(0.26, 0.98);
            onProgress?.call(
              'Removing Video BG ($curF/$totF frames$fpsTag)...',
              mapped,
            );
          }
        }
      }).asFuture();

      final errFut = proc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) => errBuf.writeln(line))
          .asFuture();

      await Future.wait([outFut, errFut]);
      final code = await proc.exitCode;
      _activeProcess = null;

      if (_cancelRequested) throw Exception('Cancelled by user.');
      if (code != 0 ||
          !File(outPath).existsSync() ||
          File(outPath).lengthSync() < 1024) {
        throw Exception(
            'Video BG removal failed ($code): ${errBuf.toString().trim()}');
      }

      onProgress?.call('Video BG Removed: ${p.basename(outPath)}', 1.0);
      return outPath;
    } finally {
      _activeProcess = null;
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  static Future<String> removeVoiceNoise(
    String inputPath, {
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final outDir = FFmpegService.customOutputDir ?? p.dirname(inputPath);
    final base = p.basenameWithoutExtension(inputPath);
    final ext = p.extension(inputPath);
    final outPath = p.join(outDir, '${base}_clean$ext');

    final bundledRnnn = p.join(_exeDir, 'models', 'bd.rnnn');
    final rnnoiseModel = File(bundledRnnn).existsSync()
        ? bundledRnnn
        : p.join(modelsDir, 'bd.rnnn');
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

  static Future<String> downloadVideoUrl(
    String url, {
    int? maxHeight,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final outDir = FFmpegService.customOutputDir ??
        p.join(Platform.environment['USERPROFILE'] ?? _exeDir, 'Downloads');
    Directory(outDir).createSync(recursive: true);

    // Dedicated temporary folder inside outDir so we ALWAYS detect the exact
    // downloaded file (even with Urdu/Unicode titles or duplicate URLs) and
    // avoid using --print (which turns on quiet mode in yt-dlp).
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final workDir = Directory(p.join(outDir, '.ff_yt_tmp_$stamp'));
    workDir.createSync(recursive: true);

    final resTag = maxHeight != null ? '_${maxHeight}p' : '';
    final outTemplate = p.join(workDir.path, '%(title).60s$resTag.%(ext)s');
    final resLabel = maxHeight != null ? '${maxHeight}p' : 'Best Quality';

    final formatSelector = maxHeight != null
        ? 'bestvideo[height<=$maxHeight][ext=mp4]+bestaudio[ext=m4a]/'
            'bestvideo[height<=$maxHeight]+bestaudio/'
            'best[height<=$maxHeight][ext=mp4]/best[height<=$maxHeight]/best'
        : 'bestvideo[ext=mp4]+bestaudio[ext=m4a]/'
            'bestvideo+bestaudio/best[ext=mp4]/best';

    final ffmpegExe = FFmpegService.ffmpegPath;
    final args = <String>[
      '-f',
      formatSelector,
      '--merge-output-format',
      'mp4',
      '--no-playlist',
      '--no-quiet',
      '--progress',
      '--newline',
      '--no-color',
      '--force-overwrites',
      '--progress-template',
      'download:FFPROG:%(progress.downloaded_bytes)s|%(progress.total_bytes)s|%(progress.total_bytes_estimate)s|%(progress._percent_str)s|%(progress._speed_str)s|%(progress._eta_str)s',
      if (File(ffmpegExe).existsSync()) ...[
        '--ffmpeg-location',
        p.dirname(ffmpegExe),
      ],
      '-o',
      outTemplate,
      url,
    ];

    onProgress?.call('Fetching $resLabel stream...', 0.05);

    try {
      final proc = await Process.start(
        ytDlpPath,
        args,
        environment: {
          'PYTHONUNBUFFERED': '1',
          'PYTHONIOENCODING': 'utf-8',
        },
      );
      _activeProcess = proc;

      final ansiRx = RegExp(r'\x1B\[[0-9;]*[a-zA-Z]');
      final stdPctRx = RegExp(r'\[download\]\s+(\d+(?:\.\d+)?)%');
      final anyPctRx = RegExp(r'(\d+(?:\.\d+)?)%');
      int lastUiMs = 0;

      void emitProgress(String msg, double prog, {bool force = false}) {
        final now = DateTime.now().millisecondsSinceEpoch;
        if (!force && now - lastUiMs < 120) return;
        lastUiMs = now;
        onProgress?.call(msg, prog);
      }

      void handleYtLine(String rawLine) {
        final clean = rawLine.replaceAll(ansiRx, '').trim();
        if (clean.isEmpty) return;

        // 1. Custom FFPROG template (raw bytes + percent + speed + eta)
        if (clean.contains('FFPROG:')) {
          final payload = clean.substring(clean.indexOf('FFPROG:') + 7).trim();
          final parts = payload.split('|');
          double? pct;
          if (parts.length >= 3) {
            final dlBytes = double.tryParse(parts[0].trim());
            final totBytes = double.tryParse(parts[1].trim()) ??
                double.tryParse(parts[2].trim());
            if (dlBytes != null && totBytes != null && totBytes > 0) {
              pct = ((dlBytes / totBytes) * 100.0).clamp(0.0, 100.0);
            }
          }
          if (pct == null && parts.length >= 4) {
            final pm = anyPctRx.firstMatch(parts[3]);
            if (pm != null) {
              pct = double.tryParse(pm.group(1)!);
            }
          }
          if (pct != null) {
            final speed = parts.length >= 5 ? parts[4].trim() : '';
            final eta = parts.length >= 6 ? parts[5].trim() : '';
            final mapped = (0.08 + (pct / 100.0) * 0.84).clamp(0.08, 0.92);
            final extra = (speed.isNotEmpty &&
                    speed != 'NA' &&
                    speed != 'N/A' &&
                    speed != 'Unknown')
                ? ' • $speed${(eta.isNotEmpty && eta != 'NA' && eta != 'N/A' && eta != 'Unknown') ? ' (ETA $eta)' : ''}'
                : '';
            emitProgress(
              'Downloading ($resLabel)... ${pct.toStringAsFixed(0)}%$extra',
              mapped,
              force: pct >= 99.5,
            );
          }
          return;
        }

        // 2. Fallback standard [download] XX% line
        final sm = stdPctRx.firstMatch(clean);
        if (sm != null) {
          final raw = double.tryParse(sm.group(1)!) ?? 0.0;
          final mapped = (0.08 + (raw / 100.0) * 0.84).clamp(0.08, 0.92);
          emitProgress(
            'Downloading ($resLabel)... ${raw.toStringAsFixed(0)}%',
            mapped,
            force: raw >= 99.5,
          );
          return;
        }

        // 3. Merging audio + video notification
        if (clean.startsWith('[Merger]') ||
            clean.startsWith('[Fixup') ||
            clean.contains('Merging formats')) {
          emitProgress('Merging video & audio ($resLabel)...', 0.95,
              force: true);
        }
      }

      final outSub = proc.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(handleYtLine)
          .asFuture();

      final errBuf = StringBuffer();
      final errSub = proc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) {
        errBuf.writeln(line);
        handleYtLine(line);
      }).asFuture();

      await Future.wait([outSub, errSub]);
      final code = await proc.exitCode;
      _activeProcess = null;

      if (_cancelRequested) throw Exception('Cancelled by user.');

      // Find the completed media file inside our dedicated temporary folder
      const mediaExts = {'.mp4', '.mkv', '.webm', '.mov', '.avi', '.m4a', '.mp3'};
      File? downloadedFile;
      int largestBytes = 0;

      if (workDir.existsSync()) {
        for (final ent in workDir.listSync()) {
          if (ent is! File) continue;
          final ext = p.extension(ent.path).toLowerCase();
          if (!mediaExts.contains(ext)) continue;
          // Skip temporary unmerged stream parts like .f137.mp4 or .part
          if (RegExp(r'\.f\d+\.[^.]+$').hasMatch(ent.path)) continue;
          final sz = ent.lengthSync();
          if (sz > largestBytes) {
            largestBytes = sz;
            downloadedFile = ent;
          }
        }
      }

      if (downloadedFile == null || largestBytes < 1024) {
        final errText = errBuf
            .toString()
            .split('\n')
            .where((l) => l.contains('ERROR:'))
            .join('\n')
            .trim();
        throw Exception(
          'Video download failed ($code): ${errText.isNotEmpty ? errText : errBuf.toString().trim()}',
        );
      }

      // Move completed file into outDir cleanly (avoid overwrite collisions)
      final baseName = p.basenameWithoutExtension(downloadedFile.path);
      final ext = p.extension(downloadedFile.path);
      var finalPath = p.join(outDir, '$baseName$ext');
      int counter = 1;
      while (File(finalPath).existsSync()) {
        finalPath = p.join(outDir, '${baseName}_$counter$ext');
        counter++;
      }

      try {
        downloadedFile.renameSync(finalPath);
      } catch (_) {
        downloadedFile.copySync(finalPath);
      }

      onProgress?.call('Adding to Timeline: ${p.basename(finalPath)}', 0.98);
      return finalPath;
    } finally {
      _activeProcess = null;
      try {
        if (workDir.existsSync()) workDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  static Future<List<CaptionItem>> loadCaptionsFromSrt(String srtPath) async {
    final file = File(srtPath);
    if (!file.existsSync()) return [];
    final content = await file.readAsString(encoding: utf8);
    final blocks =
        content.replaceAll('\r\n', '\n').trim().split(RegExp(r'\n\s*\n'));
    final items = <CaptionItem>[];
    final timeRx = RegExp(
      r'(\d{2}):(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*(\d{2}):(\d{2}):(\d{2})[,.](\d{3})',
    );

    int idx = 1;
    for (final block in blocks) {
      final lines = block
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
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

  static Future<String> _proofreadSrtWithGemini(
    String srtPath, {
    bool toRomanUrdu = false,
  }) async {
    final captions = await loadCaptionsFromSrt(srtPath);
    if (captions.isEmpty) return 'No captions';

    int updatedCount = 0;
    String? lastError;
    const batchSize = 15;

    for (int i = 0; i < captions.length; i += batchSize) {
      if (_cancelRequested) break;
      final end = (i + batchSize).clamp(0, captions.length);
      final batch = captions.sublist(i, end);
      final rawLines =
          batch.map((c) => c.text.replaceAll('\n', ' ').trim()).toList();

      final res = await _fetchGeminiProofreadBatch(
        rawLines,
        toRomanUrdu: toRomanUrdu,
      );
      if (res.lines != null && res.lines!.length == batch.length) {
        for (int j = 0; j < batch.length; j++) {
          final cleaned = res.lines![j].trim();
          if (cleaned.isNotEmpty) {
            batch[j].text = cleaned;
            updatedCount++;
          }
        }
      } else if (res.error != null) {
        lastError = res.error;
      }
    }

    if (updatedCount > 0) {
      await saveCaptionsToSrt(srtPath, captions);
      return 'Gemini AI: $updatedCount/${captions.length} lines updated';
    }
    return 'Gemini Error: ${lastError ?? "No response"}';
  }

  static Future<({List<String>? lines, String? error})>
      _fetchGeminiProofreadBatch(
    List<String> lines, {
    bool toRomanUrdu = false,
  }) async {
    final key = geminiApiKey.trim();
    if (key.isEmpty) return (lines: null, error: 'Empty API Key');

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = Uri.https(
        'generativelanguage.googleapis.com',
        '/v1beta/models/gemini-2.5-flash:generateContent',
        {'key': key},
      );

      final numberedInput = [
        for (int i = 0; i < lines.length; i++) '${i + 1}|||${lines[i]}'
      ].join('\n');

      final prompt = toRomanUrdu
          ? 'You are an expert Urdu and Roman Urdu subtitle proofreader. '
              'Fix any speech-to-text errors based on context and convert EVERY line '
              'into natural, accurate Roman Urdu. Keep the exact same number of lines (${lines.length}), '
              'and return ONLY the corrected lines in the exact format "number|||roman urdu text".\n\n$numberedInput'
          : 'You are an expert multilingual subtitle proofreader. Fix ONLY spelling, '
              'punctuation, spacing, and obvious speech-to-text errors in that exact same language. '
              'Keep the exact same number of lines (${lines.length}), and return ONLY '
              'the corrected lines in the exact format "number|||corrected text".\n\n$numberedInput';

      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': prompt}
            ]
          }
        ],
        'generationConfig': {
          'temperature': 0.1,
        },
      }));

      final res = await req.close().timeout(const Duration(seconds: 25));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        return (lines: null, error: 'HTTP ${res.statusCode}');
      }

      final decoded = jsonDecode(body);
      final text = decoded['candidates']?[0]?['content']?['parts']?[0]?['text'];
      if (text is! String || text.trim().isEmpty) {
        return (lines: null, error: 'Empty AI reply');
      }

      final result = List<String>.from(lines);
      for (final raw in text.trim().split('\n')) {
        final idx = raw.indexOf('|||');
        if (idx <= 0) continue;
        final lineNum = int.tryParse(raw.substring(0, idx).trim());
        final fixedText = raw.substring(idx + 3).trim();
        if (lineNum != null &&
            lineNum >= 1 &&
            lineNum <= lines.length &&
            fixedText.isNotEmpty) {
          result[lineNum - 1] = fixedText;
        }
      }
      return (lines: result, error: null);
    } catch (e) {
      return (lines: null, error: e.toString());
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> _convertSrtToRomanUrdu(String srtPath) async {
    final captions = await loadCaptionsFromSrt(srtPath);
    if (captions.isEmpty) return;

    const batchSize = 15;
    for (int i = 0; i < captions.length; i += batchSize) {
      final end = (i + batchSize).clamp(0, captions.length);
      final batch = captions.sublist(i, end);
      final rawLines = batch
          .map((c) => c.text.replaceAll('\n', ' ').trim())
          .toList();

      final onlineLines = await _fetchOnlineRomanUrduBatch(rawLines);
      if (onlineLines != null && onlineLines.length == batch.length) {
        for (int j = 0; j < batch.length; j++) {
          final cleaned = onlineLines[j].trim();
          batch[j].text =
              cleaned.isNotEmpty ? cleaned : _urduToRoman(batch[j].text);
        }
      } else {
        for (final cap in batch) {
          cap.text = _urduToRoman(cap.text);
        }
      }
    }

    await saveCaptionsToSrt(srtPath, captions);
  }

  static Future<List<String>?> _fetchOnlineRomanUrduBatch(
      List<String> lines) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final joined = lines.join('\n');
      final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
        'client': 'gtx',
        'sl': 'ur',
        'tl': 'en',
        'dt': 'rm',
        'q': joined,
      });

      final req = await client.getUrl(uri);
      req.headers.set('User-Agent', 'Mozilla/5.0');
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;

      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! List || decoded.isEmpty || decoded[0] is! List) {
        return null;
      }

      final buf = StringBuffer();
      for (final seg in decoded[0] as List) {
        if (seg is List && seg.length > 3 && seg[3] is String) {
          buf.write(seg[3] as String);
        }
      }

      final fullRoman = buf.toString().trim();
      if (fullRoman.isEmpty) return null;

      final resultLines = fullRoman.split('\n');
      if (resultLines.length == lines.length) {
        return resultLines;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static String _urduToRoman(String input) {
    const wordMap = {
      'السلام': 'Assalam', 'علیکم': 'Alaikum', 'اور': 'aur', 'ہے': 'hai',
      'ہیں': 'hain', 'تھا': 'tha', 'تھی': 'thi', 'تھے': 'the', 'کو': 'ko',
      'کا': 'ka', 'کی': 'ki', 'کے': 'ke', 'میں': 'mein', 'پر': 'par',
      'سے': 'se', 'نے': 'ne', 'یہ': 'yeh', 'وہ': 'woh', 'اس': 'is',
      'ان': 'un', 'ہم': 'hum', 'آپ': 'aap', 'تم': 'tum', 'نہیں': 'nahi',
      'بھی': 'bhi', 'تو': 'to', 'اب': 'ab', 'جب': 'jab', 'تب': 'tab',
      'کیا': 'kya', 'کیوں': 'kyun', 'کیسے': 'kaise', 'کب': 'kab',
      'کہاں': 'kahan', 'بہت': 'bohot', 'اچھا': 'achha', 'ویڈیو': 'video',
      'چینل': 'channel', 'دوستو': 'dosto', 'آج': 'aaj', 'بات': 'baat',
      'کرنا': 'karna', 'کرتے': 'karte', 'ہو': 'ho', 'ہوں': 'hoon',
      'سبسکرائب': 'subscribe', 'لائک': 'like', 'شیئر': 'share', 'کمنٹ': 'comment',
      'مطلب': 'matlab', 'لیکن': 'lekin', 'مگر': 'magar', 'اگر': 'agar',
      'کیونکہ': 'kyunke', 'پاکستان': 'Pakistan', 'دنیا': 'duniya', 'لوگ': 'log',
      'وقت': 'waqt', 'کام': 'kaam', 'نام': 'naam', 'صرف': 'sirf', 'سب': 'sab',
      'کچھ': 'kuch', 'تاکہ': 'taake', 'پہلے': 'pehle', 'بعد': 'baad',
      'ساتھ': 'saath', 'پاس': 'paas', 'ہوتا': 'hota', 'ہوتی': 'hoti',
      'رہا': 'raha', 'رہی': 'rahi', 'رہے': 'rahe', 'گیا': 'gaya', 'گئی': 'gayi',
    };

    const digraphMap = {
      'بھ': 'bh', 'پھ': 'ph', 'تھ': 'th', 'ٹھ': 'th', 'جھ': 'jh',
      'چھ': 'chh', 'دھ': 'dh', 'ڈھ': 'dh', 'کھ': 'kh', 'گھ': 'gh',
    };

    const charMap = {
      'آ': 'aa', 'ا': 'a', 'أ': 'a', 'ب': 'b', 'پ': 'p', 'ت': 't', 'ٹ': 't',
      'ث': 's', 'ج': 'j', 'چ': 'ch', 'ح': 'h', 'خ': 'kh', 'د': 'd', 'ڈ': 'd',
      'ذ': 'z', 'ر': 'r', 'ڑ': 'r', 'ز': 'z', 'ژ': 'zh', 'س': 's', 'ش': 'sh',
      'ص': 's', 'ض': 'z', 'ط': 't', 'ظ': 'z', 'ع': 'a', 'غ': 'gh', 'ف': 'f',
      'ق': 'q', 'ک': 'k', 'گ': 'g', 'ل': 'l', 'م': 'm', 'ن': 'n', 'ں': 'n',
      'و': 'o', 'ہ': 'h', 'ھ': 'h', 'ء': '', 'ی': 'i', 'ے': 'e', '؟': '?',
      '۔': '.', '،': ',',
    };

    final punctRx = RegExp(r'^([^\w\u0600-\u06FF]*)(.*?)([^\w\u0600-\u06FF]*)$');

    return input.split('\n').map((line) {
      return line.split(RegExp(r'\s+')).map((rawWord) {
        if (rawWord.isEmpty) return '';
        final m = punctRx.firstMatch(rawWord);
        final prefix = m?.group(1) ?? '';
        final core = m?.group(2) ?? rawWord;
        final suffix = (m?.group(3) ?? '')
            .replaceAll('۔', '.')
            .replaceAll('،', ',')
            .replaceAll('؟', '?');

        if (wordMap.containsKey(core)) {
          return '$prefix${wordMap[core]}$suffix';
        }

        final buf = StringBuffer();
        for (int i = 0; i < core.length; i++) {
          if (i + 1 < core.length) {
            final pair = core.substring(i, i + 2);
            if (digraphMap.containsKey(pair)) {
              buf.write(digraphMap[pair]);
              i++;
              continue;
            }
          }
          final ch = core[i];
          if (ch == 'و' && i == 0) {
            buf.write('w');
          } else {
            buf.write(charMap[ch] ?? ch);
          }
        }
        return '$prefix$buf$suffix';
      }).join(' ');
    }).join('\n');
  }
}
