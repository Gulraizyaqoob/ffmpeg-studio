import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

class ToolPreferencesService {
  ToolPreferencesService._();

  static final ValueNotifier<Set<String>> pinnedToolIds =
      ValueNotifier<Set<String>>(<String>{});
  static Future<void>? _loadFuture;

  static Future<void> ensureLoaded() =>
      _loadFuture ??= _loadPinnedTools();

  static Future<void> _loadPinnedTools() async {
    try {
      final file = _preferencesFile();
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is List) {
        pinnedToolIds.value = decoded.whereType<String>().toSet();
      }
    } on FormatException catch (error) {
      debugPrint('Ignoring invalid tool preferences: $error');
    } on FileSystemException catch (error) {
      debugPrint('Unable to load tool preferences: $error');
    }
  }

  static Future<void> setPinned(String id, bool pinned) async {
    await ensureLoaded();
    final next = Set<String>.from(pinnedToolIds.value);
    if (pinned) {
      next.add(id);
    } else {
      next.remove(id);
    }
    pinnedToolIds.value = next;
    final file = _preferencesFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(next.toList()..sort()), flush: true);
  }

  static File _preferencesFile() {
    final base = Platform.isWindows
        ? (Platform.environment['APPDATA'] ?? Directory.systemTemp.path)
        : p.join(
            Platform.environment['HOME'] ?? Directory.systemTemp.path,
            '.config',
          );
    return File(p.join(base, 'ffmpeg_studio', 'tool_preferences.json'));
  }
}
