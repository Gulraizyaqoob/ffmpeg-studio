part of 'home_screen.dart';

/// Modular Preview Player, Live Transitions & Live Animated Captions Panel
/// Edit ONLY this file whenever updating the Preview Player, Transport Bar, or Live Overlays.
extension _PreviewPlayerPanelExt on _HomeScreenState {
  List<AudioVuSource> _audioVuSourcesAt(double atSec) {
    final sources = <AudioVuSource>[];
    final masterGain = (_volume / 100.0).clamp(0.0, 1.0);
    for (final clip in _clips) {
      if (!clip.hasAudio ||
          clip.isAudioMuted ||
          atSec < clip.startSec ||
          atSec > clip.endSec) {
        continue;
      }
      final sourceSec = clip.trimStartSec +
          (atSec - clip.startSec) * clip.speed.clamp(0.05, 16.0);
      sources.add(AudioVuSource(
        path: clip.path,
        sourceFraction: sourceSec /
            clip.sourceDurationSec.clamp(0.1, 99999.0),
        gain: masterGain * clip.volume,
      ));
    }
    for (final layer in _layers) {
      if (layer.type != 'audio' ||
          !layer.isVisible ||
          atSec < layer.startSec ||
          atSec > layer.endSec) {
        continue;
      }
      final style = _layerStyles[layer.id];
      sources.add(AudioVuSource(
        path: layer.content,
        sourceFraction:
            (layer.sourceOffsetSec + atSec - layer.startSec) /
                layer.sourceDurationSec,
        gain: masterGain * (style?.scale ?? 1.0),
      ));
    }
    return sources;
  }

  Widget _applyPreviewQuality(
    Widget media,
    BoxFit fitMode,
    double canvasW,
    double canvasH,
  ) {
    final scale = _previewQuality == '1/4'
        ? 0.25
        : _previewQuality == '1/2'
            ? 0.5
            : 1.0;
    if (scale >= 1.0) return media;
    return FittedBox(
      fit: fitMode,
      child: SizedBox(
        width: (canvasW * scale).clamp(1.0, canvasW).toDouble(),
        height: (canvasH * scale).clamp(1.0, canvasH).toDouble(),
        child: media,
      ),
    );
  }

  List<TimelineLayer> _adjustmentLayersForPreview(TimelineLayer? target) =>
      TimelineLayer.flattenVisible(_layers)
          .where((layer) =>
              layer.type == 'adjustment' &&
              _currentSec >= layer.startSec &&
              _currentSec <= layer.endSec &&
              (target == null || layer.trackLane > target.trackLane))
          .toList()
        ..sort((a, b) => a.trackLane.compareTo(b.trackLane));

  Widget _applyAdjustmentPreviewBlur({
    required Widget child,
    TimelineLayer? target,
  }) {
    var result = child;
    for (final layer in _adjustmentLayersForPreview(target)) {
      final sigma = layer.adjustmentBlur.clamp(0.0, 20.0) *
          layer.adjustmentOpacity.clamp(0.0, 1.0);
      if (sigma > 0.05) {
        result = ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: result,
        );
      }
    }
    return result;
  }

  Widget _applyAdjustmentPreviewEffects(TimelineLayer target, Widget child) {
    var result = child;
    for (final layer in _adjustmentLayersForPreview(target)) {
      result = ColorFiltered(
        colorFilter: ColorFilter.matrix(_adjustmentLayerColorMatrix(layer)),
        child: result,
      );
      final sigma = layer.adjustmentBlur.clamp(0.0, 20.0) *
          layer.adjustmentOpacity.clamp(0.0, 1.0);
      if (sigma > 0.05) {
        result = ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: result,
        );
      }
    }
    return result;
  }

  /// Modular Center Video Preview & Transport Panel (isolated with RepaintBoundary)
  Widget _buildCenterPreviewPanel(BuildContext context) {
    final th = StudioTheme.current;
    final hasVideos = _clips.isNotEmpty;
    final activeClip = _activePreviewClip;
                              return RepaintBoundary(
      child: Container(
                                margin: _isFullScreen
                                    ? const EdgeInsets.all(6)
                                    : const EdgeInsets.fromLTRB(2, 8, 2, 2),
                                decoration: BoxDecoration(
                                  color: _isDragging
                                      ? th.accent.withAlpha(24)
                                      : th.stageBg,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: _isDragging ? th.accent : th.border,
                                    width: _isDragging ? 1.8 : 1,
                                  ),
                                ),
                                child: !hasVideos && _previewPath == null && !_hasTimelineContent
                                    ? WelcomeQuickStart(
                                        hasAutosave: _hasAutosaveRecovery,
                                        autosaveTime: _autosaveTime,
                                        recentProjects: _recentProjects,
                                        onRecoverAutosave: () => _loadProjectFromPath(
                                          ProjectRecoveryService.autosavePath,
                                          isRecovery: true,
                                        ),
                                        onDismissAutosave: () {
                                          ProjectRecoveryService.clearAutosave();
                                          setState(() => _hasAutosaveRecovery = false);
                                        },
                                        onNewYoutube16x9: () {
                                          setState(() => _aspectRatioMode = '16:9');
                                          _pickVideos();
                                        },
                                        onNewReels9x16: () {
                                          setState(() => _aspectRatioMode = '9:16');
                                          _pickVideos();
                                        },
                                        onImportMedia: _pickVideos,
                                        onBrowseProject: _loadProject,
                                        onOpenRecentProject: (pth) => _loadProjectFromPath(pth),
                                      )
                                    : Column(
                                        children: [
                                          Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                                10, 6, 10, 4),
                                            child: Row(
                                              children: [
                                                Flexible(
                                                  child: Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 8,
                                                        vertical: 3),
                                                    decoration: BoxDecoration(
                                                      color: th.bgPanel,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                      border: Border.all(
                                                          color: th.border),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                            Icons
                                                                .movie_outlined,
                                                            size: 12,
                                                            color: th.textMuted),
                                                        const SizedBox(
                                                            width: 5),
                                                        Flexible(
                                                          child: Text(
                                                            (_clips.isEmpty &&
                                                                    !_isAudioOnlyPreview)
                                                                ? (_hasTimelineContent
                                                                    ? 'Canvas Preview (Layers)'
                                                                    : 'No Preview')
                                                                : (_previewPath ==
                                                                        null
                                                                    ? 'Canvas Preview'
                                                                    : p.basename(
                                                                        _previewPath!)),
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                                fontSize: 11.0,
                                                                color: th
                                                                    .textPrimary),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                                if (_resolvedInOutRange() !=
                                                    null) ...[
                                                  const SizedBox(width: 6),
                                                  () {
                                                    final r =
                                                        _resolvedInOutRange()!;
                                                    final rDur =
                                                        (r.end - r.start);
                                                    return Tooltip(
                                                      message:
                                                          'Work Area Active — Export will render only this In → Out range (Alt+X to clear)',
                                                      child: Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                horizontal: 6,
                                                                vertical: 2.5),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: const Color(
                                                                  0xFF06B6D4)
                                                              .withAlpha(30),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(5),
                                                          border: Border.all(
                                                            color: const Color(
                                                                    0xFF22D3EE)
                                                                .withAlpha(135),
                                                          ),
                                                        ),
                                                        child: Text(
                                                          'IN/OUT ${_formatDuration(Duration(milliseconds: (r.start * 1000).round()))}→${_formatDuration(Duration(milliseconds: (r.end * 1000).round()))} (${rDur.toStringAsFixed(1)}s)',
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 11.0,
                                                            fontFamily:
                                                                'Consolas',
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            color: Color(
                                                                0xFF67E8F9),
                                                          ),
                                                        ),
                                                      ),
                                                    );
                                                  }(),
                                                ],
                                                const Spacer(),
                                                // Safe-Zone Guides Toggle (Reels/Shorts 9:16 | YouTube 16:9 | 3x3 Grid)
                                                PopupMenuButton<String>(
                                                  tooltip: 'Safe-Zone Guides & Composition Grid',
                                                  color: th.bgPanel,
                                                  onSelected: (mode) => setState(() {
                                                    _safeZoneMode = mode;
                                                    _statusMessage = mode == 'off'
                                                        ? 'Safe-Zone Guides OFF'
                                                        : 'Safe-Zone Guide: ${mode.toUpperCase()}';
                                                  }),
                                                  itemBuilder: (_) => [
                                                    for (final opt in const [
                                                      (id: 'off', label: 'Guides: Off', icon: Icons.grid_off_rounded),
                                                      (id: 'reels', label: 'Reels / Shorts Safe Zone (9:16)', icon: Icons.smartphone_rounded),
                                                      (id: 'youtube', label: 'YouTube Title / Action Safe (16:9)', icon: Icons.tv_rounded),
                                                      (id: 'thirds', label: 'Rule of Thirds (3×3 Grid)', icon: Icons.grid_3x3_rounded),
                                                    ])
                                                      PopupMenuItem(
                                                        value: opt.id,
                                                        child: Row(children: [
                                                          Icon(
                                                            opt.icon,
                                                            size: 14,
                                                            color: _safeZoneMode == opt.id
                                                                ? const Color(0xFF22D3EE)
                                                                : Colors.white60,
                                                          ),
                                                          const SizedBox(width: 8),
                                                          Text(
                                                            opt.label,
                                                            style: TextStyle(
                                                              fontSize: 11.5,
                                                              fontWeight: _safeZoneMode == opt.id
                                                                  ? FontWeight.bold
                                                                  : FontWeight.normal,
                                                              color: _safeZoneMode == opt.id
                                                                  ? const Color(0xFF67E8F9)
                                                                  : Colors.white,
                                                            ),
                                                          ),
                                                        ]),
                                                      ),
                                                  ],
                                                  child: Container(
                                                    height: 23,
                                                    margin: const EdgeInsets.only(right: 5),
                                                    padding: const EdgeInsets.symmetric(horizontal: 6.5),
                                                    decoration: BoxDecoration(
                                                      color: _safeZoneMode != 'off'
                                                          ? const Color(0xFF06B6D4).withAlpha(34)
                                                          : th.bgPanel,
                                                      borderRadius: BorderRadius.circular(6),
                                                      border: Border.all(
                                                        color: _safeZoneMode != 'off'
                                                            ? const Color(0xFF22D3EE).withAlpha(140)
                                                            : th.border,
                                                      ),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                          Icons.crop_free_rounded,
                                                          size: 11.5,
                                                          color: _safeZoneMode != 'off'
                                                              ? const Color(0xFF67E8F9)
                                                              : th.textMuted,
                                                        ),
                                                        const SizedBox(width: 4),
                                                        Text(
                                                          _safeZoneMode == 'off'
                                                              ? 'Safe'
                                                              : _safeZoneMode == 'reels'
                                                                  ? 'Reels'
                                                                  : _safeZoneMode == 'youtube'
                                                                      ? 'YT 16:9'
                                                                      : '3×3',
                                                          style: TextStyle(
                                                            fontSize: 11.0,
                                                            fontWeight: _safeZoneMode != 'off'
                                                                ? FontWeight.bold
                                                                : FontWeight.w500,
                                                            color: _safeZoneMode != 'off'
                                                                ? const Color(0xFF67E8F9)
                                                                : th.textMuted,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                                if (hasVideos)
                                                  Tooltip(
                                                    message: 'Smart Auto-Reframe (Center Subject for 9:16 Reels/Shorts or 1:1)',
                                                    child: InkWell(
                                                      onTap: _isAnyBusy ? null : _showAutoReframeDialog,
                                                      borderRadius: BorderRadius.circular(6),
                                                      child: Container(
                                                        height: 23,
                                                        margin: const EdgeInsets.only(right: 5),
                                                        padding: const EdgeInsets.symmetric(horizontal: 6.5),
                                                        decoration: BoxDecoration(
                                                          color: th.bgPanel,
                                                          borderRadius: BorderRadius.circular(6),
                                                          border: Border.all(color: th.border),
                                                        ),
                                                        child: Row(
                                                          mainAxisSize: MainAxisSize.min,
                                                          children: [
                                                            Icon(Icons.center_focus_strong_rounded,
                                                                size: 11.5, color: th.accentSoft),
                                                            const SizedBox(width: 3.5),
                                                            Text(
                                                              'Reframe',
                                                              style: TextStyle(
                                                                fontSize: 11.0,
                                                                fontWeight: FontWeight.w600,
                                                                color: th.textPrimary,
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                // Sleek Segmented Aspect Ratio Pill (Auto | 16:9 | 9:16 | 1:1)
                                                Container(
                                                  padding:
                                                      const EdgeInsets.all(2),
                                                  decoration: BoxDecoration(
                                                    color: th.bgPanel,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6),
                                                    border: Border.all(
                                                        color: th.border),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      for (final opt in const [
                                                        (
                                                          key: 'auto',
                                                          label: 'Auto'
                                                        ),
                                                        (
                                                          key: '16:9',
                                                          label: '16:9'
                                                        ),
                                                        (
                                                          key: '9:16',
                                                          label: '9:16'
                                                        ),
                                                        (
                                                          key: '1:1',
                                                          label: '1:1'
                                                        ),
                                                      ])
                                                        InkWell(
                                                          onTap: () {
                                                            if (_aspectRatioMode == opt.key) return;
                                                            _pushHistory();
                                                            setState(() => _aspectRatioMode = opt.key);
                                                          },
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(4),
                                                          child:
                                                              AnimatedContainer(
                                                            duration:
                                                                const Duration(
                                                                    milliseconds:
                                                                        120),
                                                            padding:
                                                                const EdgeInsets
                                                                    .symmetric(
                                                                    horizontal:
                                                                        6.5,
                                                                    vertical:
                                                                        2.5),
                                                            decoration:
                                                                BoxDecoration(
                                                              color: _aspectRatioMode ==
                                                                      opt.key
                                                                  ? th.accent
                                                                      .withAlpha(
                                                                          34)
                                                                  : Colors
                                                                      .transparent,
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                          4),
                                                            ),
                                                            child: Text(
                                                              opt.label,
                                                              style: TextStyle(
                                                                fontSize: 11.0,
                                                                fontWeight: _aspectRatioMode ==
                                                                        opt.key
                                                                    ? FontWeight
                                                                        .bold
                                                                    : FontWeight
                                                                        .w500,
                                                                color: _aspectRatioMode ==
                                                                        opt.key
                                                                    ? th.accentSoft
                                                                    : th.textMuted,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                                if (_isFullScreen) ...[
                                                  const SizedBox(width: 6),
                                                  OutlinedButton.icon(
                                                    style: OutlinedButton
                                                        .styleFrom(
                                                      foregroundColor:
                                                          Colors.amberAccent,
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 8,
                                                          vertical: 3),
                                                      minimumSize: Size.zero,
                                                    ),
                                                    onPressed: () => setState(
                                                        () => _isFullScreen =
                                                            false),
                                                    icon: const Icon(
                                                        Icons
                                                            .fullscreen_exit_rounded,
                                                        size: 14),
                                                    label: const Text(
                                                        'Exit [Esc]',
                                                        style: TextStyle(
                                                            fontSize: 11.5)),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          Expanded(
                                            child: LayoutBuilder(
                                              builder: (context, playerArea) {
                                                final availW = playerArea
                                                    .maxWidth
                                                    .clamp(120.0, 6000.0);
                                                final availH = playerArea
                                                    .maxHeight
                                                    .clamp(120.0, 4000.0);
                                                final videoMaxH =
                                                    (availH - 38.0)
                                                        .clamp(80.0, 4000.0);
                                                final videoRenderW = math.min(
                                                  (availW - 12.0)
                                                      .clamp(80.0, 6000.0),
                                                  videoMaxH *
                                                      _effectivePreviewRatio,
                                                );
                                                final controlsMaxW =
                                                    videoRenderW
                                                        .clamp(
                                                          math.min(
                                                              360.0, availW),
                                                          availW,
                                                        )
                                                        .toDouble();
                                                return Column(
                                                  children: [
                                                    Expanded(
                                                      child: (!_hasTimelineContent && _previewPath == null)
                                                          ? WelcomeQuickStart(
                                                              hasAutosave: _hasAutosaveRecovery,
                                                              autosaveTime: _autosaveTime,
                                                              recentProjects: _recentProjects,
                                                              onRecoverAutosave: () => _loadProjectFromPath(
                                                                ProjectRecoveryService.autosavePath,
                                                                isRecovery: true,
                                                              ),
                                                              onDismissAutosave: () {
                                                                ProjectRecoveryService.clearAutosave();
                                                                setState(() => _hasAutosaveRecovery = false);
                                                              },
                                                              onNewYoutube16x9: () {
                                                                setState(() => _aspectRatioMode = '16:9');
                                                                _pickVideos();
                                                              },
                                                              onNewReels9x16: () {
                                                                setState(() => _aspectRatioMode = '9:16');
                                                                _pickVideos();
                                                              },
                                                              onImportMedia: _pickVideos,
                                                              onBrowseProject: _loadProject,
                                                              onOpenRecentProject: (pth) => _loadProjectFromPath(pth),
                                                            )
                                                          : Padding(
                                                        padding: const EdgeInsets
                                                            .symmetric(
                                                            horizontal: 6,
                                                            vertical: 2),
                                                        child: Center(
                                                          child: AspectRatio(
                                                  aspectRatio:
                                                      _effectivePreviewRatio,
                                                  child: Container(
                                                    decoration: BoxDecoration(
                                                      color: Colors.black,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              7),
                                                      border: Border.all(
                                                        color: Colors.white
                                                            .withAlpha(30),
                                                      ),
                                                    ),
                                                    child: ClipRRect(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                      child: LayoutBuilder(
                                                        builder: (context,
                                                            constraints) {
                                                          // The layout box is only the viewport. Everything
                                                          // inside the composition is laid out on a fixed
                                                          // 1080-short-edge virtual canvas (matching export
                                                          // playRes) and uniformly scaled into the viewport.
                                                          final viewportW =
                                                              constraints
                                                                  .maxWidth
                                                                  .clamp(1.0,
                                                                      9999.0);
                                                          final viewportH =
                                                              constraints
                                                                  .maxHeight
                                                                  .clamp(1.0,
                                                                      9999.0);
                                                          final previewRatio =
                                                              _effectivePreviewRatio
                                                                          .isFinite &&
                                                                      _effectivePreviewRatio >
                                                                          0.01
                                                                  ? _effectivePreviewRatio
                                                                  : 16.0 /
                                                                      9.0;
                                                          const virtualShortEdge =
                                                              1080.0;
                                                          final canvasW =
                                                              previewRatio >=
                                                                      1.0
                                                                  ? virtualShortEdge *
                                                                      previewRatio
                                                                  : virtualShortEdge;
                                                          final canvasH =
                                                              previewRatio >=
                                                                      1.0
                                                                  ? virtualShortEdge
                                                                  : virtualShortEdge /
                                                                      previewRatio;
                                                          final previewScale =
                                                              math.min(
                                                                      viewportW /
                                                                          canvasW,
                                                                      viewportH /
                                                                          canvasH)
                                                                  .clamp(
                                                                      0.0001,
                                                                      100.0)
                                                                  .toDouble();

                                                          return ValueListenableBuilder<Duration>(
                                                            valueListenable: _playheadPosNotifier,
                                                            builder: (context, livePos, _) {
                                                          final liveSec = livePos.inMilliseconds / 1000.0;
                                                          final activeCaption = _activeCaptionAtPlayhead;
                                                          final activeFx =
                                                              activeClip != null
                                                                  ? EffectsStore
                                                                      .of(activeClip
                                                                          .id)
                                                                  : null;
                                                          final kf = activeFx !=
                                                                  null
                                                              ? _evalKeyframes(
                                                                  activeFx,
                                                                  _currentSec)
                                                              : null;

                                                          final clipScale =
                                                              kf?.scale ??
                                                                  activeClip
                                                                      ?.scale ??
                                                                  1.0;
                                                          final clipRotRad = ((kf
                                                                          ?.rotation ??
                                                                      activeClip
                                                                          ?.rotation ??
                                                                      0.0) *
                                                                  math.pi /
                                                                  180.0);
                                                          final clipOpacity = (kf
                                                                      ?.opacity ??
                                                                  activeClip
                                                                      ?.opacity ??
                                                                  1.0)
                                                              .clamp(0.0, 1.0);
                                                          final dx = ((kf?.xPos ??
                                                                      activeClip
                                                                          ?.xPos ??
                                                                      0.5) -
                                                                  0.5) *
                                                              canvasW;
                                                          final dy = ((kf?.yPos ??
                                                                      activeClip
                                                                          ?.yPos ??
                                                                      0.5) -
                                                                  0.5) *
                                                              canvasH;
                                                          final blurSigma =
                                                              kf?.blur ??
                                                                  activeFx
                                                                      ?.blurStrength ??
                                                                  0.0;
                                                          final maskSize =
                                                              kf?.maskSize ??
                                                                  activeFx
                                                                      ?.maskSize ??
                                                                  0.65;
                                                          final maskX =
                                                              kf?.maskX ??
                                                                  activeFx
                                                                      ?.maskX ??
                                                                  0.5;
                                                          final maskY =
                                                              kf?.maskY ??
                                                                  activeFx
                                                                      ?.maskY ??
                                                                  0.5;

                                                          final activeVfx = !_colorBeforeAfter
                                                              ? VideoEffectLibrary.byId(_activeVideoEffect)
                                                              : null;
                                                          final vfxK = activeVfx != null
                                                              ? _videoEffectIntensity.clamp(0.0, 1.0)
                                                              : 0.0;
                                                          final shakeDx = (activeVfx != null && activeVfx.shake > 0.02)
                                                              ? (math.sin(liveSec * 13.0) * canvasW * 0.012 * activeVfx.shake * vfxK)
                                                              : 0.0;
                                                          final shakeDy = (activeVfx != null && activeVfx.shake > 0.02)
                                                              ? (math.cos(liveSec * 17.0) * canvasH * 0.012 * activeVfx.shake * vfxK)
                                                              : 0.0;
                                                          final shakeScale = (activeVfx != null && activeVfx.shake > 0.02)
                                                              ? (1.0 + 0.045 * activeVfx.shake * vfxK)
                                                              : 1.0;

                                                          final Widget composition =
                                                              Stack(
                                                            fit:
                                                                StackFit.expand,
                                                            children: [
                                                              Opacity(
                                                                opacity:
                                                                    clipOpacity,
                                                                child: Transform
                                                                    .translate(
                                                                  offset: Offset(
                                                                    dx + shakeDx,
                                                                    dy +
                                                                        shakeDy +
                                                                        (_cinematicBarsEnabled
                                                                            ? canvasH *
                                                                                _cinematicBarsRatio.clamp(0.04, 0.22) *
                                                                                _cinematicBarsFocus.clamp(-1.0, 1.0)
                                                                            : 0.0),
                                                                  ),
                                                                  child:
                                                                      Transform
                                                                          .rotate(
                                                                    angle:
                                                                        clipRotRad,
                                                                    child: Transform
                                                                        .scale(
                                                                      scale:
                                                                          clipScale * shakeScale,
                                                                      child: _applyLiveEffects(
                                                                        fx: activeFx,
                                                                        blurSigma:
                                                                            blurSigma,
                                                                        maskSize:
                                                                            maskSize,
                                                                        maskX:
                                                                            maskX,
                                                                        maskY:
                                                                            maskY,
                                                                        child: () {
                                                                          if (!_v1TrackVisible) {
                                                                            return const ColoredBox(color: Colors.black);
                                                                          }
                                                                          final fitMode = (_aspectRatioMode != 'auto' &&
                                                                                  _aspectFitMode == 'crop')
                                                                              ? BoxFit.cover
                                                                              : BoxFit.contain;
                                                                          final activeTrans = _activeTransitionAtTime(_currentSec);
                                                                          final Widget baseMedia;
                                                                          if (activeTrans != null) {
                                                                            baseMedia = _buildLiveTransitionPreview(
                                                                              clipA: activeTrans.clipA,
                                                                              clipB: activeTrans.clipB,
                                                                              trId: activeTrans.trId,
                                                                              progress: activeTrans.progress,
                                                                              fitMode: fitMode,
                                                                            );
                                                                          } else {
                                                                            if (_clips.isEmpty) {
                                                                              return const ColoredBox(color: Colors.black);
                                                                            }
                                                                            final v1AtPlayhead = _clipAtTime(_currentSec);
                                                                            final v1MediaPath = v1AtPlayhead?.path;
                                                                            if (v1MediaPath == null ||
                                                                                !File(v1MediaPath).existsSync()) {
                                                                              return const ColoredBox(color: Colors.black);
                                                                            }
                                                                            final media = _isImagePath(v1MediaPath)
                                                                                ? Image.file(
                                                                                    File(v1MediaPath),
                                                                                    fit: fitMode,
                                                                                    gaplessPlayback: true,
                                                                                    filterQuality: _previewQuality == 'Full'
                                                                                        ? FilterQuality.medium
                                                                                        : FilterQuality.low,
                                                                                  )
                                                                                : Video(
                                                                                    controller: _videoController,
                                                                                    fit: fitMode,
                                                                                    controls: (state) =>
                                                                                        const SizedBox.shrink(),
                                                                                  );
                                                                            baseMedia = _applyPreviewQuality(
                                                                              media,
                                                                              fitMode,
                                                                              canvasW,
                                                                              canvasH,
                                                                            );
                                                                          }
                                                                          final baseWithAdjustmentBlur =
                                                                              _colorSplitScreen
                                                                                  ? baseMedia
                                                                                  : _applyAdjustmentPreviewBlur(child: baseMedia);
                                                                          final renderedMedia = _colorSplitScreen
                                                                              ? baseWithAdjustmentBlur
                                                                              : ColorFiltered(
                                                                                  colorFilter: ColorFilter.matrix(
                                                                                      _buildColorMatrix()),
                                                                                  child: baseWithAdjustmentBlur,
                                                                                );
                                                                          return GestureDetector(
                                                                            behavior: HitTestBehavior.opaque,
                                                                            onTap: () {
                                                                              if (!_vibeFeedback.annotating) {
                                                                                _togglePlayPause();
                                                                              }
                                                                            },
                                                                            child: renderedMedia,
                                                                          );
                                                                        }(),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                              if (_colorSplitScreen)
                                                                Positioned(
                                                                  left: canvasW * _colorSplitPos.clamp(0.05, 0.95),
                                                                  top: 0,
                                                                  right: 0,
                                                                  bottom: 0,
                                                                  child: IgnorePointer(
                                                                    child: ClipRect(
                                                                      child: BackdropFilter(
                                                                        filter: ColorFilter.matrix(_buildColorMatrix()),
                                                                        child: const SizedBox.expand(),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                              if (!_colorBeforeAfter &&
                                                                  (_colorVignette > 0.01 ||
                                                                      _softGlow > 0.02 ||
                                                                      _rgbSplit > 0.02 ||
                                                                      _filmGrain > 0.02 ||
                                                                      activeVfx != null))
                                                                () {
                                                                  final effGlow = (_softGlow + ((activeVfx?.glow ?? 0.0) * vfxK)).clamp(0.0, 1.0);
                                                                  final effGlowCol = activeVfx != null && activeVfx.glow > 0.02
                                                                      ? activeVfx.glowColor
                                                                      : Colors.white;
                                                                  final effRgb = (_rgbSplit + ((activeVfx?.rgbSplit ?? 0.0) * vfxK)).clamp(0.0, 1.0);
                                                                  final effGrain = (_filmGrain + ((activeVfx?.grain ?? 0.0) * vfxK)).clamp(0.0, 1.0);
                                                                  final effVignette = (_colorVignette + ((activeVfx?.vignette ?? 0.0) * vfxK)).clamp(0.0, 1.0);
                                                                  final effBlurAll = (activeVfx?.blurAll ?? 0.0) * vfxK;
                                                                  final effTiltShift = (activeVfx?.tiltShift ?? 0.0) * vfxK;
                                                                  final effEdgeBlur = (activeVfx?.edgeBlur ?? 0.0) * vfxK;
                                                                  return Positioned(
                                                                    left: _colorSplitScreen
                                                                        ? canvasW * _colorSplitPos.clamp(0.05, 0.95)
                                                                        : 0,
                                                                    top: 0,
                                                                    right: 0,
                                                                    bottom: 0,
                                                                    child: IgnorePointer(
                                                                      child: ClipRect(
                                                                        child: Stack(
                                                                          fit: StackFit.expand,
                                                                          children: [
                                                                            if (effBlurAll > 0.02)
                                                                              BackdropFilter(
                                                                                filter: ui.ImageFilter.blur(
                                                                                  sigmaX: (effBlurAll * 5.0).clamp(0.4, 7.0),
                                                                                  sigmaY: (effBlurAll * 5.0).clamp(0.4, 7.0),
                                                                                ),
                                                                                child: const SizedBox.expand(),
                                                                              ),
                                                                            if (effTiltShift > 0.02) ...[
                                                                              Positioned(
                                                                                top: 0,
                                                                                left: 0,
                                                                                right: 0,
                                                                                height: canvasH * 0.25,
                                                                                child: ClipRect(
                                                                                  child: BackdropFilter(
                                                                                    filter: ui.ImageFilter.blur(
                                                                                      sigmaX: (effTiltShift * 6.5).clamp(0.8, 9.0),
                                                                                      sigmaY: (effTiltShift * 6.5).clamp(0.8, 9.0),
                                                                                    ),
                                                                                    child: const SizedBox.expand(),
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                              Positioned(
                                                                                bottom: 0,
                                                                                left: 0,
                                                                                right: 0,
                                                                                height: canvasH * 0.25,
                                                                                child: ClipRect(
                                                                                  child: BackdropFilter(
                                                                                    filter: ui.ImageFilter.blur(
                                                                                      sigmaX: (effTiltShift * 6.5).clamp(0.8, 9.0),
                                                                                      sigmaY: (effTiltShift * 6.5).clamp(0.8, 9.0),
                                                                                    ),
                                                                                    child: const SizedBox.expand(),
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                            ],
                                                                            if (effEdgeBlur > 0.02)
                                                                              BackdropFilter(
                                                                                filter: ui.ImageFilter.blur(
                                                                                  sigmaX: (effEdgeBlur * 2.2).clamp(0.3, 3.5),
                                                                                  sigmaY: (effEdgeBlur * 2.2).clamp(0.3, 3.5),
                                                                                ),
                                                                                child: DecoratedBox(
                                                                                  decoration: BoxDecoration(
                                                                                    gradient: RadialGradient(
                                                                                      radius: 0.92,
                                                                                      colors: [
                                                                                        Colors.transparent,
                                                                                        Colors.white.withOpacity((effEdgeBlur * 0.14).clamp(0.0, 0.18)),
                                                                                      ],
                                                                                      stops: const [0.55, 1.0],
                                                                                    ),
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                            if (effGlow > 0.02)
                                                                              DecoratedBox(
                                                                                decoration: BoxDecoration(
                                                                                  gradient: RadialGradient(
                                                                                    radius: 0.95,
                                                                                    colors: [
                                                                                      effGlowCol.withOpacity((effGlow * 0.24).clamp(0.0, 0.30)),
                                                                                      effGlowCol.withOpacity((effGlow * 0.10).clamp(0.0, 0.14)),
                                                                                      Colors.transparent,
                                                                                    ],
                                                                                    stops: const [0.0, 0.55, 1.0],
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                            if (effRgb > 0.02)
                                                                              DecoratedBox(
                                                                                decoration: BoxDecoration(
                                                                                  gradient: LinearGradient(
                                                                                    colors: [
                                                                                      Colors.redAccent.withOpacity((effRgb * 0.18).clamp(0.0, 0.24)),
                                                                                      Colors.transparent,
                                                                                      Colors.transparent,
                                                                                      const Color(0xFF06B6D4).withOpacity((effRgb * 0.18).clamp(0.0, 0.24)),
                                                                                    ],
                                                                                    stops: const [0.0, 0.14, 0.86, 1.0],
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                            if (activeVfx != null)
                                                                              CustomPaint(
                                                                                painter: _VideoEffectOverlayPainter(
                                                                                  effect: activeVfx,
                                                                                  intensity: vfxK,
                                                                                  seed: (livePos.inMilliseconds ~/ 70),
                                                                                ),
                                                                              ),
                                                                            if (effGrain > 0.02)
                                                                              CustomPaint(
                                                                                painter: _FilmGrainPainter(
                                                                                  intensity: effGrain,
                                                                                  seed: (livePos.inMilliseconds ~/ 60),
                                                                                ),
                                                                              ),
                                                                            if (effVignette > 0.01)
                                                                              DecoratedBox(
                                                                                decoration: BoxDecoration(
                                                                                  gradient: RadialGradient(
                                                                                    radius: (1.05 - effVignette * 0.35).clamp(0.55, 1.05),
                                                                                    colors: [
                                                                                      Colors.transparent,
                                                                                      Colors.black.withOpacity((effVignette * 0.85).clamp(0.0, 0.90)),
                                                                                    ],
                                                                                    stops: const [0.48, 1.0],
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                          ],
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  );
                                                                }(),
                                                              if (_cinematicBarsEnabled &&
                                                                  _cinematicBarsRatio > 0.01) ...[
                                                                Positioned(
                                                                  top: -1,
                                                                  left: -1,
                                                                  right: -1,
                                                                  height: (canvasH * _cinematicBarsRatio.clamp(0.04, 0.22)).ceilToDouble() + 1.0,
                                                                  child: const IgnorePointer(
                                                                    child: ColoredBox(color: Colors.black),
                                                                  ),
                                                                ),
                                                                Positioned(
                                                                  bottom: -1,
                                                                  left: -1,
                                                                  right: -1,
                                                                  height: (canvasH * _cinematicBarsRatio.clamp(0.04, 0.22)).ceilToDouble() + 1.0,
                                                                  child: const IgnorePointer(
                                                                    child: ColoredBox(color: Colors.black),
                                                                  ),
                                                                ),
                                                              ],
                                                              () {
                                                                final fadeOp = _computeLiveFadeOpacity();
                                                                if (fadeOp <= 0.01) return const SizedBox.shrink();
                                                                return Positioned.fill(
                                                                  child: IgnorePointer(
                                                                    child: Container(
                                                                      color: (_fadeColor == 'white'
                                                                              ? Colors.white
                                                                              : Colors.black)
                                                                          .withOpacity(fadeOp),
                                                                    ),
                                                                  ),
                                                                );
                                                              }(),
                                                              if (_colorSplitScreen) ...[
                                                                Positioned(
                                                                  top: 8 / previewScale,
                                                                  left: 8 / previewScale,
                                                                  child: IgnorePointer(
                                                                    child: Transform.scale(
                                                                      scale: 1 / previewScale,
                                                                      alignment: Alignment.topLeft,
                                                                      child: Container(
                                                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                                                                        decoration: BoxDecoration(
                                                                          color: Colors.black.withAlpha(185),
                                                                          borderRadius: BorderRadius.circular(4),
                                                                          border: Border.all(color: Colors.white30),
                                                                        ),
                                                                        child: const Text(
                                                                          'BEFORE',
                                                                          style: TextStyle(
                                                                            fontSize: 11.0,
                                                                            fontWeight: FontWeight.bold,
                                                                            color: Colors.white70,
                                                                            letterSpacing: 0.6,
                                                                          ),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                                Positioned(
                                                                  top: 8 / previewScale,
                                                                  right: 8 / previewScale,
                                                                  child: IgnorePointer(
                                                                    child: Transform.scale(
                                                                      scale: 1 / previewScale,
                                                                      alignment: Alignment.topRight,
                                                                      child: Container(
                                                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                                                                        decoration: BoxDecoration(
                                                                          color: const Color(0xFF06B6D4).withAlpha(210),
                                                                          borderRadius: BorderRadius.circular(4),
                                                                        ),
                                                                        child: const Text(
                                                                          'AFTER',
                                                                          style: TextStyle(
                                                                            fontSize: 11.0,
                                                                            fontWeight: FontWeight.bold,
                                                                            color: Colors.black,
                                                                            letterSpacing: 0.6,
                                                                          ),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                                Positioned(
                                                                  left: (canvasW * _colorSplitPos.clamp(0.05, 0.95) - (14 / previewScale))
                                                                      .clamp(0.0, math.max<double>(0.0, canvasW - (28 / previewScale)))
                                                                      .toDouble(),
                                                                  top: 0,
                                                                  bottom: 0,
                                                                  width: 28 / previewScale,
                                                                  child: MouseRegion(
                                                                    cursor: SystemMouseCursors.resizeLeftRight,
                                                                    child: GestureDetector(
                                                                      behavior: HitTestBehavior.opaque,
                                                                      onHorizontalDragUpdate: (d) {
                                                                        setState(() {
                                                                          _colorSplitPos =
                                                                              (_colorSplitPos + d.delta.dx / canvasW)
                                                                                  .clamp(0.05, 0.95);
                                                                        });
                                                                      },
                                                                      child: Stack(
                                                                        alignment: Alignment.center,
                                                                        children: [
                                                                          Container(
                                                                            width: 2.2 / previewScale,
                                                                            color: const Color(0xFF06B6D4),
                                                                          ),
                                                                          Transform.scale(
                                                                            scale: 1 / previewScale,
                                                                            child: Container(
                                                                              width: 22,
                                                                              height: 22,
                                                                              decoration: BoxDecoration(
                                                                                color: const Color(0xFF06B6D4),
                                                                                shape: BoxShape.circle,
                                                                                border: Border.all(
                                                                                  color: Colors.white,
                                                                                  width: 1.5,
                                                                                ),
                                                                                boxShadow: const [
                                                                                  BoxShadow(
                                                                                    color: Colors.black54,
                                                                                    blurRadius: 6,
                                                                                  ),
                                                                                ],
                                                                              ),
                                                                              child: const Icon(
                                                                                Icons.code_rounded,
                                                                                size: 13,
                                                                                color: Colors.black,
                                                                              ),
                                                                            ),
                                                                          ),
                                                                        ],
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                              ],
                                                              if (_isAudioOnlyPreview)
                                                                Container(
                                                                  color: const Color(
                                                                      0xFF0A1020),
                                                                  alignment:
                                                                      Alignment
                                                                          .center,
                                                                  child: Column(
                                                                    mainAxisSize:
                                                                        MainAxisSize
                                                                            .min,
                                                                    children: [
                                                                      Container(
                                                                        padding:
                                                                            const EdgeInsets.all(14),
                                                                        decoration:
                                                                            BoxDecoration(
                                                                          color: Colors
                                                                              .greenAccent
                                                                              .withAlpha(28),
                                                                          shape:
                                                                              BoxShape.circle,
                                                                          border:
                                                                              Border.all(
                                                                            color: Colors
                                                                                .greenAccent
                                                                                .withAlpha(140),
                                                                          ),
                                                                        ),
                                                                        child:
                                                                            const Icon(
                                                                          Icons
                                                                              .audiotrack_rounded,
                                                                          size:
                                                                              32,
                                                                          color:
                                                                              Colors.greenAccent,
                                                                        ),
                                                                      ),
                                                                      const SizedBox(
                                                                          height:
                                                                              8),
                                                                      Padding(
                                                                        padding:
                                                                            const EdgeInsets.symmetric(
                                                                                horizontal: 16),
                                                                        child:
                                                                            Text(
                                                                          p.basename(
                                                                              _previewPath!),
                                                                          maxLines:
                                                                              1,
                                                                          overflow:
                                                                              TextOverflow.ellipsis,
                                                                          style:
                                                                              const TextStyle(
                                                                            fontSize:
                                                                                12,
                                                                            fontWeight:
                                                                                FontWeight.bold,
                                                                            color:
                                                                                Colors.white,
                                                                          ),
                                                                        ),
                                                                      ),
                                                                      const SizedBox(
                                                                          height:
                                                                              3),
                                                                      const Text(
                                                                        'Audio-Only Preview',
                                                                        style:
                                                                            TextStyle(
                                                                          fontSize: 11.0,
                                                                          color:
                                                                              Colors.greenAccent,
                                                                        ),
                                                                      ),
                                                                    ],
                                                                  ),
                                                                ),
                                                              ...(TimelineLayer.flattenVisible(_layers)
                                                                    .where((l) =>
                                                                        l.type !=
                                                                            'audio' &&
                                                                        _currentSec >=
                                                                            l.startSec &&
                                                                        _currentSec <=
                                                                            l.endSec)
                                                                    .toList()
                                                                  ..sort((a, b) => a.trackLane
                                                                      .compareTo(b.trackLane)))
                                                                  .map((layer) {
                                                                final isSel =
                                                                    layer.id ==
                                                                        _selectedLayerId;
                                                                final lStyle =
                                                                    _layerStyles[
                                                                            layer
                                                                                .id] ??
                                                                        LayerStyle();
                                                                final lFx =
                                                                    EffectsStore
                                                                        .of(layer
                                                                            .id);
                                                                final lKf =
                                                                    _evalKeyframes(
                                                                        lFx,
                                                                        _currentSec);

                                                                final effX =
                                                                    lKf?.xPos ??
                                                                        layer
                                                                            .xPos;
                                                                final effY =
                                                                    lKf?.yPos ??
                                                                        layer
                                                                            .yPos;
                                                                final effScale =
                                                                    lKf?.scale ??
                                                                        lStyle
                                                                            .scale;
                                                                final effRot = lKf
                                                                        ?.rotation ??
                                                                    lStyle
                                                                        .rotation;
                                                                final effOpacity =
                                                                    (lKf?.opacity ??
                                                                            lStyle
                                                                                .opacity)
                                                                        .clamp(
                                                                            0.0,
                                                                            1.0);
                                                                final effBlur =
                                                                    lKf?.blur ??
                                                                        lFx.blurStrength;
                                                                final effMaskSize =
                                                                    lKf?.maskSize ??
                                                                        lFx.maskSize;
                                                                final effMaskX =
                                                                    lKf?.maskX ??
                                                                        lFx.maskX;
                                                                final effMaskY =
                                                                    lKf?.maskY ??
                                                                        lFx.maskY;

                                                                final layerFontFam =
                                                                    _layerFontFamilies[
                                                                            layer
                                                                                .id] ??
                                                                        _loadedTextFontFamily;
                                                                final showBg =
                                                                    lStyle.hasBackground &&
                                                                        layer.bgOpacity >
                                                                            0.02;
                                                                final textShadows =
                                                                    lStyle.hasShadow
                                                                        ? [
                                                                            Shadow(
                                                                              color: ColorUtils.parseColor(lStyle.shadowColor, fallback: Colors.black).withOpacity(lStyle.shadowOpacity.clamp(0.0, 1.0)),
                                                                              blurRadius: lStyle.shadowBlur,
                                                                              offset: Offset(lStyle.shadowOffsetX, lStyle.shadowOffsetY),
                                                                            ),
                                                                          ]
                                                                        : null;

                                                                final imgSizeFactor =
                                                                    (layer.size / 500.0)
                                                                        .clamp(0.05, 12.0)
                                                                        .toDouble();
                                                                final effectiveLayerScale =
                                                                    (layer.type == 'image' || layer.type == 'video')
                                                                        ? (imgSizeFactor * effScale)
                                                                        : effScale;
                                                                final safeBorderScale =
                                                                    (effectiveLayerScale *
                                                                            previewScale)
                                                                        .clamp(0.05, 12.0)
                                                                        .toDouble();

                                                                if (layer.type == 'text' && lStyle.hasMotionPreset) {
                                                                  final motionSpec = MotionTextSpec(
                                                                    text: layer.formattedText,
                                                                    xPos: effX,
                                                                    yPos: effY,
                                                                    fontSize: layer.size,
                                                                    colorHex: layer.color,
                                                                    align: layer.align,
                                                                    letterSpacing: layer.letterSpacing,
                                                                    lineSpacing: layer.lineSpacing,
                                                                    bgOpacity: layer.bgOpacity,
                                                                    isBold: layer.isBold,
                                                                    fontFamily: lStyle.motionFontFamily.isNotEmpty
                                                                        ? lStyle.motionFontFamily
                                                                        : layerFontFam,
                                                                    fontPath: layer.fontPath,
                                                                    style: lStyle.copy()
                                                                      ..scale = effScale
                                                                      ..rotation = effRot
                                                                      ..opacity = effOpacity,
                                                                    isCounter: lStyle.motionCounterEnabled,
                                                                    counterStart: lStyle.motionCounterStart,
                                                                    counterEnd: lStyle.motionCounterEnd,
                                                                    counterPrefix: lStyle.motionCounterPrefix,
                                                                    counterSuffix: lStyle.motionCounterSuffix,
                                                                  );
                                                                  final localT = (_currentSec - layer.startSec).clamp(0.0, 99999.0);
                                                                  final durT = (layer.endSec - layer.startSec).clamp(0.2, 99999.0);
                                                                  return Positioned.fill(
                                                                    child: GestureDetector(
                                                                      behavior: HitTestBehavior.translucent,
                                                                      onTap: () => _selectLayer(layer),
                                                                      onPanStart: (_) => _selectLayer(layer),
                                                                      onPanUpdate: (details) {
                                                                        // Gesture is inside the FittedBox-scaled virtual canvas, so
                                                                        // Flutter has already mapped details.delta into virtual canvas
                                                                        // pixels (screen delta / previewScale). Normalize by canvas size.
                                                                        setState(() {
                                                                          layer.xPos = (layer.xPos + details.delta.dx / canvasW).clamp(-1.5, 2.5).toDouble();
                                                                          layer.yPos = (layer.yPos + details.delta.dy / canvasH).clamp(-1.5, 2.5).toDouble();
                                                                          layer.position = 'custom';
                                                                          if (lStyle.tickerEnabled && details.delta.dy.abs() > 0.5) {
                                                                            lStyle.tickerPosition = 'custom';
                                                                          }
                                                                          final kfIdx = lFx.keyframes.indexWhere((k) => (k.timeSec - _currentSec).abs() < 0.08);
                                                                          if (kfIdx != -1) {
                                                                            lFx.keyframes[kfIdx] = lFx.keyframes[kfIdx].copyWith(
                                                                              scale: lStyle.scale,
                                                                              rotation: lStyle.rotation,
                                                                              xPos: layer.xPos,
                                                                              yPos: layer.yPos,
                                                                              opacity: lStyle.opacity,
                                                                              blur: lFx.blurStrength,
                                                                              maskSize: lFx.maskSize,
                                                                              maskX: lFx.maskX,
                                                                              maskY: lFx.maskY,
                                                                            );
                                                                          }
                                                                        });
                                                                        _markHistoryDirty();
                                                                      },
                                                                      onPanEnd: (_) => _flushPendingHistory(),
                                                                      child: Stack(
                                                                        fit: StackFit.expand,
                                                                        children: [
                                                                          CustomPaint(
                                                                            painter: MotionTextPainter(
                                                                              spec: motionSpec,
                                                                              localSec: localT,
                                                                              durationSec: durT,
                                                                            ),
                                                                          ),
                                                                          if (isSel)
                                                                            Positioned(
                                                                              left: 8 / previewScale,
                                                                              top: 8 / previewScale,
                                                                              child: IgnorePointer(
                                                                                child: Transform.scale(
                                                                                  scale: 1 / previewScale,
                                                                                  alignment: Alignment.topLeft,
                                                                                  child: Container(
                                                                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                                                                    decoration: BoxDecoration(
                                                                                      color: const Color(0xFF06B6D4).withAlpha(210),
                                                                                      borderRadius: BorderRadius.circular(5),
                                                                                    ),
                                                                                    child: Text(
                                                                                      lStyle.tickerEnabled
                                                                                          ? 'TICKER (پٹی) • Drag to Move'
                                                                                          : 'MOTION TEXT • Drag to Move',
                                                                                      style: const TextStyle(
                                                                                        fontSize: 9.5,
                                                                                        fontWeight: FontWeight.bold,
                                                                                        color: Colors.black,
                                                                                      ),
                                                                                    ),
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                            ),
                                                                        ],
                                                                      ),
                                                                    ),
                                                                  );
                                                                }

                                                                return Center(
                                                                  child: OverflowBox(
                                                                    minWidth: 0,
                                                                    maxWidth: double.infinity,
                                                                    minHeight: 0,
                                                                    maxHeight: double.infinity,
                                                                    child: Transform
                                                                        .translate(
                                                                      offset:
                                                                          Offset(
                                                                        (effX -
                                                                                    0.5) *
                                                                                canvasW +
                                                                            lStyle
                                                                                .anchorX,
                                                                        (effY -
                                                                                    0.5) *
                                                                                canvasH +
                                                                            lStyle
                                                                                .anchorY,
                                                                      ),
                                                                      child:
                                                                          Opacity(
                                                                        opacity:
                                                                            effOpacity,
                                                                        child: Transform
                                                                            .rotate(
                                                                          angle: effRot *
                                                                              math.pi /
                                                                              180.0,
                                                                          child: Transform
                                                                              .scale(
                                                                            scale:
                                                                                effectiveLayerScale,
                                                                            child:
                                                                                _applyLiveEffects(
                                                                              fx: lFx,
                                                                              blurSigma:
                                                                                  effBlur,
                                                                              maskSize:
                                                                                  effMaskSize,
                                                                              maskX:
                                                                                  effMaskX,
                                                                              maskY:
                                                                                  effMaskY,
                                                                              child:
                                                                                  MouseRegion(
                                                                                cursor: SystemMouseCursors.move,
                                                                                child: GestureDetector(
                                                                                  onTap: () => _selectLayer(layer),
                                                                                  onPanStart: (_) => _selectLayer(layer),
                                                                                  onPanUpdate: (details) {
                                                                                    // details.delta is local to this GestureDetector, so it
                                                                                    // already includes the inverse FittedBox previewScale.
                                                                                    // Multiply by effectiveLayerScale to undo this layer's
                                                                                    // own Transform.scale, then normalize to virtual canvas.
                                                                                    setState(() {
                                                                                      final oldX = layer.xPos;
                                                                                      final oldY = layer.yPos;
                                                                                      final panGain = effectiveLayerScale.clamp(0.05, 15.0).toDouble();
                                                                                      layer.xPos = (layer.xPos + (details.delta.dx * panGain) / canvasW).clamp(-2.5, 3.5).toDouble();
                                                                                      layer.yPos = (layer.yPos + (details.delta.dy * panGain) / canvasH).clamp(-2.5, 3.5).toDouble();
                                                                                      layer.position = 'custom';
                                                                                      final dX = layer.xPos - oldX;
                                                                                      final dY = layer.yPos - oldY;
                                                                                      // If parked on an active keyframe, update it live; otherwise shift all keyframes (e.g. Pop/Pulse/Slide stickers!)
                                                                                      final kfIdx = lFx.keyframes.indexWhere((k) => (k.timeSec - _currentSec).abs() < 0.08);
                                                                                      if (kfIdx != -1) {
                                                                                        lFx.keyframes[kfIdx] = lFx.keyframes[kfIdx].copyWith(
                                                                                          scale: lStyle.scale,
                                                                                          rotation: lStyle.rotation,
                                                                                          xPos: layer.xPos,
                                                                                          yPos: layer.yPos,
                                                                                          opacity: lStyle.opacity,
                                                                                          blur: lFx.blurStrength,
                                                                                          maskSize: lFx.maskSize,
                                                                                          maskX: lFx.maskX,
                                                                                          maskY: lFx.maskY,
                                                                                          maskRadius: lFx.maskRadius,
                                                                                        );
                                                                                      } else if (lFx.keyframes.isNotEmpty) {
                                                                                        for (int ki = 0; ki < lFx.keyframes.length; ki++) {
                                                                                          final kk = lFx.keyframes[ki];
                                                                                          lFx.keyframes[ki] = kk.copyWith(
                                                                                            xPos: kk.xPos + dX,
                                                                                            yPos: kk.yPos + dY,
                                                                                          );
                                                                                        }
                                                                                      }
                                                                                    });
                                                                                    _markHistoryDirty();
                                                                                  },
                                                                                  onPanEnd: (_) => _flushPendingHistory(),
                                                                                  child: Container(
                                                                                    padding: (isSel && layer.type != 'shape' && layer.type != 'image') ? const EdgeInsets.all(2) : EdgeInsets.zero,
                                                                                    foregroundDecoration: isSel
                                                                                        ? BoxDecoration(
                                                                                            border: Border.all(
                                                                                              color: const Color(0xFF06B6D4),
                                                                                              width: (1.5 / safeBorderScale).clamp(0.25, 40.0).toDouble(),
                                                                                            ),
                                                                                            borderRadius: BorderRadius.circular((layer.type == 'shape' || layer.type == 'image') ? 2 : 6),
                                                                                          )
                                                                                        : null,
                                                                                    child: layer.type == 'image'
                                                                                        ? _applyAdjustmentPreviewEffects(
                                                                                            layer,
                                                                                            SizedBox(
                                                                                            width: canvasW,
                                                                                            height: canvasH,
                                                                                            child: lStyle.isEditableSticker
                                                                                                ? CustomPaint(
                                                                                                    painter: EditableStickerPreviewPainter(
                                                                                                      style: lStyle,
                                                                                                    ),
                                                                                                  )
                                                                                                : Image.file(
                                                                                                    File(layer.content),
                                                                                                    fit: BoxFit.contain,
                                                                                                    filterQuality: FilterQuality.medium,
                                                                                                  ),
                                                                                          )
                                                                                          )
                                                                                        : layer.type == 'video'
                                                                                            ? () {
                                                                                                final needsAlpha = _needsAlphaPngPreview(layer, lFx);
                                                                                                if (needsAlpha) {
                                                                                                  _ensureV2OverlayPreviewFrames(layer, lFx, prioritize: true);
                                                                                                  final prevCache = _v2OverlayPreviewCache[layer.id];
                                                                                                  if (prevCache != null && prevCache.frames.isNotEmpty) {
                                                                                                    final localT = (_currentSec - layer.startSec).clamp(0.0, 99999.0);
                                                                                                    final fIdx = (localT * prevCache.fps)
                                                                                                        .floor()
                                                                                                        .clamp(0, prevCache.frames.length - 1);
                                                                                                    return _applyAdjustmentPreviewEffects(
                                                                                                      layer,
                                                                                                      SizedBox(
                                                                                                        width: canvasW,
                                                                                                        height: canvasH,
                                                                                                        child: Image.file(
                                                                                                          File(prevCache.frames[fIdx]),
                                                                                                          fit: BoxFit.contain,
                                                                                                          gaplessPlayback: true,
                                                                                                          filterQuality: FilterQuality.medium,
                                                                                                        ),
                                                                                                      ),
                                                                                                    );
                                                                                                  }
                                                                                                }
                                                                                                // Native 30/60 FPS live video player for V2+ clips (instant playback, zero lag!)
                                                                                                final liveCtrl = _v2VideoControllerFor(layer);
                                                                                                if (liveCtrl != null) {
                                                                                                  return _applyAdjustmentPreviewEffects(
                                                                                                    layer,
                                                                                                    SizedBox(
                                                                                                      width: canvasW,
                                                                                                      height: canvasH,
                                                                                                      child: Video(
                                                                                                        controller: liveCtrl,
                                                                                                        fit: BoxFit.contain,
                                                                                                        controls: (state) =>
                                                                                                            const SizedBox.shrink(),
                                                                                                      ),
                                                                                                    ),
                                                                                                  );
                                                                                                }
                                                                                                final durKey = (layer.endSec - layer.startSec)
                                                                                                    .clamp(0.5, 60.0)
                                                                                                    .toStringAsFixed(1);
                                                                                                final sigKey =
                                                                                                    '${layer.id}|${layer.content}|${layer.sourceOffsetSec.toStringAsFixed(2)}|$durKey|${lFx.chromaKeyEnabled}|${lFx.chromaKeyColor}|${lFx.chromaSimilarity.toStringAsFixed(2)}|${lFx.chromaBlend.toStringAsFixed(2)}|${lFx.chromaDespill}|${lFx.chromaSpillSuppression.toStringAsFixed(2)}|${lFx.chromaEdgeFeather.toStringAsFixed(1)}';
                                                                                                final previewFailed = _v2OverlayPreviewFailed.contains(sigKey);
                                                                                                return _applyAdjustmentPreviewEffects(
                                                                                                  layer,
                                                                                                  Container(
                                                                                                    padding: const EdgeInsets.symmetric(
                                                                                                        horizontal: 10, vertical: 6),
                                                                                                    decoration: BoxDecoration(
                                                                                                      color: StudioTheme.current.bgPanel
                                                                                                          .withAlpha(205),
                                                                                                      borderRadius: BorderRadius.circular(8),
                                                                                                      border: Border.all(
                                                                                                        color: previewFailed
                                                                                                            ? const Color(0xFFF59E0B)
                                                                                                            : const Color(0xFF4ADE80),
                                                                                                        width: 1.4,
                                                                                                      ),
                                                                                                    ),
                                                                                                    child: Row(
                                                                                                      mainAxisSize: MainAxisSize.min,
                                                                                                      children: [
                                                                                                        Icon(
                                                                                                          previewFailed
                                                                                                              ? Icons.videocam_rounded
                                                                                                              : Icons
                                                                                                                  .auto_awesome_motion_rounded,
                                                                                                          size: 14,
                                                                                                          color: previewFailed
                                                                                                              ? const Color(0xFFF59E0B)
                                                                                                              : const Color(0xFF4ADE80),
                                                                                                        ),
                                                                                                        const SizedBox(width: 6),
                                                                                                        Text(
                                                                                                          previewFailed
                                                                                                              ? 'V2 Video Overlay: ${layer.name}'
                                                                                                              : 'Loading Live Preview: ${layer.name}...',
                                                                                                          style: const TextStyle(
                                                                                                            fontSize: 11.5,
                                                                                                            fontWeight: FontWeight.bold,
                                                                                                            color: Colors.white,
                                                                                                          ),
                                                                                                        ),
                                                                                                      ],
                                                                                                    ),
                                                                                                  ),
                                                                                                );
                                                                                              }()
                                                                                            : layer.type == 'shape'
                                                                                                ? _buildShapePreviewWidget(layer, lStyle, canvasW, canvasH)
                                                                                            : ConstrainedBox(
                                                                                                constraints: BoxConstraints(
                                                                                                  maxWidth: canvasW * 0.94,
                                                                                                ),
                                                                                                child: Container(
                                                                                                  padding: EdgeInsets.symmetric(
                                                                                                    horizontal: (lStyle.bgPaddingH * 0.65).clamp(0.0, 60.0),
                                                                                                    vertical: (lStyle.bgPaddingV * 0.65).clamp(0.0, 60.0),
                                                                                                  ),
                                                                                                  decoration: showBg
                                                                                                      ? BoxDecoration(
                                                                                                          color: ColorUtils.parseColor(lStyle.bgColor, fallback: Colors.black).withOpacity(layer.bgOpacity.clamp(0.0, 1.0)),
                                                                                                          borderRadius: BorderRadius.circular(lStyle.bgCornerRadius),
                                                                                                        )
                                                                                                      : null,
                                                                                                  child: _buildStrokedText(
                                                                                                    text: layer.formattedText,
                                                                                                    textAlign: layer.align == 'left'
                                                                                                        ? TextAlign.left
                                                                                                        : layer.align == 'right'
                                                                                                            ? TextAlign.right
                                                                                                            : TextAlign.center,
                                                                                                    textDirection: lStyle.isRtl ? TextDirection.rtl : TextDirection.ltr,
                                                                                                    // Virtual-canvas px; outer Transform.scale applies layer scale,
                                                                                                    // matching export drawtext fontSize = size * style.scale.
                                                                                                    fontSize: layer.size.toDouble().clamp(10.0, 420.0),
                                                                                                    fillColor: ColorUtils.parseColor(layer.color),
                                                                                                    isBold: layer.isBold,
                                                                                                    isItalic: lStyle.isItalic,
                                                                                                    isUnderline: lStyle.isUnderline,
                                                                                                    hasFill: lStyle.hasFill,
                                                                                                    letterSpacing: layer.letterSpacing * 0.5,
                                                                                                    lineHeight: layer.lineSpacing,
                                                                                                    hasStroke: lStyle.hasStroke,
                                                                                                    strokeColor: ColorUtils.parseColor(lStyle.strokeColor, fallback: Colors.black),
                                                                                                    strokeWidth: lStyle.strokeWidth,
                                                                                                    shadows: textShadows,
                                                                                                    fontFamily: layerFontFam,
                                                                                                  ),
                                                                                                ),
                                                                                              ),
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                            ),
                                                                          ),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                );
                                                              }),
                                                              if (activeCaption !=
                                                                  null)
                                                                _buildLiveAnimatedCaptionOverlay(
                                                                  activeCaption,
                                                                  styleOverride:
                                                                      _captionStyle,
                                                                  fontFamilyOverride:
                                                                      _loadedCaptionFontFamily,
                                                                  trackId: 'C1',
                                                                  canvasW:
                                                                      canvasW,
                                                                  canvasH:
                                                                      canvasH,
                                                                ),
                                                              for (final extraTrack
                                                                  in _extraCaptionTracks)
                                                                if (_activeCaptionForList(
                                                                        extraTrack
                                                                            .captions,
                                                                        extraTrack
                                                                            .style
                                                                            .isVisible) !=
                                                                    null)
                                                                  _buildLiveAnimatedCaptionOverlay(
                                                                    _activeCaptionForList(
                                                                      extraTrack
                                                                          .captions,
                                                                      extraTrack
                                                                          .style
                                                                          .isVisible,
                                                                    )!,
                                                                    styleOverride:
                                                                        extraTrack
                                                                            .style,
                                                                    fontFamilyOverride:
                                                                        _extraCaptionFontFamilies[
                                                                            extraTrack
                                                                                .id],
                                                                    trackId:
                                                                        extraTrack
                                                                            .id,
                                                                    canvasW:
                                                                        canvasW,
                                                                    canvasH:
                                                                        canvasH,
                                                                  ),
                                                              if (activeFx != null &&
                                                                  activeFx
                                                                      .chromaKeyEnabled)
                                                                Positioned(
                                                                  left: 8 / previewScale,
                                                                  top: 8 / previewScale,
                                                                  child: IgnorePointer(
                                                                    child: Transform.scale(
                                                                      scale: 1 / previewScale,
                                                                      alignment: Alignment.topLeft,
                                                                      child: Container(
                                                                        padding: const EdgeInsets.symmetric(
                                                                            horizontal: 7,
                                                                            vertical: 3),
                                                                        decoration: BoxDecoration(
                                                                          color: Colors.black.withAlpha(185),
                                                                          borderRadius: BorderRadius.circular(12),
                                                                          border: Border.all(
                                                                            color: activeFx.chromaKeyColor == 'blue'
                                                                                ? const Color(0xFF3B82F6)
                                                                                : const Color(0xFF22C55E),
                                                                          ),
                                                                        ),
                                                                        child: Row(
                                                                          mainAxisSize: MainAxisSize.min,
                                                                          children: [
                                                                            Container(
                                                                              width: 7,
                                                                              height: 7,
                                                                              decoration: BoxDecoration(
                                                                                color: activeFx.chromaKeyColor == 'blue'
                                                                                    ? const Color(0xFF3B82F6)
                                                                                    : const Color(0xFF22C55E),
                                                                                shape: BoxShape.circle,
                                                                              ),
                                                                            ),
                                                                            const SizedBox(width: 5),
                                                                            Text(
                                                                              'Chroma Key: ${activeFx.chromaKeyColor == 'blue' ? 'BLUE' : 'GREEN'}',
                                                                              style: const TextStyle(
                                                                                fontSize: 11.0,
                                                                                fontWeight: FontWeight.bold,
                                                                                color: Colors.white,
                                                                              ),
                                                                            ),
                                                                          ],
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                              if (_safeZoneMode != 'off')
                                                                Positioned.fill(
                                                                  child: IgnorePointer(
                                                                    child: CustomPaint(
                                                                      painter: _SafeZoneGuidePainter(
                                                                        mode: _safeZoneMode,
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                              if (_isDragging)
                                                                Positioned.fill(
                                                                  child: IgnorePointer(
                                                                    child: Center(
                                                                      child: Transform.scale(
                                                                        scale: 1 / previewScale,
                                                                        child: SizedBox(
                                                                          width: viewportW,
                                                                          height: viewportH,
                                                                          child: Container(
                                                                            color: th.bgBase.withAlpha(190),
                                                                            alignment: Alignment.center,
                                                                            child: Container(
                                                                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                                                                              decoration: BoxDecoration(
                                                                                color: th.bgPanel,
                                                                                borderRadius: BorderRadius.circular(12),
                                                                                border: Border.all(color: th.accent, width: 1.6),
                                                                              ),
                                                                              child: Column(
                                                                                mainAxisSize: MainAxisSize.min,
                                                                                children: [
                                                                                  Icon(Icons.file_upload_rounded, size: 28, color: th.accent),
                                                                                  const SizedBox(height: 8),
                                                                                  Text(
                                                                                    'Drop Video, Audio, Image or SRT Here',
                                                                                    style: TextStyle(
                                                                                      fontSize: 13,
                                                                                      fontWeight: FontWeight.w700,
                                                                                      color: th.textPrimary,
                                                                                    ),
                                                                                  ),
                                                                                ],
                                                                              ),
                                                                            ),
                                                                          ),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                            ],
                                                          );

                                                          // Uniformly scale the fixed virtual-canvas
                                                          // composition into the current preview viewport.
                                                          // Viewport-pixel UI chrome stays outside the
                                                          // scaled canvas so it remains usable in a
                                                          // small/docked preview.
                                                          return Stack(
                                                            fit: StackFit.expand,
                                                            children: [
                                                              _PreviewZoomViewport(
                                                                vibeController:
                                                                    _vibeFeedback,
                                                                child: Stack(
                                                                  fit: StackFit.expand,
                                                                  children: [
                                                                    FittedBox(
                                                                      fit: BoxFit.contain,
                                                                      child: SizedBox(
                                                                        width: canvasW,
                                                                        height: canvasH,
                                                                        child: composition,
                                                                      ),
                                                                    ),
                                                                    Positioned.fill(
                                                                      child: VibeFeedbackOverlay(
                                                                        controller:
                                                                            _vibeFeedback,
                                                                        currentSeconds:
                                                                            liveSec,
                                                                        onSave: (item) {
                                                                          if (!mounted) {
                                                                            return;
                                                                          }
                                                                          _vibeFeedback
                                                                              .addItem(item);
                                                                        },
                                                                        onClose: () =>
                                                                            _vibeFeedback
                                                                                .setAnnotating(
                                                                                    false),
                                                                        onOpenFixList:
                                                                            _openVibeFixList,
                                                                        onSendToAgent:
                                                                            _sendFixListToAgent,
                                                                      ),
                                                                    ),
                                                                  ],
                                                                ),
                                                              ),
                                                              Positioned(
                                                                top: 8,
                                                                right: 8,
                                                                child: PlayerProControls(
                                                                  playbackRate: _previewPlaybackRate,
                                                                  onPlaybackRateChanged: (rate) async {
                                                                    setState(() => _previewPlaybackRate = rate);
                                                                    try {
                                                                      await _player.setRate(rate);
                                                                    } catch (error) {
                                                                      _setStatus('Unable to change preview playback speed: $error');
                                                                    }
                                                                  },
                                                                  quality: _previewQuality,
                                                                  onQualityChanged: (quality) => setState(() => _previewQuality = quality),
                                                                  splitEnabled: _colorSplitScreen,
                                                                  onSplitChanged: (enabled) => setState(() {
                                                                    _colorSplitScreen = enabled;
                                                                    if (enabled) _colorBeforeAfter = false;
                                                                  }),
                                                                  splitPosition: _colorSplitPos,
                                                                  onSplitPositionChanged: (position) => setState(() => _colorSplitPos = position),
                                                                  audioSources: _audioVuSourcesAt(
                                                                    _playheadPosNotifier.value.inMilliseconds / 1000.0,
                                                                  ),
                                                                  isPlaying: _isPlaying,
                                                                ),
                                                              ),
                                                            ],
                                                          );
                                                            },
                                                          );
                                                        },
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                                    Center(
                                                      child: ConstrainedBox(
                                                        constraints:
                                                            BoxConstraints(
                                                          maxWidth:
                                                              controlsMaxW,
                                                        ),
                                                        child: Container(
                                                          margin:
                                                              const EdgeInsets
                                                                  .fromLTRB(
                                                                  8, 4, 8, 7),
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                                  horizontal:
                                                                      10,
                                                                  vertical: 2),
                                                          decoration:
                                                              BoxDecoration(
                                                            color: th.bgPanel
                                                                .withAlpha(235),
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        18),
                                                            border: Border.all(
                                                                color: th
                                                                    .borderStrong),
                                                            boxShadow: [
                                                              BoxShadow(
                                                                color: Colors
                                                                    .black
                                                                    .withAlpha(
                                                                        95),
                                                                blurRadius: 12,
                                                                offset:
                                                                    const Offset(
                                                                        0, 3),
                                                              ),
                                                            ],
                                                          ),
                                                          child: LayoutBuilder(
                                                            builder: (context, constraints) {
                                                              final barWidth = constraints.maxWidth.isFinite
                                                                  ? constraints.maxWidth
                                                                  : 480.0;
                                                              final isWide = barWidth >= 480;
                                                              final isTiny = barWidth < 360;
                                                              final flagCompact = barWidth < 520;
                                                              final flagDisabled = _isAnyBusy ||
                                                                  _activePreviewClip == null;

                                                              double maxSec() {
                                                                return (_hasTimelineContent
                                                                        ? _playableTimelineEndSec
                                                                        : (_totalDur.inMilliseconds / 1000.0))
                                                                    .clamp(0.1, 99999.0)
                                                                    .toDouble();
                                                              }

                                                              double liveSec(Duration pos) {
                                                                return (pos.inMilliseconds / 1000.0)
                                                                    .clamp(0.0, maxSec())
                                                                    .toDouble();
                                                              }

                                                              Widget buildTimecode(Duration livePos) {
                                                                final max = maxSec();
                                                                return Text(
                                                                  '${_formatDuration(livePos)} / ${_formatDuration(Duration(milliseconds: (max * 1000).round()))}',
                                                                  maxLines: 1,
                                                                  softWrap: false,
                                                                  overflow: TextOverflow.ellipsis,
                                                                  style: const TextStyle(
                                                                    fontSize: 11.5,
                                                                    fontFamily: 'Consolas',
                                                                    color: Colors.white70,
                                                                    fontFeatures: [FontFeature.tabularFigures()],
                                                                  ),
                                                                );
                                                              }

                                                              Widget buildTimecodeValue() {
                                                                return ValueListenableBuilder<Duration>(
                                                                  valueListenable: _playheadPosNotifier,
                                                                  builder: (ctx, livePos, _) => buildTimecode(livePos),
                                                                );
                                                              }

                                                              Widget buildSeekSlider(Duration livePos) {
                                                                return ClipRect(
                                                                  child: SliderTheme(
                                                                    data: SliderTheme.of(context).copyWith(
                                                                      trackHeight: 3,
                                                                      thumbShape: const RoundSliderThumbShape(
                                                                        enabledThumbRadius: 5,
                                                                      ),
                                                                      overlayShape: const RoundSliderOverlayShape(
                                                                        overlayRadius: 9,
                                                                      ),
                                                                    ),
                                                                    child: Slider(
                                                                      value: liveSec(livePos),
                                                                      min: 0.0,
                                                                      max: maxSec(),
                                                                      activeColor: const Color(0xFF06B6D4),
                                                                      inactiveColor: Colors.white12,
                                                                      onChanged: (v) => _seekToSeconds(v),
                                                                    ),
                                                                  ),
                                                                );
                                                              }

                                                              Widget buildSeekValue() {
                                                                return ValueListenableBuilder<Duration>(
                                                                  valueListenable: _playheadPosNotifier,
                                                                  builder: (ctx, livePos, _) => buildSeekSlider(livePos),
                                                                );
                                                              }

                                                              Widget buildMuteButton() {
                                                                return IconButton(
                                                                  visualDensity: VisualDensity.compact,
                                                                  padding: EdgeInsets.zero,
                                                                  constraints: const BoxConstraints(
                                                                    minWidth: 28,
                                                                    minHeight: 28,
                                                                    maxWidth: 28,
                                                                    maxHeight: 28,
                                                                  ),
                                                                  tooltip: 'Mute / Unmute (M)',
                                                                  icon: Icon(
                                                                    _volume == 0
                                                                        ? Icons.volume_off_rounded
                                                                        : Icons.volume_up_rounded,
                                                                    size: 16,
                                                                    color: Colors.white54,
                                                                  ),
                                                                  onPressed: _toggleMute,
                                                                );
                                                              }

                                                              Widget buildVolumeSlider(double width) {
                                                                return SizedBox(
                                                                  width: width,
                                                                  height: 28,
                                                                  child: ClipRect(
                                                                    child: SliderTheme(
                                                                      data: SliderTheme.of(context).copyWith(
                                                                        trackHeight: 3,
                                                                        thumbShape: const RoundSliderThumbShape(
                                                                          enabledThumbRadius: 5.5,
                                                                        ),
                                                                        overlayShape: const RoundSliderOverlayShape(
                                                                          overlayRadius: 9,
                                                                        ),
                                                                      ),
                                                                      child: Slider(
                                                                        value: _volume,
                                                                        min: 0,
                                                                        max: 100,
                                                                        activeColor: const Color(0xFFA855F7),
                                                                        inactiveColor: Colors.white12,
                                                                        onChanged: (v) {
                                                                          setState(() => _volume = v);
                                                                          _syncActivePlayerVolume();
                                                                        },
                                                                      ),
                                                                    ),
                                                                  ),
                                                                );
                                                              }

                                                              void openVolumePopup() {
                                                                showDialog<void>(
                                                                  context: context,
                                                                  builder: (dialogContext) {
                                                                    return StatefulBuilder(
                                                                      builder: (innerContext, setDialogState) {
                                                                        return AlertDialog(
                                                                          backgroundColor: const Color(0xFF17171C),
                                                                          contentPadding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
                                                                          content: Row(
                                                                            mainAxisSize: MainAxisSize.min,
                                                                            children: [
                                                                              Icon(
                                                                                _volume == 0
                                                                                    ? Icons.volume_off_rounded
                                                                                    : Icons.volume_up_rounded,
                                                                                size: 18,
                                                                                color: Colors.white70,
                                                                              ),
                                                                              const SizedBox(width: 8),
                                                                              SizedBox(
                                                                                width: 150,
                                                                                child: SliderTheme(
                                                                                  data: SliderTheme.of(innerContext).copyWith(
                                                                                    trackHeight: 3,
                                                                                    thumbShape: const RoundSliderThumbShape(
                                                                                      enabledThumbRadius: 5.5,
                                                                                    ),
                                                                                    overlayShape: const RoundSliderOverlayShape(
                                                                                      overlayRadius: 9,
                                                                                    ),
                                                                                  ),
                                                                                  child: Slider(
                                                                                    value: _volume,
                                                                                    min: 0,
                                                                                    max: 100,
                                                                                    activeColor: const Color(0xFFA855F7),
                                                                                    inactiveColor: Colors.white12,
                                                                                    onChanged: (v) {
                                                                                      // ignore: invalid_use_of_protected_member
                                                                                      setState(() => _volume = v);
                                                                                      _syncActivePlayerVolume();
                                                                                      setDialogState(() {});
                                                                                    },
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                              const SizedBox(width: 8),
                                                                              SizedBox(
                                                                                width: 30,
                                                                                child: Text(
                                                                                  '${_volume.round()}',
                                                                                  textAlign: TextAlign.right,
                                                                                  maxLines: 1,
                                                                                  style: const TextStyle(
                                                                                    fontSize: 11,
                                                                                    color: Colors.white70,
                                                                                    fontFeatures: [FontFeature.tabularFigures()],
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                            ],
                                                                          ),
                                                                        );
                                                                      },
                                                                    );
                                                                  },
                                                                );
                                                              }

                                                              Widget buildVolumePopupButton() {
                                                                return IconButton(
                                                                  visualDensity: VisualDensity.compact,
                                                                  padding: EdgeInsets.zero,
                                                                  constraints: const BoxConstraints(
                                                                    minWidth: 28,
                                                                    minHeight: 28,
                                                                    maxWidth: 28,
                                                                    maxHeight: 28,
                                                                  ),
                                                                  tooltip: 'Volume',
                                                                  icon: const Icon(
                                                                    Icons.tune_rounded,
                                                                    size: 16,
                                                                    color: Color(0xFFA855F7),
                                                                  ),
                                                                  onPressed: openVolumePopup,
                                                                );
                                                              }

                                                              Widget buildFlagButton({
                                                                required bool compact,
                                                                required bool showLabel,
                                                              }) {
                                                                return Tooltip(
                                                                  message: 'Flag AI',
                                                                  child: InkWell(
                                                                    onTap: flagDisabled ? null : _handleFlagFrameToAi,
                                                                    borderRadius: BorderRadius.circular(5),
                                                                    child: Container(
                                                                      width: compact ? 30 : null,
                                                                      height: compact ? 28 : null,
                                                                      alignment: compact ? Alignment.center : null,
                                                                      padding: compact
                                                                          ? EdgeInsets.zero
                                                                          : const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                                                      decoration: BoxDecoration(
                                                                        color: const Color(0xFFEA580C).withValues(
                                                                          alpha: flagDisabled ? 0.12 : 0.25,
                                                                        ),
                                                                        borderRadius: BorderRadius.circular(5),
                                                                        border: Border.all(
                                                                          color: const Color(0xFFF97316).withValues(
                                                                            alpha: flagDisabled ? 0.20 : 0.65,
                                                                          ),
                                                                        ),
                                                                      ),
                                                                      child: Row(
                                                                        mainAxisSize: MainAxisSize.min,
                                                                        children: [
                                                                          Icon(
                                                                            Icons.flag_rounded,
                                                                            size: compact ? 15 : 13,
                                                                            color: flagDisabled
                                                                                ? Colors.white30
                                                                                : const Color(0xFFFDBA74),
                                                                          ),
                                                                          if (showLabel) ...[
                                                                            const SizedBox(width: 3),
                                                                            Text(
                                                                              'AI',
                                                                              maxLines: 1,
                                                                              style: TextStyle(
                                                                                fontSize: 10,
                                                                                fontWeight: FontWeight.w700,
                                                                                color: flagDisabled
                                                                                    ? Colors.white30
                                                                                    : const Color(0xFFFDBA74),
                                                                              ),
                                                                            ),
                                                                          ],
                                                                        ],
                                                                      ),
                                                                    ),
                                                                  ),
                                                                );
                                                              }

                                                              Widget buildVibeButtons({
                                                                required bool compact,
                                                              }) {
                                                                return ListenableBuilder(
                                                                  listenable: _vibeFeedback,
                                                                  builder: (ctx, _) =>
                                                                      VibeFeedbackEntryButtons(
                                                                    count: _vibeFeedback
                                                                        .items
                                                                        .length,
                                                                    active: _vibeFeedback
                                                                        .annotating,
                                                                    compact: compact,
                                                                    onAnnotate:
                                                                        _toggleVibeAnnotation,
                                                                    onOpenList:
                                                                        _openVibeFixList,
                                                                  ),
                                                                );
                                                              }

                                                              Widget buildPreviousButton() {
                                                                return IconButton(
                                                                  visualDensity: VisualDensity.compact,
                                                                  padding: EdgeInsets.zero,
                                                                  constraints: const BoxConstraints(
                                                                    minWidth: 26,
                                                                    minHeight: 26,
                                                                    maxWidth: 26,
                                                                    maxHeight: 26,
                                                                  ),
                                                                  tooltip: 'Previous Frame (Left Arrow)',
                                                                  icon: const Icon(
                                                                    Icons.skip_previous_rounded,
                                                                    size: 17,
                                                                    color: Colors.white70,
                                                                  ),
                                                                  onPressed: () => _stepFrames(-1),
                                                                );
                                                              }

                                                              Widget buildPlayButton() {
                                                                return IconButton(
                                                                  visualDensity: VisualDensity.compact,
                                                                  padding: EdgeInsets.zero,
                                                                  constraints: const BoxConstraints(
                                                                    minWidth: 30,
                                                                    minHeight: 28,
                                                                    maxWidth: 30,
                                                                    maxHeight: 28,
                                                                  ),
                                                                  tooltip: 'Play / Pause (Space)',
                                                                  icon: Icon(
                                                                    _isPlaying
                                                                        ? Icons.pause_circle_filled_rounded
                                                                        : Icons.play_circle_filled_rounded,
                                                                    color: const Color(0xFF06B6D4),
                                                                    size: 24,
                                                                  ),
                                                                  onPressed: _togglePlayPause,
                                                                );
                                                              }

                                                              Widget buildNextButton() {
                                                                return IconButton(
                                                                  visualDensity: VisualDensity.compact,
                                                                  padding: EdgeInsets.zero,
                                                                  constraints: const BoxConstraints(
                                                                    minWidth: 26,
                                                                    minHeight: 26,
                                                                    maxWidth: 26,
                                                                    maxHeight: 26,
                                                                  ),
                                                                  tooltip: 'Next Frame (Right Arrow)',
                                                                  icon: const Icon(
                                                                    Icons.skip_next_rounded,
                                                                    size: 17,
                                                                    color: Colors.white70,
                                                                  ),
                                                                  onPressed: () => _stepFrames(1),
                                                                );
                                                              }

                                                              Widget buildFullscreenButton() {
                                                                return IconButton(
                                                                  visualDensity: VisualDensity.compact,
                                                                  padding: EdgeInsets.zero,
                                                                  constraints: const BoxConstraints(
                                                                    minWidth: 26,
                                                                    minHeight: 26,
                                                                    maxWidth: 26,
                                                                    maxHeight: 26,
                                                                  ),
                                                                  tooltip: _isFullScreen
                                                                      ? 'Exit Full Screen (Esc / F)'
                                                                      : 'Full Screen Preview (F)',
                                                                  icon: Icon(
                                                                    _isFullScreen
                                                                        ? Icons.fullscreen_exit_rounded
                                                                        : Icons.fullscreen_rounded,
                                                                    size: 19,
                                                                    color: const Color(0xFF06B6D4),
                                                                  ),
                                                                  onPressed: () => setState(() => _isFullScreen = !_isFullScreen),
                                                                );
                                                              }

                                                              if (isWide) {
                                                                return ClipRect(
                                                                  child: Row(
                                                                    children: [
                                                                      buildPreviousButton(),
                                                                      buildPlayButton(),
                                                                      buildNextButton(),
                                                                      const SizedBox(width: 6),
                                                                      buildTimecodeValue(),
                                                                      const SizedBox(width: 6),
                                                                      Expanded(child: buildSeekValue()),
                                                                      const SizedBox(width: 6),
                                                                      Row(
                                                                        mainAxisSize: MainAxisSize.min,
                                                                        children: [
                                                                          buildMuteButton(),
                                                                          const SizedBox(width: 4),
                                                                          buildVolumeSlider(68),
                                                                        ],
                                                                      ),
                                                                      const SizedBox(width: 6),
                                                                      buildFlagButton(
                                                                        compact: flagCompact,
                                                                        showLabel: !flagCompact,
                                                                      ),
                                                                      const SizedBox(width: 4),
                                                                      buildVibeButtons(compact: false),
                                                                      const SizedBox(width: 4),
                                                                      buildFullscreenButton(),
                                                                    ],
                                                                  ),
                                                                );
                                                              }

                                                              if (!isTiny) {
                                                                return ClipRect(
                                                                  child: Row(
                                                                    children: [
                                                                      buildPreviousButton(),
                                                                      buildPlayButton(),
                                                                      buildNextButton(),
                                                                      const SizedBox(width: 4),
                                                                      buildTimecodeValue(),
                                                                      const SizedBox(width: 4),
                                                                      Expanded(child: buildSeekValue()),
                                                                      const SizedBox(width: 4),
                                                                      buildMuteButton(),
                                                                      const SizedBox(width: 4),
                                                                      buildVolumePopupButton(),
                                                                      const SizedBox(width: 4),
                                                                      buildFlagButton(compact: true, showLabel: false),
                                                                      const SizedBox(width: 4),
                                                                      buildVibeButtons(compact: true),
                                                                      const SizedBox(width: 4),
                                                                      buildFullscreenButton(),
                                                                    ],
                                                                  ),
                                                                );
                                                              }

                                                              return ClipRect(
                                                                child: Column(
                                                                  mainAxisSize: MainAxisSize.min,
                                                                  children: [
                                                                    Row(
                                                                      children: [
                                                                        buildPreviousButton(),
                                                                        buildPlayButton(),
                                                                        buildNextButton(),
                                                                        const SizedBox(width: 4),
                                                                        Expanded(
                                                                          child: Align(
                                                                            alignment: Alignment.centerLeft,
                                                                            child: buildTimecodeValue(),
                                                                          ),
                                                                        ),
                                                                        const SizedBox(width: 4),
                                                                        buildFullscreenButton(),
                                                                      ],
                                                                    ),
                                                                    const SizedBox(height: 2),
                                                                    Row(
                                                                      children: [
                                                                        Expanded(child: buildSeekValue()),
                                                                        const SizedBox(width: 4),
                                                                        buildMuteButton(),
                                                                        const SizedBox(width: 4),
                                                                        buildVolumeSlider(50),
                                                                        const SizedBox(width: 4),
                                                                        buildFlagButton(compact: true, showLabel: false),
                                                                        const SizedBox(width: 4),
                                                                        buildVibeButtons(compact: true),
                                                                      ],
                                                                    ),
                                                                  ],
                                                                ),
                                                              );
                                                            },
                                                          ),
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                );
                                              },
                                            ),
                                          ),
                                        ],
                                      ),
                              )
    );
  }

  Widget _buildLiveTransitionPreview({
    required VideoClipItem clipA,
    required VideoClipItem clipB,
    required String trId,
    required double progress,
    required BoxFit fitMode,
  }) {
    final pRaw = progress.clamp(0.0, 1.0).toDouble();
    final pSmooth = pRaw * pRaw * (3.0 - 2.0 * pRaw); // cubic ease-in-out
    final widgetA = _buildTransitionMediaSide(clipA, fitMode, isEndFrame: true);
    final widgetB = _buildTransitionMediaSide(clipB, fitMode, isEndFrame: false);

    // 1. Fade Black / White / Grays (2-phase dip through color)
    if (trId == 'fadeblack' || trId == 'fadewhite' || trId == 'fadegrays') {
      final dipColor = trId == 'fadewhite'
          ? Colors.white
          : (trId == 'fadegrays' ? const Color(0xFF808080) : Colors.black);
      final showB = pRaw >= 0.5;
      final dipAlpha = showB
          ? ((1.0 - ((pRaw - 0.5) * 2.0)).clamp(0.0, 1.0))
          : ((pRaw * 2.0).clamp(0.0, 1.0));
      return Stack(
        fit: StackFit.expand,
        children: [
          showB ? widgetB : widgetA,
          ColoredBox(color: dipColor.withOpacity(dipAlpha)),
        ],
      );
    }

    // 2. Slides & Smooth Slides (Dual-Clip FractionalTranslation)
    if (trId == 'slideleft' ||
        trId == 'slideright' ||
        trId == 'slideup' ||
        trId == 'slidedown' ||
        trId == 'smoothleft' ||
        trId == 'smoothright' ||
        trId == 'smoothup' ||
        trId == 'smoothdown') {
      final isSmooth = trId.startsWith('smooth');
      final t = isSmooth ? pSmooth : pRaw;
      late Offset offA;
      late Offset offB;
      if (trId.endsWith('left')) {
        offA = Offset(-t, 0);
        offB = Offset(1.0 - t, 0);
      } else if (trId.endsWith('right')) {
        offA = Offset(t, 0);
        offB = Offset(t - 1.0, 0);
      } else if (trId.endsWith('up')) {
        offA = Offset(0, -t);
        offB = Offset(0, 1.0 - t);
      } else {
        offA = Offset(0, t);
        offB = Offset(0, t - 1.0);
      }
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            FractionalTranslation(translation: offA, child: widgetA),
            FractionalTranslation(translation: offB, child: widgetB),
          ],
        ),
      );
    }

    // 3. Zoom In Punch
    if (trId == 'zoomin') {
      final scaleA = 1.0 + (pSmooth * 0.45);
      final scaleB = 1.25 - (pSmooth * 0.25);
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Transform.scale(scale: scaleA, child: widgetA),
            Opacity(
              opacity: pSmooth,
              child: Transform.scale(scale: scaleB, child: widgetB),
            ),
          ],
        ),
      );
    }

    // 4. Blur Morph / Pixelize / Distance
    if (trId == 'hblur' || trId == 'pixelize' || trId == 'distance') {
      final sigma = (math.sin(pRaw * math.pi) * (trId == 'hblur' ? 16.0 : 10.0))
          .clamp(0.0, 20.0);
      return ClipRect(
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: trId == 'hblur' ? (sigma * 0.25) : sigma,
            tileMode: TileMode.clamp,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              widgetA,
              Opacity(opacity: pSmooth, child: widgetB),
            ],
          ),
        ),
      );
    }

    // 5. Squeeze Horizontal / Vertical
    if (trId == 'squeezeh' || trId == 'squeezev') {
      final isH = trId == 'squeezeh';
      final sA = (1.0 - pSmooth).clamp(0.01, 1.0);
      final sB = pSmooth.clamp(0.01, 1.0);
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Transform(
              alignment: isH ? Alignment.centerLeft : Alignment.topCenter,
              transform: Matrix4.diagonal3Values(
                isH ? sA : 1.0,
                isH ? 1.0 : sA,
                1.0,
              ),
              child: widgetA,
            ),
            Transform(
              alignment: isH ? Alignment.centerRight : Alignment.bottomCenter,
              transform: Matrix4.diagonal3Values(
                isH ? sB : 1.0,
                isH ? 1.0 : sB,
                1.0,
              ),
              child: widgetB,
            ),
          ],
        ),
      );
    }

    // 6. All Geometric Wipes, Diagonals, Circles, Barn Doors, Slices & Radial Clock Wipe!
    const clippedModes = {
      'wipeleft', 'wiperight', 'wipeup', 'wipedown',
      'wipetl', 'wipetr', 'wipebl', 'wipebr',
      'diagtl', 'diagtr', 'diagbl', 'diagbr',
      'hlslice', 'hrslice', 'hlwind', 'hrwind',
      'horzopen', 'horzclose', 'vertopen', 'vertclose',
      'circleopen', 'circleclose', 'circlecrop', 'rectcrop', 'radial',
    };
    if (clippedModes.contains(trId)) {
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            widgetA,
            ClipPath(
              clipper: _TransitionClipper(trId: trId, progress: pSmooth),
              child: widgetB,
            ),
          ],
        ),
      );
    }

    // Default: Smooth Crossfade / Dissolve
    return Stack(
      fit: StackFit.expand,
      children: [
        widgetA,
        Opacity(opacity: pSmooth, child: widgetB),
      ],
    );
  }


  Widget _buildLiveAnimatedCaptionOverlay(
    CaptionItem cap, {
    CaptionTrackStyle? styleOverride,
    String? fontFamilyOverride,
    String trackId = 'C1',
    double canvasW = 640.0,
    double canvasH = 360.0,
  }) {
    final style = styleOverride ?? _captionStyle;
    final effFontFamily = fontFamilyOverride ?? _loadedCaptionFontFamily;
    final selBorderColor = _captionTrackColor(trackId);
    final tpl = style.animationTemplate;
    final elapsed = (_currentSec - cap.startSec).clamp(0.0, 999.0);
    final remaining = (cap.endSec - _currentSec).clamp(0.0, 999.0);
    final dur = (cap.endSec - cap.startSec).clamp(0.1, 9999.0);

    final baseCol =
        ColorUtils.parseColor(style.textColorHex, fallback: Colors.white);
    final hiCol = ColorUtils.parseColor(style.karaokeHighlightColorHex,
        fallback: const Color(0xFF06B6D4));
    final strokeCol =
        ColorUtils.parseColor(style.strokeColorHex, fallback: Colors.black);
    final bgColor = ColorUtils.parseColor(style.bgColorHex,
            fallback: Colors.black)
        .withOpacity(style.bgOpacity.clamp(0.0, 1.0));
    // All caption metrics below are expressed in VIRTUAL canvas pixels
    // (short edge = 1080, identical to export playRes). shortRef keeps the
    // caption math identical to the export canvas-overlay path for any aspect.
    final shortRef = math.min(canvasW, canvasH) / 1080.0;
    final maxTextW = (canvasW * 0.86)
        .clamp(320.0, math.max(320.0, canvasW - 48.0 * shortRef))
        .toDouble();
    final captionLineHeight = style.isRtl ? 1.40 : 1.25;
    final exportStrokeW = style.hasStroke
        ? (style.strokeWidth * 3.2 * shortRef).clamp(1.2, 40.0).toDouble()
        : 0.0;
    // _buildStrokedText applies its own 1.8x outward-stroke compensation.
    final previewStrokeBase = exportStrokeW / 1.8;
    final List<Shadow> baseDropShadows = style.hasShadow
        ? [
            Shadow(
              color: ColorUtils.parseColor(style.shadowColorHex,
                      fallback: Colors.black)
                  .withOpacity(style.shadowOpacity.clamp(0.0, 1.0)),
              blurRadius:
                  (style.shadowBlur * 2.0 * shortRef).clamp(0.0, 48.0),
              offset: Offset(
                (style.shadowDistance * 2.0 * shortRef).clamp(0.0, 32.0),
                (style.shadowDistance * 2.0 * shortRef).clamp(0.0, 32.0),
              ),
            ),
          ]
        : const [];

    // Exact 2D pixel offset matching FFmpeg ASS \an5\pos(xPx,yPx) — supports edges & off-screen!
    final posDx = (style.xPosition - 0.5) * canvasW;
    final posDy = (style.yPosition - 0.5) * canvasH;
    // Font size matches the export canvas-overlay renderer exactly:
    // fontSize * 2.15 * shortRef on the 1080-short-edge virtual canvas.
    final previewFontSize =
        (style.fontSize * 2.15 * shortRef).clamp(16.0, 420.0).toDouble();

    Widget wrapDraggablePosition(Widget inner) {
      return Center(
        child: Transform.translate(
          offset: Offset(posDx, posDy),
          child: MouseRegion(
            cursor: SystemMouseCursors.move,
            child: GestureDetector(
              onTap: () => _selectCaption(cap, trackId: trackId),
              onPanStart: (_) {
                setState(() {
                  _activeCaptionTrackId = trackId;
                  _selectedCaptionId = cap.id;
                });
              },
              onPanUpdate: (details) {
                // Local gesture delta is already in virtual canvas pixels
                // (FittedBox inverse scale applied by Flutter's hit testing).
                setState(() {
                  style.xPosition =
                      (style.xPosition + details.delta.dx / canvasW)
                          .clamp(-2.0, 3.0);
                  style.yPosition =
                      (style.yPosition + details.delta.dy / canvasH)
                          .clamp(-2.0, 3.0);
                });
                _markHistoryDirty();
              },
              onPanEnd: (_) => _flushPendingHistory(),
              child: inner,
            ),
          ),
        ),
      );
    }

    // 1. Word-by-Word Animations (karaoke, word_pop, word_box, word_glow, word_reveal, word_underline)
    const wordTemplates = {
      'karaoke',
      'word_pop',
      'word_box',
      'word_glow',
      'word_reveal',
      'word_underline',
    };
    if (wordTemplates.contains(tpl)) {
      final words = cap.text
          .replaceAll('\n', ' ')
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      final ratio = (elapsed / dur).clamp(0.0, 0.999);
      final activeIdx = words.isEmpty
          ? 0
          : (ratio * words.length).floor().clamp(0, words.length - 1);
      final fSize = previewFontSize;
      final visibleWords = tpl == 'word_reveal'
          ? words.sublist(0, (activeIdx + 1).clamp(0, words.length))
          : words;

      return wrapDraggablePosition(
        Container(
            margin: EdgeInsets.symmetric(horizontal: 18 * shortRef),
            padding: EdgeInsets.symmetric(
              horizontal: previewFontSize * 0.40,
              vertical: previewFontSize * 0.18,
            ),
            decoration: (style.hasBackgroundBox && style.bgOpacity > 0.02)
                ? BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(18 * shortRef),
                    border: cap.id == _selectedCaptionId
                        ? Border.all(
                            color: selBorderColor, width: 1.5 * shortRef)
                        : null,
                  )
                : (cap.id == _selectedCaptionId
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(18 * shortRef),
                        border: Border.all(
                            color: selBorderColor.withAlpha(115),
                            width: 1.1 * shortRef),
                      )
                    : null),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxTextW),
              child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: previewFontSize * 0.20,
              runSpacing: 0,
              textDirection:
                  style.isRtl ? TextDirection.rtl : TextDirection.ltr,
              children: [
                for (int i = 0; i < visibleWords.length; i++)
                  () {
                    final isActive = i == activeIdx;
                    final isSpoken = i <= activeIdx;
                    double wScale = 1.0;
                    Color fillCol = baseCol;
                    bool underline = false;
                    List<Shadow>? shadows;
                    BoxDecoration? wordBoxDeco;

                    switch (tpl) {
                      case 'word_pop':
                        fillCol = isActive ? hiCol : baseCol;
                        wScale = isActive ? 1.18 : 1.0;
                        break;
                      case 'word_box':
                        fillCol = isActive ? Colors.white : baseCol;
                        wScale = isActive ? 1.07 : 1.0;
                        if (isActive) {
                          wordBoxDeco = BoxDecoration(
                            color: hiCol,
                            borderRadius: BorderRadius.circular(8 * shortRef),
                          );
                        }
                        break;
                      case 'word_glow':
                        fillCol = isActive ? hiCol : baseCol;
                        wScale = isActive ? 1.12 : 1.0;
                        if (isActive) {
                          shadows = [
                            Shadow(color: hiCol, blurRadius: 18 * shortRef),
                            Shadow(
                                color: hiCol.withAlpha(200),
                                blurRadius: 34 * shortRef),
                          ];
                        }
                        break;
                      case 'word_reveal':
                        fillCol = hiCol;
                        wScale = isActive ? 1.06 : 1.0;
                        break;
                      case 'word_underline':
                        fillCol = isActive ? hiCol : baseCol;
                        underline = isActive;
                        wScale = isActive ? 1.06 : 1.0;
                        break;
                      case 'karaoke':
                      default:
                        fillCol = isSpoken ? hiCol : baseCol;
                        wScale = isActive ? 1.08 : 1.0;
                        break;
                    }

                    final combinedWordShadows = <Shadow>[
                      ...baseDropShadows,
                      if (shadows != null) ...shadows,
                    ];
                    Widget wordWidget = _buildStrokedText(
                      text: visibleWords[i],
                      textAlign: TextAlign.center,
                      textDirection:
                          style.isRtl ? TextDirection.rtl : TextDirection.ltr,
                      fontSize: fSize,
                      fillColor: fillCol,
                      isBold: style.isBold,
                      isItalic: style.isItalic,
                      isUnderline: underline,
                      lineHeight: captionLineHeight,
                      hasStroke: style.hasStroke,
                      strokeColor: strokeCol,
                      strokeWidth: previewStrokeBase,
                      shadows: combinedWordShadows.isEmpty
                          ? null
                          : combinedWordShadows,
                      fontFamily: effFontFamily,
                    );

                    if (wordBoxDeco != null) {
                      wordWidget = Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: previewFontSize * 0.16,
                          vertical: previewFontSize * 0.04,
                        ),
                        decoration: wordBoxDeco,
                        child: wordWidget,
                      );
                    }

                    return Transform.scale(scale: wScale, child: wordWidget);
                  }(),
              ],
            ),
          ),
          ),
      );
    }

    // 2. Standard / Motion / Bounce / Cinematic / Glitch / Typewriter Styles
    String displayText = cap.text;
    double scaleX = 1.0;
    double scaleY = 1.0;
    double dx = 0.0;
    double dy = 0.0;
    double rotDeg = 0.0;
    double opacity = 1.0;
    double blurSigma = 0.0;
    double letterSpacing = 0.0;
    List<Shadow>? textShadows;

    switch (tpl) {
      case 'typewriter':
        final hasRtl = style.isRtl ||
            RegExp(r'[\u0600-\u06FF\u0750-\u077F]').hasMatch(cap.text);
        if (hasRtl) {
          final words = cap.text
              .replaceAll('\n', ' ')
              .trim()
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty)
              .toList();
          if (words.isNotEmpty) {
            final count = ((elapsed / (dur * 0.85)).clamp(0.0, 1.0) * words.length)
                .ceil()
                .clamp(1, words.length);
            displayText = words.sublist(0, count).join(' ');
          }
        } else {
          final chars =
              cap.text.runes.map((r) => String.fromCharCode(r)).toList();
          if (chars.isNotEmpty) {
            final typeDur = math.min(dur * 0.85, math.max(0.25, chars.length * 0.045));
            final count = ((elapsed / typeDur).clamp(0.0, 1.0) * chars.length)
                .ceil()
                .clamp(1, chars.length);
            displayText = chars.sublist(0, count).join();
          }
        }
        break;
      case 'pop_up':
        if (elapsed < 0.11) {
          final t = elapsed / 0.11;
          scaleX = scaleY = 0.65 + (1.12 - 0.65) * t;
        } else if (elapsed < 0.20) {
          final t = (elapsed - 0.11) / 0.09;
          scaleX = scaleY = 1.12 - 0.12 * t;
        }
        break;
      case 'elastic_bounce':
        if (elapsed < 0.11) {
          final t = elapsed / 0.11;
          scaleX = scaleY = 0.45 + (1.18 - 0.45) * t;
        } else if (elapsed < 0.19) {
          final t = (elapsed - 0.11) / 0.08;
          scaleX = scaleY = 1.18 - (1.18 - 0.93) * t;
        } else if (elapsed < 0.26) {
          final t = (elapsed - 0.19) / 0.07;
          scaleX = scaleY = 0.93 + (1.05 - 0.93) * t;
        } else if (elapsed < 0.32) {
          final t = (elapsed - 0.26) / 0.06;
          scaleX = scaleY = 1.05 - 0.05 * t;
        }
        break;
      case 'zoom_in':
        final t = (elapsed / 0.22).clamp(0.0, 1.0);
        scaleX = scaleY = 0.82 + 0.18 * t;
        opacity = (elapsed / 0.12).clamp(0.0, 1.0);
        break;
      case 'zoom_out_punch':
        if (elapsed < 0.18) {
          final t = elapsed / 0.18;
          scaleX = scaleY = 1.38 - (1.38 - 0.97) * t;
        } else if (elapsed < 0.25) {
          final t = (elapsed - 0.18) / 0.07;
          scaleX = scaleY = 0.97 + 0.03 * t;
        }
        opacity = (elapsed / 0.07).clamp(0.0, 1.0);
        break;
      case 'heartbeat_pulse':
        final wave = math.sin(elapsed * 8.0).abs();
        scaleX = scaleY = 1.0 + 0.07 * wave;
        break;
      case 'stretch_pop':
        if (elapsed < 0.13) {
          final t = elapsed / 0.13;
          scaleX = 1.45 - (1.45 - 0.94) * t;
          scaleY = 0.62 + (1.08 - 0.62) * t;
        } else if (elapsed < 0.23) {
          final t = (elapsed - 0.13) / 0.10;
          scaleX = 0.94 + 0.06 * t;
          scaleY = 1.08 - 0.08 * t;
        }
        break;
      case 'slide_up':
        final t = (elapsed / 0.18).clamp(0.0, 1.0);
        dy = 26.0 * (1.0 - t) * shortRef;
        opacity = (elapsed / 0.14).clamp(0.0, 1.0);
        break;
      case 'slide_down':
        final t = (elapsed / 0.18).clamp(0.0, 1.0);
        dy = -26.0 * (1.0 - t) * shortRef;
        opacity = (elapsed / 0.14).clamp(0.0, 1.0);
        break;
      case 'slide_left':
        final t = (elapsed / 0.20).clamp(0.0, 1.0);
        dx = -54.0 * (1.0 - t) * shortRef;
        opacity = (elapsed / 0.14).clamp(0.0, 1.0);
        break;
      case 'slide_right':
        final t = (elapsed / 0.20).clamp(0.0, 1.0);
        dx = 54.0 * (1.0 - t) * shortRef;
        opacity = (elapsed / 0.14).clamp(0.0, 1.0);
        break;
      case 'tilt_swing':
        if (elapsed < 0.14) {
          final t = elapsed / 0.14;
          rotDeg = -8.0 + 11.0 * t;
          scaleX = scaleY = 0.80 + 0.25 * t;
        } else if (elapsed < 0.24) {
          final t = (elapsed - 0.14) / 0.10;
          rotDeg = 3.0 * (1.0 - t);
          scaleX = scaleY = 1.05 - 0.05 * t;
        }
        break;
      case 'flip_in':
        if (elapsed < 0.17) {
          final t = elapsed / 0.17;
          scaleY = 0.10 + (1.08 - 0.10) * t;
        } else if (elapsed < 0.25) {
          final t = (elapsed - 0.17) / 0.08;
          scaleY = 1.08 - 0.08 * t;
        }
        opacity = (elapsed / 0.08).clamp(0.0, 1.0);
        break;
      case 'fade':
        final inOp = (elapsed / 0.22).clamp(0.0, 1.0);
        final outOp = (remaining / 0.22).clamp(0.0, 1.0);
        opacity = math.min(inOp, outOp);
        break;
      case 'highlight_pill':
        final t = (elapsed / 0.13).clamp(0.0, 1.0);
        scaleX = scaleY = 0.92 + 0.08 * t;
        break;
      case 'blur_focus':
        final t = (elapsed / 0.26).clamp(0.0, 1.0);
        blurSigma = 7.0 * (1.0 - t) * shortRef;
        scaleX = scaleY = 1.10 - 0.10 * t;
        opacity = (elapsed / 0.14).clamp(0.0, 1.0);
        break;
      case 'neon_glow':
        final t = (elapsed / 0.18).clamp(0.0, 1.0);
        scaleX = scaleY = 0.95 + 0.05 * t;
        opacity = math.min((elapsed / 0.12).clamp(0.0, 1.0),
            (remaining / 0.12).clamp(0.0, 1.0));
        textShadows = [
          Shadow(color: hiCol, blurRadius: 18 * shortRef),
          Shadow(color: hiCol.withAlpha(200), blurRadius: 34 * shortRef),
        ];
        break;
      case 'cinematic_spread':
        final t = (elapsed / 0.28).clamp(0.0, 1.0);
        letterSpacing = style.isRtl ? 0.0 : (7.5 * (1.0 - t) * shortRef);
        opacity = math.min((elapsed / 0.18).clamp(0.0, 1.0),
            (remaining / 0.15).clamp(0.0, 1.0));
        break;
      case 'glitch_flicker':
        if (elapsed < 0.16) {
          final step = (elapsed * 30).floor();
          dx = (step.isEven ? 3.5 : -3.5) * shortRef;
          dy = (step % 3 == 0 ? -1.5 : 1.5) * shortRef;
          opacity = step % 2 == 0 ? 0.65 : 1.0;
          textShadows = [
            Shadow(
                color: hiCol,
                offset: Offset(3 * shortRef, 0),
                blurRadius: 2 * shortRef),
            Shadow(
                color: Colors.pinkAccent,
                offset: Offset(-3 * shortRef, 0),
                blurRadius: 2 * shortRef),
          ];
        }
        break;
      case 'shake_impact':
        if (elapsed < 0.18) {
          final decay = 1.0 - (elapsed / 0.18);
          dx = math.sin(elapsed * 55.0) * 6.5 * decay * shortRef;
          rotDeg = math.sin(elapsed * 55.0) * 3.5 * decay;
          scaleX = scaleY = 1.0 + 0.12 * decay;
        }
        break;
    }

    final showBox = style.hasBackgroundBox && style.bgOpacity > 0.02;
    final isPill = tpl == 'highlight_pill';
    final boxPadX = previewFontSize * (isPill ? 0.58 : 0.40);
    final boxPadY = previewFontSize * (isPill ? 0.24 : 0.18);
    final boxRadius = isPill ? 999.0 : (18.0 * shortRef);

    Widget captionBox = Container(
      margin: EdgeInsets.symmetric(horizontal: 18 * shortRef),
      padding: EdgeInsets.symmetric(
        horizontal: boxPadX,
        vertical: boxPadY,
      ),
      decoration: showBox
          ? BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(boxRadius),
              border: cap.id == _selectedCaptionId
                  ? Border.all(
                      color: selBorderColor, width: 1.5 * shortRef)
                  : null,
            )
          : (cap.id == _selectedCaptionId
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(boxRadius),
                  border: Border.all(
                      color: selBorderColor.withAlpha(115),
                      width: 1.1 * shortRef),
                )
              : null),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxTextW),
        child: _buildStrokedText(
          text: displayText,
          textAlign: TextAlign.center,
          textDirection: style.isRtl ? TextDirection.rtl : TextDirection.ltr,
          fontSize: previewFontSize,
          fillColor: baseCol,
          isBold: style.isBold,
          isItalic: style.isItalic,
          letterSpacing: letterSpacing,
          lineHeight: captionLineHeight,
          hasStroke: style.hasStroke,
          strokeColor: strokeCol,
          strokeWidth: previewStrokeBase,
          shadows: (baseDropShadows.isEmpty &&
                  (textShadows == null || textShadows.isEmpty))
              ? null
              : [
                  ...baseDropShadows,
                  if (textShadows != null) ...textShadows,
                ],
          fontFamily: effFontFamily,
        ),
      ),
    );

    if (blurSigma > 0.15) {
      captionBox = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(
          sigmaX: blurSigma,
          sigmaY: blurSigma,
          tileMode: TileMode.decal,
        ),
        child: captionBox,
      );
    }

    return wrapDraggablePosition(
      Opacity(
        opacity: opacity.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(dx, dy),
          child: Transform.rotate(
            angle: rotDeg * math.pi / 180.0,
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.diagonal3Values(scaleX, scaleY, 1.0),
              child: captionBox,
            ),
          ),
        ),
      ),
    );
  }

  VibeFeedbackController get _vibeFeedback => vibeFeedbackControllerFor(this);

  Future<void> _toggleVibeAnnotation() async {
    final vibes = _vibeFeedback;
    if (vibes.annotating) {
      vibes.setAnnotating(false);
      return;
    }
    if (_isPlaying) {
      await _togglePlayPause();
    }
    if (!mounted) return;
    vibes.setAnnotating(true);
  }

  void _openVibeFixList() {
    final vibes = _vibeFeedback;
    vibes.setAnnotating(false);
    showVibeFixListDialog(
      context,
      items: List<VibeFeedbackItem>.of(vibes.items),
      onItemsChanged: (updated) {
        if (!mounted) return;
        vibes.replaceItems(updated);
      },
      onSeekItem: (item) {
        if (!mounted) return;
        vibes.showReplay(item.shapes);
        _seekToSeconds(item.seconds);
      },
      onSendToAgent: _sendFixListToAgent,
    );
  }

  /// Human-in-the-loop "Flag Frame to AI":
  /// Captures exact current preview frame as PNG + timestamp, opens FlagFrameDialog,
  /// patches ONLY that segment via FFmpeg, and optionally saves a permanent Rule Book rule.
  Future<void> _handleFlagFrameToAi() async {
    if (_isAnyBusy) return;
    final timelineSec = _currentSec;
    final clip = _clipAtTime(timelineSec) ?? _activePreviewClip;
    if (clip == null || !File(clip.path).existsSync()) {
      _setStatus('Load a video clip on the timeline before flagging a frame.');
      return;
    }

    if (_isPlaying) {
      await _togglePlayPause();
    }

    final sp = clip.speed > 0.05 ? clip.speed : 1.0;
    final localSec = ((timelineSec - clip.startSec) * sp)
        .clamp(0.0, math.max<double>(0.1, clip.durationSec))
        .toDouble();

    setState(() {
      _isProcessing = true;
      _progress = 0.12;
      _statusMessage =
          'Capturing exact PNG frame at ${timelineSec.toStringAsFixed(2)}s...';
      _showStatusCard = true;
    });
    _syncSpinner();

    String pngPath;
    try {
      pngPath = await StyleTrainerService.captureExactFramePng(
        videoPath: clip.path,
        localSec: localSec,
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _statusMessage = 'Frame capture failed: $e';
        });
        _syncSpinner();
      }
      return;
    }

    if (!mounted) return;
    setState(() {
      _isProcessing = false;
      _progress = 0.0;
    });
    _syncSpinner();

    final feedback = await FlagFrameDialog.show(
      context,
      framePngPath: pngPath,
      timelineSec: timelineSec,
      localClipSec: localSec,
      clipName: clip.name,
    );
    if (feedback == null || !mounted) return;

    setState(() {
      _isProcessing = true;
      _progress = 0.08;
      _statusMessage = 'Sending flagged frame & reason to AI Agent...';
      _showStatusCard = true;
    });
    _syncSpinner();

    try {
      final res = await StyleTrainerService.analyzeAndPatchFlaggedFrame(
        videoPath: clip.path,
        clipDurationSec: clip.durationSec,
        localTimestampSec: localSec,
        framePngPath: pngPath,
        whatToFix: feedback.whatToFix,
        whyReason: feedback.whyReason,
        patchRadiusSec: feedback.patchRadiusSec,
        saveAsPermanentRule: feedback.saveAsPermanentRule,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusMessage = msg;
              _progress = prog;
            });
          }
        },
      );
      if (!mounted) return;
      _lastOutputPath = res.outputPath;
      await _replaceClipInTimeline(clip, res.outputPath, autoPlay: false);
      await _seekToSeconds(timelineSec);
      if (mounted) {
        final ruleNote = res.updatedRuleBook != null
            ? ' + saved permanent rule to "${res.updatedRuleBook!.profileName}"'
            : '';
        setState(() {
          _statusMessage =
              'Patched segment (${res.patch.segmentStartSec.toStringAsFixed(1)}s–${res.patch.segmentEndSec.toStringAsFixed(1)}s)$ruleNote';
          _showStatusCard = true;
        });
      }
    } catch (e) {
      if (mounted) {
        _setStatus(
          'Flag Frame Patch Error: ${e.toString().replaceFirst("Exception: ", "")}',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

}

/// Premiere Pro-style zoom/pan viewport for the preview frame.
/// Keeps the video + all frame-locked overlays (captions, guides, Vibe
/// Feedback marks) inside one clipped InteractiveViewer.
class _PreviewZoomViewport extends StatefulWidget {
  final Widget child;
  final VibeFeedbackController vibeController;

  const _PreviewZoomViewport({
    required this.child,
    required this.vibeController,
  });

  @override
  State<_PreviewZoomViewport> createState() => _PreviewZoomViewportState();
}

class _PreviewZoomViewportState extends State<_PreviewZoomViewport> {
  static const double _minScale = 0.25;
  static const double _maxScale = 16.0;
  static const double _zoomStep = 1.25;
  static const List<MapEntry<String, double>> _zoomPresets =
      <MapEntry<String, double>>[
    MapEntry<String, double>('Fit', 1.0),
    MapEntry<String, double>('25%', 0.25),
    MapEntry<String, double>('50%', 0.5),
    MapEntry<String, double>('100%', 1.0),
    MapEntry<String, double>('150%', 1.5),
    MapEntry<String, double>('200%', 2.0),
    MapEntry<String, double>('400%', 4.0),
    MapEntry<String, double>('800%', 8.0),
    MapEntry<String, double>('1600%', 16.0),
  ];

  final TransformationController _transform = TransformationController();

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  double get _scale => _transform.value.getMaxScaleOnAxis();

  Offset _viewportCenter() {
    final size = context.size;
    if (size == null) return Offset.zero;
    return Offset(size.width / 2, size.height / 2);
  }

  void _setScale(double next, {required Offset focal}) {
    final current = _transform.value;
    final old = current.getMaxScaleOnAxis();
    if (old <= 0.0001) return;
    final clamped = next.clamp(_minScale, _maxScale).toDouble();
    if ((clamped - old).abs() < 0.0001) return;
    final ratio = clamped / old;
    _transform.value = Matrix4.translationValues(focal.dx, focal.dy, 0)
      ..multiply(Matrix4.diagonal3Values(ratio, ratio, 1))
      ..multiply(Matrix4.translationValues(-focal.dx, -focal.dy, 0))
      ..multiply(current);
  }

  void _zoomBy(double factor, {Offset? focal}) {
    _setScale(
      _scale * factor,
      focal: focal ?? _viewportCenter(),
    );
  }

  void _resetToFit() {
    _transform.value = Matrix4.identity();
  }

  void _applyPreset(double target) {
    if ((target - 1.0).abs() < 0.0001) {
      _resetToFit();
      return;
    }
    _setScale(target, focal: _viewportCenter());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.vibeController,
      builder: (context, _) {
        final annotating = widget.vibeController.annotating;
        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Listener(
                onPointerSignal: (event) {
                  if (event is! PointerScrollEvent) return;
                  if (!HardwareKeyboard.instance.isControlPressed) return;
                  final factor =
                      math.exp(-event.scrollDelta.dy * 0.0015);
                  _zoomBy(factor, focal: event.localPosition);
                },
                child: InteractiveViewer(
                  transformationController: _transform,
                  minScale: _minScale,
                  maxScale: _maxScale,
                  panEnabled: !annotating,
                  scaleEnabled: !annotating,
                  boundaryMargin: const EdgeInsets.all(80),
                  clipBehavior: Clip.hardEdge,
                  child: widget.child,
                ),
              ),
              Positioned(
                right: 8,
                bottom: 8,
                child: ValueListenableBuilder<Matrix4>(
                  valueListenable: _transform,
                  builder: (context, matrix, _) {
                    final scale = matrix.getMaxScaleOnAxis();
                    final isFit = (scale - 1.0).abs() < 0.005;
                    final label =
                        isFit ? 'Fit' : '${(scale * 100).round()}%';
                    return _buildZoomPill(scale, label, isFit);
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildZoomPill(double scale, String label, bool isFit) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(18),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PopupMenuButton<double>(
              tooltip: 'Zoom presets',
              padding: EdgeInsets.zero,
              position: PopupMenuPosition.over,
              color: const Color(0xFF1B1B20),
              onSelected: _applyPreset,
              itemBuilder: (_) => [
                for (final preset in _zoomPresets)
                  PopupMenuItem<double>(
                    value: preset.value,
                    height: 32,
                    child: Text(
                      preset.key,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 5, 2, 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Icon(
                      Icons.arrow_drop_down_rounded,
                      size: 16,
                      color: Colors.white70,
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'Zoom out',
              padding: EdgeInsets.zero,
              constraints:
                  const BoxConstraints.tightFor(width: 24, height: 24),
              visualDensity: VisualDensity.compact,
              iconSize: 15,
              color: Colors.white70,
              disabledColor: Colors.white24,
              onPressed: scale > _minScale + 0.001
                  ? () => _zoomBy(1 / _zoomStep)
                  : null,
              icon: const Icon(Icons.remove_rounded),
            ),
            IconButton(
              tooltip: 'Zoom in',
              padding: EdgeInsets.zero,
              constraints:
                  const BoxConstraints.tightFor(width: 24, height: 24),
              visualDensity: VisualDensity.compact,
              iconSize: 15,
              color: Colors.white70,
              disabledColor: Colors.white24,
              onPressed: scale < _maxScale - 0.001
                  ? () => _zoomBy(_zoomStep)
                  : null,
              icon: const Icon(Icons.add_rounded),
            ),
            if (!isFit)
              IconButton(
                tooltip: 'Reset zoom (Fit)',
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints.tightFor(width: 24, height: 24),
                visualDensity: VisualDensity.compact,
                iconSize: 15,
                color: Colors.white70,
                onPressed: _resetToFit,
                icon: const Icon(Icons.center_focus_strong_rounded),
              ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}