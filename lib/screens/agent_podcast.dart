part of 'home_screen.dart';

extension AgentPodcast on _HomeScreenState {
  Future<String> _agentFfmpeg(List<String> args) async {
    final r = await Process.run(
      FFmpegService.ffmpegPath,
      args,
      stderrEncoding: utf8,
    );
    if (r.exitCode != 0) {
      final err = '${r.stderr}'.trim();
      final tail = err.length > 220 ? err.substring(err.length - 220) : err;
      throw Exception('FFmpeg step failed: $tail');
    }
    return '${r.stderr}';
  }

  Future<String> _agentPick(String title) async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: title,
      type: FileType.video,
    );
    final path = res?.files.single.path;
    if (path == null) throw Exception('No video selected ($title)');
    return path;
  }

  /// Full 2–4 camera multicam / podcast shoot editor:
  /// - Accepts explicit [cameraPaths], OR uses project Media Pool videos if [useProjectVideos] is true,
  ///   OR opens file pickers for [cameraCount] cameras!
  /// - Audio-syncs all cameras to Camera 1, mixes clean loudness-safe master audio,
  ///   builds 2-person wide shot (when 2 cams overlap), runs AI speaker switching
  ///   (or stacked V1–V4 mode), and optionally removes silent pauses.
  Future<void> _agentPodcast({
    List<String>? cameraPaths,
    String? masterAudioOverride,
    int cameraCount = 2,
    bool useProjectVideos = false,
    String mode = 'v1_cuts', // 'v1_cuts' | 'stacked_layers'
    bool removeSilence = true,
    double minHoldSec = 2.5,
  }) async {
    final paths = <String>[];
    if (cameraPaths != null && cameraPaths.isNotEmpty) {
      for (final pth in cameraPaths) {
        if (File(pth).existsSync()) paths.add(pth);
      }
    }
    if (paths.length < 2 && useProjectVideos) {
      final poolVids = <String>{
        for (final c in _clips)
          if (!_isImageClip(c) && !_isBlackVideoClip(c) && File(c.path).existsSync())
            c.path,
        for (final m in _mediaPool)
          if (m.kind == 'video' && File(m.path).existsSync()) m.path,
      };
      for (final v in poolVids.take(4)) {
        if (!paths.contains(v)) paths.add(v);
      }
    }
    final targetCount = cameraCount.clamp(2, 4).toInt();
    while (paths.length < targetCount) {
      final idx = paths.length + 1;
      final role = idx == 1
          ? 'Camera 1 (Host)'
          : idx == 2
              ? 'Camera 2 (Guest)'
              : 'Camera $idx';
      paths.add(await _agentPick('Select $role video'));
    }

    _setStatus('Multi-Cam: syncing ${paths.length} cameras by audio...');
    final rawOffsets = <double>[0.0];
    for (var i = 1; i < paths.length; i++) {
      final sync = await FFmpegService.findAudioSyncOffsetSec(paths[0], paths[i]);
      if (sync.confidence < 0.12) {
        throw Exception(
          'Could not auto-sync Camera ${i + 1} by sound (low audio match). Use Multi-Cam Studio dialog for manual sync.',
        );
      }
      rawOffsets.add(sync.offsetSec);
    }
    final minRaw = rawOffsets.reduce(math.min);
    final shift = -math.min(0.0, minRaw);
    final offsets = [for (final o in rawOffsets) o + shift];

    final lengths = <double>[];
    double targetFps = 30.0;
    for (var i = 0; i < paths.length; i++) {
      final info = await Process.run(
        FFmpegService.ffmpegPath,
        ['-i', paths[i]],
        stderrEncoding: utf8,
      );
      final stderrStr = '${info.stderr}';
      final m = RegExp(r'Duration: (\d+):(\d+):([\d.]+)').firstMatch(stderrStr);
      if (m == null) {
        throw Exception('Could not read video length: ${p.basename(paths[i])}');
      }
      lengths.add(
        int.parse(m[1]!) * 3600 + int.parse(m[2]!) * 60 + double.parse(m[3]!),
      );
      if (i == 0) {
        final fpsM = RegExp(r'(\d+(?:\.\d+)?)\s*fps').firstMatch(stderrStr);
        if (fpsM != null) {
          final parsed = double.tryParse(fpsM[1]!);
          if (parsed != null && parsed >= 23.0 && parsed <= 60.5) {
            targetFps = parsed;
          }
        }
      }
    }

    var total = 0.0;
    for (var i = 0; i < paths.length; i++) {
      total = math.max(total, offsets[i] + lengths[i]);
    }

    final stamp = DateTime.now().millisecondsSinceEpoch;
    final dir = File(paths[0]).parent.path;

    String audio;
    if (masterAudioOverride != null && File(masterAudioOverride).existsSync()) {
      audio = masterAudioOverride;
    } else {
      _setStatus('Multi-Cam: mixing clean master audio...');
      audio = '$dir/multicam_audio_$stamp.wav';
      final inputs = <String>[];
      final delays = <String>[];
      final tags = <String>[];
      for (var i = 0; i < paths.length; i++) {
        inputs.addAll(['-i', paths[i]]);
        delays.add('[${i}:a]adelay=${(offsets[i] * 1000).round()}:all=1[a$i]');
        tags.add('[a$i]');
      }
      final filter =
          '${delays.join(';')};${tags.join()}amix=inputs=${paths.length}:duration=longest:normalize=0,alimiter=limit=0.95';
      await _agentFfmpeg(['-y', ...inputs, '-filter_complex', filter, audio]);
    }

    const camColors = [Colors.blue, Colors.orange, Colors.purple, Colors.teal];

    // Stacked synced V1–V4 multi-track mode
    if (mode == 'stacked_layers' || mode == 'stacked') {
      final cameras = <MultiCamCameraSource>[
        for (var i = 0; i < paths.length; i++)
          MultiCamCameraSource(
            id: 'agent_cam_$i',
            label: i == 0
                ? 'Host'
                : i == 1
                    ? 'Guest'
                    : 'Cam ${i + 1}',
            videoPath: paths[i],
            offsetSec: offsets[i],
            durationSec: lengths[i],
            accentColor: camColors[i % camColors.length],
          ),
      ];
      await _applyMultiCamResultToTimeline(
        MultiCamApplyResult(
          applyMode: 'stacked_layers',
          cameras: cameras,
          cuts: const [],
          masterAudioPath: audio,
          totalDurationSec: total,
        ),
      );
      _setStatus('Multi-Cam Stacked Ready: ${paths.length} synced cameras on V1–V${paths.length}!');
      return;
    }

    // Two-person side-by-side wide shot when editing a 2-camera podcast
    final bothStart = math.max(offsets[0], offsets[1]);
    final bothEnd = math.min(offsets[0] + lengths[0], offsets[1] + lengths[1]);
    final overlapDur = bothEnd - bothStart;
    final hasWide = paths.length == 2 && overlapDur >= 2.0;

    String? wide;
    if (hasWide) {
      _setStatus('Multi-Cam: building two-person wide shot...');
      wide = '$dir/podcast_wide_$stamp.mp4';
      final fpsStr = targetFps.toStringAsFixed(targetFps % 1 == 0 ? 0 : 2);
      final half =
          'scale=960:1080:force_original_aspect_ratio=increase,crop=960:1080,fps=$fpsStr,setsar=1';
      final ss0 = math.max(0.0, bothStart - offsets[0]);
      final ss1 = math.max(0.0, bothStart - offsets[1]);
      await _agentFfmpeg([
        '-y',
        '-ss',
        ss0.toStringAsFixed(3),
        '-i',
        paths[0],
        '-ss',
        ss1.toStringAsFixed(3),
        '-i',
        paths[1],
        '-filter_complex',
        '[0:v]$half[l];[1:v]$half[r];[l][r]hstack[v]',
        '-map',
        '[v]',
        '-t',
        overlapDur.toStringAsFixed(3),
        '-c:v',
        'libx264',
        '-pix_fmt',
        'yuv420p',
        '-preset',
        'veryfast',
        wide,
      ]);
    }

    _setStatus('Multi-Cam: choosing active speaker camera angles...');
    final found = await FFmpegService.analyzeMultiCamAiSpeakerCuts(
      cameraPaths: paths,
      cameraOffsetsSec: offsets,
      cameraMicPaths: List<String?>.filled(paths.length, null),
      cameraMicOffsetsSec: List<double>.filled(paths.length, 0.0),
      gridProxyPath: null,
      useVisualMotion: false,
      lipSyncOnly: false,
      totalDurationSec: total,
      minHoldSec: minHoldSec.clamp(1.0, 8.0).toDouble(),
      sensitivity: 0.5,
      wideCameraIndex: null,
      onProgress: (_) {},
    );

    final cuts = <MultiCamCutSegment>[];
    void addCut(double a, double b, int cam) {
      if (b - a > 0.05) {
        cuts.add(MultiCamCutSegment(startSec: a, endSec: b, cameraIndex: cam));
      }
    }

    final wideCamIdx = paths.length;
    for (final c in found) {
      var at = c.startSec;
      if (hasWide) {
        while (c.endSec - at > 16) {
          final w = at + 10;
          if (w < bothStart || w + 4 > bothEnd) break;
          addCut(at, w, c.camIndex);
          addCut(w, w + 4, wideCamIdx);
          at = w + 4;
        }
      }
      addCut(at, c.endSec, c.camIndex);
    }
    if (cuts.isEmpty) {
      throw Exception('No speaker camera switches could be detected.');
    }

    final cameras = <MultiCamCameraSource>[
      for (var i = 0; i < paths.length; i++)
        MultiCamCameraSource(
          id: 'agent_cam_$i',
          label: i == 0
              ? 'Host'
              : i == 1
                  ? 'Guest'
                  : 'Cam ${i + 1}',
          videoPath: paths[i],
          offsetSec: offsets[i],
          durationSec: lengths[i],
          accentColor: camColors[i % camColors.length],
        ),
      if (wide != null)
        MultiCamCameraSource(
          id: 'agent_cam_wide',
          label: 'Both',
          videoPath: wide,
          isWideShot: true,
          offsetSec: bothStart,
          durationSec: overlapDur,
          accentColor: Colors.green,
        ),
    ];

    await _applyMultiCamResultToTimeline(
      MultiCamApplyResult(
        applyMode: 'v1_cuts',
        cameras: cameras,
        cuts: cuts,
        masterAudioPath: audio,
        totalDurationSec: total,
      ),
    );

    var gapsCount = 0;
    if (removeSilence) {
      _setStatus('Multi-Cam: removing silent pauses...');
      final log = await _agentFfmpeg([
        '-i',
        audio,
        '-af',
        'silencedetect=noise=-35dB:d=1.2',
        '-f',
        'null',
        '-',
      ]);
      final starts = RegExp(r'silence_start: ([\d.]+)')
          .allMatches(log)
          .map((m) => double.parse(m[1]!))
          .toList();
      final ends = RegExp(r'silence_end: ([\d.]+)')
          .allMatches(log)
          .map((m) => double.parse(m[1]!))
          .toList();
      if (starts.length > ends.length) {
        ends.add(total);
      }
      final gaps = <({double start, double end})>[
        for (var i = 0; i < math.min(starts.length, ends.length); i++)
          if (ends[i] - starts[i] > 1.0)
            (
              start: (starts[i] + 0.3).clamp(0.0, total).toDouble(),
              end: (ends[i] - 0.3).clamp(0.0, total).toDouble(),
            ),
      ]..removeWhere((g) => g.end <= g.start + 0.2);

      gapsCount = gaps.length;
      if (gaps.isNotEmpty) {
        _applyTextBasedRippleCuts(gaps);
      }
    }
    _setStatus(
      'Multi-Cam ready: ${paths.length} cameras, ${cuts.length} shots, $gapsCount silences removed.',
    );
  }
}
