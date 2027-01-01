// Image Studio Pro — Hybrid AI Image Service (Latest Verified Release — v16.3.1 sd.cpp 404 Fix)
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path/path.dart' as p;
import '../data/gemini_models.dart';
import 'ai_tools_service.dart';
import 'ffmpeg_service.dart';

/// Persistent Settings for Free & Cloud Text-to-Image Generation
/// Stored in %LOCALAPPDATA%\FFmpegStudioPro\ai_image_gen_settings.json
class FreeImageGenSettings {
  /// 'pollinations' | 'huggingface' | 'aihorde' | 'local_sd_cpp' | 'local_webui' | 'gemini'
  final String selectedProvider;
  final String hfToken;
  final String localServerUrl;
  final int defaultWidth;
  final int defaultHeight;

  const FreeImageGenSettings({
    this.selectedProvider = 'pollinations',
    this.hfToken = '',
    this.localServerUrl = '',
    this.defaultWidth = 1024,
    this.defaultHeight = 1024,
  });

  static const List<({String id, String label, String shortLabel})> providers = [
    (
      id: 'pollinations',
      label: 'Pollinations AI (Free • No Key)',
      shortLabel: 'Pollinations',
    ),
    (
      id: 'aihorde',
      label: 'AI Horde Community (Free • No Key)',
      shortLabel: 'AI Horde',
    ),
    (
      id: 'huggingface',
      label: 'Hugging Face FLUX / SDXL (Free Token)',
      shortLabel: 'HF FLUX',
    ),
    (
      id: 'local_sd_cpp',
      label: 'Offline SD-Turbo (sd.cpp • No Internet)',
      shortLabel: 'Local SD',
    ),
    (
      id: 'local_webui',
      label: 'Local WebUI (Automatic1111 / Forge)',
      shortLabel: 'Local WebUI',
    ),
    (
      id: 'gemini',
      label: 'Gemini Cloud AI (API Key)',
      shortLabel: 'Gemini',
    ),
  ];

  static String labelFor(String id) {
    for (final pItem in providers) {
      if (pItem.id == id) return pItem.label;
    }
    return 'Pollinations AI (Free • No Key)';
  }

  static String shortLabelFor(String id) {
    for (final pItem in providers) {
      if (pItem.id == id) return pItem.shortLabel;
    }
    return 'Pollinations';
  }

  FreeImageGenSettings copyWith({
    String? selectedProvider,
    String? hfToken,
    String? localServerUrl,
    int? defaultWidth,
    int? defaultHeight,
  }) =>
      FreeImageGenSettings(
        selectedProvider: selectedProvider ?? this.selectedProvider,
        hfToken: hfToken ?? this.hfToken,
        localServerUrl: localServerUrl ?? this.localServerUrl,
        defaultWidth: defaultWidth ?? this.defaultWidth,
        defaultHeight: defaultHeight ?? this.defaultHeight,
      );

  /// Computes safe generation dimensions matching [canvasW]×[canvasH] aspect ratio, snapped to [multipleOf].
  ({int w, int h}) resolveDimensions({
    int? canvasW,
    int? canvasH,
    int minSide = 256,
    int maxSide = 1024,
    int multipleOf = 64,
  }) {
    final double srcW = (canvasW != null && canvasW > 0)
        ? canvasW.toDouble()
        : defaultWidth.toDouble();
    final double srcH = (canvasH != null && canvasH > 0)
        ? canvasH.toDouble()
        : defaultHeight.toDouble();
    final int safeMin = math.max(64, minSide);
    final int safeMax = math.max(safeMin, maxSide);
    final int step = math.max(1, multipleOf);
    final int requestedMax = (canvasW != null &&
            canvasW > 0 &&
            canvasH != null &&
            canvasH > 0)
        ? math.max(canvasW, canvasH)
        : math.max(defaultWidth, defaultHeight);
    final cap = math.min(
      safeMax,
      requestedMax.clamp(safeMin, safeMax),
    );
    final ratio = srcW / math.max(1.0, srcH);

    double tw, th;
    if (ratio >= 1.0) {
      tw = cap.toDouble();
      th = tw / ratio;
    } else {
      th = cap.toDouble();
      tw = th * ratio;
    }
    int snap(double v) =>
        ((v / step).round() * step).clamp(safeMin, safeMax);
    return (w: snap(tw), h: snap(th));
  }

  static File get _file {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(appData, 'FFmpegStudioPro'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'ai_image_gen_settings.json'));
  }

  static FreeImageGenSettings load() {
    try {
      final f = _file;
      if (!f.existsSync()) return const FreeImageGenSettings();
      final decoded = jsonDecode(f.readAsStringSync());
      if (decoded is! Map) return const FreeImageGenSettings();
      final rawProv = (decoded['selectedProvider'] ?? 'pollinations').toString();
      final validProv = providers.any((e) => e.id == rawProv)
          ? rawProv
          : 'pollinations';
      return FreeImageGenSettings(
        selectedProvider: validProv,
        hfToken: (decoded['hfToken'] ?? '').toString().trim(),
        localServerUrl: (decoded['localServerUrl'] ?? '').toString().trim(),
        defaultWidth: ((decoded['defaultWidth'] as num?)?.toInt() ?? 1024)
            .clamp(256, 1536),
        defaultHeight: ((decoded['defaultHeight'] as num?)?.toInt() ?? 1024)
            .clamp(256, 1536),
      );
    } catch (_) {
      return const FreeImageGenSettings();
    }
  }

  void save() {
    try {
      _file.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'selectedProvider': selectedProvider,
          'hfToken': hfToken.trim(),
          'localServerUrl': localServerUrl.trim(),
          'defaultWidth': defaultWidth.clamp(256, 1536),
          'defaultHeight': defaultHeight.clamp(256, 1536),
        }),
        flush: true,
      );
    } catch (_) {}
  }
}

/// Metadata for an On-Demand Offline AI Image Model / Binary
class AiImageModelSpec {
  final String id;
  final String name;
  final String subtitle;
  final String sizeLabel;
  final String downloadUrl;
  final List<String> fallbackUrls;
  final String relativeFolder;
  final String targetFileName;
  final bool isZipArchive;
  final String verifyFileName;
  final bool isBuiltIn;

  const AiImageModelSpec({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.sizeLabel,
    required this.downloadUrl,
    this.fallbackUrls = const [],
    required this.relativeFolder,
    required this.targetFileName,
    required this.isZipArchive,
    required this.verifyFileName,
    this.isBuiltIn = false,
  });
}

/// Structured suggestion from AI Thumbnail & Layout Assistant
class AiThumbnailSuggestion {
  final List<String> englishTitles;
  final List<String> urduTitles;
  final int textColorValue;
  final int strokeColorValue;
  final int accentColorValue;
  final String layoutTip;
  final bool usedCloudAi;

  const AiThumbnailSuggestion({
    required this.englishTitles,
    required this.urduTitles,
    required this.textColorValue,
    required this.strokeColorValue,
    required this.accentColorValue,
    required this.layoutTip,
    required this.usedCloudAi,
  });
}

/// One detected text box inside an image for OCR + Inpaint -> Editable PsLayer
class AiDetectedTextBlock {
  final String text;
  final double xFrac; // 0..1 center X
  final double yFrac; // 0..1 center Y
  final double wFrac; // 0..1 box width
  final double hFrac; // 0..1 box height
  final int colorValue;
  final bool isRtl;

  const AiDetectedTextBlock({
    required this.text,
    required this.xFrac,
    required this.yFrac,
    required this.wFrac,
    required this.hFrac,
    required this.colorValue,
    required this.isRtl,
  });
}

/// Parsed Natural-Language Command Plan for the AI Prompt Command Bar
class AiCommandPlan {
  final String summary;
  final double? brightness;
  final double? contrast;
  final double? saturation;
  final double? warmth;
  final double? highlights;
  final double? shadows;
  final double? vignette;
  final double? sharpen;
  final String? lutId;
  final String? canvasBgMode; // 'transparent', 'blur', 'solid', 'gradient'
  final double? canvasBgBlur;
  final bool runRemoveBg;
  final bool runAutoEnhance;
  final bool runRelight;
  final bool runTextBehindSubject;
  final int upscaleFactor; // 0 = none, 2 or 4
  final bool enableDropShadow;
  final bool enableContactShadow;
  final String? studioBgPrompt;
  final String? addTextHeadline;
  final bool usedCloudAi;

  const AiCommandPlan({
    required this.summary,
    this.brightness,
    this.contrast,
    this.saturation,
    this.warmth,
    this.highlights,
    this.shadows,
    this.vignette,
    this.sharpen,
    this.lutId,
    this.canvasBgMode,
    this.canvasBgBlur,
    this.runRemoveBg = false,
    this.runAutoEnhance = false,
    this.runRelight = false,
    this.runTextBehindSubject = false,
    this.upscaleFactor = 0,
    this.enableDropShadow = false,
    this.enableContactShadow = false,
    this.studioBgPrompt,
    this.addTextHeadline,
    this.usedCloudAi = false,
  });

  bool get hasAnyChange =>
      brightness != null ||
      contrast != null ||
      saturation != null ||
      warmth != null ||
      highlights != null ||
      shadows != null ||
      vignette != null ||
      sharpen != null ||
      lutId != null ||
      canvasBgMode != null ||
      canvasBgBlur != null ||
      runRemoveBg ||
      runAutoEnhance ||
      runRelight ||
      runTextBehindSubject ||
      upscaleFactor > 0 ||
      enableDropShadow ||
      enableContactShadow ||
      (studioBgPrompt != null && studioBgPrompt!.isNotEmpty) ||
      (addTextHeadline != null && addTextHeadline!.isNotEmpty);
}

/// Single step recorded inside a Photoshop-Style Action macro
class PsActionStep {
  final String type;
  final String label;
  final Map<String, dynamic> params;

  const PsActionStep({
    required this.type,
    required this.label,
    this.params = const {},
  });

  Map<String, dynamic> toJson() => {
        'type': type,
        'label': label,
        'params': params,
      };

  factory PsActionStep.fromJson(Map<String, dynamic> json) => PsActionStep(
        type: (json['type'] ?? '').toString(),
        label: (json['label'] ?? '').toString(),
        params: (json['params'] is Map)
            ? Map<String, dynamic>.from(json['params'] as Map)
            : const {},
      );
}

/// A saved Photoshop-Style Recorded Action with optional F1..F12 hotkey binding!
class PsRecordedAction {
  final String id;
  String name;
  String? hotkey; // 'F1'..'F12' or null
  final List<PsActionStep> steps;
  final int createdAtMs;

  PsRecordedAction({
    required this.id,
    required this.name,
    this.hotkey,
    required this.steps,
    int? createdAtMs,
  }) : createdAtMs = createdAtMs ?? DateTime.now().millisecondsSinceEpoch;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'hotkey': hotkey,
        'steps': steps.map((s) => s.toJson()).toList(),
        'createdAtMs': createdAtMs,
      };

  factory PsRecordedAction.fromJson(Map<String, dynamic> json) {
    final rawSteps = (json['steps'] is List) ? (json['steps'] as List) : const [];
    return PsRecordedAction(
      id: (json['id'] ?? 'act_${DateTime.now().microsecondsSinceEpoch}').toString(),
      name: (json['name'] ?? 'Untitled Action').toString(),
      hotkey: json['hotkey']?.toString(),
      steps: rawSteps
          .whereType<Map>()
          .map((m) => PsActionStep.fromJson(Map<String, dynamic>.from(m)))
          .toList(),
      createdAtMs: (json['createdAtMs'] is num)
          ? (json['createdAtMs'] as num).toInt()
          : DateTime.now().millisecondsSinceEpoch,
    );
  }
}

/// Persistent JSON Storage for User-Recorded Photoshop Actions & F1..F12 Hotkeys
class PsActionStorage {
  static File get _actionsFile {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(appData, 'FFmpegStudioPro'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'image_studio_actions.json'));
  }

  static List<PsRecordedAction> defaultStarterActions() => [
        PsRecordedAction(
          id: 'builtin_remove_bg_export',
          name: 'Remove BG & Export PNG',
          hotkey: 'F1',
          steps: [
            const PsActionStep(type: 'select_image', label: 'Select Image Layer'),
            const PsActionStep(type: 'remove_bg', label: '1-Click Remove Background'),
            PsActionStep(
              type: 'export_image',
              label: 'Export PNG (Alpha)',
              params: <String, dynamic>{'format': 'png', 'sendToTimeline': false},
            ),
          ],
        ),
        PsRecordedAction(
          id: 'builtin_enhance_upscale',
          name: 'Auto Enhance + 2x Upscale + Relight',
          hotkey: 'F2',
          steps: [
            const PsActionStep(type: 'select_image', label: 'Select Image Layer'),
            const PsActionStep(type: 'auto_enhance', label: 'One-Tap Auto Enhance'),
            const PsActionStep(type: 'ai_relight', label: 'AI Studio Relight'),
            PsActionStep(
              type: 'ai_upscale',
              label: 'AI 2x Upscale & Sharpen',
              params: <String, dynamic>{'scale': 2},
            ),
          ],
        ),
      ];

  static List<PsRecordedAction> loadActions() {
    try {
      final f = _actionsFile;
      if (!f.existsSync()) {
        final starters = defaultStarterActions();
        saveActions(starters);
        return starters;
      }
      final raw = jsonDecode(f.readAsStringSync());
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((m) => PsRecordedAction.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
    } catch (_) {}
    return defaultStarterActions();
  }

  static void saveActions(List<PsRecordedAction> actions) {
    try {
      final jsonStr = const JsonEncoder.withIndent('  ')
          .convert(actions.map((a) => a.toJson()).toList());
      _actionsFile.writeAsStringSync(jsonStr, flush: true);
    } catch (_) {}
  }
}

/// Modular Hybrid AI Image Editing Engine for Image Studio PRO
/// - Offline On-Demand Models (Real-ESRGAN, SD-Turbo sd.cpp, LaMa, Depth Anything V2, MobileSAM, Zero-DCE++)
/// - Cloud Generative AI via Gemini Vision & Image API (Generative Fill, Expand, Studio BG, OCR, Assistant)
/// - Smart Offline FFmpeg Fallbacks so EVERY button works reliably on Intel laptops without GPU!
class AiImageService {
  static bool _cancelRequested = false;
  static int _cancelGeneration = 0;
  static final Set<Process> _activeProcesses = <Process>{};
  static final Set<HttpClient> _activeHttpClients = <HttpClient>{};
  static final Set<Completer<void>> _activeCancelCompleters = <Completer<void>>{};
  static String? lastGeminiImageError;
  static String? lastCloudFallbackError;
  static String? _discoveredModelsKey;
  static List<String> _discoveredGenImageModels = const [];
  static List<String> _discoveredImagenModels = const [];
  static FreeImageGenSettings? _freeGenSettings;

  static const String _sdCppReleasesApiLatest =
      'https://api.github.com/repos/leejet/stable-diffusion.cpp/releases/latest';
  static const String _sdCppReleasesApiList =
      'https://api.github.com/repos/leejet/stable-diffusion.cpp/releases?per_page=10';
  static const String _sdCppReleasesWebLatest =
      'https://github.com/leejet/stable-diffusion.cpp/releases/latest';
  static const String _sdCppBinZipUrl =
      'https://github.com/leejet/stable-diffusion.cpp/releases/latest/download/sd-master-bin-win-avx2-x64.zip';
  static const List<String> _sdTurboFallbackUrls = [
    'https://huggingface.co/second-state/SD-Turbo-GGUF/resolve/main/sd_turbo-q4_0.gguf',
    'https://huggingface.co/second-state/SD-Turbo-GGUF/resolve/main/sd_turbo-Q4_0.gguf',
    'https://huggingface.co/second-state/SD-Turbo-GGUF/resolve/main/sd-turbo-q4_0.gguf',
    'https://huggingface.co/second-state/SD-Turbo-GGUF/resolve/main/sd_turbo-q8_0.gguf',
    'https://huggingface.co/stabilityai/sd-turbo/resolve/main/sd_turbo.safetensors',
  ];

  static FreeImageGenSettings get freeGenSettings {
    _freeGenSettings ??= FreeImageGenSettings.load();
    return _freeGenSettings!;
  }

  static void saveFreeGenSettings(FreeImageGenSettings settings) {
    _freeGenSettings = settings;
    settings.save();
  }

  static bool get isCancelRequested => _cancelRequested;

  static bool _isCancelledFor(int token) =>
      _cancelRequested || token != _cancelGeneration;

  static int _beginTaskToken() {
    _cancelRequested = false;
    return _cancelGeneration;
  }

  static void resetCancelFlag() {
    _cancelRequested = false;
  }

  static Future<void> _delayCancelable(Duration duration, int cancelToken) async {
    if (_isCancelledFor(cancelToken)) return;
    final comp = Completer<void>();
    _activeCancelCompleters.add(comp);
    try {
      await Future.any<void>([
        Future<void>.delayed(duration),
        comp.future,
      ]);
    } finally {
      _activeCancelCompleters.remove(comp);
    }
  }

  static void _cancelAiHordeJobBestEffort(String jobId) {
    if (jobId.isEmpty) return;
    Future<void>(() async {
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      try {
        final req = await c
            .deleteUrl(Uri.parse('https://stablehorde.net/api/v2/generate/status/$jobId'))
            .timeout(const Duration(seconds: 6));
        req.headers.set('Client-Agent', 'FFmpegStudioPro:2.0:desktop');
        final resp = await req.close().timeout(const Duration(seconds: 6));
        await resp.drain<void>();
      } catch (_) {
      } finally {
        try {
          c.close(force: true);
        } catch (_) {}
      }
    });
  }

  static void cancelActiveTask() {
    _cancelRequested = true;
    _cancelGeneration++;
    final comps = List<Completer<void>>.from(_activeCancelCompleters);
    _activeCancelCompleters.clear();
    for (final c in comps) {
      if (!c.isCompleted) c.complete();
    }
    final clients = List<HttpClient>.from(_activeHttpClients);
    _activeHttpClients.clear();
    for (final c in clients) {
      try {
        c.close(force: true);
      } catch (_) {}
    }
    final procs = List<Process>.from(_activeProcesses);
    _activeProcesses.clear();
    for (final proc in procs) {
      if (Platform.isWindows) {
        final pid = proc.pid;
        Process.run('taskkill', ['/F', '/T', '/PID', '$pid']).then(
          (_) {},
          onError: (_) {
            try {
              proc.kill(ProcessSignal.sigkill);
            } catch (_) {}
          },
        );
      } else {
        try {
          proc.kill(ProcessSignal.sigkill);
        } catch (_) {}
      }
    }
  }

  /// Persistent folder for On-Demand Offline AI Image Models
  static Directory get modelsRootDir {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(appData, 'FFmpegStudioPro', 'ai_image_models'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  static Directory get _workTmpDir {
    final dir = Directory(p.join(Directory.systemTemp.path, 'studio_ai_img'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// Registry of Lightweight CPU/Intel-Friendly Offline AI Image Models
  static const List<AiImageModelSpec> allModels = [
    AiImageModelSpec(
      id: 'realesrgan_ncnn',
      name: 'Real-ESRGAN 2x/4x Upscaler',
      subtitle: 'Fast NCNN native Windows upscaler for HD/4K crisp image restoration',
      sizeLabel: '~36 MB',
      downloadUrl:
          'https://github.com/xinntao/Real-ESRGAN/releases/download/v0.2.5.0/realesrgan-ncnn-vulkan-20220424-windows.zip',
      relativeFolder: 'realesrgan',
      targetFileName: 'realesrgan-windows.zip',
      isZipArchive: true,
      verifyFileName: 'realesrgan-ncnn-vulkan.exe',
    ),
    AiImageModelSpec(
      id: 'local_sd_cpp',
      name: 'SD-Turbo Offline (sd.cpp)',
      subtitle: 'Offline CPU/AVX2 Text-to-Image (Intel i5 / 16GB RAM, No Python/GPU)',
      sizeLabel: '~1.2 GB',
      downloadUrl: _sdCppBinZipUrl,
      relativeFolder: 'local_sd_cpp',
      targetFileName: 'sd_cpp_bin.zip',
      isZipArchive: true,
      verifyFileName: 'sd.exe',
    ),
    AiImageModelSpec(
      id: 'lama_onnx',
      name: 'LaMa Magic Eraser (ONNX)',
      subtitle: 'Offline object, wire, blemish & watermark removal inpainting model',
      sizeLabel: '~195 MB',
      downloadUrl:
          'https://huggingface.co/Carve/LaMa-ONNX/resolve/main/lama_fp32.onnx',
      relativeFolder: 'lama',
      targetFileName: 'lama_fp32.onnx',
      isZipArchive: false,
      verifyFileName: 'lama_fp32.onnx',
    ),
    AiImageModelSpec(
      id: 'depth_anything_v2',
      name: 'Depth Anything V2 Small (ONNX)',
      subtitle: 'True DSLR Depth Bokeh & automatic Text Behind Subject depth map',
      sizeLabel: '~95 MB',
      downloadUrl:
          'https://huggingface.co/onnx-community/depth-anything-v2-small/resolve/main/onnx/model.onnx',
      fallbackUrls: [
        'https://huggingface.co/onnx-community/depth-anything-v2-small/resolve/main/onnx/model_fp16.onnx',
        'https://huggingface.co/onnx-community/depth-anything-v2-small/resolve/main/onnx/model_quantized.onnx',
      ],
      relativeFolder: 'depth_v2',
      targetFileName: 'depth_anything_v2_small.onnx',
      isZipArchive: false,
      verifyFileName: 'depth_anything_v2_small.onnx',
    ),
    AiImageModelSpec(
      id: 'mobilesam_onnx',
      name: 'MobileSAM Smart Select (ONNX)',
      subtitle: '1-Click object & subject mask extraction for instant cutouts',
      sizeLabel: '~40 MB',
      downloadUrl:
          'https://huggingface.co/Acly/MobileSAM/resolve/main/mobile_sam_image_encoder.onnx',
      relativeFolder: 'mobilesam',
      targetFileName: 'mobile_sam_image_encoder.onnx',
      isZipArchive: false,
      verifyFileName: 'mobile_sam_image_encoder.onnx',
    ),
    AiImageModelSpec(
      id: 'zero_dce_onnx',
      name: 'Zero-DCE++ Auto Relight',
      subtitle: 'Built-in offline Studio Relight engine (ready — no download needed)',
      sizeLabel: 'Built-In',
      downloadUrl: '',
      relativeFolder: 'zero_dce',
      targetFileName: 'zero_dce.onnx',
      isZipArchive: false,
      verifyFileName: 'zero_dce.onnx',
      isBuiltIn: true,
    ),
  ];

  static AiImageModelSpec? specById(String id) {
    for (final m in allModels) {
      if (m.id == id) return m;
    }
    return null;
  }

  static File? _findLocalSdCppExe() {
    final dir = Directory(p.join(modelsRootDir.path, 'local_sd_cpp'));
    if (!dir.existsSync()) return null;
    try {
      for (final ent in dir.listSync(recursive: true, followLinks: false)) {
        if (ent is File && ent.lengthSync() > 1024) {
          final low = p.basename(ent.path).toLowerCase();
          if (low == 'sd.exe' || low == 'sd-cli.exe') return ent;
        }
      }
    } catch (_) {}
    return null;
  }

  static File? _findLocalSdCppModelFile() {
    final dir = Directory(p.join(modelsRootDir.path, 'local_sd_cpp'));
    if (!dir.existsSync()) return null;
    try {
      for (final ent in dir.listSync(recursive: true, followLinks: false)) {
        if (ent is File && ent.lengthSync() > 10 * 1024 * 1024) {
          final ext = p.extension(ent.path).toLowerCase();
          if (ext == '.gguf' || ext == '.safetensors' || ext == '.ckpt') {
            return ent;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  static String _psSingleQuote(String rawPath) =>
      "'${rawPath.replaceAll("'", "''")}'";

  static String? resolveInstalledFile(String modelId) {
    if (modelId == 'local_sd_cpp') {
      final exe = _findLocalSdCppExe();
      final model = _findLocalSdCppModelFile();
      return (exe != null && model != null) ? exe.path : null;
    }
    final spec = specById(modelId);
    if (spec == null) return null;
    final folder = Directory(p.join(modelsRootDir.path, spec.relativeFolder));
    if (!folder.existsSync()) return null;
    final direct = File(p.join(folder.path, spec.verifyFileName));
    if (direct.existsSync() && direct.lengthSync() > 1024) return direct.path;
    try {
      for (final ent in folder.listSync(recursive: true, followLinks: false)) {
        if (ent is File &&
            p.basename(ent.path).toLowerCase() ==
                spec.verifyFileName.toLowerCase() &&
            ent.lengthSync() > 1024) {
          return ent.path;
        }
      }
    } catch (_) {}
    return null;
  }

  static bool isModelInstalled(String modelId) {
    final spec = specById(modelId);
    if (spec != null && spec.isBuiltIn) return true;
    return resolveInstalledFile(modelId) != null;
  }

  static int get installedModelCount =>
      allModels.where((m) => isModelInstalled(m.id)).length;

  static bool _onnxRuntimeProbed = false;
  static String? _cachedOnnxPythonExe;

  /// Human-readable active execution engine note for Offline AI Models UI.
  static String runtimeStatusLabel(String modelId) {
    switch (modelId) {
      case 'realesrgan_ncnn':
        return isModelInstalled(modelId)
            ? 'Native NCNN Engine Active (.exe)'
            : 'Pro Lanczos Fallback Active';
      case 'local_sd_cpp':
        return isModelInstalled(modelId)
            ? 'Native C++ AVX2 CPU Active (sd.exe)'
            : 'Download for Offline Text-to-Image';
      case 'zero_dce_onnx':
        return 'Built-In Studio Relight Engine Ready';
      case 'lama_onnx':
      case 'depth_anything_v2':
      case 'mobilesam_onnx':
        if (!isModelInstalled(modelId)) {
          return 'Smart Offline Engine Active (ONNX Optional)';
        }
        if (_onnxRuntimeProbed) {
          return _cachedOnnxPythonExe != null
              ? 'ONNX Neural Accelerator Active'
              : 'Installed (Smart Offline Engine Ready)';
        }
        return 'Installed (ONNX Bridge / Smart Fallback)';
      default:
        return 'Ready';
    }
  }

  /// Detects a local Python interpreter with `onnxruntime`, `numpy`, and `PIL` installed (cached).
  static Future<String?> detectOnnxPythonExecutable() async {
    if (_onnxRuntimeProbed) return _cachedOnnxPythonExe;
    _onnxRuntimeProbed = true;

    final appData = Platform.environment['LOCALAPPDATA'] ?? '';
    final userProfile = Platform.environment['USERPROFILE'] ?? '';
    final candidates = <String>[
      if (appData.isNotEmpty)
        p.join(appData, 'FFmpegStudioPro', 'onnx_env', 'Scripts', 'python.exe'),
      if (appData.isNotEmpty)
        p.join(appData, 'Programs', 'Python', 'Python312', 'python.exe'),
      if (appData.isNotEmpty)
        p.join(appData, 'Programs', 'Python', 'Python311', 'python.exe'),
      if (appData.isNotEmpty)
        p.join(appData, 'Programs', 'Python', 'Python310', 'python.exe'),
      if (userProfile.isNotEmpty)
        p.join(userProfile, 'miniconda3', 'python.exe'),
      if (userProfile.isNotEmpty)
        p.join(userProfile, 'anaconda3', 'python.exe'),
      'python',
    ];

    for (final exe in candidates) {
      if (exe.contains(p.separator) && !File(exe).existsSync()) continue;
      try {
        final res = await _runProcess(exe, [
          '-c',
          'import onnxruntime, numpy, PIL; print("STUDIO_ONNX_OK")',
        ]).timeout(const Duration(seconds: 5));
        if (res.exitCode == 0 &&
            res.stdout.toString().contains('STUDIO_ONNX_OK')) {
          _cachedOnnxPythonExe = exe;
          return exe;
        }
      } catch (_) {}
    }
    _cachedOnnxPythonExe = null;
    return null;
  }

  static const String _onnxBridgePySource = r'''
import sys
import numpy as np
from PIL import Image, ImageFilter
import onnxruntime as ort

def run_lama(model_path, img_path, mask_path, out_path):
    orig = Image.open(img_path)
    has_alpha = orig.mode == 'RGBA'
    alpha_ch = orig.split()[3] if has_alpha else None
    rgb = orig.convert('RGB')
    w, h = rgb.size
    mask_l = Image.open(mask_path).convert('L').resize((w, h), Image.BILINEAR)
    mask_bin = mask_l.point(lambda p: 255 if p > 24 else 0).filter(ImageFilter.MaxFilter(5))

    sess = ort.InferenceSession(model_path, providers=['CPUExecutionProvider'])
    inputs = sess.get_inputs()
    in_shape = inputs[0].shape
    th = int(in_shape[2]) if len(in_shape) >= 4 and isinstance(in_shape[2], int) and in_shape[2] > 0 else 512
    tw = int(in_shape[3]) if len(in_shape) >= 4 and isinstance(in_shape[3], int) and in_shape[3] > 0 else 512

    img_r = np.array(rgb.resize((tw, th), Image.BICUBIC), dtype=np.float32) / 255.0
    img_t = np.transpose(img_r, (2, 0, 1))[None, ...]
    m_r = (np.array(mask_bin.resize((tw, th), Image.NEAREST), dtype=np.float32) > 127).astype(np.float32)
    m_t = m_r[None, None, ...]

    feed = {inputs[0].name: img_t}
    if len(inputs) >= 2:
        feed[inputs[1].name] = m_t
    out = sess.run(None, feed)[0]
    if out.ndim == 4:
        out = out[0]
    if out.shape[0] == 3:
        out = np.transpose(out, (1, 2, 0))
    if out.max() <= 1.5:
        out = out * 255.0
    out_img = Image.fromarray(np.clip(out, 0, 255).astype(np.uint8), 'RGB').resize((w, h), Image.LANCZOS)
    soft_mask = mask_bin.filter(ImageFilter.GaussianBlur(3))
    comp = Image.composite(out_img, rgb, soft_mask)
    if has_alpha and alpha_ch is not None:
        comp = comp.convert('RGBA')
        comp.putalpha(alpha_ch)
    comp.save(out_path, 'PNG')

def run_depth(model_path, img_path, out_depth_path):
    rgb = Image.open(img_path).convert('RGB')
    w, h = rgb.size
    sess = ort.InferenceSession(model_path, providers=['CPUExecutionProvider'])
    inp = sess.get_inputs()[0]
    in_shape = inp.shape
    th = int(in_shape[2]) if len(in_shape) >= 4 and isinstance(in_shape[2], int) and in_shape[2] > 0 else 518
    tw = int(in_shape[3]) if len(in_shape) >= 4 and isinstance(in_shape[3], int) and in_shape[3] > 0 else 518

    arr = np.array(rgb.resize((tw, th), Image.BICUBIC), dtype=np.float32) / 255.0
    mean = np.array([0.485, 0.456, 0.406], dtype=np.float32)
    std = np.array([0.229, 0.224, 0.225], dtype=np.float32)
    arr = (arr - mean) / std
    tensor = np.transpose(arr, (2, 0, 1))[None, ...]
    pred = sess.run(None, {inp.name: tensor})[0]
    d = np.squeeze(pred).astype(np.float32)
    d_min, d_max = float(d.min()), float(d.max())
    if d_max - d_min > 1e-6:
        d = (d - d_min) / (d_max - d_min)
    else:
        d = np.zeros_like(d)
    depth_img = Image.fromarray(np.clip(d * 255.0, 0, 255).astype(np.uint8), 'L').resize((w, h), Image.LANCZOS)
    depth_img.save(out_depth_path, 'PNG')

def run_mobilesam_saliency(encoder_path, img_path, out_cutout_path):
    orig = Image.open(img_path).convert('RGBA')
    rgb = orig.convert('RGB')
    w, h = rgb.size
    sess = ort.InferenceSession(encoder_path, providers=['CPUExecutionProvider'])
    inp = sess.get_inputs()[0]
    in_shape = inp.shape
    if len(in_shape) == 4 and isinstance(in_shape[2], int) and in_shape[2] > 0:
        th, tw = int(in_shape[2]), int(in_shape[3])
    else:
        th, tw = 1024, 1024
    arr = np.array(rgb.resize((tw, th), Image.BICUBIC), dtype=np.float32)
    mean = np.array([123.675, 116.28, 103.53], dtype=np.float32)
    std = np.array([58.395, 57.12, 57.375], dtype=np.float32)
    norm = (arr - mean) / std
    if len(in_shape) == 4 and in_shape[1] == 3:
        tensor = np.transpose(norm, (2, 0, 1))[None, ...]
    else:
        tensor = norm
    emb = sess.run(None, {inp.name: tensor})[0]
    feat = np.squeeze(emb)
    if feat.ndim == 3:
        fh, fw = feat.shape[1], feat.shape[2]
        cy0, cy1 = max(0, int(fh * 0.32)), min(fh, int(fh * 0.68))
        cx0, cx1 = max(0, int(fw * 0.32)), min(fw, int(fw * 0.68))
        proto = feat[:, cy0:cy1, cx0:cx1].mean(axis=(1, 2), keepdims=True)
        border = np.concatenate([feat[:, 0, :], feat[:, -1, :], feat[:, :, 0], feat[:, :, -1]], axis=1).mean(axis=1, keepdims=True)[:, :, None]
        fg_sim = (feat * proto).sum(axis=0) / (np.linalg.norm(feat, axis=0) * (np.linalg.norm(proto) + 1e-6) + 1e-6)
        bg_sim = (feat * border).sum(axis=0) / (np.linalg.norm(feat, axis=0) * (np.linalg.norm(border) + 1e-6) + 1e-6)
        sal = fg_sim - bg_sim * 0.85
        s_min, s_max = float(sal.min()), float(sal.max())
        sal = (sal - s_min) / max(1e-6, s_max - s_min)
        thr = float(np.percentile(sal, 48))
        alpha_small = np.clip((sal - thr) / max(0.12, 1.0 - thr), 0.0, 1.0) * 255.0
        alpha_img = Image.fromarray(alpha_small.astype(np.uint8), 'L').resize((w, h), Image.BICUBIC).filter(ImageFilter.GaussianBlur(1.5))
        orig_a = np.array(orig.split()[3], dtype=np.float32) / 255.0
        comb_a = np.clip(np.array(alpha_img, dtype=np.float32) * orig_a, 0, 255).astype(np.uint8)
        if float((comb_a > 128).mean()) < 0.03 or float((comb_a > 128).mean()) > 0.96:
            sys.exit(2)
        orig.putalpha(Image.fromarray(comb_a, 'L'))
        orig.save(out_cutout_path, 'PNG')
        return
    sys.exit(2)

if __name__ == '__main__':
    mode = sys.argv[1]
    if mode == 'lama':
        run_lama(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5])
    elif mode == 'depth':
        run_depth(sys.argv[2], sys.argv[3], sys.argv[4])
    elif mode == 'mobilesam':
        run_mobilesam_saliency(sys.argv[2], sys.argv[3], sys.argv[4])
''';

  static Future<bool> _tryRunOnnxBridge(
    String mode,
    List<String> extraArgs,
  ) async {
    final pyExe = await detectOnnxPythonExecutable();
    if (pyExe == null) return false;
    try {
      final scriptFile = File(p.join(_workTmpDir.path, 'studio_onnx_bridge_v2.py'));
      if (!scriptFile.existsSync() ||
          scriptFile.lengthSync() != _onnxBridgePySource.length) {
        await scriptFile.writeAsString(_onnxBridgePySource, flush: true);
      }
      final res = await _runProcess(pyExe, [scriptFile.path, mode, ...extraArgs]);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// Downloads an On-Demand Offline AI Model with redirect following, mirror fallback & cancel support
  static Future<String> downloadModel(
    String modelId, {
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    final spec = specById(modelId);
    if (spec == null) throw Exception('Unknown AI model: $modelId');
    if (spec.isBuiltIn) {
      onProgress?.call('${spec.name} is built-in and ready!', 1.0);
      return 'built_in';
    }
    final existing = resolveInstalledFile(modelId);
    if (existing != null) {
      onProgress?.call('${spec.name} already installed!', 1.0);
      return existing;
    }
    if (modelId == 'local_sd_cpp') {
      return _downloadLocalSdCppBundle(
        cancelToken: _beginTaskToken(),
        onProgress: onProgress,
      );
    }

    final folder = Directory(p.join(modelsRootDir.path, spec.relativeFolder));
    if (!folder.existsSync()) folder.createSync(recursive: true);
    final dstPath = p.join(folder.path, spec.targetFileName);
    final tmpPath = '$dstPath.part';

    final candidateUrls = <String>[
      if (spec.downloadUrl.trim().isNotEmpty) spec.downloadUrl.trim(),
      ...spec.fallbackUrls.where((u) => u.trim().isNotEmpty),
    ];
    if (candidateUrls.isEmpty) {
      throw Exception('No download mirror configured for ${spec.name}.');
    }

    onProgress?.call('Connecting for ${spec.name} (${spec.sizeLabel})...', 0.04);

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 25)
      ..userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) FFmpegStudioPro/2.0';
    _activeHttpClients.add(client);

    try {
      HttpClientResponse? okResp;
      int lastStatus = 0;

      for (int uIdx = 0; uIdx < candidateUrls.length; uIdx++) {
        if (_cancelRequested) throw Exception('Download cancelled.');
        try {
          Uri curUri = Uri.parse(candidateUrls[uIdx]);
          for (int hop = 0; hop < 6; hop++) {
            if (_cancelRequested) throw Exception('Download cancelled.');
            final req = await client
                .getUrl(curUri)
                .timeout(const Duration(seconds: 30));
            req.followRedirects = false;
            req.headers.set(HttpHeaders.acceptHeader, '*/*');
            final resp =
                await req.close().timeout(const Duration(seconds: 30));
            if (resp.isRedirect &&
                resp.headers.value(HttpHeaders.locationHeader) != null) {
              final loc = resp.headers.value(HttpHeaders.locationHeader)!;
              await resp.drain<void>().timeout(const Duration(seconds: 15));
              curUri = curUri.resolve(loc);
              continue;
            }
            if (resp.statusCode == 200) {
              okResp = resp;
              break;
            }
            lastStatus = resp.statusCode;
            await resp.drain<void>().timeout(const Duration(seconds: 15));
            break;
          }
        } catch (e) {
          if (_cancelRequested) rethrow;
          continue;
        }
        if (okResp != null) break;
      }

      if (okResp == null) {
        throw Exception(
          'Download unavailable (HTTP $lastStatus) for ${spec.name}. Built-in offline fallback remains active.',
        );
      }

      final total = okResp.contentLength;
      int received = 0;
      final sink = File(tmpPath).openWrite();
      try {
        await for (final chunk in okResp.timeout(const Duration(seconds: 45))) {
          if (_cancelRequested) {
            throw Exception('Download cancelled.');
          }
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            final frac = (received / total).clamp(0.05, 0.90);
            final mb = (received / (1024 * 1024)).toStringAsFixed(1);
            final tmb = (total / (1024 * 1024)).toStringAsFixed(1);
            onProgress?.call('Downloading ${spec.name}: $mb / $tmb MB', frac);
          }
        }
        await sink.flush();
        await sink.close();
        if (total > 0 && received != total) {
          throw Exception(
              'Incomplete download for ${spec.name} ($received / $total bytes).');
        }
      } catch (e) {
        try {
          await sink.close();
        } catch (_) {}
        try {
          if (File(tmpPath).existsSync()) File(tmpPath).deleteSync();
        } catch (_) {}
        rethrow;
      }

      if (File(dstPath).existsSync()) File(dstPath).deleteSync();
      File(tmpPath).renameSync(dstPath);

      if (spec.isZipArchive && Platform.isWindows) {
        onProgress?.call('Extracting ${spec.name}...', 0.94);
        final exRes = await _runProcess('powershell', [
          '-NoProfile',
          '-Command',
          "\$ProgressPreference = 'SilentlyContinue'; Expand-Archive -LiteralPath ${_psSingleQuote(dstPath)} -DestinationPath ${_psSingleQuote(folder.path)} -Force",
        ]);
        if (exRes.exitCode != 0) {
          throw Exception('Extraction failed: ${exRes.stderr}');
        }
        try {
          if (File(dstPath).existsSync()) File(dstPath).deleteSync();
        } catch (_) {}
      }

      final verified = resolveInstalledFile(modelId);
      if (verified == null) {
        throw Exception('Installed file verification failed for ${spec.name}.');
      }
      onProgress?.call('${spec.name} ready!', 1.0);
      return verified;
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
      _activeHttpClients.remove(client);
    }
  }

  static void deleteModel(String modelId) {
    final spec = specById(modelId);
    if (spec == null || spec.isBuiltIn) return;
    final folder = Directory(p.join(modelsRootDir.path, spec.relativeFolder));
    if (folder.existsSync()) {
      try {
        folder.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  static Future<ProcessResult> _runProcess(
    String exe,
    List<String> args, {
    String? workingDirectory,
  }) async {
    final proc = await Process.start(
      exe,
      args,
      workingDirectory: workingDirectory,
    );
    _activeProcesses.add(proc);
    try {
      const lenientUtf8 = Utf8Decoder(allowMalformed: true);
      final outBuf = StringBuffer();
      final errBuf = StringBuffer();
      final f1 = proc.stdout.transform(lenientUtf8).forEach(outBuf.write);
      final f2 = proc.stderr.transform(lenientUtf8).forEach(errBuf.write);
      final results = await Future.wait<dynamic>([f1, f2, proc.exitCode]);
      final code = results[2] as int;
      return ProcessResult(proc.pid, code, outBuf.toString(), errBuf.toString());
    } finally {
      _activeProcesses.remove(proc);
    }
  }

  static String _newOutPng(String prefix) => p.join(
        _workTmpDir.path,
        '${prefix}_${DateTime.now().microsecondsSinceEpoch}.png',
      );

  /// Lightweight HTTP GET text/JSON helper with redirect following & cancel support.
  static Future<({int statusCode, Uri finalUri, String body})> _httpGetText(
    String url, {
    required int cancelToken,
    Map<String, String> headers = const {},
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) FFmpegStudioPro/2.0';
    _activeHttpClients.add(client);
    try {
      Uri curUri = Uri.parse(url);
      for (int hop = 0; hop < 8; hop++) {
        if (_isCancelledFor(cancelToken)) throw Exception('Download cancelled.');
        final req = await client.getUrl(curUri).timeout(const Duration(seconds: 20));
        req.followRedirects = false;
        headers.forEach((k, v) => req.headers.set(k, v));
        final resp = await req.close().timeout(const Duration(seconds: 20));
        if (resp.isRedirect &&
            resp.headers.value(HttpHeaders.locationHeader) != null) {
          final loc = resp.headers.value(HttpHeaders.locationHeader)!;
          await resp.drain<void>().timeout(const Duration(seconds: 20));
          curUri = curUri.resolve(loc);
          continue;
        }
        final body = await resp
            .timeout(const Duration(seconds: 20))
            .transform(const Utf8Decoder(allowMalformed: true))
            .join();
        return (statusCode: resp.statusCode, finalUri: curUri, body: body);
      }
      return (statusCode: 0, finalUri: curUri, body: '');
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
      _activeHttpClients.remove(client);
    }
  }

  /// Ranks Windows x64 `stable-diffusion.cpp` release zip assets (AVX2 CPU -> AVX -> noavx -> Vulkan -> other Win x64).
  static int _rankSdCppAssetName(String name) {
    final low = name.toLowerCase();
    if (!low.endsWith('.zip')) return 999;
    if (!low.contains('win')) return 999;
    if (low.contains('arm64') || low.contains('win32') || low.contains('x86')) {
      return 999;
    }
    final isGpuSpecific = low.contains('cuda') ||
        low.contains('rocm') ||
        low.contains('hip') ||
        low.contains('sycl') ||
        low.contains('opencl');
    if (isGpuSpecific) return 999;
    if (low.contains('vulkan')) return 40;
    if (low.contains('avx2')) return 0;
    if (low.contains('avx') && !low.contains('noavx') && !low.contains('avx512')) {
      return 10;
    }
    if (low.contains('noavx') || low.contains('cpu')) return 20;
    if (low.contains('avx512')) return 30;
    if (low.contains('x64') || low.contains('64')) return 35;
    return 50;
  }

  /// Dynamically resolves the latest Windows x64 `.zip` asset URLs from `leejet/stable-diffusion.cpp`.
  /// Fixes HTTP 404 caused by commit-hashed filenames (e.g. `sd-master-xxxxxxx-bin-win-avx2-x64.zip`).
  static Future<List<String>> _resolveSdCppBinaryUrls({
    required int cancelToken,
  }) async {
    final discovered = <({String url, int rank})>[];
    final seen = <String>{};

    void addCandidate(String name, String dlUrl) {
      final clean = dlUrl.trim();
      if (clean.isEmpty || !seen.add(clean)) return;
      final rank = _rankSdCppAssetName(name);
      if (rank < 999) {
        discovered.add((url: clean, rank: rank));
      }
    }

    void collectAssetsFromRelease(Map rel) {
      final assets = rel['assets'];
      if (assets is! List) return;
      for (final a in assets) {
        if (a is! Map) continue;
        final name = (a['name'] ?? '').toString();
        final url = (a['browser_download_url'] ?? '').toString();
        addCandidate(name, url);
      }
    }

    const ghHeaders = {
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
    };

    // 1. Primary: GitHub Releases API (latest + recent 10 releases)
    for (final apiUrl in const [_sdCppReleasesApiLatest, _sdCppReleasesApiList]) {
      if (_isCancelledFor(cancelToken)) throw Exception('Download cancelled.');
      try {
        final res = await _httpGetText(
          apiUrl,
          cancelToken: cancelToken,
          headers: ghHeaders,
        );
        if (res.statusCode == 200 && res.body.isNotEmpty) {
          final decoded = jsonDecode(res.body);
          if (decoded is Map) {
            collectAssetsFromRelease(decoded);
          } else if (decoded is List) {
            for (final item in decoded) {
              if (item is Map) {
                collectAssetsFromRelease(item);
                if (discovered.isNotEmpty) break;
              }
            }
          }
          if (discovered.isNotEmpty) break;
        }
      } catch (e) {
        if (_isCancelledFor(cancelToken)) rethrow;
      }
    }

    // 2. Rate-limit-proof Fallback: Follow GitHub web `/releases/latest` redirect -> scrape `/releases/expanded_assets/<tag>`
    if (discovered.isEmpty && !_isCancelledFor(cancelToken)) {
      try {
        final webRes = await _httpGetText(
          _sdCppReleasesWebLatest,
          cancelToken: cancelToken,
          headers: const {'Accept': 'text/html'},
        );
        final segs = webRes.finalUri.pathSegments;
        final tagIdx = segs.indexOf('tag');
        final String? tag =
            (tagIdx != -1 && tagIdx + 1 < segs.length) ? segs[tagIdx + 1] : null;
        final htmlSources = <String>[webRes.body];
        if (tag != null && tag.isNotEmpty) {
          final expRes = await _httpGetText(
            'https://github.com/leejet/stable-diffusion.cpp/releases/expanded_assets/$tag',
            cancelToken: cancelToken,
            headers: const {'Accept': 'text/html'},
          );
          if (expRes.statusCode == 200) {
            htmlSources.insert(0, expRes.body);
          }
        }
        final hrefRe = RegExp(
          r'href="([^"]*/leejet/stable-diffusion\.cpp/releases/download/[^"]+\.zip)"',
          caseSensitive: false,
        );
        for (final html in htmlSources) {
          for (final m in hrefRe.allMatches(html)) {
            final rawHref = m.group(1) ?? '';
            if (rawHref.isEmpty) continue;
            final fullUrl = rawHref.startsWith('http')
                ? rawHref
                : 'https://github.com$rawHref';
            final fileName = Uri.decodeComponent(p.basename(Uri.parse(fullUrl).path));
            addCandidate(fileName, fullUrl);
          }
          if (discovered.isNotEmpty) break;
        }
      } catch (e) {
        if (_isCancelledFor(cancelToken)) rethrow;
      }
    }

    discovered.sort((a, b) => a.rank.compareTo(b.rank));
    final out = discovered.map((e) => e.url).toList();
    if (!out.contains(_sdCppBinZipUrl)) {
      out.add(_sdCppBinZipUrl);
    }
    return out;
  }

  /// Dynamically discovers available SD-Turbo `.gguf` files on Hugging Face + adds verified fallback mirrors.
  static Future<List<String>> _resolveSdTurboModelUrls({
    required int cancelToken,
  }) async {
    final discovered = <({String url, int rank})>[];
    final seen = <String>{};

    int rankModelFile(String path) {
      final low = path.toLowerCase();
      if (!low.endsWith('.gguf')) return 999;
      if (low.contains('q4_0')) return 0;
      if (low.contains('q4_k')) return 10;
      if (low.contains('q5_')) return 20;
      if (low.contains('q8_0')) return 30;
      return 40;
    }

    try {
      final res = await _httpGetText(
        'https://huggingface.co/api/models/second-state/SD-Turbo-GGUF/tree/main',
        cancelToken: cancelToken,
        headers: const {'Accept': 'application/json'},
      );
      if (res.statusCode == 200 && res.body.isNotEmpty) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is! Map) continue;
            final fPath = (item['path'] ?? '').toString().trim();
            final r = rankModelFile(fPath);
            if (r < 999) {
              final url =
                  'https://huggingface.co/second-state/SD-Turbo-GGUF/resolve/main/$fPath';
              if (seen.add(url)) {
                discovered.add((url: url, rank: r));
              }
            }
          }
        }
      }
    } catch (e) {
      if (_isCancelledFor(cancelToken)) rethrow;
    }

    discovered.sort((a, b) => a.rank.compareTo(b.rank));
    final out = discovered.map((e) => e.url).toList();
    for (final fb in _sdTurboFallbackUrls) {
      if (seen.add(fb)) out.add(fb);
    }
    return out;
  }

  static Future<String> _downloadStreamingFile({
    required List<String> urls,
    required File destFile,
    required String label,
    required int cancelToken,
    required double baseProg,
    required double progSpan,
    void Function(String status, double progress)? onProgress,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 25)
      ..userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) FFmpegStudioPro/2.0';
    _activeHttpClients.add(client);
    final tmpPath = '${destFile.path}.part';
    try {
      HttpClientResponse? okResp;
      String winningUrl = '';
      int lastStatus = 0;
      for (final rawUrl in urls) {
        if (_isCancelledFor(cancelToken)) throw Exception('Download cancelled.');
        Uri curUri = Uri.parse(rawUrl);
        for (int hop = 0; hop < 8; hop++) {
          if (_isCancelledFor(cancelToken)) throw Exception('Download cancelled.');
          final req = await client.getUrl(curUri);
          req.followRedirects = false;
          req.headers.set(HttpHeaders.acceptHeader, '*/*');
          final resp = await req.close();
          if (resp.isRedirect &&
              resp.headers.value(HttpHeaders.locationHeader) != null) {
            final loc = resp.headers.value(HttpHeaders.locationHeader)!;
            await resp.drain<void>();
            curUri = curUri.resolve(loc);
            continue;
          }
          if (resp.statusCode == 200) {
            okResp = resp;
            winningUrl = rawUrl;
            break;
          }
          lastStatus = resp.statusCode;
          await resp.drain<void>();
          break;
        }
        if (okResp != null) break;
      }
      if (okResp == null) {
        throw Exception('Download unavailable (HTTP $lastStatus) for $label.');
      }

      final total = okResp.contentLength;
      int received = 0;
      final sink = File(tmpPath).openWrite();
      try {
        await for (final chunk in okResp) {
          if (_isCancelledFor(cancelToken)) {
            await sink.close();
            try {
              if (File(tmpPath).existsSync()) File(tmpPath).deleteSync();
            } catch (_) {}
            throw Exception('Download cancelled.');
          }
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            final frac = (received / total).clamp(0.0, 1.0);
            final mb = (received / (1024 * 1024)).toStringAsFixed(1);
            final tmb = (total / (1024 * 1024)).toStringAsFixed(1);
            onProgress?.call(
              'Downloading $label: $mb / $tmb MB',
              baseProg + frac * progSpan,
            );
          }
        }
        await sink.flush();
        await sink.close();
      } catch (e) {
        try {
          await sink.close();
        } catch (_) {}
        try {
          if (File(tmpPath).existsSync()) File(tmpPath).deleteSync();
        } catch (_) {}
        rethrow;
      }
      if (destFile.existsSync()) destFile.deleteSync();
      File(tmpPath).renameSync(destFile.path);
      return winningUrl;
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
      _activeHttpClients.remove(client);
    }
  }

  static Future<String> _downloadLocalSdCppBundle({
    required int cancelToken,
    void Function(String status, double progress)? onProgress,
  }) async {
    final folder = Directory(p.join(modelsRootDir.path, 'local_sd_cpp'));
    if (!folder.existsSync()) folder.createSync(recursive: true);

    if (_findLocalSdCppExe() == null) {
      final zipFile = File(p.join(folder.path, 'sd_cpp_bin.zip'));
      onProgress?.call('Finding latest stable-diffusion.cpp Windows release...', 0.02);
      final binUrls = await _resolveSdCppBinaryUrls(cancelToken: cancelToken);
      onProgress?.call('Downloading stable-diffusion.cpp Windows binary...', 0.04);
      await _downloadStreamingFile(
        urls: binUrls,
        destFile: zipFile,
        label: 'sd.cpp binary',
        cancelToken: cancelToken,
        baseProg: 0.04,
        progSpan: 0.14,
        onProgress: onProgress,
      );
      if (_isCancelledFor(cancelToken)) throw Exception('Download cancelled.');
      onProgress?.call('Extracting stable-diffusion.cpp binary...', 0.18);
      final exRes = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        'Expand-Archive -LiteralPath ${_psSingleQuote(zipFile.path)} -DestinationPath ${_psSingleQuote(folder.path)} -Force',
      ]);
      try {
        if (zipFile.existsSync()) zipFile.deleteSync();
      } catch (_) {}
      if (exRes.exitCode != 0 || _findLocalSdCppExe() == null) {
        throw Exception('Extraction failed for sd.cpp: ${exRes.stderr}');
      }
    }

    if (_findLocalSdCppModelFile() == null) {
      onProgress?.call('Resolving SD-Turbo offline model mirror...', 0.20);
      final modelUrls = await _resolveSdTurboModelUrls(cancelToken: cancelToken);
      final tempModelFile = File(p.join(folder.path, 'sd_turbo-q4_0.gguf'));
      onProgress?.call('Downloading SD-Turbo Q4_0 offline model...', 0.22);
      final winningUrl = await _downloadStreamingFile(
        urls: modelUrls,
        destFile: tempModelFile,
        label: 'SD-Turbo Offline',
        cancelToken: cancelToken,
        baseProg: 0.22,
        progSpan: 0.76,
        onProgress: onProgress,
      );
      // Preserve exact extension (.safetensors vs .gguf) if fallback mirror was used
      if (winningUrl.toLowerCase().endsWith('.safetensors') &&
          tempModelFile.existsSync()) {
        final safeDst = File(p.join(folder.path, 'sd_turbo.safetensors'));
        if (safeDst.existsSync()) safeDst.deleteSync();
        tempModelFile.renameSync(safeDst.path);
      }
    }

    final verified = resolveInstalledFile('local_sd_cpp');
    if (verified == null) {
      throw Exception('SD-Turbo Offline verification failed after download.');
    }
    onProgress?.call('SD-Turbo Offline (sd.cpp) ready!', 1.0);
    return verified;
  }

  /// Validates raw image magic bytes (PNG, JPEG, or WEBP) before saving to disk.
  static String? _detectImageMagicExt(List<int> b) {
    if (b.length < 12) return null;
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
      return 'png';
    }
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
      return 'jpg';
    }
    if (b[0] == 0x52 &&
        b[1] == 0x49 &&
        b[2] == 0x46 &&
        b[3] == 0x46 &&
        b[8] == 0x57 &&
        b[9] == 0x45 &&
        b[10] == 0x42 &&
        b[11] == 0x50) {
      return 'webp';
    }
    return null;
  }

  static Future<String> _saveValidatedImageBytes(
    List<int> bytes,
    String prefix,
  ) async {
    final ext = _detectImageMagicExt(bytes);
    if (ext == null) {
      String snippet = '';
      try {
        final txt = utf8.decode(bytes.take(240).toList(), allowMalformed: true).trim();
        if (txt.isNotEmpty) snippet = ' (${txt.replaceAll('\n', ' ')})';
      } catch (_) {}
      throw Exception('Provider returned non-image response$snippet');
    }
    final dir = _workTmpDir;
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final outPath = p.join(
      dir.path,
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}.$ext',
    );
    await File(outPath).writeAsBytes(bytes, flush: true);
    return outPath;
  }

  // ===========================================================================
  // 0. FREE / OFFLINE / CLOUD TEXT-TO-IMAGE GENERATOR (NO BILLING REQUIRED!)
  //    Providers: Pollinations | AI Horde | Hugging Face | Local sd.cpp | Local WebUI | Gemini
  // ===========================================================================
  static Future<({String outputPath, String engineLabel})> generateFreeImage({
    required String prompt,
    int? targetWidth,
    int? targetHeight,
    String? providerOverride,
    bool allowHordeFallback = true,
    void Function(String msg, double progress)? onProgress,
  }) async {
    final token = _beginTaskToken();
    final cleanPrompt = prompt.trim();
    if (cleanPrompt.isEmpty) {
      throw Exception('Please enter a prompt to generate an image.');
    }

    final settings = freeGenSettings;
    final provider = (providerOverride ?? settings.selectedProvider).trim();

    switch (provider) {
      case 'pollinations':
        try {
          final dims = settings.resolveDimensions(
            canvasW: targetWidth,
            canvasH: targetHeight,
            minSide: 256,
            maxSide: 1024,
          );
          final out = await _generateWithPollinations(
            prompt: cleanPrompt,
            width: dims.w,
            height: dims.h,
            cancelToken: token,
            onProgress: onProgress,
          );
          return (outputPath: out, engineLabel: 'Pollinations AI (Free)');
        } catch (e) {
          if (_isCancelledFor(token) || !allowHordeFallback) rethrow;
          onProgress?.call(
            'Pollinations unavailable ($e) — switching to free AI Horde fallback...',
            0.18,
          );
          final dims = settings.resolveDimensions(
            canvasW: targetWidth,
            canvasH: targetHeight,
            minSide: 256,
            maxSide: 512,
          );
          final out = await _generateWithAiHorde(
            prompt: cleanPrompt,
            width: dims.w,
            height: dims.h,
            cancelToken: token,
            onProgress: onProgress,
          );
          return (outputPath: out, engineLabel: 'AI Horde (Auto Fallback)');
        }

      case 'huggingface':
        try {
          final dims = settings.resolveDimensions(
            canvasW: targetWidth,
            canvasH: targetHeight,
            minSide: 256,
            maxSide: 1024,
          );
          final out = await _generateWithHuggingFace(
            prompt: cleanPrompt,
            hfToken: settings.hfToken,
            width: dims.w,
            height: dims.h,
            cancelToken: token,
            onProgress: onProgress,
          );
          return (outputPath: out, engineLabel: 'Hugging Face FLUX (Free)');
        } catch (e) {
          final missingToken = settings.hfToken.trim().isEmpty;
          if (_isCancelledFor(token) || !allowHordeFallback || missingToken) {
            rethrow;
          }
          onProgress?.call(
            'Hugging Face error ($e) — switching to free AI Horde fallback...',
            0.18,
          );
          final dims = settings.resolveDimensions(
            canvasW: targetWidth,
            canvasH: targetHeight,
            minSide: 256,
            maxSide: 512,
          );
          final out = await _generateWithAiHorde(
            prompt: cleanPrompt,
            width: dims.w,
            height: dims.h,
            cancelToken: token,
            onProgress: onProgress,
          );
          return (outputPath: out, engineLabel: 'AI Horde (Auto Fallback)');
        }

      case 'aihorde':
        final dims = settings.resolveDimensions(
          canvasW: targetWidth,
          canvasH: targetHeight,
          minSide: 256,
          maxSide: 512,
        );
        final out = await _generateWithAiHorde(
          prompt: cleanPrompt,
          width: dims.w,
          height: dims.h,
          cancelToken: token,
          onProgress: onProgress,
        );
        return (outputPath: out, engineLabel: 'AI Horde (Free)');

      case 'local_sd_cpp':
        final dims = settings.resolveDimensions(
          canvasW: targetWidth,
          canvasH: targetHeight,
          minSide: 256,
          maxSide: 512,
        );
        final out = await _generateWithLocalSdCpp(
          prompt: cleanPrompt,
          width: dims.w,
          height: dims.h,
          cancelToken: token,
          onProgress: onProgress,
        );
        return (outputPath: out, engineLabel: 'SD-Turbo Offline (sd.cpp)');

      case 'local_webui':
        final dims = settings.resolveDimensions(
          canvasW: targetWidth,
          canvasH: targetHeight,
          minSide: 256,
          maxSide: 1024,
        );
        final out = await _generateWithLocalWebUi(
          prompt: cleanPrompt,
          serverUrl: settings.localServerUrl,
          width: dims.w,
          height: dims.h,
          cancelToken: token,
          onProgress: onProgress,
        );
        return (outputPath: out, engineLabel: 'Local WebUI');

      case 'gemini':
        final out = await generateOrEditWithGemini(
          prompt: cleanPrompt,
          targetWidth: targetWidth ?? settings.defaultWidth,
          targetHeight: targetHeight ?? settings.defaultHeight,
          onProgress: onProgress,
        );
        return (outputPath: out, engineLabel: 'Gemini Cloud AI');

      default:
        throw Exception('Unknown image generation provider: $provider');
    }
  }

  /// 0.1 POLLINATIONS AI — Free HTTP GET Text-to-Image (No API Key!)
  static Future<String> _generateWithPollinations({
    required String prompt,
    required int width,
    required int height,
    required int cancelToken,
    void Function(String msg, double progress)? onProgress,
  }) async {
    final seed = math.Random().nextInt(999999999);
    final encoded = Uri.encodeComponent(prompt);
    final url =
        'https://image.pollinations.ai/prompt/$encoded?width=$width&height=$height&seed=$seed&nologo=true&model=flux';

    onProgress?.call('Pollinations AI: Generating ${width}×$height image...', 0.25);

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 25)
      ..userAgent = 'FFmpegStudioPro/2.0';
    _activeHttpClients.add(client);
    try {
      Uri cur = Uri.parse(url);
      HttpClientResponse? resp;
      for (int hop = 0; hop < 6; hop++) {
        if (_isCancelledFor(cancelToken)) throw Exception('Cancelled by user.');
        final req = await client.getUrl(cur).timeout(const Duration(seconds: 65));
        req.followRedirects = false;
        req.headers.set(
          HttpHeaders.acceptHeader,
          'image/png,image/jpeg,image/webp,*/*;q=0.8',
        );
        final r = await req.close().timeout(const Duration(seconds: 65));
        if (r.isRedirect && r.headers.value(HttpHeaders.locationHeader) != null) {
          final loc = r.headers.value(HttpHeaders.locationHeader)!;
          await r.drain<void>();
          cur = cur.resolve(loc);
          continue;
        }
        resp = r;
        break;
      }

      if (resp == null) {
        throw Exception('Pollinations did not respond.');
      }
      final bytes = <int>[];
      await for (final chunk in resp.timeout(const Duration(seconds: 65))) {
        if (_isCancelledFor(cancelToken)) throw Exception('Cancelled by user.');
        bytes.addAll(chunk);
      }
      if (resp.statusCode != 200) {
        final msg = utf8.decode(bytes.take(200).toList(), allowMalformed: true).trim();
        throw Exception('HTTP ${resp.statusCode}${msg.isNotEmpty ? ": $msg" : ""}');
      }

      onProgress?.call('Pollinations AI: Validating & saving image...', 0.88);
      return await _saveValidatedImageBytes(bytes, 'free_pollinations');
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
      _activeHttpClients.remove(client);
    }
  }

  /// 0.2 HUGGING FACE INFERENCE ROUTER — Free FLUX.1-schnell / SDXL with Free HF Read Token
  static Future<String> _generateWithHuggingFace({
    required String prompt,
    required String hfToken,
    required int width,
    required int height,
    required int cancelToken,
    void Function(String msg, double progress)? onProgress,
  }) async {
    final token = hfToken.trim();
    if (token.isEmpty) {
      throw Exception(
        'Hugging Face token is empty — open AI Provider Settings and paste your free HF token (hf_...).',
      );
    }

    const models = [
      'black-forest-labs/FLUX.1-schnell',
      'stabilityai/stable-diffusion-xl-base-1.0',
    ];

    String lastErr = 'Unknown Hugging Face error';
    for (int mIdx = 0; mIdx < models.length; mIdx++) {
      if (_isCancelledFor(cancelToken)) throw Exception('Cancelled by user.');
      final modelId = models[mIdx];
      onProgress?.call(
        'Hugging Face ($modelId): Generating ${width}×$height...',
        0.22 + mIdx * 0.25,
      );

      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 25)
        ..userAgent = 'FFmpegStudioPro/2.0';
      _activeHttpClients.add(client);
      try {
        final uri = Uri.parse(
          'https://router.huggingface.co/hf-inference/models/$modelId',
        );
        final req = await client.postUrl(uri).timeout(const Duration(seconds: 65));
        req.headers.set('Authorization', 'Bearer $token');
        req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
        req.headers.set(HttpHeaders.acceptHeader, 'image/png');
        req.write(jsonEncode({
          'inputs': prompt,
          'parameters': {'width': width, 'height': height},
        }));
        final resp = await req.close().timeout(const Duration(seconds: 65));
        final bytes = <int>[];
        await for (final chunk in resp.timeout(const Duration(seconds: 65))) {
          if (_isCancelledFor(cancelToken)) throw Exception('Cancelled by user.');
          bytes.addAll(chunk);
        }

        if (resp.statusCode == 200) {
          onProgress?.call('Hugging Face: Validating & saving image...', 0.90);
          return await _saveValidatedImageBytes(bytes, 'free_hf');
        }
        final errBody = utf8.decode(bytes.take(260).toList(), allowMalformed: true).trim();
        lastErr = 'HTTP ${resp.statusCode} ($modelId): $errBody';
        if (resp.statusCode == 401 || resp.statusCode == 403) {
          throw Exception('Invalid/unauthorized Hugging Face token ($lastErr)');
        }
      } finally {
        try {
          client.close(force: true);
        } catch (_) {}
        _activeHttpClients.remove(client);
      }
    }
    throw Exception(lastErr);
  }

  /// 0.3 AI HORDE COMMUNITY — 100% Free Anonymous Async Queue + Cancelable Polling
  static Future<String> _generateWithAiHorde({
    required String prompt,
    required int width,
    required int height,
    required int cancelToken,
    void Function(String msg, double progress)? onProgress,
  }) async {
    const base = 'https://stablehorde.net/api/v2';
    const anonKey = '0000000000';
    const clientAgent = 'FFmpegStudioPro:2.0:desktop';

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 25)
      ..userAgent = 'FFmpegStudioPro/2.0';
    _activeHttpClients.add(client);

    try {
      onProgress?.call('AI Horde: Submitting free generation job (${width}×$height)...', 0.22);
      final submitReq = await client
          .postUrl(Uri.parse('$base/generate/async'))
          .timeout(const Duration(seconds: 30));
      submitReq.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      submitReq.headers.set('apikey', anonKey);
      submitReq.headers.set('Client-Agent', clientAgent);
      submitReq.write(jsonEncode({
        'prompt': prompt,
        'params': {
          'width': width,
          'height': height,
          'steps': 20,
          'cfg_scale': 7.0,
          'karras': true,
          'n': 1,
        },
        'nsfw': false,
        'censor_nsfw': true,
        'r2': true,
      }));

      final submitResp = await submitReq.close().timeout(const Duration(seconds: 30));
      final submitBody = await submitResp.transform(utf8.decoder).join();
      if (submitResp.statusCode < 200 || submitResp.statusCode >= 300) {
        throw Exception('AI Horde submit failed (HTTP ${submitResp.statusCode}): $submitBody');
      }
      final submitJson = jsonDecode(submitBody);
      final jobId = (submitJson is Map ? submitJson['id'] : null)?.toString() ?? '';
      if (jobId.isEmpty) {
        throw Exception('AI Horde did not return a job ID.');
      }

      bool isDone = false;
      try {
      for (int attempt = 0; attempt < 60; attempt++) {
        if (_isCancelledFor(cancelToken)) throw Exception('AI Horde generation cancelled.');
        await _delayCancelable(const Duration(seconds: 3), cancelToken);
        if (_isCancelledFor(cancelToken)) throw Exception('AI Horde generation cancelled.');

        final chkReq = await client
            .getUrl(Uri.parse('$base/generate/check/$jobId'))
            .timeout(const Duration(seconds: 20));
        chkReq.headers.set('Client-Agent', clientAgent);
        final chkResp = await chkReq.close().timeout(const Duration(seconds: 20));
        final chkBody = await chkResp.transform(utf8.decoder).join();
        if (chkResp.statusCode != 200) continue;

        final chkJson = jsonDecode(chkBody);
        if (chkJson is Map) {
          if (chkJson['faulted'] == true || chkJson['is_possible'] == false) {
            throw Exception('AI Horde job could not be fulfilled by workers.');
          }
          if (chkJson['done'] == true) {
            isDone = true;
            break;
          }
          final waitSec = chkJson['wait_time'] ?? '?';
          final qPos = chkJson['queue_position'] ?? 0;
          final prog = (0.28 + (attempt / 60.0) * 0.56).clamp(0.28, 0.84);
          onProgress?.call(
            'AI Horde: Queue #$qPos (~${waitSec}s left)...',
            prog,
          );
        }
      }
      } finally {
        if (!isDone && _isCancelledFor(cancelToken)) {
          _cancelAiHordeJobBestEffort(jobId);
        }
      }
      if (!isDone) {
        _cancelAiHordeJobBestEffort(jobId);
        throw Exception('AI Horde timed out waiting for a free worker.');
      }

      onProgress?.call('AI Horde: Downloading generated image...', 0.88);
      final stReq = await client
          .getUrl(Uri.parse('$base/generate/status/$jobId'))
          .timeout(const Duration(seconds: 25));
      stReq.headers.set('Client-Agent', clientAgent);
      final stResp = await stReq.close().timeout(const Duration(seconds: 25));
      final stBody = await stResp.transform(utf8.decoder).join();
      final stJson = jsonDecode(stBody);
      final gens = (stJson is Map) ? stJson['generations'] : null;
      if (gens is! List || gens.isEmpty || gens.first is! Map) {
        throw Exception('AI Horde returned no image generations.');
      }
      final imgField = (gens.first['img'] ?? '').toString().trim();
      if (imgField.isEmpty) {
        throw Exception('AI Horde returned empty image data.');
      }

      List<int> imgBytes;
      if (imgField.startsWith('http://') || imgField.startsWith('https://')) {
        final dlReq = await client.getUrl(Uri.parse(imgField)).timeout(const Duration(seconds: 35));
        final dlResp = await dlReq.close().timeout(const Duration(seconds: 35));
        if (dlResp.statusCode != 200) {
          await dlResp.drain<void>();
          throw Exception('AI Horde R2 download failed (HTTP ${dlResp.statusCode}).');
        }
        imgBytes = <int>[];
        await for (final ch in dlResp) {
          if (_isCancelledFor(cancelToken)) throw Exception('Cancelled by user.');
          imgBytes.addAll(ch);
        }
      } else {
        imgBytes = base64Decode(imgField);
      }

      return await _saveValidatedImageBytes(imgBytes, 'free_aihorde');
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
      _activeHttpClients.remove(client);
    }
  }

  /// 0.4 LOCAL OFFLINE STABLE-DIFFUSION.CPP — Runs on Intel Core i5 / 16GB RAM (No GPU / No Python)
  static Future<String> _generateWithLocalSdCpp({
    required String prompt,
    required int width,
    required int height,
    required int cancelToken,
    void Function(String msg, double progress)? onProgress,
  }) async {
    final exe = _findLocalSdCppExe();
    final model = _findLocalSdCppModelFile();
    if (exe == null || model == null) {
      throw Exception(
        'SD-Turbo Offline (sd.cpp) is not installed yet — click "Get" next to it in AI Studio → Offline AI Models.',
      );
    }

    final outPath = _newOutPng('free_sdcpp');
    final threads = math.max(2, Platform.numberOfProcessors - 1);

    onProgress?.call(
      'SD-Turbo Offline (sd.cpp): Rendering ${width}×$height on $threads CPU threads...',
      0.25,
    );

    final res = await _runProcess(
      exe.path,
      [
        '-m',
        model.path,
        '-p',
        prompt,
        '-W',
        '$width',
        '-H',
        '$height',
        '--steps',
        '4',
        '--cfg-scale',
        '1.0',
        '-t',
        '$threads',
        '-o',
        outPath,
      ],
      workingDirectory: exe.parent.path,
    );

    if (_isCancelledFor(cancelToken)) {
      throw Exception('Offline sd.cpp generation cancelled.');
    }
    if (res.exitCode != 0 || !File(outPath).existsSync()) {
      final err = res.stderr.toString().trim();
      throw Exception(
        'stable-diffusion.cpp failed (exit code ${res.exitCode})${err.isNotEmpty ? ": $err" : ""}',
      );
    }
    final bytes = await File(outPath).readAsBytes();
    if (_detectImageMagicExt(bytes) == null) {
      throw Exception('stable-diffusion.cpp produced an invalid output image.');
    }
    onProgress?.call('SD-Turbo Offline complete!', 0.95);
    return outPath;
  }

  /// 0.5 LOCAL WEBUI (Automatic1111 / Forge `/sdapi/v1/txt2img`)
  static Future<String> _generateWithLocalWebUi({
    required String prompt,
    required String serverUrl,
    required int width,
    required int height,
    required int cancelToken,
    void Function(String msg, double progress)? onProgress,
  }) async {
    var baseUrl = serverUrl.trim();
    if (baseUrl.isEmpty) {
      throw Exception(
        'Local WebUI URL is not set — open AI Provider Settings and enter e.g. http://127.0.0.1:7860',
      );
    }
    while (baseUrl.endsWith('/')) {
      baseUrl = baseUrl.substring(0, baseUrl.length - 1);
    }
    if (baseUrl.isEmpty) {
      throw Exception(
        'Local WebUI URL is invalid — enter e.g. http://127.0.0.1:7860',
      );
    }
    if (!baseUrl.startsWith('http://') && !baseUrl.startsWith('https://')) {
      baseUrl = 'http://$baseUrl';
    }

    onProgress?.call('Local WebUI: Generating ${width}×$height at $baseUrl...', 0.25);

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = 'FFmpegStudioPro/2.0';
    _activeHttpClients.add(client);
    try {
      final uri = Uri.parse('$baseUrl/sdapi/v1/txt2img');
      final req = await client.postUrl(uri).timeout(const Duration(seconds: 120));
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.write(jsonEncode({
        'prompt': prompt,
        'width': width,
        'height': height,
        'steps': 20,
        'cfg_scale': 7.0,
      }));
      final resp = await req.close().timeout(const Duration(seconds: 120));
      if (_isCancelledFor(cancelToken)) throw Exception('Cancelled by user.');
      final body = await resp
          .timeout(const Duration(seconds: 120))
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();
      if (resp.statusCode != 200) {
        throw Exception('Local WebUI error (HTTP ${resp.statusCode}): $body');
      }
      final j = jsonDecode(body);
      final images = (j is Map) ? j['images'] : null;
      if (images is! List || images.isEmpty) {
        throw Exception('Local WebUI returned no images.');
      }
      var b64 = images.first.toString().trim();
      final commaIdx = b64.indexOf(',');
      if (commaIdx != -1) b64 = b64.substring(commaIdx + 1);
      final bytes = base64Decode(b64);
      onProgress?.call('Local WebUI: Saving image...', 0.92);
      return await _saveValidatedImageBytes(bytes, 'free_local_webui');
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
      _activeHttpClients.remove(client);
    }
  }

  // ===========================================================================
  // 1. AI 2x / 4x UPSCALER & DETAIL RESTORATION (Real-ESRGAN NCNN + FFmpeg Pro)
  // ===========================================================================
  static Future<({String outputPath, bool usedNeuralModel})> upscaleImage(
    String inputPath, {
    int scale = 2,
    void Function(String status, double progress)? onProgress,
  }) async {
    final token = _beginTaskToken();
    final s = (scale == 4) ? 4 : 2;
    final outPath = _newOutPng('upscale_${s}x');

    // Priority 1: Native Real-ESRGAN NCNN binary if downloaded (realesrgan-x4plus requires -s 4)
    final esrganExe = resolveInstalledFile('realesrgan_ncnn');
    if (esrganExe != null) {
      onProgress?.call('Running Real-ESRGAN ${s}x Neural Upscaler...', 0.25);
      final exeDir = p.dirname(esrganExe);
      final esrganTarget = (s == 2) ? _newOutPng('upscale_esrgan_4x_tmp') : outPath;
      final res = await _runProcess(
        esrganExe,
        [
          '-i',
          inputPath,
          '-o',
          esrganTarget,
          '-s',
          '4',
          '-n',
          'realesrgan-x4plus',
          '-f',
          'png',
        ],
        workingDirectory: exeDir,
      );
      if (_isCancelledFor(token)) {
        try {
          if (File(esrganTarget).existsSync()) File(esrganTarget).deleteSync();
        } catch (_) {}
        throw Exception('Upscale cancelled.');
      }
      if (res.exitCode == 0 && File(esrganTarget).existsSync()) {
        if (s == 2) {
          final dsRes = await _runProcess(
            FFmpegService.ffmpegPath,
            [
              '-y',
              '-i',
              esrganTarget,
              '-vf',
              'format=rgba,scale=iw/2:ih/2:flags=lanczos',
              '-frames:v',
              '1',
              outPath,
            ],
          );
          try {
            if (File(esrganTarget).existsSync()) File(esrganTarget).deleteSync();
          } catch (_) {}
          if (dsRes.exitCode == 0 && File(outPath).existsSync()) {
            onProgress?.call('Real-ESRGAN 2x Upscale complete!', 1.0);
            return (outputPath: outPath, usedNeuralModel: true);
          }
        } else {
          onProgress?.call('Real-ESRGAN 4x Upscale complete!', 1.0);
          return (outputPath: outPath, usedNeuralModel: true);
        }
      }
    }

    if (_isCancelledFor(token)) throw Exception('Upscale cancelled.');

    // Priority 2: Alpha-Preserving High-Detail Lanczos + Adaptive Unsharp + Clean Denoise FFmpeg Pipeline
    onProgress?.call('Upscaling ${s}x with Pro Lanczos + Detail Sharpen...', 0.35);
    final fc =
        '[0:v]format=rgba,split[rgb_in][a_in];'
        '[rgb_in]format=yuv444p,hqdn3d=1.2:1.2:3:3,'
        'scale=iw*$s:ih*$s:flags=lanczos+accurate_rnd+full_chroma_int,'
        'unsharp=5:5:0.95:5:5:0.0,eq=contrast=1.03:saturation=1.04,format=rgb24[rgb_out];'
        '[a_in]alphaextract,scale=iw*$s:ih*$s:flags=lanczos[a_out];'
        '[rgb_out][a_out]alphamerge';
    final res = await _runProcess(
      FFmpegService.ffmpegPath,
      ['-y', '-i', inputPath, '-filter_complex', fc, '-frames:v', '1', outPath],
    );
    if (res.exitCode != 0 || !File(outPath).existsSync()) {
      throw Exception('Upscale failed: ${res.stderr}');
    }
    onProgress?.call('${s}x HD Upscale ready!', 1.0);
    return (outputPath: outPath, usedNeuralModel: false);
  }

  // ===========================================================================
  // 2. AI LOW-LIGHT & STUDIO AUTO RELIGHT
  // ===========================================================================
  static Future<String> aiLowLightRelight(
    String inputPath, {
    double strength = 0.78,
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    onProgress?.call('Analyzing exposure & shadows for AI Studio Relight...', 0.22);
    final outPath = _newOutPng('relight');

    final st = strength.clamp(0.15, 1.0);
    final gamma = (1.0 + st * 0.32).toStringAsFixed(2);
    final bright = (st * 0.045).toStringAsFixed(3);
    final cont = (1.0 + st * 0.11).toStringAsFixed(2);
    final sat = (1.0 + st * 0.14).toStringAsFixed(2);
    // Smooth studio S-curve shadow lift + highlight preservation + chroma denoise (Alpha-preserving!)
    final shadowLift = (0.16 + st * 0.09).toStringAsFixed(2);
    final midLift = (0.50 + st * 0.07).toStringAsFixed(2);
    final fc =
        '[0:v]format=rgba,split[rgb_in][a_in];'
        '[rgb_in]format=yuv444p,hqdn3d=1.5:1.5:3:3,'
        'curves=all=\'0/0 0.12/$shadowLift 0.50/$midLift 0.88/0.92 1/1\','
        'eq=gamma=$gamma:brightness=$bright:contrast=$cont:saturation=$sat,'
        'unsharp=5:5:0.45:5:5:0.0,format=rgb24[rgb_out];'
        '[a_in]alphaextract[a_out];'
        '[rgb_out][a_out]alphamerge';

    onProgress?.call('Applying studio shadow-lift & lighting balance...', 0.55);
    final res = await _runProcess(
      FFmpegService.ffmpegPath,
      ['-y', '-i', inputPath, '-filter_complex', fc, '-frames:v', '1', outPath],
    );
    if (res.exitCode != 0 || !File(outPath).existsSync()) {
      throw Exception('AI Relight failed: ${res.stderr}');
    }
    onProgress?.call('AI Low-Light Studio Relight applied!', 1.0);
    return outPath;
  }

  // ===========================================================================
  // 3. AI MAGIC ERASER / OBJECT REMOVE (Gemini API -> Local Inpaint Fallback)
  // ===========================================================================
  static Future<({String outputPath, String engineLabel})> magicEraseObject(
    String inputPath,
    String maskPngPath, {
    String? promptHint,
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();

    // Priority 1: Cloud Gemini Image Inpainting (photorealistic reconstruction if key set!)
    if (AiToolsService.geminiApiKey.trim().isNotEmpty) {
      try {
        onProgress?.call('AI Magic Eraser: Reconstructing background cleanly...', 0.28);
        final cloudOut = await _callGeminiImageEdit(
          imagePaths: [inputPath, maskPngPath],
          prompt:
              'Image 1 is the original photo. Image 2 is a binary mask where WHITE marks the unwanted object/region to completely erase. '
              'Remove everything inside the WHITE masked area cleanly and reconstruct natural, seamless background texture, lighting, and perspective matching the surrounding pixels. '
              'Keep all unmasked areas 100% identical.${promptHint != null && promptHint.trim().isNotEmpty ? " Extra hint: $promptHint" : ""}',
          outPrefix: 'magic_erase_ai',
        );
        if (cloudOut != null && File(cloudOut).existsSync()) {
          onProgress?.call('AI Magic Eraser complete (Cloud AI)!', 1.0);
          return (outputPath: cloudOut, engineLabel: 'Gemini AI Inpaint');
        }
      } catch (e) {
        lastCloudFallbackError = '$e';
        onProgress?.call(
          'Cloud erase failed ($e) — using Local Content-Aware Eraser...',
          0.42,
        );
      }
    }

    if (_cancelRequested) throw Exception('Magic Eraser cancelled.');

    // Priority 2: Offline LaMa Neural ONNX Inpainting (when lama_onnx + local ONNX Runtime available!)
    final lamaOnnxPath = resolveInstalledFile('lama_onnx');
    if (lamaOnnxPath != null) {
      onProgress?.call('Running Offline LaMa Neural ONNX Inpainter...', 0.42);
      final lamaOut = _newOutPng('magic_erase_lama');
      final ok = await _tryRunOnnxBridge(
        'lama',
        [lamaOnnxPath, inputPath, maskPngPath, lamaOut],
      );
      if (_cancelRequested) throw Exception('Magic Eraser cancelled.');
      if (ok && File(lamaOut).existsSync() && File(lamaOut).lengthSync() > 256) {
        onProgress?.call('Magic Eraser complete (LaMa Neural ONNX)!', 1.0);
        return (outputPath: lamaOut, engineLabel: 'LaMa Neural ONNX');
      }
    }

    // Priority 3: Instant Offline Content-Aware Masked Fill via FFmpeg `removelogo`
    onProgress?.call('Running Local Content-Aware Magic Eraser...', 0.45);
    final outPath = _newOutPng('magic_erase_local');
    final escapedMask = maskPngPath
        .replaceAll('\\', '/')
        .replaceAll(':', '\\:')
        .replaceAll("'", r"'\''");
    final res = await _runProcess(
      FFmpegService.ffmpegPath,
      [
        '-y',
        '-i',
        inputPath,
        '-vf',
        "removelogo='$escapedMask'",
        '-frames:v',
        '1',
        outPath,
      ],
    );
    if (_cancelRequested) throw Exception('Magic Eraser cancelled.');
    if (res.exitCode == 0 && File(outPath).existsSync()) {
      onProgress?.call('Magic Eraser complete (Local Content-Aware)!', 1.0);
      return (outputPath: outPath, engineLabel: 'Local Content-Aware');
    }

    // Priority 3: Soft radial-blur masked blend fallback (with scale2ref to prevent size mismatch)
    final fbRes = await _runProcess(
      FFmpegService.ffmpegPath,
      [
        '-y',
        '-i',
        inputPath,
        '-i',
        maskPngPath,
        '-filter_complex',
        '[1:v][0:v]scale2ref[m_raw][base];[base]split[orig][for_bl];[for_bl]gblur=sigma=22[bl];[m_raw]format=gray,gblur=sigma=4[m];[bl][m]alphamerge[patch];[orig][patch]overlay=0:0',
        '-frames:v',
        '1',
        outPath,
      ],
    );
    if (fbRes.exitCode != 0 || !File(outPath).existsSync()) {
      throw Exception('Magic Eraser failed: ${fbRes.stderr}');
    }
    onProgress?.call('Magic Eraser complete!', 1.0);
    return (outputPath: outPath, engineLabel: 'Soft Inpaint Fill');
  }

  // ===========================================================================
  // 4. 1-CLICK SMART SELECT SUBJECT & TEXT BEHIND SUBJECT / DSLR DEPTH BOKEH
  // ===========================================================================
  static Future<String> smartSelectSubjectCutout(
    String inputPath, {
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    onProgress?.call('AI Smart Select: Detecting subject silhouette...', 0.18);
    final samPath = resolveInstalledFile('mobilesam_onnx');
    if (samPath != null) {
      final samOut = _newOutPng('mobilesam_cutout');
      final ok = await _tryRunOnnxBridge('mobilesam', [samPath, inputPath, samOut]);
      if (ok && File(samOut).existsSync() && File(samOut).lengthSync() > 512) {
        onProgress?.call('MobileSAM ONNX Subject Cutout ready!', 1.0);
        return samOut;
      }
    }
    return AiToolsService.removeImageBackground(
      inputPath,
      onProgress: (msg, prog) => onProgress?.call(msg, prog),
    );
  }

  static Future<({String blurredBgPath, String foregroundSubjectPath})>
      buildDepthBokehAndSubjectSplit(
    String inputPath, {
    double bokehSigma = 18.0,
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    onProgress?.call('Step 1/2: Separating foreground subject...', 0.15);
    final subjectPath = await smartSelectSubjectCutout(
      inputPath,
      onProgress: (msg, prog) => onProgress?.call(msg, 0.15 + prog * 0.50),
    );

    onProgress?.call('Step 2/2: Rendering DSLR Depth Bokeh background...', 0.72);
    final bgOut = _newOutPng('depth_bokeh_bg');
    final sig = bokehSigma.clamp(4.0, 45.0).toStringAsFixed(1);

    // True Depth-Map Variable DSLR Bokeh if Depth Anything V2 ONNX is installed & ONNX Runtime available!
    final depthOnnx = resolveInstalledFile('depth_anything_v2');
    if (depthOnnx != null) {
      final depthMapPng = _newOutPng('depth_v2_map');
      final depthOk = await _tryRunOnnxBridge(
        'depth',
        [depthOnnx, inputPath, depthMapPng],
      );
      if (depthOk && File(depthMapPng).existsSync()) {
        // Near plane stays sharper, far plane gets full DSLR bokeh sigma!
        final depthRes = await _runProcess(
          FFmpegService.ffmpegPath,
          [
            '-y',
            '-i',
            inputPath,
            '-i',
            depthMapPng,
            '-filter_complex',
            '[0:v]split[sharp][for_blur];'
                '[for_blur]gblur=sigma=$sig,eq=brightness=-0.04:contrast=1.06:saturation=1.08[blurred];'
                '[1:v][0:v]scale2ref[d_raw][sharp_ref];'
                '[d_raw]format=gray,negate,curves=all=\'0/0 0.35/0.55 1/1\'[far_mask];'
                '[blurred][far_mask]alphamerge[far_bokeh];'
                '[sharp_ref][far_bokeh]overlay=0:0',
            '-frames:v',
            '1',
            bgOut,
          ],
        );
        try {
          if (File(depthMapPng).existsSync()) File(depthMapPng).deleteSync();
        } catch (_) {}
        if (depthRes.exitCode == 0 && File(bgOut).existsSync()) {
          onProgress?.call('Depth Anything V2 DSLR Bokeh + Subject ready!', 1.0);
          return (blurredBgPath: bgOut, foregroundSubjectPath: subjectPath);
        }
      }
    }

    final res = await _runProcess(
      FFmpegService.ffmpegPath,
      [
        '-y',
        '-i',
        inputPath,
        '-vf',
        'gblur=sigma=$sig,eq=brightness=-0.04:contrast=1.06:saturation=1.08',
        '-frames:v',
        '1',
        bgOut,
      ],
    );
    if (res.exitCode != 0 || !File(bgOut).existsSync()) {
      throw Exception('Depth Bokeh render failed: ${res.stderr}');
    }
    onProgress?.call('Depth Bokeh + Foreground Subject ready!', 1.0);
    return (blurredBgPath: bgOut, foregroundSubjectPath: subjectPath);
  }

  // ===========================================================================
  // 5. CLOUD GENERATIVE FILL (Photoshop Firefly Style)
  // ===========================================================================
  static Future<String> generativeFill(
    String inputPath,
    String maskPngPath, {
    required String prompt,
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    if (AiToolsService.geminiApiKey.trim().isEmpty) {
      throw Exception(
        'Gemini API Key required for Cloud Generative Fill. Add your free Gemini API key in the AI Studio tab.',
      );
    }
    onProgress?.call('AI Generative Fill: Generating "$prompt"...', 0.28);
    final out = await _callGeminiImageEdit(
      imagePaths: [inputPath, maskPngPath],
      prompt:
          'Image 1 is the base image. Image 2 is a binary mask where WHITE shows the exact target region to replace/fill. '
          'Generate and seamlessly blend the following inside ONLY the WHITE masked region, matching lighting, shadows, perspective, and color grading: $prompt. '
          'Do NOT alter the black unmasked regions.',
      outPrefix: 'gen_fill',
    );
    if (out == null || !File(out).existsSync()) {
      throw Exception('Gemini Generative Fill did not return an image. Check API key or try another prompt.');
    }
    onProgress?.call('AI Generative Fill applied!', 1.0);
    return out;
  }

  // ===========================================================================
  // 6. AI GENERATIVE EXPAND / OUTPAINTING (1:1 -> 16:9 / 9:16)
  // ===========================================================================
  static Future<({String outputPath, bool usedCloudAi})> generativeExpand(
    String inputPath, {
    required int targetWidth,
    required int targetHeight,
    String prompt = '',
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    final tw = targetWidth.clamp(256, 3840);
    final th = targetHeight.clamp(256, 3840);

    // Prepare centered padded canvas so Cloud AI sees exact empty borders to extend
    final paddedPath = _newOutPng('expand_pad');
    onProgress?.call('Preparing ${tw}x$th Outpaint Canvas...', 0.18);
    final padRes = await _runProcess(
      FFmpegService.ffmpegPath,
      [
        '-y',
        '-i',
        inputPath,
        '-vf',
        'scale=$tw:$th:force_original_aspect_ratio=decrease:flags=lanczos,'
            'pad=$tw:$th:(ow-iw)/2:(oh-ih)/2:color=0x00FF00',
        '-frames:v',
        '1',
        paddedPath,
      ],
    );

    if (AiToolsService.geminiApiKey.trim().isNotEmpty &&
        padRes.exitCode == 0 &&
        File(paddedPath).existsSync()) {
      try {
        onProgress?.call('AI Generative Expand: Outpainting borders (${tw}x$th)...', 0.42);
        final out = await _callGeminiImageEdit(
          imagePaths: [paddedPath],
          prompt:
              'Outpaint and naturally extend this photo to completely fill all solid bright-green (#00FF00) border areas. '
              'Continue the scene, background, lighting, and textures seamlessly with zero green remaining and keep the central original image intact.'
              '${prompt.trim().isNotEmpty ? " Scene direction: $prompt" : ""}',
          outPrefix: 'gen_expand_ai',
        );
        if (out != null && File(out).existsSync()) {
          final finalSized = _newOutPng('gen_expand_sized');
          await _runProcess(
            FFmpegService.ffmpegPath,
            [
              '-y',
              '-i',
              out,
              '-vf',
              'scale=$tw:$th:flags=lanczos',
              '-frames:v',
              '1',
              finalSized,
            ],
          );
          if (File(finalSized).existsSync()) {
            onProgress?.call('AI Generative Expand complete (${tw}x$th)!', 1.0);
            return (outputPath: finalSized, usedCloudAi: true);
          }
          onProgress?.call('AI Generative Expand complete!', 1.0);
          return (outputPath: out, usedCloudAi: true);
        }
      } catch (_) {}
    }

    // Smart Offline Studio Ambient Fill Expand fallback (never fails!)
    onProgress?.call('Expanding canvas (${tw}x$th) with Smart Ambient Fill...', 0.60);
    final outPath = _newOutPng('expand_ambient');
    final fbRes = await _runProcess(
      FFmpegService.ffmpegPath,
      [
        '-y',
        '-i',
        inputPath,
        '-filter_complex',
        '[0:v]scale=$tw:$th:force_original_aspect_ratio=increase,crop=$tw:$th,gblur=sigma=32,eq=brightness=-0.05[bg];'
            '[0:v]scale=$tw:$th:force_original_aspect_ratio=decrease:flags=lanczos[fg];'
            '[bg][fg]overlay=(W-w)/2:(H-h)/2',
        '-frames:v',
        '1',
        outPath,
      ],
    );
    if (fbRes.exitCode != 0 || !File(outPath).existsSync()) {
      throw Exception('Generative Expand failed: ${fbRes.stderr}');
    }
    onProgress?.call('Canvas expanded to ${tw}x$th!', 1.0);
    return (outputPath: outPath, usedCloudAi: false);
  }

  // ===========================================================================
  // 7. AI STUDIO BACKGROUND GENERATOR
  // ===========================================================================
  static Future<({String outputPath, bool usedCloudAi})> generateStudioBackground({
    required String prompt,
    int width = 1920,
    int height = 1080,
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    final w = width.clamp(256, 3840);
    final h = height.clamp(256, 3840);
    final cleanPrompt = prompt.trim().isEmpty
        ? 'luxury dark moody studio photography backdrop with soft rim spotlight and subtle bokeh'
        : prompt.trim();

    final prov = freeGenSettings.selectedProvider;
    final canUseProvider = prov != 'gemini' || AiToolsService.geminiApiKey.trim().isNotEmpty;
    if (canUseProvider) {
      try {
        final genRes = await generateFreeImage(
          prompt:
              'Clean professional high-resolution photography background backdrop with NO people and NO text: $cleanPrompt. '
              'Cinematic studio lighting, ready for placing a foreground subject or product.',
          targetWidth: w,
          targetHeight: h,
          providerOverride: prov,
          allowHordeFallback: true,
          onProgress: onProgress,
        );
        if (File(genRes.outputPath).existsSync()) {
          final resized = _newOutPng('studio_bg_sized');
          await _runProcess(
            FFmpegService.ffmpegPath,
            [
              '-y',
              '-i',
              genRes.outputPath,
              '-vf',
              'scale=$w:$h:force_original_aspect_ratio=increase:flags=lanczos,crop=$w:$h',
              '-frames:v',
              '1',
              resized,
            ],
          );
          if (File(resized).existsSync()) {
            onProgress?.call('AI Studio Background ready (${genRes.engineLabel})!', 1.0);
            return (outputPath: resized, usedCloudAi: true);
          }
          onProgress?.call('AI Studio Background ready (${genRes.engineLabel})!', 1.0);
          return (outputPath: genRes.outputPath, usedCloudAi: true);
        }
      } catch (e) {
        lastCloudFallbackError = '$e';
        onProgress?.call(
          'AI backdrop unavailable ($e) — crafting Procedural Studio Backdrop...',
          0.52,
        );
      }
    }

    // Offline Procedural Studio Spotlight Backdrop matching prompt mood keywords
    onProgress?.call('Crafting Procedural Studio Lighting Backdrop...', 0.55);
    final low = cleanPrompt.toLowerCase();
    String c1 = '0x0F172A';
    String c2 = '0x1E293B';
    if (low.contains('neon') || low.contains('cyber') || low.contains('purple')) {
      c1 = '0x1E1B4B';
      c2 = '0x581C87';
    } else if (low.contains('gold') || low.contains('warm') || low.contains('luxury') || low.contains('sunset')) {
      c1 = '0x29180B';
      c2 = '0x78350F';
    } else if (low.contains('green') || low.contains('nature') || low.contains('emerald')) {
      c1 = '0x052E16';
      c2 = '0x065F46';
    } else if (low.contains('red') || low.contains('fire') || low.contains('dramatic')) {
      c1 = '0x2B0A0A';
      c2 = '0x7F1D1D';
    } else if (low.contains('white') || low.contains('minimal') || low.contains('marble') || low.contains('clean')) {
      c1 = '0xE2E8F0';
      c2 = '0xCBD5E1';
    } else if (low.contains('blue') || low.contains('cyan') || low.contains('tech')) {
      c1 = '0x082F49';
      c2 = '0x0E7490';
    }
    final outPath = _newOutPng('studio_bg_proc');
    final res = await _runProcess(
      FFmpegService.ffmpegPath,
      [
        '-y',
        '-f',
        'lavfi',
        '-i',
        'gradients=s=${w}x$h:c0=$c2:c1=$c1:x0=${w ~/ 2}:y0=${h ~/ 3}:x1=${w ~/ 2}:y1=$h:type=radial',
        '-vf',
        'vignette=PI/4',
        '-frames:v',
        '1',
        outPath,
      ],
    );
    if (res.exitCode != 0 || !File(outPath).existsSync()) {
      // Fallback simple solid + vignette if FFmpeg build lacks gradients filter
      final fbRes = await _runProcess(
        FFmpegService.ffmpegPath,
        [
          '-y',
          '-f',
          'lavfi',
          '-i',
          'color=c=$c1:s=${w}x$h',
          '-vf',
          'vignette=PI/3.5',
          '-frames:v',
          '1',
          outPath,
        ],
      );
      if (fbRes.exitCode != 0 || !File(outPath).existsSync()) {
        throw Exception('Studio Backdrop generation failed: ${fbRes.stderr}');
      }
    }
    onProgress?.call('Studio Backdrop generated!', 1.0);
    return (outputPath: outPath, usedCloudAi: false);
  }

  // ===========================================================================
  // 8. AI THUMBNAIL & LAYOUT ASSISTANT (Vision -> Urdu/EN Titles + Palette)
  // ===========================================================================
  static Future<AiThumbnailSuggestion> analyzeThumbnailAssistant(
    String imagePath, {
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    onProgress?.call('AI Thumbnail Assistant: Analyzing composition & hooks...', 0.25);

    if (AiToolsService.geminiApiKey.trim().isNotEmpty &&
        File(imagePath).existsSync()) {
      try {
        final rawText = await _callGeminiTextOrVision(
          prompt:
              'You are a top YouTube Thumbnail designer. Inspect this image and return ONLY valid JSON (no markdown fences) with:\n'
              '{"englishTitles": ["3 short punchy 2-4 word viral thumbnail titles in ALL CAPS"], '
              '"urduTitles": ["3 short catchy 2-4 word Urdu thumbnail headlines in Urdu script"], '
              '"textColorHex": "#FACC15", "strokeColorHex": "#000000", "accentColorHex": "#22D3EE", '
              '"layoutTip": "One concise sentence on subject/text placement"}',
          imagePath: imagePath,
        );
        final parsed = _extractJsonObject(rawText);
        if (parsed != null) {
          final en = (parsed['englishTitles'] is List)
              ? (parsed['englishTitles'] as List).map((e) => '$e').toList()
              : <String>[];
          final ur = (parsed['urduTitles'] is List)
              ? (parsed['urduTitles'] as List).map((e) => '$e').toList()
              : <String>[];
          onProgress?.call('AI Thumbnail ideas ready!', 1.0);
          return AiThumbnailSuggestion(
            englishTitles: en.isEmpty
                ? const ['INSANE RESULT!', 'WATCH THIS NOW', 'NEXT LEVEL PRO']
                : en,
            urduTitles: ur.isEmpty
                ? const ['حیرت انگیز رزلٹ!', 'مکمل طریقہ دیکھیں', 'سب سے بہترین!']
                : ur,
            textColorValue: _parseHexColor('${parsed['textColorHex']}', 0xFFFACC15),
            strokeColorValue: _parseHexColor('${parsed['strokeColorHex']}', 0xFF000000),
            accentColorValue: _parseHexColor('${parsed['accentColorHex']}', 0xFF22D3EE),
            layoutTip: (parsed['layoutTip'] ?? 'Place bold headline behind subject with high contrast stroke.').toString(),
            usedCloudAi: true,
          );
        }
      } catch (_) {}
    }

    onProgress?.call('Thumbnail Assistant presets ready!', 1.0);
    return const AiThumbnailSuggestion(
      englishTitles: ['UNBELIEVABLE!', 'PRO SECRET REVEALED', 'GAME CHANGER'],
      urduTitles: ['حیرت انگیز تبدیلی!', 'کمال کا رزلٹ دیکھیں', 'اصلی راز جانیں'],
      textColorValue: 0xFFFACC15,
      strokeColorValue: 0xFF000000,
      accentColorValue: 0xFF22D3EE,
      layoutTip:
          'Tip: Put bold 2-3 word headline on the open side or behind the subject with dark outline + drop shadow.',
      usedCloudAi: false,
    );
  }

  // ===========================================================================
  // 9. AI EDIT TEXT INSIDE IMAGE (Gemini Vision OCR -> Normalized Text Boxes)
  // ===========================================================================
  static Future<List<AiDetectedTextBlock>> detectTextRegionsForEdit(
    String imagePath, {
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    if (AiToolsService.geminiApiKey.trim().isEmpty) {
      throw Exception(
        'Gemini API Key required for AI Image Text Detection (OCR). Add your key in the AI Studio tab.',
      );
    }
    onProgress?.call('AI OCR: Scanning image for editable text blocks...', 0.30);
    final raw = await _callGeminiTextOrVision(
      prompt:
          'Detect every visible text headline/phrase inside this image. Return ONLY valid JSON (no markdown) as:\n'
          '{"blocks":[{"text":"exact text","x":0.5,"y":0.2,"w":0.4,"h":0.12,"colorHex":"#FFFFFF","isRtl":false}]}\n'
          'Where x,y are center coordinates normalized 0..1, and w,h are box width/height normalized 0..1.',
      imagePath: imagePath,
    );
    final parsed = _extractJsonObject(raw);
    final out = <AiDetectedTextBlock>[];
    if (parsed != null && parsed['blocks'] is List) {
      for (final item in (parsed['blocks'] as List)) {
        if (item is! Map) continue;
        final txt = (item['text'] ?? '').toString().trim();
        if (txt.isEmpty) continue;
        final x = _num(item['x'], 0.5).clamp(0.05, 0.95);
        final y = _num(item['y'], 0.5).clamp(0.05, 0.95);
        final w = _num(item['w'], 0.35).clamp(0.06, 0.95);
        final h = _num(item['h'], 0.10).clamp(0.04, 0.50);
        final rtl = item['isRtl'] == true || RegExp(r'[\u0600-\u06FF]').hasMatch(txt);
        out.add(AiDetectedTextBlock(
          text: txt,
          xFrac: x,
          yFrac: y,
          wFrac: w,
          hFrac: h,
          colorValue: _parseHexColor('${item['colorHex']}', 0xFFFFFFFF),
          isRtl: rtl,
        ));
      }
    }
    onProgress?.call('Detected ${out.length} editable text block(s)!', 1.0);
    return out;
  }

  // ===========================================================================
  // 10. AI PROMPT COMMAND BAR (Natural-Language Urdu + English Editor!)
  // ===========================================================================
  static Future<AiCommandPlan> interpretCommandBarPrompt(
    String userPrompt, {
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    final q = userPrompt.trim();
    if (q.isEmpty) {
      return const AiCommandPlan(summary: 'Type an edit command first.');
    }

    // 1. Try Cloud Gemini Interpreter if API key is configured for nuanced multi-step prompts
    if (AiToolsService.geminiApiKey.trim().isNotEmpty) {
      try {
        onProgress?.call('AI Command Bar: Understanding "$q"...', 0.35);
        final raw = await _callGeminiTextOrVision(
          prompt:
              'Convert this image editing instruction (Urdu or English) into ONLY valid JSON (no markdown) with ONLY the relevant keys:\n'
              '{"summary":"short description","brightness":0.0,"contrast":1.0,"saturation":1.0,"warmth":0.0,'
              '"highlights":0.0,"shadows":0.0,"vignette":0.0,"sharpen":0.0,'
              '"lutId":null,"canvasBgMode":null,"canvasBgBlur":null,'
              '"runRemoveBg":false,"runAutoEnhance":false,"runRelight":false,"runTextBehindSubject":false,'
              '"upscaleFactor":0,"enableDropShadow":false,"enableContactShadow":false,'
              '"studioBgPrompt":null,"addTextHeadline":null}\n'
              'Allowed lutId values: "teal_orange","cinematic_warm","moody_film","vibrant_pop","vintage_70s","noir_bw".\n'
              'Allowed canvasBgMode values: "transparent","blur","solid","gradient".\n'
              'Ranges: brightness -0.4..0.4, contrast 0.6..1.7, saturation 0.0..2.0, warmth -0.8..0.8, vignette 0..0.9, sharpen 0..1.0.\n'
              'User instruction: $q',
        );
        final obj = _extractJsonObject(raw);
        if (obj != null) {
          final plan = AiCommandPlan(
            summary: (obj['summary'] ?? 'Applied AI edit command').toString(),
            brightness: _optNum(obj['brightness'])?.clamp(-0.5, 0.5),
            contrast: _optNum(obj['contrast'])?.clamp(0.5, 1.8),
            saturation: _optNum(obj['saturation'])?.clamp(0.0, 2.2),
            warmth: _optNum(obj['warmth'])?.clamp(-1.0, 1.0),
            highlights: _optNum(obj['highlights'])?.clamp(-1.0, 1.0),
            shadows: _optNum(obj['shadows'])?.clamp(-1.0, 1.0),
            vignette: _optNum(obj['vignette'])?.clamp(0.0, 1.0),
            sharpen: _optNum(obj['sharpen'])?.clamp(0.0, 1.0),
            lutId: obj['lutId']?.toString(),
            canvasBgMode: obj['canvasBgMode']?.toString(),
            canvasBgBlur: _optNum(obj['canvasBgBlur'])?.clamp(4.0, 60.0),
            runRemoveBg: obj['runRemoveBg'] == true,
            runAutoEnhance: obj['runAutoEnhance'] == true,
            runRelight: obj['runRelight'] == true,
            runTextBehindSubject: obj['runTextBehindSubject'] == true,
            upscaleFactor: (obj['upscaleFactor'] is num)
                ? (obj['upscaleFactor'] as num).toInt()
                : 0,
            enableDropShadow: obj['enableDropShadow'] == true,
            enableContactShadow: obj['enableContactShadow'] == true,
            studioBgPrompt: obj['studioBgPrompt']?.toString(),
            addTextHeadline: obj['addTextHeadline']?.toString(),
            usedCloudAi: true,
          );
          if (plan.hasAnyChange) {
            onProgress?.call(plan.summary, 1.0);
            return plan;
          }
        }
      } catch (_) {}
    }

    // 2. Ultra-Fast Built-in Bilingual (Urdu + English) Offline Command Parser
    final low = q.toLowerCase();
    double? bright, cont, sat, warm, vig, sharp, bgBlur;
    String? bgMode, lut, studioBg;
    bool remBg = false, autoEnh = false, relight = false, behind = false, dropS = false, contactS = false;
    int upscale = 0;
    final notes = <String>[];

    if (low.contains('remove bg') ||
        low.contains('remove background') ||
        low.contains('cutout') ||
        q.contains('بیک گراؤنڈ ہٹا') ||
        q.contains('بیک گراؤنڈ ریمو')) {
      remBg = true;
      notes.add('Remove BG');
    }
    if (low.contains('blur') || low.contains('bokeh') || q.contains('بلر')) {
      bgMode = 'blur';
      bgBlur = 24.0;
      notes.add('Blur BG');
    }
    if (low.contains('behind') || q.contains('پیچھے ٹیکسٹ') || q.contains('ٹیکسٹ پیچھے')) {
      behind = true;
      notes.add('Text Behind Subject');
    }
    if (RegExp(r'\b(upscale|4k|hd|4x|2x)\b').hasMatch(low) || q.contains('کلیئر')) {
      upscale = low.contains('4x') || low.contains('4k') ? 4 : 2;
      notes.add('Upscale ${upscale}x');
    }
    if (low.contains('relight') || low.contains('low light') || q.contains('روشنی')) {
      relight = true;
      notes.add('AI Relight');
    }
    if (low.contains('bright') || q.contains('چمک') || q.contains('برائٹ')) {
      bright = 0.14;
      notes.add('Brighten');
    }
    if (low.contains('dark') || low.contains('moody') || q.contains('ڈارک')) {
      bright = -0.10;
      cont = 1.24;
      vig = 0.45;
      notes.add('Moody Dark');
    }
    if (low.contains('contrast') || q.contains('کنٹراسٹ')) {
      cont = 1.28;
      notes.add('Contrast +');
    }
    if (low.contains('warm') || low.contains('golden') || low.contains('cinematic') || q.contains('سنیما')) {
      warm = 0.35;
      cont = cont ?? 1.18;
      sat = 1.16;
      vig = vig ?? 0.30;
      notes.add('Warm Cinematic');
    }
    if (low.contains('cool') || low.contains('blue') || low.contains('cold')) {
      warm = -0.35;
      notes.add('Cool Tone');
    }
    if (low.contains('b&w') || low.contains('black and white') || low.contains('noir') || q.contains('بلیک اینڈ وائٹ')) {
      sat = 0.0;
      cont = 1.25;
      notes.add('B&W Noir');
    }
    if (low.contains('vivid') || low.contains('pop') || low.contains('thumbnail') || q.contains('تھمب نیل')) {
      cont = cont ?? 1.22;
      sat = sat ?? 1.32;
      sharp = 0.45;
      dropS = true;
      notes.add('Thumbnail Pop');
    }
    if (low.contains('sharp') || q.contains('شارپ')) {
      sharp = 0.60;
      notes.add('Sharpen');
    }
    if (low.contains('vignette')) {
      vig = 0.50;
      notes.add('Vignette');
    }
    if (low.contains('shadow') || q.contains('شیڈو')) {
      dropS = true;
      contactS = true;
      notes.add('Shadow');
    }
    if (low.contains('studio') && (low.contains('background') || low.contains('bg') || q.contains('بیک گراؤنڈ'))) {
      studioBg = q;
      notes.add('Studio BG');
    }
    if (notes.isEmpty) {
      autoEnh = true;
      notes.add('Auto Enhance');
    }

    final summary = 'Applied: ${notes.join(" + ")}';
    onProgress?.call(summary, 1.0);
    return AiCommandPlan(
      summary: summary,
      brightness: bright,
      contrast: cont,
      saturation: sat,
      warmth: warm,
      vignette: vig,
      sharpen: sharp,
      lutId: lut,
      canvasBgMode: bgMode,
      canvasBgBlur: bgBlur,
      runRemoveBg: remBg,
      runAutoEnhance: autoEnh,
      runRelight: relight,
      runTextBehindSubject: behind,
      upscaleFactor: upscale,
      enableDropShadow: dropS,
      enableContactShadow: contactS,
      studioBgPrompt: studioBg,
      usedCloudAi: false,
    );
  }

  // ===========================================================================
  // INTERNAL GEMINI REST HELPERS (Pure dart:io HttpClient — zero extra packages!)
  // ===========================================================================
  static Future<String> _callGeminiTextOrVision({
    required String prompt,
    String? imagePath,
  }) async {
    final key = AiToolsService.geminiApiKey.trim();
    if (key.isEmpty) throw Exception('Gemini API Key is not configured.');

    final parts = <Map<String, dynamic>>[
      {'text': prompt},
    ];
    if (imagePath != null) {
      if (!File(imagePath).existsSync()) {
        throw Exception('Input image file not found: $imagePath');
      }
      final bytes = await File(imagePath).readAsBytes();
      final magic = _detectImageMagicExt(bytes);
      final ext = p.extension(imagePath).toLowerCase();
      final mime = (magic == 'jpg' || ext == '.jpg' || ext == '.jpeg')
          ? 'image/jpeg'
          : ((magic == 'webp' || ext == '.webp') ? 'image/webp' : 'image/png');
      parts.add({
        'inlineData': {
          'mimeType': mime,
          'data': base64Encode(bytes),
        },
      });
    }

    final models = [kGeminiFlashModel, 'gemini-2.5-flash'];
    Exception? lastErr;
    for (final model in models) {
      if (_cancelRequested) throw Exception('Cancelled by user.');
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 25);
      _activeHttpClients.add(client);
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
        );
        final req =
            await client.postUrl(uri).timeout(const Duration(seconds: 45));
        req.headers.set('x-goog-api-key', key);
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode({
          'contents': [
            {'parts': parts}
          ],
          'generationConfig': {'temperature': 0.35},
        }));
        final resp = await req.close().timeout(const Duration(seconds: 45));
        final body = await resp
            .timeout(const Duration(seconds: 45))
            .transform(const Utf8Decoder(allowMalformed: true))
            .join();
        if (resp.statusCode == 200) {
          final decoded = jsonDecode(body);
          final cands = decoded['candidates'];
          if (cands is List && cands.isNotEmpty) {
            final resParts = cands[0]?['content']?['parts'];
            if (resParts is List) {
              final textOut = resParts
                  .whereType<Map>()
                  .map((m) => m['text']?.toString() ?? '')
                  .join('\n')
                  .trim();
              if (textOut.isNotEmpty) return textOut;
            }
          }
        }
        lastErr = Exception('Gemini HTTP ${resp.statusCode}: $body');
      } catch (e) {
        lastErr = Exception('$e');
      } finally {
        try {
          client.close(force: true);
        } catch (_) {}
        _activeHttpClients.remove(client);
      }
    }
    throw lastErr ?? Exception('Gemini Vision request failed.');
  }

  /// Direct Gemini API Image Generation OR Image-to-Image Editing (from Contextual AI Bar!)
  /// - If [baseImagePath] is null -> Generates a brand-new image from [prompt]
  /// - If [baseImagePath] is provided (and optional [maskPngPath]) -> Edits the image directly via Gemini!
  static Future<String> generateOrEditWithGemini({
    required String prompt,
    String? baseImagePath,
    String? maskPngPath,
    int? targetWidth,
    int? targetHeight,
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    final key = AiToolsService.geminiApiKey.trim();
    if (key.isEmpty) {
      throw Exception('Please add your Gemini API Key first (click API Key).');
    }
    final cleanPrompt = prompt.trim();
    if (cleanPrompt.isEmpty) {
      throw Exception('Please type a prompt first.');
    }

    final isEdit = baseImagePath != null && File(baseImagePath).existsSync();
    final hasMask = maskPngPath != null && File(maskPngPath).existsSync();

    final String fullPrompt;
    final List<String> imgs;
    if (isEdit && hasMask) {
      imgs = [baseImagePath, maskPngPath];
      fullPrompt =
          'Image 1 is the current canvas image. Image 2 is a binary mask where WHITE marks the exact area to edit. '
          'Follow this user request (may be Urdu or English) inside the WHITE area while matching lighting, perspective, and realism: $cleanPrompt. '
          'Keep unmasked areas identical.';
      onProgress?.call('Gemini AI: Editing selected region...', 0.25);
    } else if (isEdit) {
      imgs = [baseImagePath];
      fullPrompt =
          'Edit the provided image according to this user request (may be Urdu or English). '
          'Keep the main subject identity and composition natural unless asked to change them. '
          'Return a clean, high-resolution edited image with no extra watermarks: $cleanPrompt';
      onProgress?.call('Gemini AI: Editing canvas image...', 0.25);
    } else {
      imgs = const [];
      final sizeHint = (targetWidth != null && targetHeight != null)
          ? ' Compose cleanly for a ${targetWidth}x$targetHeight frame.'
          : '';
      fullPrompt =
          'Generate a crisp, professional, high-resolution image for this request (may be Urdu or English): $cleanPrompt.$sizeHint';
      onProgress?.call('Gemini AI: Generating new image...', 0.25);
    }

    final out = await _callGeminiImageEdit(
      imagePaths: imgs,
      prompt: fullPrompt,
      outPrefix: isEdit ? 'gemini_edit' : 'gemini_gen',
    );
    if (out == null || !File(out).existsSync()) {
      throw Exception(
        lastGeminiImageError ??
            'Gemini did not return an image. Check API Key / quota or try another prompt.',
      );
    }
    onProgress?.call(
      isEdit ? 'Gemini AI Edit applied!' : 'Gemini AI Image generated!',
      1.0,
    );
    return out;
  }

  /// Queries Google's `/v1beta/models` endpoint once per API key so the app ALWAYS
  /// uses live, non-deprecated Gemini Image & Imagen models available to this key!
  static Future<void> _ensureDiscoveredImageModels(String key) async {
    if (_discoveredModelsKey == key &&
        (_discoveredGenImageModels.isNotEmpty ||
            _discoveredImagenModels.isNotEmpty)) {
      return;
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    _activeHttpClients.add(client);
    try {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models?pageSize=100',
      );
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 20));
      req.headers.set('x-goog-api-key', key);
      final resp = await req.close().timeout(const Duration(seconds: 20));
      final body = await resp
          .timeout(const Duration(seconds: 20))
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();
      if (resp.statusCode != 200) return;
      final decoded = jsonDecode(body);
      final rawModels = decoded['models'];
      if (rawModels is! List) return;

      final genImgs = <String>[];
      final imagens = <String>[];
      for (final m in rawModels) {
        if (m is! Map) continue;
        final fullName = (m['name'] ?? '').toString();
        final shortName =
            fullName.startsWith('models/') ? fullName.substring(7) : fullName;
        final low = shortName.toLowerCase();
        final methods = (m['supportedGenerationMethods'] is List)
            ? (m['supportedGenerationMethods'] as List)
                .map((e) => '$e')
                .toSet()
            : <String>{};

        // Discover live Gemini native image models (exclude retired 2.0-flash-exp)
        if (low.contains('gemini') &&
            low.contains('image') &&
            !low.contains('2.0-flash-exp') &&
            methods.contains('generateContent')) {
          genImgs.add(shortName);
        }
        // Discover live Imagen predict models (e.g. imagen-4.0-fast-generate-001, imagen-4.0-generate-001)
        if (low.contains('imagen') && methods.contains('predict')) {
          imagens.add(shortName);
        }
      }

      // Prefer newest / fastest flash models first
      genImgs.sort((a, b) {
        int score(String s) {
          final l = s.toLowerCase();
          if (l == 'gemini-2.5-flash-image') return 0;
          if (l.contains('3.1-flash-image')) return 1;
          if (l.contains('2.5-flash-image')) return 2;
          if (l.contains('3-pro-image')) return 3;
          return 10;
        }
        return score(a).compareTo(score(b));
      });
      imagens.sort((a, b) {
        int score(String s) {
          final l = s.toLowerCase();
          if (l.contains('imagen-4.0-fast')) return 0;
          if (l.contains('imagen-4.0-generate')) return 1;
          if (l.contains('imagen-4.0-ultra')) return 2;
          if (l.contains('imagen-3.0')) return 3;
          return 10;
        }
        return score(a).compareTo(score(b));
      });

      _discoveredModelsKey = key;
      _discoveredGenImageModels = genImgs;
      _discoveredImagenModels = imagens;
    } catch (_) {
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
      _activeHttpClients.remove(client);
    }
  }

  static Future<String?> _callGeminiImageEdit({
    required List<String> imagePaths,
    required String prompt,
    required String outPrefix,
  }) async {
    final key = AiToolsService.geminiApiKey.trim();
    if (key.isEmpty) {
      lastGeminiImageError = 'Gemini API Key is empty.';
      return null;
    }
    lastGeminiImageError = null;

    await _ensureDiscoveredImageModels(key);

    final parts = <Map<String, dynamic>>[
      {'text': prompt},
    ];
    for (final ip in imagePaths) {
      if (!File(ip).existsSync()) continue;
      final bytes = await File(ip).readAsBytes();
      final magic = _detectImageMagicExt(bytes);
      final ext = p.extension(ip).toLowerCase();
      final mime = (magic == 'jpg' || ext == '.jpg' || ext == '.jpeg')
          ? 'image/jpeg'
          : ((magic == 'webp' || ext == '.webp') ? 'image/webp' : 'image/png');
      parts.add({
        'inlineData': {
          'mimeType': mime,
          'data': base64Encode(bytes),
        },
      });
    }

    // Build deduplicated live Gemini image model list (discovered models FIRST, then current active IDs — NO dead 2.0-flash-exp!)
    final imgModels = <String>[];
    for (final m in [
      ..._discoveredGenImageModels,
      'gemini-2.5-flash-image',
      'gemini-3.1-flash-image-preview',
      'gemini-3-pro-image-preview',
    ]) {
      if (!imgModels.contains(m)) imgModels.add(m);
    }

    String? quotaErr;
    String? authErr;
    String? firstOtherErr;

    void recordErr(String model, int code, String msg) {
      final clean = msg.replaceAll(RegExp(r'\s+'), ' ').trim();
      final shortMsg = clean.length > 180 ? '${clean.substring(0, 177)}...' : clean;
      if (code == 429 ||
          clean.toLowerCase().contains('quota') ||
          clean.toLowerCase().contains('resource_exhausted') ||
          clean.toLowerCase().contains('billing')) {
        quotaErr ??=
            'Gemini Quota / Billing Required (HTTP $code on $model): Image generation requires active billing/quota in Google AI Studio. ($shortMsg)';
      } else if (code == 401 || code == 403) {
        authErr ??=
            'Gemini API Key Error (HTTP $code on $model): $shortMsg';
      } else {
        firstOtherErr ??= 'Gemini ($model) HTTP $code: $shortMsg';
      }
    }

    for (final model in imgModels) {
      if (_cancelRequested) return null;
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 45);
      _activeHttpClients.add(client);
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
        );
        final req =
            await client.postUrl(uri).timeout(const Duration(seconds: 90));
        req.headers.set('x-goog-api-key', key);
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode({
          'contents': [
            {'parts': parts}
          ],
          'generationConfig': {
            'responseModalities': ['IMAGE', 'TEXT'],
          },
        }));
        final resp = await req.close().timeout(const Duration(seconds: 90));
        final body = await resp
            .timeout(const Duration(seconds: 90))
            .transform(const Utf8Decoder(allowMalformed: true))
            .join();
        if (resp.statusCode != 200) {
          String errMsg = body;
          try {
            final errObj = jsonDecode(body);
            errMsg = errObj['error']?['message']?.toString() ?? body;
          } catch (_) {}
          recordErr(model, resp.statusCode, errMsg);
          // If API key itself is invalid (401/403), stop retrying other models immediately
          if (resp.statusCode == 401 || resp.statusCode == 403) break;
          continue;
        }
        final decoded = jsonDecode(body);
        final cands = decoded['candidates'];
        if (cands is List && cands.isNotEmpty) {
          final resParts = cands[0]?['content']?['parts'];
          if (resParts is List) {
            String? textReply;
            for (final part in resParts) {
              if (part is! Map) continue;
              final inline = part['inlineData'] ?? part['inline_data'];
              if (inline is Map && inline['data'] is String) {
                final outBytes = base64Decode(inline['data'] as String);
                final outPath =
                    await _saveValidatedImageBytes(outBytes, outPrefix);
                lastGeminiImageError = null;
                return outPath;
              }
              if (part['text'] is String &&
                  (part['text'] as String).trim().isNotEmpty) {
                textReply = (part['text'] as String).trim();
              }
            }
            if (textReply != null) {
              firstOtherErr ??= 'Gemini ($model) replied text only: $textReply';
            }
          }
        }
      } catch (e) {
        firstOtherErr ??= 'Gemini ($model) error: $e';
      } finally {
        try {
          client.close(force: true);
        } catch (_) {}
        _activeHttpClients.remove(client);
      }
    }

    // Fallback for pure Text-to-Image generation: try live Imagen 4 / Imagen 3 predict models!
    if (imagePaths.isEmpty && authErr == null && !_cancelRequested) {
      final imagenModels = <String>[];
      for (final m in [
        ..._discoveredImagenModels,
        'imagen-4.0-fast-generate-001',
        'imagen-4.0-generate-001',
        'imagen-3.0-generate-002',
      ]) {
        if (!imagenModels.contains(m)) imagenModels.add(m);
      }

      for (final imModel in imagenModels) {
        if (_cancelRequested) return null;
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 45);
        _activeHttpClients.add(client);
        try {
          final uri = Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models/$imModel:predict',
          );
          final req =
              await client.postUrl(uri).timeout(const Duration(seconds: 90));
          req.headers.set('x-goog-api-key', key);
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode({
            'instances': [
              {'prompt': prompt}
            ],
            'parameters': {'sampleCount': 1},
          }));
          final resp = await req.close().timeout(const Duration(seconds: 90));
          final body = await resp
              .timeout(const Duration(seconds: 90))
              .transform(const Utf8Decoder(allowMalformed: true))
              .join();
          if (resp.statusCode == 200) {
            final decoded = jsonDecode(body);
            final preds = decoded['predictions'];
            if (preds is List && preds.isNotEmpty && preds[0] is Map) {
              final b64 = preds[0]['bytesBase64Encoded'];
              if (b64 is String && b64.isNotEmpty) {
                final outPath = await _saveValidatedImageBytes(
                    base64Decode(b64), outPrefix);
                lastGeminiImageError = null;
                return outPath;
              }
            }
          } else {
            String errMsg = body;
            try {
              final errObj = jsonDecode(body);
              errMsg = errObj['error']?['message']?.toString() ?? body;
            } catch (_) {}
            recordErr(imModel, resp.statusCode, errMsg);
          }
        } catch (e) {
          firstOtherErr ??= 'Imagen ($imModel) error: $e';
        } finally {
          try {
            client.close(force: true);
          } catch (_) {}
          _activeHttpClients.remove(client);
        }
      }
    }

    // Prioritize showing the REAL actionable error (Auth -> Quota/Billing -> First Model Error)
    lastGeminiImageError = authErr ??
        quotaErr ??
        firstOtherErr ??
        'No active Gemini image model returned an image for this API key.';
    return null;
  }

  static Map<String, dynamic>? _extractJsonObject(String raw) {
    final start = raw.indexOf('{');
    if (start == -1) return null;
    int depth = 0;
    bool inStr = false;
    bool esc = false;
    for (int i = start; i < raw.length; i++) {
      final ch = raw.codeUnitAt(i);
      if (inStr) {
        if (esc) {
          esc = false;
        } else if (ch == 0x5C) {
          esc = true;
        } else if (ch == 0x22) {
          inStr = false;
        }
        continue;
      }
      if (ch == 0x22) {
        inStr = true;
      } else if (ch == 0x7B) {
        depth++;
      } else if (ch == 0x7D) {
        depth--;
        if (depth == 0) {
          try {
            final obj = jsonDecode(raw.substring(start, i + 1));
            if (obj is Map) return Map<String, dynamic>.from(obj);
          } catch (_) {}
          break;
        }
      }
    }
    final end = raw.lastIndexOf('}');
    if (end > start) {
      try {
        final obj = jsonDecode(raw.substring(start, end + 1));
        if (obj is Map) return Map<String, dynamic>.from(obj);
      } catch (_) {}
    }
    return null;
  }

  static int _parseHexColor(String raw, int fallback) {
    final clean = raw.replaceAll('#', '').trim();
    if (clean.length == 6) {
      final v = int.tryParse('FF$clean', radix: 16);
      if (v != null) return v;
    } else if (clean.length == 8) {
      final v = int.tryParse(clean, radix: 16);
      if (v != null) return v;
    }
    return fallback;
  }

  static double _num(dynamic v, double fallback) {
    final d = (v is num) ? v.toDouble() : double.tryParse('$v');
    return (d != null && d.isFinite) ? d : fallback;
  }

  static double? _optNum(dynamic v) {
    if (v == null) return null;
    final d = (v is num) ? v.toDouble() : double.tryParse('$v');
    return (d != null && d.isFinite) ? d : null;
  }
}
