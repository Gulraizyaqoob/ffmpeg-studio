import 'dart:async';
import 'dart:convert';
import 'dart:core';
import 'dart:io';
import 'dart:math' as math;
import 'package:path/path.dart' as p;
import '../services/ffmpeg_service.dart';

class VideoClipItem {
  final String id;
  String path;
  String name;
  double startSec;
  double trimStartSec;
  double durationSec;
  double sourceDurationSec;
  bool hasAudio;
  bool isAudioLinked;
  bool isAudioMuted;
  double scale;
  double rotation; // degrees (-180 to 180)
  double xPos; // 0.0 to 1.0 (0.5 = center)
  double yPos; // 0.0 to 1.0 (0.5 = center)
  double opacity; // 0.0 to 1.0
  double volume; // 0.0 to 3.0
  double speed; // 0.25 to 4.0
  double fadeInSec; // Audio fade-in seconds
  double fadeOutSec; // Audio fade-out seconds

  VideoClipItem({
    required this.id,
    required this.path,
    required this.name,
    this.startSec = 0.0,
    this.trimStartSec = 0.0,
    required this.durationSec,
    required this.sourceDurationSec,
    this.hasAudio = true,
    this.isAudioLinked = true,
    this.isAudioMuted = false,
    this.scale = 1.0,
    this.rotation = 0.0,
    this.xPos = 0.5,
    this.yPos = 0.5,
    this.opacity = 1.0,
    this.volume = 1.0,
    this.speed = 1.0,
    this.fadeInSec = 0.0,
    this.fadeOutSec = 0.0,
  });

  double get endSec => startSec + durationSec;

  VideoClipItem copy() => VideoClipItem(
        id: id,
        path: path,
        name: name,
        startSec: startSec,
        trimStartSec: trimStartSec,
        durationSec: durationSec,
        sourceDurationSec: sourceDurationSec,
        hasAudio: hasAudio,
        isAudioLinked: isAudioLinked,
        isAudioMuted: isAudioMuted,
        scale: scale,
        rotation: rotation,
        xPos: xPos,
        yPos: yPos,
        opacity: opacity,
        volume: volume,
        speed: speed,
        fadeInSec: fadeInSec,
        fadeOutSec: fadeOutSec,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'path': path,
        'name': name,
        'startSec': startSec,
        'trimStartSec': trimStartSec,
        'durationSec': durationSec,
        'sourceDurationSec': sourceDurationSec,
        'hasAudio': hasAudio,
        'isAudioLinked': isAudioLinked,
        'isAudioMuted': isAudioMuted,
        'scale': scale,
        'rotation': rotation,
        'xPos': xPos,
        'yPos': yPos,
        'opacity': opacity,
        'volume': volume,
        'speed': speed,
        'fadeInSec': fadeInSec,
        'fadeOutSec': fadeOutSec,
      };

  factory VideoClipItem.fromJson(Map<String, dynamic> j) => VideoClipItem(
        id: j['id'] ?? DateTime.now().microsecondsSinceEpoch.toString(),
        path: j['path'] ?? '',
        name: j['name'] ?? 'Clip',
        startSec: (j['startSec'] ?? 0.0).toDouble(),
        trimStartSec: (j['trimStartSec'] ?? 0.0).toDouble(),
        durationSec: (j['durationSec'] ?? 10.0).toDouble(),
        sourceDurationSec: (j['sourceDurationSec'] ?? 10.0).toDouble(),
        hasAudio: j['hasAudio'] ?? true,
        isAudioLinked: j['isAudioLinked'] ?? true,
        isAudioMuted: j['isAudioMuted'] ?? false,
        scale: (j['scale'] ?? 1.0).toDouble(),
        rotation: (j['rotation'] ?? 0.0).toDouble(),
        xPos: (j['xPos'] ?? 0.5).toDouble(),
        yPos: (j['yPos'] ?? 0.5).toDouble(),
        opacity: (j['opacity'] ?? 1.0).toDouble(),
        volume: (j['volume'] ?? 1.0).toDouble(),
        speed: (j['speed'] ?? 1.0).toDouble(),
        fadeInSec: (j['fadeInSec'] ?? 0.0).toDouble(),
        fadeOutSec: (j['fadeOutSec'] ?? 0.0).toDouble(),
      );
}

class LayerStyle {
  double rotation;
  double opacity;
  double fadeInSec;
  double fadeOutSec;

  LayerStyle({
    this.rotation = 0.0,
    this.opacity = 1.0,
    this.fadeInSec = 0.0,
    this.fadeOutSec = 0.0,
  });

  LayerStyle copy() => LayerStyle(
        rotation: rotation,
        opacity: opacity,
        fadeInSec: fadeInSec,
        fadeOutSec: fadeOutSec,
      );

  Map<String, dynamic> toJson() => {
        'rotation': rotation,
        'opacity': opacity,
        'fadeInSec': fadeInSec,
        'fadeOutSec': fadeOutSec,
      };

  factory LayerStyle.fromJson(Map<String, dynamic> j) => LayerStyle(
        rotation: (j['rotation'] ?? 0.0).toDouble(),
        opacity: (j['opacity'] ?? 1.0).toDouble(),
        fadeInSec: (j['fadeInSec'] ?? 0.0).toDouble(),
        fadeOutSec: (j['fadeOutSec'] ?? 0.0).toDouble(),
      );
}

/// Snapshot for Undo / Redo History
class ProjectSnapshot {
  final List<VideoClipItem> clips;
  final List> layersData;
  final Map<String, LayerStyle> layerStyles;
  final double brightness;
  final double contrast;
  final double saturation;

  ProjectSnapshot({
    required this.clips,
    required this.layersData,
    required this.layerStyles,
    required this.brightness,
    required this.contrast,
    required this.saturation,
  });
}

/// Save & Load .ffproj Project Files
class ProjectFileService {
  static Map<String, dynamic> layerToJson(TimelineLayer l) => {
        'id': l.id,
        'type': l.type,
        'name': l.name,
        'content': l.content,
        'startSec': l.startSec,
        'endSec': l.endSec,
        'position': l.position,
        'xPos': l.xPos,
        'yPos': l.yPos,
        'size': l.size,
        'color': l.color,
        'fontPath': l.fontPath,
        'isVisible': l.isVisible,
      };

  static TimelineLayer layerFromJson(Map<String, dynamic> j) {
    final l = TimelineLayer(
      id: j['id'] ?? DateTime.now().microsecondsSinceEpoch.toString(),
      type: j['type'] ?? 'text',
      name: j['name'] ?? 'Layer',
      content: j['content'] ?? '',
      startSec: (j['startSec'] ?? 0.0).toDouble(),
      endSec: (j['endSec'] ?? 5.0).toDouble(),
      position: j['position'] ?? 'center',
      size: (j['size'] ?? 48) is int ? j['size'] : (j['size'] as num).round(),
      color: j['color'] ?? 'white',
      fontPath: j['fontPath'] ?? r'C:\Windows\Fonts\arial.ttf',
    );
    l.xPos = (j['xPos'] ?? 0.5).toDouble();
    l.yPos = (j['yPos'] ?? 0.5).toDouble();
    l.isVisible = j['isVisible'] ?? true;
    return l;
  }

  static Future<void> saveProject({
    required String filePath,
    required List<VideoClipItem> clips,
    required List<TimelineLayer> layers,
    required Map<String, LayerStyle> layerStyles,
    required double brightness,
    required double contrast,
    required double saturation,
  }) async {
    final data = {
      'version': 1,
      'savedAt': DateTime.now().toIso8601String(),
      'clips': clips.map((c) => c.toJson()).toList(),
      'layers': layers.map(layerToJson).toList(),
      'layerStyles': layerStyles.map((k, v) => MapEntry(k, v.toJson())),
      'color': {
        'brightness': brightness,
        'contrast': contrast,
        'saturation': saturation,
      },
    };
    await File(filePath)
        .writeAsString(const JsonEncoder.withIndent('  ').convert(data));
  }

  static Future> loadProject(String filePath) async {
    final raw = await File(filePath).readAsString();
    final decoded = jsonDecode(raw) as Map<String, dynamic>;

    final clipsList = (decoded['clips'] as List<dynamic>? ?? [])
        .map((e) => VideoClipItem.fromJson(Map<String, dynamic>.from(e)))
        .where((c) => File(c.path).existsSync())
        .toList();

    final layersList = (decoded['layers'] as List<dynamic>? ?? [])
        .map((e) => layerFromJson(Map<String, dynamic>.from(e)))
        .toList();

    final stylesMap = <String, LayerStyle>{};
    final rawStyles = decoded['layerStyles'] as Map<String, dynamic>? ?? {};
    rawStyles.forEach((key, val) {
      stylesMap[key] = LayerStyle.fromJson(Map<String, dynamic>.from(val));
    });

    final colorMap = decoded['color'] as Map<String, dynamic>? ?? {};

    return {
      'clips': clipsList,
      'layers': layersList,
      'layerStyles': stylesMap,
      'brightness': (colorMap['brightness'] ?? 0.0).toDouble(),
      'contrast': (colorMap['contrast'] ?? 1.0).toDouble(),
      'saturation': (colorMap['saturation'] ?? 1.0).toDouble(),
    };
  }
}

class ClipService {
  static Future<double> probeDurationSec(String filePath) async {
    try {
      final res = await Process.run(FFmpegService.ffmpegPath, ['-i', filePath]);
      final m = RegExp(r'Duration:\s(\d+):(\d+):(\d+\.\d+)')
          .firstMatch(res.stderr.toString());
      if (m != null) {
        final sec = (double.parse(m.group(1)!) * 3600) +
            (double.parse(m.group(2)!) * 60) +
            double.parse(m.group(3)!);
        if (sec > 0.1) return sec;
      }
    } catch (_) {}
    return 15.0;
  }

  static List<String> videoEncoderArgs(String gpuMode) {
    switch (gpuMode) {
      case 'nvenc':
        return ['-c:v', 'h264_nvenc', '-preset', 'p4', '-cq', '21'];
      case 'qsv':
        return ['-c:v', 'h264_qsv', '-global_quality', '21'];
      default:
        return ['-c:v', 'libx264', '-preset', 'fast', '-crf', '20'];
    }
  }

  static Future<String> renderClipEdits(
    VideoClipItem clip, {
    String gpuMode = 'cpu',
    void Function(double progress)? onProgress,
  }) async {
    final outDir = FFmpegService.customOutputDir ?? p.dirname(clip.path);
    final baseName = p.basenameWithoutExtension(clip.path);
    final outputPath = p.join(
      outDir,
      '${baseName}_edited_${DateTime.now().millisecondsSinceEpoch % 10000}.mp4',
    );

    final vFilters = <String>[];
    if ((clip.speed - 1.0).abs() > 0.01) {
      vFilters.add('setpts=${(1.0 / clip.speed).toStringAsFixed(4)}*PTS');
    }
    if ((clip.scale - 1.0).abs() > 0.01) {
      final s = clip.scale.toStringAsFixed(3);
      vFilters.add('scale=trunc(iw*$s/2)*2:trunc(ih*$s/2)*2');
    }
    if (clip.rotation.abs() > 0.1) {
      final rad = (clip.rotation * math.pi / 180.0).toStringAsFixed(5);
      vFilters.add('rotate=$rad:ow=rotw($rad):oh=roth($rad):c=black');
    }
    if (clip.opacity < 0.99) {
      vFilters.add(
          'format=rgba,colorchannelmixer=aa=${clip.opacity.toStringAsFixed(2)}');
    }

    Future<int> runRender(String encoder) async {
      final args = <String>[
        '-y',
        '-ss',
        clip.trimStartSec.toStringAsFixed(3),
        '-t',
        (clip.durationSec * clip.speed).toStringAsFixed(3),
        '-i',
        clip.path,
      ];

      if (vFilters.isNotEmpty) {
        args.addAll(['-vf', vFilters.join(',')]);
      }

      if (!clip.hasAudio || clip.isAudioMuted || clip.volume <= 0.01) {
        args.add('-an');
      } else {
        final aFilters = <String>[];
        if ((clip.speed - 1.0).abs() > 0.01) {
          aFilters.add('atempo=${clip.speed.clamp(0.5, 2.0).toStringAsFixed(2)}');
        }
        if ((clip.volume - 1.0).abs() > 0.01) {
          aFilters.add('volume=${clip.volume.toStringAsFixed(2)}');
        }
        if (clip.fadeInSec > 0.05) {
          aFilters.add('afade=t=in:st=0:d=${clip.fadeInSec.toStringAsFixed(2)}');
        }
        if (clip.fadeOutSec > 0.05 && clip.durationSec > clip.fadeOutSec) {
          final st = (clip.durationSec - clip.fadeOutSec).toStringAsFixed(2);
          aFilters.add('afade=t=out:st=$st:d=${clip.fadeOutSec.toStringAsFixed(2)}');
        }
        if (aFilters.isNotEmpty) {
          args.addAll(['-af', aFilters.join(',')]);
        }
        args.addAll(['-c:a', 'aac', '-b:a', '192k']);
      }

      args.addAll([...videoEncoderArgs(encoder), outputPath]);

      final process = await Process.start(FFmpegService.ffmpegPath, args);
      await process.stderr.drain();
      return await process.exitCode;
    }

    int code = await runRender(gpuMode);
    if (code != 0 && gpuMode != 'cpu') {
      code = await runRender('cpu');
    }
    if (code != 0) {
      throw Exception('Clip Render Error (exit code $code)');
    }
    onProgress?.call(1.0);
    return outputPath;
  }
}
