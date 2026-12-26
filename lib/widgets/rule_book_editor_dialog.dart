import 'package:flutter/material.dart';
import '../models/editing_rule_book.dart';
import '../services/agent_router_service.dart';
import '../services/rule_book_service.dart';
import 'color_picker_dialog.dart';

/// Visual dialog to create, edit, inspect JSON, or delete a channel [EditingRuleBook].
class RuleBookEditorDialog extends StatefulWidget {
  final EditingRuleBook initialBook;
  final bool isCreatingNew;

  const RuleBookEditorDialog({
    super.key,
    required this.initialBook,
    this.isCreatingNew = false,
  });

  static Future<EditingRuleBook?> show(
    BuildContext context, {
    required EditingRuleBook initialBook,
    bool isCreatingNew = false,
  }) {
    return showDialog<EditingRuleBook>(
      context: context,
      builder: (_) => RuleBookEditorDialog(
        initialBook: initialBook,
        isCreatingNew: isCreatingNew,
      ),
    );
  }

  @override
  State<RuleBookEditorDialog> createState() => _RuleBookEditorDialogState();
}

class _RuleBookEditorDialogState extends State<RuleBookEditorDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _fontCtrl;
  late final TextEditingController _highlightCtrl;

  late String _preferredSkillId;
  late double _voiceDb;
  late double _musicDb;
  late double _maxNr;

  late double _hostRatio;
  late double _guestRatio;
  late double _wideRatio;

  late double _cutCadence;
  late double _maxPause;
  late double _brollInterval;
  late bool _jumpCutDeadAir;
  late bool _preserveBreaths;
  late String _energyProfile;

  late String _captionPreset;
  late int _captionFontSize;
  late int _wordsPerLine;
  late double _captionY;
  late bool _captionRtl;

  final List<({TextEditingController rule, TextEditingController reason})>
      _ruleRows = [];

  bool _showJsonPreview = false;

  @override
  void initState() {
    super.initState();
    final b = widget.initialBook;
    _nameCtrl = TextEditingController(
      text: widget.isCreatingNew ? '${b.profileName} Copy' : b.profileName,
    );
    _descCtrl = TextEditingController(text: b.description);
    _fontCtrl = TextEditingController(text: b.captionStyle.fontName);
    _highlightCtrl = TextEditingController(text: b.captionStyle.highlightColorHex);

    _preferredSkillId = b.preferredSkillId;
    _voiceDb = b.audioRules.voiceDb;
    _musicDb = b.audioRules.musicDb;
    _maxNr = b.audioRules.maxNoiseReductionLevel;

    _hostRatio = b.multiCamRules.hostRatio;
    _guestRatio = b.multiCamRules.guestRatio;
    _wideRatio = b.multiCamRules.wideShotRatio;

    _cutCadence = b.pacingRules.targetCutCadenceSec;
    _maxPause = b.pacingRules.maxPauseSec;
    _brollInterval = b.pacingRules.brollIntervalSec;
    _jumpCutDeadAir = b.pacingRules.jumpCutDeadAir;
    _preserveBreaths = b.pacingRules.preserveNaturalBreaths;
    _energyProfile = b.pacingRules.energyProfile;

    _captionPreset = b.captionStyle.preset;
    _captionFontSize = b.captionStyle.fontSize;
    _wordsPerLine = b.captionStyle.wordsPerLine;
    _captionY = b.captionStyle.yPosition;
    _captionRtl = b.captionStyle.isRtl;

    for (final r in b.customRules) {
      _ruleRows.add((
        rule: TextEditingController(text: r.rule),
        reason: TextEditingController(text: r.reason),
      ));
    }
    if (_ruleRows.isEmpty) {
      _addEmptyRuleRow();
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _fontCtrl.dispose();
    _highlightCtrl.dispose();
    for (final r in _ruleRows) {
      r.rule.dispose();
      r.reason.dispose();
    }
    super.dispose();
  }

  void _addEmptyRuleRow() {
    setState(() {
      _ruleRows.add((
        rule: TextEditingController(),
        reason: TextEditingController(),
      ));
    });
  }

  void _removeRuleRow(int index) {
    setState(() {
      final removed = _ruleRows.removeAt(index);
      removed.rule.dispose();
      removed.reason.dispose();
    });
  }

  EditingRuleBook _buildDraftBook() {
    final customRules = <CustomEditingRule>[];
    for (final row in _ruleRows) {
      final ruleTxt = row.rule.text.trim();
      final reasonTxt = row.reason.text.trim();
      if (ruleTxt.isNotEmpty) {
        customRules.add(CustomEditingRule(
          rule: ruleTxt,
          reason: reasonTxt.isNotEmpty
              ? reasonTxt
              : 'Channel editorial consistency standard.',
        ));
      }
    }
    final name = _nameCtrl.text.trim().isEmpty
        ? 'Custom Channel'
        : _nameCtrl.text.trim();
    return EditingRuleBook(
      id: widget.isCreatingNew
          ? EditingRuleBook.slugifyProfileId(name)
          : widget.initialBook.id,
      profileName: name,
      description: _descCtrl.text.trim(),
      preferredSkillId: _preferredSkillId,
      audioRules: AudioRuleBookConfig(
        voiceDb: _voiceDb,
        musicDb: _musicDb,
        maxNoiseReductionLevel: _maxNr,
      ),
      multiCamRules: MultiCamRuleBookConfig(
        hostRatio: _hostRatio,
        guestRatio: _guestRatio,
        wideShotRatio: _wideRatio,
      ).normalized(),
      pacingRules: PacingRuleBookConfig(
        targetCutCadenceSec: _cutCadence,
        maxPauseSec: _maxPause,
        jumpCutDeadAir: _jumpCutDeadAir,
        preserveNaturalBreaths: _preserveBreaths,
        brollIntervalSec: _brollInterval,
        energyProfile: _energyProfile,
      ),
      captionStyle: CaptionRuleBookConfig(
        preset: _captionPreset,
        fontName: _fontCtrl.text.trim().isEmpty
            ? 'Noto Nastaliq Urdu'
            : _fontCtrl.text.trim(),
        fontSize: _captionFontSize,
        yPosition: _captionY,
        wordsPerLine: _wordsPerLine,
        highlightColorHex: _highlightCtrl.text.trim().isEmpty
            ? '#FACC15'
            : _highlightCtrl.text.trim(),
        isRtl: _captionRtl,
      ),
      customRules: customRules,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
  }

  void _saveAndClose() {
    final draft = _buildDraftBook();
    final saved = widget.isCreatingNew
        ? RuleBookService.createNewRuleBook(
            profileName: draft.profileName,
            description: draft.description,
            template: draft,
          )
        : RuleBookService.saveRuleBook(draft);
    RuleBookService.setActiveRuleBook(saved.id);
    Navigator.of(context).pop(saved);
  }

  Widget _sectionHeader(String title, IconData icon, Color accent) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Row(
        children: [
          Icon(icon, size: 15, color: accent),
          const SizedBox(width: 6),
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sliderRow({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required String display,
    required void Function(double) onChanged,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 145,
          child: Text(
            label,
            style: const TextStyle(fontSize: 11, color: Colors.white70),
          ),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 58,
          child: Text(
            display,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Color(0xFF67E8F9),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final normCam = MultiCamRuleBookConfig(
      hostRatio: _hostRatio,
      guestRatio: _guestRatio,
      wideShotRatio: _wideRatio,
    ).normalized();

    return AlertDialog(
      backgroundColor: th.bgPanel,
      titlePadding: const EdgeInsets.fromLTRB(16, 14, 14, 8),
      contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      title: Row(
        children: [
          const Icon(Icons.menu_book_rounded, size: 18, color: Color(0xFF22D3EE)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.isCreatingNew
                  ? 'New Channel Rule Book'
                  : 'Edit Rule Book: ${widget.initialBook.profileName}',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          OutlinedButton.icon(
            onPressed: () =>
                setState(() => _showJsonPreview = !_showJsonPreview),
            icon: Icon(
              _showJsonPreview ? Icons.edit_rounded : Icons.data_object_rounded,
              size: 13.5,
            ),
            label: Text(
              _showJsonPreview ? 'Visual Form' : 'JSON',
              style: const TextStyle(fontSize: 11),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 660,
        height: 540,
        child: _showJsonPreview
            ? Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: th.bgInput,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: th.borderStrong),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    _buildDraftBook().toPrettyJson(),
                    style: const TextStyle(
                      fontSize: 11,
                      fontFamily: 'Consolas',
                      color: Color(0xFF67E8F9),
                    ),
                  ),
                ),
              )
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: _nameCtrl,
                            style: const TextStyle(fontSize: 12),
                            decoration: const InputDecoration(
                              labelText: 'Channel / Client Profile Name',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<String>(
                            value: _preferredSkillId,
                            isDense: true,
                            isExpanded: true,
                            dropdownColor: th.bgPanel,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Colors.white,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Specialist Skill Routing',
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'auto',
                                child: Text('Auto (Manager Agent Decides)'),
                              ),
                              DropdownMenuItem(
                                value: AgentRouterService.kTalkingHeadSkill,
                                child: Text('TalkingHeadSkill'),
                              ),
                              DropdownMenuItem(
                                value: AgentRouterService.kEmotionalReelSkill,
                                child: Text('EmotionalReelSkill'),
                              ),
                              DropdownMenuItem(
                                value: AgentRouterService.kPodcastMultiCamSkill,
                                child: Text('PodcastMultiCamSkill'),
                              ),
                              DropdownMenuItem(
                                value: AgentRouterService.kTextStorySkill,
                                child: Text('TextStorySkill'),
                              ),
                            ],
                            onChanged: (v) => setState(
                              () => _preferredSkillId = v ?? 'auto',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _descCtrl,
                      style: const TextStyle(fontSize: 11.5),
                      decoration: const InputDecoration(
                        labelText: 'Channel Style Notes / Description',
                        isDense: true,
                      ),
                    ),

                    // AUDIO RULES
                    _sectionHeader(
                      'Audio Rules',
                      Icons.graphic_eq_rounded,
                      const Color(0xFF22D3EE),
                    ),
                    _sliderRow(
                      label: 'Target Voice Level',
                      value: _voiceDb,
                      min: -26.0,
                      max: -8.0,
                      divisions: 36,
                      display: '${_voiceDb.toStringAsFixed(1)} dB',
                      onChanged: (v) => setState(() => _voiceDb = v),
                    ),
                    _sliderRow(
                      label: 'Target Music Level',
                      value: _musicDb,
                      min: -42.0,
                      max: -10.0,
                      divisions: 32,
                      display: '${_musicDb.toStringAsFixed(1)} dB',
                      onChanged: (v) => setState(() => _musicDb = v),
                    ),
                    _sliderRow(
                      label: 'Max Noise Reduction',
                      value: _maxNr,
                      min: 0.0,
                      max: 1.0,
                      divisions: 20,
                      display: '${(_maxNr * 100).round()}%',
                      onChanged: (v) => setState(() => _maxNr = v),
                    ),

                    // MULTI-CAM RULES
                    _sectionHeader(
                      'Multi-Cam Ratios (Auto-Normalized)',
                      Icons.videocam_rounded,
                      const Color(0xFFA855F7),
                    ),
                    _sliderRow(
                      label: 'Host Camera Ratio',
                      value: _hostRatio,
                      min: 0.0,
                      max: 1.0,
                      divisions: 20,
                      display: '${(normCam.hostRatio * 100).round()}%',
                      onChanged: (v) => setState(() => _hostRatio = v),
                    ),
                    _sliderRow(
                      label: 'Guest Camera Ratio',
                      value: _guestRatio,
                      min: 0.0,
                      max: 1.0,
                      divisions: 20,
                      display: '${(normCam.guestRatio * 100).round()}%',
                      onChanged: (v) => setState(() => _guestRatio = v),
                    ),
                    _sliderRow(
                      label: 'Wide Shot Ratio',
                      value: _wideRatio,
                      min: 0.0,
                      max: 1.0,
                      divisions: 20,
                      display: '${(normCam.wideShotRatio * 100).round()}%',
                      onChanged: (v) => setState(() => _wideRatio = v),
                    ),

                    // PACING RULES
                    _sectionHeader(
                      'Pacing & Cut Rules',
                      Icons.speed_rounded,
                      const Color(0xFFF59E0B),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: _energyProfile,
                            isDense: true,
                            dropdownColor: th.bgPanel,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Colors.white,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Energy Profile',
                              isDense: true,
                            ),
                            items: PacingRuleBookConfig.allowedEnergyProfiles
                                .map((e) => DropdownMenuItem(
                                      value: e,
                                      child: Text(e.toUpperCase()),
                                    ))
                                .toList(),
                            onChanged: (v) => setState(
                              () => _energyProfile = v ?? 'conversational',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: StudioCompactToggle(
                            label: 'Jump-Cut Dead Air',
                            value: _jumpCutDeadAir,
                            activeColor: const Color(0xFFF59E0B),
                            onChanged: (v) =>
                                setState(() => _jumpCutDeadAir = v),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: StudioCompactToggle(
                            label: 'Preserve Breaths',
                            value: _preserveBreaths,
                            activeColor: const Color(0xFF10B981),
                            onChanged: (v) =>
                                setState(() => _preserveBreaths = v),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _sliderRow(
                      label: 'Cut Cadence',
                      value: _cutCadence,
                      min: 1.5,
                      max: 15.0,
                      divisions: 27,
                      display: '${_cutCadence.toStringAsFixed(1)}s',
                      onChanged: (v) => setState(() => _cutCadence = v),
                    ),
                    _sliderRow(
                      label: 'Max Allowed Pause',
                      value: _maxPause,
                      min: 0.30,
                      max: 3.0,
                      divisions: 27,
                      display: '${_maxPause.toStringAsFixed(2)}s',
                      onChanged: (v) => setState(() => _maxPause = v),
                    ),
                    _sliderRow(
                      label: 'B-Roll Refresh Cadence',
                      value: _brollInterval,
                      min: 0.0,
                      max: 25.0,
                      divisions: 25,
                      display: _brollInterval < 0.5
                          ? 'Off'
                          : '${_brollInterval.toStringAsFixed(0)}s',
                      onChanged: (v) => setState(() => _brollInterval = v),
                    ),

                    // CAPTION STYLE
                    _sectionHeader(
                      'Caption Style Rules',
                      Icons.closed_caption_rounded,
                      const Color(0xFF10B981),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: _captionPreset,
                            isDense: true,
                            dropdownColor: th.bgPanel,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Colors.white,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Caption Preset',
                              isDense: true,
                            ),
                            items: CaptionRuleBookConfig.allowedPresets
                                .map((e) => DropdownMenuItem(
                                      value: e,
                                      child: Text(e),
                                    ))
                                .toList(),
                            onChanged: (v) => setState(
                              () => _captionPreset = v ?? 'urdu_nastaleeq',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _fontCtrl,
                            style: const TextStyle(fontSize: 11.5),
                            decoration: const InputDecoration(
                              labelText: 'Font Name',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 96,
                          child: TextField(
                            controller: _highlightCtrl,
                            style: const TextStyle(fontSize: 11.5),
                            decoration: const InputDecoration(
                              labelText: 'Highlight Hex',
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: _sliderRow(
                            label: 'Font Size',
                            value: _captionFontSize.toDouble(),
                            min: 24.0,
                            max: 96.0,
                            divisions: 36,
                            display: '${_captionFontSize}px',
                            onChanged: (v) =>
                                setState(() => _captionFontSize = v.round()),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 120,
                          child: StudioCompactToggle(
                            label: 'RTL (Urdu/Ar)',
                            value: _captionRtl,
                            activeColor: const Color(0xFF10B981),
                            onChanged: (v) => setState(() => _captionRtl = v),
                          ),
                        ),
                      ],
                    ),
                    _sliderRow(
                      label: 'Words Per Line',
                      value: _wordsPerLine.toDouble(),
                      min: 1.0,
                      max: 10.0,
                      divisions: 9,
                      display: '$_wordsPerLine w',
                      onChanged: (v) =>
                          setState(() => _wordsPerLine = v.round()),
                    ),

                    // CUSTOM RULES WITH MANDATORY "REASON" ("WHY")
                    Row(
                      children: [
                        Expanded(
                          child: _sectionHeader(
                            'Custom Rules (Every Rule Includes WHY)',
                            Icons.rule_rounded,
                            const Color(0xFFEC4899),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _addEmptyRuleRow,
                          icon: const Icon(Icons.add_circle_outline_rounded,
                              size: 14),
                          label: const Text(
                            'Add Rule',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                    for (int i = 0; i < _ruleRows.length; i++)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: th.bgSurface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color:
                                const Color(0xFFEC4899).withValues(alpha: 0.30),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'Rule #${i + 1}',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFFF472B6),
                                  ),
                                ),
                                const Spacer(),
                                if (_ruleRows.length > 1)
                                  IconButton(
                                    tooltip: 'Remove Rule',
                                    onPressed: () => _removeRuleRow(i),
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 15,
                                      color: Colors.redAccent,
                                    ),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 24,
                                      minHeight: 24,
                                    ),
                                  ),
                              ],
                            ),
                            TextField(
                              controller: _ruleRows[i].rule,
                              style: const TextStyle(fontSize: 11.5),
                              decoration: const InputDecoration(
                                labelText: 'Rule (What the AI must do/avoid)',
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _ruleRows[i].reason,
                              style: const TextStyle(fontSize: 11.5),
                              decoration: const InputDecoration(
                                labelText: 'Reason (Why this rule exists)',
                                isDense: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
      ),
      actions: [
        if (!widget.isCreatingNew && RuleBookService.listRuleBooks().length > 1)
          TextButton.icon(
            onPressed: () {
              RuleBookService.deleteRuleBook(widget.initialBook.id);
              Navigator.of(context).pop(RuleBookService.getActiveRuleBook());
            },
            icon: const Icon(Icons.delete_rounded,
                size: 15, color: Colors.redAccent),
            label: const Text(
              'Delete',
              style: TextStyle(color: Colors.redAccent),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          onPressed: _saveAndClose,
          icon: const Icon(Icons.save_rounded, size: 15),
          label: const Text('Save Rule Book JSON'),
        ),
      ],
    );
  }
}
