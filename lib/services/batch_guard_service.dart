import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Configurable settings for overnight / bulk Windows rendering safety.
class BatchGuardSettings {
  final bool enabled;
  final double minFreeDiskGb; // Default: 60 GB
  final double maxContinuousRenderHours; // Default: 4.0 hours
  final int cooldownMinutes; // Default: 30 minutes

  const BatchGuardSettings({
    this.enabled = true,
    this.minFreeDiskGb = 60.0,
    this.maxContinuousRenderHours = 4.0,
    this.cooldownMinutes = 30,
  });

  BatchGuardSettings copyWith({
    bool? enabled,
    double? minFreeDiskGb,
    double? maxContinuousRenderHours,
    int? cooldownMinutes,
  }) =>
      BatchGuardSettings(
        enabled: enabled ?? this.enabled,
        minFreeDiskGb: minFreeDiskGb ?? this.minFreeDiskGb,
        maxContinuousRenderHours:
            maxContinuousRenderHours ?? this.maxContinuousRenderHours,
        cooldownMinutes: cooldownMinutes ?? this.cooldownMinutes,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'minFreeDiskGb': double.parse(minFreeDiskGb.toStringAsFixed(1)),
        'maxContinuousRenderHours':
            double.parse(maxContinuousRenderHours.toStringAsFixed(2)),
        'cooldownMinutes': cooldownMinutes,
      };

  factory BatchGuardSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const BatchGuardSettings();
    return BatchGuardSettings(
      enabled: json['enabled'] is bool ? json['enabled'] as bool : true,
      minFreeDiskGb: ((json['minFreeDiskGb'] as num?)?.toDouble() ?? 60.0)
          .clamp(5.0, 500.0)
          .toDouble(),
      maxContinuousRenderHours:
          ((json['maxContinuousRenderHours'] as num?)?.toDouble() ?? 4.0)
              .clamp(0.25, 12.0)
              .toDouble(),
      cooldownMinutes: ((json['cooldownMinutes'] as num?)?.round() ?? 30)
          .clamp(1, 180)
          .toInt(),
    );
  }
}

/// Live UI state exposed via [BatchGuardService.liveState] for visible cooldown countdown.
class BatchGuardLiveState {
  final bool isCoolingDown;
  final int cooldownRemainingSec;
  final int cooldownTotalSec;
  final double continuousRenderSec;
  final double? lastFreeDiskGb;
  final String lastMessage;

  const BatchGuardLiveState({
    this.isCoolingDown = false,
    this.cooldownRemainingSec = 0,
    this.cooldownTotalSec = 0,
    this.continuousRenderSec = 0.0,
    this.lastFreeDiskGb,
    this.lastMessage = '',
  });

  String get formattedCountdown {
    final safe = cooldownRemainingSec < 0 ? 0 : cooldownRemainingSec;
    final m = (safe ~/ 60).toString().padLeft(2, '0');
    final s = (safe % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class StorageCleanupReport {
  final double freeGbBefore;
  final double freeGbAfter;
  final int filesDeleted;
  final double mbFreed;
  final List<String> tiersCleaned;

  const StorageCleanupReport({
    required this.freeGbBefore,
    required this.freeGbAfter,
    required this.filesDeleted,
    required this.mbFreed,
    required this.tiersCleaned,
  });
}

/// Batch Render Guard for safe overnight / bulk FFmpeg rendering on Windows:
/// 1) Storage Guard: checks Windows free drive space before each queue item and
///    safely cleans up in strict priority order:
///    (1) duplicate temp files -> (2) old preview renders -> (3) cached intermediates
///    for already-completed exports. NEVER deletes raw source footage.
/// 2) Thermal Cooldown Timer: tracks continuous heavy FFmpeg render time, pauses
///    automatically after `maxContinuousRenderHours` (default 4h) for `cooldownMinutes`
///    (default 30m) with a live UI countdown, then auto-resumes.
class BatchGuardService {
  static BatchGuardSettings _settings = const BatchGuardSettings();
  static bool _loaded = false;

  static double _continuousRenderSec = 0.0;
  static bool _skipCooldownRequested = false;
  static bool _cancelQueueRequested = false;

  static final ValueNotifier<BatchGuardLiveState> liveState =
      ValueNotifier<BatchGuardLiveState>(const BatchGuardLiveState());

  static File get _settingsFile {
    final base = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(base, 'FFmpegStudioPro'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'batch_guard_settings.json'));
  }

  static BatchGuardSettings get settings {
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
        _settings = BatchGuardSettings.fromJson(
          Map<String, dynamic>.from(decoded),
        );
      }
    } catch (_) {}
  }

  static void saveSettings(BatchGuardSettings next) {
    _settings = next;
    _loaded = true;
    try {
      _settingsFile.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(next.toJson()),
        encoding: utf8,
      );
    } catch (_) {}
  }

  static void skipActiveCooldown() {
    _skipCooldownRequested = true;
  }

  static void cancelGuardWait() {
    _cancelQueueRequested = true;
  }

  static void resetSessionFlags() {
    _skipCooldownRequested = false;
    _cancelQueueRequested = false;
  }

  static void recordJobRenderDuration(Duration elapsed) {
    _continuousRenderSec += elapsed.inMilliseconds / 1000.0;
    liveState.value = BatchGuardLiveState(
      isCoolingDown: false,
      continuousRenderSec: _continuousRenderSec,
      lastFreeDiskGb: liveState.value.lastFreeDiskGb,
      lastMessage: liveState.value.lastMessage,
    );
  }

  static void resetContinuousRenderTimer() {
    _continuousRenderSec = 0.0;
    liveState.value = BatchGuardLiveState(
      isCoolingDown: false,
      continuousRenderSec: 0.0,
      lastFreeDiskGb: liveState.value.lastFreeDiskGb,
      lastMessage: 'Thermal render timer reset.',
    );
  }

  /// Queries available free space in GB on the Windows drive hosting [pathOnDrive].
  static Future<double?> getAvailableDriveSpaceGb(String pathOnDrive) async {
    try {
      final norm = p.normalize(pathOnDrive);
      final driveMatch = RegExp(r'^([A-Za-z]):').firstMatch(norm);
      final driveLetter = driveMatch != null ? driveMatch.group(1)!.toUpperCase() : 'C';
      final res = await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-Command',
          "[System.IO.DriveInfo]::new('$driveLetter').AvailableFreeSpace",
        ],
      );
      if (res.exitCode == 0) {
        final bytes = double.tryParse(res.stdout.toString().trim());
        if (bytes != null && bytes >= 0) {
          return bytes / (1024.0 * 1024.0 * 1024.0);
        }
      }
    } catch (_) {}
    return null;
  }

  /// Runs pre-job Storage Guard & Thermal Cooldown checks before starting a batch queue item.
  /// Returns `false` if the user cancelled the queue during cooldown.
  static Future<bool> guardBeforeBatchItem({
    required String outputDirectory,
    required Set<String> protectedSourcePaths,
    Set<String> completedOutputPaths = const {},
    void Function(String msg)? onStatus,
  }) async {
    final cfg = settings;
    if (!cfg.enabled) return true;
    _cancelQueueRequested = false;

    // 1. STORAGE GUARD
    final freeGb = await getAvailableDriveSpaceGb(outputDirectory);
    if (freeGb != null) {
      liveState.value = BatchGuardLiveState(
        isCoolingDown: false,
        continuousRenderSec: _continuousRenderSec,
        lastFreeDiskGb: freeGb,
        lastMessage: 'Drive free space: ${freeGb.toStringAsFixed(1)} GB',
      );
      if (freeGb < cfg.minFreeDiskGb) {
        onStatus?.call(
          'Storage Guard: ${freeGb.toStringAsFixed(1)} GB free (< ${cfg.minFreeDiskGb.toStringAsFixed(0)} GB). Running safe priority cleanup...',
        );
        final report = await runPriorityStorageCleanup(
          outputDirectory: outputDirectory,
          protectedSourcePaths: protectedSourcePaths,
          completedOutputPaths: completedOutputPaths,
          targetFreeGb: cfg.minFreeDiskGb,
        );
        final msg =
            'Storage Guard cleaned ${report.filesDeleted} file(s) (${report.mbFreed.toStringAsFixed(1)} MB) -> ${report.freeGbAfter.toStringAsFixed(1)} GB free.';
        onStatus?.call(msg);
        liveState.value = BatchGuardLiveState(
          isCoolingDown: false,
          continuousRenderSec: _continuousRenderSec,
          lastFreeDiskGb: report.freeGbAfter,
          lastMessage: msg,
        );
      }
    }

    // 2. THERMAL COOLDOWN GUARD
    final limitSec = cfg.maxContinuousRenderHours * 3600.0;
    if (_continuousRenderSec >= limitSec) {
      final totalCoolSec = (cfg.cooldownMinutes * 60).clamp(10, 10800).toInt();
      _skipCooldownRequested = false;
      for (int rem = totalCoolSec; rem > 0; rem--) {
        if (_cancelQueueRequested) {
          liveState.value = BatchGuardLiveState(
            isCoolingDown: false,
            continuousRenderSec: _continuousRenderSec,
            lastFreeDiskGb: liveState.value.lastFreeDiskGb,
            lastMessage: 'Batch queue cancelled during thermal cooldown.',
          );
          return false;
        }
        if (_skipCooldownRequested) {
          break;
        }
        final m = (rem ~/ 60).toString().padLeft(2, '0');
        final s = (rem % 60).toString().padLeft(2, '0');
        final msg =
            'Thermal Cooldown active ($m:$s remaining) — auto-resuming after cooldown...';
        liveState.value = BatchGuardLiveState(
          isCoolingDown: true,
          cooldownRemainingSec: rem,
          cooldownTotalSec: totalCoolSec,
          continuousRenderSec: _continuousRenderSec,
          lastFreeDiskGb: liveState.value.lastFreeDiskGb,
          lastMessage: msg,
        );
        onStatus?.call(msg);
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      _continuousRenderSec = 0.0;
      _skipCooldownRequested = false;
      liveState.value = BatchGuardLiveState(
        isCoolingDown: false,
        cooldownRemainingSec: 0,
        cooldownTotalSec: 0,
        continuousRenderSec: 0.0,
        lastFreeDiskGb: liveState.value.lastFreeDiskGb,
        lastMessage: 'Thermal Cooldown complete — resuming batch queue!',
      );
      onStatus?.call('Thermal Cooldown complete — resuming batch queue!');
    }

    return !_cancelQueueRequested;
  }

  /// Strictly ordered safe auto-cleanup:
  /// (1) Duplicate temp files
  /// (2) Old preview renders
  /// (3) Cached intermediates for already-completed exports
  /// HARD INVARIANT: Never deletes any path in [protectedSourcePaths]!
  static Future<StorageCleanupReport> runPriorityStorageCleanup({
    required String outputDirectory,
    required Set<String> protectedSourcePaths,
    Set<String> completedOutputPaths = const {},
    double? targetFreeGb,
  }) async {
    final goalGb = targetFreeGb ?? settings.minFreeDiskGb;
    final beforeGb = await getAvailableDriveSpaceGb(outputDirectory) ?? 0.0;
    final protectedNorm = <String>{
      for (final raw in protectedSourcePaths) p.normalize(raw).toLowerCase(),
      for (final raw in completedOutputPaths) p.normalize(raw).toLowerCase(),
    };

    int deletedFiles = 0;
    int freedBytes = 0;
    final tiersCleaned = <String>[];

    bool isProtected(String filePath) {
      final norm = p.normalize(filePath).toLowerCase();
      return protectedNorm.contains(norm);
    }

    void safeDeleteFile(File f) {
      try {
        if (!f.existsSync() || isProtected(f.path)) return;
        final sz = f.lengthSync();
        f.deleteSync();
        deletedFiles++;
        freedBytes += sz;
      } catch (_) {}
    }

    void safeDeleteDir(Directory d) {
      try {
        if (!d.existsSync()) return;
        for (final ent in d.listSync(recursive: true)) {
          if (ent is File) safeDeleteFile(ent);
        }
        if (d.listSync().isEmpty) d.deleteSync(recursive: true);
      } catch (_) {}
    }

    Future<bool> hasEnoughSpace() async {
      final nowGb = await getAvailableDriveSpaceGb(outputDirectory);
      return nowGb != null && nowGb >= goalGb;
    }

    final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;

    // PRIORITY 1: Duplicate temp files & FFmpeg Studio temp directories
    tiersCleaned.add('1. Duplicate Temp Files');
    try {
      final sysTemp = Directory.systemTemp;
      for (final ent in sysTemp.listSync()) {
        final name = p.basename(ent.path).toLowerCase();
        final isStudioTemp = name.startsWith('ff_') ||
            name.startsWith('ffmpeg_studio_tmp') ||
            name.startsWith('.ff_yt_tmp_');
        if (!isStudioTemp) continue;
        if (ent is Directory) {
          safeDeleteDir(ent);
        } else if (ent is File) {
          safeDeleteFile(ent);
        }
      }
      final outDirObj = Directory(outputDirectory);
      if (outDirObj.existsSync()) {
        for (final ent in outDirObj.listSync()) {
          final name = p.basename(ent.path).toLowerCase();
          if (ent is Directory && name.startsWith('.ff_yt_tmp_')) {
            safeDeleteDir(ent);
          } else if (ent is File &&
              (name.contains('_tmp.') || name.endsWith('.tmp'))) {
            safeDeleteFile(ent);
          }
        }
      }
    } catch (_) {}

    if (await hasEnoughSpace()) {
      final afterGb = await getAvailableDriveSpaceGb(outputDirectory) ?? beforeGb;
      return StorageCleanupReport(
        freeGbBefore: beforeGb,
        freeGbAfter: afterGb,
        filesDeleted: deletedFiles,
        mbFreed: freedBytes / (1024.0 * 1024.0),
        tiersCleaned: tiersCleaned,
      );
    }

    // PRIORITY 2: Old preview renders & proxy caches
    tiersCleaned.add('2. Old Preview Renders');
    final previewDirs = [
      Directory(p.join(home, 'Downloads', 'ffmpeg_studio_proxies')),
      Directory(p.join(home, 'Downloads', 'ffmpeg_studio_flagged_frames')),
      Directory(p.join(home, 'Downloads', 'ffmpeg_studio_self_overlays')),
    ];
    for (final dir in previewDirs) {
      if (!dir.existsSync()) continue;
      try {
        final files = dir.listSync().whereType<File>().toList()
          ..sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
        for (final f in files) {
          safeDeleteFile(f);
        }
      } catch (_) {}
    }

    if (await hasEnoughSpace()) {
      final afterGb = await getAvailableDriveSpaceGb(outputDirectory) ?? beforeGb;
      return StorageCleanupReport(
        freeGbBefore: beforeGb,
        freeGbAfter: afterGb,
        filesDeleted: deletedFiles,
        mbFreed: freedBytes / (1024.0 * 1024.0),
        tiersCleaned: tiersCleaned,
      );
    }

    // PRIORITY 3: Cached intermediates for already-completed exports ONLY
    if (completedOutputPaths.isNotEmpty) {
      tiersCleaned.add('3. Completed Export Cached Intermediates');
      final outDirObj = Directory(outputDirectory);
      if (outDirObj.existsSync()) {
        const intermediateTags = [
          '_edl_',
          '_flag_patch',
          '_vocals_only',
          '_music_only',
          '_voice_',
          '_reverb_',
          '_pitch_',
          '_faded',
          '_8d_audio',
          '_wide_3d',
          '_panned',
          '_podcast_leveled',
        ];
        try {
          for (final ent in outDirObj.listSync()) {
            if (ent is! File) continue;
            final lower = p.basename(ent.path).toLowerCase();
            final isIntermediate =
                intermediateTags.any((tag) => lower.contains(tag));
            if (isIntermediate) {
              safeDeleteFile(ent);
            }
          }
        } catch (_) {}
      }
    }

    final afterGb = await getAvailableDriveSpaceGb(outputDirectory) ?? beforeGb;
    return StorageCleanupReport(
      freeGbBefore: beforeGb,
      freeGbAfter: afterGb,
      filesDeleted: deletedFiles,
      mbFreed: freedBytes / (1024.0 * 1024.0),
      tiersCleaned: tiersCleaned,
    );
  }
}
