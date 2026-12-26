import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;

enum LocalAssetKind { sfx, broll, font, music }

extension LocalAssetKindMeta on LocalAssetKind {
  String get label => switch (this) {
        LocalAssetKind.sfx => 'SFX',
        LocalAssetKind.broll => 'B-Roll',
        LocalAssetKind.font => 'Fonts',
        LocalAssetKind.music => 'Music',
      };

  Set<String> get extensions => switch (this) {
        LocalAssetKind.sfx => const {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac'},
        LocalAssetKind.music => const {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac'},
        LocalAssetKind.broll => const {'.mp4', '.mov', '.mkv', '.webm', '.avi', '.jpg', '.jpeg', '.png', '.webp'},
        LocalAssetKind.font => const {'.ttf', '.otf'},
      };

  static LocalAssetKind fromName(String? raw) {
    for (final k in LocalAssetKind.values) {
      if (k.name == raw) return k;
    }
    return LocalAssetKind.sfx;
  }
}

class IndexedAssetFolder {
  final String path;
  final LocalAssetKind kind;
  final String defaultMood;
  final String defaultCategory;
  final bool defaultLicenseSafe;

  const IndexedAssetFolder({
    required this.path,
    required this.kind,
    this.defaultMood = 'neutral',
    this.defaultCategory = 'general',
    this.defaultLicenseSafe = true,
  });

  Map<String, dynamic> toJson() => {
        'path': path,
        'kind': kind.name,
        'defaultMood': defaultMood,
        'defaultCategory': defaultCategory,
        'defaultLicenseSafe': defaultLicenseSafe,
      };

  factory IndexedAssetFolder.fromJson(Map<String, dynamic> json) =>
      IndexedAssetFolder(
        path: '${json['path'] ?? ''}',
        kind: LocalAssetKindMeta.fromName(json['kind'] as String?),
        defaultMood: '${json['defaultMood'] ?? 'neutral'}',
        defaultCategory: '${json['defaultCategory'] ?? 'general'}',
        defaultLicenseSafe: json['defaultLicenseSafe'] is bool
            ? json['defaultLicenseSafe'] as bool
            : true,
      );
}

class LocalAssetItem {
  final String id;
  final String path;
  final String name;
  final LocalAssetKind kind;
  final String mood; // calm | energetic | cinematic | dramatic | corporate | islamic | funny | neutral
  final String category; // whoosh | transition | nature | tech | nasheed | title | general | ...
  final bool licenseSafe;
  final List<String> tags;
  final int sizeBytes;
  final int useCount;
  final String lastUsedIso;

  const LocalAssetItem({
    required this.id,
    required this.path,
    required this.name,
    required this.kind,
    this.mood = 'neutral',
    this.category = 'general',
    this.licenseSafe = true,
    this.tags = const [],
    this.sizeBytes = 0,
    this.useCount = 0,
    this.lastUsedIso = '',
  });

  LocalAssetItem copyWith({
    String? mood,
    String? category,
    bool? licenseSafe,
    List<String>? tags,
    int? useCount,
    String? lastUsedIso,
  }) =>
      LocalAssetItem(
        id: id,
        path: path,
        name: name,
        kind: kind,
        mood: mood ?? this.mood,
        category: category ?? this.category,
        licenseSafe: licenseSafe ?? this.licenseSafe,
        tags: tags ?? this.tags,
        sizeBytes: sizeBytes,
        useCount: useCount ?? this.useCount,
        lastUsedIso: lastUsedIso ?? this.lastUsedIso,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'path': path,
        'name': name,
        'kind': kind.name,
        'mood': mood,
        'category': category,
        'licenseSafe': licenseSafe,
        'tags': tags,
        'sizeBytes': sizeBytes,
        'useCount': useCount,
        'lastUsedIso': lastUsedIso,
      };

  factory LocalAssetItem.fromJson(Map<String, dynamic> json) => LocalAssetItem(
        id: '${json['id'] ?? ''}',
        path: '${json['path'] ?? ''}',
        name: '${json['name'] ?? ''}',
        kind: LocalAssetKindMeta.fromName(json['kind'] as String?),
        mood: '${json['mood'] ?? 'neutral'}',
        category: '${json['category'] ?? 'general'}',
        licenseSafe: json['licenseSafe'] is bool
            ? json['licenseSafe'] as bool
            : true,
        tags: [
          for (final t in (json['tags'] as List? ?? const [])) '$t',
        ],
        sizeBytes: (json['sizeBytes'] as num?)?.round() ?? 0,
        useCount: (json['useCount'] as num?)?.round() ?? 0,
        lastUsedIso: '${json['lastUsedIso'] ?? ''}',
      );
}

/// Tagged Local Asset Library indexing user folders for SFX, B-Roll, Fonts, and Music
/// with `mood`, `category`, and `licenseSafe` metadata so the AI agent chooses varied,
/// copyright-safe assets alongside AI-generated SFX.
class AssetLibraryService {
  static const List<String> moodPresets = [
    'neutral',
    'cinematic',
    'calm',
    'energetic',
    'dramatic',
    'islamic',
    'corporate',
    'funny',
  ];

  static List<IndexedAssetFolder> _folders = [];
  static List<LocalAssetItem> _items = [];
  static bool _loaded = false;

  static File get _indexFile {
    final base = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(base, 'FFmpegStudioPro'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'asset_library.json'));
  }

  static void ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = _indexFile;
      if (!f.existsSync()) return;
      final decoded = jsonDecode(f.readAsStringSync(encoding: utf8));
      if (decoded is Map) {
        _folders = [
          for (final x in (decoded['folders'] as List? ?? const []))
            if (x is Map)
              IndexedAssetFolder.fromJson(Map<String, dynamic>.from(x)),
        ];
        _items = [
          for (final x in (decoded['items'] as List? ?? const []))
            if (x is Map)
              LocalAssetItem.fromJson(Map<String, dynamic>.from(x)),
        ];
      }
    } catch (_) {}
  }

  static void _save() {
    try {
      _indexFile.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'folders': [for (final f in _folders) f.toJson()],
          'items': [for (final it in _items) it.toJson()],
        }),
        encoding: utf8,
      );
    } catch (_) {}
  }

  static List<IndexedAssetFolder> listFolders() {
    ensureLoaded();
    return List.unmodifiable(_folders);
  }

  static List<LocalAssetItem> listAssets({
    LocalAssetKind? kind,
    bool licenseSafeOnly = false,
    String query = '',
    String moodFilter = '',
  }) {
    ensureLoaded();
    final q = query.trim().toLowerCase();
    final mf = moodFilter.trim().toLowerCase();
    return _items.where((it) {
      if (kind != null && it.kind != kind) return false;
      if (licenseSafeOnly && !it.licenseSafe) return false;
      if (mf.isNotEmpty && mf != 'all' && it.mood.toLowerCase() != mf) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay =
            '${it.name} ${it.mood} ${it.category} ${it.tags.join(" ")}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  /// Adds a user folder and immediately indexes matching files inside it.
  static Future<int> addFolderAndIndex(IndexedAssetFolder folder) async {
    ensureLoaded();
    final norm = p.normalize(folder.path);
    _folders.removeWhere(
      (f) => p.normalize(f.path).toLowerCase() == norm.toLowerCase() &&
          f.kind == folder.kind,
    );
    _folders.add(IndexedAssetFolder(
      path: norm,
      kind: folder.kind,
      defaultMood: folder.defaultMood,
      defaultCategory: folder.defaultCategory,
      defaultLicenseSafe: folder.defaultLicenseSafe,
    ));
    return reindexAllFolders();
  }

  static void removeFolder(String path, LocalAssetKind kind) {
    ensureLoaded();
    final norm = p.normalize(path).toLowerCase();
    _folders.removeWhere(
      (f) => p.normalize(f.path).toLowerCase() == norm && f.kind == kind,
    );
    _items.removeWhere(
      (it) =>
          it.kind == kind &&
          p.normalize(it.path).toLowerCase().startsWith(norm),
    );
    _save();
  }

  static void updateAssetMetadata(
    String assetId, {
    String? mood,
    String? category,
    bool? licenseSafe,
    List<String>? tags,
  }) {
    ensureLoaded();
    final idx = _items.indexWhere((e) => e.id == assetId);
    if (idx == -1) return;
    _items[idx] = _items[idx].copyWith(
      mood: mood,
      category: category,
      licenseSafe: licenseSafe,
      tags: tags,
    );
    _save();
  }

  /// Recursively scans all configured folders, preserving user edits on existing items.
  static Future<int> reindexAllFolders() async {
    ensureLoaded();
    final existingByPath = <String, LocalAssetItem>{
      for (final it in _items) p.normalize(it.path).toLowerCase(): it,
    };
    final refreshed = <LocalAssetItem>[];
    final seen = <String>{};

    for (final folder in _folders) {
      final dir = Directory(folder.path);
      if (!dir.existsSync()) continue;
      final exts = folder.kind.extensions;
      try {
        await for (final ent in dir.list(recursive: true, followLinks: false)) {
          if (ent is! File) continue;
          final ext = p.extension(ent.path).toLowerCase();
          if (!exts.contains(ext)) continue;
          final key = p.normalize(ent.path).toLowerCase();
          if (!seen.add(key)) continue;

          final existing = existingByPath[key];
          if (existing != null) {
            refreshed.add(existing);
            continue;
          }

          final fileName = p.basename(ent.path);
          final inferred = _inferMoodAndCategory(
            ent.path,
            fallbackMood: folder.defaultMood,
            fallbackCategory: folder.defaultCategory,
          );
          int bytes = 0;
          try {
            bytes = ent.lengthSync();
          } catch (_) {}

          refreshed.add(LocalAssetItem(
            id: 'ast_${key.hashCode.abs()}_${refreshed.length}',
            path: ent.path,
            name: fileName,
            kind: folder.kind,
            mood: inferred.mood,
            category: inferred.category,
            licenseSafe: folder.defaultLicenseSafe,
            tags: inferred.tags,
            sizeBytes: bytes,
          ));
        }
      } catch (_) {}
    }

    _items = refreshed;
    _save();
    return _items.length;
  }

  /// Selects the best matching, copyright-safe, least-recently-used local asset
  /// so the AI agent creates varied edits instead of repeating the same file.
  static LocalAssetItem? pickVariedAssetForAi({
    required LocalAssetKind kind,
    String? mood,
    String? category,
    String? query,
    bool requireLicenseSafe = true,
  }) {
    ensureLoaded();
    final candidates = _items.where((it) {
      if (it.kind != kind) return false;
      if (requireLicenseSafe && !it.licenseSafe) return false;
      return File(it.path).existsSync();
    }).toList();
    if (candidates.isEmpty) return null;

    final m = (mood ?? '').trim().toLowerCase();
    final c = (category ?? '').trim().toLowerCase();
    final qWords = (query ?? '')
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 2)
        .toList();

    double score(LocalAssetItem it) {
      double s = 0.0;
      if (m.isNotEmpty && it.mood.toLowerCase() == m) s += 4.0;
      if (c.isNotEmpty && it.category.toLowerCase().contains(c)) s += 4.0;
      final hay = '${it.name} ${it.category} ${it.mood} ${it.tags.join(" ")}'
          .toLowerCase();
      for (final w in qWords) {
        if (hay.contains(w)) s += 2.5;
      }
      // Strong variety penalty for repeatedly used items
      s -= it.useCount * 1.8;
      return s;
    }

    candidates.sort((a, b) => score(b).compareTo(score(a)));
    final chosen = candidates.first;
    final idx = _items.indexWhere((e) => e.id == chosen.id);
    if (idx != -1) {
      _items[idx] = _items[idx].copyWith(
        useCount: _items[idx].useCount + 1,
        lastUsedIso: DateTime.now().toIso8601String(),
      );
      _save();
      return _items[idx];
    }
    return chosen;
  }

  static String toAgentSummaryBlock() {
    ensureLoaded();
    if (_items.isEmpty) return '';
    int countSafe(LocalAssetKind k) =>
        _items.where((i) => i.kind == k && i.licenseSafe).length;
    final sampleSfx = _items
        .where((i) => i.kind == LocalAssetKind.sfx && i.licenseSafe)
        .take(6)
        .map((i) => '${i.name}[${i.mood}/${i.category}]')
        .join(', ');
    final sampleBroll = _items
        .where((i) => i.kind == LocalAssetKind.broll && i.licenseSafe)
        .take(5)
        .map((i) => '${i.name}[${i.mood}/${i.category}]')
        .join(', ');
    return 'Tagged Local Asset Library (License-Safe): '
        'SFX=${countSafe(LocalAssetKind.sfx)}, '
        'B-Roll=${countSafe(LocalAssetKind.broll)}, '
        'Music=${countSafe(LocalAssetKind.music)}, '
        'Fonts=${countSafe(LocalAssetKind.font)}'
        '${sampleSfx.isNotEmpty ? ' | Safe SFX: $sampleSfx' : ''}'
        '${sampleBroll.isNotEmpty ? ' | Safe B-Roll: $sampleBroll' : ''}';
  }

  static ({String mood, String category, List<String> tags}) _inferMoodAndCategory(
    String fullPath, {
    required String fallbackMood,
    required String fallbackCategory,
  }) {
    final lower = fullPath.toLowerCase();
    String mood = fallbackMood;
    String cat = fallbackCategory;

    if (lower.contains('islamic') || lower.contains('nasheed') || lower.contains('quran')) {
      mood = 'islamic';
    } else if (lower.contains('calm') || lower.contains('chill') || lower.contains('lofi') || lower.contains('ambient')) {
      mood = 'calm';
    } else if (lower.contains('cinema') || lower.contains('epic') || lower.contains('trailer')) {
      mood = 'cinematic';
    } else if (lower.contains('hype') || lower.contains('upbeat') || lower.contains('fast')) {
      mood = 'energetic';
    } else if (lower.contains('dramatic') || lower.contains('tension') || lower.contains('dark')) {
      mood = 'dramatic';
    } else if (lower.contains('funny') || lower.contains('meme') || lower.contains('comedy')) {
      mood = 'funny';
    } else if (lower.contains('corp') || lower.contains('tech') || lower.contains('business')) {
      mood = 'corporate';
    }

    if (lower.contains('whoosh') || lower.contains('swoosh')) {
      cat = 'whoosh';
    } else if (lower.contains('pop') || lower.contains('click') || lower.contains('ui')) {
      cat = 'ui_pop';
    } else if (lower.contains('riser') || lower.contains('impact') || lower.contains('boom')) {
      cat = 'impact';
    } else if (lower.contains('nature') || lower.contains('rain') || lower.contains('ocean') || lower.contains('sky')) {
      cat = 'nature';
    } else if (lower.contains('city') || lower.contains('office') || lower.contains('laptop')) {
      cat = 'lifestyle';
    } else if (lower.contains('urdu') || lower.contains('nastaliq') || lower.contains('arabic')) {
      cat = 'urdu_arabic';
    }

    final baseTokens = p
        .basenameWithoutExtension(fullPath)
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.length >= 3)
        .take(5)
        .toList();

    return (mood: mood, category: cat, tags: baseTokens);
  }
}
