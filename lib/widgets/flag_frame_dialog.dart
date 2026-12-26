import 'dart:io';
import 'package:flutter/material.dart';
import '../services/rule_book_service.dart';
import 'color_picker_dialog.dart';

class FlagFrameFeedbackResult {
  final String whatToFix;
  final String whyReason;
  final double patchRadiusSec;
  final bool saveAsPermanentRule;

  const FlagFrameFeedbackResult({
    required this.whatToFix,
    required this.whyReason,
    required this.patchRadiusSec,
    required this.saveAsPermanentRule,
  });
}

/// Compact human-in-the-loop dialog opened by "Flag Frame to AI" on the player toolbar.
/// Displays the captured PNG frame + exact timestamp, collects "What needs to be fixed?"
/// and "Why? (Reason for AI)", and lets the user save the fix permanently to the Rule Book.
class FlagFrameDialog extends StatefulWidget {
  final String framePngPath;
  final double timelineSec;
  final double localClipSec;
  final String clipName;

  const FlagFrameDialog({
    super.key,
    required this.framePngPath,
    required this.timelineSec,
    required this.localClipSec,
    required this.clipName,
  });

  static Future<FlagFrameFeedbackResult?> show(
    BuildContext context, {
    required String framePngPath,
    required double timelineSec,
    required double localClipSec,
    required String clipName,
  }) {
    return showDialog<FlagFrameFeedbackResult>(
      context: context,
      builder: (_) => FlagFrameDialog(
        framePngPath: framePngPath,
        timelineSec: timelineSec,
        localClipSec: localClipSec,
        clipName: clipName,
      ),
    );
  }

  @override
  State<FlagFrameDialog> createState() => _FlagFrameDialogState();
}

class _FlagFrameDialogState extends State<FlagFrameDialog> {
  final TextEditingController _fixCtrl = TextEditingController();
  final TextEditingController _whyCtrl = TextEditingController();
  double _patchRadiusSec = 2.0;
  bool _savePermanentRule = true;
  String? _validationError;

  static const List<({String label, String fix, String why})> _quickFixes = [
    (
      label: 'Too dark',
      fix: 'Brighten this dark segment slightly and lift midtones',
      why: 'Subject face is underexposed; keep skin tones bright and clear',
    ),
    (
      label: 'Cut mistake',
      fix: 'Cut out this stumble/mistake segment cleanly',
      why: 'Removes dead/mistaken moment without breaking pacing',
    ),
    (
      label: 'Sharpen',
      fix: 'Apply crisp unsharp clarity to this soft segment',
      why: 'Improves perceived visual sharpness on mobile screens',
    ),
    (
      label: 'Audio too quiet',
      fix: 'Boost vocal loudness on this quiet segment to match channel voiceDb',
      why: 'Maintains consistent voice volume so viewers never adjust volume',
    ),
    (
      label: 'Audio too loud',
      fix: 'Lower harsh peak volume on this segment to match channel voiceDb',
      why: 'Prevents clipping and harsh spikes on headphones',
    ),
  ];

  @override
  void dispose() {
    _fixCtrl.dispose();
    _whyCtrl.dispose();
    super.dispose();
  }

  String _fmtTimestamp(double sec) {
    final safe = sec < 0 ? 0.0 : sec;
    final m = (safe ~/ 60).toString().padLeft(2, '0');
    final s = (safe % 60).toStringAsFixed(2).padLeft(5, '0');
    return '$m:$s';
  }

  void _submit() {
    final fix = _fixCtrl.text.trim();
    final why = _whyCtrl.text.trim();
    if (fix.isEmpty) {
      setState(() => _validationError = 'Please describe what needs to be fixed.');
      return;
    }
    Navigator.of(context).pop(FlagFrameFeedbackResult(
      whatToFix: fix,
      whyReason: why.isEmpty
          ? 'Human editor flagged frame at ${_fmtTimestamp(widget.timelineSec)}'
          : why,
      patchRadiusSec: _patchRadiusSec,
      saveAsPermanentRule: _savePermanentRule,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final activeBook = RuleBookService.getActiveRuleBook();
    final hasPng = File(widget.framePngPath).existsSync();

    return AlertDialog(
      backgroundColor: th.bgPanel,
      titlePadding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      title: Row(
        children: [
          const Icon(Icons.flag_rounded, size: 18, color: Color(0xFFF97316)),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Flag Frame to AI — Segment Patch',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFF97316).withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              _fmtTimestamp(widget.timelineSec),
              style: const TextStyle(
                fontSize: 11,
                fontFamily: 'Consolas',
                fontWeight: FontWeight.w700,
                color: Color(0xFFFDBA74),
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 490,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Captured PNG frame preview
              if (hasPng)
                ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: Container(
                    height: 155,
                    color: Colors.black,
                    child: Image.file(
                      File(widget.framePngPath),
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              Text(
                'Clip: ${widget.clipName} • Captured PNG @ ${_fmtTimestamp(widget.localClipSec)}',
                style: const TextStyle(fontSize: 10, color: Colors.white60),
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 8),

              // Quick-fill chips
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final q in _quickFixes)
                    ActionChip(
                      label: Text(q.label, style: const TextStyle(fontSize: 10)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        setState(() {
                          _fixCtrl.text = q.fix;
                          _whyCtrl.text = q.why;
                          _validationError = null;
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),

              TextField(
                controller: _fixCtrl,
                maxLines: 2,
                style: const TextStyle(fontSize: 12, color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'What needs to be fixed?',
                  hintText:
                      'e.g. Too dark, harsh jump cut, boost voice, sharpen face...',
                  errorText: _validationError,
                  isDense: true,
                ),
                onChanged: (_) {
                  if (_validationError != null) {
                    setState(() => _validationError = null);
                  }
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _whyCtrl,
                maxLines: 2,
                style: const TextStyle(fontSize: 12, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Why? (Reason for AI)',
                  hintText:
                      'e.g. Explain the style preference so the AI avoids this mistake in future videos',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),

              // Local segment radius selector
              Row(
                children: [
                  const Text(
                    'Patch Window:',
                    style: TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                  const SizedBox(width: 6),
                  for (final r in [1.5, 2.0, 3.5, 5.0])
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: ChoiceChip(
                        label: Text(
                          '±${r.toStringAsFixed(1)}s',
                          style: const TextStyle(fontSize: 10),
                        ),
                        selected: (_patchRadiusSec - r).abs() < 0.05,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() => _patchRadiusSec = r),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),

              // Checkbox: Save as permanent rule in active Rule Book
              CheckboxListTile(
                value: _savePermanentRule,
                onChanged: (v) =>
                    setState(() => _savePermanentRule = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
                contentPadding: EdgeInsets.zero,
                activeColor: const Color(0xFFF97316),
                title: const Text(
                  'Save this fix as a permanent rule in the active Rule Book',
                  style: TextStyle(fontSize: 11.5, color: Colors.white),
                ),
                subtitle: Text(
                  'Active Rule Book: "${activeBook.profileName}"',
                  style: const TextStyle(fontSize: 10, color: Color(0xFF67E8F9)),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          onPressed: _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFEA580C),
          ),
          icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
          label: const Text('Patch Segment with AI'),
        ),
      ],
    );
  }
}
