import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../services/auto_documentary_orchestrator.dart';
import '../services/piper_tts_service.dart';
import 'piper_voice_manager_dialog.dart';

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
  final TextEditingController _scriptController = TextEditingController();
  AutoDocumentaryInputMode _inputMode = AutoDocumentaryInputMode.url;
  String _language = 'English';
  String? _voiceoverPath;
  bool _running = false;
  String _voiceEngine = 'edge';
  String _piperVoiceId = 'en_US-lessac-medium';
  List<PiperVoice> _piperVoices = const [];
  double _piperLengthScale = 1.0;
  double _piperNoiseScale = 0.667;
  double _piperSentenceSilence = 0.2;
  String? _error;

  @override
  void dispose() {
    _urlController.dispose();
    _scriptController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadPiperVoices();
  }

  Future<void> _loadPiperVoices() async {
    try {
      final langCode =
          AutoDocumentaryOrchestrator.whisperLanguageCode(_language);
      final voices = (await PiperTtsService.installedVoices())
          .where((voice) =>
              voice.locale.split('_').first.toLowerCase() == langCode ||
              voice.quality == 'Custom')
          .toList();
      if (!mounted) return;
      setState(() {
        _piperVoices = voices;
        if (!voices.any((voice) => voice.id == _piperVoiceId) &&
            voices.isNotEmpty) {
          _piperVoiceId = voices.first.id;
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = 'Piper voice scan failed: $error');
    }
  }

  Future<void> _pickVoiceoverFile() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const [
          'wav',
          'mp3',
          'm4a',
          'aac',
          'flac',
          'ogg',
          'opus',
        ],
      );
      final path = picked?.files.single.path;
      if (path == null || path.trim().isEmpty || !mounted) return;
      setState(() {
        _voiceoverPath = path;
        _error = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Could not select voiceover audio: $error');
      }
    }
  }

  void _onLanguageChanged(String? value) {
    final nextLanguage = value ?? 'English';
    setState(() {
      _language = nextLanguage;
      if (AutoDocumentaryOrchestrator.isEdgeDefaultLanguage(nextLanguage) ||
          (_voiceEngine == 'kokoro' &&
              !AutoDocumentaryOrchestrator.isKokoroAllowedForLanguage(
                nextLanguage,
              ))) {
        _voiceEngine =
            AutoDocumentaryOrchestrator.defaultVoiceEngineForLanguage(
          nextLanguage,
        );
      }
      _error = null;
    });
    _loadPiperVoices();
  }

  Future<void> _showLanguagePickerDialog() async {
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => _LanguagePickerDialog(
        selectedLanguage: _language,
      ),
    );
    if (selected != null && mounted) {
      _onLanguageChanged(selected);
    }
  }

  Future<void> _generate() async {
    if (_running || widget.isProcessing) return;
    final String input;
    switch (_inputMode) {
      case AutoDocumentaryInputMode.url:
        input = _urlController.text.trim();
        if (input.isEmpty) {
          setState(() => _error = 'Paste a video URL to begin.');
          return;
        }
      case AutoDocumentaryInputMode.script:
        input = _scriptController.text.trim();
        if (input.isEmpty) {
          setState(() => _error = 'Paste a full narration script to begin.');
          return;
        }
      case AutoDocumentaryInputMode.voiceover:
        input = (_voiceoverPath ?? '').trim();
        if (input.isEmpty) {
          setState(() => _error = 'Select a voiceover audio file to begin.');
          return;
        }
    }

    if (_inputMode != AutoDocumentaryInputMode.voiceover &&
        _voiceEngine == 'piper' &&
        !_piperVoices.any((voice) => voice.id == _piperVoiceId)) {
      setState(
        () => _error = 'Install a $_language Piper voice before generating.',
      );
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
        language: _language,
        voiceEngine: _voiceEngine,
        piperVoiceId: _piperVoiceId,
        piperLengthScale: _piperLengthScale,
        piperNoiseScale: _piperNoiseScale,
        piperSentenceSilence: _piperSentenceSilence,
        onProgress: (message, progress) {
          widget.onStatusUpdate(true, message, progress);
        },
      ).generate(input, mode: _inputMode);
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
            SegmentedButton<AutoDocumentaryInputMode>(
              segments: const [
                ButtonSegment(
                  value: AutoDocumentaryInputMode.url,
                  label: Text('URL'),
                  icon: Icon(Icons.link_rounded, size: 15),
                ),
                ButtonSegment(
                  value: AutoDocumentaryInputMode.script,
                  label: Text('Full Script'),
                  icon: Icon(Icons.article_outlined, size: 15),
                ),
                ButtonSegment(
                  value: AutoDocumentaryInputMode.voiceover,
                  label: Text('Voiceover Audio'),
                  icon: Icon(Icons.graphic_eq_rounded, size: 15),
                ),
              ],
              selected: {_inputMode},
              onSelectionChanged: busy
                  ? null
                  : (selection) => setState(() {
                        _inputMode = selection.first;
                        _error = null;
                      }),
            ),
            const SizedBox(height: 10),
            if (_inputMode == AutoDocumentaryInputMode.url)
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
              )
            else if (_inputMode == AutoDocumentaryInputMode.script)
              TextField(
                controller: _scriptController,
                enabled: !busy,
                keyboardType: TextInputType.multiline,
                minLines: 4,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'Full narration script',
                  hintText: 'Paste the complete documentary narration script...',
                  alignLabelWithHint: true,
                ),
              )
            else
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: busy ? null : _pickVoiceoverFile,
                    icon: const Icon(Icons.audio_file_rounded, size: 16),
                    label: Text(
                      _voiceoverPath == null
                          ? 'Choose Voiceover Audio'
                          : 'Change Audio',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _voiceoverPath == null
                          ? 'No audio file selected (WAV, MP3, M4A, FLAC, OGG).'
                          : p.basename(_voiceoverPath!),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: _voiceoverPath == null
                            ? Colors.white54
                            : Colors.white,
                      ),
                    ),
                  ),
                  if (_voiceoverPath != null)
                    IconButton(
                      tooltip: 'Clear selected voiceover',
                      onPressed: busy
                          ? null
                          : () => setState(() => _voiceoverPath = null),
                      icon: const Icon(Icons.close_rounded, size: 16),
                    ),
                ],
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: busy ? null : _showLanguagePickerDialog,
                    borderRadius: BorderRadius.circular(4),
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Language',
                        isDense: true,
                        suffixIcon: Icon(Icons.arrow_drop_down_rounded),
                      ),
                      child: Text(
                        _language,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: busy ? Colors.white38 : Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
                if (_inputMode != AutoDocumentaryInputMode.voiceover) ...[
                  const SizedBox(width: 6),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _voiceEngine,
                      decoration: const InputDecoration(
                        labelText: 'Narration engine',
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 'edge',
                          child: Text('Edge TTS'),
                        ),
                        if (AutoDocumentaryOrchestrator
                            .isKokoroAllowedForLanguage(_language))
                          const DropdownMenuItem(
                            value: 'kokoro',
                            child: Text('Kokoro TTS'),
                          ),
                        const DropdownMenuItem(
                          value: 'piper',
                          child: Text('Piper Offline TTS'),
                        ),
                      ],
                      onChanged: busy
                          ? null
                          : (value) =>
                              setState(() => _voiceEngine = value ?? 'edge'),
                    ),
                  ),
                ],
              ],
            ),
            if (_inputMode != AutoDocumentaryInputMode.voiceover &&
                _voiceEngine == 'piper') ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: _piperVoices.isEmpty
                        ? Text(
                            'Install a $_language Piper voice first.',
                            style: const TextStyle(
                                fontSize: 10, color: Colors.orangeAccent),
                          )
                        : DropdownButtonFormField<String>(
                            value: _piperVoices
                                    .any((voice) => voice.id == _piperVoiceId)
                                ? _piperVoiceId
                                : _piperVoices.first.id,
                            decoration: const InputDecoration(
                              labelText: 'Offline voice',
                              isDense: true,
                            ),
                            items: _piperVoices
                                .map((voice) => DropdownMenuItem(
                                      value: voice.id,
                                      child: Text(
                                        '${voice.name} • ${voice.language}',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ))
                                .toList(),
                            onChanged: busy
                                ? null
                                : (value) {
                                    if (value != null) {
                                      setState(() => _piperVoiceId = value);
                                    }
                                  },
                          ),
                  ),
                  IconButton(
                    tooltip: 'Install Piper runtime and voices',
                    onPressed: busy
                        ? null
                        : () async {
                            await showPiperVoiceManagerDialog(context);
                            await _loadPiperVoices();
                          },
                    icon: const Icon(Icons.settings_voice_rounded, size: 17),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              _piperSlider(
                'Speed / length scale',
                _piperLengthScale,
                0.6,
                1.6,
                (value) => setState(() => _piperLengthScale = value),
              ),
              _piperSlider(
                'Expressiveness / noise',
                _piperNoiseScale,
                0,
                1.2,
                (value) => setState(() => _piperNoiseScale = value),
              ),
              _piperSlider(
                'Sentence pause',
                _piperSentenceSilence,
                0,
                1,
                (value) => setState(() => _piperSentenceSilence = value),
                suffix: ' s',
              ),
            ],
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

  Widget _piperSlider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged, {
    String suffix = '',
  }) =>
      Row(
        children: [
          SizedBox(
            width: 145,
            child: Text(
              '$label: ${value.toStringAsFixed(2)}$suffix',
              style: const TextStyle(fontSize: 10),
            ),
          ),
          Expanded(
            child: Slider(
              value: value,
              min: min,
              max: max,
              onChanged: _running || widget.isProcessing ? null : onChanged,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ],
      );
}

class _LanguagePickerDialog extends StatefulWidget {
  final String selectedLanguage;

  const _LanguagePickerDialog({required this.selectedLanguage});

  @override
  State<_LanguagePickerDialog> createState() => _LanguagePickerDialogState();
}

class _LanguagePickerDialogState extends State<_LanguagePickerDialog> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final normalized = _query.trim().toLowerCase();
    final filtered = AutoDocumentaryOrchestrator.languageOptions.where((opt) {
      if (normalized.isEmpty) return true;
      return opt.name.toLowerCase().contains(normalized) ||
          opt.group.toLowerCase().contains(normalized) ||
          opt.whisperCode.toLowerCase().contains(normalized) ||
          opt.edgeVoiceId.toLowerCase().contains(normalized);
    }).toList();

    final grouped = <String, List<AutoDocumentaryLanguageOption>>{};
    for (final option in filtered) {
      grouped.putIfAbsent(option.group, () => []).add(option);
    }

    return AlertDialog(
      title: const Text('Select Language (Edge TTS)'),
      content: SizedBox(
        width: 380,
        height: 420,
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Search language or code (e.g. Urdu, it, fa)...',
                prefixIcon: Icon(Icons.search_rounded, size: 18),
                isDense: true,
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: grouped.isEmpty
                  ? const Center(
                      child: Text(
                        'No matching languages found.',
                        style: TextStyle(color: Colors.white60, fontSize: 12),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final entry in grouped.entries) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
                            child: Text(
                              entry.key.toUpperCase(),
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF22D3EE),
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                          for (final option in entry.value)
                            ListTile(
                              dense: true,
                              selected: option.name == widget.selectedLanguage,
                              title: Text(option.name),
                              subtitle: Text(
                                '${option.whisperCode} • ${option.edgeVoiceId}',
                                style: const TextStyle(fontSize: 10.5),
                              ),
                              trailing: option.name == widget.selectedLanguage
                                  ? const Icon(Icons.check_rounded, size: 18)
                                  : null,
                              onTap: () =>
                                  Navigator.of(context).pop(option.name),
                            ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
