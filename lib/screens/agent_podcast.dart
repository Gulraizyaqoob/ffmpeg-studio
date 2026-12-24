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
      throw Exception('FFmpeg مرحلہ ناکام ہو گیا: $tail');
    }
    return '${r.stderr}';
  }

  Future<String> _agentPick(String title) async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: title,
      type: FileType.video,
    );
    final path = res?.files.single.path;
    if (path == null) throw Exception('کوئی ویڈیو منتخب نہیں کی گئی');
    return path;
  }

  /// Host + guest (each with its own sound) to a finished multicam edit
  /// with audio sync, loudness-safe mix, optional side-by-side two-person shots,
  /// AI speaker switching, and automatic silence removal.
  Future<void> _agentPodcast({
    String? hostPath,
    String? guestPath,
    bool removeSilence = true,
    double minHoldSec = 2.5,
  }) async {
    final p0 = (hostPath != null && File(hostPath).existsSync())
        ? hostPath
        : await _agentPick('HOST ویڈیو منتخب کریں');
    final p1 = (guestPath != null && File(guestPath).existsSync())
        ? guestPath
        : await _agentPick('GUEST ویڈیو منتخب کریں');
    final paths = [p0, p1];

    _setStatus('پوڈکاسٹ: دونوں کیمروں کی آواز سنک کی جا رہی ہے...');
    final sync = await FFmpegService.findAudioSyncOffsetSec(paths[0], paths[1]);
    if (sync.confidence < 0.14) {
      throw Exception(
          'دونوں ویڈیوز کی آواز خودکار سنک نہ ہو سکی (confidence کم ہے)۔ براہ کرم Multi-Cam Studio استعمال کریں۔');
    }
    final raw = [0.0, sync.offsetSec];
    final shift = -math.min(0.0, sync.offsetSec);
    final offsets = [for (final o in raw) o + shift];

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
        throw Exception('ویڈیو کی مدت پڑھی نہ جا سکی: ${p.basename(paths[i])}');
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

    final total = math.max(offsets[0] + lengths[0], offsets[1] + lengths[1]);
    // Both people are on screen only while both recordings overlap.
    final bothStart = math.max(offsets[0], offsets[1]);
    final bothEnd = math.min(offsets[0] + lengths[0], offsets[1] + lengths[1]);
    final overlapDur = bothEnd - bothStart;
    final hasWide = overlapDur >= 2.0;

    final stamp = DateTime.now().millisecondsSinceEpoch;
    final dir = File(paths[0]).parent.path;

    _setStatus('پوڈکاسٹ: آڈیو مکس کی جا رہی ہے...');
    final audio = '$dir/podcast_audio_$stamp.wav';
    // normalize=0 preserves natural voice volume instead of halving it; alimiter prevents clipping.
    await _agentFfmpeg([
      '-y',
      '-i',
      paths[0],
      '-i',
      paths[1],
      '-filter_complex',
      '[0:a]adelay=${(offsets[0] * 1000).round()}:all=1[a];'
          '[1:a]adelay=${(offsets[1] * 1000).round()}:all=1[b];'
          '[a][b]amix=inputs=2:duration=longest:normalize=0,alimiter=limit=0.95',
      audio,
    ]);

    String? wide;
    if (hasWide) {
      _setStatus('پوڈکاسٹ: دو افراد کا وائیڈ شاٹ بنایا جا رہا ہے...');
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

    _setStatus('پوڈکاسٹ: اسپیکر کے مطابق کیمرہ اینگل منتخب کیے جا رہے ہیں...');
    final found = await FFmpegService.analyzeMultiCamAiSpeakerCuts(
      cameraPaths: paths,
      cameraOffsetsSec: offsets,
      cameraMicPaths: const [null, null],
      cameraMicOffsetsSec: const [0.0, 0.0],
      gridProxyPath: null,
      useVisualMotion: false,
      lipSyncOnly: false,
      totalDurationSec: total,
      minHoldSec: minHoldSec.clamp(1.0, 8.0),
      sensitivity: 0.5,
      wideCameraIndex: null,
      onProgress: (_) {},
    );

    // Insert a 4-second two-person wide shot inside long turns when overlap exists.
    final cuts = <MultiCamCutSegment>[];
    void addCut(double a, double b, int cam) {
      if (b - a > 0.05) {
        cuts.add(MultiCamCutSegment(startSec: a, endSec: b, cameraIndex: cam));
      }
    }

    for (final c in found) {
      var at = c.startSec;
      if (hasWide) {
        while (c.endSec - at > 16) {
          final w = at + 10;
          if (w < bothStart || w + 4 > bothEnd) break;
          addCut(at, w, c.camIndex);
          addCut(w, w + 4, 2);
          at = w + 4;
        }
      }
      addCut(at, c.endSec, c.camIndex);
    }
    if (cuts.isEmpty) {
      throw Exception('کوئی اسپیکر سوئچ نہیں مل سکا');
    }

    final cameras = <MultiCamCameraSource>[
      for (var i = 0; i < 2; i++)
        MultiCamCameraSource(
          id: 'agent_cam_$i',
          label: i == 0 ? 'Host' : 'Guest',
          videoPath: paths[i],
          offsetSec: offsets[i],
          durationSec: lengths[i],
          accentColor: i == 0 ? Colors.blue : Colors.orange,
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
      _setStatus('پوڈکاسٹ: فالتو خاموشی ہٹائی جا رہی ہے...');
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
      // Handle trailing silence where silence_start has no matching silence_end.
      if (starts.length > ends.length) {
        ends.add(total);
      }
      final gaps = <({double start, double end})>[
        for (var i = 0; i < math.min(starts.length, ends.length); i++)
          if (ends[i] - starts[i] > 1.0)
            (
              start: (starts[i] + 0.3).clamp(0.0, total),
              end: (ends[i] - 0.3).clamp(0.0, total),
            ),
      ]..removeWhere((g) => g.end <= g.start + 0.2);

      gapsCount = gaps.length;
      if (gaps.isNotEmpty) {
        _applyTextBasedRippleCuts(gaps);
      }
    }
    _setStatus(
      'پوڈکاسٹ تیار ہے: ${cuts.length} کیمرہ شاٹس، $gapsCount خاموشیاں ہٹائی گئیں۔',
    );
  }
}
