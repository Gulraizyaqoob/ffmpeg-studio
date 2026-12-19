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
  final Future<void> Function(List<String> videoPaths, bool autoTransitions)?
      onMultiVideosReady;
  final void Function(String outputPath) onOutputReady;

  const HyperFramesCard({
    super.key,
    required this.isProcessing,
    required this.projectAspectRatio,
    required this.onStatusUpdate,
    required this.onVideoReady,
    this.onMultiVideosReady,
    required this.onOutputReady,
  });

  @override
  State<HyperFramesCard> createState() => _HyperFramesCardState();
}

class _HyperFramesCardState extends State<HyperFramesCard> {
  final TextEditingController _promptCtrl = TextEditingController();
  final TextEditingController _htmlCtrl = TextEditingController();
  final TextEditingController _storyPromptCtrl = TextEditingController();
  final TextEditingController _geminiKeyCtrl = TextEditingController();

  HyperFramesEngineStatus? _engineStatus;
  bool _checkingEngine = true;
  bool _localBusy = false;
  double _localProgress = 0.0;
  String _localStatus = '';

  // Mode: 'graphic' (Single Motion Graphic) | 'cartoon' (1-Min Auto Multi-Scene 2D Cartoon)
  String _studioMode = 'graphic';

  // Single Motion Graphic state
  String _selectedPreset = 'intro';
  double _durationSec = 5.0;
  String _ratioMode = 'auto'; // 'auto', '16:9', '9:16', '1:1'
  int _fps = 30;
  bool _greenScreenBg = false;
  bool _useGeminiAi = true;
  bool _showHtmlEditor = false;

  // 1-Minute Auto Multi-Scene 2D Cartoon state
  String _cartoonArtStyle = 'flat_vector';
  int _cartoonSceneCount = 8; // 6, 7, 8
  double _cartoonTotalSec = 60.0; // 30, 45, 60, 90
  bool _cartoonIncludeCaptions = true;
  bool _cartoonAutoTransitions = true;
  CartoonStoryboardPlan? _activeStoryboard;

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

  static const String _sampleCartoonStory =
      'A young graphic designer works late at night on his laptop with a steaming cup of chai. Suddenly, an urgent client revision alert flashes on screen. He pauses to think, and a glowing breakthrough idea sparks above his head. With full focus, he starts crafting bold colors and smooth animations. As morning light rises, his new cartoon scene comes alive. He adds cinematic transitions in his motion studio. The video goes viral and he celebrates his big milestone with a golden trophy. Consistency and creativity always win in the end.';

  @override
  void initState() {
    super.initState();
    AiToolsService.loadGeminiSettings();
    _geminiKeyCtrl.text = AiToolsService.geminiApiKey;
    _promptCtrl.text = _presets.first.samplePrompt;
    _storyPromptCtrl.text = _sampleCartoonStory;
    _refreshStatus();
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    _htmlCtrl.dispose();
    _storyPromptCtrl.dispose();
    _geminiKeyCtrl.dispose();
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
    final ready =
        _engineStatus?.isFullyReady ?? HyperFramesService.isEngineInstalledSync;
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
        preferGemini: _useGeminiAi,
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

  /// Full 1-Click Pipeline: Plans 6-8 consistent scenes (or uses edited storyboard),
  /// codes & renders each 2D SVG cartoon scene sequentially, and joins them on V1 Timeline!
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
          ? 'Starting multi-scene 2D cartoon render...'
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
          preferGemini: _useGeminiAi,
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
        if (HyperFramesService.isCancelRequested || !mounted) break;
        final sc = plan.scenes[i];
        final baseFrac = 0.08 + (i / totalScenes) * 0.90;
        final sliceSpan = 0.90 / totalScenes;

        setState(() {
          sc.status = 'generating';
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
            preferGemini: _useGeminiAi,
            onStatus: (m) {
              if (!mounted) return;
              setState(() => _localStatus = m);
              widget.onStatusUpdate(true, m, baseFrac + sliceSpan * 0.15);
            },
          );
          if (HyperFramesService.isCancelRequested || !mounted) break;

          sc.generatedHtml = gen.html;
          sc.usedGemini = gen.usedGemini;
          if (gen.usedGemini && i + 1 < totalScenes) {
            // Brief pacing pause to avoid Gemini Free Tier 429 RPM spikes
            await Future.delayed(const Duration(milliseconds: 1100));
          }
          setState(() {
            sc.status = 'rendering';
            _localStatus =
                'Scene ${sc.index}/$totalScenes ("${sc.title}"): Rendering MP4...';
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
                  'Scene ${sc.index}/$totalScenes (${(prog * 100).round()}%) — ${sc.title}';
              setState(() {
                _localStatus = label;
                _localProgress = overall;
              });
              widget.onStatusUpdate(true, label, overall);
            },
          );

          if (!mounted) break;
          sc.renderedPath = mp4Path;
          sc.status = 'done';
          renderedPaths.add(mp4Path);
          setState(() {});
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

      if (!mounted) return;
      if (renderedPaths.isNotEmpty) {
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
        final cancelled = HyperFramesService.isCancelRequested;
        final doneMsg = cancelled
            ? 'Stopped early — added ${renderedPaths.length}/$totalScenes rendered cartoon scenes to Timeline!'
            : '2D Cartoon Ready! Joined ${renderedPaths.length} scenes (~${plan.totalDurationSec.round()}s) on Timeline!';
        setState(() {
          _localStatus = doneMsg;
          _localProgress = 1.0;
        });
        widget.onStatusUpdate(false, doneMsg, 1.0);
      } else {
        final msg = HyperFramesService.isCancelRequested
            ? 'Cartoon render cancelled.'
            : 'No cartoon scenes could be rendered.';
        setState(() {
          _localStatus = msg;
          _localProgress = 0.0;
        });
        widget.onStatusUpdate(false, msg, 0.0);
      }
    } catch (e) {
      if (!mounted) return;
      final cancelled = HyperFramesService.isCancelRequested;
      final errMsg =
          cancelled ? 'Cartoon render cancelled.' : 'Cartoon Error: $e';
      setState(() {
        _localStatus = errMsg;
        _localProgress = 0.0;
      });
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
        // 0. INLINE GEMINI API KEY STATUS (So user can paste key right here if missing!)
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
                                _useGeminiAi = true;
                                _localStatus = 'Gemini API Key saved! Ready for AI 2D Cartoons.';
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
        const SizedBox(height: 8),

        // 2. FULL STORY PROMPT (English or Urdu)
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

        // 4. CARTOON OPTIONS: On-Screen Captions + Auto Transitions + Gemini AI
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
                  : 'Add Gemini API Key in Text tab for custom AI cartoons (Offline SVG fallback active)',
              child: InkWell(
                onTap: busy
                    ? null
                    : () => setState(() => _useGeminiAi = !_useGeminiAi),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                  decoration: BoxDecoration(
                    color: (_useGeminiAi && hasGeminiKey)
                        ? const Color(0xFFA855F7).withAlpha(36)
                        : th.bgInput,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: (_useGeminiAi && hasGeminiKey)
                          ? const Color(0xFFC084FC)
                          : th.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        (_useGeminiAi && hasGeminiKey)
                            ? Icons.auto_awesome_rounded
                            : Icons.widgets_rounded,
                        size: 12,
                        color: (_useGeminiAi && hasGeminiKey)
                            ? const Color(0xFFD8B4FE)
                            : Colors.white54,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        (_useGeminiAi && hasGeminiKey) ? 'AI' : 'Off',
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

        // 5. ACTION BUTTONS: Plan Scenes First | 1-Click Auto Generate & Render All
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
                          : 'Auto Render $_cartoonSceneCount Scenes (~${perScene}s ea)')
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
                        if (!busy)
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
                    'Render All ${_activeStoryboard!.scenes.length} Edited Scenes & Add to Timeline',
                    style: const TextStyle(
                      fontSize: 9.6,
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

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final busy = _localBusy || widget.isProcessing;
    final engineReady =
        _engineStatus?.isFullyReady ?? HyperFramesService.isEngineInstalledSync;
    final hasGeminiKey = AiToolsService.geminiApiKey.trim().isNotEmpty;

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
          // HEADER: HyperFrames Motion Graphics + Engine Ready Badge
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
                      'Motion Graphics • 1-Min Multi-Scene 2D Cartoons',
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

          // MODE SWITCHER: Motion Graphic vs 1-Min 2D Cartoon Storyboard
          Row(
            children: [
              _buildModeTabButton(
                id: 'graphic',
                label: 'Motion Graphic',
                icon: Icons.auto_awesome_motion_rounded,
                accent: const Color(0xFF10B981),
                busy: busy,
              ),
              const SizedBox(width: 6),
              _buildModeTabButton(
                id: 'cartoon',
                label: '1-Min 2D Cartoon',
                icon: Icons.animation_rounded,
                accent: const Color(0xFFA855F7),
                busy: busy,
              ),
            ],
          ),
          const SizedBox(height: 8),

          if (_studioMode == 'cartoon')
            _buildCartoonModeBody(
              busy: busy,
              engineReady: engineReady,
              hasGeminiKey: hasGeminiKey,
            )
          else ...[
            // 2. QUICK GRAPHIC PRESETS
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

            // 5. TOGGLES: Auto V2 + Key + Gemini AI Code Gen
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
