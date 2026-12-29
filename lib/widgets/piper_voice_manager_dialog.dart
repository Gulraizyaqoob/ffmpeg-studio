import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../services/piper_tts_service.dart';

Future<void> showPiperVoiceManagerDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const PiperVoiceManagerDialog(),
  );
}

class PiperVoiceManagerDialog extends StatefulWidget {
  const PiperVoiceManagerDialog({super.key});

  @override
  State<PiperVoiceManagerDialog> createState() =>
      _PiperVoiceManagerDialogState();
}

class _PiperVoiceManagerDialogState extends State<PiperVoiceManagerDialog> {
  List<PiperVoice> _installed = const [];
  String? _runtimePath;
  String? _error;
  String _status = '';
  double _progress = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final values = await Future.wait([
        PiperTtsService.installedVoices(),
        PiperTtsService.findRuntime(),
      ]);
      if (!mounted) return;
      setState(() {
        _installed = values[0] as List<PiperVoice>;
        _runtimePath = values[1] as String?;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _runOperation(
    String label,
    Future<void> Function(
      void Function(String message, double progress) report,
    ) operation,
  ) async {
    setState(() {
      _busy = true;
      _error = null;
      _progress = 0;
      _status = label;
    });
    try {
      await operation((message, progress) {
        if (!mounted) return;
        setState(() {
          _status = message;
          _progress = progress.clamp(0.0, 1.0).toDouble();
        });
      });
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _installRuntime() => _runOperation(
        'Installing Piper runtime...',
        (report) => PiperTtsService.installRuntime(onProgress: report),
      );

  Future<void> _downloadVoice(PiperVoice voice) => _runOperation(
        'Downloading ${voice.name}...',
        (report) => PiperTtsService.downloadVoice(voice, onProgress: report),
      );

  Future<void> _locateRuntime() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Locate Piper Executable',
      type: FileType.custom,
      allowedExtensions: const ['exe'],
      allowMultiple: false,
    );
    final path = result?.files.single.path;
    if (path == null || !mounted) return;
    try {
      await PiperTtsService.setRuntimePath(path);
      await _refresh();
    } catch (error) {
      setState(() => _error = error.toString());
    }
  }

  Future<void> _importVoice() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import Piper ONNX Voice',
      type: FileType.custom,
      allowedExtensions: const ['onnx'],
      allowMultiple: false,
    );
    final path = result?.files.single.path;
    if (path == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _status = 'Importing ${p.basename(path)}...';
    });
    try {
      await PiperTtsService.importVoice(path);
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _cancel() {
    PiperTtsService.cancel();
    setState(() => _status = 'Cancelling Piper operation...');
  }

  @override
  Widget build(BuildContext context) {
    final installedIds = _installed.map((voice) => voice.id).toSet();
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.record_voice_over_rounded, color: Color(0xFF22D3EE)),
          SizedBox(width: 8),
          Text('Piper Offline Voice Manager'),
        ],
      ),
      content: SizedBox(
        width: 650,
        height: 570,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Runtime and voices are kept in ${PiperTtsService.supportDirectory}.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _busy ? null : _installRuntime,
                  icon: const Icon(Icons.download_rounded, size: 17),
                  label: const Text('Install / Download Piper Runtime'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _locateRuntime,
                  icon: const Icon(Icons.folder_open_rounded, size: 17),
                  label: const Text('Locate piper.exe'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _importVoice,
                  icon: const Icon(Icons.file_open_rounded, size: 17),
                  label: const Text('Import Local .onnx Voice'),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              _runtimePath == null
                  ? 'Runtime: not found'
                  : 'Runtime: ${p.basename(_runtimePath!)}',
              style: TextStyle(
                fontSize: 11,
                color: _runtimePath == null
                    ? Colors.orangeAccent
                    : Colors.lightGreenAccent,
              ),
            ),
            if (_busy) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(value: _progress > 0 ? _progress : null),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _status,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  TextButton(onPressed: _cancel, child: const Text('Cancel')),
                ],
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 5),
              Text(
                _error!,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 11,
                ),
              ),
            ],
            const Divider(height: 18),
            Text(
              'Popular voices • ONNX models download on demand',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 5),
            Expanded(
              child: ListView.separated(
                itemCount: PiperTtsService.catalog.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final voice = PiperTtsService.catalog[index];
                  final isInstalled = installedIds.contains(voice.id);
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${voice.name} • ${voice.language}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    subtitle: Text(
                      '${voice.id} • ${voice.quality} quality',
                      style: const TextStyle(fontSize: 10),
                    ),
                    trailing: isInstalled
                        ? const Icon(Icons.check_circle_rounded,
                            color: Colors.lightGreenAccent, size: 19)
                        : TextButton.icon(
                            onPressed:
                                _busy ? null : () => _downloadVoice(voice),
                            icon: const Icon(Icons.download_rounded, size: 15),
                            label: const Text('Download'),
                          ),
                  );
                },
              ),
            ),
            if (_installed.any((voice) => voice.quality == 'Custom')) ...[
              const Divider(height: 12),
              Text(
                'Imported: ${_installed.where((voice) => voice.quality == 'Custom').map((voice) => voice.id).join(', ')}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10, color: Colors.white70),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
