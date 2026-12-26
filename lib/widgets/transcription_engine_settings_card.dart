import 'package:flutter/material.dart';
import '../services/ai_tools_service.dart';
import '../services/audio_cue_analyzer_service.dart';
import 'color_picker_dialog.dart';

/// Modular AI Settings control for selecting the Transcription Engine:
/// - "Local Whisper + FFmpeg Audio Cues (Free/Offline)" (Default)
/// - "ElevenLabs Transcription API (Optional)" with secure API key input
class TranscriptionEngineSettingsCard extends StatefulWidget {
  final bool isBusy;
  final void Function(String status)? onStatus;
  final VoidCallback? onChanged;

  const TranscriptionEngineSettingsCard({
    super.key,
    required this.isBusy,
    this.onStatus,
    this.onChanged,
  });

  @override
  State<TranscriptionEngineSettingsCard> createState() =>
      _TranscriptionEngineSettingsCardState();
}

class _TranscriptionEngineSettingsCardState
    extends State<TranscriptionEngineSettingsCard> {
  late final TextEditingController _elKeyController;
  bool _obscureKey = true;
  bool _testingKey = false;
  String? _testFeedback;
  bool _testOk = false;

  @override
  void initState() {
    super.initState();
    _elKeyController =
        TextEditingController(text: AudioCueAnalyzerService.elevenLabsApiKey);
  }

  @override
  void didUpdateWidget(covariant TranscriptionEngineSettingsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_elKeyController.text != AudioCueAnalyzerService.elevenLabsApiKey) {
      _elKeyController.text = AudioCueAnalyzerService.elevenLabsApiKey;
    }
  }

  @override
  void dispose() {
    _elKeyController.dispose();
    super.dispose();
  }

  Future<void> _testElevenLabsKey() async {
    if (_testingKey || widget.isBusy) return;
    final key = _elKeyController.text.trim();
    AudioCueAnalyzerService.elevenLabsApiKey = key;
    AudioCueAnalyzerService.saveSettings();
    setState(() {
      _testingKey = true;
      _testFeedback = 'Testing ElevenLabs API key...';
      _testOk = false;
    });
    widget.onStatus?.call('Testing ElevenLabs API Key...');
    final res = await AudioCueAnalyzerService.testElevenLabsApiKey(key);
    if (!mounted) return;
    setState(() {
      _testingKey = false;
      _testOk = res.ok;
      _testFeedback = res.message;
    });
    widget.onStatus?.call(res.message);
  }

  @override
  Widget build(BuildContext context) {
    final engine = AudioCueAnalyzerService.activeEngine;
    final isElevenLabs = engine == TranscriptionEngine.elevenLabsApi;
    final latest = AudioCueAnalyzerService.lastEnrichedTranscript;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: StudioTheme.current.bgSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFF06B6D4).withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.subtitles_rounded,
                size: 14,
                color: Color(0xFF22D3EE),
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Transcription Engine & Audio Cues',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: isElevenLabs
                      ? const Color(0xFFA855F7).withValues(alpha: 0.22)
                      : const Color(0xFF10B981).withValues(alpha: 0.20),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  isElevenLabs ? 'CLOUD API' : 'OFFLINE',
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    color: isElevenLabs
                        ? const Color(0xFFD8B4FE)
                        : const Color(0xFF34D399),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<TranscriptionEngine>(
            value: engine,
            isDense: true,
            isExpanded: true,
            dropdownColor: StudioTheme.current.bgPanel,
            style: const TextStyle(fontSize: 11, color: Colors.white),
            decoration: const InputDecoration(
              labelText: 'Transcription Engine',
              isDense: true,
            ),
            items: TranscriptionEngine.values
                .map((e) => DropdownMenuItem<TranscriptionEngine>(
                      value: e,
                      child: Text(
                        e.displayName,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ))
                .toList(),
            onChanged: widget.isBusy
                ? null
                : (v) {
                    if (v == null) return;
                    setState(() {
                      AudioCueAnalyzerService.activeEngine = v;
                    });
                    AudioCueAnalyzerService.saveSettings();
                    AiToolsService.saveGeminiSettings();
                    widget.onStatus?.call(
                      'Transcription Engine: ${v.displayName}',
                    );
                    widget.onChanged?.call();
                  },
          ),
          const SizedBox(height: 5),
          if (!isElevenLabs)
            const Text(
              'Merges local Whisper word timestamps + FFmpeg silencedetect/RMS cues ([PAUSE], [SILENCE], [BREATH]) for smooth AI cuts.',
              style: TextStyle(fontSize: 9.5, color: Colors.white60),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _elKeyController,
                    obscureText: _obscureKey,
                    enabled: !widget.isBusy,
                    style: const TextStyle(fontSize: 11, color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'ElevenLabs API Key (Optional)',
                      isDense: true,
                      prefixIcon: const Icon(
                        Icons.vpn_key_rounded,
                        size: 14,
                        color: Color(0xFFC084FC),
                      ),
                      suffixIcon: IconButton(
                        tooltip: _obscureKey ? 'Show Key' : 'Hide Key',
                        icon: Icon(
                          _obscureKey
                              ? Icons.visibility_rounded
                              : Icons.visibility_off_rounded,
                          size: 14,
                          color: Colors.white60,
                        ),
                        onPressed: () =>
                            setState(() => _obscureKey = !_obscureKey),
                      ),
                    ),
                    onChanged: (v) {
                      AudioCueAnalyzerService.elevenLabsApiKey = v.trim();
                      AudioCueAnalyzerService.saveSettings();
                    },
                  ),
                ),
                const SizedBox(width: 5),
                OutlinedButton(
                  onPressed:
                      (widget.isBusy || _testingKey) ? null : _testElevenLabsKey,
                  style: OutlinedButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    minimumSize: const Size(0, 34),
                  ),
                  child: Text(
                    _testingKey ? '...' : 'Test',
                    style: const TextStyle(fontSize: 10.5),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Maps ElevenLabs Scribe audio event tags ([LAUGHTER], [BREATH], [PAUSE], [SILENCE]) into the unified EnrichedTranscript.',
              style: TextStyle(fontSize: 9.5, color: Colors.white60),
            ),
            if (_testFeedback != null) ...[
              const SizedBox(height: 4),
              Text(
                _testFeedback!,
                style: TextStyle(
                  fontSize: 9.5,
                  color: _testOk ? Colors.greenAccent : Colors.amberAccent,
                ),
              ),
            ],
          ],
          if (latest != null && latest.segments.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF0E2936),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                'Active EnrichedTranscript: ${latest.words.length} words • '
                '${latest.pauseCount} pauses • ${latest.silenceCount} silences • '
                '${latest.breathCount} breaths'
                '${latest.eventCount > 0 ? ' • ${latest.eventCount} events' : ''}',
                style: const TextStyle(
                  fontSize: 9.5,
                  color: Color(0xFF67E8F9),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
