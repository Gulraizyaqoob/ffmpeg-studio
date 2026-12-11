import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'ffmpeg_service.dart';

class AiToolsService {
  static String get _exeDir => p.dirname(Platform.resolvedExecutable);

  static String get ytDlpPath {
    final bundled = p.join(_exeDir, 'yt-dlp.exe');
    if (File(bundled).existsSync()) return bundled;
    return 'yt-dlp';
  }

  static String get whisperPath {
    final cli = p.join(_exeDir, 'whisper-cli.exe');
    if (File(cli).existsSync()) return cli;
    final mainExe = p.join(_exeDir, 'main.exe');
    if (File(mainExe).existsSync()) return mainExe;
    return 'whisper-cli';
  }

  static String get whisperModelPath => p.join(_exeDir, 'models', 'ggml-base.bin');

  static bool get isWhisperModelReady => File(whisperModelPath).existsSync();

  /// 1. Download Video or Audio using yt-dlp
  static Future<String> downloadWithYtDlp(
    String url, {
    bool audioOnly = false,
    void Function(String status, double progress)? onProgress,
  }) async {
    final outDir = FFmpegService.customOutputDir ??
        p.join(Platform.environment['USERPROFILE'] ?? _exeDir, 'Downloads');
    final template = p.join(outDir, '%(title).60s_%(id)s.%(ext)s');

    final args = <String>[
      '--no-playlist',
      '--newline',
      '--ffmpeg-location',
      p.dirname(FFmpegService.ffmpegPath == 'ffmpeg' ? _exeDir : FFmpegService.ffmpegPath),
      if (audioOnly) ...[
        '-x',
        '--audio-format',
        'mp3',
      ] else ...[
        '-f',
        'bestvideo[ext=mp4]+bestaudio[ext=m4a]/best[ext=mp4]/best',
        '--merge-output-format',
        'mp4',
      ],
      '-o',
      template,
      '--print',
      'after_move:filepath',
      url.trim(),
    ];

    final process = await Process.start(ytDlpPath, args);
    final pctRegex = RegExp(r'(\d+(?:\.\d+)?)%');
    String? downloadedFile;
    final errBuf = StringBuffer();

    final stdoutDone = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty && File(trimmed).existsSync()) {
        downloadedFile = trimmed;
      }
      final m = pctRegex.firstMatch(line);
      if (m != null) {
        final pct = (double.tryParse(m.group(1)!) ?? 0) / 100.0;
        onProgress?.call('Downloading... ${(pct * 100).toStringAsFixed(0)}%', pct.clamp(0.0, 1.0));
      }
    }).asFuture();

    final stderrDone = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) => errBuf.writeln(line))
        .asFuture();

    await Future.wait([stdoutDone, stderrDone]);
    final code = await process.exitCode;
    if (code != 0) {
      throw Exception('yt-dlp Error:\n$errBuf');
    }
    if (downloadedFile == null) {
      throw Exception('Download finished, but output file path could not be detected.');
    }
    onProgress?.call('Download complete!', 1.0);
    return downloadedFile!;
  }

  /// 2A. Download Whisper GGML Base Model (~148 MB) automatically on first use
  static Future<void> downloadWhisperModel({
    void Function(String status, double progress)? onProgress,
  }) async {
    final modelFile = File(whisperModelPath);
    await modelFile.parent.create(recursive: true);

    const url = 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin';
    final client = HttpClient();
    try {
      onProgress?.call('Connecting to download Whisper AI model (~148 MB)...', 0.02);
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close();
      if (res.statusCode != 200) {
        throw Exception('Model download failed (HTTP ${res.statusCode})');
      }
      final total = res.contentLength;
      int received = 0;
      final sink = modelFile.openWrite();
      await for (final chunk in res) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          final pVal = (received / total).clamp(0.0, 1.0);
          onProgress?.call(
            'Downloading Whisper model: ${(received / 1048576).toStringAsFixed(1)} MB / ${(total / 1048576).toStringAsFixed(1)} MB',
            pVal,
          );
        }
      }
      await sink.close();
    } finally {
      client.close();
    }
  }

  /// 2B. Auto-Generate SRT Captions using whisper.cpp (+ optional burn onto video)
  static Future<String> generateAutoCaptions(
    String videoPath, {
    String language = 'auto',
    bool burnIntoVideo = false,
    void Function(String status, double progress)? onProgress,
  }) async {
    if (!isWhisperModelReady) {
      await downloadWhisperModel(onProgress: onProgress);
    }

    final outDir = FFmpegService.customOutputDir ?? p.dirname(videoPath);
    final baseName = p.basenameWithoutExtension(videoPath);
    final tempWav = File(p.join(outDir, '${baseName}_whisper_16k.wav'));
    final srtOutPrefix = p.join(outDir, '${baseName}_auto');
    final srtFilePath = '$srtOutPrefix.srt';

    try {
      onProgress?.call('Step 1/2: Extracting 16kHz audio for Whisper...', 0.2);
      final wavRes = await Process.run(FFmpegService.ffmpegPath, [
        '-y',
        '-i',
        videoPath,
        '-ar',
        '16000',
        '-ac',
        '1',
        '-c:a',
        'pcm_s16le',
        tempWav.path,
      ]);
      if (wavRes.exitCode != 0) {
        throw Exception('Audio extraction failed:\n${wavRes.stderr}');
      }

      onProgress?.call('Step 2/2: Generating AI subtitles with whisper.cpp...', 0.55);
      final wArgs = [
        '-m',
        whisperModelPath,
        '-f',
        tempWav.path,
        '-l',
        language,
        '-osrt',
        '-of',
        srtOutPrefix,
      ];
      final wRes = await Process.run(whisperPath, wArgs);
      if (wRes.exitCode != 0) {
        throw Exception('whisper.cpp failed:\n${wRes.stderr}');
      }

      if (!File(srtFilePath).existsSync()) {
        throw Exception('Whisper finished, but SRT file was not created.');
      }

      if (burnIntoVideo) {
        onProgress?.call('Burning generated subtitles onto video...', 0.8);
        return await FFmpegService.burnSubtitles(
          videoPath,
          srtFilePath,
          onProgress: (v) => onProgress?.call('Burning subtitles...', 0.8 + v * 0.2),
        );
      }

      onProgress?.call('Auto-captions saved: ${p.basename(srtFilePath)}', 1.0);
      return srtFilePath;
    } finally {
      if (await tempWav.exists()) await tempWav.delete();
    }
  }

  /// 3A. Built-in Motion Graphics Templates (Remotion-Style, 100% Offline via FFmpeg)
  static Future<String> applyMotionGraphic(
    String inputPath, {
    required String template, // 'slide_title', 'fade_title', 'lower_third', 'progress_bar'
    required String text,
    String fontPath = r'C:\Windows\Fonts\arialbd.ttf',
    String color = 'white',
    double startSec = 1.0,
    double endSec = 6.0,
    void Function(double progress)? onProgress,
  }) async {
    final outDir = FFmpegService.customOutputDir ?? p.dirname(inputPath);
    final name = p.basenameWithoutExtension(inputPath);
    final ext = p.extension(inputPath);
    final outputPath = p.join(outDir, '${name}_$template$ext');

    final safeFont = fontPath.replaceAll('\\', '/').replaceAll(':', '\\:');
    final safeText = text
        .replaceAll('\\', '\\\\')
        .replaceAll("'", "\\'")
        .replaceAll(':', '\\:');

    String vf;
    switch (template) {
      case 'slide_title':
        vf = "drawtext=fontfile='$safeFont':text='$safeText':fontcolor=$color:fontsize=54:"
            "x='if(lt(t,$startSec+0.6), -text_w + ((w+text_w)/2)*((t-$startSec)/0.6), (w-text_w)/2)':"
            "y=(h-text_h)/2:box=1:boxcolor=black@0.55:boxborderw=14:"
            "enable='between(t,$startSec,$endSec)'";
        break;
      case 'fade_title':
        vf = "drawtext=fontfile='$safeFont':text='$safeText':fontcolor=$color:fontsize=54:"
            "x=(w-text_w)/2:y=(h-text_h)/2:"
            "alpha='if(lt(t,$startSec+0.6),(t-$startSec)/0.6,if(gt(t,$endSec-0.6),($endSec-t)/0.6,1))':"
            "enable='between(t,$startSec,$endSec)'";
        break;
      case 'lower_third':
        vf = "drawbox=x=40:y=ih-130:w=560:h=75:color=0x06B6D4@0.85:t=fill:enable='between(t,$startSec,$endSec)',"
            "drawtext=fontfile='$safeFont':text='$safeText':fontcolor=white:fontsize=34:"
            "x=65:y=h-108:enable='between(t,$startSec,$endSec)'";
        break;
      default: // progress_bar
        final dur = (endSec - startSec).clamp(1.0, 9999.0);
        vf = "drawbox=x=0:y=ih-12:w='iw*min(1,t/$dur)':h=12:color=0x06B6D4@0.95:t=fill";
        break;
    }

    final process = await Process.start(FFmpegService.ffmpegPath, [
      '-y',
      '-i',
      inputPath,
      '-vf',
      vf,
      '-c:a',
      'copy',
      outputPath,
    ]);

    final errBuf = StringBuffer();
    await for (final line in process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      errBuf.writeln(line);
    }
    final code = await process.exitCode;
    if (code != 0) throw Exception('Motion Graphic Error:\n$errBuf');
    onProgress?.call(1.0);
    return outputPath;
  }

  /// 3B. External Remotion CLI Renderer (Requires Node.js + a Remotion Project Folder)
  static Future<String> renderRemotionProject(
    String projectDir,
    String compositionId, {
    void Function(String status)? onStatus,
  }) async {
    final outDir = FFmpegService.customOutputDir ?? projectDir;
    final outputPath = p.join(
      outDir,
      'remotion_${compositionId}_${DateTime.now().millisecondsSinceEpoch}.mp4',
    );

    onStatus?.call('Running npx remotion render $compositionId...');
    final res = await Process.run(
      'npx.cmd',
      ['remotion', 'render', compositionId, outputPath],
      workingDirectory: projectDir,
      runInShell: true,
    );
    if (res.exitCode != 0) {
      throw Exception('Remotion CLI Error (ensure Node.js & project deps are installed):\n${res.stderr}');
    }
    return outputPath;
  }
}
