import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;

class FFmpegService {
  static String? _cachedFfmpegPath;

  /// اگر یوزر نے اپنی مرضی کا Output Folder منتخب کیا ہو تو وہ یہاں سیو ہوگا
  static String? customOutputDir;

  /// سسٹم میں انسٹال FFmpeg یا ایپ کے اندر موجود ffmpeg.exe خودکار تلاش کرتا ہے
  static String get ffmpegPath {
    if (_cachedFfmpegPath != null) return _cachedFfmpegPath!;

    try {
      final result = Process.runSync('where', ['ffmpeg']);
      if (result.exitCode == 0) {
        _cachedFfmpegPath = 'ffmpeg';
        return _cachedFfmpegPath!;
      }
    } catch (_) {}

    final exeDir = p.dirname(Platform.resolvedExecutable);
    final bundled = p.join(exeDir, 'ffmpeg.exe');
    if (File(bundled).existsSync()) {
      _cachedFfmpegPath = bundled;
      return _cachedFfmpegPath!;
    }

    return 'ffmpeg';
  }

  /// آؤٹ پٹ فولڈر طے کرنے کا ہیلپر
  static String _getOutDir(String inputPath) {
    return customOutputDir ?? p.dirname(inputPath);
  }

  /// 1. ویڈیوز کو جوڑیں (Merge - Lossless)
  static Future<String> mergeVideos(
    List<String> inputPaths, {
    void Function(double progress)? onProgress,
  }) async {
    final outDir = _getOutDir(inputPaths.first);
    final listFile = File(p.join(p.dirname(inputPaths.first), 'ffmpeg_merge_list.txt'));

    final content = inputPaths
        .map((path) => "file '${path.replaceAll("'", "'\\''")}'")
        .join('\n');
    await listFile.writeAsString(content);

    final outputPath = p.join(
      outDir,
      'merged_${DateTime.now().millisecondsSinceEpoch}.mp4',
    );

    final args = [
      '-y', '-f', 'concat', '-safe', '0', '-i', listFile.path, '-c', 'copy',
      outputPath,
    ];

    try {
      await _runCommand(args, onProgress: onProgress);
    } finally {
      if (await listFile.exists()) await listFile.delete();
    }
    return outputPath;
  }

  /// 2. ویڈیو ٹرم کریں (Cut)
  static Future<String> trimVideo(
    String inputPath,
    String startTime,
    String endTime, {
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_trimmed');
    final args = [
      '-y', '-ss', startTime, '-to', endTime, '-i', inputPath, '-c', 'copy',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 2B. ویڈیو کے بیچ میں سے غیر ضروری حصہ نکالیں (Remove Middle Section - Lossless)
  static Future<String> removeSection(
    String inputPath,
    String cutStart,
    String cutEnd, {
    void Function(double progress)? onProgress,
  }) async {
    final tempDir = p.dirname(inputPath);
    final ext = p.extension(inputPath);
    final ts = DateTime.now().millisecondsSinceEpoch;

    final part1 = File(p.join(tempDir, 'temp_part1_$ts$ext'));
    final part2 = File(p.join(tempDir, 'temp_part2_$ts$ext'));
    final listFile = File(p.join(tempDir, 'temp_cut_list_$ts.txt'));
    final outputPath = _generateOutputPath(inputPath, '_cut');

    try {
      onProgress?.call(0.2);
      await _runCommand(['-y', '-i', inputPath, '-to', cutStart, '-c', 'copy', part1.path]);

      onProgress?.call(0.5);
      await _runCommand(['-y', '-ss', cutEnd, '-i', inputPath, '-c', 'copy', part2.path]);

      onProgress?.call(0.8);
      final content = [part1.path, part2.path]
          .map((path) => "file '${path.replaceAll("'", "'\\''")}'")
          .join('\n');
      await listFile.writeAsString(content);

      await _runCommand([
        '-y', '-f', 'concat', '-safe', '0', '-i', listFile.path, '-c', 'copy',
        outputPath,
      ], onProgress: onProgress);
    } finally {
      if (await part1.exists()) await part1.delete();
      if (await part2.exists()) await part2.delete();
      if (await listFile.exists()) await listFile.delete();
    }
    return outputPath;
  }

  /// 3. ویڈیو کو برابر حصوں میں تقسیم کریں (Split by Seconds)
  static Future<String> splitVideo(
    String inputPath,
    int segmentSeconds, {
    void Function(double progress)? onProgress,
  }) async {
    final dir = _getOutDir(inputPath);
    final name = p.basenameWithoutExtension(inputPath);
    final ext = p.extension(inputPath);
    final outputPattern = p.join(dir, '${name}_part_%03d$ext');

    final args = [
      '-y', '-i', inputPath, '-c', 'copy', '-map', '0',
      '-segment_time', segmentSeconds.toString(),
      '-f', 'segment', '-reset_timestamps', '1',
      outputPattern,
    ];
    await _runCommand(args, onProgress: onProgress);
    return dir;
  }

  /// 4. ویڈیو کی رفتار بدلیں (Speed)
  static Future<String> changeSpeed(
    String inputPath,
    double speed, {
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_${speed}x');
    final videoPts = (1 / speed).toStringAsFixed(4);

    final args = [
      '-y', '-i', inputPath,
      '-filter:v', 'setpts=$videoPts*PTS',
      '-filter:a', 'atempo=$speed',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 5. ریزولوشن تبدیل کریں (Resize: 1080p, 720p, 480p)
  static Future<String> resizeVideo(
    String inputPath,
    int targetHeight, {
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_${targetHeight}p');
    final args = [
      '-y', '-i', inputPath,
      '-vf', 'scale=-2:$targetHeight',
      '-c:a', 'copy',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 6. ویڈیو گھمائیں یا الٹائیں (Rotate / Flip)
  static Future<String> rotateFlipVideo(
    String inputPath,
    String mode, {
    void Function(double progress)? onProgress,
  }) async {
    final filterMap = {
      '90_cw': 'transpose=1',
      '90_ccw': 'transpose=2',
      '180': 'transpose=1,transpose=1',
      'hflip': 'hflip',
      'vflip': 'vflip',
    };
    final filter = filterMap[mode] ?? 'transpose=1';
    final outputPath = _generateOutputPath(inputPath, '_$mode');

    final args = [
      '-y', '-i', inputPath, '-vf', filter, '-c:a', 'copy', outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 7. آڈیو ریموو کریں (Lossless)
  static Future<String> removeAudio(
    String inputPath, {
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_noaudio');
    final args = ['-y', '-i', inputPath, '-c:v', 'copy', '-an', outputPath];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 8. ویڈیو سے صرف آڈیو نکالیں (MP3 یا WAV)
  static Future<String> extractAudio(
    String inputPath, {
    String format = 'mp3',
    void Function(double progress)? onProgress,
  }) async {
    final dir = _getOutDir(inputPath);
    final name = p.basenameWithoutExtension(inputPath);
    final outputPath = p.join(dir, '${name}_audio.$format');

    final args = format == 'wav'
        ? ['-y', '-i', inputPath, '-vn', '-c:a', 'pcm_s16le', outputPath]
        : ['-y', '-i', inputPath, '-vn', '-c:a', 'libmp3lame', '-q:a', '2', outputPath];

    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 9. ویڈیو میں نئی آڈیو یا میوزک لگائیں (Replace Audio)
  static Future<String> replaceAudio(
    String inputPath,
    String audioPath, {
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_newaudio');
    final args = [
      '-y', '-i', inputPath, '-i', audioPath,
      '-c:v', 'copy', '-map', '0:v:0', '-map', '1:a:0', '-shortest',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 10. والیوم کم یا زیادہ کریں (Volume Boost)
  static Future<String> adjustVolume(
    String inputPath,
    double volumeMultiplier, {
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_vol${volumeMultiplier}x');
    final args = [
      '-y', '-i', inputPath,
      '-c:v', 'copy',
      '-filter:a', 'volume=$volumeMultiplier',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 11. اسمارٹ کمپریس (سائز کم کریں)
  static Future<String> compressVideo(
    String inputPath, {
    int crf = 28,
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_compressed');
    final args = [
      '-y', '-i', inputPath,
      '-vcodec', 'libx264', '-crf', crf.toString(), '-preset', 'fast',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 12. فارمیٹ تبدیل کریں (MP4, MKV, MOV, AVI, WEBM)
  static Future<String> convertFormat(
    String inputPath,
    String targetExt, {
    void Function(double progress)? onProgress,
  }) async {
    final dir = _getOutDir(inputPath);
    final name = p.basenameWithoutExtension(inputPath);
    final outputPath = p.join(dir, '${name}_converted.$targetExt');

    final args = ['-y', '-i', inputPath, outputPath];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 13. ویڈیو سے GIF بنائیں
  static Future<String> videoToGif(
    String inputPath, {
    void Function(double progress)? onProgress,
  }) async {
    final dir = _getOutDir(inputPath);
    final name = p.basenameWithoutExtension(inputPath);
    final outputPath = p.join(dir, '$name.gif');

    final args = [
      '-y', '-i', inputPath,
      '-vf', 'fps=12,scale=480:-1:flags=lanczos',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 14. ویڈیو پر لوگو / واٹر مارک لگائیں (اپنی مرضی کے سائز کے ساتھ)
  static Future<String> addWatermark(
    String inputPath,
    String logoPath, {
    String position = 'bottom_right',
    int logoWidth = 150,
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_watermarked');

    final overlayMap = {
      'top_left': '20:20',
      'top_right': 'W-w-20:20',
      'bottom_left': '20:H-h-20',
      'bottom_right': 'W-w-20:H-h-20',
      'center': '(W-w)/2:(H-h)/2',
    };
    final overlayPos = overlayMap[position] ?? 'W-w-20:H-h-20';

    final filterComplex =
        '[1:v]scale=$logoWidth:-1[logo];[0:v][logo]overlay=$overlayPos';

    final args = [
      '-y', '-i', inputPath, '-i', logoPath,
      '-filter_complex', filterComplex,
      '-c:a', 'copy',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 15. ویڈیو سے SRT کیپشنز نکالیں (Extract Subtitles)
  static Future<String> extractSubtitles(
    String inputPath, {
    void Function(double progress)? onProgress,
  }) async {
    final dir = _getOutDir(inputPath);
    final name = p.basenameWithoutExtension(inputPath);
    final outputPath = p.join(dir, '$name.srt');

    final args = ['-y', '-i', inputPath, '-map', '0:s:0', outputPath];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 16. ویڈیو پر SRT سب ٹائٹلز چسپاں کریں (Burn Subtitles)
  static Future<String> burnSubtitles(
    String inputPath,
    String srtPath, {
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_subtitled');
    final escapedSrt = srtPath.replaceAll('\\', '/').replaceAll(':', '\\:');

    final args = [
      '-y', '-i', inputPath,
      '-vf', "subtitles='$escapedSrt'",
      '-c:a', 'copy',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 17. ویڈیو سے تصویر / تھمب نیل نکالیں (Extract Frame)
  static Future<String> extractFrame(
    String inputPath,
    String timestamp, {
    void Function(double progress)? onProgress,
  }) async {
    final dir = _getOutDir(inputPath);
    final name = p.basenameWithoutExtension(inputPath);
    final outputPath = p.join(dir, '${name}_frame.jpg');

    final args = [
      '-y', '-ss', timestamp, '-i', inputPath, '-vframes', '1', '-q:v', '2',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// بیچ پروسیسنگ (ایک ساتھ سب ویڈیوز پر چلائیں)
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
    final dir = _getOutDir(inputPath);
    final name = p.basenameWithoutExtension(inputPath);
    final ext = p.extension(inputPath);
    return p.join(dir, '$name$suffix$ext');
  }
}
