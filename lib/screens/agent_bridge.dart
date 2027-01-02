// ignore_for_file: invalid_use_of_protected_member
part of 'home_screen.dart';

extension AgentBridge on _HomeScreenState {
  /// Compact, rich snapshot of the entire editor state (including Media Pool assets)
  /// so Gemini plans edits fast and accurately.
  String _agentState() {
    final b = StringBuffer();
    b.writeln(
        'Sequence: $_activeSequenceName (${_activeSequenceIndex + 1}/${_sequences.length}) | Aspect: $_aspectRatioMode ($_aspectFitMode) | Playhead: ${_currentSec.toStringAsFixed(2)}s | End: ${_playableTimelineEndSec.toStringAsFixed(2)}s');
    if (_sequences.length > 1) {
      b.writeln(
          'All Sequences: ${[for (var i = 0; i < _sequences.length; i++) '$i:${_sequences[i].name}'].join(', ')}');
    }
    b.writeln('V1 Clips (${_clips.length}):');
    for (var i = 0; i < _clips.length; i++) {
      final c = _clips[i];
      final sel = c.id == _selectedClipId ? ' [SELECTED]' : '';
      final mute = c.isAudioMuted ? ' [MUTED]' : '';
      final img = _isImageClip(c) ? ' [IMAGE]' : '';
      final spd =
          (c.speed - 1.0).abs() > 0.01 ? ' [${c.speed.toStringAsFixed(2)}x]' : '';
      b.writeln(
          '  #$i ${c.name}: ${c.startSec.toStringAsFixed(2)}s..${c.endSec.toStringAsFixed(2)}s (len ${c.durationSec.toStringAsFixed(2)}s)$img$spd$mute$sel');
    }
    final realLayers = _layers
        .where((l) => l.type != 'empty_video' && l.type != 'empty_audio')
        .toList();
    if (realLayers.isNotEmpty) {
      b.writeln('V2+/A2+ Layers (${realLayers.length}):');
      for (var i = 0; i < realLayers.length && i < 30; i++) {
        final l = realLayers[i];
        final sel = l.id == _selectedLayerId ? ' [SELECTED]' : '';
        b.writeln(
            '  #$i [${l.type}] "${l.name}" (${l.position}, size=${l.size}): ${l.startSec.toStringAsFixed(1)}s..${l.endSec.toStringAsFixed(1)}s$sel');
      }
    }
    if (_mediaPool.isNotEmpty) {
      b.writeln(
          'Media Pool Assets (${_mediaPool.length}): ${_mediaPool.take(20).map((m) => '[${m.kind}] ${m.name} -> ${m.path}').join(' | ')}');
    }
    if (_markers.isNotEmpty) {
      b.writeln(
          'Markers: ${_markers.take(15).map((m) => '${m.timeSec.toStringAsFixed(1)}s:${m.label}').join(', ')}');
    }
    b.writeln(
        'Caption Track: $_activeCaptionTrackId | C1 count: ${_captions.length} | Extra tracks: ${_extraCaptionTracks.map((t) => '${t.id}(${t.languageCode},${t.captions.length})').join(', ')} | Font: ${_captionStyle.fontPresetName} (${_captionStyle.fontSize.round()}px, y=${_captionStyle.yPosition.toStringAsFixed(2)})');
    b.writeln(
        'Color: preset=$_selectedColorPreset b=${_brightness.toStringAsFixed(2)} c=${_contrast.toStringAsFixed(2)} s=${_saturation.toStringAsFixed(2)} w=${_colorWarmth.toStringAsFixed(2)} grain=${_filmGrain.toStringAsFixed(2)} vfx=$_activeVideoEffect(${(_videoEffectIntensity * 100).round()}%) lut=${_selectedBuiltInLutId ?? 'none'} | Fades: in=${_fadeInSec}s out=${_fadeOutSec}s | Bars=$_cinematicBarsEnabled | Vol=${_volume.round()}%');
    b.writeln(RuleBookService.getActiveRuleBook().toPromptBlock());
    final libSummary = AssetLibraryService.toAgentSummaryBlock();
    if (libSummary.isNotEmpty) {
      b.writeln(libSummary);
    }

    final enriched = AudioCueAnalyzerService.lastEnrichedTranscript;
    final activePath = _activePreviewClip?.path ?? '';
    final enrichedMatchesActive = enriched != null &&
        enriched.segments.isNotEmpty &&
        (activePath.isEmpty ||
            enriched.mediaPath.isEmpty ||
            enriched.mediaPath == activePath);
    if (_captions.isNotEmpty && enrichedMatchesActive) {
      b.writeln(enriched.toAgentPromptText());
    } else if (_captions.isNotEmpty) {
      b.writeln('C1 Captions:');
      if (_captions.length <= 120) {
        for (var i = 0; i < _captions.length; i++) {
          final c = _captions[i];
          b.writeln(
              '#$i [${c.startSec.toStringAsFixed(1)}-${c.endSec.toStringAsFixed(1)}] ${c.text.replaceAll('\n', ' / ')}');
        }
      } else {
        var blockStart = _captions.first.startSec;
        var blockEnd = _captions.first.endSec;
        final buf = StringBuffer();
        var count = 0;
        for (final c in _captions) {
          if (c.startSec - blockStart >= 10.0 && buf.isNotEmpty) {
            b.writeln(
                '[${blockStart.toStringAsFixed(1)}-${blockEnd.toStringAsFixed(1)}] ${buf.toString().trim()}');
            buf.clear();
            blockStart = c.startSec;
            count++;
            if (count >= 260) {
              b.writeln('... (${_captions.length} total captions)');
              break;
            }
          }
          blockEnd = c.endSec;
          buf.write('${c.text.replaceAll('\n', ' ')} ');
        }
        if (buf.isNotEmpty && count < 260) {
          b.writeln(
              '[${blockStart.toStringAsFixed(1)}-${blockEnd.toStringAsFixed(1)}] ${buf.toString().trim()}');
        }
      }
    }
    return b.toString();
  }

  String _secToTimestamp(double sec) {
    final s = sec.clamp(0.0, 359999.0).toDouble();
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final rem = s - h * 3600 - m * 60;
    String two(int v) => v.toString().padLeft(2, '0');
    final secWhole = rem.floor();
    final ms = ((rem - secWhole) * 100).round();
    return ms > 0
        ? '${two(h)}:${two(m)}:${two(secWhole)}.${two(ms)}'
        : '${two(h)}:${two(m)}:${two(secWhole)}';
  }

  List<AgentTool> _agentTools() {
    double n(dynamic v, [double fallback = 0.0]) {
      if (v == null) return fallback;
      if (v is num) return v.toDouble();
      final parsed = double.tryParse('$v'.trim());
      if (parsed != null) return parsed;
      return fallback;
    }

    int ni(dynamic v, [int fallback = 0]) => n(v, fallback.toDouble()).round();

    bool nb(dynamic v, [bool fallback = false]) {
      if (v == null) return fallback;
      if (v is bool) return v;
      final s = '$v'.trim().toLowerCase();
      if (s == 'true' || s == '1' || s == 'yes') return true;
      if (s == 'false' || s == '0' || s == 'no') return false;
      return fallback;
    }

    String ns(dynamic v, [String fallback = '']) =>
        v == null ? fallback : '$v'.trim();

    Future<String> done(Future<void> Function() job) async {
      if (_isAnyBusy) throw Exception('Editor is currently busy with another task.');
      await job();
      return _statusMessage;
    }

    VideoClipItem targetClip(Map<String, dynamic> a) {
      if (_clips.isEmpty) throw Exception('No video clip on V1 timeline.');
      if (a['clip_index'] != null) {
        final idx = ni(a['clip_index'], 0);
        if (idx >= 0 && idx < _clips.length) return _clips[idx];
      }
      return _selectedClip ?? _activePreviewClip ?? _clips.first;
    }

    TimelineLayer? targetImageLayer(Map<String, dynamic> a) {
      final imgLayers = _layers
          .where((l) => l.type == 'image' && File(l.content).existsSync())
          .toList();
      if (a['layer_index'] != null) {
        final real = _layers
            .where((l) => l.type != 'empty_video' && l.type != 'empty_audio')
            .toList();
        final idx = ni(a['layer_index'], -1);
        if (idx >= 0 && idx < real.length && real[idx].type == 'image') {
          return real[idx];
        }
      }
      final sel = _selectedLayer;
      if (sel != null && sel.type == 'image' && File(sel.content).existsSync()) {
        return sel;
      }
      return imgLayers.isNotEmpty ? imgLayers.last : null;
    }

    return [
      // ==================== TIMELINE & CUTS ====================
      AgentTool('seek', 'move playhead to time. args {sec}', (a) => done(() async {
            await _seekToSeconds(n(a['sec']).clamp(0.0, 99999.0).toDouble());
            _setStatus('Playhead moved to ${n(a['sec']).toStringAsFixed(2)}s');
          })),
      AgentTool('split', 'split/cut clip at time. args {sec}', (a) => done(() async {
            await _seekToSeconds(n(a['sec'], _currentSec));
            setState(() => _selectedLayerId = null);
            await _runBladeSplit();
          })),
      AgentTool('delete_ranges', 'ripple delete time ranges in one call. args {ranges:[[start,end]]}',
          (a) => done(() async {
                final list = (a['ranges'] as List?) ?? const [];
                final ranges = <({double start, double end})>[
                  for (final r in list)
                    if (r is List && r.length >= 2 && n(r[1]) > n(r[0]))
                      (start: n(r[0]), end: n(r[1]))
                ];
                if (ranges.isEmpty) throw Exception('No valid time ranges provided.');
                _applyTextBasedRippleCuts(ranges);
              })),
      AgentTool('remove_silence', 'auto jump-cut silent pauses. optional args {noise_db:-35, min_sec:0.6}',
          (a) => done(() async {
                if (a['noise_db'] != null) {
                  _silenceThresholdDb = n(a['noise_db'], -35.0).clamp(-60.0, -15.0).toDouble();
                }
                if (a['min_sec'] != null) {
                  _silenceMinDurSec = n(a['min_sec'], 0.6).clamp(0.2, 5.0).toDouble();
                }
                await _handleAutoRemoveSilence();
              })),
      AgentTool('set_clip_speed', 'change clip playback speed (0.25..4.0). args {speed, clip_index?}',
          (a) => done(() async {
                final clip = targetClip(a);
                final sp = n(a['speed'], 1.0).clamp(0.25, 4.0).toDouble();
                _changeClipSpeed(clip, sp);
              })),
      AgentTool('toggle_clip_mute', 'mute or unmute clip audio. args {clip_index?, mute?:bool}',
          (a) => done(() async {
                final clip = targetClip(a);
                if (a['mute'] != null) {
                  final wantMute = nb(a['mute']);
                  if (clip.isAudioMuted != wantMute) _toggleClipMute(clip);
                } else {
                  _toggleClipMute(clip);
                }
              })),
      AgentTool('duplicate_clip', 'duplicate a video clip. args {clip_index?}',
          (a) => done(() async => _duplicateClip(targetClip(a)))),
      AgentTool('delete_selected', 'delete currently selected clip/layer/caption. no args',
          (a) => done(() async => _deleteSelected())),
      AgentTool('freeze_frame', 'insert freeze frame at playhead. args {sec?, duration?:2.0}',
          (a) => done(() async {
                if (a['sec'] != null) await _seekToSeconds(n(a['sec']));
                if (a['duration'] != null) {
                  _freezeHoldSec = n(a['duration'], 2.0).clamp(0.5, 15.0).toDouble();
                }
                await _handleInsertFreezeFrame();
              })),
      AgentTool('add_marker', 'add timeline marker. args {sec?, label, note?, color?}',
          (a) => done(() async {
                final t = n(a['sec'], _currentSec).clamp(0.0, 99999.0).toDouble();
                final label = ns(a['label'], 'Marker');
                _pushHistory();
                setState(() {
                  _markers.add(TimelineMarker(
                    id: 'mk_${DateTime.now().microsecondsSinceEpoch}',
                    timeSec: t,
                    label: label,
                    note: ns(a['note']),
                    colorHex: ns(a['color'], '#06B6D4'),
                  ));
                  _markers.sort((x, y) => x.timeSec.compareTo(y.timeSec));
                  _statusMessage = 'Marker "$label" added at ${t.toStringAsFixed(1)}s';
                });
              })),
      AgentTool('undo', 'undo last edit. no args', (a) => done(() async => _undo())),
      AgentTool('redo', 'redo undone edit. no args', (a) => done(() async => _redo())),

      // ==================== FORMAT, AUTO-REFRAME, ZOOM & TRANSITIONS ====================
      AgentTool('set_aspect_ratio', 'change aspect ratio & fit. args {ratio: 16:9|9:16|1:1|auto, fit?: fit|crop|blur}',
          (a) => done(() async {
                final ratio = ns(a['ratio'], '16:9');
                final fit = ns(a['fit'], ratio == '9:16' ? 'crop' : 'fit');
                _pushHistory();
                setState(() {
                  _aspectRatioMode = ratio;
                  _aspectFitMode = fit;
                  if (ratio == '9:16') {
                    _videoAspectRatio = 9.0 / 16.0;
                    _videoResolutionBadge = '1080x1920';
                  } else if (ratio == '1:1') {
                    _videoAspectRatio = 1.0;
                    _videoResolutionBadge = '1080x1080';
                  } else if (ratio == '16:9') {
                    _videoAspectRatio = 16.0 / 9.0;
                    _videoResolutionBadge = '1920x1080';
                  }
                  _statusMessage = 'Aspect ratio set to $ratio ($fit)';
                  _showStatusCard = true;
                });
              })),
      AgentTool('reels_format', '9:16 vertical crop for reels/shorts. no args',
          (a) => done(() async => _applyReelsShortsTemplate())),
      AgentTool('auto_reframe', 'AI subject-tracking auto-reframe on active clip. args {ratio?: 9:16|1:1|16:9, height?: 1080}',
          (a) => done(() async {
                final clip = targetClip(a);
                final ratio = ns(a['ratio'], '9:16');
                final height = ni(a['height'], 1080);
                _setStatus('AI Auto-Reframing to $ratio...');
                final res = await FFmpegService.autoReframeVideo(
                  ProjectRecoveryService.resolveOriginalForExport(clip.path),
                  targetRatio: ratio,
                  targetHeight: height,
                  onProgress: (v) =>
                      _setStatus('Auto-Reframing $ratio (${(v * 100).round()}%)...'),
                );
                _addFileToMediaPool(res.outputPath);
                await _replaceClipInTimeline(clip, res.outputPath, autoPlay: false);
                setState(() {
                  _aspectRatioMode = ratio;
                  if (ratio == '9:16') _safeZoneMode = 'reels';
                  _statusMessage = 'Auto-Reframed to $ratio: ${p.basename(res.outputPath)}';
                });
              })),
      AgentTool('punch_zoom', 'apply retention punch-in zoom on active clip. args {interval_sec?:8, percent?:12, smooth?:false}',
          (a) => done(() async {
                if (a['interval_sec'] != null) {
                  _punchZoomIntervalSec = n(a['interval_sec'], 8.0).clamp(2.0, 30.0).toDouble();
                }
                if (a['percent'] != null) {
                  _punchZoomPercent = n(a['percent'], 12.0).clamp(4.0, 40.0).toDouble();
                }
                if (a['smooth'] != null) _punchZoomSmooth = nb(a['smooth']);
                await _handleApplyRetentionPunchZoom();
              })),
      AgentTool('ken_burns', 'apply Ken Burns zoom/pan animation to active image or clip. args {mode?: zoom_in|zoom_out|pan_left|pan_right, amount?:15}',
          (a) => done(() async {
                if (a['mode'] != null) _kenBurnsMode = ns(a['mode'], 'zoom_in');
                if (a['amount'] != null) {
                  _kenBurnsAmount = n(a['amount'], 15.0).clamp(5.0, 40.0).toDouble();
                }
                await _handleApplyKenBurnsZoom();
              })),
      AgentTool('add_transition', 'apply transition between clips. args {type?: dissolve|fade|fadeblack|fadewhite|wipeleft|wiperight|slideleft|slideright|circleopen|pixelize, duration?:1.0, all_cuts?:true}',
          (a) => done(() async {
                if (_clips.length < 2) {
                  throw Exception('Add at least 2 clips on V1 timeline to apply transitions.');
                }
                final trType = ns(
                    a['type'], _defaultTransitionId.isEmpty ? 'dissolve' : _defaultTransitionId);
                final dur = n(a['duration'], 1.0).clamp(0.3, 3.0).toDouble();
                final allCuts = nb(a['all_cuts'], true);
                if (!allCuts) {
                  _defaultTransitionId = trType;
                  _defaultTransitionDuration = dur;
                  _applyDefaultTransitionShortcut();
                  return;
                }
                final sorted = List<VideoClipItem>.from(_clips)
                  ..sort((x, y) => x.startSec.compareTo(y.startSec));
                _pushHistory();
                setState(() {
                  for (var i = 0; i < sorted.length - 1; i++) {
                    _cutTransitionsByClipId[sorted[i].id] = trType;
                    _cutDurationsByClipId[sorted[i].id] = dur;
                  }
                  _statusMessage =
                      'Applied "$trType" (${dur.toStringAsFixed(1)}s) to ${sorted.length - 1} cut(s)';
                  _showStatusCard = true;
                });
              })),

      // ==================== SMART AUTO B-ROLL + IMAGE ADD & IMAGE EDIT ====================
      AgentTool(
          'auto_broll',
          'Smart AI Auto B-Roll Director! Transcribes video onto C1 (if needed), reads what is being talked about, downloads matching Stock photos (applies Ken Burns zoom/pan!), downloads/cuts out Transparent PNG illustrations, OR renders HyperFrames animated motion templates, and places all B-Rolls onto V2 at exact timestamps! args {mode?: mix|stock|png|hyperframes, count?: 5, ken_burns?: true, topic_hint?: ""}',
          (a) => done(() async {
                if (_clips.isEmpty) {
                  throw Exception('Add a video on V1 timeline first.');
                }
                final mode = ns(a['mode'], 'mix').toLowerCase();
                final count = ni(a['count'], 5).clamp(1, 12);
                final applyKb = nb(a['ken_burns'], true);
                final hint = ns(a['topic_hint']);
                final isPortrait = _aspectRatioMode == '9:16' ||
                    (_aspectRatioMode == 'auto' && _videoAspectRatio < 0.8);

                _setStatus('Auto B-Roll: preparing transcript on C1...');
                final caps = await _ensureTranscriptForAutoBRoll();
                if (caps.isEmpty) {
                  throw Exception('Could not generate transcript for Auto B-Roll.');
                }

                final enrichedForBroll =
                    AudioCueAnalyzerService.lastEnrichedTranscript;
                final transcriptLines = (enrichedForBroll != null &&
                        enrichedForBroll.segments.isNotEmpty)
                    ? enrichedForBroll.toAgentPromptText(maxSegments: 220)
                    : caps
                        .take(240)
                        .map((c) =>
                            '[${c.startSec.toStringAsFixed(1)}-${c.endSec.toStringAsFixed(1)}] ${c.text.replaceAll('\n', ' ')}')
                        .join('\n');

                final allowedKinds = switch (mode) {
                  'stock' => 'ONLY "stock"',
                  'png' => 'ONLY "png"',
                  'hyperframes' => 'ONLY "hyperframes"',
                  _ => 'a smart mix of "stock", "png", and "hyperframes"',
                };

                _setStatus('Auto B-Roll: AI selecting $count visual moments...');
                final planJson = await AiToolsService.agentGemini({
                  'contents': [
                    {
                      'parts': [
                        {
                          'text': '''
You are a professional B-Roll Director. Pick up to $count well-spaced, high-impact visual B-roll moments (each 3.0 to 5.5 seconds long, non-overlapping) from this video transcript.
${hint.isNotEmpty ? 'User hint: $hint' : ''}
Allowed B-roll kinds: $allowedKinds.
- "stock": full-frame photographic B-roll cutaway (provide clear 2-4 word English visual photo `query`, e.g. "mountain sunrise landscape", "person typing laptop", "stock market screen", and `kb_mode` from zoom_in|zoom_out|pan_left|pan_right).
- "png": floating transparent cutout/sticker/object overlay while speaker stays visible (provide simple 1-3 word English object `query`, e.g. "golden trophy", "microphone", "rocket icon", and `position` from top_right|top_left|bottom_right|center).
- "hyperframes": animated motion graphic card using `template` from stat_counter|callout_card|bullet_list|quote_box|comparison|step_badge|growth_chart|lower_third, with crisp English `title`, `subtitle`, optional `stat` (like "95%" or "STEP 1"), and optional `bullets` (2-3 short strings).

Return ONLY JSON:
{"items":[{"start":4.0,"end":8.0,"kind":"stock","query":"coffee morning desk","kb_mode":"zoom_in","position":"top_right","template":"callout_card","title":"Key Point","subtitle":"","stat":"95%","bullets":[]}]}

TRANSCRIPT:
$transcriptLines'''
                        }
                      ]
                    }
                  ],
                  'generationConfig': {
                    'responseMimeType': 'application/json',
                    'temperature': 0.3,
                  },
                });

                final items = AgentJson.decodeList(
                  planJson,
                  const ['items', 'brolls', 'scenes'],
                ).take(count).toList();
                if (items.isEmpty) {
                  throw Exception('No B-roll moments could be planned from transcript.');
                }

                final canvas = FFmpegService.resolveTargetCanvas(
                  1080,
                  isPortrait ? '9:16' : '16:9',
                );
                final outW = canvas?.width ?? (isPortrait ? 1080 : 1920);
                final outH = canvas?.height ?? (isPortrait ? 1920 : 1080);

                final createdVideoOverlays =
                    <({TimelineLayer layer, AdvancedEffectsData fx})>[];
                final stamp = DateTime.now().microsecondsSinceEpoch;
                var addedCount = 0;
                const kbModes = ['zoom_in', 'zoom_out', 'pan_left', 'pan_right'];

                _pushHistory();
                for (var i = 0; i < items.length; i++) {
                  if (!mounted || FFmpegService.isCancelRequested) break;
                  final it = items[i];
                  if (it is! Map) continue;
                  final start = n(it['start']).clamp(0.0, _playableTimelineEndSec).toDouble();
                  final dur = (n(it['end'], start + 4.0) - start).clamp(2.2, 8.0).toDouble();
                  var kind = ns(it['kind'], mode == 'mix' ? 'stock' : mode).toLowerCase();
                  if (mode != 'mix') kind = mode;
                  final query = ns(it['query'], ns(it['title'], 'cinematic visual'));
                  final title = ns(it['title'], query);

                  _setStatus(
                      'Auto B-Roll (${i + 1}/${items.length}): building [$kind] "$title"...');

                  try {
                    if (kind == 'hyperframes') {
                      final tpl = ns(it['template'], 'callout_card');
                      final bullets = [
                        for (final b in ((it['bullets'] as List?) ?? const [])) '$b'
                      ];
                      final html = BrollStockService.buildHyperFramesBrollHtml(
                        template: tpl,
                        title: title,
                        subtitle: ns(it['subtitle']),
                        stat: ns(it['stat'], '100%'),
                        bullets: bullets,
                        durationSec: dur,
                        greenScreen: true,
                        portrait: isPortrait,
                        colorIndex: i,
                      );
                      final vidPath = await HyperFramesService.renderHtmlToVideo(
                        htmlContent: html,
                        durationSec: dur,
                        width: outW,
                        height: outH,
                        fps: 30,
                        namePrefix: 'broll_${i + 1}_$tpl',
                        onProgress: (msg, _) => _setStatus(msg),
                      );
                      _addFileToMediaPool(vidPath);
                      final lowerP = vidPath.toLowerCase();
                      final isAlpha = lowerP.endsWith('.webm') || lowerP.endsWith('.mov');
                      final lid = 'broll_hf_${stamp}_$i';
                      final layer = TimelineLayer(
                        id: lid,
                        type: 'video',
                        name: 'B-Roll: $title',
                        content: vidPath,
                        startSec: start,
                        endSec: start + dur,
                        position: 'center',
                        size: 500,
                        trackLane: 0,
                      )..sourceDurationSec = dur;
                      final fx = EffectsStore.of(lid)
                        ..chromaKeyEnabled = !isAlpha
                        ..chromaKeyColor = 'green'
                        ..chromaSimilarity = 0.30
                        ..chromaBlend = 0.08
                        ..chromaDespill = true;
                      setState(() {
                        _layers.add(layer);
                        _layerStyles[lid] = LayerStyle();
                      });
                      createdVideoOverlays.add((layer: layer, fx: fx));
                      addedCount++;
                    } else if (kind == 'png') {
                      final pngPath = await BrollStockService.fetchTransparentPng(
                        query,
                        autoCutoutFallback: true,
                        onStatus: _setStatus,
                      );
                      _addFileToMediaPool(pngPath);
                      final pos = ns(it['position'], isPortrait ? 'top' : 'top_right');
                      final lid = 'broll_png_${stamp}_$i';
                      final layer = TimelineLayer(
                        id: lid,
                        type: 'image',
                        name: 'PNG B-Roll: $query',
                        content: pngPath,
                        startSec: start,
                        endSec: start + dur,
                        position: pos,
                        size: isPortrait ? 440 : 420,
                        trackLane: 0,
                      );
                      setState(() {
                        _layers.add(layer);
                        _layerStyles[lid] = LayerStyle();
                      });
                      addedCount++;
                    } else {
                      // Stock image + Ken Burns animated B-Roll cutaway on V2!
                      final imgPath = await BrollStockService.fetchStockImage(
                        query,
                        portrait: isPortrait,
                      );
                      _addFileToMediaPool(imgPath);
                      if (applyKb) {
                        final kbMode = ns(it['kb_mode'], kbModes[i % kbModes.length]);
                        _setStatus(
                            'Auto B-Roll (${i + 1}/${items.length}): applying Ken Burns ($kbMode) to "$query"...');
                        final kbMp4 = await FFmpegService.applyKenBurnsToImage(
                          imgPath,
                          durationSec: dur.toDouble(),
                          mode: kbMode,
                          zoomPercent: 15.0,
                          width: outW,
                          height: outH,
                          fps: 30,
                          onProgress: (_) {},
                        );
                        _addFileToMediaPool(kbMp4);
                        final lid = 'broll_stock_${stamp}_$i';
                        final layer = TimelineLayer(
                          id: lid,
                          type: 'video',
                          name: 'B-Roll: $query',
                          content: kbMp4,
                          startSec: start,
                          endSec: start + dur,
                          position: 'center',
                          size: 500,
                          trackLane: 0,
                        )..sourceDurationSec = dur;
                        final fx = EffectsStore.of(lid)..chromaKeyEnabled = false;
                        setState(() {
                          _layers.add(layer);
                          _layerStyles[lid] = LayerStyle();
                        });
                        createdVideoOverlays.add((layer: layer, fx: fx));
                      } else {
                        final lid = 'broll_img_${stamp}_$i';
                        final layer = TimelineLayer(
                          id: lid,
                          type: 'image',
                          name: 'B-Roll: $query',
                          content: imgPath,
                          startSec: start,
                          endSec: start + dur,
                          position: 'center',
                          size: 1080,
                          trackLane: 0,
                        );
                        setState(() {
                          _layers.add(layer);
                          _layerStyles[lid] = LayerStyle();
                        });
                      }
                      addedCount++;
                    }
                  } catch (e) {
                    _setStatus('Skipped B-Roll ${i + 1}: $e');
                  }
                }

                for (final ov in createdVideoOverlays) {
                  _ensureV2OverlayPreviewFrames(ov.layer, ov.fx);
                }
                _setStatus(
                    'Auto B-Roll complete! Added $addedCount/${items.length} B-Roll(s) onto V2 timeline (Ctrl+Z Undo).');
              })),

      AgentTool(
          'add_image',
          'Add an image (Stock photo, Transparent PNG cutout, URL, local path, or file picker) onto V2 overlay or V1 main track, with optional AI background removal & Ken Burns animation! args {source?: stock|png|url|file|picker, query?, url?, path?, track?: v2|v1, start?, duration?: 5, position?: center|top|bottom|top_left|top_right|bottom_left|bottom_right, size?: 540, remove_bg?: false, ken_burns?: false, ken_burns_mode?: zoom_in|zoom_out|pan_left|pan_right}',
          (a) => done(() async {
                final src = ns(a['source'],
                        a['query'] != null ? 'stock' : (a['url'] != null ? 'url' : (a['path'] != null ? 'file' : 'picker')))
                    .toLowerCase();
                final isPortrait = _aspectRatioMode == '9:16' ||
                    (_aspectRatioMode == 'auto' && _videoAspectRatio < 0.8);
                String imgPath;
                if (src == 'png') {
                  final q = ns(a['query'], 'icon illustration');
                  _setStatus('Searching & downloading transparent PNG "$q"...');
                  imgPath = await BrollStockService.fetchTransparentPng(
                    q,
                    autoCutoutFallback: true,
                    onStatus: _setStatus,
                  );
                } else if (src == 'stock') {
                  final q = ns(a['query'], 'cinematic landscape');
                  _setStatus('Searching & downloading stock photo "$q"...');
                  imgPath = await BrollStockService.fetchStockImage(
                    q,
                    portrait: isPortrait,
                  );
                } else if (src == 'url') {
                  final u = ns(a['url']);
                  if (u.isEmpty) throw Exception('Image URL is empty.');
                  _setStatus('Downloading image from URL...');
                  imgPath = await BrollStockService.downloadImageUrl(u);
                } else if (src == 'file' && ns(a['path']).isNotEmpty) {
                  imgPath = ns(a['path']);
                  if (!File(imgPath).existsSync()) {
                    throw Exception('Image file not found: $imgPath');
                  }
                } else {
                  final picked = await FilePicker.platform.pickFiles(
                    dialogTitle: 'Select Image to Add',
                    type: FileType.image,
                  );
                  if (picked == null || picked.files.single.path == null) {
                    throw Exception('No image selected.');
                  }
                  imgPath = picked.files.single.path!;
                }

                if (nb(a['remove_bg']) && src != 'png') {
                  _setStatus('Removing image background (AI HD cutout)...');
                  imgPath = await AiToolsService.removeImageBackground(imgPath);
                }
                _addFileToMediaPool(imgPath);

                final start = n(a['start'], _currentSec).clamp(0.0, 99999.0).toDouble();
                final dur = n(a['duration'], 5.0).clamp(1.0, 120.0).toDouble();
                final wantV1 = ns(a['track'], _clips.isEmpty ? 'v1' : 'v2').toLowerCase() == 'v1';
                final wantKb = nb(a['ken_burns']);

                if (wantKb) {
                  final kbMode = ns(a['ken_burns_mode'], 'zoom_in');
                  final canvas = FFmpegService.resolveTargetCanvas(
                    1080,
                    isPortrait ? '9:16' : '16:9',
                  );
                  _setStatus('Applying Ken Burns ($kbMode) to image...');
                  final kbMp4 = await FFmpegService.applyKenBurnsToImage(
                    imgPath,
                    durationSec: dur.toDouble(),
                    mode: kbMode,
                    zoomPercent: 15.0,
                    width: canvas?.width ?? (isPortrait ? 1080 : 1920),
                    height: canvas?.height ?? (isPortrait ? 1920 : 1080),
                    fps: 30,
                    onProgress: (_) {},
                  );
                  _addFileToMediaPool(kbMp4);
                  if (wantV1 || _clips.isEmpty) {
                    await _addMediaToTimeline(kbMp4, autoPlay: true);
                    _setStatus('Added Ken Burns animated image onto V1: ${p.basename(kbMp4)}');
                  } else {
                    _pushHistory();
                    final lid = 'img_kb_${DateTime.now().microsecondsSinceEpoch}';
                    final layer = TimelineLayer(
                      id: lid,
                      type: 'video',
                      name: 'Image B-Roll: ${p.basename(imgPath)}',
                      content: kbMp4,
                      startSec: start,
                      endSec: start + dur,
                      position: 'center',
                      size: 500,
                      trackLane: 0,
                    )..sourceDurationSec = dur;
                    final fx = EffectsStore.of(lid)..chromaKeyEnabled = false;
                    setState(() {
                      _layers.add(layer);
                      _layerStyles[lid] = LayerStyle();
                      _selectedLayerId = lid;
                    });
                    _ensureV2OverlayPreviewFrames(layer, fx);
                    _setStatus('Added Ken Burns image B-Roll onto V2 at ${start.toStringAsFixed(1)}s');
                  }
                  return;
                }

                if (wantV1 || _clips.isEmpty) {
                  await _addMediaToTimeline(imgPath, autoPlay: false);
                  _setStatus('Added image onto V1: ${p.basename(imgPath)}');
                } else {
                  _pushHistory();
                  final lid = 'img_v2_${DateTime.now().microsecondsSinceEpoch}';
                  final pos = ns(a['position'], 'center');
                  final sz = ni(a['size'], src == 'png' ? 460 : 620).clamp(60, 2200).toInt();
                  final layer = TimelineLayer(
                    id: lid,
                    type: 'image',
                    name: p.basename(imgPath),
                    content: imgPath,
                    startSec: start,
                    endSec: start + dur,
                    position: pos,
                    size: sz,
                    trackLane: 0,
                  );
                  setState(() {
                    _layers.add(layer);
                    _layerStyles[lid] = LayerStyle();
                    _selectedLayerId = lid;
                    _selectedClipId = null;
                    _selectedCaptionId = null;
                  });
                  _setStatus(
                      'Added image overlay "${p.basename(imgPath)}" on V2 (${start.toStringAsFixed(1)}s..${(start + dur).toStringAsFixed(1)}s)');
                }
              })),

      AgentTool(
          'edit_image',
          'Edit an image layer on V2 (or image clip on V1): AI remove background, Ken Burns animation, resize/scale, position, timing, crop, color filter (grayscale|sepia|vintage|warm|cool|vibrant|sharpen), brightness/contrast/saturation, blur, rotate (90|-90|180), flip (hflip|vflip), colored border, or mask! args {layer_index?, position?, size?, start?, duration?, remove_bg?:bool, ken_burns?:bool, ken_burns_mode?, filter?, brightness?, contrast?, saturation?, blur?, rotate?, hflip?:bool, vflip?:bool, crop_aspect?, resize_width?, resize_height?, border_width?, border_color?, crop_left?, crop_right?, crop_top?, crop_bottom?, mask_type?: none|circle|rounded}',
          (a) => done(() async {
                final layer = targetImageLayer(a);
                final v1ImgClip = (layer == null && _clips.isNotEmpty)
                    ? _clips.where(_isImageClip).lastOrNull
                    : null;
                if (layer == null && v1ImgClip == null) {
                  throw Exception('No image layer or V1 image clip found to edit.');
                }

                final needPixelEdit = nb(a['remove_bg']) ||
                    a['filter'] != null ||
                    a['brightness'] != null ||
                    a['contrast'] != null ||
                    a['saturation'] != null ||
                    a['blur'] != null ||
                    a['rotate'] != null ||
                    nb(a['hflip']) ||
                    nb(a['vflip']) ||
                    a['crop_aspect'] != null ||
                    a['resize_width'] != null ||
                    a['resize_height'] != null ||
                    a['border_width'] != null;

                var currentPath = layer != null ? layer.content : v1ImgClip!.path;
                if (needPixelEdit) {
                  _setStatus('Editing image "${p.basename(currentPath)}"...');
                  currentPath = await BrollStockService.editImageFile(
                    currentPath,
                    removeBg: nb(a['remove_bg']),
                    filter: a['filter'] != null ? ns(a['filter']) : null,
                    brightness: a['brightness'] != null ? n(a['brightness']) : null,
                    contrast: a['contrast'] != null ? n(a['contrast'], 1.0) : null,
                    saturation: a['saturation'] != null ? n(a['saturation'], 1.0) : null,
                    blurSigma: a['blur'] != null ? n(a['blur']) : null,
                    rotateDeg: a['rotate'] != null ? ni(a['rotate']) : null,
                    hflip: nb(a['hflip']),
                    vflip: nb(a['vflip']),
                    cropAspect: a['crop_aspect'] != null ? ns(a['crop_aspect']) : null,
                    resizeWidth: a['resize_width'] != null ? ni(a['resize_width']) : null,
                    resizeHeight: a['resize_height'] != null ? ni(a['resize_height']) : null,
                    borderWidth: a['border_width'] != null ? ni(a['border_width']) : null,
                    borderColorHex:
                        a['border_color'] != null ? ns(a['border_color']) : null,
                  );
                  _addFileToMediaPool(currentPath);
                }

                if (layer != null) {
                  _pushHistory();
                  final fx = EffectsStore.of(layer.id);
                  setState(() {
                    layer.content = currentPath;
                    layer.name = p.basename(currentPath);
                    if (a['position'] != null) layer.position = ns(a['position'], layer.position);
                    if (a['size'] != null) {
                      layer.size = ni(a['size'], layer.size).clamp(40, 2400).toInt();
                    }
                    if (a['start'] != null) {
                      final dur = layer.endSec - layer.startSec;
                      layer.startSec = n(a['start']).clamp(0.0, 99999.0).toDouble();
                      layer.endSec = layer.startSec + dur;
                    }
                    if (a['duration'] != null) {
                      layer.endSec =
                          layer.startSec + n(a['duration'], 5.0).clamp(0.5, 600.0).toDouble();
                    }
                    if (a['crop_left'] != null) fx.cropLeft = n(a['crop_left']).clamp(0.0, 0.8).toDouble();
                    if (a['crop_right'] != null) fx.cropRight = n(a['crop_right']).clamp(0.0, 0.8).toDouble();
                    if (a['crop_top'] != null) fx.cropTop = n(a['crop_top']).clamp(0.0, 0.8).toDouble();
                    if (a['crop_bottom'] != null) {
                      fx.cropBottom = n(a['crop_bottom']).clamp(0.0, 0.8).toDouble();
                    }
                    if (a['mask_type'] != null) fx.maskType = ns(a['mask_type'], 'none');
                    _selectedLayerId = layer.id;
                    _statusMessage = 'Edited image layer "${layer.name}"';
                    _showStatusCard = true;
                  });
                  if (nb(a['ken_burns'])) {
                    _kenBurnsMode = ns(a['ken_burns_mode'], 'zoom_in');
                    await _handleApplyKenBurnsZoom();
                  }
                } else if (v1ImgClip != null) {
                  await _replaceClipInTimeline(v1ImgClip, currentPath, autoPlay: false);
                  if (nb(a['ken_burns'])) {
                    _kenBurnsMode = ns(a['ken_burns_mode'], 'zoom_in');
                    await _handleApplyKenBurnsZoom();
                  }
                  _setStatus('Edited V1 image "${p.basename(currentPath)}"');
                }
              })),

      // ==================== COLOR, LUTS, FADES & FILM FX ====================
      AgentTool('enhance_color', 'auto-analyze and enhance video color & exposure. no args',
          (a) => done(_handleAutoColorEnhance)),
      AgentTool('set_color_grade', 'adjust color grading or apply preset/reset. args {preset?: Default (Reset)|Cinematic Warm|Dark Moody|Vibrant Pop|Vintage Film|Black & White, brightness?, contrast?, saturation?, warmth?, vignette?, sharpen?, film_grain?, soft_glow?, reset?:bool}',
          (a) => done(() async {
                _pushHistory();
                setState(() {
                  if (nb(a['reset'])) {
                    _selectedColorPreset = 'Default (Reset)';
                    _brightness = 0.0;
                    _contrast = 1.0;
                    _saturation = 1.0;
                    _colorWarmth = 0.0;
                    _colorVignette = 0.0;
                    _colorSharpen = 0.0;
                    _filmGrain = 0.0;
                    _softGlow = 0.0;
                    _selectedBuiltInLutId = null;
                    _customLutPath = null;
                    _activeLutPreviewMatrix = null;
                    _statusMessage = 'Color grading reset to default';
                    return;
                  }
                  final preset = ns(a['preset']).toLowerCase();
                  if (preset.contains('warm') || preset.contains('cinematic')) {
                    _selectedColorPreset = 'Cinematic Warm';
                    _brightness = 0.02;
                    _contrast = 1.15;
                    _saturation = 1.22;
                    _colorWarmth = 0.35;
                    _colorVignette = 0.25;
                    _colorSharpen = 0.40;
                  } else if (preset.contains('dark') || preset.contains('moody')) {
                    _selectedColorPreset = 'Dark Moody';
                    _brightness = -0.06;
                    _contrast = 1.28;
                    _saturation = 0.82;
                    _colorWarmth = -0.22;
                    _colorVignette = 0.45;
                    _colorSharpen = 0.35;
                  } else if (preset.contains('vibrant') || preset.contains('pop')) {
                    _selectedColorPreset = 'Vibrant Pop';
                    _brightness = 0.04;
                    _contrast = 1.18;
                    _saturation = 1.42;
                    _colorWarmth = 0.12;
                    _colorVignette = 0.10;
                    _colorSharpen = 0.55;
                  } else if (preset.contains('vintage') || preset.contains('film')) {
                    _selectedColorPreset = 'Vintage Film';
                    _brightness = 0.02;
                    _contrast = 0.94;
                    _saturation = 0.78;
                    _colorWarmth = 0.45;
                    _colorVignette = 0.35;
                  } else if (preset.contains('black') || preset.contains('noir') || preset.contains('bw')) {
                    _selectedColorPreset = 'Black & White';
                    _saturation = 0.0;
                    _contrast = 1.22;
                  }
                  if (a['brightness'] != null) _brightness = n(a['brightness']).clamp(-0.5, 0.5).toDouble();
                  if (a['contrast'] != null) _contrast = n(a['contrast'], 1.0).clamp(0.5, 2.0).toDouble();
                  if (a['saturation'] != null) _saturation = n(a['saturation'], 1.0).clamp(0.0, 2.5).toDouble();
                  if (a['warmth'] != null) _colorWarmth = n(a['warmth']).clamp(-1.0, 1.0).toDouble();
                  if (a['vignette'] != null) _colorVignette = n(a['vignette']).clamp(0.0, 1.0).toDouble();
                  if (a['sharpen'] != null) _colorSharpen = n(a['sharpen']).clamp(0.0, 1.5).toDouble();
                  if (a['film_grain'] != null) _filmGrain = n(a['film_grain']).clamp(0.0, 1.0).toDouble();
                  if (a['soft_glow'] != null) _softGlow = n(a['soft_glow']).clamp(0.0, 1.0).toDouble();
                  _statusMessage = 'Color grading updated live';
                  _showStatusCard = true;
                });
              })),
      AgentTool('apply_lut', 'apply a built-in cinematic LUT or list/clear LUTs. args {lut: name_or_id|clear|list, intensity?:1.0}',
          (a) => done(() async {
                final q = ns(a['lut'], 'list').toLowerCase();
                if (q == 'list') {
                  final names = FFmpegService.builtInLutPack
                      .map((l) => '${l.id} (${l.name})')
                      .join(', ');
                  _setStatus('Built-in LUTs: $names');
                  return;
                }
                if (q == 'clear' || q == 'none') {
                  setState(() {
                    _selectedBuiltInLutId = null;
                    _customLutPath = null;
                    _activeLutPreviewMatrix = null;
                    _statusMessage = 'LUT cleared';
                  });
                  return;
                }
                final match = FFmpegService.builtInLutPack.firstWhere(
                  (l) => l.id.toLowerCase().contains(q) || l.name.toLowerCase().contains(q),
                  orElse: () => FFmpegService.builtInLutPack.first,
                );
                if (a['intensity'] != null) {
                  _lutIntensity = n(a['intensity'], 1.0).clamp(0.1, 1.0).toDouble();
                }
                await _handleSelectBuiltInLut(match.id, match.name);
              })),
      AgentTool('set_fades', 'set fade-in and fade-out seconds. args {fade_in?:0, fade_out?:0, color?: black|white}',
          (a) => done(() async {
                _pushHistory();
                setState(() {
                  if (a['fade_in'] != null) _fadeInSec = n(a['fade_in']).clamp(0.0, 10.0).toDouble();
                  if (a['fade_out'] != null) _fadeOutSec = n(a['fade_out']).clamp(0.0, 10.0).toDouble();
                  if (a['color'] != null) {
                    _fadeColor = ns(a['color'], 'black') == 'white' ? 'white' : 'black';
                  }
                  _statusMessage =
                      'Fades set: in=${_fadeInSec}s, out=${_fadeOutSec}s ($_fadeColor)';
                });
              })),
      AgentTool('set_cinematic_bars', 'toggle cinematic black bars (letterbox). args {enabled:bool, ratio?:0.10}',
          (a) => done(() async {
                _pushHistory();
                setState(() {
                  _cinematicBarsEnabled = nb(a['enabled'], true);
                  if (a['ratio'] != null) {
                    _cinematicBarsRatio = n(a['ratio'], 0.10).clamp(0.04, 0.25).toDouble();
                  }
                  _statusMessage = _cinematicBarsEnabled
                      ? 'Cinematic bars enabled (${(_cinematicBarsRatio * 100).round()}%)'
                      : 'Cinematic bars disabled';
                });
              })),

      // ==================== CAPTIONS (C1 / C2 / C3 FULL CONTROL) ====================
      AgentTool('add_captions', 'auto-generate editable C1 captions + EnrichedTranscript with FFmpeg audio cues ([PAUSE], [SILENCE], [BREATH]) or ElevenLabs audio events. optional args {lang?: auto|ur|en|ar}',
          (a) => done(() async {
                if (a['lang'] != null && ns(a['lang']).isNotEmpty) {
                  _whisperLang = ns(a['lang']);
                }
                await _handleGenerateCaptionsToTrack();
              })),
      AgentTool('analyze_audio_cues', 'run FFmpeg silencedetect + RMS breath/pause analyzer on active clip and update EnrichedTranscript with inline [PAUSE], [SILENCE], [BREATH] cues. no args',
          (a) => done(() async {
                final clip = targetClip(a);
                final enriched = await AudioCueAnalyzerService.enrichExistingCaptions(
                  captions: _captions,
                  mediaPath: clip.path,
                  language: _whisperLang,
                  clipOffsetSec: clip.startSec,
                );
                if (enriched == null) {
                  final raw = await AudioCueAnalyzerService.analyzeAudioCues(
                    clip.path,
                    onProgress: (m, _) => _setStatus(m),
                  );
                  _setStatus(
                    'Analyzed ${raw.cues.length} audio cues (pauses, silences, breaths) on ${clip.name}',
                  );
                } else {
                  _setStatus(
                    'EnrichedTranscript updated: ${enriched.pauseCount} pauses, ${enriched.silenceCount} silences, ${enriched.breathCount} breaths',
                  );
                }
              })),
      AgentTool('switch_rule_book', 'switch active per-channel Editing Rule Book profile by name or id. args {profile}',
          (a) => done(() async {
                final query = ns(a['profile']).toLowerCase();
                final all = RuleBookService.listRuleBooks();
                if (query.isEmpty) {
                  final active = RuleBookService.getActiveRuleBook();
                  _setStatus(
                    'Active Rule Book: "${active.profileName}" | Available: ${all.map((b) => b.profileName).join(", ")}',
                  );
                  return;
                }
                final found = all.firstWhere(
                  (b) =>
                      b.id.toLowerCase() == query ||
                      b.profileName.toLowerCase().contains(query),
                  orElse: () => all.first,
                );
                RuleBookService.setActiveRuleBook(found.id);
                setState(() {});
                _setStatus('Switched active Rule Book -> "${found.profileName}"');
              })),
      AgentTool('add_self_frame_overlay', 'extract crisp rounded PIP overlay cards directly from key moments of the source video itself (zero external scraping). args {mode?: pip_video|v2_card, count?: 3, preset?: rounded_pip_top_right|rounded_pip_top_left|floating_showcase|recap_bottom_right, extract_sec?}',
          (a) => done(() async {
                final clip = targetClip(a);
                final mode = ns(a['mode'], 'pip_video');
                final preset = ns(a['preset'], 'rounded_pip_top_right');
                if (mode == 'v2_card') {
                  final atSec = a['extract_sec'] != null
                      ? n(a['extract_sec'], 0.0)
                      : (_currentSec - clip.startSec).clamp(0.0, clip.durationSec).toDouble();
                  final png = await SelfFrameOverlayService.generateRoundedCardPng(
                    videoPath: clip.path,
                    extractAtSec: atSec,
                    presetId: preset,
                    onProgress: (m, _) => _setStatus(m),
                  );
                  _addFileToMediaPool(png);
                  final newLayer = TimelineLayer(
                    id: 'sf_ai_${DateTime.now().microsecondsSinceEpoch}',
                    type: 'image',
                    name: p.basename(png),
                    content: png,
                    startSec: _currentSec,
                    endSec: _currentSec + 3.5,
                    position: 'top_right',
                    size: 38,
                  );
                  _pushHistory();
                  setState(() {
                    _layers.add(newLayer);
                    _layerStyles[newLayer.id] = LayerStyle(scale: 0.42);
                    _selectedLayerId = newLayer.id;
                    _selectedClipId = null;
                  });
                  _setStatus('Added Rounded Self-Frame Card to V2: ${p.basename(png)}');
                } else {
                  final out = await SelfFrameOverlayService.renderSelfFramePipVideo(
                    videoPath: clip.path,
                    autoCardCount: ni(a['count'], 3).clamp(1, 6).toInt(),
                    presetId: preset,
                    onProgress: (m, _) => _setStatus(m),
                  );
                  _addFileToMediaPool(out);
                  await _replaceClipInTimeline(clip, out, autoPlay: true);
                  _setStatus('Rendered Animated Self-Frame PIP Cards: ${p.basename(out)}');
                }
              })),
      AgentTool('pick_local_asset', 'pick a varied, copyright-safe (licenseSafe=true) asset from the user\'s Tagged Local Asset Library (sfx|broll|music|font) and apply/add it to timeline. args {kind: sfx|broll|music|font, mood?, category?, query?}',
          (a) => done(() async {
                final kindStr = ns(a['kind'], 'sfx').toLowerCase();
                final kind = LocalAssetKindMeta.fromName(kindStr);
                final picked = AssetLibraryService.pickVariedAssetForAi(
                  kind: kind,
                  mood: ns(a['mood']),
                  category: ns(a['category']),
                  query: ns(a['query']),
                  requireLicenseSafe: true,
                );
                if (picked == null) {
                  throw Exception(
                    'No license-safe local ${kind.label} asset found in Tagged Local Asset Library.',
                  );
                }
                if (kind == LocalAssetKind.font) {
                  final fam = await StudioFontManager.loadFontFamily(picked.path);
                  setState(() {
                    _customFontPath = picked.path;
                    _selectedFontName =
                        StudioFontManager.displayNameForPath(picked.path);
                    if (fam != null) _loadedTextFontFamily = fam;
                  });
                  _setStatus('Loaded copyright-safe local font: ${picked.name}');
                } else {
                  await _addMediaToTimeline(
                    picked.path,
                    autoPlay: false,
                    switchToPropertiesTab: false,
                    forceA2: kind == LocalAssetKind.sfx ||
                        kind == LocalAssetKind.music,
                  );
                  _setStatus(
                    'Added varied license-safe local ${kind.label} (${picked.mood}/${picked.category}): ${picked.name}',
                  );
                }
              })),
      AgentTool('run_specialist_edl', 'run 2-Tier Manager Agent -> Specialist Skill (TalkingHeadSkill|EmotionalReelSkill|PodcastMultiCamSkill|TextStorySkill) + active Rule Book to plan JSON EDL and execute via fast local FFmpeg (-c copy preferred). args {goal?, skill?: auto, audio_master?: false, execute?: true}',
          (a) => done(() async {
                final clip = targetClip(a);
                final book = RuleBookService.getActiveRuleBook();
                final enriched = await AudioCueAnalyzerService.enrichExistingCaptions(
                  captions: _captions,
                  mediaPath: clip.path,
                  language: _whisperLang,
                  clipOffsetSec: clip.startSec,
                );
                final skillArg = ns(a['skill'], 'auto');
                final audioMaster = nb(a['audio_master'], false);
                final shouldExecute = a['execute'] == null ? true : nb(a['execute'], true);

                final edl = await AgentRouterService.generateEditDecisionList(
                  metadata: VideoProjectMetadata(
                    mediaPath: clip.path,
                    clipName: clip.name,
                    durationSec: clip.durationSec,
                    aspectRatioMode: _aspectRatioMode,
                    cameraCount: math.max(
                      1,
                      _layers.where((l) => l.type == 'video').length + 1,
                    ),
                    hasAudio: clip.hasAudio,
                    captionCount: _captions.length,
                    userGoal: ns(a['goal']),
                  ),
                  ruleBook: book,
                  enrichedTranscript: enriched,
                  forceSkillId: skillArg == 'auto' ? null : skillArg,
                  applyAudioMastering: audioMaster,
                  onProgress: (m, _) => _setStatus(m),
                );
                if (!shouldExecute) {
                  _setStatus(
                    'EDL Planned (${edl.skillId} under "${book.profileName}"): ${edl.keepSegments.length} segments, trims ${edl.secondsTrimmed.toStringAsFixed(1)}s',
                  );
                  return;
                }
                final res = await AgentRouterService.executeEdl(
                  edl: edl,
                  inputPath: clip.path,
                  forceLosslessCopy: !audioMaster,
                  onProgress: (m, _) => _setStatus(m),
                );
                _addFileToMediaPool(res.outputPath);
                await _replaceClipInTimeline(clip, res.outputPath, autoPlay: true);
                _setStatus(
                  '${edl.skillId} EDL executed (${res.modeUsed}) under "${book.profileName}": ${p.basename(res.outputPath)}',
                );
              })),
      AgentTool('caption_style', 'apply viral caption preset to active caption track. args {preset: hormozi|capcut_neon|urdu_nastaleeq|cinematic_dual|mrbeast_pop|podcast_pill|glitch_tech|minimal_clean}',
          (a) => done(() => _applyViralCaptionPreset(ns(a['preset'], 'urdu_nastaleeq')))),
      AgentTool('set_caption_font', 'change caption font, size, color, position, bg box, RTL, or words per line. args {font?, lang?: ur|ar|en, size?, color?, highlight_color?, y_pos?:0.1..0.95, bg_box?:bool, bg_opacity?, rtl?:bool, words_per_line?:1..12}',
          (a) => done(() async {
                final st = _editingCaptionStyle;
                _pushHistory();
                setState(() {
                  if (a['lang'] != null) {
                    _applySmartFontForLanguage(st, ns(a['lang']));
                  }
                  final fontName = ns(a['font']);
                  if (fontName.isNotEmpty) {
                    final resolved = StudioFontManager.resolvePath(fontName);
                    if (resolved != null && resolved.isNotEmpty) {
                      st.fontPresetName = StudioFontManager.displayNameForPath(resolved);
                      st.customFontPath = resolved;
                    } else {
                      st.fontPresetName = fontName;
                    }
                  }
                  if (a['size'] != null) st.fontSize = n(a['size'], st.fontSize).clamp(16.0, 96.0).toDouble();
                  if (a['color'] != null) st.textColorHex = ns(a['color'], st.textColorHex);
                  if (a['highlight_color'] != null) {
                    st.karaokeHighlightColorHex =
                        ns(a['highlight_color'], st.karaokeHighlightColorHex);
                  }
                  if (a['y_pos'] != null) {
                    st.yPosition = n(a['y_pos'], st.yPosition).clamp(0.08, 0.94).toDouble();
                  }
                  if (a['bg_box'] != null) st.hasBackgroundBox = nb(a['bg_box']);
                  if (a['bg_opacity'] != null) {
                    st.bgOpacity = n(a['bg_opacity'], 0.7).clamp(0.0, 1.0).toDouble();
                  }
                  if (a['rtl'] != null) st.isRtl = nb(a['rtl']);
                  _statusMessage =
                      'Caption style updated (${st.fontPresetName}, ${st.fontSize.round()}px)';
                  _showStatusCard = true;
                });
                if (a['words_per_line'] != null) {
                  _applyLiveWordsPerLine(ni(a['words_per_line'], 4).clamp(1, 14));
                }
                await _syncCaptionFontPreview(trackId: _activeCaptionTrackId);
              })),
      AgentTool('edit_caption', 'edit, find-replace, add, or delete C1 captions directly. args {action: update|replace_all|add|delete, index?, find?, replace?, text?, start?, end?}',
          (a) => done(() async {
                final act = ns(a['action'], 'update').toLowerCase();
                _pushHistory();
                setState(() {
                  if (act == 'update') {
                    final idx = ni(a['index'], -1);
                    if (idx < 0 || idx >= _captions.length) {
                      throw Exception('Invalid caption index: $idx');
                    }
                    final old = _captions[idx];
                    _captions[idx] = CaptionItem(
                      id: old.id,
                      startSec: a['start'] != null ? n(a['start']) : old.startSec,
                      endSec: a['end'] != null ? n(a['end']) : old.endSec,
                      text: a['text'] != null ? ns(a['text']) : old.text,
                    );
                    _statusMessage = 'Updated C1 caption #$idx';
                  } else if (act == 'replace_all') {
                    final find = ns(a['find']);
                    final rep = ns(a['replace']);
                    if (find.isEmpty) throw Exception('Search text is empty.');
                    var count = 0;
                    for (var i = 0; i < _captions.length; i++) {
                      if (_captions[i].text.contains(find)) {
                        _captions[i] = CaptionItem(
                          id: _captions[i].id,
                          startSec: _captions[i].startSec,
                          endSec: _captions[i].endSec,
                          text: _captions[i].text.replaceAll(find, rep),
                        );
                        count++;
                      }
                    }
                    _statusMessage = 'Replaced "$find" -> "$rep" in $count caption(s)';
                  } else if (act == 'add') {
                    final s = n(a['start'], _currentSec);
                    final e = n(a['end'], s + 4.0);
                    final txt = ns(a['text']);
                    if (txt.isEmpty) throw Exception('Caption text is empty.');
                    _captions.add(CaptionItem(
                      id: 'cap_agent_${DateTime.now().microsecondsSinceEpoch}',
                      startSec: s,
                      endSec: e > s ? e : s + 3.0,
                      text: txt,
                    ));
                    _captions.sort((x, y) => x.startSec.compareTo(y.startSec));
                    _statusMessage = 'Added caption on C1 at ${s.toStringAsFixed(1)}s';
                  } else if (act == 'delete') {
                    final idx = ni(a['index'], -1);
                    if (idx < 0 || idx >= _captions.length) {
                      throw Exception('Invalid caption index: $idx');
                    }
                    _captions.removeAt(idx);
                    _statusMessage = 'Deleted C1 caption #$idx';
                  }
                  _rawCaptions
                    ..clear()
                    ..addAll(_buildRawBaseCaptions(_captions));
                  _captionListRev++;
                });
              })),
      AgentTool('fix_captions_ai', 'proofread and fix C1 captions spelling/grammar with Gemini. no args',
          (a) => done(_handleFixC1WithGemini)),
      AgentTool('translate_captions', 'translate C1 captions into another language on C2/C3 track. args {target_lang: ur|en|ar|fr|es|tr|ps, track_id?: C2|C3}',
          (a) => done(() async {
                if (_captions.isEmpty) throw Exception('Generate C1 captions first.');
                final targetLang = ns(a['target_lang'], 'en');
                final destId = ns(a['track_id'], 'C2');
                _setStatus('Translating C1 -> $destId ($targetLang)...');
                final res = await AiToolsService.translateCaptionsToLanguage(
                  _captions,
                  targetLanguageCode: targetLang,
                  sourceLanguageCode: _whisperLang,
                  includeEmojis: _autoEmojis,
                  onProgress: (msg, _) => _setStatus(msg),
                );
                if (!res.success || res.captions.isEmpty) {
                  throw Exception(res.report);
                }
                _pushHistory();
                setState(() {
                  var track = _findExtraCaptionTrack(destId);
                  if (track == null) {
                    track = CaptionTrackData.createExtra(destId, languageCode: targetLang);
                    _extraCaptionTracks.add(track);
                    _extraCaptionTracks.sort((x, y) => x.id.compareTo(y.id));
                  }
                  track.languageCode = targetLang;
                  track.captions
                    ..clear()
                    ..addAll(res.captions);
                  track.rawCaptions
                    ..clear()
                    ..addAll(_buildRawBaseCaptions(res.captions));
                  track.style.isVisible = true;
                  _applySmartFontForLanguage(track.style, targetLang);
                  _activeCaptionTrackId = destId;
                  _captionListRev++;
                  _statusMessage = '$destId translation ready (${res.captions.length} lines)';
                  _showStatusCard = true;
                });
                await _syncCaptionFontPreview(trackId: destId);
              })),
      AgentTool('caption_emojis', 'add or remove emojis on active caption track. args {mode: add|strip}',
          (a) => done(() async {
                if (ns(a['mode'], 'add') == 'strip') {
                  _handleStripEmojisFromActiveTrack();
                } else {
                  await _handleAddEmojisToActiveTrack();
                }
              })),
      AgentTool('shift_captions', 'shift caption timings forward/backward in seconds. args {delta_sec}',
          (a) => done(() async => _shiftCaptionTimings(n(a['delta_sec'])))),
      AgentTool('cleanup_captions', 'auto-fix overlapping caption timings and tiny gaps. no args',
          (a) => done(() async => _autoCleanupCaptionOverlapsAndGaps())),
      AgentTool('export_srt', 'save C1 captions to .SRT file. no args',
          (a) => done(() => _handleSaveC1ToSrt(forceSaveAs: false))),
      AgentTool('burn_captions', 'directly burn C1 captions into exported video. no args',
          (a) => done(_handleDirectBurnC1Captions)),

      // ==================== TEXT, SHAPES, IMAGE STUDIO & BG REMOVAL ====================
      AgentTool('add_text_layer', 'add an editable Text Layer on timeline. args {text, start?, duration?:5, position?: top|center|bottom, size?:56, color?:#FFFFFF, font?}',
          (a) => done(() async {
                final txt = ns(a['text']);
                if (txt.isEmpty) throw Exception('Text is empty.');
                final start = n(a['start'], _currentSec).clamp(0.0, 99999.0).toDouble();
                final dur = n(a['duration'], 5.0).clamp(0.5, 3600.0).toDouble();
                final pos = ns(a['position'], 'top');
                final size = ni(a['size'], 56).clamp(18, 140).toInt();
                final color = ns(a['color'], '#FFFFFF');
                String? fontPath = _activeFontPath;
                final fontName = ns(a['font']);
                if (fontName.isNotEmpty) {
                  fontPath = StudioFontManager.resolvePath(fontName) ?? fontPath;
                } else if (RegExp(r'[\u0600-\u06FF]').hasMatch(txt)) {
                  fontPath = StudioFontManager.resolvePath('Noto Nastaliq Urdu') ??
                      StudioFontManager.resolvePath('Amiri Bold (Urdu/Arabic)') ??
                      fontPath;
                }
                final fam = fontPath != null
                    ? await StudioFontManager.loadFontFamily(fontPath)
                    : _loadedTextFontFamily;
                _pushHistory();
                final newLayer = TimelineLayer(
                  id: 'txt_agent_${DateTime.now().microsecondsSinceEpoch}',
                  type: 'text',
                  name: txt.length > 28 ? '${txt.substring(0, 28)}…' : txt,
                  content: txt,
                  startSec: start,
                  endSec: start + dur,
                  position: pos,
                  size: size,
                  color: color,
                  fontPath: fontPath,
                  align: 'center',
                  textCase: 'normal',
                  letterSpacing: 0.0,
                  lineSpacing: 1.35,
                  bgOpacity: 0.55,
                  isBold: true,
                );
                setState(() {
                  _layers.add(newLayer);
                  _layerStyles[newLayer.id] = LayerStyle(
                    hasStroke: true,
                    strokeColor: '#000000',
                    strokeWidth: 2.5,
                  );
                  if (fam != null) _layerFontFamilies[newLayer.id] = fam;
                  _selectedLayerId = newLayer.id;
                  _selectedClipId = null;
                  _selectedCaptionId = null;
                  _propTextController.text = txt;
                  _statusMessage = 'Editable text layer added: "$txt"';
                  _showStatusCard = true;
                });
              })),
      AgentTool('add_shape_layer', 'add a shape layer at playhead. args {shape: rectangle|circle|rounded_box|line|fullscreen}',
          (a) => done(() async => _addShapeLayer(ns(a['shape'], 'rounded_box')))),
      AgentTool('open_image_studio', 'open the built-in Photoshop-style Image Editor Studio workspace. no args',
          (a) => done(() async {
                _openImageEditorStudio();
                _setStatus('Image Editor Studio opened');
              })),
      AgentTool(
          'remove_background',
          'remove background from selected image layer or active talking-head video clip (AI RVM cutout with optional White/Yellow/Custom subject outline sticker border!). args {target?: auto|video|image, bg_mode?: green|blur|black|blue|transparent|original, outline?: bool, outline_color?: "#FFFFFF"|"#FACC15", outline_width?: 8, outline_style?: solid|glow|double}',
          (a) => done(() async {
                final target = ns(a['target'], 'auto');
                final selLayer = _selectedLayer;
                if (target == 'image' ||
                    (target == 'auto' && selLayer != null && selLayer.type == 'image')) {
                  final imgLayer = targetImageLayer(a);
                  if (imgLayer == null) {
                    throw Exception('Select an image layer on timeline first.');
                  }
                  await _handleRemoveImageBackground(imgLayer.content, targetLayer: imgLayer);
                } else {
                  final clip = targetClip(a);
                  final wantOutline = nb(a['outline'], false);
                  final bgModeArg = ns(a['bg_mode'], '').toLowerCase();
                  if (wantOutline || bgModeArg.isNotEmpty) {
                    final mode = bgModeArg.isNotEmpty ? bgModeArg : 'black';
                    final outCol = ns(a['outline_color'], '#FFFFFF');
                    final outPx = ni(a['outline_width'], 8).clamp(2, 24).toInt();
                    final outStyle = ns(a['outline_style'], 'solid').toLowerCase();
                    _setStatus(
                      wantOutline
                          ? 'Removing video background & adding subject outline...'
                          : 'Removing video background (AI RVM)...',
                    );
                    final outPath = await AiToolsService.removeVideoBackground(
                      clip.path,
                      bgMode: mode,
                      outlineEnabled: wantOutline,
                      outlineWidth: outPx,
                      outlineColorHex: outCol,
                      outlineStyle: outStyle,
                      onProgress: (msg, _) => _setStatus(msg),
                    );
                    await _replaceClipInTimeline(clip, outPath, autoPlay: true);
                    _setStatus(
                      wantOutline
                          ? 'Video background removed with subject outline!'
                          : 'Video background removed!',
                    );
                  } else {
                    await _handleRemoveVideoGreenScreen(clip.path, targetClip: clip);
                  }
                }
              })),

      // ==================== AUDIO, VOICEOVER & SFX ====================
      AgentTool('voiceover', 'AI TTS narration (NEVER use for Quran ayat). args {text, lang?: ur|en|ar, gender?: male|female, engine?: edge|piper, piper_voice_id?}',
          (a) => done(() async {
                final text = ns(a['text']);
                if (text.isEmpty) throw Exception('Voiceover text is required.');
                final engine = ns(a['engine'], 'edge').toLowerCase();
                final lang = ns(a['lang'], 'ur').toLowerCase();
                final female = ns(a['gender'], 'male').toLowerCase() == 'female';
                final String path;
                if (engine == 'piper') {
                  final voiceId = ns(a['piper_voice_id'], 'en_US-lessac-medium');
                  path = await PiperTtsService.synthesize(
                    text: text,
                    voiceId: voiceId,
                    outputDir: p.join(
                      Directory.systemTemp.path,
                      'ffmpeg_studio_piper_tts',
                    ),
                    onProgress: (msg, _) => _setStatus(msg),
                  );
                } else {
                  final voice = switch (lang) {
                    'en' => female ? 'en-US-JennyNeural' : 'en-US-GuyNeural',
                    'ar' => female ? 'ar-SA-ZariyahNeural' : 'ar-SA-HamedNeural',
                    _ => female ? 'ur-PK-UzmaNeural' : 'ur-PK-AsadNeural',
                  };
                  path = await AiToolsService.generateEdgeVoiceover(
                    text: text,
                    voiceId: voice,
                  );
                }
                await _addMediaToTimeline(path, autoPlay: false, switchToPropertiesTab: false);
              })),
      AgentTool('clean_audio_noise', 'remove background noise from active video clip audio. args {clip_index?}',
          (a) => done(() async {
                final clip = targetClip(a);
                final cleanPath = await AiToolsService.removeVoiceNoise(
                  clip.path,
                  onProgress: (msg, _) => _setStatus(msg),
                );
                _addFileToMediaPool(cleanPath);
                await _replaceClipInTimeline(clip, cleanPath, autoPlay: false);
                _setStatus('Voice noise cleaned: ${p.basename(cleanPath)}');
              })),
      AgentTool('set_volume', 'set master preview/output volume (0..200). args {volume}',
          (a) => done(() async {
                setState(() {
                  _volume = n(a['volume'], 100.0).clamp(0.0, 200.0).toDouble();
                  _statusMessage = 'Volume set to ${_volume.round()}%';
                });
                _syncActivePlayerVolume();
              })),
      AgentTool('add_sfx', 'synthesize and drop a crisp sound effect at playhead. args {type: whoosh|pop|click|ding|chime|bass_drop|riser|transition_swoosh, sec?}',
          (a) => done(() async {
                if (a['sec'] != null) await _seekToSeconds(n(a['sec']));
                final kind = ns(a['type'], 'whoosh').toLowerCase();
                final stamp = DateTime.now().millisecondsSinceEpoch;
                final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
                final dir = await Directory('$home/Downloads/agent_sfx').create(recursive: true);
                final out = '${dir.path}/sfx_${kind}_$stamp.wav';
                final filter = switch (kind) {
                  'pop' =>
                    'sine=frequency=520:duration=0.14,asetrate=44100*1.3,aresample=44100,afade=t=in:d=0.01,afade=t=out:st=0.05:d=0.09',
                  'click' =>
                    'anoisesrc=d=0.04:c=white,highpass=f=1800,afade=t=out:st=0.01:d=0.03',
                  'ding' || 'chime' =>
                    'sine=frequency=1046.5:duration=0.9,afade=t=in:d=0.01,afade=t=out:st=0.1:d=0.8',
                  'bass_drop' =>
                    'aevalsrc=sin(2*PI*(160*exp(-2.8*t))*t):d=1.2:s=44100,afade=t=out:st=0.7:d=0.5',
                  'riser' =>
                    'aevalsrc=0.45*sin(2*PI*(140+650*t)*t):d=1.8:s=44100,afade=t=in:d=1.4,afade=t=out:st=1.65:d=0.15',
                  _ =>
                    'anoisesrc=d=0.75:c=pink,bandpass=f=700:width_type=h:w=900,afade=t=in:d=0.25,afade=t=out:st=0.4:d=0.35',
                };
                final r = await Process.run(
                  FFmpegService.ffmpegPath,
                  ['-y', '-f', 'lavfi', '-i', filter, '-ac', '2', '-ar', '44100', out],
                );
                if (r.exitCode != 0) throw Exception('Could not synthesize SFX.');
                await _addMediaToTimeline(out, autoPlay: false, switchToPropertiesTab: false, forceA2: true);
                _setStatus('Added SFX ($kind) to A2 timeline');
              })),
      AgentTool('extract_audio', 'extract MP3 or WAV audio file from active video clip. args {format?: mp3|wav, add_to_timeline?: false}',
          (a) => done(() async {
                final clip = targetClip(a);
                final fmt = ns(a['format'], 'mp3').toLowerCase() == 'wav' ? 'wav' : 'mp3';
                final out = await FFmpegService.extractAudio(
                  clip.path,
                  format: fmt,
                  onProgress: (v) => _setStatus('Extracting $fmt (${(v * 100).round()}%)...'),
                );
                _addFileToMediaPool(out);
                if (nb(a['add_to_timeline'])) {
                  await _addMediaToTimeline(out, autoPlay: false, switchToPropertiesTab: false);
                }
                _setStatus('Extracted audio saved: ${p.basename(out)}');
              })),
      AgentTool('replace_audio', 'replace active video clip audio with another audio file. args {audio_path?}',
          (a) => done(() async {
                final clip = targetClip(a);
                var audPath = ns(a['audio_path']);
                if (audPath.isEmpty || !File(audPath).existsSync()) {
                  final picked = await FilePicker.platform.pickFiles(
                    dialogTitle: 'Select Replacement Audio',
                    type: FileType.audio,
                  );
                  if (picked == null || picked.files.single.path == null) {
                    throw Exception('No replacement audio selected.');
                  }
                  audPath = picked.files.single.path!;
                }
                final out = await FFmpegService.replaceAudio(
                  clip.path,
                  audPath,
                  onProgress: (v) => _setStatus('Replacing audio (${(v * 100).round()}%)...'),
                );
                _addFileToMediaPool(out);
                await _replaceClipInTimeline(clip, out, autoPlay: false);
                _setStatus('Replaced clip audio: ${p.basename(out)}');
              })),
      AgentTool('audio_voice_changer', 'apply Voice Changer FX (deep_narrator|male_to_female|female_to_male|chipmunk|robot|demon|telephone|walkie_talkie|megaphone|anonymous) to active clip/audio. args {preset?, clip_index?}',
          (a) => done(() async {
                final preset = ns(a['preset'], 'deep_narrator');
                final clip = targetClip(a);
                final out = await AudioStudioService.applyVoiceChanger(
                  clip.path,
                  presetId: preset,
                  onProgress: (v) => _setStatus('Voice FX (${(v * 100).round()}%)...'),
                );
                _addFileToMediaPool(out);
                await _replaceClipInTimeline(clip, out, autoPlay: false);
                _setStatus('Applied Voice Changer ($preset): ${p.basename(out)}');
              })),
      AgentTool('audio_reverb_echo', 'apply Room Acoustics / Reverb / Echo (mosque_hall|concert_hall|studio_room|canyon_echo|slapback|dreamy_cave). args {preset?, wet_mix?: 0.55, clip_index?}',
          (a) => done(() async {
                final preset = ns(a['preset'], 'mosque_hall');
                final wet = n(a['wet_mix'], 0.55);
                final clip = targetClip(a);
                final out = await AudioStudioService.applyReverbOrEcho(
                  clip.path,
                  presetId: preset,
                  wetMix: wet,
                  onProgress: (v) => _setStatus('Reverb (${(v * 100).round()}%)...'),
                );
                _addFileToMediaPool(out);
                await _replaceClipInTimeline(clip, out, autoPlay: false);
                _setStatus('Applied Reverb ($preset): ${p.basename(out)}');
              })),
      AgentTool('audio_stem_split', 'separate Vocals Only (remove music) OR Music Only (remove vocals) using Offline UVR MDX-Net AI plugin. args {mode: vocals|instrumental, apply_to_video?: true, clip_index?}',
          (a) => done(() async {
                final mode = ns(a['mode'], 'vocals') == 'instrumental' ? 'instrumental' : 'vocals';
                final applyToVid = a['apply_to_video'] == null ? true : nb(a['apply_to_video']);
                final clip = targetClip(a);
                final res = await OfflineAiService.separateMusicStem(
                  clip.path,
                  stemMode: mode,
                  onProgress: (msg, _) => _setStatus(msg),
                );
                if (applyToVid) {
                  final muxed = await OfflineAiService.muxStemIntoVideo(
                    clip.path,
                    res.outputPath,
                    suffixTag: mode == 'vocals' ? 'no_music' : 'no_vocals',
                    onProgress: (msg, _) => _setStatus(msg),
                  );
                  _addFileToMediaPool(muxed);
                  await _replaceClipInTimeline(clip, muxed, autoPlay: false);
                  _setStatus('Stem applied to video ($mode, ${res.engineUsed})');
                } else {
                  await _addMediaToTimeline(res.outputPath, autoPlay: false, switchToPropertiesTab: false, forceA2: true);
                  _setStatus('Stem audio added to A2 ($mode, ${res.engineUsed})');
                }
              })),
      AgentTool('audio_generate_bgm', 'generate copyright-free BGM/ambient bed on A2 (islamic_pad|cinematic_drone|lofi_chill|corporate_tech|news_bed|rain_ambience|ocean_waves|night_wind). args {preset?, duration_sec?: 30, auto_duck?: true}',
          (a) => done(() async {
                final preset = ns(a['preset'], 'islamic_pad');
                final dur = n(a['duration_sec'], _playableTimelineEndSec > 5 ? _playableTimelineEndSec : 30.0);
                final out = await AudioStudioService.generateBuiltInBgm(
                  presetId: preset,
                  durationSec: dur,
                  onProgress: (v) => _setStatus('Generating BGM (${(v * 100).round()}%)...'),
                );
                if (a['auto_duck'] == null || nb(a['auto_duck'])) {
                  setState(() => _autoDucking = true);
                }
                await _addMediaToTimeline(out, autoPlay: false, switchToPropertiesTab: false, forceA2: true);
                _setStatus('Generated BGM ($preset) on A2');
              })),
      AgentTool('audio_pitch_tempo', 'independently shift Pitch (-12..+12 semitones) and Tempo (0.5..2.0x). args {semitones?: 0, tempo?: 1.0, clip_index?}',
          (a) => done(() async {
                final st = n(a['semitones'], 0.0);
                final sp = n(a['tempo'], 1.0);
                final clip = targetClip(a);
                final out = await AudioStudioService.applyPitchAndTempo(
                  clip.path,
                  semitones: st,
                  tempo: sp,
                  onProgress: (v) => _setStatus('Pitch/Tempo (${(v * 100).round()}%)...'),
                );
                _addFileToMediaPool(out);
                await _replaceClipInTimeline(clip, out, autoPlay: false);
                _setStatus('Applied Pitch (${st.toStringAsFixed(1)} st) & Tempo (${sp.toStringAsFixed(2)}x)');
              })),
      AgentTool('audio_fade', 'apply smooth audio Fade-In & Fade-Out to active clip. args {fade_in?: 1.0, fade_out?: 1.5, curve?: qsin|tri|exp, clip_index?}',
          (a) => done(() async {
                final fi = n(a['fade_in'], 1.0);
                final fo = n(a['fade_out'], 1.5);
                final curve = ns(a['curve'], 'qsin');
                final clip = targetClip(a);
                final out = await AudioStudioService.applyAudioFades(
                  clip.path,
                  fadeInSec: fi,
                  fadeOutSec: fo,
                  curve: curve,
                  onProgress: (v) => _setStatus('Audio Fade (${(v * 100).round()}%)...'),
                );
                _addFileToMediaPool(out);
                await _replaceClipInTimeline(clip, out, autoPlay: false);
                _setStatus('Applied Audio Fades (${fi}s in / ${fo}s out)');
              })),
      AgentTool('audio_podcast_leveler', 'run Broadcast Podcast Auto-Leveler (dynaudnorm + de-breath gate + -14 LUFS). args {auto_level?: true, de_breath?: true, clip_index?}',
          (a) => done(() async {
                final clip = targetClip(a);
                final out = await AudioStudioService.applyPodcastAutoLeveler(
                  clip.path,
                  autoLevel: a['auto_level'] == null ? true : nb(a['auto_level']),
                  deBreathGate: a['de_breath'] == null ? true : nb(a['de_breath']),
                  onProgress: (v) => _setStatus('Podcast Leveler (${(v * 100).round()}%)...'),
                );
                _addFileToMediaPool(out);
                await _replaceClipInTimeline(clip, out, autoPlay: false);
                _setStatus('Podcast Broadcast Auto-Leveler applied');
              })),
      AgentTool('audio_8d_stereo', 'apply Viral 8D Rotating Headphone Audio, Stereo Pan, or Wide 3D Surround. args {mode: 8d_rotate|pan|wide_3d, pan?: 0.0, rotate_hz?: 0.18, width?: 1.8, clip_index?}',
          (a) => done(() async {
                final mode = ns(a['mode'], '8d_rotate');
                final clip = targetClip(a);
                final out = await AudioStudioService.applyStereoAnd8dAudio(
                  clip.path,
                  mode: mode,
                  panValue: n(a['pan'], 0.0),
                  rotateSpeedHz: n(a['rotate_hz'], 0.18),
                  stereoWidth: n(a['width'], 1.8),
                  onProgress: (v) => _setStatus('Spatial Audio (${(v * 100).round()}%)...'),
                );
                _addFileToMediaPool(out);
                await _replaceClipInTimeline(clip, out, autoPlay: false);
                _setStatus('Applied Spatial Audio ($mode)');
              })),

      // ==================== PRO / VIDEO TAB TOOLS (TRIM, ROTATE, MERGE, WATERMARK, FRAME, COMPRESS/GIF, BLACK CANVAS) ====================
      AgentTool('trim_clip', 'trim active video clip between start and end seconds. args {start, end, clip_index?}',
          (a) => done(() async {
                final clip = targetClip(a);
                final s = _secToTimestamp(n(a['start'], 0.0));
                final e = _secToTimestamp(n(a['end'], clip.durationSec));
                final out = await FFmpegService.trimVideo(
                  clip.path,
                  s,
                  e,
                  onProgress: (v) => _setStatus('Trimming clip (${(v * 100).round()}%)...'),
                );
                _addFileToMediaPool(out);
                await _replaceClipInTimeline(clip, out, autoPlay: false);
                _setStatus('Trimmed clip ($s -> $e): ${p.basename(out)}');
              })),
      AgentTool('rotate_flip', 'rotate or mirror/flip active video clip. args {mode: 90_cw|90_ccw|180|hflip|vflip, clip_index?}',
          (a) => done(() async {
                final clip = targetClip(a);
                final mode = ns(a['mode'], '90_cw');
                final out = await FFmpegService.rotateFlipVideo(
                  clip.path,
                  mode,
                  onProgress: (v) => _setStatus('Transforming clip ($mode • ${(v * 100).round()}%)...'),
                );
                _addFileToMediaPool(out);
                await _replaceClipInTimeline(clip, out, autoPlay: false);
                _setStatus('Applied $mode to clip: ${p.basename(out)}');
              })),
      AgentTool('merge_clips', 'merge all V1 clips into one output file. args {with_transition?: true}',
          (a) => done(() => _runMerge(withTransition: nb(a['with_transition'], true)))),
      AgentTool('add_watermark', 'burn a text or image logo watermark onto active clip. args {text?, logo_path?, position?: bottom_right|bottom_left|top_right|top_left|center, size?: 36, color?: #FFFFFF, opacity?: 0.65}',
          (a) => done(() async {
                final clip = targetClip(a);
                final pos = ns(a['position'], 'bottom_right');
                final txt = ns(a['text']);
                String out;
                if (txt.isNotEmpty) {
                  out = await FFmpegService.addTextWatermark(
                    clip.path,
                    txt,
                    fontPath: _activeFontPath,
                    fontSize: ni(a['size'], 36).clamp(14, 120).toInt(),
                    fontColor: ns(a['color'], '#FFFFFF'),
                    opacity: n(a['opacity'], 0.65).clamp(0.1, 1.0).toDouble(),
                    position: pos,
                    onProgress: (v) => _setStatus('Applying text watermark (${(v * 100).round()}%)...'),
                  );
                } else {
                  var logo = ns(a['logo_path']);
                  if (logo.isEmpty || !File(logo).existsSync()) {
                    final picked = await FilePicker.platform.pickFiles(
                      dialogTitle: 'Select Watermark Logo Image',
                      type: FileType.image,
                    );
                    if (picked == null || picked.files.single.path == null) {
                      throw Exception('Provide watermark text or select a logo image.');
                    }
                    logo = picked.files.single.path!;
                  }
                  out = await FFmpegService.addWatermark(
                    clip.path,
                    logo,
                    position: pos,
                    logoWidth: ni(a['size'], 150).clamp(40, 600).toInt(),
                    onProgress: (v) => _setStatus('Applying logo watermark (${(v * 100).round()}%)...'),
                  );
                }
                _addFileToMediaPool(out);
                await _replaceClipInTimeline(clip, out, autoPlay: false);
                _setStatus('Watermark applied: ${p.basename(out)}');
              })),
      AgentTool('extract_frame', 'save a high-resolution JPG snapshot frame from active video at time. args {sec?}',
          (a) => done(() async {
                final clip = targetClip(a);
                final ts = _secToTimestamp(n(a['sec'], _currentSec));
                final out = await FFmpegService.extractFrame(
                  clip.path,
                  ts,
                  onProgress: (_) {},
                );
                _addFileToMediaPool(out);
                _setStatus('Saved frame snapshot at $ts: $out');
              })),
      AgentTool('convert_or_compress', 'compress video (CRF 18-35), convert format (mp4|mkv|mov|webm|avi), or create animated GIF. args {mode: compress|convert|gif, crf?: 26, format?: mp4}',
          (a) => done(() async {
                final clip = targetClip(a);
                final mode = ns(a['mode'], 'compress').toLowerCase();
                String out;
                if (mode == 'gif') {
                  out = await FFmpegService.videoToGif(
                    clip.path,
                    onProgress: (v) => _setStatus('Creating GIF (${(v * 100).round()}%)...'),
                  );
                } else if (mode == 'convert') {
                  final fmt = ns(a['format'], 'mp4').toLowerCase();
                  out = await FFmpegService.convertFormat(
                    clip.path,
                    fmt,
                    onProgress: (v) => _setStatus('Converting to $fmt (${(v * 100).round()}%)...'),
                  );
                } else {
                  final crf = ni(a['crf'], 26).clamp(18, 35);
                  out = await FFmpegService.compressVideo(
                    clip.path,
                    crf: crf,
                    onProgress: (v) => _setStatus('Compressing CRF $crf (${(v * 100).round()}%)...'),
                  );
                }
                _addFileToMediaPool(out);
                _setStatus('Saved output: $out');
              })),
      AgentTool('add_black_video', 'create and insert a solid color / black canvas video on timeline. args {duration?: 5, color?: black, portrait?: false}',
          (a) => done(() async {
                final portrait = nb(a['portrait'], _aspectRatioMode == '9:16');
                final col = ns(a['color'], 'black');
                await _generateAndAddBlackVideo(
                  width: portrait ? 1080 : 1920,
                  height: portrait ? 1920 : 1080,
                  fps: 30,
                  initialDurationSec: n(a['duration'], 5.0).clamp(1.0, 300.0).toDouble(),
                  colorHex: col,
                  displayName: col == 'black' ? 'Black Video' : 'Color Matte ($col)',
                  addToTimelineImmediately: true,
                );
              })),

      // ==================== QURAN (50 THEMES + 12 QARIS + 10 TRANSLATIONS + EDITABLE C1) ====================
      AgentTool('list_quran_options', 'show all 50 Islamic themes, 12 Qaris (reciters), and 10 translations. no args',
          (a) async => formatQuranOptionsCatalog()),
      AgentTool('quran_captions',
          'add verified Arabic ayat + chosen Urdu/English translation directly onto editable C1 track at playhead. Accepts either {surah, from, to?} OR {topic}! args {surah?, from?, to?, topic?, translation?: ur.jalandhry, secondsEach?: 6}',
          (a) => done(() async {
                int surah = ni(a['surah'], 0);
                int from = ni(a['from'], 1);
                int to = ni(a['to'], from);
                final topicStr = ns(a['topic']);
                if (surah <= 0 && topicStr.isNotEmpty) {
                  _setStatus('Finding authentic Quran reference for "$topicStr"...');
                  final ref = await AgentBrandService.resolveTopicToSurahAyah(topicStr);
                  surah = ref.surah;
                  from = ref.from;
                  to = ref.to;
                }
                if (surah <= 0) surah = 1;
                if (to < from) throw Exception('Invalid ayah range.');
                final len = n(a['secondsEach'], 6.0).clamp(2.0, 60.0).toDouble();
                final transEd = resolveQuranTranslation(a['translation']);
                final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
                final added = <CaptionItem>[];
                try {
                  for (var i = from; i <= to; i++) {
                    _setStatus('Loading Quran ayah $surah:$i...');
                    final req = await client.getUrl(Uri.parse(
                        'https://api.alquran.cloud/v1/ayah/$surah:$i/editions/quran-uthmani,$transEd'));
                    final res = await req.close().timeout(const Duration(seconds: 25));
                    final body = await res.transform(utf8.decoder).join();
                    if (res.statusCode != 200) throw Exception('Ayah $surah:$i not found.');
                    final d = jsonDecode(body)['data'] as List;
                    final start = _currentSec + (i - from) * len;
                    added.add(CaptionItem(
                      id: 'quran_${surah}_${i}_${DateTime.now().microsecondsSinceEpoch}',
                      startSec: start,
                      endSec: start + len,
                      text: '${d[0]['text']}\n${d[1]['text']}',
                    ));
                  }
                } finally {
                  client.close(force: true);
                }
                _pushHistory();
                setState(() {
                  _captions
                    ..addAll(added)
                    ..sort((x, y) => x.startSec.compareTo(y.startSec));
                  _rawCaptions
                    ..clear()
                    ..addAll(_buildRawBaseCaptions(_captions));
                  _captionStyle.isRtl = true;
                  _applySmartFontForLanguage(_captionStyle, 'ur');
                  _captionListRev++;
                  _statusMessage =
                      '${added.length} ayat added on editable C1 track (Surah $surah)';
                });
                await _syncCaptionFontPreview(trackId: 'C1');
              })),
      AgentTool('quran_topic_search',
          'find authentic Surah & Ayah numbers for any Islamic topic (e.g. Sabr, Rizq, Parents, Hope, Dua) and preview verified api.alquran.cloud text. args {topic, count?: 4}',
          (a) async => AgentBrandService.searchQuranByTopic(
                ns(a['topic']),
                maxResults: ni(a['count'], 4),
              )),
      AgentTool('quran_video',
          'build 9:16 Quran video with 50 Islamic themes, 12 Qaris, 10 translations, optional spoken translation, word-by-word golden highlight, and EDITABLE C1 captions! Accepts either {surah, from, to?} OR {topic} (e.g. topic:"صبر")! args {surah?, from?, to?, topic?, theme?: 1..50|name|random, reciter?: ar.alafasy|name, translation?: ur.jalandhry|name, spoken?: none|ur|en, editable_captions?: true, dual_tracks?: false, word_highlight?: true, split_phrases?: true}',
          (a) => done(() async {
                int surah = ni(a['surah'], 0);
                int from = ni(a['from'], 1);
                int to = ni(a['to'], from);
                final topicStr = ns(a['topic']);
                if (surah <= 0 && topicStr.isNotEmpty) {
                  _setStatus('Finding authentic Quran reference for "$topicStr"...');
                  final ref = await AgentBrandService.resolveTopicToSurahAyah(topicStr);
                  surah = ref.surah;
                  from = ref.from;
                  to = ref.to;
                }
                if (surah <= 0) surah = 1;
                if (to < from) throw Exception('Invalid ayah range.');
                final theme = resolveQuranTheme(a['theme']);
                final reciterEd = resolveQuranReciter(a['reciter']);
                final transEd = resolveQuranTranslation(a['translation']);
                final spoken = ns(a['spoken'], 'none').toLowerCase();
                final editableC1 = nb(a['editable_captions'], true);
                final dualTracks = nb(a['dual_tracks'], false);
                final wordHighlight = nb(a['word_highlight'], true);
                final splitPhrases = nb(a['split_phrases'], true);
                final voiceEdition = spoken == 'en' ? 'en.walk' : 'ur.khan';

                final stamp = DateTime.now().millisecondsSinceEpoch;
                final tempDir = await Directory('${Directory.systemTemp.path}/agent_quran_$stamp')
                    .create(recursive: true);

                // Windows Flutter/Dart uses its own BoringSSL root store, which can
                // reject chains signed by newer roots/intermediates (Actalis 2025,
                // Let's Encrypt Root YE) used by api.alquran.cloud and
                // cdn.islamic.network. Prefer Windows' system-trusted curl.exe with
                // strict TLS verification (never -k/--insecure); fall back to Dart's
                // default verified HttpClient, which still enforces certificate checks.
                String findCurl() {
                  if (!Platform.isWindows) return '';
                  final root = Platform.environment['SystemRoot'] ?? r'C:\Windows';
                  final bundled = '$root\\System32\\curl.exe';
                  return File(bundled).existsSync() ? bundled : 'curl.exe';
                }

                List<String> collectAudioUrls(dynamic edition) {
                  final out = <String>[];
                  if (edition is! Map) return out;
                  final candidates = <dynamic>[
                    edition['audio'],
                    if (edition['audioSecondary'] is List)
                      ...(edition['audioSecondary'] as List),
                  ];
                  for (final item in candidates) {
                    final u = '${item ?? ''}'.trim();
                    if (u.startsWith('https://') && !out.contains(u)) out.add(u);
                  }
                  return out;
                }

                Future<({int status, String body})> fetchQuranJson(String url) async {
                  final uri = Uri.parse(url);
                  if (uri.scheme.toLowerCase() != 'https') {
                    throw Exception('Refusing non-HTTPS Quran URL: $url');
                  }
                  final curl = findCurl();
                  String? curlError;
                  if (curl.isNotEmpty) {
                    try {
                      final r = await Process.run(
                        curl,
                        [
                          '--silent',
                          '--show-error',
                          '--location',
                          '--proto',
                          '=https',
                          '--proto-redir',
                          '=https',
                          '--max-time',
                          '35',
                          '--write-out',
                          '\n%{http_code}',
                          url,
                        ],
                        stdoutEncoding: utf8,
                        stderrEncoding: utf8,
                      ).timeout(const Duration(seconds: 45));
                      final out = '${r.stdout}';
                      final cut = out.lastIndexOf('\n');
                      if (r.exitCode == 0 && cut >= 0) {
                        final status =
                            int.tryParse(out.substring(cut + 1).trim());
                        if (status != null) {
                          return (status: status, body: out.substring(0, cut));
                        }
                      }
                      curlError = 'curl exit ${r.exitCode}: ${'${r.stderr}'.trim()}';
                    } catch (e) {
                      curlError = '$e';
                    }
                  }
                  final client = HttpClient()
                    ..connectionTimeout = const Duration(seconds: 15);
                  try {
                    final req = await client.getUrl(uri);
                    final res = await req
                        .close()
                        .timeout(const Duration(seconds: 30));
                    final body =
                        await res.transform(utf8.decoder).join();
                    return (status: res.statusCode, body: body);
                  } catch (e) {
                    final cause = e is HandshakeException
                        ? 'TLS certificate verification failed ($e)'
                        : '$e';
                    throw Exception(
                      'Quran text request failed for ${uri.host} ($url): $cause'
                      '${curlError != null ? ' | curl: $curlError' : ''}',
                    );
                  } finally {
                    client.close(force: true);
                  }
                }

                Future<void> downloadQuranAudio(String url, File dest) async {
                  final uri = Uri.parse(url);
                  if (uri.scheme.toLowerCase() != 'https') {
                    throw Exception('Refusing non-HTTPS Quran audio URL: $url');
                  }
                  final part = File('${dest.path}.part');
                  try {
                    if (part.existsSync()) part.deleteSync();
                  } catch (_) {}
                  final curl = findCurl();
                  String? curlError;
                  if (curl.isNotEmpty) {
                    try {
                      final r = await Process.run(
                        curl,
                        [
                          '--silent',
                          '--show-error',
                          '--fail',
                          '--location',
                          '--proto',
                          '=https',
                          '--proto-redir',
                          '=https',
                          '--max-time',
                          '35',
                          '--output',
                          part.path,
                          url,
                        ],
                        stderrEncoding: utf8,
                      ).timeout(const Duration(seconds: 45));
                      if (r.exitCode == 0 &&
                          part.existsSync() &&
                          part.lengthSync() > 0) {
                        if (dest.existsSync()) dest.deleteSync();
                        part.renameSync(dest.path);
                        return;
                      }
                      curlError = 'curl exit ${r.exitCode}: ${'${r.stderr}'.trim()}';
                    } catch (e) {
                      curlError = '$e';
                    }
                  }
                  final client = HttpClient()
                    ..connectionTimeout = const Duration(seconds: 15);
                  IOSink? sink;
                  try {
                    final req = await client.getUrl(uri);
                    final res = await req
                        .close()
                        .timeout(const Duration(seconds: 30));
                    if (res.statusCode != 200) {
                      await res.drain<void>();
                      throw HttpException('HTTP ${res.statusCode}', uri: uri);
                    }
                    sink = part.openWrite();
                    await sink.addStream(res);
                    await sink.close();
                    sink = null;
                    if (!part.existsSync() || part.lengthSync() == 0) {
                      throw const HttpException('Empty response body');
                    }
                    if (dest.existsSync()) dest.deleteSync();
                    part.renameSync(dest.path);
                  } catch (e) {
                    try {
                      await sink?.close();
                    } catch (_) {}
                    try {
                      if (part.existsSync()) part.deleteSync();
                    } catch (_) {}
                    final cause = e is HandshakeException
                        ? 'TLS certificate verification failed ($e)'
                        : '$e';
                    throw Exception(
                      'Quran audio download failed for ${uri.host} ($url): $cause'
                      '${curlError != null ? ' | curl: $curlError' : ''}',
                    );
                  } finally {
                    client.close(force: true);
                  }
                }

                final parts = <String>[];
                final c1Caps = <CaptionItem>[];
                final c2Caps = <CaptionItem>[];
                var timelineCursor = 0.0;

                try {
                  for (var i = from; i <= to; i++) {
                    final ref = '$surah:$i';
                    _setStatus(
                        'Quran Video: Ayah $ref (${i - from + 1}/${to - from + 1}) • Theme: ${theme.urduName}');
                    final editions =
                        'quran-uthmani,$transEd,$reciterEd${spoken == 'none' ? '' : ',$voiceEdition'}';
                    final apiUrl =
                        'https://api.alquran.cloud/v1/ayah/$ref/editions/$editions';
                    final apiRes = await fetchQuranJson(apiUrl);
                    if (apiRes.status != 200) {
                      throw Exception(
                          'Quran text API failed for ${Uri.parse(apiUrl).host} ($apiUrl): HTTP ${apiRes.status}');
                    }
                    final Map<String, dynamic> apiJson;
                    try {
                      apiJson =
                          jsonDecode(apiRes.body) as Map<String, dynamic>;
                    } catch (e) {
                      throw Exception(
                          'Quran text API returned invalid JSON from ${Uri.parse(apiUrl).host} ($apiUrl): $e');
                    }
                    final d = apiJson['data'] as List;

                    final arText = '${d[0]['text'] ?? ''}'.trim();
                    final trText = '${d[1]['text'] ?? ''}'.trim();
                    final audioUrls = collectAudioUrls(d[2]);
                    if (audioUrls.isEmpty) {
                      throw Exception(
                          'Audio for reciter ($reciterEd) not available on ayah $ref from ${Uri.parse(apiUrl).host} ($apiUrl).');
                    }

                    final audio = File('${tempDir.path}/ayah_${surah}_$i.mp3');
                    Object? audioFailure;
                    for (final audioUrl in audioUrls) {
                      try {
                        await downloadQuranAudio(audioUrl, audio);
                        audioFailure = null;
                        break;
                      } catch (e) {
                        audioFailure = e;
                        _setStatus(
                            'Recitation source failed for ${Uri.parse(audioUrl).host}; trying alternate verified HTTPS source...');
                      }
                    }
                    if (audioFailure != null ||
                        !audio.existsSync() ||
                        audio.lengthSync() == 0) {
                      final hosts = audioUrls
                          .map((u) => Uri.parse(u).host)
                          .toSet()
                          .join(', ');
                      throw Exception(
                          'Recitation audio download failed for $hosts ($audioUrls): ${audioFailure ?? 'empty file'}');
                    }

                    if (spoken != 'none' && d.length > 3) {
                      final extraUrls = collectAudioUrls(d[3]);
                      if (extraUrls.isNotEmpty) {
                        final extra = File('${tempDir.path}/ayah_${surah}_${i}_tr.mp3');
                        Object? extraFailure;
                        for (final extraUrl in extraUrls) {
                          try {
                            await downloadQuranAudio(extraUrl, extra);
                            extraFailure = null;
                            break;
                          } catch (e) {
                            extraFailure = e;
                          }
                        }
                        if (extraFailure != null ||
                            !extra.existsSync() ||
                            extra.lengthSync() == 0) {
                          final hosts = extraUrls
                              .map((u) => Uri.parse(u).host)
                              .toSet()
                              .join(', ');
                          throw Exception(
                              'Translation audio download failed for $hosts ($extraUrls): ${extraFailure ?? 'empty file'}');
                        }
                        final both = '${tempDir.path}/ayah_${surah}_${i}_both.mp3';
                        final r = await Process.run(FFmpegService.ffmpegPath, [
                          '-y',
                          '-i',
                          audio.path,
                          '-i',
                          extra.path,
                          '-filter_complex',
                          '[0:a]aresample=44100,aformat=channel_layouts=stereo[a];'
                              '[1:a]aresample=44100,aformat=channel_layouts=stereo[b];'
                              '[a][b]concat=n=2:v=0:a=1',
                          both,
                        ]);
                        if (r.exitCode == 0) {
                          await File(both).copy(audio.path);
                        }
                      }
                    }

                    final probe = await Process.run(FFmpegService.ffmpegPath, ['-i', audio.path]);
                    final m = RegExp(r'Duration: (\d+):(\d+):([\d.]+)').firstMatch('${probe.stderr}');
                    if (m == null) throw Exception('Could not read recitation audio duration.');
                    final len = int.parse(m[1]!) * 3600 +
                        int.parse(m[2]!) * 60 +
                        double.parse(m[3]!) +
                        0.8;

                    final silent = await HyperFramesService.renderHtmlToVideo(
                      htmlContent: buildQuranHtml(
                        arText,
                        trText,
                        len,
                        theme: theme,
                        showText: !editableC1,
                        badge: 'سورۃ $surah • آیت $i',
                      ),
                      durationSec: len,
                      width: 1080,
                      height: 1920,
                      fps: 30,
                      namePrefix: 'quran_${theme.id}',
                      onProgress: (msg, _) => _setStatus(msg),
                    );

                    final video = silent.replaceFirst(RegExp(r'\.\w+$'), '_tilawat.mp4');
                    final mux = await Process.run(FFmpegService.ffmpegPath, [
                      '-y',
                      '-i',
                      silent,
                      '-i',
                      audio.path,
                      '-map',
                      '0:v',
                      '-map',
                      '1:a',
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
                      video,
                    ]);
                    if (mux.exitCode != 0) throw Exception('Could not mux recitation into video.');
                    parts.add(video);

                    if (editableC1) {
                      final chunks = splitPhrases
                          ? AgentBrandService.splitAyahIntoTimedPhrases(
                              arabic: arText,
                              translation: trText,
                              startSec: timelineCursor,
                              durationSec: len,
                            )
                          : [
                              (
                                start: timelineCursor,
                                end: timelineCursor + len,
                                ar: arText,
                                tr: trText,
                              )
                            ];
                      for (var ci = 0; ci < chunks.length; ci++) {
                        final ch = chunks[ci];
                        if (dualTracks) {
                          c1Caps.add(CaptionItem(
                            id: 'quran_ar_${surah}_${i}_${ci}_$stamp',
                            startSec: ch.start,
                            endSec: ch.end,
                            text: ch.ar,
                          ));
                          if (ch.tr.isNotEmpty) {
                            c2Caps.add(CaptionItem(
                              id: 'quran_tr_${surah}_${i}_${ci}_$stamp',
                              startSec: ch.start,
                              endSec: ch.end,
                              text: ch.tr,
                            ));
                          }
                        } else {
                          c1Caps.add(CaptionItem(
                            id: 'quran_c1_${surah}_${i}_${ci}_$stamp',
                            startSec: ch.start,
                            endSec: ch.end,
                            text: ch.tr.isEmpty ? ch.ar : '${ch.ar}\n${ch.tr}',
                          ));
                        }
                      }
                    }
                    timelineCursor += len;
                  }
                } catch (_) {
                  try {
                    if (tempDir.existsSync()) {
                      tempDir.deleteSync(recursive: true);
                    }
                  } catch (_) {}
                  rethrow;
                }

                var result = parts.first;
                if (parts.length > 1) {
                  final list = File('${tempDir.path}/quran_list.txt');
                  await list.writeAsString(parts
                      .map((v) => "file '${v.replaceAll('\\', '/').replaceAll("'", r"'\''")}'")
                      .join('\n'));
                  result = parts.first.replaceFirst(RegExp(r'\.mp4$'), '_full.mp4');
                  final join = await Process.run(FFmpegService.ffmpegPath, [
                    '-y',
                    '-f',
                    'concat',
                    '-safe',
                    '0',
                    '-i',
                    list.path,
                    '-c:v',
                    'libx264',
                    '-pix_fmt',
                    'yuv420p',
                    '-c:a',
                    'aac',
                    result,
                  ]);
                  if (join.exitCode != 0) throw Exception('Could not join ayat clips.');
                }

                try {
                  if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
                } catch (_) {}

                _applyReelsShortsTemplate();
                await _addHyperFramesGraphicToTimeline(result, isGreenScreen: false);
                final insertStart = _clips.isNotEmpty ? _clips.last.startSec : 0.0;

                if (editableC1 && c1Caps.isNotEmpty) {
                  _pushHistory();
                  final shiftedC1 = [
                    for (final c in c1Caps)
                      CaptionItem(
                        id: c.id,
                        startSec: c.startSec + insertStart,
                        endSec: c.endSec + insertStart,
                        text: c.text,
                      )
                  ];
                  setState(() {
                    _captions
                      ..addAll(shiftedC1)
                      ..sort((x, y) => x.startSec.compareTo(y.startSec));
                    _rawCaptions
                      ..clear()
                      ..addAll(_buildRawBaseCaptions(_captions));
                    _captionStyle.isRtl = true;
                    _captionStyle.xPosition = 0.50;
                    _captionStyle.yPosition = dualTracks ? 0.44 : 0.50;
                    _captionStyle.fontSize = dualTracks ? 40.0 : 34.0;
                    _captionStyle.textColorHex = theme.textColor;
                    if (wordHighlight) {
                      _captionStyle.animationTemplate = 'word_glow';
                      _captionStyle.karaokeHighlightColorHex = '#FACC15';
                      _karaokeHighlightColor = '#FACC15';
                    }
                    _captionStyle.hasBackgroundBox = false;
                    _captionStyle.hasStroke = !theme.isLight;
                    _captionStyle.strokeColorHex = '#000000';
                    _captionStyle.strokeWidth = 2.0;
                    _applySmartFontForLanguage(_captionStyle, dualTracks ? 'ar' : 'ur');

                    if (dualTracks && c2Caps.isNotEmpty) {
                      final shiftedC2 = [
                        for (final c in c2Caps)
                          CaptionItem(
                            id: c.id,
                            startSec: c.startSec + insertStart,
                            endSec: c.endSec + insertStart,
                            text: c.text,
                          )
                      ];
                      var c2 = _findExtraCaptionTrack('C2');
                      if (c2 == null) {
                        c2 = CaptionTrackData.createExtra('C2',
                            languageCode: transEd.startsWith('en') ? 'en' : 'ur');
                        _extraCaptionTracks.add(c2);
                      }
                      c2.captions
                        ..addAll(shiftedC2)
                        ..sort((x, y) => x.startSec.compareTo(y.startSec));
                      c2.rawCaptions
                        ..clear()
                        ..addAll(_buildRawBaseCaptions(c2.captions));
                      c2.style.isVisible = true;
                      c2.style.xPosition = 0.50;
                      c2.style.yPosition = 0.62;
                      c2.style.fontSize = 30.0;
                      c2.style.textColorHex = theme.transColor;
                      c2.style.hasBackgroundBox = false;
                      _applySmartFontForLanguage(
                          c2.style, transEd.startsWith('en') ? 'en' : 'ur');
                    }
                    _activeCaptionTrackId = 'C1';
                    _captionListRev++;
                  });
                  await _syncCaptionFontPreview(trackId: null);
                }

                final recName = kQuranReciters[reciterEd]?.urduName ?? reciterEd;
                final trName = kQuranTranslations[transEd]?.urduName ?? transEd;
                _setStatus(
                    'Quran video ready! Theme #${theme.index} (${theme.urduName}) • Qari: $recName • Translation: $trName${editableC1 ? ' • Editable on C1' : ''}');
              })),

      // ==================== YOUTUBE, REELS, SEQUENCES & EXPORT ====================
      AgentTool('youtube_search', 'search YouTube videos by topic and return top 5 titles + URLs. args {query, count?:5}',
          (a) async {
            final q = ns(a['query']);
            if (q.isEmpty) throw Exception('Search query is empty.');
            final count = ni(a['count'], 5).clamp(1, 8);
            final r = await Process.run(
              AiToolsService.ytDlpPath,
              [
                'ytsearch$count:$q',
                '--flat-playlist',
                '--no-warnings',
                '--print',
                '%(title)s | %(duration_string)s | %(webpage_url)s',
              ],
              stdoutEncoding: utf8,
              stderrEncoding: utf8,
            ).timeout(const Duration(seconds: 25));
            if (r.exitCode != 0) {
              throw Exception('YouTube search failed: ${r.stderr}');
            }
            final lines = '${r.stdout}'
                .split('\n')
                .map((l) => l.trim())
                .where((l) => l.isNotEmpty)
                .toList();
            if (lines.isEmpty) return 'No videos found.';
            return [
              for (var i = 0; i < lines.length; i++) '${i + 1}. ${lines[i]}'
            ].join('\n');
          }),
      AgentTool('download_video', 'download a video URL (or ytsearch1:topic) and add to timeline. args {url, max_height?:1080}',
          (a) => done(() async {
                final path = await AiToolsService.downloadVideoUrl(
                  ns(a['url']),
                  maxHeight: a['max_height'] != null ? ni(a['max_height']) : null,
                  onProgress: (msg, _) => _setStatus(msg),
                );
                await _addMediaToTimeline(path);
              })),
      AgentTool('make_reel', 'create a short viral sequence from current video. args {title, start, end}',
          (a) => done(() => _createViralShortSequence(
                title: ns(a['title'], 'Viral Reel'),
                startSec: n(a['start']),
                endSec: n(a['end']),
              ))),
      AgentTool(
          'audio_reels',
          'create up to 5 new 9:16 sequences: original voice, animated background, EDITABLE title on Text Layer, EDITABLE captions on C1. args {reels:[{title,start,end}]}',
          (a) => done(() async {
                if (_clips.length != 1) {
                  throw Exception('Keep only the single uncut source video on V1 timeline.');
                }
                if (_captions.isEmpty) throw Exception('Generate C1 captions first.');
                final clip = _clips.first;
                final source = List<CaptionItem>.of(_captions);
                final style = _captionStyle.copy()
                  ..yPosition = 0.56
                  ..xPosition = 0.50
                  ..fontSize = 36.0;
                final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
                final out = await Directory('$home/Downloads/agent_reels').create(recursive: true);
                final stamp = DateTime.now().millisecondsSinceEpoch;
                final reels = ((a['reels'] as List?) ?? const []).take(5).toList();
                if (reels.isEmpty) throw Exception('Reels list is empty.');

                final titleFontPath = StudioFontManager.resolvePath('Noto Nastaliq Urdu') ??
                    StudioFontManager.resolvePath('Amiri Bold (Urdu/Arabic)') ??
                    _activeFontPath;
                final titleFontFam = titleFontPath != null
                    ? await StudioFontManager.loadFontFamily(titleFontPath)
                    : _loadedTextFontFamily;

                for (var i = 0; i < reels.length; i++) {
                  final from = n(reels[i]['start']);
                  final to = n(reels[i]['end']);
                  final len = to - from;
                  if (len < 5 || len > 95) {
                    throw Exception('Reel ${i + 1} length must be between 5 and 95 seconds.');
                  }
                  final titleText = ns(reels[i]['title'], 'Reel ${i + 1}');
                  _setStatus('Building Reel ${i + 1}/${reels.length}...');
                  final caps = <CaptionItem>[
                    for (final c in source)
                      if (c.endSec > from && c.startSec < to)
                        CaptionItem(
                          id: 'reel_${stamp}_${i}_${c.startSec}',
                          startSec: (c.startSec - from).clamp(0.0, len).toDouble(),
                          endSec: (c.endSec - from).clamp(0.0, len).toDouble(),
                          text: c.text,
                        )
                  ];
                  final visual = await HyperFramesService.renderHtmlToVideo(
                    htmlContent: buildReelHtml(titleText, const [], len, i, showTitle: false),
                    durationSec: len,
                    width: 1080,
                    height: 1920,
                    fps: 30,
                    namePrefix: 'reel',
                    onProgress: (msg, _) => _setStatus(msg),
                  );
                  final file = '${out.path}/reel_${stamp}_${i + 1}.mp4';
                  final sourceStart = math.max(0.0, from - clip.startSec + clip.trimStartSec);
                  final mux = await Process.run(FFmpegService.ffmpegPath, [
                    '-y',
                    '-i',
                    visual,
                    '-ss',
                    sourceStart.toStringAsFixed(3),
                    '-t',
                    len.toStringAsFixed(3),
                    '-i',
                    clip.path,
                    '-map',
                    '0:v',
                    '-map',
                    '1:a',
                    '-c:v',
                    'libx264',
                    '-pix_fmt',
                    'yuv420p',
                    '-c:a',
                    'aac',
                    '-shortest',
                    file,
                  ]);
                  if (mux.exitCode != 0) throw Exception('Reel ${i + 1}: could not mux voice.');
                  final reelClip = VideoClipItem(
                    id: 'reel_v1_${stamp}_$i',
                    path: file,
                    name: 'reel_${i + 1}.mp4',
                    startSec: 0,
                    durationSec: len,
                    trimStartSec: 0,
                    sourceDurationSec: len,
                  );
                  final titleLayerId = 'reel_title_${stamp}_$i';
                  final titleLayer = TimelineLayer(
                    id: titleLayerId,
                    type: 'text',
                    name: titleText,
                    content: titleText,
                    startSec: 0,
                    endSec: len,
                    position: 'top',
                    size: 56,
                    color: '#FFD54A',
                    fontPath: titleFontPath,
                    align: 'center',
                    textCase: 'normal',
                    letterSpacing: 0.0,
                    lineSpacing: 1.4,
                    bgOpacity: 0.45,
                    isBold: true,
                  );
                  _saveCurrentSequenceState();
                  setState(() {
                    _sequenceCounter++;
                    _sequences.add(_SequenceData(
                      id: 'seq_reel_${stamp}_$i',
                      name: 'Reel ${i + 1}',
                      clips: [reelClip],
                      selectedClipId: reelClip.id,
                      layers: [titleLayer],
                      layerStyles: {
                        titleLayerId: LayerStyle(
                          hasStroke: true,
                          strokeColor: '#000000',
                          strokeWidth: 2.5,
                        ),
                      },
                      layerFontFamilies: {
                        if (titleFontFam != null) titleLayerId: titleFontFam,
                      },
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
                _setStatus(
                    '${reels.length} reel sequences ready! Both Title and C1 Captions are editable.');
              })),
      AgentTool('switch_sequence', 'switch to another sequence by index (0-based) or name. args {index?, name?}',
          (a) => done(() async {
                int target = -1;
                if (a['index'] != null) {
                  target = ni(a['index'], -1);
                } else {
                  final name = ns(a['name']).toLowerCase();
                  target =
                      _sequences.indexWhere((s) => s.name.toLowerCase().contains(name));
                }
                if (target < 0 || target >= _sequences.length) {
                  throw Exception('Sequence not found.');
                }
                await _switchToSequence(target);
                _setStatus('Switched to ${_sequences[target].name}');
              })),
      AgentTool('export', 'open export dialog for current sequence. no args',
          (a) => done(_exportTimeline)),
      AgentTool('export_reel', 'export current sequence as 9:16 1080p MP4. no args',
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
      AgentTool('export_all_reels', 'export ALL Reel sequences one after another as 9:16 1080p MP4 in one go. no args',
          (a) => done(() async {
                _saveCurrentSequenceState();
                final reelIndices = <int>[
                  for (var i = 0; i < _sequences.length; i++)
                    if (_sequences[i].name.toLowerCase().contains('reel') ||
                        _sequences[i].aspectRatioMode == '9:16')
                      i
                ];
                if (reelIndices.isEmpty) {
                  throw Exception('No 9:16 Reel sequences found to export.');
                }
                var exported = 0;
                for (var k = 0; k < reelIndices.length; k++) {
                  if (!mounted || FFmpegService.isCancelRequested) break;
                  final seqIdx = reelIndices[k];
                  await _switchToSequence(seqIdx);
                  final out = await _executeSingleExportJob(
                    targetHeight: 1080,
                    chosenRatio: '9:16',
                    chosenFit: 'crop',
                    exportInOutOnly: false,
                    queuePrefix: '[Reel ${k + 1}/${reelIndices.length}] ',
                  );
                  if (out != null) exported++;
                }
                _setStatus(
                    'Batch export complete: $exported/${reelIndices.length} reels saved!');
              })),

      // ==================== MULTICAM SHOOT & PODCAST ====================
      AgentTool(
          'multicam_edit',
          'Full 2–4 camera video shoot / podcast editor: audio-syncs cameras (from given video_paths, Media Pool project videos, or file pickers), mixes audio, builds wide shot, auto-cuts active speakers (or creates stacked V1–V4 layers), and removes silence! args {video_paths?: [path1,path2,...], master_audio?, camera_count?: 2, use_project_videos?: true, mode?: v1_cuts|stacked_layers, remove_silence?: true, min_hold_sec?: 2.5}',
          (a) => done(() => _agentPodcast(
                cameraPaths: (a['video_paths'] as List?)?.map((e) => '$e').toList(),
                masterAudioOverride:
                    ns(a['master_audio']).isEmpty ? null : ns(a['master_audio']),
                cameraCount: ni(a['camera_count'], 2),
                useProjectVideos: nb(a['use_project_videos'], true),
                mode: ns(a['mode'], 'v1_cuts'),
                removeSilence: nb(a['remove_silence'], true),
                minHoldSec: n(a['min_hold_sec'], 2.5),
              ))),
      AgentTool('podcast_edit', 'host+guest 2-cam podcast edit with audio sync, wide shots & silence removal. args {remove_silence?:true, min_hold_sec?:2.5}',
          (a) => done(() => _agentPodcast(
                removeSilence: nb(a['remove_silence'], true),
                minHoldSec: n(a['min_hold_sec'], 2.5),
              ))),

      // ==================== NEXT-GEN AI POWER TOOLS (RETAKES, VISION, FULL POLISH, TOPIC-TO-VIDEO, THUMBNAIL, SEO, BRAND KIT, BGM/BEATS) ====================
      AgentTool(
          'remove_retakes',
          'Smart AI Retake & Filler-Word Cutter! Transcribes video (if needed), detects repeated/stumbled takes & filler words ("um/uh/اُم"), keeps only the final clean take, and ripple-cuts mistakes. args {remove_fillers?: true}',
          (a) => _agentRemoveRetakes(removeFillers: nb(a['remove_fillers'], true))),
      AgentTool(
          'analyze_video_vision',
          'Multimodal Gemini Vision Scene Analyzer! Visually inspects keyframes (even on 100% silent videos), scores shots, detects blurry/bad ranges, picks best thumbnail timestamp, and optionally auto-cuts bad shots & fixes color! args {auto_cut_bad?: false, auto_color?: false, sample_count?: 8, lang?: ur|en}',
          (a) => _agentAnalyzeVision(
                autoCutBad: nb(a['auto_cut_bad'], false),
                autoColor: nb(a['auto_color'], false),
                sampleCount: ni(a['sample_count'], 8),
                lang: ns(a['lang'], 'ur'),
              )),
      AgentTool(
          'full_video_polish',
          '1-Prompt Autonomous Full Video Edit! Runs Voice Noise Cleanup -> Silence Jump-Cut -> C1 Captions -> Smart Retake Cutter -> Viral Caption Preset + Auto Color -> Smart V2 B-Rolls + Synced Whoosh SFX! args {clean_audio?: true, remove_silence?: true, remove_retakes?: true, caption_preset?: urdu_nastaleeq|hormozi|capcut_neon, broll_count?: 4, add_sfx?: true}',
          (a) => _agentFullVideoPolish(
                cleanAudio: nb(a['clean_audio'], true),
                removeSilence: nb(a['remove_silence'], true),
                removeRetakes: nb(a['remove_retakes'], true),
                captionPreset: ns(a['caption_preset'], 'urdu_nastaleeq'),
                brollCount: ni(a['broll_count'], 4).clamp(0, 10),
                addSfx: nb(a['add_sfx'], true),
              )),
      AgentTool(
          'topic_to_video',
          'Zero-Footage Topic-to-Full-Video Documentary / Reel Maker! Writes script -> records AI neural voiceover -> fetches HD Stock (with Ken Burns) & HyperFrames cards -> joins scenes with Dissolve transitions, SFX & editable C1 captions! args {topic, scene_count?: 5, lang?: ur|en, gender?: male|female, ratio?: 9:16|16:9}',
          (a) => _agentTopicToVideo(
                topic: ns(a['topic']),
                sceneCount: ni(a['scene_count'], 5),
                lang: ns(a['lang'], 'ur'),
                gender: ns(a['gender'], 'male'),
                ratio: ns(a['ratio'], '9:16'),
              )),
      AgentTool(
          'generate_thumbnail',
          'AI Viral YouTube Thumbnail / Reels Cover Maker! Picks sharpest expressive frame with Gemini Vision, creates AI subject cutout with rim glow, adds bold Urdu/English hook text, saves PNG & opens in Image Studio. args {headline?, subtitle?, sec?, cutout_subject?: true, portrait?: false, style?: viral_yellow|crimson_alert|neon_cyber|islamic_gold|clean_pro, open_in_studio?: true}',
          (a) => _agentGenerateThumbnail(
                headline: a['headline'] != null ? ns(a['headline']) : null,
                subtitle: ns(a['subtitle']),
                atSec: a['sec'] != null ? n(a['sec']) : null,
                cutoutSubject: nb(a['cutout_subject'], true),
                portrait: nb(a['portrait'], false),
                style: ns(a['style'], 'viral_yellow'),
                openInStudio: nb(a['open_in_studio'], true),
              )),
      AgentTool(
          'youtube_seo_package',
          'Generate YouTube Chapters (also added as timeline markers!), 5 Viral Titles, SEO Description & Tags. args {lang?: ur|en}',
          (a) => _agentYouTubeSeoPackage(lang: ns(a['lang'], 'ur'))),
      AgentTool(
          'list_brand_kits',
          'list saved Channel Brand Kits. no args',
          (a) async {
            final kits = AgentBrandService.loadAllKits();
            if (kits.isEmpty) return 'No saved Brand Kits yet.';
            return kits
                .map((k) =>
                    '• ${k.name}: font=${k.captionFont}, preset=${k.captionPreset}, lut=${k.lutId ?? 'none'}, logo=${k.logoPath ?? k.watermarkText ?? 'none'}')
                .join('\n');
          }),
      AgentTool(
          'save_brand_kit',
          'save current font, caption preset, colors, LUT, aspect ratio, logo/watermark & optional intro/outro as a reusable Channel Brand Kit. args {name?: "My Channel", logo_path?, watermark_text?, intro_video_path?, outro_video_path?}',
          (a) => _agentSaveBrandKit(
                name: ns(a['name'], 'My Channel'),
                logoPath: a['logo_path'] != null ? ns(a['logo_path']) : null,
                watermarkText:
                    a['watermark_text'] != null ? ns(a['watermark_text']) : null,
                introVideoPath:
                    a['intro_video_path'] != null ? ns(a['intro_video_path']) : null,
                outroVideoPath:
                    a['outro_video_path'] != null ? ns(a['outro_video_path']) : null,
              )),
      AgentTool(
          'apply_brand_kit',
          'apply a saved Channel Brand Kit (font, caption style, LUT, logo/watermark, cinematic bars, outro) in 1 click! args {name?}',
          (a) => _agentApplyBrandKit(
                name: a['name'] != null ? ns(a['name']) : null,
              )),
      AgentTool(
          'add_bgm_and_beats',
          'add background audio / Islamic vocal hum / ambient pad on A2 with Auto-Ducking under speech, plus optional Beat-Sync V1 cuts! args {audio_path?, style?: islamic_hum|ambient_pad|cinematic_pulse|lofi_beat|picker, auto_duck?: true, beat_sync_cuts?: false, beats_per_cut?: 4, bpm?: 90}',
          (a) => _agentAddBgmAndBeats(
                audioPath: a['audio_path'] != null ? ns(a['audio_path']) : null,
                style: ns(a['style'], 'islamic_hum'),
                autoDuck: nb(a['auto_duck'], true),
                beatSyncCuts: nb(a['beat_sync_cuts'], false),
                beatsPerCut: ni(a['beats_per_cut'], 4),
                bpm: n(a['bpm'], 90.0),
              )),

      // ==================== STOCK VIDEOS, MOTION TEXT (276+), TICKER STRIP (پٹی), STICKERS & ONLINE OPEN-SOURCE AI VIDEO ====================
      AgentTool(
          'search_stock_videos',
          'Search free stock videos across Mixkit, Pexels, Pixabay, Coverr, Wikimedia, Archive.org & NASA! Returns matching clips with titles, sources, durations & download URLs. args {query, source?: all|mixkit|pexels|pixabay|coverr|wikimedia|archive|nasa, orientation?: all|landscape|portrait, count?: 6}',
          (a) async {
            final q = ns(a['query']);
            if (q.isEmpty) throw Exception('Search query is required.');
            final src = ns(a['source'], 'all');
            final orient = ns(a['orientation'], 'all');
            final cnt = ni(a['count'], 6).clamp(1, 15);
            _setStatus('Searching stock videos for "$q"...');
            final items = await StockVideoService.searchVideos(
              query: q,
              source: src,
              orientation: orient,
              page: 1,
            );
            if (items.isEmpty) {
              return 'No stock videos found for "$q". Try simpler English keywords or add free Pexels/Pixabay keys in Video tab.';
            }
            final lines = <String>[];
            for (int i = 0; i < items.length && i < cnt; i++) {
              final it = items[i];
              lines.add(
                  '${i + 1}. [${it.source}] ${it.title} (${it.resolutionLabel}, ${it.durationLabel}) -> ${it.downloadUrl}');
            }
            _setStatus('Found ${items.length} stock videos for "$q"');
            return lines.join('\n');
          }),
      AgentTool(
          'add_stock_video',
          'Search & download a real HD/4K free stock video (Mixkit/Pexels/Pixabay/Coverr/Wikimedia/Archive/NASA) and add it directly onto V1 Timeline or V2 B-Roll Overlay! args {query, target?: v1|v2, start?, duration?, source?: all|mixkit|pexels|pixabay|coverr|wikimedia|archive|nasa, orientation?: all|landscape|portrait, quality?: 480p|720p|1080p|2k|4k}',
          (a) => done(() async {
                final q = ns(a['query']);
                if (q.isEmpty) throw Exception('Stock video query is required.');
                final target = ns(a['target'], _clips.isEmpty ? 'v1' : 'v2').toLowerCase();
                final src = ns(a['source'], 'all');
                final orient = ns(
                  a['orientation'],
                  _aspectRatioMode == '9:16' ? 'portrait' : 'all',
                );
                final qual = ns(a['quality'], '1080p');
                _setStatus('Searching stock videos for "$q"...');
                final items = await StockVideoService.searchVideos(
                  query: q,
                  source: src,
                  orientation: orient,
                  page: 1,
                );
                if (items.isEmpty) {
                  throw Exception('No stock videos found for "$q".');
                }
                final chosen = items.first;
                final localPath = await StockVideoService.downloadStockVideo(
                  chosen,
                  quality: qual,
                  onProgress: (msg, _) => _setStatus(msg),
                );
                await _addVideoToTimelineTarget(
                  localPath,
                  asOverlayV2: target == 'v2',
                  startAtSec: a['start'] != null ? n(a['start']) : null,
                  maxDurationSec: a['duration'] != null ? n(a['duration']) : null,
                );
              })),
      AgentTool(
          'add_animated_text',
          'Add any of 276+ animated Motion Text titles (Lower Thirds, Name Cards, Chapter Reveals, Start/Intro Screens, End Screens, Kinetic, Typewriter, Neon/Glitch, Promo)! args {text, subtitle?, badge?, preset?: lower_third|name_tag|chapter|intro|outro|kinetic|reveal|fx|promo|preset_id, start?, duration?: 5}',
          (a) => done(() async {
                final txt = ns(a['text']);
                if (txt.isEmpty) throw Exception('Text is required.');
                final presetQuery = ns(a['preset'], 'lower_third').toLowerCase();
                final isUrdu = TextMotionRenderer.hasRtlChars(txt);
                TextMotionPreset? chosen = TextMotionLibrary.byId(presetQuery);
                if (chosen == null) {
                  final byCat = TextMotionLibrary.filter(category: presetQuery);
                  if (byCat.isNotEmpty) {
                    chosen = byCat.firstWhere(
                      (p) => p.isRtl == isUrdu,
                      orElse: () => byCat.first,
                    );
                  }
                }
                if (chosen == null) {
                  final bySearch = TextMotionLibrary.filter(query: presetQuery);
                  if (bySearch.isNotEmpty) {
                    chosen = bySearch.firstWhere(
                      (p) => p.isRtl == isUrdu,
                      orElse: () => bySearch.first,
                    );
                  }
                }
                chosen ??= TextMotionLibrary.byId(
                  isUrdu ? 'l3_urdu_shahi' : 'l3_corporate_cyan',
                )!;
                await _applyOrAddMotionTextPreset(
                  chosen,
                  applyToSelected: false,
                  textOverride: txt,
                  subtitleOverride: a['subtitle'] != null ? ns(a['subtitle']) : null,
                  badgeOverride: a['badge'] != null ? ns(a['badge']) : null,
                  startAtSec: a['start'] != null ? n(a['start']) : null,
                  durationSec: a['duration'] != null ? n(a['duration']) : 5.0,
                );
              })),
      AgentTool(
          'add_ticker_strip',
          'Add a Scrolling News Ticker Strip (پٹی) on bottom or top edge! Automatically scrolls Right-to-Left for Urdu and Left-to-Right for English (or override direction). args {text, badge?: "تازہ ترین"|"BREAKING", direction?: auto|rtl|ltr, position?: bottom|top, speed?: 165, style?: preset_id, start?, duration?}',
          (a) => done(() async {
                final txt = ns(a['text']);
                if (txt.isEmpty) throw Exception('Ticker strip text is required.');
                final isUrdu = TextMotionRenderer.hasRtlChars(txt);
                final styleKey = ns(a['style']);
                final pr = TextMotionLibrary.byId(styleKey) ??
                    TextMotionLibrary.byId(
                      isUrdu ? 'tk_urdu_breaking' : 'tk_en_breaking_red',
                    )!;
                await _applyOrAddMotionTextPreset(
                  pr,
                  applyToSelected: false,
                  textOverride: txt,
                  badgeOverride: a['badge'] != null
                      ? ns(a['badge'])
                      : (isUrdu ? 'تازہ ترین' : 'BREAKING'),
                  directionOverride: ns(a['direction'], 'auto'),
                  positionOverride: ns(a['position'], 'bottom'),
                  speedOverride: n(a['speed'], 165.0).clamp(50.0, 400.0),
                  startAtSec: a['start'] != null ? n(a['start']) : null,
                  durationSec: a['duration'] != null ? n(a['duration']) : null,
                );
              })),
      AgentTool(
          'add_sticker',
          'Add a Live-Editable HD Vector Sticker (Subscribe, Subscribe Now, Sale Now, Buy Now, New Arrival, Mega Sale, Instagram/Social, Arrows, Viral, Islamic/Urdu) onto V2 Timeline! args {sticker, text?, subtitle?, animate?: pop|pulse|slide|none, position?: top_right|top_left|bottom_right|bottom_left|center, size?: 230, start?, duration?: 4}',
          (a) => done(() async {
                final key = ns(a['sticker'], 'subscribe').toLowerCase();
                StudioStickerPreset? found = StudioStickerLibrary.byId(key);
                if (found == null) {
                  final matches = StudioStickerLibrary.filter(query: key);
                  found = matches.isNotEmpty
                      ? matches.first
                      : StudioStickerLibrary.allStickers.first;
                }
                final customTxt = ns(a['text']);
                final customSub = ns(a['subtitle']);
                final pngPath = await StickerRenderer.renderStickerToPngFile(
                  found,
                  customText: customTxt.isNotEmpty ? customTxt : null,
                  customSubText: customSub.isNotEmpty ? customSub : null,
                );
                final pos = ns(a['position'], 'top_right').toLowerCase();
                final (double xp, double yp) = switch (pos) {
                  'top_left' => (0.20, 0.20),
                  'bottom_left' => (0.22, 0.80),
                  'bottom_right' => (0.78, 0.80),
                  'center' => (0.50, 0.50),
                  _ => (0.78, 0.20),
                };
                await _addStickerPngToTimeline(
                  pngPath,
                  label: customTxt.isNotEmpty ? customTxt : found.name,
                  animMode: ns(a['animate'], found.defaultAnim),
                  stickerPreset: found,
                  customPrimaryText: customTxt.isNotEmpty ? customTxt : null,
                  customSecondaryText: customSub.isNotEmpty ? customSub : null,
                  startAtSec: a['start'] != null ? n(a['start']) : null,
                  durationSec: n(a['duration'], 4.0),
                  xPos: xp,
                  yPos: yp,
                  size: ni(a['size'], 230).clamp(80, 600),
                );
              })),
      AgentTool(
          'add_audio_spectrum',
          'Add an Audio-Reactive Spectrum Visualizer (20 designs: rounded bars, mirror bars, circle ring, square LED, floating dots, smooth wave, tall analyzer, mini pill, gold, rainbow, pulse rings, voice ECG) linked to the active audio/video track! args {style?: rounded_bars|mirror_bars|circle_bars|circle_mirror|square_led|dots_wave|dot_matrix|smooth_wave|mountain_fill|tall_bars|mini_pill|circle_dots|circle_wave|capsule_mirror|rainbow_bars|royal_gold|fire_bars|cyber_spike|pulse_rings|voice_ecg, color1?, color2?, position?: bottom|center|top, size?, start?, duration?}',
          (a) => done(() async {
                final q = ns(a['style'], 'rounded_bars').toLowerCase();
                AudioSpectrumPreset? found = AudioSpectrumLibrary.byId(q) ??
                    AudioSpectrumLibrary.byId('spec_$q');
                if (found == null) {
                  final matches = AudioSpectrumLibrary.allPresets.where((p) =>
                      p.styleKind.toLowerCase().contains(q) ||
                      p.name.toLowerCase().contains(q) ||
                      p.category.toLowerCase().contains(q));
                  found = matches.isNotEmpty
                      ? matches.first
                      : AudioSpectrumLibrary.allPresets.first;
                }
                final pos = ns(a['position'], '').toLowerCase();
                final double? yp = switch (pos) {
                  'top' => 0.18,
                  'center' => 0.50,
                  'bottom' => 0.80,
                  _ => null,
                };
                await _addAudioSpectrumToTimeline(
                  found,
                  color1Override:
                      ns(a['color1']).isNotEmpty ? ns(a['color1']) : null,
                  color2Override:
                      ns(a['color2']).isNotEmpty ? ns(a['color2']) : null,
                  startAtSec: a['start'] != null ? n(a['start']) : null,
                  durationSec: a['duration'] != null ? n(a['duration']) : null,
                  yPos: yp,
                  size: a['size'] != null ? ni(a['size'], found.defaultSize).clamp(120, 1080) : null,
                );
              })),
      AgentTool(
          'apply_video_effect',
          'Apply any of the 34 Pro Video Effects (35mm Film Grain, 16mm Vintage, VHS, Super 8mm, Dreamy Halation Glow, Golden Hour, Warm Light Leak, Anamorphic Flare, RGB Split, Cyber Glitch, CCTV, Night Vision, CRT Scanlines, Action Shake, DSLR Vignette, Tilt-Shift, Dreamy Edge Blur, Ultra HDR, Noir B&W, Comic Sketch, Thermal, Negative, Duotone, Teal & Orange, Moody Rain, Horror Cold, Royal Gold) + optional stackable Film Grain! args {effect: none|fx_film_grain_35mm|fx_vhs_retro|..., intensity?: 0.80, film_grain?: 0.0..1.0}',
          (a) => done(() async {
                final raw = ns(a['effect'], 'none').toLowerCase();
                String resolvedId = 'none';
                if (raw != 'none' && raw != 'reset' && raw != 'clear') {
                  final byId = VideoEffectLibrary.byId(raw) ??
                      VideoEffectLibrary.byId('fx_$raw');
                  if (byId != null) {
                    resolvedId = byId.id;
                  } else {
                    final matches = VideoEffectLibrary.filter(query: raw);
                    resolvedId = matches.isNotEmpty
                        ? matches.first.id
                        : 'fx_film_grain_35mm';
                  }
                }
                _pushHistory();
                setState(() {
                  _activeVideoEffect = resolvedId;
                  if (a['intensity'] != null) {
                    _videoEffectIntensity = n(a['intensity'], 0.80).clamp(0.10, 1.0);
                  }
                  if (a['film_grain'] != null) {
                    _filmGrain = n(a['film_grain'], 0.0).clamp(0.0, 1.0);
                  }
                  _colorBeforeAfter = false;
                  final pr = VideoEffectLibrary.byId(resolvedId);
                  _statusMessage = pr != null
                      ? 'Applied Video Effect: ${pr.name} (${(_videoEffectIntensity * 100).round()}%)'
                      : 'Video Effect reset to Original.';
                  _showStatusCard = true;
                });
              })),
      AgentTool(
          'stabilize_video',
          'Stabilize a shaky handheld video clip on V1 using 2-pass vidstab / deshake! args {strength?: light|medium|strong|tripod, borders?: zoom|keep, replace?: true}',
          (a) => done(() async {
                final strength = ns(a['strength'], 'medium').toLowerCase();
                final borders = ns(a['borders'], 'zoom').toLowerCase();
                final replace = nb(a['replace'], true);
                await _runStabilizeActiveVideo(
                  strengthOverride: const ['light', 'medium', 'strong', 'tripod']
                          .contains(strength)
                      ? strength
                      : 'medium',
                  borderModeOverride: borders == 'keep' ? 'keep' : 'zoom',
                  replaceClipOverride: replace,
                );
              })),
      AgentTool(
          'pro_speed_ramp',
          'Apply Pro Velocity Speed Ramping to active video clip! args {preset?: hero|bullet|montage|jump_in|slow_out|flash_burst, keep_audio?: true, replace?: true}',
          (a) => done(() async {
                final clip = targetClip(a);
                final out = await ProStudioService.applySpeedRamp(
                  clip.path,
                  presetId: ns(a['preset'], 'hero'),
                  keepAudio: nb(a['keep_audio'], true),
                  onStatus: _setStatus,
                );
                if (nb(a['replace'], true)) {
                  await _replaceClipInTimeline(clip, out, autoPlay: true);
                } else {
                  await _addMediaToTimeline(out, autoPlay: true);
                }
              })),
      AgentTool(
          'pro_optical_flow_slowmo',
          'Render smooth 60fps Optical Flow / AI Slow-Motion on active video clip! args {speed?: 0.5|0.25|1.0, fps?: 60|120, optical_flow?: true}',
          (a) => done(() async {
                final clip = targetClip(a);
                final out = await ProStudioService.applyOpticalFlowSlowMo(
                  clip.path,
                  speed: n(a['speed'], 0.5).clamp(0.25, 1.0),
                  targetFps: ni(a['fps'], 60).clamp(30, 120),
                  opticalFlow: nb(a['optical_flow'], true),
                  onStatus: _setStatus,
                );
                await _replaceClipInTimeline(clip, out, autoPlay: true);
              })),
      AgentTool(
          'pro_upscale_denoise',
          'Upscale & denoise low-light/soft video to crisp 1080p, 2K, or 4K! args {height?: 1080|1440|2160, denoise?: off|light|medium|strong, sharpen?: 0.65}',
          (a) => done(() async {
                final clip = targetClip(a);
                final out = await ProStudioService.upscaleAndDenoise(
                  clip.path,
                  targetHeight: ni(a['height'], 1080).clamp(720, 2160),
                  denoiseLevel: ns(a['denoise'], 'medium'),
                  sharpenStrength: n(a['sharpen'], 0.65).clamp(0.0, 1.5),
                  onStatus: _setStatus,
                );
                await _replaceClipInTimeline(clip, out, autoPlay: true);
              })),
      AgentTool(
          'pro_censor_blur',
          'Blur, pixel-mosaic, or black-bar a face, license plate, or logo region on active clip! args {mode?: blur|mosaic|black_bar, x?: 0.5, y?: 0.36, w?: 0.22, h?: 0.22, start?, end?}',
          (a) => done(() async {
                final clip = targetClip(a);
                final out = await ProStudioService.applyCensorRegion(
                  clip.path,
                  mode: ns(a['mode'], 'blur'),
                  xNorm: n(a['x'], 0.5).clamp(0.05, 0.95),
                  yNorm: n(a['y'], 0.36).clamp(0.05, 0.95),
                  wNorm: n(a['w'], 0.22).clamp(0.05, 0.85),
                  hNorm: n(a['h'], 0.22).clamp(0.05, 0.85),
                  startSec: a['start'] != null ? n(a['start']) : null,
                  endSec: a['end'] != null ? n(a['end']) : null,
                  onStatus: _setStatus,
                );
                await _replaceClipInTimeline(clip, out, autoPlay: true);
              })),
      AgentTool(
          'pro_master_audio',
          'Master clip audio with 10-Band EQ, Compressor, De-Esser & YouTube -14 LUFS Loudness Normalization (lossless video copy)! args {preset?: youtube_podcast|radio_deep|vocal_presence|music_master|bass_boost, lufs?: -14}',
          (a) => done(() async {
                final clip = targetClip(a);
                final out = await ProStudioService.masterVideoAudio(
                  clip.path,
                  presetId: ns(a['preset'], 'youtube_podcast'),
                  targetLufs: n(a['lufs'], -14.0).clamp(-24.0, -8.0),
                  onStatus: _setStatus,
                );
                await _replaceClipInTimeline(clip, out, autoPlay: true);
              })),
      AgentTool(
          'pro_detect_scenes',
          'Auto-detect scene cuts in active video clip and either add Timeline Markers or Auto-Split V1! args {threshold?: 0.35, split_clips?: false}',
          (a) => done(() async {
                final clip = targetClip(a);
                final cuts = await ProStudioService.detectScenes(
                  clip.path,
                  threshold: n(a['threshold'], 0.35).clamp(0.10, 0.80),
                  onStatus: _setStatus,
                );
                if (cuts.isEmpty) {
                  _setStatus('No major scene cuts detected.');
                  return;
                }
                _applyDetectedScenes(cuts, splitClips: nb(a['split_clips'], false));
              })),
      AgentTool(
          'pro_reverse_or_loop',
          'Reverse video, create a Boomerang bounce, or Seamless Crossfade Loop! args {mode?: reverse|boomerang|seamless_loop, cycles?: 2, reverse_audio?: true}',
          (a) => done(() async {
                final clip = targetClip(a);
                final out = await ProStudioService.createReverseOrLoop(
                  clip.path,
                  mode: ns(a['mode'], 'reverse'),
                  includeAudio: nb(a['reverse_audio'], true),
                  loopCount: ni(a['cycles'], 2).clamp(1, 6),
                  onStatus: _setStatus,
                );
                await _replaceClipInTimeline(clip, out, autoPlay: true);
              })),
      AgentTool(
          'pro_generate_chapters',
          'Generate YouTube Timestamp Chapters & Description from Markers, Clips, or Captions!',
          (a) async {
            final txt = ProStudioService.generateYoutubeChaptersAndDescription(
              markers: _markers,
              captions: _captions,
              clips: _clips,
              projectTitle: _activePreviewClip?.name ?? _activeSequenceName,
            );
            await Clipboard.setData(ClipboardData(text: txt));
            _setStatus('Generated & copied YouTube Chapters to Clipboard!');
            return txt;
          }),
      AgentTool(
          'generate_ai_video',
          'Generate an AI Video ONLINE using free open-source cloud models (Wan 2.1, LTX-Video, CogVideoX, HunyuanVideo, or Instant Online AI Cinema — ZERO local PC GPU load!) and add to V1 or V2! args {prompt, model?: auto|ltx_video|wan21|cogvideox|hunyuan|hf_router|online_cinema, ratio?: 16:9|9:16|1:1, duration?: 5, target?: v1|v2, motion?: zoom_in|zoom_out|pan_left|pan_right|drone_rise}',
          (a) => done(() async {
                final prompt = ns(a['prompt']);
                if (prompt.isEmpty) throw Exception('Video prompt is required.');
                final res = await OnlineAiVideoService.generateVideo(
                  prompt: prompt,
                  modelId: ns(a['model'], 'auto'),
                  aspectRatio: ns(
                    a['ratio'],
                    _aspectRatioMode == '9:16'
                        ? '9:16'
                        : (_aspectRatioMode == '1:1' ? '1:1' : '16:9'),
                  ),
                  durationSec: ni(a['duration'], 5).clamp(3, 10),
                  cameraMotion: ns(a['motion'], 'zoom_in'),
                  allowCinemaFallback: true,
                  onProgress: (msg, _) => _setStatus(msg),
                );
                final target =
                    ns(a['target'], _clips.isEmpty ? 'v1' : 'v2').toLowerCase();
                await _addVideoToTimelineTarget(
                  res.filePath,
                  asOverlayV2: target == 'v2',
                );
                _setStatus('${res.detailNote} -> ${p.basename(res.filePath)}');
              })),
      AgentTool(
          'news_article_highlight',
          'Create an animated documentary News Article / Newspaper Cutout video with a sweeping highlighter marker strip (پٹی ہائی لائٹ) & 3D zoom on any line (English or Urdu RTL) and add to V2 overlay or V1! args {highlight, url?, headline?, body?, source?, badge?, date?, theme?: classic_newspaper|modern_web|dark_breaking|vintage_archive|urdu_akhbar, color?: yellow|red|green|cyan|orange|#HEX, motion?: cinematic_3d_zoom|smooth_zoom_focus|gentle_pan|static_clean, duration?: 5, ratio?: 16:9|9:16|1:1, target?: v1|v2, start_sec?, sfx?: true, dim_unselected?: true}',
          (a) => done(() async {
                final url = ns(a['url']);
                var source = ns(a['source']);
                var headline = ns(a['headline']);
                var body = ns(a['body']);
                var dateText = ns(a['date']);
                var badge = ns(a['badge'], 'BREAKING NEWS');

                if (url.isNotEmpty) {
                  _setStatus('Fetching news article from URL...');
                  final fetched =
                      await NewsArticleHighlightService.fetchArticleFromUrl(
                          url);
                  if (source.isEmpty) source = fetched.sourceName;
                  if (headline.isEmpty) headline = fetched.headline;
                  if (body.isEmpty) body = fetched.bodyText;
                  if (dateText.isEmpty) dateText = fetched.dateText;
                }

                final rawHighlight = a['highlight'];
                final phrases = <String>[];
                if (rawHighlight is List) {
                  for (final item in rawHighlight) {
                    final s = '$item'.trim();
                    if (s.isNotEmpty) phrases.add(s);
                  }
                } else {
                  final s = ns(rawHighlight);
                  if (s.isNotEmpty) {
                    phrases.addAll(
                      s
                          .split(RegExp(r'[\n|]+'))
                          .map((e) => e.trim())
                          .where((e) => e.isNotEmpty),
                    );
                  }
                }

                if (headline.isEmpty && phrases.isNotEmpty) {
                  headline = phrases.first;
                }
                if (headline.isEmpty && body.isEmpty) {
                  throw Exception(
                      'Provide a news URL, headline, body, or highlight line.');
                }
                if (phrases.isEmpty) {
                  phrases.add(headline);
                }

                final isUrduText = RegExp(r'[\u0600-\u06FF]')
                    .hasMatch('$headline $body ${phrases.join(' ')}');
                if (source.isEmpty) {
                  source = isUrduText ? 'روزنامہ خبریں' : 'BREAKING NEWS';
                }
                final theme = ns(
                  a['theme'],
                  isUrduText ? 'urdu_akhbar' : 'classic_newspaper',
                );

                final ratio = ns(
                  a['ratio'],
                  _aspectRatioMode == '9:16'
                      ? '9:16'
                      : (_aspectRatioMode == '1:1' ? '1:1' : '16:9'),
                );

                final cfg = NewsArticleHighlightConfig(
                  sourceName: source,
                  categoryBadge: badge,
                  dateText: dateText,
                  headline: headline,
                  bodyText: body,
                  highlightPhrases: phrases,
                  theme: theme,
                  highlightColorHex: ns(a['color'], 'yellow'),
                  cameraStyle: ns(a['motion'], 'cinematic_3d_zoom'),
                  dimUnselected: nb(a['dim_unselected'], true),
                  includeMarkerSfx: nb(a['sfx'], true),
                  aspectRatio: ratio,
                  durationSec: n(a['duration'], 5.0).clamp(3.0, 12.0),
                  fps: ni(a['fps'], 30).clamp(24, 60),
                );

                final outPath = await NewsArticleHighlightService.renderVideo(
                  config: cfg,
                  onProgress: (msg, _) => _setStatus(msg),
                );

                final target =
                    ns(a['target'], _clips.isEmpty ? 'v1' : 'v2').toLowerCase();
                final startAt =
                    a['start_sec'] != null ? n(a['start_sec']) : null;
                await _addVideoToTimelineTarget(
                  outPath,
                  asOverlayV2: target == 'v2',
                  startAtSec: startAt,
                );
                _setStatus(
                    'News Article Highlight added to ${target == "v2" ? "V2 Overlay" : "V1"}: "${phrases.first}"');
              })),
    ];
  }

  void _openAgent({String? initialPrompt}) {
    if (_agentWindow != null) return _closeAgent();
    _agentWindow = OverlayEntry(
      builder: (_) => AgentPanel(
        tools: _agentTools(),
        readState: _agentState,
        readStatus: () => _statusMessage,
        onCancel: _handleCancelActiveAiTask,
        onClose: _closeAgent,
        initialPrompt: initialPrompt,
        incomingPrompt: _agentIncomingPrompt,
      ),
    );
    Overlay.of(context).insert(_agentWindow!);
  }

  void _sendFixListToAgent(String prompt) {
    _vibeFeedback.setAnnotating(false);
    if (_agentWindow != null) {
      _agentIncomingPrompt.value = prompt;
    } else {
      _openAgent(initialPrompt: prompt);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Fix list sent to AI Agent — review & press Send'),
          duration: Duration(seconds: 3),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _closeAgent() {
    _agentWindow?.remove();
    _agentWindow = null;
    _agentIncomingPrompt.value = null;
  }
}

OverlayEntry? _agentWindow;
final ValueNotifier<String?> _agentIncomingPrompt = ValueNotifier<String?>(null);
