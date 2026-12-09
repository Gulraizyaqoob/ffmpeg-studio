import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;

/// ملٹی لیئر ٹائم لائن کے لیے لیئر ماڈل (X, Y فری ڈریگنگ کے ساتھ)
class TimelineLayer {
  final String id;
  final String type; // 'image', 'text', 'audio'
  String name;
  String content; // File path for image/audio, or text string for text
  double startSec;
  double endSec;
  String position; // preset name
  double xPos; // 0.0 (left) to 1.0 (right)
  double yPos; // 0.0 (top) to 1.0 (bottom)
  int size; // width px for image, font size for text
  String color;
  String fontPath;
  bool isVisible;

  TimelineLayer({
    required this.id,
    required this.type,
    required this.name,
    required this.content,
    this.startSec = 0,
    this.endSec = 10,
    this.position = 'center',
    double? xPos,
    double? yPos,
    this.size = 48,
    this.color = 'white',
    this.fontPath = r'C:\Windows\Fonts\arial.ttf',
    this.isVisible = true,
  })  : xPos = xPos ?? presetToXY(position).$1,
        yPos = yPos ?? presetToXY(position).$2;

  static (double, double) presetToXY(String pos) {
    switch (pos) {
      case 'top_left':
        return (0.04, 0.05);
      case 'top':
        return (0.5, 0.05);
      case 'top_right':
        return (0.96, 0.05);
      case 'bottom_left':
        return (0.04, 0.94);
      case 'bottom':
        return (0.5, 0.94);
      case 'bottom_right':
        return (0.96, 0.94);
      default:
        return (0.5, 0.5);
    }
  }
}

class FFmpegService {
  static String? _cachedFfmpegPath;
  static String? customOutputDir;

  static const Map<String, String> windowsFonts = {
    'Arial': r'C:\Windows\Fonts\arial.ttf',
    'Arial Bold': r'C:\Windows\Fonts\arialbd.ttf',
    'Impact': r'C:\Windows\Fonts\impact.ttf',
    'Verdana': r'C:\Windows\Fonts\verdana.ttf',
    'Georgia': r'C:\Windows\Fonts\georgia.ttf',
    'Tahoma': r'C:\Windows\Fonts\tahoma.ttf',
    'Times New Roman': r'C:\Windows\Fonts\times.ttf',
    'Consolas': r'C:\Windows\Fonts\consola.ttf',
  };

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

  static String _getOutDir(String inputPath) {
    return customOutputDir ?? p.dirname(inputPath);
  }

  static String _escapeFontPath(String path) {
    return path.replaceAll('\\', '/').replaceAll(':', '\\:');
  }

  static String _escapeText(String text) {
    return text
        .replaceAll('\\', '\\\\')
        .replaceAll("'", "\\'")
        .replaceAll(':', '\\:');
  }

  static Future<double> _getDurationSeconds(String inputPath) async {
    final result = await Process.run(ffmpegPath, ['-i', inputPath]);
    final stderrStr = result.stderr.toString();
    final match = RegExp(r'Duration:\s(\d+):(\d+):(\d+\.\d+)').firstMatch(stderrStr);
    if (match != null) {
      return _toSeconds(match);
    }
    return 5.0;
  }

  /// Export Multi-Layer Timeline with Exact (X, Y) Coordinates
  static Future<String> exportTimeline(
    String baseVideoPath,
    List<TimelineLayer> layers, {
    void Function(double progress)? onProgress,
  }) async {
    final activeLayers = layers.where((l) => l.isVisible).toList();
    if (activeLayers.isEmpty) {
      throw Exception('No visible layers to export. Add or enable at least one layer.');
    }

    final outputPath = _generateOutputPath(baseVideoPath, '_timeline');
    final args = <String>['-y', '-i', baseVideoPath];

    final imageLayers = activeLayers.where((l) => l.type == 'image').toList();
    final textLayers = activeLayers.where((l) => l.type == 'text').toList();
    final audioLayers = activeLayers.where((l) => l.type == 'audio').toList();

    final imageInputIndices = <int>[];
    int nextInputIdx = 1;
    for (final img in imageLayers) {
      args.addAll(['-i', img.content]);
      imageInputIndices.add(nextInputIdx++);
    }

    final audioInputIndices = <int>[];
    for (final aud in audioLayers) {
      args.addAll(['-i', aud.content]);
      audioInputIndices.add(nextInputIdx++);
    }

    final filterParts = <String>[];
    String currentV = '[0:v]';
    int step = 0;

    // 1. Stack Image Overlay Layers at Exact (xPos, yPos)
    for (int i = 0; i < imageLayers.length; i++) {
      final layer = imageLayers[i];
      final inp = imageInputIndices[i];
      final scaledLabel = '[img$i]';
      final nextV = '[v${++step}]';
      final xExpr = '(W-w)*${layer.xPos.toStringAsFixed(3)}';
      final yExpr = '(H-h)*${layer.yPos.toStringAsFixed(3)}';

      filterParts.add('[$inp:v]scale=${layer.size}:-1$scaledLabel');
      filterParts.add(
        "$currentV${scaledLabel}overlay=x=$xExpr:y=$yExpr:enable='between(t,${layer.startSec.toStringAsFixed(2)},${layer.endSec.toStringAsFixed(2)})'$nextV",
      );
      currentV = nextV;
    }

    // 2. Stack Text Layers at Exact (xPos, yPos)
    for (int i = 0; i < textLayers.length; i++) {
      final layer = textLayers[i];
      final nextV = '[v${++step}]';
      final xExpr = '(w-text_w)*${layer.xPos.toStringAsFixed(3)}';
      final yExpr = '(h-text_h)*${layer.yPos.toStringAsFixed(3)}';
      final fontEsc = _escapeFontPath(layer.fontPath);
      final textEsc = _escapeText(layer.content);

      filterParts.add(
        "${currentV}drawtext=fontfile='$fontEsc':text='$textEsc':"
        "fontcolor=${layer.color}:fontsize=${layer.size}:x=$xExpr:y=$yExpr:"
        "box=1:boxcolor=black@0.45:boxborderw=8:"
        "enable='between(t,${layer.startSec.toStringAsFixed(2)},${layer.endSec.toStringAsFixed(2)})'$nextV",
      );
      currentV = nextV;
    }

    // 3. Mix Audio Layers if any
    String audioMap = '0:a?';
    if (audioLayers.isNotEmpty) {
      final mixInputs = <String>['[0:a]'];
      for (int i = 0; i < audioLayers.length; i++) {
        final delayMs = (audioLayers[i].startSec * 1000).round();
        final delayedLabel = '[aud$i]';
        filterParts.add('[${audioInputIndices[i]}:a]adelay=$delayMs|$delayMs$delayedLabel');
        mixInputs.add(delayedLabel);
      }
      filterParts.add(
        '${mixInputs.join('')}amix=inputs=${mixInputs.length}:duration=first:dropout_transition=2[aout]',
      );
      audioMap = '[aout]';
    }

    if (filterParts.isNotEmpty) {
      args.addAll(['-filter_complex', filterParts.join(';')]);
      args.addAll(['-map', currentV, '-map', audioMap]);
    }

    args.addAll([
      '-c:v', 'libx264',
      '-preset', 'fast',
      '-crf', '23',
      if (audioLayers.isEmpty) ...['-c:a', 'copy'] else ...['-c:a', 'aac'],
      outputPath,
    ]);

    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 1. Merge Videos (Lossless - Fast)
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

  /// 1B. Merge Videos WITH Transitions (Dissolve, Fade, Wipe, Slide)
  static Future<String> mergeWithTransition(
    List<String> inputPaths, {
    String transition = 'dissolve',
    double duration = 1.0,
    void Function(double progress)? onProgress,
  }) async {
    if (inputPaths.length < 2) {
      throw Exception('Please add at least 2 videos for transitions.');
    }

    final outDir = _getOutDir(inputPaths.first);
    final outputPath = p.join(
      outDir,
      'transition_${transition}_${DateTime.now().millisecondsSinceEpoch}.mp4',
    );

    final durations = <double>[];
    for (final path in inputPaths) {
      durations.add(await _getDurationSeconds(path));
    }

    final args = <String>['-y'];
    for (final path in inputPaths) {
      args.addAll(['-i', path]);
    }

    final filterParts = <String>[];
    for (int i = 0; i < inputPaths.length; i++) {
      filterParts.add(
        '[$i:v]fps=30,scale=1280:720:force_original_aspect_ratio=decrease,'
        'pad=1280:720:(ow-iw)/2:(oh-ih)/2,setsar=1,format=yuv420p[v$i]',
      );
    }

    double offset = (durations[0] - duration).clamp(0.1, double.infinity);
    String prevLabel = '[v0]';
    for (int i = 1; i < inputPaths.length; i++) {
      final outLabel = i == inputPaths.length - 1 ? '[vout]' : '[vx$i]';
      filterParts.add(
        '$prevLabel[v$i]xfade=transition=$transition:duration=${duration.toStringAsFixed(2)}:offset=${offset.toStringAsFixed(2)}$outLabel',
      );
      prevLabel = outLabel;
      if (i < inputPaths.length - 1) {
        offset += (durations[i] - duration).clamp(0.1, double.infinity);
      }
    }

    args.addAll([
      '-filter_complex', filterParts.join(';'),
      '-map', '[vout]',
      '-c:v', 'libx264',
      '-preset', 'fast',
      '-crf', '23',
      '-pix_fmt', 'yuv420p',
      outputPath,
    ]);

    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 2. Trim / Cut Video (Lossless)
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

  /// 2B. Remove Middle Section (Lossless)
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

  /// 2C. Blade Tool: Split Video into 2 Clips at Exact Timestamp (Lossless)
  static Future<List<String>> bladeSplitAt(
    String inputPath,
    String splitTime, {
    void Function(double progress)? onProgress,
  }) async {
    final part1Path = _generateOutputPath(inputPath, '_part1');
    final part2Path = _generateOutputPath(inputPath, '_part2');

    onProgress?.call(0.25);
    await _runCommand(['-y', '-i', inputPath, '-to', splitTime, '-c', 'copy', part1Path]);

    onProgress?.call(0.65);
    await _runCommand(['-y', '-ss', splitTime, '-i', inputPath, '-c', 'copy', part2Path]);

    onProgress?.call(1.0);
    return [part1Path, part2Path];
  }

  /// 3. Split Video (Equal Parts)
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

  /// 4. Change Speed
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

  /// 5. Resize Resolution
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

  /// 6. Rotate / Flip Video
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

  /// 7. Remove Audio (Lossless)
  static Future<String> removeAudio(
    String inputPath, {
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_noaudio');
    final args = ['-y', '-i', inputPath, '-c:v', 'copy', '-an', outputPath];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 8. Extract Audio (MP3 or WAV)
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

  /// 9. Replace Audio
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

  /// 10. Volume Boost / Adjust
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

  /// 11. Smart Compress (H.264)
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

  /// 12. Convert Format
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

  /// 13. Video to Animated GIF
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

  /// 14A. Add Image Logo Watermark (Custom Size)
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

  /// 14B. Add Text Watermark (Font, Size, Color, Opacity, Position)
  static Future<String> addTextWatermark(
    String inputPath,
    String text, {
    String fontPath = r'C:\Windows\Fonts\arial.ttf',
    int fontSize = 36,
    String fontColor = 'white',
    double opacity = 0.6,
    String position = 'bottom_right',
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_textwm');
    final safeText = _escapeText(text);
    final safeFont = _escapeFontPath(fontPath);

    final posMap = {
      'top_left': 'x=25:y=25',
      'top_right': 'x=w-text_w-25:y=25',
      'bottom_left': 'x=25:y=h-text_h-25',
      'bottom_right': 'x=w-text_w-25:y=h-text_h-25',
      'center': 'x=(w-text_w)/2:y=(h-text_h)/2',
    };
    final xy = posMap[position] ?? 'x=w-text_w-25:y=h-text_h-25';

    final drawText =
        "drawtext=fontfile='$safeFont':text='$safeText':"
        "fontcolor=$fontColor@${opacity.toStringAsFixed(2)}:fontsize=$fontSize:$xy";

    final args = [
      '-y', '-i', inputPath,
      '-vf', drawText,
      '-c:a', 'copy',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 15. Extract Subtitles (SRT)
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

  /// 16. Burn Subtitles (SRT)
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

  /// 17. Extract Thumbnail / Frame (JPG)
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

  /// 18. Add Text Overlay (With Font Selector)
  static Future<String> addTextOverlay(
    String inputPath,
    String text, {
    String fontPath = r'C:\Windows\Fonts\arial.ttf',
    int fontSize = 48,
    String fontColor = 'white',
    String position = 'bottom',
    double startSec = 0,
    double endSec = 10,
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_text');
    final safeText = _escapeText(text);
    final safeFont = _escapeFontPath(fontPath);

    final posMap = {
      'top': 'x=(w-text_w)/2:y=40',
      'center': 'x=(w-text_w)/2:y=(h-text_h)/2',
      'bottom': 'x=(w-text_w)/2:y=h-text_h-40',
    };
    final xy = posMap[position] ?? 'x=(w-text_w)/2:y=h-text_h-40';

    final drawText =
        "drawtext=fontfile='$safeFont':text='$safeText':"
        "fontcolor=$fontColor:fontsize=$fontSize:$xy:"
        "box=1:boxcolor=black@0.5:boxborderw=8:"
        "enable='between(t,$startSec,$endSec)'";

    final args = [
      '-y', '-i', inputPath,
      '-vf', drawText,
      '-c:a', 'copy',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// 19. Color Grading (Brightness, Contrast, Saturation)
  static Future<String> adjustColors(
    String inputPath, {
    double brightness = 0.0,
    double contrast = 1.0,
    double saturation = 1.0,
    void Function(double progress)? onProgress,
  }) async {
    final outputPath = _generateOutputPath(inputPath, '_colored');
    final eqFilter =
        'eq=brightness=${brightness.toStringAsFixed(2)}:'
        'contrast=${contrast.toStringAsFixed(2)}:'
        'saturation=${saturation.toStringAsFixed(2)}';

    final args = [
      '-y', '-i', inputPath,
      '-vf', eqFilter,
      '-c:a', 'copy',
      outputPath,
    ];
    await _runCommand(args, onProgress: onProgress);
    return outputPath;
  }

  /// Batch Processing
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
