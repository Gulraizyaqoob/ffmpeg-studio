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

/// Fault-tolerant JSON parser for LLM responses.
/// Safely handles top-level JSON objects `{...}`, top-level JSON arrays `[...]`,
/// 1-element wrapped arrays `[{...}]`, and markdown fences without ever throwing
/// `List<dynamic> is not a subtype of Map<String, dynamic>`.
class AgentJson {
  static dynamic tryDecodeAny(String raw) {
    var s = raw.trim();
    if (s.startsWith('```')) {
      s = s
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }
    try {
      return jsonDecode(s);
    } catch (_) {
      final objStart = s.indexOf('{');
      final arrStart = s.indexOf('[');
      if (arrStart >= 0 && (objStart < 0 || arrStart < objStart)) {
        final arrEnd = s.lastIndexOf(']');
        if (arrEnd > arrStart) {
          try {
            return jsonDecode(s.substring(arrStart, arrEnd + 1));
          } catch (_) {}
        }
      }
      if (objStart >= 0) {
        final objEnd = s.lastIndexOf('}');
        if (objEnd > objStart) {
          try {
            return jsonDecode(s.substring(objStart, objEnd + 1));
          } catch (_) {}
        }
      }
    }
    return null;
  }

  /// Always returns a `Map<String, dynamic>` — unwraps `[{...}]` if Gemini wrapped an object in a list.
  static Map<String, dynamic> decodeMap(String raw) {
    final decoded = tryDecodeAny(raw);
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    if (decoded is List && decoded.isNotEmpty) {
      final first = decoded.first;
      if (first is Map) {
        // Check if it's a list of tool calls [{"tool":...}] vs wrapped plan [{"reply":...,"actions":...}]
        if (first.containsKey('tool') && !first.containsKey('reply')) {
          return {'reply': '', 'actions': decoded};
        }
        return Map<String, dynamic>.from(first);
      }
    }
    return <String, dynamic>{};
  }

  /// Always returns a `List<dynamic>` whether Gemini returned `[...]` directly OR `{"items": [...]}`.
  static List<dynamic> decodeList(
    String raw, [
    List<String> candidateKeys = const [],
  ]) {
    final decoded = tryDecodeAny(raw);
    if (decoded is List) return decoded;
    if (decoded is Map) {
      for (final k in candidateKeys) {
        final v = decoded[k];
        if (v is List) return v;
      }
      for (final v in decoded.values) {
        if (v is List) return v;
      }
    }
    return const [];
  }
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

OUTPUT FORMAT (STRICT JSON OBJECT):
Return ONLY a valid JSON object: {"reply":"short explanation in selected language","actions":[{"tool":"name","args":{}}]}
Use ONLY registered tools below. If a request is unclear or missing key info, ask briefly with empty actions [].

REGISTERED TOOLS:
${tools.map((t) => '- ${t.name}: ${t.description}').join('\n')}

CRITICAL EDITING RULES:
1. QURAN ACCURACY & TOPIC-TO-VIDEO:
   - NEVER write or invent Quran Arabic or Urdu/English translations yourself, and NEVER take Quran text from voice transcripts.
   - If the user asks to **BUILD/MAKE a Quran video** on a topic (e.g. "صبر کے موضوع پر مدینہ تھیم کے ساتھ قرآنی ویڈیو بناؤ" or "make a Quran video about Rizq"), call **`quran_video` directly with `topic` set** (e.g. `{"tool":"quran_video","args":{"topic":"صبر","theme":"medina","word_highlight":true}}`)! `quran_video` will automatically resolve the authentic Surah/Ayah and fetch 100% verified text & recitation from api.alquran.cloud. Do NOT stop at `quran_topic_search` when the user asked to build a video!
   - Use `quran_topic_search` ONLY when the user merely asks to search/list/show ayat on a topic without building a video yet.
2. QURAN DEFAULTS, WORD-BY-WORD HIGHLIGHT & EDITABLE C1: `quran_video` has 50 Islamic themes (1..50 or keywords like medina/makkah/fajr/maghrib/lanterns/mihrab/minimal/random), 12 Qaris (default ar.alafasy), 10 translations (default ur.jalandhry), spoken translation (none|ur|en), word-by-word golden highlight (`word_highlight: true`), and `editable_captions: true` on C1!
3. NEXT-GEN AI WORKFLOWS:
   - `topic_to_video`: when the user asks to make a documentary / video / reel on ANY topic (e.g. "Honeybee documentary", "اسلامی تاریخ پر ویڈیو"), call `topic_to_video` with `{topic, scene_count, lang, ratio}`.
   - `remove_retakes`: cuts repeated/stumbled takes & filler words automatically while keeping the final best delivery.
   - `analyze_video_vision`: visually inspects video frames with Gemini Vision (even silent videos!), finds blurry shots, picks best thumbnail time, and fixes lighting/color.
   - `full_video_polish`: 1-prompt complete edit (noise cleanup -> silence cut -> C1 captions -> retake cut -> preset & color -> Smart V2 B-Rolls + whoosh SFX).
   - `generate_thumbnail` & `youtube_seo_package`: creates high-CTR viral YouTube thumbnails (with AI subject cutout) + Chapters/Titles/Tags.
   - `save_brand_kit`, `apply_brand_kit`, `list_brand_kits`: saves & applies reusable Channel Brand Kits in 1 click.
   - `add_bgm_and_beats`: adds background vocal hum / ambient pad / music on A2 with Auto-Ducking + optional Beat-Sync V1 cuts.
4. SMART AUTO B-ROLL, STOCK VIDEOS, STICKERS, MOTION TEXT & FREE ONLINE AI VIDEO:
   - `search_stock_videos` & `add_stock_video`: searches & downloads free HD stock videos across Mixkit, Pexels, Pixabay, Coverr, Wikimedia, Archive.org & NASA, placing clips directly onto V1 or V2!
   - `add_animated_text` & `add_ticker_strip`: adds 276+ animated motion text presets (Lower Thirds, Name Tags, Chapter Reveals, Start/Intro Screens, End Screens, Kinetic, Typewriter, Neon/Glitch, Promo) AND Urdu/English Scrolling News Ticker Strips (پٹی — auto Right-to-Left for Urdu, Left-to-Right for English)!
   - `news_article_highlight`: creates an animated documentary-style Newspaper / News Website Cutout clip with a sweeping highlighter marker strip (اخبار/نیوز آرٹیکل پٹی ہائی لائٹ) + 3D zoom & optional marker SFX on any line (English or Urdu RTL), supporting URL auto-fetch (`url`) or custom `headline`/`body`/`highlight` text, and adds it directly to V2 overlay or V1! Whenever the user asks to highlight a line in a news article / newspaper cutout, call `news_article_highlight` directly.
   - `add_sticker`: drops Live-Editable HD vector stickers (Subscribe, Subscribe Now, Sale Now, Buy Now, New Arrival, Mega Sale, Instagram/Social Badges, Arrows, Viral, Islamic/Urdu — with separate editable Line 1 & Line 2 text + colors in Properties!) onto V2 with entrance animations!
   - `add_audio_spectrum`: adds 20 audio-reactive Spectrum Visualizer designs (Rounded Bars, Mirror, Circular Ring, Square LED, Floating Dots, Smooth Wave, Tall/Mini Bars, Gold, Rainbow, Pulse Rings, Voice ECG) synced live to audio/video tracks!
   - `apply_video_effect`: applies 34 Pro Video Effects (35mm Film Grain, 16mm Vintage, VHS, Dreamy Halation Glow, Light Leaks, RGB Split, Cyber Glitch, CCTV, Night Vision, Scanlines, Handheld Shake, Tilt-Shift Blur, Noir B&W, Thermal, Duotones, Teal & Orange & more) + stackable Film Grain!
   - `stabilize_video`: stabilizes shaky handheld videos (Light, Medium, Strong, Tripod Lock with Auto-Zoom clean edges) using 2-pass vidstab / deshake!
   - Pro Studio Suite (`pro_speed_ramp`, `pro_optical_flow_slowmo`, `pro_upscale_denoise`, `pro_censor_blur`, `pro_master_audio`, `pro_detect_scenes`, `pro_reverse_or_loop`, `pro_generate_chapters`): Velocity Speed Ramping, 60fps Optical Flow Slow-Mo, 4K Upscale+Denoise, Face/Plate/Logo Blur & Mosaic, 10-Band EQ & -14 LUFS Audio Mastering, Auto Scene Detection & Splitting, Reverse/Boomerang/Seamless Loop, and YouTube Chapters!
   - Pro Audio Studio (`audio_voice_changer`, `audio_reverb_echo`, `audio_stem_split`, `audio_generate_bgm`, `audio_pitch_tempo`, `audio_fade`, `audio_podcast_leveler`, `audio_8d_stereo`): 10 Voice Changer FX, Mosque Hall & Room Acoustics Reverb/Echo, Offline AI UVR MDX-Net Vocal/Music Stem Splitter, Copyright-Free BGM Generator (Islamic Pad, Cinematic, Lo-Fi, Rain, Ocean), Independent Pitch & Tempo Shifter, Audio Fades, Podcast Auto-Leveler & De-Breath, and Viral 8D Rotating Audio / Stereo Pan / 3D Surround!
   - `generate_ai_video`: generates AI videos ONLINE using free open-source cloud models (LTX-Video, Wan 2.1, CogVideoX, HunyuanVideo, or Instant Online AI Cinema — zero local PC load!).
   - `auto_broll`, `add_self_frame_overlay`, `pick_local_asset`, `add_image`, `edit_image`, `open_image_studio`: adds Stock photos with Ken Burns, zero-cost Self-Frame Rounded PIP Overlay Cards extracted from the source video itself, varied copyright-safe local SFX/B-Roll/Music/Fonts from the Tagged Local Asset Library, Transparent PNG cutouts, and HyperFrames motion templates onto V2, plus full image editing.
5. MULTICAM & FULL VIDEO EDITOR AUTONOMY: Use `multicam_edit` / `podcast_edit` for 2–4 camera shoots. Use your full suite of studio tools so the user never has to edit manually.
6. MULTI-REEL WORKFLOW: For 5 reels from a YouTube link/topic: first plan `download_video` then `add_captions`. Once captions exist on C1, pick 5 complete self-contained 20-60s moments from C1 captions and plan `audio_reels`. When user asks to export all reels, plan `export_all_reels`.
7. TIMESTAMPS, AUDIO CUES, RULE BOOK & SMOOTH CUTS: Times are in seconds. Never invent timestamps not present in project state. Always respect the `ACTIVE RULE BOOK` rules (and their `REASON`s) shown in CURRENT PROJECT STATE — including `voiceDb`, `musicDb`, `maxNoiseReductionLevel`, `multiCamRules`, `pacingRules`, and `captionStyle`. When CURRENT PROJECT STATE contains an `Enriched Transcript` with inline `[PAUSE Xs]`, `[SILENCE Xs]`, `[BREATH]`, `[LAUGHTER]` cues and `{safeCut:start..end}` hints, ALWAYS place `split` and `delete_ranges` cut points inside natural pauses/silences (`{safeCut}`) rather than mid-word or mid-breath to avoid harsh jump cuts. For full Rule-Book-driven editing, use `run_specialist_edl` (2-tier Manager -> Specialist Skill -> JSON EDL -> lossless FFmpeg `-c copy`) or `switch_rule_book`. Cuts shift later times, so send all deletions in a single `delete_ranges` call.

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

    final decoded = AgentJson.decodeMap(text);
    if (decoded.isEmpty) {
      return AgentPlan(text.trim(), const []);
    }
    return AgentPlan('${decoded['reply'] ?? ''}', [
      for (final a in (decoded['actions'] as List? ?? const []))
        if (a is Map && a['tool'] != null)
          AgentAction(
            '${a['tool']}',
            Map<String, dynamic>.from((a['args'] as Map?) ?? const {}),
          ),
    ]);
  }
}
