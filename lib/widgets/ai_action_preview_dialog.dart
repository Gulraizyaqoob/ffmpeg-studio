import 'package:flutter/material.dart';
import '../models/ai_action_plan.dart';

class AiActionPreviewDialog extends StatefulWidget {
  final AiActionPlan plan;
  final Future<void> Function(AiActionPlanStep step) onExecute;

  const AiActionPreviewDialog({
    super.key,
    required this.plan,
    required this.onExecute,
  });

  @override
  State<AiActionPreviewDialog> createState() => _AiActionPreviewDialogState();
}

class _AiActionPreviewDialogState extends State<AiActionPreviewDialog> {
  bool _running = false;
  bool _finished = false;

  Future<void> _applySelected() async {
    final steps = widget.plan.steps.where((step) => step.selected).toList();
    if (steps.isEmpty) return;
    setState(() => _running = true);
    for (final step in steps) {
      setState(() => step.status = AiActionStepStatus.running);
      try {
        await widget.onExecute(step);
        setState(() => step.status = AiActionStepStatus.completed);
      } catch (error) {
        setState(() {
          step
            ..status = AiActionStepStatus.failed
            ..error = error.toString();
        });
        break;
      }
    }
    if (mounted) {
      setState(() {
        _running = false;
        _finished = true;
      });
    }
  }

  void _setAll(bool selected) {
    setState(() {
      for (final step in widget.plan.steps) {
        step.selected = selected;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final allSelected = widget.plan.steps.every((step) => step.selected);
    final selectedCount =
        widget.plan.steps.where((step) => step.selected).length;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.fact_check_outlined, color: Color(0xFF06B6D4)),
          SizedBox(width: 10),
          Expanded(child: Text('AI Action Preview')),
        ],
      ),
      content: SizedBox(
        width: 520,
        height: 390,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _finished
                  ? 'Execution results'
                  : 'Review the planned changes and choose which steps to run.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (!_running && !_finished) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _setAll(!allSelected),
                  icon: Icon(
                    allSelected
                        ? Icons.deselect_rounded
                        : Icons.select_all_rounded,
                  ),
                  label: Text(allSelected ? 'Clear All' : 'Select All'),
                ),
              ),
            ],
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                itemCount: widget.plan.steps.length,
                itemBuilder: (context, index) {
                  final step = widget.plan.steps[index];
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: _statusIcon(step.status),
                    title: Text(
                      '${step.index + 1}. ${step.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(step.impact),
                        if (step.error != null)
                          Text(
                            step.error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                      ],
                    ),
                    trailing: _running || _finished
                        ? null
                        : Checkbox(
                            value: step.selected,
                            onChanged: (value) => setState(
                              () => step.selected = value ?? false,
                            ),
                          ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (!_running && !_finished)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        if (_running)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        FilledButton(
          onPressed: _finished
              ? () => Navigator.of(context).pop()
              : (_running || selectedCount == 0 ? null : _applySelected),
          child: Text(
            _finished
                ? 'Close'
                : 'Apply Selected ($selectedCount)',
          ),
        ),
      ],
    );
  }

  Widget _statusIcon(AiActionStepStatus status) {
    switch (status) {
      case AiActionStepStatus.running:
        return const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        );
      case AiActionStepStatus.completed:
        return const Icon(Icons.check_circle, color: Color(0xFF10B981));
      case AiActionStepStatus.failed:
        return const Icon(Icons.error, color: Color(0xFFEF4444));
      case AiActionStepStatus.pending:
        return const Icon(Icons.circle_outlined, color: Color(0xFF94A3B8));
    }
  }
}
