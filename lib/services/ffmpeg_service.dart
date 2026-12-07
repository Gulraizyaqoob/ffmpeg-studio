import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;

class FFmpegService {
  static String get ffmpegPath => 'ffmpeg';

  /// 1. آڈیو ریموو کریں
  static Future<String> removeAudio(
    String inputPath, {
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_noaudio');
    final args = ['-y', '-i', inputPath, '-c:v', 'copy', '-an', outputPath];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 2. ویڈیوز کو جوڑیں (Merge)
  static Future<String> mergeVideos(
    List<String> inputPaths, {
    void Function(double progress)? onProgress,
  }) async {
    final dir = p.dirname(inputPaths.first);
    final listFile = File(p.join(dir, 'ffmpeg_merge_list.txt'));

    final content = inputPaths
        .map((path) => "file '${path.replaceAll("'", "'\\''")}'")
        .join('\n');
    await listFile.writeAsString(content);

    final outputPath = p.join(
      dir,
      'merged_${DateTime.now().millisecondsSinceEpoch}.mp4',
    );

    final args = [
      '-y',
      '-f', 'concat',
      '-safe', '0',
      '-i', listFile.path,
      '-c', 'copy',
      outputPath,
    ];

    try {
      await _runCommand(args, onProgress: onProgress);
    } finally {
      if (await listFile.exists()) await listFile.delete();
    }
    return outputPath;
  }

  /// 3. ویڈیو ٹرم کریں (Cut)
  static Future<String> trimVideo(
    String inputPath,
    String startTime,
    String endTime, {
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_trimmed');
    final args = [
      '-y',
      '-ss', startTime,
      '-to', endTime,
      '-i', inputPath,
      '-c', 'copy',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 4. اسمارٹ کمپریس (سائز کم کریں)
  static Future<String> compressVideo(
    String inputPath, {
    int crf = 28,
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_compressed');
    final args = [
      '-y',
      '-i', inputPath,
      '-vcodec', 'libx264',
      '-crf', crf.toString(),
      '-preset', 'fast',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 5. ویڈیو سے صرف آڈیو نکالیں (MP3)
  static Future<String> extractAudio(
    String inputPath, {
    void Function(double progress)? onProgress,
  }) async {
    final dir = p.dirname(inputPath);
    final name = p.basenameWithoutExtension(inputPath);
    final outputPath = p.join(dir, '${name}_audio.mp3');

    final args = [
      '-y',
      '-i', inputPath,
      '-vn',
      '-c:a', 'libmp3lame',
      '-q:a', '2',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 6. ویڈیو کی رفتار بدلیں (Speed)
  static Future<String> changeSpeed(
    String inputPath,
    double speed, {
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_${speed}x');
    final videoPts = (1 / speed).toStringAsFixed(4);

    final args = [
      '-y',
      '-i', inputPath,
      '-filter:v', 'setpts=$videoPts*PTS',
      '-filter:a', 'atempo=$speed',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 7. ویڈیو پر لوگو / واٹر مارک لگائیں
  static Future<String> addWatermark(
    String inputPath,
    String logoPath, {
    String position = 'bottom_right',
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_watermarked');

    final overlayMap = {
      'top_left': '20:20',
      'top_right': 'W-w-20:20',
      'bottom_left': '20:H-h-20',
      'bottom_right': 'W-w-20:H-h-20',
    };
    final overlayPos = overlayMap[position] ?? 'W-w-20:H-h-20';

    final args = [
      '-y',
      '-i', inputPath,
      '-i', logoPath,
      '-filter_complex', 'overlay=$overlayPos',
      '-c:a', 'copy',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 8. بیچ پروسیسنگ (ایک ساتھ سب ویڈیوز پر چلائیں)
  static Future<List<String>> runBatch(
    List<String> inputPaths,
    Future<String> Function(String path) task, {
    void Function(int current, int total, String fileName)? onProgress,
  }) async {
    final outputs = <String>[];
    for (int i = 0; i < inputPaths.length; i++) {
      final path = inputPaths[i];
      onProgress?.call(i + 1, inputPaths.length, p.basename(path));
      final out = await task(path);
      outputs.add(out);
    }
    return outputs;
  }

  /// FFmpeg چلانے اور لائیو فیصد نکالنے کا انجن
  static Future<void> _runCommand(
    List<String> args, {
    void Function(double progress)? onProgress,
  }) async {
    final process = await Process.start(ffmpegPath, args);

    double totalSeconds = 0;
    final errorBuffer = StringBuffer();

    final durationRegex = RegExp(r'Duration:\s(\d+):(\d+):(\d+\.\d+)');
    final timeRegex = RegExp(r'time=(\d+):(\d+):(\d+\.\d+)');

    await for (final line in process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      errorBuffer.writeln(line);

      if (totalSeconds == 0) {
        final durMatch = durationRegex.firstMatch(line);
        if (durMatch != null) {
          totalSeconds = _toSeconds(durMatch);
        }
      }

      if (totalSeconds > 0 && onProgress != null) {
        final timeMatch = timeRegex.firstMatch(line);
        if (timeMatch != null) {
          final currentSeconds = _toSeconds(timeMatch);
          final progress = (currentSeconds / totalSeconds).clamp(0.0, 1.0);
          onProgress(progress);
        }
      }
    }

    final exitCode = await process.exitCode;
    if (exitCode != 0) {
      throw Exception('FFmpeg Error:\n$errorBuffer');
    }
    onProgress?.call(1.0);
  }

  static double _toSeconds(RegExpMatch match) {
    final hours = double.parse(match.group(1)!);
    final minutes = double.parse(match.group(2)!);
    final seconds = double.parse(match.group(3)!);
    return (hours * 3600) + (minutes * 60) + seconds;
  }

  static String _generateOutputPath(String inputPath, String suffix) {
    final dir = p.dirname(inputPath);
    final name = p.basenameWithoutExtension(inputPath);
    final ext = p.extension(inputPath);
    return p.join(dir, '$name$suffix$ext');
  }
}
