import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/editor_models.dart';
import '../services/ffmpeg_service.dart';
import 'color_picker_dialog.dart';
import 'properties_panel.dart';


/// Controller bridging global editable ShortcutHandler commands to TimelinePanel state.
class TimelineController {
  Object? _owner;
  void Function(String toolId)? _setTool;
  VoidCallback? _toggleSnap;
  VoidCallback? _fitToScreen;
  VoidCallback? _toggleSelectAll;
  bool Function()? _triggerRippleDelete;
  bool Function()? _deleteMultiSelectedIfAny;
  List<String> Function()? _getSelectedClipIds;
  List<String> Function()? _getSelectedLayerIds;
  VoidCallback? _clearMultiSelection;
  VoidCallback? _setInPoint;
  VoidCallback? _setOutPoint;
  VoidCallback? _clearInOut;
  double? Function()? _getInPointSec;
  double? Function()? _getOutPointSec;

  void setTool(String toolId) => _setTool?.call(toolId);
  void toggleSnap() => _toggleSnap?.call();
  void fitToScreen() => _fitToScreen?.call();
  void toggleSelectAll() => _toggleSelectAll?.call();
  bool triggerRippleDelete() => _triggerRippleDelete?.call() ?? false;
  bool deleteMultiSelectedIfAny() => _deleteMultiSelectedIfAny?.call() ?? false;
  List<String> get selectedClipIds => _getSelectedClipIds?.call() ?? const [];
  List<String> get selectedLayerIds => _getSelectedLayerIds?.call() ?? const [];
  void clearMultiSelection() => _clearMultiSelection?.call();
  void setInPoint() => _setInPoint?.call();
  void setOutPoint() => _setOutPoint?.call();
  void clearInOut() => _clearInOut?.call();
  double? get inPointSec => _getInPointSec?.call();
  double? get outPointSec => _getOutPointSec?.call();

  void _attach({
    required Object owner,
    required void Function(String toolId) setTool,
    required VoidCallback toggleSnap,
    required VoidCallback fitToScreen,
    required VoidCallback toggleSelectAll,
    required bool Function() triggerRippleDelete,
    required bool Function() deleteMultiSelectedIfAny,
    required List<String> Function() getSelectedClipIds,
    required List<String> Function() getSelectedLayerIds,
    required VoidCallback clearMultiSelection,
    VoidCallback? setInPoint,
    VoidCallback? setOutPoint,
    VoidCallback? clearInOut,
    double? Function()? getInPointSec,
    double? Function()? getOutPointSec,
  }) {
    _owner = owner;
    _setTool = setTool;
    _toggleSnap = toggleSnap;
    _fitToScreen = fitToScreen;
    _toggleSelectAll = toggleSelectAll;
    _triggerRippleDelete = triggerRippleDelete;
    _deleteMultiSelectedIfAny = deleteMultiSelectedIfAny;
    _getSelectedClipIds = getSelectedClipIds;
    _getSelectedLayerIds = getSelectedLayerIds;
    _clearMultiSelection = clearMultiSelection;
    _setInPoint = setInPoint;
    _setOutPoint = setOutPoint;
    _clearInOut = clearInOut;
    _getInPointSec = getInPointSec;
    _getOutPointSec = getOutPointSec;
  }

  void _detach(Object owner) {
    if (!identical(_owner, owner)) return;
    _owner = null;
    _setTool = null;
    _toggleSnap = null;
    _fitToScreen = null;
    _toggleSelectAll = null;
    _triggerRippleDelete = null;
    _deleteMultiSelectedIfAny = null;
    _getSelectedClipIds = null;
    _getSelectedLayerIds = null;
    _clearMultiSelection = null;
    _setInPoint = null;
    _setOutPoint = null;
    _clearInOut = null;
    _getInPointSec = null;
    _getOutPointSec = null;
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
  final String? sequenceId;
  final int projectResetToken;
  final Duration currentPos;
  final ValueListenable<Duration>? playheadPosListenable;
  final Duration totalDur;
  final double totalSec;
  final bool isPlaying;
  final bool isProcessing;
  final double pixelsPerSecond;
  final String selectedTransition;
  final Map<String, String> cutTransitionsByClipId;
  final Map<String, double> cutDurationsByClipId;
  final String? selectedCutClipId;
  final bool isDraggingTransition;
  final void Function(String leftClipId, String transitionId)?
      onDropCutTransition;
  final void Function(String leftClipId)? onSelectCutTransition;
  final void Function(String leftClipId)? onRemoveCutTransition;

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
  final void Function(double sec, bool wasPlaying) onSeekEnd;
  final void Function(VideoClipItem clip, String target) onSelectClip;
  final void Function(VideoClipItem clip) onToggleClipLink;
  final void Function(int layerIdx)? onLinkAudioLayerToClip;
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
  final VoidCallback? onProjectTemplates;
  final VoidCallback? onAutoDubbing;
  final VoidCallback? onRetentionAudit;
  final void Function(bool val) onToggleAutoDucking;
  final void Function(double timeSec)? onAddMarker;
  final void Function(TimelineMarker marker)? onEditMarker;
  final void Function(TimelineMarker marker)? onDeleteMarker;
  final void Function(List<String> preselectedLayerIds)? onNestLayers;
  final void Function(List<String> clipIds, List<String> layerIds)?
      onCreateClippingMask;
  final void Function(String targetOrMaskId)? onReleaseClippingMask;
  final VoidCallback? onOpenMultiCam;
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
  final VoidCallback? onInteractionStart;
  final VoidCallback? onInteractionEnd;
  final void Function(double? inSec, double? outSec)? onInOutChanged;
  final Map<String, LayerStyle> layerStyles;
  final void Function(void Function() mutate)? onBatchTimelineEdit;
  final void Function(TimelineLayer layer)? onLayerAudioChanged;
  final void Function(VideoClipItem clip, double volume)? onClipVolumeChanged;
  final ImageProvider? Function(VideoClipItem clip, double timeSec)?
      onGetClipThumbnail;
  final Map<String, String> trackLabels;
  final void Function(String trackId, String newLabel)?
      onTrackRenamed;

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
    this.sequenceId,
    this.projectResetToken = 0,
    required this.currentPos,
    this.playheadPosListenable,
    required this.totalDur,
    required this.totalSec,
    required this.isPlaying,
    required this.isProcessing,
    required this.pixelsPerSecond,
    required this.selectedTransition,
    this.cutTransitionsByClipId = const {},
    this.cutDurationsByClipId = const {},
    this.selectedCutClipId,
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
    required this.onSeekEnd,
    required this.onSelectClip,
    required this.onToggleClipLink,
    this.onLinkAudioLayerToClip,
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
    this.onProjectTemplates,
    this.onAutoDubbing,
    this.onRetentionAudit,
    required this.onToggleAutoDucking,
    this.onAddMarker,
    this.onEditMarker,
    this.onDeleteMarker,
    this.onNestLayers,
    this.onCreateClippingMask,
    this.onReleaseClippingMask,
    this.onOpenMultiCam,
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
    this.onInteractionStart,
    this.onInteractionEnd,
    this.onInOutChanged,
    this.layerStyles = const {},
    this.onBatchTimelineEdit,
    this.onLayerAudioChanged,
    this.onClipVolumeChanged,
    this.onGetClipThumbnail,
    this.trackLabels = const {},
    this.onTrackRenamed,
  });

  @override
  State<TimelinePanel> createState() => _TimelinePanelState();
}

class _TimelinePanelState extends State<TimelinePanel> {
  static const double _minPps = 0.5;
  static const double _maxPps = 150.0;
  static const double _minTrackHeight = 22.0;
  static const double _maxTrackHeight = 68.0;
  static const double _trackHeaderWidth = 104.0;
  static const double _rulerHeight = 24.0;

  final ScrollController _horizontalCtrl = ScrollController();
  final ScrollController _verticalCtrl = ScrollController();

  bool _snapEnabled = true;
  bool _autoAvoidV1Overlap = true;
  bool _followPlayhead = true;
  bool _isResourceHovering = false;
  double _trackHeight = 26.0;
  double? _activeSnapLineX;
  double _lastViewportWidth = 1000.0;
  double _hScrollRatio = 0.0;
  double _hThumbRatio = 1.0;
  double _cullAnchorScrollX = 0.0;

  // 60fps zero-rebuild ValueNotifiers (Playhead, Razor Cursor, Bottom Scrollbar, Scroll Offset)
  late final ValueNotifier<double> _playheadSecNotifier =
      ValueNotifier<double>(widget.currentPos.inMilliseconds / 1000.0);
  final ValueNotifier<({Offset pos, double sec})?> _razorHoverNotifier =
      ValueNotifier(null);
  final ValueNotifier<({double ratio, double thumb})> _scrollbarNotifier =
      ValueNotifier((ratio: 0.0, thumb: 1.0));
  final ValueNotifier<double> _scrollOffsetNotifier = ValueNotifier(0.0);
  final ValueNotifier<bool> _isRazorOverTracksNotifier = ValueNotifier(false);

  // Accumulated vertical drag delta for smooth track-to-track switching
  double _verticalDragAccum = 0.0;

  // Premiere-style deferred vertical track drag (clip follows the mouse like butter,
  // the actual track change is committed ONCE on mouse release so the drag is never lost!)
  String? _vDragItemId;
  double _vDragTotalDy = 0.0;
  int _vDragSteps = 0;
  int _vDragMinSteps = 0;
  int _vDragMaxSteps = 0;
  DateTime _lastParentDragNotify = DateTime.fromMillisecondsSinceEpoch(0);

  // Unsnapped raw pointer accumulators so magnetic snap NEVER traps/glues clips!
  double? _dragRawStartSec;
  double? _trimRawEdgeSec;

  // Drift-free Ripple Edit left-edge accumulators (fixes caption runaway collapse & clip snap-trap!)
  double _rippleInitEndSec = 0.0;
  double _rippleInitSourceOffset = 0.0;
  double _rippleRawDeltaSec = 0.0;
  double _rippleAppliedDeltaSec = 0.0;

  // Smooth 60fps Playhead Scrubbing state
  double? _scrubSec;
  bool _wasPlayingBeforeScrub = false;

  // Track whether playback was active before a seek operation
  bool _wasPlayingBeforeSeek = false;

  /// Records whether playback was active before seeking, invokes the seek callback,
  /// and will resume playback from the new position after the seek completes if playback
  /// was active before the seek.
  void _seekWithPlaybackState(double sec) {
    final wasPlaying = widget.isPlaying;
    _wasPlayingBeforeSeek = wasPlaying;
    widget.onSeek(sec);
  }

  void _onSeekEnd(double sec) {
    widget.onSeekEnd(sec, _wasPlayingBeforeSeek);
  }

  // Hand Tool + Cursor-Anchored Zoom + Drag/Trim HUD + Overlap Warning
  bool _isHandPanning = false;
  double? _lastPointerViewportX;
  String? _activeInteractingItemId;
  double _dragInitStartSec = 0.0;
  ({double xPx, double yPx, String text, bool isWarning})? _dragHud;
  ({double startSec, double endSec})? _overlapWarningSpan;
  String? _draggingVolumeClipId;
  String? _draggingVolumeLayerId;

  // In / Out Work Area Range (Premiere Pro / DaVinci Resolve I & O)
  double? _inPointSec;
  double? _outPointSec;

  // Live Stereo Meter Peak Hold
  double _peakHoldLeft = 0.0;
  double _peakHoldRight = 0.0;

  final Set<String> _lockedTracks = {};
  final Set<String> _mutedAudioTracks = {};
  String? _soloAudioTrack;
  final Map<String, bool> _preMuteLayerVisibility = {};
  final Map<String, bool> _preMuteClipMuted = {};

  // Premiere Pro Active Tool + Resizable 1-Col / 2-Col Tool Dock
  _TimelineTool _activeTool = _TimelineTool.select;
  double _toolDockWidth = 60.0; // < 46px = 1-column vertical strip, >= 46px = 2-column grid
  bool _isResizingToolDock = false;

  // Tracks in-flight real FFmpeg audio waveform extractions + retry cap
  final Set<String> _waveformRequestedPaths = {};
  final Map<String, int> _waveformAttempts = {};

  double get _captionTrackHeight => (_trackHeight - 2.0).clamp(20.0, 64.0);

  double _pinchStartPps = 24.0;
  double _pinchAnchorSec = 0.0;
  double _pinchAnchorViewportX = 0.0;
  bool _isTrackpadPanZooming = false;

  Offset? _marqueeStart;
  Offset? _marqueeCurrent;
  final Set<String> _multiSelectedCaptionIds = {};
  final Set<String> _multiSelectedExtraCaptionIds = {};
  final Set<String> _multiSelectedClipIds = {};
  final Set<String> _multiSelectedLayerIds = {};

  int get _totalMultiSelected =>
      _multiSelectedCaptionIds.length +
      _multiSelectedExtraCaptionIds.length +
      _multiSelectedClipIds.length +
      _multiSelectedLayerIds.length;

  void _attachController(TimelineController? ctrl) {
    ctrl?._attach(
      owner: this,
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
      setInPoint: _setInPointAtPlayhead,
      setOutPoint: _setOutPointAtPlayhead,
      clearInOut: _clearInOutPoints,
      getInPointSec: () => _inPointSec,
      getOutPointSec: () => _outPointSec,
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
      _isHandPanning = false;
      if (next != _TimelineTool.razor) {
        _razorHoverNotifier.value = null;
        _isRazorOverTracksNotifier.value = false;
      }
    });
  }

  double _safeClipSpeed(VideoClipItem clip) =>
      clip.speed > 0.05 ? clip.speed : 1.0;

  String _trackTagForLayer(TimelineLayer l) {
    if (l.type == 'audio' && l.position == 'a1') return 'A1';
    if (l.type == 'audio' || l.type == 'empty_audio') {
      return 'A${l.trackLane + 2}';
    }
    return 'V${l.trackLane + 2}';
  }

  bool _isClipLockedForEdit(VideoClipItem c) =>
      _isTrackLocked('V1') ||
      (c.hasAudio && c.isAudioLinked && _isTrackLocked('A1'));

  bool _isVisibleInViewport(
    double startSec,
    double endSec,
    double pps, {
    String? itemId,
  }) {
    if (itemId != null && itemId == _activeInteractingItemId) return true;
    final scrollX = _horizontalCtrl.hasClients
        ? _horizontalCtrl.offset
        : _scrollOffsetNotifier.value;
    final viewW = _lastViewportWidth;
    final leftPx = startSec * pps;
    final rightPx = math.max(endSec * pps, leftPx + 48.0);
    return rightPx >= (scrollX - 320.0) && leftPx <= (scrollX + viewW + 320.0);
  }

  ({double startSec, double endSec})? _detectV1Overlap(VideoClipItem dragged) {
    for (final other in widget.clips) {
      if (other.id == dragged.id) continue;
      final s = math.max(dragged.startSec, other.startSec);
      final e = math.min(dragged.endSec, other.endSec);
      if (e - s > 0.04) {
        return (startSec: s, endSec: e);
      }
    }
    return null;
  }

  /// Premiere Pro Clean Drop: if a dragged V1 clip overlaps another clip on release,
  /// snaps it cleanly to the nearest non-overlapping edge (non-destructive, zero playback glitches!)
  void _resolveV1OverlapOnDrop(VideoClipItem dragged) {
    if (!_autoAvoidV1Overlap) return;
    if (_detectV1Overlap(dragged) == null) return;
    final dur = dragged.durationSec;
    final others = widget.clips.where((c) => c.id != dragged.id).toList()
      ..sort((a, b) => a.startSec.compareTo(b.startSec));
    if (others.isEmpty) return;

    bool fitsAt(double candidateStart) {
      if (candidateStart < 0.0) return false;
      final candEnd = candidateStart + dur;
      for (final o in others) {
        if (math.min(candEnd, o.endSec) - math.max(candidateStart, o.startSec) >
            0.03) {
          return false;
        }
      }
      return true;
    }

    final candidates = <double>[0.0];
    for (final o in others) {
      candidates.add(o.endSec);
      if (o.startSec - dur >= 0.0) {
        candidates.add(o.startSec - dur);
      }
    }

    double? best;
    double bestDist = double.infinity;
    for (final cand in candidates) {
      if (!fitsAt(cand)) continue;
      final d = (cand - dragged.startSec).abs();
      if (d < bestDist) {
        bestDist = d;
        best = cand;
      }
    }
    best ??= others.last.endSec;
    dragged.startSec = best.clamp(0.0, 99999.0).toDouble();
    widget.onLayerChanged();
  }

  void _setInPointAtPlayhead() {
    if (!mounted) return;
    final sec = _playheadSecNotifier.value.clamp(0.0, 359999.0).toDouble();
    setState(() {
      _inPointSec = sec;
      if (_outPointSec != null && _outPointSec! < sec) {
        _outPointSec = null;
      }
    });
    widget.onInOutChanged?.call(_inPointSec, _outPointSec);
  }

  void _setOutPointAtPlayhead() {
    if (!mounted) return;
    final sec = _playheadSecNotifier.value.clamp(0.0, 359999.0).toDouble();
    setState(() {
      _outPointSec = sec;
      if (_inPointSec != null && _inPointSec! > sec) {
        _inPointSec = null;
      }
    });
    widget.onInOutChanged?.call(_inPointSec, _outPointSec);
  }

  void _clearInOutPoints() {
    if (!mounted) return;
    if (_inPointSec == null && _outPointSec == null) return;
    setState(() {
      _inPointSec = null;
      _outPointSec = null;
    });
    widget.onInOutChanged?.call(null, null);
  }

  bool _nudgeSelectedByFrames(int frames) {
    if (widget.isProcessing) return false;
    final fps = widget.fps > 1.0 ? widget.fps : 30.0;
    final deltaSec = frames / fps;

    if (_totalMultiSelected > 0) {
      widget.onInteractionStart?.call();
      _shiftAllMultiSelected(deltaSec);
      widget.onInteractionEnd?.call();
      return true;
    }
    if (widget.selectedClipId != null) {
      for (final c in widget.clips) {
        if (c.id == widget.selectedClipId && !_isClipLockedForEdit(c)) {
          widget.onInteractionStart?.call();
          c.startSec = (c.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
          widget.onLayerChanged();
          widget.onInteractionEnd?.call();
          return true;
        }
      }
    }
    if (widget.selectedLayerId != null) {
      for (final l in widget.layers) {
        if (l.id == widget.selectedLayerId &&
            !_isTrackLocked(_trackTagForLayer(l))) {
          widget.onInteractionStart?.call();
          if (l.type == 'nest') {
            l.shiftTiming(deltaSec);
          } else {
            final dur = l.endSec - l.startSec;
            final ns = (l.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
            l.startSec = ns;
            l.endSec = ns + dur;
          }
          widget.onLayerChanged();
          widget.onInteractionEnd?.call();
          return true;
        }
      }
    }
    if (widget.selectedCaptionId != null) {
      if (!_isTrackLocked('C1')) {
        for (final cap in widget.captions) {
          if (cap.id == widget.selectedCaptionId) {
            widget.onInteractionStart?.call();
            final dur = cap.durationSec;
            final ns = (cap.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
            cap.startSec = ns;
            cap.endSec = ns + dur;
            widget.onLayerChanged();
            widget.onInteractionEnd?.call();
            return true;
          }
        }
      }
      for (final t in widget.extraCaptionTracks) {
        if (_isTrackLocked(t.id)) continue;
        for (final cap in t.captions) {
          if (cap.id == widget.selectedCaptionId) {
            widget.onInteractionStart?.call();
            final dur = cap.durationSec;
            final ns = (cap.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
            cap.startSec = ns;
            cap.endSec = ns + dur;
            widget.onLayerChanged();
            widget.onInteractionEnd?.call();
            return true;
          }
        }
      }
    }
    return false;
  }

  /// Drift-free & snap-safe Left-Edge Ripple Edit for V1 Video Clips
  void _applyVideoClipLeftRipple({
    required VideoClipItem clip,
    required double dx,
    required double pps,
    required bool isImgClip,
  }) {
    final sp = _safeClipSpeed(clip);
    final isRealVideo = !isImgClip && clip.sourceDurationSec < 10000.0;
    _rippleRawDeltaSec += dx / pps;

    final initDur = _rippleInitEndSec - clip.startSec;
    final minDelta = isRealVideo
        ? -(_rippleInitSourceOffset / sp)
        : -99999.0;
    final maxDelta = math.max(minDelta, initDur - 0.4);
    final clampedRaw = _rippleRawDeltaSec.clamp(minDelta, maxDelta).toDouble();

    final targetEnd = _rippleInitEndSec - clampedRaw;
    final snappedEnd = _snapTime(targetEnd, ignoreId: clip.id);
    final snappedDelta =
        (_rippleInitEndSec - snappedEnd).clamp(minDelta, maxDelta).toDouble();
    final stepDelta = snappedDelta - _rippleAppliedDeltaSec;
    if (stepDelta.abs() < 0.0001) return;

    final oldEnd = clip.endSec;
    if (isRealVideo) {
      clip.trimStartSec = (_rippleInitSourceOffset + snappedDelta * sp)
          .clamp(0.0, clip.sourceDurationSec)
          .toDouble();
    }
    clip.durationSec = (initDur - snappedDelta).clamp(0.4, 99999.0).toDouble();
    _rippleAppliedDeltaSec = snappedDelta;
    _dragHud = (
      xPx: clip.startSec * pps,
      yPx: 4,
      text:
          'RIPPLE ${snappedDelta >= 0 ? "-" : "+"}${snappedDelta.abs().toStringAsFixed(2)}s • DUR ${clip.durationSec.toStringAsFixed(2)}s',
      isWarning: false,
    );
    widget.onRippleShift?.call(oldEnd, -stepDelta, excludeClipId: clip.id);
    widget.onLayerChanged();
  }

  /// Drift-free & snap-safe Left-Edge Ripple Edit for Captions (fixes runaway collapse!)
  void _applyCaptionLeftRipple({
    required CaptionItem cap,
    required double dx,
    required double pps,
  }) {
    _rippleRawDeltaSec += dx / pps;
    final initDur = _rippleInitEndSec - cap.startSec;
    final maxDelta = math.max(0.0, initDur - 0.25);
    final clampedRaw = _rippleRawDeltaSec.clamp(-99999.0, maxDelta).toDouble();

    final targetEnd = _rippleInitEndSec - clampedRaw;
    final snappedEnd = _snapTime(targetEnd, ignoreId: cap.id);
    final snappedDelta =
        (_rippleInitEndSec - snappedEnd).clamp(-99999.0, maxDelta).toDouble();
    final stepDelta = snappedDelta - _rippleAppliedDeltaSec;
    if (stepDelta.abs() < 0.0001) return;

    final oldEnd = cap.endSec;
    cap.endSec = (_rippleInitEndSec - snappedDelta)
        .clamp(cap.startSec + 0.25, 99999.0)
        .toDouble();
    _rippleAppliedDeltaSec = snappedDelta;
    _dragHud = (
      xPx: cap.startSec * pps,
      yPx: 4,
      text:
          'RIPPLE ${snappedDelta >= 0 ? "-" : "+"}${snappedDelta.abs().toStringAsFixed(2)}s',
      isWarning: false,
    );
    widget.onRippleShift?.call(oldEnd, -stepDelta, excludeCaptionId: cap.id);
    widget.onLayerChanged();
  }

  /// Drift-free & snap-safe Left-Edge Ripple Edit for Overlay/Audio Layers
  void _applyLayerLeftRipple({
    required TimelineLayer layer,
    required double dx,
    required double pps,
  }) {
    final isMedia = (layer.type == 'audio' || layer.type == 'video') &&
        layer.sourceDurationSec > 0.2 &&
        layer.sourceDurationSec < 10000.0;
    _rippleRawDeltaSec += dx / pps;

    final initDur = _rippleInitEndSec - layer.startSec;
    final minDelta = isMedia ? -_rippleInitSourceOffset : -99999.0;
    final maxDelta = math.max(minDelta, initDur - 0.4);
    final clampedRaw = _rippleRawDeltaSec.clamp(minDelta, maxDelta).toDouble();

    final targetEnd = _rippleInitEndSec - clampedRaw;
    final snappedEnd = _snapTime(targetEnd, ignoreId: layer.id);
    final snappedDelta =
        (_rippleInitEndSec - snappedEnd).clamp(minDelta, maxDelta).toDouble();
    final stepDelta = snappedDelta - _rippleAppliedDeltaSec;
    if (stepDelta.abs() < 0.0001) return;

    final oldEnd = layer.endSec;
    if (isMedia) {
      layer.sourceOffsetSec = (_rippleInitSourceOffset + snappedDelta)
          .clamp(0.0, layer.sourceDurationSec)
          .toDouble();
    }
    layer.endSec = (_rippleInitEndSec - snappedDelta)
        .clamp(layer.startSec + 0.4, 99999.0)
        .toDouble();
    _rippleAppliedDeltaSec = snappedDelta;
    _dragHud = (
      xPx: layer.startSec * pps,
      yPx: 4,
      text:
          'RIPPLE ${snappedDelta >= 0 ? "-" : "+"}${snappedDelta.abs().toStringAsFixed(2)}s • DUR ${(layer.endSec - layer.startSec).toStringAsFixed(2)}s',
      isWarning: false,
    );
    widget.onRippleShift?.call(oldEnd, -stepDelta, excludeLayerId: layer.id);
    widget.onLayerChanged();
  }

  void _toggleSelectAllTimelineItems() {
    if (!mounted || widget.isProcessing) return;
    final unlockedCaps = _isTrackLocked('C1')
        ? const <CaptionItem>[]
        : widget.captions;
    final unlockedExtraCaps = <String>[
      for (final t in widget.extraCaptionTracks)
        if (!_isTrackLocked(t.id))
          for (final c in t.captions) c.id,
    ];
    final unlockedClips = widget.clips
        .where((c) => !_isClipLockedForEdit(c))
        .toList();
    final unlockedLayers = widget.layers
        .where((l) =>
            l.type != 'empty_video' &&
            l.type != 'empty_audio' &&
            !_isTrackLocked(_trackTagForLayer(l)))
        .toList();

    final totalAvailable = unlockedCaps.length +
        unlockedExtraCaps.length +
        unlockedClips.length +
        unlockedLayers.length;
    if (totalAvailable == 0) return;

    setState(() {
      if (_totalMultiSelected == totalAvailable) {
        _multiSelectedCaptionIds.clear();
        _multiSelectedExtraCaptionIds.clear();
        _multiSelectedClipIds.clear();
        _multiSelectedLayerIds.clear();
      } else {
        _multiSelectedCaptionIds
          ..clear()
          ..addAll(unlockedCaps.map((c) => c.id));
        _multiSelectedExtraCaptionIds
          ..clear()
          ..addAll(unlockedExtraCaps);
        _multiSelectedClipIds
          ..clear()
          ..addAll(unlockedClips.map((c) => c.id));
        _multiSelectedLayerIds
          ..clear()
          ..addAll(unlockedLayers.map((l) => l.id));
      }
    });
  }

  void _onExternalPlayheadChanged() {
    if (!mounted || _scrubSec != null) return;
    final dur = widget.playheadPosListenable?.value ?? widget.currentPos;
    final liveSec = dur.inMilliseconds / 1000.0;
    if ((_playheadSecNotifier.value - liveSec).abs() > 0.0005) {
      _playheadSecNotifier.value = liveSec;
    }
    _autoFollowPlayhead(liveSec);
  }

  void _autoFollowPlayhead(double liveSec) {
    if (widget.isPlaying &&
        _followPlayhead &&
        _scrubSec == null &&
        _horizontalCtrl.hasClients) {
      final pps = widget.pixelsPerSecond.clamp(_minPps, _maxPps);
      final playheadX = liveSec * pps;
      final offset = _horizontalCtrl.offset;
      final viewW = _horizontalCtrl.position.viewportDimension;
      if (playheadX > offset + viewW - 36.0 || playheadX < offset) {
        final target = (playheadX - viewW * 0.15)
            .clamp(0.0, _horizontalCtrl.position.maxScrollExtent > 0
                ? _horizontalCtrl.position.maxScrollExtent
                : viewW * 0.5)
            .toDouble();
        _horizontalCtrl.jumpTo(target);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _attachController(widget.controller);
    widget.playheadPosListenable?.addListener(_onExternalPlayheadChanged);
    final initDur = widget.playheadPosListenable?.value ?? widget.currentPos;
    _playheadSecNotifier.value = initDur.inMilliseconds / 1000.0;
    HardwareKeyboard.instance.addHandler(_handleTimelineKey);
    _horizontalCtrl.addListener(_onHorizontalScroll);
  }

  void _onHorizontalScroll() {
    if (!mounted || !_horizontalCtrl.hasClients) return;
    final offset = _horizontalCtrl.offset;
    if ((_scrollOffsetNotifier.value - offset).abs() > 0.5) {
      _scrollOffsetNotifier.value = offset;
    }
    _syncBottomScrollbar();
    // Refresh viewport-culled items only once per 140px scrolled (margin is 320px so items never pop in late!)
    if ((offset - _cullAnchorScrollX).abs() >= 140.0) {
      setState(() => _cullAnchorScrollX = offset);
    }
  }

  @override
  void didUpdateWidget(covariant TimelinePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._detach(this);
      _attachController(widget.controller);
    }
    if (oldWidget.playheadPosListenable != widget.playheadPosListenable) {
      oldWidget.playheadPosListenable?.removeListener(_onExternalPlayheadChanged);
      widget.playheadPosListenable?.addListener(_onExternalPlayheadChanged);
    }

    final srcDur = widget.playheadPosListenable?.value ?? widget.currentPos;
    final liveSec = _scrubSec ?? (srcDur.inMilliseconds / 1000.0);
    if ((_playheadSecNotifier.value - liveSec).abs() > 0.0005) {
      _playheadSecNotifier.value = liveSec;
    }

    // Reset local track states ONLY when switching sequence or resetting/loading a project
    // (NOT when playback moves across different V1 clips!)
    final switchedProject =
        oldWidget.projectResetToken != widget.projectResetToken ||
            (widget.sequenceId != null &&
                oldWidget.sequenceId != null &&
                oldWidget.sequenceId != widget.sequenceId);
    if (switchedProject) {
      _lockedTracks.clear();
      _mutedAudioTracks.clear();
      _soloAudioTrack = null;
      _preMuteLayerVisibility.clear();
      _preMuteClipMuted.clear();
      _inPointSec = null;
      _outPointSec = null;
      _peakHoldLeft = 0.0;
      _peakHoldRight = 0.0;
      _multiSelectedCaptionIds.clear();
      _multiSelectedExtraCaptionIds.clear();
      _multiSelectedClipIds.clear();
      _multiSelectedLayerIds.clear();
    } else {
      final clipIds = widget.clips.map((c) => c.id).toSet();
      final layerIds = widget.layers.map((l) => l.id).toSet();
      final capIds = widget.captions.map((c) => c.id).toSet();
      final extraCapIds = {
        for (final t in widget.extraCaptionTracks)
          for (final c in t.captions) c.id,
      };
      _multiSelectedClipIds.retainAll(clipIds);
      _multiSelectedLayerIds.retainAll(layerIds);
      _multiSelectedCaptionIds.retainAll(capIds);
      _multiSelectedExtraCaptionIds.retainAll(extraCapIds);
    }

    // Decay peak hold when paused
    if (!widget.isPlaying) {
      _peakHoldLeft = 0.0;
      _peakHoldRight = 0.0;
    }

    // Auto-Scroll Playhead Page-Follow during playback
    _autoFollowPlayhead(liveSec);
  }

  @override
  void dispose() {
    widget.controller?._detach(this);
    widget.playheadPosListenable?.removeListener(_onExternalPlayheadChanged);
    _horizontalCtrl.removeListener(_onHorizontalScroll);
    HardwareKeyboard.instance.removeHandler(_handleTimelineKey);
    _horizontalCtrl.dispose();
    _verticalCtrl.dispose();
    _playheadSecNotifier.dispose();
    _razorHoverNotifier.dispose();
    _scrollbarNotifier.dispose();
    _scrollOffsetNotifier.dispose();
    _isRazorOverTracksNotifier.dispose();
    super.dispose();
  }

  void _syncBottomScrollbar() {
    if (!mounted || !_horizontalCtrl.hasClients) return;
    final pos = _horizontalCtrl.position;
    final maxExtent = pos.maxScrollExtent;
    final viewExtent = pos.viewportDimension;
    final totalExtent = maxExtent + viewExtent;
    final thumb = totalExtent > 0
        ? (viewExtent / totalExtent).clamp(0.08, 1.0)
        : 1.0;
    final ratio =
        maxExtent > 0 ? (pos.pixels / maxExtent).clamp(0.0, 1.0) : 0.0;
    if ((thumb - _hThumbRatio).abs() > 0.002 ||
        (ratio - _hScrollRatio).abs() > 0.002) {
      _hThumbRatio = thumb;
      _hScrollRatio = ratio;
      _scrollbarNotifier.value = (ratio: ratio, thumb: thumb);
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
    if (!mounted || widget.isProcessing) return false;

    // Immediately repaint Razor Blade cursor (Red <-> Yellow ALL-Tracks) via ValueNotifier (no full rebuild!)
    if ((event is KeyDownEvent || event is KeyUpEvent) &&
        _activeTool == _TimelineTool.razor &&
        _razorHoverNotifier.value != null &&
        (event.logicalKey == LogicalKeyboardKey.shiftLeft ||
            event.logicalKey == LogicalKeyboardKey.shiftRight)) {
      final cur = _razorHoverNotifier.value!;
      _razorHoverNotifier.value = (pos: cur.pos, sec: cur.sec);
      return false;
    }

    if (event is! KeyDownEvent) return false;
    if (_isTypingInTextField()) return false;

    final isAlt = HardwareKeyboard.instance.isAltPressed;
    final isShift = HardwareKeyboard.instance.isShiftPressed;
    final isCtrl = HardwareKeyboard.instance.isControlPressed;

    // Premiere / DaVinci In & Out Points (I / O / Alt+X)
    if (!isCtrl && !isAlt && event.logicalKey == LogicalKeyboardKey.keyI) {
      _setInPointAtPlayhead();
      return true;
    }
    if (!isCtrl && !isAlt && event.logicalKey == LogicalKeyboardKey.keyO) {
      _setOutPointAtPlayhead();
      return true;
    }
    if (isAlt && event.logicalKey == LogicalKeyboardKey.keyX) {
      _clearInOutPoints();
      return true;
    }

    // Precision Frame Nudge (Alt+Left/Right = 1 frame, Alt+Shift+Left/Right = 5 frames)
    if (isAlt && event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      return _nudgeSelectedByFrames(isShift ? -5 : -1);
    }
    if (isAlt && event.logicalKey == LogicalKeyboardKey.arrowRight) {
      return _nudgeSelectedByFrames(isShift ? 5 : 1);
    }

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
        _multiSelectedExtraCaptionIds.clear();
        _multiSelectedClipIds.clear();
        _multiSelectedLayerIds.clear();
      });
    }
  }

  /// Requests real FFmpeg audio waveform peaks asynchronously (cached once per file path, retries up to 2x on error)
  List<double>? _waveformPeaksFor(String mediaPath) {
    if (mediaPath.isEmpty || FFmpegService.isImageFile(mediaPath)) return null;
    final cached = FFmpegService.getCachedWaveformPeaks(mediaPath);
    if (cached != null) return cached;
    final attempts = _waveformAttempts[mediaPath] ?? 0;
    if (!_waveformRequestedPaths.contains(mediaPath) && attempts < 2) {
      _waveformRequestedPaths.add(mediaPath);
      _waveformAttempts[mediaPath] = attempts + 1;
      FFmpegService.extractAudioWaveformPeaks(mediaPath).then((_) {
        final loaded = FFmpegService.getCachedWaveformPeaks(mediaPath);
        if (loaded == null || loaded.isEmpty) {
          _waveformRequestedPaths.remove(mediaPath);
        }
        if (mounted) setState(() {});
      }, onError: (_) {
        _waveformRequestedPaths.remove(mediaPath);
      });
    }
    return null;
  }

  /// Selects clicked item AND every UNLOCKED clip/layer/caption starting at or after [fromSec] (Premiere Pro 'A' Tool!)
  void _selectAllForwardFrom(double fromSec) {
    final nextClips = <String>{};
    final nextLayers = <String>{};
    final nextCaps = <String>{};
    final nextExtraCaps = <String>{};
    for (final c in widget.clips) {
      if (!_isClipLockedForEdit(c) && c.startSec >= fromSec - 0.05) {
        nextClips.add(c.id);
      }
    }
    for (final l in widget.layers) {
      if (l.type == 'empty_video' || l.type == 'empty_audio') continue;
      if (!_isTrackLocked(_trackTagForLayer(l)) && l.startSec >= fromSec - 0.05) {
        nextLayers.add(l.id);
      }
    }
    if (!_isTrackLocked('C1')) {
      for (final cap in widget.captions) {
        if (cap.startSec >= fromSec - 0.05) nextCaps.add(cap.id);
      }
    }
    for (final track in widget.extraCaptionTracks) {
      if (_isTrackLocked(track.id)) continue;
      for (final cap in track.captions) {
        if (cap.startSec >= fromSec - 0.05) nextExtraCaps.add(cap.id);
      }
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
      _multiSelectedExtraCaptionIds
        ..clear()
        ..addAll(nextExtraCaps);
    });
  }

  /// Triggers Ripple Delete on currently selected unlocked clip or layer (Shift+Delete)
  bool _triggerRippleDeleteCurrent() {
    if (widget.isProcessing) return false;
    if (widget.selectedClipId != null && widget.onRippleDeleteClip != null) {
      for (final c in widget.clips) {
        if (c.id == widget.selectedClipId && !_isClipLockedForEdit(c)) {
          widget.onRippleDeleteClip!(c);
          return true;
        }
      }
    }
    if (widget.selectedLayerId != null && widget.onRippleDeleteLayer != null) {
      for (int i = 0; i < widget.layers.length; i++) {
        final l = widget.layers[i];
        if (l.id == widget.selectedLayerId &&
            !_isTrackLocked(_trackTagForLayer(l))) {
          widget.onRippleDeleteLayer!(i);
          return true;
        }
      }
    }
    if (_multiSelectedClipIds.length == 1 && widget.onRippleDeleteClip != null) {
      final cid = _multiSelectedClipIds.first;
      for (final c in widget.clips) {
        if (c.id == cid && !_isClipLockedForEdit(c)) {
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
  /// Preserves individual clip/layer mute states and prevents double-click unmute bugs.
  void _toggleAudioTrackMute(
    String tag,
    List<MapEntry<int, TimelineLayer>> laneEntries,
  ) {
    final hasV1Audio = tag == 'A1' && widget.clips.any((c) => c.hasAudio);
    final currentlyMuted = _mutedAudioTracks.contains(tag) ||
        (!hasV1Audio &&
            laneEntries.isNotEmpty &&
            !laneEntries.any((e) => e.value.isVisible));
    final nowMuted = !currentlyMuted;

    setState(() {
      if (nowMuted) {
        _mutedAudioTracks.add(tag);
      } else {
        _mutedAudioTracks.remove(tag);
      }
    });

    void applyBatch() {
      if (tag == 'A1') {
        for (final c in widget.clips) {
          if (!c.hasAudio) continue;
          if (nowMuted) {
            _preMuteClipMuted.putIfAbsent(c.id, () => c.isAudioMuted);
          }
          final targetMuted =
              nowMuted ? true : (_preMuteClipMuted.remove(c.id) ?? false);
          if (c.isAudioMuted != targetMuted) {
            if (widget.onBatchTimelineEdit != null) {
              c.isAudioMuted = targetMuted;
            } else if (widget.onToggleClipMute != null) {
              widget.onToggleClipMute!(c);
            } else {
              c.isAudioMuted = targetMuted;
            }
          }
        }
      }
      for (final e in laneEntries) {
        if (nowMuted) {
          _preMuteLayerVisibility.putIfAbsent(
              e.value.id, () => e.value.isVisible);
          if (e.value.isVisible) {
            if (widget.onBatchTimelineEdit != null) {
              e.value.isVisible = false;
            } else {
              widget.onToggleVisibility(e.key);
            }
          }
        } else {
          final restore = _preMuteLayerVisibility.remove(e.value.id) ?? true;
          if (e.value.isVisible != restore) {
            if (widget.onBatchTimelineEdit != null) {
              e.value.isVisible = restore;
            } else {
              widget.onToggleVisibility(e.key);
            }
          }
        }
      }
    }

    if (widget.onBatchTimelineEdit != null) {
      widget.onBatchTimelineEdit!(applyBatch);
    } else {
      applyBatch();
      widget.onLayerChanged();
    }
  }

  void _toggleAudioTrackSolo(String tag) {
    setState(() {
      _soloAudioTrack = (_soloAudioTrack == tag) ? null : tag;
    });
    final soloTag = _soloAudioTrack;

    void applySoloBatch() {
      for (final c in widget.clips) {
        if (!c.hasAudio) continue;
        if (soloTag != null) {
          _preMuteClipMuted.putIfAbsent(c.id, () => c.isAudioMuted);
        }
        final shouldMute = soloTag != null
            ? soloTag != 'A1'
            : (_mutedAudioTracks.contains('A1') ||
                (_preMuteClipMuted.remove(c.id) ?? false));
        if (c.isAudioMuted != shouldMute) {
          if (widget.onBatchTimelineEdit != null) {
            c.isAudioMuted = shouldMute;
          } else if (widget.onToggleClipMute != null) {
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
        if (soloTag != null) {
          _preMuteLayerVisibility.putIfAbsent(l.id, () => l.isVisible);
        }
        final shouldBeVisible = soloTag != null
            ? lTag == soloTag
            : (!_mutedAudioTracks.contains(lTag) &&
                (_preMuteLayerVisibility.remove(l.id) ?? true));
        if (l.isVisible != shouldBeVisible) {
          if (widget.onBatchTimelineEdit != null) {
            l.isVisible = shouldBeVisible;
          } else {
            widget.onToggleVisibility(i);
          }
        }
      }
    }

    if (widget.onBatchTimelineEdit != null) {
      widget.onBatchTimelineEdit!(applySoloBatch);
    } else {
      applySoloBatch();
      widget.onLayerChanged();
    }
  }

  /// Samples real FFmpeg audio amplitude (0.0..1.0) at [atSec] across active V1/A1 & Audio layers (speed-accurate!).
  double _sampleLiveAudioLevel(double atSec) {
    if (!widget.isPlaying) return 0.0;
    double peak = 0.0;

    for (final c in widget.clips) {
      if (!c.hasAudio || c.isAudioMuted) continue;
      if (atSec >= c.startSec && atSec <= c.endSec) {
        final peaks = _waveformPeaksFor(c.path);
        if (peaks != null && peaks.isNotEmpty && c.sourceDurationSec > 0.2) {
          final sp = _safeClipSpeed(c);
          final frac = (((atSec - c.startSec) * sp) + c.trimStartSec) /
              c.sourceDurationSec;
          final idx = (frac.clamp(0.0, 0.999) * peaks.length)
              .floor()
              .clamp(0, peaks.length - 1);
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
          final st = widget.layerStyles[l.id];
          final vol = (st?.scale ?? 1.0).clamp(0.0, 2.0).toDouble();
          double fadeGain = 1.0;
          final fi = st?.fadeInSec ?? 0.0;
          final fo = st?.fadeOutSec ?? 0.0;
          if (fi > 0.05 && (atSec - l.startSec) < fi) {
            fadeGain = math.min(fadeGain, ((atSec - l.startSec) / fi).clamp(0.0, 1.0));
          }
          if (fo > 0.05 && (l.endSec - atSec) < fo) {
            fadeGain = math.min(fadeGain, ((l.endSec - atSec) / fo).clamp(0.0, 1.0));
          }
          final v = (peaks[idx] * vol * fadeGain).clamp(0.0, 1.0).toDouble();
          if (v > peak) peak = v;
        }
      }
    }
    return peak.clamp(0.0, 1.0).toDouble();
  }

  /// Snaps a Razor click/hover timestamp to Playhead, Markers, In/Out & Clip edges when Snap [S] is ON (hold Ctrl to bypass).
  double _snapRazorTime(double rawSec) {
    final safeRaw = rawSec.clamp(0.0, 359999.0).toDouble();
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
        return 'Razor [C]: Click clip/layer to split. Hold Shift to cut ALL tracks. Hold Ctrl to bypass snap. Press V for Select.';
      case _TimelineTool.rippleEdit:
        return 'Ripple Edit [B]: Drag any clip/layer/caption edge to trim AND shift downstream items with zero gaps. Press V for Select.';
      case _TimelineTool.trackForward:
        return 'Track Select Forward [A]: Click any unlocked item to select it & everything ahead, then drag together. Press V for Select.';
      case _TimelineTool.hand:
        return 'Hand Tool [H]: Click & drag anywhere (including over clips) to pan smoothly. Press V for Select.';
      case _TimelineTool.type:
        return 'Type Tool [T]: Click anywhere on the Timeline to drop a new Text layer at that exact time. Press V for Select.';
      case _TimelineTool.select:
        return '[V] Select • [A] Track Fwd • [B] Ripple • [C] Razor • [H] Hand • [T] Type • [I/O] In/Out • [Alt+←/→] Nudge • [Ctrl+Scroll] Zoom • [Shift+Del] Ripple Del';
    }
  }

  void _deleteMultiSelected() {
    if (_totalMultiSelected == 0 || widget.isProcessing) return;

    if (_multiSelectedCaptionIds.isNotEmpty &&
        !_isTrackLocked('C1') &&
        widget.onDeleteCaption != null) {
      final toDelete = widget.captions
          .where((c) => _multiSelectedCaptionIds.contains(c.id))
          .toList();
      for (final cap in toDelete) {
        widget.onDeleteCaption!(cap);
      }
    }

    if (_multiSelectedExtraCaptionIds.isNotEmpty &&
        widget.onDeleteExtraCaption != null) {
      for (final track in widget.extraCaptionTracks) {
        if (_isTrackLocked(track.id)) continue;
        final toDelete = track.captions
            .where((c) => _multiSelectedExtraCaptionIds.contains(c.id))
            .toList();
        for (final cap in toDelete) {
          widget.onDeleteExtraCaption!(track.id, cap);
        }
      }
    }

    if (_multiSelectedClipIds.isNotEmpty) {
      final toDelete = widget.clips
          .where((c) =>
              _multiSelectedClipIds.contains(c.id) && !_isClipLockedForEdit(c))
          .toList();
      for (final clip in toDelete) {
        widget.onDeleteClip(clip);
      }
    }

    if (_multiSelectedLayerIds.isNotEmpty) {
      for (int i = widget.layers.length - 1; i >= 0; i--) {
        final l = widget.layers[i];
        if (_multiSelectedLayerIds.contains(l.id) &&
            !_isTrackLocked(_trackTagForLayer(l))) {
          widget.onDeleteLayer(i);
        }
      }
    }

    _clearMultiSelection();
  }

  void _zoomByFactor(double factor, {double? anchorViewportX}) {
    final oldPps = widget.pixelsPerSecond.clamp(_minPps, _maxPps);
    final nextPps = (oldPps * factor).clamp(_minPps, _maxPps);
    final oldOffset = _horizontalCtrl.hasClients ? _horizontalCtrl.offset : 0.0;

    final double anchorX;
    final double anchorSec;
    final resolvedViewportX = anchorViewportX ?? _lastPointerViewportX;
    if (resolvedViewportX != null) {
      anchorX = resolvedViewportX.clamp(0.0, _lastViewportWidth);
      anchorSec = ((oldOffset + anchorX) / oldPps).clamp(0.0, 99999.0);
    } else {
      anchorSec = _playheadSecNotifier.value;
      anchorX = ((anchorSec * oldPps) - oldOffset)
          .clamp(40.0, math.max<double>(40.0, _lastViewportWidth - 40.0))
          .toDouble();
    }

    widget.onZoomChanged(nextPps);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_horizontalCtrl.hasClients) {
        final targetOffset = ((anchorSec * nextPps) - anchorX)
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
    final currentSec = _scrubSec ?? _playheadSecNotifier.value;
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
    if (_inPointSec != null) candidates.add(_inPointSec!);
    if (_outPointSec != null) candidates.add(_outPointSec!);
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

  void _beginVerticalDrag(String itemId) {
    _vDragItemId = itemId;
    _vDragTotalDy = 0.0;
    _vDragSteps = 0;
    _vDragMinSteps = 0;
    _vDragMaxSteps = 0;
  }

  /// Tracks total vertical pointer travel (no decay, no sticky threshold) and returns signed
  /// track steps (negative = up, positive = down). A half-track dead zone prevents accidental jumps.
  int _updateVerticalDrag(
    Offset delta, {
    required int minSteps,
    required int maxSteps,
  }) {
    _vDragTotalDy += delta.dy;
    _vDragMinSteps = minSteps;
    _vDragMaxSteps = maxSteps;
    final th = _trackHeight <= 1.0 ? 26.0 : _trackHeight;
    final ady = _vDragTotalDy.abs();
    int steps = 0;
    if (ady >= th * 0.45) {
      steps = ((ady + th * 0.55) / th).floor();
      if (_vDragTotalDy < 0) steps = -steps;
    }
    _vDragSteps = steps.clamp(minSteps, maxSteps).toInt();
    return _vDragSteps;
  }

  /// Live visual vertical offset of the dragged block (follows the mouse 1:1)
  double _vDragOffsetFor(String id) {
    if (_vDragItemId != id) return 0.0;
    final th = _trackHeight;
    return _vDragTotalDy
        .clamp(
          _vDragMinSteps * th - th * 0.45,
          _vDragMaxSteps * th + th * 0.45,
        )
        .toDouble();
  }

  void _endVerticalDrag() {
    _vDragItemId = null;
    _vDragTotalDy = 0.0;
    _vDragSteps = 0;
    _vDragMinSteps = 0;
    _vDragMaxSteps = 0;
  }

  /// Repaints the timeline every pointer move, but throttles the heavy full-app rebuild
  /// (preview, properties, history) to ~16 per second so dragging stays buttery smooth.
  void _notifyDragChanged({bool force = false}) {
    if (mounted) setState(() {});
    final now = DateTime.now();
    if (force || now.difference(_lastParentDragNotify).inMilliseconds >= 60) {
      _lastParentDragNotify = now;
      widget.onLayerChanged();
    }
  }

  bool _visualLaneExists(int lane) => widget.layers.any((l) =>
      l.type != 'audio' && l.type != 'empty_audio' && l.trackLane == lane);

  bool _audioLaneExists(int lane) => widget.layers.any((l) =>
      ((l.type == 'audio' && l.position != 'a1') || l.type == 'empty_audio') &&
      l.trackLane == lane);

  String _vTrackLabel(int vNum) {
    if (vNum <= 1) return 'V1';
    return _visualLaneExists(vNum - 2) ? 'V$vNum' : 'V$vNum (New Track)';
  }

  String _aTrackLabel(int aNum) {
    if (aNum <= 1) return 'A1';
    return _audioLaneExists(aNum - 2) ? 'A$aNum' : 'A$aNum (New Track)';
  }

  /// Commits a V1 video clip drag upward onto V2 / V3 / V4... (auto-creates the track)
  void _commitV1VideoTrackDrag(VideoClipItem clip, int steps) {
    if (steps >= 0) return;
    final targetV = (1 - steps).clamp(2, 14).toInt();
    final path = clip.path;
    final startSec = clip.startSec;
    widget.onMoveClipTrack?.call(clip, 'video', -1);
    if (targetV > 2) {
      for (final l in widget.layers.reversed) {
        if ((l.type == 'video' || l.type == 'image') &&
            l.content == path &&
            l.trackLane == 0 &&
            (l.startSec - startSec).abs() < 0.01) {
          l.trackLane = targetV - 2;
          break;
        }
      }
      widget.onLayerChanged();
    }
  }

  /// Commits a linked A1 clip-audio drag downward onto A2 / A3 / A4... (auto-creates the track)
  void _commitA1ClipTrackDrag(VideoClipItem clip, int steps) {
    if (steps <= 0) return;
    final targetA = (1 + steps).clamp(2, 14).toInt();
    final path = clip.path;
    final startSec = clip.startSec;
    widget.onMoveClipTrack?.call(clip, 'audio', 1);
    if (targetA > 2) {
      for (final l in widget.layers.reversed) {
        if (l.type == 'audio' &&
            l.position != 'a1' &&
            l.content == path &&
            l.trackLane == 0 &&
            (l.startSec - startSec).abs() < 0.01) {
          l.trackLane = targetA - 2;
          break;
        }
      }
      widget.onLayerChanged();
    }
  }

  /// Commits a layer drag across any number of tracks in ONE step (V2..V14 / A1..A14),
  /// auto-creating new tracks and handling V2 -> V1 and A2 -> A1 cleanly.
  void _commitLayerTrackDrag(int idx, TimelineLayer layer, int steps) {
    if (steps == 0) return;
    var i = widget.layers.indexOf(layer);
    if (i < 0) i = idx;
    if (i < 0 || i >= widget.layers.length) return;
    final isAudio = layer.type == 'audio' || layer.type == 'empty_audio';

    if (isAudio) {
      final curA = (layer.type == 'audio' && layer.position == 'a1')
          ? 1
          : layer.trackLane + 2;
      final minA = layer.type == 'audio' ? 1 : 2;
      final targetA = (curA + steps).clamp(minA, 14).toInt();
      if (targetA == curA) return;
      if (layer.type == 'audio' && widget.onMoveLayerToAudioTrack != null) {
        widget.onMoveLayerToAudioTrack!(i, targetA);
      } else if (layer.type == 'audio') {
        final dir = targetA > curA ? 1 : -1;
        for (int k = 0; k < (targetA - curA).abs(); k++) {
          _moveLayerVertical(widget.layers.indexOf(layer), dir);
        }
      } else {
        layer.trackLane = targetA - 2;
        widget.onLayerChanged();
      }
      return;
    }

    final curV = layer.trackLane + 2;
    final canGoV1 = layer.type == 'video' || layer.type == 'image';
    final targetV = (curV - steps).clamp(canGoV1 ? 1 : 2, 14).toInt();
    if (targetV == curV) return;
    if (targetV == 1) {
      layer.trackLane = 0;
      _moveLayerVertical(i, 1);
      return;
    }
    layer.trackLane = targetV - 2;
    widget.onLayerChanged();
  }

  /// Moves ALL unlocked multi-selected clips, layers & captions together in lockstep!
  void _shiftAllMultiSelected(double deltaSec) {
    if (deltaSec.abs() < 0.0001) return;
    double earliest = double.infinity;
    for (final c in widget.clips) {
      if (_multiSelectedClipIds.contains(c.id) &&
          !_isClipLockedForEdit(c) &&
          c.startSec < earliest) {
        earliest = c.startSec;
      }
    }
    for (final l in widget.layers) {
      if (_multiSelectedLayerIds.contains(l.id) &&
          !_isTrackLocked(_trackTagForLayer(l)) &&
          l.startSec < earliest) {
        earliest = l.startSec;
      }
    }
    if (!_isTrackLocked('C1')) {
      for (final cap in widget.captions) {
        if (_multiSelectedCaptionIds.contains(cap.id) &&
            cap.startSec < earliest) {
          earliest = cap.startSec;
        }
      }
    }
    for (final track in widget.extraCaptionTracks) {
      if (_isTrackLocked(track.id)) continue;
      for (final cap in track.captions) {
        if (_multiSelectedExtraCaptionIds.contains(cap.id) &&
            cap.startSec < earliest) {
          earliest = cap.startSec;
        }
      }
    }
    if (earliest.isInfinite) return;
    if (earliest + deltaSec < 0.0) deltaSec = -earliest;
    if (earliest + deltaSec > 99999.0) deltaSec = 99999.0 - earliest;
    if (deltaSec.abs() < 0.0001) return;

    for (final c in widget.clips) {
      if (_multiSelectedClipIds.contains(c.id) && !_isClipLockedForEdit(c)) {
        c.startSec = (c.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
      }
    }
    for (final l in widget.layers) {
      if (_multiSelectedLayerIds.contains(l.id) &&
          !_isTrackLocked(_trackTagForLayer(l))) {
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
    if (!_isTrackLocked('C1')) {
      for (final cap in widget.captions) {
        if (_multiSelectedCaptionIds.contains(cap.id)) {
          final dur = cap.durationSec;
          final ns = (cap.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
          cap.startSec = ns;
          cap.endSec = ns + dur;
        }
      }
    }
    for (final track in widget.extraCaptionTracks) {
      if (_isTrackLocked(track.id)) continue;
      for (final cap in track.captions) {
        if (_multiSelectedExtraCaptionIds.contains(cap.id)) {
          final dur = cap.durationSec;
          final ns = (cap.startSec + deltaSec).clamp(0.0, 99999.0).toDouble();
          cap.startSec = ns;
          cap.endSec = ns + dur;
        }
      }
    }
    widget.onLayerChanged();
  }

  void _clearSnapLine() {
    _dragRawStartSec = null;
    _trimRawEdgeSec = null;
    _activeInteractingItemId = null;
    _rippleRawDeltaSec = 0.0;
    _rippleAppliedDeltaSec = 0.0;
    if (_activeSnapLineX != null ||
        _dragHud != null ||
        _overlapWarningSpan != null) {
      setState(() {
        _activeSnapLineX = null;
        _dragHud = null;
        _overlapWarningSpan = null;
      });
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
      final viewportX = (event.localPosition.dx - _trackHeaderWidth)
          .clamp(0.0, _lastViewportWidth);
      _lastPointerViewportX = viewportX;
      _zoomByFactor(factor, anchorViewportX: viewportX);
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
    _pinchStartPps = widget.pixelsPerSecond.clamp(_minPps, _maxPps);
    final oldOffset = _horizontalCtrl.hasClients ? _horizontalCtrl.offset : 0.0;
    _pinchAnchorViewportX = (event.localPosition.dx - _trackHeaderWidth)
        .clamp(0.0, _lastViewportWidth);
    _pinchAnchorSec = ((oldOffset + _pinchAnchorViewportX) / _pinchStartPps)
        .clamp(0.0, 99999.0);
  }

  void _handlePanZoomUpdate(PointerPanZoomUpdateEvent event) {
    if ((event.scale - 1.0).abs() > 0.015) {
      final nextPps = (_pinchStartPps * event.scale).clamp(_minPps, _maxPps);
      widget.onZoomChanged(nextPps);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_horizontalCtrl.hasClients) {
          final targetOffset =
              ((_pinchAnchorSec * nextPps) - _pinchAnchorViewportX)
                  .clamp(0.0, _horizontalCtrl.position.maxScrollExtent)
                  .toDouble();
          _horizontalCtrl.jumpTo(targetOffset);
        }
        _syncBottomScrollbar();
      });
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
    final pps = widget.pixelsPerSecond.clamp(_minPps, _maxPps);

    final nextCaps = <String>{};
    final nextExtraCaps = <String>{};
    final nextClips = <String>{};
    final nextLayers = <String>{};

    const capTop = _rulerHeight;
    final capBottom = capTop + _captionTrackHeight;
    if (!_isTrackLocked('C1')) {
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
    }

    double yCursor = capBottom;
    for (final track in widget.extraCaptionTracks) {
      if (!_isTrackLocked(track.id)) {
        for (final cap in track.captions) {
          final itemRect = Rect.fromLTRB(
            cap.startSec * pps,
            yCursor + 2,
            math.max(cap.endSec * pps, cap.startSec * pps + 20.0),
            yCursor + _captionTrackHeight - 2,
          );
          if (rect.overlaps(itemRect)) {
            nextExtraCaps.add(cap.id);
          }
        }
      }
      yCursor += _captionTrackHeight;
    }

    for (final laneEntries in visualLanes) {
      for (final entry in laneEntries) {
        final layer = entry.value;
        if (layer.type != 'empty_video' &&
            !_isTrackLocked(_trackTagForLayer(layer))) {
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
    final v1Bottom = v1Top + _trackHeight;
    final a1Top = v1Bottom;
    final a1Bottom = v1Top + (_trackHeight * 2);
    for (final clip in widget.clips) {
      if (_isClipLockedForEdit(clip)) continue;
      final clipBottom =
          (clip.hasAudio && clip.isAudioLinked) ? (a1Bottom - 2) : (v1Bottom - 2);
      final itemRect = Rect.fromLTRB(
        clip.startSec * pps,
        v1Top + 2,
        math.max(clip.endSec * pps, clip.startSec * pps + 36.0),
        clipBottom,
      );
      if (rect.overlaps(itemRect)) {
        nextClips.add(clip.id);
      }
    }

    if (!_isTrackLocked('A1')) {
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
    }

    yCursor = a1Bottom;
    for (final laneEntries in audioLanes) {
      for (final entry in laneEntries) {
        final layer = entry.value;
        if (layer.type != 'empty_audio' &&
            !_isTrackLocked(_trackTagForLayer(layer))) {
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
      _multiSelectedExtraCaptionIds
        ..clear()
        ..addAll(nextExtraCaps);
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
        if (widget.onCreateClippingMask != null &&
            _multiSelectedLayerIds.any((lid) => widget.layers.any((l) =>
                l.id == lid &&
                (l.type == 'shape' || l.type == 'image' || l.type == 'text'))))
          const PopupMenuItem(
            value: 'create_clip_mask',
            child: Row(children: [
              Icon(Icons.filter_center_focus_rounded,
                  size: 15, color: Color(0xFFEC4899)),
              SizedBox(width: 8),
              Text(
                'Create Clipping Mask (Video Inside Layer)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFF472B6),
                ),
              ),
            ]),
          ),
        if (widget.onReleaseClippingMask != null &&
            EffectsStore.of(clip.id).hasClippingMask)
          const PopupMenuItem(
            value: 'release_clip_mask',
            child: Row(children: [
              Icon(Icons.link_off_rounded, size: 15, color: Color(0xFFF472B6)),
              SizedBox(width: 8),
              Text(
                'Release Clipping Mask',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFF472B6),
                ),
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
              Text('Move to Track V2 (Up • Keep Audio)',
                  style: TextStyle(fontSize: 12)),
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
              clip.hasAudio ? Icons.link_off_rounded : Icons.link_rounded,
              size: 15,
              color: Colors.amberAccent,
            ),
            const SizedBox(width: 8),
            Text(
              clip.hasAudio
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
    if (!mounted || choice == null || widget.isProcessing) return;
    switch (choice) {
      case 'create_clip_mask':
        final cIds = _multiSelectedClipIds.isNotEmpty
            ? _multiSelectedClipIds.toList()
            : <String>[clip.id];
        final lIds = _multiSelectedLayerIds.toList();
        _clearMultiSelection();
        widget.onCreateClippingMask?.call(cIds, lIds);
        break;
      case 'release_clip_mask':
        widget.onReleaseClippingMask?.call(clip.id);
        break;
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
    if (!mounted || choice == null) return;
    if (choice == 'jump') {
      widget.onSeek(cap.startSec);
    } else if (choice == 'select_all_caps') {
      setState(() {
        _multiSelectedCaptionIds
          ..clear()
          ..addAll(widget.captions.map((c) => c.id));
      });
    } else if (widget.isProcessing) {
      return;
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
        if ((layer.type == 'shape' ||
                layer.type == 'image' ||
                layer.type == 'text') &&
            widget.onReleaseClippingMask != null &&
            EffectsStore.findTargetIdUsingMaskLayer(layer.id) != null)
          const PopupMenuItem(
            value: 'release_clip_mask',
            child: Row(children: [
              Icon(Icons.link_off_rounded, size: 15, color: Color(0xFFF472B6)),
              SizedBox(width: 8),
              Text(
                'Release Clipping Mask',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFF472B6),
                ),
              ),
            ]),
          )
        else if ((layer.type == 'shape' ||
                layer.type == 'image' ||
                layer.type == 'text') &&
            widget.onCreateClippingMask != null)
          PopupMenuItem(
            value: 'create_clip_mask',
            child: Row(children: [
              const Icon(Icons.filter_center_focus_rounded,
                  size: 15, color: Color(0xFFEC4899)),
              const SizedBox(width: 8),
              Text(
                _totalMultiSelected >= 2
                    ? 'Create Clipping Mask (Selected Video Inside)'
                    : 'Create Clipping Mask (Put Video Inside)',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFF472B6),
                ),
              ),
            ]),
          ),
        if (layer.type == 'video' &&
            widget.onReleaseClippingMask != null &&
            EffectsStore.of(layer.id).hasClippingMask)
          const PopupMenuItem(
            value: 'release_clip_mask',
            child: Row(children: [
              Icon(Icons.link_off_rounded, size: 15, color: Color(0xFFF472B6)),
              SizedBox(width: 8),
              Text(
                'Release Clipping Mask',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFF472B6),
                ),
              ),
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
        PopupMenuItem(
          value: 'move_down',
          child: Row(children: [
            const Icon(Icons.arrow_downward_rounded,
                size: 15, color: Color(0xFFA855F7)),
            const SizedBox(width: 8),
            Text(
              (layer.trackLane == 0 &&
                      (layer.type == 'video' || layer.type == 'image'))
                  ? 'Move to Track V1 (Down)'
                  : 'Move Track Down',
              style: const TextStyle(fontSize: 12),
            ),
          ]),
        ),
        if (layer.type == 'audio' &&
            widget.onLinkAudioLayerToClip != null &&
            widget.clips
                .any((c) => !c.hasAudio && c.path == layer.content))
          const PopupMenuItem(
            value: 'link_to_v1',
            child: Row(children: [
              Icon(Icons.link_rounded, size: 15, color: Colors.amberAccent),
              SizedBox(width: 8),
              Text(
                'Link with V1 Video',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Colors.amberAccent,
                ),
              ),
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
    if (!mounted || choice == null || widget.isProcessing) return;
    if (choice == 'create_clip_mask') {
      final cIds = _multiSelectedClipIds.toList();
      final lIds = _multiSelectedLayerIds.isNotEmpty
          ? _multiSelectedLayerIds.toList()
          : <String>[layer.id];
      if (!lIds.contains(layer.id)) lIds.add(layer.id);
      _clearMultiSelection();
      widget.onCreateClippingMask?.call(cIds, lIds);
    } else if (choice == 'release_clip_mask') {
      widget.onReleaseClippingMask?.call(layer.id);
    } else if (choice == 'remove_green_layer') {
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
    } else if (choice == 'link_to_v1') {
      widget.onLinkAudioLayerToClip?.call(idx);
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
    if (!mounted || choice == null) return;
    if (choice == 'jump') {
      widget.onSeek(marker.timeSec);
    } else if (widget.isProcessing) {
      return;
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
    final currentSec = _scrubSec ?? _playheadSecNotifier.value;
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
        widget.cutTransitionsByClipId.isNotEmpty;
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
                            onTap: (widget.isProcessing || !hasAnyMedia)
                                ? null
                                : widget.onBladeSplit,
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              height: 21,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 7),
                              decoration: BoxDecoration(
                                color: hasAnyMedia
                                    ? th.accent.withAlpha(28)
                                    : th.bgSurface,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: hasAnyMedia
                                      ? th.accent.withAlpha(110)
                                      : th.border,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.content_cut_rounded,
                                      size: 11.5,
                                      color: hasAnyMedia
                                          ? th.accentSoft
                                          : th.textMuted),
                                  const SizedBox(width: 4),
                                  Text('Split',
                                      style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: hasAnyMedia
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
                              PopupMenuItem(
                                value: 'adjustment_layer',
                                child: Row(children: [
                                  Icon(Icons.tune_rounded,
                                      size: 15, color: Color(0xFFF59E0B)),
                                  SizedBox(width: 8),
                                  Text('Add Adjustment Layer'),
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
                          const SizedBox(width: 4),
                          Tooltip(
                            message:
                                'Auto-Avoid V1 Overlap: Dropping a clip smoothly aligns it next to neighbors with zero overlap glitches',
                            child: InkWell(
                              onTap: () => setState(() =>
                                  _autoAvoidV1Overlap = !_autoAvoidV1Overlap),
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                height: 20,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                decoration: BoxDecoration(
                                  color: _autoAvoidV1Overlap
                                      ? const Color(0xFF10B981).withAlpha(28)
                                      : th.bgSurface,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: _autoAvoidV1Overlap
                                        ? const Color(0xFF10B981).withAlpha(115)
                                        : th.border,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(Icons.view_carousel_rounded,
                                        size: 11,
                                        color: _autoAvoidV1Overlap
                                            ? const Color(0xFF34D399)
                                            : th.textMuted),
                                    const SizedBox(width: 3),
                                    Text('Clean Drop',
                                        style: TextStyle(
                                            fontSize: 10,
                                            color: _autoAvoidV1Overlap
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
                          const SizedBox(width: 5),
                          Tooltip(
                            message:
                                'Auto-Scroll Timeline to Follow Playhead During Playback',
                            child: InkWell(
                              onTap: () => setState(
                                  () => _followPlayhead = !_followPlayhead),
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                height: 20,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                decoration: BoxDecoration(
                                  color: _followPlayhead
                                      ? th.accent.withAlpha(28)
                                      : th.bgSurface,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: _followPlayhead
                                        ? th.accent.withAlpha(115)
                                        : th.border,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(Icons.my_location_rounded,
                                        size: 10.5,
                                        color: _followPlayhead
                                            ? th.accentSoft
                                            : th.textMuted),
                                    const SizedBox(width: 3),
                                    Text('Follow',
                                        style: TextStyle(
                                            fontSize: 10,
                                            color: _followPlayhead
                                                ? th.textPrimary
                                                : th.textMuted)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (_inPointSec != null || _outPointSec != null) ...[
                            const SizedBox(width: 5),
                            Tooltip(
                              message:
                                  'Work Area In/Out [I / O] — Click X or Alt+X to Clear',
                              child: Container(
                                height: 20,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                decoration: BoxDecoration(
                                  color:
                                      const Color(0xFF06B6D4).withAlpha(32),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color:
                                        const Color(0xFF22D3EE).withAlpha(140),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Text(
                                      'I:${_inPointSec != null ? _formatShortTime(Duration(milliseconds: (_inPointSec! * 1000).round())) : "--"} '
                                      'O:${_outPointSec != null ? _formatShortTime(Duration(milliseconds: (_outPointSec! * 1000).round())) : "--"}',
                                      style: const TextStyle(
                                        fontSize: 9.2,
                                        fontFamily: 'Consolas',
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF67E8F9),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    InkWell(
                                      onTap: _clearInOutPoints,
                                      child: const Icon(Icons.close_rounded,
                                          size: 11, color: Colors.white70),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          if (widget.onOpenMultiCam != null) ...[
                            const SizedBox(width: 5),
                            Tooltip(
                              message:
                                  'Multi-Cam Podcast Studio (2–4 Cameras + AI Auto-Switch • Zero-Lag Grid)',
                              child: InkWell(
                                onTap: widget.isProcessing
                                    ? null
                                    : widget.onOpenMultiCam,
                                borderRadius: BorderRadius.circular(5),
                                child: Container(
                                  height: 20,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6.5),
                                  decoration: BoxDecoration(
                                    color:
                                        const Color(0xFFA855F7).withAlpha(32),
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: const Color(0xFFA855F7)
                                          .withAlpha(135),
                                    ),
                                  ),
                                  child: const Row(
                                    children: [
                                      Icon(Icons.grid_view_rounded,
                                          size: 11,
                                          color: Color(0xFFD8B4FE)),
                                      SizedBox(width: 3.5),
                                      Text(
                                        'Multi-Cam',
                                        style: TextStyle(
                                          fontSize: 9.8,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFFE9D5FF),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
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
                                  if (_totalMultiSelected >= 2 &&
                                      widget.onCreateClippingMask != null &&
                                      _multiSelectedLayerIds.any((lid) => widget.layers.any((l) =>
                                          l.id == lid &&
                                          (l.type == 'shape' ||
                                              l.type == 'image' ||
                                              l.type == 'text')))) ...[
                                    const SizedBox(width: 5),
                                    Tooltip(
                                      message:
                                          'Create Photoshop-Style Clipping Mask (Put Video Inside Selected Shape / Image / Text)',
                                      child: InkWell(
                                        onTap: widget.isProcessing
                                            ? null
                                            : () {
                                                final cIds = _multiSelectedClipIds.toList();
                                                final lIds = _multiSelectedLayerIds.toList();
                                                _clearMultiSelection();
                                                widget.onCreateClippingMask!(cIds, lIds);
                                              },
                                        child: const Row(
                                          children: [
                                            Icon(Icons.filter_center_focus_rounded,
                                                size: 12,
                                                color: Color(0xFFEC4899)),
                                            SizedBox(width: 2),
                                            Text('Clip Mask',
                                                style: TextStyle(
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFFF472B6))),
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
                          if (widget.onProjectTemplates != null)
                            _tinyIconBtn(
                              icon: Icons.video_library_outlined,
                              color: const Color(0xFFF472B6),
                              tooltip: 'Project Templates',
                              onTap: widget.isProcessing
                                  ? null
                                  : widget.onProjectTemplates,
                            ),
                          if (widget.onAutoDubbing != null)
                            _tinyIconBtn(
                              icon: Icons.record_voice_over_rounded,
                              color: const Color(0xFF22D3EE),
                              tooltip: 'AI Auto-Dubbing',
                              onTap: widget.isProcessing || !hasVideos
                                  ? null
                                  : widget.onAutoDubbing,
                            ),
                          if (widget.onRetentionAudit != null)
                            _tinyIconBtn(
                              icon: Icons.insights_rounded,
                              color: const Color(0xFFFACC15),
                              tooltip: 'Retention Auditor',
                              onTap: widget.isProcessing || !hasVideos
                                  ? null
                                  : widget.onRetentionAudit,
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
                              onTap: (widget.isProcessing || !hasAnyMedia)
                                  ? null
                                  : widget.onExportTimeline,
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                height: 20,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 7),
                                decoration: BoxDecoration(
                                  color: hasAnyMedia
                                      ? th.accent
                                      : th.bgSurface,
                                  borderRadius: BorderRadius.circular(5),
                                  border: hasAnyMedia
                                      ? null
                                      : Border.all(color: th.border),
                                ),
                                child: Row(
                                  children: [
                                    Icon(Icons.movie_creation_rounded,
                                        size: 11,
                                        color: hasAnyMedia
                                            ? Colors.black
                                            : th.textMuted),
                                    const SizedBox(width: 3),
                                    Text('Export ($exportBadgeCount)',
                                        style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: hasAnyMedia
                                                ? Colors.black
                                                : th.textMuted)),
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
                                          child: RepaintBoundary(
                                            child: ValueListenableBuilder<double>(
                                              valueListenable:
                                                  _playheadSecNotifier,
                                              builder: (_, sec, __) => Text(
                                                _formatSmpteTimecode(sec),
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
                                    onDoubleTap: () => _showTrackRenameDialog('C1'),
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
                                      onDoubleTap: () => _showTrackRenameDialog(extraTrack.id),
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
                                      onDoubleTap: () => _showTrackRenameDialog(tag),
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
                                    onDoubleTap: () => _showTrackRenameDialog('V1'),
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
                                    isMuted: _mutedAudioTracks.contains('A1') ||
                                        (!widget.clips.any((c) => c.hasAudio) &&
                                            a1AudioEntries.isNotEmpty &&
                                            !a1AudioEntries
                                                .any((e) => e.value.isVisible)),
                                    isSolo: _soloAudioTrack == 'A1',
                                    onToggleMute: () =>
                                        _toggleAudioTrackMute('A1', a1AudioEntries),
                                    onToggleSolo: () =>
                                        _toggleAudioTrackSolo('A1'),
                                    onToggleLock: () => _toggleTrackLock('A1'),
                                    onDoubleTap: () => _showTrackRenameDialog('A1'),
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
                                      onDoubleTap: () => _showTrackRenameDialog(tag),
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
                                  final maxInteractiveSec = math.max<double>(
                                    widget.totalSec,
                                    (timelineWidth / pps)
                                        .clamp(0.0, 359999.0)
                                        .toDouble(),
                                  );
                                  return NotificationListener<
                                      ScrollMetricsNotification>(
                                    onNotification: (_) {
                                      _syncBottomScrollbar();
                                      return false;
                                    },
                                    child: SingleChildScrollView(
                                      controller: _horizontalCtrl,
                                      scrollDirection: Axis.horizontal,
                                      child: ValueListenableBuilder<bool>(
                                        valueListenable:
                                            _isRazorOverTracksNotifier,
                                        builder: (_, razorOverTracks, child) =>
                                            MouseRegion(
                                          cursor: (_activeTool ==
                                                      _TimelineTool.razor &&
                                                  razorOverTracks)
                                              ? SystemMouseCursors.none
                                              : _activeTool ==
                                                      _TimelineTool.hand
                                                  ? (_isHandPanning
                                                      ? SystemMouseCursors
                                                          .grabbing
                                                      : SystemMouseCursors.grab)
                                                  : _activeTool ==
                                                          _TimelineTool.type
                                                      ? SystemMouseCursors.text
                                                      : SystemMouseCursors
                                                          .basic,
                                          onHover: (ev) {
                                            final scrollOff = _horizontalCtrl
                                                    .hasClients
                                                ? _horizontalCtrl.offset
                                                : 0.0;
                                            _lastPointerViewportX =
                                                (ev.localPosition.dx -
                                                        scrollOff)
                                                    .clamp(
                                                        0.0,
                                                        _lastViewportWidth);
                                            if (_activeTool ==
                                                    _TimelineTool.razor &&
                                                ev.localPosition.dy >=
                                                    _rulerHeight) {
                                              final rawSec =
                                                  (ev.localPosition.dx / pps)
                                                      .clamp(
                                                          0.0, maxInteractiveSec)
                                                      .toDouble();
                                              final snappedSec =
                                                  _snapRazorTime(rawSec);
                                              _razorHoverNotifier.value = (
                                                pos: Offset(
                                                  snappedSec * pps,
                                                  ev.localPosition.dy,
                                                ),
                                                sec: snappedSec,
                                              );
                                              if (!_isRazorOverTracksNotifier
                                                  .value) {
                                                _isRazorOverTracksNotifier
                                                    .value = true;
                                              }
                                            } else if (_razorHoverNotifier
                                                    .value !=
                                                null) {
                                              _razorHoverNotifier.value = null;
                                              if (_isRazorOverTracksNotifier
                                                  .value) {
                                                _isRazorOverTracksNotifier
                                                    .value = false;
                                              }
                                            }
                                          },
                                          onExit: (_) {
                                            _lastPointerViewportX = null;
                                            if (_razorHoverNotifier.value !=
                                                null) {
                                              _razorHoverNotifier.value = null;
                                            }
                                            if (_isRazorOverTracksNotifier
                                                .value) {
                                              _isRazorOverTracksNotifier.value =
                                                  false;
                                            }
                                          },
                                          child: child!,
                                        ),
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTapUp: (d) {
                                          final clickSec = (d.localPosition.dx / pps)
                                              .clamp(0.0, maxInteractiveSec)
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
                                              _seekWithPlaybackState(snapped);
                                              _onSeekEnd(snapped);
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
                                          _seekWithPlaybackState(clickSec);
                                          _onSeekEnd(clickSec);
                                        },
                                        onSecondaryTapUp: (d) async {
                                          if (widget.isProcessing ||
                                              d.localPosition.dy < _rulerHeight) {
                                            return;
                                          }
                                          final clickSec = (d.localPosition.dx / pps)
                                              .clamp(0.0, maxInteractiveSec)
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
                                          if (!mounted || choice == null) return;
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
                                            if (!_isHandPanning) {
                                              setState(() => _isHandPanning = true);
                                            }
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
                                          if (_isHandPanning) {
                                            setState(() => _isHandPanning = false);
                                          }
                                          if (_marqueeStart != null) {
                                            setState(() {
                                              _marqueeStart = null;
                                              _marqueeCurrent = null;
                                            });
                                          }
                                        },
                                        onPanCancel: () {
                                          if (_isHandPanning) {
                                            setState(() => _isHandPanning = false);
                                          }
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
                                          clipBehavior: Clip.none,
                                          children: [
                                            Positioned.fill(
                                              top: _rulerHeight,
                                              child: IgnorePointer(
                                                child: RepaintBoundary(
                                                  child: ValueListenableBuilder<
                                                      double>(
                                                    valueListenable:
                                                        _scrollOffsetNotifier,
                                                    builder: (_, scrollX, __) =>
                                                        CustomPaint(
                                                      painter:
                                                          _TimelineGridPainter(
                                                        pixelsPerSecond: pps,
                                                        totalSeconds:
                                                            maxInteractiveSec +
                                                                30,
                                                        visibleStartSec:
                                                            (scrollX / pps)
                                                                .clamp(
                                                                    0.0, 99999.0),
                                                        visibleEndSec: ((scrollX +
                                                                    _lastViewportWidth) /
                                                                pps)
                                                            .clamp(0.0, 99999.0),
                                                      ),
                                                    ),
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
                                                    if (widget.isProcessing) {
                                                      return;
                                                    }
                                                    final clickSec =
                                                        (d.localPosition.dx /
                                                                pps)
                                                            .clamp(
                                                                0.0,
                                                                maxInteractiveSec)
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
                                                        if (widget.onAddMarker !=
                                                            null)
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
                                                        const PopupMenuDivider(),
                                                        const PopupMenuItem(
                                                          value: 'set_in',
                                                          child: Row(children: [
                                                            Icon(
                                                                Icons
                                                                    .first_page_rounded,
                                                                size: 15,
                                                                color: Color(
                                                                    0xFF22D3EE)),
                                                            SizedBox(width: 8),
                                                            Text(
                                                                'Mark In Point Here (I)',
                                                                style:
                                                                    TextStyle(
                                                                        fontSize:
                                                                            12)),
                                                          ]),
                                                        ),
                                                        const PopupMenuItem(
                                                          value: 'set_out',
                                                          child: Row(children: [
                                                            Icon(
                                                                Icons
                                                                    .last_page_rounded,
                                                                size: 15,
                                                                color: Color(
                                                                    0xFF22D3EE)),
                                                            SizedBox(width: 8),
                                                            Text(
                                                                'Mark Out Point Here (O)',
                                                                style:
                                                                    TextStyle(
                                                                        fontSize:
                                                                            12)),
                                                          ]),
                                                        ),
                                                        if (_inPointSec !=
                                                                null ||
                                                            _outPointSec !=
                                                                null)
                                                          const PopupMenuItem(
                                                            value: 'clear_io',
                                                            child:
                                                                Row(children: [
                                                              Icon(
                                                                  Icons
                                                                      .clear_all_rounded,
                                                                  size: 15,
                                                                  color: Colors
                                                                      .orangeAccent),
                                                              SizedBox(
                                                                  width: 8),
                                                              Text(
                                                                  'Clear In / Out (Alt+X)',
                                                                  style: TextStyle(
                                                                      fontSize:
                                                                          12)),
                                                            ]),
                                                          ),
                                                      ],
                                                    );
                                                    if (!mounted ||
                                                        choice == null) {
                                                      return;
                                                    }
                                                    if (choice ==
                                                        'add_marker') {
                                                      widget.onAddMarker
                                                          ?.call(clickSec);
                                                    } else if (choice ==
                                                        'set_in') {
                                                      setState(() {
                                                        _inPointSec = clickSec;
                                                        if (_outPointSec !=
                                                                null &&
                                                            _outPointSec! <
                                                                clickSec) {
                                                          _outPointSec = null;
                                                        }
                                                      });
                                                      widget.onInOutChanged
                                                          ?.call(_inPointSec,
                                                              _outPointSec);
                                                    } else if (choice ==
                                                        'set_out') {
                                                      setState(() {
                                                        _outPointSec = clickSec;
                                                        if (_inPointSec !=
                                                                null &&
                                                            _inPointSec! >
                                                                clickSec) {
                                                          _inPointSec = null;
                                                        }
                                                      });
                                                      widget.onInOutChanged
                                                          ?.call(_inPointSec,
                                                              _outPointSec);
                                                    } else if (choice ==
                                                        'clear_io') {
                                                      _clearInOutPoints();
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
                                                                maxInteractiveSec)
                                                            .toDouble();
                                                    _scrubSec = s;
                                                    _playheadSecNotifier.value =
                                                        s;
                                                    widget.onSeek(s);
                                                  },
                                                  onHorizontalDragUpdate: (d) {
                                                    final s =
                                                        (d.localPosition.dx /
                                                                pps)
                                                            .clamp(
                                                                0.0,
                                                                maxInteractiveSec)
                                                            .toDouble();
                                                    _scrubSec = s;
                                                    _playheadSecNotifier.value =
                                                        s;
                                                    widget.onSeek(s);
                                                  },
                                                  onHorizontalDragEnd: (_) {
                                                    _scrubSec = null;
                                                    if (_wasPlayingBeforeScrub) {
                                                      _wasPlayingBeforeScrub =
                                                          false;
                                                      widget.onPlayPause();
                                                    }
                                                  },
                                                  onHorizontalDragCancel: () {
                                                    _scrubSec = null;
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
                                                    child: RepaintBoundary(
                                                      child:
                                                          ValueListenableBuilder<
                                                              double>(
                                                        valueListenable:
                                                            _scrollOffsetNotifier,
                                                        builder:
                                                            (_, scrollX, __) =>
                                                                CustomPaint(
                                                          painter:
                                                              _TimeRulerPainter(
                                                            pixelsPerSecond:
                                                                pps,
                                                            totalSeconds:
                                                                maxInteractiveSec +
                                                                    30,
                                                            fps: widget.fps,
                                                            visibleStartSec:
                                                                (scrollX / pps)
                                                                    .clamp(
                                                                        0.0,
                                                                        99999.0),
                                                            visibleEndSec: ((scrollX +
                                                                        _lastViewportWidth) /
                                                                    pps)
                                                                .clamp(
                                                                    0.0, 99999.0),
                                                            inPointSec:
                                                                _inPointSec,
                                                            outPointSec:
                                                                _outPointSec,
                                                            clipSpans: [
                                                              for (final c
                                                                  in widget
                                                                      .clips)
                                                                (
                                                                  start:
                                                                      c.startSec,
                                                                  end: c.endSec,
                                                                ),
                                                              for (final l
                                                                  in widget
                                                                      .layers)
                                                                if (l.type ==
                                                                        'video' &&
                                                                    l.isVisible)
                                                                  (
                                                                    start: l
                                                                        .startSec,
                                                                    end:
                                                                        l.endSec,
                                                                  ),
                                                            ],
                                                          ),
                                                        ),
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
                                                        if (_isVisibleInViewport(
                                                            clip.startSec,
                                                            clip.endSec,
                                                            pps,
                                                            itemId: clip.id))
                                                          _buildVideoClipBlock(
                                                              context,
                                                              clip,
                                                              timelineWidth,
                                                              pps),
                                                      if (_overlapWarningSpan !=
                                                          null)
                                                        Positioned(
                                                          left: (_overlapWarningSpan!
                                                                      .startSec *
                                                                  pps)
                                                              .clamp(0.0,
                                                                  timelineWidth)
                                                              .toDouble(),
                                                          top: 1,
                                                          bottom: 1,
                                                          width: math.max(
                                                            6.0,
                                                            (_overlapWarningSpan!
                                                                        .endSec -
                                                                    _overlapWarningSpan!
                                                                        .startSec) *
                                                                pps,
                                                          ),
                                                          child: IgnorePointer(
                                                            child: Container(
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: const Color(
                                                                        0xFFEF4444)
                                                                    .withAlpha(
                                                                        95),
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                            4),
                                                                border: Border
                                                                    .all(
                                                                  color: const Color(
                                                                      0xFFF87171),
                                                                  width: 1.4,
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        ),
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
                                                    clipBehavior: Clip.none,
                                                    children: [
                                                      for (final clip
                                                          in widget.clips)
                                                        if (clip.hasAudio &&
                                                            _isVisibleInViewport(
                                                                clip.startSec,
                                                                clip.endSec,
                                                                pps,
                                                                itemId:
                                                                    clip.id))
                                                          _buildAudioClipBlock(
                                                              context,
                                                              clip,
                                                              timelineWidth,
                                                              pps),
                                                      for (final entry
                                                          in a1AudioEntries)
                                                        if (_isVisibleInViewport(
                                                            entry
                                                                .value.startSec,
                                                            entry.value.endSec,
                                                            pps,
                                                            itemId:
                                                                entry.value.id))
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
                                            // IN / OUT WORK AREA GUIDE LINES
                                            if (_inPointSec != null)
                                              Positioned(
                                                left: (_inPointSec! * pps)
                                                    .clamp(0.0, timelineWidth)
                                                    .toDouble(),
                                                top: _rulerHeight,
                                                bottom: 0,
                                                child: IgnorePointer(
                                                  child: Container(
                                                    width: 1.2,
                                                    color: const Color(
                                                            0xFF22D3EE)
                                                        .withAlpha(110),
                                                  ),
                                                ),
                                              ),
                                            if (_outPointSec != null)
                                              Positioned(
                                                left: (_outPointSec! * pps)
                                                    .clamp(0.0, timelineWidth)
                                                    .toDouble(),
                                                top: _rulerHeight,
                                                bottom: 0,
                                                child: IgnorePointer(
                                                  child: Container(
                                                    width: 1.2,
                                                    color: const Color(
                                                            0xFF22D3EE)
                                                        .withAlpha(110),
                                                  ),
                                                ),
                                              ),
                                            // TIMELINE MARKER GUIDE LINES + INTERACTIVE COLORED PINS ON RULER (00:00 pixel-accurate!)
                                            for (final mk in widget.markers)
                                              if (_isVisibleInViewport(
                                                  mk.timeSec,
                                                  mk.timeSec + 0.5,
                                                  pps)) ...[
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
                                                              fallback:
                                                                  const Color(
                                                                      0xFF22C55E))
                                                          .withAlpha(105),
                                                    ),
                                                  ),
                                                ),
                                                Positioned(
                                                  left: ((mk.timeSec * pps) -
                                                          6.0)
                                                      .clamp(
                                                          -6.0,
                                                          timelineWidth - 6.0)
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
                                                        behavior:
                                                            HitTestBehavior
                                                                .opaque,
                                                        onTap: () => widget
                                                            .onSeek(mk.timeSec),
                                                        onDoubleTap: () =>
                                                            widget.onEditMarker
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
                                                            widget
                                                                .onInteractionStart
                                                                ?.call();
                                                            return;
                                                          }
                                                          _wasPlayingBeforeScrub =
                                                              widget.isPlaying;
                                                          if (widget
                                                              .isPlaying) {
                                                            widget
                                                                .onPlayPause();
                                                          }
                                                          _scrubSec =
                                                              _playheadSecNotifier
                                                                  .value;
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
                                                                    (d.delta
                                                                            .dx /
                                                                        pps);
                                                            mk.timeSec = rawSec
                                                                .clamp(0.0,
                                                                    99999.0)
                                                                .toDouble();
                                                            widget
                                                                .onLayerChanged();
                                                          } else {
                                                            final base =
                                                                _scrubSec ??
                                                                    _playheadSecNotifier
                                                                        .value;
                                                            final nextSec = (base +
                                                                    (d.delta
                                                                            .dx /
                                                                        pps))
                                                                .clamp(
                                                                    0.0,
                                                                    maxInteractiveSec)
                                                                .toDouble();
                                                            _scrubSec = nextSec;
                                                            _playheadSecNotifier
                                                                    .value =
                                                                nextSec;
                                                            widget.onSeek(
                                                                nextSec);
                                                          }
                                                        },
                                                        onHorizontalDragEnd:
                                                            (_) {
                                                          _clearSnapLine();
                                                          if (_scrubSec !=
                                                              null) {
                                                            _scrubSec = null;
                                                            if (_wasPlayingBeforeScrub) {
                                                              _wasPlayingBeforeScrub =
                                                                  false;
                                                              widget
                                                                  .onPlayPause();
                                                            }
                                                          } else {
                                                            widget
                                                                .onInteractionEnd
                                                                ?.call();
                                                          }
                                                        },
                                                        onHorizontalDragCancel:
                                                            () {
                                                          _clearSnapLine();
                                                          if (_scrubSec !=
                                                              null) {
                                                            _scrubSec = null;
                                                            if (_wasPlayingBeforeScrub) {
                                                              _wasPlayingBeforeScrub =
                                                                  false;
                                                              widget
                                                                  .onPlayPause();
                                                            }
                                                          } else {
                                                            widget
                                                                .onInteractionEnd
                                                                ?.call();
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
                                            if (_dragHud != null)
                                              Positioned(
                                                left: (_dragHud!.xPx + 8.0)
                                                    .clamp(
                                                        4.0,
                                                        math.max(
                                                            4.0,
                                                            timelineWidth -
                                                                170.0))
                                                    .toDouble(),
                                                top: _rulerHeight +
                                                    _dragHud!.yPx,
                                                child: IgnorePointer(
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets
                                                            .symmetric(
                                                            horizontal: 6,
                                                            vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: _dragHud!.isWarning
                                                          ? const Color(
                                                                  0xFF7F1D1D)
                                                              .withAlpha(240)
                                                          : const Color(
                                                                  0xFF0F172A)
                                                              .withAlpha(238),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              4),
                                                      border: Border.all(
                                                        color: _dragHud!
                                                                .isWarning
                                                            ? const Color(
                                                                0xFFF87171)
                                                            : const Color(
                                                                0xFF38BDF8),
                                                        width: 0.9,
                                                      ),
                                                    ),
                                                    child: Text(
                                                      _dragHud!.text,
                                                      style: TextStyle(
                                                        fontSize: 9,
                                                        fontFamily: 'Consolas',
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: _dragHud!
                                                                .isWarning
                                                            ? const Color(
                                                                0xFFFECACA)
                                                            : Colors.white,
                                                      ),
                                                    ),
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
                                            // SMOOTH 60FPS ZERO-REBUILD PLAYHEAD (00:00 pixel-accurate!)
                                            Positioned.fill(
                                              child: ValueListenableBuilder<
                                                  double>(
                                                valueListenable:
                                                    _playheadSecNotifier,
                                                builder: (_, liveSec, __) {
                                                  final playheadX =
                                                      (liveSec * pps)
                                                          .clamp(0.0,
                                                              timelineWidth)
                                                          .toDouble();
                                                  return Stack(
                                                    clipBehavior: Clip.none,
                                                    children: [
                                                      Positioned(
                                                        left: playheadX - 10.0,
                                                        top: 0,
                                                        bottom: 0,
                                                        width: 20,
                                                        child: RepaintBoundary(
                                                          child: Column(
                                                            children: [
                                                              MouseRegion(
                                                                cursor:
                                                                    SystemMouseCursors
                                                                        .grab,
                                                                child:
                                                                    GestureDetector(
                                                                  behavior:
                                                                      HitTestBehavior
                                                                          .opaque,
                                                                  onHorizontalDragStart:
                                                                      (_) {
                                                                    _wasPlayingBeforeScrub =
                                                                        widget
                                                                            .isPlaying;
                                                                    if (widget
                                                                        .isPlaying) {
                                                                      widget
                                                                          .onPlayPause();
                                                                    }
                                                                    _scrubSec =
                                                                        _playheadSecNotifier
                                                                            .value;
                                                                  },
                                                                  onHorizontalDragUpdate:
                                                                      (d) {
                                                                    final base =
                                                                        _scrubSec ??
                                                                            _playheadSecNotifier
                                                                                .value;
                                                                    final nextSec = (base +
                                                                            (d.delta.dx /
                                                                                pps))
                                                                        .clamp(
                                                                            0.0,
                                                                            maxInteractiveSec)
                                                                        .toDouble();
                                                                    _scrubSec =
                                                                        nextSec;
                                                                    _playheadSecNotifier
                                                                            .value =
                                                                        nextSec;
                                                                    widget.onSeek(
                                                                        nextSec);
                                                                  },
                                                                  onHorizontalDragEnd:
                                                                      (_) {
                                                                    _scrubSec =
                                                                        null;
                                                                    if (_wasPlayingBeforeScrub) {
                                                                      _wasPlayingBeforeScrub =
                                                                          false;
                                                                      widget
                                                                          .onPlayPause();
                                                                    }
                                                                  },
                                                                  onHorizontalDragCancel:
                                                                      () {
                                                                    _scrubSec =
                                                                        null;
                                                                    if (_wasPlayingBeforeScrub) {
                                                                      _wasPlayingBeforeScrub =
                                                                          false;
                                                                      widget
                                                                          .onPlayPause();
                                                                    }
                                                                  },
                                                                  child:
                                                                      Container(
                                                                    width: 16,
                                                                    height: 15,
                                                                    alignment:
                                                                        Alignment
                                                                            .topCenter,
                                                                    child:
                                                                        Container(
                                                                      width: 12,
                                                                      height:
                                                                          12,
                                                                      decoration:
                                                                          BoxDecoration(
                                                                        color: th
                                                                            .accent,
                                                                        boxShadow: [
                                                                          BoxShadow(
                                                                            color:
                                                                                th.accent.withAlpha(120),
                                                                            blurRadius:
                                                                                6,
                                                                          ),
                                                                        ],
                                                                        borderRadius:
                                                                            const BorderRadius.only(
                                                                          topLeft:
                                                                              Radius.circular(2),
                                                                          topRight:
                                                                              Radius.circular(2),
                                                                          bottomLeft:
                                                                              Radius.circular(6),
                                                                          bottomRight:
                                                                              Radius.circular(6),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                              Expanded(
                                                                child:
                                                                    IgnorePointer(
                                                                  child:
                                                                      Container(
                                                                    width: 1.6,
                                                                    color: th
                                                                        .accent,
                                                                  ),
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  );
                                                },
                                              ),
                                            ),
                                            // FLOATING 60FPS ZERO-REBUILD PREMIERE PRO RAZOR BLADE CURSOR + LIVE CUT GUIDE LINE
                                            if (_activeTool ==
                                                _TimelineTool.razor)
                                              Positioned.fill(
                                                child: IgnorePointer(
                                                  child: RepaintBoundary(
                                                    child: ValueListenableBuilder<
                                                        ({
                                                          Offset pos,
                                                          double sec
                                                        })?>(
                                                      valueListenable:
                                                          _razorHoverNotifier,
                                                      builder:
                                                          (_, razorHover, __) {
                                                        if (razorHover ==
                                                            null) {
                                                          return const SizedBox
                                                              .shrink();
                                                        }
                                                        final isAll =
                                                            HardwareKeyboard
                                                                .instance
                                                                .isShiftPressed;
                                                        return Stack(
                                                          clipBehavior:
                                                              Clip.none,
                                                          children: [
                                                            Positioned(
                                                              left: razorHover
                                                                  .pos.dx
                                                                  .clamp(0.0,
                                                                      timelineWidth)
                                                                  .toDouble(),
                                                              top: _rulerHeight,
                                                              bottom: 0,
                                                              child: Container(
                                                                width: isAll
                                                                    ? 2.0
                                                                    : 1.3,
                                                                color: isAll
                                                                    ? const Color(
                                                                        0xFFFACC15)
                                                                    : const Color(
                                                                            0xFFEF4444)
                                                                        .withAlpha(
                                                                            220),
                                                              ),
                                                            ),
                                                            Positioned(
                                                              left: (razorHover
                                                                          .pos
                                                                          .dx -
                                                                      11.0)
                                                                  .clamp(
                                                                      0.0,
                                                                      math.max(
                                                                          0.0,
                                                                          timelineWidth -
                                                                              24.0))
                                                                  .toDouble(),
                                                              top: (razorHover
                                                                          .pos
                                                                          .dy -
                                                                      11.0)
                                                                  .clamp(
                                                                      _rulerHeight,
                                                                      9999.0)
                                                                  .toDouble(),
                                                              child: Row(
                                                                mainAxisSize:
                                                                    MainAxisSize
                                                                        .min,
                                                                children: [
                                                                  CustomPaint(
                                                                    size: const Size(
                                                                        22, 22),
                                                                    painter:
                                                                        _RazorCursorPainter(
                                                                      allTracks:
                                                                          isAll,
                                                                    ),
                                                                  ),
                                                                  Container(
                                                                    margin: const EdgeInsets
                                                                        .only(
                                                                        left:
                                                                            3),
                                                                    padding: const EdgeInsets
                                                                        .symmetric(
                                                                        horizontal:
                                                                            4,
                                                                        vertical:
                                                                            1),
                                                                    decoration:
                                                                        BoxDecoration(
                                                                      color: const Color(
                                                                              0xFF0F172A)
                                                                          .withAlpha(
                                                                              235),
                                                                      borderRadius:
                                                                          BorderRadius.circular(
                                                                              3),
                                                                      border:
                                                                          Border
                                                                              .all(
                                                                        color: isAll
                                                                            ? const Color(0xFFFACC15)
                                                                            : const Color(0xFFEF4444),
                                                                        width:
                                                                            0.8,
                                                                      ),
                                                                    ),
                                                                    child: Text(
                                                                      isAll
                                                                          ? 'ALL ${_formatSmpteTimecode(razorHover.sec)}'
                                                                          : _formatSmpteTimecode(
                                                                              razorHover.sec),
                                                                      style:
                                                                          const TextStyle(
                                                                        fontSize:
                                                                            8.5,
                                                                        fontFamily:
                                                                            'Consolas',
                                                                        fontWeight:
                                                                            FontWeight.bold,
                                                                        color: Colors
                                                                            .white,
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            ),
                                                          ],
                                                        );
                                                      },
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
                              );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                        _buildLiveAudioMeter(th),
                      ],
                    ),
                  ),

                  // PINNED BOTTOM HORIZONTAL SCROLLBAR (Premiere Pro Working Zoom-Handles + Double-Click Fit)
                  _buildProBottomScrollbar(th),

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
                _razorHoverNotifier.value = null;
                _isRazorOverTracksNotifier.value = false;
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
                      const SizedBox(height: 6),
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
                      const SizedBox(height: 6),
                      Divider(height: 1, color: Colors.white.withAlpha(14)),
                      const SizedBox(height: 6),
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

  /// Premiere Pro / DaVinci Resolve Bottom Scrollbar with Working Left/Right Zoom Handles
  Widget _buildProBottomScrollbar(StudioThemePalette th) {
    return RepaintBoundary(
      child: ValueListenableBuilder<({double ratio, double thumb})>(
        valueListenable: _scrollbarNotifier,
        builder: (context, sb, _) {
          return Container(
            height: 14,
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
                final trackW = sbConstraints.maxWidth.clamp(40.0, 6000.0);
                final thumbW = (trackW * sb.thumb).clamp(36.0, trackW);
                final maxLeft = math.max(0.0, trackW - thumbW);
                final thumbLeft = (sb.ratio * maxLeft).clamp(0.0, maxLeft);

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onDoubleTap: _fitTimelineToViewport,
                  onTapDown: (d) {
                    if (maxLeft <= 0) return;
                    _setHorizontalFromRatio(
                        (d.localPosition.dx - thumbW * 0.5) / maxLeft);
                  },
                  child: Stack(
                    children: [
                      Positioned(
                        left: thumbLeft,
                        top: 0,
                        bottom: 0,
                        width: thumbW,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.grab,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragUpdate: (d) {
                              if (maxLeft <= 0) return;
                              _setHorizontalFromRatio(
                                  (thumbLeft + d.delta.dx) / maxLeft);
                            },
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.white.withAlpha(64),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Tooltip(
                                    message: 'Drag to Zoom Timeline (Left Handle)',
                                    waitDuration:
                                        const Duration(milliseconds: 400),
                                    child: MouseRegion(
                                      cursor:
                                          SystemMouseCursors.resizeLeftRight,
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onHorizontalDragUpdate: (d) {
                                          final factor = (1.0 +
                                                  (d.delta.dx /
                                                      math.max<double>(40.0, thumbW)))
                                              .clamp(0.84, 1.18)
                                              .toDouble();
                                          _zoomByFactor(
                                            factor,
                                            anchorViewportX: _lastViewportWidth,
                                          );
                                        },
                                        child: Container(
                                          width: 11,
                                          height: double.infinity,
                                          alignment: Alignment.center,
                                          child: Container(
                                            width: 7,
                                            height: 7,
                                            decoration: BoxDecoration(
                                              color: th.bgPanel,
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                  color:
                                                      const Color(0xFF38BDF8),
                                                  width: 1.2),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Tooltip(
                                    message:
                                        'Drag to Zoom Timeline (Right Handle)',
                                    waitDuration:
                                        const Duration(milliseconds: 400),
                                    child: MouseRegion(
                                      cursor:
                                          SystemMouseCursors.resizeLeftRight,
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onHorizontalDragUpdate: (d) {
                                          final factor = (1.0 -
                                                  (d.delta.dx /
                                                      math.max<double>(40.0, thumbW)))
                                              .clamp(0.84, 1.18)
                                              .toDouble();
                                          _zoomByFactor(
                                            factor,
                                            anchorViewportX: 0.0,
                                          );
                                        },
                                        child: Container(
                                          width: 11,
                                          height: double.infinity,
                                          alignment: Alignment.center,
                                          child: Container(
                                            width: 7,
                                            height: 7,
                                            decoration: BoxDecoration(
                                              color: th.bgPanel,
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                  color:
                                                      const Color(0xFF38BDF8),
                                                  width: 1.2),
                                            ),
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
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  /// Premiere Pro-Style 60fps Live Stereo Audio dB Level Meter with Peak Hold!
  Widget _buildLiveAudioMeter(StudioThemePalette th) {
    Widget bar(double level, double peakHold) {
      return Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 1),
          decoration: BoxDecoration(
            color: const Color(0xFF070B14),
            borderRadius: BorderRadius.circular(1.5),
            border: Border.all(color: Colors.white.withAlpha(14), width: 0.5),
          ),
          child: LayoutBuilder(
            builder: (_, c) {
              final h = c.maxHeight;
              final double peakBottom = (peakHold.clamp(0.0, 1.0) * h)
                  .clamp(0.0, math.max<double>(0.0, h - 2.0))
                  .toDouble();
              return Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  FractionallySizedBox(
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
                  if (peakHold > 0.04)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: peakBottom,
                      child: Container(
                        height: 1.8,
                        color: peakHold > 0.88
                            ? const Color(0xFFEF4444)
                            : const Color(0xFFFACC15),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: ValueListenableBuilder<double>(
        valueListenable: _playheadSecNotifier,
        builder: (_, currentSec, __) {
          final baseLevel = _sampleLiveAudioLevel(currentSec);
          final wobble = widget.isPlaying
              ? (math.sin(currentSec * 27.0) * 0.045)
              : 0.0;
          final leftLvl =
              (baseLevel > 0.01 ? (baseLevel + wobble) : 0.0).clamp(0.0, 1.0);
          final rightLvl =
              (baseLevel > 0.01 ? (baseLevel - wobble) : 0.0).clamp(0.0, 1.0);

          if (widget.isPlaying) {
            _peakHoldLeft = math.max<double>(
                leftLvl.toDouble(),
                (_peakHoldLeft - 0.012).clamp(0.0, 1.0).toDouble());
            _peakHoldRight = math.max<double>(
                rightLvl.toDouble(),
                (_peakHoldRight - 0.012).clamp(0.0, 1.0).toDouble());
          } else {
            _peakHoldLeft = 0.0;
            _peakHoldRight = 0.0;
          }

          return Tooltip(
            message: 'Live Stereo Audio Level Meter (L / R + Peak Hold)',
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
                        bar(leftLvl, _peakHoldLeft),
                        bar(rightLvl, _peakHoldRight),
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
        },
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
    VoidCallback? onDoubleTap,
  }) {
    final badgeBg = isSelected
        ? const Color(0xFF2563EB)
        : color.withAlpha(isLocked ? 22 : 42);
    final badgeFg = isSelected
        ? Colors.white
        : (isLocked ? Colors.white38 : color);

    // Read custom label using the EXACT track ID key (C1, V2, V1, A1, A2)
    final String customLabel = widget.trackLabels[tag] ?? '';
    final String trimmedLabel = customLabel.trim();
    final bool hasLabel = trimmedLabel.isNotEmpty;

    // Two-line layout needs 11px controls + 1px gap + 10px label = 22px,
    // which is available at the default 26px track height (24px inner) and
    // the 24px caption height (22px inner). Below that, show the name inline.
    final bool twoLineLabel = hasLabel && height >= 24.0;
    final bool inlineLabel = hasLabel && !twoLineLabel;

    const String renameHint = 'Double-click or right-click to rename';
    const TextStyle nameStyle = TextStyle(
      fontSize: 10.0,
      fontWeight: FontWeight.w600,
      height: 1.0,
      color: Color(0xFFF8FAFC),
    );

    // Lock icon: size 12, zero padding
    final Widget lockButton = onToggleLock != null
        ? Tooltip(
            message: isLocked ? 'Unlock $tag' : 'Lock $tag',
            child: InkWell(
              onTap: onToggleLock,
              child: Padding(
                padding: EdgeInsets.zero,
                child: Icon(
                  isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                  size: 12,
                  color: isLocked ? Colors.amberAccent : Colors.white30,
                ),
              ),
            ),
          )
        : const SizedBox.shrink();

    // Right controls: Eye (size 11) for video tracks, M/S buttons for audio tracks
    final Widget rightControls;
    if (isAudioTrack) {
      // M and S buttons: each 14x11, fontSize 7.5, gap 2
      final Widget mBtn = Tooltip(
        message: isMuted ? 'Unmute $tag' : 'Mute Track $tag',
        child: InkWell(
          onTap: onToggleMute,
          borderRadius: BorderRadius.circular(3),
          child: Container(
            width: 14,
            height: 11,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isMuted
                  ? const Color(0xFFEF4444)
                  : Colors.white.withAlpha(12),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              'M',
              style: const TextStyle(
                fontSize: 7.5,
                height: 1.0,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ),
      );
      final Widget sBtn = Tooltip(
        message: isSolo ? 'Unsolo $tag' : 'Solo Track $tag',
        child: InkWell(
          onTap: onToggleSolo,
          borderRadius: BorderRadius.circular(3),
          child: Container(
            width: 14,
            height: 11,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isSolo
                  ? const Color(0xFFFACC15)
                  : Colors.white.withAlpha(12),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              'S',
              style: const TextStyle(
                fontSize: 7.5,
                height: 1.0,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ),
      );
      rightControls = Row(
        mainAxisSize: MainAxisSize.min,
        children: [mBtn, const SizedBox(width: 2), sBtn],
      );
    } else if (onToggleEye != null) {
      // Eye icon: size 11
      rightControls = Tooltip(
        message: isVisible ? 'Hide $tag' : 'Show $tag',
        child: InkWell(
          onTap: onToggleEye,
          child: Padding(
            padding: EdgeInsets.zero,
            child: Icon(
              isVisible
                  ? Icons.visibility_rounded
                  : Icons.visibility_off_rounded,
              size: 11,
              color: isVisible ? Colors.white70 : Colors.white24,
            ),
          ),
        ),
      );
    } else {
      rightControls = const SizedBox.shrink();
    }

    final Widget badge = Tooltip(
      message: hasLabel
          ? '$tag — $trimmedLabel\n$renameHint'
          : '$tag · $renameHint',
      waitDuration: const Duration(milliseconds: 600),
      child: GestureDetector(
        onDoubleTap: onDoubleTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          decoration: BoxDecoration(
            color: badgeBg,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF60A5FA)
                  : color.withAlpha(90),
              width: 0.7,
            ),
          ),
          child: Text(
            tag,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            style: TextStyle(
              fontSize: 8.0,
              fontWeight: FontWeight.w700,
              height: 1.0,
              color: badgeFg,
            ),
          ),
        ),
      ),
    );

    final Widget labelText = GestureDetector(
      onDoubleTap: onDoubleTap,
      behavior: HitTestBehavior.opaque,
      child: Tooltip(
        message: '$trimmedLabel\n$renameHint',
        waitDuration: const Duration(milliseconds: 600),
        child: SizedBox(
          width: double.infinity,
          child: Text(
            trimmedLabel,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: nameStyle,
          ),
        ),
      ),
    );

    final Widget content;
    if (twoLineLabel) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // TOP ROW: Badge on left + Eye or M/S on right
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [badge, const Spacer(), rightControls],
          ),
          const SizedBox(height: 1),
          // BOTTOM ROW: Full-width readable custom label
          Flexible(child: labelText),
        ],
      );
    } else if (inlineLabel) {
      // Very short tracks: show the custom name in place of the ID badge.
      content = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: labelText),
          const SizedBox(width: 2),
          rightControls,
        ],
      );
    } else {
      content = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [badge, const Spacer(), rightControls],
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      onSecondaryTapUp: (details) => _showTrackHeaderContextMenu(
        trackId: tag,
        currentLabel: trimmedLabel,
        globalPosition: details.globalPosition,
      ),
      child: Container(
        width: _trackHeaderWidth,
        clipBehavior: Clip.hardEdge,
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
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
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            lockButton,
            const SizedBox(width: 3),
            Expanded(child: content),
          ],
        ),
      ),
    );
  }

  Future<void> _showTrackHeaderContextMenu({
    required String trackId,
    required String currentLabel,
    required Offset globalPosition,
  }) async {
    if (widget.onTrackRenamed == null) return;
    final hasLabel = currentLabel.trim().isNotEmpty;
    final choice = await showMenu<String>(
      context: context,
      color: const Color(0xFF151E32),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.white.withAlpha(28)),
      ),
      position: RelativeRect.fromLTRB(
        globalPosition.dx,
        globalPosition.dy,
        globalPosition.dx + 1,
        globalPosition.dy + 1,
      ),
      items: [
        PopupMenuItem<String>(
          value: 'rename',
          child: Row(children: [
            const Icon(
              Icons.drive_file_rename_outline_rounded,
              size: 15,
              color: Color(0xFF60A5FA),
            ),
            const SizedBox(width: 8),
            Text(
              'Rename Track $trackId…',
              style: const TextStyle(fontSize: 12),
            ),
          ]),
        ),
        if (hasLabel)
          PopupMenuItem<String>(
            value: 'reset',
            child: Row(children: [
              const Icon(
                Icons.restart_alt_rounded,
                size: 15,
                color: Color(0xFFF97316),
              ),
              const SizedBox(width: 8),
              Text(
                'Reset to $trackId',
                style: const TextStyle(fontSize: 12),
              ),
            ]),
          ),
      ],
    );
    if (!mounted || choice == null) return;
    if (choice == 'rename') {
      await _showTrackRenameDialog(trackId);
    } else if (choice == 'reset') {
      widget.onTrackRenamed?.call(trackId, '');
    }
  }

  Future<void> _showTrackRenameDialog(String trackId) async {
    if (!mounted || widget.onTrackRenamed == null) return;
    final currentLabel = widget.trackLabels[trackId] ?? '';
    final ctrl = TextEditingController(text: currentLabel);
    ctrl.selection = TextSelection(
      baseOffset: 0,
      extentOffset: ctrl.text.length,
    );
    final result = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('Rename Track $trackId'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              maxLength: 32,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: 'e.g. Main Footage, Voiceover, SFX',
                helperText:
                    'Leave empty to restore the default name ($trackId)',
                counterText: '',
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (v) => Navigator.of(dialogCtx).pop(v.trim()),
            ),
          ],
        ),
        actions: [
          if (currentLabel.trim().isNotEmpty)
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(''),
              child: const Text('Reset'),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(null),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null) {
      widget.onTrackRenamed?.call(trackId, result);
    }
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
              if (_isVisibleInViewport(cap.startSec, cap.endSec, pps,
                  itemId: cap.id))
                () {
                  final isMultiSelected =
                      _multiSelectedExtraCaptionIds.contains(cap.id);
                  final isSelected =
                      cap.id == widget.selectedCaptionId || isMultiSelected;
                  final leftPx = (cap.startSec * pps).clamp(0.0, timelineWidth);
                  final widthPx =
                      (cap.durationSec * pps).clamp(16.0, timelineWidth);
                  final allowDrag = !isLocked &&
                      _activeTool != _TimelineTool.hand &&
                      _activeTool != _TimelineTool.razor;
                  final showHandles = widthPx >= 30 && allowDrag;

                  return Positioned(
                    left: leftPx,
                    top: 2,
                    bottom: 2,
                    width: widthPx,
                    child: MouseRegion(
                      cursor: _activeTool == _TimelineTool.razor
                          ? SystemMouseCursors.none
                          : _activeTool == _TimelineTool.hand
                              ? (_isHandPanning
                                  ? SystemMouseCursors.grabbing
                                  : SystemMouseCursors.grab)
                              : _activeTool == _TimelineTool.type
                                  ? SystemMouseCursors.text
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
                          if (_activeTool == _TimelineTool.type) {
                            widget.onAddTextAtTime?.call(
                                cap.startSec + (d.localPosition.dx / pps));
                            setState(() => _activeTool = _TimelineTool.select);
                            return;
                          }
                          if (_activeTool == _TimelineTool.trackForward) {
                            _selectAllForwardFrom(cap.startSec);
                            return;
                          }
                          if (!isLocked &&
                              (HardwareKeyboard.instance.isShiftPressed ||
                                  HardwareKeyboard.instance.isControlPressed)) {
                            setState(() {
                              if (isMultiSelected) {
                                _multiSelectedExtraCaptionIds.remove(cap.id);
                              } else {
                                _multiSelectedExtraCaptionIds.add(cap.id);
                              }
                            });
                          } else {
                            _clearMultiSelection();
                            widget.onSelectExtraCaption?.call(track.id, cap);
                            widget.onSeek(cap.startSec + 0.05);
                          }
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
                                          fontSize: 12,
                                          color: Colors.redAccent)),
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
                          if (!mounted || choice == null) return;
                          if (choice == 'jump') {
                            widget.onSeek(cap.startSec + 0.05);
                          } else if (widget.isProcessing) {
                            return;
                          } else if (choice == 'delete_cap') {
                            widget.onDeleteExtraCaption?.call(track.id, cap);
                          } else if (choice == 'delete_track') {
                            widget.onDeleteExtraCaptionTrack?.call(track.id);
                          }
                        },
                        onHorizontalDragStart: allowDrag
                            ? (_) {
                                _activeInteractingItemId = cap.id;
                                _dragRawStartSec = cap.startSec;
                                widget.onInteractionStart?.call();
                              }
                            : null,
                        onHorizontalDragUpdate: allowDrag
                            ? (d) {
                                if (_isTrackpadPanZooming) return;
                                final deltaSec = d.delta.dx / pps;
                                if (isMultiSelected &&
                                    _totalMultiSelected > 1) {
                                  _shiftAllMultiSelected(deltaSec);
                                  return;
                                }
                                final dur = cap.durationSec;
                                _dragRawStartSec =
                                    ((_dragRawStartSec ?? cap.startSec) +
                                            deltaSec)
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
                              }
                            : null,
                        onHorizontalDragEnd: allowDrag
                            ? (_) {
                                _clearSnapLine();
                                widget.onInteractionEnd?.call();
                              }
                            : null,
                        onHorizontalDragCancel: allowDrag
                            ? () {
                                _clearSnapLine();
                                widget.onInteractionEnd?.call();
                              }
                            : null,
                        child: Container(
                          decoration: BoxDecoration(
                            color: isVisible
                                ? (isMultiSelected
                                    ? const Color(0xFF06B6D4).withAlpha(140)
                                    : accent.withAlpha(isSelected ? 120 : 48))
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
                              if (showHandles)
                                MouseRegion(
                                  cursor: SystemMouseCursors.resizeLeftRight,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onHorizontalDragStart: (_) {
                                      _activeInteractingItemId = cap.id;
                                      _trimRawEdgeSec = cap.startSec;
                                      _rippleInitEndSec = cap.endSec;
                                      _rippleRawDeltaSec = 0.0;
                                      _rippleAppliedDeltaSec = 0.0;
                                      widget.onInteractionStart?.call();
                                    },
                                    onHorizontalDragUpdate: (d) {
                                      if (_isTrackpadPanZooming) return;
                                      if (_activeTool ==
                                          _TimelineTool.rippleEdit) {
                                        _applyCaptionLeftRipple(
                                          cap: cap,
                                          dx: d.delta.dx,
                                          pps: pps,
                                        );
                                        return;
                                      }
                                      _trimRawEdgeSec =
                                          ((_trimRawEdgeSec ?? cap.startSec) +
                                                  (d.delta.dx / pps))
                                              .clamp(0.0, 99999.0)
                                              .toDouble();
                                      final nextStart = _snapTime(
                                        _trimRawEdgeSec!,
                                        ignoreId: cap.id,
                                      );
                                      if (cap.endSec - nextStart >= 0.25) {
                                        cap.startSec = nextStart;
                                        widget.onLayerChanged();
                                      }
                                    },
                                    onHorizontalDragEnd: (_) {
                                      _clearSnapLine();
                                      widget.onInteractionEnd?.call();
                                    },
                                    onHorizontalDragCancel: () {
                                      _clearSnapLine();
                                      widget.onInteractionEnd?.call();
                                    },
                                    child: Container(
                                      width: 6,
                                      height: double.infinity,
                                      alignment: Alignment.centerLeft,
                                      color: Colors.transparent,
                                      child: Container(
                                        width: _activeTool ==
                                                _TimelineTool.rippleEdit
                                            ? 4
                                            : 3,
                                        height: double.infinity,
                                        color: _activeTool ==
                                                _TimelineTool.rippleEdit
                                            ? const Color(0xFFF59E0B)
                                            : Colors.white.withAlpha(
                                                isSelected ? 185 : 55),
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
                              if (showHandles)
                                MouseRegion(
                                  cursor: SystemMouseCursors.resizeLeftRight,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onHorizontalDragStart: (_) {
                                      _activeInteractingItemId = cap.id;
                                      _trimRawEdgeSec = cap.endSec;
                                      widget.onInteractionStart?.call();
                                    },
                                    onHorizontalDragUpdate: (d) {
                                      if (_isTrackpadPanZooming) return;
                                      _trimRawEdgeSec =
                                          ((_trimRawEdgeSec ?? cap.endSec) +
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
                                        if (delta.abs() < 0.0001) return;
                                        cap.endSec = nextEnd;
                                        if (_activeTool ==
                                            _TimelineTool.rippleEdit) {
                                          widget.onRippleShift?.call(
                                            oldEnd,
                                            delta,
                                            excludeCaptionId: cap.id,
                                          );
                                        }
                                        widget.onLayerChanged();
                                      }
                                    },
                                    onHorizontalDragEnd: (_) {
                                      _clearSnapLine();
                                      widget.onInteractionEnd?.call();
                                    },
                                    onHorizontalDragCancel: () {
                                      _clearSnapLine();
                                      widget.onInteractionEnd?.call();
                                    },
                                    child: Container(
                                      width: 6,
                                      height: double.infinity,
                                      alignment: Alignment.centerRight,
                                      color: Colors.transparent,
                                      child: Container(
                                        width: _activeTool ==
                                                _TimelineTool.rippleEdit
                                            ? 4
                                            : 3,
                                        height: double.infinity,
                                        color: _activeTool ==
                                                _TimelineTool.rippleEdit
                                            ? const Color(0xFFF59E0B)
                                            : Colors.white.withAlpha(
                                                isSelected ? 185 : 55),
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
              if (_isVisibleInViewport(cap.startSec, cap.endSec, pps,
                  itemId: cap.id))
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
    final allowDrag = !isLocked &&
        _activeTool != _TimelineTool.hand &&
        _activeTool != _TimelineTool.razor;
    final showHandles = widthPx >= 30 && allowDrag;

    return Positioned(
      left: leftPx,
      top: 2,
      bottom: 2,
      width: widthPx,
      child: MouseRegion(
        cursor: _activeTool == _TimelineTool.razor
            ? SystemMouseCursors.none
            : _activeTool == _TimelineTool.hand
                ? (_isHandPanning
                    ? SystemMouseCursors.grabbing
                    : SystemMouseCursors.grab)
                : _activeTool == _TimelineTool.type
                    ? SystemMouseCursors.text
                    : (isLocked
                        ? SystemMouseCursors.forbidden
                        : SystemMouseCursors.grab),
        child: GestureDetector(
          onTapUp: (d) {
            if (_activeTool == _TimelineTool.razor && !isLocked) {
              final cutSec =
                  _snapRazorTime(cap.startSec + (d.localPosition.dx / pps));
              widget.onRazorSplitAt?.call(
                cutSec,
                targetCaptionId: cap.id,
                cutAllTracks: HardwareKeyboard.instance.isShiftPressed,
              );
              return;
            }
            if (_activeTool == _TimelineTool.type) {
              widget.onAddTextAtTime
                  ?.call(cap.startSec + (d.localPosition.dx / pps));
              setState(() => _activeTool = _TimelineTool.select);
              return;
            }
            if (_activeTool == _TimelineTool.trackForward) {
              _selectAllForwardFrom(cap.startSec);
              return;
            }
            if (!isLocked &&
                (HardwareKeyboard.instance.isShiftPressed ||
                    HardwareKeyboard.instance.isControlPressed)) {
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
          onHorizontalDragStart: allowDrag
              ? (_) {
                  _activeInteractingItemId = cap.id;
                  _dragRawStartSec = cap.startSec;
                  widget.onInteractionStart?.call();
                }
              : null,
          onHorizontalDragUpdate: allowDrag
              ? (d) {
                  if (_isTrackpadPanZooming) return;
                  final deltaSec = d.delta.dx / pps;
                  if (isMultiSelected && _totalMultiSelected > 1) {
                    _shiftAllMultiSelected(deltaSec);
                    return;
                  }
                  final dur = cap.durationSec;
                  _dragRawStartSec =
                      ((_dragRawStartSec ?? cap.startSec) + deltaSec)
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
                }
              : null,
          onHorizontalDragEnd: allowDrag
              ? (_) {
                  _clearSnapLine();
                  widget.onInteractionEnd?.call();
                }
              : null,
          onHorizontalDragCancel: allowDrag
              ? () {
                  _clearSnapLine();
                  widget.onInteractionEnd?.call();
                }
              : null,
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
                if (showHandles)
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeLeftRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: (_) {
                        _activeInteractingItemId = cap.id;
                        _trimRawEdgeSec = cap.startSec;
                        _rippleInitEndSec = cap.endSec;
                        _rippleRawDeltaSec = 0.0;
                        _rippleAppliedDeltaSec = 0.0;
                        widget.onInteractionStart?.call();
                      },
                      onHorizontalDragUpdate: (d) {
                        if (_isTrackpadPanZooming) return;
                        if (_activeTool == _TimelineTool.rippleEdit) {
                          _applyCaptionLeftRipple(
                            cap: cap,
                            dx: d.delta.dx,
                            pps: pps,
                          );
                          return;
                        }
                        _trimRawEdgeSec = ((_trimRawEdgeSec ?? cap.startSec) +
                                (d.delta.dx / pps))
                            .clamp(0.0, 99999.0)
                            .toDouble();
                        final nextStart = _snapTime(
                          _trimRawEdgeSec!,
                          ignoreId: cap.id,
                        );
                        if (cap.endSec - nextStart >= 0.25) {
                          cap.startSec = nextStart;
                          widget.onLayerChanged();
                        }
                      },
                      onHorizontalDragEnd: (_) {
                        _clearSnapLine();
                        widget.onInteractionEnd?.call();
                      },
                      onHorizontalDragCancel: () {
                        _clearSnapLine();
                        widget.onInteractionEnd?.call();
                      },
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
                if (showHandles)
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeLeftRight,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: (_) {
                        _activeInteractingItemId = cap.id;
                        _trimRawEdgeSec = cap.endSec;
                        widget.onInteractionStart?.call();
                      },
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
                          if (delta.abs() < 0.0001) return;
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
                      onHorizontalDragEnd: (_) {
                        _clearSnapLine();
                        widget.onInteractionEnd?.call();
                      },
                      onHorizontalDragCancel: () {
                        _clearSnapLine();
                        widget.onInteractionEnd?.call();
                      },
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
                shadows: [Shadow(color: Colors.white, blurRadius: 3)],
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
    String leftClipId,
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
    if (!mounted || choice == null || widget.isProcessing) return;
    if (choice == 'edit') {
      widget.onSelectCutTransition?.call(leftClipId);
    } else if (choice == 'remove') {
      widget.onRemoveCutTransition?.call(leftClipId);
    } else if (choice.startsWith('set_')) {
      widget.onDropCutTransition?.call(leftClipId, choice.substring(4));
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
      final leftClipId = clipA.id;
      final gapSec = clipB.startSec - clipA.endSec;
      final assignedRaw = widget.cutTransitionsByClipId[leftClipId];
      final hasAssigned =
          assignedRaw != null && assignedRaw.isNotEmpty && assignedRaw != 'none';
      if (gapSec > 2.5 && !hasAssigned) continue;
      final seamSec =
          (gapSec >= -0.2 && gapSec <= 2.5)
              ? ((clipA.endSec + clipB.startSec) / 2.0)
              : clipA.endSec;
      if (!_isVisibleInViewport(seamSec - 1.0, seamSec + 1.0, pps)) continue;
      final seamX = (seamSec * pps).clamp(0.0, timelineWidth).toDouble();
      final cutDur = widget.cutDurationsByClipId[leftClipId] ?? 1.0;
      final isSelectedCut =
          widget.selectedCutClipId == leftClipId && hasAssigned;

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
                widget.onDropCutTransition?.call(leftClipId, trId);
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
                      widget.onSelectCutTransition?.call(leftClipId);
                      widget.onSeek((seamSec - 1.2).clamp(0.0, 359999.0).toDouble());
                    },
                    onSecondaryTapUp: (d) => _showCutTransitionContextMenu(
                      context,
                      d.globalPosition,
                      i,
                      leftClipId,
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

  /// Optional filmstrip thumbnail backdrop behind V1 video clip labels (Premiere/DaVinci style)
  Widget? _buildClipFilmstrip(VideoClipItem clip, double widthPx) {
    final providerFn = widget.onGetClipThumbnail;
    if (providerFn == null || _trackHeight < 32.0 || widthPx < 44.0) {
      return null;
    }
    final thumbW = (_trackHeight * 1.45).clamp(32.0, 72.0);
    final count = (widthPx / thumbW).ceil().clamp(1, 14);
    final sp = _safeClipSpeed(clip);
    return IgnorePointer(
      child: Opacity(
        opacity: 0.32,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (int i = 0; i < count; i++)
              () {
                final sampleSec = clip.trimStartSec +
                    ((i + 0.5) / count) * (clip.durationSec * sp);
                final img = providerFn(clip, sampleSec);
                return Expanded(
                  child: img != null
                      ? Image(
                          image: img,
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.low,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        )
                      : const SizedBox.shrink(),
                );
              }(),
          ],
        ),
      ),
    );
  }

  Widget _buildVideoClipBlock(
    BuildContext context,
    VideoClipItem clip,
    double timelineWidth,
    double pps,
  ) {
    final isLocked = _isClipLockedForEdit(clip);
    final isMultiSelected = _multiSelectedClipIds.contains(clip.id);
    final isSelected = (clip.id == widget.selectedClipId &&
            widget.selectedClipTarget == 'video') ||
        isMultiSelected;
    final leftPx = (clip.startSec * pps).clamp(0.0, timelineWidth).toDouble();
    final widthPx =
        (clip.durationSec * pps).clamp(24.0, timelineWidth).toDouble();
    final sp = _safeClipSpeed(clip);
    final hasSpeed = (sp - 1.0).abs() > 0.05;
    final isImgClip = FFmpegService.isImageFile(clip.path);
    final clipAccent =
        isImgClip ? const Color(0xFF38BDF8) : StudioTheme.current.accent;
    final allowDrag = !isLocked &&
        _activeTool != _TimelineTool.hand &&
        _activeTool != _TimelineTool.razor;
    final showHandles = widthPx >= 30 && allowDrag;

    // Cache EffectsStore lookup once per build instead of 7x
    final clipFx = EffectsStore.of(clip.id);
    final hasActiveFx = clipFx.keyframes.isNotEmpty ||
        clipFx.blurStrength > 0.1 ||
        clipFx.maskType != 'none';
    final filmstrip = !isImgClip ? _buildClipFilmstrip(clip, widthPx) : null;
    final vDragOff = _vDragOffsetFor(clip.id);

    return Positioned(
      left: leftPx,
      top: 2 + vDragOff,
      bottom: 2 - vDragOff,
      width: widthPx,
      child: MouseRegion(
        cursor: _activeTool == _TimelineTool.razor
            ? SystemMouseCursors.none
            : _activeTool == _TimelineTool.hand
                ? (_isHandPanning
                    ? SystemMouseCursors.grabbing
                    : SystemMouseCursors.grab)
                : _activeTool == _TimelineTool.type
                    ? SystemMouseCursors.text
                    : (isLocked
                        ? SystemMouseCursors.forbidden
                        : SystemMouseCursors.grab),
        child: GestureDetector(
          onTapUp: (d) {
            if (_activeTool == _TimelineTool.razor && !isLocked) {
              final cutSec =
                  _snapRazorTime(clip.startSec + (d.localPosition.dx / pps));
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
              widget.onAddTextAtTime
                  ?.call(clip.startSec + (d.localPosition.dx / pps));
              setState(() => _activeTool = _TimelineTool.select);
              return;
            }
            if (!isLocked &&
                (HardwareKeyboard.instance.isShiftPressed ||
                    HardwareKeyboard.instance.isControlPressed)) {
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
          onPanStart: allowDrag
              ? (_) {
                  _activeInteractingItemId = clip.id;
                  _verticalDragAccum = 0.0;
                  _beginVerticalDrag(clip.id);
                  _dragRawStartSec = clip.startSec;
                  _dragInitStartSec = clip.startSec;
                  widget.onInteractionStart?.call();
                  if (HardwareKeyboard.instance.isAltPressed &&
                      widget.onAltDuplicateClip != null) {
                    widget.onAltDuplicateClip!(clip);
                  }
                }
              : null,
          onPanUpdate: allowDrag
              ? (d) {
                  if (_isTrackpadPanZooming) return;
                  final isGroupDrag =
                      isMultiSelected && _totalMultiSelected > 1;
                  if (d.delta.dx.abs() > 0.01) {
                    final deltaSec = d.delta.dx / pps;
                    if (isGroupDrag) {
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
                      final overlap = _detectV1Overlap(clip);
                      final moved = clip.startSec - _dragInitStartSec;
                      _overlapWarningSpan = overlap;
                      _dragHud = (
                        xPx: clip.startSec * pps,
                        yPx: 4,
                        text: overlap != null
                            ? 'OVERLAP • ${_formatSmpteTimecode(clip.startSec)}'
                            : '${_formatSmpteTimecode(clip.startSec)} (${moved >= 0 ? "+" : ""}${moved.toStringAsFixed(2)}s)',
                        isWarning: overlap != null,
                      );
                      _notifyDragChanged();
                    }
                  }
                  if (!isGroupDrag) {
                    final vStep = _updateVerticalDrag(
                      d.delta,
                      minSteps: -13,
                      maxSteps: 0,
                    );
                    if (vStep != 0) {
                      _activeSnapLineX = null;
                      _overlapWarningSpan = null;
                      _dragHud = (
                        xPx: clip.startSec * pps,
                        yPx: 4,
                        text: '⇅ Drop → ${_vTrackLabel(1 - vStep)}',
                        isWarning: false,
                      );
                    }
                    if (mounted) setState(() {});
                  }
                }
              : null,
          onPanEnd: allowDrag
              ? (_) {
                  _verticalDragAccum = 0.0;
                  final isGroupDrag =
                      isMultiSelected && _totalMultiSelected > 1;
                  final steps = _vDragSteps;
                  _endVerticalDrag();
                  widget.onLayerChanged();
                  if (!isGroupDrag && steps < 0) {
                    _overlapWarningSpan = null;
                    _commitV1VideoTrackDrag(clip, steps);
                  } else if (!isGroupDrag) {
                    _resolveV1OverlapOnDrop(clip);
                  }
                  _clearSnapLine();
                  widget.onInteractionEnd?.call();
                }
              : null,
          onPanCancel: allowDrag
              ? () {
                  _verticalDragAccum = 0.0;
                  _endVerticalDrag();
                  widget.onLayerChanged();
                  _clearSnapLine();
                  widget.onInteractionEnd?.call();
                }
              : null,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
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
                  if (filmstrip != null) filmstrip,
                  Row(
                    children: [
                      if (showHandles)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragStart: (_) {
                              _activeInteractingItemId = clip.id;
                              _trimRawEdgeSec = clip.startSec;
                              _rippleInitEndSec = clip.endSec;
                              _rippleInitSourceOffset = clip.trimStartSec;
                              _rippleRawDeltaSec = 0.0;
                              _rippleAppliedDeltaSec = 0.0;
                              widget.onInteractionStart?.call();
                            },
                            onHorizontalDragUpdate: (d) {
                              if (_isTrackpadPanZooming) return;
                              if (_activeTool == _TimelineTool.rippleEdit) {
                                _applyVideoClipLeftRipple(
                                  clip: clip,
                                  dx: d.delta.dx,
                                  pps: pps,
                                  isImgClip: isImgClip,
                                );
                                return;
                              }
                              final trimIsRealVideo =
                                  !isImgClip && clip.sourceDurationSec < 10000.0;
                              final maxTimelineDur = trimIsRealVideo
                                  ? (clip.sourceDurationSec / sp)
                                  : clip.sourceDurationSec;
                              final trimMinEdge = trimIsRealVideo
                                  ? math.max(
                                      0.0, clip.startSec - (clip.trimStartSec / sp))
                                  : 0.0;
                              final trimMaxEdge =
                                  math.max(trimMinEdge, clip.endSec - 0.4);
                              _trimRawEdgeSec =
                                  ((_trimRawEdgeSec ?? clip.startSec) +
                                          (d.delta.dx / pps))
                                      .clamp(trimMinEdge, trimMaxEdge)
                                      .toDouble();
                              final snappedStart =
                                  _snapTime(_trimRawEdgeSec!, ignoreId: clip.id)
                                      .clamp(trimMinEdge, trimMaxEdge)
                                      .toDouble();
                              final actualDelta = snappedStart - clip.startSec;
                              if (actualDelta.abs() < 0.0001) return;
                              final nextDur = clip.durationSec - actualDelta;
                              final nextTrim = trimIsRealVideo
                                  ? (clip.trimStartSec + actualDelta * sp)
                                  : 0.0;
                              if (nextDur >= 0.4 &&
                                  nextDur <= maxTimelineDur + 0.001 &&
                                  nextTrim >= -0.001 &&
                                  snappedStart >= 0.0) {
                                clip.startSec = snappedStart;
                                if (trimIsRealVideo) {
                                  clip.trimStartSec = nextTrim
                                      .clamp(0.0, clip.sourceDurationSec)
                                      .toDouble();
                                }
                                clip.durationSec = nextDur;
                                _dragHud = (
                                  xPx: clip.startSec * pps,
                                  yPx: 4,
                                  text:
                                      'IN ${_formatSmpteTimecode(clip.startSec)} • DUR ${clip.durationSec.toStringAsFixed(2)}s',
                                  isWarning: false,
                                );
                                widget.onLayerChanged();
                              }
                            },
                            onHorizontalDragEnd: (_) {
                              _clearSnapLine();
                              widget.onInteractionEnd?.call();
                            },
                            onHorizontalDragCancel: () {
                              _clearSnapLine();
                              widget.onInteractionEnd?.call();
                            },
                            child: Container(
                              width: 7,
                              height: double.infinity,
                              alignment: Alignment.centerLeft,
                              color: Colors.transparent,
                              child: Container(
                                width: _activeTool == _TimelineTool.rippleEdit
                                    ? 4
                                    : 3,
                                height: double.infinity,
                                color: _activeTool == _TimelineTool.rippleEdit
                                    ? const Color(0xFFF59E0B)
                                    : Colors.white
                                        .withAlpha(isSelected ? 200 : 70),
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
                              color: Colors.white,
                              shadows: [
                                Shadow(color: Colors.black54, blurRadius: 2),
                              ]),
                        ),
                      ),
                      if (widthPx >= 64)
                        Container(
                          margin: const EdgeInsets.only(right: 4),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 3.5, vertical: 0.5),
                          decoration: BoxDecoration(
                            color: hasActiveFx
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
                              color:
                                  hasActiveFx ? Colors.black : Colors.white54,
                            ),
                          ),
                        ),
                      if (hasSpeed && widthPx >= 75)
                        Container(
                          margin: const EdgeInsets.only(right: 4),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 0.5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFA855F7).withAlpha(180),
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Text(
                            '${sp.toStringAsFixed(1)}x',
                            style: const TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.bold,
                                color: Colors.white),
                          ),
                        ),
                      if (showHandles)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragStart: (_) {
                              _activeInteractingItemId = clip.id;
                              _trimRawEdgeSec = clip.endSec;
                              widget.onInteractionStart?.call();
                            },
                            onHorizontalDragUpdate: (d) {
                              if (_isTrackpadPanZooming) return;
                              final trimIsRealVideo =
                                  !isImgClip && clip.sourceDurationSec < 10000.0;
                              final maxDur = trimIsRealVideo
                                  ? ((clip.sourceDurationSec -
                                              clip.trimStartSec) /
                                          sp)
                                      .clamp(0.4, 99999.0)
                                      .toDouble()
                                  : math.max(0.4, clip.sourceDurationSec);
                              _trimRawEdgeSec =
                                  ((_trimRawEdgeSec ?? clip.endSec) +
                                          (d.delta.dx / pps))
                                      .clamp(clip.startSec + 0.4,
                                          clip.startSec + maxDur)
                                      .toDouble();
                              final snappedEnd =
                                  _snapTime(_trimRawEdgeSec!, ignoreId: clip.id);
                              final oldEnd = clip.endSec;
                              final nextDur = (snappedEnd - clip.startSec)
                                  .clamp(0.4, maxDur)
                                  .toDouble();
                              final deltaDur = nextDur - clip.durationSec;
                              if (deltaDur.abs() < 0.0001) return;
                              clip.durationSec = nextDur;
                              _dragHud = (
                                xPx: clip.endSec * pps,
                                yPx: 4,
                                text:
                                    'OUT ${_formatSmpteTimecode(clip.endSec)} • DUR ${clip.durationSec.toStringAsFixed(2)}s',
                                isWarning: false,
                              );
                              if (_activeTool == _TimelineTool.rippleEdit) {
                                widget.onRippleShift?.call(
                                  oldEnd,
                                  deltaDur,
                                  excludeClipId: clip.id,
                                );
                              }
                              widget.onLayerChanged();
                            },
                            onHorizontalDragEnd: (_) {
                              _clearSnapLine();
                              widget.onInteractionEnd?.call();
                            },
                            onHorizontalDragCancel: () {
                              _clearSnapLine();
                              widget.onInteractionEnd?.call();
                            },
                            child: Container(
                              width: 7,
                              height: double.infinity,
                              alignment: Alignment.centerRight,
                              color: Colors.transparent,
                              child: Container(
                                width: _activeTool == _TimelineTool.rippleEdit
                                    ? 4
                                    : 3,
                                height: double.infinity,
                                color: _activeTool == _TimelineTool.rippleEdit
                                    ? const Color(0xFFF59E0B)
                                    : Colors.white
                                        .withAlpha(isSelected ? 200 : 70),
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
      ),
    );
  }

  /// Premiere Pro / DaVinci Resolve Draggable Audio Volume Rubber-Band Line (0% - 200% / dB)
  Widget _buildAudioVolumeRubberBand(VideoClipItem clip, bool isLocked) {
    final norm = (clip.volume / 2.0).clamp(0.0, 1.0);
    final isDraggingThis = _draggingVolumeClipId == clip.id;
    final db = clip.volume <= 0.001
        ? '-∞ dB'
        : '${(20.0 * (math.log(clip.volume) / math.ln10)).toStringAsFixed(1)} dB';

    return LayoutBuilder(
      builder: (ctx, c) {
        final h = math.max(12.0, c.maxHeight);
        final lineY = (1.0 - norm) * (h - 4.0) + 2.0;
        final canAdjust = !isLocked &&
            _activeTool != _TimelineTool.hand &&
            _activeTool != _TimelineTool.razor;
        return Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: (lineY - 4.5)
                  .clamp(0.0, math.max<double>(0.0, h - 9.0))
                  .toDouble(),
              height: 9,
              child: MouseRegion(
                cursor: canAdjust
                    ? SystemMouseCursors.resizeUpDown
                    : SystemMouseCursors.basic,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onDoubleTap: canAdjust
                      ? () {
                          widget.onInteractionStart?.call();
                          clip.volume = 1.0;
                          widget.onClipVolumeChanged?.call(clip, 1.0);
                          widget.onLayerChanged();
                          widget.onInteractionEnd?.call();
                        }
                      : null,
                  onVerticalDragStart: canAdjust
                      ? (_) {
                          widget.onInteractionStart?.call();
                          setState(() => _draggingVolumeClipId = clip.id);
                        }
                      : null,
                  onVerticalDragUpdate: canAdjust
                      ? (d) {
                          final nextVol =
                              (clip.volume - (d.delta.dy / h) * 2.0)
                                  .clamp(0.0, 2.0)
                                  .toDouble();
                          clip.volume = nextVol;
                          widget.onClipVolumeChanged?.call(clip, nextVol);
                          widget.onLayerChanged();
                        }
                      : null,
                  onVerticalDragEnd: canAdjust
                      ? (_) {
                          setState(() => _draggingVolumeClipId = null);
                          widget.onInteractionEnd?.call();
                        }
                      : null,
                  onVerticalDragCancel: canAdjust
                      ? () {
                          setState(() => _draggingVolumeClipId = null);
                          widget.onInteractionEnd?.call();
                        }
                      : null,
                  child: Center(
                    child: Container(
                      height: isDraggingThis ? 2.0 : 1.1,
                      color: isDraggingThis
                          ? const Color(0xFFFACC15)
                          : Colors.white.withAlpha(110),
                    ),
                  ),
                ),
              ),
            ),
            if (isDraggingThis)
              Positioned(
                right: 4,
                top: 1,
                child: IgnorePointer(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      color: Colors.black.withAlpha(215),
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(
                          color: const Color(0xFFFACC15), width: 0.7),
                    ),
                    child: Text(
                      '$db (${(clip.volume * 100).round()}%)',
                      style: const TextStyle(
                        fontSize: 8,
                        fontFamily: 'Consolas',
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFFACC15),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// Returns (or lazily initializes) an editable LayerStyle for audio volume & fade handles
  LayerStyle? _editableStyleForLayer(TimelineLayer layer) {
    final existing = widget.layerStyles[layer.id];
    if (existing != null) return existing;
    try {
      final created = LayerStyle();
      widget.layerStyles[layer.id] = created;
      return created;
    } catch (_) {
      return null;
    }
  }

  /// Premiere Pro / DaVinci Resolve Draggable Audio Volume Rubber-Band for A1/A2+ Audio Layers (0% - 200% / dB)
  Widget _buildLayerAudioVolumeRubberBand(TimelineLayer layer, bool isLocked) {
    final st = _editableStyleForLayer(layer);
    final curVol = (st?.scale ?? 1.0).clamp(0.0, 2.0).toDouble();
    final norm = (curVol / 2.0).clamp(0.0, 1.0);
    final isDraggingThis = _draggingVolumeLayerId == layer.id;
    final db = curVol <= 0.001
        ? '-∞ dB'
        : '${(20.0 * (math.log(curVol) / math.ln10)).toStringAsFixed(1)} dB';

    return LayoutBuilder(
      builder: (ctx, c) {
        final h = math.max(12.0, c.maxHeight);
        final lineY = (1.0 - norm) * (h - 4.0) + 2.0;
        final canAdjust = !isLocked &&
            st != null &&
            _activeTool != _TimelineTool.hand &&
            _activeTool != _TimelineTool.razor;
        return Stack(
          children: [
            Positioned(
              left: 8,
              right: 8,
              top: (lineY - 4.5)
                  .clamp(0.0, math.max<double>(0.0, h - 9.0))
                  .toDouble(),
              height: 9,
              child: MouseRegion(
                cursor: canAdjust
                    ? SystemMouseCursors.resizeUpDown
                    : SystemMouseCursors.basic,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onDoubleTap: canAdjust
                      ? () {
                          widget.onInteractionStart?.call();
                          st.scale = 1.0;
                          widget.onLayerAudioChanged?.call(layer);
                          widget.onLayerChanged();
                          widget.onInteractionEnd?.call();
                        }
                      : null,
                  onVerticalDragStart: canAdjust
                      ? (_) {
                          widget.onInteractionStart?.call();
                          setState(() => _draggingVolumeLayerId = layer.id);
                        }
                      : null,
                  onVerticalDragUpdate: canAdjust
                      ? (d) {
                          final nextVol =
                              (st.scale - (d.delta.dy / h) * 2.0)
                                  .clamp(0.0, 2.0)
                                  .toDouble();
                          st.scale = nextVol;
                          widget.onLayerAudioChanged?.call(layer);
                          widget.onLayerChanged();
                        }
                      : null,
                  onVerticalDragEnd: canAdjust
                      ? (_) {
                          setState(() => _draggingVolumeLayerId = null);
                          widget.onInteractionEnd?.call();
                        }
                      : null,
                  onVerticalDragCancel: canAdjust
                      ? () {
                          setState(() => _draggingVolumeLayerId = null);
                          widget.onInteractionEnd?.call();
                        }
                      : null,
                  child: Center(
                    child: Container(
                      height: isDraggingThis ? 2.0 : 1.1,
                      color: isDraggingThis
                          ? const Color(0xFFFACC15)
                          : Colors.white.withAlpha(110),
                    ),
                  ),
                ),
              ),
            ),
            if (isDraggingThis)
              Positioned(
                right: 4,
                top: 1,
                child: IgnorePointer(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      color: Colors.black.withAlpha(215),
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(
                          color: const Color(0xFFFACC15), width: 0.7),
                    ),
                    child: Text(
                      '$db (${(curVol * 100).round()}%)',
                      style: const TextStyle(
                        fontSize: 8,
                        fontFamily: 'Consolas',
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFFACC15),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// Premiere Pro Audio Fade-In / Fade-Out Visual Curve + Draggable Corner Handles!
  Widget _buildAudioFadeOverlay({
    required double blockStartSec,
    required double durationSec,
    required double blockWidthPx,
    required double pps,
    required double fadeInSec,
    required double fadeOutSec,
    required bool canEdit,
    required void Function(double nextFadeIn) onFadeInChanged,
    required void Function(double nextFadeOut) onFadeOutChanged,
  }) {
    final maxFade = math.min(5.0, durationSec * 0.48).clamp(0.0, 5.0).toDouble();
    final safeFi = fadeInSec.clamp(0.0, maxFade).toDouble();
    final safeFo = fadeOutSec.clamp(0.0, maxFade).toDouble();
    final fiPx = (safeFi * pps).clamp(0.0, blockWidthPx * 0.48).toDouble();
    final foPx = (safeFo * pps).clamp(0.0, blockWidthPx * 0.48).toDouble();

    return Stack(
      fit: StackFit.expand,
      children: [
        if (fiPx > 1.5 || foPx > 1.5)
          IgnorePointer(
            child: CustomPaint(
              painter: _AudioFadePainter(fadeInPx: fiPx, fadeOutPx: foPx),
            ),
          ),
        if (canEdit && blockWidthPx >= 42.0) ...[
          // Top-Left Fade-In Draggable Handle
          Positioned(
            left: (fiPx + 5.0).clamp(5.0, math.max(5.0, blockWidthPx * 0.48)),
            top: 0,
            child: Tooltip(
              message:
                  'Audio Fade-In: ${safeFi.toStringAsFixed(2)}s (Drag right/left)',
              waitDuration: const Duration(milliseconds: 300),
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeLeftRight,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (_) => widget.onInteractionStart?.call(),
                  onHorizontalDragUpdate: (d) {
                    if (_isTrackpadPanZooming) return;
                    final next = (safeFi + (d.delta.dx / pps))
                        .clamp(0.0, maxFade)
                        .toDouble();
                    onFadeInChanged(next);
                    _dragHud = (
                      xPx: (blockStartSec + next) * pps,
                      yPx: 4,
                      text: 'FADE IN ${next.toStringAsFixed(2)}s',
                      isWarning: false,
                    );
                    widget.onLayerChanged();
                  },
                  onHorizontalDragEnd: (_) {
                    _clearSnapLine();
                    widget.onInteractionEnd?.call();
                  },
                  onHorizontalDragCancel: () {
                    _clearSnapLine();
                    widget.onInteractionEnd?.call();
                  },
                  child: Container(
                    width: 10,
                    height: 10,
                    alignment: Alignment.topCenter,
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: safeFi > 0.05
                            ? const Color(0xFF22D3EE)
                            : Colors.white.withAlpha(135),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 0.7),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Top-Right Fade-Out Draggable Handle
          Positioned(
            right: (foPx + 5.0).clamp(5.0, math.max(5.0, blockWidthPx * 0.48)),
            top: 0,
            child: Tooltip(
              message:
                  'Audio Fade-Out: ${safeFo.toStringAsFixed(2)}s (Drag left/right)',
              waitDuration: const Duration(milliseconds: 300),
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeLeftRight,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (_) => widget.onInteractionStart?.call(),
                  onHorizontalDragUpdate: (d) {
                    if (_isTrackpadPanZooming) return;
                    final next = (safeFo - (d.delta.dx / pps))
                        .clamp(0.0, maxFade)
                        .toDouble();
                    onFadeOutChanged(next);
                    _dragHud = (
                      xPx: (blockStartSec + durationSec - next) * pps,
                      yPx: 4,
                      text: 'FADE OUT ${next.toStringAsFixed(2)}s',
                      isWarning: false,
                    );
                    widget.onLayerChanged();
                  },
                  onHorizontalDragEnd: (_) {
                    _clearSnapLine();
                    widget.onInteractionEnd?.call();
                  },
                  onHorizontalDragCancel: () {
                    _clearSnapLine();
                    widget.onInteractionEnd?.call();
                  },
                  child: Container(
                    width: 10,
                    height: 10,
                    alignment: Alignment.topCenter,
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: safeFo > 0.05
                            ? const Color(0xFF22D3EE)
                            : Colors.white.withAlpha(135),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 0.7),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildAudioClipBlock(
    BuildContext context,
    VideoClipItem clip,
    double timelineWidth,
    double pps,
  ) {
    final isLocked = _isTrackLocked('A1') ||
        (clip.isAudioLinked && _isTrackLocked('V1'));
    final isMultiSelected = _multiSelectedClipIds.contains(clip.id);
    final isSelected = (clip.id == widget.selectedClipId &&
            widget.selectedClipTarget == 'audio') ||
        isMultiSelected;
    final leftPx = (clip.startSec * pps).clamp(0.0, timelineWidth);
    final widthPx = (clip.durationSec * pps).clamp(24.0, timelineWidth);
    final sp = _safeClipSpeed(clip);
    final allowDrag = !isLocked &&
        _activeTool != _TimelineTool.hand &&
        _activeTool != _TimelineTool.razor;
    final vDragOff = _vDragOffsetFor('${clip.id}_a1');

    return Positioned(
      left: leftPx,
      top: 2 + vDragOff,
      bottom: 2 - vDragOff,
      width: widthPx,
      child: MouseRegion(
        cursor: _activeTool == _TimelineTool.razor
            ? SystemMouseCursors.none
            : _activeTool == _TimelineTool.hand
                ? (_isHandPanning
                    ? SystemMouseCursors.grabbing
                    : SystemMouseCursors.grab)
                : _activeTool == _TimelineTool.type
                    ? SystemMouseCursors.text
                    : (isLocked
                        ? SystemMouseCursors.forbidden
                        : SystemMouseCursors.grab),
        child: GestureDetector(
          onTapUp: (d) {
            if (_activeTool == _TimelineTool.razor && !isLocked) {
              final cutSec =
                  _snapRazorTime(clip.startSec + (d.localPosition.dx / pps));
              widget.onRazorSplitAt?.call(
                cutSec,
                targetClipId: clip.id,
                cutAllTracks: HardwareKeyboard.instance.isShiftPressed,
              );
              return;
            }
            if (_activeTool == _TimelineTool.type) {
              widget.onAddTextAtTime
                  ?.call(clip.startSec + (d.localPosition.dx / pps));
              setState(() => _activeTool = _TimelineTool.select);
              return;
            }
            if (_activeTool == _TimelineTool.trackForward) {
              _selectAllForwardFrom(clip.startSec);
              return;
            }
            if (!isLocked &&
                (HardwareKeyboard.instance.isShiftPressed ||
                    HardwareKeyboard.instance.isControlPressed)) {
              setState(() {
                if (isMultiSelected) {
                  _multiSelectedClipIds.remove(clip.id);
                } else {
                  _multiSelectedClipIds.add(clip.id);
                }
              });
            } else {
              _clearMultiSelection();
              widget.onSelectClip(clip, 'audio');
            }
          },
          onSecondaryTapUp: (d) =>
              _showClipContextMenu(context, d.globalPosition, clip, 'audio'),
          // 2D Drag: Smooth Non-Sticky Horizontal + Intentional Vertical (A1 -> A2)
          onPanStart: allowDrag
              ? (_) {
                  if (!clip.isAudioLinked && clip.hasAudio) {
                    // Legacy unlinked clip: detach into independent A1 audio layer immediately!
                    widget.onToggleClipLink(clip);
                    return;
                  }
                  _activeInteractingItemId = clip.id;
                  _verticalDragAccum = 0.0;
                  _beginVerticalDrag('${clip.id}_a1');
                  _dragRawStartSec = clip.startSec;
                  _dragInitStartSec = clip.startSec;
                  widget.onInteractionStart?.call();
                }
              : null,
          onPanUpdate: allowDrag
              ? (d) {
                  if (_isTrackpadPanZooming) return;
                  final isGroupDrag =
                      isMultiSelected && _totalMultiSelected > 1;
                  if (d.delta.dx.abs() > 0.01) {
                    final deltaSec = d.delta.dx / pps;
                    if (isGroupDrag) {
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
                      final moved = clip.startSec - _dragInitStartSec;
                      _dragHud = (
                        xPx: clip.startSec * pps,
                        yPx: 4,
                        text:
                            '${_formatSmpteTimecode(clip.startSec)} (${moved >= 0 ? "+" : ""}${moved.toStringAsFixed(2)}s)',
                        isWarning: false,
                      );
                      _notifyDragChanged();
                    }
                  }
                  if (!isGroupDrag) {
                    final vStep = _updateVerticalDrag(
                      d.delta,
                      minSteps: 0,
                      maxSteps: 13,
                    );
                    if (vStep != 0) {
                      _activeSnapLineX = null;
                      _dragHud = (
                        xPx: clip.startSec * pps,
                        yPx: 4,
                        text: '⇅ Drop → ${_aTrackLabel(1 + vStep)}',
                        isWarning: false,
                      );
                    }
                    if (mounted) setState(() {});
                  }
                }
              : null,
          onPanEnd: allowDrag
              ? (_) {
                  _verticalDragAccum = 0.0;
                  final isGroupDrag =
                      isMultiSelected && _totalMultiSelected > 1;
                  final steps = _vDragSteps;
                  _endVerticalDrag();
                  widget.onLayerChanged();
                  if (!isGroupDrag && steps > 0) {
                    _commitA1ClipTrackDrag(clip, steps);
                  } else if (!isGroupDrag) {
                    _resolveV1OverlapOnDrop(clip);
                  }
                  _clearSnapLine();
                  widget.onInteractionEnd?.call();
                }
              : null,
          onPanCancel: allowDrag
              ? () {
                  _verticalDragAccum = 0.0;
                  _endVerticalDrag();
                  widget.onLayerChanged();
                  _clearSnapLine();
                  widget.onInteractionEnd?.call();
                }
              : null,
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
                              ? ((clip.trimStartSec + (clip.durationSec * sp)) /
                                      clip.sourceDurationSec)
                                  .clamp(0.01, 1.0)
                                  .toDouble()
                              : 1.0,
                        ),
                      ),
                    ),
                  if (!clip.isAudioMuted && _trackHeight >= 24.0)
                    _buildAudioVolumeRubberBand(clip, isLocked),
                  if (!clip.isAudioMuted)
                    _buildAudioFadeOverlay(
                      blockStartSec: clip.startSec,
                      durationSec: clip.durationSec,
                      blockWidthPx: widthPx,
                      pps: pps,
                      fadeInSec: clip.fadeInSec,
                      fadeOutSec: clip.fadeOutSec,
                      canEdit: allowDrag,
                      onFadeInChanged: (v) => clip.fadeInSec = v,
                      onFadeOutChanged: (v) => clip.fadeOutSec = v,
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
        (((layer.endSec - layer.startSec).clamp(0.5, 99999.0)) * pps)
            .clamp(22.0, timelineWidth)
            .toDouble();
    final allowDrag = !isLocked &&
        _activeTool != _TimelineTool.hand &&
        _activeTool != _TimelineTool.razor;
    final showHandles = widthPx >= 30 && allowDrag;
    final hasSourceBounds = layer.sourceDurationSec > 0.2 &&
        layer.sourceDurationSec < 10000.0;
    final vDragOff = _vDragOffsetFor(layer.id);

    return Positioned(
      key: GlobalObjectKey(layer.id),
      left: leftPx,
      top: 2 + vDragOff,
      bottom: 2 - vDragOff,
      width: widthPx,
      child: MouseRegion(
        cursor: _activeTool == _TimelineTool.razor
            ? SystemMouseCursors.none
            : _activeTool == _TimelineTool.hand
                ? (_isHandPanning
                    ? SystemMouseCursors.grabbing
                    : SystemMouseCursors.grab)
                : _activeTool == _TimelineTool.type
                    ? SystemMouseCursors.text
                    : (isLocked
                        ? SystemMouseCursors.forbidden
                        : SystemMouseCursors.grab),
        child: GestureDetector(
          onTapUp: (d) {
            if (_activeTool == _TimelineTool.razor && !isLocked) {
              final cutSec =
                  _snapRazorTime(layer.startSec + (d.localPosition.dx / pps));
              widget.onRazorSplitAt?.call(
                cutSec,
                targetLayerId: layer.id,
                cutAllTracks: HardwareKeyboard.instance.isShiftPressed,
              );
              return;
            }
            if (_activeTool == _TimelineTool.type) {
              widget.onAddTextAtTime
                  ?.call(layer.startSec + (d.localPosition.dx / pps));
              setState(() => _activeTool = _TimelineTool.select);
              return;
            }
            if (_activeTool == _TimelineTool.trackForward) {
              _selectAllForwardFrom(layer.startSec);
              return;
            }
            if (!isLocked &&
                (HardwareKeyboard.instance.isShiftPressed ||
                    HardwareKeyboard.instance.isControlPressed)) {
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
          onSecondaryTapUp: (d) =>
              _showLayerContextMenu(context, d.globalPosition, idx, layer),
          onPanStart: allowDrag
              ? (_) {
                  _activeInteractingItemId = layer.id;
                  _verticalDragAccum = 0.0;
                  _beginVerticalDrag(layer.id);
                  _dragRawStartSec = layer.startSec;
                  _dragInitStartSec = layer.startSec;
                  widget.onInteractionStart?.call();
                  if (HardwareKeyboard.instance.isAltPressed &&
                      widget.onAltDuplicateLayer != null) {
                    widget.onAltDuplicateLayer!(layer);
                  }
                }
              : null,
          onPanUpdate: allowDrag
              ? (details) {
                  if (_isTrackpadPanZooming) return;
                  final isGroupDrag =
                      isMultiSelected && _totalMultiSelected > 1;
                  if (details.delta.dx.abs() > 0.01) {
                    final deltaSec = details.delta.dx / pps;
                    if (isGroupDrag) {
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
                      layer.startSec = snappedStart;
                      layer.endSec = snappedStart + duration;
                      final moved = layer.startSec - _dragInitStartSec;
                      _dragHud = (
                        xPx: layer.startSec * pps,
                        yPx: 4,
                        text:
                            'A1 • ${_formatSmpteTimecode(layer.startSec)} (${moved >= 0 ? "+" : ""}${moved.toStringAsFixed(2)}s)',
                        isWarning: false,
                      );
                      _notifyDragChanged();
                    }
                  }
                  if (!isGroupDrag) {
                    final vStep = _updateVerticalDrag(
                      details.delta,
                      minSteps: 0,
                      maxSteps: 13,
                    );
                    if (vStep != 0) {
                      _activeSnapLineX = null;
                      _dragHud = (
                        xPx: layer.startSec * pps,
                        yPx: 4,
                        text: '⇅ Drop → ${_aTrackLabel(1 + vStep)}',
                        isWarning: false,
                      );
                    }
                    if (mounted) setState(() {});
                  }
                }
              : null,
          onPanEnd: allowDrag
              ? (_) {
                  _verticalDragAccum = 0.0;
                  final isGroupDrag =
                      isMultiSelected && _totalMultiSelected > 1;
                  final steps = _vDragSteps;
                  _endVerticalDrag();
                  widget.onLayerChanged();
                  if (!isGroupDrag && steps > 0) {
                    _commitLayerTrackDrag(idx, layer, steps);
                  }
                  _clearSnapLine();
                  widget.onInteractionEnd?.call();
                }
              : null,
          onPanCancel: allowDrag
              ? () {
                  _verticalDragAccum = 0.0;
                  _endVerticalDrag();
                  widget.onLayerChanged();
                  _clearSnapLine();
                  widget.onInteractionEnd?.call();
                }
              : null,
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
                  if (layer.isVisible && _trackHeight >= 24.0)
                    _buildLayerAudioVolumeRubberBand(layer, isLocked),
                  if (layer.isVisible)
                    () {
                      final st = _editableStyleForLayer(layer);
                      if (st == null) return const SizedBox.shrink();
                      return _buildAudioFadeOverlay(
                        blockStartSec: layer.startSec,
                        durationSec:
                            (layer.endSec - layer.startSec).clamp(0.2, 99999.0),
                        blockWidthPx: widthPx,
                        pps: pps,
                        fadeInSec: st.fadeInSec,
                        fadeOutSec: st.fadeOutSec,
                        canEdit: allowDrag,
                        onFadeInChanged: (v) {
                          st.fadeInSec = v;
                          widget.onLayerAudioChanged?.call(layer);
                        },
                        onFadeOutChanged: (v) {
                          st.fadeOutSec = v;
                          widget.onLayerAudioChanged?.call(layer);
                        },
                      );
                    }(),
                  Row(
                    children: [
                      if (showHandles)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragStart: (_) {
                              _activeInteractingItemId = layer.id;
                              _trimRawEdgeSec = layer.startSec;
                              _rippleInitEndSec = layer.endSec;
                              _rippleInitSourceOffset = layer.sourceOffsetSec;
                              _rippleRawDeltaSec = 0.0;
                              _rippleAppliedDeltaSec = 0.0;
                              widget.onInteractionStart?.call();
                            },
                            onHorizontalDragUpdate: (details) {
                              if (_isTrackpadPanZooming) return;
                              if (_activeTool == _TimelineTool.rippleEdit) {
                                _applyLayerLeftRipple(
                                  layer: layer,
                                  dx: details.delta.dx,
                                  pps: pps,
                                );
                                return;
                              }
                              final minStart = hasSourceBounds
                                  ? math.max(
                                      0.0, layer.startSec - layer.sourceOffsetSec)
                                  : 0.0;
                              final maxStart =
                                  math.max(minStart, layer.endSec - 0.4);
                              _trimRawEdgeSec =
                                  ((_trimRawEdgeSec ?? layer.startSec) +
                                          (details.delta.dx / pps))
                                      .clamp(minStart, maxStart)
                                      .toDouble();
                              final nextStart = _snapTime(
                                _trimRawEdgeSec!,
                                ignoreId: layer.id,
                              ).clamp(minStart, maxStart).toDouble();
                              final delta = nextStart - layer.startSec;
                              if (delta.abs() < 0.0001) return;
                              if (layer.endSec - nextStart >= 0.4) {
                                if (hasSourceBounds) {
                                  layer.sourceOffsetSec =
                                      (layer.sourceOffsetSec + delta)
                                          .clamp(0.0, layer.sourceDurationSec)
                                          .toDouble();
                                }
                                layer.startSec = nextStart;
                                _dragHud = (
                                  xPx: layer.startSec * pps,
                                  yPx: 4,
                                  text:
                                      'IN ${_formatSmpteTimecode(layer.startSec)} • DUR ${(layer.endSec - layer.startSec).toStringAsFixed(2)}s',
                                  isWarning: false,
                                );
                                widget.onLayerChanged();
                              }
                            },
                            onHorizontalDragEnd: (_) {
                              _clearSnapLine();
                              widget.onInteractionEnd?.call();
                            },
                            onHorizontalDragCancel: () {
                              _clearSnapLine();
                              widget.onInteractionEnd?.call();
                            },
                            child: Container(
                              width: 7,
                              height: double.infinity,
                              alignment: Alignment.centerLeft,
                              color: Colors.transparent,
                              child: Container(
                                width: _activeTool == _TimelineTool.rippleEdit
                                    ? 4
                                    : 3,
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
                      if (widget.onLinkAudioLayerToClip != null &&
                          widget.clips.any((c) =>
                              !c.hasAudio && c.path == layer.content)) ...[
                        Tooltip(
                          message: 'Unlinked Audio — Click to Re-Link with V1 Video',
                          child: InkWell(
                            onTap: () =>
                                widget.onLinkAudioLayerToClip?.call(idx),
                            child: const Icon(
                              Icons.link_off_rounded,
                              size: 11.5,
                              color: Colors.amberAccent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 3),
                      ],
                      Expanded(
                        child: Text(
                          '${layer.name}${!layer.isVisible ? " [Muted]" : ""}',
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
                      if (showHandles)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragStart: (_) {
                              _activeInteractingItemId = layer.id;
                              _trimRawEdgeSec = layer.endSec;
                              widget.onInteractionStart?.call();
                            },
                            onHorizontalDragUpdate: (details) {
                              if (_isTrackpadPanZooming) return;
                              final maxEnd = hasSourceBounds
                                  ? layer.startSec +
                                      math.max(
                                          0.4,
                                          layer.sourceDurationSec -
                                              layer.sourceOffsetSec)
                                  : 99999.0;
                              _trimRawEdgeSec =
                                  ((_trimRawEdgeSec ?? layer.endSec) +
                                          (details.delta.dx / pps))
                                      .clamp(layer.startSec + 0.4, maxEnd)
                                      .toDouble();
                              final nextEnd = _snapTime(
                                _trimRawEdgeSec!,
                                ignoreId: layer.id,
                              ).clamp(layer.startSec + 0.4, maxEnd).toDouble();
                              final oldEnd = layer.endSec;
                              final delta = nextEnd - oldEnd;
                              if (delta.abs() < 0.0001) return;
                              layer.endSec = nextEnd;
                              _dragHud = (
                                xPx: layer.endSec * pps,
                                yPx: 4,
                                text:
                                    'OUT ${_formatSmpteTimecode(layer.endSec)} • DUR ${(layer.endSec - layer.startSec).toStringAsFixed(2)}s',
                                isWarning: false,
                              );
                              if (_activeTool == _TimelineTool.rippleEdit) {
                                widget.onRippleShift?.call(
                                  oldEnd,
                                  delta,
                                  excludeLayerId: layer.id,
                                );
                              }
                              widget.onLayerChanged();
                            },
                            onHorizontalDragEnd: (_) {
                              _clearSnapLine();
                              widget.onInteractionEnd?.call();
                            },
                            onHorizontalDragCancel: () {
                              _clearSnapLine();
                              widget.onInteractionEnd?.call();
                            },
                            child: Container(
                              width: 7,
                              height: double.infinity,
                              alignment: Alignment.centerRight,
                              color: Colors.transparent,
                              child: Container(
                                width: _activeTool == _TimelineTool.rippleEdit
                                    ? 4
                                    : 3,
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
        clipBehavior: Clip.none,
        children: [
          for (final entry in realEntries)
            if (_isVisibleInViewport(
                entry.value.startSec, entry.value.endSec, pps,
                itemId: entry.value.id))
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
        (((layer.endSec - layer.startSec).clamp(0.5, 99999.0)) * pps)
            .clamp(22.0, timelineWidth)
            .toDouble();
    final isNest = layer.type == 'nest';
    final allowDrag = !isLocked &&
        _activeTool != _TimelineTool.hand &&
        _activeTool != _TimelineTool.razor;
    final showHandles = widthPx >= 30 && allowDrag && !isNest;
    final hasSourceBounds = (layer.type == 'audio' || layer.type == 'video') &&
        layer.sourceDurationSec > 0.2 &&
        layer.sourceDurationSec < 10000.0;
    final baseColor = isNest
        ? const Color(0xFF10B981)
        : layer.type == 'video'
            ? const Color(0xFF3B82F6)
            : layer.type == 'text'
                ? const Color(0xFFA855F7)
                : layer.type == 'shape'
                    ? ColorUtils.parseColor(layer.color,
                        fallback: Colors.amberAccent)
                    : layer.type == 'image'
                        ? const Color(0xFF06B6D4)
                                    : layer.type == 'adjustment'
                                        ? const Color(0xFFF59E0B)
                        : Colors.greenAccent;
    final vDragOff = _vDragOffsetFor(layer.id);

    return Positioned(
      key: GlobalObjectKey(layer.id),
      left: leftPx,
      top: 2 + vDragOff,
      bottom: 2 - vDragOff,
      width: widthPx,
      child: MouseRegion(
        cursor: _activeTool == _TimelineTool.razor
            ? SystemMouseCursors.none
            : _activeTool == _TimelineTool.hand
                ? (_isHandPanning
                    ? SystemMouseCursors.grabbing
                    : SystemMouseCursors.grab)
                : _activeTool == _TimelineTool.type
                    ? SystemMouseCursors.text
                    : (isLocked
                        ? SystemMouseCursors.forbidden
                        : SystemMouseCursors.grab),
        child: GestureDetector(
          onTapUp: (d) {
            if (_activeTool == _TimelineTool.razor && !isLocked) {
              final cutSec =
                  _snapRazorTime(layer.startSec + (d.localPosition.dx / pps));
              widget.onRazorSplitAt?.call(
                cutSec,
                targetLayerId: layer.id,
                cutAllTracks: HardwareKeyboard.instance.isShiftPressed,
              );
              return;
            }
            if (_activeTool == _TimelineTool.type) {
              widget.onAddTextAtTime
                  ?.call(layer.startSec + (d.localPosition.dx / pps));
              setState(() => _activeTool = _TimelineTool.select);
              return;
            }
            if (_activeTool == _TimelineTool.trackForward) {
              _selectAllForwardFrom(layer.startSec);
              return;
            }
            if (!isLocked &&
                (HardwareKeyboard.instance.isShiftPressed ||
                    HardwareKeyboard.instance.isControlPressed)) {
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
          onPanStart: allowDrag
              ? (_) {
                  _activeInteractingItemId = layer.id;
                  _verticalDragAccum = 0.0;
                  _beginVerticalDrag(layer.id);
                  _dragRawStartSec = layer.startSec;
                  _dragInitStartSec = layer.startSec;
                  widget.onInteractionStart?.call();
                  if (HardwareKeyboard.instance.isAltPressed &&
                      widget.onAltDuplicateLayer != null) {
                    widget.onAltDuplicateLayer!(layer);
                  }
                }
              : null,
          onPanUpdate: allowDrag
              ? (details) {
                  if (_isTrackpadPanZooming) return;
                  final isGroupDrag =
                      isMultiSelected && _totalMultiSelected > 1;
                  if (details.delta.dx.abs() > 0.01) {
                    final deltaSec = details.delta.dx / pps;
                    if (isGroupDrag) {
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
                      final moved = layer.startSec - _dragInitStartSec;
                      _dragHud = (
                        xPx: layer.startSec * pps,
                        yPx: 4,
                        text:
                            '${_formatSmpteTimecode(layer.startSec)} (${moved >= 0 ? "+" : ""}${moved.toStringAsFixed(2)}s)',
                        isWarning: false,
                      );
                      _notifyDragChanged();
                    }
                  }
                  if (!isGroupDrag) {
                    final isAudLane =
                        layer.type == 'audio' || layer.type == 'empty_audio';
                    int minS;
                    int maxS;
                    int curNum;
                    if (isAudLane) {
                      curNum = (layer.type == 'audio' && layer.position == 'a1')
                          ? 1
                          : layer.trackLane + 2;
                      final minA = layer.type == 'audio' ? 1 : 2;
                      minS = minA - curNum;
                      maxS = 14 - curNum;
                    } else {
                      curNum = layer.trackLane + 2;
                      final minV =
                          (layer.type == 'video' || layer.type == 'image')
                              ? 1
                              : 2;
                      minS = curNum - 14;
                      maxS = curNum - minV;
                    }
                    final vStep = _updateVerticalDrag(
                      details.delta,
                      minSteps: math.min(0, minS),
                      maxSteps: math.max(0, maxS),
                    );
                    if (vStep != 0) {
                      _activeSnapLineX = null;
                      _dragHud = (
                        xPx: layer.startSec * pps,
                        yPx: 4,
                        text:
                            '⇅ Drop → ${isAudLane ? _aTrackLabel(curNum + vStep) : _vTrackLabel(curNum - vStep)}',
                        isWarning: false,
                      );
                    }
                    if (mounted) setState(() {});
                  }
                }
              : null,
          onPanEnd: allowDrag
              ? (_) {
                  _verticalDragAccum = 0.0;
                  final isGroupDrag =
                      isMultiSelected && _totalMultiSelected > 1;
                  final steps = _vDragSteps;
                  _endVerticalDrag();
                  widget.onLayerChanged();
                  if (!isGroupDrag && steps != 0) {
                    _commitLayerTrackDrag(idx, layer, steps);
                  }
                  _clearSnapLine();
                  widget.onInteractionEnd?.call();
                }
              : null,
          onPanCancel: allowDrag
              ? () {
                  _verticalDragAccum = 0.0;
                  _endVerticalDrag();
                  widget.onLayerChanged();
                  _clearSnapLine();
                  widget.onInteractionEnd?.call();
                }
              : null,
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
                  if (layer.type == 'audio' &&
                      layer.isVisible &&
                      _trackHeight >= 24.0)
                    _buildLayerAudioVolumeRubberBand(layer, isLocked),
                  if (layer.type == 'audio' && layer.isVisible)
                    () {
                      final st = _editableStyleForLayer(layer);
                      if (st == null) return const SizedBox.shrink();
                      return _buildAudioFadeOverlay(
                        blockStartSec: layer.startSec,
                        durationSec:
                            (layer.endSec - layer.startSec).clamp(0.2, 99999.0),
                        blockWidthPx: widthPx,
                        pps: pps,
                        fadeInSec: st.fadeInSec,
                        fadeOutSec: st.fadeOutSec,
                        canEdit: allowDrag,
                        onFadeInChanged: (v) {
                          st.fadeInSec = v;
                          widget.onLayerAudioChanged?.call(layer);
                        },
                        onFadeOutChanged: (v) {
                          st.fadeOutSec = v;
                          widget.onLayerAudioChanged?.call(layer);
                        },
                      );
                    }(),
                  Row(
                    children: [
                      if (showHandles)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragStart: (_) {
                              _activeInteractingItemId = layer.id;
                              _trimRawEdgeSec = layer.startSec;
                              _rippleInitEndSec = layer.endSec;
                              _rippleInitSourceOffset = layer.sourceOffsetSec;
                              _rippleRawDeltaSec = 0.0;
                              _rippleAppliedDeltaSec = 0.0;
                              widget.onInteractionStart?.call();
                            },
                            onHorizontalDragUpdate: (details) {
                              if (_isTrackpadPanZooming) return;
                              if (_activeTool == _TimelineTool.rippleEdit) {
                                _applyLayerLeftRipple(
                                  layer: layer,
                                  dx: details.delta.dx,
                                  pps: pps,
                                );
                                return;
                              }
                              final minStart = hasSourceBounds
                                  ? math.max(
                                      0.0, layer.startSec - layer.sourceOffsetSec)
                                  : 0.0;
                              final maxStart =
                                  math.max(minStart, layer.endSec - 0.4);
                              _trimRawEdgeSec =
                                  ((_trimRawEdgeSec ?? layer.startSec) +
                                          (details.delta.dx / pps))
                                      .clamp(minStart, maxStart)
                                      .toDouble();
                              final nextStart = _snapTime(
                                _trimRawEdgeSec!,
                                ignoreId: layer.id,
                              ).clamp(minStart, maxStart).toDouble();
                              final delta = nextStart - layer.startSec;
                              if (delta.abs() < 0.0001) return;
                              if (layer.endSec - nextStart >= 0.4) {
                                if (hasSourceBounds) {
                                  layer.sourceOffsetSec =
                                      (layer.sourceOffsetSec + delta)
                                          .clamp(0.0, layer.sourceDurationSec)
                                          .toDouble();
                                }
                                layer.startSec = nextStart;
                                _dragHud = (
                                  xPx: layer.startSec * pps,
                                  yPx: 4,
                                  text:
                                      'IN ${_formatSmpteTimecode(layer.startSec)} • DUR ${(layer.endSec - layer.startSec).toStringAsFixed(2)}s',
                                  isWarning: false,
                                );
                                widget.onLayerChanged();
                              }
                            },
                            onHorizontalDragEnd: (_) {
                              _clearSnapLine();
                              widget.onInteractionEnd?.call();
                            },
                            onHorizontalDragCancel: () {
                              _clearSnapLine();
                              widget.onInteractionEnd?.call();
                            },
                            child: Container(
                              width: 7,
                              height: double.infinity,
                              alignment: Alignment.centerLeft,
                              color: Colors.transparent,
                              child: Container(
                                width: _activeTool == _TimelineTool.rippleEdit
                                    ? 4
                                    : 3,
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
                      ] else if (layer.type == 'video' && widthPx >= 34) ...[
                        const Icon(Icons.videocam_rounded,
                            size: 10.5, color: Color(0xFF93C5FD)),
                        const SizedBox(width: 3),
                      ] else if (layer.type == 'image' && widthPx >= 34) ...[
                        const Icon(Icons.image_rounded,
                            size: 10.5, color: Color(0xFF67E8F9)),
                        const SizedBox(width: 3),
                      ],
                      Expanded(
                        child: Text(
                          isNest
                              ? '${layer.name} (${layer.nestedChildren.length} layers)'
                              : (EffectsStore.findTargetIdUsingMaskLayer(layer.id) != null
                                  ? '↳ MASK • ${layer.name}'
                                  : (EffectsStore.of(layer.id).hasClippingMask
                                      ? '◰ ${layer.name}'
                                      : layer.name)),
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
                      if (showHandles)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragStart: (_) {
                              _activeInteractingItemId = layer.id;
                              _trimRawEdgeSec = layer.endSec;
                              widget.onInteractionStart?.call();
                            },
                            onHorizontalDragUpdate: (details) {
                              if (_isTrackpadPanZooming) return;
                              final maxEnd = hasSourceBounds
                                  ? layer.startSec +
                                      math.max(
                                          0.4,
                                          layer.sourceDurationSec -
                                              layer.sourceOffsetSec)
                                  : 99999.0;
                              _trimRawEdgeSec =
                                  ((_trimRawEdgeSec ?? layer.endSec) +
                                          (details.delta.dx / pps))
                                      .clamp(layer.startSec + 0.4, maxEnd)
                                      .toDouble();
                              final nextEnd = _snapTime(
                                _trimRawEdgeSec!,
                                ignoreId: layer.id,
                              ).clamp(layer.startSec + 0.4, maxEnd).toDouble();
                              final oldEnd = layer.endSec;
                              final delta = nextEnd - oldEnd;
                              if (delta.abs() < 0.0001) return;
                              layer.endSec = nextEnd;
                              _dragHud = (
                                xPx: layer.endSec * pps,
                                yPx: 4,
                                text:
                                    'OUT ${_formatSmpteTimecode(layer.endSec)} • DUR ${(layer.endSec - layer.startSec).toStringAsFixed(2)}s',
                                isWarning: false,
                              );
                              if (_activeTool == _TimelineTool.rippleEdit) {
                                widget.onRippleShift?.call(
                                  oldEnd,
                                  delta,
                                  excludeLayerId: layer.id,
                                );
                              }
                              widget.onLayerChanged();
                            },
                            onHorizontalDragEnd: (_) {
                              _clearSnapLine();
                              widget.onInteractionEnd?.call();
                            },
                            onHorizontalDragCancel: () {
                              _clearSnapLine();
                              widget.onInteractionEnd?.call();
                            },
                            child: Container(
                              width: 7,
                              height: double.infinity,
                              alignment: Alignment.centerRight,
                              color: Colors.transparent,
                              child: Container(
                                width: _activeTool == _TimelineTool.rippleEdit
                                    ? 4
                                    : 3,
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
                    blockWidthPx: widthPx,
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
  final double visibleStartSec;
  final double visibleEndSec;
  final double? inPointSec;
  final double? outPointSec;
  final List<({double start, double end})> clipSpans;

  _TimeRulerPainter({
    required this.pixelsPerSecond,
    required this.totalSeconds,
    this.fps = 30.0,
    required this.visibleStartSec,
    required this.visibleEndSec,
    this.inPointSec,
    this.outPointSec,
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
    // 1. In / Out Work Area Range Highlight Bar (Premiere Pro / DaVinci Resolve style)
    if (inPointSec != null || outPointSec != null) {
      final rangeStart = (inPointSec ?? 0.0) * pixelsPerSecond;
      final rangeEnd = (outPointSec ?? totalSeconds) * pixelsPerSecond;
      if (rangeEnd > rangeStart) {
        final rLeft = rangeStart.clamp(0.0, size.width).toDouble();
        final rRight = rangeEnd.clamp(0.0, size.width).toDouble();
        canvas.drawRect(
          Rect.fromLTRB(rLeft, 0, rRight, size.height - 2.5),
          Paint()..color = const Color(0xFF06B6D4).withAlpha(46),
        );
        final bracketPaint = Paint()
          ..color = const Color(0xFF22D3EE)
          ..strokeWidth = 2.0;
        if (inPointSec != null) {
          canvas.drawLine(
              Offset(rLeft, 1), Offset(rLeft, size.height - 2), bracketPaint);
        }
        if (outPointSec != null) {
          canvas.drawLine(
              Offset(rRight, 1), Offset(rRight, size.height - 2), bracketPaint);
        }
      }
    }

    // 2. Viewport-Culled Major / Minor / Frame Ticks (O(viewport) speed even at 60,000px!)
    final majorPaint = Paint()
      ..color = Colors.white54
      ..strokeWidth = 1.0;
    final minorPaint = Paint()
      ..color = Colors.white24
      ..strokeWidth = 0.8;
    final framePaint = Paint()
      ..color = Colors.white12
      ..strokeWidth = 0.6;

    final step = _chooseStep();
    final minorStep = math.max(1, step ~/ 5);
    final showFullSmpte = (step * pixelsPerSecond) >= 72.0;

    final startSec =
        math.max(0, ((visibleStartSec / minorStep).floor() - 2) * minorStep);
    final endSec = math.min(
        totalSeconds.ceil(), ((visibleEndSec / minorStep).ceil() + 2) * minorStep);

    for (int sec = startSec; sec <= endSec; sec += minorStep) {
      final x = sec * pixelsPerSecond;
      if (x > size.width) break;

      final isMajor = sec % step == 0;
      canvas.drawLine(
        Offset(x, isMajor ? size.height - 9 : size.height - 5),
        Offset(x, size.height - 2),
        isMajor ? majorPaint : minorPaint,
      );

      // Frame-level sub-ticks at high zoom
      if (pixelsPerSecond >= 80 && fps >= 10) {
        final safeFps = fps.round();
        final frameStep = pixelsPerSecond >= 120 ? 2 : 5;
        for (int f = frameStep; f < safeFps; f += frameStep) {
          final fx = (sec + (f / safeFps)) * pixelsPerSecond;
          if (fx > size.width) break;
          canvas.drawLine(
              Offset(fx, size.height - 4), Offset(fx, size.height - 2), framePaint);
        }
      }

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

    // 3. Premiere Pro Yellow Render Status Bar along bottom edge of ruler covering active clips!
    if (clipSpans.isNotEmpty) {
      final renderPaint = Paint()
        ..color = const Color(0xFFEAB308)
        ..strokeWidth = 2.2;
      for (final sp in clipSpans) {
        if (sp.end < visibleStartSec - 2.0 || sp.start > visibleEndSec + 2.0) {
          continue;
        }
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
    if (oldDelegate.pixelsPerSecond != pixelsPerSecond ||
        oldDelegate.totalSeconds != totalSeconds ||
        oldDelegate.fps != fps ||
        oldDelegate.visibleStartSec != visibleStartSec ||
        oldDelegate.visibleEndSec != visibleEndSec ||
        oldDelegate.inPointSec != inPointSec ||
        oldDelegate.outPointSec != outPointSec ||
        oldDelegate.clipSpans.length != clipSpans.length) {
      return true;
    }
    for (int i = 0; i < clipSpans.length; i++) {
      if (oldDelegate.clipSpans[i].start != clipSpans[i].start ||
          oldDelegate.clipSpans[i].end != clipSpans[i].end) {
        return true;
      }
    }
    return false;
  }
}

class _TimelineGridPainter extends CustomPainter {
  final double pixelsPerSecond;
  final double totalSeconds;
  final double visibleStartSec;
  final double visibleEndSec;

  _TimelineGridPainter({
    required this.pixelsPerSecond,
    required this.totalSeconds,
    required this.visibleStartSec,
    required this.visibleEndSec,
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
    final startSec = math.max(0, ((visibleStartSec / step).floor() - 1) * step);
    final endSec =
        math.min(totalSeconds.ceil(), ((visibleEndSec / step).ceil() + 1) * step);

    for (int sec = startSec; sec <= endSec; sec += step) {
      final x = sec * pixelsPerSecond;
      if (x > size.width) break;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _TimelineGridPainter oldDelegate) {
    return oldDelegate.pixelsPerSecond != pixelsPerSecond ||
        oldDelegate.totalSeconds != totalSeconds ||
        oldDelegate.visibleStartSec != visibleStartSec ||
        oldDelegate.visibleEndSec != visibleEndSec;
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

/// Visual Premiere Pro Audio Fade-In / Fade-Out Ramp Curve Overlay Painter
class _AudioFadePainter extends CustomPainter {
  final double fadeInPx;
  final double fadeOutPx;

  _AudioFadePainter({required this.fadeInPx, required this.fadeOutPx});

  @override
  void paint(Canvas canvas, Size size) {
    final shade = Paint()
      ..color = Colors.black.withAlpha(115)
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = const Color(0xFF22D3EE).withAlpha(210)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    if (fadeInPx > 1.5) {
      final p = Path()
        ..moveTo(0, 0)
        ..lineTo(fadeInPx, 0)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(p, shade);
      canvas.drawLine(Offset(0, size.height), Offset(fadeInPx, 0), stroke);
    }
    if (fadeOutPx > 1.5) {
      final startX = (size.width - fadeOutPx).clamp(0.0, size.width).toDouble();
      final p = Path()
        ..moveTo(startX, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(p, shade);
      canvas.drawLine(Offset(startX, 0), Offset(size.width, size.height), stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _AudioFadePainter oldDelegate) =>
      oldDelegate.fadeInPx != fadeInPx || oldDelegate.fadeOutPx != fadeOutPx;
}
