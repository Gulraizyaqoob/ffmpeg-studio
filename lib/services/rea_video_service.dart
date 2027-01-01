import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../data/motion_text_presets.dart';
import '../models/style_blueprint.dart';
import 'ai_tools_service.dart';
import 'ffmpeg_service.dart';
import 'style_blueprint_storage.dart';

/// Thrown when the user cancels an in-progress REA analysis.
class ReaVideoCancelledException implements Exception {
  const ReaVideoCancelledException([this.message = 'Cancelled by user.']);
  final String message;

  @override
  String toString() => message;
}

/// Optional refinement returned by a vision model (e.g. free OpenRouter vision).
class ReaVisionAdjustment {
  final String? preferredPosition;
  final double? suggestedFontScale;

  const ReaVisionAdjustment({this.preferredPosition, this.suggestedFontScale});
}

/// Optional hook: receives 3 keyframe JPEG paths + heuristic draft and may
/// return refined caption position / font scale. Any error falls back safely.
typedef ReaVisionRefiner = Future<ReaVisionAdjustment?> Function({
  required List<String> keyframePaths,
  required StyleBlueprint draft,
});

class _ProcResult {
  final int exitCode;
  final String stdout;
  final Uint8List stdoutBytes;
  final String stderr;

  const _ProcResult({
    required this.exitCode,
    required this.stdout,
    required this.stdoutBytes,
    required this.stderr,
  });
}

class _VideoProbe {
  final double duration;
  final int width;
  final int height;
  final double fps;
  final bool hasAudio;

  const _VideoProbe({
    required this.duration,
    required this.width,
    required this.height,
    required this.fps,
    required this.hasAudio,
  });
}

class _ReferenceMetadata {
  final String? title;
  final double? duration;

  const _ReferenceMetadata({this.title, this.duration});
}

class _ProxyDownload {
  final String proxyPath;
  final List<File> subtitleFiles;

  const _ProxyDownload({required this.proxyPath, required this.subtitleFiles});
}

class _SubtitleCue {
  final double startSec;
  final double endSec;
  final String text;

  const _SubtitleCue({
    required this.startSec,
    required this.endSec,
    required this.text,
  });
}

/// REA Video (Reference Video Reverse-Engineer) — 100% local FFmpeg + yt-dlp analysis.
///
/// Downloads a lightweight <=480p proxy + auto subtitles + metadata into a unique
/// temp folder, extracts pacing/audio/visual/text-style metrics with FFmpeg, saves
/// a reusable [StyleBlueprint] locally, and ALWAYS deletes the temp proxy folder.
class ReaVideoService {
  bool _cancelRequested = false;
  Process? _activeProcess;

  bool get isCancelled => _cancelRequested;

  static String get ffprobePath {
    final name = Platform.isWindows ? 'ffprobe.exe' : 'ffprobe';
    final candidates = <String>[
      p.join(p.dirname(Platform.resolvedExecutable), name),
    ];
    final ffmpegExe = FFmpegService.ffmpegPath;
    if (p.isAbsolute(ffmpegExe)) {
      candidates.add(p.join(p.dirname(ffmpegExe), name));
    }
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) return candidate;
    }
    return 'ffprobe';
  }

  /// Kills any running yt-dlp / FFmpeg child process and flags cancellation.
  void cancel() {
    _cancelRequested = true;
    final proc = _activeProcess;
    _activeProcess = null;
    if (proc != null) _killProcess(proc);
  }

  /// Downloads a proxy, reverse-engineers it, saves the Style Blueprint and
  /// removes all temporary files (always, in `finally`).
  Future<StyleBlueprint> analyzeAndSave({
    required String url,
    String? styleName,
    void Function(double percent, String stage)? onProgress,
    ReaVisionRefiner? visionRefiner,
  }) async {
    _cancelRequested = false;
    final cleanUrl = url.trim();
    if (cleanUrl.isEmpty) {
      throw ArgumentError('Reference video URL is empty.');
    }

    _emit(onProgress, 0, 'Preparing temporary folder...');
    Directory? workDir;
    try {
      workDir = await Directory.systemTemp.createTemp('ff_rea_');
      _emit(onProgress, 1, 'Downloading lightweight proxy (max 480p)...');
      final download = await _downloadProxy(
        cleanUrl,
        workDir,
        onProgress: onProgress,
      );
      _throwIfCancelled();

      _emit(onProgress, 37, 'Reading video metadata...');
      final meta = await _readMetadata(workDir);
      final probe = await _probeVideo(download.proxyPath);
      final duration = probe.duration > 0.2
          ? probe.duration
          : (meta.duration ?? 0.0);
      if (!duration.isFinite || duration <= 0.2) {
        throw Exception('Could not determine reference video duration.');
      }
      _throwIfCancelled();

      _emit(onProgress, 43, 'Detecting scene cuts & pacing (FFmpeg)...');
      final pacing = await _analyzePacing(download.proxyPath, duration);
      _throwIfCancelled();

      _emit(onProgress, 57, 'Analyzing loudness, silence, speech & energy spikes...');
      final audio = await _analyzeAudio(
        download.proxyPath,
        duration,
        fallbackCutPoints: pacing.normalizedCutPoints,
      );
      _throwIfCancelled();

      _emit(onProgress, 72, 'Sampling keyframes for brightness, colors & motion...');
      final visual = await _analyzeVisuals(download.proxyPath, duration, probe);
      _throwIfCancelled();

      _emit(onProgress, 82, 'Parsing subtitle cues (VTT)...');
      final textStyle = _analyzeSubtitles(
        download.subtitleFiles,
        duration: duration,
        aspectRatio: visual.aspectRatio,
        pacing: pacing,
      );
      _throwIfCancelled();

      final now = DateTime.now();
      final rawName = (styleName ?? '').trim().isNotEmpty
          ? styleName!.trim()
          : ((meta.title ?? '').trim().isNotEmpty
              ? meta.title!.trim()
              : 'Style ${now.toIso8601String().substring(0, 16).replaceAll('T', ' ')}');
      final id = 'style_${now.microsecondsSinceEpoch}';
      var blueprint = StyleBlueprint(
        id: id,
        name: _truncateName(rawName),
        sourceUrl: cleanUrl,
        createdAt: now,
        durationSec: duration,
        pacing: pacing,
        visual: visual,
        textStyle: textStyle,
        audio: audio,
      );

      // Optional vision refinement — strictly optional, falls back on failure.
      if (visionRefiner != null) {
        _emit(onProgress, 88, 'Refining caption placement (optional vision)...');
        try {
          final keyframes = await _extractVisionKeyframes(
            download.proxyPath,
            duration,
            workDir,
          );
          if (keyframes.isNotEmpty) {
            final adj = await visionRefiner(
              keyframePaths: keyframes,
              draft: blueprint,
            ).timeout(const Duration(seconds: 35));
            if (adj != null) {
              final posRaw = adj.preferredPosition?.trim().toLowerCase();
              final safePos = (posRaw == 'bottom' || posRaw == 'center' || posRaw == 'top')
                  ? posRaw
                  : blueprint.textStyle.preferredPosition;
              final rawScale = adj.suggestedFontScale;
              final safeScale = (rawScale != null && rawScale.isFinite)
                  ? rawScale.clamp(0.75, 1.5).toDouble()
                  : blueprint.textStyle.suggestedFontScale;
              blueprint = blueprint.copyWith(
                textStyle: blueprint.textStyle.copyWith(
                  preferredPosition: safePos,
                  suggestedFontScale: safeScale,
                ),
              );
            }
          }
        } catch (_) {
          // Silent fallback to heuristic values.
        }
        _throwIfCancelled();
      }

      _emit(onProgress, 95, 'Saving Style Blueprint to Saved Styles Library...');
      final saved = await StyleBlueprintStorage.save(blueprint);
      _emit(onProgress, 100, 'Style saved: ${saved.name}');
      return saved;
    } finally {
      _activeProcess = null;
      if (workDir != null) {
        try {
          if (await workDir.exists()) await workDir.delete(recursive: true);
        } catch (_) {
          // Best-effort cleanup of temp proxy folder.
        }
      }
    }
  }

  // ---------------------------------------------------------------------------
  // 1. yt-dlp proxy + subtitles + metadata download
  // ---------------------------------------------------------------------------

  Future<_ProxyDownload> _downloadProxy(
    String url,
    Directory workDir, {
    void Function(double percent, String stage)? onProgress,
  }) async {
    final ytDlp = AiToolsService.ytDlpPath;
    final ffmpegExe = FFmpegService.ffmpegPath;
    final outTemplate = p.join(workDir.path, 'proxy.%(ext)s');
    final args = <String>[
      '-f',
      'bv*[height<=480][ext=mp4]+ba[ext=m4a]/b[height<=480][ext=mp4]/b',
      '--merge-output-format',
      'mp4',
      '--write-auto-subs',
      '--sub-langs',
      'en,ur,hi',
      '--sub-format',
      'vtt',
      '--skip-unavailable-fragments',
      '--write-info-json',
      '--no-playlist',
      '--no-quiet',
      '--progress',
      '--newline',
      '--no-color',
      '--force-overwrites',
      '--progress-template',
      'download:FFPROG:%(progress.downloaded_bytes)s|%(progress.total_bytes)s|%(progress.total_bytes_estimate)s|%(progress._percent_str)s',
      if (File(ffmpegExe).existsSync()) ...[
        '--ffmpeg-location',
        p.dirname(ffmpegExe),
      ],
      '-o',
      outTemplate,
      url,
    ];

    Process proc;
    try {
      proc = await Process.start(
        ytDlp,
        args,
        environment: {
          'PYTHONUNBUFFERED': '1',
          'PYTHONIOENCODING': 'utf-8',
        },
      );
    } on ProcessException catch (e) {
      throw Exception(
        'yt-dlp could not be started (${e.message}). Make sure yt-dlp.exe is next to the app or on PATH.',
      );
    }

    _activeProcess = proc;
    final ansiRx = RegExp(r'\x1B\[[0-9;]*[a-zA-Z]');
    final stdPctRx = RegExp(r'\[download\]\s+(\d+(?:\.\d+)?)%');
    final errTail = <String>[];
    int lastEmittedPct = -1;

    void handleLine(String raw, {bool isErr = false}) {
      final clean = raw.replaceAll(ansiRx, '').trim();
      if (clean.isEmpty) return;
      if (isErr && errTail.length < 24) errTail.add(clean);

      double? pct;
      if (clean.contains('FFPROG:')) {
        final payload = clean.substring(clean.indexOf('FFPROG:') + 7).trim();
        final parts = payload.split('|');
        if (parts.length >= 3) {
          final dl = double.tryParse(parts[0].trim());
          final tot = double.tryParse(parts[1].trim()) ??
              double.tryParse(parts[2].trim());
          if (dl != null && tot != null && tot > 0) {
            pct = (dl / tot * 100.0).clamp(0.0, 100.0);
          }
        }
        if (pct == null && parts.length >= 4) {
          final m = RegExp(r'(\d+(?:\.\d+)?)%').firstMatch(parts[3]);
          if (m != null) pct = double.tryParse(m.group(1)!);
        }
      } else {
        final m = stdPctRx.firstMatch(clean);
        if (m != null) pct = double.tryParse(m.group(1)!);
      }

      if (pct != null) {
        final rounded = pct.round();
        if (rounded == lastEmittedPct && rounded < 100) return;
        lastEmittedPct = rounded;
        _emit(
          onProgress,
          2.0 + pct.clamp(0.0, 100.0) * 0.31,
          'Downloading proxy... ${pct.toStringAsFixed(0)}%',
        );
        return;
      }

      if (clean.startsWith('[Merger]') ||
          clean.startsWith('[Fixup') ||
          clean.contains('Merging formats')) {
        _emit(onProgress, 34, 'Merging proxy video & audio...');
      }
    }

    final outDone = proc.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((l) => handleLine(l))
        .asFuture<void>();
    final errDone = proc.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((l) => handleLine(l, isErr: true))
        .asFuture<void>();

    int code;
    try {
      code = await proc.exitCode.timeout(
        const Duration(minutes: 10),
        onTimeout: () {
          _killProcess(proc);
          return -9999;
        },
      );
    } catch (_) {
      _killProcess(proc);
      rethrow;
    } finally {
      if (identical(_activeProcess, proc)) _activeProcess = null;
    }
    try {
      await outDone.timeout(const Duration(seconds: 5));
    } catch (_) {}
    try {
      await errDone.timeout(const Duration(seconds: 5));
    } catch (_) {}

    if (code == -9999) {
      throw TimeoutException('Proxy download timed out after 10 minutes.');
    }
    _throwIfCancelled();
    if (code != 0) {
      final tail = errTail.join(' | ').trim();
      throw Exception(
        'yt-dlp failed (exit $code)${tail.isEmpty ? '.' : ': $tail'}',
      );
    }

    const mediaExts = {'.mp4', '.mkv', '.webm', '.mov', '.m4v', '.avi'};
    File? proxy;
    int largest = 0;
    final allFiles = <File>[];
    if (await workDir.exists()) {
      await for (final ent in workDir.list(followLinks: false)) {
        if (ent is! File) continue;
        allFiles.add(ent);
        final name = p.basename(ent.path).toLowerCase();
        final ext = p.extension(name);
        if (!mediaExts.contains(ext)) continue;
        if (name.endsWith('.part') || name.contains('.temp.')) continue;
        if (RegExp(r'\.f\d+\.').hasMatch(name)) continue;
        final size = await ent.length();
        if (size > largest) {
          largest = size;
          proxy = ent;
        }
      }
    }
    if (proxy == null || largest < 2048) {
      final tail = errTail.join(' | ').trim();
      throw Exception(
        'Proxy video was not downloaded${tail.isEmpty ? '.' : ': $tail'}',
      );
    }

    final subs = <File>[];
    for (final f in allFiles) {
      final name = p.basename(f.path).toLowerCase();
      if (name.startsWith('proxy') &&
          (name.endsWith('.vtt') || name.endsWith('.srt'))) {
        subs.add(f);
      }
    }
    subs.sort((a, b) {
      int rank(File f) {
        final n = p.basename(f.path).toLowerCase();
        if (n.contains('.en.')) return 0;
        if (n.contains('.ur.')) return 1;
        if (n.contains('.hi.')) return 2;
        return 3;
      }

      return rank(a).compareTo(rank(b));
    });

    return _ProxyDownload(proxyPath: proxy.path, subtitleFiles: subs);
  }

  Future<_ReferenceMetadata> _readMetadata(Directory workDir) async {
    try {
      if (!await workDir.exists()) return const _ReferenceMetadata();
      await for (final ent in workDir.list(followLinks: false)) {
        if (ent is! File) continue;
        if (!ent.path.toLowerCase().endsWith('.info.json')) continue;
        try {
          final decoded = jsonDecode(await ent.readAsString(encoding: utf8));
          if (decoded is! Map) continue;
          final title = decoded['title']?.toString().trim();
          final durRaw = decoded['duration'];
          final dur = durRaw is num
              ? durRaw.toDouble()
              : double.tryParse(durRaw?.toString() ?? '');
          return _ReferenceMetadata(
            title: (title != null && title.isNotEmpty) ? title : null,
            duration: (dur != null && dur.isFinite && dur > 0) ? dur : null,
          );
        } catch (_) {}
      }
    } catch (_) {}
    return const _ReferenceMetadata();
  }

  // ---------------------------------------------------------------------------
  // 2. Pacing / scene cuts
  // ---------------------------------------------------------------------------

  Future<BlueprintPacing> _analyzePacing(String proxyPath, double duration) async {
    final cuts = <double>[];
    try {
      final res = await _runProcess(
        FFmpegService.ffmpegPath,
        [
          '-hide_banner',
          '-nostats',
          '-i',
          proxyPath,
          '-an',
          '-sn',
          '-dn',
          '-filter:v',
          "select='gt(scene,0.32)',showinfo",
          '-f',
          'null',
          '-',
        ],
        timeout: const Duration(minutes: 5),
      );
      final rx = RegExp(r'pts_time:\s*([0-9]+(?:\.[0-9]+)?)');
      for (final m in rx.allMatches(res.stderr)) {
        final t = double.tryParse(m.group(1)!);
        if (t == null) continue;
        if (t > 0.08 && t < duration - 0.08) cuts.add(t);
      }
      cuts.sort();
      // Deduplicate near-identical timestamps.
      final unique = <double>[];
      for (final c in cuts) {
        if (unique.isEmpty || (c - unique.last).abs() > 0.05) unique.add(c);
      }
      cuts
        ..clear()
        ..addAll(unique);
    } catch (_) {
      cuts.clear();
    }
    _throwIfCancelled();

    if (cuts.isEmpty) {
      // Safe fallback: duration-based beats (never divide by zero).
      final segCount = math.max(1, (duration / 4.0).round());
      final cutDur = duration / segCount;
      final points = <double>[
        for (int i = 1; i < segCount; i++)
          (i * cutDur / duration).clamp(0.0, 1.0).toDouble(),
      ];
      return BlueprintPacing(
        avgCutDurationSec: cutDur.clamp(0.8, 120.0).toDouble(),
        minCutDurationSec: cutDur.clamp(0.8, 120.0).toDouble(),
        maxCutDurationSec: cutDur.clamp(0.8, 120.0).toDouble(),
        cutsPerMinute: cutDur > 0.05 ? (60.0 / cutDur).clamp(0.0, 600.0) : 0.0,
        hookWindowCutsPerMin:
            cutDur > 0.05 ? (60.0 / cutDur).clamp(0.0, 600.0) : 0.0,
        normalizedCutPoints: points,
      );
    }

    final boundaries = <double>[0.0, ...cuts, duration];
    final diffs = <double>[];
    for (int i = 1; i < boundaries.length; i++) {
      final d = boundaries[i] - boundaries[i - 1];
      if (d > 0.01) diffs.add(d);
    }
    final avg = diffs.isEmpty
        ? duration
        : diffs.reduce((a, b) => a + b) / diffs.length;
    final minCut = diffs.isEmpty ? duration : diffs.reduce(math.min);
    final maxCut = diffs.isEmpty ? duration : diffs.reduce(math.max);
    final cutsPerMinute = duration > 0.1 ? cuts.length / duration * 60.0 : 0.0;
    final hookWindow = math.min(10.0, duration).clamp(1.0, 10.0).toDouble();
    final hookCuts = cuts.where((c) => c <= hookWindow + 0.05).length;
    final hookRate = hookCuts / hookWindow * 60.0;

    return BlueprintPacing(
      avgCutDurationSec: avg.clamp(0.4, 120.0).toDouble(),
      minCutDurationSec: minCut.clamp(0.1, 120.0).toDouble(),
      maxCutDurationSec: maxCut.clamp(0.1, 600.0).toDouble(),
      cutsPerMinute: cutsPerMinute.clamp(0.0, 600.0).toDouble(),
      hookWindowCutsPerMin: hookRate.clamp(0.0, 600.0).toDouble(),
      normalizedCutPoints: cuts
          .map((c) => (c / duration).clamp(0.0, 1.0).toDouble())
          .toList(growable: false),
    );
  }

  // ---------------------------------------------------------------------------
  // 3. Audio layers
  // ---------------------------------------------------------------------------

  Future<BlueprintAudio> _analyzeAudio(
    String proxyPath,
    double duration, {
    List<double> fallbackCutPoints = const [],
  }) async {
    double lufs = -14.0;
    double truePeak = -1.0;

    try {
      final res = await _runProcess(
        FFmpegService.ffmpegPath,
        [
          '-hide_banner',
          '-nostats',
          '-i',
          proxyPath,
          '-vn',
          '-sn',
          '-dn',
          '-af',
          'ebur128=peak=true',
          '-f',
          'null',
          '-',
        ],
        timeout: const Duration(minutes: 5),
      );
      final text = res.stderr;
      final iMatches = RegExp(r'I:\s*(-?\d+(?:\.\d+)?)\s*LUFS').allMatches(text).toList();
      if (iMatches.isNotEmpty) {
        lufs = double.tryParse(iMatches.last.group(1)!) ?? lufs;
      }
      final pMatches = RegExp(r'Peak:\s*(-?\d+(?:\.\d+)?)\s*dBFS').allMatches(text).toList();
      if (pMatches.isNotEmpty) {
        truePeak = double.tryParse(pMatches.last.group(1)!) ?? truePeak;
      }
    } catch (_) {}

    final silence = await _silenceStats(
      proxyPath,
      duration,
      noise: '-35dB',
      minDur: '0.4',
    );
    final deepSilence = await _silenceStats(
      proxyPath,
      duration,
      noise: '-50dB',
      minDur: '0.3',
    );

    double? fullRmsDb;
    double? bandRmsDb;
    try {
      fullRmsDb = await _overallRmsDb(
        proxyPath,
        'astats=metadata=1:reset=1',
      );
    } catch (_) {}
    try {
      bandRmsDb = await _overallRmsDb(
        proxyPath,
        'highpass=f=300,lowpass=f=3400,astats=metadata=1:reset=1',
      );
    } catch (_) {}
    _throwIfCancelled();

    double speechDominance = 0.6;
    bool hasAudioEnergy = false;
    if (fullRmsDb != null &&
        bandRmsDb != null &&
        fullRmsDb.isFinite &&
        bandRmsDb.isFinite &&
        fullRmsDb > -70.0) {
      hasAudioEnergy = true;
      final diffDb = bandRmsDb - fullRmsDb;
      speechDominance =
          math.pow(10.0, diffDb / 20.0).toDouble().clamp(0.0, 1.0);
    }

    // Continuous quiet-floor energy (music bed rarely drops to absolute silence).
    final hasMusicBedLikely = hasAudioEnergy &&
        speechDominance < 0.78 &&
        deepSilence.ratio < 0.05;

    final energySpikes = await _analyzeEnergySpikes(
      proxyPath,
      duration,
      fallbackCutPoints: fallbackCutPoints,
    );
    _throwIfCancelled();

    double bgmDb = -20.0;
    if (!hasAudioEnergy) {
      bgmDb = -18.0;
    } else if (hasMusicBedLikely) {
      bgmDb = -15.0;
    }
    if (hasAudioEnergy && speechDominance < 0.55) {
      bgmDb = -12.0;
    }

    return BlueprintAudio(
      integratedLufs: lufs.clamp(-60.0, 0.0).toDouble(),
      truePeakDb: truePeak.clamp(-30.0, 6.0).toDouble(),
      silenceRatio: silence.ratio.clamp(0.0, 1.0).toDouble(),
      avgSilenceGapSec: silence.avgGap.clamp(0.0, 600.0).toDouble(),
      speechDominanceScore: speechDominance.clamp(0.0, 1.0).toDouble(),
      hasMusicBedLikely: hasMusicBedLikely,
      energySpikeTimestamps: energySpikes,
      suggestedBgmVolumeDb: bgmDb.clamp(-30.0, 0.0).toDouble(),
    );
  }

  Future<({double ratio, double avgGap})> _silenceStats(
    String proxyPath,
    double duration, {
    required String noise,
    required String minDur,
  }) async {
    try {
      final res = await _runProcess(
        FFmpegService.ffmpegPath,
        [
          '-hide_banner',
          '-nostats',
          '-i',
          proxyPath,
          '-vn',
          '-sn',
          '-dn',
          '-af',
          'silencedetect=noise=$noise:d=$minDur',
          '-f',
          'null',
          '-',
        ],
        timeout: const Duration(minutes: 4),
      );
      final startRx = RegExp(r'silence_start:\s*(-?\d+(?:\.\d+)?)');
      final endRx = RegExp(r'silence_end:\s*(-?\d+(?:\.\d+)?)');
      double? openStart;
      final intervals = <({double start, double end})>[];
      for (final line in res.stderr.split('\n')) {
        final sm = startRx.firstMatch(line);
        if (sm != null) {
          openStart = double.tryParse(sm.group(1)!);
          continue;
        }
        final em = endRx.firstMatch(line);
        if (em != null) {
          final end = double.tryParse(em.group(1)!);
          if (openStart != null && end != null && end > openStart) {
            intervals.add((start: openStart, end: end));
          }
          openStart = null;
        }
      }
      if (openStart != null && duration > openStart) {
        intervals.add((start: openStart, end: duration));
      }
      if (intervals.isEmpty) return (ratio: 0.0, avgGap: 0.0);
      double total = 0.0;
      for (final iv in intervals) {
        total += math.max(0.0, iv.end - iv.start);
      }
      final ratio = duration > 0.1 ? (total / duration).clamp(0.0, 1.0) : 0.0;
      final avgGap = (total / intervals.length).clamp(0.0, duration).toDouble();
      return (ratio: ratio.toDouble(), avgGap: avgGap);
    } catch (_) {
      return (ratio: 0.0, avgGap: 0.0);
    }
  }

  Future<double?> _overallRmsDb(String proxyPath, String audioFilter) async {
    final res = await _runProcess(
      FFmpegService.ffmpegPath,
      [
        '-hide_banner',
        '-nostats',
        '-i',
        proxyPath,
        '-vn',
        '-sn',
        '-dn',
        '-af',
        audioFilter,
        '-f',
        'null',
        '-',
      ],
      timeout: const Duration(minutes: 4),
    );
    final rx = RegExp(r'RMS level dB:\s*(-?(?:\d+(?:\.\d+)?|inf))');
    final matches = rx.allMatches(res.stderr).toList();
    if (matches.isEmpty) return null;
    final raw = matches.last.group(1)!;
    if (raw.toLowerCase().contains('inf')) return -90.0;
    final v = double.tryParse(raw);
    if (v == null || !v.isFinite) return null;
    return v;
  }

  Future<List<double>> _analyzeEnergySpikes(
    String proxyPath,
    double duration, {
    required List<double> fallbackCutPoints,
  }) async {
    List<double> fallback() {
      if (fallbackCutPoints.isNotEmpty) {
        return fallbackCutPoints.take(12).toList(growable: false);
      }
      return [for (int i = 1; i <= 8; i++) i / 9.0];
    }

    try {
      final res = await _runProcess(
        FFmpegService.ffmpegPath,
        [
          '-hide_banner',
          '-nostats',
          '-i',
          proxyPath,
          '-vn',
          '-sn',
          '-dn',
          '-af',
          'aresample=8000,asetnsamples=n=4000:p=0,astats=metadata=1:reset=1,'
              'ametadata=print:key=lavfi.astats.Overall.RMS_level:file=-',
          '-f',
          'null',
          '-',
        ],
        timeout: const Duration(minutes: 4),
      );
      final combined = '${res.stdout}\n${res.stderr}';
      final ptsRx = RegExp(r'pts_time:\s*(-?\d+(?:\.\d+)?)');
      final samples = <({double t, double amp})>[];
      double? currentT;
      for (final line in combined.split('\n')) {
        final tm = ptsRx.firstMatch(line);
        if (tm != null) {
          currentT = double.tryParse(tm.group(1)!);
        }
        if (!line.contains('lavfi.astats.Overall.RMS_level=')) continue;
        final raw = line.split('lavfi.astats.Overall.RMS_level=').last.trim();
        final token = raw.split(RegExp(r'\s+')).first;
        double db;
        if (token.toLowerCase().contains('inf')) {
          db = -90.0;
        } else if (token.toLowerCase() == 'nan') {
          db = -90.0;
        } else {
          db = double.tryParse(token) ?? -90.0;
        }
        if (currentT != null && currentT.isFinite) {
          final amp = math.pow(10.0, db / 20.0).toDouble().clamp(0.0, 10.0);
          samples.add((t: currentT, amp: amp));
        }
      }
      if (samples.length < 4 || duration <= 0.1) return fallback();

      final n = samples.length;
      final mean = samples.fold<double>(0.0, (s, e) => s + e.amp) / n;
      if (mean <= 1e-7) return fallback();
      double variance = 0.0;
      for (final s in samples) {
        final d = s.amp - mean;
        variance += d * d;
      }
      variance /= n;
      final std = math.sqrt(variance);
      if (std < mean * 0.02) return fallback();

      final threshold = mean + math.max(std * 0.75, mean * 0.15);
      final peaks = <({double t, double amp})>[];
      for (int i = 1; i < n - 1; i++) {
        final a = samples[i].amp;
        if (a >= threshold && a >= samples[i - 1].amp && a >= samples[i + 1].amp) {
          peaks.add(samples[i]);
        }
      }
      List<({double t, double amp})> chosen;
      if (peaks.isEmpty) {
        final sorted = List<({double t, double amp})>.from(samples)
          ..sort((a, b) => b.amp.compareTo(a.amp));
        chosen = sorted.take(math.min(6, sorted.length)).toList();
      } else if (peaks.length > 24) {
        final sorted = List<({double t, double amp})>.from(peaks)
          ..sort((a, b) => b.amp.compareTo(a.amp));
        chosen = sorted.take(24).toList();
      } else {
        chosen = peaks;
      }
      chosen.sort((a, b) => a.t.compareTo(b.t));
      final normalized = <double>[];
      for (final c in chosen) {
        final norm = (c.t / duration).clamp(0.0, 1.0).toDouble();
        if (normalized.isEmpty || (norm - normalized.last).abs() > 0.01) {
          normalized.add(norm);
        }
      }
      return normalized.isEmpty ? fallback() : normalized;
    } catch (_) {
      return fallback();
    }
  }

  // ---------------------------------------------------------------------------
  // 4. Visuals + subtitles + template mapping
  // ---------------------------------------------------------------------------

  Future<BlueprintVisual> _analyzeVisuals(
    String proxyPath,
    double duration,
    _VideoProbe probe,
  ) async {
    final frames = <Uint8List>[];
    for (int i = 0; i < 5; i++) {
      _throwIfCancelled();
      final t = (duration * ((i + 0.5) / 5.0))
          .clamp(0.0, math.max(0.0, duration - 0.05))
          .toDouble();
      final res = await _runProcess(
        FFmpegService.ffmpegPath,
        [
          '-hide_banner',
          '-loglevel',
          'error',
          '-ss',
          t.toStringAsFixed(3),
          '-i',
          proxyPath,
          '-frames:v',
          '1',
          '-vf',
          'scale=16:16',
          '-f',
          'rawvideo',
          '-pix_fmt',
          'rgb24',
          '-',
        ],
        timeout: const Duration(seconds: 45),
      );
      if (res.exitCode == 0 && res.stdoutBytes.length >= 16 * 16 * 3) {
        frames.add(Uint8List.fromList(res.stdoutBytes.sublist(0, 16 * 16 * 3)));
      }
    }

    double brightness = 0.5;
    double motion = 0.25;
    final colors = <String>['#1F2937', '#374151', '#9CA3AF', '#E5E7EB'];

    if (frames.isNotEmpty) {
      double lumaSum = 0.0;
      int pixelCount = 0;
      final buckets = <int, List<double>>{};
      for (final f in frames) {
        for (int px = 0; px < 256; px++) {
          final r = f[px * 3].toDouble();
          final g = f[px * 3 + 1].toDouble();
          final b = f[px * 3 + 2].toDouble();
          lumaSum += (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0;
          pixelCount++;
          final key = ((r ~/ 32) << 8) | ((g ~/ 32) << 4) | (b ~/ 32);
          final bucket = buckets.putIfAbsent(key, () => [0, 0, 0, 0]);
          bucket[0] += 1;
          bucket[1] += r;
          bucket[2] += g;
          bucket[3] += b;
        }
      }
      if (pixelCount > 0) {
        brightness = (lumaSum / pixelCount).clamp(0.0, 1.0).toDouble();
      }

      if (frames.length >= 2) {
        double diffSum = 0.0;
        int pairs = 0;
        for (int i = 1; i < frames.length; i++) {
          final a = frames[i - 1];
          final b = frames[i];
          for (int px = 0; px < 256; px++) {
            final d = (a[px * 3] - b[px * 3]).abs() +
                (a[px * 3 + 1] - b[px * 3 + 1]).abs() +
                (a[px * 3 + 2] - b[px * 3 + 2]).abs();
            diffSum += d / (3 * 255.0);
            pairs++;
          }
        }
        if (pairs > 0) {
          motion = ((diffSum / pairs) * 2.8).clamp(0.0, 1.0).toDouble();
        }
      }

      final entries = buckets.entries.toList()
        ..sort((a, b) => b.value[0].compareTo(a.value[0]));
      final picked = <List<double>>[];
      for (final e in entries) {
        final count = e.value[0];
        if (count <= 0) continue;
        final rgb = [e.value[1] / count, e.value[2] / count, e.value[3] / count];
        final tooClose = picked.any((c) {
          final dr = c[0] - rgb[0];
          final dg = c[1] - rgb[1];
          final db = c[2] - rgb[2];
          return math.sqrt(dr * dr + dg * dg + db * db) < 60.0;
        });
        if (!tooClose) {
          picked.add(rgb);
          if (picked.length >= 4) break;
        }
      }
      if (picked.isNotEmpty) {
        colors
          ..clear()
          ..addAll(picked.map(_rgbToHex));
      }
    }

    return BlueprintVisual(
      aspectRatio: _aspectRatioFrom(probe.width, probe.height),
      fps: probe.fps.isFinite && probe.fps > 0 ? probe.fps : 30.0,
      avgBrightness: brightness,
      motionScore: motion,
      dominantColorsHex: colors.take(4).toList(growable: false),
    );
  }

  BlueprintTextStyle _analyzeSubtitles(
    List<File> subtitleFiles, {
    required double duration,
    required String aspectRatio,
    required BlueprintPacing pacing,
  }) {
    bool hasSubtitles = false;
    double wpm = 0.0;
    double avgCaptionDuration = 0.0;

    for (final file in subtitleFiles) {
      try {
        if (!file.existsSync()) continue;
        final raw = file.readAsStringSync(encoding: utf8);
        final cues = _parseSubtitleCues(raw);
        if (cues.isEmpty) continue;
        int words = 0;
        double speechDur = 0.0;
        String prevText = '';
        for (final cue in cues) {
          final dur = (cue.endSec - cue.startSec).clamp(0.15, 30.0).toDouble();
          speechDur += dur;
          var text = cue.text;
          if (prevText.isNotEmpty) {
            if (text == prevText) {
              text = '';
            } else if (text.startsWith(prevText)) {
              text = text.substring(prevText.length).trim();
            }
          }
          if (text.isNotEmpty) {
            words += text
                .split(RegExp(r'\s+'))
                .where((w) => RegExp(r'[A-Za-z0-9\u0600-\u06FF]').hasMatch(w))
                .length;
          }
          prevText = cue.text;
        }
        hasSubtitles = true;
        avgCaptionDuration = (speechDur / cues.length).clamp(0.3, 15.0).toDouble();
        if (speechDur > 0.5 && words > 0) {
          wpm = (words / speechDur * 60.0).clamp(40.0, 320.0).toDouble();
        } else if (duration > 0.5 && words > 0) {
          wpm = (words / duration * 60.0).clamp(40.0, 320.0).toDouble();
        }
        break;
      } catch (_) {
        // Try next subtitle file.
      }
    }

    final isVertical = aspectRatio == '9:16' || aspectRatio == '4:5';
    String preferredPosition = 'bottom';
    if (isVertical && wpm >= 170.0) {
      preferredPosition = 'center';
    } else if (aspectRatio == '1:1' && wpm >= 180.0) {
      preferredPosition = 'center';
    }

    double fontScale = 1.0;
    if (isVertical) fontScale += 0.12;
    if (aspectRatio == '1:1') fontScale += 0.05;
    if (wpm >= 190.0) {
      fontScale += 0.10;
    } else if (wpm >= 160.0) {
      fontScale += 0.05;
    } else if (aspectRatio == '16:9' && wpm > 0 && wpm < 120.0) {
      fontScale -= 0.05;
    }
    fontScale = fontScale.clamp(0.85, 1.35).toDouble();

    final templateId = mapTemplateId(
      aspectRatio: aspectRatio,
      cutsPerMinute: pacing.cutsPerMinute,
      wordsPerMinute: wpm,
    );

    return BlueprintTextStyle(
      hasSubtitles: hasSubtitles,
      wordsPerMinute: wpm,
      avgCaptionDurationSec: avgCaptionDuration,
      suggestedHyperFramesTemplateId: templateId,
      preferredPosition: preferredPosition,
      suggestedFontScale: fontScale,
    );
  }

  /// Maps reference metrics to an actual timeline/HyperFrames-compatible
  /// template ID found in `lib/data/motion_text_presets.dart`.
  static String mapTemplateId({
    required String aspectRatio,
    required double cutsPerMinute,
    required double wordsPerMinute,
  }) {
    final vertical = aspectRatio == '9:16' || aspectRatio == '4:5';
    final square = aspectRatio == '1:1';
    String id;
    if (vertical) {
      if (cutsPerMinute >= 24.0 || wordsPerMinute >= 190.0) {
        id = 'mg_hormozi_box_highlight';
      } else if (cutsPerMinute >= 14.0 || wordsPerMinute >= 145.0) {
        id = 'mg_pop_bounce_highlight';
      } else {
        id = 'mg_sticker_pill_pop';
      }
    } else if (square) {
      id = (cutsPerMinute >= 18.0 || wordsPerMinute >= 170.0)
          ? 'mg_pop_bounce_highlight'
          : 'mg_modern_accent_bar';
    } else {
      if (cutsPerMinute >= 20.0 || wordsPerMinute >= 190.0) {
        id = 'mg_bold_impact_slam';
      } else if (cutsPerMinute >= 10.0 || wordsPerMinute >= 140.0) {
        id = 'mg_modern_accent_bar';
      } else {
        id = 'mg_cinematic_tracking_fade';
      }
    }
    if (motionTextPresetsById.containsKey(id)) return id;
    if (motionTextPresetsById.containsKey('mg_pop_bounce_highlight')) {
      return 'mg_pop_bounce_highlight';
    }
    return motionTextPresets.first.id;
  }

  // ---------------------------------------------------------------------------
  // Optional vision hook (free OpenRouter model via env vars; opt-in only)
  // ---------------------------------------------------------------------------

  /// Returns a refiner only when `OPENROUTER_API_KEY` is configured.
  /// Model defaults to a free vision model and can be overridden with
  /// `REA_OPENROUTER_MODEL`. Never throws; falls back to heuristic values.
  static ReaVisionRefiner? openRouterRefinerFromEnv() {
    final key = Platform.environment['OPENROUTER_API_KEY']?.trim() ?? '';
    if (key.isEmpty) return null;
    final envModel = Platform.environment['REA_OPENROUTER_MODEL']?.trim() ?? '';
    final model = envModel.isNotEmpty ? envModel : 'google/gemma-3-27b-it:free';

    return ({
      required List<String> keyframePaths,
      required StyleBlueprint draft,
    }) async {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 20);
      try {
        final images = <String>[];
        for (final path in keyframePaths.take(3)) {
          final f = File(path);
          if (!await f.exists()) continue;
          final b64 = base64Encode(await f.readAsBytes());
          images.add('data:image/jpeg;base64,$b64');
        }
        if (images.isEmpty) return null;

        final prompt =
            'You are a short-form video caption designer. Inspect these 3 keyframes and choose the best caption placement. '
            'Context: aspect=${draft.visual.aspectRatio}, avg cuts/min=${draft.pacing.cutsPerMinute.toStringAsFixed(1)}, '
            'words/min=${draft.textStyle.wordsPerMinute.toStringAsFixed(0)}, hasMusicBed=${draft.audio.hasMusicBedLikely}. '
            'Return ONLY strict JSON with this exact shape: '
            '{"preferredPosition":"bottom|center|top","suggestedFontScale":1.0}. '
            'suggestedFontScale must be a number between 0.85 and 1.35.';

        final body = jsonEncode({
          'model': model,
          'messages': [
            {
              'role': 'user',
              'content': [
                {'type': 'text', 'text': prompt},
                for (final img in images)
                  {
                    'type': 'image_url',
                    'image_url': {'url': img},
                  },
              ],
            },
          ],
          'temperature': 0.1,
          'max_tokens': 120,
        });

        final req = await client.postUrl(
          Uri.parse('https://openrouter.ai/api/v1/chat/completions'),
        );
        req.headers.set('Authorization', 'Bearer $key');
        req.headers.set('Content-Type', 'application/json');
        req.headers.set('X-Title', 'FFmpeg Studio REA Video');
        req.add(utf8.encode(body));
        final resp = await req.close().timeout(const Duration(seconds: 30));
        final respText = await utf8.decoder.bind(resp).join();
        if (resp.statusCode != 200) return null;

        final decoded = jsonDecode(respText);
        if (decoded is! Map) return null;
        final choices = decoded['choices'];
        if (choices is! List || choices.isEmpty) return null;
        final first = choices.first;
        if (first is! Map) return null;
        final message = first['message'];
        if (message is! Map) return null;
        final content = message['content'];
        if (content is! String) return null;
        final jsonMatch = RegExp(r'\{[\s\S]*\}').firstMatch(content);
        if (jsonMatch == null) return null;
        final parsed = jsonDecode(jsonMatch.group(0)!);
        if (parsed is! Map) return null;

        final posRaw = parsed['preferredPosition']?.toString().trim().toLowerCase();
        final pos = (posRaw == 'bottom' || posRaw == 'center' || posRaw == 'top')
            ? posRaw
            : null;
        final scaleRaw = parsed['suggestedFontScale'];
        final scale = scaleRaw is num
            ? scaleRaw.toDouble()
            : double.tryParse(scaleRaw?.toString() ?? '');
        return ReaVisionAdjustment(
          preferredPosition: pos,
          suggestedFontScale: scale,
        );
      } catch (_) {
        return null;
      } finally {
        client.close(force: true);
      }
    };
  }

  Future<List<String>> _extractVisionKeyframes(
    String proxyPath,
    double duration,
    Directory workDir,
  ) async {
    final paths = <String>[];
    for (int i = 0; i < 3; i++) {
      try {
        final t = (duration * (0.2 + 0.3 * i)).clamp(0.0, duration).toDouble();
        final out = p.join(workDir.path, 'key_$i.jpg');
        final res = await _runProcess(
          FFmpegService.ffmpegPath,
          [
            '-hide_banner',
            '-loglevel',
            'error',
            '-y',
            '-ss',
            t.toStringAsFixed(3),
            '-i',
            proxyPath,
            '-frames:v',
            '1',
            '-vf',
            'scale=320:-1',
            '-q:v',
            '5',
            out,
          ],
          timeout: const Duration(seconds: 45),
        );
        if (res.exitCode == 0 && await File(out).exists()) paths.add(out);
      } catch (_) {}
    }
    return paths;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  Future<_VideoProbe> _probeVideo(String path) async {
    try {
      final res = await _runProcess(
        ffprobePath,
        [
          '-v',
          'error',
          '-print_format',
          'json',
          '-show_format',
          '-show_streams',
          path,
        ],
        timeout: const Duration(seconds: 45),
      );
      if (res.exitCode == 0 && res.stdout.trim().isNotEmpty) {
        final decoded = jsonDecode(res.stdout);
        if (decoded is Map) {
          int w = 0;
          int h = 0;
          double fps = 30.0;
          bool hasAudio = false;
          double dur = 0.0;
          final streams = decoded['streams'];
          if (streams is List) {
            for (final s in streams) {
              if (s is! Map) continue;
              final type = s['codec_type']?.toString();
              if (type == 'audio') hasAudio = true;
              if (type != 'video') continue;
              final sw = s['width'];
              final sh = s['height'];
              if (sw is num) w = sw.round();
              if (sh is num) h = sh.round();
              final avg = s['avg_frame_rate']?.toString();
              final r = s['r_frame_rate']?.toString();
              final parsedFps = _parseFps(avg) ?? _parseFps(r);
              if (parsedFps != null && parsedFps > 0) fps = parsedFps;
              final sd = s['duration'];
              if (sd != null) {
                final d = sd is num
                    ? sd.toDouble()
                    : double.tryParse(sd.toString());
                if (d != null && d.isFinite && d > dur) dur = d;
              }
            }
          }
          final fmt = decoded['format'];
          if (fmt is Map) {
            final fd = fmt['duration'];
            if (fd != null) {
              final d =
                  fd is num ? fd.toDouble() : double.tryParse(fd.toString());
              if (d != null && d.isFinite && d > dur) dur = d;
            }
          }
          if (w > 0 && h > 0 && dur > 0) {
            return _VideoProbe(
              duration: dur,
              width: w,
              height: h,
              fps: fps,
              hasAudio: hasAudio,
            );
          }
        }
      }
    } catch (_) {}

    // Fallback: parse `ffmpeg -i` stderr.
    try {
      final res = await _runProcess(
        FFmpegService.ffmpegPath,
        ['-hide_banner', '-i', path],
        timeout: const Duration(seconds: 30),
      );
      final txt = res.stderr;
      double dur = 0.0;
      final dm = RegExp(r'Duration:\s*(\d+):(\d+):(\d+(?:\.\d+)?)').firstMatch(txt);
      if (dm != null) {
        dur = int.parse(dm.group(1)!) * 3600.0 +
            int.parse(dm.group(2)!) * 60.0 +
            double.parse(dm.group(3)!);
      }
      int w = 0;
      int h = 0;
      final vm = RegExp(r'(\d{2,5})x(\d{2,5})').firstMatch(txt);
      if (vm != null) {
        w = int.tryParse(vm.group(1)!) ?? 0;
        h = int.tryParse(vm.group(2)!) ?? 0;
      }
      double fps = 30.0;
      final fm = RegExp(r'(\d+(?:\.\d+)?)\s*fps').firstMatch(txt);
      if (fm != null) fps = double.tryParse(fm.group(1)!) ?? 30.0;
      final hasAudio = RegExp(r'Stream #\d+:\d+.*Audio:').hasMatch(txt);
      if (dur > 0) {
        return _VideoProbe(
          duration: dur,
          width: w,
          height: h,
          fps: fps,
          hasAudio: hasAudio,
        );
      }
    } catch (_) {}
    return const _VideoProbe(
      duration: 0.0,
      width: 0,
      height: 0,
      fps: 30.0,
      hasAudio: false,
    );
  }

  static double? _parseFps(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split('/');
    if (parts.length == 2) {
      final n = double.tryParse(parts[0]);
      final d = double.tryParse(parts[1]);
      if (n != null && d != null && d > 0) return n / d;
    }
    return double.tryParse(raw);
  }

  static String _aspectRatioFrom(int width, int height) {
    if (width <= 0 || height <= 0) return '16:9';
    final ratio = width / height;
    const candidates = <({String label, double value})>[
      (label: '16:9', value: 16 / 9),
      (label: '9:16', value: 9 / 16),
      (label: '1:1', value: 1.0),
      (label: '4:5', value: 0.8),
      (label: '4:3', value: 4 / 3),
      (label: '21:9', value: 21 / 9),
    ];
    String best = '16:9';
    double bestDiff = double.infinity;
    for (final c in candidates) {
      final diff = (math.log(ratio) - math.log(c.value)).abs();
      if (diff < bestDiff) {
        bestDiff = diff;
        best = c.label;
      }
    }
    return best;
  }

  static String _rgbToHex(List<double> rgb) {
    String h(double v) =>
        v.round().clamp(0, 255).toRadixString(16).padLeft(2, '0').toUpperCase();
    return '#${h(rgb[0])}${h(rgb[1])}${h(rgb[2])}';
  }

  static List<_SubtitleCue> _parseSubtitleCues(String raw) {
    final text = raw
        .replaceFirst('\uFEFF', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final lines = text.split('\n');
    final cues = <_SubtitleCue>[];
    int i = 0;
    while (i < lines.length) {
      final line = lines[i].trim();
      if (line.contains('-->')) {
        final arrow = line.indexOf('-->');
        final startRaw = line.substring(0, arrow).trim();
        final endRaw = line
            .substring(arrow + 3)
            .trim()
            .split(RegExp(r'\s+'))
            .first;
        final start = _parseTimestamp(startRaw);
        final end = _parseTimestamp(endRaw);
        i++;
        final buf = <String>[];
        while (i < lines.length) {
          final l = lines[i].trim();
          if (l.isEmpty) break;
          if (l.contains('-->')) break;
          if (!l.startsWith('WEBVTT') && !l.startsWith('NOTE')) buf.add(l);
          i++;
        }
        final content = buf
            .join(' ')
            .replaceAll(RegExp(r'<[^>]+>'), ' ')
            .replaceAll(RegExp(r'&[a-zA-Z#0-9]+;'), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (content.isNotEmpty && end > start) {
          cues.add(_SubtitleCue(startSec: start, endSec: end, text: content));
        }
      } else {
        i++;
      }
    }
    return cues;
  }

  static double _parseTimestamp(String raw) {
    final clean = raw.trim().replaceAll(',', '.');
    final parts = clean.split(':');
    if (parts.length == 3) {
      final h = double.tryParse(parts[0]) ?? 0.0;
      final m = double.tryParse(parts[1]) ?? 0.0;
      final s = double.tryParse(parts[2]) ?? 0.0;
      return h * 3600.0 + m * 60.0 + s;
    }
    if (parts.length == 2) {
      final m = double.tryParse(parts[0]) ?? 0.0;
      final s = double.tryParse(parts[1]) ?? 0.0;
      return m * 60.0 + s;
    }
    return double.tryParse(clean) ?? 0.0;
  }

  static String _truncateName(String raw) {
    final clean = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) return 'Untitled Style';
    return clean.length > 64 ? '${clean.substring(0, 64)}…' : clean;
  }

  static void _emit(
    void Function(double percent, String stage)? onProgress,
    double percent,
    String stage,
  ) {
    onProgress?.call(percent.clamp(0.0, 100.0).toDouble(), stage);
  }

  void _throwIfCancelled() {
    if (_cancelRequested) throw const ReaVideoCancelledException();
  }

  Future<_ProcResult> _runProcess(
    String executable,
    List<String> args, {
    Duration timeout = const Duration(minutes: 4),
  }) async {
    _throwIfCancelled();
    Process proc;
    try {
      proc = await Process.start(
        executable,
        args,
        environment: {
          'PYTHONUNBUFFERED': '1',
          'PYTHONIOENCODING': 'utf-8',
        },
      );
    } on ProcessException catch (e) {
      throw Exception('Could not start "$executable": ${e.message}');
    }
    _activeProcess = proc;

    final outBytes = BytesBuilder(copy: false);
    final errBuf = StringBuffer();
    final outDone = proc.stdout.listen(outBytes.add).asFuture<void>();
    final errDone = proc.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen(errBuf.write)
        .asFuture<void>();

    int code;
    try {
      code = await proc.exitCode.timeout(
        timeout,
        onTimeout: () {
          _killProcess(proc);
          return -9999;
        },
      );
    } catch (_) {
      _killProcess(proc);
      rethrow;
    } finally {
      if (identical(_activeProcess, proc)) _activeProcess = null;
    }

    try {
      await outDone.timeout(const Duration(seconds: 5));
    } catch (_) {}
    try {
      await errDone.timeout(const Duration(seconds: 5));
    } catch (_) {}

    if (code == -9999) {
      throw TimeoutException(
        'Process timed out after ${timeout.inSeconds}s: ${p.basename(executable)}',
      );
    }
    _throwIfCancelled();
    final bytes = outBytes.takeBytes();
    return _ProcResult(
      exitCode: code,
      stdout: utf8.decode(bytes, allowMalformed: true),
      stdoutBytes: bytes,
      stderr: errBuf.toString(),
    );
  }

  static void _killProcess(Process proc) {
    try {
      proc.kill(ProcessSignal.sigkill);
    } catch (_) {}
    if (Platform.isWindows) {
      try {
        Process.run('taskkill', ['/F', '/T', '/PID', '${proc.pid}'])
            .then((_) {}, onError: (_) {});
      } catch (_) {}
    }
  }
}
