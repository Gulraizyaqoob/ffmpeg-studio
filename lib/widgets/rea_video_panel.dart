import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../models/style_blueprint.dart';
import '../services/rea_video_service.dart';
import '../services/style_blueprint_applier.dart';
import '../services/style_blueprint_storage.dart';

/// Callback invoked by [ReaVideoPanel] when the user builds a styled timeline.
typedef ReaApplyStyleCallback = Future<void> Function(
  StyledTimelinePlan plan,
  List<String> rawClipPaths,
);

/// REA Video — Reference Video Reverse-Engineer UI panel.
///
/// Contains three compact sections:
/// 1. Reverse-Engineer Reference (download lightweight proxy + analyze + save)
/// 2. Saved Styles Library (list, metrics pills, select, delete)
/// 3. Apply Style to My Clips (raw clips + optional BGM + toggles + build)
class ReaVideoPanel extends StatefulWidget {
  final bool isProcessing;
  final void Function(bool busy, String status, double progress)
      onStatusUpdate;
  final ReaApplyStyleCallback onApplyStyle;

  const ReaVideoPanel({
    super.key,
    required this.isProcessing,
    required this.onStatusUpdate,
    required this.onApplyStyle,
  });

  @override
  State<ReaVideoPanel> createState() => _ReaVideoPanelState();
}

class _ReaVideoPanelState extends State<ReaVideoPanel> {
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  ReaVideoService _service = ReaVideoService();

  List<StyleBlueprint> _blueprints = const [];
  String? _selectedBlueprintId;
  bool _isLoadingLibrary = true;
  bool _isAnalyzing = false;
  bool _isApplying = false;
  double _progress = 0.0;
  String _stage = '';
  String _error = '';
  String _notice = '';

  List<String> _rawClipPaths = const [];
  String? _bgmPath;

  bool _applyPacing = true;
  bool _applyHyperFrames = true;
  bool _matchAudio = true;
  bool _addSfxMarkers = true;

  @override
  void initState() {
    super.initState();
    _loadLibrary(showSpinner: false);
  }

  @override
  void dispose() {
    _service.cancel();
    _urlController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  bool get _busy => widget.isProcessing || _isAnalyzing || _isApplying;

  StyleBlueprint? get _selectedBlueprint {
    final id = _selectedBlueprintId;
    if (id == null) return null;
    for (final b in _blueprints) {
      if (b.id == id) return b;
    }
    return null;
  }

  Future<void> _loadLibrary({String? selectId, bool showSpinner = true}) async {
    if (showSpinner && mounted) {
      setState(() => _isLoadingLibrary = true);
    }
    try {
      final list = await StyleBlueprintStorage.list(newestFirst: true);
      if (!mounted) return;
      setState(() {
        _blueprints = list;
        final wanted = selectId ?? _selectedBlueprintId;
        if (wanted != null && list.any((b) => b.id == wanted)) {
          _selectedBlueprintId = wanted;
        } else if (list.isNotEmpty) {
          _selectedBlueprintId = list.first.id;
        } else {
          _selectedBlueprintId = null;
        }
        _isLoadingLibrary = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _blueprints = const [];
        _selectedBlueprintId = null;
        _isLoadingLibrary = false;
        _error = 'Could not read Saved Styles Library: $e';
      });
    }
  }

  Future<void> _analyzeReference() async {
    if (_busy) return;
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      setState(() {
        _error = 'Paste a YouTube (or supported) reference video URL first.';
        _notice = '';
      });
      return;
    }

    final name = _nameController.text.trim();
    final statusCallback = widget.onStatusUpdate;
    _service = ReaVideoService();
    setState(() {
      _isAnalyzing = true;
      _progress = 0.0;
      _stage = 'Starting REA analysis...';
      _error = '';
      _notice = '';
    });
    statusCallback(true, 'REA: Starting analysis...', 0.0);

    double finalProgress = 0.0;
    String finalStage = '';
    String finalStatus = 'REA: Analysis finished.';
    String? finalError;
    String? finalNotice;
    String? savedId;

    try {
      final saved = await _service.analyzeAndSave(
        url: url,
        styleName: name.isEmpty ? null : name,
        onProgress: (percent, stage) {
          if (!mounted) return;
          final p = (percent / 100.0).clamp(0.0, 1.0);
          setState(() {
            _progress = p;
            _stage = stage;
          });
          statusCallback(true, 'REA: $stage', p);
        },
        visionRefiner: ReaVideoService.openRouterRefinerFromEnv(),
      );
      savedId = saved.id;
      if (mounted) {
        _urlController.clear();
        _nameController.clear();
      }
      await _loadLibrary(selectId: saved.id);
      finalProgress = 1.0;
      finalStage = 'Style saved: ${saved.name}';
      finalNotice = 'Saved "${saved.name}" to Saved Styles Library.';
      finalStatus =
          'REA: Saved style "${saved.name}" (${saved.pacing.cutsPerMinute.toStringAsFixed(0)} cuts/min)';
    } on ReaVideoCancelledException {
      finalNotice = 'Analysis cancelled. Temporary proxy files removed.';
      finalStatus = 'REA: Analysis cancelled.';
    } catch (e) {
      finalError = 'Analysis failed: $e';
      finalStatus = 'REA error: $e';
    } finally {
      if (mounted) {
        setState(() {
          _isAnalyzing = false;
          _progress = finalProgress;
          _stage = finalStage;
          if (savedId != null) _selectedBlueprintId = savedId;
          if (finalError != null) {
            _error = finalError;
          } else {
            _error = '';
            if (finalNotice != null) _notice = finalNotice;
          }
        });
      }
      // Always release the parent processing lock, even if this panel was
      // disposed (e.g. switching tabs) while the analysis was running.
      try {
        statusCallback(false, finalStatus, finalProgress);
      } catch (_) {}
    }
  }

  void _cancelAnalysis() {
    if (!_isAnalyzing) return;
    _service.cancel();
    if (mounted) {
      setState(() {
        _stage = 'Cancelling...';
      });
    }
  }

  Future<void> _deleteBlueprint(StyleBlueprint bp) async {
    if (_busy) return;
    try {
      await StyleBlueprintStorage.delete(bp.id);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _notice = 'Deleted style "${bp.name}".';
      _error = '';
      if (_selectedBlueprintId == bp.id) _selectedBlueprintId = null;
    });
    await _loadLibrary();
  }

  Future<void> _pickRawClips() async {
    if (_busy) return;
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['mp4', 'mov', 'mkv', 'webm', 'm4v', 'avi'],
        allowMultiple: true,
        dialogTitle: 'Select raw video clips',
      );
      final paths = res?.files
              .map((f) => f.path)
              .whereType<String>()
              .where((path) => path.trim().isNotEmpty)
              .toList() ??
          const <String>[];
      if (paths.isEmpty || !mounted) return;
      setState(() {
        _rawClipPaths = paths;
        _notice = '${paths.length} raw clip(s) selected.';
        _error = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not pick clips: $e');
    }
  }

  Future<void> _pickBgm() async {
    if (_busy) return;
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['mp3', 'wav', 'm4a', 'aac', 'ogg', 'flac', 'opus'],
        allowMultiple: false,
        dialogTitle: 'Select optional background music',
      );
      final path = res?.files.single.path;
      if (path == null || path.trim().isEmpty || !mounted) return;
      setState(() {
        _bgmPath = path;
        _notice = 'BGM selected: ${p.basename(path)}';
        _error = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not pick BGM: $e');
    }
  }

  Future<void> _buildStyledTimeline() async {
    if (_busy) return;
    final bp = _selectedBlueprint;
    if (bp == null) {
      setState(() {
        _error = 'Select a saved style from the library first.';
        _notice = '';
      });
      return;
    }
    if (_rawClipPaths.isEmpty) {
      setState(() {
        _error = 'Add at least one raw video clip to apply the style.';
        _notice = '';
      });
      return;
    }

    setState(() {
      _isApplying = true;
      _progress = 0.05;
      _stage = 'Building styled timeline from "${bp.name}"...';
      _error = '';
      _notice = '';
    });
    widget.onStatusUpdate(true, 'REA: Building styled timeline...', 0.05);

    try {
      final plan = await StyleBlueprintApplier.buildPlan(
        blueprint: bp,
        rawClipPaths: _rawClipPaths,
        bgmPath: _bgmPath,
        applyPacing: _applyPacing,
        applyHyperFrames: _applyHyperFrames,
        matchAudio: _matchAudio,
        addSfxMarkers: _addSfxMarkers,
      );
      if (!mounted) return;
      setState(() {
        _progress = 0.55;
        _stage = 'Applying ${plan.segments.length} cuts to V1 timeline...';
      });
      widget.onStatusUpdate(
        true,
        'REA: Applying ${plan.segments.length} cuts to timeline...',
        0.55,
      );

      await widget.onApplyStyle(plan, List<String>.from(_rawClipPaths));
      if (!mounted) return;
      setState(() {
        _isApplying = false;
        _progress = 1.0;
        _stage = 'Styled timeline ready.';
        _notice =
            'Built ${plan.segments.length} V1 cuts (${plan.totalDurationSec.toStringAsFixed(1)}s) with "${bp.name}".';
      });
      widget.onStatusUpdate(
        false,
        'REA: Styled timeline built (${plan.segments.length} cuts, ${plan.totalDurationSec.toStringAsFixed(1)}s)',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isApplying = false;
        _progress = 0.0;
        _stage = '';
        _error = 'Could not build styled timeline: $e';
      });
      widget.onStatusUpdate(false, 'REA apply error: $e', 0.0);
    }
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  Widget _box({required Widget child}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: const Color(0xFF0B1220),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white12),
        ),
        child: child,
      );

  Widget _sectionHeader(IconData icon, String title, {Color? color}) => Row(
        children: [
          Icon(icon, size: 14, color: color ?? const Color(0xFF06B6D4)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ],
      );

  Widget _pill(String text, {Color color = const Color(0xFF06B6D4)}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.42)),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: color.withValues(alpha: 0.95),
          ),
        ),
      );

  Widget _buildReferenceSection() {
    return _box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeader(
            Icons.movie_filter_rounded,
            'Reverse-Engineer Reference',
            color: const Color(0xFFF97316),
          ),
          const SizedBox(height: 6),
          const Text(
            'Downloads a lightweight ≤480p proxy + auto subtitles, analyzes pacing, audio, visuals & text locally, then saves a reusable Style Blueprint.',
            style: TextStyle(fontSize: 10, color: Colors.white60, height: 1.25),
          ),
          const SizedBox(height: 7),
          TextField(
            controller: _urlController,
            enabled: !_busy,
            style: const TextStyle(fontSize: 11.5),
            decoration: const InputDecoration(
              labelText: 'YouTube Reference URL',
              hintText: 'https://www.youtube.com/watch?v=...',
              isDense: true,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _nameController,
            enabled: !_busy,
            style: const TextStyle(fontSize: 11.5),
            decoration: const InputDecoration(
              labelText: 'Style Name (optional)',
              hintText: 'e.g. Viral Hormozi Reels',
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 8),
                    minimumSize: Size.zero,
                    backgroundColor: const Color(0xFFF97316),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _busy ? null : _analyzeReference,
                  icon: const Icon(Icons.auto_awesome_rounded, size: 15),
                  label: const Text(
                    'Analyze & Save Style',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              if (_isAnalyzing) ...[
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9, vertical: 8),
                    minimumSize: Size.zero,
                    foregroundColor: const Color(0xFFEF4444),
                    side: const BorderSide(color: Color(0xFFEF4444)),
                  ),
                  onPressed: _cancelAnalysis,
                  icon: const Icon(Icons.cancel_rounded, size: 14),
                  label: const Text(
                    'Cancel',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ),
          if (_isAnalyzing || _isApplying) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: _progress > 0.0 ? _progress.clamp(0.0, 1.0) : null,
                minHeight: 6,
                backgroundColor: Colors.white12,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  Color(0xFFF97316),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _stage.isEmpty ? 'Working...' : _stage,
              style: const TextStyle(fontSize: 10, color: Colors.white70),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLibrarySection() {
    final selectedId = _selectedBlueprintId;
    return _box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _sectionHeader(
                  Icons.collections_bookmark_rounded,
                  'Saved Styles Library',
                  color: const Color(0xFF8B5CF6),
                ),
              ),
              IconButton(
                tooltip: 'Refresh saved styles',
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints(minWidth: 24, minHeight: 24),
                icon: const Icon(Icons.refresh_rounded,
                    size: 15, color: Colors.white60),
                onPressed: _busy ? null : () => _loadLibrary(),
              ),
            ],
          ),
          const SizedBox(height: 5),
          if (_isLoadingLibrary)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (_blueprints.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Text(
                'No saved styles yet. Reverse-engineer a reference video above to build your library.',
                style: TextStyle(fontSize: 10, color: Colors.white54),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: _blueprints.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (context, idx) {
                  final bp = _blueprints[idx];
                  final selected = bp.id == selectedId;
                  return Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: selected
                          ? const Color(0xFF06B6D4).withValues(alpha: 0.10)
                          : const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: selected
                            ? const Color(0xFF06B6D4)
                            : Colors.white12,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                bp.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Delete style',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                  minWidth: 26, minHeight: 26),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 16,
                                color: Color(0xFFEF4444),
                              ),
                              onPressed:
                                  _busy ? null : () => _deleteBlueprint(bp),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            _pill(
                              '${bp.pacing.cutsPerMinute.toStringAsFixed(0)} cuts/min',
                            ),
                            _pill(
                              bp.visual.aspectRatio,
                              color: const Color(0xFF22C55E),
                            ),
                            _pill(
                              '${bp.audio.integratedLufs.toStringAsFixed(0)} LUFS',
                              color: const Color(0xFFFACC15),
                            ),
                            if (bp.isFastHook)
                              _pill(
                                'Fast Hook',
                                color: const Color(0xFFF97316),
                              ),
                            if (bp.textStyle.hasSubtitles)
                              _pill(
                                '${bp.textStyle.wordsPerMinute.toStringAsFixed(0)} WPM',
                                color: const Color(0xFFA855F7),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                bp.textStyle.hasSubtitles
                                    ? 'Template: ${bp.textStyle.suggestedHyperFramesTemplateId}'
                                    : 'Silent / no burned-in subtitles detected',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  color: Colors.white54,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 5),
                                minimumSize: Size.zero,
                                tapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                foregroundColor: selected
                                    ? const Color(0xFF06B6D4)
                                    : Colors.white70,
                                side: BorderSide(
                                  color: selected
                                      ? const Color(0xFF06B6D4)
                                      : Colors.white24,
                                ),
                              ),
                              onPressed: _busy
                                  ? null
                                  : () => setState(() {
                                        _selectedBlueprintId = bp.id;
                                        _notice =
                                            'Selected style "${bp.name}".';
                                        _error = '';
                                      }),
                              child: Text(
                                selected ? 'Selected' : 'Select Style',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _toggleRow(String label, bool value, ValueChanged<bool> onChanged) {
    return InkWell(
      onTap: _busy ? null : () => onChanged(!value),
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: Checkbox(
                value: value,
                onChanged: _busy
                    ? null
                    : (v) => onChanged(v ?? false),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(fontSize: 10.5, color: Colors.white70),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildApplySection() {
    final bp = _selectedBlueprint;
    return _box(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeader(
            Icons.auto_fix_high_rounded,
            'Apply Style to My Clips',
            color: const Color(0xFF22C55E),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: bp != null
                  ? const Color(0xFF06B6D4).withValues(alpha: 0.08)
                  : Colors.white.withValues(alpha: 0.04),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: bp != null ? const Color(0xFF06B6D4) : Colors.white12,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  bp != null
                      ? Icons.check_circle_rounded
                      : Icons.info_outline_rounded,
                  size: 14,
                  color: bp != null
                      ? const Color(0xFF06B6D4)
                      : Colors.white54,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    bp != null
                        ? 'Selected Style: ${bp.name}'
                        : 'Selected Style: none (pick one above)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: bp != null ? Colors.white : Colors.white60,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 7),
                    minimumSize: Size.zero,
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                  ),
                  onPressed: _busy ? null : _pickRawClips,
                  icon: const Icon(Icons.video_library_rounded, size: 14),
                  label: Text(
                    _rawClipPaths.isEmpty
                        ? 'Choose Raw Clips'
                        : '${_rawClipPaths.length} Clip(s) Selected',
                    style: const TextStyle(
                        fontSize: 10.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              if (_rawClipPaths.isNotEmpty) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Clear selected clips',
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 26, minHeight: 26),
                  icon: const Icon(Icons.close_rounded,
                      size: 15, color: Colors.white60),
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            _rawClipPaths = const [];
                          }),
                ),
              ],
            ],
          ),
          if (_rawClipPaths.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              _rawClipPaths.map((path) => p.basename(path)).join(', '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 9.5, color: Colors.white54),
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 7),
                    minimumSize: Size.zero,
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                  ),
                  onPressed: _busy ? null : _pickBgm,
                  icon: const Icon(Icons.music_note_rounded, size: 14),
                  label: Text(
                    _bgmPath == null
                        ? 'Optional BGM'
                        : 'BGM: ${p.basename(_bgmPath!)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 10.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              if (_bgmPath != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Remove BGM',
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 26, minHeight: 26),
                  icon: const Icon(Icons.close_rounded,
                      size: 15, color: Colors.white60),
                  onPressed: _busy ? null : () => setState(() => _bgmPath = null),
                ),
              ],
            ],
          ),
          const SizedBox(height: 7),
          _toggleRow(
            'Pacing Cuts',
            _applyPacing,
            (v) => setState(() => _applyPacing = v),
          ),
          _toggleRow(
            'HyperFrames Template',
            _applyHyperFrames,
            (v) => setState(() => _applyHyperFrames = v),
          ),
          _toggleRow(
            'Match Audio Loudness',
            _matchAudio,
            (v) => setState(() => _matchAudio = v),
          ),
          _toggleRow(
            'SFX Cut Markers',
            _addSfxMarkers,
            (v) => setState(() => _addSfxMarkers = v),
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              minimumSize: Size.zero,
              backgroundColor: const Color(0xFF22C55E),
              foregroundColor: Colors.black87,
            ),
            onPressed: _busy ||
                    bp == null ||
                    _rawClipPaths.isEmpty
                ? null
                : _buildStyledTimeline,
            icon: const Icon(Icons.build_circle_rounded, size: 16),
            label: Text(
              _isApplying ? 'Building Timeline...' : 'Build Styled Timeline',
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildReferenceSection(),
        if (_error.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFEF4444).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: const Color(0xFFEF4444).withValues(alpha: 0.45),
              ),
            ),
            child: Text(
              _error,
              style: const TextStyle(
                fontSize: 10,
                color: Color(0xFFFCA5A5),
                height: 1.25,
              ),
            ),
          ),
        ],
        if (_notice.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF22C55E).withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: const Color(0xFF22C55E).withValues(alpha: 0.40),
              ),
            ),
            child: Text(
              _notice,
              style: const TextStyle(
                fontSize: 10,
                color: Color(0xFF86EFAC),
                height: 1.25,
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
        _buildLibrarySection(),
        const SizedBox(height: 8),
        _buildApplySection(),
      ],
    );
  }
}
