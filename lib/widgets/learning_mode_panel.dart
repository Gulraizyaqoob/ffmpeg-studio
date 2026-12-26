import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../services/rule_book_service.dart';
import '../services/style_trainer_service.dart';
import 'color_picker_dialog.dart';

/// Modular "Train Style (Learning Mode)" UI panel for the AI Tab.
/// Strictly separates `Learning Materials` (curated tutorials + best/poor uploads)
/// from any per-project Reference Video and compiles a one-time EditingRuleBook JSON.
class LearningModePanel extends StatefulWidget {
  final bool isProcessing;
  final String whisperModel;
  final String whisperLanguage;
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final VoidCallback? onRuleBookTrained;

  const LearningModePanel({
    super.key,
    required this.isProcessing,
    required this.whisperModel,
    required this.whisperLanguage,
    required this.onStatusUpdate,
    this.onRuleBookTrained,
  });

  @override
  State<LearningModePanel> createState() => _LearningModePanelState();
}

class _LearningModePanelState extends State<LearningModePanel> {
  final List<TextEditingController> _urlControllers = [
    TextEditingController(),
    TextEditingController(),
  ];
  final TextEditingController _profileNameController =
      TextEditingController(text: 'Trained Channel Style');

  final List<String> _bestVideoPaths = [];
  final List<String> _poorVideoPaths = [];

  bool _updateActiveRuleBook = false;
  StyleTrainingResult? _lastResult;

  @override
  void dispose() {
    for (final c in _urlControllers) {
      c.dispose();
    }
    _profileNameController.dispose();
    super.dispose();
  }

  void _addUrlField() {
    if (_urlControllers.length >= 5) return;
    setState(() => _urlControllers.add(TextEditingController()));
  }

  void _removeUrlField(int index) {
    if (_urlControllers.length <= 2) {
      _urlControllers[index].clear();
      setState(() {});
      return;
    }
    final ctrl = _urlControllers.removeAt(index);
    ctrl.dispose();
    setState(() {});
  }

  Future<void> _pickVideos({required bool isBest}) async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.video,
      allowMultiple: true,
      dialogTitle: isBest
          ? 'Select Best Performing Videos (Winning Style)'
          : 'Select Poor Performing Videos (Mistakes to Avoid)',
    );
    if (res == null || !mounted) return;
    final target = isBest ? _bestVideoPaths : _poorVideoPaths;
    setState(() {
      for (final f in res.files) {
        final path = f.path;
        if (path != null && path.isNotEmpty && !target.contains(path)) {
          target.add(path);
        }
      }
    });
  }

  Future<void> _runOneTimeTraining() async {
    if (widget.isProcessing) return;
    final urls = [
      for (final c in _urlControllers)
        if (c.text.trim().isNotEmpty) c.text.trim(),
    ];
    final activeBook = RuleBookService.getActiveRuleBook();
    final targetName = _updateActiveRuleBook
        ? activeBook.profileName
        : (_profileNameController.text.trim().isEmpty
            ? 'Trained Channel Style'
            : _profileNameController.text.trim());

    widget.onStatusUpdate(
      true,
      'Starting One-Time Style Training (Learning Mode)...',
      0.04,
    );
    try {
      final result = await StyleTrainerService.trainRuleBookFromMaterials(
        StyleTrainingMaterials(
          youtubeTutorialUrls: urls,
          bestPerformingVideoPaths: List<String>.from(_bestVideoPaths),
          poorPerformingVideoPaths: List<String>.from(_poorVideoPaths),
          targetProfileName: targetName,
          updateExistingRuleBookId:
              _updateActiveRuleBook ? activeBook.id : null,
          whisperModel: widget.whisperModel,
          whisperLanguage: widget.whisperLanguage,
        ),
        onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
      );
      if (!mounted) return;
      setState(() => _lastResult = result);
      widget.onRuleBookTrained?.call();
      widget.onStatusUpdate(
        false,
        'Compiled Rule Book "${result.compiledRuleBook.profileName}" (${result.compiledRuleBook.customRules.length} rules, ${result.llmBackendUsed})!',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Style Training: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  Widget _fileChipList({
    required List<String> paths,
    required Color accent,
    required bool busy,
  }) {
    if (paths.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (int i = 0; i < paths.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: accent.withValues(alpha: 0.45)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 145),
                    child: Text(
                      p.basename(paths[i]),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 9.5, color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: busy ? null : () => setState(() => paths.removeAt(i)),
                    child: const Icon(
                      Icons.close_rounded,
                      size: 12,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final busy = widget.isProcessing;
    final activeBook = RuleBookService.getActiveRuleBook();
    final filledUrls =
        _urlControllers.where((c) => c.text.trim().isNotEmpty).length;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: th.bgSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
        ),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          tilePadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          leading: const Icon(
            Icons.school_rounded,
            size: 16,
            color: Color(0xFFFBBF24),
          ),
          title: Row(
            children: [
              const Expanded(
                child: Text(
                  'Train Style (Learning Mode)',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.20),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'ONE-TIME',
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFFCD34D),
                  ),
                ),
              ),
            ],
          ),
          children: [
            // Separation note + subtle single-style warning
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: const Color(0xFF451A03).withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
                ),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.lightbulb_outline_rounded,
                    size: 14,
                    color: Color(0xFFFBBF24),
                  ),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Add focused tutorials of one editing style only; mixing random styles will confuse the AI.',
                      style: TextStyle(
                        fontSize: 10,
                        color: Color(0xFFFDE68A),
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Learning Materials (Separate from Reference Video — compiles once into Rule Book JSON)',
              style: TextStyle(fontSize: 9.5, color: Colors.white60),
            ),
            const SizedBox(height: 7),

            // (a) 2 to 5 Curated YouTube Editing Tutorial URLs
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'A. Curated YouTube Tutorials (2–5 URLs via yt-dlp)',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF67E8F9),
                    ),
                  ),
                ),
                Text(
                  '$filledUrls/5',
                  style: const TextStyle(fontSize: 10, color: Colors.white60),
                ),
                if (_urlControllers.length < 5) ...[
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: busy ? null : _addUrlField,
                    child: const Icon(
                      Icons.add_circle_outline_rounded,
                      size: 16,
                      color: Color(0xFF22D3EE),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 4),
            for (int i = 0; i < _urlControllers.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _urlControllers[i],
                        enabled: !busy,
                        style: const TextStyle(fontSize: 10.5, color: Colors.white),
                        decoration: InputDecoration(
                          hintText: 'https://youtube.com/watch?v=... (Tutorial #${i + 1})',
                          hintStyle: const TextStyle(
                            fontSize: 10,
                            color: Colors.white38,
                          ),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 7,
                          ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Clear / Remove URL',
                      onPressed: busy ? null : () => _removeUrlField(i),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 14,
                        color: Colors.white54,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 24,
                        minHeight: 24,
                      ),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 6),
            // (b) Local "Best Performing" Videos
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : () => _pickVideos(isBest: true),
                    icon: const Icon(
                      Icons.thumb_up_alt_rounded,
                      size: 13,
                      color: Color(0xFF34D399),
                    ),
                    label: Text(
                      'B. Best Performing (${_bestVideoPaths.length})',
                      style: const TextStyle(fontSize: 10),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                // (c) Local "Poor Performing" Videos
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : () => _pickVideos(isBest: false),
                    icon: const Icon(
                      Icons.thumb_down_alt_rounded,
                      size: 13,
                      color: Color(0xFFF87171),
                    ),
                    label: Text(
                      'C. Poor Performing (${_poorVideoPaths.length})',
                      style: const TextStyle(fontSize: 10),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            _fileChipList(
              paths: _bestVideoPaths,
              accent: const Color(0xFF10B981),
              busy: busy,
            ),
            _fileChipList(
              paths: _poorVideoPaths,
              accent: const Color(0xFFEF4444),
              busy: busy,
            ),

            const SizedBox(height: 8),
            StudioCompactToggle(
              label: 'Update Active Rule Book ("${activeBook.profileName}")',
              value: _updateActiveRuleBook,
              activeColor: const Color(0xFFF59E0B),
              enabled: !busy,
              onChanged: (v) => setState(() => _updateActiveRuleBook = v),
            ),
            if (!_updateActiveRuleBook) ...[
              const SizedBox(height: 5),
              TextField(
                controller: _profileNameController,
                enabled: !busy,
                style: const TextStyle(fontSize: 11, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'New Trained Rule Book Name',
                  isDense: true,
                ),
              ),
            ],
            const SizedBox(height: 8),
            ElevatedButton.icon(
              onPressed: busy ? null : _runOneTimeTraining,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
              ),
              icon: const Icon(Icons.psychology_rounded, size: 15),
              label: const Text('Train Style & Compile Rule Book JSON'),
            ),

            if (_lastResult != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0E2936),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Trained "${_lastResult!.compiledRuleBook.profileName}" '
                      '(${_lastResult!.sourcesAnalyzed} sources • ${_lastResult!.llmBackendUsed})',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF67E8F9),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _lastResult!.summary,
                      style: const TextStyle(fontSize: 10, color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
