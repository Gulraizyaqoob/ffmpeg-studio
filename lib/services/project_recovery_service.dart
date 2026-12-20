import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'ffmpeg_service.dart';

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

/// Handles Auto-Save Crash Recovery, Recent Projects History, and 1-Click 720p Proxies.
class ProjectRecoveryService {
  static final Map<String, String> _proxyToOriginal = {};
  static final Map<String, String> _originalToProxy = {};

  static String get _appDataRoot {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = p.join(appData, 'FFmpegStudioPro');
    Directory(dir).createSync(recursive: true);
    return dir;
  }

  static String get autosavePath => p.join(_appDataRoot, 'autosave.ffproj');
  static String get _recentFilePath =>
      p.join(_appDataRoot, 'recent_projects.json');
  static String get _proxiesDirPath {
    final dir = p.join(_appDataRoot, 'proxies');
    Directory(dir).createSync(recursive: true);
    return dir;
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
  /// Original high-res file is automatically remembered for final export!
  static Future<String> createProxy720p(String originalPath) async {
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
    return proxyPath;
  }

  static String resolveOriginalForExport(String path) =>
      _proxyToOriginal[path] ?? path;
}
