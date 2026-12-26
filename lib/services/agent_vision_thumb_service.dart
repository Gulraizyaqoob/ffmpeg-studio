import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path/path.dart' as p;
import 'agent_service.dart';
import 'ai_tools_service.dart';
import 'ffmpeg_service.dart';
import 'hyperframes_service.dart';

class VisionAnalysisResult {
  final String summary;
  final double bestThumbSec;
  final List<({double start, double end})> badRanges;
  final List<({double sec, int score, String desc})> scenes;
  final ({double brightness, double contrast, double saturation, double warmth})?
      colorFix;

  const VisionAnalysisResult({
    required this.summary,
    required this.bestThumbSec,
    required this.badRanges,
    required this.scenes,
    this.colorFix,
  });
}

/// Multimodal Gemini Vision video frame analyzer + Viral YouTube Thumbnail
/// & SEO Chapters/Titles generator.
class AgentVisionThumbService {
  static Future<double> probeVideoDuration(String videoPath) async {
    final info = await Process.run(
      FFmpegService.ffmpegPath,
      ['-i', videoPath],
      stderrEncoding: utf8,
    );
    final m =
        RegExp(r'Duration: (\d+):(\d+):([\d.]+)').firstMatch('${info.stderr}');
    if (m == null) return 10.0;
    return int.parse(m[1]!) * 3600 +
        int.parse(m[2]!) * 60 +
        double.parse(m[3]!);
  }

  /// Extracts up to [sampleCount] lightweight keyframes and sends them to Gemini Vision
  /// so the agent can "see" silent videos, detect blurry/bad shots, pick the best thumbnail
  /// frame, and recommend lighting/color fixes!
  static Future<VisionAnalysisResult> analyzeVideoScenes(
    String videoPath, {
    int sampleCount = 8,
    String lang = 'ur',
    void Function(String msg)? onStatus,
  }) async {
    if (!File(videoPath).existsSync()) {
      throw Exception('Video file not found: $videoPath');
    }
    final dur = await probeVideoDuration(videoPath);
    final count = sampleCount.clamp(3, 10);
    final step = math.max(1.0, dur / count);

    final tempDir = await Directory(
      '${Directory.systemTemp.path}/agent_vision_${DateTime.now().millisecondsSinceEpoch}',
    ).create(recursive: true);

    try {
      final parts = <Map<String, dynamic>>[];
      final sampledTimes = <double>[];

      for (var i = 0; i < count; i++) {
        final t = (i * step + step * 0.35)
            .clamp(0.1, math.max(0.2, dur - 0.3))
            .toDouble();
        sampledTimes.add(t);
        onStatus?.call(
            'Vision AI: sampling frame ${i + 1}/$count (${t.toStringAsFixed(1)}s)...');
        final jpg = File('${tempDir.path}/f_$i.jpg');
        await Process.run(FFmpegService.ffmpegPath, [
          '-y',
          '-ss',
          t.toStringAsFixed(2),
          '-i',
          videoPath,
          '-frames:v',
          '1',
          '-vf',
          'scale=480:-2',
          '-q:v',
          '6',
          jpg.path,
        ]);
        if (jpg.existsSync() && jpg.lengthSync() > 500) {
          parts.add({
            'text':
                'Frame at ${t.toStringAsFixed(1)}s (window ${(i * step).toStringAsFixed(1)}s..${math.min(dur, (i + 1) * step).toStringAsFixed(1)}s):'
          });
          parts.add({
            'inlineData': {
              'mimeType': 'image/jpeg',
              'data': base64Encode(await jpg.readAsBytes()),
            }
          });
        }
      }

      if (parts.isEmpty) {
        throw Exception('Could not extract frames from video for Vision analysis.');
      }

      final summaryLang = lang == 'en'
          ? 'English'
          : 'Urdu script (اردو رسم الخط — NEVER Hindi/Devanagari)';
      parts.add({
        'text': '''
Analyze these video frames visually (total length: ${dur.toStringAsFixed(1)}s).
1. Write a concise visual `summary` in $summaryLang.
2. Score each frame 1-10 (`scenes`: [{sec, score, desc}] in $summaryLang).
3. Identify genuinely unusable `bad_ranges` ([[start,end]]) ONLY for black/blank screens, covered lens, extreme motion blur, or accidental floor/ceiling shots. Leave empty [] if all shots look acceptable.
4. Pick `best_thumb_sec` (timestamp of the sharpest, most expressive or visually striking frame).
5. Suggest subtle `color_fix`: {brightness (-0.15..0.15), contrast (0.9..1.35), saturation (0.85..1.4), warmth (-0.35..0.35)} to make the footage look professional.

Return ONLY a JSON object:
{"summary":"...","best_thumb_sec":4.5,"bad_ranges":[],"scenes":[{"sec":1.5,"score":8,"desc":"..."}],"color_fix":{"brightness":0.02,"contrast":1.12,"saturation":1.18,"warmth":0.08}}'''
      });

      onStatus?.call('Vision AI: analyzing visual scenes & lighting...');
      final raw = await AiToolsService.agentGemini({
        'contents': [
          {'parts': parts}
        ],
        'generationConfig': {
          'responseMimeType': 'application/json',
          'temperature': 0.2,
        },
      });

      final j = AgentJson.decodeMap(raw);
      final bad = <({double start, double end})>[];
      for (final r in ((j['bad_ranges'] as List?) ?? const [])) {
        if (r is List && r.length >= 2) {
          final a = ((r[0] as num?)?.toDouble() ?? 0.0).clamp(0.0, dur).toDouble();
          final b = ((r[1] as num?)?.toDouble() ?? 0.0).clamp(0.0, dur).toDouble();
          if (b - a >= 0.4) bad.add((start: a, end: b));
        }
      }
      final scenes = <({double sec, int score, String desc})>[];
      for (final sc in ((j['scenes'] as List?) ?? const [])) {
        if (sc is Map) {
          scenes.add((
            sec: (sc['sec'] as num?)?.toDouble() ?? 0.0,
            score: (sc['score'] as num?)?.toInt() ?? 7,
            desc: '${sc['desc'] ?? ''}',
          ));
        }
      }
      ({double brightness, double contrast, double saturation, double warmth})?
          cf;
      final cfMap = j['color_fix'];
      if (cfMap is Map) {
        cf = (
          brightness: (((cfMap['brightness'] as num?)?.toDouble() ?? 0.0)
              .clamp(-0.3, 0.3)
              .toDouble()),
          contrast: (((cfMap['contrast'] as num?)?.toDouble() ?? 1.0)
              .clamp(0.7, 1.6)
              .toDouble()),
          saturation: (((cfMap['saturation'] as num?)?.toDouble() ?? 1.0)
              .clamp(0.5, 1.8)
              .toDouble()),
          warmth: (((cfMap['warmth'] as num?)?.toDouble() ?? 0.0)
              .clamp(-0.6, 0.6)
              .toDouble()),
        );
      }

      return VisionAnalysisResult(
        summary: '${j['summary'] ?? ''}',
        bestThumbSec: (((j['best_thumb_sec'] as num?)?.toDouble() ??
                    (sampledTimes.isNotEmpty ? sampledTimes.first : 1.0))
                .clamp(0.0, dur))
            .toDouble(),
        badRanges: bad,
        scenes: scenes,
        colorFix: cf,
      );
    } finally {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// Generates a high-impact 1280x720 YouTube Thumbnail (or 1080x1920 Reels Cover):
  /// extracts the sharpest/chosen video frame, optionally cuts out the subject with AI,
  /// and renders bold Urdu/English hook typography + rim glow into a crisp PNG!
  static Future<String> createViralThumbnail({
    required String videoPath,
    required String headline,
    String subtitle = '',
    double? atSec,
    bool cutoutSubject = true,
    bool portrait = false,
    String style = 'viral_yellow',
    void Function(String msg)? onStatus,
  }) async {
    double chosenSec = atSec ?? -1.0;
    if (chosenSec < 0) {
      final vis = await analyzeVideoScenes(
        videoPath,
        sampleCount: 6,
        onStatus: onStatus,
      );
      chosenSec = vis.bestThumbSec;
    }

    final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
    final outDir = await Directory(p.join(home, 'Downloads', 'agent_thumbnails'))
        .create(recursive: true);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final rawFrame = p.join(outDir.path, 'raw_frame_$stamp.png');

    onStatus?.call(
        'Thumbnail: extracting HD frame at ${chosenSec.toStringAsFixed(1)}s...');
    final extRes = await Process.run(FFmpegService.ffmpegPath, [
      '-y',
      '-ss',
      chosenSec.toStringAsFixed(2),
      '-i',
      videoPath,
      '-frames:v',
      '1',
      rawFrame,
    ]);
    if (extRes.exitCode != 0 || !File(rawFrame).existsSync()) {
      throw Exception('Could not extract frame for thumbnail.');
    }

    String? cutoutPath;
    if (cutoutSubject) {
      try {
        onStatus?.call('Thumbnail: creating AI subject cutout...');
        cutoutPath = await AiToolsService.removeImageBackground(rawFrame);
      } catch (_) {
        cutoutPath = null;
      }
    }

    final bgB64 = base64Encode(await File(rawFrame).readAsBytes());
    final cutB64 = (cutoutPath != null && File(cutoutPath).existsSync())
        ? base64Encode(await File(cutoutPath).readAsBytes())
        : null;

    final w = portrait ? 1080 : 1280;
    final h = portrait ? 1920 : 720;
    const esc = HtmlEscape(HtmlEscapeMode.element);
    final isRtl = RegExp(r'[\u0600-\u06FF]').hasMatch(headline);

    final palette = switch (style.trim().toLowerCase()) {
      'crimson_alert' => (
        bg1: '#2A050A',
        bg2: '#7F1D1D',
        ac: '#FACC15',
        badge: '#EF4444',
        txt: '#FFFFFF'
      ),
      'neon_cyber' => (
        bg1: '#061224',
        bg2: '#1E1B4B',
        ac: '#22D3EE',
        badge: '#EC4899',
        txt: '#FFFFFF'
      ),
      'islamic_gold' => (
        bg1: '#031A13',
        bg2: '#0B4635',
        ac: '#F4D03F',
        badge: '#D4AF37',
        txt: '#FFFFFF'
      ),
      'clean_pro' => (
        bg1: '#0F172A',
        bg2: '#1E293B',
        ac: '#38BDF8',
        badge: '#0EA5E9',
        txt: '#F8FAFC'
      ),
      _ => (
        bg1: '#111827',
        bg2: '#1F2937',
        ac: '#FACC15',
        badge: '#F59E0B',
        txt: '#FFFFFF'
      ),
    };

    final html = '''<!doctype html><html><head><meta charset="utf-8"><style>
html,body{margin:0;width:${w}px;height:${h}px;overflow:hidden;font-family:'Jameel Noori Nastaleeq','Noto Nastaliq Urdu','Impact','Montserrat','Segoe UI',sans-serif}
.stage{position:relative;width:${w}px;height:${h}px;background:linear-gradient(135deg,${palette.bg1} 0%,${palette.bg2} 100%);overflow:hidden}
.bg-img{position:absolute;inset:0;width:100%;height:100%;object-fit:cover;opacity:${cutB64 != null ? '0.28' : '0.82'};filter:${cutB64 != null ? 'blur(8px) saturate(1.3)' : 'contrast(1.12) saturate(1.18)'}}
.shade{position:absolute;inset:0;background:${portrait ? 'linear-gradient(180deg,rgba(0,0,0,.35) 0%,rgba(0,0,0,.85) 100%)' : (isRtl ? 'linear-gradient(270deg,rgba(5,10,20,.92) 0%,rgba(5,10,20,.65) 54%,rgba(5,10,20,.1) 100%)' : 'linear-gradient(90deg,rgba(5,10,20,.92) 0%,rgba(5,10,20,.65) 54%,rgba(5,10,20,.1) 100%)')}}
.subject{position:absolute;${portrait ? 'bottom:0;left:50%;transform:translateX(-50%);height:62%' : (isRtl ? 'left:16px;bottom:0;height:96%' : 'right:16px;bottom:0;height:96%')};object-fit:contain;filter:drop-shadow(0 0 22px ${palette.ac}) drop-shadow(0 12px 32px rgba(0,0,0,.85))}
.text-zone{position:absolute;${portrait ? 'left:64px;right:64px;top:140px;text-align:center' : (isRtl ? 'right:58px;top:60px;bottom:60px;width:680px;text-align:right' : 'left:58px;top:60px;bottom:60px;width:680px;text-align:left')};display:flex;flex-direction:column;justify-content:center;direction:${isRtl ? 'rtl' : 'ltr'}}
.sub{display:inline-block;align-self:${portrait ? 'center' : (isRtl ? 'flex-end' : 'flex-start')};background:${palette.badge};color:#05080F;font-weight:900;font-size:${portrait ? 38 : 30}px;padding:8px 24px;border-radius:14px;margin-bottom:20px;box-shadow:0 8px 24px rgba(0,0,0,.45)}
.h1{font-size:${portrait ? 92 : (headline.length > 26 ? 68 : 84)}px;font-weight:900;line-height:${isRtl ? '1.55' : '1.12'};color:${palette.txt};text-shadow:0 6px 0 #000,0 12px 30px rgba(0,0,0,.9)}
.accent-bar{height:10px;width:220px;border-radius:99px;background:${palette.ac};margin-top:26px;align-self:${portrait ? 'center' : (isRtl ? 'flex-end' : 'flex-start')}}
.frame-border{position:absolute;inset:14px;border:5px solid ${palette.ac};border-radius:22px;opacity:.55;pointer-events:none}
</style></head><body>
<div class="stage" data-composition-id="main" data-start="0" data-duration="1.0" data-width="$w" data-height="$h" data-fps="2">
  <img class="bg-img" src="data:image/png;base64,$bgB64"/>
  <div class="shade"></div>
  ${cutB64 != null ? '<img class="subject" src="data:image/png;base64,$cutB64"/>' : ''}
  <div class="text-zone">
    ${subtitle.trim().isNotEmpty ? '<div class="sub">${esc.convert(subtitle.trim())}</div>' : ''}
    <div class="h1">${esc.convert(headline.trim())}</div>
    <div class="accent-bar"></div>
  </div>
  <div class="frame-border"></div>
</div>
<script src="https://cdnjs.cloudflare.com/ajax/libs/gsap/3.12.5/gsap.min.js"></script>
<script>
const tl = gsap.timeline({paused: true});
tl.to({}, {duration: 1.0});
window.__timelines = window.__timelines || {};
window.__timelines['main'] = tl;
</script></body></html>''';

    onStatus?.call('Thumbnail: rendering high-contrast artwork...');
    final tmpMp4 = await HyperFramesService.renderHtmlToVideo(
      htmlContent: html,
      durationSec: 1.0,
      width: w,
      height: h,
      fps: 2,
      namePrefix: 'thumb_render',
      onProgress: (msg, _) => onStatus?.call(msg),
    );

    final finalPng = p.join(outDir.path, 'thumbnail_$stamp.png');
    final snapRes = await Process.run(FFmpegService.ffmpegPath, [
      '-y',
      '-i',
      tmpMp4,
      '-frames:v',
      '1',
      finalPng,
    ]);
    try {
      if (File(rawFrame).existsSync()) File(rawFrame).deleteSync();
      if (File(tmpMp4).existsSync()) File(tmpMp4).deleteSync();
    } catch (_) {}

    if (snapRes.exitCode != 0 || !File(finalPng).existsSync()) {
      throw Exception('Could not finalize thumbnail PNG.');
    }
    return finalPng;
  }

  /// Generates YouTube Chapters (with exact timestamps), 5 Viral Titles, SEO Description & Tags.
  static Future<
      ({
        String formattedText,
        String savedFilePath,
        List<({double sec, String title})> chapters
      })> createYouTubeSeoPackage({
    required String transcriptOrSummary,
    required double totalDurationSec,
    String lang = 'ur',
  }) async {
    final langDesc = lang == 'en'
        ? 'English'
        : 'Urdu script (اردو رسم الخط — NEVER Hindi/Devanagari) with catchy English/Urdu YouTube keywords';
    final raw = await AiToolsService.agentGemini({
      'contents': [
        {
          'parts': [
            {
              'text': '''
Create a complete YouTube publishing package in $langDesc for this video (duration: ${totalDurationSec.toStringAsFixed(0)}s).
Requirements:
1. `titles`: 5 high-CTR viral titles.
2. `chapters`: chronological chapter markers starting at 0.0 (`[{sec: 0.0, title: "Intro"}, ...]`).
3. `description`: engaging 3-paragraph YouTube description.
4. `tags`: 15 comma-separated SEO tags.

Return ONLY a JSON object:
{"titles":["..."],"chapters":[{"sec":0.0,"title":"..."}],"description":"...","tags":"tag1, tag2"}

VIDEO CONTENT:
$transcriptOrSummary'''
            }
          ]
        }
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.35,
      },
    });

    final j = AgentJson.decodeMap(raw);
    final titles =
        ((j['titles'] as List?) ?? const []).map((e) => '$e').toList();
    final chapters = <({double sec, String title})>[];
    for (final c in ((j['chapters'] as List?) ?? const [])) {
      if (c is Map) {
        chapters.add((
          sec: (((c['sec'] as num?)?.toDouble() ?? 0.0)
                  .clamp(0.0, totalDurationSec))
              .toDouble(),
          title: '${c['title'] ?? 'Chapter'}'.trim(),
        ));
      }
    }
    chapters.sort((a, b) => a.sec.compareTo(b.sec));
    if (chapters.isEmpty || chapters.first.sec > 0.5) {
      chapters.insert(
          0, (sec: 0.0, title: lang == 'en' ? 'Intro' : 'تعارف'));
    }

    String fmtTime(double sec) {
      final tot = sec.round().clamp(0, 359999);
      final h = tot ~/ 3600;
      final m = (tot % 3600) ~/ 60;
      final s2 = tot % 60;
      String two(int v) => v.toString().padLeft(2, '0');
      return h > 0 ? '${two(h)}:${two(m)}:${two(s2)}' : '${two(m)}:${two(s2)}';
    }

    final sb = StringBuffer();
    sb.writeln('=== VIRAL TITLES ===');
    for (var i = 0; i < titles.length; i++) {
      sb.writeln('${i + 1}. ${titles[i]}');
    }
    sb.writeln('\n=== YOUTUBE CHAPTERS ===');
    for (final ch in chapters) {
      sb.writeln('${fmtTime(ch.sec)} ${ch.title}');
    }
    sb.writeln('\n=== DESCRIPTION ===');
    sb.writeln('${j['description'] ?? ''}');
    sb.writeln('\n=== TAGS ===');
    sb.writeln('${j['tags'] ?? ''}');

    final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
    final dir = await Directory(p.join(home, 'Downloads', 'agent_youtube'))
        .create(recursive: true);
    final file = File(p.join(dir.path,
        'youtube_package_${DateTime.now().millisecondsSinceEpoch}.txt'));
    final text = sb.toString().trim();
    await file.writeAsString(text, flush: true);

    return (formattedText: text, savedFilePath: file.path, chapters: chapters);
  }
}
