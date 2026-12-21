part of 'home_screen.dart';

/// Modular Preview Player, Live Transitions & Live Animated Captions Panel
/// Edit ONLY this file whenever updating the Preview Player, Transport Bar, or Live Overlays.
extension _PreviewPlayerPanelExt on _HomeScreenState {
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
                                                          final canvasW =
                                                              constraints
                                                                  .maxWidth
                                                                  .clamp(1.0,
                                                                      9999.0);
                                                          final canvasH =
                                                              constraints
                                                                  .maxHeight
                                                                  .clamp(1.0,
                                                                      9999.0);

                                                          return ValueListenableBuilder<Duration>(
                                                            valueListenable: _playheadPosNotifier,
                                                            builder: (context, livePos, _) {
                                                          final liveSec = livePos.inMilliseconds / 1000.0;
                                                          final liveClip = _clipAtTime(liveSec) ??
                                                              _currentPlayingClip() ??
                                                              activeClip;
                                                          final activeCaption = _activeCaptionAtPlayhead;
                                                          final activeFx =
                                                              liveClip != null
                                                                  ? EffectsStore
                                                                      .of(liveClip
                                                                          .id)
                                                                  : null;
                                                          final kf = activeFx !=
                                                                  null
                                                              ? _evalKeyframes(
                                                                  activeFx,
                                                                  liveSec)
                                                              : null;

                                                          final clipScale =
                                                              kf?.scale ??
                                                                  liveClip
                                                                      ?.scale ??
                                                                  1.0;
                                                          final clipRotRad = ((kf
                                                                          ?.rotation ??
                                                                      liveClip
                                                                          ?.rotation ??
                                                                      0.0) *
                                                                  math.pi /
                                                                  180.0);
                                                          final clipOpacity = (kf
                                                                      ?.opacity ??
                                                                  liveClip
                                                                      ?.opacity ??
                                                                  1.0)
                                                              .clamp(0.0, 1.0);
                                                          final dx = ((kf?.xPos ??
                                                                      liveClip
                                                                          ?.xPos ??
                                                                      0.5) -
                                                                  0.5) *
                                                              canvasW;
                                                          final dy = ((kf?.yPos ??
                                                                      liveClip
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
                                                          final maskRadius =
                                                              kf?.maskRadius ??
                                                                  activeFx
                                                                      ?.maskRadius ??
                                                                  0.20;

                                                          final activeVisLayers = TimelineLayer.flattenVisible(_layers)
                                                              .where((l) =>
                                                                  l.type != 'audio' &&
                                                                  liveSec >= l.startSec &&
                                                                  liveSec <= l.endSec)
                                                              .toList()
                                                            ..sort((a, b) => a.trackLane.compareTo(b.trackLane));
                                                          final activeLayerById = <String, TimelineLayer>{
                                                            for (final l in activeVisLayers) l.id: l,
                                                          };
                                                          final consumedClipMaskIds = <String>{};
                                                          TimelineLayer? v1ClipMaskLayer;
                                                          bool v1ClipMaskInvert = false;
                                                          if (activeFx != null && activeFx.hasClippingMask) {
                                                            final cand = activeLayerById[activeFx.clippingMaskLayerId!];
                                                            if (cand != null &&
                                                                (cand.type == 'shape' ||
                                                                    cand.type == 'image' ||
                                                                    cand.type == 'text')) {
                                                              v1ClipMaskLayer = cand;
                                                              v1ClipMaskInvert = activeFx.clippingMaskInvert;
                                                              consumedClipMaskIds.add(cand.id);
                                                            }
                                                          }
                                                          for (final l in activeVisLayers) {
                                                            if (l.type != 'video' && l.type != 'image') continue;
                                                            final lFxCheck = EffectsStore.of(l.id);
                                                            if (lFxCheck.hasClippingMask) {
                                                              final cand = activeLayerById[lFxCheck.clippingMaskLayerId!];
                                                              if (cand != null &&
                                                                  cand.id != l.id &&
                                                                  (cand.type == 'shape' ||
                                                                      cand.type == 'image' ||
                                                                      cand.type == 'text')) {
                                                                consumedClipMaskIds.add(cand.id);
                                                              }
                                                            }
                                                          }

                                                          /// For V2+ Skia Layers (Image/Video frames): direct dstIn/dstOut SaveLayer
                                                          Widget wrapWithClippingMask({
                                                            required Widget targetWidget,
                                                            required TimelineLayer? maskLayer,
                                                            required bool invert,
                                                          }) {
                                                            if (maskLayer == null) return targetWidget;
                                                            return _SaveLayerBox(
                                                              child: Stack(
                                                                fit: StackFit.expand,
                                                                children: [
                                                                  targetWidget,
                                                                  _BlendModeBox(
                                                                    blendMode: invert
                                                                        ? BlendMode.dstOut
                                                                        : BlendMode.dstIn,
                                                                    child: _buildClippingMaskStencil(
                                                                      maskLayer,
                                                                      canvasW,
                                                                      canvasH,
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            );
                                                          }

                                                          /// For V1 Native GPU Video (`TextureLayer` on Windows):
                                                          /// Paints a pure-Skia Black Cutout Matte OVER V1 (ZERO TextureLayer inside saveLayer!)
                                                          /// so 60 FPS video shines crisply INSIDE the text/shape/PNG while outside is solid black!
                                                          Widget buildV1CutoutMatteOverlay(
                                                            TimelineLayer maskLayer,
                                                            bool invert,
                                                          ) {
                                                            if (invert) {
                                                              return IgnorePointer(
                                                                child: ColorFiltered(
                                                                  colorFilter: const ColorFilter.mode(
                                                                    Colors.black,
                                                                    BlendMode.srcIn,
                                                                  ),
                                                                  child: _buildClippingMaskStencil(
                                                                    maskLayer,
                                                                    canvasW,
                                                                    canvasH,
                                                                  ),
                                                                ),
                                                              );
                                                            }
                                                            return IgnorePointer(
                                                              child: _SaveLayerBox(
                                                                child: Stack(
                                                                  fit: StackFit.expand,
                                                                  children: [
                                                                    const ColoredBox(color: Colors.black),
                                                                    _BlendModeBox(
                                                                      blendMode: BlendMode.dstOut,
                                                                      child: _buildClippingMaskStencil(
                                                                        maskLayer,
                                                                        canvasW,
                                                                        canvasH,
                                                                      ),
                                                                    ),
                                                                  ],
                                                                ),
                                                              ),
                                                            );
                                                          }

                                                          return Stack(
                                                            fit:
                                                                StackFit.expand,
                                                            children: [
                                                              Opacity(
                                                                opacity:
                                                                    clipOpacity,
                                                                child: Transform
                                                                    .translate(
                                                                  offset: Offset(
                                                                    dx,
                                                                    dy +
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
                                                                          clipScale,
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
                                                                        maskRadius:
                                                                            maskRadius,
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
                                                                            baseMedia = _isImagePath(v1MediaPath)
                                                                                ? Image.file(
                                                                                    File(v1MediaPath),
                                                                                    fit: fitMode,
                                                                                    gaplessPlayback: true,
                                                                                    filterQuality: FilterQuality.medium,
                                                                                  )
                                                                                : Video(
                                                                                    controller: _videoController,
                                                                                    fit: fitMode,
                                                                                    controls: (state) =>
                                                                                        const SizedBox.shrink(),
                                                                                  );
                                                                          }
                                                                          final renderedMedia = _colorSplitScreen
                                                                              ? baseMedia
                                                                              : ColorFiltered(
                                                                                  colorFilter: ColorFilter.matrix(
                                                                                      _buildColorMatrix()),
                                                                                  child: baseMedia,
                                                                                );
                                                                          return GestureDetector(
                                                                            behavior: HitTestBehavior.opaque,
                                                                            onTap: _togglePlayPause,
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
                                                                      _filmGrain > 0.02))
                                                                Positioned(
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
                                                                          if (_softGlow > 0.02)
                                                                            DecoratedBox(
                                                                              decoration: BoxDecoration(
                                                                                gradient: RadialGradient(
                                                                                  radius: 0.95,
                                                                                  colors: [
                                                                                    Colors.white.withOpacity((_softGlow * 0.24).clamp(0.0, 0.28)),
                                                                                    const Color(0xFFFFF7ED).withOpacity((_softGlow * 0.10).clamp(0.0, 0.12)),
                                                                                    Colors.transparent,
                                                                                  ],
                                                                                  stops: const [0.0, 0.55, 1.0],
                                                                                ),
                                                                              ),
                                                                            ),
                                                                          if (_rgbSplit > 0.02)
                                                                            DecoratedBox(
                                                                              decoration: BoxDecoration(
                                                                                gradient: LinearGradient(
                                                                                  colors: [
                                                                                    Colors.redAccent.withOpacity((_rgbSplit * 0.16).clamp(0.0, 0.20)),
                                                                                    Colors.transparent,
                                                                                    Colors.transparent,
                                                                                    const Color(0xFF06B6D4).withOpacity((_rgbSplit * 0.16).clamp(0.0, 0.20)),
                                                                                  ],
                                                                                  stops: const [0.0, 0.12, 0.88, 1.0],
                                                                                ),
                                                                              ),
                                                                            ),
                                                                          if (_filmGrain > 0.02)
                                                                            CustomPaint(
                                                                              painter: _FilmGrainPainter(
                                                                                intensity: _filmGrain,
                                                                                seed: (livePos.inMilliseconds ~/ 60),
                                                                              ),
                                                                            ),
                                                                          if (_colorVignette > 0.01)
                                                                            DecoratedBox(
                                                                              decoration: BoxDecoration(
                                                                                gradient: RadialGradient(
                                                                                  radius: (1.05 - _colorVignette * 0.35).clamp(0.55, 1.05),
                                                                                  colors: [
                                                                                    Colors.transparent,
                                                                                    Colors.black.withOpacity((_colorVignette * 0.85).clamp(0.0, 0.90)),
                                                                                  ],
                                                                                  stops: const [0.48, 1.0],
                                                                                ),
                                                                              ),
                                                                            ),
                                                                        ],
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                              if (v1ClipMaskLayer != null)
                                                                Positioned.fill(
                                                                  child: buildV1CutoutMatteOverlay(
                                                                    v1ClipMaskLayer,
                                                                    v1ClipMaskInvert,
                                                                  ),
                                                                ),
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
                                                                  top: 8,
                                                                  left: 8,
                                                                  child: IgnorePointer(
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
                                                                Positioned(
                                                                  top: 8,
                                                                  right: 8,
                                                                  child: IgnorePointer(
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
                                                                Positioned(
                                                                  left: (canvasW * _colorSplitPos.clamp(0.05, 0.95) - 14)
                                                                      .clamp(0.0, math.max<double>(0.0, canvasW - 28.0))
                                                                      .toDouble(),
                                                                  top: 0,
                                                                  bottom: 0,
                                                                  width: 28,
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
                                                                            width: 2.2,
                                                                            color: const Color(0xFF06B6D4),
                                                                          ),
                                                                          Container(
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
                                                              ...activeVisLayers
                                                                  .where((l) => !consumedClipMaskIds.contains(l.id))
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
                                                                final effMaskRadius =
                                                                    lKf?.maskRadius ??
                                                                        lFx.maskRadius;
                                                                final layerMaskObj = lFx.hasClippingMask
                                                                    ? activeLayerById[lFx.clippingMaskLayerId!]
                                                                    : null;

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
                                                                    effectiveLayerScale
                                                                        .clamp(0.25, 12.0)
                                                                        .toDouble();

                                                                final layerContentWidget = Center(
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
                                                                              maskRadius:
                                                                                  effMaskRadius,
                                                                              child:
                                                                                  MouseRegion(
                                                                                cursor: SystemMouseCursors.move,
                                                                                child: GestureDetector(
                                                                                  onTap: () => _selectLayer(layer),
                                                                                  onPanStart: (_) => _selectLayer(layer),
                                                                                  onPanUpdate: (details) {
                                                                                    setState(() {
                                                                                      final panGain = effectiveLayerScale.clamp(0.05, 15.0).toDouble();
                                                                                      layer.xPos = (layer.xPos + (details.delta.dx * panGain) / canvasW).clamp(-2.5, 3.5).toDouble();
                                                                                      layer.yPos = (layer.yPos + (details.delta.dy * panGain) / canvasH).clamp(-2.5, 3.5).toDouble();
                                                                                      layer.position = 'custom';
                                                                                      // If parked on an active keyframe, update it live!
                                                                                      final kfIdx = lFx.keyframes.indexWhere((k) => (k.timeSec - _currentSec).abs() < 0.08);
                                                                                      if (kfIdx != -1) {
                                                                                        lFx.keyframes[kfIdx] = KeyframePoint(
                                                                                          timeSec: lFx.keyframes[kfIdx].timeSec,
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
                                                                                  child: Container(
                                                                                    padding: (isSel && layer.type != 'shape' && layer.type != 'image') ? const EdgeInsets.all(2) : EdgeInsets.zero,
                                                                                    foregroundDecoration: isSel
                                                                                        ? BoxDecoration(
                                                                                            border: Border.all(
                                                                                              color: const Color(0xFF06B6D4),
                                                                                              width: (1.5 / safeBorderScale).clamp(0.25, 2.5).toDouble(),
                                                                                            ),
                                                                                            borderRadius: BorderRadius.circular((layer.type == 'shape' || layer.type == 'image') ? 2 : 6),
                                                                                          )
                                                                                        : null,
                                                                                    child: layer.type == 'image'
                                                                                        ? SizedBox(
                                                                                            width: canvasW,
                                                                                            height: canvasH,
                                                                                            child: Image.file(
                                                                                              File(layer.content),
                                                                                              fit: BoxFit.contain,
                                                                                              filterQuality: FilterQuality.medium,
                                                                                            ),
                                                                                          )
                                                                                        : layer.type == 'video'
                                                                                            ? () {
                                                                                                _ensureV2OverlayPreviewFrames(layer, lFx, prioritize: true);
                                                                                                final prevCache = _v2OverlayPreviewCache[layer.id];
                                                                                                if (prevCache != null && prevCache.frames.isNotEmpty) {
                                                                                                  final localT = (_currentSec - layer.startSec).clamp(0.0, 99999.0);
                                                                                                  final fIdx = (localT * prevCache.fps)
                                                                                                      .floor()
                                                                                                      .clamp(0, prevCache.frames.length - 1);
                                                                                                  return SizedBox(
                                                                                                    width: canvasW,
                                                                                                    height: canvasH,
                                                                                                    child: Image.file(
                                                                                                      File(prevCache.frames[fIdx]),
                                                                                                      fit: BoxFit.contain,
                                                                                                      gaplessPlayback: true,
                                                                                                      filterQuality: FilterQuality.medium,
                                                                                                    ),
                                                                                                  );
                                                                                                }
                                                                                                return Container(
                                                                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                                                                  decoration: BoxDecoration(
                                                                                                    color: StudioTheme.current.bgPanel.withAlpha(205),
                                                                                                    borderRadius: BorderRadius.circular(8),
                                                                                                    border: Border.all(
                                                                                                      color: const Color(0xFF4ADE80),
                                                                                                      width: 1.4,
                                                                                                    ),
                                                                                                  ),
                                                                                                  child: Row(
                                                                                                    mainAxisSize: MainAxisSize.min,
                                                                                                    children: [
                                                                                                      const Icon(
                                                                                                        Icons.auto_awesome_motion_rounded,
                                                                                                        size: 14,
                                                                                                        color: Color(0xFF4ADE80),
                                                                                                      ),
                                                                                                      const SizedBox(width: 6),
                                                                                                      Text(
                                                                                                        'Loading Live Preview: ${layer.name}...',
                                                                                                        style: const TextStyle(
                                                                                                          fontSize: 11.5,
                                                                                                          fontWeight: FontWeight.bold,
                                                                                                          color: Colors.white,
                                                                                                        ),
                                                                                                      ),
                                                                                                    ],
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
                                                                                                    horizontal: (lStyle.bgPaddingH * 0.65).clamp(0.0, 48.0),
                                                                                                    vertical: (lStyle.bgPaddingV * 0.65).clamp(0.0, 32.0),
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
                                                                                                    fontSize: (layer.size * 0.45).clamp(10.0, 110.0),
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
                                                                return wrapWithClippingMask(
                                                                  targetWidget: layerContentWidget,
                                                                  maskLayer: layerMaskObj,
                                                                  invert: lFx.clippingMaskInvert,
                                                                );
                                                              }),
                                                              // Interactive Draggable Overlay Handle for Active Clipping Mask Layers!
                                                              ...activeVisLayers
                                                                  .where((l) => consumedClipMaskIds.contains(l.id))
                                                                  .map((maskL) => _buildClippingMaskDragHandle(
                                                                        maskL,
                                                                        canvasW,
                                                                        canvasH,
                                                                      )),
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
                                                                  left: 8,
                                                                  top: 8,
                                                                  child: IgnorePointer(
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
                                                          child: Row(
                                              children: [
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints(
                                                          minWidth: 26,
                                                          minHeight: 26),
                                                  tooltip:
                                                      'Previous Frame (Left Arrow)',
                                                  icon: const Icon(
                                                      Icons
                                                          .skip_previous_rounded,
                                                      size: 17,
                                                      color: Colors.white70),
                                                  onPressed: () =>
                                                      _stepFrames(-1),
                                                ),
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints(
                                                          minWidth: 30,
                                                          minHeight: 28),
                                                  tooltip:
                                                      'Play / Pause (Space)',
                                                  icon: Icon(
                                                    _isPlaying
                                                        ? Icons
                                                            .pause_circle_filled_rounded
                                                        : Icons
                                                            .play_circle_filled_rounded,
                                                    color:
                                                        const Color(0xFF06B6D4),
                                                    size: 24,
                                                  ),
                                                  onPressed: _togglePlayPause,
                                                ),
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints(
                                                          minWidth: 26,
                                                          minHeight: 26),
                                                  tooltip:
                                                      'Next Frame (Right Arrow)',
                                                  icon: const Icon(
                                                      Icons.skip_next_rounded,
                                                      size: 17,
                                                      color: Colors.white70),
                                                  onPressed: () =>
                                                      _stepFrames(1),
                                                ),
                                                Expanded(
                                                  child: ValueListenableBuilder<Duration>(
                                                    valueListenable: _playheadPosNotifier,
                                                    builder: (ctx, livePos, _) {
                                                      final maxSec = (_hasTimelineContent
                                                              ? _playableTimelineEndSec
                                                              : (_totalDur.inMilliseconds / 1000.0))
                                                          .clamp(0.1, 99999.0)
                                                          .toDouble();
                                                      final liveSec =
                                                          (livePos.inMilliseconds / 1000.0)
                                                              .clamp(0.0, maxSec)
                                                              .toDouble();
                                                      return Row(
                                                        children: [
                                                          Text(
                                                            '${_formatDuration(livePos)} / ${_formatDuration(Duration(milliseconds: (maxSec * 1000).round()))}',
                                                            style: const TextStyle(
                                                                fontSize: 11.5,
                                                                fontFamily: 'Consolas',
                                                                color: Colors.white70),
                                                          ),
                                                          Expanded(
                                                            child: SliderTheme(
                                                              data: SliderTheme.of(ctx).copyWith(
                                                                trackHeight: 3,
                                                                thumbShape:
                                                                    const RoundSliderThumbShape(
                                                                        enabledThumbRadius: 5),
                                                              ),
                                                              child: Slider(
                                                                value: liveSec,
                                                                min: 0.0,
                                                                max: maxSec,
                                                                activeColor: const Color(0xFF06B6D4),
                                                                inactiveColor: Colors.white12,
                                                                onChanged: (v) => _seekToSeconds(v),
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      );
                                                    },
                                                  ),
                                                ),
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints(
                                                          minWidth: 24,
                                                          minHeight: 26),
                                                  tooltip: 'Mute / Unmute (M)',
                                                  icon: Icon(
                                                    _volume == 0
                                                        ? Icons
                                                            .volume_off_rounded
                                                        : Icons
                                                            .volume_up_rounded,
                                                    size: 15,
                                                    color: Colors.white54,
                                                  ),
                                                  onPressed: _toggleMute,
                                                ),
                                                SizedBox(
                                                  width: 62,
                                                  child: SliderTheme(
                                                    data: SliderTheme.of(
                                                            context)
                                                        .copyWith(
                                                      trackHeight: 2.5,
                                                      thumbShape:
                                                          const RoundSliderThumbShape(
                                                              enabledThumbRadius:
                                                                  4),
                                                    ),
                                                    child: Slider(
                                                      value: _volume,
                                                      min: 0,
                                                      max: 100,
                                                      activeColor: const Color(
                                                          0xFFA855F7),
                                                      inactiveColor:
                                                          Colors.white12,
                                                      onChanged: (v) {
                                                        setState(
                                                            () => _volume = v);
                                                        _syncActivePlayerVolume();
                                                      },
                                                    ),
                                                  ),
                                                ),
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints(
                                                          minWidth: 26,
                                                          minHeight: 26),
                                                  tooltip: _isFullScreen
                                                      ? 'Exit Full Screen (Esc / F)'
                                                      : 'Full Screen Preview (F)',
                                                  icon: Icon(
                                                    _isFullScreen
                                                        ? Icons
                                                            .fullscreen_exit_rounded
                                                        : Icons
                                                            .fullscreen_rounded,
                                                    size: 19,
                                                    color:
                                                        const Color(0xFF06B6D4),
                                                  ),
                                                  onPressed: () => setState(
                                                      () => _isFullScreen =
                                                          !_isFullScreen),
                                                ),
                                              ],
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
    final shadowScale = (canvasH / 540.0).clamp(0.35, 3.0);
    final List<Shadow> baseDropShadows = style.hasShadow
        ? [
            Shadow(
              color: ColorUtils.parseColor(style.shadowColorHex,
                      fallback: Colors.black)
                  .withOpacity(style.shadowOpacity.clamp(0.0, 1.0)),
              blurRadius: (style.shadowBlur * shadowScale).clamp(0.0, 36.0),
              offset: Offset(
                (style.shadowDistance * shadowScale).clamp(0.0, 24.0),
                (style.shadowDistance * shadowScale).clamp(0.0, 24.0),
              ),
            ),
          ]
        : const [];

    // Exact 2D pixel offset matching FFmpeg ASS \an5\pos(xPx,yPx) — supports edges & off-screen!
    final posDx = (style.xPosition - 0.5) * canvasW;
    final posDy = (style.yPosition - 0.5) * canvasH;
    // Proportional font size matching FFmpeg (assFontSize = fontSize * 2.4 on 1080p) with NO 48px cap!
    final previewFontSize =
        (style.fontSize * 2.15 * (canvasH / 1080.0)).clamp(8.0, 320.0);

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
            margin: const EdgeInsets.symmetric(horizontal: 18),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: (style.hasBackgroundBox && style.bgOpacity > 0.02)
                ? BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(8),
                    border: cap.id == _selectedCaptionId
                        ? Border.all(color: selBorderColor, width: 1.5)
                        : null,
                  )
                : (cap.id == _selectedCaptionId
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: selBorderColor.withAlpha(115), width: 1.1),
                      )
                    : null),
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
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
                            borderRadius: BorderRadius.circular(6),
                          );
                        }
                        break;
                      case 'word_glow':
                        fillCol = isActive ? hiCol : baseCol;
                        wScale = isActive ? 1.12 : 1.0;
                        if (isActive) {
                          shadows = [
                            Shadow(color: hiCol, blurRadius: 14),
                            Shadow(color: hiCol.withAlpha(200), blurRadius: 24),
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
                      lineHeight: 1.25,
                      hasStroke: style.hasStroke,
                      strokeColor: strokeCol,
                      strokeWidth: style.strokeWidth,
                      shadows: combinedWordShadows.isEmpty
                          ? null
                          : combinedWordShadows,
                      fontFamily: effFontFamily,
                    );

                    if (wordBoxDeco != null) {
                      wordWidget = Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1.5),
                        decoration: wordBoxDeco,
                        child: wordWidget,
                      );
                    }

                    return Transform.scale(scale: wScale, child: wordWidget);
                  }(),
              ],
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
        dy = 26.0 * (1.0 - t);
        opacity = (elapsed / 0.14).clamp(0.0, 1.0);
        break;
      case 'slide_down':
        final t = (elapsed / 0.18).clamp(0.0, 1.0);
        dy = -26.0 * (1.0 - t);
        opacity = (elapsed / 0.14).clamp(0.0, 1.0);
        break;
      case 'slide_left':
        final t = (elapsed / 0.20).clamp(0.0, 1.0);
        dx = -54.0 * (1.0 - t);
        opacity = (elapsed / 0.14).clamp(0.0, 1.0);
        break;
      case 'slide_right':
        final t = (elapsed / 0.20).clamp(0.0, 1.0);
        dx = 54.0 * (1.0 - t);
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
        blurSigma = 7.0 * (1.0 - t);
        scaleX = scaleY = 1.10 - 0.10 * t;
        opacity = (elapsed / 0.14).clamp(0.0, 1.0);
        break;
      case 'neon_glow':
        final t = (elapsed / 0.18).clamp(0.0, 1.0);
        scaleX = scaleY = 0.95 + 0.05 * t;
        opacity = math.min((elapsed / 0.12).clamp(0.0, 1.0),
            (remaining / 0.12).clamp(0.0, 1.0));
        textShadows = [
          Shadow(color: hiCol, blurRadius: 12),
          Shadow(color: hiCol.withAlpha(210), blurRadius: 24),
        ];
        break;
      case 'cinematic_spread':
        final t = (elapsed / 0.28).clamp(0.0, 1.0);
        letterSpacing = style.isRtl ? 0.0 : (7.5 * (1.0 - t));
        opacity = math.min((elapsed / 0.18).clamp(0.0, 1.0),
            (remaining / 0.15).clamp(0.0, 1.0));
        break;
      case 'glitch_flicker':
        if (elapsed < 0.16) {
          final step = (elapsed * 30).floor();
          dx = step.isEven ? 3.5 : -3.5;
          dy = step % 3 == 0 ? -1.5 : 1.5;
          opacity = step % 2 == 0 ? 0.65 : 1.0;
          textShadows = [
            Shadow(color: hiCol, offset: const Offset(3, 0), blurRadius: 2),
            const Shadow(
                color: Colors.pinkAccent,
                offset: Offset(-3, 0),
                blurRadius: 2),
          ];
        }
        break;
      case 'shake_impact':
        if (elapsed < 0.18) {
          final decay = 1.0 - (elapsed / 0.18);
          dx = math.sin(elapsed * 55.0) * 6.5 * decay;
          rotDeg = math.sin(elapsed * 55.0) * 3.5 * decay;
          scaleX = scaleY = 1.0 + 0.12 * decay;
        }
        break;
    }

    final showBox = style.hasBackgroundBox && style.bgOpacity > 0.02;
    final isPill = tpl == 'highlight_pill';

    Widget captionBox = Container(
      margin: const EdgeInsets.symmetric(horizontal: 18),
      padding: EdgeInsets.symmetric(
        horizontal: isPill ? 16 : 10,
        vertical: isPill ? 7 : 4,
      ),
      decoration: showBox
          ? BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(isPill ? 24 : 8),
              border: cap.id == _selectedCaptionId
                  ? Border.all(color: selBorderColor, width: 1.5)
                  : null,
            )
          : (cap.id == _selectedCaptionId
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(isPill ? 24 : 8),
                  border: Border.all(
                      color: selBorderColor.withAlpha(115), width: 1.1),
                )
              : null),
      child: _buildStrokedText(
        text: displayText,
        textAlign: TextAlign.center,
        textDirection: style.isRtl ? TextDirection.rtl : TextDirection.ltr,
        fontSize: previewFontSize,
        fillColor: baseCol,
        isBold: style.isBold,
        isItalic: style.isItalic,
        letterSpacing: letterSpacing,
        lineHeight: 1.35,
        hasStroke: style.hasStroke,
        strokeColor: strokeCol,
        strokeWidth: style.strokeWidth,
        shadows: (baseDropShadows.isEmpty &&
                (textShadows == null || textShadows.isEmpty))
            ? null
            : [
                ...baseDropShadows,
                if (textShadows != null) ...textShadows,
              ],
        fontFamily: effFontFamily,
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


  /// Renders an opaque alpha stencil of a Shape, PNG Image, or Text layer for Live Clipping Mask
  Widget _buildClippingMaskStencil(
    TimelineLayer layer,
    double canvasW,
    double canvasH,
  ) {
    final lStyle = _layerStyles[layer.id] ?? LayerStyle();
    final lFx = EffectsStore.of(layer.id);
    final lKf = _evalKeyframes(lFx, _currentSec);

    final effX = lKf?.xPos ?? layer.xPos;
    final effY = lKf?.yPos ?? layer.yPos;
    final effScale = lKf?.scale ?? lStyle.scale;
    final effRot = lKf?.rotation ?? lStyle.rotation;
    final imgSizeFactor = (layer.size / 500.0).clamp(0.05, 12.0).toDouble();
    final effectiveLayerScale =
        layer.type == 'image' ? (imgSizeFactor * effScale) : effScale;
    final layerFontFam =
        _layerFontFamilies[layer.id] ?? _loadedTextFontFamily;

    Widget stencilBody;
    if (layer.type == 'shape') {
      final unit = (canvasH / 1080.0).clamp(0.08, 4.0);
      final hPx = (layer.size * unit).clamp(12.0, canvasH * 4.0).toDouble();
      final aspectW =
          (hPx * (canvasW / canvasH)).clamp(12.0, canvasW * 4.0).toDouble();
      final kind = layer.content.toLowerCase();
      if (kind.contains('full')) {
        stencilBody = Container(
          width: canvasW,
          height: canvasH,
          color: Colors.white,
        );
      } else if (kind.contains('circle')) {
        stencilBody = Container(
          width: hPx,
          height: hPx,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
        );
      } else if (kind.contains('round')) {
        stencilBody = Container(
          width: aspectW,
          height: hPx,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius:
                BorderRadius.circular((18.0 * unit * 1.6).clamp(4.0, 32.0)),
          ),
        );
      } else if (kind.contains('line')) {
        final lh = (8.0 * unit) < 3.0 ? 3.0 : (8.0 * unit);
        stencilBody = Container(
          width: aspectW,
          height: lh,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(3),
          ),
        );
      } else {
        stencilBody = Container(
          width: aspectW,
          height: hPx,
          color: Colors.white,
        );
      }
    } else if (layer.type == 'image' && File(layer.content).existsSync()) {
      stencilBody = SizedBox(
        width: canvasW,
        height: canvasH,
        child: Image.file(
          File(layer.content),
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
        ),
      );
    } else {
      stencilBody = ConstrainedBox(
        constraints: BoxConstraints(maxWidth: canvasW * 0.94),
        child: _buildStrokedText(
          text: layer.formattedText,
          textAlign: layer.align == 'left'
              ? TextAlign.left
              : layer.align == 'right'
                  ? TextAlign.right
                  : TextAlign.center,
          textDirection: lStyle.isRtl ? TextDirection.rtl : TextDirection.ltr,
          fontSize: (layer.size * 0.45).clamp(10.0, 110.0),
          fillColor: Colors.white,
          isBold: layer.isBold,
          isItalic: lStyle.isItalic,
          isUnderline: lStyle.isUnderline,
          hasFill: true,
          letterSpacing: layer.letterSpacing * 0.5,
          lineHeight: layer.lineSpacing,
          hasStroke: false,
          strokeColor: Colors.white,
          strokeWidth: 0.0,
          shadows: null,
          fontFamily: layerFontFam,
        ),
      );
    }

    return IgnorePointer(
      child: Center(
        child: OverflowBox(
          minWidth: 0,
          maxWidth: double.infinity,
          minHeight: 0,
          maxHeight: double.infinity,
          child: Transform.translate(
            offset: Offset(
              (effX - 0.5) * canvasW + lStyle.anchorX,
              (effY - 0.5) * canvasH + lStyle.anchorY,
            ),
            child: Transform.rotate(
              angle: effRot * math.pi / 180.0,
              child: Transform.scale(
                scale: effectiveLayerScale,
                child: stencilBody,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Invisible interactive drag box + pink outline when selected so you can drag your Clipping Mask live!
  Widget _buildClippingMaskDragHandle(
    TimelineLayer layer,
    double canvasW,
    double canvasH,
  ) {
    final isSel = layer.id == _selectedLayerId;
    final lStyle = _layerStyles[layer.id] ?? LayerStyle();
    final lFx = EffectsStore.of(layer.id);
    final lKf = _evalKeyframes(lFx, _currentSec);

    final effX = lKf?.xPos ?? layer.xPos;
    final effY = lKf?.yPos ?? layer.yPos;
    final effScale = lKf?.scale ?? lStyle.scale;
    final effRot = lKf?.rotation ?? lStyle.rotation;
    final imgSizeFactor = (layer.size / 500.0).clamp(0.05, 12.0).toDouble();
    final effectiveLayerScale =
        layer.type == 'image' ? (imgSizeFactor * effScale) : effScale;
    final safeBorderScale = effectiveLayerScale.clamp(0.25, 12.0).toDouble();

    final unit = (canvasH / 1080.0).clamp(0.08, 4.0);
    double boxW = 140.0;
    double boxH = 80.0;
    if (layer.type == 'shape') {
      final hPx = (layer.size * unit).clamp(24.0, canvasH * 2.0).toDouble();
      final kind = layer.content.toLowerCase();
      boxH = kind.contains('line') ? 24.0 : hPx;
      boxW = kind.contains('circle')
          ? hPx
          : (hPx * (canvasW / canvasH)).clamp(24.0, canvasW * 2.0).toDouble();
    } else if (layer.type == 'image') {
      boxW = canvasW * 0.5;
      boxH = canvasH * 0.5;
    } else {
      final fSz = (layer.size * 0.45).clamp(14.0, 110.0);
      boxW = (layer.formattedText.length * fSz * 0.65).clamp(80.0, canvasW * 0.9);
      boxH = (fSz * 1.45).clamp(32.0, canvasH * 0.6);
    }

    return Center(
      child: OverflowBox(
        minWidth: 0,
        maxWidth: double.infinity,
        minHeight: 0,
        maxHeight: double.infinity,
        child: Transform.translate(
          offset: Offset(
            (effX - 0.5) * canvasW + lStyle.anchorX,
            (effY - 0.5) * canvasH + lStyle.anchorY,
          ),
          child: Transform.rotate(
            angle: effRot * math.pi / 180.0,
            child: Transform.scale(
              scale: effectiveLayerScale,
              child: MouseRegion(
                cursor: SystemMouseCursors.move,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => _selectLayer(layer),
                  onPanStart: (_) => _selectLayer(layer),
                  onPanUpdate: (details) {
                    setState(() {
                      final panGain =
                          effectiveLayerScale.clamp(0.05, 15.0).toDouble();
                      layer.xPos =
                          (layer.xPos + (details.delta.dx * panGain) / canvasW)
                              .clamp(-2.5, 3.5)
                              .toDouble();
                      layer.yPos =
                          (layer.yPos + (details.delta.dy * panGain) / canvasH)
                              .clamp(-2.5, 3.5)
                              .toDouble();
                      layer.position = 'custom';
                    });
                    _markHistoryDirty();
                  },
                  onPanEnd: (_) => _flushPendingHistory(),
                  child: Container(
                    width: boxW,
                    height: boxH,
                    decoration: isSel
                        ? BoxDecoration(
                            border: Border.all(
                              color: const Color(0xFFEC4899),
                              width: (1.6 / safeBorderScale)
                                  .clamp(0.3, 2.5)
                                  .toDouble(),
                            ),
                            borderRadius: BorderRadius.circular(
                              layer.content.toLowerCase().contains('circle')
                                  ? boxW / 2
                                  : 6,
                            ),
                          )
                        : null,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
