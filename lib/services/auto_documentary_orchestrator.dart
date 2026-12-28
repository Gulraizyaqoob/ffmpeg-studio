import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/documentary_project.dart';
import '../models/editor_models.dart';
import 'ai_tools_service.dart';
import 'auto_doc_workspace.dart';
import 'documentary_studio_service.dart';
import 'ffmpeg_service.dart';
import 'multi_source_stock_router.dart';

class AutoDocumentaryScene {
  final int sceneNumber;
  final double startSec;
  final double endSec;
  final String narration;
  final String keywords;
  final AutoDocMediaAsset media;

  const AutoDocumentaryScene({
    required this.sceneNumber,
    required this.startSec,
    required this.endSec,
    required this.narration,
    required this.keywords,
    required this.media,
  });
}

class AutoDocumentaryResult {
  final AutoDocWorkspace workspace;
  final String voiceoverPath;
  final String rewrittenScriptPath;
  final List<CaptionItem> captions;
  final List<AutoDocumentaryScene> scenes;
  final double durationSec;

  const AutoDocumentaryResult({
    required this.workspace,
    required this.voiceoverPath,
    required this.rewrittenScriptPath,
    required this.captions,
    required this.scenes,
    required this.durationSec,
  });
}

class AutoDocumentaryOrchestrator {
  final String whisperModel;

  /// Target spoken narration rate (~150 words/minute keeps runtime matched
  /// to the source video without shrinking or padding).
  final int targetWordsPerMinute;

  /// Hard lower bound for retained script length (0.85 = at least 85% of the
  /// source word count, so an 8-minute video stays ~7-8 minutes and is never
  /// summarized down to 2-3 minutes).
  final double minLengthRetentionRatio;

  final void Function(String message, double progress)? onProgress;

  const AutoDocumentaryOrchestrator({
    required this.whisperModel,
    this.targetWordsPerMinute = 150,
    this.minLengthRetentionRatio = 0.85,
    this.onProgress,
  });

  Future<AutoDocumentaryResult> generate(String rawUrl) async {
    final url = rawUrl.trim();
    final uri = Uri.tryParse(url);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      throw ArgumentError('Enter a valid http or https video URL.');
    }

    final workspace = await AutoDocWorkspace.create();
    _report('Downloading English captions only...', 0.03);
    final transcript = await _extractTranscript(url, workspace);
    final sourceWords = _wordCount(transcript);
    final chunks = _splitIntoWordChunks(transcript, minWords: 350, maxWords: 400);

    _report('Rewriting ${chunks.length} full-length script chunks...', 0.16);
    final rewrittenChunks = <String>[];
    for (int i = 0; i < chunks.length; i++) {
      final continuity = rewrittenChunks.isEmpty
          ? ''
          : _lastSentences(rewrittenChunks.last, 2);
      final chunkBaseProgress = 0.16 + (i / chunks.length) * 0.22;
      final chunkSpanProgress = (1 / chunks.length) * 0.22;
      final rewritten = await _rewriteChunk(
        chunks[i],
        previousContext: continuity,
        chunkIndex: i + 1,
        totalChunks: chunks.length,
        totalSourceWords: sourceWords,
        progressStart: chunkBaseProgress,
        progressSpan: chunkSpanProgress,
      );
      rewrittenChunks.add(rewritten);
      _report(
        'Rewrote script chunk ${i + 1}/${chunks.length}.',
        0.16 + ((i + 1) / chunks.length) * 0.22,
      );
    }
    final rewrittenScript = rewrittenChunks.join('\n\n').trim();
    final rewrittenWords = _wordCount(rewrittenScript);
    final minTotalWords = (sourceWords * minLengthRetentionRatio).floor();
    if (rewrittenWords < minTotalWords) {
      throw StateError(
        'The rewritten script is too short ($rewrittenWords words from $sourceWords source words; minimum required is $minTotalWords words to preserve full video duration). No summary was substituted.',
      );
    }
    final scriptFile = File(p.join(workspace.scriptsPath, 'rewritten_script.txt'));
    await scriptFile.writeAsString(rewrittenScript, encoding: utf8, flush: true);

    _report('Generating voiceover chunks...', 0.40);
    final chunkPaths = <String>[];
    for (int i = 0; i < rewrittenChunks.length; i++) {
      final generatedPath = await AiToolsService.generateEdgeVoiceover(
        text: rewrittenChunks[i],
        voiceId: 'en-US-AndrewNeural',
        outputDir: workspace.voiceoverPath,
        onProgress: (message, progress) => _report(
          'Chunk ${i + 1}/${rewrittenChunks.length}: $message',
          0.40 +
              ((i + (progress.clamp(0.0, 1.0))) / rewrittenChunks.length) * 0.22,
        ),
      );
      final chunkPath = p.join(
        workspace.voiceoverPath,
        'tts_chunk_${(i + 1).toString().padLeft(3, '0')}.mp3',
      );
      final generated = File(generatedPath);
      if (!await generated.exists() || await generated.length() < 100) {
        throw FileSystemException('TTS returned an invalid audio chunk.', generatedPath);
      }
      if (p.equals(generated.path, chunkPath)) {
        chunkPaths.add(chunkPath);
      } else {
        if (await File(chunkPath).exists()) await File(chunkPath).delete();
        await generated.rename(chunkPath);
        chunkPaths.add(chunkPath);
      }
    }

    final voiceoverPath =
        p.join(workspace.voiceoverPath, 'final_voiceover.wav');
    await _mergeVoiceoverChunks(chunkPaths, voiceoverPath);

    _report('Transcribing the new voiceover for exact caption timing...', 0.65);
    final voiceoverSrt = await AiToolsService.generateAutoCaptions(
      voiceoverPath,
      language: 'en',
      modelSize: whisperModel,
      maxWordsPerCaption: 4,
      onProgress: (message, progress) => _report(
        message,
        0.65 + progress.clamp(0.0, 1.0) * 0.14,
      ),
    );
    final captions = await AiToolsService.loadCaptionsFromSrt(voiceoverSrt);
    if (captions.isEmpty) {
      throw StateError('Whisper did not return usable voiceover timestamps.');
    }
    final savedSrt = File(
      p.join(workspace.scriptsPath, 'voiceover_captions.srt'),
    );
    await savedSrt.writeAsString(
      await File(voiceoverSrt).readAsString(encoding: utf8),
      encoding: utf8,
      flush: true,
    );

    _report('Extracting scene keywords...', 0.80);
    final duration = await _probeDuration(voiceoverPath, captions);
    final drafts = _buildSceneDrafts(captions, duration);
    await _extractSceneKeywords(drafts);

    _report('Matching stock media across active providers...', 0.85);
    final router = MultiSourceStockRouter(workspace: workspace);
    final scenes = <AutoDocumentaryScene>[];
    for (int i = 0; i < drafts.length; i++) {
      final draft = drafts[i];
      final media = await router.findSceneMedia(
        sceneNumber: i + 1,
        keywords: draft.keywords,
        durationSec: draft.endSec - draft.startSec,
      );
      if (media == null) {
        throw StateError(
          'No suitable video or landscape stock image was found for scene ${i + 1} (“${draft.keywords}”).',
        );
      }
      scenes.add(AutoDocumentaryScene(
        sceneNumber: i + 1,
        startSec: draft.startSec,
        endSec: draft.endSec,
        narration: draft.narration,
        keywords: draft.keywords,
        media: media,
      ));
      _report(
        'Matched scene ${i + 1}/${drafts.length} from ${media.provider}.',
        0.85 + ((i + 1) / drafts.length) * 0.14,
      );
    }

    _report('Auto Documentary media and captions are ready.', 1.0);
    return AutoDocumentaryResult(
      workspace: workspace,
      voiceoverPath: voiceoverPath,
      rewrittenScriptPath: scriptFile.path,
      captions: captions,
      scenes: scenes,
      durationSec: duration,
    );
  }

  Future<String> _extractTranscript(
    String url,
    AutoDocWorkspace workspace,
  ) async {
    final subtitleTemplate =
        p.join(workspace.scriptsPath, 'raw_captions.%(ext)s');
    final subtitleRun = await _runProcess(AiToolsService.ytDlpPath, [
      '--skip-download',
      '--write-auto-subs',
      '--write-subs',
      '--sub-langs',
      'en,en-US,en-GB',
      '--sub-format',
      'srt/best',
      '--convert-subs',
      'srt',
      '--no-playlist',
      '--no-warnings',
      '--output',
      subtitleTemplate,
      url,
    ]);
    final availableSrt = await _findSrt(workspace.scriptsPath);
    if (availableSrt != null) {
      final rawSrt = File(p.join(workspace.scriptsPath, 'raw_captions.srt'));
      if (!p.equals(availableSrt.path, rawSrt.path)) {
        await availableSrt.copy(rawSrt.path);
      }
      final text = _cleanSubtitleSrt(await rawSrt.readAsString(encoding: utf8));
      if (text.isNotEmpty) return text;
    }
    if (subtitleRun.exitCode != 0) {
      _report(
        'No English subtitles were available; downloading audio only for Whisper...',
        0.08,
      );
    } else {
      _report('No usable English subtitles found; using Whisper on audio...', 0.08);
    }

    final audioTemplate =
        p.join(workspace.voiceoverPath, 'source_audio.%(ext)s');
    final audioRun = await _runProcess(AiToolsService.ytDlpPath, [
      '--no-playlist',
      '--format',
      'bestaudio/best',
      '--extract-audio',
      '--audio-format',
      'wav',
      '--output',
      audioTemplate,
      url,
    ]);
    final audio = await _findFirstFile(
      workspace.voiceoverPath,
      (file) => p.basename(file.path).startsWith('source_audio.'),
    );
    if (audio == null) {
      throw ProcessException(
        AiToolsService.ytDlpPath,
        const ['--extract-audio'],
        'Could not download audio for Whisper. ${audioRun.stderr}',
        audioRun.exitCode,
      );
    }
    final whisperSrt = await AiToolsService.generateAutoCaptions(
      audio.path,
      language: 'en',
      modelSize: whisperModel,
      maxWordsPerCaption: 8,
      onProgress: (message, progress) =>
          _report(message, 0.08 + progress.clamp(0.0, 1.0) * 0.08),
    );
    final rawSrt = File(p.join(workspace.scriptsPath, 'raw_captions.srt'));
    await File(whisperSrt).copy(rawSrt.path);
    final text = _cleanSubtitleSrt(await rawSrt.readAsString(encoding: utf8));
    if (text.isEmpty) {
      throw StateError('Whisper returned no usable transcript from the source audio.');
    }
    return text;
  }

  String _cleanSubtitleSrt(String raw) {
    final blocks =
        raw.replaceAll('\r\n', '\n').trim().split(RegExp(r'\n\s*\n'));
    final output = <String>[];
    final rollingWords = <String>[];
    String previousCue = '';
    for (final block in blocks) {
      final lines = block
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();
      final timeIndex =
          lines.indexWhere((line) => line.contains('-->'));
      if (timeIndex == -1 || timeIndex + 1 >= lines.length) continue;
      final cue = lines
          .skip(timeIndex + 1)
          .join(' ')
          .replaceAll(RegExp(r'<[^>]+>'), ' ')
          .replaceAll(RegExp(r'\{\\an\d+\}'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (cue.isEmpty || cue.toLowerCase() == previousCue.toLowerCase()) {
        continue;
      }
      previousCue = cue;
      final words = cue.split(RegExp(r'\s+'));
      int overlap = 0;
      final maxOverlap = words.length < rollingWords.length
          ? words.length
          : rollingWords.length;
      for (int size = maxOverlap; size >= 3; size--) {
        final tail = rollingWords.skip(rollingWords.length - size);
        final prefix = words.take(size);
        if (tail.map(_normalizeToken).join(' ') ==
            prefix.map(_normalizeToken).join(' ')) {
          overlap = size;
          break;
        }
      }
      final remaining = words.skip(overlap).toList();
      if (remaining.isEmpty) continue;
      output.add(remaining.join(' '));
      rollingWords.addAll(remaining);
      if (rollingWords.length > 24) {
        rollingWords.removeRange(0, rollingWords.length - 24);
      }
    }
    return output.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  String _normalizeToken(String raw) => raw
      .toLowerCase()
      .replaceAll(RegExp(r'^[^\w]+|[^\w]+$'), '');

  List<String> _splitIntoWordChunks(
    String transcript, {
    required int minWords,
    required int maxWords,
  }) {
    final allWords = transcript
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    final chunkCount = (allWords.length / maxWords).ceil();
    if (chunkCount > 1 && allWords.length >= chunkCount * minWords) {
      final baseSize = allWords.length ~/ chunkCount;
      final extraWords = allWords.length % chunkCount;
      final balanced = <String>[];
      int offset = 0;
      for (int i = 0; i < chunkCount; i++) {
        final size = baseSize + (i < extraWords ? 1 : 0);
        balanced.add(allWords.skip(offset).take(size).join(' '));
        offset += size;
      }
      return balanced;
    }

    final sentences = transcript
        .split(RegExp(r'(?<=[.!?])\s+'))
        .map((sentence) => sentence.trim())
        .where((sentence) => sentence.isNotEmpty)
        .toList();
    final chunks = <String>[];
    final buffer = <String>[];
    int currentWords = 0;
    void flush() {
      if (buffer.isNotEmpty) {
        chunks.add(buffer.join(' ').trim());
        buffer.clear();
        currentWords = 0;
      }
    }

    for (final sentence in sentences) {
      final words = sentence.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
      final wordList = words.toList();
      if (wordList.length > maxWords) {
        for (int offset = 0; offset < wordList.length; offset += maxWords) {
          final part = wordList.skip(offset).take(maxWords).toList();
          if (currentWords + part.length > maxWords) flush();
          buffer.addAll(part);
          currentWords += part.length;
          if (currentWords >= maxWords) flush();
        }
        continue;
      }
      if (currentWords >= minWords && currentWords + wordList.length > maxWords) {
        flush();
      }
      if (currentWords + wordList.length > maxWords) flush();
      buffer.addAll(wordList);
      currentWords += wordList.length;
    }
    flush();
    return chunks;
  }

  Future<String> _rewriteChunk(
    String input, {
    required String previousContext,
    required int chunkIndex,
    required int totalChunks,
    required int totalSourceWords,
    required double progressStart,
    required double progressSpan,
  }) async {
    final inputWords = _wordCount(input);
    final wpm = targetWordsPerMinute.clamp(100, 220);
    final totalEstMinutes = (totalSourceWords / wpm).toStringAsFixed(1);
    final chunkEstSeconds = ((inputWords / wpm) * 60).round();

    final idealMinWords = (inputWords * 0.95).round();
    final idealMaxWords = (inputWords * 1.12).round();
    final minAcceptableWords =
        (inputWords * minLengthRetentionRatio).floor().clamp(1, inputWords);
    final maxAcceptableWords =
        mathMax((inputWords * 1.25).ceil(), inputWords + 15);

    final prior = previousContext.isEmpty
        ? 'This is the opening chunk of the documentary.'
        : 'For seamless continuity, the previous chunk ended with: "$previousContext"';

    final String pacingGuidance;
    if (chunkIndex == 1 && totalChunks == 1) {
      pacingGuidance =
          'Open with an irresistible, high-curiosity hook drawn straight from the opening facts, build momentum through every detail, and land a resonant, memorable closing thought.';
    } else if (chunkIndex == 1) {
      pacingGuidance =
          'Open immediately with a gripping, curiosity-driven hook grounded in the source facts so viewers lock in within the first seconds, and end with natural forward momentum that pulls them into the next section.';
    } else if (chunkIndex == totalChunks) {
      pacingGuidance =
          'Flow seamlessly from the previous chunk, keep the narrative tension and clarity high through every final point, and close with a strong, satisfying takeaway grounded in the source material.';
    } else {
      pacingGuidance =
          'Continue seamlessly from the previous chunk with zero abrupt reset. Maintain curiosity and narrative momentum with smooth bridges between ideas so viewers stay hooked and want to see what comes next.';
    }

    final basePrompt = '''
TASK: Perform a FULL-LENGTH, 1-to-1 rewrite of the English transcript passage below into original, copyright-safe, HIGHLY ENGAGING documentary narration that keeps viewers glued to the screen.

STRICT ANTI-SUMMARIZATION & DURATION RULES:
1. DO NOT SUMMARIZE, CONDENSE, OR SHORTEN. Never compress multiple sentences or explanations into a brief overview.
2. PRESERVE FULL VIDEO LENGTH (~$wpm WORDS PER MINUTE): The full source video is roughly $totalEstMinutes minutes ($totalSourceWords words at ~$wpm words/minute). If the original video is 8 minutes, the rewritten narration must stay roughly 7 to 8 minutes — NEVER cut it down to 2 or 3 minutes.
3. EXACT CHUNK LENGTH TARGET: This chunk has $inputWords source words (~$chunkEstSeconds seconds at ~$wpm words/minute). Write between $idealMinWords and $idealMaxWords words (strictly no fewer than $minAcceptableWords words and no more than $maxAcceptableWords words).
4. REWRITE EVERY BEAT IN FULL DETAIL: Keep every factual point, story beat, explanation, example, and chronological step in the same order and depth. Do not invent unsupported facts or drop real details.

HIGH-RETENTION STORYTELLING & ENGAGEMENT RULES:
5. WRITE FOR VIEWER RETENTION: Turn flat or dry phrasing into captivating, cinematic documentary storytelling that feels impossible to click away from. $pacingGuidance
6. SPEAK FOR THE EAR: Use vivid active verbs, natural conversational authority, and crisp phrasing built for voiceover delivery. Vary sentence length — pair punchy short lines for emphasis with smooth, immersive explanations so the pacing stays alive and never feels monotone.
7. CREATE NATURAL MOMENTUM: Use subtle tension, clear cause-and-effect framing, and occasional natural rhetorical questions or direct viewer cues ("Picture this...", "Here is where things took a turn...") where they fit the source facts naturally.
8. ZERO GENERIC AI CLICHES: Never use cheesy filler like "In today's video", "Let's dive in", "delve into", "buckle up", "tapestry", or "game-changer". Keep every line sharp, authentic, and grounded.
9. CLEAN NARRATION OUTPUT ONLY: Return only the spoken narration paragraphs — no titles, no headings, no bullet points, no stage directions, no timestamps, and no commentary.

$prior
Chunk $chunkIndex of $totalChunks.

SOURCE PASSAGE ($inputWords words):
$input''';

    String? last;
    int lastWords = 0;

    for (int attempt = 0; attempt < 3; attempt++) {
      final String prompt;
      if (attempt == 0) {
        prompt = basePrompt;
      } else if (lastWords < minAcceptableWords) {
        prompt = '''
$basePrompt

CORRECTION REQUIRED (ATTEMPT ${attempt + 1}):
Your previous rewrite was ONLY $lastWords words — that is too short and reads like a summary.
Do NOT summarize or skip any sentences. Rewrite EVERY sentence and detail from the SOURCE PASSAGE in full, highly engaging documentary narration so the output is between $idealMinWords and $idealMaxWords words (and strictly at least $minAcceptableWords words) to keep the full ~$wpm words/minute video duration intact.''';
      } else {
        prompt = '''
$basePrompt

CORRECTION REQUIRED (ATTEMPT ${attempt + 1}):
Your previous rewrite was $lastWords words, which is slightly too long.
Keep every single detail and the high-retention storytelling energy, but tighten the phrasing slightly so it lands cleanly between $idealMinWords and $idealMaxWords words (maximum $maxAcceptableWords words).''';
      }

      final response = await DocumentaryStudioService.generateText(
        systemPrompt:
            'You are an elite, high-retention YouTube documentary scriptwriter and strict full-length rewriter. You have two non-negotiable rules: (1) NEVER summarize or shorten — preserve the full spoken runtime (~$wpm words per minute) and match the source word count closely by rewriting every sentence, detail, and beat in original wording; (2) make the narration gripping, vivid, rhythmic, and deeply engaging so viewers keep watching from start to finish without inventing fake facts. Output spoken narration prose only.',
        userPrompt: prompt,
        maxTokens: (inputWords * 4).clamp(1600, 3200).toInt(),
        onProgress: (message, progress) => _report(
          'Rewriting chunk $chunkIndex/$totalChunks: $message',
          progressStart + (progress.clamp(0.0, 1.0) * progressSpan * 0.9),
        ),
      );

      last = response.text.trim();
      lastWords = _wordCount(last);
      if (lastWords >= minAcceptableWords && lastWords <= maxAcceptableWords) {
        return last;
      }
    }

    throw StateError(
      'LLM rewrite for chunk $chunkIndex did not preserve full video length ($lastWords words from $inputWords source words; expected $minAcceptableWords-$maxAcceptableWords words).',
    );
  }

  int _wordCount(String text) =>
      text.trim().split(RegExp(r'\s+')).where((word) => word.isNotEmpty).length;

  String _lastSentences(String text, int count) {
    final sentences = text
        .split(RegExp(r'(?<=[.!?])\s+'))
        .where((sentence) => sentence.trim().isNotEmpty)
        .toList();
    return sentences.skip(sentences.length - count < 0 ? 0 : sentences.length - count).join(' ');
  }

  Future<void> _mergeVoiceoverChunks(
    List<String> chunks,
    String outputPath,
  ) async {
    if (chunks.isEmpty) throw StateError('No TTS chunks were generated.');
    final concatList = File(
      p.join(p.dirname(outputPath), 'tts_concat.txt'),
    );
    final contents = chunks
        .map((path) =>
            "file '${p.absolute(path).replaceAll('\\', '/').replaceAll("'", r"'\''")}'")
        .join('\n');
    await concatList.writeAsString(contents, encoding: utf8, flush: true);
    await _runProcess(FFmpegService.ffmpegPath, [
      '-y',
      '-f',
      'concat',
      '-safe',
      '0',
      '-i',
      concatList.path,
      '-ar',
      '48000',
      '-ac',
      '2',
      '-c:a',
      'pcm_s16le',
      outputPath,
    ]);
    final output = File(outputPath);
    if (!await output.exists() || await output.length() < 1000) {
      throw FileSystemException('Could not merge TTS chunks into WAV.', outputPath);
    }
  }

  List<_SceneDraft> _buildSceneDrafts(
    List<CaptionItem> captions,
    double duration,
  ) {
    final end = duration > 0.5
        ? duration
        : captions.map((caption) => caption.endSec).fold<double>(0, (a, b) => a > b ? a : b);
    if (end <= 0.5) throw StateError('Voiceover duration could not be determined.');
    final sceneCount = (end / 5.5).round().clamp(1, 400);
    final sceneDuration = end / sceneCount;
    final scenes = <_SceneDraft>[];
    for (int i = 0; i < sceneCount; i++) {
      final start = i * sceneDuration;
      final finish = i == sceneCount - 1 ? end : (start + sceneDuration);
      final text = captions
          .where((caption) =>
              caption.endSec > start && caption.startSec < finish)
          .map((caption) => caption.text.trim())
          .where((text) => text.isNotEmpty)
          .join(' ');
      scenes.add(_SceneDraft(
        startSec: start,
        endSec: finish,
        narration: text,
      ));
    }
    return scenes;
  }

  Future<void> _extractSceneKeywords(List<_SceneDraft> scenes) async {
    const batchSize = 10;
    for (int offset = 0; offset < scenes.length; offset += batchSize) {
      final batch = scenes.skip(offset).take(batchSize).toList();
      try {
        await _assignSceneKeywords(batch, offset);
      } on FormatException {
        final retryBatchSize = (batch.length / 2).ceil();
        for (int retryOffset = 0;
            retryOffset < batch.length;
            retryOffset += retryBatchSize) {
          final retryBatch = batch.skip(retryOffset).take(retryBatchSize).toList();
          try {
            await _assignSceneKeywords(retryBatch, offset + retryOffset);
          } on FormatException {
            for (final scene in retryBatch) {
              scene.keywords = _fallbackSceneKeywords(scene.narration);
            }
          }
        }
      }
    }
  }

  Future<void> _assignSceneKeywords(
    List<_SceneDraft> batch,
    int offset,
  ) async {
    final prompt = StringBuffer()
      ..writeln('For each documentary scene, return exactly 2 or 3 concise, concrete English stock-photo/video search keywords.')
      ..writeln('Prefer objects, locations, people, and actions; never include abstract mood, camera directions, or the word "documentary".')
      ..writeln('Return only JSON: {"scenes":[{"scene":1,"keywords":["keyword one","keyword two"]}]}')
      ..writeln('Scene narration:');
    for (int i = 0; i < batch.length; i++) {
      prompt.writeln(
        '${offset + i + 1}: ${batch[i].narration.isEmpty ? 'Narration scene' : batch[i].narration}',
      );
    }
    final response = await DocumentaryStudioService.generateText(
      systemPrompt:
          'You are a visual researcher. Generate useful, concise English search phrases for real landscape stock footage and photographs.',
      userPrompt: prompt.toString(),
      maxTokens: mathMax(500, batch.length * 90),
      onProgress: (message, _) =>
          _report('Building scene search terms: $message', 0.81),
    );
    final decoded = _decodeLlmJson(response.text);
    if (decoded is! Map) {
      throw const FormatException('The LLM did not return a JSON object.');
    }
    final rawScenes = decoded['scenes'];
    if (rawScenes is! List || rawScenes.length != batch.length) {
      throw FormatException(
        'The LLM returned invalid keywords for scenes ${offset + 1}-${offset + batch.length}.',
      );
    }
    final keywordsByScene = <String>[];
    for (int i = 0; i < rawScenes.length; i++) {
      final entry = rawScenes[i];
      if (entry is! Map || entry['keywords'] is! List) {
        throw const FormatException('Scene keyword output was malformed.');
      }
      final keywords = (entry['keywords'] as List)
          .map((value) => '$value'.trim())
          .where((value) => value.isNotEmpty)
          .take(3)
          .toList();
      if (keywords.length < 2) {
        throw FormatException(
          'The LLM returned fewer than two keywords for scene ${offset + i + 1}.',
        );
      }
      keywordsByScene.add(keywords.join(' '));
    }
    for (int i = 0; i < batch.length; i++) {
      batch[i].keywords = keywordsByScene[i];
    }
  }

  String _fallbackSceneKeywords(String narration) {
    const stopWords = {
      'about', 'after', 'again', 'also', 'among', 'because', 'been', 'before',
      'being', 'between', 'could', 'does', 'during', 'each', 'from', 'have',
      'into', 'just', 'more', 'most', 'much', 'over', 'same', 'some', 'such',
      'than', 'that', 'their', 'them', 'then', 'there', 'these', 'they',
      'this', 'those', 'through', 'under', 'very', 'were', 'what', 'when',
      'where', 'which', 'while', 'with', 'would', 'your', 'and', 'are',
      'but', 'for', 'not', 'the', 'you', 'was', 'will', 'its', 'has', 'had',
      'his', 'her', 'our', 'out', 'all', 'any', 'can', 'did', 'how', 'one',
      'she', 'who', 'why', 'him', 'too', 'use', 'way',
    };
    final counts = <String, int>{};
    final firstSeen = <String, int>{};
    final words = narration.toLowerCase().split(RegExp(r'[^a-z0-9]+'));
    for (final word in words) {
      if (word.length < 3 || stopWords.contains(word)) continue;
      firstSeen.putIfAbsent(word, () => firstSeen.length);
      counts.update(word, (count) => count + 1, ifAbsent: () => 1);
    }
    final ranked = counts.keys.toList()
      ..sort((a, b) {
        final frequencyOrder = counts[b]!.compareTo(counts[a]!);
        return frequencyOrder != 0
            ? frequencyOrder
            : firstSeen[a]!.compareTo(firstSeen[b]!);
      });
    final keywords = ranked.take(3).toList();
    if (keywords.length < 2) {
      for (final fallback in ['visual', 'scene']) {
        if (!keywords.contains(fallback)) keywords.add(fallback);
        if (keywords.length == 2) break;
      }
    }
    return keywords.join(' ');
  }

  Object? _decodeLlmJson(String raw) {
    final clean = raw
        .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
        .replaceFirst(RegExp(r'\s*```$'), '')
        .trim();
    final block = _extractJsonBlock(clean);
    try {
      return jsonDecode(block);
    } on FormatException {
      final sanitized = _sanitizeLlmJson(block);
      if (sanitized == block) rethrow;
      return jsonDecode(sanitized);
    }
  }

  String _extractJsonBlock(String raw) {
    var start = -1;
    for (int i = 0; i < raw.length; i++) {
      if (raw[i] == '{' || raw[i] == '[') {
        start = i;
        break;
      }
    }
    if (start == -1) {
      throw const FormatException('The LLM did not return a JSON block.');
    }

    final stack = <String>[];
    var inString = false;
    var escaped = false;
    for (int i = start; i < raw.length; i++) {
      final char = raw[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (char == r'\') {
          escaped = true;
        } else if (char == '"') {
          inString = false;
        }
        continue;
      }
      if (char == '"') {
        inString = true;
      } else if (char == '{' || char == '[') {
        stack.add(char);
      } else if (char == '}' || char == ']') {
        if (stack.isEmpty ||
            (char == '}' && stack.last != '{') ||
            (char == ']' && stack.last != '[')) {
          throw const FormatException('The LLM returned mismatched JSON brackets.');
        }
        stack.removeLast();
        if (stack.isEmpty) return raw.substring(start, i + 1);
      }
    }
    throw const FormatException('The LLM returned an incomplete JSON block.');
  }

  String _sanitizeLlmJson(String json) {
    final output = StringBuffer();
    var inString = false;
    var escaped = false;
    var afterClosingQuote = false;
    for (int i = 0; i < json.length; i++) {
      final char = json[i];
      if (inString) {
        output.write(char);
        if (escaped) {
          escaped = false;
        } else if (char == r'\') {
          escaped = true;
        } else if (char == '"') {
          inString = false;
          afterClosingQuote = true;
        }
        continue;
      }

      if (afterClosingQuote) {
        if (RegExp(r'\s').hasMatch(char)) {
          output.write(char);
          continue;
        }
        if (char == ']' || char == '}' || char == ',' || char == ':') {
          afterClosingQuote = false;
        } else {
          final garbageEnd = _strayGarbageDelimiter(json, i);
          if (garbageEnd != -1) {
            i = garbageEnd - 1;
            afterClosingQuote = false;
            continue;
          }
          afterClosingQuote = false;
        }
      }

      if (char == '"') {
        inString = true;
        output.write(char);
        continue;
      }
      if (char == ',') {
        var next = i + 1;
        while (next < json.length && RegExp(r'\s').hasMatch(json[next])) {
          next++;
        }
        if (next < json.length &&
            (json[next] == ']' || json[next] == '}')) {
          continue;
        }
      }
      output.write(char);
    }
    return output.toString();
  }

  int _strayGarbageDelimiter(String json, int start) {
    for (int i = start; i < json.length; i++) {
      final char = json[i];
      if (char == ',' || char == ']' || char == '}') return i;
      if (char == '"' || char == ':' || char == '[' || char == '{') return -1;
    }
    return -1;
  }

  Future<double> _probeDuration(
    String path,
    List<CaptionItem> captions,
  ) async {
    final result = await Process.run(FFmpegService.ffmpegPath, ['-i', path]);
    final match = RegExp(r'Duration:\s*(\d+):(\d+):(\d+(?:\.\d+)?)')
        .firstMatch(result.stderr.toString());
    if (match != null) {
      return (int.parse(match.group(1)!) * 3600) +
          (int.parse(match.group(2)!) * 60) +
          double.parse(match.group(3)!);
    }
    return captions
        .map((caption) => caption.endSec)
        .fold<double>(0, (a, b) => a > b ? a : b);
  }

  Future<File?> _findSrt(String directory) => _findFirstFile(
        directory,
        (file) => p.extension(file.path).toLowerCase() == '.srt',
      );

  Future<File?> _findFirstFile(
    String directory,
    bool Function(FileSystemEntity file) test,
  ) async {
    final dir = Directory(directory);
    if (!await dir.exists()) return null;
    final files = await dir
        .list(followLinks: false)
        .where((entity) => entity is File && test(entity))
        .cast<File>()
        .toList();
    if (files.isEmpty) return null;
    files.sort((a, b) => a.path.compareTo(b.path));
    return files.first;
  }

  Future<({int exitCode, String stdout, String stderr})> _runProcess(
    String executable,
    List<String> args,
  ) async {
    final process = await Process.start(executable, args);
    final stdoutFuture = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final stderrFuture = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final exitCode = await process.exitCode;
    final stdout = await stdoutFuture;
    final stderr = await stderrFuture;
    if (exitCode != 0) {
      final details = stderr.trim().isEmpty ? stdout.trim() : stderr.trim();
      if (executable == FFmpegService.ffmpegPath) {
        throw ProcessException(executable, args, details, exitCode);
      }
    }
    return (exitCode: exitCode, stdout: stdout, stderr: stderr);
  }

  void _report(String message, double progress) {
    onProgress?.call(message, progress.clamp(0.0, 1.0).toDouble());
  }
}

class _SceneDraft {
  final double startSec;
  final double endSec;
  final String narration;
  String keywords;

  _SceneDraft({
    required this.startSec,
    required this.endSec,
    required this.narration,
    this.keywords = '',
  });
}

int mathMax(int a, int b) => a > b ? a : b;
