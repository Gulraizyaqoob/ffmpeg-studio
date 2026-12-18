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
  });
}

class CartoonStoryboardPlan {
  final String storyTitle;
  final String artStyleBible;
  final String artStyleId;
  final List<CartoonSceneSpec> scenes;
  final bool usedGemini;

  const CartoonStoryboardPlan({
    required this.storyTitle,
    required this.artStyleBible,
    required this.artStyleId,
    required this.scenes,
    required this.usedGemini,
  });

  double get totalDurationSec =>
      scenes.fold<double>(0.0, (sum, s) => sum + s.durationSec);
}

class HyperFramesService {
  static bool _cancelRequested = false;
  static Process? _activeProcess;
  static HttpClient? _activeHttpClient;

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
  static String get _readyMarkerPath => p.join(engineRootDir, '.engine_ready_v1');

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

    await File(_readyMarkerPath).writeAsString(
      'installed_at=${DateTime.now().toIso8601String()}\nnode=${nodeInfo.version}\n',
      encoding: utf8,
    );
    onProgress('HyperFrames Engine Ready Offline!', 1.0);
    return checkEngineStatus();
  }

  /// Generates a complete, deterministic HyperFrames HTML composition via Gemini API
  /// (works with both English and Urdu prompts; falls back cleanly to Offline Pro Templates)
  static Future<({String html, bool usedGemini, String note})>
      generateCompositionHtml({
    required String prompt,
    required String presetKind,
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
    final apiKey = AiToolsService.geminiApiKey.trim();

    if (preferGemini && apiKey.isNotEmpty && cleanPrompt.isNotEmpty) {
      onStatus?.call('Generating Motion Graphics HTML with Gemini AI...');
      try {
        final aiHtml = await _requestGeminiHyperFramesHtml(
          apiKey: apiKey,
          prompt: cleanPrompt,
          presetKind: presetKind,
          durationSec: durationSec,
          width: width,
          height: height,
          fps: fps,
          greenScreenBg: greenScreenBg,
        );
        if (aiHtml != null && aiHtml.isNotEmpty) {
          return (
            html: aiHtml,
            usedGemini: true,
            note: 'Generated with Gemini AI',
          );
        }
      } catch (e) {
        if (_cancelRequested) rethrow;
        onStatus?.call('Gemini unavailable — using Built-in Pro Template...');
      }
    }

    final offlineHtml = buildOfflineTemplateHtml(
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
    final bgInstruction = greenScreenBg
        ? 'CRITICAL: Set html, body, and the root composition container background to SOLID PURE CHROMA GREEN (#00FF00) with NO gradients or vignette on the background so it keys out cleanly over video! Keep all graphics inside neat floating cards/badges with crisp shadows.'
        : 'Use a rich cinematic dark broadcast background (deep navy/slate/black gradient, subtle radial glow, crisp typography, modern motion-design aesthetics).';

    final systemPrompt = '''
You are an expert Motion Graphics Designer creating a single self-contained HTML5 file for the HyperFrames video rendering engine (Headless Chrome frame capture).
REQUIREMENTS (STRICT):
1. Return ONLY valid complete HTML (starting with <!DOCTYPE html> and ending with </html>). NO markdown fences, NO commentary.
2. Exact viewport size: width=${width}px, height=${height}px, overflow:hidden, margin:0, padding:0.
3. Include a root element: <div id="root" data-composition-id="main" data-start="0" data-duration="${durationSec.toStringAsFixed(2)}" data-width="$width" data-height="$height" data-fps="$fps" style="position:relative;width:${width}px;height:${height}px;overflow:hidden;">
4. $bgInstruction
5. DETERMINISTIC ANIMATION ONLY: Use pure CSS @keyframes animations (with explicit animation-duration, animation-delay, animation-fill-mode: both, cubic-bezier easing) so Headless Chrome frame capture at any timestamp t in [0, ${durationSec.toStringAsFixed(2)}] renders buttery-smooth motion! NEVER use setInterval, Math.random(), or external CDN images/fonts that could fail offline (use clean system fonts like "Segoe UI", "Arial", "Tahoma" and inline SVG graphics!).
6. Make the animation fit cleanly inside ${durationSec.toStringAsFixed(1)} seconds: smooth enter in first 0.7s, lively mid motion / subtle pulse / counters, and clean exit in final 0.5s for lower thirds and popups.
7. If the user writes Urdu/Arabic text, set dir="rtl" on text elements with clean font-family: "Tahoma", "Segoe UI", sans-serif.
8. Graphic Style Preset Hint: $presetKind.
''';

    const models = ['gemini-2.5-flash', 'gemini-2.0-flash'];
    for (final model in models) {
      if (_cancelRequested) throw Exception('Cancelled');
      final client = HttpClient();
      _activeHttpClient = client;
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
        );
        final req = await client.postUrl(uri).timeout(const Duration(seconds: 25));
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode({
          'contents': [
            {
              'role': 'user',
              'parts': [
                {'text': '$systemPrompt\n\nUSER REQUEST:\n$prompt'}
              ]
            }
          ],
          'generationConfig': {
            'temperature': 0.55,
            'maxOutputTokens': 6144,
          },
        })));
        final resp = await req.close().timeout(const Duration(seconds: 40));
        final body = await resp.transform(utf8.decoder).join();
        if (resp.statusCode != 200) continue;

        final decoded = jsonDecode(body);
        final candidates = decoded['candidates'];
        if (candidates is List && candidates.isNotEmpty) {
          final parts = candidates[0]['content']?['parts'];
          if (parts is List && parts.isNotEmpty) {
            String raw = parts
                .map((e) => e['text']?.toString() ?? '')
                .join('\n')
                .trim();
            raw = raw
                .replaceAll(RegExp(r'^```(?:html)?\s*', multiLine: true), '')
                .replaceAll(RegExp(r'\s*```$', multiLine: true), '')
                .trim();
            final docIdx = raw.toLowerCase().indexOf('<!doctype html');
            final htmlIdx = raw.toLowerCase().indexOf('<html');
            final startIdx = docIdx >= 0 ? docIdx : htmlIdx;
            if (startIdx >= 0) {
              raw = raw.substring(startIdx);
            }
            if (raw.contains('<body') && raw.contains('</html>')) {
              return raw;
            }
          }
        }
      } catch (_) {
        if (_cancelRequested) rethrow;
      } finally {
        client.close(force: true);
        if (_activeHttpClient == client) _activeHttpClient = null;
      }
    }
    return null;
  }

  /// Renders a HyperFrames HTML composition into a crisp MP4 video via HyperFrames CLI!
  static Future<String> renderHtmlToVideo({
    required String htmlContent,
    required double durationSec,
    required int width,
    required int height,
    required int fps,
    String namePrefix = 'hf_graphic',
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

    final indexFile = File(p.join(projDir.path, 'index.html'));
    await indexFile.writeAsString(htmlContent, encoding: utf8);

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
</style>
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
</style>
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
</style>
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
</style>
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
</style>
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

  /// Low-level Gemini text generation helper shared by Storyboard Planner & Scene HTML Coder
  static Future<String?> _callGeminiText({
    required String apiKey,
    required String promptText,
    double temperature = 0.55,
    int maxOutputTokens = 6144,
    bool jsonMode = false,
  }) async {
    const models = ['gemini-2.5-flash', 'gemini-2.0-flash'];
    for (final model in models) {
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
          'maxOutputTokens': maxOutputTokens,
        };
        if (jsonMode) {
          genCfg['responseMimeType'] = 'application/json';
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
        final resp = await req.close().timeout(const Duration(seconds: 45));
        final body = await resp.transform(utf8.decoder).join();
        if (resp.statusCode != 200) continue;

        final decoded = jsonDecode(body);
        final candidates = decoded['candidates'];
        if (candidates is List && candidates.isNotEmpty) {
          final parts = candidates[0]['content']?['parts'];
          if (parts is List && parts.isNotEmpty) {
            final raw = parts
                .map((e) => e['text']?.toString() ?? '')
                .join('\n')
                .trim();
            if (raw.isNotEmpty) return raw;
          }
        }
      } catch (_) {
        if (_cancelRequested) rethrow;
      } finally {
        client.close(force: true);
        if (_activeHttpClient == client) _activeHttpClient = null;
      }
    }
    return null;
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
    final cleanStory = storyPrompt.trim();
    final count = sceneCount.clamp(4, 10);
    final perSceneDur =
        double.parse((totalDurationSec / count).clamp(4.0, 12.0).toStringAsFixed(1));
    final styleInfo =
        cartoonArtStyles[artStyleId] ?? cartoonArtStyles['flat_vector']!;
    final apiKey = AiToolsService.geminiApiKey.trim();

    if (preferGemini && apiKey.isNotEmpty && cleanStory.isNotEmpty) {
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
      "captionText": "Short subtitle/narrator line for this scene",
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
          maxOutputTokens: 4096,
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
              );
            }
          }
        }
      } catch (_) {
        if (_cancelRequested) rethrow;
        onStatus?.call('Gemini storyboard unavailable — creating smart offline scenes...');
      }
    }

    // Smart Offline Storyboard Fallback (splits story into N balanced scenes)
    final rawChunks = cleanStory
        .split(RegExp(r'[\n\.۔!؟?]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final palette = [
      '#22D3EE',
      '#A855F7',
      '#F59E0B',
      '#10B981',
      '#EC4899',
      '#38BDF8',
      '#F97316',
      '#84CC16',
    ];
    final beatTitles = [
      'The Beginning',
      'The Spark',
      'First Challenge',
      'Working Hard',
      'The Turning Point',
      'Breakthrough',
      'Celebration',
      'Final Lesson',
    ];
    final offlineScenes = <CartoonSceneSpec>[];
    for (int i = 0; i < count; i++) {
      final line = rawChunks.isEmpty
          ? 'Scene ${i + 1}: ${beatTitles[i % beatTitles.length]}'
          : rawChunks[i % rawChunks.length];
      offlineScenes.add(CartoonSceneSpec(
        index: i + 1,
        title: beatTitles[i % beatTitles.length],
        visualPrompt:
            '2D cartoon scene ${i + 1} of $count (${styleInfo.label}): $line. Expressive animated character with blinking eyes, hand gestures, and lively props.',
        captionText: line,
        moodColor: palette[i % palette.length],
        durationSec: perSceneDur,
      ));
    }
    return CartoonStoryboardPlan(
      storyTitle: rawChunks.isNotEmpty ? rawChunks.first : '2D Cartoon Story',
      artStyleBible: styleInfo.guide,
      artStyleId: artStyleId,
      scenes: offlineScenes,
      usedGemini: false,
    );
  }

  /// Step 2 of 1-Minute Auto 2D Cartoon Pipeline:
  /// Generates deterministic HTML5 + rich inline SVG + CSS @keyframes code for ONE cartoon scene
  /// adhering strictly to the shared Art Style Bible!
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
    if (preferGemini && apiKey.isNotEmpty) {
      onStatus?.call(
        'Scene ${scene.index}/${plan.scenes.length}: Coding 2D SVG Cartoon with Gemini AI...',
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
4. RICH INLINE SVG 2D CARTOON ARTWORK:
   - Draw a full-frame <svg viewBox="0 0 $width $height" width="$width" height="$height"> with layered background scenery (sky/room/horizon/lighting/clouds/props), midground details, and expressive 2D cartoon character(s) built from clean SVG paths/shapes!
   - Separate character body parts into named <g> groups (e.g., head, eyes/eyelids, mouth, left-arm, right-arm, body, props) with proper transform-origin & transform-box: fill-box so they animate smoothly!
5. DETERMINISTIC CSS @keyframes ONLY:
   - Animate continuous life throughout all ${scene.durationSec.toStringAsFixed(1)}s: subtle camera zoom/pan on the scene wrapper, eye blinking every ~2.5s, gentle body breathing/bounce, arm gesture or prop motion, talking mouth or floating thought/speech icons, and ambient background movement (drifting clouds, twinkling stars, glowing lamp/screen).
   - NEVER use setInterval, requestAnimationFrame, Math.random(), external images, or web fonts.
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
          maxOutputTokens: 8192,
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
              cleaned.contains('</html>')) {
            return (html: cleaned, usedGemini: true);
          }
        }
      } catch (_) {
        if (_cancelRequested) rethrow;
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

  /// Rich Built-In Offline 2D SVG Cartoon Scene Fallback (Blinking character, waving arm,
  /// drifting clouds, glowing prop bubble, smooth Ken Burns camera & RTL/LTR caption bar)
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
    final isStickman = plan.artStyleId == 'stickman';
    final isStorybook = plan.artStyleId == 'storybook';

    final skyTop = isStickman
        ? '#FEFCE8'
        : (isStorybook ? '#38BDF8' : '#0F172A');
    final skyBot = isStickman
        ? '#FEF3C7'
        : (isStorybook ? '#BAE6FD' : '#1E293B');
    final hillCol = isStickman
        ? '#E5E7EB'
        : (isStorybook ? '#22C55E' : '#0B1120');
    final charShirt = accent;
    final cx = (width * 0.5).round();
    final cy = (height * 0.56).round();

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
  .char-body { transform-box: fill-box; transform-origin: bottom center; animation: bob 2.2s ease-in-out infinite; }
  .char-head { transform-box: fill-box; transform-origin: bottom center; animation: headTilt 3.2s ease-in-out infinite; }
  .char-eyes { transform-box: fill-box; transform-origin: center center; animation: blink 3.0s ease-in-out infinite; }
  .char-mouth { transform-box: fill-box; transform-origin: center center; animation: talk 0.65s ease-in-out infinite; }
  .arm-wave { transform-box: fill-box; transform-origin: top center; animation: wave 1.4s ease-in-out infinite; }
  .idea-bubble { transform-box: fill-box; transform-origin: bottom left; animation: popBubble 0.8s cubic-bezier(.16,1,.3,1) 0.4s both, floatY 2.4s ease-in-out 1.2s infinite; }
  .badge {
    position: absolute; top: ${(38 * scaleFactor).round()}px; left: ${(44 * scaleFactor).round()}px;
    background: rgba(15, 23, 42, 0.86); border: 2px solid $accent; color: #FFFFFF;
    padding: ${(10 * scaleFactor).round()}px ${(22 * scaleFactor).round()}px;
    border-radius: 999px; font-size: ${(24 * scaleFactor).round()}px; font-weight: 800;
    box-shadow: 0 10px 28px rgba(0,0,0,0.35);
    animation: fadeIn 0.5s ease-out both;
  }
  .sub-bar {
    position: absolute; left: 7%; right: 7%; bottom: ${(44 * scaleFactor).round()}px;
    background: rgba(9, 14, 28, 0.90); border: 2px solid $accent;
    border-radius: ${(20 * scaleFactor).round()}px;
    padding: ${(20 * scaleFactor).round()}px ${(34 * scaleFactor).round()}px;
    text-align: center; direction: $dirAttr;
    color: #FFFFFF; font-size: ${(38 * scaleFactor).round()}px; font-weight: 800; line-height: 1.3;
    box-shadow: 0 20px 50px rgba(0,0,0,0.55);
    animation: slideUp 0.65s cubic-bezier(.16,1,.3,1) 0.2s both;
  }
  @keyframes camZoom { from { transform: scale(1.0); } to { transform: scale(1.07); } }
  @keyframes driftR { from { transform: translateX(-40px); } to { transform: translateX(90px); } }
  @keyframes driftL { from { transform: translateX(60px); } to { transform: translateX(-70px); } }
  @keyframes bob { 0%,100% { transform: translateY(0px); } 50% { transform: translateY(-10px); } }
  @keyframes headTilt { 0%,100% { transform: rotate(-2deg); } 50% { transform: rotate(3.5deg); } }
  @keyframes blink { 0%,44%,52%,100% { transform: scaleY(1); } 48% { transform: scaleY(0.1); } }
  @keyframes talk { 0%,100% { transform: scaleY(0.65); } 50% { transform: scaleY(1.35); } }
  @keyframes wave { 0%,100% { transform: rotate(-18deg); } 50% { transform: rotate(22deg); } }
  @keyframes popBubble { from { opacity: 0; transform: scale(0.3); } to { opacity: 1; transform: scale(1); } }
  @keyframes floatY { 0%,100% { transform: translateY(0); } 50% { transform: translateY(-12px); } }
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
          <radialGradient id="glow" cx="50%" cy="45%" r="48%">
            <stop offset="0%" stop-color="$accent" stop-opacity="0.32"/>
            <stop offset="100%" stop-color="$accent" stop-opacity="0"/>
          </radialGradient>
        </defs>
        <rect width="$width" height="$height" fill="url(#sky)"/>
        <rect width="$width" height="$height" fill="url(#glow)"/>

        <g class="cloud1" opacity="${isStickman ? '0.65' : '0.28'}">
          <ellipse cx="${(width * 0.22).round()}" cy="${(height * 0.20).round()}" rx="${(115 * scaleFactor).round()}" ry="${(40 * scaleFactor).round()}" fill="#FFFFFF"/>
          <ellipse cx="${(width * 0.26).round()}" cy="${(height * 0.17).round()}" rx="${(70 * scaleFactor).round()}" ry="${(36 * scaleFactor).round()}" fill="#FFFFFF"/>
        </g>
        <g class="cloud2" opacity="${isStickman ? '0.55' : '0.22'}">
          <ellipse cx="${(width * 0.78).round()}" cy="${(height * 0.24).round()}" rx="${(130 * scaleFactor).round()}" ry="${(44 * scaleFactor).round()}" fill="#FFFFFF"/>
          <ellipse cx="${(width * 0.74).round()}" cy="${(height * 0.20).round()}" rx="${(74 * scaleFactor).round()}" ry="${(34 * scaleFactor).round()}" fill="#FFFFFF"/>
        </g>

        <path d="M0,${(height * 0.72).round()} Q${(width * 0.30).round()},${(height * 0.62).round()} ${(width * 0.62).round()},${(height * 0.72).round()} T$width,${(height * 0.68).round()} L$width,$height L0,$height Z" fill="$hillCol" opacity="0.92"/>

        <g class="char-body" transform="translate($cx, $cy) scale(${scaleFactor.toStringAsFixed(2)})">
          <ellipse cx="0" cy="215" rx="95" ry="20" fill="#000000" opacity="0.28"/>
          <rect x="-52" y="125" width="38" height="86" rx="18" fill="#1E293B" stroke="#0B1120" stroke-width="5"/>
          <rect x="14" y="125" width="38" height="86" rx="18" fill="#1E293B" stroke="#0B1120" stroke-width="5"/>
          <g class="arm-wave">
            <rect x="66" y="-22" width="34" height="118" rx="17" fill="$charShirt" stroke="#0B1120" stroke-width="5"/>
            <circle cx="83" cy="96" r="18" fill="#FCD5B5" stroke="#0B1120" stroke-width="4"/>
          </g>
          <rect x="-100" y="-12" width="34" height="115" rx="17" fill="$charShirt" stroke="#0B1120" stroke-width="5" transform="rotate(14 -83 0)"/>
          <rect x="-72" y="-34" width="144" height="175" rx="46" fill="$charShirt" stroke="#0B1120" stroke-width="6"/>
          <g class="char-head">
            <circle cx="0" cy="-112" r="76" fill="#FCD5B5" stroke="#0B1120" stroke-width="6"/>
            <path d="M-74,-128 C-68,-196 68,-196 74,-128 C44,-154 -44,-154 -74,-128 Z" fill="#1E293B" stroke="#0B1120" stroke-width="5"/>
            <g class="char-eyes">
              <circle cx="-26" cy="-110" r="10" fill="#0F172A"/>
              <circle cx="26" cy="-110" r="10" fill="#0F172A"/>
              <circle cx="-22" cy="-114" r="3.5" fill="#FFFFFF"/>
              <circle cx="30" cy="-114" r="3.5" fill="#FFFFFF"/>
            </g>
            <ellipse class="char-mouth" cx="0" cy="-76" rx="18" ry="11" fill="#EF4444" stroke="#0B1120" stroke-width="4"/>
          </g>
          <g class="idea-bubble" transform="translate(115, -210)">
            <rect x="0" y="0" width="175" height="92" rx="24" fill="#FFFFFF" stroke="#0B1120" stroke-width="5"/>
            <circle cx="20" cy="108" r="10" fill="#FFFFFF" stroke="#0B1120" stroke-width="4"/>
            <circle cx="88" cy="46" r="24" fill="$accent"/>
            <text x="88" y="55" text-anchor="middle" font-size="28" font-weight="900" fill="#0B1120">S${scene.index}</text>
          </g>
        </g>
      </svg>
    </div>
    <div class="badge">Scene ${scene.index}/${plan.scenes.length} • $safeTitle</div>
    ${includeSubtitleBar && safeCaption.isNotEmpty ? '<div class="sub-bar">$safeCaption</div>' : ''}
  </div>
</body>
</html>''';
  }

}
