import 'package:flutter/material.dart';

import '../services/auto_documentary_orchestrator.dart';

class AutoDocumentaryFromUrlPanel extends StatefulWidget {
  final bool isProcessing;
  final String whisperModel;
  final void Function(bool busy, String message, double progress) onStatusUpdate;
  final Future<void> Function(AutoDocumentaryResult result) onComplete;

  const AutoDocumentaryFromUrlPanel({
    super.key,
    required this.isProcessing,
    required this.whisperModel,
    required this.onStatusUpdate,
    required this.onComplete,
  });

  @override
  State<AutoDocumentaryFromUrlPanel> createState() =>
      _AutoDocumentaryFromUrlPanelState();
}

class _AutoDocumentaryFromUrlPanelState
    extends State<AutoDocumentaryFromUrlPanel> {
  final TextEditingController _urlController = TextEditingController();
  bool _running = false;
  String? _error;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    if (_running || widget.isProcessing) return;
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      setState(() => _error = 'Paste a video URL to begin.');
      return;
    }
    setState(() {
      _running = true;
      _error = null;
    });
    widget.onStatusUpdate(true, 'Starting Auto Documentary pipeline...', 0.01);
    try {
      final result = await AutoDocumentaryOrchestrator(
        whisperModel: widget.whisperModel,
        onProgress: (message, progress) {
          widget.onStatusUpdate(true, message, progress);
        },
      ).generate(url);
      await widget.onComplete(result);
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Auto Documentary timeline is ready (${result.scenes.length} scenes).',
        1.0,
      );
    } catch (error) {
      if (!mounted) return;
      final message = error.toString().replaceFirst('Exception: ', '');
      setState(() => _error = message);
      widget.onStatusUpdate(false, 'Auto Documentary failed: $message', 0.0);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _running || widget.isProcessing;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.auto_awesome_motion_rounded,
                  color: Color(0xFF22D3EE),
                  size: 19,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Auto Documentary from URL',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            const Text(
              'Extract captions, rewrite the complete narration, generate voiceover, and build a stock-media timeline.',
              style: TextStyle(fontSize: 11.5, color: Colors.white60),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _urlController,
              enabled: !busy,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _generate(),
              decoration: const InputDecoration(
                labelText: 'Video URL',
                hintText: 'Paste a YouTube or other yt-dlp-supported URL',
                prefixIcon: Icon(Icons.link_rounded),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(
                  color: Color(0xFFFCA5A5),
                  fontSize: 11.5,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: busy ? null : _generate,
                icon: busy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.movie_filter_rounded, size: 16),
                label: Text(busy ? 'Generating...' : 'Generate Documentary'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
