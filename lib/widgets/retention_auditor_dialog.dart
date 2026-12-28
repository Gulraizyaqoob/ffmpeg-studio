import 'package:flutter/material.dart';
import '../models/editor_models.dart';
import '../services/ai_tools_service.dart';
import '../services/retention_auditor_service.dart';

class RetentionAuditorDialog extends StatefulWidget {
  final List<VideoClipItem> Function() getClips;
  final List<CaptionItem> Function() getCaptions;
  final Future<void> Function(String fixId) onRunFix;

  const RetentionAuditorDialog({
    super.key,
    required this.getClips,
    required this.getCaptions,
    required this.onRunFix,
  });

  @override
  State<RetentionAuditorDialog> createState() => _RetentionAuditorDialogState();
}

class _RetentionAuditorDialogState extends State<RetentionAuditorDialog> {
  RetentionAuditReport? _report;
  bool _running = false;
  bool _useLlm = AiToolsService.geminiApiKey.trim().isNotEmpty;
  double _progress = 0.0;
  String _status = '';
  String? _error;
  String? _runningFix;

  @override
  void initState() {
    super.initState();
    _runAudit();
  }

  Future<void> _runAudit() async {
    setState(() {
      _running = true;
      _progress = 0.0;
      _error = null;
      _status = 'Starting retention audit...';
    });
    try {
      final report = await RetentionAuditorService.audit(
        clips: widget.getClips(),
        captions: widget.getCaptions(),
        useLlm: _useLlm,
        onProgress: (message, progress) {
          if (!mounted) return;
          setState(() {
            _status = message;
            _progress = progress;
          });
        },
      );
      if (mounted) setState(() => _report = report);
    } catch (error) {
      if (mounted) setState(() => _error = 'Audit failed: $error');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _runFix(String fixId) async {
    setState(() {
      _runningFix = fixId;
      _error = null;
    });
    try {
      await widget.onRunFix(fixId);
      await _runAudit();
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not apply fix: $error');
    } finally {
      if (mounted) setState(() => _runningFix = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.insights_rounded, color: Color(0xFFFACC15)),
          SizedBox(width: 10),
          Expanded(child: Text('Viral Hook & Pacing Auditor')),
        ],
      ),
      content: SizedBox(
        width: 700,
        height: 570,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('Use optional Gemini hook scoring'),
              subtitle: Text(
                AiToolsService.geminiApiKey.trim().isEmpty
                    ? 'No API key; the deterministic offline heuristic is used.'
                    : 'Adds an optional AI hook score to the offline checks.',
              ),
              value: _useLlm,
              onChanged: _running
                  ? null
                  : (value) {
                      setState(() => _useLlm = value ?? false);
                      _runAudit();
                    },
            ),
            if (_running) ...[
              LinearProgressIndicator(value: _progress),
              const SizedBox(height: 6),
              Text(_status, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 6),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (report != null) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Retention Score',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Text(
                    '${report.score.toStringAsFixed(1)} / 10',
                    style: TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.bold,
                      color: _scoreColor(report.score),
                    ),
                  ),
                ],
              ),
              const Divider(height: 14),
              Expanded(
                child: ListView(
                  children: [
                    _categoryCard(report.hook),
                    _categoryCard(report.pacing),
                    _categoryCard(report.captions),
                    if (report.notes.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          report.notes.join('\n'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
            ] else if (!_running)
              const Expanded(
                child: Center(child: Text('Run the audit to see findings.')),
              ),
            const Divider(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: _running || _runningFix != null
                      ? null
                      : () => _runFix('remove_silence'),
                  icon: const Icon(Icons.content_cut_rounded, size: 16),
                  label: const Text('Trim Dead Silence'),
                ),
                OutlinedButton.icon(
                  onPressed: _running || _runningFix != null
                      ? null
                      : () => _runFix('split_long_captions'),
                  icon: const Icon(Icons.subtitles_outlined, size: 16),
                  label: const Text('Split Long Captions'),
                ),
                OutlinedButton.icon(
                  onPressed: _running || _runningFix != null
                      ? null
                      : () => _runFix('punch_zoom'),
                  icon: const Icon(Icons.zoom_in_rounded, size: 16),
                  label: const Text('Add Hook Zoom'),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _running || _runningFix != null
              ? null
              : () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        FilledButton.icon(
          onPressed: _running || _runningFix != null ? null : _runAudit,
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: const Text('Re-analyze'),
        ),
      ],
    );
  }

  Widget _categoryCard(RetentionCategoryScore category) {
    final color = _scoreColor(category.score);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    category.title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  '${category.score.toStringAsFixed(1)} / 10',
                  style: TextStyle(color: color, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(category.summary),
            for (final finding in category.findings)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text('• $finding'),
              ),
          ],
        ),
      ),
    );
  }

  Color _scoreColor(double score) {
    if (score >= 7.5) return const Color(0xFF10B981);
    if (score >= 5.0) return const Color(0xFFFACC15);
    return const Color(0xFFEF4444);
  }
}
