import 'package:flutter/material.dart';
import '../services/agent_service.dart';
import '../services/voice_command.dart';

class AgentPanel extends StatefulWidget {
  final List<AgentTool> tools;
  final String Function() readState;
  final VoidCallback onClose;
  const AgentPanel({super.key, required this.tools, required this.readState, required this.onClose});
  @override
  State<AgentPanel> createState() => _AgentPanelState();
}

// Kept while the app runs, so closing the dialog keeps the chat.
final List<Map<String, String>> _history = [];
List<AgentAction> _pending = [];
Offset? _pos;
Size _size = const Size(320, 420);

class _AgentPanelState extends State<AgentPanel> {
  final _input = TextEditingController();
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
    final word = text.toLowerCase();
    if (_pending.isNotEmpty && const ['yes', 'ok', 'ہاں', 'جی ہاں'].contains(word)) {
      _add('user', text);
      return _approve();
    }
    _pending = [];
    _busy = true;
    _add('user', text);
    try {
      final plan = await AgentService.plan(
        tools: widget.tools,
        projectState: widget.readState(),
        history: _history.length > 20
            ? _history.sublist(_history.length - 20)
            : _history,
      );
      _pending = plan.actions;
      // Small, undoable edits run at once; everything else waits for approval.
      const quick = {'split', 'add_captions', 'caption_style', 'enhance_color', 'reels_format', 'undo'};
      final runNow = plan.actions.isNotEmpty && plan.actions.every((a) => quick.contains(a.tool));
      _add('model', [
        plan.reply,
        for (final a in plan.actions) '• ${a.tool} ${a.args}',
      ].join('\n'));
      if (runNow) return _approve();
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

  // A floating window: drag the title bar, resize from the lower-left corner.
  // Dropped near a side edge, it sticks to that edge. The editor stays usable.
  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.of(context).size;
    final w = _size.width.clamp(260.0, screen.width).toDouble();
    final h = _size.height.clamp(240.0, screen.height).toDouble();
    final at = _pos ?? Offset(screen.width - w - 8, screen.height - h - 8);
    final x = at.dx.clamp(0.0, screen.width - w).toDouble();
    final y = at.dy.clamp(0.0, screen.height - h).toDouble();
    return Positioned(
      left: x,
      top: y,
      width: w,
      height: h,
      child: Material(
        elevation: 12,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) => setState(() => _pos = Offset(x, y) + d.delta),
            onPanEnd: (_) => setState(() {
              if (x < 40) _pos = Offset(0, y);
              if (x > screen.width - w - 40) _pos = Offset(screen.width - w, y);
            }),
            child: Row(children: [
              const SizedBox(width: 10),
              const Icon(Icons.drag_indicator, size: 16),
              const Expanded(child: Text(' AI Agent')),
              IconButton(
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: widget.onClose),
            ]),
          ),
          Expanded(
            child: ListView(reverse: true, padding: const EdgeInsets.all(8), children: [
              for (final m in _history.reversed)
                Align(
                  alignment: m['role'] == 'user'
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Card(
                    child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: SelectableText(m['text']!,
                            style: const TextStyle(fontSize: 13))),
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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: TextField(
              controller: _input,
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                hintText: 'کیا کرنا ہے؟',
                prefixIcon: IconButton(
                    icon: Icon(_voice.recording ? Icons.stop_circle : Icons.mic),
                    onPressed: _busy ? null : _mic),
                suffixIcon:
                    IconButton(icon: const Icon(Icons.send), onPressed: _send),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeDownLeft,
              child: GestureDetector(
                onPanUpdate: (d) => setState(() {
                  final nw = (w - d.delta.dx).clamp(260.0, x + w).toDouble();
                  _pos = Offset(x + w - nw, y);
                  _size = Size(nw, h + d.delta.dy);
                }),
                child: const Padding(
                    padding: EdgeInsets.all(3),
                    child: Icon(Icons.south_west, size: 14)),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
