import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/style_blueprint.dart';

/// Local JSON storage for REA Video Style Blueprints.
///
/// Files live under `%LOCALAPPDATA%/FFmpegStudioPro/style_blueprints/<id>.json`
/// (same app-data convention as Rule Books, Skills & Project Templates).
/// Corrupted JSON files are skipped gracefully so the library never crashes.
class StyleBlueprintStorage {
  StyleBlueprintStorage._();

  static String get _baseDir {
    final base = Platform.environment['LOCALAPPDATA']?.trim().isNotEmpty == true
        ? Platform.environment['LOCALAPPDATA']!.trim()
        : (Platform.environment['USERPROFILE']?.trim().isNotEmpty == true
            ? Platform.environment['USERPROFILE']!.trim()
            : Directory.systemTemp.path);
    return p.join(base, 'FFmpegStudioPro', 'style_blueprints');
  }

  static Directory get directory {
    final dir = Directory(_baseDir);
    if (!dir.existsSync()) {
      try {
        dir.createSync(recursive: true);
      } catch (_) {}
    }
    return dir;
  }

  static Directory _ensureDir() {
    final dir = directory;
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  static String _safeId(String id) {
    final clean = id.trim().replaceAll(RegExp(r'[^\w\-]+'), '_');
    return clean.isEmpty ? 'style_${DateTime.now().millisecondsSinceEpoch}' : clean;
  }

  /// Saves (or overwrites) a blueprint atomically and returns it.
  static Future<StyleBlueprint> save(StyleBlueprint blueprint) async {
    final dir = _ensureDir();
    final safeId = _safeId(blueprint.id);
    final normalized = blueprint.id == safeId
        ? blueprint
        : blueprint.copyWith(id: safeId);
    final target = File(p.join(dir.path, '$safeId.json'));
    final temp = File('${target.path}.tmp');
    final payload = const JsonEncoder.withIndent('  ').convert(normalized.toJson());
    await temp.writeAsString(payload, encoding: utf8, flush: true);
    try {
      if (await target.exists()) await target.delete();
      await temp.rename(target.path);
    } catch (_) {
      // Fallback for locked/odd filesystems: direct write.
      await target.writeAsString(payload, encoding: utf8, flush: true);
      try {
        if (await temp.exists()) await temp.delete();
      } catch (_) {}
    }
    return normalized;
  }

  /// Loads one blueprint by id. Returns null if missing or corrupted.
  static Future<StyleBlueprint?> load(String id) async {
    try {
      final file = File(p.join(directory.path, '${_safeId(id)}.json'));
      if (!await file.exists()) return null;
      final raw = await file.readAsString(encoding: utf8);
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return StyleBlueprint.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  /// Lists all valid blueprints, newest first. Corrupted files are ignored.
  static Future<List<StyleBlueprint>> list({bool newestFirst = true}) async {
    final out = <StyleBlueprint>[];
    try {
      final dir = directory;
      if (!await dir.exists()) return out;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (!name.toLowerCase().endsWith('.json')) continue;
        try {
          final raw = await entity.readAsString(encoding: utf8);
          final decoded = jsonDecode(raw);
          if (decoded is! Map) continue;
          final bp = StyleBlueprint.fromJson(Map<String, dynamic>.from(decoded));
          if (bp.id.trim().isEmpty) continue;
          out.add(bp);
        } catch (_) {
          // Skip corrupted JSON file gracefully.
        }
      }
    } catch (_) {
      // Storage folder unreadable — return whatever was parsed.
    }
    out.sort((a, b) {
      final c = b.createdAt.compareTo(a.createdAt);
      return newestFirst ? c : -c;
    });
    return out;
  }

  /// Deletes a blueprint file. Missing files are ignored.
  static Future<void> delete(String id) async {
    try {
      final file = File(p.join(directory.path, '${_safeId(id)}.json'));
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  static String pathForDebug(String id) =>
      p.join(directory.path, '${_safeId(id)}.json');
}
