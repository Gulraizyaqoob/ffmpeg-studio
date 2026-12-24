// ignore_for_file: invalid_use_of_protected_member
part of 'home_screen.dart';

extension AgentBridge on _HomeScreenState {
  String _agentState() {
    final b = StringBuffer('Playhead: $_currentSec\nClips:\n');
    for (final c in _clips) {
      b.writeln('${c.name}: start ${c.startSec}, length ${c.durationSec}');
    }
    b.writeln('Captions:');
    for (final c in _captions.take(2500)) {
      b.writeln('[${c.startSec}-${c.endSec}] ${c.text}');
    }
    return b.toString();
  }

  List<AgentTool> _agentTools() {
    double n(dynamic v) => (v as num).toDouble();
    Future<String> done(Future<void> Function() job) async {
      if (_isAnyBusy) throw Exception('Editor is busy');
      await job();
      return _statusMessage;
    }

    return [
      AgentTool('split', 'cut at time. args {sec}', (a) => done(() async {
            await _seekToSeconds(n(a['sec']));
            setState(() => _selectedLayerId = null);
            await _runBladeSplit();
          })),
      AgentTool('delete_ranges', 'ripple delete. args {ranges:[[start,end]]}',
          (a) => done(() async => _applyTextBasedRippleCuts([
                for (final r in a['ranges'] as List)
                  (start: n(r[0]), end: n(r[1]))
              ]))),
      AgentTool('add_captions', 'auto captions for the active video. no args',
          (a) => done(_handleGenerateCaptionsToTrack)),
      AgentTool('remove_silence', 'no args', (a) => done(_handleAutoRemoveSilence)),
      AgentTool('enhance_color', 'no args', (a) => done(_handleAutoColorEnhance)),
      AgentTool('make_reel', 'short sequence. args {title,start,end}',
          (a) => done(() => _createViralShortSequence(
              title: '${a['title']}', startSec: n(a['start']), endSec: n(a['end'])))),
      AgentTool('export', 'open export. no args', (a) => done(_exportTimeline)),
      AgentTool('download_video', 'download a video URL and add it to timeline. args {url}',
          (a) => done(() async {
                final path = await AiToolsService.downloadVideoUrl('${a['url']}',
                    onProgress: (msg, _) => _setStatus(msg));
                await _addMediaToTimeline(path);
              })),
      AgentTool('reels_format', '9:16 crop for reels. no args',
          (a) => done(() async => _applyReelsShortsTemplate())),
      AgentTool('caption_style', 'args {preset: hormozi|capcut_neon|urdu_nastaleeq}',
          (a) => done(() => _applyViralCaptionPreset('${a['preset']}'))),
      AgentTool('export_reel', 'export current sequence as 9:16 1080p. no args',
          (a) => done(() async {
                setState(() => _exportQueue.add(_ExportQueueJob(
                      id: 'q_${DateTime.now().microsecondsSinceEpoch}',
                      label: 'Agent Reel 9:16',
                      ratioMode: '9:16',
                      fitMode: 'crop',
                      targetHeight: 1080,
                      exportInOutOnly: false,
                      estimatedMb: _estimateExportSizeMb(_playableTimelineEndSec, 1080),
                    )));
                await _runExportQueue();
              })),
      AgentTool('quran_captions',
          'verified Arabic ayat with Urdu translation as captions at playhead. args {surah, from, to, secondsEach}',
          (a) => done(() async {
                final surah = n(a['surah']).toInt();
                final from = n(a['from']).toInt();
                final to = n(a['to'] ?? from).toInt();
                final len = n(a['secondsEach'] ?? 6);
                final client = HttpClient();
                final added = <CaptionItem>[];
                try {
                  for (var i = from; i <= to; i++) {
                    final req = await client.getUrl(Uri.parse(
                        'https://api.alquran.cloud/v1/ayah/$surah:$i/editions/quran-uthmani,ur.jalandhry'));
                    final res = await req.close().timeout(const Duration(seconds: 30));
                    final body = await res.transform(utf8.decoder).join();
                    if (res.statusCode != 200) throw Exception('Ayah $surah:$i not found');
                    final d = jsonDecode(body)['data'] as List;
                    final start = _currentSec + (i - from) * len;
                    added.add(CaptionItem(
                        id: 'quran_${surah}_${i}_${DateTime.now().microsecondsSinceEpoch}',
                        startSec: start,
                        endSec: start + len,
                        text: '${d[0]['text']}\n${d[1]['text']}'));
                  }
                } finally {
                  client.close();
                }
                _pushHistory();
                setState(() => _captions
                  ..addAll(added)
                  ..sort((x, y) => x.startSec.compareTo(y.startSec)));
                _setStatus('${added.length} ayat added (surah $surah). Please verify text.');
              })),
      AgentTool('quran_video',
          'ONE continuous HyperFrames 9:16 video (Arabic + Urdu + recitation) for one or many ayat. Call once for a whole range. args {surah, from, to, spoken: none|ur|en}. spoken adds a recorded translation after each Arabic ayah',
          (a) => done(() async {
                final surah = n(a['surah']).toInt();
                final from = n(a['from']).toInt();
                final to = n(a['to'] ?? from).toInt();
                if (to < from) throw Exception('Wrong ayah range');
                final parts = <String>[];
                final spoken = '${a['spoken'] ?? 'none'}';
                final textEdition = spoken == 'en' ? 'en.sahih' : 'ur.jalandhry';
                final voiceEdition = spoken == 'en' ? 'en.walk' : 'ur.khan';
                for (var i = from; i <= to; i++) {
                final ref = '$surah:$i';
                _setStatus('Ayah $ref (${i - from + 1}/${to - from + 1})');
                final client = HttpClient();
                late List d;
                final audio = File('${Directory.systemTemp.path}/ayah_${ref.replaceAll(':', '_')}.mp3');
                try {
                  final req = await client.getUrl(Uri.parse(
                      'https://api.alquran.cloud/v1/ayah/$ref/editions/quran-uthmani,$textEdition,ar.alafasy${spoken == 'none' ? '' : ',$voiceEdition'}'));
                  final res = await req.close();
                  if (res.statusCode != 200) throw Exception('Ayah $ref not found');
                  d = jsonDecode(await res.transform(utf8.decoder).join())['data'] as List;
                  final sound = await (await client.getUrl(Uri.parse('${d[2]['audio']}'))).close();
                  await sound.pipe(audio.openWrite());
                  if (spoken != 'none') {
                    final extra = File('${audio.path}.tr.mp3');
                    await (await (await client.getUrl(Uri.parse('${d[3]['audio']}'))).close())
                        .pipe(extra.openWrite());
                    final both = '${audio.path}.both.mp3';
                    final r = await Process.run(FFmpegService.ffmpegPath, [
                      '-y', '-i', audio.path, '-i', extra.path, '-filter_complex',
                      '[0:a]aresample=44100,aformat=channel_layouts=stereo[a];[1:a]aresample=44100,aformat=channel_layouts=stereo[b];[a][b]concat=n=2:v=0:a=1',
                      both
                    ]);
                    if (r.exitCode != 0) throw Exception('Could not add the translation audio');
                    await File(both).copy(audio.path);
                  }
                } finally {
                  client.close();
                }
                final probe = await Process.run(FFmpegService.ffmpegPath, ['-i', audio.path]);
                final m = RegExp(r'Duration: (\d+):(\d+):([\d.]+)').firstMatch('${probe.stderr}');
                if (m == null) throw Exception('Recitation audio could not be read');
                final len = int.parse(m[1]!) * 3600 + int.parse(m[2]!) * 60 + double.parse(m[3]!) + 1;
                final silent = await HyperFramesService.renderHtmlToVideo(
                  htmlContent: buildQuranHtml('${d[0]['text']}', '${d[1]['text']}', len),
                  durationSec: len,
                  width: 1080,
                  height: 1920,
                  fps: 30,
                  namePrefix: 'quran',
                  onProgress: (msg, _) => _setStatus(msg),
                );
                // Put the recitation inside the video so preview and export both have sound.
                final video = silent.replaceFirst(RegExp(r'\.\w+$'), '_tilawat.mp4');
                final mux = await Process.run(FFmpegService.ffmpegPath, [
                  '-y', '-i', silent, '-i', audio.path, '-map', '0:v', '-map', '1:a',
                  '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-ar', '44100', '-ac', '2', '-af', 'apad', '-shortest', video
                ]);
                if (mux.exitCode != 0) throw Exception('Could not add recitation to video');
                parts.add(video);
                }
                var result = parts.first;
                if (parts.length > 1) {
                  final list = File('${Directory.systemTemp.path}/quran_list.txt');
                  await list.writeAsString(parts
                      .map((v) => "file '${v.replaceAll('\\', '/').replaceAll("'", r"'\''")}'")
                      .join('\n'));
                  result = parts.first.replaceFirst(RegExp(r'\.mp4$'), '_full.mp4');
                  final join = await Process.run(FFmpegService.ffmpegPath, [
                    '-y', '-f', 'concat', '-safe', '0', '-i', list.path,
                    '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-c:a', 'aac', result
                  ]);
                  if (join.exitCode != 0) throw Exception('Could not join ayat');
                }
                _applyReelsShortsTemplate();
                await _addHyperFramesGraphicToTimeline(result, isGreenScreen: false);
              })),
      AgentTool(
          'audio_reels',
          'one new 9:16 sequence per reel: original voice, generated background, editable captions on C1. Needs one uncut source clip with captions. Does not export. args {reels:[{title,start,end}]}',
          (a) => done(() async {
                if (_clips.length != 1) throw Exception('Keep only the one source video on the timeline');
                if (_captions.isEmpty) throw Exception('Add captions first');
                final clip = _clips.first;
                final source = List<CaptionItem>.of(_captions);
                final style = _captionStyle.copy()
                  ..yPosition = 0.55
                  ..xPosition = 0.5
                  ..fontSize = 36.0;
                final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
                final out = await Directory('$home/Downloads/agent_reels').create(recursive: true);
                final stamp = DateTime.now().millisecondsSinceEpoch;
                final reels = (a['reels'] as List).take(5).toList();
                for (var i = 0; i < reels.length; i++) {
                  final from = n(reels[i]['start']), to = n(reels[i]['end']);
                  final len = to - from;
                  if (len < 5 || len > 90) throw Exception('Reel ${i + 1} must be 5-90 seconds');
                  _setStatus('Reel ${i + 1}/${reels.length}');
                  final caps = <CaptionItem>[
                    for (final c in source)
                      if (c.endSec > from && c.startSec < to)
                        CaptionItem(
                            id: 'reel_${stamp}_${i}_${c.startSec}',
                            startSec: (c.startSec - from).clamp(0.0, len).toDouble(),
                            endSec: (c.endSec - from).clamp(0.0, len).toDouble(),
                            text: c.text)
                  ];
                  final visual = await HyperFramesService.renderHtmlToVideo(
                    htmlContent: buildReelHtml('${reels[i]['title']}', const [], len, i),
                    durationSec: len,
                    width: 1080,
                    height: 1920,
                    fps: 30,
                    namePrefix: 'reel',
                    onProgress: (msg, _) => _setStatus(msg),
                  );
                  final file = '${out.path}/reel_${stamp}_${i + 1}.mp4';
                  final sourceStart = from - clip.startSec + clip.trimStartSec;
                  final mux = await Process.run(FFmpegService.ffmpegPath, [
                    '-y', '-i', visual, '-ss', '$sourceStart', '-t', '$len', '-i', clip.path,
                    '-map', '0:v', '-map', '1:a', '-c:v', 'libx264', '-pix_fmt', 'yuv420p',
                    '-c:a', 'aac', '-shortest', file
                  ]);
                  if (mux.exitCode != 0) throw Exception('Reel ${i + 1}: could not add the voice');
                  final reelClip = VideoClipItem(
                      id: 'reel_v1_${stamp}_$i',
                      path: file,
                      name: 'reel_${i + 1}.mp4',
                      startSec: 0,
                      durationSec: len,
                      trimStartSec: 0,
                      sourceDurationSec: len);
                  _saveCurrentSequenceState();
                  setState(() {
                    _sequenceCounter++;
                    _sequences.add(_SequenceData(
                      id: 'seq_reel_${stamp}_$i',
                      name: 'Reel ${i + 1}',
                      clips: [reelClip],
                      selectedClipId: reelClip.id,
                      captions: caps,
                      rawCaptions: _buildRawBaseCaptions(caps),
                      captionStyle: style.copy(),
                      aspectRatioMode: '9:16',
                      aspectFitMode: 'crop',
                      fps: 30,
                      videoAspectRatio: 9.0 / 16.0,
                      resolutionBadge: '1080x1920',
                      previewPath: file,
                    ));
                  });
                }
                await _switchToSequence(_sequences.length - reels.length);
                _setStatus('${reels.length} reel sequences ready. Edit captions on C1, then export each.');
              })),
      AgentTool('podcast_edit', 'full host+guest multicam edit with two-person shots and silence removal; opens file pickers. no args',
          (a) => done(_agentPodcast)),
      AgentTool('voiceover', 'TTS narration, never for Quran ayat. args {text, lang: ur|en|ar}',
          (a) => done(() async {
                const voices = {'ur': 'ur-PK-AsadNeural', 'en': 'en-US-GuyNeural', 'ar': 'ar-SA-HamedNeural'};
                final path = await AiToolsService.generateEdgeVoiceover(
                    text: '${a['text']}', voiceId: voices[a['lang']] ?? voices['ur']!);
                await _addMediaToTimeline(path);
              })),
      AgentTool('undo', 'undo last edit. no args', (a) => done(() async => _undo())),
    ];
  }

  void _openAgent() {
    if (_agentWindow != null) return _closeAgent();
    _agentWindow = OverlayEntry(
      builder: (_) => AgentPanel(
          tools: _agentTools(), readState: _agentState, onClose: _closeAgent),
    );
    Overlay.of(context).insert(_agentWindow!);
  }

  void _closeAgent() {
    _agentWindow?.remove();
    _agentWindow = null;
  }
}

OverlayEntry? _agentWindow;
