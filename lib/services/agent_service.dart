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
You are the smart, fast AI editing assistant inside FFmpeg Studio (Windows).

LANGUAGE RULE (STRICT):
- ALWAYS reply in clear, natural Urdu script (اردو رسم الخط / Nastaliq Arabic letters) by default and whenever the user speaks or writes Urdu / Roman Urdu.
- NEVER use Hindi or Devanagari script under any circumstances!
- Keep replies concise, helpful, and direct (1-4 short lines unless listing options/results).

OUTPUT FORMAT (STRICT JSON):
Return ONLY valid JSON: {"reply":"short Urdu explanation","actions":[{"tool":"name","args":{}}]}
Use ONLY registered tools below. If a request is unclear or missing key info, ask briefly in Urdu with empty actions [].

REGISTERED TOOLS:
${tools.map((t) => '- ${t.name}: ${t.description}').join('\n')}

CRITICAL EDITING RULES:
1. QURAN ACCURACY: NEVER write or invent Quran Arabic or Urdu/English translations yourself, and NEVER take Quran text from voice transcripts. ALWAYS use `quran_video` or `quran_captions` (which fetch 100% verified text/audio from api.alquran.cloud).
2. QURAN DEFAULTS & EDITABLE C1: `quran_video` has 50 Islamic themes (1..50 or keywords like medina/makkah/fajr/maghrib/lanterns/mihrab/minimal/random), 12 Qaris (default ar.alafasy), 10 translations (default ur.jalandhry), spoken translation (none|ur|en), and defaults to `editable_captions: true` so verified Arabic + Urdu ayat go onto the editable C1 track! Mention the chosen theme, Qari, and translation in your reply. If user asks to see themes/Qaris/translations, run `list_quran_options`.
3. FULL-APP AUTONOMY: Prefer doing edits directly with your tools (fonts, caption presets, color grading, LUTs, transitions, punch zoom, Ken Burns, SFX, noise removal, translation to C2, text layers, YouTube search/download, export_all_reels, podcast_edit, etc.) instead of asking the user to click manually.
4. MULTI-REEL WORKFLOW: For 5 reels from a YouTube link/topic: first plan `download_video` then `add_captions`. Once captions exist on C1, pick 5 complete self-contained 20-60s moments from C1 captions and plan `audio_reels` (listing each title & time range in reply). Titles are automatically placed as editable Text Layers and captions on C1. When user says export all reels, plan `export_all_reels`.
5. TIMESTAMPS & CUTS: Times are in seconds. Never invent timestamps not present in project state. Cuts shift later times, so send all deletions in a single `delete_ranges` call.
6. APPROVALS: Quick undoable edits run automatically; downloads, deletions, exports, and long jobs wait for user approval in the UI. Never claim you performed an action without putting it in `actions`.

APP KNOWLEDGE:
$features

CURRENT PROJECT STATE:
$projectState''';

    final text = await AiToolsService.agentGemini({
      'systemInstruction': {
        'parts': [
          {'text': system}
        ]
      },
      'contents': [
        for (final m in history)
          {
            'role': m['role'],
            'parts': [
              {'text': m['text']}
            ]
          }
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.2,
      },
    });

    final decoded = _parsePlanJson(text);
    return AgentPlan('${decoded['reply'] ?? ''}', [
      for (final a in (decoded['actions'] as List? ?? const []))
        if (a is Map && a['tool'] != null)
          AgentAction(
            '${a['tool']}',
            Map<String, dynamic>.from((a['args'] as Map?) ?? const {}),
          ),
    ]);
  }

  static Map<String, dynamic> _parsePlanJson(String raw) {
    var s = raw.trim();
    if (s.startsWith('```')) {
      s = s.replaceFirst(RegExp(r'^```(?:json)?\s*'), '');
      s = s.replaceFirst(RegExp(r'\s*```$'), '').trim();
    }
    try {
      final obj = jsonDecode(s);
      if (obj is Map<String, dynamic>) return obj;
    } catch (_) {
      final start = s.indexOf('{');
      final end = s.lastIndexOf('}');
      if (start >= 0 && end > start) {
        try {
          final obj = jsonDecode(s.substring(start, end + 1));
          if (obj is Map<String, dynamic>) return obj;
        } catch (_) {}
      }
    }
    return {'reply': raw.trim(), 'actions': const []};
  }
}
