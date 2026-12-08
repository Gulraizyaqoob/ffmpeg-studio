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
  bool _isProcessing = false;
  bool _isDragging = false;
  bool _batchMode = true;
  double _progress = 0.0;
  int _selectedTab = 0;
  String? _outputFolder;
  String? _lastOutputPath;
  String? _previewPath;
  String _statusMessage = 'Ready. Drag & drop videos or click Add Videos to begin.';

  // Built-in Video Player
  late final Player _player = Player();
  late final VideoController _videoController = VideoController(_player);

  // Tool Settings
  final _startController = TextEditingController(text: '00:00:00');
  final _endController = TextEditingController(text: '00:00:10');
  final _cutStartController = TextEditingController(text: '00:00:05');
  final _cutEndController = TextEditingController(text: '00:00:10');
  final _splitController = TextEditingController(text: '60');
  final _frameTimeController = TextEditingController(text: '00:00:05');

  double _selectedSpeed = 2.0;
  int _selectedHeight = 720;
  String _selectedRotate = '90_cw';
  String _selectedAudioFormat = 'mp3';
  double _selectedVolume = 2.0;
  int _compressCrf = 28;
  String _targetFormat = 'mp4';

  // Watermark Settings
  String? _watermarkPath;
  String _watermarkPosition = 'bottom_right';
  double _logoWidth = 150;

  // Audio & Subtitle Files
  String? _replaceAudioPath;
  String? _srtPath;

  @override
  void dispose() {
    _player.dispose();
    _startController.dispose();
    _endController.dispose();
    _cutStartController.dispose();
    _cutEndController.dispose();
    _splitController.dispose();
    _frameTimeController.dispose();
    super.dispose();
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
        _statusMessage = '${_videoPaths.length} video(s) loaded. Click any video to preview.';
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

  Future<void> _runTool(
    Future<String> Function(String path, void Function(double) onProg) singleTask,
    String label,
  ) async {
    final targets = _batchMode ? _videoPaths : [_videoPaths.first];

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

  Future<void> _runMerge() async {
    setState(() {
      _isProcessing = true;
      _progress = 0.0;
      _statusMessage = 'Merging ${_videoPaths.length} videos...';
    });
    try {
      final output = await FFmpegService.mergeVideos(
        _videoPaths,
        onProgress: (val) => setState(() => _progress = val),
      );
      setState(() {
        _lastOutputPath = output;
        _statusMessage = 'Merge complete! Saved: ${p.basename(output)}';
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
                  Text('Pro Video & Audio Toolkit',
                      style: TextStyle(fontSize: 11, color: Colors.white54)),
                ],
              ),
              const Spacer(),
              // Output Folder Selector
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
              // Batch Mode Toggle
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
                            _previewPath = null;
                            _statusMessage = 'All videos cleared.';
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
          // Left Panel: Built-in Video Preview Player + Added Videos List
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
                            // Video Preview Header Pill
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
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

                            // Built-in Video Player Window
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

                            // Added Videos List Header
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Added Videos (${_videoPaths.length})',
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white70),
                                  ),
                                  const Text(
                                    'Click to preview • Drag to reorder',
                                    style: TextStyle(fontSize: 11, color: Colors.white38),
                                  ),
                                ],
                              ),
                            ),

                            // Reorderable Video List
                            Expanded(
                              flex: 2,
                              child: ReorderableListView.builder(
                                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                                itemCount: _videoPaths.length,
                                onReorder: (oldIndex, newIndex) {
                                  setState(() {
                                    if (newIndex > oldIndex) newIndex -= 1;
                                    final item = _videoPaths.removeAt(oldIndex);
                                    _videoPaths.insert(newIndex, item);
                                  });
                                },
                                itemBuilder: (context, index) {
                                  final path = _videoPaths[index];
                                  final isPreviewing = _previewPath == path;
                                  return Container(
                                    key: ValueKey(path + index.toString()),
                                    margin: const EdgeInsets.only(bottom: 6),
                                    decoration: BoxDecoration(
                                      color: isPreviewing
                                          ? const Color(0xFF06B6D4).withAlpha(25)
                                          : const Color(0xFF0F172A),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: isPreviewing
                                            ? const Color(0xFF06B6D4)
                                            : Colors.white.withAlpha(15),
                                      ),
                                    ),
                                    child: ListTile(
                                      dense: true,
                                      onTap: () => _loadPreview(path, autoPlay: true),
                                      leading: CircleAvatar(
                                        radius: 14,
                                        backgroundColor: const Color(0xFF06B6D4).withAlpha(30),
                                        child: isPreviewing
                                            ? const Icon(Icons.play_arrow_rounded,
                                                size: 16, color: Color(0xFF06B6D4))
                                            : Text('${index + 1}',
                                                style: const TextStyle(
                                                    fontSize: 12,
                                                    color: Color(0xFF06B6D4),
                                                    fontWeight: FontWeight.bold)),
                                      ),
                                      title: Text(p.basename(path),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w600, fontSize: 13)),
                                      subtitle: Text(path,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 11, color: Colors.white54)),
                                      trailing: IconButton(
                                        icon: const Icon(Icons.close_rounded,
                                            color: Colors.redAccent, size: 18),
                                        onPressed: () =>
                                            setState(() => _videoPaths.removeAt(index)),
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
          ),

          // Right Panel: Category Tabs & Tool Cards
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
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        _buildTabButton(0, Icons.movie_filter_rounded, 'Video'),
                        const SizedBox(width: 6),
                        _buildTabButton(1, Icons.audiotrack_rounded, 'Audio'),
                        const SizedBox(width: 6),
                        _buildTabButton(2, Icons.transform_rounded, 'Convert'),
                        const SizedBox(width: 6),
                        _buildTabButton(3, Icons.auto_awesome_rounded, 'Pro'),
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
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            gradient: isSelected
                ? const LinearGradient(colors: [Color(0xFF06B6D4), Color(0xFFA855F7)])
                : null,
            color: isSelected ? null : const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            children: [
              Icon(icon, size: 18, color: isSelected ? Colors.white : Colors.white54),
              const SizedBox(height: 4),
              Text(label,
                  style: TextStyle(
                      fontSize: 11,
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

  Widget _buildSelectedTabContent(bool hasVideos) {
    switch (_selectedTab) {
      case 0:
        return _buildVideoTab(hasVideos);
      case 1:
        return _buildAudioTab(hasVideos);
      case 2:
        return _buildConvertTab(hasVideos);
      default:
        return _buildProTab(hasVideos);
    }
  }

  // Tab 1: Video Tools
  Widget _buildVideoTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Merge Videos (Lossless)',
          ElevatedButton.icon(
            onPressed: (_isProcessing || _videoPaths.length < 2) ? null : _runMerge,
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
                  Text('$_compressCrf (${_compressCrf <= 23 ? "High Quality" : _compressCrf <= 28 ? "Balanced" : "Small Size"})',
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

  // Tab 4: Pro Tools
  Widget _buildProTab(bool hasVideos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolCard(
          'Add Logo / Watermark (Custom Size)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
                    onPressed: (_isProcessing || !hasVideos || _watermarkPath == null)
                        ? null
                        : () => _runTool(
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
