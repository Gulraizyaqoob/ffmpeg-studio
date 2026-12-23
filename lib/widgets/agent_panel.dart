import 'package:flutter/material.dart';
import '../services/agent_service.dart';
import '../services/voice_command.dart';

class AgentPanel extends StatefulWidget {
  final List<AgentTool> tools;
  final String Function() readState;
  const AgentPanel({super.key, required this.tools, required this.readState});
  @override
  State<AgentPanel> createState() => _AgentPanelState();
}

// Kept while the app runs, so closing the dialog keeps the chat.
final List<Map<String, String>> _history = [];

class _AgentPanelState extends State<AgentPanel> {
  final _input = TextEditingController();
  List<AgentAction> _pending = [];
  bool _busy = false;
  final _voice = VoiceCommand();

  // Tap to start, tap again to stop. The text is shown so you can check it.
  Future<void> _mic() async {
    try {
      if (!_voice.recording) {
        await _voice.start();
      } else {
        setState(() => _busy = true);
        _input.text = await _voice.stop();
      }
    } catch (e) {
      _add('model', 'Voice error: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  void _add(String role, String text) {
    _history.add({'role': role, 'text': text});
    if (mounted) setState(() {});
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    _input.clear();
    _pending = [];
    _busy = true;
    _add('user', text);
    try {
      final plan = await AgentService.plan(
        tools: widget.tools,
        projectState: widget.readState(),
        history: _history,
      );
      _pending = plan.actions;
      _add('model', [
        plan.reply,
        for (final a in plan.actions) '• ${a.tool} ${a.args}',
      ].join('\n'));
    } catch (e) {
      _add('model', 'Error: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _approve() async {
    final actions = _pending;
    setState(() {
      _pending = [];
      _busy = true;
    });
    for (final a in actions) {
      try {
        final tool = widget.tools.firstWhere((t) => t.name == a.tool);
        _add('model', '${a.tool}: ${await tool.run(a.args)}');
      } catch (e) {
        _add('model', '${a.tool} failed: $e');
        break;
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      alignment: Alignment.topRight,
      insetPadding: const EdgeInsets.only(top: 56, right: 12, bottom: 12, left: 12),
      titlePadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      contentPadding: const EdgeInsets.all(12),
      title: const Text('AI Editing Agent', style: TextStyle(fontSize: 15)),
      content: SizedBox(
        width: 340,
        height: 360,
        child: Column(children: [
          Expanded(
            child: ListView(reverse: true, children: [
              for (final m in _history.reversed)
                Align(
                  alignment: m['role'] == 'user'
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Card(
                    child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: SelectableText(m['text']!)),
                  ),
                ),
            ]),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_pending.isNotEmpty && !_busy)
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(
                  onPressed: () => setState(() => _pending = []),
                  child: const Text('Cancel')),
              FilledButton(onPressed: _approve, child: const Text('OK, do it')),
            ]),
          TextField(
            controller: _input,
            onSubmitted: (_) => _send(),
            decoration: InputDecoration(
              hintText: 'کیا کرنا ہے؟ مثلاً: 10 سیکنڈ پر کٹ لگاؤ',
              prefixIcon: IconButton(
                  icon: Icon(_voice.recording ? Icons.stop_circle : Icons.mic),
                  onPressed: _busy ? null : _mic),
              suffixIcon:
                  IconButton(icon: const Icon(Icons.send), onPressed: _send),
            ),
          ),
        ]),
      ),
    );
  }
}
