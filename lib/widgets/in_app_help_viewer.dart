import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

class _HelpSection {
  final String title;
  final String body;

  const _HelpSection(this.title, this.body);
}

class InAppHelpViewer extends StatefulWidget {
  const InAppHelpViewer({super.key});

  @override
  State<InAppHelpViewer> createState() => _InAppHelpViewerState();
}

class _InAppHelpViewerState extends State<InAppHelpViewer> {
  final TextEditingController _searchController = TextEditingController();

  static const List<_HelpSection> _sections = [
    _HelpSection('Getting Started',
        'Import media into Resources, drag clips onto the timeline, and use the preview controls to play, scrub, and compare edits. Save projects as .ffproj files.'),
    _HelpSection('Timeline Editing',
        'Arrange clips on V1 and overlays on V2+. Use the Razor tool to split clips, drag clip edges to trim, and enable snapping to align edits. Captions and markers have dedicated tracks. Save reusable intro, outro, watermark, and Lower Third setups with Project Templates. Auto-Dubbing adds translated voiceover and synced captions; run the Retention Auditor before export for pacing and readability suggestions.'),
    _HelpSection('Captions and Transcription',
        'Import SRT captions or run transcription from the AI tools. Caption tracks support styling, animation, and independent visibility.'),
    _HelpSection('AI and Pro Tools',
        'AI and Pro panels contain voiceover, noise removal, background cutout, optical flow, motion tracking, proxy, scene detection, and batch export tools. Multi-step and destructive Agent plans show an action checklist before execution. Configure provider keys in their settings panels when needed.'),
    _HelpSection('Keyframes and Motion',
        'Select a clip or layer, add keyframes in Properties, then adjust transform and opacity values. The graph editor exposes easing presets and custom Bézier curves.'),
    _HelpSection('Adjustment Layers',
        'Add an Adjustment Layer from the timeline Layer menu. Place and trim it above video tracks, then adjust shared color and image effects in Properties. Chroma Key supports spill suppression and soft edge feathering.'),
    _HelpSection('Auto Documentary',
        'Open the AI tab and use Auto Documentary from URL to extract captions, rewrite narration, generate voiceover, find stock media, and populate the timeline.'),
    _HelpSection('Export',
        'Use Export to choose resolution, aspect ratio, and fit behavior. Queue exports for batch delivery. Auto Documentary workspaces can be cleaned after a successful export.'),
    _HelpSection('Image Studio',
        'Open Image Studio from the toolbar to edit layered image documents, import multi-page PDFs, and export image, PDF, or PSD documents. Smart Snap aligns dragged layers to canvas edges, safe margins, and other visible layers. Batch PNG Export fills text layers from lines or CSV; Mockup Studio previews device frames, YouTube cards, and perspective-tilted artwork.'),
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  File? _findGuidePdf() {
    final cwd = Directory.current.path;
    for (final candidate in [
      p.join(cwd, 'docs', 'FFmpeg_Studio_Pro_User_Guide.pdf'),
      p.join(cwd, 'assets', 'FFmpeg_Studio_Pro_User_Guide.pdf'),
      p.join(cwd, 'FFmpeg_Studio_Pro_User_Guide.pdf'),
    ]) {
      final file = File(candidate);
      if (file.existsSync()) return file;
    }
    return null;
  }

  Future<void> _openGuidePdf(File guide) async {
    try {
      if (Platform.isWindows) {
        await Process.run('cmd', ['/c', 'start', '', guide.path]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [guide.path]);
      } else {
        await Process.run('xdg-open', [guide.path]);
      }
    } on ProcessException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open PDF guide: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.toLowerCase().trim();
    final matches = _sections
        .where((section) =>
            query.isEmpty ||
            section.title.toLowerCase().contains(query) ||
            section.body.toLowerCase().contains(query))
        .toList();
    final guide = _findGuidePdf();
    return Dialog(
      backgroundColor: const Color(0xFF111827),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.white.withAlpha(24)),
      ),
      child: SizedBox(
        width: 720,
        height: 620,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  const Icon(Icons.help_outline_rounded,
                      color: Color(0xFF22D3EE)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('FFmpeg Studio Help',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold)),
                  ),
                  if (guide != null)
                    TextButton.icon(
                      onPressed: () => _openGuidePdf(guide),
                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                      label: const Text('Open PDF'),
                    ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded,
                        color: Colors.white60, size: 18),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                controller: _searchController,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(color: Colors.white, fontSize: 12),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: const Color(0xFF0B1220),
                  prefixIcon: const Icon(Icons.search_rounded, size: 17),
                  hintText: 'Search the help guide',
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(7)),
                ),
              ),
            ),
            Expanded(
              child: matches.isEmpty
                  ? const Center(
                      child: Text('No matching help topics.',
                          style: TextStyle(color: Colors.white54)),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                      children: [
                        for (final section in matches)
                          Card(
                            color: const Color(0xFF172033),
                            child: ExpansionTile(
                              initiallyExpanded: query.isNotEmpty,
                              iconColor: const Color(0xFF22D3EE),
                              collapsedIconColor: Colors.white54,
                              title: Text(section.title,
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600)),
                              childrenPadding:
                                  const EdgeInsets.fromLTRB(16, 0, 16, 14),
                              children: [
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(section.body,
                                      style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 11,
                                          height: 1.5)),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
            if (guide == null)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                    'The searchable quick guide is available. The bundled PDF was not found on this machine.',
                    style: TextStyle(color: Colors.white38, fontSize: 10)),
              ),
          ],
        ),
      ),
    );
  }
}
