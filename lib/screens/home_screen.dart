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
          'Selected ${layer.type.toUpperCase()}: ${layer.name} — Press Backspace to delete';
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
        _statusMessage = 'Clip edits applied & saved: ${p.basename(out)}';
      });
      await _loadPreview(out, autoPlay: true);
    } catch (e) {
      setState(() => _statusMessage = 'Error: $e');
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
                setState(() => _layers.add(newLayer));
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
    if (_isProcessing || _layers.isEmpty) return;
    final baseVideo = _activePreviewClip?.path;
    if (baseVideo == null) return;
    setState(() {
      _isProcessing = true;
      _progress = 0.0;
      _statusMessage =
          'Rendering multi-layer timeline (${_layers.length + 1} layers, Auto-Duck: ${_autoDucking ? "ON" : "OFF"})...';
    });
    try {
      final out = await FFmpegService.exportTimeline(
        baseVideo,
        _layers,
        autoDucking: _autoDucking,
        onProgress: (val) => setState(() => _progress = val),
      );
      setState(() {
        _lastOutputPath = out;
        _statusMessage = 'Timeline exported! Saved: ${p.basename(out)}';
      });
    } catch (e) {
      setState(() => _statusMessage = 'Error: $e');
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
        _statusMessage =
            'Done! Saved ${outputs.length} file(s). Last output: ${p.basename(outputs.last)}';
      });
    } catch (e) {
      setState(() => _statusMessage = 'Error: $e');
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  Future<void> _runMerge({bool withTransition = false}) async {
    setState(() {
      _isProcessing = true;
      _progress = 0.0;
      _statusMessage = withTransition
          ? 'Applying $_selectedTransition transition to ${_clips.length} videos...'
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
      });
    } catch (e) {
      setState(() => _statusMessage = 'Error: $e');
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  // Cancel active Whisper captioning or model download immediately
  void _handleCancelCaptioning() {
    AiToolsService.cancelActiveTask();
    setState(() {
      _isCaptioning = false;
      _progress = 0.0;
      _statusMessage = 'Caption generation cancelled.';
    });
  }

  // Whisper & SRT Editor handlers inside Text Tab (Non-blocking UI + Cancellable)
  Future<void> _handleDownloadWhisperModelOnly() async {
    if (_isAnyBusy) return;
    setState(() {
      _isCaptioning = true;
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
        setState(() {
          _statusMessage = 'Whisper $_whisperModel model ready offline!';
        });
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        setState(() => _statusMessage = 'Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isCaptioning = false);
      }
    }
  }

  Future<void> _handleGenerateCaptions() async {
    final activeVid = _activePreviewClip?.path;
    if (activeVid == null || _isAnyBusy) return;
    setState(() {
      _isCaptioning = true;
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
      final loadedCues = await AiToolsService.loadSrtFile(srtPath);
      if (mounted) {
        setState(() {
          _activeSrtPath = srtPath;
          _srtCues = loadedCues;
          _lastOutputPath = srtPath;
        });
      }

      if (_burnImmediately && !AiToolsService.isCancelRequested) {
        final burnedOut = await AiToolsService.burnEditedSrt(
          activeVid,
          srtPath,
          styledPopUp: _styledPopUpCaptions,
          primaryColor: _captionColorAss,
          fontSize: _captionFontSize.round(),
          customFontPath: _effectiveCaptionFontPath,
          bgOpacity: _captionBgOpacity,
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
          setState(() {
            _lastOutputPath = burnedOut;
            _statusMessage =
                'Captions loaded in editor & burned: ${p.basename(burnedOut)}';
          });
          await _addMediaToTimeline(burnedOut, autoPlay: true);
        }
      } else if (mounted) {
        setState(() {
          _statusMessage =
              'Generated ${loadedCues.length} caption lines — edit in Text Tab & click Burn!';
        });
      }
    } catch (e) {
      if (mounted && !AiToolsService.isCancelRequested) {
        setState(() => _statusMessage = 'Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isCaptioning = false);
      }
    }
  }

  Future<void> _handleOpenExistingSrt() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['srt'],
    );
    if (res == null || res.files.single.path == null) return;
    final path = res.files.single.path!;
    final cues = await AiToolsService.loadSrtFile(path);
    setState(() {
      _activeSrtPath = path;
      _srtCues = cues;
      _statusMessage = 'Loaded ${cues.length} lines from ${p.basename(path)}';
    });
  }

  Future<void> _handleSaveSrtOnly() async {
    if (_activeSrtPath == null || _srtCues.isEmpty) return;
    await AiToolsService.saveSrtCues(_activeSrtPath!, _srtCues);
    setState(() {
      _lastOutputPath = _activeSrtPath;
      _statusMessage = 'Saved edited SRT: ${p.basename(_activeSrtPath!)}';
    });
  }

  Future<void> _handleBurnEditedSrt() async {
    final activeVid = _activePreviewClip?.path;
    if (activeVid == null || _activeSrtPath == null || _srtCues.isEmpty) return;
    setState(() {
      _isProcessing = true;
      _progress = 0.1;
      _statusMessage = 'Saving & burning edited captions...';
    });
    try {
      await AiToolsService.saveSrtCues(_activeSrtPath!, _srtCues);
      final out = await AiToolsService.burnEditedSrt(
        activeVid,
        _activeSrtPath!,
        styledPopUp: _styledPopUpCaptions,
        primaryColor: _captionColorAss,
        fontSize: _captionFontSize.round(),
        customFontPath: _effectiveCaptionFontPath,
        bgOpacity: _captionBgOpacity,
        onProgress: (msg, prog) => setState(() {
          _statusMessage = msg;
          _progress = prog;
        }),
      );
      setState(() {
        _lastOutputPath = out;
        _statusMessage = 'Burned edited captions: ${p.basename(out)}';
      });
      await _addMediaToTimeline(out, autoPlay: true);
    } catch (e) {
      setState(() => _statusMessage = 'Error: $e');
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

  Widget _buildShapePreviewWidget(TimelineLayer layer) {
    final s = (layer.size * 0.55).clamp(24.0, 220.0);
    final col = _colorFromName(layer.color)
        .withOpacity(layer.bgOpacity.clamp(0.15, 1.0));
    final kind = layer.content.toLowerCase();

    if (kind.contains('circle')) {
      return Container(
        width: s,
        height: s,
        decoration: BoxDecoration(
          color: col,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white54, width: 1.5),
        ),
      );
    } else if (kind.contains('round')) {
      return Container(
        width: s * 1.5,
        height: s * 0.85,
        decoration: BoxDecoration(
          color: col,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white54, width: 1.5),
        ),
      );
    } else if (kind.contains('line')) {
      return Container(
        width: s * 2.0,
        height: 6,
        decoration: BoxDecoration(
          color: col,
          borderRadius: BorderRadius.circular(3),
        ),
      );
    }
    return Container(
      width: s * 1.4,
      height: s * 0.85,
      decoration: BoxDecoration(
        color: col,
        border: Border.all(color: Colors.white54, width: 1.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasVideos = _clips.isNotEmpty;
    final activeClip = _activePreviewClip;

    return ShortcutHandler(
      onPlayPause: () {
        if (_previewPath != null) _player.playOrPause();
      },
      onBladeSplit: _runBladeSplit,
      onDeleteSelected: _deleteSelected,
      onSeekBackward: () => _stepFrames(-1),
      onSeekForward: () => _stepFrames(1),
      onStepFrames: _stepFrames,
      onToggleMute: _toggleMute,
      onExportTimeline: _exportTimeline,
      onZoomIn: () => setState(
          () => _pixelsPerSecond = (_pixelsPerSecond + 8.0).clamp(8.0, 120.0)),
      onZoomOut: () => setState(
          () => _pixelsPerSecond = (_pixelsPerSecond - 8.0).clamp(8.0, 120.0)),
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
                preferredSize: const Size.fromHeight(60),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF151E32),
                    border: Border(
                        bottom: BorderSide(color: Colors.white.withAlpha(18))),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                              colors: [Color(0xFF06B6D4), Color(0xFFA855F7)]),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.bolt,
                            color: Colors.white, size: 20),
                      ),
                      const SizedBox(width: 12),
                      const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('FFmpeg Studio',
                              style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.5)),
                          Text('Multi-Layer Video & AI Editor',
                              style: TextStyle(
                                  fontSize: 11, color: Colors.white54)),
                        ],
                      ),
                      const Spacer(),
                      // Hardware Acceleration (GPU) Selector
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
                                fontSize: 12, color: Colors.white70),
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
                                          'Hardware Encoder set to: ${_gpuMode.toUpperCase()}';
                                    });
                                  },
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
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
                                        size: 15, color: Color(0xFF06B6D4)),
                                    const SizedBox(width: 6),
                                    Text(
                                      _outputFolder == null
                                          ? 'Output: Same Folder'
                                          : 'Output: ${p.basename(_outputFolder!)}',
                                      style: const TextStyle(
                                          fontSize: 12, color: Colors.white70),
                                    ),
                                  ],
                                ),
                              ),
                              if (_outputFolder != null) ...[
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: _isProcessing
                                      ? null
                                      : _clearOutputFolder,
                                  child: const Icon(Icons.close_rounded,
                                      size: 14, color: Colors.redAccent),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0B1120),
                          borderRadius: BorderRadius.circular(20),
                          border:
                              Border.all(color: Colors.white.withAlpha(20)),
                        ),
                        child: Row(
                          children: [
                            const Text('Batch Mode',
                                style: TextStyle(
                                    fontSize: 12, color: Colors.white70)),
                            const SizedBox(width: 4),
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
                      const SizedBox(width: 10),
                      ElevatedButton.icon(
                        onPressed: _isProcessing ? null : _pickVideos,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add Videos'),
                      ),
                      if (hasVideos) ...[
                        const SizedBox(width: 8),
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
                                    _previewPath = null;
                                    _currentPos = Duration.zero;
                                    _statusMessage = 'Workspace cleared.';
                                  });
                                },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                            side: BorderSide(
                                color: Colors.redAccent.withAlpha(100)),
                            padding: const EdgeInsets.symmetric(
                                vertical: 13, horizontal: 14),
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
              '.m4a'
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
          child: Column(
            children: [
              Expanded(
                flex: 6,
                child: Row(
                  children: [
                    // Video Preview Canvas (Stays unlocked during Whisper captioning!)
                    Expanded(
                      flex: 6,
                      child: Container(
                        margin: _isFullScreen
                            ? const EdgeInsets.all(6)
                            : const EdgeInsets.fromLTRB(14, 12, 8, 8),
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
                                            color: const Color(0xFF06B6D4)
                                                .withAlpha(80)),
                                      ),
                                      child: const Icon(
                                          Icons.video_library_rounded,
                                          size: 40,
                                          color: Color(0xFF06B6D4)),
                                    ),
                                    const SizedBox(height: 14),
                                    const Text(
                                        'Drag & Drop Videos or Audio Here',
                                        style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold)),
                                    const SizedBox(height: 4),
                                    const Text(
                                        'Arrows: ±1 Frame • Shift+Arrows: ±10 Frames • Backspace: Delete • F: Fullscreen',
                                        style: TextStyle(
                                            fontSize: 11.5,
                                            color: Colors.white54)),
                                  ],
                                ),
                              )
                            : Column(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        12, 8, 12, 6),
                                    child: Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF0B1120),
                                            borderRadius:
                                                BorderRadius.circular(16),
                                            border: Border.all(
                                                color: const Color(0xFF06B6D4)
                                                    .withAlpha(80)),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                  Icons
                                                      .play_circle_outline_rounded,
                                                  size: 14,
                                                  color: Color(0xFF06B6D4)),
                                              const SizedBox(width: 6),
                                              Text(
                                                _previewPath == null
                                                    ? 'No Preview'
                                                    : 'Preview: ${p.basename(_previewPath!)} (${_currentVideoFps.round()} fps)',
                                                style: const TextStyle(
                                                    fontSize: 11.5),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const Spacer(),
                                        if (_isFullScreen)
                                          OutlinedButton.icon(
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor:
                                                  Colors.amberAccent,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 4),
                                              minimumSize: Size.zero,
                                            ),
                                            onPressed: () => setState(
                                                () => _isFullScreen = false),
                                            icon: const Icon(
                                                Icons.fullscreen_exit_rounded,
                                                size: 15),
                                            label: const Text(
                                                'Exit Fullscreen [Esc]',
                                                style: TextStyle(fontSize: 11)),
                                          )
                                        else
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFA855F7)
                                                  .withAlpha(35),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            child: const Row(
                                              children: [
                                                Icon(Icons.open_with_rounded,
                                                    size: 12,
                                                    color: Color(0xFFA855F7)),
                                                SizedBox(width: 4),
                                                Text('LIVE TRANSFORM PREVIEW',
                                                    style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color:
                                                            Color(0xFFA855F7))),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    child: Container(
                                      margin: const EdgeInsets.symmetric(
                                          horizontal: 12),
                                      decoration: BoxDecoration(
                                        color: Colors.black,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                            color: Colors.white.withAlpha(20)),
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: LayoutBuilder(
                                          builder: (context, constraints) {
                                            final canvasW = constraints.maxWidth
                                                .clamp(1.0, 9999.0);
                                            final canvasH = constraints
                                                .maxHeight
                                                .clamp(1.0, 9999.0);

                                            final clipScale =
                                                activeClip?.scale ?? 1.0;
                                            final clipRotRad =
                                                ((activeClip?.rotation ?? 0.0) *
                                                    math.pi /
                                                    180.0);
                                            final clipOpacity =
                                                (activeClip?.opacity ?? 1.0)
                                                    .clamp(0.0, 1.0);
                                            final dx =
                                                ((activeClip?.xPos ?? 0.5) -
                                                        0.5) *
                                                    canvasW;
                                            final dy =
                                                ((activeClip?.yPos ?? 0.5) -
                                                        0.5) *
                                                    canvasH;

                                            return Stack(
                                              fit: StackFit.expand,
                                              children: [
                                                Opacity(
                                                  opacity: clipOpacity,
                                                  child: Transform.translate(
                                                    offset: Offset(dx, dy),
                                                    child: Transform.rotate(
                                                      angle: clipRotRad,
                                                      child: Transform.scale(
                                                        scale: clipScale,
                                                        child: ColorFiltered(
                                                          colorFilter:
                                                              ColorFilter.matrix(
                                                                  _buildColorMatrix()),
                                                          child: Video(
                                                            controller:
                                                                _videoController,
                                                            controls: (state) =>
                                                                const SizedBox
                                                                    .shrink(),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                ..._layers
                                                    .where((l) =>
                                                        l.isVisible &&
                                                        l.type != 'audio' &&
                                                        _currentSec >=
                                                            l.startSec &&
                                                        _currentSec <=
                                                            l.endSec)
                                                    .map((layer) {
                                                  final isSel = layer.id ==
                                                      _selectedLayerId;
                                                  final lStyle =
                                                      _layerStyles[layer.id] ??
                                                          LayerStyle();
                                                  return Align(
                                                    alignment: Alignment(
                                                        layer.xPos * 2 - 1,
                                                        layer.yPos * 2 - 1),
                                                    child: Opacity(
                                                      opacity: lStyle.opacity
                                                          .clamp(0.0, 1.0),
                                                      child: Transform.rotate(
                                                        angle: lStyle.rotation *
                                                            math.pi /
                                                            180.0,
                                                        child: MouseRegion(
                                                          cursor:
                                                              SystemMouseCursors
                                                                  .move,
                                                          child:
                                                              GestureDetector(
                                                            onTap: () =>
                                                                _selectLayer(
                                                                    layer),
                                                            onPanStart: (_) =>
                                                                _selectLayer(
                                                                    layer),
                                                            onPanUpdate:
                                                                (details) {
                                                              setState(() {
                                                                layer.xPos = (layer
                                                                            .xPos +
                                                                        details.delta.dx /
                                                                            canvasW)
                                                                    .clamp(0.0,
                                                                        1.0);
                                                                layer.yPos = (layer
                                                                            .yPos +
                                                                        details.delta.dy /
                                                                            canvasH)
                                                                    .clamp(0.0,
                                                                        1.0);
                                                                layer.position =
                                                                    'custom';
                                                              });
                                                            },
                                                            child: Container(
                                                              decoration:
                                                                  BoxDecoration(
                                                                border:
                                                                    Border.all(
                                                                  color: isSel
                                                                      ? const Color(
                                                                          0xFF06B6D4)
                                                                      : Colors
                                                                          .white
                                                                          .withAlpha(
                                                                              40),
                                                                  width: isSel
                                                                      ? 2
                                                                      : 1,
                                                                ),
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                            6),
                                                              ),
                                                              child: layer
                                                                          .type ==
                                                                      'image'
                                                                  ? Image.file(
                                                                      File(layer
                                                                          .content),
                                                                      width: (layer.size *
                                                                              0.55)
                                                                          .clamp(
                                                                              30.0,
                                                                              260.0),
                                                                      fit: BoxFit
                                                                          .contain,
                                                                    )
                                                                  : layer.type ==
                                                                          'shape'
                                                                      ? _buildShapePreviewWidget(
                                                                          layer)
                                                                      : Container(
                                                                          padding: const EdgeInsets
                                                                              .symmetric(
                                                                              horizontal:
                                                                                  10,
                                                                              vertical:
                                                                                  5),
                                                                          decoration:
                                                                              BoxDecoration(
                                                                            color: Colors
                                                                                .black
                                                                                .withOpacity(layer.bgOpacity.clamp(0.0, 1.0)),
                                                                            borderRadius:
                                                                                BorderRadius.circular(5),
                                                                          ),
                                                                          child:
                                                                              Text(
                                                                            layer
                                                                                .formattedText,
                                                                            textAlign: layer.align == 'left'
                                                                                ? TextAlign.left
                                                                                : layer.align == 'right'
                                                                                    ? TextAlign.right
                                                                                    : TextAlign.center,
                                                                            style:
                                                                                TextStyle(
                                                                              color: _colorFromName(layer.color),
                                                                              fontSize: (layer.size * 0.45).clamp(12.0, 48.0),
                                                                              fontWeight: layer.isBold ? FontWeight.bold : FontWeight.normal,
                                                                              height: layer.lineSpacing,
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
                                              ],
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding:
                                        const EdgeInsets.fromLTRB(12, 4, 12, 8),
                                    child: Row(
                                      children: [
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          tooltip: 'Previous Frame (Left Arrow)',
                                          icon: const Icon(
                                              Icons.skip_previous_rounded,
                                              size: 18,
                                              color: Colors.white70),
                                          onPressed: () => _stepFrames(-1),
                                        ),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          tooltip: 'Play / Pause (Space)',
                                          icon: Icon(
                                            _isPlaying
                                                ? Icons
                                                    .pause_circle_filled_rounded
                                                : Icons
                                                    .play_circle_filled_rounded,
                                            color: const Color(0xFF06B6D4),
                                            size: 28,
                                          ),
                                          onPressed: () =>
                                              _player.playOrPause(),
                                        ),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          tooltip: 'Next Frame (Right Arrow)',
                                          icon: const Icon(
                                              Icons.skip_next_rounded,
                                              size: 18,
                                              color: Colors.white70),
                                          onPressed: () => _stepFrames(1),
                                        ),
                                        Text(
                                          '${_formatDuration(_currentPos)} / ${_formatDuration(_totalDur)}',
                                          style: const TextStyle(
                                              fontSize: 11.5,
                                              fontFamily: 'Consolas',
                                              color: Colors.white70),
                                        ),
                                        Expanded(
                                          child: SliderTheme(
                                            data: SliderTheme.of(context)
                                                .copyWith(
                                              trackHeight: 4,
                                              thumbShape:
                                                  const RoundSliderThumbShape(
                                                      enabledThumbRadius: 6),
                                            ),
                                            child: Slider(
                                              value: _currentSec.clamp(
                                                  0.0,
                                                  (_totalDur.inMilliseconds /
                                                          1000.0)
                                                      .clamp(0.1,
                                                          double.infinity)),
                                              min: 0.0,
                                              max: (_totalDur.inMilliseconds /
                                                      1000.0)
                                                  .clamp(0.1, double.infinity),
                                              activeColor:
                                                  const Color(0xFF06B6D4),
                                              inactiveColor: Colors.white12,
                                              onChanged: (v) =>
                                                  _seekToSeconds(v),
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          tooltip: 'Mute / Unmute (M)',
                                          icon: Icon(
                                            _volume == 0
                                                ? Icons.volume_off_rounded
                                                : Icons.volume_up_rounded,
                                            size: 16,
                                            color: Colors.white54,
                                          ),
                                          onPressed: _toggleMute,
                                        ),
                                        SizedBox(
                                          width: 75,
                                          child: SliderTheme(
                                            data: SliderTheme.of(context)
                                                .copyWith(
                                              trackHeight: 3,
                                              thumbShape:
                                                  const RoundSliderThumbShape(
                                                      enabledThumbRadius: 5),
                                            ),
                                            child: Slider(
                                              value: _volume,
                                              min: 0,
                                              max: 100,
                                              activeColor:
                                                  const Color(0xFFA855F7),
                                              inactiveColor: Colors.white12,
                                              onChanged: (v) {
                                                setState(() => _volume = v);
                                                _player.setVolume(v);
                                              },
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          tooltip: _isFullScreen
                                              ? 'Exit Full Screen (Esc / F)'
                                              : 'Full Screen Preview (F)',
                                          icon: Icon(
                                            _isFullScreen
                                                ? Icons.fullscreen_exit_rounded
                                                : Icons.fullscreen_rounded,
                                            size: 22,
                                            color: const Color(0xFF06B6D4),
                                          ),
                                          onPressed: () => setState(() =>
                                              _isFullScreen = !_isFullScreen),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),

                    // Right Inspector & Tools Panel (Hidden in Full Screen)
                    if (!_isFullScreen)
                      Expanded(
                        flex: 4,
                        child: Container(
                          margin: const EdgeInsets.fromLTRB(6, 12, 14, 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF151E32),
                            borderRadius: BorderRadius.circular(14),
                            border:
                                Border.all(color: Colors.white.withAlpha(18)),
                          ),
                          child: Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(6),
                                child: Row(
                                  children: [
                                    _buildTabButton(
                                        0, Icons.tune_rounded, 'Props'),
                                    const SizedBox(width: 2),
                                    _buildTabButton(1,
                                        Icons.text_fields_rounded, 'Text'),
                                    const SizedBox(width: 2),
                                    _buildTabButton(2,
                                        Icons.auto_fix_high_rounded, 'Edit'),
                                    const SizedBox(width: 2),
                                    _buildTabButton(3,
                                        Icons.movie_filter_rounded, 'Video'),
                                    const SizedBox(width: 2),
                                    _buildTabButton(
                                        4, Icons.audiotrack_rounded, 'Audio'),
                                    const SizedBox(width: 2),
                                    _buildTabButton(5,
                                        Icons.transform_rounded, 'Convert'),
                                    const SizedBox(width: 2),
                                    _buildTabButton(
                                        6, Icons.auto_awesome_rounded, 'Pro'),
                                    const SizedBox(width: 2),
                                    _buildTabButton(
                                        7, Icons.smart_toy_rounded, 'AI'),
                                  ],
                                ),
                              ),
                              Divider(
                                  height: 1, color: Colors.white.withAlpha(18)),
                              Expanded(
                                child: SingleChildScrollView(
                                  padding: const EdgeInsets.all(14),
                                  child: _buildSelectedTabContent(hasVideos),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // Bottom Premiere Pro Multi-Track Timeline (Stays unlocked during Whisper!)
              if (!_isFullScreen)
                Expanded(
                  flex: 4,
                  child: TimelinePanel(
                    clips: _clips,
                    selectedClipId: _selectedClipId,
                    selectedClipTarget: _selectedClipTarget,
                    layers: _layers,
                    selectedLayerId: _selectedLayerId,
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
                    onPlayPause: () => _player.playOrPause(),
                    onBladeSplit: _runBladeSplit,
                    onAddLayer: _showAddLayerDialog,
                    onAddShape: _addShapeLayer,
                    onExportTimeline: _exportTimeline,
                    onZoomChanged: (v) => setState(() => _pixelsPerSecond = v),
                    onZoomIn: () => setState(() => _pixelsPerSecond =
                        (_pixelsPerSecond + 8.0).clamp(8.0, 120.0)),
                    onZoomOut: () => setState(() => _pixelsPerSecond =
                        (_pixelsPerSecond - 8.0).clamp(8.0, 120.0)),
                    onSeek: _seekToSeconds,
                    onSelectClip: _selectClip,
                    onToggleClipLink: (clip) {
                      _pushHistory();
                      setState(() {
                        clip.isAudioLinked = !clip.isAudioLinked;
                        _statusMessage = clip.isAudioLinked
                            ? 'Linked V1 Video & A1 Audio'
                            : 'Unlinked A1 Audio (Press Backspace to delete A1 separately)';
                      });
                    },
                    onDeleteClip: (clip) {
                      _pushHistory();
                      setState(() {
                        _clips.removeWhere((c) => c.id == clip.id);
                        if (_selectedClipId == clip.id) _selectedClipId = null;
                        _statusMessage = 'Deleted clip: ${clip.name}';
                      });
                    },
                    onDeleteClipAudio: (clip) {
                      _pushHistory();
                      setState(() {
                        clip.hasAudio = false;
                        _selectedClipTarget = 'video';
                        _statusMessage =
                            'Removed A1 Audio track from ${clip.name}';
                      });
                      _player.setVolume(0.0);
                    },
                    onSelectLayer: _selectLayer,
                    onToggleVisibility: (idx) {
                      _pushHistory();
                      setState(() =>
                          _layers[idx].isVisible = !_layers[idx].isVisible);
                    },
                    onDeleteLayer: (idx) {
                      _pushHistory();
                      setState(() {
                        final id = _layers[idx].id;
                        if (_selectedLayerId == id) _selectedLayerId = null;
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
                      _statusMessage = v
                          ? 'Auto-Ducking ON: Music lowers automatically during voice.'
                          : 'Auto-Ducking OFF';
                    }),
                  ),
                ),
            ],
          ),
        ),
        bottomNavigationBar: _isFullScreen
            ? null
            : Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF151E32),
                  border:
                      Border(top: BorderSide(color: Colors.white.withAlpha(18))),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_isAnyBusy) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          minHeight: 5,
                          value: _progress > 0 ? _progress : null,
                          backgroundColor: const Color(0xFF0B1120),
                          color: _isCaptioning
                              ? const Color(0xFFA855F7)
                              : const Color(0xFF06B6D4),
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    Row(
                      children: [
                        Icon(_isAnyBusy ? Icons.sync : Icons.info_outline_rounded,
                            size: 15, color: const Color(0xFF06B6D4)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(_statusMessage,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.white70)),
                        ),
                        if (_isAnyBusy && _progress > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF06B6D4).withAlpha(35),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${(_progress * 100).toStringAsFixed(0)}%',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  color: Color(0xFF06B6D4)),
                            ),
                          ),
                        if (_isCaptioning) ...[
                          const SizedBox(width: 10),
                          ElevatedButton.icon(
                            onPressed: _handleCancelCaptioning,
                            icon: const Icon(Icons.stop_circle_rounded,
                                size: 15),
                            label: const Text('Cancel'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.redAccent,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6),
                              minimumSize: Size.zero,
                            ),
                          ),
                        ],
                        if (!_isAnyBusy && _canPreviewLastOutput) ...[
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            onPressed: () => _addMediaToTimeline(
                                _lastOutputPath!,
                                autoPlay: true),
                            icon:
                                const Icon(Icons.play_arrow_rounded, size: 15),
                            label: const Text('Load Output to Timeline'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFA855F7),
                              side: BorderSide(
                                  color:
                                      const Color(0xFFA855F7).withAlpha(140)),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        ],
                        if (!_isAnyBusy &&
                            (_lastOutputPath != null ||
                                _outputFolder != null)) ...[
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            onPressed: _openOutputFolder,
                            icon:
                                const Icon(Icons.folder_open_rounded, size: 15),
                            label: const Text('Open Output Folder'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF06B6D4),
                              side: BorderSide(
                                  color:
                                      const Color(0xFF06B6D4).withAlpha(120)),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        ],
                      ],
                    ),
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

  Widget _buildToolCard(String title, Widget child) {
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
              style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF22D3EE))),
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
          onAddLayer: _showAddLayerDialog,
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
          }),
          onVideoReady: (path) async =>
              await _addMediaToTimeline(path, autoPlay: true),
          onOutputReady: (path) => setState(() => _lastOutputPath = path),
        );
    }
  }

  /// DEDICATED TEXT & CAPTIONS TAB (Typography + Alignment + Spacing + Casing + Fast Whisper + Cancel + SRT Editor)
  Widget _buildTextAndCaptionsTab(bool hasVideos) {
    final selLayer = _selectedLayer;
    final isEditingTextLayer = selLayer != null && selLayer.type == 'text';
    final modelReady = AiToolsService.isModelReady(_whisperModel);
    final isRtlLang = _whisperLang == 'ur' || _whisperLang == 'ar';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Add Text & Typography Inspector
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
                    child: DropdownButtonFormField<String>(
                      value: _textColor,
                      decoration: const InputDecoration(labelText: 'Text Color'),
                      items: const [
                        DropdownMenuItem(value: 'white', child: Text('White')),
                        DropdownMenuItem(
                            value: 'yellow', child: Text('Yellow')),
                        DropdownMenuItem(value: 'cyan', child: Text('Cyan')),
                        DropdownMenuItem(value: 'red', child: Text('Red')),
                        DropdownMenuItem(value: 'black', child: Text('Black')),
                      ],
                      onChanged: _isProcessing
                          ? null
                          : (v) => setState(() {
                                _textColor = v ?? 'white';
                                if (isEditingTextLayer) {
                                  selLayer.color = _textColor;
                                }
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

        // 2. Fast AI Auto-Captions & In-App SRT Editor (with Cancel Button)
        _buildToolCard(
          'AI Auto-Captions & SRT Editor (Fast Multi-Core)',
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
                          if (_whisperLang == 'ur' ||
                              _whisperLang == 'ar' ||
                              _whisperLang == 'hi') {
                            _selectedCaptionFontPreset =
                                'Tahoma (Urdu/Arabic)';
                          }
                        });
                      },
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _whisperModel,
                decoration:
                    const InputDecoration(labelText: 'Offline AI Model'),
                items: const [
                  DropdownMenuItem(
                      value: 'small',
                      child:
                          Text('Small (~488 MB - Fast & Recommended)')),
                  DropdownMenuItem(
                      value: 'base',
                      child: Text('Base (~148 MB - Ultra Fast)')),
                  DropdownMenuItem(
                      value: 'medium',
                      child:
                          Text('Medium (~1.5 GB - High Accuracy, Slower)')),
                ],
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
                      'Download $_whisperModel Model Once (Offline Cache)'),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _selectedCaptionFontPreset,
                      decoration:
                          const InputDecoration(labelText: 'Caption Font'),
                      items: FFmpegService.windowsFonts.keys
                          .map((name) =>
                              DropdownMenuItem(value: name, child: Text(name)))
                          .toList(),
                      onChanged: _isAnyBusy
                          ? null
                          : (v) => setState(() {
                                _selectedCaptionFontPreset =
                                    v ?? 'Tahoma (Urdu/Arabic)';
                                _customCaptionFontPath = null;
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
                        : () => _pickSingleFile(FileType.custom, ['ttf', 'otf'],
                            (path) => _customCaptionFontPath = path),
                    icon: const Icon(Icons.font_download_rounded, size: 15),
                    label: Text(
                      _customCaptionFontPath == null
                          ? 'Nastaleeq / TTF'
                          : p.basenameWithoutExtension(_customCaptionFontPath!),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _captionColorAss,
                      decoration:
                          const InputDecoration(labelText: 'Caption Color'),
                      items: const [
                        DropdownMenuItem(
                            value: '&H0000FFFF', child: Text('Yellow')),
                        DropdownMenuItem(
                            value: '&H00FFFF00', child: Text('Cyan')),
                        DropdownMenuItem(
                            value: '&H00FFFFFF', child: Text('White')),
                        DropdownMenuItem(
                            value: '&H0000FF00', child: Text('Green')),
                      ],
                      onChanged: _isAnyBusy
                          ? null
                          : (v) => setState(
                              () => _captionColorAss = v ?? '&H0000FFFF'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Size: ${_captionFontSize.round()} px',
                            style: const TextStyle(fontSize: 11)),
                        Slider(
                          value: _captionFontSize,
                          min: 18,
                          max: 42,
                          divisions: 24,
                          activeColor: const Color(0xFF06B6D4),
                          onChanged: _isAnyBusy
                              ? null
                              : (v) => setState(() => _captionFontSize = v),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Caption Background Opacity:',
                      style: TextStyle(fontSize: 11.5)),
                  Text('${(_captionBgOpacity * 100).round()}%',
                      style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFA855F7))),
                ],
              ),
              Slider(
                value: _captionBgOpacity,
                min: 0.0,
                max: 1.0,
                divisions: 20,
                activeColor: const Color(0xFFA855F7),
                onChanged: _isAnyBusy
                    ? null
                    : (v) => setState(() => _captionBgOpacity = v),
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Styled Pop-Up Box & Bold Outline',
                    style: TextStyle(fontSize: 12)),
                value: _styledPopUpCaptions,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isAnyBusy
                    ? null
                    : (v) => setState(() => _styledPopUpCaptions = v),
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                    'Also Burn Immediately (Still Editable Below)',
                    style: TextStyle(fontSize: 11.5)),
                value: _burnImmediately,
                activeColor: const Color(0xFFA855F7),
                onChanged: _isAnyBusy
                    ? null
                    : (v) => setState(() => _burnImmediately = v),
              ),
              if (_isCaptioning)
                ElevatedButton.icon(
                  onPressed: _handleCancelCaptioning,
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
                            : _handleGenerateCaptions,
                        icon:
                            const Icon(Icons.closed_caption_rounded, size: 16),
                        label: Text(modelReady
                            ? 'Generate Captions to Editor'
                            : 'Download & Generate'),
                      ),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      onPressed: _isAnyBusy ? null : _handleOpenExistingSrt,
                      icon: const Icon(Icons.folder_open_rounded, size: 15),
                      label: const Text('Open .SRT'),
                    ),
                  ],
                ),
              if (_srtCues.isNotEmpty) ...[
                const Divider(height: 20),
                Row(
                  children: [
                    const Icon(Icons.edit_note_rounded,
                        size: 16, color: Color(0xFF06B6D4)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'In-App SRT Editor (${_srtCues.length} lines)',
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF06B6D4)),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close SRT Editor',
                      icon: const Icon(Icons.close_rounded,
                          size: 15, color: Colors.white54),
                      onPressed: _isAnyBusy
                          ? null
                          : () => setState(() {
                                _srtCues = [];
                                _activeSrtPath = null;
                              }),
                    ),
                  ],
                ),
                Container(
                  height: 230,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0B1120),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white.withAlpha(20)),
                  ),
                  child: ListView.builder(
                    itemCount: _srtCues.length,
                    itemBuilder: (ctx, idx) {
                      final cue = _srtCues[idx];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF151E32),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.white.withAlpha(14)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Text(
                                  '#${idx + 1}  ${cue.timecode}',
                                  style: const TextStyle(
                                      fontSize: 10.5,
                                      fontFamily: 'Consolas',
                                      color: Colors.white60),
                                ),
                                const Spacer(),
                                InkWell(
                                  onTap: _isAnyBusy
                                      ? null
                                      : () => setState(
                                          () => _srtCues.removeAt(idx)),
                                  child: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 14,
                                      color: Colors.redAccent),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            TextFormField(
                              key: ValueKey(
                                  '${_activeSrtPath}_${cue.index}_$idx'),
                              initialValue: cue.text,
                              maxLines: null,
                              textDirection: isRtlLang
                                  ? TextDirection.rtl
                                  : TextDirection.ltr,
                              style: const TextStyle(fontSize: 13),
                              decoration: const InputDecoration(
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 6),
                              ),
                              onChanged: (val) => cue.text = val,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _isAnyBusy ? null : _handleSaveSrtOnly,
                      icon: const Icon(Icons.save_rounded, size: 14),
                      label: const Text('Save .SRT'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: (_isAnyBusy || !hasVideos)
                            ? null
                            : _handleBurnEditedSrt,
                        icon: const Icon(Icons.local_fire_department_rounded,
                            size: 16),
                        label: const Text('Save & Burn onto Video'),
                      ),
                    ),
                  ],
                ),
              ],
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
                DropdownButtonFormField<String>(
                  value: _wmTextColor,
                  decoration: const InputDecoration(labelText: 'Text Color'),
                  items: const [
                    DropdownMenuItem(value: 'white', child: Text('White')),
                    DropdownMenuItem(value: 'yellow', child: Text('Yellow')),
                    DropdownMenuItem(value: 'cyan', child: Text('Cyan')),
                    DropdownMenuItem(value: 'black', child: Text('Black')),
                  ],
                  onChanged: _isProcessing
                      ? null
                      : (v) => setState(() => _wmTextColor = v ?? 'white'),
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
                              customFontPath: _effectiveCaptionFontPath,
                              bgOpacity: _captionBgOpacity,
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
