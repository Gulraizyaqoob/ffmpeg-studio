import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import 'ffmpeg_service.dart';

class AiToolsService {
  static Process? _activeProcess;
  static WebSocket? _activeSocket;
  static bool _cancelRequested = false;

  /// Free Gemini API Key & Proofread Toggle (Auto-saved in local JSON)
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

  /// App start hone par saved Gemini Key aur toggle load karein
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

  /// Key ya toggle change hone par foran local file mein save karein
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

  /// Pure Dart Edge-TTS Voices (No Python Required — Male & Female Urdu/Hindi/English)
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

  /// Kokoro-TTS Offline English Neural Voices (Requires local Python + kokoro-onnx)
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

  /// Sync-Locked Multi-Core Auto-Caption Generator (Audio-Frame Sync + Native Word Timestamps)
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
      onProgress?.call('Step 1/2: Extracting sync-locked 16kHz audio...', 0.12);
      final wavProc = await Process.start(FFmpegService.ffmpegPath, [
        '-y',
        '-i',
        videoPath,
        '-vn',
        '-af',
        'aresample=async=1:first_pts=0',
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
      final maxCharsPerSegment = (maxWordsPerCaption * 6).clamp(12, 60);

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
        if (maxWordsPerCaption > 0) ...[
          '-ml',
          '$maxCharsPerSegment',
          '-sow',
        ],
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
          final mapped = (0.20 + (rawPct / 100.0) * 0.72).clamp(0.20, 0.92);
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

      String geminiNote = '';
      final hasGemini = enableGeminiProofread && geminiApiKey.trim().isNotEmpty;

      if (isRomanUrdu) {
        if (hasGemini) {
          onProgress?.call(
              'Proofreading & converting to Roman Urdu with Gemini AI...', 0.95);
          final status =
              await _proofreadSrtWithGemini(finalSrtPath, toRomanUrdu: true);
          geminiNote = ' ($status)';
          if (status.startsWith('Gemini Error')) {
            await _convertSrtToRomanUrdu(finalSrtPath);
          }
        } else {
          onProgress?.call('Converting captions to Roman Urdu...', 0.95);
          await _convertSrtToRomanUrdu(finalSrtPath);
          if (enableGeminiProofread) {
            geminiNote = ' (Gemini skipped: Key empty)';
          }
        }
      } else if (hasGemini) {
        onProgress?.call('Proofreading captions with Gemini AI...', 0.95);
        final status =
            await _proofreadSrtWithGemini(finalSrtPath, toRomanUrdu: false);
        geminiNote = ' ($status)';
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

  // =========================================================================
  // PURE DART EDGE-TTS (ZERO PYTHON REQUIRED — Direct WebSocket + Sec-MS-GEC)
  // =========================================================================
  static const String _trustedClientToken = '6A5AA1D4EAFF4E9FB37E23D68491D6F4';
  static const String _secMsGecVersion = '1-130.0.2849.68';

  static String _generateSecMsGec() {
    double ticks = (DateTime.now().toUtc().millisecondsSinceEpoch / 1000.0) +
        11644473600.0;
    ticks -= ticks % 300;
    final int ticksInt = (ticks * 10000000).truncate();
    final strToHash = '$ticksInt$_trustedClientToken';
    return _sha256HexUpper(utf8.encode(strToHash));
  }

  static String _randomHex32() {
    final rng = math.Random.secure();
    final buf = StringBuffer();
    for (int i = 0; i < 32; i++) {
      buf.write(rng.nextInt(16).toRadixString(16));
    }
    return buf.toString();
  }

  static String _escapeXml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  /// Pure Dart Urdu / Hindi / English Neural Voiceover (No Python Needed!)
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

    final rateStr = ratePercent >= 0
        ? '+${ratePercent.round()}%'
        : '${ratePercent.round()}%';

    final connId = _randomHex32();
    final reqId = _randomHex32();
    final secMsGec = _generateSecMsGec();
    final url =
        'wss://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1'
        '?TrustedClientToken=$_trustedClientToken'
        '&Sec-MS-GEC=$secMsGec'
        '&Sec-MS-GEC-Version=$_secMsGecVersion'
        '&ConnectionId=$connId';

    onProgress?.call('Connecting to Edge Neural Voice ($voiceId)...', 0.20);

    final socket = await WebSocket.connect(
      url,
      headers: {
        'Pragma': 'no-cache',
        'Cache-Control': 'no-cache',
        'Origin': 'chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold',
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36 Edg/130.0.0.0',
      },
    );
    _activeSocket = socket;

    final audioBytes = BytesBuilder(copy: false);
    final completer = Completer<void>();

    try {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      const configPayload =
          '{"context":{"synthesis":{"audio":{"metadataoptions":{"sentenceBoundaryEnabled":"false","wordBoundaryEnabled":"false"},"outputFormat":"audio-24khz-48kbitrate-mono-mp3"}}}}';

      socket.add(
        'X-Timestamp:$nowIso\r\n'
        'Content-Type:application/json; charset=utf-8\r\n'
        'Path:speech.config\r\n\r\n'
        '$configPayload',
      );

      final ssml =
          "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='en-US'>"
          "<voice name='$voiceId'>"
          "<prosody pitch='+0Hz' rate='$rateStr' volume='+0%'>"
          '${_escapeXml(cleanText)}'
          '</prosody></voice></speak>';

      socket.add(
        'X-RequestId:$reqId\r\n'
        'Content-Type:application/ssml+xml\r\n'
        'X-Timestamp:$nowIso\r\n'
        'Path:ssml\r\n\r\n'
        '$ssml',
      );

      onProgress?.call('Synthesizing voice ($voiceId)...', 0.45);
      int chunkCount = 0;

      socket.listen(
        (data) {
          if (_cancelRequested) {
            if (!completer.isCompleted) {
              completer.completeError(Exception('Cancelled by user.'));
            }
            return;
          }
          if (data is String) {
            if (data.contains('Path:turn.end')) {
              if (!completer.isCompleted) completer.complete();
            }
          } else if (data is List<int> && data.length > 2) {
            final headerLen = (data[0] << 8) | data[1];
            final audioStart = 2 + headerLen;
            if (audioStart < data.length) {
              final headerStr =
                  utf8.decode(data.sublist(2, audioStart), allowMalformed: true);
              if (headerStr.contains('Path:audio')) {
                audioBytes.add(data.sublist(audioStart));
                chunkCount++;
                final prog = (0.45 + (chunkCount * 0.02)).clamp(0.45, 0.94);
                onProgress?.call('Receiving audio ($voiceId)...', prog);
              }
            }
          }
        },
        onError: (err) {
          if (!completer.isCompleted) completer.completeError(err);
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete();
        },
      );

      await completer.future.timeout(const Duration(seconds: 60));

      if (_cancelRequested) throw Exception('Cancelled by user.');
      final bytes = audioBytes.takeBytes();
      if (bytes.isEmpty) {
        throw Exception('No audio received from Edge-TTS. Check internet.');
      }

      await File(outPath).writeAsBytes(bytes, flush: true);
      onProgress?.call('Voiceover saved!', 1.0);
      return outPath;
    } finally {
      try {
        await socket.close();
      } catch (_) {}
      _activeSocket = null;
    }
  }

  /// Minimal Pure Dart SHA-256 (Zero external package needed for Sec-MS-GEC)
  static String _sha256HexUpper(List<int> input) {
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

    int h0 = 0x6a09e667, h1 = 0xbb67ae85, h2 = 0x3c6ef372, h3 = 0xa54ff53a;
    int h4 = 0x510e527f, h5 = 0x9b05688c, h6 = 0x1f83d9ab, h7 = 0x5be0cd19;

    final bitLen = input.length * 8;
    final padded = List<int>.from(input)..add(0x80);
    while ((padded.length % 64) != 56) {
      padded.add(0);
    }
    for (int i = 56; i >= 0; i -= 8) {
      padded.add((bitLen >> i) & 0xff);
    }

    int rotr(int x, int n) =>
        ((x >> n) | ((x << (32 - n)) & 0xffffffff)) & 0xffffffff;

    final w = List<int>.filled(64, 0);
    for (int offset = 0; offset < padded.length; offset += 64) {
      for (int i = 0; i < 16; i++) {
        w[i] = ((padded[offset + i * 4] << 24) |
                (padded[offset + i * 4 + 1] << 16) |
                (padded[offset + i * 4 + 2] << 8) |
                padded[offset + i * 4 + 3]) &
            0xffffffff;
      }
      for (int i = 16; i < 64; i++) {
        final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
        final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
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

    String hex8(int v) => v.toRadixString(16).padLeft(8, '0').toUpperCase();
    return '${hex8(h0)}${hex8(h1)}${hex8(h2)}${hex8(h3)}${hex8(h4)}${hex8(h5)}${hex8(h6)}${hex8(h7)}';
  }

  /// Kokoro-TTS Offline English Neural Voiceover (Requires Python 3 + kokoro-onnx)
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
              'Kokoro needs Python 3. Install Python & run: pip install kokoro-onnx soundfile');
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

  /// Download Video via yt-dlp with Resolution Selection & Live Progress
  static Future<String> downloadVideoUrl(
    String url, {
    int? maxHeight,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final outDir = FFmpegService.customOutputDir ??
        p.join(Platform.environment['USERPROFILE'] ?? _exeDir, 'Downloads');
    Directory(outDir).createSync(recursive: true);

    final resTag = maxHeight != null ? '_${maxHeight}p' : '';
    final outTemplate = p.join(outDir, '%(title).60s$resTag.%(ext)s');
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
      '--newline',
      if (File(ffmpegExe).existsSync()) ...[
        '--ffmpeg-location',
        p.dirname(ffmpegExe),
      ],
      '-o',
      outTemplate,
      '--print',
      'after_move:filepath',
      url,
    ];

    onProgress?.call('Fetching $resLabel stream...', 0.08);
    final proc = await Process.start(ytDlpPath, args);
    _activeProcess = proc;

    String? savedPath;
    final pctRx = RegExp(r'\[download\]\s+(\d+(?:\.\d+)?)%');

    final outSub = proc.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) {
      final trimmed = line.trim();
      final m = pctRx.firstMatch(trimmed);
      if (m != null) {
        final raw = double.tryParse(m.group(1)!) ?? 0.0;
        final mapped = (0.10 + (raw / 100.0) * 0.85).clamp(0.10, 0.95);
        onProgress?.call(
            'Downloading ($resLabel)... ${raw.toStringAsFixed(0)}%', mapped);
      } else if (trimmed.isNotEmpty && File(trimmed).existsSync()) {
        savedPath = trimmed;
      }
    }).asFuture();

    final errBuf = StringBuffer();
    final errSub = proc.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(errBuf.writeln)
        .asFuture();

    await Future.wait([outSub, errSub]);
    final code = await proc.exitCode;
    _activeProcess = null;

    if (_cancelRequested) throw Exception('Cancelled by user.');
    if (code != 0 || savedPath == null) {
      throw Exception(
          'Video download failed ($code): ${errBuf.toString().trim()}');
    }
    onProgress?.call('Downloaded ($resLabel)!', 1.0);
    return savedPath!;
  }

  /// Load SRT file into CaptionItem list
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

  /// Safety fallback: only splits lines that still exceed maxWords + 1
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

      if (words.length <= maxWords + 1) {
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

  // =========================================================================
  // MULTILINGUAL + ROMAN URDU GEMINI AI PROOFREADER (FREE API TIER)
  // =========================================================================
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

  /// Sends a batch of subtitle lines to Gemini 2.5 Flash for proofreading / Roman Urdu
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
              'The input lines are Urdu speech-to-text transcripts that may contain '
              'recognition or spelling mistakes. Fix any speech-to-text errors based '
              'on context and convert EVERY line into natural, accurate Roman Urdu '
              '(English alphabet, e.g. "Assalam o Alaikum dosto, aaj ki video mein"). '
              'Keep the exact same number of lines (${lines.length}), and return ONLY '
              'the corrected lines in the exact format "number|||roman urdu text" '
              'with no extra explanation or markdown.\n\n$numberedInput'
          : 'You are an expert multilingual subtitle proofreader. Detect the language '
              'of the input lines and fix ONLY spelling, punctuation, spacing, and '
              'obvious speech-to-text errors in that exact same language. '
              'Do NOT translate. Keep the exact same number of lines (${lines.length}), '
              'and return ONLY the corrected lines in the exact format "number|||corrected text" '
              'with no extra explanation or markdown.\n\n$numberedInput';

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
        String detail = 'HTTP ${res.statusCode}';
        try {
          final errJson = jsonDecode(body);
          final msg = errJson['error']?['message'];
          if (msg is String && msg.isNotEmpty) {
            detail = 'HTTP ${res.statusCode}: ${msg.split('\n').first}';
          }
        } catch (_) {}
        return (lines: null, error: detail);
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

  // =========================================================================
  // HYBRID ROMAN URDU ENGINE (ONLINE GOOGLE + OFFLINE FALLBACK)
  // =========================================================================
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
        // Offline Fallback if internet is unavailable
        for (final cap in batch) {
          cap.text = _urduToRoman(cap.text);
        }
      }
    }

    await saveCaptionsToSrt(srtPath, captions);
  }

  /// Online High-Accuracy Urdu -> Roman Urdu Transliteration (No API Key Needed)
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

  /// Improved Offline Fallback Transliterator (Punctuation + Aspirated + Dictionary)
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
