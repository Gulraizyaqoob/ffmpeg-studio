import 'dart:io';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../models/documentary_project.dart';
import '../services/documentary_motion_service.dart';
import '../services/documentary_studio_service.dart';
import '../services/free_image_provider_service.dart';
import '../services/pollinations_image_service.dart';
import '../services/piper_tts_service.dart';
import '../services/skill_importer_service.dart';
import 'color_picker_dialog.dart';
import 'free_image_provider_settings_card.dart';
import 'scene_card_tile.dart';
import 'piper_voice_manager_dialog.dart';

/// Modular 5-Step Documentary Studio & Skill Importer panel for the AI Tab:
/// Step 1: Titles & Setup
/// Step 2: TTS-Ready Script & Audio
/// Step 3: Continuity Bible & Scene Breakdown
/// Step 4: Pollinations.ai Image Generation + Local FFmpeg 4K UHD Upscaler
/// Step 5: Smooth Ken Burns Zoom/Pan, Whisper Voice Sync & 1-Click Timeline Assembly
class DocumentaryStudioPanel extends StatefulWidget {
  final bool isProcessing;
  final String whisperModel;
  final Set<String> protectedSourcePaths;
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final Future<void> Function({
    required List<String> clipPaths,
    required bool useCrossfade,
    String? voiceoverPath,
    String? duckedMusicPath,
  }) onAssembleToTimeline;
  final Future<void> Function(String videoPath) onRenderedVideoReady;
  final void Function(String outputPath) onOutputReady;

  const DocumentaryStudioPanel({
    super.key,
    required this.isProcessing,
    required this.whisperModel,
    required this.protectedSourcePaths,
    required this.onStatusUpdate,
    required this.onAssembleToTimeline,
    required this.onRenderedVideoReady,
    required this.onOutputReady,
  });

  @override
  State<DocumentaryStudioPanel> createState() => _DocumentaryStudioPanelState();
}

class _DocumentaryStudioPanelState extends State<DocumentaryStudioPanel> {
  late DocumentaryProject _project;
  final TextEditingController _topicCtrl = TextEditingController();
  final TextEditingController _customLangCtrl = TextEditingController();
  final TextEditingController _selectedTitleCtrl = TextEditingController();
  final TextEditingController _scriptCtrl = TextEditingController();
  final TextEditingController _bibleCtrl = TextEditingController();
  final TextEditingController _visualStyleCtrl = TextEditingController();

  List<WorkflowSkillTemplate> _skills = const [];
  String _ttsEngine = 'edge';
  String _piperVoiceId = 'en_US-lessac-medium';
  List<PiperVoice> _installedPiperVoices = const [];
  double _piperLengthScale = 1.0;
  double _piperNoiseScale = 0.667;
  double _piperSentenceSilence = 0.2;

  @override
  void initState() {
    super.initState();
    FreeImageProviderService.loadSettings();
    final fSettings = FreeImageProviderService.settings;
    _project = DocumentaryProject(
      id: 'doc_${DateTime.now().millisecondsSinceEpoch % 1000000}',
      autoCropWatermark: fSettings.autoCropPollinationsWatermark,
    );
    _visualStyleCtrl.text = _project.lockedVisualStyle;
    _skills = SkillImporterService.listSkills();
    _loadPiperVoices();
  }

  @override
  void dispose() {
    _topicCtrl.dispose();
    _customLangCtrl.dispose();
    _selectedTitleCtrl.dispose();
    _scriptCtrl.dispose();
    _bibleCtrl.dispose();
    _visualStyleCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPiperVoices() async {
    try {
      final voices = await PiperTtsService.installedVoices();
      if (!mounted) return;
      setState(() {
        _installedPiperVoices = voices;
        if (!voices.any((voice) => voice.id == _piperVoiceId) &&
            voices.isNotEmpty) {
          _piperVoiceId = voices.first.id;
        }
      });
    } catch (error) {
      if (mounted) {
        widget.onStatusUpdate(false, 'Piper voice scan failed: $error', 0.0);
      }
    }
  }

  List<PiperVoice> get _availablePiperVoices {
    final language = _project.effectiveNarrationLanguage.toLowerCase();
    final String code;
    if (language.contains('english')) {
      code = 'en';
    } else if (language.contains('urdu')) {
      code = 'ur';
    } else if (language.contains('arabic')) {
      code = 'ar';
    } else if (language.contains('german')) {
      code = 'de';
    } else if (language.contains('french')) {
      code = 'fr';
    } else if (language.contains('italian')) {
      code = 'it';
    } else if (language.contains('polish')) {
      code = 'pl';
    } else if (language.contains('spanish')) {
      code = 'es';
    } else {
      code = '';
    }
    final supported = code.isEmpty
        ? <String>{}
        : PiperTtsService.voicesForLanguage(code)
            .map((voice) => voice.id)
            .toSet();
    return _installedPiperVoices
        .where((voice) {
          if (supported.contains(voice.id)) return true;
          if (voice.quality != 'Custom') return false;
          if (code.isEmpty) return true;
          return voice.id.toLowerCase().startsWith('${code}_') ||
              voice.id.toLowerCase().startsWith('$code-');
        })
        .toList();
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
              onChanged: widget.isProcessing ? null : onChanged,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ],
      );

  Future<void> _importSkill() async {
    if (widget.isProcessing) return;
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import Workflow Skill (SKILL.md or .zip)',
      type: FileType.custom,
      allowedExtensions: const ['md', 'zip', 'txt'],
    );
    final filePath = res?.files.single.path;
    if (filePath == null || !mounted) return;

    try {
      final imported = await SkillImporterService.importSkillFile(filePath);
      if (!mounted) return;
      setState(() {
        _skills = SkillImporterService.listSkills();
        _project.activeSkillTemplateId = imported.id;
        if (imported.lockedVisualStyle.isNotEmpty) {
          _project.lockedVisualStyle = imported.lockedVisualStyle;
          _visualStyleCtrl.text = imported.lockedVisualStyle;
        }
      });
      widget.onStatusUpdate(
        false,
        'Imported Skill "${imported.name}" (${imported.rules.length} rules • Narration Language override: ${_project.effectiveNarrationLanguage})',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Skill Import Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  // ==================== STEP 1 ACTIONS ====================
  Future<void> _generateTitles() async {
    if (widget.isProcessing) return;
    _project.topic = _topicCtrl.text.trim();
    _project.customLanguageName = _customLangCtrl.text.trim();
    if (_project.topic.isEmpty) {
      widget.onStatusUpdate(false, 'Enter a documentary topic first.', 0.0);
      return;
    }
    widget.onStatusUpdate(true, 'Generating documentary titles...', 0.10);
    try {
      final res = await DocumentaryStudioService.generateTitleIdeas(
        project: _project,
        onProgress: (m, pr) => widget.onStatusUpdate(true, m, pr),
      );
      if (!mounted) return;
      setState(() {
        _project.titleIdeas = res.ideas;
        if (res.ideas.isNotEmpty && _project.selectedTitle.isEmpty) {
          _project.selectedTitle = res.ideas.first.title;
          _project.selectedHook = res.ideas.first.hook;
          _selectedTitleCtrl.text = _project.selectedTitle;
        }
      });
      widget.onStatusUpdate(
        false,
        'Generated ${res.ideas.length} titles (${res.backend}). Select one and confirm Step 1.',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Title Generation Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  // ==================== STEP 2 ACTIONS ====================
  Future<void> _generateScript() async {
    if (widget.isProcessing) return;
    _project.selectedTitle = _selectedTitleCtrl.text.trim().isNotEmpty
        ? _selectedTitleCtrl.text.trim()
        : _project.topic;
    _project.customLanguageName = _customLangCtrl.text.trim();
    widget.onStatusUpdate(true, 'Writing TTS-ready documentary script...', 0.12);
    try {
      final res = await DocumentaryStudioService.generateTtsScript(
        project: _project,
        onProgress: (m, pr) => widget.onStatusUpdate(true, m, pr),
      );
      if (!mounted) return;
      setState(() {
        _project.ttsScript = res.script;
        _scriptCtrl.text = res.script;
      });
      widget.onStatusUpdate(
        false,
        'TTS Script ready (${_project.scriptWordCount} words, ${res.backend}).',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Script Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  Future<void> _generateVoiceover() async {
    if (widget.isProcessing) return;
    if (_ttsEngine == 'piper' &&
        !_availablePiperVoices.any((voice) => voice.id == _piperVoiceId)) {
      widget.onStatusUpdate(
        false,
        'Install a Piper voice compatible with the narration language first.',
        0.0,
      );
      return;
    }
    _project.ttsScript = DocumentaryStudioService.sanitizeTtsScript(_scriptCtrl.text);
    _scriptCtrl.text = _project.ttsScript;
    if (_project.ttsScript.isEmpty) {
      widget.onStatusUpdate(false, 'Generate or paste a script first.', 0.0);
      return;
    }
    widget.onStatusUpdate(true, 'Generating documentary voiceover...', 0.10);
    try {
      final wavPath = await DocumentaryStudioService.generateVoiceoverAudio(
        project: _project,
        ttsEngine: _ttsEngine,
        piperVoiceId: _piperVoiceId,
        piperLengthScale: _piperLengthScale,
        piperNoiseScale: _piperNoiseScale,
        piperSentenceSilence: _piperSentenceSilence,
        onProgress: (m, pr) => widget.onStatusUpdate(true, m, pr),
      );
      if (!mounted) return;
      setState(() => _project.voiceoverAudioPath = wavPath);
      widget.onOutputReady(wavPath);
      widget.onStatusUpdate(
        false,
        'Voiceover ready: ${p.basename(wavPath)}',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Voiceover Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  Future<void> _pickVoiceoverAudio() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Load Documentary Voiceover Audio (.mp3/.wav)',
      type: FileType.audio,
    );
    final path = res?.files.single.path;
    if (path != null && mounted) {
      setState(() => _project.voiceoverAudioPath = path);
      widget.onStatusUpdate(
        false,
        'Loaded Voiceover Audio: ${p.basename(path)}',
        0.0,
      );
    }
  }

  // ==================== STEP 3 ACTIONS ====================
  Future<void> _generateScenesAndBible() async {
    if (widget.isProcessing) return;
    _project.ttsScript = DocumentaryStudioService.sanitizeTtsScript(_scriptCtrl.text);
    _project.lockedVisualStyle = _visualStyleCtrl.text.trim().isEmpty
        ? DocumentaryProject.defaultLockedVisualStyle
        : _visualStyleCtrl.text.trim();
    widget.onStatusUpdate(
      true,
      'Building Continuity Bible & ${_project.sceneCount} scenes...',
      0.10,
    );
    try {
      final res = await DocumentaryStudioService.generateContinuityAndScenes(
        project: _project,
        onProgress: (m, pr) => widget.onStatusUpdate(true, m, pr),
      );
      if (!mounted) return;
      setState(() {
        _project.continuityBible = res.continuityBible;
        _project.scenes = res.scenes;
        _bibleCtrl.text = res.continuityBible.bullets.join('\n');
      });
      widget.onStatusUpdate(
        false,
        'Continuity Bible & ${res.scenes.length} scenes ready (${res.backend})!',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Scene Breakdown Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  void _syncEditedBibleFromText() {
    final bullets = _bibleCtrl.text
        .split('\n')
        .map((e) => e.replaceFirst(RegExp(r'^[-*•\d.)\s]+'), '').trim())
        .where((e) => e.isNotEmpty)
        .toList();
    _project.continuityBible = ContinuityBible(bullets: bullets);
    _project.lockedVisualStyle = _visualStyleCtrl.text.trim().isEmpty
        ? DocumentaryProject.defaultLockedVisualStyle
        : _visualStyleCtrl.text.trim();
  }

  // ==================== STEP 4 ACTIONS ====================
  Future<void> _generateAllPollinationsImages() async {
    if (widget.isProcessing) return;
    _syncEditedBibleFromText();
    widget.onStatusUpdate(
      true,
      'Starting 100% Free Multi-Provider Image Queue...',
      0.04,
    );
    try {
      final count = await FreeImageProviderService.generateAllPendingScenes(
        project: _project,
        onSceneUpdated: (_) {
          if (mounted) setState(() {});
        },
        onProgress: (m, pr) => widget.onStatusUpdate(true, m, pr),
      );
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Free Image Queue finished: $count scene image(s) generated!',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Image Generator Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  Future<void> _regenerateSingleSceneDialog(DocumentaryScene scene) async {
    if (widget.isProcessing) return;
    _syncEditedBibleFromText();
    final promptCtrl = TextEditingController(text: scene.imagePrompt);
    int nextSeed = scene.seed + 101 + math.Random().nextInt(899);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: StudioTheme.current.bgPanel,
          title: Text(
            'Regenerate Scene ${scene.paddedNum}',
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: promptCtrl,
                  maxLines: 4,
                  style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Scene Visual Prompt (English)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(
                      'New Seed: $nextSeed',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF67E8F9),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => setDlg(
                        () => nextSeed = 10000 + math.Random().nextInt(899999),
                      ),
                      icon: const Icon(Icons.casino_rounded, size: 14),
                      label: const Text('Roll Seed', style: TextStyle(fontSize: 11)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.of(ctx).pop(true),
              icon: const Icon(Icons.refresh_rounded, size: 14),
              label: const Text('Regenerate Image'),
            ),
          ],
        ),
      ),
    );

    final editedPrompt = promptCtrl.text.trim();
    promptCtrl.dispose();
    if (ok != true || !mounted) return;

    setState(() {
      if (editedPrompt.isNotEmpty) scene.imagePrompt = editedPrompt;
      scene.seed = nextSeed;
      scene.status = 'generating';
    });
    widget.onStatusUpdate(
      true,
      'Regenerating Scene ${scene.paddedNum} (seed $nextSeed)...',
      0.20,
    );
    try {
      final res = await FreeImageProviderService.generateSingleSceneImage(
        project: _project,
        scene: scene,
        onStatus: (m) => widget.onStatusUpdate(true, m, 0.55),
      );
      if (!mounted) return;
      setState(() {});
      widget.onStatusUpdate(
        false,
        'Scene ${scene.paddedNum} regenerated via ${res.usedProvider.shortBadge}!',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {});
      widget.onStatusUpdate(
        false,
        'Regenerate Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  Future<void> _swapSingleSceneLocalImage(DocumentaryScene scene) async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Select Local Image for Scene ${scene.paddedNum}',
      type: FileType.image,
    );
    final path = res?.files.single.path;
    if (path != null && mounted) {
      setState(() {
        scene.rawImagePath = path;
        scene.upscaled4kImagePath = null;
        scene.status = 'image_ready';
        scene.errorMessage = null;
      });
    }
  }

  Future<void> _importLocalImagesFolder() async {
    final folder = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Import Local Scene Images Folder',
    );
    if (folder == null || !mounted) return;
    try {
      final n = await PollinationsImageService.importLocalImagesFolder(
        project: _project,
        folderPath: folder,
      );
      if (!mounted) return;
      setState(() {});
      widget.onStatusUpdate(
        false,
        'Imported $n local image(s) into scenes 01..${n.toString().padLeft(2, "0")}!',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Import Folder Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  Future<void> _upscaleAllTo4k() async {
    if (widget.isProcessing) return;
    widget.onStatusUpdate(
      true,
      'Upscaling all scene images to 4K UHD (3840x2160)...',
      0.06,
    );
    try {
      final count = await DocumentaryMotionService.upscaleAllScenesTo4k(
        project: _project,
        onSceneUpdated: (_) {
          if (mounted) setState(() {});
        },
        onProgress: (m, pr) => widget.onStatusUpdate(true, m, pr),
      );
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Upscaled $count scene(s) to verified 4K UHD (3840x2160)!',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        '4K Upscale Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  Future<void> _export4kZip() async {
    if (widget.isProcessing) return;
    widget.onStatusUpdate(
      true,
      'Validating 3840x2160 scenes & exporting ZIP...',
      0.10,
    );
    try {
      final res = await DocumentaryMotionService.export4kImagesZip(
        project: _project,
        onProgress: (m, pr) => widget.onStatusUpdate(true, m, pr),
      );
      if (!mounted) return;
      widget.onOutputReady(res.zipPath);
      widget.onStatusUpdate(
        false,
        'Exported ${p.basename(res.zipPath)} (${res.validatedCount} verified 3840x2160 PNGs)!',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'ZIP Export Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  // ==================== STEP 5 ACTIONS ====================
  Future<void> _syncScenesToVoiceover() async {
    if (widget.isProcessing) return;
    widget.onStatusUpdate(
      true,
      'Syncing scenes to voiceover via Whisper + Audio Cues...',
      0.08,
    );
    try {
      final totalSec = await DocumentaryMotionService.syncScenesToVoiceover(
        project: _project,
        whisperModel: widget.whisperModel,
        onProgress: (m, pr) => widget.onStatusUpdate(true, m, pr),
      );
      if (!mounted) return;
      setState(() {});
      widget.onStatusUpdate(
        false,
        'Synced ${_project.scenes.length} scenes cleanly to ${totalSec.toStringAsFixed(1)}s voiceover!',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Voice Sync Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  Future<void> _pickBackgroundMusic() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Select Background Music (.mp3/.wav)',
      type: FileType.audio,
    );
    final path = res?.files.single.path;
    if (path != null && mounted) {
      setState(() => _project.backgroundMusicPath = path);
      widget.onStatusUpdate(
        false,
        'Background Music selected (will auto-loop & duck to -16 dB): ${p.basename(path)}',
        0.0,
      );
    }
  }

  Future<void> _renderAllMotionClips() async {
    if (widget.isProcessing) return;
    widget.onStatusUpdate(
      true,
      'Rendering smooth anti-jitter Ken Burns clips...',
      0.05,
    );
    try {
      final count = await DocumentaryMotionService.renderAllSceneClips(
        project: _project,
        protectedSourcePaths: widget.protectedSourcePaths,
        onSceneUpdated: (_) {
          if (mounted) setState(() {});
        },
        onProgress: (m, pr) => widget.onStatusUpdate(true, m, pr),
      );
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Rendered $count smooth Ken Burns clip(s) (${_project.outputResolution.label})!',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Motion Render Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  Future<void> _assembleToTimeline() async {
    if (widget.isProcessing) return;
    final clips = _project.scenes
        .where((s) =>
            s.renderedClipPath != null && File(s.renderedClipPath!).existsSync())
        .map((s) => s.renderedClipPath!)
        .toList();
    if (clips.isEmpty) {
      widget.onStatusUpdate(
        false,
        'Render Zoom/Pan video clips first before assembling to timeline.',
        0.0,
      );
      return;
    }

    widget.onStatusUpdate(true, 'Assembling Documentary onto Timeline...', 0.25);
    try {
      String? duckedBgm;
      if (_project.backgroundMusicPath != null &&
          File(_project.backgroundMusicPath!).existsSync()) {
        final totalDur = _project.scenes
            .fold<double>(0.0, (sum, s) => sum + s.durationSec);
        duckedBgm = await DocumentaryMotionService.prepareDuckedBackgroundMusic(
          project: _project,
          musicPath: _project.backgroundMusicPath!,
          targetDurationSec: totalDur,
        );
      }
      await widget.onAssembleToTimeline(
        clipPaths: clips,
        useCrossfade: _project.useCrossfade,
        voiceoverPath: _project.voiceoverAudioPath,
        duckedMusicPath: duckedBgm,
      );
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Assembled ${clips.length} documentary clips onto V1${_project.voiceoverAudioPath != null ? " + Voiceover on A1" : ""}${duckedBgm != null ? " + -16 dB Music on A2" : ""}!',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Assembly Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  Future<void> _renderFullDocumentary() async {
    if (widget.isProcessing) return;
    widget.onStatusUpdate(true, 'Rendering Full Documentary MP4...', 0.08);
    try {
      final outPath = await DocumentaryMotionService.renderFullDocumentaryMp4(
        project: _project,
        onProgress: (m, pr) => widget.onStatusUpdate(true, m, pr),
      );
      if (!mounted) return;
      widget.onOutputReady(outPath);
      await widget.onRenderedVideoReady(outPath);
      widget.onStatusUpdate(
        false,
        'Full Documentary MP4 Ready: ${p.basename(outPath)}',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'Full Render Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  Widget _stepPill(int stepNum, String label) {
    final active = _project.currentStep == stepNum;
    final done = _project.currentStep > stepNum;
    return InkWell(
      onTap: () => setState(() => _project.currentStep = stepNum),
      borderRadius: BorderRadius.circular(5),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF06B6D4).withValues(alpha: 0.25)
              : (done
                  ? const Color(0xFF10B981).withValues(alpha: 0.16)
                  : StudioTheme.current.bgInput),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: active
                ? const Color(0xFF22D3EE)
                : (done
                    ? const Color(0xFF10B981).withValues(alpha: 0.5)
                    : StudioTheme.current.border),
          ),
        ),
        child: Text(
          '$stepNum. $label',
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            color: active
                ? const Color(0xFF67E8F9)
                : (done ? const Color(0xFF34D399) : Colors.white60),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final busy = widget.isProcessing;
    final activeSkill = SkillImporterService.byId(_project.activeSkillTemplateId);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: th.bgSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFF06B6D4).withValues(alpha: 0.50),
        ),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: true,
          tilePadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          leading: const Icon(
            Icons.movie_filter_rounded,
            size: 16,
            color: Color(0xFF22D3EE),
          ),
          title: Row(
            children: [
              const Expanded(
                child: Text(
                  'Documentary Studio (5-Step Free 4K)',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: const Color(0xFF06B6D4).withValues(alpha: 0.20),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'STEP ${_project.currentStep}/5',
                  style: const TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF67E8F9),
                  ),
                ),
              ),
            ],
          ),
          children: [
            // Top Utility Bar: Skill Importer + Narration Language Selector
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: busy ? null : _importSkill,
                  style: OutlinedButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                    minimumSize: const Size(0, 30),
                  ),
                  icon: const Icon(Icons.upload_file_rounded, size: 13),
                  label: const Text(
                    'Import Skill (.md/.zip)',
                    style: TextStyle(fontSize: 10),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _project.narrationLanguage,
                    isDense: true,
                    isExpanded: true,
                    dropdownColor: th.bgPanel,
                    style: const TextStyle(fontSize: 10.5, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Narration Language',
                      isDense: true,
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'English', child: Text('English (Default)')),
                      DropdownMenuItem(value: 'Urdu', child: Text('Urdu')),
                      DropdownMenuItem(value: 'Custom', child: Text('Custom')),
                    ],
                    onChanged: busy
                        ? null
                        : (v) => setState(() {
                            _project.narrationLanguage = v ?? 'English';
                            if (_ttsEngine == 'piper' &&
                                _availablePiperVoices.isEmpty) {
                              _ttsEngine = 'edge';
                            }
                          }),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _ttsEngine,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: 'Voiceover engine',
                      isDense: true,
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'edge',
                        child: Text('Edge TTS (online)'),
                      ),
                      DropdownMenuItem(
                        value: 'piper',
                        child: Text('Piper TTS (offline)'),
                      ),
                    ],
                    onChanged: busy
                        ? null
                        : (value) =>
                            setState(() => _ttsEngine = value ?? 'edge'),
                  ),
                ),
                if (_ttsEngine == 'piper') ...[
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 2,
                    child: _availablePiperVoices.isEmpty
                        ? const Text(
                            'No compatible Piper voice installed.',
                            style: TextStyle(
                                fontSize: 10, color: Colors.orangeAccent),
                          )
                        : DropdownButtonFormField<String>(
                            value: _availablePiperVoices
                                    .any((voice) => voice.id == _piperVoiceId)
                                ? _piperVoiceId
                                : _availablePiperVoices.first.id,
                            isDense: true,
                            decoration: const InputDecoration(
                              labelText: 'Offline voice',
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 5),
                            ),
                            items: _availablePiperVoices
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
                    tooltip: 'Install Piper or manage voices',
                    onPressed: busy
                        ? null
                        : () async {
                            await showPiperVoiceManagerDialog(context);
                            await _loadPiperVoices();
                          },
                    icon: const Icon(Icons.settings_voice_rounded, size: 17),
                  ),
                ],
              ],
            ),
            if (_ttsEngine == 'piper') ...[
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
            if (_project.narrationLanguage == 'Custom') ...[
              const SizedBox(height: 5),
              TextField(
                controller: _customLangCtrl,
                enabled: !busy,
                style: const TextStyle(fontSize: 11, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Custom Narration Language (e.g. Arabic, French, Spanish)',
                  isDense: true,
                ),
                onChanged: (v) => setState(
                  () => _project.customLanguageName = v.trim(),
                ),
              ),
            ],
            if (_skills.isNotEmpty) ...[
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      value: activeSkill?.id,
                      isDense: true,
                      isExpanded: true,
                      dropdownColor: th.bgPanel,
                      style: const TextStyle(fontSize: 10.5, color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Active Imported Skill Template',
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('None (Built-In Documentary Pipeline)'),
                        ),
                        for (final sk in _skills)
                          DropdownMenuItem<String?>(
                            value: sk.id,
                            child: Text(
                              '${sk.name} (${sk.sourceFileName})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (id) {
                              final sk = SkillImporterService.byId(id);
                              setState(() {
                                _project.activeSkillTemplateId = id;
                                if (sk != null &&
                                    sk.lockedVisualStyle.isNotEmpty) {
                                  _project.lockedVisualStyle =
                                      sk.lockedVisualStyle;
                                  _visualStyleCtrl.text = sk.lockedVisualStyle;
                                }
                              });
                            },
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),

            // 5-Step Gated Stepper Bar
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                _stepPill(1, 'Titles'),
                _stepPill(2, 'Script & Audio'),
                _stepPill(3, 'Scenes'),
                _stepPill(4, 'Free Images + 4K'),
                _stepPill(5, 'Motion & Sync'),
              ],
            ),
            const Divider(height: 14, color: Color(0xFF283148)),

            // ==================== STEP 1: TITLES & SETUP ====================
            if (_project.currentStep == 1) ...[
              TextField(
                controller: _topicCtrl,
                enabled: !busy,
                style: const TextStyle(fontSize: 11.5, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Documentary Topic (e.g. Lost Library of Baghdad)',
                  isDense: true,
                ),
                onChanged: (v) => _project.topic = v.trim(),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Text(
                    'Duration',
                    style: TextStyle(fontSize: 10.5, color: Colors.white70),
                  ),
                  Expanded(
                    child: Slider(
                      value: _project.targetDurationMin,
                      min: 0.5,
                      max: 12.0,
                      divisions: 23,
                      onChanged: busy
                          ? null
                          : (v) => setState(() {
                                _project.targetDurationMin = v;
                                _project.sceneCount =
                                    _project.recommendedSceneCount;
                              }),
                    ),
                  ),
                  Text(
                    '${_project.targetDurationMin.toStringAsFixed(1)} min',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF67E8F9),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  const Text(
                    'Scenes (~8–10s)',
                    style: TextStyle(fontSize: 10.5, color: Colors.white70),
                  ),
                  Expanded(
                    child: Slider(
                      value: _project.sceneCount.toDouble(),
                      min: 4.0,
                      max: 60.0,
                      divisions: 56,
                      onChanged: busy
                          ? null
                          : (v) => setState(() => _project.sceneCount = v.round()),
                    ),
                  ),
                  Text(
                    '${_project.sceneCount}',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF67E8F9),
                    ),
                  ),
                ],
              ),
              ElevatedButton.icon(
                onPressed: busy ? null : _generateTitles,
                icon: const Icon(Icons.auto_awesome_rounded, size: 14),
                label: const Text('Generate 8–10 Curiosity Titles'),
              ),
              if (_project.titleIdeas.isNotEmpty) ...[
                const SizedBox(height: 7),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 195),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _project.titleIdeas.length,
                    itemBuilder: (_, idx) {
                      final idea = _project.titleIdeas[idx];
                      final selected = _project.selectedTitle == idea.title;
                      return InkWell(
                        onTap: () => setState(() {
                          _project.selectedTitle = idea.title;
                          _project.selectedHook = idea.hook;
                          _selectedTitleCtrl.text = idea.title;
                        }),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: selected
                                ? const Color(0xFF0E2936)
                                : th.bgInput,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: selected
                                  ? const Color(0xFF22D3EE)
                                  : th.border,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${idx + 1}. ${idea.title}',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              if (idea.hook.isNotEmpty)
                                Text(
                                  idea.hook,
                                  style: const TextStyle(
                                    fontSize: 9.5,
                                    color: Colors.white60,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
              const SizedBox(height: 6),
              TextField(
                controller: _selectedTitleCtrl,
                enabled: !busy,
                style: const TextStyle(fontSize: 11, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Selected Documentary Title',
                  isDense: true,
                ),
                onChanged: (v) => _project.selectedTitle = v.trim(),
              ),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                onPressed: busy
                    ? null
                    : () {
                        if (_selectedTitleCtrl.text.trim().isEmpty &&
                            _topicCtrl.text.trim().isNotEmpty) {
                          _selectedTitleCtrl.text = _topicCtrl.text.trim();
                          _project.selectedTitle = _topicCtrl.text.trim();
                        }
                        setState(() => _project.currentStep = 2);
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                ),
                icon: const Icon(Icons.arrow_forward_rounded, size: 14),
                label: const Text('Confirm Step 1 -> Step 2 (Script)'),
              ),
            ],

            // ==================== STEP 2: TTS-READY SCRIPT & AUDIO ====================
            if (_project.currentStep == 2) ...[
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: busy ? null : _generateScript,
                      icon: const Icon(Icons.article_rounded, size: 14),
                      label: const Text('Generate TTS Script'),
                    ),
                  ),
                  const SizedBox(width: 5),
                  OutlinedButton.icon(
                    onPressed: _scriptCtrl.text.trim().isEmpty
                        ? null
                        : () {
                            final clean =
                                DocumentaryStudioService.sanitizeTtsScript(
                              _scriptCtrl.text,
                            );
                            setState(() {
                              _project.ttsScript = clean;
                              _scriptCtrl.text = clean;
                            });
                            Clipboard.setData(ClipboardData(text: clean));
                            widget.onStatusUpdate(
                              false,
                              'Clean TTS script copied to clipboard!',
                              0.0,
                            );
                          },
                    icon: const Icon(Icons.copy_rounded, size: 13),
                    label: const Text('Copy', style: TextStyle(fontSize: 10.5)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _scriptCtrl,
                maxLines: 6,
                enabled: !busy,
                style: const TextStyle(fontSize: 10.8, color: Colors.white),
                decoration: InputDecoration(
                  labelText:
                      'Clean Spoken Narration (${_project.scriptWordCount} words • Target ~${_project.targetWordCount})',
                  isDense: true,
                ),
                onChanged: (v) => setState(() => _project.ttsScript = v),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy ? null : _generateVoiceover,
                      icon: const Icon(Icons.record_voice_over_rounded, size: 13.5),
                      label: const Text(
                        'Generate Voiceover',
                        style: TextStyle(fontSize: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy ? null : _pickVoiceoverAudio,
                      icon: const Icon(Icons.audio_file_rounded, size: 13.5),
                      label: Text(
                        _project.voiceoverAudioPath == null
                            ? 'Load Audio (.mp3/.wav)'
                            : p.basename(_project.voiceoverAudioPath!),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 10),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                onPressed: busy
                    ? null
                    : () {
                        _project.ttsScript =
                            DocumentaryStudioService.sanitizeTtsScript(
                          _scriptCtrl.text,
                        );
                        _scriptCtrl.text = _project.ttsScript;
                        setState(() => _project.currentStep = 3);
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                ),
                icon: const Icon(Icons.arrow_forward_rounded, size: 14),
                label: const Text('Confirm Step 2 -> Step 3 (Scenes)'),
              ),
            ],

            // ==================== STEP 3: CONTINUITY BIBLE & SCENES ====================
            if (_project.currentStep == 3) ...[
              TextField(
                controller: _visualStyleCtrl,
                maxLines: 3,
                enabled: !busy,
                style: const TextStyle(fontSize: 10, color: Colors.white70),
                decoration: const InputDecoration(
                  labelText: 'Locked Visual Style (Strictly English, appended verbatim)',
                  isDense: true,
                ),
                onChanged: (v) => _project.lockedVisualStyle = v,
              ),
              const SizedBox(height: 6),
              ElevatedButton.icon(
                onPressed: busy ? null : _generateScenesAndBible,
                icon: const Icon(Icons.view_carousel_rounded, size: 14),
                label: Text(
                  'Generate Continuity Bible + ${_project.sceneCount} Scenes',
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _bibleCtrl,
                maxLines: 4,
                enabled: !busy,
                style: const TextStyle(fontSize: 10, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Continuity Bible (4–6 bullets: faces, attire, props, era, palette)',
                  isDense: true,
                ),
                onChanged: (_) => _syncEditedBibleFromText(),
              ),
              if (_project.scenes.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'Planned ${_project.scenes.length} numbered scenes (Base Seed: ${_project.baseSeed})',
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF34D399),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              ElevatedButton.icon(
                onPressed: (busy || _project.scenes.isEmpty)
                    ? null
                    : () {
                        _syncEditedBibleFromText();
                        setState(() => _project.currentStep = 4);
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                ),
                icon: const Icon(Icons.arrow_forward_rounded, size: 14),
                label: const Text('Confirm Step 3 -> Step 4 (Images & 4K)'),
              ),
            ],

            // ==================== STEP 4: FREE MULTI-PROVIDER + 4K UPSCALER ====================
            if (_project.currentStep == 4) ...[
              FreeImageProviderSettingsCard(
                isBusy: busy,
                onStatus: (m) => widget.onStatusUpdate(false, m, 0.0),
                onChanged: () => setState(() {
                  _project.autoCropWatermark =
                      FreeImageProviderService.settings.autoCropPollinationsWatermark;
                }),
              ),

              // Live Free Image Queue Cooldown, Active Provider Badge & Pause/Resume/Cancel controls
              ValueListenableBuilder<FreeImageQueueState>(
                valueListenable: FreeImageProviderService.queueState,
                builder: (_, q, __) {
                  if (!q.isRunning) return const SizedBox.shrink();
                  return Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0E2936),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFF22D3EE)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981)
                                    .withValues(alpha: 0.25),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                q.activeProviderBadge,
                                style: const TextStyle(
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF34D399),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                q.message,
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Color(0xFF67E8F9),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            OutlinedButton.icon(
                              onPressed: q.isPaused
                                  ? FreeImageProviderService.resumeQueue
                                  : FreeImageProviderService.pauseQueue,
                              icon: Icon(
                                q.isPaused
                                    ? Icons.play_arrow_rounded
                                    : Icons.pause_rounded,
                                size: 13,
                              ),
                              label: Text(
                                q.isPaused ? 'Resume' : 'Pause',
                                style: const TextStyle(fontSize: 10),
                              ),
                            ),
                            const SizedBox(width: 6),
                            OutlinedButton.icon(
                              onPressed: FreeImageProviderService.cancelActiveTask,
                              icon: const Icon(
                                Icons.stop_rounded,
                                size: 13,
                                color: Colors.redAccent,
                              ),
                              label: const Text(
                                'Cancel',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: Colors.redAccent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),

              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: (busy || _project.scenes.isEmpty)
                          ? null
                          : _generateAllPollinationsImages,
                      icon: const Icon(Icons.image_search_rounded, size: 14),
                      label: const Text(
                        'Generate Images',
                        style: TextStyle(fontSize: 10.5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  OutlinedButton.icon(
                    onPressed: (busy || _project.scenes.isEmpty)
                        ? null
                        : _importLocalImagesFolder,
                    icon: const Icon(Icons.folder_copy_rounded, size: 13),
                    label: const Text(
                      'Local Folder',
                      style: TextStyle(fontSize: 10),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: (busy || _project.scenes.isEmpty)
                          ? null
                          : _upscaleAllTo4k,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7C3AED),
                      ),
                      icon: const Icon(Icons.hd_rounded, size: 14),
                      label: const Text(
                        'Upscale All 4K UHD',
                        style: TextStyle(fontSize: 10.5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  OutlinedButton.icon(
                    onPressed: (busy || _project.scenes.isEmpty)
                        ? null
                        : _export4kZip,
                    icon: const Icon(Icons.archive_rounded, size: 13.5),
                    label: const Text(
                      'Export 4K ZIP',
                      style: TextStyle(fontSize: 10),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _project.scenes.length,
                  itemBuilder: (_, idx) {
                    final sc = _project.scenes[idx];
                    return SceneCardTile(
                      scene: sc,
                      isBusy: busy,
                      onMotionChanged: (m) =>
                          setState(() => sc.motionPreset = m),
                      onRegenerate: () => _regenerateSingleSceneDialog(sc),
                      onSwapLocalImage: () => _swapSingleSceneLocalImage(sc),
                    );
                  },
                ),
              ),
              const SizedBox(height: 6),
              ElevatedButton.icon(
                onPressed: (busy || _project.scenes.isEmpty)
                    ? null
                    : () => setState(() => _project.currentStep = 5),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                ),
                icon: const Icon(Icons.arrow_forward_rounded, size: 14),
                label: const Text('Confirm Step 4 -> Step 5 (Motion & Assemble)'),
              ),
            ],

            // ==================== STEP 5: ZOOM/PAN, VOICE SYNC & ASSEMBLY ====================
            if (_project.currentStep == 5) ...[
              if (_project.voiceoverAudioPath != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : _syncScenesToVoiceover,
                    icon: const Icon(Icons.sync_rounded, size: 14),
                    label: const Text(
                      'Auto-Sync Scene Durations to Voiceover (Whisper + Cues)',
                      style: TextStyle(fontSize: 10),
                    ),
                  ),
                ),
              DropdownButtonFormField<DocumentaryOutputResolution>(
                value: _project.outputResolution,
                isDense: true,
                isExpanded: true,
                dropdownColor: th.bgPanel,
                style: const TextStyle(fontSize: 10.5, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Output Video Resolution',
                  isDense: true,
                ),
                items: DocumentaryOutputResolution.values
                    .map((r) => DropdownMenuItem(value: r, child: Text(r.label)))
                    .toList(),
                onChanged: busy
                    ? null
                    : (v) {
                        if (v != null) {
                          setState(() => _project.outputResolution = v);
                        }
                      },
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: StudioCompactToggle(
                      label: 'Subtle Film Grain & Vignette',
                      value: _project.subtleFilmGrain,
                      activeColor: const Color(0xFF06B6D4),
                      enabled: !busy,
                      onChanged: (v) =>
                          setState(() => _project.subtleFilmGrain = v),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: StudioCompactToggle(
                      label: '0.4s Crossfade',
                      value: _project.useCrossfade,
                      activeColor: const Color(0xFFA855F7),
                      enabled: !busy,
                      onChanged: (v) =>
                          setState(() => _project.useCrossfade = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: busy ? null : _pickBackgroundMusic,
                icon: const Icon(Icons.music_note_rounded, size: 13.5),
                label: Text(
                  _project.backgroundMusicPath == null
                      ? 'Optional: Pick Background Music (-16 dB Ducked)'
                      : 'BGM (-16 dB): ${p.basename(_project.backgroundMusicPath!)}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10),
                ),
              ),
              const SizedBox(height: 7),
              ElevatedButton.icon(
                onPressed: (busy || _project.scenes.isEmpty)
                    ? null
                    : _renderAllMotionClips,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7),
                ),
                icon: const Icon(Icons.video_settings_rounded, size: 15),
                label: Text(
                  'Render All Zoom/Pan Clips (${_project.scenes.length} Scenes)',
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: busy ? null : _assembleToTimeline,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                      ),
                      icon: const Icon(Icons.view_timeline_rounded, size: 14),
                      label: const Text(
                        '1-Click Assemble Timeline',
                        style: TextStyle(fontSize: 10.5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: busy ? null : _renderFullDocumentary,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7C3AED),
                      ),
                      icon: const Icon(Icons.movie_creation_rounded, size: 14),
                      label: const Text(
                        'Render Full MP4',
                        style: TextStyle(fontSize: 10.5),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
