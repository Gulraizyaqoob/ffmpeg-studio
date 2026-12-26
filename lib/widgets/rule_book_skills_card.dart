import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../models/editing_rule_book.dart';
import '../models/editor_models.dart';
import '../services/agent_router_service.dart';
import '../services/audio_cue_analyzer_service.dart';
import '../services/offline_ai_service.dart';
import '../services/rule_book_service.dart';
import 'color_picker_dialog.dart';
import 'rule_book_editor_dialog.dart';

/// Dedicated "Rule Book & Skills" panel for the AI Tab:
/// - Visual per-channel Rule Book switcher / creator / editor
/// - Modular Specialist Skill overview (TalkingHead, EmotionalReel, PodcastMultiCam, TextStory)
/// - 2-Step Multi-Agent Workflow:
///   Step 1: Manager Agent -> Specialist Skill + Rule Book -> Clean JSON EDL
///   Step 2: JSON EDL -> Fast Local FFmpeg Commands (preferring lossless `-c copy`)
class RuleBookSkillsCard extends StatefulWidget {
  final bool isProcessing;
  final String? activeVideoPath;
  final String activeClipName;
  final double activeDurationSec;
  final String aspectRatioMode;
  final int cameraCount;
  final List<CaptionItem> captions;
  final Future<List<CaptionItem>> Function() onEnsureTranscript;
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final Future<void> Function(String outputPath, {required bool replaceInPlace})
      onVideoReady;
  final void Function(String outputPath) onOutputReady;
  final VoidCallback? onRuleBookChanged;

  const RuleBookSkillsCard({
    super.key,
    required this.isProcessing,
    required this.activeVideoPath,
    required this.activeClipName,
    required this.activeDurationSec,
    required this.aspectRatioMode,
    required this.cameraCount,
    required this.captions,
    required this.onEnsureTranscript,
    required this.onStatusUpdate,
    required this.onVideoReady,
    required this.onOutputReady,
    this.onRuleBookChanged,
  });

  @override
  State<RuleBookSkillsCard> createState() => _RuleBookSkillsCardState();
}

class _RuleBookSkillsCardState extends State<RuleBookSkillsCard> {
  final TextEditingController _goalController = TextEditingController();

  List<EditingRuleBook> _ruleBooks = const [];
  late EditingRuleBook _activeBook;
  List<SpecialistSkillProfile> _skills = const [];

  String _skillOverride = 'auto'; // 'auto' (Manager decides) or specific skill ID
  bool _preferLosslessCopy = true;
  bool _applyAudioMaster = false;
  bool _replaceInPlace = true;
  bool _showEdlJson = false;

  EditDecisionList? _currentEdl;
  EdlFfmpegExecutionPlan? _currentPlan;

  @override
  void initState() {
    super.initState();
    _reloadData();
  }

  @override
  void didUpdateWidget(covariant RuleBookSkillsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _reloadData();
  }

  @override
  void dispose() {
    _goalController.dispose();
    super.dispose();
  }

  void _reloadData() {
    _ruleBooks = RuleBookService.listRuleBooks();
    _activeBook = RuleBookService.getActiveRuleBook();
    _skills = AgentRouterService.loadSpecialistSkills();
    _currentEdl = AgentRouterService.lastGeneratedEdl;
  }

  Future<void> _openEditor({required bool createNew}) async {
    final res = await RuleBookEditorDialog.show(
      context,
      initialBook: _activeBook,
      isCreatingNew: createNew,
    );
    if (res != null && mounted) {
      setState(() => _reloadData());
      widget.onRuleBookChanged?.call();
      widget.onStatusUpdate(
        false,
        'Active Rule Book saved: "${res.profileName}" (${res.customRules.length} custom rules)',
        1.0,
      );
    }
  }

  Future<void> _runStep1PlanEdl() async {
    final vid = widget.activeVideoPath;
    if (vid == null || !File(vid).existsSync() || widget.isProcessing) return;

    widget.onStatusUpdate(
      true,
      'Step 1/2: Preparing EnrichedTranscript & Audio Cues...',
      0.08,
    );
    try {
      // Ensure we have an EnrichedTranscript (words + FFmpeg pauses/silences/breaths)
      EnrichedTranscript? enriched =
          AudioCueAnalyzerService.lastEnrichedTranscript;
      if (enriched == null || enriched.mediaPath != vid) {
        final caps = widget.captions.isNotEmpty
            ? widget.captions
            : await widget.onEnsureTranscript();
        enriched = AudioCueAnalyzerService.lastEnrichedTranscript;
        if ((enriched == null || enriched.mediaPath != vid) && caps.isNotEmpty) {
          enriched = await AudioCueAnalyzerService.enrichExistingCaptions(
            captions: caps,
            mediaPath: vid,
          );
        }
        if (enriched == null) {
          final cues = await AudioCueAnalyzerService.analyzeAudioCues(
            vid,
            onProgress: (m, pr) => widget.onStatusUpdate(
              true,
              m,
              (0.08 + pr * 0.22).clamp(0.08, 0.30).toDouble(),
            ),
          );
          enriched = AudioCueAnalyzerService.mergeWordsAndAudioCues(
            engine: AudioCueAnalyzerService.activeEngine.id,
            language: 'auto',
            mediaPath: vid,
            durationMs: cues.durationMs,
            words: const [],
            cues: cues.cues,
            meanVolumeDb: cues.meanVolumeDb,
            noiseFloorDb: cues.noiseFloorDb,
          );
          AudioCueAnalyzerService.lastEnrichedTranscript = enriched;
        }
      }

      final meta = VideoProjectMetadata(
        mediaPath: vid,
        clipName: widget.activeClipName,
        durationSec: widget.activeDurationSec > 0.5
            ? widget.activeDurationSec
            : ((enriched?.durationMs ?? 10000) / 1000.0),
        aspectRatioMode: widget.aspectRatioMode,
        cameraCount: widget.cameraCount,
        hasAudio: true,
        captionCount: widget.captions.length,
        userGoal: _goalController.text.trim(),
      );

      final edl = await AgentRouterService.generateEditDecisionList(
        metadata: meta,
        ruleBook: _activeBook,
        enrichedTranscript: enriched,
        forceSkillId: _skillOverride == 'auto' ? null : _skillOverride,
        applyAudioMastering: _applyAudioMaster,
        preferLocalQwen: OfflineAiService.isLocalLlmReady,
        onProgress: (m, pr) => widget.onStatusUpdate(
          true,
          m,
          (0.32 + pr * 0.65).clamp(0.32, 0.97).toDouble(),
        ),
      );
      if (!mounted) return;

      final plan = AgentRouterService.buildFfmpegCommandPlan(
        edl: edl,
        inputPath: vid,
        forceLosslessCopy: _preferLosslessCopy && !_applyAudioMaster,
      );

      setState(() {
        _currentEdl = edl;
        _currentPlan = plan;
      });
      widget.onStatusUpdate(
        false,
        'Step 1 Ready: ${edl.skillId} -> ${edl.keepSegments.length} segments (${plan.modeLabel})',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'EDL Planning Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  Future<void> _runStep2ExecuteEdl() async {
    final vid = widget.activeVideoPath;
    final edl = _currentEdl;
    if (vid == null || edl == null || widget.isProcessing) return;

    widget.onStatusUpdate(
      true,
      'Step 2/2: Executing EDL with fast local FFmpeg...',
      0.10,
    );
    try {
      final res = await AgentRouterService.executeEdl(
        edl: edl,
        inputPath: vid,
        forceLosslessCopy: _preferLosslessCopy && !_applyAudioMaster,
        onProgress: (m, pr) => widget.onStatusUpdate(true, m, pr),
      );
      if (!mounted) return;
      widget.onOutputReady(res.outputPath);
      await widget.onVideoReady(
        res.outputPath,
        replaceInPlace: _replaceInPlace,
      );
      widget.onStatusUpdate(
        false,
        'Step 2 Complete (${res.modeUsed}): ${p.basename(res.outputPath)}',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'FFmpeg EDL Execute Error: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final hasVideo = widget.activeVideoPath != null &&
        File(widget.activeVideoPath!).existsSync();
    final busy = widget.isProcessing;
    final qwenReady = OfflineAiService.isLocalLlmReady;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: th.bgSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFFEC4899).withValues(alpha: 0.45),
        ),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: true,
          tilePadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          leading: const Icon(
            Icons.menu_book_rounded,
            size: 16,
            color: Color(0xFFF472B6),
          ),
          title: Row(
            children: [
              const Expanded(
                child: Text(
                  'Rule Book & Specialist Skills',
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
                  color: qwenReady
                      ? const Color(0xFF10B981).withValues(alpha: 0.22)
                      : const Color(0xFF06B6D4).withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  qwenReady ? 'QWEN 2.5 READY' : '2-TIER AGENT',
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    color: qwenReady
                        ? const Color(0xFF34D399)
                        : const Color(0xFF67E8F9),
                  ),
                ),
              ),
            ],
          ),
          children: [
            // Channel Rule Book selector + Edit / New buttons
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _ruleBooks.any((b) => b.id == _activeBook.id)
                        ? _activeBook.id
                        : (_ruleBooks.isNotEmpty ? _ruleBooks.first.id : null),
                    isDense: true,
                    isExpanded: true,
                    dropdownColor: th.bgPanel,
                    style: const TextStyle(fontSize: 11, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Active Channel Rule Book',
                      isDense: true,
                    ),
                    items: _ruleBooks
                        .map((b) => DropdownMenuItem<String>(
                              value: b.id,
                              child: Text(
                                b.profileName,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: busy
                        ? null
                        : (id) {
                            if (id == null) return;
                            final picked = RuleBookService.setActiveRuleBook(id);
                            setState(() => _activeBook = picked);
                            widget.onRuleBookChanged?.call();
                            widget.onStatusUpdate(
                              false,
                              'Switched Rule Book -> "${picked.profileName}"',
                              0.0,
                            );
                          },
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Edit Active Rule Book',
                  onPressed: busy ? null : () => _openEditor(createNew: false),
                  icon: const Icon(Icons.edit_note_rounded,
                      size: 18, color: Color(0xFF22D3EE)),
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                ),
                IconButton(
                  tooltip: 'Create New Channel Rule Book',
                  onPressed: busy ? null : () => _openEditor(createNew: true),
                  icon: const Icon(Icons.add_box_rounded,
                      size: 18, color: Color(0xFFF472B6)),
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                ),
              ],
            ),
            const SizedBox(height: 6),

            // Active Rule Book quick metrics strip
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: th.bgInput,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: th.border),
              ),
              child: Text(
                'Voice ${_activeBook.audioRules.voiceDb.toStringAsFixed(0)}dB • '
                'Music ${_activeBook.audioRules.musicDb.toStringAsFixed(0)}dB • '
                'Max NR ${(_activeBook.audioRules.maxNoiseReductionLevel * 100).round()}% • '
                'Max Pause ${_activeBook.pacingRules.maxPauseSec.toStringAsFixed(2)}s • '
                '${_activeBook.customRules.length} Custom Rules',
                style: const TextStyle(fontSize: 9.5, color: Colors.white70),
              ),
            ),
            const SizedBox(height: 7),

            // Tier-1 Manager Agent vs Manual Specialist Skill selector
            DropdownButtonFormField<String>(
              value: _skillOverride,
              isDense: true,
              isExpanded: true,
              dropdownColor: th.bgPanel,
              style: const TextStyle(fontSize: 11, color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Manager Agent / Specialist Skill',
                isDense: true,
              ),
              items: [
                const DropdownMenuItem(
                  value: 'auto',
                  child: Text('Auto — Manager Agent Picks Best Skill'),
                ),
                for (final s in _skills)
                  DropdownMenuItem(
                    value: s.id,
                    child: Text(
                      '${s.id} (${s.name})',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (v) => setState(() => _skillOverride = v ?? 'auto'),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _goalController,
              enabled: !busy,
              style: const TextStyle(fontSize: 11, color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Optional Edit Goal (e.g. "Tight YouTube cut, keep breaths")',
                isDense: true,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: StudioCompactToggle(
                    label: 'Lossless -c copy',
                    value: _preferLosslessCopy,
                    activeColor: const Color(0xFF10B981),
                    enabled: !busy,
                    onChanged: (v) => setState(() => _preferLosslessCopy = v),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: StudioCompactToggle(
                    label: 'Rule Audio Master',
                    value: _applyAudioMaster,
                    activeColor: const Color(0xFF06B6D4),
                    enabled: !busy,
                    onChanged: (v) => setState(() => _applyAudioMaster = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            StudioCompactToggle(
              label: 'Replace Active V1 Clip on Execute',
              value: _replaceInPlace,
              activeColor: const Color(0xFFF472B6),
              enabled: !busy,
              onChanged: (v) => setState(() => _replaceInPlace = v),
            ),
            const SizedBox(height: 7),

            // 2-Step Workflow Buttons
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: (busy || !hasVideo) ? null : _runStep1PlanEdl,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF7C3AED),
                    ),
                    icon: const Icon(Icons.account_tree_rounded, size: 14),
                    label: const Text(
                      '1. Plan EDL',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: (busy || !hasVideo || _currentEdl == null)
                        ? null
                        : _runStep2ExecuteEdl,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF059669),
                    ),
                    icon: const Icon(Icons.play_arrow_rounded, size: 15),
                    label: const Text(
                      '2. Execute FFmpeg',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                ),
              ],
            ),

            // Step-1 Result Summary + Expandable JSON EDL & FFmpeg Plan
            if (_currentEdl != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF101B29),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: const Color(0xFF22D3EE).withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.auto_awesome_rounded,
                          size: 13,
                          color: Color(0xFF22D3EE),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            'Manager -> ${_currentEdl!.skillId} (${_currentEdl!.llmBackendUsed})',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF67E8F9),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              setState(() => _showEdlJson = !_showEdlJson),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: const Size(0, 22),
                          ),
                          child: Text(
                            _showEdlJson ? 'Hide JSON' : 'View EDL',
                            style: const TextStyle(fontSize: 10),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      _currentEdl!.managerReason,
                      style: const TextStyle(fontSize: 10, color: Colors.white70),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Segments: ${_currentEdl!.keepSegments.length} • '
                      'Trimmed: ${_currentEdl!.secondsTrimmed.toStringAsFixed(1)}s • '
                      'Mode: ${_currentPlan?.modeLabel ?? "Lossless Copy"}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF34D399),
                      ),
                    ),
                    if (_showEdlJson) ...[
                      const SizedBox(height: 6),
                      Container(
                        constraints: const BoxConstraints(maxHeight: 170),
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: th.bgInput,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: SingleChildScrollView(
                          child: SelectableText(
                            '${_currentEdl!.toPrettyJson()}\n\n'
                            '--- FFMPEG STEP 2 COMMANDS ---\n'
                            '${(_currentPlan?.steps ?? const []).map((s) => '# ${s.description}\n${s.commandPreview}').join('\n')}',
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontFamily: 'Consolas',
                              color: Colors.white70,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
