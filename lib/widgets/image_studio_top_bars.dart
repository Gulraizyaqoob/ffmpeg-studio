// Image Studio Pro — lib/widgets/image_studio_top_bars.dart
// Top Bar, Alignment Bar, Left Photoshop Toolbar, Center Canvas Viewport, Navigator Mini-Map & Contextual Bar
part of 'image_editor_studio.dart';

extension _ImageEditorStudioTopBars on _ImageEditorStudioState {
  Future<void> _openBatchThumbnailDialog() async {
    final targets = _layers
        .where((layer) => layer.type == 'text' && layer.visible && !layer.locked)
        .map((layer) => BatchThumbnailTarget(id: layer.id, name: layer.name))
        .toList();
    if (targets.isEmpty) {
      _setStatus('Add a visible, unlocked text layer before batch PNG export.');
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BatchThumbnailDialog(
        targets: targets,
        renderRow: (targetId, values, index) async {
          final fields = Map<String, String>.from(values)
            ..putIfAbsent('index', () => '${index + 1}');
          final clonedLayers = _layers.map((layer) => layer.copy()).toList();
          for (final layer in clonedLayers) {
            if (layer.type != 'text') continue;
            final originalText = layer.text;
            final expandedText =
                BatchThumbnailService.replacePlaceholders(originalText, fields);
            if (layer.id != targetId) {
              layer.text = expandedText;
              continue;
            }
            if (expandedText != originalText) {
              layer.text = expandedText;
            } else {
              final primaryValue = fields.entries
                  .where((entry) => entry.key.toLowerCase() != 'index')
                  .map((entry) => entry.value)
                  .firstWhere((value) => value.isNotEmpty,
                      orElse: () => originalText);
              layer.text = fields['text'] ?? fields['title'] ?? primaryValue;
            }
          }
          return _renderDocumentToPngBytes(overrideLayers: clonedLayers);
        },
      ),
    );
  }

  Future<void> _openMockupStudioDialog() async {
    if (_layers.isEmpty && _canvasBgMode == 'transparent') {
      _setStatus('Add content to the canvas before creating a mockup.');
      return;
    }
    try {
      final canvasPng = await _renderDocumentToPngBytes();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => MockupStudioDialog(artworkPng: canvasPng),
      );
    } catch (error) {
      _setStatus('Could not prepare canvas mockup: $error');
    }
  }

  /// Photoshop-Exact 9-Point Reference / Anchor Point Proxy Grid (Top-Left .. Center .. Bottom-Right) + Show ⊕ Toggle!
  Widget _buildAnchorPoint9GridWidget(PsLayer? sel, {bool compact = true}) {
    final double curAx = sel?.anchorX ?? 0.0;
    final double curAy = sel?.anchorY ?? 0.0;
    final double cellSz = compact ? 5.2 : 8.0;
    final double gap = compact ? 1.8 : 2.5;
    const vals = [-0.5, 0.0, 0.5];
    const names = [
      ['Top-Left', 'Top-Center', 'Top-Right'],
      ['Middle-Left', 'Center', 'Middle-Right'],
      ['Bottom-Left', 'Bottom-Center', 'Bottom-Right'],
    ];

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: _showAnchorPoint
              ? 'Anchor Point Crosshair (⊕): ON — Click to Hide on canvas'
              : 'Anchor Point Crosshair (⊕): OFF — Click to Show on canvas',
          child: InkWell(
            onTap: () {
              _set(() {
                _showAnchorPoint = !_showAnchorPoint;
                _statusText = _showAnchorPoint
                    ? 'Anchor Point Crosshair (⊕) Shown — Drag ⊕ or click any of the 9 squares!'
                    : 'Anchor Point Crosshair (⊕) Hidden';
              });
              _scheduleCanvasTick(invalidateArtwork: false);
            },
            borderRadius: BorderRadius.circular(3),
            child: Container(
              height: compact ? 22 : 26,
              padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 6),
              decoration: BoxDecoration(
                color: _showAnchorPoint
                    ? _proAccent.withAlpha(45)
                    : _proBgControl,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: _showAnchorPoint ? _proAccent : _proBorderSubtle,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.my_location_rounded,
                    size: compact ? 11.5 : 13.5,
                    color: _showAnchorPoint ? _proAccentLight : _proTextDim,
                  ),
                  if (!compact) ...[
                    const SizedBox(width: 4),
                    Text(
                      sel != null ? _anchorNameFor(curAx, curAy) : 'Center',
                      style: const TextStyle(
                        fontSize: 9.2,
                        fontWeight: FontWeight.w600,
                        color: _proText,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Container(
          padding: EdgeInsets.all(compact ? 2.5 : 4.0),
          decoration: BoxDecoration(
            color: _proBgHeader,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: _proBorder),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int r = 0; r < 3; r++)
                Padding(
                  padding: EdgeInsets.only(bottom: r < 2 ? gap : 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (int c = 0; c < 3; c++)
                        Padding(
                          padding: EdgeInsets.only(right: c < 2 ? gap : 0),
                          child: Tooltip(
                            message: sel == null
                                ? 'Select a layer to set Anchor Point (${names[r][c]})'
                                : 'Set Anchor Point: ${names[r][c]}',
                            child: InkWell(
                              onTap: sel == null
                                  ? null
                                  : () => _setLayerAnchorNormalized(
                                      sel, vals[c], vals[r]),
                              child: Container(
                                width: cellSz,
                                height: cellSz,
                                decoration: BoxDecoration(
                                  color: (sel != null &&
                                          (curAx - vals[c]).abs() < 0.04 &&
                                          (curAy - vals[r]).abs() < 0.04)
                                      ? const Color(0xFF22D3EE)
                                      : (r == 1 && c == 1
                                          ? _proTextMuted.withAlpha(150)
                                          : _proTextDim.withAlpha(115)),
                                  borderRadius: BorderRadius.circular(1.2),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTopAlignmentOptionsBar(StudioThemePalette th) {
    final selCount = _selectedLayerIds.isNotEmpty
        ? _selectedLayerIds.length
        : (_selectedLayerId != null ? 1 : 0);

    Widget alignIconBtn(IconData icon, String tip, String mode) {
      return Tooltip(
        message: tip,
        child: InkWell(
          onTap: () => _alignSelectedLayers(mode),
          borderRadius: BorderRadius.circular(4),
          child: Container(
            width: 24,
            height: 22,
            margin: const EdgeInsets.only(right: 2),
            decoration: BoxDecoration(
              color: _proBgControl,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: _proBorderSubtle),
            ),
            child: Icon(icon, size: 13.5, color: _proText),
          ),
        ),
      );
    }

    Widget toolPill(IconData icon, String label, String tip, VoidCallback onTap,
        {Color iconColor = _proAccentLight, bool active = false, bool danger = false}) {
      return Tooltip(
        message: tip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(5),
          child: Container(
            height: 23,
            margin: const EdgeInsets.only(right: 4),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: danger
                  ? _proDanger.withAlpha(48)
                  : (active ? _proAccent.withAlpha(48) : _proBgControl),
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: danger
                    ? _proDanger.withAlpha(150)
                    : (active ? _proAccent : _proBorder),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 12.5, color: iconColor),
                const SizedBox(width: 3),
                Text(label,
                    style: const TextStyle(
                        fontSize: 9.2, fontWeight: FontWeight.w600, color: _proText)),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: const BoxDecoration(
        color: _proBgPanel,
        border: Border(bottom: BorderSide(color: _proBorder)),
      ),
      child: Row(
        children: [
          // LEFT TOOLS
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                toolPill(Icons.grid_view_rounded, 'Collage', 'Photo Collage & Grid Maker',
                    _openPhotoCollageDialog, iconColor: const Color(0xFFA78BFA)),
                toolPill(Icons.texture_rounded, 'Pattern', 'Pattern & Texture Fill Layer',
                    _openPatternFillDialog, iconColor: const Color(0xFF2DD4BF)),
                toolPill(Icons.verified_outlined, 'Seal', 'Circular Seal / Stamp Maker',
                    _openCircularSealMakerDialog, iconColor: const Color(0xFFF472B6)),
                toolPill(Icons.emoji_emotions_outlined, 'Icons', '186 Offline Vector Icons & Stickers',
                    _openIconStickerLibraryDialog, iconColor: const Color(0xFF38BDF8)),
                toolPill(Icons.view_carousel_rounded, 'Batch', 'Batch PNG export from the active canvas',
                    _openBatchThumbnailDialog, iconColor: const Color(0xFF60A5FA)),
                toolPill(Icons.devices_rounded, 'Mockup', 'Create an iPhone, laptop, feed, or card mockup',
                    _openMockupStudioDialog, iconColor: const Color(0xFFA78BFA)),
              ],
            ),
          ),

          // EXACT CENTER: PHOTOSHOP ALIGNMENT BAR (Layers/Canvas + 6 Align + 2 Distribute!)
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      height: 22,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: _proBgHeader,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: _proBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final opt in const [
                            ('selection', 'Layers', 'Align selected layers relative to each other'),
                            ('canvas', 'Canvas', 'Align selected layer(s) relative to full Canvas'),
                          ])
                            Tooltip(
                              message: opt.$3,
                              child: InkWell(
                                onTap: () => _set(() => _alignTargetMode = opt.$1),
                                borderRadius: BorderRadius.circular(3),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _alignTargetMode == opt.$1
                                        ? _proAccent
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(
                                    opt.$2,
                                    style: TextStyle(
                                      fontSize: 9.0,
                                      fontWeight: _alignTargetMode == opt.$1
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: _alignTargetMode == opt.$1
                                          ? Colors.white
                                          : _proTextMuted,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 5),
                    Tooltip(
                      message: _snapToGuides
                          ? 'Smart Snap: ON — canvas, safe margins, guides, and visible layer bounds'
                          : 'Smart Snap: OFF',
                      child: InkWell(
                        onTap: () {
                          _set(() {
                            _snapToGuides = !_snapToGuides;
                            _smartSnapX.clear();
                            _smartSnapY.clear();
                            _smartSnapMarkers.clear();
                            _statusText = _snapToGuides
                                ? 'Smart Snapping Enabled'
                                : 'Smart Snapping Disabled';
                          });
                          _scheduleCanvasTick(invalidateArtwork: false);
                        },
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          height: 22,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(
                            color: _snapToGuides
                                ? const Color(0xFFFF2D95).withAlpha(35)
                                : _proBgControl,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: _snapToGuides
                                  ? const Color(0xFFFF2D95)
                                  : _proBorderSubtle,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.ads_click_rounded,
                                  size: 12.5,
                                  color: _snapToGuides
                                      ? const Color(0xFFFF2D95)
                                      : _proTextMuted),
                              const SizedBox(width: 4),
                              Text(
                                'Snap',
                                style: TextStyle(
                                  fontSize: 9.2,
                                  fontWeight: FontWeight.w600,
                                  color: _snapToGuides ? _proText : _proTextMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    alignIconBtn(Icons.align_horizontal_left_rounded, 'Align Left Edges', 'left'),
                    alignIconBtn(Icons.align_horizontal_center_rounded, 'Align Horizontal Centers', 'center_h'),
                    alignIconBtn(Icons.align_horizontal_right_rounded, 'Align Right Edges', 'right'),
                    Container(width: 1, height: 14, margin: const EdgeInsets.symmetric(horizontal: 3), color: _proBorder),
                    alignIconBtn(Icons.align_vertical_top_rounded, 'Align Top Edges', 'top'),
                    alignIconBtn(Icons.align_vertical_center_rounded, 'Align Vertical Centers', 'center_v'),
                    alignIconBtn(Icons.align_vertical_bottom_rounded, 'Align Bottom Edges', 'bottom'),
                    Container(width: 1, height: 14, margin: const EdgeInsets.symmetric(horizontal: 3), color: _proBorder),
                    alignIconBtn(Icons.horizontal_distribute_rounded, 'Distribute Horizontally', 'dist_h'),
                    alignIconBtn(Icons.vertical_distribute_rounded, 'Distribute Vertically', 'dist_v'),
                    Container(width: 1, height: 14, margin: const EdgeInsets.symmetric(horizontal: 5), color: _proBorder),
                    Tooltip(
                      message: _areTransformHandlesVisible
                          ? 'Show Transform Controls: ON — Click to Hide resize/rotate handles'
                          : 'Show Transform Controls: OFF — Click to Show resize/rotate handles',
                      child: InkWell(
                        onTap: () {
                          _set(() {
                            if (_showTransformControls && _transformHandlesDismissed) {
                              _transformHandlesDismissed = false;
                              _statusText = 'Transform Handles Shown (visible even outside canvas!)';
                            } else {
                              _showTransformControls = !_showTransformControls;
                              _transformHandlesDismissed = false;
                              if (!_showTransformControls) {
                                _hoverTransformHandle = null;
                                _activeTransformHandle = null;
                              }
                              _statusText = _showTransformControls
                                  ? 'Transform Handles Shown (visible even outside canvas!)'
                                  : 'Transform Handles Hidden';
                            }
                          });
                          _scheduleCanvasTick();
                        },
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          height: 22,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(
                            color: _areTransformHandlesVisible
                                ? _proAccent.withAlpha(48)
                                : _proBgControl,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: _areTransformHandlesVisible
                                  ? _proAccent
                                  : _proBorderSubtle,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _areTransformHandlesVisible
                                    ? Icons.check_box_rounded
                                    : Icons.check_box_outline_blank_rounded,
                                size: 12.5,
                                color: _areTransformHandlesVisible
                                    ? _proAccentLight
                                    : _proTextMuted,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Transform Handles',
                                style: TextStyle(
                                  fontSize: 9.2,
                                  fontWeight: _areTransformHandlesVisible
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: _areTransformHandlesVisible
                                      ? Colors.white
                                      : _proTextMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    _buildAnchorPoint9GridWidget(_selectedLayer, compact: true),
                    if (_transformSessionActive) ...[
                      if (_pendingPlaceTotal > 1) ...[
                        const SizedBox(width: 5),
                        Container(
                          height: 22,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _proAccent.withAlpha(50),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: _proAccentLight),
                          ),
                          child: Text(
                            'Place $_pendingPlaceCurrent/$_pendingPlaceTotal',
                            style: const TextStyle(
                              fontSize: 9.0,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 4),
                      Tooltip(
                        message: _transformSessionIsPlace
                            ? (_pendingPlaceQueue.isNotEmpty
                                ? 'Skip this image & load next (Esc)'
                                : 'Cancel placing this image (Esc)')
                            : 'Cancel Transform & Restore Previous Size (Esc)',
                        child: InkWell(
                          onTap: _cancelTransformSession,
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            height: 22,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            decoration: BoxDecoration(
                              color: _proDanger.withAlpha(42),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: _proDanger.withAlpha(170)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.close_rounded, size: 13, color: Color(0xFFFCA5A5)),
                                const SizedBox(width: 2),
                                Text(
                                  (_transformSessionIsPlace && _pendingPlaceQueue.isNotEmpty)
                                      ? 'Skip'
                                      : 'Cancel',
                                  style: const TextStyle(
                                    fontSize: 9.2,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFFFCA5A5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Tooltip(
                        message: _pendingPlaceQueue.isNotEmpty
                            ? 'Commit this image & place next image (Enter)'
                            : 'Commit Transform & Hide Handles (Enter)',
                        child: InkWell(
                          onTap: () => _commitTransformSession(hideHandles: true),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            height: 22,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF16A34A),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: const Color(0xFF4ADE80)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.check_rounded, size: 13.5, color: Colors.white),
                                const SizedBox(width: 3),
                                Text(
                                  _pendingPlaceQueue.isNotEmpty
                                      ? 'Place & Next (Enter)'
                                      : 'Done (Enter)',
                                  style: const TextStyle(
                                    fontSize: 9.4,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (_pendingPlaceQueue.isNotEmpty) ...[
                        const SizedBox(width: 4),
                        Tooltip(
                          message:
                              'Place ALL ${_pendingPlaceQueue.length} remaining dropped images immediately without waiting for Enter on each',
                          child: InkWell(
                            onTap: _placeAllRemainingQueuedImages,
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              height: 22,
                              padding: const EdgeInsets.symmetric(horizontal: 7),
                              decoration: BoxDecoration(
                                color: _proAccent,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.bolt_rounded,
                                      size: 12.5, color: Colors.white),
                                  const SizedBox(width: 2),
                                  Text(
                                    'Place All (${_pendingPlaceQueue.length})',
                                    style: const TextStyle(
                                      fontSize: 9.0,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                    if (selCount > 0) ...[
                      const SizedBox(width: 5),
                      Text('$selCount', style: const TextStyle(fontSize: 8.8, color: _proTextDim)),
                    ],
                  ],
                ),
              ),
            ),
          ),

          // RIGHT PRO UTILITIES
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                toolPill(Icons.camera_alt_outlined,
                    _savedSnapshots.isEmpty ? 'Snap' : 'Snap(${_savedSnapshots.length})',
                    'History Snapshots', _openSnapshotsDialog, iconColor: _proTextMuted),
                toolPill(Icons.crop_free_rounded, 'Bleed', 'Toggle Print Bleed & Safe Margins', () {
                  _set(() => _showPrintBleed = !_showPrintBleed);
                  _scheduleCanvasTick(invalidateArtwork: false);
                }, iconColor: const Color(0xFFFB7185), danger: _showPrintBleed),
                PopupMenuButton<String>(
                  tooltip: 'YouTube, Reels/Shorts & Broadcast Video Safe-Zone Guides',
                  color: _proBgPanel,
                  onSelected: (mode) {
                    _set(() {
                      _safeZoneOverlayMode = mode;
                      _statusText = mode == 'off'
                          ? 'Safe-Zone Guides: OFF'
                          : 'Safe-Zone Guides: ${mode.toUpperCase()} (Preview only — never baked into export)';
                    });
                    _scheduleCanvasTick(invalidateArtwork: false);
                  },
                  itemBuilder: (_) => [
                    CheckedPopupMenuItem<String>(
                      value: 'off',
                      checked: _safeZoneOverlayMode == 'off',
                      child: const Text('Off (Hide Safe Zones)',
                          style: TextStyle(fontSize: 11, color: _proText)),
                    ),
                    CheckedPopupMenuItem<String>(
                      value: 'youtube',
                      checked: _safeZoneOverlayMode == 'youtube',
                      child: const Text('YouTube Thumbnail (12:45 Timestamp Guard)',
                          style: TextStyle(fontSize: 11, color: _proText)),
                    ),
                    CheckedPopupMenuItem<String>(
                      value: 'reels_shorts',
                      checked: _safeZoneOverlayMode == 'reels_shorts',
                      child: const Text('Reels / TikTok / Shorts (9:16 UI Dead-Zones)',
                          style: TextStyle(fontSize: 11, color: _proText)),
                    ),
                    CheckedPopupMenuItem<String>(
                      value: 'broadcast',
                      checked: _safeZoneOverlayMode == 'broadcast',
                      child: const Text('Video Broadcast (80% Title / 90% Action Safe)',
                          style: TextStyle(fontSize: 11, color: _proText)),
                    ),
                  ],
                  child: Container(
                    height: 22,
                    margin: const EdgeInsets.only(right: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: _safeZoneOverlayMode != 'off'
                          ? const Color(0xFF0E7490).withAlpha(90)
                          : _proBgControl,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: _safeZoneOverlayMode != 'off'
                            ? const Color(0xFF22D3EE)
                            : _proBorder,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.tv_rounded,
                          size: 12,
                          color: _safeZoneOverlayMode != 'off'
                              ? const Color(0xFF22D3EE)
                              : _proTextMuted,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _safeZoneOverlayMode == 'off'
                              ? 'Safe Zone'
                              : (_safeZoneOverlayMode == 'youtube'
                                  ? 'Safe: YT'
                                  : (_safeZoneOverlayMode == 'reels_shorts'
                                      ? 'Safe: 9:16'
                                      : 'Safe: TV')),
                          style: const TextStyle(
                            fontSize: 9.4,
                            fontWeight: FontWeight.w600,
                            color: _proText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                toolPill(Icons.picture_as_pdf_rounded, 'PDF', 'Export / Edit PDF',
                    _openPdfStudioDialog, iconColor: const Color(0xFFF87171), danger: true),
                toolPill(Icons.qr_code_2_rounded, 'QR', 'Generate QR Code Layer',
                    _openQrCodeGeneratorDialog),
                toolPill(Icons.palette_outlined, 'Brand', 'Brand Kit (Colors, Fonts & Logo)',
                    _openBrandKitDialog, iconColor: const Color(0xFFFACC15)),
                toolPill(Icons.layers_rounded, 'Open PSD', 'Open Photoshop Template (.psd / .psb) with Editable Layers',
                    _pickAndOpenPsdFile, active: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 1. Color Harmonize / Auto Match Background (Photoshop 2026 "Harmonize"!)
  Future<void> _handleColorHarmonizeSelected() async {
    final fg = _selectedLayer ?? _targetImageLayer;
    if (_isBusy || fg == null || fg.decodedImage == null) {
      _setStatus('Select a foreground / cutout image layer first to Harmonize with background.');
      return;
    }
    // Render background composite (all visible layers below fg)
    final fgIdx = _layers.indexOf(fg);
    final bgLayers = fgIdx > 0 ? _layers.sublist(0, fgIdx) : <PsLayer>[];

    _set(() {
      _isBusy = true;
      _busyProgress = 0.35;
      _statusText = 'Harmonizing "${fg.name}" lighting & color tone to match background...';
    });
    try {
      final bgPng = await _renderDocumentToPngBytes(
        overrideW: 256,
        overrideH: 256,
        overrideLayers: bgLayers,
        overrideBgMode: _canvasBgMode == 'transparent' ? 'solid' : _canvasBgMode,
        includeGlobalColorGrade: true,
      );
      final codec = await ui.instantiateImageCodec(bgPng);
      final bgFrame = await codec.getNextFrame();
      codec.dispose();
      final harmonized = await _PsProStudioFxEngine.applyColorHarmonize(
        foreground: fg.decodedImage!,
        backgroundSample: bgFrame.image,
        strength: 0.42,
      );
      bgFrame.image.dispose();
      final bd = await harmonized.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null || !mounted) {
        if (!identical(harmonized, fg.decodedImage)) harmonized.dispose();
        return;
      }
      final outPath = p.join(
        Directory.systemTemp.path,
        'ps_harm_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
      if (!mounted) {
        if (!identical(harmonized, fg.decodedImage)) harmonized.dispose();
        return;
      }
      _pushUndo('Color Harmonize');
      _set(() {
        fg.imagePath = outPath;
        fg.decodedImage = harmonized;
        _statusText = 'Harmonized "${fg.name}" to match background lighting & color tone!';
      });
      _scheduleCanvasTick();
    } catch (e) {
      _setStatus('Harmonize Error: $e');
    } finally {
      if (mounted) _set(() => _isBusy = false);
    }
  }

  /// 2. Creative FX Filters Dialog (RGB Glitch, Motion Blur, Zoom Blur, Halftone, Pixelate/Mosaic!)
  Future<void> _openCreativeFxFiltersDialog() async {
    final target = _targetImageLayer;
    if (target == null || target.decodedImage == null) {
      _setStatus('Open or select an Image layer first to apply Creative FX Filters.');
      return;
    }
    String fxKind = 'glitch';
    double strength = 0.50;

    final chosen = await showDialog<({String kind, double strength})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: _proBgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: _proBorder),
          ),
          title: const Row(
            children: [
              Icon(Icons.auto_awesome_mosaic_rounded, size: 18, color: _proAccentLight),
              SizedBox(width: 8),
              Text('Creative FX Filters (Offline)',
                  style: TextStyle(fontSize: 13.5, color: _proText)),
            ],
          ),
          content: SizedBox(
            width: 390,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final f in const [
                      ('glitch', 'RGB Glitch'),
                      ('motion_blur', 'Motion Blur'),
                      ('zoom_blur', 'Zoom Blur'),
                      ('halftone', 'Halftone Dots'),
                      ('pixelate', 'Pixelate / Mosaic'),
                    ])
                      ChoiceChip(
                        label: Text(f.$2, style: const TextStyle(fontSize: 10.2)),
                        selected: fxKind == f.$1,
                        selectedColor: _proAccent,
                        onSelected: (_) => setDlg(() => fxKind = f.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                _miniSlider('Intensity', strength, 0.10, 1.0,
                    (v) => setDlg(() => strength = v),
                    suffix: '%', recordUndo: false),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel', style: TextStyle(color: _proTextMuted)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, (kind: fxKind, strength: strength)),
              child: const Text('Apply Filter'),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;

    _set(() {
      _isBusy = true;
      _busyProgress = 0.40;
      _statusText = 'Applying ${chosen.kind} filter...';
    });
    try {
      final outImg = await _PsProStudioFxEngine.applyCreativeFilter(
        sourceImage: target.decodedImage!,
        kind: chosen.kind,
        strength: chosen.strength,
      );
      final bd = await outImg.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null || !mounted) {
        if (!identical(outImg, target.decodedImage)) outImg.dispose();
        return;
      }
      final outPath = p.join(
        Directory.systemTemp.path,
        'ps_fx_${chosen.kind}_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
      if (!mounted) {
        if (!identical(outImg, target.decodedImage)) outImg.dispose();
        return;
      }
      _pushUndo('FX Filter: ${chosen.kind}');
      _set(() {
        target.imagePath = outPath;
        target.decodedImage = outImg;
        _statusText = 'Applied ${chosen.kind} FX Filter (Ctrl+Z Undo)!';
      });
      _scheduleCanvasTick();
    } catch (e) {
      _setStatus('FX Filter Error: $e');
    } finally {
      if (mounted) _set(() => _isBusy = false);
    }
  }

  /// 3. Selective Color / Color Range Replace Dialog (Recolor ONLY 1 target color!)
  Future<void> _openSelectiveColorReplaceDialog() async {
    final target = _targetImageLayer;
    if (target == null || target.decodedImage == null) {
      _setStatus('Open or select an Image layer first for Selective Color Replace.');
      return;
    }
    Color targetCol = _activeColor == Colors.black ? const Color(0xFFEF4444) : _activeColor;
    double tolerance = 48.0;
    double hueShift = 90.0;
    double satShift = 0.15;
    double lightShift = 0.0;

    final res = await showDialog<({Color col, double tol, double hue, double sat, double lit})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: _proBgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: _proBorder),
          ),
          title: const Row(
            children: [
              Icon(Icons.color_lens_outlined, size: 18, color: _proAccentLight),
              SizedBox(width: 8),
              Text('Selective Color / Range Replace',
                  style: TextStyle(fontSize: 13.5, color: _proText)),
            ],
          ),
          content: SizedBox(
            width: 370,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Tip: Use Eyedropper (I) first to pick the exact jacket/car color, then shift its Hue below!',
                  style: TextStyle(fontSize: 10, color: _proTextMuted),
                ),
                const SizedBox(height: 8),
                StudioColorSwatchButton(
                  label: 'Target Color to Replace',
                  color: targetCol,
                  onColorPicked: (c) => setDlg(() => targetCol = c),
                ),
                const SizedBox(height: 6),
                _miniSlider('Tolerance', tolerance, 10, 120,
                    (v) => setDlg(() => tolerance = v),
                    recordUndo: false),
                _miniSlider('Hue Shift', hueShift, -180, 180,
                    (v) => setDlg(() => hueShift = v),
                    suffix: '°', recordUndo: false),
                _miniSlider('Saturation', satShift, -1.0, 1.0,
                    (v) => setDlg(() => satShift = v),
                    suffix: '%', recordUndo: false),
                _miniSlider('Lightness', lightShift, -0.5, 0.5,
                    (v) => setDlg(() => lightShift = v),
                    suffix: '%', recordUndo: false),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel', style: TextStyle(color: _proTextMuted)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(
                ctx,
                (col: targetCol, tol: tolerance, hue: hueShift, sat: satShift, lit: lightShift),
              ),
              child: const Text('Replace Color'),
            ),
          ],
        ),
      ),
    );
    if (res == null || !mounted) return;

    _set(() {
      _isBusy = true;
      _busyProgress = 0.40;
      _statusText = 'Replacing selected color range...';
    });
    try {
      final outImg = await _PsProStudioFxEngine.applySelectiveColorReplace(
        sourceImage: target.decodedImage!,
        targetColor: res.col,
        tolerance: res.tol,
        hueShiftDeg: res.hue,
        satShift: res.sat,
        lightShift: res.lit,
      );
      final bd = await outImg.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null || !mounted) {
        if (!identical(outImg, target.decodedImage)) outImg.dispose();
        return;
      }
      final outPath = p.join(
        Directory.systemTemp.path,
        'ps_selcol_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
      if (!mounted) {
        if (!identical(outImg, target.decodedImage)) outImg.dispose();
        return;
      }
      _pushUndo('Selective Color Replace');
      _set(() {
        target.imagePath = outPath;
        target.decodedImage = outImg;
        _statusText = 'Selective Color Replaced cleanly (Ctrl+Z Undo)!';
      });
      _scheduleCanvasTick();
    } catch (e) {
      _setStatus('Selective Color Error: $e');
    } finally {
      if (mounted) _set(() => _isBusy = false);
    }
  }

  /// 4. Live RGB Histogram & 5-Color Dominant Palette Extractor!
  Future<void> _computeHistogramAndPalette() async {
    try {
      final png = await _renderDocumentToPngBytes(overrideW: 160, overrideH: 160);
      final codec = await ui.instantiateImageCodec(png);
      final frame = await codec.getNextFrame();
      codec.dispose();
      final bd = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      frame.image.dispose();
      if (bd == null || !mounted) return;

      final bytes = bd.buffer.asUint8List();
      final rBins = List<int>.filled(24, 0);
      final gBins = List<int>.filled(24, 0);
      final bBins = List<int>.filled(24, 0);
      final colorBuckets = <int, int>{};

      for (int i = 0; i < bytes.length; i += 4) {
        final a = bytes[i + 3];
        if (a < 20) continue;
        final r = bytes[i];
        final g = bytes[i + 1];
        final b = bytes[i + 2];
        rBins[(r * 23) ~/ 255]++;
        gBins[(g * 23) ~/ 255]++;
        bBins[(b * 23) ~/ 255]++;

        final qr = (r ~/ 32) * 32 + 16;
        final qg = (g ~/ 32) * 32 + 16;
        final qb = (b ~/ 32) * 32 + 16;
        final key = (qr << 16) | (qg << 8) | qb;
        colorBuckets[key] = (colorBuckets[key] ?? 0) + 1;
      }

      int maxBin = 1;
      for (int i = 0; i < 24; i++) {
        maxBin = math.max(maxBin, math.max(rBins[i], math.max(gBins[i], bBins[i])));
      }

      final sortedCols = colorBuckets.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final palette = <Color>[];
      for (final e in sortedCols) {
        final c = Color(0xFF000000 | e.key);
        final tooClose = palette.any((p0) =>
            (p0.red - c.red).abs() + (p0.green - c.green).abs() + (p0.blue - c.blue).abs() < 75);
        if (!tooClose) {
          palette.add(c);
          if (palette.length >= 5) break;
        }
      }

      _set(() {
        _histR = rBins.map((v) => v / maxBin).toList();
        _histG = gBins.map((v) => v / maxBin).toList();
        _histB = bBins.map((v) => v / maxBin).toList();
        _extractedPalette = palette;
        _statusText = 'Updated RGB Histogram & extracted ${palette.length} dominant palette colors!';
      });
    } catch (_) {}
  }

  /// 5. 52-Pattern & Custom Texture Library (Synced 100% with fx Pattern Overlay + Import/Define Custom Pattern!)
  Future<void> _openPatternFillDialog() async {
    await _PsCustomPatternStore.ensureLoaded();
    if (!mounted) return;
    String kind = 'dots';
    String catFilter = 'All';
    String searchQ = '';
    Color fg = const Color(0xFFFFFFFF);
    Color bg = const Color(0xFF0F172A);
    bool transparentBase = false;
    double scale = 44.0;

    final res = await showDialog<
        ({String kind, String label, Color fg, Color bg, bool transp, double sc, bool applyAsFx})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final customItems = _PsCustomPatternStore.items;
          final allEntries = <({String id, String label, String cat, bool isCustom, _PsCustomPatternItem? custom})>[
            for (final cp in customItems)
              (
                id: cp.patternKindId,
                label: cp.name,
                cat: 'Custom',
                isCustom: true,
                custom: cp,
              ),
            for (final pt in _PsProStudioFxEngine.patternCatalog)
              (
                id: pt.id,
                label: pt.label,
                cat: pt.cat,
                isCustom: false,
                custom: null,
              ),
          ];
          final curItem = allEntries.firstWhere(
              (e) => e.id == kind,
              orElse: () => allEntries.first);
          final qLow = searchQ.trim().toLowerCase();
          final filtered = allEntries.where((e) {
            if (catFilter != 'All' && e.cat != catFilter) return false;
            if (qLow.isNotEmpty &&
                !e.label.toLowerCase().contains(qLow) &&
                !e.cat.toLowerCase().contains(qLow)) {
              return false;
            }
            return true;
          }).toList();
          const patCats = [
            'All',
            'Custom',
            'Dots',
            'Lines',
            'Grid',
            'Geometric',
            'Ornament',
            'Organic',
            'Tech',
            'Texture',
            'Art',
          ];
          final sel = _selectedLayer;
          final canApplyFx =
              sel != null && sel.type != 'group' && sel.type != 'adjustment';

          return AlertDialog(
            backgroundColor: _proBgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: _proBorder),
            ),
            title: Row(
              children: [
                const Icon(Icons.texture_rounded, size: 18, color: Color(0xFF2DD4BF)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Patterns & Custom Textures (${_PsProStudioFxEngine.patternCatalog.length} + ${customItems.length} Custom)',
                    style: const TextStyle(fontSize: 13, color: _proText),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 470,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final item = await _importCustomPatternFromPc();
                            if (item != null) {
                              setDlg(() {
                                kind = item.patternKindId;
                                catFilter = 'All';
                              });
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: _proAccent),
                            foregroundColor: _proAccentLight,
                            minimumSize: const Size(0, 28),
                          ),
                          icon: const Icon(Icons.add_photo_alternate_outlined,
                              size: 14),
                          label: const Text('+ Import Custom Pattern',
                              style: TextStyle(fontSize: 10)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final item =
                                await _defineCustomPatternFromCurrentLayer();
                            if (item != null) {
                              setDlg(() {
                                kind = item.patternKindId;
                                catFilter = 'All';
                              });
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: _proBorder),
                            foregroundColor: _proText,
                            minimumSize: const Size(0, 28),
                          ),
                          icon: const Icon(Icons.dashboard_customize_outlined,
                              size: 14, color: Color(0xFF2DD4BF)),
                          label: const Text('Define from Layer',
                              style: TextStyle(fontSize: 10)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  SizedBox(
                    height: 30,
                    child: TextField(
                      style: const TextStyle(fontSize: 10.8, color: _proText),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: _proBgHeader,
                        hintText: 'Search all 52+ patterns & custom tiles...',
                        hintStyle: const TextStyle(
                            fontSize: 10, color: _proTextDim),
                        prefixIcon: const Icon(Icons.search_rounded,
                            size: 15, color: _proTextMuted),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(5),
                          borderSide: const BorderSide(color: _proBorder),
                        ),
                      ),
                      onChanged: (v) => setDlg(() => searchQ = v),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 24,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: patCats.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 4),
                      itemBuilder: (_, idx) {
                        final cat = patCats[idx];
                        final isSel = catFilter == cat;
                        return InkWell(
                          onTap: () => setDlg(() => catFilter = cat),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 3),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isSel ? _proAccent : _proBgHeader,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: isSel ? _proAccentLight : _proBorder,
                              ),
                            ),
                            child: Text(
                              cat == 'Custom'
                                  ? 'Custom (${customItems.length})'
                                  : cat,
                              style: TextStyle(
                                fontSize: 9.2,
                                fontWeight: isSel
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isSel ? Colors.white : _proTextMuted,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 7),
                  Container(
                    height: 190,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: _proBgHeader,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: _proBorder),
                    ),
                    child: filtered.isEmpty
                        ? Center(
                            child: Text(
                              catFilter == 'Custom'
                                  ? 'No Custom Patterns yet — click "+ Import Custom Pattern" or "Define from Layer"!'
                                  : 'No matching patterns found.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 10.5, color: _proTextMuted),
                            ),
                          )
                        : GridView.builder(
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 5,
                              mainAxisSpacing: 5,
                              crossAxisSpacing: 5,
                              childAspectRatio: 1.0,
                            ),
                            itemCount: filtered.length,
                            itemBuilder: (_, idx) {
                              final item = filtered[idx];
                              final isSel = kind == item.id;
                              final shortName = item.label
                                  .replaceFirst(RegExp(r'^\d+\.\s*'), '');
                              return Tooltip(
                                message: '${item.label} (${item.cat})',
                                child: InkWell(
                                  onTap: () => setDlg(() => kind = item.id),
                                  borderRadius: BorderRadius.circular(5),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: _proBgCanvas,
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(
                                        color: isSel
                                            ? _proAccentLight
                                            : _proBorder,
                                        width: isSel ? 1.8 : 1.0,
                                      ),
                                    ),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(4),
                                          child: CustomPaint(
                                            painter: _PsPatternSwatchPainter(
                                              kind: item.id,
                                              fg: fg,
                                              bg: transparentBase
                                                  ? const Color(0xFF1A1D24)
                                                  : bg,
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          left: 0,
                                          right: 0,
                                          bottom: 0,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 3, vertical: 2),
                                            decoration: BoxDecoration(
                                              color:
                                                  Colors.black.withAlpha(185),
                                              borderRadius:
                                                  const BorderRadius.vertical(
                                                bottom: Radius.circular(4),
                                              ),
                                            ),
                                            child: Text(
                                              shortName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontSize: 7.8,
                                                fontWeight: isSel
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                                color: isSel
                                                    ? _proAccentLight
                                                    : Colors.white,
                                              ),
                                            ),
                                          ),
                                        ),
                                        if (item.isCustom &&
                                            item.custom != null)
                                          Positioned(
                                            top: 2,
                                            right: 2,
                                            child: InkWell(
                                              onTap: () {
                                                _PsCustomPatternStore
                                                    .deletePattern(
                                                        item.custom!.id);
                                                if (kind == item.id) {
                                                  kind = 'dots';
                                                }
                                                setDlg(() {});
                                              },
                                              child: Container(
                                                width: 15,
                                                height: 15,
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withAlpha(200),
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                      color: _proDanger,
                                                      width: 0.8),
                                                ),
                                                child: const Icon(
                                                  Icons.close_rounded,
                                                  size: 10,
                                                  color: _proDanger,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Opacity(
                          opacity: kind.startsWith('custom:') ? 0.45 : 1.0,
                          child: IgnorePointer(
                            ignoring: kind.startsWith('custom:'),
                            child: StudioColorSwatchButton(
                              label: 'Pattern Ink',
                              color: fg,
                              onColorPicked: (c) => setDlg(() => fg = c),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Opacity(
                          opacity: transparentBase ? 0.45 : 1.0,
                          child: IgnorePointer(
                            ignoring: transparentBase,
                            child: StudioColorSwatchButton(
                              label: 'Base Fill',
                              color: bg,
                              onColorPicked: (c) => setDlg(() => bg = c),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: _proAccent,
                    value: transparentBase,
                    onChanged: (v) => setDlg(() => transparentBase = v == true),
                    title: const Text(
                      'Transparent Base (Overlay pattern directly onto photo/design)',
                      style: TextStyle(fontSize: 10.0, color: _proTextMuted),
                    ),
                  ),
                  _miniSlider('Tile / Repeat Size', scale, 12, 180,
                      (v) => setDlg(() => scale = v),
                      suffix: 'px', recordUndo: false),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('Cancel',
                    style: TextStyle(color: _proTextMuted)),
              ),
              if (canApplyFx)
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(
                    ctx,
                    (
                      kind: kind,
                      label: curItem.label,
                      fg: fg,
                      bg: transparentBase ? const Color(0x00000000) : bg,
                      transp: transparentBase,
                      sc: scale,
                      applyAsFx: true,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: _proAccent),
                    foregroundColor: _proAccentLight,
                  ),
                  icon: const Icon(Icons.auto_awesome_outlined, size: 13.5),
                  label: const Text('Apply as fx Overlay',
                      style: TextStyle(fontSize: 10.5)),
                ),
              ElevatedButton.icon(
                onPressed: () => Navigator.pop(
                  ctx,
                  (
                    kind: kind,
                    label: curItem.label,
                    fg: fg,
                    bg: transparentBase ? const Color(0x00000000) : bg,
                    transp: transparentBase,
                    sc: scale,
                    applyAsFx: false,
                  ),
                ),
                icon: const Icon(Icons.add_rounded, size: 14),
                label: const Text('Add Pattern Layer'),
              ),
            ],
          );
        },
      ),
    );
    if (res == null || !mounted) return;

    if (res.applyAsFx && _selectedLayer != null) {
      final sel = _selectedLayer!;
      _pushUndo('Pattern Overlay: ${res.label}');
      _set(() {
        sel.fxPatternOverlayEnabled = true;
        sel.fxPatternKind = res.kind;
        sel.fxPatternColor = res.fg;
        sel.fxPatternScale = res.sc.clamp(8.0, 180.0);
        sel.fxPatternOverlayOpacity =
            res.kind.startsWith('custom:') ? 0.85 : 0.65;
        _statusText =
            'Applied Pattern Overlay "${res.label}" on "${sel.name}" (Double-Click layer or click fx to fine-tune!)';
      });
      _scheduleCanvasTick();
      return;
    }

    final img = await _PsProStudioFxEngine.renderPatternLayer(
      w: _docWidth,
      h: _docHeight,
      kind: res.kind,
      fg: res.fg,
      bg: res.bg,
      step: res.sc,
    );
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    if (bd == null || !mounted) return;
    final outPath = p.join(
      Directory.systemTemp.path,
      'ps_pat_${res.kind}_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);

    _pushUndo('Add Pattern: ${res.label}');
    final layer = PsLayer(
      id: 'pat_${DateTime.now().microsecondsSinceEpoch}',
      name: 'Pattern: ${res.label}',
      type: 'image',
      opacity: res.transp ? 0.85 : 0.65,
      x: _docWidth * 0.5,
      y: _docHeight * 0.5,
      width: _docWidth.toDouble(),
      height: _docHeight.toDouble(),
      imagePath: outPath,
      originalImagePath: outPath,
      decodedImage: img,
    );
    _set(() {
      _layers.add(layer);
      _setSingleLayerSelection(layer.id);
      _statusText =
          'Added Pattern "${res.label}" — adjust Opacity or Blend Mode in Layers Panel!';
    });
    _scheduleCanvasTick();
  }

  /// 6. Photo Collage / Grid Maker (22 Pro Layouts: 2-Photo to 9-Photo Grids, Hero, Bento & Magazine!)
  Future<void> _openPhotoCollageDialog() async {
    const layouts = <({String id, String label, int count})>[
      (id: 'split2_v', label: '2-Photo • Vertical Split (1×2)', count: 2),
      (id: 'split2_h', label: '2-Photo • Horizontal Split (2×1)', count: 2),
      (id: 'split2_70_30', label: '2-Photo • Wide Left + Slim Right (70/30)', count: 2),
      (id: 'split2_30_70', label: '2-Photo • Slim Left + Wide Right (30/70)', count: 2),
      (id: 'cols3', label: '3-Photo • 3 Vertical Columns (1×3)', count: 3),
      (id: 'rows3', label: '3-Photo • 3 Horizontal Strips (3×1)', count: 3),
      (id: 'grid3_left', label: '3-Photo • 1 Big Left + 2 Stacked Right', count: 3),
      (id: 'grid3_right', label: '3-Photo • 2 Stacked Left + 1 Big Right', count: 3),
      (id: 'grid3_top', label: '3-Photo • 1 Big Top Banner + 2 Bottom', count: 3),
      (id: 'grid3_bottom', label: '3-Photo • 2 Top + 1 Big Bottom Banner', count: 3),
      (id: 'grid4', label: '4-Photo • Classic 2×2 Grid', count: 4),
      (id: 'cols4', label: '4-Photo • 4 Vertical Columns (1×4)', count: 4),
      (id: 'grid4_hero_left', label: '4-Photo • 1 Hero Left + 3 Right', count: 4),
      (id: 'grid4_hero_top', label: '4-Photo • 1 Hero Top + 3 Bottom', count: 4),
      (id: 'grid5_bento', label: '5-Photo • Bento Showcase (1 Big + 4)', count: 5),
      (id: 'grid5_top2_bot3', label: '5-Photo • 2 Top + 3 Bottom', count: 5),
      (id: 'grid5_center', label: '5-Photo • Center Focus + 4 Sides', count: 5),
      (id: 'grid6_3x2', label: '6-Photo • Classic 3×2 Grid', count: 6),
      (id: 'grid6_2x3', label: '6-Photo • Portrait 2×3 Grid', count: 6),
      (id: 'grid6_mag', label: '6-Photo • Magazine Feature (1 Big + 5)', count: 6),
      (id: 'grid8_4x2', label: '8-Photo • Gallery 4×2 Grid', count: 8),
      (id: 'grid9_3x3', label: '9-Photo • Instagram 3×3 Grid', count: 9),
    ];

    String layout = 'grid4';
    double gap = 16.0;
    double radius = 16.0;

    final res = await showDialog<({String layout, double gap, double rad})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: _proBgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: _proBorder),
          ),
          title: const Row(
            children: [
              Icon(Icons.grid_view_rounded, size: 18, color: Color(0xFFA78BFA)),
              SizedBox(width: 8),
              Text('Photo Collage / Grid Maker (22 Layouts)',
                  style: TextStyle(fontSize: 13.5, color: _proText)),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: layout,
                  isExpanded: true,
                  menuMaxHeight: 340,
                  dropdownColor: _proBgCard,
                  style: const TextStyle(fontSize: 11.2, color: _proText),
                  decoration: const InputDecoration(
                    labelText: 'Select Collage Layout (2 to 9 Photos)',
                    isDense: true,
                  ),
                  items: [
                    for (final lo in layouts)
                      DropdownMenuItem<String>(
                        value: lo.id,
                        child: Text(lo.label,
                            style: const TextStyle(
                                fontSize: 10.8, color: _proText)),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setDlg(() => layout = v);
                  },
                ),
                const SizedBox(height: 10),
                _miniSlider('Gap / Spacing', gap, 0, 60,
                    (v) => setDlg(() => gap = v),
                    suffix: 'px', recordUndo: false),
                _miniSlider('Corner Radius', radius, 0, 80,
                    (v) => setDlg(() => radius = v),
                    suffix: 'px', recordUndo: false),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel',
                  style: TextStyle(color: _proTextMuted)),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(
                  ctx, (layout: layout, gap: gap, rad: radius)),
              icon: const Icon(Icons.photo_library_outlined, size: 14),
              label: const Text('Pick Photos & Build Collage'),
            ),
          ],
        ),
      ),
    );
    if (res == null || !mounted) return;

    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: 'Select Photos for Collage',
      type: FileType.image,
      allowMultiple: true,
    );
    final paths = picked?.paths.whereType<String>().toList() ?? [];
    if (paths.isEmpty || !mounted) return;

    final w = _docWidth.toDouble();
    final h = _docHeight.toDouble();
    final g = res.gap;
    final cells = <Rect>[];

    void addGrid(int cols, int rows) {
      final cw = (w - g * (cols + 1)) / cols;
      final ch = (h - g * (rows + 1)) / rows;
      for (int r = 0; r < rows; r++) {
        for (int c = 0; c < cols; c++) {
          cells.add(Rect.fromLTWH(g + c * (cw + g), g + r * (ch + g), cw, ch));
        }
      }
    }

    switch (res.layout) {
      case 'split2_v':
        addGrid(2, 1);
        break;
      case 'split2_h':
        addGrid(1, 2);
        break;
      case 'split2_70_30':
        final w1 = (w - g * 3) * 0.68;
        final w2 = (w - g * 3) * 0.32;
        cells.add(Rect.fromLTWH(g, g, w1, h - g * 2));
        cells.add(Rect.fromLTWH(g * 2 + w1, g, w2, h - g * 2));
        break;
      case 'split2_30_70':
        final w1 = (w - g * 3) * 0.32;
        final w2 = (w - g * 3) * 0.68;
        cells.add(Rect.fromLTWH(g, g, w1, h - g * 2));
        cells.add(Rect.fromLTWH(g * 2 + w1, g, w2, h - g * 2));
        break;
      case 'cols3':
        addGrid(3, 1);
        break;
      case 'rows3':
        addGrid(1, 3);
        break;
      case 'grid3_left':
        final cw = (w - g * 3) * 0.5;
        final ch = (h - g * 3) * 0.5;
        cells.add(Rect.fromLTWH(g, g, cw, h - g * 2));
        cells.add(Rect.fromLTWH(g * 2 + cw, g, cw, ch));
        cells.add(Rect.fromLTWH(g * 2 + cw, g * 2 + ch, cw, ch));
        break;
      case 'grid3_right':
        final cw = (w - g * 3) * 0.5;
        final ch = (h - g * 3) * 0.5;
        cells.add(Rect.fromLTWH(g, g, cw, ch));
        cells.add(Rect.fromLTWH(g, g * 2 + ch, cw, ch));
        cells.add(Rect.fromLTWH(g * 2 + cw, g, cw, h - g * 2));
        break;
      case 'grid3_top':
        final cw = (w - g * 3) * 0.5;
        final ch = (h - g * 3) * 0.5;
        cells.add(Rect.fromLTWH(g, g, w - g * 2, ch));
        cells.add(Rect.fromLTWH(g, g * 2 + ch, cw, ch));
        cells.add(Rect.fromLTWH(g * 2 + cw, g * 2 + ch, cw, ch));
        break;
      case 'grid3_bottom':
        final cw = (w - g * 3) * 0.5;
        final ch = (h - g * 3) * 0.5;
        cells.add(Rect.fromLTWH(g, g, cw, ch));
        cells.add(Rect.fromLTWH(g * 2 + cw, g, cw, ch));
        cells.add(Rect.fromLTWH(g, g * 2 + ch, w - g * 2, ch));
        break;
      case 'cols4':
        addGrid(4, 1);
        break;
      case 'grid4_hero_left':
        final wBig = (w - g * 3) * 0.62;
        final wSm = (w - g * 3) * 0.38;
        final ch = (h - g * 4) / 3.0;
        cells.add(Rect.fromLTWH(g, g, wBig, h - g * 2));
        for (int r = 0; r < 3; r++) {
          cells.add(Rect.fromLTWH(g * 2 + wBig, g + r * (ch + g), wSm, ch));
        }
        break;
      case 'grid4_hero_top':
        final hBig = (h - g * 3) * 0.60;
        final hSm = (h - g * 3) * 0.40;
        final cw = (w - g * 4) / 3.0;
        cells.add(Rect.fromLTWH(g, g, w - g * 2, hBig));
        for (int c = 0; c < 3; c++) {
          cells.add(Rect.fromLTWH(g + c * (cw + g), g * 2 + hBig, cw, hSm));
        }
        break;
      case 'grid5_bento':
        final wLeft = (w - g * 3) * 0.48;
        final wRight = (w - g * 3) * 0.52;
        final cw = (wRight - g) * 0.5;
        final ch = (h - g * 3) * 0.5;
        cells.add(Rect.fromLTWH(g, g, wLeft, h - g * 2));
        for (int r = 0; r < 2; r++) {
          for (int c = 0; c < 2; c++) {
            cells.add(Rect.fromLTWH(
                g * 2 + wLeft + c * (cw + g), g + r * (ch + g), cw, ch));
          }
        }
        break;
      case 'grid5_top2_bot3':
        final ch = (h - g * 3) * 0.5;
        final cw2 = (w - g * 3) * 0.5;
        final cw3 = (w - g * 4) / 3.0;
        cells.add(Rect.fromLTWH(g, g, cw2, ch));
        cells.add(Rect.fromLTWH(g * 2 + cw2, g, cw2, ch));
        for (int c = 0; c < 3; c++) {
          cells.add(Rect.fromLTWH(g + c * (cw3 + g), g * 2 + ch, cw3, ch));
        }
        break;
      case 'grid5_center':
        final wSide = (w - g * 4) * 0.27;
        final wMid = (w - g * 4) * 0.46;
        final ch = (h - g * 3) * 0.5;
        cells.add(Rect.fromLTWH(g, g, wSide, ch));
        cells.add(Rect.fromLTWH(g, g * 2 + ch, wSide, ch));
        cells.add(Rect.fromLTWH(g * 2 + wSide, g, wMid, h - g * 2));
        cells.add(Rect.fromLTWH(g * 3 + wSide + wMid, g, wSide, ch));
        cells.add(Rect.fromLTWH(g * 3 + wSide + wMid, g * 2 + ch, wSide, ch));
        break;
      case 'grid6_3x2':
        addGrid(3, 2);
        break;
      case 'grid6_2x3':
        addGrid(2, 3);
        break;
      case 'grid6_mag':
        final cw = (w - g * 4) / 3.0;
        final ch = (h - g * 4) / 3.0;
        cells.add(Rect.fromLTWH(g, g, cw * 2 + g, ch * 2 + g));
        cells.add(Rect.fromLTWH(g * 3 + cw * 2, g, cw, ch));
        cells.add(Rect.fromLTWH(g * 3 + cw * 2, g * 2 + ch, cw, ch));
        for (int c = 0; c < 3; c++) {
          cells.add(Rect.fromLTWH(g + c * (cw + g), g * 3 + ch * 2, cw, ch));
        }
        break;
      case 'grid8_4x2':
        addGrid(4, 2);
        break;
      case 'grid9_3x3':
        addGrid(3, 3);
        break;
      default:
        addGrid(2, 2);
        break;
    }

    _pushUndo('Build Photo Collage');
    final now = DateTime.now().microsecondsSinceEpoch;
    final built = <PsLayer>[];
    for (int i = 0; i < cells.length; i++) {
      final cell = cells[i];
      final frameL = PsLayer(
        id: 'col_frm_${now}_$i',
        name: 'Collage Frame #${i + 1}',
        type: 'shape',
        x: cell.center.dx,
        y: cell.center.dy,
        width: cell.width,
        height: cell.height,
        shapeKind: 'rounded',
        cornerRadius: res.rad,
        fillColor: const Color(0xFF1F2937),
        hasFill: true,
        strokeWidth: 0.0,
      );
      built.add(frameL);

      final imgPath = paths[i % paths.length];
      final uiImg = await _decodeFileToUiImage(imgPath);
      if (uiImg != null) {
        final cover = math.max(
          cell.width / math.max(1, uiImg.width),
          cell.height / math.max(1, uiImg.height),
        );
        built.add(PsLayer(
          id: 'col_img_${now}_$i',
          name: p.basenameWithoutExtension(imgPath),
          type: 'image',
          clippedToBelow: true,
          x: cell.center.dx,
          y: cell.center.dy,
          width: uiImg.width * cover,
          height: uiImg.height * cover,
          imagePath: imgPath,
          originalImagePath: imgPath,
          decodedImage: uiImg,
        ));
      }
    }

    if (!mounted) return;
    _set(() {
      _canvasBgMode = 'solid';
      _layers.addAll(built);
      _sanitizeClippingMasks();
      if (built.isNotEmpty) _setSingleLayerSelection(built.last.id);
      _activeTool = PsTool.move;
      _statusText =
          'Created ${cells.length}-Photo Collage! Drag any photo inside its frame to reposition.';
    });
    _scheduleCanvasTick();
  }

  /// 1. Pro Seal / Rubber Stamp & Text-on-Path Maker (6 Authentic Styles!)
  Future<void> _openCircularSealMakerDialog() async {
    const sealStyles = <({String id, String label})>[
      (id: 'classic_ring', label: 'Classic Official Double Ring'),
      (id: 'wax_scallop', label: 'Scalloped Wax / Starburst Badge'),
      (id: 'vintage_distressed', label: 'Vintage Distressed Rubber Stamp'),
      (id: 'rect_office', label: 'Rectangular Approved Office Stamp'),
      (id: 'royal_ribbon', label: 'Royal Award Seal with Dual Ribbons'),
      (id: 'shield_crest', label: 'Heraldic Emblem Shield Crest'),
    ];
    final topCtrl = TextEditingController(text: 'OFFICIAL STUDIO SEAL');
    final botCtrl = TextEditingController(text: 'EST. 2026 • PAKISTAN');
    final midCtrl = TextEditingController(text: 'APPROVED');
    String styleId = 'classic_ring';
    Color sealColor = const Color(0xFFDC2626);
    double sealSize = 540.0;

    final res = await showDialog<
        ({String style, String top, String bot, String mid, Color col, double sz})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: _proBgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: _proBorder),
          ),
          title: const Row(
            children: [
              Icon(Icons.verified_outlined, size: 18, color: Color(0xFFF472B6)),
              SizedBox(width: 8),
              Text('Pro Seal & Stamp Maker (6 Styles)',
                  style: TextStyle(fontSize: 13.5, color: _proText)),
            ],
          ),
          content: SizedBox(
            width: 410,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: styleId,
                  isExpanded: true,
                  dropdownColor: _proBgCard,
                  style: const TextStyle(fontSize: 11, color: _proText),
                  decoration: const InputDecoration(
                    labelText: 'Seal / Stamp Style',
                    isDense: true,
                  ),
                  items: [
                    for (final st in sealStyles)
                      DropdownMenuItem<String>(
                        value: st.id,
                        child: Text(st.label,
                            style: const TextStyle(
                                fontSize: 10.8, color: _proText)),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setDlg(() => styleId = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: topCtrl,
                  style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'Top Curved / Header Text', isDense: true),
                  onSubmitted: (_) => Navigator.pop(ctx, (
                    style: styleId,
                    top: topCtrl.text.trim(),
                    bot: botCtrl.text.trim(),
                    mid: midCtrl.text.trim(),
                    col: sealColor,
                    sz: sealSize,
                  )),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: botCtrl,
                  style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'Bottom Curved / Footer Text', isDense: true),
                  onSubmitted: (_) => Navigator.pop(ctx, (
                    style: styleId,
                    top: topCtrl.text.trim(),
                    bot: botCtrl.text.trim(),
                    mid: midCtrl.text.trim(),
                    col: sealColor,
                    sz: sealSize,
                  )),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: midCtrl,
                  style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: 'Center Emblem / Main Stamp Text',
                      isDense: true),
                  onSubmitted: (_) => Navigator.pop(ctx, (
                    style: styleId,
                    top: topCtrl.text.trim(),
                    bot: botCtrl.text.trim(),
                    mid: midCtrl.text.trim(),
                    col: sealColor,
                    sz: sealSize,
                  )),
                ),
                const SizedBox(height: 10),
                StudioColorSwatchButton(
                  label: 'Seal / Ink Color',
                  color: sealColor,
                  onColorPicked: (c) => setDlg(() => sealColor = c),
                ),
                const SizedBox(height: 8),
                _miniSlider('Size', sealSize, 200, 1200,
                    (v) => setDlg(() => sealSize = v),
                    suffix: 'px', recordUndo: false),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel',
                  style: TextStyle(color: _proTextMuted)),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(
                ctx,
                (
                  style: styleId,
                  top: topCtrl.text.trim(),
                  bot: botCtrl.text.trim(),
                  mid: midCtrl.text.trim(),
                  col: sealColor,
                  sz: sealSize,
                ),
              ),
              icon: const Icon(Icons.add_rounded, size: 15),
              label: const Text('Create Seal Layer'),
            ),
          ],
        ),
      ),
    );
    topCtrl.dispose();
    botCtrl.dispose();
    midCtrl.dispose();
    if (res == null || !mounted) return;

    final img = await _PsCircularSealRenderer.renderSeal(
      style: res.style,
      topText: res.top,
      bottomText: res.bot,
      centerText: res.mid,
      color: res.col,
      sizePx: res.sz.round().clamp(200, 1400),
    );
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    if (bd == null || !mounted) return;
    final outPath = p.join(
      Directory.systemTemp.path,
      'ps_seal_${res.style}_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);

    _pushUndo('Add Seal (${res.style})');
    final layer = PsLayer(
      id: 'seal_${DateTime.now().microsecondsSinceEpoch}',
      name: 'Seal: ${res.mid.isEmpty ? "Stamp" : res.mid}',
      type: 'image',
      x: _docWidth * 0.5,
      y: _docHeight * 0.5,
      width: res.sz,
      height: res.sz,
      imagePath: outPath,
      originalImagePath: outPath,
      decodedImage: img,
      sealStyle: res.style,
      sealTopText: res.top,
      sealBottomText: res.bot,
      sealCenterText: res.mid,
      sealColor: res.col,
      sealCenterTextScale: 1.0,
      sealArcTextScale: 1.0,
    );
    _set(() {
      _layers.add(layer);
      _setSingleLayerSelection(layer.id);
      _activeTool = PsTool.move;
      _statusText =
          'Added Live-Editable Seal Layer (${res.style}) — edit text, color & size anytime in Properties!';
    });
    _scheduleCanvasTick();
  }

  /// Live re-renders an existing Seal/Stamp layer on canvas whenever its text,
  /// style, color, text scale, or size is edited in the Properties Panel!
  Future<void> _rerenderSealLayer(
    PsLayer layer, {
    bool recordUndo = false,
  }) async {
    if (!layer.isSealLayer) return;
    if (recordUndo) {
      _pushUndo('Edit Seal (${layer.sealCenterText})');
    }
    final renderPx = math
        .max<double>(layer.width, layer.height)
        .round()
        .clamp(240, 1400)
        .toInt();
    final img = await _PsCircularSealRenderer.renderSeal(
      style: layer.sealStyle ?? 'classic_ring',
      topText: layer.sealTopText,
      bottomText: layer.sealBottomText,
      centerText: layer.sealCenterText,
      color: layer.sealColor,
      sizePx: renderPx,
      centerTextScale: layer.sealCenterTextScale,
      arcTextScale: layer.sealArcTextScale,
    );
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    if (bd == null || !mounted) return;
    final outPath = p.join(
      Directory.systemTemp.path,
      'ps_seal_${layer.sealStyle}_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
    if (!mounted) return;
    _set(() {
      layer.decodedImage = img;
      layer.imagePath = outPath;
      layer.originalImagePath = outPath;
      layer.name =
          'Seal: ${layer.sealCenterText.trim().isEmpty ? "Stamp" : layer.sealCenterText.trim()}';
    });
    _scheduleCanvasTick();
  }

  /// 2. Offline Built-in Vector Icon & Sticker Library (186 Categorized Searchable Icons!)
  Future<void> _openIconStickerLibraryDialog() async {
    const categories = <String>[
      'All',
      'Business',
      'Social',
      'Commerce',
      'Media',
      'Arrows',
      'Food',
      'Tech',
      'Health',
      'Badges',
    ];
    const iconsList = <({String name, String cat, IconData icon})>[
      // Business & Contact (22)
      (name: 'Phone', cat: 'Business', icon: Icons.phone_rounded),
      (name: 'Phone In Talk', cat: 'Business', icon: Icons.phone_in_talk_rounded),
      (name: 'Smartphone', cat: 'Business', icon: Icons.smartphone_rounded),
      (name: 'Email', cat: 'Business', icon: Icons.email_rounded),
      (name: 'Drafts', cat: 'Business', icon: Icons.mark_email_read_rounded),
      (name: 'Location Pin', cat: 'Business', icon: Icons.location_on_rounded),
      (name: 'Map', cat: 'Business', icon: Icons.map_rounded),
      (name: 'Website', cat: 'Business', icon: Icons.language_rounded),
      (name: 'Public Globe', cat: 'Business', icon: Icons.public_rounded),
      (name: 'Briefcase', cat: 'Business', icon: Icons.work_rounded),
      (name: 'Office Building', cat: 'Business', icon: Icons.business_rounded),
      (name: 'Handshake', cat: 'Business', icon: Icons.handshake_rounded),
      (name: 'Group Team', cat: 'Business', icon: Icons.groups_rounded),
      (name: 'Person', cat: 'Business', icon: Icons.person_rounded),
      (name: 'Badge ID', cat: 'Business', icon: Icons.badge_rounded),
      (name: 'Clock / 24-7', cat: 'Business', icon: Icons.schedule_rounded),
      (name: 'Calendar', cat: 'Business', icon: Icons.calendar_month_rounded),
      (name: 'Event', cat: 'Business', icon: Icons.event_available_rounded),
      (name: 'Analytics', cat: 'Business', icon: Icons.analytics_rounded),
      (name: 'Trending Up', cat: 'Business', icon: Icons.trending_up_rounded),
      (name: 'Pie Chart', cat: 'Business', icon: Icons.pie_chart_rounded),
      (name: 'Support Agent', cat: 'Business', icon: Icons.support_agent_rounded),
      // Social & Communication (18)
      (name: 'Chat', cat: 'Social', icon: Icons.chat_rounded),
      (name: 'Forum', cat: 'Social', icon: Icons.forum_rounded),
      (name: 'Send / DM', cat: 'Social', icon: Icons.send_rounded),
      (name: 'Share', cat: 'Social', icon: Icons.share_rounded),
      (name: 'Thumb Up', cat: 'Social', icon: Icons.thumb_up_rounded),
      (name: 'Thumb Down', cat: 'Social', icon: Icons.thumb_down_rounded),
      (name: 'Heart', cat: 'Social', icon: Icons.favorite_rounded),
      (name: 'Bell Notify', cat: 'Social', icon: Icons.notifications_active_rounded),
      (name: 'Bookmark', cat: 'Social', icon: Icons.bookmark_rounded),
      (name: 'Campaign Megaphone', cat: 'Social', icon: Icons.campaign_rounded),
      (name: 'Tag / Mention', cat: 'Social', icon: Icons.alternate_email_rounded),
      (name: 'Hashtag', cat: 'Social', icon: Icons.tag_rounded),
      (name: 'Link', cat: 'Social', icon: Icons.link_rounded),
      (name: 'Comment', cat: 'Social', icon: Icons.comment_rounded),
      (name: 'Poll', cat: 'Social', icon: Icons.poll_rounded),
      (name: 'Follow Add', cat: 'Social', icon: Icons.person_add_rounded),
      (name: 'Smile', cat: 'Social', icon: Icons.sentiment_very_satisfied_rounded),
      (name: 'Mood Cool', cat: 'Social', icon: Icons.mood_rounded),
      // Commerce & Shopping (22)
      (name: 'Sale Tag', cat: 'Commerce', icon: Icons.local_offer_rounded),
      (name: 'Percent Off', cat: 'Commerce', icon: Icons.percent_rounded),
      (name: 'Sell', cat: 'Commerce', icon: Icons.sell_rounded),
      (name: 'Shopping Bag', cat: 'Commerce', icon: Icons.shopping_bag_rounded),
      (name: 'Cart', cat: 'Commerce', icon: Icons.shopping_cart_rounded),
      (name: 'Basket', cat: 'Commerce', icon: Icons.shopping_basket_rounded),
      (name: 'Storefront', cat: 'Commerce', icon: Icons.storefront_rounded),
      (name: 'Delivery Truck', cat: 'Commerce', icon: Icons.local_shipping_rounded),
      (name: 'Fast Delivery', cat: 'Commerce', icon: Icons.rocket_launch_rounded),
      (name: 'Credit Card', cat: 'Commerce', icon: Icons.credit_card_rounded),
      (name: 'Wallet', cat: 'Commerce', icon: Icons.account_balance_wallet_rounded),
      (name: 'Cash / Money', cat: 'Commerce', icon: Icons.payments_rounded),
      (name: 'Dollar', cat: 'Commerce', icon: Icons.attach_money_rounded),
      (name: 'Bank', cat: 'Commerce', icon: Icons.account_balance_rounded),
      (name: 'Receipt', cat: 'Commerce', icon: Icons.receipt_long_rounded),
      (name: 'Gift Box', cat: 'Commerce', icon: Icons.card_giftcard_rounded),
      (name: 'Redeem', cat: 'Commerce', icon: Icons.redeem_rounded),
      (name: 'Box Package', cat: 'Commerce', icon: Icons.inventory_2_rounded),
      (name: 'QR Code', cat: 'Commerce', icon: Icons.qr_code_2_rounded),
      (name: 'Diamond Luxury', cat: 'Commerce', icon: Icons.diamond_rounded),
      (name: 'Fashion', cat: 'Commerce', icon: Icons.checkroom_rounded),
      (name: 'Watch', cat: 'Commerce', icon: Icons.watch_rounded),
      // Media & Creative (20)
      (name: 'Camera', cat: 'Media', icon: Icons.photo_camera_rounded),
      (name: 'Gallery', cat: 'Media', icon: Icons.photo_library_rounded),
      (name: 'Video Cam', cat: 'Media', icon: Icons.videocam_rounded),
      (name: 'Play Circle', cat: 'Media', icon: Icons.play_circle_filled_rounded),
      (name: 'Movie Reel', cat: 'Media', icon: Icons.movie_rounded),
      (name: 'Clapperboard', cat: 'Media', icon: Icons.theaters_rounded),
      (name: 'Mic / Podcast', cat: 'Media', icon: Icons.mic_rounded),
      (name: 'Headphones', cat: 'Media', icon: Icons.headphones_rounded),
      (name: 'Music Note', cat: 'Media', icon: Icons.music_note_rounded),
      (name: 'Volume', cat: 'Media', icon: Icons.volume_up_rounded),
      (name: 'Brush', cat: 'Media', icon: Icons.brush_rounded),
      (name: 'Palette', cat: 'Media', icon: Icons.palette_rounded),
      (name: 'Edit Pen', cat: 'Media', icon: Icons.edit_rounded),
      (name: 'Scissors', cat: 'Media', icon: Icons.content_cut_rounded),
      (name: 'Layers', cat: 'Media', icon: Icons.layers_rounded),
      (name: 'Sparkles AI', cat: 'Media', icon: Icons.auto_awesome_rounded),
      (name: 'Magic Wand', cat: 'Media', icon: Icons.auto_fix_high_rounded),
      (name: 'Live TV', cat: 'Media', icon: Icons.live_tv_rounded),
      (name: 'Gamepad', cat: 'Media', icon: Icons.sports_esports_rounded),
      (name: 'Eye View', cat: 'Media', icon: Icons.visibility_rounded),
      // Arrows & UI (18)
      (name: 'Arrow Right', cat: 'Arrows', icon: Icons.arrow_circle_right_rounded),
      (name: 'Arrow Left', cat: 'Arrows', icon: Icons.arrow_circle_left_rounded),
      (name: 'Arrow Up', cat: 'Arrows', icon: Icons.arrow_circle_up_rounded),
      (name: 'Arrow Down', cat: 'Arrows', icon: Icons.arrow_circle_down_rounded),
      (name: 'Forward Bold', cat: 'Arrows', icon: Icons.arrow_forward_rounded),
      (name: 'North East', cat: 'Arrows', icon: Icons.north_east_rounded),
      (name: 'Double Arrow', cat: 'Arrows', icon: Icons.double_arrow_rounded),
      (name: 'Redo / Curve', cat: 'Arrows', icon: Icons.redo_rounded),
      (name: 'Refresh', cat: 'Arrows', icon: Icons.refresh_rounded),
      (name: 'Download', cat: 'Arrows', icon: Icons.download_rounded),
      (name: 'Upload', cat: 'Arrows', icon: Icons.upload_rounded),
      (name: 'Check Circle', cat: 'Arrows', icon: Icons.check_circle_rounded),
      (name: 'Check Bold', cat: 'Arrows', icon: Icons.check_rounded),
      (name: 'Cancel / X', cat: 'Arrows', icon: Icons.cancel_rounded),
      (name: 'Info', cat: 'Arrows', icon: Icons.info_rounded),
      (name: 'Warning', cat: 'Arrows', icon: Icons.warning_rounded),
      (name: 'Help', cat: 'Arrows', icon: Icons.help_rounded),
      (name: 'Search', cat: 'Arrows', icon: Icons.search_rounded),
      // Food, Home & Travel (22)
      (name: 'Restaurant', cat: 'Food', icon: Icons.restaurant_rounded),
      (name: 'Fast Food', cat: 'Food', icon: Icons.fastfood_rounded),
      (name: 'Pizza', cat: 'Food', icon: Icons.local_pizza_rounded),
      (name: 'Burger', cat: 'Food', icon: Icons.lunch_dining_rounded),
      (name: 'Coffee', cat: 'Food', icon: Icons.coffee_rounded),
      (name: 'Cafe Cup', cat: 'Food', icon: Icons.local_cafe_rounded),
      (name: 'Cake', cat: 'Food', icon: Icons.cake_rounded),
      (name: 'Ice Cream', cat: 'Food', icon: Icons.icecream_rounded),
      (name: 'Drink Bar', cat: 'Food', icon: Icons.local_bar_rounded),
      (name: 'Kitchen', cat: 'Food', icon: Icons.soup_kitchen_rounded),
      (name: 'Home', cat: 'Food', icon: Icons.home_rounded),
      (name: 'Apartment', cat: 'Food', icon: Icons.apartment_rounded),
      (name: 'Hotel', cat: 'Food', icon: Icons.hotel_rounded),
      (name: 'Car', cat: 'Food', icon: Icons.directions_car_rounded),
      (name: 'Bike', cat: 'Food', icon: Icons.two_wheeler_rounded),
      (name: 'Flight', cat: 'Food', icon: Icons.flight_rounded),
      (name: 'Train', cat: 'Food', icon: Icons.train_rounded),
      (name: 'Boat', cat: 'Food', icon: Icons.directions_boat_rounded),
      (name: 'Beach', cat: 'Food', icon: Icons.beach_access_rounded),
      (name: 'Mountain', cat: 'Food', icon: Icons.terrain_rounded),
      (name: 'Compass', cat: 'Food', icon: Icons.explore_rounded),
      (name: 'Luggage', cat: 'Food', icon: Icons.luggage_rounded),
      // Tech & Tools (20)
      (name: 'Laptop', cat: 'Tech', icon: Icons.laptop_mac_rounded),
      (name: 'Desktop PC', cat: 'Tech', icon: Icons.desktop_windows_rounded),
      (name: 'Tablet', cat: 'Tech', icon: Icons.tablet_mac_rounded),
      (name: 'CPU Chip', cat: 'Tech', icon: Icons.memory_rounded),
      (name: 'Code', cat: 'Tech', icon: Icons.code_rounded),
      (name: 'Terminal', cat: 'Tech', icon: Icons.terminal_rounded),
      (name: 'Cloud', cat: 'Tech', icon: Icons.cloud_rounded),
      (name: 'WiFi', cat: 'Tech', icon: Icons.wifi_rounded),
      (name: 'Bluetooth', cat: 'Tech', icon: Icons.bluetooth_rounded),
      (name: 'Battery', cat: 'Tech', icon: Icons.battery_charging_full_rounded),
      (name: 'Bolt / Power', cat: 'Tech', icon: Icons.bolt_rounded),
      (name: 'Settings Gear', cat: 'Tech', icon: Icons.settings_rounded),
      (name: 'Wrench / Repair', cat: 'Tech', icon: Icons.build_rounded),
      (name: 'Construction', cat: 'Tech', icon: Icons.construction_rounded),
      (name: 'Lock Security', cat: 'Tech', icon: Icons.lock_rounded),
      (name: 'Key', cat: 'Tech', icon: Icons.vpn_key_rounded),
      (name: 'Fingerprint', cat: 'Tech', icon: Icons.fingerprint_rounded),
      (name: 'Print', cat: 'Tech', icon: Icons.print_rounded),
      (name: 'Lightbulb Idea', cat: 'Tech', icon: Icons.lightbulb_rounded),
      (name: 'Satellite', cat: 'Tech', icon: Icons.satellite_alt_rounded),
      // Education, Health & Nature (22)
      (name: 'Graduation', cat: 'Health', icon: Icons.school_rounded),
      (name: 'Book', cat: 'Health', icon: Icons.menu_book_rounded),
      (name: 'Science Lab', cat: 'Health', icon: Icons.science_rounded),
      (name: 'Biotech', cat: 'Health', icon: Icons.biotech_rounded),
      (name: 'Medical Kit', cat: 'Health', icon: Icons.medical_services_rounded),
      (name: 'Hospital', cat: 'Health', icon: Icons.local_hospital_rounded),
      (name: 'Heart Pulse', cat: 'Health', icon: Icons.monitor_heart_rounded),
      (name: 'Medication', cat: 'Health', icon: Icons.medication_rounded),
      (name: 'Fitness Gym', cat: 'Health', icon: Icons.fitness_center_rounded),
      (name: 'Run Sport', cat: 'Health', icon: Icons.directions_run_rounded),
      (name: 'Yoga / Spa', cat: 'Health', icon: Icons.self_improvement_rounded),
      (name: 'Flower Spa', cat: 'Health', icon: Icons.spa_rounded),
      (name: 'Leaf Eco', cat: 'Health', icon: Icons.eco_rounded),
      (name: 'Tree Park', cat: 'Health', icon: Icons.park_rounded),
      (name: 'Water Drop', cat: 'Health', icon: Icons.water_drop_rounded),
      (name: 'Sun', cat: 'Health', icon: Icons.wb_sunny_rounded),
      (name: 'Crescent Moon', cat: 'Health', icon: Icons.dark_mode_rounded),
      (name: 'Mosque', cat: 'Health', icon: Icons.mosque_rounded),
      (name: 'Recycle', cat: 'Health', icon: Icons.recycling_rounded),
      (name: 'Paw Pet', cat: 'Health', icon: Icons.pets_rounded),
      (name: 'Child Care', cat: 'Health', icon: Icons.child_care_rounded),
      (name: 'Volunteer', cat: 'Health', icon: Icons.volunteer_activism_rounded),
      // Badges, Awards & Fun (22)
      (name: 'Verified', cat: 'Badges', icon: Icons.verified_rounded),
      (name: 'Verified User', cat: 'Badges', icon: Icons.verified_user_rounded),
      (name: 'Shield', cat: 'Badges', icon: Icons.shield_rounded),
      (name: 'Security', cat: 'Badges', icon: Icons.security_rounded),
      (name: 'Star', cat: 'Badges', icon: Icons.star_rounded),
      (name: 'Stars Cluster', cat: 'Badges', icon: Icons.stars_rounded),
      (name: 'Crown / VIP', cat: 'Badges', icon: Icons.workspace_premium_rounded),
      (name: 'Military Medal', cat: 'Badges', icon: Icons.military_tech_rounded),
      (name: 'Trophy', cat: 'Badges', icon: Icons.emoji_events_rounded),
      (name: 'Fire / Hot', cat: 'Badges', icon: Icons.local_fire_department_rounded),
      (name: 'New Release', cat: 'Badges', icon: Icons.new_releases_rounded),
      (name: 'Celebration', cat: 'Badges', icon: Icons.celebration_rounded),
      (name: 'Flag', cat: 'Badges', icon: Icons.flag_rounded),
      (name: 'Push Pin', cat: 'Badges', icon: Icons.push_pin_rounded),
      (name: 'Bookmark Added', cat: 'Badges', icon: Icons.bookmark_added_rounded),
      (name: 'Grade Star', cat: 'Badges', icon: Icons.grade_rounded),
      (name: 'Timer Flash', cat: 'Badges', icon: Icons.timer_rounded),
      (name: 'Speed', cat: 'Badges', icon: Icons.speed_rounded),
      (name: 'Target GPS', cat: 'Badges', icon: Icons.my_location_rounded),
      (name: 'Soccer', cat: 'Badges', icon: Icons.sports_soccer_rounded),
      (name: 'Cricket', cat: 'Badges', icon: Icons.sports_cricket_rounded),
      (name: 'Thumb Pro', cat: 'Badges', icon: Icons.thumb_up_alt_rounded),
    ];

    Color iconColor = _activeColor == Colors.black ? const Color(0xFFFACC15) : _activeColor;
    double iconSize = 220.0;
    String selCat = 'All';
    String searchQ = '';
    final searchCtrl = TextEditingController();

    final picked = await showDialog<({String name, IconData icon, Color col, double sz})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final q = searchQ.trim().toLowerCase();
          final filtered = iconsList.where((it) {
            if (selCat != 'All' && it.cat != selCat) return false;
            if (q.isNotEmpty) {
              return it.name.toLowerCase().contains(q) ||
                  it.cat.toLowerCase().contains(q);
            }
            return true;
          }).toList();

          return AlertDialog(
            backgroundColor: _proBgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: _proBorder),
            ),
            title: Row(
              children: [
                const Icon(Icons.emoji_emotions_outlined,
                    size: 18, color: Color(0xFF38BDF8)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Vector Icons & Stickers (${iconsList.length} Offline)',
                    style: const TextStyle(fontSize: 13.2, color: _proText),
                  ),
                ),
                SizedBox(
                  width: 170,
                  height: 28,
                  child: TextField(
                    controller: searchCtrl,
                    style: const TextStyle(fontSize: 10.5, color: Colors.white),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Search icons...',
                      hintStyle:
                          const TextStyle(fontSize: 9.8, color: _proTextDim),
                      prefixIcon: const Icon(Icons.search_rounded,
                          size: 14, color: _proTextMuted),
                      filled: true,
                      fillColor: _proBgCanvas,
                      contentPadding: const EdgeInsets.symmetric(vertical: 4),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(5),
                        borderSide: const BorderSide(color: _proBorder),
                      ),
                    ),
                    onChanged: (v) => setDlg(() => searchQ = v),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 580,
              height: 450,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 150,
                        child: StudioColorSwatchButton(
                          label: 'Icon Color',
                          color: iconColor,
                          onColorPicked: (c) => setDlg(() => iconColor = c),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _miniSlider('Size', iconSize, 64, 600,
                            (v) => setDlg(() => iconSize = v),
                            suffix: 'px', recordUndo: false),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final cat in categories)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: ChoiceChip(
                              label: Text(cat,
                                  style: const TextStyle(fontSize: 9.4)),
                              selected: selCat == cat,
                              selectedColor: _proAccent,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) => setDlg(() => selCat = cat),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(
                            child: Text('No matching icons.',
                                style: TextStyle(
                                    fontSize: 11, color: _proTextMuted)),
                          )
                        : GridView.builder(
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 7,
                              crossAxisSpacing: 6,
                              mainAxisSpacing: 6,
                            ),
                            itemCount: filtered.length,
                            itemBuilder: (_, i) {
                              final item = filtered[i];
                              return Tooltip(
                                message: '${item.name} (${item.cat})',
                                child: InkWell(
                                  onTap: () => Navigator.pop(
                                    ctx,
                                    (
                                      name: item.name,
                                      icon: item.icon,
                                      col: iconColor,
                                      sz: iconSize,
                                    ),
                                  ),
                         borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: _proBgCard,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: _proBorderSubtle),
                                    ),
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(item.icon,
                                            size: 22, color: iconColor),
                                        const SizedBox(height: 3),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 2),
                                          child: Text(
                                            item.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 7.4,
                                                color: _proTextMuted),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('Close',
                    style: TextStyle(color: _proTextMuted)),
              ),
            ],
          );
        },
      ),
    );
    searchCtrl.dispose();
    if (picked == null || !mounted) return;

    final px = picked.sz.round().clamp(64, 1024);
    final rec = ui.PictureRecorder();
    final c = Canvas(rec, Rect.fromLTWH(0, 0, px.toDouble(), px.toDouble()));
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(picked.icon.codePoint),
        style: TextStyle(
          fontSize: px * 0.82,
          fontFamily: picked.icon.fontFamily,
          package: picked.icon.fontPackage,
          color: picked.col,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset((px - tp.width) * 0.5, (px - tp.height) * 0.5));
    tp.dispose();
    final pic = rec.endRecording();
    final img = await pic.toImage(px, px);
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    pic.dispose();
    if (bd == null || !mounted) {
      img.dispose();
      return;
    }

    final outPath = p.join(
      Directory.systemTemp.path,
      'ps_icon_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
    if (!mounted) {
      img.dispose();
      return;
    }

    _pushUndo('Add Icon: ${picked.name}');
    final layer = PsLayer(
      id: 'ico_${DateTime.now().microsecondsSinceEpoch}',
      name: 'Icon: ${picked.name}',
      type: 'image',
      x: _docWidth * 0.5,
      y: _docHeight * 0.5,
      width: picked.sz,
      height: picked.sz,
      imagePath: outPath,
      originalImagePath: outPath,
      decodedImage: img,
      fxColorOverlayEnabled: false,
      fxColorOverlayColor: picked.col,
      fxColorOverlayOpacity: 1.0,
    );
    _set(() {
      _layers.add(layer);
      _setSingleLayerSelection(layer.id);
      _activeTool = PsTool.move;
      _statusText = 'Added Icon "${picked.name}"!';
    });
    _scheduleCanvasTick();
  }

  /// 3. History Snapshots Manager (Save named milestones & restore anytime!)
  Future<void> _openSnapshotsDialog() async {
    final nameCtrl = TextEditingController(
        text: 'Snapshot #${_savedSnapshots.length + 1}');
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: _proBgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: _proBorder),
          ),
          title: const Row(
            children: [
              Icon(Icons.camera_alt_outlined, size: 18, color: _proAccentLight),
              SizedBox(width: 8),
              Text('History Snapshots (Milestones)',
                  style: TextStyle(fontSize: 13.5, color: _proText)),
            ],
          ),
          content: SizedBox(
            width: 400,
            height: 300,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: nameCtrl,
                        style: const TextStyle(fontSize: 11, color: Colors.white),
                        decoration: const InputDecoration(
                          hintText: 'Snapshot Name... (Enter to Save)',
                          isDense: true,
                        ),
                        onSubmitted: (_) {
                          final lbl = nameCtrl.text.trim().isEmpty
                              ? 'Snapshot #${_savedSnapshots.length + 1}'
                              : nameCtrl.text.trim();
                          _set(() {
                            _savedSnapshots.insert(0, _captureHistory(label: lbl));
                          });
                          nameCtrl.text = 'Snapshot #${_savedSnapshots.length + 1}';
                          setDlg(() {});
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    ElevatedButton.icon(
                      onPressed: () {
                        final lbl = nameCtrl.text.trim().isEmpty
                            ? 'Snapshot #${_savedSnapshots.length + 1}'
                            : nameCtrl.text.trim();
                        _set(() {
                          _savedSnapshots.insert(0, _captureHistory(label: lbl));
                        });
                        nameCtrl.text = 'Snapshot #${_savedSnapshots.length + 1}';
                        setDlg(() {});
                      },
                      icon: const Icon(Icons.add_a_photo_outlined, size: 13),
                      label: const Text('Save', style: TextStyle(fontSize: 10.5)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: _savedSnapshots.isEmpty
                      ? const Center(
                          child: Text(
                            'No snapshots yet — click Save to bookmark current canvas state!',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11, color: _proTextMuted),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _savedSnapshots.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 5),
                          itemBuilder: (_, i) {
                            final s = _savedSnapshots[i];
                            final hh = s.timestamp.hour.toString().padLeft(2, '0');
                            final mm = s.timestamp.minute.toString().padLeft(2, '0');
                            final ss = s.timestamp.second.toString().padLeft(2, '0');
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                              decoration: BoxDecoration(
                                color: _proBgCard,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: _proBorderSubtle),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(s.label,
                                            style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: _proText)),
                                        Text(
                                          '${s.layers.length} layers • ${s.docWidth}×${s.docHeight} • $hh:$mm:$ss',
                                          style: const TextStyle(
                                              fontSize: 9.5, color: _proTextMuted),
                                        ),
                                      ],
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () {
                                      _pushUndo('Restore: ${s.label}');
                                      _restoreHistory(s);
                                      Navigator.pop(ctx);
                                      _setStatus('Restored Snapshot "${s.label}"!');
                                    },
                                    child: const Text('Restore', style: TextStyle(fontSize: 10.5)),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () {
                                      _set(() => _savedSnapshots.removeAt(i));
                                      setDlg(() {});
                                    },
                                    icon: const Icon(Icons.delete_outline_rounded,
                                        size: 15, color: _proDanger),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close', style: TextStyle(color: _proTextMuted)),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
  }

  /// 4. PDF Studio Dialog: Export Print-Ready Single/Multi-Page PDF OR Open & Edit an Existing PDF!
  Future<void> _openPdfStudioDialog() async {
    final isMultiPdf = _pdfPages.isNotEmpty;
    final pageCount = _pdfPages.length;
    final choice = await showDialog<String?>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _proBgPanel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: _proBorder),
        ),
        title: const Row(
          children: [
            Icon(Icons.picture_as_pdf_rounded, size: 19, color: Color(0xFFF87171)),
            SizedBox(width: 8),
            Text('PDF Studio (Multi-Page Editor & Exporter)',
                style: TextStyle(fontSize: 13.5, color: _proText)),
          ],
        ),
        content: SizedBox(
          width: 430,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isMultiPdf
                    ? 'Active Multi-Page PDF: "${p.basename(_activePdfSourcePath ?? "document.pdf")}" ($pageCount pages loaded at $_activePdfDpi DPI). Export saves ALL $pageCount edited pages in order into one PDF.'
                    : 'Export your current design as a crisp print-ready PDF file, or open any multi-page PDF document (rendered cleanly onto pure white at 150/200/300 DPI) to annotate with Seals, Text, Signatures & AI tools.',
                style: const TextStyle(
                    fontSize: 11.2, color: _proTextMuted, height: 1.4),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () => Navigator.pop(ctx, 'export_pdf'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                icon: const Icon(Icons.save_alt_rounded, size: 16),
                label: Text(
                  isMultiPdf
                      ? 'Export Edited Multi-Page PDF ($pageCount Pages)'
                      : 'Export Canvas as PDF ($_docWidth×$_docHeight)',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(ctx, 'import_pdf'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                icon: const Icon(Icons.file_open_outlined,
                    size: 16, color: _proAccentLight),
                label: const Text('Open & Edit Existing PDF File (.pdf)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Cancel', style: TextStyle(color: _proTextMuted)),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'export_pdf') {
      await _exportDocumentToPdf();
    } else if (choice == 'import_pdf') {
      await _importPdfForEditing();
    }
  }

  /// Snapshots the currently displayed canvas state back into `_pdfPages[_activePdfPageIndex]`.
  void _snapshotActivePdfPage() {
    if (_pdfPages.isEmpty ||
        _activePdfPageIndex < 0 ||
        _activePdfPageIndex >= _pdfPages.length) {
      return;
    }
    final pg = _pdfPages[_activePdfPageIndex];
    pg.width = _docWidth;
    pg.height = _docHeight;
    pg.layers = List<PsLayer>.from(_layers);
    pg.selectedLayerId = _selectedLayerId;
    pg.canvasBgMode = _canvasBgMode;
    pg.canvasBgColor1 = _canvasBgColor1;
    pg.isInitialized = true;
  }

  /// Ensures [pg] has its base rendered PNG decoded into a live `PsLayer` before editing or export.
  Future<void> _ensurePdfPageInitialized(_PsPdfPageDoc pg) async {
    if (pg.isInitialized && pg.layers.isNotEmpty) {
      // Ensure the base image layer is still decoded
      final base = pg.layers.first;
      if (base.type == 'image' &&
          base.decodedImage == null &&
          base.imagePath != null &&
          File(base.imagePath!).existsSync()) {
        base.decodedImage = await _decodeFileToUiImage(base.imagePath!);
      }
      return;
    }
    final decoded = await _decodeFileToUiImage(pg.basePngPath);
    if (decoded == null) {
      throw Exception(
          'Could not decode rendered PDF page ${pg.pdfPageNumber}.');
    }
    final scale = math.min(
      1.0,
      4096 / math.max(decoded.width, decoded.height),
    );
    final w = math.max(1, (decoded.width * scale).round());
    final h = math.max(1, (decoded.height * scale).round());
    pg.width = w;
    pg.height = h;
    final baseLayer = PsLayer(
      id: 'pdf_p${pg.pdfPageNumber}_base_${DateTime.now().microsecondsSinceEpoch}',
      name: 'PDF Page ${pg.pdfPageNumber}',
      type: 'image',
      x: w / 2.0,
      y: h / 2.0,
      width: w.toDouble(),
      height: h.toDouble(),
      imagePath: pg.basePngPath,
      originalImagePath: pg.basePngPath,
      decodedImage: decoded,
    );
    final editableTextLayers = <PsLayer>[];
    final content = pg.extractedTextContent;
    if (content != null && content.lines.isNotEmpty) {
      final scaleX = w / math.max(1.0, content.pageSize.width);
      final scaleY = h / math.max(1.0, content.pageSize.height);
      final fontPaths = <String, String>{
        for (final font in _getAvailableSystemAndAppFonts())
          font.name.toLowerCase(): font.path,
      };
      for (var i = 0; i < content.lines.length; i++) {
        final line = content.lines[i];
        final fontName = line.fontName.isEmpty ? 'Segoe UI' : line.fontName;
        final normalizedFontName =
            fontName.replaceFirst(RegExp(r'^[A-Z]{6}\+'), '').toLowerCase();
        final fontPath = fontPaths[normalizedFontName];
        final loadedFontFamily = fontPath == null
            ? null
            : await _loadFontFamilyFromFile(fontPath);
        final bounds = PdfTextImportService.scaleBoundsToRaster(
          content: PdfPageTextContent(
            pageIndex: content.pageIndex,
            pageSize: content.pageSize,
            lines: [line],
          ),
          rasterWidth: w,
          rasterHeight: h,
        ).firstOrNull;
        if (bounds == null || bounds.isEmpty) continue;
        editableTextLayers.add(
          PsLayer(
            id: 'pdf_text_p${pg.pdfPageNumber}_${i}_${DateTime.now().microsecondsSinceEpoch}',
            name: 'PDF Text ${i + 1}',
            type: 'text',
            x: bounds.center.dx,
            y: bounds.center.dy,
            width: bounds.width,
            height: bounds.height,
            text: line.text,
            fontSize: (line.fontSize * (scaleX + scaleY) / 2)
                .clamp(4.0, 512.0)
                .toDouble(),
            fontFamily: loadedFontFamily ?? fontName,
            fontDisplayName: fontName,
            fontPath: fontPath,
            fontWeightVal: line.isBold ? 700 : 400,
            isBold: line.isBold,
            isItalic: line.isItalic,
            textAlign: TextAlign.left,
            textColor: const Color(0xFF000000),
          ),
        );
      }
    }
    pg.layers = [baseLayer, ...editableTextLayers];
    pg.selectedLayerId =
        editableTextLayers.isNotEmpty ? editableTextLayers.last.id : baseLayer.id;
    pg.canvasBgMode = 'solid';
    pg.canvasBgColor1 = const Color(0xFFFFFFFF);
    pg.isInitialized = true;
  }

  /// Switches the active Image Studio canvas to PDF page [targetIndex] (0-based into `_pdfPages`),
  /// preserving all user edits on every page and exact portrait/landscape aspect ratios.
  Future<void> _switchToPdfPage(int targetIndex) async {
    if (_pdfPages.isEmpty ||
        targetIndex < 0 ||
        targetIndex >= _pdfPages.length ||
        _isBusy) {
      return;
    }
    if (targetIndex == _activePdfPageIndex && _layers.isNotEmpty) return;

    // Commit any active transform before switching pages
    if (_transformSessionActive) {
      _commitTransformSession(
        hideHandles: true,
        updateStatus: false,
        advancePlaceQueue: false,
      );
    }

    _snapshotActivePdfPage();

    final target = _pdfPages[targetIndex];
    try {
      await _ensurePdfPageInitialized(target);
      if (!mounted) return;
      _set(() {
        _activePdfPageIndex = targetIndex;
        _docWidth = target.width;
        _docHeight = target.height;
        _origDocWidth = target.width;
        _origDocHeight = target.height;
        _prevDocWidth = target.width;
        _prevDocHeight = target.height;
        _docPresetId = 'custom';
        _customWCtrl.text = '$_docWidth';
        _customHCtrl.text = '$_docHeight';
        _canvasBgMode = target.canvasBgMode;
        _canvasBgColor1 = target.canvasBgColor1;
        _layers
          ..clear()
          ..addAll(target.layers);
        if (target.selectedLayerId != null &&
            _layers.any((l) => l.id == target.selectedLayerId)) {
          _setSingleLayerSelection(target.selectedLayerId!);
        } else if (_layers.isNotEmpty) {
          _setSingleLayerSelection(_layers.last.id);
        } else {
          _selectedLayerId = null;
          _selectedLayerIds.clear();
        }
        _editingMask = false;
        _autoFitPending = true;
        _statusText =
            'PDF Page ${target.pdfPageNumber} (${targetIndex + 1} / ${_pdfPages.length})  •  ${_docWidth}×$_docHeight';
      });
      _invalidateArtworkCache(scheduleBake: true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fitCanvasToViewport();
      });
    } catch (e) {
      _setStatus('Failed to switch PDF page: $e');
    }
  }

  /// Leaves multi-page PDF mode while keeping the current page's layers on canvas.
  void _closePdfMode() {
    _snapshotActivePdfPage();
    _set(() {
      _pdfPages.clear();
      _activePdfSourcePath = null;
      _activePdfPageIndex = 0;
      _statusText = 'Closed multi-page PDF bar (current page kept on canvas).';
    });
  }

  /// Compact Multi-Page PDF Switcher Bar shown directly above the Canvas when a PDF is open.
  Widget _buildPdfPageSwitcherBar(StudioThemePalette th) {
    final total = _pdfPages.length;
    final curIdx = _activePdfPageIndex.clamp(0, math.max(0, total - 1)).toInt();
    final curPage = total > 0 ? _pdfPages[curIdx] : null;
    final pdfTitle = p.basename(_activePdfSourcePath ?? 'Document.pdf');

    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(
        color: Color(0xFF141B2D),
        border: Border(
          bottom: BorderSide(color: Color(0xFF2B354C), width: 1),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.picture_as_pdf_rounded,
            size: 14,
            color: Color(0xFFF87171),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              pdfTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10.8,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFF06B6D4).withAlpha(32),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: const Color(0xFF22D3EE).withAlpha(110),
              ),
            ),
            child: Text(
              '$_activePdfDpi DPI',
              style: const TextStyle(
                fontSize: 9.2,
                fontWeight: FontWeight.bold,
                color: Color(0xFF67E8F9),
              ),
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(
            onPressed: (_isBusy || curIdx <= 0)
                ? null
                : () => _switchToPdfPage(curIdx - 1),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              minimumSize: const Size(0, 24),
              side: const BorderSide(color: Colors.white24),
            ),
            icon: const Icon(Icons.chevron_left_rounded, size: 15),
            label: const Text('Prev', style: TextStyle(fontSize: 10)),
          ),
          const SizedBox(width: 6),
          Container(
            height: 24,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            decoration: BoxDecoration(
              color: const Color(0xFF0B1120),
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: Colors.white24),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                value: curIdx,
                isDense: true,
                dropdownColor: const Color(0xFF0F172A),
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
                items: [
                  for (int i = 0; i < total; i++)
                    DropdownMenuItem(
                      value: i,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Page ${_pdfPages[i].pdfPageNumber}  (${i + 1}/$total)',
                          ),
                          if (_pdfPages[i].hasUserEdits ||
                              (i == curIdx && _layers.length > 1)) ...[
                            const SizedBox(width: 5),
                            const Icon(
                              Icons.circle,
                              size: 6,
                              color: Color(0xFF22D3EE),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
                onChanged: _isBusy
                    ? null
                    : (v) {
                        if (v != null) _switchToPdfPage(v);
                      },
              ),
            ),
          ),
          const SizedBox(width: 6),
          OutlinedButton.icon(
            onPressed: (_isBusy || curIdx >= total - 1)
                ? null
                : () => _switchToPdfPage(curIdx + 1),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              minimumSize: const Size(0, 24),
              side: const BorderSide(color: Colors.white24),
            ),
            icon: const Icon(Icons.chevron_right_rounded, size: 15),
            label: const Text('Next', style: TextStyle(fontSize: 10)),
          ),
          const Spacer(),
          if (curPage != null)
            Text(
              '${curPage.width}×${curPage.height}',
              style: const TextStyle(fontSize: 9.5, color: Colors.white54),
            ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: _isBusy ? null : _exportDocumentToPdf,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              minimumSize: const Size(0, 24),
            ),
            icon: const Icon(Icons.save_alt_rounded, size: 13),
            label: Text(
              'Export PDF ($total ${total == 1 ? "Page" : "Pages"})',
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Close PDF Page Bar',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            onPressed: _isBusy ? null : _closePdfMode,
            icon: const Icon(Icons.close_rounded,
                size: 14, color: Colors.white60),
          ),
        ],
      ),
    );
  }

  /// Exports all open PDF pages, preserving editable text as vector content.
  Future<void> _exportDocumentToPdf() async {
    if (_isBusy) return;
    final bool isMulti = _pdfPages.isNotEmpty;

    final baseName = isMulti && _activePdfSourcePath != null
        ? '${p.basenameWithoutExtension(_activePdfSourcePath!)}_edited.pdf'
        : 'design_${DateTime.now().millisecondsSinceEpoch % 100000}.pdf';

    final savePath = await FilePicker.platform.saveFile(
      dialogTitle:
          isMulti ? 'Export Edited Multi-Page PDF' : 'Export Print-Ready PDF',
      fileName: baseName,
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (savePath == null) return;
    final outPath =
        savePath.toLowerCase().endsWith('.pdf') ? savePath : '$savePath.pdf';

    _set(() {
      _isBusy = true;
      _busyProgress = 0.08;
      _statusText = isMulti
          ? 'Exporting ${_pdfPages.length}-page editable PDF...'
          : 'Exporting editable PDF ($_docWidth×$_docHeight)...';
    });

    try {
      final pdfBytes = await _exportLayeredPdf(
        config: PsExportConfig(
          format: 'pdf',
          qualityPreset: 'maximum',
          qualityValue: 100,
          width: _docWidth,
          height: _docHeight,
          selectedLayerOnly: false,
          pdfExportAllPages: isMulti,
        ),
        selectedLayers: null,
      );
      await File(outPath).writeAsBytes(pdfBytes, flush: true);

      widget.onImageExported(outPath);
      _setStatus(
        'Exported ${isMulti ? _pdfPages.length : 1}-page editable PDF: ${p.basename(outPath)} (${(pdfBytes.length / 1024).toStringAsFixed(0)} KB)',
      );
    } catch (e) {
      _setStatus('PDF Export Error: $e');
    } finally {
      if (mounted) _set(() => _isBusy = false);
    }
  }

  /// Opens a file picker for `.pdf` and launches the Multi-Page Import PDF Dialog.
  Future<void> _importPdfForEditing() async {
    if (_isBusy) return;
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Open PDF File to Edit (.pdf)',
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    final pdfPath = res?.files.single.path;
    if (pdfPath == null || !File(pdfPath).existsSync()) return;
    await _importPdfFromPath(pdfPath);
  }

  /// Opens [PdfImportDialog] for [pdfPath], rasterizes all chosen pages cleanly onto
  /// opaque pure white at the selected DPI, and loads Page 1 with the Multi-Page Switcher!
  Future<void> _importPdfFromPath(String pdfPath) async {
    if (_isBusy || !File(pdfPath).existsSync()) return;

    final config = await showDialog<PdfImportConfig?>(
      context: context,
      builder: (_) => PdfImportDialog(pdfPath: pdfPath),
    );
    if (!mounted || config == null || config.selectedZeroBasedPages.isEmpty) {
      return;
    }

    _set(() {
      _isBusy = true;
      _busyProgress = 0.08;
      _statusText =
          'Rendering ${config.selectedZeroBasedPages.length} PDF page(s) at ${config.dpi} DPI...';
    });

    try {
      final renderDir = await Directory(
        p.join(
          Directory.systemTemp.path,
          'fsp_pdf_doc_${DateTime.now().microsecondsSinceEpoch}',
        ),
      ).create(recursive: true);

      final renderedPages = await WindowsPdfService.renderPages(
        pdfPath: config.pdfPath,
        zeroBasedPages: config.selectedZeroBasedPages,
        dpi: config.dpi,
        outputDir: renderDir.path,
        onProgress: (done, total, pageNum) {
          if (!mounted) return;
          _set(() {
            _busyProgress =
                (0.10 + (done / math.max(1, total)) * 0.78).clamp(0.10, 0.90).toDouble();
            _statusText =
                'Rendering PDF page $done / $total (Page #$pageNum @ ${config.dpi} DPI)...';
          });
        },
      );

      if (renderedPages.isEmpty) {
        throw Exception('No valid pages were rendered from "${p.basename(pdfPath)}".');
      }

      Map<int, PdfPageTextContent> extractedText = const {};
      String? extractionWarning;
      try {
        extractedText = await PdfTextImportService.extractPages(
          pdfPath: pdfPath,
          pageIndices: config.selectedZeroBasedPages,
        );
      } catch (error) {
        extractionWarning = error.toString();
      }
      for (final page in renderedPages) {
        final textContent = extractedText[page.zeroBasedIndex];
        if (textContent == null || textContent.lines.isEmpty) continue;
        try {
          final sourceBytes = await File(page.pngPath).readAsBytes();
          final textBounds = PdfTextImportService.scaleBoundsToRaster(
            content: textContent,
            rasterWidth: page.width,
            rasterHeight: page.height,
          );
          final cleanedBytes = await PdfTextImportService.maskTextFromRaster(
            pngBytes: sourceBytes,
            width: page.width,
            height: page.height,
            textBounds: textBounds,
          );
          final cleanedPath = p.join(
            renderDir.path,
            'page_${page.pageNumber}_background.png',
          );
          await File(cleanedPath).writeAsBytes(cleanedBytes, flush: true);
        } catch (error) {
          extractedText.remove(page.zeroBasedIndex);
          extractionWarning = error.toString();
        }
      }

      // Clean up any previous PDF temp folder
      final oldDir = _pdfTempRenderDir;
      _pdfTempRenderDir = renderDir.path;
      if (oldDir != null && oldDir != renderDir.path) {
        try {
          final d = Directory(oldDir);
          if (d.existsSync()) d.deleteSync(recursive: true);
        } catch (_) {}
      }

      // Build lightweight multi-page containers (lazy-decoded when user switches pages)
      final nextDocs = <_PsPdfPageDoc>[
        for (final rp in renderedPages)
          _PsPdfPageDoc(
            pdfPageNumber: rp.pageNumber,
            width: rp.width > 0 ? rp.width : 1654,
            height: rp.height > 0 ? rp.height : 2339,
            basePngPath: extractedText[rp.zeroBasedIndex]?.lines.isNotEmpty ==
                    true
                ? p.join(
                    renderDir.path,
                    'page_${rp.pageNumber}_background.png',
                  )
                : rp.pngPath,
            layers: const [],
            canvasBgMode: 'solid',
            canvasBgColor1: const Color(0xFFFFFFFF),
            isInitialized: false,
            extractedTextContent: extractedText[rp.zeroBasedIndex],
          ),
      ];

      // Decode Page 1 right now so the user sees a razor-crisp page immediately
      await _ensurePdfPageInitialized(nextDocs.first);
      if (!mounted) return;

      _pushUndo('Import PDF (${nextDocs.length} pages)');
      final first = nextDocs.first;
      _set(() {
        _pdfPages
          ..clear()
          ..addAll(nextDocs);
        _activePdfSourcePath = config.pdfPath;
        _activePdfDpi = config.dpi;
        _activePdfPageIndex = 0;

        _docWidth = first.width;
        _docHeight = first.height;
        _origDocWidth = first.width;
        _origDocHeight = first.height;
        _prevDocWidth = first.width;
        _prevDocHeight = first.height;
        _docPresetId = 'custom';
        _customWCtrl.text = '$_docWidth';
        _customHCtrl.text = '$_docHeight';
        _canvasBgMode = 'solid';
        _canvasBgColor1 = const Color(0xFFFFFFFF);
        _layers
          ..clear()
          ..addAll(first.layers);
        if (first.selectedLayerId != null) {
          _setSingleLayerSelection(first.selectedLayerId!);
        }
        _editingMask = false;
        _autoFitPending = true;
        _statusText =
            'Opened PDF "${p.basename(pdfPath)}" (${nextDocs.length} ${nextDocs.length == 1 ? "page" : "pages"} @ ${config.dpi} DPI) — Page ${first.pdfPageNumber} ready to edit!';
        if (extractionWarning != null) {
          _statusText =
              'Some PDF text could not be separated; affected pages were imported as raster layers.';
        } else if (nextDocs.any(
          (page) =>
              page.extractedTextContent != null &&
              page.extractedTextContent!.lines.isEmpty,
        )) {
          _statusText =
              'Opened PDF. Scanned/image-only pages were imported as raster layers.';
        }
      });
      _invalidateArtworkCache(scheduleBake: true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fitCanvasToViewport();
      });
    } catch (e) {
      _setStatus('PDF Import Error: $e');
    } finally {
      if (mounted) _set(() => _isBusy = false);
    }
  }

  /// Opens the QR Code Generator Dialog and adds a crisp scannable-style QR Code Layer!
  Future<void> _openQrCodeGeneratorDialog() async {
    final dataCtrl = TextEditingController(text: 'https://wa.me/923001234567');
    Color fgColor = Colors.black;
    Color bgColor = Colors.white;
    double qrSize = 360.0;

    final res = await showDialog<({String data, Color fg, Color bg, double sz})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: _proBgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: _proBorder),
          ),
          title: const Row(
            children: [
              Icon(Icons.qr_code_2_rounded, size: 18, color: _proAccentLight),
              SizedBox(width: 8),
              Text('QR Code Generator Layer',
                  style: TextStyle(fontSize: 13.5, color: _proText)),
            ],
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: dataCtrl,
                  autofocus: true,
                  style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'URL, WhatsApp Link, Phone or Text',
                    hintText: 'https://yourwebsite.com',
                    isDense: true,
                  ),
                  onSubmitted: (_) => Navigator.pop(
                    ctx,
                    (data: dataCtrl.text.trim(), fg: fgColor, bg: bgColor, sz: qrSize),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'QR Color',
                        color: fgColor,
                        onColorPicked: (c) => setDlg(() => fgColor = c),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Background',
                        color: bgColor,
                        onColorPicked: (c) => setDlg(() => bgColor = c),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _miniSlider('Size', qrSize, 120, 900,
                    (v) => setDlg(() => qrSize = v),
                    suffix: 'px', recordUndo: false),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel', style: TextStyle(color: _proTextMuted)),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(
                ctx,
                (data: dataCtrl.text.trim(), fg: fgColor, bg: bgColor, sz: qrSize),
              ),
              icon: const Icon(Icons.add_rounded, size: 15),
              label: const Text('Add QR Layer'),
            ),
          ],
        ),
      ),
    );
    dataCtrl.dispose();
    if (res == null || res.data.isEmpty || !mounted) return;

    final qrImg = await _PsQrMatrixGenerator.renderQrImage(
      data: res.data,
      sizePx: res.sz.round().clamp(160, 1024),
      fgColor: res.fg,
      bgColor: res.bg,
    );
    final bd = await qrImg.toByteData(format: ui.ImageByteFormat.png);
    if (bd == null || !mounted) return;
    final outPath = p.join(
      Directory.systemTemp.path,
      'ps_qr_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);

    _pushUndo('Add QR Code Layer');
    final layer = PsLayer(
      id: 'qr_${DateTime.now().microsecondsSinceEpoch}',
      name: 'QR: ${res.data.length > 18 ? "${res.data.substring(0, 17)}…" : res.data}',
      type: 'image',
      x: _docWidth - res.sz * 0.5 - 48,
      y: _docHeight - res.sz * 0.5 - 48,
      width: res.sz,
      height: res.sz,
      imagePath: outPath,
      originalImagePath: outPath,
      decodedImage: qrImg,
    );
    _set(() {
      _layers.add(layer);
      _setSingleLayerSelection(layer.id);
      _activeTool = PsTool.move;
      _statusText = 'Added QR Code Layer (${res.sz.round()}×${res.sz.round()}px)!';
    });
    _scheduleCanvasTick();
  }

  /// Quick searchable font picker for Brand Kit slots
  Future<({String name, String path})?> _pickFontForBrandKit(String roleLabel) async {
    final allFonts = _getAvailableSystemAndAppFonts();
    final searchCtrl = TextEditingController();
    String query = '';
    bool onlyUrdu = roleLabel.toLowerCase().contains('urdu');
    final chosen = await showDialog<({String name, String path})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final q = query.trim().toLowerCase();
          final filtered = allFonts.where((f) {
            if (onlyUrdu && !f.isUrdu) return false;
            if (q.isEmpty) return true;
            return f.name.toLowerCase().contains(q) ||
                p.basename(f.path).toLowerCase().contains(q);
          }).toList();
          return AlertDialog(
            backgroundColor: _proBgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: _proBorder),
            ),
            title: Row(
              children: [
                const Icon(Icons.font_download_rounded,
                    size: 17, color: Color(0xFF38BDF8)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Pick $roleLabel Font',
                      style: const TextStyle(fontSize: 13, color: _proText)),
                ),
                TextButton.icon(
                  onPressed: () async {
                    final r = await FilePicker.platform.pickFiles(
                      dialogTitle: 'Choose Custom Font (.ttf / .otf)',
                      type: FileType.custom,
                      allowedExtensions: ['ttf', 'otf'],
                    );
                    final pth = r?.files.single.path;
                    if (pth != null && File(pth).existsSync() && ctx.mounted) {
                      Navigator.pop(ctx, (
                        name: p.basenameWithoutExtension(pth).replaceAll('_', ' '),
                        path: pth,
                      ));
                    }
                  },
                  icon: const Icon(Icons.folder_open_rounded, size: 13),
                  label: const Text('+ .TTF/.OTF', style: TextStyle(fontSize: 10)),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              height: 360,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: searchCtrl,
                          autofocus: true,
                          style: const TextStyle(fontSize: 11, color: Colors.white),
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: 'Search system & app fonts...',
                            prefixIcon: Icon(Icons.search_rounded, size: 15),
                          ),
                          onChanged: (v) => setDlg(() => query = v),
                        ),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('Urdu', style: TextStyle(fontSize: 9.8)),
                        selected: onlyUrdu,
                        selectedColor: _proAccent,
                        onSelected: (v) => setDlg(() => onlyUrdu = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final f = filtered[i];
                        return InkWell(
                          onTap: () => Navigator.pop(ctx, (name: f.name, path: f.path)),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 3),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: _proBgCard,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(color: _proBorderSubtle),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(f.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 11, color: _proText)),
                                ),
                                if (f.isUrdu)
                                  const Text('URDU',
                                      style: TextStyle(
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF4ADE80))),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('Cancel', style: TextStyle(color: _proTextMuted)),
              ),
            ],
          );
        },
      ),
    );
    searchCtrl.dispose();
    return chosen;
  }

  /// Opens the Persistent Brand Kit Saver & 1-Click Apply Dialog (Colors + Logo + 4 Brand Fonts!)
  Future<void> _openBrandKitDialog() async {
    final nameCtrl = TextEditingController(text: _brandKit.brandName);
    Color primary = _brandKit.primaryColor;
    Color secondary = _brandKit.secondaryColor;
    Color accent = _brandKit.accentColor;
    String? logoPath = _brandKit.logoPath;
    String headFontName = _brandKit.headlineFontName;
    String? headFontPath = _brandKit.headlineFontPath;
    String subFontName = _brandKit.subheadingFontName;
    String? subFontPath = _brandKit.subheadingFontPath;
    String bodyFontName = _brandKit.bodyFontName;
    String? bodyFontPath = _brandKit.bodyFontPath;
    String accentFontName = _brandKit.accentFontName;
    String? accentFontPath = _brandKit.accentFontPath;

    _PsBrandKitData buildKit() => _PsBrandKitData(
          brandName:
              nameCtrl.text.trim().isEmpty ? 'My Brand' : nameCtrl.text.trim(),
          primaryColor: primary,
          secondaryColor: secondary,
          accentColor: accent,
          logoPath: logoPath,
          headlineFontName: headFontName,
          headlineFontPath: headFontPath,
          subheadingFontName: subFontName,
          subheadingFontPath: subFontPath,
          bodyFontName: bodyFontName,
          bodyFontPath: bodyFontPath,
          accentFontName: accentFontName,
          accentFontPath: accentFontPath,
        );

    final action = await showDialog<String?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          Widget fontSlot({
            required String role,
            required String currentName,
            required String? currentPath,
            required VoidCallback onPick,
            required String applyActionKey,
          }) {
            final hasFile =
                currentPath != null && File(currentPath).existsSync();
            return Container(
              margin: const EdgeInsets.only(bottom: 5),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: _proBgCard,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: _proBorderSubtle),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 82,
                    child: Text(
                      role,
                      style: const TextStyle(
                        fontSize: 9.8,
                        fontWeight: FontWeight.w600,
                        color: _proTextMuted,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      currentName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: hasFile ? _proText : _proTextDim,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  OutlinedButton(
                    onPressed: onPick,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 22),
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      side: const BorderSide(color: _proBorder),
                    ),
                    child: const Text('Pick',
                        style: TextStyle(fontSize: 9.2, color: _proText)),
                  ),
                  const SizedBox(width: 4),
                  ElevatedButton(
                    onPressed: hasFile
                        ? () {
                            _brandKit = buildKit();
                            _PsBrandKitStore.save(_brandKit);
                            Navigator.pop(ctx, applyActionKey);
                          }
                        : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _proAccent,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 22),
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                    ),
                    child: const Text('Use', style: TextStyle(fontSize: 9.2)),
                  ),
                ],
              ),
            );
          }

          return AlertDialog(
            backgroundColor: _proBgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: _proBorder),
            ),
            title: const Row(
              children: [
                Icon(Icons.palette_outlined, size: 18, color: Color(0xFFFACC15)),
                SizedBox(width: 8),
                Text('Brand Kit (Colors, Fonts & Logo)',
                    style: TextStyle(fontSize: 13.5, color: _proText)),
              ],
            ),
            content: SizedBox(
              width: 450,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      style:
                          const TextStyle(fontSize: 11.5, color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Brand / Business Name',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'BRAND COLORS',
                      style: TextStyle(
                          fontSize: 9.2,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: _proTextDim),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Expanded(
                          child: StudioColorSwatchButton(
                            label: 'Primary',
                            color: primary,
                            onColorPicked: (c) => setDlg(() => primary = c),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: StudioColorSwatchButton(
                            label: 'Secondary',
                            color: secondary,
                            onColorPicked: (c) => setDlg(() => secondary = c),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: StudioColorSwatchButton(
                            label: 'Accent',
                            color: accent,
                            onColorPicked: (c) => setDlg(() => accent = c),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'BRAND FONTS (HEADLINE • SUBHEADING • PARAGRAPH • URDU/ACCENT)',
                      style: TextStyle(
                          fontSize: 9.2,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: _proTextDim),
                    ),
                    const SizedBox(height: 5),
                    fontSlot(
                      role: 'Headline',
                      currentName: headFontName,
                      currentPath: headFontPath,
                      applyActionKey: 'use_font_headline',
                      onPick: () async {
                        final picked = await _pickFontForBrandKit('Headline');
                        if (picked != null) {
                          setDlg(() {
                            headFontName = picked.name;
                            headFontPath = picked.path;
                          });
                        }
                      },
                    ),
                    fontSlot(
                      role: 'Subheading',
                      currentName: subFontName,
                      currentPath: subFontPath,
                      applyActionKey: 'use_font_subheading',
                      onPick: () async {
                        final picked = await _pickFontForBrandKit('Subheading');
                        if (picked != null) {
                          setDlg(() {
                            subFontName = picked.name;
                            subFontPath = picked.path;
                          });
                        }
                      },
                    ),
                    fontSlot(
                      role: 'Body / Para',
                      currentName: bodyFontName,
                      currentPath: bodyFontPath,
                      applyActionKey: 'use_font_body',
                      onPick: () async {
                        final picked = await _pickFontForBrandKit('Body / Paragraph');
                        if (picked != null) {
                          setDlg(() {
                            bodyFontName = picked.name;
                            bodyFontPath = picked.path;
                          });
                        }
                      },
                    ),
                    fontSlot(
                      role: 'Urdu / Accent',
                      currentName: accentFontName,
                      currentPath: accentFontPath,
                      applyActionKey: 'use_font_accent',
                      onPick: () async {
                        final picked = await _pickFontForBrandKit('Urdu / Accent');
                        if (picked != null) {
                          setDlg(() {
                            accentFontName = picked.name;
                            accentFontPath = picked.path;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'BRAND LOGO',
                      style: TextStyle(
                          fontSize: 9.2,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: _proTextDim),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            logoPath != null && File(logoPath!).existsSync()
                                ? 'Logo: ${p.basename(logoPath!)}'
                                : 'No Brand Logo saved yet',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 10.5, color: _proTextMuted),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final r = await FilePicker.platform.pickFiles(
                              dialogTitle: 'Select Brand Logo (PNG)',
                              type: FileType.image,
                            );
                            if (r?.files.single.path != null) {
                              setDlg(() => logoPath = r!.files.single.path);
                            }
                          },
                          icon: const Icon(Icons.upload_file_rounded, size: 13),
                          label: const Text('Pick Logo',
                              style: TextStyle(fontSize: 10)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('Close',
                    style: TextStyle(color: _proTextMuted)),
              ),
              OutlinedButton(
                onPressed: () {
                  _brandKit = buildKit();
                  _PsBrandKitStore.save(_brandKit);
                  Navigator.pop(ctx, 'stamp_logo');
                },
                child:
                    const Text('Stamp Logo', style: TextStyle(fontSize: 10.5)),
              ),
              ElevatedButton(
                onPressed: () {
                  _brandKit = buildKit();
                  _PsBrandKitStore.save(_brandKit);
                  Navigator.pop(ctx, 'apply_colors');
                },
                child: const Text('Save & Apply Brand',
                    style: TextStyle(fontSize: 10.5)),
              ),
            ],
          );
        },
      ),
    );
    nameCtrl.dispose();
    if (!mounted || action == null) return;

    if (action == 'apply_colors') {
      _pushUndo('Apply Brand Kit');
      _set(() {
        _activeColor = _brandKit.primaryColor;
        _secondaryColor = _brandKit.secondaryColor;
        for (final l in _layers) {
          if (l.type == 'gradient') {
            l.gradColor1 = _brandKit.primaryColor;
            l.gradColor2 = _brandKit.secondaryColor;
          } else if (l.type == 'shape') {
            l.fillColor = _brandKit.accentColor;
            l.strokeColor = _brandKit.accentColor;
          } else if (l.type == 'text' && l.textHasBg) {
            l.textBgColor = _brandKit.accentColor;
          }
        }
        _statusText = 'Applied "${_brandKit.brandName}" Brand Kit to Canvas!';
      });
      _scheduleCanvasTick();
    } else if (action == 'stamp_logo') {
      if (_brandKit.logoPath != null && File(_brandKit.logoPath!).existsSync()) {
        await _importImageFileAsLayer(_brandKit.logoPath!);
        final top = _selectedLayer;
        if (top != null) {
          _set(() {
            top.name = '${_brandKit.brandName} Logo';
            final targetLogoW = (_docWidth * 0.18).clamp(90.0, 420.0);
            top.scale = (targetLogoW / math.max(1.0, top.width)).clamp(0.08, 3.0);
            top.x = _docWidth * 0.88;
            top.y = _docHeight * 0.14;
          });
          _scheduleCanvasTick();
        }
      } else {
        _setStatus('Pick a Brand Logo PNG first inside Brand Kit.');
      }
    } else if (action.startsWith('use_font_')) {
      final ({String name, String? path, double size, String sample}) spec =
          switch (action) {
        'use_font_headline' => (
            name: _brandKit.headlineFontName,
            path: _brandKit.headlineFontPath,
            size: 108.0,
            sample: _brandKit.brandName.toUpperCase(),
          ),
        'use_font_subheading' => (
            name: _brandKit.subheadingFontName,
            path: _brandKit.subheadingFontPath,
            size: 64.0,
            sample: 'SUBHEADING TEXT',
          ),
        'use_font_body' => (
            name: _brandKit.bodyFontName,
            path: _brandKit.bodyFontPath,
            size: 38.0,
            sample: 'Brand paragraph body copy text here.',
          ),
        _ => (
            name: _brandKit.accentFontName,
            path: _brandKit.accentFontPath,
            size: 74.0,
            sample: _brandKit.brandName,
          ),
      };
      if (spec.path != null && File(spec.path!).existsSync()) {
        PsLayer? selTxt =
            _selectedLayer?.type == 'text' ? _selectedLayer : null;
        if (selTxt == null) {
          _addTextLayerAt(
            Offset(_docWidth * 0.5, _docHeight * 0.5),
            initialText: spec.sample,
            openInlineOnCanvas: false,
          );
          selTxt = _selectedLayer;
          if (selTxt != null) {
            _set(() => selTxt!.fontSize = spec.size);
          }
        }
        await _applyFontToActiveText(
          displayName: spec.name,
          fontPath: spec.path!,
          targetLayer: selTxt,
        );
      }
    }
  }

  Widget _buildTopBar(StudioThemePalette th) {
    Widget barChip({
      required Widget child,
      VoidCallback? onTap,
      bool active = false,
      bool danger = false,
      String? tip,
    }) {
      final w = InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: danger
                ? _proDanger.withAlpha(38)
                : (active ? _proAccent.withAlpha(42) : _proBgControl),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: danger
                  ? _proDanger.withAlpha(140)
                  : (active ? _proAccent : _proBorder),
            ),
          ),
          child: Center(widthFactor: 1.0, child: child),
        ),
      );
      return tip == null ? w : Tooltip(message: tip, child: w);
    }

    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(
        color: _proBgHeader,
        border: Border(bottom: BorderSide(color: _proBorder)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
          // Clean Subtle Brand Mark (No loud neon gradient)
          Container(
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: _proBgCard,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: _proBorder),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.layers_rounded, size: 13.5, color: _proAccentLight),
                SizedBox(width: 5),
                Text(
                  'Image Studio',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    color: _proText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),

          // Open Image
          barChip(
            onTap: _isBusy ? null : _pickAndImportImage,
            tip: 'Open Image from Computer (${_sc('edit_open_image')})',
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add_photo_alternate_outlined,
                    size: 14, color: _proText),
                SizedBox(width: 5),
                Text('Open', style: TextStyle(fontSize: 10.5, color: _proText)),
              ],
            ),
          ),
          const SizedBox(width: 4),
          // Open Photoshop .PSD / .PSB File
          barChip(
            onTap: _isBusy ? null : _pickAndOpenPsdFile,
            tip: 'Open Adobe Photoshop Template (.psd / .psb) with Editable Layers',
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.layers_rounded,
                    size: 13.5, color: _proAccentLight),
                SizedBox(width: 4),
                Text('PSD', style: TextStyle(fontSize: 10.2, fontWeight: FontWeight.w600, color: _proText)),
              ],
            ),
          ),
          const SizedBox(width: 4),
          // Free Stock Photos / Free PNGs / Icons Quick Button
          barChip(
            active: _showPropsPanel && _rightPanelTab == 6,
            onTap: () => _set(() {
              _rightPanelTab = 6;
              _showPropsPanel = true;
            }),
            tip: 'Search Free Stock Photos, Transparent PNGs & 200k+ Icons',
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.image_search_rounded,
                    size: 13.5, color: _proAccentLight),
                SizedBox(width: 4),
                Text('Stock', style: TextStyle(fontSize: 10.2, color: _proText)),
              ],
            ),
          ),
          const SizedBox(width: 4),
          // Save / Load / Auto-Save Recovery Editable .fspimg Project Menu
          PopupMenuButton<String>(
            tooltip: _lastAutosaveAt != null
                ? 'Editable Project (.fspimg) • Auto-Saves every 60s (Last: ${_lastAutosaveAt!.hour.toString().padLeft(2, '0')}:${_lastAutosaveAt!.minute.toString().padLeft(2, '0')})'
                : 'Save, Open or Recover Editable Layered Project (.fspimg) • Auto-Saves every 60s',
            color: _proBgPanel,
            onSelected: (v) {
              if (v == 'save') _saveEditableProject();
              if (v == 'save_as') _saveEditableProject(forceSaveAs: true);
              if (v == 'load') _loadEditableProject();
              if (v == 'open_psd') _pickAndOpenPsdFile();
              if (v == 'autosave_now') _runBackgroundImageAutosave(manualTrigger: true);
              if (v == 'recover_versions') _showImageAutosaveVersionsDialog();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'save',
                height: 30,
                child: Row(
                  children: [
                    const Icon(Icons.save_outlined,
                        size: 14, color: _proAccentLight),
                    const SizedBox(width: 7),
                    Text('Save Project (.fspimg)  ${_sc('proj_save')}',
                        style: const TextStyle(fontSize: 11, color: _proText)),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'save_as',
                height: 30,
                child: Row(
                  children: [
                    Icon(Icons.save_as_outlined,
                        size: 14, color: _proTextMuted),
                    SizedBox(width: 7),
                    Text('Save Project As...',
                        style: TextStyle(fontSize: 11, color: _proText)),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'load',
                height: 30,
                child: Row(
                  children: [
                    Icon(Icons.folder_open_rounded,
                        size: 14, color: _proTextMuted),
                    SizedBox(width: 7),
                    Text('Open Project (.fspimg)...',
                        style: TextStyle(fontSize: 11, color: _proText)),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'open_psd',
                height: 30,
                child: Row(
                  children: [
                    Icon(Icons.layers_rounded,
                        size: 14, color: _proAccentLight),
                    SizedBox(width: 7),
                    Text('Open Photoshop (.psd / .psb)...',
                        style: TextStyle(fontSize: 11, color: _proText)),
                  ],
                ),
              ),
              const PopupMenuDivider(height: 6),
              const PopupMenuItem(
                value: 'autosave_now',
                height: 30,
                child: Row(
                  children: [
                    Icon(Icons.backup_outlined,
                        size: 14, color: Color(0xFF4ADE80)),
                    SizedBox(width: 7),
                    Text('Auto-Save Backup Now (Every 60s)',
                        style: TextStyle(fontSize: 11, color: _proText)),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'recover_versions',
                height: 30,
                child: Row(
                  children: [
                    Icon(Icons.history_rounded,
                        size: 14, color: Color(0xFFFBBF24)),
                    SizedBox(width: 7),
                    Text('Restore Auto-Save Version...',
                        style: TextStyle(fontSize: 11, color: _proText)),
                  ],
                ),
              ),
            ],
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 7),
              decoration: BoxDecoration(
                color: _proBgControl,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: _hasUnsavedChanges && _hasEditableCanvasContent
                      ? const Color(0xFFFBBF24).withAlpha(140)
                      : _proBorder,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _isAutosaving
                        ? Icons.sync_rounded
                        : Icons.save_outlined,
                    size: 13,
                    color: _isAutosaving
                        ? const Color(0xFF4ADE80)
                        : _proTextMuted,
                  ),
                  const SizedBox(width: 4),
                  SizedBox(
                    width: 44,
                    child: Text(
                      _isAutosaving ? 'Saving...' : 'Project',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.fade,
                      style: const TextStyle(fontSize: 10.2, color: _proText),
                    ),
                  ),
                  const SizedBox(width: 4),
                  SizedBox(
                    width: 6,
                    height: 6,
                    child: (_hasUnsavedChanges &&
                            _hasEditableCanvasContent &&
                            !_isAutosaving)
                        ? const DecoratedBox(
                            decoration: BoxDecoration(
                              color: Color(0xFFFBBF24),
                              shape: BoxShape.circle,
                            ),
                          )
                        : null,
                  ),
                  const Icon(Icons.arrow_drop_down_rounded,
                      size: 14, color: _proTextMuted),
                ],
              ),
            ),
          ),
          if (_hasImageAutosaveRecovery) ...[
            const SizedBox(width: 4),
            barChip(
              onTap: _promptRecoverUnsavedImageSession,
              active: true,
              tip: 'Recover auto-saved Image Studio layers from last session',
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.restore_rounded,
                      size: 13, color: Color(0xFFFBBF24)),
                  SizedBox(width: 4),
                  Text('Recover',
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Colors.white)),
                ],
              ),
            ),
          ],

          // Project Images Picker
          if (widget.projectImagePaths.isNotEmpty) ...[
            const SizedBox(width: 5),
            PopupMenuButton<String>(
              tooltip: 'Load image from Video Project Resources',
              color: _proBgPanel,
              onSelected: (pth) => _importImageFileAsLayer(pth,
                  matchCanvasIfEmpty: _layers.isEmpty),
              itemBuilder: (_) => [
                for (final pth in widget.projectImagePaths)
                  PopupMenuItem(
                    value: pth,
                    height: 30,
                    child: Text(
                      p.basename(pth),
                      style: const TextStyle(fontSize: 11, color: _proText),
                    ),
                  ),
              ],
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: _proBgControl,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: _proBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.folder_outlined,
                        size: 13, color: _proTextMuted),
                    const SizedBox(width: 4),
                    Text(
                      'Project (${widget.projectImagePaths.length})',
                      style: const TextStyle(fontSize: 10.5, color: _proText),
                    ),
                    const Icon(Icons.arrow_drop_down_rounded,
                        size: 15, color: _proTextMuted),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(width: 6),
          // Document Size Preset
          PopupMenuButton<String>(
            tooltip: 'Canvas Size Preset',
            color: _proBgPanel,
            onSelected: (id) {
              final pr = _docPresets.firstWhere((e) => e.id == id);
              if (id != 'custom') {
                _applyCanvasSize(pr.w, pr.h, presetId: id);
              } else {
                _set(() {
                  _rightPanelTab = 0;
                  _showPropsPanel = true;
                });
              }
            },
            itemBuilder: (_) => [
              for (final pr in _docPresets)
                PopupMenuItem(
                  value: pr.id,
                  height: 30,
                  child: Text(pr.label,
                      style: const TextStyle(fontSize: 11, color: _proText)),
                ),
            ],
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: _proBgControl,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: _proBorder),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.aspect_ratio_rounded,
                      size: 13, color: _proTextMuted),
                  const SizedBox(width: 5),
                  Text(
                    '$_docWidth×$_docHeight',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'Consolas',
                      color: _proText,
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(width: 8),
          Container(width: 1, height: 18, color: _proBorder),
          const SizedBox(width: 6),

          // Undo / Redo / History
          IconButton(
            tooltip: 'Undo (${_sc('edit_undo')})',
            visualDensity: VisualDensity.compact,
            onPressed: _undoStack.isEmpty ? null : _undo,
            icon: Icon(Icons.undo_rounded,
                size: 15.5,
                color: _undoStack.isEmpty ? _proTextDim : _proText),
          ),
          IconButton(
            tooltip: 'Redo (${_sc('edit_redo')})',
            visualDensity: VisualDensity.compact,
            onPressed: _redoStack.isEmpty ? null : _redo,
            icon: Icon(Icons.redo_rounded,
                size: 15.5,
                color: _redoStack.isEmpty ? _proTextDim : _proText),
          ),
          barChip(
            onTap: _showHistoryPanelDialog,
            tip: 'Open 100-Step Visual History',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.history_rounded,
                    size: 13, color: _proTextMuted),
                const SizedBox(width: 4),
                SizedBox(
                  width: 22,
                  child: Text(
                    '${_undoStack.length}',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    softWrap: false,
                    style: const TextStyle(
                        fontSize: 10, fontFamily: 'Consolas', color: _proText),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: 6),
          Container(width: 1, height: 18, color: _proBorder),
          const SizedBox(width: 4),

          // Zoom Group
          IconButton(
            tooltip: 'Zoom Out',
            visualDensity: VisualDensity.compact,
            onPressed: () =>
                _set(() => _zoom = (_zoom * 0.85).clamp(0.10, 5.0)),
            icon: const Icon(Icons.remove_rounded, size: 15, color: _proTextMuted),
          ),
          InkWell(
            onTap: _fitCanvasToViewport,
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
              child: SizedBox(
                width: 36,
                child: Text(
                  '${(_zoom * 100).round()}%',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontFamily: 'Consolas',
                    color: _proText,
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Zoom In',
            visualDensity: VisualDensity.compact,
            onPressed: () =>
                _set(() => _zoom = (_zoom * 1.18).clamp(0.10, 5.0)),
            icon: const Icon(Icons.add_rounded, size: 15, color: _proTextMuted),
          ),

          const SizedBox(width: 4),
          // Utility Toggles (Grid, Split Compare, Actions, AI Bar)
          barChip(
            onTap: () => _set(() => _showCheckerboard = !_showCheckerboard),
            active: _showCheckerboard,
            tip: 'Toggle Transparent Grid',
            child: const Icon(Icons.grid_on_rounded, size: 13.5, color: _proText),
          ),
          const SizedBox(width: 4),
          barChip(
            onTap: () async {
              if (_splitCompareActive) {
                _set(() {
                  _splitCompareActive = false;
                  _isDraggingSplitDivider = false;
                });
                return;
              }
              if (_beforeCompareImage == null) {
                await _captureBeforeCompareSnapshot(uneditedOriginal: true);
              }
              if (mounted) {
                _splitCompareFracNotifier.value = 0.50;
                _set(() => _splitCompareActive = true);
              }
            },
            active: _splitCompareActive,
            tip: 'Before / After Split Compare (Manual Toggle)',
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.compare_rounded, size: 13, color: _proText),
                SizedBox(width: 4),
                Text('Split', style: TextStyle(fontSize: 10, color: _proText)),
              ],
            ),
          ),
          const SizedBox(width: 4),
          barChip(
            onTap: _isRecordingAction
                ? _stopAndSaveRecordedAction
                : _showActionsStudioDialog,
            danger: _isRecordingAction,
            tip: _isRecordingAction
                ? 'Stop & Save Recorded Action'
                : 'Photoshop Actions & F1–F12 Hotkeys',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _isRecordingAction
                      ? Icons.stop_circle_rounded
                      : Icons.bolt_rounded,
                  size: 13,
                  color: _isRecordingAction ? _proDanger : _proTextMuted,
                ),
                const SizedBox(width: 3),
                Text(
                  _isRecordingAction
                      ? 'Stop (${_recordingSteps.length})'
                      : 'Actions',
                  style: const TextStyle(fontSize: 10, color: _proText),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          barChip(
            onTap: _showKeyboardShortcutsDialog,
            tip: 'View & Customize All Keyboard Shortcuts',
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.keyboard_outlined, size: 13.5, color: _proTextMuted),
                SizedBox(width: 4),
                Text('Shortcuts', style: TextStyle(fontSize: 10, color: _proText)),
              ],
            ),
          ),
                ],
              ),
            ),
          ),

          const SizedBox(width: 8),

          // Live Editable .fspimg Timeline Sync Indicator (if linked to a Timeline PNG!)
          if (_linkedTimelinePngPath != null) ...[
            barChip(
              onTap: _isBusy ? null : () => _saveEditableProject(),
              active: true,
              tip:
                  'Live Linked to Video Timeline (${p.basename(_linkedTimelinePngPath!)}) — Click or press Ctrl+Shift+S to live-update Timeline!',
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.link_rounded, size: 13.5, color: Color(0xFF4ADE80)),
                  SizedBox(width: 4),
                  Text(
                    'Live Sync ✓',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF4ADE80),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 5),
          ],

          // Send to Timeline + Video Editor Deep-Link Workflows Menu (Live .fspimg, 2.5D Parallax, Freeze-Frame Callout!)
          barChip(
            onTap: _isBusy
                ? null
                : () async {
                    final out = await _exportDocument(sendToTimeline: true);
                    if (out != null && mounted) widget.onClose();
                  },
            tip: 'Render & Send Directly to Video Timeline',
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.send_rounded, size: 13, color: _proAccentLight),
                SizedBox(width: 5),
                Text(
                  'To Timeline',
                  style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: _proText),
                ),
              ],
            ),
          ),
          const SizedBox(width: 3),
          PopupMenuButton<String>(
            enabled: !_isBusy,
            tooltip: 'Video Timeline Pro Workflows (Live .fspimg Link • 2.5D Parallax • Freeze-Frame Callout)',
            color: _proBgPanel,
            onSelected: (cmd) async {
              switch (cmd) {
                case 'live_fspimg':
                  await _sendLiveEditableGraphicToTimeline();
                  break;
                case 'parallax_25d':
                  await _exportAndSend25DParallaxToTimeline();
                  break;
                case 'freeze_callout':
                  await _runOneClickFreezeFrameCalloutKit();
                  break;
                case 'flat_overlay':
                  final out = await _exportDocument(sendToTimeline: true);
                  if (out != null && mounted) widget.onClose();
                  break;
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem<String>(
                value: 'live_fspimg',
                height: 36,
                child: Row(
                  children: [
                    Icon(Icons.link_rounded, size: 15, color: Color(0xFF4ADE80)),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Send Live Editable Graphic (.fspimg Sidecar Link)',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: _proText),
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'parallax_25d',
                height: 36,
                child: Row(
                  children: [
                    Icon(Icons.view_in_ar_rounded,
                        size: 15, color: Color(0xFF22D3EE)),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Send 2.5D Parallax Scene (3D Camera Motion / 3 Tracks)',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: _proText),
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'freeze_callout',
                height: 36,
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome_motion_rounded,
                        size: 15, color: Color(0xFFFACC15)),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '1-Click Freeze-Frame Callout / Thumbnail Pop Kit',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: _proText),
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuDivider(height: 6),
              PopupMenuItem<String>(
                value: 'flat_overlay',
                height: 32,
                child: Row(
                  children: [
                    Icon(Icons.send_rounded, size: 14, color: _proAccentLight),
                    SizedBox(width: 8),
                    Text('Quick Send Flat PNG Overlay & Close',
                        style: TextStyle(fontSize: 11, color: _proTextMuted)),
                  ],
                ),
              ),
            ],
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: _proBgControl,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: _proBorder),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.movie_filter_rounded,
                      size: 13.5, color: Color(0xFF22D3EE)),
                  Icon(Icons.arrow_drop_down_rounded,
                      size: 15, color: _proTextMuted),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),

          // Primary Export Button -> Opens Pro Export Dialog (PNG/JPG/WEBP/GIF/MPG/BMP + Quality + Size + Layer!)
          SizedBox(
            height: 28,
            child: ElevatedButton.icon(
              onPressed: _isBusy ? null : () => _openProExportDialogAndSave(),
              style: ElevatedButton.styleFrom(
                backgroundColor: _proAccent,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              icon: const Icon(Icons.save_alt_rounded, size: 13.5),
              label: const Text(
                'Export...',
                style: TextStyle(
                    fontSize: 10.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(width: 6),

          // Close back to Timeline (Protected by Unsaved Changes Prompt!)
          barChip(
            onTap: _handleStudioCloseButton,
            tip: 'Close Image Studio (Prompts to Save if Unsaved)',
            child: const Icon(Icons.close_rounded, size: 15, color: _proTextMuted),
          ),
        ],
      ),
    );
  }

  /// Returns metadata catalog for all 26 primary Left Toolbar slots
  Map<PsTool, ({PsTool tool, IconData icon, String tip, String key})>
      _leftToolbarCatalog() {
    final entries = <({PsTool tool, IconData icon, String tip, String key})>[
      (tool: PsTool.move, icon: Icons.open_with_rounded, tip: 'Move / Transform', key: _sc('tool_move')),
      (tool: PsTool.marquee, icon: Icons.select_all_rounded, tip: 'Marquee Selection', key: _sc('tool_marquee')),
      (tool: PsTool.lasso, icon: Icons.draw_outlined, tip: 'Lasso Freehand Selection', key: _sc('tool_lasso')),
      (tool: PsTool.magicWand, icon: Icons.auto_fix_high_outlined, tip: 'Magic Wand Selection', key: _sc('tool_magic_wand')),
      (tool: PsTool.crop, icon: Icons.crop_rounded, tip: 'Crop Tool', key: _sc('tool_crop')),
      (tool: PsTool.frame, icon: Icons.crop_free_rounded, tip: 'Frame / Photo Placeholder', key: _sc('tool_frame')),
      (tool: PsTool.eyedropper, icon: Icons.colorize_rounded, tip: 'Eyedropper Color Picker', key: _sc('tool_eyedropper')),
      (tool: PsTool.measure, icon: Icons.architecture_rounded, tip: 'Ruler / Measure & Straighten', key: _sc('tool_measure')),
      (tool: PsTool.spotHealing, icon: Icons.healing_rounded, tip: 'Spot Healing & Patch Tools', key: _sc('tool_spot_healing')),
      (tool: PsTool.removeTool, icon: Icons.auto_fix_high_rounded, tip: 'Remove Tool (Photoshop Object & Watermark Remover)', key: _sc('tool_remove')),
      (tool: PsTool.brush, icon: Icons.brush_rounded, tip: 'Brush / Mask Brush', key: _sc('tool_brush')),
      (tool: PsTool.cloneStamp, icon: Icons.approval_outlined, tip: 'Clone Stamp (Alt+Click Source)', key: _sc('tool_clone_stamp')),
      (tool: PsTool.eraser, icon: Icons.auto_fix_normal_rounded, tip: 'Eraser / Mask Erase', key: _sc('tool_eraser')),
      (tool: PsTool.gradient, icon: Icons.gradient_rounded, tip: 'Gradient Tool', key: _sc('tool_gradient')),
      (tool: PsTool.paintBucket, icon: Icons.format_color_fill_rounded, tip: 'Paint Bucket Flood Fill', key: _sc('tool_paint_bucket')),
      (tool: PsTool.blurBrush, icon: Icons.blur_on_rounded, tip: 'Blur / Sharpen Brush', key: _sc('tool_blur_brush')),
      (tool: PsTool.smudge, icon: Icons.fingerprint_rounded, tip: 'Smudge Blend Brush', key: _sc('tool_smudge')),
      (tool: PsTool.liquify, icon: Icons.waves_rounded, tip: 'Liquify / Warp Brush', key: _sc('tool_liquify')),
      (tool: PsTool.dodge, icon: Icons.wb_sunny_outlined, tip: 'Dodge Tool (Brighten)', key: _sc('tool_dodge')),
      (tool: PsTool.burn, icon: Icons.dark_mode_outlined, tip: 'Burn Tool (Darken)', key: _sc('tool_burn')),
      (tool: PsTool.sponge, icon: Icons.invert_colors_rounded, tip: 'Sponge (Color Pop / B&W)', key: _sc('tool_sponge')),
      (tool: PsTool.pen, icon: Icons.edit_rounded, tip: 'Pen & Curvature Tool', key: _sc('tool_pen')),
      (tool: PsTool.pathSelect, icon: Icons.near_me_rounded, tip: 'Path & Direct Selection Tool', key: _sc('tool_path_select')),
      (tool: PsTool.text, icon: Icons.title_rounded, tip: 'Horizontal & Vertical Type', key: _sc('tool_text')),
      (tool: PsTool.shape, icon: Icons.category_rounded, tip: 'Shapes & Custom Shapes (38+)', key: _sc('tool_shape')),
      (tool: PsTool.hand, icon: Icons.pan_tool_rounded, tip: 'Hand / Pan Tool', key: _sc('tool_hand')),
      (tool: PsTool.zoom, icon: Icons.search_rounded, tip: 'Zoom Tool (Click=In, Shift+Click=Out)', key: _sc('tool_zoom')),
    ];
    return {for (final e in entries) e.tool: e};
  }

  /// Moves [dragged] tool to the exact slot of [target] in the Left Toolbar & saves persistently!
  void _reorderToolbarTool(PsTool dragged, PsTool target) {
    if (dragged == target) return;
    final list = _toolbarOrder.isEmpty
        ? List<PsTool>.from(_PsToolbarOrderStore.defaultOrder)
        : List<PsTool>.from(_toolbarOrder);
    final oldIdx = list.indexOf(dragged);
    final newIdx = list.indexOf(target);
    if (oldIdx == -1 || newIdx == -1) return;
    _set(() {
      final item = list.removeAt(oldIdx);
      list.insert(newIdx, item);
      _toolbarOrder = list;
      _draggingToolbarTool = null;
      _hoverToolbarDropTool = null;
      _statusText = 'Moved tool in Toolbar (Saved automatically!)';
    });
    _PsToolbarOrderStore.save(_toolbarOrder);
  }

  /// Dedicated Photoshop-Style "Edit Toolbar..." Dialog (Move Up/Down, Swap Left↔Right, Drag Reorder, Flyouts→Right Col, Reset!)
  Future<void> _openEditToolbarDialog() async {
    final catalog = _leftToolbarCatalog();
    List<PsTool> working = _toolbarOrder.isEmpty
        ? List<PsTool>.from(_PsToolbarOrderStore.defaultOrder)
        : List<PsTool>.from(_toolbarOrder);

    final saved = await showDialog<List<PsTool>?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          void moveBy(int index, int delta) {
            if (working.isEmpty) return;
            final next = (index + delta).clamp(0, working.length - 1);
            if (next == index) return;
            setDlg(() {
              final item = working.removeAt(index);
              working.insert(next, item);
            });
          }

          void swapLeftRight(int index) {
            final pairIdx = index.isEven ? index + 1 : index - 1;
            if (pairIdx < 0 || pairIdx >= working.length) return;
            setDlg(() {
              final tmp = working[index];
              working[index] = working[pairIdx];
              working[pairIdx] = tmp;
            });
          }

          return AlertDialog(
            backgroundColor: _proBgPanel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: _proBorder),
            ),
            title: Row(
              children: [
                const Icon(Icons.tune_rounded, size: 18, color: _proAccentLight),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Edit Toolbar — Customize Tool Positions',
                    style: TextStyle(fontSize: 13.5, color: _proText),
                  ),
                ),
                Tooltip(
                  message: 'Move all dropdown/flyout tools to Right Column so menus open cleanly',
                  child: OutlinedButton.icon(
                    onPressed: () => setDlg(() {
                      working =
                          _PsToolbarOrderStore.arrangeFlyoutsInRightColumn(working);
                    }),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 26),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      side: const BorderSide(color: _proBorder),
                    ),
                    icon: const Icon(Icons.align_horizontal_right_rounded,
                        size: 13, color: _proAccentLight),
                    label: const Text('Flyouts → Right',
                        style: TextStyle(fontSize: 9.8, color: _proText)),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(
                  onPressed: () => setDlg(() {
                    working = List<PsTool>.from(_PsToolbarOrderStore.defaultOrder);
                  }),
                  child: const Text('Reset Default',
                      style: TextStyle(fontSize: 10.2, color: _proTextMuted)),
                ),
              ],
            ),
            content: SizedBox(
              width: 520,
              height: 450,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Drag any tool row (or use ▲ ▼ ⇄ buttons) to place your favorite tools at the top, left, or right column. Tip: You can also drag icons directly on the Left Toolbar!',
                    style: TextStyle(fontSize: 10.0, color: _proTextMuted, height: 1.3),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      itemCount: working.length,
                      onReorder: (oldIndex, newIndex) {
                        setDlg(() {
                          if (newIndex > oldIndex) newIndex -= 1;
                          final item = working.removeAt(oldIndex);
                          working.insert(newIndex, item);
                        });
                      },
                      itemBuilder: (_, idx) {
                        final tool = working[idx];
                        final meta = catalog[tool];
                        final isFlyout = _PsToolbarOrderStore.flyoutTools.contains(tool);
                        final colLabel = idx.isEven ? 'LEFT' : 'RIGHT';
                        return Container(
                          key: ValueKey('edit_tb_${tool.name}'),
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: _proBgCard,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: isFlyout
                                  ? _proAccent.withAlpha(110)
                                  : _proBorderSubtle,
                            ),
                          ),
                          child: Row(
                            children: [
                              ReorderableDragStartListener(
                                index: idx,
                                child: const Padding(
                                  padding: EdgeInsets.only(right: 6),
                                  child: Icon(Icons.drag_indicator_rounded,
                                      size: 16, color: _proTextDim),
                                ),
                              ),
                              Icon(meta?.icon ?? Icons.build_rounded,
                                  size: 16, color: _proText),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        meta?.tip ?? tool.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: _proText,
                                        ),
                                      ),
                                    ),
                                    if (isFlyout) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 4, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: _proAccent.withAlpha(42),
                                          borderRadius:
                                              BorderRadius.circular(3),
                                        ),
                                        child: const Text(
                                          'DROPDOWN ▾',
                                          style: TextStyle(
                                            fontSize: 7.8,
                                            fontWeight: FontWeight.w700,
                                            color: _proAccentLight,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              Container(
                                width: 38,
                                alignment: Alignment.center,
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                decoration: BoxDecoration(
                                  color: _proBgControl,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                                child: Text(
                                  colLabel,
                                  style: TextStyle(
                                    fontSize: 8.2,
                                    fontWeight: FontWeight.w700,
                                    color: idx.isOdd
                                        ? const Color(0xFF34D399)
                                        : _proTextMuted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Tooltip(
                                message: 'Swap Left ↔ Right Column',
                                child: InkWell(
                                  onTap: () => swapLeftRight(idx),
                                  borderRadius: BorderRadius.circular(4),
                                  child: const Padding(
                                    padding: EdgeInsets.all(3),
                                    child: Icon(Icons.swap_horiz_rounded,
                                        size: 15, color: _proAccentLight),
                                  ),
                                ),
                              ),
                              Tooltip(
                                message: 'Move Up',
                                child: InkWell(
                                  onTap: idx == 0 ? null : () => moveBy(idx, -2),
                                  borderRadius: BorderRadius.circular(4),
                                  child: Padding(
                                    padding: const EdgeInsets.all(3),
                                    child: Icon(Icons.keyboard_arrow_up_rounded,
                                        size: 16,
                                        color: idx == 0
                                            ? _proTextDim.withAlpha(80)
                                            : _proText),
                                  ),
                                ),
                              ),
                              Tooltip(
                                message: 'Move Down',
                                child: InkWell(
                                  onTap: idx >= working.length - 1
                                      ? null
                                      : () => moveBy(idx, 2),
                                  borderRadius: BorderRadius.circular(4),
                                  child: Padding(
                                    padding: const EdgeInsets.all(3),
                                    child: Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 16,
                                        color: idx >= working.length - 1
                                            ? _proTextDim.withAlpha(80)
                                            : _proText),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, null),
                child: const Text('Cancel',
                    style: TextStyle(color: _proTextMuted)),
              ),
              ElevatedButton.icon(
                onPressed: () => Navigator.pop(ctx, working),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.check_rounded, size: 14),
                label: const Text('Save Toolbar Layout'),
              ),
            ],
          );
        },
      ),
    );

    if (saved != null && mounted) {
      _set(() {
        _toolbarOrder = saved;
        _statusText = 'Custom Toolbar order saved!';
      });
      _PsToolbarOrderStore.save(_toolbarOrder);
    }
  }

  Widget _buildLeftPhotoshopToolbar(StudioThemePalette th) {
    final catalog = _leftToolbarCatalog();
    final orderedIds = _toolbarOrder.isEmpty
        ? _PsToolbarOrderStore.defaultOrder
        : _toolbarOrder;
    final tools = <({PsTool tool, IconData icon, String tip, String key})>[
      for (final id in orderedIds)
        if (catalog.containsKey(id)) catalog[id]!,
    ];

    Widget buildToolButton(({PsTool tool, IconData icon, String tip, String key}) t) {
      final isMarqueeGroup = t.tool == PsTool.marquee;
      final isHealingGroup = t.tool == PsTool.spotHealing;
      final isPenGroup = t.tool == PsTool.pen;
      final isPathSelGroup = t.tool == PsTool.pathSelect;
      final isTextGroup = t.tool == PsTool.text;
      final isShapeGroup = t.tool == PsTool.shape;
      final hasFlyout = isMarqueeGroup || isHealingGroup || isPenGroup || isPathSelGroup || isTextGroup || isShapeGroup;
      final isActive = isHealingGroup
          ? (_isHealingGroupTool(_activeTool) && _activeTool != PsTool.removeTool)
          : (isPenGroup
              ? (_activeTool == PsTool.pen || _activeTool == PsTool.curvature)
              : (isPathSelGroup
                  ? (_activeTool == PsTool.pathSelect || _activeTool == PsTool.directSelect)
                  : (isTextGroup
                      ? (_activeTool == PsTool.text ||
                          _activeTool == PsTool.verticalText)
                      : _activeTool == t.tool)));
      final effIcon = isMarqueeGroup
          ? (_marqueeIsEllipse
              ? Icons.radio_button_unchecked_rounded
              : Icons.select_all_rounded)
          : (isHealingGroup
              ? _healingToolIcon(_lastHealingSubTool)
              : (isPenGroup && _lastPenSubTool == PsTool.curvature
                  ? Icons.gesture_rounded
                  : (isPathSelGroup && _lastPathSelSubTool == PsTool.directSelect
                      ? Icons.near_me_outlined
                      : (isTextGroup && _lastTextSubTool == PsTool.verticalText
                          ? Icons.text_rotate_vertical_rounded
                          : t.icon))));
      final effTip = isMarqueeGroup
          ? 'Marquee Tool (${_sc('tool_marquee')}) — Hover / Click for Rectangle & Circle (${_sc('marquee_toggle_shape')}) • Drag to move'
          : (isHealingGroup
              ? '${_healingToolTitle(_lastHealingSubTool)} (${_sc('tool_spot_healing')}) — Hover / Click for Spot Healing, Healing Brush, Remove, Patch, Content-Aware Move & Fill!'
              : (isPenGroup
                  ? 'Pen Tool (${_sc('tool_pen')}) & Curvature Tool (${_sc('tool_curvature')}) — Hover / Click for both • Drag to move'
                  : (isPathSelGroup
                      ? 'Path Selection (${_sc('tool_path_select')}) & Direct Selection (${_sc('tool_direct_select')}) — Hover / Click for both • Drag to move'
                      : (isTextGroup
                          ? 'Horizontal Type Tool (${_sc('tool_text')}) & Vertical Type Tool (${_sc('tool_vertical_text')}) — Hover / Click for both • Drag to move'
                          : (isShapeGroup
                              ? 'Shape Tool (${_sc('tool_shape')}) — Hover / Click for Rect, Circle, Arrows & Custom Shapes • Drag to move'
                              : '${t.tip} (${t.key}) • Drag to reorder')))));

      final btnW = _toolbarTwoColumns ? 32.0 : 34.0;
      final btnH = _toolbarTwoColumns ? 28.0 : 28.0;
      final isDropHover = _hoverToolbarDropTool == t.tool &&
          _draggingToolbarTool != null &&
          _draggingToolbarTool != t.tool;

      final buttonCore = MouseRegion(
        onEnter: (ev) {
          if (_draggingToolbarTool != null) return;
          final stackBox = _workspaceStackKey.currentContext?.findRenderObject() as RenderBox?;
          if (stackBox != null) {
            final localY = stackBox.globalToLocal(ev.position).dy;
            _flyoutTopY = (localY - 18.0).clamp(8.0, math.max(8.0, stackBox.size.height - 170.0));
          }
          if (isMarqueeGroup) {
            _set(() {
              _showMarqueeFlyout = true;
              _showHealingFlyout = false;
              _showPenFlyout = false;
              _showPathSelFlyout = false;
              _showTextFlyout = false;
              _showShapeFlyout = false;
            });
          } else if (isHealingGroup) {
            _set(() {
              _showHealingFlyout = true;
              _showMarqueeFlyout = false;
              _showPenFlyout = false;
              _showPathSelFlyout = false;
              _showTextFlyout = false;
              _showShapeFlyout = false;
            });
          } else if (isPenGroup) {
            _set(() {
              _showPenFlyout = true;
              _showMarqueeFlyout = false;
              _showHealingFlyout = false;
              _showPathSelFlyout = false;
              _showTextFlyout = false;
              _showShapeFlyout = false;
            });
          } else if (isPathSelGroup) {
            _set(() {
              _showPathSelFlyout = true;
              _showMarqueeFlyout = false;
              _showHealingFlyout = false;
              _showPenFlyout = false;
              _showTextFlyout = false;
              _showShapeFlyout = false;
            });
          } else if (isTextGroup) {
            _set(() {
              _showTextFlyout = true;
              _showMarqueeFlyout = false;
              _showHealingFlyout = false;
              _showPenFlyout = false;
              _showPathSelFlyout = false;
              _showShapeFlyout = false;
            });
          } else if (isShapeGroup) {
            _set(() {
              _showShapeFlyout = true;
              _showMarqueeFlyout = false;
              _showHealingFlyout = false;
              _showPenFlyout = false;
              _showPathSelFlyout = false;
              _showTextFlyout = false;
            });
          } else if (_showMarqueeFlyout || _showHealingFlyout || _showPenFlyout || _showPathSelFlyout || _showTextFlyout || _showShapeFlyout) {
            _set(() {
              _showMarqueeFlyout = false;
              _showHealingFlyout = false;
              _showPenFlyout = false;
              _showPathSelFlyout = false;
              _showTextFlyout = false;
              _showShapeFlyout = false;
            });
          }
        },
        child: Tooltip(
          message: effTip,
          child: GestureDetector(
            onSecondaryTap: isMarqueeGroup
                ? () => _set(() {
                      _showMarqueeFlyout = !_showMarqueeFlyout;
                      _showPenFlyout = false;
                      _showPathSelFlyout = false;
                      _showTextFlyout = false;
                      _showShapeFlyout = false;
                    })
                : (isPenGroup
                    ? () => _set(() {
                          _showPenFlyout = !_showPenFlyout;
                          _showMarqueeFlyout = false;
                          _showPathSelFlyout = false;
                          _showTextFlyout = false;
                          _showShapeFlyout = false;
                        })
                    : (isPathSelGroup
                        ? () => _set(() {
                              _showPathSelFlyout = !_showPathSelFlyout;
                              _showMarqueeFlyout = false;
                              _showPenFlyout = false;
                              _showTextFlyout = false;
                              _showShapeFlyout = false;
                            })
                        : (isTextGroup
                            ? () => _set(() {
                                  _showTextFlyout = !_showTextFlyout;
                                  _showMarqueeFlyout = false;
                                  _showPenFlyout = false;
                                  _showPathSelFlyout = false;
                                  _showShapeFlyout = false;
                                })
                            : (isShapeGroup
                                ? () => _set(() {
                                      _showShapeFlyout = !_showShapeFlyout;
                                      _showMarqueeFlyout = false;
                                      _showPenFlyout = false;
                                      _showPathSelFlyout = false;
                                      _showTextFlyout = false;
                                    })
                                : null)))),
            child: InkWell(
              onTap: () {
                _studioFocusNode.requestFocus();
                if (isMarqueeGroup) {
                  _selectTool(PsTool.marquee, hideFlyout: false);
                  _set(() {
                    _showMarqueeFlyout = !_showMarqueeFlyout;
                    _showHealingFlyout = false;
                    _showPenFlyout = false;
                    _showPathSelFlyout = false;
                    _showTextFlyout = false;
                    _showShapeFlyout = false;
                  });
                } else if (isHealingGroup) {
                  _selectTool(_lastHealingSubTool, hideFlyout: false);
                  _set(() {
                    _showHealingFlyout = !_showHealingFlyout;
                    _showMarqueeFlyout = false;
                    _showPenFlyout = false;
                    _showPathSelFlyout = false;
                    _showTextFlyout = false;
                    _showShapeFlyout = false;
                  });
                } else if (isPenGroup) {
                  _selectTool(_lastPenSubTool, hideFlyout: false);
                  _set(() {
                    _showPenFlyout = !_showPenFlyout;
                    _showMarqueeFlyout = false;
                    _showPathSelFlyout = false;
                    _showTextFlyout = false;
                    _showShapeFlyout = false;
                  });
                } else if (isPathSelGroup) {
                  _selectTool(_lastPathSelSubTool, hideFlyout: false);
                  _set(() {
                    _showPathSelFlyout = !_showPathSelFlyout;
                    _showMarqueeFlyout = false;
                    _showPenFlyout = false;
                    _showTextFlyout = false;
                    _showShapeFlyout = false;
                  });
                } else if (isTextGroup) {
                  _selectTool(_lastTextSubTool, hideFlyout: false);
                  _set(() {
                    _showTextFlyout = !_showTextFlyout;
                    _showMarqueeFlyout = false;
                    _showPenFlyout = false;
                    _showPathSelFlyout = false;
                    _showShapeFlyout = false;
                  });
                } else if (isShapeGroup) {
                  _selectTool(PsTool.shape, hideFlyout: false);
                  _set(() {
                    _showShapeFlyout = !_showShapeFlyout;
                    _showMarqueeFlyout = false;
                    _showPenFlyout = false;
                    _showPathSelFlyout = false;
                    _showTextFlyout = false;
                  });
                } else {
                  _selectTool(t.tool);
                }
              },
              borderRadius: BorderRadius.circular(5),
              child: Container(
                width: btnW,
                height: btnH,
                decoration: BoxDecoration(
                  color: isDropHover
                      ? _proAccent.withAlpha(110)
                      : (isActive ? _proAccent.withAlpha(48) : Colors.transparent),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: isDropHover
                        ? Colors.white
                        : (isActive ? _proAccent : Colors.transparent),
                    width: isDropHover ? 1.4 : 1.0,
                  ),
                ),
                child: Stack(
                  children: [
                    Center(
                      child: Icon(
                        effIcon,
                        size: 16.5,
                        color: isActive ? Colors.white : _proTextMuted,
                      ),
                    ),
                    if (hasFlyout)
                      const Positioned(
                        right: 2.0,
                        bottom: 2.0,
                        child: Icon(
                          Icons.signal_cellular_4_bar_rounded,
                          size: 6.0,
                          color: _proAccentLight,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      // Direct Drag-and-Drop Reorder right inside the Left Toolbar!
      return DragTarget<PsTool>(
        onWillAcceptWithDetails: (det) {
          if (det.data == t.tool) return false;
          if (_hoverToolbarDropTool != t.tool) {
            _set(() => _hoverToolbarDropTool = t.tool);
          }
          return true;
        },
        onLeave: (_) {
          if (_hoverToolbarDropTool == t.tool) {
            _set(() => _hoverToolbarDropTool = null);
          }
        },
        onAcceptWithDetails: (det) => _reorderToolbarTool(det.data, t.tool),
        builder: (_, __, ___) => Draggable<PsTool>(
          data: t.tool,
          onDragStarted: () => _set(() {
            _draggingToolbarTool = t.tool;
            _showMarqueeFlyout = false;
            _showHealingFlyout = false;
            _showPenFlyout = false;
            _showPathSelFlyout = false;
            _showTextFlyout = false;
            _showShapeFlyout = false;
          }),
          onDraggableCanceled: (_, __) => _set(() {
            _draggingToolbarTool = null;
            _hoverToolbarDropTool = null;
          }),
          onDragEnd: (_) => _set(() {
            _draggingToolbarTool = null;
            _hoverToolbarDropTool = null;
          }),
          feedback: Material(
            color: Colors.transparent,
            elevation: 8,
            child: Container(
              width: btnW + 4,
              height: btnH + 4,
              decoration: BoxDecoration(
                color: _proAccent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.white, width: 1.2),
              ),
              child: Icon(effIcon, size: 17, color: Colors.white),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.30, child: buttonCore),
          child: buttonCore,
        ),
      );
    }

    // Authentic Photoshop Swatch Colors:
    final Color fgDisplayColor = _editingMask
        ? (_maskBrushReveal ? Colors.white : Colors.black)
        : _activeColor;
    final Color bgDisplayColor = _editingMask
        ? (_maskBrushReveal ? Colors.black : Colors.white)
        : _secondaryColor;

    final double barWidth = _toolbarTwoColumns ? 76.0 : 46.0;

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: barWidth,
          padding: const EdgeInsets.only(top: 3, bottom: 6),
          decoration: const BoxDecoration(
            color: _proBgHeader,
          ),
          child: Column(
            children: [
              // Photoshop Top Double-Chevron Toggle (Switch 1-Column <-> 2-Column Stacked!)
              Tooltip(
                message: _toolbarTwoColumns
                    ? 'Switch to 1-Column Toolbar (or drag edge)'
                    : 'Expand to 2-Column Stacked Toolbar (show all tools at once!)',
                child: InkWell(
                  onTap: () =>
                      _set(() => _toolbarTwoColumns = !_toolbarTwoColumns),
                  borderRadius: BorderRadius.circular(3),
                  child: Container(
                    height: 16,
                    margin:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: _proBgCard,
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: _proBorderSubtle),
                    ),
                    child: Center(
                      child: Icon(
                        _toolbarTwoColumns
                            ? Icons.keyboard_double_arrow_left_rounded
                            : Icons.keyboard_double_arrow_right_rounded,
                        size: 12,
                        color: _proTextMuted,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 3),

              // Tools Grid (Draggable & Customizable!)
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: _toolbarTwoColumns
                      ? Wrap(
                          spacing: 3,
                          runSpacing: 3,
                          alignment: WrapAlignment.center,
                          children: [
                            for (final t in tools) buildToolButton(t),
                          ],
                        )
                      : Column(
                          children: [
                            for (final t in tools)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 3),
                                child: buildToolButton(t),
                              ),
                          ],
                        ),
                ),
              ),
              // Photoshop-Style "..." Edit Toolbar Button!
              Tooltip(
                message: 'Edit Toolbar — Customize Tool Positions (Up/Down/Left/Right)',
                child: InkWell(
                  onTap: _openEditToolbarDialog,
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    height: 20,
                    margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: _proBgCard,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: _proBorderSubtle),
                    ),
                    child: const Center(
                      child: Icon(Icons.more_horiz_rounded,
                          size: 14, color: _proTextMuted),
                    ),
                  ),
                ),
              ),
              const Divider(height: 8),

              // Authentic Photoshop Overlapping Foreground (Top-Left) & Background (Bottom-Right) Swatches
              // Pressing X / Swap moves the selected color physically to Top-Left Foreground!
              SizedBox(
                width: 40,
                height: 38,
                child: Stack(
                  children: [
                    // Background Swatch (Bottom-Right, Behind)
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: Tooltip(
                        message: _editingMask
                            ? (_maskBrushReveal
                                ? 'Mask BLACK (Hide) — Click or press X to bring to Foreground'
                                : 'Mask WHITE (Reveal) — Click or press X to bring to Foreground')
                            : 'Background Color (${ColorUtils.toHex(_secondaryColor)}) — Click to pick • ${_sc('color_fill_background')} to Fill',
                        child: InkWell(
                          onTap: () {
                            if (_editingMask) {
                              _set(() {
                                _maskBrushReveal = !_maskBrushReveal;
                                _activeTool = PsTool.brush;
                                _statusText = _maskBrushReveal
                                    ? 'Mask Foreground: WHITE (Reveal / Restore)'
                                    : 'Mask Foreground: BLACK (Hide / Erase)';
                              });
                            } else {
                              _showPsColorPickerDialog(
                                title: 'Background Color',
                                initialColor: _secondaryColor,
                                onPicked: (c) => _set(() {
                                  _secondaryColor = c;
                                  _statusText =
                                      'Background Color: ${ColorUtils.toHex(c)}';
                                }),
                              );
                            }
                          },
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: bgDisplayColor,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: Colors.white54,
                                width: 1.3,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Foreground Swatch (Top-Left, On Top — ALWAYS the active color!)
                    Positioned(
                      left: 2,
                      top: 2,
                      child: Tooltip(
                        message: _editingMask
                            ? (_maskBrushReveal
                                ? 'Active Mask Brush: WHITE (Reveal) — Press X to swap to Black'
                                : 'Active Mask Brush: BLACK (Hide / Erase) — Press X to swap to White')
                            : 'Foreground Color (${ColorUtils.toHex(_activeColor)}) — Click to pick • ${_sc('color_fill_foreground')} to Fill',
                        child: InkWell(
                          onTap: () {
                            if (_editingMask) {
                              _set(() {
                                _activeTool = PsTool.brush;
                                _statusText = _maskBrushReveal
                                    ? 'Mask Foreground: WHITE (Reveal / Restore)'
                                    : 'Mask Foreground: BLACK (Hide / Erase)';
                              });
                            } else {
                              _showPsColorPickerDialog(
                                title: 'Foreground Color',
                                initialColor: _activeColor,
                                onPicked: (c) {
                                  _set(() {
                                    _activeColor = c;
                                    final sel = _selectedLayer;
                                    if (sel != null && !sel.locked) {
                                      if (sel.type == 'text') {
                                        sel.textColor = c;
                                        sel.textHasGradient = false;
                                      } else if (sel.type == 'shape') {
                                        sel.fillColor = c;
                                      }
                                    }
                                    _statusText =
                                        'Foreground Color: ${ColorUtils.toHex(c)}';
                                  });
                                  _scheduleCanvasTick();
                                },
                              );
                            }
                          },
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            width: 23,
                            height: 23,
                            decoration: BoxDecoration(
                              color: fgDisplayColor,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: _editingMask
                                    ? _proAccentLight
                                    : Colors.white,
                                width: 1.9,
                              ),
                              boxShadow: const [
                                BoxShadow(color: Colors.black87, blurRadius: 4),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),

              // Dedicated Photoshop Default (D) & Swap (X) Mini Controls
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Tooltip(
                    message: 'Default Black & White (${_sc('color_default_bw')})',
                    child: InkWell(
                      onTap: () => _set(() {
                        if (_editingMask) {
                          _maskBrushReveal = false;
                        } else {
                          _activeColor = const Color(0xFF000000);
                          _secondaryColor = const Color(0xFFFFFFFF);
                        }
                        _statusText = 'Reset to Default Black & White (D)';
                      }),
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        width: 19,
                        height: 17,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _proBgControl,
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: _proBorder),
                        ),
                        child: const Stack(
                          children: [
                            Positioned(
                              right: 2.5,
                              bottom: 2,
                              child: SizedBox(
                                width: 7.5,
                                height: 7.5,
                                child: ColoredBox(color: Colors.white),
                              ),
                            ),
                            Positioned(
                              left: 2.5,
                              top: 2,
                              child: SizedBox(
                                width: 7.5,
                                height: 7.5,
                                child: ColoredBox(color: Colors.black),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: 'Swap Foreground & Background (${_sc('color_swap')})',
                    child: InkWell(
                      onTap: () => _set(() {
                        if (_editingMask) {
                          _maskBrushReveal = !_maskBrushReveal;
                          _statusText = _maskBrushReveal
                              ? 'Mask Foreground: WHITE (Reveal)'
                              : 'Mask Foreground: BLACK (Hide)';
                        } else {
                          final tmp = _activeColor;
                          _activeColor = _secondaryColor;
                          _secondaryColor = tmp;
                          _statusText = 'Swapped Foreground & Background Colors (X)';
                        }
                      }),
                      borderRadius: BorderRadius.circular(3),
                      child: Container(
                        width: 19,
                        height: 17,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _proBgControl,
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: _proBorder),
                        ),
                        child: const Icon(
                          Icons.swap_horiz_rounded,
                          size: 12.5,
                          color: _proText,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_editingMask) ...[
                const SizedBox(height: 3),
                Text(
                  _maskBrushReveal ? 'REVEAL' : 'HIDE',
                  style: TextStyle(
                    fontSize: 7.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: _maskBrushReveal
                        ? const Color(0xFF4ADE80)
                        : const Color(0xFFFBBF24),
                  ),
                ),
              ],
            ],
          ),
        ),
        // Draggable Right Edge Handle: drag right to expand to 2 columns, drag left to collapse to 1 column!
        MouseRegion(
          cursor: SystemMouseCursors.resizeColumn,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: () =>
                _set(() => _toolbarTwoColumns = !_toolbarTwoColumns),
            onHorizontalDragUpdate: (d) {
              if (d.delta.dx > 2.5 && !_toolbarTwoColumns) {
                _set(() => _toolbarTwoColumns = true);
              } else if (d.delta.dx < -2.5 && _toolbarTwoColumns) {
                _set(() => _toolbarTwoColumns = false);
              }
            },
            child: Container(
              width: 4,
              decoration: const BoxDecoration(
                color: _proBgHeader,
                border: Border(right: BorderSide(color: _proBorder)),
              ),
            ),
          ),
        ),
      ],
    );
  }

  bool get _isBrushRingCursorTool =>
      _activeTool == PsTool.brush ||
      _activeTool == PsTool.eraser ||
      _activeTool == PsTool.cloneStamp ||
      _activeTool == PsTool.spotHealing ||
      _activeTool == PsTool.healingBrush ||
      _activeTool == PsTool.removeTool ||
      _activeTool == PsTool.blurBrush ||
      _activeTool == PsTool.dodge ||
      _activeTool == PsTool.burn ||
      _activeTool == PsTool.sponge ||
      _activeTool == PsTool.smudge ||
      _activeTool == PsTool.liquify;

  bool get _isCustomToolCursorTool =>
      _isBrushRingCursorTool ||
      _activeTool == PsTool.marquee ||
      _activeTool == PsTool.shape ||
      _activeTool == PsTool.frame ||
      _activeTool == PsTool.gradient ||
      _activeTool == PsTool.crop ||
      _activeTool == PsTool.pen ||
      _activeTool == PsTool.curvature ||
      _activeTool == PsTool.lasso ||
      _activeTool == PsTool.magicWand ||
      _activeTool == PsTool.eyedropper ||
      _activeTool == PsTool.paintBucket ||
      _activeTool == PsTool.measure ||
      _activeTool == PsTool.patchTool ||
      _activeTool == PsTool.contentAwareMove ||
      _activeTool == PsTool.zoom ||
      _activeTool == PsTool.text ||
      _activeTool == PsTool.verticalText;

  /// Returns a 0ms Native Windows OS Hardware Cursor for Move/Hand/Handles,
  /// and hides the OS cursor when the dynamic tool-shaped cursor painter is active.
  MouseCursor _resolveCanvasHardwareCursor(String? hoverHandle) {
    final activeHandle = _activeTransformHandle ?? hoverHandle;
    if (activeHandle != null) return _cursorForTransformHandle(activeHandle);
    if (_inlineEditingTextLayerId != null) return SystemMouseCursors.text;
    if (_spaceHeld || _activeTool == PsTool.hand) {
      return _isHandDragging
          ? SystemMouseCursors.grabbing
          : SystemMouseCursors.grab;
    }
    if (_isCustomToolCursorTool) {
      return SystemMouseCursors.none;
    }
    switch (_activeTool) {
      case PsTool.move:
        return _altHeld ? SystemMouseCursors.copy : SystemMouseCursors.basic;
      case PsTool.pathSelect:
      case PsTool.directSelect:
        return SystemMouseCursors.basic;
      default:
        return SystemMouseCursors.basic;
    }
  }

  /// Floating Photoshop Navigator Mini-Map for instant click/drag panning on zoomed canvases!
  Widget _buildCanvasNavigatorMiniMap() {
    const double maxMapW = 148.0;
    const double maxMapH = 104.0;
    final double aspect = _docWidth / math.max(1.0, _docHeight.toDouble());
    final double mapW = aspect >= (maxMapW / maxMapH) ? maxMapW : maxMapH * aspect;
    final double mapH = aspect >= (maxMapW / maxMapH) ? maxMapW / aspect : maxMapH;
    final double docToMap = mapW / math.max(1.0, _docWidth.toDouble());

    final topLeftDoc = _screenToDoc(Offset.zero);
    final botRightDoc =
        _screenToDoc(Offset(_viewportSize.width, _viewportSize.height));
    final vLeft = (topLeftDoc.dx * docToMap).clamp(0.0, mapW);
    final vTop = (topLeftDoc.dy * docToMap).clamp(0.0, mapH);
    final vRight = (botRightDoc.dx * docToMap).clamp(0.0, mapW);
    final vBottom = (botRightDoc.dy * docToMap).clamp(0.0, mapH);

    void panToMapPos(Offset localPos) {
      final targetDocX = (localPos.dx / docToMap).clamp(0.0, _docWidth.toDouble());
      final targetDocY = (localPos.dy / docToMap).clamp(0.0, _docHeight.toDouble());
      final nextPan = Offset(
        (_docWidth / 2.0 - targetDocX) * _zoom,
        (_docHeight / 2.0 - targetDocY) * _zoom,
      );
      _set(() => _panOffset = nextPan);
      _scheduleCanvasTick(invalidateArtwork: false);
    }

    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: _proBgHeader.withAlpha(238),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: _proBorder),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 3)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.explore_outlined,
                  size: 11, color: _proAccentLight),
              const SizedBox(width: 4),
              Text(
                'NAVIGATOR  ${(_zoom * 100).round()}%',
                style: const TextStyle(
                  fontSize: 8.6,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'Consolas',
                  color: _proTextMuted,
                ),
              ),
              const Spacer(),
              InkWell(
                onTap: _fitCanvasToViewport,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 3),
                  child: Text('Fit',
                      style: TextStyle(fontSize: 8.5, color: _proAccentLight)),
                ),
              ),
              InkWell(
                onTap: () => _set(() => _showNavigatorMiniMap = false),
                child: const Icon(Icons.close_rounded,
                    size: 12, color: _proTextDim),
              ),
            ],
          ),
          const SizedBox(height: 4),
          GestureDetector(
            onTapDown: (d) => panToMapPos(d.localPosition),
            onPanUpdate: (d) => panToMapPos(d.localPosition),
            child: SizedBox(
              width: mapW,
              height: mapH,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF1F2430),
                      border: Border.all(color: _proBorderSubtle),
                    ),
                    child: _bakedArtworkImage != null
                        ? RawImage(
                            image: _bakedArtworkImage,
                            fit: BoxFit.fill,
                          )
                        : const Center(
                            child: Icon(Icons.image_outlined,
                                size: 18, color: _proTextDim),
                          ),
                  ),
                  Positioned(
                    left: vLeft,
                    top: vTop,
                    width: math.max(8.0, vRight - vLeft),
                    height: math.max(8.0, vBottom - vTop),
                    child: IgnorePointer(
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: const Color(0xFFEF4444),
                            width: 1.6,
                          ),
                          color: const Color(0xFFEF4444).withAlpha(24),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCenterCanvas(StudioThemePalette th) {
    // Auto-sync idle GPU artwork cache: invalidates ONLY when actual layer/fx/color pixels change
    // (Panning, zooming, hovering handles & selecting layers keep the GPU texture 100% hot!)
    final curArtHash = _computeArtworkHash();
    if (curArtHash != _lastSeenArtworkHash) {
      _lastSeenArtworkHash = curArtHash;
      _invalidateArtworkCache(scheduleBake: true);
    }

    final bool showCustomToolCursor =
        _inlineEditingTextLayerId == null &&
        !_spaceHeld &&
        _activeTransformHandle == null &&
        _isCustomToolCursorTool;

    final viewportWidget = LayoutBuilder(
      builder: (context, constraints) {
        final nextSize = Size(constraints.maxWidth, constraints.maxHeight);
        if (_viewportSize != nextSize) {
          _viewportSize = nextSize;
        }
        if (_autoFitPending && nextSize.width > 80 && nextSize.height > 80) {
          _autoFitPending = false;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _fitCanvasToViewport();
          });
        }

        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerPanZoomStart: (_) {
            _panZoomLastScale = 1.0;
          },
          onPointerPanZoomEnd: (_) {
            _panZoomLastScale = 1.0;
          },
          onPointerPanZoomUpdate: (ev) {
            final isCtrl = HardwareKeyboard.instance.isControlPressed ||
                HardwareKeyboard.instance.isMetaPressed;
            final isAlt = HardwareKeyboard.instance.isAltPressed;

            // 1. Ctrl + Two-Finger Scroll OR Alt / Ctrl+Alt + Two-Finger Scroll -> Smooth Zoom In/Out!
            if ((isCtrl || isAlt) && ev.panDelta.dy.abs() > 0.01) {
              // Scroll UP (panDelta.dy > 0) = Zoom In; Scroll DOWN (panDelta.dy < 0) = Zoom Out!
              final factor =
                  math.exp((ev.panDelta.dy * 0.0065).clamp(-0.35, 0.35));
              _zoomByFactorAtPoint(factor, ev.localPosition);
              return;
            }

            // 2. Native Trackpad Pinch-to-Zoom (Anchored accurately at fingers!)
            if (ev.scale != 1.0 && ev.scale > 0.01) {
              final relScale =
                  (ev.scale / math.max(0.01, _panZoomLastScale)).clamp(0.75, 1.35);
              _panZoomLastScale = ev.scale;
              if ((relScale - 1.0).abs() > 0.001) {
                _zoomByFactorAtPoint(relScale, ev.localPosition);
                return;
              }
            }

            // 3. Normal Two-Finger Trackpad Scroll (no Ctrl/Alt) -> Smooth Pan!
            _set(() {
              _panOffset += ev.panDelta;
            });
          },
          onPointerSignal: (sig) {
            if (sig is PointerScrollEvent) {
              final isCtrl = HardwareKeyboard.instance.isControlPressed ||
                  HardwareKeyboard.instance.isMetaPressed;
              final isAlt = HardwareKeyboard.instance.isAltPressed;
              final isZoomMod = isCtrl || isAlt;
              if (sig.kind == PointerDeviceKind.trackpad && !isZoomMod) {
                _set(() {
                  _panOffset -= sig.scrollDelta;
                });
              } else {
                // Mouse wheel OR Trackpad with Ctrl / Alt / Ctrl+Alt -> Smooth Zoom at cursor!
                // Scroll UP (scrollDelta.dy < 0) = Zoom In; Scroll DOWN (scrollDelta.dy > 0) = Zoom Out!
                final factor =
                    math.exp((-sig.scrollDelta.dy * 0.0024).clamp(-0.35, 0.35));
                _zoomByFactorAtPoint(factor, sig.localPosition);
              }
            }
          },
          onPointerDown: (ev) {
            if (_splitCompareActive &&
                _beforeCompareImage != null &&
                (ev.buttons & kPrimaryMouseButton) != 0 &&
                _viewportSize.width > 40) {
              final divX = (_splitCompareFracNotifier.value * _viewportSize.width)
                  .clamp(20.0, _viewportSize.width - 20.0);
              if ((ev.localPosition.dx - divX).abs() <= 28.0) {
                _isDraggingSplitDivider = true;
                _splitCompareFracNotifier.value =
                    (ev.localPosition.dx / _viewportSize.width)
                        .clamp(0.02, 0.98);
                return;
              }
            }
            if ((ev.buttons & kPrimaryMouseButton) != 0 &&
                (_activeTool == PsTool.brush || _activeTool == PsTool.eraser)) {
              _startDirectBrushStroke(ev.localPosition);
            }
          },
          onPointerMove: (ev) {
            if (_isDraggingSplitDivider && _viewportSize.width > 40) {
              _splitCompareFracNotifier.value =
                  (ev.localPosition.dx / _viewportSize.width)
                      .clamp(0.02, 0.98);
              return;
            }
            if (_isDirectBrushing) {
              _moveDirectBrushStroke(ev.localPosition);
            }
          },
          onPointerUp: (_) {
            if (_isDraggingSplitDivider) {
              _isDraggingSplitDivider = false;
              return;
            }
            if (_isDirectBrushing) {
              _endDirectBrushStroke();
            }
          },
          onPointerCancel: (_) {
            if (_isDraggingSplitDivider) {
              _isDraggingSplitDivider = false;
              return;
            }
            if (_isDirectBrushing) {
              _endDirectBrushStroke();
            }
          },
          child: ValueListenableBuilder<String?>(
            valueListenable: _hoverHandleNotifier,
            builder: (_, hoverHandle, canvasChild) {
              return MouseRegion(
                cursor: _resolveCanvasHardwareCursor(hoverHandle),
                onHover: (ev) {
                  // ZERO-REBUILD cursor, ruler & transform-handle hover (0ms native hardware feel!)
                  _hoverCanvasPos = ev.localPosition;
                  if (_isCustomToolCursorTool) {
                    _cursorPosNotifier.value = ev.localPosition;
                  } else if (_showRulers) {
                    final prev = _cursorPosNotifier.value;
                    if (prev == null ||
                        (prev - ev.localPosition).distanceSquared >= 2.25) {
                      _cursorPosNotifier.value = ev.localPosition;
                    }
                  }

                  // Detect hover on Free-Transform handles via ValueNotifier (ZERO setState, ZERO canvas repaint!)
                  if (_activeTransformHandle == null &&
                      (_activeTool == PsTool.move ||
                          _activeTool == PsTool.text ||
                          _activeTool == PsTool.verticalText)) {
                    final sel = _selectedLayer;
                    final hHit = sel == null
                        ? null
                        : _hitTestTransformHandle(
                            sel, _screenToDoc(ev.localPosition));
                    if (hHit != _hoverTransformHandle) {
                      _hoverTransformHandle = hHit;
                      _hoverHandleNotifier.value = hHit;
                    }
                  } else if (_activeTransformHandle == null &&
                      _hoverTransformHandle != null) {
                    _hoverTransformHandle = null;
                    _hoverHandleNotifier.value = null;
                  }

                  final isPenOrCurve = _activeTool == PsTool.pen ||
                      _activeTool == PsTool.curvature;
                  if (isPenOrCurve && _penNodes.isNotEmpty && !_penPathClosed) {
                    final rawDocPt = _screenToDoc(ev.localPosition);
                    final nearFirst = _penNodes.length >= 3 &&
                        (_penNodes.first.pos - rawDocPt).distance <=
                            (22.0 / _zoom).clamp(10.0, 44.0);
                    _penHoverDocPt =
                        (!nearFirst && HardwareKeyboard.instance.isShiftPressed)
                            ? _snapPointTo45Deg(_penNodes.last.pos, rawDocPt)
                            : rawDocPt;
                    if (nearFirst != _penHoverClosesPath) {
                      _penHoverClosesPath = nearFirst;
                    }
                    _scheduleCanvasTick(invalidateArtwork: false);
                  } else if (_penHoverClosesPath) {
                    _penHoverClosesPath = false;
                    _scheduleCanvasTick(invalidateArtwork: false);
                  }
                },
                onExit: (_) {
                  _hoverCanvasPos = null;
                  _cursorPosNotifier.value = null;
                  if (_hoverTransformHandle != null) {
                    _hoverTransformHandle = null;
                    _hoverHandleNotifier.value = null;
                  }
                  if (_penHoverClosesPath) {
                    _penHoverClosesPath = false;
                    _scheduleCanvasTick();
                  }
                },
                child: canvasChild,
              );
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // Exclude trackpad 2-finger pan/zoom so it NEVER creates a selection box!
              supportedDevices: const {
                PointerDeviceKind.mouse,
                PointerDeviceKind.stylus,
                PointerDeviceKind.touch,
              },
              onDoubleTapDown: (d) {
                final docPt = _screenToDoc(d.localPosition);
                if (_activeTool == PsTool.gradient &&
                    _handleOnCanvasGradientDoubleTap(docPt)) {
                  return;
                }
                final hit = _hitTestLayer(docPt);
                if (hit != null && hit.type == 'text' && !hit.locked) {
                  _openInlineCanvasTextEditor(hit, selectAll: true);
                } else if (_isFrameLayer(hit) && !hit!.locked) {
                  _placePhotoIntoSelectedFrame(hit);
                } else if (hit != null && hit.type == 'shape' && !hit.locked) {
                  _enterVectorShapeAnchorEditMode(hit);
                }
              },
              onPanStart: _onCanvasPanStart,
              onPanUpdate: _onCanvasPanUpdate,
              onPanEnd: _onCanvasPanEnd,
              onTapUp: _onCanvasTapUp,
              onSecondaryTapUp: (d) {
                if (_activeTool == PsTool.zoom) {
                  _zoomAtScreenPoint(d.localPosition, zoomOut: true);
                  return;
                }
                if (_penNodes.length >= 3 ||
                    _selectionRect != null ||
                    _lassoPoints.length >= 3) {
                  _showCanvasSelectionContextMenu(d.globalPosition);
                }
              },
              child: Container(
                color: _proBgCanvas,
                child: Stack(
                  children: [
                    // Centered Zoomable & Pannable Document Surface (Isolated in RepaintBoundary!)
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: ClipRect(
                          child: Transform.translate(
                            offset: Offset(
                              (_viewportSize.width / 2) + _panOffset.dx,
                              (_viewportSize.height / 2) + _panOffset.dy,
                            ),
                            child: Transform.scale(
                              scale: _zoom,
                              alignment: Alignment.topLeft,
                              child: Transform.translate(
                                offset:
                                    Offset(-_docWidth / 2.0, -_docHeight / 2.0),
                                child: SizedBox(
                                  width: _docWidth.toDouble(),
                                  height: _docHeight.toDouble(),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    clipBehavior: Clip.none,
                                    children: [
                                      // LAYER 1: Isolated Artwork RepaintBoundary (0ms GPU blit on 120Hz cursor/ants/handle overlays!)
                                      RepaintBoundary(
                                        child: CustomPaint(
                                          isComplex: true,
                                          size: Size(_docWidth.toDouble(),
                                              _docHeight.toDouble()),
                                          painter: _PsDocumentPainter(
                                            repaint: _artworkTickNotifier,
                                            artworkOnlyMode: true,
                                            getBakedArtworkImage: () =>
                                                (_isDirectBrushing ||
                                                        _dragStartDoc != null ||
                                                        _activeTransformHandle !=
                                                            null ||
                                                        _activeStroke != null ||
                                                        _inlineEditingTextLayerId !=
                                                            null)
                                                    ? null
                                                    : _bakedArtworkImage,
                                            onPatternTileReady: () =>
                                                _scheduleCanvasTick(
                                                    invalidateArtwork: true),
                                            docWidth: _docWidth,
                                            docHeight: _docHeight,
                                            layers: _layers,
                                            getActiveStroke: () => _activeStroke,
                                            getActiveStrokeLayerId: () =>
                                                _activeStrokeTargetLayerId ??
                                                _selectedLayerId,
                                            getActiveStrokeOnMask: () =>
                                                _activeStrokeTargetsMask ||
                                                _editingMask ||
                                                (_activeTool == PsTool.eraser &&
                                                    (_selectedLayer?.type !=
                                                        'paint')),
                                            showMaskOverlay: _showMaskOverlay,
                                            canvasBgMode: _canvasBgMode,
                                            canvasBgColor1: _canvasBgColor1,
                                            canvasBgColor2: _canvasBgColor2,
                                            canvasBgGradColors:
                                                _canvasBgGradColors,
                                            canvasBgGradStops:
                                                _canvasBgGradStops,
                                            canvasBgGradStyle:
                                                _canvasBgGradStyle,
                                            canvasBgGradAngleDeg:
                                                _canvasBgGradAngleDeg,
                                            canvasBgGradReverse:
                                                _canvasBgGradReverse,
                                            canvasBgBlur: _canvasBgBlur,
                                            showCheckerboard: _showCheckerboard,
                                            colorMatrix:
                                                _buildGlobalColorMatrix(),
                                            curveMaster: _showBeforeOriginal
                                                ? null
                                                : _curveMaster,
                                            curveR: _showBeforeOriginal
                                                ? null
                                                : _curveR,
                                            curveG: _showBeforeOriginal
                                                ? null
                                                : _curveG,
                                            curveB: _showBeforeOriginal
                                                ? null
                                                : _curveB,
                                            vignette: _showBeforeOriginal
                                                ? 0.0
                                                : _vignette,
                                            showBeforeOriginal:
                                                _showBeforeOriginal,
                                            selectedLayerId: _selectedLayerId,
                                            selectedLayerIds: _selectedLayerIds,
                                            inlineEditingTextLayerId:
                                                _inlineEditingTextLayerId,
                                            selectionRect: null,
                                            marqueeIsEllipse: false,
                                            penNodes: const [],
                                            penPathClosed: false,
                                            penSelectedNodeIdx: null,
                                            getPenHoverPt: () => null,
                                            penHoverClosesPath: false,
                                            showGuides: false,
                                            filmGrain: _showBeforeOriginal
                                                ? 0.0
                                                : _filmGrain,
                                            bloomStrength: _showBeforeOriginal
                                                ? 0.0
                                                : _bloomStrength,
                                            halationStrength:
                                                _showBeforeOriginal
                                                    ? 0.0
                                                    : _halationStrength,
                                            relightEnabled:
                                                !_showBeforeOriginal &&
                                                    _relightEnabled,
                                            relightPosFrac:
                                                Offset(_relightX, _relightY),
                                            relightColor: _relightColor,
                                            relightIntensity: _relightIntensity,
                                            relightSpread: _relightSpread,
                                            hGuides: const [],
                                            vGuides: const [],
                                            showCropOverlay: false,
                                            cropTop: 0,
                                            cropBottom: 0,
                                            cropLeft: 0,
                                            cropRight: 0,
                                            gradPreviewStart: null,
                                            gradPreviewEnd: null,
                                            gradPreviewC1: _activeColor,
                                            gradPreviewC2: _secondaryColor,
                                          ),
                                        ),
                                      ),
                                      // LAYER 2: Lightweight 120Hz Interactive Overlays RepaintBoundary (Unclipped handles, ants, pins, safe zones!)
                                      IgnorePointer(
                                        child: RepaintBoundary(
                                          child: CustomPaint(
                                            size: Size(_docWidth.toDouble(),
                                                _docHeight.toDouble()),
                                            painter: _PsDocumentPainter(
                                              repaint: _canvasTickNotifier,
                                              overlayOnlyMode: true,
                                              safeZoneMode:
                                                  _safeZoneOverlayMode,
                                              isGradientToolActive:
                                                  _activeTool ==
                                                      PsTool.gradient,
                                              selectedGradStopIdx:
                                                  _selectedGradStopIdx,
                                              gradStopDeleteHover:
                                                  _gradCanvasStopDeleteHover,
                                              docWidth: _docWidth,
                                              docHeight: _docHeight,
                                              layers: _layers,
                                              getActiveStroke: () => null,
                                              getActiveStrokeLayerId: () =>
                                                  null,
                                              getActiveStrokeOnMask: () =>
                                                  false,
                                              showMaskOverlay: false,
                                              canvasBgMode: _canvasBgMode,
                                              canvasBgColor1: _canvasBgColor1,
                                              canvasBgColor2: _canvasBgColor2,
                                              canvasBgBlur: _canvasBgBlur,
                                              showCheckerboard:
                                                  _showCheckerboard,
                                              colorMatrix: null,
                                              vignette: 0.0,
                                              showBeforeOriginal:
                                                  _showBeforeOriginal,
                                              selectedLayerId: _selectedLayerId,
                                              selectedLayerIds:
                                                  _selectedLayerIds,
                                              inlineEditingTextLayerId:
                                                  _inlineEditingTextLayerId,
                                              selectionRect:
                                                  _marqueeAnchor != null
                                                      ? _selectionRect
                                                      : null,
                                              selectionPath: _selectionPath,
                                              marqueeIsEllipse:
                                                  _marqueeIsEllipse,
                                              selectionInverted:
                                                  _selectionInverted,
                                              penNodes: _penNodes,
                                              penPathClosed: _penPathClosed,
                                              penSelectedNodeIdx:
                                                  _penSelectedNodeIdx,
                                              getPenHoverPt: () =>
                                                  _penPathClosed
                                                      ? null
                                                      : _penHoverDocPt,
                                              penHoverClosesPath:
                                                  _penHoverClosesPath,
                                              showGuides: _showGuides,
                                              showPrintBleed: _showPrintBleed,
                                              symmetryMode:
                                                  _activeTool == PsTool.brush
                                                      ? _brushSymmetryMode
                                                      : 'off',
                                              hGuides: _hGuides,
                                              vGuides: _vGuides,
                                              showCropOverlay:
                                                  _activeTool == PsTool.crop ||
                                                      _cropTop > 0 ||
                                                      _cropBottom > 0 ||
                                                      _cropLeft > 0 ||
                                                      _cropRight > 0,
                                              cropTop: _cropTop,
                                              cropBottom: _cropBottom,
                                              cropLeft: _cropLeft,
                                              cropRight: _cropRight,
                                              gradPreviewStart: _gradDragStart,
                                              gradPreviewEnd: _gradDragEnd,
                                              gradPreviewC1: _activeColor,
                                              gradPreviewC2: _secondaryColor,
                                              viewZoom: _zoom,
                                              showTransformControls:
                                                  _areTransformHandlesVisible,
                                              showAnchorPoint: _showAnchorPoint,
                                              perspectiveEditMode:
                                                  _perspectiveEditMode,
                                              wandOverlayImage:
                                                  _wandResult?.overlayImage,
                                              cloneSourceDocPt: (_activeTool ==
                                                          PsTool.cloneStamp ||
                                                      _activeTool ==
                                                          PsTool.healingBrush)
                                                  ? _cloneSourceDocPt
                                                  : null,
                                              retouchLivePoints:
                                                  _retouchLivePoints,
                                              retouchBrushRadius:
                                                  _brushSize * 0.5,
                                              retouchIsRemoveTool:
                                                  _activeTool ==
                                                      PsTool.removeTool,
                                              removeToolStrokes:
                                                  _removeToolStrokes,
                                              smartSnapX: _smartSnapX,
                                              smartSnapY: _smartSnapY,
                                              smartSnapMarkers: _smartSnapMarkers,
                                              lassoPoints:
                                                  _patchPolyPoints.isNotEmpty
                                                      ? _patchPolyPoints
                                                      : _lassoPoints,
                                              lassoClosed:
                                                  _patchPolyPoints.isNotEmpty
                                                      ? _patchPolyClosed
                                                      : _lassoClosed,
                                              patchDragOffsetDoc:
                                                  _isDraggingPatch
                                                      ? _patchDragOffsetDoc
                                                      : Offset.zero,
                                              measureStartDoc: _measureStartDoc,
                                              measureEndDoc: _measureEndDoc,
                                              marchingAntsPhase:
                                                  _marchingAntsPhase,
                                              getMarchingAntsPhase: () =>
                                                  _marchingAntsPhase,
                                            ),
                                          ),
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

                    // DIRECT ON-CANVAS INLINE TEXT EDITOR (Clean Photoshop Transparent Typing + Properly Fitted Toolbar!)
                    if (_inlineEditingTextLayerId != null)
                      ...() {
                        final editLayer = _layers
                            .where((l) =>
                                l.id == _inlineEditingTextLayerId &&
                                l.type == 'text')
                            .firstOrNull;
                        if (editLayer == null) return const <Widget>[];

                        final effSz = _getEffectiveLayerBoxSize(editLayer);
                        final screenCenter = Offset(
                          (_viewportSize.width / 2) +
                              _panOffset.dx +
                              (editLayer.x - _docWidth / 2.0) * _zoom,
                          (_viewportSize.height / 2) +
                              _panOffset.dy +
                              (editLayer.y - _docHeight / 2.0) * _zoom,
                        );
                        final double boxW = (effSz.width * _zoom + 24.0)
                            .clamp(140.0,
                                math.max<double>(140.0, _viewportSize.width * 0.90))
                            .toDouble();
                        final double boxH = (effSz.height * _zoom + 16.0)
                            .clamp(38.0,
                                math.max<double>(38.0, _viewportSize.height * 0.80))
                            .toDouble();
                        final double scaledFontSz =
                            (editLayer.fontSize * editLayer.scale.abs() * _zoom)
                                .clamp(13.0, 220.0)
                                .toDouble();

                        // Toolbar sits independently above the text box & is clamped inside viewport so it NEVER clips!
                        const double barW = 246.0;
                        final double barLeft = (screenCenter.dx - barW / 2.0)
                            .clamp(8.0,
                                math.max<double>(8.0, _viewportSize.width - barW - 8.0))
                            .toDouble();
                        final double barTop = (screenCenter.dy - boxH / 2.0 - 38.0)
                            .clamp(8.0,
                                math.max<double>(8.0, _viewportSize.height - 80.0))
                            .toDouble();

                        Widget txtBarBtn(String label, VoidCallback onTap,
                            {bool primary = false, bool danger = false}) {
                          return InkWell(
                            onTap: onTap,
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              height: 22,
                              padding: const EdgeInsets.symmetric(horizontal: 7),
                              decoration: BoxDecoration(
                                color: primary ? _proAccent : Colors.transparent,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Center(
                                widthFactor: 1.0,
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 9.8,
                                    fontWeight: primary
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                    color: primary
                                        ? Colors.white
                                        : (danger ? _proDanger : _proText),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }

                        return <Widget>[
                          // 1. Clean Transparent WYSIWYG TextField Directly Over Canvas
                          Positioned(
                            left: screenCenter.dx - boxW / 2.0,
                            top: screenCenter.dy - boxH / 2.0,
                            width: boxW,
                            child: Transform.rotate(
                              angle: editLayer.rotationDeg * math.pi / 180.0,
                              child: Container(
                                constraints: BoxConstraints(minHeight: boxH),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.black.withAlpha(32),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: _proAccent,
                                    width: 1.2,
                                  ),
                                ),
                                child: TextSelectionTheme(
                                  data: TextSelectionThemeData(
                                    cursorColor: _proAccentLight,
                                    selectionColor: _proAccent.withAlpha(115),
                                    selectionHandleColor: _proAccent,
                                  ),
                                  child: TextField(
                                    controller: _textEditCtrl,
                                    focusNode: _inlineCanvasTextFocusNode,
                                    autofocus: true,
                                    maxLines: null,
                                    textAlign: editLayer.textAlign,
                                    textDirection: editLayer.isRtl
                                        ? TextDirection.rtl
                                        : TextDirection.ltr,
                                    cursorColor: _proAccentLight,
                                    cursorWidth: 2.0,
                                    style: TextStyle(
                                      fontSize: scaledFontSz,
                                      fontFamily: editLayer.fontFamily,
                                      fontWeight: FontWeight.values[
                                          ((editLayer.fontWeightVal ~/ 100) - 1)
                                              .clamp(0, 8)],
                                      fontStyle: editLayer.isItalic
                                          ? FontStyle.italic
                                          : FontStyle.normal,
                                      decoration: TextDecoration.combine([
                                        if (editLayer.isUnderline) TextDecoration.underline,
                                        if (editLayer.isStrikethrough) TextDecoration.lineThrough,
                                        if (editLayer.isOverline) TextDecoration.overline,
                                      ]),
                                      color: editLayer.textColor,
                                      height: editLayer.lineHeight
                                          .clamp(0.20, 4.0),
                                      letterSpacing: (editLayer.isRtl ||
                                              editLayer.isVertical)
                                          ? null
                                          : (editLayer.letterSpacing *
                                              editLayer.scale.abs() *
                                              _zoom),
                                      wordSpacing:
                                          editLayer.wordSpacing.abs() > 0.05
                                              ? (editLayer.wordSpacing *
                                                  editLayer.scale.abs() *
                                                  _zoom)
                                              : null,
                                    ),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      filled: false,
                                      fillColor: Colors.transparent,
                                      hoverColor: Colors.transparent,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      contentPadding: EdgeInsets.zero,
                                      hintText: 'Type here...',
                                      hintStyle: TextStyle(color: Colors.white38),
                                    ),
                                    onChanged: (v) {
                                      _pushDebouncedTextUndo('Edit Text');
                                      _set(() {
                                        editLayer.text = v;
                                        editLayer.name = v.trim().isEmpty
                                            ? 'Text'
                                            : (v.trim().length > 20
                                                ? '${v.trim().substring(0, 19)}…'
                                                : v.trim());
                                        if (RegExp(r'[\u0600-\u06FF]').hasMatch(v)) {
                                          editLayer.isRtl = true;
                                        } else if (RegExp(r'[A-Za-z]').hasMatch(v)) {
                                          editLayer.isRtl = false;
                                        }
                                      });
                                      _scheduleCanvasTick();
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // 2. Independent Non-Clipping Floating Action Bar cleanly positioned above the text
                          Positioned(
                            left: barLeft,
                            top: barTop,
                            child: Container(
                              height: 30,
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(
                                color: _proBgHeader.withAlpha(246),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: _proBorder),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Colors.black54,
                                    blurRadius: 8,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  txtBarBtn('Select All', () {
                                    _textEditCtrl.selection = TextSelection(
                                      baseOffset: 0,
                                      extentOffset: _textEditCtrl.text.length,
                                    );
                                    _inlineCanvasTextFocusNode.requestFocus();
                                  }),
                                  Container(
                                      width: 1,
                                      height: 13,
                                      margin: const EdgeInsets.symmetric(
                                          horizontal: 2),
                                      color: _proBorder),
                                  txtBarBtn('Clear', () {
                                    _textEditCtrl.clear();
                                    _set(() {
                                      editLayer.text = '';
                                      editLayer.name = 'Text';
                                    });
                                    _inlineCanvasTextFocusNode.requestFocus();
                                  }),
                                  Container(
                                      width: 1,
                                      height: 13,
                                      margin: const EdgeInsets.symmetric(
                                          horizontal: 2),
                                      color: _proBorder),
                                  txtBarBtn(
                                    'Delete',
                                    () {
                                      _pushUndo('Delete Text Layer');
                                      _set(() {
                                        _layers.removeWhere(
                                            (l) => l.id == editLayer.id);
                                        _inlineEditingTextLayerId = null;
                                        if (_layers.isNotEmpty) {
                                          _setSingleLayerSelection(
                                              _layers.last.id);
                                        } else {
                                          _setSingleLayerSelection(null);
                                        }
                                      });
                                      _studioFocusNode.requestFocus();
                                      _scheduleCanvasTick();
                                    },
                                    danger: true,
                                  ),
                                  const SizedBox(width: 4),
                                  txtBarBtn(
                                    'Done',
                                    _commitInlineCanvasTextEditor,
                                    primary: true,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ];
                      }(),

                    // Lightweight Brush/Eraser Size Ring Overlay (All other tools use 0ms OS hardware cursor!)
                    // Live Photoshop Move Tool Rubber-Band Drag-Select Box (Works starting outside & inside canvas!)
                    // Direct Selection Multi-Anchor Marquee Box
                    if (_directSelMarqueeStart != null &&
                        _directSelMarqueeEnd != null)
                      Positioned.fromRect(
                        rect: Rect.fromPoints(
                            _directSelMarqueeStart!, _directSelMarqueeEnd!),
                        child: IgnorePointer(
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF38BDF8).withAlpha(34),
                              border: Border.all(
                                  color: const Color(0xFF38BDF8), width: 1.2),
                            ),
                          ),
                        ),
                      ),

                    if (_moveRubberBandStartScreen != null &&
                        _moveRubberBandEndScreen != null)
                      Builder(
                        builder: (_) {
                          final r = Rect.fromPoints(
                            _moveRubberBandStartScreen!,
                            _moveRubberBandEndScreen!,
                          );
                          return Positioned(
                            left: r.left,
                            top: r.top,
                            width: math.max(1.0, r.width),
                            height: math.max(1.0, r.height),
                            child: IgnorePointer(
                              child: Container(
                                decoration: BoxDecoration(
                                  color: _proAccent.withAlpha(36),
                                  border: Border.all(
                                    color: _proAccentLight,
                                    width: 1.2,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),

                    // Photoshop Navigator Mini-Map (Auto-appears when Zoom > 105% — Click/Drag to Pan Instantly!)
                    if (_showNavigatorMiniMap && _zoom > 1.05 && _layers.isNotEmpty)
                      Positioned(
                        left: 10,
                        bottom: 10,
                        child: _buildCanvasNavigatorMiniMap(),
                      ),

                    if (showCustomToolCursor)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _PsToolCursorPainter(
                                cursorNotifier: _cursorPosNotifier,
                                tool: _activeTool,
                                brushRadiusPx: (_brushSize * _zoom / 2.0)
                                    .clamp(3.0, 2000.0),
                                brushHardness: _brushHardness,
                                activeColor: _editingMask
                                    ? (_maskBrushReveal
                                        ? Colors.white
                                        : Colors.black)
                                    : _activeColor,
                                secondaryColor: _secondaryColor,
                                editingMask: _editingMask,
                                maskBrushReveal: _maskBrushReveal,
                                marqueeIsEllipse: _marqueeIsEllipse,
                                shapeKind: _activeTool == PsTool.frame
                                    ? _frameShapeKind
                                    : _newShapeKind,
                                zoomOutMode: _shiftHeld,
                                altDuplicateMode: _altHeld,
                                penCloseHover: _penHoverClosesPath,
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Photoshop-Style Top Selection Mode Bar (New | Add + | Subtract − | Intersect ∩ | Rect/Circle | Ctrl+D)
                    if (_activeTool == PsTool.marquee ||
                        _activeTool == PsTool.lasso ||
                        _hasActiveSelection)
                      Positioned(
                        top: 8,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: _proBgHeader.withAlpha(242),
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(color: _proBorder),
                              boxShadow: const [
                                BoxShadow(
                                    color: Colors.black54,
                                    blurRadius: 8,
                                    offset: Offset(0, 2)),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_activeTool == PsTool.marquee) ...[
                                  for (final shapeOpt in const [
                                    (false, Icons.crop_square_rounded, 'Rectangular Marquee'),
                                    (true, Icons.radio_button_unchecked_rounded, 'Elliptical / Circle Marquee'),
                                  ])
                                    Tooltip(
                                      message: shapeOpt.$3,
                                      child: InkWell(
                                        onTap: () => _set(() =>
                                            _marqueeIsEllipse = shapeOpt.$1),
                                        borderRadius: BorderRadius.circular(4),
                                        child: Container(
                                          width: 24,
                                          height: 22,
                                          margin:
                                              const EdgeInsets.only(right: 2),
                                          decoration: BoxDecoration(
                                            color: _marqueeIsEllipse ==
                                                    shapeOpt.$1
                                                ? _proAccent
                                                : Colors.transparent,
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: Icon(
                                            shapeOpt.$2,
                                            size: 14,
                                            color: _marqueeIsEllipse ==
                                                    shapeOpt.$1
                                                ? Colors.white
                                                : _proTextMuted,
                                          ),
                                        ),
                                      ),
                                    ),
                                  Container(
                                    width: 1,
                                    height: 16,
                                    margin: const EdgeInsets.symmetric(
                                        horizontal: 5),
                                    color: _proBorder,
                                  ),
                                ],
                                for (final bMode in const [
                                  ('new', Icons.check_box_outline_blank_rounded, 'New', 'New Selection (Replaces previous)'),
                                  ('add', Icons.add_box_outlined, 'Add +', 'Add to Selection (Union • Or hold Shift+Drag)'),
                                  ('subtract', Icons.indeterminate_check_box_outlined, 'Sub −', 'Subtract from Selection (Or hold Alt+Drag)'),
                                  ('intersect', Icons.join_inner_rounded, 'Int ∩', 'Intersect with Selection (Or hold Shift+Alt+Drag)'),
                                ])
                                  Tooltip(
                                    message: bMode.$4,
                                    child: InkWell(
                                      onTap: () => _set(() {
                                        _selectionBoolMode = bMode.$1;
                                        _statusText = 'Selection Mode: ${bMode.$4}';
                                      }),
                                      borderRadius: BorderRadius.circular(4),
                                      child: Container(
                                        height: 22,
                                        margin:
                                            const EdgeInsets.only(right: 2),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6),
                                        decoration: BoxDecoration(
                                          color: _selectionBoolMode == bMode.$1
                                              ? _proAccent
                                              : Colors.transparent,
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              bMode.$2,
                                              size: 13,
                                              color: _selectionBoolMode ==
                                                      bMode.$1
                                                  ? Colors.white
                                                  : _proTextMuted,
                                            ),
                                            const SizedBox(width: 3),
                                            Text(
                                              bMode.$3,
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                fontWeight:
                                                    _selectionBoolMode ==
                                                            bMode.$1
                                                        ? FontWeight.w700
                                                        : FontWeight.w500,
                                                color: _selectionBoolMode ==
                                                        bMode.$1
                                                    ? Colors.white
                                                    : _proTextMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                if (_hasActiveSelection) ...[
                                  Container(
                                    width: 1,
                                    height: 16,
                                    margin: const EdgeInsets.symmetric(
                                        horizontal: 5),
                                    color: _proBorder,
                                  ),
                                  Tooltip(
                                    message:
                                        'Inverse Selection (${_sc('select_inverse')})',
                                    child: InkWell(
                                      onTap: _invertActiveSelection,
                                      borderRadius: BorderRadius.circular(4),
                                      child: Container(
                                        height: 22,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6),
                                        decoration: BoxDecoration(
                                          color: _selectionInverted
                                              ? _proAccent.withAlpha(70)
                                              : _proBgControl,
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: const Center(
                                          child: Text('Inverse',
                                              style: TextStyle(
                                                  fontSize: 9.5,
                                                  color: _proText)),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Tooltip(
                                    message:
                                        'Deselect (${_sc('select_deselect')})',
                                    child: InkWell(
                                      onTap: _deselectAllSelections,
                                      borderRadius: BorderRadius.circular(4),
                                      child: Container(
                                        height: 22,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6),
                                        decoration: BoxDecoration(
                                          color: _proDanger.withAlpha(45),
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: Center(
                                          child: Text(
                                            'Deselect (${_sc('select_deselect')})',
                                            style: const TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w600,
                                              color: _proText,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),

                    // Live Close-Path Hint Pill when hovering over Starting Anchor Point!
                    if (_penHoverClosesPath && !_penPathClosed)
                      Positioned(
                        top: 10,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF065F46).withAlpha(235),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: const Color(0xFF34D399)),
                            ),
                            child: const Text(
                              'Click Starting Anchor Point to Close Shape',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Closed Path Quick Action Bar right at Top-Center of Canvas
                    if (_penPathClosed && _penNodes.length >= 3)
                      Positioned(
                        top: 10,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F172A).withAlpha(242),
                              borderRadius: BorderRadius.circular(16),
                              border:
                                  Border.all(color: const Color(0xFF22D3EE)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.check_circle_rounded,
                                    size: 13, color: Color(0xFF4ADE80)),
                                const SizedBox(width: 5),
                                const Text(
                                  'Shape Closed:',
                                  style: TextStyle(
                                    fontSize: 10.2,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: _convertPenPathToVectorShape,
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2.5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF06B6D4),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Text(
                                      'Create Shape',
                                      style: TextStyle(
                                        fontSize: 9.8,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.black,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                InkWell(
                                  onTap: () => _applyPathOrSelectionAsMask(
                                      keepInside: true),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2.5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF10B981),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Text(
                                      'Mask Subject',
                                      style: TextStyle(
                                        fontSize: 9.8,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.black,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                InkWell(
                                  onTap: _clearPenPath,
                                  child: const Icon(Icons.close_rounded,
                                      size: 14, color: Colors.white60),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                    // Active Mask Mode Indicator Pill at Top-Center of Canvas
                    if (_editingMask && _selectedLayer != null)
                      Positioned(
                        top: 10,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 11, vertical: 4.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F172A).withAlpha(238),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: _maskBrushReveal
                                    ? const Color(0xFF4ADE80)
                                    : const Color(0xFFF59E0B),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.masks_rounded,
                                  size: 13,
                                  color: _maskBrushReveal
                                      ? const Color(0xFF4ADE80)
                                      : const Color(0xFFFBBF24),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'MASK MODE (${_selectedLayer!.name}): ${_maskBrushReveal ? "WHITE = Reveal" : "BLACK = Hide/Erase"}  •  Press X to Swap',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                    // BUTTER-SMOOTH 240Hz ZERO-REBUILD BEFORE / AFTER SPLIT SLIDER OVERLAY
                    if (_splitCompareActive && _beforeCompareImage != null)
                      Positioned.fill(
                        child: LayoutBuilder(
                          builder: (_, box) {
                            final beforeLayerWidget = RepaintBoundary(
                              child: Transform.translate(
                                offset: Offset(
                                  (_viewportSize.width / 2) + _panOffset.dx,
                                  (_viewportSize.height / 2) + _panOffset.dy,
                                ),
                                child: Transform.scale(
                                  scale: _zoom,
                                  alignment: Alignment.topLeft,
                                  child: Transform.translate(
                                    offset: Offset(
                                        -_docWidth / 2.0, -_docHeight / 2.0),
                                    child: RawImage(
                                      image: _beforeCompareImage,
                                      width: _docWidth.toDouble(),
                                      height: _docHeight.toDouble(),
                                      fit: BoxFit.fill,
                                    ),
                                  ),
                                ),
                              ),
                            );

                            return ValueListenableBuilder<double>(
                              valueListenable: _splitCompareFracNotifier,
                              child: beforeLayerWidget,
                              builder: (_, frac, cachedBefore) {
                                final double minSplit =
                                    math.min<double>(20.0, box.maxWidth * 0.5);
                                final double divX = (frac * box.maxWidth)
                                    .clamp(
                                      minSplit,
                                      math.max<double>(
                                          minSplit, box.maxWidth - 20.0),
                                    )
                                    .toDouble();
                                return Stack(
                                  children: [
                                    // Left Clipped BEFORE Snapshot (GPU-cached child!)
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: ClipRect(
                                          clipper: _LeftSplitClipper(divX),
                                          child: cachedBefore!,
                                        ),
                                      ),
                                    ),
                                    // Wide Grab-Zone Vertical Split Line & Handle (driven by zero-lag top Listener!)
                                    Positioned(
                                      left: divX - 24,
                                      top: 0,
                                      bottom: 0,
                                      width: 48,
                                      child: MouseRegion(
                                        cursor: SystemMouseCursors.resizeColumn,
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            Container(
                                              width: 2.0,
                                              color: _proAccentLight,
                                            ),
                                            Container(
                                              width: 28,
                                              height: 28,
                                              decoration: BoxDecoration(
                                                color: _proBgHeader,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                    color: _proAccentLight,
                                                    width: 2.0),
                                                boxShadow: const [
                                                  BoxShadow(
                                                      color: Colors.black87,
                                                      blurRadius: 6),
                                                ],
                                              ),
                                              child: const Icon(
                                                Icons.compare_arrows_rounded,
                                                size: 15,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    // BEFORE Badge + 1-Click Refresh Snapshot Button
                                    Positioned(
                                      left: 12,
                                      top: 10,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withAlpha(185),
                                              borderRadius: BorderRadius.circular(5),
                                            ),
                                            child: const Text('BEFORE',
                                                style: TextStyle(
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFFFDE68A))),
                                          ),
                                          const SizedBox(width: 5),
                                          Tooltip(
                                            message: 'Snapshot current canvas as Before reference',
                                            child: InkWell(
                                              onTap: () =>
                                                  _captureBeforeCompareSnapshot(),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withAlpha(185),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                  border: Border.all(
                                                      color: _proBorder),
                                                ),
                                                child: const Text('Set Before',
                                                    style: TextStyle(
                                                        fontSize: 8.8,
                                                        color: _proTextMuted)),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    // AFTER Badge + Close Split Button
                                    Positioned(
                                      right: 12,
                                      top: 10,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withAlpha(185),
                                              borderRadius: BorderRadius.circular(5),
                                            ),
                                            child: const Text('AFTER',
                                                style: TextStyle(
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFF4ADE80))),
                                          ),
                                          const SizedBox(width: 5),
                                          InkWell(
                                            onTap: () => _set(() {
                                              _splitCompareActive = false;
                                              _isDraggingSplitDivider = false;
                                            }),
                                            child: Container(
                                              padding: const EdgeInsets.all(3),
                                              decoration: BoxDecoration(
                                                color: Colors.black.withAlpha(200),
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Icon(
                                                  Icons.close_rounded,
                                                  size: 13,
                                                  color: Colors.white),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                );
                              },
                            );
                          },
                        ),
                      ),

                    // SIMPLE PHOTOSHOP CONTEXTUAL TASKBAR (Includes Embedded Gemini AI Generate / Edit Prompt!)
                    Positioned(
                        left: 12,
                        right: 12,
                        bottom: 36,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.basic,
                          onEnter: (_) => _cursorPosNotifier.value = null,
                          child: Center(
                          child: _showContextualBar
                              ? SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: _buildContextualFloatingAiBar(th),
                                )
                              : InkWell(
                                  onTap: () =>
                                      _set(() => _showContextualBar = true),
                                  borderRadius: BorderRadius.circular(5),
                                  child: Container(
                                    height: 24,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                    decoration: BoxDecoration(
                                      color: _proBgHeader.withAlpha(220),
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(color: _proBorder),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.tune_rounded,
                                            size: 12, color: _proTextMuted),
                                        SizedBox(width: 4),
                                        Text('Quick Actions',
                                            style: TextStyle(
                                                fontSize: 9.5,
                                                color: _proTextMuted)),
                                      ],
                                    ),
                                  ),
                                ),
                          ),
                        ),
                      ),

                    // Bottom Compact Status Strip inside Canvas
                    Positioned(
                      left: 10,
                      bottom: 8,
                      right: 10,
                      child: Row(
                        children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: th.bgPanel.withAlpha(225),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: th.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_isBusy) ...[
                                    const SizedBox(
                                      width: 11,
                                      height: 11,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 1.8,
                                        color: Color(0xFF22D3EE),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  Flexible(
                                    child: Text(
                                      _statusText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ),
                                  if (_isBusy) ...[
                                    const SizedBox(width: 8),
                                    Tooltip(
                                      message: 'Cancel active AI task (Esc)',
                                      child: InkWell(
                                        onTap: _cancelActiveAiTask,
                                        borderRadius: BorderRadius.circular(8),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: _proDanger.withAlpha(220),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(Icons.close_rounded,
                                                  size: 11,
                                                  color: Colors.white),
                                              SizedBox(width: 3),
                                              Text(
                                                'Cancel',
                                                style: TextStyle(
                                                  fontSize: 9.4,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    if (!_showRulers) return viewportWidget;

    double snapGuideCoord(double raw, int maxDim) {
      final thresh = (8.0 / _zoom).clamp(3.0, 20.0);
      for (final target in [0.0, maxDim * 0.25, maxDim * 0.5, maxDim * 0.75, maxDim.toDouble()]) {
        if ((raw - target).abs() <= thresh) return target;
      }
      return raw;
    }

    // Wrap viewport with Full Photoshop-Style Top, Left & Bottom Interactive Rulers!
    // Pull Horizontal Guides from Top OR Bottom, and Vertical Guides from Left!
    return Column(
      children: [
        // TOP ROW: Origin Corner Box + Top Horizontal Pixel Ruler
        SizedBox(
          height: _rulerThickness,
          child: Row(
            children: [
              Tooltip(
                message:
                    'Click = Toggle Guides (Ctrl+;) • Double-Click = Add 50% Center Crosshair',
                child: GestureDetector(
                  onTap: () => _set(() => _showGuides = !_showGuides),
                  onDoubleTap: _addCenterCrosshairGuides,
                  child: Container(
                    width: _rulerThickness,
                    height: _rulerThickness,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E2433),
                      border: Border(
                        right: BorderSide(color: th.borderStrong),
                        bottom: BorderSide(color: th.borderStrong),
                      ),
                    ),
                    child: Icon(
                      Icons.straighten_rounded,
                      size: 7.0,
                      color: _showGuides
                          ? const Color(0xFF22D3EE)
                          : Colors.white38,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Tooltip(
                  message:
                      'Drag DOWN from Top Ruler to pull a Horizontal Guide • Double-click to add Guide',
                  waitDuration: const Duration(milliseconds: 900),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeRow,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onDoubleTap: _showAddNewGuideDialog,
                      onPanStart: (d) {
                        if (_lockGuides) {
                          _setStatus('Guides are locked — unlock to add/move.');
                          return;
                        }
                        final docPt = _screenToDoc(Offset(d.localPosition.dx, 0));
                        _set(() {
                          _showGuides = true;
                          _hGuides.add(docPt.dy.clamp(0.0, _docHeight.toDouble()));
                          _draggingGuide = (
                            isHorizontal: true,
                            index: _hGuides.length - 1,
                          );
                        });
                        _scheduleCanvasTick();
                      },
                      onPanUpdate: (d) {
                        if (_draggingGuide == null || !_draggingGuide!.isHorizontal) {
                          return;
                        }
                        final yInViewport = d.localPosition.dy - _rulerThickness;
                        final rawDoc = _screenToDoc(
                            Offset(d.localPosition.dx, yInViewport));
                        final snappedY = snapGuideCoord(rawDoc.dy, _docHeight);
                        final pct = ((snappedY / math.max(1, _docHeight)) * 100).round();
                        _set(() {
                          _hGuides[_draggingGuide!.index] = snappedY;
                          _statusText =
                              'Horizontal Guide: ${snappedY.round()}px ($pct%) — release to place';
                        });
                        _scheduleCanvasTick();
                      },
                      onPanEnd: (_) {
                        if (_draggingGuide != null && _draggingGuide!.isHorizontal) {
                          final idx = _draggingGuide!.index;
                          _set(() {
                            if (idx < _hGuides.length &&
                                (_hGuides[idx] < -12 ||
                                    _hGuides[idx] > _docHeight + 12)) {
                              _hGuides.removeAt(idx);
                            }
                            _draggingGuide = null;
                          });
                          _scheduleCanvasTick();
                        }
                      },
                      child: ClipRect(
                        child: Container(
                          width: double.infinity,
                          height: double.infinity,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1A202E),
                            border: Border(
                                bottom: BorderSide(color: th.borderStrong)),
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RepaintBoundary(
                                child: CustomPaint(
                                  size: Size.infinite,
                                  painter: _PsRulerPainter(
                                    isHorizontal: true,
                                    docSize: _docWidth,
                                    viewportSpan: _viewportSize.width,
                                    zoom: _zoom,
                                    panOffset: _panOffset.dx,
                                  ),
                                ),
                              ),
                              RepaintBoundary(
                                child: IgnorePointer(
                                  child: CustomPaint(
                                    size: Size.infinite,
                                    painter: _PsRulerTrackerPainter(
                                      isHorizontal: true,
                                      cursorNotifier: _cursorPosNotifier,
                                    ),
                                  ),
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
            ],
          ),
        ),

        // MIDDLE ROW: Left Vertical Pixel Ruler + Main Canvas Viewport
        Expanded(
          child: Row(
            children: [
              SizedBox(
                width: _rulerThickness,
                height: double.infinity,
                child: Tooltip(
                  message:
                      'Drag RIGHT from Left Ruler to pull a Vertical Guide • Double-click to add Guide',
                  waitDuration: const Duration(milliseconds: 900),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onDoubleTap: _showAddNewGuideDialog,
                      onPanStart: (d) {
                        if (_lockGuides) {
                          _setStatus('Guides are locked — unlock to add/move.');
                          return;
                        }
                        final docPt = _screenToDoc(Offset(0, d.localPosition.dy));
                        _set(() {
                          _showGuides = true;
                          _vGuides.add(docPt.dx.clamp(0.0, _docWidth.toDouble()));
                          _draggingGuide = (
                            isHorizontal: false,
                            index: _vGuides.length - 1,
                          );
                        });
                        _scheduleCanvasTick();
                      },
                      onPanUpdate: (d) {
                        if (_draggingGuide == null || _draggingGuide!.isHorizontal) {
                          return;
                        }
                        final xInViewport = d.localPosition.dx - _rulerThickness;
                        final rawDoc = _screenToDoc(
                            Offset(xInViewport, d.localPosition.dy));
                        final snappedX = snapGuideCoord(rawDoc.dx, _docWidth);
                        final pct = ((snappedX / math.max(1, _docWidth)) * 100).round();
                        _set(() {
                          _vGuides[_draggingGuide!.index] = snappedX;
                          _statusText =
                              'Vertical Guide: ${snappedX.round()}px ($pct%) — release to place';
                        });
                        _scheduleCanvasTick();
                      },
                      onPanEnd: (_) {
                        if (_draggingGuide != null && !_draggingGuide!.isHorizontal) {
                          final idx = _draggingGuide!.index;
                          _set(() {
                            if (idx < _vGuides.length &&
                                (_vGuides[idx] < -12 ||
                                    _vGuides[idx] > _docWidth + 12)) {
                              _vGuides.removeAt(idx);
                            }
                            _draggingGuide = null;
                          });
                          _scheduleCanvasTick();
                        }
                      },
                      child: ClipRect(
                        child: Container(
                          width: double.infinity,
                          height: double.infinity,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1A202E),
                            border: Border(
                                right: BorderSide(color: th.borderStrong)),
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RepaintBoundary(
                                child: CustomPaint(
                                  size: Size.infinite,
                                  painter: _PsRulerPainter(
                                    isHorizontal: false,
                                    docSize: _docHeight,
                                    viewportSpan: _viewportSize.height,
                                    zoom: _zoom,
                                    panOffset: _panOffset.dy,
                                  ),
                                ),
                              ),
                              RepaintBoundary(
                                child: IgnorePointer(
                                  child: CustomPaint(
                                    size: Size.infinite,
                                    painter: _PsRulerTrackerPainter(
                                      isHorizontal: false,
                                      cursorNotifier: _cursorPosNotifier,
                                    ),
                                  ),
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
              Expanded(child: viewportWidget),
            ],
          ),
        ),

        // BOTTOM GUIDE-PULL RULER STRIP (Ultra-Slim 6px!)
        SizedBox(
          height: 6,
          child: Row(
            children: [
              Container(
                width: _rulerThickness,
                height: 6,
                decoration: BoxDecoration(
                  color: const Color(0xFF1E2433),
                  border: Border(
                    top: BorderSide(color: th.border),
                    right: BorderSide(color: th.borderStrong),
                  ),
                ),
              ),
              Expanded(
                child: Tooltip(
                  message: 'Drag UP from Bottom Ruler to pull a Horizontal Guide',
                  waitDuration: const Duration(milliseconds: 900),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeRow,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (d) {
                        if (_lockGuides) {
                          _setStatus('Guides are locked — unlock to add/move.');
                          return;
                        }
                        final docPt = _screenToDoc(
                            Offset(d.localPosition.dx, _viewportSize.height));
                        _set(() {
                          _showGuides = true;
                          _hGuides.add(docPt.dy.clamp(0.0, _docHeight.toDouble()));
                          _draggingGuide = (
                            isHorizontal: true,
                            index: _hGuides.length - 1,
                          );
                        });
                        _scheduleCanvasTick();
                      },
                      onPanUpdate: (d) {
                        if (_draggingGuide == null || !_draggingGuide!.isHorizontal) {
                          return;
                        }
                        final yInViewport = _viewportSize.height + d.localPosition.dy;
                        final rawDoc = _screenToDoc(
                            Offset(d.localPosition.dx, yInViewport));
                        final snappedY = snapGuideCoord(rawDoc.dy, _docHeight);
                        final pct = ((snappedY / math.max(1, _docHeight)) * 100).round();
                        _set(() {
                          _hGuides[_draggingGuide!.index] = snappedY;
                          _statusText =
                              'Horizontal Guide: ${snappedY.round()}px ($pct%) — release to place';
                        });
                        _scheduleCanvasTick();
                      },
                      onPanEnd: (_) {
                        if (_draggingGuide != null && _draggingGuide!.isHorizontal) {
                          final idx = _draggingGuide!.index;
                          _set(() {
                            if (idx < _hGuides.length &&
                                (_hGuides[idx] < -12 ||
                                    _hGuides[idx] > _docHeight + 12)) {
                              _hGuides.removeAt(idx);
                            }
                            _draggingGuide = null;
                          });
                          _scheduleCanvasTick();
                        }
                      },
                      child: ClipRect(
                        child: Container(
                          width: double.infinity,
                          height: double.infinity,
                          decoration: BoxDecoration(
                            color: const Color(0xFF151B28),
                            border: Border(top: BorderSide(color: th.border)),
                          ),
                          child: RepaintBoundary(
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: _PsRulerPainter(
                                isHorizontal: true,
                                docSize: _docWidth,
                                viewportSpan: _viewportSize.width,
                                zoom: _zoom,
                                panOffset: _panOffset.dx,
                                compactBottom: true,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }


  Widget _buildContextualFloatingAiBar(StudioThemePalette th) {
    final hasSelection = (_selectionRect != null &&
            _selectionRect!.width.abs() > 4 &&
            _selectionRect!.height.abs() > 4) ||
        _lassoPoints.length >= 3 ||
        _patchPolyPoints.length >= 3 ||
        _wandResult != null ||
        _penNodes.length >= 3;
    final sel = _selectedLayer;
    final isText = sel != null && sel.type == 'text';
    final hasKey = AiToolsService.geminiApiKey.trim().isNotEmpty;

    Widget btn(String label, IconData icon, VoidCallback? onTap,
        {bool primary = false}) {
      return InkWell(
        onTap: _isBusy ? null : onTap,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: primary ? _proAccent : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(icon,
                  size: 12.5, color: primary ? Colors.white : _proTextMuted),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10.2,
                  fontWeight: primary ? FontWeight.w600 : FontWeight.w500,
                  color: primary ? Colors.white : _proText,
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget modeTab(String id, String label, String tip) {
      final active = _ctxAiMode == id;
      return Tooltip(
        message: tip,
        child: InkWell(
          onTap: () => _set(() => _ctxAiMode = id),
          borderRadius: BorderRadius.circular(4),
          child: Container(
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            decoration: BoxDecoration(
              color: active ? _proAccent : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Center(
              widthFactor: 1.0,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 9.6,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? Colors.white : _proTextMuted,
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget vSep() => Container(
          width: 1,
          height: 14,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          color: _proBorder,
        );

    Widget sampleModePill() => PopupMenuButton<String>(
          tooltip:
              'Photoshop Sample Mode (Current Layer / Current & Below / All Layers)',
          color: _proBgPanel,
          onSelected: (v) {
            if (v == 'toggle_new_layer') {
              _set(() {
                _retouchOutputNewLayer = !_retouchOutputNewLayer;
                _statusText = _retouchOutputNewLayer
                    ? 'Non-Destructive Output to New Layer: ON'
                    : 'Non-Destructive Output to New Layer: OFF';
              });
            } else {
              _set(() {
                _retouchSampleMode = v;
                _statusText =
                    'Sample Mode: ${_retouchSampleModeLabel(v)} (Remove, Healing, Patch, Clone & Content-Aware)';
              });
            }
          },
          itemBuilder: (_) => [
            CheckedPopupMenuItem<String>(
              value: 'current',
              checked: _retouchSampleMode == 'current',
              height: 30,
              child: const Text('Sample: Current Layer',
                  style: TextStyle(fontSize: 10.8, color: _proText)),
            ),
            CheckedPopupMenuItem<String>(
              value: 'current_below',
              checked: _retouchSampleMode == 'current_below',
              height: 30,
              child: const Text('Sample: Current & Below',
                  style: TextStyle(fontSize: 10.8, color: _proText)),
            ),
            CheckedPopupMenuItem<String>(
              value: 'all',
              checked: _retouchSampleMode == 'all',
              height: 30,
              child: const Text('Sample: All Layers',
                  style: TextStyle(fontSize: 10.8, color: _proText)),
            ),
            const PopupMenuDivider(height: 6),
            CheckedPopupMenuItem<String>(
              value: 'toggle_new_layer',
              checked: _retouchOutputNewLayer,
              height: 30,
              child: const Text('Output to New Layer (Non-Destructive)',
                  style: TextStyle(fontSize: 10.5, color: _proAccentLight)),
            ),
          ],
          child: Container(
            height: 24,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            decoration: BoxDecoration(
              color: _proBgControl,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: _proBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.layers_outlined,
                    size: 12, color: _proAccentLight),
                const SizedBox(width: 4),
                Text(
                  'Sample: ${_retouchSampleModeShort()}${_retouchOutputNewLayer ? " +New" : ""}',
                  style: const TextStyle(
                    fontSize: 9.8,
                    fontWeight: FontWeight.w600,
                    color: _proText,
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(Icons.arrow_drop_down_rounded,
                    size: 14, color: _proTextMuted),
              ],
            ),
          ),
        );

    // EXPANDED AI PROMPT MODE (Free/Cloud Text-to-Image | Gemini Edit | Offline FX right in Contextual Bar!)
    if (_ctxAiPromptOpen) {
      final genProv = AiImageService.freeGenSettings.selectedProvider;
      final genShort = FreeImageGenSettings.shortLabelFor(genProv);
      final hint = switch (_ctxAiMode) {
        'generate' => 'Describe image to generate FREE via $genShort (EN / Urdu)...',
        'fx' => 'Quick FX: e.g. "blur bg", "warm cinematic", "upscale 2x"...',
        _ => hasSelection
            ? 'Describe what to generate inside selection (Gemini AI)...'
            : 'Describe how to edit this image with Gemini (EN / Urdu)...',
      };
      final runLabel = _ctxAiMode == 'generate'
          ? 'Generate'
          : (_ctxAiMode == 'fx' ? 'Apply' : 'Edit');

      return Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: _proBgHeader.withAlpha(248),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: _proAccent.withAlpha(155)),
          boxShadow: const [
            BoxShadow(
                color: Colors.black54, blurRadius: 12, offset: Offset(0, 3)),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Tooltip(
              message: 'Back to Quick Tools',
              child: InkWell(
                onTap: () => _set(() => _ctxAiPromptOpen = false),
                borderRadius: BorderRadius.circular(4),
                child: const SizedBox(
                  width: 24,
                  height: 24,
                  child: Icon(Icons.arrow_back_rounded,
                      size: 14.5, color: _proTextMuted),
                ),
              ),
            ),
            const SizedBox(width: 3),
            // 3 Clear Modes: Generate (New Image) | Edit (Current Canvas/Selection) | FX (Offline)
            Container(
              height: 24,
              padding: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                color: _proBgCard,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: _proBorder),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  modeTab('generate', 'Generate',
                      'Generate a brand-new image layer with Gemini AI'),
                  modeTab('edit', 'Edit',
                      'Edit current image or selected area with Gemini AI'),
                  modeTab('fx', 'FX',
                      'Fast offline color, blur & cutout commands (no API key needed)'),
                ],
              ),
            ),
            const SizedBox(width: 7),
            SizedBox(
              width: 270,
              height: 26,
              child: TextField(
                controller: _aiCmdCtrl,
                focusNode: _aiCmdFocusNode,
                style: const TextStyle(fontSize: 10.8, color: _proText),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: _proBgCard,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  hintText: hint,
                  hintStyle: const TextStyle(fontSize: 9.8, color: _proTextDim),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(4),
                    borderSide: const BorderSide(color: _proBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(4),
                    borderSide: const BorderSide(color: _proBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(4),
                    borderSide: const BorderSide(color: _proAccent),
                  ),
                ),
                onSubmitted: (_) => _runContextualAiPrompt(),
              ),
            ),
            const SizedBox(width: 6),
            if (_ctxAiMode == 'generate') ...[
              Container(
                height: 24,
                padding: const EdgeInsets.symmetric(horizontal: 5),
                decoration: BoxDecoration(
                  color: _proBgCard,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: _proBorder),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: genProv,
                    isDense: true,
                    dropdownColor: _proBgPanel,
                    icon: const Icon(Icons.arrow_drop_down_rounded,
                        size: 14, color: _proTextMuted),
                    style: const TextStyle(
                        fontSize: 9.4, fontWeight: FontWeight.w600, color: _proText),
                    items: [
                      for (final pItem in FreeImageGenSettings.providers)
                        DropdownMenuItem<String>(
                          value: pItem.id,
                          child: Text(pItem.shortLabel,
                              style: const TextStyle(fontSize: 9.6)),
                        ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      final cur = AiImageService.freeGenSettings;
                      AiImageService.saveFreeGenSettings(
                        cur.copyWith(selectedProvider: v),
                      );
                      _set(() {
                        _statusText =
                            'AI Generator set to ${FreeImageGenSettings.labelFor(v)}';
                      });
                    },
                  ),
                ),
              ),
              const SizedBox(width: 4),
              // Direct 1-Click Local Model Downloader right in Contextual Bar!
              if (genProv == 'local_sd_cpp' &&
                  !AiImageService.isModelInstalled('local_sd_cpp'))
                Tooltip(
                  message: _downloadingModelId == 'local_sd_cpp'
                      ? 'Downloading SD-Turbo Offline Model... Click to cancel'
                      : 'Download SD-Turbo Offline Model (~2.1 GB) to your PC',
                  child: InkWell(
                    onTap: _downloadingModelId == 'local_sd_cpp'
                        ? AiImageService.cancelActiveTask
                        : () => _downloadOfflineAiModel('local_sd_cpp'),
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      height: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: BoxDecoration(
                        color: _downloadingModelId == 'local_sd_cpp'
                            ? _proDanger.withAlpha(220)
                            : const Color(0xFF059669),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _downloadingModelId == 'local_sd_cpp'
                                ? Icons.stop_rounded
                                : Icons.download_rounded,
                            size: 12.5,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _downloadingModelId == 'local_sd_cpp'
                                ? '${(_modelDownloadProgress * 100).round()}%'
                                : 'Download Model',
                            style: const TextStyle(
                              fontSize: 9.4,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                Tooltip(
                  message: 'Download / Manage Local Offline AI Models (SD-Turbo, Upscaler, Cutout)',
                  child: InkWell(
                    onTap: _showOfflineModelsManagerDialog,
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      height: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: _proBgControl,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: _proBorder),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.download_for_offline_outlined,
                              size: 12.5, color: Color(0xFF34D399)),
                          SizedBox(width: 3),
                          Text(
                            'Models',
                            style: TextStyle(
                              fontSize: 9.2,
                              fontWeight: FontWeight.w600,
                              color: _proText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 5),
            ],
            if (_isBusy)
              Tooltip(
                message: 'Cancel active AI request (Esc)',
                child: InkWell(
                  onTap: _cancelActiveAiTask,
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    height: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    decoration: BoxDecoration(
                      color: _proDanger,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.stop_circle_outlined,
                            size: 13, color: Colors.white),
                        SizedBox(width: 5),
                        Text(
                          'Cancel',
                          style: TextStyle(
                            fontSize: 10.2,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              btn(
                runLabel,
                Icons.auto_awesome_rounded,
                _runContextualAiPrompt,
                primary: true,
              ),
            const SizedBox(width: 4),
            Tooltip(
              message: 'AI Provider Settings (Free Pollinations, HF Token, Local Server, Gemini Key)',
              child: InkWell(
                onTap: _showAiProviderSettingsDialog,
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  height: 24,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: _proBgControl,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: (!hasKey && (_ctxAiMode == 'edit' || genProv == 'gemini'))
                          ? const Color(0xFFF59E0B).withAlpha(160)
                          : _proBorder,
                    ),
                  ),
                  child: const Icon(Icons.tune_rounded,
                      size: 12.5, color: _proAccentLight),
                ),
              ),
            ),
            vSep(),
            Tooltip(
              message: 'Hide Contextual Bar',
              child: InkWell(
                onTap: () => _set(() {
                  _ctxAiPromptOpen = false;
                  _showContextualBar = false;
                }),
                borderRadius: BorderRadius.circular(4),
                child: const SizedBox(
                  width: 22,
                  height: 22,
                  child: Icon(Icons.close_rounded,
                      size: 13.5, color: _proTextDim),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // COMPACT QUICK-ACTION CONTEXTUAL BAR (Single Clean Row!)
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: _proBgHeader.withAlpha(242),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: _proBorder),
        boxShadow: const [
          BoxShadow(
              color: Colors.black45, blurRadius: 10, offset: Offset(0, 3)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_transformSessionActive) ...[
            if (_pendingPlaceTotal > 1) ...[
              Container(
                height: 24,
                padding: const EdgeInsets.symmetric(horizontal: 7),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _proAccent.withAlpha(55),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: _proAccentLight),
                ),
                child: Text(
                  'Placing $_pendingPlaceCurrent / $_pendingPlaceTotal',
                  style: const TextStyle(
                    fontSize: 9.8,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 5),
            ],
            InkWell(
              onTap: () => _commitTransformSession(hideHandles: true),
              borderRadius: BorderRadius.circular(4),
              child: Container(
                height: 24,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF16A34A),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.check_rounded, size: 14, color: Colors.white),
                    const SizedBox(width: 4),
                    Text(
                      _pendingPlaceQueue.isNotEmpty
                          ? 'Place & Next (Enter)'
                          : 'Done (Enter)',
                      style: const TextStyle(
                        fontSize: 10.4,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_pendingPlaceQueue.isNotEmpty) ...[
              const SizedBox(width: 4),
              btn(
                'Place All (${_pendingPlaceQueue.length})',
                Icons.bolt_rounded,
                _placeAllRemainingQueuedImages,
                primary: true,
              ),
            ],
            const SizedBox(width: 4),
            btn(
              (_transformSessionIsPlace && _pendingPlaceQueue.isNotEmpty)
                  ? 'Skip (Esc)'
                  : 'Cancel (Esc)',
              Icons.close_rounded,
              _cancelTransformSession,
            ),
            if (_pendingPlaceQueue.isNotEmpty)
              btn('Stop Queue', Icons.stop_circle_outlined, _stopPlaceQueue),
            vSep(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                sel != null
                    ? '${_getEffectiveLayerBoxSize(sel).width.round()}×${_getEffectiveLayerBoxSize(sel).height.round()}px • ${sel.rotationDeg.round()}° • Shift = Free Stretch'
                    : 'Shift = Free Stretch • Enter = Commit',
                style: const TextStyle(
                  fontSize: 9.6,
                  fontFamily: 'Consolas',
                  color: _proTextMuted,
                ),
              ),
            ),
          ] else if (_layers.isEmpty) ...[
            btn(
              'AI Generate',
              Icons.auto_awesome_rounded,
              () {
                _set(() {
                  _ctxAiMode = 'generate';
                  _ctxAiPromptOpen = true;
                });
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _aiCmdFocusNode.requestFocus();
                });
              },
              primary: true,
            ),
            vSep(),
            btn('Open Image', Icons.add_photo_alternate_outlined,
                _pickAndImportImage),
            btn(
              'Add Text',
              Icons.title_rounded,
              () => _addTextLayerAt(Offset(_docWidth / 2.0, _docHeight / 2.0)),
            ),
          ] else if (_activeTool == PsTool.removeTool) ...[
            if (_removeToolStrokes.isNotEmpty) ...[
              btn(
                '✓ Apply Remove (${_removeToolStrokes.length})',
                Icons.auto_fix_high_rounded,
                _applyPendingRemoveToolStrokes,
                primary: true,
              ),
              btn(
                'Clear',
                Icons.close_rounded,
                () {
                  _set(() => _removeToolStrokes.clear());
                  _scheduleCanvasTick();
                },
              ),
              vSep(),
            ],
            btn(
              _removeAfterEachStroke ? 'Each Stroke: ON' : 'Multi-Stroke Mode',
              _removeAfterEachStroke
                  ? Icons.flash_on_rounded
                  : Icons.layers_outlined,
              () => _set(
                  () => _removeAfterEachStroke = !_removeAfterEachStroke),
              primary: _removeToolStrokes.isEmpty,
            ),
            vSep(),
            btn(
              switch (_removeEngineMode) {
                'ai' => 'Engine: AI Remove',
                'offline' => 'Engine: Offline Fast',
                _ => 'Engine: Auto',
              },
              Icons.tune_rounded,
              () {
                _set(() {
                  _removeEngineMode = switch (_removeEngineMode) {
                    'auto' => 'offline',
                    'offline' => 'ai',
                    _ => 'auto',
                  };
                });
              },
            ),
            btn(
              _removeAutoCloseLoop ? 'Auto-Loop: ON' : 'Auto-Loop: OFF',
              Icons.all_out_rounded,
              () => _set(() => _removeAutoCloseLoop = !_removeAutoCloseLoop),
            ),
            vSep(),
            sampleModePill(),
          ] else if (_activeTool == PsTool.spotHealing ||
              _activeTool == PsTool.healingBrush ||
              _activeTool == PsTool.patchTool ||
              _activeTool == PsTool.contentAwareMove ||
              _activeTool == PsTool.cloneStamp) ...[
            sampleModePill(),
            vSep(),
            if (hasSelection) ...[
              btn(
                'Content-Aware Fill',
                Icons.auto_fix_high_rounded,
                _handleContentAwareFill,
                primary: true,
              ),
              vSep(),
            ],
            btn(
              'New Empty Layer',
              Icons.add_box_outlined,
              _addNewEmptyLayer,
            ),
          ] else if (hasSelection) ...[
            btn(
              'Content-Aware Fill',
              Icons.auto_fix_high_rounded,
              _handleContentAwareFill,
              primary: true,
            ),
            const SizedBox(width: 4),
            sampleModePill(),
            vSep(),
            btn(
              'AI Fill / Edit',
              Icons.auto_awesome_rounded,
              () {
                _set(() {
                  _ctxAiMode = 'edit';
                  _ctxAiPromptOpen = true;
                });
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _aiCmdFocusNode.requestFocus();
                });
              },
            ),
            btn('Mask', Icons.masks_outlined,
                () => _applyPathOrSelectionAsMask(keepInside: true)),
          ] else if (_isFrameLayer(sel)) ...[
            btn(
              'Place Photo in Frame',
              Icons.add_photo_alternate_outlined,
              () => _placePhotoIntoSelectedFrame(sel),
              primary: true,
            ),
            if (_layers.any(
                (l) => l.type == 'image' && l.decodedImage != null)) ...[
              vSep(),
              btn(
                'Use Canvas Image',
                Icons.layers_outlined,
                () => _clipExistingImageIntoFrame(sel!),
              ),
            ],
          ] else if (isText) ...[
            btn(
              'Edit Text',
              Icons.edit_outlined,
              () => _openInlineCanvasTextEditor(sel, selectAll: true),
              primary: true,
            ),
            vSep(),
            btn('AI Prompt', Icons.auto_awesome_outlined, () {
              _set(() {
                _ctxAiMode = 'generate';
                _ctxAiPromptOpen = true;
              });
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _aiCmdFocusNode.requestFocus();
              });
            }),
            btn('Behind Subject', Icons.flip_to_back_rounded,
                _handleAiTextBehindSubject),
            PopupMenuButton<String>(
              tooltip: 'More Text Actions',
              color: _proBgPanel,
              onSelected: (v) {
                if (v == 'titles') _handleAiThumbnailAssistant();
                if (v == 'contrast') {
                  _set(() {
                    sel.textColor = const Color(0xFFFACC15);
                    sel.strokeColor = Colors.black;
                    sel.strokeWidth = 6.0;
                    sel.dropShadowEnabled = true;
                  });
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'titles',
                  height: 30,
                  child: Text('AI Viral Titles',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
                PopupMenuItem(
                  value: 'contrast',
                  height: 30,
                  child: Text('Auto High Contrast',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
              ],
              child: const SizedBox(
                width: 24,
                height: 24,
                child: Icon(Icons.more_horiz_rounded,
                    size: 15, color: _proTextMuted),
              ),
            ),
          ] else ...[
            btn(
              'AI Generate / Edit',
              Icons.auto_awesome_rounded,
              () {
                _set(() {
                  _ctxAiMode = 'edit';
                  _ctxAiPromptOpen = true;
                });
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _aiCmdFocusNode.requestFocus();
                });
              },
              primary: true,
            ),
            vSep(),
            btn('Remove BG', Icons.auto_fix_high_rounded,
                _handleRemoveBackgroundOnSelected),
            btn('Select Subject', Icons.ads_click_rounded,
                _handleAiSmartSelect),
            PopupMenuButton<String>(
              tooltip: 'More AI Tools',
              color: _proBgPanel,
              onSelected: (v) {
                if (v == 'upscale2') _handleAiUpscale(2);
                if (v == 'behind') _handleAiTextBehindSubject();
                if (v == 'relight') _handleAiLowLightRelight();
                if (v == 'studiobg') _handleAiStudioBackground();
                if (v == 'apikey') _showGeminiKeyDialog();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'upscale2',
                  height: 30,
                  child: Text('Upscale 2x (HD)',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
                PopupMenuItem(
                  value: 'relight',
                  height: 30,
                  child: Text('Auto Studio Relight',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
                PopupMenuItem(
                  value: 'behind',
                  height: 30,
                  child: Text('Text Behind Subject',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
                PopupMenuItem(
                  value: 'studiobg',
                  height: 30,
                  child: Text('Generate Studio BG',
                      style: TextStyle(fontSize: 11, color: _proText)),
                ),
                PopupMenuItem(
                  value: 'apikey',
                  height: 30,
                  child: Text('Gemini API Key Settings',
                      style: TextStyle(fontSize: 11, color: _proAccentLight)),
                ),
              ],
              child: const SizedBox(
                width: 24,
                height: 24,
                child: Icon(Icons.more_horiz_rounded,
                    size: 15, color: _proTextMuted),
              ),
            ),
          ],
          vSep(),
          Tooltip(
            message: 'Hide Contextual Bar',
            child: InkWell(
              onTap: () => _set(() => _showContextualBar = false),
              borderRadius: BorderRadius.circular(4),
              child: const SizedBox(
                width: 22,
                height: 22,
                child: Icon(Icons.close_rounded,
                    size: 13.5, color: _proTextDim),
              ),
            ),
          ),
        ],
      ),
    );
  }

}
