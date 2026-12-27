import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../models/documentary_project.dart';
import 'documentary_studio_service.dart';

class PollinationsSettings {
  final PollinationsMode mode;
  final String apiKey;
  final String model;
  final bool autoCropWatermark;

  const PollinationsSettings({
    this.mode = PollinationsMode.freeClassic,
    this.apiKey = '',
    this.model = 'flux',
    this.autoCropWatermark = true,
  });

  PollinationsSettings copyWith({
    PollinationsMode? mode,
    String? apiKey,
    String? model,
    bool? autoCropWatermark,
  }) =>
      PollinationsSettings(
        mode: mode ?? this.mode,
        apiKey: apiKey ?? this.apiKey,
        model: model ?? this.model,
        autoCropWatermark: autoCropWatermark ?? this.autoCropWatermark,
      );

  Map<String, dynamic> toJson() => {
        'mode': mode.id,
        'apiKey': apiKey.trim(),
        'model': model,
        'autoCropWatermark': autoCropWatermark,
      };

  factory PollinationsSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PollinationsSettings();
    return PollinationsSettings(
      mode: PollinationsModeMeta.fromId(json['mode'] as String?),
      apiKey: '${json['apiKey'] ?? ''}'.trim(),
      model: '${json['model'] ?? 'flux'}'.trim().isEmpty
          ? 'flux'
          : '${json['model']}',
      autoCropWatermark: json['autoCropWatermark'] is bool
          ? json['autoCropWatermark'] as bool
          : true,
    );
  }
}

/// Live observable state for the Pollinations.ai sequential generation queue.
class PollinationsQueueState {
  final bool isRunning;
  final bool isPaused;
  final int currentSceneNumber;
  final int totalScenes;
  final int completedCount;
  final int cooldownRemainingSec;
  final String message;

  const PollinationsQueueState({
    this.isRunning = false,
    this.isPaused = false,
    this.currentSceneNumber = 0,
    this.totalScenes = 0,
    this.completedCount = 0,
    this.cooldownRemainingSec = 0,
    this.message = '',
  });
}

/// Resilient Pollinations.ai Free Image Generator + Local Images Folder Importer:
/// - Mode A: Free Classic (`image.pollinations.ai/prompt/...`, 1024x576, 46s rate-limit queue)
/// - Mode B: Optional API Key (`gen.pollinations.ai/image/...`, 1280x720, nologo=true)
/// - Exponential backoff retries on HTTP 402/429/503 + image byte header verification (> 5 KB)
class PollinationsImageService {
  static const int kFreeClassicCooldownSec = 46;
  static const int kApiModeDelaySec = 2;
  static const List<String> availableApiModels = [
    'flux',
    'zimage',
    'turbo',
    'flux-realism',
  ];

  static PollinationsSettings _settings = const PollinationsSettings();
  static bool _loaded = false;
  static bool _paused = false;
  static bool _cancelled = false;
  static HttpClient? _activeClient;
  static DateTime? _lastFreeClassicRequestAt;

  static String _responseSnippet(List<int> bytes, {int maxLen = 140}) {
    if (bytes.isEmpty) return '';
    try {
      final raw = utf8.decode(bytes.length > 1024 ? bytes.sublist(0, 1024) : bytes,
          allowMalformed: true);
      final cleaned = raw
          .replaceAll(RegExp(r'<script[^>]*>[\s\S]*?</script>', caseSensitive: false), ' ')
          .replaceAll(RegExp(r'<style[^>]*>[\s\S]*?</style>', caseSensitive: false), ' ')
          .replaceAll(RegExp(r'<[^>]+>'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (cleaned.length <= maxLen) return cleaned;
      return '${cleaned.substring(0, maxLen)}...';
    } catch (_) {
      return '';
    }
  }

  static final ValueNotifier<PollinationsQueueState> queueState =
      ValueNotifier<PollinationsQueueState>(const PollinationsQueueState());

  static File get _settingsFile {
    final base = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(base, 'FFmpegStudioPro'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'pollinations_settings.json'));
  }

  static PollinationsSettings get settings {
    if (!_loaded) loadSettings();
    return _settings;
  }

  static void loadSettings() {
    _loaded = true;
    try {
      final f = _settingsFile;
      if (!f.existsSync()) return;
      final decoded = jsonDecode(f.readAsStringSync(encoding: utf8));
      if (decoded is Map) {
        _settings = PollinationsSettings.fromJson(
          Map<String, dynamic>.from(decoded),
        );
      }
    } catch (_) {}
  }

  static void saveSettings(PollinationsSettings next) {
    _settings = next;
    _loaded = true;
    try {
      _settingsFile.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(next.toJson()),
        encoding: utf8,
      );
    } catch (_) {}
  }

  static void pauseQueue() {
    _paused = true;
    final cur = queueState.value;
    queueState.value = PollinationsQueueState(
      isRunning: cur.isRunning,
      isPaused: true,
      currentSceneNumber: cur.currentSceneNumber,
      totalScenes: cur.totalScenes,
      completedCount: cur.completedCount,
      cooldownRemainingSec: cur.cooldownRemainingSec,
      message: 'Queue paused by user. Click Resume to continue.',
    );
  }

  static void resumeQueue() {
    _paused = false;
    final cur = queueState.value;
    queueState.value = PollinationsQueueState(
      isRunning: cur.isRunning,
      isPaused: false,
      currentSceneNumber: cur.currentSceneNumber,
      totalScenes: cur.totalScenes,
      completedCount: cur.completedCount,
      cooldownRemainingSec: cur.cooldownRemainingSec,
      message: 'Resuming image generation queue...',
    );
  }

  static void cancelActiveTask() {
    _cancelled = true;
    _paused = false;
    try {
      _activeClient?.close(force: true);
    } catch (_) {}
    _activeClient = null;
    queueState.value = const PollinationsQueueState(
      isRunning: false,
      isPaused: false,
      message: 'Image generation cancelled.',
    );
  }

  /// Generates a single scene image via Pollinations.ai (Mode A or Mode B),
  /// with exponential backoff on HTTP 402/429/503 and strict image byte verification.
  static Future<String> generateSingleSceneImage({
    required DocumentaryProject project,
    required DocumentaryScene scene,
    PollinationsSettings? overrideSettings,
    void Function(String msg)? onStatus,
  }) async {
    _cancelled = false;
    final cfg = overrideSettings ?? settings;
    final workDir = await DocumentaryStudioService.getProjectWorkDir(project);
    final rawDir = await Directory(p.join(workDir.path, 'raw_images'))
        .create(recursive: true);

    final fullPrompt = DocumentaryStudioService.buildFullVisualPrompt(
      scene: scene,
      continuityBible: project.continuityBible,
      lockedVisualStyle: project.lockedVisualStyle,
    );

    // Keep URL safe & concise while preserving full style consistency
    final trimmedPrompt =
        fullPrompt.length > 950 ? fullPrompt.substring(0, 950) : fullPrompt;
    final encoded = Uri.encodeComponent(trimmedPrompt);

    final bool useApi =
        cfg.mode == PollinationsMode.apiKey && cfg.apiKey.trim().isNotEmpty;
    final Uri uri = useApi
        ? Uri.parse(
            'https://gen.pollinations.ai/image/$encoded'
            '?model=${Uri.encodeComponent(cfg.model)}&width=1280&height=720&nologo=true&seed=${scene.seed}',
          )
        : Uri.parse(
            'https://image.pollinations.ai/prompt/$encoded'
            '?width=1024&height=576&seed=${scene.seed}',
          );

    const backoffSecs = [12, 26, 48, 65];
    String lastError = 'Unknown error';

    // Honor the 46-second Pollinations Free Classic cooldown across back-to-back single calls too
    if (!useApi && _lastFreeClassicRequestAt != null) {
      final elapsedSec =
          DateTime.now().difference(_lastFreeClassicRequestAt!).inSeconds;
      final remaining = kFreeClassicCooldownSeconds - elapsedSec;
      if (remaining > 0) {
        for (int rem = remaining; rem > 0; rem--) {
          if (_cancelled) throw Exception('Cancelled by user.');
          await _waitWhilePaused();
          onStatus?.call(
            'Pollinations Free Classic cooldown (${rem}s remaining before Scene ${scene.sceneNumber})...',
          );
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
    }

    for (int attempt = 0; attempt <= backoffSecs.length; attempt++) {
      if (_cancelled) throw Exception('Cancelled by user.');
      await _waitWhilePaused();
      if (_cancelled) throw Exception('Cancelled by user.');

      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 30);
      _activeClient = client;

      try {
        onStatus?.call(
          'Generating Scene ${scene.sceneNumber} (${useApi ? "API ${cfg.model}" : "Free Classic"}, seed ${scene.seed})'
          '${attempt > 0 ? " • Retry #$attempt" : ""}...',
        );
        if (!useApi) {
          _lastFreeClassicRequestAt = DateTime.now();
        }
        final req = await client.getUrl(uri);
        req.headers.set(HttpHeaders.userAgentHeader, 'FFmpegStudioPro/5.0');
        req.headers.set(HttpHeaders.acceptHeader, 'image/jpeg,image/png,image/webp,*/*');
        if (useApi) {
          req.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer ${cfg.apiKey.trim()}',
          );
        }

        final res = await req.close().timeout(const Duration(seconds: 95));
        final bytes = await consolidateHttpClientResponseBytes(res);
        client.close(force: true);
        _activeClient = null;
        if (!useApi) {
          _lastFreeClassicRequestAt = DateTime.now();
        }

        if (_cancelled) throw Exception('Cancelled by user.');

        if (res.statusCode == 200) {
          final ext = _detectValidImageExt(bytes);
          if (bytes.length > 5120 && ext != null) {
            final outPath = p.join(
              rawDir.path,
              '${scene.paddedNum}_raw_seed_${scene.seed}$ext',
            );
            await File(outPath).writeAsBytes(bytes, flush: true);
            scene.rawImagePath = outPath;
            scene.upscaled4kImagePath = null; // Force fresh 4K upscale for new image
            scene.status = 'image_ready';
            scene.errorMessage = null;
            return outPath;
          }
          lastError =
              'Pollinations ${useApi ? "API" : "Free Classic"} returned invalid image payload (${bytes.length} bytes).';
        } else if (res.statusCode == 402 ||
            res.statusCode == 429 ||
            res.statusCode == 503 ||
            res.statusCode == 502 ||
            res.statusCode == 504) {
          final snippet = _responseSnippet(bytes);
          lastError =
              'Pollinations ${useApi ? "API" : "Free Classic"} HTTP ${res.statusCode} (rate-limited/busy'
              '${snippet.isNotEmpty ? ": $snippet" : ""})';
        } else {
          final snippet = _responseSnippet(bytes);
          lastError =
              'Pollinations ${useApi ? "API" : "Free Classic"} HTTP ${res.statusCode}'
              '${snippet.isNotEmpty ? ": $snippet" : ""}';
          break;
        }
      } catch (e) {
        client.close(force: true);
        _activeClient = null;
        if (_cancelled) throw Exception('Cancelled by user.');
        lastError = e.toString();
      }

      if (attempt < backoffSecs.length) {
        final waitSec = backoffSecs[attempt];
        for (int rem = waitSec; rem > 0; rem--) {
          if (_cancelled) throw Exception('Cancelled by user.');
          await _waitWhilePaused();
          onStatus?.call(
            'Scene ${scene.sceneNumber}: $lastError — retrying in ${rem}s...',
          );
          final cur = queueState.value;
          if (cur.isRunning) {
            queueState.value = PollinationsQueueState(
              isRunning: true,
              isPaused: _paused,
              currentSceneNumber: scene.sceneNumber,
              totalScenes: cur.totalScenes,
              completedCount: cur.completedCount,
              cooldownRemainingSec: rem,
              message:
                  'Scene ${scene.sceneNumber} retry backoff ($lastError) — ${rem}s...',
            );
          }
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
    }

    scene.status = 'error';
    scene.errorMessage = lastError;
    throw Exception('Scene ${scene.sceneNumber} failed: $lastError');
  }

  /// Runs the sequential Pollinations queue for all missing/pending scenes
  /// enforcing the 46-second cooldown between requests in Free Classic mode.
  static Future<int> generateAllPendingScenes({
    required DocumentaryProject project,
    bool regenerateAll = false,
    void Function(DocumentaryScene scene)? onSceneUpdated,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelled = false;
    _paused = false;

    final cfg = settings;
    final bool useApi =
        cfg.mode == PollinationsMode.apiKey && cfg.apiKey.trim().isNotEmpty;
    final cooldownSec = useApi ? kApiModeDelaySec : kFreeClassicCooldownSec;

    final targets = project.scenes.where((s) {
      if (regenerateAll) return true;
      return s.rawImagePath == null || !File(s.rawImagePath!).existsSync();
    }).toList();

    if (targets.isEmpty) {
      onProgress?.call('All scenes already have generated/imported images!', 1.0);
      return 0;
    }

    int generated = 0;
    queueState.value = PollinationsQueueState(
      isRunning: true,
      isPaused: false,
      currentSceneNumber: targets.first.sceneNumber,
      totalScenes: targets.length,
      completedCount: 0,
      cooldownRemainingSec: 0,
      message: 'Starting Pollinations queue (${targets.length} scenes)...',
    );

    try {
      for (int i = 0; i < targets.length; i++) {
        if (_cancelled) break;
        await _waitWhilePaused();
        if (_cancelled) break;

        final scene = targets[i];
        scene.status = 'generating';
        onSceneUpdated?.call(scene);

        queueState.value = PollinationsQueueState(
          isRunning: true,
          isPaused: false,
          currentSceneNumber: scene.sceneNumber,
          totalScenes: targets.length,
          completedCount: generated,
          cooldownRemainingSec: 0,
          message: 'Scene ${i + 1} / ${targets.length} (Scene #${scene.sceneNumber}): Requesting image...',
        );
        onProgress?.call(
          'Pollinations: Scene ${i + 1}/${targets.length}...',
          (i / math.max(1, targets.length)).clamp(0.02, 0.96).toDouble(),
        );

        try {
          await generateSingleSceneImage(
            project: project,
            scene: scene,
            overrideSettings: cfg,
            onStatus: (m) {
              queueState.value = PollinationsQueueState(
                isRunning: true,
                isPaused: _paused,
                currentSceneNumber: scene.sceneNumber,
                totalScenes: targets.length,
                completedCount: generated,
                cooldownRemainingSec: 0,
                message: 'Scene ${i + 1} / ${targets.length}: $m',
              );
            },
          );
          generated++;
        } catch (e) {
          if (_cancelled) break;
          scene.status = 'error';
          scene.errorMessage = e.toString().replaceFirst('Exception: ', '');
        }
        onSceneUpdated?.call(scene);

        // Enforce 46-second rate-limit cooldown between requests in Free Classic mode
        if (i < targets.length - 1 && !_cancelled) {
          for (int rem = cooldownSec; rem > 0; rem--) {
            if (_cancelled) break;
            await _waitWhilePaused();
            if (_cancelled) break;
            final msg =
                'Scene ${i + 1} / ${targets.length} complete • Rate-limit cooldown: ${rem}s before next scene...';
            queueState.value = PollinationsQueueState(
              isRunning: true,
              isPaused: _paused,
              currentSceneNumber: targets[i + 1].sceneNumber,
              totalScenes: targets.length,
              completedCount: generated,
              cooldownRemainingSec: rem,
              message: msg,
            );
            onProgress?.call(
              msg,
              ((i + 1) / math.max(1, targets.length)).clamp(0.05, 0.98).toDouble(),
            );
            await Future<void>.delayed(const Duration(seconds: 1));
          }
        }
      }
    } finally {
      queueState.value = PollinationsQueueState(
        isRunning: false,
        isPaused: false,
        currentSceneNumber: 0,
        totalScenes: targets.length,
        completedCount: generated,
        cooldownRemainingSec: 0,
        message: _cancelled
            ? 'Image generation paused/cancelled ($generated/${targets.length} saved).'
            : 'Completed $generated / ${targets.length} scene image(s)!',
      );
    }
    return generated;
  }

  /// Local Images Folder Fallback: maps sorted images (`01_scene_01.png` ... or any PNG/JPG)
  /// directly onto the project's numbered scenes.
  static Future<int> importLocalImagesFolder({
    required DocumentaryProject project,
    required String folderPath,
  }) async {
    final dir = Directory(folderPath);
    if (!dir.existsSync()) {
      throw Exception('Selected folder does not exist.');
    }
    const validExts = {'.png', '.jpg', '.jpeg', '.webp'};
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => validExts.contains(p.extension(f.path).toLowerCase()))
        .toList()
      ..sort((a, b) =>
          p.basename(a.path).toLowerCase().compareTo(p.basename(b.path).toLowerCase()));

    if (files.isEmpty) {
      throw Exception('No PNG/JPG/WebP images found in selected folder.');
    }

    int assigned = 0;
    for (int i = 0; i < project.scenes.length && i < files.length; i++) {
      final scene = project.scenes[i];
      scene.rawImagePath = files[i].path;
      scene.upscaled4kImagePath = null;
      scene.status = 'image_ready';
      scene.errorMessage = null;
      assigned++;
    }
    return assigned;
  }

  static Future<void> _waitWhilePaused() async {
    while (_paused && !_cancelled) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  /// Verifies JPEG (`FF D8 FF`), PNG (`89 50 4E 47`), or WebP (`RIFF....WEBP`) signature.
  static String? _detectValidImageExt(Uint8List bytes) {
    if (bytes.length < 12) return null;
    // PNG
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return '.png';
    }
    // JPEG
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return '.jpg';
    }
    // WebP
    if (bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return '.webp';
    }
    return null;
  }
}
