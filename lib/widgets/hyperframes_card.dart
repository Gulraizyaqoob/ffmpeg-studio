import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import '../services/ai_tools_service.dart';
import '../services/hyperframes_service.dart';
import 'color_picker_dialog.dart';
import 'properties_panel.dart';

class HyperFramesCard extends StatefulWidget {
  final bool isProcessing;
  final String projectAspectRatio; // 'auto', '16:9', '9:16', '1:1'
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final Future<void> Function(String videoPath, bool isGreenScreen) onVideoReady;
  final void Function(String outputPath) onOutputReady;

  const HyperFramesCard({
    super.key,
    required this.isProcessing,
    required this.projectAspectRatio,
    required this.onStatusUpdate,
    required this.onVideoReady,
    required this.onOutputReady,
  });

  @override
  State<HyperFramesCard> createState() => _HyperFramesCardState();
}

class _HyperFramesCardState extends State<HyperFramesCard> {
  final TextEditingController _promptCtrl = TextEditingController();
  final TextEditingController _htmlCtrl = TextEditingController();

  HyperFramesEngineStatus? _engineStatus;
  bool _checkingEngine = true;
  bool _localBusy = false;
  double _localProgress = 0.0;
  String _localStatus = '';

  String _selectedPreset = 'intro';
  double _durationSec = 5.0;
  String _ratioMode = 'auto'; // 'auto', '16:9', '9:16', '1:1'
  int _fps = 30;
  bool _greenScreenBg = false;
  bool _useGeminiAi = true;
  bool _showHtmlEditor = false;

  static const _presets = <({
    String id,
    String label,
    IconData icon,
    String samplePrompt,
    bool defaultGreen,
    double defaultDur,
  })>[
    (
      id: 'intro',
      label: 'Intro',
      icon: Icons.movie_filter_rounded,
      samplePrompt: 'My Channel Name | Cinematic Neon Intro',
      defaultGreen: false,
      defaultDur: 5.0,
    ),
    (
      id: 'lower_third',
      label: 'Lower Third',
      icon: Icons.subtitles_rounded,
      samplePrompt: 'Gulraiz Yaqoob | Graphic Designer & Editor',
      defaultGreen: true,
      defaultDur: 5.0,
    ),
    (
      id: 'bar_chart',
      label: 'Bar Chart',
      icon: Icons.bar_chart_rounded,
      samplePrompt: 'YouTube Growth 2026 | Jan: 25, Feb: 48, Mar: 72, Apr: 95',
      defaultGreen: false,
      defaultDur: 6.0,
    ),
    (
      id: 'subscribe',
      label: 'Subscribe',
      icon: Icons.notifications_active_rounded,
      samplePrompt: 'SUBSCRIBE | Like & Hit the Bell Icon',
      defaultGreen: true,
      defaultDur: 4.0,
    ),
    (
      id: 'kinetic_text',
      label: 'Kinetic Text',
      icon: Icons.text_fields_rounded,
      samplePrompt: 'BUILD VIRAL VIDEOS FASTER WITH AI',
      defaultGreen: false,
      defaultDur: 5.0,
    ),
    (
      id: 'promo_card',
      label: '3D Promo',
      icon: Icons.view_in_ar_rounded,
      samplePrompt: 'New Collection 2026 | Flat 30% Off Today Only',
      defaultGreen: false,
      defaultDur: 6.0,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _promptCtrl.text = _presets.first.samplePrompt;
    _refreshStatus();
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    _htmlCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshStatus() async {
    if (mounted) setState(() => _checkingEngine = true);
    final st = await HyperFramesService.checkEngineStatus();
    if (mounted) {
      setState(() {
        _engineStatus = st;
        _checkingEngine = false;
      });
    }
  }

  ({int width, int height}) _resolveDimensions() {
    final effectiveRatio = _ratioMode == 'auto'
        ? (widget.projectAspectRatio == 'auto'
            ? '16:9'
            : widget.projectAspectRatio)
        : _ratioMode;
    switch (effectiveRatio) {
      case '9:16':
        return (width: 1080, height: 1920);
      case '1:1':
        return (width: 1080, height: 1080);
      case '16:9':
      default:
        return (width: 1920, height: 1080);
    }
  }

  Future<void> _handleDownloadEngine() async {
    if (_localBusy || widget.isProcessing) return;
    setState(() {
      _localBusy = true;
      _localProgress = 0.03;
      _localStatus = 'Starting HyperFrames Engine setup...';
    });
    widget.onStatusUpdate(true, 'Installing HyperFrames Engine...', 0.03);

    try {
      final st = await HyperFramesService.downloadAndInstallEngine(
        onProgress: (msg, prog) {
          if (!mounted) return;
          setState(() {
            _localStatus = msg;
            _localProgress = prog;
          });
          widget.onStatusUpdate(true, msg, prog);
        },
      );
      if (!mounted) return;
      setState(() {
        _engineStatus = st;
        _localStatus = 'HyperFrames Engine Ready Offline!';
        _localProgress = 1.0;
      });
      widget.onStatusUpdate(false, 'HyperFrames Engine Ready Offline!', 1.0);
    } catch (e) {
      if (!mounted) return;
      final cancelled = HyperFramesService.isCancelRequested;
      final msg = cancelled
          ? 'HyperFrames download cancelled.'
          : 'Engine Setup Error: $e';
      setState(() {
        _localStatus = msg;
        _localProgress = 0.0;
      });
      widget.onStatusUpdate(false, msg, 0.0);
    } finally {
      if (mounted) {
        setState(() => _localBusy = false);
      }
    }
  }

  Future<void> _handleUninstallEngine() async {
    if (_localBusy || widget.isProcessing) return;
    await HyperFramesService.uninstallEngine();
    await _refreshStatus();
    if (!mounted) return;
    setState(() {
      _localStatus = 'HyperFrames Engine removed from local cache.';
    });
    widget.onStatusUpdate(
      false,
      'HyperFrames Engine removed to free disk space.',
      0.0,
    );
  }

  Future<void> _handleGenerateAndRender({bool useCustomHtml = false}) async {
    if (_localBusy || widget.isProcessing) return;
    final ready = _engineStatus?.isFullyReady ?? HyperFramesService.isEngineInstalledSync;
    if (!ready) {
      widget.onStatusUpdate(
        false,
        'Please click "Download Engine" first to install HyperFrames.',
        0.0,
      );
      return;
    }

    final prompt = _promptCtrl.text.trim();
    if (!useCustomHtml && prompt.isEmpty) {
      widget.onStatusUpdate(
        false,
        'Enter a prompt (or pick a quick preset like Intro / Lower Third / Bar Chart).',
        0.0,
      );
      return;
    }

    final dims = _resolveDimensions();
    setState(() {
      _localBusy = true;
      _localProgress = 0.05;
      _localStatus = useCustomHtml
          ? 'Rendering edited HTML graphic...'
          : 'Creating Motion Graphics composition...';
    });
    widget.onStatusUpdate(true, _localStatus, 0.05);

    try {
      String htmlToRender;
      String genNote = 'Custom HTML';
      if (useCustomHtml && _htmlCtrl.text.trim().isNotEmpty) {
        htmlToRender = _htmlCtrl.text.trim();
      } else {
        final gen = await HyperFramesService.generateCompositionHtml(
          prompt: prompt,
          presetKind: _selectedPreset,
          durationSec: _durationSec,
          width: dims.width,
          height: dims.height,
          fps: _fps,
          greenScreenBg: _greenScreenBg,
          preferGemini: _useGeminiAi,
          onStatus: (m) {
            if (!mounted) return;
            setState(() {
              _localStatus = m;
              _localProgress = 0.12;
            });
            widget.onStatusUpdate(true, m, 0.12);
          },
        );
        htmlToRender = gen.html;
        genNote = gen.note;
        if (mounted) {
          _htmlCtrl.text = htmlToRender;
        }
      }

      final outPath = await HyperFramesService.renderHtmlToVideo(
        htmlContent: htmlToRender,
        durationSec: _durationSec,
        width: dims.width,
        height: dims.height,
        fps: _fps,
        namePrefix: 'hf_$_selectedPreset',
        onProgress: (msg, prog) {
          if (!mounted) return;
          setState(() {
            _localStatus = msg;
            _localProgress = prog;
          });
          widget.onStatusUpdate(true, msg, prog);
        },
      );

      if (!mounted) return;
      widget.onOutputReady(outPath);
      await widget.onVideoReady(outPath, _greenScreenBg);

      final doneMsg = _greenScreenBg
          ? 'HyperFrames Overlay ($genNote): ${p.basename(outPath)} — Added to V2 with Auto Chroma Key!'
          : 'HyperFrames Ready ($genNote): ${p.basename(outPath)} — Added to Timeline!';
      setState(() {
        _localStatus = doneMsg;
        _localProgress = 1.0;
      });
      widget.onStatusUpdate(false, doneMsg, 1.0);
    } catch (e) {
      if (!mounted) return;
      final cancelled = HyperFramesService.isCancelRequested;
      final errMsg = cancelled ? 'Render cancelled.' : 'HyperFrames Error: $e';
      setState(() {
        _localStatus = errMsg;
        _localProgress = 0.0;
      });
      widget.onStatusUpdate(false, errMsg, 0.0);
    } finally {
      if (mounted) {
        setState(() => _localBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final busy = _localBusy || widget.isProcessing;
    final engineReady = _engineStatus?.isFullyReady ??
        HyperFramesService.isEngineInstalledSync;
    final hasGeminiKey = AiToolsService.geminiApiKey.trim().isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: th.bgSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: const Color(0xFF10B981).withAlpha(110),
          width: 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // HEADER: HyperFrames Motion Graphics + Engine Ready Badge
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF10B981), Color(0xFF06B6D4)],
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(
                  Icons.auto_awesome_motion_rounded,
                  size: 13.5,
                  color: Colors.black,
                ),
              ),
              const SizedBox(width: 7),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'HyperFrames Motion Studio',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      'AI Intros • Lower Thirds • Bar Charts • Graphics',
                      style: TextStyle(fontSize: 9, color: Colors.white54),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: _checkingEngine
                      ? Colors.white10
                      : (engineReady
                          ? const Color(0xFF10B981).withAlpha(36)
                          : const Color(0xFFF59E0B).withAlpha(34)),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: _checkingEngine
                        ? Colors.white24
                        : (engineReady
                            ? const Color(0xFF34D399)
                            : const Color(0xFFFBBF24)),
                    width: 0.85,
                  ),
                ),
                child: Text(
                  _checkingEngine
                      ? 'Checking...'
                      : (engineReady ? 'Engine Ready' : 'Not Downloaded'),
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.bold,
                    color: _checkingEngine
                        ? Colors.white54
                        : (engineReady
                            ? const Color(0xFF6EE7B7)
                            : const Color(0xFFFDE68A)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // 1. ON-DEMAND ENGINE DOWNLOADER (Like Whisper Model Download — Keeps .exe Lightweight!)
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: th.bgInput,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: th.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      engineReady
                          ? Icons.check_circle_rounded
                          : Icons.cloud_download_rounded,
                      size: 13.5,
                      color: engineReady
                          ? const Color(0xFF34D399)
                          : const Color(0xFF38BDF8),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        engineReady
                            ? 'HyperFrames CLI + Headless Chrome ready (${_engineStatus?.nodeVersion ?? "Node 22+"})'
                            : 'On-Demand Engine (~180 MB) — downloaded once outside app build',
                        style: const TextStyle(
                          fontSize: 9.5,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                    if (engineReady && !busy)
                      Tooltip(
                        message: 'Remove downloaded HyperFrames Engine to free disk space',
                        child: InkWell(
                          onTap: _handleUninstallEngine,
                          borderRadius: BorderRadius.circular(4),
                          child: const Padding(
                            padding: EdgeInsets.all(3),
                            child: Icon(
                              Icons.delete_outline_rounded,
                              size: 13.5,
                              color: Colors.white38,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                if (!engineReady || _localBusy) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: busy ? null : _handleDownloadEngine,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF06B6D4),
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 6),
                            minimumSize: const Size(0, 28),
                          ),
                          icon: const Icon(Icons.download_rounded, size: 14),
                          label: Text(
                            _localBusy
                                ? 'Working (${(_localProgress * 100).round()}%)...'
                                : 'Download HyperFrames Engine',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      if (_localBusy) ...[
                        const SizedBox(width: 6),
                        OutlinedButton(
                          onPressed: () {
                            HyperFramesService.cancelActiveTask();
                            setState(() {
                              _localBusy = false;
                              _localStatus = 'Cancelled.';
                            });
                            widget.onStatusUpdate(false, 'Cancelled.', 0.0);
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                            side: BorderSide(
                                color: Colors.redAccent.withAlpha(140)),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 6),
                            minimumSize: const Size(0, 28),
                          ),
                          child: const Text('Stop',
                              style: TextStyle(fontSize: 10)),
                        ),
                      ],
                    ],
                  ),
                ],
                if (_localBusy && _localProgress > 0) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: _localProgress.clamp(0.02, 1.0),
                      minHeight: 4,
                      backgroundColor: Colors.white12,
                      color: const Color(0xFF10B981),
                    ),
                  ),
                ],
                if (_localStatus.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    _localStatus,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 9,
                      color: Color(0xFF67E8F9),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),

          // 2. QUICK GRAPHIC PRESETS (Intro, Lower Third, Bar Chart, Subscribe, Kinetic Text, 3D Promo)
          const Text(
            'Quick Presets:',
            style: TextStyle(
              fontSize: 9.8,
              fontWeight: FontWeight.bold,
              color: Colors.white70,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final pr in _presets)
                InkWell(
                  onTap: busy
                      ? null
                      : () {
                          setState(() {
                            _selectedPreset = pr.id;
                            _greenScreenBg = pr.defaultGreen;
                            _durationSec = pr.defaultDur;
                            _promptCtrl.text = pr.samplePrompt;
                          });
                        },
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 7, vertical: 4),
                    decoration: BoxDecoration(
                      color: _selectedPreset == pr.id
                          ? const Color(0xFF10B981).withAlpha(42)
                          : th.bgInput,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: _selectedPreset == pr.id
                            ? const Color(0xFF34D399)
                            : th.border,
                        width: _selectedPreset == pr.id ? 1.2 : 0.85,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          pr.icon,
                          size: 11.5,
                          color: _selectedPreset == pr.id
                              ? const Color(0xFF6EE7B7)
                              : Colors.white60,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          pr.label,
                          style: TextStyle(
                            fontSize: 9.2,
                            fontWeight: _selectedPreset == pr.id
                                ? FontWeight.bold
                                : FontWeight.w500,
                            color: _selectedPreset == pr.id
                                ? Colors.white
                                : Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),

          // 3. PROMPT INPUT (English OR Urdu)
          TextField(
            controller: _promptCtrl,
            enabled: !busy,
            maxLines: 3,
            style: const TextStyle(fontSize: 11, color: Colors.white),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: th.bgInput,
              labelText: 'Motion Graphic Prompt (English / Urdu)',
              hintText:
                  'e.g. Neon gold intro for "Gulraiz Studio" or Lower Third with name & role...',
              hintStyle: const TextStyle(fontSize: 9.8, color: Colors.white38),
              alignLabelWithHint: true,
              contentPadding: const EdgeInsets.all(8),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(7),
                borderSide: BorderSide(color: th.border),
              ),
            ),
          ),
          const SizedBox(height: 7),

          // 4. SETTINGS ROW: Duration | Aspect Ratio | FPS
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<double>(
                  value: _durationSec,
                  isDense: true,
                  dropdownColor: const Color(0xFF0F172A),
                  style: const TextStyle(fontSize: 10.5, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Duration',
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                  ),
                  items: const [
                    DropdownMenuItem(value: 3.0, child: Text('3 sec')),
                    DropdownMenuItem(value: 4.0, child: Text('4 sec')),
                    DropdownMenuItem(value: 5.0, child: Text('5 sec')),
                    DropdownMenuItem(value: 6.0, child: Text('6 sec')),
                    DropdownMenuItem(value: 8.0, child: Text('8 sec')),
                    DropdownMenuItem(value: 10.0, child: Text('10 sec')),
                    DropdownMenuItem(value: 15.0, child: Text('15 sec')),
                  ],
                  onChanged: busy
                      ? null
                      : (v) => setState(() => _durationSec = v ?? 5.0),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _ratioMode,
                  isDense: true,
                  dropdownColor: const Color(0xFF0F172A),
                  style: const TextStyle(fontSize: 10.5, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Ratio',
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'auto', child: Text('Match Seq')),
                    DropdownMenuItem(value: '16:9', child: Text('16:9 HD')),
                    DropdownMenuItem(value: '9:16', child: Text('9:16 Reels')),
                    DropdownMenuItem(value: '1:1', child: Text('1:1 Square')),
                  ],
                  onChanged: busy
                      ? null
                      : (v) => setState(() => _ratioMode = v ?? 'auto'),
                ),
              ),
              const SizedBox(width: 5),
              SizedBox(
                width: 72,
                child: DropdownButtonFormField<int>(
                  value: _fps,
                  isDense: true,
                  dropdownColor: const Color(0xFF0F172A),
                  style: const TextStyle(fontSize: 10.5, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'FPS',
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  ),
                  items: const [
                    DropdownMenuItem(value: 30, child: Text('30')),
                    DropdownMenuItem(value: 60, child: Text('60')),
                  ],
                  onChanged: busy
                      ? null
                      : (v) => setState(() => _fps = v ?? 30),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // 5. TOGGLES: Green Screen Overlay + Gemini AI Code Gen
          Row(
            children: [
              Expanded(
                child: Tooltip(
                  message:
                      'Auto-places on V2 above your video with Chroma Key (#00FF00) turned ON automatically!',
                  child: InkWell(
                    onTap: busy
                        ? null
                        : () =>
                            setState(() => _greenScreenBg = !_greenScreenBg),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 5),
                      decoration: BoxDecoration(
                        color: _greenScreenBg
                            ? const Color(0xFF22C55E).withAlpha(34)
                            : th.bgInput,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: _greenScreenBg
                              ? const Color(0xFF4ADE80)
                              : th.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _greenScreenBg
                                ? Icons.check_box_rounded
                                : Icons.check_box_outline_blank_rounded,
                            size: 13,
                            color: _greenScreenBg
                                ? const Color(0xFF4ADE80)
                                : Colors.white54,
                          ),
                          const SizedBox(width: 4),
                          const Expanded(
                            child: Text(
                              'Auto V2 + Key',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.3,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Tooltip(
                  message: hasGeminiKey
                      ? 'Uses your Gemini API key to write custom animated HTML/CSS'
                      : 'No Gemini Key set — will use Built-in Pro Offline Templates (set key in Text tab for full AI)',
                  child: InkWell(
                    onTap: busy
                        ? null
                        : () => setState(() => _useGeminiAi = !_useGeminiAi),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 5),
                      decoration: BoxDecoration(
                        color: (_useGeminiAi && hasGeminiKey)
                            ? const Color(0xFFA855F7).withAlpha(34)
                            : th.bgInput,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: (_useGeminiAi && hasGeminiKey)
                              ? const Color(0xFFC084FC)
                              : th.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            (_useGeminiAi && hasGeminiKey)
                                ? Icons.auto_awesome_rounded
                                : Icons.widgets_rounded,
                            size: 13,
                            color: (_useGeminiAi && hasGeminiKey)
                                ? const Color(0xFFD8B4FE)
                                : Colors.white54,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              (_useGeminiAi && hasGeminiKey)
                                  ? 'Gemini AI'
                                  : 'Offline Tpl',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 9.3,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // 6. PRIMARY GENERATE & RENDER BUTTON
          ElevatedButton.icon(
            onPressed: (!engineReady || busy)
                ? null
                : () => _handleGenerateAndRender(useCustomHtml: false),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 9),
              minimumSize: const Size(0, 34),
            ),
            icon: Icon(
              _localBusy
                  ? Icons.hourglass_top_rounded
                  : Icons.auto_awesome_motion_rounded,
              size: 15,
            ),
            label: Text(
              engineReady
                  ? (_localBusy
                      ? 'Rendering (${(_localProgress * 100).round()}%)...'
                      : 'Generate Graphic & Add to Timeline')
                  : 'Download Engine Above to Generate',
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),

          // 7. OPTIONAL EXPANDABLE HTML EDITOR (Power Users can tweak & re-render!)
          if (_htmlCtrl.text.isNotEmpty || _showHtmlEditor) ...[
            const SizedBox(height: 6),
            InkWell(
              onTap: () => setState(() => _showHtmlEditor = !_showHtmlEditor),
              child: Row(
                children: [
                  const Icon(Icons.code_rounded,
                      size: 12.5, color: Colors.white54),
                  const SizedBox(width: 4),
                  Text(
                    _showHtmlEditor
                        ? 'Hide Generated HTML Code'
                        : 'Edit Generated HTML Code (Advanced)',
                    style:
                        const TextStyle(fontSize: 9.2, color: Colors.white54),
                  ),
                  const Spacer(),
                  Icon(
                    _showHtmlEditor
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 14,
                    color: Colors.white54,
                  ),
                ],
              ),
            ),
            if (_showHtmlEditor) ...[
              const SizedBox(height: 4),
              TextField(
                controller: _htmlCtrl,
                enabled: !busy,
                maxLines: 6,
                style: const TextStyle(
                  fontSize: 9.5,
                  fontFamily: 'Consolas',
                  color: Color(0xFFA5F3FC),
                ),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: const Color(0xFF070B14),
                  contentPadding: const EdgeInsets.all(7),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: BorderSide(color: th.border),
                  ),
                ),
              ),
              const SizedBox(height: 5),
              OutlinedButton.icon(
                onPressed: (!engineReady || busy || _htmlCtrl.text.trim().isEmpty)
                    ? null
                    : () => _handleGenerateAndRender(useCustomHtml: true),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF22D3EE),
                  side: BorderSide(
                      color: const Color(0xFF06B6D4).withAlpha(140)),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  minimumSize: const Size(0, 28),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 13.5),
                label: const Text(
                  'Re-Render Edited HTML',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
