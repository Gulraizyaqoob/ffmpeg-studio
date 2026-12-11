import 'dart:convert';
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
  });

  double get endSec => startSec + durationSec;
}

class LayerStyle {
  double rotation;
  double opacity;

  LayerStyle({this.rotation = 0.0, this.opacity = 1.0});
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

  static Future<String> renderClipEdits(
    VideoClipItem clip, {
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
      if (aFilters.isNotEmpty) {
        args.addAll(['-af', aFilters.join(',')]);
      }
      args.addAll(['-c:a', 'aac', '-b:a', '192k']);
    }

    args.addAll(['-c:v', 'libx264', '-preset', 'fast', '-crf', '20', outputPath]);

    final process = await Process.start(FFmpegService.ffmpegPath, args);
    final errBuf = StringBuffer();
    await for (final line in process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())) {
      errBuf.writeln(line);
    }
    final code = await process.exitCode;
    if (code != 0) {
      throw Exception('Clip Render Error:\n$errBuf');
    }
    onProgress?.call(1.0);
    return outputPath;
  }
}
