import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/editor_models.dart';
import '../services/ffmpeg_service.dart';
import 'color_picker_dialog.dart';
import 'properties_panel.dart';

class TimelinePanel extends StatefulWidget {
  final List<VideoClipItem> clips;
  final String? selectedClipId;
  final String selectedClipTarget;
  final List<TimelineLayer> layers;
  final String? selectedLayerId;
  final List<CaptionItem> captions;
  final String? selectedCaptionId;
  final bool captionTrackVisible;
  final List<CaptionTrackData> extraCaptionTracks;
  final String activeCaptionTrackId;
  final List<TimelineMarker> markers;
  final String? previewPath;
  final Duration currentPos;
  final Duration totalDur;
  final double totalSec;
  final bool isPlaying;
  final bool isProcessing;
  final double pixelsPerSecond;
  final String selectedTransition;
  final Map<int, String> perCutTransitions;
  final Map<int, double> perCutDurations;
  final int selectedCutIndex;
  final bool isDraggingTransition;
  final void Function(int cutIdx, String transitionId)? onDropCutTransition;
  final void Function(int cutIdx)? onSelectCutTransition;
  final void Function(int cutIdx)? onRemoveCutTransition;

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
  final void Function(String trackId)? onSelectCaptionTrack;
  final void Function(String trackId, CaptionItem cap)? onSelectExtraCaption;
  final void Function(String trackId, CaptionItem cap)? onDeleteExtraCaption;
  final void Function(String trackId)? onToggleExtraCaptionTrackVisibility;
  final void Function(String trackId)? onDeleteExtraCaptionTrack;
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
  final void Function(String path)? onDropResource;

  // Vertical Track Movement Callbacks (V1 <-> V2/V3 & A1 <-> A2/A3/A4)
  final void Function(int layerIdx, int direction)? onMoveLayerTrack;
  final void Function(int layerIdx, int targetTrackNum)? onMoveLayerToAudioTrack;
  final void Function(VideoClipItem clip, String target, int direction)?
      onMoveClipTrack;

  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final VoidCallback onSaveProject;
  final VoidCallback onLoadProject;
  final void Function(bool val) onToggleAutoDucking;
  final void Function(double timeSec)? onAddMarker;
  final void Function(TimelineMarker marker)? onEditMarker;
  final void Function(TimelineMarker marker)? onDeleteMarker;
  final void Function(List<String> preselectedLayerIds)? onNestLayers;
  final void Function(int nestLayerIdx)? onUnnestLayer;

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
    this.extraCaptionTracks = const [],
    this.activeCaptionTrackId = 'C1',
    this.markers = const [],
    required this.previewPath,
    required this.currentPos,
    required this.totalDur,
    required this.totalSec,
    required this.isPlaying,
    required this.isProcessing,
    required this.pixelsPerSecond,
    required this.selectedTransition,
    this.perCutTransitions = const {},
    this.perCutDurations = const {},
    this.selectedCutIndex = 0,
    this.isDraggingTransition = false,
    this.onDropCutTransition,
    this.onSelectCutTransition,
    this.onRemoveCutTransition,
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
    this.onSelectCaptionTrack,
    this.onSelectExtraCaption,
    this.onDeleteExtraCaption,
    this.onToggleExtraCaptionTrackVisibility,
    this.onDeleteExtraCaptionTrack,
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
    this.onDropResource,
    this.onMoveLayerTrack,
    this.onMoveLayerToAudioTrack,
    this.onMoveClipTrack,
    required this.onUndo,
    required this.onRedo,
    required this.onSaveProject,
    required this.onLoadProject,
    required this.onToggleAutoDucking,
    this.onAddMarker,
    this.onEditMarker,
    this.onDeleteMarker,
    this.onNestLayers,
    this.onUnnestLayer,
  });

  @override
  State<TimelinePanel> createState() => _TimelinePanelState();
}

class _TimelinePanelState extends State<TimelinePanel> {
  static const double _minPps = 0.5;
  static const double _maxPps = 150.0;
  static const double _minTrackHeight = 22.0;
  static const double _maxTrackHeight = 68.0;
  static const double _trackHeaderWidth = 58.0;
  static const double _rulerHeight = 24.0;

  final ScrollController _horizontalCtrl = ScrollController();
  final ScrollController _verticalCtrl = ScrollController();

  bool _snapEnabled = true;
  bool _isResourceHovering = false;
  double _trackHeight = 26.0;
  double? _activeSnapLineX;
  double _lastViewportWidth = 1000.0;
  double _hScrollRatio = 0.0;
  double _hThumbRatio = 1.0;

  // Accumulated vertical drag delta for smooth track-to-track switching
  double _verticalDragAccum = 0.0;

  // Smooth 60fps Playhead Scrubbing state
  double? _scrubSec;
  bool _wasPlayingBeforeScrub = false;

  final Set<String> _lockedTracks = {};

  double get _captionTrackHeight => (_trackHeight - 2.0).clamp(20.0, 64.0);

  double _pinchStartPps = 24.0;
  bool _isTrackpadPanZooming = false;

  Offset? _marqueeStart;
  Offset? _marqueeCurrent;
  final Set<String> _multiSelectedCaptionIds = {};
  final Set<String> _multiSelectedClipIds = {};
  final Set<String> _multiSelectedLayerIds = {};

  int get _totalMultiSelected =>
      _multiSelectedCaptionIds.length +
      _multiSelectedClipIds.length +
      _multiSelectedLayerIds.length;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleTimelineKey);
    _horizontalCtrl.addListener(_syncBottomScrollbar);
  }

  @override
  void dispose() {
    _horizontalCtrl.removeListener(_syncBottomScrollbar);
    HardwareKeyboard.instance.removeHandler(_handleTimelineKey);
    _horizontalCtrl.dispose();
    _verticalCtrl.dispose();
    super.dispose();
  }

  void _syncBottomScrollbar() {
    if (!mounted || !_horizontalCtrl.hasClients) return;
    final pos = _horizontalCtrl.position;
    final maxExtent = pos.maxScrollExtent;
    final viewExtent = pos.viewportDimension;
    final totalExtent = maxExtent + viewExtent;
    final thumb = totalExtent > 0
        ? (viewExtent / totalExtent).clamp(0.12, 1.0)
        : 1.0;
    final ratio =
        maxExtent > 0 ? (pos.pixels / maxExtent).clamp(0.0, 1.0) : 0.0;
    if ((thumb - _hThumbRatio).abs() > 0.005 ||
        (ratio - _hScrollRatio).abs() > 0.005) {
      setState(() {
        _hThumbRatio = thumb;
        _hScrollRatio = ratio;
      });
    }
  }

  void _setHorizontalFromRatio(double ratio) {
    if (!_horizontalCtrl.hasClients) return;
    final maxExtent = _horizontalCtrl.position.maxScrollExtent;
    if (maxExtent <= 0) return;
    _horizontalCtrl.jumpTo((ratio.clamp(0.0, 1.0)) * maxExtent);
  }

  bool _isTrackLocked(String tag) => _lockedTracks.contains(tag);

  void _toggleTrackLock(String tag) {
    setState(() {
      if (_lockedTracks.contains(tag)) {
        _lockedTracks.remove(tag);
      } else {
        _lockedTracks.add(tag);
      }
    });
  }

  /// Moves layers vertically across tracks (including A1 <-> A2 <-> A3 <-> A4)
  void _moveLayerVertical(int idx, int direction) {
    if (widget.onMoveLayerTrack != null) {
      widget.onMoveLayerTrack!(idx, direction);
      return;
    }
    if (idx < 0 || idx >= widget.layers.length) return;
    final layer = widget.layers[idx];
    final isAudio = layer.type == 'audio' || layer.type == 'empty_audio';

    if (layer.type == 'audio' && layer.position == 'a1' && direction > 0) {
      layer.position = 'a2';
      widget.onLayerChanged();
      return;
    }

    int step = isAudio ? direction : -direction;
    int target = idx + step;
    while (target >= 0 && target < widget.layers.length) {
      final targetLayer = widget.layers[target];
      final targetIsAudio = targetLayer.type == 'audio' ||
          targetLayer.type == 'empty_audio';
      final targetIsA1 =
          targetLayer.type == 'audio' && targetLayer.position == 'a1';
      if (targetIsAudio == isAudio && !targetIsA1) {
        final item = widget.layers.removeAt(idx);
        widget.layers.insert(target, item);
        widget.onLayerChanged();
        return;
      }
      target += step;
    }

    if (layer.type == 'audio' && layer.position != 'a1' && direction > 0) {
      widget.layers.insert(
        idx,
        TimelineLayer(
          id: 'open_a_${DateTime.now().microsecondsSinceEpoch}',
          type: 'empty_audio',
          name: 'Open Audio Layer',
          content: '',
          startSec: 0,
          endSec: 5,
        ),
      );
      widget.onLayerChanged();
      return;
    }

    if (layer.type == 'audio' && layer.position != 'a1' && direction < 0) {
      layer.position = 'a1';
      widget.onLayerChanged();
    }
  }

  bool _isTypingInTextField() {
    final primaryFocus = FocusManager.instance.primaryFocus;
    if (primaryFocus == null || primaryFocus.context == null) return false;
    if (primaryFocus.context!.widget is EditableText) return true;

    bool editing = false;
    primaryFocus.context!.visitAncestorElements((element) {
      if (element.widget is EditableText) {
        editing = true;
        return false;
      }
      return true;
    });
    return editing;
  }

  bool _handleTimelineKey(KeyEvent event) {
    if (event is! KeyDownEvent || widget.isProcessing) return false;
    if (_isTypingInTextField()) return false;

    final key = event.logicalKey;
    final isCtrl = HardwareKeyboard.instance.isControlPressed;

    if (isCtrl && key == LogicalKeyboardKey.keyA) {
      final realLayers = widget.layers
          .where((l) => l.type != 'empty_video' && l.type != 'empty_audio')
          .toList();
      final totalAvailable =
          widget.captions.length + widget.clips.length + realLayers.length;
      if (totalAvailable == 0) return false;

      setState(() {
        if (_totalMultiSelected == totalAvailable) {
          _multiSelectedCaptionIds.clear();
          _multiSelectedClipIds.clear();
          _multiSelectedLayerIds.clear();
        } else {
          _multiSelectedCaptionIds
            ..clear()
            ..addAll(widget.captions.map((c) => c.id));
          _multiSelectedClipIds
            ..clear()
            ..addAll(widget.clips.map((c) => c.id));
          _multiSelectedLayerIds
            ..clear()
            ..addAll(realLayers.map((l) => l.id));
        }
      });
      return true;
    }

    if (_totalMultiSelected > 0 &&
        (key == LogicalKeyboardKey.delete ||
            key == LogicalKeyboardKey.backspace)) {
      _deleteMultiSelected();
      return true;
    }

    if (_totalMultiSelected > 0 && key == LogicalKeyboardKey.escape) {
      _clearMultiSelection();
      return true;
    }

    return false;
  }

  void _clearMultiSelection() {
    if (_totalMultiSelected > 0) {
      setState(() {
        _multiSelectedCaptionIds.clear();
        _multiSelectedClipIds.clear();
        _multiSelectedLayerIds.clear();
      });
    }
  }

  void _deleteMultiSelected() {
    if (_totalMultiSelected == 0 || widget.isProcessing) return;

    if (_multiSelectedCaptionIds.isNotEmpty && widget.onDeleteCaption != null) {
      final toDelete = widget.captions
          .where((c) => _multiSelectedCaptionIds.contains(c.id))
          .toList();
      for (final cap in toDelete) {
        widget.onDeleteCaption!(cap);
      }
    }

    if (_multiSelectedClipIds.isNotEmpty) {
      final toDelete = widget.clips
          .where((c) => _multiSelectedClipIds.contains(c.id))
          .toList();
      for (final clip in toDelete) {
        widget.onDeleteClip(clip);
      }
    }

    if (_multiSelectedLayerIds.isNotEmpty) {
      for (int i = widget.layers.length - 1; i >= 0; i--) {
        if (_multiSelectedLayerIds.contains(widget.layers[i].id)) {
          widget.onDeleteLayer(i);
        }
      }
    }

    _clearMultiSelection();
  }

  void _zoomByFactor(double factor) {
    final next = (widget.pixelsPerSecond * factor).clamp(_minPps, _maxPps);
    widget.onZoomChanged(next);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncBottomScrollbar());
  }

  void _fitTimelineToViewport() {
    final safeTotal = widget.totalSec.clamp(5.0, 36000.0);
    final usableWidth = (_lastViewportWidth - 36.0).clamp(200.0, 4000.0);
    final fitPps = (usableWidth / safeTotal).clamp(_minPps, _maxPps);
    widget.onZoomChanged(fitPps);
    if (_horizontalCtrl.hasClients) {
      _horizontalCtrl.jumpTo(0.0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncBottomScrollbar());
  }

  String _formatShortTime(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final mins = two(d.inMinutes.remainder(60));
    final secs = two(d.inSeconds.remainder(60));
    return d.inHours > 0 ? '${d.inHours}:$mins:$secs' : '$mins:$secs';
  }

  double _snapTime(double rawSec, {String? ignoreId}) {
    final safeRaw = rawSec.clamp(0.0, 99999.0);
    if (!_snapEnabled) {
      if (_activeSnapLineX != null) setState(() => _activeSnapLineX = null);
      return safeRaw;
    }

    final thresholdSec = 10.0 / widget.pixelsPerSecond.clamp(_minPps, _maxPps);
    final currentSec =
        _scrubSec ?? (widget.currentPos.inMilliseconds / 1000.0);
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
    for (final track in widget.extraCaptionTracks) {
      for (final cap in track.captions) {
        if (cap.id == ignoreId) continue;
        candidates.add(cap.startSec);
        candidates.add(cap.endSec);
      }
    }
    for (final mk in widget.markers) {
      if (mk.id == ignoreId) continue;
      candidates.add(mk.timeSec);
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
    final isAlt = HardwareKeyboard.instance.isAltPressed;

    if (isAlt) {
      final delta = event.scrollDelta.dy > 0 ? -3.0 : 3.0;
      setState(() {
        _trackHeight =
            (_trackHeight + delta).clamp(_minTrackHeight, _maxTrackHeight);
      });
    } else if (isCtrl) {
      final factor = event.scrollDelta.dy > 0 ? 0.82 : 1.22;
      _zoomByFactor(factor);
    } else if (_horizontalCtrl.hasClients) {
      final scrollAmount = event.scrollDelta.dx.abs() > 0.1
          ? event.scrollDelta.dx
          : event.scrollDelta.dy;
      final target = (_horizontalCtrl.offset + scrollAmount)
          .clamp(0.0, _horizontalCtrl.position.maxScrollExtent);
      _horizontalCtrl.jumpTo(target);
      _syncBottomScrollbar();
    }
  }

  void _handlePanZoomStart(PointerPanZoomStartEvent event) {
    _isTrackpadPanZooming = true;
    _pinchStartPps = widget.pixelsPerSecond;
  }

  void _handlePanZoomUpdate(PointerPanZoomUpdateEvent event) {
    if ((event.scale - 1.0).abs() > 0.015) {
      final nextPps = (_pinchStartPps * event.scale).clamp(_minPps, _maxPps);
      widget.onZoomChanged(nextPps);
    } else if (event.panDelta.dx.abs() > 0.1 && _horizontalCtrl.hasClients) {
      final target = (_horizontalCtrl.offset - event.panDelta.dx)
          .clamp(0.0, _horizontalCtrl.position.maxScrollExtent);
      _horizontalCtrl.jumpTo(target);
      _syncBottomScrollbar();
    }
  }

  void _handlePanZoomEnd(PointerPanZoomEndEvent event) {
    _isTrackpadPanZooming = false;
  }

  void _updateMarqueeSelection(
    List<MapEntry<int, TimelineLayer>> visualEntries,
    List<MapEntry<int, TimelineLayer>> a1AudioEntries,
    List<MapEntry<int, TimelineLayer>> audioEntries,
  ) {
    if (_marqueeStart == null || _marqueeCurrent == null) return;
    final rect = Rect.fromPoints(_marqueeStart!, _marqueeCurrent!);
    final pps = widget.pixelsPerSecond;

    final nextCaps = <String>{};
    final nextClips = <String>{};
    final nextLayers = <String>{};

    const capTop = _rulerHeight;
    final capBottom = capTop + _captionTrackHeight;
    for (final cap in widget.captions) {
      final itemRect = Rect.fromLTRB(
        cap.startSec * pps,
        capTop + 2,
        math.max(cap.endSec * pps, cap.startSec * pps + 20.0),
        capBottom - 2,
      );
      if (rect.overlaps(itemRect)) {
        nextCaps.add(cap.id);
      }
    }

    double yCursor = capBottom + (widget.extraCaptionTracks.length * _captionTrackHeight);
    for (final entry in visualEntries) {
      final layer = entry.value;
      if (layer.type != 'empty_video') {
        final itemRect = Rect.fromLTRB(
          layer.startSec * pps,
          yCursor + 2,
          math.max(layer.endSec * pps, layer.startSec * pps + 36.0),
          yCursor + _trackHeight - 2,
        );
        if (rect.overlaps(itemRect)) {
          nextLayers.add(layer.id);
        }
      }
      yCursor += _trackHeight;
    }

    final v1Top = yCursor;
    final a1Top = v1Top + _trackHeight;
    final a1Bottom = v1Top + (_trackHeight * 2);
    for (final clip in widget.clips) {
      final itemRect = Rect.fromLTRB(
        clip.startSec * pps,
        v1Top + 2,
        math.max(clip.endSec * pps, clip.startSec * pps + 36.0),
        a1Bottom - 2,
      );
      if (rect.overlaps(itemRect)) {
        nextClips.add(clip.id);
      }
    }

    for (final entry in a1AudioEntries) {
      final layer = entry.value;
      final itemRect = Rect.fromLTRB(
        layer.startSec * pps,
        a1Top + 2,
        math.max(layer.endSec * pps, layer.startSec * pps + 36.0),
        a1Bottom - 2,
      );
      if (rect.overlaps(itemRect)) {
        nextLayers.add(layer.id);
      }
    }

    yCursor = a1Bottom;
    for (final entry in audioEntries) {
      final layer = entry.value;
      if (layer.type != 'empty_audio') {
        final itemRect = Rect.fromLTRB(
          layer.startSec * pps,
          yCursor + 2,
          math.max(layer.endSec * pps, layer.startSec * pps + 36.0),
          yCursor + _trackHeight - 2,
        );
        if (rect.overlaps(itemRect)) {
          nextLayers.add(layer.id);
        }
      }
      yCursor += _trackHeight;
    }

    setState(() {
      _multiSelectedCaptionIds
        ..clear()
        ..addAll(nextCaps);
      _multiSelectedClipIds
        ..clear()
        ..addAll(nextClips);
      _multiSelectedLayerIds
        ..clear()
        ..addAll(nextLayers);
    });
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
        if (target == 'video')
          const PopupMenuItem(
            value: 'move_track_up',
            child: Row(children: [
              Icon(Icons.arrow_upward_rounded,
                  size: 15, color: Color(0xFF06B6D4)),
              SizedBox(width: 8),
              Text('Move to Track V2 (Up)', style: TextStyle(fontSize: 12)),
            ]),
          ),
        if (target == 'audio')
          const PopupMenuItem(
            value: 'move_track_down',
            child: Row(children: [
              Icon(Icons.arrow_downward_rounded,
                  size: 15, color: Colors.greenAccent),
              SizedBox(width: 8),
              Text('Move to Track A2 (Down)', style: TextStyle(fontSize: 12)),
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
        for (final sp in const [0.5, 1.0, 1.5, 2.0])
          PopupMenuItem(
            value: 'speed_$sp',
            child: Row(children: [
              const Icon(Icons.speed_rounded,
                  size: 15, color: Color(0xFFA855F7)),
              const SizedBox(width: 8),
              Text(
                'Speed: ${sp}x${(clip.speed - sp).abs() < 0.05 ? " ✓" : ""}',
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
              Text('Delete Audio Only (A1)', style: TextStyle(fontSize: 12)),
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
      case 'move_track_up':
        widget.onMoveClipTrack?.call(clip, 'video', -1);
        break;
      case 'move_track_down':
        widget.onMoveClipTrack?.call(clip, 'audio', 1);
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
    final multiCount = _multiSelectedCaptionIds.contains(cap.id)
        ? _multiSelectedCaptionIds.length
        : 0;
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
          value: 'jump',
          child: Row(children: [
            Icon(Icons.play_arrow_rounded, size: 15, color: Color(0xFF06B6D4)),
            SizedBox(width: 8),
            Text('Jump Playhead to Caption', style: TextStyle(fontSize: 12)),
          ]),
        ),
        const PopupMenuItem(
          value: 'select_all_caps',
          child: Row(children: [
            Icon(Icons.select_all_rounded, size: 15, color: Color(0xFFFACC15)),
            SizedBox(width: 8),
            Text('Select All Captions (Ctrl+A)', style: TextStyle(fontSize: 12)),
          ]),
        ),
        PopupMenuItem(
          value: multiCount > 1 ? 'delete_multi' : 'delete',
          child: Row(children: [
            const Icon(Icons.delete_outline_rounded,
                size: 15, color: Colors.redAccent),
            const SizedBox(width: 8),
            Text(
              multiCount > 1
                  ? 'Delete $multiCount Selected Captions'
                  : 'Delete Caption Block',
              style: const TextStyle(fontSize: 12, color: Colors.redAccent),
            ),
          ]),
        ),
      ],
    );
    if (choice == 'jump') {
      widget.onSeek(cap.startSec);
    } else if (choice == 'select_all_caps') {
      setState(() {
        _multiSelectedCaptionIds
          ..clear()
          ..addAll(widget.captions.map((c) => c.id));
      });
    } else if (choice == 'delete_multi') {
      _deleteMultiSelected();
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
        if (layer.type == 'nest' && widget.onUnnestLayer != null)
          const PopupMenuItem(
            value: 'unnest',
            child: Row(children: [
              Icon(Icons.unfold_more_rounded,
                  size: 15, color: Color(0xFF10B981)),
              SizedBox(width: 8),
              Text('Un-Nest (Expand Layers)',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF10B981))),
            ]),
          ),
        if (widget.onNestLayers != null &&
            _multiSelectedLayerIds.length >= 2 &&
            _multiSelectedLayerIds.contains(layer.id))
          PopupMenuItem(
            value: 'nest_selected',
            child: Row(children: [
              const Icon(Icons.folder_copy_rounded,
                  size: 15, color: Color(0xFF10B981)),
              const SizedBox(width: 8),
              Text(
                'Nest ${_multiSelectedLayerIds.length} Selected Layers',
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF10B981)),
              ),
            ]),
          ),
        const PopupMenuItem(
          value: 'move_up',
          child: Row(children: [
            Icon(Icons.arrow_upward_rounded,
                size: 15, color: Color(0xFF06B6D4)),
            SizedBox(width: 8),
            Text('Move Track Up', style: TextStyle(fontSize: 12)),
          ]),
        ),
        const PopupMenuItem(
          value: 'move_down',
          child: Row(children: [
            Icon(Icons.arrow_downward_rounded,
                size: 15, color: Color(0xFFA855F7)),
            SizedBox(width: 8),
            Text('Move Track Down', style: TextStyle(fontSize: 12)),
          ]),
        ),
        if (layer.type == 'audio') ...[
          const PopupMenuDivider(),
          for (final tNum in const [1, 2, 3, 4])
            PopupMenuItem(
              value: 'audio_track_$tNum',
              child: Row(children: [
                const Icon(Icons.audiotrack_rounded,
                    size: 14, color: Colors.greenAccent),
                const SizedBox(width: 8),
                Text('Move to Track A$tNum',
                    style: const TextStyle(fontSize: 12)),
              ]),
            ),
        ],
        const PopupMenuDivider(),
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
    if (choice == 'unnest') {
      widget.onUnnestLayer?.call(idx);
    } else if (choice == 'nest_selected') {
      final ids = _multiSelectedLayerIds.toList();
      _clearMultiSelection();
      widget.onNestLayers?.call(ids);
    } else if (choice == 'move_up') {
      _moveLayerVertical(idx, -1);
    } else if (choice == 'move_down') {
      _moveLayerVertical(idx, 1);
    } else if (choice != null && choice.startsWith('audio_track_')) {
      final tNum = int.tryParse(choice.replaceFirst('audio_track_', '')) ?? 1;
      widget.onMoveLayerToAudioTrack?.call(idx, tNum);
    } else if (choice == 'toggle_vis') {
      widget.onToggleVisibility(idx);
    } else if (choice == 'delete') {
      widget.onDeleteLayer(idx);
    }
  }

  Future<void> _showMarkerContextMenu(
    BuildContext context,
    Offset globalPos,
    TimelineMarker marker,
  ) async {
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
          value: 'jump',
          child: Row(children: [
            Icon(Icons.play_arrow_rounded, size: 15, color: Color(0xFF06B6D4)),
            SizedBox(width: 8),
            Text('Jump Playhead to Marker', style: TextStyle(fontSize: 12)),
          ]),
        ),
        const PopupMenuItem(
          value: 'edit',
          child: Row(children: [
            Icon(Icons.edit_note_rounded, size: 15, color: Color(0xFFFACC15)),
            SizedBox(width: 8),
            Text('Edit Note / Color / Time', style: TextStyle(fontSize: 12)),
          ]),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'delete',
          child: Row(children: [
            Icon(Icons.delete_outline_rounded, size: 15, color: Colors.redAccent),
            SizedBox(width: 8),
            Text('Delete Marker',
                style: TextStyle(fontSize: 12, color: Colors.redAccent)),
          ]),
        ),
      ],
    );
    if (choice == 'jump') {
      widget.onSeek(marker.timeSec);
    } else if (choice == 'edit') {
      widget.onEditMarker?.call(marker);
    } else if (choice == 'delete') {
      widget.onDeleteMarker?.call(marker);
    }
  }

  Widget _divider() => Container(
        width: 1,
        height: 14,
        margin: const EdgeInsets.symmetric(horizontal: 5),
        color: Colors.white.withAlpha(18),
      );

  @override
  Widget build(BuildContext context) {
    final hasVideos = widget.clips.isNotEmpty;
    final hasAnyMedia = hasVideos ||
        widget.layers.any(
            (l) => l.type != 'empty_video' && l.type != 'empty_audio') ||
        widget.captions.isNotEmpty ||
        widget.extraCaptionTracks.any((t) => t.captions.isNotEmpty);
    final currentSec =
        _scrubSec ?? (widget.currentPos.inMilliseconds / 1000.0);
    final pps = widget.pixelsPerSecond.clamp(_minPps, _maxPps);

    final visualEntries = widget.layers
        .asMap()
        .entries
        .where((e) => e.value.type != 'audio' && e.value.type != 'empty_audio')
        .toList()
        .reversed
        .toList();
    final a1AudioEntries = widget.layers
        .asMap()
        .entries
        .where((e) => e.value.type == 'audio' && e.value.position == 'a1')
        .toList();
    final audioEntries = widget.layers
        .asMap()
        .entries
        .where((e) =>
            (e.value.type == 'audio' && e.value.position != 'a1') ||
            e.value.type == 'empty_audio')
        .toList();

    final realLayerCount = widget.layers
        .where((l) => l.type != 'empty_video' && l.type != 'empty_audio')
        .length;
    final extraCapTrackCount =
        widget.extraCaptionTracks.where((t) => t.captions.isNotEmpty).length;
    final hasExportables = realLayerCount > 0 ||
        widget.captions.isNotEmpty ||
        extraCapTrackCount > 0;
    final exportBadgeCount = realLayerCount +
        (widget.captions.isNotEmpty ? 1 : 0) +
        extraCapTrackCount +
        1;

    return DragTarget<String>(
      onWillAcceptWithDetails: (details) {
        if (details.data.isEmpty || details.data.startsWith('transition:')) {
          return false;
        }
        if (!_isResourceHovering) {
          setState(() => _isResourceHovering = true);
        }
        return true;
      },
      onLeave: (_) {
        if (_isResourceHovering) {
          setState(() => _isResourceHovering = false);
        }
      },
      onAcceptWithDetails: (details) {
        setState(() => _isResourceHovering = false);
        widget.onDropResource?.call(details.data);
      },
      builder: (context, candidateData, rejectedData) {
        final isDropping = _isResourceHovering || candidateData.isNotEmpty;

        final th = StudioTheme.current;
        return Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 6),
          decoration: BoxDecoration(
            color: th.bgPanel,
            borderRadius:
                const BorderRadius.vertical(bottom: Radius.circular(9)),
            border: Border.all(
              color: isDropping ? th.accent : th.border,
              width: isDropping ? 1.6 : 1.0,
            ),
          ),
          child: Stack(
            children: [
              Column(
                children: [
                  // SLEEK MONOCHROME PRO TIMELINE TOOLBAR (30px)
                  Container(
                    height: 30,
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: th.bgHeader,
                      border: Border(bottom: BorderSide(color: th.border)),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          _tinyIconBtn(
                            icon: widget.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: th.accent,
                            tooltip: 'Play / Pause (Space)',
                            onTap: hasAnyMedia ? widget.onPlayPause : null,
                          ),
                          _tinyIconBtn(
                            icon: Icons.undo_rounded,
                            color: widget.canUndo
                                ? th.textPrimary
                                : Colors.white24,
                            tooltip: 'Undo (Ctrl+Z)',
                            onTap: (!widget.isProcessing && widget.canUndo)
                                ? widget.onUndo
                                : null,
                          ),
                          _tinyIconBtn(
                            icon: Icons.redo_rounded,
                            color: widget.canRedo
                                ? th.textPrimary
                                : Colors.white24,
                            tooltip: 'Redo (Ctrl+Y)',
                            onTap: (!widget.isProcessing && widget.canRedo)
                                ? widget.onRedo
                                : null,
                          ),
                          _divider(),
                          InkWell(
                            onTap: (widget.isProcessing || !hasVideos)
                                ? null
                                : widget.onBladeSplit,
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              height: 21,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 7),
                              decoration: BoxDecoration(
                                color: hasVideos
                                    ? th.accent.withAlpha(28)
                                    : th.bgSurface,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: hasVideos
                                      ? th.accent.withAlpha(110)
                                      : th.border,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.content_cut_rounded,
                                      size: 11.5,
                                      color: hasVideos
                                          ? th.accentSoft
                                          : th.textMuted),
                                  const SizedBox(width: 4),
                                  Text('Split',
                                      style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: hasVideos
                                              ? th.textPrimary
                                              : th.textMuted)),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          PopupMenuButton<String>(
                            enabled: !widget.isProcessing,
                            tooltip: 'Add Video Layer (V2+) or Audio Layer (A2+)',
                            onSelected: widget.onAddLayer,
                            color: th.bgPanel,
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'video_track',
                                child: Row(children: [
                                  Icon(Icons.video_library_rounded,
                                      size: 15, color: Color(0xFF06B6D4)),
                                  SizedBox(width: 8),
                                  Text('Add Video Layer (V2+)'),
                                ]),
                              ),
                              PopupMenuItem(
                                value: 'audio_track',
                                child: Row(children: [
                                  Icon(Icons.audiotrack_rounded,
                                      size: 15, color: Colors.greenAccent),
                                  SizedBox(width: 8),
                                  Text('Add Audio Layer (A2+)'),
                                ]),
                              ),
                            ],
                            child: Container(
                              height: 21,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 7),
                              decoration: BoxDecoration(
                                color: th.bgSurface,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(color: th.border),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.layers_rounded,
                                      size: 11.5, color: th.textMuted),
                                  const SizedBox(width: 4),
                                  Text('Layer',
                                      style: TextStyle(
                                          fontSize: 10, color: th.textPrimary)),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          PopupMenuButton<String>(
                            enabled: !widget.isProcessing,
                            tooltip: 'Add Shape Overlay',
                            onSelected: widget.onAddShape,
                            color: th.bgPanel,
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                  value: 'rectangle',
                                  child: Text('Rectangle Box')),
                              PopupMenuItem(
                                  value: 'circle',
                                  child: Text('Circle / Badge')),
                              PopupMenuItem(
                                  value: 'rounded_box',
                                  child: Text('Rounded Box')),
                              PopupMenuItem(
                                  value: 'line', child: Text('Accent Line')),
                              PopupMenuItem(
                                  value: 'fullscreen',
                                  child: Text('Full Screen Overlay (100%)')),
                            ],
                            child: Container(
                              height: 21,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 7),
                              decoration: BoxDecoration(
                                color: th.bgSurface,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(color: th.border),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.category_rounded,
                                      size: 11.5, color: th.textMuted),
                                  const SizedBox(width: 4),
                                  Text('Shape',
                                      style: TextStyle(
                                          fontSize: 10, color: th.textPrimary)),
                                ],
                              ),
                            ),
                          ),
                          if (widget.onNestLayers != null) ...[
                            const SizedBox(width: 4),
                            Tooltip(
                              message:
                                  'Nest Multiple Layers into 1 Clean Track (Save Timeline Space)',
                              child: InkWell(
                                onTap: widget.isProcessing
                                    ? null
                                    : () {
                                        final pre =
                                            _multiSelectedLayerIds.toList();
                                        _clearMultiSelection();
                                        widget.onNestLayers!(pre);
                                      },
                                borderRadius: BorderRadius.circular(5),
                                child: Container(
                                  height: 21,
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 7),
                                  decoration: BoxDecoration(
                                    color: th.bgSurface,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(color: th.border),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(Icons.folder_copy_rounded,
                                          size: 11.5, color: th.textMuted),
                                      const SizedBox(width: 4),
                                      Text('Nest',
                                          style: TextStyle(
                                              fontSize: 10,
                                              color: th.textPrimary)),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                          if (widget.onAddMarker != null) ...[
                            const SizedBox(width: 4),
                            Tooltip(
                              message:
                                  'Add Colored Marker with Note at Current Playhead',
                              child: InkWell(
                                onTap: widget.isProcessing
                                    ? null
                                    : () => widget.onAddMarker!(currentSec),
                                borderRadius: BorderRadius.circular(5),
                                child: Container(
                                  height: 21,
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 7),
                                  decoration: BoxDecoration(
                                    color: th.bgSurface,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(color: th.border),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(Icons.bookmark_add_rounded,
                                          size: 11.5, color: th.textMuted),
                                      const SizedBox(width: 4),
                                      Text('Marker',
                                          style: TextStyle(
                                              fontSize: 10,
                                              color: th.textPrimary)),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (widget.markers.isNotEmpty) ...[
                              const SizedBox(width: 4),
                              PopupMenuButton<String>(
                                tooltip:
                                    'View / Jump to All Markers (${widget.markers.length})',
                                color: const Color(0xFF151E32),
                                onSelected: (val) {
                                  for (final m in widget.markers) {
                                    if (m.id == val) {
                                      widget.onSeek(m.timeSec);
                                      break;
                                    }
                                  }
                                },
                                itemBuilder: (_) => [
                                  for (final m in widget.markers)
                                    PopupMenuItem(
                                      value: m.id,
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 9,
                                            height: 9,
                                            decoration: BoxDecoration(
                                              color: ColorUtils.parseColor(
                                                  m.colorHex,
                                                  fallback:
                                                      const Color(0xFF22C55E)),
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 7),
                                          Text(
                                            m.formattedTime,
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              fontFamily: 'Consolas',
                                              color: Color(0xFF06B6D4),
                                            ),
                                          ),
                                          const SizedBox(width: 7),
                                          Expanded(
                                            child: Text(
                                              m.note.trim().isNotEmpty
                                                  ? '${m.label} — ${m.note.trim()}'
                                                  : m.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  const TextStyle(fontSize: 11),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                                child: Container(
                                  height: 20,
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 5),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withAlpha(10),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                        color: const Color(0xFF22C55E)
                                            .withAlpha(90)),
                                  ),
                                  child: Row(
                                    children: [
                                      Text(
                                        '${widget.markers.length}',
                                        style: const TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold,
                                          fontFamily: 'Consolas',
                                          color: Color(0xFF22C55E),
                                        ),
                                      ),
                                      const Icon(
                                          Icons.arrow_drop_down_rounded,
                                          size: 13,
                                          color: Colors.white70),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 3),
                              Tooltip(
                                message: 'Jump to Previous Marker',
                                child: InkWell(
                                  onTap: () {
                                    final sorted = List<TimelineMarker>.from(
                                        widget.markers)
                                      ..sort((a, b) =>
                                          a.timeSec.compareTo(b.timeSec));
                                    TimelineMarker? prev;
                                    for (final m in sorted) {
                                      if (m.timeSec < currentSec - 0.15) {
                                        prev = m;
                                      }
                                    }
                                    prev ??= sorted.last;
                                    widget.onSeek(prev.timeSec);
                                  },
                                  borderRadius: BorderRadius.circular(4),
                                  child: Container(
                                    height: 20,
                                    width: 19,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: Colors.white.withAlpha(10),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                          color: const Color(0xFF22C55E)
                                              .withAlpha(90)),
                                    ),
                                    child: const Icon(
                                      Icons.chevron_left_rounded,
                                      size: 14,
                                      color: Color(0xFF22C55E),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 2),
                              Tooltip(
                                message: 'Jump to Next Marker',
                                child: InkWell(
                                  onTap: () {
                                    final sorted = List<TimelineMarker>.from(
                                        widget.markers)
                                      ..sort((a, b) =>
                                          a.timeSec.compareTo(b.timeSec));
                                    TimelineMarker? next;
                                    for (final m in sorted) {
                                      if (m.timeSec > currentSec + 0.15) {
                                        next = m;
                                        break;
                                      }
                                    }
                                    next ??= sorted.first;
                                    widget.onSeek(next.timeSec);
                                  },
                                  borderRadius: BorderRadius.circular(4),
                                  child: Container(
                                    height: 20,
                                    width: 19,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: Colors.white.withAlpha(10),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                          color: const Color(0xFF22C55E)
                                              .withAlpha(90)),
                                    ),
                                    child: const Icon(
                                      Icons.chevron_right_rounded,
                                      size: 14,
                                      color: Color(0xFF22C55E),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                          const SizedBox(width: 5),
                          Tooltip(
                            message: 'Magnetic Snap',
                            child: InkWell(
                              onTap: () =>
                                  setState(() => _snapEnabled = !_snapEnabled),
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                height: 20,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                decoration: BoxDecoration(
                                  color: _snapEnabled
                                      ? th.accent.withAlpha(28)
                                      : th.bgSurface,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: _snapEnabled
                                        ? th.accent.withAlpha(115)
                                        : th.border,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(Icons.grid_on_rounded,
                                        size: 11,
                                        color: _snapEnabled
                                            ? th.accentSoft
                                            : th.textMuted),
                                    const SizedBox(width: 3),
                                    Text('Snap',
                                        style: TextStyle(
                                            fontSize: 10,
                                            color: _snapEnabled
                                                ? th.textPrimary
                                                : th.textMuted)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Tooltip(
                            message:
                                'Auto-Ducking (Lower A2+ music when A1 speaks)',
                            child: InkWell(
                              onTap: widget.isProcessing
                                  ? null
                                  : () => widget.onToggleAutoDucking(
                                      !widget.autoDucking),
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                height: 20,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                decoration: BoxDecoration(
                                  color: widget.autoDucking
                                      ? th.accent.withAlpha(28)
                                      : th.bgSurface,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: widget.autoDucking
                                        ? th.accent.withAlpha(115)
                                        : th.border,
                                  ),
                                ),
                                child: Center(
                                  child: Text('Duck',
                                      style: TextStyle(
                                          fontSize: 10,
                                          color: widget.autoDucking
                                              ? th.textPrimary
                                              : th.textMuted)),
                                ),
                              ),
                            ),
                          ),
                          if (_totalMultiSelected > 0) ...[
                            _divider(),
                            Container(
                              height: 20,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF06B6D4).withAlpha(35),
                                borderRadius: BorderRadius.circular(4),
                                border:
                                    Border.all(color: const Color(0xFF06B6D4)),
                              ),
                              child: Row(
                                children: [
                                  Text('$_totalMultiSelected Sel',
                                      style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF06B6D4))),
                                  if (_multiSelectedLayerIds.length >= 2 &&
                                      widget.onNestLayers != null) ...[
                                    const SizedBox(width: 5),
                                    Tooltip(
                                      message:
                                          'Nest ${_multiSelectedLayerIds.length} Selected Layers',
                                      child: InkWell(
                                        onTap: () {
                                          final ids =
                                              _multiSelectedLayerIds.toList();
                                          _clearMultiSelection();
                                          widget.onNestLayers!(ids);
                                        },
                                        child: const Row(
                                          children: [
                                            Icon(Icons.folder_copy_rounded,
                                                size: 12,
                                                color: Color(0xFF10B981)),
                                            SizedBox(width: 2),
                                            Text('Nest',
                                                style: TextStyle(
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFF10B981))),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                  const SizedBox(width: 4),
                                  InkWell(
                                    onTap: _deleteMultiSelected,
                                    child: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 13,
                                        color: Colors.redAccent),
                                  ),
                                  const SizedBox(width: 3),
                                  InkWell(
                                    onTap: _clearMultiSelection,
                                    child: const Icon(Icons.close_rounded,
                                        size: 12, color: Colors.white70),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          _divider(),
                          _tinyIconBtn(
                            icon: Icons.save_rounded,
                            color: const Color(0xFF22D3EE),
                            tooltip: 'Save Project',
                            onTap: (widget.isProcessing || !hasAnyMedia)
                                ? null
                                : widget.onSaveProject,
                          ),
                          _tinyIconBtn(
                            icon: Icons.folder_open_rounded,
                            color: const Color(0xFFA855F7),
                            tooltip: 'Load Project',
                            onTap: widget.isProcessing
                                ? null
                                : widget.onLoadProject,
                          ),
                          _divider(),
                          const Tooltip(
                            message: 'Horizontal Zoom (Ctrl + Scroll)',
                            child: Icon(Icons.swap_horiz_rounded,
                                size: 13, color: Color(0xFF06B6D4)),
                          ),
                          SizedBox(
                            width: 68,
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 2,
                                overlayShape: SliderComponentShape.noOverlay,
                                thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 4),
                              ),
                              child: Slider(
                                value: pps,
                                min: _minPps,
                                max: _maxPps,
                                activeColor: const Color(0xFF06B6D4),
                                inactiveColor: Colors.white12,
                                onChanged: (v) {
                                  widget.onZoomChanged(v);
                                  WidgetsBinding.instance.addPostFrameCallback(
                                      (_) => _syncBottomScrollbar());
                                },
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Tooltip(
                            message: 'Fit Entire Video into Screen',
                            child: InkWell(
                              onTap: _fitTimelineToViewport,
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                height: 19,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 5),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: th.bgSurface,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(color: th.border),
                                ),
                                child: Text('Fit',
                                    style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w600,
                                        color: th.textPrimary)),
                              ),
                            ),
                          ),
                          _divider(),
                          const Tooltip(
                            message: 'Vertical Track Zoom (Alt + Scroll)',
                            child: Icon(Icons.height_rounded,
                                size: 13, color: Color(0xFFA855F7)),
                          ),
                          SizedBox(
                            width: 58,
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 2,
                                overlayShape: SliderComponentShape.noOverlay,
                                thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 4),
                              ),
                              child: Slider(
                                value: _trackHeight,
                                min: _minTrackHeight,
                                max: _maxTrackHeight,
                                activeColor: const Color(0xFFA855F7),
                                inactiveColor: Colors.white12,
                                onChanged: (v) =>
                                    setState(() => _trackHeight = v),
                              ),
                            ),
                          ),
                          if (hasExportables) ...[
                            _divider(),
                            InkWell(
                              onTap: (widget.isProcessing || !hasVideos)
                                  ? null
                                  : widget.onExportTimeline,
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                height: 20,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 7),
                                decoration: BoxDecoration(
                                  color: th.accent,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.movie_creation_rounded,
                                        size: 11, color: Colors.black),
                                    const SizedBox(width: 3),
                                    Text('Export ($exportBadgeCount)',
                                        style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.black)),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  // TRACKS AREA
                  Expanded(
                    child: Listener(
                      onPointerSignal: _handlePointerSignal,
                      onPointerPanZoomStart: _handlePanZoomStart,
                      onPointerPanZoomUpdate: _handlePanZoomUpdate,
                      onPointerPanZoomEnd: _handlePanZoomEnd,
                      child: SingleChildScrollView(
                        controller: _verticalCtrl,
                        padding: const EdgeInsets.only(bottom: 18),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: _trackHeaderWidth,
                              child: Column(
                                children: [
                                  Container(
                                    height: _rulerHeight,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: th.bgInput,
                                      border: Border(
                                        right: BorderSide(color: th.border),
                                        bottom: BorderSide(color: th.border),
                                      ),
                                    ),
                                    child: Text(
                                      _formatShortTime(Duration(
                                          milliseconds:
                                              (currentSec * 1000).round())),
                                      style: const TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.bold,
                                        fontFamily: 'Consolas',
                                        color: Color(0xFF06B6D4),
                                      ),
                                    ),
                                  ),
                                  _buildSlimHeaderCell(
                                    tag: 'C1',
                                    color: const Color(0xFFFACC15),
                                    height: _captionTrackHeight,
                                    isSelected:
                                        widget.activeCaptionTrackId == 'C1' ||
                                            widget.selectedCaptionId != null ||
                                            _multiSelectedCaptionIds.isNotEmpty,
                                    isVisible: widget.captionTrackVisible,
                                    isLocked: _isTrackLocked('C1'),
                                    onTap: () =>
                                        widget.onSelectCaptionTrack?.call('C1'),
                                    onToggleEye:
                                        widget.onToggleCaptionTrackVisibility,
                                    onToggleLock: () => _toggleTrackLock('C1'),
                                  ),
                                  for (final extraTrack
                                      in widget.extraCaptionTracks)
                                    _buildSlimHeaderCell(
                                      tag: extraTrack.id,
                                      color: _extraCaptionTrackColor(
                                          extraTrack.id),
                                      height: _captionTrackHeight,
                                      isSelected: widget.activeCaptionTrackId ==
                                          extraTrack.id,
                                      isVisible: extraTrack.style.isVisible,
                                      isLocked: _isTrackLocked(extraTrack.id),
                                      onTap: () => widget.onSelectCaptionTrack
                                          ?.call(extraTrack.id),
                                      onToggleEye: () => widget
                                          .onToggleExtraCaptionTrackVisibility
                                          ?.call(extraTrack.id),
                                      onToggleLock: () =>
                                          _toggleTrackLock(extraTrack.id),
                                    ),
                                  ...visualEntries.asMap().entries.map((item) {
                                    final vNum =
                                        visualEntries.length - item.key + 1;
                                    final tag = 'V$vNum';
                                    final idx = item.value.key;
                                    final layer = item.value.value;
                                    final isSelected =
                                        layer.id == widget.selectedLayerId ||
                                            _multiSelectedLayerIds
                                                .contains(layer.id);
                                    final color = layer.type == 'nest'
                                        ? const Color(0xFF10B981)
                                        : layer.type == 'text'
                                            ? const Color(0xFFA855F7)
                                            : layer.type == 'shape'
                                                ? Colors.amberAccent
                                                : const Color(0xFF06B6D4);
                                    return _buildSlimHeaderCell(
                                      tag: tag,
                                      color: color,
                                      height: _trackHeight,
                                      isSelected: isSelected,
                                      isVisible: layer.isVisible,
                                      isLocked: _isTrackLocked(tag),
                                      onToggleEye: () =>
                                          widget.onToggleVisibility(idx),
                                      onToggleLock: () => _toggleTrackLock(tag),
                                    );
                                  }),
                                  _buildSlimHeaderCell(
                                    tag: 'V1',
                                    color: const Color(0xFF06B6D4),
                                    height: _trackHeight,
                                    isSelected: widget.selectedClipId != null &&
                                        widget.selectedClipTarget == 'video',
                                    isVisible: true,
                                    isLocked: _isTrackLocked('V1'),
                                    onToggleLock: () => _toggleTrackLock('V1'),
                                  ),
                                  _buildSlimHeaderCell(
                                    tag: 'A1',
                                    color: Colors.greenAccent,
                                    height: _trackHeight,
                                    isSelected: (widget.selectedClipId != null &&
                                            widget.selectedClipTarget ==
                                                'audio') ||
                                        a1AudioEntries.any((e) =>
                                            e.value.id ==
                                                widget.selectedLayerId ||
                                            _multiSelectedLayerIds
                                                .contains(e.value.id)),
                                    isVisible: true,
                                    isLocked: _isTrackLocked('A1'),
                                    onToggleLock: () => _toggleTrackLock('A1'),
                                  ),
                                  ...audioEntries.asMap().entries.map((item) {
                                    final aNum = item.key + 2;
                                    final tag = 'A$aNum';
                                    final idx = item.value.key;
                                    final layer = item.value.value;
                                    final isSelected =
                                        layer.id == widget.selectedLayerId ||
                                            _multiSelectedLayerIds
                                                .contains(layer.id);
                                    return _buildSlimHeaderCell(
                                      tag: tag,
                                      color: Colors.greenAccent,
                                      height: _trackHeight,
                                      isSelected: isSelected,
                                      isVisible: layer.isVisible,
                                      isLocked: _isTrackLocked(tag),
                                      onToggleEye: () =>
                                          widget.onToggleVisibility(idx),
                                      onToggleLock: () => _toggleTrackLock(tag),
                                    );
                                  }),
                                ],
                              ),
                            ),
                            Expanded(
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  _lastViewportWidth =
                                      constraints.maxWidth.clamp(300.0, 6000.0);
                                  final timelineWidth = math.max(
                                    _lastViewportWidth,
                                    ((widget.totalSec * pps) + 260.0)
                                        .clamp(300.0, 60000.0),
                                  );
                                  final playheadX = (currentSec * pps)
                                      .clamp(0.0, timelineWidth);

                                  WidgetsBinding.instance.addPostFrameCallback(
                                      (_) => _syncBottomScrollbar());

                                  return SingleChildScrollView(
                                    controller: _horizontalCtrl,
                                    scrollDirection: Axis.horizontal,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onPanStart: (d) {
                                        if (_isTrackpadPanZooming) return;
                                        if (d.localPosition.dy < _rulerHeight) {
                                          return;
                                        }
                                        setState(() {
                                          _marqueeStart = d.localPosition;
                                          _marqueeCurrent = d.localPosition;
                                        });
                                      },
                                      onPanUpdate: (d) {
                                        if (_isTrackpadPanZooming ||
                                            _marqueeStart == null) {
                                          return;
                                        }
                                        setState(() {
                                          _marqueeCurrent = d.localPosition;
                                        });
                                        _updateMarqueeSelection(
                                          visualEntries,
                                          a1AudioEntries,
                                          audioEntries,
                                        );
                                      },
                                      onPanEnd: (_) {
                                        if (_marqueeStart != null) {
                                          setState(() {
                                            _marqueeStart = null;
                                            _marqueeCurrent = null;
                                          });
                                        }
                                      },
                                      onPanCancel: () {
                                        if (_marqueeStart != null) {
                                          setState(() {
                                            _marqueeStart = null;
                                            _marqueeCurrent = null;
                                          });
                                        }
                                      },
                                      child: ConstrainedBox(
                                        constraints: BoxConstraints(
                                          minWidth: timelineWidth,
                                          maxWidth: timelineWidth,
                                          minHeight: 220,
                                        ),
                                        child: Stack(
                                          children: [
                                            Positioned.fill(
                                              top: _rulerHeight,
                                              child: IgnorePointer(
                                                child: CustomPaint(
                                                  painter: _TimelineGridPainter(
                                                    pixelsPerSecond: pps,
                                                    totalSeconds:
                                                        widget.totalSec + 30,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                GestureDetector(
                                                  behavior:
                                                      HitTestBehavior.opaque,
                                                  onTapDown: (d) {
                                                    _clearMultiSelection();
                                                    widget.onSeek(
                                                        d.localPosition.dx /
                                                            pps);
                                                  },
                                                  onSecondaryTapUp: (d) async {
                                                    if (widget.onAddMarker ==
                                                            null ||
                                                        widget.isProcessing) {
                                                      return;
                                                    }
                                                    final clickSec =
                                                        (d.localPosition.dx /
                                                                pps)
                                                            .clamp(
                                                                0.0,
                                                                widget
                                                                    .totalSec)
                                                            .toDouble();
                                                    final choice =
                                                        await showMenu<String>(
                                                      context: context,
                                                      color: const Color(
                                                          0xFF151E32),
                                                      position: RelativeRect
                                                          .fromLTRB(
                                                        d.globalPosition.dx,
                                                        d.globalPosition.dy,
                                                        d.globalPosition.dx + 1,
                                                        d.globalPosition.dy + 1,
                                                      ),
                                                      items: [
                                                        PopupMenuItem(
                                                          value: 'add_marker',
                                                          child: Row(
                                                            children: [
                                                              const Icon(
                                                                  Icons
                                                                      .bookmark_add_rounded,
                                                                  size: 15,
                                                                  color: Color(
                                                                      0xFF22C55E)),
                                                              const SizedBox(
                                                                  width: 8),
                                                              Text(
                                                                'Add Marker Here (${_formatShortTime(Duration(milliseconds: (clickSec * 1000).round()))})',
                                                                style:
                                                                    const TextStyle(
                                                                        fontSize:
                                                                            12),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                      ],
                                                    );
                                                    if (choice ==
                                                        'add_marker') {
                                                      widget.onAddMarker!(
                                                          clickSec);
                                                    }
                                                  },
                                                  onHorizontalDragStart: (d) {
                                                    _wasPlayingBeforeScrub =
                                                        widget.isPlaying;
                                                    if (widget.isPlaying) {
                                                      widget.onPlayPause();
                                                    }
                                                    final s =
                                                        (d.localPosition.dx /
                                                                pps)
                                                            .clamp(
                                                                0.0,
                                                                widget
                                                                    .totalSec);
                                                    setState(
                                                        () => _scrubSec = s);
                                                    widget.onSeek(s);
                                                  },
                                                  onHorizontalDragUpdate: (d) {
                                                    final s =
                                                        (d.localPosition.dx /
                                                                pps)
                                                            .clamp(
                                                                0.0,
                                                                widget
                                                                    .totalSec);
                                                    setState(
                                                        () => _scrubSec = s);
                                                    widget.onSeek(s);
                                                  },
                                                  onHorizontalDragEnd: (_) {
                                                    setState(
                                                        () => _scrubSec = null);
                                                    if (_wasPlayingBeforeScrub) {
                                                      _wasPlayingBeforeScrub =
                                                          false;
                                                      widget.onPlayPause();
                                                    }
                                                  },
                                                  child: Container(
                                                    height: _rulerHeight,
                                                    width: timelineWidth,
                                                    decoration: BoxDecoration(
                                                      color: th.bgInput,
                                                      border: Border(
                                                          bottom: BorderSide(
                                                              color: th.border)),
                                                    ),
                                                    child: CustomPaint(
                                                      painter:
                                                          _TimeRulerPainter(
                                                        pixelsPerSecond: pps,
                                                        totalSeconds:
                                                            widget.totalSec +
                                                                30,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                _buildCaptionsLane(
                                                    timelineWidth,
                                                    _captionTrackHeight,
                                                    pps),
                                                for (final extraTrack
                                                    in widget.extraCaptionTracks)
                                                  _buildExtraCaptionsLane(
                                                    extraTrack,
                                                    timelineWidth,
                                                    _captionTrackHeight,
                                                    pps,
                                                  ),
                                                ...visualEntries
                                                    .asMap()
                                                    .entries
                                                    .map((item) {
                                                  final vNum =
                                                      visualEntries.length -
                                                          item.key +
                                                          1;
                                                  return _buildOverlayLane(
                                                    'V$vNum',
                                                    item.value.key,
                                                    item.value.value,
                                                    timelineWidth,
                                                    _trackHeight,
                                                    pps,
                                                  );
                                                }),
                                                Container(
                                                  height: _trackHeight,
                                                  width: timelineWidth,
                                                  decoration: BoxDecoration(
                                                    border: Border(
                                                        bottom: BorderSide(
                                                            color: Colors.white
                                                                .withAlpha(8))),
                                                  ),
                                                  child: Stack(
                                                    clipBehavior: Clip.none,
                                                    children: [
                                                      for (final clip
                                                          in widget.clips)
                                                        _buildVideoClipBlock(
                                                            context,
                                                            clip,
                                                            timelineWidth,
                                                            pps),
                                                      ..._buildCutTransitionZones(
                                                        context,
                                                        timelineWidth,
                                                        pps,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                Container(
                                                  height: _trackHeight,
                                                  width: timelineWidth,
                                                  decoration: BoxDecoration(
                                                    border: Border(
                                                        bottom: BorderSide(
                                                            color: Colors.white
                                                                .withAlpha(8))),
                                                  ),
                                                  child: Stack(
                                                    children: [
                                                      for (final clip
                                                          in widget.clips)
                                                        if (clip.hasAudio)
                                                          _buildAudioClipBlock(
                                                              context,
                                                              clip,
                                                              timelineWidth,
                                                              pps),
                                                      for (final entry
                                                          in a1AudioEntries)
                                                        _buildOverlayBlockInLane(
                                                            'A1',
                                                            entry.key,
                                                            entry.value,
                                                            timelineWidth,
                                                            pps),
                                                    ],
                                                  ),
                                                ),
                                                ...audioEntries
                                                    .asMap()
                                                    .entries
                                                    .map((item) {
                                                  final aNum = item.key + 2;
                                                  return _buildOverlayLane(
                                                    'A$aNum',
                                                    item.value.key,
                                                    item.value.value,
                                                    timelineWidth,
                                                    _trackHeight,
                                                    pps,
                                                  );
                                                }),
                                              ],
                                            ),
                                            // TIMELINE MARKER GUIDE LINES + INTERACTIVE COLORED PINS ON RULER
                                            for (final mk in widget.markers) ...[
                                              Positioned(
                                                left: (mk.timeSec * pps)
                                                    .clamp(0.0, timelineWidth)
                                                    .toDouble(),
                                                top: _rulerHeight,
                                                bottom: 0,
                                                child: IgnorePointer(
                                                  child: Container(
                                                    width: 1.1,
                                                    color: ColorUtils.parseColor(
                                                            mk.colorHex,
                                                            fallback: const Color(
                                                                0xFF22C55E))
                                                        .withAlpha(105),
                                                  ),
                                                ),
                                              ),
                                              Positioned(
                                                left: ((mk.timeSec * pps) - 6.0)
                                                    .clamp(
                                                        0.0,
                                                        math.max(
                                                            0.0,
                                                            timelineWidth -
                                                                12.0))
                                                    .toDouble(),
                                                top: 11,
                                                width: 12,
                                                height: _rulerHeight - 11,
                                                child: Tooltip(
                                                  message:
                                                      '${mk.label} (${mk.formattedTime})'
                                                      '${mk.note.trim().isNotEmpty ? "\n${mk.note.trim()}" : ""}'
                                                      '\nClick: Jump • Double-Click / Right-Click: Edit • Shift+Drag: Move Marker',
                                                  child: MouseRegion(
                                                    cursor: SystemMouseCursors
                                                        .click,
                                                    child: GestureDetector(
                                                      behavior: HitTestBehavior
                                                          .opaque,
                                                      onTap: () => widget
                                                          .onSeek(mk.timeSec),
                                                      onDoubleTap: () => widget
                                                          .onEditMarker
                                                          ?.call(mk),
                                                      onSecondaryTapUp: (d) =>
                                                          _showMarkerContextMenu(
                                                              context,
                                                              d.globalPosition,
                                                              mk),
                                                      onHorizontalDragStart:
                                                          (_) {
                                                        if (HardwareKeyboard
                                                            .instance
                                                            .isShiftPressed) {
                                                          return;
                                                        }
                                                        _wasPlayingBeforeScrub =
                                                            widget.isPlaying;
                                                        if (widget.isPlaying) {
                                                          widget.onPlayPause();
                                                        }
                                                        setState(() =>
                                                            _scrubSec =
                                                                currentSec);
                                                      },
                                                      onHorizontalDragUpdate:
                                                          (d) {
                                                        if (_isTrackpadPanZooming ||
                                                            widget
                                                                .isProcessing) {
                                                          return;
                                                        }
                                                        // Shift+Drag moves the Marker; normal drag ALWAYS scrubs Playhead freely!
                                                        if (HardwareKeyboard
                                                            .instance
                                                            .isShiftPressed) {
                                                          final rawSec =
                                                              mk.timeSec +
                                                                  (d.delta.dx /
                                                                      pps);
                                                          mk.timeSec = rawSec
                                                              .clamp(
                                                                  0.0, 99999.0)
                                                              .toDouble();
                                                          widget
                                                              .onLayerChanged();
                                                        } else {
                                                          final base =
                                                              _scrubSec ??
                                                                  currentSec;
                                                          final nextSec = (base +
                                                                  (d.delta.dx /
                                                                      pps))
                                                              .clamp(
                                                                  0.0,
                                                                  widget
                                                                      .totalSec)
                                                              .toDouble();
                                                          setState(() =>
                                                              _scrubSec =
                                                                  nextSec);
                                                          widget
                                                              .onSeek(nextSec);
                                                        }
                                                      },
                                                      onHorizontalDragEnd: (_) {
                                                        _clearSnapLine();
                                                        if (_scrubSec != null) {
                                                          setState(() =>
                                                              _scrubSec = null);
                                                          if (_wasPlayingBeforeScrub) {
                                                            _wasPlayingBeforeScrub =
                                                                false;
                                                            widget
                                                                .onPlayPause();
                                                          }
                                                        }
                                                      },
                                                      child: CustomPaint(
                                                        painter:
                                                            _MarkerPinPainter(
                                                          color: ColorUtils
                                                              .parseColor(
                                                                  mk.colorHex,
                                                                  fallback:
                                                                      const Color(
                                                                          0xFF22C55E)),
                                                          hasNote: mk.note
                                                              .trim()
                                                              .isNotEmpty,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                            if (_activeSnapLineX != null)
                                              Positioned(
                                                left: _activeSnapLineX!,
                                                top: 0,
                                                bottom: 0,
                                                child: IgnorePointer(
                                                  child: Container(
                                                    width: 1.4,
                                                    color:
                                                        const Color(0xFFFACC15),
                                                  ),
                                                ),
                                              ),
                                            if (_marqueeStart != null &&
                                                _marqueeCurrent != null)
                                              Positioned.fromRect(
                                                rect: Rect.fromPoints(
                                                    _marqueeStart!,
                                                    _marqueeCurrent!),
                                                child: IgnorePointer(
                                                  child: Container(
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                              0xFF06B6D4)
                                                          .withAlpha(42),
                                                      border: Border.all(
                                                        color: const Color(
                                                            0xFF06B6D4),
                                                        width: 1.2,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            // SMOOTH 60FPS PLAYHEAD
                                            Positioned(
                                              left: (playheadX - 10.0)
                                                  .clamp(0.0, timelineWidth)
                                                  .toDouble(),
                                              top: 0,
                                              bottom: 0,
                                              width: 20,
                                              child: Column(
                                                children: [
                                                  MouseRegion(
                                                    cursor:
                                                        SystemMouseCursors.grab,
                                                    child: GestureDetector(
                                                      behavior: HitTestBehavior
                                                          .opaque,
                                                      onHorizontalDragStart:
                                                          (_) {
                                                        _wasPlayingBeforeScrub =
                                                            widget.isPlaying;
                                                        if (widget.isPlaying) {
                                                          widget.onPlayPause();
                                                        }
                                                        setState(() {
                                                          _scrubSec =
                                                              currentSec;
                                                        });
                                                      },
                                                      onHorizontalDragUpdate:
                                                          (d) {
                                                        final base =
                                                            _scrubSec ??
                                                                currentSec;
                                                        final nextSec = (base +
                                                                (d.delta.dx /
                                                                    pps))
                                                            .clamp(
                                                                0.0,
                                                                widget
                                                                    .totalSec);
                                                        setState(() {
                                                          _scrubSec = nextSec;
                                                        });
                                                        widget.onSeek(nextSec);
                                                      },
                                                      onHorizontalDragEnd: (_) {
                                                        setState(() {
                                                          _scrubSec = null;
                                                        });
                                                        if (_wasPlayingBeforeScrub) {
                                                          _wasPlayingBeforeScrub =
                                                              false;
                                                          widget.onPlayPause();
                                                        }
                                                      },
                                                      onHorizontalDragCancel:
                                                          () {
                                                        setState(() {
                                                          _scrubSec = null;
                                                        });
                                                      },
                                                      child: Container(
                                                        width: 16,
                                                        height: 15,
                                                        alignment:
                                                            Alignment.topCenter,
                                                        child: Container(
                                                          width: 12,
                                                          height: 12,
                                                          decoration:
                                                              BoxDecoration(
                                                            color: th.accent,
                                                            boxShadow: [
                                                              BoxShadow(
                                                                color: th.accent
                                                                    .withAlpha(
                                                                        120),
                                                                blurRadius: 6,
                                                              ),
                                                            ],
                                                            borderRadius:
                                                                BorderRadius
                                                                    .only(
                                                              topLeft:
                                                                  Radius.circular(
                                                                      2),
                                                              topRight:
                                                                  Radius.circular(
                                                                      2),
                                                              bottomLeft:
                                                                  Radius.circular(
                                                                      6),
                                                              bottomRight:
                                                                  Radius.circular(
                                                                      6),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  Expanded(
                                                    child: IgnorePointer(
                                                      child: Container(
                                                        width: 1.6,
                                                        color: th.accent,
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
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // PINNED BOTTOM HORIZONTAL SCROLLBAR
                  Container(
                    height: 11,
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(58, 1.5, 4, 1.5),
                    decoration: BoxDecoration(
                      color: th.bgInput,
                      borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(9)),
                      border: Border(top: BorderSide(color: th.border)),
                    ),
                    child: LayoutBuilder(
                      builder: (context, sbConstraints) {
                        final trackW =
                            sbConstraints.maxWidth.clamp(40.0, 6000.0);
                        final thumbW =
                            (trackW * _hThumbRatio).clamp(28.0, trackW);
                        final maxLeft = math.max(0.0, trackW - thumbW);
                        final thumbLeft =
                            (_hScrollRatio * maxLeft).clamp(0.0, maxLeft);

                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (d) {
                            if (maxLeft <= 0) return;
                            _setHorizontalFromRatio(
                                (d.localPosition.dx - thumbW * 0.5) / maxLeft);
                          },
                          onHorizontalDragUpdate: (d) {
                            if (maxLeft <= 0) return;
                            _setHorizontalFromRatio(
                                (thumbLeft + d.delta.dx) / maxLeft);
                          },
                          child: Stack(
                            children: [
                              Positioned(
                                left: thumbLeft,
                                top: 0,
                                bottom: 0,
                                width: thumbW,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: Colors.white.withAlpha(55),
                                    borderRadius: BorderRadius.circular(5),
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

              if (isDropping)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF06B6D4).withAlpha(24),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      alignment: Alignment.center,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F172A).withAlpha(235),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFF06B6D4)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.add_to_queue_rounded,
                                size: 15, color: Color(0xFF06B6D4)),
                            SizedBox(width: 6),
                            Text(
                              'Drop Media Here to Add to Timeline',
                              style: TextStyle(
                                fontSize: 11.5,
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
            ],
          ),
        );
      },
    );
  }

  Widget _tinyIconBtn({
    required IconData icon,
    required Color color,
    required String tooltip,
    required VoidCallback? onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Icon(icon, size: 15, color: color),
        ),
      ),
    );
  }

  Color _extraCaptionTrackColor(String trackId) {
    final up = trackId.toUpperCase();
    if (up == 'C3') return const Color(0xFFF472B6); // Pink
    if (up == 'C2') return const Color(0xFF22D3EE); // Cyan
    return const Color(0xFFFACC15); // Amber C1
  }

  Widget _buildSlimHeaderCell({
    required String tag,
    required Color color,
    required double height,
    required bool isSelected,
    required bool isVisible,
    required bool isLocked,
    VoidCallback? onTap,
    VoidCallback? onToggleEye,
    VoidCallback? onToggleLock,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: isSelected
            ? color.withAlpha(28)
            : StudioTheme.current.bgHeader,
        border: Border(
          left: BorderSide(
            color: isSelected ? color : Colors.transparent,
            width: isSelected ? 2.0 : 0.0,
          ),
          right: BorderSide(color: StudioTheme.current.border),
          bottom: BorderSide(color: Colors.white.withAlpha(8)),
        ),
      ),
      child: Row(
        children: [
          Text(
            tag,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: isLocked ? Colors.white38 : color,
            ),
          ),
          const Spacer(),
          if (onToggleEye != null)
            InkWell(
              onTap: onToggleEye,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.5),
                child: Icon(
                  isVisible
                      ? Icons.visibility_rounded
                      : Icons.visibility_off_rounded,
                  size: 11.5,
                  color: isVisible ? Colors.white60 : Colors.white24,
                ),
              ),
            ),
          if (onToggleLock != null)
            InkWell(
              onTap: onToggleLock,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.5),
                child: Icon(
                  isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                  size: 11,
                  color: isLocked ? Colors.amberAccent : Colors.white30,
                ),
              ),
            ),
        ],
      ),
      ),
    );
  }

  Widget _buildExtraCaptionsLane(
    CaptionTrackData track,
    double timelineWidth,
    double height,
    double pps,
  ) {
    final accent = _extraCaptionTrackColor(track.id);
    final isLocked = _isTrackLocked(track.id);
    final isVisible = track.style.isVisible;

    return Container(
      height: height,
      width: timelineWidth,
      decoration: BoxDecoration(
        color: widget.activeCaptionTrackId == track.id
            ? accent.withAlpha(10)
            : Colors.transparent,
        border: Border(bottom: BorderSide(color: Colors.white.withAlpha(8))),
      ),
      child: Stack(
        children: [
          if (track.captions.isEmpty)
            Positioned(
              left: 8,
              top: 2,
              bottom: 2,
              child: InkWell(
                onTap: () => widget.onSelectCaptionTrack?.call(track.id),
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: accent.withAlpha(14),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: accent.withAlpha(45)),
                  ),
                  child: Text(
                    '${track.id} Empty — Translate from C1 or Import .SRT in Text Tab',
                    style: const TextStyle(fontSize: 9, color: Colors.white54),
                  ),
                ),
              ),
            )
          else
            for (final cap in track.captions)
              () {
                final isSelected = cap.id == widget.selectedCaptionId;
                final leftPx = (cap.startSec * pps).clamp(0.0, timelineWidth);
                final widthPx =
                    (cap.durationSec * pps).clamp(16.0, timelineWidth);

                return Positioned(
                  left: leftPx,
                  top: 2,
                  bottom: 2,
                  width: widthPx,
                  child: MouseRegion(
                    cursor: isLocked
                        ? SystemMouseCursors.forbidden
                        : SystemMouseCursors.grab,
                    child: GestureDetector(
                      onTap: () {
                        _clearMultiSelection();
                        widget.onSelectExtraCaption?.call(track.id, cap);
                        widget.onSeek(cap.startSec + 0.05);
                      },
                      onSecondaryTapUp: (d) async {
                        widget.onSelectExtraCaption?.call(track.id, cap);
                        final choice = await showMenu<String>(
                          context: context,
                          color: const Color(0xFF151E32),
                          position: RelativeRect.fromLTRB(
                            d.globalPosition.dx,
                            d.globalPosition.dy,
                            d.globalPosition.dx + 1,
                            d.globalPosition.dy + 1,
                          ),
                          items: [
                            const PopupMenuItem(
                              value: 'jump',
                              child: Row(children: [
                                Icon(Icons.play_arrow_rounded,
                                    size: 15, color: Color(0xFF06B6D4)),
                                SizedBox(width: 8),
                                Text('Jump Playhead to Caption',
                                    style: TextStyle(fontSize: 12)),
                              ]),
                            ),
                            PopupMenuItem(
                              value: 'delete_cap',
                              child: Row(children: [
                                const Icon(Icons.delete_outline_rounded,
                                    size: 15, color: Colors.redAccent),
                                const SizedBox(width: 8),
                                Text('Delete Block from ${track.id}',
                                    style: const TextStyle(
                                        fontSize: 12, color: Colors.redAccent)),
                              ]),
                            ),
                            if (widget.onDeleteExtraCaptionTrack != null) ...[
                              const PopupMenuDivider(),
                              PopupMenuItem(
                                value: 'delete_track',
                                child: Row(children: [
                                  const Icon(Icons.layers_clear_rounded,
                                      size: 15, color: Colors.redAccent),
                                  const SizedBox(width: 8),
                                  Text('Remove ${track.id} Track',
                                      style: const TextStyle(
                                          fontSize: 12,
                                          color: Colors.redAccent)),
                                ]),
                              ),
                            ],
                          ],
                        );
                        if (choice == 'jump') {
                          widget.onSeek(cap.startSec + 0.05);
                        } else if (choice == 'delete_cap') {
                          widget.onDeleteExtraCaption?.call(track.id, cap);
                        } else if (choice == 'delete_track') {
                          widget.onDeleteExtraCaptionTrack?.call(track.id);
                        }
                      },
                      onHorizontalDragUpdate: (d) {
                        if (_isTrackpadPanZooming || isLocked) return;
                        final deltaSec = d.delta.dx / pps;
                        final dur = cap.durationSec;
                        final snappedStart =
                            _snapTime(cap.startSec + deltaSec, ignoreId: cap.id);
                        cap.startSec = snappedStart;
                        cap.endSec = snappedStart + dur;
                        widget.onLayerChanged();
                      },
                      onHorizontalDragEnd: (_) => _clearSnapLine(),
                      onHorizontalDragCancel: _clearSnapLine,
                      child: Container(
                        decoration: BoxDecoration(
                          color: isVisible
                              ? accent.withAlpha(isSelected ? 120 : 48)
                              : Colors.white10,
                          borderRadius: BorderRadius.circular(3.5),
                          border: Border.all(
                            color: isSelected
                                ? Colors.white
                                : (isVisible
                                    ? accent.withAlpha(155)
                                    : Colors.white24),
                            width: isSelected ? 1.4 : 0.7,
                          ),
                        ),
                        child: Row(
                          children: [
                            if (widthPx >= 28 && !isLocked)
                              MouseRegion(
                                cursor: SystemMouseCursors.resizeLeftRight,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onHorizontalDragUpdate: (d) {
                                    if (_isTrackpadPanZooming) return;
                                    final nextStart = _snapTime(
                                      cap.startSec + (d.delta.dx / pps),
                                      ignoreId: cap.id,
                                    );
                                    if (cap.endSec - nextStart >= 0.25) {
                                      cap.startSec = nextStart;
                                      widget.onLayerChanged();
                                    }
                                  },
                                  onHorizontalDragEnd: (_) => _clearSnapLine(),
                                  child: Container(
                                    width: 4,
                                    height: double.infinity,
                                    color: Colors.white
                                        .withAlpha(isSelected ? 170 : 45),
                                  ),
                                ),
                              ),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                cap.text.replaceAll('\n', ' '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w500,
                                  color: isVisible
                                      ? Colors.white
                                      : Colors.white38,
                                ),
                              ),
                            ),
                            if (widthPx >= 28 && !isLocked)
                              MouseRegion(
                                cursor: SystemMouseCursors.resizeLeftRight,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onHorizontalDragUpdate: (d) {
                                    if (_isTrackpadPanZooming) return;
                                    final nextEnd = _snapTime(
                                      cap.endSec + (d.delta.dx / pps),
                                      ignoreId: cap.id,
                                    );
                                    if (nextEnd - cap.startSec >= 0.25) {
                                      cap.endSec = nextEnd;
                                      widget.onLayerChanged();
                                    }
                                  },
                                  onHorizontalDragEnd: (_) => _clearSnapLine(),
                                  child: Container(
                                    width: 4,
                                    height: double.infinity,
                                    color: Colors.white
                                        .withAlpha(isSelected ? 170 : 45),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }(),
        ],
      ),
    );
  }

  Widget _buildCaptionsLane(double timelineWidth, double height, double pps) {
    return Container(
      height: height,
      width: timelineWidth,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Colors.white.withAlpha(8))),
      ),
      child: Stack(
        children: [
          if (widget.captions.isEmpty)
            Positioned(
              left: 8,
              top: 2,
              bottom: 2,
              child: InkWell(
                onTap: widget.isProcessing ? null : widget.onImportSrt,
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFACC15).withAlpha(12),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                        color: const Color(0xFFFACC15).withAlpha(35)),
                  ),
                  child: const Text(
                    '+ Import .SRT',
                    style: TextStyle(fontSize: 9.5, color: Colors.white54),
                  ),
                ),
              ),
            )
          else
            for (final cap in widget.captions)
              _buildCaptionBlock(context, cap, timelineWidth, pps),
        ],
      ),
    );
  }

  Widget _buildCaptionBlock(
    BuildContext context,
    CaptionItem cap,
    double timelineWidth,
    double pps,
  ) {
    final isLocked = _isTrackLocked('C1');
    final isMultiSelected = _multiSelectedCaptionIds.contains(cap.id);
    final isSelected = cap.id == widget.selectedCaptionId || isMultiSelected;
    final leftPx = (cap.startSec * pps).clamp(0.0, timelineWidth);
    final widthPx = (cap.durationSec * pps).clamp(16.0, timelineWidth);

    return Positioned(
      left: leftPx,
      top: 2,
      bottom: 2,
      width: widthPx,
      child: MouseRegion(
        cursor:
            isLocked ? SystemMouseCursors.forbidden : SystemMouseCursors.grab,
        child: GestureDetector(
          onTap: () {
            if (HardwareKeyboard.instance.isShiftPressed ||
                HardwareKeyboard.instance.isControlPressed) {
              setState(() {
                if (isMultiSelected) {
                  _multiSelectedCaptionIds.remove(cap.id);
                } else {
                  _multiSelectedCaptionIds.add(cap.id);
                }
              });
            } else {
              _clearMultiSelection();
              widget.onSelectCaption?.call(cap);
              widget.onSeek(cap.startSec + 0.05);
            }
          },
          onSecondaryTapUp: (d) =>
              _showCaptionContextMenu(context, d.globalPosition, cap),
          onHorizontalDragUpdate: (d) {
            if (_isTrackpadPanZooming || isLocked) return;
            final deltaSec = d.delta.dx / pps;
            if (isMultiSelected && _multiSelectedCaptionIds.length > 1) {
              for (final item in widget.captions) {
                if (_multiSelectedCaptionIds.contains(item.id)) {
                  final dur = item.durationSec;
                  final nextStart =
                      (item.startSec + deltaSec).clamp(0.0, 99999.0);
                  item.startSec = nextStart;
                  item.endSec = nextStart + dur;
                }
              }
              widget.onLayerChanged();
              return;
            }
            final dur = cap.durationSec;
            final rawStart = cap.startSec + deltaSec;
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
                  ? (isMultiSelected
                      ? const Color(0xFF06B6D4).withAlpha(140)
                      : const Color(0xFFFACC15).withAlpha(isSelected ? 115 : 50))
                  : Colors.white10,
              borderRadius: BorderRadius.circular(3.5),
              border: Border.all(
                color: isSelected
                    ? Colors.white
                    : (widget.captionTrackVisible
                        ? const Color(0xFFFACC15).withAlpha(150)
                        : Colors.white24),
                width: isSelected ? 1.4 : 0.7,
              ),
            ),
            child: Row(
              children: [
                if (widthPx >= 28 && !isLocked)
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeLeftRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragUpdate: (d) {
                        if (_isTrackpadPanZooming) return;
                        final nextStart = _snapTime(
                          cap.startSec + (d.delta.dx / pps),
                          ignoreId: cap.id,
                        );
                        if (cap.endSec - nextStart >= 0.25) {
                          cap.startSec = nextStart;
                          widget.onLayerChanged();
                        }
                      },
                      onHorizontalDragEnd: (_) => _clearSnapLine(),
                      child: Container(
                        width: 4,
                        height: double.infinity,
                        color: Colors.white.withAlpha(isSelected ? 170 : 45),
                      ),
                    ),
                  ),
                const SizedBox(width: 3),
                Expanded(
                  child: Text(
                    cap.text.replaceAll('\n', ' '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w500,
                      color: widget.captionTrackVisible
                          ? Colors.white
                          : Colors.white38,
                    ),
                  ),
                ),
                if (widthPx >= 28 && !isLocked)
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeLeftRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragUpdate: (d) {
                        if (_isTrackpadPanZooming) return;
                        final nextEnd = _snapTime(
                          cap.endSec + (d.delta.dx / pps),
                          ignoreId: cap.id,
                        );
                        if (nextEnd - cap.startSec >= 0.25) {
                          cap.endSec = nextEnd;
                          widget.onLayerChanged();
                        }
                      },
                      onHorizontalDragEnd: (_) => _clearSnapLine(),
                      child: Container(
                        width: 4,
                        height: double.infinity,
                        color: Colors.white.withAlpha(isSelected ? 170 : 45),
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

  /// Renders clickable yellow diamond markers (◆) directly on Timeline clips/layers for active Keyframes
  List<Widget> _buildKeyframeDiamonds({
    required String itemId,
    required double blockStartSec,
    required double blockWidthPx,
    required double pps,
  }) {
    final kfs = EffectsStore.of(itemId).keyframes;
    if (kfs.isEmpty) return const [];
    final markers = <Widget>[];
    for (final kf in kfs) {
      final relPx = (kf.timeSec - blockStartSec) * pps;
      if (relPx < -4 || relPx > blockWidthPx + 4) continue;
      final clampedLeft = (relPx - 5.5).clamp(2.0, math.max(2.0, blockWidthPx - 13.0)).toDouble();
      markers.add(
        Positioned(
          left: clampedLeft,
          bottom: 1,
          child: Tooltip(
            message: 'Keyframe @ ${kf.timeSec.toStringAsFixed(1)}s (Click to jump)',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onSeek(kf.timeSec),
              child: const Icon(
                Icons.diamond_rounded,
                size: 11,
                color: Color(0xFFFACC15),
                shadows: [Shadow(color: Colors.black, blurRadius: 3)],
              ),
            ),
          ),
        ),
      );
    }
    return markers;
  }

  String _prettyTransitionLabel(String id) {
    const names = <String, String>{
      'dissolve': 'Dissolve',
      'fade': 'Crossfade',
      'fadeblack': 'Fade Black',
      'fadewhite': 'Flash White',
      'fadegrays': 'Fade Grays',
      'slideleft': 'Slide Left',
      'slideright': 'Slide Right',
      'slideup': 'Slide Up',
      'slidedown': 'Slide Down',
      'smoothleft': 'Smooth Left',
      'smoothright': 'Smooth Right',
      'smoothup': 'Smooth Up',
      'smoothdown': 'Smooth Down',
      'wipeleft': 'Wipe Left',
      'wiperight': 'Wipe Right',
      'wipeup': 'Wipe Up',
      'wipedown': 'Wipe Down',
      'wipetl': 'Wipe TL',
      'wipetr': 'Wipe TR',
      'wipebl': 'Wipe BL',
      'wipebr': 'Wipe BR',
      'diagtl': 'Diag TL',
      'diagtr': 'Diag TR',
      'diagbl': 'Diag BL',
      'diagbr': 'Diag BR',
      'zoomin': 'Zoom In',
      'circleopen': 'Circle Open',
      'circleclose': 'Circle Close',
      'circlecrop': 'Circle Crop',
      'rectcrop': 'Rect Crop',
      'radial': 'Radial',
      'horzopen': 'Horz Open',
      'horzclose': 'Horz Close',
      'vertopen': 'Vert Open',
      'vertclose': 'Vert Close',
      'pixelize': 'Pixelize',
      'hblur': 'Blur Morph',
      'distance': 'Color Morph',
      'squeezeh': 'Squeeze H',
      'squeezev': 'Squeeze V',
      'hlslice': 'Slice Left',
      'hrslice': 'Slice Right',
      'hlwind': 'Wind Left',
      'hrwind': 'Wind Right',
    };
    return names[id] ?? id;
  }

  Future<void> _showCutTransitionContextMenu(
    BuildContext context,
    Offset globalPos,
    int cutIdx,
    String? assignedId,
  ) async {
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
          value: 'edit',
          child: Row(children: [
            const Icon(Icons.tune_rounded, size: 15, color: Color(0xFF06B6D4)),
            const SizedBox(width: 8),
            Text('Edit Cut ${cutIdx + 1}↔${cutIdx + 2} in Edit Tab',
                style: const TextStyle(fontSize: 12)),
          ]),
        ),
        const PopupMenuDivider(),
        for (final quick in const [
          (id: 'dissolve', label: 'Dissolve'),
          (id: 'fadeblack', label: 'Fade Black'),
          (id: 'zoomin', label: 'Zoom In'),
          (id: 'smoothleft', label: 'Smooth Left'),
          (id: 'wipeleft', label: 'Wipe Left'),
          (id: 'hblur', label: 'Blur Morph'),
        ])
          PopupMenuItem(
            value: 'set_${quick.id}',
            child: Row(children: [
              const Icon(Icons.auto_awesome_motion_rounded,
                  size: 14, color: Color(0xFFFACC15)),
              const SizedBox(width: 8),
              Text(
                'Set: ${quick.label}${assignedId == quick.id ? " ✓" : ""}',
                style: const TextStyle(fontSize: 11.5),
              ),
            ]),
          ),
        if (assignedId != null && assignedId != 'none') ...[
          const PopupMenuDivider(),
          PopupMenuItem(
            value: 'remove',
            child: Row(children: [
              const Icon(Icons.delete_outline_rounded,
                  size: 15, color: Colors.redAccent),
              const SizedBox(width: 8),
              Text('Remove Transition (Cut ${cutIdx + 1}↔${cutIdx + 2})',
                  style:
                      const TextStyle(fontSize: 12, color: Colors.redAccent)),
            ]),
          ),
        ],
      ],
    );
    if (choice == null || widget.isProcessing) return;
    if (choice == 'edit') {
      widget.onSelectCutTransition?.call(cutIdx);
    } else if (choice == 'remove') {
      widget.onRemoveCutTransition?.call(cutIdx);
    } else if (choice.startsWith('set_')) {
      widget.onDropCutTransition?.call(cutIdx, choice.substring(4));
    }
  }

  /// Renders Premiere Pro / CapCut style Drag-and-Drop Transition Zones + Bowtie Badges
  /// directly on every cut seam between adjacent clips on V1!
  List<Widget> _buildCutTransitionZones(
    BuildContext context,
    double timelineWidth,
    double pps,
  ) {
    if (widget.clips.length < 2) return const [];
    final sorted = List<VideoClipItem>.from(widget.clips)
      ..sort((a, b) => a.startSec.compareTo(b.startSec));

    final zones = <Widget>[];
    for (int i = 0; i < sorted.length - 1; i++) {
      final clipA = sorted[i];
      final clipB = sorted[i + 1];
      final gapSec = clipB.startSec - clipA.endSec;
      final seamSec =
          (gapSec >= -0.2 && gapSec <= 2.5)
              ? ((clipA.endSec + clipB.startSec) / 2.0)
              : clipA.endSec;
      final seamX = (seamSec * pps).clamp(0.0, timelineWidth).toDouble();

      final assignedRaw = widget.perCutTransitions[i];
      final hasAssigned =
          assignedRaw != null && assignedRaw.isNotEmpty && assignedRaw != 'none';
      final cutDur = widget.perCutDurations[i] ?? 1.0;
      final isSelectedCut = widget.selectedCutIndex == i && hasAssigned;

      // Wide comfortable hit zone (56px when dragging, or scaled to transition duration when assigned)
      final badgeWidth = widget.isDraggingTransition
          ? 64.0
          : (hasAssigned
              ? (cutDur * pps).clamp(32.0, 96.0).toDouble()
              : 24.0);
      final leftPx = (seamX - badgeWidth / 2.0)
          .clamp(0.0, math.max<double>(0.0, timelineWidth - badgeWidth))
          .toDouble();

      zones.add(
        Positioned(
          left: leftPx,
          top: 0,
          bottom: 0,
          width: badgeWidth,
          child: DragTarget<String>(
            onWillAcceptWithDetails: (details) =>
                !widget.isProcessing && details.data.startsWith('transition:'),
            onAcceptWithDetails: (details) {
              final trId = details.data.replaceFirst('transition:', '').trim();
              if (trId.isNotEmpty) {
                widget.onDropCutTransition?.call(i, trId);
              }
            },
            builder: (ctx, candidateData, rejectedData) {
              final isHovering = candidateData.isNotEmpty;
              final hoverId = isHovering
                  ? candidateData.first!.replaceFirst('transition:', '').trim()
                  : null;
              final label = hasAssigned
                  ? _prettyTransitionLabel(assignedRaw)
                  : (hoverId != null ? _prettyTransitionLabel(hoverId) : '');

              return Tooltip(
                message: hasAssigned
                    ? 'Cut ${i + 1}↔${i + 2}: $label (${cutDur.toStringAsFixed(1)}s)\nClick: Edit • Drag transition here to replace • Right-click: Remove'
                    : 'Cut ${i + 1}↔${i + 2}: Drag any Transition from Edit Tab & Drop Here',
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      widget.onSelectCutTransition?.call(i);
                      widget.onSeek((seamSec - 1.2).clamp(0.0, widget.totalSec).toDouble());
                    },
                    onSecondaryTapUp: (d) => _showCutTransitionContextMenu(
                      context,
                      d.globalPosition,
                      i,
                      hasAssigned ? assignedRaw : null,
                    ),
                    child: Center(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 110),
                        height: isHovering
                            ? (_trackHeight - 1.0).clamp(18.0, 64.0).toDouble()
                            : (hasAssigned || widget.isDraggingTransition)
                                ? (_trackHeight - 4.0).clamp(16.0, 56.0).toDouble()
                                : 16.0,
                        width: isHovering
                            ? badgeWidth
                            : (hasAssigned
                                ? badgeWidth
                                : (widget.isDraggingTransition ? 46.0 : 16.0)),
                        padding: EdgeInsets.symmetric(
                          horizontal: (hasAssigned || isHovering) ? 3 : 0,
                        ),
                        decoration: BoxDecoration(
                          gradient: isHovering
                              ? const LinearGradient(
                                  colors: [Color(0xFFFACC15), Color(0xFF06B6D4)],
                                )
                              : hasAssigned
                                  ? LinearGradient(
                                      colors: isSelectedCut
                                          ? const [
                                              Color(0xFF06B6D4),
                                              Color(0xFF8B5CF6),
                                            ]
                                          : const [
                                              Color(0xFF0E7490),
                                              Color(0xFF6D28D9),
                                            ],
                                    )
                                  : null,
                          color: isHovering || hasAssigned
                              ? null
                              : (widget.isDraggingTransition
                                  ? const Color(0xFF06B6D4).withAlpha(65)
                                  : const Color(0xFF0F172A).withAlpha(200)),
                          borderRadius: BorderRadius.circular(
                              (hasAssigned || isHovering || widget.isDraggingTransition)
                                  ? 5
                                  : 8),
                          border: Border.all(
                            color: isHovering
                                ? Colors.white
                                : isSelectedCut
                                    ? const Color(0xFFFACC15)
                                    : (hasAssigned
                                        ? const Color(0xFF22D3EE)
                                        : (widget.isDraggingTransition
                                            ? const Color(0xFF22D3EE)
                                            : Colors.white38)),
                            width: isHovering
                                ? 1.8
                                : (isSelectedCut ? 1.5 : 1.0),
                          ),
                          boxShadow: (isHovering || hasAssigned)
                              ? [
                                  BoxShadow(
                                    color: (isHovering
                                            ? const Color(0xFFFACC15)
                                            : const Color(0xFF06B6D4))
                                        .withAlpha(110),
                                    blurRadius: isHovering ? 8 : 4,
                                  ),
                                ]
                              : null,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isHovering
                                  ? Icons.add_circle_rounded
                                  : (hasAssigned
                                      ? Icons.auto_awesome_motion_rounded
                                      : Icons.compare_arrows_rounded),
                              size: (hasAssigned || isHovering) ? 10.5 : 10,
                              color: isHovering
                                  ? Colors.black
                                  : (hasAssigned
                                      ? Colors.white
                                      : (widget.isDraggingTransition
                                          ? const Color(0xFF67E8F9)
                                          : Colors.white60)),
                            ),
                            if ((hasAssigned && badgeWidth >= 46) ||
                                isHovering) ...[
                              const SizedBox(width: 2.5),
                              Flexible(
                                child: Text(
                                  isHovering ? 'Drop' : label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 8.2,
                                    fontWeight: FontWeight.bold,
                                    color: isHovering
                                        ? Colors.black
                                        : Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
    }
    return zones;
  }

  Widget _buildVideoClipBlock(
    BuildContext context,
    VideoClipItem clip,
    double timelineWidth,
    double pps,
  ) {
    final isLocked = _isTrackLocked('V1');
    final isMultiSelected = _multiSelectedClipIds.contains(clip.id);
    final isSelected = (clip.id == widget.selectedClipId &&
            widget.selectedClipTarget == 'video') ||
        isMultiSelected;
    final leftPx = (clip.startSec * pps).clamp(0.0, timelineWidth);
    final widthPx = (clip.durationSec * pps).clamp(24.0, timelineWidth);
    final hasSpeed = (clip.speed - 1.0).abs() > 0.05;

    return Positioned(
      left: leftPx,
      top: 2,
      bottom: 2,
      width: widthPx,
      child: MouseRegion(
        cursor:
            isLocked ? SystemMouseCursors.forbidden : SystemMouseCursors.grab,
        child: GestureDetector(
          onTap: () {
            _clearMultiSelection();
            widget.onSelectClip(clip, 'video');
          },
          onSecondaryTapUp: (d) =>
              _showClipContextMenu(context, d.globalPosition, clip, 'video'),
          // 2D Drag: Horizontal (Time) + Vertical (Move V1 -> V2)
          onPanStart: (_) => _verticalDragAccum = 0.0,
          onPanUpdate: (d) {
            if (_isTrackpadPanZooming || isLocked) return;
            if (d.delta.dx.abs() > 0.01) {
              final deltaSec = d.delta.dx / pps;
              if (isMultiSelected && _multiSelectedClipIds.length > 1) {
                for (final c in widget.clips) {
                  if (_multiSelectedClipIds.contains(c.id)) {
                    c.startSec = (c.startSec + deltaSec).clamp(0.0, 99999.0);
                  }
                }
                widget.onLayerChanged();
              } else {
                clip.startSec =
                    _snapTime(clip.startSec + deltaSec, ignoreId: clip.id);
                widget.onLayerChanged();
              }
            }
            _verticalDragAccum += d.delta.dy;
            if (_verticalDragAccum <= -(_trackHeight * 0.55)) {
              _verticalDragAccum = 0.0;
              widget.onMoveClipTrack?.call(clip, 'video', -1);
            }
          },
          onPanEnd: (_) {
            _verticalDragAccum = 0.0;
            _clearSnapLine();
          },
          onPanCancel: () {
            _verticalDragAccum = 0.0;
            _clearSnapLine();
          },
          child: Container(
            decoration: BoxDecoration(
              color: isSelected
                  ? StudioTheme.current.accent.withAlpha(65)
                  : StudioTheme.current.bgSurface,
              borderRadius: BorderRadius.circular(5),
              border: Border(
                top: BorderSide(
                  color: isSelected
                      ? Colors.white
                      : StudioTheme.current.accent,
                  width: 2.5,
                ),
                left: BorderSide(
                  color: isSelected
                      ? Colors.white
                      : StudioTheme.current.borderStrong,
                  width: isSelected ? 1.2 : 0.7,
                ),
                right: BorderSide(
                  color: isSelected
                      ? Colors.white
                      : StudioTheme.current.borderStrong,
                  width: isSelected ? 1.2 : 0.7,
                ),
                bottom: BorderSide(
                  color: isSelected
                      ? Colors.white
                      : StudioTheme.current.borderStrong,
                  width: isSelected ? 1.2 : 0.7,
                ),
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Row(
                  children: [
                if (widthPx >= 40 && !isLocked)
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeLeftRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragUpdate: (d) {
                        if (_isTrackpadPanZooming) return;
                        final deltaSec = d.delta.dx / pps;
                        if (clip.durationSec - deltaSec >= 0.5 &&
                            clip.startSec + deltaSec >= 0.0) {
                          clip.startSec += deltaSec;
                          clip.trimStartSec =
                              (clip.trimStartSec + deltaSec).clamp(0.0, 99999.0);
                          clip.durationSec -= deltaSec;
                          widget.onLayerChanged();
                        }
                      },
                      child: Container(
                        width: 4,
                        height: double.infinity,
                        color: Colors.white.withAlpha(isSelected ? 190 : 60),
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    clip.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: Colors.white),
                  ),
                ),
                if (hasSpeed && widthPx >= 75)
                  Container(
                    margin: const EdgeInsets.only(right: 4),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 0.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFA855F7).withAlpha(180),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      '${clip.speed.toStringAsFixed(1)}x',
                      style: const TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                  ),
                if (widthPx >= 40 && !isLocked)
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeLeftRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragUpdate: (d) {
                        if (_isTrackpadPanZooming) return;
                        final deltaSec = d.delta.dx / pps;
                        clip.durationSec = (clip.durationSec + deltaSec)
                            .clamp(0.5, clip.sourceDurationSec);
                        widget.onLayerChanged();
                      },
                      child: Container(
                        width: 4,
                        height: double.infinity,
                        color: Colors.white.withAlpha(isSelected ? 190 : 60),
                      ),
                    ),
                  ),
              ],
            ),
                ..._buildKeyframeDiamonds(
                  itemId: clip.id,
                  blockStartSec: clip.startSec,
                  blockWidthPx: widthPx.clamp(22.0, timelineWidth).toDouble(),
                  pps: pps,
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
    double pps,
  ) {
    final isLocked = _isTrackLocked('A1');
    final isMultiSelected = _multiSelectedClipIds.contains(clip.id);
    final isSelected = (clip.id == widget.selectedClipId &&
            widget.selectedClipTarget == 'audio') ||
        isMultiSelected;
    final leftPx = (clip.startSec * pps).clamp(0.0, timelineWidth);
    final widthPx = (clip.durationSec * pps).clamp(24.0, timelineWidth);

    return Positioned(
      left: leftPx,
      top: 2,
      bottom: 2,
      width: widthPx,
      child: MouseRegion(
        cursor:
            isLocked ? SystemMouseCursors.forbidden : SystemMouseCursors.grab,
        child: GestureDetector(
          onTap: () {
            _clearMultiSelection();
            widget.onSelectClip(clip, 'audio');
          },
          onSecondaryTapUp: (d) =>
              _showClipContextMenu(context, d.globalPosition, clip, 'audio'),
          // 2D Drag: Horizontal (Time) + Vertical (Move A1 -> A2)
          onPanStart: (_) => _verticalDragAccum = 0.0,
          onPanUpdate: (d) {
            if (_isTrackpadPanZooming || isLocked) return;
            if (d.delta.dx.abs() > 0.01) {
              final rawStart = clip.startSec + (d.delta.dx / pps);
              clip.startSec = _snapTime(rawStart, ignoreId: clip.id);
              widget.onLayerChanged();
            }
            _verticalDragAccum += d.delta.dy;
            if (_verticalDragAccum >= (_trackHeight * 0.55)) {
              _verticalDragAccum = 0.0;
              widget.onMoveClipTrack?.call(clip, 'audio', 1);
            }
          },
          onPanEnd: (_) {
            _verticalDragAccum = 0.0;
            _clearSnapLine();
          },
          onPanCancel: () {
            _verticalDragAccum = 0.0;
            _clearSnapLine();
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Container(
              decoration: BoxDecoration(
                color: clip.isAudioMuted
                    ? Colors.white10
                    : Colors.greenAccent.withAlpha(isSelected ? 90 : 35),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: isSelected
                      ? Colors.white
                      : (clip.isAudioLinked
                          ? Colors.greenAccent.withAlpha(145)
                          : Colors.amberAccent),
                  width: isSelected ? 1.4 : 0.8,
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
                          color: Colors.greenAccent.withAlpha(65),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        InkWell(
                          onTap: () => widget.onToggleClipLink(clip),
                          child: Icon(
                            clip.isAudioLinked
                                ? Icons.link_rounded
                                : Icons.link_off_rounded,
                            size: 11.5,
                            color: clip.isAudioLinked
                                ? const Color(0xFF22D3EE)
                                : Colors.amberAccent,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Text(
                            '${clip.name}${clip.isAudioMuted ? " [Muted]" : ""}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9.5,
                              color: clip.isAudioMuted
                                  ? Colors.white38
                                  : Colors.white,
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
    );
  }

  /// Renders standalone Audio layers when moved into the A1 lane (with GlobalObjectKey so vertical drag stays unbroken)
  Widget _buildOverlayBlockInLane(
    String tag,
    int idx,
    TimelineLayer layer,
    double timelineWidth,
    double pps,
  ) {
    final isLocked = _isTrackLocked(tag);
    final isMultiSelected = _multiSelectedLayerIds.contains(layer.id);
    final isSelected = layer.id == widget.selectedLayerId || isMultiSelected;
    final leftPx = layer.startSec * pps;
    final widthPx =
        ((layer.endSec - layer.startSec).clamp(0.5, 99999.0)) * pps;

    return Positioned(
      key: GlobalObjectKey(layer.id),
      left: leftPx,
      top: 2,
      bottom: 2,
      width: widthPx.clamp(22.0, timelineWidth),
      child: MouseRegion(
        cursor:
            isLocked ? SystemMouseCursors.forbidden : SystemMouseCursors.grab,
        child: GestureDetector(
          onTap: () {
            _clearMultiSelection();
            widget.onSelectLayer(layer);
          },
          onSecondaryTapUp: (d) =>
              _showLayerContextMenu(context, d.globalPosition, idx, layer),
          onPanStart: (_) => _verticalDragAccum = 0.0,
          onPanUpdate: (details) {
            if (_isTrackpadPanZooming || isLocked) return;
            if (details.delta.dx.abs() > 0.01) {
              final deltaSec = details.delta.dx / pps;
              final duration = layer.endSec - layer.startSec;
              final snappedStart =
                  _snapTime(layer.startSec + deltaSec, ignoreId: layer.id);
              layer.startSec = snappedStart;
              layer.endSec = snappedStart + duration;
              widget.onLayerChanged();
            }
            _verticalDragAccum += details.delta.dy;
            if (_verticalDragAccum >= (_trackHeight * 0.55)) {
              _verticalDragAccum = 0.0;
              _moveLayerVertical(idx, 1); // Move A1 -> A2
            }
          },
          onPanEnd: (_) {
            _verticalDragAccum = 0.0;
            _clearSnapLine();
          },
          onPanCancel: () {
            _verticalDragAccum = 0.0;
            _clearSnapLine();
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Container(
              decoration: BoxDecoration(
                color: layer.isVisible
                    ? Colors.greenAccent.withAlpha(isSelected ? 110 : 45)
                    : Colors.white10,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: isSelected
                      ? Colors.white
                      : Colors.greenAccent.withAlpha(155),
                  width: isSelected ? 1.4 : 0.8,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (layer.isVisible)
                    IgnorePointer(
                      child: CustomPaint(
                        painter: _WaveformPainter(
                          seed: layer.name.hashCode,
                          color: Colors.greenAccent.withAlpha(65),
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      if (widthPx >= 32 && !isLocked)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragUpdate: (details) {
                              if (_isTrackpadPanZooming) return;
                              final nextStart = _snapTime(
                                layer.startSec + (details.delta.dx / pps),
                                ignoreId: layer.id,
                              );
                              if (layer.endSec - nextStart >= 0.4) {
                                layer.startSec = nextStart;
                                widget.onLayerChanged();
                              }
                            },
                            onHorizontalDragEnd: (_) => _clearSnapLine(),
                            child: Container(
                              width: 4,
                              height: double.infinity,
                              color: Colors.white
                                  .withAlpha(isSelected ? 160 : 50),
                            ),
                          ),
                        ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          layer.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w500,
                            color: layer.isVisible
                                ? Colors.white
                                : Colors.white38,
                          ),
                        ),
                      ),
                      if (widthPx >= 32 && !isLocked)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragUpdate: (details) {
                              if (_isTrackpadPanZooming) return;
                              final nextEnd = _snapTime(
                                layer.endSec + (details.delta.dx / pps),
                                ignoreId: layer.id,
                              );
                              if (nextEnd - layer.startSec >= 0.4) {
                                layer.endSec = nextEnd;
                                widget.onLayerChanged();
                              }
                            },
                            onHorizontalDragEnd: (_) => _clearSnapLine(),
                            child: Container(
                              width: 4,
                              height: double.infinity,
                              color: Colors.white
                                  .withAlpha(isSelected ? 160 : 50),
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
    );
  }

  Widget _buildOverlayLane(
    String tag,
    int idx,
    TimelineLayer layer,
    double timelineWidth,
    double trackHeight,
    double pps,
  ) {
    final isLocked = _isTrackLocked(tag);

    if (layer.type == 'empty_video') {
      return Container(
        height: trackHeight,
        width: timelineWidth,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: Colors.white.withAlpha(8))),
        ),
        child: Stack(
          children: [
            Positioned(
              left: 8,
              top: 2,
              bottom: 2,
              child: PopupMenuButton<String>(
                enabled: !widget.isProcessing,
                color: const Color(0xFF151E32),
                onSelected: (choice) =>
                    widget.onPopulateEmptyTrack?.call(idx, choice),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'video', child: Text('Add Video Clip')),
                  PopupMenuItem(value: 'image', child: Text('Add Image / Logo')),
                  PopupMenuItem(value: 'text', child: Text('Add Text')),
                  PopupMenuItem(value: 'shape', child: Text('Add Shape')),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: const Color(0xFF06B6D4).withAlpha(15),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                        color: const Color(0xFF06B6D4).withAlpha(60)),
                  ),
                  child: const Text(
                    '+ Add Video / Image / Text / Shape',
                    style: TextStyle(fontSize: 9.5, color: Colors.white70),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (layer.type == 'empty_audio') {
      return Container(
        height: trackHeight,
        width: timelineWidth,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: Colors.white.withAlpha(8))),
        ),
        child: Stack(
          children: [
            Positioned(
              left: 8,
              top: 2,
              bottom: 2,
              child: InkWell(
                onTap: widget.isProcessing
                    ? null
                    : () => widget.onPopulateEmptyTrack?.call(idx, 'audio'),
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: Colors.greenAccent.withAlpha(15),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.greenAccent.withAlpha(60)),
                  ),
                  child: const Text(
                    '+ Add Audio / Music / Voiceover',
                    style: TextStyle(fontSize: 9.5, color: Colors.white70),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final isMultiSelected = _multiSelectedLayerIds.contains(layer.id);
    final isSelected = layer.id == widget.selectedLayerId || isMultiSelected;
    final leftPx = layer.startSec * pps;
    final widthPx =
        ((layer.endSec - layer.startSec).clamp(0.5, 99999.0)) * pps;
    final isNest = layer.type == 'nest';
    final baseColor = isNest
        ? const Color(0xFF10B981)
        : layer.type == 'text'
            ? const Color(0xFFA855F7)
            : layer.type == 'shape'
                ? ColorUtils.parseColor(layer.color,
                    fallback: Colors.amberAccent)
                : layer.type == 'image'
                    ? const Color(0xFF06B6D4)
                    : Colors.greenAccent;

    return Container(
      height: trackHeight,
      width: timelineWidth,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Colors.white.withAlpha(8))),
      ),
      child: Stack(
        children: [
          Positioned(
            key: GlobalObjectKey(layer.id),
            left: leftPx,
            top: 2,
            bottom: 2,
            width: widthPx.clamp(22.0, timelineWidth),
            child: MouseRegion(
              cursor: isLocked
                  ? SystemMouseCursors.forbidden
                  : SystemMouseCursors.grab,
              child: GestureDetector(
                onTap: () {
                  if (HardwareKeyboard.instance.isShiftPressed ||
                      HardwareKeyboard.instance.isControlPressed) {
                    setState(() {
                      if (isMultiSelected) {
                        _multiSelectedLayerIds.remove(layer.id);
                      } else {
                        _multiSelectedLayerIds.add(layer.id);
                      }
                    });
                  } else {
                    _clearMultiSelection();
                    widget.onSelectLayer(layer);
                  }
                },
                onDoubleTap: isNest ? () => widget.onSelectLayer(layer) : null,
                onSecondaryTapUp: (d) =>
                    _showLayerContextMenu(context, d.globalPosition, idx, layer),
                // 2D Drag: Horizontal (Time) + Vertical (Move V2 <-> V3 / A1 <-> A2 <-> A3 <-> A4)
                onPanStart: (_) => _verticalDragAccum = 0.0,
                onPanUpdate: (details) {
                  if (_isTrackpadPanZooming || isLocked) return;
                  if (details.delta.dx.abs() > 0.01) {
                    final deltaSec = details.delta.dx / pps;
                    final snappedStart = _snapTime(layer.startSec + deltaSec,
                        ignoreId: layer.id);
                    final actualDelta = snappedStart - layer.startSec;
                    if (isNest) {
                      layer.shiftTiming(actualDelta);
                    } else {
                      final duration = layer.endSec - layer.startSec;
                      layer.startSec = snappedStart;
                      layer.endSec = snappedStart + duration;
                    }
                    widget.onLayerChanged();
                  }
                  _verticalDragAccum += details.delta.dy;
                  if (_verticalDragAccum <= -(_trackHeight * 0.55)) {
                    _verticalDragAccum = 0.0;
                    _moveLayerVertical(idx, -1);
                  } else if (_verticalDragAccum >= (_trackHeight * 0.55)) {
                    _verticalDragAccum = 0.0;
                    _moveLayerVertical(idx, 1);
                  }
                },
                onPanEnd: (_) {
                  _verticalDragAccum = 0.0;
                  _clearSnapLine();
                },
                onPanCancel: () {
                  _verticalDragAccum = 0.0;
                  _clearSnapLine();
                },
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    decoration: BoxDecoration(
                      color: layer.isVisible
                          ? baseColor.withAlpha(isSelected ? 78 : 34)
                          : Colors.white10,
                      borderRadius: BorderRadius.circular(5),
                      border: Border(
                        top: BorderSide(
                          color: isSelected
                              ? Colors.white
                              : (layer.isVisible ? baseColor : Colors.white24),
                          width: 2.5,
                        ),
                        left: BorderSide(
                          color: isSelected
                              ? Colors.white
                              : baseColor.withAlpha(80),
                          width: isSelected ? 1.2 : 0.7,
                        ),
                        right: BorderSide(
                          color: isSelected
                              ? Colors.white
                              : baseColor.withAlpha(80),
                          width: isSelected ? 1.2 : 0.7,
                        ),
                        bottom: BorderSide(
                          color: isSelected
                              ? Colors.white
                              : baseColor.withAlpha(80),
                          width: isSelected ? 1.2 : 0.7,
                        ),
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
                                color: Colors.greenAccent.withAlpha(65),
                              ),
                            ),
                          ),
                        Row(
                          children: [
                            if (widthPx >= 32 && !isLocked)
                              MouseRegion(
                                cursor: SystemMouseCursors.resizeLeftRight,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onHorizontalDragUpdate: (details) {
                                    if (_isTrackpadPanZooming) return;
                                    final nextStart = _snapTime(
                                      layer.startSec + (details.delta.dx / pps),
                                      ignoreId: layer.id,
                                    );
                                    if (layer.endSec - nextStart >= 0.4) {
                                      layer.startSec = nextStart;
                                      widget.onLayerChanged();
                                    }
                                  },
                                  onHorizontalDragEnd: (_) => _clearSnapLine(),
                                  child: Container(
                                    width: 4,
                                    height: double.infinity,
                                    color: Colors.white
                                        .withAlpha(isSelected ? 160 : 50),
                                  ),
                                ),
                              ),
                            const SizedBox(width: 4),
                            if (isNest) ...[
                              const Icon(Icons.folder_copy_rounded,
                                  size: 11, color: Colors.white),
                              const SizedBox(width: 4),
                            ],
                            Expanded(
                              child: Text(
                                isNest
                                    ? '${layer.name} (${layer.nestedChildren.length} layers)'
                                    : layer.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: isNest
                                      ? FontWeight.bold
                                      : FontWeight.w500,
                                  color: layer.isVisible
                                      ? Colors.white
                                      : Colors.white38,
                                ),
                              ),
                            ),
                            if (widthPx >= 32 && !isLocked)
                              MouseRegion(
                                cursor: SystemMouseCursors.resizeLeftRight,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onHorizontalDragUpdate: (details) {
                                    if (_isTrackpadPanZooming) return;
                                    final nextEnd = _snapTime(
                                      layer.endSec + (details.delta.dx / pps),
                                      ignoreId: layer.id,
                                    );
                                    if (nextEnd - layer.startSec >= 0.4) {
                                      layer.endSec = nextEnd;
                                      widget.onLayerChanged();
                                    }
                                  },
                                  onHorizontalDragEnd: (_) => _clearSnapLine(),
                                  child: Container(
                                    width: 4,
                                    height: double.infinity,
                                    color: Colors.white
                                        .withAlpha(isSelected ? 160 : 50),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        ..._buildKeyframeDiamonds(
                          itemId: layer.id,
                          blockStartSec: layer.startSec,
                          blockWidthPx: widthPx.clamp(22.0, timelineWidth).toDouble(),
                          pps: pps,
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

  int _chooseStep() {
    if (pixelsPerSecond >= 50) return 1;
    if (pixelsPerSecond >= 20) return 5;
    if (pixelsPerSecond >= 8) return 10;
    if (pixelsPerSecond >= 3) return 30;
    if (pixelsPerSecond >= 1.2) return 60;
    return 120;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final majorPaint = Paint()
      ..color = Colors.white38
      ..strokeWidth = 1.0;
    final minorPaint = Paint()
      ..color = Colors.white12
      ..strokeWidth = 0.8;

    final step = _chooseStep();
    final minorStep = math.max(1, step ~/ 5);

    for (int sec = 0; sec <= totalSeconds.ceil(); sec += minorStep) {
      final x = sec * pixelsPerSecond;
      if (x > size.width) break;

      final isMajor = sec % step == 0;
      canvas.drawLine(
        Offset(x, isMajor ? size.height - 7 : size.height - 3),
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
              color: Colors.white54,
              fontSize: 9,
              fontFamily: 'Consolas',
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 3, 2));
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

  int _chooseStep() {
    if (pixelsPerSecond >= 50) return 1;
    if (pixelsPerSecond >= 20) return 5;
    if (pixelsPerSecond >= 8) return 10;
    if (pixelsPerSecond >= 3) return 30;
    if (pixelsPerSecond >= 1.2) return 60;
    return 120;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = Colors.white.withAlpha(6)
      ..strokeWidth = 1.0;

    final step = _chooseStep();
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
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;

    final rng = math.Random(seed);
    final midY = size.height * 0.52;
    const barGap = 4.0;
    final maxAmp = size.height * 0.34;

    for (double x = 4; x < size.width - 4; x += barGap) {
      final amp = (0.18 + rng.nextDouble() * 0.82) * maxAmp;
      canvas.drawLine(Offset(x, midY - amp), Offset(x, midY + amp), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) =>
      oldDelegate.seed != seed || oldDelegate.color != color;
}


class _MarkerPinPainter extends CustomPainter {
  final Color color;
  final bool hasNote;

  _MarkerPinPainter({required this.color, required this.hasNote});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(2, 1)
      ..lineTo(w - 2, 1)
      ..lineTo(w - 2, h * 0.58)
      ..lineTo(w * 0.5, h - 1)
      ..lineTo(2, h * 0.58)
      ..close();

    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..color = Colors.black.withAlpha(200)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    canvas.drawPath(path, fillPaint);
    canvas.drawPath(path, borderPaint);

    if (hasNote) {
      final dotPaint = Paint()..color = Colors.black.withAlpha(190);
      canvas.drawCircle(Offset(w * 0.5, h * 0.34), 1.8, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _MarkerPinPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.hasNote != hasNote;
}
