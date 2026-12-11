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

  static String getModelPath(String modelSize) {
    final fileName = 'ggml-$modelSize.bin';
    final bundled = p.join(_exeDir, 'models', fileName);
    if (File(bundled).existsSync()) return bundled;
    final localAppData = Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
    return p.join(localAppData, 'FFmpegStudio', 'models', fileName);
  }

  static bool isModelReady(String modelSize) => File(getModelPath(modelSize)).existsSync();

  /// 1. Auto Silence Remover (Jump-Cut Silent Pauses Automatically)
  static Future<String> removeSilenceFromVideo(
    String inputPath, {
    double thresholdDb = -30.0,
    double minSilenceSec = 0.5,
    double paddingSec = 0.12,
    void Function(String status, double progress)? onProgress,
  }) async {
    onProgress?.call('Analyzing audio levels for silent pauses...', 0.1);

    final probe = await Process.run(FFmpegService.ffmpegPath, ['-i', inputPath]);
    final durMatch =
        RegExp(r'Duration:\s(\d+):(\d+):(\d+\.\d+)').firstMatch(probe.stderr.toString());
    double totalDur = 0;
    if (durMatch != null) {
      totalDur = (double.parse(durMatch.group(1)!) * 3600) +
          (double.parse(durMatch.group(2)!) * 60) +
          double.parse(durMatch.group(3)!);
    }
    if (totalDur <= 0) {
      throw Exception('Could not read video duration.');
    }

    final detectRes = await Process.run(FFmpegService.ffmpegPath, [
      '-i',
      inputPath,
      '-af',
      'silencedetect=noise=${thresholdDb.toStringAsFixed(0)}dB:d=${minSilenceSec.toStringAsFixed(2)}',
      '-f',
      'null',
      '-',
    ]);

    final stderrLines = detectRes.stderr.toString().split('\n');
    final startReg = RegExp(r'silence_start:\s*([0-9.]+)');
    final endReg = RegExp(r'silence_end:\s*([0-9.]+)');

    final silences = <(double, double)>[];
    double? pendingStart;
    for (final line in stderrLines) {
      final sm = startReg.firstMatch(line);
      if (sm != null) {
        pendingStart = double.tryParse(sm.group(1)!);
      }
      final em = endReg.firstMatch(line);
      if (em != null && pendingStart != null) {
        final sEnd = double.tryParse(em.group(1)!) ?? pendingStart;
        silences.add((pendingStart, sEnd));
        pendingStart = null;
      }
    }
    if (pendingStart != null) {
      silences.add((pendingStart, totalDur));
    }

    if (silences.isEmpty) {
      throw Exception('No silent pauses found at ${thresholdDb.round()} dB.');
    }

    final speechClips = <(double, double)>[];
    double cursor = 0.0;
    for (final (sStart, sEnd) in silences) {
      final keepStart = (cursor - paddingSec).clamp(0.0, totalDur);
      final keepEnd = (sStart + paddingSec).clamp(0.0, totalDur);
      if (keepEnd - keepStart >= 0.15) {
        speechClips.add((keepStart, keepEnd));
      }
      cursor = sEnd;
    }
    if (totalDur - cursor >= 0.15) {
      final keepStart = (cursor - paddingSec).clamp(0.0, totalDur);
      speechClips.add((keepStart, totalDur));
    }

    if (speechClips.isEmpty) {
      throw Exception('Entire video was below ${thresholdDb.round()} dB. Lower the threshold (e.g. -40 dB).');
    }

    final outDir = FFmpegService.customOutputDir ?? p.dirname(inputPath);
    final name = p.basenameWithoutExtension(inputPath);
    final outputPath = p.join(outDir, '${name}_nosilence.mp4');

    final tempDir = await Directory.systemTemp.createTemp('ffmpeg_nosilence_');
    try {
      final partFiles = <String>[];
      for (int i = 0; i < speechClips.length; i++) {
        final (cStart, cEnd) = speechClips[i];
        final partPath = p.join(tempDir.path, 'part_${i.toString().padLeft(4, '0')}.mp4');
        final pct = 0.2 + (0.65 * (i / speechClips.length));
        onProgress?.call('Cutting pause ${i + 1}/${speechClips.length}...', pct);

        final cutRes = await Process.run(FFmpegService.ffmpegPath, [
          '-y',
          '-ss',
          cStart.toStringAsFixed(3),
          '-to',
          cEnd.toStringAsFixed(3),
          '-i',
          inputPath,
          '-c:v',
          'libx264',
          '-preset',
          'ultrafast',
          '-crf',
          '20',
          '-c:a',
          'aac',
          partPath,
        ]);
        if (cutRes.exitCode == 0 && File(partPath).existsSync()) {
          partFiles.add(partPath);
        }
      }

      if (partFiles.isEmpty) {
        throw Exception('Failed to extract speech segments.');
      }

      onProgress?.call('Joining ${partFiles.length} clean clips...', 0.9);
      final listFile = File(p.join(tempDir.path, 'concat.txt'));
      final listContent =
          partFiles.map((f) => "file '${f.replaceAll("'", "'\\''")}'").join('\n');
      await listFile.writeAsString(listContent);

      final mergeRes = await Process.run(FFmpegService.ffmpegPath, [
        '-y',
        '-f',
        'concat',
        '-safe',
        '0',
        '-i',
        listFile.path,
        '-c',
        'copy',
        outputPath,
      ]);
      if (mergeRes.exitCode != 0) {
        throw Exception('Concat error:\n${mergeRes.stderr}');
      }

      onProgress?.call('Removed ${silences.length} silent pauses!', 1.0);
      return outputPath;
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  /// 2. Download Video or Audio using yt-dlp
  static Future<String> downloadWithYtDlp(
    String url, {
    bool audioOnly = false,
    void Function(String status, double progress)? onProgress,
  }) async {
    final outDir = FFmpegService.customOutputDir ??
        p.join(Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path, 'Downloads');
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

  /// 3A. Download Whisper GGML Model fallback if not bundled
  static Future<void> downloadWhisperModel(
    String modelSize, {
    void Function(String status, double progress)? onProgress,
  }) async {
    final modelFile = File(getModelPath(modelSize));
    await modelFile.parent.create(recursive: true);

    final url = 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-$modelSize.bin';
    final client = HttpClient();
    try {
      onProgress?.call('Downloading Whisper $modelSize model...', 0.02);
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
            'Downloading $modelSize model: ${(received / 1048576).toStringAsFixed(1)} MB / ${(total / 1048576).toStringAsFixed(1)} MB',
            pVal,
          );
        }
      }
      await sink.close();
    } finally {
      client.close();
    }
  }

  /// 3B. Auto-Generate SRT Captions using whisper.cpp (Base or Small)
  static Future<String> generateAutoCaptions(
    String videoPath, {
    String language = 'auto',
    String modelSize = 'small',
    bool burnIntoVideo = false,
    void Function(String status, double progress)? onProgress,
  }) async {
    if (!isModelReady(modelSize)) {
      await downloadWhisperModel(modelSize, onProgress: onProgress);
    }

    final outDir = FFmpegService.customOutputDir ?? p.dirname(videoPath);
    final baseName = p.basenameWithoutExtension(videoPath);
    final tempWav = File(p.join(Directory.systemTemp.path, '${baseName}_whisper_16k.wav'));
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

      onProgress?.call('Step 2/2: Generating subtitles ($modelSize model)...', 0.55);
      final wArgs = [
        '-m',
        getModelPath(modelSize),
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

  /// 4A. Built-in Motion Graphics Templates (100% Offline via FFmpeg)
  static Future<String> applyMotionGraphic(
    String inputPath, {
    required String template,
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
      default:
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

  /// 4B. External Remotion CLI Renderer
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
