import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import '../services/ai_tools_service.dart';
import '../services/piper_tts_service.dart';
import '../services/tool_command_registry.dart';
import 'color_picker_dialog.dart';
import 'collapsible_tool_card.dart';
import 'piper_voice_manager_dialog.dart';
import 'rea_video_panel.dart';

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
  final ReaApplyStyleCallback? onApplyReaStyle;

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
    this.onApplyReaStyle,
  });

  @override
  State<AiToolsTab> createState() => _AiToolsTabState();
}

class _AiToolsTabState extends State<AiToolsTab> {
  final _ttsController = TextEditingController();
  final _urlController = TextEditingController();

  // Edge is the default; Kokoro and Piper remain opt-in offline engines.
  String _ttsEngine = 'edge';
  String _selectedEdgeVoice = 'ur-PK-AsadNeural';
  String _selectedKokoroVoice = 'am_adam';
  String _selectedPiperVoice = 'en_US-lessac-medium';
  List<PiperVoice> _installedPiperVoices = const [];
  double _edgeRatePercent = 0.0; // -30% to +30%
  double _kokoroSpeed = 1.0; // 0.7x to 1.4x
  double _piperLengthScale = 1.0;
  double _piperNoiseScale = 0.667;
  double _piperSentenceSilence = 0.2;

  // Video Background Removal (RVM MobileNetV3) state
  String _videoBgMode = 'green'; // green, blur, black, blue, image, transparent, original
  String _videoBgQuality = 'fast'; // fast, high
  String? _customBgImagePath;
  bool _videoOutlineEnabled = false;
  double _videoOutlineWidth = 8.0; // 2..24 px
  Color _videoOutlineColor = const Color(0xFFFFFFFF);
  String _videoOutlineStyle = 'solid'; // 'solid' | 'glow' | 'double'

  static const List<({String label, Color color})> _outlineColorPresets = [
    (label: 'White', color: Color(0xFFFFFFFF)),
    (label: 'Yellow', color: Color(0xFFFACC15)),
    (label: 'Cyan', color: Color(0xFF22D3EE)),
    (label: 'Red', color: Color(0xFFEF4444)),
    (label: 'Purple', color: Color(0xFFA855F7)),
    (label: 'Green', color: Color(0xFF4ADE80)),
  ];

  static String _colorToHex(Color c) {
    final v = c.value & 0xFFFFFF;
    return '#${v.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  @override
  void initState() {
    super.initState();
    _loadPiperVoices();
  }

  Future<void> _loadPiperVoices() async {
    try {
      final voices = await PiperTtsService.installedVoices();
      if (!mounted) return;
      setState(() {
        _installedPiperVoices = voices;
        if (!voices.any((voice) => voice.id == _selectedPiperVoice) &&
            voices.isNotEmpty) {
          _selectedPiperVoice = voices.first.id;
        }
      });
    } catch (error) {
      if (mounted) {
        widget.onStatusUpdate(false, 'Piper voice scan failed: $error', 0.0);
      }
    }
  }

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
          : (_ttsEngine == 'piper'
              ? 'Starting Piper Offline TTS ($_selectedPiperVoice)...'
              : 'Starting Voiceover ($_selectedEdgeVoice)...'),
      0.08,
    );

    try {
      final String outPath;
      if (_ttsEngine == 'kokoro') {
        outPath = await AiToolsService.generateKokoroVoiceover(
          text: text,
          voiceId: _selectedKokoroVoice,
          speed: _kokoroSpeed,
          onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
        );
      } else if (_ttsEngine == 'piper') {
        outPath = await PiperTtsService.synthesize(
          text: text,
          voiceId: _selectedPiperVoice,
          lengthScale: _piperLengthScale,
          noiseScale: _piperNoiseScale,
          sentenceSilence: _piperSentenceSilence,
          onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
        );
      } else {
        outPath = await AiToolsService.generateEdgeVoiceover(
          text: text,
          voiceId: _selectedEdgeVoice,
          ratePercent: _edgeRatePercent,
          onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
        );
      }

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
            width: 138,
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
              onChanged: widget.isProcessing
                  ? null
                  : (next) => onChanged(next),
              activeColor: const Color(0xFF22C55E),
            ),
          ),
        ],
      );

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
        outlineEnabled: _videoOutlineEnabled,
        outlineWidth: _videoOutlineWidth.round(),
        outlineColorHex: _colorToHex(_videoOutlineColor),
        outlineStyle: _videoOutlineStyle,
        onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
      );
      widget.onOutputReady(outPath);
      await widget.onVideoReady(outPath);
      widget.onStatusUpdate(
        false,
        _videoOutlineEnabled
            ? 'Video BG Removed + Subject Outline Added: ${p.basename(outPath)}'
            : 'Video BG Removed & Added to Timeline: ${p.basename(outPath)}',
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
    return CollapsibleToolCard(
      commandId: ToolCommandRegistry.idFromTitle(title),
      title: title,
      category: 'AI',
      accent: accent,
      icon: Icons.auto_awesome_rounded,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isKokoro = _ttsEngine == 'kokoro';
    final isPiper = _ttsEngine == 'piper';
    final isEdge = _ttsEngine == 'edge';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.audioToolsOnly && !widget.hideAudioTools)
          const PinnedFavoritesSection(tabIndex: 7),
        // 0. REA VIDEO — Reference Video Reverse-Engineer (Style Blueprints)
        if (!widget.audioToolsOnly)
          _card(
            'REA Video (Reference Video Reverse-Engineer)',
            ReaVideoPanel(
              isProcessing: widget.isProcessing,
              onStatusUpdate: widget.onStatusUpdate,
              onApplyStyle: widget.onApplyReaStyle ??
                  (plan, rawClipPaths) async {
                    widget.onStatusUpdate(
                      false,
                      'REA style apply is not available in this tab.',
                      0.0,
                    );
                  },
            ),
            accent: const Color(0xFFF97316),
          ),
        // 0b. AI VIDEO BACKGROUND REMOVAL (Robust Video Matting — Universal Fast Offline AI)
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
                        DropdownMenuItem(
                          value: 'original',
                          child: Text('Keep Original BG + Subject Outline'),
                        ),
                      ],
                      onChanged: widget.isProcessing
                          ? null
                          : (v) {
                              final nextMode = v ?? 'green';
                              setState(() {
                                _videoBgMode = nextMode;
                                if (nextMode == 'original') {
                                  _videoOutlineEnabled = true;
                                }
                              });
                            },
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
              // Subject Cutout Outline / Sticker Border (White / Yellow / Glow)
              StudioCompactToggle(
                label: 'Subject Cutout Outline (White / Yellow Border)',
                value: _videoOutlineEnabled,
                activeColor: const Color(0xFFFACC15),
                boxed: true,
                onChanged: widget.isProcessing
                    ? (_) {}
                    : (v) => setState(() => _videoOutlineEnabled = v),
              ),
              if (_videoOutlineEnabled) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF111C33),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: _videoOutlineColor.withAlpha(110),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: DropdownButtonFormField<String>(
                              value: _videoOutlineStyle,
                              isDense: true,
                              isExpanded: true,
                              dropdownColor: const Color(0xFF0F172A),
                              style: const TextStyle(
                                  fontSize: 10.5, color: Colors.white),
                              decoration: const InputDecoration(
                                labelText: 'Outline Style',
                                isDense: true,
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 'solid',
                                  child: Text('Solid Sticker Border'),
                                ),
                                DropdownMenuItem(
                                  value: 'glow',
                                  child: Text('Soft Neon Glow'),
                                ),
                                DropdownMenuItem(
                                  value: 'double',
                                  child: Text('Border + Outer Glow'),
                                ),
                              ],
                              onChanged: widget.isProcessing
                                  ? null
                                  : (v) => setState(
                                        () => _videoOutlineStyle = v ?? 'solid',
                                      ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 2,
                            child: StudioColorSwatchButton(
                              label: 'Custom',
                              color: _videoOutlineColor,
                              onColorPicked: (c) =>
                                  setState(() => _videoOutlineColor = c),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          for (final pCol in _outlineColorPresets)
                            InkWell(
                              onTap: widget.isProcessing
                                  ? null
                                  : () => setState(
                                      () => _videoOutlineColor = pCol.color),
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: _videoOutlineColor.value ==
                                          pCol.color.value
                                      ? pCol.color.withAlpha(48)
                                      : const Color(0xFF0B1120),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: _videoOutlineColor.value ==
                                            pCol.color.value
                                        ? pCol.color
                                        : Colors.white24,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 9,
                                      height: 9,
                                      decoration: BoxDecoration(
                                        color: pCol.color,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.black45,
                                          width: 0.7,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      pCol.label,
                                      style: const TextStyle(
                                        fontSize: 9.5,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Text(
                            'Border Size: ${_videoOutlineWidth.round()}px',
                            style: const TextStyle(
                                fontSize: 10, color: Colors.white70),
                          ),
                          Expanded(
                            child: Slider(
                              value: _videoOutlineWidth,
                              min: 2.0,
                              max: 24.0,
                              divisions: 22,
                              activeColor: _videoOutlineColor,
                              onChanged: widget.isProcessing
                                  ? null
                                  : (v) =>
                                      setState(() => _videoOutlineWidth = v),
                            ),
                          ),
                        ],
                      ),
                    ],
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
                label: Text(
                  _videoOutlineEnabled
                      ? 'Remove BG + Add Subject Outline (1-Click AI)'
                      : 'Remove Video Background (1-Click AI)',
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          accent: const Color(0xFF22C55E),
        ),

        // 1. AI VOICEOVER STUDIO (Edge, Kokoro and Piper)
        if (!widget.hideAudioTools)
          _card(
          'AI Voiceover Studio (Edge • Kokoro • Piper Offline)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: const Text('Edge TTS',
                          style: TextStyle(fontSize: 10)),
                      selected: isEdge,
                      selectedColor: const Color(0xFF06B6D4),
                      onSelected: widget.isProcessing
                          ? null
                          : (_) => setState(() => _ttsEngine = 'edge'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: ChoiceChip(
                      label: const Text('Kokoro',
                          style: TextStyle(fontSize: 10)),
                      selected: isKokoro,
                      selectedColor: const Color(0xFFA855F7),
                      onSelected: widget.isProcessing
                          ? null
                          : (_) => setState(() => _ttsEngine = 'kokoro'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: ChoiceChip(
                      label: const Text('Piper Offline',
                          style: TextStyle(fontSize: 10)),
                      selected: isPiper,
                      selectedColor: const Color(0xFF22C55E),
                      onSelected: widget.isProcessing
                          ? null
                          : (_) => setState(() => _ttsEngine = 'piper'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              if (isEdge)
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
              else if (isKokoro)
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
              if (isPiper) ...[
                Row(
                  children: [
                    Expanded(
                      child: _installedPiperVoices.isEmpty
                          ? const Text(
                              'Download or import a Piper voice to continue.',
                              style: TextStyle(
                                  fontSize: 10.5, color: Colors.orangeAccent),
                            )
                          : DropdownButtonFormField<String>(
                              value: _installedPiperVoices.any((voice) =>
                                      voice.id == _selectedPiperVoice)
                                  ? _selectedPiperVoice
                                  : _installedPiperVoices.first.id,
                              decoration: const InputDecoration(
                                labelText: 'Installed Piper Voice',
                              ),
                              items: _installedPiperVoices
                                  .map((voice) => DropdownMenuItem(
                                        value: voice.id,
                                        child: Text(
                                          '${voice.name} • ${voice.language}',
                                          overflow: TextOverflow.ellipsis,
                                          style:
                                              const TextStyle(fontSize: 11),
                                        ),
                                      ))
                                  .toList(),
                              onChanged: widget.isProcessing
                                  ? null
                                  : (value) {
                                      if (value != null) {
                                        setState(
                                            () => _selectedPiperVoice = value);
                                      }
                                    },
                            ),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      onPressed: widget.isProcessing
                          ? null
                          : () async {
                              await showPiperVoiceManagerDialog(context);
                              await _loadPiperVoices();
                            },
                      icon: const Icon(Icons.settings_voice_rounded, size: 14),
                      label: const Text('Manage',
                          style: TextStyle(fontSize: 10)),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 6),
              TextField(
                controller: _ttsController,
                maxLines: 3,
                textDirection: (isEdge && _selectedEdgeVoice.startsWith('ur'))
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                style: const TextStyle(fontSize: 12),
                decoration: InputDecoration(
                  labelText: isKokoro
                      ? 'English Script (Kokoro)'
                      : (isPiper
                          ? 'Script (Piper Offline)'
                          : 'Script (Urdu / Hindi / English)'),
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 5),
              if (isEdge) ...[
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
              ] else if (isKokoro) ...[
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
              ] else ...[
                _piperSlider(
                  'Length scale',
                  _piperLengthScale,
                  0.6,
                  1.6,
                  (value) => setState(() => _piperLengthScale = value),
                ),
                _piperSlider(
                  'Expressiveness / noise',
                  _piperNoiseScale,
                  0.0,
                  1.2,
                  (value) => setState(() => _piperNoiseScale = value),
                ),
                _piperSlider(
                  'Sentence pause',
                  _piperSentenceSilence,
                  0.0,
                  1.0,
                  (value) => setState(() => _piperSentenceSilence = value),
                  suffix: ' s',
                ),
              ],
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  minimumSize: Size.zero,
                ),
                onPressed: widget.isProcessing ||
                        (isPiper && _installedPiperVoices.isEmpty)
                    ? null
                    : _generateVoiceover,
                icon: const Icon(Icons.record_voice_over_rounded, size: 15),
                label: Text(
                  isKokoro
                      ? 'Generate Kokoro Voice & Add to Timeline'
                      : (isPiper
                          ? 'Generate Piper Voice & Add to Timeline'
                          : 'Generate Voiceover & Add to Timeline'),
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
