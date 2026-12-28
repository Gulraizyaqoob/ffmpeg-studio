import 'dart:io';

import 'package:path/path.dart' as p;

enum AutoDocMediaKind { video, image }

class AutoDocWorkspace {
  final Directory root;

  AutoDocWorkspace._(this.root);

  String get scriptsPath => p.join(root.path, 'scripts');
  String get voiceoverPath => p.join(root.path, 'voiceover');
  String get stockMediaPath => p.join(root.path, 'stock_media');
  String get videosPath => p.join(stockMediaPath, 'videos');
  String get imagesPath => p.join(stockMediaPath, 'images');
  String get jobId => p.basename(root.path);

  static Future<AutoDocWorkspace> create({DateTime? timestamp}) async {
    final stamp = (timestamp ?? DateTime.now()).microsecondsSinceEpoch;
    final root = Directory(p.join(
      Directory.systemTemp.path,
      'AutoDoc_Jobs',
      'job_$stamp',
    ));
    final workspace = AutoDocWorkspace._(root);
    for (final path in [
      workspace.scriptsPath,
      workspace.voiceoverPath,
      workspace.videosPath,
      workspace.imagesPath,
    ]) {
      await Directory(path).create(recursive: true);
    }
    return workspace;
  }

  String mediaPath({
    required AutoDocMediaKind kind,
    required int sceneNumber,
    required String provider,
    required String extension,
  }) {
    final safeProvider = provider
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final safeExtension = extension.replaceFirst(RegExp(r'^\.+'), '');
    final folder = kind == AutoDocMediaKind.video ? videosPath : imagesPath;
    return p.join(
      folder,
      'scene_${sceneNumber.toString().padLeft(3, '0')}_'
      '${safeProvider.isEmpty ? 'source' : safeProvider}.$safeExtension',
    );
  }

  File file(String directory, String name) {
    final normalizedRoot = p.normalize(root.path);
    final normalizedDirectory = p.normalize(directory);
    if (!p.isWithin(normalizedRoot, normalizedDirectory)) {
      throw ArgumentError.value(
        directory,
        'directory',
        'Must be inside this job workspace.',
      );
    }
    final path = p.normalize(p.join(normalizedDirectory, name));
    if (!p.isWithin(normalizedRoot, path)) {
      throw ArgumentError.value(
        name,
        'name',
        'Must resolve inside this job workspace.',
      );
    }
    return File(path);
  }
}
