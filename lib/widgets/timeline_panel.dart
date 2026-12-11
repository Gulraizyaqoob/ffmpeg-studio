import 'package:flutter/material.dart';
import '../models/editor_models.dart';
import '../services/ffmpeg_service.dart';

class TimelinePanel extends StatelessWidget {
  final List<VideoClipItem> clips;
  final String? selectedClipId;
  final String selectedClipTarget; // 'video' or 'audio'
  final List<TimelineLayer> layers;
  final String? selectedLayerId;
  final String? previewPath;
  final Duration currentPos;
  final Duration totalDur;
  final double totalSec;
  final bool isPlaying;
  final bool isProcessing;
  final double pixelsPerSecond;
  final String selectedTransition;

  final bool canUndo;
  final bool canRedo;
  final bool autoDucking;

  final VoidCallback onPlayPause;
  final VoidCallback onBladeSplit;
  final void Function(String type) onAddLayer;
  final void Function(String shapeType) onAddShape;
  final VoidCallback onExportTimeline;
  final void Function(double val) onZoomChanged;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final void Function(double sec) onSeek;
  final void Function(VideoClipItem clip, String target) onSelectClip;
  final void Function(VideoClipItem clip) onToggleClipLink;
  final void Function(VideoClipItem clip) onDeleteClip;
  final void Function(VideoClipItem clip) onDeleteClipAudio;
  final void Function(TimelineLayer layer) onSelectLayer;
  final void Function(int idx) onToggleVisibility;
  final void Function(int idx) onDeleteLayer;
  final VoidCallback onLayerChanged;

  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final VoidCallback onSaveProject;
  final VoidCallback onLoadProject;
  final void Function(bool val) onToggleAutoDucking;

  const TimelinePanel({
    super.key,
    required this.clips,
    required this.selectedClipId,
    required this.selectedClipTarget,
    required this.layers,
    required this.selectedLayerId,
    required this.previewPath,
    required this.currentPos,
    required this.totalDur,
    required this.totalSec,
    required this.isPlaying,
    required this.isProcessing,
    required this.pixelsPerSecond,
    required this.selectedTransition,
    required this.canUndo,
    required this.canRedo,
    required this.autoDucking,
    required this.onPlayPause,
    required this.onBladeSplit,
    required this.onAddLayer,
    required this.onAddShape,
    required this.onExportTimeline,
    required this.onZoomChanged,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onSeek,
    required this.onSelectClip,
    required this.onToggleClipLink,
    required this.onDeleteClip,
    required this.onDeleteClipAudio,
    required this.onSelectLayer,
    required this.onToggleVisibility,
    required this.onDeleteLayer,
    required this.onLayerChanged,
    required this.onUndo,
    required this.onRedo,
    required this.onSaveProject,
    required this.onLoadProject,
    required this.onToggleAutoDucking,
  });

  String _formatDuration(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final mins = two(d.inMinutes.remainder(60));
    final secs = two(d.inSeconds.remainder(60));
    return d.inHours > 0 ? '${two(d.inHours)}:$mins:$secs' : '$mins:$secs';
  }

  Widget _divider() => Container(
        width: 1,
        height: 20,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        color: Colors.white.withAlpha(22),
      );

  @override
  Widget build(BuildContext context) {
    const double trackHeaderWidth = 185.0;
    const double trackHeight = 44.0;
    final hasVideos = clips.isNotEmpty;
    final currentSec = currentPos.inMilliseconds / 1000.0;
    final timelineWidth = (totalSec * pixelsPerSecond).clamp(900.0, 25000.0);
    final playheadX = (currentSec * pixelsPerSecond).clamp(0.0, timelineWidth);

    // Visual overlays (text, image, shape) above V1; extra audio layers at bottom below A1
    final visualEntries = layers
        .asMap()
        .entries
        .where((e) => e.value.type != 'audio')
        .toList()
        .reversed
        .toList();
    final audioEntries = layers
        .asMap()
        .entries
        .where((e) => e.value.type == 'audio')
        .toList();

    final zoomPct = ((pixelsPerSecond / 24.0) * 100).round();

    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF151E32),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withAlpha(18)),
      ),
      child: Column(
        children: [
          // Top Timeline Toolbar
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(14)),
              border: Border(
                  bottom: BorderSide(color: Colors.white.withAlpha(18))),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Play / Pause (Space)',
                    icon: Icon(
                      isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: const Color(0xFF06B6D4),
                      size: 20,
                    ),
                    onPressed: hasVideos ? onPlayPause : null,
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Undo (Ctrl + Z)',
                    icon: Icon(
                      Icons.undo_rounded,
                      size: 18,
                      color: canUndo ? Colors.white : Colors.white24,
                    ),
                    onPressed: (!isProcessing && canUndo) ? onUndo : null,
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Redo (Ctrl + Y)',
                    icon: Icon(
                      Icons.redo_rounded,
                      size: 18,
                      color: canRedo ? Colors.white : Colors.white24,
                    ),
                    onPressed: (!isProcessing && canRedo) ? onRedo : null,
                  ),
                  _divider(),
                  InkWell(
                    onTap: (isProcessing || !hasVideos) ? null : onBladeSplit,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF06B6D4), Color(0xFFA855F7)],
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.content_cut_rounded,
                              size: 14, color: Colors.white),
                          SizedBox(width: 5),
                          Text('Blade / Split',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  PopupMenuButton<String>(
                    enabled: !isProcessing,
                    onSelected: onAddLayer,
                    color: const Color(0xFF151E32),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                          value: 'text',
                          child: Row(children: [
                            Icon(Icons.title_rounded,
                                size: 16, color: Color(0xFFA855F7)),
                            SizedBox(width: 8),
                            Text('Add Text Track (V2+)'),
                          ])),
                      PopupMenuItem(
                          value: 'image',
                          child: Row(children: [
                            Icon(Icons.image_rounded,
                                size: 16, color: Color(0xFF06B6D4)),
                            SizedBox(width: 8),
                            Text('Add Image / Logo Track (V2+)'),
                          ])),
                      PopupMenuItem(
                          value: 'audio',
                          child: Row(children: [
                            Icon(Icons.audiotrack_rounded,
                                size: 16, color: Colors.greenAccent),
                            SizedBox(width: 8),
                            Text('Add Audio Track (Bottom A2+)'),
                          ])),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF151E32),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: const Color(0xFF06B6D4).withAlpha(110)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.layers_rounded,
                              size: 14, color: Color(0xFF06B6D4)),
                          SizedBox(width: 5),
                          Text('+ Add Layer',
                              style: TextStyle(
                                  fontSize: 11.5, color: Colors.white)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // NEW SHAPES TOOL (Replaces Auto-Duck in Toolbar)
                  PopupMenuButton<String>(
                    enabled: !isProcessing,
                    tooltip: 'Add Shape Overlay (Rectangle, Circle, Rounded, Line)',
                    onSelected: onAddShape,
                    color: const Color(0xFF151E32),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                          value: 'rectangle',
                          child: Row(children: [
                            Icon(Icons.crop_square_rounded,
                                size: 16, color: Colors.amberAccent),
                            SizedBox(width: 8),
                            Text('Rectangle Box'),
                          ])),
                      PopupMenuItem(
                          value: 'circle',
                          child: Row(children: [
                            Icon(Icons.circle_outlined,
                                size: 16, color: Colors.amberAccent),
                            SizedBox(width: 8),
                            Text('Circle / Badge'),
                          ])),
                      PopupMenuItem(
                          value: 'rounded_box',
                          child: Row(children: [
                            Icon(Icons.rounded_corner_rounded,
                                size: 16, color: Colors.amberAccent),
                            SizedBox(width: 8),
                            Text('Rounded Callout Box'),
                          ])),
                      PopupMenuItem(
                          value: 'line',
                          child: Row(children: [
                            Icon(Icons.horizontal_rule_rounded,
                                size: 16, color: Colors.amberAccent),
                            SizedBox(width: 8),
                            Text('Accent Divider Line'),
                          ])),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF151E32),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: Colors.amberAccent.withAlpha(130)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.category_rounded,
                              size: 14, color: Colors.amberAccent),
                          SizedBox(width: 5),
                          Text('+ Add Shape',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.amberAccent)),
                          SizedBox(width: 2),
                          Icon(Icons.arrow_drop_down_rounded,
                              size: 16, color: Colors.amberAccent),
                        ],
                      ),
                    ),
                  ),
                  _divider(),
                  // Save & Load .ffproj Project Buttons
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed:
                        (isProcessing || !hasVideos) ? null : onSaveProject,
                    icon: const Icon(Icons.save_rounded,
                        size: 14, color: Color(0xFF22D3EE)),
                    label: const Text('Save Project',
                        style: TextStyle(fontSize: 11)),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed: isProcessing ? null : onLoadProject,
                    icon: const Icon(Icons.folder_open_rounded,
                        size: 14, color: Color(0xFFA855F7)),
                    label: const Text('Load Project',
                        style: TextStyle(fontSize: 11)),
                  ),
                  _divider(),
                  // Timeline Zoom Out (-), Slider, Zoom In (+)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Zoom Out Timeline (Ctrl -)',
                    icon: const Icon(Icons.zoom_out_rounded,
                        size: 18, color: Color(0xFF06B6D4)),
                    onPressed: onZoomOut,
                  ),
                  SizedBox(
                    width: 85,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape:
                            const RoundSliderThumbShape(enabledThumbRadius: 5),
                      ),
                      child: Slider(
                        value: pixelsPerSecond.clamp(8.0, 120.0),
                        min: 8.0,
                        max: 120.0,
                        activeColor: const Color(0xFF06B6D4),
                        inactiveColor: Colors.white12,
                        onChanged: onZoomChanged,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Zoom In Timeline (Ctrl +)',
                    icon: const Icon(Icons.zoom_in_rounded,
                        size: 18, color: Color(0xFF06B6D4)),
                    onPressed: onZoomIn,
                  ),
                  Text('$zoomPct%',
                      style: const TextStyle(
                          fontSize: 10.5,
                          fontFamily: 'Consolas',
                          color: Colors.white70)),
                  if (layers.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    ElevatedButton.icon(
                      onPressed:
                          (isProcessing || !hasVideos) ? null : onExportTimeline,
                      icon: const Icon(Icons.movie_creation_rounded, size: 14),
                      label: Text('Export (${layers.length + 1} Layers)'),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 7),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // Scrollable Tracks + Time Ruler + Cyan Playhead
          Expanded(
            child: SingleChildScrollView(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // LEFT TRACK HEADERS (V2+ -> V1 -> A1 [with Auto-Duck] -> A2+)
                  SizedBox(
                    width: trackHeaderWidth,
                    child: Column(
                      children: [
                        Container(
                          height: 28,
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0B1120),
                            border: Border(
                              right: BorderSide(
                                  color: Colors.white.withAlpha(18)),
                              bottom: BorderSide(
                                  color: Colors.white.withAlpha(18)),
                            ),
                          ),
                          child: Text(
                            _formatDuration(currentPos),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Consolas',
                              color: Color(0xFF06B6D4),
                            ),
                          ),
                        ),
                        // 1. Visual Overlay Tracks (V2, V3...)
                        ...visualEntries.asMap().entries.map((item) {
                          final vNum = visualEntries.length - item.key + 1;
                          final idx = item.value.key;
                          final layer = item.value.value;
                          final isSelected = layer.id == selectedLayerId;
                          final color = layer.type == 'text'
                              ? const Color(0xFFA855F7)
                              : layer.type == 'shape'
                                  ? Colors.amberAccent
                                  : const Color(0xFF06B6D4);
                          return _buildOverlayHeader(
                              'V$vNum', idx, layer, isSelected, color);
                        }),
                        // 2. Main Video Track (V1)
                        Container(
                          height: trackHeight,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: selectedClipId != null &&
                                    selectedClipTarget == 'video'
                                ? const Color(0xFF06B6D4).withAlpha(35)
                                : const Color(0xFF0F172A),
                            border: Border(
                              right: BorderSide(
                                  color: Colors.white.withAlpha(18)),
                              bottom: BorderSide(
                                  color: Colors.white.withAlpha(14)),
                            ),
                          ),
                          child: Row(
                            children: [
                              const SizedBox(
                                width: 24,
                                child: Center(
                                  child: Text('V1',
                                      style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF06B6D4))),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('VIDEO',
                                        style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.bold)),
                                    Text('${clips.length} clip(s)',
                                        style: const TextStyle(
                                            fontSize: 9.5,
                                            color: Colors.white54)),
                                  ],
                                ),
                              ),
                              const Icon(Icons.videocam_rounded,
                                  size: 15, color: Color(0xFF06B6D4)),
                            ],
                          ),
                        ),
                        // 3. Linked Main Audio Track (A1) + Repositioned Auto-Duck Control
                        Container(
                          height: trackHeight,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: selectedClipId != null &&
                                    selectedClipTarget == 'audio'
                                ? Colors.greenAccent.withAlpha(35)
                                : const Color(0xFF0F172A),
                            border: Border(
                              right: BorderSide(
                                  color: Colors.white.withAlpha(18)),
                              bottom: BorderSide(
                                  color: Colors.white.withAlpha(14)),
                            ),
                          ),
                          child: Row(
                            children: [
                              const SizedBox(
                                width: 24,
                                child: Center(
                                  child: Text('A1',
                                      style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.greenAccent)),
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('AUDIO',
                                        style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold)),
                                    Text('Linked A1',
                                        style: TextStyle(
                                            fontSize: 9,
                                            color: Colors.white54)),
                                  ],
                                ),
                              ),
                              // Repositioned Auto-Duck Toggle right inside A1 Track Header
                              Tooltip(
                                message:
                                    'Auto-Ducking: Lower background music (A2+) when A1 voice speaks',
                                child: InkWell(
                                  onTap: isProcessing
                                      ? null
                                      : () => onToggleAutoDucking(!autoDucking),
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: autoDucking
                                          ? Colors.greenAccent.withAlpha(35)
                                          : Colors.white.withAlpha(10),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: autoDucking
                                            ? Colors.greenAccent
                                            : Colors.white24,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.record_voice_over_rounded,
                                          size: 11,
                                          color: autoDucking
                                              ? Colors.greenAccent
                                              : Colors.white54,
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          autoDucking ? 'Duck ON' : 'Duck',
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.bold,
                                            color: autoDucking
                                                ? Colors.greenAccent
                                                : Colors.white54,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // 4. Extra Audio Tracks at the VERY BOTTOM (A2, A3...)
                        ...audioEntries.asMap().entries.map((item) {
                          final aNum = item.key + 2;
                          final idx = item.value.key;
                          final layer = item.value.value;
                          final isSelected = layer.id == selectedLayerId;
                          return _buildOverlayHeader('A$aNum', idx, layer,
                              isSelected, Colors.greenAccent);
                        }),
                      ],
                    ),
                  ),

                  // RIGHT TIMELINE CANVAS
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: timelineWidth,
                        child: Stack(
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Time Ruler
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTapDown: (d) => onSeek(
                                      d.localPosition.dx / pixelsPerSecond),
                                  onHorizontalDragUpdate: (d) => onSeek(
                                      d.localPosition.dx / pixelsPerSecond),
                                  child: Container(
                                    height: 28,
                                    width: timelineWidth,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0B1120),
                                      border: Border(
                                          bottom: BorderSide(
                                              color:
                                                  Colors.white.withAlpha(18))),
                                    ),
                                    child: CustomPaint(
                                      painter: _TimeRulerPainter(
                                        pixelsPerSecond: pixelsPerSecond,
                                        totalSeconds: totalSec,
                                      ),
                                    ),
                                  ),
                                ),

                                // 1. Visual Overlay Lanes (V2+)
                                ...visualEntries.map((entry) =>
                                    _buildOverlayLane(
                                        entry.value, timelineWidth, trackHeight)),

                                // 2. Main Video Lane (V1)
                                Container(
                                  height: trackHeight,
                                  width: timelineWidth,
                                  decoration: BoxDecoration(
                                    color:
                                        const Color(0xFF0B1120).withAlpha(170),
                                    border: Border(
                                        bottom: BorderSide(
                                            color: Colors.white.withAlpha(14))),
                                  ),
                                  child: Stack(
                                    children: [
                                      Positioned.fill(
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.translucent,
                                          onTapDown: (d) => onSeek(
                                              d.localPosition.dx /
                                                  pixelsPerSecond),
                                        ),
                                      ),
                                      for (final clip in clips)
                                        _buildVideoClipBlock(
                                            clip, timelineWidth),
                                    ],
                                  ),
                                ),

                                // 3. Linked Main Audio Lane (A1)
                                Container(
                                  height: trackHeight,
                                  width: timelineWidth,
                                  decoration: BoxDecoration(
                                    color:
                                        const Color(0xFF0B1120).withAlpha(170),
                                    border: Border(
                                        bottom: BorderSide(
                                            color: Colors.white.withAlpha(14))),
                                  ),
                                  child: Stack(
                                    children: [
                                      Positioned.fill(
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.translucent,
                                          onTapDown: (d) => onSeek(
                                              d.localPosition.dx /
                                                  pixelsPerSecond),
                                        ),
                                      ),
                                      for (final clip in clips)
                                        if (clip.hasAudio)
                                          _buildAudioClipBlock(
                                              clip, timelineWidth),
                                    ],
                                  ),
                                ),

                                // 4. Extra Audio Lanes at the Bottom (A2+)
                                ...audioEntries.map((entry) =>
                                    _buildOverlayLane(
                                        entry.value, timelineWidth, trackHeight)),
                              ],
                            ),

                            // Cyan Playhead Line
                            Positioned(
                              left: playheadX,
                              top: 0,
                              bottom: 0,
                              child: IgnorePointer(
                                child: Column(
                                  children: [
                                    Container(
                                      width: 12,
                                      height: 12,
                                      transform:
                                          Matrix4.translationValues(-5, 0, 0),
                                      decoration: const BoxDecoration(
                                        color: Color(0xFF06B6D4),
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                              color: Color(0xFF06B6D4),
                                              blurRadius: 6),
                                        ],
                                      ),
                                    ),
                                    Expanded(
                                      child: Container(
                                          width: 2,
                                          color: const Color(0xFF06B6D4)),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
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

  Widget _buildVideoClipBlock(VideoClipItem clip, double timelineWidth) {
    final isSelected =
        clip.id == selectedClipId && selectedClipTarget == 'video';
    final leftPx = (clip.startSec * pixelsPerSecond).clamp(0.0, timelineWidth);
    final widthPx =
        (clip.durationSec * pixelsPerSecond).clamp(48.0, timelineWidth);

    return Positioned(
      left: leftPx,
      top: 4,
      bottom: 4,
      width: widthPx,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: GestureDetector(
          onTap: () => onSelectClip(clip, 'video'),
          onHorizontalDragUpdate: (d) {
            final deltaSec = d.delta.dx / pixelsPerSecond;
            clip.startSec = (clip.startSec + deltaSec).clamp(0.0, 9999.0);
            onLayerChanged();
          },
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isSelected
                    ? [
                        const Color(0xFF06B6D4).withAlpha(150),
                        const Color(0xFF0284C7).withAlpha(110),
                      ]
                    : [
                        const Color(0xFF1E293B),
                        const Color(0xFF0F172A),
                      ],
              ),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isSelected ? Colors.white : const Color(0xFF06B6D4),
                width: isSelected ? 2 : 1,
              ),
            ),
            child: Row(
              children: [
                MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (d) {
                      final deltaSec = d.delta.dx / pixelsPerSecond;
                      if (clip.durationSec - deltaSec >= 0.5 &&
                          clip.startSec + deltaSec >= 0.0) {
                        clip.startSec += deltaSec;
                        clip.trimStartSec =
                            (clip.trimStartSec + deltaSec).clamp(0.0, 9999.0);
                        clip.durationSec -= deltaSec;
                        onLayerChanged();
                      }
                    },
                    child: Container(
                      width: 8,
                      height: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(isSelected ? 190 : 90),
                        borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(5)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                const Icon(Icons.videocam_rounded,
                    size: 13, color: Color(0xFF22D3EE)),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '${clip.name} (${clip.durationSec.toStringAsFixed(1)}s)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.white),
                  ),
                ),
                InkWell(
                  onTap: () => onDeleteClip(clip),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 3),
                    child: Icon(Icons.close_rounded,
                        size: 13, color: Colors.redAccent),
                  ),
                ),
                MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (d) {
                      final deltaSec = d.delta.dx / pixelsPerSecond;
                      clip.durationSec = (clip.durationSec + deltaSec)
                          .clamp(0.5, clip.sourceDurationSec);
                      onLayerChanged();
                    },
                    child: Container(
                      width: 8,
                      height: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(isSelected ? 190 : 90),
                        borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(5)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAudioClipBlock(VideoClipItem clip, double timelineWidth) {
    final isSelected =
        clip.id == selectedClipId && selectedClipTarget == 'audio';
    final leftPx = (clip.startSec * pixelsPerSecond).clamp(0.0, timelineWidth);
    final widthPx =
        (clip.durationSec * pixelsPerSecond).clamp(48.0, timelineWidth);
    final hasFade = clip.fadeInSec > 0.05 || clip.fadeOutSec > 0.05;

    return Positioned(
      left: leftPx,
      top: 4,
      bottom: 4,
      width: widthPx,
      child: GestureDetector(
        onTap: () => onSelectClip(clip, 'audio'),
        onHorizontalDragUpdate: (d) {
          final deltaSec = d.delta.dx / pixelsPerSecond;
          clip.startSec = (clip.startSec + deltaSec).clamp(0.0, 9999.0);
          onLayerChanged();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: clip.isAudioMuted
                ? Colors.white10
                : Colors.greenAccent.withAlpha(isSelected ? 105 : 48),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isSelected
                  ? Colors.white
                  : (clip.isAudioLinked
                      ? Colors.greenAccent
                      : Colors.amberAccent),
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              InkWell(
                onTap: () => onToggleClipLink(clip),
                child: Tooltip(
                  message: clip.isAudioLinked
                      ? 'Linked to Video (Click to Unlink)'
                      : 'Unlinked (Click to Link)',
                  child: Icon(
                    clip.isAudioLinked
                        ? Icons.link_rounded
                        : Icons.link_off_rounded,
                    size: 14,
                    color: clip.isAudioLinked
                        ? const Color(0xFF22D3EE)
                        : Colors.amberAccent,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  '${clip.name} Audio${hasFade ? " [Fade]" : ""}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: clip.isAudioMuted ? Colors.white38 : Colors.white,
                  ),
                ),
              ),
              if (!clip.isAudioLinked || isSelected)
                InkWell(
                  onTap: () => onDeleteClipAudio(clip),
                  child: const Tooltip(
                    message: 'Delete Audio Track Only',
                    child: Icon(Icons.delete_outline_rounded,
                        size: 13, color: Colors.redAccent),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOverlayHeader(
      String tag, int idx, TimelineLayer layer, bool isSelected, Color color) {
    return InkWell(
      onTap: () => onSelectLayer(layer),
      child: Container(
        height: 44.0,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: isSelected ? color.withAlpha(35) : const Color(0xFF0F172A),
          border: Border(
            right: BorderSide(color: Colors.white.withAlpha(18)),
            bottom: BorderSide(color: Colors.white.withAlpha(12)),
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Center(
                child: Text(tag,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: color)),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(layer.type.toUpperCase(),
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: layer.isVisible
                              ? Colors.white
                              : Colors.white38)),
                  Text(layer.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 9.5, color: Colors.white54)),
                ],
              ),
            ),
            InkWell(
              onTap: () => onToggleVisibility(idx),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(
                  layer.isVisible
                      ? Icons.visibility_rounded
                      : Icons.visibility_off_rounded,
                  size: 14,
                  color: layer.isVisible ? Colors.white70 : Colors.white24,
                ),
              ),
            ),
            InkWell(
              onTap: () => onDeleteLayer(idx),
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.delete_outline_rounded,
                    size: 14, color: Colors.redAccent),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOverlayLane(
      TimelineLayer layer, double timelineWidth, double trackHeight) {
    final isSelected = layer.id == selectedLayerId;
    final leftPx = layer.startSec * pixelsPerSecond;
    final widthPx =
        ((layer.endSec - layer.startSec).clamp(0.5, 9999.0)) * pixelsPerSecond;
    final baseColor = layer.type == 'text'
        ? const Color(0xFFA855F7)
        : layer.type == 'shape'
            ? Colors.amberAccent
            : layer.type == 'image'
                ? const Color(0xFF06B6D4)
                : Colors.greenAccent;

    return Container(
      height: trackHeight,
      width: timelineWidth,
      decoration: BoxDecoration(
        color: const Color(0xFF0B1120).withAlpha(160),
        border: Border(bottom: BorderSide(color: Colors.white.withAlpha(12))),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapDown: (d) => onSeek(d.localPosition.dx / pixelsPerSecond),
            ),
          ),
          Positioned(
            left: leftPx,
            top: 5,
            bottom: 5,
            width: widthPx.clamp(55.0, timelineWidth),
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: GestureDetector(
                onTap: () => onSelectLayer(layer),
                onHorizontalDragUpdate: (details) {
                  final deltaSec = details.delta.dx / pixelsPerSecond;
                  final duration = layer.endSec - layer.startSec;
                  final newStart =
                      (layer.startSec + deltaSec).clamp(0.0, 9999.0);
                  layer.startSec = newStart;
                  layer.endSec = newStart + duration;
                  onLayerChanged();
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: layer.isVisible
                        ? baseColor.withAlpha(isSelected ? 120 : 65)
                        : Colors.white10,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isSelected
                          ? Colors.white
                          : (layer.isVisible ? baseColor : Colors.white24),
                      width: isSelected ? 2 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 6),
                      Icon(Icons.drag_indicator_rounded,
                          size: 13, color: Colors.white.withAlpha(160)),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '${layer.name} (${layer.startSec.toStringAsFixed(1)}s-${layer.endSec.toStringAsFixed(1)}s)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: layer.isVisible
                                ? Colors.white
                                : Colors.white38,
                          ),
                        ),
                      ),
                      MouseRegion(
                        cursor: SystemMouseCursors.resizeLeftRight,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onHorizontalDragUpdate: (details) {
                            final deltaSec = details.delta.dx / pixelsPerSecond;
                            layer.endSec = (layer.endSec + deltaSec)
                                .clamp(layer.startSec + 0.5, 9999.0);
                            onLayerChanged();
                          },
                          child: Container(
                            width: 10,
                            height: double.infinity,
                            decoration: BoxDecoration(
                              color: Colors.white.withAlpha(140),
                              borderRadius: const BorderRadius.horizontal(
                                  right: Radius.circular(5)),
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
        ],
      ),
    );
  }
}

class _TimeRulerPainter extends CustomPainter {
  final double pixelsPerSecond;
  final double totalSeconds;

  _TimeRulerPainter(
      {required this.pixelsPerSecond, required this.totalSeconds});

  @override
  void paint(Canvas canvas, Size size) {
    final majorPaint = Paint()
      ..color = Colors.white38
      ..strokeWidth = 1.2;
    final minorPaint = Paint()
      ..color = Colors.white12
      ..strokeWidth = 1.0;

    final step = pixelsPerSecond >= 40 ? 1 : (pixelsPerSecond >= 20 ? 5 : 10);

    for (int sec = 0; sec <= totalSeconds.ceil(); sec++) {
      final x = sec * pixelsPerSecond;
      if (x > size.width) break;

      final isMajor = sec % step == 0;
      canvas.drawLine(
        Offset(x, isMajor ? size.height - 12 : size.height - 6),
        Offset(x, size.height),
        isMajor ? majorPaint : minorPaint,
      );

      if (isMajor) {
        final mins = (sec ~/ 60).toString().padLeft(2, '0');
        final secs = (sec % 60).toString().padLeft(2, '0');
        final tp = TextPainter(
          text: TextSpan(
            text: '$mins:$secs',
            style: const TextStyle(
                color: Colors.white54, fontSize: 10, fontFamily: 'Consolas'),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 3, 4));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TimeRulerPainter oldDelegate) {
    return oldDelegate.pixelsPerSecond != pixelsPerSecond ||
        oldDelegate.totalSeconds != totalSeconds;
  }
}
