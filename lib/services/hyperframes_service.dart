import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path/path.dart' as p;
import 'ai_tools_service.dart';
import 'ffmpeg_service.dart';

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

class HyperFramesService {
  static bool _cancelRequested = false;
  static String lastGeminiError = '';
  static String lastUsedModelName = '';
  static Process? _activeProcess;
  static HttpClient? _activeHttpClient;

  // HyperFrames Pro Upgrade: Selectable AI Brain + GSAP 3 Motion Physics + Custom LLM Endpoint
  static String aiModelId = 'gemini-2.5-pro';
  static bool useGsapPhysics = true;
  static String customEndpointUrl = 'http://localhost:1234/v1/chat/completions';
  static String customEndpointApiKey = '';
  static String customEndpointModel = 'qwen2.5-coder:14b';
  static bool _proSettingsLoaded = false;

  static const Map<String, String> aiModelOptions = {
    'gemini-2.5-pro': 'Gemini 2.5 Pro (Max Quality • Complex SVG & GSAP)',
    'gemini-2.5-flash': 'Gemini 2.5 Flash (Fast & Balanced)',
    'gemini-2.5-flash-lite': 'Gemini 2.5 Flash-Lite (Ultra Fast)',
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
    if (ffPath != 'ffmpeg' && File(ffPath).existsSync()) {
      pathParts.add(p.dirname(ffPath));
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
        onStatus?.call('Loading CLI template "${template.name}"...');
        final raw = await f.readAsString(encoding: utf8);
        return (
          html: raw,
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

    final motionEngineRules = useGsapPhysics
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
      return cleaned;
    }
    return null;
  }

  /// Renders a HyperFrames HTML composition into a crisp MP4 video via HyperFrames CLI!
  /// Removes pure Chroma Green (#00FF00) from a rendered MP4 using exact RGB FFmpeg colorkey
  /// and outputs a true RGBA transparent `.mov` (qtrle / png) with ZERO green background or halo!
  static Future<String> removeGreenScreenToTransparentMov({
    required String inputMp4Path,
    required void Function(String status, double progress) onProgress,
  }) async {
    final dir = p.dirname(inputMp4Path);
    final base = p.basenameWithoutExtension(inputMp4Path);
    final alphaMovPath = p.join(dir, '${base}_transparent.mov');
    final ff = FFmpegService.ffmpegPath;

    onProgress('Auto-removing Green Screen (Creating Transparent Video)...', 0.88);

    // Try 1: Fast lossless QuickTime RLE RGBA + RGB colorkey + green despill
    var res = await _runStreaming(
      ff,
      [
        '-y',
        '-i',
        inputMp4Path,
        '-vf',
        'format=rgba,colorkey=0x00FF00:0.30:0.08,despill=type=green:mix=0.45:expand=0,format=rgba',
        '-c:v',
        'qtrle',
        '-pix_fmt',
        'rgba',
        '-an',
        alphaMovPath,
      ],
      onLine: (_) {},
    );

    // Try 2: Compatibility fallback without despill (for minimal FFmpeg builds)
    if ((res.exitCode != 0 ||
            !File(alphaMovPath).existsSync() ||
            File(alphaMovPath).lengthSync() < 1024) &&
        !_cancelRequested) {
      onProgress('Auto-removing Green Screen (PNG RGBA fallback)...', 0.93);
      res = await _runStreaming(
        ff,
        [
          '-y',
          '-i',
          inputMp4Path,
          '-vf',
          'format=rgba,colorkey=0x00FF00:0.32:0.08,format=rgba',
          '-c:v',
          'png',
          '-pix_fmt',
          'rgba',
          '-an',
          alphaMovPath,
        ],
        onLine: (_) {},
      );
    }

    if (res.exitCode == 0 &&
        File(alphaMovPath).existsSync() &&
        File(alphaMovPath).lengthSync() >= 1024) {
      // Remove the ugly green-screen intermediate MP4 so only the clean transparent video remains!
      try {
        if (File(inputMp4Path).existsSync()) {
          File(inputMp4Path).deleteSync();
        }
      } catch (_) {}
      onProgress('Transparent Overlay Ready (Green Screen Removed)!', 1.0);
      return alphaMovPath;
    }

    // Fallback: return original MP4 so export Chroma Key can still process it
    return inputMp4Path;
  }

  static Future<String> renderHtmlToVideo({
    required String htmlContent,
    required double durationSec,
    required int width,
    required int height,
    required int fps,
    String namePrefix = 'hf_graphic',
    bool removeGreenScreen = false,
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

    // Compatibility retry: some HyperFrames CLI builds accept `-o` and read dimensions/fps from HTML data-* attrs
    if ((res.exitCode != 0 || !File(outPath).existsSync()) && !_cancelRequested) {
      onProgress('Retrying HyperFrames render (HTML composition attrs)...', 0.25);
      final retry = await _runStreaming(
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
      if (retry.exitCode != 0 || !File(outPath).existsSync()) {
        throw Exception(
          'HyperFrames render failed (exit ${retry.exitCode}):\n${retry.logs}',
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
        'gemini-2.5-flash',
        'gemini-2.0-flash',
      ] else if (aiModelId == 'gemini-2.5-flash-lite') ...[
        'gemini-2.5-flash-lite',
        'gemini-2.5-flash',
        'gemini-2.0-flash',
      ] else ...[
        'gemini-2.5-flash',
        'gemini-2.5-flash-lite',
        'gemini-2.0-flash',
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
              'thinkingBudget': isProModel ? 1024 : 0,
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
      final plannerPrompt = '''
You are an expert 2D Cartoon Director and Storyboard Artist.
Break the user's story into EXACTLY $count sequential animated 2D cartoon scenes totaling ~${totalDurationSec.round()} seconds (about ${perSceneDur.toStringAsFixed(1)}s per scene).

STYLE REQUIREMENT:
${styleInfo.guide}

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

      final scenePrompt = '''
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

      try {
        final raw = await _callGeminiText(
          apiKey: apiKey,
          promptText: scenePrompt,
          temperature: 0.55,
          maxOutputTokens: 12288,
          jsonMode: false,
        );
        if (raw != null && raw.isNotEmpty) {
          var cleaned = raw
              .replaceAll(RegExp(r'^```(?:html)?\s*', multiLine: true), '')
              .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
              .trim();
          final docIdx = cleaned.toLowerCase().indexOf('<!doctype html');
          final htmlIdx = cleaned.toLowerCase().indexOf('<html');
          final startIdx = docIdx >= 0 ? docIdx : htmlIdx;
          if (startIdx >= 0) cleaned = cleaned.substring(startIdx);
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

  /// Scans the user's downloaded local HyperFrames CLI directory for any official HTML templates
  /// bundled inside `node_modules/hyperframes` (returns empty list safely if none exist).
  static Future<List<HyperFramesTemplateItem>> discoverCliInstalledTemplates() async {
    final found = <HyperFramesTemplateItem>[];
    final root = Directory(p.join(_cliDir, 'node_modules'));
    if (!root.existsSync()) return found;

    final candidateDirs = <Directory>[
      Directory(p.join(root.path, 'hyperframes')),
      Directory(p.join(root.path, '@heygen')),
      Directory(p.join(root.path, '@hyperframes')),
    ];

    final seenPaths = <String>{};
    for (final dir in candidateDirs) {
      if (!dir.existsSync()) continue;
      try {
        await for (final ent in dir.list(recursive: true, followLinks: false)) {
          if (ent is! File) continue;
          final lower = ent.path.toLowerCase();
          if (!lower.endsWith('.html')) continue;
          if (lower.contains('test') || lower.contains('coverage')) continue;
          if (!seenPaths.add(ent.path)) continue;

          final parentName = p.basename(p.dirname(ent.path));
          final baseName = p.basenameWithoutExtension(ent.path);
          final rawLabel = baseName == 'index' ? parentName : '$parentName / $baseName';
          final cleanName = rawLabel.replaceAll(RegExp(r'[_-]+'), ' ').trim();

          found.add(HyperFramesTemplateItem(
            id: 'cli_${seenPaths.length}_${baseName.hashCode.abs()}',
            name: cleanName.isEmpty ? 'CLI Template ${seenPaths.length}' : cleanName,
            categoryId: 'cli_official',
            categoryLabel: 'CLI Installed',
            layoutEngine: 'cli_local',
            themeName: 'HyperFrames CLI',
            accentHex: '#10B981',
            secondaryHex: '#06B6D4',
            bgTopHex: '#0F172A',
            bgBotHex: '#04060C',
            animStyle: 'cinematic',
            layoutVariant: 0,
            samplePrompt: cleanName,
            defaultGreenScreen: false,
            defaultDurationSec: 5.0,
            localHtmlFilePath: ent.path,
          ));
          if (found.length >= 250) break;
        }
      } catch (_) {}
    }
    return found;
  }

  /// Generates crisp, deterministic HTML5/SVG/CSS for ANY of the 492 built-in templates!
  static String buildCatalogTemplateHtml({
    required HyperFramesTemplateItem template,
    required String prompt,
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
    final greenSafeCss = greenScreenBg
        ? '.card,.box,.panel,.kpi,.ticker,.hero,.bar,.btn,.dot,.pill{box-shadow:none !important;}'
        : '';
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

}
