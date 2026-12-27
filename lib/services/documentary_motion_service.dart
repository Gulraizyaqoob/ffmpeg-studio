import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path/path.dart' as p;
import '../models/documentary_project.dart';
import 'audio_cue_analyzer_service.dart';
import 'batch_guard_service.dart';
import 'documentary_studio_service.dart';
import 'ffmpeg_service.dart';
import 'free_image_provider_service.dart';

/// 100% Local Offline FFmpeg Engine for Documentary Studio:
/// - Stage A: 4K UHD Upscaler (3840x2160 Lanczos + Unsharp + optional 5% bottom-right watermark crop)
///            + Validated `documentary_scenes_4k.zip` export
/// - Stage B: Anti-Jitter Smooth Ken Burns Zoom/Pan Image-to-Video (6 presets, 1080p Fast / 4K Master)
/// - Stage C: Auto Voice-to-Scene Sync using Whisper + AudioCueAnalyzerService
/// - Stage D: Direct Full Documentary MP4 Render (0.4s crossfades + Voiceover + -16dB Ducked Music)
class DocumentaryMotionService {
  static Process? _activeProc;
  static bool _cancelRequested = false;

  static bool get isCancelRequested => _cancelRequested;

  static void cancelActiveTask() {
    _cancelRequested = true;
    try {
      _activeProc?.kill(ProcessSignal.sigkill);
    } catch (_) {}
    _activeProc = null;
  }

  // ===========================================================================
  // STAGE A: LOCAL FFMPEG 4K UHD UPSCALER (3840x2160) & ZIP EXPORT
  // ===========================================================================
  static Future<String> upscaleSceneTo4k({
    required DocumentaryProject project,
    required DocumentaryScene scene,
    required bool trimBottomRightWatermark,
    void Function(String msg)? onStatus,
  }) async {
    _cancelRequested = false;
    final src = scene.rawImagePath;
    if (src == null || !File(src).existsSync()) {
      throw Exception('Scene ${scene.sceneNumber} has no source image yet.');
    }

    final workDir = await DocumentaryStudioService.getProjectWorkDir(project);
    final outDir = await Directory(p.join(workDir.path, 'scenes_4k'))
        .create(recursive: true);
    final outPath = p.join(outDir.path, scene.upscaledFileName);

    onStatus?.call('Upscaling Scene ${scene.paddedNum} to 4K UHD (3840x2160)...');

    // Only apply 5% bottom-right watermark edge trim when explicitly enabled
    // AND the source image came from Pollinations Zero-Account Free Classic.
    // Then apply aspect-ratio-safe center-fill crop + Lanczos 4K upscale so
    // square (1024x1024) Cloudflare flux-1-schnell or any aspect NEVER stretches!
    final shouldCropWm = trimBottomRightWatermark &&
        FreeImageProviderService.isPollinationsFreeImage(src);
    final filters = <String>[
      if (shouldCropWm) 'crop=floor(iw*0.95/2)*2:floor(ih*0.95/2)*2:0:0',
      'scale=3840:2160:force_original_aspect_ratio=increase:flags=lanczos',
      'crop=3840:2160',
      'unsharp=5:5:0.6:5:5:0.0',
    ];

    await _runFfmpeg([
      '-y',
      '-i',
      src,
      '-vf',
      filters.join(','),
      '-frames:v',
      '1',
      '-vcodec',
      'png',
      outPath,
    ]);

    if (!File(outPath).existsSync()) {
      throw Exception('Failed to upscale Scene ${scene.sceneNumber} to 4K.');
    }
    scene.upscaled4kImagePath = outPath;
    scene.status = 'upscaled_4k';
    scene.errorMessage = null;
    return outPath;
  }

  static Future<int> upscaleAllScenesTo4k({
    required DocumentaryProject project,
    void Function(DocumentaryScene scene)? onSceneUpdated,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final trimWatermark =
        FreeImageProviderService.settings.autoCropPollinationsWatermark;
    final targets = project.scenes
        .where((s) => s.rawImagePath != null && File(s.rawImagePath!).existsSync())
        .toList();
    if (targets.isEmpty) {
      throw Exception('Generate or import at least one scene image first.');
    }

    int count = 0;
    for (int i = 0; i < targets.length; i++) {
      if (_cancelRequested) break;
      final sc = targets[i];
      onProgress?.call(
        '4K Upscaling Scene ${sc.paddedNum} (${i + 1}/${targets.length})...',
        (i / math.max(1, targets.length)).clamp(0.04, 0.96).toDouble(),
      );
      await upscaleSceneTo4k(
        project: project,
        scene: sc,
        trimBottomRightWatermark: trimWatermark,
      );
      count++;
      onSceneUpdated?.call(sc);
    }
    onProgress?.call('Upscaled $count scene(s) to 4K UHD (3840x2160)!', 1.0);
    return count;
  }

  /// Validates count & exact `3840x2160` dimensions, then packages all 4K scenes
  /// into `documentary_scenes_4k.zip` via Windows PowerShell Compress-Archive.
  static Future<({String zipPath, int validatedCount})> export4kImagesZip({
    required DocumentaryProject project,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final workDir = await DocumentaryStudioService.getProjectWorkDir(project);
    final scenes4kDir = Directory(p.join(workDir.path, 'scenes_4k'));
    if (!scenes4kDir.existsSync()) {
      throw Exception('No 4K upscaled images found yet. Run 4K Upscale first.');
    }

    final validFiles = <String>[];
    for (int i = 0; i < project.scenes.length; i++) {
      final sc = project.scenes[i];
      final imgPath = sc.upscaled4kImagePath;
      if (imgPath == null || !File(imgPath).existsSync()) continue;
      onProgress?.call(
        'Validating 4K UHD (3840x2160) on ${sc.upscaledFileName}...',
        (i / math.max(1, project.scenes.length) * 0.7).clamp(0.05, 0.70).toDouble(),
      );
      final dims = await _probeImageDimensions(imgPath);
      if (dims.width != 3840 || dims.height != 2160) {
        throw Exception(
          '${sc.upscaledFileName} is ${dims.width}x${dims.height}, expected 3840x2160.',
        );
      }
      validFiles.add(imgPath);
    }

    if (validFiles.isEmpty) {
      throw Exception('No valid 3840x2160 scene images available to zip.');
    }

    final outDir = FFmpegService.customOutputDir ?? workDir.path;
    final zipPath = FFmpegService.uniqueOutputPath(
      p.join(outDir, 'documentary_scenes_4k.zip'),
      avoidOverwrite: true,
    );

    onProgress?.call(
      'Creating documentary_scenes_4k.zip (${validFiles.length} verified 4K images)...',
      0.85,
    );

    final psSrcDir = p.join(scenes4kDir.path, '*_scene_*.png').replaceAll("'", "''");
    final psZip = zipPath.replaceAll("'", "''");
    final res = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      "Compress-Archive -Path '$psSrcDir' -DestinationPath '$psZip' -Force",
    ]);
    if (res.exitCode != 0 || !File(zipPath).existsSync()) {
      throw Exception('Could not create ZIP archive: ${res.stderr}');
    }

    onProgress?.call(
      'Exported ${p.basename(zipPath)} (${validFiles.length} verified 3840x2160 PNGs)!',
      1.0,
    );
    return (zipPath: zipPath, validatedCount: validFiles.length);
  }

  // ===========================================================================
  // STAGE B: ANTI-JITTER CINEMATIC ZOOM & PAN (IMAGE-TO-VIDEO VIA FFMPEG)
  // ===========================================================================
  static Future<String> renderSceneMotionClip({
    required DocumentaryProject project,
    required DocumentaryScene scene,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;

    // Ensure 4K upscaled input exists first so zoompan has full 3840x2160 headroom (anti-jitter!)
    String? img4k = scene.upscaled4kImagePath;
    if (img4k == null || !File(img4k).existsSync()) {
      final trimWm =
          FreeImageProviderService.settings.autoCropPollinationsWatermark;
      img4k = await upscaleSceneTo4k(
        project: project,
        scene: scene,
        trimBottomRightWatermark: trimWm,
      );
    }

    final workDir = await DocumentaryStudioService.getProjectWorkDir(project);
    final clipsDir = await Directory(p.join(workDir.path, 'clips'))
        .create(recursive: true);
    final outPath = p.join(clipsDir.path, scene.clipFileName);

    final durSec = scene.durationSec.clamp(2.0, 45.0).toDouble();
    final totalFrames = (durSec * 30.0).round().clamp(60, 1350).toInt();
    final outW = project.outputResolution.width;
    final outH = project.outputResolution.height;

    final String zpExpr;
    bool hasBuiltInVignette = false;
    switch (scene.motionPreset) {
      case DocumentaryMotionPreset.slowZoomIn:
        zpExpr =
            "zoompan=z='1+0.12*(on/$totalFrames)':x='(iw-iw/zoom)*0.44':y='(ih-ih/zoom)*0.42':d=$totalFrames:s=${outW}x$outH:fps=30";
        break;
      case DocumentaryMotionPreset.slowZoomOut:
        zpExpr =
            "zoompan=z='1.12-0.12*(on/$totalFrames)':x='(iw-iw/zoom)/2':y='(ih-ih/zoom)/2':d=$totalFrames:s=${outW}x$outH:fps=30";
        break;
      case DocumentaryMotionPreset.panLeftToRight:
        zpExpr =
            "zoompan=z='1.10':x='(iw-iw/zoom)*(on/$totalFrames)':y='(ih-ih/zoom)/2':d=$totalFrames:s=${outW}x$outH:fps=30";
        break;
      case DocumentaryMotionPreset.panRightToLeft:
        zpExpr =
            "zoompan=z='1.10':x='(iw-iw/zoom)*(1-on/$totalFrames)':y='(ih-ih/zoom)/2':d=$totalFrames:s=${outW}x$outH:fps=30";
        break;
      case DocumentaryMotionPreset.diagonalDrift:
        zpExpr =
            "zoompan=z='1+0.08*(on/$totalFrames)':x='(iw-iw/zoom)*(0.18+0.64*(on/$totalFrames))':y='(ih-ih/zoom)*(0.18+0.64*(on/$totalFrames))':d=$totalFrames:s=${outW}x$outH:fps=30";
        break;
      case DocumentaryMotionPreset.dramaticPush:
        hasBuiltInVignette = true;
        zpExpr =
            "zoompan=z='1+0.14*(on/$totalFrames)':x='(iw-iw/zoom)/2':y='(ih-ih/zoom)*0.46':d=$totalFrames:s=${outW}x$outH:fps=30,vignette=PI/5";
        break;
    }

    final vfParts = <String>[
      zpExpr,
      if (project.subtleFilmGrain) 'noise=alls=3:allf=t+u',
      if (project.subtleFilmGrain && !hasBuiltInVignette) 'vignette=PI/6',
      'format=yuv420p',
    ];

    onProgress?.call(
      'Rendering ${scene.clipFileName} (${scene.motionPreset.id}, ${durSec.toStringAsFixed(1)}s @ ${project.outputResolution.id})...',
      0.08,
    );

    final watch = Stopwatch()..start();
    await _runFfmpeg(
      [
        '-y',
        '-loop',
        '1',
        '-i',
        img4k,
        '-vf',
        vfParts.join(','),
        '-t',
        durSec.toStringAsFixed(3),
        '-r',
        '30',
        '-c:v',
        'libx264',
        '-preset',
        'medium',
        '-crf',
        '18',
        '-pix_fmt',
        'yuv420p',
        '-movflags',
        '+faststart',
        outPath,
      ],
      totalDurSec: durSec,
      onProgress: (pVal) => onProgress?.call(
        'Rendering ${scene.clipFileName} (${(pVal * 100).round()}%)...',
        pVal,
      ),
    );
    watch.stop();
    BatchGuardService.recordJobRenderDuration(watch.elapsed);

    if (!File(outPath).existsSync()) {
      throw Exception('Failed to render clip for Scene ${scene.sceneNumber}.');
    }
    scene.renderedClipPath = outPath;
    scene.status = 'clip_ready';
    scene.errorMessage = null;
    return outPath;
  }

  static Future<int> renderAllSceneClips({
    required DocumentaryProject project,
    Set<String> protectedSourcePaths = const {},
    void Function(DocumentaryScene scene)? onSceneUpdated,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final targets = project.scenes
        .where((s) =>
            (s.upscaled4kImagePath != null &&
                File(s.upscaled4kImagePath!).existsSync()) ||
            (s.rawImagePath != null && File(s.rawImagePath!).existsSync()))
        .toList();
    if (targets.isEmpty) {
      throw Exception('Generate or upscale scene images in Step 4 first.');
    }

    final workDir = await DocumentaryStudioService.getProjectWorkDir(project);
    final completedClips = <String>{};
    int rendered = 0;

    for (int i = 0; i < targets.length; i++) {
      if (_cancelRequested) break;
      final sc = targets[i];

      // Integrate Phase 4 BatchGuardService before each heavy FFmpeg clip render
      final okToGo = await BatchGuardService.guardBeforeBatchItem(
        outputDirectory: workDir.path,
        protectedSourcePaths: protectedSourcePaths,
        completedOutputPaths: completedClips,
        onStatus: (m) => onProgress?.call(
          m,
          (i / math.max(1, targets.length)).clamp(0.02, 0.96).toDouble(),
        ),
      );
      if (!okToGo || _cancelRequested) break;

      final outPath = await renderSceneMotionClip(
        project: project,
        scene: sc,
        onProgress: (m, pVal) {
          final overall = ((i + pVal) / math.max(1, targets.length))
              .clamp(0.02, 0.99)
              .toDouble();
          onProgress?.call('[$i/${targets.length}] $m', overall);
        },
      );
      completedClips.add(outPath);
      rendered++;
      onSceneUpdated?.call(sc);
    }

    onProgress?.call(
      'Rendered $rendered / ${targets.length} cinematic Ken Burns clips!',
      1.0,
    );
    return rendered;
  }

  // ===========================================================================
  // STAGE C: AUTO VOICE-TO-SCENE SYNC (WHISPER + AUDIO CUE ANALYZER)
  // ===========================================================================
  static Future<double> syncScenesToVoiceover({
    required DocumentaryProject project,
    String whisperModel = 'small',
    void Function(String msg, double progress)? onProgress,
  }) async {
    final voPath = project.voiceoverAudioPath;
    if (voPath == null || !File(voPath).existsSync()) {
      throw Exception('Load or generate a voiceover audio file (.mp3/.wav) first.');
    }
    if (project.scenes.isEmpty) {
      throw Exception('Generate scenes in Step 3 before syncing voiceover.');
    }

    onProgress?.call(
      'Syncing scenes to voiceover via Whisper + Audio Cue Analyzer...',
      0.10,
    );

    final totalAudioDur = await _probeDurationSec(voPath);
    if (totalAudioDur <= 1.0) {
      throw Exception('Voiceover audio duration could not be probed.');
    }

    EnrichedTranscript? enriched;
    try {
      final langCode =
          project.effectiveNarrationLanguage.toLowerCase().contains('urdu')
              ? 'ur'
              : (project.effectiveNarrationLanguage.toLowerCase().contains('english')
                  ? 'en'
                  : 'auto');
      final tr = await AudioCueAnalyzerService.transcribeWithAudioCues(
        voPath,
        language: langCode,
        modelSize: whisperModel,
        maxWordsPerCaption: 0,
        includeEmojis: false,
        onProgress: (m, pr) => onProgress?.call(
          'Voice Sync: $m',
          (0.10 + pr * 0.78).clamp(0.10, 0.88).toDouble(),
        ),
      );
      enriched = tr.enrichedTranscript;
    } catch (_) {
      // Fallback to FFmpeg silence/pause analysis + word-proportional mapping
      final cueData = await AudioCueAnalyzerService.analyzeAudioCues(voPath);
      enriched = AudioCueAnalyzerService.mergeWordsAndAudioCues(
        engine: 'ffmpeg_cues_fallback',
        language: project.effectiveNarrationLanguage,
        mediaPath: voPath,
        durationMs: cueData.durationMs,
        words: const [],
        cues: cueData.cues,
      );
    }

    onProgress?.call('Aligning scene boundaries to natural speech pauses...', 0.92);

    final scenes = project.scenes;
    final transcriptWords = enriched.words;
    final pauseMidpointsSec = enriched.cues
        .where((c) =>
            c.type == AudioCueType.pause || c.type == AudioCueType.silence)
        .map((c) => c.midpointMs / 1000.0)
        .toList();

    double snapToNearestPause(double rawSec, double minAllowed, double maxAllowed) {
      double best = rawSec;
      double bestDist = 0.65;
      for (final pSec in pauseMidpointsSec) {
        if (pSec < minAllowed || pSec > maxAllowed) continue;
        final d = (pSec - rawSec).abs();
        if (d < bestDist) {
          bestDist = d;
          best = pSec;
        }
      }
      return best.clamp(minAllowed, maxAllowed).toDouble();
    }

    // Compute proportional word weights per scene
    final wordWeights = <int>[
      for (final s in scenes)
        math.max(
          3,
          s.narrationLine
              .trim()
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty)
              .length,
        ),
    ];
    final totalWeight = wordWeights.fold<int>(0, (sum, w) => sum + w);

    double cursor = 0.0;
    int wordCursor = 0;
    for (int i = 0; i < scenes.length; i++) {
      final isLast = i == scenes.length - 1;
      if (isLast) {
        scenes[i].updateTiming(cursor, math.max<double>(cursor + 2.0, totalAudioDur));
        break;
      }

      double rawEnd;
      if (transcriptWords.length >= scenes.length * 2) {
        final shareWords =
            ((wordWeights[i] / math.max(1, totalWeight)) * transcriptWords.length)
                .round()
                .clamp(1, transcriptWords.length)
                .toInt();
        final targetWordIdx =
            (wordCursor + shareWords - 1).clamp(0, transcriptWords.length - 1).toInt();
        rawEnd = transcriptWords[targetWordIdx].endSec;
        wordCursor = (targetWordIdx + 1).clamp(0, transcriptWords.length - 1).toInt();
      } else {
        final shareSec =
            (wordWeights[i] / math.max(1, totalWeight)) * totalAudioDur;
        rawEnd = cursor + shareSec;
      }

      final minEnd = cursor + 2.0;
      final remainingScenes = scenes.length - i - 1;
      final maxEnd = math.max<double>(minEnd, totalAudioDur - remainingScenes * 2.0);
      final snappedEnd = snapToNearestPause(rawEnd, minEnd, maxEnd);
      scenes[i].updateTiming(cursor, snappedEnd);
      cursor = snappedEnd;
    }

    onProgress?.call(
      'Synced ${scenes.length} scenes to ${totalAudioDur.toStringAsFixed(1)}s voiceover!',
      1.0,
    );
    return totalAudioDur;
  }

  // ===========================================================================
  // STAGE D: DIRECT FULL DOCUMENTARY MP4 RENDER (CLIPS + VOICEOVER + -16dB BGM)
  // ===========================================================================
  /// Prepares a looped/trimmed `-16 dB` ducked background music WAV matched to
  /// [targetDurationSec] so both Timeline Assembly and Full Render use exact ducking.
  static Future<String> prepareDuckedBackgroundMusic({
    required DocumentaryProject project,
    required String musicPath,
    required double targetDurationSec,
  }) async {
    final workDir = await DocumentaryStudioService.getProjectWorkDir(project);
    final safeDur = math.max<double>(3.0, targetDurationSec);
    final fadeOutStart = math.max<double>(0.5, safeDur - 2.2);
    final outPath = p.join(
      workDir.path,
      'bgm_ducked_16db_${DateTime.now().millisecondsSinceEpoch % 100000}.wav',
    );
    await _runFfmpeg([
      '-y',
      '-stream_loop',
      '-1',
      '-i',
      musicPath,
      '-t',
      safeDur.toStringAsFixed(3),
      '-af',
      'volume=-16dB,afade=t=in:st=0:d=1.2,afade=t=out:st=${fadeOutStart.toStringAsFixed(2)}:d=2.2',
      '-ar',
      '44100',
      '-ac',
      '2',
      '-c:a',
      'pcm_s16le',
      outPath,
    ]);
    return outPath;
  }

  /// Renders the complete documentary MP4 directly with optional `0.4s` crossfades,
  /// Audio Track 1 voiceover, and Audio Track 2 looped/trimmed `-16 dB` music.
  static Future<String> renderFullDocumentaryMp4({
    required DocumentaryProject project,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final clipPaths = <String>[];
    final clipDurs = <double>[];
    for (final sc in project.scenes) {
      if (sc.renderedClipPath != null && File(sc.renderedClipPath!).existsSync()) {
        clipPaths.add(sc.renderedClipPath!);
        clipDurs.add(sc.durationSec);
      }
    }
    if (clipPaths.isEmpty) {
      throw Exception('Render Zoom/Pan scene clips first.');
    }

    final workDir = await DocumentaryStudioService.getProjectWorkDir(project);
    final outDir = FFmpegService.customOutputDir ?? workDir.path;
    final safeTitle = (project.selectedTitle.isNotEmpty
            ? project.selectedTitle
            : project.topic)
        .replaceAll(RegExp(r'[^a-zA-Z0-9_\-]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final outPath = FFmpegService.uniqueOutputPath(
      p.join(
        outDir,
        '${safeTitle.isEmpty ? "documentary" : safeTitle.substring(0, math.min(40, safeTitle.length))}_master.mp4',
      ),
      avoidOverwrite: true,
    );

    final tempDir = await Directory.systemTemp.createTemp('ff_doc_render_');
    try {
      // 1. Assemble video sequence (with 0.4s xfade crossfades OR fast lossless concat)
      final assembledVideo = p.join(tempDir.path, 'video_track.mp4');
      final totalEstDur = clipDurs.fold<double>(0.0, (s, d) => s + d);

      if (project.useCrossfade && clipPaths.length >= 2) {
        onProgress?.call(
          'Assembling ${clipPaths.length} scenes with 0.4s crossfades...',
          0.18,
        );
        const double xf = 0.4;
        final inputs = <String>['-y'];
        for (final cp in clipPaths) {
          inputs.addAll(['-i', cp]);
        }
        final fc = StringBuffer();
        String prev = '[0:v]';
        double accOffset = 0.0;
        for (int i = 1; i < clipPaths.length; i++) {
          accOffset += math.max<double>(0.5, clipDurs[i - 1] - xf);
          final outLbl = i == clipPaths.length - 1 ? 'vout' : 'vx$i';
          fc.write(
            '$prev[$i:v]xfade=transition=fade:duration=${xf.toStringAsFixed(2)}:offset=${accOffset.toStringAsFixed(3)}[$outLbl]'
            '${i == clipPaths.length - 1 ? '' : ';'}',
          );
          prev = '[$outLbl]';
        }
        await _runFfmpeg(
          [
            ...inputs,
            '-filter_complex',
            fc.toString(),
            '-map',
            '[vout]',
            '-c:v',
            'libx264',
            '-preset',
            'veryfast',
            '-crf',
            '18',
            '-pix_fmt',
            'yuv420p',
            assembledVideo,
          ],
          totalDurSec: totalEstDur,
          onProgress: (pVal) => onProgress?.call(
            'Joining crossfaded video (${(pVal * 100).round()}%)...',
            (0.18 + pVal * 0.50).clamp(0.18, 0.68).toDouble(),
          ),
        );
      } else {
        onProgress?.call('Joining ${clipPaths.length} scene clips (-c copy)...', 0.30);
        final listFile = File(p.join(tempDir.path, 'clips.txt'));
        final buf = StringBuffer();
        for (final cp in clipPaths) {
          final esc = cp.replaceAll('\\', '/').replaceAll("'", "'\\''");
          buf.writeln("file '$esc'");
        }
        await listFile.writeAsString(buf.toString(), encoding: utf8);
        await _runFfmpeg([
          '-y',
          '-f',
          'concat',
          '-safe',
          '0',
          '-i',
          listFile.path,
          '-c',
          'copy',
          assembledVideo,
        ]);
      }

      // 2. Mix Voiceover (Audio 1) + Optional Looped -16 dB Ducked Music (Audio 2)
      final hasVo = project.voiceoverAudioPath != null &&
          File(project.voiceoverAudioPath!).existsSync();
      final hasBgm = project.backgroundMusicPath != null &&
          File(project.backgroundMusicPath!).existsSync();

      if (!hasVo && !hasBgm) {
        await File(assembledVideo).copy(outPath);
        onProgress?.call('Documentary MP4 ready: ${p.basename(outPath)}', 1.0);
        return outPath;
      }

      onProgress?.call('Muxing voiceover & -16 dB background music...', 0.78);
      final vidDur = await _probeDurationSec(assembledVideo);
      final targetDur = hasVo
          ? math.max<double>(vidDur, await _probeDurationSec(project.voiceoverAudioPath!))
          : vidDur;

      if (hasVo && hasBgm) {
        final duckedBgm = await prepareDuckedBackgroundMusic(
          project: project,
          musicPath: project.backgroundMusicPath!,
          targetDurationSec: targetDur,
        );
        await _runFfmpeg([
          '-y',
          '-i',
          assembledVideo,
          '-i',
          project.voiceoverAudioPath!,
          '-i',
          duckedBgm,
          '-filter_complex',
          '[1:a]aresample=44100[vo];[2:a]aresample=44100[bgm];[vo][bgm]amix=inputs=2:duration=longest:dropout_transition=2:normalize=0[aout]',
          '-map',
          '0:v:0',
          '-map',
          '[aout]',
          '-c:v',
          'copy',
          '-c:a',
          'aac',
          '-b:a',
          '256k',
          '-shortest',
          '-movflags',
          '+faststart',
          outPath,
        ]);
      } else if (hasVo) {
        await _runFfmpeg([
          '-y',
          '-i',
          assembledVideo,
          '-i',
          project.voiceoverAudioPath!,
          '-map',
          '0:v:0',
          '-map',
          '1:a:0',
          '-c:v',
          'copy',
          '-c:a',
          'aac',
          '-b:a',
          '256k',
          '-shortest',
          '-movflags',
          '+faststart',
          outPath,
        ]);
      } else {
        final duckedBgm = await prepareDuckedBackgroundMusic(
          project: project,
          musicPath: project.backgroundMusicPath!,
          targetDurationSec: vidDur,
        );
        await _runFfmpeg([
          '-y',
          '-i',
          assembledVideo,
          '-i',
          duckedBgm,
          '-map',
          '0:v:0',
          '-map',
          '1:a:0',
          '-c:v',
          'copy',
          '-c:a',
          'aac',
          '-b:a',
          '256k',
          '-shortest',
          '-movflags',
          '+faststart',
          outPath,
        ]);
      }

      if (!File(outPath).existsSync()) {
        throw Exception('Documentary master MP4 was not created.');
      }
      onProgress?.call('Documentary Master Ready: ${p.basename(outPath)}', 1.0);
      return outPath;
    } finally {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  static Future<({int width, int height})> _probeImageDimensions(
    String imgPath,
  ) async {
    try {
      final res = await Process.run(FFmpegService.ffmpegPath, ['-i', imgPath]);
      final m = RegExp(r'Video:.*?(\d{3,4})x(\d{3,4})')
          .firstMatch(res.stderr.toString());
      if (m != null) {
        return (
          width: int.tryParse(m.group(1)!) ?? 0,
          height: int.tryParse(m.group(2)!) ?? 0,
        );
      }
    } catch (_) {}
    return (width: 0, height: 0);
  }

  static Future<double> _probeDurationSec(String path) async {
    try {
      final res = await Process.run(FFmpegService.ffmpegPath, ['-i', path]);
      final m = RegExp(r'Duration:\s(\d+):(\d+):(\d+\.\d+)')
          .firstMatch(res.stderr.toString());
      if (m != null) {
        return (double.parse(m.group(1)!) * 3600) +
            (double.parse(m.group(2)!) * 60) +
            double.parse(m.group(3)!);
      }
    } catch (_) {}
    return 0.0;
  }

  static Future<void> _runFfmpeg(
    List<String> args, {
    double totalDurSec = 10.0,
    void Function(double prog)? onProgress,
  }) async {
    if (_cancelRequested) throw Exception('Cancelled');
    final proc = await Process.start(FFmpegService.ffmpegPath, args);
    _activeProc = proc;
    final outDrain = proc.stdout.drain<void>().catchError((_) {});
    final errBuf = StringBuffer();
    final timeRx = RegExp(r'time=(\d+):(\d+):(\d+\.\d+)');
    try {
      await for (final line in proc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())) {
        if (_cancelRequested) {
          try {
            proc.kill(ProcessSignal.sigkill);
          } catch (_) {}
          throw Exception('Cancelled');
        }
        errBuf.writeln(line);
        final tm = timeRx.firstMatch(line);
        if (tm != null && totalDurSec > 0.1) {
          final sec = (double.parse(tm.group(1)!) * 3600) +
              (double.parse(tm.group(2)!) * 60) +
              double.parse(tm.group(3)!);
          onProgress?.call((sec / totalDurSec).clamp(0.02, 0.98).toDouble());
        }
      }
      final code = await proc.exitCode;
      await outDrain;
      if (code != 0) {
        final lines = errBuf.toString().trim().split('\n');
        final tail = lines.length > 4
            ? lines.sublist(lines.length - 4).join(' | ')
            : lines.join(' | ');
        throw Exception('Documentary FFmpeg error ($code): $tail');
      }
    } finally {
      if (_activeProc == proc) _activeProc = null;
    }
  }
}
