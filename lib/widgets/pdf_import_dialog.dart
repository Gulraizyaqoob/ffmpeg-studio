import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../services/windows_pdf_service.dart';
import 'color_picker_dialog.dart';

/// User configuration returned by [PdfImportDialog] when opening a PDF for editing.
class PdfImportConfig {
  final String pdfPath;
  final int totalPages;
  final List<int> selectedZeroBasedPages;
  final int dpi;

  const PdfImportConfig({
    required this.pdfPath,
    required this.totalPages,
    required this.selectedZeroBasedPages,
    required this.dpi,
  });
}

/// Clean, fast "Import PDF" dialog supporting 1–100+ page documents:
/// - Displays exact page count and lazy-loaded page thumbnails (6 per batch)
/// - Resolution selector: 150 DPI (Fast), 200 DPI (Balanced, Default), 300 DPI (Print Quality)
/// - Page selection: All Pages, Single Page, or Custom Range (e.g. `1-5, 8`)
class PdfImportDialog extends StatefulWidget {
  final String pdfPath;

  const PdfImportDialog({
    super.key,
    required this.pdfPath,
  });

  @override
  State<PdfImportDialog> createState() => _PdfImportDialogState();
}

class _PdfImportDialogState extends State<PdfImportDialog> {
  PdfDocumentProbe? _probe;
  String? _probeError;
  bool _isProbing = true;

  int _dpi = 200; // Default: 200 DPI (Balanced)
  String _selectionMode = 'all'; // 'all' | 'single' | 'range'
  int _singlePageIdx = 0; // 0-based
  final TextEditingController _rangeCtrl = TextEditingController(text: '1-5');

  // Lazy thumbnail cache (0-based index -> local PNG path)
  Directory? _thumbCacheDir;
  final Map<int, String> _thumbPaths = {};
  int _loadedThumbUpTo = 0;
  bool _isLoadingThumbs = false;
  static const int _thumbBatchSize = 6;

  @override
  void initState() {
    super.initState();
    _probeDocument();
  }

  Future<void> _probeDocument() async {
    try {
      final probe = await WindowsPdfService.probePdf(widget.pdfPath);
      if (!mounted) return;
      _thumbCacheDir = await Directory(
        p.join(
          Directory.systemTemp.path,
          'fsp_pdf_thumbs_${DateTime.now().microsecondsSinceEpoch}',
        ),
      ).create(recursive: true);

      setState(() {
        _probe = probe;
        _isProbing = false;
        _rangeCtrl.text =
            probe.pageCount >= 5 ? '1-5' : '1-${probe.pageCount}';
      });
      await _loadNextThumbnailBatch();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _probeError = e.toString().replaceFirst('Exception: ', '');
        _isProbing = false;
      });
    }
  }

  Future<void> _loadNextThumbnailBatch() async {
    final probe = _probe;
    final cacheDir = _thumbCacheDir;
    if (probe == null ||
        cacheDir == null ||
        _isLoadingThumbs ||
        _loadedThumbUpTo >= probe.pageCount) {
      return;
    }

    setState(() => _isLoadingThumbs = true);
    try {
      final end = math.min(probe.pageCount, _loadedThumbUpTo + _thumbBatchSize);
      final batch = <int>[
        for (int i = _loadedThumbUpTo; i < end; i++) i,
      ];
      final rendered = await WindowsPdfService.renderThumbnailBatch(
        pdfPath: widget.pdfPath,
        zeroBasedPages: batch,
        thumbDpi: 44,
        cacheDir: cacheDir.path,
      );
      if (!mounted) return;
      setState(() {
        _thumbPaths.addAll(rendered);
        _loadedThumbUpTo = end;
        _isLoadingThumbs = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingThumbs = false);
    }
  }

  List<int> _resolveSelectedPages() {
    final probe = _probe;
    if (probe == null || probe.pageCount <= 0) return const [];
    if (_selectionMode == 'all') {
      return [for (int i = 0; i < probe.pageCount; i++) i];
    }
    if (_selectionMode == 'single') {
      final safe = _singlePageIdx.clamp(0, probe.pageCount - 1).toInt();
      return [safe];
    }
    return WindowsPdfService.parsePageRange(_rangeCtrl.text, probe.pageCount);
  }

  @override
  void dispose() {
    _rangeCtrl.dispose();
    final cacheDir = _thumbCacheDir;
    if (cacheDir != null) {
      try {
        if (cacheDir.existsSync()) cacheDir.deleteSync(recursive: true);
      } catch (_) {}
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final probe = _probe;
    final selectedPages = _resolveSelectedPages();
    final selectedSet = selectedPages.toSet();

    return Dialog(
      backgroundColor: th.bgPanel,
      insetPadding: const EdgeInsets.all(20),
      child: SizedBox(
        width: 780,
        height: 580,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  const Icon(
                    Icons.picture_as_pdf_rounded,
                    size: 20,
                    color: Color(0xFFF87171),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Import PDF Document',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          probe != null
                              ? '${probe.fileName}  •  ${probe.pageCount} ${probe.pageCount == 1 ? "Page" : "Pages"}'
                              : p.basename(widget.pdfPath),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: Colors.white60,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context, null),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              if (_isProbing)
                const Expanded(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text(
                          'Inspecting PDF pages via native Windows PDF engine...',
                          style: TextStyle(fontSize: 11.5, color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                )
              else if (_probeError != null)
                Expanded(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF7F1D1D).withAlpha(80),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.redAccent),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            size: 28,
                            color: Colors.redAccent,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _probeError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (probe != null) ...[
                // Controls Row: DPI + Page Selection Mode
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: DropdownButtonFormField<int>(
                              value: _dpi,
                              isDense: true,
                              dropdownColor: const Color(0xFF0F172A),
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Colors.white,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Render Resolution (Pure White BG)',
                                isDense: true,
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 150,
                                  child: Text('150 DPI (Fast)'),
                                ),
                                DropdownMenuItem(
                                  value: 200,
                                  child: Text('200 DPI (Balanced, Default)'),
                                ),
                                DropdownMenuItem(
                                  value: 300,
                                  child: Text('300 DPI (Print Quality)'),
                                ),
                              ],
                              onChanged: (v) =>
                                  setState(() => _dpi = v ?? 200),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 3,
                            child: SegmentedButton<String>(
                              style: ButtonStyle(
                                visualDensity: VisualDensity.compact,
                                textStyle: WidgetStateProperty.all(
                                  const TextStyle(fontSize: 10.8),
                                ),
                              ),
                              segments: [
                                ButtonSegment(
                                  value: 'all',
                                  label: Text('All (${probe.pageCount})'),
                                ),
                                const ButtonSegment(
                                  value: 'single',
                                  label: Text('Single Page'),
                                ),
                                const ButtonSegment(
                                  value: 'range',
                                  label: Text('Custom Range'),
                                ),
                              ],
                              selected: {_selectionMode},
                              onSelectionChanged: (s) =>
                                  setState(() => _selectionMode = s.first),
                            ),
                          ),
                        ],
                      ),
                      if (_selectionMode == 'range') ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _rangeCtrl,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Colors.white,
                                ),
                                decoration: InputDecoration(
                                  isDense: true,
                                  labelText:
                                      'Page Range (1..${probe.pageCount}, e.g. 1-5, 8)',
                                  hintText: '1-5, 8',
                                ),
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              '${selectedPages.length} selected',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: selectedPages.isNotEmpty
                                    ? const Color(0xFF4ADE80)
                                    : Colors.redAccent,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (_selectionMode == 'single') ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            const Text(
                              'Selected Page:',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.white70,
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 140,
                              child: DropdownButtonFormField<int>(
                                value: _singlePageIdx
                                    .clamp(0, probe.pageCount - 1)
                                    .toInt(),
                                isDense: true,
                                dropdownColor: const Color(0xFF0F172A),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Colors.white,
                                ),
                                items: [
                                  for (int i = 0; i < probe.pageCount; i++)
                                    DropdownMenuItem(
                                      value: i,
                                      child: Text('Page ${i + 1}'),
                                    ),
                                ],
                                onChanged: (v) => setState(
                                  () => _singlePageIdx = v ?? 0,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Tip: Click any page thumbnail below to select it.',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: Colors.white54,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // Lazy Thumbnail Preview Grid
                Row(
                  children: [
                    Text(
                      'Page Previews (${_thumbPaths.length} / ${probe.pageCount} loaded)',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.white70,
                      ),
                    ),
                    const Spacer(),
                    if (_loadedThumbUpTo < probe.pageCount)
                      TextButton.icon(
                        onPressed:
                            _isLoadingThumbs ? null : _loadNextThumbnailBatch,
                        icon: _isLoadingThumbs
                            ? const SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.expand_more_rounded, size: 15),
                        label: Text(
                          _isLoadingThumbs
                              ? 'Loading previews...'
                              : 'Load Next ${math.min(_thumbBatchSize, probe.pageCount - _loadedThumbUpTo)} Previews',
                          style: const TextStyle(fontSize: 10.5),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF060913),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 4,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                        childAspectRatio: 0.72,
                      ),
                      itemCount: probe.pageCount,
                      itemBuilder: (_, idx) {
                        final thumbPath = _thumbPaths[idx];
                        final isSel = selectedSet.contains(idx);
                        final dim = idx < probe.pages.length
                            ? probe.pages[idx]
                            : null;
                        final dimLabel = dim != null
                            ? '${dim.pixelWidthAtDpi(_dpi)}×${dim.pixelHeightAtDpi(_dpi)}'
                            : '';

                        return InkWell(
                          onTap: () {
                            setState(() {
                              _selectionMode = 'single';
                              _singlePageIdx = idx;
                            });
                          },
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: isSel
                                  ? const Color(0xFF06B6D4).withAlpha(32)
                                  : const Color(0xFF0F172A),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: isSel
                                    ? const Color(0xFF22D3EE)
                                    : Colors.white12,
                                width: isSel ? 1.6 : 1.0,
                              ),
                            ),
                            child: Column(
                              children: [
                                Expanded(
                                  child: Container(
                                    width: double.infinity,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    alignment: Alignment.center,
                                    child: thumbPath != null &&
                                            File(thumbPath).existsSync()
                                        ? Image.file(
                                            File(thumbPath),
                                            fit: BoxFit.contain,
                                            filterQuality: FilterQuality.medium,
                                          )
                                        : Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              const Icon(
                                                Icons.description_outlined,
                                                size: 22,
                                                color: Colors.black38,
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                'Page ${idx + 1}',
                                                style: const TextStyle(
                                                  fontSize: 9.5,
                                                  color: Colors.black54,
                                                ),
                                              ),
                                            ],
                                          ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Text(
                                      'Page ${idx + 1}',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: isSel
                                            ? const Color(0xFF67E8F9)
                                            : Colors.white,
                                      ),
                                    ),
                                    const Spacer(),
                                    if (isSel)
                                      const Icon(
                                        Icons.check_circle_rounded,
                                        size: 12,
                                        color: Color(0xFF22D3EE),
                                      ),
                                  ],
                                ),
                                if (dimLabel.isNotEmpty)
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      dimLabel,
                                      style: const TextStyle(
                                        fontSize: 8.5,
                                        color: Colors.white54,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 10),
              // Footer Actions
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, null),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: (probe == null || selectedPages.isEmpty)
                        ? null
                        : () {
                            Navigator.pop(
                              context,
                              PdfImportConfig(
                                pdfPath: widget.pdfPath,
                                totalPages: probe.pageCount,
                                selectedZeroBasedPages: selectedPages,
                                dpi: _dpi,
                              ),
                            );
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF06B6D4),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                    ),
                    icon: const Icon(Icons.file_open_rounded, size: 16),
                    label: Text(
                      selectedPages.length <= 1
                          ? 'Import 1 Page ($_dpi DPI)'
                          : 'Import ${selectedPages.length} Pages ($_dpi DPI)',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
