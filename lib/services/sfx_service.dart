import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'ffmpeg_service.dart';

class FreesoundResult {
  final int id;
  final String name;
  final String username;
  final double durationSec;
  final String license;
  final String previewHqMp3;
  final String previewLqMp3;

  const FreesoundResult({
    required this.id,
    required this.name,
    required this.username,
    required this.durationSec,
    required this.license,
    required this.previewHqMp3,
    required this.previewLqMp3,
  });

  bool get isCc0 =>
      license.toLowerCase().contains('zero') ||
      license.toLowerCase().contains('cc0');

  String get bestPreviewUrl =>
      previewHqMp3.isNotEmpty ? previewHqMp3 : previewLqMp3;

  String get formattedDuration {
    final s = durationSec.clamp(0.0, 3599.0);
    if (s < 10) return '${s.toStringAsFixed(1)}s';
    final mins = s ~/ 60;
    final secs = (s % 60).round();
    return mins > 0 ? '${mins}m ${secs}s' : '${secs}s';
  }
}

class OfflineSfxEngineStatus {
  final bool hasPython;
  final String pythonVersion;
  final bool hasVenv;
  final bool isReady;
  final String activeModelId;

  const OfflineSfxEngineStatus({
    required this.hasPython,
    required this.pythonVersion,
    required this.hasVenv,
    required this.isReady,
    required this.activeModelId,
  });
}

class QuickSynthPreset {
  final String id;
  final String label;
  final String category;
  final double defaultDurationSec;

  const QuickSynthPreset({
    required this.id,
    required this.label,
    required this.category,
    required this.defaultDurationSec,
  });
}

/// Unified AI Sound Effects Studio Service:
/// 1) ElevenLabs Sound Effects API (Free Tier: 10,000 credits/month)
/// 2) Freesound Online Search API (100% Free, 600,000+ real recorded SFX, CC0 filter)
/// 3) Built-in Zero-Download Instant Procedural SFX Synth (12 core editor SFX, 0 MB)
/// 4) On-Demand Local Offline AI Model (AudioLDM2 / Stable Audio Open via Python)
class SfxService {
  static String elevenLabsApiKey = '';
  static String freesoundApiKey = '';
  static String huggingFaceToken = '';
  static String offlineModelId = 'cvssp/audioldm2';
  static bool _settingsLoaded = false;

  static bool _cancelRequested = false;
  static Process? _activeProcess;
  static HttpClient? _activeHttpClient;

  static bool get isCancelRequested => _cancelRequested;

  static const List<QuickSynthPreset> quickSynthPresets = [
    QuickSynthPreset(
      id: 'typing',
      label: 'Keyboard Typing',
      category: 'Office',
      defaultDurationSec: 3.0,
    ),
    QuickSynthPreset(
      id: 'whoosh',
      label: 'Whoosh Swipe',
      category: 'Transition',
      defaultDurationSec: 0.7,
    ),
    QuickSynthPreset(
      id: 'pop',
      label: 'Bubble Pop',
      category: 'UI',
      defaultDurationSec: 0.25,
    ),
    QuickSynthPreset(
      id: 'ding',
      label: 'Notification Ding',
      category: 'UI',
      defaultDurationSec: 1.0,
    ),
    QuickSynthPreset(
      id: 'click',
      label: 'Mouse Click',
      category: 'UI',
      defaultDurationSec: 0.15,
    ),
    QuickSynthPreset(
      id: 'shutter',
      label: 'Camera Shutter',
      category: 'Photo',
      defaultDurationSec: 0.35,
    ),
    QuickSynthPreset(
      id: 'boom',
      label: 'Cinematic Boom',
      category: 'Impact',
      defaultDurationSec: 1.6,
    ),
    QuickSynthPreset(
      id: 'door_knock',
      label: 'Door Knock (3x)',
      category: 'Foley',
      defaultDurationSec: 1.2,
    ),
    QuickSynthPreset(
      id: 'glitch',
      label: 'Digital Glitch',
      category: 'Tech',
      defaultDurationSec: 0.5,
    ),
    QuickSynthPreset(
      id: 'coin',
      label: 'Cash / Coin',
      category: 'UI',
      defaultDurationSec: 0.65,
    ),
    QuickSynthPreset(
      id: 'riser',
      label: 'Tension Riser',
      category: 'Cinema',
      defaultDurationSec: 2.5,
    ),
    QuickSynthPreset(
      id: 'beep',
      label: 'Censor Beep',
      category: 'Broadcast',
      defaultDurationSec: 0.6,
    ),
  ];

  static const Map<String, String> offlineModelOptions = {
    'cvssp/audioldm2': 'AudioLDM 2 (Open • No Token Needed • Recommended)',
    'stabilityai/stable-audio-open-1.0':
        'Stable Audio Open 1.0 (Diffusers Native • Needs Free HF Token)',
    'stabilityai/stable-audio-open-small':
        'Stable Audio Open Small (Auto-Fallback to AudioLDM 2)',
  };

  static void cancelActiveTask() {
    _cancelRequested = true;
    try {
      _activeProcess?.kill(ProcessSignal.sigkill);
    } catch (_) {}
    _activeProcess = null;
    try {
      _activeHttpClient?.close(force: true);
    } catch (_) {}
    _activeHttpClient = null;
  }

  static String get _appDataRoot {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    return p.join(appData, 'FFmpegStudioPro');
  }

  static String get _settingsFilePath => p.join(_appDataRoot, 'sfx_settings.json');
  static String get sfxOutputDir {
    final dir = FFmpegService.customOutputDir ?? p.join(_appDataRoot, 'sfx');
    Directory(dir).createSync(recursive: true);
    return dir;
  }

  static String get _offlineAiRoot => p.join(_appDataRoot, 'sfx_ai');
  static String get _portablePythonDir => p.join(_offlineAiRoot, 'python311');
  static String get _venvDir => p.join(_offlineAiRoot, 'venv');
  static String get _runnerScriptPath => p.join(_offlineAiRoot, 'generate_sfx.py');
  static String get _readyMarkerPath => p.join(_offlineAiRoot, '.sfx_ai_ready_v1');

  static String get _venvPythonExe => Platform.isWindows
      ? p.join(_venvDir, 'Scripts', 'python.exe')
      : p.join(_venvDir, 'bin', 'python');

  static String? _findPortablePythonExe() {
    final dir = Directory(_portablePythonDir);
    if (!dir.existsSync()) return null;
    final candidates = [
      p.join(dir.path, 'python.exe'),
      p.join(dir.path, 'python', 'python.exe'),
      p.join(dir.path, 'bin', 'python3'),
      p.join(dir.path, 'python', 'bin', 'python3'),
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    try {
      for (final ent in dir.listSync()) {
        if (ent is Directory) {
          final f = File(p.join(ent.path, 'python.exe'));
          if (f.existsSync()) return f.path;
        }
      }
    } catch (_) {}
    return null;
  }

  static String get _activeOfflinePythonExe {
    if (File(_venvPythonExe).existsSync()) return _venvPythonExe;
    final portable = _findPortablePythonExe();
    if (portable != null) return portable;
    return _venvPythonExe;
  }

  static void loadSettings() {
    if (_settingsLoaded) return;
    _settingsLoaded = true;
    try {
      final f = File(_settingsFilePath);
      if (!f.existsSync()) return;
      final decoded = jsonDecode(f.readAsStringSync(encoding: utf8));
      if (decoded is Map) {
        elevenLabsApiKey = (decoded['elevenLabsApiKey'] ?? '').toString().trim();
        freesoundApiKey = (decoded['freesoundApiKey'] ?? '').toString().trim();
        huggingFaceToken = (decoded['huggingFaceToken'] ?? '').toString().trim();
        final m = (decoded['offlineModelId'] ?? '').toString().trim();
        if (offlineModelOptions.containsKey(m)) {
          offlineModelId = m;
        }
      }
    } catch (_) {}
  }

  static void saveSettings() {
    try {
      Directory(_appDataRoot).createSync(recursive: true);
      File(_settingsFilePath).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'elevenLabsApiKey': elevenLabsApiKey.trim(),
          'freesoundApiKey': freesoundApiKey.trim(),
          'huggingFaceToken': huggingFaceToken.trim(),
          'offlineModelId': offlineModelId,
        }),
        encoding: utf8,
      );
    } catch (_) {}
  }

  static String _safeSlug(String prompt) {
    final cleaned = prompt
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    if (cleaned.isEmpty) return 'sfx';
    return cleaned.length > 28 ? cleaned.substring(0, 28) : cleaned;
  }

  // ============================================================================
  // 1. ELEVENLABS AI SOUND EFFECTS API (Free Tier: 10,000 Credits / Month)
  // ============================================================================

  /// Fetches remaining monthly credits from ElevenLabs free/paid subscription endpoint
  static Future<({int used, int limit, int remaining, String tier})?>
      fetchElevenLabsCredits() async {
    loadSettings();
    final key = elevenLabsApiKey.trim();
    if (key.isEmpty) return null;

    final client = HttpClient();
    try {
      final req = await client
          .getUrl(Uri.parse('https://api.elevenlabs.io/v1/user/subscription'))
          .timeout(const Duration(seconds: 12));
      req.headers.set('xi-api-key', key);
      final resp = await req.close().timeout(const Duration(seconds: 12));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode != 200) return null;
      final data = jsonDecode(body);
      if (data is Map) {
        final used = (data['character_count'] is num)
            ? (data['character_count'] as num).toInt()
            : 0;
        final limit = (data['character_limit'] is num)
            ? (data['character_limit'] as num).toInt()
            : 10000;
        final tier = (data['tier'] ?? 'free').toString();
        return (
          used: used,
          limit: limit,
          remaining: (limit - used).clamp(0, limit),
          tier: tier,
        );
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }
    return null;
  }

  /// Generates a realistic AI Sound Effect MP3 via ElevenLabs `/v1/sound-generation`
  static Future<String> generateElevenLabsSfx({
    required String prompt,
    double? durationSeconds, // null = Auto duration
    double promptInfluence = 0.35,
    void Function(String msg, double prog)? onProgress,
  }) async {
    loadSettings();
    _cancelRequested = false;
    final key = elevenLabsApiKey.trim();
    if (key.isEmpty) {
      throw Exception(
        'Paste your free ElevenLabs API Key first (get it at elevenlabs.io → Profile → API Keys).',
      );
    }
    final cleanPrompt = prompt.trim();
    if (cleanPrompt.isEmpty) {
      throw Exception('Enter a sound effect prompt first (e.g. "keyboard typing").');
    }

    onProgress?.call('Generating AI SFX with ElevenLabs...', 0.25);

    final client = HttpClient();
    _activeHttpClient = client;
    try {
      final uri = Uri.parse('https://api.elevenlabs.io/v1/sound-generation');
      final req = await client.postUrl(uri).timeout(const Duration(seconds: 25));
      req.headers.set('xi-api-key', key);
      req.headers.contentType = ContentType.json;
      req.headers.set('Accept', 'audio/mpeg');

      final payload = <String, dynamic>{
        'text': cleanPrompt,
        'prompt_influence': promptInfluence.clamp(0.0, 1.0),
      };
      if (durationSeconds != null && durationSeconds >= 0.5) {
        payload['duration_seconds'] =
            double.parse(durationSeconds.clamp(0.5, 22.0).toStringAsFixed(1));
      }

      req.add(utf8.encode(jsonEncode(payload)));
      final resp = await req.close().timeout(const Duration(seconds: 45));
      if (_cancelRequested) throw Exception('Cancelled');

      final chunks = <int>[];
      await for (final chunk in resp) {
        if (_cancelRequested) throw Exception('Cancelled');
        chunks.addAll(chunk);
      }

      if (resp.statusCode != 200) {
        String errMsg = 'HTTP ${resp.statusCode}';
        try {
          final parsed = jsonDecode(utf8.decode(chunks, allowMalformed: true));
          final detail = parsed['detail'];
          if (detail is Map && detail['message'] != null) {
            errMsg = detail['message'].toString();
          } else if (detail != null) {
            errMsg = detail.toString();
          }
        } catch (_) {}
        throw Exception('ElevenLabs API Error: $errMsg');
      }

      if (chunks.length < 512) {
        throw Exception('ElevenLabs returned an empty audio file.');
      }

      onProgress?.call('Saving AI Sound Effect...', 0.88);
      final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
      final outPath =
          p.join(sfxOutputDir, 'sfx_el_${_safeSlug(cleanPrompt)}_$stamp.mp3');
      await File(outPath).writeAsBytes(chunks, flush: true);
      onProgress?.call('AI Sound Effect Ready!', 1.0);
      return outPath;
    } finally {
      client.close(force: true);
      if (_activeHttpClient == client) _activeHttpClient = null;
    }
  }

  // ============================================================================
  // 2. FREESOUND ONLINE SEARCH API (100% Free, 600,000+ Real Recorded SFX)
  // ============================================================================

  static Future<List<FreesoundResult>> searchFreesound({
    required String query,
    bool cc0Only = true,
    int pageSize = 18,
  }) async {
    loadSettings();
    _cancelRequested = false;
    final key = freesoundApiKey.trim();
    if (key.isEmpty) {
      throw Exception(
        'Paste your free Freesound API Key first (free at freesound.org/apiv2/apply).',
      );
    }
    final cleanQ = query.trim();
    if (cleanQ.isEmpty) return const [];

    final queryParams = <String, String>{
      'query': cleanQ,
      'fields': 'id,name,username,duration,license,previews',
      'page_size': '${pageSize.clamp(5, 30)}',
      'sort': 'score',
      'token': key,
    };
    if (cc0Only) {
      queryParams['filter'] = 'license:"Creative Commons 0"';
    }

    final uri = Uri.https('freesound.org', '/apiv2/search/text/', queryParams);
    final client = HttpClient();
    _activeHttpClient = client;
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 15));
      final resp = await req.close().timeout(const Duration(seconds: 20));
      final body = await resp.transform(utf8.decoder).join();
      if (_cancelRequested) throw Exception('Cancelled');

      if (resp.statusCode != 200) {
        String err = 'HTTP ${resp.statusCode}';
        try {
          final parsed = jsonDecode(body);
          if (parsed is Map && parsed['detail'] != null) {
            err = parsed['detail'].toString();
          }
        } catch (_) {}
        throw Exception('Freesound Search Error: $err');
      }

      final decoded = jsonDecode(body);
      final rawResults = decoded['results'];
      if (rawResults is! List) return const [];

      final list = <FreesoundResult>[];
      for (final item in rawResults) {
        if (item is! Map) continue;
        final previews = item['previews'] is Map
            ? Map<String, dynamic>.from(item['previews'] as Map)
            : <String, dynamic>{};
        final hq = (previews['preview-hq-mp3'] ?? '').toString();
        final lq = (previews['preview-lq-mp3'] ?? '').toString();
        if (hq.isEmpty && lq.isEmpty) continue;

        list.add(FreesoundResult(
          id: (item['id'] is num) ? (item['id'] as num).toInt() : 0,
          name: (item['name'] ?? 'Sound Effect').toString().trim(),
          username: (item['username'] ?? '').toString().trim(),
          durationSec: (item['duration'] is num)
              ? (item['duration'] as num).toDouble()
              : 1.0,
          license: (item['license'] ?? '').toString(),
          previewHqMp3: hq,
          previewLqMp3: lq,
        ));
      }
      return list;
    } finally {
      client.close(force: true);
      if (_activeHttpClient == client) _activeHttpClient = null;
    }
  }

  static Future<String> downloadFreesoundPreview(
    FreesoundResult item, {
    void Function(String msg, double prog)? onProgress,
  }) async {
    _cancelRequested = false;
    final url = item.bestPreviewUrl;
    if (url.isEmpty) {
      throw Exception('Preview audio URL missing for "${item.name}".');
    }

    onProgress?.call('Downloading "${item.name}"...', 0.20);
    final client = HttpClient();
    _activeHttpClient = client;
    try {
      final req = await client
          .getUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 20));
      final resp = await req.close().timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) {
        throw Exception('Download failed (HTTP ${resp.statusCode})');
      }
      final total = resp.contentLength;
      final bytes = <int>[];
      await for (final chunk in resp) {
        if (_cancelRequested) throw Exception('Cancelled');
        bytes.addAll(chunk);
        if (total > 0) {
          onProgress?.call(
            'Downloading SFX (${((bytes.length / total) * 100).round()}%)...',
            0.20 + (bytes.length / total) * 0.75,
          );
        }
      }
      if (bytes.length < 512) {
        throw Exception('Downloaded SFX file was empty.');
      }

      final outPath = p.join(
        sfxOutputDir,
        'sfx_fs_${item.id}_${_safeSlug(item.name)}.mp3',
      );
      await File(outPath).writeAsBytes(bytes, flush: true);
      onProgress?.call('SFX Ready: ${item.name}', 1.0);
      return outPath;
    } finally {
      client.close(force: true);
      if (_activeHttpClient == client) _activeHttpClient = null;
    }
  }

  // ============================================================================
  // 3A. INSTANT ZERO-DOWNLOAD OFFLINE PROCEDURAL SFX SYNTHESIZER (44.1kHz WAV)
  // ============================================================================

  static Future<String> generateInstantSynthSfx({
    required String presetId,
    double? durationSec,
  }) async {
    const int sr = 44100;
    final preset = quickSynthPresets.firstWhere(
      (e) => e.id == presetId,
      orElse: () => quickSynthPresets.first,
    );
    final dur = (durationSec ?? preset.defaultDurationSec).clamp(0.12, 8.0);
    final totalSamples = (sr * dur).round();
    final left = Float64List(totalSamples);
    final right = Float64List(totalSamples);
    final rng = math.Random(DateTime.now().microsecondsSinceEpoch);

    double lpState = 0.0;
    double bpPrev = 0.0;

    switch (preset.id) {
      case 'typing':
        // Realistic rhythmic mechanical keyboard keystrokes with stereo micro-panning
        double cursorSec = 0.04;
        while (cursorSec < dur - 0.06) {
          final startIdx = (cursorSec * sr).round();
          final isSpacebar = rng.nextDouble() < 0.16;
          final clickLen = ((isSpacebar ? 0.036 : 0.022) * sr).round();
          final freq = isSpacebar
              ? (190.0 + rng.nextDouble() * 55.0)
              : (520.0 + rng.nextDouble() * 480.0);
          final pan = 0.35 + rng.nextDouble() * 0.30;
          final amp = 0.55 + rng.nextDouble() * 0.38;
          for (int k = 0; k < clickLen && (startIdx + k) < totalSamples; k++) {
            final t = k / sr;
            final env = math.exp(-t * (isSpacebar ? 110.0 : 185.0));
            final noise = (rng.nextDouble() * 2.0 - 1.0) * 0.55;
            final body = math.sin(2.0 * math.pi * freq * t) * 0.45;
            final snap = k < 180
                ? (rng.nextDouble() * 2.0 - 1.0) * (1.0 - k / 180.0) * 0.75
                : 0.0;
            final s = (noise + body + snap) * env * amp;
            left[startIdx + k] += s * (1.0 - pan * 0.45);
            right[startIdx + k] += s * (0.55 + pan * 0.45);
          }
          // Natural human typing cadence (bursty + tiny pauses)
          final step = isSpacebar
              ? (0.11 + rng.nextDouble() * 0.09)
              : (0.065 + rng.nextDouble() * 0.085);
          cursorSec += step;
        }
        break;

      case 'whoosh':
        for (int i = 0; i < totalSamples; i++) {
          final u = i / totalSamples;
          final env = math.sin(math.pi * u) * math.pow(math.sin(math.pi * u), 0.7);
          final cutoff = 0.015 + 0.24 * math.sin(math.pi * u);
          final white = rng.nextDouble() * 2.0 - 1.0;
          lpState += cutoff * (white - lpState);
          final air = (lpState - bpPrev * 0.45);
          bpPrev = lpState;
          final tone = math.sin(2.0 * math.pi * (85.0 + 240.0 * math.sin(math.pi * u)) * (i / sr)) * 0.16;
          final sample = (air * 1.45 + tone) * env * 0.85;
          left[i] = sample * (1.0 - 0.35 * u);
          right[i] = sample * (0.65 + 0.35 * u);
        }
        break;

      case 'pop':
        for (int i = 0; i < totalSamples; i++) {
          final t = i / sr;
          final u = i / totalSamples;
          final freq = 180.0 + 680.0 * math.pow(u, 0.55);
          final env = math.sin(math.pi * math.min(1.0, u * 1.15)) * math.exp(-t * 14.0);
          final s = math.sin(2.0 * math.pi * freq * t) * env * 0.92;
          left[i] = s;
          right[i] = s;
        }
        break;

      case 'ding':
        for (int i = 0; i < totalSamples; i++) {
          final t = i / sr;
          final env1 = math.exp(-t * 4.2);
          final env2 = math.exp(-t * 8.5);
          final s = (math.sin(2.0 * math.pi * 1046.5 * t) * 0.58 * env1 +
                  math.sin(2.0 * math.pi * 2093.0 * t) * 0.28 * env2 +
                  math.sin(2.0 * math.pi * 3136.0 * t) * 0.12 * env2) *
              (t < 0.004 ? t / 0.004 : 1.0);
          left[i] = s;
          right[i] = s;
        }
        break;

      case 'click':
        for (int i = 0; i < totalSamples; i++) {
          final t = i / sr;
          final env = math.exp(-t * 260.0);
          final s = ((rng.nextDouble() * 2.0 - 1.0) * 0.65 +
                  math.sin(2.0 * math.pi * 1850.0 * t) * 0.35) *
              env *
              0.92;
          left[i] = s;
          right[i] = s;
        }
        break;

      case 'shutter':
        final clicks = <double>[0.01, 0.095];
        for (final at in clicks) {
          final idx0 = (at * sr).round();
          final len = (0.045 * sr).round();
          for (int k = 0; k < len && (idx0 + k) < totalSamples; k++) {
            final t = k / sr;
            final env = math.exp(-t * 135.0);
            final white = rng.nextDouble() * 2.0 - 1.0;
            final mech = math.sin(2.0 * math.pi * 1150.0 * t) * 0.3;
            final s = (white * 0.72 + mech) * env * 0.85;
            left[idx0 + k] += s;
            right[idx0 + k] += s;
          }
        }
        break;

      case 'boom':
        double phase = 0.0;
        for (int i = 0; i < totalSamples; i++) {
          final t = i / sr;
          final freq = 145.0 * math.exp(-t * 3.8) + 34.0;
          phase += 2.0 * math.pi * freq / sr;
          final sub = math.sin(phase) * math.exp(-t * 2.3);
          final punch = (rng.nextDouble() * 2.0 - 1.0) * math.exp(-t * 22.0) * 0.45;
          final s = (sub * 0.85 + punch).clamp(-1.0, 1.0);
          left[i] = s;
          right[i] = s;
        }
        break;

      case 'door_knock':
        final knocks = <double>[0.06, 0.34, 0.62];
        for (int kIdx = 0; kIdx < knocks.length; kIdx++) {
          final idx0 = (knocks[kIdx] * sr).round();
          final len = (0.14 * sr).round();
          final fBase = 155.0 + kIdx * 12.0;
          for (int k = 0; k < len && (idx0 + k) < totalSamples; k++) {
            final t = k / sr;
            final env = math.exp(-t * 34.0);
            final wood = math.sin(2.0 * math.pi * fBase * t) * 0.62 +
                math.sin(2.0 * math.pi * (fBase * 2.35) * t) * 0.28 +
                (rng.nextDouble() * 2.0 - 1.0) * math.exp(-t * 120.0) * 0.4;
            final s = wood * env * 0.90;
            left[idx0 + k] += s;
            right[idx0 + k] += s;
          }
        }
        break;

      case 'glitch':
        for (int i = 0; i < totalSamples; i++) {
          final u = i / totalSamples;
          final gate = ((i ~/ 900) % 3 == 0) ? 1.0 : 0.25;
          final sq = math.sin(2.0 * math.pi * (240.0 + ((i ~/ 600) % 7) * 320.0) * (i / sr)) > 0
              ? 0.5
              : -0.5;
          final noise = (rng.nextDouble() * 2.0 - 1.0) * 0.45;
          final env = (1.0 - u) * gate;
          left[i] = (sq + noise) * env * 0.78;
          right[i] = (sq - noise * 0.8) * env * 0.78;
        }
        break;

      case 'coin':
        for (int i = 0; i < totalSamples; i++) {
          final t = i / sr;
          final isSecond = t >= 0.085;
          final f = isSecond ? 1318.5 : 987.77;
          final lt = isSecond ? (t - 0.085) : t;
          final env = math.exp(-lt * (isSecond ? 6.5 : 14.0));
          final s = (math.sin(2.0 * math.pi * f * lt) * 0.65 +
                  math.sin(2.0 * math.pi * f * 2.0 * lt) * 0.25) *
              env *
              0.85;
          left[i] = s;
          right[i] = s;
        }
        break;

      case 'riser':
        double phase = 0.0;
        for (int i = 0; i < totalSamples; i++) {
          final u = i / totalSamples;
          final env = math.pow(u, 1.5).toDouble() * (u > 0.94 ? (1.0 - u) / 0.06 : 1.0);
          final freq = 90.0 + 780.0 * math.pow(u, 2.0);
          phase += 2.0 * math.pi * freq / sr;
          final white = rng.nextDouble() * 2.0 - 1.0;
          final cutoff = 0.02 + 0.35 * u;
          lpState += cutoff * (white - lpState);
          final s = (math.sin(phase) * 0.42 + lpState * 0.75) * env * 0.88;
          left[i] = s;
          right[i] = s;
        }
        break;

      case 'beep':
      default:
        for (int i = 0; i < totalSamples; i++) {
          final t = i / sr;
          final fade = math.min(1.0, math.min(t / 0.01, (dur - t) / 0.01));
          final s = math.sin(2.0 * math.pi * 1000.0 * t) * 0.62 * fade;
          left[i] = s;
          right[i] = s;
        }
        break;
    }

    // Soft limiter + encode clean 16-bit Stereo PCM WAV
    final wavBytes = _encodeStereoWav16(left, right, sampleRate: sr);
    final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
    final outPath = p.join(sfxOutputDir, 'sfx_synth_${preset.id}_$stamp.wav');
    await File(outPath).writeAsBytes(wavBytes, flush: true);
    return outPath;
  }

  static Uint8List _encodeStereoWav16(
    Float64List left,
    Float64List right, {
    int sampleRate = 44100,
  }) {
    final numSamples = left.length;
    const channels = 2;
    const bitsPerSample = 16;
    final byteRate = sampleRate * channels * (bitsPerSample ~/ 8);
    const blockAlign = channels * (bitsPerSample ~/ 8);
    final dataSize = numSamples * blockAlign;
    final totalSize = 44 + dataSize;

    final out = ByteData(totalSize);
    void writeAscii(int offset, String s) {
      for (int i = 0; i < s.length; i++) {
        out.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    writeAscii(0, 'RIFF');
    out.setUint32(4, totalSize - 8, Endian.little);
    writeAscii(8, 'WAVE');
    writeAscii(12, 'fmt ');
    out.setUint32(16, 16, Endian.little);
    out.setUint16(20, 1, Endian.little); // PCM
    out.setUint16(22, channels, Endian.little);
    out.setUint32(24, sampleRate, Endian.little);
    out.setUint32(28, byteRate, Endian.little);
    out.setUint16(32, blockAlign, Endian.little);
    out.setUint16(34, bitsPerSample, Endian.little);
    writeAscii(36, 'data');
    out.setUint32(40, dataSize, Endian.little);

    int pos = 44;
    for (int i = 0; i < numSamples; i++) {
      final l = (left[i].clamp(-0.98, 0.98) * 32767.0).round();
      final r = (right[i].clamp(-0.98, 0.98) * 32767.0).round();
      out.setInt16(pos, l, Endian.little);
      out.setInt16(pos + 2, r, Endian.little);
      pos += 4;
    }
    return out.buffer.asUint8List();
  }

  // ============================================================================
  // 3B. ON-DEMAND LOCAL OFFLINE AI SFX ENGINE (AudioLDM2 / Stable Audio Open)
  // ============================================================================

  static bool _isSupportedPythonVersion(String rawVersion) {
    final m = RegExp(r'Python\s+3\.(\d+)', caseSensitive: false)
        .firstMatch(rawVersion);
    if (m == null) return false;
    final minor = int.tryParse(m.group(1)!) ?? 0;
    // PyTorch + Diffusers wheels support Python 3.10, 3.11, 3.12 (and 3.13+)
    return minor >= 10 && minor <= 13;
  }

  /// Finds Portable Python 3.11 first, then checks system PATH AND standard Windows install folders!
  static Future<({String? exe, List<String> prefixArgs, String version})>
      _resolveSystemPython() async {
    final candidates = <({String exe, List<String> prefix, bool shell})>[];

    // 1. Already-downloaded Portable Python 3.11 inside AppData
    final portable = _findPortablePythonExe();
    if (portable != null) {
      candidates.add((exe: portable, prefix: const [], shell: false));
    }

    // 2. Standard Windows Python launcher & PATH commands (prefer 3.11 / 3.12 / 3.10)
    if (Platform.isWindows) {
      candidates.addAll(const [
        (exe: 'py', prefix: ['-3.11'], shell: true),
        (exe: 'py', prefix: ['-3.12'], shell: true),
        (exe: 'py', prefix: ['-3.10'], shell: true),
        (exe: 'py', prefix: ['-3'], shell: true),
        (exe: 'python', prefix: [], shell: true),
        (exe: 'python3', prefix: [], shell: true),
      ]);

      // 3. Common Windows Python install directories (works even if "Add to PATH" wasn't checked!)
      final localApp = Platform.environment['LOCALAPPDATA'] ?? '';
      final userProf = Platform.environment['USERPROFILE'] ?? '';
      final progFiles = Platform.environment['ProgramFiles'] ?? r'C:\Program Files';
      final knownPaths = <String>[
        if (localApp.isNotEmpty) ...[
          p.join(localApp, 'Programs', 'Python', 'Python311', 'python.exe'),
          p.join(localApp, 'Programs', 'Python', 'Python312', 'python.exe'),
          p.join(localApp, 'Programs', 'Python', 'Python310', 'python.exe'),
          p.join(localApp, 'Programs', 'Python', 'Python313', 'python.exe'),
        ],
        r'C:\Python311\python.exe',
        r'C:\Python312\python.exe',
        r'C:\Python310\python.exe',
        p.join(progFiles, 'Python311', 'python.exe'),
        p.join(progFiles, 'Python312', 'python.exe'),
        p.join(progFiles, 'Python310', 'python.exe'),
        if (userProf.isNotEmpty) ...[
          p.join(userProf, 'miniconda3', 'python.exe'),
          p.join(userProf, 'anaconda3', 'python.exe'),
        ],
      ];
      for (final kp in knownPaths) {
        if (File(kp).existsSync()) {
          candidates.add((exe: kp, prefix: const [], shell: false));
        }
      }
    } else {
      candidates.addAll(const [
        (exe: 'python3.11', prefix: [], shell: true),
        (exe: 'python3.12', prefix: [], shell: true),
        (exe: 'python3.10', prefix: [], shell: true),
        (exe: 'python3', prefix: [], shell: true),
        (exe: 'python', prefix: [], shell: true),
      ]);
    }

    for (final c in candidates) {
      try {
        final res = await Process.run(
          c.exe,
          [...c.prefix, '--version'],
          runInShell: c.shell,
        ).timeout(const Duration(seconds: 5));
        final out = '${res.stdout} ${res.stderr}'.trim();
        if (res.exitCode == 0 && _isSupportedPythonVersion(out)) {
          return (exe: c.exe, prefixArgs: c.prefix, version: out);
        }
      } catch (_) {}
    }
    return (exe: null, prefixArgs: const <String>[], version: '');
  }

  /// Resolves the latest standalone Windows x64 Python 3.11 tarball (with full pip & venv!)
  static Future<String> _resolvePortablePython311WinUrl() async {
    const fallbackUrl =
        'https://github.com/astral-sh/python-build-standalone/releases/download/20250212/cpython-3.11.11+20250212-x86_64-pc-windows-msvc-install_only_stripped.tar.gz';
    final client = HttpClient();
    _activeHttpClient = client;
    try {
      final req = await client
          .getUrl(Uri.parse(
            'https://api.github.com/repos/astral-sh/python-build-standalone/releases/latest',
          ))
          .timeout(const Duration(seconds: 12));
      req.headers.set('User-Agent', 'FFmpegStudioPro');
      final resp = await req.close().timeout(const Duration(seconds: 12));
      if (resp.statusCode == 200) {
        final body = await resp.transform(utf8.decoder).join();
        final decoded = jsonDecode(body);
        final assets = decoded['assets'];
        if (assets is List) {
          for (final a in assets) {
            if (a is! Map) continue;
            final name = (a['name'] ?? '').toString();
            final url = (a['browser_download_url'] ?? '').toString();
            if (name.startsWith('cpython-3.11.') &&
                name.contains('x86_64-pc-windows-msvc') &&
                name.contains('install_only') &&
                name.endsWith('.tar.gz') &&
                url.isNotEmpty) {
              return url;
            }
          }
        }
      }
    } catch (_) {
    } finally {
      client.close(force: true);
      if (_activeHttpClient == client) _activeHttpClient = null;
    }
    return fallbackUrl;
  }

  static Future<void> _downloadBinaryWithProgress(
    String url,
    String destPath, {
    required void Function(double frac) onProgress,
  }) async {
    final client = HttpClient();
    _activeHttpClient = client;
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'FFmpegStudioPro');
      final resp = await req.close();
      if (resp.statusCode != 200) {
        throw Exception('HTTP ${resp.statusCode} downloading $url');
      }
      final total = resp.contentLength;
      final outFile = File(destPath);
      outFile.parent.createSync(recursive: true);
      final sink = outFile.openWrite();
      int received = 0;
      try {
        await for (final chunk in resp) {
          if (_cancelRequested) throw Exception('Cancelled');
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            onProgress((received / total).clamp(0.0, 1.0).toDouble());
          }
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
    } finally {
      client.close(force: true);
      if (_activeHttpClient == client) _activeHttpClient = null;
    }
  }

  /// Automatically downloads Portable Python 3.11 (~24 MB) on Windows if user has no Python 3.10+!
  static Future<({String? exe, List<String> prefixArgs, String version})>
      _downloadPortablePython311({
    required void Function(String status, double progress) onProgress,
  }) async {
    if (!Platform.isWindows) {
      throw Exception(
        'Python 3.10+ is required for Offline AI SFX. Please install Python 3.11 and retry.',
      );
    }
    onProgress('Python 3.10+ not found — fetching Portable Python 3.11 (~24 MB)...', 0.06);
    final url = await _resolvePortablePython311WinUrl();
    final archivePath = p.join(_offlineAiRoot, 'python311_portable.tar.gz');

    await _downloadBinaryWithProgress(
      url,
      archivePath,
      onProgress: (f) => onProgress(
        'Downloading Portable Python 3.11 (${(f * 100).round()}%)...',
        0.06 + f * 0.16,
      ),
    );

    onProgress('Extracting Portable Python 3.11...', 0.23);
    final targetDir = Directory(_portablePythonDir);
    if (targetDir.existsSync()) {
      try {
        targetDir.deleteSync(recursive: true);
      } catch (_) {}
    }
    targetDir.createSync(recursive: true);

    final extRes = await _runStreaming(
      'tar',
      ['-xzf', archivePath, '-C', _portablePythonDir],
    );
    try {
      if (File(archivePath).existsSync()) File(archivePath).deleteSync();
    } catch (_) {}

    final exe = _findPortablePythonExe();
    if (extRes.exitCode != 0 || exe == null) {
      throw Exception(
        'Portable Python 3.11 extraction failed (exit ${extRes.exitCode}):\n${extRes.logs}',
      );
    }

    final vRes = await Process.run(exe, ['--version']);
    final ver = '${vRes.stdout} ${vRes.stderr}'.trim();
    onProgress('Portable $ver ready!', 0.26);
    return (exe: exe, prefixArgs: const <String>[], version: ver);
  }

  static Future<OfflineSfxEngineStatus> checkOfflineEngineStatus() async {
    loadSettings();
    final py = await _resolveSystemPython();
    final hasEnvPy = File(_activeOfflinePythonExe).existsSync();
    final ready = hasEnvPy &&
        File(_readyMarkerPath).existsSync() &&
        File(_runnerScriptPath).existsSync();
    return OfflineSfxEngineStatus(
      hasPython: py.exe != null,
      pythonVersion: py.version,
      hasVenv: hasEnvPy,
      isReady: ready,
      activeModelId: offlineModelId,
    );
  }

  static Future<({int exitCode, String logs})> _runStreaming(
    String exe,
    List<String> args, {
    Map<String, String>? environment,
    bool runInShell = false,
    void Function(String line)? onLine,
  }) async {
    if (_cancelRequested) throw Exception('Cancelled');
    final proc = await Process.start(
      exe,
      args,
      environment: environment,
      runInShell: runInShell,
    );
    _activeProcess = proc;
    final buf = StringBuffer();
    final s1 = proc.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((l) {
      buf.writeln(l);
      onLine?.call(l);
    });
    final s2 = proc.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((l) {
      buf.writeln(l);
      onLine?.call(l);
    });
    final code = await proc.exitCode;
    await s1.cancel();
    await s2.cancel();
    if (_activeProcess == proc) _activeProcess = null;
    if (_cancelRequested) throw Exception('Cancelled');
    return (exitCode: code, logs: buf.toString());
  }

  static String get _pythonRunnerSource => r'''
import argparse
import os
import subprocess
import sys
import warnings

warnings.filterwarnings("ignore")
os.environ["HF_HUB_DISABLE_SYMLINKS_WARNING"] = "1"

import numpy as np
import scipy.io.wavfile as wavfile
import torch

def ensure_pkg(pkg_name, import_name=None):
    mod = import_name or pkg_name
    try:
        __import__(mod)
        return True
    except ImportError:
        print(f"STATUS:Installing missing helper ({pkg_name})...", flush=True)
        subprocess.run(
            [sys.executable, "-m", "pip", "install", "--quiet", "--no-warn-script-location", pkg_name],
            check=False,
        )
        return True

def run_audioldm2(model_id, prompt, duration, steps, device, dtype, token):
    from diffusers import AudioLDM2Pipeline
    print(f"STATUS:Loading {model_id} on {device.upper()}...", flush=True)
    pipe = AudioLDM2Pipeline.from_pretrained(
        model_id,
        dtype=dtype,
        token=token,
    ).to(device)
    print("STATUS:Synthesizing AI sound effect...", flush=True)
    audio = pipe(
        prompt,
        negative_prompt="low quality, noise, music",
        num_inference_steps=max(10, min(steps, 50)),
        audio_length_in_s=max(1.5, min(duration, 10.0)),
    ).audios[0]
    return np.asarray(audio, dtype=np.float32), 16000

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--prompt", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--duration", type=float, default=4.0)
    parser.add_argument("--model", default="cvssp/audioldm2")
    parser.add_argument("--steps", type=int, default=20)
    parser.add_argument("--hf_token", default="")
    args = parser.parse_args()

    device = "cuda" if torch.cuda.is_available() else "cpu"
    dtype = torch.float16 if device == "cuda" else torch.float32
    token = args.hf_token.strip() or None

    arr = None
    sr = 16000

    if "stable-audio" in args.model.lower():
        ensure_pkg("torchsde")
        from diffusers import StableAudioPipeline
        print(f"STATUS:Loading {args.model} on {device.upper()}...", flush=True)
        try:
            pipe = StableAudioPipeline.from_pretrained(
                args.model,
                dtype=dtype,
                token=token,
            ).to(device)
            print("STATUS:Synthesizing AI sound effect...", flush=True)
            audio = pipe(
                args.prompt,
                negative_prompt="low quality, distorted, speech, music vocals",
                num_inference_steps=max(8, min(args.steps, 50)),
                audio_end_in_s=max(1.0, min(args.duration, 11.0)),
            ).audios[0]
            arr = audio.T.float().cpu().numpy()
            sr = pipe.vae.sampling_rate
        except Exception as e:
            err_str = str(e)
            # stabilityai/stable-audio-open-small has no Diffusers model_index.json;
            # auto-fallback cleanly to cvssp/audioldm2 so user ALWAYS gets their SFX!
            if "model_index.json" in err_str or "stable-audio-open-small" in args.model.lower():
                print("STATUS:Stable Audio Small not Diffusers-native -> Switching to AudioLDM 2...", flush=True)
                arr, sr = run_audioldm2(
                    "cvssp/audioldm2",
                    args.prompt,
                    args.duration,
                    args.steps,
                    device,
                    dtype,
                    None,
                )
            else:
                raise
    else:
        arr, sr = run_audioldm2(
            args.model,
            args.prompt,
            args.duration,
            args.steps,
            device,
            dtype,
            token,
        )

    max_val = float(np.max(np.abs(arr))) if arr.size > 0 else 1.0
    if max_val > 1e-5:
        arr = arr / max_val * 0.95
    pcm16 = np.clip(arr * 32767.0, -32768, 32767).astype(np.int16)
    wavfile.write(args.output, int(sr), pcm16)
    print("STATUS:Done!", flush=True)

if __name__ == "__main__":
    main()
''';

  /// On-Demand 1-Click Offline AI SFX Engine Installer (Zero App Build Bloat!)
  static Future<OfflineSfxEngineStatus> installOfflineAiEngine({
    required void Function(String status, double progress) onProgress,
  }) async {
    _cancelRequested = false;
    Directory(_offlineAiRoot).createSync(recursive: true);

    onProgress('Checking Python 3.10+ runtime...', 0.04);
    var py = await _resolveSystemPython();
    if (py.exe == null) {
      // Automatically download Portable Python 3.11 — zero manual install or PATH setup needed!
      py = await _downloadPortablePython311(onProgress: onProgress);
    }

    final isUsingPortable = _findPortablePythonExe() != null &&
        py.exe == _findPortablePythonExe();

    String targetPythonExe;
    if (isUsingPortable) {
      // Portable Python is already 100% isolated inside %LOCALAPPDATA%\FFmpegStudioPro\sfx_ai\python311!
      targetPythonExe = py.exe!;
    } else {
      if (!File(_venvPythonExe).existsSync()) {
        onProgress('Creating isolated Offline SFX AI environment (${py.version})...', 0.24);
        final venvArgs = [...py.prefixArgs, '-m', 'venv', _venvDir];
        final useShell = !File(py.exe!).existsSync();
        final res = await _runStreaming(py.exe!, venvArgs, runInShell: useShell);
        if (res.exitCode != 0 || !File(_venvPythonExe).existsSync()) {
          // Fallback: if system Python lacks venv module, download Portable Python 3.11!
          py = await _downloadPortablePython311(onProgress: onProgress);
          targetPythonExe = py.exe!;
        } else {
          targetPythonExe = _venvPythonExe;
        }
      } else {
        targetPythonExe = _venvPythonExe;
      }
    }

    onProgress('Installing PyTorch & Diffusers AI libraries (~2 min once)...', 0.32);
    final pipRes = await _runStreaming(
      targetPythonExe,
      [
        '-m',
        'pip',
        'install',
        '--no-warn-script-location',
        '--upgrade',
        'torch',
        'diffusers',
        'transformers',
        'accelerate',
        'scipy',
        'numpy',
        'einops',
        'sentencepiece',
        'torchsde',
      ],
      onLine: (line) {
        final t = line.trim();
        if (t.startsWith('Downloading ')) {
          onProgress('Downloading AI libraries: ${t.substring(12).split(' ').first}...', 0.55);
        } else if (t.startsWith('Installing collected packages')) {
          onProgress('Installing AI packages...', 0.82);
        }
      },
    );

    if (pipRes.exitCode != 0) {
      throw Exception('Offline SFX library install failed:\n${pipRes.logs}');
    }

    await File(_runnerScriptPath).writeAsString(_pythonRunnerSource, encoding: utf8);
    await File(_readyMarkerPath).writeAsString(
      'ready=${DateTime.now().toIso8601String()}\n',
      encoding: utf8,
    );

    onProgress('Offline AI SFX Engine Ready! (First run downloads model weights once)', 1.0);
    return checkOfflineEngineStatus();
  }

  static Future<void> uninstallOfflineAiEngine() async {
    cancelActiveTask();
    final d = Directory(_offlineAiRoot);
    if (await d.exists()) {
      try {
        await d.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// Generates a custom AI sound effect WAV 100% locally offline!
  static Future<String> generateOfflineAiSfx({
    required String prompt,
    double durationSec = 4.0,
    required void Function(String status, double progress) onProgress,
  }) async {
    loadSettings();
    _cancelRequested = false;
    final st = await checkOfflineEngineStatus();
    if (!st.isReady) {
      throw Exception('Offline AI SFX Engine is not installed yet. Click "Install Offline AI" first.');
    }

    final cleanPrompt = prompt.trim();
    if (cleanPrompt.isEmpty) {
      throw Exception('Enter a sound effect prompt first (e.g. "wooden door creaking open").');
    }

    // Ensure runner script is always up to date
    await File(_runnerScriptPath).writeAsString(_pythonRunnerSource, encoding: utf8);

    final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
    final outPath =
        p.join(sfxOutputDir, 'sfx_ai_${_safeSlug(cleanPrompt)}_$stamp.wav');

    onProgress('Starting Offline AI SFX Engine ($offlineModelId)...', 0.12);
    final res = await _runStreaming(
      _activeOfflinePythonExe,
      [
        _runnerScriptPath,
        '--prompt',
        cleanPrompt,
        '--output',
        outPath,
        '--duration',
        durationSec.clamp(1.5, 10.0).toStringAsFixed(1),
        '--model',
        offlineModelId,
        '--steps',
        '20',
        if (huggingFaceToken.trim().isNotEmpty) ...[
          '--hf_token',
          huggingFaceToken.trim(),
        ],
      ],
      onLine: (line) {
        final t = line.trim();
        if (t.startsWith('STATUS:')) {
          final msg = t.substring(7).trim();
          onProgress(msg, msg.contains('Synthesizing') ? 0.55 : 0.30);
        } else {
          final pm = RegExp(r'(\d{1,3})%\|').firstMatch(t);
          if (pm != null) {
            final pct = (int.tryParse(pm.group(1)!) ?? 0).clamp(0, 100);
            onProgress(
              'Offline AI Processing ($pct%)...',
              0.25 + (pct / 100.0) * 0.72,
            );
          }
        }
      },
    );

    if (res.exitCode != 0 ||
        !File(outPath).existsSync() ||
        File(outPath).lengthSync() < 512) {
      final meaningful = res.logs
          .split('\n')
          .map((l) => l.trim())
          .where((l) =>
              l.isNotEmpty &&
              !l.startsWith('STATUS:') &&
              !l.contains('FutureWarning:') &&
              !l.contains('UserWarning:'))
          .toList();
      final tail = meaningful.length > 8
          ? meaningful.sublist(meaningful.length - 8)
          : meaningful;
      final summary =
          tail.isNotEmpty ? tail.join('\n') : res.logs.trim();
      throw Exception('Offline AI SFX failed:\n$summary');
    }

    onProgress('Offline AI Sound Effect Ready!', 1.0);
    return outPath;
  }
}
