import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

class BatchThumbnailCancellation {
  bool isCancelled = false;

  void cancel() => isCancelled = true;
}

class BatchThumbnailExportResult {
  final int exportedCount;
  final bool wasCancelled;
  final List<String> paths;

  const BatchThumbnailExportResult({
    required this.exportedCount,
    required this.wasCancelled,
    required this.paths,
  });
}

class BatchThumbnailService {
  static List<Map<String, String>> parseInput(
    String input, {
    required bool csv,
  }) {
    if (!csv) {
      return input
          .split(RegExp(r'\r\n?|\n'))
          .map((line) => line.trimRight())
          .where((line) => line.trim().isNotEmpty)
          .map((line) => <String, String>{'text': line})
          .toList();
    }

    final records = _parseCsv(input);
    if (records.length < 2) return const [];
    final headers = records.first
        .map((header) => header.trim().replaceFirst('\uFEFF', ''))
        .toList();
    if (headers.isEmpty || headers.every((header) => header.isEmpty)) {
      return const [];
    }
    return records.skip(1).where((row) {
      return row.any((cell) => cell.trim().isNotEmpty);
    }).map((row) {
      final fields = <String, String>{};
      for (var i = 0; i < headers.length; i++) {
        final header = headers[i];
        if (header.isEmpty) continue;
        fields.putIfAbsent(
          header,
          () => i < row.length ? row[i] : '',
        );
      }
      return fields;
    }).toList();
  }

  static String replacePlaceholders(
    String template,
    Map<String, String> values,
  ) {
    var result = template;
    for (final entry in values.entries) {
      final key = RegExp.escape(entry.key);
      result = result.replaceAll(
        RegExp(r'\{\{\s*' + key + r'\s*\}\}', caseSensitive: false),
        entry.value,
      );
      result = result.replaceAll(
        RegExp(r'\$\{\s*' + key + r'\s*\}', caseSensitive: false),
        entry.value,
      );
      result = result.replaceAll(
        RegExp(r'\[\[\s*' + key + r'\s*\]\]', caseSensitive: false),
        entry.value,
      );
    }
    return result;
  }

  static Future<BatchThumbnailExportResult> exportRows({
    required List<Map<String, String>> rows,
    required String outputDirectory,
    required String filePrefix,
    required Future<Uint8List> Function(Map<String, String> row, int index)
        renderRow,
    required BatchThumbnailCancellation cancellation,
    void Function(int completed, int total, String path)? onProgress,
  }) async {
    final paths = <String>[];
    for (var i = 0; i < rows.length; i++) {
      if (cancellation.isCancelled) break;
      final bytes = await renderRow(rows[i], i);
      final basePath = p.join(
        outputDirectory,
        fileNameForRow(rows[i], i, prefix: filePrefix),
      );
      var filePath = basePath;
      var suffix = 2;
      while (await File(filePath).exists()) {
        final baseName = p.basenameWithoutExtension(basePath);
        filePath = p.join(
          outputDirectory,
          '${baseName}_$suffix.png',
        );
        suffix++;
      }
      await File(filePath).writeAsBytes(bytes, flush: true);
      paths.add(filePath);
      onProgress?.call(paths.length, rows.length, filePath);
    }
    return BatchThumbnailExportResult(
      exportedCount: paths.length,
      wasCancelled: cancellation.isCancelled,
      paths: paths,
    );
  }

  static String fileNameForRow(
    Map<String, String> row,
    int index, {
    String prefix = '',
  }) {
    String? title;
    for (final entry in row.entries) {
      if (entry.key.toLowerCase() == 'title' && entry.value.trim().isNotEmpty) {
        title = entry.value;
        break;
      }
    }
    if (title == null || title.trim().isEmpty) {
      title = row['text'];
    }
    if (title == null || title.trim().isEmpty) {
      for (final entry in row.entries) {
        if (entry.key.toLowerCase() != 'index' &&
            entry.value.trim().isNotEmpty) {
          title = entry.value;
          break;
        }
      }
    }
    final safeTitle = _safeFileName(title ?? 'thumbnail');
    final safePrefix = prefix.trim().isEmpty ? '' : '${_safeFileName(prefix)}_';
    final number = (index + 1).toString().padLeft(3, '0');
    return '${safePrefix}${safeTitle}_$number.png';
  }

  static String _safeFileName(String value) {
    var safe = value
        .trim()
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'[. ]+$'), '');
    if (safe.length > 90) safe = safe.substring(0, 90);
    if (safe.isEmpty) return 'thumbnail';
    if (RegExp(r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])$', caseSensitive: false)
        .hasMatch(safe)) {
      safe = '_$safe';
    }
    return safe;
  }

  static List<List<String>> _parseCsv(String input) {
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var quoted = false;
    for (var i = 0; i < input.length; i++) {
      final char = input[i];
      if (quoted) {
        if (char == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            quoted = false;
          }
        } else {
          cell.write(char);
        }
        continue;
      }
      if (char == '"' && cell.length == 0) {
        quoted = true;
      } else if (char == ',') {
        row.add(cell.toString());
        cell.clear();
      } else if (char == '\n' || char == '\r') {
        if (char == '\r' && i + 1 < input.length && input[i + 1] == '\n') {
          i++;
        }
        row.add(cell.toString());
        cell.clear();
        rows.add(row);
        row = <String>[];
      } else {
        cell.write(char);
      }
    }
    if (cell.length > 0 || row.isNotEmpty) {
      row.add(cell.toString());
      rows.add(row);
    }
    return rows;
  }
}
