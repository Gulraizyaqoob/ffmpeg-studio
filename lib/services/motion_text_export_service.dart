import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../services/text_motion_engine.dart';

class MotionTextExportService {
  MotionTextExportService._();

  static Future<MotionTextConcatAsset> prepareOverlay({
    required MotionTextSpec spec,
    required String tempDirPath,
    required String prefix,
    required int outputWidth,
    required int outputHeight,
    required double startSec,
    required double endSec,
  }) async {
    await Directory(tempDirPath).create(recursive: true);
    final sequence = await TextMotionExportHelper.prepareAnimatedTextConcat(
      spec: spec,
      tempDirPath: tempDirPath,
      prefix: prefix,
      outW: outputWidth,
      outH: outputHeight,
      startSec: startSec,
      endSec: endSec,
    );
    final concatFile = File(sequence.concatFilePath);
    final contents = await concatFile.readAsString();
    final sourceFrames = _framePaths(contents);
    if (sourceFrames.isEmpty) {
      throw StateError('Motion text export produced no overlay frames.');
    }

    Rect? contentBounds;
    int frameCount = 0;
    int maxAlpha = 0;
    for (final framePath in sourceFrames.toSet()) {
      frameCount++;
      final frameBounds = await _alphaBounds(framePath, frameCount, maxAlpha);
      if (frameBounds == null) continue;
      contentBounds = contentBounds == null
          ? frameBounds
          : contentBounds!.expandToInclude(frameBounds);
    }
    if (contentBounds == null) {
      if (frameCount > 0) {
        print(
            'DEBUG: Motion text export checked $frameCount frames, maxAlpha=$maxAlpha, outputW=$outputWidth outputH=$outputHeight');
      }
      throw StateError('Motion text export produced fully transparent frames.');
    }

    const padding = 24.0;
    final left = math.max(0, (contentBounds.left - padding).floor()).toInt();
    final top = math.max(0, (contentBounds.top - padding).floor()).toInt();
    final right =
        math.min(outputWidth, (contentBounds.right + padding).ceil()).toInt();
    final bottom =
        math.min(outputHeight, (contentBounds.bottom + padding).ceil()).toInt();
    final crop = Rect.fromLTRB(
      left.toDouble(),
      top.toDouble(),
      right.toDouble(),
      bottom.toDouble(),
    );
    if (crop.isEmpty) throw StateError('Motion text overlay crop is empty.');

    final croppedPaths = <String, String>{};
    for (final sourcePath in sourceFrames.toSet()) {
      final targetPath =
          '${p.withoutExtension(sourcePath)}_crop.png';
      await _cropFrame(sourcePath, targetPath, crop);
      croppedPaths[sourcePath] = targetPath;
    }
    final croppedConcatPath = p.join(tempDirPath, '${prefix}_cropped.ffconcat');
    final rewritten = contents.split('\n').map((line) {
      final path = _parseFramePath(line);
      if (path == null) return line;
      final replacement = croppedPaths[path];
      return replacement == null ? line : "file '${_escapePath(replacement)}'";
    }).join('\n');
    await File(croppedConcatPath).writeAsString(rewritten, flush: true);

    return MotionTextConcatAsset(
      concatFilePath: croppedConcatPath,
      startSec: startSec,
      endSec: endSec,
      offsetX: left,
      offsetY: top,
    );
  }

  static List<String> _framePaths(String concat) {
    final paths = <String>[];
    for (final line in concat.split('\n')) {
      final path = _parseFramePath(line);
      if (path != null) paths.add(path);
    }
    return paths;
  }

  static String? _parseFramePath(String line) {
    if (!line.startsWith("file '") || !line.endsWith("'")) return null;
    return line
        .substring(6, line.length - 1)
        .replaceAll("'\\''", "'");
  }

  static String _escapePath(String path) =>
      p.absolute(path).replaceAll('\\', '/').replaceAll("'", "'\\''");

  static Future<Rect?> _alphaBounds(String path, int frameIndex, int maxAlpha) async {
    final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
    try {
      final frame = await codec.getNextFrame();
      final image = frame.image;
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (data == null) throw StateError('Could not read motion overlay pixels.');
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        var minX = image.width;
        var minY = image.height;
        var maxX = -1;
        var maxY = -1;
        int frameMaxAlpha = 0;

        // Scan every pixel (not every 2nd) so single-pixel text and anti-aliased
        // edges (common with RTL/Urdu glyphs) are not missed.
        final width = image.width;
        final height = image.height;
        final stride = width * 4; // 4 bytes per pixel in rawRgba
        for (var y = 0; y < height; y++) {
          final rowOffset = y * stride;
          for (var x = 0; x < width; x++) {
            final pixelOffset = rowOffset + x * 4;
            // rawRgba: R=0, G=1, B=2, A=3
            final alpha = bytes[pixelOffset + 3];
            if (alpha > 2) {
              minX = math.min(minX, x);
              minY = math.min(minY, y);
              maxX = math.max(maxX, x);
              maxY = math.max(maxY, y);
              frameMaxAlpha = math.max(frameMaxAlpha, alpha);
            }
          }
        }

        maxAlpha = math.max(maxAlpha, frameMaxAlpha);

        return maxX < minX || maxY < minY
            ? null
            : Rect.fromLTRB(
                minX.toDouble(),
                minY.toDouble(),
                (maxX + 1).toDouble(),
                (maxY + 1).toDouble(),
              );
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  static Future<void> _cropFrame(
    String sourcePath,
    String outputPath,
    Rect crop,
  ) async {
    final codec = await ui.instantiateImageCodec(
      await File(sourcePath).readAsBytes(),
    );
    try {
      final frame = await codec.getNextFrame();
      final image = frame.image;
      try {
        final width = crop.width.round();
        final height = crop.height.round();
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(
          recorder,
          Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        );
        canvas.drawImageRect(
          image,
          crop,
          Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
          Paint()..filterQuality = FilterQuality.none,
        );
        final picture = recorder.endRecording();
        final rendered = await picture.toImage(width, height);
        try {
          final data = await rendered.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) {
            throw StateError('Could not encode a cropped motion text frame.');
          }
          final output = File(outputPath);
          await output.parent.create(recursive: true);
          await output.writeAsBytes(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            flush: true,
          );
        } finally {
          rendered.dispose();
          picture.dispose();
        }
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }
}
