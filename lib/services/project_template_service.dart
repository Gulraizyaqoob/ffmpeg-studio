import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../models/project_template.dart';

class ProjectTemplateService {
  static File get _templatesFile {
    final root = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(root, 'FFmpegStudioPro'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'project_templates.json'));
  }

  static Future<List<ProjectTemplate>> loadTemplates() async {
    final file = _templatesFile;
    if (!await file.exists()) return <ProjectTemplate>[];
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! List) {
      throw const FormatException('Project templates file must contain a list.');
    }
    return decoded
        .whereType<Map>()
        .map((item) =>
            ProjectTemplate.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  static Future<void> saveTemplate(ProjectTemplate template) async {
    final templates = await loadTemplates();
    final index = templates.indexWhere((item) => item.id == template.id);
    if (index < 0) {
      templates.add(template);
    } else {
      templates[index] = template;
    }
    await _write(templates);
  }

  static Future<void> renameTemplate(String id, String name) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError.value(name, 'name');
    final templates = await loadTemplates();
    final index = templates.indexWhere((item) => item.id == id);
    if (index < 0) throw StateError('Project template no longer exists.');
    templates[index] = templates[index].copyWith(name: cleanName);
    await _write(templates);
  }

  static Future<void> deleteTemplate(String id) async {
    final templates = await loadTemplates();
    final count = templates.length;
    templates.removeWhere((item) => item.id == id);
    if (templates.length == count) {
      throw StateError('Project template no longer exists.');
    }
    await _write(templates);
  }

  static Future<void> _write(List<ProjectTemplate> templates) async {
    final file = _templatesFile;
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      const JsonEncoder.withIndent('  ')
          .convert(templates.map((item) => item.toJson()).toList()),
      encoding: utf8,
      flush: true,
    );
    if (await file.exists()) await file.delete();
    await temp.rename(file.path);
  }
}
