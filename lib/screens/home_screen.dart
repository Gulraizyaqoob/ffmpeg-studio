import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:desktop_drop/desktop_drop.dart';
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
  String _statusMessage = 'شروع کرنے کے لیے ویڈیوز یہاں Drag & Drop کریں یا اوپر سے شامل کریں';

  final _startController = TextEditingController(text: '00:00:00');
  final _endController = TextEditingController(text: '00:00:10');
  double _selectedSpeed = 2.0;
  String? _watermarkPath;
  String _watermarkPosition = 'bottom_right';

  Future<void> _pickVideos() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.video,
      allowMultiple: true,
    );
    if (result != null) {
      setState(() {
        _videoPaths.addAll(result.paths.whereType<String>());
        _statusMessage = '${_videoPaths.length} ویڈیوز تیار ہیں';
      });
    }
  }

  Future<void> _pickWatermark() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: false,
    );
    if (result != null && result.files.single.path != null) {
      setState(() {
        _watermarkPath = result.files.single.path;
      });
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
      _statusMessage = '$label شروع ہو رہا ہے...';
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
        _statusMessage =
            'مکمل! ${outputs.length} فائل(ز) محفوظ ہو گئیں۔ آخری فائل:\n${outputs.last}';
      });
    } catch (e) {
      setState(() => _statusMessage = 'خرابی: $e');
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  Future<void> _runMerge() async {
    setState(() {
      _isProcessing = true;
      _progress = 0.0;
      _statusMessage = '${_videoPaths.length} ویڈیوز کو جوڑا جا رہا ہے...';
    });
    try {
      final output = await FFmpegService.mergeVideos(
        _videoPaths,
        onProgress: (val) => setState(() => _progress = val),
      );
      setState(() => _statusMessage = 'مرج مکمل! فائل محفوظ:\n$output');
    } catch (e) {
      setState(() => _statusMessage = 'خرابی: $e');
    } finally {
      setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasVideos = _videoPaths.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('FFmpeg Studio'),
        actions: [
          ElevatedButton.icon(
            onPressed: _isProcessing ? null : _pickVideos,
            icon: const Icon(Icons.add),
            label: const Text('Add Videos'),
          ),
          const SizedBox(width: 12),
          if (hasVideos)
            TextButton(
              onPressed: _isProcessing
                  ? null
                  : () => setState(() => _videoPaths.clear()),
              child: const Text('Clear All'),
            ),
          const SizedBox(width: 16),
        ],
      ),
      body: Row(
        children: [
          // بائیں جانب: Drag & Drop اور ویڈیو لسٹ
          Expanded(
            flex: 2,
            child: DropTarget(
              onDragEntered: (_) => setState(() => _isDragging = true),
              onDragExited: (_) => setState(() => _isDragging = false),
              onDragDone: (details) {
                const validExts = {'.mp4', '.mov', '.mkv', '.avi', '.webm'};
                final droppedVideos = details.files
                    .map((f) => f.path)
                    .where((path) => validExts.contains(p.extension(path).toLowerCase()))
                    .toList();

                setState(() {
                  _isDragging = false;
                  _videoPaths.addAll(droppedVideos);
                  _statusMessage = '${_videoPaths.length} ویڈیوز تیار ہیں';
                });
              },
              child: Container(
                decoration: BoxDecoration(
                  color: _isDragging ? Colors.blue.withAlpha(38) : Colors.transparent,
                  border: _isDragging
                      ? Border.all(color: Colors.blueAccent, width: 2)
                      : null,
                ),
                child: !hasVideos
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.video_call_outlined, size: 48, color: Colors.grey),
                            SizedBox(height: 8),
                            Text('ویڈیوز یہاں Drag & Drop کریں یا اوپر سے شامل کریں'),
                          ],
                        ),
                      )
                    : ReorderableListView.builder(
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
                          return ListTile(
                            key: ValueKey(path + index.toString()),
                            leading: const Icon(Icons.video_file),
                            title: Text(p.basename(path)),
                            subtitle: Text(path, maxLines: 1, overflow: TextOverflow.ellipsis),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                              onPressed: () => setState(() => _videoPaths.removeAt(index)),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ),

          const VerticalDivider(width: 1),

          // دائیں جانب: ایکشن بٹنز
          Expanded(
            flex: 1,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Batch Mode (All Videos)',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: Text(_batchMode ? 'تمام ویڈیوز پر لاگو ہوگا' : 'صرف پہلی ویڈیو پر'),
                    value: _batchMode,
                    onChanged: _isProcessing ? null : (v) => setState(() => _batchMode = v),
                  ),
                  const Divider(),

                  ElevatedButton.icon(
                    onPressed: (_isProcessing || _videoPaths.length < 2) ? null : _runMerge,
                    icon: const Icon(Icons.merge_type),
                    label: const Text('Merge All Videos'),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    onPressed: (_isProcessing || !hasVideos)
                        ? null
                        : () => _runTool(
                              (path, onProg) => FFmpegService.removeAudio(path, onProgress: onProg),
                              'Removing Audio',
                            ),
                    icon: const Icon(Icons.volume_off),
                    label: const Text('Remove Audio'),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    onPressed: (_isProcessing || !hasVideos)
                        ? null
                        : () => _runTool(
                              (path, onProg) => FFmpegService.extractAudio(path, onProgress: onProg),
                              'Extracting MP3',
                            ),
                    icon: const Icon(Icons.audiotrack),
                    label: const Text('Extract Audio (MP3)'),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    onPressed: (_isProcessing || !hasVideos)
                        ? null
                        : () => _runTool(
                              (path, onProg) => FFmpegService.compressVideo(path, onProgress: onProg),
                              'Compressing',
                            ),
                    icon: const Icon(Icons.compress),
                    label: const Text('Smart Compress'),
                  ),

                  const Divider(height: 28),

                  const Text('Change Speed', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<double>(
                          value: _selectedSpeed,
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(horizontal: 10),
                          ),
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
                                    path,
                                    _selectedSpeed,
                                    onProgress: onProg,
                                  ),
                                  'Changing Speed',
                                ),
                        child: const Text('Apply'),
                      ),
                    ],
                  ),

                  const Divider(height: 28),

                  const Text('Add Watermark / Logo', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _isProcessing ? null : _pickWatermark,
                    icon: const Icon(Icons.image),
                    label: Text(
                      _watermarkPath == null
                          ? 'Select Logo (PNG/JPG)'
                          : p.basename(_watermarkPath!),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _watermarkPosition,
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(horizontal: 10),
                          ),
                          items: const [
                            DropdownMenuItem(value: 'top_left', child: Text('Top Left')),
                            DropdownMenuItem(value: 'top_right', child: Text('Top Right')),
                            DropdownMenuItem(value: 'bottom_left', child: Text('Bottom Left')),
                            DropdownMenuItem(value: 'bottom_right', child: Text('Bottom Right')),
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
                                    onProgress: onProg,
                                  ),
                                  'Adding Watermark',
                                ),
                        child: const Text('Apply'),
                      ),
                    ],
                  ),

                  const Divider(height: 28),

                  const Text('Trim Video', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _startController,
                          decoration: const InputDecoration(
                            labelText: 'Start',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _endController,
                          decoration: const InputDecoration(
                            labelText: 'End',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    onPressed: (_isProcessing || !hasVideos)
                        ? null
                        : () => _runTool(
                              (path, onProg) => FFmpegService.trimVideo(
                                path,
                                _startController.text,
                                _endController.text,
                                onProgress: onProg,
                              ),
                              'Trimming',
                            ),
                    icon: const Icon(Icons.content_cut),
                    label: const Text('Trim Video'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        color: Colors.black26,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_isProcessing) ...[
              LinearProgressIndicator(value: _progress > 0 ? _progress : null),
              const SizedBox(height: 6),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(_statusMessage, style: const TextStyle(fontSize: 13)),
                ),
                if (_isProcessing && _progress > 0)
                  Text(
                    '${(_progress * 100).toStringAsFixed(0)}%',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
