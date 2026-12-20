import 'dart:math' as math;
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
  final String? activeVideoPath;
  final double activeVideoDurationSec;
  final List<CaptionItem> existingCaptions;
  final Future<List<CaptionItem>> Function()? onEnsureTranscript;
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final Future<void> Function(String videoPath, bool isGreenScreen) onVideoReady;
  final Future<void> Function(List<String> videoPaths, bool autoTransitions)?
      onMultiVideosReady;
  final Future<void> Function(
    List<({String path, double startSec, double endSec, String title})> brolls,
  )? onAutoBRollsReady;
  final void Function(String outputPath) onOutputReady;

  const HyperFramesCard({
    super.key,
    required this.isProcessing,
    required this.projectAspectRatio,
    this.activeVideoPath,
    this.activeVideoDurationSec = 60.0,
    this.existingCaptions = const [],
    this.onEnsureTranscript,
    required this.onStatusUpdate,
    required this.onVideoReady,
    this.onMultiVideosReady,
    this.onAutoBRollsReady,
    required this.onOutputReady,
  });

  @override
  State<HyperFramesCard> createState() => _HyperFramesCardState();
}

class _HyperFramesCardState extends State<HyperFramesCard> {
  final TextEditingController _promptCtrl = TextEditingController();
  final TextEditingController _htmlCtrl = TextEditingController();
  final TextEditingController _storyPromptCtrl = TextEditingController();
  final TextEditingController _storyIdeaCtrl = TextEditingController();
  final TextEditingController _geminiKeyCtrl = TextEditingController();
  final TextEditingController _customUrlCtrl = TextEditingController();
  final TextEditingController _customKeyCtrl = TextEditingController();
  final TextEditingController _customModelCtrl = TextEditingController();
  bool _showProSettings = false;

  HyperFramesEngineStatus? _engineStatus;
  bool _checkingEngine = true;
  bool _localBusy = false;
  double _localProgress = 0.0;
  String _localStatus = '';

  // Mode: 'graphic' (Motion Templates & Graphics) | 'cartoon' (1-Min Auto Multi-Scene 2D Cartoon)
  String _studioMode = 'graphic';

  // Shared Render Settings (FPS 24 / 30 / 60 works in BOTH modes!)
  String _ratioMode = 'auto'; // 'auto', '16:9', '9:16', '1:1'
  int _fps = 30; // 24, 30, 60

  // 492+ Templates Library + CLI Discovered Templates state
  List<HyperFramesTemplateItem> _cliTemplates = const [];
  String _selectedCategoryId = 'intros';
  late HyperFramesTemplateItem _selectedTemplate;
  double _durationSec = 5.0;
  bool _greenScreenBg = false;
  bool _useGeminiRemix = false; // false = Exact Selected Template (Instant), true = Gemini AI Remix
  bool _showHtmlEditor = false;

  // 1-Minute Auto Multi-Scene 2D Cartoon state
  String _cartoonArtStyle = 'flat_vector';
  int _cartoonSceneCount = 8; // 6, 7, 8
  double _cartoonTotalSec = 60.0; // 30, 45, 60, 90
  bool _cartoonIncludeCaptions = true;
  bool _cartoonAutoTransitions = true;
  bool _cartoonUseGeminiAi = true;
  CartoonStoryboardPlan? _activeStoryboard;

  // In-App AI Story Writer state (inside 2D Cartoon tab!)
  String _storyWriteLang = 'English';
  String _storyWriteGenre = 'Inspirational';

  // Auto B-Roll Director state (Reads existing C1 transcript or auto-transcribes via Whisper!)
  String _brollDensity = 'balanced'; // 'low', 'balanced', 'high'
  bool _brollPreferTemplates = true; // Smartly reuse existing 492+ built-in & CLI templates first!
  bool _brollAiCustomHtml = false; // false = Crisp Flat Pro Engine (Fast), true = AI Custom GSAP HTML
  BRollDirectorPlan? _activeBRollPlan;

  static const String _sampleCartoonStory =
      'A young graphic designer works late at night on his laptop with a steaming cup of chai. Suddenly, an urgent client revision alert flashes on screen. He pauses to think, and a glowing breakthrough idea sparks above his head. With full focus, he starts crafting bold colors and smooth animations. As morning light rises, his new cartoon scene comes alive. He adds cinematic transitions in his motion studio. The video goes viral and he celebrates his big milestone with a golden trophy. Consistency and creativity always win in the end.';

  List<HyperFramesTemplateItem> get _allTemplates => [
        ..._cliTemplates,
        ...HyperFramesService.builtInTemplates,
      ];

  List<HyperFramesTemplateItem> _templatesForCategory(String catId) {
    final all = _allTemplates;
    if (catId == 'all') return all;
    return all.where((t) => t.categoryId == catId).toList();
  }

  @override
  void initState() {
    super.initState();
    AiToolsService.loadGeminiSettings();
    HyperFramesService.loadProSettings();
    _geminiKeyCtrl.text = AiToolsService.geminiApiKey;
    _customUrlCtrl.text = HyperFramesService.customEndpointUrl;
    _customKeyCtrl.text = HyperFramesService.customEndpointApiKey;
    _customModelCtrl.text = HyperFramesService.customEndpointModel;
    _selectedTemplate = HyperFramesService.builtInTemplates.first;
    _selectedCategoryId = _selectedTemplate.categoryId;
    _durationSec = _selectedTemplate.defaultDurationSec;
    _greenScreenBg = _selectedTemplate.defaultGreenScreen;
    _promptCtrl.text = _selectedTemplate.samplePrompt;
    _storyPromptCtrl.text = _sampleCartoonStory;
    _refreshStatus();
    _scanCliTemplates();
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    _htmlCtrl.dispose();
    _storyPromptCtrl.dispose();
    _storyIdeaCtrl.dispose();
    _geminiKeyCtrl.dispose();
    _customUrlCtrl.dispose();
    _customKeyCtrl.dispose();
    _customModelCtrl.dispose();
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

  Future<void> _scanCliTemplates() async {
    final cli = await HyperFramesService.discoverCliInstalledTemplates();
    if (mounted) {
      setState(() => _cliTemplates = cli);
    }
  }

  Color _parseHex(String hex, {Color fallback = const Color(0xFF22D3EE)}) {
    final cleaned = hex.replaceAll('#', '').trim();
    if (cleaned.length == 6) {
      final val = int.tryParse('FF$cleaned', radix: 16);
      if (val != null) return Color(val);
    }
    return fallback;
  }

  void _applyTemplateSelection(
    HyperFramesTemplateItem tpl, {
    bool updatePrompt = true,
  }) {
    setState(() {
      _selectedTemplate = tpl;
      if (_selectedCategoryId != 'all') {
        _selectedCategoryId = tpl.categoryId;
      }
      _greenScreenBg = tpl.defaultGreenScreen;
      _durationSec = tpl.defaultDurationSec;
      if (updatePrompt) {
        _promptCtrl.text = tpl.samplePrompt;
      }
    });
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
      await _scanCliTemplates();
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
    await _scanCliTemplates();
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
    final ready =
        _engineStatus?.isFullyReady ?? HyperFramesService.isEngineInstalledSync;
    if (!ready) {
      widget.onStatusUpdate(
        false,
        'Please click "Download HyperFrames Engine" above first.',
        0.0,
      );
      return;
    }

    final prompt = _promptCtrl.text.trim();
    final dims = _resolveDimensions();
    setState(() {
      _localBusy = true;
      _localProgress = 0.05;
      _localStatus = useCustomHtml
          ? 'Rendering edited HTML graphic ($_fps FPS)...'
          : 'Preparing "${_selectedTemplate.name}" ($_fps FPS)...';
    });
    widget.onStatusUpdate(true, _localStatus, 0.05);

    try {
      String htmlToRender;
      String genNote = 'Custom HTML';
      if (useCustomHtml && _htmlCtrl.text.trim().isNotEmpty) {
        htmlToRender = _htmlCtrl.text.trim();
      } else {
        final gen = await HyperFramesService.generateCompositionHtml(
          prompt: prompt.isNotEmpty ? prompt : _selectedTemplate.samplePrompt,
          presetKind: _selectedTemplate.layoutEngine,
          template: _selectedTemplate,
          durationSec: _durationSec,
          width: dims.width,
          height: dims.height,
          fps: _fps,
          greenScreenBg: _greenScreenBg,
          preferGemini: _useGeminiRemix,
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
        namePrefix: 'hf_${_selectedTemplate.layoutEngine}',
        removeGreenScreen: _greenScreenBg,
        onProgress: (msg, prog) {
          if (!mounted) return;
          setState(() {
            _localStatus = msg;
            _localProgress = prog;
          });
          widget.onStatusUpdate(true, msg, prog);
        },
      );

      final doneMsg = _greenScreenBg
          ? 'Transparent Overlay Ready ($genNote • $_fps FPS): ${p.basename(outPath)} — Green Screen Auto-Removed!'
          : 'HyperFrames Ready ($genNote • $_fps FPS): ${p.basename(outPath)} — Added to Timeline!';
      if (mounted) {
        setState(() {
          _localStatus = doneMsg;
          _localProgress = 1.0;
          _localBusy = false;
        });
      }
      widget.onStatusUpdate(false, doneMsg, 1.0);
      widget.onOutputReady(outPath);
      await widget.onVideoReady(outPath, _greenScreenBg);
    } catch (e) {
      final cancelled = HyperFramesService.isCancelRequested;
      final errMsg = cancelled ? 'Render cancelled.' : 'HyperFrames Error: $e';
      if (mounted) {
        setState(() {
          _localStatus = errMsg;
          _localProgress = 0.0;
        });
      }
      widget.onStatusUpdate(false, errMsg, 0.0);
    } finally {
      if (mounted) {
        setState(() => _localBusy = false);
      }
    }
  }

  /// Opens the Full Searchable 492+ HyperFrames Templates Gallery Dialog
  Future<void> _openTemplatesGalleryDialog() async {
    final searchCtrl = TextEditingController();
    String query = '';
    String catFilter = _selectedCategoryId;
    bool onlyGreen = false;

    final result = await showDialog<({HyperFramesTemplateItem tpl, bool renderNow})?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final all = _allTemplates;
          final q = query.trim().toLowerCase();
          final filtered = all.where((t) {
            if (catFilter != 'all' && t.categoryId != catFilter) return false;
            if (onlyGreen && !t.defaultGreenScreen) return false;
            if (q.isNotEmpty) {
              return t.name.toLowerCase().contains(q) ||
                  t.categoryLabel.toLowerCase().contains(q) ||
                  t.themeName.toLowerCase().contains(q) ||
                  t.animStyle.toLowerCase().contains(q);
            }
            return true;
          }).toList();

          return AlertDialog(
            backgroundColor: const Color(0xFF0F172A),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: const Color(0xFF10B981).withAlpha(110)),
            ),
            titlePadding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
            contentPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            title: Row(
              children: [
                const Icon(Icons.grid_view_rounded,
                    size: 18, color: Color(0xFF34D399)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'HyperFrames Templates Library (${all.length} Templates)',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        '${HyperFramesService.builtInTemplates.length} Built-in Pro Motion Templates + ${_cliTemplates.length} CLI Local Templates',
                        style: const TextStyle(
                            fontSize: 9.5, color: Colors.white54),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () async {
                    await _scanCliTemplates();
                    setD(() {});
                  },
                  icon: const Icon(Icons.refresh_rounded,
                      size: 14, color: Color(0xFF38BDF8)),
                  label: const Text(
                    'Rescan CLI',
                    style: TextStyle(fontSize: 10, color: Color(0xFF38BDF8)),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.pop(ctx, null),
                  icon: const Icon(Icons.close_rounded,
                      size: 18, color: Colors.white70),
                ),
              ],
            ),
            content: SizedBox(
              width: 720,
              height: 500,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Search + Green Screen filter row
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 34,
                          child: TextField(
                            controller: searchCtrl,
                            autofocus: true,
                            style: const TextStyle(
                                fontSize: 11.5, color: Colors.white),
                            decoration: InputDecoration(
                              isDense: true,
                              filled: true,
                              fillColor: const Color(0xFF070B14),
                              hintText:
                                  'Search 492+ templates (e.g. gold, neon, lower third, subscribe, chart, timer, news, stinger)...',
                              hintStyle: const TextStyle(
                                  fontSize: 10.5, color: Colors.white38),
                              prefixIcon: const Icon(Icons.search_rounded,
                                  size: 16, color: Colors.white54),
                              suffixIcon: query.isNotEmpty
                                  ? IconButton(
                                      padding: EdgeInsets.zero,
                                      icon: const Icon(Icons.close_rounded,
                                          size: 15),
                                      onPressed: () {
                                        searchCtrl.clear();
                                        setD(() => query = '');
                                      },
                                    )
                                  : null,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(7),
                                borderSide:
                                    BorderSide(color: Colors.white.withAlpha(35)),
                              ),
                            ),
                            onChanged: (v) => setD(() => query = v),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: () => setD(() => onlyGreen = !onlyGreen),
                        borderRadius: BorderRadius.circular(7),
                        child: Container(
                          height: 34,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: onlyGreen
                                ? const Color(0xFF22C55E).withAlpha(42)
                                : const Color(0xFF070B14),
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: onlyGreen
                                  ? const Color(0xFF4ADE80)
                                  : Colors.white24,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                onlyGreen
                                    ? Icons.check_box_rounded
                                    : Icons.check_box_outline_blank_rounded,
                                size: 14,
                                color: onlyGreen
                                    ? const Color(0xFF4ADE80)
                                    : Colors.white54,
                              ),
                              const SizedBox(width: 5),
                              const Text(
                                'Overlay / Green Screen',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Category Filter Chips
                  SizedBox(
                    height: 30,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final cat in HyperFramesService.templateCategories)
                          () {
                            final cnt = cat.id == 'all'
                                ? all.length
                                : all.where((t) => t.categoryId == cat.id).length;
                            if (cat.id == 'cli_official' && cnt == 0) {
                              return const SizedBox.shrink();
                            }
                            final active = catFilter == cat.id;
                            return Padding(
                              padding: const EdgeInsets.only(right: 5),
                              child: InkWell(
                                onTap: () => setD(() => catFilter = cat.id),
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? const Color(0xFF10B981).withAlpha(42)
                                        : const Color(0xFF151E32),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: active
                                          ? const Color(0xFF34D399)
                                          : Colors.white12,
                                      width: active ? 1.2 : 0.9,
                                    ),
                                  ),
                                  child: Text(
                                    '${cat.label} ($cnt)',
                                    style: TextStyle(
                                      fontSize: 9.8,
                                      fontWeight: active
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                      color: active
                                          ? const Color(0xFF6EE7B7)
                                          : Colors.white70,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }(),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Template Cards Grid
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Text(
                              'No templates match "$query"',
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.white54),
                            ),
                          )
                        : GridView.builder(
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 8,
                              childAspectRatio: 1.85,
                            ),
                            itemCount: filtered.length,
                            itemBuilder: (c, idx) {
                              final t = filtered[idx];
                              final isSel = t.id == _selectedTemplate.id;
                              final acCol = _parseHex(t.accentHex);
                              final bgTop = _parseHex(t.bgTopHex,
                                  fallback: const Color(0xFF0F172A));
                              final bgBot = _parseHex(t.bgBotHex,
                                  fallback: const Color(0xFF04060C));

                              return InkWell(
                                onTap: () => Navigator.pop(
                                  ctx,
                                  (tpl: t, renderNow: false),
                                ),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [bgTop, bgBot],
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isSel
                                          ? const Color(0xFF34D399)
                                          : acCol.withAlpha(110),
                                      width: isSel ? 2.0 : 1.0,
                                    ),
                                  ),
                                  padding: const EdgeInsets.all(8),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              color: acCol,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 5),
                                          Expanded(
                                            child: Text(
                                              t.categoryLabel,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 8.5,
                                                fontWeight: FontWeight.bold,
                                                color: acCol,
                                              ),
                                            ),
                                          ),
                                          if (t.defaultGreenScreen)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 4,
                                                      vertical: 1),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF22C55E)
                                                    .withAlpha(40),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: const Text(
                                                'V2 KEY',
                                                style: TextStyle(
                                                  fontSize: 7.5,
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFF4ADE80),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        t.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                          height: 1.2,
                                        ),
                                      ),
                                      const Spacer(),
                                      Row(
                                        children: [
                                          Text(
                                            '${t.defaultDurationSec.round()}s • ${t.animStyle}',
                                            style: const TextStyle(
                                              fontSize: 8.5,
                                              color: Colors.white54,
                                            ),
                                          ),
                                          const Spacer(),
                                          InkWell(
                                            onTap: () => Navigator.pop(
                                              ctx,
                                              (tpl: t, renderNow: true),
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2.5),
                                              decoration: BoxDecoration(
                                                color: acCol,
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: const Text(
                                                'Render',
                                                style: TextStyle(
                                                  fontSize: 8.5,
                                                  fontWeight: FontWeight.bold,
                                                  color: Colors.black,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    searchCtrl.dispose();
    if (result != null && mounted) {
      _applyTemplateSelection(result.tpl, updatePrompt: true);
      if (result.renderNow) {
        await _handleGenerateAndRender(useCustomHtml: false);
      }
    }
  }

  /// In-App Gemini AI Story Writer: writes a 1-minute story directly into _storyPromptCtrl!
  Future<void> _handleWriteCartoonStoryWithAi() async {
    if (_localBusy || widget.isProcessing) return;
    final idea = _storyIdeaCtrl.text.trim();
    if (idea.isEmpty) {
      widget.onStatusUpdate(
        false,
        'Type a short story topic/idea first (e.g. "A clever boy builds his first app").',
        0.0,
      );
      return;
    }

    setState(() {
      _localBusy = true;
      _localProgress = 0.25;
      _localStatus =
          'Writing ${_cartoonTotalSec.round()}s $_storyWriteLang story with ${HyperFramesService.activeAiModelShortLabel}...';
    });
    widget.onStatusUpdate(true, _localStatus, 0.25);

    try {
      final res = await HyperFramesService.generateCartoonStoryScript(
        topicPrompt: idea,
        language: _storyWriteLang,
        genre: _storyWriteGenre,
        sceneCount: _cartoonSceneCount,
        totalDurationSec: _cartoonTotalSec,
        onStatus: (m) {
          if (mounted) setState(() => _localStatus = m);
          widget.onStatusUpdate(true, m, 0.6);
        },
      );
      final doneMsg =
          'Story Ready (${res.note})! Review below & click "Plan Scenes".';
      if (mounted) {
        setState(() {
          _storyPromptCtrl.text = res.story;
          _activeStoryboard = null;
          _localStatus = doneMsg;
          _localProgress = 1.0;
        });
      }
      widget.onStatusUpdate(false, doneMsg, 1.0);
    } catch (e) {
      final cancelled = HyperFramesService.isCancelRequested;
      final errMsg =
          cancelled ? 'Story writing cancelled.' : 'Story Writer Error: $e';
      if (mounted) {
        setState(() {
          _localStatus = errMsg;
          _localProgress = 0.0;
        });
      }
      widget.onStatusUpdate(false, errMsg, 0.0);
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  /// Plans 6-8 consistent 2D cartoon scenes via Gemini AI (without rendering yet so user can inspect/edit)
  Future<void> _handlePlanCartoonStoryboardOnly() async {
    if (_localBusy || widget.isProcessing) return;
    final story = _storyPromptCtrl.text.trim();
    if (story.isEmpty) {
      widget.onStatusUpdate(
        false,
        'Enter your cartoon story prompt (English or Urdu) first.',
        0.0,
      );
      return;
    }

    setState(() {
      _localBusy = true;
      _localProgress = 0.15;
      _localStatus =
          'Planning $_cartoonSceneCount consistent 2D cartoon scenes...';
    });
    widget.onStatusUpdate(true, _localStatus, 0.15);

    try {
      final plan = await HyperFramesService.planCartoonStoryboard(
        storyPrompt: story,
        sceneCount: _cartoonSceneCount,
        totalDurationSec: _cartoonTotalSec,
        artStyleId: _cartoonArtStyle,
        preferGemini: _cartoonUseGeminiAi,
        onStatus: (m) {
          if (!mounted) return;
          setState(() => _localStatus = m);
          widget.onStatusUpdate(true, m, 0.45);
        },
      );
      if (!mounted) return;
      final doneMsg = plan.usedGemini
          ? 'Storyboard Ready (Gemini AI): ${plan.scenes.length} unique scenes (~${plan.totalDurationSec.round()}s). Click Render All!'
          : 'Storyboard Ready (${plan.note}): ${plan.scenes.length} unique scenes (~${plan.totalDurationSec.round()}s).';
      setState(() {
        _activeStoryboard = plan;
        _localStatus = doneMsg;
        _localProgress = 1.0;
      });
      widget.onStatusUpdate(false, doneMsg, 1.0);
    } catch (e) {
      if (!mounted) return;
      final cancelled = HyperFramesService.isCancelRequested;
      final errMsg =
          cancelled ? 'Storyboard cancelled.' : 'Storyboard Error: $e';
      setState(() {
        _localStatus = errMsg;
        _localProgress = 0.0;
      });
      widget.onStatusUpdate(false, errMsg, 0.0);
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  /// Renders ONLY ONE selected cartoon scene without running the remaining scenes
  Future<void> _handleRenderSingleCartoonScene(CartoonSceneSpec scene) async {
    if (_localBusy || widget.isProcessing) return;
    final ready =
        _engineStatus?.isFullyReady ?? HyperFramesService.isEngineInstalledSync;
    if (!ready) {
      widget.onStatusUpdate(
        false,
        'Please click "Download HyperFrames Engine" above first.',
        0.0,
      );
      return;
    }
    final plan = _activeStoryboard;
    if (plan == null) return;

    final dims = _resolveDimensions();
    setState(() {
      _localBusy = true;
      _localProgress = 0.08;
      scene.status = 'generating';
      _localStatus =
          'Scene ${scene.index}/${plan.scenes.length} ("${scene.title}"): Generating single scene...';
    });
    widget.onStatusUpdate(true, _localStatus, 0.08);

    try {
      final gen = await HyperFramesService.generateCartoonSceneHtml(
        plan: plan,
        scene: scene,
        width: dims.width,
        height: dims.height,
        fps: _fps,
        includeSubtitleBar: _cartoonIncludeCaptions,
        preferGemini: _cartoonUseGeminiAi,
        onStatus: (m) {
          if (mounted) setState(() => _localStatus = m);
          widget.onStatusUpdate(true, m, 0.28);
        },
      );
      if (HyperFramesService.isCancelRequested) {
        scene.status = 'pending';
        if (mounted) {
          setState(() {
            _localStatus = 'Single scene render cancelled.';
            _localProgress = 0.0;
          });
        }
        widget.onStatusUpdate(false, 'Single scene render cancelled.', 0.0);
        return;
      }

      scene.generatedHtml = gen.html;
      scene.usedGemini = gen.usedGemini;
      scene.status = 'rendering';

      final mp4Path = await HyperFramesService.renderHtmlToVideo(
        htmlContent: gen.html,
        durationSec: scene.durationSec,
        width: dims.width,
        height: dims.height,
        fps: _fps,
        namePrefix: 'cartoon_s${scene.index.toString().padLeft(2, '0')}',
        onProgress: (msg, prog) {
          if (!mounted) return;
          final overall = (0.30 + prog * 0.68).clamp(0.30, 0.98);
          final label =
              'Scene ${scene.index} (${(prog * 100).round()}% @ $_fps fps) — ${scene.title}';
          setState(() {
            _localStatus = label;
            _localProgress = overall;
          });
          widget.onStatusUpdate(true, label, overall);
        },
      );

      scene.renderedPath = mp4Path;
      scene.status = 'done';
      final doneMsg =
          'Scene ${scene.index} Ready ($_fps FPS): ${p.basename(mp4Path)} — Added to Timeline!';
      if (mounted) {
        setState(() {
          _localStatus = doneMsg;
          _localProgress = 1.0;
          _localBusy = false;
        });
      }
      widget.onStatusUpdate(false, doneMsg, 1.0);
      widget.onOutputReady(mp4Path);
      await widget.onVideoReady(mp4Path, false);
    } catch (e) {
      scene.status = 'error';
      final errMsg = HyperFramesService.isCancelRequested
          ? 'Single scene render cancelled.'
          : 'Scene ${scene.index} Error: $e';
      if (mounted) {
        setState(() {
          _localStatus = errMsg;
          _localProgress = 0.0;
        });
      }
      widget.onStatusUpdate(false, errMsg, 0.0);
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  /// Full 1-Click Pipeline: Plans 6-8 consistent scenes (or uses edited storyboard),
  /// codes & renders each 2D SVG cartoon scene sequentially at selected FPS (24/30/60), and joins them on V1!
  Future<void> _handleAutoGenerateAndRenderCartoon({
    bool reuseExistingPlan = false,
  }) async {
    if (_localBusy || widget.isProcessing) return;
    final ready =
        _engineStatus?.isFullyReady ?? HyperFramesService.isEngineInstalledSync;
    if (!ready) {
      widget.onStatusUpdate(
        false,
        'Please click "Download HyperFrames Engine" above first.',
        0.0,
      );
      return;
    }

    final story = _storyPromptCtrl.text.trim();
    if (!reuseExistingPlan && story.isEmpty) {
      widget.onStatusUpdate(
        false,
        'Write your 1-minute cartoon story prompt (English or Urdu) first.',
        0.0,
      );
      return;
    }

    final dims = _resolveDimensions();
    final renderedPaths = <String>[];

    setState(() {
      _localBusy = true;
      _localProgress = 0.03;
      _localStatus = reuseExistingPlan
          ? 'Starting multi-scene 2D cartoon render ($_fps FPS)...'
          : 'Planning $_cartoonSceneCount consistent 2D cartoon scenes...';
    });
    widget.onStatusUpdate(true, _localStatus, 0.03);

    try {
      CartoonStoryboardPlan plan;
      if (reuseExistingPlan &&
          _activeStoryboard != null &&
          _activeStoryboard!.scenes.isNotEmpty) {
        plan = _activeStoryboard!;
      } else {
        plan = await HyperFramesService.planCartoonStoryboard(
          storyPrompt: story,
          sceneCount: _cartoonSceneCount,
          totalDurationSec: _cartoonTotalSec,
          artStyleId: _cartoonArtStyle,
          preferGemini: _cartoonUseGeminiAi,
          onStatus: (m) {
            if (!mounted) return;
            setState(() {
              _localStatus = m;
              _localProgress = 0.06;
            });
            widget.onStatusUpdate(true, m, 0.06);
          },
        );
        if (!mounted) return;
        setState(() => _activeStoryboard = plan);
      }

      final totalScenes = plan.scenes.length;
      for (int i = 0; i < totalScenes; i++) {
        if (HyperFramesService.isCancelRequested) break;
        final sc = plan.scenes[i];
        final baseFrac = 0.08 + (i / totalScenes) * 0.90;
        final sliceSpan = 0.90 / totalScenes;

        sc.status = 'generating';
        if (mounted) setState(() {
          _localStatus =
              'Scene ${sc.index}/$totalScenes ("${sc.title}"): Generating 2D SVG animation...';
          _localProgress = baseFrac;
        });
        widget.onStatusUpdate(true, _localStatus, baseFrac);

        try {
          final gen = await HyperFramesService.generateCartoonSceneHtml(
            plan: plan,
            scene: sc,
            width: dims.width,
            height: dims.height,
            fps: _fps,
            includeSubtitleBar: _cartoonIncludeCaptions,
            preferGemini: _cartoonUseGeminiAi,
            onStatus: (m) {
              if (!mounted) return;
              setState(() => _localStatus = m);
              widget.onStatusUpdate(true, m, baseFrac + sliceSpan * 0.15);
            },
          );
          if (HyperFramesService.isCancelRequested) break;

          sc.generatedHtml = gen.html;
          sc.usedGemini = gen.usedGemini;
          if (gen.usedGemini && i + 1 < totalScenes) {
            await Future.delayed(const Duration(milliseconds: 1100));
          }
          sc.status = 'rendering';
          if (mounted) setState(() {
            _localStatus =
                'Scene ${sc.index}/$totalScenes ("${sc.title}"): Rendering $_fps FPS MP4...';
            _localProgress = baseFrac + sliceSpan * 0.22;
          });

          final mp4Path = await HyperFramesService.renderHtmlToVideo(
            htmlContent: gen.html,
            durationSec: sc.durationSec,
            width: dims.width,
            height: dims.height,
            fps: _fps,
            namePrefix: 'cartoon_s${sc.index.toString().padLeft(2, '0')}',
            onProgress: (msg, prog) {
              if (!mounted) return;
              final overall = (baseFrac + sliceSpan * (0.22 + prog * 0.78))
                  .clamp(0.08, 0.98);
              final label =
                  'Scene ${sc.index}/$totalScenes (${(prog * 100).round()}% @ $_fps fps) — ${sc.title}';
              setState(() {
                _localStatus = label;
                _localProgress = overall;
              });
              widget.onStatusUpdate(true, label, overall);
            },
          );

          sc.renderedPath = mp4Path;
          sc.status = 'done';
          renderedPaths.add(mp4Path);
          if (mounted) setState(() {});
        } catch (sceneErr) {
          if (HyperFramesService.isCancelRequested) break;
          try {
            final fallbackHtml =
                HyperFramesService.buildOfflineCartoonSceneHtml(
              plan: plan,
              scene: sc,
              width: dims.width,
              height: dims.height,
              fps: _fps,
              includeSubtitleBar: _cartoonIncludeCaptions,
            );
            sc.generatedHtml = fallbackHtml;
            final mp4Path = await HyperFramesService.renderHtmlToVideo(
              htmlContent: fallbackHtml,
              durationSec: sc.durationSec,
              width: dims.width,
              height: dims.height,
              fps: _fps,
              namePrefix: 'cartoon_s${sc.index.toString().padLeft(2, '0')}',
              onProgress: (msg, prog) {
                if (!mounted) return;
                final overall = (baseFrac + sliceSpan * (0.25 + prog * 0.75))
                    .clamp(0.08, 0.98);
                setState(() {
                  _localStatus =
                      'Scene ${sc.index}/$totalScenes Fallback (${(prog * 100).round()}%)';
                  _localProgress = overall;
                });
                widget.onStatusUpdate(true, _localStatus, overall);
              },
            );
            sc.renderedPath = mp4Path;
            sc.status = 'done';
            renderedPaths.add(mp4Path);
          } catch (_) {
            sc.status = 'error';
          }
          if (mounted) setState(() {});
        }
      }

      if (renderedPaths.isNotEmpty) {
        final cancelled = HyperFramesService.isCancelRequested;
        final doneMsg = cancelled
            ? 'Stopped early — added ${renderedPaths.length}/$totalScenes rendered cartoon scenes to Timeline!'
            : '2D Cartoon Ready ($_fps FPS)! Joined ${renderedPaths.length} scenes (~${plan.totalDurationSec.round()}s) on Timeline!';
        if (mounted) {
          setState(() {
            _localStatus = doneMsg;
            _localProgress = 1.0;
            _localBusy = false;
          });
        }
        // Clear busy spinner & Cancel button BEFORE onMultiVideosReady switches tab & disposes this card!
        widget.onStatusUpdate(false, doneMsg, 1.0);
        widget.onOutputReady(renderedPaths.last);
        if (widget.onMultiVideosReady != null) {
          await widget.onMultiVideosReady!(
            renderedPaths,
            _cartoonAutoTransitions,
          );
        } else {
          for (final pth in renderedPaths) {
            await widget.onVideoReady(pth, false);
          }
        }
      } else {
        final msg = HyperFramesService.isCancelRequested
            ? 'Cartoon render cancelled.'
            : 'No cartoon scenes could be rendered.';
        if (mounted) {
          setState(() {
            _localStatus = msg;
            _localProgress = 0.0;
          });
        }
        widget.onStatusUpdate(false, msg, 0.0);
      }
    } catch (e) {
      final cancelled = HyperFramesService.isCancelRequested;
      final errMsg =
          cancelled ? 'Cartoon render cancelled.' : 'Cartoon Error: $e';
      if (mounted) {
        setState(() {
          _localStatus = errMsg;
          _localProgress = 0.0;
        });
      }
      widget.onStatusUpdate(false, errMsg, 0.0);
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  /// Edit a single planned scene's title, visual prompt, caption & duration before rendering
  Future<void> _showEditSceneDialog(CartoonSceneSpec scene) async {
    final titleCtrl = TextEditingController(text: scene.title);
    final visualCtrl = TextEditingController(text: scene.visualPrompt);
    final captionCtrl = TextEditingController(text: scene.captionText);
    double durVal = scene.durationSec;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: const Color(0xFF151E32),
          title: Text(
            'Edit Cartoon Scene ${scene.index}',
            style: const TextStyle(fontSize: 13),
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  style: const TextStyle(fontSize: 11.5),
                  decoration: const InputDecoration(
                    labelText: 'Scene Title',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: visualCtrl,
                  maxLines: 3,
                  style: const TextStyle(fontSize: 11),
                  decoration: const InputDecoration(
                    labelText: '2D Cartoon Visual & Animation Action',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: captionCtrl,
                  maxLines: 2,
                  style: const TextStyle(fontSize: 11.5),
                  decoration: const InputDecoration(
                    labelText: 'On-Screen Story Caption (English / Urdu)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text('Duration:', style: TextStyle(fontSize: 11)),
                    Expanded(
                      child: Slider(
                        value: durVal.clamp(4.0, 12.0),
                        min: 4.0,
                        max: 12.0,
                        divisions: 16,
                        activeColor: const Color(0xFF10B981),
                        onChanged: (v) => setD(() => durVal = v),
                      ),
                    ),
                    Text(
                      '${durVal.toStringAsFixed(1)}s',
                      style: const TextStyle(
                        fontSize: 11,
                        fontFamily: 'Consolas',
                        color: Color(0xFF6EE7B7),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save Scene'),
            ),
          ],
        ),
      ),
    );

    if (saved == true && mounted) {
      setState(() {
        scene.title = titleCtrl.text.trim().isEmpty
            ? 'Scene ${scene.index}'
            : titleCtrl.text.trim();
        scene.visualPrompt = visualCtrl.text.trim();
        scene.captionText = captionCtrl.text.trim();
        scene.durationSec = durVal;
        scene.status = 'pending';
      });
    }
    titleCtrl.dispose();
    visualCtrl.dispose();
    captionCtrl.dispose();
  }

  /// Clear, impossible-to-miss 24 / 30 / 60 FPS Selector Pill Bar (Shared by BOTH modes!)
  Widget _buildFpsPillSelector({required bool busy, required Color accent}) {
    final th = StudioTheme.current;
    const options = <({int fps, String label})>[
      (fps: 24, label: '24 FPS'),
      (fps: 30, label: '30 FPS'),
      (fps: 60, label: '60 FPS'),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
        color: th.bgInput,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: th.border),
      ),
      child: Row(
        children: [
          const Icon(Icons.speed_rounded, size: 12.5, color: Colors.white60),
          const SizedBox(width: 5),
          const Text(
            'Frame Rate:',
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.bold,
              color: Colors.white70,
            ),
          ),
          const SizedBox(width: 6),
          for (final opt in options)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: InkWell(
                  onTap: busy ? null : () => setState(() => _fps = opt.fps),
                  borderRadius: BorderRadius.circular(5),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _fps == opt.fps
                          ? accent.withAlpha(46)
                          : Colors.black26,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: _fps == opt.fps ? accent : Colors.white12,
                        width: _fps == opt.fps ? 1.25 : 0.85,
                      ),
                    ),
                    child: Text(
                      opt.label,
                      style: TextStyle(
                        fontSize: 9.2,
                        fontWeight: _fps == opt.fps
                            ? FontWeight.bold
                            : FontWeight.w500,
                        color: _fps == opt.fps ? Colors.white : Colors.white60,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildModeTabButton({
    required String id,
    required String label,
    required IconData icon,
    required Color accent,
    required bool busy,
  }) {
    final th = StudioTheme.current;
    final active = _studioMode == id;
    return Expanded(
      child: InkWell(
        onTap: busy ? null : () => setState(() => _studioMode = id),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
          decoration: BoxDecoration(
            color: active ? accent.withAlpha(38) : th.bgInput,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: active ? accent : th.border,
              width: active ? 1.25 : 0.85,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 12.5, color: active ? accent : Colors.white54),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.6,
                    fontWeight: active ? FontWeight.bold : FontWeight.w500,
                    color: active ? Colors.white : Colors.white70,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCartoonModeBody({
    required bool busy,
    required bool engineReady,
    required bool hasGeminiKey,
  }) {
    final th = StudioTheme.current;
    final perScene = (_cartoonTotalSec / _cartoonSceneCount).toStringAsFixed(1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 0. INLINE GEMINI API KEY STATUS
        if (!hasGeminiKey) ...[
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: const Color(0xFFF59E0B).withAlpha(24),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color: const Color(0xFFF59E0B).withAlpha(120),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(Icons.key_rounded,
                        size: 12.5, color: Color(0xFFFBBF24)),
                    SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        'Gemini API Key not set — Offline 8-Scene Cartoon active (paste key for custom AI cartoons):',
                        style: TextStyle(
                          fontSize: 8.8,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFFDE68A),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _geminiKeyCtrl,
                        enabled: !busy,
                        obscureText: true,
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.white,
                          fontFamily: 'Consolas',
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: const Color(0xFF070B14),
                          hintText: 'AIzaSy... (Free key from aistudio.google.com)',
                          hintStyle: const TextStyle(
                              fontSize: 9, color: Colors.white38),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 6),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(5),
                            borderSide: BorderSide(color: th.border),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    ElevatedButton(
                      onPressed: busy
                          ? null
                          : () {
                              final k = _geminiKeyCtrl.text.trim();
                              if (k.isEmpty) return;
                              AiToolsService.geminiApiKey = k;
                              AiToolsService.saveGeminiSettings();
                              setState(() {
                                _cartoonUseGeminiAi = true;
                                _localStatus =
                                    'Gemini API Key saved! Ready for AI 2D Cartoons.';
                              });
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFF59E0B),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        minimumSize: const Size(0, 28),
                      ),
                      child: const Text(
                        'Save Key',
                        style: TextStyle(
                            fontSize: 9.2, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 7),
        ],

        // 1. 2D CARTOON ART STYLE PICKER
        Row(
          children: [
            const Text(
              '2D Cartoon Style:',
              style: TextStyle(
                fontSize: 9.8,
                fontWeight: FontWeight.bold,
                color: Colors.white70,
              ),
            ),
            const Spacer(),
            InkWell(
              onTap: busy
                  ? null
                  : () => setState(
                      () => _storyPromptCtrl.text = _sampleCartoonStory),
              child: const Text(
                'Sample Story',
                style: TextStyle(
                  fontSize: 9,
                  color: Color(0xFF38BDF8),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final entry in HyperFramesService.cartoonArtStyles.entries)
              InkWell(
                onTap: busy
                    ? null
                    : () => setState(() => _cartoonArtStyle = entry.key),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  decoration: BoxDecoration(
                    color: _cartoonArtStyle == entry.key
                        ? const Color(0xFFA855F7).withAlpha(44)
                        : th.bgInput,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: _cartoonArtStyle == entry.key
                          ? const Color(0xFFC084FC)
                          : th.border,
                      width: _cartoonArtStyle == entry.key ? 1.2 : 0.85,
                    ),
                  ),
                  child: Text(
                    entry.value.label,
                    style: TextStyle(
                      fontSize: 9.2,
                      fontWeight: _cartoonArtStyle == entry.key
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: _cartoonArtStyle == entry.key
                          ? Colors.white
                          : Colors.white70,
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (_cartoonArtStyle == 'illustrated')
          const Padding(
            padding: EdgeInsets.only(top: 5),
            child: Text(
              'Illustrated mode: Gemini paints each scene as a picture; camera, light & sparkles move. '
              'Characters do NOT move arms/legs. Needs a Gemini API key (image generation).',
              style: TextStyle(fontSize: 8.8, color: Color(0xFFC4B5FD)),
            ),
          ),
                if (_cartoonArtStyle == 'illustrated')
          const Padding(
            padding: EdgeInsets.only(top: 5),
            child: Text(
              'Illustrated mode: Gemini paints each scene as a picture; camera, light & sparkles move. '
              'Characters do NOT move arms/legs. Needs a Gemini API key (image generation).',
              style: TextStyle(fontSize: 8.8, color: Color(0xFFC4B5FD)),
            ),
          ),
        const SizedBox(height: 8),

        // 1B. IN-APP GEMINI AI STORY WRITER (Write 1-Min Story right inside the app!)
        Container(
          padding: const EdgeInsets.all(7.5),
          decoration: BoxDecoration(
            color: const Color(0xFF0A1020),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: const Color(0xFFEC4899).withAlpha(115),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_fix_high_rounded,
                      size: 12.5, color: Color(0xFFF472B6)),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'AI Story Writer (${HyperFramesService.activeAiModelShortLabel})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 9.4,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const Text(
                    'Idea → Story → Plan',
                    style: TextStyle(fontSize: 8.2, color: Colors.white54),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              TextField(
                controller: _storyIdeaCtrl,
                enabled: !busy,
                maxLines: 2,
                style: const TextStyle(fontSize: 10.4, color: Colors.white),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: th.bgInput,
                  hintText:
                      'Type your topic/prompt (e.g. "A poor freelancer succeeds with AI" or Urdu idea)...',
                  hintStyle:
                      const TextStyle(fontSize: 9.2, color: Colors.white38),
                  contentPadding: const EdgeInsets.all(7),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: BorderSide(color: th.border),
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _storyWriteLang,
                      isDense: true,
                      dropdownColor: const Color(0xFF0F172A),
                      style: const TextStyle(fontSize: 9.6, color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Language',
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                      ),
                      items: [
                        for (final l in HyperFramesService.storyWriterLanguages)
                          DropdownMenuItem(value: l, child: Text(l)),
                      ],
                      onChanged: busy
                          ? null
                          : (v) =>
                              setState(() => _storyWriteLang = v ?? 'English'),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _storyWriteGenre,
                      isDense: true,
                      dropdownColor: const Color(0xFF0F172A),
                      style: const TextStyle(fontSize: 9.6, color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Tone / Genre',
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                      ),
                      items: [
                        for (final g in HyperFramesService.storyWriterGenres)
                          DropdownMenuItem(
                            value: g,
                            child: Text(g, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (v) => setState(
                              () => _storyWriteGenre = v ?? 'Inspirational'),
                    ),
                  ),
                  const SizedBox(width: 5),
                  ElevatedButton.icon(
                    onPressed: busy ? null : _handleWriteCartoonStoryWithAi,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFEC4899),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 8),
                      minimumSize: const Size(0, 32),
                    ),
                    icon: const Icon(Icons.edit_note_rounded, size: 14),
                    label: const Text(
                      'Write Story',
                      style:
                          TextStyle(fontSize: 9.4, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 7),

        // 2. FULL STORY PROMPT
        TextField(
          controller: _storyPromptCtrl,
          enabled: !busy,
          maxLines: 4,
          style: const TextStyle(fontSize: 10.8, color: Colors.white),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: th.bgInput,
            labelText: 'Full Cartoon Story / Script (English or Urdu)',
            hintText:
                'Write your 1-minute story idea... Gemini will split it into 6-8 consistent animated 2D scenes!',
            hintStyle: const TextStyle(fontSize: 9.6, color: Colors.white38),
            alignLabelWithHint: true,
            contentPadding: const EdgeInsets.all(8),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(7),
              borderSide: BorderSide(color: th.border),
            ),
          ),
        ),
        const SizedBox(height: 7),

        // 3. LENGTH | SCENE COUNT | RATIO ROW
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<double>(
                value: _cartoonTotalSec,
                isDense: true,
                dropdownColor: const Color(0xFF0F172A),
                style: const TextStyle(fontSize: 10.2, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Total Length',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                ),
                items: const [
                  DropdownMenuItem(value: 30.0, child: Text('30 sec')),
                  DropdownMenuItem(value: 45.0, child: Text('45 sec')),
                  DropdownMenuItem(value: 60.0, child: Text('60s (1 Min)')),
                  DropdownMenuItem(value: 90.0, child: Text('90 sec')),
                ],
                onChanged: busy
                    ? null
                    : (v) => setState(() => _cartoonTotalSec = v ?? 60.0),
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: DropdownButtonFormField<int>(
                value: _cartoonSceneCount,
                isDense: true,
                dropdownColor: const Color(0xFF0F172A),
                style: const TextStyle(fontSize: 10.2, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Scenes',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                ),
                items: const [
                  DropdownMenuItem(value: 6, child: Text('6 Scenes')),
                  DropdownMenuItem(value: 7, child: Text('7 Scenes')),
                  DropdownMenuItem(value: 8, child: Text('8 Scenes')),
                ],
                onChanged: busy
                    ? null
                    : (v) => setState(() => _cartoonSceneCount = v ?? 8),
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _ratioMode,
                isDense: true,
                dropdownColor: const Color(0xFF0F172A),
                style: const TextStyle(fontSize: 10.2, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Ratio',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 6, vertical: 6),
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
          ],
        ),
        const SizedBox(height: 6),

        // 3B. EXPLICIT 24 / 30 / 60 FPS SELECTOR IN CARTOON MODE TOO!
        _buildFpsPillSelector(busy: busy, accent: const Color(0xFFA855F7)),
        const SizedBox(height: 6),

        // 4. CARTOON OPTIONS: Story Subs + Auto Dissolve + Gemini AI
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: busy
                    ? null
                    : () => setState(() =>
                        _cartoonIncludeCaptions = !_cartoonIncludeCaptions),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                  decoration: BoxDecoration(
                    color: _cartoonIncludeCaptions
                        ? const Color(0xFF06B6D4).withAlpha(32)
                        : th.bgInput,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: _cartoonIncludeCaptions
                          ? const Color(0xFF22D3EE)
                          : th.border,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _cartoonIncludeCaptions
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                        size: 12.5,
                        color: _cartoonIncludeCaptions
                            ? const Color(0xFF22D3EE)
                            : Colors.white54,
                      ),
                      const SizedBox(width: 4),
                      const Expanded(
                        child: Text(
                          'Story Subs',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9,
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
            const SizedBox(width: 4),
            Expanded(
              child: InkWell(
                onTap: busy
                    ? null
                    : () => setState(() =>
                        _cartoonAutoTransitions = !_cartoonAutoTransitions),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                  decoration: BoxDecoration(
                    color: _cartoonAutoTransitions
                        ? const Color(0xFF10B981).withAlpha(32)
                        : th.bgInput,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: _cartoonAutoTransitions
                          ? const Color(0xFF34D399)
                          : th.border,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _cartoonAutoTransitions
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                        size: 12.5,
                        color: _cartoonAutoTransitions
                            ? const Color(0xFF34D399)
                            : Colors.white54,
                      ),
                      const SizedBox(width: 4),
                      const Expanded(
                        child: Text(
                          'Auto Dissolve',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9,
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
            const SizedBox(width: 4),
            Tooltip(
              message: hasGeminiKey
                  ? 'Gemini AI writes consistent character bible & custom animated 2D SVG for each scene'
                  : 'Add Gemini API Key above for custom AI cartoons (Offline SVG active)',
              child: InkWell(
                onTap: busy
                    ? null
                    : () => setState(
                        () => _cartoonUseGeminiAi = !_cartoonUseGeminiAi),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                  decoration: BoxDecoration(
                    color: (_cartoonUseGeminiAi && hasGeminiKey)
                        ? const Color(0xFFA855F7).withAlpha(36)
                        : th.bgInput,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: (_cartoonUseGeminiAi && hasGeminiKey)
                          ? const Color(0xFFC084FC)
                          : th.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        (_cartoonUseGeminiAi && hasGeminiKey)
                            ? Icons.auto_awesome_rounded
                            : Icons.widgets_rounded,
                        size: 12,
                        color: (_cartoonUseGeminiAi && hasGeminiKey)
                            ? const Color(0xFFD8B4FE)
                            : Colors.white54,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        (_cartoonUseGeminiAi && hasGeminiKey) ? 'AI' : 'Off',
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // 5. ACTION BUTTONS
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : _handlePlanCartoonStoryboardOnly,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFC084FC),
                side: BorderSide(
                    color: const Color(0xFFA855F7).withAlpha(140)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                minimumSize: const Size(0, 34),
              ),
              icon: const Icon(Icons.list_alt_rounded, size: 13.5),
              label: const Text(
                'Plan Scenes',
                style: TextStyle(fontSize: 9.6, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: (!engineReady || busy)
                    ? null
                    : () => _handleAutoGenerateAndRenderCartoon(
                          reuseExistingPlan: false,
                        ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFA855F7),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  minimumSize: const Size(0, 34),
                ),
                icon: Icon(
                  _localBusy
                      ? Icons.hourglass_top_rounded
                      : Icons.movie_creation_rounded,
                  size: 14.5,
                ),
                label: Text(
                  engineReady
                      ? (_localBusy
                          ? 'Rendering (${(_localProgress * 100).round()}%)...'
                          : 'Render $_cartoonSceneCount Scenes (~${perScene}s • $_fps fps)')
                      : 'Download Engine Above',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 9.6,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),

        // 6. INTERACTIVE STORYBOARD SCENE PREVIEW & EDITOR
        if (_activeStoryboard != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: const Color(0xFF0A1020),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                  color: const Color(0xFFA855F7).withAlpha(105)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.auto_stories_rounded,
                        size: 12.5, color: Color(0xFFD8B4FE)),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_activeStoryboard!.storyTitle} (${_activeStoryboard!.scenes.length} Scenes • ${_activeStoryboard!.totalDurationSec.round()}s)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 9.8,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          if (_activeStoryboard!.note.isNotEmpty)
                            Text(
                              _activeStoryboard!.note,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 8.3,
                                color: _activeStoryboard!.usedGemini
                                    ? const Color(0xFF6EE7B7)
                                    : const Color(0xFFFDE68A),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (!busy)
                      InkWell(
                        onTap: () => setState(() => _activeStoryboard = null),
                        child: const Icon(Icons.close_rounded,
                            size: 13.5, color: Colors.white38),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                for (final sc in _activeStoryboard!.scenes)
                  Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 7, vertical: 5),
                    decoration: BoxDecoration(
                      color: th.bgInput,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: sc.status == 'done'
                            ? const Color(0xFF10B981).withAlpha(140)
                            : (sc.status == 'generating' ||
                                    sc.status == 'rendering')
                                ? const Color(0xFF22D3EE)
                                : th.border,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: sc.status == 'done'
                                ? const Color(0xFF10B981).withAlpha(42)
                                : const Color(0xFFA855F7).withAlpha(36),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: sc.status == 'done'
                              ? const Icon(Icons.check_rounded,
                                  size: 13, color: Color(0xFF34D399))
                              : sc.status == 'error'
                                  ? const Icon(Icons.error_outline_rounded,
                                      size: 13, color: Colors.redAccent)
                                  : Text(
                                      'S${sc.index}',
                                      style: const TextStyle(
                                        fontSize: 8.8,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFFD8B4FE),
                                      ),
                                    ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${sc.title} (${sc.durationSec.toStringAsFixed(1)}s)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                sc.captionText.isNotEmpty
                                    ? sc.captionText
                                    : sc.visualPrompt,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 8.6,
                                  color: Colors.white60,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!busy) ...[
                          Tooltip(
                            message: 'Render Only Scene ${sc.index}',
                            child: InkWell(
                              onTap: () => _handleRenderSingleCartoonScene(sc),
                              borderRadius: BorderRadius.circular(4),
                              child: const Padding(
                                padding: EdgeInsets.all(3),
                                child: Icon(Icons.play_circle_outline_rounded,
                                    size: 14, color: Color(0xFF34D399)),
                              ),
                            ),
                          ),
                          Tooltip(
                            message: 'Edit Scene ${sc.index}',
                            child: InkWell(
                              onTap: () => _showEditSceneDialog(sc),
                              borderRadius: BorderRadius.circular(4),
                              child: const Padding(
                                padding: EdgeInsets.all(3),
                                child: Icon(Icons.edit_rounded,
                                    size: 12.5, color: Colors.white54),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 4),
                ElevatedButton.icon(
                  onPressed: (!engineReady || busy)
                      ? null
                      : () => _handleAutoGenerateAndRenderCartoon(
                            reuseExistingPlan: true,
                          ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    minimumSize: const Size(0, 30),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 15),
                  label: Text(
                    'Render All ${_activeStoryboard!.scenes.length} Scenes ($_fps FPS) & Add to Timeline',
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Resolves existing C1 transcript or triggers Offline Whisper auto-transcription
  Future<List<CaptionItem>> _resolveVideoTranscriptForBRoll() async {
    if (widget.existingCaptions.isNotEmpty) {
      return List<CaptionItem>.from(widget.existingCaptions);
    }
    if (widget.onEnsureTranscript != null) {
      return await widget.onEnsureTranscript!();
    }
    return const [];
  }

  Future<void> _handlePlanAutoBRollsOnly() async {
    if (_localBusy || widget.isProcessing) return;
    if (widget.activeVideoPath == null && widget.existingCaptions.isEmpty) {
      widget.onStatusUpdate(
        false,
        'Add a video clip on V1 Timeline first to Auto-Generate B-Rolls.',
        0.0,
      );
      return;
    }

    setState(() {
      _localBusy = true;
      _localProgress = 0.08;
      _localStatus = widget.existingCaptions.isNotEmpty
          ? 'Reading existing C1 transcript (${widget.existingCaptions.length} blocks)...'
          : 'Auto-transcribing video audio via Offline Whisper...';
    });
    widget.onStatusUpdate(true, _localStatus, 0.08);

    try {
      final transcript = await _resolveVideoTranscriptForBRoll();
      if (transcript.isEmpty) {
        const msg = 'No speech transcript found to plan B-Rolls.';
        if (mounted) {
          setState(() {
            _localStatus = msg;
            _localProgress = 0.0;
          });
        }
        widget.onStatusUpdate(false, msg, 0.0);
        return;
      }

      if (mounted) {
        setState(() {
          _localProgress = 0.45;
          _localStatus =
              'Planning English Flat B-Rolls ($_brollDensity density) from ${transcript.length} captions...';
        });
      }
      widget.onStatusUpdate(true, _localStatus, 0.45);

      final plan = await HyperFramesService.planAutoBRollsFromTranscript(
        transcript: transcript,
        totalVideoDurationSec: widget.activeVideoDurationSec,
        density: _brollDensity,
        preferGemini: true,
        preferTemplates: _brollPreferTemplates,
        availableCliTemplates: _cliTemplates,
        onStatus: (m) {
          if (mounted) setState(() => _localStatus = m);
          widget.onStatusUpdate(true, m, 0.68);
        },
      );

      final doneMsg =
          'B-Roll Plan Ready (${plan.videoTopic}): ${plan.cues.length} English B-Rolls — Review or Render to V2!';
      if (mounted) {
        setState(() {
          _activeBRollPlan = plan;
          _localStatus = doneMsg;
          _localProgress = 1.0;
        });
      }
      widget.onStatusUpdate(false, doneMsg, 1.0);
    } catch (e) {
      final cancelled = HyperFramesService.isCancelRequested;
      final errMsg =
          cancelled ? 'B-Roll planning cancelled.' : 'Auto B-Roll Error: $e';
      if (mounted) {
        setState(() {
          _localStatus = errMsg;
          _localProgress = 0.0;
        });
      }
      widget.onStatusUpdate(false, errMsg, 0.0);
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  /// Full 1-Click Pipeline:
  /// 1) Reads existing C1 transcript OR auto-transcribes video audio via Whisper
  /// 2) Plans topic-adaptive ALWAYS-ENGLISH flat B-Rolls at exact timestamps
  /// 3) Renders each B-Roll as a transparent RGBA `.mov` via HyperFrames
  /// 4) Places all B-Rolls automatically on V2 at their exact timestamps!
  Future<void> _handleAutoGenerateAndRenderBRolls({
    bool reuseExistingPlan = false,
  }) async {
    if (_localBusy || widget.isProcessing) return;
    final ready =
        _engineStatus?.isFullyReady ?? HyperFramesService.isEngineInstalledSync;
    if (!ready) {
      widget.onStatusUpdate(
        false,
        'Please click "Download HyperFrames Engine" above first.',
        0.0,
      );
      return;
    }
    if (!reuseExistingPlan &&
        widget.activeVideoPath == null &&
        widget.existingCaptions.isEmpty) {
      widget.onStatusUpdate(
        false,
        'Add a video clip on V1 Timeline first to Auto-Generate B-Rolls.',
        0.0,
      );
      return;
    }

    final dims = _resolveDimensions();
    final renderedItems =
        <({String path, double startSec, double endSec, String title})>[];

    setState(() {
      _localBusy = true;
      _localProgress = 0.04;
      _localStatus = reuseExistingPlan
          ? 'Rendering planned English B-Rolls ($_fps FPS)...'
          : (widget.existingCaptions.isNotEmpty
              ? 'Reading C1 transcript & planning B-Rolls...'
              : 'Auto-transcribing video audio via Whisper...');
    });
    widget.onStatusUpdate(true, _localStatus, 0.04);

    try {
      BRollDirectorPlan plan;
      if (reuseExistingPlan &&
          _activeBRollPlan != null &&
          _activeBRollPlan!.cues.isNotEmpty) {
        plan = _activeBRollPlan!;
      } else {
        final transcript = await _resolveVideoTranscriptForBRoll();
        if (transcript.isEmpty) {
          throw Exception('No speech transcript available for Auto B-Roll.');
        }
        plan = await HyperFramesService.planAutoBRollsFromTranscript(
          transcript: transcript,
          totalVideoDurationSec: widget.activeVideoDurationSec,
          density: _brollDensity,
          preferGemini: true,
          preferTemplates: _brollPreferTemplates,
          availableCliTemplates: _cliTemplates,
          onStatus: (m) {
            if (mounted) {
              setState(() {
                _localStatus = m;
                _localProgress = 0.12;
              });
            }
            widget.onStatusUpdate(true, m, 0.12);
          },
        );
        if (mounted) setState(() => _activeBRollPlan = plan);
      }

      final total = plan.cues.length;
      for (int i = 0; i < total; i++) {
        if (HyperFramesService.isCancelRequested) break;
        final cue = plan.cues[i];
        final baseFrac = 0.14 + (i / total) * 0.84;
        final slice = 0.84 / total;

        cue.status = 'generating';
        if (mounted) {
          setState(() {
            _localStatus =
                'B-Roll ${cue.index}/$total (${cue.formattedRange}): Preparing "${cue.title}"...';
            _localProgress = baseFrac;
          });
        }
        widget.onStatusUpdate(true, _localStatus, baseFrac);

        try {
          final gen = await HyperFramesService.generateBRollOverlayHtml(
            plan: plan,
            cue: cue,
            width: dims.width,
            height: dims.height,
            fps: _fps,
            preferTemplates: _brollPreferTemplates,
            extraTemplates: _cliTemplates,
            useAiCustomHtml: _brollAiCustomHtml,
            onStatus: (m) {
              if (mounted) setState(() => _localStatus = m);
              widget.onStatusUpdate(true, m, baseFrac + slice * 0.15);
            },
          );
          if (HyperFramesService.isCancelRequested) break;

          cue.generatedHtml = gen.html;
          cue.usedGemini = gen.usedGemini;
          cue.status = 'rendering';
          if (mounted) {
            setState(() {
              _localStatus =
                  'B-Roll ${cue.index}/$total (${cue.formattedRange}): Rendering Transparent Overlay...';
              _localProgress = baseFrac + slice * 0.22;
            });
          }

          final movPath = await HyperFramesService.renderHtmlToVideo(
            htmlContent: gen.html,
            durationSec: cue.durationSec,
            width: dims.width,
            height: dims.height,
            fps: _fps,
            namePrefix: 'broll_${cue.index.toString().padLeft(2, '0')}_${cue.brollType}',
            removeGreenScreen: true, // Always 100% Transparent RGBA .mov for V2!
            onProgress: (msg, prog) {
              if (!mounted) return;
              final overall =
                  (baseFrac + slice * (0.22 + prog * 0.78)).clamp(0.14, 0.98);
              final label =
                  'B-Roll ${cue.index}/$total (${(prog * 100).round()}%) — ${cue.title}';
              setState(() {
                _localStatus = label;
                _localProgress = overall;
              });
              widget.onStatusUpdate(true, label, overall);
            },
          );

          cue.renderedPath = movPath;
          cue.status = 'done';
          renderedItems.add((
            path: movPath,
            startSec: cue.startSec,
            endSec: cue.endSec,
            title: cue.title,
          ));
          if (mounted) setState(() {});
        } catch (_) {
          if (HyperFramesService.isCancelRequested) break;
          cue.status = 'error';
          if (mounted) setState(() {});
        }
      }

      if (renderedItems.isNotEmpty) {
        final cancelled = HyperFramesService.isCancelRequested;
        final doneMsg = cancelled
            ? 'Stopped early — placed ${renderedItems.length}/$total transparent B-Rolls on V2!'
            : 'Auto B-Roll Done! Placed ${renderedItems.length} English Flat B-Rolls on V2 (${plan.videoTopic})!';
        if (mounted) {
          setState(() {
            _localStatus = doneMsg;
            _localProgress = 1.0;
            _localBusy = false;
          });
        }
        // Clear busy spinner BEFORE placing on V2!
        widget.onStatusUpdate(false, doneMsg, 1.0);
        widget.onOutputReady(renderedItems.last.path);
        if (widget.onAutoBRollsReady != null) {
          await widget.onAutoBRollsReady!(renderedItems);
        } else {
          for (final item in renderedItems) {
            await widget.onVideoReady(item.path, true);
          }
        }
      } else {
        final msg = HyperFramesService.isCancelRequested
            ? 'Auto B-Roll render cancelled.'
            : 'No B-Roll overlays could be rendered.';
        if (mounted) {
          setState(() {
            _localStatus = msg;
            _localProgress = 0.0;
          });
        }
        widget.onStatusUpdate(false, msg, 0.0);
      }
    } catch (e) {
      final cancelled = HyperFramesService.isCancelRequested;
      final errMsg =
          cancelled ? 'Auto B-Roll cancelled.' : 'Auto B-Roll Error: $e';
      if (mounted) {
        setState(() {
          _localStatus = errMsg;
          _localProgress = 0.0;
        });
      }
      widget.onStatusUpdate(false, errMsg, 0.0);
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Future<void> _showEditBRollCueDialog(BRollCueSpec cue) async {
    final titleCtrl = TextEditingController(text: cue.title);
    final subCtrl = TextEditingController(text: cue.subtitle);
    final metricCtrl = TextEditingController(text: cue.metricValue);
    final itemsCtrl = TextEditingController(text: cue.items.join('\n'));
    final startCtrl = TextEditingController(text: cue.startSec.toStringAsFixed(1));
    final endCtrl = TextEditingController(text: cue.endSec.toStringAsFixed(1));
    String bType = cue.brollType;
    String place = cue.placement;
    String selectedTplId = cue.templateId ?? '';
    final quickTemplates = _allTemplates
        .where((t) =>
            t.defaultGreenScreen ||
            const {
              'lower_third',
              'subscribe',
              'alert',
              'callout',
              'chart',
              'quote',
              'promo',
              'chapter',
              'timer',
              'kinetic',
            }.contains(t.layoutEngine))
        .take(80)
        .toList();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: const Color(0xFF151E32),
          title: Text(
            'Edit B-Roll #${cue.index} (${cue.formattedRange})',
            style: const TextStyle(fontSize: 13),
          ),
          content: SizedBox(
            width: 390,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: HyperFramesService.brollTypeLabels
                                  .containsKey(bType)
                              ? bType
                              : 'callout',
                          isDense: true,
                          dropdownColor: const Color(0xFF0F172A),
                          style: const TextStyle(
                              fontSize: 11, color: Colors.white),
                          decoration: const InputDecoration(
                            labelText: 'B-Roll Style',
                            isDense: true,
                          ),
                          items: [
                            for (final e
                                in HyperFramesService.brollTypeLabels.entries)
                              DropdownMenuItem(
                                value: e.key,
                                child: Text(e.value),
                              ),
                          ],
                          onChanged: (v) =>
                              setD(() => bType = v ?? 'callout'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: HyperFramesService.brollPlacementLabels
                                  .containsKey(place)
                              ? place
                              : 'top_right',
                          isDense: true,
                          dropdownColor: const Color(0xFF0F172A),
                          style: const TextStyle(
                              fontSize: 11, color: Colors.white),
                          decoration: const InputDecoration(
                            labelText: 'Screen Zone',
                            isDense: true,
                          ),
                          items: [
                            for (final e in HyperFramesService
                                .brollPlacementLabels.entries)
                              DropdownMenuItem(
                                value: e.key,
                                child: Text(e.value),
                              ),
                          ],
                          onChanged: (v) =>
                              setD(() => place = v ?? 'top_right'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: startCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          style: const TextStyle(
                              fontSize: 11.5, fontFamily: 'Consolas'),
                          decoration: const InputDecoration(
                            labelText: 'Start (sec)',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: endCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          style: const TextStyle(
                              fontSize: 11.5, fontFamily: 'Consolas'),
                          decoration: const InputDecoration(
                            labelText: 'End (sec)',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: titleCtrl,
                    style: const TextStyle(fontSize: 11.5),
                    decoration: const InputDecoration(
                      labelText: 'English Title',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: subCtrl,
                    style: const TextStyle(fontSize: 11.5),
                    decoration: const InputDecoration(
                      labelText: 'English Subtitle / Label',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: (selectedTplId.isEmpty ||
                            quickTemplates.any((t) => t.id == selectedTplId))
                        ? selectedTplId
                        : '',
                    isDense: true,
                    isExpanded: true,
                    dropdownColor: const Color(0xFF0F172A),
                    style: const TextStyle(fontSize: 10.5, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Reuse Existing Template (Fast Render)',
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Auto / Flat B-Roll Engine (No Template)'),
                      ),
                      for (final t in quickTemplates)
                        DropdownMenuItem(
                          value: t.id,
                          child: Text(
                            '${t.categoryLabel}: ${t.name}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setD(() => selectedTplId = v ?? ''),
                  ),
                  if (bType == 'counter') ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: metricCtrl,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold),
                      decoration: const InputDecoration(
                        labelText: 'Animated Metric Value (e.g. 5,000+, 98%, \$499)',
                        isDense: true,
                      ),
                    ),
                  ],
                  if (bType == 'bars' || bType == 'checklist') ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: itemsCtrl,
                      maxLines: 3,
                      style: const TextStyle(fontSize: 11),
                      decoration: InputDecoration(
                        labelText: bType == 'bars'
                            ? 'Bars (one per line, e.g. Speed: 92)'
                            : 'Bullets (one per line)',
                        isDense: true,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save B-Roll'),
            ),
          ],
        ),
      ),
    );

    if (saved == true && mounted) {
      final st = double.tryParse(startCtrl.text.trim()) ?? cue.startSec;
      final en = double.tryParse(endCtrl.text.trim()) ?? cue.endSec;
      setState(() {
        cue.brollType = bType;
        cue.placement = place;
        if (selectedTplId.isEmpty) {
          cue.templateId = null;
          cue.templateName = null;
        } else {
          final mTpl = _allTemplates
              .where((t) => t.id == selectedTplId)
              .firstOrNull;
          cue.templateId = mTpl?.id;
          cue.templateName = mTpl?.name;
        }
        cue.startSec = st.clamp(0.0, 99999.0).toDouble();
        cue.endSec = math.max(cue.startSec + 2.0, en);
        cue.title = titleCtrl.text.trim().isEmpty
            ? 'KEY INSIGHT'
            : titleCtrl.text.trim();
        cue.subtitle = subCtrl.text.trim();
        cue.metricValue = metricCtrl.text.trim();
        cue.items = itemsCtrl.text
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        cue.status = 'pending';
      });
    }
    titleCtrl.dispose();
    subCtrl.dispose();
    metricCtrl.dispose();
    itemsCtrl.dispose();
    startCtrl.dispose();
    endCtrl.dispose();
  }

  Widget _buildAutoBRollModeBody({
    required bool busy,
    required bool engineReady,
    required bool hasGeminiKey,
  }) {
    final th = StudioTheme.current;
    final hasVideo = widget.activeVideoPath != null;
    final capCount = widget.existingCaptions.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. TRANSCRIPT SOURCE STATUS BANNER
        Container(
          padding: const EdgeInsets.all(7.5),
          decoration: BoxDecoration(
            color: capCount > 0
                ? const Color(0xFF10B981).withAlpha(22)
                : const Color(0xFF06B6D4).withAlpha(20),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: capCount > 0
                  ? const Color(0xFF34D399).withAlpha(120)
                  : const Color(0xFF22D3EE).withAlpha(110),
            ),
          ),
          child: Row(
            children: [
              Icon(
                capCount > 0
                    ? Icons.subtitles_rounded
                    : Icons.graphic_eq_rounded,
                size: 14,
                color: capCount > 0
                    ? const Color(0xFF4ADE80)
                    : const Color(0xFF22D3EE),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      capCount > 0
                          ? 'Existing Transcript Detected ($capCount C1 blocks)'
                          : (hasVideo
                              ? 'Will Auto-Transcribe "${p.basename(widget.activeVideoPath!)}"'
                              : 'Add a video on V1 Timeline first'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 9.4,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const Text(
                      'Any spoken language → Crisp ENGLISH Flat B-Rolls on V2 (Face-Safe)',
                      style: TextStyle(fontSize: 8.4, color: Colors.white60),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 2. B-ROLL DENSITY SELECTOR (Low / Balanced / High — just like Auto-Emoji Density!)
        Row(
          children: [
            const Icon(Icons.tune_rounded,
                size: 12, color: Color(0xFF22D3EE)),
            const SizedBox(width: 4),
            const Text(
              'B-Roll Frequency (Density):',
              style: TextStyle(
                fontSize: 9.6,
                fontWeight: FontWeight.bold,
                color: Colors.white70,
              ),
            ),
            const Spacer(),
            Text(
              HyperFramesService.brollDensityOptions[_brollDensity]?.hint ?? '',
              style: const TextStyle(fontSize: 8.4, color: Color(0xFF67E8F9)),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            for (final e in HyperFramesService.brollDensityOptions.entries)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: InkWell(
                    onTap: busy
                        ? null
                        : () => setState(() => _brollDensity = e.key),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _brollDensity == e.key
                            ? const Color(0xFF06B6D4).withAlpha(46)
                            : th.bgInput,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: _brollDensity == e.key
                              ? const Color(0xFF22D3EE)
                              : th.border,
                          width: _brollDensity == e.key ? 1.3 : 0.85,
                        ),
                      ),
                      child: Text(
                        e.value.label,
                        style: TextStyle(
                          fontSize: 9.4,
                          fontWeight: _brollDensity == e.key
                              ? FontWeight.bold
                              : FontWeight.w500,
                          color: _brollDensity == e.key
                              ? Colors.white
                              : Colors.white60,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 7),

        // 2B. SMART REUSE EXISTING 492+ TEMPLATES TOGGLE
        Tooltip(
          message:
              'Automatically reuses matching built-in 492+ & CLI templates whenever possible for ultra-fast rendering; generates flat/custom graphics only when needed!',
          child: InkWell(
            onTap: busy
                ? null
                : () => setState(
                    () => _brollPreferTemplates = !_brollPreferTemplates),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7.5, vertical: 5.5),
              decoration: BoxDecoration(
                color: _brollPreferTemplates
                    ? const Color(0xFF10B981).withAlpha(32)
                    : th.bgInput,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: _brollPreferTemplates
                      ? const Color(0xFF34D399)
                      : th.border,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _brollPreferTemplates
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    size: 13.5,
                    color: _brollPreferTemplates
                        ? const Color(0xFF4ADE80)
                        : Colors.white54,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'Smart Reuse Ready Templates (${_allTemplates.length} Library) — Faster Render',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 9.1,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),

        // 3. FALLBACK ENGINE (Flat Pro Fast vs AI Custom GSAP) + RATIO
        Row(
          children: [
            Expanded(
              child: Tooltip(
                message: _brollAiCustomHtml
                    ? 'When no template matches, AI writes custom SVG + GSAP 3 HTML'
                    : 'When no template matches, uses built-in Flat Broadcast Engine (counters, bars, checklists)',
                child: InkWell(
                  onTap: busy
                      ? null
                      : () => setState(
                          () => _brollAiCustomHtml = !_brollAiCustomHtml),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 6.5),
                    decoration: BoxDecoration(
                      color: _brollAiCustomHtml
                          ? const Color(0xFFA855F7).withAlpha(36)
                          : const Color(0xFF10B981).withAlpha(28),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: _brollAiCustomHtml
                            ? const Color(0xFFC084FC)
                            : const Color(0xFF34D399),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _brollAiCustomHtml
                              ? Icons.auto_awesome_rounded
                              : Icons.bolt_rounded,
                          size: 13,
                          color: _brollAiCustomHtml
                              ? const Color(0xFFD8B4FE)
                              : const Color(0xFF6EE7B7),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            _brollAiCustomHtml
                                ? 'AI Custom HTML'
                                : 'Flat Pro (Fast)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 9.2,
                              fontWeight: FontWeight.bold,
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
            const SizedBox(width: 6),
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _ratioMode,
                isDense: true,
                dropdownColor: const Color(0xFF0F172A),
                style: const TextStyle(fontSize: 10.2, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Aspect Ratio',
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
          ],
        ),
        const SizedBox(height: 6),

        // 4. FPS SELECTOR
        _buildFpsPillSelector(busy: busy, accent: const Color(0xFF06B6D4)),
        const SizedBox(height: 8),

        // 5. PRIMARY ACTIONS: Plan B-Rolls | 1-Click Auto B-Roll -> V2
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: (busy || (!hasVideo && capCount == 0))
                  ? null
                  : _handlePlanAutoBRollsOnly,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF22D3EE),
                side: BorderSide(
                    color: const Color(0xFF06B6D4).withAlpha(150)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                minimumSize: const Size(0, 34),
              ),
              icon: const Icon(Icons.list_alt_rounded, size: 13.5),
              label: const Text(
                'Plan B-Rolls',
                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: (!engineReady || busy || (!hasVideo && capCount == 0))
                    ? null
                    : () => _handleAutoGenerateAndRenderBRolls(
                          reuseExistingPlan: false,
                        ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF06B6D4),
                  foregroundColor: Colors.black,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  minimumSize: const Size(0, 34),
                ),
                icon: Icon(
                  _localBusy
                      ? Icons.hourglass_top_rounded
                      : Icons.auto_awesome_motion_rounded,
                  size: 14.5,
                ),
                label: Text(
                  engineReady
                      ? (_localBusy
                          ? 'Building (${(_localProgress * 100).round()}%)...'
                          : '1-Click Auto B-Roll → V2')
                      : 'Download Engine Above',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 9.8,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),

        // 6. EDITABLE B-ROLL STORYBOARD LIST
        if (_activeBRollPlan != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: const Color(0xFF0A1020),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                  color: const Color(0xFF06B6D4).withAlpha(115)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.movie_filter_rounded,
                        size: 12.5, color: Color(0xFF22D3EE)),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Topic: ${_activeBRollPlan!.videoTopic} (${_activeBRollPlan!.cues.length} B-Rolls)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 9.6,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          if (_activeBRollPlan!.note.isNotEmpty)
                            Text(
                              _activeBRollPlan!.note,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 8.2,
                                color: _activeBRollPlan!.usedGemini
                                    ? const Color(0xFF6EE7B7)
                                    : const Color(0xFFFDE68A),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (!busy)
                      InkWell(
                        onTap: () => setState(() => _activeBRollPlan = null),
                        child: const Icon(Icons.close_rounded,
                            size: 13.5, color: Colors.white38),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                for (int i = 0; i < _activeBRollPlan!.cues.length; i++)
                  () {
                    final cue = _activeBRollPlan!.cues[i];
                    final acCol = _parseHex(cue.accentHex);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 4),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 5),
                      decoration: BoxDecoration(
                        color: th.bgInput,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: cue.status == 'done'
                              ? const Color(0xFF10B981).withAlpha(150)
                              : (cue.status == 'generating' ||
                                      cue.status == 'rendering')
                                  ? const Color(0xFF22D3EE)
                                  : th.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: acCol.withAlpha(36),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                  color: acCol.withAlpha(130), width: 0.7),
                            ),
                            child: Text(
                              cue.formattedRange,
                              style: TextStyle(
                                fontSize: 8.0,
                                fontFamily: 'Consolas',
                                fontWeight: FontWeight.bold,
                                color: acCol,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  cue.metricValue.isNotEmpty
                                      ? '${cue.title} (${cue.metricValue})'
                                      : cue.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 9.4,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                                Text(
                                  cue.templateName != null &&
                                          cue.templateName!.isNotEmpty
                                      ? 'TPL: ${cue.templateName} • ${HyperFramesService.brollPlacementLabels[cue.placement] ?? cue.placement}'
                                      : '${cue.brollType.toUpperCase()} • ${HyperFramesService.brollPlacementLabels[cue.placement] ?? cue.placement}${cue.subtitle.isNotEmpty ? " • ${cue.subtitle}" : ""}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 8.2,
                                    color: cue.templateName != null
                                        ? const Color(0xFF6EE7B7)
                                        : Colors.white60,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (cue.status == 'done')
                            const Padding(
                              padding: EdgeInsets.only(right: 3),
                              child: Icon(Icons.check_circle_rounded,
                                  size: 13, color: Color(0xFF34D399)),
                            ),
                          if (!busy) ...[
                            Tooltip(
                              message: 'Edit B-Roll #${cue.index}',
                              child: InkWell(
                                onTap: () => _showEditBRollCueDialog(cue),
                                child: const Padding(
                                  padding: EdgeInsets.all(3),
                                  child: Icon(Icons.edit_rounded,
                                      size: 12.5, color: Colors.white60),
                                ),
                              ),
                            ),
                            Tooltip(
                              message: 'Remove B-Roll #${cue.index}',
                              child: InkWell(
                                onTap: () {
                                  setState(() {
                                    _activeBRollPlan!.cues.removeAt(i);
                                  });
                                },
                                child: const Padding(
                                  padding: EdgeInsets.all(3),
                                  child: Icon(Icons.delete_outline_rounded,
                                      size: 12.5, color: Colors.redAccent),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  }(),
                if (_activeBRollPlan!.cues.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  ElevatedButton.icon(
                    onPressed: (!engineReady || busy)
                        ? null
                        : () => _handleAutoGenerateAndRenderBRolls(
                              reuseExistingPlan: true,
                            ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 7.5),
                      minimumSize: const Size(0, 30),
                    ),
                    icon: const Icon(Icons.layers_rounded, size: 14.5),
                    label: Text(
                      'Render ${_activeBRollPlan!.cues.length} B-Rolls ($_fps FPS) & Place on V2',
                      style: const TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _handleEnsureGsap() async {
    if (_localBusy || widget.isProcessing) return;
    setState(() {
      _localBusy = true;
      _localProgress = 0.2;
      _localStatus = 'Downloading Local GSAP 3 Motion Engine (~70 KB)...';
    });
    widget.onStatusUpdate(true, _localStatus, 0.2);
    try {
      final ok = await HyperFramesService.ensureGsapLibrary(
        onProgress: (m, pr) {
          if (!mounted) return;
          setState(() {
            _localStatus = m;
            _localProgress = pr;
          });
          widget.onStatusUpdate(true, m, pr);
        },
      );
      if (!mounted) return;
      final done = ok
          ? 'GSAP 3 Motion Physics Engine Ready Offline (~70 KB)!'
          : 'Could not download GSAP 3 (check internet and retry).';
      setState(() {
        _localStatus = done;
        _localProgress = ok ? 1.0 : 0.0;
      });
      widget.onStatusUpdate(false, done, ok ? 1.0 : 0.0);
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Widget _buildProBrainAndGsapPanel(StudioThemePalette th, bool busy) {
    final gsapReady = HyperFramesService.isGsapInstalledSync;
    final gsapOn = HyperFramesService.useGsapPhysics;
    final isCustom = HyperFramesService.aiModelId == 'custom_openai';
    final isPro = HyperFramesService.aiModelId == 'gemini-2.5-pro';

    return Container(
      padding: const EdgeInsets.all(7.5),
      decoration: BoxDecoration(
        color: const Color(0xFF0A1020),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: (isPro ? const Color(0xFFFACC15) : const Color(0xFF06B6D4))
              .withAlpha(110),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _showProSettings = !_showProSettings),
            borderRadius: BorderRadius.circular(5),
            child: Row(
              children: [
                Icon(
                  Icons.auto_awesome_rounded,
                  size: 12.5,
                  color: isPro
                      ? const Color(0xFFFACC15)
                      : const Color(0xFF22D3EE),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    'Pro AI: ${HyperFramesService.activeAiModelShortLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 9.4,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: gsapOn
                        ? const Color(0xFF10B981).withAlpha(38)
                        : Colors.white10,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: gsapOn
                          ? const Color(0xFF34D399)
                          : Colors.white24,
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    gsapOn
                        ? (gsapReady ? 'GSAP 3 ON' : 'GSAP Auto')
                        : 'CSS Only',
                    style: TextStyle(
                      fontSize: 8.0,
                      fontWeight: FontWeight.bold,
                      color: gsapOn
                          ? const Color(0xFF6EE7B7)
                          : Colors.white54,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  _showProSettings
                      ? Icons.expand_less_rounded
                      : Icons.tune_rounded,
                  size: 14,
                  color: Colors.white60,
                ),
              ],
            ),
          ),
          if (_showProSettings) ...[
            const SizedBox(height: 7),
            DropdownButtonFormField<String>(
              value: HyperFramesService.aiModelId,
              isDense: true,
              isExpanded: true,
              dropdownColor: const Color(0xFF0F172A),
              style: const TextStyle(fontSize: 9.8, color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'AI Brain Model (Graphics + 2D Cartoons)',
                isDense: true,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 7, vertical: 6),
              ),
              items: [
                for (final e in HyperFramesService.aiModelOptions.entries)
                  DropdownMenuItem(
                    value: e.key,
                    child: Text(e.value, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (v) {
                      if (v == null) return;
                      setState(() {
                        HyperFramesService.aiModelId = v;
                        HyperFramesService.saveProSettings();
                        _localStatus =
                            'AI Brain switched to ${HyperFramesService.activeAiModelShortLabel}';
                      });
                    },
            ),
            if (isCustom) ...[
              const SizedBox(height: 6),
              TextField(
                controller: _customUrlCtrl,
                enabled: !busy,
                style: const TextStyle(
                    fontSize: 9.5, fontFamily: 'Consolas', color: Colors.white),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: th.bgInput,
                  labelText: 'Endpoint URL (OpenRouter / LM Studio / Ollama)',
                  hintText: 'http://localhost:1234/v1/chat/completions',
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(5),
                    borderSide: BorderSide(color: th.border),
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _customModelCtrl,
                      enabled: !busy,
                      style: const TextStyle(
                          fontSize: 9.5,
                          fontFamily: 'Consolas',
                          color: Colors.white),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: th.bgInput,
                        labelText: 'Model ID',
                        hintText: 'anthropic/claude-sonnet-4',
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(5),
                          borderSide: BorderSide(color: th.border),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: TextField(
                      controller: _customKeyCtrl,
                      enabled: !busy,
                      obscureText: true,
                      style: const TextStyle(
                          fontSize: 9.5,
                          fontFamily: 'Consolas',
                          color: Colors.white),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: th.bgInput,
                        labelText: 'API Key (Optional for Local)',
                        hintText: 'sk-or-...',
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(5),
                          borderSide: BorderSide(color: th.border),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton(
                  onPressed: busy
                      ? null
                      : () {
                          HyperFramesService.customEndpointUrl =
                              _customUrlCtrl.text.trim();
                          HyperFramesService.customEndpointModel =
                              _customModelCtrl.text.trim();
                          HyperFramesService.customEndpointApiKey =
                              _customKeyCtrl.text.trim();
                          HyperFramesService.saveProSettings();
                          setState(() => _localStatus =
                              'Saved Custom AI Endpoint (${HyperFramesService.customEndpointModel})!');
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF06B6D4),
                    foregroundColor: Colors.black,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    minimumSize: const Size(0, 26),
                  ),
                  child: const Text(
                    'Save Custom AI',
                    style:
                        TextStyle(fontSize: 9.2, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: busy
                        ? null
                        : () {
                            setState(() {
                              HyperFramesService.useGsapPhysics =
                                  !HyperFramesService.useGsapPhysics;
                              HyperFramesService.saveProSettings();
                            });
                          },
                    borderRadius: BorderRadius.circular(5),
                    child: Row(
                      children: [
                        Icon(
                          gsapOn
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                          size: 14,
                          color: gsapOn
                              ? const Color(0xFF4ADE80)
                              : Colors.white54,
                        ),
                        const SizedBox(width: 5),
                        const Expanded(
                          child: Text(
                            'GSAP 3 Spring Physics + Canvas 2D FX',
                            style: TextStyle(
                              fontSize: 9.2,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (gsapOn && !gsapReady)
                  OutlinedButton(
                    onPressed: busy ? null : _handleEnsureGsap,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF6EE7B7),
                      side: BorderSide(
                          color: const Color(0xFF10B981).withAlpha(140)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      minimumSize: const Size(0, 24),
                    ),
                    child: const Text(
                      'Get GSAP (70 KB)',
                      style:
                          TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold),
                    ),
                  ),
              ],
            ),
                        const SizedBox(height: 6),
            InkWell(
              onTap: busy
                  ? null
                  : () {
                      setState(() {
                        HyperFramesService.useHyperFramesSkill =
                            !HyperFramesService.useHyperFramesSkill;
                        HyperFramesService.saveProSettings();
                      });
                    },
              borderRadius: BorderRadius.circular(5),
              child: Row(
                children: [
                  Icon(
                    HyperFramesService.useHyperFramesSkill
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    size: 14,
                    color: HyperFramesService.useHyperFramesSkill
                        ? const Color(0xFF4ADE80)
                        : Colors.white54,
                  ),
                  const SizedBox(width: 5),
                  const Expanded(
                    child: Text(
                      'HyperFrames Skill + Auto-Fix + Consistent Characters',
                      style: TextStyle(
                        fontSize: 9.2,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            InkWell(
              onTap: busy
                  ? null
                  : () {
                      setState(() {
                        HyperFramesService.useHyperFramesSkill =
                            !HyperFramesService.useHyperFramesSkill;
                        HyperFramesService.saveProSettings();
                      });
                    },
              borderRadius: BorderRadius.circular(5),
              child: Row(
                children: [
                  Icon(
                    HyperFramesService.useHyperFramesSkill
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    size: 14,
                    color: HyperFramesService.useHyperFramesSkill
                        ? const Color(0xFF4ADE80)
                        : Colors.white54,
                  ),
                  const SizedBox(width: 5),
                  const Expanded(
                    child: Text(
                      'HyperFrames Skill + Auto-Fix + Consistent Characters',
                      style: TextStyle(
                        fontSize: 9.2,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final busy = _localBusy || widget.isProcessing;
    final engineReady =
        _engineStatus?.isFullyReady ?? HyperFramesService.isEngineInstalledSync;
    final hasGeminiKey = HyperFramesService.isAiConfigured;
    final catTemplates = _templatesForCategory(_selectedCategoryId);
    final dropdownTplValue = catTemplates.any((t) => t.id == _selectedTemplate.id)
        ? _selectedTemplate.id
        : (catTemplates.isNotEmpty ? catTemplates.first.id : null);
    final totalTemplateCount = _allTemplates.length;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: th.bgSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: (_studioMode == 'cartoon'
                  ? const Color(0xFFA855F7)
                  : const Color(0xFF10B981))
              .withAlpha(115),
          width: 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // HEADER
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: _studioMode == 'cartoon'
                        ? const [Color(0xFFA855F7), Color(0xFFEC4899)]
                        : const [Color(0xFF10B981), Color(0xFF06B6D4)],
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(
                  _studioMode == 'cartoon'
                      ? Icons.animation_rounded
                      : Icons.auto_awesome_motion_rounded,
                  size: 13.5,
                  color: Colors.black,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'HyperFrames Motion Studio',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      '$totalTemplateCount Templates • ${HyperFramesService.useGsapPhysics ? "GSAP 3" : "CSS"} • 2D Cartoons',
                      style: const TextStyle(fontSize: 9, color: Colors.white54),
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

          // 1. ON-DEMAND ENGINE DOWNLOADER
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
                            ? 'HyperFrames CLI + Chrome ready (${_engineStatus?.nodeVersion ?? "Node 22+"})'
                            : 'On-Demand Engine (~180 MB) — downloaded once outside app build',
                        style: const TextStyle(
                          fontSize: 9.5,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                    if (engineReady && !busy)
                      Tooltip(
                        message:
                            'Remove downloaded HyperFrames Engine to free disk space',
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
                      if (!engineReady)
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
                        )
                      else
                        Expanded(
                          child: Text(
                            'Working (${(_localProgress * 100).round()}%)...',
                            style: const TextStyle(
                              fontSize: 9.8,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF6EE7B7),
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
                      color: _studioMode == 'cartoon'
                          ? const Color(0xFFA855F7)
                          : const Color(0xFF10B981),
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

          // PRO AI BRAIN + GSAP 3 MOTION ENGINE PANEL
          _buildProBrainAndGsapPanel(th, busy),
          const SizedBox(height: 8),

          // MODE SWITCHER (Templates | Auto B-Roll | 2D Cartoon)
          Row(
            children: [
              _buildModeTabButton(
                id: 'graphic',
                label: 'Templates',
                icon: Icons.grid_view_rounded,
                accent: const Color(0xFF10B981),
                busy: busy,
              ),
              const SizedBox(width: 4),
              _buildModeTabButton(
                id: 'broll',
                label: 'Auto B-Roll',
                icon: Icons.movie_filter_rounded,
                accent: const Color(0xFF06B6D4),
                busy: busy,
              ),
              const SizedBox(width: 4),
              _buildModeTabButton(
                id: 'cartoon',
                label: '2D Cartoon',
                icon: Icons.animation_rounded,
                accent: const Color(0xFFA855F7),
                busy: busy,
              ),
            ],
          ),
          const SizedBox(height: 8),

          if (_studioMode == 'broll')
            _buildAutoBRollModeBody(
              busy: busy,
              engineReady: engineReady,
              hasGeminiKey: hasGeminiKey,
            )
          else if (_studioMode == 'cartoon')
            _buildCartoonModeBody(
              busy: busy,
              engineReady: engineReady,
              hasGeminiKey: hasGeminiKey,
            )
          else ...[
            // 2. 492+ HYPERFRAMES TEMPLATES LIBRARY PICKER (Dropdown + Full Searchable Gallery!)
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF0A1020),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: const Color(0xFF10B981).withAlpha(95),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.layers_rounded,
                          size: 13, color: Color(0xFF34D399)),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          'Templates Library ($totalTemplateCount)',
                          style: const TextStyle(
                            fontSize: 9.8,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: busy ? null : _openTemplatesGalleryDialog,
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withAlpha(36),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: const Color(0xFF34D399).withAlpha(160),
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.search_rounded,
                                  size: 11, color: Color(0xFF6EE7B7)),
                              SizedBox(width: 3),
                              Text(
                                'Browse All',
                                style: TextStyle(
                                  fontSize: 8.8,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF6EE7B7),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Category Dropdown
                  DropdownButtonFormField<String>(
                    value: _selectedCategoryId,
                    isDense: true,
                    isExpanded: true,
                    dropdownColor: const Color(0xFF0F172A),
                    style: const TextStyle(fontSize: 10.2, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Template Category',
                      isDense: true,
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                    ),
                    items: [
                      for (final cat in HyperFramesService.templateCategories)
                        () {
                          final cnt = cat.id == 'all'
                              ? totalTemplateCount
                              : _templatesForCategory(cat.id).length;
                          if (cat.id == 'cli_official' && cnt == 0) {
                            return null;
                          }
                          return DropdownMenuItem<String>(
                            value: cat.id,
                            child: Text(
                              '${cat.label} ($cnt)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }(),
                    ].whereType<DropdownMenuItem<String>>().toList(),
                    onChanged: busy
                        ? null
                        : (v) {
                            if (v == null) return;
                            final list = _templatesForCategory(v);
                            setState(() {
                              _selectedCategoryId = v;
                              if (list.isNotEmpty &&
                                  !list.any(
                                      (t) => t.id == _selectedTemplate.id)) {
                                _selectedTemplate = list.first;
                                _greenScreenBg = list.first.defaultGreenScreen;
                                _durationSec = list.first.defaultDurationSec;
                                _promptCtrl.text = list.first.samplePrompt;
                              }
                            });
                          },
                  ),
                  const SizedBox(height: 6),

                  // Specific Template Dropdown inside chosen category
                  DropdownButtonFormField<String>(
                    value: dropdownTplValue,
                    isDense: true,
                    isExpanded: true,
                    dropdownColor: const Color(0xFF0F172A),
                    style: const TextStyle(fontSize: 10.2, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Choose Template (1-Click Apply)',
                      isDense: true,
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                    ),
                    items: [
                      for (final t in catTemplates)
                        DropdownMenuItem<String>(
                          value: t.id,
                          child: Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: _parseHex(t.accentHex),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  t.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (v) {
                            if (v == null) return;
                            final match = catTemplates.firstWhere(
                              (t) => t.id == v,
                              orElse: () => _selectedTemplate,
                            );
                            _applyTemplateSelection(match, updatePrompt: true);
                          },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // 3. PROMPT / TEXT INPUT (English OR Urdu)
            TextField(
              controller: _promptCtrl,
              enabled: !busy,
              maxLines: 3,
              style: const TextStyle(fontSize: 11, color: Colors.white),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: th.bgInput,
                labelText: 'Template Text / Prompt (Use | for Title | Subtitle)',
                hintText:
                    'e.g. Gulraiz Studio | Cinematic Intro (English or Urdu)...',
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

            // 4. DURATION & ASPECT RATIO ROW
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
                      DropdownMenuItem(value: 2.0, child: Text('2 sec')),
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
                const SizedBox(width: 6),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _ratioMode,
                    isDense: true,
                    dropdownColor: const Color(0xFF0F172A),
                    style: const TextStyle(fontSize: 10.5, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Aspect Ratio',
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
              ],
            ),
            const SizedBox(height: 6),

            // 4B. EXPLICIT 24 / 30 / 60 FPS PILL BAR!
            _buildFpsPillSelector(busy: busy, accent: const Color(0xFF10B981)),
            const SizedBox(height: 6),

            // 5. TOGGLES: Auto V2 + Key + Exact Template vs Gemini AI Remix
            Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message:
                        'Automatically strips Green Screen (#00FF00) into a 100% transparent overlay video & places on V2 above your footage!',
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
                                'Auto Remove Green',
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
                    message: _useGeminiRemix
                        ? 'Gemini AI creates a custom remix inspired by your selected template'
                        : 'Renders the EXACT selected template from the 492+ library instantly!',
                    child: InkWell(
                      onTap: busy
                          ? null
                          : () => setState(
                              () => _useGeminiRemix = !_useGeminiRemix),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 5),
                        decoration: BoxDecoration(
                          color: (_useGeminiRemix && hasGeminiKey)
                              ? const Color(0xFFA855F7).withAlpha(34)
                              : const Color(0xFF10B981).withAlpha(28),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: (_useGeminiRemix && hasGeminiKey)
                                ? const Color(0xFFC084FC)
                                : const Color(0xFF34D399),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              (_useGeminiRemix && hasGeminiKey)
                                  ? Icons.auto_awesome_rounded
                                  : Icons.bolt_rounded,
                              size: 13,
                              color: (_useGeminiRemix && hasGeminiKey)
                                  ? const Color(0xFFD8B4FE)
                                  : const Color(0xFF6EE7B7),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                (_useGeminiRemix && hasGeminiKey)
                                    ? 'AI Remix'
                                    : 'Exact Tpl',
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
                        ? 'Rendering (${(_localProgress * 100).round()}% • $_fps fps)...'
                        : 'Render Template ($_fps FPS) & Add to Timeline')
                    : 'Download Engine Above to Generate',
                style: const TextStyle(
                  fontSize: 10.2,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),

            // 7. OPTIONAL EXPANDABLE HTML EDITOR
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
                  onPressed:
                      (!engineReady || busy || _htmlCtrl.text.trim().isEmpty)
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
        ],
      ),
    );
  }
}
