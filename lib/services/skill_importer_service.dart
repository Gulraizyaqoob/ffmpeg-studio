import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../models/documentary_project.dart';

/// Imports any `SKILL.md` file or `.zip` archive containing a `SKILL.md`,
/// parses YAML frontmatter (`name`, `description`), Locked Visual Style block,
/// step instructions, and rules into a local JSON [WorkflowSkillTemplate].
class SkillImporterService {
  static List<WorkflowSkillTemplate> _cache = [];
  static bool _loaded = false;

  static Directory get skillsDir {
    final base = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(base, 'FFmpegStudioPro', 'workflow_skills'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  static List<WorkflowSkillTemplate> listSkills() {
    if (!_loaded) {
      _loaded = true;
      _reloadFromDisk();
    }
    return List.unmodifiable(_cache);
  }

  static WorkflowSkillTemplate? byId(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final s in listSkills()) {
      if (s.id == id) return s;
    }
    return null;
  }

  static void _reloadFromDisk() {
    final list = <WorkflowSkillTemplate>[];
    try {
      for (final ent in skillsDir.listSync()) {
        if (ent is! File || !ent.path.toLowerCase().endsWith('.json')) continue;
        try {
          final decoded = jsonDecode(ent.readAsStringSync(encoding: utf8));
          if (decoded is Map) {
            list.add(
              WorkflowSkillTemplate.fromJson(Map<String, dynamic>.from(decoded)),
            );
          }
        } catch (_) {}
      }
    } catch (_) {}
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _cache = list;
  }

  static void deleteSkill(String id) {
    try {
      final f = File(p.join(skillsDir.path, '${_slug(id)}.json'));
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
    _reloadFromDisk();
  }

  /// Imports a `.md` (`SKILL.md`) or `.zip` containing `SKILL.md` and saves it locally.
  static Future<WorkflowSkillTemplate> importSkillFile(String filePath) async {
    final file = File(filePath);
    if (!file.existsSync()) {
      throw Exception('Selected skill file does not exist.');
    }

    final ext = p.extension(filePath).toLowerCase();
    String markdownContent;
    String sourceLabel = p.basename(filePath);

    if (ext == '.zip') {
      final tempDir = await Directory.systemTemp.createTemp('ff_skill_zip_');
      try {
        final psPath = filePath.replaceAll("'", "''");
        final psDest = tempDir.path.replaceAll("'", "''");
        final res = await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          "Expand-Archive -LiteralPath '$psPath' -DestinationPath '$psDest' -Force",
        ]);
        if (res.exitCode != 0) {
          throw Exception('Could not extract ZIP archive: ${res.stderr}');
        }
        File? skillMd;
        for (final ent in tempDir.listSync(recursive: true)) {
          if (ent is File && p.basename(ent.path).toLowerCase() == 'skill.md') {
            skillMd = ent;
            break;
          }
        }
        skillMd ??= tempDir
            .listSync(recursive: true)
            .whereType<File>()
            .firstWhere(
              (f) => f.path.toLowerCase().endsWith('.md'),
              orElse: () => throw Exception(
                'No SKILL.md (or .md file) found inside the selected ZIP archive.',
              ),
            );
        sourceLabel = '${p.basename(filePath)} (${p.basename(skillMd.path)})';
        markdownContent = utf8.decode(
          await skillMd.readAsBytes(),
          allowMalformed: true,
        );
      } finally {
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      }
    } else if (ext == '.md' || ext == '.txt') {
      markdownContent = utf8.decode(
        await file.readAsBytes(),
        allowMalformed: true,
      );
    } else {
      throw Exception('Unsupported file type "$ext". Choose a SKILL.md or .zip file.');
    }

    final parsed = parseSkillMarkdown(
      markdownContent,
      fallbackName: p.basenameWithoutExtension(filePath),
      sourceFileName: sourceLabel,
    );

    final outFile = File(p.join(skillsDir.path, '${parsed.id}.json'));
    await outFile.writeAsString(parsed.toPrettyJson(), encoding: utf8);
    _loaded = true;
    _reloadFromDisk();
    return parsed;
  }

  /// Parses frontmatter (`name`, `description`), Locked Visual Style block,
  /// step instructions, and rules while stripping hardcoded foreign-language locks
  /// so the user's Narration Language override always wins.
  static WorkflowSkillTemplate parseSkillMarkdown(
    String rawMarkdown, {
    String fallbackName = 'Imported Workflow Skill',
    String sourceFileName = 'SKILL.md',
  }) {
    var body = rawMarkdown.replaceAll('\r\n', '\n').trim();
    String name = fallbackName;
    String description = '';

    // 1. Parse YAML frontmatter if present
    final fmMatch = RegExp(r'^---\n([\s\S]*?)\n---\s*\n?').firstMatch(body);
    if (fmMatch != null) {
      final fm = fmMatch.group(1) ?? '';
      body = body.substring(fmMatch.end).trim();
      for (final line in fm.split('\n')) {
        final idx = line.indexOf(':');
        if (idx <= 0) continue;
        final key = line.substring(0, idx).trim().toLowerCase();
        var val = line.substring(idx + 1).trim();
        if ((val.startsWith('"') && val.endsWith('"')) ||
            (val.startsWith("'") && val.endsWith("'"))) {
          val = val.substring(1, val.length - 1).trim();
        }
        if (key == 'name' && val.isNotEmpty) name = val;
        if (key == 'description' && val.isNotEmpty) description = val;
      }
    }

    // Remove any non-Latin Devanagari script if present in third-party skill files
    body = _stripDisallowedLanguageLocks(body);

    // 2. Extract Locked Visual Style block
    String lockedStyle = '';
    final styleHeadingRx = RegExp(
      r'(?:^|\n)#{1,4}\s*[^\n]*(?:locked\s+visual\s+style|visual\s+style\s+preset|visual\s+style)[^\n]*\n([\s\S]*?)(?=\n#{1,4}\s|$)',
      caseSensitive: false,
    );
    final styleMatch = styleHeadingRx.firstMatch(body);
    if (styleMatch != null) {
      final section = (styleMatch.group(1) ?? '').trim();
      final fenced = RegExp(r'```[^\n]*\n([\s\S]*?)```').firstMatch(section);
      final quoted = RegExp(r'>\s*(.+)').allMatches(section).map((m) => m.group(1)!.trim()).join(' ');
      if (fenced != null && (fenced.group(1) ?? '').trim().isNotEmpty) {
        lockedStyle = fenced.group(1)!.trim().replaceAll(RegExp(r'\s+'), ' ');
      } else if (quoted.isNotEmpty) {
        lockedStyle = quoted.replaceAll(RegExp(r'\s+'), ' ');
      } else {
        final firstPara = section
            .split('\n\n')
            .map((e) => e.replaceAll(RegExp(r'^[-*]\s*'), '').trim())
            .firstWhere((e) => e.length >= 25, orElse: () => '');
        lockedStyle = firstPara.replaceAll(RegExp(r'\s+'), ' ');
      }
    }
    if (lockedStyle.isEmpty) {
      lockedStyle = DocumentaryProject.defaultLockedVisualStyle;
    }

    // 3. Extract step instructions & rules
    final steps = <String>[];
    final rules = <String>[];
    String currentSection = '';
    for (final rawLine in body.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#')) {
        currentSection = line.replaceAll(RegExp(r'^#+\s*'), '').trim();
        if (RegExp(r'step\s*\d|phase\s*\d', caseSensitive: false)
            .hasMatch(currentSection)) {
          steps.add(currentSection);
        }
        continue;
      }
      if (line.startsWith('- ') || line.startsWith('* ')) {
        final item = line.substring(2).trim();
        if (item.length < 6) continue;
        final secLower = currentSection.toLowerCase();
        if (secLower.contains('rule') ||
            secLower.contains('constraint') ||
            secLower.contains('guideline')) {
          rules.add(item);
        } else if (secLower.contains('step') || secLower.contains('workflow')) {
          steps.add(item);
        } else if (rules.length < 10) {
          rules.add(item);
        }
      } else if (RegExp(r'^\d+\.\s+').hasMatch(line)) {
        final item = line.replaceFirst(RegExp(r'^\d+\.\s+'), '').trim();
        if (item.length >= 6) steps.add(item);
      }
    }

    final cleanName = _stripDisallowedLanguageLocks(name).trim();
    final cleanDesc = _stripDisallowedLanguageLocks(description).trim();
    final id = _slug(cleanName.isEmpty ? fallbackName : cleanName);

    return WorkflowSkillTemplate(
      id: id,
      name: cleanName.isEmpty ? fallbackName : cleanName,
      description: cleanDesc,
      lockedVisualStyle: lockedStyle,
      stepInstructions: steps.take(15).toList(),
      rules: rules.take(15).toList(),
      sourceFileName: sourceFileName,
      importedAtIso: DateTime.now().toIso8601String(),
    );
  }

  static String _stripDisallowedLanguageLocks(String input) {
    // Strip non-Latin Devanagari script blocks from third-party skill files
    return input.replaceAll(RegExp(r'[\u0900-\u097F]+'), '');
  }

  static String _slug(String raw) {
    final s = raw
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return s.isEmpty ? 'skill_${DateTime.now().millisecondsSinceEpoch}' : s;
  }
}
