import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import 'audio_cue_analyzer_service.dart';
import 'ffmpeg_service.dart';
import 'piper_tts_service.dart';

class AiToolsService {
  static Process? _activeProcess;
  static WebSocket? _activeSocket;
  static HttpClient? _activeHttpClient;
  static bool _cancelRequested = false;

  static String geminiApiKey = Platform.environment['GEMINI_API_KEY'] ?? '';
  static bool enableGeminiProofread = false;
  static bool enableAutoEmojis = false;
  static String autoEmojiDensity = 'every'; // 'low', 'medium', 'every'
  static String lastCaptionReport = '';

  static bool get isCancelRequested => _cancelRequested;

  static void cancelActiveTask() {
    _cancelRequested = true;
    PiperTtsService.cancel();
    try {
      _activeProcess?.kill(ProcessSignal.sigkill);
    } catch (_) {}
    _activeProcess = null;
    try {
      _activeSocket?.close();
    } catch (_) {}
    _activeSocket = null;
    try {
      _activeHttpClient?.close(force: true);
    } catch (_) {}
    _activeHttpClient = null;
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
        if (data['enableAutoEmojis'] is bool) {
          enableAutoEmojis = data['enableAutoEmojis'] as bool;
        }
        if (data['autoEmojiDensity'] is String &&
            const {'low', 'medium', 'every'}
                .contains(data['autoEmojiDensity'])) {
          autoEmojiDensity = data['autoEmojiDensity'] as String;
        }
        AudioCueAnalyzerService.activeEngine =
            TranscriptionEngineMeta.fromId(
          data['transcriptionEngine'] as String?,
        );
        if (data['elevenLabsApiKey'] is String &&
            (data['elevenLabsApiKey'] as String).isNotEmpty) {
          AudioCueAnalyzerService.elevenLabsApiKey =
              (data['elevenLabsApiKey'] as String).trim();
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
          'enableAutoEmojis': enableAutoEmojis,
          'autoEmojiDensity': autoEmojiDensity,
          'transcriptionEngine': AudioCueAnalyzerService.activeEngine.id,
          'elevenLabsApiKey': AudioCueAnalyzerService.elevenLabsApiKey.trim(),
        }),
        encoding: utf8,
      );
    } catch (_) {}
  }

  /// All 99 Official Whisper Languages (+ Cantonese) + South Asian Regional & Roman Modes
  static const Map<String, String> supportedLanguages = {
    // === PINNED POPULAR ===
    'auto': 'Auto Detect (Whisper)',
    'ur': 'Urdu (اردو)',
    'ur-roman': 'Roman Urdu (ABC)',
    'en': 'English',
    'hi': 'Hindi (हिन्दी)',
    'hi-roman': 'Roman Hindi / Hinglish (ABC)',
    'ar': 'Arabic (العربية)',
    'ar-roman': 'Roman Arabic / Arabizi (ABC)',

    // === REGIONAL & ROMAN MODES (Whisper Timing + Gemini Regional AI) ===
    'pa-pk': 'Punjabi — Pakistani (شاہ مکھی پنجابی)',
    'pa': 'Punjabi — Indian (ਗੁਰਮੁਖੀ ਪੰਜਾਬੀ)',
    'pa-roman': 'Roman Punjabi (ABC)',
    'skr': 'Saraiki (سرائیکی • AI Bridge)',
    'skr-roman': 'Roman Saraiki (ABC)',
    'ps': 'Pashto (پښتو)',
    'ps-roman': 'Roman Pashto (ABC)',
    'sd': 'Sindhi (سنڌي)',
    'sd-roman': 'Roman Sindhi (ABC)',
    'bal': 'Balochi (بلوچی • AI Bridge)',
    'bal-roman': 'Roman Balochi (ABC)',
    'hnd': 'Hindko / Pothohari (ہندکو • AI Bridge)',
    'hnd-roman': 'Roman Hindko / Pothohari (ABC)',
    'bn': 'Bengali (বাংলা)',
    'bn-roman': 'Roman Bengali / Banglish (ABC)',
    'mr': 'Marathi (मराठी)',
    'mr-roman': 'Roman Marathi (ABC)',
    'gu': 'Gujarati (ગુજરાતી)',
    'gu-roman': 'Roman Gujarati (ABC)',
    'te-roman': 'Roman Telugu (ABC)',
    'ta-roman': 'Roman Tamil (ABC)',
    'fa': 'Persian / Farsi (فارسی)',
    'fa-roman': 'Roman Persian / Finglish (ABC)',

    // === ALL REMAINING OFFICIAL WHISPER LANGUAGES (99+ TOTAL) ===
    'af': 'Afrikaans',
    'sq': 'Albanian (Shqip)',
    'am': 'Amharic (አማርኛ)',
    'hy': 'Armenian (Հայերեն)',
    'as': 'Assamese (অসমীয়া)',
    'az': 'Azerbaijani (Azərbaycan)',
    'ba': 'Bashkir (Башҡорт)',
    'eu': 'Basque (Euskara)',
    'be': 'Belarusian (Беларуская)',
    'bs': 'Bosnian (Bosanski)',
    'br': 'Breton (Brezhoneg)',
    'bg': 'Bulgarian (Български)',
    'yue': 'Cantonese (粵語)',
    'ca': 'Catalan (Català)',
    'zh': 'Chinese (中文)',
    'hr': 'Croatian (Hrvatski)',
    'cs': 'Czech (Čeština)',
    'da': 'Danish (Dansk)',
    'nl': 'Dutch (Nederlands)',
    'et': 'Estonian (Eesti)',
    'fo': 'Faroese (Føroyskt)',
    'fi': 'Finnish (Suomi)',
    'fr': 'French (Français)',
    'gl': 'Galician (Galego)',
    'ka': 'Georgian (ქართული)',
    'de': 'German (Deutsch)',
    'el': 'Greek (Ελληνικά)',
    'ht': 'Haitian Creole (Kreyòl)',
    'ha': 'Hausa',
    'haw': 'Hawaiian (ʻŌlelo Hawaiʻi)',
    'he': 'Hebrew (עברית)',
    'hu': 'Hungarian (Magyar)',
    'is': 'Icelandic (Íslenska)',
    'id': 'Indonesian (Bahasa Indonesia)',
    'it': 'Italian (Italiano)',
    'ja': 'Japanese (日本語)',
    'jw': 'Javanese (Basa Jawa)',
    'kn': 'Kannada (ಕನ್ನಡ)',
    'kk': 'Kazakh (Қазақша)',
    'km': 'Khmer (ខ្មែរ)',
    'ko': 'Korean (한국어)',
    'lo': 'Lao (ລາວ)',
    'la': 'Latin (Latina)',
    'lv': 'Latvian (Latviešu)',
    'ln': 'Lingala',
    'lt': 'Lithuanian (Lietuvių)',
    'lb': 'Luxembourgish (Lëtzebuergesch)',
    'mk': 'Macedonian (Македонски)',
    'mg': 'Malagasy',
    'ms': 'Malay (Bahasa Melayu)',
    'ml': 'Malayalam (മലയാളം)',
    'mt': 'Maltese (Malti)',
    'mi': 'Maori (Te Reo Māori)',
    'mn': 'Mongolian (Монгол)',
    'my': 'Myanmar / Burmese (မြန်မာ)',
    'ne': 'Nepali (नेपाली)',
    'no': 'Norwegian (Norsk)',
    'nn': 'Norwegian Nynorsk',
    'oc': 'Occitan',
    'pl': 'Polish (Polski)',
    'pt': 'Portuguese (Português)',
    'ro': 'Romanian (Română)',
    'ru': 'Russian (Русский)',
    'sa': 'Sanskrit (संस्कृतम्)',
    'sr': 'Serbian (Српски)',
    'sn': 'Shona',
    'si': 'Sinhala (සිංහල)',
    'sk': 'Slovak (Slovenčina)',
    'sl': 'Slovenian (Slovenščina)',
    'so': 'Somali (Soomaali)',
    'es': 'Spanish (Español)',
    'su': 'Sundanese (Basa Sunda)',
    'sw': 'Swahili (Kiswahili)',
    'sv': 'Swedish (Svenska)',
    'tl': 'Tagalog / Filipino',
    'tg': 'Tajik (Тоҷикӣ)',
    'ta': 'Tamil (தமிழ்)',
    'tt': 'Tatar (Татарча)',
    'te': 'Telugu (తెలుగు)',
    'th': 'Thai (ไทย)',
    'bo': 'Tibetan (བོད་ཡིག)',
    'tr': 'Turkish (Türkçe)',
    'tk': 'Turkmen (Türkmençe)',
    'uk': 'Ukrainian (Українська)',
    'uz': 'Uzbek (Oʻzbek)',
    'vi': 'Vietnamese (Tiếng Việt)',
    'cy': 'Welsh (Cymraeg)',
    'yi': 'Yiddish (ייִדיש)',
    'yo': 'Yoruba (Yorùbá)',
  };

  static const Set<String> popularLanguageCodes = {
    'auto',
    'ur',
    'ur-roman',
    'en',
    'hi',
    'hi-roman',
    'pa-pk',
    'pa',
    'pa-roman',
    'skr',
    'skr-roman',
    'ps',
    'ps-roman',
    'sd',
    'sd-roman',
    'bn',
    'bn-roman',
    'mr',
    'mr-roman',
    'ar',
    'tr',
  };

  static const Set<String> regionalLanguageCodes = {
    'ur',
    'ur-roman',
    'hi',
    'hi-roman',
    'pa-pk',
    'pa',
    'pa-roman',
    'skr',
    'skr-roman',
    'ps',
    'ps-roman',
    'sd',
    'sd-roman',
    'bal',
    'bal-roman',
    'hnd',
    'hnd-roman',
    'bn',
    'bn-roman',
    'mr',
    'mr-roman',
    'gu',
    'gu-roman',
    'ta',
    'ta-roman',
    'te',
    'te-roman',
    'ml',
    'kn',
    'ne',
    'si',
    'as',
    'sa',
    'fa',
    'fa-roman',
    'ar',
    'ar-roman',
  };

  static const Set<String> _rtlLanguageCodes = {
    'ur',
    'ar',
    'ps',
    'sd',
    'fa',
    'he',
    'yi',
    'pa-pk',
    'skr',
    'bal',
    'hnd',
  };

  static const Set<String> _devanagariLanguageCodes = {
    'hi',
    'mr',
    'ne',
    'sa',
  };

  static bool isRtlLanguage(String langCode) =>
      _rtlLanguageCodes.contains(langCode);

  static bool isDevanagariLanguage(String langCode) =>
      _devanagariLanguageCodes.contains(langCode);

  static bool isGurmukhiLanguage(String langCode) => langCode == 'pa';

  static bool isRomanMode(String langCode) => langCode.endsWith('-roman');

  /// Maps ANY UI language code (including Regional AI Bridges & Roman modes)
  /// to the exact ISO code accepted by whisper.cpp!
  static String resolveWhisperLangCode(String langCode) {
    final clean = langCode.trim().toLowerCase();
    if (clean.isEmpty || clean == 'auto') return 'auto';
    // Route Pakistani regional languages & Roman Hindi/Hinglish ('hi-roman') through 'ur'
    // for rock-solid Hindustani timestamps (avoids Devanagari 3-byte token-limit drift in
    // whisper.cpp small/base, while native 'hi' still uses '-l hi' for Devanagari script).
    if (clean == 'pa-pk' ||
        clean == 'hi-roman' ||
        clean == 'skr' ||
        clean == 'skr-roman' ||
        clean == 'bal' ||
        clean == 'bal-roman' ||
        clean == 'hnd' ||
        clean == 'hnd-roman') {
      return 'ur';
    }
    if (clean.endsWith('-roman')) {
      final base = clean.substring(0, clean.length - 6);
      return base.isEmpty ? 'auto' : base;
    }
    return clean;
  }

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
    bool? includeEmojis,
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
    final tempJsonPath = '$tempOutPrefix.json';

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

      final cpuThreads = Platform.numberOfProcessors.clamp(2, 24);
      onProgress?.call(
        'Step 2/2: Transcribing ($modelSize, Auto GPU / $cpuThreads cores)... 0%',
        0.20,
      );

      final isRomanLang = isRomanMode(language);
      final whisperLangArg = resolveWhisperLangCode(language);

      final baseArgs = <String>[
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
        '-ojf',
        '-of',
        tempOutPrefix,
      ];

      final workDir = File(resolvedWhisper).existsSync()
          ? p.dirname(resolvedWhisper)
          : _exeDir;

      final progReg = RegExp(r'progress\s*=\s*(\d+)%');

      Future<({int code, String log})> runWhisperPass({
        required bool disableGpu,
        bool includeJsonFull = true,
      }) async {
        final rawArgs = includeJsonFull
            ? baseArgs
            : baseArgs.where((x) => x != '-ojf').toList();
        final args = disableGpu ? [...rawArgs, '-ng'] : rawArgs;
        final wProc = await Process.start(
          resolvedWhisper,
          args,
          workingDirectory: workDir,
        );
        _activeProcess = wProc;

        final passLog = StringBuffer();
        bool usingGpuBackend = false;

        void handleWhisperLine(String line) {
          passLog.writeln(line);
          final lower = line.toLowerCase();
          if (!disableGpu &&
              (lower.contains('vulkan') ||
                  lower.contains('cuda') ||
                  lower.contains('using gpu') ||
                  lower.contains('gpu device'))) {
            usingGpuBackend = true;
          }
          final pm = progReg.firstMatch(line);
          if (pm != null) {
            final rawPct = int.tryParse(pm.group(1)!) ?? 0;
            final mapped = (0.20 + (rawPct / 100.0) * 0.65).clamp(0.20, 0.85);
            final hwLabel = (!disableGpu && usingGpuBackend)
                ? 'GPU'
                : '$cpuThreads cores';
            onProgress?.call(
              'Transcribing ($modelSize, $hwLabel)... $rawPct%',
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
        final code = await wProc.exitCode;
        _activeProcess = null;
        return (code: code, log: passLog.toString().trim());
      }

      // Pass 1: Auto GPU (Vulkan/CUDA if bundled & supported, else native multi-core CPU)
      var wRes = await runWhisperPass(disableGpu: false, includeJsonFull: true);
      if (_cancelRequested) throw Exception('Cancelled by user.');

      // Pass 2: Safe CPU-Only Fallback (-ng) if an older/incompatible GPU driver fails
      if (wRes.code != 0 || !File(tempSrtPath).existsSync()) {
        onProgress?.call(
          'GPU unavailable — switching to fast $cpuThreads-core CPU mode...',
          0.22,
        );
        wRes = await runWhisperPass(disableGpu: true, includeJsonFull: true);
        if (_cancelRequested) throw Exception('Cancelled by user.');
      }

      // Pass 3: Compatibility fallback without `-ojf` for older whisper.cpp builds
      if (wRes.code != 0 || !File(tempSrtPath).existsSync()) {
        wRes = await runWhisperPass(disableGpu: true, includeJsonFull: false);
        if (_cancelRequested) throw Exception('Cancelled by user.');
      }

      if (wRes.code != 0) {
        final details = wRes.log;
        throw Exception(
            'whisper.cpp failed (code ${wRes.code}): ${details.isEmpty ? "Check whisper-cli.exe DLLs" : details}');
      }

      if (!File(tempSrtPath).existsSync()) {
        throw Exception('Whisper finished, but SRT file was not created.');
      }

      // Capture exact Whisper word-level millisecond timestamps if JSON was emitted
      if (File(tempJsonPath).existsSync()) {
        AudioCueAnalyzerService.lastWhisperWords =
            AudioCueAnalyzerService.parseWhisperJsonWords(tempJsonPath);
      } else {
        AudioCueAnalyzerService.lastWhisperWords = const [];
      }

      await File(tempSrtPath).copy(finalSrtPath);
      // Clean any broken UTF-8 bytes emitted by Whisper Small/Base on disk immediately
      final sanitizedCaps = await loadCaptionsFromSrt(finalSrtPath);
      if (sanitizedCaps.isNotEmpty) {
        await saveCaptionsToSrt(finalSrtPath, sanitizedCaps);
      }

      onProgress?.call('Aligning captions to speaker voice...', 0.88);
      await _snapCaptionsToSpeech(tempWavPath, finalSrtPath);

      String geminiNote = '';
      lastCaptionReport = '';
      final hasGemini = enableGeminiProofread && geminiApiKey.trim().isNotEmpty;
      final useEmojis = includeEmojis ?? enableAutoEmojis;
      bool geminiSucceeded = false;

      if (hasGemini) {
        final langLabel = supportedLanguages[language] ?? language;
        onProgress?.call(
            'Gemini 1-to-1 Sync-Lock ($langLabel${useEmojis ? " + Emojis" : ""}): refining without moving timestamps...',
            0.90);
        final textStatus = await _proofreadSrtWithGemini(
          finalSrtPath,
          languageCode: language,
          includeEmojis: useEmojis,
          onProgress: (msg, pVal) {
            onProgress?.call(msg, (0.90 + pVal * 0.09).clamp(0.90, 0.99));
          },
        );
        if (!textStatus.startsWith('Gemini Error')) {
          geminiSucceeded = true;
          lastCaptionReport = useEmojis ? '$textStatus + Emojis' : textStatus;
          geminiNote = ' ($lastCaptionReport)';
        } else {
          lastCaptionReport = textStatus;
          geminiNote = ' ($textStatus)';
          if (isRomanLang) {
            await _convertSrtToRomanLanguage(finalSrtPath, language);
          }
        }
      } else if (isRomanLang) {
        final langLabel = supportedLanguages[language] ?? language;
        onProgress?.call(
            'Converting captions offline -> $langLabel...',
            0.94);
        await _convertSrtToRomanLanguage(finalSrtPath, language);
        if (enableGeminiProofread) {
          lastCaptionReport = 'Gemini skipped: API Key empty (used Offline Romanizer)';
          geminiNote = ' ($lastCaptionReport)';
        } else {
          lastCaptionReport = language == 'ur-roman'
              ? 'Offline Roman Urdu Dictionary (4,700+ words)'
              : (language == 'hi-roman'
                  ? 'Offline Hinglish Engine (4,700+ words • Sync-Locked)'
                  : 'Offline Romanizer ($langLabel — turn on Gemini for best regional accuracy)');
        }
      }

      if (maxWordsPerCaption > 0) {
        await _rechunkSrtByWords(finalSrtPath, maxWordsPerCaption);
      }

      // If Auto Emojis is enabled:
      // - In offline/fallback mode, apply Offline Smart Emoji Engine with selected density
      // - When Gemini ran in 'every' mode, top up any split lines missing an emoji
      if (useEmojis && (!geminiSucceeded || autoEmojiDensity == 'every')) {
        final capsForEmojis = await loadCaptionsFromSrt(finalSrtPath);
        if (capsForEmojis.isNotEmpty) {
          final addedCount = applySmartEmojisToCaptions(
            capsForEmojis,
            density: autoEmojiDensity,
          );
          if (addedCount > 0) {
            await saveCaptionsToSrt(finalSrtPath, capsForEmojis);
            if (!geminiSucceeded) {
              lastCaptionReport = lastCaptionReport.isEmpty
                  ? 'Auto Emojis (+$addedCount)'
                  : '$lastCaptionReport + $addedCount Emojis';
              geminiNote = ' ($lastCaptionReport)';
            }
          }
        }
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

  static const List<String> _geminiModelCascade = [
    'gemini-2.5-flash',
    'gemini-2.5-flash-lite',
    'gemini-2.0-flash',
    'gemini-2.0-flash-lite',
  ];

  /// Agent/voice requests: fast Flash cascade with thinking disabled on 2.5 models for instant replies.
  static Future<String> agentGemini(Map<String, dynamic> payload) async {
    final key = geminiApiKey.trim();
    if (key.isEmpty) throw Exception('Gemini API key is empty.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    var problem = 'no model available';
    try {
      final models = <String>{
        if (_lastWorkingGeminiModel != null) _lastWorkingGeminiModel!,
        ..._geminiModelCascade,
        if (_cachedLiveGeminiModels != null && _cachedLiveModelsForKey == key)
          ..._cachedLiveGeminiModels!,
      };
      Future<String?> tryModels(Iterable<String> list) async {
        for (final model in list) {
          try {
            // Disable thinking budget on Gemini 2.5 Flash models so Urdu replies arrive in ~1-2s.
            final reqPayload = Map<String, dynamic>.from(payload);
            if (model.contains('2.5')) {
              final gc = Map<String, dynamic>.from(
                  (reqPayload['generationConfig'] as Map?) ?? const {});
              gc.putIfAbsent('thinkingConfig', () => {'thinkingBudget': 0});
              reqPayload['generationConfig'] = gc;
            }
            final res = await _postGeminiJson(
                client: client,
                model: model,
                apiKey: key,
                payload: reqPayload,
                timeout: const Duration(seconds: 30));
            if (res.statusCode == 200) {
              _lastWorkingGeminiModel = model;
              final decoded = jsonDecode(res.body) as Map<String, dynamic>;
              final candidates = decoded['candidates'] as List?;
              if (candidates == null || candidates.isEmpty) {
                problem = '$model: empty response';
                continue;
              }
              final content = candidates[0]['content'] as Map<String, dynamic>?;
              final parts = content?['parts'] as List? ?? const [];
              final text = parts.map((e) => e['text'] ?? '').join().trim();
              if (text.isNotEmpty) return text;
              problem = '$model: empty text';
              continue;
            }
            final m = RegExp(r'"message"\s*:\s*"([^"]*)"').firstMatch(res.body)?[1];
            problem = '$model: ${res.statusCode} ${m ?? ''}';
          } catch (e) {
            problem = '$model: $e';
          }
        }
        return null;
      }

      final fastRes = await tryModels(models.take(4));
      if (fastRes != null) return fastRes;

      // Only query live /models endpoint if the fast cascade failed.
      final live = await _resolveGeminiModels(client, key);
      final remaining = live.where((m) => !models.contains(m)).take(3);
      final fallbackRes = await tryModels(remaining);
      if (fallbackRes != null) return fallbackRes;

      throw Exception(problem);
    } finally {
      client.close(force: true);
    }
  }

  static List<String>? _cachedLiveGeminiModels;
  static String _cachedLiveModelsForKey = '';
  static String? _lastWorkingGeminiModel;

  /// Queries Google's /v1beta/models endpoint for the exact active Flash models supported by this API key
  static Future<List<String>> _resolveGeminiModels(
    HttpClient client,
    String apiKey,
  ) async {
    if (_cachedLiveGeminiModels != null &&
        _cachedLiveGeminiModels!.isNotEmpty &&
        _cachedLiveModelsForKey == apiKey) {
      return _cachedLiveGeminiModels!;
    }
    try {
      final uri = Uri.https(
        'generativelanguage.googleapis.com',
        '/v1beta/models',
        {'key': apiKey},
      );
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 10));
      req.persistentConnection = false;
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final body = await res.transform(const Utf8Decoder(allowMalformed: true)).join();
        final decoded = jsonDecode(body);
        final modelsList = decoded?['models'];
        if (modelsList is List) {
          final flashModels = <String>[];
          for (final m in modelsList) {
            if (m is! Map) continue;
            final nameRaw = (m['name'] ?? '').toString();
            final methods = m['supportedGenerationMethods'];
            if (methods is! List || !methods.contains('generateContent')) {
              continue;
            }
            final shortName = nameRaw.startsWith('models/')
                ? nameRaw.substring(7)
                : nameRaw;
            final lower = shortName.toLowerCase();
            if (lower.contains('flash') &&
                !lower.contains('tts') &&
                !lower.contains('image') &&
                !lower.contains('live') &&
                !lower.contains('audio-only') &&
                !lower.contains('thinking')) {
              flashModels.add(shortName);
            }
          }
          if (flashModels.isNotEmpty) {
            final ordered = <String>[];
            for (final pref in _geminiModelCascade) {
              if (flashModels.contains(pref)) ordered.add(pref);
            }
            for (final extra in flashModels) {
              if (!ordered.contains(extra)) ordered.add(extra);
            }
            _cachedLiveGeminiModels = ordered.take(6).toList();
            _cachedLiveModelsForKey = apiKey;
            return _cachedLiveGeminiModels!;
          }
        }
      }
    } catch (_) {}
    return _geminiModelCascade;
  }

  /// Extracts a clean, concise error summary from Gemini API error JSON
  static String _formatGeminiHttpError(int statusCode, String body) {
    String detail = 'HTTP $statusCode';
    try {
      final errJson = jsonDecode(body);
      final msg = errJson['error']?['message'];
      if (msg is String && msg.isNotEmpty) {
        final firstLine = msg.split('\n').first.trim();
        detail = 'HTTP $statusCode: $firstLine';
      }
    } catch (_) {}
    if (statusCode == 400 && detail.toLowerCase().contains('api key')) {
      return 'Invalid API Key ($detail)';
    }
    if (statusCode == 429) {
      return 'Quota / Rate Limit ($detail)';
    }
    return detail;
  }

  static const String _romanUrduStyleGuide =
      'PAKISTANI ROMAN URDU STYLE RULES (FOLLOW STRICTLY):\n'
      '- Use ONLY clean standard ASCII English letters (A-Z, a-z, 0-9, basic punctuation). NEVER use Urdu/Arabic script and NEVER use diacritics/accents (NO ā, ī, ū, ē, ō, ḍ, ṭ, ṛ, ṉ, ñ, ḥ, ṣ, ẓ).\n'
      '- Write natural, fluent everyday Pakistani Roman Urdu exactly like native Pakistani speakers write on YouTube & WhatsApp:\n'
      '  Examples: "main" (for میں as I/in, NEVER write "min"), "hai / hain", "nahi", "bohot", "kyunke", "lekin", "aur", "yeh", "woh", "kya", "kaise", "kyun", "kahan", "aap", "hum", "tum", "dosto", "yaar", "baat", "kaam", "waqt", "samajh", "dekho", "suno", "batao", "karna", "karta", "karte", "hota", "raha", "chahiye", "bilkul", "zaroor", "mushkil", "asaan", "masla", "tareeqa", "behtar", "behtareen", "zyada", "thora", "sab", "kuch", "abhi", "pehle", "baad", "saath", "shukriya", "Assalam o Alaikum", "InshaAllah", "MashaAllah", "Alhamdulillah".\n'
      '- Keep English loanwords and tech terms in proper standard English spelling: video, channel, subscribe, comment, like, share, mobile, computer, software, internet, timeline, marker, screen, keyboard, settings, export, update, problem, perfect, spelling, actually, basically, system, project.\n'
      '- Read the entire conversation context across all lines to fix any misheard speech-to-text words accurately.';

  /// Extracts final non-thought text from Gemini response (safe for Gemini 2.5 thinking models)
  static String? _extractGeminiText(dynamic decoded) {
    final parts = decoded?['candidates']?[0]?['content']?['parts'];
    if (parts is! List) return null;
    final buf = StringBuffer();
    for (final part in parts) {
      if (part is Map && part['thought'] != true && part['text'] is String) {
        buf.write(part['text'] as String);
      }
    }
    final out = buf.toString().trim();
    return out.isNotEmpty ? out : null;
  }

  static bool _isTimeoutError(Object e) {
    if (e is TimeoutException) return true;
    final lower = e.toString().toLowerCase();
    return lower.contains('timed out') || lower.contains('timeoutexception');
  }

  /// True ONLY when DNS/Socket/SSL is genuinely unreachable (NOT when one Gemini model is slow)
  static bool _isOfflineNetworkError(Object e) {
    if (e is SocketException || e is HandshakeException) return true;
    final lower = e.toString().toLowerCase();
    return lower.contains('socketexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('no such host') ||
        lower.contains('errno = 11001') ||
        lower.contains('network is unreachable');
  }

  static bool _isNetworkError(Object e) {
    if (e is SocketException ||
        e is TimeoutException ||
        e is HandshakeException ||
        e is HttpException) {
      return true;
    }
    final lower = e.toString().toLowerCase();
    return lower.contains('socketexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('no such host') ||
        lower.contains('errno = 11001') ||
        lower.contains('connection closed') ||
        lower.contains('connection reset') ||
        lower.contains('timed out') ||
        lower.contains('timeoutexception') ||
        lower.contains('network is unreachable');
  }

  /// Converts cryptic OS/DNS/Socket errors (like errno = 11001) into clear actionable guidance
  static String _formatGeminiNetworkError(Object e) {
    final raw = e.toString();
    final lower = raw.toLowerCase();
    if (lower.contains('failed host lookup') ||
        lower.contains('no such host') ||
        lower.contains('errno = 11001')) {
      return 'No Internet / DNS Blocked — Cannot reach Google Gemini server. Check Wi-Fi, turn off VPN/Proxy, or set DNS to 8.8.8.8, then click "Fix AI" (no need to re-run Whisper).';
    }
    if (e is TimeoutException || lower.contains('timed out')) {
      return 'Slow Internet Timeout — Gemini did not respond after auto-retries. Reconnect or click "Fix AI" once internet stabilizes.';
    }
    if (e is HandshakeException || lower.contains('handshake')) {
      return 'Network / SSL Blocked — Check Windows clock, VPN/Proxy, or Firewall, then click "Fix AI".';
    }
    if (e is SocketException || lower.contains('socketexception')) {
      return 'Internet Disconnected — Reconnect Wi-Fi/Internet and click "Fix AI" (no need to re-run Whisper).';
    }
    return raw;
  }

  /// Fast DNS/Connectivity pre-check with auto-retry (0ms overhead when online;
  /// avoids wasting 30s looping across 4 models when the PC is genuinely offline!)
  static Future<String?> _ensureGeminiOnline({
    int maxAttempts = 3,
    void Function(String msg)? onRetryMsg,
  }) async {
    Object? lastErr;
    for (int attempt = 1; attempt <= maxAttempts; attempt++) {
      if (_cancelRequested) return 'Cancelled';
      try {
        final addrs = await InternetAddress.lookup(
          'generativelanguage.googleapis.com',
        ).timeout(const Duration(seconds: 4));
        if (addrs.isNotEmpty) return null;
      } catch (e) {
        lastErr = e;
        if (attempt < maxAttempts) {
          final delayMs = attempt == 1 ? 1200 : 2500;
          onRetryMsg?.call(
            'Internet weak / DNS slow — retrying connection (${attempt + 1}/$maxAttempts)...',
          );
          await Future.delayed(Duration(milliseconds: delayMs));
        }
      }
    }
    return _formatGeminiNetworkError(
      lastErr ?? const SocketException('Failed host lookup: generativelanguage.googleapis.com'),
    );
  }

  /// Sends UTF-8 encoded JSON safely to Gemini REST API with automatic exponential-backoff
  /// retry on slow/flaky internet (SocketException, TimeoutException, Handshake, 429/5xx).
  static Future<({int statusCode, String body})> _postGeminiJson({
    required HttpClient client,
    required String model,
    required String apiKey,
    required Map<String, dynamic> payload,
    required Duration timeout,
    int maxAttempts = 2,
    void Function(int nextAttempt, int totalAttempts, String reason)? onRetry,
  }) async {
    final uri = Uri.https(
      'generativelanguage.googleapis.com',
      '/v1beta/models/$model:generateContent',
      {'key': apiKey},
    );

    // Disable hidden Gemini 2.5 "thinking" latency (saves 20-40s per batch so subtitle
    // proofreading/translation/emojis finish in 1-3s instead of hitting HTTP timeouts!)
    final effectivePayload = Map<String, dynamic>.from(payload);
    final rawGenCfg = payload['generationConfig'];
    bool injectedThinkingZero = false;
    if (model.toLowerCase().contains('2.5') &&
        !model.toLowerCase().contains('pro') &&
        rawGenCfg is Map) {
      final genCfg = Map<String, dynamic>.from(rawGenCfg);
      if (!genCfg.containsKey('thinkingConfig')) {
        genCfg['thinkingConfig'] = {'thinkingBudget': 0};
        effectivePayload['generationConfig'] = genCfg;
        injectedThinkingZero = true;
      }
    }

    List<int> payloadBytes = utf8.encode(jsonEncode(effectivePayload));
    const retryDelaysMs = [1000, 2200, 3500];

    for (int attempt = 1; attempt <= maxAttempts; attempt++) {
      if (_cancelRequested) throw Exception('Cancelled by user.');
      try {
        final req = await client.postUrl(uri).timeout(const Duration(seconds: 15));
        // Prevent Windows Dart HttpClient from hanging on stale keep-alive sockets
        req.persistentConnection = false;
        req.headers.contentType =
            ContentType('application', 'json', charset: 'utf-8');
        req.headers.contentLength = payloadBytes.length;
        req.add(payloadBytes);
        final res = await req.close().timeout(timeout);
        final body = await res
            .transform(const Utf8Decoder(allowMalformed: true))
            .join()
            .timeout(timeout);

        // Safety net: if a future model rejects thinkingConfig with HTTP 400, strip it & retry immediately
        if (res.statusCode == 400 &&
            injectedThinkingZero &&
            body.toLowerCase().contains('thinking')) {
          injectedThinkingZero = false;
          payloadBytes = utf8.encode(jsonEncode(payload));
          continue;
        }

        final isTransientHttp = res.statusCode == 429 ||
            res.statusCode == 500 ||
            res.statusCode == 502 ||
            res.statusCode == 503 ||
            res.statusCode == 504;
        if (isTransientHttp && attempt < maxAttempts && !_cancelRequested) {
          final delayMs =
              retryDelaysMs[(attempt - 1).clamp(0, retryDelaysMs.length - 1)];
          onRetry?.call(
            attempt + 1,
            maxAttempts,
            res.statusCode == 429 ? 'rate limit' : 'server busy (${res.statusCode})',
          );
          await Future.delayed(Duration(milliseconds: delayMs));
          continue;
        }
        return (statusCode: res.statusCode, body: body);
      } catch (e) {
        if (_cancelRequested) rethrow;
        if (_isNetworkError(e) && attempt < maxAttempts) {
          final delayMs =
              retryDelaysMs[(attempt - 1).clamp(0, retryDelaysMs.length - 1)];
          onRetry?.call(
            attempt + 1,
            maxAttempts,
            _isTimeoutError(e) ? 'slow model response' : 'reconnecting',
          );
          await Future.delayed(Duration(milliseconds: delayMs));
          continue;
        }
        rethrow;
      }
    }
    throw const SocketException('Failed to connect to Gemini after retries.');
  }

  /// 1-Click Gemini API Key Tester for Settings UI (checks internet first + auto-retries + clear error report)
  static Future<({bool ok, String message})> testGeminiApiKey() async {
    final key = geminiApiKey.trim();
    if (key.isEmpty) {
      return (ok: false, message: 'API Key empty hai. Pehle AIza... key paste karein.');
    }
    _cancelRequested = false;
    final offlineErr = await _ensureGeminiOnline(maxAttempts: 2);
    if (offlineErr != null) {
      return (ok: false, message: offlineErr);
    }

    _cachedLiveGeminiModels = null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    final errors = <String>[];
    try {
      final models = await _resolveGeminiModels(client, key);
      for (final model in models) {
        try {
          final resp = await _postGeminiJson(
            client: client,
            model: model,
            apiKey: key,
            payload: {
              'contents': [
                {
                  'parts': [
                    {'text': 'Convert to Pakistani Roman Urdu: میں آج ویڈیو بنا رہا ہوں'}
                  ]
                }
              ],
              'generationConfig': {
                'temperature': 0.0,
                'maxOutputTokens': 64,
              },
            },
            timeout: const Duration(seconds: 20),
            maxAttempts: 2,
          );
          if (resp.statusCode == 200) {
            _lastWorkingGeminiModel = model;
            final decoded = jsonDecode(resp.body);
            final reply = _extractGeminiText(decoded) ?? 'Connected';
            return (
              ok: true,
              message: 'Gemini Working ($model)!\nReply: ${reply.replaceAll('\n', ' ').trim()}\nAvailable Flash models: ${models.join(', ')}',
            );
          }
          final detail = _formatGeminiHttpError(resp.statusCode, resp.body);
          errors.add('$model -> $detail');
          if (resp.statusCode == 400 &&
              detail.toLowerCase().contains('api key')) {
            break;
          }
        } catch (e) {
          if (_isOfflineNetworkError(e)) {
            return (ok: false, message: _formatGeminiNetworkError(e));
          }
          errors.add('$model -> ${_isTimeoutError(e) ? "Timed out" : "$e"}');
        }
      }
      return (
        ok: false,
        message: 'Gemini Failed:\n${errors.join('\n')}',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// 1-Click Fast Sync-Locked Fix for existing C1 captions using Gemini WITHOUT re-running Whisper.
  /// Uses Strict 1-to-1 Text Line-Lock so Whisper timestamps NEVER shift and completes in ~4-10 seconds!
  static Future<({List<CaptionItem> captions, String report, bool success})>
      fixExistingCaptionsWithGemini(
    List<CaptionItem> existingCaptions, {
    required String languageCode,
    String? videoPath,
    bool? includeEmojis,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    lastCaptionReport = '';

    if (existingCaptions.isEmpty) {
      return (
        captions: existingCaptions,
        report: 'No captions on C1 Track to fix.',
        success: false,
      );
    }

    final key = geminiApiKey.trim();
    if (key.isEmpty) {
      lastCaptionReport = 'Gemini Error: Empty API Key';
      return (
        captions: existingCaptions,
        report: 'Gemini Error: API Key empty hai. Pehle AIza... key paste karein.',
        success: false,
      );
    }

    final langLabel = supportedLanguages[languageCode] ?? languageCode;
    final tempDir = await Directory.systemTemp.createTemp('ff_fix_c1_');
    final tempSrtPath = p.join(tempDir.path, 'existing_c1.srt');

    try {
      await saveCaptionsToSrt(tempSrtPath, existingCaptions);

      onProgress?.call(
        'Gemini 1-to-1 Sync-Lock ($langLabel): fixing ${existingCaptions.length} C1 lines...',
        0.10,
      );

      final textStatus = await _proofreadSrtWithGemini(
        tempSrtPath,
        languageCode: languageCode,
        includeEmojis: includeEmojis ?? enableAutoEmojis,
        onProgress: (msg, pVal) {
          onProgress?.call(msg, (0.10 + pVal * 0.88).clamp(0.10, 0.98));
        },
      );

      if (_cancelRequested) {
        return (
          captions: existingCaptions,
          report: 'Cancelled by user.',
          success: false,
        );
      }

      if (!textStatus.startsWith('Gemini Error')) {
        final reloaded = await loadCaptionsFromSrt(tempSrtPath);
        final updated = <CaptionItem>[];
        final stamp = DateTime.now().microsecondsSinceEpoch;
        for (int i = 0; i < existingCaptions.length; i++) {
          final orig = existingCaptions[i];
          final newText = (i < reloaded.length && reloaded[i].text.trim().isNotEmpty)
              ? reloaded[i].text.trim()
              : orig.text;
          updated.add(CaptionItem(
            id: 'cap_gfix_${stamp}_$i',
            startSec: orig.startSec,
            endSec: orig.endSec,
            text: newText,
          ));
        }
        lastCaptionReport = textStatus;
        onProgress?.call('Done! $textStatus', 1.0);
        return (captions: updated, report: textStatus, success: true);
      }

      lastCaptionReport = textStatus;
      return (captions: existingCaptions, report: textStatus, success: false);
    } catch (e) {
      final err = 'Gemini Error: $e';
      lastCaptionReport = err;
      return (captions: existingCaptions, report: err, success: false);
    } finally {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }


  /// Maps UI language code to Google Translate target code (for free zero-key fallback)
  static String _resolveGoogleTranslateTargetCode(String langCode) {
    final clean = langCode.trim().toLowerCase();
    if (clean.isEmpty || clean == 'auto') return 'en';
    String base = clean.endsWith('-roman')
        ? clean.substring(0, clean.length - 6)
        : clean;
    switch (base) {
      case 'pa-pk':
        return 'pa-Arab';
      case 'skr':
      case 'bal':
      case 'hnd':
        return 'ur';
      case 'zh':
        return 'zh-CN';
      case 'yue':
        return 'zh-TW';
      case 'he':
        return 'iw';
      case 'jw':
        return 'jv';
      case 'nn':
        return 'no';
      default:
        return base;
    }
  }

  /// Free Zero-Key Google Translate batch fallback (preserves 1-to-1 line alignment)
  static Future<List<String>?> _translateBatchWithGoogleFree(
    List<String> lines, {
    required String targetLanguageCode,
    HttpClient? sharedClient,
  }) async {
    final tl = _resolveGoogleTranslateTargetCode(targetLanguageCode);
    final isRoman = isRomanMode(targetLanguageCode);
    final ownsClient = sharedClient == null;
    final client =
        sharedClient ?? (HttpClient()..connectionTimeout = const Duration(seconds: 10));

    try {
      // Translate in clean newline-joined chunks; fallback to per-line if line count drifts
      final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
        'client': 'gtx',
        'sl': 'auto',
        'tl': tl,
        'dt': 't',
        'q': lines.join('\n'),
      });
      HttpClientResponse? res;
      for (int attempt = 1; attempt <= 2; attempt++) {
        if (_cancelRequested) return null;
        try {
          final req = await client.getUrl(uri).timeout(const Duration(seconds: 10));
          req.headers.set('User-Agent', 'Mozilla/5.0');
          res = await req.close().timeout(const Duration(seconds: 12));
          if (res.statusCode == 200 || attempt == 2) break;
        } catch (_) {
          if (attempt == 2) rethrow;
          await Future.delayed(const Duration(milliseconds: 1200));
        }
      }
      if (res == null || res.statusCode != 200) return null;

      final body = await res
          .transform(const Utf8Decoder(allowMalformed: true))
          .join()
          .timeout(const Duration(seconds: 10));
      final decoded = jsonDecode(body);
      if (decoded is! List || decoded.isEmpty || decoded[0] is! List) {
        return null;
      }

      final buf = StringBuffer();
      for (final seg in decoded[0] as List) {
        if (seg is List && seg.isNotEmpty && seg[0] is String) {
          buf.write(seg[0] as String);
        }
      }
      final split = buf.toString().replaceAll('\r\n', '\n').split('\n');
      if (split.length == lines.length) {
        return [
          for (int i = 0; i < split.length; i++)
            isRoman
                ? _finalizeRomanLineForLanguage(
                    split[i].trim(), targetLanguageCode)
                : split[i].trim()
        ];
      }

      // Per-line fallback if Google merged newlines
      final out = <String>[];
      for (final line in lines) {
        if (_cancelRequested) return null;
        try {
          final u2 = Uri.https('translate.googleapis.com', '/translate_a/single', {
            'client': 'gtx',
            'sl': 'auto',
            'tl': tl,
            'dt': 't',
            'q': line,
          });
          final rq2 = await client.getUrl(u2).timeout(const Duration(seconds: 8));
          rq2.headers.set('User-Agent', 'Mozilla/5.0');
          final rs2 = await rq2.close().timeout(const Duration(seconds: 8));
          if (rs2.statusCode == 200) {
            final b2 = await rs2
                .transform(const Utf8Decoder(allowMalformed: true))
                .join()
                .timeout(const Duration(seconds: 8));
            final d2 = jsonDecode(b2);
            final sb2 = StringBuffer();
            if (d2 is List && d2.isNotEmpty && d2[0] is List) {
              for (final seg in d2[0] as List) {
                if (seg is List && seg.isNotEmpty && seg[0] is String) {
                  sb2.write(seg[0] as String);
                }
              }
            }
            final t = sb2.toString().replaceAll('\n', ' ').trim();
            out.add(t.isEmpty
                ? line
                : (isRoman
                    ? _finalizeRomanLineForLanguage(t, targetLanguageCode)
                    : t));
          } else {
            out.add(line);
          }
        } catch (_) {
          out.add(line);
        }
      }
      return out.length == lines.length ? out : null;
    } catch (_) {
      return null;
    } finally {
      if (ownsClient) client.close(force: true);
    }
  }

  /// 1-Click Multi-Track Caption Translator (e.g., C1 Urdu -> C2 English -> C3 Pashto / Saraiki / Roman):
  /// - Preserves 100% EXACT timestamps (1-to-1 sync-locked!)
  /// - Uses Gemini AI when API Key is set (best idiomatic & regional quality: Pashto, Saraiki, Roman, English, etc.)
  /// - Automatically falls back to Free Zero-Key Google Translate so it works for EVERY user even without an API key!
  static Future<({List<CaptionItem> captions, String report, bool success})>
      translateCaptionsToLanguage(
    List<CaptionItem> sourceCaptions, {
    required String targetLanguageCode,
    String? sourceLanguageCode,
    bool? includeEmojis,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    lastCaptionReport = '';

    if (sourceCaptions.isEmpty) {
      return (
        captions: const <CaptionItem>[],
        report: 'No source captions to translate.',
        success: false,
      );
    }

    final targetLabel = supportedLanguages[targetLanguageCode] ?? targetLanguageCode;
    final srcLabel = sourceLanguageCode != null
        ? (supportedLanguages[sourceLanguageCode] ?? sourceLanguageCode)
        : 'the source language';
    final isRoman = isRomanMode(targetLanguageCode);
    final key = geminiApiKey.trim();
    final hasGemini = key.isNotEmpty;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    _activeHttpClient = client;

    final outCaptions = <CaptionItem>[];
    final stamp = DateTime.now().microsecondsSinceEpoch;
    const batchSize = 15;
    final totalBatches = (sourceCaptions.length / batchSize).ceil();
    final skippedModels = <String>{};
    int geminiLines = 0;
    int freeLines = 0;
    String usedModel = _lastWorkingGeminiModel ?? 'gemini';
    String lastErr = '';

    try {
      if (hasGemini) {
        final netErr = await _ensureGeminiOnline(
          maxAttempts: 3,
          onRetryMsg: (m) => onProgress?.call(m, 0.04),
        );
        if (netErr != null && netErr == 'Cancelled') {
          return (
            captions: const <CaptionItem>[],
            report: 'Cancelled by user.',
            success: false,
          );
        }
        if (netErr != null) {
          lastErr = netErr;
        }
      }

      final discoveredModels = (hasGemini && lastErr.isEmpty)
          ? await _resolveGeminiModels(client, key)
          : <String>[];

      for (int i = 0; i < sourceCaptions.length; i += batchSize) {
        if (_cancelRequested) {
          return (
            captions: const <CaptionItem>[],
            report: 'Cancelled by user.',
            success: false,
          );
        }

        final batchNum = (i ~/ batchSize) + 1;
        if (i > 0) {
          await Future.delayed(const Duration(milliseconds: 220));
        }

        final end = (i + batchSize).clamp(0, sourceCaptions.length);
        final batch = sourceCaptions.sublist(i, end);
        final rawLines =
            batch.map((c) => c.text.replaceAll('\n', ' ').trim()).toList();

        onProgress?.call(
          'Translating -> $targetLabel (batch $batchNum/$totalBatches)...',
          (i / sourceCaptions.length).clamp(0.05, 0.94),
        );

        List<String>? translated;

        // Tier 1: Gemini AI 1-to-1 Sync-Lock Translation (supports ALL 117 languages incl. Saraiki, Pashto, Roman)
        if (hasGemini) {
          final numbered = [
            for (int k = 0; k < rawLines.length; k++) '${k + 1}: ${rawLines[k]}'
          ].join('\n');

          final romanRule = isRoman
              ? '- Output MUST be in clean natural everyday Romanized ASCII letters (A-Z, a-z, 0-9, basic punctuation) for $targetLabel — NO native script and NO accented diacritics.\n'
              : (targetLanguageCode == 'pa-pk'
                  ? '- Output MUST be in authentic Pakistani SHAHMUKHI Punjabi script (Perso-Arabic letters like تسی کیویں او، ساڈا، ودھیا، گل) — NEVER output Indian Gurmukhi (ਪੰਜਾਬੀ).\n'
                  : (targetLanguageCode == 'pa'
                      ? '- Output MUST be in authentic Indian GURMUKHI Punjabi script (ਪੰਜਾਬੀ letters like ਤੁਸੀਂ ਕਿਵੇਂ ਹੋ, ਸਾਡਾ, ਵਧੀਆ, ਗੱਲ) — NEVER output Urdu/Shahmukhi script.\n'
                      : '- Output MUST be in authentic, natural native script for $targetLabel.\n'));

          final wantEmojis = includeEmojis ?? enableAutoEmojis;
          final emojiTrRule = wantEmojis
              ? _buildEmojiDensityRuleLine(autoEmojiDensity)
              : '';

          final prompt =
              'You are an expert professional subtitle translator.\n'
              'Translate ALL ${rawLines.length} subtitle lines from $srcLabel into natural, fluent, concise $targetLabel suitable for video captions.\n'
              '$romanRule'
              '$emojiTrRule'
              '- Keep each translated subtitle concise so it fits nicely on screen.\n'
              '- STRICT 1-TO-1 SYNC-LOCK: There are EXACTLY ${rawLines.length} lines. NEVER merge or split lines. Line #k MUST translate ONLY input line #k.\n'
              '- Return a JSON array of EXACTLY ${rawLines.length} objects: [{"id": 1, "text": "..."}, ..., {"id": ${rawLines.length}, "text": "..."}].\n\n'
              'INPUT LINES:\n$numbered';

          final orderedModels = <String>[
            if (_lastWorkingGeminiModel != null &&
                !skippedModels.contains(_lastWorkingGeminiModel))
              _lastWorkingGeminiModel!,
            for (final m in discoveredModels)
              if (m != _lastWorkingGeminiModel && !skippedModels.contains(m)) m,
          ];
          final tryList =
              orderedModels.isNotEmpty ? orderedModels : discoveredModels;

          for (final model in tryList) {
            if (_cancelRequested) break;
            try {
              final resp = await _postGeminiJson(
                client: client,
                model: model,
                apiKey: key,
                payload: {
                  'contents': [
                    {
                      'parts': [
                        {'text': prompt}
                      ]
                    }
                  ],
                  'generationConfig': {
                    'temperature': 0.1,
                    'maxOutputTokens': 4096,
                    'responseMimeType': 'application/json',
                  },
                },
                timeout: const Duration(seconds: 45),
                maxAttempts: 2,
                onRetry: (nextTry, total, reason) {
                  onProgress?.call(
                    'Network $reason — retrying $targetLabel ($nextTry/$total)...',
                    (i / sourceCaptions.length).clamp(0.05, 0.94),
                  );
                },
              );

              if (resp.statusCode != 200) {
                lastErr = _formatGeminiHttpError(resp.statusCode, resp.body);
                if (resp.statusCode == 404 ||
                    resp.statusCode == 403 ||
                    resp.statusCode == 429) {
                  skippedModels.add(model);
                }
                if (resp.statusCode == 400 &&
                    lastErr.toLowerCase().contains('api key')) {
                  break;
                }
                continue;
              }

              final decoded = jsonDecode(resp.body);
              final text = _extractGeminiText(decoded);
              if (text == null || text.isEmpty) continue;

              final map = _parseGeminiIndexedLines(text, rawLines.length);
              if (map.length == rawLines.length) {
                _lastWorkingGeminiModel = model;
                usedModel = model;
                translated = [
                  for (int k = 0; k < rawLines.length; k++)
                    isRoman
                        ? _finalizeRomanLineForLanguage(
                            map[k + 1]!.trim(), targetLanguageCode)
                        : map[k + 1]!.trim()
                ];
                geminiLines += batch.length;
                break;
              }
            } catch (e) {
              if (_isOfflineNetworkError(e)) {
                lastErr = _formatGeminiNetworkError(e);
                break;
              }
              lastErr = _isTimeoutError(e)
                  ? '$model (Timed out — trying faster fallback)'
                  : '$e';
              continue;
            }
          }
        }

        // Tier 2: Free Zero-Key Google Translate fallback (works even with empty API key or quota limit!)
        if (translated == null && !_cancelRequested) {
          final freeRes = await _translateBatchWithGoogleFree(
            rawLines,
            targetLanguageCode: targetLanguageCode,
            sharedClient: client,
          );
          if (freeRes != null && freeRes.length == batch.length) {
            translated = freeRes;
            if (includeEmojis ?? enableAutoEmojis) {
              final tempCaps = [
                for (int idx = 0; idx < freeRes.length; idx++)
                  CaptionItem(
                    id: 'tr_em_$idx',
                    startSec: idx.toDouble(),
                    endSec: idx + 1.0,
                    text: freeRes[idx],
                  )
              ];
              applySmartEmojisToCaptions(tempCaps, density: autoEmojiDensity);
              translated = [for (final tc in tempCaps) tc.text];
            }
            freeLines += batch.length;
          }
        }

        for (int k = 0; k < batch.length; k++) {
          final orig = batch[k];
          final txt = (translated != null &&
                  k < translated.length &&
                  translated[k].trim().isNotEmpty)
              ? translated[k].trim()
              : orig.text;
          outCaptions.add(CaptionItem(
            id: 'cap_tr_${stamp}_${i + k}',
            startSec: orig.startSec,
            endSec: orig.endSec,
            text: txt,
          ));
        }
      }

      final totalDone = geminiLines + freeLines;
      if (totalDone == 0) {
        final err = 'Translation failed: ${lastErr.isNotEmpty ? lastErr : "Check internet connection"}';
        lastCaptionReport = err;
        return (captions: const <CaptionItem>[], report: err, success: false);
      }

      final engineTag = geminiLines > 0 && freeLines == 0
          ? 'Gemini AI ($usedModel)'
          : (geminiLines > 0
              ? 'Gemini ($geminiLines) + Free Translate ($freeLines)'
              : 'Free Auto-Translate');
      final rep = 'Translated ${outCaptions.length} lines -> $targetLabel ($engineTag)';
      lastCaptionReport = rep;
      onProgress?.call(rep, 1.0);
      return (captions: outCaptions, report: rep, success: true);
    } catch (e) {
      final err = 'Translate Error: $e';
      lastCaptionReport = err;
      return (captions: const <CaptionItem>[], report: err, success: false);
    } finally {
      if (_activeHttpClient == client) _activeHttpClient = null;
      client.close(force: true);
    }
  }

  /// Parses Gemini reply cleanly whether returned as JSON array, JSON object, `id|||text`, or `1. text`
  static Map<int, String> _parseGeminiIndexedLines(String rawText, int maxCount) {
    final parsed = <int, String>{};
    String cleaned = rawText.trim();

    // Strip markdown code fences if present
    final fenceMatch =
        RegExp(r'^```(?:json|text)?\s*([\s\S]*?)\s*```$').firstMatch(cleaned);
    if (fenceMatch != null) {
      cleaned = fenceMatch.group(1)!.trim();
    }

    // 1. Try JSON parsing first (strict responseMimeType: application/json)
    try {
      final decoded = jsonDecode(cleaned);
      List<dynamic>? list;
      if (decoded is List) {
        list = decoded;
      } else if (decoded is Map) {
        for (final v in decoded.values) {
          if (v is List) {
            list = v;
            break;
          }
        }
        // Also support {"1": "line one", "2": "line two"}
        if (list == null) {
          for (final entry in decoded.entries) {
            final numKey = int.tryParse(entry.key.toString().trim());
            final valStr = entry.value?.toString().trim() ?? '';
            if (numKey != null &&
                numKey >= 1 &&
                numKey <= maxCount &&
                valStr.isNotEmpty) {
              parsed[numKey] = valStr;
            }
          }
        }
      }

      if (list != null) {
        for (int i = 0; i < list.length; i++) {
          final item = list[i];
          if (item is Map) {
            final idRaw = item['id'] ?? item['index'] ?? item['line'] ?? (i + 1);
            final id = int.tryParse(idRaw.toString().trim()) ?? (i + 1);
            final txt = (item['text'] ?? item['caption'] ?? item['line_text'] ?? '')
                .toString()
                .trim();
            if (id >= 1 && id <= maxCount && txt.isNotEmpty) {
              parsed[id] = txt;
            }
          } else if (item is String && item.trim().isNotEmpty && (i + 1) <= maxCount) {
            parsed[i + 1] = item.trim();
          }
        }
      }
      if (parsed.isNotEmpty) return parsed;
    } catch (_) {}

    // 2. Fallback: parse `number|||text`, `number | text`, or `number. text`
    final lineRx = RegExp(r'^\s*\*{0,2}(\d+)\*{0,2}\s*(?:\|\|\||\||\.|:|\))\s*(.+)$');
    for (final raw in cleaned.split('\n')) {
      final t = raw.trim();
      if (t.isEmpty) continue;
      final m = lineRx.firstMatch(t);
      if (m != null) {
        final id = int.tryParse(m.group(1)!);
        final txt = m.group(2)!.trim();
        if (id != null && id >= 1 && id <= maxCount && txt.isNotEmpty) {
          parsed[id] = txt;
        }
      }
    }
    return parsed;
  }

  /// Validates that Gemini returned an EXACT 1-to-1 line match without merging/shifting slots.
  static bool _isStrictSyncMatch(
    Map<int, String> map,
    List<CaptionItem> batch,
  ) {
    if (map.length != batch.length) return false;
    int suspiciousDrifts = 0;
    int origTotalWords = 0;
    int newTotalWords = 0;

    for (int i = 0; i < batch.length; i++) {
      final fixed = map[i + 1]?.trim() ?? '';
      if (fixed.isEmpty) return false;

      final origWords = batch[i]
          .text
          .replaceAll('\n', ' ')
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .length;
      final newWords = fixed
          .replaceAll('\n', ' ')
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .length;

      origTotalWords += origWords;
      newTotalWords += newWords;

      // Flag severe per-slot word-count jump (classic sign of merged/shifted subtitles)
      if (origWords >= 3 && (newWords > origWords * 3 + 2)) {
        suspiciousDrifts++;
      }
    }

    if (origTotalWords >= 8) {
      final ratio = newTotalWords / origTotalWords;
      if (ratio < 0.35 || ratio > 2.6) return false;
    }

    if (batch.length >= 4 && suspiciousDrifts > (batch.length * 0.35).ceil()) {
      return false;
    }
    return true;
  }

  /// Splits captions into small Sync-Lock windows (max 12 lines OR max 35 seconds per audio slice)
  /// so Gemini Flash / Flash-Lite NEVER merges lines or shifts timestamps!
  static List<List<CaptionItem>> _buildSyncLockChunks(
    List<CaptionItem> captions, {
    int maxLinesPerChunk = 12,
    double maxSecondsPerChunk = 35.0,
  }) {
    final chunks = <List<CaptionItem>>[];
    if (captions.isEmpty) return chunks;

    var current = <CaptionItem>[];
    for (final cap in captions) {
      if (current.isEmpty) {
        current.add(cap);
        continue;
      }
      final spanSec = cap.endSec - current.first.startSec;
      if (current.length >= maxLinesPerChunk || spanSec > maxSecondsPerChunk) {
        chunks.add(current);
        current = <CaptionItem>[cap];
      } else {
        current.add(cap);
      }
    }
    if (current.isNotEmpty) {
      chunks.add(current);
    }
    return chunks;
  }

  /// Strict Sync-Lock Chunked Audio Transcription with Gemini Flash:
  /// - Slices audio into short 30-35s / <=12-slot windows (sample-accurate PCM WAV seeking)
  /// - Enforces EXACT N/N slot count + word-drift guard so timestamps NEVER shift
  /// - Automatically falls back per-chunk to 1-to-1 text proofreading (never drops whole video!)
  static Future<String> _transcribeAudioWithGemini(
    String wavPath,
    String srtPath, {
    required String languageCode,
    void Function(String msg, double progress)? onProgress,
  }) async {
    final key = geminiApiKey.trim();
    if (key.isEmpty) return 'Gemini Error: Empty API Key';

    final captions = await loadCaptionsFromSrt(srtPath);
    if (captions.isEmpty) return 'No captions';

    final isRomanUrdu = languageCode == 'ur-roman';
    final langName = supportedLanguages[languageCode] ?? 'the spoken language';
    final workDir = await Directory.systemTemp.createTemp('ff_gemini_sync_');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 25);

    try {
      // Ensure we have a fast, sample-accurate 16kHz mono PCM WAV for instant chunk slicing
      String sourceWav = wavPath;
      if (!wavPath.toLowerCase().endsWith('.wav')) {
        final normWav = p.join(workDir.path, 'full_16k.wav');
        final normRes = await Process.run(FFmpegService.ffmpegPath, [
          '-y',
          '-i',
          wavPath,
          '-vn',
          '-ac',
          '1',
          '-ar',
          '16000',
          '-c:a',
          'pcm_s16le',
          normWav,
        ]);
        if (normRes.exitCode != 0 || !File(normWav).existsSync()) {
          return 'Gemini Error: Audio extraction failed';
        }
        sourceWav = normWav;
      }

      final chunks = _buildSyncLockChunks(
        captions,
        maxLinesPerChunk: 12,
        maxSecondsPerChunk: 35.0,
      );

      final models = await _resolveGeminiModels(client, key);
      String? preferredModel;
      String? usedModel;
      String lastError = 'No response';
      int audioSyncedLines = 0;
      int textFallbackLines = 0;
      int processedLines = 0;

      for (int cIdx = 0; cIdx < chunks.length; cIdx++) {
        if (_cancelRequested) return 'Gemini Error: Cancelled';
        final batch = chunks[cIdx];

        if (cIdx > 0) {
          await Future.delayed(const Duration(milliseconds: 400));
        }

        onProgress?.call(
          'Gemini Sync-Lock: chunk ${cIdx + 1}/${chunks.length} ($processedLines/${captions.length} lines)...',
          (cIdx / chunks.length).clamp(0.05, 0.95),
        );

        final chunkStart = math.max(0.0, batch.first.startSec - 0.35);
        final chunkEnd = batch.last.endSec + 0.35;
        final chunkDur = (chunkEnd - chunkStart).clamp(0.5, 90.0);
        final chunkMp3 = p.join(workDir.path, 'chunk_$cIdx.mp3');

        final sliceRes = await Process.run(FFmpegService.ffmpegPath, [
          '-y',
          '-ss',
          chunkStart.toStringAsFixed(3),
          '-i',
          sourceWav,
          '-t',
          chunkDur.toStringAsFixed(3),
          '-vn',
          '-ac',
          '1',
          '-ar',
          '16000',
          '-b:a',
          '32k',
          chunkMp3,
        ]);

        bool chunkSolvedByAudio = false;
        bool invalidKeyHit = false;

        if (sliceRes.exitCode == 0 && File(chunkMp3).existsSync()) {
          final audioBytes = await File(chunkMp3).readAsBytes();
          if (audioBytes.isNotEmpty && audioBytes.length <= 10 * 1024 * 1024) {
            final base64Audio = base64Encode(audioBytes);

            final slotList = [
              for (int i = 0; i < batch.length; i++)
                '${i + 1} [${math.max(0.0, batch[i].startSec - chunkStart).toStringAsFixed(2)}s-${math.max(0.0, batch[i].endSec - chunkStart).toStringAsFixed(2)}s]: ${batch[i].text.replaceAll('\n', ' ').trim()}'
            ].join('\n');

            final syncLockRules =
                'STRICT SYNC-LOCK RULES (CRITICAL — DO NOT VIOLATE):\n'
                '- There are EXACTLY ${batch.length} numbered slots (IDs 1 through ${batch.length}).\n'
                '- NEVER merge two slots into one and NEVER split or move words across slot boundaries.\n'
                '- Slot #k MUST contain ONLY the words spoken during slot #k (matching the timing and boundary of draft #k).\n'
                '- Use the attached audio ONLY to correct misheard words, broken English loanwords, and spelling inside each exact slot.\n'
                '- Return a JSON array of EXACTLY ${batch.length} objects: [{"id": 1, "text": "..."}, ..., {"id": ${batch.length}, "text": "..."}].\n'
                '- Do NOT include timestamps inside "text".';

            final instruction = isRomanUrdu
                ? 'You are an expert Pakistani Roman Urdu subtitle editor.\n'
                    'Listen carefully to this short audio clip and correct the ${batch.length} rough Whisper subtitle slots below into 100% accurate, natural Pakistani Roman Urdu (keeping spoken English words in proper English spelling).\n\n'
                    '$_romanUrduStyleGuide\n\n'
                    '$syncLockRules\n\n'
                    'SLOTS:\n$slotList'
                : 'You are an expert multilingual subtitle editor (language: $langName).\n'
                    'Listen carefully to this short audio clip and correct the ${batch.length} rough Whisper subtitle slots below in their original spoken language and script (do NOT translate).\n\n'
                    '$syncLockRules\n\n'
                    'SLOTS:\n$slotList';

            final modelOrder = <String>[
              if (preferredModel != null) preferredModel,
              for (final m in models)
                if (m != preferredModel) m,
            ];

            for (final model in modelOrder) {
              if (_cancelRequested) return 'Gemini Error: Cancelled';
              for (int attempt = 0; attempt < 2; attempt++) {
                try {
                  final resp = await _postGeminiJson(
                    client: client,
                    model: model,
                    apiKey: key,
                    payload: {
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
                        'temperature': 0.05,
                        'maxOutputTokens': 4096,
                        'responseMimeType': 'application/json',
                      },
                    },
                    timeout: const Duration(seconds: 60),
                  );

                  if (resp.statusCode == 429 && attempt == 0) {
                    await Future.delayed(const Duration(milliseconds: 1600));
                    continue;
                  }

                  if (resp.statusCode != 200) {
                    final detail =
                        _formatGeminiHttpError(resp.statusCode, resp.body);
                    lastError = '$model ($detail)';
                    if (resp.statusCode == 400 &&
                        detail.toLowerCase().contains('api key')) {
                      invalidKeyHit = true;
                    }
                    break;
                  }

                  final decoded = jsonDecode(resp.body);
                  final text = _extractGeminiText(decoded);
                  if (text == null || text.isEmpty) {
                    lastError = '$model (Empty AI reply)';
                    break;
                  }

                  final map = _parseGeminiIndexedLines(text, batch.length);
                  if (_isStrictSyncMatch(map, batch)) {
                    for (int j = 0; j < batch.length; j++) {
                      final fixed = map[j + 1]!.trim();
                      batch[j].text = isRomanUrdu
                          ? _finalizeRomanUrduLine(fixed)
                          : fixed;
                    }
                    preferredModel = model;
                    usedModel = model;
                    audioSyncedLines += batch.length;
                    chunkSolvedByAudio = true;
                    break;
                  }

                  lastError =
                      '$model (Sync-Lock rejected ${map.length}/${batch.length} mismatch)';
                  break;
                } catch (e) {
                  lastError = '$model ($e)';
                  break;
                }
              }

              if (chunkSolvedByAudio || invalidKeyHit) break;
            }
          }
        }

        if (invalidKeyHit) {
          return 'Gemini Error: $lastError';
        }

        // Per-chunk 1-to-1 text fallback (preserves exact timestamps if audio chunk had mismatch/rate-limit)
        if (!chunkSolvedByAudio && !_cancelRequested) {
          final rawLines =
              batch.map((c) => c.text.replaceAll('\n', ' ').trim()).toList();
          final textRes = await _fetchGeminiProofreadBatch(
            rawLines,
            languageCode: languageCode,
          );
          if (textRes.lines != null && textRes.lines!.length == batch.length) {
            usedModel ??= textRes.model;
            for (int j = 0; j < batch.length; j++) {
              final fixed = textRes.lines![j].trim();
              if (fixed.isNotEmpty) {
                batch[j].text =
                    isRomanUrdu ? _finalizeRomanUrduLine(fixed) : fixed;
                textFallbackLines++;
              } else if (isRomanUrdu) {
                batch[j].text = _finalizeRomanUrduLine(batch[j].text);
              }
            }
          } else if (isRomanUrdu) {
            for (int j = 0; j < batch.length; j++) {
              batch[j].text = _finalizeRomanUrduLine(batch[j].text);
            }
            if (textRes.error != null) lastError = textRes.error!;
          }
        }

        processedLines += batch.length;
      }

      final totalSynced = audioSyncedLines + textFallbackLines;
      if (totalSynced > 0) {
        await saveCaptionsToSrt(srtPath, captions);
        final modeTag = textFallbackLines == 0
            ? 'Gemini Audio Sync-Lock'
            : (audioSyncedLines > 0
                ? 'Gemini Sync-Lock ($audioSyncedLines audio + $textFallbackLines text)'
                : 'Gemini Text Sync-Lock');
        onProgress?.call(
          'Synced $totalSynced/${captions.length} lines!',
          1.0,
        );
        return '$modeTag (${usedModel ?? "gemini"}): $totalSynced/${captions.length} lines';
      }

      return 'Gemini Error: $lastError';
    } catch (e) {
      return 'Gemini Error: $e';
    } finally {
      client.close(force: true);
      try {
        if (workDir.existsSync()) workDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// Safe, monotonic speech-boundary alignment:
  /// - Uses gentle -40dB silence detection so soft voices are NEVER misclassified as silence
  /// - Strictly enforces neighbor bounds [prevEnd, nextStart] so captions NEVER jump past
  ///   each other or go out of order (fixes the old +32s jump bug permanently!)
  /// - Only nudges local boundary lead-in / tail silence within ±0.85s; preserves Whisper's
  ///   exact timestamp whenever audio is quiet.
  static Future<void> _snapCaptionsToSpeech(
    String wavPath,
    String srtPath,
  ) async {
    final captions = await loadCaptionsFromSrt(srtPath);
    if (captions.isEmpty) return;

    bool changed = false;

    // 1. Pre-normalize: strict chronological order & remove any Whisper overlaps first
    captions.sort((a, b) {
      final cmp = a.startSec.compareTo(b.startSec);
      return cmp != 0 ? cmp : a.endSec.compareTo(b.endSec);
    });
    for (int i = 0; i < captions.length; i++) {
      final cap = captions[i];
      if (cap.startSec < 0.0) {
        cap.startSec = 0.0;
        changed = true;
      }
      if (cap.endSec <= cap.startSec + 0.12) {
        cap.endSec = cap.startSec + 0.25;
        changed = true;
      }
      if (i > 0 && cap.startSec < captions[i - 1].endSec) {
        final prev = captions[i - 1];
        if (cap.startSec >= prev.startSec + 0.20) {
          prev.endSec = cap.startSec;
        } else {
          cap.startSec = prev.endSec;
          if (cap.endSec < cap.startSec + 0.20) {
            cap.endSec = cap.startSec + 0.20;
          }
        }
        changed = true;
      }
    }

    try {
      final res = await Process.run(FFmpegService.ffmpegPath, [
        '-i',
        wavPath,
        '-af',
        'silencedetect=noise=-40dB:d=0.40',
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

      if (silences.isNotEmpty) {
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

        if (speechSpans.isNotEmpty) {
          const double maxGentleTrimSec = 1.20;
          const double maxLocalNudgeSec = 0.85;
          const double minCaptionDurSec = 0.30;

          for (int i = 0; i < captions.length; i++) {
            final cap = captions[i];
            final capDur = (cap.endSec - cap.startSec).clamp(0.25, 30.0);
            final minAllowedStart = i > 0 ? captions[i - 1].endSec : 0.0;
            final maxAllowedEnd = (i + 1 < captions.length)
                ? captions[i + 1].startSec
                : totalDur;

            // Find all speech spans overlapping this caption
            ({double start, double end})? firstOverlap;
            ({double start, double end})? lastOverlap;
            for (final sp in speechSpans) {
              if (sp.end > cap.startSec + 0.05 &&
                  sp.start < cap.endSec - 0.05) {
                firstOverlap ??= sp;
                lastOverlap = sp;
              }
            }

            if (firstOverlap != null && lastOverlap != null) {
              // Gentle lead-in trim (only when caption starts in dead silence <= 1.2s before speech)
              final leadTrim = firstOverlap.start - cap.startSec;
              if (leadTrim > 0.12 &&
                  leadTrim <= maxGentleTrimSec &&
                  firstOverlap.start >= minAllowedStart &&
                  (cap.endSec - firstOverlap.start) >= minCaptionDurSec) {
                cap.startSec = firstOverlap.start;
                changed = true;
              }
              // Gentle trailing trim (only when caption lingers in dead silence <= 1.2s after speech)
              final tailTrim = cap.endSec - lastOverlap.end;
              if (tailTrim > 0.18 &&
                  tailTrim <= maxGentleTrimSec &&
                  lastOverlap.end <= maxAllowedEnd &&
                  (lastOverlap.end - cap.startSec) >= minCaptionDurSec) {
                cap.endSec = lastOverlap.end;
                changed = true;
              }
            } else {
              // Caption lies inside a detected quiet gap: ONLY nudge if a speech span is
              // within ±0.85s AND fits strictly between [prevEnd, nextStart]. Never jump far!
              ({double start, double end})? nearbySpan;
              double bestDist = double.infinity;
              for (final sp in speechSpans) {
                if (sp.end <= minAllowedStart + 0.05) continue;
                if (sp.start >= maxAllowedEnd - minCaptionDurSec) continue;
                final dist = (sp.start - cap.startSec).abs();
                if (dist <= maxLocalNudgeSec && dist < bestDist) {
                  bestDist = dist;
                  nearbySpan = sp;
                }
              }
              if (nearbySpan != null) {
                final newStart = math.max(nearbySpan.start, minAllowedStart);
                final maxEnd = math.min(
                  math.min(nearbySpan.end, maxAllowedEnd),
                  newStart + capDur,
                );
                if (maxEnd >= newStart + minCaptionDurSec &&
                    (newStart - cap.startSec).abs() <= maxLocalNudgeSec) {
                  cap.startSec = newStart;
                  cap.endSec = maxEnd;
                  changed = true;
                }
              }
            }
          }
        }
      }

      // 2. Final strict monotonicity guarantee (zero out-of-order or overlapping captions)
      for (int i = 1; i < captions.length; i++) {
        if (captions[i].startSec < captions[i - 1].endSec) {
          captions[i].startSec = captions[i - 1].endSec;
          if (captions[i].endSec < captions[i].startSec + 0.15) {
            captions[i].endSec = captions[i].startSec + 0.15;
          }
          changed = true;
        }
      }

      if (changed) {
        await saveCaptionsToSrt(srtPath, captions);
      }
    } catch (_) {
      if (changed) {
        try {
          await saveCaptionsToSrt(srtPath, captions);
        } catch (_) {}
      }
    }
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
      'OMP_NUM_THREADS': '${Platform.numberOfProcessors.clamp(2, 16)}',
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
opts.intra_op_num_threads = max(2, min(16, os.cpu_count() or 4))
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
    String bgMode = 'green', // 'green', 'blur', 'black', 'blue', 'image', 'transparent', 'original'
    String qualityMode = 'fast', // 'fast' (auto 480p mask), 'high' (auto 640p mask)
    String? customBgImagePath,
    bool outlineEnabled = false,
    int outlineWidth = 8, // 2..24 px sticker border thickness
    String outlineColorHex = '#FFFFFF', // e.g. '#FFFFFF', '#FACC15'
    String outlineStyle = 'solid', // 'solid' | 'glow' | 'double'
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
      'OMP_NUM_THREADS': '${Platform.numberOfProcessors.clamp(2, 16)}',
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
    final outlineTag = outlineEnabled ? '_outline' : '';
    var outPath = p.join(outDir, '${baseName}_nobg_$bgMode$outlineTag$outExt');
    int counter = 1;
    while (File(outPath).existsSync()) {
      outPath = p.join(
          outDir, '${baseName}_nobg_${bgMode}${outlineTag}_$counter$outExt');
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
outline_enabled = (sys.argv[13] == "1") if len(sys.argv) > 13 else False
outline_px = max(2, min(32, int(sys.argv[14]))) if len(sys.argv) > 14 else 8
outline_hex = (sys.argv[15] if len(sys.argv) > 15 else "#FFFFFF").strip().lstrip("#")
outline_style = (sys.argv[16] if len(sys.argv) > 16 else "solid").strip().lower()

def _parse_hex_rgb(hex_str):
    try:
        if len(hex_str) == 8:
            hex_str = hex_str[2:]
        if len(hex_str) == 6:
            return np.array([
                int(hex_str[0:2], 16) / 255.0,
                int(hex_str[2:4], 16) / 255.0,
                int(hex_str[4:6], 16) / 255.0,
            ], dtype=np.float32).reshape(1, 1, 3)
    except Exception:
        pass
    return np.array([1.0, 1.0, 1.0], dtype=np.float32).reshape(1, 1, 3)

outline_rgb = _parse_hex_rgb(outline_hex)
# Scale border thickness smoothly with video resolution (calibrated to 720p baseline)
scaled_outline_px = max(2.0, float(outline_px) * (float(min(w, h)) / 720.0))

def _compute_outline_alpha(pha_hw1):
    # Clean crisp silhouette mask (works cleanly for 1 person OR multiple people sitting together)
    pha_2d = pha_hw1[:, :, 0]
    clean_mask = np.clip((pha_2d - 0.32) / 0.28, 0.0, 1.0)
    mask_u8 = (clean_mask * 255.0).astype(np.uint8)
    mask_pil = Image.fromarray(mask_u8, mode="L")
    # Thresholding a Gaussian-blurred binary silhouette creates an exact circular anti-aliased dilation!
    solid_r = max(1.5, scaled_outline_px * 0.92)
    blurred_solid = np.asarray(
        mask_pil.filter(ImageFilter.GaussianBlur(radius=solid_r)),
        dtype=np.float32,
    ) * (1.0 / 255.0)
    solid_alpha = np.clip((blurred_solid - 0.14) / 0.10, 0.0, 1.0)

    if outline_style == "glow":
        glow_r = max(3.0, scaled_outline_px * 1.65)
        blurred_glow = np.asarray(
            mask_pil.filter(ImageFilter.GaussianBlur(radius=glow_r)),
            dtype=np.float32,
        ) * (1.0 / 255.0)
        out_a = np.clip(blurred_glow * 1.90, 0.0, 1.0)
    elif outline_style == "double":
        glow_r = max(3.5, scaled_outline_px * 1.85)
        blurred_glow = np.asarray(
            mask_pil.filter(ImageFilter.GaussianBlur(radius=glow_r)),
            dtype=np.float32,
        ) * (1.0 / 255.0)
        glow_a = np.clip(blurred_glow * 1.45, 0.0, 1.0) * 0.60
        out_a = np.maximum(solid_alpha, glow_a)
    else:
        out_a = solid_alpha

    return out_a[:, :, None]

# Universal hardware provider auto-selection (GPU if available, else optimized multi-core CPU)
avail = ort.get_available_providers()
providers = []
for p_name in ("CUDAExecutionProvider", "DmlExecutionProvider", "CoreMLExecutionProvider"):
    if p_name in avail:
        providers.append(p_name)
providers.append("CPUExecutionProvider")

opts = ort.SessionOptions()
cpu_cnt = os.cpu_count() or 4
opts.intra_op_num_threads = max(2, min(16, cpu_cnt))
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
        outline_a = _compute_outline_alpha(pha_hw1) if outline_enabled else None

        if bg_mode == "transparent":
            if outline_a is not None:
                # Composite foreground over outline ring with exact straight-alpha output
                out_a = np.clip(pha_hw1 + outline_a * (1.0 - pha_hw1), 0.0, 1.0)
                premul_rgb = fgr_hwc * pha_hw1 + outline_rgb * outline_a * (1.0 - pha_hw1)
                safe_a = np.maximum(out_a, 1e-4)
                out_rgb = np.where(out_a > 1e-4, premul_rgb / safe_a, 0.0)
                rgba = np.concatenate([
                    np.clip(out_rgb * 255.0, 0, 255).astype(np.uint8),
                    np.clip(out_a * 255.0, 0, 255).astype(np.uint8),
                ], axis=2)
            else:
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
            elif bg_mode == "original":
                cur_bg = frame_f
            else:
                cur_bg = bg_arr

            if outline_a is not None:
                bg_with_outline = outline_rgb * outline_a + cur_bg * (1.0 - outline_a)
                comp = fgr_hwc * pha_hw1 + bg_with_outline * (1.0 - pha_hw1)
            else:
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
      final safeOutlinePx = outlineWidth.clamp(2, 24).toInt();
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
          outlineEnabled ? '1' : '0',
          '$safeOutlinePx',
          outlineColorHex,
          outlineStyle,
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

  /// Reads SRT / text bytes safely even if whisper.cpp emits a broken multi-byte UTF-8 token
  /// (common with Whisper Small/Base on Hindi/Urdu/noisy trailers) or Windows UTF-16 BOM files.
  static Future<String> _readSrtSafeString(File file) async {
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return '';

    // Handle UTF-16 LE / BE BOM (e.g. Windows Notepad SRT exports)
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      final units = <int>[];
      for (int i = 2; i + 1 < bytes.length; i += 2) {
        units.add(bytes[i] | (bytes[i + 1] << 8));
      }
      return String.fromCharCodes(units).replaceAll('\u0000', '');
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      final units = <int>[];
      for (int i = 2; i + 1 < bytes.length; i += 2) {
        units.add((bytes[i] << 8) | bytes[i + 1]);
      }
      return String.fromCharCodes(units).replaceAll('\u0000', '');
    }

    // Strip UTF-8 BOM if present
    final slice = (bytes.length >= 3 &&
            bytes[0] == 0xEF &&
            bytes[1] == 0xBB &&
            bytes[2] == 0xBF)
        ? bytes.sublist(3)
        : bytes;

    return const Utf8Decoder(allowMalformed: true)
        .convert(slice)
        .replaceAll('\uFFFD', '')
        .replaceAll('\u0000', '');
  }

  static Future<List<CaptionItem>> loadCaptionsFromSrt(String srtPath) async {
    final file = File(srtPath);
    if (!file.existsSync()) return [];
    final content = await _readSrtSafeString(file);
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

      final safeStart = start < 0.0 ? 0.0 : start;
      items.add(CaptionItem(
        id: 'cap_${DateTime.now().microsecondsSinceEpoch}_${idx++}',
        startSec: safeStart,
        endSec: end > safeStart + 0.04 ? end : safeStart + 0.5,
        text: txt,
      ));
    }
    items.sort((a, b) {
      final cmp = a.startSec.compareTo(b.startSec);
      return cmp != 0 ? cmp : a.endSec.compareTo(b.endSec);
    });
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
      final weights = [for (final w in words) (w.length + 1).toDouble()];
      final totalWeight = weights.fold<double>(0.0, (sum, w) => sum + w);
      double cursor = cap.startSec;

      for (int i = 0; i < totalWords; i += maxWords) {
        final endIdx = (i + maxWords).clamp(0, totalWords);
        final slice = words.sublist(i, endIdx);
        double sliceWeight = 0.0;
        for (int k = i; k < endIdx; k++) {
          sliceWeight += weights[k];
        }
        final sliceDur = totalWeight > 0
            ? totalDur * (sliceWeight / totalWeight)
            : totalDur * (slice.length / totalWords);
        final rawEnd =
            (endIdx == totalWords) ? cap.endSec : (cursor + sliceDur);
        final actualEnd = rawEnd > cursor + 0.04
            ? rawEnd
            : math.min(cap.endSec, cursor + 0.04);
        final safeEnd = actualEnd > cursor ? actualEnd : (cursor + 0.02);

        chunked.add(CaptionItem(
          id: 'cap_${DateTime.now().microsecondsSinceEpoch}_${idCounter++}',
          startSec: cursor,
          endSec: safeEnd,
          text: slice.join(' '),
        ));
        cursor = safeEnd;
      }
    }

    await saveCaptionsToSrt(srtPath, chunked);
  }

  static Future<String> _proofreadSrtWithGemini(
    String srtPath, {
    String languageCode = 'auto',
    bool includeEmojis = false,
    void Function(String msg, double progress)? onProgress,
  }) async {
    final key = geminiApiKey.trim();
    if (key.isEmpty) return 'Gemini Error: Empty API Key';

    final captions = await loadCaptionsFromSrt(srtPath);
    if (captions.isEmpty) return 'No captions';

    final isRoman = isRomanMode(languageCode);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    _activeHttpClient = client;

    int updatedCount = 0;
    String? lastError;
    String usedModel = _lastWorkingGeminiModel ?? 'gemini';
    const batchSize = 15;
    final totalBatches = (captions.length / batchSize).ceil();
    final skippedModels = <String>{};

    try {
      final offlineErr = await _ensureGeminiOnline(
        maxAttempts: 3,
        onRetryMsg: (m) => onProgress?.call(m, 0.04),
      );
      if (offlineErr != null) {
        return offlineErr == 'Cancelled'
            ? 'Gemini Error: Cancelled'
            : 'Gemini Error: $offlineErr';
      }

      final discoveredModels = await _resolveGeminiModels(client, key);

      for (int i = 0; i < captions.length; i += batchSize) {
        if (_cancelRequested) return 'Gemini Error: Cancelled';
        final batchNum = (i ~/ batchSize) + 1;
        if (i > 0) {
          await Future.delayed(const Duration(milliseconds: 250));
        }

        final end = (i + batchSize).clamp(0, captions.length);
        final batch = captions.sublist(i, end);

        onProgress?.call(
          'Gemini Sync-Lock: batch $batchNum/$totalBatches ($updatedCount/${captions.length} lines)...',
          (i / captions.length).clamp(0.05, 0.95),
        );

        final rawLines =
            batch.map((c) => c.text.replaceAll('\n', ' ').trim()).toList();

        final res = await _fetchGeminiProofreadBatch(
          rawLines,
          languageCode: languageCode,
          includeEmojis: includeEmojis,
          sharedClient: client,
          preResolvedModels: discoveredModels,
          skippedModels: skippedModels,
          onRetry: (nextTry, total, reason) {
            onProgress?.call(
              'Network $reason — retrying batch $batchNum/$totalBatches ($nextTry/$total)...',
              (i / captions.length).clamp(0.05, 0.95),
            );
          },
        );

        if (_cancelRequested) return 'Gemini Error: Cancelled';

        if (res.lines != null && res.lines!.length == batch.length) {
          usedModel = res.model ?? usedModel;
          for (int j = 0; j < batch.length; j++) {
            final cleaned = res.lines![j].trim();
            if (cleaned.isNotEmpty) {
              batch[j].text = isRoman
                  ? _finalizeRomanLineForLanguage(cleaned, languageCode)
                  : cleaned;
              updatedCount++;
            } else if (isRoman) {
              batch[j].text =
                  _finalizeRomanLineForLanguage(batch[j].text, languageCode);
            }
          }
        } else {
          if (res.error != null) lastError = res.error;
          if (res.fatalInvalidKey || res.fatalNetworkError) break;
          if (isRoman) {
            for (int j = 0; j < batch.length; j++) {
              batch[j].text =
                  _finalizeRomanLineForLanguage(batch[j].text, languageCode);
            }
          }
        }
      }

      if (updatedCount > 0) {
        if (includeEmojis && autoEmojiDensity == 'every') {
          applySmartEmojisToCaptions(captions, density: 'every');
        }
        await saveCaptionsToSrt(srtPath, captions);
        onProgress?.call(
          'Synced $updatedCount/${captions.length} lines ($usedModel)!',
          1.0,
        );
        return 'Gemini Sync-Lock ($usedModel): $updatedCount/${captions.length} lines';
      }
      return 'Gemini Error: ${lastError ?? "No response"}';
    } finally {
      if (_activeHttpClient == client) _activeHttpClient = null;
      client.close(force: true);
    }
  }

  static Future<
      ({
        List<String>? lines,
        String? error,
        String? model,
        bool fatalInvalidKey,
        bool fatalNetworkError,
      })> _fetchGeminiProofreadBatch(
    List<String> lines, {
    String languageCode = 'auto',
    bool includeEmojis = false,
    HttpClient? sharedClient,
    List<String>? preResolvedModels,
    Set<String>? skippedModels,
    void Function(int nextAttempt, int totalAttempts, String reason)? onRetry,
  }) async {
    final key = geminiApiKey.trim();
    if (key.isEmpty) {
      return (
        lines: null,
        error: 'Empty API Key',
        model: null,
        fatalInvalidKey: true,
        fatalNetworkError: false,
      );
    }

    final ownsClient = sharedClient == null;
    final client =
        sharedClient ?? (HttpClient()..connectionTimeout = const Duration(seconds: 12));
    if (ownsClient) _activeHttpClient = client;

    try {
      final numberedInput = [
        for (int i = 0; i < lines.length; i++) '${i + 1}: ${lines[i]}'
      ].join('\n');

      final syncRules =
          'STRICT 1-TO-1 LINE LOCK (CRITICAL — DO NOT VIOLATE):\n'
          '- Each line #k corresponds to a FIXED video timestamp that CANNOT move.\n'
          '- NEVER merge two lines into one, NEVER split one line into two, and NEVER move words between line #k and line #k+1 or #k-1.\n'
          '- Keep EVERY line #k containing ONLY the exact phrase from input line #k (just with clean spelling/romanization).\n'
          '- Return a JSON array with EXACTLY ${lines.length} objects in order: [{"id": 1, "text": "..."}, ..., {"id": ${lines.length}, "text": "..."}].';

      final prompt = _buildGeminiLanguagePrompt(
        languageCode: languageCode,
        lineCount: lines.length,
        syncRules: syncRules,
        numberedInput: numberedInput,
        includeEmojis: includeEmojis,
      );

      String lastErr = 'No response';
      final rawModels =
          preResolvedModels ?? await _resolveGeminiModels(client, key);

      // Put the last known fast working model FIRST so batches 2..N finish in ~1 second!
      final orderedModels = <String>[
        if (_lastWorkingGeminiModel != null &&
            !(skippedModels?.contains(_lastWorkingGeminiModel) ?? false))
          _lastWorkingGeminiModel!,
        for (final m in rawModels)
          if (m != _lastWorkingGeminiModel &&
              !(skippedModels?.contains(m) ?? false))
            m,
      ];

      final tryList = orderedModels.isNotEmpty ? orderedModels : rawModels;

      for (final model in tryList) {
        if (_cancelRequested) {
          return (
            lines: null,
            error: 'Cancelled',
            model: null,
            fatalInvalidKey: false,
            fatalNetworkError: false,
          );
        }
        try {
          final resp = await _postGeminiJson(
            client: client,
            model: model,
            apiKey: key,
            payload: {
              'contents': [
                {
                  'parts': [
                    {'text': prompt}
                  ]
                }
              ],
              'generationConfig': {
                'temperature': 0.05,
                'maxOutputTokens': 4096,
                'responseMimeType': 'application/json',
              },
            },
            timeout: const Duration(seconds: 45),
            maxAttempts: 2,
            onRetry: onRetry,
          );

          if (resp.statusCode != 200) {
            final detail = _formatGeminiHttpError(resp.statusCode, resp.body);
            lastErr = '$model ($detail)';
            if (resp.statusCode == 400 &&
                detail.toLowerCase().contains('api key')) {
              return (
                lines: null,
                error: lastErr,
                model: null,
                fatalInvalidKey: true,
                fatalNetworkError: false,
              );
            }
            if (resp.statusCode == 404 || resp.statusCode == 403) {
              skippedModels?.add(model);
            }
            if (resp.statusCode == 429) {
              // Quota exhausted on this model -> skip it for subsequent batches so we don't stall!
              skippedModels?.add(model);
            }
            continue;
          }

          final decoded = jsonDecode(resp.body);
          final text = _extractGeminiText(decoded);
          if (text == null || text.isEmpty) {
            lastErr = '$model Empty reply';
            continue;
          }

          final map = _parseGeminiIndexedLines(text, lines.length);
          // Strict 1-to-1 line count + word-drift verification
          bool exactMatch = map.length == lines.length;
          if (exactMatch) {
            int drifts = 0;
            for (int i = 0; i < lines.length; i++) {
              final fixed = map[i + 1]?.trim() ?? '';
              if (fixed.isEmpty) {
                exactMatch = false;
                break;
              }
              final origW = lines[i]
                  .split(RegExp(r'\s+'))
                  .where((w) => w.isNotEmpty)
                  .length;
              final newW = fixed
                  .split(RegExp(r'\s+'))
                  .where((w) => w.isNotEmpty)
                  .length;
              if (origW >= 3 && newW > origW * 2 + 3) {
                drifts++;
              }
            }
            if (lines.length >= 4 && drifts > (lines.length * 0.30).ceil()) {
              exactMatch = false;
            }
          }

          if (exactMatch) {
            _lastWorkingGeminiModel = model;
            final result = [
              for (int i = 0; i < lines.length; i++) map[i + 1]!.trim()
            ];
            return (
              lines: result,
              error: null,
              model: model,
              fatalInvalidKey: false,
              fatalNetworkError: false,
            );
          }
          lastErr =
              '$model (Line-Lock rejected ${map.length}/${lines.length} mismatch)';
        } catch (e) {
          if (_isOfflineNetworkError(e)) {
            return (
              lines: null,
              error: _formatGeminiNetworkError(e),
              model: null,
              fatalInvalidKey: false,
              fatalNetworkError: true,
            );
          }
          if (_isTimeoutError(e)) {
            // Single model timed out -> mark & immediately try the next faster Flash model!
            lastErr = _formatGeminiNetworkError(e);
            continue;
          }
          lastErr = '$model: $e';
        }
      }

      return (
        lines: null,
        error: lastErr,
        model: null,
        fatalInvalidKey: false,
        fatalNetworkError: false,
      );
    } finally {
      if (ownsClient) {
        if (_activeHttpClient == client) _activeHttpClient = null;
        client.close(force: true);
      }
    }
  }

  /// Builds tailored 1-to-1 Gemini Sync-Lock prompts for ALL 99+ Whisper & Regional/Roman modes
  static String _buildGeminiLanguagePrompt({
    required String languageCode,
    required int lineCount,
    required String syncRules,
    required String numberedInput,
    bool includeEmojis = false,
  }) {
    final langLabel = supportedLanguages[languageCode] ?? languageCode;
    final emojiBlock = includeEmojis
        ? _buildEmojiDensityPromptBlock(autoEmojiDensity)
        : '';
    final effectiveSyncRules = '$syncRules$emojiBlock';

    if (languageCode == 'ur-roman') {
      return 'You are an expert Pakistani Urdu & Roman Urdu subtitle editor.\n'
          'Read ALL $lineCount lines together for context, fix Whisper spelling mistakes, convert Urdu script into natural Pakistani Roman Urdu, and restore any spoken English words (like enter, attack, video, channel, mindset, etc.) into proper English spelling — strictly 1-to-1 line by line.\n\n'
          '$_romanUrduStyleGuide\n\n'
          '$effectiveSyncRules\n\n'
          'INPUT LINES:\n$numberedInput';
    }

    const regionalRomanGuides = <String, String>{
      'skr-roman':
          'Target output: Natural Pakistani ROMAN SARAIKI (100% pure ASCII A-Z/a-z Latin script — NEVER output ݙ, ݨ, ٻ, ڳ, ڄ or any Urdu/Arabic letters or diacritics). '
          'Note: Whisper drafted the audio using Urdu phonetics — carefully reconstruct authentic Saraiki words (e.g., tsaan/tusan, asaan, maikun, tainkun, theesi, wanjna, kithaan, kyun, hik, bahaun, theek, gal, chalo) and keep spoken English words in standard English spelling.',
      'ps-roman':
          'Target output: Natural ROMAN PASHTO (100% pure ASCII A-Z/a-z Latin script — NEVER output ښ, ځ, څ, ګ, ڼ, ډ, ټ, ړ, ږ, ې, ۍ or any Arabic/Pashto letters or diacritics). '
          'Preserve authentic everyday Pakistani/Afghan Pashto phrasing (e.g., za, ta, sta, zama, mung, taso, tsanga, kha, deer, na, da, pa, ke, kho, warora, yara, raghlay, kawi, kray, manana, shukriya) and keep spoken English words in standard English spelling.',
      'sd-roman':
          'Target output: Natural ROMAN SINDHI (100% pure ASCII A-Z/a-z Latin script — NEVER output ٻ, ڀ, ٿ, ٽ, ٺ, ڄ, ڃ, ڇ, ڌ, ڊ, ڏ, ڍ, ڙ, ڦ, ڪ, ڳ, ڱ, ڻ, ۽, ۾ or any Arabic/Sindhi letters or diacritics). '
          'Preserve authentic everyday Sindhi phrasing (e.g., maan, toon, tawhan, asan, muhinjo, tuhinjo, cha, kiyan, kithe, aahe, aahin, naahe, theendo, diso, budho, sain, bhaau, dadho, sutho, mehrbani) and keep spoken English words in standard English spelling.',
      'pa-roman':
          'Target output: Natural ROMAN PUNJABI (100% pure ASCII A-Z/a-z Latin script — NEVER output Shahmukhi/Urdu letters like ࣇ/ݨ or Gurmukhi letters or diacritics). '
          'Preserve authentic everyday Pakistani/Indian Punjabi phrasing (e.g., tussi, assi, mainu, tenu, saanu, tuhanu, saada, tuhada, ki, kivein, kithe, vich, naal, utte, thalle, honda, si, ae, yaar, veer, paaji, changa, wadiya, sohna, wadda, gal, wekho, dasso) and keep spoken English words in standard English spelling.',
      'bal-roman':
          'Target output: Natural ROMAN BALOCHI (clean ASCII Latin script, NO diacritics). '
          'Note: Whisper drafted the audio using Urdu phonetics — reconstruct authentic Balochi words (e.g., man, tao, shuma, che, ast, na, waja, bras, baaz, wash) and keep English words in standard English.',
      'hnd-roman':
          'Target output: Natural ROMAN HINDKO / POTHOHARI (clean ASCII Latin script, NO diacritics). '
          'Note: Whisper drafted the audio using Urdu phonetics — reconstruct authentic Hindko/Pothohari phrasing (e.g., tsaan, asaan, miki, tuki, kay, kis tarah, hosi, acha) and keep English words in standard English.',
      'hi-roman':
          'Target output: Natural ROMAN HINDI / HINGLISH (everyday Indian YouTube/Reels Latin script, NO diacritics). '
          'Convert Devanagari/Urdu draft into crisp Hinglish (e.g., main, hai, nahi, bahut, kyunki, lekin, dekho, samjho, bhai, dosto) and keep spoken English words in proper English spelling.',
      'bn-roman':
          'Target output: Natural ROMAN BENGALI / BANGLISH (everyday YouTube/WhatsApp Latin script, NO diacritics). '
          'Convert Bengali script into natural Banglish (e.g., ami, tumi, apni, ki, kemon, achen, bhalo, korbo, hobe, ekhon, shob, bondhu) and keep English words in standard English spelling.',
      'mr-roman':
          'Target output: Natural ROMAN MARATHI (everyday Latin script, NO diacritics). '
          'Convert Marathi Devanagari into natural Roman Marathi (e.g., mi, tu, tumhi, kay, kasa, aahe, nahi, khup, chaan, bhau, mitranno) and keep English words in standard English spelling.',
      'gu-roman':
          'Target output: Natural ROMAN GUJARATI (everyday Latin script, NO diacritics). '
          'Convert Gujarati script into natural Roman Gujarati (e.g., hu, tame, kem, cho, che, nathi, saras, bhai, mitra) and keep English words in standard English spelling.',
      'te-roman':
          'Target output: Natural ROMAN TELUGU / TENGLISH (everyday YouTube/WhatsApp Latin script, NO diacritics). '
          'Convert Telugu script into crisp Roman Telugu (e.g., nenu, meeru, manam, emiti, ela, ekkada, enduku, undi, ledu, chala, bagundi, anna, mitrulara) and keep English words in standard English spelling.',
      'ta-roman':
          'Target output: Natural ROMAN TAMIL / TANGLISH (everyday Latin script, NO diacritics). '
          'Convert Tamil script into crisp Roman Tamil (e.g., naan, neenga, enna, eppadi, enge, irukku, illai, romba, nalla, nanba, anna) and keep English words in standard English spelling.',
      'ar-roman':
          'Target output: Natural ROMAN ARABIC (clean readable Latin transliteration, NO complex diacritics). '
          'Preserve spoken Arabic expressions naturally and keep English words in standard English.',
      'fa-roman':
          'Target output: Natural ROMAN PERSIAN / FINGLISH (everyday Latin script, NO diacritics, e.g., salam, chetori, kheili, khob, man, shoma, hast, nist).',
    };

    if (regionalRomanGuides.containsKey(languageCode)) {
      return 'You are an expert native subtitle editor for $langLabel.\n'
          'Read ALL $lineCount Whisper lines together for full context, fix misheard speech-to-text errors, and convert each line into clean, natural Romanized text (strictly ASCII A-Z, a-z, 0-9, basic punctuation — NEVER output native script or accented diacritics) — strictly 1-to-1 line by line.\n\n'
          '${regionalRomanGuides[languageCode]}\n\n'
          '$effectiveSyncRules\n\n'
          'INPUT LINES:\n$numberedInput';
    }

    const regionalNativeGuides = <String, String>{
      'skr':
          'The speaker is speaking SARAIKI. Whisper drafted the timing using Urdu script — carefully correct Urdu mishearings into authentic SARAIKI script (سرائیکی، e.g., تساں، اساں، میکوں، تیکوں، تھیسی، ونجݨ، کتھاں، ہک، ٻہوں، ڳالھ) without translating to English.',
      'bal':
          'The speaker is speaking BALOCHI. Whisper drafted the timing using Urdu script — carefully correct mishearings into authentic BALOCHI Perso-Arabic script (بلوچی) without translating.',
      'hnd':
          'The speaker is speaking HINDKO / POTHOHARI. Whisper drafted the timing using Urdu script — carefully correct mishearings into natural Hindko/Pothohari Urdu script without translating.',
      'ps':
          'The speaker is speaking PASHTO (پښتو). Fix Whisper speech-to-text errors into clean, natural Pashto script (پښتو) without translating.',
      'sd':
          'The speaker is speaking SINDHI (سنڌي). Fix Whisper speech-to-text errors into clean, natural Sindhi script (سنڌي) without translating.',
      'pa-pk':
          'The speaker is speaking PAKISTANI PUNJABI (Shahmukhi script). Whisper drafted the timing using Urdu script — carefully correct mishearings into authentic Pakistani SHAHMUKHI Punjabi script (پنجابی، e.g., تسی، اسیں، مینوں، تینوں، ساڈا، تہاڈا، کیویں، کتھے، ویکھو، دسو، چنگا، ودھیا، گل، پیا، سی، نال، وچ) — NEVER output Indian Gurmukhi (ਪੰਜਾਬੀ) and do NOT translate.',
      'pa':
          'The speaker is speaking INDIAN PUNJABI (Gurmukhi script). Fix Whisper speech-to-text errors into clean, authentic Indian GURMUKHI Punjabi script (ਪੰਜਾਬੀ، e.g., ਤੁਸੀਂ, ਅਸੀਂ, ਮੈਨੂੰ, ਤੈਨੂੰ, ਸਾਡਾ, ਤੁਹਾਡਾ, ਕਿਵੇਂ, ਕਿੱਥੇ, ਵੇਖੋ, ਦੱਸੋ, ਚੰਗਾ, ਵਧੀਆ, ਗੱਲ) — NEVER output Urdu/Shahmukhi script and do NOT translate.',
      'bn':
          'The speaker is speaking BENGALI (বাংলা). Fix Whisper speech-to-text errors into clean, natural Bengali script (বাংলা) without translating.',
      'mr':
          'The speaker is speaking MARATHI (मराठी). Fix Whisper speech-to-text errors into clean, natural Marathi Devanagari script (मराठी) without translating.',
      'gu':
          'The speaker is speaking GUJARATI (ગુજરાતી). Fix Whisper speech-to-text errors into clean, natural Gujarati script without translating.',
    };

    if (regionalNativeGuides.containsKey(languageCode)) {
      return 'You are an expert native subtitle editor for $langLabel.\n'
          '${regionalNativeGuides[languageCode]}\n\n'
          '$effectiveSyncRules\n\n'
          'INPUT LINES:\n$numberedInput';
    }

    return 'You are an expert multilingual subtitle proofreader for $langLabel.\n'
        'Fix ONLY spelling, punctuation, spacing, and obvious speech-to-text errors in the exact same language and script (do NOT translate), strictly 1-to-1 line by line.\n\n'
        '$effectiveSyncRules\n\n'
        'INPUT LINES:\n$numberedInput';
  }


  // =========================================================================
  // KALAKAR.IO-STYLE SMART CONTEXT EMOJI ENGINE (Offline + Gemini Hybrid)
  // =========================================================================
  static final RegExp emojiDetectRegex = RegExp(
    r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{1F1E6}-\u{1F1FF}](?:\uFE0F|\u200D[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]\uFE0F?)*',
    unicode: true,
  );

  static bool hasAnyEmoji(String text) => emojiDetectRegex.hasMatch(text);

  static String? _extractLastEmoji(String text) {
    final matches = emojiDetectRegex.allMatches(text).toList();
    return matches.isEmpty ? null : matches.last.group(0);
  }

  /// Strips all emojis cleanly from a caption line while preserving spacing & punctuation
  static String stripEmojisFromLine(String input) {
    return input
        .replaceAll(emojiDetectRegex, '')
        .replaceAll('\uFE0F', '')
        .replaceAll(RegExp(r' {2,}'), ' ')
        .trim();
  }

  /// Rich 600+ Multilingual Context Keyword -> Emoji Dictionary
  /// (English, Urdu, Roman Urdu, Hindi, Punjabi, Saraiki, Pashto, Sindhi)
  static const Map<String, String> _contextEmojiKeywords = {
    // World / Earth / Global / Country / City
    'world': '🌍', 'earth': '🌍', 'globe': '🌍', 'global': '🌍', 'planet': '🌍', 'country': '🌍', 'nation': '🌍', 'map': '🗺️',
    'duniya': '🌍', 'dunya': '🌍', 'mulk': '🌍', 'دنیا': '🌍', 'عالم': '🌍', 'جہان': '🌍', 'زمین': '🌍', 'zameen': '🌍', 'ملک': '🌍',
    'city': '🏙️', 'town': '🏙️', 'village': '🏡', 'street': '🛣️', 'road': '🛣️', 'shehar': '🏙️', 'شہر': '🏙️', 'گاؤں': '🏡', 'سڑک': '🛣️',
    // Laughing / Funny / Joke / Smile / Happy
    'laugh': '😂', 'laughing': '😂', 'laughed': '😂', 'funny': '😂', 'joke': '😂', 'jokes': '😂',
    'comedy': '😂', 'hilarious': '😂', 'haha': '😂', 'hahaha': '😂', 'lol': '😂', 'meme': '😂', 'prank': '😂',
    'hans': '😂', 'hansi': '😂', 'hansna': '😂', 'hansa': '😂', 'mazaq': '😂', 'lateefa': '😂',
    'ہنس': '😂', 'ہنسی': '😂', 'ہنسنا': '😂', 'ہنسا': '😂', 'مذاق': '😂', 'لطیفہ': '😂', 'کامیڈی': '😂',
    'smile': '😊', 'smiling': '😊', 'happy': '😊', 'happiness': '😊', 'glad': '😊', 'joy': '😊', 'nice': '😊', 'sweet': '😊',
    'muskura': '😊', 'muskurahat': '😊', 'مسکرا': '😊', 'مسکراہٹ': '😊', 'خوش': '😊', 'خوشی': '😊', 'khush': '😊', 'khushi': '😊',
    // Love / Heart / Family / People / Friends
    'love': '❤️', 'loved': '❤️', 'loving': '❤️', 'heart': '❤️', 'romance': '❤️', 'romantic': '❤️', 'crush': '❤️', 'care': '❤️', 'feeling': '❤️', 'feelings': '❤️', 'feel': '❤️', 'felt': '❤️',
    'pyar': '❤️', 'pyaar': '❤️', 'mohabbat': '❤️', 'ishq': '❤️', 'dil': '❤️', 'jaan': '❤️', 'ehsaas': '❤️',
    'پیار': '❤️', 'محبت': '❤️', 'عشق': '❤️', 'دل': '❤️', 'مینه': '❤️', 'چاہت': '❤️', 'احساس': '❤️',
    'broken': '💔', 'breakup': '💔', 'heartbreak': '💔', 'bewafa': '💔', 'بےوفا': '💔', 'ٹوٹا': '💔',
    'friend': '🤝', 'friends': '🤝', 'friendship': '🤝', 'partner': '🤝', 'deal': '🤝', 'agree': '🤝', 'trust': '🤝', 'help': '🤝', 'support': '🤝', 'together': '🤝',
    'dost': '🤝', 'dosto': '🤝', 'dosti': '🤝', 'yaar': '🤝', 'madad': '🤝', 'saath': '🤝', 'دوست': '🤝', 'دوستو': '🤝', 'یار': '🤝', 'مدد': '🤝', 'ساتھ': '🤝',
    'people': '👥', 'person': '🧑', 'everyone': '👥', 'everybody': '👥', 'someone': '🧑', 'anyone': '🧑', 'crowd': '👥', 'team': '👥', 'audience': '👥', 'log': '👥', 'logon': '👥', 'insaan': '🧑', 'لوگ': '👥', 'لوگوں': '👥', 'انسان': '🧑',
    'man': '👨', 'men': '👨', 'guy': '👨', 'guys': '👨', 'boy': '👦', 'father': '👨', 'dad': '👨', 'brother': '👨', 'bro': '👨', 'bhai': '👨', 'aadmi': '👨', 'آدمی': '👨', 'بھائی': '👨', 'لڑکا': '👦',
    'woman': '👩', 'women': '👩', 'girl': '👧', 'lady': '👩', 'mother': '👩', 'mom': '👩', 'sister': '👩', 'wife': '👩', 'aurat': '👩', 'larki': '👧', 'عورت': '👩', 'لڑکی': '👧', 'ماں': '👩', 'بہن': '👩',
    'child': '👶', 'children': '👶', 'kid': '👶', 'kids': '👶', 'baby': '👶', 'bacha': '👶', 'bache': '👶', 'بچہ': '👶', 'بچے': '👶',
    'grandma': '👵', 'grandmother': '👵', 'grandpa': '👴', 'grandfather': '👴', 'old': '🕰️', 'elder': '👴', 'dadi': '👵', 'nani': '👵', 'دادی': '👵', 'نانی': '👵',
    // Fire / Viral / Amazing / Hype / Energy / Hot / Cold
    'fire': '🔥', 'viral': '🔥', 'trending': '🔥', 'lit': '🔥', 'epic': '🔥', 'insane': '🔥', 'burn': '🔥', 'burning': '🔥', 'hot': '🔥', 'heat': '🔥', 'passion': '🔥',
    'crazy': '🔥', 'awesome': '🔥', 'amazing': '🔥', 'incredible': '🔥', 'wild': '🔥', 'massive': '💥', 'huge': '💥', 'big': '💥', 'explode': '💥', 'boom': '💥', 'impact': '💥',
    'aag': '🔥', 'zabardast': '🔥', 'shandar': '🔥', 'kamaal': '🔥', 'kamal': '🔥', 'behtareen': '🔥', 'bara': '💥',
    'آگ': '🔥', 'زبردست': '🔥', 'شاندار': '🔥', 'کمال': '🔥', 'بہترین': '🔥', 'وائرل': '🔥', 'بڑا': '💥',
    'cold': '❄️', 'ice': '❄️', 'freeze': '❄️', 'frozen': '❄️', 'winter': '❄️', 'snow': '❄️', 'thanda': '❄️', 'sardi': '❄️', 'سردی': '❄️', 'برف': '❄️',
    // Money / Rich / Business / Cash / Shopping
    'money': '💰', 'cash': '💰', 'dollar': '💰', 'dollars': '💰', 'rich': '💰', 'wealth': '💰', 'gold': '🪙', 'silver': '🪙', 'cost': '💰', 'pay': '💳', 'paid': '💳', 'payment': '💳', 'bill': '🧾', 'tax': '🧾',
    'million': '💰', 'billion': '💰', 'profit': '📈', 'income': '💰', 'salary': '💰', 'earn': '💰', 'earning': '💰', 'earnings': '💰', 'budget': '💰',
    'business': '💼', 'work': '💼', 'working': '💼', 'job': '💼', 'career': '💼', 'office': '💼', 'company': '🏢', 'client': '💼', 'project': '💼', 'kaam': '💼', 'کام': '💼', 'نوکری': '💼',
    'invest': '📈', 'investment': '📈', 'chart': '📈', 'stats': '📊', 'data': '📊', 'market': '📈', 'stock': '📈', 'bank': '🏦', 'price': '💰', 'buy': '🛒', 'sell': '🛒', 'shop': '🛒', 'store': '🛒', 'free': '🆓',
    'paisa': '💰', 'paise': '💰', 'rupay': '💰', 'rupiya': '💰', 'daulat': '💰', 'ameer': '💰', 'munafa': '📈', 'karobar': '💼', 'tankhwah': '💰', 'crore': '💰', 'lakh': '💰',
    'پیسہ': '💰', 'پیسے': '💰', 'روپے': '💰', 'ڈالر': '💰', 'دولت': '💰', 'امیر': '💰', 'منافع': '📈', 'کاروبار': '💼', 'تنخواہ': '💰', 'کروڑ': '💰', 'لاکھ': '💰', 'بینک': '🏦',
    // King / Crown / Champion / Success / Best / Star
    'king': '👑', 'queen': '👑', 'royal': '👑', 'boss': '👑', 'legend': '👑', 'hero': '🦸', 'leader': '👑', 'badshah': '👑', 'بادشاہ': '👑', 'ملکہ': '👑',
    'win': '🏆', 'winner': '🏆', 'winning': '🏆', 'won': '🏆', 'victory': '🏆', 'champion': '🏆', 'trophy': '🏆', 'success': '🏆', 'successful': '🏆', 'achieve': '🏆', 'award': '🏆', 'prize': '🏆',
    'jeet': '🏆', 'jeetna': '🏆', 'kamyab': '🏆', 'kamyabi': '🏆', 'fatah': '🏆', 'inaam': '🏆',
    'جیت': '🏆', 'جیتنا': '🏆', 'کامیاب': '🏆', 'کامیابی': '🏆', 'فتح': '🏆', 'انعام': '🏆',
    'best': '⭐', 'great': '⭐', 'top': '🔝', 'super': '⭐', 'good': '👍', 'better': '⬆️', 'upgrade': '⬆️', 'level': '📊', 'achha': '👍', 'behtar': '⬆️', 'اچھا': '👍', 'بہتر': '⬆️',
    // Brain / Mind / Psychology / Idea / Question / Learning
    'brain': '🧠', 'mind': '🧠', 'mindset': '🧠', 'psychology': '🧠', 'psychological': '🧠', 'memory': '🧠', 'remember': '🧠', 'forget': '🧠', 'know': '🧠', 'knowledge': '🧠', 'understand': '🧠', 'realize': '🧠',
    'mental': '🧠', 'think': '🤔', 'thinking': '🤔', 'thought': '💭', 'thoughts': '💭', 'wonder': '🤔', 'question': '❓', 'why': '🤔', 'how': '🤔', 'what': '🤔', 'smart': '🧠', 'genius': '🧠', 'wise': '🧠',
    'dimagh': '🧠', 'zehan': '🧠', 'soch': '🤔', 'aqal': '🧠', 'nafsiyaat': '🧠', 'yaad': '🧠', 'samajh': '🧠', 'sawal': '❓',
    'دماغ': '🧠', 'ذہن': '🧠', 'سوچ': '🤔', 'عقل': '🧠', 'نفسیات': '🧠', 'یاد': '🧠', 'سمجھ': '🧠', 'سوال': '❓',
    'idea': '💡', 'ideas': '💡', 'tip': '💡', 'tips': '💡', 'trick': '💡', 'tricks': '💡', 'hack': '💡', 'solution': '💡', 'answer': '💡', 'reason': '💡', 'fact': '📌', 'truth': '🎯', 'real': '💯', 'important': '📌', 'key': '🔑',
    'آئیڈیا': '💡', 'مشورہ': '💡', 'حل': '💡', 'طریقہ': '💡', 'حقیقت': '🎯', 'سچ': '🎯', 'اہم': '📌', 'جواب': '💡',
    // Shock / Fear / Horror / Mystery / Detective / Crime / Secret
    'shock': '😱', 'shocked': '😱', 'shocking': '😱', 'scary': '😱', 'horror': '😱', 'fear': '😱', 'afraid': '😱', 'scared': '😱', 'terrifying': '😱', 'ghost': '👻', 'creepy': '👻', 'haunted': '👻', 'dark': '🌑', 'shadow': '🌑',
    'wow': '🤯', 'unbelievable': '🤯', 'mindblown': '🤯', 'suddenly': '⚡', 'unexpected': '😮', 'surprised': '😮', 'omg': '😱',
    'dar': '😱', 'khauf': '😱', 'hairan': '😮', 'hairat': '😮', 'achanak': '⚡',
    'ڈر': '😱', 'خوف': '😱', 'حیران': '😮', 'حیرت': '😮', 'خوفناک': '😱', 'اچانک': '⚡', 'اندھیرا': '🌑',
    'secret': '🤫', 'secrets': '🤫', 'hidden': '🤫', 'quiet': '🤫', 'silent': '🤫', 'silence': '🤫', 'whisper': '🤫', 'raaz': '🤫', 'راز': '🤫', 'khufiya': '🤫', 'خفیہ': '🤫', 'خاموش': '🤫',
    'mystery': '🕵️', 'detective': '🕵️', 'investigate': '🕵️', 'case': '🗂️', 'crime': '🚨', 'murder': '🚨', 'killer': '🚨', 'police': '🚓', 'officer': '👮', 'cop': '👮', 'arrest': '🚓', 'prison': '⛓️', 'jail': '⛓️',
    'suspect': '🕵️', 'clue': '🔍', 'evidence': '🔍', 'proof': '🔍', 'search': '🔍', 'find': '🔎', 'found': '🔎', 'discover': '🔎', 'check': '🔎', 'inspect': '🔍',
    'پولیس': '🚓', 'جرم': '🚨', 'قتل': '🚨', 'تفتیش': '🕵️', 'ثبوت': '🔍', 'جاسوس': '🕵️', 'تلاش': '🔎',
    // Warning / Danger / Mistake / Stop / Bad / No
    'warning': '⚠️', 'danger': '⚠️', 'dangerous': '⚠️', 'alert': '⚠️', 'risk': '⚠️', 'mistake': '⚠️', 'mistakes': '⚠️', 'error': '⚠️', 'bug': '🐛', 'crash': '💥', 'fail': '❌', 'failed': '❌', 'wrong': '❌', 'bad': '❌', 'worst': '❌', 'lie': '🤥', 'fake': '🚫', 'scam': '🚫',
    'khatra': '⚠️', 'khatarnak': '⚠️', 'ghalti': '⚠️', 'masla': '⚠️', 'problem': '⚠️', 'issue': '⚠️', 'ghalat': '❌', 'jhoot': '🤥',
    'خطرہ': '⚠️', 'خطرناک': '⚠️', 'غلطی': '⚠️', 'مسئلہ': '⚠️', 'خبردار': '⚠️', 'غلط': '❌', 'جھوٹ': '🤥',
    'stop': '🛑', 'never': '🚫', 'ban': '🚫', 'block': '🚫', 'blocked': '🚫', 'avoid': '🚫', 'quit': '🛑', 'ruk': '🛑', 'ruko': '🛑', 'رکو': '🛑', 'بند': '🛑',
    // Sad / Cry / Pain / Tears / Death / Health
    'sad': '😢', 'cry': '😢', 'crying': '😢', 'cried': '😢', 'tears': '😢', 'pain': '😢', 'hurt': '😢', 'suffer': '😢', 'depressed': '😢', 'depression': '😢', 'lonely': '😢', 'alone': '😢', 'sorry': '😔', 'miss': '😔', 'lost': '😔', 'lose': '😔',
    'dead': '💀', 'death': '💀', 'die': '💀', 'died': '💀', 'grave': '🪦', 'blood': '🩸', 'wound': '🩹', 'sick': '🤒', 'hospital': '🏥', 'doctor': '🩺', 'medicine': '💊', 'health': '💚', 'sober': '💪', 'addiction': '⛓️', 'alcohol': '🚫',
    'udaas': '😢', 'dukh': '😢', 'dard': '😢', 'gham': '😢', 'rona': '😢', 'roya': '😢', 'aansu': '😢', 'afsos': '😔', 'tanha': '😢', 'maut': '💀', 'sehat': '💚',
    'اداس': '😢', 'دکھ': '😢', 'درد': '😢', 'غم': '😢', 'رونا': '😢', 'آنسو': '😢', 'افسوس': '😔', 'تنہا': '😢', 'موت': '💀', 'صحت': '💚', 'ڈاکٹر': '🩺', 'ہسپتال': '🏥',
    // Angry / Rage / Fight / War / Shield / Protect
    'angry': '😡', 'anger': '😡', 'mad': '😡', 'rage': '😡', 'furious': '😡', 'hate': '😡', 'fight': '🥊', 'fighting': '🥊', 'punch': '🥊', 'hit': '💥', 'war': '⚔️', 'battle': '⚔️', 'attack': '⚔️', 'enemy': '😡', 'gun': '🔫', 'weapon': '⚔️',
    'protect': '🛡️', 'safe': '🛡️', 'safety': '🛡️', 'security': '🔒', 'lock': '🔒', 'locked': '🔒', 'unlock': '🔓', 'open': '🔓', 'door': '🚪', 'room': '🚪',
    'ghussa': '😡', 'nafrat': '😡', 'larai': '🥊', 'jang': '⚔️', 'dushman': '😡', 'mehfooz': '🛡️', 'darwaza': '🚪',
    'غصہ': '😡', 'نفرت': '😡', 'لڑائی': '🥊', 'جنگ': '⚔️', 'دشمن': '😡', 'محفوظ': '🛡️', 'دروازہ': '🚪',
    // Video / YouTube / Music / Camera / Subscribe / Talking / Story
    'video': '🎬', 'videos': '🎬', 'movie': '🎬', 'film': '🎬', 'scene': '🎬', 'cinema': '🎬', 'camera': '📸', 'photo': '📸', 'picture': '🖼️', 'image': '🖼️', 'youtube': '📺', 'channel': '📺', 'screen': '🖥️', 'watch': '👀',
    'ویڈیو': '🎬', 'فلم': '🎬', 'کیمرہ': '📸', 'تصویر': '📸', 'یوٹیوب': '📺', 'چینل': '📺',
    'music': '🎵', 'song': '🎵', 'songs': '🎵', 'sing': '🎤', 'audio': '🎧', 'sound': '🔊', 'noise': '🔊', 'voice': '🎙️', 'podcast': '🎙️', 'mic': '🎙️', 'radio': '📻',
    'gaana': '🎵', 'moseeqi': '🎵', 'aawaz': '🔊', 'گانا': '🎵', 'موسیقی': '🎵', 'آواز': '🔊', 'میوزک': '🎵',
    'talk': '🗣️', 'talking': '🗣️', 'speak': '🗣️', 'speaking': '🗣️', 'spoke': '🗣️', 'say': '🗣️', 'said': '🗣️', 'saying': '🗣️', 'tell': '🗣️', 'told': '🗣️', 'ask': '🗣️', 'asked': '🗣️', 'call': '📞', 'called': '📞', 'message': '💬', 'text': '💬', 'chat': '💬', 'word': '💬', 'words': '💬',
    'baat': '🗣️', 'bol': '🗣️', 'bola': '🗣️', 'bata': '🗣️', 'batao': '🗣️', 'kaha': '🗣️', 'بات': '🗣️', 'بولا': '🗣️', 'بتایا': '🗣️', 'کہا': '🗣️',
    'story': '📖', 'stories': '📖', 'tale': '📖', 'chapter': '📖', 'history': '📜', 'letter': '✉️', 'note': '📝', 'write': '✍️', 'written': '✍️', 'wrote': '✍️', 'read': '📖', 'reading': '📖', 'script': '📝',
    'kahani': '📖', 'qissa': '📖', 'likh': '✍️', 'parh': '📖', 'کہانی': '📖', 'قصہ': '📖', 'لکھا': '✍️', 'پڑھا': '📖',
    'subscribe': '🔔', 'bell': '🔔', 'notification': '🔔', 'سبسکرائب': '🔔', 'بیل': '🔔',
    'like': '👍', 'thumbs': '👍', 'لائک': '👍', 'comment': '💬', 'comments': '💬', 'کمنٹ': '💬', 'share': '🔁', 'شیئر': '🔁',
    // Tech / Phone / Laptop / AI / Tools / Edit / Rocket / Speed / Target
    'phone': '📱', 'mobile': '📱', 'iphone': '📱', 'android': '📱', 'whatsapp': '📱', 'app': '📱', 'click': '👆', 'tap': '👆', 'button': '🔘',
    'موبائل': '📱', 'فون': '📱', 'ایپ': '📱',
    'computer': '💻', 'laptop': '💻', 'macbook': '💻', 'pc': '💻', 'software': '💻', 'code': '💻', 'coding': '💻', 'website': '🌐', 'internet': '🌐', 'online': '🌐', 'link': '🔗', 'download': '⬇️', 'upload': '⬆️', 'save': '💾', 'export': '📤', 'file': '📁', 'folder': '📁',
    'کمپیوٹر': '💻', 'لیپ': '💻', 'سافٹویئر': '💻', 'انٹرنیٹ': '🌐', 'ویب': '🌐', 'فائل': '📁',
    'tool': '🛠️', 'tools': '🛠️', 'build': '🛠️', 'create': '✨', 'make': '🛠️', 'fix': '🔧', 'repair': '🔧', 'settings': '⚙️', 'system': '⚙️', 'engine': '⚙️', 'edit': '✂️', 'cut': '✂️', 'split': '✂️', 'trim': '✂️', 'design': '🎨', 'color': '🎨', 'art': '🎨', 'paint': '🎨', 'style': '✨',
    'ai': '🤖', 'robot': '🤖', 'gemini': '✨', 'magic': '✨', 'spark': '✨', 'special': '✨', 'new': '🆕', 'fresh': '✨', 'clean': '✨', 'جادو': '✨', 'روبوٹ': '🤖', 'نیا': '🆕',
    'rocket': '🚀', 'launch': '🚀', 'start': '🚀', 'begin': '🚀', 'boost': '🚀', 'growth': '🚀', 'grow': '🌱', 'life': '🌱', 'live': '🌱', 'living': '🌱', 'zindagi': '🌱', 'زندگی': '🌱', 'شروع': '🚀', 'shuru': '🚀',
    'fast': '⚡', 'quick': '⚡', 'speed': '⚡', 'power': '⚡', 'energy': '⚡', 'electric': '⚡', 'flash': '⚡', 'instant': '⚡',
    'tez': '⚡', 'jaldi': '⚡', 'taqat': '💪', 'strong': '💪', 'powerful': '💪', 'strength': '💪', 'gym': '💪', 'fitness': '💪', 'workout': '💪', 'effort': '💪', 'hard': '💪', 'try': '💪',
    'تیز': '⚡', 'جلدی': '⚡', 'طاقت': '💪', 'مضبوط': '💪', 'محنت': '💪', 'ورزش': '💪', 'کوشش': '💪',
    'target': '🎯', 'goal': '🎯', 'goals': '🎯', 'focus': '🎯', 'point': '🎯', 'exact': '🎯', 'exactly': '🎯', 'plan': '🧭', 'strategy': '🧭', 'decide': '🧭', 'choice': '🧭', 'way': '🧭', 'path': '🧭', 'direction': '🧭',
    'ہدف': '🎯', 'مقصد': '🎯', 'راستہ': '🧭', 'فیصلہ': '🧭', 'rasta': '🧭', 'faisla': '🧭',
    // Movement / Action / Change / Finish
    'walk': '🚶', 'walking': '🚶', 'step': '👣', 'steps': '👣', 'run': '🏃', 'running': '🏃', 'ran': '🏃', 'chase': '🏃', 'escape': '🏃', 'leave': '🚶', 'left': '🚶', 'go': '➡️', 'move': '➡️', 'moving': '➡️', 'turn': '🔄', 'change': '🔄', 'changed': '🔄', 'switch': '🔄', 'repeat': '🔁', 'again': '🔁', 'back': '↩️', 'return': '↩️',
    'end': '🏁', 'finish': '🏁', 'finished': '🏁', 'final': '🏁', 'finally': '🎉', 'last': '🏁', 'complete': '✅', 'completed': '✅', 'khatam': '🏁', 'ختم': '🏁', 'آخری': '🏁',
    // Time / Clock / Calendar
    'time': '⏰', 'clock': '⏰', 'wait': '⏳', 'waiting': '⏳', 'hour': '⏰', 'hours': '⏰', 'minute': '⏰', 'minutes': '⏰', 'second': '⏱️', 'seconds': '⏱️', 'moment': '⏱️', 'deadline': '⏰', 'late': '⏰', 'early': '⏰', 'forever': '♾️', 'always': '♾️',
    'day': '📅', 'days': '📅', 'today': '📅', 'tomorrow': '📅', 'yesterday': '📅', 'week': '📅', 'month': '📅', 'year': '📅', 'years': '📅', 'date': '📅', 'future': '🔮', 'past': '🕰️',
    'waqt': '⏰', 'intezaar': '⏳', 'ghanta': '⏰', 'der': '⏰', 'din': '📅', 'saal': '📅', 'aaj': '📅', 'kal': '📅',
    'وقت': '⏰', 'انتظار': '⏳', 'گھنٹہ': '⏰', 'دیر': '⏰', 'دن': '📅', 'سال': '📅', 'آج': '📅', 'کل': '📅',
    // Food / Drinks / Water
    'tea': '☕', 'coffee': '☕', 'chai': '☕', 'چائے': '☕',
    'food': '🍽️', 'eat': '🍽️', 'eating': '🍽️', 'ate': '🍽️', 'hungry': '🍽️', 'dinner': '🍽️', 'lunch': '🍽️', 'breakfast': '🍳', 'cook': '🍳', 'kitchen': '🍳', 'biryani': '🍛', 'pizza': '🍕', 'burger': '🍔', 'cake': '🎂', 'bread': '🍞',
    'khana': '🍽️', 'roti': '🍽️', 'bhook': '🍽️', 'کھانا': '🍽️', 'روٹی': '🍽️', 'بریانی': '🍛', 'بھوک': '🍽️',
    'water': '💧', 'drink': '🥤', 'ocean': '🌊', 'sea': '🌊', 'river': '🌊', 'paani': '💧', 'پانی': '💧', 'سمندر': '🌊', 'دریا': '🌊',
    // Nature / Weather / Sky / Animals
    'sun': '☀️', 'morning': '☀️', 'summer': '☀️', 'light': '☀️', 'bright': '☀️', 'shine': '✨', 'sooraj': '☀️', 'subah': '☀️', 'dhoop': '☀️', 'garmi': '☀️', 'roshni': '☀️',
    'سورج': '☀️', 'صبح': '☀️', 'دھوپ': '☀️', 'گرمی': '☀️', 'روشنی': '☀️',
    'moon': '🌙', 'night': '🌙', 'midnight': '🌙', 'evening': '🌆', 'sleep': '😴', 'sleeping': '😴', 'asleep': '😴', 'tired': '😴', 'dream': '💭', 'chaand': '🌙', 'raat': '🌙', 'neend': '😴', 'khwab': '💭',
    'چاند': '🌙', 'رات': '🌙', 'نیند': '😴', 'خواب': '💭',
    'rain': '🌧️', 'storm': '⛈️', 'wind': '💨', 'sky': '🌌', 'cloud': '☁️', 'mountain': '⛰️', 'forest': '🌲', 'tree': '🌳', 'nature': '🌿', 'baarish': '🌧️', 'toofan': '⛈️', 'بارش': '🌧️', 'طوفان': '⛈️',
    'star': '⭐', 'stars': '⭐', 'taare': '⭐', 'ستارے': '⭐', 'flower': '🌸', 'phool': '🌸', 'پھول': '🌸',
    'dog': '🐶', 'cat': '🐱', 'bird': '🐦', 'lion': '🦁', 'wolf': '🐺', 'horse': '🐴', 'snake': '🐍', 'fish': '🐟', 'animal': '🐾',
    // Travel / Home / Clothes / Faith / Education / Gift / Sports
    'car': '🚗', 'drive': '🚗', 'driving': '🚗', 'truck': '🚚', 'bus': '🚌', 'train': '🚆', 'bike': '🏍️', 'gaari': '🚗', 'گاڑی': '🚗',
    'plane': '✈️', 'flight': '✈️', 'fly': '✈️', 'flying': '✈️', 'travel': '✈️', 'trip': '✈️', 'journey': '✈️', 'airport': '✈️', 'safar': '✈️', 'jahaaz': '✈️', 'سفر': '✈️', 'جہاز': '✈️',
    'home': '🏠', 'house': '🏠', 'building': '🏢', 'hotel': '🏨', 'family': '👨‍👩‍👧‍👦', 'ghar': '🏠', 'گھر': '🏠', 'خاندان': '👨‍👩‍👧‍👦',
    'jacket': '🧥', 'coat': '🧥', 'suit': '🤵', 'shirt': '👕', 'dress': '👗', 'clothes': '👕', 'fashion': '✨', 'leather': '🧥', 'shoes': '👟', 'ring': '💍', 'wedding': '💍', 'married': '💍', 'shaadi': '💍', 'شادی': '💍',
    'pakistan': '🇵🇰', 'lahore': '🇵🇰', 'karachi': '🇵🇰', 'islamabad': '🇵🇰', 'پاکستان': '🇵🇰', 'لاہور': '🇵🇰', 'کراچی': '🇵🇰',
    'america': '🇺🇸', 'usa': '🇺🇸', 'uk': '🇬🇧', 'london': '🇬🇧', 'canada': '🇨🇦', 'australia': '🇦🇺', 'italy': '🇮🇹', 'france': '🇫🇷', 'germany': '🇩🇪', 'poland': '🇵🇱',
    'allah': '🤲', 'god': '🤲', 'pray': '🤲', 'prayer': '🤲', 'bless': '🙏', 'blessed': '🙏', 'faith': '🤲', 'dua': '🤲', 'namaz': '🤲', 'masjid': '🕌', 'mosque': '🕌', 'church': '⛪',
    'quran': '📖', 'ramzan': '🌙', 'eid': '🌙', 'inshaallah': '🤲', 'mashaallah': '✨', 'alhamdulillah': '🤲',
    'اللہ': '🤲', 'خدا': '🤲', 'دعا': '🤲', 'نماز': '🤲', 'مسجد': '🕌', 'قرآن': '📖', 'رمضان': '🌙', 'عید': '🌙', 'انشاءاللہ': '🤲', 'الحمدللہ': '🤲',
    'book': '📚', 'books': '📚', 'study': '📚', 'learn': '🎓', 'learning': '🎓', 'teach': '👨‍🏫', 'teacher': '👨‍🏫', 'student': '🎓', 'school': '🏫', 'college': '🎓', 'university': '🎓', 'exam': '📝', 'test': '📝',
    'kitaab': '📚', 'taleem': '📚', 'imtehan': '📝', 'کتاب': '📚', 'تعلیم': '📚', 'امتحان': '📝', 'اسکول': '🏫',
    'gift': '🎁', 'surprise': '🎁', 'birthday': '🎂', 'party': '🎉', 'celebrate': '🎉', 'congrats': '🎉', 'mubarak': '🎉',
    'tohfa': '🎁', 'saalgirah': '🎂', 'تحفہ': '🎁', 'سالگرہ': '🎂', 'مبارک': '🎉',
    'game': '🎮', 'gaming': '🎮', 'play': '🎮', 'sport': '⚽', 'football': '⚽', 'cricket': '🏏', 'match': '🏆', 'score': '🎯',
    // Eyes / Ears / Hands / Check / 100 / Greetings / Numbers
    'look': '👀', 'looking': '👀', 'looked': '👀', 'see': '👀', 'saw': '👀', 'seen': '👀', 'eyes': '👀', 'eye': '👀', 'notice': '👀', 'stare': '👀', 'show': '👉', 'shown': '👉',
    'dekh': '👀', 'dekho': '👀', 'dekha': '👀', 'aankh': '👀', 'دیکھ': '👀', 'دیکھو': '👀', 'دیکھا': '👀', 'آنکھ': '👀',
    'listen': '👂', 'hear': '👂', 'heard': '👂', 'suno': '👂', 'suna': '👂', 'سنو': '👂', 'سنا': '👂',
    'hand': '✋', 'hands': '🙌', 'clap': '👏', 'bravo': '👏', 'here': '👇', 'below': '👇', 'above': '👆', 'next': '➡️', 'first': '1️⃣', 'third': '3️⃣', 'one': '1️⃣', 'two': '2️⃣', 'three': '3️⃣', 'number': '🔢',
    'perfect': '💯', '100%': '💯', 'hundred': '💯', 'definitely': '💯', 'absolutely': '💯', 'totally': '💯', 'actually': '💡', 'literally': '💯', 'bilkul': '💯', 'پرفیکٹ': '💯', 'بالکل': '💯', 'ضرور': '💯', 'zaroor': '💯',
    'thanks': '🙏', 'thank': '🙏', 'please': '🙏', 'grateful': '🙏', 'shukriya': '🙏', 'meherbani': '🙏', 'شکریہ': '🙏', 'مہربانی': '🙏', 'مننه': '🙏',
    'hello': '👋', 'hi': '👋', 'hey': '👋', 'welcome': '👋', 'bye': '👋', 'goodbye': '👋', 'salam': '👋', 'assalam': '👋', 'سلام': '👋', 'السلام': '👋',
    'done': '✅', 'ready': '✅', 'correct': '✅', 'right': '✅', 'yes': '✅', 'yeah': '✅', 'true': '✅', 'sure': '✅', 'sahi': '✅', 'صحیح': '✅', 'ہاں': '✅', 'haan': '✅', 'theek': '✅', 'ٹھیک': '✅',
  };

  /// Smart English/Urdu suffix stemmer so plurals & verb tenses ALWAYS hit _contextEmojiKeywords
  static String? _lookupContextEmoji(String tok) {
    final direct = _contextEmojiKeywords[tok];
    if (direct != null) return direct;
    if (tok.length >= 4) {
      if (tok.endsWith('ies') && tok.length >= 5) {
        final hit = _contextEmojiKeywords['${tok.substring(0, tok.length - 3)}y'];
        if (hit != null) return hit;
      }
      if (tok.endsWith('ing') && tok.length >= 6) {
        final stem = tok.substring(0, tok.length - 3);
        final hit = _contextEmojiKeywords[stem] ??
            _contextEmojiKeywords['${stem}e'] ??
            (stem.length >= 3 && stem[stem.length - 1] == stem[stem.length - 2]
                ? _contextEmojiKeywords[stem.substring(0, stem.length - 1)]
                : null);
        if (hit != null) return hit;
      }
      if (tok.endsWith('ed') && tok.length >= 5) {
        final stem = tok.substring(0, tok.length - 2);
        final hit = _contextEmojiKeywords[stem] ??
            _contextEmojiKeywords['${stem}e'] ??
            _contextEmojiKeywords[tok.substring(0, tok.length - 1)];
        if (hit != null) return hit;
      }
      if (tok.endsWith('es') && tok.length >= 5) {
        final hit = _contextEmojiKeywords[tok.substring(0, tok.length - 2)];
        if (hit != null) return hit;
      }
      if (tok.endsWith('s') && !tok.endsWith('ss')) {
        final hit = _contextEmojiKeywords[tok.substring(0, tok.length - 1)];
        if (hit != null) return hit;
      }
      if (tok.endsWith('ly') && tok.length >= 5) {
        final hit = _contextEmojiKeywords[tok.substring(0, tok.length - 2)];
        if (hit != null) return hit;
      }
      if (tok.endsWith('er') && tok.length >= 5) {
        final hit = _contextEmojiKeywords[tok.substring(0, tok.length - 2)] ??
            _contextEmojiKeywords[tok.substring(0, tok.length - 1)];
        if (hit != null) return hit;
      }
    }
    return null;
  }

  static String emojiDensityLabel(String density) {
    switch (density) {
      case 'low':
        return 'Low';
      case 'medium':
        return 'Medium';
      case 'every':
      default:
        return 'Every Line';
    }
  }

  static String _buildEmojiDensityRuleLine(String density) {
    switch (density) {
      case 'low':
        return '- AUTO EMOJIS (LOW DENSITY — ~25-35% of lines): Add 1 context-matched emoji ONLY on the strongest emotional or topic-highlight lines (about 1 out of every 3 lines). Leave normal/neutral lines WITHOUT emojis. NEVER put >1 emoji on a line and NEVER repeat back-to-back.\n';
      case 'medium':
        return '- AUTO EMOJIS (MEDIUM DENSITY — ~55-70% of lines): Add 1 natural, context-matched emoji on meaningful/expressive lines (roughly 6 out of every 10 lines), skipping short filler/connector lines. NEVER put >1 emoji on a line and NEVER repeat back-to-back.\n';
      case 'every':
      default:
        return '- AUTO EMOJIS (EVERY LINE — 90-100% of lines): Add EXACTLY 1 expressive, context-matched emoji to EVERY SINGLE LINE based on the spoken word, action, emotion, or vibe (e.g. 🌍, 😂, 🔥, ❤️, 💰, 💡, 🎬, 😱, 👑, 🧠, 👉, ✨, 👀, 🗣️, ⚡, 🎯, 📌, 🙌, 😮, 🤔, 💯). NEVER put more than 1 emoji per line and NEVER repeat the exact same emoji on two consecutive lines.\n';
    }
  }

  static String _buildEmojiDensityPromptBlock(String density) {
    final label = emojiDensityLabel(density).toUpperCase();
    return '\nAUTO EMOJIS (KALAKAR.IO STYLE — $label MODE):\n'
        '${_buildEmojiDensityRuleLine(density)}'
        '- Place the emoji cleanly at the end of the line (or right next to the key word).\n';
  }

  /// Adds 1 context-relevant emoji to a single caption line respecting [density] ('low', 'medium', 'every').
  /// - 'low': Strong direct keyword matches only (no generic fallbacks)
  /// - 'medium': Direct keyword matches + strong punctuation/question/negation/number cues
  /// - 'every': 600+ keywords + stemming + tone/vibe & storytelling beats (~1 emoji per line!)
  static String applySmartEmojisToLine(
    String input, {
    String? avoidEmoji,
    String? density,
    int lineIndex = 0,
  }) {
    final effDensity = density ?? autoEmojiDensity;
    final trimmed = input.trim();
    if (trimmed.isEmpty || hasAnyEmoji(trimmed)) return input;

    final tokens = trimmed
        .toLowerCase()
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
        .replaceAll('ي', 'ی')
        .replaceAll('ك', 'ک')
        .replaceAll('ه', 'ہ')
        .split(RegExp(r'''[\s\.,!?;:\-\(\)\[\]\{\}،۔؟«»"'`]+'''))
        .where((t) => t.isNotEmpty)
        .toList();

    if (tokens.isEmpty) return input;

    String? bestEmoji;
    String? fallbackEmoji;

    for (final tok in tokens) {
      final hit = _lookupContextEmoji(tok);
      if (hit != null) {
        if (hit != avoidEmoji) {
          bestEmoji = hit;
          break;
        }
        fallbackEmoji ??= hit;
      }
    }

    // Tone & sentence-pattern matching when no direct noun/verb keyword matched
    if (bestEmoji == null && effDensity != 'low') {
      final lower = trimmed.toLowerCase();
      String? pickFrom(List<String> pool) {
        for (int k = 0; k < pool.length; k++) {
          final cand = pool[(lineIndex + k) % pool.length];
          if (cand != avoidEmoji) return cand;
        }
        return pool.first;
      }

      if (trimmed.endsWith('?') ||
          trimmed.endsWith('؟') ||
          tokens.any((t) => const {
                'what', 'why', 'how', 'when', 'where', 'who', 'which',
                'kya', 'kyun', 'kaise', 'kab', 'kahan', 'kaun',
                'کیا', 'کیوں', 'کیسے', 'کب', 'کہاں', 'کون',
              }.contains(t))) {
        bestEmoji = pickFrom(const ['🤔', '❓', '🧐']);
      } else if (trimmed.endsWith('!')) {
        bestEmoji = pickFrom(const ['🔥', '⚡', '😮', '✨']);
      } else if (tokens.any((t) => const {
            'no', 'not', 'never', 'nothing', 'none', 'without',
            'dont', "don't", 'cant', "can't", 'wont', "won't", 'didnt', "didn't",
            'nahi', 'nahin', 'na', 'mat', 'نہیں', 'مت',
          }.contains(t))) {
        bestEmoji = pickFrom(const ['🚫', '❌', '🙅']);
      } else if (RegExp(r'\d').hasMatch(trimmed)) {
        bestEmoji = pickFrom(const ['🔢', '📌', '⚡']);
      } else if (effDensity == 'every' &&
          tokens.any((t) => const {
                'but', 'however', 'actually', 'wait', 'except', 'although',
                'lekin', 'magar', 'phir', 'لیکن', 'مگر', 'پھر',
              }.contains(t))) {
        bestEmoji = pickFrom(const ['👀', '⚡', '😮', '👉']);
      } else if (effDensity == 'every' &&
          tokens.any((t) => const {
                'very', 'really', 'so', 'more', 'most', 'every', 'all', 'only', 'just',
                'bohot', 'bahut', 'zyada', 'sirf', 'sab', 'بہت', 'زیادہ', 'صرف', 'سب',
              }.contains(t))) {
        bestEmoji = pickFrom(const ['✨', '💯', '🔥', '⭐']);
      } else if (effDensity == 'every' && tokens.length >= 2) {
        // Conversational / storytelling expressive beat so ~1 emoji appears per line
        if (lower.startsWith('i ') ||
            lower.startsWith("i'") ||
            lower.startsWith('we ') ||
            lower.startsWith('you ') ||
            tokens.any((t) => const {
                  'main', 'hum', 'aap', 'tum', 'میں', 'ہم', 'آپ', 'تم',
                }.contains(t))) {
          bestEmoji = pickFrom(const ['🗣️', '👉', '✨', '👀', '🙌', '📌']);
        } else {
          bestEmoji = pickFrom(const ['👉', '✨', '📌', '👀', '⚡', '💬']);
        }
      }
    }

    final chosen = bestEmoji ?? (effDensity == 'every' ? fallbackEmoji : null);
    if (chosen == null) return input;
    return '$trimmed $chosen';
  }

  /// Applies context-matched emojis across a list of CaptionItems honoring [density] ('low', 'medium', 'every')
  static int applySmartEmojisToCaptions(
    List<CaptionItem> captions, {
    String? density,
  }) {
    final effDensity = density ?? autoEmojiDensity;
    int added = 0;
    String? lastEmoji;
    int lastEmojiIdx = -10;

    for (int i = 0; i < captions.length; i++) {
      final cap = captions[i];
      final before = cap.text;
      if (hasAnyEmoji(before)) {
        lastEmoji = _extractLastEmoji(before);
        lastEmojiIdx = i;
        continue;
      }

      // Enforce natural spacing for 'low' (~1 per 3 lines) and gentle pacing for 'medium' (~55-70%)
      if (effDensity == 'low' && (i - lastEmojiIdx) < 3) {
        continue;
      }
      if (effDensity == 'medium' && (i - lastEmojiIdx) == 1 && i % 3 == 1) {
        continue;
      }

      final after = applySmartEmojisToLine(
        before,
        avoidEmoji: lastEmoji,
        density: effDensity,
        lineIndex: i,
      );
      if (after != before) {
        cap.text = after;
        lastEmoji = _extractLastEmoji(after);
        lastEmojiIdx = i;
        added++;
      }
    }
    return added;
  }

  /// 1-Click Smart Context Emojis for existing captions (C1/C2/C3):
  /// Uses Gemini AI for deep sentence understanding when API key is configured,
  /// otherwise runs our instant 240+ keyword Multilingual Offline Context Emoji Engine!
  static Future<({List<CaptionItem> captions, String report, bool success})>
      addSmartEmojisToExistingCaptions(
    List<CaptionItem> existingCaptions, {
    required String languageCode,
    String? density,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    if (existingCaptions.isEmpty) {
      return (
        captions: existingCaptions,
        report: 'No captions available.',
        success: false,
      );
    }

    final effDensity = density ?? autoEmojiDensity;
    final densityTag = emojiDensityLabel(effDensity);
    final key = geminiApiKey.trim();
    final useGemini = enableGeminiProofread && key.isNotEmpty;

    if (useGemini) {
      final langLabel = supportedLanguages[languageCode] ?? languageCode;
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
      _activeHttpClient = client;
      // Strip previous emojis cleanly first so switching Every Line -> Low/Medium refreshes accurately!
      final updated = existingCaptions.map((c) {
        final copy = c.copy();
        copy.text = stripEmojisFromLine(copy.text);
        return copy;
      }).toList();
      const batchSize = 20;
      final totalBatches = (updated.length / batchSize).ceil();
      int geminiEnhanced = 0;
      String usedModel = _lastWorkingGeminiModel ?? 'gemini';
      final skippedModels = <String>{};

      try {
        final offlineErr = await _ensureGeminiOnline(maxAttempts: 2);
        if (offlineErr == null) {
          final discoveredModels = await _resolveGeminiModels(client, key);
          for (int i = 0; i < updated.length; i += batchSize) {
            if (_cancelRequested) {
              return (
                captions: existingCaptions,
                report: 'Cancelled by user.',
                success: false,
              );
            }
            final batchNum = (i ~/ batchSize) + 1;
            final end = (i + batchSize).clamp(0, updated.length);
            final batch = updated.sublist(i, end);
            onProgress?.call(
              'Gemini Smart Emojis [$densityTag] ($batchNum/$totalBatches)...',
              (i / updated.length).clamp(0.08, 0.92),
            );

            final numbered = [
              for (int k = 0; k < batch.length; k++)
                '${k + 1}: ${batch[k].text.replaceAll('\n', ' ')}'
            ].join('\n');

            final prompt =
                'You are an expert viral short-form subtitle editor (like Kalakar.io / Submagic).\n'
                'Add natural, expressive, contextually relevant emojis to these ${batch.length} $langLabel subtitle lines based on what is being talked about.\n'
                'STRICT RULES:\n'
                '${_buildEmojiDensityRuleLine(effDensity)}'
                '- DO NOT change, translate, or rewrite ANY words — ONLY append 1 fitting emoji at the end of chosen lines.\n'
                '- Return a JSON array of EXACTLY ${batch.length} objects: [{"id": 1, "text": "..."}, ..., {"id": ${batch.length}, "text": "..."}].\n\n'
                'LINES:\n$numbered';

            final orderedModels = <String>[
              if (_lastWorkingGeminiModel != null &&
                  !skippedModels.contains(_lastWorkingGeminiModel))
                _lastWorkingGeminiModel!,
              for (final m in discoveredModels)
                if (m != _lastWorkingGeminiModel && !skippedModels.contains(m)) m,
            ];
            final tryList =
                orderedModels.isNotEmpty ? orderedModels : discoveredModels;

            bool batchDone = false;
            for (final model in tryList) {
              if (_cancelRequested) break;
              try {
                final resp = await _postGeminiJson(
                  client: client,
                  model: model,
                  apiKey: key,
                  payload: {
                    'contents': [
                      {
                        'parts': [
                          {'text': prompt}
                        ]
                      }
                    ],
                    'generationConfig': {
                      'temperature': 0.2,
                      'maxOutputTokens': 4096,
                      'responseMimeType': 'application/json',
                    },
                  },
                  timeout: const Duration(seconds: 40),
                  maxAttempts: 2,
                );
                if (resp.statusCode != 200) {
                  if (resp.statusCode == 404 ||
                      resp.statusCode == 403 ||
                      resp.statusCode == 429) {
                    skippedModels.add(model);
                  }
                  continue;
                }
                final decoded = jsonDecode(resp.body);
                final text = _extractGeminiText(decoded);
                if (text == null || text.isEmpty) continue;
                final map = _parseGeminiIndexedLines(text, batch.length);
                if (map.length == batch.length) {
                  _lastWorkingGeminiModel = model;
                  usedModel = model;
                  String? prevBatchEm;
                  for (int k = 0; k < batch.length; k++) {
                    var outTxt = map[k + 1]!.trim();
                    if (outTxt.isNotEmpty) {
                      if (effDensity == 'every' && !hasAnyEmoji(outTxt)) {
                        outTxt = applySmartEmojisToLine(
                          outTxt,
                          avoidEmoji: prevBatchEm,
                          density: 'every',
                          lineIndex: i + k,
                        );
                      }
                      if (hasAnyEmoji(outTxt)) {
                        geminiEnhanced++;
                        prevBatchEm = _extractLastEmoji(outTxt);
                      }
                      batch[k].text = outTxt;
                    }
                  }
                  batchDone = true;
                  break;
                }
              } catch (_) {}
            }

            if (!batchDone) {
              geminiEnhanced +=
                  applySmartEmojisToCaptions(batch, density: effDensity);
            }
          }

          onProgress?.call('Smart Emojis [$densityTag] ready!', 1.0);
          return (
            captions: updated,
            report:
                'Added [$densityTag] emojis to $geminiEnhanced/${updated.length} lines (Gemini $usedModel)',
            success: true,
          );
        }
      } finally {
        if (_activeHttpClient == client) _activeHttpClient = null;
        client.close(force: true);
      }
    }

    // Instant Offline Context Emoji Engine (strips old emojis first so Low/Medium/Every Line switch cleanly!)
    final updated = existingCaptions.map((c) {
      final copy = c.copy();
      copy.text = stripEmojisFromLine(copy.text);
      return copy;
    }).toList();
    final added = applySmartEmojisToCaptions(updated, density: effDensity);
    onProgress?.call('Offline Emojis [$densityTag] ready!', 1.0);
    return (
      captions: updated,
      report: added > 0
          ? 'Added [$densityTag] emojis to $added/${updated.length} lines (Offline Engine)'
          : 'No matching emoji keywords found for [$densityTag] offline — try Medium/Every Line or enable Gemini AI!',
      success: added > 0,
    );
  }

  /// Offline fallback romanizer for Devanagari (Hindi/Marathi), Bengali, Gurmukhi (Punjabi), Gujarati
  static String _indicToRoman(String input) {
    const devCons = <String, String>{
      'क': 'k', 'ख': 'kh', 'ग': 'g', 'घ': 'gh', 'ङ': 'ng',
      'च': 'ch', 'छ': 'chh', 'ज': 'j', 'झ': 'jh', 'ञ': 'ny',
      'ट': 't', 'ठ': 'th', 'ड': 'd', 'ढ': 'dh', 'ण': 'n',
      'त': 't', 'थ': 'th', 'द': 'd', 'ध': 'dh', 'न': 'n',
      'प': 'p', 'फ': 'ph', 'ब': 'b', 'भ': 'bh', 'म': 'm',
      'य': 'y', 'र': 'r', 'ल': 'l', 'ळ': 'l', 'व': 'v',
      'श': 'sh', 'ष': 'sh', 'स': 's', 'ह': 'h',
      'क़': 'q', 'ख़': 'kh', 'ग़': 'gh', 'ज़': 'z', 'ड़': 'r', 'ढ़': 'rh', 'फ़': 'f',
      // Bengali consonants
      'ক': 'k', 'খ': 'kh', 'গ': 'g', 'ঘ': 'gh', 'ঙ': 'ng',
      'চ': 'ch', 'ছ': 'chh', 'জ': 'j', 'ঝ': 'jh', 'ঞ': 'n',
      'ট': 't', 'ঠ': 'th', 'ড': 'd', 'ঢ': 'dh', 'ণ': 'n',
      'ত': 't', 'থ': 'th', 'দ': 'd', 'ধ': 'dh', 'ন': 'n',
      'প': 'p', 'ফ': 'ph', 'ব': 'b', 'ভ': 'bh', 'ম': 'm',
      'য': 'j', 'র': 'r', 'ল': 'l', 'শ': 'sh', 'ষ': 'sh', 'স': 's', 'হ': 'h',
      'ড়': 'r', 'ঢ়': 'rh', 'য়': 'y', 'ৎ': 't',
      // Gurmukhi (Punjabi) consonants (including Pair-Bindi nukta forms)
      'ਕ': 'k', 'ਖ': 'kh', 'ਖ਼': 'kh', 'ਗ': 'g', 'ਗ਼': 'gh', 'ਘ': 'gh', 'ਙ': 'ng',
      'ਚ': 'ch', 'ਛ': 'chh', 'ਜ': 'j', 'ਜ਼': 'z', 'ਝ': 'jh', 'ਞ': 'n',
      'ਟ': 't', 'ਠ': 'th', 'ਡ': 'd', 'ਢ': 'dh', 'ਣ': 'n',
      'ਤ': 't', 'ਥ': 'th', 'ਦ': 'd', 'ਧ': 'dh', 'ਨ': 'n',
      'ਪ': 'p', 'ਫ': 'ph', 'ਫ਼': 'f', 'ਬ': 'b', 'ਭ': 'bh', 'ਮ': 'm',
      'ਯ': 'y', 'ਰ': 'r', 'ਲ': 'l', 'ਲ਼': 'l', 'ਵ': 'v', 'ਸ਼': 'sh', 'ਸ': 's', 'ਹ': 'h', 'ੜ': 'r',
      // Gurmukhi standalone vowel carriers (Ura / Aira / Iri)
      'ੳ': 'u', 'ੲ': 'i',
      // Gujarati consonants
      'ક': 'k', 'ખ': 'kh', 'ગ': 'g', 'ઘ': 'gh', 'ઙ': 'ng',
      'ચ': 'ch', 'છ': 'chh', 'જ': 'j', 'ઝ': 'jh', 'ઞ': 'n',
      'ટ': 't', 'ઠ': 'th', 'ડ': 'd', 'ઢ': 'dh', 'ણ': 'n',
      'ત': 't', 'થ': 'th', 'દ': 'd', 'ધ': 'dh', 'ન': 'n',
      'પ': 'p', 'ફ': 'ph', 'બ': 'b', 'ભ': 'bh', 'મ': 'm',
      'ય': 'y', 'ર': 'r', 'લ': 'l', 'ળ': 'l', 'વ': 'v', 'શ': 'sh', 'ષ': 'sh', 'સ': 's', 'હ': 'h',
      // Telugu consonants
      'క': 'k', 'ఖ': 'kh', 'గ': 'g', 'ఘ': 'gh', 'ఙ': 'ng',
      'చ': 'ch', 'ఛ': 'chh', 'జ': 'j', 'ఝ': 'jh', 'ఞ': 'ny',
      'ట': 't', 'ఠ': 'th', 'డ': 'd', 'ఢ': 'dh', 'ణ': 'n',
      'త': 't', 'థ': 'th', 'ద': 'd', 'ధ': 'dh', 'న': 'n',
      'ప': 'p', 'ఫ': 'ph', 'బ': 'b', 'భ': 'bh', 'మ': 'm',
      'య': 'y', 'ర': 'r', 'ఱ': 'r', 'ల': 'l', 'ళ': 'l', 'వ': 'v',
      'శ': 'sh', 'ష': 'sh', 'స': 's', 'హ': 'h',
      // Tamil consonants
      'க': 'k', 'ங': 'ng', 'ச': 'ch', 'ஜ': 'j', 'ஞ': 'ny',
      'ட': 't', 'ண': 'n', 'த': 'th', 'ந': 'n', 'ன': 'n',
      'ப': 'p', 'ம': 'm', 'ய': 'y', 'ர': 'r', 'ற': 'r',
      'ல': 'l', 'ள': 'l', 'ழ': 'zh', 'வ': 'v', 'ஶ': 'sh', 'ஷ': 'sh', 'ஸ': 's', 'ஹ': 'h',
    };
    const vowels = <String, String>{
      // Devanagari
      'अ': 'a', 'आ': 'aa', 'इ': 'i', 'ई': 'ee', 'उ': 'u', 'ऊ': 'oo', 'ऋ': 'ri',
      'ए': 'e', 'ऐ': 'ai', 'ओ': 'o', 'औ': 'au', 'ऑ': 'o', 'ॲ': 'a',
      'ा': 'a', 'ि': 'i', 'ी': 'i', 'ु': 'u', 'ू': 'oo', 'ृ': 'ri',
      'े': 'e', 'ै': 'ai', 'ो': 'o', 'ौ': 'au', 'ॉ': 'o', 'ँ': 'n', 'ं': 'n', 'ः': 'h',
      '।': '.', '॥': '.',
      // Bengali
      'অ': 'o', 'আ': 'a', 'ই': 'i', 'ঈ': 'ee', 'উ': 'u', 'ঊ': 'oo', 'এ': 'e', 'ঐ': 'oi', 'ও': 'o', 'ঔ': 'ou',
      'া': 'a', 'ি': 'i', 'ী': 'i', 'ু': 'u', 'ূ': 'u', 'ে': 'e', 'ৈ': 'oi', 'ো': 'o', 'ৌ': 'ou', 'ং': 'ng', 'ঁ': 'n', 'ঃ': 'h',
      // Gurmukhi
      'ਅ': 'a', 'ਆ': 'aa', 'ਇ': 'i', 'ਈ': 'ee', 'ਉ': 'u', 'ਊ': 'oo', 'ਏ': 'e', 'ਐ': 'ai', 'ਓ': 'o', 'ਔ': 'au',
      'ਾ': 'a', 'ਿ': 'i', 'ੀ': 'i', 'ੁ': 'u', 'ੂ': 'oo', 'ੇ': 'e', 'ੈ': 'ai', 'ੋ': 'o', 'ੌ': 'au', 'ੰ': 'n', 'ਂ': 'n', 'ੱ': '',
      // Gujarati
      'અ': 'a', 'આ': 'aa', 'ઇ': 'i', 'ઈ': 'ee', 'ઉ': 'u', 'ઊ': 'oo', 'એ': 'e', 'ઐ': 'ai', 'ઓ': 'o', 'ઔ': 'au',
      'ા': 'a', 'િ': 'i', 'ી': 'i', 'ુ': 'u', 'ૂ': 'oo', 'ે': 'e', 'ૈ': 'ai', 'ો': 'o', 'ૌ': 'au', 'ં': 'n', 'ઁ': 'n', 'ઃ': 'h',
      // Telugu
      'అ': 'a', 'ఆ': 'aa', 'ఇ': 'i', 'ఈ': 'ee', 'ఉ': 'u', 'ఊ': 'oo', 'ఎ': 'e', 'ఏ': 'e', 'ఐ': 'ai', 'ఒ': 'o', 'ఓ': 'o', 'ఔ': 'au',
      'ా': 'a', 'ి': 'i', 'ీ': 'ee', 'ు': 'u', 'ూ': 'oo', 'ృ': 'ru', 'ె': 'e', 'ే': 'e', 'ై': 'ai', 'ొ': 'o', 'ో': 'o', 'ౌ': 'au', 'ం': 'm', 'ః': 'h',
      // Tamil
      'அ': 'a', 'ஆ': 'aa', 'இ': 'i', 'ஈ': 'ee', 'உ': 'u', 'ஊ': 'oo', 'எ': 'e', 'ஏ': 'e', 'ஐ': 'ai', 'ஒ': 'o', 'ஓ': 'o', 'ஔ': 'au',
      'ா': 'a', 'ி': 'i', 'ீ': 'ee', 'ு': 'u', 'ூ': 'oo', 'ெ': 'e', 'ே': 'e', 'ை': 'ai', 'ொ': 'o', 'ோ': 'o', 'ௌ': 'au',
    };
    const halants = {'्', '্', '੍', '્', '్', '்'};
    const matras = {
      'ा', 'ि', 'ी', 'ु', 'ू', 'ृ', 'े', 'ै', 'ो', 'ौ', 'ॉ',
      'া', 'ি', 'ী', 'ু', 'ূ', 'ে', 'ৈ', 'ো', 'ৌ',
      'ਾ', 'ਿ', 'ੀ', 'ੁ', 'ੂ', 'ੇ', 'ੈ', 'ੋ', 'ੌ',
      'ા', 'િ', 'ી', 'ુ', 'ૂ', 'ે', 'ૈ', 'ો', 'ૌ',
      'ా', 'ి', 'ీ', 'ు', 'ూ', 'ృ', 'ె', 'ే', 'ై', 'ొ', 'ో', 'ౌ',
      'ா', 'ி', 'ீ', 'ு', 'ூ', 'ெ', 'ே', 'ை', 'ொ', 'ோ', 'ௌ',
    };

    const nuktas = {'़', '়', '਼', '઼'};
    final chars = input.runes.map((r) => String.fromCharCode(r)).toList();
    final sb = StringBuffer();
    bool doubleNextCons = false;

    for (int i = 0; i < chars.length; i++) {
      final ch = chars[i];
      if (halants.contains(ch) || nuktas.contains(ch)) {
        continue;
      }
      // Gurmukhi Addak (ੱ) doubles the immediately following consonant (e.g. ਅੱਜ -> ajj, ਗੱਲ -> gall)
      if (ch == 'ੱ') {
        doubleNextCons = true;
        continue;
      }

      // Match 2-codepoint nukta consonant clusters first (e.g. ਸ਼, ਜ਼, ਫ਼, क़, ज़, ड़, ড়)
      String key = ch;
      int step = 0;
      if (i + 1 < chars.length && nuktas.contains(chars[i + 1])) {
        final pair = ch + chars[i + 1];
        if (devCons.containsKey(pair)) {
          key = pair;
          step = 1;
        }
      }

      if (devCons.containsKey(key)) {
        final rom = devCons[key]!;
        if (doubleNextCons && rom.isNotEmpty) {
          sb.write(rom[0]);
          doubleNextCons = false;
        }
        sb.write(rom);
        i += step;
        final next = (i + 1 < chars.length) ? chars[i + 1] : '';
        final isWordEnd = next.isEmpty ||
            next == ' ' ||
            next == '\n' ||
            RegExp(r'[.,!?;:]').hasMatch(next);
        if (!halants.contains(next) && !matras.contains(next) && !isWordEnd) {
          sb.write('a');
        }
      } else if (vowels.containsKey(ch)) {
        doubleNextCons = false;
        sb.write(vowels[ch]);
      } else {
        doubleNextCons = false;
        sb.write(ch);
      }
    }
    return sb.toString().replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  }

  /// Curated Offline Common-Word Dictionaries for Regional Roman Modes:
  /// Saraiki, Punjabi (Shahmukhi + Gurmukhi), Pashto, Sindhi, Hindi/Hinglish,
  /// Bengali/Banglish, Marathi, Gujarati, Telugu & Tamil!
  static const Map<String, Map<String, String>> _regionalCommonWordMaps = {
    'skr-roman': {
      'تساں': 'tusan', 'تُساں': 'tusan', 'اساں': 'asaan', 'اَساں': 'asaan',
      'میکوں': 'maikun', 'تیکوں': 'tainkun', 'ساکوں': 'saakun', 'تہاکوں': 'tuhakun',
      'جیکوں': 'jaikun', 'کیکوں': 'kaikun', 'انہاں': 'unhaan', 'انکوں': 'unkun',
      'تھیسی': 'theesi', 'تھیا': 'thiya', 'تھئی': 'thayi', 'تھئے': 'thaye',
      'تھی': 'thee', 'تھیندے': 'theende', 'تھیندا': 'theenda', 'تھیندی': 'theendi',
      'تھیوݨ': 'theewan', 'ونج': 'wanj', 'ونجݨ': 'wanjan', 'ونجنا': 'wanjna',
      'ویندا': 'wenda', 'ویندی': 'wendi', 'ویندے': 'wende', 'گیا': 'gaya',
      'ڳیا': 'gaya', 'ڳئی': 'gayi', 'ڳئے': 'gaye', 'آیا': 'aaya', 'آوݨ': 'aawan',
      'کتھاں': 'kithaan', 'کتھ': 'kith', 'کیویں': 'kivein', 'کینج': 'kenj',
      'کیوں': 'kyun', 'کݙاں': 'kadaan', 'کݙاہیں': 'kadaheen', 'تݙاں': 'tadaan',
      'کون': 'kaun', 'کیا': 'kya', 'وݙا': 'wadda', 'وݙی': 'waddi', 'وݙے': 'wadde',
      'ہک': 'hik', 'ہکا': 'hika', 'ہکو': 'hiko', 'ݙو': 'do', 'ترے': 'tray', 'چار': 'chaar', 'پنج': 'panj',
      'ٻہوں': 'bahoon', 'بہوں': 'bahoon', 'ٻیا': 'biya', 'ٻئی': 'bayi', 'ٻئے': 'baye',
      'ٻال': 'baal', 'ٻالاں': 'baalan', 'ٻاہر': 'bahar', 'ٻیٹھا': 'baitha', 'ٻیٹھی': 'baithi', 'ٻیٹھے': 'baithe',
      'ڳالھ': 'gaalh', 'گالھ': 'gaalh', 'ڳالھیں': 'gaalhein', 'ڳھن': 'ghin', 'ڳھنݨ': 'ghinan',
      'سئیں': 'saeen', 'سائیں': 'saeen', 'بھرا': 'bhira', 'بھراوو': 'bhirawo', 'سنگتی': 'sangti',
      'یار': 'yaar', 'چنگا': 'changa', 'چنگی': 'changi', 'چنگے': 'change',
      'ول': 'wal', 'ہݨ': 'hun', 'ہن': 'hun', 'اڄ': 'ajj', 'اڄوکا': 'ajoka', 'کلھ': 'kalh',
      'ڈیکھ': 'dekh', 'ݙیکھ': 'dekh', 'ݙیکھو': 'dekho', 'ڈیکھو': 'dekho', 'ݙیکھݨ': 'dekhan',
      'ݙے': 'de', 'ݙتا': 'ditta', 'ݙتی': 'ditti', 'ݙتے': 'ditte', 'ݙیندا': 'denda', 'ݙیندی': 'dendi', 'ݙیندے': 'dende',
      'ݙیوݨ': 'dewan', 'ݙیو': 'dewo', 'ݙینہہ': 'deenh', 'ݙینہ': 'deenh', 'ݙکھ': 'dukh',
      'ݙس': 'das', 'ݙسا': 'dasa', 'ݙسیا': 'dasya', 'ݙسیندے': 'dasende', 'ݙاڈھا': 'dadha', 'ݙاڈھی': 'dadhi',
      'ݙر': 'dar', 'ݙرنا': 'darna', 'ڄاݨ': 'jaan', 'ڄاݨدا': 'jaanda', 'ڄاݨدی': 'jaandi', 'ڄاݨدے': 'jaande',
      'آکھ': 'aakh', 'آکھیا': 'aakhya', 'آہدے': 'aahde', 'سݨ': 'sun',
      'سݨو': 'suno', 'سݨا': 'suna', 'سݨیا': 'sunya', 'کرو': 'karo', 'کرݨ': 'karan',
      'کریندے': 'karende', 'کریندا': 'karenda', 'کریندی': 'karendi',
      'کیتا': 'keeta', 'کیتی': 'keeti', 'کیتے': 'keete', 'سڳدا': 'sagda', 'سڳدی': 'sagdi', 'سڳدے': 'sagde',
      'کوئی': 'koi', 'کجھ': 'kujh', 'سب': 'sab', 'سارا': 'saara',
      'نہیں': 'nahi', 'کائنی': 'kaini', 'کوئنی': 'koini', 'ہے': 'hai', 'اے': 'ae',
      'ہئی': 'hayi', 'ہئے': 'haye', 'ہا': 'haa', 'پیا': 'piya', 'پئی': 'payi', 'پئے': 'paye',
      'تہاݙا': 'tuhada', 'تہاڈا': 'tuhada', 'تہاݙی': 'tuhadi', 'تہاڈی': 'tuhadi', 'تہاݙے': 'tuhade', 'تہاڈے': 'tuhade',
      'تساݙا': 'tusada', 'تساݙی': 'tusadi', 'تساݙے': 'tusade',
      'ساݙا': 'saada', 'ساڈا': 'saada', 'ساݙی': 'saadi', 'ساڈی': 'saadi', 'ساݙے': 'saade', 'ساڈے': 'saade',
      'میݙا': 'maida', 'میڈا': 'maida', 'میݙی': 'maidi', 'میڈی': 'maidi', 'میݙے': 'maide', 'میڈے': 'maide',
      'تیݙا': 'taida', 'تیڈا': 'taida', 'تیݙی': 'taidi', 'تیڈی': 'taidi', 'تیݙے': 'taide', 'تیڈے': 'taide',
      'نال': 'naal', 'کول': 'kol', 'کولوں': 'kolon', 'توں': 'ton', 'تیں': 'tain', 'وی': 'vi',
      'اتھاں': 'ithaan', 'اوتھاں': 'uthaan', 'وت': 'wat', 'پھر': 'phir',
      'شکریہ': 'shukriya', 'مہربانی': 'meherbani', 'سلام': 'salam',
      'خوش': 'khush', 'وسدے': 'wasde', 'رہو': 'raho', 'رہوݨ': 'rehwan', 'چلو': 'chalo',
      'ویڈیو': 'video', 'چینل': 'channel', 'سبسکرائب': 'subscribe',
    },
    'pa-roman': {
      // Shahmukhi Punjabi (Pakistani everyday spoken & YouTube style)
      'تسی': 'tussi', 'تسیں': 'tussi', 'اسی': 'assi', 'اسیں': 'assi',
      'میں': 'main', 'توں': 'tu', 'اوہ': 'oh', 'ایہہ': 'eh', 'ایہ': 'eh',
      'مینوں': 'mainu', 'تینوں': 'tenu', 'سانوں': 'saanu', 'تہانوں': 'tuhanu',
      'اوہنوں': 'ohnu', 'ایہنوں': 'ehnu', 'اوہناں': 'ohna', 'ایہناں': 'ehna',
      'تہاڈا': 'tuhada', 'تہاڈی': 'tuhadi', 'تہاڈے': 'tuhade',
      'ساڈا': 'saada', 'ساڈی': 'saadi', 'ساڈے': 'saade',
      'میرا': 'mera', 'میری': 'meri', 'میرے': 'mere',
      'تیرا': 'tera', 'تیری': 'teri', 'تیرے': 'tere',
      'اوہدا': 'ohda', 'اوہدی': 'ohdi', 'اوہدے': 'ohde',
      'ایہدا': 'ehda', 'ایہدی': 'ehdi', 'ایہدے': 'ehde',
      'کی': 'ki', 'کیہ': 'ki', 'کیویں': 'kivein', 'کتھے': 'kithe', 'کدوں': 'kadon',
      'کیوں': 'kyun', 'کون': 'kaun', 'کداں': 'kiddan', 'کدے': 'kade', 'کدی': 'kadi',
      'ہوندا': 'honda', 'ہوندی': 'hondi', 'ہوندے': 'honde', 'ہویا': 'hoya', 'ہوئی': 'hoyi', 'ہوئے': 'hoye',
      'سی': 'si', 'سن': 'san', 'اے': 'ae', 'نے': 'ne', 'وے': 've', 'نی': 'ni',
      'نال': 'naal', 'وچ': 'vich', 'اتّے': 'utte', 'اتے': 'utte', 'تھلے': 'thalle',
      'کول': 'kol', 'کولوں': 'kolon', 'لئی': 'layi', 'واسطے': 'waste', 'وی': 'vi', 'تے': 'te', 'جے': 'je',
      'فیر': 'fer', 'بھاویں': 'bhawein', 'سگوں': 'sagon', 'انج': 'inj', 'اونج': 'unj',
      'نہیں': 'nahi', 'نئی': 'nai', 'نا': 'na', 'ہاں': 'haan', 'جی': 'ji',
      'چنگا': 'changa', 'چنگی': 'changi', 'چنگے': 'change', 'ودھیا': 'wadiya',
      'سوہنا': 'sohna', 'سوہنی': 'sohni', 'سوہنے': 'sohne', 'ماڑا': 'maara', 'ماڑی': 'maari',
      'وڈا': 'wadda', 'وڈی': 'waddi', 'وڈے': 'wadde', 'نکا': 'nikka', 'نکی': 'nikki', 'نکے': 'nikke',
      'بہت': 'bohot', 'بوہت': 'bohot', 'بوہتا': 'bohta', 'تھوڑا': 'thora', 'ہور': 'hor',
      'گل': 'gal', 'گلاں': 'gallan', 'ویر': 'veer', 'ویرا': 'veera', 'پاجی': 'paaji',
      'پرا': 'phra', 'بھرا': 'bhra', 'بھراوا': 'bhrawa', 'یار': 'yaar', 'دوستو': 'dosto',
      'سجن': 'sajjan', 'سجݨ': 'sajjan', 'متر': 'mittar', 'مترو': 'mitro',
      'بےبے': 'bebe', 'پیو': 'peo', 'پتر': 'puttar', 'دھی': 'dhee', 'ویاہ': 'vyah',
      'ویکھ': 'wekh', 'ویکھو': 'wekho', 'ویکھیا': 'wekhya', 'ویکھنا': 'wekhna',
      'دس': 'das', 'دسو': 'dasso', 'دسیا': 'dassya', 'دسنا': 'dasna', 'دسدے': 'dasde',
      'آکھ': 'aakh', 'آکھیا': 'aakhya', 'آکھنا': 'aakhna', 'آکھدے': 'aakhde',
      'کیتا': 'keeta', 'کیتی': 'keeti', 'کیتے': 'keete', 'کرنا': 'karna', 'کرو': 'karo',
      'کردے': 'karde', 'کردا': 'karda', 'کردی': 'kardi', 'پئے': 'paye', 'پیا': 'piya', 'پئی': 'payi',
      'لگدا': 'lagda', 'لگدی': 'lagdi', 'لگدے': 'lagde', 'رہندا': 'rehnda', 'رہندی': 'rehndi', 'رہندے': 'rehnde',
      'جاندا': 'jaanda', 'جاندی': 'jaandi', 'جاندے': 'jaande', 'آوندا': 'aunda', 'آندی': 'aundi', 'آندے': 'aunde',
      'لیندا': 'lainda', 'دیندا': 'denda', 'سکدا': 'sakda', 'سکدی': 'sakdi', 'سکدے': 'sakde',
      'چاہیدا': 'chahida', 'چاہیدی': 'chahidi', 'چاہیدے': 'chahide', 'بھل': 'bhul', 'بھلیا': 'bhulya',
      'ہن': 'hun', 'ہݨ': 'hun', 'ہالے': 'haale', 'اج': 'ajj', 'کل': 'kal', 'پہلاں': 'pehlaan', 'مگروں': 'magron',
      'ایتھے': 'ethe', 'اوتھے': 'othe', 'تھاں': 'thaan', 'پنڈ': 'pind', 'کم': 'kam',
      'کجھ': 'kujh', 'سارے': 'saare', 'سارا': 'saara', 'ساری': 'saari', 'سب': 'sab', 'بس': 'bas',
      'اک': 'ikk', 'دو': 'do', 'تن': 'tinn', 'چار': 'chaar', 'پنج': 'panj', 'چھ': 'chhe', 'ست': 'satt', 'اٹھ': 'atth',
      'رب': 'Rabb', 'راکھا': 'rakha', 'شکریہ': 'shukriya', 'مبارک': 'mubarak', 'سلام': 'salam',
      'پنجابی': 'Punjabi', 'پنجاب': 'Punjab', 'لاہور': 'Lahore', 'پاکستان': 'Pakistan',
      'ویڈیو': 'video', 'چینل': 'channel', 'سبسکرائب': 'subscribe', 'لائک': 'like', 'شیئر': 'share', 'کمنٹ': 'comment',
      // Gurmukhi Punjabi
      'ਤੁਸੀਂ': 'tussi', 'ਅਸੀਂ': 'assi', 'ਮੈਂ': 'main', 'ਤੂੰ': 'tu', 'ਉਹ': 'oh', 'ਇਹ': 'eh',
      'ਮੈਨੂੰ': 'mainu', 'ਤੈਨੂੰ': 'tenu', 'ਸਾਨੂੰ': 'saanu', 'ਤੁਹਾਨੂੰ': 'tuhanu', 'ਉਹਨੂੰ': 'ohnu',
      'ਸਾਡਾ': 'saada', 'ਸਾਡੀ': 'saadi', 'ਸਾਡੇ': 'saade', 'ਤੁਹਾਡਾ': 'tuhada', 'ਤੁਹਾਡੀ': 'tuhadi', 'ਤੁਹਾਡੇ': 'tuhade',
      'ਮੇਰਾ': 'mera', 'ਮੇਰੀ': 'meri', 'ਮੇਰੇ': 'mere', 'ਤੇਰਾ': 'tera', 'ਤੇਰੀ': 'teri', 'ਤੇਰੇ': 'tere',
      'ਕੀ': 'ki', 'ਕਿਵੇਂ': 'kivein', 'ਕਿੱਥੇ': 'kithe', 'ਕਦੋਂ': 'kadon', 'ਕਿਉਂ': 'kyun', 'ਕੌਣ': 'kaun', 'ਕਿੱਦਾਂ': 'kiddan',
      'ਹੈ': 'hai', 'ਹਨ': 'han', 'ਸੀ': 'si', 'ਸਨ': 'san', 'ਨਹੀਂ': 'nahi', 'ਹਾਂ': 'haan', 'ਜੀ': 'ji',
      'ਨਾਲ': 'naal', 'ਵਿੱਚ': 'vich', 'ਤੋਂ': 'ton', 'ਉੱਤੇ': 'utte', 'ਥੱਲੇ': 'thalle', 'ਕੋਲ': 'kol', 'ਲਈ': 'layi', 'ਵੀ': 'vi', 'ਤੇ': 'te',
      'ਚੰਗਾ': 'changa', 'ਚੰਗੀ': 'changi', 'ਵਧੀਆ': 'wadiya', 'ਸੋਹਣਾ': 'sohna', 'ਵੱਡਾ': 'wadda', 'ਨਿੱਕਾ': 'nikka',
      'ਬਹੁਤ': 'bohot', 'ਥੋੜ੍ਹਾ': 'thora', 'ਹੋਰ': 'hor', 'ਗੱਲ': 'gal', 'ਗੱਲਾਂ': 'gallan',
      'ਵੀਰ': 'veer', 'ਭਾਜੀ': 'paaji', 'ਭਰਾ': 'bhra', 'ਯਾਰ': 'yaar', 'ਦੋਸਤੋ': 'dosto', 'ਮਿੱਤਰੋ': 'mitro',
      'ਵੇਖ': 'wekh', 'ਵੇਖੋ': 'wekho', 'ਵੇਖਿਆ': 'wekhya', 'ਦੱਸ': 'das', 'ਦੱਸੋ': 'dasso', 'ਦੱਸਿਆ': 'dassya',
      'ਕੀਤਾ': 'keeta', 'ਕੀਤੀ': 'keeti', 'ਕੀਤੇ': 'keete', 'ਕਰਦੇ': 'karde', 'ਕਰਦਾ': 'karda', 'ਕਰਦੀ': 'kardi',
      'ਹੁੰਦਾ': 'honda', 'ਹੁੰਦੀ': 'hondi', 'ਹੁੰਦੇ': 'honde', 'ਲੱਗਦਾ': 'lagda', 'ਚਾਹੀਦਾ': 'chahida',
      'ਹੁਣ': 'hun', 'ਅੱਜ': 'ajj', 'ਕੱਲ੍ਹ': 'kal', 'ਇੱਥੇ': 'ethe', 'ਉੱਥੇ': 'othe', 'ਪਿੰਡ': 'pind', 'ਕੰਮ': 'kam',
      'ਕੁਝ': 'kujh', 'ਸਾਰੇ': 'saare', 'ਸਭ': 'sabh', 'ਇੱਕ': 'ikk', 'ਦੋ': 'do', 'ਤਿੰਨ': 'tinn', 'ਚਾਰ': 'chaar', 'ਪੰਜ': 'panj',
      'ਧੰਨਵਾਦ': 'dhanwad', 'ਸ਼ੁਕਰੀਆ': 'shukriya', 'ਰੱਬ': 'Rabb', 'ਰਾਖਾ': 'rakha',
      'ਸਤ': 'sat', 'ਸ੍ਰੀ': 'sri', 'ਅਕਾਲ': 'akaal', 'ਪੰਜਾਬੀ': 'Punjabi', 'ਪੰਜਾਬ': 'Punjab',
      'ਵੀਡੀਓ': 'video', 'ਚੈਨਲ': 'channel', 'ਸਬਸਕ੍ਰਾਈਬ': 'subscribe', 'ਲਾਈਕ': 'like', 'ਸ਼ੇਅਰ': 'share',
    },
    'ps-roman': {
      'زه': 'za', 'ته': 'ta', 'هغه': 'hagha', 'هغوی': 'haghuy', 'موږ': 'mung', 'مونږ': 'mung',
      'تاسو': 'taso', 'تاسې': 'tase', 'زما': 'zama', 'ستا': 'sta',
      'زموږ': 'zamung', 'زمونږ': 'zamung', 'ستاسو': 'staso', 'ستاسې': 'stase',
      'د': 'da', 'په': 'pa', 'کې': 'ke', 'له': 'la', 'سره': 'sara', 'لپاره': 'lapara',
      'تر': 'tar', 'باندې': 'bande', 'لاندې': 'lande', 'مخکې': 'makhke', 'وروسته': 'wrosta',
      'دننه': 'danana', 'بهر': 'bahar', 'نږدې': 'nizde', 'لرې': 'lare', 'خوا': 'khwa',
      'څه': 'tsa', 'څنګه': 'tsanga', 'چرته': 'charta', 'چیرته': 'cherta', 'چېرته': 'cherta',
      'ولې': 'wale', 'کله': 'kala', 'څوک': 'tsok', 'څومره': 'tsomra', 'کوم': 'kom',
      'ښه': 'kha', 'خوښ': 'khwakh', 'ډیر': 'deer', 'ډېر': 'deer', 'لږ': 'lag', 'زیات': 'zyat',
      'نه': 'na', 'هو': 'ho', 'او': 'aw', 'خو': 'kho', 'که': 'ka', 'هم': 'ham', 'بیا': 'bya',
      'ځکه': 'zaka', 'چې': 'che', 'دا': 'da', 'دغه': 'dagha', 'داسې': 'dase', 'هسې': 'hase',
      'مګر': 'magar', 'لکه': 'laka', 'نو': 'no', 'بس': 'bas', 'فقط': 'faqat',
      'دلته': 'dalta', 'هلته': 'halta', 'اوس': 'os', 'نن': 'nan', 'شپه': 'shpa', 'ورځ': 'wraz',
      'سبا': 'saba', 'پرون': 'paroon', 'میاشت': 'myasht', 'کال': 'kaal', 'هر': 'har', 'ټول': 'tol',
      'یو': 'yaw', 'یوه': 'yawa', 'دوه': 'dwa', 'درې': 'dre', 'څلور': 'tsalor', 'پنځه': 'pinza',
      'شپږ': 'shpag', 'اووه': 'owa', 'اته': 'ata', 'نهه': 'naha', 'لس': 'las', 'سل': 'sal', 'زر': 'zar',
      'وروره': 'warora', 'ورور': 'waror', 'خور': 'khor', 'مور': 'mor', 'پلار': 'plaar',
      'زوی': 'zoy', 'لور': 'lur', 'مشر': 'mashar', 'کشر': 'kashar', 'سړی': 'saray', 'ښځه': 'khaza',
      'ماشوم': 'mashoom', 'خلک': 'khalak', 'یاره': 'yara', 'ملګرو': 'malgaro',
      'ملګری': 'malgaray', 'دوستانو': 'dostano', 'مننه': 'manana',
      'شکریه': 'shukriya', 'مهرباني': 'meherbani', 'سلام': 'salam',
      'ستړي': 'stari', 'مه': 'ma', 'شئ': 'shay', 'پخیر': 'pakhair', 'پامان': 'paman', 'خدای': 'Khudai',
      'راغلئ': 'raghlay', 'راغلم': 'raghlam', 'راغی': 'raghay', 'راشه': 'rasha',
      'لاړ': 'lar', 'لاړم': 'laram', 'لاړو': 'laro', 'ځم': 'zam', 'ځي': 'zi', 'ځو': 'zu', 'ځان': 'zaan',
      'شه': 'sha', 'شی': 'shi', 'شوی': 'shaway', 'شوي': 'shawi', 'شته': 'shta', 'نشته': 'nishta',
      'وګورئ': 'ogoray', 'وګوره': 'ogora', 'ګورم': 'goram', 'ګوري': 'gori',
      'واورئ': 'wawray', 'واوره': 'wawra', 'ووایه': 'owaya', 'وایي': 'wayi', 'وایم': 'wayam',
      'غواړم': 'ghwaram', 'غواړي': 'ghwari', 'پوهیږم': 'pohegam', 'پوهیږې': 'pohege', 'پوهیږي': 'pohegi',
      'خبره': 'khabara', 'خبرې': 'khabare', 'کار': 'kaar', 'وخت': 'wakht', 'نوم': 'noom', 'ژبه': 'zhaba',
      'ژوند': 'zhwand', 'زړه': 'zra', 'مینه': 'meena', 'کور': 'kor', 'کلی': 'kalay', 'ښار': 'khaar',
      'ستونزه': 'stoonza', 'مسئله': 'masla', 'حل': 'hal', 'طریقه': 'tareeqa', 'سمه': 'sama', 'غلط': 'ghalat',
      'خوشحاله': 'khushhala', 'خفه': 'khafa', 'ګران': 'graan', 'اسانه': 'asana', 'مشکل': 'mushkil',
      'لوی': 'loy', 'وړوکی': 'warokay', 'نوی': 'naway', 'زوړ': 'zor', 'پیسې': 'paise',
      'اوبه': 'oba', 'ډوډۍ': 'dodai', 'چای': 'chai', 'کتاب': 'kitab', 'کیسه': 'kisa', 'دعا': 'dua',
      'پښتو': 'Pashto', 'پښتون': 'Pashtun', 'پښتانه': 'Pashtana', 'پاکستان': 'Pakistan',
      'پېښور': 'Peshawar', 'کابل': 'Kabul', 'کوټه': 'Quetta',
      'ویډیو': 'video', 'چینل': 'channel', 'سبسکرائب': 'subscribe', 'لائیک': 'like', 'شئیر': 'share', 'کمنټ': 'comment',
      'دی': 'day', 'ده': 'da', 'دي': 'di', 'یم': 'yam', 'یاست': 'yast',
      'وم': 'wam', 'وو': 'wo', 'وه': 'wa', 'کول': 'kawal', 'کوي': 'kawi', 'کوو': 'kawo',
      'کړه': 'kra', 'کړئ': 'kray', 'کړم': 'kram', 'کړی': 'karay', 'کړي': 'kari',
    },
    'sd-roman': {
      'مان': 'maan', 'آئون': 'aaun', 'آءٌ': 'aaun', 'تون': 'toon', 'توهان': 'tawhan', 'اوهان': 'awhan',
      'اسان': 'asan', 'هو': 'hoo', 'هوءَ': 'hua', 'هي': 'hee', 'اهي': 'uhe', 'اهو': 'uho', 'اها': 'uha',
      'هن': 'hin', 'هنن': 'hinan', 'ان': 'un', 'انهن': 'unhan', 'تنهن': 'tinhin',
      'منهنجو': 'muhinjo', 'منهنجي': 'muhinji', 'منهنجا': 'muhinja',
      'تنهنجو': 'tuhinjo', 'تنهنجي': 'tuhinji', 'تنهنجا': 'tuhinja',
      'توهانجو': 'tawhanjo', 'توهانجي': 'tawhanji', 'اسانجو': 'asanjo', 'اسانجي': 'asanji',
      'سندس': 'sandas', 'سندن': 'sandan', 'پنهنجو': 'panhinjo', 'پنهنجي': 'panhinji', 'پنهنجا': 'panhinja',
      'ڇا': 'cha', 'ڪيئن': 'kiyan', 'ڪٿي': 'kithe', 'ڪڏهن': 'kadhan', 'ڪهڙو': 'kehro', 'ڪهڙي': 'kehri',
      'ڇو': 'cho', 'ڪير': 'ker', 'ڪيترو': 'ketro', 'ڪيترا': 'ketra', 'آهي': 'aahe',
      'آهن': 'aahin', 'آهيان': 'aahiyan', 'آهيو': 'aahiyo', 'آهين': 'aaheen',
      'هئي': 'huyi', 'هئا': 'huya', 'هوس': 'hus', 'ناهي': 'naahe', 'ناهين': 'naaheen', 'نه': 'na',
      'ها': 'haan', 'هائو': 'haao', '۽': 'ain', 'ته': 'ta', 'جو': 'jo', 'جي': 'ji', 'جا': 'ja', 'جون': 'joon',
      'کي': 'khe', '۾': 'mein', 'تي': 'te', 'کان': 'khan', 'وٽ': 'wat', 'سان': 'saan', 'لاءِ': 'laai', 'لاء': 'laai',
      'پر': 'par', 'جيڪڏهن': 'jekadhan', 'ڇوڪر': 'chhokar', 'ڇوڪرو': 'chhokro', 'ڇوڪري': 'chhokri',
      'تڏهن': 'tadhan', 'جڏهن': 'jadhan', 'به': 'ba', 'ئي': 'ee', 'صرف': 'sirf', 'بس': 'bas', 'وري': 'wari',
      'ٿيندو': 'theendo', 'ٿيندي': 'theendi', 'ٿيندا': 'theenda', 'ٿي': 'thee', 'ٿيو': 'thiyo', 'ٿيا': 'thiya', 'ٿيڻ': 'theen',
      'ڪيو': 'kayo', 'ڪئي': 'kayi', 'ڪيا': 'kaya', 'ڪريو': 'kariyo', 'ڪري': 'kare', 'ڪرڻ': 'karan', 'ڪندس': 'kandas',
      'ڏس': 'dis', 'ڏسو': 'diso', 'ڏٺو': 'ditho', 'ڏسڻ': 'disan', 'ڏنو': 'dino', 'ڏيڻ': 'diyan',
      'ٻڌ': 'budh', 'ٻڌو': 'budho', 'ٻڌايو': 'budhayo', 'ٻڌائڻ': 'budhayan',
      'اچ': 'ach', 'اچو': 'acho', 'آيو': 'aayo', 'آئي': 'aayi', 'آيا': 'aaya', 'اچڻ': 'achan',
      'وڃ': 'wanj', 'وڃو': 'wanjo', 'ويو': 'wayo', 'وئي': 'wayi', 'ويا': 'waya', 'وڃڻ': 'wanjan',
      'هل': 'hal', 'هلو': 'halo', 'هليو': 'haliyo', 'سمجهه': 'samajh', 'سمجهو': 'samjho', 'سمجهڻ': 'samjhan',
      'کائڻ': 'khain', 'پيئڻ': 'piyan', 'لکڻ': 'likhan', 'پڙهڻ': 'parhan', 'سکڻ': 'sikhan', 'کڻڻ': 'khanan',
      'سگهجي': 'saghje', 'سگهو': 'sagho', 'گهرجي': 'ghurje', 'چيو': 'chayo', 'چون': 'chawan', 'چوندو': 'chawando',
      'سائين': 'sain', 'ڀاءُ': 'bhaau', 'ڀاء': 'bhaau', 'ڀين': 'bhen', 'امڙ': 'amar', 'ابو': 'abu',
      'دوستو': 'dosto', 'دوست': 'dost', 'يار': 'yaar', 'ماڻهو': 'maanhoo', 'ٻار': 'baar',
      'ڏاڍو': 'dadho', 'ڏاڍي': 'dadhi', 'تمام': 'tamam', 'گهڻو': 'ghano', 'گهڻي': 'ghani', 'گهڻا': 'ghana',
      'ٿورو': 'thoro', 'ٿوري': 'thori', 'سٺو': 'sutho', 'سٺي': 'suthi', 'سٺا': 'sutha', 'خراب': 'kharab',
      'وڏو': 'wado', 'وڏي': 'wadi', 'ننڍو': 'nandho', 'ننڍي': 'nandhi', 'نئون': 'naon', 'پراڻو': 'purano',
      'مٺو': 'mitho', 'مٺي': 'mithi', 'ڀلي': 'bhali', 'ڀليڪار': 'bhalikaar', 'خوش': 'khush',
      'مهرباني': 'mehrbani', 'شڪريا': 'shukriya', 'شڪريو': 'shukriyo', 'سلام': 'salam',
      'ڳالهه': 'gaalh', 'ڳالهيون': 'gaalhiyun', 'ڪم': 'kam', 'گهر': 'ghar', 'شهر': 'shehar', 'ڳوٺ': 'goth',
      'وقت': 'waqt', 'ڏينهن': 'deenh', 'رات': 'raat', 'اڄ': 'ajj', 'سڀاڻي': 'subhane', 'ڪالهه': 'kaalh',
      'هاڻي': 'haane', 'پهرين': 'pehrin', 'پوءِ': 'poe', 'پوء': 'poe', 'هتي': 'hite', 'اتي': 'ute',
      'سڀ': 'sabh', 'سڀني': 'sabhni', 'ڪجهه': 'kujh', 'ڪو': 'ko', 'ڪا': 'ka', 'ڪي': 'ke', 'هر': 'har',
      'هڪ': 'hik', 'ٻه': 'ba', 'ٽي': 'te', 'چار': 'chaar', 'پنج': 'panj', 'ڇهه': 'chhaha', 'ست': 'sat', 'اٺ': 'ath',
      'دل': 'dil', 'پاڻي': 'paani', 'ماني': 'maani', 'چانهه': 'chaanh', 'پيسا': 'paisa', 'زندگي': 'zindagi',
      'سنڌي': 'Sindhi', 'سنڌ': 'Sindh', 'ڪراچي': 'Karachi', 'حيدرآباد': 'Hyderabad', 'سکر': 'Sukkur',
      'ويڊيو': 'video', 'چينل': 'channel', 'سبسڪرائب': 'subscribe', 'لائڪ': 'like', 'شيئر': 'share', 'ڪمينٽ': 'comment',
    },
    'hi-roman': {
      'मैं': 'main', 'तुम': 'tum', 'आप': 'aap', 'हम': 'hum',
      'यह': 'yeh', 'ये': 'yeh', 'वह': 'woh', 'वो': 'woh',
      'मेरा': 'mera', 'मेरी': 'meri', 'मेरे': 'mere', 'हमारा': 'hamara',
      'तुम्हारा': 'tumhara', 'आपका': 'aapka', 'आपकी': 'aapki', 'आपके': 'aapke',
      'उसका': 'uska', 'उसकी': 'uski', 'इसका': 'iska', 'इसकी': 'iski',
      'क्या': 'kya', 'क्यों': 'kyun', 'कैसे': 'kaise', 'कहाँ': 'kahan',
      'कहां': 'kahan', 'कब': 'kab', 'कौन': 'kaun', 'कितना': 'kitna',
      'है': 'hai', 'हैं': 'hain', 'हूँ': 'hoon', 'हूं': 'hoon', 'हो': 'ho',
      'था': 'tha', 'थी': 'thi', 'थे': 'the', 'गा': 'ga', 'गी': 'gi', 'गे': 'ge',
      'नहीं': 'nahi', 'नही': 'nahi', 'ना': 'na', 'हाँ': 'haan', 'जी': 'ji',
      'और': 'aur', 'या': 'ya', 'लेकिन': 'lekin', 'मगर': 'magar',
      'क्योंकि': 'kyunki', 'अगर': 'agar', 'तो': 'to', 'भी': 'bhi',
      'ही': 'hi', 'में': 'mein', 'पर': 'par', 'से': 'se', 'को': 'ko',
      'का': 'ka', 'की': 'ki', 'के': 'ke', 'ने': 'ne', 'तक': 'tak',
      'साथ': 'saath', 'लिए': 'liye', 'बहुत': 'bahut', 'ज़्यादा': 'zyada',
      'ज्यादा': 'zyada', 'कम': 'kam', 'थोड़ा': 'thoda', 'अच्छा': 'achha',
      'अच्छी': 'achhi', 'अच्छे': 'achhe', 'बुरा': 'bura', 'ठीक': 'theek',
      'सही': 'sahi', 'गलत': 'galat', 'बड़ा': 'bada', 'छोटा': 'chhota',
      'नया': 'naya', 'पुराना': 'purana', 'सब': 'sab', 'कुछ': 'kuch',
      'कोई': 'koi', 'हर': 'har', 'सिर्फ': 'sirf', 'बस': 'bas',
      'अब': 'ab', 'अभी': 'abhi', 'आज': 'aaj', 'कल': 'kal',
      'फिर': 'phir', 'पहले': 'pehle', 'बाद': 'baad', 'यहाँ': 'yahan',
      'वहाँ': 'wahan', 'देखो': 'dekho', 'देखिए': 'dekhiye', 'सुनो': 'suno',
      'समझो': 'samjho', 'बताओ': 'batao', 'करो': 'karo', 'करना': 'karna',
      'करते': 'karte', 'होता': 'hota', 'रहा': 'raha', 'रही': 'rahi',
      'रहे': 'rahe', 'गया': 'gaya', 'गई': 'gayi', 'गए': 'gaye',
      'चाहिए': 'chahiye', 'सकते': 'sakte', 'सकता': 'sakta', 'दोस्त': 'dost',
      'दोस्तों': 'dosto', 'भाई': 'bhai', 'नमस्ते': 'namaste', 'धन्यवाद': 'dhanyawad',
      'शुक्रिया': 'shukriya', 'बात': 'baat', 'काम': 'kaam', 'समय': 'samay',
      'दुनिया': 'duniya', 'भारत': 'Bharat', 'वीडियो': 'video', 'चैनल': 'channel',
      'सब्सक्राइब': 'subscribe', 'लाइक': 'like', 'शेयर': 'share', 'कमेंट': 'comment',
    },
    'bn-roman': {
      'আমি': 'ami', 'তুমি': 'tumi', 'আপনি': 'apni', 'আমরা': 'amra',
      'তোমরা': 'tomra', 'আপনারা': 'apnara', 'সে': 'she', 'তারা': 'tara',
      'আমার': 'amar', 'তোমার': 'tomar', 'আপনার': 'apnar', 'আমাদের': 'amader',
      'তার': 'tar', 'তাদের': 'tader', 'এটা': 'eta', 'ওটা': 'ota',
      'কি': 'ki', 'কী': 'ki', 'কেন': 'keno', 'কেমন': 'kemon',
      'কোথায়': 'kothay', 'কখন': 'kokhon', 'কে': 'ke', 'কত': 'koto',
      'আছেন': 'achen', 'আছি': 'achi', 'আছো': 'acho', 'আছে': 'ache',
      'হয়': 'hoy', 'হবে': 'hobe', 'হয়েছে': 'hoyeche', 'ছিল': 'chilo',
      'না': 'na', 'নয়': 'noy', 'হ্যাঁ': 'haan', 'এবং': 'ebong',
      'আর': 'aar', 'কিন্তু': 'kintu', 'কারণ': 'karon', 'যদি': 'jodi',
      'তাহলে': 'tahole', 'খুব': 'khub', 'অনেক': 'onek', 'ভালো': 'bhalo',
      'খারাপ': 'kharap', 'ঠিক': 'thik', 'বড়': 'boro', 'ছোট': 'choto',
      'নতুন': 'notun', 'পুরানো': 'purano', 'সব': 'shob', 'কিছু': 'kichu',
      'কেউ': 'keu', 'শুধু': 'shudhu', 'এখন': 'ekhon', 'আজ': 'aaj',
      'কাল': 'kaal', 'আগে': 'aage', 'পরে': 'pore', 'এখানে': 'ekhane',
      'ওখানে': 'okhane', 'দেখুন': 'dekhun', 'দেখো': 'dekho', 'শুনুন': 'shunun',
      'বলুন': 'bolun', 'করুন': 'korun', 'করবো': 'korbo', 'করি': 'kori',
      'যাচ্ছি': 'jacchi', 'আসছি': 'aschi', 'বন্ধু': 'bondhu', 'বন্ধুরা': 'bondhura',
      'ভাই': 'bhai', 'বোন': 'bon', 'ধন্যবাদ': 'dhonnobad', 'স্বাগতম': 'shagotom',
      'সালাম': 'salam', 'নমস্কার': 'nomoshkar', 'কথা': 'kotha', 'কাজ': 'kaaj',
      'সময়': 'shomoy', 'মানুষ': 'manush', 'বাংলা': 'Bangla', 'বাংলাদেশ': 'Bangladesh',
      'ভিডিও': 'video', 'চ্যানেল': 'channel', 'সাবস্ক্রাইব': 'subscribe',
    },
    'mr-roman': {
      'मी': 'mi', 'तू': 'tu', 'तुम्ही': 'tumhi', 'आम्ही': 'aamhi',
      'आपण': 'aapan', 'तो': 'to', 'ती': 'ti', 'ते': 'te',
      'माझा': 'majha', 'माझी': 'majhi', 'माझे': 'majhe', 'तुमचा': 'tumcha',
      'आमचा': 'aamcha', 'काय': 'kay', 'कसे': 'kase', 'कसा': 'kasa',
      'कशी': 'kashi', 'कुठे': 'kuthe', 'केव्हा': 'kevha', 'का': 'ka',
      'कोण': 'kon', 'किती': 'kiti', 'आहे': 'aahe', 'आहेत': 'aahet',
      'आहोत': 'aahot', 'होता': 'hota', 'होती': 'hoti', 'होते': 'hote',
      'नाही': 'nahi', 'नको': 'nako', 'हो': 'ho', 'आणि': 'aani',
      'पण': 'pan', 'किंवा': 'kinva', 'कारण': 'karan', 'जर': 'jar',
      'तर': 'tar', 'खूप': 'khup', 'छान': 'chaan', 'चांगले': 'changale',
      'वाईट': 'wait', 'बरोबर': 'barobar', 'चूक': 'chook', 'मोठा': 'motha',
      'लहान': 'lahan', 'नवीन': 'naveen', 'जुने': 'june', 'सर्व': 'sarva',
      'काही': 'kahi', 'आता': 'aata', 'आज': 'aaj', 'उद्या': 'udya',
      'काल': 'kaal', 'इथे': 'ithe', 'तिथे': 'tithe', 'बघा': 'bagha',
      'ऐका': 'aika', 'सांगा': 'sanga', 'करा': 'kara', 'भाऊ': 'bhau',
      'मित्रांनो': 'mitranno', 'मित्र': 'mitra', 'नमस्कार': 'namaskar',
      'धन्यवाद': 'dhanyawad', 'आभार': 'aabhar', 'काम': 'kaam', 'वेळ': 'vel',
      'मराठी': 'Marathi', 'महाराष्ट्र': 'Maharashtra', 'व्हिडिओ': 'video', 'चॅनेल': 'channel',
    },
    'gu-roman': {
      'હું': 'hu', 'તું': 'tu', 'તમે': 'tame', 'અમે': 'ame',
      'આપણે': 'aapne', 'તે': 'te', 'તેઓ': 'teo', 'આ': 'aa',
      'મારું': 'maru', 'મારી': 'mari', 'મારા': 'mara', 'તમારું': 'tamaru',
      'અમારું': 'amaru', 'શું': 'shu', 'કેમ': 'kem', 'કેવી': 'kevi',
      'કેવા': 'keva', 'ક્યાં': 'kya', 'ક્યારે': 'kyare', 'કોણ': 'kon',
      'કેટલું': 'ketlu', 'છે': 'che', 'છો': 'cho', 'છું': 'chu',
      'છીએ': 'chiye', 'હતું': 'hatu', 'હતા': 'hata', 'હતી': 'hati',
      'નથી': 'nathi', 'ના': 'na', 'હા': 'haa', 'અને': 'ane',
      'પણ': 'pan', 'અથવા': 'athva', 'કારણ': 'karan', 'જો': 'jo',
      'તો': 'to', 'ખૂબ': 'khoob', 'ઘણું': 'ghanu', 'સરસ': 'saras',
      'સારું': 'saru', 'ખરાબ': 'kharab', 'સાચું': 'sachu', 'ખોટું': 'khotu',
      'મોટું': 'motu', 'નાનું': 'nanu', 'નવું': 'navu', 'જૂનું': 'junu',
      'બધા': 'badha', 'કંઈ': 'kai', 'હવે': 'have', 'આજે': 'aaje',
      'કાલે': 'kaale', 'અહીં': 'ahi', 'ત્યાં': 'tya', 'જુઓ': 'juo',
      'સાંભળો': 'sambhalo', 'કહો': 'kaho', 'કરો': 'karo', 'ભાઈ': 'bhai',
      'મિત્રો': 'mitro', 'મિત્ર': 'mitra', 'નમસ્તે': 'namaste', 'નમસ્કાર': 'namaskar',
      'આભાર': 'aabhar', 'ધન્યવાદ': 'dhanyawad', 'વાત': 'vaat', 'કામ': 'kaam',
      'સમય': 'samay', 'ગુજરાતી': 'Gujarati', 'ગુજરાત': 'Gujarat',
      'વિડિયો': 'video', 'ચેનલ': 'channel', 'સબ્સ્ક્રાઇબ': 'subscribe',
    },
    'te-roman': {
      'నేను': 'nenu', 'నువ్వు': 'nuvvu', 'మీరు': 'meeru', 'మనం': 'manam',
      'మేము': 'memu', 'అతను': 'atanu', 'ఆమె': 'aame', 'వారు': 'vaaru',
      'ఇది': 'idi', 'అది': 'adi', 'నా': 'naa', 'నీ': 'nee',
      'మీ': 'mee', 'మా': 'maa', 'మన': 'mana', 'ఏమిటి': 'emiti',
      'ఏం': 'em', 'ఎలా': 'ela', 'ఎక్కడ': 'ekkada', 'ఎప్పుడు': 'eppudu',
      'ఎందుకు': 'enduku', 'ఎవరు': 'evaru', 'ఎంత': 'enta', 'ఉంది': 'undi',
      'ఉన్నాను': 'unnanu', 'ఉన్నారు': 'unnaru', 'లేదు': 'ledu', 'కాదు': 'kaadu',
      'అవును': 'avunu', 'మరియు': 'mariyu', 'కానీ': 'kaani', 'ఎందుకంటే': 'endukante',
      'అయితే': 'ayite', 'చాలా': 'chala', 'బాగుంది': 'bagundi', 'మంచి': 'manchi',
      'చెడు': 'chedu', 'సరి': 'sari', 'పెద్ద': 'pedda', 'చిన్న': 'chinna',
      'కొత్త': 'kotta', 'పాత': 'paata', 'అందరూ': 'andaru', 'అన్నీ': 'anni',
      'కొంచెం': 'konchem', 'ఇప్పుడు': 'ippudu', 'ఈరోజు': 'ee roju', 'రేపు': 'repu',
      'నిన్న': 'ninna', 'ఇక్కడ': 'ikkada', 'అక్కడ': 'akkada', 'చూడండి': 'choodandi',
      'వినండి': 'vinandi', 'చెప్పండి': 'cheppandi', 'చేయండి': 'cheyandi', 'అన్న': 'anna',
      'తమ్ముడు': 'tammudu', 'మిత్రులారా': 'mitrulara', 'స్నేహితులారా': 'snehitulara',
      'నమస్కారం': 'namaskaram', 'ధన్యవాదాలు': 'dhanyavadalu', 'మాట': 'maata',
      'పని': 'pani', 'సమయం': 'samayam', 'తెలుగు': 'Telugu', 'వీడియో': 'video',
      'ఛానల్': 'channel', 'సబ్‌స్క్రైబ్': 'subscribe', 'లైక్': 'like', 'షేర్': 'share',
    },
    'ta-roman': {
      'நான்': 'naan', 'நீ': 'nee', 'நீங்கள்': 'neenga', 'நாம்': 'naam',
      'நாங்கள்': 'naanga', 'அவன்': 'avan', 'அவள்': 'aval', 'அவர்கள்': 'avanga',
      'இது': 'idhu', 'அது': 'adhu', 'என்': 'en', 'உன்': 'un',
      'உங்கள்': 'unga', 'எங்கள்': 'enga', 'என்ன': 'enna', 'எப்படி': 'eppadi',
      'எங்கே': 'enge', 'எப்போது': 'eppothu', 'ஏன்': 'yen', 'யார்': 'yaar',
      'எவ்வளவு': 'evvalavu', 'இருக்கு': 'irukku', 'இருக்கிறேன்': 'irukkiren',
      'இல்லை': 'illai', 'ஆம்': 'aam', 'ஆமா': 'aama', 'மற்றும்': 'matrum',
      'ஆனால்': 'aanal', 'ஏனென்றால்': 'yenendral', 'ரொம்ப': 'romba',
      'நல்ல': 'nalla', 'நல்லா': 'nalla', 'கெட்ட': 'ketta', 'சரி': 'sari',
      'பெரிய': 'periya', 'சிறிய': 'siriya', 'புதிய': 'pudhiya', 'பழைய': 'pazhaiya',
      'எல்லாம்': 'ellam', 'கொஞ்சம்': 'konjam', 'இப்போது': 'ippothu', 'இன்று': 'indru',
      'நாளை': 'naalai', 'நேற்று': 'netru', 'இங்கே': 'inge', 'அங்கே': 'ange',
      'பாருங்கள்': 'paarunga', 'கேளுங்கள்': 'kelunga', 'சொல்லுங்கள்': 'sollunga',
      'அண்ணா': 'anna', 'தம்பி': 'thambi', 'நண்பா': 'nanba', 'நண்பர்களே': 'nanbargale',
      'வணக்கம்': 'vanakkam', 'நன்றி': 'nandri', 'வேலை': 'velai', 'நேரம்': 'neram',
      'தமிழ்': 'Tamil', 'வீடியோ': 'video', 'சேனல்': 'channel',
    },
  };

  static final Map<String, Map<String, String>> _normalizedRegionalDictCache = {};

  static String _normalizeRegionalLookupKey(String s) {
    return s
        .replaceAll(
            RegExp(r'[\u064B-\u065F\u0670\u0640\u200B-\u200F\u202A-\u202E\u2066-\u2069]'),
            '')
        .replaceAll('ي', 'ی')
        .replaceAll('ى', 'ی')
        .replaceAll('ك', 'ک')
        .replaceAll('ه', 'ہ')
        .replaceAll('ة', 'ہ');
  }

  /// Applies curated regional common-word dictionary BEFORE phonetic transliteration
  /// (with automatic Arabic/Urdu Unicode normalization so ي/ی, ه/ہ, ك/ک & diacritics ALWAYS match!)
  static String _applyRegionalCommonWords(String input, String languageCode) {
    final dict = _regionalCommonWordMaps[languageCode];
    if (dict == null || dict.isEmpty) return input;
    final normDict = _normalizedRegionalDictCache.putIfAbsent(languageCode, () {
      final map = <String, String>{};
      dict.forEach((k, v) {
        map[k] = v;
        map.putIfAbsent(_normalizeRegionalLookupKey(k), () => v);
      });
      return map;
    });
    final punctRx = RegExp(r'^([^\p{L}\p{M}\p{N}]*)(.*?)([^\p{L}\p{M}\p{N}]*)$', unicode: true);
    return input.split('\n').map((line) {
      return line.split(RegExp(r'\s+')).map((tok) {
        if (tok.isEmpty) return '';
        final m = punctRx.firstMatch(tok);
        final pre = m?.group(1) ?? '';
        final core = m?.group(2) ?? tok;
        final suf = m?.group(3) ?? '';
        final rep = normDict[core] ?? normDict[_normalizeRegionalLookupKey(core)];
        if (rep != null) return '$pre$rep$suf';
        return tok;
      }).join(' ');
    }).join('\n');
  }

  /// Subtle Hinglish spelling preferences (keeps spoken Hindustani natural for Hindi/Hinglish creators)
  static String _applyHinglishStyleTweaks(String input) {
    const hinglishTweaks = <String, String>{
      'bohot': 'bahut',
      'kyunke': 'kyunki',
      'thora': 'thoda',
      'thori': 'thodi',
      'thore': 'thode',
      'bara': 'bada',
      'bari': 'badi',
      'bare': 'bade',
      'aik': 'ek',
      'wapis': 'wapas',
      'samajh': 'samajh',
      'pehle': 'pehle',
      'lekin': 'lekin',
      'balke': 'balki',
      'halanke': 'halanki',
      'taake': 'taki',
      'tareeqa': 'tarika',
      'tareeqe': 'tarike',
      'zaroori': 'zaruri',
      'zaroor': 'zarur',
      'shukriya': 'shukriya',
    };
    return input.replaceAllMapped(RegExp(r'\b[A-Za-z]+\b'), (m) {
      final word = m.group(0)!;
      final rep = hinglishTweaks[word.toLowerCase()];
      if (rep == null) return word;
      if (word[0] == word[0].toUpperCase() && rep[0] == rep[0].toLowerCase()) {
        return rep[0].toUpperCase() + rep.substring(1);
      }
      return rep;
    });
  }

  static String _finalizeRomanLineForLanguage(String input, String languageCode) {
    if (input.trim().isEmpty) return input;
    if (languageCode == 'ur-roman') {
      return _finalizeRomanUrduLine(input, languageCode: 'ur-roman');
    }
    // 1. Apply curated regional common-word dictionary first (Saraiki, Punjabi, Pashto, Sindhi, Hindi, Bengali, Marathi, Gujarati, Telugu, Tamil)
    String out = _applyRegionalCommonWords(input, languageCode);
    // 2. Fallback Indic/Dravidian phonetic romanizer for remaining unseen words (Gurmukhi, Devanagari, Bengali, Gujarati, Telugu, Tamil)
    if (RegExp(r'[\u0900-\u0D7F]').hasMatch(out)) {
      out = _indicToRoman(out);
    }
    // 3. Language-aware Perso-Arabic phonetic romanizer + diacritic cleaner + Zero-Leak ASCII safety net
    //    (Only apply Urdu-specific romanFixes on Urdu/Hinglish so Sindhi "asan"/"kam" & Pashto/Punjabi words stay 100% authentic!)
    final useUrduFixes = languageCode == 'hi-roman';
    out = _finalizeRomanUrduLine(
      out,
      languageCode: languageCode,
      applyUrduFixes: useUrduFixes,
    );
    if (languageCode == 'hi-roman') {
      out = _applyHinglishStyleTweaks(out);
    }
    return out;
  }

  static Future<void> _convertSrtToRomanLanguage(
    String srtPath,
    String languageCode,
  ) async {
    if (languageCode == 'ur-roman') {
      await _convertSrtToRomanUrdu(srtPath);
      return;
    }
    if (languageCode == 'hi-roman') {
      // Because hi-roman routes Whisper through 'ur' for exact Hindustani timing,
      // run the full 4,700+ word dictionary + Zero-Key English Loanword Auto-Detector,
      // plus Devanagari fallback (if any) & Hinglish style tweaks!
      await _convertSrtToRomanUrdu(srtPath);
      final captions = await loadCaptionsFromSrt(srtPath);
      if (captions.isEmpty) return;
      for (final cap in captions) {
        cap.text = _finalizeRomanLineForLanguage(cap.text, 'hi-roman');
      }
      await saveCaptionsToSrt(srtPath, captions);
      return;
    }
    final captions = await loadCaptionsFromSrt(srtPath);
    if (captions.isEmpty) return;
    for (final cap in captions) {
      cap.text = _finalizeRomanLineForLanguage(cap.text, languageCode);
    }
    await saveCaptionsToSrt(srtPath, captions);
  }

  /// Converts Urdu SRT lines using our 4,700+ word Pakistani Roman Urdu + English-in-Urdu engine,
  /// PLUS a Zero-Key Smart English Loanword Auto-Detector for any unseen English words written in Urdu script!
  static Future<void> _convertSrtToRomanUrdu(String srtPath) async {
    final captions = await loadCaptionsFromSrt(srtPath);
    if (captions.isEmpty) return;

    // Pass 1: Collect unique Urdu-script words not yet in our curated dictionary
    final unknownUrduWords = <String>{};
    final persoArabicRx = RegExp(
        r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]');
    for (final cap in captions) {
      if (persoArabicRx.hasMatch(cap.text)) {
        _urduToRoman(cap.text, outUnknownWords: unknownUrduWords);
      }
    }

    // Pass 2: If internet is available, auto-detect which unknown Urdu-script words are actually English loanwords
    // (e.g. "انٹر" -> "enter", "اٹیک" -> "attack", "پراٹیکٹ" -> "protect") via consonant-skeleton phonetic matching!
    Map<String, String> detectedEnglish = const {};
    if (unknownUrduWords.isNotEmpty) {
      detectedEnglish =
          await _detectOnlineEnglishLoanwords(unknownUrduWords.toList());
    }

    // Pass 3: Convert all captions cleanly with detected English words preserved in real English spelling
    for (final cap in captions) {
      cap.text = _finalizeRomanUrduLine(
        cap.text,
        extraEnglishMap: detectedEnglish,
      );
    }

    await saveCaptionsToSrt(srtPath, captions);
  }

  static String _consonantSkeleton(String s) {
    var out = s.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    out = out
        .replaceAll('ph', 'f')
        .replaceAll('ck', 'k')
        .replaceAll('qu', 'k')
        .replaceAll('x', 'ks')
        .replaceFirst(RegExp(r'^ps'), 's')
        .replaceFirst(RegExp(r'^kn'), 'n')
        .replaceFirst(RegExp(r'^wr'), 'r')
        .replaceAll('ch', 'c')
        .replaceAll('sh', 's')
        .replaceAll('th', 't')
        .replaceAll('gh', 'g')
        .replaceAll(RegExp(r'c(?=[eiy])'), 's')
        .replaceAll('c', 'k')
        .replaceAll('q', 'k')
        .replaceAll('z', 's')
        .replaceAll('v', 'w')
        .replaceAll(RegExp(r'g(?=[eiy])'), 'j')
        .replaceAll(RegExp(r'[aeiouhyw]'), '');
    return out.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m.group(1)!);
  }

  static int _levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    var prev = List<int>.generate(b.length + 1, (j) => j);
    for (int i = 1; i <= a.length; i++) {
      final curr = List<int>.filled(b.length + 1, 0);
      curr[0] = i;
      for (int j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        curr[j] = math.min(
          math.min(curr[j - 1] + 1, prev[j] + 1),
          prev[j - 1] + cost,
        );
      }
      prev = curr;
    }
    return prev[b.length];
  }

  static bool _isPhoneticEnglishLoanword(
    String romanPhonetic,
    String englishCandidate,
  ) {
    var en = englishCandidate.trim();
    if (en.toLowerCase().startsWith('to ')) {
      en = en.substring(3).trim();
    }
    if (!RegExp(r'^[A-Za-z][A-Za-z\-]{2,}$').hasMatch(en)) return false;
    final sk1 = _consonantSkeleton(romanPhonetic);
    final sk2 = _consonantSkeleton(en);
    if (sk1.length < 2 || sk2.length < 2) return false;
    if (sk1[0] != sk2[0]) return false;
    if (sk1 == sk2) return true;
    final dist = _levenshtein(sk1, sk2);
    final maxLen = math.max(sk1.length, sk2.length);
    return (1.0 - (dist / maxLen)) >= 0.74;
  }

  /// Zero-Key Online English Loanword Auto-Detector:
  /// Checks unknown Urdu-script words in batches and replaces ONLY genuine English loanwords
  /// (whose English translation sounds acoustically identical to the Urdu pronunciation),
  /// while leaving all native Urdu words untouched in Pakistani Roman Urdu!
  static Future<Map<String, String>> _detectOnlineEnglishLoanwords(
    List<String> unknownUrduWords,
  ) async {
    final result = <String, String>{};
    if (unknownUrduWords.isEmpty) return result;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    const batchSize = 35;

    try {
      for (int i = 0; i < unknownUrduWords.length; i += batchSize) {
        if (_cancelRequested) break;
        final batch = unknownUrduWords.sublist(
          i,
          (i + batchSize).clamp(0, unknownUrduWords.length),
        );
        try {
          final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
            'client': 'gtx',
            'sl': 'ur',
            'tl': 'en',
            'dt': 't',
            'q': batch.join('\n'),
          });
          final req = await client.getUrl(uri);
          req.headers.set('User-Agent', 'Mozilla/5.0');
          final res = await req.close().timeout(const Duration(seconds: 8));
          if (res.statusCode != 200) continue;

          final body = await res.transform(const Utf8Decoder(allowMalformed: true)).join();
          final decoded = jsonDecode(body);
          if (decoded is! List || decoded.isEmpty || decoded[0] is! List) {
            continue;
          }

          final translatedBuf = StringBuffer();
          for (final seg in decoded[0] as List) {
            if (seg is List && seg.isNotEmpty && seg[0] is String) {
              translatedBuf.write(seg[0] as String);
            }
          }

          final translatedLines = translatedBuf
              .toString()
              .replaceAll('\r\n', '\n')
              .split('\n');
          if (translatedLines.length != batch.length) continue;

          for (int j = 0; j < batch.length; j++) {
            final urduWord = batch[j];
            var enWord = translatedLines[j].trim();
            if (enWord.toLowerCase().startsWith('to ')) {
              enWord = enWord.substring(3).trim();
            }
            if (enWord.isEmpty) continue;
            final phonetic = _urduToRoman(urduWord);
            if (_isPhoneticEnglishLoanword(phonetic, enWord)) {
              result[urduWord] = enWord.toLowerCase();
            }
          }
        } catch (_) {
          // Offline or blocked -> gracefully keep offline dictionary + phonetic output
          break;
        }
      }
    } finally {
      client.close(force: true);
    }
    return result;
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

      final body = await res.transform(const Utf8Decoder(allowMalformed: true)).join();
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

  /// Cleans Unicode diacritics (e.g. from Google dt=rm), converts any leftover Urdu script,
  /// and normalizes academic transliterations into natural Pakistani Roman Urdu spelling.
  static String _finalizeRomanUrduLine(
    String input, {
    Map<String, String>? extraEnglishMap,
    String? languageCode,
    bool applyUrduFixes = true,
  }) {
    if (input.trim().isEmpty) return input;
    String s = input;

    // 1. Convert any remaining Urdu / Saraiki / Pashto / Sindhi / Arabic script characters
    // (including Arabic Supplement U+0750-U+077F such as ݙ/ݨ, Extended-A U+08A0-U+08FF, and Presentation Forms)
    final fullPersoArabicRx = RegExp(
        r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]');
    if (fullPersoArabicRx.hasMatch(s)) {
      s = _urduToRoman(
        s,
        extraEnglishMap: extraEnglishMap,
        languageCode: languageCode,
      );
    }
    if (RegExp(r'[\u0900-\u0D7F]').hasMatch(s)) {
      s = _indicToRoman(s);
    }

    // 2. Strip Unicode diacritics produced by academic romanizers (Google dt=rm etc.)
    const diacriticMap = <String, String>{
      'ā': 'a', 'Ā': 'A', 'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a',
      'ī': 'i', 'Ī': 'I', 'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
      'ū': 'u', 'Ū': 'U', 'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
      'ē': 'e', 'Ē': 'E', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
      'ō': 'o', 'Ō': 'O', 'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
      'ḍ': 'd', 'Ḍ': 'D', 'ṭ': 't', 'Ṭ': 'T', 'ṛ': 'r', 'Ṛ': 'R',
      'ṉ': 'n', 'ñ': 'n', 'ṅ': 'n', 'ṇ': 'n', 'Ñ': 'N',
      'ṣ': 's', 'Ṣ': 'S', 'ś': 'sh', 'Ś': 'Sh', 'š': 'sh',
      'ẓ': 'z', 'Ẓ': 'Z', 'ž': 'zh',
      'ḥ': 'h', 'Ḥ': 'H', 'ḫ': 'kh', 'ḵ': 'k', 'ġ': 'g', 'ğ': 'g',
      '‘': '', '’': "'", 'ʻ': '', 'ʾ': '', 'ʿ': '',
    };
    final sb = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final ch = s[i];
      sb.write(diacriticMap[ch] ?? ch);
    }
    s = sb.toString();

    // 3. Normalize common awkward Google-Translate romanizations to natural Pakistani Roman Urdu
    const romanFixes = <String, String>{
      'nahin': 'nahi', 'naheen': 'nahi', 'kyonki': 'kyunke',
      'kyunki': 'kyunke', 'kyon': 'kyun', 'bahut': 'bohot',
      'bahot': 'bohot', 'accha': 'achha', 'achchha': 'achha',
      'achi': 'achhi', 'ache': 'achhe', 'vidiyo': 'video',
      'veediyo': 'video', 'vidiyoz': 'videos', 'cainal': 'channel',
      'chainal': 'channel', 'sabsakraib': 'subscribe', 'sabskraib': 'subscribe',
      'kament': 'comment', 'kaments': 'comments', 'laik': 'like',
      'sheyar': 'share', 'mobail': 'mobile', 'kampyutar': 'computer',
      'intarnet': 'internet', 'saaftveyar': 'software', 'taimlain': 'timeline',
      'skrin': 'screen', 'parfekt': 'perfect', 'prablam': 'problem',
      'setings': 'settings', 'apdet': 'update', 'yutyub': 'YouTube',
      'gugal': 'Google', 'jeminai': 'Gemini', 'flatar': 'Flutter',
      'githab': 'GitHub', 'shukriyaa': 'shukriya', 'assalam-o-alaikum': 'Assalam o Alaikum',
      'as-salamu': 'Assalam', 'alaykum': 'Alaikum', 'vaqt': 'waqt',
      'vah': 'woh', 'yah': 'yeh', 'vahan': 'wahan',
      'vapis': 'wapis', 'vapas': 'wapis', 'sath': 'saath',
      'bat': 'baat', 'kam': 'kaam', 'nam': 'naam',
      'aj': 'aaj', 'ap': 'aap', 'ham': 'hum',
      'kuchh': 'kuch', 'zyadah': 'zyada', 'ziyada': 'zyada',
      'thoda': 'thora', 'thodi': 'thori', 'thode': 'thore',
      'bada': 'bara', 'badi': 'bari', 'bade': 'bare',
      'tarika': 'tareeqa', 'tareeka': 'tareeqa', 'masala': 'masla',
      'behatar': 'behtar', 'behatarin': 'behtareen', 'khubsurat': 'khoobsurat',
      'zaruri': 'zaroori', 'zarur': 'zaroor', 'shuruu': 'shuru',
      'khatm': 'khatam', 'duniyaa': 'duniya', 'samaj': 'samajh',
      'chahie': 'chahiye', 'dostoo': 'dosto', 'bhaai': 'bhai',
      'yaaar': 'yaar', 'fir': 'phir', 'siraf': 'sirf',
      'bilakul': 'bilkul', 'mushakil': 'mushkil', 'asan': 'asaan',
      'aasaan': 'asaan', 'pehale': 'pehle', 'pahle': 'pehle',
      'pahla': 'pehla', 'dusra': 'doosra', 'dusri': 'doosri',
      'dusre': 'doosre', 'tisra': 'teesra', 'akhiri': 'aakhri',
      'aakhiri': 'aakhri', 'piche': 'peeche', 'peechhe': 'peeche',
      'age': 'aage', 'oopar': 'upar', 'niche': 'neeche',
      'neechhe': 'neeche', 'ek': 'aik', 'hazar': 'hazaar',
      'karor': 'crore', 'vaise': 'waise', 'unhen': 'unhein',
      'inhen': 'inhein', 'hamen': 'hamein', 'tumhen': 'tumhein',
      'yahi': 'yehi', 'vahi': 'wohi', 'barish': 'baarish',
      'pani': 'paani', 'awaz': 'aawaz', 'tasvir': 'tasveer',
      'zindgi': 'zindagi', 'dostii': 'dosti', 'kamyabii': 'kamyabi',
      'pareshaan': 'pareshan', 'intezar': 'intezaar', 'istamal': 'istemal',
      'istimal': 'istemal', 'malum': 'maloom', 'taqriban': 'taqreeban',
      'yaqinan': 'yaqeenan', 'halanki': 'halanke', 'balki': 'balke',
      'taki': 'taake', 'varna': 'warna', 'filhal': 'filhaal',
      'antr': 'enter', 'antar': 'enter', 'atect': 'attack', 'ateek': 'attack',
      'ataik': 'attack', 'atreekt': 'attract', 'deefans': 'defense',
      'saikalooji': 'psychology', 'kanfeedans': 'confidence',
    };

    if (applyUrduFixes) {
      s = s.replaceAllMapped(RegExp(r'\b[A-Za-z][A-Za-z\-]*\b'), (m) {
        final word = m.group(0)!;
        final lower = word.toLowerCase();
        final rep = romanFixes[lower];
        if (rep == null) return word;
        if (word[0] == word[0].toUpperCase() && rep[0] == rep[0].toLowerCase()) {
          return rep[0].toUpperCase() + rep.substring(1);
        }
        return rep;
      });
    }

    // 4. Zero-Leak Roman Safety Net: strip any invisible bidi/joiner marks & any stray non-Latin script
    // characters so Urdu/Saraiki/Arabic alphabets can NEVER leak inside ABC Roman captions!
    s = s
        .replaceAll(RegExp(r'[\u200B\u200C\u200E\u200F\u202A-\u202E\u2066-\u2069\uFEFF]'), '')
        .replaceAll(
            RegExp(r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\u0900-\u0D7F\uFB50-\uFDFF\uFE70-\uFEFF]'),
            '');

    return s.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  }

  /// High-Accuracy Offline Pakistani Urdu -> Roman Urdu Engine
  /// (220+ multi-word phrases + 4,700+ curated Urdu & English-in-Urdu words + suffix stemmer + smart phonetic engine)
  static String _urduToRoman(
    String input, {
    Map<String, String>? extraEnglishMap,
    Set<String>? outUnknownWords,
    String? languageCode,
  }) {
    const phraseMap = <String, String>{
      'کوئی مسئلہ نہیں': 'koi masla nahi', 'زیادہ سے زیادہ': 'zyada se zyada', 'ایچ ٹی ایم ایل': 'HTML',
      'وعلیکم السلام': 'Walaikum Assalam', 'کوئی بات نہیں': 'koi baat nahi', 'السلام علیکم': 'Assalam o Alaikum',
      'پراپرٹی پینل': 'property panel', 'بین الاقوامی': 'bain-ul-aqwami', 'پی ٹی سی ایل': 'PTCL',
      'ان شاء اللہ': 'InshaAllah', 'ما شاء اللہ': 'MashaAllah', 'اس کے علاوہ': 'is ke ilawa',
      'آہستہ آہستہ': 'ahista ahista', 'یوٹیوب چینل': 'YouTube channel', 'پاور پوائنٹ': 'PowerPoint',
      'گوگل ڈرائیو': 'Google Drive', 'گرین اسکرین': 'green screen', 'سرمایہ کاری': 'sarmayakari',
      'ایم پی تھری': 'MP3', 'اطمینان بخش': 'itminan bakhsh', 'سبحان اللہ': 'SubhanAllah',
      'بیک گراؤنڈ': 'background', 'ہوم اسکرین': 'home screen', 'اسمارٹ فون': 'smartphone',
      'اس سے پہلے': 'is se pehle', 'اسی وجہ سے': 'isi wajah se', 'ہو جائے گا': 'ho jayega',
      'ہو جائے گی': 'ho jayegi', 'موبائل فون': 'mobile phone', 'بلو اسکرین': 'blue screen',
      'اسلام آباد': 'Islamabad', 'فری لانسنگ': 'freelancing', 'ایف پی ایس': 'FPS',
      'سی ایس ایس': 'CSS', 'ایم پی فور': 'MP4', 'بھائی چارہ': 'bhaichara',
      'حیرت انگیز': 'hairat-angez', 'امن و امان': 'aman-o-amaan', 'حوصلہ افزا': 'hausla afza',
      'ہائی لائٹس': 'highlights', 'اسکرین شاٹ': 'screenshot', 'ایپلی کیشن': 'application',
      'پورٹ فولیو': 'portfolio', 'الحمد للہ': 'Alhamdulillah', 'جزاک اللہ': 'JazakAllah',
      'اللہ حافظ': 'Allah Hafiz', 'اے پی آئی': 'API', 'ٹائم لائن': 'timeline',
      'ہوم سکرین': 'home screen', 'سب ٹائٹلز': 'subtitles', 'وائس اوور': 'voiceover',
      'سافٹ ویئر': 'software', 'وائی فائی': 'Wi-Fi', 'رومن اردو': 'Roman Urdu',
      'اس کے بعد': 'is ke baad', 'اس کی وجہ': 'is ki wajah', 'تھوڑی دیر': 'thori der',
      'دوسری بار': 'doosri baar', 'بہت شکریہ': 'bohot shukriya', 'ساتھ ساتھ': 'saath saath',
      'جلدی جلدی': 'jaldi jaldi', 'آ جائے گا': 'aa jayega', 'آ جائے گی': 'aa jayegi',
      'بیل آئیکن': 'bell icon', 'پلے اسٹور': 'Play Store', 'فل اسکرین': 'full screen',
      'فیصل آباد': 'Faisalabad', 'اے ٹی ایم': 'ATM', 'فری لانسر': 'freelancer',
      'کرایہ دار': 'kirayedar', 'یو پی ایس': 'UPS', 'یو ایس بی': 'USB',
      'سی پی ایم': 'CPM', 'آر پی ایم': 'RPM', 'ایس آر ٹی': 'SRT',
      'پی این جی': 'PNG', 'پی ڈی ایف': 'PDF', 'فائدہ مند': 'faidamand',
      'تجربہ کار': 'tajurbakar', 'قابل قبول': 'qabil-e-qubool', 'صاف ستھرا': 'saaf suthra',
      'ٹیلی ویژن': 'television', 'دیکھ بھال': 'dekh-bhaal', 'نظم و ضبط': 'nazm-o-zabt',
      'خوش اخلاق': 'khush ikhlaq', 'پریشان کن': 'pareshan kun', 'تھمب نیلز': 'thumbnails',
      'سکرین شاٹ': 'screenshot', 'ایزی پیسہ': 'EasyPaisa', 'ٹرائی پوڈ': 'tripod',
      'سافٹ باکس': 'softbox', 'ٹائم ٹیبل': 'timetable', 'ایس ای او': 'SEO',
      'خدا حافظ': 'Khuda Hafiz', 'بسم اللہ': 'Bismillah', 'فی الحال': 'filhaal',
      'شارٹ کٹس': 'shortcuts', 'تھمب نیل': 'thumbnail', 'سب ٹائٹل': 'subtitle',
      'واٹس ایپ': 'WhatsApp', 'کم سے کم': 'kam se kam', 'پہلی بار': 'pehli baar',
      'آخری بار': 'aakhri baar', 'تھینک یو': 'thank you', 'مکمل طور': 'mukammal taur',
      'واچ ٹائم': 'watch time', 'ڈاؤن لوڈ': 'download', 'ویب سائٹ': 'website',
      'ڈیٹا بیس': 'database', 'رشتہ دار': 'rishtedar', 'ذمہ داری': 'zimmedari',
      'جے پی جی': 'JPG', 'اے پی کے': 'APK', 'لا محدود': 'la-mehdood',
      'نقصان دہ': 'nuqsandeh', 'تسلی بخش': 'tasalli-bakhsh', 'ہفتہ وار': 'haftawar',
      'جان بوجھ': 'jaan boojh', 'بھول چوک': 'bhool chook', 'خوش مزاج': 'khush mizaj',
      'مایوس کن': 'mayoos kun', 'حیران کن': 'hairan kun', 'عبرت ناک': 'ibratnaak',
      'تکلیف دہ': 'takleefdeh', 'خوش آئند': 'khush aaind', 'ٹیلی نار': 'Telenor',
      'رنگ لائٹ': 'ring light', 'پلے ہیڈ': 'playhead', 'کی بورڈ': 'keyboard',
      'شارٹ کٹ': 'shortcut', 'لیپ ٹاپ': 'laptop', 'اسی طرح': 'isi tarah',
      'کسی طرح': 'kisi tarah', 'کچھ دیر': 'kuch der', 'ایک بار': 'aik baar',
      'بہر حال': 'beharhaal', 'خاص طور': 'khaas taur', 'عام طور': 'aam taur',
      'آپس میں': 'aapas mein', 'بار بار': 'baar baar', 'الگ الگ': 'alag alag',
      'چلا گیا': 'chala gaya', 'چلی گئی': 'chali gayi', 'چلے گئے': 'chale gaye',
      'لاگ آؤٹ': 'log out', 'سائن ان': 'sign in', 'سائن اپ': 'sign up',
      'نیٹ ورک': 'network', 'آن لائن': 'online', 'ذمہ دار': 'zimmedar',
      'بات چیت': 'baat cheet', 'آئی فون': 'iPhone', 'سام سنگ': 'Samsung',
      'پری سیٹ': 'preset', 'کی فریم': 'keyframe', 'ان میوٹ': 'unmute',
      'ورک فلو': 'workflow', 'آرام دہ': 'aaramdeh', 'صحت مند': 'sehatmand',
      'موم بتی': 'mombatti', 'ہائی وے': 'highway', 'جاز کیش': 'JazzCash',
      'سادہ پے': 'SadaPay', 'کی ورڈز': 'keywords', 'ہیش ٹیگ': 'hashtag',
      'کیش بیک': 'cashback', 'آن ٹائم': 'on time', 'فیس بک': 'Facebook',
      'ٹک ٹاک': 'TikTok', 'کس طرح': 'kis tarah', 'جس طرح': 'jis tarah',
      'اس طرح': 'is tarah', 'ہر طرح': 'har tarah', 'ہر روز': 'har roz',
      'ہر بار': 'har baar', 'ملے گا': 'milega', 'ملے گی': 'milegi',
      'پڑے گا': 'parega', 'پڑے گی': 'paregi', 'ہو گیا': 'ho gaya',
      'ہو گئی': 'ho gayi', 'ہو گئے': 'ho gaye', 'اپ لوڈ': 'upload',
      'لاگ ان': 'log in', 'بیک اپ': 'backup', 'میک بک': 'MacBook',
      'ایچ پی': 'HP', 'ای میل': 'email', 'جی میل': 'Gmail',
      'آؤٹ پٹ': 'output', 'پاپ اپ': 'popup', 'جے ایس': 'JS',
      'کیپ کٹ': 'CapCut', 'پلگ ان': 'plugin', 'ایچ ڈی': 'HD',
      'فور کے': '4K', 'ان گنت': 'anginat', 'نرم دل': 'naram dil',
      'میک اپ': 'makeup', 'سیٹ اپ': 'setup', 'کی ورڈ': 'keyword',
      'موک اپ': 'mockup', 'گٹ ہب': 'GitHub', 'ہر دن': 'har din',
      'سو مچ': 'so much', 'دے دو': 'de do', 'لے لو': 'le lo',
      'کر دو': 'kar do', 'کر لو': 'kar lo', 'ان پٹ': 'input',
      'ان ڈو': 'undo', 'ری ڈو': 'redo', 'ٹی وی': 'TV',
      'سی وی': 'CV',
      'ری ایکٹ': 'react', 'ری ایکشن': 'reaction', 'ریلیشن شپ': 'relationship', 'بی رول': 'B-roll',
      'پلیٹ فارم': 'platform', 'یو آر ایل': 'URL', 'ری نیم': 'rename', 'آف کورس': 'of course',
      'سی ٹی آر': 'CTR',
    };

    const wordMap = <String, String>{
      'السلام': 'Assalam', 'علیکم': 'Alaikum', 'وعلیکم': 'Walaikum', 'انشاءاللہ': 'InshaAllah',
      'انشااللہ': 'InshaAllah', 'ماشاءاللہ': 'MashaAllah', 'الحمدللہ': 'Alhamdulillah', 'سبحان': 'Subhan',
      'اللہ': 'Allah', 'خدا': 'Khuda', 'حافظ': 'Hafiz', 'بسم': 'Bismillah',
      'آمین': 'Ameen', 'بھائی': 'bhai', 'بھائیو': 'bhaiyo', 'بھائیوں': 'bhaiyon',
      'بہن': 'behan', 'بہنوں': 'behnon', 'دوست': 'dost', 'دوستو': 'dosto',
      'دوستوں': 'doston', 'یار': 'yaar', 'یارو': 'yaaro', 'شکریہ': 'shukriya',
      'مہربانی': 'meherbani', 'معاف': 'maaf', 'معذرت': 'maazrat', 'خوش': 'khush',
      'خوشی': 'khushi', 'آمدید': 'aamdeed', 'سلام': 'salam', 'اور': 'aur',
      'ہے': 'hai', 'ہیں': 'hain', 'ہو': 'ho', 'ہوں': 'hoon',
      'تھا': 'tha', 'تھی': 'thi', 'تھے': 'the', 'تھیں': 'thin',
      'کو': 'ko', 'کا': 'ka', 'کی': 'ki', 'کے': 'ke',
      'میں': 'main', 'پر': 'par', 'پہ': 'pe', 'پے': 'pe',
      'سے': 'se', 'نے': 'ne', 'یہ': 'yeh', 'وہ': 'woh',
      'اس': 'is', 'ان': 'un', 'اسے': 'ise', 'انہیں': 'unhein',
      'انھیں': 'unhein', 'اسکا': 'iska', 'اسکی': 'iski', 'اسکے': 'iske',
      'انکا': 'unka', 'انکی': 'unki', 'انکے': 'unke', 'میرا': 'mera',
      'میری': 'meri', 'میرے': 'mere', 'مجھے': 'mujhe', 'مجھ': 'mujh',
      'ہم': 'hum', 'ہمارا': 'hamara', 'ہماری': 'hamari', 'ہمارے': 'hamare',
      'ہمیں': 'hamein', 'آپ': 'aap', 'آپکا': 'aapka', 'آپکی': 'aapki',
      'آپکے': 'aapke', 'آپکو': 'aapko', 'تم': 'tum', 'تمہارا': 'tumhara',
      'تمہاری': 'tumhari', 'تمہارے': 'tumhare', 'تمہیں': 'tumhein', 'تجھے': 'tujhe',
      'تیرا': 'tera', 'تیری': 'teri', 'تیرے': 'tere', 'اپنا': 'apna',
      'اپنی': 'apni', 'اپنے': 'apne', 'خود': 'khud', 'نہیں': 'nahi',
      'نہ': 'na', 'نا': 'na', 'مت': 'mat', 'بھی': 'bhi',
      'تو': 'to', 'اب': 'ab', 'ابھی': 'abhi', 'جب': 'jab',
      'تب': 'tab', 'تک': 'tak', 'پھر': 'phir', 'یا': 'ya',
      'کہ': 'ke', 'جو': 'jo', 'جس': 'jis', 'جن': 'jin',
      'جسے': 'jise', 'جنہیں': 'jinhein', 'جہاں': 'jahan', 'جیسے': 'jaise',
      'جیسا': 'jaisa', 'جیسی': 'jaisi', 'ویسے': 'waise', 'ویسا': 'waisa',
      'ویسی': 'waisi', 'ایسے': 'aise', 'ایسا': 'aisa', 'ایسی': 'aisi',
      'اسی': 'isi', 'وہی': 'wohi', 'یہی': 'yehi', 'یہاں': 'yahan',
      'وہاں': 'wahan', 'ادھر': 'idhar', 'کیا': 'kya', 'کیوں': 'kyun',
      'کیسے': 'kaise', 'کیسا': 'kaisa', 'کیسی': 'kaisi', 'کب': 'kab',
      'کہاں': 'kahan', 'کون': 'kaun', 'کونسا': 'kaunsa', 'کونسی': 'kaunsi',
      'کونسے': 'kaunse', 'کتنا': 'kitna', 'کتنی': 'kitni', 'کتنے': 'kitne',
      'کس': 'kis', 'کسی': 'kisi', 'کوئی': 'koi', 'کچھ': 'kuch',
      'سب': 'sab', 'سارا': 'saara', 'ساری': 'saari', 'سارے': 'saare',
      'ہر': 'har', 'صرف': 'sirf', 'بس': 'bas', 'بالکل': 'bilkul',
      'لیکن': 'lekin', 'مگر': 'magar', 'اگر': 'agar', 'کیونکہ': 'kyunke',
      'تاکہ': 'taake', 'ورنہ': 'warna', 'حالانکہ': 'halanke', 'بلکہ': 'balke',
      'یعنی': 'yaani', 'مثلا': 'maslan', 'شاید': 'shayad', 'ضرور': 'zaroor',
      'ضروری': 'zaroori', 'لازمی': 'lazmi', 'واقعی': 'waqai', 'دراصل': 'darasal',
      'اصلی': 'asli', 'نقلی': 'naqli', 'فلحال': 'filhaal', 'فورا': 'foran',
      'اچانک': 'achanak', 'ہمیشہ': 'hamesha', 'کبھی': 'kabhi', 'اکثر': 'aksar',
      'دوبارہ': 'dobara', 'مزید': 'mazeed', 'پہلے': 'pehle', 'پہلا': 'pehla',
      'پہلی': 'pehli', 'بعد': 'baad', 'ساتھ': 'saath', 'پاس': 'paas',
      'بغیر': 'baghair', 'علاوہ': 'ilawa', 'لیے': 'liye', 'لئے': 'liye',
      'بجائے': 'bajaye', 'ذریعے': 'zariye', 'طرف': 'taraf', 'طرح': 'tarah',
      'بارے': 'baare', 'اندر': 'andar', 'باہر': 'bahar', 'اوپر': 'upar',
      'نیچے': 'neeche', 'آگے': 'aage', 'پیچھے': 'peeche', 'سامنے': 'samne',
      'درمیان': 'darmiyan', 'بیچ': 'beech', 'قریب': 'qareeb', 'دور': 'door',
      'واپس': 'wapis', 'سیدھا': 'seedha', 'الٹا': 'ulta', 'ہاں': 'haan',
      'جی': 'ji', 'ٹھیک': 'theek', 'صحیح': 'sahi', 'غلط': 'ghalat',
      'سچ': 'sach', 'جھوٹ': 'jhooth', 'البتہ': 'albatta', 'چنانچہ': 'chunanche',
      'لہذا': 'lehaza', 'باوجود': 'bawajood', 'مطابق': 'mutabiq', 'خلاف': 'khilaf',
      'بابت': 'babat', 'تقریبا': 'taqreeban', 'یقینا': 'yaqeenan', 'کر': 'kar',
      'کرنا': 'karna', 'کرتا': 'karta', 'کرتی': 'karti', 'کرتے': 'karte',
      'کرو': 'karo', 'کریں': 'karein', 'کرے': 'kare', 'کروں': 'karoon',
      'کرکے': 'karke', 'کرنے': 'karne', 'کرنی': 'karni', 'کئے': 'kiye',
      'کیے': 'kiye', 'ہونا': 'hona', 'ہوتا': 'hota', 'ہوتی': 'hoti',
      'ہوتے': 'hote', 'ہونے': 'hone', 'ہوا': 'hua', 'ہوئی': 'hui',
      'ہوئے': 'hue', 'ہوگا': 'hoga', 'ہوگی': 'hogi', 'ہونگے': 'honge',
      'ہوگیا': 'ho gaya', 'ہوگئی': 'ho gayi', 'ہوگئے': 'ho gaye', 'جا': 'ja',
      'جانا': 'jana', 'جاتا': 'jata', 'جاتی': 'jati', 'جاتے': 'jate',
      'جانے': 'jane', 'جاؤ': 'jao', 'جائیں': 'jayein', 'جائے': 'jaye',
      'جاؤں': 'jaoon', 'گیا': 'gaya', 'گئی': 'gayi', 'گئے': 'gaye',
      'آ': 'aa', 'آنا': 'aana', 'آتا': 'aata', 'آتی': 'aati',
      'آتے': 'aate', 'آنے': 'aane', 'آؤ': 'aao', 'آئیں': 'aayein',
      'آئے': 'aaye', 'آیا': 'aaya', 'آئی': 'aayi', 'رہ': 'reh',
      'رہنا': 'rehna', 'رہتا': 'rehta', 'رہتی': 'rehti', 'رہتے': 'rehte',
      'رہا': 'raha', 'رہی': 'rahi', 'رہے': 'rahe', 'رہو': 'raho',
      'دیکھ': 'dekh', 'دیکھنا': 'dekhna', 'دیکھتا': 'dekhta', 'دیکھتی': 'dekhti',
      'دیکھتے': 'dekhte', 'دیکھو': 'dekho', 'دیکھیں': 'dekhein', 'دیکھا': 'dekha',
      'دیکھی': 'dekhi', 'دیکھے': 'dekhe', 'دکھا': 'dikha', 'دکھانا': 'dikhana',
      'دکھاتا': 'dikhata', 'دکھاؤ': 'dikhao', 'دکھایا': 'dikhaya', 'دکھائیں': 'dikhaein',
      'بتا': 'bata', 'بتانا': 'batana', 'بتاتا': 'batata', 'بتاتی': 'batati',
      'بتاتے': 'batate', 'بتاؤ': 'batao', 'بتائیں': 'batayein', 'بتایا': 'bataya',
      'بتائی': 'batayi', 'بتاؤں': 'bataoon', 'سمجھ': 'samajh', 'سمجھنا': 'samajhna',
      'سمجھتا': 'samajhta', 'سمجھتی': 'samajhti', 'سمجھتے': 'samajhte', 'سمجھو': 'samjho',
      'سمجھا': 'samjha', 'سمجھی': 'samjhi', 'سمجھانا': 'samjhana', 'سمجھایا': 'samjhaya',
      'چاہیے': 'chahiye', 'چاہئے': 'chahiye', 'چاہتا': 'chahta', 'چاہتی': 'chahti',
      'چاہتے': 'chahte', 'چاہو': 'chaho', 'چاہیں': 'chahein', 'چاہا': 'chaha',
      'مل': 'mil', 'ملنا': 'milna', 'ملتا': 'milta', 'ملتی': 'milti',
      'ملتے': 'milte', 'ملا': 'mila', 'ملی': 'mili', 'ملے': 'mile',
      'لو': 'lo', 'لینا': 'lena', 'لیتا': 'leta', 'لیتی': 'leti',
      'لیتے': 'lete', 'لیا': 'liya', 'لی': 'li', 'لیں': 'lein',
      'لوں': 'loon', 'دو': 'do', 'دینا': 'dena', 'دیتا': 'deta',
      'دیتی': 'deti', 'دیتے': 'dete', 'دیا': 'diya', 'دی': 'di',
      'دیں': 'dein', 'دوں': 'doon', 'رکھ': 'rakh', 'رکھنا': 'rakhna',
      'رکھتا': 'rakhta', 'رکھتی': 'rakhti', 'رکھتے': 'rakhte', 'رکھو': 'rakho',
      'رکھا': 'rakha', 'رکھی': 'rakhi', 'بنا': 'bana', 'بنانا': 'banana',
      'بناتا': 'banata', 'بناتی': 'banati', 'بناتے': 'banate', 'بناؤ': 'banao',
      'بنائیں': 'banayein', 'بنایا': 'banaya', 'بنائی': 'banayi', 'بن': 'ban',
      'بننا': 'banna', 'بنتا': 'banta', 'بنتی': 'banti', 'بنتے': 'bante',
      'لگ': 'lag', 'لگنا': 'lagna', 'لگتا': 'lagta', 'لگتی': 'lagti',
      'لگتے': 'lagte', 'لگا': 'laga', 'لگی': 'lagi', 'لگے': 'lage',
      'لگانا': 'lagana', 'لگاتا': 'lagata', 'لگاؤ': 'lagao', 'لگایا': 'lagaya',
      'لگائی': 'lagayi', 'چل': 'chal', 'چلنا': 'chalna', 'چلتا': 'chalta',
      'چلتی': 'chalti', 'چلتے': 'chalte', 'چلا': 'chala', 'چلی': 'chali',
      'چلو': 'chalo', 'چلانا': 'chalana', 'چلائیں': 'chalayein', 'بول': 'bol',
      'بولنا': 'bolna', 'بولتا': 'bolta', 'بولتی': 'bolti', 'بولتے': 'bolte',
      'بولو': 'bolo', 'بولا': 'bola', 'بولی': 'boli', 'بولیں': 'bolein',
      'سن': 'sun', 'سننا': 'sunna', 'سنتا': 'sunta', 'سنتی': 'sunti',
      'سنتے': 'sunte', 'سنو': 'suno', 'سنا': 'suna', 'سنی': 'suni',
      'سنائیں': 'sunayein', 'لکھ': 'likh', 'لکھنا': 'likhna', 'لکھتا': 'likhta',
      'لکھتی': 'likhti', 'لکھتے': 'likhte', 'لکھو': 'likho', 'لکھا': 'likha',
      'لکھی': 'likhi', 'لکھیں': 'likhein', 'پڑھ': 'parh', 'پڑھنا': 'parhna',
      'پڑھتا': 'parhta', 'پڑھتی': 'parhti', 'پڑھتے': 'parhte', 'پڑھو': 'parho',
      'پڑھا': 'parha', 'پڑھی': 'parhi', 'پڑ': 'par', 'پڑتا': 'parta',
      'پڑتی': 'parti', 'پڑتے': 'parte', 'پڑے': 'pare', 'پڑا': 'para',
      'پڑی': 'pari', 'سیکھ': 'seekh', 'سیکھنا': 'seekhna', 'سیکھتا': 'seekhta',
      'سیکھو': 'seekho', 'سیکھا': 'seekha', 'سیکھیں': 'seekhein', 'سکھانا': 'sikhana',
      'سکھایا': 'sikhaya', 'سکتے': 'sakte', 'سکتا': 'sakta', 'سکتی': 'sakti',
      'سکیں': 'sakein', 'سکا': 'saka', 'سکی': 'saki', 'سوچ': 'soch',
      'سوچنا': 'sochna', 'سوچتا': 'sochta', 'سوچتی': 'sochti', 'سوچتے': 'sochte',
      'سوچو': 'socho', 'سوچا': 'socha', 'سوچیں': 'sochein', 'پوچھ': 'puch',
      'پوچھنا': 'puchna', 'پوچھتا': 'puchta', 'پوچھو': 'pucho', 'پوچھا': 'pucha',
      'پوچھیں': 'puchein', 'رک': 'ruk', 'رکنا': 'rukna', 'رکتا': 'rukta',
      'رکو': 'ruko', 'رکا': 'ruka', 'روک': 'rok', 'روکنا': 'rokna',
      'روکو': 'roko', 'نکل': 'nikal', 'نکلنا': 'nikalna', 'نکلتا': 'nikalta',
      'نکلا': 'nikla', 'نکال': 'nikaal', 'نکالنا': 'nikaalna', 'نکالو': 'nikaalo',
      'نکالا': 'nikaala', 'ڈال': 'daal', 'ڈالنا': 'daalna', 'ڈالتا': 'daalta',
      'ڈالو': 'daalo', 'ڈالا': 'daala', 'ڈالیں': 'daalein', 'کھول': 'khol',
      'کھولنا': 'kholna', 'کھولو': 'kholo', 'کھولا': 'khola', 'کھلا': 'khula',
      'کھلی': 'khuli', 'بند': 'band', 'شروع': 'shuru', 'ختم': 'khatam',
      'بھیج': 'bhej', 'بھیجنا': 'bhejna', 'بھیجو': 'bhejo', 'بھیجا': 'bheja',
      'بھیجیں': 'bhejein', 'پکڑ': 'pakar', 'پکڑنا': 'pakarna', 'پکڑو': 'pakro',
      'پکڑا': 'pakra', 'چھوڑ': 'chhor', 'چھوڑنا': 'chhorna', 'چھوڑو': 'chhoro',
      'چھوڑا': 'chhora', 'بدل': 'badal', 'بدلنا': 'badalna', 'بدلتا': 'badalta',
      'بدلا': 'badla', 'تبدیل': 'tabdeel', 'تبدیلی': 'tabdeeli', 'اٹک': 'atak',
      'اٹکنا': 'atakna', 'اٹکا': 'atka', 'چپک': 'chipak', 'چپکنا': 'chipakna',
      'کہہ': 'keh', 'کہنا': 'kehna', 'کہتا': 'kehta', 'کہتی': 'kehti',
      'کہتے': 'kehte', 'کہا': 'kaha', 'کہو': 'kaho', 'کہیں': 'kahein',
      'جانتا': 'jaanta', 'جانتی': 'jaanti', 'جانتے': 'jaante', 'جاننا': 'jaanna',
      'جاناں': 'jaanan', 'پتا': 'pata', 'پتہ': 'pata', 'معلوم': 'maloom',
      'استعمال': 'istemal', 'کوشش': 'koshish', 'انتظار': 'intezaar', 'شامل': 'shamil',
      'تلاش': 'talash', 'پسند': 'pasand', 'نفرت': 'nafrat', 'محبت': 'mohabbat',
      'پیار': 'pyar', 'یاد': 'yaad', 'بھول': 'bhool', 'بھولنا': 'bhoolna',
      'بچ': 'bach', 'بچنا': 'bachna', 'بچانا': 'bachana', 'ہٹا': 'hata',
      'ہٹانا': 'hatana', 'ہٹاؤ': 'hatao', 'ہٹایا': 'hataya', 'جوڑ': 'jor',
      'جوڑنا': 'jorna', 'کاٹ': 'kaat', 'کاٹنا': 'kaatna', 'دبا': 'daba',
      'دبانا': 'dabana', 'دباؤ': 'dabao', 'کھینچ': 'kheench', 'کھینچنا': 'kheenchna',
      'بڑھ': 'barh', 'بڑھنا': 'barhna', 'بڑھانا': 'barhana', 'گھٹانا': 'ghatana',
      'پہنچ': 'pohanch', 'پہنچنا': 'pohanchna', 'پہنچا': 'pohancha', 'بیٹھ': 'baith',
      'بیٹھنا': 'baithna', 'بیٹھو': 'baitho', 'بیٹھا': 'baitha', 'اٹھ': 'uth',
      'اٹھنا': 'uthna', 'اٹھا': 'utha', 'اٹھانا': 'uthana', 'سونا': 'sona',
      'جاگنا': 'jaagna', 'کھا': 'kha', 'کھانا': 'khana', 'کھاتا': 'khata',
      'کھاؤ': 'khao', 'پی': 'pi', 'پینا': 'peena', 'پیتا': 'peeta',
      'لا': 'la', 'لانا': 'lana', 'لایا': 'laya', 'لاؤ': 'lao',
      'بھر': 'bhar', 'بھرنا': 'bharna', 'مر': 'mar', 'مرنا': 'marna',
      'جینا': 'jeena', 'ہنسنا': 'hansna', 'رونا': 'rona', 'لڑنا': 'larna',
      'جیتنا': 'jeetna', 'ہارنا': 'haarna', 'ماننا': 'maanna', 'مان': 'maan',
      'مانو': 'maano', 'بہت': 'bohot', 'زیادہ': 'zyada', 'تھوڑا': 'thora',
      'تھوڑی': 'thori', 'تھوڑے': 'thore', 'کم': 'kam', 'بڑا': 'bara',
      'بڑی': 'bari', 'بڑے': 'bare', 'چھوٹا': 'chhota', 'چھوٹی': 'chhoti',
      'چھوٹے': 'chhote', 'نیا': 'naya', 'نئی': 'nayi', 'نئے': 'naye',
      'پرانا': 'purana', 'پرانی': 'purani', 'پرانے': 'purane', 'اچھا': 'achha',
      'اچھی': 'achhi', 'اچھے': 'achhe', 'برا': 'bura', 'بری': 'buri',
      'برے': 'bure', 'خراب': 'kharab', 'بہتر': 'behtar', 'بہترین': 'behtareen',
      'زبردست': 'zabardast', 'شاندار': 'shandar', 'کمال': 'kamal', 'خوبصورت': 'khoobsurat',
      'پیارا': 'pyara', 'پیاری': 'pyari', 'پیارے': 'pyare', 'مشکل': 'mushkil',
      'آسان': 'asaan', 'آسانی': 'aasani', 'تیز': 'tez', 'آہستہ': 'ahista',
      'جلدی': 'jaldi', 'جلد': 'jald', 'دیر': 'der', 'پورا': 'poora',
      'پوری': 'poori', 'پورے': 'poore', 'آدھا': 'aadha', 'آدھی': 'aadhi',
      'الگ': 'alag', 'خاص': 'khaas', 'عام': 'aam', 'مکمل': 'mukammal',
      'سادہ': 'sada', 'صاف': 'saaf', 'گہرا': 'gehra', 'ہلکا': 'halka',
      'بھاری': 'bhari', 'گرم': 'garam', 'ٹھنڈا': 'thanda', 'میٹھا': 'meetha',
      'تازہ': 'taza', 'خالی': 'khali', 'بھرا': 'bhara', 'تیار': 'tayyar',
      'مفت': 'muft', 'سستا': 'sasta', 'مہنگا': 'mehnga', 'پریشان': 'pareshan',
      'حیران': 'hairan', 'مضبوط': 'mazboot', 'کمزور': 'kamzor', 'لمبا': 'lamba',
      'لمبی': 'lambi', 'اونچا': 'ooncha', 'نیچا': 'neecha', 'سخت': 'sakht',
      'نرم': 'naram', 'پتلا': 'patla', 'موٹا': 'mota', 'سفید': 'safed',
      'کالا': 'kaala', 'کالی': 'kaali', 'لال': 'laal', 'نیلا': 'neela',
      'ہرا': 'hara', 'سبز': 'sabz', 'پیلا': 'peela', 'ایک': 'aik',
      'تین': 'teen', 'چار': 'chaar', 'پانچ': 'paanch', 'چھ': 'chhe',
      'سات': 'saat', 'آٹھ': 'aath', 'نو': 'nau', 'دس': 'das',
      'گیارہ': 'gyarah', 'بارہ': 'barah', 'تیرہ': 'terah', 'چودہ': 'chaudah',
      'پندرہ': 'pandrah', 'سولہ': 'solah', 'سترہ': 'satrah', 'اٹھارہ': 'atharah',
      'انیس': 'unnees', 'بیس': 'bees', 'پچیس': 'pachees', 'تیس': 'tees',
      'چالیس': 'chalees', 'پچاس': 'pachaas', 'ساٹھ': 'saath', 'ستر': 'sattar',
      'نوے': 'nawwe', 'سو': 'sau', 'ہزار': 'hazaar', 'لاکھ': 'lakh',
      'کروڑ': 'crore', 'دوسرا': 'doosra', 'دوسری': 'doosri', 'دوسرے': 'doosre',
      'تیسرا': 'teesra', 'تیسری': 'teesri', 'چوتھا': 'chautha', 'پانچواں': 'paanchwan',
      'آخری': 'aakhri', 'اگلا': 'agla', 'اگلی': 'agli', 'اگلے': 'agle',
      'پچھلا': 'pichla', 'پچھلی': 'pichli', 'پچھلے': 'pichle', 'آج': 'aaj',
      'کل': 'kal', 'پرسوں': 'parson', 'دن': 'din', 'رات': 'raat',
      'صبح': 'subah', 'دوپہر': 'dopehar', 'شام': 'shaam', 'ہفتہ': 'hafta',
      'ہفتے': 'hafte', 'مہینہ': 'mahina', 'مہینے': 'mahine', 'سال': 'saal',
      'وقت': 'waqt', 'منٹ': 'minute', 'سیکنڈ': 'second', 'گھنٹہ': 'ghanta',
      'گھنٹے': 'ghante', 'لمحہ': 'lamha', 'زمانہ': 'zamana', 'تاریخ': 'tareekh',
      'بات': 'baat', 'باتیں': 'baatein', 'باتوں': 'baaton', 'کام': 'kaam',
      'نام': 'naam', 'جگہ': 'jagah', 'چیز': 'cheez', 'چیزیں': 'cheezein',
      'چیزوں': 'cheezon', 'طریقہ': 'tareeqa', 'طریقے': 'tareeqe', 'مسئلہ': 'masla',
      'مسائل': 'masail', 'حل': 'hal', 'وجہ': 'wajah', 'مطلب': 'matlab',
      'سوال': 'sawal', 'سوالات': 'sawalaat', 'جواب': 'jawab', 'خیال': 'khayal',
      'یقین': 'yaqeen', 'امید': 'umeed', 'خواب': 'khwab', 'کہانی': 'kahani',
      'کہانیاں': 'kahaniyan', 'خبر': 'khabar', 'خبریں': 'khabrein', 'معلومات': 'maloomat',
      'تجربہ': 'tajurba', 'فائدہ': 'faida', 'فائدے': 'faide', 'نقصان': 'nuqsan',
      'قیمت': 'qeemat', 'پیسہ': 'paisa', 'پیسے': 'paise', 'روپے': 'rupay',
      'روپیہ': 'rupiya', 'دنیا': 'duniya', 'پاکستان': 'Pakistan', 'انڈیا': 'India',
      'لاہور': 'Lahore', 'کراچی': 'Karachi', 'اسلام': 'Islam', 'آباد': 'abad',
      'ملک': 'mulk', 'شہر': 'shehar', 'گاؤں': 'gaon', 'گھر': 'ghar',
      'کمرہ': 'kamra', 'کمرے': 'kamre', 'سڑک': 'sarak', 'بازار': 'bazaar',
      'دکان': 'dukaan', 'دفتر': 'daftar', 'سکول': 'school', 'اسکول': 'school',
      'کالج': 'college', 'یونیورسٹی': 'university', 'کتاب': 'kitaab', 'کتابیں': 'kitaabein',
      'لوگ': 'log', 'لوگوں': 'logon', 'انسان': 'insaan', 'آدمی': 'aadmi',
      'عورت': 'aurat', 'لڑکا': 'larka', 'لڑکی': 'larki', 'بچہ': 'bacha',
      'بچے': 'bache', 'بچوں': 'bachon', 'ماں': 'maa', 'باپ': 'baap',
      'والد': 'walid', 'والدہ': 'walida', 'بیٹا': 'beta', 'بیٹی': 'beti',
      'بیوی': 'biwi', 'شوہر': 'shohar', 'خاندان': 'khandan', 'دل': 'dil',
      'دماغ': 'dimagh', 'سر': 'sar', 'آنکھ': 'aankh', 'آنکھیں': 'aankhein',
      'ہاتھ': 'haath', 'پاؤں': 'paon', 'منہ': 'munh', 'کان': 'kaan',
      'آواز': 'aawaz', 'پانی': 'paani', 'چائے': 'chai', 'روٹی': 'roti',
      'موسم': 'mausam', 'بارش': 'baarish', 'دھوپ': 'dhoop', 'آگ': 'aag',
      'زمین': 'zameen', 'آسمان': 'aasman', 'سورج': 'sooraj', 'چاند': 'chaand',
      'تارے': 'taare', 'گاڑی': 'gaari', 'رنگ': 'rang', 'تصویر': 'tasveer',
      'تصویریں': 'tasveerein', 'لفظ': 'lafz', 'الفاظ': 'alfaaz', 'جملہ': 'jumla',
      'جملے': 'jumle', 'زبان': 'zuban', 'اردو': 'Urdu', 'انگلش': 'English',
      'رومن': 'Roman', 'ہندی': 'Hindi', 'عربی': 'Arabic', 'پنجابی': 'Punjabi',
      'نمبر': 'number', 'حصہ': 'hissa', 'حصے': 'hisse', 'شکل': 'shakal',
      'زندگی': 'zindagi', 'موت': 'maut', 'صحت': 'sehat', 'بیماری': 'beemari',
      'علاج': 'ilaaj', 'دوائی': 'dawai', 'محنت': 'mehnat', 'کامیابی': 'kamyabi',
      'کامیاب': 'kamyab', 'ناکام': 'nakaam', 'امتحان': 'imtehan', 'نتیجہ': 'nateeja',
      'فیصلہ': 'faisla', 'وعدہ': 'waada', 'عزت': 'izzat', 'شرم': 'sharam',
      'غصہ': 'ghussa', 'ڈر': 'dar', 'خوف': 'khauf', 'سکون': 'sukoon',
      'آرام': 'aaram', 'تکلیف': 'takleef', 'درد': 'dard', 'مدد': 'madad',
      'سہارا': 'sahara', 'تعلق': 'taaluq', 'رشتہ': 'rishta', 'شادی': 'shaadi',
      'دعوت': 'dawat', 'سفر': 'safar', 'راستہ': 'rasta', 'راستے': 'raste',
      'منزل': 'manzil', 'شوق': 'shauq', 'عادت': 'aadat', 'قانون': 'qanoon',
      'حکومت': 'hukoomat', 'سیاست': 'siyasat', 'کاروبار': 'karobar', 'نوکری': 'naukri',
      'تنخواہ': 'tankhwah', 'ویڈیو': 'video', 'ویڈیوز': 'videos', 'چینل': 'channel',
      'سبسکرائب': 'subscribe', 'لائک': 'like', 'شیئر': 'share', 'شئیر': 'share',
      'کمنٹ': 'comment', 'کمنٹس': 'comments', 'بیل': 'bell', 'آئیکن': 'icon',
      'تھمب': 'thumb', 'نیل': 'nail', 'ویوز': 'views', 'واچ': 'watch',
      'ٹائم': 'time', 'موبائل': 'mobile', 'فون': 'phone', 'کمپیوٹر': 'computer',
      'لیپ': 'lap', 'ٹاپ': 'top', 'سافٹ': 'soft', 'ویئر': 'ware',
      'سافٹویئر': 'software', 'ایپ': 'app', 'ایپلیکیشن': 'application', 'انٹرنیٹ': 'internet',
      'وائی': 'Wi', 'فائی': 'Fi', 'یوٹیوب': 'YouTube', 'گوگل': 'Google',
      'جیمنائی': 'Gemini', 'فیس': 'Face', 'بک': 'book', 'واٹس': 'Whats',
      'انسٹاگرام': 'Instagram', 'ٹک': 'Tik', 'ٹاک': 'Tok', 'گٹ': 'Git',
      'ہب': 'Hub', 'فلٹر': 'Flutter', 'لائن': 'line', 'مارکر': 'marker',
      'مارکرز': 'markers', 'پلے': 'play', 'ہیڈ': 'head', 'کیپشن': 'caption',
      'کیپشنز': 'captions', 'ٹائٹل': 'title', 'آڈیو': 'audio', 'میوزک': 'music',
      'ساؤنڈ': 'sound', 'وائس': 'voice', 'مائیک': 'mic', 'کیمرہ': 'camera',
      'اسکرین': 'screen', 'سکرین': 'screen', 'ہوم': 'home', 'بٹن': 'button',
      'کلک': 'click', 'ٹیکسٹ': 'text', 'فونٹ': 'font', 'کلر': 'color',
      'ایڈیٹنگ': 'editing', 'ایڈیٹر': 'editor', 'پروجیکٹ': 'project', 'ایکسپورٹ': 'export',
      'امپورٹ': 'import', 'ڈاؤن': 'down', 'لوڈ': 'load', 'اپ': 'up',
      'اپڈیٹ': 'update', 'سیٹنگ': 'setting', 'سیٹنگز': 'settings', 'آپشن': 'option',
      'آپشنز': 'options', 'فیچر': 'feature', 'فیچرز': 'features', 'پرفیکٹ': 'perfect',
      'سپیلنگ': 'spelling', 'مسٹیک': 'mistake', 'مسٹیکس': 'mistakes', 'پرابلم': 'problem',
      'رزلٹ': 'result', 'کوالٹی': 'quality', 'فائل': 'file', 'فولڈر': 'folder',
      'سسٹم': 'system', 'پروفیشنل': 'professional', 'ڈیزائن': 'design', 'گرافک': 'graphic',
      'فوٹوشاپ': 'Photoshop', 'پریمیئر': 'Premiere', 'پرو': 'Pro', 'شارٹ': 'short',
      'کٹ': 'cut', 'بورڈ': 'board', 'کسٹم': 'custom', 'سروس': 'service',
      'اے': 'A', 'ایم': 'M', 'کوڈ': 'code', 'بگ': 'bug',
      'فکس': 'fix', 'لک': 'look', 'پالش': 'polish', 'سجیشن': 'suggestion',
      'سجیشنز': 'suggestions', 'چینج': 'change', 'چینجز': 'changes', 'مینولی': 'manually',
      'ایکشن': 'action', 'ریپوزیٹری': 'repository', 'پبلک': 'public', 'پرائیویٹ': 'private',
      'انسٹال': 'install', 'رن': 'run', 'اٹیچ': 'attach', 'پراپرٹی': 'property',
      'پینل': 'panel', 'تھینک': 'thank', 'یو': 'you', 'مچ': 'much',
      'سٹل': 'still', 'پلیز': 'please', 'اوکے': 'okay', 'سوری': 'sorry',
      'ہیلو': 'hello', 'ہائے': 'hi', 'بائے': 'bye', 'پرسنٹ': 'percent',
      'فیصد': 'feesad', 'مور': 'more', 'اٹریکٹو': 'attractive', 'لنک': 'link',
      'ویب': 'web', 'سائٹ': 'site', 'اکاؤنٹ': 'account', 'پاسورڈ': 'password',
      'لاگ': 'log', 'آؤٹ': 'out', 'آن': 'on', 'آف': 'off',
      'فری': 'free', 'آنلائن': 'online', 'آفلائن': 'offline', 'نیٹ': 'net',
      'ورک': 'work', 'ڈیٹا': 'data', 'سپیڈ': 'speed', 'فاسٹ': 'fast',
      'سلو': 'slow', 'لیئر': 'layer', 'لیئرز': 'layers', 'فریم': 'frame',
      'کروما': 'chroma', 'بلر': 'blur', 'ماسک': 'mask', 'ایفیکٹ': 'effect',
      'ایفیکٹس': 'effects', 'ٹیمپلیٹ': 'template', 'پریویو': 'preview', 'گراؤنڈ': 'ground',
      'تھیم': 'theme', 'ڈارک': 'dark', 'لائٹ': 'light', 'موڈ': 'mode',
      'وسپر': 'Whisper', 'ماڈل': 'model', 'ٹول': 'tool', 'ٹولز': 'tools',
      'بہرکیف': 'beharkaif', 'تاہم': 'taham', 'چونکہ': 'chunkay', 'جبکہ': 'jabke',
      'خواہ': 'khwah', 'بشرطیکہ': 'basharteka', 'سوائے': 'siwaye', 'بنیادی': 'bunyadi',
      'لازما': 'lazman', 'عموما': 'umooman', 'خصوصا': 'khusoosan', 'قدرتی': 'qudrati',
      'فطری': 'fitri', 'عارضی': 'aarzi', 'مستقل': 'mustaqil', 'مناسب': 'munasib',
      'نامناسب': 'namunasib', 'ممکن': 'mumkin', 'ناممکن': 'namumkin', 'واضح': 'wazeh',
      'مختصر': 'mukhtasar', 'تفصیل': 'tafseel', 'تفصیلی': 'tafseeli', 'ادھورا': 'adhoora',
      'ادھوری': 'adhoori', 'برابر': 'barabar', 'مختلف': 'mukhtalif', 'یکساں': 'yaksan',
      'اکٹھا': 'ikatha', 'اکٹھے': 'ikathe', 'علیحدہ': 'alehda', 'اکیلا': 'akela',
      'اکیلی': 'akeli', 'اکیلے': 'akele', 'تنہا': 'tanha', 'تنہائی': 'tanhai',
      'خاموش': 'khamosh', 'خاموشی': 'khamoshi', 'چپ': 'chup', 'شور': 'shor',
      'ہنگامہ': 'hangama', 'تیزی': 'tezi', 'سست': 'sust', 'سستی': 'susti',
      'چست': 'chust', 'ہوشیار': 'hoshiyar', 'بیوقوف': 'bewaqoof', 'بےوقوف': 'bewaqoof',
      'عقل': 'aqal', 'عقلمند': 'aqalmand', 'سمجھدار': 'samajhdar', 'نادان': 'nadan',
      'معصوم': 'masoom', 'چالاک': 'chalak', 'ایماندار': 'imandar', 'دیانتدار': 'diyanatdar',
      'بےایمان': 'beimaan', 'سچا': 'sacha', 'سچی': 'sachi', 'سچے': 'sache',
      'جھوٹا': 'jhootha', 'جھوٹی': 'jhoothi', 'مخلص': 'mukhlis', 'وفادار': 'wafadar',
      'بےوفا': 'bewafa', 'مہربان': 'meherban', 'رحمدل': 'rehamdil', 'ظالم': 'zalim',
      'بےرحم': 'bereham', 'بہادر': 'bahadur', 'بزدل': 'buzdil', 'ڈرپوک': 'darpok',
      'نڈر': 'nidar', 'خوددار': 'khuddar', 'مغرور': 'maghroor', 'غرور': 'ghuroor',
      'تکبر': 'takabbur', 'عاجزی': 'aajizi', 'عاجز': 'aajiz', 'صبر': 'sabar',
      'شکر': 'shukar', 'حوصلہ': 'hausla', 'ہمت': 'himmat', 'جذبہ': 'jazba',
      'جذبات': 'jazbaat', 'جذباتی': 'jazbati', 'احساس': 'ehsaas', 'احساسات': 'ehsaasaat',
      'محسوس': 'mehsoos', 'توجہ': 'tawajjo', 'دھیان': 'dhyan', 'فکر': 'fikar',
      'فکرمند': 'fikarmand', 'بےفکر': 'befikar', 'اطمینان': 'itminan', 'مطمئن': 'mutmain',
      'بےچین': 'bechain', 'بےچینی': 'bechaini', 'اداس': 'udaas', 'اداسی': 'udaasi',
      'غم': 'gham', 'غمگین': 'ghamgeen', 'دکھ': 'dukh', 'دکھی': 'dukhi',
      'سکھ': 'sukh', 'چین': 'chain', 'پچھتاوا': 'pachtawa', 'افسوس': 'afsos',
      'شرمندگی': 'sharmindagi', 'شرمندہ': 'sharminda', 'حسد': 'hasad', 'جلن': 'jalan',
      'لالچ': 'lalach', 'لالچی': 'lalchi', 'قناعت': 'qanaat', 'سخاوت': 'sakhawat',
      'سخی': 'sakhi', 'کنجوس': 'kanjoos', 'ناراض': 'naraz', 'ناراضگی': 'narazgi',
      'راضی': 'razi', 'خفا': 'khafa', 'حیرت': 'hairat', 'عجیب': 'ajeeb',
      'غریب': 'ghareeb', 'امیر': 'ameer', 'دولت': 'daulat', 'دولتمند': 'daulatmand',
      'غربت': 'ghurbat', 'مجبور': 'majboor', 'مجبوری': 'majboori', 'آزاد': 'azaad',
      'آزادی': 'azaadi', 'قید': 'qaid', 'قیدی': 'qaidi', 'غلام': 'ghulam',
      'مالک': 'malik', 'نوکر': 'naukar', 'ملازم': 'mulazim', 'ملازمت': 'mulazimat',
      'افسر': 'afsar', 'باس': 'boss', 'مجھکو': 'mujhko', 'تجھکو': 'tujhko',
      'تمکو': 'tumko', 'ہمکو': 'humko', 'انکو': 'unko', 'اسکو': 'isko',
      'جسکو': 'jisko', 'کسکو': 'kisko', 'مجھسے': 'mujhse', 'تمسے': 'tumse',
      'انھوں': 'unhon', 'انہوں': 'unhon', 'جنہوں': 'jinhon', 'کسنے': 'kisne',
      'جسنے': 'jisne', 'دونوں': 'donon', 'تینوں': 'teenon', 'چاروں': 'charon',
      'پانچوں': 'panchon', 'سبھی': 'sabhi', 'کئی': 'kai', 'بعض': 'baaz',
      'کافی': 'kaafi', 'بےشمار': 'beshumar', 'لاکھوں': 'lakhon', 'ہزاروں': 'hazaaron',
      'سینکڑوں': 'sainkron', 'درجنوں': 'darjanon', 'گنا': 'guna', 'دگنا': 'dugna',
      'تگنا': 'tigna', 'چوگنا': 'chauguna', 'ذرا': 'zara', 'آپس': 'aapas',
      'باہمی': 'bahami', 'انفرادی': 'infiradi', 'اجتماعی': 'ijtimai', 'مجموعی': 'majmui',
      'خرید': 'khareed', 'خریدنا': 'khareedna', 'خریدتا': 'khareedta', 'خریدتے': 'khareedte',
      'خریدو': 'khareedo', 'خریدا': 'khareeda', 'خریدی': 'khareedi', 'خریدیں': 'khareedein',
      'بیچنا': 'bechna', 'بیچتا': 'bechta', 'بیچتے': 'bechte', 'بیچو': 'becho',
      'بیچا': 'becha', 'بیچی': 'bechi', 'بیچیں': 'bechein', 'کما': 'kama',
      'کمانا': 'kamana', 'کماتا': 'kamata', 'کماتے': 'kamate', 'کماؤ': 'kamao',
      'کمایا': 'kamaya', 'کمائی': 'kamai', 'کمائیں': 'kamayein', 'خرچ': 'kharch',
      'خرچہ': 'kharcha', 'خرچے': 'kharche', 'بچت': 'bachat', 'بچا': 'bacha',
      'بچایا': 'bachaya', 'بچاؤ': 'bachao', 'بچائیں': 'bachayein', 'پڑھانا': 'parhana',
      'پڑھاتا': 'parhata', 'پڑھاتے': 'parhate', 'پڑھائی': 'parhai', 'پڑھیں': 'parhein',
      'سکھا': 'sikha', 'سکھاتا': 'sikhata', 'سکھاؤ': 'sikhao', 'سکھائیں': 'sikhayein',
      'پکا': 'paka', 'پکانا': 'pakana', 'پکاتا': 'pakata', 'پکاتی': 'pakati',
      'پکاؤ': 'pakao', 'پکایا': 'pakaya', 'پکائی': 'pakayi', 'دھو': 'dho',
      'دھونا': 'dhona', 'دھوتا': 'dhota', 'دھویا': 'dhoya', 'دھوئی': 'dhoyi',
      'توڑ': 'tor', 'توڑنا': 'torna', 'توڑتا': 'torta', 'توڑو': 'toro',
      'توڑا': 'tora', 'توڑی': 'tori', 'ٹوٹ': 'toot', 'ٹوٹنا': 'tootna',
      'ٹوٹا': 'toota', 'ٹوٹی': 'tooti', 'ٹوٹے': 'toote', 'جڑ': 'jur',
      'جڑنا': 'jurna', 'جڑا': 'jura', 'جڑی': 'juri', 'جڑے': 'jure',
      'جوڑا': 'jora', 'جوڑی': 'jori', 'مار': 'maar', 'مارنا': 'marna',
      'مارتا': 'maarta', 'مارو': 'maaro', 'مارا': 'maara', 'ماری': 'maari',
      'مرا': 'mara', 'مری': 'mari', 'مرے': 'mare', 'گر': 'gir',
      'گرنا': 'girna', 'گرتا': 'girta', 'گرا': 'gira', 'گری': 'giri',
      'گرے': 'gire', 'گرانا': 'girana', 'گرایا': 'giraya', 'اڑ': 'ur',
      'اڑنا': 'urna', 'اڑتا': 'urta', 'اڑا': 'ura', 'اڑانا': 'urana',
      'اڑایا': 'uraya', 'تیر': 'tair', 'تیرنا': 'tairna', 'دوڑ': 'daur',
      'دوڑنا': 'daurna', 'دوڑتا': 'daurta', 'دوڑا': 'daura', 'بھاگ': 'bhaag',
      'بھاگنا': 'bhaagna', 'بھاگتا': 'bhaagta', 'بھاگا': 'bhaaga', 'بھاگی': 'bhaagi',
      'بھاگو': 'bhaago', 'بھگانا': 'bhagana', 'گھوم': 'ghoom', 'گھومنا': 'ghoomna',
      'گھومتا': 'ghoomta', 'گھوما': 'ghooma', 'گھمانا': 'ghumana', 'گھمایا': 'ghumaya',
      'گھماؤ': 'ghumao', 'پھرنا': 'phirna', 'پھرتا': 'phirta', 'ٹھہر': 'thehar',
      'ٹھہرنا': 'theharna', 'ٹھہرو': 'thehro', 'ٹھہرا': 'thehra', 'رکی': 'ruki',
      'رکے': 'ruke', 'روکا': 'roka', 'روکی': 'roki', 'روکیں': 'rokein',
      'جاگ': 'jaag', 'جاگتا': 'jaagta', 'جاگا': 'jaaga', 'جاگو': 'jaago',
      'جگانا': 'jagana', 'جگایا': 'jagaya', 'سوتا': 'sota', 'سوتی': 'soti',
      'سوتے': 'sote', 'سویا': 'soya', 'سوئی': 'soyi', 'سوئے': 'soye',
      'سوؤ': 'soo', 'سلانا': 'sulana', 'لیٹ': 'lait', 'لیٹنا': 'laitna',
      'لیٹا': 'laita', 'لیٹی': 'laiti', 'اٹھی': 'uthi', 'اٹھے': 'uthe',
      'اٹھو': 'utho', 'اٹھایا': 'uthaya', 'اٹھاؤ': 'uthao', 'اٹھائیں': 'uthayein',
      'بیٹھی': 'baithi', 'بیٹھے': 'baithe', 'بیٹھیں': 'baithein', 'بٹھانا': 'bithana',
      'بٹھایا': 'bithaya', 'چلاتا': 'chalata', 'چلاتی': 'chalati', 'چلاتے': 'chalate',
      'چلایا': 'chalaya', 'چلائی': 'chalayi', 'چلاؤ': 'chalao', 'موڑ': 'mor',
      'موڑنا': 'morna', 'موڑا': 'mora', 'مڑ': 'mur', 'مڑنا': 'murna',
      'مڑا': 'mura', 'پلٹ': 'palat', 'پلٹنا': 'palatna', 'پلٹا': 'palta',
      'لوٹ': 'laut', 'لوٹنا': 'lautna', 'لوٹا': 'lauta', 'لوٹانا': 'lautana',
      'لوٹایا': 'lautaya', 'پہنچی': 'pohanchi', 'پہنچے': 'pohanche', 'پہنچیں': 'pohanchein',
      'پہنچانا': 'pohanchana', 'پہنچایا': 'pohanchaya', 'بھجوا': 'bhijwa', 'بھجوانا': 'bhijwana',
      'بھجوایا': 'bhijwaya', 'منگوا': 'mangwa', 'منگوانا': 'mangwana', 'منگوایا': 'mangwaya',
      'مانگ': 'maang', 'مانگنا': 'maangna', 'مانگتا': 'maangta', 'مانگا': 'maanga',
      'مانگو': 'maango', 'بنوا': 'banwa', 'بنوانا': 'banwana', 'بنوایا': 'banwaya',
      'کروا': 'karwa', 'کروانا': 'karwana', 'کروایا': 'karwaya', 'کرواؤ': 'karwao',
      'کروائیں': 'karwayein', 'دلوا': 'dilwa', 'دلوانا': 'dilwana', 'دلوایا': 'dilwaya',
      'پلا': 'pila', 'پلانا': 'pilana', 'پلایا': 'pilaya', 'کھلانا': 'khilana',
      'کھلایا': 'khilaya', 'کھایا': 'khaya', 'کھائی': 'khayi', 'کھائے': 'khaye',
      'کھائیں': 'khayein', 'پیا': 'piya', 'پیو': 'piyo', 'پئیں': 'piyein',
      'ہنسا': 'hansa', 'ہنسی': 'hansi', 'ہنستے': 'hanste', 'ہنسانا': 'hansana',
      'رویا': 'roya', 'روئی': 'royi', 'روتے': 'rote', 'رولانا': 'rulana',
      'رلایا': 'rulaya', 'مسکرا': 'muskura', 'مسکرانا': 'muskurana', 'مسکرایا': 'muskuraya',
      'مسکراہٹ': 'muskurahat', 'شرما': 'sharma', 'شرمانا': 'sharmana', 'گھبرا': 'ghabra',
      'گھبرانا': 'ghabrana', 'گھبرایا': 'ghabraya', 'گھبراہٹ': 'ghabrahat', 'پچھتا': 'pachta',
      'پچھتانا': 'pachtana', 'ترس': 'taras', 'ترسنا': 'tarasna', 'تڑپ': 'tarap',
      'تڑپنا': 'tarapna', 'چیخ': 'cheekh', 'چیخنا': 'cheekhna', 'چیخا': 'cheekha',
      'کانپ': 'kaanp', 'کانپنا': 'kaanpna', 'ڈوب': 'doob', 'ڈوبنا': 'doobna',
      'ڈوبا': 'dooba', 'ڈبونا': 'dubona', 'چڑھ': 'charh', 'چڑھنا': 'charhna',
      'چڑھا': 'charha', 'چڑھانا': 'charhana', 'اتر': 'utar', 'اترنا': 'utarna',
      'اترا': 'utra', 'اتار': 'utaar', 'اتارنا': 'utaarna', 'اتارا': 'utaara',
      'گھس': 'ghus', 'گھسنا': 'ghusna', 'گھسا': 'ghusa', 'پھیل': 'phail',
      'پھیلنا': 'phailna', 'پھیلا': 'phaila', 'پھیلانا': 'phailana', 'پھیلایا': 'phailaya',
      'سمیٹ': 'samait', 'سمیٹنا': 'samaitna', 'سمیٹا': 'samaita', 'لپیٹ': 'lapait',
      'لپیٹنا': 'lapaitna', 'لپیٹا': 'lapaita', 'چھپا': 'chhupa', 'چھپانا': 'chhupana',
      'چھپایا': 'chhupaya', 'چھپنا': 'chhupna', 'چھپاؤ': 'chhupao', 'ڈھونڈ': 'dhoond',
      'ڈھونڈنا': 'dhoondna', 'ڈھونڈتا': 'dhoondta', 'ڈھونڈو': 'dhoondo', 'ڈھونڈا': 'dhoonda',
      'ڈھونڈیں': 'dhoondein', 'کھو': 'kho', 'کھونا': 'khona', 'کھویا': 'khoya',
      'کھوئی': 'khoyi', 'پا': 'pa', 'پانا': 'pana', 'پاتا': 'pata',
      'پایا': 'paya', 'پائی': 'payi', 'پائیں': 'payein', 'چن': 'chun',
      'چننا': 'chunna', 'چنا': 'chuna', 'چنیں': 'chunein', 'تول': 'tol',
      'تولنا': 'tolna', 'ناپ': 'naap', 'ناپنا': 'naapna', 'گن': 'gin',
      'گننا': 'ginna', 'گنتی': 'ginti', 'بانٹ': 'baant', 'بانٹنا': 'baantna',
      'بانٹا': 'baanta', 'سنبھال': 'sambhal', 'سنبھالنا': 'sambhalna', 'سنبھالا': 'sambhala',
      'سنبھل': 'sambhal', 'سنبھلنا': 'sambhalna', 'آزما': 'aazma', 'آزمانا': 'aazmana',
      'آزمایا': 'aazmaya', 'آزمائش': 'aazmaish', 'اپنانا': 'apnana', 'اپنایا': 'apnaya',
      'نبھا': 'nibha', 'نبھانا': 'nibhana', 'نبھایا': 'nibhaya', 'مٹا': 'mita',
      'مٹانا': 'mitana', 'مٹایا': 'mitaya', 'مٹنا': 'mitna', 'لٹک': 'latak',
      'لٹکنا': 'latakna', 'لٹکانا': 'latkana', 'دھکیل': 'dhakel', 'دھکیلنا': 'dhakelna',
      'دھکا': 'dhakka', 'پھینک': 'phenk', 'پھینکنا': 'phenkna', 'پھینکا': 'phenka',
      'پھینکو': 'phenko', 'جھک': 'jhuk', 'جھکنا': 'jhukna', 'جھکا': 'jhuka',
      'جھکانا': 'jhukana', 'بکھر': 'bikhar', 'بکھرنا': 'bikharna', 'بکھرا': 'bikhra',
      'نکھر': 'nikhar', 'نکھرنا': 'nikharna', 'بگڑ': 'bigar', 'بگڑنا': 'bigarna',
      'بگڑا': 'bigra', 'بگاڑنا': 'bigarna', 'سدھر': 'sudhar', 'سدھرنا': 'sudharna',
      'سدھار': 'sudhaar', 'سدھارنا': 'sudhaarna', 'پگھل': 'pighal', 'پگھلنا': 'pighalna',
      'پگھلا': 'pighla', 'جم': 'jam', 'جمنا': 'jamna', 'جما': 'jama',
      'جمانا': 'jamana', 'ابل': 'ubal', 'ابلنا': 'ubalna', 'ابالنا': 'ubaalna',
      'ابالا': 'ubaala', 'جل': 'jal', 'جلنا': 'jalna', 'جلا': 'jala',
      'جلانا': 'jalana', 'جلایا': 'jalaya', 'بجھ': 'bujh', 'بجھنا': 'bujhna',
      'بجھانا': 'bujhana', 'بجھایا': 'bujhaya', 'چمک': 'chamak', 'چمکنا': 'chamakna',
      'چمکتا': 'chamakta', 'چمکانا': 'chamkana', 'برس': 'baras', 'برسنا': 'barasna',
      'برسا': 'barsa', 'بہہ': 'beh', 'بہنا': 'behna', 'بہتا': 'behta',
      'تھم': 'tham', 'تھمنا': 'thamna', 'تھما': 'thama', 'تھامنا': 'thaamna',
      'گزر': 'guzar', 'گزرنا': 'guzarna', 'گزرتا': 'guzarta', 'گزرا': 'guzra',
      'گزری': 'guzri', 'گزرے': 'guzre', 'گزارنا': 'guzarna', 'گزارا': 'guzara',
      'بیت': 'beet', 'بیتنا': 'beetna', 'بیتا': 'beeta', 'بیتی': 'beeti',
      'بیتے': 'beete', 'جھگڑا': 'jhagra', 'جھگڑنا': 'jhagarna', 'لڑائی': 'larai',
      'لڑتا': 'larta', 'لڑا': 'lara', 'جیت': 'jeet', 'جیتا': 'jeeta',
      'جیتی': 'jeeti', 'جیتے': 'jeete', 'ہار': 'haar', 'ہارا': 'haara',
      'ہاری': 'haari', 'ہارے': 'haare', 'الجھ': 'ulajh', 'الجھنا': 'ulajhna',
      'الجھن': 'uljhan', 'سلجھ': 'sulajh', 'سلجھنا': 'sulajhna', 'سلجھانا': 'suljhana',
      'پھنس': 'phans', 'پھنسنا': 'phansna', 'پھنسا': 'phansa', 'پھنسانا': 'phansana',
      'پھٹ': 'phat', 'پھٹنا': 'phatna', 'پھٹا': 'phata', 'پھاڑنا': 'phaarna',
      'چبھنا': 'chubhna', 'کاٹا': 'kaata', 'کاٹی': 'kaati', 'کاٹو': 'kaato',
      'کٹنا': 'katna', 'کٹا': 'kata', 'کٹی': 'kati', 'دبایا': 'dabaya',
      'دب': 'dab', 'دبنا': 'dabna', 'کھینچا': 'kheencha', 'کھینچو': 'kheencho',
      'کھنچنا': 'khinchna', 'بڑھا': 'barha', 'بڑھی': 'barhi', 'بڑھے': 'barhe',
      'بڑھایا': 'barhaaya', 'بڑھاؤ': 'barhao', 'گھٹ': 'ghat', 'گھٹنا': 'ghatna',
      'گھٹا': 'ghata', 'کمتر': 'kamtar', 'لگوانا': 'lagwana', 'لگوایا': 'lagwaya',
      'پکڑی': 'pakri', 'پکڑے': 'pakre', 'چھوڑی': 'chhori', 'چھوڑے': 'chhore',
      'چھوڑیں': 'chhorein', 'چھوٹ': 'chhoot', 'چھوٹنا': 'chhootna', 'چٹکی': 'chutki',
      'چکھ': 'chakh', 'چکھنا': 'chakhna', 'چکھا': 'chakha', 'سونگھنا': 'soonghna',
      'چھو': 'chhoo', 'چھونا': 'chhoona', 'چھوا': 'chhooa', 'تاکنا': 'taakna',
      'گھورنا': 'ghoorna', 'جھانکنا': 'jhaankna', 'ٹکرانا': 'takrana', 'ٹکر': 'takkar',
      'سنایا': 'sunaya', 'سناؤ': 'sunao', 'مٹ': 'mit', 'چپکا': 'chipka',
      'چپکانا': 'chipkana', 'اٹکی': 'atki', 'اٹکے': 'atke', 'اٹکتا': 'atakta',
      'چلے': 'chale', 'چلیں': 'chalein', 'بنے': 'bane', 'بنی': 'bani',
      'بنیں': 'banein', 'پہن': 'pehan', 'پہننا': 'pehanna', 'پہنتا': 'pehanta',
      'پہنا': 'pehna', 'پہنی': 'pehni', 'پہنو': 'pehno', 'پہنانا': 'pehnana',
      'سجا': 'saja', 'سجانا': 'sajana', 'سجایا': 'sajaya', 'سجاوٹ': 'sajawat',
      'بجنا': 'bajna', 'بجانا': 'bajana', 'بجایا': 'bajaya', 'گانا': 'gaana',
      'گانے': 'gaane', 'گاتا': 'gaata', 'گایا': 'gaaya', 'ناچ': 'naach',
      'ناچنا': 'naachna', 'کھیل': 'khel', 'کھیلنا': 'khelna', 'کھیلتا': 'khelta',
      'کھیلتے': 'khelte', 'کھیلو': 'khelo', 'کھیلا': 'khela', 'کھیلیں': 'khelein',
      'کھلاڑی': 'khiladi', 'لائی': 'layi', 'لائے': 'laye', 'لائیں': 'layein',
      'بھری': 'bhari', 'بھرے': 'bhare', 'بھرو': 'bharo', 'بھولے': 'bhoole',
      'بھولا': 'bhoola', 'بھولی': 'bhooli', 'بھولیں': 'bhoolein', 'بھلانا': 'bhulana',
      'مانا': 'maana', 'مانی': 'maani', 'مانے': 'maane', 'مانیں': 'maanein',
      'منانا': 'manana', 'منایا': 'manaya', 'بھروسہ': 'bharosa', 'اعتبار': 'aitbaar',
      'شک': 'shak', 'شبہ': 'shuba', 'دھوکہ': 'dhoka', 'دھوکا': 'dhoka',
      'فریب': 'fareb', 'سازش': 'saazish', 'الزام': 'ilzaam', 'معافی': 'maafi',
      'سزا': 'saza', 'جزا': 'jaza', 'انعام': 'inaam', 'تحفہ': 'tohfa',
      'تحفے': 'tohfe', 'صدقہ': 'sadqa', 'خیرات': 'khairaat', 'زکوۃ': 'zakaat',
      'دعا': 'dua', 'دعائیں': 'duayein', 'بددعا': 'baddua', 'نماز': 'namaz',
      'روزہ': 'roza', 'روزے': 'roze', 'حج': 'hajj', 'عمرہ': 'umrah',
      'قرآن': 'Quran', 'حدیث': 'Hadees', 'سنت': 'Sunnat', 'مسجد': 'masjid',
      'اذان': 'azaan', 'وضو': 'wuzu', 'تلاوت': 'tilawat', 'ذکر': 'zikar',
      'توبہ': 'tauba', 'استغفار': 'istighfar', 'جنت': 'jannat', 'جہنم': 'jahannam',
      'دوزخ': 'dozakh', 'قیامت': 'qayamat', 'آخرت': 'aakhirat', 'ثواب': 'sawab',
      'گناہ': 'gunah', 'نیکی': 'neki', 'بدی': 'badi', 'حلال': 'halal',
      'حرام': 'haram', 'جائز': 'jaiz', 'ناجائز': 'najaiz', 'فرض': 'farz',
      'واجب': 'wajib', 'مکروہ': 'makrooh', 'رمضان': 'Ramzan', 'عید': 'Eid',
      'جمعہ': 'Jummah', 'برکت': 'barkat', 'رحمت': 'rehmat', 'مغفرت': 'maghfirat',
      'ہدایت': 'hidayat', 'ایمان': 'imaan', 'تقوی': 'taqwa', 'توکل': 'tawakkul',
      'نصیب': 'naseeb', 'مقدر': 'muqaddar', 'قسمت': 'qismat', 'تقدیر': 'taqdeer',
      'رزق': 'rizq', 'شفا': 'shifa', 'عافیت': 'aafiyat', 'نعمت': 'naimat',
      'امی': 'ammi', 'ابو': 'abbu', 'ابا': 'abba', 'بابا': 'baba',
      'ماما': 'mama', 'دادا': 'dada', 'دادی': 'dadi', 'نانا': 'nana',
      'نانی': 'nani', 'چچا': 'chacha', 'چچی': 'chachi', 'تایا': 'taya',
      'تائی': 'tai', 'ماموں': 'mamoon', 'ممانی': 'mumani', 'خالہ': 'khala',
      'خالو': 'khalu', 'پھوپھو': 'phupho', 'پھوپھا': 'phupha', 'بہنوئی': 'behnoi',
      'بھابھی': 'bhabhi', 'دیور': 'dewar', 'نند': 'nand', 'سسر': 'susar',
      'ساس': 'saas', 'داماد': 'damad', 'بہو': 'bahu', 'بھتیجا': 'bhatija',
      'بھتیجی': 'bhatiji', 'بھانجا': 'bhanja', 'بھانجی': 'bhanji', 'کزن': 'cousin',
      'رشتے': 'rishte', 'پڑوسی': 'parosi', 'محلہ': 'mohalla', 'مہمان': 'mehman',
      'میزبان': 'mezban', 'استاد': 'ustaad', 'شاگرد': 'shagird', 'طالبعلم': 'talib-e-ilm',
      'ڈاکٹر': 'doctor', 'نرس': 'nurse', 'مریض': 'mareez', 'وکیل': 'wakeel',
      'جج': 'judge', 'پولیس': 'police', 'سپاہی': 'sipahi', 'فوج': 'fauj',
      'فوجی': 'fauji', 'انجینئر': 'engineer', 'سائنسدان': 'sciencedan', 'تاجر': 'tajir',
      'دکاندار': 'dukandar', 'گاہک': 'gahak', 'مزدور': 'mazdoor', 'کسان': 'kisan',
      'ڈرائیور': 'driver', 'مسافر': 'musafir', 'شہری': 'shehri', 'دیہاتی': 'dehati',
      'نوجوان': 'naujawan', 'جوان': 'jawan', 'جوانی': 'jawani', 'بوڑھا': 'boorha',
      'بوڑھی': 'boorhi', 'بڑھاپا': 'burhapa', 'بچپن': 'bachpan', 'بزرگ': 'buzurg',
      'مرد': 'mard', 'خاتون': 'khatoon', 'خواتین': 'khawateen', 'حضرات': 'hazraat',
      'قوم': 'qaum', 'معاشرہ': 'muashra', 'عوام': 'awaam', 'لیڈر': 'leader',
      'رہنما': 'rehnuma', 'وزیر': 'wazeer', 'بادشاہ': 'badshah', 'ملکہ': 'malika',
      'شہزادہ': 'shehzada', 'شہزادی': 'shehzadi', 'چور': 'chor', 'ڈاکو': 'daku',
      'مجرم': 'mujrim', 'دشمن': 'dushman', 'دشمنی': 'dushmani', 'دوستی': 'dosti',
      'ساتھی': 'saathi', 'ہمسفر': 'humsafar', 'محبوب': 'mehboob', 'ناشتہ': 'nashta',
      'لنچ': 'lunch', 'ڈنر': 'dinner', 'چاول': 'chawal', 'بریانی': 'biryani',
      'پلاؤ': 'pulao', 'سالن': 'salan', 'دال': 'daal', 'سبزی': 'sabzi',
      'سبزیاں': 'sabziyan', 'گوشت': 'gosht', 'مرغی': 'murghi', 'چکن': 'chicken',
      'مٹن': 'mutton', 'بیف': 'beef', 'مچھلی': 'machli', 'انڈا': 'anda',
      'انڈے': 'ande', 'دودھ': 'doodh', 'دہی': 'dahi', 'لسی': 'lassi',
      'مکھن': 'makkhan', 'گھی': 'ghee', 'تیل': 'tail', 'آٹا': 'aata',
      'میدہ': 'maida', 'سوجی': 'suji', 'بیسن': 'besan', 'چینی': 'cheeni',
      'گڑ': 'gur', 'شہد': 'shehad', 'نمک': 'namak', 'مرچ': 'mirch',
      'مصالحہ': 'masala', 'مصالحے': 'masale', 'ہلدی': 'haldi', 'دھنیا': 'dhaniya',
      'پودینہ': 'podina', 'ادرک': 'adrak', 'لہسن': 'lehsan', 'پیاز': 'pyaz',
      'ٹماٹر': 'tamatar', 'آلو': 'aalu', 'مٹر': 'matar', 'گوبھی': 'gobhi',
      'بھنڈی': 'bhindi', 'کریلا': 'karela', 'کدو': 'kaddu', 'پالک': 'palak',
      'گاجر': 'gajar', 'مولی': 'mooli', 'کھیرا': 'kheera', 'لیموں': 'leemun',
      'پھل': 'phal', 'سیب': 'saib', 'کیلا': 'kela', 'آم': 'aam',
      'انگور': 'angoor', 'انار': 'anaar', 'مالٹا': 'malta', 'کینو': 'kinnow',
      'امرود': 'amrood', 'تربوز': 'tarbooz', 'خربوزہ': 'kharbooza', 'کھجور': 'khajoor',
      'بادام': 'badaam', 'اخروٹ': 'akhrot', 'پستہ': 'pista', 'کاجو': 'kaju',
      'کشمش': 'kishmish', 'مٹھائی': 'mithai', 'حلوہ': 'halwa', 'کھیر': 'kheer',
      'کباب': 'kabab', 'تکہ': 'tikka', 'سموسہ': 'samosa', 'پکوڑا': 'pakora',
      'چاٹ': 'chaat', 'پراٹھا': 'paratha', 'نان': 'naan', 'چپاتی': 'chapati',
      'شربت': 'sharbat', 'جوس': 'juice', 'برف': 'baraf', 'بھوک': 'bhook',
      'بھوکا': 'bhooka', 'پیاس': 'pyaas', 'پیاسا': 'pyaasa', 'ذائقہ': 'zaiqa',
      'مزیدار': 'mazedar', 'مزے': 'maze', 'مزا': 'maza', 'مزہ': 'maza',
      'کڑوا': 'karwa', 'کھٹا': 'khatta', 'پھیکا': 'pheeka', 'تیکھا': 'teekha',
      'چٹپٹا': 'chatpata', 'کچن': 'kitchen', 'باورچی': 'bawarchi', 'چولہا': 'chulha',
      'کوئلہ': 'koila', 'دھواں': 'dhuan', 'برتن': 'bartan', 'پلیٹ': 'plate',
      'گلاس': 'glass', 'کپ': 'cup', 'چمچ': 'chammach', 'چھری': 'chhuri',
      'کانٹا': 'kaanta', 'دیگچی': 'degchi', 'کڑاہی': 'karahi', 'توا': 'tawa',
      'فریج': 'fridge', 'اوون': 'oven', 'دروازہ': 'darwaza', 'کھڑکی': 'khirki',
      'دیوار': 'deewar', 'چھت': 'chhat', 'فرش': 'farsh', 'سیڑھی': 'seerhi',
      'سیڑھیاں': 'seerhiyan', 'بستر': 'bistar', 'چارپائی': 'charpai', 'تکیہ': 'takiya',
      'کمبل': 'kambal', 'رضائی': 'razai', 'چادر': 'chadar', 'میز': 'mez',
      'کرسی': 'kursi', 'صوفہ': 'sofa', 'الماری': 'almari', 'آئینہ': 'aaina',
      'پنکھا': 'pankha', 'اےسی': 'AC', 'بجلی': 'bijli', 'بلب': 'bulb',
      'روشنی': 'roshni', 'اندھیرا': 'andhera', 'سایہ': 'saya', 'تالا': 'taala',
      'چابی': 'chabi', 'صابن': 'sabun', 'تولیہ': 'toliya', 'کنگھی': 'kanghi',
      'کپڑا': 'kapra', 'کپڑے': 'kapre', 'قمیض': 'qameez', 'شلوار': 'shalwar',
      'پینٹ': 'pant', 'شرٹ': 'shirt', 'جیکٹ': 'jacket', 'کوٹ': 'coat',
      'سوئٹر': 'sweater', 'شال': 'shawl', 'دوپٹہ': 'dupatta', 'ٹوپی': 'topi',
      'جوتا': 'joota', 'جوتے': 'joote', 'چپل': 'chappal', 'موزے': 'moze',
      'گھڑی': 'ghari', 'عینک': 'ainak', 'انگوٹھی': 'angoothi', 'چوڑیاں': 'chooriyan',
      'جیب': 'jeb', 'بٹوہ': 'batua', 'بیگ': 'bag', 'بستہ': 'basta',
      'جسم': 'jism', 'بال': 'baal', 'ماتھا': 'maatha', 'چہرہ': 'chehra',
      'ناک': 'naak', 'گال': 'gaal', 'ہونٹ': 'hont', 'دانت': 'daant',
      'ٹھوڑی': 'thori', 'داڑھی': 'daarhi', 'مونچھ': 'moonch', 'گردن': 'gardan',
      'گلا': 'gala', 'کندھا': 'kandha', 'کندھے': 'kandhe', 'بازو': 'bazu',
      'کہنی': 'kohni', 'کلائی': 'kalai', 'ہتھیلی': 'hatheli', 'انگلی': 'ungli',
      'انگلیاں': 'ungliyan', 'انگوٹھا': 'angootha', 'ناخن': 'nakhun', 'سینہ': 'seena',
      'چھاتی': 'chhaati', 'پیٹ': 'pait', 'کمر': 'kamar', 'پیٹھ': 'peeth',
      'ٹانگ': 'taang', 'ٹانگیں': 'taangein', 'ایڑی': 'airi', 'خون': 'khoon',
      'ہڈی': 'haddi', 'ہڈیاں': 'haddiyan', 'پٹھے': 'patthe', 'سانس': 'saans',
      'نبض': 'nabz', 'بخار': 'bukhar', 'نزلہ': 'nazla', 'زکام': 'zukaam',
      'کھانسی': 'khaansi', 'سردرد': 'sar dard', 'چکر': 'chakkar', 'تھکاوٹ': 'thakawat',
      'تھکن': 'thakan', 'تھکا': 'thaka', 'کمزوری': 'kamzori', 'زخم': 'zakhm',
      'زخمی': 'zakhmi', 'چوٹ': 'chot', 'سوجن': 'soojan', 'خارش': 'kharish',
      'الرجی': 'allergy', 'شوگر': 'sugar', 'بلڈ': 'blood', 'پریشر': 'pressure',
      'ہسپتال': 'haspataal', 'کلینک': 'clinic', 'میڈیکل': 'medical', 'دوا': 'dawa',
      'گولی': 'goli', 'ٹیکہ': 'teeka', 'آپریشن': 'operation', 'ٹیسٹ': 'test',
      'رپورٹ': 'report', 'نسخہ': 'nuskha', 'ورزش': 'warzish', 'سیر': 'sair',
      'نیند': 'neend', 'تندرست': 'tandrust', 'تندرستی': 'tandrusti', 'بیمار': 'beemar',
      'طبیعت': 'tabiyat', 'پیر': 'Peer', 'منگل': 'Mangal', 'بدھ': 'Budh',
      'جمعرات': 'Jumerat', 'اتوار': 'Itwar', 'جنوری': 'January', 'فروری': 'February',
      'مارچ': 'March', 'اپریل': 'April', 'مئی': 'May', 'جون': 'June',
      'جولائی': 'July', 'اگست': 'August', 'ستمبر': 'September', 'اکتوبر': 'October',
      'نومبر': 'November', 'دسمبر': 'December', 'گرمی': 'garmi', 'گرمیاں': 'garmiyan',
      'سردی': 'sardi', 'سردیاں': 'sardiyan', 'بہار': 'bahar', 'خزاں': 'khizan',
      'بادل': 'baadal', 'طوفان': 'toofan', 'آندھی': 'aandhi', 'دھند': 'dhund',
      'اوس': 'os', 'سیلاب': 'sailab', 'زلزلہ': 'zalzala', 'پہاڑ': 'pahaar',
      'پہاڑی': 'pahari', 'دریا': 'darya', 'سمندر': 'samandar', 'جھیل': 'jheel',
      'نہر': 'nehar', 'ندیاں': 'nadiyan', 'جنگل': 'jangal', 'صحرا': 'sehra',
      'ریگستان': 'registan', 'میدان': 'maidan', 'کھیت': 'khet', 'باغ': 'baagh',
      'پارک': 'park', 'درخت': 'darakht', 'پودا': 'pauda', 'پودے': 'paude',
      'پتے': 'patte', 'پھول': 'phool', 'کانٹے': 'kaante', 'گھاس': 'ghaas',
      'مٹی': 'mitti', 'ریت': 'rait', 'پتھر': 'pathar', 'لوہا': 'loha',
      'چاندی': 'chandi', 'تانبا': 'taamba', 'پیتل': 'peetal', 'لکڑی': 'lakri',
      'کاغذ': 'kaghaz', 'شیشہ': 'sheesha', 'پلاسٹک': 'plastic', 'ربڑ': 'rubber',
      'جانور': 'janwar', 'پرندہ': 'parinda', 'پرندے': 'parinde', 'کتا': 'kutta',
      'بلی': 'billi', 'گائے': 'gaaye', 'بھینس': 'bhains', 'بکری': 'bakri',
      'بھیڑ': 'bher', 'گھوڑا': 'ghora', 'گدھا': 'gadha', 'اونٹ': 'oont',
      'شیر': 'sher', 'چیتا': 'cheeta', 'بھیڑیا': 'bheriya', 'لومڑی': 'lomri',
      'ہاتھی': 'haathi', 'بندر': 'bandar', 'ہرن': 'hiran', 'خرگوش': 'khargosh',
      'چوہا': 'chooha', 'سانپ': 'saanp', 'بچھو': 'bichhu', 'مچھر': 'machhar',
      'مکھی': 'makhi', 'چیونٹی': 'cheonti', 'تتلی': 'titli', 'کوا': 'kawwa',
      'کبوتر': 'kabootar', 'چڑیا': 'chiriya', 'طوطا': 'tota', 'عقاب': 'uqaab',
      'بطخ': 'batakh', 'راولپنڈی': 'Rawalpindi', 'ملتان': 'Multan', 'پشاور': 'Peshawar',
      'کوئٹہ': 'Quetta', 'گوجرانوالہ': 'Gujranwala', 'سیالکوٹ': 'Sialkot', 'سکھر': 'Sukkur',
      'حیدرآباد': 'Hyderabad', 'بہاولپور': 'Bahawalpur', 'سرگودھا': 'Sargodha', 'کھاریاں': 'Kharian',
      'گجرات': 'Gujrat', 'جہلم': 'Jhelum', 'کشمیر': 'Kashmir', 'پنجاب': 'Punjab',
      'سندھ': 'Sindh', 'بلوچستان': 'Balochistan', 'دبئی': 'Dubai', 'سعودی': 'Saudi',
      'مکہ': 'Makkah', 'مدینہ': 'Madinah', 'امریکہ': 'America', 'لندن': 'London',
      'کینیڈا': 'Canada', 'آسٹریلیا': 'Australia', 'برطانیہ': 'UK', 'یورپ': 'Europe',
      'ترکی': 'Turkey', 'جاپان': 'Japan', 'جرمنی': 'Germany', 'فرانس': 'France',
      'اٹلی': 'Italy', 'کار': 'car', 'ٹرین': 'train', 'ریل': 'rail',
      'جہاز': 'jahaaz', 'طیارہ': 'tayyara', 'کشتی': 'kashti', 'موٹرسائیکل': 'motorcycle',
      'بائیک': 'bike', 'سائیکل': 'cycle', 'رکشہ': 'rikshaw', 'ٹیکسی': 'taxi',
      'ٹرک': 'truck', 'وین': 'van', 'اسٹیشن': 'station', 'ایئرپورٹ': 'airport',
      'بندرگاہ': 'bandargah', 'پل': 'pul', 'چوک': 'chowk', 'گلی': 'gali',
      'ٹریفک': 'traffic', 'سگنل': 'signal', 'پٹرول': 'petrol', 'ڈیزل': 'diesel',
      'گیس': 'gas', 'کرایہ': 'kiraya', 'ٹکٹ': 'ticket', 'پاسپورٹ': 'passport',
      'ویزا': 'visa', 'ہوٹل': 'hotel', 'ریسٹورنٹ': 'restaurant', 'بینک': 'bank',
      'ڈاکخانہ': 'dakkhana', 'تھانہ': 'thana', 'عدالت': 'adalat', 'جیل': 'jail',
      'علاقہ': 'ilaqa', 'ضلع': 'zila', 'تحصیل': 'tehsil', 'صوبہ': 'sooba',
      'سرحد': 'sarhad', 'نقشہ': 'naqsha', 'بینکنگ': 'banking', 'رقم': 'raqam',
      'ادائیگی': 'adaigi', 'وصولی': 'wasooli', 'قرض': 'qarz', 'قرضہ': 'qarza',
      'ادھار': 'udhaar', 'نقد': 'naqad', 'منافع': 'munafa', 'گھاٹا': 'ghaata',
      'بجٹ': 'budget', 'ٹیکس': 'tax', 'بل': 'bill', 'رسید': 'raseed',
      'انوائس': 'invoice', 'چیک': 'check', 'حساب': 'hisaab', 'کھاتہ': 'khata',
      'سرمایہ': 'sarmaya', 'تجارت': 'tijarat', 'برآمد': 'baramad', 'درآمد': 'daramad',
      'فیکٹری': 'factory', 'کارخانہ': 'karkhana', 'کمپنی': 'company', 'ادارہ': 'idara',
      'تنظیم': 'tanzeem', 'ٹیم': 'team', 'ممبر': 'member', 'کلائنٹ': 'client',
      'کسٹمر': 'customer', 'آرڈر': 'order', 'ڈیلیوری': 'delivery', 'پروڈکٹ': 'product',
      'مارکیٹ': 'market', 'مارکیٹنگ': 'marketing', 'اشتہار': 'ishtehar', 'برانڈ': 'brand',
      'لوگو': 'logo', 'ڈسکاؤنٹ': 'discount', 'آفر': 'offer', 'سیل': 'sale',
      'بزنس': 'business', 'پیمنٹ': 'payment', 'ڈالر': 'dollar', 'ریال': 'riyal',
      'درہم': 'dirham', 'پاؤنڈ': 'pound', 'یورو': 'euro', 'سکہ': 'sikka',
      'نوٹ': 'note', 'جائیداد': 'jaidad', 'پلاٹ': 'plot', 'مکان': 'makaan',
      'فلیٹ': 'flat', 'معاہدہ': 'muahida', 'شرائط': 'sharait', 'شرط': 'shart',
      'گارنٹی': 'guarantee', 'وارنٹی': 'warranty', 'ذمہ': 'zimma', 'حق': 'haq',
      'حقوق': 'huqooq', 'انصاف': 'insaaf', 'ظلم': 'zulm', 'تعلیم': 'taleem',
      'علم': 'ilm', 'سبق': 'sabaq', 'کلاس': 'class', 'کورس': 'course',
      'لیکچر': 'lecture', 'نوٹس': 'notes', 'قلم': 'qalam', 'پنسل': 'pencil',
      'کاپی': 'copy', 'رجسٹر': 'register', 'ڈگری': 'degree', 'سرٹیفکیٹ': 'certificate',
      'نمبرات': 'numbraat', 'فیل': 'fail', 'پرچہ': 'parcha', 'پیپر': 'paper',
      'مضمون': 'mazmoon', 'ریاضی': 'riyazi', 'سائنس': 'science', 'جغرافیہ': 'jughrafiya',
      'ادب': 'adab', 'شاعری': 'shairi', 'شعر': 'sher', 'غزل': 'ghazal',
      'نظم': 'nazm', 'ناول': 'novel', 'افسانہ': 'afsana', 'تحریر': 'tehreer',
      'مقالہ': 'maqala', 'تحقیق': 'tehqiq', 'مشق': 'mashq', 'تربیت': 'tarbiyat',
      'مہارت': 'maharat', 'ہنر': 'hunar', 'صلاحیت': 'salahiyat', 'قابلیت': 'qabiliyat',
      'ذہین': 'zaheen', 'ذہانت': 'zahanat', 'تخلیق': 'takhleeq', 'جدت': 'jiddat',
      'راز': 'raaz', 'سچائی': 'sachai', 'حقیقت': 'haqeeqat', 'افواہ': 'afwah',
      'جاسوس': 'jasoos', 'تفتیش': 'tafteesh', 'ثبوت': 'suboot', 'گواہ': 'gawah',
      'گواہی': 'gawahi', 'بیان': 'bayan', 'شکایت': 'shikayat', 'درخواست': 'darkhwast',
      'مقدمہ': 'muqadma', 'سماعت': 'samaat', 'گرفتار': 'giriftar', 'گرفتاری': 'giriftari',
      'رہائی': 'rehai', 'قتل': 'qatal', 'قاتل': 'qatil', 'حادثہ': 'haadsa',
      'واقعہ': 'waqia', 'واقعات': 'waqiaat', 'منظر': 'manzar', 'مناظر': 'manazir',
      'ماحول': 'mahaul', 'حالات': 'haalaat', 'صورتحال': 'soorat-e-haal', 'موقف': 'mauqif',
      'رائے': 'raaye', 'مشورہ': 'mashwara', 'تجویز': 'tajweez', 'منصوبہ': 'mansooba',
      'پلان': 'plan', 'مقصد': 'maqsad', 'ہدف': 'hadaf', 'ناکامی': 'nakami',
      'ترقی': 'taraqqi', 'زوال': 'zawal', 'انقلاب': 'inqilab', 'تحریک': 'tehreek',
      'جدوجہد': 'jaddojehad', 'قربانی': 'qurbani', 'خدمت': 'khidmat', 'تحفظ': 'tahaffuz',
      'خطرہ': 'khatra', 'خطرناک': 'khatarnak', 'محفوظ': 'mehfooz', 'غیرمحفوظ': 'ghair-mehfooz',
      'احتیاط': 'ehtiyat', 'لاپرواہی': 'laparwahi', 'غفلت': 'ghaflat', 'ذہن': 'zehan',
      'ذہنی': 'zehni', 'نفسیات': 'nafsiyaat', 'نفسیاتی': 'nafsiyati', 'شخصیت': 'shakhsiyat',
      'کردار': 'kirdar', 'رویہ': 'rawayya', 'سلوک': 'sulook', 'انداز': 'andaaz',
      'لہجہ': 'lehja', 'اشارہ': 'ishara', 'اشارے': 'ishare', 'آنسو': 'aansu',
      'آہ': 'aah', 'دھڑکن': 'dharkan', 'یادیں': 'yaadein', 'یادگار': 'yaadgar',
      'ماضی': 'maazi', 'حال': 'haal', 'مستقبل': 'mustaqbil', 'امکان': 'imkaan',
      'توقع': 'tawaqqo', 'مایوسی': 'mayoosi', 'مایوس': 'mayoos', 'پرعزم': 'pur-azm',
      'عزم': 'azm', 'ارادہ': 'irada', 'ارادے': 'irade', 'خواہش': 'khwahish',
      'خواہشات': 'khwahishaat', 'تمنا': 'tamanna', 'آرزو': 'aarzoo', 'حسرت': 'hasrat',
      'شوقین': 'shauqeen', 'دیوانہ': 'deewana', 'پاگل': 'pagal', 'مجنوں': 'majnoon',
      'عاشق': 'aashiq', 'عشق': 'ishq', 'چاہت': 'chahat', 'الفت': 'ulfat',
      'انس': 'uns', 'نفسی': 'nafsi', 'تناؤ': 'tanao', 'تسلی': 'tasalli',
      'دلاسہ': 'dilasa', 'ہمدردی': 'hamdardi', 'ہمدرد': 'hamdard', 'تعریف': 'tareef',
      'تنقید': 'tanqeed', 'توہین': 'tauheen', 'مذاق': 'mazaq', 'لطیفہ': 'lateefa',
      'چٹکلہ': 'chutkula', 'طنز': 'tanz', 'غیبت': 'gheebat', 'چغلی': 'chughli',
      'تہمت': 'tohmat', 'بہانہ': 'bahana', 'بہانے': 'bahane', 'موقع': 'mauqa',
      'مواقع': 'mawaqe', 'چانس': 'chance', 'رسک': 'risk', 'جھٹکا': 'jhatka',
      'صدمہ': 'sadma', 'عبرت': 'ibrat', 'نصیحت': 'naseehat', 'ہدایات': 'hidayat',
      'اصول': 'usool', 'ضابطہ': 'zabta', 'ترتیب': 'tarteeb', 'توازن': 'tawazun',
      'معیار': 'miyaar', 'درجہ': 'darja', 'مقام': 'muqam', 'مرتبہ': 'martaba',
      'شہرت': 'shohrat', 'مشہور': 'mashhoor', 'معروف': 'maroof', 'گمنام': 'gumnaam',
      'انجان': 'anjaan', 'اجنبی': 'ajnabi', 'سولر': 'solar', 'بیٹری': 'battery',
      'انورٹر': 'inverter', 'واٹ': 'watt', 'وولٹ': 'volt', 'ایمپئر': 'ampere',
      'چارجر': 'charger', 'چارجنگ': 'charging', 'کیبل': 'cable', 'تار': 'taar',
      'سوئچ': 'switch', 'پاور': 'power', 'پروسیسر': 'processor', 'ریم': 'RAM',
      'ہارڈ': 'hard', 'ڈسک': 'disk', 'اسٹوریج': 'storage', 'میموری': 'memory',
      'گرافکس': 'graphics', 'کارڈ': 'card', 'ماؤس': 'mouse', 'بلوٹوتھ': 'Bluetooth',
      'ٹچ': 'touch', 'پیڈ': 'pad', 'مانیٹر': 'monitor', 'اسپیکر': 'speaker',
      'ہیڈفون': 'headphone', 'مائیکروفون': 'microphone', 'ونڈوز': 'Windows', 'میک': 'Mac',
      'اینڈرائیڈ': 'Android', 'ایپل': 'Apple', 'ڈیل': 'Dell', 'ایسر': 'Acer',
      'لینووو': 'Lenovo', 'براؤزر': 'browser', 'کروم': 'Chrome', 'سرور': 'server',
      'کلاؤڈ': 'cloud', 'میسج': 'message', 'چیٹ': 'chat', 'گروپ': 'group',
      'اسٹیٹس': 'status', 'اسٹوری': 'story', 'ریلز': 'Reels', 'شارٹس': 'Shorts',
      'پوسٹ': 'post', 'پروفائل': 'profile', 'فالو': 'follow', 'فالوورز': 'followers',
      'سبسکرائبرز': 'subscribers', 'ویورز': 'viewers', 'آڈینس': 'audience', 'مونیٹائزیشن': 'monetization',
      'ارننگ': 'earning', 'ریونیو': 'revenue', 'کلپس': 'clips', 'کلپ': 'clip',
      'ٹریک': 'track', 'ٹریکس': 'tracks', 'سیکوئنس': 'sequence', 'رینڈر': 'render',
      'رینڈرنگ': 'rendering', 'انکوڈنگ': 'encoding', 'کمپریس': 'compress', 'ریزولوشن': 'resolution',
      'ریشو': 'ratio', 'فریمرٹ': 'framerate', 'پریسیٹ': 'preset', 'ٹرانزیشن': 'transition',
      'اینیمیشن': 'animation', 'کروماکی': 'chroma key', 'اوپیسٹی': 'opacity', 'اسکیل': 'scale',
      'روٹیشن': 'rotation', 'پوزیشن': 'position', 'الائن': 'align', 'اسٹروک': 'stroke',
      'شیڈو': 'shadow', 'بارڈر': 'border', 'گریڈینٹ': 'gradient', 'کینوس': 'canvas',
      'زوم': 'zoom', 'کراپ': 'crop', 'ٹرم': 'trim', 'سپلیٹ': 'split',
      'مرج': 'merge', 'میوٹ': 'mute', 'والیوم': 'volume', 'فیڈ': 'fade',
      'نوائز': 'noise', 'ایکو': 'echo', 'ڈکنگ': 'ducking', 'سنیپ': 'snap',
      'نیسٹ': 'nest', 'سیو': 'save', 'اوپن': 'open', 'کلوز': 'close',
      'ڈیلیٹ': 'delete', 'پیسٹ': 'paste', 'سلیکٹ': 'select', 'سرچ': 'search',
      'ریپلیس': 'replace', 'ڈریگ': 'drag', 'ڈراپ': 'drop', 'ہوور': 'hover',
      'اسکرول': 'scroll', 'سلائیڈر': 'slider', 'ٹوگل': 'toggle', 'ڈائیلاگ': 'dialog',
      'مینو': 'menu', 'ٹیب': 'tab', 'ٹیبز': 'tabs', 'ہیڈر': 'header',
      'فوٹر': 'footer', 'سائیڈبار': 'sidebar', 'ٹولبار': 'toolbar', 'پروگریس': 'progress',
      'ایرر': 'error', 'وارننگ': 'warning', 'کریش': 'crash', 'فریز': 'freeze',
      'لیگ': 'lag', 'اسمووتھ': 'smooth', 'سموتھ': 'smooth', 'ورژن': 'version',
      'ریلیز': 'release', 'کمٹ': 'commit', 'پش': 'push', 'برانچ': 'branch',
      'اسکرپٹ': 'script', 'سکرپٹ': 'script', 'کمانڈ': 'command', 'ٹرمینل': 'terminal',
      'پائتھن': 'Python', 'ڈارٹ': 'Dart', 'جاوا': 'Java', 'جیسن': 'JSON',
      'ایمولیٹر': 'emulator', 'ڈاونچی': 'DaVinci', 'ایڈوبی': 'Adobe', 'السٹریٹر': 'Illustrator',
      'افیکٹس': 'effects', 'ایکسٹینشن': 'extension', 'لائبریری': 'library', 'پیکج': 'package',
      'ماڈیول': 'module', 'پرامپٹ': 'prompt', 'جنریٹ': 'generate', 'ٹرانسکرائب': 'transcribe',
      'پروفریڈ': 'proofread', 'کراوکے': 'karaoke', 'کیراوکے': 'karaoke', 'ڈاؤنلوڈ': 'download',
      'اپلوڈ': 'upload', 'ریکارڈ': 'record', 'ریکارڈنگ': 'recording', 'اسٹریم': 'stream',
      'اسٹریمنگ': 'streaming', 'لائیو': 'live', 'آٹو': 'auto', 'مینول': 'manual',
      'ڈیفالٹ': 'default', 'کسٹمائز': 'customize', 'پریمیم': 'premium', 'ماڈرن': 'modern',
      'کلین': 'clean', 'سمپل': 'simple', 'ایڈوانس': 'advance', 'بیسک': 'basic',
      'اسٹائل': 'style', 'لےآؤٹ': 'layout', 'کونٹینٹ': 'content', 'کریئٹر': 'creator',
      'بلاگ': 'blog', 'ویلاگ': 'vlog', 'پوڈکاسٹ': 'podcast', 'انٹرویو': 'interview',
      'ریویو': 'review', 'ٹیوٹوریل': 'tutorial', 'گائیڈ': 'guide', 'ٹپس': 'tips',
      'ٹرکس': 'tricks', 'ہیکس': 'hacks', 'انٹرو': 'intro', 'آؤٹرو': 'outro',
      'ہک': 'hook', 'ایڈیٹ': 'edit', 'فوٹو': 'photo', 'امیج': 'image',
      'پکچر': 'picture', 'گیم': 'game', 'گیمنگ': 'gaming', 'کرکٹ': 'cricket',
      'میچ': 'match', 'ٹورنامنٹ': 'tournament', 'ورلڈ': 'world', 'اسکور': 'score',
      'وکٹ': 'wicket', 'اوور': 'over', 'چھکا': 'chhakka', 'چوکا': 'chauka',
      'فٹبال': 'football', 'ہاکی': 'hockey', 'بیڈمنٹن': 'badminton', 'ٹینس': 'tennis',
      'آغاز': 'aaghaz', 'انجام': 'anjaam', 'اختتام': 'ikhtitaam', 'ابتدا': 'ibtida',
      'ابتدائی': 'ibtidai', 'انتہا': 'inteha', 'انتہائی': 'intehai', 'حد': 'had',
      'حدود': 'hudood', 'بےحد': 'behad', 'محدود': 'mehdood', 'وسیع': 'wasee',
      'تنگ': 'tang', 'کشادہ': 'kushada', 'بندش': 'bandish', 'رکاوٹ': 'rukawat',
      'رکاوٹیں': 'rukawatein', 'تکمیل': 'takmeel', 'ناقص': 'naqis', 'بہتری': 'behtari',
      'اصلاح': 'islaah', 'نقص': 'nuqs', 'خامی': 'khami', 'خامیاں': 'khamiyan',
      'خوبی': 'khoobi', 'خوبیاں': 'khoobiyan', 'فرق': 'farq', 'موازنہ': 'muwazna',
      'مقابلہ': 'muqabla', 'برتری': 'bartari', 'کمتری': 'kamtari', 'اہم': 'ahem',
      'اہمیت': 'ahmiyat', 'غیرضروری': 'ghair-zaroori', 'بیکار': 'bekaar', 'فضول': 'fuzool',
      'مفید': 'mufeed', 'کارآمد': 'kaar-aamad', 'قیمتی': 'qeemti', 'انمول': 'anmol',
      'نایاب': 'nayab', 'دستیاب': 'dastiyab', 'موجود': 'maujood', 'موجودہ': 'maujooda',
      'غائب': 'ghayab', 'لاپتہ': 'lapata', 'ظاہر': 'zahir', 'پوشیدہ': 'posheeda',
      'خفیہ': 'khufiya', 'کھلم': 'khullam', 'اعلان': 'elaan', 'دعوی': 'daawa',
      'وعدے': 'waade', 'اقرار': 'iqrar', 'انکار': 'inkaar', 'اجازت': 'ijazat',
      'ممانعت': 'mumaniat', 'حکم': 'hukum', 'احکام': 'ahkaam', 'فرمان': 'farman',
      'پیغام': 'paigham', 'پیغامات': 'paighamaat', 'خط': 'khat', 'خطوط': 'khutoot',
      'اطلاع': 'ittila', 'تاکید': 'takeed', 'تنبیہ': 'tanbeeh', 'انتباہ': 'intibah',
      'خبردار': 'khabardar', 'ہوش': 'hosh', 'بےہوش': 'behosh', 'بیدار': 'bedar',
      'غافل': 'ghafil', 'حاضر': 'hazir', 'غیرحاضر': 'ghair-hazir', 'حاضری': 'hazri',
      'چھٹی': 'chhutti', 'چھٹیاں': 'chhuttiyan', 'تعطیل': 'taateel', 'مصروف': 'masroof',
      'مصروفیت': 'masroofiyat', 'فارغ': 'farigh', 'فرصت': 'fursat', 'جلدبازی': 'jaldbazi',
      'تسلسل': 'tasalsul', 'مسلسل': 'musalsal', 'لگاتار': 'lagatar', 'وقفہ': 'waqfa',
      'توقف': 'tawaqquf', 'رفتار': 'raftaar', 'سمت': 'simt', 'مشرق': 'mashriq',
      'مغرب': 'maghrib', 'شمال': 'shumaal', 'جنوب': 'junoob', 'دائیں': 'dayein',
      'بائیں': 'bayein', 'کنارہ': 'kinara', 'کونا': 'kona', 'مرکز': 'markaz',
      'مرکزی': 'markazi', 'اطراف': 'atraaf', 'اردگرد': 'ird-gird', 'نزدیک': 'nazdeek',
      'فاصلہ': 'faasla', 'اونچائی': 'oonchai', 'گہرائی': 'gehrai', 'لمبائی': 'lambai',
      'چوڑائی': 'chaurai', 'وزن': 'wazan', 'حجم': 'hajam', 'مقدار': 'miqdar',
      'تعداد': 'taadad', 'اوسط': 'ausat', 'مجموعہ': 'majmua', 'باقی': 'baqi',
      'بقیہ': 'baqiya', 'اضافی': 'izafi', 'اضافہ': 'izafa', 'کمی': 'kami',
      'زیادتی': 'zyadti', 'کثرت': 'kasrat', 'قلت': 'qillat', 'اکثریت': 'aksariyat',
      'اقلیت': 'aqalliyat', 'ٹکڑا': 'tukra', 'ٹکڑے': 'tukre', 'ذرہ': 'zarra',
      'قطرہ': 'qatra', 'بوند': 'boond', 'ڈھیر': 'dher', 'ہجوم': 'hujoom',
      'رش': 'rush', 'میلہ': 'mela', 'تقریب': 'taqreeb', 'محفل': 'mehfil',
      'جلسہ': 'jalsa', 'اجلاس': 'ijlaas', 'ملاقات': 'mulaqat', 'گفتگو': 'guftagu',
      'مکالمہ': 'mukalma', 'بحث': 'behas', 'مباحثہ': 'mubahisa', 'تقریر': 'taqreer',
      'خطاب': 'khitaab', 'بیانیہ': 'bayaniya', 'تبصرہ': 'tabsira', 'تجزیہ': 'tajziya',
      'خلاصہ': 'khulasa', 'نکتہ': 'nukta', 'نکات': 'nikaat', 'پہلو': 'pehlu',
      'زاویہ': 'zawiya', 'نظریہ': 'nazariya', 'فلسفہ': 'falsafa', 'منطق': 'mantiq',
      'دلیل': 'daleel', 'دلائل': 'dalail', 'توجیہہ': 'taujeeh', 'وضاحت': 'wazahat',
      'مثال': 'misaal', 'مثالیں': 'misaalein', 'نمونہ': 'namoona', 'علامت': 'alaamat',
      'نشان': 'nishan', 'نشانی': 'nishani', 'پہچان': 'pehchan', 'شناخت': 'shanakht',
      'تعارف': 'taaruf', 'تفصیلات': 'tafseelaat', 'جائزہ': 'jaiza', 'معائنہ': 'muaina',
      'چیکنگ': 'checking', 'تصدیق': 'tasdeeq', 'تردید': 'tardeed', 'حمایت': 'himayat',
      'مخالفت': 'mukhalifat', 'مخالف': 'mukhalif', 'حامی': 'haami', 'اتفاق': 'ittefaq',
      'اختلاف': 'ikhtilaf', 'تعاون': 'taawun', 'مداخلت': 'mudakhilat', 'شرکت': 'shirkat',
      'شریک': 'shareek', 'شراکت': 'shirakat', 'تقسیم': 'taqseem', 'اتحاد': 'ittehad',
      'یکجہتی': 'yakjehti', 'امن': 'aman', 'جنگ': 'jang', 'لڑاکا': 'laraka',
      'ہتھیار': 'hathiyar', 'بندوق': 'bandooq', 'تلوار': 'talwar', 'ڈھال': 'dhaal',
      'فتح': 'fatah', 'شکست': 'shikast', 'صلح': 'sulah', 'دوستانہ': 'dostana',
      'انسانیت': 'insaniyat', 'اخلاق': 'ikhlaq', 'اخلاقی': 'ikhlaqi', 'اخلاقیات': 'ikhlaqiyaat',
      'تہذیب': 'tehzeeb', 'ثقافت': 'saqafat', 'روایت': 'riwayat', 'روایات': 'riwayaat',
      'رسم': 'rasam', 'رسومات': 'rasoomaat', 'احترام': 'ehteraam', 'بدتمیز': 'badtameez',
      'بدتمیزی': 'badtameezi', 'تمیز': 'tameez', 'شائستہ': 'shaista', 'سلیقہ': 'saleeqa',
      'صفائی': 'safai', 'گندگی': 'gandagi', 'گندا': 'ganda', 'گندی': 'gandi',
      'میلا': 'maila', 'اجلا': 'ujla', 'ستھرا': 'suthra', 'خوشبو': 'khushboo',
      'بدبو': 'badboo', 'مہک': 'mehak', 'عطر': 'atar', 'پرفیوم': 'perfume',
      'رنگین': 'rangeen', 'بےرنگ': 'berang', 'چمکدار': 'chamakdar', 'مدھم': 'maddham',
      'روشن': 'roshan', 'تاریک': 'tareek', 'شفاف': 'shaffaf', 'دھندلا': 'dhundla',
      'سیدھی': 'seedhi', 'سیدھے': 'seedhe', 'ٹیڑھا': 'terha', 'ٹیڑھی': 'terhi',
      'گول': 'gol', 'چوکور': 'chaukor', 'تکون': 'tikon', 'نوکیلا': 'nokeela',
      'ہموار': 'hamwar', 'ناہموار': 'nahamwar', 'کھردرا': 'khurdura', 'ملائم': 'mulaim',
      'چکنا': 'chikna', 'گیلا': 'geela', 'گیلی': 'geeli', 'سوکھا': 'sookha',
      'خشک': 'khushk', 'نم': 'nam', 'نمی': 'nami', 'تازگی': 'tazgi',
      'باسی': 'baasi', 'کچا': 'kacha', 'کچی': 'kachi', 'پکی': 'pakki',
      'پکے': 'pakke', 'پختہ': 'pukhta', 'خام': 'khaam', 'خالص': 'khalis',
      'ملاوٹ': 'milawat', 'اصل': 'asal', 'نقل': 'naqal', 'جعلی': 'jaali',
      'سستے': 'saste', 'مہنگی': 'mehngi', 'مہنگے': 'mehngay', 'مہنگائی': 'mehngai',
      'ارزاں': 'arzaan', 'روزی': 'rozi', 'روزگار': 'rozgar', 'بےروزگار': 'berozgar',
      'بےروزگاری': 'berozgari', 'مشن': 'mission', 'وژن': 'vision', 'اسکل': 'skill',
      'اسکلز': 'skills', 'سکل': 'skill', 'سکلز': 'skills', 'ٹیلنٹ': 'talent',
      'پیشن': 'passion', 'فوکس': 'focus', 'محنتی': 'mehnati', 'کاہل': 'kahil',
      'نکما': 'nikamma', 'قابل': 'qabil', 'نااہل': 'na-ahal', 'اہل': 'ahal',
      'ماہر': 'mahir', 'اناری': 'anaari', 'نوآموز': 'nau-aamoz', 'جدید': 'jadeed',
      'قدیم': 'qadeem', 'سابقہ': 'sabiqa', 'آئندہ': 'aainda', 'گزشتہ': 'guzishta',
      'حالیہ': 'haaliya', 'فوری': 'fauri', 'ہنگامی': 'hangami', 'ایمرجنسی': 'emergency',
      'ضرورت': 'zaroorat', 'ضروریات': 'zarooriyaat', 'حاجت': 'hajat', 'طلب': 'talab',
      'رسد': 'rasad', 'کمیابی': 'kamyabi', 'فراوانی': 'farawani', 'بھرپور': 'bharpoor',
      'ناکافی': 'nakaafi', 'خاطر': 'khatir', 'خاطرخواہ': 'khatirkhwah', 'منظور': 'manzoor',
      'منظوری': 'manzoori', 'نامنظور': 'namanzoor', 'رد': 'rad', 'قبول': 'qubool',
      'مقبول': 'maqbool', 'مقبولیت': 'maqbooliyat', 'پسندیدہ': 'pasandeeda', 'ناپسند': 'napasand',
      'ناگوار': 'nagawar', 'خوشگوار': 'khushgawar', 'دلچسپ': 'dilchasp', 'دلچسپی': 'dilchaspi',
      'بورنگ': 'boring', 'بوریت': 'boriyat', 'لاجواب': 'lajawab', 'بےمثال': 'bemisaal',
      'بےنظیر': 'benazeer', 'عمدہ': 'umda', 'اعلی': 'aala', 'ادنی': 'adna',
      'گھٹیا': 'ghatiya', 'بےکار': 'bekaar', 'معمولی': 'mamooli', 'غیرمعمولی': 'ghair-mamooli',
      'زبردستی': 'zabardasti', 'مرضی': 'marzi', 'اختیار': 'ikhtiyar', 'خودمختار': 'khudmukhtar',
      'پابند': 'paband', 'پابندی': 'pabandi', 'آزادانہ': 'azadana', 'کھل': 'khul',
      'آسانیاں': 'aasaniyan', 'مشکلات': 'mushkilaat', 'مصیبت': 'museebat', 'مصیبتیں': 'museebatein',
      'پریشانی': 'pareshani', 'پریشانیاں': 'pareshaniyan', 'دشواری': 'dushwari', 'تکالیف': 'takaleef',
      'آفت': 'aafat', 'بلا': 'bala', 'نجات': 'nijaat', 'چھٹکارا': 'chhutkara',
      'ریلیف': 'relief', 'سہولت': 'sahulat', 'سہولیات': 'sahuliyat', 'آسائش': 'aasaish',
      'پرسکون': 'pursukoon', 'خوشحال': 'khushhaal', 'خوشحالی': 'khushhaali', 'بدحال': 'badhaal',
      'بدحالی': 'badhaali', 'تباہ': 'tabah', 'تباہی': 'tabahi', 'برباد': 'barbaad',
      'بربادی': 'barbaadi', 'آبادی': 'aabadi', 'ویران': 'weeran', 'ویرانی': 'weerani',
      'سنسان': 'sunsaan', 'رونق': 'raunaq', 'دمک': 'damak', 'مکانات': 'makanaat',
      'عمارت': 'imarat', 'عمارتیں': 'imaratein', 'منزلیں': 'manzilein', 'بنیاد': 'bunyad',
      'بنیادیں': 'bunyadein', 'ڈھانچہ': 'dhaancha', 'نقش': 'naqsh', 'خاکہ': 'khaka',
      'تعمیر': 'tameer', 'مرمت': 'marammat', 'تخریب': 'takhreeb', 'مضبوطی': 'mazbooti',
      'پائیدار': 'paidaar', 'ناپائیدار': 'napaidaar', 'وزنی': 'wazni', 'ہلکی': 'halki',
      'ہلکے': 'halke', 'گہری': 'gehri', 'گہرے': 'gehre', 'سادی': 'saadi',
      'سادے': 'saade', 'سادگی': 'saadgi', 'رنگت': 'rangat', 'صورت': 'soorat',
      'سیرت': 'seerat', 'حسن': 'husn', 'حسین': 'haseen', 'جمال': 'jamaal',
      'خوبصورتی': 'khoobsurti', 'بدصورت': 'badsoorat', 'قد': 'qad', 'قامت': 'qaamat',
      'دبلا': 'dubla', 'پتلی': 'patli', 'موٹی': 'moti', 'موٹے': 'mote',
      'توانا': 'tawana', 'طاقت': 'taqat', 'طاقتور': 'taqatwar', 'قوت': 'quwwat',
      'زور': 'zor', 'اعتماد': 'aitemaad', 'خوداعتمادی': 'khud-aitemaadi', 'جرات': 'jurrat',
      'دلیر': 'diler', 'دلیری': 'dileri', 'خوفزدہ': 'khaufzada', 'دہشت': 'dehshat',
      'حیرانی': 'hairani', 'تعجب': 'taajjub', 'شکوہ': 'shikwa', 'گلہ': 'gila',
      'نرمی': 'narmi', 'سختی': 'sakhti', 'گرمائش': 'garmaish', 'ٹھنڈک': 'thandak',
      'ٹھنڈ': 'thand', 'تپش': 'tapish', 'ہوائیں': 'hawayein', 'جھونکا': 'jhonka',
      'لہریں': 'lehrein', 'لہر': 'lehar', 'ساحل': 'sahil', 'جزیرہ': 'jazeera',
      'وادی': 'waadi', 'چوٹی': 'choti', 'ڈھلان': 'dhalaan', 'غار': 'ghaar',
      'کنواں': 'kuwan', 'چشمہ': 'chashma', 'آبشار': 'aabshar', 'باغیچہ': 'bagheecha',
      'کیاری': 'kiyari', 'بیج': 'beej', 'جڑیں': 'jarein', 'تنا': 'tana',
      'شاخ': 'shaakh', 'شاخیں': 'shaakhein', 'کلی': 'kali', 'کلیاں': 'kaliyan',
      'فصل': 'fasal', 'فصلیں': 'faslein', 'گندم': 'gandum', 'مکئی': 'makai',
      'کپاس': 'kapaas', 'سرسوں': 'sarson', 'چراغ': 'chiragh', 'شمع': 'shama',
      'شعلہ': 'shola', 'چنگاری': 'chingari', 'راکھ': 'raakh', 'انگارہ': 'angara',
      'بھاپ': 'bhaap', 'دھندلی': 'dhundli', 'چمکیلا': 'chamkeela', 'سنہری': 'sunehri',
      'بھورا': 'bhoora', 'گلابی': 'gulabi', 'جامنی': 'jaamni', 'نارنجی': 'narangi',
      'آسمانی': 'aasmani', 'سرمئی': 'surmai', 'فیروزی': 'firozi', 'کتھئی': 'kathai',
      'سیاہ': 'siyah', 'سفیدی': 'safedi', 'سرخ': 'surkh', 'زرد': 'zard',
      'نیلی': 'neeli', 'ہری': 'hari', 'پیلی': 'peeli', 'چوتھائی': 'chauthai',
      'تہائی': 'tihai', 'پونے': 'paune', 'سوا': 'sawa', 'ڈیڑھ': 'derh',
      'ڈھائی': 'dhai', 'ساڑھے': 'saarhe', 'صفر': 'sifar', 'اکائی': 'ikai',
      'دہائی': 'dahai', 'سینکڑا': 'sainkra', 'ارب': 'arab', 'کھرب': 'kharab',
      'بےانتہا': 'be-inteha', 'گھنٹوں': 'ghanton', 'منٹوں': 'minton', 'سیکنڈوں': 'secondon',
      'دنوں': 'dinon', 'راتوں': 'raaton', 'ہفتوں': 'hafton', 'مہینوں': 'mahinon',
      'سالوں': 'saalon', 'صدی': 'sadi', 'صدیاں': 'sadiyan', 'عصر': 'asar',
      'سحر': 'sehar', 'فجر': 'fajr', 'ظہر': 'zuhr', 'عشاء': 'isha',
      'تہجد': 'tahajjud', 'نفل': 'nafal', 'سجدہ': 'sajda', 'رکوع': 'ruku',
      'قیام': 'qiyam', 'تشہد': 'tashahhud', 'تسبیح': 'tasbeeh', 'درود': 'durood',
      'آیت': 'aayat', 'آیات': 'aayaat', 'سورہ': 'surah', 'سورت': 'soorat',
      'پارہ': 'para', 'مسئلے': 'masle', 'فتوی': 'fatwa', 'عالم': 'aalim',
      'علماء': 'ulama', 'امام': 'imam', 'قاری': 'qari', 'مؤذن': 'moazzin',
      'مفتی': 'mufti', 'ولی': 'wali', 'نبی': 'nabi', 'رسول': 'rasool',
      'صحابی': 'sahabi', 'صحابہ': 'sahaba', 'فرشتہ': 'farishta', 'فرشتے': 'farishte',
      'شیطان': 'shaitan', 'جنات': 'jinnaat', 'جادو': 'jaadu', 'جادوگر': 'jadugar',
      'تعویذ': 'taweez', 'نظر': 'nazar', 'نظریں': 'nazrein', 'نگاہ': 'nigaah',
      'نگاہیں': 'nigaahein', 'جھلک': 'jhalak', 'تصور': 'tasawwur', 'خیالات': 'khayalaat',
      'وہمی': 'wehmi', 'وہم': 'weham', 'گمان': 'gumaan', 'اندیشہ': 'andesha',
      'خدشہ': 'khadsha', 'خدشات': 'khadshaat', 'خطرات': 'khatraat', 'حفاظت': 'hifazat',
      'سلامتی': 'salamati', 'سکونت': 'sukoonat', 'رہائش': 'rehaish', 'مقامات': 'muqamaat',
      'جگہیں': 'jagahein', 'کونے': 'kone', 'کنارے': 'kinare', 'دروازے': 'darwaze',
      'کھڑکیاں': 'khirkiyan', 'دیواریں': 'deewarein', 'چھتیں': 'chhatein', 'سڑکیں': 'sarkein',
      'گلیاں': 'galiyan', 'بازاروں': 'bazaaron', 'دکانیں': 'dukaanein', 'دکانوں': 'dukaanon',
      'شہروں': 'shehron', 'ملکوں': 'mulkon', 'ممالک': 'mumalik', 'اقوام': 'aqwaam',
      'زبانیں': 'zubaanein', 'کتابوں': 'kitaabon', 'صفحہ': 'safha', 'صفحات': 'safhaat',
      'سطر': 'satar', 'باب': 'baab', 'عنوان': 'unwaan', 'موضوع': 'mauzoo',
      'موضوعات': 'mauzooaat', 'نقطہ': 'nuqta', 'دائرہ': 'daira', 'لکیر': 'lakeer',
      'لکیریں': 'lakeerein', 'تصاویر': 'tasaweer', 'خاکے': 'khake', 'رنگوں': 'rangon',
      'آوازیں': 'aawazein', 'تال': 'taal', 'دھن': 'dhun', 'موسیقی': 'moseeqi',
      'ساز': 'saaz', 'ڈھول': 'dhol', 'بانسری': 'bansuri', 'گٹار': 'guitar',
      'پیانو': 'piano', 'نغمہ': 'naghma', 'ترانہ': 'tarana', 'فلم': 'film',
      'فلمیں': 'filmein', 'ڈرامہ': 'drama', 'ڈرامے': 'drame', 'قسط': 'qist',
      'اقساط': 'iqsaat', 'سیزن': 'season', 'کرداروں': 'kirdaron', 'اداکار': 'adakaar',
      'اداکارہ': 'adakara', 'اداکاری': 'adakari', 'ہدایتکار': 'hidayatkar', 'مصنف': 'musannif',
      'شاعر': 'shair', 'صحافی': 'sahafi', 'اینکر': 'anchor', 'رپورٹر': 'reporter',
      'اخبار': 'akhbaar', 'اخبارات': 'akhbaraat', 'رسالہ': 'risala', 'میگزین': 'magazine',
      'خبروں': 'khabron', 'بلیٹن': 'bulletin', 'نشریات': 'nashriyaat', 'ریڈیو': 'radio',
      'سینما': 'cinema', 'تھیٹر': 'theater', 'اسٹیج': 'stage', 'پرفارمنس': 'performance',
      'پروگرام': 'program', 'شو': 'show', 'ایونٹ': 'event', 'کانفرنس': 'conference',
      'سیمینار': 'seminar', 'ورکشاپ': 'workshop', 'میٹنگ': 'meeting', 'مذاکرات': 'muzakraat',
      'جملوں': 'jumlon', 'الفاظوں': 'alfaazon', 'معنی': 'maani', 'مفہوم': 'mafhoom',
      'تشریح': 'tashreeh', 'ترجمہ': 'tarjuma', 'تلفظ': 'talaffuz', 'لہجے': 'lehje',
      'املا': 'imla', 'گرامر': 'grammar', 'قواعد': 'qawaid', 'لغت': 'lughat',
      'ڈکشنری': 'dictionary', 'جستجو': 'justuju', 'کھوج': 'khoj', 'دریافت': 'daryaft',
      'ایجاد': 'ijaad', 'ایجادات': 'ijaadaat', 'ٹیکنالوجی': 'technology', 'سائنسی': 'sainsi',
      'مشین': 'machine', 'مشینیں': 'machinein', 'مشینری': 'machinery', 'آلہ': 'aala',
      'آلات': 'aalaat', 'پرزہ': 'purza', 'پرزے': 'purze', 'انجن': 'engine',
      'موٹر': 'motor', 'پمپ': 'pump', 'جنریٹر': 'generator', 'میٹر': 'meter',
      'سینسر': 'sensor', 'سرکٹ': 'circuit', 'روبوٹ': 'robot', 'ڈرون': 'drone',
      'سیٹلائٹ': 'satellite', 'خلا': 'khala', 'سیارہ': 'sayyara', 'سیارے': 'sayyare',
      'کہکشاں': 'kehkashan', 'کائنات': 'kainaat', 'مخلوق': 'makhlooq', 'مخلوقات': 'makhlooqaat',
      'قدرت': 'qudrat', 'ماحولیات': 'mahauliyaat', 'آلودگی': 'aaloodgi', 'شجرکاری': 'shajarkari',
      'توانائی': 'tawanai', 'ایندھن': 'eendhan', 'کوئلے': 'koile', 'معدنیات': 'madaniyaat',
      'وسائل': 'wasail', 'ذرائع': 'zaraye', 'ذریعہ': 'zariya', 'واسطہ': 'wasta',
      'تعلقات': 'taaluqaat', 'رابطہ': 'rabta', 'رابطے': 'rabte', 'مواصلات': 'muwasilaat',
      'وابستہ': 'wabasta', 'منسلک': 'munsalik', 'معاون': 'muawin', 'معاونت': 'muawanat',
      'دسترس': 'dastaras', 'رسائی': 'rasai', 'اندراج': 'indiraaj', 'رجسٹریشن': 'registration',
      'تصدیقی': 'tasdeeqi', 'اختیارات': 'ikhtiyaraat', 'فرائض': 'faraiz', 'جوابدہ': 'jawabdeh',
      'احتساب': 'ehtisaab', 'کرپشن': 'corruption', 'رشوت': 'rishwat', 'سفارش': 'sifarish',
      'میرٹ': 'merit', 'شفافیت': 'shaffafiyat', 'ترجیح': 'tarjeeh', 'ترجیحات': 'tarjeehaat',
      'انتخاب': 'intikhab', 'انتخابات': 'intikhabaat', 'ووٹ': 'vote', 'امیدوار': 'umeedwar',
      'پارٹی': 'party', 'جماعت': 'jamaat', 'اسمبلی': 'assembly', 'پارلیمنٹ': 'parliament',
      'آئین': 'aaeen', 'قوانین': 'qawaneen', 'عدلیہ': 'adliya', 'انتظامیہ': 'intizamiya',
      'محکمہ': 'mehkama', 'وزارت': 'wizarat', 'سفارتخانہ': 'sifaratkhana', 'معیشت': 'maeeshat',
      'معاشی': 'maashi', 'مالی': 'maali', 'مالیاتی': 'maliyati', 'کاروباری': 'karobari',
      'صنعت': 'sanaat', 'صنعتی': 'sanaati', 'زراعت': 'zaraat', 'زرعی': 'zarai',
      'تجاری': 'tijari', 'عالمی': 'aalmi', 'قومی': 'qaumi', 'مقامی': 'muqami',
      'دیہی': 'dehi', 'سرکاری': 'sarkari', 'نجی': 'niji', 'عوامی': 'awaami',
      'فلاحی': 'falahi', 'خیراتی': 'khairati', 'رضاکار': 'razakar', 'سماجی': 'samaji',
      'سیاسی': 'siyasi', 'مذہبی': 'mazhabi', 'دینی': 'deeni', 'دنیاوی': 'duniyawi',
      'روحانی': 'roohani', 'جسمانی': 'jismani', 'عقلی': 'aqli', 'قلبی': 'qalbi',
      'اندرونی': 'androoni', 'بیرونی': 'berooni', 'اوپری': 'oopari', 'نچلا': 'nichla',
      'نچلی': 'nichli', 'درمیانی': 'darmiyani', 'حتمی': 'hatmi', 'فائنل': 'final',
      'روزانہ': 'rozana', 'ماہانہ': 'mahana', 'سالانہ': 'salana', 'بروقت': 'barwaqt',
      'بےوقت': 'bewaqt', 'ناگہانی': 'nagahani', 'متوقع': 'mutawaqqe', 'غیرمتوقع': 'ghair-mutawaqqe',
      'یقینی': 'yaqeeni', 'غیریقینی': 'ghair-yaqeeni', 'مشکوک': 'mashkook', 'مستند': 'mustanad',
      'غیرمستند': 'ghair-mustanad', 'معتبر': 'motabar', 'بےبنیاد': 'bebunyad', 'کھری': 'khari',
      'کھرا': 'khara', 'دھلا': 'dhula', 'سنوارا': 'sanwara', 'خوشنما': 'khushnuma',
      'دلکش': 'dilkash', 'جاذب': 'jazib', 'پروقار': 'purwaqar', 'متاثر': 'mutasir',
      'متاثرکن': 'mutasirkun', 'اثر': 'asar', 'اثرات': 'asraat', 'تاثر': 'taassur',
      'تاثرات': 'taassuraat', 'ردعمل': 'radd-e-amal', 'نتائج': 'nataij', 'ثمر': 'samar',
      'محصول': 'mehsool', 'پیداوار': 'paidawar', 'کھپت': 'khapat', 'لاگت': 'laagat',
      'مزدوری': 'mazdoori', 'اجرت': 'ujrat', 'آمدنی': 'aamdani', 'آمدن': 'aamdan',
      'اخراجات': 'ikhrajaat', 'بقایا': 'baqaya', 'قسطیں': 'qistein', 'سود': 'sood',
      'کیش': 'cash', 'ٹرانسفر': 'transfer', 'بیلنس': 'balance', 'اکاؤنٹس': 'accounts',
      'ریکارڈز': 'records', 'انٹری': 'entry', 'فہرست': 'fehrist', 'لسٹ': 'list',
      'چارٹ': 'chart', 'گراف': 'graph', 'ٹیبل': 'table', 'کالم': 'column',
      'قطار': 'qatar', 'خانہ': 'khana', 'ڈبہ': 'dabba', 'ڈبے': 'dabbe',
      'پیکٹ': 'packet', 'بوتل': 'botal', 'بوتلیں': 'botlein', 'تھیلا': 'thaila',
      'تھیلی': 'thaili', 'بوری': 'bori', 'رستہ': 'rasta', 'پگڈنڈی': 'pagdandi',
      'شاہراہ': 'shahrah', 'موٹروے': 'motorway', 'ٹھکانہ': 'thikana', 'روانگی': 'rawangi',
      'آمد': 'aamad', 'واپسی': 'wapsi', 'رخصت': 'rukhsat', 'الوداع': 'alvida',
      'خیرمقدم': 'khair-maqdam', 'استقبال': 'istiqbal', 'میزبانی': 'mezbani', 'تواضع': 'tawazo',
      'محبتیں': 'mohabbatein', 'چاہتیں': 'chahatein', 'نیک': 'nek', 'صالح': 'saleh',
      'پارسائی': 'parsai', 'پرہیزگار': 'parhezgar', 'متقی': 'muttaqi', 'خداوند': 'khudawand',
      'پروردگار': 'parwardigar', 'خالق': 'khaliq', 'رازق': 'raziq', 'رحیم': 'Raheem',
      'رحمان': 'Rahman', 'کریم': 'Kareem', 'غفور': 'Ghafoor', 'ودود': 'Wadood',
      'شکرگزار': 'shukarguzar', 'ناشکرا': 'nashukra', 'احسان': 'ehsaan', 'احسانمند': 'ehsaanmand',
      'ممنون': 'mamnoon', 'مشکور': 'mashkoor', 'نوازش': 'nawazish', 'کرم': 'karam',
      'عنایت': 'inayat', 'لطف': 'lutf', 'شفقت': 'shafqat', 'پرورش': 'parwarish',
      'نگرانی': 'nigrani', 'چوکس': 'chaukas', 'تیاریاں': 'tayyariyan', 'انتظام': 'intizam',
      'انتظامات': 'intizamaat', 'بندوبست': 'bandobast', 'سہولتیں': 'sahulatein', 'مناسبت': 'munasibat',
      'ضرورتیں': 'zarooratein', 'خواہشیں': 'khwahishein', 'امیدیں': 'umeedein', 'خوابوں': 'khwabon',
      'تعبیر': 'tabeer', 'حقیقتیں': 'haqeeqatein', 'سچائیاں': 'sachaiyan', 'کہانیوں': 'kahaniyon',
      'قصہ': 'qissa', 'قصے': 'qisse', 'داستان': 'dastaan', 'تذکرہ': 'tazkira',
      'حوالہ': 'hawala', 'ثبوتوں': 'subooton', 'نشانیاں': 'nishaniyan', 'علامات': 'alaamaat',
      'تجربات': 'tajurbaat', 'مشاہدہ': 'mushahida', 'مشاہدات': 'mushahidaat', 'نتیجے': 'nateeje',
      'فیصلے': 'faisle', 'اقدام': 'iqdaam', 'اقدامات': 'iqdaamaat', 'قدم': 'qadam',
      'قدموں': 'qadmon', 'چال': 'chaal', 'تبدیلیاں': 'tabdeeliyan', 'بہترا': 'behtar',
      'بہتریں': 'behtareen', 'کمزوریاں': 'kamzoriyan', 'طاقتیں': 'taqatein', 'جدھر': 'jidhar',
      'کدھر': 'kidhar', 'تدھر': 'tidhar', 'جتنا': 'jitna', 'جتنی': 'jitni',
      'جتنے': 'jitne', 'اتنا': 'itna', 'اتنی': 'itni', 'اتنے': 'itne',
      'یوں': 'yun', 'توں': 'tun', 'کیونکر': 'kyunkar', 'جوں': 'jun',
      'ہوئیں': 'huin', 'گئیں': 'gayin', 'رہیں': 'rahein', 'ملیں': 'milein',
      'سنیں': 'sunein', 'سمجھیں': 'samjhein', 'رکھیں': 'rakhein', 'رہوں': 'rahoon',
      'چلوں': 'chaloon', 'دیکھوں': 'dekhoon', 'سنوں': 'sunoon', 'بولوں': 'boloon',
      'لکھوں': 'likhoon', 'پڑھوں': 'parhoon', 'سمجھوں': 'samjhoon', 'بناؤں': 'banaoon',
      'لگاؤں': 'lagaoon', 'دکھاؤں': 'dikhaoon', 'آؤں': 'aaoon', 'کھاؤں': 'khaoon',
      'پیوں': 'piyoon', 'سوؤں': 'sooon', 'بیٹھوں': 'baithoon', 'اٹھوں': 'uthoon',
      'رکھوں': 'rakhoon', 'چھوڑوں': 'chhoroon', 'پکڑوں': 'pakroon', 'بھیجوں': 'bhejoon',
      'ڈھونڈوں': 'dhoondoon', 'مانوں': 'maanoon', 'جانوں': 'jaanoon', 'پہچانوں': 'pehchanoon',
      'پہچاننا': 'pehchanna', 'پہچانتا': 'pehchanta', 'پہچانا': 'pehchana', 'پہچانی': 'pehchani',
      'بھولتا': 'bhoolta', 'سمجھاتے': 'samjhate', 'سمجھاتی': 'samjhati', 'دکھاتے': 'dikhate',
      'دکھاتی': 'dikhati', 'بنواتے': 'banwate', 'کرواتے': 'karwate', 'ہٹاتے': 'hatate',
      'مٹاتے': 'mitate', 'بچاتے': 'bachate', 'پھیلاتے': 'phailate', 'سکھاتے': 'sikhate',
      'کھاتے': 'khate', 'پیتے': 'peete', 'جاگتے': 'jaagte', 'بیٹھتے': 'baithte',
      'اٹھتے': 'uthte', 'بھاگتے': 'bhaagte', 'دوڑتے': 'daurte', 'گھومتے': 'ghoomte',
      'مسکراتے': 'muskurate', 'پوچھتے': 'puchte', 'ڈھونڈتے': 'dhoondte', 'مانتے': 'maante',
      'پہچانتے': 'pehchante', 'بدلتے': 'badalte', 'نکلتے': 'nikalte', 'پہنچتے': 'pohanchte',
      'گزرتے': 'guzarte', 'چھوڑتے': 'chhorte', 'پکڑتے': 'pakarte', 'بھیجتے': 'bhejte',
      'ڈالتے': 'daalte', 'کھولتے': 'kholte', 'توڑتے': 'torte', 'جوڑتے': 'jorte',
      'کاٹتے': 'kaatte', 'مارتے': 'maarte', 'گرتے': 'girte', 'اڑتے': 'urte',
      'چڑھتے': 'charhte', 'اترتے': 'utarte', 'سیکھتے': 'seekhte', 'پکاتے': 'pakate',
      'دھوتے': 'dhote', 'پہنتے': 'pehante', 'مانگتے': 'maangte', 'بانٹتے': 'baantte',
      'سمیٹتے': 'samaitte', 'پھینکتے': 'phenkte', 'کھینچتے': 'kheenchte', 'دباتے': 'dabate',
      'بڑھاتے': 'barhate', 'گھٹاتے': 'ghatate', 'سنبھالتے': 'sambhalte', 'نبھاتے': 'nibhate',
      'اپناتے': 'apnate', 'آزماتے': 'aazmate', 'چمکاتے': 'chamkate', 'جلاتے': 'jalate',
      'بجھاتے': 'bujhate', 'ابالتے': 'ubaalte', 'جماتے': 'jamate', 'پگھلاتے': 'pighlate',
      'سلجھاتے': 'suljhate', 'الجھاتے': 'uljhate', 'پھنساتے': 'phansate', 'بکھیرتے': 'bikhairte',
      'سنوارتے': 'sanwarte', 'بگاڑتے': 'bigarte', 'سدھارتے': 'sudhaarte', 'جوابات': 'jawabaat',
      'امتحانات': 'imtehanaat', 'کوششیں': 'koshishein', 'کامیابیاں': 'kamyabiyan', 'ناکامیاب': 'nakamyab',
      'مسکراہٹیں': 'muskurahatein', 'حکمت': 'hikmat', 'دانائی': 'danai', 'دوراندیشی': 'door-andeshi',
      'فراست': 'firasat', 'بصیرت': 'baseerat', 'شعور': 'shaoor', 'آگاہی': 'aagahi',
      'آگاہ': 'aagah', 'واقف': 'waqif', 'ناواقف': 'nawaqif', 'انجانے': 'anjaane',
      'غلطی': 'ghalti', 'غلطیاں': 'ghaltiyan', 'کوتاہی': 'kotahi', 'قصور': 'qusoor',
      'بےقصور': 'bequsoor', 'گنہگار': 'gunahgar', 'معصومیت': 'masoomiyat', 'سزاوار': 'sazawar',
      'مستحق': 'mustahiq', 'حقدار': 'haqdar', 'وارث': 'waris', 'وراثت': 'wirasat',
      'جائیدادیں': 'jaidadein', 'املاک': 'amlaak', 'ملکیت': 'milkiyat', 'قبضہ': 'qabza',
      'دخل': 'dakhal', 'کنٹرول': 'control', 'تسلط': 'tasallut', 'غلبہ': 'ghalba',
      'اثرورسوخ': 'asar-o-rasookh', 'دبدبہ': 'dabdaba', 'رعب': 'roab', 'ہیبت': 'haibat',
      'وقار': 'waqar', 'شان': 'shaan', 'شوکت': 'shaukat', 'عظمت': 'azmat',
      'عظیم': 'azeem', 'بلند': 'buland', 'بلندی': 'bulandi', 'پستی': 'pasti',
      'پست': 'past', 'عروج': 'urooj', 'نشیب': 'nasheb', 'فراز': 'faraz',
      'انقلابات': 'inqilabaat', 'تاریخی': 'tareekhi', 'یادگاری': 'yaadgari', 'نازک': 'nazuk',
      'حساس': 'hassaas', 'محتاط': 'mohtaat', 'سنجیدہ': 'sanjeeda', 'سنجیدگی': 'sanjeedgi',
      'غیرسنجیدہ': 'ghair-sanjeeda', 'شوخ': 'shokh', 'چنچل': 'chanchal', 'شرارتی': 'shararti',
      'شرارت': 'shararat', 'قہقہہ': 'qehqaha', 'قہقہے': 'qehqahe', 'خاموشیاں': 'khamoshiyan',
      'سناٹا': 'sannata', 'گہماگہمی': 'gehma-gehmi', 'ہلچل': 'halchal', 'بھگدڑ': 'bhagdar',
      'افراتفری': 'afra-tafri', 'انتشار': 'intishar', 'بدنظمی': 'badnazmi', 'ڈسپلن': 'discipline',
      'قاعدہ': 'qaida', 'ضابطے': 'zabte', 'آداب': 'aadaab', 'طرز': 'tarz',
      'سلیقے': 'saleeqe', 'قرینہ': 'qareena', 'نفاست': 'nafasat', 'باریکی': 'bareeki',
      'باریک': 'bareek', 'اونچی': 'oonchi', 'نیچی': 'neechi', 'چوڑی': 'chauri',
      'چوڑا': 'chaura', 'دھیمی': 'dheemi', 'دھیما': 'dheema', 'تیزتر': 'tez-tar',
      'سختگیر': 'sakhtgeer', 'بداخلاق': 'bad-ikhlaq', 'ملنسار': 'milansaar', 'چڑچڑا': 'chirchira',
      'غصیلا': 'ghuseela', 'صبرآزما': 'sabar-aazma', 'شرمناک': 'sharmnak', 'افسوسناک': 'afsosnak',
      'المناک': 'alamnak', 'دردناک': 'dardnak', 'خوفناک': 'khaufnak', 'ہولناک': 'haulnak',
      'مبارک': 'mubarak', 'مبارکباد': 'mubarakbaad', 'تہنیت': 'tehniyat', 'تعزیت': 'taziyat',
      'فاتحہ': 'fatiha', 'جنازہ': 'janaza', 'قبر': 'qabar', 'قبرستان': 'qabristan',
      'کفن': 'kafan', 'تدفین': 'tadfeen', 'وفات': 'wafaat', 'انتقال': 'intiqaal',
      'پیدائش': 'paidaish', 'ولادت': 'wiladat', 'سالگرہ': 'saalgirah', 'تہوار': 'tehwaar',
      'جشن': 'jashn', 'خوشیاں': 'khushiyan', 'مبارکیں': 'mubarakein', 'تحائف': 'tahaif',
      'مٹھائیاں': 'mithaiyan', 'پکوان': 'pakwaan', 'دسترخوان': 'dastarkhwan', 'ضیافت': 'ziyafat',
      'ولیمہ': 'walima', 'نکاح': 'nikah', 'رخصتی': 'rukhsati', 'مہندی': 'mehndi',
      'بارات': 'baraat', 'دلہا': 'dulha', 'دلہن': 'dulhan', 'زیور': 'zewar',
      'زیورات': 'zewaraat', 'ہیرا': 'heera', 'ہیرے': 'heere', 'موتی': 'moti',
      'یاقوت': 'yaqoot', 'زمرد': 'zamurrad', 'نگینہ': 'nageena', 'بالی': 'baali',
      'بالیاں': 'baaliyan', 'جھمکے': 'jhumke', 'پائل': 'payal', 'گجرا': 'gajra',
      'سنگھار': 'singhaar', 'سیلفی': 'selfie', 'البم': 'album', 'گیلری': 'gallery',
      'کیمرے': 'camere', 'لینز': 'lens', 'فلیش': 'flash', 'برائٹنس': 'brightness',
      'کنٹراسٹ': 'contrast', 'سیچوریشن': 'saturation', 'شیڈوز': 'shadows', 'ایڈیٹرز': 'editors',
      'آڈیوز': 'audios', 'کلرز': 'colors', 'فونٹس': 'fonts', 'اسٹائلز': 'styles',
      'تھیمز': 'themes', 'بٹنز': 'buttons', 'آئیکنز': 'icons', 'پینلز': 'panels',
      'فائلیں': 'filein', 'فولڈرز': 'folders', 'پروجیکٹس': 'projects', 'اپڈیٹس': 'updates',
      'ورژنز': 'versions', 'ریکارڈر': 'recorder', 'پلیئر': 'player', 'اسپیکرز': 'speakers',
      'ہیڈفونز': 'headphones', 'کیم': 'cam', 'سافٹویئرز': 'softwares', 'براڈبینڈ': 'broadband',
      'فائبر': 'fiber', 'سم': 'SIM', 'پیکجز': 'packages', 'نیاپے': 'NayaPay',
      'جاز': 'Jazz', 'زونگ': 'Zong', 'یوفون': 'Ufone', 'واپڈا': 'WAPDA',
      'بلز': 'bills', 'لوڈشیڈنگ': 'load shedding', 'انورٹرز': 'inverters', 'بیٹریاں': 'batteriyan',
      'پنکھے': 'pankhe', 'لائٹیں': 'lightein', 'تاریں': 'taarein', 'ساکٹ': 'socket',
      'پلگ': 'plug', 'ایڈاپٹر': 'adapter', 'چارجرز': 'chargers', 'ریموٹ': 'remote',
      'اسکرینیں': 'screenein', 'پرنٹر': 'printer', 'اسکینر': 'scanner', 'اسٹوڈیو': 'studio',
      'ڈیسک': 'desk', 'چیئر': 'chair', 'روم': 'room', 'آفس': 'office',
      'جاب': 'job', 'ٹاسک': 'task', 'ٹاسکس': 'tasks', 'گولز': 'goals',
      'ٹارگٹ': 'target', 'ڈیڈلائن': 'deadline', 'شیڈول': 'schedule', 'روٹین': 'routine',
      'پریکٹس': 'practice', 'ٹریننگ': 'training', 'ورکنگ': 'working', 'لرننگ': 'learning',
      'ارننگز': 'earnings', 'نالج': 'knowledge', 'ایکسپیرینس': 'experience', 'آئیڈیا': 'idea',
      'آئیڈیاز': 'ideas', 'کونسیپٹ': 'concept', 'اسٹریٹجی': 'strategy', 'پراسس': 'process',
      'سسٹمز': 'systems', 'میتھڈ': 'method', 'ٹیکنیک': 'technique', 'ٹیکنیکس': 'techniques',
      'اسٹیپ': 'step', 'اسٹیپس': 'steps', 'پوائنٹ': 'point', 'پوائنٹس': 'points',
      'ٹاپک': 'topic', 'ٹاپکس': 'topics', 'سبجیکٹ': 'subject', 'چیپٹر': 'chapter',
      'سیکشن': 'section', 'پارٹ': 'part', 'پارٹس': 'parts', 'سیریز': 'series',
      'ایپیسوڈ': 'episode', 'سیکول': 'sequel', 'ٹریلر': 'trailer', 'ٹیزر': 'teaser',
      'پرومو': 'promo', 'ایڈ': 'ad', 'ایڈز': 'ads', 'اسپانسر': 'sponsor',
      'کولیب': 'collab', 'چیلنج': 'challenge', 'ٹرینڈ': 'trend', 'ٹرینڈنگ': 'trending',
      'وائرل': 'viral', 'ریچ': 'reach', 'امپریشن': 'impression', 'امپریشنز': 'impressions',
      'انگیجمنٹ': 'engagement', 'الگورتھم': 'algorithm', 'ٹیگ': 'tag', 'ٹیگز': 'tags',
      'ڈسکرپشن': 'description', 'بینر': 'banner', 'پوسٹر': 'poster', 'فلائر': 'flyer',
      'کارڈز': 'cards', 'پیکجنگ': 'packaging', 'لیبل': 'label', 'پروٹوٹائپ': 'prototype',
      'بریف': 'brief', 'کلائنٹس': 'clients', 'ریویژن': 'revision', 'فیڈبیک': 'feedback',
      'ریزیومے': 'resume', 'انٹرویوز': 'interviews', 'سلیکشن': 'selection', 'آفرز': 'offers',
      'بجٹس': 'budgets', 'ریٹ': 'rate', 'ریٹس': 'rates', 'پرائس': 'price',
      'پرائسنگ': 'pricing', 'کوسٹ': 'cost', 'پرافٹ': 'profit', 'لاس': 'loss',
      'سروسز': 'services', 'پروڈکٹس': 'products', 'شاپ': 'shop', 'اسٹور': 'store',
      'برینڈ': 'brand', 'برینڈنگ': 'branding', 'کسٹمرز': 'customers', 'سیلز': 'sales',
      'آرڈرز': 'orders', 'شپنگ': 'shipping', 'پارسل': 'parcel', 'کورئیر': 'courier',
      'ٹریکنگ': 'tracking', 'ریٹرن': 'return', 'ریفنڈ': 'refund', 'ریویوز': 'reviews',
      'ریٹنگ': 'rating', 'اسٹار': 'star', 'اسٹارز': 'stars', 'سپورٹ': 'support',
      'ہیلپ': 'help', 'اوریجنل': 'original', 'لوکل': 'local', 'امپورٹڈ': 'imported',
      'ٹیسٹنگ': 'testing', 'ڈیمو': 'demo', 'ٹرائل': 'trial', 'پیک': 'pack',
      'بنڈل': 'bundle', 'ڈیلز': 'deals', 'کوپن': 'coupon', 'واؤچر': 'voucher',
      'بونس': 'bonus', 'ریوارڈ': 'reward', 'گفٹ': 'gift', 'سرپرائز': 'surprise',
      'پیکیج': 'package', 'سبسکرپشن': 'subscription', 'منتھلی': 'monthly', 'ایئرلی': 'yearly',
      'ویکلی': 'weekly', 'ڈیلی': 'daily', 'ٹائملی': 'timely', 'ارلی': 'early',
      'کوئک': 'quick', 'ایزی': 'easy', 'سمارٹ': 'smart', 'الٹرا': 'ultra',
      'میکس': 'max', 'پلس': 'plus', 'منی': 'mini', 'نارمل': 'normal',
      'اسٹینڈرڈ': 'standard', 'ہائی': 'high', 'میڈیم': 'medium', 'اسمال': 'small',
      'لارج': 'large', 'ایکسٹرا': 'extra', 'فل': 'full', 'ہاف': 'half',
      'سنگل': 'single', 'ڈبل': 'double', 'ٹرپل': 'triple', 'ملٹی': 'multi',
      'آل': 'all', 'زیرو': 'zero', 'ون': 'one', 'ٹو': 'two',
      'تھری': 'three', 'فور': 'four', 'فائیو': 'five', 'سکس': 'six',
      'سیون': 'seven', 'ایٹ': 'eight', 'نائن': 'nine', 'ٹین': 'ten',
      'ہنڈریڈ': 'hundred', 'تھاؤزنڈ': 'thousand', 'ملین': 'million', 'بلین': 'billion',
      'گا': 'ga', 'گی': 'gi', 'گے': 'ge', 'گیں': 'gin',
      'چکا': 'chuka', 'چکی': 'chuki', 'چکے': 'chuke', 'چکیں': 'chukein',
      'سکو': 'sako', 'سکے': 'sake', 'پائے': 'paye', 'پاؤ': 'pao',
      'رہنے': 'rehne', 'لگنے': 'lagne', 'بننے': 'banne', 'پڑنے': 'parne',
      'دینے': 'dene', 'لینے': 'lene', 'ملنے': 'milne', 'چلنے': 'chalne',
      'رکھنے': 'rakhne', 'دیکھنے': 'dekhne', 'سننے': 'sunne', 'بولنے': 'bolne',
      'لکھنے': 'likhne', 'پڑھنے': 'parhne', 'سمجھنے': 'samajhne', 'بتانے': 'batane',
      'بنانے': 'banane', 'لگانے': 'lagane', 'دکھانے': 'dikhane', 'چلانے': 'chalane',
      'سیکھنے': 'seekhne', 'خریدنے': 'khareedne', 'بیچنے': 'bechne', 'کمانے': 'kamane',
      'بچانے': 'bachane', 'ہٹانے': 'hatane', 'مٹانے': 'mitane', 'بدلنے': 'badalne',
      'کھولنے': 'kholne', 'توڑنے': 'torne', 'جوڑنے': 'jorne', 'کاٹنے': 'kaatne',
      'مارنے': 'marne', 'بھیجنے': 'bhejne', 'ڈالنے': 'daalne', 'نکالنے': 'nikaalne',
      'پہنچنے': 'pohanchne', 'گزرنے': 'guzarne', 'چھوڑنے': 'chhorne', 'پکڑنے': 'pakarne',
      'ڈھونڈنے': 'dhoondne', 'سوچنے': 'sochne', 'پوچھنے': 'puchne', 'جاننے': 'jaanne',
      'ماننے': 'maanne', 'پہچاننے': 'pehchanne', 'کروانے': 'karwane', 'بنوانے': 'banwane',
      'منگوانے': 'mangwane', 'بھجوانے': 'bhijwane', 'سکھانے': 'sikhane', 'پڑھانے': 'parhane',
      'سمجھانے': 'samjhane', 'پکانے': 'pakane', 'دھونے': 'dhone', 'پہننے': 'pehanne',
      'کھیلنے': 'khelne', 'ہنسنے': 'hansne', 'رونے': 'rone', 'سونے': 'sone',
      'جاگنے': 'jaagne', 'بیٹھنے': 'baithne', 'اٹھنے': 'uthne', 'بھاگنے': 'bhaagne',
      'دوڑنے': 'daurne', 'گھومنے': 'ghoomne', 'رکنے': 'rukne', 'روکنے': 'rokne',
      'کھانے': 'khane', 'پینے': 'peene', 'لانے': 'lane', 'بھرنے': 'bharne',
      'مرنے': 'marne', 'جینے': 'jeene', 'لڑنے': 'larne', 'جیتنے': 'jeetne',
      'ہارنے': 'haarne', 'بھولنے': 'bhoolne', 'بچنے': 'bachne', 'گرنے': 'girne',
      'اڑنے': 'urne', 'چڑھنے': 'charhne', 'اترنے': 'utarne', 'پھیلنے': 'phailne',
      'سمیٹنے': 'samaitne', 'چھپانے': 'chhupane', 'بانٹنے': 'baantne', 'سنبھالنے': 'sambhalne',
      'آزمانے': 'aazmane', 'اپنانے': 'apnane', 'نبھانے': 'nibhane', 'بڑھانے': 'barhaane',
      'گھٹانے': 'ghatane', 'جلانے': 'jalane', 'بجھانے': 'bujhane', 'پھینکنے': 'phenkne',
      'کھینچنے': 'kheenchne', 'دبانے': 'dabane', 'موڑنے': 'morne', 'پلٹنے': 'palatne',
      'لوٹنے': 'lautne', 'چپکنے': 'chipakne', 'اٹکنے': 'atakne', 'مسکرانے': 'muskurane',
      'انٹر': 'enter', 'اٹیک': 'attack', 'اٹیکٹ': 'attack', 'اٹیکس': 'attacks',
      'اٹریکٹ': 'attract', 'اٹریکشن': 'attraction', 'ڈیفنس': 'defense', 'ڈیفینڈ': 'defend',
      'اسٹارٹ': 'start', 'سٹارٹ': 'start', 'اسٹاپ': 'stop', 'سٹاپ': 'stop',
      'ریڈی': 'ready', 'ویٹ': 'wait', 'ٹرائی': 'try', 'یوز': 'use',
      'یوزر': 'user', 'یوزرز': 'users', 'فائنڈ': 'find', 'ریلی': 'really',
      'ایکچولی': 'actually', 'ایکچوئلی': 'actually', 'بیسکلی': 'basically', 'اوبویسلی': 'obviously',
      'ڈیفینیٹلی': 'definitely', 'ڈیفینٹلی': 'definitely', 'ایگزیکٹلی': 'exactly', 'سیریسلی': 'seriously',
      'سیریس': 'serious', 'اونسٹلی': 'honestly', 'نارملی': 'normally', 'جنرلی': 'generally',
      'جنرل': 'general', 'اسپیشلی': 'especially', 'اسپیشل': 'special', 'سپیشل': 'special',
      'پراپرلی': 'properly', 'پراپر': 'proper', 'کلیئرلی': 'clearly', 'کلیئر': 'clear',
      'سمپلی': 'simply', 'ایزیلی': 'easily', 'کوئیکلی': 'quickly', 'فائنلی': 'finally',
      'سڈنلی': 'suddenly', 'ڈائریکٹلی': 'directly', 'ڈائریکٹ': 'direct', 'انڈائریکٹ': 'indirect',
      'انڈائریکٹلی': 'indirectly', 'آلریڈی': 'already', 'الویز': 'always', 'نیور': 'never',
      'ایوری': 'every', 'ویری': 'very', 'جسٹ': 'just', 'اونلی': 'only',
      'ایون': 'even', 'اسٹل': 'still', 'اگین': 'again', 'نیکسٹ': 'next',
      'لاسٹ': 'last', 'فرسٹ': 'first', 'تھرڈ': 'third', 'فورتھ': 'fourth',
      'موو': 'move', 'موومنٹ': 'movement', 'ہٹ': 'hit', 'شاک': 'shock',
      'بلاک': 'block', 'بلوک': 'block', 'کریٹ': 'create', 'کریئٹ': 'create',
      'بریک': 'break', 'ہولڈ': 'hold', 'کیپ': 'keep', 'ٹیک': 'take',
      'نیڈ': 'need', 'وانٹ': 'want', 'تھنک': 'think', 'فیلنگ': 'feeling',
      'فیلنگز': 'feelings', 'انڈرسٹینڈ': 'understand', 'ایکسپلین': 'explain', 'ریڈ': 'read',
      'رائٹ': 'write', 'اسپیک': 'speak', 'سپیک': 'speak', 'کال': 'call',
      'سینڈ': 'send', 'ریسیو': 'receive', 'کنیکٹ': 'connect', 'کنکشن': 'connection',
      'کونیکٹ': 'connect', 'اپلائی': 'apply', 'چوز': 'choose', 'ریمو': 'remove',
      'ریموو': 'remove', 'ریسیٹ': 'reset', 'ریپلائی': 'reply', 'ریپیٹ': 'repeat',
      'کینسل': 'cancel', 'کنفرم': 'confirm', 'اپگریڈ': 'upgrade', 'لانچ': 'launch',
      'اسکپ': 'skip', 'سکپ': 'skip', 'جمپ': 'jump', 'پاز': 'pause',
      'ریزیوم': 'resume', 'فائٹ': 'fight', 'فائٹر': 'fighter', 'لوز': 'lose',
      'ہنٹ': 'hunt', 'چیس': 'chase', 'اسکین': 'scan', 'لاک': 'lock',
      'انلاک': 'unlock', 'پریس': 'press', 'ٹیپ': 'tap', 'سوائپ': 'swipe',
      'فٹ': 'fit', 'پرنٹ': 'print', 'ریئیکٹ': 'react', 'ریئیکشن': 'reaction',
      'پروٹیکٹ': 'protect', 'پروٹیکشن': 'protection', 'ریسپیکٹ': 'respect', 'ایکسپیکٹ': 'expect',
      'ایکسپیکٹیشن': 'expectation', 'ریجیکٹ': 'reject', 'ایکسیپٹ': 'accept', 'افیکٹ': 'affect',
      'ایمپیکٹ': 'impact', 'کانٹیکٹ': 'contact', 'کنٹیکٹ': 'contact', 'کانٹیکسٹ': 'context',
      'کونٹیکسٹ': 'context', 'آبجیکٹ': 'object', 'کریکٹ': 'correct', 'انکریکٹ': 'incorrect',
      'پرفیکٹلی': 'perfectly', 'ایگزیکٹ': 'exact', 'ایگزامپل': 'example', 'اینالائز': 'analyze',
      'اینالیسس': 'analysis', 'اسٹریٹیجی': 'strategy', 'پریکٹیکل': 'practical', 'تھیوری': 'theory',
      'لوجک': 'logic', 'لوجیکل': 'logical', 'میتھ': 'math', 'مائنڈ': 'mind',
      'مائنڈسیٹ': 'mindset', 'برین': 'brain', 'تھاٹ': 'thought', 'تھاٹس': 'thoughts',
      'ایموشن': 'emotion', 'ایموشنز': 'emotions', 'ایموشنل': 'emotional', 'مینٹل': 'mental',
      'مینٹلی': 'mentally', 'فزیکل': 'physical', 'فزیکلی': 'physically', 'سائیکالوجی': 'psychology',
      'سائیکالوجیکل': 'psychological', 'ٹراما': 'trauma', 'اینگزائٹی': 'anxiety', 'ڈپریشن': 'depression',
      'اسٹریس': 'stress', 'سٹریس': 'stress', 'پینک': 'panic', 'ریلیکس': 'relax',
      'ریلیکسڈ': 'relaxed', 'کانفیڈنس': 'confidence', 'کونفیڈنس': 'confidence', 'کانفیڈنٹ': 'confident',
      'انرجی': 'energy', 'پازیٹو': 'positive', 'پوزیٹو': 'positive', 'نیگیٹو': 'negative',
      'ٹاکسک': 'toxic', 'ہیلدی': 'healthy', 'انہیلدی': 'unhealthy', 'موتیویشن': 'motivation',
      'موٹیویشن': 'motivation', 'موٹیویٹ': 'motivate', 'انسپائر': 'inspire', 'انسپائریشن': 'inspiration',
      'ہیپینس': 'happiness', 'ہیپی': 'happy', 'سیڈ': 'sad', 'اینگری': 'angry',
      'شاکڈ': 'shocked', 'سرپرائزڈ': 'surprised', 'کنفیوز': 'confuse', 'کنفیوزڈ': 'confused',
      'کنفیوژن': 'confusion', 'فرسٹریٹ': 'frustrate', 'فرسٹریشن': 'frustration', 'ڈسپوائنٹ': 'disappoint',
      'پراؤڈ': 'proud', 'ایگو': 'ego', 'ایٹیٹیوڈ': 'attitude', 'بیہیویئر': 'behavior',
      'ہیبیٹ': 'habit', 'ہیبٹ': 'habit', 'ہیبٹس': 'habits', 'پرسیپشن': 'perception',
      'پرسپیکٹو': 'perspective', 'پرسنل': 'personal', 'پرسنلی': 'personally', 'پرسنالٹی': 'personality',
      'ریلیشن': 'relation', 'ریلیشنشپ': 'relationship', 'پارٹنر': 'partner', 'فرینڈ': 'friend',
      'فرینڈز': 'friends', 'فرینڈشپ': 'friendship', 'فیملی': 'family', 'پیرنٹس': 'parents',
      'کپل': 'couple', 'سوسائٹی': 'society', 'سوشل': 'social', 'کمیونٹی': 'community',
      'کلچر': 'culture', 'ویلیو': 'value', 'ویلیوز': 'values', 'ٹرسٹ': 'trust',
      'لویل': 'loyal', 'لوئلٹی': 'loyalty', 'اونیسٹ': 'honest', 'کیئر': 'care',
      'کیئرنگ': 'caring', 'اگنور': 'ignore', 'ایوائڈ': 'avoid', 'ہینڈل': 'handle',
      'مینج': 'manage', 'مینجمنٹ': 'management', 'پریپیئر': 'prepare', 'پریپریشن': 'preparation',
      'ڈیسائیڈ': 'decide', 'ڈسیژن': 'decision', 'ڈیسیژن': 'decision', 'چوائس': 'choice',
      'ریزن': 'reason', 'ریزنز': 'reasons', 'سچویشن': 'situation', 'سچوئیشن': 'situation',
      'کنڈیشن': 'condition', 'کنڈیشنز': 'conditions', 'پرابلمز': 'problems', 'سولیوشن': 'solution',
      'سلوشن': 'solution', 'رزلٹس': 'results', 'چانسز': 'chances', 'اوپرچونٹی': 'opportunity',
      'اپورچونٹی': 'opportunity', 'سکسس': 'success', 'سکسسفل': 'successful', 'فیلئر': 'failure',
      'گروتھ': 'growth', 'گرو': 'grow', 'امپروو': 'improve', 'امپروومنٹ': 'improvement',
      'پرفارم': 'perform', 'اچیو': 'achieve', 'اچیومنٹ': 'achievement', 'لیولز': 'levels',
      'لیول': 'level', 'ریئل': 'real', 'ریئلٹی': 'reality', 'فیک': 'fake',
      'ٹرو': 'true', 'فالس': 'false', 'راونگ': 'wrong', 'گڈ': 'good',
      'بیڈ': 'bad', 'بیسٹ': 'best', 'بیٹر': 'better', 'ورسٹ': 'worst',
      'گریٹ': 'great', 'آسم': 'awesome', 'امیزنگ': 'amazing', 'انکریڈیبل': 'incredible',
      'انٹرسٹنگ': 'interesting', 'امپورٹنٹ': 'important', 'امپارٹنٹ': 'important', 'موسٹ': 'most',
      'نیسری': 'necessary', 'پوسیبل': 'possible', 'امپوسیبل': 'impossible', 'ڈیفیکلٹ': 'difficult',
      'ٹف': 'tough', 'اسٹرانگ': 'strong', 'سٹرانگ': 'strong', 'ویک': 'weak',
      'پاورفل': 'powerful', 'ڈینجرس': 'dangerous', 'سیف': 'safe', 'سیفٹی': 'safety',
      'سیکیور': 'secure', 'سیکیورٹی': 'security', 'سیکورٹی': 'security', 'پرائیویسی': 'privacy',
      'ڈفرنٹ': 'different', 'ڈفرنس': 'difference', 'سیم': 'same', 'سمیلر': 'similar',
      'یونیک': 'unique', 'کامن': 'common', 'ریئر': 'rare', 'لیٹسٹ': 'latest',
      'نیو': 'new', 'اولڈ': 'old', 'باٹم': 'bottom', 'مڈل': 'middle',
      'سینٹر': 'center', 'سنٹر': 'center', 'لیفٹ': 'left', 'سائیڈ': 'side',
      'فرنٹ': 'front', 'بیک': 'back', 'انسائیڈ': 'inside', 'آؤٹسائیڈ': 'outside',
      'راؤنڈ': 'round', 'اسٹریٹ': 'straight', 'اسٹوریز': 'stories', 'لائف': 'life',
      'لائیف': 'life', 'ڈے': 'day', 'نائٹ': 'night', 'مارننگ': 'morning',
      'ایوننگ': 'evening', 'منٹس': 'minutes', 'سیکنڈز': 'seconds', 'آورز': 'hours',
      'فیوچر': 'future', 'پاسٹ': 'past', 'پریزنٹ': 'present', 'مومنٹ': 'moment',
      'آئز': 'eyes', 'باڈی': 'body', 'لینگویج': 'language', 'اسپیچ': 'speech',
      'ورڈ': 'word', 'ورڈز': 'words', 'سینٹینس': 'sentence', 'میننگ': 'meaning',
      'ٹون': 'tone', 'سائلنس': 'silence', 'سائلنٹ': 'silent', 'لاؤڈ': 'loud',
      'کوئیٹ': 'quiet', 'سین': 'scene', 'سینز': 'scenes', 'شاٹ': 'shot',
      'شاٹس': 'shots', 'اینگل': 'angle', 'اینگلز': 'angles', 'لائٹنگ': 'lighting',
      'فوٹیج': 'footage', 'پروڈکشن': 'production', 'اسپیکٹ': 'aspect', 'انٹرفیس': 'interface',
      'ڈیشبورڈ': 'dashboard', 'ویجٹ': 'widget', 'کمپوننٹ': 'component', 'فنکشن': 'function',
      'پروسیس': 'process', 'پلیٹفارم': 'platform', 'ویبسائٹ': 'website', 'براؤز': 'browse',
      'سرورز': 'servers', 'اسپیڈ': 'speed', 'ڈسپلے': 'display', 'اسکرینز': 'screens',
      'کیز': 'keys', 'کلکس': 'clicks', 'وائرس': 'virus', 'ہیک': 'hack',
      'ہیکر': 'hacker', 'پروٹوکول': 'protocol', 'کوڈنگ': 'coding', 'پروگرامنگ': 'programming',
      'ڈیولپر': 'developer', 'ڈویلپر': 'developer', 'انجینئرنگ': 'engineering', 'ڈیزائنر': 'designer',
      'کریئیٹر': 'creator', 'انفلوئنسر': 'influencer', 'فریلانسر': 'freelancer', 'ایجنسی': 'agency',
      'اسٹارٹاپ': 'startup', 'انویسٹ': 'invest', 'انویسٹمنٹ': 'investment', 'انکم': 'income',
      'پیسو': 'passive', 'ایکٹو': 'active', 'فنانس': 'finance', 'فنانشل': 'financial',
      'ٹرانزیکشن': 'transaction', 'ایکسپرٹ': 'expert', 'بگنر': 'beginner', 'ایڈوانسڈ': 'advanced',
      'کورسز': 'courses', 'کلاسز': 'classes', 'اسٹوڈنٹ': 'student', 'اسٹوڈنٹس': 'students',
      'ٹیچر': 'teacher', 'پروفیسر': 'professor', 'ایگزام': 'exam', 'ایگزامز': 'exams',
      'اسٹڈی': 'study', 'ریسرچ': 'research', 'پراجیکٹ': 'project', 'پراجیکٹس': 'projects',
      'اسائنمنٹ': 'assignment', 'پریزنٹیشن': 'presentation', 'اسپانسرشپ': 'sponsorship', 'برانڈز': 'brands',
      'ڈیزائنز': 'designs', 'لوگوز': 'logos', 'پوسٹرز': 'posters', 'بینرز': 'banners',
      'فلائرز': 'flyers', 'تھمبنیل': 'thumbnail', 'تھمبنیلز': 'thumbnails', 'سبٹائٹل': 'subtitle',
      'سبٹائٹلز': 'subtitles', 'کیپشننگ': 'captioning', 'ٹرانسکرپشن': 'transcription', 'آٹومیٹک': 'automatic',
      'آٹومیشن': 'automation', 'آرٹیفیشل': 'artificial', 'انٹیلیجنس': 'intelligence', 'الگورتھمز': 'algorithms',
      'نیورل': 'neural', 'ماڈلز': 'models', 'ٹولکٹ': 'toolkit', 'کمانڈز': 'commands',
      'شارٹکٹس': 'shortcuts', 'پریسیٹس': 'presets', 'ٹیمپلیٹس': 'templates', 'فلٹرز': 'filters',
      'ٹرانزیشنز': 'transitions', 'اینیمیشنز': 'animations', 'کیفریم': 'keyframe', 'کیفریمز': 'keyframes',
      'ٹائمنگ': 'timing', 'سنک': 'sync', 'فریکوئنسی': 'frequency', 'ایمپلیفائی': 'amplify',
      'ایکسپورٹنگ': 'exporting', 'امپورٹنگ': 'importing', 'ڈاؤنلوڈنگ': 'downloading', 'اپلوڈنگ': 'uploading',
      'انسٹالنگ': 'installing', 'اپڈیٹنگ': 'updating', 'لوڈنگ': 'loading', 'پروسیسنگ': 'processing',
      'کنورٹ': 'convert', 'کنورٹر': 'converter', 'کمپریشن': 'compression', 'ایڈیٹڈ': 'edited',
      'اسپلیٹ': 'split', 'ڈپلیکیٹ': 'duplicate', 'سرچنگ': 'searching', 'فلٹرنگ': 'filtering',
      'سورٹ': 'sort', 'گروپنگ': 'grouping', 'فولڈنگ': 'folding', 'بین': 'bin',
      'بینز': 'bins', 'ویلکم': 'welcome', 'تھینکس': 'thanks', 'ایشو': 'issue',
      'ایشوز': 'issues', 'ایڈوائس': 'advice', 'اوپینین': 'opinion', 'کوسچن': 'question',
      'کوسچنز': 'questions', 'آنسر': 'answer', 'آنسرز': 'answers', 'فیکٹ': 'fact',
      'فیکٹس': 'facts', 'ٹروتھ': 'truth', 'سیکرٹ': 'secret', 'سیکرٹس': 'secrets',
      'مسٹری': 'mystery', 'کلو': 'clue', 'ایویڈنس': 'evidence', 'پروف': 'proof',
      'کیس': 'case', 'کیسز': 'cases', 'انویسٹیگیشن': 'investigation', 'ڈیٹیکٹو': 'detective',
      'آفیسر': 'officer', 'کرائم': 'crime', 'مرڈر': 'murder', 'سسپیکٹ': 'suspect',
      'وکٹم': 'victim', 'وٹنس': 'witness', 'کورٹ': 'court', 'رول': 'rule',
      'رولز': 'rules', 'پالیسی': 'policy', 'پرمیشن': 'permission', 'اکسس': 'access',
      'ایکسس': 'access', 'لمٹ': 'limit', 'لمٹس': 'limits', 'کوٹہ': 'quota',
      'کاسٹ': 'cost', 'چارج': 'charge', 'چارجز': 'charges', 'بلنگ': 'billing',
      'انوائسز': 'invoices', 'پیمنٹس': 'payments', 'کینسلیشن': 'cancellation', 'ڈیٹیل': 'detail',
      'ڈیٹیلز': 'details', 'انفارمیشن': 'information', 'انفو': 'info', 'نوٹیفیکیشن': 'notification',
      'الرٹ': 'alert', 'میسجز': 'messages', 'کالز': 'calls', 'چیٹس': 'chats',
      'گروپس': 'groups', 'پوسٹس': 'posts', 'لائکس': 'likes', 'شیئرز': 'shares',
      'لنکس': 'links', 'بائیو': 'bio', 'ہیشٹیگ': 'hashtag', 'ہیشٹیگز': 'hashtags',
      'ٹرینڈز': 'trends', 'نیچ': 'niche', 'اسکرپٹس': 'scripts', 'ہکس': 'hooks',
      'انٹروز': 'intros', 'آؤٹروز': 'outros', 'ریٹینشن': 'retention', 'چیلنجز': 'challenges',
      'سولیوشنز': 'solutions', 'ایکسپیرینسز': 'experiences', 'فوکسڈ': 'focused', 'ڈسٹرکٹ': 'distract',
      'ڈسٹریکٹ': 'distract', 'ڈسٹریکشن': 'distraction', 'پروڈکٹیو': 'productive', 'پروڈکٹیوٹی': 'productivity',
      'ایفیشینٹ': 'efficient', 'پروفیشنلی': 'professionally', 'کوالیفائیڈ': 'qualified', 'سکلڈ': 'skilled',
      'ٹیلنٹڈ': 'talented', 'کریئیٹو': 'creative', 'کریئیٹیوٹی': 'creativity', 'اسمارٹلی': 'smartly',
      'فاسٹر': 'faster', 'ایزیئر': 'easier', 'ہائیر': 'higher', 'لوئر': 'lower',
      'بگر': 'bigger', 'سمالر': 'smaller', 'لانگر': 'longer', 'شارٹر': 'shorter',
      'سٹرانگر': 'stronger', 'انکلوڈ': 'include', 'انکلوڈنگ': 'including', 'ایکسکلوڈ': 'exclude',
      'کمپلیٹ': 'complete', 'کمپلیٹلی': 'completely', 'ٹوٹل': 'total', 'ٹوٹلی': 'totally',
      'ایبسولیوٹلی': 'absolutely', 'ایگزامپلز': 'examples', 'سٹیپ': 'step', 'سٹیپس': 'steps',
      'سٹیج': 'stage', 'فیز': 'phase', 'راؤنڈز': 'rounds', 'میچز': 'matches',
      'پلیئرز': 'players', 'ٹیمز': 'teams', 'ونر': 'winner', 'لوزر': 'loser',
      'چیمپئن': 'champion', 'اسکورز': 'scores', 'رینک': 'rank', 'رینکنگ': 'ranking',
      'پرائز': 'prize', 'بونسز': 'bonuses', 'گفٹس': 'gifts', 'آئٹم': 'item',
      'آئٹمز': 'items', 'اسٹاک': 'stock', 'سٹاک': 'stock', 'سائز': 'size',
      'سائزز': 'sizes', 'فٹنگ': 'fitting', 'مٹیریل': 'material', 'لیدر': 'leather',
      'کاٹن': 'cotton', 'ڈینم': 'denim', 'اسٹچنگ': 'stitching', 'زپر': 'zipper',
      'پاکٹ': 'pocket', 'کالر': 'collar', 'سلیوز': 'sleeves', 'فنش': 'finish',
      'فنشنگ': 'finishing', 'پیکنگ': 'packing', 'ڈیلیور': 'deliver', 'شپ': 'ship',
    };

    const digraphMap = <String, String>{
      'بھ': 'bh', 'پھ': 'ph', 'تھ': 'th', 'ٹھ': 'th', 'جھ': 'jh',
      'چھ': 'chh', 'دھ': 'dh', 'ڈھ': 'dh', 'ڑھ': 'rh', 'کھ': 'kh',
      'گھ': 'gh', 'لھ': 'lh', 'مھ': 'mh', 'نھ': 'nh',
      // Saraiki / Sindhi / Punjabi aspirated extended digraphs
      'ݙھ': 'dh', 'ٻھ': 'bh', 'ڄھ': 'jh', 'ڳھ': 'gh', 'ݨھ': 'nh', 'ڻھ': 'nh',
    };

    const charMap = <String, String>{
      'آ': 'aa', 'ا': 'a', 'أ': 'a', 'إ': 'i', 'ٱ': 'a', 'ٲ': 'a', 'ٳ': 'a', 'ٵ': 'a',
      'ب': 'b', 'پ': 'p', 'ت': 't', 'ٹ': 't', 'ث': 's', 'ج': 'j', 'چ': 'ch',
      'ح': 'h', 'خ': 'kh', 'د': 'd', 'ڈ': 'd', 'ذ': 'z', 'ر': 'r', 'ڑ': 'r',
      'ز': 'z', 'ژ': 'zh', 'س': 's', 'ش': 'sh', 'ص': 's', 'ض': 'z', 'ط': 't',
      'ظ': 'z', 'ع': 'a', 'غ': 'gh', 'ف': 'f', 'ق': 'q', 'ک': 'k', 'ك': 'k',
      'گ': 'g', 'ل': 'l', 'م': 'm', 'ن': 'n', 'ں': 'n', 'و': 'o', 'ؤ': 'o',
      'ہ': 'h', 'ھ': 'h', 'ه': 'h', 'ۃ': 'a', 'ۂ': 'a', 'ە': 'a', 'ۀ': 'a',
      'ء': '', 'ئ': 'i', 'ی': 'i', 'ي': 'i', 'ے': 'e', 'ۓ': 'e',
      '؟': '?', '۔': '.', '،': ',', '؛': ';',
      // Saraiki, Sindhi, Pashto, Shahmukhi Punjabi, Balochi & Arabic Supplement (U+0750-U+077F / U+08A0-U+08FF)
      'ݙ': 'd', 'ݨ': 'n', 'ݩ': 'n', 'ٻ': 'b', 'ڄ': 'j', 'ڳ': 'g', 'ࣇ': 'l',
      'ټ': 't', 'ٽ': 't', 'ٺ': 'th', 'ٿ': 'th', 'ڀ': 'bh', 'ڦ': 'ph',
      'ډ': 'd', 'ڊ': 'd', 'ڌ': 'dh', 'ڍ': 'dh', 'ڏ': 'd', 'ۮ': 'd', 'ݚ': 'd',
      'ړ': 'r', 'ڔ': 'r', 'ڕ': 'r', 'ږ': 'zh', 'ڗ': 'zh', 'ڙ': 'r', 'ۯ': 'r', 'ݫ': 'r', 'ݬ': 'r',
      'ڼ': 'n', 'ڻ': 'n', 'ڹ': 'n', 'ڽ': 'n', 'ڃ': 'ny', 'ڱ': 'ng', 'ڭ': 'ng',
      'ښ': 'sh', 'ݜ': 'sh', 'ځ': 'dz', 'څ': 'ts', 'ڇ': 'chh', 'ڿ': 'ch',
      'ڪ': 'k', 'ګ': 'k', 'ڬ': 'k', 'ڰ': 'g', 'ڲ': 'g', 'ڴ': 'g',
      'ڵ': 'l', 'ڶ': 'l', 'ڷ': 'l', 'ڸ': 'l',
      'ې': 'e', 'ۍ': 'ai', 'ێ': 'e', 'ۑ': 'i',
      'ۆ': 'o', 'ۇ': 'u', 'ۈ': 'u', 'ۉ': 'u', 'ۊ': 'o', 'ۋ': 'v', 'ۄ': 'o', 'ۅ': 'o',
      '۽': 'ain', '۾': 'mein', 'ݐ': 'b', 'ݑ': 'b', 'ݒ': 'p', 'ݓ': 'p', 'ݔ': 'p', 'ݕ': 'p', 'ݖ': 'p',
      // Urdu / Persian / Arabic digits -> ASCII 0-9
      '۰': '0', '۱': '1', '۲': '2', '۳': '3', '۴': '4', '۵': '5', '۶': '6', '۷': '7', '۸': '8', '۹': '9',
      '٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4', '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9',
    };

    const urduVowels = {
      'آ', 'ا', 'أ', 'إ', 'ٱ', 'و', 'ؤ', 'ۆ', 'ۇ', 'ۈ', 'ۄ', 'ی', 'ي', 'ے', 'ۓ', 'ې', 'ۍ', 'ێ', 'ئ', 'ع',
    };

    String normalizeUrdu(String w) {
      return w
          .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640\u200B-\u200F\u202A-\u202E\u2066-\u2069]'), '')
          .replaceAll('ك', 'ک')
          .replaceAll('ي', 'ی')
          .replaceAll('ى', 'ی')
          .replaceAll('ة', 'ہ')
          .replaceAll('ه', 'ہ')
          .replaceAll('۔', '.')
          .replaceAll('،', ',')
          .replaceAll('؟', '?')
          .replaceAll('؛', ';');
    }

    String phoneticTransliterate(String core) {
      final buf = StringBuffer();
      int consRun = 0;

      for (int i = 0; i < core.length; i++) {
        final ch = core[i];
        // Preserve already-Latin/ASCII characters verbatim inside mixed tokens (e.g. "meeݙe" -> "meede")
        if (ch.codeUnitAt(0) < 128) {
          buf.write(ch);
          consRun = 0;
          continue;
        }
        final isFirst = i == 0;
        final isLast = i == core.length - 1;
        final next = !isLast ? core[i + 1] : '';
        final prev = !isFirst ? core[i - 1] : '';

        // Language-specific Pashto & Sindhi phonetic refinements
        if (languageCode == 'ps-roman') {
          if (ch == 'ښ') {
            if (consRun >= 1 && !isLast && !urduVowels.contains(next)) {
              buf.write('a');
              consRun = 0;
            }
            buf.write('kh');
            consRun++;
            continue;
          }
          if (ch == 'ئ' && isLast) {
            buf.write('ay');
            consRun = 0;
            continue;
          }
        }

        if (!isLast) {
          final pair = core.substring(i, i + 2);
          // Sindhi writes aspirated jh/gh/lh/mh/nh with heh (ج+ہ, گ+ہ, ل+ہ, م+ہ, ن+ہ)
          String? matchedDigraph = digraphMap[pair];
          if (matchedDigraph == null && languageCode == 'sd-roman') {
            const sindhiHehDigraphs = <String, String>{
              'جہ': 'jh', 'گہ': 'gh', 'لہ': 'lh', 'مہ': 'mh', 'نہ': 'nh',
              'رہ': 'rh', 'ڑہ': 'rh', 'ڙہ': 'rh', 'وہ': 'wh',
            };
            matchedDigraph = sindhiHehDigraphs[pair];
          }
          if (matchedDigraph != null) {
            if (consRun >= 1) {
              buf.write('a');
              consRun = 0;
            }
            buf.write(matchedDigraph);
            consRun++;
            i++;
            continue;
          }
        }

        // In Sindhi script, ک (U+06A9) is aspirated 'kh' while ڪ (U+06AA) is 'k'
        if (languageCode == 'sd-roman' && ch == 'ک') {
          if (consRun >= 1 && !isLast && !urduVowels.contains(next)) {
            buf.write('a');
            consRun = 0;
          }
          buf.write('kh');
          consRun++;
          continue;
        }

        if (ch == 'ی') {
          if (isFirst || prev == 'ا' || prev == 'آ' || prev == 'و') {
            buf.write('y');
            consRun = 0;
          } else if (next == 'ا' || next == 'و' || next == 'ے') {
            buf.write('y');
            consRun = 0;
          } else {
            buf.write(isLast ? 'i' : 'ee');
            consRun = 0;
          }
          continue;
        }

        if (ch == 'و') {
          if (isFirst || prev == 'ا' || prev == 'آ') {
            buf.write('w');
            consRun = 0;
          } else if (next == 'ا' || next == 'ی' || next == 'ے') {
            buf.write('w');
            consRun = 0;
          } else {
            buf.write(isLast ? 'o' : 'oo');
            consRun = 0;
          }
          continue;
        }

        if (ch == 'ہ') {
          if (isLast && core.length > 2 && !urduVowels.contains(prev)) {
            buf.write('a');
            consRun = 0;
          } else {
            if (consRun >= 2) {
              buf.write('a');
              consRun = 0;
            }
            buf.write('h');
            consRun++;
          }
          continue;
        }

        if (ch == 'ع') {
          if (isFirst) {
            buf.write('a');
          } else if (prev == 'و') {
            // e.g. شروع -> shuru
          } else if (isLast) {
            buf.write('a');
          } else if (!urduVowels.contains(next)) {
            buf.write('a');
          }
          consRun = 0;
          continue;
        }

        if (ch == 'ں') {
          buf.write('n');
          consRun = 0;
          continue;
        }

        if (urduVowels.contains(ch)) {
          buf.write(charMap[ch] ?? ch);
          consRun = 0;
          continue;
        }

        if (consRun >= 1 && !isLast && !urduVowels.contains(next)) {
          final remain = core.length - i;
          if (remain >= 2) {
            buf.write('a');
            consRun = 0;
          }
        }
        buf.write(charMap[ch] ?? ch);
        consRun++;
      }

      return buf
          .toString()
          .replaceAll('ooo', 'oo')
          .replaceAll('eee', 'ee')
          .replaceAll('aaa', 'aa');
    }

    final scriptRx = RegExp(
        r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]');
    final punctRx = RegExp(
        r'^([^\w\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]*)(.*?)([^\w\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]*)$');

    return input.split('\n').map((rawLine) {
      String line = normalizeUrdu(rawLine);

      // 1. Multi-word phrase pre-pass (longest phrases matched first!)
      if (scriptRx.hasMatch(line)) {
        for (final entry in phraseMap.entries) {
          if (line.contains(entry.key)) {
            line = line.replaceAll(entry.key, entry.value);
          }
        }
      }

      // 2. Single-word dictionary + suffix stemmer + phonetic fallback
      return line.split(RegExp(r'\s+')).map((rawWord) {
        if (rawWord.isEmpty) return '';
        if (!scriptRx.hasMatch(rawWord)) {
          return rawWord;
        }

        final m = punctRx.firstMatch(rawWord);
        final prefix = m?.group(1) ?? '';
        final core = m?.group(2) ?? rawWord;
        final suffix = (m?.group(3) ?? '')
            .replaceAll('۔', '.')
            .replaceAll('،', ',')
            .replaceAll('؟', '?')
            .replaceAll('؛', ';');

        if (wordMap.containsKey(core)) {
          return '$prefix${wordMap[core]}$suffix';
        }

        if (extraEnglishMap != null && extraEnglishMap.containsKey(core)) {
          return '$prefix${extraEnglishMap[core]}$suffix';
        }

        const suffixes = [
          ('وں', 'on'),
          ('یں', 'ein'),
          ('یاں', 'iyan'),
          ('دار', 'dar'),
          ('کار', 'kar'),
          ('گی', 'gi'),
          ('پن', 'pan'),
        ];
        for (final (sufUrdu, sufRom) in suffixes) {
          if (core.length > sufUrdu.length + 1 && core.endsWith(sufUrdu)) {
            final stem = core.substring(0, core.length - sufUrdu.length);
            if (wordMap.containsKey(stem)) {
              return '$prefix${wordMap[stem]}$sufRom$suffix';
            }
          }
        }

        if (outUnknownWords != null && core.length >= 3) {
          outUnknownWords.add(core);
        }

        return '$prefix${phoneticTransliterate(core)}$suffix';
      }).join(' ');
    }).join('\n');
  }
}
