import 'dart:convert';
import 'ai_tools_service.dart';
import 'feature_notes.dart';

/// One editor capability. Register a new feature as one more AgentTool.
class AgentTool {
  final String name;
  final String description; // include the arguments
  final Future<String> Function(Map<String, dynamic> args) run;
  const AgentTool(this.name, this.description, this.run);
}

class AgentAction {
  final String tool;
  final Map<String, dynamic> args;
  const AgentAction(this.tool, this.args);
}

class AgentPlan {
  final String reply;
  final List<AgentAction> actions;
  const AgentPlan(this.reply, this.actions);
}

class AgentService {
  static Future<AgentPlan> plan({
    required List<AgentTool> tools,
    required String projectState,
    required List<Map<String, String>> history, // {role: user|model, text}
  }) async {
    final features = await FeatureNotes.load();
    final system = '''
You are the editing agent inside FFmpeg Studio. Reply in the user's language.
Use ONLY these tools:
${tools.map((t) => '- ${t.name}: ${t.description}').join('\n')}
Return JSON: {"reply":"short explanation","actions":[{"tool":"name","args":{}}]}
The user approves before anything runs. If unclear or impossible, ask and leave actions empty.
Never write Quran Arabic or its translation yourself or take it from a transcript; use quran_captions, and ask if unsure of the surah and ayah numbers.
Before making a reel, ask which font the user wants; you cannot set fonts, so tell them to select it in the caption tab.
For 5 reels from a link: first plan download_video then add_captions only. After they run and the user says continue, pick 5 complete, self-contained moments of 20-60s from the captions and plan audio_reels, listing each title and time in reply.
Times are seconds. Never invent timestamps. Cuts shift later times, so send all removals in one delete_ranges call.
For a viral reel, choose from the captions; if there are none, plan add_captions first and nothing else.
App features (UI labels). For one without a tool, tell the user where to find it; never claim you did it:
$features
Current project:
$projectState''';
    final text = await AiToolsService.agentGemini({
      'systemInstruction': {'parts': [{'text': system}]},
      'contents': [
        for (final m in history)
          {'role': m['role'], 'parts': [{'text': m['text']}]}
      ],
      'generationConfig': {'responseMimeType': 'application/json'},
    });
    final data = jsonDecode(text) as Map<String, dynamic>;
    return AgentPlan('${data['reply'] ?? ''}', [
      for (final a in (data['actions'] as List? ?? const []))
        AgentAction('${a['tool']}', Map<String, dynamic>.from(a['args'] ?? {})),
    ]);
  }
}
