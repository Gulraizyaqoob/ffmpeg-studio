import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/editor_models.dart';
import '../services/ffmpeg_service.dart';
import 'color_picker_dialog.dart';
import 'properties_panel.dart';


/// Controller bridging global editable ShortcutHandler commands to TimelinePanel state.
class TimelineController {
  void Function(String toolId)? _setTool;
  VoidCallback? _toggleSnap;
  VoidCallback? _fitToScreen;
  VoidCallback? _toggleSelectAll;
  bool Function()? _triggerRippleDelete;
  bool Function()? _deleteMultiSelectedIfAny;
  List<String> Function()? _getSelectedClipIds;
  List<String> Function()? _getSelectedLayerIds;
  VoidCallback? _clearMultiSelection;

  void setTool(String toolId) => _setTool?.call(toolId);
  void toggleSnap() => _toggleSnap?.call();
  void fitToScreen() => _fitToScreen?.call();
  void toggleSelectAll() => _toggleSelectAll?.call();
  bool triggerRippleDelete() => _triggerRippleDelete?.call() ?? false;
  bool deleteMultiSelectedIfAny() => _deleteMultiSelectedIfAny?.call() ?? false;
  List<String> get selectedClipIds => _getSelectedClipIds?.call() ?? const [];
  List<String> get selectedLayerIds => _getSelectedLayerIds?.call() ?? const [];
  void clearMultiSelection() => _clearMultiSelection?.call();

  void _attach({
    required void Function(String toolId) setTool,
    required VoidCallback toggleSnap,
    required VoidCallback fitToScreen,
    required VoidCallback toggleSelectAll,
    required bool Function() triggerRippleDelete,
    required bool Function() deleteMultiSelectedIfAny,
    required List<String> Function() getSelectedClipIds,
    required List<String> Function() getSelectedLayerIds,
    required VoidCallback clearMultiSelection,
  }) {
    _setTool = setTool;
    _toggleSnap = toggleSnap;
    _fitToScreen = fitToScreen;
    _toggleSelectAll = toggleSelectAll;
    _triggerRippleDelete = triggerRippleDelete;
    _deleteMultiSelectedIfAny = deleteMultiSelectedIfAny;
    _getSelectedClipIds = getSelectedClipIds;
    _getSelectedLayerIds = getSelectedLayerIds;
    _clearMultiSelection = clearMultiSelection;
  }

  void _detach() {
    _setTool = null;
    _toggleSnap = null;
    _fitToScreen = null;
    _toggleSelectAll = null;
    _triggerRippleDelete = null;
    _deleteMultiSelectedIfAny = null;
    _getSelectedClipIds = null;
    _getSelectedLayerIds = null;
    _clearMultiSelection = null;
  }
}

enum _TimelineTool { select, trackForward, rippleEdit, razor, hand, type }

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
  final VoidCallback? onCopySelected;
  final VoidCallback? onPasteAtPlayhead;
  final VoidCallback? onDuplicateSelected;
  final void Function(int idx)? onDuplicateLayer;
  final void Function(VideoClipItem clip)? onAltDuplicateClip;
  final void Function(TimelineLayer layer)? onAltDuplicateLayer;
  final void Function(
    List<String> selectedClipIds,
    List<String> selectedLayerIds, {
    String? mode,
  })? onSynchronize;
  final void Function(
    double splitSec, {
    String? targetClipId,
    String? targetLayerId,
    String? targetCaptionId,
    bool cutAllTracks,
  })? onRazorSplitAt;
  final void Function(VideoClipItem clip)? onRippleDeleteClip;
  final void Function(int layerIdx)? onRippleDeleteLayer;
  final void Function(VideoClipItem clip)? onRemoveClipGreenScreen;
  final void Function(int layerIdx)? onRemoveLayerGreenScreen;
  final void Function(double gapStartSec, double gapEndSec)? onRippleDeleteGap;
  final void Function(
    double afterSec,
    double deltaSec, {
    String? excludeClipId,
    String? excludeLayerId,
    String? excludeCaptionId,
    bool rippleAllTracks,
  })? onRippleShift;
  final void Function(double atSec)? onAddTextAtTime;
  final bool v1TrackVisible;
  final VoidCallback? onToggleV1Visibility;
  final double fps;
  final TimelineController? controller;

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
    this.onCopySelected,
    this.onPasteAtPlayhead,
    this.onDuplicateSelected,
    this.onDuplicateLayer,
    this.onAltDuplicateClip,
    this.onAltDuplicateLayer,
    this.onSynchronize,
    this.onRazorSplitAt,
    this.onRippleDeleteClip,
    this.onRippleDeleteLayer,
    this.onRemoveClipGreenScreen,
    this.onRemoveLayerGreenScreen,
    this.onRippleDeleteGap,
    this.onRippleShift,
    this.onAddTextAtTime,
    this.v1TrackVisible = true,
    this.onToggleV1Visibility,
    this.fps = 30.0,
    this.controller,
  });

  @override
  State<TimelinePanel> createState() => _TimelinePanelState();
}

class _TimelinePanelState extends State<TimelinePanel> {
  static const double _minPps = 0.5;
  static const double _maxPps = 150.0;
  static const double _minTrackHeight = 22.0;
  static const double _maxTrackHeight = 68.0;
  static const double _trackHeaderWidth = 86.0;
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

  // Unsnapped raw pointer accumulators so magnetic snap NEVER traps/glues clips!
  double? _dragRawStartSec;
  double? _trimRawEdgeSec;

  // Smooth 60fps Playhead Scrubbing state
  double? _scrubSec;
  bool _wasPlayingBeforeScrub = false;

  final Set<String> _lockedTracks = {};
  final Set<String> _mutedAudioTracks = {};
  String? _soloAudioTrack;

  // Premiere Pro Active Tool + Resizable 1-Col / 2-Col Tool Dock + Razor Blade Cursor State
  _TimelineTool _activeTool = _TimelineTool.select;
  double _toolDockWidth = 60.0; // < 46px = 1-column vertical strip, >= 46px = 2-column grid
  bool _isResizingToolDock = false;
  Offset? _razorHoverPos;
  double? _razorHoverSec;

  // Tracks in-flight real FFmpeg audio waveform extractions so UI refreshes automatically
  final Set<String> _waveformRequestedPaths = {};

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

  void _attachController(TimelineController? ctrl) {
    ctrl?._attach(
      setTool: _setActiveToolById,
      toggleSnap: () {
        if (!mounted) return;
        setState(() => _snapEnabled = !_snapEnabled);
      },
      fitToScreen: _fitTimelineToViewport,
      toggleSelectAll: _toggleSelectAllTimelineItems,
      triggerRippleDelete: _triggerRippleDeleteCurrent,
      deleteMultiSelectedIfAny: () {
        if (_totalMultiSelected > 0) {
          _deleteMultiSelected();
          return true;
        }
        return false;
      },
      getSelectedClipIds: () => _multiSelectedClipIds.toList(),
      getSelectedLayerIds: () => _multiSelectedLayerIds.toList(),
      clearMultiSelection: _clearMultiSelection,
    );
  }

  void _setActiveToolById(String toolId) {
    if (!mounted) return;
    _TimelineTool next = _TimelineTool.select;
    switch (toolId) {
      case 'trackForward':
        next = _TimelineTool.trackForward;
        break;
      case 'rippleEdit':
        next = _TimelineTool.rippleEdit;
        break;
      case 'razor':
        next = _TimelineTool.razor;
        break;
      case 'hand':
        next = _TimelineTool.hand;
        break;
      case 'type':
        next = _TimelineTool.type;
        break;
      case 'select':
      default:
        next = _TimelineTool.select;
        break;
    }
    setState(() {
      _activeTool = next;
      if (next != _TimelineTool.razor) {
        _razorHoverPos = null;
        _razorHoverSec = null;
      }
    });
  }

  void _toggleSelectAllTimelineItems() {
    if (!mounted || widget.isProcessing) return;
    final realLayers = widget.layers
        .where((l) => l.type != 'empty_video' && l.type != 'empty_audio')
        .toList();
    final totalAvailable =
        widget.captions.length + widget.clips.length + realLayers.length;
    if (totalAvailable == 0) return;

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
  }

  @override
  void initState() {
    super.initState();
    _attachController(widget.controller);
    HardwareKeyboard.instance.addHandler(_handleTimelineKey);
    _horizontalCtrl.addListener(_syncBottomScrollbar);
  }

  @override
  void didUpdateWidget(covariant TimelinePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._detach();
      _attachController(widget.controller);
    }
  }

  @override
  void dispose() {
    widget.controller?._detach();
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
    if (widget.isProcessing) return false;

    // Immediately repaint Razor Blade cursor (Red <-> Yellow ALL-Tracks) when Shift is pressed/released!
    if ((event is KeyDownEvent || event is KeyUpEvent) &&
        _activeTool == _TimelineTool.razor &&
        _razorHoverPos != null &&
        (event.logicalKey == LogicalKeyboardKey.shiftLeft ||
            event.logicalKey == LogicalKeyboardKey.shiftRight)) {
      setState(() {});
      return false;
    }

    if (event is! KeyDownEvent) return false;
    if (_isTypingInTextField()) return false;

    if (_totalMultiSelected > 0 &&
        event.logicalKey == LogicalKeyboardKey.escape) {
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

  /// Requests real FFmpeg audio waveform peaks asynchronously (cached once per file path)
  List<double>? _waveformPeaksFor(String mediaPath) {
    if (mediaPath.isEmpty || FFmpegService.isImageFile(mediaPath)) return null;
    final cached = FFmpegService.getCachedWaveformPeaks(mediaPath);
    if (cached != null) return cached;
    if (!_waveformRequestedPaths.contains(mediaPath)) {
      _waveformRequestedPaths.add(mediaPath);
      FFmpegService.extractAudioWaveformPeaks(mediaPath).then((_) {
        if (mounted) setState(() {});
      });
    }
    return null;
  }

  /// Selects clicked item AND every clip/layer/caption starting at or after [fromSec] (Premiere Pro 'A' Tool!)
  void _selectAllForwardFrom(double fromSec) {
    final nextClips = <String>{};
    final nextLayers = <String>{};
    final nextCaps = <String>{};
    for (final c in widget.clips) {
      if (c.startSec >= fromSec - 0.05) nextClips.add(c.id);
    }
    for (final l in widget.layers) {
      if (l.type == 'empty_video' || l.type == 'empty_audio') continue;
      if (l.startSec >= fromSec - 0.05) nextLayers.add(l.id);
    }
    for (final cap in widget.captions) {
      if (cap.startSec >= fromSec - 0.05) nextCaps.add(cap.id);
    }
    setState(() {
      _multiSelectedClipIds
        ..clear()
        ..addAll(nextClips);
      _multiSelectedLayerIds
        ..clear()
        ..addAll(nextLayers);
      _multiSelectedCaptionIds
        ..clear()
        ..addAll(nextCaps);
    });
  }

  /// Triggers Ripple Delete on currently selected clip or layer (Shift+Delete)
  bool _triggerRippleDeleteCurrent() {
    if (widget.selectedClipId != null && widget.onRippleDeleteClip != null) {
      for (final c in widget.clips) {
        if (c.id == widget.selectedClipId) {
          widget.onRippleDeleteClip!(c);
          return true;
        }
      }
    }
    if (widget.selectedLayerId != null && widget.onRippleDeleteLayer != null) {
      for (int i = 0; i < widget.layers.length; i++) {
        if (widget.layers[i].id == widget.selectedLayerId) {
          widget.onRippleDeleteLayer!(i);
          return true;
        }
      }
    }
    if (_multiSelectedClipIds.length == 1 && widget.onRippleDeleteClip != null) {
      final cid = _multiSelectedClipIds.first;
      for (final c in widget.clips) {
        if (c.id == cid) {
          _clearMultiSelection();
          widget.onRippleDeleteClip!(c);
          return true;
        }
      }
    }
    return false;
  }

  /// Detects if [clickSec] falls inside an empty gap between V1 clips (or before the first clip)
  ({double start, double end})? _findEmptyV1GapAt(double clickSec) {
    if (widget.clips.isEmpty) return null;
    final sorted = List<VideoClipItem>.from(widget.clips)
      ..sort((a, b) => a.startSec.compareTo(b.startSec));

    if (clickSec < sorted.first.startSec - 0.05 && sorted.first.startSec >= 0.15) {
      return (start: 0.0, end: sorted.first.startSec);
    }
    for (int i = 0; i < sorted.length - 1; i++) {
      final a = sorted[i];
      final b = sorted[i + 1];
      if (clickSec > a.endSec + 0.02 &&
          clickSec < b.startSec - 0.02 &&
          (b.startSec - a.endSec) >= 0.15) {
        return (start: a.endSec, end: b.startSec);
      }
    }
    return null;
  }

  /// Formats SMPTE Timecode HH:MM:SS:FF (Premiere Pro style blue display!)
  String _formatSmpteTimecode(double sec) {
    final safe = sec.clamp(0.0, 359999.0);
    final fps = widget.fps > 1.0 ? widget.fps : 30.0;
    final totalFrames = (safe * fps).floor();
    final f = totalFrames % fps.round();
    final totalSec = totalFrames ~/ fps.round();
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(h)}:${two(m)}:${two(s)}:${two(f)}';
  }

  /// Toggles Audio Track M (Mute) & S (Solo) right from Premiere-style track headers!
  void _toggleAudioTrackMute(String tag, List<MapEntry<int, TimelineLayer>> laneEntries) {
    final nowMuted = !_mutedAudioTracks.contains(tag);
    setState(() {
      if (nowMuted) {
        _mutedAudioTracks.add(tag);
      } else {
        _mutedAudioTracks.remove(tag);
      }
    });
    if (tag == 'A1') {
      for (final c in widget.clips) {
        if (c.hasAudio && c.isAudioMuted != nowMuted) {
          if (widget.onToggleClipMute != null) {
            widget.onToggleClipMute!(c);
          } else {
            c.isAudioMuted = nowMuted;
          }
        }
      }
      for (final e in laneEntries) {
        if (e.value.isVisible == nowMuted) {
          widget.onToggleVisibility(e.key);
        }
      }
    } else {
      for (final e in laneEntries) {
        if (e.value.isVisible == nowMuted) {
          widget.onToggleVisibility(e.key);
        }
      }
    }
    widget.onLayerChanged();
  }

  void _toggleAudioTrackSolo(String tag) {
    setState(() {
      _soloAudioTrack = (_soloAudioTrack == tag) ? null : tag;
    });
    final soloTag = _soloAudioTrack;
    for (final c in widget.clips) {
      if (!c.hasAudio) continue;
      final shouldMute = soloTag != null
          ? soloTag != 'A1'
          : _mutedAudioTracks.contains('A1');
      if (c.isAudioMuted != shouldMute) {
        if (widget.onToggleClipMute != null) {
          widget.onToggleClipMute!(c);
        } else {
          c.isAudioMuted = shouldMute;
        }
      }
    }
    for (int i = 0; i < widget.layers.length; i++) {
      final l = widget.layers[i];
      if (l.type != 'audio') continue;
      final lTag = l.position == 'a1' ? 'A1' : 'A${l.trackLane + 2}';
      final shouldBeVisible = soloTag != null
          ? lTag == soloTag
          : !_mutedAudioTracks.contains(lTag);
      if (l.isVisible != shouldBeVisible) {
        widget.onToggleVisibility(i);
      }
    }
    widget.onLayerChanged();
  }

  /// Samples real FFmpeg audio amplitude (0.0..1.0) at [atSec] across active V1/A1 & Audio layers for the Live Stereo Meter!
  double _sampleLiveAudioLevel(double atSec) {
    if (!widget.isPlaying) return 0.0;
    double peak = 0.0;

    for (final c in widget.clips) {
      if (!c.hasAudio || c.isAudioMuted) continue;
      if (atSec >= c.startSec && atSec <= c.endSec) {
        final peaks = _waveformPeaksFor(c.path);
        if (peaks != null && peaks.isNotEmpty && c.sourceDurationSec > 0.2) {
          final frac = ((atSec - c.startSec + c.trimStartSec) /
                  c.sourceDurationSec)
              .clamp(0.0, 0.999);
          final idx = (frac * peaks.length).floor().clamp(0, peaks.length - 1);
          final v = (peaks[idx] * c.volume).clamp(0.0, 1.0).toDouble();
          if (v > peak) peak = v;
        }
      }
    }

    for (final l in widget.layers) {
      if (l.type != 'audio' || !l.isVisible) continue;
      if (atSec >= l.startSec && atSec <= l.endSec) {
        final peaks = _waveformPeaksFor(l.content);
        if (peaks != null && peaks.isNotEmpty && l.sourceDurationSec > 0.2) {
          final frac = ((atSec - l.startSec + l.sourceOffsetSec) /
                  l.sourceDurationSec)
              .clamp(0.0, 0.999);
          final idx = (frac * peaks.length).floor().clamp(0, peaks.length - 1);
          if (peaks[idx] > peak) peak = peaks[idx];
        }
      }
    }
    return peak.clamp(0.0, 1.0).toDouble();
  }

  /// Snaps a Razor click/hover timestamp to Playhead, Markers & Clip edges when Snap [S] is ON (hold Ctrl to bypass).
  double _snapRazorTime(double rawSec) {
    final safeRaw = rawSec.clamp(0.0, widget.totalSec).toDouble();
    if (!_snapEnabled || HardwareKeyboard.instance.isControlPressed) {
      return safeRaw;
    }
    final pps = widget.pixelsPerSecond.clamp(_minPps, _maxPps);
    final thresholdSec = 7.5 / pps;
    final candidates = _collectSnapCandidates();
    double best = safeRaw;
    double bestDist = thresholdSec;
    for (final cand in candidates) {
      final d = (cand - safeRaw).abs();
      if (d <= bestDist) {
        bestDist = d;
        best = cand;
      }
    }
    return best;
  }

  String _activeToolHintText() {
    switch (_activeTool) {
      case _TimelineTool.razor:
        return 'Click to split clip into two [C]. Alt overrides a link. Use Shift for all tracks. Hold Ctrl to bypass snap. Press V for Select.';
      case _TimelineTool.rippleEdit:
        return 'Ripple Edit Tool [B]: Drag any clip/layer left or right edge to trim AND automatically close gaps or shift downstream clips! Press V for Select.';
      case _TimelineTool.trackForward:
        return 'Track Select Forward [A]: Click any clip to select it & everything ahead, then drag all together. Press V for Select.';
      case _TimelineTool.hand:
        return 'Hand Tool [H]: Click & drag anywhere on Timeline to pan smoothly. Press V for Select.';
      case _TimelineTool.type:
        return 'Type Tool [T]: Click anywhere on the Timeline to drop a new Text layer at that exact time. Press V for Select.';
      case _TimelineTool.select:
        return '[V] Select • [A] Track Fwd • [B] Ripple • [C] Razor • [H] Hand • [T] Type • [S] Snap • [Ctrl+D] Default Transition • [Ctrl+K] Split • [Shift+Del] Ripple Del';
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
    final oldPps = widget.pixelsPerSecond.clamp(_minPps, _maxPps);
    final nextPps = (oldPps * factor).clamp(_minPps, _maxPps);
    final anchorSec =
        _scrubSec ?? (widget.currentPos.inMilliseconds / 1000.0);
    final oldOffset = _horizontalCtrl.hasClients ? _horizontalCtrl.offset : 0.0;
    final playheadViewportX = (anchorSec * oldPps) - oldOffset;
    widget.onZoomChanged(nextPps);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_horizontalCtrl.hasClients) {
        final targetOffset = ((anchorSec * nextPps) -
                playheadViewportX.clamp(40.0, _lastViewportWidth - 40.0))
            .clamp(0.0, _horizontalCtrl.position.maxScrollExtent)
            .toDouble();
        _horizontalCtrl.jumpTo(targetOffset);
      }
      _syncBottomScrollbar();
    });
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

  List<double> _collectSnapCandidates({String? ignoreId}) {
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
    return candidates;
  }

  /// Single-edge magnetic snap (used for trim handles).
  /// Holding Ctrl temporarily bypasses snap for pixel-exact fine placement.
  double _snapTime(double rawSec, {String? ignoreId}) {
    final safeRaw = rawSec.clamp(0.0, 99999.0).toDouble();
    if (!_snapEnabled || HardwareKeyboard.instance.isControlPressed) {
      if (_activeSnapLineX != null) setState(() => _activeSnapLineX = null);
      return safeRaw;
    }

    final pps = widget.pixelsPerSecond.clamp(_minPps, _maxPps);
    final thresholdSec = 7.0 / pps;
    final candidates = _collectSnapCandidates(ignoreId: ignoreId);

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
      final snapX = best * pps;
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

  /// Dual-edge magnetic snap (checks BOTH left start edge AND right end edge of a dragged clip/layer!).
  /// Always feed the UNSNAPPED `_dragRawStartSec` here so clips snap cleanly and break free effortlessly!
  double _snapSpan(
    double rawStartSec,
    double durationSec, {
    String? ignoreId,
  }) {
    final safeStart = rawStartSec.clamp(0.0, 99999.0).toDouble();
    if (!_snapEnabled || HardwareKeyboard.instance.isControlPressed) {
      if (_activeSnapLineX != null) setState(() => _activeSnapLineX = null);
      return safeStart;
    }

    final pps = widget.pixelsPerSecond.clamp(_minPps, _maxPps);
    final thresholdSec = 7.0 / pps;
    final candidates = _collectSnapCandidates(ignoreId: ignoreId);
    final rawEndSec = safeStart + durationSec;

    double? bestStart;
    double? bestGuideSec;
    double bestDist = thresholdSec;

    for (final cand in candidates) {
      // 1. Check Left Edge (startSec)
      final dStart = (cand - safeStart).abs();
      if (dStart <= bestDist) {
        bestDist = dStart;
        bestStart = cand;
        bestGuideSec = cand;
      }
      // 2. Check Right Edge (endSec)
      final dEnd = (cand - rawEndSec).abs();
      if (dEnd <= bestDist && cand >= durationSec) {
        bestDist = dEnd;
        bestStart = cand - durationSec;
        bestGuideSec = cand;
      }
    }

    if (bestStart != null && bestGuideSec != null) {
      final snapX = bestGuideSec * pps;
      if (_activeSnapLineX != snapX) {
        setState(() => _activeSnapLineX = snapX);
      }
      return bestStart.clamp(0.0, 99999.0).toDouble();
    }

    if (_activeSnapLineX != null) {
      setState(() => _activeSnapLineX = null);
    }
    return safeStart;
  }

  /// Smooth directional hysteresis for vertical track changes:
  /// Horizontal drags decay vertical drift so clips NEVER jump tracks by accident!
  int _consumeVerticalTrackStep(Offset delta) {
    final ax = delta.dx.abs();
    final ay = delta.dy.abs();
    if (ax > ay * 1.4 && ay < 3.0) {
      _verticalDragAccum *= 0.65;
      return 0;
    }
    _verticalDragAccum += delta.dy;
    final threshold = _trackHeight * 0.85;
    if (_verticalDragAccum <= -threshold) {
      _verticalDragAccum = 0.0;
      return -1;
    }
    if (_verticalDragAccum >= threshold) {
      _verticalDragAccum = 0.0;
      return 1;
    }
    return 0;
  }

  /// Moves ALL multi-selected clips, layers & captions together in lockstep!
  void _shiftAllMultiSelected(double deltaSec) {
    if (deltaSec.abs() < 0.0001) return;
    for (final c in widget.clips) {
      if (_multiSelectedClipIds.contains(c.id)) {
        c.startSec = (c.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
      }
    }
    for (final l in widget.layers) {
      if (_multiSelectedLayerIds.contains(l.id)) {
        if (l.type == 'nest') {
          l.shiftTiming(deltaSec);
        } else {
          final dur = l.endSec - l.startSec;
          final ns = (l.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
          l.startSec = ns;
          l.endSec = ns + dur;
        }
      }
    }
    for (final cap in widget.captions) {
      if (_multiSelectedCaptionIds.contains(cap.id)) {
        final dur = cap.durationSec;
        final ns = (cap.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
        cap.startSec = ns;
        cap.endSec = ns + dur;
      }
    }
    widget.onLayerChanged();
  }

  void _clearSnapLine() {
    _dragRawStartSec = null;
    _trimRawEdgeSec = null;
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
    List<List<MapEntry<int, TimelineLayer>>> visualLanes,
    List<MapEntry<int, TimelineLayer>> a1AudioEntries,
    List<List<MapEntry<int, TimelineLayer>>> audioLanes,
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
    for (final laneEntries in visualLanes) {
      for (final entry in laneEntries) {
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
    for (final laneEntries in audioLanes) {
      for (final entry in laneEntries) {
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
        if (widget.onSynchronize != null) ...[
          PopupMenuItem(
            value: 'sync_dialog',
            child: Row(children: [
              const Icon(Icons.sync_rounded, size: 15, color: Color(0xFF22D3EE)),
              const SizedBox(width: 8),
              Text(
                _totalMultiSelected >= 2
                    ? 'Synchronize Selected ($_totalMultiSelected items)...'
                    : 'Synchronize Audio & Video...',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF67E8F9),
                ),
              ),
            ]),
          ),
          const PopupMenuDivider(),
        ],
        const PopupMenuItem(
          value: 'split',
          child: Row(children: [
            Icon(Icons.content_cut_rounded, size: 15, color: Color(0xFF06B6D4)),
            SizedBox(width: 8),
            Text('Split at Playhead (Ctrl+B)', style: TextStyle(fontSize: 12)),
          ]),
        ),
        if (target == 'video' &&
            widget.onRemoveClipGreenScreen != null &&
            !FFmpegService.isImageFile(clip.path))
          const PopupMenuItem(
            value: 'remove_green_clip',
            child: Row(children: [
              Icon(Icons.auto_fix_high_rounded,
                  size: 15, color: Color(0xFF4ADE80)),
              SizedBox(width: 8),
              Text(
                'Remove Green Screen (Transparent)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF4ADE80),
                ),
              ),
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
        if (widget.onCopySelected != null)
          const PopupMenuItem(
            value: 'copy_clip',
            child: Row(children: [
              Icon(Icons.content_copy_rounded, size: 15, color: Color(0xFF22D3EE)),
              SizedBox(width: 8),
              Text('Copy Clip (Ctrl+C)', style: TextStyle(fontSize: 12)),
            ]),
          ),
        if (widget.onPasteAtPlayhead != null)
          const PopupMenuItem(
            value: 'paste_clip',
            child: Row(children: [
              Icon(Icons.content_paste_rounded, size: 15, color: Color(0xFFA855F7)),
              SizedBox(width: 8),
              Text('Paste at Playhead (Ctrl+V)', style: TextStyle(fontSize: 12)),
            ]),
          ),
        if (widget.onDuplicateClip != null)
          const PopupMenuItem(
            value: 'duplicate',
            child: Row(children: [
              Icon(Icons.copy_all_rounded, size: 15, color: Colors.white70),
              SizedBox(width: 8),
              Text('Duplicate Clip (Ctrl+Shift+D / Alt+Drag)', style: TextStyle(fontSize: 12)),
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
        if (widget.onRippleDeleteClip != null)
          const PopupMenuItem(
            value: 'ripple_delete_clip',
            child: Row(children: [
              Icon(Icons.delete_sweep_rounded,
                  size: 15, color: Color(0xFFF97316)),
              SizedBox(width: 8),
              Text('Ripple Delete — Close Gap (Shift+Del)',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFFDBA74))),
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
      case 'sync_dialog':
        final cIds = _multiSelectedClipIds.isNotEmpty
            ? _multiSelectedClipIds.toList()
            : <String>[clip.id];
        final lIds = _multiSelectedLayerIds.toList();
        widget.onSynchronize?.call(cIds, lIds);
        break;
      case 'split':
        widget.onBladeSplit();
        break;
      case 'remove_green_clip':
        widget.onRemoveClipGreenScreen?.call(clip);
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
      case 'copy_clip':
        widget.onCopySelected?.call();
        break;
      case 'paste_clip':
        widget.onPasteAtPlayhead?.call();
        break;
      case 'duplicate':
        widget.onDuplicateClip?.call(clip);
        break;
      case 'delete_audio':
        widget.onDeleteClipAudio(clip);
        break;
      case 'ripple_delete_clip':
        widget.onRippleDeleteClip?.call(clip);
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
        if (layer.type == 'video' && widget.onRemoveLayerGreenScreen != null) ...[
          const PopupMenuItem(
            value: 'remove_green_layer',
            child: Row(children: [
              Icon(Icons.auto_fix_high_rounded,
                  size: 15, color: Color(0xFF4ADE80)),
              SizedBox(width: 8),
              Text(
                'Remove Green Screen (Transparent)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF4ADE80),
                ),
              ),
            ]),
          ),
          const PopupMenuDivider(),
        ],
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
        if (widget.onSynchronize != null) ...[
          PopupMenuItem(
            value: 'sync_dialog',
            child: Row(children: [
              const Icon(Icons.sync_rounded, size: 15, color: Color(0xFF22D3EE)),
              const SizedBox(width: 8),
              Text(
                _totalMultiSelected >= 2
                    ? 'Synchronize Selected ($_totalMultiSelected items)...'
                    : 'Synchronize Audio & Video...',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF67E8F9),
                ),
              ),
            ]),
          ),
          const PopupMenuDivider(),
        ],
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
        if (widget.onCopySelected != null)
          const PopupMenuItem(
            value: 'copy_layer',
            child: Row(children: [
              Icon(Icons.content_copy_rounded, size: 15, color: Color(0xFF22D3EE)),
              SizedBox(width: 8),
              Text('Copy Layer (Ctrl+C)', style: TextStyle(fontSize: 12)),
            ]),
          ),
        if (widget.onPasteAtPlayhead != null)
          const PopupMenuItem(
            value: 'paste_layer',
            child: Row(children: [
              Icon(Icons.content_paste_rounded, size: 15, color: Color(0xFFA855F7)),
              SizedBox(width: 8),
              Text('Paste at Playhead (Ctrl+V)', style: TextStyle(fontSize: 12)),
            ]),
          ),
        if (widget.onDuplicateLayer != null)
          const PopupMenuItem(
            value: 'dup_layer',
            child: Row(children: [
              Icon(Icons.copy_all_rounded, size: 15, color: Colors.white70),
              SizedBox(width: 8),
              Text('Duplicate Layer (Ctrl+Shift+D / Alt+Drag)', style: TextStyle(fontSize: 12)),
            ]),
          ),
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
        if (widget.onRippleDeleteLayer != null)
          const PopupMenuItem(
            value: 'ripple_delete_layer',
            child: Row(children: [
              Icon(Icons.delete_sweep_rounded,
                  size: 15, color: Color(0xFFF97316)),
              SizedBox(width: 8),
              Text('Ripple Delete — Close Gap (Shift+Del)',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFFDBA74))),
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
    if (choice == 'remove_green_layer') {
      widget.onRemoveLayerGreenScreen?.call(idx);
    } else if (choice == 'unnest') {
      widget.onUnnestLayer?.call(idx);
    } else if (choice == 'nest_selected') {
      final ids = _multiSelectedLayerIds.toList();
      _clearMultiSelection();
      widget.onNestLayers?.call(ids);
    } else if (choice == 'sync_dialog') {
      final cIds = _multiSelectedClipIds.toList();
      final lIds = _multiSelectedLayerIds.isNotEmpty
          ? _multiSelectedLayerIds.toList()
          : <String>[layer.id];
      widget.onSynchronize?.call(cIds, lIds);
    } else if (choice == 'move_up') {
      _moveLayerVertical(idx, -1);
    } else if (choice == 'move_down') {
      _moveLayerVertical(idx, 1);
    } else if (choice != null && choice.startsWith('audio_track_')) {
      final tNum = int.tryParse(choice.replaceFirst('audio_track_', '')) ?? 1;
      widget.onMoveLayerToAudioTrack?.call(idx, tNum);
    } else if (choice == 'copy_layer') {
      widget.onCopySelected?.call();
    } else if (choice == 'paste_layer') {
      widget.onPasteAtPlayhead?.call();
    } else if (choice == 'dup_layer') {
      widget.onDuplicateLayer?.call(idx);
    } else if (choice == 'toggle_vis') {
      widget.onToggleVisibility(idx);
    } else if (choice == 'ripple_delete_layer') {
      widget.onRippleDeleteLayer?.call(idx);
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

    final allVisualEntries = widget.layers
        .asMap()
        .entries
        .where((e) => e.value.type != 'audio' && e.value.type != 'empty_audio')
        .toList();
    final visualLaneMap = <int, List<MapEntry<int, TimelineLayer>>>{};
    for (final e in allVisualEntries) {
      visualLaneMap.putIfAbsent(e.value.trackLane, () => []).add(e);
    }
    final visualLaneKeys = visualLaneMap.keys.toList()..sort((a, b) => b.compareTo(a));
    final visualLanes = [for (final k in visualLaneKeys) visualLaneMap[k]!];

    final a1AudioEntries = widget.layers
        .asMap()
        .entries
        .where((e) => e.value.type == 'audio' && e.value.position == 'a1')
        .toList();

    final allAudioEntries = widget.layers
        .asMap()
        .entries
        .where((e) =>
            (e.value.type == 'audio' && e.value.position != 'a1') ||
            e.value.type == 'empty_audio')
        .toList();
    final audioLaneMap = <int, List<MapEntry<int, TimelineLayer>>>{};
    for (final e in allAudioEntries) {
      audioLaneMap.putIfAbsent(e.value.trackLane, () => []).add(e);
    }
    final audioLaneKeys = audioLaneMap.keys.toList()..sort();
    final audioLanes = [for (final k in audioLaneKeys) audioLaneMap[k]!];

    final realLayerCount = widget.layers
        .where((l) => l.type != 'empty_video' && l.type != 'empty_audio')
        .length;
    final extraCapTrackCount =
        widget.extraCaptionTracks.where((t) => t.captions.isNotEmpty).length;
    final hasExportables = realLayerCount > 0 ||
        widget.captions.isNotEmpty ||
        extraCapTrackCount > 0 ||
        widget.clips.length > 1 ||
        widget.perCutTransitions.isNotEmpty;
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
                          if (widget.onSynchronize != null) ...[
                            const SizedBox(width: 5),
                            PopupMenuButton<String>(
                              enabled: !widget.isProcessing && hasAnyMedia,
                              tooltip:
                                  'Synchronize Audio & Video (Waveform Auto-Match or Exact Start Align)',
                              color: th.bgPanel,
                              onSelected: (mode) {
                                final cIds = _multiSelectedClipIds.toList();
                                final lIds = _multiSelectedLayerIds.toList();
                                widget.onSynchronize!(
                                  cIds,
                                  lIds,
                                  mode: mode == 'dialog' ? null : mode,
                                );
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'audio',
                                  child: Row(children: [
                                    Icon(Icons.graphic_eq_rounded,
                                        size: 15, color: Color(0xFF22D3EE)),
                                    SizedBox(width: 8),
                                    Text(
                                      'Auto Sync Audio & Video (Waveform)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF67E8F9),
                                      ),
                                    ),
                                  ]),
                                ),
                                PopupMenuItem(
                                  value: 'start',
                                  child: Row(children: [
                                    Icon(Icons.align_horizontal_left_rounded,
                                        size: 15, color: Color(0xFF4ADE80)),
                                    SizedBox(width: 8),
                                    Text('Align Clip Starts (Exact Stack)',
                                        style: TextStyle(fontSize: 12)),
                                  ]),
                                ),
                                PopupMenuItem(
                                  value: 'end',
                                  child: Row(children: [
                                    Icon(Icons.align_horizontal_right_rounded,
                                        size: 15, color: Color(0xFFA855F7)),
                                    SizedBox(width: 8),
                                    Text('Align Clip Ends',
                                        style: TextStyle(fontSize: 12)),
                                  ]),
                                ),
                                PopupMenuDivider(),
                                PopupMenuItem(
                                  value: 'dialog',
                                  child: Row(children: [
                                    Icon(Icons.tune_rounded,
                                        size: 15, color: Colors.white70),
                                    SizedBox(width: 8),
                                    Text('Synchronize Options...',
                                        style: TextStyle(fontSize: 12)),
                                  ]),
                                ),
                              ],
                              child: Container(
                                height: 20,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                decoration: BoxDecoration(
                                  color: hasAnyMedia
                                      ? const Color(0xFF06B6D4).withAlpha(28)
                                      : th.bgSurface,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: hasAnyMedia
                                        ? const Color(0xFF06B6D4).withAlpha(115)
                                        : th.border,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.sync_rounded,
                                      size: 11.5,
                                      color: hasAnyMedia
                                          ? const Color(0xFF22D3EE)
                                          : th.textMuted,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      'Sync',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: hasAnyMedia
                                            ? th.textPrimary
                                            : th.textMuted,
                                      ),
                                    ),
                                    Icon(
                                      Icons.arrow_drop_down_rounded,
                                      size: 13,
                                      color: hasAnyMedia
                                          ? th.textPrimary
                                          : th.textMuted,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          if (widget.onRemoveClipGreenScreen != null ||
                              widget.onRemoveLayerGreenScreen != null) ...[
                            const SizedBox(width: 5),
                            () {
                              VideoClipItem? selVidClip;
                              if (widget.selectedClipId != null) {
                                for (final c in widget.clips) {
                                  if (c.id == widget.selectedClipId &&
                                      !FFmpegService.isImageFile(c.path)) {
                                    selVidClip = c;
                                    break;
                                  }
                                }
                              }
                              int selVidLayerIdx = -1;
                              if (selVidClip == null &&
                                  widget.selectedLayerId != null) {
                                for (int i = 0; i < widget.layers.length; i++) {
                                  if (widget.layers[i].id ==
                                          widget.selectedLayerId &&
                                      widget.layers[i].type == 'video') {
                                    selVidLayerIdx = i;
                                    break;
                                  }
                                }
                              }
                              final canKey = !widget.isProcessing &&
                                  (selVidClip != null || selVidLayerIdx != -1);
                              return Tooltip(
                                message: canKey
                                    ? '1-Click Remove Green Screen from Selected Video (Auto Transparent Overlay)'
                                    : 'Select any Video Clip (V1 or V2) to 1-Click Remove Green Screen',
                                child: InkWell(
                                  onTap: !canKey
                                      ? null
                                      : () {
                                          if (selVidClip != null) {
                                            widget.onRemoveClipGreenScreen
                                                ?.call(selVidClip);
                                          } else if (selVidLayerIdx != -1) {
                                            widget.onRemoveLayerGreenScreen
                                                ?.call(selVidLayerIdx);
                                          }
                                        },
                                  borderRadius: BorderRadius.circular(5),
                                  child: Container(
                                    height: 20,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6),
                                    decoration: BoxDecoration(
                                      color: canKey
                                          ? const Color(0xFF22C55E).withAlpha(36)
                                          : th.bgSurface,
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(
                                        color: canKey
                                            ? const Color(0xFF4ADE80)
                                                .withAlpha(155)
                                            : th.border,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.auto_fix_high_rounded,
                                          size: 11.5,
                                          color: canKey
                                              ? const Color(0xFF4ADE80)
                                              : th.textMuted,
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          'NoGreen',
                                          style: TextStyle(
                                            fontSize: 9.8,
                                            fontWeight: FontWeight.bold,
                                            color: canKey
                                                ? const Color(0xFF86EFAC)
                                                : th.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }(),
                          ],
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
                                  if (_totalMultiSelected >= 2 &&
                                      widget.onSynchronize != null) ...[
                                    const SizedBox(width: 5),
                                    Tooltip(
                                      message:
                                          'Synchronize $_totalMultiSelected Selected Clips & Audio',
                                      child: InkWell(
                                        onTap: widget.isProcessing
                                            ? null
                                            : () {
                                                widget.onSynchronize!(
                                                  _multiSelectedClipIds.toList(),
                                                  _multiSelectedLayerIds
                                                      .toList(),
                                                );
                                              },
                                        child: const Row(
                                          children: [
                                            Icon(Icons.sync_rounded,
                                                size: 12,
                                                color: Color(0xFF22D3EE)),
                                            SizedBox(width: 2),
                                            Text('Sync',
                                                style: TextStyle(
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFF67E8F9))),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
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

                  // TRACKS AREA + PREMIERE PRO LEFT TOOL DOCK
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildPremiereToolDock(th),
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
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 4),
                                          decoration: BoxDecoration(
                                            color: th.bgInput,
                                            border: Border(
                                              right:
                                                  BorderSide(color: th.border),
                                              bottom:
                                                  BorderSide(color: th.border),
                                            ),
                                          ),
                                          child: Text(
                                            _formatSmpteTimecode(currentSec),
                                            maxLines: 1,
                                            overflow: TextOverflow.clip,
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.bold,
                                              fontFamily: 'Consolas',
                                              color: Color(0xFF3B82F6),
                                              letterSpacing: 0.2,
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
                                  ...visualLaneKeys.map((laneKey) {
                                    final laneEntries = visualLaneMap[laneKey]!;
                                    final tag = 'V${laneKey + 2}';
                                    final firstEntry = laneEntries.first;
                                    final isSelected = laneEntries.any((e) =>
                                        e.value.id == widget.selectedLayerId ||
                                        _multiSelectedLayerIds
                                            .contains(e.value.id));
                                    final anyVisible = laneEntries
                                        .any((e) => e.value.isVisible);
                                    final primaryLayer = firstEntry.value;
                                    final color = primaryLayer.type == 'nest'
                                        ? const Color(0xFF10B981)
                                        : primaryLayer.type == 'text'
                                            ? const Color(0xFFA855F7)
                                            : primaryLayer.type == 'shape'
                                                ? Colors.amberAccent
                                                : const Color(0xFF06B6D4);
                                    return _buildSlimHeaderCell(
                                      tag: tag,
                                      color: color,
                                      height: _trackHeight,
                                      isSelected: isSelected,
                                      isVisible: anyVisible,
                                      isLocked: _isTrackLocked(tag),
                                      onToggleEye: () {
                                        for (final e in laneEntries) {
                                          if (e.value.isVisible == anyVisible) {
                                            widget.onToggleVisibility(e.key);
                                          }
                                        }
                                      },
                                      onToggleLock: () => _toggleTrackLock(tag),
                                    );
                                  }),
                                  _buildSlimHeaderCell(
                                    tag: 'V1',
                                    color: const Color(0xFF2563EB),
                                    height: _trackHeight,
                                    isSelected: widget.selectedClipId != null &&
                                        widget.selectedClipTarget == 'video',
                                    isVisible: widget.v1TrackVisible,
                                    isLocked: _isTrackLocked('V1'),
                                    onToggleEye: widget.onToggleV1Visibility,
                                    onToggleLock: () => _toggleTrackLock('V1'),
                                    showBottomDivider: true,
                                  ),
                                  _buildSlimHeaderCell(
                                    tag: 'A1',
                                    color: const Color(0xFF10B981),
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
                                    isAudioTrack: true,
                                    isMuted: _mutedAudioTracks.contains('A1'),
                                    isSolo: _soloAudioTrack == 'A1',
                                    onToggleMute: () =>
                                        _toggleAudioTrackMute('A1', a1AudioEntries),
                                    onToggleSolo: () =>
                                        _toggleAudioTrackSolo('A1'),
                                    onToggleLock: () => _toggleTrackLock('A1'),
                                  ),
                                  ...audioLaneKeys.map((laneKey) {
                                    final laneEntries = audioLaneMap[laneKey]!;
                                    final tag = 'A${laneKey + 2}';
                                    final isSelected = laneEntries.any((e) =>
                                        e.value.id == widget.selectedLayerId ||
                                        _multiSelectedLayerIds
                                            .contains(e.value.id));
                                    final anyVisible = laneEntries
                                        .any((e) => e.value.isVisible);
                                    return _buildSlimHeaderCell(
                                      tag: tag,
                                      color: const Color(0xFF10B981),
                                      height: _trackHeight,
                                      isSelected: isSelected,
                                      isVisible: anyVisible,
                                      isLocked: _isTrackLocked(tag),
                                      isAudioTrack: true,
                                      isMuted: _mutedAudioTracks.contains(tag) ||
                                          !anyVisible,
                                      isSolo: _soloAudioTrack == tag,
                                      onToggleMute: () =>
                                          _toggleAudioTrackMute(tag, laneEntries),
                                      onToggleSolo: () =>
                                          _toggleAudioTrackSolo(tag),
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
                                    child: MouseRegion(
                                      cursor: _activeTool == _TimelineTool.razor
                                          ? SystemMouseCursors.none
                                          : _activeTool == _TimelineTool.hand
                                              ? SystemMouseCursors.grab
                                              : _activeTool == _TimelineTool.type
                                                  ? SystemMouseCursors.text
                                                  : SystemMouseCursors.basic,
                                      onHover: (ev) {
                                        if (_activeTool == _TimelineTool.razor &&
                                            ev.localPosition.dy >= _rulerHeight) {
                                          final rawSec = (ev.localPosition.dx / pps)
                                              .clamp(0.0, widget.totalSec)
                                              .toDouble();
                                          final snappedSec = _snapRazorTime(rawSec);
                                          setState(() {
                                            _razorHoverPos = Offset(
                                              snappedSec * pps,
                                              ev.localPosition.dy,
                                            );
                                            _razorHoverSec = snappedSec;
                                          });
                                        } else if (_razorHoverPos != null) {
                                          setState(() {
                                            _razorHoverPos = null;
                                            _razorHoverSec = null;
                                          });
                                        }
                                      },
                                      onExit: (_) {
                                        if (_razorHoverPos != null) {
                                          setState(() {
                                            _razorHoverPos = null;
                                            _razorHoverSec = null;
                                          });
                                        }
                                      },
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTapUp: (d) {
                                          final clickSec = (d.localPosition.dx / pps)
                                              .clamp(0.0, widget.totalSec)
                                              .toDouble();
                                          if (_activeTool == _TimelineTool.razor &&
                                              d.localPosition.dy >= _rulerHeight) {
                                            final snapped = _snapRazorTime(clickSec);
                                            if (HardwareKeyboard.instance.isShiftPressed) {
                                              widget.onRazorSplitAt?.call(
                                                snapped,
                                                cutAllTracks: true,
                                              );
                                            } else {
                                              widget.onSeek(snapped);
                                            }
                                            return;
                                          }
                                          if (_activeTool == _TimelineTool.type &&
                                              d.localPosition.dy >= _rulerHeight) {
                                            widget.onAddTextAtTime?.call(clickSec);
                                            setState(() =>
                                                _activeTool = _TimelineTool.select);
                                            return;
                                          }
                                          if (_activeTool == _TimelineTool.trackForward &&
                                              d.localPosition.dy >= _rulerHeight) {
                                            _selectAllForwardFrom(clickSec);
                                            return;
                                          }
                                          _clearMultiSelection();
                                          widget.onSeek(clickSec);
                                        },
                                        onSecondaryTapUp: (d) async {
                                          if (widget.isProcessing ||
                                              d.localPosition.dy < _rulerHeight) {
                                            return;
                                          }
                                          final clickSec = (d.localPosition.dx / pps)
                                              .clamp(0.0, widget.totalSec)
                                              .toDouble();
                                          final gap = _findEmptyV1GapAt(clickSec);
                                          final choice = await showMenu<String>(
                                            context: context,
                                            color: const Color(0xFF151E32),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              side: BorderSide(
                                                  color: Colors.white
                                                      .withAlpha(28)),
                                            ),
                                            position: RelativeRect.fromLTRB(
                                              d.globalPosition.dx,
                                              d.globalPosition.dy,
                                              d.globalPosition.dx + 1,
                                              d.globalPosition.dy + 1,
                                            ),
                                            items: [
                                              if (gap != null &&
                                                  widget.onRippleDeleteGap !=
                                                      null)
                                                PopupMenuItem(
                                                  value: 'ripple_gap',
                                                  child: Row(children: [
                                                    const Icon(
                                                        Icons
                                                            .delete_sweep_rounded,
                                                        size: 15,
                                                        color:
                                                            Color(0xFFF97316)),
                                                    const SizedBox(width: 8),
                                                    Text(
                                                      'Ripple Delete Gap (${(gap.end - gap.start).toStringAsFixed(1)}s)',
                                                      style: const TextStyle(
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color:
                                                            Color(0xFFFDBA74),
                                                      ),
                                                    ),
                                                  ]),
                                                ),
                                              if (widget.onPasteAtPlayhead !=
                                                  null)
                                                const PopupMenuItem(
                                                  value: 'paste_here',
                                                  child: Row(children: [
                                                    Icon(
                                                        Icons
                                                            .content_paste_rounded,
                                                        size: 15,
                                                        color:
                                                            Color(0xFFA855F7)),
                                                    SizedBox(width: 8),
                                                    Text(
                                                        'Paste Here (Ctrl+V)',
                                                        style: TextStyle(
                                                            fontSize: 12)),
                                                  ]),
                                                ),
                                              if (widget.onAddMarker != null)
                                                const PopupMenuItem(
                                                  value: 'marker_here',
                                                  child: Row(children: [
                                                    Icon(
                                                        Icons
                                                            .bookmark_add_rounded,
                                                        size: 15,
                                                        color:
                                                            Color(0xFF22C55E)),
                                                    SizedBox(width: 8),
                                                    Text('Add Marker Here',
                                                        style: TextStyle(
                                                            fontSize: 12)),
                                                  ]),
                                                ),
                                            ],
                                          );
                                          if (choice == 'ripple_gap' &&
                                              gap != null) {
                                            widget.onRippleDeleteGap
                                                ?.call(gap.start, gap.end);
                                          } else if (choice == 'paste_here') {
                                            widget.onSeek(clickSec);
                                            widget.onPasteAtPlayhead?.call();
                                          } else if (choice == 'marker_here') {
                                            widget.onAddMarker?.call(clickSec);
                                          }
                                        },
                                        onPanStart: (d) {
                                          if (_isTrackpadPanZooming) return;
                                          if (_activeTool == _TimelineTool.hand) {
                                            return;
                                          }
                                          if (_activeTool == _TimelineTool.razor) {
                                            return;
                                          }
                                          if (d.localPosition.dy < _rulerHeight) {
                                            return;
                                          }
                                          setState(() {
                                            _marqueeStart = d.localPosition;
                                            _marqueeCurrent = d.localPosition;
                                          });
                                        },
                                        onPanUpdate: (d) {
                                          if (_isTrackpadPanZooming) return;
                                          if (_activeTool == _TimelineTool.hand) {
                                            if (_horizontalCtrl.hasClients) {
                                              final nextX = (_horizontalCtrl
                                                          .offset -
                                                      d.delta.dx)
                                                  .clamp(
                                                      0.0,
                                                      _horizontalCtrl.position
                                                          .maxScrollExtent)
                                                  .toDouble();
                                              _horizontalCtrl.jumpTo(nextX);
                                              _syncBottomScrollbar();
                                            }
                                            if (_verticalCtrl.hasClients) {
                                              final nextY =
                                                  (_verticalCtrl.offset -
                                                          d.delta.dy)
                                                      .clamp(
                                                          0.0,
                                                          _verticalCtrl.position
                                                              .maxScrollExtent)
                                                      .toDouble();
                                              _verticalCtrl.jumpTo(nextY);
                                            }
                                            return;
                                          }
                                          if (_marqueeStart == null) {
                                            return;
                                          }
                                          setState(() {
                                            _marqueeCurrent = d.localPosition;
                                          });
                                          _updateMarqueeSelection(
                                            visualLanes,
                                            a1AudioEntries,
                                            audioLanes,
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
                                                        fps: widget.fps,
                                                        clipSpans: [
                                                          for (final c
                                                              in widget.clips)
                                                            (
                                                              start: c.startSec,
                                                              end: c.endSec,
                                                            ),
                                                        ],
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
                                                ...visualLaneKeys.map((laneKey) {
                                                  return _buildGroupedOverlayLane(
                                                    'V${laneKey + 2}',
                                                    visualLaneMap[laneKey]!,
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
                                                ...audioLaneKeys.map((laneKey) {
                                                  return _buildGroupedOverlayLane(
                                                    'A${laneKey + 2}',
                                                    audioLaneMap[laneKey]!,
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
                                                top: _rulerHeight,
                                                bottom: 0,
                                                child: IgnorePointer(
                                                  child: Container(
                                                    width: 1.2,
                                                    color: const Color(0xFF38BDF8)
                                                        .withAlpha(210),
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
                                            // FLOATING PREMIERE PRO RAZOR BLADE CURSOR + LIVE CUT GUIDE LINE
                                            if (_activeTool == _TimelineTool.razor &&
                                                _razorHoverPos != null) ...[
                                              Positioned(
                                                left: _razorHoverPos!.dx
                                                    .clamp(0.0, timelineWidth)
                                                    .toDouble(),
                                                top: _rulerHeight,
                                                bottom: 0,
                                                child: IgnorePointer(
                                                  child: Container(
                                                    width: HardwareKeyboard
                                                            .instance
                                                            .isShiftPressed
                                                        ? 2.0
                                                        : 1.3,
                                                    color: HardwareKeyboard
                                                            .instance
                                                            .isShiftPressed
                                                        ? const Color(0xFFFACC15)
                                                        : const Color(0xFFEF4444)
                                                            .withAlpha(220),
                                                  ),
                                                ),
                                              ),
                                              Positioned(
                                                left: (_razorHoverPos!.dx - 11.0)
                                                    .clamp(
                                                        0.0,
                                                        math.max(
                                                            0.0,
                                                            timelineWidth -
                                                                24.0))
                                                    .toDouble(),
                                                top: (_razorHoverPos!.dy - 11.0)
                                                    .clamp(
                                                        _rulerHeight,
                                                        9999.0)
                                                    .toDouble(),
                                                child: IgnorePointer(
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      CustomPaint(
                                                        size: const Size(22, 22),
                                                        painter:
                                                            _RazorCursorPainter(
                                                          allTracks:
                                                              HardwareKeyboard
                                                                  .instance
                                                                  .isShiftPressed,
                                                        ),
                                                      ),
                                                      if (_razorHoverSec != null)
                                                        Container(
                                                          margin:
                                                              const EdgeInsets
                                                                  .only(left: 3),
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                                  horizontal: 4,
                                                                  vertical: 1),
                                                          decoration:
                                                              BoxDecoration(
                                                            color: const Color(
                                                                    0xFF0F172A)
                                                                .withAlpha(235),
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        3),
                                                            border: Border.all(
                                                              color: HardwareKeyboard
                                                                      .instance
                                                                      .isShiftPressed
                                                                  ? const Color(
                                                                      0xFFFACC15)
                                                                  : const Color(
                                                                      0xFFEF4444),
                                                              width: 0.8,
                                                            ),
                                                          ),
                                                          child: Text(
                                                            HardwareKeyboard
                                                                    .instance
                                                                    .isShiftPressed
                                                                ? 'ALL ${_formatSmpteTimecode(_razorHoverSec!)}'
                                                                : _formatSmpteTimecode(
                                                                    _razorHoverSec!),
                                                            style:
                                                                const TextStyle(
                                                              fontSize: 8.5,
                                                              fontFamily:
                                                                  'Consolas',
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                              color:
                                                                  Colors.white,
                                                            ),
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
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
                        _buildLiveAudioMeter(th, currentSec),
                      ],
                    ),
                  ),

                  // PINNED BOTTOM HORIZONTAL SCROLLBAR (Premiere Pro Zoom-Handle Style)
                  Container(
                    height: 12,
                    width: double.infinity,
                    padding: EdgeInsets.fromLTRB(
                      (_toolDockWidth < 46.0 ? 34.0 : 60.0) +
                          5.0 +
                          _trackHeaderWidth +
                          2.0,
                      2,
                      28,
                      2,
                    ),
                    decoration: BoxDecoration(
                      color: th.bgInput,
                      border: Border(top: BorderSide(color: th.border)),
                    ),
                    child: LayoutBuilder(
                      builder: (context, sbConstraints) {
                        final trackW =
                            sbConstraints.maxWidth.clamp(40.0, 6000.0);
                        final thumbW =
                            (trackW * _hThumbRatio).clamp(32.0, trackW);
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
                                    color: Colors.white.withAlpha(60),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        margin: const EdgeInsets.only(left: 1),
                                        decoration: BoxDecoration(
                                          color: th.bgPanel,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                              color: Colors.white70, width: 1),
                                        ),
                                      ),
                                      Container(
                                        width: 6,
                                        height: 6,
                                        margin: const EdgeInsets.only(right: 1),
                                        decoration: BoxDecoration(
                                          color: th.bgPanel,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                              color: Colors.white70, width: 1),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),

                  // PREMIERE PRO CONTEXTUAL BOTTOM HINT BAR
                  Container(
                    height: 17,
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.centerLeft,
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A0F1A),
                      borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(9)),
                      border: Border(
                          top: BorderSide(color: Colors.white.withAlpha(12))),
                    ),
                    child: Text(
                      _activeToolHintText(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 9,
                        color: _activeTool == _TimelineTool.razor
                            ? const Color(0xFF93C5FD)
                            : Colors.white54,
                      ),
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
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.add_to_queue_rounded,
                                size: 15, color: Color(0xFF06B6D4)),
                            const SizedBox(width: 6),
                            Text(
                              () {
                                final raw = candidateData.isNotEmpty
                                    ? (candidateData.first ?? '')
                                    : '';
                                if (raw.startsWith('multi:')) {
                                  try {
                                    final list = jsonDecode(
                                        raw.substring(6)) as List;
                                    return 'Drop ${list.length} Selected Items Sequentially onto Timeline';
                                  } catch (_) {}
                                }
                                return 'Drop Media Here to Add to Timeline';
                              }(),
                              style: const TextStyle(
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

  /// Premiere Pro Draggable Tool Dock:
  /// Drag right border LEFT -> 1-Column Straight Vertical Strip (top-to-bottom)!
  /// Drag right border RIGHT -> 2-Column Compact Grid! (Double-click handle to toggle)
  Widget _buildPremiereToolDock(StudioThemePalette th) {
    final isSingleColumn = _toolDockWidth < 46.0;
    final dockWidth = isSingleColumn ? 34.0 : 60.0;

    Widget toolBtn({
      required _TimelineTool tool,
      required IconData icon,
      required String shortcut,
      required String tooltip,
      Color activeBg = const Color(0xFF2563EB),
      Color activeBorder = const Color(0xFF60A5FA),
    }) {
      final active = _activeTool == tool;
      final btnSize = isSingleColumn ? 24.0 : 25.0;
      return Tooltip(
        message: '$tooltip ($shortcut)',
        waitDuration: const Duration(milliseconds: 200),
        child: InkWell(
          onTap: () {
            setState(() {
              _activeTool = tool;
              if (tool != _TimelineTool.razor) {
                _razorHoverPos = null;
                _razorHoverSec = null;
              }
            });
          },
          borderRadius: BorderRadius.circular(5),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            width: btnSize,
            height: btnSize,
            margin: EdgeInsets.symmetric(
              horizontal: isSingleColumn ? 0 : 1.5,
              vertical: 1.5,
            ),
            decoration: BoxDecoration(
              color: active ? activeBg : Colors.white.withAlpha(6),
              borderRadius: BorderRadius.circular(4.5),
              border: Border.all(
                color: active ? activeBorder : Colors.white.withAlpha(14),
                width: active ? 1.15 : 0.7,
              ),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: activeBg.withAlpha(120),
                        blurRadius: 6,
                      )
                    ]
                  : null,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  icon,
                  size: isSingleColumn ? 13.0 : 13.5,
                  color: active ? Colors.white : Colors.white70,
                ),
                Positioned(
                  right: 1.5,
                  bottom: 0.5,
                  child: Text(
                    shortcut,
                    style: TextStyle(
                      fontSize: 6.0,
                      fontWeight: FontWeight.bold,
                      color: active ? Colors.white : Colors.white38,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final selectBtn = toolBtn(
      tool: _TimelineTool.select,
      icon: Icons.near_me_rounded,
      shortcut: 'V',
      tooltip: 'Selection Tool — Drag, Trim & Select Clips',
    );
    final trackFwdBtn = toolBtn(
      tool: _TimelineTool.trackForward,
      icon: Icons.fast_forward_rounded,
      shortcut: 'A',
      tooltip: 'Track Select Forward — Select All Clips Ahead',
    );
    final rippleEditBtn = toolBtn(
      tool: _TimelineTool.rippleEdit,
      icon: Icons.compare_arrows_rounded,
      shortcut: 'B',
      tooltip:
          'Ripple Edit Tool — Trim Clip Edge & Auto-Shift Timeline (No Gaps!)',
      activeBg: const Color(0xFFD97706),
      activeBorder: const Color(0xFFFBBF24),
    );
    final razorBtn = toolBtn(
      tool: _TimelineTool.razor,
      icon: Icons.content_cut_rounded,
      shortcut: 'C',
      tooltip:
          'Razor / Blade Tool — Instant Cut Anywhere (Shift+Click: Cut All Tracks)',
    );
    final handBtn = toolBtn(
      tool: _TimelineTool.hand,
      icon: Icons.pan_tool_rounded,
      shortcut: 'H',
      tooltip: 'Hand Tool — Pan Timeline Smoothly',
    );
    final typeBtn = toolBtn(
      tool: _TimelineTool.type,
      icon: Icons.title_rounded,
      shortcut: 'T',
      tooltip: 'Type Tool — Click Timeline to Add Text',
    );

    final rippleDelBtn = Tooltip(
      message: 'Ripple Delete Selected Clip (Shift+Delete)',
      child: InkWell(
        onTap: widget.isProcessing ? null : _triggerRippleDeleteCurrent,
        borderRadius: BorderRadius.circular(4.5),
        child: Container(
          width: isSingleColumn ? 24 : 52,
          height: isSingleColumn ? 22 : 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFFF97316).withAlpha(24),
            borderRadius: BorderRadius.circular(4.5),
            border: Border.all(
              color: const Color(0xFFF97316).withAlpha(95),
              width: 0.8,
            ),
          ),
          child: isSingleColumn
              ? const Icon(Icons.delete_sweep_rounded,
                  size: 12.5, color: Color(0xFFFDBA74))
              : const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.delete_sweep_rounded,
                        size: 11, color: Color(0xFFFDBA74)),
                    SizedBox(width: 2),
                    Text(
                      'Ripple',
                      style: TextStyle(
                        fontSize: 7.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFFDBA74),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          width: dockWidth,
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          color: const Color(0xFF0C121F),
          child: SingleChildScrollView(
            child: isSingleColumn
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      selectBtn,
                      trackFwdBtn,
                      rippleEditBtn,
                      razorBtn,
                      handBtn,
                      typeBtn,
                      const SizedBox(height: 3),
                      Divider(height: 1, color: Colors.white.withAlpha(14)),
                      const SizedBox(height: 4),
                      rippleDelBtn,
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [selectBtn, trackFwdBtn],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [rippleEditBtn, razorBtn],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [handBtn, typeBtn],
                      ),
                      const SizedBox(height: 4),
                      Divider(height: 1, color: Colors.white.withAlpha(14)),
                      const SizedBox(height: 4),
                      rippleDelBtn,
                    ],
                  ),
          ),
        ),
        // Draggable Resize Handle: Drag Left = 1-Column Strip, Drag Right = 2-Column Grid!
        Tooltip(
          message: isSingleColumn
              ? 'Drag Right (or Double-Click) for 2-Column Tool Dock'
              : 'Drag Left (or Double-Click) for 1-Column Vertical Tool Strip',
          waitDuration: const Duration(milliseconds: 350),
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeLeftRight,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: () {
                setState(() {
                  _toolDockWidth = isSingleColumn ? 60.0 : 34.0;
                });
              },
              onHorizontalDragStart: (_) {
                setState(() => _isResizingToolDock = true);
              },
              onHorizontalDragUpdate: (d) {
                setState(() {
                  _toolDockWidth =
                      (_toolDockWidth + d.delta.dx).clamp(30.0, 68.0).toDouble();
                });
              },
              onHorizontalDragEnd: (_) {
                setState(() {
                  _isResizingToolDock = false;
                  _toolDockWidth = _toolDockWidth < 46.0 ? 34.0 : 60.0;
                });
              },
              onHorizontalDragCancel: () {
                setState(() {
                  _isResizingToolDock = false;
                  _toolDockWidth = _toolDockWidth < 46.0 ? 34.0 : 60.0;
                });
              },
              child: Container(
                width: 5,
                decoration: BoxDecoration(
                  color: _isResizingToolDock
                      ? const Color(0xFF06B6D4).withAlpha(45)
                      : const Color(0xFF0C121F),
                  border: Border(right: BorderSide(color: th.border)),
                ),
                alignment: Alignment.center,
                child: Container(
                  width: 2,
                  height: 26,
                  decoration: BoxDecoration(
                    color: _isResizingToolDock
                        ? const Color(0xFF22D3EE)
                        : Colors.white.withAlpha(45),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Premiere Pro-Style Right-Side Live Stereo Audio dB Level Meter (driven by real FFmpeg audio peaks!)
  Widget _buildLiveAudioMeter(StudioThemePalette th, double currentSec) {
    final baseLevel = _sampleLiveAudioLevel(currentSec);
    final wobble = widget.isPlaying
        ? (math.sin(currentSec * 27.0) * 0.045)
        : 0.0;
    final leftLvl =
        (baseLevel > 0.01 ? (baseLevel + wobble) : 0.0).clamp(0.0, 1.0);
    final rightLvl =
        (baseLevel > 0.01 ? (baseLevel - wobble) : 0.0).clamp(0.0, 1.0);

    Widget bar(double level) {
      return Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 1),
          decoration: BoxDecoration(
            color: const Color(0xFF070B14),
            borderRadius: BorderRadius.circular(1.5),
            border: Border.all(color: Colors.white.withAlpha(14), width: 0.5),
          ),
          alignment: Alignment.bottomCenter,
          child: FractionallySizedBox(
            heightFactor: level.clamp(0.02, 1.0),
            widthFactor: 1.0,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(1),
                gradient: level > 0.02
                    ? const LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [
                          Color(0xFF10B981),
                          Color(0xFF22C55E),
                          Color(0xFFFACC15),
                          Color(0xFFEF4444),
                        ],
                        stops: [0.0, 0.55, 0.82, 1.0],
                      )
                    : null,
                color: level <= 0.02 ? const Color(0xFF1E293B) : null,
              ),
            ),
          ),
        ),
      );
    }

    return Tooltip(
      message: 'Live Stereo Audio Level Meter (L / R)',
      child: Container(
        width: 22,
        padding: const EdgeInsets.fromLTRB(3, 6, 3, 4),
        decoration: BoxDecoration(
          color: const Color(0xFF0A0F1A),
          border: Border(left: BorderSide(color: th.border)),
        ),
        child: Column(
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  bar(leftLvl),
                  bar(rightLvl),
                ],
              ),
            ),
            const SizedBox(height: 3),
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Text('L',
                    style: TextStyle(
                        fontSize: 7,
                        fontWeight: FontWeight.bold,
                        color: Colors.white38)),
                Text('R',
                    style: TextStyle(
                        fontSize: 7,
                        fontWeight: FontWeight.bold,
                        color: Colors.white38)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSlimHeaderCell({
    required String tag,
    required Color color,
    required double height,
    required bool isSelected,
    required bool isVisible,
    required bool isLocked,
    bool isAudioTrack = false,
    bool isMuted = false,
    bool isSolo = false,
    bool showBottomDivider = false,
    VoidCallback? onTap,
    VoidCallback? onToggleEye,
    VoidCallback? onToggleLock,
    VoidCallback? onToggleMute,
    VoidCallback? onToggleSolo,
  }) {
    final badgeBg = isSelected
        ? const Color(0xFF2563EB)
        : color.withAlpha(isLocked ? 22 : 42);
    final badgeFg = isSelected
        ? Colors.white
        : (isLocked ? Colors.white38 : color);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF1E293B)
              : StudioTheme.current.bgHeader,
          border: Border(
            right: BorderSide(color: StudioTheme.current.border),
            bottom: BorderSide(
              color: showBottomDivider
                  ? Colors.white.withAlpha(42)
                  : Colors.white.withAlpha(8),
              width: showBottomDivider ? 1.5 : 1.0,
            ),
          ),
        ),
        child: Row(
          children: [
            if (onToggleLock != null)
              Tooltip(
                message: isLocked ? 'Unlock $tag' : 'Lock $tag',
                child: InkWell(
                  onTap: onToggleLock,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 3),
                    child: Icon(
                      isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                      size: 10.5,
                      color: isLocked ? Colors.amberAccent : Colors.white30,
                    ),
                  ),
                ),
              ),
            Container(
              width: 24,
              height: (height - 7).clamp(14.0, 22.0).toDouble(),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(3.5),
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFF60A5FA)
                      : color.withAlpha(90),
                  width: 0.7,
                ),
              ),
              child: Text(
                tag,
                style: TextStyle(
                  fontSize: 9.2,
                  fontWeight: FontWeight.bold,
                  color: badgeFg,
                ),
              ),
            ),
            const Spacer(),
            if (isAudioTrack) ...[
              if (onToggleMute != null)
                Tooltip(
                  message: isMuted ? 'Unmute $tag' : 'Mute Track $tag',
                  child: InkWell(
                    onTap: onToggleMute,
                    borderRadius: BorderRadius.circular(3),
                    child: Container(
                      width: 15,
                      height: 15,
                      alignment: Alignment.center,
                      margin: const EdgeInsets.only(right: 2),
                      decoration: BoxDecoration(
                        color: isMuted
                            ? const Color(0xFFEF4444)
                            : Colors.white.withAlpha(12),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Text(
                        'M',
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.bold,
                          color: isMuted ? Colors.white : Colors.white60,
                        ),
                      ),
                    ),
                  ),
                ),
              if (onToggleSolo != null)
                Tooltip(
                  message: isSolo ? 'Unsolo $tag' : 'Solo Track $tag',
                  child: InkWell(
                    onTap: onToggleSolo,
                    borderRadius: BorderRadius.circular(3),
                    child: Container(
                      width: 15,
                      height: 15,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isSolo
                            ? const Color(0xFFFACC15)
                            : Colors.white.withAlpha(12),
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Text(
                        'S',
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.bold,
                          color: isSolo ? Colors.black : Colors.white60,
                        ),
                      ),
                    ),
                  ),
                ),
            ] else if (onToggleEye != null)
              Tooltip(
                message: isVisible ? 'Hide $tag' : 'Show $tag',
                child: InkWell(
                  onTap: onToggleEye,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Icon(
                      isVisible
                          ? Icons.visibility_rounded
                          : Icons.visibility_off_rounded,
                      size: 12,
                      color: isVisible ? Colors.white70 : Colors.white24,
                    ),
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
                    cursor: _activeTool == _TimelineTool.razor
                        ? SystemMouseCursors.none
                        : (isLocked
                            ? SystemMouseCursors.forbidden
                            : SystemMouseCursors.grab),
                    child: GestureDetector(
                      onTapUp: (d) {
                        if (_activeTool == _TimelineTool.razor && !isLocked) {
                          final cutSec = _snapRazorTime(
                            cap.startSec + (d.localPosition.dx / pps),
                          );
                          widget.onRazorSplitAt?.call(
                            cutSec,
                            targetCaptionId: cap.id,
                            cutAllTracks:
                                HardwareKeyboard.instance.isShiftPressed,
                          );
                          return;
                        }
                        if (_activeTool == _TimelineTool.trackForward) {
                          _selectAllForwardFrom(cap.startSec);
                          return;
                        }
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
                      onHorizontalDragStart: (_) {
                        _dragRawStartSec = cap.startSec;
                      },
                      onHorizontalDragUpdate: (d) {
                        if (_isTrackpadPanZooming ||
                            isLocked ||
                            _activeTool == _TimelineTool.razor ||
                            _activeTool == _TimelineTool.hand) return;
                        final deltaSec = d.delta.dx / pps;
                        final dur = cap.durationSec;
                        _dragRawStartSec = ((_dragRawStartSec ?? cap.startSec) + deltaSec)
                            .clamp(0.0, 99999.0)
                            .toDouble();
                        final snappedStart = _snapSpan(
                          _dragRawStartSec!,
                          dur,
                          ignoreId: cap.id,
                        );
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
                            if (widthPx >= 24 &&
                                !isLocked &&
                                _activeTool != _TimelineTool.razor)
                              MouseRegion(
                                cursor: SystemMouseCursors.resizeLeftRight,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onHorizontalDragStart: (_) =>
                                      _trimRawEdgeSec = cap.startSec,
                                  onHorizontalDragUpdate: (d) {
                                    if (_isTrackpadPanZooming) return;
                                    _trimRawEdgeSec = ((_trimRawEdgeSec ?? cap.startSec) +
                                            (d.delta.dx / pps))
                                        .clamp(0.0, 99999.0)
                                        .toDouble();
                                    final nextStart = _snapTime(
                                      _trimRawEdgeSec!,
                                      ignoreId: cap.id,
                                    );
                                    if (cap.endSec - nextStart >= 0.25) {
                                      final delta = nextStart - cap.startSec;
                                      if (_activeTool == _TimelineTool.rippleEdit) {
                                        final oldEnd = cap.endSec;
                                        cap.endSec = (cap.endSec - delta)
                                            .clamp(cap.startSec + 0.25, 99999.0)
                                            .toDouble();
                                        widget.onRippleShift?.call(
                                          oldEnd,
                                          -delta,
                                          excludeCaptionId: cap.id,
                                        );
                                      } else {
                                        cap.startSec = nextStart;
                                      }
                                      widget.onLayerChanged();
                                    }
                                  },
                                  onHorizontalDragEnd: (_) => _clearSnapLine(),
                                  onHorizontalDragCancel: _clearSnapLine,
                                  child: Container(
                                    width: 6,
                                    height: double.infinity,
                                    alignment: Alignment.centerLeft,
                                    color: Colors.transparent,
                                    child: Container(
                                      width: _activeTool == _TimelineTool.rippleEdit ? 4 : 3,
                                      height: double.infinity,
                                      color: _activeTool == _TimelineTool.rippleEdit
                                          ? const Color(0xFFF59E0B)
                                          : Colors.white
                                              .withAlpha(isSelected ? 185 : 55),
                                    ),
                                  ),
                                ),
                              ),
                            const SizedBox(width: 2),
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
                            if (widthPx >= 24 &&
                                !isLocked &&
                                _activeTool != _TimelineTool.razor)
                              MouseRegion(
                                cursor: SystemMouseCursors.resizeLeftRight,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onHorizontalDragStart: (_) =>
                                      _trimRawEdgeSec = cap.endSec,
                                  onHorizontalDragUpdate: (d) {
                                    if (_isTrackpadPanZooming) return;
                                    _trimRawEdgeSec = ((_trimRawEdgeSec ?? cap.endSec) +
                                            (d.delta.dx / pps))
                                        .clamp(0.0, 99999.0)
                                        .toDouble();
                                    final nextEnd = _snapTime(
                                      _trimRawEdgeSec!,
                                      ignoreId: cap.id,
                                    );
                                    if (nextEnd - cap.startSec >= 0.25) {
                                      final oldEnd = cap.endSec;
                                      final delta = nextEnd - oldEnd;
                                      cap.endSec = nextEnd;
                                      if (_activeTool == _TimelineTool.rippleEdit) {
                                        widget.onRippleShift?.call(
                                          oldEnd,
                                          delta,
                                          excludeCaptionId: cap.id,
                                        );
                                      }
                                      widget.onLayerChanged();
                                    }
                                  },
                                  onHorizontalDragEnd: (_) => _clearSnapLine(),
                                  onHorizontalDragCancel: _clearSnapLine,
                                  child: Container(
                                    width: 6,
                                    height: double.infinity,
                                    alignment: Alignment.centerRight,
                                    color: Colors.transparent,
                                    child: Container(
                                      width: _activeTool == _TimelineTool.rippleEdit ? 4 : 3,
                                      height: double.infinity,
                                      color: _activeTool == _TimelineTool.rippleEdit
                                          ? const Color(0xFFF59E0B)
                                          : Colors.white
                                              .withAlpha(isSelected ? 185 : 55),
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
        cursor: _activeTool == _TimelineTool.razor
            ? SystemMouseCursors.none
            : (isLocked ? SystemMouseCursors.forbidden : SystemMouseCursors.grab),
        child: GestureDetector(
          onTapUp: (d) {
            if (_activeTool == _TimelineTool.razor && !isLocked) {
              final cutSec = _snapRazorTime(cap.startSec + (d.localPosition.dx / pps));
              widget.onRazorSplitAt?.call(
                cutSec,
                targetCaptionId: cap.id,
                cutAllTracks: HardwareKeyboard.instance.isShiftPressed,
              );
              return;
            }
            if (_activeTool == _TimelineTool.trackForward) {
              _selectAllForwardFrom(cap.startSec);
              return;
            }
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
          onHorizontalDragStart: (_) {
            _dragRawStartSec = cap.startSec;
          },
          onHorizontalDragUpdate: (d) {
            if (_isTrackpadPanZooming ||
                isLocked ||
                _activeTool == _TimelineTool.razor ||
                _activeTool == _TimelineTool.hand) return;
            final deltaSec = d.delta.dx / pps;
            if (isMultiSelected && _totalMultiSelected > 1) {
              _shiftAllMultiSelected(deltaSec);
              return;
            }
            final dur = cap.durationSec;
            _dragRawStartSec = ((_dragRawStartSec ?? cap.startSec) + deltaSec)
                .clamp(0.0, 99999.0)
                .toDouble();
            final snappedStart = _snapSpan(
              _dragRawStartSec!,
              dur,
              ignoreId: cap.id,
            );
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
                if (widthPx >= 24 &&
                    !isLocked &&
                    _activeTool != _TimelineTool.razor)
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeLeftRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: (_) =>
                          _trimRawEdgeSec = cap.startSec,
                      onHorizontalDragUpdate: (d) {
                        if (_isTrackpadPanZooming) return;
                        _trimRawEdgeSec = ((_trimRawEdgeSec ?? cap.startSec) +
                                (d.delta.dx / pps))
                            .clamp(0.0, 99999.0)
                            .toDouble();
                        final nextStart = _snapTime(
                          _trimRawEdgeSec!,
                          ignoreId: cap.id,
                        );
                        if (cap.endSec - nextStart >= 0.25) {
                          final delta = nextStart - cap.startSec;
                          if (_activeTool == _TimelineTool.rippleEdit) {
                            final oldEnd = cap.endSec;
                            cap.endSec = (cap.endSec - delta)
                                .clamp(cap.startSec + 0.25, 99999.0)
                                .toDouble();
                            widget.onRippleShift?.call(
                              oldEnd,
                              -delta,
                              excludeCaptionId: cap.id,
                            );
                          } else {
                            cap.startSec = nextStart;
                          }
                          widget.onLayerChanged();
                        }
                      },
                      onHorizontalDragEnd: (_) => _clearSnapLine(),
                      onHorizontalDragCancel: _clearSnapLine,
                      child: Container(
                        width: 6,
                        height: double.infinity,
                        alignment: Alignment.centerLeft,
                        color: Colors.transparent,
                        child: Container(
                          width: _activeTool == _TimelineTool.rippleEdit ? 4 : 3,
                          height: double.infinity,
                          color: _activeTool == _TimelineTool.rippleEdit
                              ? const Color(0xFFF59E0B)
                              : Colors.white.withAlpha(isSelected ? 185 : 55),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 2),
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
                if (widthPx >= 24 &&
                    !isLocked &&
                    _activeTool != _TimelineTool.razor)
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeLeftRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: (_) =>
                          _trimRawEdgeSec = cap.endSec,
                      onHorizontalDragUpdate: (d) {
                        if (_isTrackpadPanZooming) return;
                        _trimRawEdgeSec = ((_trimRawEdgeSec ?? cap.endSec) +
                                (d.delta.dx / pps))
                            .clamp(0.0, 99999.0)
                            .toDouble();
                        final nextEnd = _snapTime(
                          _trimRawEdgeSec!,
                          ignoreId: cap.id,
                        );
                        if (nextEnd - cap.startSec >= 0.25) {
                          final oldEnd = cap.endSec;
                          final delta = nextEnd - oldEnd;
                          cap.endSec = nextEnd;
                          if (_activeTool == _TimelineTool.rippleEdit) {
                            widget.onRippleShift?.call(
                              oldEnd,
                              delta,
                              excludeCaptionId: cap.id,
                            );
                          }
                          widget.onLayerChanged();
                        }
                      },
                      onHorizontalDragEnd: (_) => _clearSnapLine(),
                      onHorizontalDragCancel: _clearSnapLine,
                      child: Container(
                        width: 6,
                        height: double.infinity,
                        alignment: Alignment.centerRight,
                        color: Colors.transparent,
                        child: Container(
                          width: _activeTool == _TimelineTool.rippleEdit ? 4 : 3,
                          height: double.infinity,
                          color: _activeTool == _TimelineTool.rippleEdit
                              ? const Color(0xFFF59E0B)
                              : Colors.white.withAlpha(isSelected ? 185 : 55),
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

      // Compact top-pill when idle so V1 clip left/right resize handles are 100% unobstructed;
      // expands automatically to 64px wide when dragging a transition!
      final isCompactIdle = !widget.isDraggingTransition && !hasAssigned;
      final badgeWidth = widget.isDraggingTransition
          ? 64.0
          : (hasAssigned
              ? (cutDur * pps).clamp(32.0, 84.0).toDouble()
              : 16.0);
      final leftPx = (seamX - badgeWidth / 2.0)
          .clamp(0.0, math.max<double>(0.0, timelineWidth - badgeWidth))
          .toDouble();

      zones.add(
        Positioned(
          left: leftPx,
          top: isCompactIdle ? 0 : 1,
          bottom: isCompactIdle ? null : 1,
          height: isCompactIdle ? 14.0 : null,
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
    final leftPx = (clip.startSec * pps).clamp(0.0, timelineWidth).toDouble();
    final widthPx = (clip.durationSec * pps).clamp(24.0, timelineWidth).toDouble();
    final hasSpeed = (clip.speed - 1.0).abs() > 0.05;
    final isImgClip = FFmpegService.isImageFile(clip.path);
    final clipAccent = isImgClip
        ? const Color(0xFF38BDF8)
        : StudioTheme.current.accent;

    return Positioned(
      left: leftPx,
      top: 2,
      bottom: 2,
      width: widthPx,
      child: MouseRegion(
        cursor: _activeTool == _TimelineTool.razor
            ? SystemMouseCursors.none
            : (isLocked ? SystemMouseCursors.forbidden : SystemMouseCursors.grab),
        child: GestureDetector(
          onTapUp: (d) {
            if (_activeTool == _TimelineTool.razor && !isLocked) {
              final cutSec = _snapRazorTime(clip.startSec + (d.localPosition.dx / pps));
              widget.onRazorSplitAt?.call(
                cutSec,
                targetClipId: clip.id,
                cutAllTracks: HardwareKeyboard.instance.isShiftPressed,
              );
              return;
            }
            if (_activeTool == _TimelineTool.trackForward) {
              _selectAllForwardFrom(clip.startSec);
              return;
            }
            if (_activeTool == _TimelineTool.type) {
              widget.onAddTextAtTime?.call(clip.startSec + (d.localPosition.dx / pps));
              setState(() => _activeTool = _TimelineTool.select);
              return;
            }
            if (HardwareKeyboard.instance.isShiftPressed ||
                HardwareKeyboard.instance.isControlPressed) {
              setState(() {
                if (isMultiSelected) {
                  _multiSelectedClipIds.remove(clip.id);
                } else {
                  _multiSelectedClipIds.add(clip.id);
                }
              });
            } else {
              _clearMultiSelection();
              widget.onSelectClip(clip, 'video');
            }
          },
          onSecondaryTapUp: (d) =>
              _showClipContextMenu(context, d.globalPosition, clip, 'video'),
          // 2D Drag: Smooth Non-Sticky Horizontal + Intentional Vertical (V1 -> V2) + Alt+Drag Duplicate!
          onPanStart: (_) {
            _verticalDragAccum = 0.0;
            _dragRawStartSec = clip.startSec;
            if (!isLocked &&
                HardwareKeyboard.instance.isAltPressed &&
                widget.onAltDuplicateClip != null) {
              widget.onAltDuplicateClip!(clip);
            }
          },
          onPanUpdate: (d) {
            if (_isTrackpadPanZooming ||
                isLocked ||
                _activeTool == _TimelineTool.razor ||
                _activeTool == _TimelineTool.hand) return;
            if (d.delta.dx.abs() > 0.01) {
              final deltaSec = d.delta.dx / pps;
              if (isMultiSelected && _totalMultiSelected > 1) {
                _shiftAllMultiSelected(deltaSec);
              } else {
                _dragRawStartSec =
                    ((_dragRawStartSec ?? clip.startSec) + deltaSec)
                        .clamp(0.0, 99999.0)
                        .toDouble();
                clip.startSec = _snapSpan(
                  _dragRawStartSec!,
                  clip.durationSec,
                  ignoreId: clip.id,
                );
                widget.onLayerChanged();
              }
            }
            final vStep = _consumeVerticalTrackStep(d.delta);
            if (vStep < 0) {
              _clearSnapLine();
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
                  ? clipAccent.withAlpha(72)
                  : (isImgClip
                      ? const Color(0xFF0C4A6E).withAlpha(115)
                      : StudioTheme.current.bgSurface),
              borderRadius: BorderRadius.circular(5),
              border: Border(
                top: BorderSide(
                  color: isSelected ? Colors.white : clipAccent,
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
                if (widthPx >= 24 &&
                    !isLocked &&
                    _activeTool != _TimelineTool.razor)
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeLeftRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: (_) =>
                          _trimRawEdgeSec = clip.startSec,
                      onHorizontalDragUpdate: (d) {
                        if (_isTrackpadPanZooming) return;
                        _trimRawEdgeSec = ((_trimRawEdgeSec ?? clip.startSec) +
                                (d.delta.dx / pps))
                            .clamp(0.0, 99999.0)
                            .toDouble();
                        final snappedStart =
                            _snapTime(_trimRawEdgeSec!, ignoreId: clip.id);
                        final actualDelta = snappedStart - clip.startSec;
                        final nextDur = clip.durationSec - actualDelta;
                        final nextTrim = (!isImgClip && clip.sourceDurationSec < 10000.0)
                            ? (clip.trimStartSec + actualDelta)
                            : 0.0;
                        if (nextDur >= 0.4 &&
                            nextDur <= clip.sourceDurationSec &&
                            nextTrim >= -0.001 &&
                            snappedStart >= 0.0) {
                          if (_activeTool == _TimelineTool.rippleEdit) {
                            final oldEnd = clip.endSec;
                            if (!isImgClip && clip.sourceDurationSec < 10000.0) {
                              clip.trimStartSec = nextTrim
                                  .clamp(0.0, clip.sourceDurationSec)
                                  .toDouble();
                            }
                            clip.durationSec = nextDur;
                            _trimRawEdgeSec = clip.startSec;
                            widget.onRippleShift?.call(
                              oldEnd,
                              -actualDelta,
                              excludeClipId: clip.id,
                            );
                          } else {
                            clip.startSec = snappedStart;
                            if (!isImgClip && clip.sourceDurationSec < 10000.0) {
                              clip.trimStartSec = nextTrim
                                  .clamp(0.0, clip.sourceDurationSec)
                                  .toDouble();
                            }
                            clip.durationSec = nextDur;
                          }
                          widget.onLayerChanged();
                        }
                      },
                      onHorizontalDragEnd: (_) => _clearSnapLine(),
                      onHorizontalDragCancel: _clearSnapLine,
                      child: Container(
                        width: 7,
                        height: double.infinity,
                        alignment: Alignment.centerLeft,
                        color: Colors.transparent,
                        child: Container(
                          width: _activeTool == _TimelineTool.rippleEdit ? 4 : 3,
                          height: double.infinity,
                          color: _activeTool == _TimelineTool.rippleEdit
                              ? const Color(0xFFF59E0B)
                              : Colors.white.withAlpha(isSelected ? 200 : 70),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                if (isImgClip && widthPx >= 34) ...[
                  const Icon(Icons.image_rounded,
                      size: 10.5, color: Color(0xFF7DD3FC)),
                  const SizedBox(width: 3),
                ],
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
                if (widthPx >= 64)
                  Container(
                    margin: const EdgeInsets.only(right: 4),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 3.5, vertical: 0.5),
                    decoration: BoxDecoration(
                      color: EffectsStore.of(clip.id).keyframes.isNotEmpty ||
                              EffectsStore.of(clip.id).blurStrength > 0.1 ||
                              EffectsStore.of(clip.id).maskType != 'none'
                          ? const Color(0xFFFACC15).withAlpha(200)
                          : Colors.black.withAlpha(90),
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                    child: Text(
                      'fx',
                      style: TextStyle(
                        fontSize: 8,
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.bold,
                        color: EffectsStore.of(clip.id).keyframes.isNotEmpty ||
                                EffectsStore.of(clip.id).blurStrength > 0.1 ||
                                EffectsStore.of(clip.id).maskType != 'none'
                            ? Colors.black
                            : Colors.white54,
                      ),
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
                if (widthPx >= 24 &&
                    !isLocked &&
                    _activeTool != _TimelineTool.razor)
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeLeftRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: (_) =>
                          _trimRawEdgeSec = clip.endSec,
                      onHorizontalDragUpdate: (d) {
                        if (_isTrackpadPanZooming) return;
                        _trimRawEdgeSec = ((_trimRawEdgeSec ?? clip.endSec) +
                                (d.delta.dx / pps))
                            .clamp(clip.startSec + 0.4, 99999.0)
                            .toDouble();
                        final snappedEnd =
                            _snapTime(_trimRawEdgeSec!, ignoreId: clip.id);
                        final oldEnd = clip.endSec;
                        final maxDur = (!isImgClip && clip.sourceDurationSec < 10000.0)
                            ? (clip.sourceDurationSec - clip.trimStartSec)
                                .clamp(0.4, 99999.0)
                                .toDouble()
                            : clip.sourceDurationSec;
                        final nextDur = (snappedEnd - clip.startSec)
                            .clamp(0.4, maxDur)
                            .toDouble();
                        final deltaDur = nextDur - clip.durationSec;
                        clip.durationSec = nextDur;
                        if (_activeTool == _TimelineTool.rippleEdit &&
                            deltaDur.abs() > 0.0005) {
                          widget.onRippleShift?.call(
                            oldEnd,
                            deltaDur,
                            excludeClipId: clip.id,
                          );
                        }
                        widget.onLayerChanged();
                      },
                      onHorizontalDragEnd: (_) => _clearSnapLine(),
                      onHorizontalDragCancel: _clearSnapLine,
                      child: Container(
                        width: 7,
                        height: double.infinity,
                        alignment: Alignment.centerRight,
                        color: Colors.transparent,
                        child: Container(
                          width: _activeTool == _TimelineTool.rippleEdit ? 4 : 3,
                          height: double.infinity,
                          color: _activeTool == _TimelineTool.rippleEdit
                              ? const Color(0xFFF59E0B)
                              : Colors.white.withAlpha(isSelected ? 200 : 70),
                        ),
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
        cursor: _activeTool == _TimelineTool.razor
            ? SystemMouseCursors.none
            : (isLocked ? SystemMouseCursors.forbidden : SystemMouseCursors.grab),
        child: GestureDetector(
          onTapUp: (d) {
            if (_activeTool == _TimelineTool.razor && !isLocked) {
              final cutSec = _snapRazorTime(clip.startSec + (d.localPosition.dx / pps));
              widget.onRazorSplitAt?.call(
                cutSec,
                targetClipId: clip.id,
                cutAllTracks: HardwareKeyboard.instance.isShiftPressed,
              );
              return;
            }
            if (_activeTool == _TimelineTool.trackForward) {
              _selectAllForwardFrom(clip.startSec);
              return;
            }
            _clearMultiSelection();
            widget.onSelectClip(clip, 'audio');
          },
          onSecondaryTapUp: (d) =>
              _showClipContextMenu(context, d.globalPosition, clip, 'audio'),
          // 2D Drag: Smooth Non-Sticky Horizontal + Intentional Vertical (A1 -> A2)
          onPanStart: (_) {
            _verticalDragAccum = 0.0;
            _dragRawStartSec = clip.startSec;
          },
          onPanUpdate: (d) {
            if (_isTrackpadPanZooming ||
                isLocked ||
                _activeTool == _TimelineTool.razor ||
                _activeTool == _TimelineTool.hand) return;
            if (d.delta.dx.abs() > 0.01) {
              _dragRawStartSec =
                  ((_dragRawStartSec ?? clip.startSec) + (d.delta.dx / pps))
                      .clamp(0.0, 99999.0)
                      .toDouble();
              clip.startSec = _snapSpan(
                _dragRawStartSec!,
                clip.durationSec,
                ignoreId: clip.id,
              );
              widget.onLayerChanged();
            }
            final vStep = _consumeVerticalTrackStep(d.delta);
            if (vStep > 0) {
              _clearSnapLine();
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
                          color: const Color(0xFF34D399).withAlpha(145),
                          peaks: _waveformPeaksFor(clip.path),
                          sliceStartFrac: clip.sourceDurationSec > 0.2
                              ? (clip.trimStartSec / clip.sourceDurationSec)
                                  .clamp(0.0, 0.99)
                                  .toDouble()
                              : 0.0,
                          sliceEndFrac: clip.sourceDurationSec > 0.2
                              ? ((clip.trimStartSec + clip.durationSec) /
                                      clip.sourceDurationSec)
                                  .clamp(0.01, 1.0)
                                  .toDouble()
                              : 1.0,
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
        cursor: _activeTool == _TimelineTool.razor
            ? SystemMouseCursors.none
            : (isLocked ? SystemMouseCursors.forbidden : SystemMouseCursors.grab),
        child: GestureDetector(
          onTapUp: (d) {
            if (_activeTool == _TimelineTool.razor && !isLocked) {
              final cutSec = _snapRazorTime(layer.startSec + (d.localPosition.dx / pps));
              widget.onRazorSplitAt?.call(
                cutSec,
                targetLayerId: layer.id,
                cutAllTracks: HardwareKeyboard.instance.isShiftPressed,
              );
              return;
            }
            if (_activeTool == _TimelineTool.trackForward) {
              _selectAllForwardFrom(layer.startSec);
              return;
            }
            _clearMultiSelection();
            widget.onSelectLayer(layer);
          },
          onSecondaryTapUp: (d) =>
              _showLayerContextMenu(context, d.globalPosition, idx, layer),
          onPanStart: (_) {
            _verticalDragAccum = 0.0;
            _dragRawStartSec = layer.startSec;
            if (!isLocked &&
                HardwareKeyboard.instance.isAltPressed &&
                widget.onAltDuplicateLayer != null) {
              widget.onAltDuplicateLayer!(layer);
            }
          },
          onPanUpdate: (details) {
            if (_isTrackpadPanZooming ||
                isLocked ||
                _activeTool == _TimelineTool.razor ||
                _activeTool == _TimelineTool.hand) return;
            if (details.delta.dx.abs() > 0.01) {
              final deltaSec = details.delta.dx / pps;
              final duration = layer.endSec - layer.startSec;
              _dragRawStartSec =
                  ((_dragRawStartSec ?? layer.startSec) + deltaSec)
                      .clamp(0.0, 99999.0)
                      .toDouble();
              final snappedStart = _snapSpan(
                _dragRawStartSec!,
                duration,
                ignoreId: layer.id,
              );
              layer.startSec = snappedStart;
              layer.endSec = snappedStart + duration;
              widget.onLayerChanged();
            }
            final vStep = _consumeVerticalTrackStep(details.delta);
            if (vStep > 0) {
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
                          color: const Color(0xFF34D399).withAlpha(155),
                          peaks: _waveformPeaksFor(layer.content),
                          sliceStartFrac: layer.sourceDurationSec > 0.2
                              ? (layer.sourceOffsetSec / layer.sourceDurationSec)
                                  .clamp(0.0, 0.99)
                                  .toDouble()
                              : 0.0,
                          sliceEndFrac: layer.sourceDurationSec > 0.2
                              ? ((layer.sourceOffsetSec +
                                          (layer.endSec - layer.startSec)) /
                                      layer.sourceDurationSec)
                                  .clamp(0.01, 1.0)
                                  .toDouble()
                              : 1.0,
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      if (widthPx >= 24 &&
                          !isLocked &&
                          _activeTool != _TimelineTool.razor)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragStart: (_) =>
                                _trimRawEdgeSec = layer.startSec,
                            onHorizontalDragUpdate: (details) {
                              if (_isTrackpadPanZooming) return;
                              _trimRawEdgeSec = ((_trimRawEdgeSec ?? layer.startSec) +
                                      (details.delta.dx / pps))
                                  .clamp(0.0, 99999.0)
                                  .toDouble();
                              final nextStart = _snapTime(
                                _trimRawEdgeSec!,
                                ignoreId: layer.id,
                              );
                              if (layer.endSec - nextStart >= 0.4) {
                                final delta = nextStart - layer.startSec;
                                final nextOff = (layer.sourceOffsetSec + delta)
                                    .clamp(0.0, 99999.0)
                                    .toDouble();
                                if (_activeTool == _TimelineTool.rippleEdit) {
                                  final oldEnd = layer.endSec;
                                  if (layer.type == 'audio') {
                                    layer.sourceOffsetSec = nextOff;
                                  }
                                  layer.endSec = (layer.endSec - delta)
                                      .clamp(layer.startSec + 0.4, 99999.0)
                                      .toDouble();
                                  _trimRawEdgeSec = layer.startSec;
                                  widget.onRippleShift?.call(
                                    oldEnd,
                                    -delta,
                                    excludeLayerId: layer.id,
                                  );
                                } else {
                                  if (layer.type == 'audio') {
                                    layer.sourceOffsetSec = nextOff;
                                  }
                                  layer.startSec = nextStart;
                                }
                                widget.onLayerChanged();
                              }
                            },
                            onHorizontalDragEnd: (_) => _clearSnapLine(),
                            onHorizontalDragCancel: _clearSnapLine,
                            child: Container(
                              width: 7,
                              height: double.infinity,
                              alignment: Alignment.centerLeft,
                              color: Colors.transparent,
                              child: Container(
                                width: _activeTool == _TimelineTool.rippleEdit ? 4 : 3,
                                height: double.infinity,
                                color: _activeTool == _TimelineTool.rippleEdit
                                    ? const Color(0xFFF59E0B)
                                    : Colors.white
                                        .withAlpha(isSelected ? 185 : 65),
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(width: 2),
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
                      if (widthPx >= 24 &&
                          !isLocked &&
                          _activeTool != _TimelineTool.razor)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragStart: (_) =>
                                _trimRawEdgeSec = layer.endSec,
                            onHorizontalDragUpdate: (details) {
                              if (_isTrackpadPanZooming) return;
                              _trimRawEdgeSec = ((_trimRawEdgeSec ?? layer.endSec) +
                                      (details.delta.dx / pps))
                                  .clamp(0.0, 99999.0)
                                  .toDouble();
                              final nextEnd = _snapTime(
                                _trimRawEdgeSec!,
                                ignoreId: layer.id,
                              );
                              if (nextEnd - layer.startSec >= 0.4) {
                                final oldEnd = layer.endSec;
                                final delta = nextEnd - oldEnd;
                                layer.endSec = nextEnd;
                                if (_activeTool == _TimelineTool.rippleEdit) {
                                  widget.onRippleShift?.call(
                                    oldEnd,
                                    delta,
                                    excludeLayerId: layer.id,
                                  );
                                }
                                widget.onLayerChanged();
                              }
                            },
                            onHorizontalDragEnd: (_) => _clearSnapLine(),
                            onHorizontalDragCancel: _clearSnapLine,
                            child: Container(
                              width: 7,
                              height: double.infinity,
                              alignment: Alignment.centerRight,
                              color: Colors.transparent,
                              child: Container(
                                width: _activeTool == _TimelineTool.rippleEdit ? 4 : 3,
                                height: double.infinity,
                                color: _activeTool == _TimelineTool.rippleEdit
                                    ? const Color(0xFFF59E0B)
                                    : Colors.white
                                        .withAlpha(isSelected ? 185 : 65),
                              ),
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

  /// Renders a horizontal Track Lane (V2, V3, A2, A3...) containing 1 OR MANY clips side-by-side!
  Widget _buildGroupedOverlayLane(
    String tag,
    List<MapEntry<int, TimelineLayer>> laneEntries,
    double timelineWidth,
    double trackHeight,
    double pps,
  ) {
    final isLocked = _isTrackLocked(tag);
    final realEntries = laneEntries
        .where((e) =>
            e.value.type != 'empty_video' && e.value.type != 'empty_audio')
        .toList();

    if (realEntries.isEmpty && laneEntries.isNotEmpty) {
      final first = laneEntries.first;
      return _buildEmptyPlaceholderLane(
          first.key, first.value, timelineWidth, trackHeight);
    }

    return Container(
      height: trackHeight,
      width: timelineWidth,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Colors.white.withAlpha(8))),
      ),
      child: Stack(
        children: [
          for (final entry in realEntries)
            _buildOverlayLaneItem(
              tag,
              entry.key,
              entry.value,
              timelineWidth,
              pps,
              isLocked,
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyPlaceholderLane(
    int idx,
    TimelineLayer layer,
    double timelineWidth,
    double trackHeight,
  ) {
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

  Widget _buildOverlayLaneItem(
    String tag,
    int idx,
    TimelineLayer layer,
    double timelineWidth,
    double pps,
    bool isLocked,
  ) {
    final isMultiSelected = _multiSelectedLayerIds.contains(layer.id);
    final isSelected = layer.id == widget.selectedLayerId || isMultiSelected;
    final leftPx = (layer.startSec * pps).clamp(0.0, timelineWidth).toDouble();
    final widthPx =
        (((layer.endSec - layer.startSec).clamp(0.5, 99999.0)) * pps).toDouble();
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

    return Positioned(
      key: GlobalObjectKey(layer.id),
      left: leftPx,
      top: 2,
      bottom: 2,
      width: widthPx.clamp(22.0, timelineWidth).toDouble(),
      child: MouseRegion(
        cursor: _activeTool == _TimelineTool.razor
            ? SystemMouseCursors.none
            : (isLocked ? SystemMouseCursors.forbidden : SystemMouseCursors.grab),
        child: GestureDetector(
          onTapUp: (d) {
            if (_activeTool == _TimelineTool.razor && !isLocked) {
              final cutSec = _snapRazorTime(layer.startSec + (d.localPosition.dx / pps));
              widget.onRazorSplitAt?.call(
                cutSec,
                targetLayerId: layer.id,
                cutAllTracks: HardwareKeyboard.instance.isShiftPressed,
              );
              return;
            }
            if (_activeTool == _TimelineTool.trackForward) {
              _selectAllForwardFrom(layer.startSec);
              return;
            }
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
          // 2D Drag: Smooth Non-Sticky Horizontal + Intentional Vertical (V1 <-> V2 <-> V3) + Alt+Drag Duplicate!
          onPanStart: (_) {
            _verticalDragAccum = 0.0;
            _dragRawStartSec = layer.startSec;
            if (!isLocked &&
                HardwareKeyboard.instance.isAltPressed &&
                widget.onAltDuplicateLayer != null) {
              widget.onAltDuplicateLayer!(layer);
            }
          },
          onPanUpdate: (details) {
            if (_isTrackpadPanZooming ||
                isLocked ||
                _activeTool == _TimelineTool.razor ||
                _activeTool == _TimelineTool.hand) return;
            if (details.delta.dx.abs() > 0.01) {
              final deltaSec = details.delta.dx / pps;
              if (isMultiSelected && _totalMultiSelected > 1) {
                _shiftAllMultiSelected(deltaSec);
              } else {
                final duration = layer.endSec - layer.startSec;
                _dragRawStartSec =
                    ((_dragRawStartSec ?? layer.startSec) + deltaSec)
                        .clamp(0.0, 99999.0)
                        .toDouble();
                final snappedStart = _snapSpan(
                  _dragRawStartSec!,
                  duration,
                  ignoreId: layer.id,
                );
                final actualDelta = snappedStart - layer.startSec;
                if (isNest) {
                  layer.shiftTiming(actualDelta);
                } else {
                  layer.startSec = snappedStart;
                  layer.endSec = snappedStart + duration;
                }
                widget.onLayerChanged();
              }
            }
            final vStep = _consumeVerticalTrackStep(details.delta);
            if (vStep != 0) {
              _moveLayerVertical(idx, vStep);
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
                    color: isSelected ? Colors.white : baseColor.withAlpha(80),
                    width: isSelected ? 1.2 : 0.7,
                  ),
                  right: BorderSide(
                    color: isSelected ? Colors.white : baseColor.withAlpha(80),
                    width: isSelected ? 1.2 : 0.7,
                  ),
                  bottom: BorderSide(
                    color: isSelected ? Colors.white : baseColor.withAlpha(80),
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
                          color: const Color(0xFF34D399).withAlpha(155),
                          peaks: _waveformPeaksFor(layer.content),
                          sliceStartFrac: layer.sourceDurationSec > 0.2
                              ? (layer.sourceOffsetSec / layer.sourceDurationSec)
                                  .clamp(0.0, 0.99)
                                  .toDouble()
                              : 0.0,
                          sliceEndFrac: layer.sourceDurationSec > 0.2
                              ? ((layer.sourceOffsetSec +
                                          (layer.endSec - layer.startSec)) /
                                      layer.sourceDurationSec)
                                  .clamp(0.01, 1.0)
                                  .toDouble()
                              : 1.0,
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      if (widthPx >= 24 &&
                          !isLocked &&
                          _activeTool != _TimelineTool.razor)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragStart: (_) =>
                                _trimRawEdgeSec = layer.startSec,
                            onHorizontalDragUpdate: (details) {
                              if (_isTrackpadPanZooming) return;
                              _trimRawEdgeSec = ((_trimRawEdgeSec ?? layer.startSec) +
                                      (details.delta.dx / pps))
                                  .clamp(0.0, 99999.0)
                                  .toDouble();
                              final nextStart = _snapTime(
                                _trimRawEdgeSec!,
                                ignoreId: layer.id,
                              );
                              if (layer.endSec - nextStart >= 0.4) {
                                final delta = nextStart - layer.startSec;
                                final nextOff = (layer.sourceOffsetSec + delta)
                                    .clamp(0.0, 99999.0)
                                    .toDouble();
                                if (_activeTool == _TimelineTool.rippleEdit) {
                                  final oldEnd = layer.endSec;
                                  if (layer.type == 'audio') {
                                    layer.sourceOffsetSec = nextOff;
                                  }
                                  layer.endSec = (layer.endSec - delta)
                                      .clamp(layer.startSec + 0.4, 99999.0)
                                      .toDouble();
                                  _trimRawEdgeSec = layer.startSec;
                                  widget.onRippleShift?.call(
                                    oldEnd,
                                    -delta,
                                    excludeLayerId: layer.id,
                                  );
                                } else {
                                  if (layer.type == 'audio') {
                                    layer.sourceOffsetSec = nextOff;
                                  }
                                  layer.startSec = nextStart;
                                }
                                widget.onLayerChanged();
                              }
                            },
                            onHorizontalDragEnd: (_) => _clearSnapLine(),
                            onHorizontalDragCancel: _clearSnapLine,
                            child: Container(
                              width: 7,
                              height: double.infinity,
                              alignment: Alignment.centerLeft,
                              color: Colors.transparent,
                              child: Container(
                                width: _activeTool == _TimelineTool.rippleEdit ? 4 : 3,
                                height: double.infinity,
                                color: _activeTool == _TimelineTool.rippleEdit
                                    ? const Color(0xFFF59E0B)
                                    : Colors.white
                                        .withAlpha(isSelected ? 190 : 65),
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(width: 2),
                      if (isNest) ...[
                        const Icon(Icons.folder_copy_rounded,
                            size: 11, color: Colors.white),
                        const SizedBox(width: 4),
                      ] else if (layer.type == 'image' && widthPx >= 34) ...[
                        const Icon(Icons.image_rounded,
                            size: 10.5, color: Color(0xFF67E8F9)),
                        const SizedBox(width: 3),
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
                            fontWeight:
                                isNest ? FontWeight.bold : FontWeight.w500,
                            color: layer.isVisible
                                ? Colors.white
                                : Colors.white38,
                          ),
                        ),
                      ),
                      if (widthPx >= 24 &&
                          !isLocked &&
                          _activeTool != _TimelineTool.razor)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragStart: (_) =>
                                _trimRawEdgeSec = layer.endSec,
                            onHorizontalDragUpdate: (details) {
                              if (_isTrackpadPanZooming) return;
                              _trimRawEdgeSec = ((_trimRawEdgeSec ?? layer.endSec) +
                                      (details.delta.dx / pps))
                                  .clamp(0.0, 99999.0)
                                  .toDouble();
                              final nextEnd = _snapTime(
                                _trimRawEdgeSec!,
                                ignoreId: layer.id,
                              );
                              if (nextEnd - layer.startSec >= 0.4) {
                                final oldEnd = layer.endSec;
                                final delta = nextEnd - oldEnd;
                                layer.endSec = nextEnd;
                                if (_activeTool == _TimelineTool.rippleEdit) {
                                  widget.onRippleShift?.call(
                                    oldEnd,
                                    delta,
                                    excludeLayerId: layer.id,
                                  );
                                }
                                widget.onLayerChanged();
                              }
                            },
                            onHorizontalDragEnd: (_) => _clearSnapLine(),
                            onHorizontalDragCancel: _clearSnapLine,
                            child: Container(
                              width: 7,
                              height: double.infinity,
                              alignment: Alignment.centerRight,
                              color: Colors.transparent,
                              child: Container(
                                width: _activeTool == _TimelineTool.rippleEdit ? 4 : 3,
                                height: double.infinity,
                                color: _activeTool == _TimelineTool.rippleEdit
                                    ? const Color(0xFFF59E0B)
                                    : Colors.white
                                        .withAlpha(isSelected ? 190 : 65),
                              ),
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
    );
  }
}

class _TimeRulerPainter extends CustomPainter {
  final double pixelsPerSecond;
  final double totalSeconds;
  final double fps;
  final List<({double start, double end})> clipSpans;

  _TimeRulerPainter({
    required this.pixelsPerSecond,
    required this.totalSeconds,
    this.fps = 30.0,
    this.clipSpans = const [],
  });

  int _chooseStep() {
    if (pixelsPerSecond >= 65) return 1;
    if (pixelsPerSecond >= 18) return 5;
    if (pixelsPerSecond >= 8) return 10;
    if (pixelsPerSecond >= 3) return 30;
    if (pixelsPerSecond >= 1.2) return 60;
    return 120;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final majorPaint = Paint()
      ..color = Colors.white54
      ..strokeWidth = 1.0;
    final minorPaint = Paint()
      ..color = Colors.white24
      ..strokeWidth = 0.8;

    final step = _chooseStep();
    final minorStep = math.max(1, step ~/ 5);
    final showFullSmpte = (step * pixelsPerSecond) >= 72.0;

    for (int sec = 0; sec <= totalSeconds.ceil(); sec += minorStep) {
      final x = sec * pixelsPerSecond;
      if (x > size.width) break;

      final isMajor = sec % step == 0;
      canvas.drawLine(
        Offset(x, isMajor ? size.height - 9 : size.height - 5),
        Offset(x, size.height - 2),
        isMajor ? majorPaint : minorPaint,
      );

      if (isMajor) {
        final hrs = (sec ~/ 3600).toString().padLeft(2, '0');
        final mins = ((sec % 3600) ~/ 60).toString().padLeft(2, '0');
        final secs = (sec % 60).toString().padLeft(2, '0');
        final label = showFullSmpte ? '$hrs:$mins:$secs:00' : '$mins:$secs';
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: const TextStyle(
              color: Colors.white60,
              fontSize: 8.8,
              fontFamily: 'Consolas',
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 3, 2));
      }
    }

    // Premiere Pro Yellow Render Status Bar along bottom edge of ruler covering active clips!
    if (clipSpans.isNotEmpty) {
      final renderPaint = Paint()
        ..color = const Color(0xFFEAB308)
        ..strokeWidth = 2.2;
      for (final sp in clipSpans) {
        final x1 = (sp.start * pixelsPerSecond).clamp(0.0, size.width).toDouble();
        final x2 = (sp.end * pixelsPerSecond).clamp(x1, size.width).toDouble();
        if (x2 - x1 >= 2.0) {
          canvas.drawLine(
            Offset(x1, size.height - 1.1),
            Offset(x2, size.height - 1.1),
            renderPaint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TimeRulerPainter oldDelegate) {
    return oldDelegate.pixelsPerSecond != pixelsPerSecond ||
        oldDelegate.totalSeconds != totalSeconds ||
        oldDelegate.fps != fps ||
        oldDelegate.clipSpans.length != clipSpans.length;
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
  final List<double>? peaks;
  final double sliceStartFrac;
  final double sliceEndFrac;

  _WaveformPainter({
    required this.seed,
    required this.color,
    this.peaks,
    this.sliceStartFrac = 0.0,
    this.sliceEndFrac = 1.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height * 0.54;
    final maxAmp = size.height * 0.42;

    final centerLinePaint = Paint()
      ..color = color.withAlpha(55)
      ..strokeWidth = 0.7;
    canvas.drawLine(
      Offset(2, midY),
      Offset(math.max(2.0, size.width - 2), midY),
      centerLinePaint,
    );

    final realPeaks = peaks;
    if (realPeaks != null && realPeaks.isNotEmpty) {
      final paint = Paint()
        ..color = color
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round;

      const barGap = 2.4;
      final usableW = math.max(4.0, size.width - 4.0);
      final count = math.max(1, (usableW / barGap).floor());
      final totalLen = realPeaks.length;
      final startIdx = (sliceStartFrac * totalLen).clamp(0.0, totalLen - 1.0);
      final endIdx =
          (sliceEndFrac * totalLen).clamp(startIdx + 1.0, totalLen.toDouble());
      final span = endIdx - startIdx;

      for (int i = 0; i < count; i++) {
        final x = 2.0 + i * barGap;
        final p0 = (startIdx + (i / count) * span).floor().clamp(0, totalLen - 1);
        final p1 = (startIdx + ((i + 1) / count) * span)
            .ceil()
            .clamp(p0 + 1, totalLen);
        double peak = 0.0;
        for (int k = p0; k < p1; k++) {
          if (realPeaks[k] > peak) peak = realPeaks[k];
        }
        final amp = (peak * maxAmp).clamp(1.2, maxAmp).toDouble();
        canvas.drawLine(Offset(x, midY - amp), Offset(x, midY + amp), paint);
      }
      return;
    }

    final paint = Paint()
      ..color = color.withAlpha(65)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    final rng = math.Random(seed);
    for (double x = 4; x < size.width - 4; x += 4.5) {
      final amp = (0.14 + rng.nextDouble() * 0.45) * maxAmp;
      canvas.drawLine(Offset(x, midY - amp), Offset(x, midY + amp), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) =>
      oldDelegate.seed != seed ||
      oldDelegate.color != color ||
      oldDelegate.peaks != peaks ||
      oldDelegate.sliceStartFrac != sliceStartFrac ||
      oldDelegate.sliceEndFrac != sliceEndFrac;
}

/// Custom Premiere Pro-Style Razor Blade Vector Cursor Painter!
class _RazorCursorPainter extends CustomPainter {
  final bool allTracks;

  _RazorCursorPainter({this.allTracks = false});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width * 0.5, size.height * 0.5);
    canvas.rotate(-math.pi / 4);

    final bladeRect = Rect.fromCenter(center: Offset.zero, width: 16, height: 9);
    final fill = Paint()
      ..color = allTracks ? const Color(0xFFFACC15) : const Color(0xFFF8FAFC)
      ..style = PaintingStyle.fill;
    final border = Paint()
      ..color = const Color(0xFF0F172A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;

    canvas.drawRRect(
      RRect.fromRectAndRadius(bladeRect, const Radius.circular(1.5)),
      fill,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(bladeRect, const Radius.circular(1.5)),
      border,
    );

    final slotPaint = Paint()
      ..color = allTracks ? const Color(0xFF0F172A) : const Color(0xFF2563EB)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(-4.5, 0), const Offset(4.5, 0), slotPaint);
    canvas.drawCircle(const Offset(0, 0), 1.6, Paint()..color = const Color(0xFF0F172A));

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RazorCursorPainter oldDelegate) =>
      oldDelegate.allTracks != allTracks;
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
