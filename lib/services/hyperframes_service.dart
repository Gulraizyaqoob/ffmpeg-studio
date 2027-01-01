import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import 'ai_tools_service.dart';
import 'ffmpeg_service.dart';
import 'hyperframes_skill.dart';

class HyperFramesEngineStatus {
  final bool hasNode;
  final String nodeVersion;
  final bool hasCli;
  final bool hasBrowser;
  final String rootDir;

  const HyperFramesEngineStatus({
    required this.hasNode,
    required this.nodeVersion,
    required this.hasCli,
    required this.hasBrowser,
    required this.rootDir,
  });

  bool get isFullyReady => hasNode && hasCli && hasBrowser;
}



class HyperFramesTemplateItem {
  final String id;
  final String name;
  final String categoryId;
  final String categoryLabel;
  final String layoutEngine;
  final String themeName;
  final String accentHex;
  final String secondaryHex;
  final String bgTopHex;
  final String bgBotHex;
  final String animStyle;
  final int layoutVariant; // 0, 1, 2
  final String samplePrompt;
  final bool defaultGreenScreen;
  final double defaultDurationSec;
  final String? localHtmlFilePath;

  const HyperFramesTemplateItem({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.categoryLabel,
    required this.layoutEngine,
    required this.themeName,
    required this.accentHex,
    required this.secondaryHex,
    required this.bgTopHex,
    required this.bgBotHex,
    required this.animStyle,
    required this.layoutVariant,
    required this.samplePrompt,
    required this.defaultGreenScreen,
    required this.defaultDurationSec,
    this.localHtmlFilePath,
  });

  bool get isCliLocal =>
      localHtmlFilePath != null && localHtmlFilePath!.isNotEmpty;
}

class CartoonSceneSpec {
  final int index;
  String title;
  String visualPrompt;
  String captionText;
  String moodColor;
  double durationSec;
  String? generatedHtml;
  String? renderedPath;
  String status; // 'pending', 'generating', 'rendering', 'done', 'error'
  bool usedGemini;

  CartoonSceneSpec({
    required this.index,
    required this.title,
    required this.visualPrompt,
    required this.captionText,
    this.moodColor = '#22D3EE',
    this.durationSec = 7.5,
    this.generatedHtml,
    this.renderedPath,
    this.status = 'pending',
    this.usedGemini = false,
  });
}

class CartoonStoryboardPlan {
  final String storyTitle;
  final String artStyleBible;
  final String artStyleId;
  final List<CartoonSceneSpec> scenes;
  final bool usedGemini;
  final String note;

  const CartoonStoryboardPlan({
    required this.storyTitle,
    required this.artStyleBible,
    required this.artStyleId,
    required this.scenes,
    required this.usedGemini,
    this.note = '',
  });

  double get totalDurationSec =>
      scenes.fold<double>(0.0, (sum, s) => sum + s.durationSec);
}


/// Single Auto-Generated Flat B-Roll Overlay Cue aligned to an exact video timestamp
class BRollCueSpec {
  final int index;
  double startSec;
  double endSec;
  String brollType; // 'counter', 'bars', 'checklist', 'callout', 'takeaway'
  String placement; // 'top_left', 'top_right', 'left', 'right', 'bottom'
  String title; // Always concise English
  String subtitle; // English short descriptor
  String metricValue; // e.g. "98%", "$1.2M", "5,000+", "3x"
  List<String> items; // Bullet points or "Label: 85" pairs for bars
  String accentHex;
  String transcriptSnippet;
  String? templateId; // Reuses an existing built-in 492+ or CLI template for instant render!
  String? templateName;
  String? generatedHtml;
  String? renderedPath;
  String status; // 'pending', 'generating', 'rendering', 'done', 'error'
  bool usedGemini;

  BRollCueSpec({
    required this.index,
    required this.startSec,
    required this.endSec,
    required this.brollType,
    required this.placement,
    required this.title,
    this.subtitle = '',
    this.metricValue = '',
    List<String>? items,
    this.accentHex = '#22D3EE',
    this.transcriptSnippet = '',
    this.templateId,
    this.templateName,
    this.generatedHtml,
    this.renderedPath,
    this.status = 'pending',
    this.usedGemini = false,
  }) : items = items ?? [];

  double get durationSec => (endSec - startSec).clamp(2.0, 10.0).toDouble();

  String get formattedRange {
    String fmt(double s) {
      final t = s.round().clamp(0, 359999);
      final m = (t ~/ 60).toString().padLeft(2, '0');
      final sec = (t % 60).toString().padLeft(2, '0');
      return '$m:$sec';
    }
    return '${fmt(startSec)}–${fmt(endSec)}';
  }
}

class BRollDirectorPlan {
  final String videoTopic;
  final String density; // 'low', 'balanced', 'high'
  final List<BRollCueSpec> cues;
  final bool usedGemini;
  final String note;

  const BRollDirectorPlan({
    required this.videoTopic,
    required this.density,
    required this.cues,
    required this.usedGemini,
    this.note = '',
  });
}

class HyperFramesService {
  static bool _cancelRequested = false;
  static String lastGeminiError = '';
  static String lastUsedModelName = '';
  static Process? _activeProcess;
  static HttpClient? _activeHttpClient;

  // HyperFrames Pro Upgrade: Selectable AI Brain + GSAP 3 Motion Physics + Custom LLM Endpoint
  static String aiModelId = 'gemini-flash-latest';
  static bool useGsapPhysics = true;
  // HyperFrames Skill: official composition contract + cartoon animation rules + auto-fix + character kit
  static bool useHyperFramesSkill = true;
  // Illustrated mode: leave empty = auto-detect an image-capable Gemini model
  static String illustrationImageModel = '';
  static final Map<String, String> _characterKitCache = {};
  static String customEndpointUrl = 'http://localhost:1234/v1/chat/completions';
  static String customEndpointApiKey = '';
  static String customEndpointModel = 'qwen2.5-coder:14b';
  static bool _proSettingsLoaded = false;

  static const Map<String, String> aiModelOptions = {
    'gemini-flash-latest': 'Gemini Flash Latest (Recommended • Auto-Best)',
    'gemini-2.5-flash': 'Gemini 2.5 Flash (Fast & Balanced)',
    'gemini-2.5-flash-lite': 'Gemini 2.5 Flash-Lite (Ultra Fast)',
    'gemini-2.5-pro': 'Gemini 2.5 Pro (Max Quality • Complex SVG & GSAP)',
    'custom_openai': 'Custom API (OpenRouter / Claude / Ollama / LM Studio)',
  };

  static bool get isAiConfigured {
    loadProSettings();
    if (aiModelId == 'custom_openai') {
      return customEndpointUrl.trim().isNotEmpty &&
          customEndpointModel.trim().isNotEmpty;
    }
    return AiToolsService.geminiApiKey.trim().isNotEmpty;
  }

  static String get activeAiModelShortLabel {
    loadProSettings();
    switch (aiModelId) {
      case 'gemini-flash-latest':
        return 'Gemini Flash Latest';
      case 'gemini-2.5-pro':
        return 'Gemini 2.5 Pro';
      case 'gemini-2.5-flash':
        return 'Gemini 2.5 Flash';
      case 'gemini-2.5-flash-lite':
        return 'Gemini 2.5 Lite';
      case 'custom_openai':
        final m = customEndpointModel.trim();
        return m.isNotEmpty ? m : 'Custom LLM';
      default:
        return aiModelId;
    }
  }

  static bool get isCancelRequested => _cancelRequested;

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

  static String get engineRootDir {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    return p.join(appData, 'FFmpegStudioPro', 'hyperframes');
  }

  static String get _portableNodeDir => p.join(engineRootDir, 'node');
  static String get _cliDir => p.join(engineRootDir, 'cli');
  static String get _browserCacheDir => p.join(engineRootDir, 'browser');
  static String get _projectsDir => p.join(engineRootDir, 'projects');
  static String get _rendersDir => p.join(engineRootDir, 'renders');
  static String get _assetsDir => p.join(engineRootDir, 'assets');
  static String get _gsapAssetPath => p.join(_assetsDir, 'gsap.min.js');
  static String get _proSettingsPath => p.join(engineRootDir, 'pro_settings.json');
  static String get _readyMarkerPath => p.join(engineRootDir, '.engine_ready_v1');

  static bool get isGsapInstalledSync {
    try {
      final f = File(_gsapAssetPath);
      return f.existsSync() && f.lengthSync() > 10000;
    } catch (_) {
      return false;
    }
  }

  static void loadProSettings() {
    if (_proSettingsLoaded) return;
    _proSettingsLoaded = true;
    try {
      final f = File(_proSettingsPath);
      if (!f.existsSync()) return;
      final decoded = jsonDecode(f.readAsStringSync(encoding: utf8));
      if (decoded is Map) {
        final m = (decoded['aiModelId'] ?? '').toString().trim();
        if (aiModelOptions.containsKey(m)) aiModelId = m;
        if (decoded['useGsapPhysics'] is bool) {
          useGsapPhysics = decoded['useGsapPhysics'] as bool;
        }
        if (decoded['useHyperFramesSkill'] is bool) {
          useHyperFramesSkill = decoded['useHyperFramesSkill'] as bool;
        }
        illustrationImageModel =
            (decoded['illustrationImageModel'] ?? '').toString().trim();
        final url = (decoded['customEndpointUrl'] ?? '').toString().trim();
        if (url.isNotEmpty) customEndpointUrl = url;
        customEndpointApiKey =
            (decoded['customEndpointApiKey'] ?? '').toString().trim();
        final cm = (decoded['customEndpointModel'] ?? '').toString().trim();
        if (cm.isNotEmpty) customEndpointModel = cm;
      }
    } catch (_) {}
  }

  static void saveProSettings() {
    try {
      Directory(engineRootDir).createSync(recursive: true);
      File(_proSettingsPath).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'aiModelId': aiModelId,
          'useGsapPhysics': useGsapPhysics,
          'useHyperFramesSkill': useHyperFramesSkill,
          'illustrationImageModel': illustrationImageModel,
          'customEndpointUrl': customEndpointUrl.trim(),
          'customEndpointApiKey': customEndpointApiKey.trim(),
          'customEndpointModel': customEndpointModel.trim(),
        }),
        encoding: utf8,
      );
    } catch (_) {}
  }

  /// Downloads official GSAP 3.12.5 (~70 KB) once into local AppData for 100% offline Pro physics!
  static Future<bool> ensureGsapLibrary({
    void Function(String msg, double prog)? onProgress,
  }) async {
    if (isGsapInstalledSync) return true;
    Directory(_assetsDir).createSync(recursive: true);

    const mirrors = [
      'https://cdnjs.cloudflare.com/ajax/libs/gsap/3.12.5/gsap.min.js',
      'https://cdn.jsdelivr.net/npm/gsap@3.12.5/dist/gsap.min.js',
      'https://unpkg.com/gsap@3.12.5/dist/gsap.min.js',
    ];

    for (final url in mirrors) {
      if (_cancelRequested) return false;
      try {
        onProgress?.call('Downloading Local GSAP 3 Motion Engine (~70 KB)...', 0.90);
        await _downloadFileWithProgress(
          url,
          _gsapAssetPath,
          onProgress: (f) => onProgress?.call(
            'Downloading GSAP 3 Engine (${(f * 100).round()}%)...',
            0.90 + f * 0.08,
          ),
        );
        if (isGsapInstalledSync) return true;
      } catch (_) {}
    }
    return isGsapInstalledSync;
  }

  static String? _findPortableNodeExe() {
    final dir = Directory(_portableNodeDir);
    if (!dir.existsSync()) return null;
    final direct = File(p.join(dir.path, 'node.exe'));
    if (direct.existsSync()) return direct.path;
    try {
      for (final ent in dir.listSync()) {
        if (ent is Directory) {
          final candidate = File(p.join(ent.path, 'node.exe'));
          if (candidate.existsSync()) return candidate.path;
        }
      }
    } catch (_) {}
    return null;
  }

  static String? _findCliBinPath() {
    final cmdBin = File(p.join(_cliDir, 'node_modules', '.bin', 'hyperframes.cmd'));
    if (cmdBin.existsSync()) return cmdBin.path;
    final shBin = File(p.join(_cliDir, 'node_modules', '.bin', 'hyperframes'));
    if (shBin.existsSync()) return shBin.path;
    return null;
  }

  static bool _isNodeVersionSupported(String rawVersion) {
    final m = RegExp(r'v?(\d+)\.(\d+)\.(\d+)').firstMatch(rawVersion.trim());
    if (m == null) return false;
    final major = int.tryParse(m.group(1)!) ?? 0;
    final minor = int.tryParse(m.group(2)!) ?? 0;
    if (major > 22) return true;
    if (major == 22 && minor >= 19) return true;
    return false;
  }

  /// Resolves a working Node.js >= 22.19 executable (portable first, then system PATH)
  static Future<({String? exePath, String version})> _resolveNode() async {
    final portable = _findPortableNodeExe();
    if (portable != null) {
      try {
        final res = await Process.run(portable, ['--version'])
            .timeout(const Duration(seconds: 5));
        final ver = res.stdout.toString().trim();
        if (res.exitCode == 0 && _isNodeVersionSupported(ver)) {
          return (exePath: portable, version: ver);
        }
      } catch (_) {}
    }

    try {
      final res = await Process.run('node', ['--version'], runInShell: true)
          .timeout(const Duration(seconds: 5));
      final ver = res.stdout.toString().trim();
      if (res.exitCode == 0 && _isNodeVersionSupported(ver)) {
        return (exePath: 'node', version: ver);
      }
    } catch (_) {}

    return (exePath: null, version: '');
  }

  static Map<String, String> _buildRuntimeEnv(String? nodeExePath) {
    final env = Map<String, String>.from(Platform.environment);
    final pathParts = <String>[];

    if (nodeExePath != null && nodeExePath != 'node') {
      pathParts.add(p.dirname(nodeExePath));
    }
    final ffPath = FFmpegService.ffmpegPath;
    final ffmpegResolved =
        ffPath != 'ffmpeg' && File(ffPath).existsSync() ? ffPath : null;
    if (ffmpegResolved != null) {
      pathParts.add(p.dirname(ffmpegResolved));
      env['HYPERFRAMES_FFMPEG_PATH'] = ffmpegResolved;
      final siblingProbe = p.join(
        File(ffmpegResolved).parent.path,
        Platform.isWindows ? 'ffprobe.exe' : 'ffprobe',
      );
      if (File(siblingProbe).existsSync()) {
        env['HYPERFRAMES_FFPROBE_PATH'] = siblingProbe;
      }
    }
    final cliBinDir = p.join(_cliDir, 'node_modules', '.bin');
    if (Directory(cliBinDir).existsSync()) {
      pathParts.add(cliBinDir);
    }

    final existingPath = env['PATH'] ?? env['Path'] ?? '';
    final sep = Platform.isWindows ? ';' : ':';
    final combined = [...pathParts, if (existingPath.isNotEmpty) existingPath]
        .join(sep);
    env['PATH'] = combined;
    if (Platform.isWindows) {
      env['Path'] = combined;
    }
    env['PUPPETEER_CACHE_DIR'] = _browserCacheDir;
    env['HYPERFRAMES_CACHE_DIR'] = _browserCacheDir;
    return env;
  }

  /// Synchronous fast check for UI badges (just like AiToolsService.isModelReady)
  static bool get isEngineInstalledSync {
    final hasCli = _findCliBinPath() != null;
    final hasMarker = File(_readyMarkerPath).existsSync();
    return hasCli && hasMarker;
  }

  /// Full async inspection of Node.js 22+, HyperFrames CLI, and Headless Chrome
  static Future<HyperFramesEngineStatus> checkEngineStatus() async {
    final node = await _resolveNode();
    final hasCli = _findCliBinPath() != null;
    final hasBrowser = File(_readyMarkerPath).existsSync() ||
        (Directory(_browserCacheDir).existsSync() &&
            Directory(_browserCacheDir).listSync().isNotEmpty);

    return HyperFramesEngineStatus(
      hasNode: node.exePath != null,
      nodeVersion: node.version,
      hasCli: hasCli,
      hasBrowser: hasBrowser,
      rootDir: engineRootDir,
    );
  }

  /// Removes the downloaded on-demand engine to free disk space
  static Future<void> uninstallEngine() async {
    cancelActiveTask();
    for (final sub in [_portableNodeDir, _cliDir, _browserCacheDir]) {
      final d = Directory(sub);
      if (await d.exists()) {
        try {
          await d.delete(recursive: true);
        } catch (_) {}
      }
    }
    final marker = File(_readyMarkerPath);
    if (await marker.exists()) {
      try {
        await marker.delete();
      } catch (_) {}
    }
  }

  /// Fetches the latest Node.js 22 LTS Windows x64 zip URL (falls back to known LTS)
  static Future<String> _resolveLatestNode22WinUrl() async {
    const fallback =
        'https://nodejs.org/dist/v22.21.1/node-v22.21.1-win-x64.zip';
    final client = HttpClient();
    _activeHttpClient = client;
    try {
      final req = await client
          .getUrl(Uri.parse('https://nodejs.org/dist/index.json'))
          .timeout(const Duration(seconds: 12));
      final resp = await req.close().timeout(const Duration(seconds: 12));
      if (resp.statusCode == 200) {
        final body = await resp.transform(utf8.decoder).join();
        final list = jsonDecode(body);
        if (list is List) {
          for (final item in list) {
            if (item is Map) {
              final v = item['version']?.toString() ?? '';
              if (v.startsWith('v22.') && _isNodeVersionSupported(v)) {
                return 'https://nodejs.org/dist/$v/node-$v-win-x64.zip';
              }
            }
          }
        }
      }
    } catch (_) {
    } finally {
      client.close(force: true);
      if (_activeHttpClient == client) _activeHttpClient = null;
    }
    return fallback;
  }

  static Future<void> _downloadFileWithProgress(
    String url,
    String destPath, {
    required void Function(double frac) onProgress,
  }) async {
    final client = HttpClient();
    _activeHttpClient = client;
    try {
      final req = await client.getUrl(Uri.parse(url));
      final resp = await req.close();
      if (resp.statusCode != 200) {
        throw Exception('Download failed (HTTP ${resp.statusCode}) from $url');
      }
      final total = resp.contentLength;
      final outFile = File(destPath);
      outFile.parent.createSync(recursive: true);
      final sink = outFile.openWrite();
      int received = 0;
      try {
        await for (final chunk in resp) {
          if (_cancelRequested) {
            throw Exception('Cancelled');
          }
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

  /// Runs a process with live stderr/stdout streaming & cancellation support
  static Future<({int exitCode, String logs})> _runStreaming(
    String executable,
    List<String> args, {
    String? workingDirectory,
    Map<String, String>? environment,
    bool runInShell = false,
    void Function(String line)? onLine,
  }) async {
    if (_cancelRequested) throw Exception('Cancelled');
    final proc = await Process.start(
      executable,
      args,
      workingDirectory: workingDirectory,
      environment: environment,
      includeParentEnvironment: true,
      runInShell: runInShell,
    );
    _activeProcess = proc;
    final buf = StringBuffer();

    final outSub = proc.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) {
      buf.writeln(line);
      onLine?.call(line);
    });
    final errSub = proc.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) {
      buf.writeln(line);
      onLine?.call(line);
    });

    final code = await proc.exitCode;
    await outSub.cancel();
    await errSub.cancel();
    if (_activeProcess == proc) _activeProcess = null;
    if (_cancelRequested) throw Exception('Cancelled');
    return (exitCode: code, logs: buf.toString());
  }

  /// On-Demand 1-Click Installer (Zero Build Bloat!):
  /// 1) Checks system Node.js >= 22.19; downloads portable Node 22 LTS if missing
  /// 2) Installs `hyperframes` CLI locally into AppData
  /// 3) Downloads Headless Chrome via `hyperframes browser ensure`
  static Future<HyperFramesEngineStatus> downloadAndInstallEngine({
    required void Function(String status, double progress) onProgress,
  }) async {
    _cancelRequested = false;
    Directory(engineRootDir).createSync(recursive: true);
    Directory(_cliDir).createSync(recursive: true);
    Directory(_browserCacheDir).createSync(recursive: true);

    onProgress('Checking Node.js 22+ runtime...', 0.04);
    var nodeInfo = await _resolveNode();

    if (nodeInfo.exePath == null) {
      if (!Platform.isWindows) {
        throw Exception(
          'Node.js 22.19+ is required. Please install Node.js 22+ and retry.',
        );
      }
      onProgress('Fetching Portable Node.js 22 LTS...', 0.08);
      final nodeUrl = await _resolveLatestNode22WinUrl();
      final zipPath = p.join(engineRootDir, 'node22_portable.zip');

      await _downloadFileWithProgress(
        nodeUrl,
        zipPath,
        onProgress: (f) => onProgress(
          'Downloading Portable Node.js 22 (${(f * 100).round()}%)...',
          0.08 + (f * 0.28),
        ),
      );

      onProgress('Extracting Portable Node.js 22...', 0.38);
      final nodeDir = Directory(_portableNodeDir);
      if (nodeDir.existsSync()) {
        try {
          nodeDir.deleteSync(recursive: true);
        } catch (_) {}
      }
      nodeDir.createSync(recursive: true);

      var extractRes = await _runStreaming(
        'tar',
        ['-xf', zipPath, '-C', _portableNodeDir],
      );
      if (extractRes.exitCode != 0) {
        extractRes = await _runStreaming(
          'powershell',
          [
            '-NoProfile',
            '-Command',
            "Expand-Archive -LiteralPath '$zipPath' -DestinationPath '$_portableNodeDir' -Force",
          ],
        );
      }
      try {
        if (File(zipPath).existsSync()) File(zipPath).deleteSync();
      } catch (_) {}

      nodeInfo = await _resolveNode();
      if (nodeInfo.exePath == null) {
        throw Exception(
          'Portable Node.js extraction failed. Please check internet/antivirus and retry.',
        );
      }
    }

    final env = _buildRuntimeEnv(nodeInfo.exePath);
    final npmCmd = (nodeInfo.exePath != null && nodeInfo.exePath != 'node')
        ? p.join(p.dirname(nodeInfo.exePath!), 'npm.cmd')
        : 'npm';

    // 2. Install HyperFrames CLI locally inside %LOCALAPPDATA%\FFmpegStudioPro\hyperframes\cli
    onProgress('Installing HyperFrames CLI Engine...', 0.48);
    final pkgJson = File(p.join(_cliDir, 'package.json'));
    if (!pkgJson.existsSync()) {
      await pkgJson.writeAsString(
        '{"name":"ffmpeg-studio-hyperframes","private":true}\n',
        encoding: utf8,
      );
    }

    final npmRes = await _runStreaming(
      npmCmd,
      ['install', '--no-audit', '--no-fund', 'hyperframes@latest'],
      workingDirectory: _cliDir,
      environment: env,
      runInShell: true,
      onLine: (line) {
        final t = line.trim();
        if (t.isNotEmpty) {
          onProgress('Installing HyperFrames CLI...', 0.56);
        }
      },
    );

    if (npmRes.exitCode != 0 || _findCliBinPath() == null) {
      throw Exception(
        'HyperFrames CLI install failed (exit ${npmRes.exitCode}):\n${npmRes.logs}',
      );
    }

    // 3. Ensure Headless Chrome is installed via HyperFrames CLI
    onProgress('Downloading Headless Chrome (~160 MB)...', 0.68);
    final cliBin = _findCliBinPath()!;
    double browserProg = 0.70;
    final brRes = await _runStreaming(
      cliBin,
      ['browser', 'ensure'],
      workingDirectory: _cliDir,
      environment: env,
      runInShell: true,
      onLine: (line) {
        final pm = RegExp(r'(\d{1,3})%').firstMatch(line);
        if (pm != null) {
          final pct = (int.tryParse(pm.group(1)!) ?? 0).clamp(0, 100);
          browserProg = 0.70 + (pct / 100.0) * 0.26;
          onProgress('Downloading Headless Chrome ($pct%)...', browserProg);
        }
      },
    );

    if (brRes.exitCode != 0) {
      throw Exception(
        'Headless Chrome setup failed (exit ${brRes.exitCode}):\n${brRes.logs}',
      );
    }

    await ensureGsapLibrary(onProgress: onProgress);
    await File(_readyMarkerPath).writeAsString(
      'installed_at=${DateTime.now().toIso8601String()}\nnode=${nodeInfo.version}\n',
      encoding: utf8,
    );
    onProgress('HyperFrames Engine + GSAP 3 Ready Offline!', 1.0);
    return checkEngineStatus();
  }

  /// Generates a complete, deterministic HyperFrames HTML composition via Gemini API
  /// (works with both English and Urdu prompts; falls back cleanly to Offline Pro Templates)
  static Future<({String html, bool usedGemini, String note})>
      generateCompositionHtml({
    required String prompt,
    required String presetKind,
    HyperFramesTemplateItem? template,
    required double durationSec,
    required int width,
    required int height,
    required int fps,
    required bool greenScreenBg,
    bool preferGemini = true,
    void Function(String msg)? onStatus,
  }) async {
    _cancelRequested = false;
    final cleanPrompt = prompt.trim();

    // If user selected a local CLI-installed HTML template directly
    if (template != null && template.isCliLocal && !preferGemini) {
      final f = File(template.localHtmlFilePath!);
      if (f.existsSync()) {
        onStatus?.call('Preparing CLI template "${template.name}"...');
        final raw = await f.readAsString(encoding: utf8);
        final prepared = _prepareCliTemplateHtml(
          rawHtml: raw,
          templateName: template.name,
          sourceFilePath: template.localHtmlFilePath!,
          prompt: cleanPrompt,
          durationSec: durationSec,
          width: width,
          height: height,
          fps: fps,
          greenScreenBg: greenScreenBg,
        );
        return (
          html: prepared,
          usedGemini: false,
          note: 'CLI Template: ${template.name}',
        );
      }
    }

    // Direct 1-click render of any of the 492 built-in templates with user's prompt
    if (template != null && !preferGemini) {
      final tplHtml = buildCatalogTemplateHtml(
        template: template,
        prompt: cleanPrompt.isNotEmpty ? cleanPrompt : template.samplePrompt,
        durationSec: durationSec,
        width: width,
        height: height,
        fps: fps,
        greenScreenBg: greenScreenBg,
      );
      return (
        html: tplHtml,
        usedGemini: false,
        note: 'Template: ${template.name}',
      );
    }
    loadProSettings();
    final apiKey = AiToolsService.geminiApiKey.trim();

    if (preferGemini && isAiConfigured && cleanPrompt.isNotEmpty) {
      final modeTag = useGsapPhysics ? ' + GSAP 3' : '';
      onStatus?.call(
        'Generating Motion Graphics ($activeAiModelShortLabel$modeTag)...',
      );
      try {
        final effectiveHint = template != null
            ? '${template.categoryLabel} — ${template.name} (Theme: ${template.themeName}, Accent: ${template.accentHex}, Motion: ${template.animStyle})'
            : presetKind;
        final aiHtml = await _requestGeminiHyperFramesHtml(
          apiKey: apiKey,
          prompt: cleanPrompt,
          presetKind: effectiveHint,
          durationSec: durationSec,
          width: width,
          height: height,
          fps: fps,
          greenScreenBg: greenScreenBg,
        );
        if (aiHtml != null && aiHtml.isNotEmpty) {
          final usedLbl = lastUsedModelName.isNotEmpty
              ? lastUsedModelName
              : activeAiModelShortLabel;
          return (
            html: aiHtml,
            usedGemini: true,
            note: 'Generated with $usedLbl$modeTag',
          );
        }
      } catch (e) {
        if (_cancelRequested) rethrow;
        onStatus?.call('AI unavailable — using Built-in Pro Template...');
      }
    }

    final offlineHtml = template != null
        ? buildCatalogTemplateHtml(
            template: template,
            prompt: cleanPrompt.isNotEmpty ? cleanPrompt : template.samplePrompt,
            durationSec: durationSec,
            width: width,
            height: height,
            fps: fps,
            greenScreenBg: greenScreenBg,
          )
        : buildOfflineTemplateHtml(
            prompt: cleanPrompt,
            presetKind: presetKind,
            durationSec: durationSec,
            width: width,
            height: height,
            fps: fps,
            greenScreenBg: greenScreenBg,
          );
    return (
      html: offlineHtml,
      usedGemini: false,
      note: apiKey.isEmpty
          ? 'Built-in Offline Template (Add Gemini Key for custom AI designs)'
          : 'Built-in Pro Template',
    );
  }

  static Future<String?> _requestGeminiHyperFramesHtml({
    required String apiKey,
    required String prompt,
    required String presetKind,
    required double durationSec,
    required int width,
    required int height,
    required int fps,
    required bool greenScreenBg,
  }) async {
    loadProSettings();
    final bgInstruction = greenScreenBg
        ? 'CRITICAL: Set html, body, and the root composition container background to SOLID PURE CHROMA GREEN (#00FF00) with NO gradients, NO vignette, and NO box-shadow or outer glow bleeding onto the green background so chroma key removal produces razor-sharp transparent edges with ZERO green halo! Also avoid pure green (#00FF00) inside the card/text itself.'
        : 'Use a rich cinematic dark broadcast background (deep navy/slate/black gradient, subtle radial glow, crisp typography, modern After Effects motion-design aesthetics).';

    final motionEngineRules = (useGsapPhysics && useHyperFramesSkill)
        ? HyperFramesSkill.motionGraphicsRules(
            compositionId: 'main',
            durationSec: durationSec,
          )
        : useGsapPhysics
        ? '''5. PRO MOTION PHYSICS ENGINE (LOCAL GSAP 3 + DETERMINISTIC CANVAS 2D):
   - Include `<script src="./gsap.min.js"></script>` inside `<head>` (it is bundled locally offline — NEVER use external CDN URLs!).
   - Drive hero motion with `gsap.timeline()` using rich After Effects easing (`back.out(1.7)`, `elastic.out(1, 0.5)`, `expo.out`, `power4.out`), crisp staggered word/element entrances, animated SVG stroke draw (`strokeDashoffset`), lively mid-section hover/counter/glow pulses, and clean smooth exits.
   - ALWAYS call `gsap.ticker.lagSmoothing(0);` at the top of your `<script>` so Headless Chrome frame capture stays 100% deterministic and buttery smooth!
   - If you add an ambient HTML5 `<canvas>` particle/bokeh/spark layer (only when background is NOT green screen), use a deterministic seeded PRNG (`let s=1337; const rand=()=>(s=(s*16807)%2147483647)/2147483647;`) and drive particle positions from timeline progress — NEVER use `Math.random()`, `setInterval`, or external images/fonts!'''
        : '''5. DETERMINISTIC ANIMATION ONLY: Use pure CSS @keyframes animations (with explicit animation-duration, animation-delay, animation-fill-mode: both, cubic-bezier easing) so Headless Chrome frame capture at any timestamp t in [0, ${durationSec.toStringAsFixed(2)}] renders buttery-smooth motion! NEVER use setInterval, Math.random(), or external CDN images/fonts that could fail offline (use clean system fonts like "Segoe UI", "Arial", "Tahoma" and inline SVG graphics!).''';

    final systemPrompt = '''
You are a Lead After Effects & Motion Graphics Designer creating a single self-contained HTML5 file for the HyperFrames video rendering engine (Headless Chrome frame capture).
REQUIREMENTS (STRICT):
1. Return ONLY valid complete HTML (starting with <!DOCTYPE html> and ending with </html>). NO markdown fences, NO commentary.
2. Exact viewport size: width=${width}px, height=${height}px, overflow:hidden, margin:0, padding:0.
3. Include a root element: <div id="root" data-composition-id="main" data-start="0" data-duration="${durationSec.toStringAsFixed(2)}" data-width="$width" data-height="$height" data-fps="$fps" style="position:relative;width:${width}px;height:${height}px;overflow:hidden;">
4. $bgInstruction
$motionEngineRules
6. Make the animation fit cleanly inside ${durationSec.toStringAsFixed(1)} seconds: punchy spring enter in first 0.7s, lively mid motion / animated counters / SVG icons / highlights, and clean exit in final 0.5s for lower thirds and popups.
7. If the user writes Urdu/Arabic text, set dir="rtl" on text elements with clean font-family: "Tahoma", "Segoe UI", sans-serif.
8. Graphic Style Preset Hint: $presetKind.
''';

    final raw = await _callGeminiText(
      apiKey: apiKey,
      promptText: '$systemPrompt\n\nUSER REQUEST:\n$prompt',
      temperature: 0.55,
      maxOutputTokens: 12288,
      jsonMode: false,
    );
    if (raw == null || raw.isEmpty) return null;

    var cleaned = raw
        .replaceAll(RegExp(r'^```(?:html)?\s*', multiLine: true), '')
        .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
        .trim();
    final docIdx = cleaned.toLowerCase().indexOf('<!doctype html');
    final htmlIdx = cleaned.toLowerCase().indexOf('<html');
    final startIdx = docIdx >= 0 ? docIdx : htmlIdx;
    if (startIdx >= 0) {
      cleaned = cleaned.substring(startIdx);
    }
    if (cleaned.contains('<body') && cleaned.contains('</html>')) {
      if (useHyperFramesSkill && useGsapPhysics) {
        return HyperFramesSkill.applyGuard(
          cleaned,
          compositionId: 'main',
          durationSec: durationSec,
          width: width,
          height: height,
          fps: fps,
        );
      }
      return cleaned;
    }
    return null;
  }

  /// Strips markdown fences / chatter and returns just the HTML document text.
  static String _extractHtmlDocument(String raw) {
    var cleaned = raw
        .replaceAll(RegExp(r'^```(?:html)?\s*', multiLine: true), '')
        .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
        .trim();
    final docIdx = cleaned.toLowerCase().indexOf('<!doctype html');
    final htmlIdx = cleaned.toLowerCase().indexOf('<html');
    final startIdx = docIdx >= 0 ? docIdx : htmlIdx;
    if (startIdx >= 0) cleaned = cleaned.substring(startIdx);
    return cleaned;
  }

  /// Designs ONE reusable SVG character kit per story (cached) so every scene
  /// draws the SAME characters instead of re-inventing them each time.
  static Future<String> _ensureCharacterKit({
    required CartoonStoryboardPlan plan,
    required String apiKey,
  }) async {
    final key =
        '${plan.storyTitle}|${plan.artStyleBible}|${plan.scenes.length}|${plan.scenes.map((e) => e.title).join(',')}';
    final cached = _characterKitCache[key];
    if (cached != null && cached.isNotEmpty) return cached;

    final briefs = plan.scenes
        .map((s) => '${s.index}. ${s.title}: ${s.visualPrompt}')
        .join('\n');
    try {
      final raw = await _callGeminiText(
        apiKey: apiKey,
        promptText: HyperFramesSkill.characterKitPrompt(
          storyTitle: plan.storyTitle,
          artStyleBible: plan.artStyleBible,
          sceneBriefs: briefs,
        ),
        temperature: 0.35,
        maxOutputTokens: 12000,
        jsonMode: false,
        thinkingBudget: 1024,
      );
      if (raw != null && raw.isNotEmpty) {
        final kit = raw
            .replaceAll(RegExp(r'^```[a-zA-Z]*\s*', multiLine: true), '')
            .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
            .trim();
        final lower = kit.toLowerCase();
        if (kit.contains('<g') &&
            kit.length > 400 &&
            !lower.contains('<svg') &&
            !lower.contains('<html')) {
          _characterKitCache[key] = kit;
          return kit;
        }
      }
    } catch (e) {
      if (_cancelRequested) rethrow;
    }
    return '';
  }

  /// Renders a HyperFrames HTML composition into a crisp MP4 video via HyperFrames CLI!
  /// Removes pure Chroma Green (#00FF00) from a rendered MP4 using exact RGB FFmpeg colorkey
  /// and outputs a universally playable Transparent VP9 Alpha `.webm` (yuva420p) that plays
  /// natively in Windows Media Player, Chrome/Edge, VLC, Premiere/CapCut, AND FFmpeg Studio!
  static Future<String> removeGreenScreenToTransparentMov({
    required String inputMp4Path,
    required void Function(String status, double progress) onProgress,
  }) async {
    final dir = p.dirname(inputMp4Path);
    final base = p.basenameWithoutExtension(inputMp4Path);
    final alphaWebmPath = p.join(dir, '${base}_transparent.webm');
    final alphaVp8Path = p.join(dir, '${base}_transparent_vp8.webm');
    final ff = FFmpegService.ffmpegPath;

    onProgress('Auto-removing Green Screen (Creating Transparent WebM)...', 0.86);

    // Try 1: Universal VP9 Alpha (.webm yuva420p) — plays in Windows, Edge, Chrome, VLC & media_kit!
    var res = await _runStreaming(
      ff,
      [
        '-y',
        '-i',
        inputMp4Path,
        '-vf',
        'format=rgba,colorkey=0x00FF00:0.30:0.08,despill=type=green:mix=0.45:expand=0,format=yuva420p',
        '-c:v',
        'libvpx-vp9',
        '-pix_fmt',
        'yuva420p',
        '-auto-alt-ref',
        '0',
        '-b:v',
        '0',
        '-crf',
        '24',
        '-deadline',
        'realtime',
        '-cpu-used',
        '4',
        '-row-mt',
        '1',
        '-an',
        alphaWebmPath,
      ],
      onLine: (_) {},
    );

    if (res.exitCode == 0 &&
        File(alphaWebmPath).existsSync() &&
        File(alphaWebmPath).lengthSync() >= 1024) {
      try {
        if (File(inputMp4Path).existsSync()) File(inputMp4Path).deleteSync();
      } catch (_) {}
      onProgress('Transparent WebM Ready (Plays in Windows & Studio)!', 1.0);
      return alphaWebmPath;
    }

    // Try 2: VP9 Alpha without despill (for minimal FFmpeg builds)
    if (!_cancelRequested) {
      onProgress('Creating Transparent WebM (VP9 compatibility mode)...', 0.90);
      res = await _runStreaming(
        ff,
        [
          '-y',
          '-i',
          inputMp4Path,
          '-vf',
          'format=rgba,colorkey=0x00FF00:0.32:0.08,format=yuva420p',
          '-c:v',
          'libvpx-vp9',
          '-pix_fmt',
          'yuva420p',
          '-auto-alt-ref',
          '0',
          '-b:v',
          '0',
          '-crf',
          '24',
          '-deadline',
          'realtime',
          '-cpu-used',
          '5',
          '-an',
          alphaWebmPath,
        ],
        onLine: (_) {},
      );
      if (res.exitCode == 0 &&
          File(alphaWebmPath).existsSync() &&
          File(alphaWebmPath).lengthSync() >= 1024) {
        try {
          if (File(inputMp4Path).existsSync()) File(inputMp4Path).deleteSync();
        } catch (_) {}
        onProgress('Transparent WebM Ready (Green Screen Removed)!', 1.0);
        return alphaWebmPath;
      }
    }

    // Try 3: VP8 Alpha (.webm yuva420p) fallback
    if (!_cancelRequested) {
      onProgress('Creating Transparent WebM (VP8 fallback)...', 0.94);
      res = await _runStreaming(
        ff,
        [
          '-y',
          '-i',
          inputMp4Path,
          '-vf',
          'format=rgba,colorkey=0x00FF00:0.32:0.08,format=yuva420p',
          '-c:v',
          'libvpx',
          '-pix_fmt',
          'yuva420p',
          '-auto-alt-ref',
          '0',
          '-b:v',
          '4M',
          '-deadline',
          'realtime',
          '-cpu-used',
          '4',
          '-an',
          alphaVp8Path,
        ],
        onLine: (_) {},
      );
      if (res.exitCode == 0 &&
          File(alphaVp8Path).existsSync() &&
          File(alphaVp8Path).lengthSync() >= 1024) {
        try {
          if (File(inputMp4Path).existsSync()) File(inputMp4Path).deleteSync();
        } catch (_) {}
        onProgress('Transparent WebM Ready (Green Screen Removed)!', 1.0);
        return alphaVp8Path;
      }
    }

    // Fallback: return original MP4 (plays everywhere, and Auto Chroma Key removes green on V2!)
    return inputMp4Path;
  }

  /// Copies sibling CSS, JS, JSON, SVG, images, fonts, and sub-folders from a CLI template folder
  /// into the render staging folder so multi-file CLI templates never 404 in Headless Chrome!
  static Future<void> _copyCliTemplateAssets(
    String sourceDirPath,
    String destDirPath, {
    int depth = 0,
  }) async {
    if (depth > 4) return;
    final srcDir = Directory(sourceDirPath);
    if (!srcDir.existsSync()) return;
    const skipDirs = {'node_modules', '.git', '__pycache__', '.cache'};
    const skipExts = {'.mp4', '.mov', '.webm', '.avi', '.mkv', '.zip'};
    try {
      await for (final ent in srcDir.list(followLinks: false)) {
        final name = p.basename(ent.path);
        if (ent is Directory) {
          if (skipDirs.contains(name.toLowerCase())) continue;
          final subDest = Directory(p.join(destDirPath, name));
          if (!subDest.existsSync()) subDest.createSync(recursive: true);
          await _copyCliTemplateAssets(ent.path, subDest.path, depth: depth + 1);
        } else if (ent is File) {
          final ext = p.extension(name).toLowerCase();
          if (skipExts.contains(ext)) continue;
          try {
            if (ent.lengthSync() > 25 * 1024 * 1024) continue;
            final destFile = File(p.join(destDirPath, name));
            await ent.copy(destFile.path);
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// Resolves `../` relative asset paths referenced in a CLI template's HTML by copying
  /// the referenced parent files into `projDir/_parent_assets/` and rewriting URLs cleanly.
  static Future<String> _resolveParentRelativeAssets(
    String html,
    String sourceDirPath,
    String projDirPath,
  ) async {
    if (!html.contains('../')) return html;
    final parentAssetsDir = Directory(p.join(projDirPath, '_parent_assets'));
    var updated = html;
    final copied = <String, String>{};
    int counter = 0;

    final matches = RegExp(
      r'''((?:href|src)\s*=\s*["']|url\(\s*["']?)(\.\./[^"'()\s>]+)(["']?\)?)''',
      caseSensitive: false,
    ).allMatches(html).toList();

    for (final m in matches) {
      final relPath = m.group(2)!;
      if (copied.containsKey(relPath)) continue;
      final cleanRel = relPath.split(RegExp(r'[?#]')).first;
      final absPath = p.normalize(p.join(sourceDirPath, cleanRel));
      final srcFile = File(absPath);
      if (srcFile.existsSync()) {
        try {
          if (!parentAssetsDir.existsSync()) {
            parentAssetsDir.createSync(recursive: true);
          }
          final ext = p.extension(absPath);
          final safeBase = p
              .basenameWithoutExtension(absPath)
              .replaceAll(RegExp(r'[^\w\-]+'), '_');
          final newName = '${counter++}_$safeBase$ext';
          await srcFile.copy(p.join(parentAssetsDir.path, newName));
          copied[relPath] = './_parent_assets/$newName';
        } catch (_) {}
      }
    }

    copied.forEach((oldRel, newRel) {
      updated = updated.replaceAll(oldRel, newRel);
    });
    return updated;
  }

  /// Normalizes ANY CLI-installed HTML template (full composition, standalone HTML page,
  /// OR partial caption-skin fragment like `biennale-yellow/caption-skin.html`) so it ALWAYS
  /// meets HyperFrames CLI's strict `data-composition-id` + viewport contract and shows user text!
  static String _prepareCliTemplateHtml({
    required String rawHtml,
    required String templateName,
    required String sourceFilePath,
    required String prompt,
    required double durationSec,
    required int width,
    required int height,
    required int fps,
    required bool greenScreenBg,
  }) {
    final durStr = durationSec.toStringAsFixed(2);
    final lines = prompt
        .split(RegExp(r'[\n|]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final isDefaultName = prompt.trim().isEmpty ||
        prompt.trim().toLowerCase() == templateName.trim().toLowerCase() ||
        prompt.trim().replaceAll('/', '—').toLowerCase() ==
            templateName.trim().toLowerCase();
    final mainTitle = (!isDefaultName && lines.isNotEmpty)
        ? lines.first
        : 'Sample Caption Text';
    final subTitle = (!isDefaultName && lines.length > 1) ? lines[1] : '';
    final isRtl = _hasRtl(mainTitle) || _hasRtl(subTitle);
    final dirAttr = isRtl ? 'rtl' : 'ltr';
    final safeTitle = _escHtml(mainTitle);
    final safeSub = _escHtml(subTitle);

    var html = rawHtml;

    // 1. Replace common template placeholder tokens if present
    bool replacedPlaceholder = false;
    final tokenMap = <RegExp, String>{
      RegExp(r'\{\{\s*(?:title|headline|heading|text|caption|content)\s*\}\}',
          caseSensitive: false): safeTitle,
      RegExp(r'\{\{\s*(?:subtitle|sub|subtext|tagline|author)\s*\}\}',
          caseSensitive: false): safeSub,
      RegExp(r'\{\{\s*duration\s*\}\}', caseSensitive: false): durStr,
      RegExp(r'\{\{\s*width\s*\}\}', caseSensitive: false): '$width',
      RegExp(r'\{\{\s*height\s*\}\}', caseSensitive: false): '$height',
      RegExp(r'\{\{\s*fps\s*\}\}', caseSensitive: false): '$fps',
    };
    tokenMap.forEach((rx, val) {
      if (rx.hasMatch(html)) {
        html = html.replaceAll(rx, val);
        replacedPlaceholder = true;
      }
    });

    final lowerPath = sourceFilePath.toLowerCase();
    final lowerName = templateName.toLowerCase();
    final isCaptionSkin = lowerPath.contains('caption') ||
        lowerPath.contains('skin') ||
        lowerName.contains('caption') ||
        lowerName.contains('skin');

    final hasHtmlTag = RegExp(r'<html\b', caseSensitive: false).hasMatch(html);
    final hasBodyTag = RegExp(r'<body\b', caseSensitive: false).hasMatch(html);
    final hasCompId =
        RegExp(r'data-composition-id\s*=', caseSensitive: false).hasMatch(html);

    final bgCss = greenScreenBg ? '#00FF00' : '#0B1120';
    final sf =
        math.min(width / 1920.0, height / 1080.0).clamp(0.45, 2.0).toDouble();

    // 2. CASE A: Partial HTML/CSS fragment (no <html> or no <body>) -> wrap cleanly!
    if (!hasHtmlTag || !hasBodyTag) {
      final hasVisibleMarkup = RegExp(
        r'<(?:div|span|p|h[1-6]|section|main|svg|canvas)\b',
        caseSensitive: false,
      ).hasMatch(html);

      final fallbackCaptionDom = (!hasVisibleMarkup || isCaptionSkin)
          ? '''
  <div class="hf-caption-stage" dir="$dirAttr">
    <div class="caption-container caption-box caption-wrap caption">
      <div class="caption-line caption-text">$safeTitle</div>
      ${safeSub.isNotEmpty ? '<div class="caption-sub">$safeSub</div>' : ''}
    </div>
  </div>'''
          : '';

      return '''<!DOCTYPE html>
<html lang="${isRtl ? 'ur' : 'en'}">
<head>
<meta charset="UTF-8" />
<style>
  * { box-sizing: border-box; }
  html, body {
    margin: 0; padding: 0;
    width: ${width}px; height: ${height}px;
    overflow: hidden; background: $bgCss;
    font-family: "Segoe UI", "Tahoma", Arial, sans-serif;
  }
  .hf-caption-stage {
    position: absolute; inset: 0;
    display: flex; align-items: flex-end; justify-content: center;
    padding: ${(90 * sf).round()}px ${(80 * sf).round()}px;
    animation: hfSkinIn 0.55s cubic-bezier(.16,1,.3,1) 0.08s both;
  }
  .caption-line {
    font-size: ${(64 * sf).round()}px; font-weight: 900; line-height: 1.2;
    text-align: center;
  }
  .caption-sub {
    margin-top: ${(12 * sf).round()}px;
    font-size: ${(34 * sf).round()}px; font-weight: 700; text-align: center;
    opacity: 0.9;
  }
  @keyframes hfSkinIn {
    from { opacity: 0; transform: translateY(36px) scale(0.94); }
    to { opacity: 1; transform: translateY(0) scale(1); }
  }
</style>
</head>
<body>
  <div id="root" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps" style="position:relative;width:${width}px;height:${height}px;overflow:hidden;background:$bgCss;">
    $html
    $fallbackCaptionDom
  </div>
</body>
</html>''';
    }

    // 3. CASE B: Full HTML page missing `data-composition-id` -> inject valid root composition wrapper!
    if (!hasCompId) {
      final bodyOpenMatch =
          RegExp(r'<body\b[^>]*>', caseSensitive: false).firstMatch(html);
      final bodyCloseIdx = html.toLowerCase().lastIndexOf('</body>');
      if (bodyOpenMatch != null && bodyCloseIdx > bodyOpenMatch.end) {
        final beforeBody = html.substring(0, bodyOpenMatch.end);
        final innerBody = html.substring(bodyOpenMatch.end, bodyCloseIdx);
        final afterBody = html.substring(bodyCloseIdx);

        // If user typed custom text on a caption skin (and no {{...}} placeholder matched),
        // gently update the first visible caption/text element so their text appears!
        final textInjectScript = (!isDefaultName &&
                !replacedPlaceholder &&
                isCaptionSkin)
            ? '''
<script>
(function(){
  try {
    var want = ${jsonEncode(mainTitle)};
    var sel = '[data-caption],[data-text],.caption-text,.caption-line,.caption,.subtitle,.word,h1,h2,p';
    var el = document.querySelector(sel);
    if (el && el.textContent && el.textContent.trim().length > 0) {
      el.textContent = want;
      ${isRtl ? "el.setAttribute('dir','rtl');" : ''}
    }
  } catch (_) {}
})();
</script>'''
            : '';

        html = '''$beforeBody
<div id="hf-cli-root" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps" style="position:relative;width:${width}px;height:${height}px;overflow:hidden;">
$innerBody
</div>
$textInjectScript
$afterBody''';
      }
    }

    // 4. Ensure exact viewport dimensions (and optional Green Screen override) in <head>
    final overrideCss = '''
<style id="hf-studio-cli-override">
  html, body {
    margin: 0 !important;
    padding: 0 !important;
    width: ${width}px !important;
    height: ${height}px !important;
    overflow: hidden !important;
    ${greenScreenBg ? 'background: #00FF00 !important;' : ''}
  }
  ${greenScreenBg ? '[data-composition-id], #root, #hf-cli-root, .stage, .canvas { background: #00FF00 !important; background-image: none !important; }' : ''}
</style>''';

    final headCloseIdx = html.toLowerCase().indexOf('</head>');
    if (headCloseIdx != -1) {
      html =
          '${html.substring(0, headCloseIdx)}$overrideCss\n${html.substring(headCloseIdx)}';
    } else {
      html = '$overrideCss\n$html';
    }

    // 5. If composition has `data-composition-id` but lacks `data-duration`, inject it so CLI never fails!
    if (RegExp(r'data-composition-id\s*=', caseSensitive: false).hasMatch(html) &&
        !RegExp(r'data-duration\s*=', caseSensitive: false).hasMatch(html)) {
      html = html.replaceFirstMapped(
        RegExp(r'data-composition-id\s*=\s*(["\x27][^"\x27]+["\x27])',
            caseSensitive: false),
        (m) =>
            'data-composition-id=${m.group(1)} data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps"',
      );
    }

    return html;
  }

  static Future<String> renderHtmlToVideo({
    required String htmlContent,
    required double durationSec,
    required int width,
    required int height,
    required int fps,
    String namePrefix = 'hf_graphic',
    bool removeGreenScreen = false,
    String? sourceDirPath,
    required void Function(String status, double progress) onProgress,
  }) async {
    _cancelRequested = false;
    final status = await checkEngineStatus();
    if (!status.isFullyReady) {
      throw Exception(
        'HyperFrames Engine is not installed yet. Click "Download Engine" first.',
      );
    }

    final node = await _resolveNode();
    final cliBin = _findCliBinPath();
    if (node.exePath == null || cliBin == null) {
      throw Exception('HyperFrames CLI or Node.js 22+ is missing.');
    }

    final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
    final safeName = namePrefix
        .replaceAll(RegExp(r'[^\w\-]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .trim();
    final projDir = Directory(p.join(_projectsDir, '${safeName}_$stamp'));
    projDir.createSync(recursive: true);

    var finalHtml = htmlContent;
    if (sourceDirPath != null &&
        sourceDirPath.isNotEmpty &&
        Directory(sourceDirPath).existsSync()) {
      await _copyCliTemplateAssets(sourceDirPath, projDir.path);
      finalHtml = await _resolveParentRelativeAssets(
        finalHtml,
        sourceDirPath,
        projDir.path,
      );
    }
    final needsGsap =
        useGsapPhysics || finalHtml.toLowerCase().contains('gsap');
    if (needsGsap) {
      if (!isGsapInstalledSync) {
        await ensureGsapLibrary(onProgress: onProgress);
      }
      if (isGsapInstalledSync) {
        try {
          await File(_gsapAssetPath).copy(p.join(projDir.path, 'gsap.min.js'));
        } catch (_) {}
        // Rewrite any external CDN GSAP script tag to local ./gsap.min.js so rendering works 100% offline!
        finalHtml = finalHtml.replaceAll(
          RegExp(
            r'<script[^>]+src=["\x27]https?://[^"\x27]*gsap[^"\x27]*["\x27][^>]*>\s*</script>',
            caseSensitive: false,
          ),
          '<script src="./gsap.min.js"></script>',
        );
        // Auto-inject local ./gsap.min.js if HTML uses gsap without a local script tag
        if (finalHtml.contains('gsap') &&
            !finalHtml.contains('gsap.min.js')) {
          final headEnd = finalHtml.toLowerCase().indexOf('</head>');
          if (headEnd != -1) {
            finalHtml =
                '${finalHtml.substring(0, headEnd)}<script src="./gsap.min.js"></script>\n${finalHtml.substring(headEnd)}';
          }
        }
      }
    }

    final indexFile = File(p.join(projDir.path, 'index.html'));
    await indexFile.writeAsString(finalHtml, encoding: utf8);

    final outDir = FFmpegService.customOutputDir ?? _rendersDir;
    Directory(outDir).createSync(recursive: true);
    final outPath = p.join(outDir, '${safeName}_$stamp.mp4');

    final env = _buildRuntimeEnv(node.exePath);
    onProgress('Starting HyperFrames Render (${width}x$height @ ${fps}fps)...', 0.15);

    final totalFrames = math.max(1, (durationSec * fps).round());
    final res = await _runStreaming(
      cliBin,
      [
        'render',
        projDir.path,
        '--output',
        outPath,
        '--fps',
        '$fps',
        '--width',
        '$width',
        '--height',
        '$height',
        '--duration',
        durationSec.toStringAsFixed(2),
      ],
      workingDirectory: _cliDir,
      environment: env,
      runInShell: true,
      onLine: (line) {
        final pctMatch = RegExp(r'(\d{1,3})\s*%').firstMatch(line);
        if (pctMatch != null) {
          final pct = (int.tryParse(pctMatch.group(1)!) ?? 0).clamp(0, 100);
          onProgress(
            'Rendering Motion Graphics ($pct%)...',
            0.15 + (pct / 100.0) * 0.82,
          );
          return;
        }
        final frameMatch =
            RegExp(r'frame\s+(\d+)\s*/\s*(\d+)', caseSensitive: false)
                .firstMatch(line);
        if (frameMatch != null) {
          final cur = int.tryParse(frameMatch.group(1)!) ?? 0;
          final tot = int.tryParse(frameMatch.group(2)!) ?? totalFrames;
          final frac = tot > 0 ? (cur / tot).clamp(0.0, 1.0).toDouble() : 0.5;
          onProgress(
            'Rendering Frame $cur/$tot (${(frac * 100).round()}%)...',
            0.15 + frac * 0.82,
          );
        }
      },
    );

    // Compatibility retry 1: pass folder with `-o` (reads width/height/fps/duration from HTML data-* attrs)
    if ((res.exitCode != 0 || !File(outPath).existsSync()) && !_cancelRequested) {
      onProgress('Retrying HyperFrames render (HTML composition attrs)...', 0.25);
      var retry = await _runStreaming(
        cliBin,
        ['render', projDir.path, '-o', outPath],
        workingDirectory: _cliDir,
        environment: env,
        runInShell: true,
        onLine: (line) {
          final pctMatch = RegExp(r'(\d{1,3})\s*%').firstMatch(line);
          if (pctMatch != null) {
            final pct = (int.tryParse(pctMatch.group(1)!) ?? 0).clamp(0, 100);
            onProgress(
              'Rendering Motion Graphics ($pct%)...',
              0.25 + (pct / 100.0) * 0.72,
            );
          }
        },
      );

      // Compatibility retry 2: pass the project folder (never index.html)
      if ((retry.exitCode != 0 || !File(outPath).existsSync()) &&
          !_cancelRequested) {
        onProgress('Retrying HyperFrames render (direct HTML entry)...', 0.30);
        final targetEntityPath = indexFile.path.trim();
        final bool looksLikeFile =
            targetEntityPath.toLowerCase().endsWith('.html') ||
                FileSystemEntity.isFileSync(targetEntityPath);
        final String renderDirPath = looksLikeFile
            ? File(targetEntityPath).parent.path
            : targetEntityPath;
        retry = await _runStreaming(
          cliBin,
          ['render', renderDirPath, '-o', outPath],
          workingDirectory: _cliDir,
          environment: env,
          runInShell: true,
          onLine: (line) {
            final pctMatch = RegExp(r'(\d{1,3})\s*%').firstMatch(line);
            if (pctMatch != null) {
              final pct = (int.tryParse(pctMatch.group(1)!) ?? 0).clamp(0, 100);
              onProgress(
                'Rendering Motion Graphics ($pct%)...',
                0.30 + (pct / 100.0) * 0.67,
              );
            }
          },
        );
      }

      if (retry.exitCode != 0 || !File(outPath).existsSync()) {
        final errLines = retry.logs
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .toList();
        final tail = errLines.length > 4
            ? errLines.sublist(errLines.length - 4).join(' | ')
            : errLines.join(' | ');
        throw Exception(
          'HyperFrames render failed (exit ${retry.exitCode}): $tail',
        );
      }
    }

    if (!File(outPath).existsSync() || File(outPath).lengthSync() < 1024) {
      throw Exception('Render finished but output MP4 was empty or missing.');
    }

    if (removeGreenScreen && !_cancelRequested) {
      return await removeGreenScreenToTransparentMov(
        inputMp4Path: outPath,
        onProgress: onProgress,
      );
    }

    onProgress('Motion Graphic Rendered!', 1.0);
    return outPath;
  }

  static String _escHtml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');

  static bool _hasRtl(String s) =>
      RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]')
          .hasMatch(s);

  /// Built-in 100% Offline Pro Motion Graphics Templates (Intro, Lower Third, Bar Chart, Subscribe, Kinetic Text, 3D Promo)
  static String buildOfflineTemplateHtml({
    required String prompt,
    required String presetKind,
    required double durationSec,
    required int width,
    required int height,
    required int fps,
    required bool greenScreenBg,
  }) {
    final lines = prompt
        .split(RegExp(r'[\n|]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final mainTitle = lines.isNotEmpty
        ? lines.first
        : (presetKind == 'lower_third'
            ? 'Gulraiz Studio'
            : presetKind == 'subscribe'
                ? 'SUBSCRIBE NOW'
                : presetKind == 'bar_chart'
                    ? 'Monthly Growth Stats'
                    : 'FFmpeg Studio PRO');
    final subTitle = lines.length > 1
        ? lines[1]
        : (presetKind == 'lower_third'
            ? 'Graphic Designer & Video Editor'
            : presetKind == 'subscribe'
                ? 'Like • Share • Turn On Bell'
                : 'Cinematic Motion Graphics');

    final isRtl = _hasRtl(mainTitle) || _hasRtl(subTitle);
    final dirAttr = isRtl ? 'rtl' : 'ltr';
    final bgCss = greenScreenBg
        ? '#00FF00'
        : 'radial-gradient(circle at 25% 20%, #0F2942 0%, #070B14 68%, #04060C 100%)';
    final greenSafeCss = greenScreenBg
        ? '.card,.pill,.panel,.hero,.accent-bar,.btn{box-shadow:none !important;}'
        : '';
    final durStr = durationSec.toStringAsFixed(2);
    final exitDelay = math.max(0.8, durationSec - 0.55).toStringAsFixed(2);
    final scaleFactor = math.min(width / 1920.0, height / 1080.0).clamp(0.45, 2.0).toDouble();
    final safeTitle = _escHtml(mainTitle);
    final safeSub = _escHtml(subTitle);

    if (presetKind == 'lower_third') {
      return '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8" />
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body { width: ${width}px; height: ${height}px; overflow: hidden; background: $bgCss; font-family: "Segoe UI", "Tahoma", Arial, sans-serif; }
  .stage { position: relative; width: ${width}px; height: ${height}px; }
  .lt-wrap {
    position: absolute;
    ${isRtl ? 'right' : 'left'}: ${(84 * scaleFactor).round()}px;
    bottom: ${(105 * scaleFactor).round()}px;
    display: flex; align-items: stretch; gap: ${(16 * scaleFactor).round()}px;
    direction: $dirAttr;
    animation: ltIn 0.72s cubic-bezier(.16,1,.3,1) 0.1s both, ltOut 0.5s cubic-bezier(.7,0,.84,0) ${exitDelay}s forwards;
  }
  .accent-bar {
    width: ${(10 * scaleFactor).round()}px;
    border-radius: 6px;
    background: linear-gradient(180deg, #22D3EE 0%, #A855F7 100%);
    box-shadow: 0 0 24px rgba(34,211,238,0.65);
    transform-origin: bottom;
    animation: barGrow 0.55s cubic-bezier(.16,1,.3,1) 0.05s both;
  }
  .card {
    background: rgba(11, 17, 32, 0.94);
    border: 2px solid rgba(34, 211, 238, 0.45);
    border-radius: ${(14 * scaleFactor).round()}px;
    padding: ${(22 * scaleFactor).round()}px ${(36 * scaleFactor).round()}px;
    box-shadow: 0 20px 48px rgba(0,0,0,0.55);
  }
  .title { font-size: ${(52 * scaleFactor).round()}px; font-weight: 800; color: #FFFFFF; letter-spacing: 0.4px; line-height: 1.15; }
  .sub { margin-top: ${(6 * scaleFactor).round()}px; font-size: ${(28 * scaleFactor).round()}px; font-weight: 600; color: #67E8F9; }
  @keyframes ltIn { from { opacity: 0; transform: translateX(${isRtl ? '110px' : '-110px'}); } to { opacity: 1; transform: translateX(0); } }
  @keyframes ltOut { from { opacity: 1; transform: translateX(0); } to { opacity: 0; transform: translateX(${isRtl ? '90px' : '-90px'}); } }
  @keyframes barGrow { from { transform: scaleY(0); } to { transform: scaleY(1); } }

$greenSafeCss</style>
</head>
<body>
  <div class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
    <div class="lt-wrap">
      <div class="accent-bar"></div>
      <div class="card">
        <div class="title">$safeTitle</div>
        <div class="sub">$safeSub</div>
      </div>
    </div>
  </div>
</body>
</html>''';
    }

    if (presetKind == 'subscribe') {
      return '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8" />
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body { width: ${width}px; height: ${height}px; overflow: hidden; background: $bgCss; font-family: "Segoe UI", "Tahoma", Arial, sans-serif; }
  .stage { position: relative; width: ${width}px; height: ${height}px; display: flex; align-items: flex-end; justify-content: center; padding-bottom: ${(95 * scaleFactor).round()}px; }
  .pill {
    display: flex; align-items: center; gap: ${(24 * scaleFactor).round()}px;
    background: rgba(15, 23, 42, 0.96);
    border: 2.5px solid rgba(255,255,255,0.18);
    border-radius: 999px;
    padding: ${(18 * scaleFactor).round()}px ${(34 * scaleFactor).round()}px ${(18 * scaleFactor).round()}px ${(24 * scaleFactor).round()}px;
    box-shadow: 0 24px 55px rgba(0,0,0,0.55);
    direction: $dirAttr;
    animation: popIn 0.65s cubic-bezier(.16,1,.3,1) 0.12s both, popOut 0.45s ease-in ${exitDelay}s forwards;
  }
  .btn {
    background: linear-gradient(135deg, #EF4444, #DC2626);
    color: #FFFFFF; font-weight: 900; font-size: ${(34 * scaleFactor).round()}px;
    padding: ${(14 * scaleFactor).round()}px ${(34 * scaleFactor).round()}px;
    border-radius: 999px; letter-spacing: 1px;
    box-shadow: 0 8px 25px rgba(239,68,68,0.55);
    animation: pulseBtn 0.9s ease-in-out 1.1s 2;
  }
  .meta { display: flex; flex-direction: column; }
  .sub-txt { font-size: ${(26 * scaleFactor).round()}px; font-weight: 700; color: #E2E8F0; }
  .bell {
    width: ${(62 * scaleFactor).round()}px; height: ${(62 * scaleFactor).round()}px;
    border-radius: 50%; background: #FACC15; display: flex; align-items: center; justify-content: center;
    font-size: ${(34 * scaleFactor).round()}px;
    animation: ringBell 0.65s ease-in-out 1.4s 2;
  }
  @keyframes popIn { from { opacity: 0; transform: translateY(90px) scale(0.8); } to { opacity: 1; transform: translateY(0) scale(1); } }
  @keyframes popOut { from { opacity: 1; transform: translateY(0) scale(1); } to { opacity: 0; transform: translateY(80px) scale(0.85); } }
  @keyframes pulseBtn { 0%,100% { transform: scale(1); } 50% { transform: scale(1.09); } }
  @keyframes ringBell { 0%,100% { transform: rotate(0deg); } 25% { transform: rotate(-18deg); } 75% { transform: rotate(18deg); } }

$greenSafeCss</style>
</head>
<body>
  <div class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
    <div class="pill">
      <div class="btn">$safeTitle</div>
      <div class="meta"><div class="sub-txt">$safeSub</div></div>
      <div class="bell">&#128276;</div>
    </div>
  </div>
</body>
</html>''';
    }

    if (presetKind == 'bar_chart') {
      final pairs = <({String label, double val})>[];
      for (final m in RegExp(r'([A-Za-z0-9\u0600-\u06FF\s]{1,22})[:=]\s*(\d+(?:\.\d+)?)').allMatches(prompt)) {
        final lbl = m.group(1)!.trim();
        final v = double.tryParse(m.group(2)!) ?? 50.0;
        if (lbl.isNotEmpty) pairs.add((label: lbl, val: v));
      }
      if (pairs.length < 2) {
        pairs
          ..clear()
          ..addAll(const [
            (label: 'Q1', val: 42),
            (label: 'Q2', val: 68),
            (label: 'Q3', val: 84),
            (label: 'Q4', val: 96),
          ]);
      }
      final maxVal = pairs.fold<double>(1.0, (m, e) => e.val > m ? e.val : m);
      final colors = ['#22D3EE', '#38BDF8', '#A855F7', '#10B981', '#F59E0B', '#EC4899'];
      final barsHtml = StringBuffer();
      for (int i = 0; i < pairs.length && i < 6; i++) {
        final pct = ((pairs[i].val / maxVal) * 100.0).clamp(10.0, 100.0).round();
        final col = colors[i % colors.length];
        final delay = (0.25 + i * 0.16).toStringAsFixed(2);
        barsHtml.writeln('''
        <div class="row">
          <div class="lbl">${_escHtml(pairs[i].label)}</div>
          <div class="track">
            <div class="fill" style="--w:${pct}%; --c:$col; animation-delay:${delay}s;">
              <span class="val">${pairs[i].val.toStringAsFixed(pairs[i].val % 1 == 0 ? 0 : 1)}</span>
            </div>
          </div>
        </div>''');
      }

      return '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8" />
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body { width: ${width}px; height: ${height}px; overflow: hidden; background: $bgCss; font-family: "Segoe UI", "Tahoma", Arial, sans-serif; }
  .stage { width: ${width}px; height: ${height}px; display: flex; align-items: center; justify-content: center; padding: ${(64 * scaleFactor).round()}px; }
  .panel {
    width: 84%; max-width: ${(1320 * scaleFactor).round()}px;
    background: rgba(11, 17, 32, 0.94);
    border: 2px solid rgba(56, 189, 248, 0.35);
    border-radius: ${(24 * scaleFactor).round()}px;
    padding: ${(44 * scaleFactor).round()}px ${(52 * scaleFactor).round()}px;
    box-shadow: 0 30px 70px rgba(0,0,0,0.55);
    animation: fadeSlide 0.6s cubic-bezier(.16,1,.3,1) both;
  }
  .heading { font-size: ${(52 * scaleFactor).round()}px; font-weight: 800; color: #FFFFFF; margin-bottom: ${(34 * scaleFactor).round()}px; direction: $dirAttr; }
  .row { display: flex; align-items: center; gap: ${(20 * scaleFactor).round()}px; margin-bottom: ${(22 * scaleFactor).round()}px; }
  .lbl { width: ${(190 * scaleFactor).round()}px; font-size: ${(28 * scaleFactor).round()}px; font-weight: 700; color: #CBD5E1; text-align: right; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .track { flex: 1; height: ${(52 * scaleFactor).round()}px; background: rgba(255,255,255,0.08); border-radius: ${(12 * scaleFactor).round()}px; overflow: hidden; }
  .fill {
    height: 100%; width: 0%;
    background: linear-gradient(90deg, var(--c), #FFFFFF44);
    background-color: var(--c);
    border-radius: ${(12 * scaleFactor).round()}px;
    display: flex; align-items: center; justify-content: flex-end; padding-right: ${(18 * scaleFactor).round()}px;
    animation: growBar 1.15s cubic-bezier(.16,1,.3,1) both;
  }
  .val { font-size: ${(26 * scaleFactor).round()}px; font-weight: 900; color: #0B1120; }
  @keyframes growBar { from { width: 0%; } to { width: var(--w); } }
  @keyframes fadeSlide { from { opacity: 0; transform: translateY(45px) scale(0.95); } to { opacity: 1; transform: translateY(0) scale(1); } }

$greenSafeCss</style>
</head>
<body>
  <div class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
    <div class="panel">
      <div class="heading">$safeTitle</div>
      $barsHtml
    </div>
  </div>
</body>
</html>''';
    }

    if (presetKind == 'kinetic_text') {
      final words = mainTitle.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      final wordSpans = StringBuffer();
      for (int i = 0; i < words.length; i++) {
        final delay = (0.12 + i * 0.22).toStringAsFixed(2);
        final isAccent = i == words.length - 1 || i % 3 == 2;
        wordSpans.writeln(
          '<span class="w ${isAccent ? "hi" : ""}" style="animation-delay:${delay}s;">${_escHtml(words[i])}</span>',
        );
      }
      return '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8" />
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body { width: ${width}px; height: ${height}px; overflow: hidden; background: $bgCss; font-family: "Segoe UI", "Tahoma", Arial, sans-serif; }
  .stage { width: ${width}px; height: ${height}px; display: flex; flex-direction: column; align-items: center; justify-content: center; padding: 8%; text-align: center; direction: $dirAttr; }
  .words { display: flex; flex-wrap: wrap; justify-content: center; gap: ${(20 * scaleFactor).round()}px; }
  .w {
    display: inline-block; font-size: ${(104 * scaleFactor).round()}px; font-weight: 900; color: #FFFFFF;
    text-shadow: 0 12px 32px rgba(0,0,0,0.65);
    animation: wordPop 0.55s cubic-bezier(.16,1,.3,1) both;
  }
  .w.hi { color: #22D3EE; text-shadow: 0 0 36px rgba(34,211,238,0.65); }
  @keyframes wordPop { from { opacity: 0; transform: translateY(60px) scale(0.75); } to { opacity: 1; transform: translateY(0) scale(1); } }

$greenSafeCss</style>
</head>
<body>
  <div class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
    <div class="words">$wordSpans</div>
  </div>
</body>
</html>''';
    }

    // Default: Cinematic Intro & 3D Promo Card
    return '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8" />
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body { width: ${width}px; height: ${height}px; overflow: hidden; background: $bgCss; font-family: "Segoe UI", "Tahoma", Arial, sans-serif; }
  .stage { position: relative; width: ${width}px; height: ${height}px; display: flex; align-items: center; justify-content: center; }
  .orb {
    position: absolute; width: ${(680 * scaleFactor).round()}px; height: ${(680 * scaleFactor).round()}px;
    border-radius: 50%;
    background: radial-gradient(circle, rgba(34,211,238,0.28) 0%, rgba(168,85,247,0.12) 45%, transparent 72%);
    animation: orbPulse ${durStr}s ease-in-out infinite;
    ${greenScreenBg ? 'display:none;' : ''}
  }
  .hero {
    position: relative; z-index: 2; text-align: center; direction: $dirAttr;
    padding: ${(54 * scaleFactor).round()}px ${(76 * scaleFactor).round()}px;
    background: ${greenScreenBg ? 'rgba(11, 17, 32, 0.95)' : 'rgba(15, 23, 42, 0.55)'};
    border: 2px solid rgba(34, 211, 238, 0.42);
    border-radius: ${(28 * scaleFactor).round()}px;
    box-shadow: 0 32px 80px rgba(0,0,0,0.55);
    animation: heroIn 0.85s cubic-bezier(.16,1,.3,1) 0.1s both, heroFloat ${durStr}s ease-in-out 0.9s infinite;
  }
  .kicker {
    display: inline-block; padding: ${(8 * scaleFactor).round()}px ${(22 * scaleFactor).round()}px;
    border-radius: 999px; background: rgba(34,211,238,0.18); border: 1.5px solid #22D3EE;
    color: #67E8F9; font-size: ${(22 * scaleFactor).round()}px; font-weight: 800; letter-spacing: 3px;
    margin-bottom: ${(22 * scaleFactor).round()}px;
  }
  .title {
    font-size: ${(96 * scaleFactor).round()}px; font-weight: 900; color: #FFFFFF; line-height: 1.1;
    text-shadow: 0 10px 30px rgba(0,0,0,0.55);
  }
  .line {
    width: ${(240 * scaleFactor).round()}px; height: ${(6 * scaleFactor).round()}px; margin: ${(24 * scaleFactor).round()}px auto;
    border-radius: 6px; background: linear-gradient(90deg, #22D3EE, #A855F7);
    animation: lineExpand 0.7s cubic-bezier(.16,1,.3,1) 0.45s both;
  }
  .sub {
    font-size: ${(36 * scaleFactor).round()}px; font-weight: 600; color: #CBD5E1;
    animation: fadeUp 0.65s ease-out 0.55s both;
  }
  @keyframes heroIn { from { opacity: 0; transform: scale(0.84) translateY(45px); } to { opacity: 1; transform: scale(1) translateY(0); } }
  @keyframes heroFloat { 0%,100% { transform: translateY(0); } 50% { transform: translateY(-10px); } }
  @keyframes lineExpand { from { transform: scaleX(0); opacity: 0; } to { transform: scaleX(1); opacity: 1; } }
  @keyframes fadeUp { from { opacity: 0; transform: translateY(22px); } to { opacity: 1; transform: translateY(0); } }
  @keyframes orbPulse { 0%,100% { transform: scale(1); opacity: 0.75; } 50% { transform: scale(1.18); opacity: 1; } }

$greenSafeCss</style>
</head>
<body>
  <div class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
    <div class="orb"></div>
    <div class="hero">
      <div class="kicker">${presetKind == 'promo_card' ? 'FEATURED SHOWCASE' : 'MOTION STUDIO'}</div>
      <div class="title">$safeTitle</div>
      <div class="line"></div>
      <div class="sub">$safeSub</div>
    </div>
  </div>
</body>
</html>''';
  }

  static const Map<String, ({String label, String guide})> cartoonArtStyles = {
    'flat_vector': (
      label: 'Flat Vector',
      guide:
          'Modern 2D flat vector explainer cartoon (clean geometric shapes, crisp dark outlines, vibrant teal/amber/coral palette, smooth blinking eyes & expressive arm gestures).',
    ),
    'kurzgesagt': (
      label: 'Kurzgesagt',
      guide:
          'Kurzgesagt-inspired colorful 2D science/story animation (rich deep space/midnight gradients, glowing neon accents, soft rounded geometric characters, floating particles, bold flat shading).',
    ),
    'stickman': (
      label: 'Stickman',
      guide:
          'Clean animated 2D stickman comedy/explainer cartoon (high-contrast crisp thick dark ink lines on warm light/chalkboard paper backdrop, expressive oversized head/eyes, dynamic comic action lines & speech bubbles).',
    ),
    'anime_2d': (
      label: 'Anime 2D',
      guide:
          'Stylized 2D cel-shaded anime illustration (dramatic lighting, expressive large eyes, dynamic speed lines, layered sky/cityscape SVG background, punchy motion).',
    ),
    'storybook': (
      label: 'Storybook',
      guide:
          'Warm 2D kids storybook cartoon (friendly round characters, pastel sunny sky, lush hills/clouds, playful bouncy motion, cozy colors).',
    ),
    'illustrated': (
      label: 'Illustrated Cartoon (Images)',
      guide:
          'Premium hand-painted 2D children storybook illustration (rich colors, soft cinematic lighting, expressive friendly characters, detailed layered backgrounds, clean confident outlines). Each scene is ONE still AI-painted picture; only camera, light and particles move.',
    ),
  };

  /// OpenAI-Compatible Endpoint caller (OpenRouter / Claude / LM Studio / Ollama)
  static Future<String?> _callOpenAiCompatibleText({
    required String promptText,
    double temperature = 0.55,
    int maxOutputTokens = 12288,
  }) async {
    final url = customEndpointUrl.trim();
    final model = customEndpointModel.trim();
    final key = customEndpointApiKey.trim();
    if (url.isEmpty || model.isEmpty) {
      lastGeminiError = 'Custom LLM Endpoint URL or Model ID is empty';
      return null;
    }
    if (_cancelRequested) throw Exception('Cancelled');

    final client = HttpClient();
    _activeHttpClient = client;
    try {
      final req =
          await client.postUrl(Uri.parse(url)).timeout(const Duration(seconds: 30));
      req.headers.contentType = ContentType.json;
      if (key.isNotEmpty) {
        req.headers.set('Authorization', 'Bearer $key');
      }
      req.headers.set('HTTP-Referer', 'https://ffmpeg-studio.local');
      req.headers.set('X-Title', 'FFmpeg Studio HyperFrames');

      req.add(utf8.encode(jsonEncode({
        'model': model,
        'temperature': temperature,
        'max_tokens': maxOutputTokens,
        'messages': [
          {'role': 'user', 'content': promptText},
        ],
      })));

      final resp = await req.close().timeout(const Duration(seconds: 120));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(body);
        final choices = decoded['choices'];
        if (choices is List && choices.isNotEmpty) {
          final content = choices[0]['message']?['content']?.toString().trim();
          if (content != null && content.isNotEmpty) {
            lastGeminiError = '';
            lastUsedModelName = model;
            return content;
          }
        }
        lastGeminiError = '$model returned empty response';
        return null;
      }

      String errDetail = 'HTTP ${resp.statusCode}';
      try {
        final errJson = jsonDecode(body);
        final msg = errJson['error']?['message']?.toString();
        if (msg != null && msg.isNotEmpty) {
          errDetail = 'HTTP ${resp.statusCode}: $msg';
        }
      } catch (_) {}
      lastGeminiError = '$model -> $errDetail';
      return null;
    } catch (e) {
      if (_cancelRequested) rethrow;
      lastGeminiError = '$model -> $e';
      return null;
    } finally {
      client.close(force: true);
      if (_activeHttpClient == client) _activeHttpClient = null;
    }
  }

  /// Upgraded Pro AI Brain Router:
  /// - Supports Gemini 2.5 Pro (with smart 1024-token planning budget & 16K output),
  ///   Gemini 2.5 Flash, Gemini 2.5 Flash-Lite, and OpenRouter / Local Ollama / LM Studio!
  /// - Automatically falls back gracefully on 429 rate limits or unavailable models.
  static Future<String?> _callGeminiText({
    required String apiKey,
    required String promptText,
    double temperature = 0.55,
    int maxOutputTokens = 12288,
    bool jsonMode = false,
    int? thinkingBudget,
  }) async {
    loadProSettings();
    lastGeminiError = '';
    lastUsedModelName = '';

    if (aiModelId == 'custom_openai') {
      return _callOpenAiCompatibleText(
        promptText: promptText,
        temperature: temperature,
        maxOutputTokens: maxOutputTokens,
      );
    }

    if (apiKey.trim().isEmpty) {
      lastGeminiError = 'No Gemini API Key set';
      return null;
    }

    final models = <String>[
      if (aiModelId == 'gemini-2.5-pro') ...[
        'gemini-2.5-pro',
        'gemini-flash-latest',
        'gemini-2.5-flash',
        'gemini-3-flash-preview',
        'gemini-flash-lite-latest',
        'gemini-2.5-flash-lite',
      ] else if (aiModelId == 'gemini-2.5-flash-lite') ...[
        'gemini-2.5-flash-lite',
        'gemini-flash-lite-latest',
        'gemini-flash-latest',
        'gemini-2.5-flash',
        'gemini-3-flash-preview',
      ] else if (aiModelId == 'gemini-2.5-flash') ...[
        'gemini-2.5-flash',
        'gemini-flash-latest',
        'gemini-3-flash-preview',
        'gemini-flash-lite-latest',
        'gemini-2.5-flash-lite',
      ] else ...[
        'gemini-flash-latest',
        'gemini-3-flash-preview',
        'gemini-flash-lite-latest',
        'gemini-2.5-flash',
        'gemini-2.5-flash-lite',
      ],
    ];

    for (final model in models) {
      final isProModel = model.contains('-pro');
      final effectiveMaxTokens =
          isProModel ? math.max(maxOutputTokens, 16384) : maxOutputTokens;
      final timeoutSec = isProModel ? 95 : 55;

      // Up to 2 attempts per model (handles transient 429 or thinkingConfig fallback)
      for (int attempt = 0; attempt < 2; attempt++) {
        if (_cancelRequested) throw Exception('Cancelled');
        final client = HttpClient();
        _activeHttpClient = client;
        try {
          final uri = Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
          );
          final req =
              await client.postUrl(uri).timeout(const Duration(seconds: 25));
          req.headers.contentType = ContentType.json;
          final genCfg = <String, dynamic>{
            'temperature': temperature,
            'maxOutputTokens': effectiveMaxTokens,
          };
          if (jsonMode) {
            genCfg['responseMimeType'] = 'application/json';
          }
          // Gemini 2.5 Pro requires positive thinkingBudget; Flash allows 0 for max speed
          if (attempt == 0 && model.startsWith('gemini-2.5')) {
            genCfg['thinkingConfig'] = {
              'thinkingBudget': isProModel
                  ? math.max(128, thinkingBudget ?? 1024)
                  : (thinkingBudget ?? 0),
            };
          }

          req.add(utf8.encode(jsonEncode({
            'contents': [
              {
                'role': 'user',
                'parts': [
                  {'text': promptText}
                ]
              }
            ],
            'generationConfig': genCfg,
          })));

          final resp =
              await req.close().timeout(Duration(seconds: timeoutSec));
          final body = await resp.transform(utf8.decoder).join();

          if (resp.statusCode == 200) {
            final decoded = jsonDecode(body);
            final candidates = decoded['candidates'];
            if (candidates is List && candidates.isNotEmpty) {
              final parts = candidates[0]['content']?['parts'];
              if (parts is List && parts.isNotEmpty) {
                final raw = parts
                    .where((e) => e['thought'] != true)
                    .map((e) => e['text']?.toString() ?? '')
                    .join('\n')
                    .trim();
                if (raw.isNotEmpty) {
                  lastGeminiError = '';
                  lastUsedModelName = model;
                  return raw;
                }
              }
            }
            lastGeminiError = '$model returned empty response';
            break;
          }

          // Parse readable Gemini API error message
          String errDetail = 'HTTP ${resp.statusCode}';
          try {
            final errJson = jsonDecode(body);
            final msg = errJson['error']?['message']?.toString();
            if (msg != null && msg.isNotEmpty) {
              errDetail = 'HTTP ${resp.statusCode}: $msg';
            }
          } catch (_) {}
          lastGeminiError = '$model -> $errDetail';

          // Invalid API key: fail fast instead of wasting retries
          if (resp.statusCode == 400 &&
              errDetail.toLowerCase().contains('api key')) {
            return null;
          }
          // Rate limit (429): wait briefly and retry once before trying next model
          if (resp.statusCode == 429 && attempt == 0) {
            await Future.delayed(const Duration(milliseconds: 3200));
            continue;
          }
          // If thinkingConfig wasn't supported, retry once without it
          if (resp.statusCode == 400 &&
              attempt == 0 &&
              errDetail.toLowerCase().contains('thinking')) {
            continue;
          }
          break;
        } catch (e) {
          if (_cancelRequested) rethrow;
          lastGeminiError = '$model -> $e';
          break;
        } finally {
          client.close(force: true);
          if (_activeHttpClient == client) _activeHttpClient = null;
        }
      }
    }
    return null;
  }

  /// Smart multi-stage story splitter so EVEN a single-sentence story with commas
  /// is broken into N DISTINCT sequential scene captions (NEVER repeats the same line 8 times!).
  static List<String> _splitStoryIntoDistinctBeats(
    String story,
    int count,
    List<String> fallbackTitles,
  ) {
    final clean = story.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) {
      return List.generate(
        count,
        (i) => 'Scene ${i + 1}: ${fallbackTitles[i % fallbackTitles.length]}',
      );
    }

    // 1. Split on sentence boundaries first
    List<String> parts = clean
        .split(RegExp(r'[\n\.۔!؟?;]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    // 2. If fewer parts than scenes, split further on commas, Urdu commas, dashes & conjunctions
    if (parts.length < count) {
      final expanded = <String>[];
      for (final pStr in parts) {
        final subs = pStr
            .split(RegExp(
              r'(?:[,،—–]+|\s+(?:and|then|but|while|so|اور|پھر|لیکن|جبکہ)\s+)',
              caseSensitive: false,
            ))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList();
        if (subs.length > 1) {
          expanded.addAll(subs);
        } else {
          expanded.add(pStr);
        }
      }
      parts = expanded;
    }

    // 3. If still fewer parts than scenes, bisect the longest chunks by words until we reach count
    while (parts.length < count) {
      int longestIdx = -1;
      int maxWords = 0;
      for (int i = 0; i < parts.length; i++) {
        final wCount = parts[i].split(RegExp(r'\s+')).length;
        if (wCount > maxWords) {
          maxWords = wCount;
          longestIdx = i;
        }
      }
      if (longestIdx == -1 || maxWords < 4) break;
      final words = parts[longestIdx].split(RegExp(r'\s+'));
      final mid = (words.length / 2).ceil();
      final left = words.sublist(0, mid).join(' ');
      final right = words.sublist(mid).join(' ');
      parts.removeAt(longestIdx);
      parts.insert(longestIdx, right);
      parts.insert(longestIdx, left);
    }

    // 4. If more parts than scenes, merge adjacent shortest parts smoothly into `count` scenes
    while (parts.length > count) {
      int bestIdx = 0;
      int minCombined = 1 << 30;
      for (int i = 0; i < parts.length - 1; i++) {
        final len = parts[i].length + parts[i + 1].length;
        if (len < minCombined) {
          minCombined = len;
          bestIdx = i;
        }
      }
      parts[bestIdx] = '${parts[bestIdx]}, ${parts[bestIdx + 1]}';
      parts.removeAt(bestIdx + 1);
    }

    // 5. If user wrote a very tiny 2-word prompt, append distinct story arc progressions
    final isRtl = _hasRtl(clean);
    final arcSuffixesEn = [
      'The story begins',
      'A new challenge appears',
      'Finding the spark',
      'Working with full focus',
      'A turning point arrives',
      'Creating the breakthrough',
      'Celebrating the big win',
      'The inspiring takeaway',
    ];
    final arcSuffixesUr = [
      'کہانی کا آغاز',
      'نئی مشکل کا سامنا',
      'زبردست خیال کا آنا',
      'پوری محنت اور لگن',
      'اہم موڑ کی آمد',
      'کمال کا نتیجہ تیار',
      'بڑی کامیابی کا جشن',
      'خوبصورت اختتام',
    ];

    final out = <String>[];
    for (int i = 0; i < count; i++) {
      if (i < parts.length) {
        String txt = parts[i];
        if (!isRtl && txt.isNotEmpty) {
          txt = txt[0].toUpperCase() + txt.substring(1);
        }
        out.add(txt);
      } else {
        final suffix = isRtl
            ? arcSuffixesUr[i % arcSuffixesUr.length]
            : arcSuffixesEn[i % arcSuffixesEn.length];
        out.add('$suffix — ${parts.first}');
      }
    }
    return out;
  }

  static const List<String> storyWriterLanguages = [
    'English',
    'Urdu',
    'Roman Urdu',
  ];

  static const List<String> storyWriterGenres = [
    'Inspirational',
    'Funny / Comedy',
    'Kids / Moral',
    'Mystery / Thriller',
    'Tech / Explainer',
    'Emotional',
  ];

  /// In-App Gemini AI Story Writer for 1-Minute 2D Cartoons!
  /// Uses whatever model is selected in the Pro AI dropdown (Gemini 2.5 Pro, Flash, Flash-Lite, or Custom API).
  static Future<({String story, bool usedAi, String note})>
      generateCartoonStoryScript({
    required String topicPrompt,
    String language = 'English',
    String genre = 'Inspirational',
    int sceneCount = 8,
    double totalDurationSec = 60.0,
    void Function(String msg)? onStatus,
  }) async {
    _cancelRequested = false;
    loadProSettings();
    lastGeminiError = '';

    final cleanTopic = topicPrompt.trim();
    if (cleanTopic.isEmpty) {
      throw Exception('Please enter a story topic or idea first.');
    }

    final apiKey = AiToolsService.geminiApiKey.trim();
    if (isAiConfigured) {
      onStatus?.call(
        'Writing ${totalDurationSec.round()}s $language cartoon story with $activeAiModelShortLabel...',
      );

      final langGuide = switch (language) {
        'Urdu' =>
          'Write the entire story in natural, expressive URDU script (اردو). Use clean Urdu punctuation (۔).',
        'Roman Urdu' =>
          'Write the entire story in natural, easy-to-read ROMAN URDU (Urdu written in English ABC letters, e.g. "Ek chota larka raat ko mehnat kar raha tha.").',
        _ =>
          'Write the entire story in crisp, vivid, visual ENGLISH suitable for a 2D animated short.',
      };

      final writerPrompt = '''
You are a Master Short-Form 2D Cartoon Storyteller.
Write a complete, captivating ~${totalDurationSec.round()}-second cartoon story based on the user's idea below.

STRICT RULES:
1. $langGuide
2. GENRE / TONE: $genre.
3. STRUCTURE FOR $sceneCount ANIMATED SCENES:
   - Write EXACTLY $sceneCount vivid, sequential sentences (one clear visual beat per sentence, progressing from Hook -> Setup -> Conflict -> Turning Point -> Climax -> Resolution/Takeaway).
   - Keep each sentence visual and concrete (show clear actions, emotions, and objects so a 2D cartoon animator can draw each scene distinctly).
   - Output ONLY the plain story paragraph (NO numbering like "1.", NO "Scene 1:" labels, NO markdown, NO intro/outro chatter).

USER STORY IDEA / TOPIC:
$cleanTopic
''';

      try {
        final raw = await _callGeminiText(
          apiKey: apiKey,
          promptText: writerPrompt,
          temperature: 0.78,
          maxOutputTokens: 2048,
          jsonMode: false,
        );
        if (raw != null && raw.trim().isNotEmpty) {
          final cleaned = raw
              .replaceAll(RegExp(r'^```[a-zA-Z]*\s*', multiLine: true), '')
              .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
              .trim();
          final usedLbl = lastUsedModelName.isNotEmpty
              ? lastUsedModelName
              : activeAiModelShortLabel;
          return (
            story: cleaned,
            usedAi: true,
            note: 'Written by $usedLbl ($language • $genre)',
          );
        }
      } catch (e) {
        if (_cancelRequested) rethrow;
        lastGeminiError = 'AI Story Writer error: $e';
      }
    }

    // Helpful offline fallback if no API key is configured yet
    final fallback = language == 'Urdu'
        ? '$cleanTopic کے بارے میں ایک دلچسپ کہانی کا آغاز ایک عام دن سے ہوتا ہے۔ اچانک ایک بڑا چیلنج سامنے آتا ہے جو سب کو حیران کر دیتا ہے۔ مرکزی کردار ہمت نہیں ہارتا اور ایک شاندار خیال سوچتا ہے۔ وہ پوری توجہ اور محنت کے ساتھ اپنے منصوبے پر کام شروع کر دیتا ہے۔ راستے میں ایک اہم موڑ آتا ہے جو سب کچھ بدل دیتا ہے۔ مسلسل کوشش کے بعد کمال کا نتیجہ سامنے آنے لگتا ہے۔ آخرکار بڑی کامیابی ملتی ہے اور ہر طرف خوشی کا جشن ہوتا ہے۔ یہ کہانی سکھاتی ہے کہ لگن اور حوصلے سے ہر خواب پورا ہو سکتا ہے۔'
        : language == 'Roman Urdu'
            ? '$cleanTopic ke baray mein yeh kahani ek aam shaam se shuru hoti hai. Achanak ek bara challenge samne aa jata hai jo sab ko hairan kar deta hai. Hero himmat nahi haarta aur us ke dimagh mein ek zabardast idea aata hai. Woh poori mehnat aur focus ke sath apne plan par kaam shuru kar deta hai. Raste mein ek ahem mor aata hai jo poori game badal deta hai. Lagatar koshish ke baad us ki mehnat rang lana shuru kar deti hai. Aakhirkar use bari kamyabi milti hai aur woh jeet ka jashn manata hai. Yeh kahani sikhati hai ke consistency aur creativity hamesha jeet ti hai.'
            : 'Our story about $cleanTopic begins on a quiet, ordinary morning. Suddenly, an unexpected challenge flips everything upside down. Pausing to think, the hero catches a brilliant spark of an idea. With unstoppable focus, they get to work crafting a bold solution. A dramatic turning point tests their courage and creativity. Step by step, the plan comes alive in dazzling motion. Against all odds, the big breakthrough goes viral and sparks celebration. In the end, persistence and imagination always win the day.';

    return (
      story: fallback,
      usedAi: false,
      note: isAiConfigured
          ? 'Offline Story Fallback (${lastGeminiError.isNotEmpty ? lastGeminiError : "AI unavailable"})'
          : 'Offline Story Template (Paste Gemini API Key for custom AI stories)',
    );
  }

  /// Step 1 of 1-Minute Auto 2D Cartoon Pipeline:
  /// Turns a full story prompt (English or Urdu) into 6-8 cohesive cartoon scenes
  /// sharing ONE consistent Character & Art Style Bible!
  static Future<CartoonStoryboardPlan> planCartoonStoryboard({
    required String storyPrompt,
    int sceneCount = 8,
    double totalDurationSec = 60.0,
    String artStyleId = 'flat_vector',
    bool preferGemini = true,
    void Function(String msg)? onStatus,
  }) async {
    _cancelRequested = false;
    lastGeminiError = '';
    final cleanStory = storyPrompt.trim();
    final count = sceneCount.clamp(4, 10);
    final perSceneDur = double.parse(
      (totalDurationSec / count).clamp(4.0, 12.0).toStringAsFixed(1),
    );
    final styleInfo =
        cartoonArtStyles[artStyleId] ?? cartoonArtStyles['flat_vector']!;
    final apiKey = AiToolsService.geminiApiKey.trim();

    loadProSettings();
    if (preferGemini && isAiConfigured && cleanStory.isNotEmpty) {
      onStatus?.call(
        'Gemini AI is planning $count consistent 2D cartoon scenes (${totalDurationSec.round()}s)...',
      );
      final illustratedNote = artStyleId == 'illustrated'
          ? '''
ILLUSTRATED MODE (important): every scene will be ONE AI-painted still illustration that is then moved with camera zoom/pan and light effects. Write each "visualPrompt" as a single vivid still frame: location, time of day, lighting, composition, each character's exact pose and facial expression, and key props. Do NOT describe limb animation. Mention at most one camera move (slow zoom in, zoom out, pan left or pan right).
'''
          : '';
      final plannerPrompt = '''
You are an expert 2D Cartoon Director and Storyboard Artist.
Break the user's story into EXACTLY $count sequential animated 2D cartoon scenes totaling ~${totalDurationSec.round()} seconds (about ${perSceneDur.toStringAsFixed(1)}s per scene).

STYLE REQUIREMENT:
${styleInfo.guide}
$illustratedNote
CRITICAL CONSISTENCY RULE:
Write a concise "artStyleBible" (3-4 sentences) locking down:
- Main character(s) exact appearance (hair, skin tone hex, outfit hex colors, proportions, face style)
- Background palette & stroke style so ALL $count scenes look like frames from the EXACT SAME 2D cartoon!

CRITICAL UNIQUENESS RULE:
- Every single scene MUST have a DIFFERENT setting/action, DIFFERENT emotion/pose, and a DIFFERENT "captionText" advancing the story step by step!

LANGUAGE RULE:
- Write "storyTitle" and each scene's "captionText" (short punchy 6-14 word story/narrator line) in the SAME language as the user's story prompt (if Urdu, write natural Urdu; if English, write natural English).
- Write "artStyleBible" and each scene's "visualPrompt" in clear English so the SVG animation coder draws rich, accurate cartoon scenes.

Return ONLY valid JSON matching this exact schema (no markdown fences):
{
  "storyTitle": "Short catchy title",
  "artStyleBible": "Exact consistent character design, hex color palette, outline thickness, and background style shared across all scenes.",
  "scenes": [
    {
      "index": 1,
      "title": "Short 2-4 word scene title",
      "visualPrompt": "Detailed 2D cartoon scene description: setting/background, character pose, facial expression, props, and specific continuous animations (blinking, waving, walking, glowing objects, camera zoom/pan).",
      "captionText": "Short unique subtitle/narrator line for this scene",
      "moodColor": "#22D3EE",
      "durationSec": $perSceneDur
    }
  ]
}

USER STORY PROMPT:
$cleanStory
''';

      try {
        final rawJson = await _callGeminiText(
          apiKey: apiKey,
          promptText: plannerPrompt,
          temperature: 0.6,
          maxOutputTokens: 8192,
          jsonMode: true,
        );
        if (rawJson != null && rawJson.isNotEmpty) {
          var cleaned = rawJson
              .replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '')
              .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
              .trim();
          final braceStart = cleaned.indexOf('{');
          final braceEnd = cleaned.lastIndexOf('}');
          if (braceStart >= 0 && braceEnd > braceStart) {
            cleaned = cleaned.substring(braceStart, braceEnd + 1);
          }
          final map = jsonDecode(cleaned);
          if (map is Map && map['scenes'] is List) {
            final rawScenes = map['scenes'] as List;
            final parsedScenes = <CartoonSceneSpec>[];
            for (int i = 0; i < rawScenes.length && i < 10; i++) {
              final item = rawScenes[i];
              if (item is! Map) continue;
              final title = (item['title'] ?? 'Scene ${i + 1}').toString().trim();
              final vPrompt = (item['visualPrompt'] ?? '').toString().trim();
              final cap = (item['captionText'] ?? title).toString().trim();
              final mood = (item['moodColor'] ?? '#22D3EE').toString().trim();
              final rawDur = (item['durationSec'] is num)
                  ? (item['durationSec'] as num).toDouble()
                  : perSceneDur;
              if (vPrompt.isEmpty) continue;
              parsedScenes.add(CartoonSceneSpec(
                index: parsedScenes.length + 1,
                title: title.isEmpty ? 'Scene ${i + 1}' : title,
                visualPrompt: vPrompt,
                captionText: cap,
                moodColor: RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(mood)
                    ? mood
                    : '#22D3EE',
                durationSec: rawDur.clamp(4.0, 12.0).toDouble(),
              ));
            }
            if (parsedScenes.length >= 2) {
              return CartoonStoryboardPlan(
                storyTitle:
                    (map['storyTitle'] ?? '2D Cartoon Story').toString().trim(),
                artStyleBible: (map['artStyleBible'] ?? styleInfo.guide)
                    .toString()
                    .trim(),
                artStyleId: artStyleId,
                scenes: parsedScenes,
                usedGemini: true,
                note: 'Planned by Gemini AI',
              );
            }
          }
        }
      } catch (e) {
        if (_cancelRequested) rethrow;
        lastGeminiError = 'Storyboard JSON error: $e';
      }
      onStatus?.call(
        'Gemini storyboard fallback (${lastGeminiError.isNotEmpty ? lastGeminiError : "unavailable"}) — building 8 distinct offline scenes...',
      );
    }

    // Smart Offline Storyboard Fallback: splits into N DISTINCT scenes (never repeats same line!)
    final palette = [
      '#22D3EE',
      '#F97316',
      '#FACC15',
      '#A855F7',
      '#38BDF8',
      '#10B981',
      '#EC4899',
      '#F59E0B',
    ];
    final beatTitles = [
      'Late-Night Start',
      'The Challenge',
      'The Big Spark',
      'Focused Creation',
      'The Turning Point',
      'Building Magic',
      'Viral Celebration',
      'Final Takeaway',
    ];
    final distinctBeats =
        _splitStoryIntoDistinctBeats(cleanStory, count, beatTitles);
    final offlineScenes = <CartoonSceneSpec>[];
    for (int i = 0; i < count; i++) {
      final line = distinctBeats[i];
      offlineScenes.add(CartoonSceneSpec(
        index: i + 1,
        title: beatTitles[i % beatTitles.length],
        visualPrompt:
            '2D cartoon scene ${i + 1} of $count (${styleInfo.label} — ${beatTitles[i % beatTitles.length]}): $line. Centered character in full focus with distinct background scenery, props, blinking eyes, and lively gestures.',
        captionText: line,
        moodColor: palette[i % palette.length],
        durationSec: perSceneDur,
      ));
    }

    final fallbackReason = apiKey.isEmpty
        ? 'Offline Mode (Paste Gemini API Key below for custom AI-drawn SVG cartoons)'
        : (lastGeminiError.isNotEmpty
            ? 'Offline Fallback ($lastGeminiError)'
            : 'Offline Smart Storyboard');

    return CartoonStoryboardPlan(
      storyTitle: distinctBeats.isNotEmpty
          ? (distinctBeats.first.length > 36
              ? '${distinctBeats.first.substring(0, 36)}...'
              : distinctBeats.first)
          : '2D Cartoon Story',
      artStyleBible: styleInfo.guide,
      artStyleId: artStyleId,
      scenes: offlineScenes,
      usedGemini: false,
      note: fallbackReason,
    );
  }

  /// Step 2 of 1-Minute Auto 2D Cartoon Pipeline:
  /// Generates deterministic HTML5 + rich inline SVG + CSS @keyframes code for ONE cartoon scene
  /// adhering strictly to the shared Art Style Bible & Anti-Corner-Glitch CSS/SVG rule!
  static Future<({String html, bool usedGemini})> generateCartoonSceneHtml({
    required CartoonStoryboardPlan plan,
    required CartoonSceneSpec scene,
    required int width,
    required int height,
    required int fps,
    bool includeSubtitleBar = true,
    bool preferGemini = true,
    void Function(String msg)? onStatus,
  }) async {
    final apiKey = AiToolsService.geminiApiKey.trim();
    loadProSettings();

    // ILLUSTRATED MODE: AI-painted picture + animated camera/light layers (no limb animation)
    if (plan.artStyleId == 'illustrated' && preferGemini && apiKey.isNotEmpty) {
      final illustratedHtml = await _generateIllustratedSceneHtml(
        plan: plan,
        scene: scene,
        width: width,
        height: height,
        fps: fps,
        includeSubtitleBar: includeSubtitleBar,
        apiKey: apiKey,
        onStatus: onStatus,
      );
      if (illustratedHtml != null) {
        return (html: illustratedHtml, usedGemini: true);
      }
      onStatus?.call(
        'Image generation failed (${lastGeminiError.isNotEmpty ? lastGeminiError : "unknown"}) — using animated SVG scene instead...',
      );
    }

    if (preferGemini && isAiConfigured) {
      final modeSuffix = useGsapPhysics ? ' + GSAP 3' : '';
      onStatus?.call(
        'Scene ${scene.index}/${plan.scenes.length}: Coding 2D SVG Cartoon ($activeAiModelShortLabel$modeSuffix)...',
      );
      final isRtl = _hasRtl(scene.captionText) || _hasRtl(plan.storyTitle);
      final rtlNote = isRtl
          ? 'set dir="rtl" and font-family: "Tahoma", "Segoe UI", sans-serif'
          : 'clean bold sans-serif';
      final captionInstruction = includeSubtitleBar &&
              scene.captionText.trim().isNotEmpty
          ? 'Include a sleek, readable cinematic cartoon subtitle bar near the bottom displaying EXACTLY this text: "${scene.captionText}" ($rtlNote), animated smoothly into view.'
          : 'Do NOT show any bottom subtitle bar; keep the entire frame pure 2D cartoon artwork.';

      final legacyScenePrompt = '''
You are a Master 2D Cartoon SVG Animator creating ONE deterministic HTML5 scene for the HyperFrames video engine (Headless Chrome frame capture).

STRICT TECHNICAL RULES:
1. Return ONLY valid complete HTML starting with <!DOCTYPE html> and ending with </html>. NO markdown fences, NO explanations.
2. Exact viewport: width=${width}px, height=${height}px, overflow:hidden, margin:0, padding:0.
3. Root wrapper MUST have:
   <div id="root" data-composition-id="scene_${scene.index}" data-start="0" data-duration="${scene.durationSec.toStringAsFixed(2)}" data-width="$width" data-height="$height" data-fps="$fps" style="position:relative;width:${width}px;height:${height}px;overflow:hidden;">
4. RICH CENTERED INLINE SVG 2D CARTOON ARTWORK:
   - Draw a full-frame <svg viewBox="0 0 $width $height" width="$width" height="$height"> with detailed background scenery (room/desk/sky/window/props), midground objects, and expressive 2D cartoon character(s) framed prominently in the CENTER FOCUS of the frame (around x=${(width * 0.5).round()}, y=${(height * 0.52).round()}, occupying ~45-60% of frame height).
   - CRITICAL ANTI-CORNER-GLITCH RULE: NEVER put a CSS animation that changes `transform` on the SAME SVG `<g>` element that has an SVG `transform="translate(...)"` attribute! CSS `transform` overrides SVG `transform` and teleports the character into the (0,0) top-left corner! ALWAYS place static `transform="translate(x, y) scale(s)"` on an OUTER `<g>` and put CSS animation classes ONLY on an INNER `<g class="...">` with NO SVG transform attribute!
   - Separate character body parts into inner `<g>` groups (head, eyes, mouth, arms, props) with `transform-box: fill-box;` and proper `transform-origin`.
5. ${useGsapPhysics ? 'PRO GSAP 3 + CSS HYBRID DETERMINISTIC ANIMATION (include `<script src="./gsap.min.js"></script>` in `<head>` and call `gsap.ticker.lagSmoothing(0);`):' : 'DETERMINISTIC CSS @keyframes ONLY:'}
   - Animate continuous life throughout all ${scene.durationSec.toStringAsFixed(1)}s: smooth cinematic camera push/pan on `.cam` wrapper, natural spring bounce/overshoot, eye blinking every ~2.5s, gentle body breathing, expressive arm/prop motion, talking mouth, and ambient background movement${useGsapPhysics ? ' (use GSAP `gsap.timeline()` with `back.out`, `sine.inOut`, `power3.out` targeting inner `<g>` groups!)' : ''}.
   - NEVER use setInterval, Math.random(), external images, or external web fonts.
6. $captionInstruction

SHARED ART STYLE BIBLE (MUST MATCH ALL OTHER SCENES):
${plan.artStyleBible}

STORY TITLE: ${plan.storyTitle}
SCENE ${scene.index} OF ${plan.scenes.length}: ${scene.title}
MOOD ACCENT COLOR: ${scene.moodColor}
SCENE ACTION & VISUALS:
${scene.visualPrompt}
''';

      final compId = 'scene_${scene.index}';
      var characterKit = '';
      if (useHyperFramesSkill) {
        onStatus?.call(
          'Scene ${scene.index}/${plan.scenes.length}: Preparing consistent characters ($activeAiModelShortLabel)...',
        );
        characterKit = await _ensureCharacterKit(plan: plan, apiKey: apiKey);
        onStatus?.call(
          'Scene ${scene.index}/${plan.scenes.length}: Coding 2D SVG Cartoon ($activeAiModelShortLabel + HyperFrames Skill)...',
        );
      }
      final skillScenePrompt = HyperFramesSkill.buildCartoonScenePrompt(
        compositionId: compId,
        sceneIndex: scene.index,
        sceneCount: plan.scenes.length,
        storyTitle: plan.storyTitle,
        artStyleBible: plan.artStyleBible,
        sceneTitle: scene.title,
        visualPrompt: scene.visualPrompt,
        moodColor: scene.moodColor,
        durationSec: scene.durationSec,
        width: width,
        height: height,
        fps: fps,
        captionInstruction: captionInstruction,
        characterKit: characterKit,
      );
      final scenePrompt =
          useHyperFramesSkill ? skillScenePrompt : legacyScenePrompt;

      try {
        final raw = await _callGeminiText(
          apiKey: apiKey,
          promptText: scenePrompt,
          temperature: useHyperFramesSkill ? 0.4 : 0.55,
          maxOutputTokens: useHyperFramesSkill ? 16384 : 12288,
          jsonMode: false,
          thinkingBudget: useHyperFramesSkill ? 2048 : null,
        );
        if (raw != null && raw.isNotEmpty) {
          var cleaned = _extractHtmlDocument(raw);
          if (useHyperFramesSkill) {
            final problems =
                HyperFramesSkill.lint(cleaned, compositionId: compId);
            if (problems.isNotEmpty) {
              onStatus?.call(
                'Scene ${scene.index}/${plan.scenes.length}: Auto-fixing ${problems.length} HyperFrames issue(s)...',
              );
              final repaired = await _callGeminiText(
                apiKey: apiKey,
                promptText: HyperFramesSkill.repairPrompt(
                  html: cleaned,
                  problems: problems,
                  compositionId: compId,
                  durationSec: scene.durationSec,
                  width: width,
                  height: height,
                  fps: fps,
                ),
                temperature: 0.2,
                maxOutputTokens: 16384,
                jsonMode: false,
                thinkingBudget: 1024,
              );
              if (repaired != null && repaired.isNotEmpty) {
                final fixed = _extractHtmlDocument(repaired);
                if (fixed.contains('<svg') && fixed.contains('</html>')) {
                  cleaned = fixed;
                }
              }
            }
            cleaned = HyperFramesSkill.applyGuard(
              cleaned,
              compositionId: compId,
              durationSec: scene.durationSec,
              width: width,
              height: height,
              fps: fps,
            );
          }
          if (cleaned.contains('<body') &&
              cleaned.contains('<svg') &&
              cleaned.contains('</svg>') &&
              cleaned.contains('</html>')) {
            return (html: cleaned, usedGemini: true);
          }
          lastGeminiError = 'Gemini HTML incomplete — used offline scene';
        }
      } catch (e) {
        if (_cancelRequested) rethrow;
        lastGeminiError = 'Gemini scene error: $e';
      }
    }

    return (
      html: buildOfflineCartoonSceneHtml(
        plan: plan,
        scene: scene,
        width: width,
        height: height,
        fps: fps,
        includeSubtitleBar: includeSubtitleBar,
      ),
      usedGemini: false,
    );
  }

  // ============================================================================
  // ILLUSTRATED CARTOON MODE: Gemini image model paints each scene, HyperFrames
  // animates camera / light / sparkles / captions. Characters do not move limbs.
  // ============================================================================
  static List<String>? _imageModelsCache;
  static final Map<String, ({List<int> bytes, String mime})> _illustrationCache =
      {};

  static String _illustrationKey(CartoonStoryboardPlan plan) => '${plan.storyTitle}|${plan.artStyleBible}|${plan.scenes.length}'
      .hashCode
      .abs()
      .toRadixString(16);

  static String _aspectRatioFor(int w, int h) {
    final r = w / math.max(1, h);
    if (r >= 1.6) return '16:9';
    if (r >= 1.2) return '4:3';
    if (r >= 0.9) return '1:1';
    if (r >= 0.7) return '3:4';
    return '9:16';
  }

  /// Asks the Gemini API which models can output images (names change over time,
  /// so we discover them instead of hard-coding one).
  static Future<List<String>> _discoverImageModels(String apiKey) async {
    final cached = _imageModelsCache;
    if (cached != null && cached.isNotEmpty) return cached;
    final found = <String>[];
    final client = HttpClient();
    _activeHttpClient = client;
    try {
      final req = await client
          .getUrl(Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models?pageSize=200&key=$apiKey',
          ))
          .timeout(const Duration(seconds: 15));
      final resp = await req.close().timeout(const Duration(seconds: 20));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(body);
        final models = decoded['models'];
        if (models is List) {
          for (final m in models) {
            if (m is! Map) continue;
            final name = (m['name'] ?? '').toString().replaceFirst('models/', '');
            final lower = name.toLowerCase();
            final methods = m['supportedGenerationMethods'];
            final canGenerate =
                methods is List && methods.contains('generateContent');
            if (canGenerate &&
                lower.contains('image') &&
                !lower.contains('imagen') &&
                !lower.contains('embedding')) {
              found.add(name);
            }
          }
        }
      }
    } catch (_) {
    } finally {
      client.close(force: true);
      if (_activeHttpClient == client) _activeHttpClient = null;
    }
    int score(String n) {
      final l = n.toLowerCase();
      var sc = 0;
      if (l.contains('flash')) sc -= 2;
      if (l.contains('preview') || l.contains('exp')) sc += 1;
      return sc;
    }

    found.sort((a, b) => score(a).compareTo(score(b)));
    final list = found.isNotEmpty
        ? found
        : <String>[
            'gemini-3.1-flash-image',
            'gemini-2.5-flash-image',
            'gemini-3-pro-image',
          ];
    _imageModelsCache = list;
    return list;
  }

  /// One Gemini image-generation call (optionally with reference images).
  static Future<({List<int> bytes, String mime})?> _requestGeminiImage({
    required String apiKey,
    required String prompt,
    required String aspectRatio,
    List<({List<int> bytes, String mime})> refs = const [],
  }) async {
    final configured = illustrationImageModel.trim();
    final models = configured.isNotEmpty
        ? <String>[configured]
        : await _discoverImageModels(apiKey);
    var lastErr = '';

    for (final model in models.take(3)) {
      for (int variant = 0; variant < 2; variant++) {
        if (_cancelRequested) throw Exception('Cancelled');
        final client = HttpClient();
        _activeHttpClient = client;
        try {
          final uri = Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
          );
          final req =
              await client.postUrl(uri).timeout(const Duration(seconds: 25));
          req.headers.contentType = ContentType.json;

          final parts = <Map<String, dynamic>>[
            for (final r in refs)
              {
                'inlineData': {
                  'mimeType': r.mime,
                  'data': base64Encode(r.bytes),
                },
              },
            {'text': prompt},
          ];
          final Map<String, dynamic> genCfg = variant == 0
              ? {
                  'responseModalities': ['IMAGE'],
                  'imageConfig': {'aspectRatio': aspectRatio},
                }
              : {
                  'responseModalities': ['TEXT', 'IMAGE'],
                };

          req.add(utf8.encode(jsonEncode({
            'contents': [
              {'role': 'user', 'parts': parts},
            ],
            'generationConfig': genCfg,
          })));

          final resp = await req.close().timeout(const Duration(seconds: 150));
          final body = await resp.transform(utf8.decoder).join();

          if (resp.statusCode == 200) {
            final decoded = jsonDecode(body);
            final cands = decoded['candidates'];
            if (cands is List && cands.isNotEmpty) {
              final ps = cands[0]['content']?['parts'];
              if (ps is List) {
                for (final part in ps) {
                  if (part is! Map) continue;
                  final inline = part['inlineData'] ?? part['inline_data'];
                  if (inline is Map) {
                    final data = (inline['data'] ?? '').toString();
                    final mime =
                        (inline['mimeType'] ?? inline['mime_type'] ?? 'image/png')
                            .toString();
                    if (data.isNotEmpty) {
                      lastUsedModelName = model;
                      lastGeminiError = '';
                      return (bytes: base64Decode(data), mime: mime);
                    }
                  }
                }
              }
            }
            lastErr =
                '$model returned no image (safety filter or text-only reply)';
            continue;
          }

          var errDetail = 'HTTP ${resp.statusCode}';
          try {
            final j = jsonDecode(body);
            final msg = j['error']?['message']?.toString();
            if (msg != null && msg.isNotEmpty) {
              errDetail = 'HTTP ${resp.statusCode}: $msg';
            }
          } catch (_) {}
          lastErr = '$model -> $errDetail';
          if (resp.statusCode == 401 || resp.statusCode == 403) {
            lastGeminiError = lastErr;
            return null;
          }
          if (resp.statusCode == 429) {
            await Future.delayed(const Duration(seconds: 4));
          }
        } catch (e) {
          if (_cancelRequested) rethrow;
          lastErr = '$model -> $e';
        } finally {
          client.close(force: true);
          if (_activeHttpClient == client) _activeHttpClient = null;
        }
      }
    }
    lastGeminiError = lastErr.isEmpty ? 'No image-capable Gemini model found' : lastErr;
    return null;
  }

  static Future<void> _saveIllustrationFile(
    ({List<int> bytes, String mime}) img,
    String name,
  ) async {
    try {
      final dir = Directory(p.join(engineRootDir, 'illustrations'));
      dir.createSync(recursive: true);
      final ext = (img.mime.contains('jpeg') || img.mime.contains('jpg'))
          ? 'jpg'
          : 'png';
      await File(p.join(dir.path, '$name.$ext')).writeAsBytes(img.bytes);
    } catch (_) {}
  }

  /// One character reference sheet per story, reused as a reference image in
  /// every scene so the characters stay the same.
  static Future<({List<int> bytes, String mime})?> _ensureCharacterSheet({
    required CartoonStoryboardPlan plan,
    required String apiKey,
  }) async {
    final key = 'sheet_${_illustrationKey(plan)}';
    final cached = _illustrationCache[key];
    if (cached != null) return cached;

    final briefs = plan.scenes
        .map((s) => '${s.index}. ${s.title}: ${s.visualPrompt}')
        .join('\n');
    final prompt = '''
Create a CHARACTER DESIGN REFERENCE SHEET for a 2D illustrated cartoon.
Show EACH recurring character of the story below (infer them from the scenes), full body, front-facing, neutral friendly pose, evenly spaced on a plain light-grey background. Add one small three-quarter view of the main character.
Characters must be appealing, simple, expressive and easy to redraw consistently.
NO text, NO labels, NO numbers, NO watermark.

ART STYLE: ${plan.artStyleBible}
STORY: ${plan.storyTitle}
SCENES:
$briefs
''';
    final img = await _requestGeminiImage(
      apiKey: apiKey,
      prompt: prompt,
      aspectRatio: '16:9',
    );
    if (img != null) {
      _illustrationCache[key] = img;
      await _saveIllustrationFile(img, 'story_${_illustrationKey(plan)}_characters');
    }
    return img;
  }

  static Future<String?> _generateIllustratedSceneHtml({
    required CartoonStoryboardPlan plan,
    required CartoonSceneSpec scene,
    required int width,
    required int height,
    required int fps,
    required bool includeSubtitleBar,
    required String apiKey,
    void Function(String msg)? onStatus,
  }) async {
    final ukey = _illustrationKey(plan);
    final sceneKey = 'scene_${ukey}_${scene.index}_${scene.visualPrompt.hashCode.abs()}';
    final ({List<int> bytes, String mime}) image;

    final cachedImg = _illustrationCache[sceneKey];
    if (cachedImg != null) {
      image = cachedImg;
    } else {
      onStatus?.call(
        'Scene ${scene.index}/${plan.scenes.length}: Designing consistent characters (Gemini Image)...',
      );
      final sheet = await _ensureCharacterSheet(plan: plan, apiKey: apiKey);
      onStatus?.call(
        'Scene ${scene.index}/${plan.scenes.length}: Painting illustration (Gemini Image)...',
      );
      final refNote = sheet != null
          ? 'The attached image is the CHARACTER REFERENCE SHEET. Every character in this scene MUST look exactly like it (same face, proportions, colors, clothing). Do not copy the sheet layout or its plain background.\n'
          : '';
      final prompt = '''
Create ONE finished 2D cartoon illustration: a single wide cinematic frame for an animated story video.
$refNote
ART STYLE: ${plan.artStyleBible}
STORY: ${plan.storyTitle}
SCENE ${scene.index} OF ${plan.scenes.length}: ${scene.title}
WHAT HAPPENS IN THIS FRAME: ${scene.visualPrompt}
MOOD / ACCENT COLOR: ${scene.moodColor}

COMPOSITION RULES:
- Characters are shown full body, fully inside the frame (never cropped), about 40-55% of the frame height, in the lower-middle area.
- Rich layered depth: foreground details, mid-ground, detailed background, atmospheric lighting.
- Keep the bottom 20% and the top 8% of the image visually calm (no important faces or objects there) because a caption will be placed over it.
- Expressive faces, clean confident outlines, polished professional storybook quality.
- ABSOLUTELY NO text, letters, numbers, captions, speech bubbles, logos or watermarks anywhere in the image.
''';
      final gen = await _requestGeminiImage(
        apiKey: apiKey,
        prompt: prompt,
        aspectRatio: _aspectRatioFor(width, height),
        refs: sheet != null ? [sheet] : const [],
      );
      if (gen == null) return null;
      _illustrationCache[sceneKey] = gen;
      await _saveIllustrationFile(
        gen,
        'story_${ukey}_scene${scene.index.toString().padLeft(2, '0')}',
      );
      image = gen;
    }

    onStatus?.call(
      'Scene ${scene.index}/${plan.scenes.length}: Adding camera motion, light and captions...',
    );
    return buildIllustratedSceneHtml(
      plan: plan,
      scene: scene,
      width: width,
      height: height,
      fps: fps,
      imageDataUri: 'data:${image.mime};base64,${base64Encode(image.bytes)}',
      includeSubtitleBar: includeSubtitleBar,
    );
  }

  /// HyperFrames composition for an illustrated scene: slow cinematic camera,
  /// light pulses, a light sweep, floating sparkles, fades and an animated caption.
  /// Uses ONLY a paused GSAP timeline registered in window.__timelines.
  static String buildIllustratedSceneHtml({
    required CartoonStoryboardPlan plan,
    required CartoonSceneSpec scene,
    required int width,
    required int height,
    required int fps,
    required String imageDataUri,
    bool includeSubtitleBar = true,
  }) {
    final compId = 'scene_${scene.index}';
    final dur = scene.durationSec;
    final durStr = dur.toStringAsFixed(2);
    final accent = scene.moodColor;
    final isRtl = _hasRtl(scene.captionText);
    final dirAttr = isRtl ? 'rtl' : 'ltr';
    final fontStack = isRtl
        ? '"Jameel Noori Nastaleeq","Noto Nastaliq Urdu","Urdu Typesetting","Segoe UI",Tahoma,sans-serif'
        : '"Segoe UI",Arial,sans-serif';
    final capLine = isRtl ? '2.0' : '1.32';
    final safeCaption = _escHtml(scene.captionText);
    final sf = math.min(width / 1920.0, height / 1080.0).clamp(0.45, 2.0).toDouble();

    final cam = switch ((scene.index - 1) % 4) {
      0 => (s0: 1.06, s1: 1.18, x0: 0.0, x1: 0.0, y0: 1.2, y1: -1.2),
      1 => (s0: 1.14, s1: 1.14, x0: -3.5, x1: 3.5, y0: 0.0, y1: 0.0),
      2 => (s0: 1.20, s1: 1.06, x0: 0.0, x1: 0.0, y0: -1.2, y1: 1.0),
      _ => (s0: 1.14, s1: 1.14, x0: 3.5, x1: -3.5, y0: 0.0, y1: 0.0),
    };

    var seed = 1000 + scene.index * 7919;
    double rnd() {
      seed = (seed * 16807) % 2147483647;
      return seed / 2147483647.0;
    }

    final sparkDivs = StringBuffer();
    final sparkJs = StringBuffer();
    for (int i = 0; i < 16; i++) {
      final left = (rnd() * 92 + 4).toStringAsFixed(1);
      final top = (rnd() * 50 + 30).toStringAsFixed(1);
      final size = (rnd() * 7 + 4).toStringAsFixed(1);
      final delay = (rnd() * 3.0).toStringAsFixed(2);
      final cycle = (rnd() * 2.0 + 3.0).toStringAsFixed(2);
      final rise = (rnd() * 120 + 90).round();
      final drift = (rnd() * 60 - 30).round();
      sparkDivs.writeln(
        '<div class="sp" id="sp$i" style="left:$left%;top:$top%;width:${size}px;height:${size}px;"></div>',
      );
      sparkJs.writeln('sparks.push({id:"#sp$i",d:$delay,c:$cycle,r:$rise,x:$drift});');
    }

    final captionHtml = includeSubtitleBar && safeCaption.isNotEmpty
        ? '<div id="cap">$safeCaption</div>'
        : '';

    return '''<!DOCTYPE html>
<html lang="${isRtl ? 'ur' : 'en'}">
<head>
<meta charset="UTF-8" />
<script src="./gsap.min.js"></script>
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body { width: ${width}px; height: ${height}px; overflow: hidden; background: #000; }
  #root { position: relative; width: ${width}px; height: ${height}px; overflow: hidden; background: #0B1020; }
  #cam { position: absolute; inset: 0; transform-origin: 50% 50%; }
  #art { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; display: block; }
  #glow { position: absolute; inset: 0; opacity: 0; mix-blend-mode: screen;
    background: radial-gradient(circle at 50% 58%, ${accent}66 0%, transparent 62%); }
  #sweep { position: absolute; inset: 0; opacity: 0; mix-blend-mode: soft-light;
    background: linear-gradient(105deg, transparent 38%, rgba(255,255,255,0.55) 50%, transparent 62%); }
  .sp { position: absolute; border-radius: 50%; opacity: 0;
    background: radial-gradient(circle, rgba(255,255,255,0.95) 0%, ${accent}AA 45%, transparent 72%); }
  #vig { position: absolute; inset: 0; pointer-events: none;
    background: radial-gradient(ellipse at center, transparent 56%, rgba(0,0,0,0.50) 100%); }
  #fade { position: absolute; inset: 0; background: #000; opacity: 1; }
  #cap {
    position: absolute; left: 7%; right: 7%; bottom: ${(46 * sf).round()}px; opacity: 0;
    padding: ${(16 * sf).round()}px ${(34 * sf).round()}px; text-align: center; direction: $dirAttr;
    background: rgba(9, 14, 28, 0.80); border: 2.5px solid $accent; border-radius: ${(20 * sf).round()}px;
    color: #FFFFFF; font-family: $fontStack; font-size: ${(36 * sf).round()}px; font-weight: 800; line-height: $capLine;
  }
</style>
</head>
<body>
  <div id="root" data-composition-id="$compId" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
    <div id="cam"><img id="art" src="$imageDataUri" alt="" /></div>
    <div id="glow"></div>
    $sparkDivs
    <div id="sweep"></div>
    <div id="vig"></div>
    <div id="fade"></div>
    $captionHtml
  </div>
<script>
window.__timelines = window.__timelines || {};
const tl = gsap.timeline({ paused: true });
const D = $durStr;
gsap.set("#cam", { transformOrigin: "50% 50%" });
gsap.set(".sp", { opacity: 0 });

// camera: slow cinematic move across the whole scene
tl.fromTo("#cam",
  { scale: ${cam.s0}, xPercent: ${cam.x0}, yPercent: ${cam.y0} },
  { scale: ${cam.s1}, xPercent: ${cam.x1}, yPercent: ${cam.y1}, duration: D, ease: "sine.inOut" }, 0);

// fade in / out
tl.fromTo("#fade", { opacity: 1 }, { opacity: 0, duration: 0.45, ease: "power2.out" }, 0);
tl.to("#fade", { opacity: 1, duration: 0.4, ease: "power2.in" }, D - 0.4);

// warm light pulses (scheduled, finite)
for (let t = 0.5; t < D - 1.4; t += 2.6) {
  tl.to("#glow", { opacity: 0.55, duration: 1.3, ease: "sine.inOut", yoyo: true, repeat: 1 }, t);
}

// one light sweep across the picture
tl.fromTo("#sweep", { xPercent: -110, opacity: 0.0 },
  { xPercent: 110, opacity: 0.7, duration: Math.max(1.6, D * 0.45), ease: "power1.inOut" }, D * 0.22);

// floating sparkles
const sparks = [];
$sparkJs
sparks.forEach(function (s) {
  for (let t = s.d; t < D - 0.5; t += s.c) {
    tl.fromTo(s.id, { y: 0, x: 0, opacity: 0, scale: 0.6 },
      { y: -s.r, x: s.x, opacity: 0.9, scale: 1.15, duration: s.c * 0.55, ease: "sine.out" }, t);
    tl.to(s.id, { opacity: 0, duration: s.c * 0.35, ease: "sine.in" }, t + s.c * 0.55);
  }
});

// caption
if (document.getElementById("cap")) {
  tl.fromTo("#cap", { opacity: 0, y: 34 }, { opacity: 1, y: 0, duration: 0.5, ease: "power3.out" }, 0.55);
  tl.to("#cap", { opacity: 0, y: 18, duration: 0.35, ease: "power2.in" }, D - 0.75);
}

tl.set({}, {}, D);
window.__timelines["$compId"] = tl;
</script>
</body>
</html>''';
  }

  /// Rich Built-In 8-Scene-Variant 2D SVG Cartoon Engine!
  /// FIXED: Uses strictly 2-layer `<g transform="..."><g class="anim">` wrappers so CSS
  /// `@keyframes` NEVER overrides SVG `translate()`, keeping every character 100% centered
  /// and in crisp focus across all 8 distinct animated scenes!
  static String buildOfflineCartoonSceneHtml({
    required CartoonStoryboardPlan plan,
    required CartoonSceneSpec scene,
    required int width,
    required int height,
    required int fps,
    bool includeSubtitleBar = true,
  }) {
    final durStr = scene.durationSec.toStringAsFixed(2);
    final accent = scene.moodColor;
    final isRtl = _hasRtl(scene.captionText) || _hasRtl(scene.title);
    final dirAttr = isRtl ? 'rtl' : 'ltr';
    final safeTitle = _escHtml(scene.title);
    final safeCaption = _escHtml(scene.captionText);
    final scaleFactor =
        math.min(width / 1920.0, height / 1080.0).clamp(0.45, 2.0).toDouble();
    final variant = (scene.index - 1) % 8;

    final isStickman = plan.artStyleId == 'stickman';
    final isStorybook = plan.artStyleId == 'storybook';

    // Distinct sky/room palette per scene variant (so scenes visually evolve!)
    final scenePalettes = <({String top, String bot, String ground})>[
      (top: '#091024', bot: '#1E293B', ground: '#1E1B4B'), // 0: Late-Night Desk
      (top: '#1F122B', bot: '#3B1D3E', ground: '#181826'), // 1: Challenge / Stress
      (top: '#0F172A', bot: '#1E3A5F', ground: '#0C1A2E'), // 2: Breakthrough Spark
      (top: '#0B162C', bot: '#1B2A4A', ground: '#0F172A'), // 3: Creative Flow
      (top: '#1E3A8A', bot: '#F59E0B', ground: '#1E293B'), // 4: Sunrise Turning Point
      (top: '#090D1F', bot: '#2E1065', ground: '#111827'), // 5: Neon Studio Magic
      (top: '#1E1B4B', bot: '#4C1D95', ground: '#0F172A'), // 6: Viral Celebration
      (top: '#7C2D12', bot: '#F59E0B', ground: '#1E293B'), // 7: Golden Sunset Finale
    ];

    final basePal = scenePalettes[variant];
    final skyTop = isStickman
        ? '#FEFCE8'
        : (isStorybook ? '#38BDF8' : basePal.top);
    final skyBot = isStickman
        ? '#FDE68A'
        : (isStorybook ? '#BAE6FD' : basePal.bot);
    final groundCol = isStickman
        ? '#E2E8F0'
        : (isStorybook ? '#22C55E' : basePal.ground);

    // Consistent hero character outfit across all 8 scenes (Art Style consistency!)
    const heroShirt = '#0EA5E9';
    const heroSkin = '#FCD5B5';
    const heroHair = '#1E293B';
    const heroOutline = '#0B1120';

    final cx = (width * 0.50).round();
    final cy = (height * (variant == 0 ? 0.52 : 0.55)).round();
    final charScale = (scaleFactor * (width < height ? 0.92 : 1.02))
        .clamp(0.45, 1.5)
        .toStringAsFixed(2);

    // Distinct facial expression & arm pose per scene!
    final bool isWorried = variant == 1;
    final bool isExcited = variant == 2 || variant == 6;
    final bool isWorking = variant == 0 || variant == 3;
    final bool isCelebrating = variant == 6;

    final String eyebrowSvg = isWorried
        ? '<path d="M-40,-130 L-12,-124" stroke="#0F172A" stroke-width="6" stroke-linecap="round"/><path d="M40,-130 L12,-124" stroke="#0F172A" stroke-width="6" stroke-linecap="round"/>'
        : isExcited
            ? '<path d="M-40,-132 Q-26,-142 -12,-132" fill="none" stroke="#0F172A" stroke-width="5.5" stroke-linecap="round"/><path d="M12,-132 Q26,-142 40,-132" fill="none" stroke="#0F172A" stroke-width="5.5" stroke-linecap="round"/>'
            : '<path d="M-38,-128 Q-26,-134 -14,-128" fill="none" stroke="#0F172A" stroke-width="5" stroke-linecap="round"/><path d="M14,-128 Q26,-134 38,-128" fill="none" stroke="#0F172A" stroke-width="5" stroke-linecap="round"/>';

    final String mouthSvg = isWorried
        ? '<path class="char-mouth" d="M-18,-72 Q0,-86 18,-72" fill="none" stroke="#0F172A" stroke-width="6" stroke-linecap="round"/>'
        : isExcited
            ? '<path class="char-mouth" d="M-24,-80 Q0,-48 24,-80 Z" fill="#EF4444" stroke="#0B1120" stroke-width="4"/>'
            : '<ellipse class="char-mouth" cx="0" cy="-74" rx="18" ry="10" fill="#EF4444" stroke="#0B1120" stroke-width="4"/>';

    final String rightArmClass = isCelebrating
        ? 'arm-cheer-r'
        : (isWorking ? 'arm-type' : 'arm-wave');
    final String leftArmClass = isCelebrating
        ? 'arm-cheer-l'
        : (isWorking ? 'arm-type-l' : 'arm-idle');

    // Distinct background & foreground props for each of the 8 scenes!
    String sceneBackdropSvg = '';
    String sceneForegroundSvg = '';

    if (variant == 0) {
      // Scene 1: Late-Night Window (Moon + Stars) + Desk Lamp + Laptop + Steaming Chai Cup
      sceneBackdropSvg = '''
        <g transform="translate(${(width * 0.14).round()}, ${(height * 0.14).round()}) scale($charScale)">
          <rect x="0" y="0" width="240" height="220" rx="16" fill="#0B1228" stroke="#475569" stroke-width="10"/>
          <circle cx="170" cy="68" r="32" fill="#FEF08A"/>
          <circle cx="182" cy="60" r="28" fill="#0B1228"/>
          <circle class="twinkle" cx="55" cy="48" r="5" fill="#FFFFFF"/>
          <circle class="twinkle2" cx="95" cy="88" r="4" fill="#BAE6FD"/>
          <circle class="twinkle" cx="120" cy="40" r="3.5" fill="#FDE047"/>
          <line x1="120" y1="0" x2="120" y2="220" stroke="#475569" stroke-width="8"/>
          <line x1="0" y1="110" x2="240" y2="110" stroke="#475569" stroke-width="8"/>
        </g>
        <g transform="translate(${(width * 0.76).round()}, ${(height * 0.22).round()}) scale($charScale)">
          <polygon points="0,40 -140,360 140,360" fill="#FDE047" opacity="0.11"/>
          <path d="M-45,45 L45,45 L25,0 L-25,0 Z" fill="#F59E0B" stroke="#0B1120" stroke-width="5"/>
          <rect x="-8" y="-120" width="16" height="125" fill="#64748B"/>
        </g>''';
      sceneForegroundSvg = '''
        <g transform="translate($cx, ${(height * 0.67).round()}) scale($charScale)">
          <rect x="-460" y="20" width="920" height="44" rx="12" fill="#78350F" stroke="#0B1120" stroke-width="6"/>
          <rect x="-420" y="64" width="840" height="190" fill="#451A03" opacity="0.85"/>
          <!-- Laptop -->
          <rect x="-130" y="-92" width="260" height="114" rx="14" fill="#1E293B" stroke="#0B1120" stroke-width="6"/>
          <rect class="screen-glow" x="-112" y="-76" width="224" height="82" rx="6" fill="#22D3EE"/>
          <rect x="-155" y="14" width="310" height="14" rx="7" fill="#94A3B8" stroke="#0B1120" stroke-width="4"/>
          <!-- Steaming Chai Cup -->
          <g transform="translate(210, -48)">
            <g class="steam-rise">
              <path d="M18,-10 Q6,-34 20,-54" fill="none" stroke="#FFFFFF" stroke-width="5" stroke-linecap="round" opacity="0.75"/>
              <path d="M40,-6 Q52,-30 38,-50" fill="none" stroke="#FFFFFF" stroke-width="5" stroke-linecap="round" opacity="0.65"/>
            </g>
            <rect x="0" y="0" width="60" height="68" rx="12" fill="#F8FAFC" stroke="#0B1120" stroke-width="5"/>
            <path d="M60,14 C84,14 84,52 60,52" fill="none" stroke="#F8FAFC" stroke-width="9"/>
            <rect x="10" y="22" width="40" height="16" rx="4" fill="#D97706"/>
          </g>
        </g>''';
    } else if (variant == 1) {
      // Scene 2: Challenge / Revision Alerts + Ticking Clock
      sceneBackdropSvg = '''
        <g transform="translate(${(width * 0.19).round()}, ${(height * 0.25).round()}) scale($charScale)">
          <g class="float-prop">
            <rect x="-95" y="-50" width="190" height="100" rx="18" fill="#EF4444" stroke="#0B1120" stroke-width="6"/>
            <text x="0" y="14" text-anchor="middle" font-size="44" font-weight="900" fill="#FFFFFF">! ALERT</text>
          </g>
        </g>
        <g transform="translate(${(width * 0.80).round()}, ${(height * 0.26).round()}) scale($charScale)">
          <g class="float-prop2">
            <circle cx="0" cy="0" r="68" fill="#F8FAFC" stroke="#0B1120" stroke-width="7"/>
            <line x1="0" y1="0" x2="0" y2="-40" stroke="#0F172A" stroke-width="7" stroke-linecap="round"/>
            <line class="clock-hand" x1="0" y1="0" x2="32" y2="12" stroke="#EF4444" stroke-width="6" stroke-linecap="round"/>
            <circle cx="0" cy="0" r="7" fill="#0F172A"/>
          </g>
        </g>''';
    } else if (variant == 2) {
      // Scene 3: Breakthrough Idea Lightbulb + Sunburst Rays!
      sceneBackdropSvg = '''
        <g transform="translate($cx, ${(height * 0.30).round()}) scale($charScale)">
          <g class="spin-slow" opacity="0.22">
            <polygon points="0,0 -40,-380 40,-380" fill="#FACC15"/>
            <polygon points="0,0 380,-40 380,40" fill="#FACC15"/>
            <polygon points="0,0 -40,380 40,380" fill="#FACC15"/>
            <polygon points="0,0 -380,-40 -380,40" fill="#FACC15"/>
            <polygon points="0,0 240,-290 290,-240" fill="#FDE047"/>
            <polygon points="0,0 -290,-240 -240,-290" fill="#FDE047"/>
          </g>
        </g>
        <g transform="translate(${(width * 0.68).round()}, ${(height * 0.23).round()}) scale($charScale)">
          <g class="idea-pop">
            <circle cx="0" cy="0" r="68" fill="#FACC15" opacity="0.28"/>
            <path d="M-38,-12 C-38,-56 38,-56 38,-12 C38,14 20,24 18,44 L-18,44 C-20,24 -38,14 -38,-12 Z" fill="#FDE047" stroke="#0B1120" stroke-width="6"/>
            <rect x="-18" y="44" width="36" height="18" rx="5" fill="#94A3B8" stroke="#0B1120" stroke-width="5"/>
            <line x1="0" y1="-88" x2="0" y2="-66" stroke="#FDE047" stroke-width="7" stroke-linecap="round"/>
            <line x1="66" y1="-56" x2="48" y2="-40" stroke="#FDE047" stroke-width="7" stroke-linecap="round"/>
            <line x1="-66" y1="-56" x2="-48" y2="-40" stroke="#FDE047" stroke-width="7" stroke-linecap="round"/>
          </g>
        </g>''';
    } else if (variant == 3) {
      // Scene 4: Hard Work / Creative Gears & Timeline Bars
      sceneBackdropSvg = '''
        <g transform="translate(${(width * 0.18).round()}, ${(height * 0.30).round()}) scale($charScale)">
          <g class="spin-slow">
            <circle cx="0" cy="0" r="56" fill="none" stroke="$accent" stroke-width="18" stroke-dasharray="22 14"/>
            <circle cx="0" cy="0" r="24" fill="$accent"/>
          </g>
        </g>
        <g transform="translate(${(width * 0.80).round()}, ${(height * 0.28).round()}) scale($charScale)">
          <g class="float-prop">
            <rect x="-110" y="-65" width="220" height="130" rx="18" fill="#0F172A" stroke="$accent" stroke-width="5"/>
            <rect x="-86" y="-38" width="120" height="20" rx="8" fill="#22D3EE"/>
            <rect x="-86" y="-4" width="165" height="20" rx="8" fill="#A855F7"/>
            <rect x="-86" y="30" width="95" height="20" rx="8" fill="#10B981"/>
          </g>
        </g>''';
    } else if (variant == 4) {
      // Scene 5: Sunrise Turning Point & Upward Growth Arrow
      sceneBackdropSvg = '''
        <g transform="translate($cx, ${(height * 0.66).round()}) scale($charScale)">
          <circle cx="0" cy="0" r="220" fill="#FDE047" opacity="0.28"/>
          <circle cx="0" cy="0" r="145" fill="#FACC15" opacity="0.45"/>
        </g>
        <g transform="translate(${(width * 0.78).round()}, ${(height * 0.30).round()}) scale($charScale)">
          <g class="float-prop">
            <path d="M-70,60 L-10,5 L30,30 L85,-45" fill="none" stroke="#4ADE80" stroke-width="14" stroke-linecap="round" stroke-linejoin="round"/>
            <polygon points="85,-65 55,-38 102,-24" fill="#4ADE80"/>
          </g>
        </g>''';
    } else if (variant == 5) {
      // Scene 6: Neon Motion Studio & Video Play Screen
      sceneBackdropSvg = '''
        <g transform="translate(${(width * 0.20).round()}, ${(height * 0.30).round()}) scale($charScale)">
          <g class="float-prop2">
            <rect x="-105" y="-65" width="210" height="130" rx="20" fill="#1E1B4B" stroke="#22D3EE" stroke-width="6"/>
            <polygon points="-20,-32 42,0 -20,32" fill="#22D3EE"/>
          </g>
        </g>
        <g transform="translate(${(width * 0.80).round()}, ${(height * 0.32).round()}) scale($charScale)">
          <g class="float-prop">
            <rect x="-54" y="-30" width="20" height="80" rx="8" fill="#EC4899"/>
            <rect x="-20" y="-60" width="20" height="110" rx="8" fill="#A855F7"/>
            <rect x="14" y="-42" width="20" height="92" rx="8" fill="#22D3EE"/>
            <rect x="48" y="-18" width="20" height="68" rx="8" fill="#10B981"/>
          </g>
        </g>''';
    } else if (variant == 6) {
      // Scene 7: Viral Celebration + Confetti Rain + Golden Trophy!
      sceneBackdropSvg = '''
        <g class="confetti-fall">
          <rect x="${(width * 0.14).round()}" y="60" width="22" height="12" rx="4" fill="#FACC15" transform="rotate(25 ${(width * 0.14).round()} 60)"/>
          <rect x="${(width * 0.28).round()}" y="110" width="20" height="12" rx="4" fill="#22D3EE" transform="rotate(-30 ${(width * 0.28).round()} 110)"/>
          <rect x="${(width * 0.42).round()}" y="50" width="24" height="12" rx="4" fill="#EC4899" transform="rotate(40 ${(width * 0.42).round()} 50)"/>
          <rect x="${(width * 0.60).round()}" y="95" width="22" height="12" rx="4" fill="#4ADE80" transform="rotate(-20 ${(width * 0.60).round()} 95)"/>
          <rect x="${(width * 0.74).round()}" y="70" width="24" height="12" rx="4" fill="#A855F7" transform="rotate(35 ${(width * 0.74).round()} 70)"/>
          <rect x="${(width * 0.86).round()}" y="120" width="20" height="12" rx="4" fill="#F97316" transform="rotate(-45 ${(width * 0.86).round()} 120)"/>
        </g>
        <g transform="translate(${(width * 0.78).round()}, ${(height * 0.34).round()}) scale($charScale)">
          <g class="idea-pop">
            <path d="M-48,-55 L48,-55 L36,12 C32,38 -32,38 -36,12 Z" fill="#FACC15" stroke="#0B1120" stroke-width="6"/>
            <rect x="-12" y="34" width="24" height="34" fill="#EAB308" stroke="#0B1120" stroke-width="5"/>
            <rect x="-36" y="64" width="72" height="18" rx="6" fill="#CA8A04" stroke="#0B1120" stroke-width="5"/>
            <text x="0" y="-8" text-anchor="middle" font-size="34" font-weight="900" fill="#0B1120">#1</text>
          </g>
        </g>''';
    } else {
      // Scene 8: Warm Golden Horizon Sunset Finale
      sceneBackdropSvg = '''
        <g transform="translate($cx, ${(height * 0.62).round()}) scale($charScale)">
          <circle cx="0" cy="0" r="240" fill="#FEF08A" opacity="0.22"/>
          <circle cx="0" cy="0" r="150" fill="#FDE047" opacity="0.52"/>
        </g>''';
    }

    return '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8" />
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body { width: ${width}px; height: ${height}px; overflow: hidden; background: $skyTop; font-family: "Segoe UI", "Tahoma", Arial, sans-serif; }
  .stage { position: relative; width: ${width}px; height: ${height}px; overflow: hidden; }
  .cam { width: 100%; height: 100%; animation: camZoom ${durStr}s ease-in-out both; transform-origin: center center; }
  .cloud1 { animation: driftR ${durStr}s linear infinite; }
  .cloud2 { animation: driftL ${durStr}s linear infinite; }
  .twinkle { animation: pulseOp 1.8s ease-in-out infinite; }
  .twinkle2 { animation: pulseOp 2.3s ease-in-out 0.6s infinite; }
  .screen-glow { animation: pulseOp 2.0s ease-in-out infinite; }
  .steam-rise { animation: steamUp 2.2s ease-in-out infinite; }
  .spin-slow { transform-box: fill-box; transform-origin: center center; animation: spin360 12s linear infinite; }
  .clock-hand { transform-box: fill-box; transform-origin: 0% 50%; animation: spin360 4s linear infinite; }
  .float-prop { transform-box: fill-box; transform-origin: center center; animation: floatY 2.4s ease-in-out infinite; }
  .float-prop2 { transform-box: fill-box; transform-origin: center center; animation: floatY 2.8s ease-in-out 0.5s infinite; }
  .confetti-fall { animation: fallDown ${durStr}s linear infinite; }
  .char-body { transform-box: fill-box; transform-origin: bottom center; animation: ${isCelebrating ? 'jumpJoy 0.9s ease-in-out infinite' : 'bob 2.2s ease-in-out infinite'}; }
  .char-head { transform-box: fill-box; transform-origin: bottom center; animation: headTilt 3.0s ease-in-out infinite; }
  .char-eyes { transform-box: fill-box; transform-origin: center center; animation: blink 2.8s ease-in-out infinite; }
  .char-mouth { transform-box: fill-box; transform-origin: center center; animation: talk 0.65s ease-in-out infinite; }
  .arm-wave { transform-box: fill-box; transform-origin: top center; animation: wave 1.3s ease-in-out infinite; }
  .arm-idle { transform-box: fill-box; transform-origin: top center; animation: gentleSway 2.4s ease-in-out infinite; }
  .arm-type { transform-box: fill-box; transform-origin: top center; animation: typeMove 0.45s ease-in-out infinite; }
  .arm-type-l { transform-box: fill-box; transform-origin: top center; animation: typeMove 0.45s ease-in-out 0.22s infinite; }
  .arm-cheer-r { transform-box: fill-box; transform-origin: top center; animation: cheerR 0.7s ease-in-out infinite; }
  .arm-cheer-l { transform-box: fill-box; transform-origin: top center; animation: cheerL 0.7s ease-in-out infinite; }
  .idea-pop { transform-box: fill-box; transform-origin: center center; animation: popIn 0.75s cubic-bezier(.16,1,.3,1) 0.25s both, floatY 2.2s ease-in-out 1.0s infinite; }
  .badge {
    position: absolute; top: ${(36 * scaleFactor).round()}px; left: ${(42 * scaleFactor).round()}px;
    background: rgba(15, 23, 42, 0.88); border: 2px solid $accent; color: #FFFFFF;
    padding: ${(10 * scaleFactor).round()}px ${(22 * scaleFactor).round()}px;
    border-radius: 999px; font-size: ${(24 * scaleFactor).round()}px; font-weight: 800;
    box-shadow: 0 10px 28px rgba(0,0,0,0.40);
    animation: fadeIn 0.5s ease-out both;
  }
  .sub-bar {
    position: absolute; left: 7%; right: 7%; bottom: ${(40 * scaleFactor).round()}px;
    background: rgba(9, 14, 28, 0.92); border: 2.5px solid $accent;
    border-radius: ${(20 * scaleFactor).round()}px;
    padding: ${(18 * scaleFactor).round()}px ${(34 * scaleFactor).round()}px;
    text-align: center; direction: $dirAttr;
    color: #FFFFFF; font-size: ${(36 * scaleFactor).round()}px; font-weight: 800; line-height: 1.32;
    box-shadow: 0 20px 50px rgba(0,0,0,0.58);
    animation: slideUp 0.6s cubic-bezier(.16,1,.3,1) 0.15s both;
  }
  @keyframes camZoom { from { transform: scale(1.0); } to { transform: scale(1.06); } }
  @keyframes driftR { from { transform: translateX(-45px); } to { transform: translateX(95px); } }
  @keyframes driftL { from { transform: translateX(65px); } to { transform: translateX(-75px); } }
  @keyframes pulseOp { 0%,100% { opacity: 0.45; } 50% { opacity: 1.0; } }
  @keyframes steamUp { 0% { opacity: 0; transform: translateY(10px); } 50% { opacity: 0.85; transform: translateY(-10px); } 100% { opacity: 0; transform: translateY(-26px); } }
  @keyframes spin360 { from { transform: rotate(0deg); } to { transform: rotate(360deg); } }
  @keyframes fallDown { from { transform: translateY(-40px); } to { transform: translateY(${(height * 0.55).round()}px); } }
  @keyframes bob { 0%,100% { transform: translateY(0px); } 50% { transform: translateY(-10px); } }
  @keyframes jumpJoy { 0%,100% { transform: translateY(0px); } 50% { transform: translateY(-28px); } }
  @keyframes headTilt { 0%,100% { transform: rotate(-2.5deg); } 50% { transform: rotate(3.5deg); } }
  @keyframes blink { 0%,44%,52%,100% { transform: scaleY(1); } 48% { transform: scaleY(0.1); } }
  @keyframes talk { 0%,100% { transform: scaleY(0.70); } 50% { transform: scaleY(1.25); } }
  @keyframes wave { 0%,100% { transform: rotate(-22deg); } 50% { transform: rotate(26deg); } }
  @keyframes gentleSway { 0%,100% { transform: rotate(10deg); } 50% { transform: rotate(18deg); } }
  @keyframes typeMove { 0%,100% { transform: rotate(-16deg) translateY(0); } 50% { transform: rotate(-6deg) translateY(-8px); } }
  @keyframes cheerR { 0%,100% { transform: rotate(-145deg); } 50% { transform: rotate(-122deg); } }
  @keyframes cheerL { 0%,100% { transform: rotate(145deg); } 50% { transform: rotate(122deg); } }
  @keyframes popIn { from { opacity: 0; transform: scale(0.35); } to { opacity: 1; transform: scale(1); } }
  @keyframes floatY { 0%,100% { transform: translateY(0px); } 50% { transform: translateY(-14px); } }
  @keyframes fadeIn { from { opacity: 0; transform: translateY(-14px); } to { opacity: 1; transform: translateY(0); } }
  @keyframes slideUp { from { opacity: 0; transform: translateY(35px); } to { opacity: 1; transform: translateY(0); } }
</style>
</head>
<body>
  <div id="root" class="stage" data-composition-id="scene_${scene.index}" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
    <div class="cam">
      <svg viewBox="0 0 $width $height" width="$width" height="$height" xmlns="http://www.w3.org/2000/svg">
        <defs>
          <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stop-color="$skyTop"/>
            <stop offset="100%" stop-color="$skyBot"/>
          </linearGradient>
          <radialGradient id="glow" cx="50%" cy="46%" r="50%">
            <stop offset="0%" stop-color="$accent" stop-opacity="0.30"/>
            <stop offset="100%" stop-color="$accent" stop-opacity="0"/>
          </radialGradient>
        </defs>
        <rect width="$width" height="$height" fill="url(#sky)"/>
        <rect width="$width" height="$height" fill="url(#glow)"/>

        <g class="cloud1" opacity="${isStickman ? '0.60' : '0.20'}">
          <ellipse cx="${(width * 0.22).round()}" cy="${(height * 0.18).round()}" rx="${(115 * scaleFactor).round()}" ry="${(38 * scaleFactor).round()}" fill="#FFFFFF"/>
          <ellipse cx="${(width * 0.26).round()}" cy="${(height * 0.15).round()}" rx="${(68 * scaleFactor).round()}" ry="${(34 * scaleFactor).round()}" fill="#FFFFFF"/>
        </g>
        <g class="cloud2" opacity="${isStickman ? '0.50' : '0.16'}">
          <ellipse cx="${(width * 0.78).round()}" cy="${(height * 0.22).round()}" rx="${(125 * scaleFactor).round()}" ry="${(42 * scaleFactor).round()}" fill="#FFFFFF"/>
          <ellipse cx="${(width * 0.74).round()}" cy="${(height * 0.18).round()}" rx="${(72 * scaleFactor).round()}" ry="${(32 * scaleFactor).round()}" fill="#FFFFFF"/>
        </g>

        $sceneBackdropSvg

        <path d="M0,${(height * 0.72).round()} Q${(width * 0.30).round()},${(height * 0.64).round()} ${(width * 0.62).round()},${(height * 0.72).round()} T$width,${(height * 0.69).round()} L$width,$height L0,$height Z" fill="$groundCol" opacity="0.94"/>

        <!-- OUTER STATIC POSITION GROUP (Never animated by CSS -> Character stays 100% CENTERED!) -->
        <g transform="translate($cx, $cy) scale($charScale)">
          <g class="char-body">
            <ellipse cx="0" cy="218" rx="102" ry="20" fill="#000000" opacity="0.30"/>
            <rect x="-52" y="124" width="38" height="88" rx="18" fill="#1E293B" stroke="$heroOutline" stroke-width="5"/>
            <rect x="14" y="124" width="38" height="88" rx="18" fill="#1E293B" stroke="$heroOutline" stroke-width="5"/>

            <!-- Right Arm (2-layer safe wrapper) -->
            <g transform="translate(83, -18)">
              <g class="$rightArmClass">
                <rect x="-17" y="0" width="34" height="118" rx="17" fill="$heroShirt" stroke="$heroOutline" stroke-width="5"/>
                <circle cx="0" cy="116" r="18" fill="$heroSkin" stroke="$heroOutline" stroke-width="4"/>
              </g>
            </g>

            <!-- Left Arm (2-layer safe wrapper) -->
            <g transform="translate(-83, -18)">
              <g class="$leftArmClass">
                <rect x="-17" y="0" width="34" height="118" rx="17" fill="$heroShirt" stroke="$heroOutline" stroke-width="5"/>
                <circle cx="0" cy="116" r="18" fill="$heroSkin" stroke="$heroOutline" stroke-width="4"/>
              </g>
            </g>

            <!-- Torso / Hoodie with Scene Mood Accent Badge -->
            <rect x="-74" y="-36" width="148" height="176" rx="46" fill="$heroShirt" stroke="$heroOutline" stroke-width="6"/>
            <rect x="-32" y="10" width="64" height="22" rx="11" fill="$accent" opacity="0.95"/>

            <!-- Head -->
            <g class="char-head">
              <circle cx="0" cy="-114" r="78" fill="$heroSkin" stroke="$heroOutline" stroke-width="6"/>
              <path d="M-76,-130 C-70,-198 70,-198 76,-130 C44,-156 -44,-156 -76,-130 Z" fill="$heroHair" stroke="$heroOutline" stroke-width="5"/>
              $eyebrowSvg
              <g class="char-eyes">
                <circle cx="-26" cy="-108" r="10.5" fill="#0F172A"/>
                <circle cx="26" cy="-108" r="10.5" fill="#0F172A"/>
                <circle cx="-22" cy="-112" r="3.8" fill="#FFFFFF"/>
                <circle cx="30" cy="-112" r="3.8" fill="#FFFFFF"/>
              </g>
              $mouthSvg
            </g>
          </g>
        </g>

        $sceneForegroundSvg
      </svg>
    </div>
    <div class="badge">Scene ${scene.index}/${plan.scenes.length} • $safeTitle</div>
    ${includeSubtitleBar && safeCaption.isNotEmpty ? '<div class="sub-bar">$safeCaption</div>' : ''}
  </div>
</body>
</html>''';
  }

  // ============================================================================
  // 492+ BUILT-IN HYPERFRAMES MOTION TEMPLATES LIBRARY + LOCAL CLI SCANNER
  // ============================================================================
  static List<HyperFramesTemplateItem>? _cachedBuiltInTemplates;

  static const List<({String id, String label})> templateCategories = [
    (id: 'all', label: 'All Templates'),
    (id: 'cli_official', label: 'CLI Installed'),
    (id: 'intros', label: 'Cinematic Intros'),
    (id: 'lower_thirds', label: 'Lower Thirds'),
    (id: 'subscribe', label: 'Subscribe & CTAs'),
    (id: 'charts', label: 'Charts & Data'),
    (id: 'kinetic', label: 'Kinetic Text'),
    (id: 'promo', label: '3D & Promo Cards'),
    (id: 'chapters', label: 'Chapter Titles'),
    (id: 'timers', label: 'Timers & Counters'),
    (id: 'quotes', label: 'Quotes & Reviews'),
    (id: 'alerts', label: 'Alerts & Tickers'),
    (id: 'callouts', label: 'Callouts & Specs'),
    (id: 'outros', label: 'Outros & End Screens'),
    (id: 'backgrounds', label: 'Animated BGs'),
    (id: 'stingers', label: 'Stingers & Wipes'),
  ];

  /// Returns all 492 built-in parametric HyperFrames templates (cached in memory)
  static List<HyperFramesTemplateItem> get builtInTemplates {
    if (_cachedBuiltInTemplates != null) return _cachedBuiltInTemplates!;

    const themes = <({
      String id,
      String name,
      String accent,
      String sec,
      String bgTop,
      String bgBot,
    })>[
      (id: 'cyber_cyan', name: 'Cyber Cyan', accent: '#22D3EE', sec: '#A855F7', bgTop: '#0F2942', bgBot: '#04060C'),
      (id: 'royal_gold', name: 'Royal Gold', accent: '#FACC15', sec: '#F97316', bgTop: '#261C0A', bgBot: '#090704'),
      (id: 'crimson_pro', name: 'Crimson Pro', accent: '#EF4444', sec: '#F43F5E', bgTop: '#2B0D14', bgBot: '#0A0507'),
      (id: 'emerald_neon', name: 'Emerald Neon', accent: '#10B981', sec: '#06B6D4', bgTop: '#082B22', bgBot: '#030C09'),
      (id: 'violet_pulse', name: 'Violet Pulse', accent: '#A855F7', sec: '#EC4899', bgTop: '#230E3B', bgBot: '#07040E'),
      (id: 'sunset_blaze', name: 'Sunset Blaze', accent: '#F97316', sec: '#FACC15', bgTop: '#331509', bgBot: '#0C0604'),
      (id: 'arctic_ice', name: 'Arctic Ice', accent: '#38BDF8', sec: '#E0F2FE', bgTop: '#0C2538', bgBot: '#040B12'),
      (id: 'hot_magenta', name: 'Hot Magenta', accent: '#EC4899', sec: '#8B5CF6', bgTop: '#320B24', bgBot: '#0B0409'),
      (id: 'lime_matrix', name: 'Lime Matrix', accent: '#84CC16', sec: '#22C55E', bgTop: '#132609', bgBot: '#050A03'),
      (id: 'broadcast_blue', name: 'Broadcast Blue', accent: '#3B82F6', sec: '#06B6D4', bgTop: '#0C1E3D', bgBot: '#030712'),
      (id: 'rose_luxury', name: 'Rose Luxury', accent: '#FB7185', sec: '#FDE047', bgTop: '#2E1019', bgBot: '#090407'),
      (id: 'mono_studio', name: 'Mono Studio', accent: '#FFFFFF', sec: '#94A3B8', bgTop: '#1E293B', bgBot: '#020617'),
    ];

    const categorySpecs = <({
      String catId,
      String catLabel,
      String engine,
      List<({String prefix, String anim, int variant})> styles,
      String sample,
      bool greenDefault,
      double durDefault,
    })>[
      (
        catId: 'intros',
        catLabel: 'Cinematic Intros',
        engine: 'intro',
        styles: [
          (prefix: 'Hero Reveal', anim: 'cinematic', variant: 0),
          (prefix: 'Spotlight Split', anim: 'punchy', variant: 1),
          (prefix: '3D Frame Opener', anim: 'bouncy', variant: 2),
        ],
        sample: 'Gulraiz Studio | Cinematic Motion Intro',
        greenDefault: false,
        durDefault: 5.0,
      ),
      (
        catId: 'lower_thirds',
        catLabel: 'Lower Thirds',
        engine: 'lower_third',
        styles: [
          (prefix: 'Accent Bar LT', anim: 'smooth', variant: 0),
          (prefix: 'Broadcast Pill LT', anim: 'punchy', variant: 1),
          (prefix: 'Minimal Line LT', anim: 'cinematic', variant: 2),
        ],
        sample: 'Gulraiz Yaqoob | Graphic Designer & Video Editor',
        greenDefault: true,
        durDefault: 5.0,
      ),
      (
        catId: 'subscribe',
        catLabel: 'Subscribe & CTAs',
        engine: 'subscribe',
        styles: [
          (prefix: 'YouTube Pill CTA', anim: 'bouncy', variant: 0),
          (prefix: 'Social Card CTA', anim: 'punchy', variant: 1),
          (prefix: 'Floating Bell CTA', anim: 'smooth', variant: 2),
        ],
        sample: 'SUBSCRIBE | Like & Turn On Bell Notifications',
        greenDefault: true,
        durDefault: 4.0,
      ),
      (
        catId: 'charts',
        catLabel: 'Charts & Data',
        engine: 'chart',
        styles: [
          (prefix: 'Horizontal Bars', anim: 'smooth', variant: 0),
          (prefix: 'Vertical Columns', anim: 'bouncy', variant: 1),
          (prefix: 'KPI Stat Cards', anim: 'punchy', variant: 2),
        ],
        sample: 'Channel Growth 2026 | Jan: 28, Feb: 52, Mar: 76, Apr: 98',
        greenDefault: false,
        durDefault: 6.0,
      ),
      (
        catId: 'kinetic',
        catLabel: 'Kinetic Text',
        engine: 'kinetic',
        styles: [
          (prefix: 'Word Pop Slam', anim: 'punchy', variant: 0),
          (prefix: 'Typewriter Reveal', anim: 'smooth', variant: 1),
          (prefix: 'Highlighter Sweep', anim: 'bouncy', variant: 2),
        ],
        sample: 'CREATE VIRAL VIDEOS FASTER WITH AI',
        greenDefault: false,
        durDefault: 5.0,
      ),
      (
        catId: 'promo',
        catLabel: '3D & Promo Cards',
        engine: 'promo',
        styles: [
          (prefix: 'Flash Sale Badge', anim: 'bouncy', variant: 0),
          (prefix: 'Product Spotlight', anim: 'cinematic', variant: 1),
          (prefix: 'Price Drop Card', anim: 'punchy', variant: 2),
        ],
        sample: 'NEW COLLECTION 2026 | Flat 40% Off Today Only',
        greenDefault: false,
        durDefault: 6.0,
      ),
      (
        catId: 'chapters',
        catLabel: 'Chapter Titles',
        engine: 'chapter',
        styles: [
          (prefix: 'Chapter Number', anim: 'cinematic', variant: 0),
          (prefix: 'Documentary Slate', anim: 'smooth', variant: 1),
          (prefix: 'Episode Banner', anim: 'punchy', variant: 2),
        ],
        sample: 'CHAPTER 01 | The Untold Beginning',
        greenDefault: false,
        durDefault: 4.0,
      ),
      (
        catId: 'timers',
        catLabel: 'Timers & Counters',
        engine: 'timer',
        styles: [
          (prefix: 'Ring Countdown', anim: 'smooth', variant: 0),
          (prefix: 'Progress Loader', anim: 'cinematic', variant: 1),
          (prefix: 'Digital Clock HUD', anim: 'punchy', variant: 2),
        ],
        sample: 'STARTING SOON | Get Ready For The Reveal',
        greenDefault: false,
        durDefault: 5.0,
      ),
      (
        catId: 'quotes',
        catLabel: 'Quotes & Reviews',
        engine: 'quote',
        styles: [
          (prefix: 'Editorial Quote', anim: 'cinematic', variant: 0),
          (prefix: '5-Star Review Box', anim: 'bouncy', variant: 1),
          (prefix: 'Social Post Card', anim: 'smooth', variant: 2),
        ],
        sample: 'Consistency beats talent when talent does not stay consistent. | Daily Motivation',
        greenDefault: false,
        durDefault: 6.0,
      ),
      (
        catId: 'alerts',
        catLabel: 'Alerts & Tickers',
        engine: 'alert',
        styles: [
          (prefix: 'Breaking Ticker', anim: 'smooth', variant: 0),
          (prefix: 'Toast Popup Alert', anim: 'bouncy', variant: 1),
          (prefix: 'Live Stream Badge', anim: 'punchy', variant: 2),
        ],
        sample: 'BREAKING NEWS | Live Update Happening Right Now',
        greenDefault: true,
        durDefault: 5.0,
      ),
      (
        catId: 'callouts',
        catLabel: 'Callouts & Specs',
        engine: 'callout',
        styles: [
          (prefix: 'Pointer Callout', anim: 'smooth', variant: 0),
          (prefix: 'Feature Spec Box', anim: 'cinematic', variant: 1),
          (prefix: 'Step 1-2-3 Guide', anim: 'bouncy', variant: 2),
        ],
        sample: 'PRO FEATURE | 4K Export • 60 FPS • Zero Quality Loss',
        greenDefault: true,
        durDefault: 5.0,
      ),
      (
        catId: 'outros',
        catLabel: 'Outros & End Screens',
        engine: 'outro',
        styles: [
          (prefix: 'Watch Next Dual', anim: 'cinematic', variant: 0),
          (prefix: 'Thanks End Card', anim: 'smooth', variant: 1),
          (prefix: 'Follow All Grid', anim: 'bouncy', variant: 2),
        ],
        sample: 'THANKS FOR WATCHING | Subscribe & Watch Next Video',
        greenDefault: false,
        durDefault: 6.0,
      ),
      (
        catId: 'backgrounds',
        catLabel: 'Animated BGs',
        engine: 'background',
        styles: [
          (prefix: 'Aurora Glow Loop', anim: 'cinematic', variant: 0),
          (prefix: 'Cyber Grid Motion', anim: 'smooth', variant: 1),
          (prefix: 'Bokeh Orb Drift', anim: 'smooth', variant: 2),
        ],
        sample: 'Ambient Motion Backdrop',
        greenDefault: false,
        durDefault: 8.0,
      ),
      (
        catId: 'stingers',
        catLabel: 'Stingers & Wipes',
        engine: 'stinger',
        styles: [
          (prefix: 'Diagonal Slash', anim: 'punchy', variant: 0),
          (prefix: 'Center Curtain', anim: 'cinematic', variant: 1),
        ],
        sample: 'NEXT SCENE',
        greenDefault: true,
        durDefault: 2.0,
      ),
    ];

    final list = <HyperFramesTemplateItem>[];
    for (final cat in categorySpecs) {
      for (final st in cat.styles) {
        for (final th in themes) {
          final id = '${cat.catId}_${st.variant}_${th.id}';
          list.add(HyperFramesTemplateItem(
            id: id,
            name: '${st.prefix} — ${th.name}',
            categoryId: cat.catId,
            categoryLabel: cat.catLabel,
            layoutEngine: cat.engine,
            themeName: th.name,
            accentHex: th.accent,
            secondaryHex: th.sec,
            bgTopHex: th.bgTop,
            bgBotHex: th.bgBot,
            animStyle: st.anim,
            layoutVariant: st.variant,
            samplePrompt: cat.sample,
            defaultGreenScreen: cat.greenDefault,
            defaultDurationSec: cat.durDefault,
          ));
        }
      }
    }

    _cachedBuiltInTemplates = list;
    return list;
  }

  /// Scans the user's downloaded local HyperFrames CLI directory for renderable official HTML
  /// templates & caption skins bundled inside `node_modules/hyperframes`.
  static Future<List<HyperFramesTemplateItem>> discoverCliInstalledTemplates() async {
    final found = <HyperFramesTemplateItem>[];
    final root = Directory(p.join(_cliDir, 'node_modules'));
    if (!root.existsSync()) return found;

    final candidateDirs = <Directory>[
      Directory(p.join(root.path, 'hyperframes')),
      Directory(p.join(root.path, '@heygen')),
      Directory(p.join(root.path, '@hyperframes')),
    ];

    const ignoredSegments = [
      'test',
      '__tests__',
      'coverage',
      'docs',
      'storybook',
      'fixture',
      'mock',
      'studio-ui',
      'viewer',
      'devtools',
    ];

    String titleCase(String raw) {
      return raw
          .split(RegExp(r'[\s_\-]+'))
          .where((w) => w.isNotEmpty)
          .map((w) => w.length == 1
              ? w.toUpperCase()
              : '${w[0].toUpperCase()}${w.substring(1)}')
          .join(' ');
    }

    final seenPaths = <String>{};
    for (final dir in candidateDirs) {
      if (!dir.existsSync()) continue;
      try {
        await for (final ent in dir.list(recursive: true, followLinks: false)) {
          if (ent is! File) continue;
          final lower = ent.path.toLowerCase();
          if (!lower.endsWith('.html')) continue;
          if (ignoredSegments.any((seg) => lower.contains(seg))) continue;
          if (!seenPaths.add(ent.path)) continue;

          // Read file content to skip tiny empty stubs & detect caption skins vs compositions
          String snippet = '';
          try {
            if (ent.lengthSync() < 32) continue;
            snippet = await ent.readAsString(encoding: utf8);
          } catch (_) {
            continue;
          }

          final parentName = p.basename(p.dirname(ent.path));
          final baseName = p.basenameWithoutExtension(ent.path);
          final isSkin = lower.contains('caption') || lower.contains('skin');
          final rawLabel = baseName == 'index'
              ? titleCase(parentName)
              : '${titleCase(parentName)} — ${titleCase(baseName)}';
          final cleanName = rawLabel.trim();

          // Extract default duration from HTML if declared
          double defaultDur = 5.0;
          final durM = RegExp(
            r'data-duration\s*=\s*["\x27](\d+(?:\.\d+)?)["\x27]',
            caseSensitive: false,
          ).firstMatch(snippet);
          if (durM != null) {
            defaultDur =
                (double.tryParse(durM.group(1)!) ?? 5.0).clamp(2.0, 15.0);
          }

          found.add(HyperFramesTemplateItem(
            id: 'cli_${seenPaths.length}_${ent.path.hashCode.abs()}',
            name: cleanName.isEmpty
                ? 'CLI Template ${seenPaths.length}'
                : cleanName,
            categoryId: 'cli_official',
            categoryLabel: 'CLI Installed',
            layoutEngine: 'cli_local',
            themeName: isSkin ? 'CLI Caption Skin' : 'HyperFrames CLI',
            accentHex: isSkin ? '#FACC15' : '#10B981',
            secondaryHex: '#06B6D4',
            bgTopHex: '#0F172A',
            bgBotHex: '#04060C',
            animStyle: isSkin ? 'smooth' : 'cinematic',
            layoutVariant: 0,
            samplePrompt: isSkin
                ? 'Your Caption Text Here | Subtitle'
                : '$cleanName | Motion Graphic',
            defaultGreenScreen: isSkin,
            defaultDurationSec: defaultDur,
            localHtmlFilePath: ent.path,
          ));
          if (found.length >= 250) break;
        }
      } catch (_) {}
    }
    found.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return found;
  }

  /// Generates crisp, deterministic HTML5/SVG/CSS for ANY of the 492 built-in templates!
  /// Wraps any built-in catalog template CSS so that when reused as an Auto B-Roll overlay
  /// over a talking-head video (`faceSafeZone != null`), it is cleanly scaled and docked into
  /// a Face-Safe Corner or Side (`top_right`, `top_left`, `left`, `right`) — NEVER over the face!
  static String _buildFaceSafeTemplateCss({
    required String? faceSafeZone,
    required String layoutEngine,
    required int width,
    required int height,
  }) {
    if (faceSafeZone == null || faceSafeZone.isEmpty) return '';
    final isVert = height > width;

    // Lower Third & Alert bars already sit at edge; keep compact & clear of face & center captions
    if (layoutEngine == 'lower_third') {
      return isVert
          ? '.pos{left:50% !important;right:auto !important;bottom:auto !important;top:6% !important;transform:translateX(-50%) scale(0.72) !important;transform-origin:top center !important;}'
          : '.pos{left:3% !important;right:auto !important;bottom:auto !important;top:5% !important;transform:scale(0.68) !important;transform-origin:top left !important;}';
    }
    if (layoutEngine == 'alert') {
      return '.ticker{bottom:auto !important;top:${isVert ? '5%' : '4%'} !important;left:4% !important;right:4% !important;border-radius:14px !important;transform:scale(${isVert ? '0.78' : '0.68'}) !important;transform-origin:top center !important;}';
    }

    // All other templates (callout, chart, quote, promo, chapter, timer, kinetic, subscribe):
    // Dock cleanly in Face-Safe Corners / Sides — leaves center 36%..64% 100% open for Talking Head!
    final zone = (faceSafeZone == 'bottom') ? 'top_right' : faceSafeZone;
    if (isVert) {
      // 9:16 Vertical Reels/Shorts: dock cleanly in upper band above speaker's head
      final tx = zone == 'top_left' || zone == 'left'
          ? '-8%'
          : (zone == 'top_right' || zone == 'right' ? '8%' : '0%');
      return '.stage{background:transparent !important;transform:translate($tx,-33%) scale(0.60) !important;transform-origin:center center !important;}';
    }

    // 16:9 Landscape Talking-Head: STRICT edge-docking (left/right/top corners) — NEVER touches center face/chest or bottom captions!
    final String alignCss = switch (zone) {
      'top_left' => 'justify-content:flex-start !important;align-items:flex-start !important;padding:4% 0 0 3% !important;transform-origin:top left !important;',
      'left' => 'justify-content:flex-start !important;align-items:center !important;padding:0 0 12% 3% !important;transform-origin:center left !important;',
      'right' => 'justify-content:flex-end !important;align-items:center !important;padding:0 3% 12% 0 !important;transform-origin:center right !important;',
      'top_right' || _ => 'justify-content:flex-end !important;align-items:flex-start !important;padding:4% 3% 0 0 !important;transform-origin:top right !important;',
    };
    final sc = layoutEngine == 'callout'
        ? '0.42'
        : (layoutEngine == 'subscribe' ? '0.44' : '0.36');
    return '.stage{background:transparent !important;display:flex !important;$alignCss}'
        '.stage>*{transform:scale($sc) !important;transform-origin:inherit !important;max-width:92% !important;}';
  }

  static String buildCatalogTemplateHtml({
    required HyperFramesTemplateItem template,
    required String prompt,
    required double durationSec,
    required int width,
    required int height,
    required int fps,
    required bool greenScreenBg,
    String? faceSafeZone,
  }) {
    final lines = prompt
        .split(RegExp(r'[\n|]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final mainTitle = lines.isNotEmpty ? lines.first : template.name;
    final subTitle = lines.length > 1 ? lines[1] : template.categoryLabel;
    final isRtl = _hasRtl(mainTitle) || _hasRtl(subTitle);
    final dirAttr = isRtl ? 'rtl' : 'ltr';
    final safeTitle = _escHtml(mainTitle);
    final safeSub = _escHtml(subTitle);

    final ac = template.accentHex;
    final sc = template.secondaryHex;
    final bgCss = greenScreenBg
        ? '#00FF00'
        : 'radial-gradient(circle at 25% 20%, ${template.bgTopHex} 0%, ${template.bgBotHex} 88%)';
    final faceSafeCss = _buildFaceSafeTemplateCss(
      faceSafeZone: faceSafeZone,
      layoutEngine: template.layoutEngine,
      width: width,
      height: height,
    );
    final greenSafeCss = (greenScreenBg
            ? '.card,.box,.panel,.kpi,.ticker,.hero,.bar,.btn,.dot,.pill{box-shadow:none !important;}'
            : '') +
        (faceSafeCss.isNotEmpty ? '\n$faceSafeCss' : '');
    final durStr = durationSec.toStringAsFixed(2);
    final exitDelay = math.max(0.7, durationSec - 0.5).toStringAsFixed(2);
    final sf = math.min(width / 1920.0, height / 1080.0).clamp(0.45, 2.0).toDouble();
    final v = template.layoutVariant;
    final ease = template.animStyle == 'bouncy'
        ? 'cubic-bezier(.34,1.56,.64,1)'
        : (template.animStyle == 'punchy'
            ? 'cubic-bezier(.22,1,.36,1)'
            : 'cubic-bezier(.16,1,.3,1)');

    switch (template.layoutEngine) {
      case 'lower_third':
        final alignSide = v == 1
            ? 'left: 50%; transform: translateX(-50%);'
            : (isRtl
                ? 'right: ${(80 * sf).round()}px;'
                : 'left: ${(80 * sf).round()}px;');
        final cardRadius = v == 1 ? 999 : (v == 2 ? 4 : (14 * sf).round());
        final barW = ((v == 2 ? 6 : 12) * sf).round();
        final cardBg = v == 2 ? 'rgba(9,13,24,0.82)' : 'rgba(11,17,32,0.95)';
        final cardBorder = v == 2 ? '0' : '2px solid ${ac}88';
        final cardBorderBot = v == 2 ? '4px solid $ac' : '2px solid ${ac}88';
        final barHtml = v == 1 ? '' : '<div class="bar"></div>';
        return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/><style>
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:${width}px;height:${height}px;overflow:hidden;background:$bgCss;font-family:"Segoe UI","Tahoma",Arial,sans-serif}
.stage{position:relative;width:${width}px;height:${height}px}
.pos{position:absolute;$alignSide bottom:${(95 * sf).round()}px}
.lt{display:flex;align-items:stretch;gap:${(16 * sf).round()}px;direction:$dirAttr;
  animation:ltIn 0.7s $ease 0.08s both, ltOut 0.45s ease-in ${exitDelay}s forwards}
.bar{width:${barW}px;border-radius:8px;background:linear-gradient(180deg,$ac,$sc);box-shadow:0 0 24px ${ac}99;transform-origin:bottom;animation:barUp 0.55s $ease both}
.card{background:$cardBg;border:$cardBorder;border-bottom:$cardBorderBot;border-radius:${cardRadius}px;padding:${(20 * sf).round()}px ${(38 * sf).round()}px;box-shadow:0 22px 52px rgba(0,0,0,0.55)}
.t{font-size:${(50 * sf).round()}px;font-weight:900;color:#FFF;line-height:1.15}
.s{margin-top:${(6 * sf).round()}px;font-size:${(26 * sf).round()}px;font-weight:700;color:$ac}
@keyframes ltIn{from{opacity:0;transform:translateY(55px) scale(0.92)}to{opacity:1;transform:translateY(0) scale(1)}}
@keyframes ltOut{from{opacity:1;transform:translateY(0)}to{opacity:0;transform:translateY(45px)}}
@keyframes barUp{from{transform:scaleY(0)}to{transform:scaleY(1)}}

$greenSafeCss</style></head><body>
<div id="root" class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
  <div class="pos"><div class="lt">$barHtml<div class="card"><div class="t">$safeTitle</div><div class="s">$safeSub</div></div></div></div>
</div></body></html>''';

      case 'subscribe':
        final isCard = v == 1;
        final boxRadius = isCard ? (26 * sf).round() : 999;
        final btnRadius = isCard ? (14 * sf).round() : 999;
        final stageAlign = v == 2 ? 'center' : 'flex-end';
        final stagePad = v == 2 ? 0 : (95 * sf).round();
        return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/><style>
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:${width}px;height:${height}px;overflow:hidden;background:$bgCss;font-family:"Segoe UI","Tahoma",Arial,sans-serif}
.stage{width:${width}px;height:${height}px;display:flex;align-items:$stageAlign;justify-content:center;padding-bottom:${stagePad}px}
.box{display:flex;align-items:center;gap:${(24 * sf).round()}px;direction:$dirAttr;
  background:rgba(12,18,34,0.96);border:2.5px solid ${ac}99;
  border-radius:${boxRadius}px;
  padding:${(20 * sf).round()}px ${(36 * sf).round()}px;box-shadow:0 26px 60px rgba(0,0,0,0.6);
  animation:popIn 0.65s $ease 0.1s both, popOut 0.45s ease-in ${exitDelay}s forwards}
.btn{background:linear-gradient(135deg,$ac,$sc);color:#090D16;font-weight:900;font-size:${(34 * sf).round()}px;
  padding:${(14 * sf).round()}px ${(34 * sf).round()}px;border-radius:${btnRadius}px;
  box-shadow:0 8px 28px ${ac}88;animation:pulse 0.85s ease-in-out 1.0s 2}
.sub{font-size:${(26 * sf).round()}px;font-weight:700;color:#E2E8F0}
.bell{width:${(62 * sf).round()}px;height:${(62 * sf).round()}px;border-radius:50%;background:$ac;
  display:flex;align-items:center;justify-content:center;font-size:${(32 * sf).round()}px;
  animation:ring 0.6s ease-in-out 1.3s 2}
@keyframes popIn{from{opacity:0;transform:translateY(85px) scale(0.75)}to{opacity:1;transform:translateY(0) scale(1)}}
@keyframes popOut{from{opacity:1;transform:scale(1)}to{opacity:0;transform:translateY(70px) scale(0.85)}}
@keyframes pulse{0%,100%{transform:scale(1)}50%{transform:scale(1.1)}}
@keyframes ring{0%,100%{transform:rotate(0)}25%{transform:rotate(-20deg)}75%{transform:rotate(20deg)}}

$greenSafeCss</style></head><body>
<div id="root" class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
  <div class="box"><div class="btn">$safeTitle</div><div class="sub">$safeSub</div><div class="bell">&#128276;</div></div>
</div></body></html>''';

      case 'chart':
        final pairs = <({String label, double val})>[];
        for (final m in RegExp(r'([A-Za-z0-9\u0600-\u06FF\s]{1,20})[:=]\s*(\d+(?:\.\d+)?)').allMatches(prompt)) {
          final l = m.group(1)!.trim();
          final numVal = double.tryParse(m.group(2)!) ?? 50;
          if (l.isNotEmpty) pairs.add((label: l, val: numVal));
        }
        if (pairs.length < 2) {
          pairs
            ..clear()
            ..addAll(const [
              (label: 'Jan', val: 34),
              (label: 'Feb', val: 58),
              (label: 'Mar', val: 79),
              (label: 'Apr', val: 96),
            ]);
        }
        final maxVal = pairs.fold<double>(1.0, (m, e) => e.val > m ? e.val : m);
        final buf = StringBuffer();
        if (v == 1) {
          for (int i = 0; i < pairs.length && i < 6; i++) {
            final pct = ((pairs[i].val / maxVal) * 100).clamp(15, 100).round();
            final d = (0.2 + i * 0.14).toStringAsFixed(2);
            buf.writeln(
              '<div class="col"><div class="val">${pairs[i].val.toStringAsFixed(0)}</div><div class="bar-wrap"><div class="vbar" style="--h:${pct}%;animation-delay:${d}s"></div></div><div class="clbl">${_escHtml(pairs[i].label)}</div></div>',
            );
          }
          return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/><style>
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:${width}px;height:${height}px;overflow:hidden;background:$bgCss;font-family:"Segoe UI","Tahoma",Arial,sans-serif}
.stage{width:${width}px;height:${height}px;display:flex;align-items:center;justify-content:center;padding:${(60 * sf).round()}px}
.panel{width:84%;background:rgba(10,16,30,0.94);border:2px solid ${ac}66;border-radius:${(24 * sf).round()}px;padding:${(42 * sf).round()}px;box-shadow:0 30px 70px rgba(0,0,0,0.55)}
.h{font-size:${(48 * sf).round()}px;font-weight:900;color:#FFF;margin-bottom:${(36 * sf).round()}px;direction:$dirAttr}
.cols{display:flex;align-items:flex-end;justify-content:space-around;height:${(420 * sf).round()}px;gap:${(24 * sf).round()}px}
.col{flex:1;height:100%;display:flex;flex-direction:column;align-items:center;justify-content:flex-end;gap:${(12 * sf).round()}px}
.bar-wrap{width:68%;flex:1;display:flex;align-items:flex-end;background:rgba(255,255,255,0.06);border-radius:${(12 * sf).round()}px;overflow:hidden}
.vbar{width:100%;height:0;background:linear-gradient(180deg,$ac,$sc);border-radius:${(12 * sf).round()}px;animation:growH 1.1s $ease both}
.val{font-size:${(28 * sf).round()}px;font-weight:900;color:$ac}
.clbl{font-size:${(24 * sf).round()}px;font-weight:700;color:#CBD5E1}
@keyframes growH{from{height:0%}to{height:var(--h)}}

$greenSafeCss</style></head><body>
<div id="root" class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
  <div class="panel"><div class="h">$safeTitle</div><div class="cols">$buf</div></div>
</div></body></html>''';
        }
        if (v == 2) {
          for (int i = 0; i < pairs.length && i < 4; i++) {
            final d = (0.15 + i * 0.16).toStringAsFixed(2);
            buf.writeln(
              '<div class="kpi" style="animation-delay:${d}s"><div class="kl">${_escHtml(pairs[i].label)}</div><div class="kv">${pairs[i].val.toStringAsFixed(0)}</div><div class="kbar"></div></div>',
            );
          }
          return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/><style>
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:${width}px;height:${height}px;overflow:hidden;background:$bgCss;font-family:"Segoe UI","Tahoma",Arial,sans-serif}
.stage{width:${width}px;height:${height}px;display:flex;flex-direction:column;align-items:center;justify-content:center;padding:${(64 * sf).round()}px;gap:${(36 * sf).round()}px}
.h{font-size:${(56 * sf).round()}px;font-weight:900;color:#FFF;direction:$dirAttr}
.grid{display:flex;gap:${(26 * sf).round()}px;width:86%;justify-content:center}
.kpi{flex:1;background:rgba(12,18,34,0.95);border:2px solid ${ac}77;border-radius:${(22 * sf).round()}px;padding:${(36 * sf).round()}px;text-align:center;box-shadow:0 24px 55px rgba(0,0,0,0.5);animation:kpiIn 0.7s $ease both}
.kl{font-size:${(26 * sf).round()}px;font-weight:700;color:#94A3B8;text-transform:uppercase;letter-spacing:2px}
.kv{font-size:${(84 * sf).round()}px;font-weight:900;color:$ac;margin:${(14 * sf).round()}px 0}
.kbar{height:${(8 * sf).round()}px;border-radius:99px;background:linear-gradient(90deg,$ac,$sc)}
@keyframes kpiIn{from{opacity:0;transform:translateY(50px) scale(0.86)}to{opacity:1;transform:translateY(0) scale(1)}}

$greenSafeCss</style></head><body>
<div id="root" class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
  <div class="h">$safeTitle</div><div class="grid">$buf</div>
</div></body></html>''';
        }
        for (int i = 0; i < pairs.length && i < 6; i++) {
          final pct = ((pairs[i].val / maxVal) * 100).clamp(12, 100).round();
          final d = (0.2 + i * 0.15).toStringAsFixed(2);
          buf.writeln(
            '<div class="row"><div class="lbl">${_escHtml(pairs[i].label)}</div><div class="trk"><div class="fill" style="--w:${pct}%;animation-delay:${d}s"><span>${pairs[i].val.toStringAsFixed(0)}</span></div></div></div>',
          );
        }
        return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/><style>
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:${width}px;height:${height}px;overflow:hidden;background:$bgCss;font-family:"Segoe UI","Tahoma",Arial,sans-serif}
.stage{width:${width}px;height:${height}px;display:flex;align-items:center;justify-content:center;padding:${(64 * sf).round()}px}
.panel{width:84%;background:rgba(10,16,30,0.94);border:2px solid ${ac}66;border-radius:${(24 * sf).round()}px;padding:${(44 * sf).round()}px;box-shadow:0 30px 70px rgba(0,0,0,0.55)}
.h{font-size:${(50 * sf).round()}px;font-weight:900;color:#FFF;margin-bottom:${(32 * sf).round()}px;direction:$dirAttr}
.row{display:flex;align-items:center;gap:${(20 * sf).round()}px;margin-bottom:${(22 * sf).round()}px}
.lbl{width:${(180 * sf).round()}px;font-size:${(28 * sf).round()}px;font-weight:700;color:#CBD5E1;text-align:right}
.trk{flex:1;height:${(50 * sf).round()}px;background:rgba(255,255,255,0.08);border-radius:${(12 * sf).round()}px;overflow:hidden}
.fill{height:100%;width:0%;background:linear-gradient(90deg,$ac,$sc);border-radius:${(12 * sf).round()}px;display:flex;align-items:center;justify-content:flex-end;padding-right:${(16 * sf).round()}px;font-size:${(24 * sf).round()}px;font-weight:900;color:#090D16;animation:growW 1.1s $ease both}
@keyframes growW{from{width:0%}to{width:var(--w)}}

$greenSafeCss</style></head><body>
<div id="root" class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
  <div class="panel"><div class="h">$safeTitle</div>$buf</div>
</div></body></html>''';

      case 'kinetic':
        final words = mainTitle.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
        final spans = StringBuffer();
        for (int i = 0; i < words.length; i++) {
          final d = (0.1 + i * 0.2).toStringAsFixed(2);
          final hi = i == words.length - 1 || i % 3 == 1;
          spans.writeln('<span class="w ${hi ? "hi" : ""}" style="animation-delay:${d}s">${_escHtml(words[i])}</span>');
        }
        final padV = v == 2 ? (8 * sf).round() : 0;
        final padH = v == 2 ? (22 * sf).round() : 0;
        final hiCol = v == 2 ? '#090D16' : ac;
        final hiBg = v == 2 ? ac : 'transparent';
        final hiShadow = v == 2 ? 'none' : '0 0 36px ${ac}AA';
        final wpFrom = v == 1 ? 'translateY(0px) scaleX(0.3)' : 'translateY(65px) scale(0.7)';
        return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/><style>
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:${width}px;height:${height}px;overflow:hidden;background:$bgCss;font-family:"Segoe UI","Tahoma",Arial,sans-serif}
.stage{width:${width}px;height:${height}px;display:flex;align-items:center;justify-content:center;padding:8%;direction:$dirAttr}
.words{display:flex;flex-wrap:wrap;justify-content:center;gap:${(20 * sf).round()}px}
.w{display:inline-block;font-size:${(98 * sf).round()}px;font-weight:900;color:#FFF;padding:${padV}px ${padH}px;border-radius:${(14 * sf).round()}px;text-shadow:0 12px 32px rgba(0,0,0,0.65);animation:wp 0.55s $ease both}
.w.hi{color:$hiCol;background:$hiBg;text-shadow:$hiShadow}
@keyframes wp{from{opacity:0;transform:$wpFrom}to{opacity:1;transform:translateY(0) scale(1)}}

$greenSafeCss</style></head><body>
<div id="root" class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
  <div class="words">$spans</div>
</div></body></html>''';

      case 'chapter':
        final txtAlign = v == 1 ? 'left' : 'center';
        final ruleMargin = v == 1
            ? '0 0 ${(22 * sf).round()}px 0'
            : '0 auto ${(22 * sf).round()}px auto';
        return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/><style>
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:${width}px;height:${height}px;overflow:hidden;background:$bgCss;font-family:"Segoe UI","Tahoma",Arial,sans-serif}
.stage{width:${width}px;height:${height}px;display:flex;align-items:center;justify-content:center;direction:$dirAttr}
.wrap{text-align:$txtAlign;max-width:80%;animation:fadeIn 0.8s $ease both}
.num{font-size:${(30 * sf).round()}px;font-weight:900;letter-spacing:6px;color:$ac;margin-bottom:${(18 * sf).round()}px}
.rule{width:${(320 * sf).round()}px;height:${(5 * sf).round()}px;background:linear-gradient(90deg,$ac,$sc);margin:$ruleMargin;animation:growR 0.7s $ease 0.2s both}
.t{font-size:${(88 * sf).round()}px;font-weight:900;color:#FFF;line-height:1.12}
@keyframes fadeIn{from{opacity:0;transform:translateY(40px)}to{opacity:1;transform:translateY(0)}}
@keyframes growR{from{transform:scaleX(0)}to{transform:scaleX(1)}}

$greenSafeCss</style></head><body>
<div id="root" class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
  <div class="wrap"><div class="num">$safeTitle</div><div class="rule"></div><div class="t">$safeSub</div></div>
</div></body></html>''';

      case 'timer':
        final bodyHtml = v == 1
            ? '<div class="t">$safeTitle</div><div class="bar-bg"><div class="bar-fg"></div></div><div class="s">$safeSub</div>'
            : '<svg class="ring" viewBox="0 0 320 320"><circle cx="160" cy="160" r="140" fill="none" stroke="rgba(255,255,255,0.12)" stroke-width="18"/><circle class="prog" cx="160" cy="160" r="140" fill="none" stroke="$ac" stroke-width="18" stroke-linecap="round" transform="rotate(-90 160 160)"/><text x="160" y="176" text-anchor="middle" fill="#FFF" font-size="48" font-weight="900">${durationSec.round()}s</text></svg><div class="t">$safeTitle</div><div class="s">$safeSub</div>';
        return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/><style>
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:${width}px;height:${height}px;overflow:hidden;background:$bgCss;font-family:"Segoe UI","Tahoma",Arial,sans-serif}
.stage{width:${width}px;height:${height}px;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:${(34 * sf).round()}px;direction:$dirAttr}
.ring{width:${(320 * sf).round()}px;height:${(320 * sf).round()}px}
.prog{stroke-dasharray:880;stroke-dashoffset:880;animation:draw ${durStr}s linear forwards}
.bar-bg{width:64%;height:${(26 * sf).round()}px;background:rgba(255,255,255,0.12);border-radius:99px;overflow:hidden;border:2px solid ${ac}66}
.bar-fg{height:100%;width:0%;background:linear-gradient(90deg,$ac,$sc);animation:fillP ${durStr}s linear forwards}
.t{font-size:${(64 * sf).round()}px;font-weight:900;color:#FFF;letter-spacing:2px}
.s{font-size:${(30 * sf).round()}px;font-weight:600;color:$ac}
@keyframes draw{from{stroke-dashoffset:880}to{stroke-dashoffset:0}}
@keyframes fillP{from{width:0%}to{width:100%}}

$greenSafeCss</style></head><body>
<div id="root" class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
  $bodyHtml
</div></body></html>''';

      case 'quote':
        final headerMark = v == 1
            ? '<div class="stars">&#9733;&#9733;&#9733;&#9733;&#9733;</div>'
            : '<div class="mark">&ldquo;</div>';
        return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/><style>
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:${width}px;height:${height}px;overflow:hidden;background:$bgCss;font-family:"Segoe UI","Tahoma",Arial,sans-serif}
.stage{width:${width}px;height:${height}px;display:flex;align-items:center;justify-content:center;padding:8%}
.card{max-width:82%;background:rgba(12,18,34,0.92);border:2px solid ${ac}77;border-radius:${(28 * sf).round()}px;padding:${(58 * sf).round()}px ${(68 * sf).round()}px;direction:$dirAttr;box-shadow:0 32px 75px rgba(0,0,0,0.55);animation:qIn 0.8s $ease both}
.mark{font-size:${(82 * sf).round()}px;line-height:0.7;color:$ac;font-weight:900;margin-bottom:${(18 * sf).round()}px}
.stars{font-size:${(42 * sf).round()}px;color:#FACC15;margin-bottom:${(18 * sf).round()}px;letter-spacing:6px}
.q{font-size:${(48 * sf).round()}px;font-weight:800;color:#FFF;line-height:1.35}
.a{margin-top:${(26 * sf).round()}px;font-size:${(28 * sf).round()}px;font-weight:700;color:$ac}
@keyframes qIn{from{opacity:0;transform:scale(0.88) translateY(40px)}to{opacity:1;transform:scale(1) translateY(0)}}

$greenSafeCss</style></head><body>
<div id="root" class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
  <div class="card">$headerMark<div class="q">$safeTitle</div><div class="a">&mdash; $safeSub</div></div>
</div></body></html>''';

      case 'alert':
        return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/><style>
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:${width}px;height:${height}px;overflow:hidden;background:$bgCss;font-family:"Segoe UI","Tahoma",Arial,sans-serif}
.stage{position:relative;width:${width}px;height:${height}px}
.ticker{position:absolute;left:0;right:0;bottom:${(72 * sf).round()}px;display:flex;align-items:center;direction:$dirAttr;
  background:rgba(10,14,26,0.96);border-top:4px solid $ac;border-bottom:4px solid $ac;
  animation:slideIn 0.6s $ease both, slideOut 0.45s ease-in ${exitDelay}s forwards}
.tag{background:$ac;color:#090D16;font-weight:900;font-size:${(30 * sf).round()}px;padding:${(20 * sf).round()}px ${(34 * sf).round()}px;white-space:nowrap}
.msg{font-size:${(32 * sf).round()}px;font-weight:700;color:#FFF;padding:0 ${(32 * sf).round()}px}
@keyframes slideIn{from{transform:translateY(120px);opacity:0}to{transform:translateY(0);opacity:1}}
@keyframes slideOut{from{transform:translateY(0);opacity:1}to{transform:translateY(120px);opacity:0}}

$greenSafeCss</style></head><body>
<div id="root" class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
  <div class="ticker"><div class="tag">$safeTitle</div><div class="msg">$safeSub</div></div>
</div></body></html>''';

      case 'callout':
        return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/><style>
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:${width}px;height:${height}px;overflow:hidden;background:$bgCss;font-family:"Segoe UI","Tahoma",Arial,sans-serif}
.stage{position:relative;width:${width}px;height:${height}px;display:flex;align-items:center;justify-content:center}
.pin-wrap{display:flex;align-items:center;gap:${(16 * sf).round()}px;direction:$dirAttr;animation:cIn 0.7s $ease both, cOut 0.4s ease-in ${exitDelay}s forwards}
.dot{width:${(28 * sf).round()}px;height:${(28 * sf).round()}px;border-radius:50%;background:$ac;box-shadow:0 0 0 ${(12 * sf).round()}px ${ac}44;animation:ping 1.2s ease-in-out infinite}
.arm{width:${(90 * sf).round()}px;height:${(4 * sf).round()}px;background:$ac}
.box{background:rgba(10,16,30,0.95);border:2px solid $ac;border-radius:${(16 * sf).round()}px;padding:${(24 * sf).round()}px ${(36 * sf).round()}px;box-shadow:0 22px 48px rgba(0,0,0,0.55)}
.t{font-size:${(38 * sf).round()}px;font-weight:900;color:$ac}
.s{margin-top:${(6 * sf).round()}px;font-size:${(26 * sf).round()}px;font-weight:600;color:#FFF}
@keyframes cIn{from{opacity:0;transform:scale(0.8)}to{opacity:1;transform:scale(1)}}
@keyframes cOut{from{opacity:1}to{opacity:0}}
@keyframes ping{0%,100%{transform:scale(1)}50%{transform:scale(1.22)}}

$greenSafeCss</style></head><body>
<div id="root" class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
  <div class="pin-wrap"><div class="dot"></div><div class="arm"></div><div class="box"><div class="t">$safeTitle</div><div class="s">$safeSub</div></div></div>
</div></body></html>''';

      case 'outro':
        return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/><style>
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:${width}px;height:${height}px;overflow:hidden;background:$bgCss;font-family:"Segoe UI","Tahoma",Arial,sans-serif}
.stage{width:${width}px;height:${height}px;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:${(34 * sf).round()}px;padding:6%;direction:$dirAttr}
.t{font-size:${(68 * sf).round()}px;font-weight:900;color:#FFF;animation:up 0.7s $ease both}
.s{font-size:${(30 * sf).round()}px;font-weight:700;color:$ac;animation:up 0.7s $ease 0.15s both}
.cards{display:flex;gap:${(36 * sf).round()}px;width:82%;justify-content:center;margin-top:${(12 * sf).round()}px}
.slot{flex:1;height:${(300 * sf).round()}px;border:3px dashed ${ac}AA;border-radius:${(22 * sf).round()}px;background:rgba(15,23,42,0.55);display:flex;align-items:center;justify-content:center;color:#CBD5E1;font-size:${(28 * sf).round()}px;font-weight:800;animation:up 0.8s $ease 0.25s both}
@keyframes up{from{opacity:0;transform:translateY(40px)}to{opacity:1;transform:translateY(0)}}

$greenSafeCss</style></head><body>
<div id="root" class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
  <div class="t">$safeTitle</div><div class="s">$safeSub</div>
  <div class="cards"><div class="slot">WATCH NEXT</div><div class="slot">PLAYLIST</div></div>
</div></body></html>''';

      case 'background':
        final gridDisp = v == 1 ? 'block' : 'none';
        return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/><style>
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:${width}px;height:${height}px;overflow:hidden;background:$bgCss}
.stage{position:relative;width:${width}px;height:${height}px;overflow:hidden}
.o1,.o2,.o3{position:absolute;border-radius:50%;filter:blur(${(70 * sf).round()}px)}
.o1{width:${(760 * sf).round()}px;height:${(760 * sf).round()}px;background:${ac}55;top:-12%;left:-8%;animation:m1 ${durStr}s ease-in-out infinite}
.o2{width:${(680 * sf).round()}px;height:${(680 * sf).round()}px;background:${sc}55;bottom:-15%;right:-6%;animation:m2 ${durStr}s ease-in-out infinite}
.o3{width:${(460 * sf).round()}px;height:${(460 * sf).round()}px;background:${ac}33;top:35%;left:40%;animation:m1 ${durStr}s ease-in-out reverse infinite}
.grid{position:absolute;inset:0;background-image:linear-gradient(${ac}22 1px,transparent 1px),linear-gradient(90deg,${ac}22 1px,transparent 1px);background-size:${(72 * sf).round()}px ${(72 * sf).round()}px;display:$gridDisp;animation:scrollG ${durStr}s linear infinite}
@keyframes m1{0%,100%{transform:translate(0,0) scale(1)}50%{transform:translate(120px,80px) scale(1.18)}}
@keyframes m2{0%,100%{transform:translate(0,0) scale(1)}50%{transform:translate(-130px,-70px) scale(1.15)}}
@keyframes scrollG{from{background-position:0 0}to{background-position:0 ${(144 * sf).round()}px}}

$greenSafeCss</style></head><body>
<div id="root" class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
  <div class="o1"></div><div class="o2"></div><div class="o3"></div><div class="grid"></div>
</div></body></html>''';

      case 'stinger':
        final skew = v == 0 ? '-18deg' : '0deg';
        return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/><style>
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:${width}px;height:${height}px;overflow:hidden;background:$bgCss;font-family:"Segoe UI","Tahoma",Arial,sans-serif}
.stage{position:relative;width:${width}px;height:${height}px;overflow:hidden}
.s1,.s2{position:absolute;inset:-20%;transform:skewX($skew) translateX(-130%)}
.s1{background:$ac;animation:wipe ${durStr}s cubic-bezier(.77,0,.18,1) both}
.s2{background:$sc;animation:wipe ${durStr}s cubic-bezier(.77,0,.18,1) 0.08s both}
.lbl{position:absolute;inset:0;display:flex;align-items:center;justify-content:center;font-size:${(96 * sf).round()}px;font-weight:900;color:#090D16;animation:flash ${durStr}s ease-in-out both}
@keyframes wipe{0%{transform:skewX($skew) translateX(-130%)}45%,55%{transform:skewX($skew) translateX(0%)}100%{transform:skewX($skew) translateX(130%)}}
@keyframes flash{0%,28%{opacity:0;transform:scale(0.8)}48%,56%{opacity:1;transform:scale(1)}78%,100%{opacity:0;transform:scale(1.12)}}

$greenSafeCss</style></head><body>
<div id="root" class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
  <div class="s1"></div><div class="s2"></div><div class="lbl">$safeTitle</div>
</div></body></html>''';

      case 'promo':
      case 'intro':
      default:
        final isPromo = template.layoutEngine == 'promo';
        final heroBorderW = v == 2 ? '3px' : '2px';
        final heroRadius = ((v == 1 ? 10 : 28) * sf).round();
        final heroBg = greenScreenBg ? 'rgba(11,17,32,0.96)' : 'rgba(12,18,34,0.65)';
        final orbDisp = greenScreenBg ? 'display:none;' : '';
        final kickerLabel = _escHtml(
          isPromo
              ? 'PROMO SHOWCASE • ${template.themeName.toUpperCase()}'
              : template.themeName.toUpperCase(),
        );
        return '''<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"/><style>
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:${width}px;height:${height}px;overflow:hidden;background:$bgCss;font-family:"Segoe UI","Tahoma",Arial,sans-serif}
.stage{position:relative;width:${width}px;height:${height}px;display:flex;align-items:center;justify-content:center}
.orb{position:absolute;width:${(700 * sf).round()}px;height:${(700 * sf).round()}px;border-radius:50%;
  background:radial-gradient(circle,${ac}44 0%,${sc}22 45%,transparent 72%);animation:orbP ${durStr}s ease-in-out infinite;$orbDisp}
.hero{position:relative;z-index:2;text-align:center;direction:$dirAttr;
  padding:${(54 * sf).round()}px ${(76 * sf).round()}px;
  background:$heroBg;border:$heroBorderW solid ${ac}88;border-radius:${heroRadius}px;
  box-shadow:0 32px 84px rgba(0,0,0,0.58);
  animation:hIn 0.85s $ease 0.08s both, hFloat ${durStr}s ease-in-out 0.9s infinite}
.kick{display:inline-block;padding:${(8 * sf).round()}px ${(24 * sf).round()}px;border-radius:999px;
  background:${ac}28;border:1.5px solid $ac;color:$ac;font-size:${(22 * sf).round()}px;font-weight:900;letter-spacing:3px;margin-bottom:${(22 * sf).round()}px}
.t{font-size:${(92 * sf).round()}px;font-weight:900;color:#FFF;line-height:1.1;text-shadow:0 10px 30px rgba(0,0,0,0.55)}
.line{width:${(240 * sf).round()}px;height:${(6 * sf).round()}px;margin:${(24 * sf).round()}px auto;border-radius:6px;background:linear-gradient(90deg,$ac,$sc);animation:lExp 0.7s $ease 0.4s both}
.s{font-size:${(36 * sf).round()}px;font-weight:700;color:#CBD5E1;animation:fUp 0.65s ease-out 0.5s both}
@keyframes hIn{from{opacity:0;transform:scale(0.82) translateY(48px)}to{opacity:1;transform:scale(1) translateY(0)}}
@keyframes hFloat{0%,100%{transform:translateY(0)}50%{transform:translateY(-10px)}}
@keyframes lExp{from{transform:scaleX(0);opacity:0}to{transform:scaleX(1);opacity:1}}
@keyframes fUp{from{opacity:0;transform:translateY(22px)}to{opacity:1;transform:translateY(0)}}
@keyframes orbP{0%,100%{transform:scale(1);opacity:0.75}50%{transform:scale(1.18);opacity:1}}

$greenSafeCss</style></head><body>
<div id="root" class="stage" data-composition-id="main" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
  <div class="orb"></div>
  <div class="hero">
    <div class="kick">$kickerLabel</div>
    <div class="t">$safeTitle</div>
    <div class="line"></div>
    <div class="s">$safeSub</div>
  </div>
</div></body></html>''';
    }
  }


  // ============================================================================
  // AUTO B-ROLL DIRECTOR (Transcript -> English Flat Motion Overlays on V2!)
  // ============================================================================

  static const Map<String, ({String label, String hint, double gapSec, int maxCues})>
      brollDensityOptions = {
    'low': (
      label: 'Low',
      hint: 'Minimal • ~1 B-Roll every 20s',
      gapSec: 20.0,
      maxCues: 10,
    ),
    'balanced': (
      label: 'Balanced',
      hint: 'Explainer Style • ~1 every 11s',
      gapSec: 11.0,
      maxCues: 16,
    ),
    'high': (
      label: 'High',
      hint: 'Fast / Reels • ~1 every 6s',
      gapSec: 6.0,
      maxCues: 24,
    ),
  };

  static const Map<String, String> brollTypeLabels = {
    'counter': 'Animated Counter (Flat)',
    'bars': 'Comparison Bars (Flat)',
    'checklist': 'Bullet Checklist (Flat)',
    'callout': 'Side Callout (Template)',
    'takeaway': 'Bottom Takeaway (Flat)',
    'lower_third': 'Lower Third (Template)',
    'subscribe': 'Subscribe CTA (Template)',
    'alert': 'Alert / Ticker (Template)',
    'chart': 'Bar / KPI Chart (Template)',
    'quote': 'Quote / Review (Template)',
    'promo': 'Promo Badge (Template)',
    'chapter': 'Chapter Title (Template)',
    'timer': 'Countdown / Timer (Template)',
    'kinetic': 'Kinetic Text (Template)',
  };

  /// Finds the best matching template from our 492+ Built-in Templates (or CLI templates)
  /// so Auto B-Roll can REUSE existing templates instantly instead of coding from scratch!
  static HyperFramesTemplateItem? findBestMatchingTemplateForCue(
    BRollCueSpec cue, {
    List<HyperFramesTemplateItem> extraTemplates = const [],
  }) {
    final all = [...extraTemplates, ...builtInTemplates];
    if (cue.templateId != null && cue.templateId!.isNotEmpty) {
      for (final t in all) {
        if (t.id == cue.templateId) return t;
      }
    }

    // Map B-Roll cue types directly to our 492+ built-in template engines
    // Note: `counter`, `checklist`, and `takeaway` keep our dedicated Face-Safe Flat B-Roll engine
    // unless the user explicitly assigns a templateId in the Edit dialog!
    final String? targetEngine = switch (cue.brollType) {
      'lower_third' => 'lower_third',
      'subscribe' => 'subscribe',
      'alert' => 'alert',
      'callout' => 'callout',
      'chart' => 'chart',
      'quote' => 'quote',
      'promo' => 'promo',
      'chapter' => 'chapter',
      'timer' => 'timer',
      'kinetic' => 'kinetic',
      _ => null,
    };
    if (targetEngine == null) return null;

    final matches = all.where((t) => t.layoutEngine == targetEngine).toList();
    if (matches.isEmpty) return null;

    // Prefer a template whose accent color matches the cue's accentHex
    final wantHex = cue.accentHex.toUpperCase();
    final colorMatches =
        matches.where((t) => t.accentHex.toUpperCase() == wantHex).toList();
    if (colorMatches.isNotEmpty) {
      return colorMatches[(cue.index - 1) % colorMatches.length];
    }
    return matches[(cue.index - 1) % matches.length];
  }

  /// Formats a BRollCueSpec into the exact `Title | Subtitle` or `Title | A: 80, B: 95` prompt
  /// expected by `buildCatalogTemplateHtml(...)`!
  static String _formatCuePromptForTemplate(
    BRollCueSpec cue,
    HyperFramesTemplateItem tpl,
  ) {
    if (tpl.layoutEngine == 'chart' && cue.items.isNotEmpty) {
      return '${cue.title} | ${cue.items.join(', ')}';
    }
    if (cue.metricValue.isNotEmpty && cue.subtitle.isNotEmpty) {
      return '${cue.metricValue} — ${cue.title} | ${cue.subtitle}';
    }
    if (cue.subtitle.isNotEmpty) {
      return '${cue.title} | ${cue.subtitle}';
    }
    if (cue.items.isNotEmpty) {
      return '${cue.title} | ${cue.items.take(3).join(' • ')}';
    }
    return cue.title;
  }

  static const Map<String, String> brollPlacementLabels = {
    'top_right': 'Top Right',
    'top_left': 'Top Left',
    'right': 'Right Side',
    'left': 'Left Side',
    'bottom': 'Bottom Safe',
  };

  /// Step 1 of Auto B-Roll Pipeline:
  /// Reads the timestamped transcript (any spoken language — Urdu, Punjabi, Hindi, English, etc.)
  /// and produces a topic-adaptive, face-safe, ALWAYS-ENGLISH flat B-Roll plan!
  static Future<BRollDirectorPlan> planAutoBRollsFromTranscript({
    required List<CaptionItem> transcript,
    required double totalVideoDurationSec,
    String density = 'balanced',
    bool preferGemini = true,
    bool preferTemplates = true,
    List<HyperFramesTemplateItem> availableCliTemplates = const [],
    void Function(String msg)? onStatus,
  }) async {
    _cancelRequested = false;
    loadProSettings();
    lastGeminiError = '';

    final sorted = List<CaptionItem>.from(transcript)
      ..sort((a, b) => a.startSec.compareTo(b.startSec));
    if (sorted.isEmpty) {
      throw Exception('Transcript is empty — please transcribe the video first.');
    }

    final cfg = brollDensityOptions[density] ?? brollDensityOptions['balanced']!;
    final effectiveDur = math.max(
      totalVideoDurationSec,
      sorted.last.endSec,
    ).clamp(4.0, 7200.0).toDouble();

    final targetCount = (effectiveDur / cfg.gapSec)
        .round()
        .clamp(
          density == 'low' ? 1 : (density == 'high' ? 3 : 2),
          cfg.maxCues,
        );

    // Smartly condense long transcripts (>70 lines) into ~12s topic windows so 7-30 min videos
    // stay compact for Gemini AI and NEVER time out or truncate JSON!
    final transcriptBuf = StringBuffer();
    if (sorted.length > 70) {
      double winStart = sorted.first.startSec;
      double winEnd = sorted.first.endSec;
      final winText = StringBuffer();
      for (final cap in sorted) {
        final txt = cap.text.replaceAll('\n', ' ').trim();
        if (txt.isEmpty) continue;
        if (winText.isNotEmpty && (cap.startSec - winStart) >= 12.0) {
          transcriptBuf.writeln(
            '[${winStart.toStringAsFixed(1)}s - ${winEnd.toStringAsFixed(1)}s] ${winText.toString().trim()}',
          );
          winStart = cap.startSec;
          winEnd = cap.endSec;
          winText.clear();
        }
        winEnd = cap.endSec;
        if (winText.isNotEmpty) winText.write(' ');
        winText.write(txt);
      }
      if (winText.isNotEmpty) {
        transcriptBuf.writeln(
          '[${winStart.toStringAsFixed(1)}s - ${winEnd.toStringAsFixed(1)}s] ${winText.toString().trim()}',
        );
      }
    } else {
      for (final cap in sorted) {
        final txt = cap.text.replaceAll('\n', ' ').trim();
        if (txt.isEmpty) continue;
        transcriptBuf.writeln(
          '[${cap.startSec.toStringAsFixed(1)}s - ${cap.endSec.toStringAsFixed(1)}s] $txt',
        );
      }
    }
    final transcriptStr = transcriptBuf.toString();
    final apiKey = AiToolsService.geminiApiKey.trim();

    if (preferGemini && isAiConfigured) {
      onStatus?.call(
        'AI Director ($activeAiModelShortLabel) is analyzing transcript for $targetCount English B-Rolls...',
      );

      final plannerPrompt = '''
You are a Lead Motion Graphics Director for top YouTube tech/explainer/documentary/business channels (flat clean modern broadcast B-Roll overlays).
Read the timestamped video transcript below and plan EXACTLY $targetCount flat B-Roll overlay graphics timed to the exact moments each concept is discussed.

CRITICAL RULES (MUST FOLLOW 100%):
1. STRICT ENGLISH-ONLY ON-SCREEN TEXT (NO ROMAN URDU!): Even if the transcript is in Roman Urdu (e.g. "color ko launch kiya", "jo ke basically"), Urdu, Hindi, or Punjabi, you MUST translate the idea into crisp, natural, broadcast-grade ENGLISH (e.g. "NEW COLOR LAUNCH", "KEY FEATURE"). NEVER copy Roman Urdu words like "ko", "kiya", "hai", "wala", "aur", "mein" into ANY B-Roll field!
1b. ZERO REPETITION: Every single cue MUST have a completely UNIQUE `title`, `subtitle`, and visual concept matching that exact timestamp. NEVER repeat the same title, word, or graphic twice!
2. 100% TOPIC-AGNOSTIC: Detect whatever topic the video is actually about (tech, finance, history, fitness, business, storytelling, cooking, psychology, coding, news, gaming, etc.) and craft visuals specifically matching that exact moment in the transcript!
3. EXACT TIMESTAMP SYNC: Every cue's `startSec` must align with the exact timestamp where that point is spoken, and `endSec` must be `startSec + 3.5` to `startSec + 5.5` (within [0, ${effectiveDur.toStringAsFixed(1)}]). NEVER overlap two cues (`cue[i].startSec >= cue[i-1].endSec + 0.5`).
4. FACE-SAFE & CAPTION-SAFE PLACEMENT VARIETY: STRICTLY alternate placements across `top_right`, `top_left`, `right`, and `left` so the talking-head speaker in the center of the frame AND bottom subtitles are NEVER blocked!
5. VARIED FLAT B-ROLL & READY-TEMPLATE TYPES (choose the best match for each moment; ${preferTemplates ? 'PREFER reusing our ready templates like lower_third, callout, alert, subscribe, quote, chart, promo, chapter whenever they naturally fit so rendering is ultra-fast!' : 'use clean face-safe flat cards'}):
   - `"counter"`: When a number, price, stat, percentage, year, speed, or count is mentioned (set `metricValue` like `"5,000"`, `"98%"`, `"\$499"`, `"10x"`, `"2026"`).
   - `"bars"` or `"chart"`: When comparing 2–3 attributes, performance, or metrics (set `items` like `["Speed: 92", "Efficiency: 85", "Value: 96"]` with 0-100 numbers).
   - `"checklist"`: When listing 2–3 points, steps, tips, or features (set `items` to 2–3 crisp 2–5 word English bullets).
   - `"callout"`: Ready Template — highlighting a key term, brand, feature, or concept.
   - `"lower_third"`: Ready Template — introducing a person, topic, channel, or location cleanly near bottom.
   - `"alert"`: Ready Template — breaking fact, warning, tip, or urgent update banner.
   - `"subscribe"`: Ready Template — ONLY when the speaker mentions subscribe, like, follow, or bell.
   - `"quote"`: Ready Template — memorable quote, review, or strong opinion.
   - `"promo"`: Ready Template — product showcase, price deal, or launch highlight.
   - `"chapter"`: Ready Template — major topic transition / new section.
   - `"takeaway"`: Clean face-safe bottom/corner key summary card.
6. KEEP TEXT ULTRA-CONCISE: `title` max 2–5 words, `subtitle` max 3–7 words, so every flat graphic looks clean and readable in 1 second!

Return ONLY valid JSON matching this schema (no markdown fences):
{
  "videoTopic": "Short 2-5 word English topic summary",
  "cues": [
    {
      "startSec": 4.2,
      "endSec": 8.2,
      "brollType": "counter",
      "placement": "top_right",
      "title": "MASSIVE GROWTH",
      "subtitle": "Active Monthly Users",
      "metricValue": "2.5M+",
      "items": [],
      "accentHex": "#22D3EE",
      "transcriptSnippet": "short excerpt from transcript"
    }
  ]
}

VIDEO DURATION: ${effectiveDur.toStringAsFixed(1)} seconds
DENSITY: $density ($targetCount cues)
TIMESTAMPED TRANSCRIPT:
$transcriptStr
''';

      try {
        final rawJson = await _callGeminiText(
          apiKey: apiKey,
          promptText: plannerPrompt,
          temperature: 0.45,
          maxOutputTokens: 8192,
          jsonMode: true,
        );
        if (rawJson != null && rawJson.isNotEmpty) {
          var cleaned = rawJson
              .replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '')
              .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
              .trim();
          final sIdx = cleaned.indexOf('{');
          final eIdx = cleaned.lastIndexOf('}');
          if (sIdx >= 0 && eIdx > sIdx) {
            cleaned = cleaned.substring(sIdx, eIdx + 1);
          }
          final decoded = jsonDecode(cleaned);
          if (decoded is Map && decoded['cues'] is List) {
            final rawCues = decoded['cues'] as List;
            const validTypes = {
              'counter',
              'bars',
              'checklist',
              'callout',
              'takeaway',
              'lower_third',
              'subscribe',
              'alert',
              'chart',
              'quote',
              'promo',
              'chapter',
              'timer',
              'kinetic',
            };
            const validPlaces = [
              'top_right',
              'left',
              'right',
              'top_left',
              'bottom',
            ];
            const palette = [
              '#22D3EE',
              '#FACC15',
              '#10B981',
              '#A855F7',
              '#F97316',
              '#38BDF8',
            ];

            final parsed = <BRollCueSpec>[];
            for (int i = 0; i < rawCues.length && i < cfg.maxCues; i++) {
              final m = rawCues[i];
              if (m is! Map) continue;
              final st = ((m['startSec'] is num)
                      ? (m['startSec'] as num).toDouble()
                      : (i * cfg.gapSec + 1.0))
                  .clamp(0.0, math.max(0.0, effectiveDur - 2.0))
                  .toDouble();
              final rawEn = (m['endSec'] is num)
                  ? (m['endSec'] as num).toDouble()
                  : (st + 4.0);
              final en = rawEn
                  .clamp(st + 2.5, math.min(effectiveDur, st + 6.5))
                  .toDouble();

              final rawType = (m['brollType'] ?? 'callout').toString().trim().toLowerCase();
              final bType = validTypes.contains(rawType) ? rawType : 'callout';
              final rawPlace = (m['placement'] ?? '').toString().trim().toLowerCase();
              final place = validPlaces.contains(rawPlace)
                  ? rawPlace
                  : validPlaces[i % validPlaces.length];

              final title = (m['title'] ?? 'KEY POINT ${i + 1}').toString().trim();
              final sub = (m['subtitle'] ?? '').toString().trim();
              final metric = (m['metricValue'] ?? '').toString().trim();
              final rawItems = m['items'] is List
                  ? (m['items'] as List)
                      .map((e) => e.toString().trim())
                      .where((e) => e.isNotEmpty)
                      .take(4)
                      .toList()
                  : <String>[];
              final rawHex = (m['accentHex'] ?? '').toString().trim();
              final hex = RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(rawHex)
                  ? rawHex
                  : palette[i % palette.length];

              parsed.add(BRollCueSpec(
                index: parsed.length + 1,
                startSec: st,
                endSec: en,
                brollType: bType,
                placement: place,
                title: title.isEmpty ? 'KEY INSIGHT' : title,
                subtitle: sub,
                metricValue: metric,
                items: rawItems,
                accentHex: hex,
                transcriptSnippet:
                    (m['transcriptSnippet'] ?? '').toString().trim(),
              ));
            }

            if (parsed.isNotEmpty) {
              // Sort chronologically and guarantee zero overlaps on V2!
              parsed.sort((a, b) => a.startSec.compareTo(b.startSec));
              for (int i = 1; i < parsed.length; i++) {
                if (parsed[i].startSec < parsed[i - 1].endSec + 0.35) {
                  parsed[i - 1].endSec = math.max(
                    parsed[i - 1].startSec + 2.0,
                    parsed[i].startSec - 0.35,
                  );
                }
              }
              final reindexed = <BRollCueSpec>[];
              for (int i = 0; i < parsed.length; i++) {
                final cueObj = BRollCueSpec(
                  index: i + 1,
                  startSec: parsed[i].startSec,
                  endSec: parsed[i].endSec,
                  brollType: parsed[i].brollType,
                  placement: parsed[i].placement,
                  title: parsed[i].title,
                  subtitle: parsed[i].subtitle,
                  metricValue: parsed[i].metricValue,
                  items: parsed[i].items,
                  accentHex: parsed[i].accentHex,
                  transcriptSnippet: parsed[i].transcriptSnippet,
                );
                if (preferTemplates) {
                  final matchedTpl = findBestMatchingTemplateForCue(
                    cueObj,
                    extraTemplates: availableCliTemplates,
                  );
                  if (matchedTpl != null) {
                    cueObj.templateId = matchedTpl.id;
                    cueObj.templateName = matchedTpl.name;
                  }
                }
                reindexed.add(cueObj);
              }
              final usedLbl = lastUsedModelName.isNotEmpty
                  ? lastUsedModelName
                  : activeAiModelShortLabel;
              return BRollDirectorPlan(
                videoTopic:
                    (decoded['videoTopic'] ?? 'Video B-Roll Plan').toString().trim(),
                density: density,
                cues: reindexed,
                usedGemini: true,
                note: 'Directed by $usedLbl (English Flat B-Rolls)',
              );
            }
          }
        }
      } catch (e) {
        if (_cancelRequested) rethrow;
        lastGeminiError = 'B-Roll Director JSON error: $e';
      }
      onStatus?.call(
        'AI fallback (${lastGeminiError.isNotEmpty ? lastGeminiError : "unavailable"}) — building offline B-Roll plan...',
      );
    }

    // Smart Offline Fallback Planner: distributes cues evenly across transcript timestamps
    const places = ['top_right', 'top_left', 'right', 'left'];
    const palette = [
      '#22D3EE',
      '#FACC15',
      '#10B981',
      '#A855F7',
      '#F97316',
      '#38BDF8',
    ];
    final offlineCues = <BRollCueSpec>[];
    final step = effectiveDur / math.max(1, targetCount);

    for (int i = 0; i < targetCount; i++) {
      final anchorSec = (i * step + 1.0).clamp(0.0, math.max(0.0, effectiveDur - 3.0)).toDouble();
      // Find nearest caption block at anchorSec
      CaptionItem nearest = sorted.first;
      double bestD = double.infinity;
      for (final cap in sorted) {
        final d = (cap.startSec - anchorSec).abs();
        if (d < bestD) {
          bestD = d;
          nearest = cap;
        }
      }
      // Gather a 10-second context window around anchorSec so we find genuine English keywords
      final winSnippets = sorted
          .where((c) => (c.startSec - anchorSec).abs() <= 5.5)
          .map((c) => c.text.replaceAll('\n', ' ').trim())
          .where((t) => t.isNotEmpty)
          .join(' ');
      final rawSnippet = winSnippets.isNotEmpty
          ? winSnippets
          : nearest.text.replaceAll('\n', ' ').trim();
      final numMatch = RegExp(r'[\$£€]?\d[\d,\.]*[%kKmMbBxX+]?').firstMatch(rawSnippet);

      // Filter out Roman Urdu / Hindi / filler stopwords so offline B-Rolls NEVER show Roman Urdu!
      const stopWords = <String>{
        'ko', 'ki', 'ka', 'ke', 'kiya', 'kiye', 'hai', 'hain', 'tha', 'thi', 'the',
        'jo', 'ye', 'yeh', 'woh', 'wo', 'aur', 'mein', 'main', 'par', 'pe', 'se',
        'ne', 'nahi', 'na', 'bhi', 'toh', 'to', 'ab', 'abhi', 'jab', 'phir', 'ya',
        'kya', 'kyun', 'kaise', 'kab', 'kahan', 'koi', 'kuch', 'sab', 'har', 'sirf',
        'bas', 'lekin', 'magar', 'agar', 'kyunke', 'bohat', 'bohot', 'bahut', 'zyada',
        'thora', 'acha', 'achha', 'theek', 'sahi', 'ghalat', 'bhai', 'dosto', 'yaar',
        'baat', 'kaam', 'wala', 'wali', 'wale', 'raha', 'rahi', 'rahe', 'gaya', 'gayi',
        'gaye', 'hota', 'hoti', 'hote', 'karna', 'karta', 'karti', 'karte', 'karo',
        'dekho', 'suno', 'batao', 'apna', 'apni', 'apne', 'hum', 'aap', 'tum', 'mera',
        'meri', 'mere', 'is', 'us', 'un', 'in', 'pehle', 'baad', 'saath', 'liye',
        'tarah', 'matlab', 'basically', 'actually', 'literally', 'this', 'that',
        'with', 'from', 'have', 'been', 'will', 'your', 'they', 'them', 'then',
        'than', 'into', 'just', 'like', 'very', 'more', 'some', 'here', 'there',
        'what', 'when', 'where', 'which', 'about', 'would', 'could', 'should',
        'hoga', 'hogi', 'honge', 'milega', 'chahiye', 'sakta', 'sakte', 'lagta',
        'diya', 'liya', 'kaha', 'bola', 'aata', 'jata', 'rehta', 'ek', 'aik', 'do',
      };
      final usedTitles = offlineCues.map((c) => c.title.toUpperCase()).toSet();
      final englishKeywords = RegExp(r'[A-Za-z]{3,}')
          .allMatches(rawSnippet)
          .map((m) => m.group(0)!)
          .where((w) => !stopWords.contains(w.toLowerCase()))
          .toList();
      final uniqueKw = <String>[];
      for (final w in englishKeywords) {
        final up = w.toUpperCase();
        if (!uniqueKw.contains(up)) uniqueKw.add(up);
      }

      String pickUniqueTitle(String fallbackBase) {
        if (uniqueKw.isNotEmpty) {
          final cand = uniqueKw.take(2).join(' ');
          if (!usedTitles.contains(cand)) return cand;
          if (uniqueKw.length >= 2) {
            final cand2 = uniqueKw.skip(1).take(2).join(' ');
            if (!usedTitles.contains(cand2)) return cand2;
          }
        }
        return '$fallbackBase #${i + 1}';
      }

      String bType;
      String title;
      String subtitle;
      String metricVal = '';
      List<String> items = [];

      if (numMatch != null && i % 3 == 0) {
        bType = 'counter';
        metricVal = numMatch.group(0)!;
        title = pickUniqueTitle('KEY STAT');
        subtitle = 'Verified Number Highlight';
      } else if (i % 5 == 1) {
        bType = 'bars';
        title = pickUniqueTitle('FEATURE BREAKDOWN');
        subtitle = 'Performance Metrics';
        items = const ['Speed: 94', 'Quality: 90', 'Value: 96'];
      } else if (i % 5 == 2) {
        bType = 'checklist';
        title = pickUniqueTitle('KEY POINTS');
        subtitle = 'Quick Summary';
        items = const ['Core Feature', 'Real-World Benefit', 'Pro Tip'];
      } else if (i % 5 == 3) {
        bType = 'takeaway';
        title = pickUniqueTitle('PRO INSIGHT');
        subtitle = 'Important Detail';
      } else if (i % 5 == 4) {
        bType = 'lower_third';
        title = pickUniqueTitle('TOPIC FOCUS');
        subtitle = 'Featured Highlight';
      } else {
        bType = 'callout';
        title = pickUniqueTitle('SPOTLIGHT');
        subtitle = 'Key Concept';
      }

      double st = nearest.startSec.clamp(0.0, math.max(0.0, effectiveDur - 2.5)).toDouble();
      if (offlineCues.isNotEmpty && st < offlineCues.last.endSec + 0.5) {
        st = offlineCues.last.endSec + 0.5;
      }
      if (st >= effectiveDur - 1.5) break;
      final en = math.min(effectiveDur, st + 4.0);

      final offCue = BRollCueSpec(
        index: offlineCues.length + 1,
        startSec: st,
        endSec: en,
        brollType: bType,
        placement: places[i % places.length],
        title: title,
        subtitle: subtitle,
        metricValue: metricVal,
        items: items,
        accentHex: palette[i % palette.length],
        transcriptSnippet: rawSnippet,
      );
      if (preferTemplates) {
        final matchedTpl = findBestMatchingTemplateForCue(
          offCue,
          extraTemplates: availableCliTemplates,
        );
        if (matchedTpl != null) {
          offCue.templateId = matchedTpl.id;
          offCue.templateName = matchedTpl.name;
        }
      }
      offlineCues.add(offCue);
    }

    return BRollDirectorPlan(
      videoTopic: 'Auto-Detected Topic',
      density: density,
      cues: offlineCues,
      usedGemini: false,
      note: isAiConfigured
          ? 'Offline Fallback (${lastGeminiError.isNotEmpty ? lastGeminiError : "AI busy"})'
          : 'Offline Mode (Add Gemini/Custom AI Key for smart topic-aware English B-Rolls)',
    );
  }

  /// Step 2 of Auto B-Roll Pipeline:
  /// Generates crisp flat VideoWaliSarkar-style HTML5 + GSAP 3 B-Roll positioned ONLY in the
  /// face-safe zone over PURE CHROMA GREEN (#00FF00) for clean transparent RGBA `.mov` overlay!
  static Future<({String html, bool usedGemini})> generateBRollOverlayHtml({
    required BRollDirectorPlan plan,
    required BRollCueSpec cue,
    required int width,
    required int height,
    required int fps,
    bool preferTemplates = true,
    List<HyperFramesTemplateItem> extraTemplates = const [],
    bool useAiCustomHtml = false,
    void Function(String msg)? onStatus,
  }) async {
    loadProSettings();

    // SMART TEMPLATE REUSE: If an existing 492+ Built-in or CLI template matches this cue,
    // reuse it directly with greenScreenBg=true for INSTANT 0-second HTML generation!
    if (preferTemplates) {
      final tpl = findBestMatchingTemplateForCue(
        cue,
        extraTemplates: extraTemplates,
      );
      if (tpl != null) {
        cue.templateId = tpl.id;
        cue.templateName = tpl.name;
        onStatus?.call(
          'B-Roll #${cue.index}/${plan.cues.length}: Reusing Template "${tpl.name}" (Instant)...',
        );
        if (tpl.isCliLocal && File(tpl.localHtmlFilePath!).existsSync()) {
          final rawCliHtml =
              await File(tpl.localHtmlFilePath!).readAsString(encoding: utf8);
          final preparedCliHtml = _prepareCliTemplateHtml(
            rawHtml: rawCliHtml,
            templateName: tpl.name,
            sourceFilePath: tpl.localHtmlFilePath!,
            prompt: _formatCuePromptForTemplate(cue, tpl),
            durationSec: cue.durationSec,
            width: width,
            height: height,
            fps: fps,
            greenScreenBg: true,
          );
          return (html: preparedCliHtml, usedGemini: false);
        }
        final tplPrompt = _formatCuePromptForTemplate(cue, tpl);
        final tplHtml = buildCatalogTemplateHtml(
          template: tpl,
          prompt: tplPrompt,
          durationSec: cue.durationSec,
          width: width,
          height: height,
          fps: fps,
          greenScreenBg: true,
          faceSafeZone: cue.placement,
        );
        return (html: tplHtml, usedGemini: false);
      }
    }

    final apiKey = AiToolsService.geminiApiKey.trim();

    if (useAiCustomHtml && isAiConfigured) {
      onStatus?.call(
        'B-Roll #${cue.index}/${plan.cues.length}: Coding Flat Graphic ($activeAiModelShortLabel)...',
      );
      final zoneDesc = switch (cue.placement) {
        'top_left' => 'TOP-LEFT corner (left: 5%, top: 7%, max-width: 36% of frame)',
        'top_right' => 'TOP-RIGHT corner (right: 5%, top: 7%, max-width: 36% of frame)',
        'left' => 'LEFT side middle (left: 4%, top: 30%, max-width: 34% of frame)',
        'right' => 'RIGHT side middle (right: 4%, top: 30%, max-width: 34% of frame)',
        'bottom' => 'BOTTOM center safe zone (bottom: 7%, centered, max-width: 66% of frame)',
        _ => 'TOP-RIGHT corner (right: 5%, top: 7%, max-width: 36% of frame)',
      };

      final prompt = '''
You are a Flat Motion Graphics Designer creating ONE crisp, clean broadcast B-Roll overlay (like modern YouTube tech/explainer flat vector B-Rolls) for HyperFrames (Headless Chrome).

STRICT RULES:
1. Return ONLY complete valid HTML (`<!DOCTYPE html>...</html>`), NO markdown fences.
2. Viewport: width=${width}px, height=${height}px, overflow:hidden, margin:0, padding:0.
3. Root element: `<div id="root" data-composition-id="broll_${cue.index}" data-start="0" data-duration="${cue.durationSec.toStringAsFixed(2)}" data-width="$width" data-height="$height" data-fps="$fps" style="position:relative;width:${width}px;height:${height}px;overflow:hidden;">`
4. TRANSPARENT GREEN-SCREEN BACKGROUND (CRITICAL):
   - Set `html, body, #root` background to SOLID PURE CHROMA GREEN `#00FF00`!
   - NEVER use box-shadow, drop-shadow, blur glow, or semi-transparent shadows bleeding onto `#00FF00`! Use crisp solid dark slate card fills (`#0F172A` / `#111827`) with sharp solid borders (`2.5px solid ${cue.accentHex}`).
   - NEVER use pure green `#00FF00` inside the card artwork.
5. FACE-SAFE POSITIONING: Place the graphic strictly inside: $zoneDesc. Leave the center of the frame 100% empty `#00FF00` so the speaker's face stays unobstructed!
6. ENGLISH FLAT DESIGN + DETERMINISTIC ANIMATION:
   - ${useGsapPhysics ? 'Include `<script src="./gsap.min.js"></script>` in `<head>` and call `gsap.ticker.lagSmoothing(0);`. Use `gsap.timeline()` with `back.out(1.6)` entrance in first 0.55s, lively animated counter/bar growth/checkmarks during mid section, and clean slide/scale exit in final 0.45s.' : 'Use pure deterministic CSS `@keyframes` for smooth pop/slide entrance, bar growth, and clean exit in final 0.45s.'}
   - Include a crisp flat inline SVG icon matching the topic ("${plan.videoTopic}").
   - NEVER use external images, external fonts, Math.random(), or setInterval.

B-ROLL SPEC:
- Video Topic: ${plan.videoTopic}
- Graphic Type: ${cue.brollType}
- Title (English): ${cue.title}
- Subtitle (English): ${cue.subtitle}
- Metric Value: ${cue.metricValue}
- Items: ${cue.items.join(' | ')}
- Accent Color: ${cue.accentHex}
- Duration: ${cue.durationSec.toStringAsFixed(1)}s
''';

      try {
        final raw = await _callGeminiText(
          apiKey: apiKey,
          promptText: prompt,
          temperature: 0.45,
          maxOutputTokens: 8192,
          jsonMode: false,
        );
        if (raw != null && raw.isNotEmpty) {
          var cleaned = raw
              .replaceAll(RegExp(r'^```(?:html)?\s*', multiLine: true), '')
              .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
              .trim();
          final dIdx = cleaned.toLowerCase().indexOf('<!doctype html');
          final hIdx = cleaned.toLowerCase().indexOf('<html');
          final stIdx = dIdx >= 0 ? dIdx : hIdx;
          if (stIdx >= 0) cleaned = cleaned.substring(stIdx);
          if (cleaned.contains('<body') && cleaned.contains('</html>')) {
            return (html: cleaned, usedGemini: true);
          }
        }
      } catch (e) {
        if (_cancelRequested) rethrow;
        lastGeminiError = 'AI B-Roll HTML error: $e';
      }
    }

    return (
      html: buildOfflineBRollHtml(
        cue: cue,
        videoTopic: plan.videoTopic,
        width: width,
        height: height,
        fps: fps,
      ),
      usedGemini: false,
    );
  }

  /// Ultra-Clean Built-In Flat Broadcast B-Roll Engine (VideoWaliSarkar / Modern Explainer Style):
  /// Supports ALL 5 Flat Graphic Types (`counter` with live JS/GSAP count-up, `bars`, `checklist`,
  /// `callout`, `takeaway`) in ALL 5 Face-Safe Zones (`top_left`, `top_right`, `left`, `right`,
  /// `bottom`) over razor-sharp `#00FF00` with ZERO halo!
  static String buildOfflineBRollHtml({
    required BRollCueSpec cue,
    required String videoTopic,
    required int width,
    required int height,
    required int fps,
  }) {
    final dur = cue.durationSec;
    final durStr = dur.toStringAsFixed(2);
    final exitAt = math.max(0.8, dur - 0.48).toStringAsFixed(2);
    final sf = math.min(width / 1920.0, height / 1080.0).clamp(0.48, 2.0).toDouble();
    final ac = cue.accentHex;
    final safeTitle = _escHtml(cue.title.toUpperCase());
    final safeSub = _escHtml(cue.subtitle);
    final safeTopic = _escHtml(videoTopic.toUpperCase());

    final isVertical = height > width;
    final cardMaxW = isVertical
        ? (width * (cue.placement == 'bottom' ? 0.86 : 0.72)).round()
        : (width * (cue.placement == 'bottom' ? 0.56 : 0.34)).round();

    late String posCss;
    late String enterTransform;
    late String exitTransform;
    switch (cue.placement) {
      case 'top_left':
        posCss = 'left:${(64 * sf).round()}px; top:${(68 * sf).round()}px;';
        enterTransform = 'translateX(-110px) scale(0.92)';
        exitTransform = 'translateX(-90px) scale(0.94)';
        break;
      case 'left':
        posCss = 'left:${(56 * sf).round()}px; top:${(height * 0.30).round()}px;';
        enterTransform = 'translateX(-120px) scale(0.92)';
        exitTransform = 'translateX(-95px) scale(0.94)';
        break;
      case 'right':
        posCss = 'right:${(56 * sf).round()}px; top:${(height * 0.30).round()}px;';
        enterTransform = 'translateX(120px) scale(0.92)';
        exitTransform = 'translateX(95px) scale(0.94)';
        break;
      case 'bottom':
        posCss = 'left:${(56 * sf).round()}px; bottom:${(190 * sf).round()}px;';
        enterTransform = 'translateX(-110px) scale(0.92)';
        exitTransform = 'translateX(-90px) scale(0.94)';
        break;
      case 'top_right':
      default:
        posCss = 'right:${(64 * sf).round()}px; top:${(68 * sf).round()}px;';
        enterTransform = 'translateX(110px) scale(0.92)';
        exitTransform = 'translateX(90px) scale(0.94)';
        break;
    }

    String innerBodyHtml = '';
    String extraScript = '';

    if (cue.brollType == 'counter') {
      final rawMetric = cue.metricValue.trim().isNotEmpty
          ? cue.metricValue.trim()
          : '100%';
      final m = RegExp(r'^([^\d\-]*)([\d,\.]+)(.*)$').firstMatch(rawMetric);
      final prefix = m != null ? _escHtml(m.group(1)!) : '';
      final numStr = m != null ? m.group(2)!.replaceAll(',', '') : '100';
      final suffix = m != null ? _escHtml(m.group(3)!) : '';
      final targetNum = double.tryParse(numStr) ?? 100.0;
      final decimals = numStr.contains('.') ? numStr.split('.').last.length.clamp(0, 2) : 0;
      final useComma = m != null && m.group(2)!.contains(',');

      innerBodyHtml = '''
        <div class="badge-row">
          <div class="icon-pill">
            <svg width="${(26 * sf).round()}" height="${(26 * sf).round()}" viewBox="0 0 24 24" fill="none">
              <path d="M4 18L10 12L14 16L20 6" stroke="#0B1120" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round"/>
              <path d="M15 6H20V11" stroke="#0B1120" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round"/>
            </svg>
          </div>
          <div class="kicker">$safeTitle</div>
        </div>
        <div class="big-num" id="counterVal">$prefix${_escHtml(m != null ? m.group(2)! : rawMetric)}$suffix</div>
        ${safeSub.isNotEmpty ? '<div class="sub">$safeSub</div>' : ''}
        <div class="meter-track"><div class="meter-fill"></div></div>''';

      // Deterministic animated count-up synced with GSAP 3 (or fallback CSS bar)
      extraScript = '''
<script>
(function(){
  const el = document.getElementById('counterVal');
  if (!el || typeof gsap === 'undefined') return;
  gsap.ticker.lagSmoothing(0);
  const obj = { v: 0 };
  const target = $targetNum;
  const dec = $decimals;
  const useComma = ${useComma ? 'true' : 'false'};
  const pref = ${jsonEncode(prefix)};
  const suff = ${jsonEncode(suffix)};
  function fmt(n){
    let s = dec > 0 ? n.toFixed(dec) : Math.round(n).toString();
    if (useComma) {
      const parts = s.split('.');
      parts[0] = parts[0].replace(/\\B(?=(\\d{3})+(?!\\d))/g, ',');
      s = parts.join('.');
    }
    return pref + s + suff;
  }
  el.textContent = fmt(0);
  gsap.to(obj, {
    v: target,
    duration: ${math.min(1.6, dur * 0.45).toStringAsFixed(2)},
    delay: 0.25,
    ease: 'power3.out',
    onUpdate: () => { el.textContent = fmt(obj.v); }
  });
})();
</script>''';
    } else if (cue.brollType == 'bars') {
      final parsedBars = <({String label, double val})>[];
      for (final item in cue.items) {
        final bm = RegExp(r'^([^:=]+)[:=]\s*(\d+(?:\.\d+)?)').firstMatch(item);
        if (bm != null) {
          parsedBars.add((
            label: bm.group(1)!.trim(),
            val: (double.tryParse(bm.group(2)!) ?? 75).clamp(8, 100),
          ));
        } else if (item.trim().isNotEmpty) {
          parsedBars.add((
            label: item.trim(),
            val: (68 + parsedBars.length * 11).clamp(20, 98).toDouble(),
          ));
        }
      }
      if (parsedBars.isEmpty) {
        parsedBars.addAll(const [
          (label: 'Impact', val: 92),
          (label: 'Speed', val: 84),
          (label: 'Score', val: 96),
        ]);
      }
      final maxV = parsedBars.fold<double>(100.0, (m, e) => e.val > m ? e.val : m);
      final rowsBuf = StringBuffer();
      for (int i = 0; i < parsedBars.length && i < 4; i++) {
        final pct = ((parsedBars[i].val / maxV) * 100).clamp(15, 100).round();
        final d = (0.30 + i * 0.16).toStringAsFixed(2);
        rowsBuf.writeln('''
          <div class="bar-item">
            <div class="bar-top">
              <span>${_escHtml(parsedBars[i].label)}</span>
              <span class="bar-pct">${parsedBars[i].val.round()}%</span>
            </div>
            <div class="bar-bg"><div class="bar-fg" style="--w:${pct}%;animation-delay:${d}s;"></div></div>
          </div>''');
      }
      innerBodyHtml = '''
        <div class="badge-row">
          <div class="icon-pill">
            <svg width="${(24 * sf).round()}" height="${(24 * sf).round()}" viewBox="0 0 24 24" fill="#0B1120">
              <rect x="3" y="12" width="4" height="9" rx="1.5"/>
              <rect x="10" y="7" width="4" height="14" rx="1.5"/>
              <rect x="17" y="3" width="4" height="18" rx="1.5"/>
            </svg>
          </div>
          <div class="kicker">$safeTitle</div>
        </div>
        ${safeSub.isNotEmpty ? '<div class="sub" style="margin-bottom:${(14 * sf).round()}px;">$safeSub</div>' : ''}
        $rowsBuf''';
    } else if (cue.brollType == 'checklist') {
      final bullets = cue.items.isNotEmpty
          ? cue.items.take(4).toList()
          : [
              if (cue.subtitle.isNotEmpty) cue.subtitle,
              'Key Concept Highlighted',
              'Clear Visual Summary',
            ];
      final listBuf = StringBuffer();
      for (int i = 0; i < bullets.length; i++) {
        final d = (0.28 + i * 0.18).toStringAsFixed(2);
        listBuf.writeln('''
          <div class="chk-row" style="animation-delay:${d}s;">
            <div class="chk-dot">&#10003;</div>
            <div class="chk-txt">${_escHtml(bullets[i])}</div>
          </div>''');
      }
      innerBodyHtml = '''
        <div class="badge-row">
          <div class="icon-pill">
            <svg width="${(24 * sf).round()}" height="${(24 * sf).round()}" viewBox="0 0 24 24" fill="none">
              <path d="M5 12L10 17L19 7" stroke="#0B1120" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round"/>
            </svg>
          </div>
          <div class="kicker">$safeTitle</div>
        </div>
        <div class="chk-list">$listBuf</div>''';
    } else if (cue.brollType == 'takeaway') {
      innerBodyHtml = '''
        <div class="takeaway-row">
          <div class="accent-vbar"></div>
          <div style="flex:1;">
            <div class="kicker" style="margin-bottom:${(5 * sf).round()}px;">$safeTopic</div>
            <div class="title-lg">$safeTitle</div>
            ${safeSub.isNotEmpty ? '<div class="sub">$safeSub</div>' : ''}
          </div>
        </div>''';
    } else {
      // 'callout'
      innerBodyHtml = '''
        <div class="badge-row">
          <div class="icon-pill">
            <svg width="${(24 * sf).round()}" height="${(24 * sf).round()}" viewBox="0 0 24 24" fill="#0B1120">
              <path d="M13 2L4 14H11L10 22L20 10H13L13 2Z"/>
            </svg>
          </div>
          <div class="kicker">$safeTopic</div>
        </div>
        <div class="title-lg">$safeTitle</div>
        ${safeSub.isNotEmpty ? '<div class="sub">$safeSub</div>' : ''}
        <div class="meter-track"><div class="meter-fill"></div></div>''';
    }

    return '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8" />
<script src="./gsap.min.js"></script>
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body { width: ${width}px; height: ${height}px; overflow: hidden; background: #00FF00; font-family: "Segoe UI", "Arial", sans-serif; }
  .stage { position: relative; width: ${width}px; height: ${height}px; background: #00FF00; }
  .anchor { position: absolute; $posCss width: ${cardMaxW}px; }
  .card {
    background: #0F172A;
    border: ${(3 * sf).round()}px solid $ac;
    border-radius: ${(20 * sf).round()}px;
    padding: ${(24 * sf).round()}px ${(28 * sf).round()}px;
    animation: cardIn 0.58s cubic-bezier(.16,1,.3,1) 0.06s both, cardOut 0.44s cubic-bezier(.7,0,.84,0) ${exitAt}s forwards;
  }
  .badge-row { display: flex; align-items: center; gap: ${(12 * sf).round()}px; margin-bottom: ${(12 * sf).round()}px; }
  .icon-pill {
    width: ${(42 * sf).round()}px; height: ${(42 * sf).round()}px; border-radius: ${(11 * sf).round()}px;
    background: $ac; display: flex; align-items: center; justify-content: center; flex-shrink: 0;
  }
  .kicker { font-size: ${(22 * sf).round()}px; font-weight: 900; letter-spacing: 1.6px; color: $ac; text-transform: uppercase; line-height: 1.15; }
  .big-num { font-size: ${(82 * sf).round()}px; font-weight: 900; color: #FFFFFF; line-height: 1.05; letter-spacing: -1px; margin: ${(6 * sf).round()}px 0 ${(8 * sf).round()}px 0; }
  .title-lg { font-size: ${(40 * sf).round()}px; font-weight: 900; color: #FFFFFF; line-height: 1.15; }
  .sub { margin-top: ${(8 * sf).round()}px; font-size: ${(24 * sf).round()}px; font-weight: 600; color: #CBD5E1; line-height: 1.28; }
  .meter-track { margin-top: ${(16 * sf).round()}px; height: ${(9 * sf).round()}px; background: #1E293B; border-radius: 99px; overflow: hidden; }
  .meter-fill { height: 100%; width: 0%; background: $ac; border-radius: 99px; animation: growFull 0.9s cubic-bezier(.16,1,.3,1) 0.25s forwards; }
  .bar-item { margin-bottom: ${(12 * sf).round()}px; }
  .bar-item:last-child { margin-bottom: 0; }
  .bar-top { display: flex; justify-content: space-between; font-size: ${(22 * sf).round()}px; font-weight: 700; color: #E2E8F0; margin-bottom: ${(5 * sf).round()}px; }
  .bar-pct { color: $ac; font-weight: 900; }
  .bar-bg { height: ${(18 * sf).round()}px; background: #1E293B; border-radius: 99px; overflow: hidden; }
  .bar-fg { height: 100%; width: 0%; background: $ac; border-radius: 99px; animation: growBar 0.85s cubic-bezier(.16,1,.3,1) both; }
  .chk-list { display: flex; flex-direction: column; gap: ${(12 * sf).round()}px; margin-top: ${(4 * sf).round()}px; }
  .chk-row { display: flex; align-items: center; gap: ${(12 * sf).round()}px; animation: itemPop 0.45s cubic-bezier(.16,1,.3,1) both; }
  .chk-dot { width: ${(30 * sf).round()}px; height: ${(30 * sf).round()}px; border-radius: 50%; background: $ac; color: #0B1120; font-size: ${(18 * sf).round()}px; font-weight: 900; display: flex; align-items: center; justify-content: center; flex-shrink: 0; }
  .chk-txt { font-size: ${(25 * sf).round()}px; font-weight: 700; color: #F8FAFC; line-height: 1.2; }
  .takeaway-row { display: flex; align-items: stretch; gap: ${(18 * sf).round()}px; }
  .accent-vbar { width: ${(10 * sf).round()}px; border-radius: 6px; background: $ac; flex-shrink: 0; }
  @keyframes cardIn { from { opacity: 0; transform: $enterTransform; } to { opacity: 1; transform: translate(0,0) scale(1); } }
  @keyframes cardOut { from { opacity: 1; transform: translate(0,0) scale(1); } to { opacity: 0; transform: $exitTransform; } }
  @keyframes growFull { from { width: 0%; } to { width: 100%; } }
  @keyframes growBar { from { width: 0%; } to { width: var(--w); } }
  @keyframes itemPop { from { opacity: 0; transform: translateX(-20px); } to { opacity: 1; transform: translateX(0); } }
</style>
</head>
<body>
  <div id="root" class="stage" data-composition-id="broll_${cue.index}" data-start="0" data-duration="$durStr" data-width="$width" data-height="$height" data-fps="$fps">
    <div class="anchor">
      <div class="card">
        $innerBodyHtml
      </div>
    </div>
  </div>
  $extraScript
</body>
</html>''';
  }

}
