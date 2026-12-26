import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import '../services/ai_tools_service.dart';

class AiToolsTab extends StatefulWidget {
  final bool hasVideos;
  final bool isProcessing;
  final String? activeVideoPath;
  final String activeFontPath;
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final Future<void> Function(String path) onVideoReady;
  final void Function(String path) onOutputReady;
  final bool audioToolsOnly;
  final bool hideAudioTools;

  const AiToolsTab({
    super.key,
    required this.hasVideos,
    required this.isProcessing,
    required this.activeVideoPath,
    required this.activeFontPath,
    required this.onStatusUpdate,
    required this.onVideoReady,
    required this.onOutputReady,
    this.audioToolsOnly = false,
    this.hideAudioTools = false,
  });

  @override
  State<AiToolsTab> createState() => _AiToolsTabState();
}

class _AiToolsTabState extends State<AiToolsTab> {
  final _ttsController = TextEditingController();
  final _urlController = TextEditingController();

  // Engine: 'edge' (Urdu/Hindi/English Male & Female) or 'kokoro' (Offline English)
  String _ttsEngine = 'edge';
  String _selectedEdgeVoice = 'ur-PK-AsadNeural';
  String _selectedKokoroVoice = 'am_adam';
  double _edgeRatePercent = 0.0; // -30% to +30%
  double _kokoroSpeed = 1.0; // 0.7x to 1.4x

  // Video Background Removal (RVM MobileNetV3) state
  String _videoBgMode = 'green'; // green, blur, black, blue, image, transparent
  String _videoBgQuality = 'fast'; // fast, high
  String? _customBgImagePath;

  @override
  void dispose() {
    _ttsController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _generateVoiceover() async {
    final text = _ttsController.text.trim();
    if (text.isEmpty || widget.isProcessing) {
      widget.onStatusUpdate(false, 'Please enter voiceover script first.', 0.0);
      return;
    }

    widget.onStatusUpdate(
      true,
      _ttsEngine == 'kokoro'
          ? 'Starting Kokoro-TTS ($_selectedKokoroVoice)...'
          : 'Starting Voiceover ($_selectedEdgeVoice)...',
      0.08,
    );

    try {
      final outPath = _ttsEngine == 'kokoro'
          ? await AiToolsService.generateKokoroVoiceover(
              text: text,
              voiceId: _selectedKokoroVoice,
              speed: _kokoroSpeed,
              onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
            )
          : await AiToolsService.generateEdgeVoiceover(
              text: text,
              voiceId: _selectedEdgeVoice,
              ratePercent: _edgeRatePercent,
              onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
            );

      widget.onOutputReady(outPath);
      await widget.onVideoReady(outPath);
      widget.onStatusUpdate(
        false,
        'Voiceover added to timeline: ${p.basename(outPath)}',
        1.0,
      );
    } catch (e) {
      if (!AiToolsService.isCancelRequested) {
        widget.onStatusUpdate(false, 'Error: $e', 0.0);
      }
    }
  }

  Future<void> _pickCustomBgImage() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Select Background Image for Video',
      type: FileType.image,
    );
    if (res != null && res.files.single.path != null && mounted) {
      setState(() => _customBgImagePath = res.files.single.path!);
    }
  }

  Future<void> _runVideoBgRemoval() async {
    final vid = widget.activeVideoPath;
    if (vid == null || widget.isProcessing) return;
    if (_videoBgMode == 'image' && _customBgImagePath == null) {
      widget.onStatusUpdate(
        false,
        'Please pick a background image first.',
        0.0,
      );
      return;
    }

    widget.onStatusUpdate(
      true,
      'Preparing AI Video Background Removal (RVM)...',
      0.04,
    );
    try {
      final outPath = await AiToolsService.removeVideoBackground(
        vid,
        bgMode: _videoBgMode,
        qualityMode: _videoBgQuality,
        customBgImagePath: _customBgImagePath,
        onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
      );
      widget.onOutputReady(outPath);
      await widget.onVideoReady(outPath);
      widget.onStatusUpdate(
        false,
        'Video BG Removed & Added to Timeline: ${p.basename(outPath)}',
        1.0,
      );
    } catch (e) {
      if (!AiToolsService.isCancelRequested) {
        widget.onStatusUpdate(false, 'Video BG Error: $e', 0.0);
      }
    }
  }

  Future<void> _runNoiseRemoval() async {
    final vid = widget.activeVideoPath;
    if (vid == null || widget.isProcessing) return;

    widget.onStatusUpdate(true, 'Cleaning voice noise (RNNoise)...', 0.15);
    try {
      final outPath = await AiToolsService.removeVoiceNoise(
        vid,
        onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
      );
      widget.onOutputReady(outPath);
      await widget.onVideoReady(outPath);
      widget.onStatusUpdate(
        false,
        'Clean audio video ready: ${p.basename(outPath)}',
        1.0,
      );
    } catch (e) {
      if (!AiToolsService.isCancelRequested) {
        widget.onStatusUpdate(false, 'Error: $e', 0.0);
      }
    }
  }

  Future<int?> _showYtResolutionDialog() async {
    int? chosenHeight = 1080; // Default: 1080p Full HD
    return await showDialog<int?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF151E32),
          title: const Row(
            children: [
              Icon(Icons.hd_rounded, size: 18, color: Color(0xFF06B6D4)),
              SizedBox(width: 8),
              Text('Select Download Resolution',
                  style: TextStyle(fontSize: 13.5)),
            ],
          ),
          content: SizedBox(
            width: 330,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Choose maximum video quality to download:',
                  style: TextStyle(fontSize: 11.5, color: Colors.white70),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  value: chosenHeight ?? 0,
                  isDense: true,
                  dropdownColor: const Color(0xFF0F172A),
                  style: const TextStyle(fontSize: 12, color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Resolution'),
                  items: const [
                    DropdownMenuItem(
                        value: 0, child: Text('Best Available (Auto Max)')),
                    DropdownMenuItem(
                        value: 2160, child: Text('4K Ultra HD (2160p)')),
                    DropdownMenuItem(
                        value: 1440, child: Text('2K QHD (1440p)')),
                    DropdownMenuItem(
                        value: 1080,
                        child: Text('1080p Full HD (Recommended)')),
                    DropdownMenuItem(value: 720, child: Text('720p HD')),
                    DropdownMenuItem(value: 480, child: Text('480p SD')),
                    DropdownMenuItem(
                        value: 360, child: Text('360p (Data Saver)')),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => chosenHeight = (v == 0) ? null : v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, -1),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(ctx, chosenHeight ?? 0),
              icon: const Icon(Icons.download_rounded, size: 14),
              label: const Text('Download'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _downloadVideo() async {
    final url = _urlController.text.trim();
    if (url.isEmpty || widget.isProcessing) return;

    final picked = await _showYtResolutionDialog();
    if (picked == null || picked == -1) return;
    final int? maxHeight = (picked == 0) ? null : picked;
    final resLabel = maxHeight != null ? '${maxHeight}p' : 'Best Quality';

    widget.onStatusUpdate(true, 'Starting download ($resLabel)...', 0.05);
    try {
      final outPath = await AiToolsService.downloadVideoUrl(
        url,
        maxHeight: maxHeight,
        onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
      );
      widget.onOutputReady(outPath);
      await widget.onVideoReady(outPath);
      _urlController.clear();
      widget.onStatusUpdate(
        false,
        'Downloaded & Added to Timeline ($resLabel): ${p.basename(outPath)}',
        1.0,
      );
    } catch (e) {
      if (!AiToolsService.isCancelRequested) {
        widget.onStatusUpdate(false, 'Error: $e', 0.0);
      }
    }
  }

  Widget _card(String title, Widget child,
      {Color accent = const Color(0xFF06B6D4)}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: Colors.white.withAlpha(14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: accent,
            ),
          ),
          const SizedBox(height: 7),
          child,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isKokoro = _ttsEngine == 'kokoro';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 0. AI VIDEO BACKGROUND REMOVAL (Robust Video Matting — Universal Fast Offline AI)
        if (!widget.audioToolsOnly)
          _card(
          'AI Video Background Removal (RVM • Offline)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'CapCut-style flicker-free human cutout (works on any PC without admin rights).',
                style: TextStyle(fontSize: 10, color: Colors.white60),
              ),
              const SizedBox(height: 7),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: DropdownButtonFormField<String>(
                      value: _videoBgMode,
                      isDense: true,
                      isExpanded: true,
                      dropdownColor: const Color(0xFF0F172A),
                      style: const TextStyle(fontSize: 11, color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Background Style',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'green',
                          child: Text('Green Screen (Chroma Ready)'),
                        ),
                        DropdownMenuItem(
                          value: 'blur',
                          child: Text('Blur Background (DSLR)'),
                        ),
                        DropdownMenuItem(
                          value: 'black',
                          child: Text('Solid Black Studio'),
                        ),
                        DropdownMenuItem(
                          value: 'blue',
                          child: Text('Blue Screen'),
                        ),
                        DropdownMenuItem(
                          value: 'image',
                          child: Text('Custom Image Background'),
                        ),
                        DropdownMenuItem(
                          value: 'transparent',
                          child: Text('Transparent Video (.WebM)'),
                        ),
                      ],
                      onChanged: widget.isProcessing
                          ? null
                          : (v) => setState(() => _videoBgMode = v ?? 'green'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      value: _videoBgQuality,
                      isDense: true,
                      isExpanded: true,
                      dropdownColor: const Color(0xFF0F172A),
                      style: const TextStyle(fontSize: 11, color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Speed / Quality',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'fast',
                          child: Text('Fast (Balanced)'),
                        ),
                        DropdownMenuItem(
                          value: 'high',
                          child: Text('High Quality'),
                        ),
                      ],
                      onChanged: widget.isProcessing
                          ? null
                          : (v) =>
                              setState(() => _videoBgQuality = v ?? 'fast'),
                    ),
                  ),
                ],
              ),
              if (_videoBgMode == 'image') ...[
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: widget.isProcessing ? null : _pickCustomBgImage,
                  icon: const Icon(Icons.image_rounded, size: 13.5),
                  label: Text(
                    _customBgImagePath == null
                        ? 'Pick Background Photo (JPG / PNG)'
                        : p.basename(_customBgImagePath!),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10.5),
                  ),
                ),
              ],
              const SizedBox(height: 7),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF22C55E),
                  foregroundColor: Colors.black,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  minimumSize: Size.zero,
                ),
                onPressed: (widget.isProcessing ||
                        !widget.hasVideos ||
                        (_videoBgMode == 'image' &&
                            _customBgImagePath == null))
                    ? null
                    : _runVideoBgRemoval,
                icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                label: const Text(
                  'Remove Video Background (1-Click AI)',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          accent: const Color(0xFF22C55E),
        ),

        // 1. AI VOICEOVER STUDIO (Edge-TTS Urdu/Hindi + Kokoro-TTS Offline English)
        if (!widget.hideAudioTools)
          _card(
          'AI Voiceover Studio (Urdu / Hindi & Kokoro English)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(
                        child: Text(
                          'Urdu / Edge-TTS',
                          style: TextStyle(fontSize: 10.5),
                        ),
                      ),
                      selected: !isKokoro,
                      selectedColor: const Color(0xFF06B6D4),
                      onSelected: widget.isProcessing
                          ? null
                          : (_) => setState(() => _ttsEngine = 'edge'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(
                        child: Text(
                          'Kokoro (Offline EN)',
                          style: TextStyle(fontSize: 10.5),
                        ),
                      ),
                      selected: isKokoro,
                      selectedColor: const Color(0xFFA855F7),
                      onSelected: widget.isProcessing
                          ? null
                          : (_) => setState(() => _ttsEngine = 'kokoro'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              if (!isKokoro)
                DropdownButtonFormField<String>(
                  value: AiToolsService.edgeTtsVoices
                          .containsKey(_selectedEdgeVoice)
                      ? _selectedEdgeVoice
                      : 'ur-PK-AsadNeural',
                  decoration: const InputDecoration(
                    labelText: 'Voice Artist (Male / Female)',
                  ),
                  items: AiToolsService.edgeTtsVoices.entries
                      .map((e) => DropdownMenuItem(
                            value: e.key,
                            child: Text(
                              e.value,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                          ))
                      .toList(),
                  onChanged: widget.isProcessing
                      ? null
                      : (v) => setState(
                          () => _selectedEdgeVoice = v ?? 'ur-PK-AsadNeural'),
                )
              else
                DropdownButtonFormField<String>(
                  value: AiToolsService.kokoroVoices
                          .containsKey(_selectedKokoroVoice)
                      ? _selectedKokoroVoice
                      : 'am_adam',
                  decoration: const InputDecoration(
                    labelText: 'Kokoro English Voice (Local CPU)',
                  ),
                  items: AiToolsService.kokoroVoices.entries
                      .map((e) => DropdownMenuItem(
                            value: e.key,
                            child: Text(
                              e.value,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                          ))
                      .toList(),
                  onChanged: widget.isProcessing
                      ? null
                      : (v) => setState(
                          () => _selectedKokoroVoice = v ?? 'am_adam'),
                ),
              const SizedBox(height: 6),
              TextField(
                controller: _ttsController,
                maxLines: 3,
                textDirection: (!isKokoro && _selectedEdgeVoice.startsWith('ur'))
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                style: const TextStyle(fontSize: 12),
                decoration: InputDecoration(
                  labelText: isKokoro
                      ? 'English Script (Kokoro-TTS)'
                      : 'Script (Urdu / Hindi / English)',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 5),
              if (!isKokoro) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Voice Speed:', style: TextStyle(fontSize: 10.5)),
                    Text(
                      '${_edgeRatePercent >= 0 ? "+" : ""}${_edgeRatePercent.round()}%',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF06B6D4),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _edgeRatePercent,
                  min: -30,
                  max: 30,
                  divisions: 12,
                  activeColor: const Color(0xFF06B6D4),
                  onChanged: widget.isProcessing
                      ? null
                      : (v) => setState(() => _edgeRatePercent = v),
                ),
              ] else ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Kokoro Speed:',
                        style: TextStyle(fontSize: 10.5)),
                    Text(
                      '${_kokoroSpeed.toStringAsFixed(2)}x',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFA855F7),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _kokoroSpeed,
                  min: 0.7,
                  max: 1.4,
                  divisions: 14,
                  activeColor: const Color(0xFFA855F7),
                  onChanged: widget.isProcessing
                      ? null
                      : (v) => setState(() => _kokoroSpeed = v),
                ),
              ],
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  minimumSize: Size.zero,
                ),
                onPressed: widget.isProcessing ? null : _generateVoiceover,
                icon: const Icon(Icons.record_voice_over_rounded, size: 15),
                label: Text(
                  isKokoro
                      ? 'Generate Kokoro Voice & Add to Timeline'
                      : 'Generate Voiceover & Add to Timeline',
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ],
          ),
          accent: const Color(0xFFA855F7),
        ),

        // 2. AI VOICE NOISE REMOVAL (RNNoise)
        if (!widget.hideAudioTools)
          _card(
          'AI Voice Noise Removal (Offline RNNoise)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Removes fan, AC & background hiss while keeping voice crisp.',
                style: TextStyle(fontSize: 10.5, color: Colors.white60),
              ),
              const SizedBox(height: 6),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  minimumSize: Size.zero,
                ),
                onPressed: (widget.isProcessing || !widget.hasVideos)
                    ? null
                    : _runNoiseRemoval,
                icon: const Icon(Icons.graphic_eq_rounded, size: 15),
                label: const Text(
                  'Clean Active Video Audio',
                  style: TextStyle(fontSize: 11),
                ),
              ),
            ],
          ),
          accent: Colors.greenAccent,
        ),

        // 3. VIDEO DOWNLOADER (yt-dlp)
        if (!widget.audioToolsOnly)
          _card(
          'Video Downloader (YouTube / Social URL)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _urlController,
                style: const TextStyle(fontSize: 11.5),
                decoration: const InputDecoration(
                  labelText: 'Paste Video Link (MP4)',
                ),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  minimumSize: Size.zero,
                ),
                onPressed: widget.isProcessing ? null : _downloadVideo,
                icon: const Icon(Icons.download_rounded, size: 15),
                label: const Text(
                  'Download & Import to Timeline',
                  style: TextStyle(fontSize: 11),
                ),
              ),
            ],
          ),
          accent: const Color(0xFF06B6D4),
        ),
      ],
    );
  }
}
