import '../services/agent_service.dart';

enum AiActionStepStatus { pending, running, completed, failed }

class AiActionPlanStep {
  final int index;
  final AgentAction action;
  final String title;
  final String impact;
  bool selected;
  AiActionStepStatus status;
  String? error;

  AiActionPlanStep({
    required this.index,
    required this.action,
    required this.title,
    required this.impact,
    this.selected = true,
    this.status = AiActionStepStatus.pending,
    this.error,
  });
}

class AiActionPlan {
  final List<AiActionPlanStep> steps;

  AiActionPlan(this.steps);

  bool get requiresPreview =>
      steps.length > 1 ||
      steps.any((step) => _destructiveTools.contains(step.action.tool));

  factory AiActionPlan.fromActions(
    List<AgentAction> actions,
    String Function(String tool) labelFor,
    String Function(AgentAction action) previewFor,
  ) {
    return AiActionPlan([
      for (var i = 0; i < actions.length; i++)
        AiActionPlanStep(
          index: i,
          action: actions[i],
          title: labelFor(actions[i].tool),
          impact: previewFor(actions[i]),
        ),
    ]);
  }
}

const Set<String> _destructiveTools = {
  'add_captions',
  'auto_broll',
  'burn_captions',
  'clean_audio_noise',
  'delete_ranges',
  'delete_selected',
  'export',
  'export_all_reels',
  'export_reel',
  'full_video_polish',
  'merge_clips',
  'punch_zoom',
  'remove_retakes',
  'remove_silence',
  'replace_audio',
  'split',
  'trim_clip',
};
