// ignore_for_file: invalid_use_of_protected_member
part of 'home_screen.dart';

extension AgentPowerTools on _HomeScreenState {
  /// Feature #1: Smart AI Retake & Filler-Word Cutter!
  /// Detects repeated/stumbled takes and standalone filler segments in C1 captions,
  /// keeping ONLY the final clean delivery and ripple-cutting bad takes in one undoable step.
  Future<String> _agentRemoveRetakes({bool removeFillers = true}) async {
    if (_clips.isEmpty) throw Exception('Add a video on V1 timeline first.');
    _setStatus('Retake Cutter: preparing transcript on C1...');
    final caps = await _ensureTranscriptForAutoBRoll();
    if (caps.length < 2) {
      return 'Transcript is too short or has no repeated takes to remove.';
    }

    final enriched = await AudioCueAnalyzerService.enrichExistingCaptions(
      captions: caps,
      mediaPath: _activePreviewClip?.path,
      language: _whisperLang,
      clipOffsetSec: _activePreviewClip?.startSec ?? 0.0,
    );

    final numbered = (enriched != null && enriched.segments.isNotEmpty)
        ? enriched.toAgentPromptText(maxSegments: 260)
        : [
            for (var i = 0; i < caps.length && i < 300; i++)
              '#$i [${caps[i].startSec.toStringAsFixed(2)}-${caps[i].endSec.toStringAsFixed(2)}] ${caps[i].text.replaceAll('\n', ' ')}'
          ].join('\n');

    _setStatus('Retake Cutter: scanning for repeated takes & stumbles...');
    final raw = await AiToolsService.agentGemini({
      'contents': [
        {
          'parts': [
            {
              'text': '''
Analyze this chronological Enriched Transcript (containing inline [PAUSE Xs], [SILENCE Xs], [BREATH], [LAUGHTER] cues and {safeCut:start..end} timestamps) to find mistakes to cut out:
1. RETAKES / FALSE STARTS: When the speaker says a sentence/phrase, stumbles or stops, and repeats the same idea right after — mark the EARLIER failed attempt(s) for removal and KEEP the final best delivery!
${removeFillers ? '2. FILLERS: Mark standalone filler-only segments (like "um", "uh", "اُم", "آہ", false throat-clearing starts) that carry no real meaning.' : ''}
3. NATURAL CUT BOUNDARIES: Always align cut `start` and `end` timestamps to natural `[PAUSE]`, `[SILENCE]`, or `{safeCut}` midpoints rather than cutting mid-word or mid-`[BREATH]` to avoid harsh jump cuts.
Be conservative: NEVER delete unique meaningful content. If there are no retakes/fillers, return empty [].

Return ONLY a JSON object:
{"cuts":[{"start":12.40,"end":15.10,"reason":"repeated take"}]}

ENRICHED TRANSCRIPT:
$numbered'''
            }
          ]
        }
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.1,
      },
    });

    final list = AgentJson.decodeList(raw, const ['cuts', 'ranges', 'retakes', 'items']);
    final ranges = <({double start, double end})>[];
    for (final item in list) {
      if (item is Map) {
        final a = double.tryParse('${item['start'] ?? -1}') ?? -1.0;
        final b = double.tryParse('${item['end'] ?? -1}') ?? -1.0;
        if (a >= 0 && b - a >= 0.25) {
          ranges.add((start: a, end: b));
        }
      }
    }
    if (ranges.isEmpty) {
      _setStatus('No repeated takes or filler segments detected.');
      return 'No repeated retakes or filler segments found — speech looks clean!';
    }

    final savedSec =
        ranges.fold<double>(0.0, (sum, r) => sum + (r.end - r.start));
    _applyTextBasedRippleCuts(ranges);
    final msg =
        'Removed ${ranges.length} retake/filler segment(s) • Saved ${savedSec.toStringAsFixed(1)}s (Ctrl+Z Undo)';
    _setStatus(msg);
    return msg;
  }

  /// Feature #2: Multimodal Gemini Vision Scene Analyzer (works even on 100% silent videos!).
  Future<String> _agentAnalyzeVision({
    bool autoCutBad = false,
    bool autoColor = false,
    int sampleCount = 8,
    String lang = 'ur',
  }) async {
    final clip = _selectedClip ??
        _activePreviewClip ??
        (_clips.isNotEmpty ? _clips.first : null);
    if (clip == null) throw Exception('Add a video clip on V1 timeline first.');

    final res = await AgentVisionThumbService.analyzeVideoScenes(
      clip.path,
      sampleCount: sampleCount,
      lang: lang,
      onStatus: _setStatus,
    );

    if (autoColor && res.colorFix != null) {
      final cf = res.colorFix!;
      _pushHistory();
      setState(() {
        _brightness = cf.brightness;
        _contrast = cf.contrast;
        _saturation = cf.saturation;
        _colorWarmth = cf.warmth;
        _showStatusCard = true;
      });
    }

    var cutApplied = 0;
    if (autoCutBad && res.badRanges.isNotEmpty) {
      final shifted = [
        for (final r in res.badRanges)
          (start: clip.startSec + r.start, end: clip.startSec + r.end)
      ];
      cutApplied = shifted.length;
      _applyTextBasedRippleCuts(shifted);
    }

    final sb = StringBuffer();
    sb.writeln(res.summary);
    sb.writeln(
        'Best thumbnail frame: ${(clip.startSec + res.bestThumbSec).toStringAsFixed(1)}s');
    for (final sc in res.scenes) {
      sb.writeln('• ${sc.sec.toStringAsFixed(1)}s [${sc.score}/10]: ${sc.desc}');
    }
    if (autoColor && res.colorFix != null) {
      sb.writeln('✓ Vision color grade applied.');
    }
    if (cutApplied > 0) {
      sb.writeln('✓ Auto-cut $cutApplied unusable/blurry shot(s).');
    } else if (res.badRanges.isNotEmpty) {
      sb.writeln(
          'Detected ${res.badRanges.length} weak/blurry range(s): ${res.badRanges.map((r) => '${r.start.toStringAsFixed(1)}-${r.end.toStringAsFixed(1)}s').join(', ')}');
    }
    _setStatus(
        'Vision analysis complete (${res.scenes.length} keyframes inspected).');
    return sb.toString().trim();
  }

  /// Helper that drops a subtle synthesized transition whoosh SFX at [atSec] on A2.
  Future<void> _dropSubtleTransitionSfx(double atSec, int idx) async {
    final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
    final dir =
        await Directory('$home/Downloads/agent_sfx').create(recursive: true);
    final out =
        '${dir.path}/polish_whoosh_${DateTime.now().millisecondsSinceEpoch}_$idx.wav';
    final r = await Process.run(FFmpegService.ffmpegPath, [
      '-y',
      '-f',
      'lavfi',
      '-i',
      'anoisesrc=d=0.55:c=pink,bandpass=f=680:width_type=h:w=850,volume=0.35,afade=t=in:d=0.18,afade=t=out:st=0.28:d=0.27',
      '-ac',
      '2',
      '-ar',
      '44100',
      out,
    ]);
    if (r.exitCode != 0 || !File(out).existsSync()) return;
    _addFileToMediaPool(out, silent: true);
    final lid = 'sfx_polish_${DateTime.now().microsecondsSinceEpoch}_$idx';
    final start = atSec.clamp(0.0, 99999.0).toDouble();
    final layer = TimelineLayer(
      id: lid,
      type: 'audio',
      name: 'Whoosh SFX',
      content: out,
      startSec: start,
      endSec: start + 0.55,
      position: 'a2',
      trackLane: 0,
    )..sourceDurationSec = 0.55;
    setState(() {
      _layers.add(layer);
      _layerStyles[lid] = LayerStyle();
    });
  }

  /// Feature #3: 1-Prompt Autonomous Full Video Polish!
  Future<String> _agentFullVideoPolish({
    bool cleanAudio = true,
    bool removeSilence = true,
    bool removeRetakes = true,
    String captionPreset = 'urdu_nastaleeq',
    int brollCount = 4,
    bool addSfx = true,
  }) async {
    if (_clips.isEmpty) throw Exception('Add a video on V1 timeline first.');
    final stepsDone = <String>[];

    if (cleanAudio && !FFmpegService.isCancelRequested) {
      final clip = _selectedClip ?? _activePreviewClip ?? _clips.first;
      _setStatus('Full Polish (1/6): Cleaning background voice noise...');
      try {
        final clean = await AiToolsService.removeVoiceNoise(
          clip.path,
          onProgress: (m, _) => _setStatus('Full Polish (1/6): $m'),
        );
        _addFileToMediaPool(clean);
        await _replaceClipInTimeline(clip, clean, autoPlay: false);
        stepsDone.add('Voice noise cleaned');
      } catch (_) {}
    }

    if (removeSilence && !FFmpegService.isCancelRequested) {
      _setStatus('Full Polish (2/6): Removing silent pauses...');
      await _handleAutoRemoveSilence();
      stepsDone.add('Silent pauses cut');
    }

    if (!FFmpegService.isCancelRequested) {
      _setStatus('Full Polish (3/6): Generating C1 captions...');
      await _ensureTranscriptForAutoBRoll();
      if (_captions.isNotEmpty) {
        stepsDone.add('${_captions.length} C1 captions');
        if (removeRetakes) {
          _setStatus('Full Polish (4/6): Cutting repeated retakes & stumbles...');
          try {
            await _agentRemoveRetakes(removeFillers: true);
            stepsDone.add('Retakes checked');
          } catch (_) {}
        }
      }
    }

    if (!FFmpegService.isCancelRequested) {
      _setStatus('Full Polish (5/6): Enhancing color & styling captions...');
      if (_captions.isNotEmpty) {
        await _applyViralCaptionPreset(captionPreset);
      }
      await _handleAutoColorEnhance();
      stepsDone.add('Color & "$captionPreset" captions styled');
    }

    if (brollCount > 0 &&
        _captions.isNotEmpty &&
        !FFmpegService.isCancelRequested) {
      _setStatus('Full Polish (6/6): Building $brollCount Smart B-Rolls & SFX...');
      final beforeLayers = _layers.length;
      final brollTool = _agentTools().firstWhere((t) => t.name == 'auto_broll');
      await brollTool.run({'mode': 'mix', 'count': brollCount, 'ken_burns': true});
      final newBrolls = _layers
          .skip(beforeLayers)
          .where((l) => l.type == 'video' || l.type == 'image')
          .toList();
      if (addSfx && newBrolls.isNotEmpty) {
        for (var i = 0; i < newBrolls.length; i++) {
          await _dropSubtleTransitionSfx(newBrolls[i].startSec, i);
        }
      }
      setState(() => _autoDucking = true);
      stepsDone.add('${newBrolls.length} V2 B-Rolls${addSfx ? ' + SFX' : ''}');
    }

    final summary = 'Full Video Polish complete: ${stepsDone.join(' • ')}!';
    _setStatus(summary);
    return summary;
  }

  Future<String> _generateSceneVoiceoverResilient({
    required String text,
    required String voiceId,
    required String workDirPath,
    required int sceneIndex,
  }) async {
    final cleanText = text
        .replaceAll(RegExp(r'[*_#`~<>]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final pth = await AiToolsService.generateEdgeVoiceover(
          text: cleanText,
          voiceId: voiceId,
        );
        if (File(pth).existsSync() && File(pth).lengthSync() > 400) {
          return pth;
        }
      } catch (_) {
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 800));
        }
      }
    }
    // Offline fallback: generate silent audio matching natural reading duration
    final estDur =
        (cleanText.split(' ').length * 0.48).clamp(3.0, 14.0).toDouble();
    final silentWav = '$workDirPath/vo_fallback_$sceneIndex.wav';
    await Process.run(FFmpegService.ffmpegPath, [
      '-y',
      '-f',
      'lavfi',
      '-i',
      'anullsrc=r=44100:cl=stereo',
      '-t',
      estDur.toStringAsFixed(2),
      silentWav,
    ]);
    return silentWav;
  }

  /// Feature #4: Zero-Footage Topic-to-Full-Video Documentary / Reel Maker!
  /// Fault-tolerant across JSON shapes, Edge TTS hiccups, and stock image downloads!
  Future<String> _agentTopicToVideo({
    required String topic,
    int sceneCount = 5,
    String lang = 'ur',
    String gender = 'male',
    String ratio = '9:16',
  }) async {
    final cleanTopic = topic.trim();
    if (cleanTopic.isEmpty) throw Exception('Provide a topic for the video.');
    final count = sceneCount.clamp(3, 8);
    final isPortrait = ratio != '16:9';
    final isUr = lang.toLowerCase() != 'en';

    _setStatus('Topic-to-Video: writing $count-scene script for "$cleanTopic"...');
    final langRule = isUr
        ? 'Write `narration` in natural spoken Urdu script (اردو رسم الخط — NEVER Hindi/Devanagari).'
        : 'Write `narration` in engaging spoken English.';

    final scriptRaw = await AiToolsService.agentGemini({
      'contents': [
        {
          'parts': [
            {
              'text': '''
Write a captivating $count-scene short documentary / viral video script on: "$cleanTopic".
$langRule
Each scene `narration` should be 1-2 punchy sentences (8-18 words).
For visuals, set `kind`: "stock" with a simple 1-3 word English noun photographic `query` (e.g. "honeybee flower", "beehive honeycomb", "ancient library"), and 1 key fact scene to `kind`: "hyperframes" with crisp English `title`, `subtitle`, `stat` (e.g. "100%"), and `template` (callout_card|stat_counter|quote_box).

Return ONLY a JSON object:
{"scenes":[{"narration":"...","kind":"stock","query":"honeybee flower","template":"callout_card","title":"Amazing Fact","subtitle":"","stat":"99%"}]}'''
            }
          ]
        }
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.35,
      },
    });

    final scenes = AgentJson.decodeList(
      scriptRaw,
      const ['scenes', 'script', 'items', 'parts'],
    ).take(count).toList();
    if (scenes.isEmpty) {
      throw Exception('Could not generate video script for "$cleanTopic".');
    }

    final female = gender.toLowerCase() == 'female';
    final voiceId = isUr
        ? (female ? 'ur-PK-UzmaNeural' : 'ur-PK-AsadNeural')
        : (female ? 'en-US-JennyNeural' : 'en-US-GuyNeural');

    final outW = isPortrait ? 1080 : 1920;
    final outH = isPortrait ? 1920 : 1080;
    final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
    final workDir = await Directory(
      '$home/Downloads/agent_documentaries/doc_${DateTime.now().millisecondsSinceEpoch}',
    ).create(recursive: true);

    final sceneVideos = <String>[];
    final sceneNarrations = <String>[];
    const kbModes = ['zoom_in', 'zoom_out', 'pan_left', 'pan_right'];

    for (var i = 0; i < scenes.length; i++) {
      if (!mounted || FFmpegService.isCancelRequested) break;
      final sc = scenes[i];
      if (sc is! Map) continue;
      final narration = '${sc['narration'] ?? sc['text'] ?? ''}'.trim();
      if (narration.isEmpty) continue;

      _setStatus(
          'Topic-to-Video: recording AI voiceover (${i + 1}/${scenes.length})...');
      final voPath = await _generateSceneVoiceoverResilient(
        text: narration,
        voiceId: voiceId,
        workDirPath: workDir.path,
        sceneIndex: i + 1,
      );
      final voDur =
          (await AgentVisionThumbService.probeVideoDuration(voPath) + 0.35)
              .clamp(2.5, 25.0)
              .toDouble();

      final kind = '${sc['kind'] ?? 'stock'}'.toLowerCase();
      String? silentVisual;

      if (kind != 'hyperframes') {
        final query = '${sc['query'] ?? cleanTopic}'.trim();
        _setStatus(
            'Topic-to-Video: fetching & animating "$query" (${i + 1}/${scenes.length})...');
        try {
          final img = await BrollStockService.fetchStockImage(
            query.isEmpty ? cleanTopic : query,
            portrait: isPortrait,
            seed: i + 1,
          );
          // If it's a real photograph (not the blank fallback canvas), animate with Ken Burns!
          if (!p.basename(img).startsWith('fallback_canvas_')) {
            silentVisual = await FFmpegService.applyKenBurnsToImage(
              img,
              durationSec: voDur,
              mode: kbModes[i % kbModes.length],
              zoomPercent: 16.0,
              width: outW,
              height: outH,
              fps: 30,
              onProgress: (_) {},
            );
          }
        } catch (_) {
          silentVisual = null;
        }
      }

      // Render HyperFrames motion card whenever kind == 'hyperframes' OR if stock visual fell back!
      if (silentVisual == null || !File(silentVisual).existsSync()) {
        _setStatus(
            'Topic-to-Video: rendering animated scene card ${i + 1}/${scenes.length}...');
        final html = BrollStockService.buildHyperFramesBrollHtml(
          template: '${sc['template'] ?? 'callout_card'}',
          title: '${sc['title'] ?? narration}',
          subtitle: '${sc['subtitle'] ?? cleanTopic}',
          stat: '${sc['stat'] ?? '#${i + 1}'}',
          durationSec: voDur,
          greenScreen: false,
          portrait: isPortrait,
          colorIndex: i,
        );
        silentVisual = await HyperFramesService.renderHtmlToVideo(
          htmlContent: html,
          durationSec: voDur,
          width: outW,
          height: outH,
          fps: 30,
          namePrefix: 'doc_hf_$i',
          onProgress: (msg, _) => _setStatus(msg),
        );
      }

      final muxed = '${workDir.path}/scene_${i + 1}.mp4';
      final mux = await Process.run(FFmpegService.ffmpegPath, [
        '-y',
        '-i',
        silentVisual,
        '-i',
        voPath,
        '-map',
        '0:v',
        '-map',
        '1:a',
        '-vf',
        'scale=$outW:$outH:force_original_aspect_ratio=decrease,pad=$outW:$outH:(ow-iw)/2:(oh-ih)/2,setsar=1',
        '-r',
        '30',
        '-c:v',
        'libx264',
        '-pix_fmt',
        'yuv420p',
        '-c:a',
        'aac',
        '-ar',
        '44100',
        '-ac',
        '2',
        '-af',
        'apad',
        '-shortest',
        muxed,
      ]);
      if (mux.exitCode != 0) {
        throw Exception('Could not combine scene ${i + 1} audio and video.');
      }
      sceneVideos.add(muxed);
      sceneNarrations.add(narration);
    }

    if (sceneVideos.isEmpty) {
      throw Exception('No scenes could be generated.');
    }

    if (isPortrait) {
      _applyReelsShortsTemplate();
    } else {
      setState(() {
        _aspectRatioMode = '16:9';
        _aspectFitMode = 'fit';
        _videoAspectRatio = 16.0 / 9.0;
      });
    }

    final beforeClipCount = _clips.length;
    await _addHyperFramesCartoonScenesToTimeline(
      sceneVideos,
      autoTransitions: true,
    );
    final addedClips = _clips.sublist(beforeClipCount);

    // Populate synced editable C1 captions matched to each added V1 scene clip's exact timestamps!
    _pushHistory();
    final addedCaps = <CaptionItem>[];
    final stamp = DateTime.now().microsecondsSinceEpoch;
    for (var i = 0; i < addedClips.length && i < sceneNarrations.length; i++) {
      final clip = addedClips[i];
      addedCaps.add(CaptionItem(
        id: 'doc_cap_${stamp}_$i',
        startSec: clip.startSec,
        endSec: clip.endSec,
        text: sceneNarrations[i],
      ));
      if (i > 0) {
        await _dropSubtleTransitionSfx(clip.startSec, i);
      }
    }

    setState(() {
      _captions
        ..addAll(addedCaps)
        ..sort((a, b) => a.startSec.compareTo(b.startSec));
      _rawCaptions
        ..clear()
        ..addAll(_buildRawBaseCaptions(_captions));
      _captionListRev++;
    });
    await _applyViralCaptionPreset(isUr ? 'urdu_nastaleeq' : 'hormozi');

    final msg =
        'Created ${sceneVideos.length}-scene documentary on "$cleanTopic" with AI voiceover, visuals, Dissolve transitions & editable C1 captions!';
    _setStatus(msg);
    return msg;
  }

  /// Feature #5a: AI Viral Thumbnail Maker.
  Future<String> _agentGenerateThumbnail({
    String? headline,
    String subtitle = '',
    double? atSec,
    bool cutoutSubject = true,
    bool portrait = false,
    String style = 'viral_yellow',
    bool openInStudio = true,
  }) async {
    final clip = _selectedClip ??
        _activePreviewClip ??
        (_clips.isNotEmpty ? _clips.first : null);
    if (clip == null) throw Exception('Add a video on V1 timeline first.');

    var hook = (headline ?? '').trim();
    if (hook.isEmpty) {
      final sampleText =
          _captions.take(40).map((c) => c.text).join(' ').trim();
      final raw = await AiToolsService.agentGemini({
        'contents': [
          {
            'parts': [
              {
                'text':
                    'Write ONE ultra-catchy 3-to-5 word YouTube thumbnail headline (in Urdu script اردو رسم الخط if topic is Urdu, or English if English; NEVER Hindi/Devanagari) for: "${sampleText.isEmpty ? clip.name : sampleText}". Return ONLY the headline text.'
              }
            ]
          }
        ],
      });
      hook = raw.trim().replaceAll('"', '');
    }

    final pngPath = await AgentVisionThumbService.createViralThumbnail(
      videoPath: clip.path,
      headline: hook,
      subtitle: subtitle,
      atSec: atSec,
      cutoutSubject: cutoutSubject,
      portrait: portrait,
      style: style,
      onStatus: _setStatus,
    );
    _addFileToMediaPool(pngPath);
    if (openInStudio) {
      _openImageEditorStudio();
    }
    final msg =
        'Viral Thumbnail saved: $pngPath${openInStudio ? ' (opened in Image Studio)' : ''}';
    _setStatus(msg);
    return msg;
  }

  /// Feature #5b: YouTube Chapters + 5 Viral Titles + SEO Description & Timeline Markers!
  Future<String> _agentYouTubeSeoPackage({String lang = 'ur'}) async {
    if (_clips.isEmpty) throw Exception('Add a video on V1 timeline first.');
    String content;
    if (_captions.isNotEmpty) {
      content = _captions
          .take(260)
          .map((c) => '[${c.startSec.toStringAsFixed(1)}s] ${c.text}')
          .join('\n');
    } else {
      final clip = _selectedClip ?? _activePreviewClip ?? _clips.first;
      final vis = await AgentVisionThumbService.analyzeVideoScenes(
        clip.path,
        sampleCount: 6,
        lang: lang,
        onStatus: _setStatus,
      );
      content =
          '${vis.summary}\n${vis.scenes.map((s) => '[${s.sec.toStringAsFixed(1)}s] ${s.desc}').join('\n')}';
    }

    _setStatus(
        'Generating YouTube Chapters, Viral Titles & SEO Description...');
    final pkg = await AgentVisionThumbService.createYouTubeSeoPackage(
      transcriptOrSummary: content,
      totalDurationSec: _playableTimelineEndSec,
      lang: lang,
    );

    if (pkg.chapters.isNotEmpty) {
      _pushHistory();
      final stamp = DateTime.now().microsecondsSinceEpoch;
      setState(() {
        for (var i = 0; i < pkg.chapters.length; i++) {
          _markers.add(TimelineMarker(
            id: 'yt_mk_${stamp}_$i',
            timeSec: pkg.chapters[i].sec,
            label: pkg.chapters[i].title,
            note: 'YouTube Chapter',
            colorHex: '#F59E0B',
          ));
        }
        _markers.sort((a, b) => a.timeSec.compareTo(b.timeSec));
      });
    }

    _setStatus('YouTube SEO Package saved: ${pkg.savedFilePath}');
    return '${pkg.formattedText}\n\nSaved to: ${pkg.savedFilePath}';
  }

  /// Feature #7a: Save current styling, LUT, font, logo, and intro/outro as a named Brand Kit.
  Future<String> _agentSaveBrandKit({
    String name = 'My Channel',
    String? logoPath,
    String? watermarkText,
    String? introVideoPath,
    String? outroVideoPath,
  }) async {
    String? detectedLogo = logoPath;
    if (detectedLogo == null || detectedLogo.isEmpty) {
      final imgLayer = _layers
          .where((l) => l.type == 'image' && File(l.content).existsSync())
          .firstOrNull;
      detectedLogo = imgLayer?.content ?? _watermarkPath;
    }
    final kit = AgentBrandKit(
      name: name.trim().isEmpty ? 'My Channel' : name.trim(),
      logoPath: detectedLogo,
      logoPosition: _watermarkPosition,
      logoSize: _logoWidth.round(),
      watermarkText: watermarkText ??
          (_isTextWatermark ? _wmTextController.text.trim() : null),
      captionPreset: _activeCaptionPresetByTrack['C1'] ?? 'urdu_nastaleeq',
      captionFont: _captionStyle.fontPresetName,
      captionFontSize: _captionStyle.fontSize,
      captionTextColor: _captionStyle.textColorHex,
      captionHighlightColor: _captionStyle.karaokeHighlightColorHex,
      captionYPos: _captionStyle.yPosition,
      captionBgBox: _captionStyle.hasBackgroundBox,
      colorPreset: _selectedColorPreset,
      lutId: _selectedBuiltInLutId,
      aspectRatio: _aspectRatioMode,
      cinematicBars: _cinematicBarsEnabled,
      introVideoPath: introVideoPath,
      outroVideoPath: outroVideoPath,
    );
    AgentBrandService.saveKit(kit);
    final msg =
        'Saved Brand Kit "${kit.name}" (Font: ${kit.captionFont}, Preset: ${kit.captionPreset}, LUT: ${kit.lutId ?? 'none'}).';
    _setStatus(msg);
    return msg;
  }

  /// Feature #7b: Apply a saved Channel Brand Kit in 1 click!
  Future<String> _agentApplyBrandKit({String? name}) async {
    final kit = AgentBrandService.findKit(name);
    if (kit == null) {
      throw Exception(
          'No saved Brand Kit found. Ask me to save your Brand Kit first!');
    }

    await _applyViralCaptionPreset(kit.captionPreset);
    _pushHistory();
    setState(() {
      final resolvedFont = StudioFontManager.resolvePath(kit.captionFont);
      if (resolvedFont != null && resolvedFont.isNotEmpty) {
        _captionStyle.fontPresetName =
            StudioFontManager.displayNameForPath(resolvedFont);
        _captionStyle.customFontPath = resolvedFont;
      } else {
        _captionStyle.fontPresetName = kit.captionFont;
      }
      _captionStyle.fontSize = kit.captionFontSize;
      _captionStyle.textColorHex = kit.captionTextColor;
      _captionStyle.karaokeHighlightColorHex = kit.captionHighlightColor;
      _captionStyle.yPosition = kit.captionYPos;
      _captionStyle.hasBackgroundBox = kit.captionBgBox;
      _cinematicBarsEnabled = kit.cinematicBars;
      if (kit.aspectRatio != 'auto') {
        _aspectRatioMode = kit.aspectRatio;
      }
    });
    await _syncCaptionFontPreview(trackId: 'C1');

    if (kit.lutId != null && kit.lutId!.isNotEmpty) {
      final match = FFmpegService.builtInLutPack
          .where((l) => l.id == kit.lutId)
          .firstOrNull;
      if (match != null) {
        await _handleSelectBuiltInLut(match.id, match.name);
      }
    }

    if (kit.logoPath != null && File(kit.logoPath!).existsSync()) {
      final dur = _playableTimelineEndSec > 1.0 ? _playableTimelineEndSec : 15.0;
      final lid = 'brand_logo_${DateTime.now().microsecondsSinceEpoch}';
      final logoLayer = TimelineLayer(
        id: lid,
        type: 'image',
        name: 'Brand Logo',
        content: kit.logoPath!,
        startSec: 0.0,
        endSec: dur,
        position: kit.logoPosition,
        size: kit.logoSize.clamp(60, 480),
        trackLane: 1,
      );
      setState(() {
        _layers.add(logoLayer);
        _layerStyles[lid] = LayerStyle();
      });
    } else if (kit.watermarkText != null && kit.watermarkText!.isNotEmpty) {
      final lid = 'brand_wm_${DateTime.now().microsecondsSinceEpoch}';
      final dur = _playableTimelineEndSec > 1.0 ? _playableTimelineEndSec : 15.0;
      final wmLayer = TimelineLayer(
        id: lid,
        type: 'text',
        name: kit.watermarkText!,
        content: kit.watermarkText!,
        startSec: 0.0,
        endSec: dur,
        position: kit.logoPosition,
        size: 30,
        color: '#FFFFFF',
        bgOpacity: 0.35,
        isBold: true,
      );
      setState(() {
        _layers.add(wmLayer);
        _layerStyles[lid] = LayerStyle();
      });
    }

    if (kit.outroVideoPath != null && File(kit.outroVideoPath!).existsSync()) {
      await _addMediaToTimeline(kit.outroVideoPath!, autoPlay: false);
    }

    final msg = 'Applied Brand Kit "${kit.name}"!';
    _setStatus(msg);
    return msg;
  }

  /// Feature #8: Smart Background Hum / Ambient Pad / BGM + Auto-Ducking + Beat-Sync Cuts!
  Future<String> _agentAddBgmAndBeats({
    String? audioPath,
    String style = 'islamic_hum',
    bool autoDuck = true,
    bool beatSyncCuts = false,
    int beatsPerCut = 4,
    double bpm = 90.0,
  }) async {
    final totalDur = (_clips.isNotEmpty ? _playableTimelineEndSec : 15.0)
        .clamp(3.0, 3600.0)
        .toDouble();
    String finalAudio = (audioPath ?? '').trim();

    if (finalAudio.isEmpty && style.toLowerCase() == 'picker') {
      final picked = await FilePicker.platform.pickFiles(
        dialogTitle: 'Select Background Audio / Nasheed / Music',
        type: FileType.audio,
      );
      if (picked == null || picked.files.single.path == null) {
        throw Exception('No audio file selected.');
      }
      finalAudio = picked.files.single.path!;
    }

    if (finalAudio.isEmpty || !File(finalAudio).existsSync()) {
      final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
      final dir =
          await Directory('$home/Downloads/agent_bgm').create(recursive: true);
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final st = style.trim().toLowerCase();
      finalAudio = '${dir.path}/bgm_${st}_$stamp.wav';
      _setStatus(
          'Synthesizing "$st" background audio (${totalDur.toStringAsFixed(0)}s)...');

      final fadeOutStart = math.max(0.5, totalDur - 2.0).toStringAsFixed(2);
      final durStr = totalDur.toStringAsFixed(2);
      final beatHz =
          (bpm.clamp(50.0, 160.0).toDouble() / 60.0).toStringAsFixed(3);
      final expr = switch (st) {
        'cinematic_pulse' =>
          "aevalsrc='0.09*(sin(2*PI*110*t)+0.6*sin(2*PI*164.81*t)+0.4*sin(2*PI*220*t))*(0.65+0.35*sin(2*PI*$beatHz*t))':s=44100:d=$durStr",
        'lofi_beat' =>
          "aevalsrc='0.08*(sin(2*PI*130.81*t)+0.55*sin(2*PI*196*t)+0.45*sin(2*PI*246.94*t))*(0.55+0.45*abs(sin(PI*$beatHz*t)))':s=44100:d=$durStr",
        _ =>
          "aevalsrc='0.08*(sin(2*PI*146.83*t)+0.65*sin(2*PI*220*t)+0.4*sin(2*PI*293.66*t))*(0.78+0.22*sin(2*PI*0.18*t))':s=44100:d=$durStr",
      };

      final r = await Process.run(FFmpegService.ffmpegPath, [
        '-y',
        '-f',
        'lavfi',
        '-i',
        '$expr,lowpass=f=1200,afade=t=in:d=1.5,afade=t=out:st=$fadeOutStart:d=2.0',
        '-ac',
        '2',
        '-ar',
        '44100',
        finalAudio,
      ]);
      if (r.exitCode != 0) {
        throw Exception('Could not generate background audio bed.');
      }
    }

    _addFileToMediaPool(finalAudio);
    final audDur = await AgentVisionThumbService.probeVideoDuration(finalAudio);
    final playDur = math.min(totalDur, audDur);
    final lid = 'bgm_a2_${DateTime.now().microsecondsSinceEpoch}';
    _pushHistory();
    setState(() {
      _autoDucking = autoDuck;
      _layers.add(
        TimelineLayer(
          id: lid,
          type: 'audio',
          name: 'BGM: ${p.basename(finalAudio)}',
          content: finalAudio,
          startSec: 0.0,
          endSec: playDur,
          position: 'a2',
          trackLane: 0,
        )..sourceDurationSec = audDur,
      );
      _layerStyles[lid] = LayerStyle();
    });

    if (beatSyncCuts && _clips.isNotEmpty) {
      final stepSec = 60.0 / bpm.clamp(50.0, 160.0).toDouble();
      final beats = <double>[
        for (var t = stepSec; t < totalDur - 0.3; t += stepSec) t
      ];
      if (_clips.length >= 2) {
        _autoBeatSyncV1Clips(beats, beatsPerCut.clamp(1, 16));
      } else {
        final sparseBeats = <double>[
          for (var i = beatsPerCut - 1;
              i < beats.length;
              i += beatsPerCut.clamp(1, 16))
            beats[i]
        ];
        _autoCutV1OnBeats(sparseBeats);
      }
    }

    final msg =
        'Added background audio on A2${autoDuck ? ' (Auto-Ducking ON)' : ''}${beatSyncCuts ? ' + Beat-Synced V1 cuts' : ''}!';
    _setStatus(msg);
    return msg;
  }
}
