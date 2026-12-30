import 'dart:io';
import 'dart:math' as math;
import 'package:path/path.dart' as p;
import '../models/documentary_project.dart';
import 'agent_service.dart';
import 'ai_tools_service.dart';
import 'offline_ai_service.dart';
import 'piper_tts_service.dart';
import 'skill_importer_service.dart';

/// AI Engine for Documentary Studio Steps 1–3:
/// - Step 1: 8–10 Curiosity-Driven, Myth-Busting Documentary Titles + Hooks
/// - Step 2: TTS-Ready Spoken Narration Script (~135–150 words/min) + Sanitizer + Voiceover Hook
/// - Step 3: 4–6 Bullet Continuity Bible + Exact Numbered Scenes (1..N) with English Visual Prompts
class DocumentaryStudioService {
  static Future<Directory> getProjectWorkDir(DocumentaryProject project) async {
    final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
    final safeId = project.id.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    return Directory(p.join(home, 'Downloads', 'ffmpeg_studio_documentary', safeId))
        .create(recursive: true);
  }

  static Future<({String? text, String backend})> _queryLlm({
    required String systemPrompt,
    required String userPrompt,
    int maxTokens = 1600,
    bool jsonOutput = true,
    void Function(String msg, double progress)? onProgress,
  }) async {
    // 1. Prefer Gemini Cloud when API key is configured (larger context for full scripts/scenes)
    if (AiToolsService.geminiApiKey.trim().isNotEmpty) {
      try {
        onProgress?.call('Generating with Gemini AI...', 0.35);
        final raw = await AiToolsService.agentGemini({
          'systemInstruction': {
            'parts': [
              {'text': systemPrompt}
            ]
          },
          'contents': [
            {
              'role': 'user',
              'parts': [
                {'text': userPrompt}
              ]
            }
          ],
          'generationConfig': {
            if (jsonOutput) 'responseMimeType': 'application/json',
            'temperature': 0.55,
          },
        });
        if (raw.trim().isNotEmpty) {
          return (text: raw.trim(), backend: 'gemini_cloud');
        }
      } catch (_) {}
    }

    // 2. Local Offline Qwen 2.5 3B Instruct via llama.cpp
    if (OfflineAiService.isLocalLlmReady) {
      final localOut = await OfflineAiService.runLocalQwenPrompt(
        systemPrompt: systemPrompt,
        userPrompt: userPrompt,
        maxTokens: maxTokens,
        onProgress: onProgress,
      );
      if (localOut != null && localOut.trim().isNotEmpty) {
        return (text: localOut.toString().trim(), backend: 'qwen25_local');
      }
    }

    return (text: null, backend: 'offline_template');
  }

  static Future<({String text, String backend})> generateText({
    required String systemPrompt,
    required String userPrompt,
    int maxTokens = 1800,
    void Function(String msg, double progress)? onProgress,
  }) async {
    AiToolsService.loadGeminiSettings();
    final result = await _queryLlm(
      systemPrompt: systemPrompt,
      userPrompt: userPrompt,
      maxTokens: maxTokens,
      jsonOutput: false,
      onProgress: onProgress,
    );
    final text = result.text?.trim() ?? '';
    if (text.isEmpty) {
      throw StateError(
        'No documentary LLM is available. Configure Gemini or install the local Qwen model.',
      );
    }
    return (text: text, backend: result.backend);
  }

  // ===========================================================================
  // STEP 1: GENERATE 8–10 CURIOSITY-DRIVEN, MYTH-BUSTING TITLES + 1-LINE HOOKS
  // ===========================================================================
  static Future<({List<DocumentaryTitleIdea> ideas, String backend})>
      generateTitleIdeas({
    required DocumentaryProject project,
    void Function(String msg, double progress)? onProgress,
  }) async {
    final topic = project.topic.trim();
    if (topic.isEmpty) {
      throw Exception('Enter a documentary topic first.');
    }
    final lang = project.effectiveNarrationLanguage;
    final skill = SkillImporterService.byId(project.activeSkillTemplateId);
    final skillBlock = skill != null
        ? '\n${skill.toPromptInstructions(narrationLanguage: lang)}\n'
        : '';

    onProgress?.call('Step 1: Brainstorming 10 documentary titles ($lang)...', 0.15);

    final sysPrompt =
        'You are an award-winning YouTube documentary strategist. '
        'Write 9 high-CTR, curiosity-driven, myth-busting documentary titles and matching 1-line hooks strictly in $lang. '
        'Return ONLY valid JSON: {"ideas":[{"title":"...","hook":"..."}]}';

    final userPrompt = '''
TOPIC: "$topic"
NARRATION LANGUAGE: $lang (STRICT — do NOT use any other language)
TARGET DURATION: ${project.targetDurationMin.toStringAsFixed(1)} minutes (~${project.sceneCount} scenes)
$skillBlock
Produce 9 distinct titles that spark deep curiosity, challenge common myths, or reveal hidden history/science, each paired with a punchy 1-line cold-open hook.''';

    final llm = await _queryLlm(
      systemPrompt: sysPrompt,
      userPrompt: userPrompt,
      maxTokens: 900,
      onProgress: onProgress,
    );

    final ideas = <DocumentaryTitleIdea>[];
    if (llm.text != null) {
      final list = AgentJson.decodeList(
        llm.text!,
        const ['ideas', 'titles', 'items'],
      );
      for (final item in list) {
        if (item is Map) {
          final parsed =
              DocumentaryTitleIdea.fromJson(Map<String, dynamic>.from(item));
          if (parsed.title.isNotEmpty) ideas.add(parsed);
        }
      }
    }

    if (ideas.length < 4) {
      ideas
        ..clear()
        ..addAll(_fallbackTitleIdeas(topic));
    }

    onProgress?.call('Generated ${ideas.length} documentary title ideas!', 1.0);
    return (ideas: ideas.take(10).toList(), backend: llm.backend);
  }

  static List<DocumentaryTitleIdea> _fallbackTitleIdeas(String topic) => [
        DocumentaryTitleIdea(
          title: 'The Hidden Truth About $topic Nobody Talks About',
          hook: 'Everything you were taught about $topic leaves out the single turning point that changed history.',
        ),
        DocumentaryTitleIdea(
          title: 'Why Everything You Know About $topic Is Wrong',
          hook: 'What looks simple on the surface hides a century-old secret waiting in plain sight.',
        ),
        DocumentaryTitleIdea(
          title: 'Inside the Forgotten World of $topic',
          hook: 'Step past the textbook headlines and witness how $topic actually unfolded.',
        ),
        DocumentaryTitleIdea(
          title: 'How $topic Secretly Reshaped the Modern World',
          hook: 'Every day you rely on the quiet consequences of a forgotten breakthrough in $topic.',
        ),
        DocumentaryTitleIdea(
          title: 'The Untold Rise and Mystery of $topic',
          hook: 'Before anyone knew its name, a handful of pioneers risked everything on $topic.',
        ),
        DocumentaryTitleIdea(
          title: 'What Historians Missed About $topic for 100 Years',
          hook: 'New evidence is forcing experts to rewrite the opening chapter of $topic.',
        ),
        DocumentaryTitleIdea(
          title: 'The Impossible Engineering Behind $topic',
          hook: 'How did people with almost no modern tools pull off something engineers still debate today?',
        ),
        DocumentaryTitleIdea(
          title: 'The Real Story Behind $topic: Myth vs Reality',
          hook: 'Separate cinematic legend from documented fact in this deep dive into $topic.',
        ),
      ];

  // ===========================================================================
  // STEP 2: TTS-READY SPOKEN NARRATION SCRIPT (~135–150 WORDS/MIN) + VOICEOVER
  // ===========================================================================
  static Future<({String script, String backend})> generateTtsScript({
    required DocumentaryProject project,
    void Function(String msg, double progress)? onProgress,
  }) async {
    final title = project.selectedTitle.trim().isNotEmpty
        ? project.selectedTitle.trim()
        : project.topic.trim();
    if (title.isEmpty) {
      throw Exception('Select or enter a documentary title in Step 1 first.');
    }

    final lang = project.effectiveNarrationLanguage;
    final targetWords = project.targetWordCount;
    final minWords = (project.targetDurationMin * 135).round().clamp(60, 4500).toInt();
    final maxWords = (project.targetDurationMin * 150).round().clamp(80, 5000).toInt();
    final skill = SkillImporterService.byId(project.activeSkillTemplateId);
    final skillBlock = skill != null
        ? '\n${skill.toPromptInstructions(narrationLanguage: lang)}\n'
        : '';

    onProgress?.call(
      'Step 2: Writing TTS-ready script (~$targetWords words in $lang)...',
      0.18,
    );

    final sysPrompt =
        'You are a master documentary scriptwriter crafting pure spoken narration for Text-to-Speech (TTS). '
        'Write STRICTLY in $lang. '
        'CRITICAL FORMAT RULES: '
        '1) Start with a gripping cold open and a direct second-person hook ("Imagine...", "Look closely..."). '
        '2) Target $minWords to $maxWords spoken words (~135-150 words/min). '
        '3) Output ONLY clean spoken narration prose. NEVER include timestamps, scene numbers, speaker labels ("Narrator:"), [Music], [SFX], [Pause], stage directions, or markdown headings. '
        'Return ONLY valid JSON: {"script":"pure spoken narration paragraphs..."}';

    final userPrompt = '''
DOCUMENTARY TITLE: "$title"
OPENING HOOK: "${project.selectedHook}"
TOPIC: "${project.topic}"
NARRATION LANGUAGE: $lang
TARGET DURATION: ${project.targetDurationMin.toStringAsFixed(1)} minutes ($minWords-$maxWords words)
$skillBlock
Write the complete, engaging, pure spoken TTS narration script now.''';

    final llm = await _queryLlm(
      systemPrompt: sysPrompt,
      userPrompt: userPrompt,
      maxTokens: 2200,
      onProgress: onProgress,
    );

    String rawScript = '';
    if (llm.text != null) {
      final map = AgentJson.decodeMap(llm.text!);
      if (map['script'] is String && (map['script'] as String).trim().isNotEmpty) {
        rawScript = map['script'] as String;
      } else if (map['narration'] is String) {
        rawScript = map['narration'] as String;
      }
    }

    if (rawScript.trim().isEmpty) {
      rawScript = _fallbackTtsScript(
        title: title,
        topic: project.topic,
        hook: project.selectedHook,
        sceneCount: project.sceneCount,
      );
    }

    final clean = sanitizeTtsScript(rawScript);
    onProgress?.call('TTS-ready script generated (${clean.split(RegExp(r'\s+')).length} words)!', 1.0);
    return (script: clean, backend: llm.backend);
  }

  /// Strips ALL timestamps, speaker labels, `[Music]`/`[SFX]` tags, visual cues,
  /// and markdown symbols so the narration is 100% clean for TTS voice synthesis.
  static String sanitizeTtsScript(String raw) {
    var text = raw.replaceAll('\r\n', '\n');
    // Remove bracketed cues like [Music], [SFX: boom], [00:12], [Scene 1], (pause), (visual: ...)
    text = text.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
    text = text.replaceAll(
      RegExp(
        r'\((?:music|sfx|sound|pause|beat|cut|visual|scene|camera|whisper|fade|tone)[^)]*\)',
        caseSensitive: false,
      ),
      ' ',
    );
    // Remove markdown headings and bold/italic markers
    text = text.replaceAll(RegExp(r'^\s*#{1,6}\s+.*$', multiLine: true), '');
    text = text.replaceAll(RegExp(r'[*_`~]+'), '');
    // Remove leading timestamps or speaker labels on lines ("00:12 - ", "Narrator:", "Host:", "VO:")
    final cleanLines = <String>[];
    for (final rawLine in text.split('\n')) {
      var line = rawLine.trim();
      line = line.replaceFirst(
        RegExp(r'^(?:\d{1,2}:\d{2}(?::\d{2})?(?:\s*[-–]\s*\d{1,2}:\d{2}(?::\d{2})?)?)\s*[:\-–]?\s*'),
        '',
      );
      line = line.replaceFirst(
        RegExp(
          r'^(?:narrator|host|speaker|voiceover|vo|scene\s*\d+|visual|audio|sfx)\s*:\s*',
          caseSensitive: false,
        ),
        '',
      );
      line = line.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
      if (line.isNotEmpty) cleanLines.add(line);
    }
    return cleanLines.join('\n\n').trim();
  }

  static String _fallbackTtsScript({
    required String title,
    required String topic,
    required String hook,
    required int sceneCount,
  }) {
    final opening = hook.isNotEmpty
        ? hook
        : 'Picture yourself stepping back in time to witness the hidden reality of $topic.';
    final paras = <String>[
      '$opening Most people pass right by the story of $title without realizing how deeply it still shapes the world around you today.',
      'To understand what truly happened, you have to look beyond simplified summaries and examine the real conditions on the ground. Every detail, from the tools people held in their hands to the choices made under pressure, tells a far richer story.',
      'At the center of this turning point stood ordinary minds solving extraordinary problems. Without modern shortcuts, they relied on careful observation, relentless trial and error, and bold imagination.',
      'Yet myths quickly grew around $topic. Over decades, dramatic retellings blurred the line between legend and documented fact, hiding the quiet human struggle that made the breakthrough possible.',
      'When you examine the surviving records side by side, a clearer pattern emerges. Small, disciplined decisions compounded over time until an entire era shifted direction.',
      'Today, the legacy of $title lives on in ways few stop to notice. Look closely at the foundations beneath everyday life, and you can still see the fingerprints of this remarkable chapter.',
    ];
    if (sceneCount > 8) {
      paras.add(
        'That is why revisiting $topic matters now more than ever. Understanding how real breakthroughs happen changes how you see the challenges standing right in front of you.',
      );
    }
    return paras.join('\n\n');
  }

  /// Generates spoken voiceover MP3 using existing Edge-TTS / Kokoro-TTS service.
  static Future<String> generateVoiceoverAudio({
    required DocumentaryProject project,
    String ttsEngine = 'edge',
    String? piperVoiceId,
    double piperLengthScale = 1.0,
    double piperNoiseScale = 0.667,
    double piperSentenceSilence = 0.2,
    void Function(String msg, double progress)? onProgress,
  }) async {
    final cleanScript = sanitizeTtsScript(project.ttsScript);
    if (cleanScript.isEmpty) {
      throw Exception('Generate or enter a TTS script in Step 2 first.');
    }
    final dir = await getProjectWorkDir(project);
    final lang = project.effectiveNarrationLanguage.toLowerCase();
    final voiceId = lang.contains('urdu')
        ? 'ur-PK-AsadNeural'
        : (lang.contains('arabic') ? 'ar-SA-HamedNeural' : 'en-US-AndrewNeural');

    onProgress?.call('Synthesizing documentary voiceover ($voiceId)...', 0.15);
    if (ttsEngine == 'piper') {
      final selectedPiperVoice = (piperVoiceId ?? '').toLowerCase();
      if ((lang.contains('urdu') &&
              !selectedPiperVoice.startsWith('ur_') &&
              !selectedPiperVoice.startsWith('ur-')) ||
          (lang.contains('arabic') &&
              !selectedPiperVoice.startsWith('ar_') &&
              !selectedPiperVoice.startsWith('ar-'))) {
        throw UnsupportedError(
          'The selected Piper voice does not support this narration language. Choose Edge TTS or an installed compatible Piper voice.',
        );
      }
      return PiperTtsService.synthesize(
        text: cleanScript,
        voiceId: piperVoiceId ?? 'en_US-lessac-medium',
        outputDir: dir.path,
        lengthScale: piperLengthScale,
        noiseScale: piperNoiseScale,
        sentenceSilence: piperSentenceSilence,
        onProgress: onProgress,
      );
    }
    return AiToolsService.generateEdgeVoiceover(
      text: cleanScript,
      voiceId: voiceId,
      outputDir: dir.path,
      onProgress: onProgress,
    );
  }

  // ===========================================================================
  // STEP 3: CONTINUITY BIBLE (4–6 BULLETS) + NUMBERED SCENES (1..N)
  // ===========================================================================
  static Future<({
    ContinuityBible continuityBible,
    List<DocumentaryScene> scenes,
    String backend,
  })> generateContinuityAndScenes({
    required DocumentaryProject project,
    void Function(String msg, double progress)? onProgress,
  }) async {
    final cleanScript = sanitizeTtsScript(project.ttsScript);
    if (cleanScript.isEmpty) {
      throw Exception('Write or generate a script in Step 2 first.');
    }
    final count = project.sceneCount.clamp(3, 120).toInt();
    final totalSec = math.max<double>(count * 5.0, project.targetDurationMin * 60.0);
    final avgDur = (totalSec / count).clamp(4.0, 20.0).toDouble();
    final skill = SkillImporterService.byId(project.activeSkillTemplateId);
    final skillBlock = skill != null
        ? '\n${skill.toPromptInstructions(narrationLanguage: project.effectiveNarrationLanguage)}\n'
        : '';

    onProgress?.call(
      'Step 3: Building Continuity Bible & $count cinematic scenes...',
      0.18,
    );

    final sysPrompt =
        'You are a Documentary Director & Cinematographer. '
        '1) Create a ContinuityBible with 5 concise visual bullets (faces, ages, hair, period attire, key props, era, lighting & color palette) STRICTLY IN ENGLISH. '
        '2) Split the narration script into EXACTLY $count sequential scenes (sceneNumber 1..$count). '
        '3) Every scene MUST include: sceneNumber, narrationLine (exact chunk from the script), visualPlan (English shot plan), imagePrompt (vivid strictly-English cinematic visual description, NO text/watermarks), and motionPreset from [slow_zoom_in, slow_zoom_out, pan_left_to_right, pan_right_to_left, diagonal_drift, dramatic_push]. '
        'Return ONLY valid JSON: '
        '{"continuityBible":["bullet 1","bullet 2","bullet 3","bullet 4","bullet 5"],'
        '"scenes":[{"sceneNumber":1,"narrationLine":"...","visualPlan":"...","imagePrompt":"...","motionPreset":"slow_zoom_in"}]}';

    final userPrompt = '''
TITLE: "${project.selectedTitle.isNotEmpty ? project.selectedTitle : project.topic}"
TOPIC: "${project.topic}"
EXACT SCENE COUNT: $count (~${avgDur.toStringAsFixed(1)}s each)
LOCKED VISUAL STYLE: ${project.lockedVisualStyle}
$skillBlock
TTS SCRIPT TO SPLIT CHRONOLOGICALLY:
$cleanScript''';

    final llm = await _queryLlm(
      systemPrompt: sysPrompt,
      userPrompt: userPrompt,
      maxTokens: 2800,
      onProgress: onProgress,
    );

    List<String> bibleBullets = [];
    final scenes = <DocumentaryScene>[];

    if (llm.text != null) {
      final parsed = AgentJson.decodeMap(llm.text!);
      final rawBible = parsed['continuityBible'];
      if (rawBible is List) {
        bibleBullets = [
          for (final b in rawBible)
            if ('$b'.trim().isNotEmpty) '$b'.trim(),
        ];
      }
      final rawScenes = parsed['scenes'] as List? ?? const [];
      for (int i = 0; i < rawScenes.length && scenes.length < count; i++) {
        final item = rawScenes[i];
        if (item is! Map) continue;
        final sNum = scenes.length + 1;
        final st = (sNum - 1) * avgDur;
        final en = st + avgDur;
        final m = Map<String, dynamic>.from(item);
        final promptTxt = '${m['imagePrompt'] ?? ''}'.trim();
        final narTxt = '${m['narrationLine'] ?? ''}'.trim();
        final visTxt = '${m['visualPlan'] ?? ''}'.trim();
        if (promptTxt.isEmpty && narTxt.isEmpty) continue;
        scenes.add(DocumentaryScene(
          sceneNumber: sNum,
          timestamp: '${_fmtSec(st)} - ${_fmtSec(en)}',
          startSec: st,
          endSec: en,
          narrationLine: narTxt,
          visualPlan: visTxt.isNotEmpty ? visTxt : 'Cinematic documentary frame #$sNum',
          imagePrompt: promptTxt.isNotEmpty
              ? promptTxt
              : 'Cinematic documentary wide establishing shot illustrating ${project.topic}, dramatic natural lighting',
          motionPreset: m['motionPreset'] != null
              ? DocumentaryMotionPresetMeta.fromId('${m['motionPreset']}')
              : DocumentaryMotionPresetMeta.autoForIndex(sNum - 1),
          seed: project.baseSeed + sNum,
        ));
      }
    }

    // Deterministic offline scene splitter if LLM unavailable or returned fewer than requested
    if (bibleBullets.isEmpty) {
      bibleBullets = _defaultContinuityBible(project.topic);
    }
    if (scenes.length < count) {
      final fallback = _splitScriptIntoFallbackScenes(
        script: cleanScript,
        topic: project.topic,
        count: count,
        avgDurSec: avgDur,
        baseSeed: project.baseSeed,
      );
      if (scenes.isEmpty) {
        scenes.addAll(fallback);
      } else {
        for (int i = scenes.length; i < count; i++) {
          scenes.add(fallback[i]);
        }
      }
    }

    // Ensure consecutive scenes never repeat the exact same motion preset
    for (int i = 1; i < scenes.length; i++) {
      if (scenes[i].motionPreset == scenes[i - 1].motionPreset) {
        scenes[i].motionPreset = DocumentaryMotionPresetMeta.autoForIndex(i);
      }
    }

    onProgress?.call(
      'Continuity Bible (${bibleBullets.length} rules) & ${scenes.length} scenes ready!',
      1.0,
    );
    return (
      continuityBible: ContinuityBible(bullets: bibleBullets.take(6).toList()),
      scenes: scenes,
      backend: llm.backend,
    );
  }

  /// Combines scene prompt + Continuity Bible descriptors + Locked Visual Style verbatim.
  static String buildFullVisualPrompt({
    required DocumentaryScene scene,
    required ContinuityBible continuityBible,
    required String lockedVisualStyle,
  }) {
    final parts = <String>[
      scene.imagePrompt.trim(),
      if (continuityBible.bullets.isNotEmpty)
        'Continuity: ${continuityBible.toPromptDescriptor()}',
      lockedVisualStyle.trim().isNotEmpty
          ? lockedVisualStyle.trim()
          : DocumentaryProject.defaultLockedVisualStyle,
    ];
    return parts.where((e) => e.isNotEmpty).join('. ');
  }

  static List<String> _defaultContinuityBible(String topic) => [
        'Setting & Era: Historically authentic environments centered on $topic with worn stone, timber, and natural architecture',
        'Subjects & Attire: Expressive realistic human figures wearing period-accurate woven garments, natural skin texture, and authentic grooming',
        'Props & Details: Handcrafted archival documents, brass instruments, lanterns, and tangible era-accurate props',
        'Color Palette: Deep cinematic teal shadows, warm golden-amber key light, muted earth tones, and rich filmic contrast',
        'Lighting & Atmosphere: Motivated window light, subtle volumetric dust motes, shallow depth of field, zero modern clutter',
      ];

  static List<DocumentaryScene> _splitScriptIntoFallbackScenes({
    required String script,
    required String topic,
    required int count,
    required double avgDurSec,
    required int baseSeed,
  }) {
    final words = script.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final chunkSize = math.max(1, (words.length / math.max(1, count)).ceil());
    const shotAngles = [
      'Sweeping wide establishing shot',
      'Intimate medium close-up',
      'Dramatic low-angle architectural shot',
      'Over-the-shoulder documentary perspective',
      'Macro detail shot of authentic period props',
      'Atmospheric backlit silhouette shot',
    ];

    final out = <DocumentaryScene>[];
    for (int i = 0; i < count; i++) {
      final sIdx = i * chunkSize;
      final eIdx = math.min(words.length, sIdx + chunkSize);
      final chunk = sIdx < words.length
          ? words.sublist(sIdx, eIdx).join(' ')
          : 'Visual continuation illustrating $topic.';
      final st = i * avgDurSec;
      final en = st + avgDurSec;
      final angle = shotAngles[i % shotAngles.length];
      out.add(DocumentaryScene(
        sceneNumber: i + 1,
        timestamp: '${_fmtSec(st)} - ${_fmtSec(en)}',
        startSec: st,
        endSec: en,
        narrationLine: chunk,
        visualPlan: '$angle focusing on scene ${i + 1} of $topic',
        imagePrompt:
            '$angle depicting $topic, dramatic natural lighting, evocative storytelling composition illustrating: ${chunk.length > 110 ? chunk.substring(0, 110) : chunk}',
        motionPreset: DocumentaryMotionPresetMeta.autoForIndex(i),
        seed: baseSeed + i + 1,
      ));
    }
    return out;
  }

  static String _fmtSec(double sec) {
    final s = math.max<double>(0.0, sec).round();
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final rem = (s % 60).toString().padLeft(2, '0');
    return '$m:$rem';
  }
}
