import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import 'ffmpeg_service.dart';

/// Metadata for an On-Demand Offline Open-Source AI Model / Engine
class OfflineAiModelSpec {
  final String id;
  final String name;
  final String subtitle;
  final String sizeLabel;
  final String downloadUrl;
  final String relativeFolder;
  final String targetFileName;
  final bool isZipArchive;
  final String verifyFileName; // Executable or model filename to confirm install

  const OfflineAiModelSpec({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.sizeLabel,
    required this.downloadUrl,
    required this.relativeFolder,
    required this.targetFileName,
    required this.isZipArchive,
    required this.verifyFileName,
  });
}

/// One detected Viral Short/Reel candidate from Offline Podcast Brain
class OfflineViralClip {
  final String title;
  final double startSec;
  final double endSec;
  final int hookScore; // 60..99
  final String reason;
  final bool usedLocalLlm;

  const OfflineViralClip({
    required this.title,
    required this.startSec,
    required this.endSec,
    required this.hookScore,
    required this.reason,
    this.usedLocalLlm = false,
  });

  double get durationSec => (endSec - startSec).clamp(0.0, 9999.0);
}

/// One detected filler / stutter / retake caption candidate for Text-Based Editing
class TextEditFillerHit {
  final String captionId;
  final String reason;

  const TextEditFillerHit({required this.captionId, required this.reason});
}

/// 100% Offline Open-Source AI Engine & On-Demand Model Manager
/// Zero extra pubspec dependencies — pure dart:io + FFmpeg + On-Demand Open-Source Binaries!
class OfflineAiService {
  static bool _cancelRequested = false;
  static Process? _activeProcess;
  static HttpClient? _activeHttpClient;

  static bool get isCancelRequested => _cancelRequested;

  static void resetCancelFlag() {
    _cancelRequested = false;
  }

  static void cancelActiveTask() {
    _cancelRequested = true;
    try {
      _activeHttpClient?.close(force: true);
    } catch (_) {}
    _activeHttpClient = null;
    final proc = _activeProcess;
    _activeProcess = null;
    if (proc != null) {
      try {
        proc.kill(ProcessSignal.sigkill);
      } catch (_) {}
      if (Platform.isWindows) {
        try {
          Process.run('taskkill', ['/F', '/T', '/PID', '${proc.pid}']);
        } catch (_) {}
      }
    }
  }

  /// Persistent AppData root for On-Demand Offline AI Models (keeps app build ultra-light!)
  static Directory get modelsRootDir {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(appData, 'FFmpegStudioPro', 'offline_ai_models'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// Registry of On-Demand Open-Source Offline AI Models (User downloads only what they need!)
  static const List<OfflineAiModelSpec> allModels = [
    OfflineAiModelSpec(
      id: 'llama_cpp_win',
      name: 'llama.cpp Engine (Windows)',
      subtitle: 'Fast local C++ engine to run Qwen/Llama GGUF models offline',
      sizeLabel: '~28 MB',
      downloadUrl:
          'https://github.com/ggml-org/llama.cpp/releases/download/b4628/llama-b4628-bin-win-avx2-x64.zip',
      relativeFolder: 'llama_cpp',
      targetFileName: 'llama_cpp_win.zip',
      isZipArchive: true,
      verifyFileName: 'llama-cli.exe',
    ),
    OfflineAiModelSpec(
      id: 'qwen25_3b_gguf',
      name: 'Qwen 2.5 3B Instruct (GGUF)',
      subtitle: 'Offline AI Podcast Brain: Viral Shorts, Chapters, Urdu+English',
      sizeLabel: '~1.9 GB',
      downloadUrl:
          'https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf',
      relativeFolder: 'qwen25_3b',
      targetFileName: 'qwen2.5-3b-instruct-q4_k_m.gguf',
      isZipArchive: false,
      verifyFileName: 'qwen2.5-3b-instruct-q4_k_m.gguf',
    ),
    OfflineAiModelSpec(
      id: 'realesrgan_vulkan',
      name: 'Real-ESRGAN Vulkan Upscaler',
      subtitle: 'GPU 2x/4x AI Video Upscaler (NVIDIA / AMD / Intel — No Python)',
      sizeLabel: '~42 MB',
      downloadUrl:
          'https://github.com/xinntao/Real-ESRGAN/releases/download/v0.2.5.0/realesrgan-ncnn-vulkan-20220424-windows.zip',
      relativeFolder: 'realesrgan',
      targetFileName: 'realesrgan_win.zip',
      isZipArchive: true,
      verifyFileName: 'realesrgan-ncnn-vulkan.exe',
    ),
    OfflineAiModelSpec(
      id: 'yunet_face_onnx',
      name: 'YuNet Face Detector (ONNX)',
      subtitle: 'Lightweight OpenCV neural face model for tracking & lip-sync',
      sizeLabel: '~0.3 MB',
      downloadUrl:
          'https://github.com/opencv/opencv_zoo/raw/main/models/face_detection_yunet/face_detection_yunet_2023mar.onnx',
      relativeFolder: 'yunet_face',
      targetFileName: 'face_detection_yunet_2023mar.onnx',
      isZipArchive: false,
      verifyFileName: 'face_detection_yunet_2023mar.onnx',
    ),
    OfflineAiModelSpec(
      id: 'uvr_mdxnet_onnx',
      name: 'UVR MDX-Net Vocal/Music AI (ONNX)',
      subtitle: 'Studio-grade Neural Stem Separator: Remove Music OR Remove Vocals offline',
      sizeLabel: '~55 MB',
      downloadUrl:
          'https://github.com/TRvlvr/model_repo/releases/download/all_public_uvr_models/UVR-MDX-NET-Inst_HQ_3.onnx',
      relativeFolder: 'uvr_mdxnet',
      targetFileName: 'UVR-MDX-NET-Inst_HQ_3.onnx',
      isZipArchive: false,
      verifyFileName: 'UVR-MDX-NET-Inst_HQ_3.onnx',
    ),
  ];

  static OfflineAiModelSpec? specById(String id) {
    for (final m in allModels) {
      if (m.id == id) return m;
    }
    return null;
  }

  static Directory _modelFolder(OfflineAiModelSpec spec) {
    return Directory(p.join(modelsRootDir.path, spec.relativeFolder));
  }

  /// Recursively locates the verified executable/model file inside the model folder
  static String? resolveInstalledPath(String modelId) {
    final spec = specById(modelId);
    if (spec == null) return null;
    final dir = _modelFolder(spec);
    if (!dir.existsSync()) return null;

    final direct = File(p.join(dir.path, spec.verifyFileName));
    if (direct.existsSync() && direct.lengthSync() > 1024) {
      return direct.path;
    }
    try {
      final targetLower = spec.verifyFileName.toLowerCase();
      for (final ent in dir.listSync(recursive: true)) {
        if (ent is File &&
            p.basename(ent.path).toLowerCase() == targetLower &&
            ent.lengthSync() > 1024) {
          return ent.path;
        }
      }
      // Fallback: llama.cpp older/newer zips may name binary llama-completion.exe or main.exe
      if (modelId == 'llama_cpp_win') {
        for (final alt in const ['llama-completion.exe', 'main.exe']) {
          for (final ent in dir.listSync(recursive: true)) {
            if (ent is File &&
                p.basename(ent.path).toLowerCase() == alt &&
                ent.lengthSync() > 1024) {
              return ent.path;
            }
          }
        }
      }
    } catch (_) {}
    return null;
  }

  static bool isModelInstalled(String modelId) =>
      resolveInstalledPath(modelId) != null;

  static int get installedModelsCount =>
      allModels.where((m) => isModelInstalled(m.id)).length;

  /// Downloads an On-Demand Open-Source AI Model with live byte progress & auto ZIP extraction
  static Future<String> downloadModel(
    String modelId, {
    void Function(String status, double progress)? onProgress,
  }) async {
    final spec = specById(modelId);
    if (spec == null) throw Exception('Unknown model ID: $modelId');
    resetCancelFlag();

    final folder = _modelFolder(spec);
    if (!folder.existsSync()) folder.createSync(recursive: true);

    final destFile = File(p.join(folder.path, spec.targetFileName));
    final partFile = File('${destFile.path}.part');

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 25);
    _activeHttpClient = client;

    try {
      onProgress?.call('Connecting to download ${spec.name}...', 0.02);
      Uri currentUri = Uri.parse(spec.downloadUrl);
      HttpClientResponse? response;

      // Follow up to 6 redirects (GitHub & HuggingFace CDN redirects)
      for (int hop = 0; hop < 6; hop++) {
        if (_cancelRequested) throw Exception('Cancelled');
        final req = await client.getUrl(currentUri);
        req.followRedirects = false;
        req.headers.set('User-Agent', 'FFmpegStudioPro/2.0');
        final resp = await req.close().timeout(const Duration(seconds: 40));
        if (resp.statusCode >= 300 && resp.statusCode < 400) {
          final loc = resp.headers.value(HttpHeaders.locationHeader);
          await resp.drain<void>().catchError((_) {});
          if (loc == null || loc.isEmpty) {
            throw Exception('Redirect missing Location header.');
          }
          currentUri = currentUri.resolve(loc);
          continue;
        }
        response = resp;
        break;
      }

      if (response == null) {
        throw Exception('Too many redirects downloading ${spec.name}.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Download failed (HTTP ${response.statusCode}).');
      }

      final totalBytes = response.contentLength;
      int received = 0;
      int lastNotifyMs = 0;
      final sink = partFile.openWrite();

      try {
        await for (final chunk in response) {
          if (_cancelRequested) {
            await sink.close();
            if (partFile.existsSync()) partFile.deleteSync();
            throw Exception('Cancelled');
          }
          sink.add(chunk);
          received += chunk.length;
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - lastNotifyMs >= 160) {
            lastNotifyMs = nowMs;
            final mbDone = (received / (1024 * 1024)).toStringAsFixed(1);
            if (totalBytes > 0) {
              final mbTot = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
              final frac = (received / totalBytes).clamp(0.02, 0.90);
              onProgress?.call(
                'Downloading ${spec.name}: $mbDone / $mbTot MB (${(frac * 100).round()}%)',
                spec.isZipArchive ? frac * 0.88 : frac,
              );
            } else {
              onProgress?.call('Downloading ${spec.name}: $mbDone MB...', 0.45);
            }
          }
        }
        await sink.flush();
        await sink.close();
      } catch (e) {
        try {
          await sink.close();
        } catch (_) {}
        if (partFile.existsSync()) {
          try {
            partFile.deleteSync();
          } catch (_) {}
        }
        rethrow;
      }

      if (destFile.existsSync()) destFile.deleteSync();
      partFile.renameSync(destFile.path);

      if (spec.isZipArchive) {
        onProgress?.call('Extracting ${spec.name}...', 0.92);
        if (Platform.isWindows) {
          final unzip = await Process.run('powershell', [
            '-NoProfile',
            '-Command',
            "Expand-Archive -LiteralPath '${destFile.path.replaceAll("'", "''")}' "
                "-DestinationPath '${folder.path.replaceAll("'", "''")}' -Force",
          ]).timeout(const Duration(seconds: 90));
          if (unzip.exitCode != 0) {
            throw Exception('Extraction failed: ${unzip.stderr}');
          }
        } else {
          final unzip = await Process.run(
              'unzip', ['-o', destFile.path, '-d', folder.path]);
          if (unzip.exitCode != 0) {
            throw Exception('Extraction failed: ${unzip.stderr}');
          }
        }
        try {
          if (destFile.existsSync()) destFile.deleteSync();
        } catch (_) {}
      }

      final verified = resolveInstalledPath(modelId);
      if (verified == null) {
        throw Exception(
          'Downloaded ${spec.name}, but could not locate ${spec.verifyFileName}.',
        );
      }
      onProgress?.call('${spec.name} Installed & Ready Offline!', 1.0);
      return verified;
    } finally {
      if (_activeHttpClient == client) _activeHttpClient = null;
      client.close(force: true);
    }
  }

  /// Removes a downloaded model folder to reclaim disk space
  static void deleteModel(String modelId) {
    final spec = specById(modelId);
    if (spec == null) return;
    final dir = _modelFolder(spec);
    if (dir.existsSync()) {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  // ===========================================================================
  // FEATURE 1: TEXT-BASED VIDEO EDITING (Descript Style Fillers + Retakes)
  // ===========================================================================
  static final RegExp _fillerWordsRx = RegExp(
    r'(?:^|\s)(um+|uh+|uhh+|erm+|hmm+|ah+|ahh+|like,|you know|i mean|basically|actually|matlab|acha|accha|haan+|ہوں|ہمم+|امم+|یعنی|مطلب|اچھا|آہ+)(?:$|\s|[\.,!\?،۔])',
    caseSensitive: false,
    unicode: true,
  );

  /// Scans captions for filler words, tiny stutters, and repeated retakes (English + Urdu + Roman Urdu)
  static List<TextEditFillerHit> detectFillersAndRetakes(
    List<CaptionItem> captions,
  ) {
    final hits = <TextEditFillerHit>[];
    String? prevNorm;
    for (int i = 0; i < captions.length; i++) {
      final cap = captions[i];
      final raw = cap.text.trim();
      final norm = raw
          .toLowerCase()
          .replaceAll(RegExp(r'[^\p{L}\p{N}\s]+', unicode: true), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final words = norm.split(' ').where((w) => w.isNotEmpty).toList();

      if (words.isEmpty) {
        hits.add(TextEditFillerHit(captionId: cap.id, reason: 'Empty block'));
        continue;
      }

      // 1. Pure short filler utterance (e.g., "um", "uh", "hmm", "ہمم", "مطلب")
      if (words.length <= 3 && _fillerWordsRx.hasMatch(' $raw ')) {
        hits.add(TextEditFillerHit(captionId: cap.id, reason: 'Filler word'));
        prevNorm = norm;
        continue;
      }

      // 2. Repeated retake / false start (e.g. previous short line starts identically to next line!)
      if (prevNorm != null && prevNorm.isNotEmpty && i > 0) {
        final prevWords = prevNorm.split(' ').where((w) => w.isNotEmpty).toList();
        final overlap = math.min(prevWords.length, words.length);
        if (overlap >= 2 &&
            prevWords.take(2).join(' ') == words.take(2).join(' ') &&
            (captions[i].startSec - captions[i - 1].endSec).abs() <= 2.5) {
          // Flag the earlier aborted take!
          if (!hits.any((h) => h.captionId == captions[i - 1].id)) {
            hits.add(TextEditFillerHit(
              captionId: captions[i - 1].id,
              reason: 'Repeated retake',
            ));
          }
        }
      }

      prevNorm = norm;
    }
    return hits;
  }

  // ===========================================================================
  // FEATURE 2: OFFLINE AI PODCAST BRAIN (llama.cpp + Qwen 2.5 3B + Instant Fallback)
  // ===========================================================================
  static bool get isLocalLlmReady =>
      isModelInstalled('llama_cpp_win') && isModelInstalled('qwen25_3b_gguf');

  /// Public ChatML wrapper for local Qwen 2.5 3B Instruct GGUF (`llama.cpp`).
  /// Returns raw model output or `null` if local LLM isn't installed/available.
  static Future<String?> runLocalQwenPrompt({
    required String systemPrompt,
    required String userPrompt,
    int maxTokens = 900,
    void Function(String status, double progress)? onProgress,
  }) async {
    if (!isLocalLlmReady) return null;
    final chatMl = '''<|im_start|>system
$systemPrompt
<|im_end|>
<|im_start|>user
$userPrompt
<|im_end|>
<|im_start|>assistant
''';
    return _runLocalLlamaPrompt(
      chatMl,
      maxTokens: maxTokens,
      onProgress: onProgress,
    );
  }

  static Future<String?> _runLocalLlamaPrompt(
    String prompt, {
    int maxTokens = 700,
    void Function(String status, double progress)? onProgress,
  }) async {
    final exe = resolveInstalledPath('llama_cpp_win');
    final model = resolveInstalledPath('qwen25_3b_gguf');
    if (exe == null || model == null) return null;

    resetCancelFlag();
    final tempDir = await Directory.systemTemp.createTemp('ff_llama_prompt_');
    final promptFile = File(p.join(tempDir.path, 'prompt.txt'));
    try {
      await promptFile.writeAsString(prompt, encoding: utf8);
      onProgress?.call('Local Qwen 2.5 3B AI: Thinking offline...', 0.35);

      final proc = await Process.start(exe, [
        '-m',
        model,
        '-f',
        promptFile.path,
        '-n',
        '$maxTokens',
        '--temp',
        '0.25',
        '--ctx-size',
        '4096',
        '--no-display-prompt',
        '--log-disable',
      ]);
      _activeProcess = proc;

      final outBuf = StringBuffer();
      final stdoutSub = proc.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .listen((chunk) => outBuf.write(chunk));
      final stderrDrain = proc.stderr.drain<void>().catchError((_) {});

      final exitCode = await proc.exitCode.timeout(
        const Duration(seconds: 95),
        onTimeout: () {
          try {
            proc.kill(ProcessSignal.sigkill);
          } catch (_) {}
          return -1;
        },
      );
      await stdoutSub.cancel();
      await stderrDrain;
      if (_activeProcess == proc) _activeProcess = null;
      if (_cancelRequested) throw Exception('Cancelled');
      if (exitCode != 0 && outBuf.isEmpty) return null;
      return outBuf.toString().trim();
    } catch (e) {
      if (_cancelRequested) rethrow;
      return null;
    } finally {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  static String _buildCompactTranscriptForLlm(
    List<CaptionItem> captions, {
    int maxChars = 6500,
  }) {
    final buf = StringBuffer();
    for (final c in captions) {
      final line = '[${c.startSec.toStringAsFixed(1)}s] ${c.text.replaceAll('\n', ' ').trim()}';
      if (buf.length + line.length + 2 > maxChars) break;
      buf.writeln(line);
    }
    return buf.toString();
  }

  /// 1-Click Offline Auto YouTube Chapters (Uses Local Qwen 2.5 3B if installed, else Instant Smart Topic Engine!)
  static Future<({
    List<({double timeSec, String title, String note})> chapters,
    bool usedLocalLlm,
  })> generateOfflineChapters(
    List<CaptionItem> captions,
    double totalSec, {
    void Function(String status, double progress)? onProgress,
  }) async {
    if (captions.isEmpty) {
      throw Exception('Generate Captions (Whisper) first so Offline AI can read your transcript.');
    }
    final safeTotal = math.max(totalSec, captions.last.endSec);

    // 1. Try True Local LLM (Qwen 2.5 3B GGUF) if installed!
    if (isLocalLlmReady) {
      final transcript = _buildCompactTranscriptForLlm(captions);
      final prompt = '''<|im_start|>system
You are an expert YouTube Podcast Producer. Return ONLY valid JSON with no markdown or extra text.
<|im_end|>
<|im_start|>user
Create 4 to 8 clean, engaging YouTube Chapters from this timestamped transcript (total ${safeTotal.toStringAsFixed(0)}s).
First chapter MUST start at 0.0. Keep titles short (2-5 words). Match the transcript language (Urdu or English).
Return ONLY JSON:
{"chapters":[{"time":0.0,"title":"Intro & Hook","note":"Brief topic summary"}]}

Transcript:
$transcript
<|im_end|>
<|im_start|>assistant
''';
      final raw = await _runLocalLlamaPrompt(prompt, onProgress: onProgress);
      if (raw != null && raw.isNotEmpty) {
        try {
          final a = raw.indexOf('{');
          final b = raw.lastIndexOf('}');
          if (a != -1 && b > a) {
            final parsed = jsonDecode(raw.substring(a, b + 1));
            final list = (parsed is Map ? parsed['chapters'] : parsed) as List?;
            if (list != null && list.isNotEmpty) {
              final chapters = <({double timeSec, String title, String note})>[];
              for (final item in list) {
                if (item is! Map) continue;
                final t = (item['time'] is num)
                    ? (item['time'] as num).toDouble()
                    : double.tryParse('${item['time']}') ?? -1.0;
                final title = (item['title'] ?? '').toString().trim();
                final note = (item['note'] ?? '').toString().trim();
                if (t >= 0.0 && t < safeTotal && title.isNotEmpty) {
                  chapters.add((timeSec: t, title: title, note: note));
                }
              }
              if (chapters.length >= 2) {
                chapters.sort((x, y) => x.timeSec.compareTo(y.timeSec));
                onProgress?.call('Local Qwen AI created ${chapters.length} chapters!', 1.0);
                return (chapters: chapters, usedLocalLlm: true);
              }
            }
          }
        } catch (_) {}
      }
    }

    // 2. Instant Zero-Download Offline Topic-Shift Chapter Engine!
    onProgress?.call('Analyzing topic shifts & pauses offline...', 0.55);
    final desiredCount = (safeTotal / 65.0).round().clamp(3, 8);
    final targetStep = safeTotal / desiredCount;
    final chapters = <({double timeSec, String title, String note})>[];

    String makeTitleFromIndex(int startIdx, int fallbackNum) {
      final words = <String>[];
      for (int k = startIdx; k < captions.length && words.length < 5; k++) {
        final parts = captions[k]
            .text
            .replaceAll('\n', ' ')
            .trim()
            .split(RegExp(r'\s+'))
            .where((w) => w.length > 1);
        for (final w in parts) {
          words.add(w);
          if (words.length >= 5) break;
        }
      }
      if (words.isEmpty) return 'Chapter $fallbackNum';
      return words.join(' ');
    }

    chapters.add((
      timeSec: 0.0,
      title: 'Intro • ${makeTitleFromIndex(0, 1)}',
      note: 'Opening segment',
    ));

    for (int ch = 1; ch < desiredCount; ch++) {
      final idealTime = ch * targetStep;
      // Pick the caption nearest idealTime that follows the longest natural pause!
      int bestIdx = -1;
      double bestScore = -1e9;
      for (int i = 1; i < captions.length; i++) {
        final dist = (captions[i].startSec - idealTime).abs();
        if (dist > targetStep * 0.45) continue;
        final pauseGap =
            (captions[i].startSec - captions[i - 1].endSec).clamp(0.0, 4.0);
        final prevEndPunct =
            RegExp(r'[\.\!\?؟۔]$').hasMatch(captions[i - 1].text.trim())
                ? 1.2
                : 0.0;
        final score = pauseGap * 2.0 + prevEndPunct - (dist / targetStep) * 1.5;
        if (score > bestScore) {
          bestScore = score;
          bestIdx = i;
        }
      }
      if (bestIdx != -1) {
        final t = captions[bestIdx].startSec;
        if (chapters.every((e) => (e.timeSec - t).abs() >= 6.0)) {
          chapters.add((
            timeSec: t,
            title: makeTitleFromIndex(bestIdx, ch + 1),
            note: 'Auto-detected topic transition',
          ));
        }
      }
    }

    onProgress?.call('Detected ${chapters.length} chapters offline!', 1.0);
    return (chapters: chapters, usedLocalLlm: false);
  }

  /// 1-Click Offline Viral Shorts / Reels Finder (30s–60s best hooks!)
  /// Uses Local Qwen 2.5 3B GGUF when downloaded, or instant offline Hook/Energy Scorer otherwise!
  static Future<List<OfflineViralClip>> findOfflineViralClips(
    List<CaptionItem> captions,
    double totalSec, {
    int maxClips = 5,
    double minClipSec = 22.0,
    double maxClipSec = 58.0,
    void Function(String status, double progress)? onProgress,
  }) async {
    if (captions.isEmpty) {
      throw Exception('Generate Captions (Whisper) first so Offline AI can find viral hooks.');
    }
    final safeTotal = math.max(totalSec, captions.last.endSec);

    // 1. Try True Local Qwen 2.5 3B LLM if installed
    if (isLocalLlmReady) {
      final transcript = _buildCompactTranscriptForLlm(captions);
      final prompt = '''<|im_start|>system
You are a viral YouTube Shorts & Instagram Reels editor. Return ONLY valid JSON.
<|im_end|>
<|im_start|>user
Find up to $maxClips high-retention viral short clips (${minClipSec.round()}s to ${maxClipSec.round()}s each) from this transcript (total ${safeTotal.toStringAsFixed(0)}s).
Pick moments with strong hooks, surprising advice, emotional stories, or punchy insights.
Return ONLY JSON:
{"clips":[{"title":"Punchy Hook Title","start":12.0,"end":48.0,"score":92,"reason":"Strong contrarian hook"}]}

Transcript:
$transcript
<|im_end|>
<|im_start|>assistant
''';
      final raw = await _runLocalLlamaPrompt(prompt, onProgress: onProgress);
      if (raw != null && raw.isNotEmpty) {
        try {
          final a = raw.indexOf('{');
          final b = raw.lastIndexOf('}');
          if (a != -1 && b > a) {
            final parsed = jsonDecode(raw.substring(a, b + 1));
            final list = (parsed is Map ? parsed['clips'] : parsed) as List?;
            if (list != null && list.isNotEmpty) {
              final results = <OfflineViralClip>[];
              for (final item in list) {
                if (item is! Map) continue;
                final s = (item['start'] is num)
                    ? (item['start'] as num).toDouble()
                    : double.tryParse('${item['start']}') ?? -1.0;
                final e = (item['end'] is num)
                    ? (item['end'] as num).toDouble()
                    : double.tryParse('${item['end']}') ?? -1.0;
                final sc = (item['score'] is num)
                    ? (item['score'] as num).round().clamp(60, 99)
                    : 86;
                final title = (item['title'] ?? 'Viral Short').toString().trim();
                final reason =
                    (item['reason'] ?? 'Local Qwen AI Hook').toString().trim();
                if (s >= 0.0 && e > s + 6.0 && s < safeTotal) {
                  results.add(OfflineViralClip(
                    title: title.isEmpty ? 'Viral Short' : title,
                    startSec: s.clamp(0.0, safeTotal),
                    endSec: e.clamp(s + 5.0, safeTotal),
                    hookScore: sc,
                    reason: reason,
                    usedLocalLlm: true,
                  ));
                }
              }
              if (results.isNotEmpty) {
                results.sort((x, y) => y.hookScore.compareTo(x.hookScore));
                onProgress?.call(
                    'Local Qwen AI found ${results.length} viral clip(s)!', 1.0);
                return results.take(maxClips).toList();
              }
            }
          }
        } catch (_) {}
      }
    }

    // 2. Instant Offline Viral Hook & Speech-Density Scorer (Works with Zero Downloads!)
    onProgress?.call('Scoring viral hooks, questions & speech energy offline...', 0.55);
    final hookRx = RegExp(
      r'(?:why|how|secret|mistake|never|always|truth|money|million|best|worst|stop|listen|important|tip|hack|kyun|kaise|raaz|ghalti|paisa|zaroori|کیوں|کیسے|راز|غلطی|پیسہ|ضروری|حقیقت|کبھی|ہمیشہ|\?|!)',
      caseSensitive: false,
      unicode: true,
    );

    final targetWindow =
        math.min(safeTotal, ((minClipSec + maxClipSec) * 0.5)).clamp(12.0, 55.0);
    final candidates = <OfflineViralClip>[];

    for (int i = 0; i < captions.length; i++) {
      final start = captions[i].startSec;
      final idealEnd = math.min(safeTotal, start + targetWindow);
      int endIdx = i;
      int wordCount = 0;
      int hookHits = 0;
      int questionHits = 0;
      final previewWords = <String>[];

      for (int j = i; j < captions.length; j++) {
        if (captions[j].endSec > idealEnd + 4.0 && j > i) break;
        endIdx = j;
        final txt = captions[j].text.trim();
        final ws = txt.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
        wordCount += ws.length;
        if (previewWords.length < 6) {
          previewWords.addAll(ws.take(6 - previewWords.length));
        }
        hookHits += hookRx.allMatches(txt).length;
        if (txt.contains('?') || txt.contains('؟')) questionHits++;
      }

      final end = captions[endIdx].endSec.clamp(start + 5.0, safeTotal);
      final dur = end - start;
      if (dur < math.min(10.0, safeTotal * 0.5)) continue;

      final wordsPerSec = wordCount / math.max(1.0, dur);
      final rawScore = 62.0 +
          math.min(18.0, hookHits * 4.2) +
          math.min(8.0, questionHits * 4.0) +
          math.min(10.0, (wordsPerSec - 1.2).clamp(0.0, 3.0) * 3.3);
      final score = rawScore.round().clamp(65, 97);

      final reasons = <String>[
        if (hookHits > 0) '$hookHits strong hook keyword(s)',
        if (questionHits > 0) 'Engaging question',
        if (wordsPerSec >= 2.2) 'High-energy fast delivery',
      ];
      if (reasons.isEmpty) reasons.add('Clean self-contained segment');

      candidates.add(OfflineViralClip(
        title: previewWords.isEmpty
            ? 'Short Clip ${candidates.length + 1}'
            : previewWords.join(' '),
        startSec: start,
        endSec: end,
        hookScore: score,
        reason: reasons.join(' • '),
        usedLocalLlm: false,
      ));
    }

    candidates.sort((a, b) => b.hookScore.compareTo(a.hookScore));
    final picked = <OfflineViralClip>[];
    for (final cand in candidates) {
      final overlaps = picked.any((p) =>
          math.min(p.endSec, cand.endSec) - math.max(p.startSec, cand.startSec) >
          cand.durationSec * 0.30);
      if (!overlaps) {
        picked.add(cand);
        if (picked.length >= maxClips) break;
      }
    }

    onProgress?.call('Found ${picked.length} high-retention clip(s)!', 1.0);
    return picked;
  }

  // ===========================================================================
  // FEATURE 3: DYNAMIC FACE-TRACKING AUTO-REFRAME 2.0 (Moving Crop 9:16 / 1:1!)
  // ===========================================================================
  static Future<({int width, int height, double durationSec, double fps})>
      _probeVideoMeta(String inputPath) async {
    int w = 1920, h = 1080;
    double dur = 0.0, fps = 30.0;
    try {
      final res = await Process.run(FFmpegService.ffmpegPath, ['-i', inputPath]);
      final err = res.stderr.toString();
      final dm = RegExp(r'Duration:\s(\d+):(\d+):(\d+\.\d+)').firstMatch(err);
      if (dm != null) {
        dur = double.parse(dm.group(1)!) * 3600 +
            double.parse(dm.group(2)!) * 60 +
            double.parse(dm.group(3)!);
      }
      final vm = RegExp(r'Video:.*?,\s*(\d{2,5})x(\d{2,5})').firstMatch(err);
      if (vm != null) {
        w = int.tryParse(vm.group(1)!) ?? 1920;
        h = int.tryParse(vm.group(2)!) ?? 1080;
        final isRot = RegExp(r'rotation of\s+-?(?:90|270)', caseSensitive: false)
            .hasMatch(err);
        if (isRot) {
          final tmp = w;
          w = h;
          h = tmp;
        }
      }
      final fm = RegExp(r'(\d+(?:\.\d+)?)\s*fps').firstMatch(err);
      if (fm != null) {
        final parsed = double.tryParse(fm.group(1)!);
        if (parsed != null && parsed >= 10 && parsed <= 120) fps = parsed;
      }
    } catch (_) {}
    return (
      width: ((w ~/ 2) * 2).clamp(64, 7680),
      height: ((h ~/ 2) * 2).clamp(64, 7680),
      durationSec: dur,
      fps: fps,
    );
  }

  static String _buildSmoothPiecewiseCropExpr(
    List<({double t, double px})> pts,
  ) {
    if (pts.isEmpty) return '0';
    if (pts.length == 1) return pts.first.px.toStringAsFixed(1);
    String expr = pts.last.px.toStringAsFixed(1);
    for (int i = pts.length - 2; i >= 0; i--) {
      final a = pts[i];
      final b = pts[i + 1];
      final dt = math.max(0.05, b.t - a.t);
      final t0 = a.t.toStringAsFixed(2);
      final t1 = b.t.toStringAsFixed(2);
      final p0 = a.px.toStringAsFixed(1);
      final dp = (b.px - a.px).toStringAsFixed(1);
      final seg = (b.px - a.px).abs() < 1.0
          ? p0
          : '($p0+($dp)*((t-$t0)/${dt.toStringAsFixed(2)}))';
      expr = 'if(lte(t,$t1),$seg,$expr)';
    }
    return 'if(lte(t,${pts.first.t.toStringAsFixed(2)}),${pts.first.px.toStringAsFixed(1)},$expr)';
  }

  /// Dynamically tracks speaker face/head position over time and renders a smooth
  /// moving-camera 9:16 Reels/Shorts or 1:1 Square crop (zero robotic jitter!)
  static Future<({String outputPath, int trackedKeyframes})>
      faceTrackAutoReframe(
    String inputPath, {
    String targetRatio = '9:16',
    int targetHeight = 1080,
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    FFmpegService.resetCancelFlag();
    final meta = await _probeVideoMeta(inputPath);
    if (meta.durationSec <= 0.2) {
      throw Exception('Video is too short for Face-Tracking Reframe.');
    }
    final canvas = FFmpegService.resolveTargetCanvas(targetHeight, targetRatio) ??
        (width: 1080, height: 1920);

    onProgress?.call('Face-Tracking AI: Scanning speaker position across video...', 0.08);

    // 1. Sample 1 FPS tiny 80x45 RGB stream in ONE single ultra-fast FFmpeg pipe!
    const int sw = 80;
    const int sh = 45;
    final double sampleFps = meta.durationSec <= 45.0
        ? 1.0
        : (45.0 / meta.durationSec).clamp(0.25, 1.0);

    final trackPoints = <({double t, double fx, double fy})>[];
    try {
      final res = await Process.run(
        FFmpegService.ffmpegPath,
        [
          '-v',
          'error',
          '-i',
          inputPath,
          '-vf',
          'fps=${sampleFps.toStringAsFixed(3)},scale=${sw}x$sh:flags=bilinear,format=rgb24',
          '-f',
          'rawvideo',
          'pipe:1',
        ],
        stdoutEncoding: null,
      ).timeout(const Duration(seconds: 45));

      if (res.exitCode == 0 && res.stdout is List<int>) {
        final bytes = res.stdout is Uint8List
            ? res.stdout as Uint8List
            : Uint8List.fromList(res.stdout as List<int>);
        final frameBytes = sw * sh * 3;
        final nFrames = bytes.length ~/ frameBytes;

        double smoothX = 0.50;
        double smoothY = 0.40;
        for (int f = 0; f < nFrames; f++) {
          final offBase = f * frameBytes;
          double sumX = 0.0, sumY = 0.0, totalW = 0.0;

          for (int y = 3; y < sh - 4; y++) {
            // Bias slightly toward upper 65% of frame where speaker faces sit
            final yBias = y < (sh * 0.65) ? 1.45 : 0.75;
            for (int x = 3; x < sw - 3; x++) {
              final off = offBase + (y * sw + x) * 3;
              final r = bytes[off];
              final g = bytes[off + 1];
              final b = bytes[off + 2];

              // YCbCr skin-tone detector (works accurately across South Asian & all skin tones!)
              final cb = 128.0 - 0.168736 * r - 0.331264 * g + 0.5 * b;
              final cr = 128.0 + 0.5 * r - 0.418688 * g - 0.081312 * b;
              final isSkin = (cb >= 77 && cb <= 127 && cr >= 133 && cr <= 173 && r > 65);

              // Local horizontal edge contrast (eyes/mouth/face contour)
              final lOff = offBase + (y * sw + (x - 1)) * 3;
              final rOff = offBase + (y * sw + (x + 1)) * 3;
              final edge = ((bytes[rOff] - bytes[lOff]).abs() +
                      (bytes[rOff + 1] - bytes[lOff + 1]).abs())
                  .toDouble();

              // Inter-frame motion boost (active moving speaker!)
              double motion = 0.0;
              if (f > 0) {
                final prevOff = (f - 1) * frameBytes + (y * sw + x) * 3;
                motion = ((r - bytes[prevOff]).abs() +
                        (g - bytes[prevOff + 1]).abs())
                    .toDouble();
              }

              final score =
                  ((isSkin ? 42.0 : 0.0) + edge * 0.45 + motion * 0.85) * yBias;
              if (score > 22.0) {
                sumX += (x / sw) * score;
                sumY += (y / sh) * score;
                totalW += score;
              }
            }
          }

          double rawX = totalW > 1.0 ? (sumX / totalW) : smoothX;
          double rawY = totalW > 1.0 ? (sumY / totalW) : smoothY;
          // Deadband + low-pass damping -> cinema gimbal smoothness!
          if ((rawX - smoothX).abs() < 0.045) rawX = smoothX;
          smoothX = (smoothX * 0.62 + rawX * 0.38).clamp(0.16, 0.84);
          smoothY = (smoothY * 0.72 + rawY * 0.28).clamp(0.18, 0.74);

          trackPoints.add((t: f / sampleFps, fx: smoothX, fy: smoothY));
        }
      }
    } catch (_) {}

    if (trackPoints.isEmpty) {
      trackPoints.add((t: 0.0, fx: 0.50, fy: 0.40));
    }

    // Subsample to <= 24 clean camera keyframes so FFmpeg crop expression stays fast & compact
    final List<({double t, double fx, double fy})> keyPts;
    if (trackPoints.length <= 24) {
      keyPts = trackPoints;
    } else {
      keyPts = [];
      final step = (trackPoints.length - 1) / 23.0;
      for (int i = 0; i < 24; i++) {
        keyPts.add(trackPoints[(i * step).round().clamp(0, trackPoints.length - 1)]);
      }
    }

    onProgress?.call(
      'Rendering Smooth Face-Tracked $targetRatio (${keyPts.length} keyframes)...',
      0.24,
    );

    final targetAspect = canvas.width / canvas.height;
    final srcAspect = meta.width / math.max(1, meta.height);
    int cropW, cropH;
    if (srcAspect > targetAspect) {
      cropH = meta.height;
      cropW = (((cropH * targetAspect).round()) ~/ 2) * 2;
    } else {
      cropW = meta.width;
      cropH = (((cropW / targetAspect).round()) ~/ 2) * 2;
    }
    cropW = cropW.clamp(32, meta.width);
    cropH = cropH.clamp(32, meta.height);
    final maxOffX = math.max(0, meta.width - cropW).toDouble();
    final maxOffY = math.max(0, meta.height - cropH).toDouble();

    final xPts = keyPts
        .map((pt) => (
              t: pt.t,
              px: ((meta.width * pt.fx) - (cropW / 2.0)).clamp(0.0, maxOffX),
            ))
        .toList();
    final yPts = keyPts
        .map((pt) => (
              t: pt.t,
              px: ((meta.height * pt.fy) - (cropH / 2.0)).clamp(0.0, maxOffY),
            ))
        .toList();

    final xExpr = _buildSmoothPiecewiseCropExpr(xPts);
    final yExpr = _buildSmoothPiecewiseCropExpr(yPts);

    final outDir = FFmpegService.customOutputDir ?? p.dirname(inputPath);
    final ratioTag = targetRatio.replaceAll(':', 'x');
    final outPath = FFmpegService.uniqueOutputPath(
      p.join(
        outDir,
        '${p.basenameWithoutExtension(inputPath)}_facetrack_$ratioTag.mp4',
      ),
    );

    final vf =
        "crop=$cropW:$cropH:'$xExpr':'$yExpr',"
        "scale=${canvas.width}:${canvas.height}:flags=lanczos,"
        "setsar=1,format=yuv420p";

    final proc = await Process.start(FFmpegService.ffmpegPath, [
      '-y',
      '-i',
      inputPath,
      '-vf',
      vf,
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '19',
      '-pix_fmt',
      'yuv420p',
      '-movflags',
      '+faststart',
      '-c:a',
      'copy',
      outPath,
    ]);
    _activeProcess = proc;
    final stdoutDrain = proc.stdout.drain<void>().catchError((_) {});
    final timeReg = RegExp(r'time=(\d+):(\d+):(\d+\.\d+)');
    final errBuf = StringBuffer();

    await for (final line in proc.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())) {
      if (_cancelRequested) {
        try {
          proc.kill(ProcessSignal.sigkill);
        } catch (_) {}
        throw Exception('Cancelled');
      }
      errBuf.writeln(line);
      final tm = timeReg.firstMatch(line);
      if (tm != null && meta.durationSec > 0) {
        final cur = double.parse(tm.group(1)!) * 3600 +
            double.parse(tm.group(2)!) * 60 +
            double.parse(tm.group(3)!);
        final frac = (cur / meta.durationSec).clamp(0.0, 0.99);
        onProgress?.call(
          'Face-Tracking Render (${(frac * 100).round()}%)...',
          0.24 + frac * 0.75,
        );
      }
    }
    final code = await proc.exitCode;
    await stdoutDrain;
    if (_activeProcess == proc) _activeProcess = null;
    if (_cancelRequested) throw Exception('Cancelled');
    if (code != 0) {
      throw Exception('Face-Track Reframe failed (exit $code).');
    }
    onProgress?.call('Face-Tracking Reframe Complete!', 1.0);
    return (outputPath: outPath, trackedKeyframes: keyPts.length);
  }

  // ===========================================================================
  // FEATURE 4: AUTO BEAT DETECTOR + MUSIC STEM SEPARATOR (100% OFFLINE!)
  // ===========================================================================
  /// Detects rhythmic music beats & estimates BPM from ANY audio/video file via
  /// FFmpeg PCM spectral-flux onset detection (100% offline, instant!).
  static Future<({double bpm, List<double> beatsSec})> detectAudioBeats(
    String mediaPath, {
    double sensitivity = 0.55,
    double maxSec = 300.0,
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    onProgress?.call('Analyzing audio rhythm & beat transients...', 0.18);

    const int sr = 4000;
    const int hop = 80; // 50 Hz (20ms resolution)
    const double stepSec = hop / sr;

    final res = await Process.run(
      FFmpegService.ffmpegPath,
      [
        '-v',
        'error',
        '-i',
        mediaPath,
        '-vn',
        '-t',
        maxSec.toStringAsFixed(1),
        '-ac',
        '1',
        '-ar',
        '$sr',
        '-f',
        's16le',
        'pipe:1',
      ],
      stdoutEncoding: null,
    ).timeout(const Duration(seconds: 30));

    if (res.exitCode != 0 || res.stdout is! List<int>) {
      throw Exception('Could not read audio track for beat detection.');
    }
    final rawBytes = res.stdout is Uint8List
        ? res.stdout as Uint8List
        : Uint8List.fromList(res.stdout as List<int>);
    final nSamples = rawBytes.length ~/ 2;
    if (nSamples < hop * 20) {
      throw Exception('Audio is too short for beat detection.');
    }

    onProgress?.call('Computing beat onset energy & BPM...', 0.62);
    final bd = ByteData.sublistView(rawBytes);
    final nFrames = nSamples ~/ hop;
    final energy = Float64List(nFrames);

    for (int f = 0; f < nFrames; f++) {
      double acc = 0.0;
      final base = f * hop;
      for (int j = 0; j < hop; j++) {
        final s = bd.getInt16((base + j) * 2, Endian.little) / 32768.0;
        acc += s * s;
      }
      energy[f] = math.sqrt(acc / hop);
    }

    // Half-wave rectified onset flux (sudden kick/snare energy jumps!)
    final flux = Float64List(nFrames);
    for (int f = 1; f < nFrames; f++) {
      final d = energy[f] - energy[f - 1];
      flux[f] = d > 0 ? d : 0.0;
    }

    // Adaptive local threshold + refractory period (min 0.28s between beats -> max ~210 BPM)
    const int localWin = 22; // ~0.44s
    final double mult = (2.15 - sensitivity.clamp(0.1, 0.95) * 0.95);
    final int minBeatGapFrames = 14; // 280ms

    final beats = <double>[];
    int lastBeatFrame = -minBeatGapFrames;

    for (int f = 2; f < nFrames - 2; f++) {
      if (f - lastBeatFrame < minBeatGapFrames) continue;
      if (flux[f] < flux[f - 1] || flux[f] < flux[f + 1]) continue;

      final lo = math.max(0, f - localWin);
      final hi = math.min(nFrames - 1, f + localWin);
      double localMean = 0.0;
      for (int k = lo; k <= hi; k++) {
        localMean += flux[k];
      }
      localMean /= (hi - lo + 1);

      if (flux[f] > math.max(0.015, localMean * mult)) {
        beats.add(double.parse((f * stepSec).toStringAsFixed(3)));
        lastBeatFrame = f;
      }
    }

    // Estimate median BPM from inter-beat intervals
    double bpm = 120.0;
    if (beats.length >= 4) {
      final intervals = <double>[];
      for (int i = 1; i < beats.length; i++) {
        final dt = beats[i] - beats[i - 1];
        if (dt >= 0.28 && dt <= 1.25) intervals.add(dt);
      }
      if (intervals.isNotEmpty) {
        intervals.sort();
        final med = intervals[intervals.length ~/ 2];
        bpm = (60.0 / med).clamp(60.0, 190.0);
      }
    }

    onProgress?.call(
      'Detected ${beats.length} beats (~${bpm.round()} BPM)!',
      1.0,
    );
    return (bpm: bpm, beatsSec: beats);
  }

  static bool get isNeuralStemReady => isModelInstalled('uvr_mdxnet_onnx');

  static const String _mdxRunnerScript = r'''
import sys, os, wave
import numpy as np
import onnxruntime as ort

def read_wav_stereo(path):
    with wave.open(path, 'rb') as wf:
        sr = wf.getframerate()
        nch = wf.getnchannels()
        sw = wf.getsampwidth()
        frames = wf.readframes(wf.getnframes())
    if sw == 2:
        data = np.frombuffer(frames, dtype=np.int16).astype(np.float32) / 32768.0
    elif sw == 4:
        data = np.frombuffer(frames, dtype=np.int32).astype(np.float32) / 2147483648.0
    else:
        raise RuntimeError(f"Unsupported sample width: {sw}")
    if nch == 1:
        data = np.stack([data, data], axis=0)
    else:
        data = data.reshape(-1, nch)[:, :2].T
    return data, sr

def write_wav_stereo(path, audio, sr):
    audio = np.clip(audio, -1.0, 1.0)
    pcm = (audio.T * 32767.0).astype(np.int16)
    with wave.open(path, 'wb') as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())

def run_mdx(model_path, in_wav, out_wav, mode):
    mix, sr = read_wav_stereo(in_wav)
    total_len = mix.shape[1]

    avail = ort.get_available_providers()
    providers = [p for p in ['DmlExecutionProvider', 'CUDAExecutionProvider', 'CPUExecutionProvider'] if p in avail]
    if not providers:
        providers = ['CPUExecutionProvider']
    sess = ort.InferenceSession(model_path, providers=providers)
    inp = sess.get_inputs()[0]
    inp_name = inp.name
    shape = inp.shape

    dim_f = int(shape[2]) if isinstance(shape[2], int) else 3072
    dim_t = int(shape[3]) if isinstance(shape[3], int) else 256
    n_fft = 6144 if dim_f >= 3000 else 4096
    hop = 1024
    pad = n_fft // 2
    chunk_size = hop * (dim_t - 1)
    compensate = 1.035

    window = np.hanning(n_fft + 1)[:-1].astype(np.float32)
    win_sq = window * window
    full_f = n_fft // 2 + 1

    # Overlap-add across full track with 50% step & raised-cosine fade for zero clicks
    step = chunk_size // 2
    fade_len = chunk_size // 4
    fade_win = np.ones(chunk_size, dtype=np.float32)
    ramp = 0.5 * (1.0 - np.cos(np.pi * np.linspace(0.0, 1.0, fade_len, dtype=np.float32)))
    fade_win[:fade_len] = ramp
    fade_win[-fade_len:] = ramp[::-1]

    # Pad track at start & end so boundaries get clean overlap coverage
    pad_edge = fade_len
    mix_padded = np.pad(mix, ((0, 0), (pad_edge, pad_edge + chunk_size)), mode='reflect')
    out_acc = np.zeros_like(mix_padded, dtype=np.float32)
    wt_acc = np.zeros(mix_padded.shape[1], dtype=np.float32)

    positions = list(range(0, total_len + pad_edge, step))
    if not positions:
        positions = [0]
    total_chunks = len(positions)
    frame_idx = np.arange(n_fft)[None, :] + (np.arange(dim_t) * hop)[:, None]

    for ci, pos in enumerate(positions):
        chunk = mix_padded[:, pos:pos + chunk_size]
        if chunk.shape[1] < chunk_size:
            chunk = np.pad(chunk, ((0, 0), (0, chunk_size - chunk.shape[1])), mode='constant')

        c_pad = np.pad(chunk, ((0, 0), (pad, pad)), mode='reflect')
        frames = c_pad[:, frame_idx] * window[None, None, :]
        spec = np.fft.rfft(frames, axis=-1)
        spec = np.transpose(spec, (0, 2, 1))[:, :dim_f, :]
        spec_in = np.stack([spec[0].real, spec[0].imag, spec[1].real, spec[1].imag], axis=0).astype(np.float32)[None, ...]

        spec_out = sess.run(None, {inp_name: spec_in})[0][0]
        c_out = np.zeros((2, full_f, dim_t), dtype=np.complex64)
        c_out[0, :dim_f, :] = spec_out[0] + 1j * spec_out[1]
        c_out[1, :dim_f, :] = spec_out[2] + 1j * spec_out[3]
        c_out = np.transpose(c_out, (0, 2, 1))
        rec_frames = np.fft.irfft(c_out, n=n_fft, axis=-1).astype(np.float32) * window[None, None, :]

        ola_len = (dim_t - 1) * hop + n_fft
        y = np.zeros((2, ola_len), dtype=np.float32)
        w_sum = np.zeros(ola_len, dtype=np.float32)
        for t in range(dim_t):
            st = t * hop
            y[:, st:st + n_fft] += rec_frames[:, t, :]
            w_sum[st:st + n_fft] += win_sq
        y /= np.maximum(w_sum, 1e-8)[None, :]
        est = y[:, pad:pad + chunk_size] * compensate

        out_acc[:, pos:pos + chunk_size] += est * fade_win[None, :]
        wt_acc[pos:pos + chunk_size] += fade_win
        print(f"PROGRESS:{(ci + 1) / total_chunks:.4f}", flush=True)

    inst = out_acc[:, pad_edge:pad_edge + total_len] / np.maximum(wt_acc[pad_edge:pad_edge + total_len], 1e-8)[None, :]
    if mode == 'vocals':
        result = mix - inst
    else:
        result = inst
    write_wav_stereo(out_wav, result, sr)
    print("DONE", flush=True)

if __name__ == '__main__':
    run_mdx(sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4])
''';

  /// Finds a working Python executable + ensures `onnxruntime` and `numpy` are ready
  /// inside an isolated local venv (`offline_ai_models/uvr_mdxnet/venv`) so UVR MDX-Net runs 100% offline!
  static Future<String?> _resolveMdxPython({
    void Function(String status, double progress)? onProgress,
  }) async {
    final spec = specById('uvr_mdxnet_onnx');
    if (spec == null) return null;
    final folder = _modelFolder(spec);
    final venvDir = Directory(p.join(folder.path, 'venv'));
    final venvPy = File(Platform.isWindows
        ? p.join(venvDir.path, 'Scripts', 'python.exe')
        : p.join(venvDir.path, 'bin', 'python'));

    Future<bool> hasDeps(String pyExe, List<String> prefixArgs) async {
      try {
        final r = await Process.run(
          pyExe,
          [...prefixArgs, '-c', 'import onnxruntime, numpy'],
        ).timeout(const Duration(seconds: 12));
        return r.exitCode == 0;
      } catch (_) {
        return false;
      }
    }

    // 1. Fast path: local isolated venv already ready!
    if (venvPy.existsSync() && await hasDeps(venvPy.path, const [])) {
      return venvPy.path;
    }

    // 2. Check system Python (python / py -3 / python3)
    String? sysPy;
    for (final cand in const ['python', 'python3']) {
      try {
        final r = await Process.run(cand, ['--version'])
            .timeout(const Duration(seconds: 6));
        if (r.exitCode == 0) {
          sysPy = cand;
          break;
        }
      } catch (_) {}
    }
    if (sysPy == null) return null;

    // If system Python already has onnxruntime + numpy, use it directly with ZERO setup!
    if (await hasDeps(sysPy, const [])) {
      return sysPy;
    }

    // 3. One-time automatic isolated venv bootstrap (installs lightweight onnxruntime + numpy ~25 MB)
    try {
      onProgress?.call(
        'One-time Neural Engine setup (installing onnxruntime + numpy)...',
        0.10,
      );
      if (!venvPy.existsSync()) {
        final mkVenv = await Process.run(sysPy, ['-m', 'venv', venvDir.path])
            .timeout(const Duration(seconds: 60));
        if (mkVenv.exitCode != 0 || !venvPy.existsSync()) {
          return null;
        }
      }
      if (_cancelRequested) throw Exception('Cancelled');
      onProgress?.call(
        'Installing ONNX Runtime & NumPy (one-time ~25 MB)...',
        0.18,
      );
      final pipProc = await Process.start(venvPy.path, [
        '-m',
        'pip',
        'install',
        '--quiet',
        '--disable-pip-version-check',
        'numpy',
        'onnxruntime',
      ]);
      _activeProcess = pipProc;
      final outDrain = pipProc.stdout.drain<void>().catchError((_) {});
      final errDrain = pipProc.stderr.drain<void>().catchError((_) {});
      final pipCode = await pipProc.exitCode;
      await outDrain;
      await errDrain;
      if (_activeProcess == pipProc) _activeProcess = null;
      if (_cancelRequested) throw Exception('Cancelled');
      if (pipCode == 0 && await hasDeps(venvPy.path, const [])) {
        return venvPy.path;
      }
    } catch (e) {
      if (_cancelRequested) rethrow;
    }
    return null;
  }

  /// Offline Neural Music / Vocal Stem Separator:
  /// - stemMode == 'vocals' -> Removes Music, Keeps Clean Vocals Only!
  /// - stemMode == 'instrumental' -> Removes Vocals, Keeps Music Only!
  /// Uses On-Demand UVR MDX-Net Neural ONNX AI (~55 MB) when downloaded,
  /// with instant automatic FFmpeg Mid/Side DSP fallback!
  static Future<({String outputPath, String engineUsed})> separateMusicStem(
    String mediaPath, {
    required String stemMode, // 'vocals' or 'instrumental'
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    final isVocals = stemMode == 'vocals';
    final outDir = FFmpegService.customOutputDir ?? p.dirname(mediaPath);
    final base = p.basenameWithoutExtension(mediaPath);
    final suffix = isVocals ? '_vocals_only' : '_music_only';
    final outPath = FFmpegService.uniqueOutputPath(
      p.join(outDir, '$base$suffix.wav'),
    );

    final mdxModelPath = resolveInstalledPath('uvr_mdxnet_onnx');
    String? fallbackNote;

    // 1. TRUE NEURAL UVR MDX-NET ONNX SEPARATION (Studio-Grade Quality!)
    if (mdxModelPath != null && File(mdxModelPath).existsSync()) {
      final pyExe = await _resolveMdxPython(onProgress: onProgress);
      if (pyExe != null) {
        final workDir = await Directory.systemTemp.createTemp('ff_mdx_stem_');
        final inWav = p.join(workDir.path, 'input_44k.wav');
        final scriptFile = File(p.join(workDir.path, 'mdx_separate.py'));
        try {
          onProgress?.call(
            isVocals
                ? 'UVR MDX-Net AI (1/2): Preparing 44.1kHz stereo audio...'
                : 'UVR MDX-Net AI (1/2): Preparing 44.1kHz stereo audio...',
            0.22,
          );
          final prepProc = await Process.start(FFmpegService.ffmpegPath, [
            '-y',
            '-i',
            mediaPath,
            '-vn',
            '-ac',
            '2',
            '-ar',
            '44100',
            '-c:a',
            'pcm_s16le',
            inWav,
          ]);
          _activeProcess = prepProc;
          await prepProc.stdout.drain<void>().catchError((_) {});
          await prepProc.stderr.drain<void>().catchError((_) {});
          final prepCode = await prepProc.exitCode;
          if (_activeProcess == prepProc) _activeProcess = null;
          if (_cancelRequested) throw Exception('Cancelled');
          if (prepCode == 0 && File(inWav).existsSync()) {
            await scriptFile.writeAsString(_mdxRunnerScript, encoding: utf8);
            onProgress?.call(
              isVocals
                  ? 'UVR MDX-Net Neural AI: Removing Music (Extracting Vocals)...'
                  : 'UVR MDX-Net Neural AI: Removing Vocals (Extracting Music)...',
              0.28,
            );
            final aiProc = await Process.start(pyExe, [
              scriptFile.path,
              mdxModelPath,
              inWav,
              outPath,
              isVocals ? 'vocals' : 'instrumental',
            ]);
            _activeProcess = aiProc;
            final errDrain = aiProc.stderr.drain<void>().catchError((_) {});
            await for (final line in aiProc.stdout
                .transform(const Utf8Decoder(allowMalformed: true))
                .transform(const LineSplitter())) {
              if (_cancelRequested) {
                try {
                  aiProc.kill(ProcessSignal.sigkill);
                } catch (_) {}
                throw Exception('Cancelled');
              }
              if (line.startsWith('PROGRESS:')) {
                final frac = double.tryParse(line.substring(9).trim()) ?? 0.0;
                onProgress?.call(
                  isVocals
                      ? 'UVR MDX-Net AI: Separating Vocals (${(frac * 100).round()}%)...'
                      : 'UVR MDX-Net AI: Separating Music (${(frac * 100).round()}%)...',
                  0.28 + frac.clamp(0.0, 1.0) * 0.70,
                );
              }
            }
            final aiCode = await aiProc.exitCode;
            await errDrain;
            if (_activeProcess == aiProc) _activeProcess = null;
            if (_cancelRequested) throw Exception('Cancelled');
            if (aiCode == 0 &&
                File(outPath).existsSync() &&
                File(outPath).lengthSync() > 1024) {
              onProgress?.call(
                'UVR MDX-Net AI Ready: ${p.basename(outPath)}',
                1.0,
              );
              return (
                outputPath: outPath,
                engineUsed: 'UVR MDX-Net Neural AI',
              );
            }
          }
        } catch (e) {
          if (_cancelRequested) rethrow;
          fallbackNote = 'DSP Fallback';
        } finally {
          try {
            if (workDir.existsSync()) workDir.deleteSync(recursive: true);
          } catch (_) {}
        }
      } else {
        fallbackNote = 'DSP (Install Python for Neural ONNX)';
      }
    }

    // 2. INSTANT ZERO-DOWNLOAD FALLBACK (Offline FFmpeg Mid/Side + Speech-Band DSP)
    onProgress?.call(
      isVocals
          ? 'Extracting Vocals stem offline (Fast DSP)...'
          : 'Extracting Music / Instrumental stem offline (Fast DSP)...',
      0.30,
    );

    final af = isVocals
        ? 'pan=mono|c0=0.5*c0+0.5*c1,highpass=f=140,lowpass=f=4800,'
            'equalizer=f=2200:t=q:w=1.2:g=4.0,compand=attacks=0.02:decays=0.25:points=-80/-80|-38/-45|-18/-12|0/-2'
        : 'stereotools=mode=lr>lr:mlev=0.04:slev=1.20:softclip=1,highpass=f=35';

    final proc = await Process.start(FFmpegService.ffmpegPath, [
      '-y',
      '-i',
      mediaPath,
      '-vn',
      '-af',
      af,
      '-c:a',
      'pcm_s16le',
      '-ar',
      '44100',
      outPath,
    ]);
    _activeProcess = proc;
    final stdoutDrain = proc.stdout.drain<void>().catchError((_) {});
    final stderrDrain = proc.stderr.drain<void>().catchError((_) {});
    final code = await proc.exitCode;
    await stdoutDrain;
    await stderrDrain;
    if (_activeProcess == proc) _activeProcess = null;
    if (_cancelRequested) throw Exception('Cancelled');
    if (code != 0 || !File(outPath).existsSync()) {
      throw Exception('Stem separation failed (exit $code).');
    }

    final engineLabel = fallbackNote ?? 'Offline Mid/Side DSP';
    onProgress?.call('Stem ready ($engineLabel): ${p.basename(outPath)}', 1.0);
    return (outputPath: outPath, engineUsed: engineLabel);
  }

  /// Replaces a video's audio track with the separated stem (Vocals Only OR Music Only)
  /// using lossless `-c:v copy` (instant muxing, zero video quality loss!)
  static Future<String> muxStemIntoVideo(
    String videoPath,
    String stemWavPath, {
    required String suffixTag, // 'no_music' or 'no_vocals'
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    final outDir = FFmpegService.customOutputDir ?? p.dirname(videoPath);
    final base = p.basenameWithoutExtension(videoPath);
    final outPath = FFmpegService.uniqueOutputPath(
      p.join(outDir, '${base}_$suffixTag.mp4'),
    );
    onProgress?.call('Applying separated audio stem to video...', 0.92);

    final proc = await Process.start(FFmpegService.ffmpegPath, [
      '-y',
      '-i',
      videoPath,
      '-i',
      stemWavPath,
      '-map',
      '0:v:0',
      '-map',
      '1:a:0',
      '-c:v',
      'copy',
      '-c:a',
      'aac',
      '-b:a',
      '192k',
      '-shortest',
      '-movflags',
      '+faststart',
      outPath,
    ]);
    _activeProcess = proc;
    await proc.stdout.drain<void>().catchError((_) {});
    await proc.stderr.drain<void>().catchError((_) {});
    final code = await proc.exitCode;
    if (_activeProcess == proc) _activeProcess = null;
    if (_cancelRequested) throw Exception('Cancelled');
    if (code != 0 || !File(outPath).existsSync()) {
      throw Exception('Could not apply stem audio to video (exit $code).');
    }
    onProgress?.call('Video Ready: ${p.basename(outPath)}', 1.0);
    return outPath;
  }

  /// 1-Click Remove Audio Only (Silent Video — Lossless Instant Stream Copy!)
  static Future<String> stripAudioFromVideo(
    String videoPath, {
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    onProgress?.call('Removing audio track (Lossless Video Copy)...', 0.35);
    final out = await FFmpegService.removeAudio(
      videoPath,
      onProgress: (v) => onProgress?.call(
        'Removing audio (${(v * 100).round()}%)...',
        0.35 + v * 0.65,
      ),
    );
    onProgress?.call('Audio Removed: ${p.basename(out)}', 1.0);
    return out;
  }

  /// 1-Click Remove Video Only (Extracts Clean Standalone Audio Track!)
  static Future<String> stripVideoKeepAudio(
    String videoPath, {
    String format = 'wav',
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    onProgress?.call('Removing video & extracting standalone audio...', 0.35);
    final out = await FFmpegService.extractAudio(
      videoPath,
      format: format,
      onProgress: (v) => onProgress?.call(
        'Extracting audio (${(v * 100).round()}%)...',
        0.35 + v * 0.65,
      ),
    );
    onProgress?.call('Video Removed (Audio Ready): ${p.basename(out)}', 1.0);
    return out;
  }

  // ===========================================================================
  // FEATURE 5: OFFLINE AI VIDEO UPSCALER (Real-ESRGAN Vulkan 2x/4x + Fast CPU Mode + Auto-Fallback)
  // ===========================================================================
  static Future<({String outputPath, String engineUsed})> upscaleVideoOffline(
    String inputPath, {
    int scaleFactor = 2, // 2 or 4
    bool useRealEsrganIfInstalled = true,
    bool autoFallbackToCpu = true,
    void Function(String status, double progress)? onProgress,
  }) async {
    resetCancelFlag();
    final meta = await _probeVideoMeta(inputPath);
    final safeScale = scaleFactor == 4 ? 4 : 2;
    final targetW = ((meta.width * safeScale) ~/ 2 * 2).clamp(128, 3840);
    final targetH = ((meta.height * safeScale) ~/ 2 * 2).clamp(128, 2160);
    final outDir = FFmpegService.customOutputDir ?? p.dirname(inputPath);
    final base = p.basenameWithoutExtension(inputPath);
    final esrganExe = useRealEsrganIfInstalled
        ? resolveInstalledPath('realesrgan_vulkan')
        : null;

    bool fellBackFromVulkan = false;

    // 1. TRUE NEURAL REAL-ESRGAN NCNN-VULKAN GPU UPSCALING (with Automatic CPU Fallback!)
    if (esrganExe != null && File(esrganExe).existsSync()) {
      final outPath = FFmpegService.uniqueOutputPath(
        p.join(outDir, '${base}_esrgan_${safeScale}x.mp4'),
      );
      final workDir = await Directory.systemTemp.createTemp('ff_esrgan_');
      final inFramesDir = Directory(p.join(workDir.path, 'in_frames'))
        ..createSync();
      final outFramesDir = Directory(p.join(workDir.path, 'out_frames'))
        ..createSync();

      try {
        onProgress?.call(
          'Real-ESRGAN AI (1/3): Extracting video frames...',
          0.08,
        );
        final extractProc = await Process.start(FFmpegService.ffmpegPath, [
          '-y',
          '-i',
          inputPath,
          '-qscale:v',
          '2',
          p.join(inFramesDir.path, 'frame_%06d.png'),
        ]);
        _activeProcess = extractProc;
        await extractProc.stdout.drain<void>().catchError((_) {});
        await extractProc.stderr.drain<void>().catchError((_) {});
        final extCode = await extractProc.exitCode;
        if (_activeProcess == extractProc) _activeProcess = null;
        if (_cancelRequested) throw Exception('Cancelled');
        if (extCode != 0) {
          throw Exception('Failed to extract frames for Real-ESRGAN.');
        }

        final totalFrames = inFramesDir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.png'))
            .length;
        if (totalFrames == 0) {
          throw Exception('No frames extracted from video.');
        }

        // Prefer fast animevideov3 model if present in Real-ESRGAN models folder, else x4plus
        final modelsDir = Directory(p.join(p.dirname(esrganExe), 'models'));
        String modelArg = 'realesr-animevideov3';
        if (modelsDir.existsSync()) {
          final hasFast = File(
            p.join(modelsDir.path, 'realesr-animevideov3-x$safeScale.param'),
          ).existsSync();
          if (!hasFast) {
            modelArg = 'realesrgan-x4plus';
          }
        }

        onProgress?.call(
          'Real-ESRGAN Vulkan GPU (2/3): AI Upscaling $totalFrames frames (${safeScale}x)...',
          0.18,
        );

        final esrProc = await Process.start(
          esrganExe,
          [
            '-i',
            inFramesDir.path,
            '-o',
            outFramesDir.path,
            '-n',
            modelArg,
            '-s',
            '$safeScale',
            '-f',
            'png',
          ],
          workingDirectory: p.dirname(esrganExe),
        );
        _activeProcess = esrProc;
        final esrOutDrain = esrProc.stdout.drain<void>().catchError((_) {});
        final esrErrBuf = StringBuffer();
        final esrErrSub = esrProc.stderr
            .transform(const Utf8Decoder(allowMalformed: true))
            .listen((chunk) => esrErrBuf.write(chunk));

        // Poll upscaled frame count for real-time progress bar!
        final pollTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
          if (_cancelRequested || !outFramesDir.existsSync()) return;
          try {
            final done = outFramesDir
                .listSync()
                .whereType<File>()
                .where((f) => f.path.endsWith('.png'))
                .length;
            final frac = (done / math.max(1, totalFrames)).clamp(0.0, 0.99);
            onProgress?.call(
              'Real-ESRGAN Vulkan GPU: $done / $totalFrames frames (${(frac * 100).round()}%)',
              0.18 + frac * 0.68,
            );
          } catch (_) {}
        });

        final esrCode = await esrProc.exitCode;
        pollTimer.cancel();
        await esrOutDrain;
        await esrErrSub.cancel();
        if (_activeProcess == esrProc) _activeProcess = null;
        if (_cancelRequested) throw Exception('Cancelled');

        final producedFrames = outFramesDir.existsSync()
            ? outFramesDir
                .listSync()
                .whereType<File>()
                .where((f) => f.path.endsWith('.png'))
                .length
            : 0;
        if (esrCode != 0 || producedFrames == 0) {
          final errHint = esrErrBuf.toString().trim();
          final lastLine = errHint.isNotEmpty ? errHint.split('\n').last : '';
          throw Exception(
            'Vulkan GPU error (code $esrCode${lastLine.isNotEmpty ? ": $lastLine" : ""}).',
          );
        }

        onProgress?.call(
          'Real-ESRGAN AI (3/3): Encoding final upscaled MP4 with audio...',
          0.88,
        );

        final encodeProc = await Process.start(FFmpegService.ffmpegPath, [
          '-y',
          '-framerate',
          meta.fps.toStringAsFixed(2),
          '-i',
          p.join(outFramesDir.path, 'frame_%06d.png'),
          '-i',
          inputPath,
          '-map',
          '0:v:0',
          '-map',
          '1:a?',
          '-vf',
          'scale=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p',
          '-c:v',
          'libx264',
          '-preset',
          'veryfast',
          '-crf',
          '18',
          '-pix_fmt',
          'yuv420p',
          '-movflags',
          '+faststart',
          '-c:a',
          'copy',
          outPath,
        ]);
        _activeProcess = encodeProc;
        await encodeProc.stdout.drain<void>().catchError((_) {});
        await encodeProc.stderr.drain<void>().catchError((_) {});
        final encCode = await encodeProc.exitCode;
        if (_activeProcess == encodeProc) _activeProcess = null;
        if (_cancelRequested) throw Exception('Cancelled');
        if (encCode != 0) {
          throw Exception('Failed to encode Real-ESRGAN output video.');
        }

        onProgress?.call('Real-ESRGAN ${safeScale}x AI Upscale Complete!', 1.0);
        return (outputPath: outPath, engineUsed: 'Real-ESRGAN Vulkan GPU');
      } catch (e) {
        if (_cancelRequested || !autoFallbackToCpu) rethrow;
        fellBackFromVulkan = true;
        onProgress?.call(
          'Vulkan GPU unavailable — auto-switching to Fast CPU Enhancer...',
          0.12,
        );
      } finally {
        try {
          if (workDir.existsSync()) workDir.deleteSync(recursive: true);
        } catch (_) {}
      }
    }

    // 2. FAST CPU ENHANCER (Runs smoothly on ANY Intel/AMD CPU — ideal for long videos & non-Vulkan PCs!)
    final outPath = FFmpegService.uniqueOutputPath(
      p.join(outDir, '${base}_enhanced_${targetH}p.mp4'),
    );
    onProgress?.call(
      fellBackFromVulkan
          ? 'Auto-Fallback: Fast CPU Enhancing to ${targetW}x$targetH...'
          : 'Fast CPU Enhancing to ${targetW}x$targetH (Denoise + Lanczos + Sharpness)...',
      0.12,
    );

    final proc = await Process.start(FFmpegService.ffmpegPath, [
      '-y',
      '-i',
      inputPath,
      '-vf',
      'hqdn3d=1.2:1.2:3:3,scale=$targetW:$targetH:flags=lanczos,unsharp=5:5:0.85:5:5:0.0,eq=contrast=1.03:saturation=1.05,format=yuv420p',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-threads',
      '0',
      '-crf',
      '18',
      '-pix_fmt',
      'yuv420p',
      '-movflags',
      '+faststart',
      '-c:a',
      'copy',
      outPath,
    ]);
    _activeProcess = proc;
    final stdoutDrain = proc.stdout.drain<void>().catchError((_) {});
    final timeReg = RegExp(r'time=(\d+):(\d+):(\d+\.\d+)');
    await for (final line in proc.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())) {
      if (_cancelRequested) {
        try {
          proc.kill(ProcessSignal.sigkill);
        } catch (_) {}
        throw Exception('Cancelled');
      }
      final tm = timeReg.firstMatch(line);
      if (tm != null && meta.durationSec > 0) {
        final cur = double.parse(tm.group(1)!) * 3600 +
            double.parse(tm.group(2)!) * 60 +
            double.parse(tm.group(3)!);
        final frac = (cur / meta.durationSec).clamp(0.0, 0.99);
        onProgress?.call(
          'Fast CPU Enhancer (${(frac * 100).round()}%)...',
          0.12 + frac * 0.87,
        );
      }
    }
    final code = await proc.exitCode;
    await stdoutDrain;
    if (_activeProcess == proc) _activeProcess = null;
    if (_cancelRequested) throw Exception('Cancelled');
    if (code != 0) {
      throw Exception('Fast CPU Enhancer failed (exit $code).');
    }
    final label = fellBackFromVulkan
        ? 'Fast CPU Enhancer (Auto-Fallback)'
        : 'Fast CPU Enhancer';
    onProgress?.call('Enhanced to ${targetW}x$targetH ($label)!', 1.0);
    return (outputPath: outPath, engineUsed: label);
  }
}
