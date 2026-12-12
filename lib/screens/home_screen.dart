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

  // Undo / Redo History Stacks
  final List<ProjectSnapshot> _undoStack = [];
  final List<ProjectSnapshot> _redoStack = [];

  bool _isProcessing = false;
  bool _isCaptioning = false; // Separate flag so player/timeline stay usable during Whisper
  bool _isDragging = false;
  bool _batchMode = true;
  bool _autoDucking = true;
  bool _isFullScreen = false;
  String _gpuMode = 'cpu'; // 'cpu', 'nvenc', 'qsv'

  double _progress = 0.0;
  // Tabs: 0: Props, 1: Text, 2: Edit, 3: Video, 4: Audio, 5: Convert, 6: Pro, 7: AI
  int _selectedTab = 0;
  String? _outputFolder;
  String? _lastOutputPath;
  String? _previewPath;
  String _statusMessage = 'Ready. Drag & drop videos or download via AI tab.';

  late final Player _player = Player();
  late final VideoController _videoController = VideoController(_player);
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;
  StreamSubscription<bool>? _playSub;

  Duration _currentPos = Duration.zero;
  Duration _totalDur = const Duration(seconds: 30);
  double _currentVideoFps = 30.0;
  bool _isPlaying = false;
  double _volume = 100.0;
  double _lastVolume = 100.0;
  double _pixelsPerSecond = 24.0;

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
  final _textStartController = TextEditingController(text: '0');
  final _textEndController = TextEditingController(text: '10');
  String _textPosition = 'bottom';
  String _textColor = 'white';
  double _textSize = 48;
  String _selectedFontName = 'Arial';
  String? _customFontPath;
  String _textAlign = 'center'; // 'left', 'center', 'right'
  String _textCase = 'normal'; // 'normal', 'upper', 'lower', 'title'
  double _letterSpacing = 0.0;
  double _lineSpacing = 1.2;
  double _textBgOpacity = 0.55;
  bool _textIsBold = true;

  // Captions & In-App SRT Editor inside Text Tab
  String _whisperLang = 'auto';
  String _whisperModel = 'small';
  bool _burnImmediately = false;
  bool _styledPopUpCaptions = true;
  String _captionColorAss = '&H0000FFFF'; // Yellow
  double _captionFontSize = 24.0;
  double _captionBgOpacity = 0.65;
  String _selectedCaptionFontPreset = 'Tahoma (Urdu/Arabic)';
  String? _customCaptionFontPath;
  String? _activeSrtPath;
  List<SrtCue> _srtCues = [];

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
  String _wmTextColor = 'white';

  String? _replaceAudioPath;
  String? _srtPath;
  bool _styledPopUpSrt = true;

  bool get _isAnyBusy => _isProcessing || _isCaptioning;

  List<String> get _videoPaths => _clips.map((c) => c.path).toList();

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

  String get _activeFontPath =>
      _customFontPath ??
      FFmpegService.windowsFonts[_selectedFontName] ??
      r'C:\Windows\Fonts\arial.ttf';

  String? get _effectiveCaptionFontPath =>
      _customCaptionFontPath ??
      FFmpegService.windowsFonts[_selectedCaptionFontPreset];

  double get _currentSec => _currentPos.inMilliseconds / 1000.0;
  double get _totalSec {
    double maxSec = _totalDur.inMilliseconds / 1000.0;
    if (maxSec < 15.0) maxSec = 15.0;
    for (final c in _clips) {
      if (c.endSec > maxSec) maxSec = c.endSec + 5;
    }
    for (final l in _layers) {
      if (l.endSec > maxSec) maxSec = l.endSec + 5;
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
    _textStartController.dispose();
    _textEndController.dispose();
    _wmTextController.dispose();
    super.dispose();
  }

  ProjectSnapshot _captureSnapshot() {
    return ProjectSnapshot(
      clips: _clips.map((c) => c.copy()).toList(),
      layersData: _layers.map(ProjectFileService.layerToJson).toList(),
      layerStyles: _layerStyles.map((k, v) => MapEntry(k, v.copy())),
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
    });
  }

  void _undo() {
    if (_undoStack.isEmpty || _isProcessing) return;
    _redoStack.add(_captureSnapshot());
    final prev = _undoStack.removeLast();
    _restoreSnapshot(prev);
    setState(() => _statusMessage = 'Undo applied.');
  }

  void _redo() {
    if (_redoStack.isEmpty || _isProcessing) return;
    _undoStack.add(_captureSnapshot());
    final next = _redoStack.removeLast();
    _restoreSnapshot(next);
    setState(() => _statusMessage = 'Redo applied.');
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
      brightness: _brightness,
      contrast: _contrast,
      saturation: _saturation,
    );
    setState(() {
      _lastOutputPath = savePath;
      _statusMessage = 'Project saved: ${p.basename(savePath)}';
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
        _brightness = loaded['brightness'] as double;
        _contrast = loaded['contrast'] as double;
        _saturation = loaded['saturation'] as double;
        _selectedClipId = _clips.isNotEmpty ? _clips.first.id : null;
        _selectedLayerId = null;
        _statusMessage = 'Project loaded: ${p.basename(projPath)}';
      });
      if (_clips.isNotEmpty) {
        await _loadPreview(_clips.first.path, autoPlay: false);
      }
    } catch (e) {
      setState(() => _statusMessage = 'Error loading project: $e');
    }
  }

  Future<void> _addMediaToTimeline(String path, {bool autoPlay = false}) async {
    if (!File(path).existsSync()) return;
    final ext = p.extension(path).toLowerCase();
    const audioExts = {'.mp3', '.wav', '.m4a', '.aac', '.ogg'};

    _pushHistory();
    if (audioExts.contains(ext)) {
      final dur = await ClipService.probeDurationSec(path);
      final newLayer = TimelineLayer(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        type: 'audio',
        name: p.basename(path),
        content: path,
        startSec: 0.0,
        endSec: dur,
      );
      setState(() {
        _layers.add(newLayer);
        _layerStyles.putIfAbsent(newLayer.id, () => LayerStyle());
        _selectedLayerId = newLayer.id;
        _selectedClipId = null;
        _selectedTab = 0;
        _statusMessage = 'Added Audio to bottom track: ${p.basename(path)}';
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
      _selectedTab = 0;
      _statusMessage = 'Loaded on V1 + A1: ${newClip.name}';
    });

    await _loadPreview(path, autoPlay: autoPlay);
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
      color: 'cyan',
      bgOpacity: 0.75,
    );
    setState(() {
      _layers.add(newLayer);
      _layerStyles[newLayer.id] = LayerStyle();
      _selectedLayerId = newLayer.id;
      _selectedClipId = null;
      _selectedTab = 0;
      _statusMessage =
          'Added ${newLayer.name} to timeline (Drag on video to position).';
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
      _layerStyles[newLayer.id] = LayerStyle();
      _selectedLayerId = newLayer.id;
      _selectedClipId = null;
      _propTextController.text = defaultTxt;
      _statusMessage = 'Added text layer: $defaultTxt';
    });
  }

  void _selectClip(VideoClipItem clip, String target) async {
    setState(() {
      _selectedClipId = clip.id;
      _selectedClipTarget = target;
      _selectedLayerId = null;
      _selectedTab = 0;
      _statusMessage = target == 'audio'
          ? 'Selected Audio Track (A1) for ${clip.name} — Press Backspace to delete'
          : 'Selected Video Clip (V1): ${clip.name} — Press Backspace to delete';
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
      _layerStyles.putIfAbsent(layer.id, () => LayerStyle());
      if (layer.type == 'text') {
        _propTextController.text = layer.content;
        _textController.text = layer.content;
        _textSize = layer.size.toDouble();
        _textColor = layer.color;
        _textAlign = layer.align;
        _textCase = layer.textCase;
        _letterSpacing = layer.letterSpacing;
        _lineSpacing = layer.lineSpacing;
        _textBgOpacity = layer.bgOpacity;
        _textIsBold = layer.isBold;
        _selectedTab = 1; // Open Text Tab directly
      } else {
        _selectedTab = 0;
      }
      _statusMessage =
          'Selected ${layer.type.toUpperCase()}:${layer.name} — Press Backspace to delete';
    });
  }

  void _deleteSelected() {
    if (_selectedLayerId != null) {
      _pushHistory();
      setState(() {
        _layers.removeWhere((l) => l.id == _selectedLayerId);
        _layerStyles.remove(_selectedLayerId);
        _selectedLayerId = null;
        _statusMessage = 'Overlay layer deleted.';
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
            _player.stop();
          }
          _statusMessage = 'Video clip deleted from timeline.';
        });
      }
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

  Color _colorFromName(String name) {
    switch (name) {
      case 'yellow':
        return Colors.yellow;
      case 'cyan':
        return const Color(0xFF06B6D4);
      case 'red':
        return Colors.redAccent;
      case 'green':
        return Colors.greenAccent;
      case 'purple':
        return const Color(0xFFA855F7);
      case 'black':
        return Colors.black;
      default:
        return Colors.white;
    }
  }

  Future<void> _loadPreview(String path, {bool autoPlay = false}) async {
    if (!File(path).existsSync()) return;
    setState(() => _previewPath = path);
    AiToolsService.probeFps(path).then((fps) {
      if (mounted && _previewPath == path) {
        setState(() => _currentVideoFps = fps);
      }
    });
    await _player.open(Media(path), play: autoPlay);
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
      setState(() => _statusMessage =
          'Move the Cyan Playhead forward before clicking Blade / Split.');
      return;
    }
    _pushHistory();
    final splitTime = _formatFfmpegDuration(_currentPos);
    setState(() {
      _isProcessing = true;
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
        _statusMessage =
            'Split complete at $splitTime! Created 2 editable clips on V1.';
      });
    } catch (e) {
      setState(() => _statusMessage = 'Error: $e');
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
      _progress = 0.2;
      _statusMessage = 'Rendering clip edits ($_gpuMode)...';
    });
    try {
      final out = await ClipService.renderClipEdits(
        clip,
        gpuMode: _gpuMode,
        onProgress: (v) => setState(() => _progress = v),
      );
      final new
