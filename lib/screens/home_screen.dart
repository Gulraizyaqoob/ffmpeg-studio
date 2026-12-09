import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;
import '../services/ffmpeg_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final List<String> _videoPaths = [];
  final List<TimelineLayer> _layers = []; // 10+ Dynamic Layers

  bool _isProcessing = false;
  bool _isDragging = false;
  bool _batchMode = true;
  double _progress = 0.0;
  int _selectedTab = 0; // 0: Edit, 1: Video, 2: Audio, 3: Convert, 4: Pro
  String? _outputFolder;
  String? _lastOutputPath;
  String? _previewPath;
  String _statusMessage = 'Ready. Drag & drop videos or click Add Videos to begin.';

  // Built-in Video Player
  late final Player _player = Player();
  late final VideoController _videoController = VideoController(_player);

  // Video Tool Settings
  final _startController = TextEditingController(text: '00:00:00');
  final _endController = TextEditingController(text: '00:00:10');
  final _cutStartController = TextEditingController(text: '00:00:05');
  final _cutEndController = TextEditingController(text: '00:00:10');
  final _splitController = TextEditingController(text: '60');
  final _frameTimeController = TextEditingController(text: '00:00:05');

  // Edit Tab Settings (Transitions, Text, Color)
  String _selectedTransition = 'dissolve';
  double _transitionDuration = 1.0;

  final _textController = TextEditingController(text: 'FFmpeg Studio');
  final _textStartController = TextEditingController(text: '0');
  final _textEndController = TextEditingController(text: '10');
  String _textPosition = 'bottom';
  String _textColor = 'white';
  double _textSize = 48;
  String _selectedFontName = 'Arial';
  String? _customFontPath;

  double _brightness = 0.0;
  double _contrast = 1.0;
  double _saturation = 1.0;

  // Other Tool Settings
  double _selectedSpeed = 2.0;
  int _selectedHeight = 720;
  String _selectedRotate = '90_cw';
  String _selectedAudioFormat = 'mp3';
  double _selectedVolume = 2.0;
  int _compressCrf = 28;
  String _targetFormat = 'mp4';

  // Watermark Settings (Image OR Text)
  bool _isTextWatermark = false;
  String? _watermarkPath;
  String _watermarkPosition = 'bottom_right';
  double _logoWidth = 150;
  final _wmTextController = TextEditingController(text: '© My Channel');
  double _wmTextSize = 36;
  double _wmOpacity = 0.6;
  String _wmTextColor = 'white';

  // Audio & Subtitle Files
  String? _replaceAudioPath;
  String? _srtPath;

  String get _activeFontPath =>
      _customFontPath ?? FFmpegService.windowsFonts[_selectedFontName] ?? r'C:\Windows\Fonts\arial.ttf';

  @override
  void dispose() {
    _player.dispose();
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

  String _formatDuration(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes.remainder(60))}:${two(d.inSeconds.remainder(60))}';
  }

  Future<void> _loadPreview(String path, {bool autoPlay = false}) async {
    if (!File(path).existsSync()) return;
    setState(() => _previewPath = path);
    await _player.open(Media(path), play: autoPlay);
  }

  Future<void> _pickVideos() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.video,
      allowMultiple: true,
    );
    if (result != null) {
      final newPaths = result.paths.whereType<String>().toList();
      if (newPaths.isEmpty) return;
      setState(() {
        _videoPaths.addAll(newPaths);
        _statusMessage = '${_videoPaths.length} video(s) loaded.';
      });
      if (_previewPath == null) {
        await _loadPreview(newPaths.first, autoPlay: false);
      }
    }
  }

  Future<void> _pickOutputFolder() async {
    final selectedDir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Select Output Folder',
    );
    if (selectedDir != null) {
      setState(() {
        _outputFolder = selectedDir;
        FFmpegService.customOutputDir = selectedDir;
        _statusMessage = 'Output folder set to: $selectedDir';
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

  Future<void> _pickSingleFile(FileType type, List<String>? exts, void Function(String) onPicked) async {
    final result = await FilePicker.platform.pickFiles(
      type: exts != null ? FileType.custom : type,
      allowedExtensions: exts,
      allowMultiple: false,
    );
    if (result != null && result.files.single.path != null) {
      setState(() => onPicked(result.files.single.path!));
    }
  }

  /// Blade / Split currently previewed video at current playhead position
  Future<void> _runBladeSplit() async {
    if (_previewPath == null) return;
    final pos = _player.state.position;
    if (pos.inSeconds <= 0) {
      setState(() => _statusMessage = 'Move the playhead forward before clicking Blade / Split.');
      return;
    }
    final splitTime = _formatDuration(pos);

    setState(() {
      _isProcessing = true;
      _progress = 0.0;
      _statusMessage = 'Blade splitting at $splitTime...';
    });

    try {
      final parts = await FFmpegService.bladeSplitAt(
        _previewPath!,
        splitTime,
        onProgress: (val) => setState(() => _progress = val),
      );
      setState(() {
        final idx = _videoPaths.indexOf(_previewPath!);
        if (idx != -1) {
          _videoPaths.removeAt(idx);
          _videoPaths.insertAll(idx, parts);
        } else {
          _videoPaths.addAll(parts);
        }
        _lastOutputPath = parts.first;
        _statusMessage = 'Split complete at $splitTime! Added 2 clips to timeline.';
      });
    } catch (e) {
      setState(() => _statusMessage = 'Error: $e');
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  /// Add Dynamic Layer Dialog (Supports 10+ Layers: Image, Text, Audio)
  Future<void> _showAddLayerDialog(String type) async {
    final startCtrl = TextEditingController(text: _player.state.position.inSeconds.toString());
    final endCtrl = TextEditingController(text: (_player.state.position.inSeconds + 5).toString());
    final textCtrl = TextEditingController(text: 'New Text Layer');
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
    }

    if (!mounted) return;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF151E32),
          title: Text('Add ${type.toUpperCase()} Layer (Layer ${_layers.length + 2})'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (type == 'text') ...[
                  TextField(
                    controller: textCtrl,
                    decoration: const InputDecoration(labelText: 'Layer Text'),
                  ),
                  const SizedBox(height: 10),
                ] else ...[
                  Text('File: ${p.basename(pickedFile!)}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF06B6D4))),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: startCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Start (sec)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (type != 'audio')
                      Expanded(
                        child: TextField(
                          controller: endCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'End (sec)'),
                        ),
                      ),
                  ],
                ),
                if (type != 'audio') ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: pos,
                    decoration: const InputDecoration(labelText: 'Position'),
                    items: const [
                      DropdownMenuItem(value: 'top_left', child: Text('Top Left')),
                      DropdownMenuItem(value: 'top', child: Text('Top Center')),
                      DropdownMenuItem(value: 'top_right', child: Text('Top Right')),
                      DropdownMenuItem(value: 'center', child: Text('Center')),
                      DropdownMenuItem(value: 'bottom_left', child: Text('Bottom Left')),
                      DropdownMenuItem(value: 'bottom', child: Text('Bottom Center')),
                      DropdownMenuItem(value: 'bottom_right', child: Text('Bottom Right')),
                    ],
                    onChanged: (v) => setDialogState(() => pos = v ?? 'center'),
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
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                setState(() {
                  _layers.add(TimelineLayer(
                    id: DateTime.now().millisecondsSinceEpoch.toString(),
                    type: type,
                    name: type == 'text' ? textCtrl.text : p.basename(pickedFile!),
                    content: type == 'text' ? textCtrl.text : pickedFile!,
                    startSec: double.tryParse(startCtrl.text) ?? 0,
                    endSec: double.tryParse(endCtrl.text) ?? 5,
                    position: pos,
                    size: size.round(),
                    color: _textColor,
                    fontPath: _activeFontPath,
                  ));
                  _statusMessage = 'Added $type layer. Total overlay layers: ${_layers.length}';
                });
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
    final baseVideo = _previewPath ?? (_videoPaths.isNotEmpty ? _videoPaths.first : null);
    if (baseVideo == null) return;

    setState(() {
      _isProcessing = true;
      _progress = 0.0;
      _statusMessage = 'Rendering multi-layer timeline (${_layers.length} layers)...';
    });

    try {
      final out = await FFmpegService.exportTimeline(
        baseVideo,
        _layers,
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
    Future<String> Function(String path, void Function(double) onProg) singleTask,
    String label,
  ) async {
    final targets = _batchMode ? _videoPaths : [_previewPath ?? _videoPaths.first];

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
        _statusMessage = 'Done! Saved ${outputs.length} file(s). Last output: ${p.basename(outputs.last)}';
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
          ? 'Applying $_selectedTransition transition to ${_videoPaths.length} videos...'
          : 'Merging ${_videoPaths.length} videos...';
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

  bool get _canPreviewLastOutput {
    if (_lastOutputPath == null || !File(_lastOutputPath!).existsSync()) return false;
    const playable = {'.mp4', '.mov', '.mkv', '.avi', '.webm', '.mp3', '.wav'};
    return playable.contains(p.extension(_lastOutputPath!).toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final hasVideos = _videoPaths.isNotEmpty;

    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: const Color(0xFF151E32),
            border: Border(bottom: BorderSide(color: Colors.white.withAlpha(18))),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF06B6D4), Color(0xFFA855F7)],
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.bolt, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('FFmpeg Studio',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, letterSpacing: 0.5)),
                  Text('Multi-Layer Video & Audio Editor',
                      style: TextStyle(fontSize: 11, color: Colors.white54)),
                ],
              ),
              const Spacer(),
              Tooltip(
                message: _outputFolder ?? 'Default: Same folder as input video',
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
                        onTap: _isProcessing ? null : _pickOutputFolder,
                        child: Row(
                          children: [
                            const Icon(Icons.folder_open_rounded,
                                size: 16, color: Color(0xFF06B6D4)),
                            const SizedBox(width: 6),
                            Text(
                              _outputFolder == null
                                  ? 'Output: Same Folder'
                                  : 'Output: ${p.basename(_outputFolder!)}',
                              style: const TextStyle(fontSize: 12, color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
                      if (_outputFolder != null) ...[
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: _isProcessing ? null : _clearOutputFolder,
                          child: const Icon(Icons.close_rounded,
                              size: 15, color: Colors.redAccent),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF0B1120),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withAlpha(20)),
                ),
                child: Row(
                  children: [
                    const Text('Batch Mode', style: TextStyle(fontSize: 12, color: Colors.white70)),
                    const SizedBox(width: 6),
                    Switch(
                      value: _batchMode,
                      activeColor: const Color(0xFF06B6D4),
                      onChanged: _isProcessing ? null : (v) => setState(() => _batchMode = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: _isProcessing ? null : _pickVideos,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add Videos'),
              ),
              if (hasVideos) ...[
                const SizedBox(width: 10),
                OutlinedButton(
                  onPressed: _isProcessing
                      ? null
                      : () async {
                          await _player.stop();
                          setState(() {
                            _videoPaths.clear();
                            _layers.clear();
                            _previewPath = null;
                            _statusMessage = 'Workspace cleared.';
                          });
                        },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: BorderSide(color: Colors.redAccent.withAlpha(100)),
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Clear'),
                ),
              ],
            ],
          ),
        ),
      ),
      body: Row(
        children: [
          // Left Panel: Video Preview Player + Dynamic Multi-Layer Timeline
          Expanded(
            flex: 5,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: DropTarget(
                onDragEntered: (_) => setState(() => _isDragging = true),
                onDragExited: (_) => setState(() => _isDragging = false),
                onDragDone: (details) async {
                  const validExts = {'.mp4', '.mov', '.mkv', '.avi', '.webm', '.flv', '.wmv'};
                  final dropped = details.files
                      .map((f) => f.path)
                      .where((path) => validExts.contains(p.extension(path).toLowerCase()))
                      .toList();
                  setState(() {
                    _isDragging = false;
                    _videoPaths.addAll(dropped);
                    _statusMessage = '${_videoPaths.length} video(s) ready.';
                  });
                  if (_previewPath == null && dropped.isNotEmpty) {
                    await _loadPreview(dropped.first, autoPlay: false);
                  }
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  decoration: BoxDecoration(
                    color: _isDragging
                        ? const Color(0xFF06B6D4).withAlpha(30)
                        : const Color(0xFF151E32),
                    borderRadius: BorderRadius.circular(16),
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
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0B1120),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: const Color(0xFF06B6D4).withAlpha(80)),
                                ),
                                child: const Icon(Icons.video_library_rounded,
                                    size: 44, color: Color(0xFF06B6D4)),
                              ),
                              const SizedBox(height: 16),
                              const Text('Drag & Drop Videos Here',
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 6),
                              const Text('Supports MP4, MKV, MOV, AVI, WEBM',
                                  style: TextStyle(fontSize: 12, color: Colors.white54)),
                            ],
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Preview Header
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0B1120),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(color: const Color(0xFF06B6D4).withAlpha(80)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.play_circle_outline_rounded,
                                            size: 15, color: Color(0xFF06B6D4)),
                                        const SizedBox(width: 6),
                                        Text(
                                          _previewPath == null
                                              ? 'No Preview Loaded'
                                              : 'Preview: ${p.basename(_previewPath!)}',
                                          style: const TextStyle(
                                              fontSize: 12, fontWeight: FontWeight.w500),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // Built-in Video Player
                            Expanded(
                              flex: 3,
                              child: Container(
                                margin: const EdgeInsets.symmetric(horizontal: 12),
                                decoration: BoxDecoration(
                                  color: Colors.black,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.white.withAlpha(20)),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Video(controller: _videoController),
                                ),
                              ),
                            ),

                            // Timeline Toolbar (Blade / Split + Add Layer + Export Timeline)
                            Container(
                              margin: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F172A),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.white.withAlpha(15)),
                              ),
                              child: Row(
                                children: [
                                  // Glowing Blade / Split Button
                                  InkWell(
                                    onTap: (_isProcessing || _previewPath == null)
                                        ? null
                                        : _runBladeSplit,
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(
                                          colors: [Color(0xFF06B6D4), Color(0xFFA855F7)],
                                        ),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Row(
                                        children: [
                                          Icon(Icons.content_cut_rounded, size: 15, color: Colors.white),
                                          SizedBox(width: 6),
                                          Text('Blade / Split',
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                  color: Colors.white)),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  // Add Dynamic Layer Menu (10+ Layers)
                                  PopupMenuButton<String>(
                                    enabled: !_isProcessing,
                                    onSelected: _showAddLayerDialog,
                                    color: const Color(0xFF151E32),
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                          value: 'text',
                                          child: Row(children: [
                                            Icon(Icons.title_rounded, size: 16, color: Color(0xFFA855F7)),
                                            SizedBox(width: 8),
                                            Text('Add Text Layer'),
                                          ])),
                                      PopupMenuItem(
                                          value: 'image',
                                          child: Row(children: [
                                            Icon(Icons.image_rounded, size: 16, color: Color(0xFF06B6D4)),
                                            SizedBox(width: 8),
                                            Text('Add Image / Logo Layer'),
                                          ])),
                                      PopupMenuItem(
                                          value: 'audio',
                                          child: Row(children: [
                                            Icon(Icons.audiotrack_rounded, size: 16, color: Colors.greenAccent),
                                            SizedBox(width: 8),
                                            Text('Add Audio Layer'),
                                          ])),
                                    ],
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF151E32),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: const Color(0xFF06B6D4).withAlpha(100)),
                                      ),
                                      child: const Row(
                                        children: [
                                          Icon(Icons.layers_rounded, size: 15, color: Color(0xFF06B6D4)),
                                          SizedBox(width: 5),
                                          Text('+ Add Layer',
                                              style: TextStyle(fontSize: 12, color: Colors.white)),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  if (_layers.isNotEmpty)
                                    ElevatedButton.icon(
                                      onPressed: _isProcessing ? null : _exportTimeline,
                                      icon: const Icon(Icons.movie_creation_rounded, size: 15),
                                      label: Text('Export (${_layers.length + 1} Layers)'),
                                      style: ElevatedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      ),
                                    ),
                                ],
                              ),
                            ),

                            // Multi-Layer Timeline Tracks (Scrollable for 10+ Layers)
                            Expanded(
                              flex: 2,
                              child: ListView(
                                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                                children: [
                                  // Dynamic Overlay Layers (Top to Bottom)
                                  ..._layers.asMap().entries.map((entry) {
                                    final idx = entry.key;
                                    final layer = entry.value;
                                    final color = layer.type == 'text'
                                        ? const Color(0xFFA855F7)
                                        : layer.type == 'image'
                                            ? const Color(0xFF06B6D4)
                                            : Colors.greenAccent;
                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 6),
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0F172A),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                            color: layer.isVisible
                                                ? color.withAlpha(110)
                                                : Colors.white.withAlpha(15)),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: color.withAlpha(35),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              'L${idx + 2} ${layer.type.toUpperCase()}',
                                              style: TextStyle(
                                                  fontSize: 10, fontWeight: FontWeight.bold, color: color),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              '${layer.name}  (${layer.startSec.toStringAsFixed(0)}s - ${layer.endSec.toStringAsFixed(0)}s)',
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: layer.isVisible ? Colors.white : Colors.white38,
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            visualDensity: VisualDensity.compact,
                                            icon: Icon(
                                              layer.isVisible
                                                  ? Icons.visibility_rounded
                                                  : Icons.visibility_off_rounded,
                                              size: 16,
                                              color: layer.isVisible ? Colors.white70 : Colors.white24,
                                            ),
                                            onPressed: () =>
                                                setState(() => layer.isVisible = !layer.isVisible),
                                          ),
                                          IconButton(
                                            visualDensity: VisualDensity.compact,
                                            icon: const Icon(Icons.delete_outline_rounded,
                                                size: 16, color: Colors.redAccent),
                                            onPressed: () => setState(() => _layers.removeAt(idx)),
                                          ),
                                        ],
                                      ),
                                    );
                                  }),

                                  // Base Video Track (Layer 1 - Horizontal Clips)
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0F172A),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: const Color(0xFF06B6D4).withAlpha(60)),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text('L1 VIDEO TRACK (Click clip to preview)',
                                            style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF06B6D4))),
                                        const SizedBox(height: 6),
                                        SizedBox(
                                          height: 52,
                                          child: ListView.separated(
                                            scrollDirection: Axis.horizontal,
                                            itemCount: _videoPaths.length,
                                            separatorBuilder: (_, __) => Center(
                                              child: Container(
                                                margin: const EdgeInsets.symmetric(horizontal: 4),
                                                padding: const EdgeInsets.symmetric(
                                                    horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFA855F7).withAlpha(45),
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: Text(_selectedTransition,
                                                    style: const TextStyle(
                                                        fontSize: 9, color: Colors.white70)),
                                              ),
                                            ),
                                            itemBuilder: (context, index) {
                                              final path = _videoPaths[index];
                                              final isSelected = _previewPath == path;
                                              return InkWell(
                                                onTap: () => _loadPreview(path, autoPlay: true),
                                                borderRadius: BorderRadius.circular(8),
                                                child: Container(
                                                  width: 170,
                                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                                  decoration: BoxDecoration(
                                                    color: isSelected
                                                        ? const Color(0xFF06B6D4).withAlpha(35)
                                                        : const Color(0xFF151E32),
                                                    borderRadius: BorderRadius.circular(8),
                                                    border: Border.all(
                                                      color: isSelected
                                                          ? const Color(0xFF06B6D4)
                                                          : Colors.white.withAlpha(20),
                                                    ),
                                                  ),
                                                  child: Row(
                                                    children: [
                                                      const Icon(Icons.play_arrow_rounded,
                                                          size: 18, color: Color(0xFF06B6D4)),
                                                      const SizedBox(width: 6),
                                                      Expanded(
                                                        child: Text(
                                                          p.basename(path),
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: const TextStyle(fontSize: 12),
                                                        ),
                                                      ),
                                                      InkWell(
                                                        onTap: () => setState(
                                                            () => _videoPaths.removeAt(index)),
                                                        child: const Icon(Icons.close_rounded,
                                                            size: 14, color: Colors.redAccent),
                                                      ),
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
                                ],
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),

          // Right Panel: 5 Category Tabs & Tool Cards
          Expanded(
            flex: 4,
            child: Container(
              margin: const EdgeInsets.fromLTRB(0, 16, 16, 16),
              decoration: BoxDecoration(
                color: const Color(0xFF151E32),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withAlpha(18)),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: [
                        _buildTabButton(0, Icons.auto_fix_high_rounded, 'Edit'),
                        const SizedBox(width: 4),
                        _buildTabButton(1, Icons.movie_filter_rounded, 'Video'),
                        const SizedBox(width: 4),
                        _buildTabButton(2, Icons.audiotrack_rounded, 'Audio'),
                        const SizedBox(width: 4),
                        _buildTabButton(3, Icons.transform_rounded, 'Convert'),
                        const SizedBox(width: 4),
                        _buildTabButton(4, Icons.auto_awesome_rounded, 'Pro'),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: Colors.white.withAlpha(18)),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: _buildSelectedTabContent(hasVideos),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF151E32),
          border: Border(top: BorderSide(color: Colors.white.withAlpha(18))),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_isProcessing) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  minHeight: 6,
                  value: _progress > 0 ? _progress : null,
                  backgroundColor: const Color(0xFF0B1120),
                  color: const Color(0xFF06B6D4),
                ),
              ),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Icon(
                  _isProcessing ? Icons.sync : Icons.info_outline_rounded,
                  size: 16,
                  color: const Color(0xFF06B6D4),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(_statusMessage,
                      style: const TextStyle(fontSize: 12.5, color: Colors.white70)),
                ),
                if (_isProcessing && _progress > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF06B6D4).withAlpha(35),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${(_progress * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF06B6D4)),
                    ),
                  ),
                if (!_isProcessing && _canPreviewLastOutput) ...[
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: () => _loadPreview(_lastOutputPath!, autoPlay: true),
                    icon: const Icon(Icons.play_arrow_rounded, size: 16),
                    label: const Text('Preview Output'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFA855F7),
                      side: BorderSide(color: const Color(0xFFA855F7).withAlpha(140)),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
                if (!_isProcessing && (_lastOutputPath != null || _outputFolder != null)) ...[
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: _openOutputFolder,
                    icon: const Icon(Icons.folder_open_rounded, size: 16),
                    label: const Text('Open Output Folder'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF06B6D4),
                      side: BorderSide(color: const Color(0xFF06B6D4).withAlpha(120)),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabButton(int index, IconData icon, String label) {
    final isSelected = _selectedTab == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedTab = index),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            gradient: isSelected
                ? const LinearGradient(colors: [Color(0xFF06B6D4), Color(0xFFA855F7)])
                : null,
            color: isSelected ? null : const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            children: [
              Icon(icon, size: 17, color: isSelected ? Colors.white : Colors.white54),
              const SizedBox(height: 3),
              Text(label,
                  style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      color: isSelected ? Colors.white : Colors.white60)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToolCard(String title, Widget child) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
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
                  fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF22D3EE))),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  /// Reusable Font Selector Widget (Built-in Windows Fonts + Custom .ttf/.otf)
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
                    }),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          onPressed: _isProcessing
              ? null
              : () => _pickSingleFile(FileType.custom, ['ttf', 'otf'], (p) => _customFontPath = p),
          icon: const Icon(Icons.font_download_rounded, size: 16),
          label: Text(_customFontPath == null ? 'Custom' : 'Loaded'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 10),
          ),
        ),
      ],
    );
  }

  Widget _buildSelectedTabContent(bool hasVideos) {
    switch (_selectedTab) {
      case 0:
        return _buildEditTab(hasVideos);
      case 1:
        return _buildVideoTab(hasVideos);
      case 2:
        return _buildAudioTab(hasVideos);
      case 3:
        return _buildConvertTab(hasVideos);
      default:
        return _buildProTab(hasVideos);
    }
  }

  // Tab 0: Edit (Transitions, Text Overlay with Font, Color Grading)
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
                decoration: const InputDecoration(labelText: 'Transition Style'),
                items: const [
                  DropdownMenuItem(value: 'dissolve', child: Text('Dissolve')),
                  DropdownMenuItem(value: 'fade', child: Text('Fade')),
                  DropdownMenuItem(value: 'wipeleft', child: Text('Wipe Left')),
                  DropdownMenuItem(value: 'wiperight', child: Text('Wipe Right')),
                  DropdownMenuItem(value: 'slideleft', child: Text('Slide Left')),
                  DropdownMenuItem(value: 'slideright', child: Text('Slide Right')),
                  DropdownMenuItem(value: 'smoothleft', child: Text('Smooth Left')),
                  DropdownMenuItem(value: 'circleopen', child: Text('Circle Open')),
                ],
                onChanged:
                    _isProcessing ? null : (v) => setState(() => _selectedTransition = v ?? 'dissolve'),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Duration:', style: TextStyle(fontSize: 12)),
                  Text('${_transitionDuration.toStringAsFixed(1)} sec',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF06B6D4))),
                ],
              ),
              Slider(
                value: _transitionDuration,
                min: 0.5,
                max: 3.0,
                divisions: 5,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing ? null : (v) => setState(() => _transitionDuration = v),
              ),
              ElevatedButton.icon(
                onPressed: (_isProcessing || _videoPaths.length < 2)
                    ? null
                    : () => _runMerge(withTransition: true),
                icon: const Icon(Icons.auto_awesome_motion_rounded),
                label: Text('Merge ${_videoPaths.length} Clips with Transition'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Add Text Overlay',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _textController,
                decoration: const InputDecoration(labelText: 'Text Content'),
              ),
              const SizedBox(height: 10),
              _buildFontSelector(),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _textPosition,
                      decoration: const InputDecoration(labelText: 'Position'),
                      items: const [
                        DropdownMenuItem(value: 'top', child: Text('Top')),
                        DropdownMenuItem(value: 'center', child: Text('Center')),
                        DropdownMenuItem(value: 'bottom', child: Text('Bottom')),
                      ],
                      onChanged:
                          _isProcessing ? null : (v) => setState(() => _textPosition = v ?? 'bottom'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _textColor,
                      decoration: const InputDecoration(labelText: 'Color'),
                      items: const [
                        DropdownMenuItem(value: 'white', child: Text('White')),
                        DropdownMenuItem(value: 'yellow', child: Text('Yellow')),
                        DropdownMenuItem(value: 'cyan', child: Text('Cyan')),
                        DropdownMenuItem(value: 'red', child: Text('Red')),
                        DropdownMenuItem(value: 'black', child: Text('Black')),
                      ],
                      onChanged:
                          _isProcessing ? null : (v) => setState(() => _textColor = v ?? 'white'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _textStartController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Start (sec)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _textEndController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'End (sec)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Font Size:', style: TextStyle(fontSize: 12)),
                  Text('${_textSize.round()} px',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF06B6D4))),
                ],
              ),
              Slider(
                value: _textSize,
                min: 20,
                max: 120,
                activeColor: const Color(0xFFA855F7),
                onChanged: _isProcessing ? null : (v) => setState(() => _textSize = v),
              ),
              ElevatedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.addTextOverlay(
                            path,
                            _textController.text,
                            fontPath: _activeFontPath,
                            fontSize: _textSize.round(),
                            fontColor: _textColor,
                            position: _textPosition,
                            startSec: double.tryParse(_textStartController.text) ?? 0,
                            endSec: double.tryParse(_textEndController.text) ?? 10,
                            onProgress: onProg,
                          ),
                          'Adding Text',
                        ),
                icon: const Icon(Icons.title_rounded),
                label: const Text('Apply Text Overlay'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Color Grading',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Brightness:', style: TextStyle(fontSize: 12)),
                  Text(_brightness.toStringAsFixed(2), style: const TextStyle(fontSize: 12)),
                ],
              ),
              Slider(
                value: _brightness,
                min: -0.5,
                max: 0.5,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing ? null : (v) => setState(() => _brightness = v),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Contrast:', style: TextStyle(fontSize: 12)),
                  Text(_contrast.toStringAsFixed(2), style: const TextStyle(fontSize: 12)),
                ],
              ),
              Slider(
                value: _contrast,
                min: 0.5,
                max: 2.0,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing ? null : (v) => setState(() => _contrast = v),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Saturation:', style: TextStyle(fontSize: 12)),
                  Text(_saturation.toStringAsFixed(2), style: const TextStyle(fontSize: 12)),
                ],
              ),
              Slider(
                value: _saturation,
                min: 0.0,
                max: 2.5,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing ? null : (v) => setState(() => _saturation = v),
              ),
              ElevatedButton.icon(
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
                icon: const Icon(Icons.tune_rounded),
                label: const Text('Apply Colors'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Tab 1: Video Tools
  Widget _buildVideoTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Merge Videos (Lossless)',
          ElevatedButton.icon(
            onPressed: (_isProcessing || _videoPaths.length < 2) ? null : () => _runMerge(),
            icon: const Icon(Icons.merge_type_rounded),
            label: Text('Merge All (${_videoPaths.length} Videos)'),
          ),
        ),
        _buildToolCard(
          'Trim / Cut Video',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _startController,
                      decoration: const InputDecoration(labelText: 'Start (00:00:00)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _endController,
                      decoration: const InputDecoration(labelText: 'End (00:00:10)'),
                    ),
                  ),
                ],
              ),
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
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _cutStartController,
                      decoration: const InputDecoration(labelText: 'Remove From'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _cutEndController,
                      decoration: const InputDecoration(labelText: 'Remove To'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.removeSection(
                              path, _cutStartController.text, _cutEndController.text,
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
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _splitController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Seconds per part'),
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
            ],
          ),
        ),
        _buildToolCard(
          'Change Speed',
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<double>(
                  value: _selectedSpeed,
                  items: const [
                    DropdownMenuItem(value: 0.5, child: Text('0.5x (Slow)')),
                    DropdownMenuItem(value: 1.25, child: Text('1.25x')),
                    DropdownMenuItem(value: 1.5, child: Text('1.5x')),
                    DropdownMenuItem(value: 2.0, child: Text('2.0x (Fast)')),
                  ],
                  onChanged: _isProcessing ? null : (v) => setState(() => _selectedSpeed = v ?? 2.0),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) =>
                              FFmpegService.changeSpeed(path, _selectedSpeed, onProgress: onProg),
                          'Changing Speed',
                        ),
                child: const Text('Apply'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Resize Resolution',
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  value: _selectedHeight,
                  items: const [
                    DropdownMenuItem(value: 1080, child: Text('1080p (Full HD)')),
                    DropdownMenuItem(value: 720, child: Text('720p (HD)')),
                    DropdownMenuItem(value: 480, child: Text('480p (SD)')),
                  ],
                  onChanged: _isProcessing ? null : (v) => setState(() => _selectedHeight = v ?? 720),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) =>
                              FFmpegService.resizeVideo(path, _selectedHeight, onProgress: onProg),
                          'Resizing',
                        ),
                child: const Text('Resize'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Rotate / Flip Video',
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _selectedRotate,
                  items: const [
                    DropdownMenuItem(value: '90_cw', child: Text('Rotate 90° Right')),
                    DropdownMenuItem(value: '90_ccw', child: Text('Rotate 90° Left')),
                    DropdownMenuItem(value: '180', child: Text('Rotate 180°')),
                    DropdownMenuItem(value: 'hflip', child: Text('Mirror (Horizontal)')),
                    DropdownMenuItem(value: 'vflip', child: Text('Flip (Vertical)')),
                  ],
                  onChanged: _isProcessing ? null : (v) => setState(() => _selectedRotate = v ?? '90_cw'),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.rotateFlipVideo(path, _selectedRotate,
                              onProgress: onProg),
                          'Rotating',
                        ),
                child: const Text('Apply'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Tab 2: Audio Tools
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
                      (path, onProg) => FFmpegService.removeAudio(path, onProgress: onProg),
                      'Removing Audio',
                    ),
            icon: const Icon(Icons.volume_off_rounded),
            label: const Text('Remove Audio (Lossless)'),
          ),
        ),
        _buildToolCard(
          'Extract Audio from Video',
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _selectedAudioFormat,
                  items: const [
                    DropdownMenuItem(value: 'mp3', child: Text('MP3 (High Quality)')),
                    DropdownMenuItem(value: 'wav', child: Text('WAV (Lossless)')),
                  ],
                  onChanged:
                      _isProcessing ? null : (v) => setState(() => _selectedAudioFormat = v ?? 'mp3'),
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
            ],
          ),
        ),
        _buildToolCard(
          'Replace / Add New Audio',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: _isProcessing
                    ? null
                    : () => _pickSingleFile(FileType.audio, null, (p) => _replaceAudioPath = p),
                icon: const Icon(Icons.music_note_rounded),
                label: Text(
                  _replaceAudioPath == null ? 'Select Audio File' : p.basename(_replaceAudioPath!),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos || _replaceAudioPath == null)
                    ? null
                    : () => _runTool(
                          (path, onProg) => FFmpegService.replaceAudio(path, _replaceAudioPath!,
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
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<double>(
                  value: _selectedVolume,
                  items: const [
                    DropdownMenuItem(value: 0.5, child: Text('50% (Quieter)')),
                    DropdownMenuItem(value: 1.5, child: Text('150% Boost')),
                    DropdownMenuItem(value: 2.0, child: Text('200% Boost')),
                    DropdownMenuItem(value: 3.0, child: Text('300% Max Boost')),
                  ],
                  onChanged: _isProcessing ? null : (v) => setState(() => _selectedVolume = v ?? 2.0),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) =>
                              FFmpegService.adjustVolume(path, _selectedVolume, onProgress: onProg),
                          'Adjusting Volume',
                        ),
                child: const Text('Apply'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Tab 3: Compress & Convert
  Widget _buildConvertTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Smart Compress (H.264)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Compression Level (CRF):', style: TextStyle(fontSize: 12)),
                  Text(
                      '$_compressCrf (${_compressCrf <= 23 ? "High Quality" : _compressCrf <= 28 ? "Balanced" : "Small Size"})',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF06B6D4))),
                ],
              ),
              Slider(
                value: _compressCrf.toDouble(),
                min: 18,
                max: 35,
                divisions: 17,
                activeColor: const Color(0xFF06B6D4),
                onChanged: _isProcessing ? null : (v) => setState(() => _compressCrf = v.round()),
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
          Row(
            children: [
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
                  onChanged: _isProcessing ? null : (v) => setState(() => _targetFormat = v ?? 'mp4'),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos)
                    ? null
                    : () => _runTool(
                          (path, onProg) =>
                              FFmpegService.convertFormat(path, _targetFormat, onProgress: onProg),
                          'Converting',
                        ),
                child: const Text('Convert'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Video to Animated GIF',
          ElevatedButton.icon(
            onPressed: (_isProcessing || !hasVideos)
                ? null
                : () => _runTool(
                      (path, onProg) => FFmpegService.videoToGif(path, onProgress: onProg),
                      'Creating GIF',
                    ),
            icon: const Icon(Icons.gif_box_rounded),
            label: const Text('Convert to GIF'),
          ),
        ),
      ],
    );
  }

  // Tab 4: Pro Tools (Image OR Text Watermark, SRT, Frame)
  Widget _buildProTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Watermark (Image Logo or Text)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('Image Logo')),
                      selected: !_isTextWatermark,
                      selectedColor: const Color(0xFF06B6D4),
                      onSelected: (_) => setState(() => _isTextWatermark = false),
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
                ],
              ),
              const SizedBox(height: 10),
              if (!_isTextWatermark) ...[
                OutlinedButton.icon(
                  onPressed: _isProcessing
                      ? null
                      : () => _pickSingleFile(FileType.image, null, (p) => _watermarkPath = p),
                  icon: const Icon(Icons.image_rounded),
                  label: Text(
                    _watermarkPath == null ? 'Select Logo (PNG/JPG)' : p.basename(_watermarkPath!),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Logo Size (Width):', style: TextStyle(fontSize: 12)),
                    Text('${_logoWidth.round()} px',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF06B6D4))),
                  ],
                ),
                Slider(
                  value: _logoWidth,
                  min: 40,
                  max: 500,
                  divisions: 46,
                  activeColor: const Color(0xFFA855F7),
                  onChanged: _isProcessing ? null : (v) => setState(() => _logoWidth = v),
                ),
              ] else ...[
                TextField(
                  controller: _wmTextController,
                  decoration: const InputDecoration(labelText: 'Watermark Text'),
                ),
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
                  onChanged:
                      _isProcessing ? null : (v) => setState(() => _wmTextColor = v ?? 'white'),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Font Size:', style: TextStyle(fontSize: 12)),
                    Text('${_wmTextSize.round()} px', style: const TextStyle(fontSize: 12)),
                  ],
                ),
                Slider(
                  value: _wmTextSize,
                  min: 18,
                  max: 100,
                  activeColor: const Color(0xFFA855F7),
                  onChanged: _isProcessing ? null : (v) => setState(() => _wmTextSize = v),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Opacity:', style: TextStyle(fontSize: 12)),
                    Text('${(_wmOpacity * 100).round()}%', style: const TextStyle(fontSize: 12)),
                  ],
                ),
                Slider(
                  value: _wmOpacity,
                  min: 0.1,
                  max: 1.0,
                  activeColor: const Color(0xFF06B6D4),
                  onChanged: _isProcessing ? null : (v) => setState(() => _wmOpacity = v),
                ),
              ],
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _watermarkPosition,
                      items: const [
                        DropdownMenuItem(value: 'top_left', child: Text('Top Left')),
                        DropdownMenuItem(value: 'top_right', child: Text('Top Right')),
                        DropdownMenuItem(value: 'bottom_left', child: Text('Bottom Left')),
                        DropdownMenuItem(value: 'bottom_right', child: Text('Bottom Right')),
                        DropdownMenuItem(value: 'center', child: Text('Center')),
                      ],
                      onChanged: _isProcessing
                          ? null
                          : (v) => setState(() => _watermarkPosition = v ?? 'bottom_right'),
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
                ],
              ),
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
                          (path, onProg) => FFmpegService.extractSubtitles(path, onProgress: onProg),
                          'Extracting SRT',
                        ),
                icon: const Icon(Icons.subtitles_rounded),
                label: const Text('Extract SRT from Video'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _isProcessing
                    ? null
                    : () => _pickSingleFile(FileType.custom, ['srt'], (p) => _srtPath = p),
                icon: const Icon(Icons.upload_file_rounded),
                label: Text(
                  _srtPath == null ? 'Select .SRT File to Burn' : p.basename(_srtPath!),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: (_isProcessing || !hasVideos || _srtPath == null)
                    ? null
                    : () => _runTool(
                          (path, onProg) =>
                              FFmpegService.burnSubtitles(path, _srtPath!, onProgress: onProg),
                          'Burning Subtitles',
                        ),
                child: const Text('Burn Subtitles onto Video'),
              ),
            ],
          ),
        ),
        _buildToolCard(
          'Extract Thumbnail / Frame (JPG)',
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _frameTimeController,
                  decoration: const InputDecoration(labelText: 'Time (00:00:05)'),
                ),
              ),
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
            ],
          ),
        ),
      ],
    );
  }
}
