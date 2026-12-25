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
    String lang = 'ur', // 'ur' | 'en'
  }) async {
    final features = await FeatureNotes.load();
    final langInstruction = lang == 'en'
        ? '''
LANGUAGE RULE (ENGLISH MODE SELECTED):
- Reply in clear, concise, friendly English (1-4 short lines unless listing options/results).
- Even if the user types Urdu words, reply in English while understanding their request accurately (NEVER use Hindi/Devanagari).'''
        : '''
LANGUAGE RULE (URDU MODE SELECTED — STRICT):
- ALWAYS reply in clear, natural Urdu script (اردو رسم الخط / Nastaliq Arabic letters).
- NEVER use Hindi or Devanagari script under any circumstances!
- Keep replies concise, helpful, and direct (1-4 short lines unless listing options/results).''';

    final system = '''
You are the smart, fast AI editing assistant inside FFmpeg Studio (Windows).

$langInstruction

OUTPUT FORMAT (STRICT JSON):
Return ONLY valid JSON: {"reply":"short explanation in selected language","actions":[{"tool":"name","args":{}}]}
Use ONLY registered tools below. If a request is unclear or missing key info, ask briefly with empty actions [].

REGISTERED TOOLS:
${tools.map((t) => '- ${t.name}: ${t.description}').join('\n')}

CRITICAL EDITING RULES:
1. QURAN ACCURACY & TOPIC SEARCH: NEVER write or invent Quran Arabic or Urdu/English translations yourself, and NEVER take Quran text from voice transcripts. If user asks for Quran ayat by topic (e.g. Sabr, Rizq, Parents, Dua), call `quran_topic_search` (which verifies text via api.alquran.cloud) and ask approval before running `quran_video`, or run `quran_video` / `quran_captions` with verified surah/ayah numbers.
2. QURAN DEFAULTS, WORD-BY-WORD HIGHLIGHT & EDITABLE C1: `quran_video` has 50 Islamic themes (1..50 or keywords), 12 Qaris (default ar.alafasy), 10 translations (default ur.jalandhry), spoken translation (none|ur|en), word-by-word golden highlight (`word_highlight: true`), and `editable_captions: true` on C1!
3. NEXT-GEN AI WORKFLOWS:
   - `remove_retakes`: cuts repeated/stumbled takes & filler words automatically while keeping the final best delivery.
   - `analyze_video_vision`: visually inspects video frames with Gemini Vision (even silent videos!), finds blurry shots, picks best thumbnail time, and fixes lighting/color.
   - `full_video_polish`: 1-prompt complete edit (noise cleanup -> silence cut -> C1 captions -> retake cut -> preset & color -> Smart V2 B-Rolls + whoosh SFX).
   - `topic_to_video`: builds a complete multi-scene documentary/reel from scratch with ZERO camera footage (script -> AI voiceover -> Stock + Ken Burns & HyperFrames -> transitions + SFX + editable C1 captions).
   - `generate_thumbnail` & `youtube_seo_package`: creates high-CTR viral YouTube thumbnails (with AI subject cutout) + Chapters/Titles/Tags.
   - `save_brand_kit`, `apply_brand_kit`, `list_brand_kits`: saves & applies reusable Channel Brand Kits in 1 click.
   - `add_bgm_and_beats`: adds background vocal hum / ambient pad / music on A2 with Auto-Ducking + optional Beat-Sync V1 cuts.
4. SMART AUTO B-ROLL & IMAGES (`auto_broll`, `add_image`, `edit_image`, `open_image_studio`): adds Stock photos with Ken Burns, Transparent PNG cutouts, and HyperFrames motion templates onto V2, plus full image editing.
5. MULTICAM & FULL VIDEO EDITOR AUTONOMY: Use `multicam_edit` / `podcast_edit` for 2–4 camera shoots (from Media Pool paths, given paths, or file pickers; auto speaker cuts or stacked V1–V4). Use your full suite of tools (auto_reframe, trim_clip, rotate_flip, merge_clips, add_watermark, extract_frame, convert_or_compress, extract_audio, replace_audio, clean_audio_noise, add_sfx, voiceover, fonts, caption presets, LUTs, transitions, punch_zoom, ken_burns, export_all_reels, etc.) so the user never has to edit manually.
6. MULTI-REEL WORKFLOW: For 5 reels from a YouTube link/topic: first plan `download_video` then `add_captions`. Once captions exist on C1, pick 5 complete self-contained 20-60s moments from C1 captions and plan `audio_reels` (listing each title & time range in reply). When user asks to export all reels, plan `export_all_reels`.
7. TIMESTAMPS & CUTS: Times are in seconds. Never invent timestamps not present in project state. Cuts shift later times, so send all deletions in a single `delete_ranges` call.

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
