import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'ffmpeg_service.dart';

class AutosaveVersionEntry {
  final String path;
  final DateTime savedAt;
  final int sizeBytes;

  const AutosaveVersionEntry({
    required this.path,
    required this.savedAt,
    required this.sizeBytes,
  });

  String get formattedSize {
    if (sizeBytes < 1024) return '${sizeBytes}B';
    return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
  }
}

class RecentProjectEntry {
  final String name;
  final String path;
  final DateTime lastOpened;

  const RecentProjectEntry({
    required this.name,
    required this.path,
    required this.lastOpened,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'path': path,
        'lastOpened': lastOpened.toIso8601String(),
      };

  factory RecentProjectEntry.fromJson(Map<String, dynamic> j) =>
      RecentProjectEntry(
        name: (j['name'] ?? 'Project').toString(),
        path: (j['path'] ?? '').toString(),
        lastOpened: DateTime.tryParse((j['lastOpened'] ?? '').toString()) ??
            DateTime.now(),
      );
}

/// Handles Auto-Save Crash Recovery, Recent Projects History, Protected Working SRT Copies, and 1-Click 720p Proxies.
class ProjectRecoveryService {
  static final Map<String, String> _proxyToOriginal = {};
  static final Map<String, String> _originalToProxy = {};
  static bool _proxyMapLoaded = false;

  static final Map<String, String> _workingSrtToOriginal = {};

  static String get _appDataRoot {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = p.join(appData, 'FFmpegStudioPro');
    Directory(dir).createSync(recursive: true);
    return dir;
  }

  static String get autosavePath => p.join(_appDataRoot, 'autosave.ffproj');
  static String get _autosaveHistoryDirPath {
    final dir = p.join(_appDataRoot, 'autosaves');
    Directory(dir).createSync(recursive: true);
    return dir;
  }

  /// Writes main autosave.ffproj AND stores up to 5 rolling timestamped history snapshots.
  static Future<void> saveAutosaveSnapshot(
    Future<void> Function(String targetPath) writer, {
    int maxVersions = 5,
  }) async {
    await writer(autosavePath);
    try {
      final histDir = Directory(_autosaveHistoryDirPath);
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final versionPath = p.join(histDir.path, 'autosave_v_$stamp.ffproj');
      await File(autosavePath).copy(versionPath);

      final existing = histDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.ffproj'))
          .toList()
        ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      if (existing.length > maxVersions) {
        for (int i = maxVersions; i < existing.length; i++) {
          try {
            existing[i].deleteSync();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// Returns all available Auto-Save history versions (newest first).
  static List<AutosaveVersionEntry> listAutosaveVersions() {
    final results = <AutosaveVersionEntry>[];
    try {
      final histDir = Directory(_autosaveHistoryDirPath);
      if (histDir.existsSync()) {
        for (final ent in histDir.listSync().whereType<File>()) {
          if (!ent.path.toLowerCase().endsWith('.ffproj')) continue;
          final len = ent.lengthSync();
          if (len > 20) {
            results.add(AutosaveVersionEntry(
              path: ent.path,
              savedAt: ent.lastModifiedSync(),
              sizeBytes: len,
            ));
          }
        }
      }
      final mainFile = File(autosavePath);
      if (mainFile.existsSync() && mainFile.lengthSync() > 20) {
        final mainMod = mainFile.lastModifiedSync();
        final alreadyNear = results.any(
            (e) => (e.savedAt.difference(mainMod).inSeconds).abs() <= 2);
        if (!alreadyNear) {
          results.add(AutosaveVersionEntry(
            path: mainFile.path,
            savedAt: mainMod,
            sizeBytes: mainFile.lengthSync(),
          ));
        }
      }
      results.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    } catch (_) {}
    return results;
  }

  // ===========================================================================
  // IMAGE STUDIO (.fspimg) 60-SECOND AUTO-SAVE & CRASH RECOVERY (5 SNAPSHOTS)
  // ===========================================================================
  static String get imageAutosavePath =>
      p.join(_appDataRoot, 'autosave_image.fspimg');

  static String get _imageAutosaveHistoryDirPath {
    final dir = p.join(_appDataRoot, 'image_autosaves');
    Directory(dir).createSync(recursive: true);
    return dir;
  }

  /// Atomically writes autosave_image.fspimg (safe against power-cut mid-write)
  /// AND stores up to [maxVersions] rolling timestamped .fspimg snapshots.
  static Future<void> saveImageAutosaveSnapshot(
    Future<void> Function(String targetPath) writer, {
    int maxVersions = 5,
  }) async {
    final tmpPath = '$imageAutosavePath.tmp';
    await writer(tmpPath);
    final tmpFile = File(tmpPath);
    if (tmpFile.existsSync() && tmpFile.lengthSync() > 20) {
      final destFile = File(imageAutosavePath);
      if (destFile.existsSync()) {
        try {
          destFile.deleteSync();
        } catch (_) {}
      }
      tmpFile.renameSync(imageAutosavePath);
    }
    try {
      final histDir = Directory(_imageAutosaveHistoryDirPath);
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final versionPath = p.join(histDir.path, 'autosave_img_$stamp.fspimg');
      if (File(imageAutosavePath).existsSync()) {
        await File(imageAutosavePath).copy(versionPath);
      }

      final existing = histDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.fspimg'))
          .toList()
        ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      if (existing.length > maxVersions) {
        for (int i = maxVersions; i < existing.length; i++) {
          try {
            existing[i].deleteSync();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// Returns all available Image Studio Auto-Save history versions (newest first).
  static List<AutosaveVersionEntry> listImageAutosaveVersions() {
    final results = <AutosaveVersionEntry>[];
    try {
      final histDir = Directory(_imageAutosaveHistoryDirPath);
      if (histDir.existsSync()) {
        for (final ent in histDir.listSync().whereType<File>()) {
          if (!ent.path.toLowerCase().endsWith('.fspimg')) continue;
          final len = ent.lengthSync();
          if (len > 20) {
            results.add(AutosaveVersionEntry(
              path: ent.path,
              savedAt: ent.lastModifiedSync(),
              sizeBytes: len,
            ));
          }
        }
      }
      final mainFile = File(imageAutosavePath);
      if (mainFile.existsSync() && mainFile.lengthSync() > 20) {
        final mainMod = mainFile.lastModifiedSync();
        final alreadyNear = results
            .any((e) => (e.savedAt.difference(mainMod).inSeconds).abs() <= 2);
        if (!alreadyNear) {
          results.add(AutosaveVersionEntry(
            path: mainFile.path,
            savedAt: mainMod,
            sizeBytes: mainFile.lengthSync(),
          ));
        }
      }
      results.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    } catch (_) {}
    return results;
  }

  static bool hasImageAutosave() {
    try {
      final f = File(imageAutosavePath);
      return f.existsSync() && f.lengthSync() > 20;
    } catch (_) {
      return false;
    }
  }

  static DateTime? imageAutosaveLastModified() {
    try {
      final f = File(imageAutosavePath);
      if (!f.existsSync()) return null;
      return f.lastModifiedSync();
    } catch (_) {
      return null;
    }
  }

  static void clearImageAutosave() {
    try {
      final f = File(imageAutosavePath);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  static String get _recentFilePath =>
      p.join(_appDataRoot, 'recent_projects.json');
  static String get _proxyMapFilePath => p.join(_appDataRoot, 'proxy_map.json');
  static String get _proxiesDirPath {
    final dir = p.join(_appDataRoot, 'proxies');
    Directory(dir).createSync(recursive: true);
    return dir;
  }

  static String get _workingSrtDirPath {
    final dir = p.join(_appDataRoot, 'working_srt');
    Directory(dir).createSync(recursive: true);
    return dir;
  }

  static void _ensureProxyMapLoaded() {
    if (_proxyMapLoaded) return;
    _proxyMapLoaded = true;
    try {
      final f = File(_proxyMapFilePath);
      if (!f.existsSync()) return;
      final decoded = jsonDecode(f.readAsStringSync(encoding: utf8));
      if (decoded is Map) {
        decoded.forEach((proxy, orig) {
          final pStr = proxy.toString();
          final oStr = orig.toString();
          if (pStr.isNotEmpty &&
              oStr.isNotEmpty &&
              File(pStr).existsSync() &&
              File(oStr).existsSync()) {
            _proxyToOriginal[pStr] = oStr;
            _originalToProxy[oStr] = pStr;
          }
        });
      }
    } catch (_) {}
  }

  static void _persistProxyMap() {
    try {
      File(_proxyMapFilePath).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(_proxyToOriginal),
        encoding: utf8,
      );
    } catch (_) {}
  }

  /// Copies an imported external `.srt` into a safe working folder so timeline edits
  /// NEVER overwrite the user's original `.srt` on disk unless they explicitly click Save SRT!
  static Future<String> createWorkingSrtCopy(String originalSrtPath) async {
    final workingDir = _workingSrtDirPath;
    if (p.isWithin(workingDir, originalSrtPath)) {
      return originalSrtPath;
    }
    final safeHash = originalSrtPath.hashCode.abs();
    final base = p.basenameWithoutExtension(originalSrtPath);
    final workingPath = p.join(workingDir, '${base}_work_$safeHash.srt');
    await File(originalSrtPath).copy(workingPath);
    _workingSrtToOriginal[workingPath] = originalSrtPath;
    return workingPath;
  }

  static String? resolveOriginalSrtPath(String? workingPath) {
    if (workingPath == null || workingPath.isEmpty) return null;
    return _workingSrtToOriginal[workingPath];
  }

  static bool hasAutosave() {
    try {
      final f = File(autosavePath);
      return f.existsSync() && f.lengthSync() > 20;
    } catch (_) {
      return false;
    }
  }

  static DateTime? autosaveLastModified() {
    try {
      final f = File(autosavePath);
      if (!f.existsSync()) return null;
      return f.lastModifiedSync();
    } catch (_) {
      return null;
    }
  }

  static void clearAutosave() {
    try {
      final f = File(autosavePath);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  static List<RecentProjectEntry> loadRecentProjects() {
    try {
      final f = File(_recentFilePath);
      if (!f.existsSync()) return const [];
      final decoded = jsonDecode(f.readAsStringSync(encoding: utf8));
      if (decoded is! List) return const [];
      final list = <RecentProjectEntry>[];
      for (final item in decoded) {
        if (item is Map) {
          final entry = RecentProjectEntry.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (entry.path.isNotEmpty && File(entry.path).existsSync()) {
            list.add(entry);
          }
        }
      }
      list.sort((a, b) => b.lastOpened.compareTo(a.lastOpened));
      return list.take(8).toList();
    } catch (_) {
      return const [];
    }
  }

  static void recordRecentProject(String filePath) {
    if (filePath.isEmpty || filePath == autosavePath) return;
    try {
      final existing = loadRecentProjects()
          .where((e) => e.path.toLowerCase() != filePath.toLowerCase())
          .toList();
      existing.insert(
        0,
        RecentProjectEntry(
          name: p.basenameWithoutExtension(filePath),
          path: filePath,
          lastOpened: DateTime.now(),
        ),
      );
      final trimmed = existing.take(8).toList();
      File(_recentFilePath).writeAsStringSync(
        const JsonEncoder.withIndent('  ')
            .convert(trimmed.map((e) => e.toJson()).toList()),
        encoding: utf8,
      );
    } catch (_) {}
  }

  static void removeRecentProject(String filePath) {
    try {
      final existing = loadRecentProjects()
          .where((e) => e.path.toLowerCase() != filePath.toLowerCase())
          .toList();
      File(_recentFilePath).writeAsStringSync(
        const JsonEncoder.withIndent('  ')
            .convert(existing.map((e) => e.toJson()).toList()),
        encoding: utf8,
      );
    } catch (_) {}
  }

  /// Generates a fast, lightweight 720p H.264 proxy for smooth editing on Core i5 laptops.
  /// Original high-res file is automatically remembered (and persisted) for final export!
  static Future<String> createProxy720p(String originalPath) async {
    _ensureProxyMapLoaded();
    final existing = _originalToProxy[originalPath];
    if (existing != null && File(existing).existsSync()) return existing;

    final safeHash = originalPath.hashCode.abs();
    final base = p.basenameWithoutExtension(originalPath);
    final proxyPath = p.join(_proxiesDirPath, '${base}_proxy720_$safeHash.mp4');

    if (!File(proxyPath).existsSync() || File(proxyPath).lengthSync() < 1024) {
      final res = await Process.run(FFmpegService.ffmpegPath, [
        '-y',
        '-i',
        originalPath,
        '-vf',
        'scale=-2:720:flags=bilinear',
        '-c:v',
        'libx264',
        '-preset',
        'ultrafast',
        '-crf',
        '26',
        '-c:a',
        'aac',
        '-b:a',
        '128k',
        '-movflags',
        '+faststart',
        proxyPath,
      ]);
      if (res.exitCode != 0 || !File(proxyPath).existsSync()) {
        throw Exception('Proxy creation failed: ${res.stderr}');
      }
    }

    _proxyToOriginal[proxyPath] = originalPath;
    _originalToProxy[originalPath] = proxyPath;
    _persistProxyMap();
    return proxyPath;
  }

  static String resolveOriginalForExport(String path) {
    _ensureProxyMapLoaded();
    return _proxyToOriginal[path] ?? path;
  }
}
