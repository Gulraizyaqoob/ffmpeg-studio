import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path/path.dart' as p;
import '../models/documentary_project.dart';
import 'ai_image_service.dart';
import 'ai_tools_service.dart';
import 'ffmpeg_service.dart';
import 'free_image_provider_service.dart';

/// Metadata for a live public Hugging Face Gradio Space running an open-source video model.
class OnlineVideoSpaceInfo {
  final String spaceId; // e.g. 'Lightricks/LTX-Video-Fast'
  final String hostUrl; // e.g. 'https://lightricks-ltx-video-fast.hf.space'
  final String stage; // 'RUNNING' | 'SLEEPING' | ...
  final int likes;
  final String hardware;

  const OnlineVideoSpaceInfo({
    required this.spaceId,
    required this.hostUrl,
    required this.stage,
    this.likes = 0,
    this.hardware = '',
  });
}

/// Result returned after generating a video online with a free open-source model.
class OnlineAiVideoResult {
  final String filePath;
  final String engineUsed;
  final String detailNote;
  final bool usedCinemaFallback;

  const OnlineAiVideoResult({
    required this.filePath,
    required this.engineUsed,
    required this.detailNote,
    this.usedCinemaFallback = false,
  });
}

/// Free Online Open-Source AI Video Generator (100% Cloud Execution — ZERO Local GPU/RAM Load!)
/// Supports:
/// - Hugging Face Public ZeroGPU Spaces via Auto-Introspecting Gradio REST + SSE API:
///     * LTX-Video Fast (Lightricks Open-Source)
///     * Wan 2.1 / Wan 2.2 (Alibaba Open-Source)
///     * CogVideoX-5B / 2B (Zhipu Open-Source)
///     * HunyuanVideo (Tencent Open-Source)
///     * Any Custom Public Hugging Face Space ID!
/// - Hugging Face Inference Router (with optional free HF token)
/// - Instant Online AI Cinema Motion (100% Free Multi-Provider FLUX + lightweight FFmpeg Ken Burns motion)
class OnlineAiVideoService {
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) FFmpegStudioPro/3.0 Chrome/129.0.0.0 Safari/537.36';

  static const List<({String id, String label, String subtitle})> modelOptions = [
    (
      id: 'auto',
      label: 'Auto Best Free Cloud GPU (LTX / Wan 2.1 / CogVideoX)',
      subtitle: 'Auto-picks a live free ZeroGPU open-source model online',
    ),
    (
      id: 'ltx_video',
      label: 'LTX-Video Fast (Open-Source • Online ZeroGPU)',
      subtitle: 'Fastest open-source Text-to-Video & Image-to-Video by Lightricks',
    ),
    (
      id: 'wan21',
      label: 'Wan 2.1 / 2.2 (Open-Source • Online ZeroGPU)',
      subtitle: 'SOTA cinematic open-source video model by Wan-AI / Alibaba',
    ),
    (
      id: 'cogvideox',
      label: 'CogVideoX-5B (Open-Source • Online ZeroGPU)',
      subtitle: 'Strong prompt adherence open-source T2V by Zhipu AI',
    ),
    (
      id: 'hunyuan',
      label: 'HunyuanVideo (Open-Source • Online ZeroGPU)',
      subtitle: 'High-realism open-source video model by Tencent',
    ),
    (
      id: 'hf_router',
      label: 'HF Inference Router (Free HF Token • Open-Source)',
      subtitle: 'Direct Hugging Face Inference API for Wan 2.1 / LTX-Video',
    ),
    (
      id: 'custom_space',
      label: 'Custom Hugging Face Space (owner/space-name)',
      subtitle: 'Connect to any public Gradio open-source video Space',
    ),
    (
      id: 'online_cinema',
      label: 'Instant Online AI Cinema (Free Multi-Provider FLUX + Motion)',
      subtitle:
          'Cloudflare / Hugging Face / Pollinations Free FLUX + smooth FFmpeg Ken Burns motion',
    ),
  ];

  static bool _cancelRequested = false;
  static HttpClient? _activeClient;
  static Process? _activeFfmpegProc;

  static String customSpaceId = '';
  static bool _settingsLoaded = false;

  static bool get isCancelRequested => _cancelRequested;

  static void cancelActiveGeneration() {
    _cancelRequested = true;
    FreeImageProviderService.cancelActiveTask();
    try {
      _activeClient?.close(force: true);
    } catch (_) {}
    _activeClient = null;
    try {
      _activeFfmpegProc?.kill(ProcessSignal.sigkill);
    } catch (_) {}
    _activeFfmpegProc = null;
  }

  static String _responseSnippet(String raw, {int maxLen = 150}) {
    final cleaned = raw
        .replaceAll(
            RegExp(r'<script[^>]*>[\s\S]*?</script>', caseSensitive: false), ' ')
        .replaceAll(
            RegExp(r'<style[^>]*>[\s\S]*?</style>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return '';
    if (cleaned.length <= maxLen) return cleaned;
    return '${cleaned.substring(0, maxLen)}...';
  }

  static Future<void> _cancellableDelay(
    int seconds, {
    required String label,
    void Function(String msg, double progress)? onProgress,
    double progress = 0.25,
  }) async {
    for (int rem = seconds; rem > 0; rem--) {
      if (_cancelRequested) throw Exception('Video generation cancelled.');
      onProgress?.call('$label (${rem}s)...', progress);
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    if (_cancelRequested) throw Exception('Video generation cancelled.');
  }

  static File get _settingsFile {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(appData, 'FFmpegStudioPro'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'online_ai_video_settings.json'));
  }

  static void ensureSettingsLoaded() {
    if (_settingsLoaded) return;
    _settingsLoaded = true;
    try {
      if (!_settingsFile.existsSync()) return;
      final dec = jsonDecode(_settingsFile.readAsStringSync(encoding: utf8));
      if (dec is Map) {
        customSpaceId = (dec['customSpaceId'] ?? '').toString().trim();
      }
    } catch (_) {}
  }

  static void saveSettings({String? newCustomSpaceId, String? newHfToken}) {
    if (newCustomSpaceId != null) {
      customSpaceId = newCustomSpaceId.trim();
    }
    if (newHfToken != null) {
      final cleanToken = newHfToken.trim();
      final updated = AiImageService.freeGenSettings.copyWith(
        hfToken: cleanToken,
      );
      AiImageService.saveFreeGenSettings(updated);
      // Keep FreeImageProviderService's Hugging Face token synced cleanly too
      FreeImageProviderService.loadSettings();
      if (FreeImageProviderService.settings.huggingFaceToken.trim() !=
          cleanToken) {
        FreeImageProviderService.saveSettings(
          FreeImageProviderService.settings.copyWith(
            huggingFaceToken: cleanToken,
          ),
        );
      }
    }
    try {
      _settingsFile.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'customSpaceId': customSpaceId,
        }),
        encoding: utf8,
        flush: true,
      );
    } catch (_) {}
  }

  static String get hfToken => AiImageService.freeGenSettings.hfToken.trim();

  static Future<Directory> _outputDir() async {
    final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
    return Directory(p.join(home, 'Downloads', 'ffmpeg_studio_ai_videos'))
        .create(recursive: true);
  }

  /// Converts a Hugging Face Space ID (`Owner/Space_Name`) to its public subdomain URL.
  static String spaceIdToHostUrl(String spaceId) {
    final trimmed = spaceId.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed.replaceAll(RegExp(r'/+$'), '');
    }
    final clean = trimmed
        .replaceFirst(RegExp(r'^https?://huggingface\.co/spaces/'), '')
        .replaceAll(RegExp(r'^/+|/+$'), '');
    final slug = clean
        .toLowerCase()
        .replaceAll('/', '-')
        .replaceAll('_', '-')
        .replaceAll('.', '-')
        .replaceAll(RegExp(r'[^a-z0-9-]'), '-')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    return 'https://$slug.hf.space';
  }

  /// Live-discovers currently RUNNING public Hugging Face Gradio Spaces for open-source video models!
  static Future<List<OnlineVideoSpaceInfo>> discoverRunningSpaces(
    String searchQuery, {
    int limit = 12,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = _userAgent;
    try {
      final uri = Uri.parse(
        'https://huggingface.co/api/spaces?search=${Uri.encodeQueryComponent(searchQuery)}'
        '&filter=gradio&sort=likes&direction=-1&limit=$limit&full=true',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (hfToken.isNotEmpty) {
        req.headers.set('Authorization', 'Bearer $hfToken');
      }
      final resp = await req.close().timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! List) return const [];

      final out = <OnlineVideoSpaceInfo>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final id = (item['id'] ?? '').toString().trim();
        if (id.isEmpty || !id.contains('/')) continue;
        final runtime = item['runtime'] is Map ? item['runtime'] as Map : const {};
        final stage = (runtime['stage'] ?? '').toString().toUpperCase();
        if (stage != 'RUNNING' && stage != 'RUNNING_BUILDING') continue;
        final hostRaw = (item['host'] ?? '').toString().trim();
        final host = hostRaw.startsWith('http') ? hostRaw : spaceIdToHostUrl(id);
        final hwMap = runtime['hardware'] is Map ? runtime['hardware'] as Map : const {};
        final hw = (hwMap['current'] ?? hwMap['requested'] ?? '').toString();
        out.add(OnlineVideoSpaceInfo(
          spaceId: id,
          hostUrl: host.replaceAll(RegExp(r'/+$'), ''),
          stage: stage,
          likes: (item['likes'] is num) ? (item['likes'] as num).toInt() : 0,
          hardware: hw,
        ));
      }
      return out;
    } catch (_) {
      return const [];
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  static Future<String> _prepareEnglishPrompt(String rawPrompt) async {
    final trimmed = rawPrompt.trim();
    if (trimmed.isEmpty) return 'cinematic scenic landscape, soft golden light, 4k';
    // If prompt contains Urdu/Arabic script and Gemini key is configured, translate smoothly to English
    final hasUrdu = RegExp(r'[\u0600-\u06FF\u0750-\u077F]').hasMatch(trimmed);
    if (hasUrdu && AiToolsService.geminiApiKey.trim().isNotEmpty) {
      try {
        final raw = await AiToolsService.agentGemini({
          'contents': [
            {
              'parts': [
                {
                  'text':
                      'Translate this video generation prompt into a concise, vivid English cinematic video prompt (1-2 sentences, output ONLY the English prompt text): $trimmed'
                }
              ]
            }
          ],
          'generationConfig': {'temperature': 0.2},
        });
        final clean = raw.trim().replaceAll(RegExp(r'^["`]+|["`]+$'), '').trim();
        if (clean.length >= 6) return clean;
      } catch (_) {}
    }
    return trimmed;
  }

  /// Main entry point: generates an MP4 video ONLINE using free open-source cloud models!
  static Future<OnlineAiVideoResult> generateVideo({
    required String prompt,
    String modelId = 'auto',
    String aspectRatio = '16:9', // '16:9' | '9:16' | '1:1'
    int durationSec = 5, // 3 | 5 | 8
    String negativePrompt = 'blurry, distorted, low quality, watermark, text artifacts',
    String? referenceImagePath,
    String? overrideSpaceId,
    String cameraMotion = 'zoom_in', // used for Instant Online AI Cinema
    bool allowCinemaFallback = true,
    void Function(String msg, double progress)? onProgress,
  }) async {
    ensureSettingsLoaded();
    _cancelRequested = false;

    onProgress?.call('Preparing prompt for online open-source video model...', 0.04);
    final engPrompt = await _prepareEnglishPrompt(prompt);
    if (_cancelRequested) throw Exception('Video generation cancelled.');

    final dims = _resolveDims(aspectRatio);

    // Direct Instant Online AI Cinema mode (guaranteed zero-queue cloud AI + FFmpeg motion)
    if (modelId == 'online_cinema') {
      return _generateOnlineCinemaMotionClip(
        prompt: engPrompt,
        aspectRatio: aspectRatio,
        durationSec: durationSec,
        cameraMotion: cameraMotion,
        referenceImagePath: referenceImagePath,
        usedAsFallback: false,
        onProgress: onProgress,
      );
    }

    // Direct HF Inference Router mode
    if (modelId == 'hf_router') {
      try {
        return await _generateViaHfInferenceRouter(
          prompt: engPrompt,
          onProgress: onProgress,
        );
      } catch (e) {
        if (_cancelRequested || !allowCinemaFallback) rethrow;
        onProgress?.call(
          'HF Inference busy ($e) — switching to Online AI Cinema...',
          0.35,
        );
        return _generateOnlineCinemaMotionClip(
          prompt: engPrompt,
          aspectRatio: aspectRatio,
          durationSec: durationSec,
          cameraMotion: cameraMotion,
          referenceImagePath: referenceImagePath,
          usedAsFallback: true,
          fallbackReason: '$e',
          onProgress: onProgress,
        );
      }
    }

    // Build ordered candidate list of online Hugging Face Spaces (curated + dynamically discovered RUNNING spaces!)
    final candidateSpaces = <String>[];
    if (overrideSpaceId != null && overrideSpaceId.trim().isNotEmpty) {
      candidateSpaces.add(overrideSpaceId.trim());
    }
    if (modelId == 'custom_space') {
      if (customSpaceId.trim().isEmpty && candidateSpaces.isEmpty) {
        throw Exception('Please enter a Hugging Face Space ID (e.g. Lightricks/LTX-Video-Fast).');
      }
      if (customSpaceId.trim().isNotEmpty) {
        candidateSpaces.add(customSpaceId.trim());
      }
    } else {
      final knownByModel = <String, List<String>>{
        'ltx_video': [
          'Lightricks/ltx-video-distilled',
          'Lightricks/LTX-Video-Fast',
          'Lightricks/LTX-Video',
        ],
        'wan21': [
          'Wan-AI/Wan2.1',
          'Wan-AI/Wan2.2-5B',
          'akhaliq/Wan2.1',
        ],
        'cogvideox': [
          'zai-org/CogVideoX-5B-Space',
          'THUDM/CogVideoX-5B-Space',
          'THUDM/CogVideoX-2B-Space',
        ],
        'hunyuan': [
          'tencent/HunyuanVideo',
          'Kijai/HunyuanVideo',
        ],
      };

      final searchQueries = <String>[];
      if (modelId == 'auto') {
        candidateSpaces.addAll(knownByModel['ltx_video']!);
        candidateSpaces.addAll(knownByModel['wan21']!);
        candidateSpaces.addAll(knownByModel['cogvideox']!);
        searchQueries.addAll(['LTX-Video', 'Wan2.1', 'CogVideoX']);
      } else {
        candidateSpaces.addAll(knownByModel[modelId] ?? const []);
        searchQueries.add(switch (modelId) {
          'ltx_video' => 'LTX-Video',
          'wan21' => 'Wan2.1',
          'cogvideox' => 'CogVideoX',
          'hunyuan' => 'HunyuanVideo',
          _ => modelId,
        });
      }

      onProgress?.call('Scanning live free ZeroGPU open-source Spaces...', 0.10);
      final discovered = <OnlineVideoSpaceInfo>[];
      for (final sq in searchQueries.take(2)) {
        if (_cancelRequested) throw Exception('Video generation cancelled.');
        final found = await discoverRunningSpaces(sq, limit: 8);
        discovered.addAll(found);
      }

      // Prioritize live RUNNING spaces first!
      final prioritized = <String>[];
      final seen = <String>{};
      for (final d in discovered) {
        if (seen.add(d.spaceId.toLowerCase())) {
          prioritized.add(d.spaceId);
        }
      }
      for (final c in candidateSpaces) {
        if (seen.add(c.toLowerCase())) {
          prioritized.add(c);
        }
      }
      candidateSpaces
        ..clear()
        ..addAll(prioritized.take(6));
    }

    final errors = <String>[];

    // Try each live Gradio Space via auto-introspecting `/gradio_api/info` + SSE!
    for (int i = 0; i < candidateSpaces.length; i++) {
      if (_cancelRequested) throw Exception('Video generation cancelled.');
      final spaceId = candidateSpaces[i];
      final hostUrl = spaceIdToHostUrl(spaceId);
      final baseProg = 0.14 + (i / math.max(1, candidateSpaces.length)) * 0.45;
      onProgress?.call(
        'Connecting to online open-source Space ($spaceId)...',
        baseProg.clamp(0.14, 0.70).toDouble(),
      );
      try {
        final mp4Path = await _runGradioVideoSpace(
          spaceId: spaceId,
          hostUrl: hostUrl,
          prompt: engPrompt,
          negativePrompt: negativePrompt,
          width: dims.w,
          height: dims.h,
          durationSec: durationSec,
          referenceImagePath: referenceImagePath,
          onProgress: (m, pFrac) {
            onProgress?.call(
              m,
              (baseProg + pFrac * 0.40).clamp(0.15, 0.96).toDouble(),
            );
          },
        );
        onProgress?.call('AI Video generated online via $spaceId!', 1.0);
        return OnlineAiVideoResult(
          filePath: mp4Path,
          engineUsed: spaceId,
          detailNote: 'Generated online on free open-source Space: $spaceId',
        );
      } catch (e) {
        if (_cancelRequested) rethrow;
        final errText = e.toString().replaceFirst('Exception: ', '');
        final entry = errText.startsWith(spaceId) ? errText : '$spaceId: $errText';
        errors.add(entry);
        if (i < candidateSpaces.length - 1) {
          onProgress?.call(
            'Skipping $spaceId (${_responseSnippet(errText, maxLen: 90)}) — trying next healthy Space...',
            baseProg.clamp(0.14, 0.72).toDouble(),
          );
        }
      }
    }

    // If user has a free HF token and model is auto, also try HF Inference Router!
    if (modelId == 'auto' && hfToken.isNotEmpty && !_cancelRequested) {
      try {
        onProgress?.call('Trying Hugging Face Inference Router (Free Token)...', 0.65);
        return await _generateViaHfInferenceRouter(
          prompt: engPrompt,
          onProgress: onProgress,
        );
      } catch (e) {
        if (_cancelRequested) rethrow;
        errors.add(e.toString().replaceFirst('Exception: ', ''));
      }
    }

    // Graceful Online AI Cinema fallback if public ZeroGPU queues are temporarily unavailable
    if (allowCinemaFallback && !_cancelRequested) {
      onProgress?.call(
        'ZeroGPU Spaces unavailable — switching to Free Multi-Provider AI Cinema + FFmpeg Motion...',
        0.55,
      );
      return _generateOnlineCinemaMotionClip(
        prompt: engPrompt,
        aspectRatio: aspectRatio,
        durationSec: durationSec,
        cameraMotion: cameraMotion,
        referenceImagePath: referenceImagePath,
        usedAsFallback: true,
        fallbackReason: errors.isNotEmpty
            ? errors.take(2).join(' | ')
            : 'Public cloud GPUs busy',
        onProgress: onProgress,
      );
    }

    throw Exception(
      'All online free GPU Spaces failed or are currently paused/busy.\n'
      'Tip: Enable "Instant Cinema fallback if GPU busy" to fall back automatically to Cloudflare / Hugging Face / Pollinations Free + FFmpeg Motion.\n'
      'Details: ${errors.take(4).join(" | ")}',
    );
  }

  static ({int w, int h}) _resolveDims(String ratio) {
    switch (ratio) {
      case '9:16':
        return (w: 512, h: 768);
      case '1:1':
        return (w: 576, h: 576);
      case '16:9':
      default:
        return (w: 768, h: 512);
    }
  }

  // ===========================================================================
  // AUTO-INTROSPECTING GRADIO REST + SSE CLIENT (Works across Gradio 4 & 5!)
  // ===========================================================================
  static Future<String> _runGradioVideoSpace({
    required String spaceId,
    required String hostUrl,
    required String prompt,
    required String negativePrompt,
    required int width,
    required int height,
    required int durationSec,
    String? referenceImagePath,
    void Function(String msg, double progress)? onProgress,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent = _userAgent;
    _activeClient = client;

    try {
      // 1. Discover Gradio API schema via /gradio_api/info (Gradio 5) or /info (Gradio 4)
      // Gracefully retry once on HTTP 503 (cold-start / paused Space) and capture exact diagnostics.
      String apiPrefix = '/gradio_api';
      Map<String, dynamic>? infoJson;
      String lastProbeError = 'no response';
      for (final candidate in const [
        (prefix: '/gradio_api', path: '/gradio_api/info'),
        (prefix: '', path: '/info'),
      ]) {
        if (_cancelRequested) throw Exception('Cancelled');
        bool skipToNextPath = false;
        for (int attempt = 0; attempt < 2; attempt++) {
          if (_cancelRequested) throw Exception('Cancelled');
          try {
            final req = await client.getUrl(Uri.parse('$hostUrl${candidate.path}'));
            req.headers.set(HttpHeaders.acceptHeader, 'application/json');
            if (hfToken.isNotEmpty) {
              req.headers.set('Authorization', 'Bearer $hfToken');
            }
            final resp = await req.close().timeout(const Duration(seconds: 12));
            final raw = await resp
                .transform(const Utf8Decoder(allowMalformed: true))
                .join();
            if (resp.statusCode == 200) {
              final dec = jsonDecode(raw);
              if (dec is Map) {
                infoJson = Map<String, dynamic>.from(dec);
                apiPrefix = candidate.prefix;
                break;
              }
              lastProbeError = 'HTTP 200 non-JSON schema at ${candidate.path}';
              break;
            }
            final snippet = _responseSnippet(raw);
            lastProbeError =
                'HTTP ${resp.statusCode} at ${candidate.path}${snippet.isNotEmpty ? " ($snippet)" : ""}';
            if (resp.statusCode == 503 && attempt == 0) {
              await _cancellableDelay(
                6,
                label:
                    '$spaceId returned HTTP 503 (paused/cold-start) — retrying once in',
                onProgress: onProgress,
                progress: 0.12,
              );
              continue;
            }
            if (resp.statusCode == 503) {
              // Still 503 after retry — Space itself is sleeping/overloaded; abort Space immediately
              throw Exception('$spaceId returned $lastProbeError');
            }
            if (resp.statusCode == 404) {
              skipToNextPath = true;
            }
            break;
          } catch (e) {
            if (_cancelRequested) rethrow;
            if (e.toString().contains('$spaceId returned HTTP 503')) rethrow;
            lastProbeError =
                '${candidate.path}: ${e.toString().replaceFirst("Exception: ", "")}';
            break;
          }
        }
        if (infoJson != null) break;
        if (!skipToNextPath && lastProbeError.contains('HTTP 503')) break;
      }

      if (infoJson == null) {
        throw Exception('$spaceId Gradio API unavailable ($lastProbeError)');
      }

      // 2. Find the best text-to-video / image-to-video endpoint in named_endpoints
      final named = infoJson['named_endpoints'];
      if (named is! Map || named.isEmpty) {
        throw Exception('No public endpoints exposed on $spaceId');
      }

      String? chosenEndpoint;
      List<dynamic> chosenParams = const [];
      int bestScore = -999;

      named.forEach((epNameObj, epDefObj) {
        if (epDefObj is! Map) return;
        final epName = epNameObj.toString();
        final params = (epDefObj['parameters'] as List?) ?? const [];
        final returns = (epDefObj['returns'] as List?) ?? const [];
        if (params.isEmpty || returns.isEmpty) return;

        bool returnsVideo = false;
        for (final r in returns) {
          if (r is! Map) continue;
          final comp = (r['component'] ?? '').toString().toLowerCase();
          final type = (r['python_type']?['type'] ?? '').toString().toLowerCase();
          if (comp.contains('video') || type.contains('video') || comp == 'file') {
            returnsVideo = true;
            break;
          }
        }
        if (!returnsVideo) return;

        int score = 10;
        final lowEp = epName.toLowerCase();
        if (lowEp.contains('generate') || lowEp.contains('video') || lowEp.contains('t2v') || lowEp.contains('predict')) {
          score += 20;
        }
        if (lowEp.contains('upscale') || lowEp.contains('enhance') || lowEp.contains('caption')) {
          score -= 30;
        }
        bool hasPromptParam = false;
        bool hasImageParam = false;
        for (final pm in params) {
          if (pm is! Map) continue;
          final pName = (pm['parameter_name'] ?? pm['label'] ?? '').toString().toLowerCase();
          final comp = (pm['component'] ?? '').toString().toLowerCase();
          if (pName.contains('prompt') || comp == 'textbox') hasPromptParam = true;
          if (comp == 'image') hasImageParam = true;
        }
        if (hasPromptParam) score += 25;
        if (referenceImagePath != null && referenceImagePath.isNotEmpty) {
          if (hasImageParam) score += 15;
        } else if (hasImageParam && !lowEp.contains('t2v')) {
          score -= 8; // prefer pure T2V endpoint when no input image given
        }

        if (score > bestScore) {
          bestScore = score;
          chosenEndpoint = epName;
          chosenParams = params;
        }
      });

      if (chosenEndpoint == null) {
        throw Exception('No video generation endpoint found on $spaceId');
      }

      // Optional: upload reference image if provided and endpoint accepts an Image
      Map<String, dynamic>? uploadedFileObj;
      if (referenceImagePath != null &&
          referenceImagePath.isNotEmpty &&
          File(referenceImagePath).existsSync()) {
        final needsImg = chosenParams.any(
          (pm) => pm is Map && (pm['component'] ?? '').toString().toLowerCase() == 'image',
        );
        if (needsImg) {
          onProgress?.call('Uploading reference image to $spaceId...', 0.15);
          uploadedFileObj = await _uploadFileToGradio(
            client,
            hostUrl,
            apiPrefix,
            referenceImagePath,
          );
        }
      }

      // 3. Dynamically construct exact input data array matching the Space's schema!
      final dataArgs = <dynamic>[];
      bool promptPlaced = false;
      for (final pm in chosenParams) {
        if (pm is! Map) {
          dataArgs.add(null);
          continue;
        }
        final pName = (pm['parameter_name'] ?? '').toString().toLowerCase();
        final label = (pm['label'] ?? '').toString().toLowerCase();
        final comp = (pm['component'] ?? '').toString().toLowerCase();
        final hasDefault = pm['parameter_has_default'] == true;
        final defVal = pm['parameter_default'];

        if ((pName.contains('neg') || label.contains('negative')) &&
            (comp == 'textbox' || defVal is String)) {
          dataArgs.add(negativePrompt);
        } else if (!promptPlaced &&
            (pName.contains('prompt') ||
                label.contains('prompt') ||
                comp == 'textbox')) {
          dataArgs.add(prompt);
          promptPlaced = true;
        } else if (comp == 'image') {
          dataArgs.add(uploadedFileObj);
        } else if (pName == 'width' || label == 'width') {
          dataArgs.add(hasDefault && defVal is num ? defVal : width);
        } else if (pName == 'height' || label == 'height') {
          dataArgs.add(hasDefault && defVal is num ? defVal : height);
        } else if (pName.contains('duration') || label.contains('duration')) {
          dataArgs.add(durationSec.clamp(2, 6));
        } else if (hasDefault) {
          dataArgs.add(defVal);
        } else if (comp == 'slider' || comp == 'number') {
          dataArgs.add(0);
        } else if (comp == 'checkbox') {
          dataArgs.add(false);
        } else {
          dataArgs.add(null);
        }
      }

      // 4. POST /gradio_api/call/<fn> to queue cloud GPU generation (with 1x HTTP 503 cold-start retry)
      final fnName = chosenEndpoint!.replaceFirst(RegExp(r'^/+'), '');
      final callUrl = '$hostUrl$apiPrefix/call/$fnName';
      onProgress?.call('Submitting job to $spaceId cloud GPU...', 0.25);

      String postBody = '';
      int postStatus = 0;
      for (int attempt = 0; attempt < 2; attempt++) {
        if (_cancelRequested) throw Exception('Cancelled');
        final postReq = await client.postUrl(Uri.parse(callUrl));
        postReq.headers.contentType = ContentType.json;
        if (hfToken.isNotEmpty) {
          postReq.headers.set('Authorization', 'Bearer $hfToken');
        }
        postReq.write(jsonEncode({'data': dataArgs}));
        final postResp = await postReq.close().timeout(const Duration(seconds: 25));
        postStatus = postResp.statusCode;
        postBody = await postResp
            .transform(const Utf8Decoder(allowMalformed: true))
            .join();
        if (postStatus == 200) break;
        if (postStatus == 503 && attempt == 0) {
          final snippet = _responseSnippet(postBody);
          await _cancellableDelay(
            6,
            label:
                '$spaceId ($fnName) queue returned HTTP 503${snippet.isNotEmpty ? " ($snippet)" : ""} — retrying once in',
            onProgress: onProgress,
            progress: 0.28,
          );
          continue;
        }
        break;
      }
      if (postStatus != 200) {
        final snippet = _responseSnippet(postBody);
        throw Exception(
          '$spaceId ($fnName) queue rejected (HTTP $postStatus'
          '${snippet.isNotEmpty ? ": $snippet" : ""})',
        );
      }
      final postJson = jsonDecode(postBody);
      final eventId = (postJson is Map ? postJson['event_id'] : null)?.toString();
      if (eventId == null || eventId.isEmpty) {
        throw Exception(
          '$spaceId ($fnName) returned no event_id (${_responseSnippet(postBody)})',
        );
      }

      // 5. Stream SSE events until `event: complete` (or `event: error`), with 1x HTTP 503 retry
      onProgress?.call('Generating AI video on $spaceId cloud GPU...', 0.40);
      HttpClientResponse? sseResp;
      for (int attempt = 0; attempt < 2; attempt++) {
        if (_cancelRequested) throw Exception('Cancelled');
        final sseReq = await client.getUrl(Uri.parse('$callUrl/$eventId'));
        sseReq.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
        if (hfToken.isNotEmpty) {
          sseReq.headers.set('Authorization', 'Bearer $hfToken');
        }
        final resp = await sseReq.close().timeout(const Duration(seconds: 30));
        if (resp.statusCode == 200) {
          sseResp = resp;
          break;
        }
        final errBody = await resp
            .transform(const Utf8Decoder(allowMalformed: true))
            .join();
        final snippet = _responseSnippet(errBody);
        if (resp.statusCode == 503 && attempt == 0) {
          await _cancellableDelay(
            6,
            label:
                '$spaceId ($fnName) SSE returned HTTP 503${snippet.isNotEmpty ? " ($snippet)" : ""} — retrying once in',
            onProgress: onProgress,
            progress: 0.40,
          );
          continue;
        }
        throw Exception(
          '$spaceId ($fnName) SSE stream error (HTTP ${resp.statusCode}'
          '${snippet.isNotEmpty ? ": $snippet" : ""})',
        );
      }
      if (sseResp == null) {
        throw Exception('$spaceId ($fnName) SSE stream failed to open');
      }

      String currentEvent = '';
      dynamic completePayload;
      String? errorPayload;
      int ticks = 0;

      await for (final line in sseResp
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(const Duration(seconds: 150))) {
        if (_cancelRequested) throw Exception('Cancelled');
        if (line.startsWith('event:')) {
          currentEvent = line.substring(6).trim().toLowerCase();
        } else if (line.startsWith('data:')) {
          final dataStr = line.substring(5).trim();
          if (currentEvent == 'complete') {
            try {
              completePayload = jsonDecode(dataStr);
            } catch (_) {}
            break;
          } else if (currentEvent == 'error') {
            errorPayload = dataStr;
            break;
          } else {
            ticks++;
            onProgress?.call(
              'Rendering neural video frames on $spaceId (${ticks}s)...',
              (0.42 + (ticks / 80.0).clamp(0.0, 0.44).toDouble()),
            );
          }
        }
      }

      if (errorPayload != null) {
        throw Exception('$spaceId error: ${_responseSnippet(errorPayload)}');
      }
      if (completePayload == null) {
        throw Exception('$spaceId finished without returning a video payload');
      }

      // 6. Extract output video URL from Gradio completion payload
      final videoUrl = _extractGradioVideoUrl(completePayload, hostUrl, apiPrefix);
      if (videoUrl == null || videoUrl.isEmpty) {
        throw Exception('Could not locate output MP4 URL in Space response');
      }

      onProgress?.call('Downloading generated AI video...', 0.90);
      return await _downloadVideoBytes(
        client,
        videoUrl,
        prefix: 'ai_${spaceId.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_')}',
      );
    } finally {
      if (_activeClient == client) _activeClient = null;
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  static Future<Map<String, dynamic>?> _uploadFileToGradio(
    HttpClient client,
    String hostUrl,
    String apiPrefix,
    String filePath,
  ) async {
    try {
      final bytes = await File(filePath).readAsBytes();
      final fname = p.basename(filePath);
      final boundary = '----FFmpegStudioBoundary${DateTime.now().millisecondsSinceEpoch}';
      final req = await client.postUrl(Uri.parse('$hostUrl$apiPrefix/upload'));
      req.headers.set(
        HttpHeaders.contentTypeHeader,
        'multipart/form-data; boundary=$boundary',
      );
      if (hfToken.isNotEmpty) {
        req.headers.set('Authorization', 'Bearer $hfToken');
      }
      req.add(utf8.encode(
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="files"; filename="$fname"\r\n'
        'Content-Type: application/octet-stream\r\n\r\n',
      ));
      req.add(bytes);
      req.add(utf8.encode('\r\n--$boundary--\r\n'));
      final resp = await req.close().timeout(const Duration(seconds: 25));
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return null;
      }
      final body = await resp.transform(utf8.decoder).join();
      final dec = jsonDecode(body);
      if (dec is List && dec.isNotEmpty) {
        final serverPath = dec.first.toString();
        return {
          'path': serverPath,
          'url': '$hostUrl$apiPrefix/file=$serverPath',
          'orig_name': fname,
          'meta': {'_type': 'gradio.FileData'},
        };
      }
    } catch (_) {}
    return null;
  }

  static String? _extractGradioVideoUrl(
    dynamic payload,
    String hostUrl,
    String apiPrefix,
  ) {
    String? scan(dynamic node) {
      if (node == null) return null;
      if (node is String) {
        final s = node.trim();
        if (s.startsWith('http') &&
            (s.toLowerCase().contains('.mp4') ||
                s.toLowerCase().contains('.webm') ||
                s.contains('/file='))) {
          return s;
        }
        if ((s.endsWith('.mp4') || s.endsWith('.webm')) && s.startsWith('/')) {
          return '$hostUrl$apiPrefix/file=$s';
        }
        return null;
      }
      if (node is Map) {
        if (node['video'] != null) {
          final v = scan(node['video']);
          if (v != null) return v;
        }
        final u = (node['url'] ?? '').toString().trim();
        if (u.startsWith('http')) return u;
        final pathStr = (node['path'] ?? '').toString().trim();
        if (pathStr.isNotEmpty &&
            (pathStr.toLowerCase().endsWith('.mp4') ||
                pathStr.toLowerCase().endsWith('.webm'))) {
          return '$hostUrl$apiPrefix/file=$pathStr';
        }
        for (final val in node.values) {
          final hit = scan(val);
          if (hit != null) return hit;
        }
      }
      if (node is List) {
        for (final item in node) {
          final hit = scan(item);
          if (hit != null) return hit;
        }
      }
      return null;
    }

    return scan(payload);
  }

  // ===========================================================================
  // HUGGING FACE INFERENCE ROUTER (Direct Open-Source Text-to-Video REST API)
  // ===========================================================================
  static Future<OnlineAiVideoResult> _generateViaHfInferenceRouter({
    required String prompt,
    void Function(String msg, double progress)? onProgress,
  }) async {
    if (hfToken.isEmpty) {
      throw Exception(
        'Add a free Hugging Face token (huggingface.co/settings/tokens) to use HF Inference Router.',
      );
    }

    const models = [
      'Wan-AI/Wan2.1-T2V-14B',
      'Wan-AI/Wan2.1-T2V-1.3B',
      'Lightricks/LTX-Video',
      'THUDM/CogVideoX-5b',
    ];

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..userAgent = _userAgent;
    _activeClient = client;

    try {
      final modelErrors = <String>[];
      for (int i = 0; i < models.length; i++) {
        if (_cancelRequested) throw Exception('Cancelled');
        final m = models[i];
        final baseProg = (0.25 + i * 0.15).clamp(0.25, 0.85).toDouble();
        onProgress?.call('Generating online via HF $m...', baseProg);
        for (int attempt = 0; attempt < 2; attempt++) {
          if (_cancelRequested) throw Exception('Cancelled');
          try {
            final uri = Uri.parse(
              'https://router.huggingface.co/hf-inference/models/$m',
            );
            final req = await client.postUrl(uri);
            req.headers.set('Authorization', 'Bearer $hfToken');
            req.headers.contentType = ContentType.json;
            req.write(jsonEncode({'inputs': prompt}));
            final resp = await req.close().timeout(const Duration(seconds: 120));
            final bytes = await resp.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
            final mime = (resp.headers.contentType?.mimeType ?? '').toLowerCase();
            if (resp.statusCode == 200 &&
                bytes.length > 15000 &&
                !mime.contains('json') &&
                !mime.contains('html')) {
              final dir = await _outputDir();
              final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
              final outPath =
                  p.join(dir.path, 'ai_hf_${m.split('/').last}_$stamp.mp4');
              await File(outPath).writeAsBytes(bytes, flush: true);
              onProgress?.call('AI Video generated via $m!', 1.0);
              return OnlineAiVideoResult(
                filePath: outPath,
                engineUsed: m,
                detailNote: 'Generated online via Hugging Face Inference ($m)',
              );
            }
            final bodyStr = utf8.decode(
              bytes.length > 1024 ? bytes.sublist(0, 1024) : bytes,
              allowMalformed: true,
            );
            final snippet = _responseSnippet(bodyStr);
            if (resp.statusCode == 503 && attempt == 0) {
              int waitSec = 8;
              try {
                final dec = jsonDecode(bodyStr);
                if (dec is Map && dec['estimated_time'] is num) {
                  waitSec = (dec['estimated_time'] as num)
                      .ceil()
                      .clamp(6, 20)
                      .toInt();
                }
              } catch (_) {}
              await _cancellableDelay(
                waitSec,
                label: 'HF Router $m returned HTTP 503 (cold-start) — retrying once in',
                onProgress: onProgress,
                progress: baseProg,
              );
              continue;
            }
            modelErrors.add(
              'HF Router $m HTTP ${resp.statusCode}'
              '${snippet.isNotEmpty ? ": $snippet" : ""}',
            );
            break;
          } catch (e) {
            if (_cancelRequested) rethrow;
            modelErrors.add(
              'HF Router $m: ${e.toString().replaceFirst("Exception: ", "")}',
            );
            break;
          }
        }
      }
      throw Exception(
        'HF Inference Router models unavailable (${modelErrors.join(" | ")})',
      );
    } finally {
      if (_activeClient == client) _activeClient = null;
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  // ===========================================================================
  // INSTANT ONLINE AI CINEMA MOTION
  // Powered by FreeImageProviderService (Cloudflare -> Hugging Face -> Pollinations Free
  // with 46s rate-limit & 503/429 backoff -> Local SD) + Smooth Local FFmpeg Ken Burns Motion
  // ===========================================================================
  static Future<OnlineAiVideoResult> _generateOnlineCinemaMotionClip({
    required String prompt,
    required String aspectRatio,
    required int durationSec,
    required String cameraMotion,
    String? referenceImagePath,
    required bool usedAsFallback,
    String fallbackReason = '',
    void Function(String msg, double progress)? onProgress,
  }) async {
    final bool isPortrait = aspectRatio == '9:16';
    final bool isSquare = aspectRatio == '1:1';
    final int outW = isPortrait ? 1080 : (isSquare ? 1080 : 1920);
    final int outH = isPortrait ? 1920 : (isSquare ? 1080 : 1080);

    String sceneImagePath;
    FreeImageProvider? usedImageProvider;

    if (referenceImagePath != null &&
        referenceImagePath.isNotEmpty &&
        File(referenceImagePath).existsSync()) {
      sceneImagePath = referenceImagePath;
      onProgress?.call(
        'Animating your reference photo with smooth FFmpeg Ken Burns motion...',
        0.45,
      );
    } else {
      FreeImageProviderService.loadSettings();
      // If user configured an HF token in Online AI Video, share it with FreeImageProviderService too
      if (hfToken.isNotEmpty &&
          FreeImageProviderService.settings.huggingFaceToken.trim().isEmpty) {
        FreeImageProviderService.saveSettings(
          FreeImageProviderService.settings.copyWith(huggingFaceToken: hfToken),
        );
      }

      final activeChain = FreeImageProviderService.resolveFallbackChain(
        FreeImageProviderService.settings,
      );
      final chainSummary = activeChain.map((e) => e.shortBadge).join(' -> ');
      onProgress?.call(
        'Generating AI cinema scene via Free Image Engine ($chainSummary)...',
        0.25,
      );

      final seed = DateTime.now().millisecondsSinceEpoch % 999999;
      final durDouble = durationSec.clamp(3, 15).toDouble();
      final tempProject = DocumentaryProject(
        id: 'online_cinema_clips',
        topic: prompt,
        lockedVisualStyle:
            'Cinematic film still, ultra detailed, dramatic lighting, photorealistic 8k, '
            'shallow depth of field, no text, no subtitles, no watermarks.',
      );
      final tempScene = DocumentaryScene(
        sceneNumber: 1,
        timestamp: '00:00 - 00:${durDouble.round().toString().padLeft(2, "0")}',
        startSec: 0.0,
        endSec: durDouble,
        narrationLine: prompt,
        visualPlan: prompt,
        imagePrompt: prompt,
        motionPreset: DocumentaryMotionPreset.slowZoomIn,
        seed: seed,
      );

      try {
        final generated = await FreeImageProviderService.generateSingleSceneImage(
          project: tempProject,
          scene: tempScene,
          onStatus: (msg) {
            onProgress?.call(msg, 0.42);
          },
        );
        sceneImagePath = generated.imagePath;
        usedImageProvider = generated.usedProvider;
      } catch (e) {
        if (_cancelRequested) throw Exception('Video generation cancelled.');
        final cleanErr = e.toString().replaceFirst('Exception: ', '');
        throw Exception(
          'Online AI Cinema image generation failed across free providers ($chainSummary): $cleanErr',
        );
      }
    }

    if (_cancelRequested) throw Exception('Cancelled');

    final providerLabel = usedImageProvider?.shortBadge ?? 'REFERENCE IMAGE';
    onProgress?.call(
      'Scene ready ($providerLabel) — rendering smooth 30fps FFmpeg Ken Burns MP4...',
      0.72,
    );
    final dir = await _outputDir();
    final safeSlug = prompt
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final shortSlug = safeSlug.isEmpty
        ? 'scene'
        : safeSlug.substring(0, safeSlug.length > 26 ? 26 : safeSlug.length);
    final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
    final outPath = p.join(dir.path, 'ai_cinema_${shortSlug}_$stamp.mp4');

    final dur = durationSec.clamp(3, 15).toInt();
    final frames = dur * 30;
    final String zpExpr;
    switch (cameraMotion) {
      case 'zoom_out':
        zpExpr =
            "zoompan=z='1.18-0.18*(on/$frames)':x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':d=$frames:s=${outW}x$outH:fps=30";
        break;
      case 'pan_left':
        zpExpr =
            "zoompan=z='1.14':x='(iw-iw/zoom)*(1-on/$frames)':y='ih/2-(ih/zoom/2)':d=$frames:s=${outW}x$outH:fps=30";
        break;
      case 'pan_right':
        zpExpr =
            "zoompan=z='1.14':x='(iw-iw/zoom)*(on/$frames)':y='ih/2-(ih/zoom/2)':d=$frames:s=${outW}x$outH:fps=30";
        break;
      case 'drone_rise':
        zpExpr =
            "zoompan=z='1.12+0.06*(on/$frames)':x='iw/2-(iw/zoom/2)':y='(ih-ih/zoom)*(1-on/$frames)':d=$frames:s=${outW}x$outH:fps=30";
        break;
      case 'zoom_in':
      default:
        zpExpr =
            "zoompan=z='1.0+0.18*(on/$frames)':x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':d=$frames:s=${outW}x$outH:fps=30";
        break;
    }

    final bool shouldCropWatermark =
        usedImageProvider == FreeImageProvider.pollinationsZeroAccount &&
            FreeImageProviderService.isPollinationsFreeImage(sceneImagePath) &&
            FreeImageProviderService.settings.autoCropPollinationsWatermark;
    final cropPrefix = shouldCropWatermark
        ? 'crop=floor(iw*0.95/2)*2:floor(ih*0.95/2)*2:0:0,'
        : '';

    final vf =
        '${cropPrefix}scale=${outW * 2}:${outH * 2}:force_original_aspect_ratio=increase:flags=lanczos,'
        'crop=${outW * 2}:${outH * 2},$zpExpr,format=yuv420p';

    final proc = await Process.start(FFmpegService.ffmpegPath, [
      '-y',
      '-loop',
      '1',
      '-i',
      sceneImagePath,
      '-vf',
      vf,
      '-t',
      '$dur',
      '-c:v',
      'libx264',
      '-preset',
      'fast',
      '-crf',
      '20',
      '-pix_fmt',
      'yuv420p',
      '-movflags',
      '+faststart',
      outPath,
    ]);
    _activeFfmpegProc = proc;
    final errBuf = StringBuffer();
    proc.stderr.transform(const Utf8Decoder(allowMalformed: true)).listen(errBuf.write);
    final code = await proc.exitCode;
    if (_activeFfmpegProc == proc) _activeFfmpegProc = null;

    if (_cancelRequested) throw Exception('Cancelled');
    if (code != 0 || !File(outPath).existsSync()) {
      throw Exception(
        'FFmpeg Cinema render failed: ${_responseSnippet(errBuf.toString(), maxLen: 220)}',
      );
    }

    onProgress?.call('Online AI Cinema video ready ($providerLabel)!', 1.0);
    return OnlineAiVideoResult(
      filePath: outPath,
      engineUsed: 'Online AI Cinema ($providerLabel + FFmpeg Motion)',
      detailNote: usedAsFallback
          ? 'ZeroGPU Spaces were unavailable ($fallbackReason) — generated via Free $providerLabel + smooth 30fps FFmpeg Ken Burns motion!'
          : 'Generated via Free $providerLabel + smooth 30fps FFmpeg Ken Burns motion',
      usedCinemaFallback: usedAsFallback,
    );
  }

  static Future<String> _downloadVideoBytes(
    HttpClient client,
    String url, {
    required String prefix,
  }) async {
    final dir = await _outputDir();
    var uri = Uri.parse(url.trim());
    HttpClientResponse? res;
    for (int hop = 0; hop < 5; hop++) {
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      if (hfToken.isNotEmpty && uri.host.contains('hf.space')) {
        req.headers.set('Authorization', 'Bearer $hfToken');
      }
      req.followRedirects = false;
      res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode == 301 ||
          res.statusCode == 302 ||
          res.statusCode == 303 ||
          res.statusCode == 307 ||
          res.statusCode == 308) {
        final loc = res.headers.value(HttpHeaders.locationHeader);
        await res.drain<void>();
        if (loc != null && loc.isNotEmpty) {
          uri = uri.resolve(loc);
          continue;
        }
      }
      break;
    }
    if (res == null || res.statusCode != 200) {
      String snippet = '';
      if (res != null) {
        try {
          final errBody = await res
              .transform(const Utf8Decoder(allowMalformed: true))
              .join();
          snippet = _responseSnippet(errBody);
        } catch (_) {}
      }
      throw Exception(
        '${uri.host} returned HTTP ${res?.statusCode ?? 0} downloading AI video'
        '${snippet.isNotEmpty ? ": $snippet" : ""}',
      );
    }
    final bytes = await res.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
    if (bytes.length < 8000) {
      throw Exception('Generated video file was empty.');
    }
    final ext = uri.path.toLowerCase().endsWith('.webm') ? '.webm' : '.mp4';
    final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
    final outPath = p.join(dir.path, '${prefix}_$stamp$ext');
    await File(outPath).writeAsBytes(bytes, flush: true);
    return outPath;
  }
}
