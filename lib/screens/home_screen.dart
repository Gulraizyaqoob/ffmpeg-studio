import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import '../services/ffmpeg_service.dart';
import '../services/ai_tools_service.dart';
import '../widgets/color_picker_dialog.dart';
import '../widgets/properties_panel.dart';
import '../widgets/timeline_panel.dart';
import '../widgets/ai_tools_tab.dart';
import '../widgets/shortcut_handler.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final List<VideoClipItem> _clips = [];
  String? _selectedClipId;
  String _selectedClipTarget = 'video'; // 'video' or 'audio'

  final List<TimelineLayer> _layers = [];
  final Map<String, LayerStyle> _layerStyles = {};
  String? _selectedLayerId;

  // Non-Destructive C1 Captions Track
  final List<CaptionItem> _captions = [];
  String? _selectedCaptionId;
  CaptionTrackStyle _captionStyle = CaptionTrackStyle();
  String? _activeSrtPath;

  // Undo / Redo History Stacks
  final List<ProjectSnapshot> _undoStack = [];
  final List<ProjectSnapshot> _redoStack = [];

  bool _isProcessing = false;
  bool _isCaptioning = false;
  bool _isDragging = false;
  bool _batchMode = true;
  bool _autoDucking = true;
  bool _isFullScreen = false;
  bool _showResourcesPanel = true;
  bool _showStatusCard = false;
  String _gpuMode = 'cpu'; // 'cpu', 'nvenc', 'qsv'

  double _progress = 0.0;
  // Tabs: 0: Props, 1: Text, 2: Edit, 3: Video, 4: Audio, 5: Convert, 6: Pro, 7: AI
  int _selectedTab = 0;
  String? _outputFolder;
  String? _lastOutputPath;
  String? _previewPath;
  String _statusMessage = 'Ready.';

  late final Player _player = Player();
  late final VideoController _videoController = VideoController(_player);
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;
  StreamSubscription<bool>? _playSub;

  Duration _currentPos = Duration.zero;
  Duration _totalDur = const Duration(seconds: 30);
  double _currentVideoFps = 30.0;
  double _videoAspectRatio = 16.0 / 9.0;
  String _videoResolutionBadge = '';
  bool _isPlaying = false;
  double _volume = 100.0;
  double _lastVolume = 100.0;
  double _pixelsPerSecond = 24.0;
  double _timelineHeightFraction = 0.38; // Draggable timeline height (22% to 72%)

  final _propTextController = TextEditingController();
  final _startController = TextEditingController(text: '00:00:00');
  final _endController = TextEditingController(text: '00:00:10');
  final _cutStartController = TextEditingController(text: '00:00:05');
  final _cutEndController = TextEditingController(text: '00:00:10');
  final _splitController = TextEditingController(text: '60');
  final _frameTimeController = TextEditingController(text: '00:00:05');

  String _selectedTransition = 'dissolve';
  double _transitionDuration = 1.0;

  // Text Tab & Typography State
  final _textController = TextEditingController(text: 'FFmpeg Studio');
  String _textPosition = 'bottom';
  String _textColor = '#FFFFFF';
  double _textSize = 48;
  String _selectedFontName = 'Arial';
  String? _customFontPath;
  String _textAlign = 'center'; // 'left', 'center', 'right'
  String _textCase = 'normal'; // 'normal', 'upper', 'lower', 'title'
  double _letterSpacing = 0.0;
  double _lineSpacing = 1.2;
  double _textBgOpacity = 0.55;
  bool _textIsBold = true;
  bool _textHasStroke = false;
  String _textStrokeColor = '#000000';
  double _textStrokeWidth = 2.0;

  // Whisper Controls inside Text Tab
  String _whisperLang = 'auto';
  String _whisperModel = 'small';

  String _selectedColorPreset = 'Default (Reset)';
  double _brightness = 0.0;
  double _contrast = 1.0;
  double _saturation = 1.0;

  double _selectedSpeed = 2.0;
  int _selectedHeight = 720;
  String _selectedRotate = '90_cw';
  String _selectedAudioFormat = 'mp3';
  double _selectedVolume = 2.0;
  int _compressCrf = 28;
  String _targetFormat = 'mp4';
  String _selectedExportPreset = 'youtube_1080p';

  bool _isTextWatermark = false;
  String? _watermarkPath;
  String _watermarkPosition = 'bottom_right';
  double _logoWidth = 150;
  final _wmTextController = TextEditingController(text: '© My Channel');
  double _wmTextSize = 36;
  double _wmOpacity = 0.6;
  String _wmTextColor = '#FFFFFF';

  String? _replaceAudioPath;
  String? _srtPath;
  bool _styledPopUpSrt = true;

  bool get _isAnyBusy => _isProcessing || _isCaptioning;

  List<String> get _videoPaths => _clips.map((c) => c.path).toList();

  List<TimelineLayer> get _exportableLayers => _layers
      .where((l) => l.type != 'empty_video' && l.type != 'empty_audio')
      .toList();

  VideoClipItem? get _selectedClip {
    if (_selectedClipId == null) return null;
    for (final c in _clips) {
      if (c.id == _selectedClipId) return c;
    }
    return null;
  }

  VideoClipItem? get _activePreviewClip {
    if (_selectedClip != null) return _selectedClip;
    if (_previewPath != null) {
      for (final c in _clips) {
        if (c.path == _previewPath) return c;
      }
    }
    return _clips.isNotEmpty ? _clips.first : null;
  }

  TimelineLayer? get _selectedLayer {
    if (_selectedLayerId == null) return null;
    for (final l in _layers) {
      if (l.id == _selectedLayerId) return l;
    }
    return null;
  }

  CaptionItem? get _selectedCaption {
    if (_selectedCaptionId == null) return null;
    for (final c in _captions) {
      if (c.id == _selectedCaptionId) return c;
    }
    return null;
  }

  CaptionItem? get _activeCaptionAtPlayhead {
    if (!_captionStyle.isVisible || _captions.isEmpty) return null;
    final t = _currentSec;
    for (final cap in _captions) {
      if (t >= cap.startSec && t <= cap.endSec) {
        return cap;
      }
    }
    return null;
  }

  String get _activeFontPath =>
      _customFontPath ??
      FFmpegService.windowsFonts[_selectedFontName] ??
      r'C:\Windows\Fonts\arial.ttf';

  double get _currentSec => _currentPos.inMilliseconds / 1000.0;

  double get _totalSec {
    double maxSec = _totalDur.inMilliseconds / 1000.0;
    if (maxSec < 15.0) maxSec = 15.0;
    for (final c in _clips) {
      if (c.endSec > maxSec) maxSec = c.endSec + 5;
    }
    for (final l in _layers) {
      if (l.type != 'empty_video' &&
          l.type != 'empty_audio' &&
          l.endSec > maxSec) {
        maxSec = l.endSec + 5;
      }
    }
    for (final cap in _captions) {
      if (cap.endSec > maxSec) maxSec = cap.endSec + 5;
    }
    return maxSec;
  }

  @override
  void initState() {
    super.initState();
    _posSub = _player.stream.position.listen((pos) {
      if (mounted) setState(() => _currentPos = pos);
    });
    _durSub = _player.stream.duration.listen((dur) {
      if (mounted && dur.inMilliseconds > 0) setState(() => _totalDur = dur);
    });
    _playSub = _player.stream.playing.listen((playing) {
      if (mounted) setState(() => _isPlaying = playing);
    });
  }

  @override
  void dispose() {
    AiToolsService.cancelActiveTask();
    _posSub?.cancel();
    _durSub?.cancel();
    _playSub?.cancel();
    _player.dispose();
    _propTextController.dispose();
    _startController.dispose();
    _endController.dispose();
    _cutStartController.dispose();
    _cutEndController.dispose();
    _splitController.dispose();
    _frameTimeController.dispose();
    _textController.dispose();
    _wmTextController.dispose();
    super.dispose();
  }

  void _setStatus(String msg) {
    if (!mounted) return;
    setState(() {
      _statusMessage = msg;
      _showStatusCard = true;
    });
  }

  Future<({double ratio, String badge})> _probeVideoDimensions(
      String path) async {
    try {
      final res = await Process.run(FFmpegService.ffmpegPath, ['-i', path]);
      final err = res.stderr.toString();
      final m = RegExp(r'Video:.*?,\s*(\d{2,5})x(\d{2,5})').firstMatch(err);
      if (m != null) {
        final w = int.tryParse(m.group(1)!) ?? 1920;
        final h = int.tryParse(m.group(2)!) ?? 1080;
        if (w > 0 && h > 0) {
          final isRotated =
              RegExp(r'rotation of\s+-?(?:90|270)', caseSensitive: false)
                  .hasMatch(err);
          final effW = isRotated ? h : w;
          final effH = isRotated ? w : h;
          final ratio = (effW / effH).clamp(0.35, 3.0);
          return (ratio: ratio, badge: '${effW}x$effH');
        }
      }
    } catch (_) {}
    return (ratio: 16.0 / 9.0, badge: '');
  }

  ProjectSnapshot _captureSnapshot() {
    return ProjectSnapshot(
      clips: _clips.map((c) => c.copy()).toList(),
      layersData: _layers.map(ProjectFileService.layerToJson).toList(),
      layerStyles: _layerStyles.map((k, v) => MapEntry(k, v.copy())),
      captions: _captions.map((c) => c.copy()).toList(),
      captionStyle: _captionStyle.copy(),
      brightness: _brightness,
      contrast: _contrast,
      saturation: _saturation,
    );
  }

  void _pushHistory() {
    _undoStack.add(_captureSnapshot());
    if (_undoStack.length > 30) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  void _restoreSnapshot(ProjectSnapshot snap) {
    setState(() {
      _clips
        ..clear()
        ..addAll(snap.clips.map((c) => c.copy()));
      _layers
        ..clear()
        ..addAll(snap.layersData.map(ProjectFileService.layerFromJson));
      _layerStyles
        ..clear()
        ..addAll(snap.layerStyles.map((k, v) => MapEntry(k, v.copy())));
      _captions
        ..clear()
        ..addAll(snap.captions.map((c) => c.copy()));
      _captionStyle = snap.captionStyle.copy();
      _brightness = snap.brightness;
      _contrast = snap.contrast;
      _saturation = snap.saturation;

      if (_selectedClipId != null &&
          !_clips.any((c) => c.id == _selectedClipId)) {
        _selectedClipId = _clips.isNotEmpty ? _clips.last.id : null;
      }
      if (_selectedLayerId != null &&
          !_layers.any((l) => l.id == _selectedLayerId)) {
        _selectedLayerId = null;
      }
      if (_selectedCaptionId != null &&
          !_captions.any((c) => c.id == _selectedCaptionId)) {
        _selectedCaptionId = null;
      }
    });
  }

  void _undo() {
    if (_undoStack.isEmpty || _isProcessing) return;
    _redoStack.add(_captureSnapshot());
    final prev = _undoStack.removeLast();
    _restoreSnapshot(prev);
    _setStatus('Undo applied.');
  }

  void _redo() {
    if (_redoStack.isEmpty || _isProcessing) return;
    _undoStack.add(_captureSnapshot());
    final next = _redoStack.removeLast();
    _restoreSnapshot(next);
    _setStatus('Redo applied.');
  }

  Future<void> _saveProject() async {
    final chosen = await FilePicker.platform.saveFile(
      dialogTitle: 'Save FFmpeg Studio Project',
      fileName: 'project.ffproj',
      type: FileType.custom,
      allowedExtensions: ['ffproj'],
    );
    if (chosen == null) return;
    final savePath = chosen.toLowerCase().endsWith('.ffproj')
        ? chosen
        : '$chosen.ffproj';

    await ProjectFileService.saveProject(
      filePath: savePath,
      clips: _clips,
      layers: _layers,
      layerStyles: _layerStyles,
      captions: _captions,
      captionStyle: _captionStyle,
      brightness: _brightness,
      contrast: _contrast,
      saturation: _saturation,
    );
    setState(() {
      _lastOutputPath = savePath;
      _statusMessage = 'Project saved: ${p.basename(savePath)}';
      _showStatusCard = true;
    });
  }

  Future<void> _loadProject() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Open FFmpeg Studio Project',
      type: FileType.custom,
      allowedExtensions: ['ffproj'],
    );
    if (res == null || res.files.single.path == null) return;
    final projPath = res.files.single.path!;

    try {
      final loaded = await ProjectFileService.loadProject(projPath);
      final loadedClips = loaded['clips'] as List<VideoClipItem>;
      final loadedLayers = loaded['layers'] as List<TimelineLayer>;
      final loadedStyles = loaded['layerStyles'] as Map<String, LayerStyle>;
      final loadedCaptions = loaded['captions'] as List<CaptionItem>? ?? [];
      final loadedCapStyle =
          loaded['captionStyle'] as CaptionTrackStyle? ?? CaptionTrackStyle();

      _pushHistory();
      setState(() {
        _clips
          ..clear()
          ..addAll(loadedClips);
        _layers
          ..clear()
          ..addAll(loadedLayers);
        _layerStyles
          ..clear()
          ..addAll(loadedStyles);
        _captions
          ..clear()
          ..addAll(loadedCaptions);
        _captionStyle = loadedCapStyle;
        _brightness = loaded['brightness'] as double;
        _contrast = loaded['contrast'] as double;
        _saturation = loaded['saturation'] as double;
        _selectedClipId = _clips.isNotEmpty ? _clips.first.id : null;
        _selectedLayerId = null;
        _selectedCaptionId = null;
        _statusMessage = 'Project loaded: ${p.basename(projPath)}';
        _showStatusCard = true;
      });
      if (_clips.isNotEmpty) {
        await _loadPreview(_clips.first.path, autoPlay: false);
      }
    } catch (e) {
      _setStatus('Error loading project: $e');
    }
  }

  Future<void> _importAnyResource() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import Project Resource (Video, Audio, Image, SRT)',
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: [
        'mp4',
        'mov',
        'mkv',
        'avi',
        'webm',
        'mp3',
        'wav',
        'm4a',
        'aac',
        'png',
        'jpg',
        'jpeg',
        'webp',
        'srt',
      ],
    );
    if (res == null) return;
    for (final path in res.paths.whereType<String>()) {
      await _addMediaToTimeline(path, autoPlay: false);
    }
  }

  Future<void> _addMediaToTimeline(String path, {bool autoPlay = false}) async {
    if (!File(path).existsSync()) return;
    final ext = p.extension(path).toLowerCase();
    const audioExts = {'.mp3', '.wav', '.m4a', '.aac', '.ogg'};
    const imageExts = {'.png', '.jpg', '.jpeg', '.webp'};

    if (ext == '.srt') {
      await _loadSrtIntoCaptionsTrack(path);
      return;
    }

    _pushHistory();

    if (audioExts.contains(ext)) {
      final dur = await ClipService.probeDurationSec(path);
      final newLayer = TimelineLayer(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        type: 'audio',
        name: p.basename(path),
        content: path,
        startSec: _currentSec,
        endSec: _currentSec + dur,
      );
      setState(() {
        _layers.add(newLayer);
        _layerStyles.putIfAbsent(newLayer.id, () => LayerStyle());
        _selectedLayerId = newLayer.id;
        _selectedClipId = null;
        _selectedCaptionId = null;
        _selectedTab = 0;
        _statusMessage = 'Added Audio: ${p.basename(path)}';
      });
      return;
    }

    if (imageExts.contains(ext)) {
      final newLayer = TimelineLayer(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        type: 'image',
        name: p.basename(path),
        content: path,
        startSec: _currentSec,
        endSec: _currentSec + 5.0,
        position: 'center',
        size: 180,
      );
      setState(() {
        _layers.add(newLayer);
        _layerStyles[newLayer.id] = LayerStyle();
        _selectedLayerId = newLayer.id;
        _selectedClipId = null;
        _selectedCaptionId = null;
        _selectedTab = 0;
        _statusMessage = 'Added Image Layer: ${p.basename(path)}';
      });
      return;
    }

    final durSec = await ClipService.probeDurationSec(path);
    double startAt = 0.0;
    for (final c in _clips) {
      if (c.endSec > startAt) startAt = c.endSec;
    }

    final newClip = VideoClipItem(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      path: path,
      name: p.basename(path),
      startSec: startAt,
      durationSec: durSec,
      sourceDurationSec: durSec,
      hasAudio: true,
      isAudioLinked: true,
    );

    setState(() {
      _clips.add(newClip);
      _selectedClipId = newClip.id;
      _selectedClipTarget = 'video';
      _selectedLayerId = null;
      _selectedCaptionId = null;
      _selectedTab = 0;
      _statusMessage = 'Loaded on V1 + A1: ${newClip.name}';
    });

    await _loadPreview(path, autoPlay: autoPlay);
  }

  void _handleAddLayerAction(String type) {
    if (type == 'video_track') {
      _pushHistory();
      setState(() {
        _layers.add(TimelineLayer(
          id: 'open_v_${DateTime.now().microsecondsSinceEpoch}',
          type: 'empty_video',
          name: 'Open Video Layer',
          content: '',
          startSec: 0,
          endSec: 5,
        ));
        _statusMessage =
            'Added new Video Layer (V2+) — click it to add Video, Image, Text, or Shape.';
      });
      return;
    }
    if (type == 'audio_track') {
      _pushHistory();
      setState(() {
        _layers.add(TimelineLayer(
          id: 'open_a_${DateTime.now().microsecondsSinceEpoch}',
          type: 'empty_audio',
          name: 'Open Audio Layer',
          content: '',
          startSec: 0,
          endSec: 5,
        ));
        _statusMessage =
            'Added new Audio Layer (A2+) — click it to add Audio or Music.';
      });
      return;
    }
    _showAddLayerDialog(type);
  }

  Future<void> _populateEmptyTrack(int idx, String itemType) async {
    if (idx < 0 || idx >= _layers.length) return;
    final id = _layers[idx].id;

    if (itemType == 'video') {
      final res = await FilePicker.platform.pickFiles(type: FileType.video);
      if (res == null || res.files.single.path == null) return;
      final vidPath = res.files.single.path!;
      setState(() => _layers.removeAt(idx));
      await _addMediaToTimeline(vidPath, autoPlay: false);
      return;
    }

    if (itemType == 'audio') {
      final res = await FilePicker.platform.pickFiles(type: FileType.audio);
      if (res == null || res.files.single.path == null) return;
      final audPath = res.files.single.path!;
      final dur = await ClipService.probeDurationSec(audPath);
      _pushHistory();
      final filled = TimelineLayer(
        id: id,
        type: 'audio',
        name: p.basename(audPath),
        content: audPath,
        startSec: _currentSec,
        endSec: _currentSec + dur,
      );
      setState(() {
        _layers[idx] = filled;
        _layerStyles[id] = LayerStyle();
      });
      _selectLayer(filled);
      return;
    }

    if (itemType == 'image') {
      final res = await FilePicker.platform.pickFiles(type: FileType.image);
      if (res == null || res.files.single.path == null) return;
      final imgPath = res.files.single.path!;
      _pushHistory();
      final filled = TimelineLayer(
        id: id,
        type: 'image',
        name: p.basename(imgPath),
        content: imgPath,
        startSec: _currentSec,
        endSec: _currentSec + 5.0,
        position: 'center',
        size: 180,
      );
      setState(() {
        _layers[idx] = filled;
        _layerStyles[id] = LayerStyle();
      });
      _selectLayer(filled);
      return;
    }

    if (itemType == 'text') {
      _pushHistory();
      final txt = _textController.text.trim().isEmpty
          ? 'New Text'
          : _textController.text.trim();
      final filled = TimelineLayer(
        id: id,
        type: 'text',
        name: txt,
        content: txt,
        startSec: _currentSec,
        endSec: _currentSec + 5.0,
        position: 'center',
        size: _textSize.round(),
        color: _textColor,
        fontPath: _activeFontPath,
        align: _textAlign,
        textCase: _textCase,
        letterSpacing: _letterSpacing,
        lineSpacing: _lineSpacing,
        bgOpacity: _textBgOpacity,
        isBold: _textIsBold,
      );
      setState(() {
        _layers[idx] = filled;
        _layerStyles[id] = LayerStyle(
          hasStroke: _textHasStroke,
          strokeColor: _textStrokeColor,
          strokeWidth: _textStrokeWidth,
        );
      });
      _selectLayer(filled);
      return;
    }

    if (itemType == 'shape') {
      _pushHistory();
      final filled = TimelineLayer(
        id: id,
        type: 'shape',
        name: 'Rectangle Box',
        content: 'rectangle',
        startSec: _currentSec,
        endSec: _currentSec + 5.0,
        position: 'center',
        size: 160,
        color: '#06B6D4',
        bgOpacity: 0.75,
      );
      setState(() {
        _layers[idx] = filled;
        _layerStyles[id] = LayerStyle(
          hasStroke: false,
          strokeColor: '#FFFFFF',
          strokeWidth: 3.0,
        );
      });
      _selectLayer(filled);
    }
  }

  Future<void> _loadSrtIntoCaptionsTrack(String srtPath) async {
    final loaded = await AiToolsService.loadCaptionsFromSrt(srtPath);
    if (loaded.isEmpty) {
      _setStatus('No valid subtitle entries found in SRT.');
      return;
    }
    _pushHistory();
    setState(() {
      _activeSrtPath = srtPath;
      _captions
        ..clear()
        ..addAll(loaded);
      _selectedCaptionId = _captions.first.id;
      _selectedClipId = null;
      _selectedLayerId = null;
      _captionStyle.isVisible = true;
      _statusMessage = 'Loaded ${loaded.length} captions onto C1 Track!';
      _showStatusCard = true;
    });
  }

  Future<void> _importSrtToTimeline() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import .SRT Subtitles onto C1 Track',
      type: FileType.custom,
      allowedExtensions: ['srt'],
    );
    if (res == null || res.files.single.path == null) return;
    await _loadSrtIntoCaptionsTrack(res.files.single.path!);
  }

  void _addCaptionAtPlayhead() {
    _pushHistory();
    final start = _currentSec;
    final newCap = CaptionItem(
      id: 'cap_${DateTime.now().microsecondsSinceEpoch}',
      startSec: start,
      endSec: start + 3.0,
      text: _captionStyle.isRtl ? 'نیا کیپشن یہاں لکھیں' : 'New Caption Text',
    );
    setState(() {
      _captions.add(newCap);
      _captions.sort((a, b) => a.startSec.compareTo(b.startSec));
      _selectedCaptionId = newCap.id;
      _selectedClipId = null;
      _selectedLayerId = null;
      _captionStyle.isVisible = true;
      _selectedTab = 0;
      _statusMessage =
          'Added caption block on C1 at ${start.toStringAsFixed(1)}s';
    });
  }

  void _selectCaption(CaptionItem cap) {
    setState(() {
      _selectedCaptionId = cap.id;
      _selectedClipId = null;
      _selectedLayerId = null;
      _selectedTab = 0;
      _statusMessage =
          'Selected Caption (${cap.startSec.toStringAsFixed(1)}s–${cap.endSec.toStringAsFixed(1)}s)';
    });
  }

  void _deleteCaption(CaptionItem cap) {
    _pushHistory();
    setState(() {
      _captions.removeWhere((c) => c.id == cap.id);
      if (_selectedCaptionId == cap.id) _selectedCaptionId = null;
      _statusMessage = 'Deleted caption block from C1 Track.';
    });
  }

  void _addShapeLayer(String shapeType) {
    _pushHistory();
    final labels = {
      'rectangle': 'Rectangle Box',
      'circle': 'Circle Shape',
      'rounded_box': 'Rounded Box',
      'line': 'Accent Line',
    };
    final newLayer = TimelineLayer(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      type: 'shape',
      name: labels[shapeType] ?? 'Shape',
      content: shapeType,
      startSec: _currentSec,
      endSec: _currentSec + 5.0,
      position: 'center',
      size: 160,
      color: '#06B6D4',
      bgOpacity: 0.75,
    );
    setState(() {
      _layers.add(newLayer);
      _layerStyles[newLayer.id] = LayerStyle(
        hasStroke: false,
        strokeColor: '#FFFFFF',
        strokeWidth: 3.0,
      );
      _selectedLayerId = newLayer.id;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _selectedTab = 0;
      _statusMessage =
          'Added ${newLayer.name} — Edit Fill Color & Stroke in Props panel.';
    });
  }

  void _addPresetTextLayer(String presetKind) {
    _pushHistory();
    String defaultTxt = _textController.text.trim();
    double sizeVal = _textSize;
    String posVal = _textPosition;

    if (presetKind == 'title') {
      defaultTxt = defaultTxt.isEmpty ? 'Main Heading Title' : defaultTxt;
      sizeVal = 64;
      posVal = 'center';
    } else if (presetKind == 'subtitle') {
      defaultTxt = defaultTxt.isEmpty ? 'Subtitle Caption Text' : defaultTxt;
      sizeVal = 42;
      posVal = 'bottom';
    } else if (presetKind == 'body') {
      defaultTxt = defaultTxt.isEmpty ? 'Body description text' : defaultTxt;
      sizeVal = 30;
      posVal = 'bottom_left';
    }

    _textController.text = defaultTxt;
    final newLayer = TimelineLayer(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      type: 'text',
      name: defaultTxt,
      content: defaultTxt,
      startSec: _currentSec,
      endSec: _currentSec + 5.0,
      position: posVal,
      size: sizeVal.round(),
      color: _textColor,
      fontPath: _activeFontPath,
      align: _textAlign,
      textCase: _textCase,
      letterSpacing: _letterSpacing,
      lineSpacing: _lineSpacing,
      bgOpacity: _textBgOpacity,
      isBold: _textIsBold,
    );
    setState(() {
      _layers.add(newLayer);
      _layerStyles[newLayer.id] = LayerStyle(
        hasStroke: _textHasStroke,
        strokeColor: _textStrokeColor,
        strokeWidth: _textStrokeWidth,
      );
      _selectedLayerId = newLayer.id;
      _selectedClipId = null;
      _selectedCaptionId = null;
      _propTextController.text = defaultTxt;
      _statusMessage = 'Added text layer: $defaultTxt';
    });
  }

  void _selectClip(VideoClipItem clip, String target) async {
    setState(() {
      _selectedClipId = clip.id;
      _selectedClipTarget = target;
      _selectedLayerId = null;
      _selectedCaptionId = null;
      _selectedTab = 0;
      _statusMessage = target == 'audio'
          ? 'Selected Audio (A1): ${clip.name}'
          : 'Selected Video (V1): ${clip.name}';
    });
    if (_previewPath != clip.path) {
      await _loadPreview(clip.path, autoPlay: false);
    }
    _player.setVolume(
        (!clip.hasAudio || clip.isAudioMuted) ? 0.0 : _volume * clip.volume);
    _player.setRate(clip.speed);
  }

  void _selectLayer(TimelineLayer layer) {
    setState(() {
      _selectedLayerId = layer.id;
      _selectedClipId = null;
      _selectedCaptionId = null;
      final st = _layerStyles.putIfAbsent(layer.id, () => LayerStyle());
      if (layer.type == 'text') {
        _propTextController.text = layer.content;
        _textController.text = layer.content;
        _textSize = layer.size.toDouble();
        _textColor = ColorUtils.toHex(ColorUtils.parseColor(layer.color));
        _textAlign = layer.align;
        _textCase = layer.textCase;
        _letterSpacing = layer.letterSpacing;
        _lineSpacing = layer.lineSpacing;
        _textBgOpacity = layer.bgOpacity;
        _textIsBold = layer.isBold;
        _textHasStroke = st.hasStroke;
        _textStrokeColor = st.strokeColor;
        _textStrokeWidth = st.strokeWidth;
        _selectedTab = 1;
      } else {
        _selectedTab = 0;
      }
      _statusMessage = 'Selected ${layer.type.toUpperCase()}: ${layer.name}';
    });
  }

  void _deleteSelected() {
    if (_selectedCaptionId != null) {
      final cap = _selectedCaption;
      if (cap != null) _deleteCaption(cap);
      return;
    }
    if (_selectedLayerId != null) {
      _pushHistory();
      setState(() {
        _layers.removeWhere((l) => l.id == _selectedLayerId);
        _layerStyles.remove(_selectedLayerId);
        _selectedLayerId = null;
        _statusMessage = 'Layer deleted.';
      });
      return;
    }
    final clip = _selectedClip;
    if (clip != null) {
      _pushHistory();
      if (_selectedClipTarget == 'audio') {
        setState(() {
          clip.hasAudio = false;
          _selectedClipTarget = 'video';
          _statusMessage = 'Audio track (A1) deleted for ${clip.name}.';
        });
        _player.setVolume(0.0);
      } else {
        setState(() {
          _clips.removeWhere((c) => c.id == clip.id);
          _selectedClipId = _clips.isNotEmpty ? _clips.last.id : null;
          if (_clips.isEmpty) {
            _previewPath = null;
            _videoResolutionBadge = '';
            _player.stop();
          }
          _statusMessage = 'Video clip deleted from timeline.';
        });
      }
    }
  }

  void _duplicateClip(VideoClipItem clip) {
    _pushHistory();
    final dup = clip.copy(
      newId: 'dup_${DateTime.now().microsecondsSinceEpoch}',
      newStartSec: clip.endSec + 0.1,
    );
    setState(() {
      _clips.add(dup);
      _selectedClipId = dup.id;
      _statusMessage = 'Duplicated clip: ${clip.name}';
    });
  }

  void _changeClipSpeed(VideoClipItem clip, double speed) {
    _pushHistory();
    setState(() {
      clip.speed = speed;
      _statusMessage = 'Set clip speed to ${speed.toStringAsFixed(1)}x';
    });
    if (_activePreviewClip?.id == clip.id) {
      _player.setRate(speed);
    }
  }

  void _toggleClipMute(VideoClipItem clip) {
    _pushHistory();
    setState(() {
      clip.isAudioMuted = !clip.isAudioMuted;
      _statusMessage = clip.isAudioMuted
          ? 'Muted audio (A1) for ${clip.name}'
          : 'Unmuted audio (A1) for ${clip.name}';
    });
    if (_activePreviewClip?.id == clip.id) {
      _player.setVolume(
          (!clip.hasAudio || clip.isAudioMuted) ? 0.0 : _volume * clip.volume);
    }
  }

  void _toggleMute() {
    setState(() {
      if (_volume > 0) {
        _lastVolume = _volume;
        _volume = 0;
      } else {
        _volume = _lastVolume > 0 ? _lastVolume : 100.0;
      }
    });
    _player.setVolume(_volume);
  }

  String _formatDuration(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final mins = two(d.inMinutes.remainder(60));
    final secs = two(d.inSeconds.remainder(60));
    return d.inHours > 0 ? '${two(d.inHours)}:$mins:$secs' : '$mins:$secs';
  }

  String _formatFfmpegDuration(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes.remainder(60))}:${two(d.inSeconds.remainder(60))}';
  }

  List<double> _buildColorMatrix() {
    final s = _saturation, c = _contrast, b = _brightness * 255.0;
    final sr = (1.0 - s) * 0.2126,
        sg = (1.0 - s) * 0.7152,
        sb = (1.0 - s) * 0.0722;
    final t = 128.0 * (1.0 - c) + b;
    return [
      (sr + s) * c, sg * c, sb * c, 0, t,
      sr * c, (sg + s) * c, sb * c, 0, t,
      sr * c, sg * c, (sb + s) * c, 0, t,
      0, 0, 0, 1, 0,
    ];
  }

  Future<void> _loadPreview(String path, {bool autoPlay = false}) async {
    if (!File(path).existsSync()) return;
    final wasEmpty = _previewPath == null;
    setState(() => _previewPath = path);

    AiToolsService.probeFps(path).then((fps) {
      if (mounted && _previewPath == path) {
        setState(() => _currentVideoFps = fps);
      }
    });

    _probeVideoDimensions(path).then((dim) {
      if (mounted && _previewPath == path) {
        setState(() {
          _videoAspectRatio = dim.ratio;
          _videoResolutionBadge = dim.badge;
        });
      }
    });

    // Wait for the Video widget & Windows GPU texture to mount before opening media
    await WidgetsBinding.instance.endOfFrame;
    if (wasEmpty) {
      await Future.delayed(const Duration(milliseconds: 120));
    }
    if (!mounted || _previewPath != path) return;

    await _player.open(Media(path), play: autoPlay);
    await _player.setVolume(_volume);
  }

  /// Smart Play/Pause: automatically reloads media if player stalled on first import
  Future<void> _togglePlayPause() async {
    final targetPath = _previewPath ?? _activePreviewClip?.path;
    if (targetPath == null || !File(targetPath).existsSync()) return;

    final hasLoadedMedia = _player.state.playlist.medias.isNotEmpty;
    if (!hasLoadedMedia) {
      await _loadPreview(targetPath, autoPlay: true);
      return;
    }

    if (_player.state.completed) {
      await _player.seek(Duration.zero);
      await _player.play();
      return;
    }

    await _player.playOrPause();
  }

  Future<void> _seekToSeconds(double sec) async {
    final maxD = (_totalDur.inMilliseconds / 1000.0).clamp(0.1, 99999.0);
    final clamped = sec.clamp(0.0, maxD);
    await _player.seek(Duration(milliseconds: (clamped * 1000).round()));
  }

  Future<void> _stepFrames(int frames) async {
    if (_previewPath == null) return;
    if (_isPlaying) {
      await _player.pause();
    }
    final fps = _currentVideoFps > 0 ? _currentVideoFps : 30.0;
    final stepSec = frames / fps;
    await _seekToSeconds(_currentSec + stepSec);
  }

  Future<void> _pickVideos() async {
    final result = await FilePicker.platform
        .pickFiles(type: FileType.video, allowMultiple: true);
    if (result != null) {
      final newPaths = result.paths.whereType<String>().toList();
      for (final path in newPaths) {
        await _addMediaToTimeline(path, autoPlay: false);
      }
    }
  }

  Future<void> _pickOutputFolder() async {
    final dir = await FilePicker.platform
        .getDirectoryPath(dialogTitle: 'Select Output Folder');
    if (dir != null) {
      setState(() {
        _outputFolder = dir;
        FFmpegService.customOutputDir = dir;
        _statusMessage = 'Output folder set to: $dir';
        _showStatusCard = true;
      });
    }
  }

  void _clearOutputFolder() {
    setState(() {
      _outputFolder = null;
      FFmpegService.customOutputDir = null;
      _statusMessage = 'Output folder reset to original video folder.';
    });
  }

  Future<void> _openOutputFolder() async {
    final target = _lastOutputPath ?? _outputFolder;
    if (target == null) return;
    if (FileSystemEntity.isDirectorySync(target)) {
      await Process.run('explorer', [target]);
    } else if (FileSystemEntity.isFileSync(target)) {
      await Process.run('explorer', ['/select,', target]);
    } else {
      await Process.run('explorer', [p.dirname(target)]);
    }
  }

  Future<void> _pickSingleFile(FileType type, List<String>? exts,
      void Function(String) onPicked) async {
    final result = await FilePicker.platform.pickFiles(
      type: exts != null ? FileType.custom : type,
      allowedExtensions: exts,
    );
    if (result != null && result.files.single.path != null) {
      setState(() => onPicked(result.files.single.path!));
    }
  }

  Future<void> _runBladeSplit() async {
    final targetClip = _activePreviewClip;
    if (targetClip == null || _isProcessing) return;
    if (_currentPos.inMilliseconds <= 100) {
      _setStatus('Move the Cyan Playhead forward before clicking Split.');
      return;
    }
    _pushHistory();
    final splitTime = _formatFfmpegDuration(_currentPos);
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.0;
      _statusMessage = 'Blade splitting at $splitTime...';
    });
    try {
      final parts = await FFmpegService.bladeSplitAt(
        targetClip.path,
        splitTime,
        onProgress: (val) => setState(() => _progress = val),
      );
      final dur1 = await ClipService.probeDurationSec(parts[0]);
      final dur2 = await ClipService.probeDurationSec(parts[1]);

      setState(() {
        final idx = _clips.indexOf(targetClip);
        final c1 = VideoClipItem(
          id: '${DateTime.now().microsecondsSinceEpoch}_1',
          path: parts[0],
          name: p.basename(parts[0]),
          startSec: targetClip.startSec,
          durationSec: dur1,
          sourceDurationSec: dur1,
          hasAudio: targetClip.hasAudio,
          isAudioLinked: targetClip.isAudioLinked,
        );
        final c2 = VideoClipItem(
          id: '${DateTime.now().microsecondsSinceEpoch}_2',
          path: parts[1],
          name: p.basename(parts[1]),
          startSec: targetClip.startSec + dur1,
          durationSec: dur2,
          sourceDurationSec: dur2,
          hasAudio: targetClip.hasAudio,
          isAudioLinked: targetClip.isAudioLinked,
        );
        if (idx != -1) {
          _clips.removeAt(idx);
          _clips.insertAll(idx, [c1, c2]);
        } else {
          _clips.addAll([c1, c2]);
        }
        _selectedClipId = c1.id;
        _lastOutputPath = parts.first;
        _statusMessage = 'Split complete at $splitTime!';
      });
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  Future<void> _applySelectedClipEdits() async {
    final clip = _selectedClip;
    if (clip == null || _isProcessing) return;
    _pushHistory();
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.2;
      _statusMessage = 'Rendering clip edits ($_gpuMode)...';
    });
    try {
      final out = await ClipService.renderClipEdits(
        clip,
        gpuMode: _gpuMode,
        onProgress: (v) => setState(() => _progress = v),
      );
      final newDur = await ClipService.probeDurationSec(out);
      setState(() {
        clip.path = out;
        clip.name = p.basename(out);
        clip.trimStartSec = 0.0;
        clip.durationSec = newDur;
        clip.sourceDurationSec = newDur;
        clip.scale = 1.0;
        clip.rotation = 0.0;
        clip.opacity = 1.0;
        clip.xPos = 0.5;
        clip.yPos = 0.5;
        clip.speed = 1.0;
        clip.fadeInSec = 0.0;
        clip.fadeOutSec = 0.0;
        _lastOutputPath = out;
        _statusMessage = 'Clip edits saved: ${p.basename(out)}';
      });
      await _loadPreview(out, autoPlay: true);
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  Future<void> _showAddLayerDialog(String type) async {
    final startCtrl = TextEditingController(text: _currentSec.toStringAsFixed(0));
    final endCtrl =
        TextEditingController(text: (_currentSec + 5).toStringAsFixed(0));
    final textCtrl = TextEditingController(text: _textController.text);
    String? pickedFile;
    String pos = 'center';
    double size = type == 'image' ? 180 : 48;

    if (type == 'image') {
      final res = await FilePicker.platform.pickFiles(type: FileType.image);
      if (res == null || res.files.single.path == null) return;
      pickedFile = res.files.single.path!;
    } else if (type == 'audio') {
      final res = await FilePicker.platform.pickFiles(type: FileType.audio);
      if (res == null || res.files.single.path == null) return;
      pickedFile = res.files.single.path!;
      final dur = await ClipService.probeDurationSec(pickedFile);
      endCtrl.text = (_currentSec + dur).toStringAsFixed(1);
    }

    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF151E32),
          title: Text(type == 'audio'
              ? 'Add Audio Layer (Bottom Track)'
              : 'Add ${type.toUpperCase()} Layer (Top Track)'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (type == 'text') ...[
                  TextField(
                      controller: textCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Layer Text')),
                  const SizedBox(height: 10),
                ] else ...[
                  Text('File: ${p.basename(pickedFile!)}',
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF06B6D4))),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: startCtrl,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'Start (sec)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: endCtrl,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'End (sec)'),
                      ),
                    ),
                  ],
                ),
                if (type != 'audio') ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: pos,
                    decoration: const InputDecoration(
                        labelText: 'Initial Position (Draggable)'),
                    items: const [
                      DropdownMenuItem(
                          value: 'top_left', child: Text('Top Left')),
                      DropdownMenuItem(value: 'top', child: Text('Top Center')),
                      DropdownMenuItem(
                          value: 'top_right', child: Text('Top Right')),
                      DropdownMenuItem(value: 'center', child: Text('Center')),
                      DropdownMenuItem(
                          value: 'bottom_left', child: Text('Bottom Left')),
                      DropdownMenuItem(
                          value: 'bottom', child: Text('Bottom Center')),
                      DropdownMenuItem(
                          value: 'bottom_right', child: Text('Bottom Right')),
                    ],
                    onChanged: (v) =>
                        setDialogState(() => pos = v ?? 'center'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(type == 'image' ? 'Width (px):' : 'Font Size:'),
                      Text('${size.round()}'),
                    ],
                  ),
                  Slider(
                    value: size,
                    min: type == 'image' ? 50 : 20,
                    max: type == 'image' ? 600 : 120,
                    activeColor: const Color(0xFF06B6D4),
                    onChanged: (v) => setDialogState(() => size = v),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                _pushHistory();
                final newLayer = TimelineLayer(
                  id: DateTime.now().microsecondsSinceEpoch.toString(),
                  type: type,
                  name: type == 'text'
                      ? textCtrl.text
                      : p.basename(pickedFile!),
                  content: type == 'text' ? textCtrl.text : pickedFile!,
                  startSec: double.tryParse(startCtrl.text) ?? 0,
                  endSec: double.tryParse(endCtrl.text) ?? 5,
                  position: pos,
                  size: size.round(),
                  color: _textColor,
                  fontPath: _activeFontPath,
                  align: _textAlign,
                  textCase: _textCase,
                  letterSpacing: _letterSpacing,
                  lineSpacing: _lineSpacing,
                  bgOpacity: _textBgOpacity,
                  isBold: _textIsBold,
                );
                setState(() {
                  _layers.add(newLayer);
                  _layerStyles[newLayer.id] = LayerStyle(
                    hasStroke: type == 'text' ? _textHasStroke : false,
                    strokeColor: _textStrokeColor,
                    strokeWidth: _textStrokeWidth,
                  );
                });
                _selectLayer(newLayer);
                Navigator.pop(ctx);
              },
              child: const Text('Add Layer'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportTimeline() async {
    final activeLayers = _exportableLayers;
    if (_isProcessing || (activeLayers.isEmpty && _captions.isEmpty)) return;
    final baseVideo = _activePreviewClip?.path;
    if (baseVideo == null) return;
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.0;
      _statusMessage =
          'Exporting (${activeLayers.length + (_captions.isNotEmpty ? 1 : 0) + 1} tracks)...';
    });
    try {
      final out = await FFmpegService.exportTimeline(
        baseVideo,
        activeLayers,
        layerStyles: _layerStyles,
        captions: _captions,
        captionStyle: _captionStyle,
        autoDucking: _autoDucking,
        onProgress: (val) => setState(() => _progress = val),
      );
      setState(() {
        _lastOutputPath = out;
        _statusMessage = 'Timeline exported: ${p.basename(out)}';
        _showStatusCard = true;
      });
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  Future<void> _runTool(
    Future<String> Function(String path, void Function(double) onProg)
        singleTask,
    String label,
  ) async {
    final targets = _batchMode ? _videoPaths : [_activePreviewClip!.path];
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.0;
      _statusMessage = '$label started...';
    });
    try {
      final outputs = await FFmpegService.runBatch(
        targets,
        (path) => singleTask(path, (val) => setState(() => _progress = val)),
        onProgress: (current, total, fileName) {
          setState(() {
            _progress = 0.0;
            _statusMessage = '$label ($current/$total): $fileName';
          });
        },
      );
      setState(() {
        _lastOutputPath = outputs.last;
        _statusMessage = 'Done! Saved: ${p.basename(outputs.last)}';
        _showStatusCard = true;
      });
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  Future<void> _runMerge({bool withTransition = false}) async {
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.0;
      _statusMessage = withTransition
          ? 'Applying $_selectedTransition transition...'
          : 'Merging ${_clips.length} videos...';
    });
    try {
      final output = withTransition
          ? await FFmpegService.mergeWithTransition(
              _videoPaths,
              transition: _selectedTransition,
              duration: _transitionDuration,
              onProgress: (val) => setState(() => _progress = val),
            )
          : await FFmpegService.mergeVideos(
              _videoPaths,
              onProgress: (val) => setState(() => _progress = val),
            );
      setState(() {
        _lastOutputPath = output;
        _statusMessage = 'Done! Saved: ${p.basename(output)}';
        _showStatusCard = true;
      });
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  void _handleCancelActiveAiTask() {
    AiToolsService.cancelActiveTask();
    setState(() {
      _isCaptioning = false;
      _isProcessing = false;
      _progress = 0.0;
      _statusMessage = 'Task cancelled.';
      _showStatusCard = true;
    });
  }

  Future<void> _handleDownloadWhisperModelOnly() async {
    if (_isAnyBusy) return;
    setState(() {
      _isCaptioning = true;
      _showStatusCard = true;
      _progress = 0.02;
      _statusMessage = 'Downloading Whisper $_whisperModel model...';
    });
    try {
      await AiToolsService.downloadWhisperModel(
        _whisperModel,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusMessage = msg;
              _progress = prog;
            });
          }
        },
      );
      if (mounted) {
        _setStatus('Whisper $_whisperModel model ready offline!');
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        _setStatus('Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isCaptioning = false);
      }
    }
  }

  Future<void> _handleGenerateCaptionsToTrack() async {
    final activeVid = _activePreviewClip?.path;
    if (activeVid == null || _isAnyBusy) return;
    setState(() {
      _isCaptioning = true;
      _showStatusCard = true;
      _progress = 0.05;
      _statusMessage = 'Starting fast whisper.cpp ($_whisperModel)...';
    });
    try {
      final srtPath = await AiToolsService.generateAutoCaptions(
        activeVid,
        language: _whisperLang,
        modelSize: _whisperModel,
        burnIntoVideo: false,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() {
              _statusMessage = msg;
              _progress = prog;
            });
          }
        },
      );
      final loaded = await AiToolsService.loadCaptionsFromSrt(srtPath);
      if (mounted) {
        _pushHistory();
        setState(() {
          _activeSrtPath = srtPath;
          _lastOutputPath = srtPath;
          _captions
            ..clear()
            ..addAll(loaded);
          _selectedCaptionId = loaded.isNotEmpty ? loaded.first.id : null;
          _captionStyle.isVisible = true;
          _captionStyle.isRtl = (_whisperLang == 'ur' || _whisperLang == 'ar');
          _statusMessage = 'Added ${loaded.length} captions to C1 Track!';
          _showStatusCard = true;
        });
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        _setStatus('Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isCaptioning = false);
      }
    }
  }

  Future<void> _handleSaveC1ToSrt() async {
    if (_captions.isEmpty) return;
    String? targetPath = _activeSrtPath;
    if (targetPath == null) {
      final chosen = await FilePicker.platform.saveFile(
        dialogTitle: 'Export C1 Captions as .SRT',
        fileName: 'captions.srt',
        type: FileType.custom,
        allowedExtensions: ['srt'],
      );
      if (chosen == null) return;
      targetPath = chosen.toLowerCase().endsWith('.srt') ? chosen : '$chosen.srt';
      _activeSrtPath = targetPath;
    }
    await AiToolsService.saveCaptionsToSrt(targetPath, _captions);
    setState(() {
      _lastOutputPath = targetPath;
      _statusMessage = 'Saved SRT: ${p.basename(targetPath!)}';
      _showStatusCard = true;
    });
  }

  Future<void> _handleDirectBurnC1Captions() async {
    final activeVid = _activePreviewClip?.path;
    if (activeVid == null || _captions.isEmpty || _isAnyBusy) return;
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.08;
      _statusMessage = 'Direct-burning C1 animated captions...';
    });
    try {
      final out = await FFmpegService.burnCaptionItems(
        activeVid,
        _captions,
        _captionStyle,
        onProgress: (v) => setState(() => _progress = v),
      );
      setState(() {
        _lastOutputPath = out;
        _statusMessage = 'Burned animated captions: ${p.basename(out)}';
        _showStatusCard = true;
      });
      await _addMediaToTimeline(out, autoPlay: true);
    } catch (e) {
      _setStatus('Error: $e');
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  bool get _canPreviewLastOutput {
    if (_lastOutputPath == null || !File(_lastOutputPath!).existsSync()) {
      return false;
    }
    const playable = {'.mp4', '.mov', '.mkv', '.avi', '.webm', '.mp3', '.wav'};
    return playable.contains(p.extension(_lastOutputPath!).toLowerCase());
  }

  Widget _buildShapePreviewWidget(TimelineLayer layer, LayerStyle style) {
    final s = (layer.size * 0.55).clamp(24.0, 240.0);
    final fillCol = ColorUtils.parseColor(layer.color,
            fallback: const Color(0xFF06B6D4))
        .withOpacity(layer.bgOpacity.clamp(0.0, 1.0));
    final border = style.hasStroke && style.strokeWidth >= 0.5
        ? Border.all(
            color: ColorUtils.parseColor(style.strokeColor,
                fallback: Colors.white),
            width: style.strokeWidth.clamp(1.0, 18.0),
          )
        : null;
    final kind = layer.content.toLowerCase();

    if (kind.contains('circle')) {
      return Container(
        width: s,
        height: s,
        decoration: BoxDecoration(
          color: fillCol,
          shape: BoxShape.circle,
          border: border,
        ),
      );
    } else if (kind.contains('round')) {
      return Container(
        width: s * 1.5,
        height: s * 0.85,
        decoration: BoxDecoration(
          color: fillCol,
          borderRadius: BorderRadius.circular(18),
          border: border,
        ),
      );
    } else if (kind.contains('line')) {
      return Container(
        width: s * 2.0,
        height: style.hasStroke ? (6 + style.strokeWidth * 0.6) : 6,
        decoration: BoxDecoration(
          color: fillCol,
          borderRadius: BorderRadius.circular(3),
          border: border,
        ),
      );
    }
    return Container(
      width: s * 1.4,
      height: s * 0.85,
      decoration: BoxDecoration(
        color: fillCol,
        border: border,
      ),
    );
  }

  Widget _buildStrokedText({
    required String text,
    required TextAlign textAlign,
    required TextDirection textDirection,
    required double fontSize,
    required Color fillColor,
    required bool isBold,
    required double lineHeight,
    required bool hasStroke,
    required Color strokeColor,
    required double strokeWidth,
  }) {
    final baseStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
      height: lineHeight,
    );

    if (!hasStroke || strokeWidth < 0.4) {
      return Text(
        text,
        textAlign: textAlign,
        textDirection: textDirection,
        style: baseStyle.copyWith(color: fillColor),
      );
    }

    return Stack(
      alignment: Alignment.center,
      children: [
        Text(
          text,
          textAlign: textAlign,
          textDirection: textDirection,
          style: baseStyle.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeWidth * 1.8
              ..strokeJoin = StrokeJoin.round
              ..color = strokeColor,
          ),
        ),
        Text(
          text,
          textAlign: textAlign,
          textDirection: textDirection,
          style: baseStyle.copyWith(color: fillColor),
        ),
      ],
    );
  }

  Widget _buildLiveAnimatedCaptionOverlay(CaptionItem cap) {
    final style = _captionStyle;
    final elapsed = (_currentSec - cap.startSec).clamp(0.0, 999.0);
    final remaining = (cap.endSec - _currentSec).clamp(0.0, 999.0);

    double scale = 1.0;
    double dy = 0.0;
    double opacity = 1.0;

    switch (style.animationTemplate) {
      case 'pop_up':
        if (elapsed < 0.11) {
          final t = elapsed / 0.11;
          scale = 0.65 + (1.12 - 0.65) * t;
        } else if (elapsed < 0.20) {
          final t = (elapsed - 0.11) / 0.09;
          scale = 1.12 - 0.12 * t;
        }
        break;
      case 'zoom_in':
        final t = (elapsed / 0.22).clamp(0.0, 1.0);
        scale = 0.82 + 0.18 * t;
        opacity = (elapsed / 0.12).clamp(0.0, 1.0);
        break;
      case 'slide_up':
        final t = (elapsed / 0.18).clamp(0.0, 1.0);
        dy = 22.0 * (1.0 - t);
        opacity = (elapsed / 0.14).clamp(0.0, 1.0);
        break;
      case 'fade':
        final inOp = (elapsed / 0.22).clamp(0.0, 1.0);
        final outOp = (remaining / 0.22).clamp(0.0, 1.0);
        opacity = math.min(inOp, outOp);
        break;
      case 'highlight_pill':
        final t = (elapsed / 0.13).clamp(0.0, 1.0);
        scale = 0.92 + 0.08 * t;
        break;
    }

    final showBox = (style.hasBackgroundBox ||
            style.animationTemplate == 'highlight_pill') &&
        style.bgOpacity > 0.04;
    final bgColor = ColorUtils.parseColor(style.bgColorHex,
            fallback: Colors.black)
        .withOpacity(style.bgOpacity.clamp(0.0, 1.0));
    final textColor =
        ColorUtils.parseColor(style.textColorHex, fallback: Colors.yellow);
    final strokeColor =
        ColorUtils.parseColor(style.strokeColorHex, fallback: Colors.black);
    final isPill = style.animationTemplate == 'highlight_pill';

    return Align(
      alignment: Alignment(0.0, (style.yPosition * 2.0 - 1.0).clamp(-0.9, 0.94)),
      child: GestureDetector(
        onTap: () => _selectCaption(cap),
        child: Opacity(
          opacity: opacity.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(
              scale: scale,
              child: Container(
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
                            ? Border.all(
                                color: const Color(0xFFFACC15), width: 1.5)
                            : null,
                      )
                    : null,
                child: _buildStrokedText(
                  text: cap.text,
                  textAlign: TextAlign.center,
                  textDirection:
                      style.isRtl ? TextDirection.rtl : TextDirection.ltr,
                  fontSize: (style.fontSize * 0.72).clamp(13.0, 38.0),
                  fillColor: textColor,
                  isBold: style.isBold,
                  lineHeight: 1.35,
                  hasStroke: style.hasStroke,
                  strokeColor: strokeColor,
                  strokeWidth: style.strokeWidth,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProjectResourcesPanel() {
    final usedLayers = _exportableLayers;
    final totalCount =
        _clips.length + usedLayers.length + (_captions.isNotEmpty ? 1 : 0);

    return Container(
      width: 235,
      margin: const EdgeInsets.fromLTRB(12, 10, 4, 4),
      decoration: BoxDecoration(
        color: const Color(0xFF151E32),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withAlpha(18)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(14)),
              border: Border(
                  bottom: BorderSide(color: Colors.white.withAlpha(18))),
            ),
            child: Row(
              children: [
                const Icon(Icons.perm_media_rounded,
                    size: 15, color: Color(0xFF06B6D4)),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'Project Resources',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF06B6D4).withAlpha(35),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$totalCount',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF06B6D4),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Import Media (Video / Audio / Image / SRT)',
                  child: InkWell(
                    onTap: _isProcessing ? null : _importAnyResource,
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFA855F7).withAlpha(45),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Icon(Icons.add_rounded,
                          size: 14, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: totalCount == 0
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.folder_open_rounded,
                              size: 28, color: Colors.white.withAlpha(55)),
                          const SizedBox(height: 8),
                          const Text(
                            'No Resources Yet',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.white60),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Imported videos, audio, voiceovers, images & captions appear here.',
                            textAlign: TextAlign.center,
                            style:
                                TextStyle(fontSize: 10.5, color: Colors.white38),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                            ),
                            onPressed:
                                _isProcessing ? null : _importAnyResource,
                            icon: const Icon(Icons.add_rounded, size: 14),
                            label: const Text('Import Media',
                                style: TextStyle(fontSize: 11)),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(8),
                    children: [
                      if (_clips.isNotEmpty) ...[
                        _resourceSectionTitle('VIDEOS (${_clips.length})'),
                        for (final clip in _clips)
                          _resourceTile(
                            icon: Icons.videocam_rounded,
                            accent: const Color(0xFF06B6D4),
                            title: clip.name,
                            subtitle:
                                'V1 • ${clip.durationSec.toStringAsFixed(1)}s',
                            isSelected: clip.id == _selectedClipId,
                            onTap: () => _selectClip(clip, 'video'),
                            onDelete: () {
                              _pushHistory();
                              setState(() {
                                _clips.removeWhere((c) => c.id == clip.id);
                                if (_selectedClipId == clip.id) {
                                  _selectedClipId = null;
                                }
                              });
                            },
                          ),
                      ],
                      if (usedLayers.any((l) => l.type == 'audio')) ...[
                        _resourceSectionTitle('AUDIO & VOICEOVER'),
                        for (final layer
                            in usedLayers.where((l) => l.type == 'audio'))
                          _resourceTile(
                            icon: Icons.audiotrack_rounded,
                            accent: Colors.greenAccent,
                            title: layer.name,
                            subtitle:
                                'Audio • ${(layer.endSec - layer.startSec).toStringAsFixed(1)}s',
                            isSelected: layer.id == _selectedLayerId,
                            onTap: () => _selectLayer(layer),
                            onDelete: () {
                              final idx = _layers.indexOf(layer);
                              if (idx != -1) {
                                _pushHistory();
                                setState(() {
                                  if (_selectedLayerId == layer.id) {
                                    _selectedLayerId = null;
                                  }
                                  _layerStyles.remove(layer.id);
                                  _layers.removeAt(idx);
                                });
                              }
                            },
                          ),
                      ],
                      if (usedLayers.any((l) => l.type != 'audio')) ...[
                        _resourceSectionTitle('GRAPHICS & OVERLAYS'),
                        for (final layer
                            in usedLayers.where((l) => l.type != 'audio'))
                          _resourceTile(
                            icon: layer.type == 'image'
                                ? Icons.image_rounded
                                : layer.type == 'shape'
                                    ? Icons.category_rounded
                                    : Icons.title_rounded,
                            accent: layer.type == 'shape'
                                ? Colors.amberAccent
                                : layer.type == 'text'
                                    ? const Color(0xFFA855F7)
                                    : const Color(0xFF06B6D4),
                            title: layer.name,
                            subtitle:
                                '${layer.type.toUpperCase()} • ${layer.startSec.toStringAsFixed(1)}s–${layer.endSec.toStringAsFixed(1)}s',
                            isSelected: layer.id == _selectedLayerId,
                            onTap: () => _selectLayer(layer),
                            onDelete: () {
                              final idx = _layers.indexOf(layer);
                              if (idx != -1) {
                                _pushHistory();
                                setState(() {
                                  if (_selectedLayerId == layer.id) {
                                    _selectedLayerId = null;
                                  }
                                  _layerStyles.remove(layer.id);
                                  _layers.removeAt(idx);
                                });
                              }
                            },
                          ),
                      ],
                      if (_captions.isNotEmpty) ...[
                        _resourceSectionTitle('CAPTIONS (C1)'),
                        _resourceTile(
                          icon: Icons.closed_caption_rounded,
                          accent: const Color(0xFFFACC15),
                          title: _activeSrtPath != null
                              ? p.basename(_activeSrtPath!)
                              : 'C1 Captions Track',
                          subtitle: '${_captions.length} subtitle blocks',
                          isSelected: _selectedCaptionId != null,
                          onTap: () {
                            if (_captions.isNotEmpty) {
                              _selectCaption(_captions.first);
                              setState(() => _selectedTab = 1);
                            }
                          },
                          onDelete: () {
                            _pushHistory();
                            setState(() {
                              _captions.clear();
                              _selectedCaptionId = null;
                              _activeSrtPath = null;
                            });
                          },
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _resourceSectionTitle(String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.6,
          color: Colors.white38,
        ),
      ),
    );
  }

  Widget _resourceTile({
    required IconData icon,
    required Color accent,
    required String title,
    required String subtitle,
    required bool isSelected,
    required VoidCallback onTap,
    required VoidCallback onDelete,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        margin: const EdgeInsets.only(bottom: 5),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? accent.withAlpha(32)
              : const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? accent : Colors.white.withAlpha(14),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 15, color: accent),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 9.5, color: Colors.white54),
                  ),
                ],
              ),
            ),
            InkWell(
              onTap: _isProcessing ? null : onDelete,
              child: const Padding(
                padding: EdgeInsets.all(2),
                child: Icon(Icons.close_rounded,
                    size: 13, color: Colors.white38),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCornerProgressWidget() {
    if (_isFullScreen) return const SizedBox.shrink();

    if (!_showStatusCard && !_isAnyBusy) {
      return Positioned(
        right: 16,
        bottom: 14,
        child: InkWell(
          onTap: () => setState(() => _showStatusCard = true),
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF151E32).withAlpha(235),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF06B6D4).withAlpha(110)),
              boxShadow: const [
                BoxShadow(color: Colors.black54, blurRadius: 8),
              ],
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.info_outline_rounded,
                    size: 13, color: Color(0xFF06B6D4)),
                SizedBox(width: 5),
                Text('Status',
                    style: TextStyle(fontSize: 11, color: Colors.white70)),
              ],
            ),
          ),
        ),
      );
    }

    return Positioned(
      right: 16,
      bottom: 14,
      width: 365,
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A).withAlpha(245),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _isAnyBusy
                  ? const Color(0xFF06B6D4)
                  : Colors.white.withAlpha(32),
              width: _isAnyBusy ? 1.4 : 1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black54,
                blurRadius: 14,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    _isAnyBusy ? Icons.sync : Icons.info_outline_rounded,
                    size: 14,
                    color: _isCaptioning
                        ? const Color(0xFFA855F7)
                        : const Color(0xFF06B6D4),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      _statusMessage,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(fontSize: 11.5, color: Colors.white),
                    ),
                  ),
                  if (_isAnyBusy && _progress > 0) ...[
                    const SizedBox(width: 6),
                    Text(
                      '${(_progress * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Consolas',
                        color: Color(0xFF06B6D4),
                      ),
                    ),
                  ],
                  if (!_isAnyBusy) ...[
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: () => setState(() => _showStatusCard = false),
                      child: const Icon(Icons.close_rounded,
                          size: 15, color: Colors.white54),
                    ),
                  ],
                ],
              ),
              if (_isAnyBusy) ...[
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    minHeight: 5,
                    value: _progress > 0 ? _progress : null,
                    backgroundColor: const Color(0xFF1E293B),
                    color: _isCaptioning
                        ? const Color(0xFFA855F7)
                        : const Color(0xFF06B6D4),
                  ),
                ),
                const SizedBox(height: 7),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _handleCancelActiveAiTask,
                      icon: const Icon(Icons.stop_circle_rounded, size: 14),
                      label: const Text('Cancel',
                          style: TextStyle(fontSize: 11)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.redAccent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        minimumSize: Size.zero,
                      ),
                    ),
                  ],
                ),
              ] else if (_canPreviewLastOutput ||
                  _lastOutputPath != null ||
                  _outputFolder != null) ...[
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (_canPreviewLastOutput)
                      OutlinedButton.icon(
                        onPressed: () => _addMediaToTimeline(_lastOutputPath!,
                            autoPlay: true),
                        icon: const Icon(Icons.play_arrow_rounded, size: 13),
                        label: const Text('Load Output',
                            style: TextStyle(fontSize: 10.5)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFA855F7),
                          side: BorderSide(
                              color: const Color(0xFFA855F7).withAlpha(140)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          minimumSize: Size.zero,
                        ),
                      ),
                    if (_canPreviewLastOutput) const SizedBox(width: 6),
                    if (_lastOutputPath != null || _outputFolder != null)
                      OutlinedButton.icon(
                        onPressed: _openOutputFolder,
                        icon:
                            const Icon(Icons.folder_open_rounded, size: 13),
                        label: const Text('Open Folder',
                            style: TextStyle(fontSize: 10.5)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF06B6D4),
                          side: BorderSide(
                              color: const Color(0xFF06B6D4).withAlpha(120)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          minimumSize: Size.zero,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasVideos = _clips.isNotEmpty;
    final activeClip = _activePreviewClip;
    final activeCaption = _activeCaptionAtPlayhead;

    return ShortcutHandler(
      onPlayPause: _togglePlayPause,
      onBladeSplit: _runBladeSplit,
      onDeleteSelected: _deleteSelected,
      onSeekBackward: () => _stepFrames(-1),
      onSeekForward: () => _stepFrames(1),
      onStepFrames: _stepFrames,
      onToggleMute: _toggleMute,
      onExportTimeline: _exportTimeline,
      onZoomIn: () => setState(
          () => _pixelsPerSecond = (_pixelsPerSecond * 1.25).clamp(0.5, 150.0)),
      onZoomOut: () => setState(
          () => _pixelsPerSecond = (_pixelsPerSecond * 0.80).clamp(0.5, 150.0)),
      onUndo: _undo,
      onRedo: _redo,
      onToggleFullScreen: () =>
          setState(() => _isFullScreen = !_isFullScreen),
      onExitFullScreen: () {
        if (_isFullScreen) setState(() => _isFullScreen = false);
      },
      child: Scaffold(
        appBar: _isFullScreen
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(56),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF151E32),
                    border: Border(
                        bottom: BorderSide(color: Colors.white.withAlpha(18))),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                              colors: [Color(0xFF06B6D4), Color(0xFFA855F7)]),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: const Icon(Icons.bolt,
                            color: Colors.white, size: 19),
                      ),
                      const SizedBox(width: 10),
                      const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('FFmpeg Studio',
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.4)),
                          Text('Pro Video, Captions & AI Editor',
                              style: TextStyle(
                                  fontSize: 10.5, color: Colors.white54)),
                        ],
                      ),
                      const SizedBox(width: 14),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _showResourcesPanel
                              ? const Color(0xFF06B6D4)
                              : Colors.white60,
                          side: BorderSide(
                            color: _showResourcesPanel
                                ? const Color(0xFF06B6D4).withAlpha(140)
                                : Colors.white24,
                          ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          minimumSize: Size.zero,
                        ),
                        onPressed: () => setState(
                            () => _showResourcesPanel = !_showResourcesPanel),
                        icon: const Icon(Icons.perm_media_rounded, size: 14),
                        label: const Text('Resources',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0B1120),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _gpuMode != 'cpu'
                                ? Colors.greenAccent.withAlpha(140)
                                : Colors.white.withAlpha(20),
                          ),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _gpuMode,
                            dropdownColor: const Color(0xFF151E32),
                            style: const TextStyle(
                                fontSize: 11.5, color: Colors.white70),
                            icon: const Icon(Icons.memory_rounded,
                                size: 15, color: Colors.greenAccent),
                            items: const [
                              DropdownMenuItem(
                                  value: 'cpu',
                                  child: Text('Render: CPU (x264)')),
                              DropdownMenuItem(
                                  value: 'nvenc',
                                  child: Text('GPU: NVIDIA NVENC')),
                              DropdownMenuItem(
                                  value: 'qsv', child: Text('GPU: Intel QSV')),
                            ],
                            onChanged: _isProcessing
                                ? null
                                : (v) {
                                    setState(() {
                                      _gpuMode = v ?? 'cpu';
                                      FFmpegService.gpuMode = _gpuMode;
                                      _statusMessage =
                                          'Encoder: ${_gpuMode.toUpperCase()}';
                                    });
                                  },
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Tooltip(
                        message: _outputFolder ??
                            'Default: Same folder as input video',
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0B1120),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _outputFolder != null
                                  ? const Color(0xFF06B6D4).withAlpha(150)
                                  : Colors.white.withAlpha(20),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap:
                                    _isProcessing ? null : _pickOutputFolder,
                                child: Row(
                                  children: [
                                    const Icon(Icons.folder_open_rounded,
                                        size: 14, color: Color(0xFF06B6D4)),
                                    const SizedBox(width: 5),
                                    Text(
                                      _outputFolder == null
                                          ? 'Output: Auto'
                                          : p.basename(_outputFolder!),
                                      style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Colors.white70),
                                    ),
                                  ],
                                ),
                              ),
                              if (_outputFolder != null) ...[
                                const SizedBox(width: 5),
                                InkWell(
                                  onTap: _isProcessing
                                      ? null
                                      : _clearOutputFolder,
                                  child: const Icon(Icons.close_rounded,
                                      size: 13, color: Colors.redAccent),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0B1120),
                          borderRadius: BorderRadius.circular(20),
                          border:
                              Border.all(color: Colors.white.withAlpha(20)),
                        ),
                        child: Row(
                          children: [
                            const Text('Batch',
                                style: TextStyle(
                                    fontSize: 11.5, color: Colors.white70)),
                            const SizedBox(width: 2),
                            Switch(
                              value: _batchMode,
                              activeColor: const Color(0xFF06B6D4),
                              onChanged: _isProcessing
                                  ? null
                                  : (v) => setState(() => _batchMode = v),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: _isProcessing ? null : _pickVideos,
                        icon: const Icon(Icons.add_rounded, size: 17),
                        label: const Text('Add Videos'),
                      ),
                      if (hasVideos) ...[
                        const SizedBox(width: 6),
                        OutlinedButton(
                          onPressed: _isProcessing
                              ? null
                              : () async {
                                  _pushHistory();
                                  await _player.stop();
                                  setState(() {
                                    _clips.clear();
                                    _selectedClipId = null;
                                    _layers.clear();
                                    _layerStyles.clear();
                                    _selectedLayerId = null;
                                    _captions.clear();
                                    _selectedCaptionId = null;
                                    _activeSrtPath = null;
                                    _previewPath = null;
                                    _videoResolutionBadge = '';
                                    _currentPos = Duration.zero;
                                    _statusMessage = 'Workspace cleared.';
                                  });
                                },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                            side: BorderSide(
                                color: Colors.redAccent.withAlpha(100)),
                            padding: const EdgeInsets.symmetric(
                                vertical: 11, horizontal: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                          child: const Text('Clear'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
        body: DropTarget(
          onDragEntered: (_) => setState(() => _isDragging = true),
          onDragExited: (_) => setState(() => _isDragging = false),
          onDragDone: (details) async {
            const validExts = {
              '.mp4',
              '.mov',
              '.mkv',
              '.avi',
              '.webm',
              '.flv',
              '.wmv',
              '.mp3',
              '.wav',
              '.m4a',
              '.png',
              '.jpg',
              '.jpeg',
              '.webp',
              '.srt',
            };
            final dropped = details.files
                .map((f) => f.path)
                .where(
                    (path) => validExts.contains(p.extension(path).toLowerCase()))
                .toList();
            setState(() => _isDragging = false);
            for (final path in dropped) {
              await _addMediaToTimeline(path, autoPlay: false);
            }
          },
          child: Stack(
            children: [
              LayoutBuilder(
                builder: (context, bodyConstraints) {
                  final totalH = bodyConstraints.maxHeight.clamp(300.0, 4000.0);
                  final timelineFlex = (_timelineHeightFraction * 1000).round();
                  final topFlex =
                      ((1.0 - _timelineHeightFraction) * 1000).round();

                  return Column(
                    children: [
                      // TOP ROW: Project Resources + Exact-Fit Preview + Right Tools Panel
                      Expanded(
                        flex: _isFullScreen ? 1000 : topFlex,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!_isFullScreen && _showResourcesPanel)
                              _buildProjectResourcesPanel(),

                            // Exact-Fit Video Preview Canvas
                            Expanded(
                              flex: 6,
                              child: Container(
                                margin: _isFullScreen
                                    ? const EdgeInsets.all(6)
                                    : const EdgeInsets.fromLTRB(6, 10, 6, 4),
                                decoration: BoxDecoration(
                                  color: _isDragging
                                      ? const Color(0xFF06B6D4).withAlpha(30)
                                      : const Color(0xFF151E32),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: _isDragging
                                        ? const Color(0xFF06B6D4)
                                        : Colors.white.withAlpha(18),
                                    width: _isDragging ? 2 : 1,
                                  ),
                                ),
                                child: !hasVideos && _previewPath == null
                                    ? Center(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.all(18),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF0B1120),
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                    color:
                                                        const Color(0xFF06B6D4)
                                                            .withAlpha(80)),
                                              ),
                                              child: const Icon(
                                                  Icons.video_library_rounded,
                                                  size: 38,
                                                  color: Color(0xFF06B6D4)),
                                            ),
                                            const SizedBox(height: 12),
                                            const Text(
                                                'Drag & Drop Videos, Audio, Images or .SRT',
                                                style: TextStyle(
                                                    fontSize: 15,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                            const SizedBox(height: 4),
                                            const Text(
                                                'Auto-Fits Horizontal (16:9) & Vertical (9:16) Videos with Zero Blank Sides',
                                                style: TextStyle(
                                                    fontSize: 11,
                                                    color: Colors.white54)),
                                          ],
                                        ),
                                      )
                                    : Column(
                                        children: [
                                          Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                                10, 7, 10, 5),
                                            child: Row(
                                              children: [
                                                Flexible(
                                                  child: Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 9,
                                                        vertical: 4),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                          0xFF0B1120),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              14),
                                                      border: Border.all(
                                                          color: const Color(
                                                                  0xFF06B6D4)
                                                              .withAlpha(80)),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        const Icon(
                                                            Icons
                                                                .play_circle_outline_rounded,
                                                            size: 13,
                                                            color: Color(
                                                                0xFF06B6D4)),
                                                        const SizedBox(
                                                            width: 5),
                                                        Flexible(
                                                          child: Text(
                                                            _previewPath == null
                                                                ? 'No Preview'
                                                                : p.basename(
                                                                    _previewPath!),
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style:
                                                                const TextStyle(
                                                                    fontSize:
                                                                        11),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                                if (_videoResolutionBadge
                                                    .isNotEmpty) ...[
                                                  const SizedBox(width: 6),
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 7,
                                                        vertical: 3),
                                                    decoration: BoxDecoration(
                                                      color: Colors.white
                                                          .withAlpha(12),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              10),
                                                    ),
                                                    child: Text(
                                                      '$_videoResolutionBadge • ${_currentVideoFps.round()}fps',
                                                      style: const TextStyle(
                                                          fontSize: 10,
                                                          fontFamily:
                                                              'Consolas',
                                                          color:
                                                              Colors.white70),
                                                    ),
                                                  ),
                                                ],
                                                const Spacer(),
                                                if (_isFullScreen)
                                                  OutlinedButton.icon(
                                                    style: OutlinedButton
                                                        .styleFrom(
                                                      foregroundColor:
                                                          Colors.amberAccent,
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 10,
                                                          vertical: 4),
                                                      minimumSize: Size.zero,
                                                    ),
                                                    onPressed: () => setState(
                                                        () => _isFullScreen =
                                                            false),
                                                    icon: const Icon(
                                                        Icons
                                                            .fullscreen_exit_rounded,
                                                        size: 15),
                                                    label: const Text(
                                                        'Exit Fullscreen [Esc]',
                                                        style: TextStyle(
                                                            fontSize: 11)),
                                                  ),
                                              ],
                                            ),
                                          ),

                                          // EXACT-FIT VIDEO STAGE
                                          Expanded(
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 2),
                                              child: Center(
                                                child: AspectRatio(
                                                  aspectRatio:
                                                      _videoAspectRatio,
                                                  child: Container(
                                                    decoration: BoxDecoration(
                                                      color: Colors.black,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              9),
                                                      border: Border.all(
                                                        color: Colors.white
                                                            .withAlpha(32),
                                                      ),
                                                      boxShadow: const [
                                                        BoxShadow(
                                                          color: Colors.black45,
                                                          blurRadius: 12,
                                                        ),
                                                      ],
                                                    ),
                                                    child: ClipRRect(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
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

                                                          final clipScale =
                                                              activeClip
                                                                      ?.scale ??
                                                                  1.0;
                                                          final clipRotRad =
                                                              ((activeClip
                                                                          ?.rotation ??
                                                                      0.0) *
                                                                  math.pi /
                                                                  180.0);
                                                          final clipOpacity =
                                                              (activeClip
                                                                          ?.opacity ??
                                                                      1.0)
                                                                  .clamp(
                                                                      0.0, 1.0);
                                                          final dx =
                                                              ((activeClip
                                                                              ?.xPos ??
                                                                          0.5) -
                                                                      0.5) *
                                                                  canvasW;
                                                          final dy =
                                                              ((activeClip
                                                                              ?.yPos ??
                                                                          0.5) -
                                                                      0.5) *
                                                                  canvasH;

                                                          return Stack(
                                                            fit:
                                                                StackFit.expand,
                                                            children: [
                                                              Opacity(
                                                                opacity:
                                                                    clipOpacity,
                                                                child: Transform
                                                                    .translate(
                                                                  offset:
                                                                      Offset(dx,
                                                                          dy),
                                                                  child:
                                                                      Transform
                                                                          .rotate(
                                                                    angle:
                                                                        clipRotRad,
                                                                    child: Transform
                                                                        .scale(
                                                                      scale:
                                                                          clipScale,
                                                                      child:
                                                                          ColorFiltered(
                                                                        colorFilter:
                                                                            ColorFilter.matrix(_buildColorMatrix()),
                                                                        child:
                                                                            Video(
                                                                          controller:
                                                                              _videoController,
                                                                          fit: BoxFit
                                                                              .contain,
                                                                          controls: (state) =>
                                                                              const SizedBox.shrink(),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                              ..._layers
                                                                  .where((l) =>
                                                                      l.isVisible &&
                                                                      l.type !=
                                                                          'audio' &&
                                                                      l.type !=
                                                                          'empty_video' &&
                                                                      l.type !=
                                                                          'empty_audio' &&
                                                                      _currentSec >=
                                                                          l.startSec &&
                                                                      _currentSec <=
                                                                          l.endSec)
                                                                  .map((layer) {
                                                                final isSel =
                                                                    layer.id ==
                                                                        _selectedLayerId;
                                                                final lStyle =
                                                                    _layerStyles[
                                                                            layer
                                                                                .id] ??
                                                                        LayerStyle();
                                                                return Align(
                                                                  alignment: Alignment(
                                                                      layer.xPos *
                                                                              2 -
                                                                          1,
                                                                      layer.yPos *
                                                                              2 -
                                                                          1),
                                                                  child:
                                                                      Opacity(
                                                                    opacity: lStyle
                                                                        .opacity
                                                                        .clamp(
                                                                            0.0,
                                                                            1.0),
                                                                    child: Transform
                                                                        .rotate(
                                                                      angle: lStyle
                                                                              .rotation *
                                                                          math
                                                                              .pi /
                                                                          180.0,
                                                                      child:
                                                                          MouseRegion(
                                                                        cursor:
                                                                            SystemMouseCursors.move,
                                                                        child:
                                                                            GestureDetector(
                                                                          onTap: () =>
                                                                              _selectLayer(layer),
                                                                          onPanStart: (_) =>
                                                                              _selectLayer(layer),
                                                                          onPanUpdate:
                                                                              (details) {
                                                                            setState(() {
                                                                              layer.xPos = (layer.xPos + details.delta.dx / canvasW).clamp(0.0, 1.0);
                                                                              layer.yPos = (layer.yPos + details.delta.dy / canvasH).clamp(0.0, 1.0);
                                                                              layer.position = 'custom';
                                                                            });
                                                                          },
                                                                          child:
                                                                              Container(
                                                                            padding: isSel
                                                                                ? const EdgeInsets.all(2)
                                                                                : EdgeInsets.zero,
                                                                            decoration: isSel
                                                                                ? BoxDecoration(
                                                                                    border: Border.all(
                                                                                      color: const Color(0xFF06B6D4),
                                                                                      width: 1.5,
                                                                                    ),
                                                                                    borderRadius: BorderRadius.circular(6),
                                                                                  )
                                                                                : null,
                                                                            child: layer.type == 'image'
                                                                                ? Image.file(
                                                                                    File(layer.content),
                                                                                    width: (layer.size * 0.55).clamp(30.0, 260.0),
                                                                                    fit: BoxFit.contain,
                                                                                  )
                                                                                : layer.type == 'shape'
                                                                                    ? _buildShapePreviewWidget(layer, lStyle)
                                                                                    : Container(
                                                                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                                                                        decoration: layer.bgOpacity > 0.03
                                                                                            ? BoxDecoration(
                                                                                                color: Colors.black.withOpacity(layer.bgOpacity.clamp(0.0, 1.0)),
                                                                                                borderRadius: BorderRadius.circular(5),
                                                                                              )
                                                                                            : null,
                                                                                        child: _buildStrokedText(
                                                                                          text: layer.formattedText,
                                                                                          textAlign: layer.align == 'left'
                                                                                              ? TextAlign.left
                                                                                              : layer.align == 'right'
                                                                                                  ? TextAlign.right
                                                                                                  : TextAlign.center,
                                                                                          textDirection: TextDirection.ltr,
                                                                                          fontSize: (layer.size * 0.45).clamp(12.0, 52.0),
                                                                                          fillColor: ColorUtils.parseColor(layer.color),
                                                                                          isBold: layer.isBold,
                                                                                          lineHeight: layer.lineSpacing,
                                                                                          hasStroke: lStyle.hasStroke,
                                                                                          strokeColor: ColorUtils.parseColor(lStyle.strokeColor, fallback: Colors.black),
                                                                                          strokeWidth: lStyle.strokeWidth,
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
                                                                    activeCaption),
                                                            ],
                                                          );
                                                        },
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),

                                          // Compact Player Control Bar
                                          Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                                10, 2, 10, 6),
                                            child: Row(
                                              children: [
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  tooltip:
                                                      'Previous Frame (Left Arrow | Shift: -10f)',
                                                  icon: const Icon(
                                                      Icons
                                                          .skip_previous_rounded,
                                                      size: 18,
                                                      color: Colors.white70),
                                                  onPressed: () =>
                                                      _stepFrames(-1),
                                                ),
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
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
                                                    size: 26,
                                                  ),
                                                  onPressed: _togglePlayPause,
                                                ),
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  tooltip:
                                                      'Next Frame (Right Arrow | Shift: +10f)',
                                                  icon: const Icon(
                                                      Icons.skip_next_rounded,
                                                      size: 18,
                                                      color: Colors.white70),
                                                  onPressed: () =>
                                                      _stepFrames(1),
                                                ),
                                                Text(
                                                  '${_formatDuration(_currentPos)} / ${_formatDuration(_totalDur)}',
                                                  style: const TextStyle(
                                                      fontSize: 11,
                                                      fontFamily: 'Consolas',
                                                      color: Colors.white70),
                                                ),
                                                Expanded(
                                                  child: SliderTheme(
                                                    data: SliderTheme.of(
                                                            context)
                                                        .copyWith(
                                                      trackHeight: 3.5,
                                                      thumbShape:
                                                          const RoundSliderThumbShape(
                                                              enabledThumbRadius:
                                                                  5.5),
                                                    ),
                                                    child: Slider(
                                                      value: _currentSec.clamp(
                                                          0.0,
                                                          (_totalDur
                                                                      .inMilliseconds /
                                                                  1000.0)
                                                              .clamp(
                                                                  0.1,
                                                                  double
                                                                      .infinity)),
                                                      min: 0.0,
                                                      max: (_totalDur
                                                                  .inMilliseconds /
                                                              1000.0)
                                                          .clamp(
                                                              0.1,
                                                              double.infinity),
                                                      activeColor: const Color(
                                                          0xFF06B6D4),
                                                      inactiveColor:
                                                          Colors.white12,
                                                      onChanged: (v) =>
                                                          _seekToSeconds(v),
                                                    ),
                                                  ),
                                                ),
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  tooltip: 'Mute / Unmute (M)',
                                                  icon: Icon(
                                                    _volume == 0
                                                        ? Icons
                                                            .volume_off_rounded
                                                        : Icons
                                                            .volume_up_rounded,
                                                    size: 16,
                                                    color: Colors.white54,
                                                  ),
                                                  onPressed: _toggleMute,
                                                ),
                                                SizedBox(
                                                  width: 68,
                                                  child: SliderTheme(
                                                    data: SliderTheme.of(
                                                            context)
                                                        .copyWith(
                                                      trackHeight: 3,
                                                      thumbShape:
                                                          const RoundSliderThumbShape(
                                                              enabledThumbRadius:
                                                                  4.5),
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
                                                        _player.setVolume(v);
                                                      },
                                                    ),
                                                  ),
                                                ),
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  tooltip: _isFullScreen
                                                      ? 'Exit Full Screen (Esc / F)'
                                                      : 'Full Screen Preview (F)',
                                                  icon: Icon(
                                                    _isFullScreen
                                                        ? Icons
                                                            .fullscreen_exit_rounded
                                                        : Icons
                                                            .fullscreen_rounded,
                                                    size: 21,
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
                                        ],
                                      ),
                              ),
                            ),

                            // Right Tools & Inspector Panel
                            if (!_isFullScreen)
                              Expanded(
                                flex: 4,
                                child: Container(
                                  margin:
                                      const EdgeInsets.fromLTRB(4, 10, 12, 4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF151E32),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                        color: Colors.white.withAlpha(18)),
                                  ),
                                  child: Column(
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Row(
                                          children: [
                                            _buildTabButton(0,
                                                Icons.tune_rounded, 'Props'),
                                            const SizedBox(width: 2),
                                            _buildTabButton(
                                                1,
                                                Icons.text_fields_rounded,
                                                'Text'),
                                            const SizedBox(width: 2),
                                            _buildTabButton(
                                                2,
                                                Icons.auto_fix_high_rounded,
                                                'Edit'),
                                            const SizedBox(width: 2),
                                            _buildTabButton(
                                                3,
                                                Icons.movie_filter_rounded,
                                                'Video'),
                                            const SizedBox(width: 2),
                                            _buildTabButton(
                                                4,
                                                Icons.audiotrack_rounded,
                                                'Audio'),
                                            const SizedBox(width: 2),
                                            _buildTabButton(
                                                5,
                                                Icons.transform_rounded,
                                                'Convert'),
                                            const SizedBox(width: 2),
                                            _buildTabButton(
                                                6,
                                                Icons.auto_awesome_rounded,
                                                'Pro'),
                                            const SizedBox(width: 2),
                                            _buildTabButton(7,
                                                Icons.smart_toy_rounded, 'AI'),
                                          ],
                                        ),
                                      ),
                                      Divider(
                                          height: 1,
                                          color: Colors.white.withAlpha(18)),
                                      Expanded(
                                        child: SingleChildScrollView(
                                          padding: const EdgeInsets.all(12),
                                          child:
                                              _buildSelectedTabContent(hasVideos),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),

                      // DRAGGABLE RESIZE HANDLE (Drag Up/Down like Premiere Pro & CapCut)
                      if (!_isFullScreen)
                        MouseRegion(
                          cursor: SystemMouseCursors.resizeUpDown,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onVerticalDragUpdate: (d) {
                              setState(() {
                                _timelineHeightFraction =
                                    (_timelineHeightFraction -
                                            (d.delta.dy / totalH))
                                        .clamp(0.22, 0.72);
                              });
                            },
                            child: Container(
                              height: 10,
                              width: double.infinity,
                              alignment: Alignment.center,
                              color: Colors.transparent,
                              child: Container(
                                width: 48,
                                height: 3.5,
                                decoration: BoxDecoration(
                                  color: Colors.white.withAlpha(55),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                          ),
                        ),

                      // BOTTOM ROW: 100% FULL-WIDTH TIMELINE
                      if (!_isFullScreen)
                        Expanded(
                          flex: timelineFlex,
                          child: TimelinePanel(
                            clips: _clips,
                            selectedClipId: _selectedClipId,
                            selectedClipTarget: _selectedClipTarget,
                            layers: _layers,
                            selectedLayerId: _selectedLayerId,
                            captions: _captions,
                            selectedCaptionId: _selectedCaptionId,
                            captionTrackVisible: _captionStyle.isVisible,
                            previewPath: _previewPath,
                            currentPos: _currentPos,
                            totalDur: _totalDur,
                            totalSec: _totalSec,
                            isPlaying: _isPlaying,
                            isProcessing: _isProcessing,
                            pixelsPerSecond: _pixelsPerSecond,
                            selectedTransition: _selectedTransition,
                            canUndo: _undoStack.isNotEmpty,
                            canRedo: _redoStack.isNotEmpty,
                            autoDucking: _autoDucking,
                            onPlayPause: _togglePlayPause,
                            onBladeSplit: _runBladeSplit,
                            onAddLayer: _handleAddLayerAction,
                            onPopulateEmptyTrack: _populateEmptyTrack,
                            onAddShape: _addShapeLayer,
                            onImportSrt: _importSrtToTimeline,
                            onAddCaptionAtPlayhead: _addCaptionAtPlayhead,
                            onSelectCaption: _selectCaption,
                            onDeleteCaption: _deleteCaption,
                            onToggleCaptionTrackVisibility: () => setState(() {
                              _captionStyle.isVisible =
                                  !_captionStyle.isVisible;
                            }),
                            onExportTimeline: _exportTimeline,
                            onZoomChanged: (v) =>
                                setState(() => _pixelsPerSecond = v),
                            onZoomIn: () => setState(() => _pixelsPerSecond =
                                (_pixelsPerSecond * 1.25).clamp(0.5, 150.0)),
                            onZoomOut: () => setState(() => _pixelsPerSecond =
                                (_pixelsPerSecond * 0.80).clamp(0.5, 150.0)),
                            onSeek: _seekToSeconds,
                            onSelectClip: _selectClip,
                            onToggleClipLink: (clip) {
                              _pushHistory();
                              setState(() {
                                clip.isAudioLinked = !clip.isAudioLinked;
                                _statusMessage = clip.isAudioLinked
                                    ? 'Linked V1 Video & A1 Audio'
                                    : 'Unlinked A1 Audio';
                              });
                            },
                            onDeleteClip: (clip) {
                              _pushHistory();
                              setState(() {
                                _clips.removeWhere((c) => c.id == clip.id);
                                if (_selectedClipId == clip.id) {
                                  _selectedClipId = null;
                                }
                                _statusMessage = 'Deleted clip: ${clip.name}';
                              });
                            },
                            onDeleteClipAudio: (clip) {
                              _pushHistory();
                              setState(() {
                                clip.hasAudio = false;
                                _selectedClipTarget = 'video';
                                _statusMessage =
                                    'Removed A1 Audio from ${clip.name}';
                              });
                              _player.setVolume(0.0);
                            },
                            onDuplicateClip: _duplicateClip,
                            onChangeClipSpeed: _changeClipSpeed,
                            onToggleClipMute: _toggleClipMute,
                            onSelectLayer: _selectLayer,
                            onToggleVisibility: (idx) {
                              _pushHistory();
                              setState(() => _layers[idx].isVisible =
                                  !_layers[idx].isVisible);
                            },
                            onDeleteLayer: (idx) {
                              _pushHistory();
                              setState(() {
                                final id = _layers[idx].id;
                                if (_selectedLayerId == id) {
                                  _selectedLayerId = null;
                                }
                                _layerStyles.remove(id);
                                _layers.removeAt(idx);
                              });
                            },
                            onLayerChanged: () => setState(() {}),
                            onUndo: _undo,
                            onRedo: _redo,
                            onSaveProject: _saveProject,
                            onLoadProject: _loadProject,
                            onToggleAutoDucking: (v) => setState(() {
                              _autoDucking = v;
                              _statusMessage =
                                  v ? 'Auto-Ducking ON' : 'Auto-Ducking OFF';
                            }),
                          ),
                        ),
                    ],
                  );
                },
              ),

              // Compact Bottom-Right Corner Progress & Cancel Widget
              _buildCornerProgressWidget(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTabButton(int index, IconData icon, String label) {
    final isSelected = _selectedTab == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedTab = index),
        borderRadius: BorderRadius.circular(9),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            gradient: isSelected
                ? const LinearGradient(
                    colors: [Color(0xFF06B6D4), Color(0xFFA855F7)])
                : null,
            color: isSelected ? null : const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Column(
            children: [
              Icon(icon,
                  size: 13.5, color: isSelected ? Colors.white : Colors.white54),
              const SizedBox(height: 2),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 8.5,
                      fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.normal,
                      color: isSelected ? Colors.white : Colors.white60)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToolCard(String title, Widget child,
      {Color accent = const Color(0xFF22D3EE)}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withAlpha(15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.bold, color: accent)),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _buildFontSelector() {
    return Row(
      children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            value: _selectedFontName,
            decoration: const InputDecoration(labelText: 'Font Family'),
            items: FFmpegService.windowsFonts.keys
                .map((f) => DropdownMenuItem(value: f, child: Text(f)))
                .toList(),
            onChanged: _isProcessing
                ? null
                : (v) => setState(() {
                      _selectedFontName = v ?? 'Arial';
                      _customFontPath = null;
                      final sel = _selectedLayer;
                      if (sel != null && sel.type == 'text') {
                        sel.fontPath = _activeFontPath;
                      }
                    }),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          onPressed: _isProcessing
              ? null
              : () => _pickSingleFile(FileType.custom, ['ttf', 'otf'], (path) {
                    _customFontPath = path;
                    final sel = _selectedLayer;
                    if (sel != null && sel.type == 'text') {
                      sel.fontPath = path;
                    }
                  }),
          icon: const Icon(Icons.font_download_rounded, size: 15),
          label: Text(_customFontPath == null
              ? 'Nastaleeq / TTF'
              : p.basenameWithoutExtension(_customFontPath!)),
          style: OutlinedButton.styleFrom(
              padding:
                  const EdgeInsets.symmetric(vertical: 15, horizontal: 10)),
        ),
      ],
    );
  }

  Widget _buildSelectedTabContent(bool hasVideos) {
    switch (_selectedTab) {
      case 0:
        return PropertiesPanel(
          selectedClip: _selectedClip,
          selectedClipTarget: _selectedClipTarget,
          selectedLayer: _selectedLayer,
          selectedLayerStyle: _selectedLayerId != null
              ? _layerStyles[_selectedLayerId!]
              : null,
          selectedCaption: _selectedCaption,
          captionStyle: _captionStyle,
          totalSec: _totalSec,
          isProcessing: _isProcessing,
          textController: _propTextController,
          onChanged: () {
            setState(() {});
            final c = _selectedClip;
            if (c != null) {
              _player.setVolume(
                  (!c.hasAudio || c.isAudioMuted) ? 0.0 : _volume * c.volume);
              _player.setRate(c.speed);
            }
          },
          onDeleteClip: _deleteSelected,
          onDeleteClipAudio: () {
            final c = _selectedClip;
            if (c != null) {
              _pushHistory();
              setState(() {
                c.hasAudio = false;
                _selectedClipTarget = 'video';
                _statusMessage = 'Audio track (A1) deleted.';
              });
              _player.setVolume(0.0);
            }
          },
          onToggleClipLink: () {
            final c = _selectedClip;
            if (c != null) {
              _pushHistory();
              setState(() => c.isAudioLinked = !c.isAudioLinked);
            }
          },
          onSplitClip: _runBladeSplit,
          onApplyClipEdits: _applySelectedClipEdits,
          onDeleteLayer: _deleteSelected,
          onDeleteCaption: _selectedCaption != null
              ? () => _deleteCaption(_selectedCaption!)
              : null,
          onAddLayer: _handleAddLayerAction,
          onAddShape: _addShapeLayer,
        );
      case 1:
        return _buildTextAndCaptionsTab(hasVideos);
      case 2:
        return _buildEditTab(hasVideos);
      case 3:
        return _buildVideoTab(hasVideos);
      case 4:
        return _buildAudioTab(hasVideos);
      case 5:
        return _buildConvertTab(hasVideos);
      case 6:
        return _buildProTab(hasVideos);
      default:
        return AiToolsTab(
          hasVideos: hasVideos,
          isProcessing: _isAnyBusy,
          activeVideoPath: _activePreviewClip?.path,
          activeFontPath: _activeFontPath,
          onStatusUpdate: (busy, status, prog) => setState(() {
            _isProcessing = busy;
            _statusMessage = status;
            _progress = prog;
            _showStatusCard = true;
          }),
          onVideoReady: (path) async =>
              await _addMediaToTimeline(path, autoPlay: true),
          onOutputReady: (path) => setState(() {
            _lastOutputPath = path;
            _showStatusCard = true;
          }),
        );
    }
  }

  Widget _buildTextAndCaptionsTab(bool hasVideos) {
    final selLayer = _selectedLayer;
    final isEditingTextLayer = selLayer != null && selLayer.type == 'text';
    final selStyle =
        isEditingTextLayer ? (_layerStyles[selLayer.id] ?? LayerStyle()) : null;
    final modelReady = AiToolsService.isModelReady(_whisperModel);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'C1 Captions Layer — Animations, Stroke & Models',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: _whisperLang,
                decoration: const InputDecoration(labelText: 'Spoken Language'),
                items: AiToolsService.supportedLanguages.entries
                    .map((e) =>
                        DropdownMenuItem(value: e.key, child: Text(e.value)))
                    .toList(),
                onChanged: _isAnyBusy
                    ? null
                    : (v) {
                        setState(() {
                          _whisperLang = v ?? 'auto';
                          final isRtl =
                              _whisperLang == 'ur' || _whisperLang == 'ar';
                          _captionStyle.isRtl = isRtl;
                          if (isRtl || _whisperLang == 'hi') {
                            _captionStyle.fontPresetName =
                                'Tahoma (Urdu/Arabic)';
                          }
                        });
                      },
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: AiToolsService.whisperModels.containsKey(_whisperModel)
                    ? _whisperModel
                    : 'small',
                decoration: const InputDecoration(
                    labelText: 'Whisper Model (Base → Large-v3)'),
                items: AiToolsService.whisperModels.entries
                    .map((e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value, overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: _isAnyBusy
                    ? null
                    : (v) => setState(() => _whisperModel = v ?? 'small'),
              ),
              if (!modelReady && !_isCaptioning) ...[
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed:
                      _isAnyBusy ? null : _handleDownloadWhisperModelOnly,
                  icon: const Icon(Icons.cloud_download_rounded,
                      size: 15, color: Colors.amberAccent),
                  label: Text(
                      'Download $_whisperModel Once (Offline Cache)'),
                ),
              ],
              const SizedBox(height: 8),
              if (_isCaptioning)
                ElevatedButton.icon(
                  onPressed: _handleCancelActiveAiTask,
                  icon: const Icon(Icons.stop_circle_rounded, size: 17),
                  label: Text(
                      'Cancel Captioning (${(_progress * 100).round()}%)'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    foregroundColor: Colors.white,
                  ),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: (_isAnyBusy || !hasVideos)
                            ? null
                            : _handleGenerateCaptionsToTrack,
                        icon:
                            const Icon(Icons.closed_caption_rounded, size: 16),
                        label: Text(modelReady
                            ? 'Generate to C1 Layer'
                            : 'Download & Add to C1'),
                      ),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      onPressed: _isAnyBusy ? null : _importSrtToTimeline,
                      icon: const Icon(Icons.upload_file_rounded, size: 15),
                      label: const Text('Import .SRT'),
                    ),
                  ],
                ),
              const Divider(height: 20, color: Colors.white12),
              DropdownButtonFormField<String>(
                value: CaptionTrackStyle.animationTemplates
                        .containsKey(_captionStyle.animationTemplate)
                    ? _captionStyle.animationTemplate
                    : 'pop_up',
                decoration: const InputDecoration(
                    labelText: 'Caption Animation Template'),
                items: CaptionTrackStyle.animationTemplates.entries
                    .map((e) =>
                        DropdownMenuItem(value: e.key, child: Text(e.value)))
                    .toList(),
                onChanged: _isAnyBusy
                    ? null
                    : (v) => setState(
                        () => _captionStyle.animationTemplate = v ?? 'pop_up'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: FFmpegService.windowsFonts
                              .containsKey(_captionStyle.fontPresetName)
                          ? _captionStyle.fontPresetName
                          : 'Tahoma (Urdu/Arabic)',
                      decoration:
                          const InputDecoration(labelText: 'Caption Font'),
                      items: FFmpegService.windowsFonts.keys
                          .map((name) =>
                              DropdownMenuItem(value: name, child: Text(name)))
                          .toList(),
                      onChanged: _isAnyBusy
                          ? null
                          : (v) => setState(() {
                                _captionStyle.fontPresetName =
                                    v ?? 'Tahoma (Urdu/Arabic)';
                                _captionStyle.customFontPath = null;
                              }),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 14),
                    ),
                    onPressed: _isAnyBusy
                        ? null
                        : () => _pickSingleFile(
                              FileType.custom,
                              ['ttf', 'otf'],
                              (path) => _captionStyle.customFontPath = path,
                            ),
                    icon: const Icon(Icons.font_download_rounded, size: 15),
                    label: Text(
                      _captionStyle.customFontPath == null
                          ? 'Nastaleeq / TTF'
                          : p.basenameWithoutExtension(
                              _captionStyle.customFontPath!),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: StudioColorSwatchButton(
                      label: 'Caption Color',
                      color: ColorUtils.parseColor(_captionStyle.textColorHex),
                      enabled: !_isAnyBusy,
                      onColorPicked: (c) => setState(() =>
                          _captionStyle.textColorHex = ColorUtils.toHex(c)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StudioColorSwatchButton(
                      label: 'Box Color',
                      color: ColorUtils.parseColor(_captionStyle.bgColorHex,
                          fallback: Colors.black),
                      enabled: !_isAnyBusy,
                      onColorPicked: (c) => setState(
                          () => _captionStyle.bgColorHex = ColorUtils.toHex(c)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Caption Stroke / Outline',
                    style: TextStyle(fontSize: 12)),
                value: _captionStyle.hasStroke,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isAnyBusy
                    ? null
                    : (v) => setState(() => _captionStyle.hasStroke = v),
              ),
              if (_captionStyle.hasStroke) ...[
                Row(
                  children: [
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Stroke Color',
                        color: ColorUtils.parseColor(
                            _captionStyle.strokeColorHex,
                            fallback: Colors.black),
                        enabled: !_isAnyBusy,
                        onColorPicked: (c) => setState(() =>
                            _captionStyle.strokeColorHex = ColorUtils.toHex(c)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              'Stroke: ${_captionStyle.strokeWidth.toStringAsFixed(1)} px',
                              style: const TextStyle(fontSize: 11)),
                          Slider(
                            value: _captionStyle.strokeWidth,
                            min: 0.5,
                            max: 8.0,
                            divisions: 15,
                            activeColor: const Color(0xFF06B6D4),
                            onChanged: _isAnyBusy
                                ? null
                                : (v) => setState(
                                    () => _captionStyle.strokeWidth = v),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Size: ${_captionStyle.fontSize.round()} px',
                            style: const TextStyle(fontSize: 11)),
                        Slider(
                          value: _captionStyle.fontSize,
                          min: 16,
                          max: 48,
                          divisions: 32,
                          activeColor: const Color(0xFF06B6D4),
                          onChanged: _isAnyBusy
                              ? null
                              : (v) =>
                                  setState(() => _captionStyle.fontSize = v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            'Box Opacity: ${(_captionStyle.bgOpacity * 100).round()}%',
                            style: const TextStyle(fontSize: 11)),
                        Slider(
                          value: _captionStyle.bgOpacity,
                          min: 0.0,
                          max: 1.0,
                          divisions: 20,
                          activeColor: const Color(0xFFA855F7),
                          onChanged: _isAnyBusy
                              ? null
                              : (v) =>
                                  setState(() => _captionStyle.bgOpacity = v),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Caption Vertical Position:',
                      style: TextStyle(fontSize: 11.5)),
                  Text('${(_captionStyle.yPosition * 100).round()}%',
                      style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFFACC15))),
                ],
              ),
              Slider(
                value: _captionStyle.yPosition,
                min: 0.10,
                max: 0.92,
                activeColor: const Color(0xFFFACC15),
                onChanged: _isAnyBusy
                    ? null
                    : (v) => setState(() => _captionStyle.yPosition = v),
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Right-to-Left (Urdu / Arabic RTL)',
                    style: TextStyle(fontSize: 11.5)),
                value: _captionStyle.isRtl,
                activeColor: const Color(0xFFFACC15),
                onChanged: _isAnyBusy
                    ? null
                    : (v) => setState(() => _captionStyle.isRtl = v),
              ),
              if (_captions.isNotEmpty) ...[
                const Divider(height: 18, color: Colors.white12),
                Row(
                  children: [
                    const Icon(Icons.edit_note_rounded,
                        size: 16, color: Color(0xFFFACC15)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'C1 Captions Editor (${_captions.length} blocks)',
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFFACC15)),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Add Caption at Playhead',
                      icon: const Icon(Icons.add_box_outlined,
                          size: 16, color: Color(0xFF06B6D4)),
                      onPressed: _isAnyBusy ? null : _addCaptionAtPlayhead,
                    ),
                    IconButton(
                      tooltip: 'Clear C1 Track',
                      icon: const Icon(Icons.delete_outline_rounded,
                          size: 16, color: Colors.redAccent),
                      onPressed: _isAnyBusy
                          ? null
                          : () {
                              _pushHistory();
                              setState(() {
                                _captions.clear();
                                _selectedCaptionId = null;
                              });
                            },
                    ),
                  ],
                ),
                Container(
                  height: 215,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0B1120),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white.withAlpha(20)),
                  ),
                  child: ListView.builder(
                    itemCount: _captions.length,
                    itemBuilder: (ctx, idx) {
                      final cap = _captions[idx];
                      final isSel = cap.id == _selectedCaptionId;
                      return GestureDetector(
                        onTap: () {
                          _selectCaption(cap);
                          _seekToSeconds(cap.startSec + 0.05);
                        },
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 7),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isSel
                                ? const Color(0xFFFACC15).withAlpha(26)
                                : const Color(0xFF151E32),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isSel
                                  ? const Color(0xFFFACC15)
                                  : Colors.white.withAlpha(14),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    '#${idx + 1}  ${cap.timecode}',
                                    style: const TextStyle(
                                        fontSize: 10,
                                        fontFamily: 'Consolas',
                                        color: Colors.white60),
                                  ),
                                  const Spacer(),
                                  InkWell(
                                    onTap: _isAnyBusy
                                        ? null
                                        : () => _deleteCaption(cap),
                                    child: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 14,
                                        color: Colors.redAccent),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              TextFormField(
                                key: ValueKey('list_cap_${cap.id}'),
                                initialValue: cap.text,
                                maxLines: null,
                                textDirection: _captionStyle.isRtl
                                    ? TextDirection.rtl
                                    : TextDirection.ltr,
                                style: const TextStyle(fontSize: 13),
                                decoration: const InputDecoration(
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 6),
                                ),
                                onChanged: (val) =>
                                    setState(() => cap.text = val),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _isAnyBusy ? null : _handleSaveC1ToSrt,
                      icon: const Icon(Icons.save_rounded, size: 14),
                      label: const Text('Save .SRT'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: (_isAnyBusy || !hasVideos)
                            ? null
                            : _handleDirectBurnC1Captions,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.amberAccent,
                          side: BorderSide(
                              color: Colors.amberAccent.withAlpha(110)),
                        ),
                        icon: const Icon(Icons.local_fire_department_rounded,
                            size: 15),
                        label: const Text('Direct Burn Now'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
          accent: const Color(0xFFFACC15),
        ),
        _buildToolCard(
          isEditingTextLayer
              ? 'Edit Selected Text Layer (${selLayer.name})'
              : 'Add Text & Typography',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 8)),
                      onPressed: _isProcessing
                          ? null
                          : () => _addPresetTextLayer('title'),
                      icon: const Icon(Icons.title_rounded, size: 14),
                      label:
                          const Text('+ Title', style: TextStyle(fontSize: 11)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 8)),
                      onPressed: _isProcessing
                          ? null
                          : () => _addPresetTextLayer('subtitle'),
                      icon: const Icon(Icons.subtitles_rounded, size: 14),
                      label: const Text('+ Subtitle',
                          style: TextStyle(fontSize: 11)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 8)),
                      onPressed: _isProcessing
                          ? null
                          : () => _addPresetTextLayer('body'),
                      icon: const Icon(Icons.notes_rounded, size: 14),
                      label:
                          const Text('+ Body', style: TextStyle(fontSize: 11)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _textController,
                maxLines: 2,
                decoration:
                    const InputDecoration(labelText: 'Text Content (Live)'),
                onChanged: (v) {
                  setState(() {
                    if (isEditingTextLayer) {
                      selLayer.content = v;
                      selLayer.name = v.isEmpty ? 'Text' : v;
                      _propTextController.text = v;
                    }
                  });
                },
              ),
              const SizedBox(height: 8),
              _buildFontSelector(),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _textCase,
                      decoration:
                          const InputDecoration(labelText: 'Text Casing (aA)'),
                      items: const [
                        DropdownMenuItem(
                            value: 'normal', child: Text('Normal Case')),
                        DropdownMenuItem(
                            value: 'upper', child: Text('UPPERCASE (AA)')),
                        DropdownMenuItem(
                            value: 'lower', child: Text('lowercase (aa)')),
                        DropdownMenuItem(
                            value: 'title', child: Text('Title Case (Aa)')),
                      ],
                      onChanged: _isProcessing
                          ? null
                          : (v) => setState(() {
                                _textCase = v ?? 'normal';
                                if (isEditingTextLayer) {
                                  selLayer.textCase = _textCase;
                                }
                              }),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    label: const Text('Bold',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    selected: _textIsBold,
                    selectedColor: const Color(0xFF06B6D4),
                    onSelected: _isProcessing
                        ? null
                        : (v) => setState(() {
                              _textIsBold = v;
                              if (isEditingTextLayer) selLayer.isBold = v;
                            }),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text('Alignment:', style: TextStyle(fontSize: 12)),
                  const Spacer(),
                  for (final item in const [
                    ('Left', 'left', Icons.format_align_left_rounded),
                    ('Center', 'center', Icons.format_align_center_rounded),
                    ('Right', 'right', Icons.format_align_right_rounded),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: ChoiceChip(
                        avatar: Icon(item.$3, size: 14),
                        label: Text(item.$1,
                            style: const TextStyle(fontSize: 11)),
                        selected: _textAlign == item.$2,
                        selectedColor: const Color(0xFFA855F7),
                        onSelected: _isProcessing
                            ? null
                            : (_) => setState(() {
                                  _textAlign = item.$2;
                                  if (isEditingTextLayer) {
                                    selLayer.align = item.$2;
                                    if (item.$2 == 'left') selLayer.xPos = 0.15;
                                    if (item.$2 == 'center') {
                                      selLayer.xPos = 0.50;
                                    }
                                    if (item.$2 == 'right') {
                                      selLayer.xPos = 0.85;
                                    }
                                  }
                                }),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            'Letter Spacing: ${_letterSpacing.toStringAsFixed(1)}',
                            style: const TextStyle(fontSize: 11)),
                        Slider(
                          value: _letterSpacing,
                          min: 0.0,
                          max: 10.0,
                          divisions: 20,
                          activeColor: const Color(0xFF06B6D4),
                          onChanged: _isProcessing
                              ? null
                              : (v) => setState(() {
                                    _letterSpacing = v;
                                    if (isEditingTextLayer) {
                                      selLayer.letterSpacing = v;
                                    }
                                  }),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            'Line Spacing: ${_lineSpacing.toStringAsFixed(1)}x',
                            style: const TextStyle(fontSize: 11)),
                        Slider(
                          value: _lineSpacing,
                          min: 0.8,
                          max: 2.5,
                          divisions: 17,
                          activeColor: const Color(0xFFA855F7),
                          onChanged: _isProcessing
                              ? null
                              : (v) => setState(() {
                                    _lineSpacing = v;
                                    if (isEditingTextLayer) {
                                      selLayer.lineSpacing = v;
                                    }
                                  }),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: StudioColorSwatchButton(
                      label: 'Text Color',
                      color: ColorUtils.parseColor(_textColor),
                      enabled: !_isProcessing,
                      onColorPicked: (c) => setState(() {
                        _textColor = ColorUtils.toHex(c);
                        if (isEditingTextLayer) selLayer.color = _textColor;
                      }),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Size: ${_textSize.round()} px',
                            style: const TextStyle(fontSize: 11)),
                        Slider(
                          value: _textSize,
                          min: 18,
                          max: 120,
                          activeColor: const Color(0xFF06B6D4),
                          onChanged: _isProcessing
                              ? null
                              : (v) => setState(() {
                                    _textSize = v;
                                    if (isEditingTextLayer) {
                                      selLayer.size = v.round();
                                    }
                                  }),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Enable Text Stroke / Outline',
                    style: TextStyle(fontSize: 12)),
                value: _textHasStroke,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() {
                          _textHasStroke = v;
                          if (selStyle != null) selStyle.hasStroke = v;
                        }),
              ),
              if (_textHasStroke) ...[
                Row(
                  children: [
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Stroke Color',
                        color: ColorUtils.parseColor(_textStrokeColor,
                            fallback: Colors.black),
                        enabled: !_isProcessing,
                        onColorPicked: (c) => setState(() {
                          _textStrokeColor = ColorUtils.toHex(c);
                          if (selStyle != null) {
                            selStyle.strokeColor = _textStrokeColor;
                          }
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              'Stroke: ${_textStrokeWidth.toStringAsFixed(1)} px',
                              style: const TextStyle(fontSize: 11)),
                          Slider(
                            value: _textStrokeWidth,
                            min: 1.0,
                            max: 10.0,
                            divisions: 18,
                            activeColor: const Color(0xFFA855F7),
                            onChanged: _isProcessing
                                ? null
                                : (v) => setState(() {
                                      _textStrokeWidth = v;
                                      if (selStyle != null) {
                                        selStyle.strokeWidth = v;
                                      }
                                    }),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Text Box Background Opacity:',
                      style: TextStyle(fontSize: 11.5)),
                  Text('${(_textBgOpacity * 100).round()}%',
                      style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF06B6D4))),
                ],
              ),
              Slider(
                value: _textBgOpacity,
                min: 0.0,
                max: 1.0,
                divisions: 20,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() {
                          _textBgOpacity = v;
                          if (isEditingTextLayer) selLayer.bgOpacity = v;
                        }),
              ),
              if (!isEditingTextLayer)
                ElevatedButton.icon(
                  onPressed: _isProcessing
                      ? null
                      : () => _addPresetTextLayer('custom'),
                  icon: const Icon(Icons.add_comment_rounded, size: 15),
                  label: const Text('Add Styled Text to Timeline'),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEditTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Transitions (Merge with Effects)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: _selectedTransition,
                decoration:
                    const InputDecoration(labelText: 'Transition Style'),
                items: const [
                  DropdownMenuItem(value: 'dissolve', child: Text('Dissolve')),
                  DropdownMenuItem(value: 'fade', child: Text('Fade')),
                  DropdownMenuItem(value: 'wipeleft', child: Text('Wipe Left')),
                  DropdownMenuItem(
                      value: 'wiperight', child: Text('Wipe Right')),
                  DropdownMenuItem(
                      value: 'slideleft', child: Text('Slide Left')),
                  DropdownMenuItem(
                      value: 'slideright', child: Text('Slide Right')),
                  DropdownMenuItem(
                      value: 'smoothleft', child: Text('Smooth Left')),
                  DropdownMenuItem(
                      value: 'circleopen', child: Text('Circle Open')),
                ],
                onChanged: _isProcessing
                    ? null
                    : (v) =>
                        setState(() => _selectedTransition = v ?? 'dissolve'),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Duration:', style: TextStyle(fontSize: 12)),
                  Text('${_transitionDuration.toStringAsFixed(1)} sec',
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF06B6D4))),
                ],
              ),
              Slider(
                value: _transitionDuration,
                min: 0.5,
                max: 3.0,
                divisions: 5,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _transitionDuration = v),
              ),
              ElevatedButton.icon(
                onPressed: (_isProcessing || _clips.length < 2)
                    ? null
                    : () => _runMerge(withTransition: true),
                icon: const Icon(Icons.auto_awesome_motion_rounded),
                label: Text('Merge ${_clips.length} Clips with Transition'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Color Grading & 1-Click Presets',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: _selectedColorPreset,
                decoration:
                    const InputDecoration(labelText: '1-Click Color Preset'),
                items: FFmpegService.colorPresets.keys
                    .map((k) => DropdownMenuItem(value: k, child: Text(k)))
                    .toList(),
                onChanged: _isProcessing
                    ? null
                    : (v) {
                        final key = v ?? 'Default (Reset)';
                        final preset = FFmpegService.colorPresets[key]!;
                        _pushHistory();
                        setState(() {
                          _selectedColorPreset = key;
                          _brightness = preset.brightness;
                          _contrast = preset.contrast;
                          _saturation = preset.saturation;
                        });
                      },
              ),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('Brightness:', style: TextStyle(fontSize: 12)),
                Text(_brightness.toStringAsFixed(2),
                    style: const TextStyle(fontSize: 12)),
              ]),
              Slider(
                value: _brightness,
                min: -0.5,
                max: 0.5,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _brightness = v),
              ),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('Contrast:', style: TextStyle(fontSize: 12)),
                Text(_contrast.toStringAsFixed(2),
                    style: const TextStyle(fontSize: 12)),
              ]),
              Slider(
                value: _contrast,
                min: 0.5,
                max: 2.0,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _contrast = v),
              ),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('Saturation:', style: TextStyle(fontSize: 12)),
                Text(_saturation.toStringAsFixed(2),
                    style: const TextStyle(fontSize: 12)),
              ]),
              Slider(
                value: _saturation,
                min: 0.0,
                max: 2.5,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _saturation = v),
              ),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: _isProcessing
                        ? null
                        : () {
                            _pushHistory();
                            setState(() {
                              _selectedColorPreset = 'Default (Reset)';
                              _brightness = 0.0;
                              _contrast = 1.0;
                              _saturation = 1.0;
                            });
                          },
                    child: const Text('Reset'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: (_isProcessing || !hasVideos)
                          ? null
                          : () => _runTool(
                                (path, onProg) => FFmpegService.adjustColors(
                                  path,
                                  brightness: _brightness,
                                  contrast: _contrast,
                                  saturation: _saturation,
                                  onProgress: onProg,
                                ),
                                'Color Grading',
                              ),
                      icon: const Icon(Icons.tune_rounded, size: 16),
                      label: const Text('Apply Colors'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildVideoTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Merge Videos (Lossless)',
          ElevatedButton.icon(
            onPressed:
                (_isProcessing || _clips.length < 2) ? null : () => _runMerge(),
            icon: const Icon(Icons.merge_type_rounded),
            label: Text('Merge All (${_clips.length} Videos)'),
          ),
        ),
        _buildToolCard(
          'Trim / Cut Video',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _startController,
                        decoration: const InputDecoration(
                            labelText: 'Start (00:00:00)'))),
                const SizedBox(width: 8),
                Expanded(
                    child: TextField(
                        controller: _endController,
                        decoration: const InputDecoration(
                            labelText: 'End (00:00:10)'))),
              ]),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.trimVideo(
                              path, _startController.text, _endController.text,
                              onProgress: onProg),
                          'Trimming',
                        ),
                icon: const Icon(Icons.content_cut_rounded),
                label: const Text('Trim Video'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Remove Middle Section (Cut Out)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _cutStartController,
                        decoration:
                            const InputDecoration(labelText: 'Remove From'))),
                const SizedBox(width: 8),
                Expanded(
                    child: TextField(
                        controller: _cutEndController,
                        decoration:
                            const InputDecoration(labelText: 'Remove To'))),
              ]),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.removeSection(path,
                              _cutStartController.text, _cutEndController.text,
                              onProgress: onProg),
                          'Removing Section',
                        ),
                icon: const Icon(Icons.auto_fix_high_rounded),
                label: const Text('Remove Selected Part'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Split Video (Equal Parts)',
          Row(children: [
            Expanded(
              child: TextField(
                controller: _splitController,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'Seconds per part'),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: (_isProcessing || !hasVideos)
                  ? null
                  : () => _runTool(
                        (path, onProg) => FFmpegService.splitVideo(
                            path, int.tryParse(_splitController.text) ?? 60,
                            onProgress: onProg),
                        'Splitting',
                      ),
              child: const Text('Split'),
            ),
          ]),
        ),
        _buildToolCard(
          'Change Speed',
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<double>(
                value: _selectedSpeed,
                items: const [
                  DropdownMenuItem(value: 0.5, child: Text('0.5x (Slow)')),
                  DropdownMenuItem(value: 1.25, child: Text('1.25x')),
                  DropdownMenuItem(value: 1.5, child: Text('1.5x')),
                  DropdownMenuItem(value: 2.0, child: Text('2.0x (Fast)')),
                ],
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _selectedSpeed = v ?? 2.0),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: (_isProcessing || !hasVideos)
                  ? null
                  : () => _runTool(
                        (path, onProg) => FFmpegService.changeSpeed(
                            path, _selectedSpeed,
                            onProgress: onProg),
                        'Changing Speed',
                      ),
              child: const Text('Apply'),
            ),
          ]),
        ),
        _buildToolCard(
          'Resize Resolution',
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                value: _selectedHeight,
                items: const [
                  DropdownMenuItem(value: 1080, child: Text('1080p (Full HD)')),
                  DropdownMenuItem(value: 720, child: Text('720p (HD)')),
                  DropdownMenuItem(value: 480, child: Text('480p (SD)')),
                ],
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _selectedHeight = v ?? 720),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: (_isProcessing || !hasVideos)
                  ? null
                  : () => _runTool(
                        (path, onProg) => FFmpegService.resizeVideo(
                            path, _selectedHeight,
                            onProgress: onProg),
                        'Resizing',
                      ),
              child: const Text('Resize'),
            ),
          ]),
        ),
        _buildToolCard(
          'Rotate / Flip Video',
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _selectedRotate,
                items: const [
                  DropdownMenuItem(
                      value: '90_cw', child: Text('Rotate 90° Right')),
                  DropdownMenuItem(
                      value: '90_ccw', child: Text('Rotate 90° Left')),
                  DropdownMenuItem(value: '180', child: Text('Rotate 180°')),
                  DropdownMenuItem(
                      value: 'hflip', child: Text('Mirror (Horizontal)')),
                  DropdownMenuItem(
                      value: 'vflip', child: Text('Flip (Vertical)')),
                ],
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _selectedRotate = v ?? '90_cw'),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: (_isProcessing || !hasVideos)
                  ? null
                  : () => _runTool(
                        (path, onProg) => FFmpegService.rotateFlipVideo(
                            path, _selectedRotate,
                            onProgress: onProg),
                        'Rotating',
                      ),
              child: const Text('Apply'),
            ),
          ]),
        ),
      ],
    );
  }

  Widget _buildAudioTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Remove Audio (Mute Video)',
          ElevatedButton.icon(
            onPressed: (_isProcessing || !hasVideos)
                ? null
                : () => _runTool(
                      (path, onProg) =>
                          FFmpegService.removeAudio(path, onProgress: onProg),
                      'Removing Audio',
                    ),
            icon: const Icon(Icons.volume_off_rounded),
            label: const Text('Remove Audio (Lossless)'),
          ),
        ),
        _buildToolCard(
          'Extract Audio from Video',
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _selectedAudioFormat,
                items: const [
                  DropdownMenuItem(
                      value: 'mp3', child: Text('MP3 (High Quality)')),
                  DropdownMenuItem(value: 'wav', child: Text('WAV (Lossless)')),
                ],
                onChanged: _isProcessing
                    ? null
                    : (v) =>
                        setState(() => _selectedAudioFormat = v ?? 'mp3'),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: (_isProcessing || !hasVideos)
                  ? null
                  : () => _runTool(
                        (path, onProg) => FFmpegService.extractAudio(path,
                            format: _selectedAudioFormat, onProgress: onProg),
                        'Extracting Audio',
                      ),
              child: const Text('Extract'),
            ),
          ]),
        ),
        _buildToolCard(
          'Replace / Add New Audio',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: _isProcessing
                    ? null
                    : () => _pickSingleFile(
                        FileType.audio, null, (p) => _replaceAudioPath = p),
                icon: const Icon(Icons.music_note_rounded),
                label: Text(
                  _replaceAudioPath == null
                      ? 'Select Audio File'
                      : p.basename(_replaceAudioPath!),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed:
                    (_isProcessing || !hasVideos || _replaceAudioPath == null)
                        ? null
                        : () => _runTool(
                              (path, onProg) => FFmpegService.replaceAudio(
                                  path, _replaceAudioPath!,
                                  onProgress: onProg),
                              'Replacing Audio',
                            ),
                child: const Text('Replace Audio'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Volume Boost / Adjust',
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<double>(
                value: _selectedVolume,
                items: const [
                  DropdownMenuItem(value: 0.5, child: Text('50% (Quieter)')),
                  DropdownMenuItem(value: 1.5, child: Text('150% Boost')),
                  DropdownMenuItem(value: 2.0, child: Text('200% Boost')),
                  DropdownMenuItem(value: 3.0, child: Text('300% Max Boost')),
                ],
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _selectedVolume = v ?? 2.0),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: (_isProcessing || !hasVideos)
                  ? null
                  : () => _runTool(
                        (path, onProg) => FFmpegService.adjustVolume(
                            path, _selectedVolume,
                            onProgress: onProg),
                        'Adjusting Volume',
                      ),
              child: const Text('Apply'),
            ),
          ]),
        ),
      ],
    );
  }

  Widget _buildConvertTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Quick Export Presets (YouTube & Reels 9:16)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: _selectedExportPreset,
                decoration:
                    const InputDecoration(labelText: 'Select Export Preset'),
                items: const [
                  DropdownMenuItem(
                      value: 'youtube_1080p',
                      child: Text('YouTube 1080p High (16:9)')),
                  DropdownMenuItem(
                      value: 'reels_9_16',
                      child: Text('Reels / Shorts 9:16 (Blur BG)')),
                  DropdownMenuItem(
                      value: 'balanced_1080p',
                      child: Text('Balanced Quality (Fast)')),
                  DropdownMenuItem(
                      value: 'small_size',
                      child: Text('WhatsApp / Small File (720p)')),
                ],
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(
                        () => _selectedExportPreset = v ?? 'youtube_1080p'),
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.exportWithPreset(
                            path,
                            preset: _selectedExportPreset,
                            onProgress: onProg,
                          ),
                          'Exporting Preset',
                        ),
                icon: const Icon(Icons.rocket_launch_rounded, size: 16),
                label: const Text('Export with Preset'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Smart Compress (H.264 / GPU)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                const Text('Compression Level (CRF):',
                    style: TextStyle(fontSize: 12)),
                Text(
                  '$_compressCrf (${_compressCrf <= 23 ? "High Quality" : _compressCrf <= 28 ? "Balanced" : "Small Size"})',
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF06B6D4)),
                ),
              ]),
              Slider(
                value: _compressCrf.toDouble(),
                min: 18,
                max: 35,
                divisions: 17,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _compressCrf = v.round()),
              ),
              ElevatedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.compressVideo(path,
                              crf: _compressCrf, onProgress: onProg),
                          'Compressing',
                        ),
                icon: const Icon(Icons.compress_rounded),
                label: const Text('Compress Video'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Convert Video Format',
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _targetFormat,
                items: const [
                  DropdownMenuItem(value: 'mp4', child: Text('MP4')),
                  DropdownMenuItem(value: 'mkv', child: Text('MKV')),
                  DropdownMenuItem(value: 'mov', child: Text('MOV')),
                  DropdownMenuItem(value: 'avi', child: Text('AVI')),
                  DropdownMenuItem(value: 'webm', child: Text('WEBM')),
                ],
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _targetFormat = v ?? 'mp4'),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: (_isProcessing || !hasVideos)
                  ? null
                  : () => _runTool(
                        (path, onProg) => FFmpegService.convertFormat(
                            path, _targetFormat,
                            onProgress: onProg),
                        'Converting',
                      ),
              child: const Text('Convert'),
            ),
          ]),
        ),
        _buildToolCard(
          'Video to Animated GIF',
          ElevatedButton.icon(
            onPressed: (_isProcessing || !hasVideos)
                ? null
                : () => _runTool(
                      (path, onProg) =>
                          FFmpegService.videoToGif(path, onProgress: onProg),
                      'Creating GIF',
                    ),
            icon: const Icon(Icons.gif_box_rounded),
            label: const Text('Convert to GIF'),
          ),
        ),
      ],
    );
  }

  Widget _buildProTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Watermark (Image Logo or Text)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                  child: ChoiceChip(
                    label: const Center(child: Text('Image Logo')),
                    selected: !_isTextWatermark,
                    selectedColor: const Color(0xFF06B6D4),
                    onSelected: (_) =>
                        setState(() => _isTextWatermark = false),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ChoiceChip(
                    label: const Center(child: Text('Text Watermark')),
                    selected: _isTextWatermark,
                    selectedColor: const Color(0xFFA855F7),
                    onSelected: (_) => setState(() => _isTextWatermark = true),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              if (!_isTextWatermark) ...[
                OutlinedButton.icon(
                  onPressed: _isProcessing
                      ? null
                      : () => _pickSingleFile(
                          FileType.image, null, (p) => _watermarkPath = p),
                  icon: const Icon(Icons.image_rounded),
                  label: Text(
                    _watermarkPath == null
                        ? 'Select Logo (PNG/JPG)'
                        : p.basename(_watermarkPath!),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Logo Size (Width):',
                          style: TextStyle(fontSize: 12)),
                      Text('${_logoWidth.round()} px',
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF06B6D4))),
                    ]),
                Slider(
                  value: _logoWidth,
                  min: 40,
                  max: 500,
                  divisions: 46,
                  activeColor: const Color(0xFFA855F7),
                  onChanged: _isProcessing
                      ? null
                      : (v) => setState(() => _logoWidth = v),
                ),
              ] else ...[
                TextField(
                    controller: _wmTextController,
                    decoration:
                        const InputDecoration(labelText: 'Watermark Text')),
                const SizedBox(height: 8),
                _buildFontSelector(),
                const SizedBox(height: 8),
                StudioColorSwatchButton(
                  label: 'Watermark Color',
                  color: ColorUtils.parseColor(_wmTextColor),
                  enabled: !_isProcessing,
                  onColorPicked: (c) =>
                      setState(() => _wmTextColor = ColorUtils.toHex(c)),
                ),
                const SizedBox(height: 6),
                Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Font Size:', style: TextStyle(fontSize: 12)),
                      Text('${_wmTextSize.round()} px',
                          style: const TextStyle(fontSize: 12)),
                    ]),
                Slider(
                  value: _wmTextSize,
                  min: 18,
                  max: 100,
                  activeColor: const Color(0xFFA855F7),
                  onChanged: _isProcessing
                      ? null
                      : (v) => setState(() => _wmTextSize = v),
                ),
                Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Opacity:', style: TextStyle(fontSize: 12)),
                      Text('${(_wmOpacity * 100).round()}%',
                          style: const TextStyle(fontSize: 12)),
                    ]),
                Slider(
                  value: _wmOpacity,
                  min: 0.1,
                  max: 1.0,
                  activeColor: const Color(0xFF06B6D4),
                  onChanged: _isProcessing
                      ? null
                      : (v) => setState(() => _wmOpacity = v),
                ),
              ],
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _watermarkPosition,
                    items: const [
                      DropdownMenuItem(
                          value: 'top_left', child: Text('Top Left')),
                      DropdownMenuItem(
                          value: 'top_right', child: Text('Top Right')),
                      DropdownMenuItem(
                          value: 'bottom_left', child: Text('Bottom Left')),
                      DropdownMenuItem(
                          value: 'bottom_right', child: Text('Bottom Right')),
                      DropdownMenuItem(value: 'center', child: Text('Center')),
                    ],
                    onChanged: _isProcessing
                        ? null
                        : (v) => setState(
                            () => _watermarkPosition = v ?? 'bottom_right'),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: (_isProcessing ||
                          !hasVideos ||
                          (!_isTextWatermark && _watermarkPath == null))
                      ? null
                      : () => _isTextWatermark
                          ? _runTool(
                              (path, onProg) => FFmpegService.addTextWatermark(
                                path,
                                _wmTextController.text,
                                fontPath: _activeFontPath,
                                fontSize: _wmTextSize.round(),
                                fontColor: _wmTextColor,
                                opacity: _wmOpacity,
                                position: _watermarkPosition,
                                onProgress: onProg,
                              ),
                              'Adding Text Watermark',
                            )
                          : _runTool(
                              (path, onProg) => FFmpegService.addWatermark(
                                path,
                                _watermarkPath!,
                                position: _watermarkPosition,
                                logoWidth: _logoWidth.round(),
                                onProgress: onProg,
                              ),
                              'Adding Logo',
                            ),
                  child: const Text('Apply'),
                ),
              ]),
            ],
          ),
        ),
        _buildToolCard(
          'Subtitles / Captions (SRT)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ElevatedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.extractSubtitles(path,
                              onProgress: onProg),
                          'Extracting SRT',
                        ),
                icon: const Icon(Icons.subtitles_rounded),
                label: const Text('Extract SRT from Video'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _isProcessing
                    ? null
                    : () => _pickSingleFile(
                        FileType.custom, ['srt'], (p) => _srtPath = p),
                icon: const Icon(Icons.upload_file_rounded),
                label: Text(
                  _srtPath == null
                      ? 'Select .SRT File to Burn'
                      : p.basename(_srtPath!),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Styled Pop-Up Box & Bold Outline',
                    style: TextStyle(fontSize: 12)),
                value: _styledPopUpSrt,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing
                    ? null
                    : (v) => setState(() => _styledPopUpSrt = v),
              ),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos || _srtPath == null)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.burnSubtitles(
                              path, _srtPath!,
                              styledPopUp: _styledPopUpSrt,
                              primaryColor: _captionStyle.textColorHex,
                              customFontPath: _captionStyle.effectiveFontPath,
                              bgOpacity: _captionStyle.bgOpacity,
                              hasStroke: _captionStyle.hasStroke,
                              strokeColorHex: _captionStyle.strokeColorHex,
                              strokeWidth: _captionStyle.strokeWidth,
                              onProgress: onProg),
                          'Burning Subtitles',
                        ),
                child: const Text('Burn Subtitles onto Video'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Extract Thumbnail / Frame (JPG)',
          Row(children: [
            Expanded(
                child: TextField(
                    controller: _frameTimeController,
                    decoration:
                        const InputDecoration(labelText: 'Time (00:00:05)'))),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: (_isProcessing || !hasVideos)
                  ? null
                  : () => _runTool(
                        (path, onProg) => FFmpegService.extractFrame(
                            path, _frameTimeController.text,
                            onProgress: onProg),
                        'Extracting Frame',
                      ),
              child: const Text('Save JPG'),
            ),
          ]),
        ),
      ],
    );
  }
}
