import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../models/documentary_project.dart';
import 'documentary_studio_service.dart';
import 'pollinations_image_service.dart';

/// 100% Free / Zero-Cost Image Generation Providers supported with Auto-Fallback.
enum FreeImageProvider {
  cloudflareWorkersAi,
  huggingFaceFree,
  pollinationsZeroAccount,
  localStableDiffusion,
}

extension FreeImageProviderMeta on FreeImageProvider {
  String get id => switch (this) {
        FreeImageProvider.cloudflareWorkersAi => 'cloudflare',
        FreeImageProvider.huggingFaceFree => 'huggingface',
        FreeImageProvider.pollinationsZeroAccount => 'pollinations_free',
        FreeImageProvider.localStableDiffusion => 'local_sd',
      };

  String get label => switch (this) {
        FreeImageProvider.cloudflareWorkersAi =>
          'Cloudflare Workers AI (Free ~200+/day, No Watermark)',
        FreeImageProvider.huggingFaceFree =>
          'Hugging Face Serverless Free (No Watermark)',
        FreeImageProvider.pollinationsZeroAccount =>
          'Pollinations Free Classic (Zero-Account Default)',
        FreeImageProvider.localStableDiffusion =>
          'Local Stable Diffusion WebUI (100% Offline)',
      };

  String get shortBadge => switch (this) {
        FreeImageProvider.cloudflareWorkersAi => 'CLOUDFLARE FREE',
        FreeImageProvider.huggingFaceFree => 'HUGGING FACE FREE',
        FreeImageProvider.pollinationsZeroAccount => 'POLLINATIONS FREE',
        FreeImageProvider.localStableDiffusion => 'LOCAL SD OFFLINE',
      };

  static FreeImageProvider fromId(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final v in FreeImageProvider.values) {
      if (v.id == clean) return v;
    }
    return FreeImageProvider.pollinationsZeroAccount;
  }
}

class FreeImageProviderSettings {
  final FreeImageProvider selectedProvider;
  final bool autoFallbackEnabled;
  final String cloudflareAccountId;
  final String cloudflareApiToken;
  final String cloudflareModel;
  final String huggingFaceToken;
  final String localSdEndpoint;
  final bool autoCropPollinationsWatermark;

  const FreeImageProviderSettings({
    this.selectedProvider = FreeImageProvider.pollinationsZeroAccount,
    this.autoFallbackEnabled = true,
    this.cloudflareAccountId = '',
    this.cloudflareApiToken = '',
    this.cloudflareModel = '@cf/black-forest-labs/flux-1-schnell',
    this.huggingFaceToken = '',
    this.localSdEndpoint = 'http://127.0.0.1:7860/sdapi/v1/txt2img',
    this.autoCropPollinationsWatermark = true,
  });

  bool get isCloudflareConfigured =>
      cloudflareAccountId.trim().isNotEmpty &&
      cloudflareApiToken.trim().isNotEmpty;

  bool get isHuggingFaceConfigured => huggingFaceToken.trim().isNotEmpty;

  bool get isLocalSdConfigured => localSdEndpoint.trim().startsWith('http');

  /// Recommended effective starting provider when user hasn't explicitly locked one.
  FreeImageProvider get effectivePrimaryProvider {
    if (selectedProvider == FreeImageProvider.cloudflareWorkersAi &&
        !isCloudflareConfigured &&
        autoFallbackEnabled) {
      if (isHuggingFaceConfigured) return FreeImageProvider.huggingFaceFree;
      return FreeImageProvider.pollinationsZeroAccount;
    }
    if (selectedProvider == FreeImageProvider.huggingFaceFree &&
        !isHuggingFaceConfigured &&
        autoFallbackEnabled) {
      if (isCloudflareConfigured) return FreeImageProvider.cloudflareWorkersAi;
      return FreeImageProvider.pollinationsZeroAccount;
    }
    return selectedProvider;
  }

  FreeImageProviderSettings copyWith({
    FreeImageProvider? selectedProvider,
    bool? autoFallbackEnabled,
    String? cloudflareAccountId,
    String? cloudflareApiToken,
    String? cloudflareModel,
    String? huggingFaceToken,
    String? localSdEndpoint,
    bool? autoCropPollinationsWatermark,
  }) =>
      FreeImageProviderSettings(
        selectedProvider: selectedProvider ?? this.selectedProvider,
        autoFallbackEnabled: autoFallbackEnabled ?? this.autoFallbackEnabled,
        cloudflareAccountId: cloudflareAccountId ?? this.cloudflareAccountId,
        cloudflareApiToken: cloudflareApiToken ?? this.cloudflareApiToken,
        cloudflareModel: cloudflareModel ?? this.cloudflareModel,
        huggingFaceToken: huggingFaceToken ?? this.huggingFaceToken,
        localSdEndpoint: localSdEndpoint ?? this.localSdEndpoint,
        autoCropPollinationsWatermark:
            autoCropPollinationsWatermark ?? this.autoCropPollinationsWatermark,
      );

  Map<String, dynamic> toJson() => {
        'selectedProvider': selectedProvider.id,
        'autoFallbackEnabled': autoFallbackEnabled,
        'cloudflareAccountId': cloudflareAccountId.trim(),
        'cloudflareApiToken': cloudflareApiToken.trim(),
        'cloudflareModel': cloudflareModel,
        'huggingFaceToken': huggingFaceToken.trim(),
        'localSdEndpoint': localSdEndpoint.trim(),
        'autoCropPollinationsWatermark': autoCropPollinationsWatermark,
      };

  factory FreeImageProviderSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const FreeImageProviderSettings();
    final cfId = '${json['cloudflareAccountId'] ?? ''}'.trim();
    final cfTok = '${json['cloudflareApiToken'] ?? ''}'.trim();
    final rawProv = json['selectedProvider'] as String?;
    final parsedProv = rawProv != null
        ? FreeImageProviderMeta.fromId(rawProv)
        : (cfId.isNotEmpty && cfTok.isNotEmpty
            ? FreeImageProvider.cloudflareWorkersAi
            : FreeImageProvider.pollinationsZeroAccount);
    final rawModel = '${json['cloudflareModel'] ?? ''}'.trim();
    final rawLocal = '${json['localSdEndpoint'] ?? ''}'.trim();

    return FreeImageProviderSettings(
      selectedProvider: parsedProv,
      autoFallbackEnabled: json['autoFallbackEnabled'] is bool
          ? json['autoFallbackEnabled'] as bool
          : true,
      cloudflareAccountId: cfId,
      cloudflareApiToken: cfTok,
      cloudflareModel: FreeImageProviderService.cloudflareModels.contains(rawModel)
          ? rawModel
          : FreeImageProviderService.cloudflareModels.first,
      huggingFaceToken: '${json['huggingFaceToken'] ?? ''}'.trim(),
      localSdEndpoint: rawLocal.isNotEmpty
          ? rawLocal
          : 'http://127.0.0.1:7860/sdapi/v1/txt2img',
      autoCropPollinationsWatermark:
          json['autoCropPollinationsWatermark'] is bool
              ? json['autoCropPollinationsWatermark'] as bool
              : true,
    );
  }
}

class FreeImageQueueState {
  final bool isRunning;
  final bool isPaused;
  final String activeProviderBadge;
  final int currentSceneNumber;
  final int totalScenes;
  final int completedCount;
  final int cooldownRemainingSec;
  final String message;

  const FreeImageQueueState({
    this.isRunning = false,
    this.isPaused = false,
    this.activeProviderBadge = 'POLLINATIONS FREE',
    this.currentSceneNumber = 0,
    this.totalScenes = 0,
    this.completedCount = 0,
    this.cooldownRemainingSec = 0,
    this.message = '',
  });
}

/// Unified 100% Free Multi-Provider Image Engine with Auto-Fallback:
/// 1) Cloudflare Workers AI (Free Tier ~200+/day, No Watermark)
/// 2) Hugging Face Serverless Free Tier (FLUX.1-schnell, No Watermark)
/// 3) Pollinations Free Classic (Zero-Account Default, 46s rate-limit queue)
/// 4) Local Stable Diffusion WebUI (100% Offline Automatic1111/Forge endpoint)
class FreeImageProviderService {
  static const List<String> cloudflareModels = [
    '@cf/black-forest-labs/flux-1-schnell',
    '@cf/stabilityai/stable-diffusion-xl-base-1.0',
  ];

  static const String kHuggingFaceFluxEndpoint =
      'https://router.huggingface.co/hf-inference/models/black-forest-labs/FLUX.1-schnell';

  static FreeImageProviderSettings _settings = const FreeImageProviderSettings();
  static bool _loaded = false;
  static bool _paused = false;
  static bool _cancelled = false;
  static HttpClient? _activeClient;

  static final ValueNotifier<FreeImageQueueState> queueState =
      ValueNotifier<FreeImageQueueState>(const FreeImageQueueState());

  static File get _settingsFile {
    final base = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(base, 'FFmpegStudioPro'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'free_image_providers.json'));
  }

  static FreeImageProviderSettings get settings {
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
        _settings = FreeImageProviderSettings.fromJson(
          Map<String, dynamic>.from(decoded),
        );
      }
    } catch (_) {}
  }

  static void saveSettings(FreeImageProviderSettings next) {
    _settings = next;
    _loaded = true;
    try {
      _settingsFile.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(next.toJson()),
        encoding: utf8,
      );
    } catch (_) {}
    // Keep Pollinations watermark setting synced cleanly
    PollinationsImageService.saveSettings(
      PollinationsImageService.settings.copyWith(
        mode: PollinationsMode.freeClassic,
        autoCropWatermark: next.autoCropPollinationsWatermark,
      ),
    );
  }

  /// Returns true only when [imagePath] was generated by Pollinations Free Classic
  /// (so clean Cloudflare / Hugging Face / Local SD images are never trimmed).
  static bool isPollinationsFreeImage(String? imagePath) {
    if (imagePath == null || imagePath.isEmpty) return false;
    final lower = p.basename(imagePath).toLowerCase();
    return lower.contains('_raw_seed_') || lower.contains('_pollinations_');
  }

  static void pauseQueue() {
    _paused = true;
    PollinationsImageService.pauseQueue();
    final cur = queueState.value;
    queueState.value = FreeImageQueueState(
      isRunning: cur.isRunning,
      isPaused: true,
      activeProviderBadge: cur.activeProviderBadge,
      currentSceneNumber: cur.currentSceneNumber,
      totalScenes: cur.totalScenes,
      completedCount: cur.completedCount,
      cooldownRemainingSec: cur.cooldownRemainingSec,
      message: 'Queue paused by user. Click Resume to continue.',
    );
  }

  static void resumeQueue() {
    _paused = false;
    PollinationsImageService.resumeQueue();
    final cur = queueState.value;
    queueState.value = FreeImageQueueState(
      isRunning: cur.isRunning,
      isPaused: false,
      activeProviderBadge: cur.activeProviderBadge,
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
    PollinationsImageService.cancelActiveTask();
    try {
      _activeClient?.close(force: true);
    } catch (_) {}
    _activeClient = null;
    queueState.value = const FreeImageQueueState(
      isRunning: false,
      isPaused: false,
      message: 'Image generation cancelled.',
    );
  }

  /// Builds the ordered free-provider chain starting from the active selection.
  static List<FreeImageProvider> resolveFallbackChain(
    FreeImageProviderSettings cfg,
  ) {
    final ordered = <FreeImageProvider>[];

    void addIfEligible(FreeImageProvider pvd, {required bool forceInclude}) {
      if (ordered.contains(pvd)) return;
      if (forceInclude) {
        ordered.add(pvd);
        return;
      }
      if (pvd == FreeImageProvider.cloudflareWorkersAi &&
          cfg.isCloudflareConfigured) {
        ordered.add(pvd);
      } else if (pvd == FreeImageProvider.huggingFaceFree &&
          cfg.isHuggingFaceConfigured) {
        ordered.add(pvd);
      } else if (pvd == FreeImageProvider.pollinationsZeroAccount) {
        ordered.add(pvd);
      } else if (pvd == FreeImageProvider.localStableDiffusion &&
          cfg.isLocalSdConfigured) {
        ordered.add(pvd);
      }
    }

    // First try user's chosen provider (if configured or zero-account)
    addIfEligible(cfg.selectedProvider, forceInclude: !cfg.autoFallbackEnabled);

    if (cfg.autoFallbackEnabled) {
      // Standard 100% Free Auto-Fallback Priority: Cloudflare -> Hugging Face -> Pollinations Free
      addIfEligible(FreeImageProvider.cloudflareWorkersAi, forceInclude: false);
      addIfEligible(FreeImageProvider.huggingFaceFree, forceInclude: false);
      addIfEligible(
        FreeImageProvider.pollinationsZeroAccount,
        forceInclude: true,
      );
    }

    if (ordered.isEmpty) {
      ordered.add(FreeImageProvider.pollinationsZeroAccount);
    }
    return ordered;
  }

  // ===========================================================================
  // CONNECTION DIAGNOSTICS (Cloudflare / Hugging Face / Local SD / Pollinations)
  // ===========================================================================
  static Future<({bool ok, String message})> testProviderConnection(
    FreeImageProvider provider,
  ) async {
    final cfg = settings;
    if (provider == FreeImageProvider.pollinationsZeroAccount) {
      return (
        ok: true,
        message:
            'Pollinations Free Classic is ready (zero account / zero API key needed, 46s rate-limit queue).',
      );
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      if (provider == FreeImageProvider.cloudflareWorkersAi) {
        if (!cfg.isCloudflareConfigured) {
          return (
            ok: false,
            message: 'Enter both Cloudflare Account ID and Workers AI API Token first.',
          );
        }
        final req = await client.getUrl(
          Uri.parse('https://api.cloudflare.com/client/v4/user/tokens/verify'),
        );
        req.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${cfg.cloudflareApiToken.trim()}',
        );
        final res = await req.close().timeout(const Duration(seconds: 14));
        final body =
            await res.transform(const Utf8Decoder(allowMalformed: true)).join();
        if (res.statusCode == 200 && body.contains('"success":true')) {
          return (
            ok: true,
            message:
                'Cloudflare Workers AI token verified! Model: ${cfg.cloudflareModel}',
          );
        }
        return (
          ok: false,
          message:
              'Cloudflare returned HTTP ${res.statusCode}. Check Account ID & Workers AI token permissions.',
        );
      }

      if (provider == FreeImageProvider.huggingFaceFree) {
        if (!cfg.isHuggingFaceConfigured) {
          return (
            ok: false,
            message: 'Enter your free Hugging Face access token (hf_...) first.',
          );
        }
        final req = await client.getUrl(
          Uri.parse('https://huggingface.co/api/whoami-v2'),
        );
        req.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${cfg.huggingFaceToken.trim()}',
        );
        final res = await req.close().timeout(const Duration(seconds: 14));
        final body =
            await res.transform(const Utf8Decoder(allowMalformed: true)).join();
        if (res.statusCode == 200) {
          final parsed = jsonDecode(body);
          final who = parsed is Map ? '${parsed['name'] ?? 'Connected'}' : 'Connected';
          return (
            ok: true,
            message: 'Hugging Face Serverless Free connected as "$who"!',
          );
        }
        return (
          ok: false,
          message: 'Hugging Face returned HTTP ${res.statusCode}. Check your hf_ token.',
        );
      }

      // Local Stable Diffusion WebUI endpoint probe
      final uri = Uri.tryParse(cfg.localSdEndpoint.trim());
      if (uri == null || !uri.hasScheme) {
        return (ok: false, message: 'Invalid Local Stable Diffusion URL.');
      }
      final probeUri = uri.replace(path: '/sdapi/v1/sd-models');
      final req = await client.getUrl(probeUri);
      final res = await req.close().timeout(const Duration(seconds: 6));
      await res.drain<void>();
      if (res.statusCode == 200) {
        return (
          ok: true,
          message: 'Local Stable Diffusion WebUI is online at ${uri.host}:${uri.port}!',
        );
      }
      return (
        ok: false,
        message: 'Local WebUI returned HTTP ${res.statusCode}. Ensure --api flag is enabled.',
      );
    } catch (e) {
      return (
        ok: false,
        message: 'Connection failed: ${e.toString().replaceFirst("Exception: ", "")}',
      );
    } finally {
      client.close(force: true);
    }
  }

  // ===========================================================================
  // SINGLE SCENE GENERATION WITH AUTO-FALLBACK
  // ===========================================================================
  static Future<({String imagePath, FreeImageProvider usedProvider})>
      generateSingleSceneImage({
    required DocumentaryProject project,
    required DocumentaryScene scene,
    List<FreeImageProvider>? customChain,
    void Function(String msg)? onStatus,
  }) async {
    _cancelled = false;
    final cfg = settings;
    final chain = customChain ?? resolveFallbackChain(cfg);
    final workDir = await DocumentaryStudioService.getProjectWorkDir(project);
    final rawDir = await Directory(p.join(workDir.path, 'raw_images'))
        .create(recursive: true);

    final fullPrompt = DocumentaryStudioService.buildFullVisualPrompt(
      scene: scene,
      continuityBible: project.continuityBible,
      lockedVisualStyle: project.lockedVisualStyle,
    );

    String lastError = 'All free image providers failed.';
    final providerErrors = <String>[];

    for (int pIdx = 0; pIdx < chain.length; pIdx++) {
      if (_cancelled) throw Exception('Cancelled by user.');
      await _waitWhilePaused();
      if (_cancelled) throw Exception('Cancelled by user.');

      final provider = chain[pIdx];
      try {
        if (provider == FreeImageProvider.cloudflareWorkersAi) {
          final path = await _generateViaCloudflare(
            cfg: cfg,
            scene: scene,
            fullPrompt: fullPrompt,
            rawDirPath: rawDir.path,
            onStatus: onStatus,
          );
          return (imagePath: path, usedProvider: provider);
        }

        if (provider == FreeImageProvider.huggingFaceFree) {
          final path = await _generateViaHuggingFace(
            cfg: cfg,
            scene: scene,
            fullPrompt: fullPrompt,
            rawDirPath: rawDir.path,
            onStatus: onStatus,
          );
          return (imagePath: path, usedProvider: provider);
        }

        if (provider == FreeImageProvider.localStableDiffusion) {
          final path = await _generateViaLocalSd(
            cfg: cfg,
            scene: scene,
            fullPrompt: fullPrompt,
            rawDirPath: rawDir.path,
            onStatus: onStatus,
          );
          return (imagePath: path, usedProvider: provider);
        }

        // Provider 3: Pollinations Zero-Account Free Classic
        onStatus?.call(
          'Scene ${scene.paddedNum}: Generating via Pollinations Free Classic (zero-account)...',
        );
        final path = await PollinationsImageService.generateSingleSceneImage(
          project: project,
          scene: scene,
          overrideSettings: PollinationsSettings(
            mode: PollinationsMode.freeClassic,
            autoCropWatermark: cfg.autoCropPollinationsWatermark,
          ),
          onStatus: onStatus,
        );
        return (imagePath: path, usedProvider: provider);
      } catch (e) {
        if (_cancelled) throw Exception('Cancelled by user.');
        lastError = e.toString().replaceFirst('Exception: ', '');
        providerErrors.add('${provider.shortBadge}: $lastError');
        if (pIdx < chain.length - 1) {
          final nextProv = chain[pIdx + 1];
          final switchMsg =
              '${provider.shortBadge} unavailable ($lastError) — switching to ${nextProv.shortBadge}...';
          onStatus?.call(switchMsg);
          final cur = queueState.value;
          if (cur.isRunning) {
            queueState.value = FreeImageQueueState(
              isRunning: true,
              isPaused: _paused,
              activeProviderBadge: nextProv.shortBadge,
              currentSceneNumber: scene.sceneNumber,
              totalScenes: cur.totalScenes,
              completedCount: cur.completedCount,
              cooldownRemainingSec: 0,
              message: switchMsg,
            );
          }
        }
      }
    }

    final summary = providerErrors.isNotEmpty
        ? providerErrors.join(' | ')
        : lastError;
    scene.status = 'error';
    scene.errorMessage = summary;
    throw Exception('Scene ${scene.sceneNumber} failed: $summary');
  }

  // ===========================================================================
  // BATCH QUEUE WITH AUTOMATIC PROVIDER FALLBACK & SMART COOLDOWN
  // ===========================================================================
  static Future<int> generateAllPendingScenes({
    required DocumentaryProject project,
    bool regenerateAll = false,
    void Function(DocumentaryScene scene)? onSceneUpdated,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelled = false;
    _paused = false;

    final cfg = settings;
    final activeChain = List<FreeImageProvider>.from(resolveFallbackChain(cfg));
    final targets = project.scenes.where((s) {
      if (regenerateAll) return true;
      return s.rawImagePath == null || !File(s.rawImagePath!).existsSync();
    }).toList();

    if (targets.isEmpty) {
      onProgress?.call('All scenes already have generated or imported images!', 1.0);
      return 0;
    }

    int generated = 0;
    FreeImageProvider currentActive = activeChain.first;
    queueState.value = FreeImageQueueState(
      isRunning: true,
      isPaused: false,
      activeProviderBadge: currentActive.shortBadge,
      currentSceneNumber: targets.first.sceneNumber,
      totalScenes: targets.length,
      completedCount: 0,
      cooldownRemainingSec: 0,
      message:
          'Starting Free Image Queue (${targets.length} scenes • ${currentActive.shortBadge})...',
    );

    try {
      for (int i = 0; i < targets.length; i++) {
        if (_cancelled) break;
        await _waitWhilePaused();
        if (_cancelled) break;

        final scene = targets[i];
        scene.status = 'generating';
        onSceneUpdated?.call(scene);

        queueState.value = FreeImageQueueState(
          isRunning: true,
          isPaused: false,
          activeProviderBadge: currentActive.shortBadge,
          currentSceneNumber: scene.sceneNumber,
          totalScenes: targets.length,
          completedCount: generated,
          cooldownRemainingSec: 0,
          message:
              'Scene ${i + 1} / ${targets.length} (#${scene.paddedNum}) • ${currentActive.shortBadge}...',
        );
        onProgress?.call(
          'Generating Scene ${i + 1}/${targets.length} (${currentActive.shortBadge})...',
          (i / math.max(1, targets.length)).clamp(0.02, 0.96).toDouble(),
        );

        FreeImageProvider usedForThisScene = currentActive;
        try {
          final res = await generateSingleSceneImage(
            project: project,
            scene: scene,
            customChain: activeChain,
            onStatus: (m) {
              queueState.value = FreeImageQueueState(
                isRunning: true,
                isPaused: _paused,
                activeProviderBadge: currentActive.shortBadge,
                currentSceneNumber: scene.sceneNumber,
                totalScenes: targets.length,
                completedCount: generated,
                cooldownRemainingSec: 0,
                message: 'Scene ${i + 1} / ${targets.length}: $m',
              );
              onProgress?.call(
                m,
                (i / math.max(1, targets.length)).clamp(0.02, 0.96).toDouble(),
              );
            },
          );
          usedForThisScene = res.usedProvider;
          generated++;

          // If fallback kicked in, promote the working provider for subsequent scenes in this batch
          if (usedForThisScene != currentActive) {
            currentActive = usedForThisScene;
            activeChain.remove(usedForThisScene);
            activeChain.insert(0, usedForThisScene);
          }
        } catch (e) {
          if (_cancelled) break;
          scene.status = 'error';
          scene.errorMessage = e.toString().replaceFirst('Exception: ', '');
        }
        onSceneUpdated?.call(scene);

        // Rate-limit pacing between batch scenes:
        // - Pollinations Free Classic: 46s cooldown
        // - Cloudflare / Hugging Face: brief 2s polite pacing
        // - Local SD: 0s instant
        if (i < targets.length - 1 && !_cancelled) {
          final int waitSec = switch (usedForThisScene) {
            FreeImageProvider.pollinationsZeroAccount =>
              PollinationsImageService.kFreeClassicCooldownSec,
            FreeImageProvider.cloudflareWorkersAi => 2,
            FreeImageProvider.huggingFaceFree => 3,
            FreeImageProvider.localStableDiffusion => 0,
          };
          for (int rem = waitSec; rem > 0; rem--) {
            if (_cancelled) break;
            await _waitWhilePaused();
            if (_cancelled) break;
            final msg =
                'Scene ${i + 1} / ${targets.length} done (${usedForThisScene.shortBadge}) • Next scene in ${rem}s...';
            queueState.value = FreeImageQueueState(
              isRunning: true,
              isPaused: _paused,
              activeProviderBadge: usedForThisScene.shortBadge,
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
      queueState.value = FreeImageQueueState(
        isRunning: false,
        isPaused: false,
        activeProviderBadge: currentActive.shortBadge,
        currentSceneNumber: 0,
        totalScenes: targets.length,
        completedCount: generated,
        cooldownRemainingSec: 0,
        message: _cancelled
            ? 'Free Image Queue stopped ($generated / ${targets.length} saved).'
            : 'Completed $generated / ${targets.length} scene image(s) via ${currentActive.shortBadge}!',
      );
    }
    return generated;
  }

  // ===========================================================================
  // PROVIDER 1: CLOUDFLARE WORKERS AI (FREE TIER, NO CREDIT CARD, NO WATERMARK)
  // ===========================================================================
  static Future<String> _generateViaCloudflare({
    required FreeImageProviderSettings cfg,
    required DocumentaryScene scene,
    required String fullPrompt,
    required String rawDirPath,
    void Function(String msg)? onStatus,
  }) async {
    if (!cfg.isCloudflareConfigured) {
      throw Exception('Cloudflare Account ID or API Token is empty.');
    }
    final acct = cfg.cloudflareAccountId.trim();
    final token = cfg.cloudflareApiToken.trim();
    final model = cfg.cloudflareModel;
    final uri = Uri.parse(
      'https://api.cloudflare.com/client/v4/accounts/$acct/ai/run/$model',
    );

    final isFlux = model.contains('flux');
    final Map<String, dynamic> bodyMap = isFlux
        ? {'prompt': fullPrompt, 'steps': 4}
        : {
            'prompt': fullPrompt,
            'width': 1024,
            'height': 576,
            'num_steps': 20,
          };

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30);
    _activeClient = client;

    try {
      onStatus?.call(
        'Cloudflare Workers AI ($model): Generating Scene ${scene.paddedNum}...',
      );
      final req = await client.postUrl(uri);
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      final payload = utf8.encode(jsonEncode(bodyMap));
      req.contentLength = payload.length;
      req.add(payload);

      final res = await req.close().timeout(const Duration(seconds: 90));
      final bytes = await consolidateHttpClientResponseBytes(res);
      final contentType =
          (res.headers.contentType?.mimeType ?? '').toLowerCase();

      if (res.statusCode == 429 || res.statusCode == 402) {
        throw Exception('Cloudflare daily limit reached (HTTP ${res.statusCode})');
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final txt = utf8.decode(bytes, allowMalformed: true);
        throw Exception(
          'Cloudflare HTTP ${res.statusCode}: ${txt.length > 160 ? txt.substring(0, 160) : txt}',
        );
      }

      Uint8List imageBytes;
      final looksJson = contentType.contains('application/json') ||
          (bytes.isNotEmpty && bytes[0] == 0x7B); // '{'
      if (looksJson) {
        final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
        if (decoded is! Map) {
          throw Exception('Cloudflare returned unexpected JSON payload.');
        }
        final result = decoded['result'];
        final b64 = (result is Map ? result['image'] : decoded['image']) as String?;
        if (b64 == null || b64.trim().isEmpty) {
          throw Exception('Cloudflare JSON missing result.image base64 field.');
        }
        final cleanB64 = b64.contains(',') ? b64.split(',').last.trim() : b64.trim();
        imageBytes = base64Decode(cleanB64);
      } else {
        imageBytes = bytes;
      }

      final ext = _detectValidImageExt(imageBytes);
      if (imageBytes.length <= 5120 || ext == null) {
        throw Exception(
          'Cloudflare returned invalid image bytes (${imageBytes.length} bytes).',
        );
      }

      final outPath = p.join(
        rawDirPath,
        '${scene.paddedNum}_cloudflare_seed_${scene.seed}$ext',
      );
      await File(outPath).writeAsBytes(imageBytes, flush: true);
      scene.rawImagePath = outPath;
      scene.upscaled4kImagePath = null;
      scene.status = 'image_ready';
      scene.errorMessage = null;
      return outPath;
    } finally {
      client.close(force: true);
      if (_activeClient == client) _activeClient = null;
    }
  }

  // ===========================================================================
  // PROVIDER 2: HUGGING FACE SERVERLESS FREE TIER (FLUX.1-SCHNELL)
  // ===========================================================================
  static Future<String> _generateViaHuggingFace({
    required FreeImageProviderSettings cfg,
    required DocumentaryScene scene,
    required String fullPrompt,
    required String rawDirPath,
    void Function(String msg)? onStatus,
  }) async {
    if (!cfg.isHuggingFaceConfigured) {
      throw Exception('Hugging Face access token is empty.');
    }
    final token = cfg.huggingFaceToken.trim();
    final uri = Uri.parse(kHuggingFaceFluxEndpoint);
    final payload = utf8.encode(jsonEncode({
      'inputs': fullPrompt,
      'parameters': {
        'width': 1024,
        'height': 576,
      },
    }));

    String lastErr = 'Hugging Face request failed';
    for (int attempt = 0; attempt < 3; attempt++) {
      if (_cancelled) throw Exception('Cancelled by user.');
      await _waitWhilePaused();

      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 30);
      _activeClient = client;

      try {
        onStatus?.call(
          'Hugging Face Free (FLUX.1-schnell): Generating Scene ${scene.paddedNum}'
          '${attempt > 0 ? " (Retry #$attempt)" : ""}...',
        );
        final req = await client.postUrl(uri);
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
        req.headers.set(HttpHeaders.acceptHeader, 'image/png,image/jpeg,*/*');
        req.contentLength = payload.length;
        req.add(payload);

        final res = await req.close().timeout(const Duration(seconds: 95));
        final bytes = await consolidateHttpClientResponseBytes(res);
        client.close(force: true);
        if (_activeClient == client) _activeClient = null;

        if (res.statusCode == 200) {
          final ext = _detectValidImageExt(bytes);
          if (bytes.length > 5120 && ext != null) {
            final outPath = p.join(
              rawDirPath,
              '${scene.paddedNum}_hf_seed_${scene.seed}$ext',
            );
            await File(outPath).writeAsBytes(bytes, flush: true);
            scene.rawImagePath = outPath;
            scene.upscaled4kImagePath = null;
            scene.status = 'image_ready';
            scene.errorMessage = null;
            return outPath;
          }
          lastErr = 'Hugging Face returned invalid image data (${bytes.length} bytes).';
        } else if (res.statusCode == 503) {
          // Handle Hugging Face cold-start model loading gracefully via estimated_time
          int waitSec = 18;
          try {
            final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
            if (decoded is Map && decoded['estimated_time'] is num) {
              waitSec = (decoded['estimated_time'] as num)
                  .ceil()
                  .clamp(8, 45)
                  .toInt();
            }
          } catch (_) {}
          lastErr = 'Hugging Face model cold-start (HTTP 503)';
          if (attempt < 2) {
            for (int rem = waitSec; rem > 0; rem--) {
              if (_cancelled) throw Exception('Cancelled by user.');
              await _waitWhilePaused();
              onStatus?.call(
                'Hugging Face warming up FLUX.1-schnell — retrying in ${rem}s...',
              );
              await Future<void>.delayed(const Duration(seconds: 1));
            }
            continue;
          }
        } else if (res.statusCode == 429 || res.statusCode == 402) {
          throw Exception('Hugging Face free quota/rate limit (HTTP ${res.statusCode})');
        } else {
          final txt = utf8.decode(bytes, allowMalformed: true);
          throw Exception(
            'Hugging Face HTTP ${res.statusCode}: ${txt.length > 160 ? txt.substring(0, 160) : txt}',
          );
        }
      } catch (e) {
        client.close(force: true);
        if (_activeClient == client) _activeClient = null;
        if (_cancelled) throw Exception('Cancelled by user.');
        lastErr = e.toString().replaceFirst('Exception: ', '');
        if (lastErr.contains('429') ||
            lastErr.contains('402') ||
            lastErr.contains('401') ||
            lastErr.contains('403')) {
          rethrow;
        }
      }
    }
    throw Exception(lastErr);
  }

  // ===========================================================================
  // PROVIDER 4: LOCAL STABLE DIFFUSION / AUTOMATIC1111 / FORGE WEBUI
  // ===========================================================================
  static Future<String> _generateViaLocalSd({
    required FreeImageProviderSettings cfg,
    required DocumentaryScene scene,
    required String fullPrompt,
    required String rawDirPath,
    void Function(String msg)? onStatus,
  }) async {
    final uri = Uri.tryParse(cfg.localSdEndpoint.trim());
    if (uri == null || !uri.hasScheme) {
      throw Exception('Local Stable Diffusion endpoint URL is invalid.');
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    _activeClient = client;

    try {
      onStatus?.call(
        'Local Stable Diffusion: Rendering Scene ${scene.paddedNum} offline...',
      );
      final req = await client.postUrl(uri);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      final payload = utf8.encode(jsonEncode({
        'prompt': fullPrompt,
        'negative_prompt':
            'text, watermark, subtitles, logo, blurry, deformed, low quality',
        'width': 1024,
        'height': 576,
        'steps': 20,
        'seed': scene.seed,
      }));
      req.contentLength = payload.length;
      req.add(payload);

      final res = await req.close().timeout(const Duration(minutes: 4));
      final bytes = await consolidateHttpClientResponseBytes(res);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('Local SD WebUI HTTP ${res.statusCode}');
      }

      final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
      if (decoded is! Map ||
          decoded['images'] is! List ||
          (decoded['images'] as List).isEmpty) {
        throw Exception('Local SD WebUI response missing images[0].');
      }
      final rawB64 = '${(decoded['images'] as List).first}';
      final cleanB64 =
          rawB64.contains(',') ? rawB64.split(',').last.trim() : rawB64.trim();
      final imgBytes = base64Decode(cleanB64);
      final ext = _detectValidImageExt(imgBytes);
      if (imgBytes.length <= 5120 || ext == null) {
        throw Exception('Local SD WebUI returned invalid image bytes.');
      }

      final outPath = p.join(
        rawDirPath,
        '${scene.paddedNum}_localsd_seed_${scene.seed}$ext',
      );
      await File(outPath).writeAsBytes(imgBytes, flush: true);
      scene.rawImagePath = outPath;
      scene.upscaled4kImagePath = null;
      scene.status = 'image_ready';
      scene.errorMessage = null;
      return outPath;
    } finally {
      client.close(force: true);
      if (_activeClient == client) _activeClient = null;
    }
  }

  static Future<void> _waitWhilePaused() async {
    while (_paused && !_cancelled) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  static String? _detectValidImageExt(Uint8List bytes) {
    if (bytes.length < 12) return null;
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return '.png';
    }
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return '.jpg';
    }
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
