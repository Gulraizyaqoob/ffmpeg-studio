import 'dart:convert';
import 'dart:io';
import 'agent_service.dart';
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
  /// Curated authentic Surah & Ayah coordinates for common Islamic topics
  /// (100% of actual Arabic/Urdu text and audio is fetched strictly from api.alquran.cloud).
  static const List<({List<String> keys, int surah, int from, int to})>
      _curatedTopicRefs = [
    (keys: ['صبر', 'sabr', 'patience', 'پریشانی'], surah: 2, from: 153, to: 153),
    (keys: ['رزق', 'rizq', 'sustenance', 'روزی', 'برکت'], surah: 65, from: 2, to: 3),
    (keys: ['والدین', 'ماں باپ', 'parents', 'mother', 'father'], surah: 17, from: 23, to: 24),
    (keys: ['توکل', 'بھروسہ', 'tawakkul', 'trust'], surah: 65, from: 3, to: 3),
    (keys: ['شکر', 'shukr', 'gratitude', 'thankful'], surah: 14, from: 7, to: 7),
    (keys: ['دعا', 'پکار', 'dua', 'prayer'], surah: 2, from: 186, to: 186),
    (keys: ['رحمت', 'مایوس', 'امید', 'mercy', 'hope', 'despair'], surah: 39, from: 53, to: 53),
    (keys: ['مشکل', 'آسانی', 'تنگدستی', 'hardship', 'ease'], surah: 94, from: 5, to: 6),
    (keys: ['سکون', 'دل کا سکون', 'ذکر', 'peace', 'anxiety', 'heart'], surah: 13, from: 28, to: 28),
    (keys: ['استغفار', 'توبہ', 'مغفرت', 'forgiveness', 'repentance'], surah: 71, from: 10, to: 12),
    (keys: ['موت', 'زندگی', 'آخرت', 'death', 'life'], surah: 3, from: 185, to: 185),
    (keys: ['جنت', 'paradise', 'jannah'], surah: 55, from: 46, to: 51),
    (keys: ['تقوی', 'پرہیزگاری', 'taqwa'], surah: 65, from: 2, to: 2),
    (keys: ['نماز', 'صلوۃ', 'salah', 'namaz'], surah: 29, from: 45, to: 45),
    (keys: ['قرآن', 'ہدایت', 'quran', 'guidance'], surah: 17, from: 9, to: 9),
    (keys: ['علم', 'knowledge'], surah: 20, from: 114, to: 114),
    (keys: ['انصاف', 'عدل', 'justice'], surah: 16, from: 90, to: 90),
    (keys: ['صدقہ', 'خیرات', 'انفاق', 'charity'], surah: 2, from: 261, to: 261),
    (keys: ['اخلاق', 'نرمی', 'چغلی', 'غیبت', 'character', 'backbiting'], surah: 49, from: 11, to: 12),
    (keys: ['توحید', 'اخلاص', 'اللہ', 'tawheed', 'ikhlas'], surah: 112, from: 1, to: 4),
    (keys: ['حفاظت', 'نظر', 'فلق', 'ناس', 'protection'], surah: 113, from: 1, to: 5),
    (keys: ['فاتحہ', 'حمد', 'fatiha'], surah: 1, from: 1, to: 7),
    (keys: ['آیت الکرسی', 'کرسی', 'kursi'], surah: 2, from: 255, to: 255),
  ];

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

  /// Resolves a Quran topic string (like "صبر", "رزق", "والدین") into authentic numeric
  /// (surah, from, to) coordinates so `quran_video` can build a topic video directly!
  static Future<({int surah, int from, int to})> resolveTopicToSurahAyah(
    String topic,
  ) async {
    final q = topic.trim().toLowerCase();
    for (final item in _curatedTopicRefs) {
      for (final k in item.keys) {
        if (q.contains(k.toLowerCase())) {
          return (surah: item.surah, from: item.from, to: item.to);
        }
      }
    }

    try {
      final matches = await _queryGeminiQuranCoordinates(topic, maxResults: 1);
      if (matches.isNotEmpty) {
        return matches.first;
      }
    } catch (_) {}

    // Safe fallback: Surah Al-Asr (103:1-3)
    return (surah: 103, from: 1, to: 3);
  }

  static Future<List<({int surah, int from, int to})>>
      _queryGeminiQuranCoordinates(
    String topic, {
    int maxResults = 4,
  }) async {
    final raw = await AiToolsService.agentGemini({
      'contents': [
        {
          'parts': [
            {
              'text': '''
Suggest up to ${maxResults.clamp(1, 6)} well-known, authentic Quranic ayah ranges (1 to 4 ayat each, ideal for a 15-60s short video) directly relevant to the topic: "${topic.trim()}".
IMPORTANT: Do NOT write any Quranic Arabic text or translation yourself! Return ONLY a JSON object with `matches`:
{"matches":[{"surah":2,"from":153,"to":153}]}'''
            }
          ]
        }
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.1,
      },
    });

    final list =
        AgentJson.decodeList(raw, const ['matches', 'ayat', 'results', 'items']);
    final out = <({int surah, int from, int to})>[];
    for (final item in list) {
      if (item is Map) {
        final surah = (int.tryParse('${item['surah'] ?? ''}') ?? 0).clamp(1, 114);
        final from =
            (int.tryParse('${item['from'] ?? item['from_ayah'] ?? item['ayah'] ?? 1}') ??
                    1)
                .clamp(1, 286);
        final toRaw =
            int.tryParse('${item['to'] ?? item['to_ayah'] ?? from}') ?? from;
        final to = toRaw.clamp(from, from + 4);
        out.add((surah: surah, from: from, to: to));
      }
    }
    return out;
  }

  /// Finds authentic Surah & Ayah references for any topic (e.g. Sabr, Rizq, Parents, Hope),
  /// then fetches the actual verified Arabic & Urdu text strictly from api.alquran.cloud!
  static Future<String> searchQuranByTopic(
    String topic, {
    int maxResults = 4,
  }) async {
    final cleanTopic = topic.trim();
    if (cleanTopic.isEmpty) throw Exception('Topic is empty.');

    final coords = <({int surah, int from, int to})>[];
    // Include instant curated match first if one exists
    final q = cleanTopic.toLowerCase();
    for (final item in _curatedTopicRefs) {
      for (final k in item.keys) {
        if (q.contains(k.toLowerCase())) {
          coords.add((surah: item.surah, from: item.from, to: item.to));
          break;
        }
      }
    }

    try {
      final aiMatches = await _queryGeminiQuranCoordinates(
        cleanTopic,
        maxResults: maxResults,
      );
      for (final m in aiMatches) {
        if (!coords.any((c) => c.surah == m.surah && c.from == m.from)) {
          coords.add(m);
        }
      }
    } catch (_) {}

    if (coords.isEmpty) {
      return 'No matching ayat references found.';
    }

    final out = StringBuffer();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      var idx = 0;
      for (final m in coords.take(maxResults.clamp(1, 6))) {
        try {
          final req = await client.getUrl(Uri.parse(
              'https://api.alquran.cloud/v1/ayah/${m.surah}:${m.from}/editions/quran-uthmani,ur.jalandhry'));
          final res = await req.close().timeout(const Duration(seconds: 15));
          if (res.statusCode == 200) {
            idx++;
            final body = await res.transform(utf8.decoder).join();
            final data = jsonDecode(body)['data'] as List;
            final surahName = '${data[0]['surah']?['name'] ?? 'Surah ${m.surah}'}';
            final ar = '${data[0]['text'] ?? ''}'.trim();
            final ur = '${data[1]['text'] ?? ''}'.trim();
            final rangeStr =
                m.from == m.to ? '${m.surah}:${m.from}' : '${m.surah}:${m.from}-${m.to}';
            out.writeln(
                '$idx. $surahName ($rangeStr) [surah: ${m.surah}, from: ${m.from}, to: ${m.to}]');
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
      final end = (cursor + share)
          .clamp(cursor + 0.4, startSec + durationSec)
          .toDouble();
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
