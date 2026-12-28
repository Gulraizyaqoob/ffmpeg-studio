import 'package:flutter/material.dart';
import '../models/editor_models.dart';
import '../services/ai_tools_service.dart';
import '../services/auto_dubbing_service.dart';

class AutoDubbingDialog extends StatefulWidget {
  final String videoPath;
  final double durationSec;
  final double sourceOffsetSec;
  final List<CaptionItem> currentCaptions;
  final String initialSourceLanguage;

  const AutoDubbingDialog({
    super.key,
    required this.videoPath,
    required this.durationSec,
    this.sourceOffsetSec = 0.0,
    required this.currentCaptions,
    this.initialSourceLanguage = 'auto',
  });

  @override
  State<AutoDubbingDialog> createState() => _AutoDubbingDialogState();
}

class _AutoDubbingDialogState extends State<AutoDubbingDialog> {
  late String _sourceLanguage;
  String _targetLanguage = 'en';
  String _voiceId = 'en-US-AndrewNeural';
  late bool _reuseCaptions;
  String _originalAudioMode = 'duck';
  bool _running = false;
  double _progress = 0.0;
  String _status = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    _sourceLanguage =
        AiToolsService.supportedLanguages.containsKey(
          widget.initialSourceLanguage,
        )
            ? widget.initialSourceLanguage
            : 'ur';
    _targetLanguage = _sourceLanguage == 'ur' ? 'en' : 'ur';
    _voiceId = _defaultVoice(_targetLanguage);
    _reuseCaptions = widget.currentCaptions.isNotEmpty;
  }

  String _defaultVoice(String lang) {
    switch (lang) {
      case 'ur':
        return 'ur-PK-AsadNeural';
      case 'hi':
        return 'hi-IN-MadhurNeural';
      default:
        return 'en-US-AndrewNeural';
    }
  }

  List<MapEntry<String, String>> get _voices => AiToolsService.edgeTtsVoices
      .entries
      .where((entry) => entry.key.startsWith('$_targetLanguage-'))
      .toList();

  Future<void> _run() async {
    setState(() {
      _running = true;
      _error = null;
      _status = 'Preparing transcript...';
      _progress = 0.0;
    });
    try {
      final result = await AutoDubbingService.dubVideo(
        videoPath: widget.videoPath,
        sourceLanguageCode: _sourceLanguage,
        targetLanguageCode: _targetLanguage,
        voiceId: _voiceId,
        durationSec: widget.durationSec,
        sourceOffsetSec: widget.sourceOffsetSec,
        originalAudioMode: _originalAudioMode,
        timedTranscript: _reuseCaptions ? widget.currentCaptions : null,
        onProgress: (message, progress) {
          if (!mounted) return;
          setState(() {
            _status = message;
            _progress = progress.clamp(0.0, 1.0).toDouble();
          });
        },
      );
      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      if (mounted) {
        setState(() {
          _running = false;
          _error = error.toString();
        });
      }
    }
  }

  void _cancel() {
    if (_running) {
      AutoDubbingService.cancel();
      setState(() => _status = 'Cancelling dubbing...');
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final targetLanguages = AiToolsService.supportedLanguages.entries
        .where((entry) =>
            entry.key != 'auto' && _voicesFor(entry.key).isNotEmpty)
        .toList();
    final sourceLanguages = AiToolsService.supportedLanguages.entries
        .where((entry) => entry.key != 'auto')
        .map((entry) => MapEntry(entry.key, entry.value))
        .toList()
      ..insert(0, const MapEntry('auto', 'Auto Detect (Whisper)'));
    return AlertDialog(
      title: const Text('AI Auto-Dubbing / Video Translator'),
      content: SizedBox(
        width: 600,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              value: _sourceLanguage,
              decoration: const InputDecoration(labelText: 'Source language'),
              items: [
                for (final language in sourceLanguages)
                  DropdownMenuItem(
                    value: language.key,
                    child: Text(language.value),
                  ),
              ],
              onChanged: _running
                  ? null
                  : (value) {
                      if (value == null) return;
                      setState(() => _sourceLanguage = value);
                      if (value == _targetLanguage) {
                        final fallback =
                            value == 'ur' ? 'en' : 'ur';
                        setState(() {
                          _targetLanguage = fallback;
                          _voiceId = _defaultVoice(fallback);
                        });
                      }
                    },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _targetLanguage,
              decoration: const InputDecoration(labelText: 'Dub into'),
              items: [
                for (final language in targetLanguages)
                  DropdownMenuItem(
                    value: language.key,
                    child: Text(language.value),
                  ),
              ],
              onChanged: _running
                  ? null
                  : (value) {
                      if (value == null || value == _sourceLanguage) return;
                      setState(() {
                        _targetLanguage = value;
                        _voiceId = _defaultVoice(value);
                      });
                    },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _voiceId,
              decoration: const InputDecoration(labelText: 'Edge-TTS voice'),
              items: [
                for (final voice in _voices)
                  DropdownMenuItem(
                    value: voice.key,
                    child: Text(voice.value),
                  ),
              ],
              onChanged: _running
                  ? null
                  : (value) => setState(
                      () => _voiceId = value ?? _defaultVoice(_targetLanguage),
                    ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
                    value: _originalAudioMode,
                    decoration: const InputDecoration(
                      labelText: 'Original clip audio',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'duck', child: Text('Duck original audio')),
                      DropdownMenuItem(value: 'mute', child: Text('Mute original audio')),
                      DropdownMenuItem(value: 'keep', child: Text('Keep original audio')),
                    ],
                    onChanged: _running
                        ? null
                        : (value) => setState(
                            () => _originalAudioMode = value ?? 'duck',
                          ),
            ),
            if (widget.currentCaptions.isNotEmpty)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Reuse current timed C1 captions'),
                subtitle: const Text('Otherwise transcribe the selected clip with Whisper.'),
                value: _reuseCaptions,
                onChanged: _running
                    ? null
                    : (value) =>
                        setState(() => _reuseCaptions = value ?? false),
              ),
            const SizedBox(height: 8),
            Text(
              'Dubbed segments retain transcript timing; FFmpeg time-stretches and pads each segment to its caption slot.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (_running) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: _progress),
              const SizedBox(height: 6),
              Text(_status, maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _cancel,
          child: Text(_running ? 'Cancel task' : 'Close'),
        ),
        FilledButton.icon(
          onPressed: _running || _sourceLanguage == _targetLanguage
              ? null
              : _run,
          icon: const Icon(Icons.translate_rounded),
          label: const Text('Create Dub'),
        ),
      ],
    );
  }

  List<MapEntry<String, String>> _voicesFor(String languageCode) =>
      AiToolsService.edgeTtsVoices.entries
          .where((entry) => entry.key.startsWith('$languageCode-'))
          .toList();
}
