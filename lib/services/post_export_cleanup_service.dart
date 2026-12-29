import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

class PostExportCleanupService {
  static const int minimumExportBytes = 500 * 1024;
  static const int _maxAttempts = 3;

  static File get _pendingFile {
    final base = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    return File(p.join(base, 'FFmpegStudioPro', 'pending_cleanup.json'));
  }

  static bool isValidExport(String outputPath) {
    try {
      final output = File(outputPath);
      return output.existsSync() && output.lengthSync() > minimumExportBytes;
    } on FileSystemException catch (error) {
      stderr.writeln('Could not validate exported MP4: $error');
      return false;
    }
  }

  static Future<bool> cleanupJobDirectory(
    String jobDirectory, {
    required String outputPath,
    required int ffmpegExitCode,
    Future<void> Function()? beforeDelete,
  }) async {
    if (ffmpegExitCode != 0) {
      throw StateError('Temporary assets can only be deleted after FFmpeg succeeds.');
    }
    if (!isValidExport(outputPath)) {
      throw StateError(
        'Temporary assets were kept because the exported MP4 is missing or smaller than 500 KB.',
      );
    }
    final path = p.normalize(jobDirectory);
    final protectedOutput = p.normalize(outputPath);
    if (!_isManagedAutoDocPath(path)) {
      throw ArgumentError.value(
        jobDirectory,
        'jobDirectory',
        'Cleanup is restricted to AutoDoc_Jobs job folders.',
      );
    }
    if (beforeDelete != null) await beforeDelete();
    final directory = Directory(path);
    if (!await directory.exists()) return true;

    final outputInsideJob =
        p.equals(protectedOutput, path) || p.isWithin(path, protectedOutput);

    if (outputInsideJob) {
      for (int attempt = 0; attempt < _maxAttempts; attempt++) {
        await Future<void>.delayed(Duration(milliseconds: 200 * (attempt + 1)));
        await _deletePreservingOutput(directory, protectedOutput);
        final remaining = await _remainingUnprotectedPaths(
          directory,
          protectedOutput,
        );
        if (remaining.isEmpty) return true;
      }

      final remaining = await _remainingUnprotectedPaths(
        directory,
        protectedOutput,
      );
      if (remaining.isNotEmpty) {
        await _recordPending(remaining);
        stderr.writeln(
          'AutoDoc cleanup deferred to next startup; locked assets remain under $path (exported MP4 preserved).',
        );
        return false;
      }
      return true;
    }

    for (int attempt = 0; attempt < _maxAttempts; attempt++) {
      await Future<void>.delayed(Duration(milliseconds: 200 * (attempt + 1)));
      try {
        await directory.delete(recursive: true);
      } on FileSystemException catch (error) {
        stderr.writeln(
          'AutoDoc cleanup attempt ${attempt + 1} failed for $path: $error',
        );
      }
      if (!await directory.exists()) return true;
    }

    final remaining = await _remainingPaths(directory);
    await _recordPending({...remaining, path});
    stderr.writeln(
      'AutoDoc cleanup deferred to next startup; locked paths remain under $path.',
    );
    return false;
  }

  static Future<void> sweepPendingCleanup() async {
    final pendingFile = _pendingFile;
    if (!await pendingFile.exists()) return;
    final paths = await _readPendingPaths(pendingFile);
    if (paths == null) return;
    final stillPending = <String>{};
    for (final path in paths) {
      if (!_isManagedAutoDocPath(path)) {
        stderr.writeln('Ignoring unmanaged pending cleanup path: $path');
        continue;
      }
      bool deleted = false;
      for (int attempt = 0; attempt < _maxAttempts; attempt++) {
        try {
          if (await FileSystemEntity.type(path, followLinks: false) ==
              FileSystemEntityType.notFound) {
            deleted = true;
            break;
          }
          await Future<void>.delayed(
            Duration(milliseconds: 150 * (attempt + 1)),
          );
          await _deletePath(path);
          deleted = await FileSystemEntity.type(path, followLinks: false) ==
              FileSystemEntityType.notFound;
        } on FileSystemException catch (error) {
          stderr.writeln(
            'Pending cleanup attempt ${attempt + 1} failed for $path: $error',
          );
        }
        if (deleted) break;
      }
      if (!deleted) stillPending.add(path);
    }
    if (stillPending.isEmpty) {
      try {
        await pendingFile.delete();
      } on FileSystemException catch (error) {
        stderr.writeln('Could not remove pending cleanup manifest: $error');
      }
    } else {
      await _writePendingPaths(pendingFile, stillPending);
      stderr.writeln(
        'Some temporary assets remain locked and will be retried next startup.',
      );
    }
  }

  static bool _isProtectedPath(String candidatePath, String protectedOutput) {
    final normalizedCandidate = p.normalize(candidatePath);
    return p.equals(normalizedCandidate, protectedOutput) ||
        p.isWithin(normalizedCandidate, protectedOutput);
  }

  static Future<void> _deletePreservingOutput(
    Directory root,
    String protectedOutput,
  ) async {
    if (!await root.exists()) return;
    try {
      await for (final entity
          in root.list(recursive: false, followLinks: false)) {
        final entityPath = p.normalize(entity.path);
        if (p.equals(entityPath, protectedOutput)) {
          continue;
        }
        if (entity is Directory &&
            p.isWithin(entityPath, protectedOutput)) {
          await _deletePreservingOutput(entity, protectedOutput);
          continue;
        }
        try {
          if (entity is Directory) {
            await entity.delete(recursive: true);
          } else {
            await entity.delete();
          }
        } on FileSystemException catch (error) {
          stderr.writeln('Could not delete AutoDoc asset $entityPath: $error');
        }
      }
    } on FileSystemException catch (error) {
      stderr.writeln('Could not scan AutoDoc directory ${root.path}: $error');
    }
  }

  static Future<Set<String>> _remainingUnprotectedPaths(
    Directory root,
    String protectedOutput,
  ) async {
    final paths = <String>{};
    if (!await root.exists()) return paths;
    try {
      await for (final entity
          in root.list(recursive: true, followLinks: false)) {
        final entityPath = p.normalize(entity.path);
        if (_isProtectedPath(entityPath, protectedOutput)) {
          continue;
        }
        paths.add(entityPath);
      }
    } on FileSystemException catch (error) {
      stderr.writeln('Could not enumerate locked AutoDoc assets: $error');
    }
    return paths;
  }

  static Future<Set<String>?> _readPendingPaths(File file) async {
    try {
      final decoded = jsonDecode(await file.readAsString(encoding: utf8));
      if (decoded is Map && decoded['paths'] is List) {
        return (decoded['paths'] as List)
            .map((value) => '$value'.trim())
            .where((value) => value.isNotEmpty)
            .toSet();
      }
      stderr.writeln('Ignoring malformed pending cleanup manifest: ${file.path}');
      return null;
    } on FormatException catch (error) {
      stderr.writeln('Invalid pending cleanup manifest: $error');
      return null;
    } on FileSystemException catch (error) {
      stderr.writeln('Could not read pending cleanup manifest: $error');
      return null;
    }
  }

  static Future<void> _recordPending(Set<String> paths) async {
    final pendingFile = _pendingFile;
    var existing = <String>{};
    if (await pendingFile.exists()) {
      existing = await _readPendingPaths(pendingFile) ?? <String>{};
    }
    await _writePendingPaths(pendingFile, {...existing, ...paths});
  }

  static Future<void> _writePendingPaths(
    File pendingFile,
    Set<String> paths,
  ) async {
    try {
      await pendingFile.parent.create(recursive: true);
      await pendingFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          'paths': paths.toList()..sort(),
        }),
        encoding: utf8,
        flush: true,
      );
    } on FileSystemException catch (error) {
      stderr.writeln('Could not persist pending cleanup paths: $error');
    }
  }

  static Future<Set<String>> _remainingPaths(Directory root) async {
    final paths = <String>{};
    if (!await root.exists()) return paths;
    try {
      await for (final entity in root.list(recursive: true, followLinks: false)) {
        paths.add(entity.path);
      }
    } on FileSystemException catch (error) {
      stderr.writeln('Could not enumerate locked AutoDoc assets: $error');
    }
    return paths;
  }

  static Future<void> _deletePath(String path) async {
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      await Directory(path).delete(recursive: true);
    } else if (type != FileSystemEntityType.notFound) {
      await File(path).delete();
    }
  }

  static bool _isManagedAutoDocPath(String path) {
    final jobsDirectory = p.normalize(
      p.join(Directory.systemTemp.path, 'AutoDoc_Jobs'),
    );
    if (!p.isWithin(jobsDirectory, path)) return false;
    final relative = p.split(p.relative(path, from: jobsDirectory));
    return relative.isNotEmpty && relative.first.toLowerCase().startsWith('job_');
  }
}
