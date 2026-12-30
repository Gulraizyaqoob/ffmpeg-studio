import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/motion_text_template.dart';

class MotionTextTemplateStore {
  MotionTextTemplateStore._();

  static String get _directory {
    final appData = Platform.environment['LOCALAPPDATA']?.trim();
    if (Platform.isWindows && appData != null && appData.isNotEmpty) {
      return p.join(appData, 'ffmpeg_studio');
    }
    final home = Platform.environment['HOME']?.trim() ??
        Platform.environment['USERPROFILE']?.trim();
    if (home == null || home.isEmpty) {
      throw StateError('Could not resolve writable template storage.');
    }
    return p.join(home, '.config', 'ffmpeg_studio');
  }

  static File get _file => File(p.join(_directory, 'motion_text_templates.json'));

  static Future<({List<MotionTextTemplate> templates, Set<String> favorites})>
      load() async {
    final file = _file;
    if (!await file.exists()) {
      return (templates: <MotionTextTemplate>[], favorites: <String>{});
    }
    final decoded = jsonDecode(await file.readAsString(encoding: utf8));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Saved motion templates are not a JSON object.');
    }
    final templates = (decoded['templates'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => MotionTextTemplate.fromJson(
              Map<String, dynamic>.from(item),
            ))
        .where((template) => template.id.isNotEmpty)
        .toList();
    final favorites = (decoded['favorites'] as List<dynamic>? ?? const [])
        .map((item) => item.toString())
        .toSet();
    return (templates: templates, favorites: favorites);
  }

  static Future<void> save({
    required List<MotionTextTemplate> templates,
    required Set<String> favorites,
  }) async {
    final file = _file;
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'version': 1,
        'templates': templates.map((template) => template.toJson()).toList(),
        'favorites': favorites.toList()..sort(),
      }),
      encoding: utf8,
      flush: true,
    );
    if (await file.exists()) await file.delete();
    await temp.rename(file.path);
  }
}
