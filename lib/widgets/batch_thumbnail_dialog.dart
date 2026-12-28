import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/batch_thumbnail_service.dart';

class BatchThumbnailTarget {
  final String id;
  final String name;

  const BatchThumbnailTarget({required this.id, required this.name});
}

class BatchThumbnailDialog extends StatefulWidget {
  final List<BatchThumbnailTarget> targets;
  final Future<Uint8List> Function(
    String targetId,
    Map<String, String> values,
    int index,
  ) renderRow;

  const BatchThumbnailDialog({
    super.key,
    required this.targets,
    required this.renderRow,
  });

  @override
  State<BatchThumbnailDialog> createState() => _BatchThumbnailDialogState();
}

class _BatchThumbnailDialogState extends State<BatchThumbnailDialog> {
  final _inputController = TextEditingController(
    text: 'A fresh start\nMake it happen',
  );
  final _prefixController = TextEditingController();
  bool _csvMode = false;
  String? _targetId;
  String? _outputDirectory;
  BatchThumbnailCancellation? _cancellation;
  bool _exporting = false;
  int _completed = 0;
  int _total = 0;
  String _status = 'Each line becomes one PNG; CSV headers can be used as {{placeholders}}.';

  List<Map<String, String>> get _rows => BatchThumbnailService.parseInput(
        _inputController.text,
        csv: _csvMode,
      );

  @override
  void initState() {
    super.initState();
    _targetId = widget.targets.isEmpty ? null : widget.targets.first.id;
  }

  @override
  void dispose() {
    _cancellation?.cancel();
    _inputController.dispose();
    _prefixController.dispose();
    super.dispose();
  }

  Future<void> _chooseOutputDirectory() async {
    final directory = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Choose Batch Thumbnail Output Folder',
    );
    if (directory != null && mounted) {
      setState(() {
        _outputDirectory = directory;
        _status = 'Output folder: $directory';
      });
    }
  }

  Future<void> _importCsvFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Import Batch CSV',
        type: FileType.custom,
        allowedExtensions: const ['csv'],
        allowMultiple: false,
        withData: true,
      );
      if (result == null || result.files.isEmpty || !mounted) return;
      final file = result.files.single;
      String contents;
      if (file.path != null) {
        contents = await File(file.path!).readAsString();
      } else if (file.bytes != null) {
        contents = utf8.decode(file.bytes!, allowMalformed: true);
      } else {
        throw const FormatException('The selected CSV file could not be read.');
      }
      final count = BatchThumbnailService.parseInput(contents, csv: true).length;
      if (!mounted) return;
      setState(() {
        _csvMode = true;
        _inputController.text = contents;
        _status = 'Imported ${file.name} ($count row(s)).';
      });
    } catch (error) {
      if (mounted) setState(() => _status = 'CSV import failed: $error');
    }
  }

  Future<void> _startExport() async {
    final rows = _rows;
    if (rows.isEmpty) {
      setState(() => _status = _csvMode
          ? 'Add a CSV header row and at least one data row.'
          : 'Enter at least one line of text.');
      return;
    }
    if (_targetId == null) {
      setState(() => _status = 'Add a text layer to the canvas before batch export.');
      return;
    }
    var directory = _outputDirectory;
    if (directory == null) {
      directory = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'Choose Batch Thumbnail Output Folder',
      );
      if (directory == null || !mounted) return;
      setState(() => _outputDirectory = directory);
    }

    final cancellation = BatchThumbnailCancellation();
    setState(() {
      _cancellation = cancellation;
      _exporting = true;
      _completed = 0;
      _total = rows.length;
      _status = 'Rendering ${rows.length} PNG files...';
    });
    try {
      final result = await BatchThumbnailService.exportRows(
        rows: rows,
        outputDirectory: directory,
        filePrefix: _prefixController.text,
        cancellation: cancellation,
        renderRow: (values, index) => widget.renderRow(
          _targetId!,
          values,
          index,
        ),
        onProgress: (completed, total, path) {
          if (!mounted) return;
          setState(() {
            _completed = completed;
            _status = 'Saved ${completed.toString().padLeft(2, '0')}/$total: '
                '${path.split(Platform.pathSeparator).last}';
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _completed = result.exportedCount;
        _status = result.wasCancelled
            ? 'Cancelled after ${result.exportedCount} PNG file(s).'
            : 'Exported ${result.exportedCount} PNG file(s).';
      });
    } catch (error) {
      if (mounted) setState(() => _status = 'Batch export failed: $error');
    } finally {
      if (mounted) {
        setState(() {
          _exporting = false;
          _cancellation = null;
        });
      }
    }
  }

  Future<void> _openOutputFolder() async {
    final directory = _outputDirectory;
    if (directory == null) return;
    try {
      late final String executable;
      late final List<String> arguments;
      if (Platform.isWindows) {
        executable = 'explorer.exe';
        arguments = [directory];
      } else if (Platform.isMacOS) {
        executable = 'open';
        arguments = [directory];
      } else {
        executable = 'xdg-open';
        arguments = [directory];
      }
      final result = await Process.run(executable, arguments);
      if (result.exitCode != 0) {
        throw ProcessException(
          executable,
          arguments,
          'Could not open the selected output folder.',
          result.exitCode,
        );
      }
    } catch (error) {
      if (mounted) setState(() => _status = 'Could not open output folder: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return AlertDialog(
      backgroundColor: const Color(0xFF1E1F23),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFF32353D)),
      ),
      title: const Row(
        children: [
          Icon(Icons.view_carousel_rounded, color: Color(0xFF60A5FA), size: 20),
          SizedBox(width: 9),
          Text('Batch PNG Export',
              style: TextStyle(color: Color(0xFFE5E7EB), fontSize: 16)),
        ],
      ),
      content: SizedBox(
        width: 590,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _targetId,
                    isExpanded: true,
                    dropdownColor: const Color(0xFF25272C),
                    decoration: const InputDecoration(
                      labelText: 'Target text layer',
                      isDense: true,
                    ),
                    items: [
                      for (final target in widget.targets)
                        DropdownMenuItem(
                          value: target.id,
                          child: Text(target.name,
                              overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: _exporting
                        ? null
                        : (id) => setState(() => _targetId = id),
                  ),
                ),
                const SizedBox(width: 10),
                DropdownButton<bool>(
                  value: _csvMode,
                  dropdownColor: const Color(0xFF25272C),
                  items: const [
                    DropdownMenuItem(value: false, child: Text('Text lines')),
                    DropdownMenuItem(value: true, child: Text('CSV')),
                  ],
                  onChanged: _exporting
                      ? null
                      : (value) => setState(() {
                            _csvMode = value ?? false;
                            _inputController.text = _csvMode
                                ? 'title,subtitle\nA fresh start,Every day\nMake it happen,One step at a time'
                                : 'A fresh start\nMake it happen';
                          }),
                ),
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  onPressed: _exporting ? null : _importCsvFile,
                  icon: const Icon(Icons.upload_file_rounded, size: 14),
                  label: const Text('Import CSV'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _inputController,
              enabled: !_exporting,
              minLines: 5,
              maxLines: 9,
              style: const TextStyle(
                  color: Color(0xFFE5E7EB), fontSize: 12, height: 1.35),
              decoration: InputDecoration(
                labelText: _csvMode ? 'CSV data (first row = headers)' : 'Text values',
                helperText: _csvMode
                    ? 'Use {{title}}, \${subtitle}, or [[title]] in any text layer.'
                    : 'One design per line replaces the selected text layer.',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _prefixController,
                    enabled: !_exporting,
                    style: const TextStyle(
                        color: Color(0xFFE5E7EB), fontSize: 11),
                    decoration: const InputDecoration(
                      labelText: 'Filename prefix',
                      hintText: 'Optional',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _exporting ? null : _chooseOutputDirectory,
                  icon: const Icon(Icons.folder_open_rounded, size: 15),
                  label: Text(_outputDirectory == null ? 'Output folder' : 'Change'),
                ),
              ],
            ),
            if (_outputDirectory != null) ...[
              const SizedBox(height: 5),
              Text(_outputDirectory!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 10)),
            ],
            const SizedBox(height: 9),
            if (_exporting) ...[
              LinearProgressIndicator(
                value: _total == 0 ? null : _completed / _total,
                color: const Color(0xFF60A5FA),
                backgroundColor: const Color(0xFF32353D),
              ),
              const SizedBox(height: 6),
            ],
            Text(
              _exporting ? '$_completed / $_total  •  $_status' : '${rows.length} item(s)  •  $_status',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 10.5),
            ),
          ],
        ),
      ),
      actions: [
        if (_outputDirectory != null)
          TextButton.icon(
            onPressed: _exporting ? null : _openOutputFolder,
            icon: const Icon(Icons.open_in_new_rounded, size: 15),
            label: const Text('Open folder'),
          ),
        TextButton(
          onPressed: _exporting
              ? () => _cancellation?.cancel()
              : () => Navigator.pop(context),
          child: Text(_exporting ? 'Stop after current' : 'Close'),
        ),
        FilledButton.icon(
          onPressed: _exporting || widget.targets.isEmpty ? null : _startExport,
          icon: const Icon(Icons.download_rounded, size: 16),
          label: Text(_exporting ? 'Exporting…' : 'Export PNGs'),
        ),
      ],
    );
  }
}
