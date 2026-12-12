import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/editor_models.dart';
import '../services/ffmpeg_service.dart';
import 'color_picker_dialog.dart';

class TimelinePanel extends StatefulWidget {
  final List<VideoClipItem> clips;
  final String? selectedClipId;
  final String selectedClipTarget; // 'video' or 'audio'
  final List<TimelineLayer> layers;
  final String? selectedLayerId;
  final List<CaptionItem> captions;
  final String? selectedCaptionId;
  final bool captionTrackVisible;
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
  final void Function(int idx, String itemType)? onPopulateEmptyTrack;
  final void Function(String shapeType) onAddShape;
  final VoidCallback? onImportSrt;
  final VoidCallback? onAddCaptionAtPlayhead;
  final void Function(CaptionItem cap)? onSelectCaption;
  final void Function(CaptionItem cap)? onDeleteCaption;
  final VoidCallback? onToggleCaptionTrackVisibility;
  final VoidCallback onExportTimeline;
  final void Function(double val) onZoomChanged;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final void Function(double sec) onSeek;
  final void Function(VideoClipItem clip, String target) onSelectClip;
  final void Function(VideoClipItem clip) onToggleClipLink;
  final void Function(VideoClipItem clip) onDeleteClip;
  final void Function(VideoClipItem clip) onDeleteClipAudio;
  final void Function(VideoClipItem clip)? onDuplicateClip;
  final void Function(VideoClipItem clip, double speed)? onChangeClipSpeed;
  final void Function(VideoClipItem clip)? onToggleClipMute;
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
    this.captions = const [],
    this.selectedCaptionId,
    this.captionTrackVisible = true,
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
    this.onPopulateEmptyTrack,
    required this.onAddShape,
    this.onImportSrt,
    this.onAddCaptionAtPlayhead,
    this.onSelectCaption,
    this.onDeleteCaption,
    this.onToggleCaptionTrackVisibility,
    required this.onExportTimeline,
    required this.onZoomChanged,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onSeek,
    required this.onSelectClip,
    required this.onToggleClipLink,
    required this.onDeleteClip,
    required this.onDeleteClipAudio,
    this.onDuplicateClip,
    this.onChangeClipSpeed,
    this.onToggleClipMute,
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

  @override
  State<TimelinePanel> createState() => _TimelinePanelState();
}

class _TimelinePanelState extends State<TimelinePanel> {
  final ScrollController _horizontalCtrl = ScrollController();
  final ScrollController _verticalCtrl = ScrollController();

  bool _snapEnabled = true;
  double? _activeSnapLineX;

  @override
  void dispose() {
    _horizontalCtrl.dispose();
    _verticalCtrl.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final mins = two(d.inMinutes.remainder(60));
    final secs = two(d.inSeconds.remainder(60));
    final cs = ((d.inMilliseconds.remainder(1000)) ~/ 10)
        .toString()
        .padLeft(2, '0');
    return d.inHours > 0
        ? '${two(d.inHours)}:$mins:$secs.$cs'
        : '$mins:$secs.$cs';
  }

  double _snapTime(double rawSec, {String? ignoreId}) {
    final safeRaw = rawSec.clamp(0.0, 9999.0);
    if (!_snapEnabled) {
      if (_activeSnapLineX != null) setState(() => _activeSnapLineX = null);
      return safeRaw;
    }

    final thresholdSec = 10.0 / widget.pixelsPerSecond.clamp(8.0, 120.0);
    final currentSec = widget.currentPos.inMilliseconds / 1000.0;
    final candidates = <double>[0.0, currentSec];

    for (final c in widget.clips) {
      if (c.id == ignoreId) continue;
      candidates.add(c.startSec);
      candidates.add(c.endSec);
    }
    for (final l in widget.layers) {
      if (l.id == ignoreId ||
          l.type == 'empty_video' ||
          l.type == 'empty_audio') {
        continue;
      }
      candidates.add(l.startSec);
      candidates.add(l.endSec);
    }
    for (final cap in widget.captions) {
      if (cap.id == ignoreId) continue;
      candidates.add(cap.startSec);
      candidates.add(cap.endSec);
    }

    double? best;
    double bestDist = thresholdSec;
    for (final cand in candidates) {
      final d = (cand - safeRaw).abs();
      if (d <= bestDist) {
        bestDist = d;
        best = cand;
      }
    }

    if (best != null) {
      final snapX = best * widget.pixelsPerSecond;
      if (_activeSnapLineX != snapX) {
        setState(() => _activeSnapLineX = snapX);
      }
      return best;
    }

    if (_activeSnapLineX != null) {
      setState(() => _activeSnapLineX = null);
    }
    return safeRaw;
  }

  void _clearSnapLine() {
    if (_activeSnapLineX != null) {
      setState(() => _activeSnapLineX = null);
    }
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final isCtrl = HardwareKeyboard.instance.isControlPressed;

    if (isCtrl) {
      final delta = event.scrollDelta.dy > 0 ? -6.0 : 6.0;
      widget.onZoomChanged((widget.pixelsPerSecond + delta).clamp(8.0, 120.0));
    } else if (_horizontalCtrl.hasClients) {
      final scrollAmount =
          event.scrollDelta.dx != 0 ? event.scrollDelta.dx : event.scrollDelta.dy;
      final target = (_horizontalCtrl.offset + scrollAmount)
          .clamp(0.0, _horizontalCtrl.position.maxScrollExtent);
      _horizontalCtrl.jumpTo(target);
    }
  }

  Future<void> _showClipContextMenu(
    BuildContext context,
    Offset globalPos,
    VideoClipItem clip,
    String target,
  ) async {
    widget.onSelectClip(clip, target);

    final choice = await showMenu<String>(
      context: context,
      color: const Color(0xFF151E32),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.white.withAlpha(28)),
      ),
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        globalPos.dx + 1,
        globalPos.dy + 1,
      ),
      items: [
        const PopupMenuItem(
          value: 'split',
          child: Row(children: [
            Icon(Icons.content_cut_rounded, size: 15, color: Color(0xFF06B6D4)),
            SizedBox(width: 8),
            Text('Split at Playhead (Ctrl+B)', style: TextStyle(fontSize: 12)),
          ]),
        ),
        PopupMenuItem(
          value: 'toggle_link',
          child: Row(children: [
            Icon(
              clip.isAudioLinked ? Icons.link_off_rounded : Icons.link_rounded,
              size: 15,
              color: Colors.amberAccent,
            ),
            const SizedBox(width: 8),
            Text(
              clip.isAudioLinked
                  ? 'Unlink Video & Audio'
                  : 'Link Video & Audio',
              style: const TextStyle(fontSize: 12),
            ),
          ]),
        ),
        if (clip.hasAudio)
          PopupMenuItem(
            value: 'toggle_mute',
            child: Row(children: [
              Icon(
                clip.isAudioMuted
                    ? Icons.volume_up_rounded
                    : Icons.volume_off_rounded,
                size: 15,
                color: Colors.greenAccent,
              ),
              const SizedBox(width: 8),
              Text(
                clip.isAudioMuted ? 'Unmute Audio (A1)' : 'Mute Audio (A1)',
                style: const TextStyle(fontSize: 12),
              ),
            ]),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'speed_0.5',
          child: Row(children: [
            const Icon(Icons.speed_rounded, size: 15, color: Color(0xFFA855F7)),
            const SizedBox(width: 8),
            Text(
              'Speed: 0.5x (Slow Motion)${(clip.speed - 0.5).abs() < 0.05 ? " ✓" : ""}',
              style: const TextStyle(fontSize: 12),
            ),
          ]),
        ),
        PopupMenuItem(
          value: 'speed_1.0',
          child: Row(children: [
            const Icon(Icons.speed_rounded, size: 15, color: Color(0xFFA855F7)),
            const SizedBox(width: 8),
            Text(
              'Speed: 1.0x (Normal)${(clip.speed - 1.0).abs() < 0.05 ? " ✓" : ""}',
              style: const TextStyle(fontSize: 12),
            ),
          ]),
        ),
        PopupMenuItem(
          value: 'speed_1.5',
          child: Row(children: [
            const Icon(Icons.speed_rounded, size: 15, color: Color(0xFFA855F7)),
            const SizedBox(width: 8),
            Text(
              'Speed: 1.5x (Fast)${(clip.speed - 1.5).abs() < 0.05 ? " ✓" : ""}',
              style: const TextStyle(fontSize: 12),
            ),
          ]),
        ),
        PopupMenuItem(
          value: 'speed_2.0',
          child: Row(children: [
            const Icon(Icons.speed_rounded, size: 15, color: Color(0xFFA855F7)),
            const SizedBox(width: 8),
            Text(
              'Speed: 2.0x (Double)${(clip.speed - 2.0).abs() < 0.05 ? " ✓" : ""}',
              style: const TextStyle(fontSize: 12),
            ),
          ]),
        ),
        const PopupMenuDivider(),
        if (widget.onDuplicateClip != null)
          const PopupMenuItem(
            value: 'duplicate',
            child: Row(children: [
              Icon(Icons.copy_rounded, size: 15, color: Colors.white70),
              SizedBox(width: 8),
              Text('Duplicate Clip', style: TextStyle(fontSize: 12)),
            ]),
          ),
        if (clip.hasAudio)
          const PopupMenuItem(
            value: 'delete_audio',
            child: Row(children: [
              Icon(Icons.music_off_rounded, size: 15, color: Colors.orangeAccent),
              SizedBox(width: 8),
              Text('Delete Audio Track Only (A1)',
                  style: TextStyle(fontSize: 12)),
            ]),
          ),
        const PopupMenuItem(
          value: 'delete_clip',
          child: Row(children: [
            Icon(Icons.delete_outline_rounded, size: 15, color: Colors.redAccent),
            SizedBox(width: 8),
            Text('Delete Clip (Backspace)',
                style: TextStyle(fontSize: 12, color: Colors.redAccent)),
          ]),
        ),
      ],
    );

    if (choice == null || widget.isProcessing) return;

    switch (choice) {
      case 'split':
        widget.onBladeSplit();
        break;
      case 'toggle_link':
        widget.onToggleClipLink(clip);
        break;
      case 'toggle_mute':
        if (widget.onToggleClipMute != null) {
          widget.onToggleClipMute!(clip);
        } else {
          clip.isAudioMuted = !clip.isAudioMuted;
          widget.onLayerChanged();
        }
        break;
      case 'speed_0.5':
        _applyClipSpeed(clip, 0.5);
        break;
      case 'speed_1.0':
        _applyClipSpeed(clip, 1.0);
        break;
      case 'speed_1.5':
        _applyClipSpeed(clip, 1.5);
        break;
      case 'speed_2.0':
        _applyClipSpeed(clip, 2.0);
        break;
      case 'duplicate':
        widget.onDuplicateClip?.call(clip);
        break;
      case 'delete_audio':
        widget.onDeleteClipAudio(clip);
        break;
      case 'delete_clip':
        widget.onDeleteClip(clip);
        break;
    }
  }

  void _applyClipSpeed(VideoClipItem clip, double speed) {
    if (widget.onChangeClipSpeed != null) {
      widget.onChangeClipSpeed!(clip, speed);
    } else {
      clip.speed = speed;
      widget.onLayerChanged();
    }
  }

  Future<void> _showCaptionContextMenu(
    BuildContext context,
    Offset globalPos,
    CaptionItem cap,
  ) async {
    widget.onSelectCaption?.call(cap);
    final choice = await showMenu<String>(
      context: context,
      color: const Color(0xFF151E32),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.white.withAlpha(28)),
      ),
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        globalPos.dx + 1,
        globalPos.dy + 1,
      ),
      items: const [
        PopupMenuItem(
          value: 'jump',
          child: Row(children: [
            Icon(Icons.play_arrow_rounded, size: 15, color: Color(0xFF06B6D4)),
            SizedBox(width: 8),
            Text('Jump Playhead to Caption', style: TextStyle(fontSize: 12)),
          ]),
        ),
        PopupMenuItem(
          value: 'delete',
          child: Row(children: [
            Icon(Icons.delete_outline_rounded, size: 15, color: Colors.redAccent),
            SizedBox(width: 8),
            Text('Delete Caption Block',
                style: TextStyle(fontSize: 12, color: Colors.redAccent)),
          ]),
        ),
      ],
    );

    if (choice == 'jump') {
      widget.onSeek(cap.startSec);
    } else if (choice == 'delete') {
      widget.onDeleteCaption?.call(cap);
    }
  }

  Future<void> _showLayerContextMenu(
    BuildContext context,
    Offset globalPos,
    int idx,
    TimelineLayer layer,
  ) async {
    widget.onSelectLayer(layer);
    final choice = await showMenu<String>(
      context: context,
      color: const Color(0xFF151E32),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.white.withAlpha(28)),
      ),
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        globalPos.dx + 1,
        globalPos.dy + 1,
      ),
      items: [
        PopupMenuItem(
          value: 'toggle_vis',
          child: Row(children: [
            Icon(
              layer.isVisible
                  ? Icons.visibility_off_rounded
                  : Icons.visibility_rounded,
              size: 15,
              color: const Color(0xFF06B6D4),
            ),
            const SizedBox(width: 8),
            Text(layer.isVisible ? 'Hide Layer' : 'Show Layer',
                style: const TextStyle(fontSize: 12)),
          ]),
        ),
        const PopupMenuItem(
          value: 'delete',
          child: Row(children: [
            Icon(Icons.delete_outline_rounded, size: 15, color: Colors.redAccent),
            SizedBox(width: 8),
            Text('Delete Layer (Backspace)',
                style: TextStyle(fontSize: 12, color: Colors.redAccent)),
          ]),
        ),
      ],
    );

    if (choice == 'toggle_vis') {
      widget.onToggleVisibility(idx);
    } else if (choice == 'delete') {
      widget.onDeleteLayer(idx);
    }
  }

  Widget _divider() => Container(
        width: 1,
        height: 20,
        margin: const EdgeInsets.symmetric(horizontal: 7),
        color: Colors.white.withAlpha(22),
      );

  @override
  Widget build(BuildContext context) {
    const double trackHeaderWidth = 192.0;
    const double trackHeight = 46.0;
    const double captionTrackHeight = 40.0;

    final hasVideos = widget.clips.isNotEmpty;
    final currentSec = widget.currentPos.inMilliseconds / 1000.0;
    final timelineWidth =
        (widget.totalSec * widget.pixelsPerSecond).clamp(950.0, 28000.0);
    final playheadX =
        (currentSec * widget.pixelsPerSecond).clamp(0.0, timelineWidth);

    // Visual layers (including open empty_video tracks) above V1; Audio tracks below A1
    final visualEntries = widget.layers
        .asMap()
        .entries
        .where((e) => e.value.type != 'audio' && e.value.type != 'empty_audio')
        .toList()
        .reversed
        .toList();
    final audioEntries = widget.layers
        .asMap()
        .entries
        .where((e) => e.value.type == 'audio' || e.value.type == 'empty_audio')
        .toList();

    final zoomPct = ((widget.pixelsPerSecond / 24.0) * 100).round();
    final realLayerCount = widget.layers
        .where((l) => l.type != 'empty_video' && l.type != 'empty_audio')
        .length;
    final hasExportables = realLayerCount > 0 || widget.captions.isNotEmpty;
    final exportBadgeCount =
        realLayerCount + (widget.captions.isNotEmpty ? 1 : 0) + 1;

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF151E32),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withAlpha(20)),
      ),
      child: Column(
        children: [
          // TOP PRO TIMELINE TOOLBAR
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
                      widget.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: const Color(0xFF06B6D4),
                      size: 20,
                    ),
                    onPressed: hasVideos ? widget.onPlayPause : null,
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Undo (Ctrl + Z)',
                    icon: Icon(
                      Icons.undo_rounded,
                      size: 18,
                      color: widget.canUndo ? Colors.white : Colors.white24,
                    ),
                    onPressed:
                        (!widget.isProcessing && widget.canUndo)
                            ? widget.onUndo
                            : null,
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Redo (Ctrl + Y)',
                    icon: Icon(
                      Icons.redo_rounded,
                      size: 18,
                      color: widget.canRedo ? Colors.white : Colors.white24,
                    ),
                    onPressed:
                        (!widget.isProcessing && widget.canRedo)
                            ? widget.onRedo
                            : null,
                  ),
                  _divider(),
                  // Blade / Split
                  InkWell(
                    onTap: (widget.isProcessing || !hasVideos)
                        ? null
                        : widget.onBladeSplit,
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
                          Text('Split',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  // Simplified + Layer Menu: ONLY Video Layer or Audio Layer
                  PopupMenuButton<String>(
                    enabled: !widget.isProcessing,
                    tooltip: 'Add a new Video Layer (V2+) or Audio Layer (A2+)',
                    onSelected: widget.onAddLayer,
                    color: const Color(0xFF151E32),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'video_track',
                        child: Row(children: [
                          Icon(Icons.video_library_rounded,
                              size: 16, color: Color(0xFF06B6D4)),
                          SizedBox(width: 8),
                          Text('Add Video Layer (V2+)'),
                        ]),
                      ),
                      PopupMenuItem(
                        value: 'audio_track',
                        child: Row(children: [
                          Icon(Icons.audiotrack_rounded,
                              size: 16, color: Colors.greenAccent),
                          SizedBox(width: 8),
                          Text('Add Audio Layer (A2+)'),
                        ]),
                      ),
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
                          Text('+ Layer',
                              style: TextStyle(
                                  fontSize: 11.5, color: Colors.white)),
                          SizedBox(width: 2),
                          Icon(Icons.arrow_drop_down_rounded,
                              size: 16, color: Color(0xFF06B6D4)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  // Add Shape Menu
                  PopupMenuButton<String>(
                    enabled: !widget.isProcessing,
                    tooltip: 'Add Shape Overlay (Fill & Stroke editable in Props)',
                    onSelected: widget.onAddShape,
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
                          Text('+ Shape',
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
                  const SizedBox(width: 7),
                  // Magnetic Snap Toggle
                  Tooltip(
                    message:
                        'Magnetic Snap: Snap clips & captions to playhead and edges',
                    child: InkWell(
                      onTap: () => setState(() => _snapEnabled = !_snapEnabled),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: _snapEnabled
                              ? const Color(0xFFFACC15).withAlpha(28)
                              : const Color(0xFF151E32),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _snapEnabled
                                ? const Color(0xFFFACC15)
                                : Colors.white24,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.grid_on_rounded,
                              size: 13.5,
                              color: _snapEnabled
                                  ? const Color(0xFFFACC15)
                                  : Colors.white54,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _snapEnabled ? 'Snap ON' : 'Snap OFF',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: _snapEnabled
                                    ? const Color(0xFFFACC15)
                                    : Colors.white54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _divider(),
                  // Save & Load Project
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed: (widget.isProcessing || !hasVideos)
                        ? null
                        : widget.onSaveProject,
                    icon: const Icon(Icons.save_rounded,
                        size: 14, color: Color(0xFF22D3EE)),
                    label:
                        const Text('Save', style: TextStyle(fontSize: 11)),
                  ),
                  const SizedBox(width: 5),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed:
                        widget.isProcessing ? null : widget.onLoadProject,
                    icon: const Icon(Icons.folder_open_rounded,
                        size: 14, color: Color(0xFFA855F7)),
                    label:
                        const Text('Load', style: TextStyle(fontSize: 11)),
                  ),
                  _divider(),
                  // Zoom Controls
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Zoom Out Timeline (Ctrl - or Ctrl+Wheel)',
                    icon: const Icon(Icons.zoom_out_rounded,
                        size: 18, color: Color(0xFF06B6D4)),
                    onPressed: widget.onZoomOut,
                  ),
                  SizedBox(
                    width: 82,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape:
                            const RoundSliderThumbShape(enabledThumbRadius: 5),
                      ),
                      child: Slider(
                        value: widget.pixelsPerSecond.clamp(8.0, 120.0),
                        min: 8.0,
                        max: 120.0,
                        activeColor: const Color(0xFF06B6D4),
                        inactiveColor: Colors.white12,
                        onChanged: widget.onZoomChanged,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Zoom In Timeline (Ctrl + or Ctrl+Wheel)',
                    icon: const Icon(Icons.zoom_in_rounded,
                        size: 18, color: Color(0xFF06B6D4)),
                    onPressed: widget.onZoomIn,
                  ),
                  Text('$zoomPct%',
                      style: const TextStyle(
                          fontSize: 10.5,
                          fontFamily: 'Consolas',
                          color: Colors.white70)),
                  const SizedBox(width: 5),
                  Tooltip(
                    message: 'Fit entire timeline into view',
                    child: InkWell(
                      onTap: () {
                        final fitPps =
                            (950.0 / widget.totalSec.clamp(5.0, 3600.0))
                                .clamp(8.0, 120.0);
                        widget.onZoomChanged(fitPps);
                      },
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text('Fit',
                            style: TextStyle(
                                fontSize: 10, color: Colors.white70)),
                      ),
                    ),
                  ),
                  if (hasExportables) ...[
                    const SizedBox(width: 10),
                    ElevatedButton.icon(
                      onPressed: (widget.isProcessing || !hasVideos)
                          ? null
                          : widget.onExportTimeline,
                      icon: const Icon(Icons.movie_creation_rounded, size: 14),
                      label: Text('Export ($exportBadgeCount Tracks)'),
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

          // SCROLLABLE TRACKS + TIME RULER + GRID + WAVEFORMS + C1 CAPTIONS + PLAYHEAD
          Expanded(
            child: Listener(
              onPointerSignal: _handlePointerSignal,
              child: SingleChildScrollView(
                controller: _verticalCtrl,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // LEFT TRACK HEADERS (C1 -> V2+ -> V1 -> A1 -> A2+)
                    SizedBox(
                      width: trackHeaderWidth,
                      child: Column(
                        children: [
                          // Timecode Header Cell
                          Container(
                            height: 28,
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0B1120),
                              border: Border(
                                right: BorderSide(
                                    color: Colors.white.withAlpha(18)),
                                bottom: BorderSide(
                                    color: Colors.white.withAlpha(18)),
                              ),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  _formatDuration(widget.currentPos),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: 'Consolas',
                                    color: Color(0xFF06B6D4),
                                  ),
                                ),
                                const Spacer(),
                                const Text(
                                  'R-Click Clips',
                                  style: TextStyle(
                                      fontSize: 9, color: Colors.white38),
                                ),
                              ],
                            ),
                          ),

                          // 0. NON-DESTRUCTIVE C1 CAPTIONS TRACK HEADER
                          _buildCaptionsTrackHeader(captionTrackHeight),

                          // 1. Visual Overlay Tracks (V2, V3...)
                          ...visualEntries.asMap().entries.map((item) {
                            final vNum = visualEntries.length - item.key + 1;
                            final idx = item.value.key;
                            final layer = item.value.value;
                            final isSelected =
                                layer.id == widget.selectedLayerId;
                            final color = layer.type == 'text'
                                ? const Color(0xFFA855F7)
                                : layer.type == 'shape'
                                    ? Colors.amberAccent
                                    : const Color(0xFF06B6D4);
                            return _buildOverlayHeader('V$vNum', idx, layer,
                                isSelected, color, trackHeight);
                          }),

                          // 2. Main Video Track (V1)
                          Container(
                            height: trackHeight,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: widget.selectedClipId != null &&
                                      widget.selectedClipTarget == 'video'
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
                                  width: 26,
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text('VIDEO',
                                          style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.bold)),
                                      Text('${widget.clips.length} clip(s)',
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

                          // 3. Linked Main Audio Track (A1) + Auto-Duck Switch
                          Container(
                            height: trackHeight,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: widget.selectedClipId != null &&
                                      widget.selectedClipTarget == 'audio'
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
                                  width: 26,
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                                Tooltip(
                                  message:
                                      'Auto-Ducking: Lower background music (A2+) when A1 voice speaks',
                                  child: InkWell(
                                    onTap: widget.isProcessing
                                        ? null
                                        : () => widget.onToggleAutoDucking(
                                            !widget.autoDucking),
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: widget.autoDucking
                                            ? Colors.greenAccent.withAlpha(35)
                                            : Colors.white.withAlpha(10),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: widget.autoDucking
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
                                            color: widget.autoDucking
                                                ? Colors.greenAccent
                                                : Colors.white54,
                                          ),
                                          const SizedBox(width: 3),
                                          Text(
                                            widget.autoDucking
                                                ? 'Duck ON'
                                                : 'Duck',
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.bold,
                                              color: widget.autoDucking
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

                          // 4. Extra Audio Tracks at the Bottom (A2, A3...)
                          ...audioEntries.asMap().entries.map((item) {
                            final aNum = item.key + 2;
                            final idx = item.value.key;
                            final layer = item.value.value;
                            final isSelected =
                                layer.id == widget.selectedLayerId;
                            return _buildOverlayHeader('A$aNum', idx, layer,
                                isSelected, Colors.greenAccent, trackHeight);
                          }),
                        ],
                      ),
                    ),

                    // RIGHT TIMELINE CANVAS
                    Expanded(
                      child: Scrollbar(
                        controller: _horizontalCtrl,
                        thumbVisibility: true,
                        child: SingleChildScrollView(
                          controller: _horizontalCtrl,
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: timelineWidth,
                            child: Stack(
                              children: [
                                // Subtle vertical timeline grid lines behind tracks
                                Positioned.fill(
                                  top: 28,
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      painter: _TimelineGridPainter(
                                        pixelsPerSecond: widget.pixelsPerSecond,
                                        totalSeconds: widget.totalSec,
                                      ),
                                    ),
                                  ),
                                ),

                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // Time Ruler
                                    GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTapDown: (d) => widget.onSeek(
                                          d.localPosition.dx /
                                              widget.pixelsPerSecond),
                                      onHorizontalDragUpdate: (d) =>
                                          widget.onSeek(d.localPosition.dx /
                                              widget.pixelsPerSecond),
                                      child: Container(
                                        height: 28,
                                        width: timelineWidth,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF0B1120),
                                          border: Border(
                                              bottom: BorderSide(
                                                  color: Colors.white
                                                      .withAlpha(20))),
                                        ),
                                        child: CustomPaint(
                                          painter: _TimeRulerPainter(
                                            pixelsPerSecond:
                                                widget.pixelsPerSecond,
                                            totalSeconds: widget.totalSec,
                                          ),
                                        ),
                                      ),
                                    ),

                                    // 0. NON-DESTRUCTIVE C1 CAPTIONS LANE
                                    _buildCaptionsLane(
                                        timelineWidth, captionTrackHeight),

                                    // 1. Visual Overlay Lanes (V2+)
                                    ...visualEntries.map((entry) =>
                                        _buildOverlayLane(entry.key,
                                            entry.value, timelineWidth, trackHeight)),

                                    // 2. Main Video Lane (V1)
                                    Container(
                                      height: trackHeight,
                                      width: timelineWidth,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0B1120)
                                            .withAlpha(140),
                                        border: Border(
                                            bottom: BorderSide(
                                                color: Colors.white
                                                    .withAlpha(14))),
                                      ),
                                      child: Stack(
                                        children: [
                                          Positioned.fill(
                                            child: GestureDetector(
                                              behavior:
                                                  HitTestBehavior.translucent,
                                              onTapDown: (d) => widget.onSeek(
                                                  d.localPosition.dx /
                                                      widget.pixelsPerSecond),
                                            ),
                                          ),
                                          for (final clip in widget.clips)
                                            _buildVideoClipBlock(
                                                context, clip, timelineWidth),
                                        ],
                                      ),
                                    ),

                                    // 3. Linked Main Audio Lane (A1) with Waveform
                                    Container(
                                      height: trackHeight,
                                      width: timelineWidth,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0B1120)
                                            .withAlpha(140),
                                        border: Border(
                                            bottom: BorderSide(
                                                color: Colors.white
                                                    .withAlpha(14))),
                                      ),
                                      child: Stack(
                                        children: [
                                          Positioned.fill(
                                            child: GestureDetector(
                                              behavior:
                                                  HitTestBehavior.translucent,
                                              onTapDown: (d) => widget.onSeek(
                                                  d.localPosition.dx /
                                                      widget.pixelsPerSecond),
                                            ),
                                          ),
                                          for (final clip in widget.clips)
                                            if (clip.hasAudio)
                                              _buildAudioClipBlock(
                                                  context, clip, timelineWidth),
                                        ],
                                      ),
                                    ),

                                    // 4. Extra Audio Lanes at Bottom (A2+)
                                    ...audioEntries.map((entry) =>
                                        _buildOverlayLane(entry.key,
                                            entry.value, timelineWidth, trackHeight)),
                                  ],
                                ),

                                // Golden Magnetic Snap Guide Line
                                if (_activeSnapLineX != null)
                                  Positioned(
                                    left: _activeSnapLineX!,
                                    top: 0,
                                    bottom: 0,
                                    child: IgnorePointer(
                                      child: Container(
                                        width: 1.5,
                                        color: const Color(0xFFFACC15),
                                      ),
                                    ),
                                  ),

                                // Draggable Cyan Playhead Line
                                Positioned(
                                  left: (playheadX - 8)
                                      .clamp(0.0, timelineWidth),
                                  top: 0,
                                  bottom: 0,
                                  width: 16,
                                  child: Column(
                                    children: [
                                      MouseRegion(
                                        cursor: SystemMouseCursors.grab,
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onHorizontalDragUpdate: (d) {
                                            final nextSec = (playheadX +
                                                    d.delta.dx) /
                                                widget.pixelsPerSecond;
                                            widget.onSeek(nextSec);
                                          },
                                          child: Container(
                                            width: 14,
                                            height: 15,
                                            decoration: const BoxDecoration(
                                              color: Color(0xFF06B6D4),
                                              borderRadius: BorderRadius.only(
                                                topLeft: Radius.circular(3),
                                                topRight: Radius.circular(3),
                                                bottomLeft: Radius.circular(7),
                                                bottomRight: Radius.circular(7),
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Color(0xFF06B6D4),
                                                  blurRadius: 6,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: IgnorePointer(
                                          child: Container(
                                            width: 2,
                                            color: const Color(0xFF06B6D4),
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
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCaptionsTrackHeader(double height) {
    final hasSelection = widget.selectedCaptionId != null;
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: hasSelection
            ? const Color(0xFFFACC15).withAlpha(32)
            : const Color(0xFF0F172A),
        border: Border(
          right: BorderSide(color: Colors.white.withAlpha(18)),
          bottom: BorderSide(color: Colors.white.withAlpha(14)),
        ),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 26,
            child: Center(
              child: Text(
                'C1',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFFACC15),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CAPTIONS',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: widget.captionTrackVisible
                        ? Colors.white
                        : Colors.white38,
                  ),
                ),
                Text(
                  widget.captions.isEmpty
                      ? 'SRT Layer'
                      : '${widget.captions.length} blocks',
                  style: const TextStyle(fontSize: 9, color: Colors.white54),
                ),
              ],
            ),
          ),
          if (widget.onAddCaptionAtPlayhead != null)
            Tooltip(
              message: 'Add Caption Block at Playhead',
              child: InkWell(
                onTap: widget.isProcessing
                    ? null
                    : widget.onAddCaptionAtPlayhead,
                child: const Padding(
                  padding: EdgeInsets.all(3),
                  child: Icon(Icons.add_box_outlined,
                      size: 14, color: Color(0xFFFACC15)),
                ),
              ),
            ),
          if (widget.onImportSrt != null)
            Tooltip(
              message: 'Import .SRT File onto C1 Track',
              child: InkWell(
                onTap: widget.isProcessing ? null : widget.onImportSrt,
                child: const Padding(
                  padding: EdgeInsets.all(3),
                  child: Icon(Icons.upload_file_rounded,
                      size: 14, color: Color(0xFF06B6D4)),
                ),
              ),
            ),
          if (widget.onToggleCaptionTrackVisibility != null)
            Tooltip(
              message: widget.captionTrackVisible
                  ? 'Hide Captions Track'
                  : 'Show Captions Track',
              child: InkWell(
                onTap: widget.onToggleCaptionTrackVisibility,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(
                    widget.captionTrackVisible
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                    size: 14,
                    color: widget.captionTrackVisible
                        ? Colors.white70
                        : Colors.white24,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCaptionsLane(double timelineWidth, double height) {
    return Container(
      height: height,
      width: timelineWidth,
      decoration: BoxDecoration(
        color: const Color(0xFF0B1120).withAlpha(155),
        border: Border(bottom: BorderSide(color: Colors.white.withAlpha(14))),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapDown: (d) =>
                  widget.onSeek(d.localPosition.dx / widget.pixelsPerSecond),
            ),
          ),
          if (widget.captions.isEmpty)
            Positioned(
              left: 10,
              top: 7,
              bottom: 7,
              child: InkWell(
                onTap: widget.isProcessing ? null : widget.onImportSrt,
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFACC15).withAlpha(14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                        color: const Color(0xFFFACC15).withAlpha(55)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.closed_caption_rounded,
                          size: 13, color: Color(0xFFFACC15)),
                      SizedBox(width: 6),
                      Text(
                        'Click to Import .SRT or Generate Captions in Text Tab (Live Non-Destructive Layer)',
                        style: TextStyle(fontSize: 10.5, color: Colors.white54),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            for (final cap in widget.captions)
              _buildCaptionBlock(context, cap, timelineWidth),
        ],
      ),
    );
  }

  Widget _buildCaptionBlock(
    BuildContext context,
    CaptionItem cap,
    double timelineWidth,
  ) {
    final isSelected = cap.id == widget.selectedCaptionId;
    final leftPx =
        (cap.startSec * widget.pixelsPerSecond).clamp(0.0, timelineWidth);
    final widthPx =
        (cap.durationSec * widget.pixelsPerSecond).clamp(32.0, timelineWidth);

    return Positioned(
      left: leftPx,
      top: 4,
      bottom: 4,
      width: widthPx,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: GestureDetector(
          onTap: () {
            widget.onSelectCaption?.call(cap);
            widget.onSeek(cap.startSec + 0.05);
          },
          onSecondaryTapUp: (d) =>
              _showCaptionContextMenu(context, d.globalPosition, cap),
          onHorizontalDragUpdate: (d) {
            final dur = cap.durationSec;
            final rawStart =
                cap.startSec + (d.delta.dx / widget.pixelsPerSecond);
            final snappedStart = _snapTime(rawStart, ignoreId: cap.id);
            cap.startSec = snappedStart;
            cap.endSec = snappedStart + dur;
            widget.onLayerChanged();
          },
          onHorizontalDragEnd: (_) => _clearSnapLine(),
          onHorizontalDragCancel: _clearSnapLine,
          child: Container(
            decoration: BoxDecoration(
              color: widget.captionTrackVisible
                  ? const Color(0xFFFACC15).withAlpha(isSelected ? 120 : 52)
                  : Colors.white10,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: isSelected
                    ? Colors.white
                    : (widget.captionTrackVisible
                        ? const Color(0xFFFACC15)
                        : Colors.white24),
                width: isSelected ? 1.8 : 1,
              ),
            ),
            child: Row(
              children: [
                MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (d) {
                      final nextStart = _snapTime(
                        cap.startSec + (d.delta.dx / widget.pixelsPerSecond),
                        ignoreId: cap.id,
                      );
                      if (cap.endSec - nextStart >= 0.25) {
                        cap.startSec = nextStart;
                        widget.onLayerChanged();
                      }
                    },
                    onHorizontalDragEnd: (_) => _clearSnapLine(),
                    child: Container(
                      width: 6,
                      height: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(isSelected ? 180 : 60),
                        borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(4)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    cap.text.replaceAll('\n', ' '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: widget.captionTrackVisible
                          ? Colors.white
                          : Colors.white38,
                    ),
                  ),
                ),
                MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (d) {
                      final nextEnd = _snapTime(
                        cap.endSec + (d.delta.dx / widget.pixelsPerSecond),
                        ignoreId: cap.id,
                      );
                      if (nextEnd - cap.startSec >= 0.25) {
                        cap.endSec = nextEnd;
                        widget.onLayerChanged();
                      }
                    },
                    onHorizontalDragEnd: (_) => _clearSnapLine(),
                    child: Container(
                      width: 6,
                      height: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(isSelected ? 180 : 60),
                        borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(4)),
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

  Widget _buildVideoClipBlock(
    BuildContext context,
    VideoClipItem clip,
    double timelineWidth,
  ) {
    final isSelected =
        clip.id == widget.selectedClipId && widget.selectedClipTarget == 'video';
    final leftPx =
        (clip.startSec * widget.pixelsPerSecond).clamp(0.0, timelineWidth);
    final widthPx =
        (clip.durationSec * widget.pixelsPerSecond).clamp(52.0, timelineWidth);
    final hasSpeed = (clip.speed - 1.0).abs() > 0.05;

    return Positioned(
      left: leftPx,
      top: 4,
      bottom: 4,
      width: widthPx,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: GestureDetector(
          onTap: () => widget.onSelectClip(clip, 'video'),
          onSecondaryTapUp: (d) =>
              _showClipContextMenu(context, d.globalPosition, clip, 'video'),
          onHorizontalDragUpdate: (d) {
            final rawStart =
                clip.startSec + (d.delta.dx / widget.pixelsPerSecond);
            clip.startSec = _snapTime(rawStart, ignoreId: clip.id);
            widget.onLayerChanged();
          },
          onHorizontalDragEnd: (_) => _clearSnapLine(),
          onHorizontalDragCancel: _clearSnapLine,
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isSelected
                    ? [
                        const Color(0xFF06B6D4).withAlpha(165),
                        const Color(0xFF0284C7).withAlpha(120),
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
                      final deltaSec = d.delta.dx / widget.pixelsPerSecond;
                      if (clip.durationSec - deltaSec >= 0.5 &&
                          clip.startSec + deltaSec >= 0.0) {
                        clip.startSec += deltaSec;
                        clip.trimStartSec =
                            (clip.trimStartSec + deltaSec).clamp(0.0, 9999.0);
                        clip.durationSec -= deltaSec;
                        widget.onLayerChanged();
                      }
                    },
                    child: Container(
                      width: 8,
                      height: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(isSelected ? 200 : 85),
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
                if (hasSpeed)
                  Container(
                    margin: const EdgeInsets.only(right: 4),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: const Color(0xFFA855F7).withAlpha(180),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${clip.speed.toStringAsFixed(1)}x',
                      style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                  ),
                InkWell(
                  onTap: () => widget.onDeleteClip(clip),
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
                      final deltaSec = d.delta.dx / widget.pixelsPerSecond;
                      clip.durationSec = (clip.durationSec + deltaSec)
                          .clamp(0.5, clip.sourceDurationSec);
                      widget.onLayerChanged();
                    },
                    child: Container(
                      width: 8,
                      height: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(isSelected ? 200 : 85),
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

  Widget _buildAudioClipBlock(
    BuildContext context,
    VideoClipItem clip,
    double timelineWidth,
  ) {
    final isSelected =
        clip.id == widget.selectedClipId && widget.selectedClipTarget == 'audio';
    final leftPx =
        (clip.startSec * widget.pixelsPerSecond).clamp(0.0, timelineWidth);
    final widthPx =
        (clip.durationSec * widget.pixelsPerSecond).clamp(52.0, timelineWidth);
    final hasFade = clip.fadeInSec > 0.05 || clip.fadeOutSec > 0.05;

    return Positioned(
      left: leftPx,
      top: 4,
      bottom: 4,
      width: widthPx,
      child: GestureDetector(
        onTap: () => widget.onSelectClip(clip, 'audio'),
        onSecondaryTapUp: (d) =>
            _showClipContextMenu(context, d.globalPosition, clip, 'audio'),
        onHorizontalDragUpdate: (d) {
          final rawStart =
              clip.startSec + (d.delta.dx / widget.pixelsPerSecond);
          clip.startSec = _snapTime(rawStart, ignoreId: clip.id);
          widget.onLayerChanged();
        },
        onHorizontalDragEnd: (_) => _clearSnapLine(),
        onHorizontalDragCancel: _clearSnapLine,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Container(
            decoration: BoxDecoration(
              color: clip.isAudioMuted
                  ? Colors.white10
                  : Colors.greenAccent.withAlpha(isSelected ? 95 : 42),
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
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (!clip.isAudioMuted)
                  IgnorePointer(
                    child: CustomPaint(
                      painter: _WaveformPainter(
                        seed: clip.name.hashCode,
                        color: Colors.greenAccent.withAlpha(75),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    children: [
                      InkWell(
                        onTap: () => widget.onToggleClipLink(clip),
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
                          '${clip.name} Audio${hasFade ? " [Fade]" : ""}${clip.isAudioMuted ? " [Muted]" : ""}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: clip.isAudioMuted
                                ? Colors.white38
                                : Colors.white,
                          ),
                        ),
                      ),
                      if (!clip.isAudioLinked || isSelected)
                        InkWell(
                          onTap: () => widget.onDeleteClipAudio(clip),
                          child: const Tooltip(
                            message: 'Delete Audio Track Only',
                            child: Icon(Icons.delete_outline_rounded,
                                size: 13, color: Colors.redAccent),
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
  }

  Widget _buildOverlayHeader(
    String tag,
    int idx,
    TimelineLayer layer,
    bool isSelected,
    Color color,
    double height,
  ) {
    final isEmptyVideo = layer.type == 'empty_video';
    final isEmptyAudio = layer.type == 'empty_audio';
    final headerTitle = isEmptyVideo
        ? 'VIDEO LAYER'
        : isEmptyAudio
            ? 'AUDIO LAYER'
            : layer.type.toUpperCase();
    final headerSub = (isEmptyVideo || isEmptyAudio) ? 'Open Track' : layer.name;

    return InkWell(
      onTap: (isEmptyVideo || isEmptyAudio)
          ? null
          : () => widget.onSelectLayer(layer),
      child: Container(
        height: height,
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
              width: 26,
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
                  Text(headerTitle,
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: layer.isVisible
                              ? Colors.white
                              : Colors.white38)),
                  Text(headerSub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 9.5, color: Colors.white54)),
                ],
              ),
            ),
            if (!isEmptyVideo && !isEmptyAudio)
              InkWell(
                onTap: () => widget.onToggleVisibility(idx),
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
              onTap: () => widget.onDeleteLayer(idx),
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
    int idx,
    TimelineLayer layer,
    double timelineWidth,
    double trackHeight,
  ) {
    // Open Video Layer (V2+): User can add ANYTHING (Video, Image, Text, Shape) right here
    if (layer.type == 'empty_video') {
      return Container(
        height: trackHeight,
        width: timelineWidth,
        decoration: BoxDecoration(
          color: const Color(0xFF0B1120).withAlpha(135),
          border: Border(bottom: BorderSide(color: Colors.white.withAlpha(12))),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTapDown: (d) =>
                    widget.onSeek(d.localPosition.dx / widget.pixelsPerSecond),
              ),
            ),
            Positioned(
              left: 10,
              top: 7,
              bottom: 7,
              child: PopupMenuButton<String>(
                enabled: !widget.isProcessing,
                color: const Color(0xFF151E32),
                onSelected: (choice) =>
                    widget.onPopulateEmptyTrack?.call(idx, choice),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'video',
                    child: Row(children: [
                      Icon(Icons.videocam_rounded,
                          size: 16, color: Color(0xFF06B6D4)),
                      SizedBox(width: 8),
                      Text('Add Video Clip'),
                    ]),
                  ),
                  PopupMenuItem(
                    value: 'image',
                    child: Row(children: [
                      Icon(Icons.image_rounded,
                          size: 16, color: Color(0xFF06B6D4)),
                      SizedBox(width: 8),
                      Text('Add Image / Logo'),
                    ]),
                  ),
                  PopupMenuItem(
                    value: 'text',
                    child: Row(children: [
                      Icon(Icons.title_rounded,
                          size: 16, color: Color(0xFFA855F7)),
                      SizedBox(width: 8),
                      Text('Add Text'),
                    ]),
                  ),
                  PopupMenuItem(
                    value: 'shape',
                    child: Row(children: [
                      Icon(Icons.category_rounded,
                          size: 16, color: Colors.amberAccent),
                      SizedBox(width: 8),
                      Text('Add Shape'),
                    ]),
                  ),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: const Color(0xFF06B6D4).withAlpha(18),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                        color: const Color(0xFF06B6D4).withAlpha(90)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_circle_outline_rounded,
                          size: 14, color: Color(0xFF06B6D4)),
                      SizedBox(width: 6),
                      Text(
                        '+ Add Anything to This Video Layer (Video / Image / Text / Shape)',
                        style: TextStyle(fontSize: 10.5, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Open Audio Layer (A2+): User can click to add any Audio file right here
    if (layer.type == 'empty_audio') {
      return Container(
        height: trackHeight,
        width: timelineWidth,
        decoration: BoxDecoration(
          color: const Color(0xFF0B1120).withAlpha(135),
          border: Border(bottom: BorderSide(color: Colors.white.withAlpha(12))),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTapDown: (d) =>
                    widget.onSeek(d.localPosition.dx / widget.pixelsPerSecond),
              ),
            ),
            Positioned(
              left: 10,
              top: 7,
              bottom: 7,
              child: InkWell(
                onTap: widget.isProcessing
                    ? null
                    : () => widget.onPopulateEmptyTrack?.call(idx, 'audio'),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: Colors.greenAccent.withAlpha(18),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.greenAccent.withAlpha(90)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_circle_outline_rounded,
                          size: 14, color: Colors.greenAccent),
                      SizedBox(width: 6),
                      Text(
                        '+ Add Audio / Music / Voiceover to This Track',
                        style: TextStyle(fontSize: 10.5, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final isSelected = layer.id == widget.selectedLayerId;
    final leftPx = layer.startSec * widget.pixelsPerSecond;
    final widthPx =
        ((layer.endSec - layer.startSec).clamp(0.5, 9999.0)) *
            widget.pixelsPerSecond;
    final baseColor = layer.type == 'text'
        ? const Color(0xFFA855F7)
        : layer.type == 'shape'
            ? ColorUtils.parseColor(layer.color, fallback: Colors.amberAccent)
            : layer.type == 'image'
                ? const Color(0xFF06B6D4)
                : Colors.greenAccent;

    return Container(
      height: trackHeight,
      width: timelineWidth,
      decoration: BoxDecoration(
        color: const Color(0xFF0B1120).withAlpha(135),
        border: Border(bottom: BorderSide(color: Colors.white.withAlpha(12))),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapDown: (d) =>
                  widget.onSeek(d.localPosition.dx / widget.pixelsPerSecond),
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
                onTap: () => widget.onSelectLayer(layer),
                onSecondaryTapUp: (d) =>
                    _showLayerContextMenu(context, d.globalPosition, idx, layer),
                onHorizontalDragUpdate: (details) {
                  final deltaSec = details.delta.dx / widget.pixelsPerSecond;
                  final duration = layer.endSec - layer.startSec;
                  final snappedStart =
                      _snapTime(layer.startSec + deltaSec, ignoreId: layer.id);
                  layer.startSec = snappedStart;
                  layer.endSec = snappedStart + duration;
                  widget.onLayerChanged();
                },
                onHorizontalDragEnd: (_) => _clearSnapLine(),
                onHorizontalDragCancel: _clearSnapLine,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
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
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (layer.type == 'audio' && layer.isVisible)
                          IgnorePointer(
                            child: CustomPaint(
                              painter: _WaveformPainter(
                                seed: layer.name.hashCode,
                                color: Colors.greenAccent.withAlpha(70),
                              ),
                            ),
                          ),
                        Row(
                          children: [
                            MouseRegion(
                              cursor: SystemMouseCursors.resizeLeftRight,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onHorizontalDragUpdate: (details) {
                                  final nextStart = _snapTime(
                                    layer.startSec +
                                        (details.delta.dx /
                                            widget.pixelsPerSecond),
                                    ignoreId: layer.id,
                                  );
                                  if (layer.endSec - nextStart >= 0.4) {
                                    layer.startSec = nextStart;
                                    widget.onLayerChanged();
                                  }
                                },
                                onHorizontalDragEnd: (_) => _clearSnapLine(),
                                child: Container(
                                  width: 7,
                                  height: double.infinity,
                                  color: Colors.white
                                      .withAlpha(isSelected ? 160 : 65),
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Icon(
                              layer.type == 'shape'
                                  ? Icons.category_rounded
                                  : layer.type == 'text'
                                      ? Icons.title_rounded
                                      : layer.type == 'audio'
                                          ? Icons.audiotrack_rounded
                                          : Icons.image_rounded,
                              size: 13,
                              color: Colors.white.withAlpha(200),
                            ),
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
                                  final nextEnd = _snapTime(
                                    layer.endSec +
                                        (details.delta.dx /
                                            widget.pixelsPerSecond),
                                    ignoreId: layer.id,
                                  );
                                  if (nextEnd - layer.startSec >= 0.4) {
                                    layer.endSec = nextEnd;
                                    widget.onLayerChanged();
                                  }
                                },
                                onHorizontalDragEnd: (_) => _clearSnapLine(),
                                child: Container(
                                  width: 8,
                                  height: double.infinity,
                                  color: Colors.white
                                      .withAlpha(isSelected ? 160 : 80),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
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

  _TimeRulerPainter({
    required this.pixelsPerSecond,
    required this.totalSeconds,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final majorPaint = Paint()
      ..color = Colors.white54
      ..strokeWidth = 1.2;
    final minorPaint = Paint()
      ..color = Colors.white12
      ..strokeWidth = 1.0;

    final step = pixelsPerSecond >= 45 ? 1 : (pixelsPerSecond >= 20 ? 5 : 10);

    for (int sec = 0; sec <= totalSeconds.ceil(); sec++) {
      final x = sec * pixelsPerSecond;
      if (x > size.width) break;

      final isMajor = sec % step == 0;
      canvas.drawLine(
        Offset(x, isMajor ? size.height - 12 : size.height - 5),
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
              color: Colors.white60,
              fontSize: 10,
              fontFamily: 'Consolas',
            ),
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

class _TimelineGridPainter extends CustomPainter {
  final double pixelsPerSecond;
  final double totalSeconds;

  _TimelineGridPainter({
    required this.pixelsPerSecond,
    required this.totalSeconds,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = Colors.white.withAlpha(10)
      ..strokeWidth = 1.0;

    final step = pixelsPerSecond >= 45 ? 1 : (pixelsPerSecond >= 20 ? 5 : 10);
    for (int sec = 0; sec <= totalSeconds.ceil(); sec += step) {
      final x = sec * pixelsPerSecond;
      if (x > size.width) break;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _TimelineGridPainter oldDelegate) {
    return oldDelegate.pixelsPerSecond != pixelsPerSecond ||
        oldDelegate.totalSeconds != totalSeconds;
  }
}

class _WaveformPainter extends CustomPainter {
  final int seed;
  final Color color;

  _WaveformPainter({required this.seed, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;

    final rng = math.Random(seed);
    final midY = size.height * 0.52;
    const barGap = 4.0;
    final maxAmp = size.height * 0.36;

    for (double x = 4; x < size.width - 4; x += barGap) {
      final amp = (0.18 + rng.nextDouble() * 0.82) * maxAmp;
      canvas.drawLine(Offset(x, midY - amp), Offset(x, midY + amp), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) =>
      oldDelegate.seed != seed || oldDelegate.color != color;
}
