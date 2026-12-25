import 'dart:convert';
import 'dart:io';
import 'ai_tools_service.dart';

/// Persistent Channel Brand Kit storage + Quran Topic Reference Finder
/// (strictly preserving the rule that Quran text ONLY comes from api.alquran.cloud).
class AgentBrandKit {
  final String name;
  final String? logoPath;
  final String logoPosition;
  final int logoSize;
  final String? watermarkText;
  final String captionPreset;
  final String captionFont;
  final double captionFontSize;
  final String captionTextColor;
  final String captionHighlightColor;
  final double captionYPos;
  final bool captionBgBox;
  final String colorPreset;
  final String? lutId;
  final String aspectRatio;
  final bool cinematicBars;
  final String? introVideoPath;
  final String? outroVideoPath;

  const AgentBrandKit({
    required this.name,
    this.logoPath,
    this.logoPosition = 'top_right',
    this.logoSize = 160,
    this.watermarkText,
    this.captionPreset = 'urdu_nastaleeq',
    this.captionFont = 'Noto Nastaliq Urdu',
    this.captionFontSize = 36.0,
    this.captionTextColor = '#FFFFFF',
    this.captionHighlightColor = '#FACC15',
    this.captionYPos = 0.82,
    this.captionBgBox = true,
    this.colorPreset = 'Default (Reset)',
    this.lutId,
    this.aspectRatio = 'auto',
    this.cinematicBars = false,
    this.introVideoPath,
    this.outroVideoPath,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'logoPath': logoPath,
        'logoPosition': logoPosition,
        'logoSize': logoSize,
        'watermarkText': watermarkText,
        'captionPreset': captionPreset,
        'captionFont': captionFont,
        'captionFontSize': captionFontSize,
        'captionTextColor': captionTextColor,
        'captionHighlightColor': captionHighlightColor,
        'captionYPos': captionYPos,
        'captionBgBox': captionBgBox,
        'colorPreset': colorPreset,
        'lutId': lutId,
        'aspectRatio': aspectRatio,
        'cinematicBars': cinematicBars,
        'introVideoPath': introVideoPath,
        'outroVideoPath': outroVideoPath,
      };

  factory AgentBrandKit.fromJson(Map<String, dynamic> j) => AgentBrandKit(
        name: '${j['name'] ?? 'My Channel'}',
        logoPath: j['logoPath'] as String?,
        logoPosition: '${j['logoPosition'] ?? 'top_right'}',
        logoSize: (j['logoSize'] as num?)?.toInt() ?? 160,
        watermarkText: j['watermarkText'] as String?,
        captionPreset: '${j['captionPreset'] ?? 'urdu_nastaleeq'}',
        captionFont: '${j['captionFont'] ?? 'Noto Nastaliq Urdu'}',
        captionFontSize: (j['captionFontSize'] as num?)?.toDouble() ?? 36.0,
        captionTextColor: '${j['captionTextColor'] ?? '#FFFFFF'}',
        captionHighlightColor: '${j['captionHighlightColor'] ?? '#FACC15'}',
        captionYPos: (j['captionYPos'] as num?)?.toDouble() ?? 0.82,
        captionBgBox: j['captionBgBox'] != false,
        colorPreset: '${j['colorPreset'] ?? 'Default (Reset)'}',
        lutId: j['lutId'] as String?,
        aspectRatio: '${j['aspectRatio'] ?? 'auto'}',
        cinematicBars: j['cinematicBars'] == true,
        introVideoPath: j['introVideoPath'] as String?,
        outroVideoPath: j['outroVideoPath'] as String?,
      );
}

class AgentBrandService {
  static File get _kitsFile {
    final base = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory('$base/FFmpegStudioPro');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}/agent_brand_kits.json');
  }

  static List<AgentBrandKit> loadAllKits() {
    try {
      final f = _kitsFile;
      if (!f.existsSync()) return const [];
      final raw = jsonDecode(f.readAsStringSync());
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((m) => AgentBrandKit.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  static void saveKit(AgentBrandKit kit) {
    final all = List<AgentBrandKit>.of(loadAllKits());
    final idx =
        all.indexWhere((k) => k.name.toLowerCase() == kit.name.toLowerCase());
    if (idx >= 0) {
      all[idx] = kit;
    } else {
      all.add(kit);
    }
    _kitsFile.writeAsStringSync(
      const JsonEncoder.withIndent('  ')
          .convert(all.map((k) => k.toJson()).toList()),
    );
  }

  static AgentBrandKit? findKit(String? name) {
    final all = loadAllKits();
    if (all.isEmpty) return null;
    if (name == null || name.trim().isEmpty) return all.last;
    final q = name.trim().toLowerCase();
    for (final k in all) {
      if (k.name.toLowerCase() == q || k.name.toLowerCase().contains(q)) {
        return k;
      }
    }
    return all.last;
  }

  static bool deleteKit(String name) {
    final all = List<AgentBrandKit>.of(loadAllKits());
    final before = all.length;
    all.removeWhere((k) => k.name.toLowerCase() == name.trim().toLowerCase());
    if (all.length == before) return false;
    _kitsFile.writeAsStringSync(
      jsonEncode(all.map((k) => k.toJson()).toList()),
    );
    return true;
  }

  /// Finds authentic Surah & Ayah references for any topic (e.g. Sabr, Rizq, Parents, Hope),
  /// then fetches the actual verified Arabic & Urdu text strictly from api.alquran.cloud!
  static Future<String> searchQuranByTopic(
    String topic, {
    int maxResults = 4,
  }) async {
    final cleanTopic = topic.trim();
    if (cleanTopic.isEmpty) throw Exception('Topic is empty.');

    // Gemini ONLY returns numeric Surah & Ayah coordinates — NEVER Quran text!
    final raw = await AiToolsService.agentGemini({
      'contents': [
        {
          'parts': [
            {
              'text': '''
Suggest up to ${maxResults.clamp(1, 6)} well-known, authentic Quranic ayah ranges (1 to 4 ayat each, ideal for a 15-60s short video) directly relevant to the topic: "$cleanTopic".
IMPORTANT: Do NOT write any Quranic Arabic text or translation yourself! Return ONLY numeric surah (1..114), from_ayah, to_ayah, and a 5-word topic note.
Return JSON: {"matches":[{"surah":2,"from":153,"to":153,"note":"Patience and prayer"}]}'''
            }
          ]
        }
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.1,
      },
    });

    var s = raw.trim();
    if (s.startsWith('```')) {
      s = s
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '');
    }
    final decoded = jsonDecode(s) as Map<String, dynamic>;
    final matches = (decoded['matches'] as List?) ?? const [];
    if (matches.isEmpty) return 'No matching ayat references found.';

    final out = StringBuffer();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      for (var idx = 0; idx < matches.length; idx++) {
        final m = matches[idx] as Map;
        final surah = (m['surah'] as num?)?.toInt() ?? 1;
        final from = (m['from'] as num?)?.toInt() ?? 1;
        final to = ((m['to'] as num?)?.toInt() ?? from).clamp(from, from + 4);
        try {
          final req = await client.getUrl(Uri.parse(
              'https://api.alquran.cloud/v1/ayah/$surah:$from/editions/quran-uthmani,ur.jalandhry'));
          final res = await req.close().timeout(const Duration(seconds: 15));
          if (res.statusCode == 200) {
            final body = await res.transform(utf8.decoder).join();
            final data = jsonDecode(body)['data'] as List;
            final surahName = '${data[0]['surah']?['name'] ?? 'Surah $surah'}';
            final ar = '${data[0]['text'] ?? ''}'.trim();
            final ur = '${data[1]['text'] ?? ''}'.trim();
            final rangeStr = from == to ? '$surah:$from' : '$surah:$from-$to';
            out.writeln(
                '${idx + 1}. $surahName ($rangeStr) [surah: $surah, from: $from, to: $to]');
            out.writeln('   $ar');
            out.writeln('   $ur');
          }
        } catch (_) {}
      }
    } finally {
      client.close(force: true);
    }
    return out.isEmpty
        ? 'Could not verify ayat from api.alquran.cloud.'
        : out.toString().trim();
  }

  /// Splits a long ayah into synchronized phrase segments so word-by-word golden highlight
  /// stays crisp and readable on 9:16 screens as the Qari recites.
  static List<({double start, double end, String ar, String tr})>
      splitAyahIntoTimedPhrases({
    required String arabic,
    required String translation,
    required double startSec,
    required double durationSec,
    int maxArabicWordsPerChunk = 7,
  }) {
    final arWords =
        arabic.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final trWords = translation
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (arWords.length <= maxArabicWordsPerChunk + 2 || durationSec < 5.0) {
      return [
        (
          start: startSec,
          end: startSec + durationSec,
          ar: arabic.trim(),
          tr: translation.trim(),
        )
      ];
    }
    final chunkCount =
        (arWords.length / maxArabicWordsPerChunk).ceil().clamp(2, 8);
    final arStep = (arWords.length / chunkCount).ceil();
    final trStep =
        trWords.isEmpty ? 0 : (trWords.length / chunkCount).ceil();

    final arChunks = <String>[];
    final trChunks = <String>[];
    for (var i = 0; i < chunkCount; i++) {
      final a0 = (i * arStep).clamp(0, arWords.length);
      final a1 = i == chunkCount - 1
          ? arWords.length
          : ((i + 1) * arStep).clamp(a0, arWords.length);
      if (a1 <= a0) break;
      arChunks.add(arWords.sublist(a0, a1).join(' '));

      if (trWords.isNotEmpty) {
        final t0 = (i * trStep).clamp(0, trWords.length);
        final t1 = i == arChunks.length - 1 && a1 == arWords.length
            ? trWords.length
            : ((i + 1) * trStep).clamp(t0, trWords.length);
        trChunks.add(t1 > t0 ? trWords.sublist(t0, t1).join(' ') : '');
      } else {
        trChunks.add('');
      }
    }

    final totalChars =
        arChunks.fold<int>(0, (sum, s) => sum + s.length).clamp(1, 999999);
    final result = <({double start, double end, String ar, String tr})>[];
    var cursor = startSec;
    for (var i = 0; i < arChunks.length; i++) {
      final share = i == arChunks.length - 1
          ? (startSec + durationSec - cursor)
          : durationSec * (arChunks[i].length / totalChars);
      final end = (cursor + share).clamp(cursor + 0.4, startSec + durationSec);
      result.add((
        start: cursor,
        end: end,
        ar: arChunks[i],
        tr: i < trChunks.length ? trChunks[i] : '',
      ));
      cursor = end;
    }
    return result;
  }
}
