import 'dart:convert';
import 'dart:io';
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
    required String apiKey,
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
Times are seconds. Never invent timestamps. Cuts shift later times, so send all removals in one delete_ranges call.
For a viral reel, choose from the captions; if there are none, plan add_captions first and nothing else.
App features (UI labels). For one without a tool, tell the user where to find it; never claim you did it:
$features
Current project:
$projectState''';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.postUrl(Uri.https(
          'generativelanguage.googleapis.com',
          '/v1beta/models/gemini-2.5-flash:generateContent',
          {'key': apiKey}));
      req.headers.contentType = ContentType('application', 'json', charset: 'utf-8');
      req.add(utf8.encode(jsonEncode({
        'systemInstruction': {'parts': [{'text': system}]},
        'contents': [
          for (final m in history)
            {'role': m['role'], 'parts': [{'text': m['text']}]}
        ],
        'generationConfig': {'responseMimeType': 'application/json'},
      })));
      final res = await req.close().timeout(const Duration(seconds: 60));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        throw Exception('Gemini error ${res.statusCode}');
      }
      final text = jsonDecode(body)['candidates'][0]['content']['parts'][0]['text'];
      final data = jsonDecode(text as String) as Map<String, dynamic>;
      return AgentPlan('${data['reply'] ?? ''}', [
        for (final a in (data['actions'] as List? ?? const []))
          AgentAction('${a['tool']}', Map<String, dynamic>.from(a['args'] ?? {})),
      ]);
    } finally {
      client.close(force: true);
    }
  }
}
