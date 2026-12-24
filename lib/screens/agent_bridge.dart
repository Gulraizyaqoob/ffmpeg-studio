// ignore_for_file: invalid_use_of_protected_member
part of 'home_screen.dart';

extension AgentBridge on _HomeScreenState {
  /// Compact, rich snapshot of the entire editor state so Gemini replies fast & accurately.
  String _agentState() {
    final b = StringBuffer();
    b.writeln(
        'Sequence: $_activeSequenceName (${_activeSequenceIndex + 1}/${_sequences.length}) | Aspect: $_aspectRatioMode ($_aspectFitMode) | Playhead: ${_currentSec.toStringAsFixed(2)}s | End: ${_playableTimelineEndSec.toStringAsFixed(2)}s');
    if (_sequences.length > 1) {
      b.writeln(
          'All Sequences: ${[for (var i = 0; i < _sequences.length; i++) '$i:${_sequences[i].name}'].join(', ')}');
    }
    b.writeln('Clips (${_clips.length}):');
    for (var i = 0; i < _clips.length; i++) {
      final c = _clips[i];
      final sel = c.id == _selectedClipId ? ' [SELECTED]' : '';
      final mute = c.isAudioMuted ? ' [MUTED]' : '';
      final spd = (c.speed - 1.0).abs() > 0.01 ? ' [${c.speed.toStringAsFixed(2)}x]' : '';
      b.writeln(
          '  #$i ${c.name}: ${c.startSec.toStringAsFixed(2)}s..${c.endSec.toStringAsFixed(2)}s (len ${c.durationSec.toStringAsFixed(2)}s)$spd$mute$sel');
    }
    final realLayers = _layers
        .where((l) => l.type != 'empty_video' && l.type != 'empty_audio')
        .toList();
    if (realLayers.isNotEmpty) {
      b.writeln('Layers (${realLayers.length}):');
      for (final l in realLayers.take(25)) {
        final sel = l.id == _selectedLayerId ? ' [SELECTED]' : '';
        b.writeln(
            '  [${l.type}] "${l.name}": ${l.startSec.toStringAsFixed(1)}s..${l.endSec.toStringAsFixed(1)}s$sel');
      }
    }
    if (_markers.isNotEmpty) {
      b.writeln(
          'Markers: ${_markers.take(15).map((m) => '${m.timeSec.toStringAsFixed(1)}s:${m.label}').join(', ')}');
    }
    b.writeln(
        'Caption Track: $_activeCaptionTrackId | C1 count: ${_captions.length} | Extra tracks: ${_extraCaptionTracks.map((t) => '${t.id}(${t.languageCode},${t.captions.length})').join(', ')} | Font: ${_captionStyle.fontPresetName} (${_captionStyle.fontSize.round()}px, y=${_captionStyle.yPosition.toStringAsFixed(2)})');
    b.writeln(
        'Color: preset=$_selectedColorPreset b=${_brightness.toStringAsFixed(2)} c=${_contrast.toStringAsFixed(2)} s=${_saturation.toStringAsFixed(2)} w=${_colorWarmth.toStringAsFixed(2)} lut=${_selectedBuiltInLutId ?? 'none'} | Fades: in=${_fadeInSec}s out=${_fadeOutSec}s | Bars=$_cinematicBarsEnabled | Vol=${_volume.round()}%');

    if (_captions.isNotEmpty) {
      b.writeln('C1 Captions:');
      if (_captions.length <= 120) {
        for (var i = 0; i < _captions.length; i++) {
          final c = _captions[i];
          b.writeln(
              '#$i [${c.startSec.toStringAsFixed(1)}-${c.endSec.toStringAsFixed(1)}] ${c.text.replaceAll('\n', ' / ')}');
        }
      } else {
        // Group dense captions into ~10s blocks so Gemini reads long videos quickly with exact timestamps.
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
            if (count >= 280) {
              b.writeln('... (${_captions.length} total captions)');
              break;
            }
          }
          blockEnd = c.endSec;
          buf.write('${c.text.replaceAll('\n', ' ')} ');
        }
        if (buf.isNotEmpty && count < 280) {
          b.writeln(
              '[${blockStart.toStringAsFixed(1)}-${blockEnd.toStringAsFixed(1)}] ${buf.toString().trim()}');
        }
      }
    }
    return b.toString();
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
      if (_isAnyBusy) throw Exception('ایڈیٹر ابھی کسی اور کام میں مصروف ہے');
      await job();
      return _statusMessage;
    }

    VideoClipItem targetClip(Map<String, dynamic> a) {
      if (_clips.isEmpty) throw Exception('ٹائم لائن پر کوئی ویڈیو کلپ موجود نہیں');
      if (a['clip_index'] != null) {
        final idx = ni(a['clip_index'], 0);
        if (idx >= 0 && idx < _clips.length) return _clips[idx];
      }
      return _selectedClip ?? _activePreviewClip ?? _clips.first;
    }

    return [
      // ==================== TIMELINE & CUTS ====================
      AgentTool('seek', 'move playhead to time. args {sec}', (a) => done(() async {
            await _seekToSeconds(n(a['sec']).clamp(0.0, 99999.0));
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
                if (ranges.isEmpty) throw Exception('کوئی درست رینج نہیں دی گئی');
                _applyTextBasedRippleCuts(ranges);
              })),
      AgentTool('remove_silence', 'auto jump-cut silent pauses. optional args {noise_db:-35, min_sec:0.6}',
          (a) => done(() async {
                if (a['noise_db'] != null) {
                  _silenceThresholdDb = n(a['noise_db'], -35.0).clamp(-60.0, -15.0);
                }
                if (a['min_sec'] != null) {
                  _silenceMinDurSec = n(a['min_sec'], 0.6).clamp(0.2, 5.0);
                }
                await _handleAutoRemoveSilence();
              })),
      AgentTool('set_clip_speed', 'change clip playback speed (0.25..4.0). args {speed, clip_index?}',
          (a) => done(() async {
                final clip = targetClip(a);
                final sp = n(a['speed'], 1.0).clamp(0.25, 4.0);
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
                  _freezeHoldSec = n(a['duration'], 2.0).clamp(0.5, 15.0);
                }
                await _handleInsertFreezeFrame();
              })),
      AgentTool('add_marker', 'add timeline marker. args {sec?, label, note?, color?}',
          (a) => done(() async {
                final t = n(a['sec'], _currentSec).clamp(0.0, 99999.0);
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

      // ==================== FORMAT, ZOOM & TRANSITIONS ====================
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
      AgentTool('punch_zoom', 'apply retention punch-in zoom on active clip. args {interval_sec?:8, percent?:12, smooth?:false}',
          (a) => done(() async {
                if (a['interval_sec'] != null) {
                  _punchZoomIntervalSec = n(a['interval_sec'], 8.0).clamp(2.0, 30.0);
                }
                if (a['percent'] != null) {
                  _punchZoomPercent = n(a['percent'], 12.0).clamp(4.0, 40.0);
                }
                if (a['smooth'] != null) _punchZoomSmooth = nb(a['smooth']);
                await _handleApplyRetentionPunchZoom();
              })),
      AgentTool('ken_burns', 'apply Ken Burns zoom/pan animation to active image or clip. args {mode?: zoom_in|zoom_out|pan_left|pan_right, amount?:15}',
          (a) => done(() async {
                if (a['mode'] != null) _kenBurnsMode = ns(a['mode'], 'zoom_in');
                if (a['amount'] != null) {
                  _kenBurnsAmount = n(a['amount'], 15.0).clamp(5.0, 40.0);
                }
                await _handleApplyKenBurnsZoom();
              })),
      AgentTool('add_transition', 'apply transition between clips. args {type?: dissolve|fade|fadeblack|fadewhite|wipeleft|wiperight|slideleft|slideright|circleopen|pixelize, duration?:1.0, all_cuts?:true}',
          (a) => done(() async {
                if (_clips.length < 2) {
                  throw Exception('ٹرانزیشن کے لیے ٹائم لائن پر کم از کم 2 کلپس ہونے چاہئیں');
                }
                final trType = ns(a['type'], _defaultTransitionId.isEmpty ? 'dissolve' : _defaultTransitionId);
                final dur = n(a['duration'], 1.0).clamp(0.3, 3.0);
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
                  _statusMessage = 'Applied "$trType" (${dur.toStringAsFixed(1)}s) to ${sorted.length - 1} cut(s)';
                  _showStatusCard = true;
                });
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
                  if (a['brightness'] != null) _brightness = n(a['brightness']).clamp(-0.5, 0.5);
                  if (a['contrast'] != null) _contrast = n(a['contrast'], 1.0).clamp(0.5, 2.0);
                  if (a['saturation'] != null) _saturation = n(a['saturation'], 1.0).clamp(0.0, 2.5);
                  if (a['warmth'] != null) _colorWarmth = n(a['warmth']).clamp(-1.0, 1.0);
                  if (a['vignette'] != null) _colorVignette = n(a['vignette']).clamp(0.0, 1.0);
                  if (a['sharpen'] != null) _colorSharpen = n(a['sharpen']).clamp(0.0, 1.5);
                  if (a['film_grain'] != null) _filmGrain = n(a['film_grain']).clamp(0.0, 1.0);
                  if (a['soft_glow'] != null) _softGlow = n(a['soft_glow']).clamp(0.0, 1.0);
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
                  _lutIntensity = n(a['intensity'], 1.0).clamp(0.1, 1.0);
                }
                await _handleSelectBuiltInLut(match.id, match.name);
              })),
      AgentTool('set_fades', 'set fade-in and fade-out seconds. args {fade_in?:0, fade_out?:0, color?: black|white}',
          (a) => done(() async {
                _pushHistory();
                setState(() {
                  if (a['fade_in'] != null) _fadeInSec = n(a['fade_in']).clamp(0.0, 10.0);
                  if (a['fade_out'] != null) _fadeOutSec = n(a['fade_out']).clamp(0.0, 10.0);
                  if (a['color'] != null) {
                    _fadeColor = ns(a['color'], 'black') == 'white' ? 'white' : 'black';
                  }
                  _statusMessage = 'Fades set: in=${_fadeInSec}s, out=${_fadeOutSec}s ($_fadeColor)';
                });
              })),
      AgentTool('set_cinematic_bars', 'toggle cinematic black bars (letterbox). args {enabled:bool, ratio?:0.10}',
          (a) => done(() async {
                _pushHistory();
                setState(() {
                  _cinematicBarsEnabled = nb(a['enabled'], true);
                  if (a['ratio'] != null) {
                    _cinematicBarsRatio = n(a['ratio'], 0.10).clamp(0.04, 0.25);
                  }
                  _statusMessage = _cinematicBarsEnabled
                      ? 'Cinematic bars enabled (${(_cinematicBarsRatio * 100).round()}%)'
                      : 'Cinematic bars disabled';
                });
              })),

      // ==================== CAPTIONS (C1 / C2 / C3 FULL CONTROL) ====================
      AgentTool('add_captions', 'auto-generate editable C1 captions for active video. optional args {lang?: auto|ur|en|ar}',
          (a) => done(() async {
                if (a['lang'] != null && ns(a['lang']).isNotEmpty) {
                  _whisperLang = ns(a['lang']);
                }
                await _handleGenerateCaptionsToTrack();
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
                  if (a['size'] != null) st.fontSize = n(a['size'], st.fontSize).clamp(16.0, 96.0);
                  if (a['color'] != null) st.textColorHex = ns(a['color'], st.textColorHex);
                  if (a['highlight_color'] != null) {
                    st.karaokeHighlightColorHex = ns(a['highlight_color'], st.karaokeHighlightColorHex);
                  }
                  if (a['y_pos'] != null) st.yPosition = n(a['y_pos'], st.yPosition).clamp(0.08, 0.94);
                  if (a['bg_box'] != null) st.hasBackgroundBox = nb(a['bg_box']);
                  if (a['bg_opacity'] != null) st.bgOpacity = n(a['bg_opacity'], 0.7).clamp(0.0, 1.0);
                  if (a['rtl'] != null) st.isRtl = nb(a['rtl']);
                  _statusMessage = 'Caption style updated (${st.fontPresetName}, ${st.fontSize.round()}px)';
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
                      throw Exception('غلط کیپشن نمبر: $idx');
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
                    if (find.isEmpty) throw Exception('تلاش کرنے والا لفظ خالی ہے');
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
                    if (txt.isEmpty) throw Exception('کیپشن متن خالی ہے');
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
                      throw Exception('غلط کیپشن نمبر: $idx');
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
                if (_captions.isEmpty) throw Exception('پہلے C1 پر کیپشنز بنائیں');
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

      // ==================== TEXT, SHAPES, IMAGES & BG REMOVAL ====================
      AgentTool('add_text_layer', 'add an editable Text Layer on timeline. args {text, start?, duration?:5, position?: top|center|bottom, size?:56, color?:#FFFFFF, font?}',
          (a) => done(() async {
                final txt = ns(a['text']);
                if (txt.isEmpty) throw Exception('ٹیکسٹ خالی ہے');
                final start = n(a['start'], _currentSec).clamp(0.0, 99999.0);
                final dur = n(a['duration'], 5.0).clamp(0.5, 3600.0);
                final pos = ns(a['position'], 'top');
                final size = ni(a['size'], 56).clamp(18, 140);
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
      AgentTool('open_image_studio', 'open the built-in Image Editor Studio tab. no args',
          (a) => done(() async {
                _openImageEditorStudio();
                _setStatus('Image Editor Studio opened');
              })),
      AgentTool('remove_background', 'remove background from selected image layer or active video clip. args {target?: auto|video|image}',
          (a) => done(() async {
                final target = ns(a['target'], 'auto');
                final selLayer = _selectedLayer;
                if (target == 'image' || (target == 'auto' && selLayer != null && selLayer.type == 'image')) {
                  if (selLayer == null || selLayer.type != 'image') {
                    throw Exception('پہلے ٹائم لائن پر کوئی تصویر لیئر منتخب کریں');
                  }
                  await _handleRemoveImageBackground(selLayer.content, targetLayer: selLayer);
                } else {
                  final clip = targetClip(a);
                  await _handleRemoveVideoGreenScreen(clip.path, targetClip: clip);
                }
              })),

      // ==================== AUDIO, VOICEOVER & SFX ====================
      AgentTool('voiceover', 'AI TTS narration (NEVER use for Quran ayat). args {text, lang?: ur|en|ar, gender?: male|female}',
          (a) => done(() async {
                final lang = ns(a['lang'], 'ur').toLowerCase();
                final female = ns(a['gender'], 'male').toLowerCase() == 'female';
                final voice = switch (lang) {
                  'en' => female ? 'en-US-JennyNeural' : 'en-US-GuyNeural',
                  'ar' => female ? 'ar-SA-ZariyahNeural' : 'ar-SA-HamedNeural',
                  _ => female ? 'ur-PK-UzmaNeural' : 'ur-PK-AsadNeural',
                };
                final path = await AiToolsService.generateEdgeVoiceover(
                  text: ns(a['text']),
                  voiceId: voice,
                );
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
                  _volume = n(a['volume'], 100.0).clamp(0.0, 200.0);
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
                  'pop' => 'sine=frequency=520:duration=0.14,asetrate=44100*1.3,aresample=44100,afade=t=in:d=0.01,afade=t=out:st=0.05:d=0.09',
                  'click' => 'anoisesrc=d=0.04:c=white,highpass=f=1800,afade=t=out:st=0.01:d=0.03',
                  'ding' || 'chime' => 'sine=frequency=1046.5:duration=0.9,afade=t=in:d=0.01,afade=t=out:st=0.1:d=0.8',
                  'bass_drop' => 'aevalsrc=sin(2*PI*(160*exp(-2.8*t))*t):d=1.2:s=44100,afade=t=out:st=0.7:d=0.5',
                  'riser' => 'aevalsrc=0.45*sin(2*PI*(140+650*t)*t):d=1.8:s=44100,afade=t=in:d=1.4,afade=t=out:st=1.65:d=0.15',
                  _ => 'anoisesrc=d=0.75:c=pink,bandpass=f=700:width_type=h:w=900,afade=t=in:d=0.25,afade=t=out:st=0.4:d=0.35',
                };
                final r = await Process.run(
                  FFmpegService.ffmpegPath,
                  ['-y', '-f', 'lavfi', '-i', filter, '-ac', '2', '-ar', '44100', out],
                );
                if (r.exitCode != 0) throw Exception('SFX بن نہ سکا');
                await _addMediaToTimeline(out, autoPlay: false, switchToPropertiesTab: false);
                _setStatus('Added SFX ($kind) to timeline');
              })),

      // ==================== QURAN (50 THEMES + 12 QARIS + 10 TRANSLATIONS + EDITABLE C1) ====================
      AgentTool('list_quran_options', 'show all 50 Islamic themes, 12 Qaris (reciters), and 10 translations. no args',
          (a) async => formatQuranOptionsCatalog()),
      AgentTool('quran_captions',
          'add verified Arabic ayat + chosen Urdu/English translation directly onto editable C1 track at playhead. args {surah, from, to?, translation?: ur.jalandhry, secondsEach?: 6}',
          (a) => done(() async {
                final surah = ni(a['surah'], 1);
                final from = ni(a['from'], 1);
                final to = ni(a['to'], from);
                if (to < from) throw Exception('آیات کی رینج غلط ہے');
                final len = n(a['secondsEach'], 6.0).clamp(2.0, 60.0);
                final transEd = resolveQuranTranslation(a['translation']);
                final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
                final added = <CaptionItem>[];
                try {
                  for (var i = from; i <= to; i++) {
                    _setStatus('قرآنی آیت $surah:$i لوڈ ہو رہی ہے...');
                    final req = await client.getUrl(Uri.parse(
                        'https://api.alquran.cloud/v1/ayah/$surah:$i/editions/quran-uthmani,$transEd'));
                    final res = await req.close().timeout(const Duration(seconds: 25));
                    final body = await res.transform(utf8.decoder).join();
                    if (res.statusCode != 200) throw Exception('آیت $surah:$i نہیں ملی');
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
                      '${added.length} قرآنی آیات C1 پر شامل ہو گئیں (سورۃ $surah) — آپ C1 میں ایڈٹ کر سکتے ہیں';
                });
                await _syncCaptionFontPreview(trackId: 'C1');
              })),
      AgentTool('quran_video',
          'build 9:16 Quran video with 50 Islamic themes, choice of 12 Qaris, 10 translations, optional spoken translation, and EDITABLE C1 captions by default! args {surah, from, to?, theme?: 1..50|name|random, reciter?: ar.alafasy|name, translation?: ur.jalandhry|name, spoken?: none|ur|en, editable_captions?: true, dual_tracks?: false}',
          (a) => done(() async {
                final surah = ni(a['surah'], 1);
                final from = ni(a['from'], 1);
                final to = ni(a['to'], from);
                if (to < from) throw Exception('آیات کی رینج غلط ہے');
                final theme = resolveQuranTheme(a['theme']);
                final reciterEd = resolveQuranReciter(a['reciter']);
                final transEd = resolveQuranTranslation(a['translation']);
                final spoken = ns(a['spoken'], 'none').toLowerCase();
                final editableC1 = nb(a['editable_captions'], true);
                final dualTracks = nb(a['dual_tracks'], false);
                final voiceEdition = spoken == 'en' ? 'en.walk' : 'ur.khan';

                final stamp = DateTime.now().millisecondsSinceEpoch;
                final tempDir = await Directory('${Directory.systemTemp.path}/agent_quran_$stamp')
                    .create(recursive: true);
                final parts = <String>[];
                final c1Caps = <CaptionItem>[];
                final c2Caps = <CaptionItem>[];
                var timelineCursor = 0.0;

                final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
                try {
                  for (var i = from; i <= to; i++) {
                    final ref = '$surah:$i';
                    _setStatus('قرآن ویڈیو: آیت $ref (${i - from + 1}/${to - from + 1}) • تھیم: ${theme.urduName}');
                    final editions =
                        'quran-uthmani,$transEd,$reciterEd${spoken == 'none' ? '' : ',$voiceEdition'}';
                    final req = await client.getUrl(
                        Uri.parse('https://api.alquran.cloud/v1/ayah/$ref/editions/$editions'));
                    final res = await req.close().timeout(const Duration(seconds: 30));
                    if (res.statusCode != 200) throw Exception('آیت $ref نہیں ملی');
                    final d = jsonDecode(await res.transform(utf8.decoder).join())['data'] as List;

                    final arText = '${d[0]['text'] ?? ''}'.trim();
                    final trText = '${d[1]['text'] ?? ''}'.trim();
                    final audioUrl = '${d[2]['audio'] ?? ''}'.trim();
                    if (audioUrl.isEmpty) {
                      throw Exception('قاری ($reciterEd) کی تلاوت آیت $ref کے لیے دستیاب نہیں');
                    }

                    final audio = File('${tempDir.path}/ayah_${surah}_$i.mp3');
                    final soundRes = await (await client.getUrl(Uri.parse(audioUrl)))
                        .close()
                        .timeout(const Duration(seconds: 30));
                    await soundRes.pipe(audio.openWrite());

                    if (spoken != 'none' && d.length > 3) {
                      final extraUrl = '${d[3]['audio'] ?? ''}'.trim();
                      if (extraUrl.isNotEmpty) {
                        final extra = File('${tempDir.path}/ayah_${surah}_${i}_tr.mp3');
                        final extraRes = await (await client.getUrl(Uri.parse(extraUrl)))
                            .close()
                            .timeout(const Duration(seconds: 30));
                        await extraRes.pipe(extra.openWrite());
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
                    if (m == null) throw Exception('تلاوت کی آڈیو پڑھی نہ جا سکی');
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
                    if (mux.exitCode != 0) throw Exception('ویڈیو میں تلاوت شامل نہ ہو سکی');
                    parts.add(video);

                    if (editableC1) {
                      if (dualTracks) {
                        c1Caps.add(CaptionItem(
                          id: 'quran_ar_${surah}_${i}_$stamp',
                          startSec: timelineCursor,
                          endSec: timelineCursor + len,
                          text: arText,
                        ));
                        c2Caps.add(CaptionItem(
                          id: 'quran_tr_${surah}_${i}_$stamp',
                          startSec: timelineCursor,
                          endSec: timelineCursor + len,
                          text: trText,
                        ));
                      } else {
                        c1Caps.add(CaptionItem(
                          id: 'quran_c1_${surah}_${i}_$stamp',
                          startSec: timelineCursor,
                          endSec: timelineCursor + len,
                          text: '$arText\n$trText',
                        ));
                      }
                    }
                    timelineCursor += len;
                  }
                } finally {
                  client.close(force: true);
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
                  if (join.exitCode != 0) throw Exception('آیات کو جوڑنے میں مسئلہ آیا');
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
                    'قرآن ویڈیو تیار ہے! تھیم #${theme.index} (${theme.urduName}) • قاری: $recName • ترجمہ: $trName${editableC1 ? ' • کیپشنز C1 پر ایڈیٹ ایبل ہیں' : ''}');
              })),

      // ==================== YOUTUBE, REELS, SEQUENCES & EXPORT ====================
      AgentTool('youtube_search', 'search YouTube videos by topic and return top 5 titles + URLs. args {query, count?:5}',
          (a) async {
            final q = ns(a['query']);
            if (q.isEmpty) throw Exception('تلاش کا موضوع خالی ہے');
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
              throw Exception('YouTube تلاش ناکام ہوئی: ${r.stderr}');
            }
            final lines = '${r.stdout}'
                .split('\n')
                .map((l) => l.trim())
                .where((l) => l.isNotEmpty)
                .toList();
            if (lines.isEmpty) return 'کوئی ویڈیو نہیں ملی۔';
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
                  throw Exception('ٹائم لائن پر صرف ایک اصل ویڈیو کلپ رکھیں');
                }
                if (_captions.isEmpty) throw Exception('پہلے C1 کیپشنز بنائیں');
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
                if (reels.isEmpty) throw Exception('ریلز کی فہرست خالی ہے');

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
                    throw Exception('ریل ${i + 1} کی مدت 5 سے 95 سیکنڈ کے درمیان ہونی چاہیے');
                  }
                  final titleText = ns(reels[i]['title'], 'Reel ${i + 1}');
                  _setStatus('ریل ${i + 1}/${reels.length} تیار ہو رہی ہے...');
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
                  // showTitle: false so title stays 100% EDITABLE as a Text Layer!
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
                  if (mux.exitCode != 0) throw Exception('ریل ${i + 1} میں آواز شامل نہ ہو سکی');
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
                    '${reels.length} ریل سیکوئنسز تیار ہیں! ٹائٹل اور C1 کیپشنز دونوں ایڈیٹ ایبل ہیں۔ ریویو کے بعد export_all_reels کہہ دیں۔');
              })),
      AgentTool('switch_sequence', 'switch to another sequence by index (0-based) or name. args {index?, name?}',
          (a) => done(() async {
                int target = -1;
                if (a['index'] != null) {
                  target = ni(a['index'], -1);
                } else {
                  final name = ns(a['name']).toLowerCase();
                  target = _sequences.indexWhere((s) => s.name.toLowerCase().contains(name));
                }
                if (target < 0 || target >= _sequences.length) {
                  throw Exception('یہ سیکوئنس نہیں ملا');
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
                  throw Exception('کوئی ریل سیکوئنس موجود نہیں');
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
                    'بیچ ایکسپورٹ مکمل: $exported/${reelIndices.length} ریلز محفوظ ہو گئیں!');
              })),

      // ==================== MULTICAM PODCAST ====================
      AgentTool('podcast_edit', 'full host+guest multicam edit with audio sync, two-person wide shots & silence removal. args {remove_silence?:true, min_hold_sec?:2.5}',
          (a) => done(() => _agentPodcast(
                removeSilence: nb(a['remove_silence'], true),
                minHoldSec: n(a['min_hold_sec'], 2.5),
              ))),
    ];
  }

  void _openAgent() {
    if (_agentWindow != null) return _closeAgent();
    _agentWindow = OverlayEntry(
      builder: (_) => AgentPanel(
        tools: _agentTools(),
        readState: _agentState,
        readStatus: () => _statusMessage,
        onCancel: _handleCancelActiveAiTask,
        onClose: _closeAgent,
      ),
    );
    Overlay.of(context).insert(_agentWindow!);
  }

  void _closeAgent() {
    _agentWindow?.remove();
    _agentWindow = null;
  }
}

OverlayEntry? _agentWindow;
