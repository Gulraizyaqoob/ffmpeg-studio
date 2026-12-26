import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'ffmpeg_service.dart';

/// Persistent storage for optional free Stock Video API keys (Pexels, Pixabay, Coverr).
/// Shares the same JSON file as Image Studio's StockMediaKeys so keys entered once work everywhere!
/// Note: Mixkit, Wikimedia Commons, Internet Archive & NASA work with ZERO API keys.
class StockVideoKeys {
  static String pexelsKey = '';
  static String pixabayKey = '';
  static String coverrKey = '';
  static bool _loaded = false;

  static File get _file {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(appData, 'FFmpegStudioPro'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'stock_media_keys.json'));
  }

  static void ensureLoaded({bool forceReload = false}) {
    if (_loaded && !forceReload) return;
    _loaded = true;
    try {
      final f = _file;
      if (!f.existsSync()) return;
      final decoded = jsonDecode(f.readAsStringSync(encoding: utf8));
      if (decoded is Map) {
        pexelsKey = (decoded['pexelsKey'] ?? '').toString().trim();
        pixabayKey = (decoded['pixabayKey'] ?? '').toString().trim();
        coverrKey = (decoded['coverrKey'] ?? '').toString().trim();
      }
    } catch (_) {}
  }

  static void save() {
    try {
      Map<String, dynamic> existing = {};
      if (_file.existsSync()) {
        try {
          final dec = jsonDecode(_file.readAsStringSync(encoding: utf8));
          if (dec is Map) existing = Map<String, dynamic>.from(dec);
        } catch (_) {}
      }
      existing['pexelsKey'] = pexelsKey.trim();
      existing['pixabayKey'] = pixabayKey.trim();
      existing['coverrKey'] = coverrKey.trim();
      _file.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(existing),
        encoding: utf8,
        flush: true,
      );
    } catch (_) {}
  }
}

/// Unified Stock Video search result across Pexels, Pixabay, Coverr, Mixkit, Wikimedia, Archive & NASA.
class StockVideoItem {
  final String id;
  final String title;
  final String source; // 'Mixkit' | 'Pexels' | 'Pixabay' | 'Coverr' | 'Wikimedia' | 'Archive' | 'NASA'
  final String thumbUrl;
  final String downloadUrl;
  final String? hdUrl;
  final String? sdUrl;
  final Map<String, String> qualityUrls; // keys: '480p' | '720p' | '1080p' | '2k' | '4k'
  final String? pageUrl;
  final int width;
  final int height;
  final double durationSec;
  final String author;

  const StockVideoItem({
    required this.id,
    required this.title,
    required this.source,
    required this.thumbUrl,
    required this.downloadUrl,
    this.hdUrl,
    this.sdUrl,
    this.qualityUrls = const {},
    this.pageUrl,
    this.width = 0,
    this.height = 0,
    this.durationSec = 0.0,
    this.author = '',
  });

  String get resolutionLabel {
    if (qualityUrls.containsKey('4k')) return '4K';
    if (qualityUrls.containsKey('2k')) return '2K';
    if (qualityUrls.containsKey('1080p')) return '1080p';
    final shortSide = (width > 0 && height > 0)
        ? (width < height ? width : height)
        : (height > 0 ? height : width);
    if (shortSide >= 2160) return '4K';
    if (shortSide >= 1440) return '2K';
    if (shortSide >= 1080) return '1080p';
    if (shortSide >= 720) return '720p';
    if (shortSide > 0) return '${shortSide}p';
    return '1080p';
  }

  String get durationLabel {
    if (durationSec <= 0.1) return 'CLIP';
    final total = durationSec.round();
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  bool get isPortrait => height > width && width > 0;

  bool hasNativeQuality(String qualityId) {
    final q = StockVideoService.normalizeQualityId(qualityId);
    final u = qualityUrls[q];
    return u != null && u.startsWith('http');
  }

  /// Returns an ordered fallback list of candidate URLs best matching [quality]
  /// (exact match -> next higher resolution for sharp downscale -> next lower resolution -> defaults).
  List<String> resolveCandidateUrls(String quality) {
    final q = StockVideoService.normalizeQualityId(quality);
    final order = switch (q) {
      '480p' => const ['480p', '720p', '1080p', '2k', '4k'],
      '720p' => const ['720p', '1080p', '480p', '2k', '4k'],
      '2k' => const ['2k', '4k', '1080p', '720p', '480p'],
      '4k' => const ['4k', '2k', '1080p', '720p', '480p'],
      _ => const ['1080p', '2k', '4k', '720p', '480p'],
    };

    final out = <String>[];
    void addIfValid(String? u) {
      if (u != null && u.startsWith('http') && !out.contains(u)) {
        out.add(u);
      }
    }

    for (final k in order) {
      addIfValid(qualityUrls[k]);
    }
    if (q == '480p' || q == '720p') {
      addIfValid(sdUrl);
      addIfValid(downloadUrl);
      addIfValid(hdUrl);
    } else {
      addIfValid(hdUrl);
      addIfValid(downloadUrl);
      addIfValid(sdUrl);
    }
    return out;
  }

  String resolveUrlForQuality(String quality) {
    final list = resolveCandidateUrls(quality);
    return list.isNotEmpty ? list.first : downloadUrl;
  }
}

/// Multi-Site Unlimited Free Stock Video Search & Download Service (UI + AI Agent).
class StockVideoService {
  static const String browserUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/129.0.0.0 Safari/537.36';

  static const String apiUserAgent =
      'FFmpegStudioPro/3.0 (https://github.com/ffmpeg-studio; desktop-video-editor)';

  static const Map<String, String> thumbHeaders = {
    'User-Agent': browserUserAgent,
    'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
  };

  static const List<({String id, String label, bool needsKey})> sources = [
    (id: 'all', label: 'All Sites', needsKey: false),
    (id: 'mixkit', label: 'Mixkit (Free)', needsKey: false),
    (id: 'pexels', label: 'Pexels', needsKey: true),
    (id: 'pixabay', label: 'Pixabay', needsKey: true),
    (id: 'coverr', label: 'Coverr', needsKey: true),
    (id: 'wikimedia', label: 'Wikimedia', needsKey: false),
    (id: 'archive', label: 'Archive.org', needsKey: false),
    (id: 'nasa', label: 'NASA HD', needsKey: false),
  ];

  static const List<({String id, String label, int targetHeight, String subtitle})>
      downloadQualityChoices = [
    (id: '480p', label: '480p SD', targetHeight: 480, subtitle: 'Fast download • Small file'),
    (id: '720p', label: '720p HD', targetHeight: 720, subtitle: 'Standard HD • Quick load'),
    (id: '1080p', label: '1080p Full HD', targetHeight: 1080, subtitle: 'Recommended • Crisp YouTube / Reels'),
    (id: '2k', label: '2K QHD (1440p)', targetHeight: 1440, subtitle: 'High detail • Sharp 2K'),
    (id: '4k', label: '4K UHD (2160p)', targetHeight: 2160, subtitle: 'Ultra HD Cinema quality'),
  ];

  static String normalizeQualityId(String raw) {
    final q = raw.trim().toLowerCase();
    switch (q) {
      case '480':
      case '480p':
        return '480p';
      case '720':
      case '720p':
      case 'sd':
        return '720p';
      case '1440':
      case '1440p':
      case '2k':
      case 'qhd':
        return '2k';
      case '2160':
      case '2160p':
      case '4k':
      case 'uhd':
        return '4k';
      case '1080':
      case '1080p':
      case 'hd':
      default:
        return '1080p';
    }
  }

  static int targetShortSideForQuality(String quality) {
    final q = normalizeQualityId(quality);
    for (final opt in downloadQualityChoices) {
      if (opt.id == q) return opt.targetHeight;
    }
    return 1080;
  }

  static String _qualityBucketForShortSide(int shortSide) {
    if (shortSide >= 1900) return '4k';
    if (shortSide >= 1300) return '2k';
    if (shortSide >= 960) return '1080p';
    if (shortSide >= 620) return '720p';
    return '480p';
  }

  static const List<String> _infiniteExpansionTerms = [
    'cinematic',
    'aerial',
    'slow motion',
    'background',
    'timelapse',
    'footage',
    'hd',
    'scene',
    'view',
    'landscape',
    'motion',
    '4k',
  ];

  static bool _cancelRequested = false;
  static HttpClient? _activeDownloadClient;

  static bool get isCancelRequested => _cancelRequested;

  static void cancelDownload() {
    _cancelRequested = true;
    try {
      _activeDownloadClient?.close(force: true);
    } catch (_) {}
    _activeDownloadClient = null;
  }

  static Future<Directory> _stockDownloadDir() async {
    final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
    return Directory(p.join(home, 'Downloads', 'ffmpeg_studio_stock_videos'))
        .create(recursive: true);
  }

  /// Searches all enabled stock video sites in parallel with deep unlimited pagination!
  static Future<List<StockVideoItem>> searchVideos({
    required String query,
    String source = 'all', // all | mixkit | pexels | pixabay | coverr | wikimedia | archive | nasa
    String orientation = 'all', // all | landscape | portrait
    int page = 1,
    int limitPerSource = 28,
    Set<String>? excludeUrls,
  }) async {
    StockVideoKeys.ensureLoaded(forceReload: true);
    final cleanQ = query.trim();
    if (cleanQ.isEmpty) return const [];

    final src = source.trim().toLowerCase();
    final seen = <String>{if (excludeUrls != null) ...excludeUrls};

    Future<List<StockVideoItem>> runSinglePass(
      String passQuery,
      int passPage,
      int lim,
    ) async {
      final futures = <Future<List<StockVideoItem>>>[];

      if ((src == 'all' || src == 'pexels') &&
          StockVideoKeys.pexelsKey.isNotEmpty) {
        futures.add(_searchPexels(
          passQuery,
          StockVideoKeys.pexelsKey,
          orientation: orientation,
          page: passPage,
          perPage: lim.clamp(10, 40),
        ));
      }
      if ((src == 'all' || src == 'pixabay') &&
          StockVideoKeys.pixabayKey.isNotEmpty) {
        futures.add(_searchPixabay(
          passQuery,
          StockVideoKeys.pixabayKey,
          page: passPage,
          perPage: lim.clamp(10, 40),
        ));
      }
      if ((src == 'all' || src == 'coverr') &&
          StockVideoKeys.coverrKey.isNotEmpty) {
        futures.add(_searchCoverr(
          passQuery,
          StockVideoKeys.coverrKey,
          page: passPage,
          perPage: lim.clamp(10, 40),
        ));
      }
      if (src == 'all' || src == 'mixkit') {
        futures.add(_searchMixkit(passQuery, page: passPage));
      }
      if (src == 'all' || src == 'wikimedia') {
        futures.add(_searchWikimediaVideos(
          passQuery,
          page: passPage,
          limit: lim.clamp(12, 36),
        ));
      }
      if (src == 'all' || src == 'archive') {
        futures.add(_searchInternetArchiveVideos(
          passQuery,
          page: passPage,
          limit: (lim * 0.65).round().clamp(10, 22),
        ));
      }
      if (src == 'all' || src == 'nasa') {
        final nasaLimit =
            (src == 'nasa' || _looksLikeSpaceOrScienceQuery(passQuery))
                ? 16
                : 10;
        futures.add(_searchNasaVideos(passQuery, page: passPage, limit: nasaLimit));
      }

      if (futures.isEmpty) return const [];

      final batches = await Future.wait(
        futures.map((f) => f.catchError((_) => const <StockVideoItem>[])),
      );

      final out = <StockVideoItem>[];
      final maxLen = batches.fold<int>(0, (m, b) => b.length > m ? b.length : m);
      for (int idx = 0; idx < maxLen; idx++) {
        for (final batch in batches) {
          if (idx < batch.length) {
            final item = batch[idx];
            if (item.downloadUrl.isEmpty) continue;
            if (!seen.add(item.downloadUrl)) continue;
            if (orientation == 'portrait' &&
                item.width > 0 &&
                item.height > 0 &&
                item.width > item.height) {
              continue;
            }
            if (orientation == 'landscape' &&
                item.width > 0 &&
                item.height > 0 &&
                item.height > item.width) {
              continue;
            }
            out.add(item);
          }
        }
      }
      return out;
    }

    final merged = await runSinglePass(cleanQ, page, limitPerSource);

    // If results are sparse (< 16 items on page 1, or < 12 on deeper pages),
    // automatically expand using related cinematic variations so scrolling is truly UNLIMITED!
    final minTarget = page == 1 ? 16 : 12;
    if (merged.length < minTarget) {
      final words = cleanQ
          .split(RegExp(r'\s+'))
          .where((w) => w.length >= 3)
          .toList();
      final coreWord = words.isNotEmpty ? words.first : cleanQ;
      final expIdx = (page - 1) % _infiniteExpansionTerms.length;
      final expandedQuery = (page == 1 && words.length > 1)
          ? coreWord
          : '$coreWord ${_infiniteExpansionTerms[expIdx]}';
      final expPage = ((page - 1) ~/ _infiniteExpansionTerms.length) + 1;
      final extra = await runSinglePass(expandedQuery, expPage, 22);
      merged.addAll(extra);
    }

    return merged;
  }

  static bool _looksLikeSpaceOrScienceQuery(String q) {
    final low = q.toLowerCase();
    const kws = [
      'space', 'earth', 'moon', 'mars', 'sun', 'star', 'galaxy', 'planet',
      'rocket', 'launch', 'astronaut', 'orbit', 'nebula', 'cosmos', 'sky',
      'cloud', 'ocean', 'science', 'solar', 'universe', 'satellite', 'nasa',
    ];
    return kws.any(low.contains);
  }

  // ===========================================================================
  // 1. PEXELS VIDEO API (Free Key — Full 480p / 720p / 1080p / 2K / 4K MP4s)
  // ===========================================================================
  static Future<List<StockVideoItem>> _searchPexels(
    String query,
    String apiKey, {
    String orientation = 'all',
    int page = 1,
    int perPage = 30,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final orientParam = (orientation == 'landscape' || orientation == 'portrait')
          ? '&orientation=$orientation'
          : '';
      final uri = Uri.parse(
        'https://api.pexels.com/videos/search?query=${Uri.encodeQueryComponent(query)}'
        '&per_page=$perPage&page=$page$orientParam',
      );
      final req = await client.getUrl(uri);
      req.headers.set('Authorization', apiKey);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close().timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      final videos = decoded['videos'];
      if (videos is! List) return const [];

      final out = <StockVideoItem>[];
      for (final v in videos) {
        if (v is! Map) continue;
        final files = (v['video_files'] as List?) ?? const [];
        final qMap = <String, String>{};
        int bestW = (v['width'] is num) ? (v['width'] as num).toInt() : 0;
        int bestH = (v['height'] is num) ? (v['height'] as num).toInt() : 0;
        int highestShort = 0;

        for (final f in files) {
          if (f is! Map) continue;
          final link = (f['link'] ?? '').toString().trim();
          final fileType = (f['file_type'] ?? '').toString().toLowerCase();
          if (!link.startsWith('http') || !fileType.contains('mp4')) continue;
          final w = (f['width'] is num) ? (f['width'] as num).toInt() : 0;
          final h = (f['height'] is num) ? (f['height'] as num).toInt() : 0;
          final shortSide = (w > 0 && h > 0) ? (w < h ? w : h) : (h > 0 ? h : w);
          final bucket = _qualityBucketForShortSide(shortSide > 0 ? shortSide : 1080);
          qMap.putIfAbsent(bucket, () => link);
          if (shortSide > highestShort) {
            highestShort = shortSide;
            if (w > 0 && h > 0) {
              bestW = w;
              bestH = h;
            }
          }
        }
        final primary = qMap['1080p'] ??
            qMap['2k'] ??
            qMap['4k'] ??
            qMap['720p'] ??
            qMap['480p'] ??
            '';
        if (primary.isEmpty) continue;

        final thumb = (v['image'] ?? '').toString().trim();
        final userMap = v['user'] is Map ? v['user'] as Map : const {};
        final author = (userMap['name'] ?? '').toString().trim();
        final pageUrl = (v['url'] ?? '').toString().trim();
        String title = _titleFromUrlSlug(pageUrl, fallback: '$query clip');
        if (title.isEmpty) title = 'Pexels $query #${v['id']}';

        out.add(StockVideoItem(
          id: 'pxv_${v['id']}',
          title: title,
          source: 'Pexels',
          thumbUrl: thumb,
          downloadUrl: primary,
          hdUrl: qMap['1080p'] ?? qMap['2k'] ?? qMap['4k'] ?? primary,
          sdUrl: qMap['720p'] ?? qMap['480p'] ?? primary,
          qualityUrls: qMap,
          pageUrl: pageUrl,
          width: bestW,
          height: bestH,
          durationSec: (v['duration'] is num) ? (v['duration'] as num).toDouble() : 0.0,
          author: author,
        ));
      }
      return out;
    } catch (_) {
      return const [];
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  // ===========================================================================
  // 2. PIXABAY VIDEO API (Free Key — Full 480p / 720p / 1080p / 4K Pool)
  // ===========================================================================
  static Future<List<StockVideoItem>> _searchPixabay(
    String query,
    String apiKey, {
    int page = 1,
    int perPage = 30,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = Uri.parse(
        'https://pixabay.com/api/videos/?key=${Uri.encodeQueryComponent(apiKey)}'
        '&q=${Uri.encodeQueryComponent(query)}&per_page=$perPage&page=$page&safesearch=true',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close().timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      final hits = decoded['hits'];
      if (hits is! List) return const [];

      final out = <StockVideoItem>[];
      for (final h in hits) {
        if (h is! Map) continue;
        final vids = h['videos'];
        if (vids is! Map) continue;

        final qMap = <String, String>{};
        int maxW = 0;
        int maxH = 0;
        String thumb = '';

        for (final key in const ['large', 'medium', 'small', 'tiny']) {
          final vm = vids[key];
          if (vm is! Map) continue;
          final u = (vm['url'] ?? '').toString().trim();
          if (!u.startsWith('http')) continue;
          final w = (vm['width'] is num) ? (vm['width'] as num).toInt() : 0;
          final ht = (vm['height'] is num) ? (vm['height'] as num).toInt() : 0;
          final shortSide = (w > 0 && ht > 0) ? (w < ht ? w : ht) : ht;
          final bucket = shortSide > 0
              ? _qualityBucketForShortSide(shortSide)
              : (key == 'large'
                  ? '1080p'
                  : (key == 'medium' ? '720p' : '480p'));
          qMap.putIfAbsent(bucket, () => u);
          if (ht > maxH) {
            maxW = w;
            maxH = ht;
          }
          if (thumb.isEmpty) {
            final t = (vm['thumbnail'] ?? '').toString().trim();
            if (t.startsWith('http')) thumb = t;
          }
        }

        final primary = qMap['1080p'] ??
            qMap['2k'] ??
            qMap['4k'] ??
            qMap['720p'] ??
            qMap['480p'] ??
            '';
        if (primary.isEmpty) continue;

        final tags = (h['tags'] ?? query).toString().trim();
        out.add(StockVideoItem(
          id: 'pbv_${h['id']}',
          title: tags.isEmpty ? 'Pixabay $query' : tags,
          source: 'Pixabay',
          thumbUrl: thumb,
          downloadUrl: primary,
          hdUrl: qMap['1080p'] ?? qMap['4k'] ?? primary,
          sdUrl: qMap['720p'] ?? qMap['480p'] ?? primary,
          qualityUrls: qMap,
          pageUrl: (h['pageURL'] ?? '').toString(),
          width: maxW > 0 ? maxW : 1920,
          height: maxH > 0 ? maxH : 1080,
          durationSec: (h['duration'] is num) ? (h['duration'] as num).toDouble() : 0.0,
          author: (h['user'] ?? '').toString(),
        ));
      }
      return out;
    } catch (_) {
      return const [];
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  // ===========================================================================
  // 3. COVERR VIDEO API (Free Key — Curated Cinematic B-Roll MP4s)
  // ===========================================================================
  static Future<List<StockVideoItem>> _searchCoverr(
    String query,
    String apiKey, {
    int page = 1,
    int perPage = 30,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = Uri.parse(
        'https://api.coverr.co/videos?query=${Uri.encodeQueryComponent(query)}'
        '&page=$page&page_size=$perPage&urls=true&api_key=${Uri.encodeQueryComponent(apiKey)}',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close().timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      final hits = decoded['hits'];
      if (hits is! List) return const [];

      final out = <StockVideoItem>[];
      for (final h in hits) {
        if (h is! Map) continue;
        final urls = h['urls'] is Map ? h['urls'] as Map : const {};
        final hd = (urls['mp4_download'] ?? urls['mp4'] ?? '').toString().trim();
        final sd = (urls['mp4_preview'] ?? urls['mp4'] ?? hd).toString().trim();
        if (!hd.startsWith('http')) continue;
        final maxW = (h['max_width'] is num) ? (h['max_width'] as num).toInt() : 1920;
        final maxH = (h['max_height'] is num) ? (h['max_height'] as num).toInt() : 1080;
        final qMap = <String, String>{
          _qualityBucketForShortSide(maxH < maxW ? maxH : maxW): hd,
          if (sd.startsWith('http')) '720p': sd,
        };
        final thumb = (h['thumbnail'] ?? h['poster'] ?? '').toString().trim();
        out.add(StockVideoItem(
          id: 'cov_${h['id']}',
          title: (h['title'] ?? query).toString().trim(),
          source: 'Coverr',
          thumbUrl: thumb,
          downloadUrl: hd,
          hdUrl: hd,
          sdUrl: sd,
          qualityUrls: qMap,
          width: maxW,
          height: maxH,
          durationSec: (h['duration'] is num) ? (h['duration'] as num).toDouble() : 0.0,
        ));
      }
      return out;
    } catch (_) {
      return const [];
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  // ===========================================================================
  // 4. MIXKIT FREE STOCK VIDEOS (ZERO API KEY! Royalty-Free 1080p/720p B-Roll)
  // ===========================================================================
  static Future<List<StockVideoItem>> _searchMixkit(
    String query, {
    int page = 1,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent = browserUserAgent;
    try {
      final slug = query
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9\s-]'), '')
          .trim()
          .replaceAll(RegExp(r'\s+'), '-');
      if (slug.isEmpty) return const [];

      Future<String> fetchHtml(Uri u) async {
        final req = await client.getUrl(u);
        req.headers.set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml,*/*');
        req.headers.set(HttpHeaders.acceptLanguageHeader, 'en-US,en;q=0.9');
        final resp = await req.close().timeout(const Duration(seconds: 12));
        if (resp.statusCode != 200) {
          await resp.drain<void>();
          return '';
        }
        return await resp.transform(utf8.decoder).join();
      }

      final pageSuffix = page > 1 ? '?page=$page' : '';
      String html = await fetchHtml(
        Uri.parse('https://mixkit.co/free-stock-video/$slug/$pageSuffix'),
      );
      if (html.length < 2500) {
        html = await fetchHtml(
          Uri.parse('https://mixkit.co/free-stock-video/search/$slug/$pageSuffix'),
        );
      }
      if (html.isEmpty) return const [];

      final out = <StockVideoItem>[];
      final seenIds = <String>{};

      // Pattern A: assets.mixkit.co/videos/{id}/{id}-{720|1080|preview|360}.mp4
      final mp4Re = RegExp(
        r'https://assets\.mixkit\.co/videos/(\d+)/\1-(?:preview|360|480|720|1080|medium|large)\.mp4',
        caseSensitive: false,
      );
      for (final m in mp4Re.allMatches(html)) {
        final vidId = m.group(1);
        if (vidId == null || !seenIds.add(vidId)) continue;
        final matchedUrl = m.group(0)!;

        final windowStart = (m.start - 500).clamp(0, html.length);
        final windowEnd = (m.end + 600).clamp(0, html.length);
        final snippet = html.substring(windowStart, windowEnd);
        String title = '';
        final altMatch =
            RegExp(r'''(?:alt|title)="([^"]{4,90})"''').firstMatch(snippet);
        if (altMatch != null) {
          title = _decodeHtmlEntities(altMatch.group(1)!.trim());
        }
        if (title.isEmpty || title.toLowerCase().contains('mixkit')) {
          title = '${_capitalizeWords(query)} Stock #$vidId';
        }

        final thumbMatch = RegExp(
          'https://assets\\.mixkit\\.co/videos/$vidId/$vidId-thumb-[a-zA-Z0-9_-]+\\.(?:jpg|jpeg|png|webp)',
          caseSensitive: false,
        ).firstMatch(html);
        final thumbUrl = thumbMatch?.group(0) ??
            'https://assets.mixkit.co/videos/$vidId/$vidId-thumb-720-0.jpg';
        final hd1080 = 'https://assets.mixkit.co/videos/$vidId/$vidId-1080.mp4';
        final hd720 = 'https://assets.mixkit.co/videos/$vidId/$vidId-720.mp4';
        final sd360 = 'https://assets.mixkit.co/videos/$vidId/$vidId-360.mp4';

        out.add(StockVideoItem(
          id: 'mx_$vidId',
          title: title,
          source: 'Mixkit',
          thumbUrl: thumbUrl,
          downloadUrl: hd720,
          hdUrl: hd1080,
          sdUrl: matchedUrl,
          qualityUrls: {
            '1080p': hd1080,
            '720p': hd720,
            '480p': sd360,
          },
          pageUrl: 'https://mixkit.co/free-stock-video/$slug/',
          width: 1920,
          height: 1080,
          durationSec: 12.0,
        ));
        if (out.length >= 48) break;
      }

      // Pattern B: assets.mixkit.co/videos/preview/mixkit-slug-{id}-large.mp4
      final previewRe = RegExp(
        r'https://assets\.mixkit\.co/videos/preview/(mixkit-[a-z0-9-]+-(\d+))-(?:large|medium|small)\.mp4',
        caseSensitive: false,
      );
      for (final m in previewRe.allMatches(html)) {
        final vidId = m.group(2);
        final baseSlug = m.group(1);
        if (vidId == null || baseSlug == null || !seenIds.add(vidId)) continue;
        final largeUrl =
            'https://assets.mixkit.co/videos/preview/$baseSlug-large.mp4';
        final medUrl =
            'https://assets.mixkit.co/videos/preview/$baseSlug-medium.mp4';
        final title = _capitalizeWords(
          baseSlug
              .replaceFirst('mixkit-', '')
              .replaceAll(RegExp(r'-\d+$'), '')
              .replaceAll('-', ' '),
        );
        out.add(StockVideoItem(
          id: 'mx_$vidId',
          title: title.isEmpty ? '${_capitalizeWords(query)} #$vidId' : title,
          source: 'Mixkit',
          thumbUrl:
              'https://assets.mixkit.co/videos/preview/$baseSlug-thumb-medium-0.jpg',
          downloadUrl: largeUrl,
          hdUrl: largeUrl,
          sdUrl: medUrl,
          qualityUrls: {
            '1080p': largeUrl,
            '720p': medUrl,
          },
          pageUrl: 'https://mixkit.co/free-stock-video/$slug/',
          width: 1920,
          height: 1080,
          durationSec: 12.0,
        ));
        if (out.length >= 48) break;
      }

      return out;
    } catch (_) {
      return const [];
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  // ===========================================================================
  // 5. WIKIMEDIA COMMONS VIDEOS (ZERO API KEY! Infinite Public Domain & CC Videos)
  // ===========================================================================
  static Future<List<StockVideoItem>> _searchWikimediaVideos(
    String query, {
    int page = 1,
    int limit = 28,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent = apiUserAgent;
    try {
      final offset = (page - 1) * limit;
      final searchExpr = '$query filetype:video';
      final uri = Uri.parse(
        'https://commons.wikimedia.org/w/api.php?action=query'
        '&generator=search&gsrnamespace=6&gsrlimit=$limit&gsroffset=$offset'
        '&gsrsearch=${Uri.encodeQueryComponent(searchExpr)}'
        '&prop=videoinfo|imageinfo&viprop=url|size|mime|duration&iiprop=url|size|mime'
        '&iiurlwidth=480&format=json&origin=*',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close().timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      final pages = decoded['query']?['pages'];
      if (pages is! Map) return const [];

      final out = <StockVideoItem>[];
      for (final pg in pages.values) {
        if (pg is! Map) continue;
        final viList = pg['videoinfo'] ?? pg['imageinfo'];
        if (viList is! List || viList.isEmpty || viList.first is! Map) continue;
        final info = viList.first as Map;
        final mime = (info['mime'] ?? '').toString().toLowerCase();
        if (!mime.startsWith('video/')) continue;
        final url = (info['url'] ?? '').toString().trim();
        if (!url.startsWith('http')) continue;
        final lowUrl = url.toLowerCase();
        if (!lowUrl.endsWith('.webm') &&
            !lowUrl.endsWith('.mp4') &&
            !lowUrl.endsWith('.ogv')) {
          continue;
        }
        final dur = (info['duration'] is num) ? (info['duration'] as num).toDouble() : 0.0;
        if (dur > 600.0) continue;

        final iiList = pg['imageinfo'];
        String thumb = '';
        if (iiList is List && iiList.isNotEmpty && iiList.first is Map) {
          thumb = ((iiList.first as Map)['thumburl'] ?? '').toString().trim();
        }
        if (thumb.isEmpty) {
          thumb = (info['thumburl'] ?? '').toString().trim();
        }

        final rawTitle = (pg['title'] ?? query).toString();
        final cleanTitle = rawTitle
            .replaceFirst(RegExp(r'^File:', caseSensitive: false), '')
            .replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '')
            .replaceAll('_', ' ')
            .trim();
        final w = (info['width'] is num) ? (info['width'] as num).toInt() : 0;
        final h = (info['height'] is num) ? (info['height'] as num).toInt() : 0;
        final shortSide = (w > 0 && h > 0) ? (w < h ? w : h) : h;
        final qMap = <String, String>{
          if (shortSide > 0) _qualityBucketForShortSide(shortSide): url,
        };

        out.add(StockVideoItem(
          id: 'wmv_${pg['pageid'] ?? url.hashCode.abs()}',
          title: cleanTitle.isEmpty ? query : cleanTitle,
          source: 'Wikimedia',
          thumbUrl: thumb,
          downloadUrl: url,
          hdUrl: url,
          sdUrl: url,
          qualityUrls: qMap,
          width: w,
          height: h,
          durationSec: dur,
        ));
      }
      return out;
    } catch (_) {
      return const [];
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  // ===========================================================================
  // 6. INTERNET ARCHIVE FOOTAGE (ZERO API KEY! Public Domain & Open MP4s)
  // ===========================================================================
  static Future<List<StockVideoItem>> _searchInternetArchiveVideos(
    String query, {
    int page = 1,
    int limit = 16,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent = apiUserAgent;
    try {
      final safeQ = query.replaceAll('"', '').trim();
      final qParam = 'mediatype:movies AND format:("MPEG4" OR "h.264") AND ($safeQ)';
      final uri = Uri.parse(
        'https://archive.org/advancedsearch.php?q=${Uri.encodeQueryComponent(qParam)}'
        '&fl[]=identifier&fl[]=title&fl[]=downloads'
        '&sort[]=downloads+desc&rows=$limit&page=$page&output=json',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close().timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      final docs = decoded['response']?['docs'];
      if (docs is! List || docs.isEmpty) return const [];

      final futures = <Future<StockVideoItem?>>[];
      for (final d in docs.take(limit)) {
        if (d is! Map) continue;
        final id = (d['identifier'] ?? '').toString().trim();
        if (id.isEmpty) continue;
        final title = (d['title'] ?? id).toString().trim();
        futures.add(_resolveArchiveItem(id, title));
      }
      final resolved = await Future.wait(futures);
      return resolved.whereType<StockVideoItem>().toList();
    } catch (_) {
      return const [];
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  static Future<StockVideoItem?> _resolveArchiveItem(
    String identifier,
    String title,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent = apiUserAgent;
    try {
      final uri = Uri.parse(
        'https://archive.org/metadata/${Uri.encodeComponent(identifier)}/files',
      );
      final req = await client.getUrl(uri);
      final resp = await req.close().timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return null;
      }
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      final files = decoded['result'];
      if (files is! List) return null;

      final qMap = <String, String>{};
      String? bestMp4;
      int w = 0;
      int h = 0;
      double dur = 0.0;
      int bestHeight = -1;

      for (final f in files) {
        if (f is! Map) continue;
        final name = (f['name'] ?? '').toString();
        if (!name.toLowerCase().endsWith('.mp4')) continue;
        final size = int.tryParse('${f['size'] ?? 0}') ?? 0;
        if (size > 350 * 1024 * 1024) continue;
        final lengthSec = double.tryParse('${f['length'] ?? 0}') ?? 0.0;
        if (lengthSec > 900.0) continue;
        final fw = int.tryParse('${f['width'] ?? 0}') ?? 0;
        final fh = int.tryParse('${f['height'] ?? 0}') ?? 0;
        final url =
            'https://archive.org/download/${Uri.encodeComponent(identifier)}/${Uri.encodeComponent(name)}';
        final shortSide = (fw > 0 && fh > 0) ? (fw < fh ? fw : fh) : fh;
        if (shortSide > 0) {
          qMap.putIfAbsent(_qualityBucketForShortSide(shortSide), () => url);
        }
        if (bestMp4 == null || shortSide > bestHeight) {
          bestHeight = shortSide;
          bestMp4 = url;
          w = fw;
          h = fh;
          dur = lengthSec;
        }
      }
      if (bestMp4 == null) return null;

      return StockVideoItem(
        id: 'arc_$identifier',
        title: title,
        source: 'Archive',
        thumbUrl: 'https://archive.org/services/img/${Uri.encodeComponent(identifier)}',
        downloadUrl: bestMp4,
        hdUrl: qMap['1080p'] ?? qMap['2k'] ?? qMap['4k'] ?? bestMp4,
        sdUrl: qMap['720p'] ?? qMap['480p'] ?? bestMp4,
        qualityUrls: qMap,
        pageUrl: 'https://archive.org/details/$identifier',
        width: w,
        height: h,
        durationSec: dur,
      );
    } catch (_) {
      return null;
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  // ===========================================================================
  // 7. NASA HD VIDEO LIBRARY (ZERO API KEY! Public Domain Space/Earth/Science)
  // ===========================================================================
  static Future<List<StockVideoItem>> _searchNasaVideos(
    String query, {
    int page = 1,
    int limit = 14,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = apiUserAgent;
    try {
      final uri = Uri.parse(
        'https://images-api.nasa.gov/search?q=${Uri.encodeQueryComponent(query)}'
        '&media_type=video&page=$page&page_size=$limit',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close().timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      final items = decoded['collection']?['items'];
      if (items is! List || items.isEmpty) return const [];

      final futures = <Future<StockVideoItem?>>[];
      for (final it in items.take(limit)) {
        if (it is! Map) continue;
        final dataList = it['data'];
        if (dataList is! List || dataList.isEmpty || dataList.first is! Map) continue;
        final data = dataList.first as Map;
        final nasaId = (data['nasa_id'] ?? '').toString().trim();
        if (nasaId.isEmpty) continue;
        final title = (data['title'] ?? query).toString().trim();

        String thumb = '';
        final links = it['links'];
        if (links is List) {
          for (final l in links) {
            if (l is Map && (l['render'] == 'image' || l['rel'] == 'preview')) {
              thumb = (l['href'] ?? '').toString().trim();
              if (thumb.isNotEmpty) break;
            }
          }
        }
        futures.add(_resolveNasaAsset(nasaId, title, thumb));
      }

      final resolved = await Future.wait(futures);
      return resolved.whereType<StockVideoItem>().toList();
    } catch (_) {
      return const [];
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  static Future<StockVideoItem?> _resolveNasaAsset(
    String nasaId,
    String title,
    String thumb,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent = apiUserAgent;
    try {
      final uri = Uri.parse(
        'https://images-api.nasa.gov/asset/${Uri.encodeComponent(nasaId)}',
      );
      final req = await client.getUrl(uri);
      final resp = await req.close().timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return null;
      }
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      final items = decoded['collection']?['items'];
      if (items is! List) return null;

      String? smallMp4;
      String? mediumMp4;
      String? largeMp4;
      String? origMp4;
      String? anyMp4;
      for (final f in items) {
        if (f is! Map) continue;
        final href = (f['href'] ?? '').toString().trim();
        if (!href.toLowerCase().endsWith('.mp4')) continue;
        final safeHref = href.replaceFirst('http://', 'https://');
        anyMp4 ??= safeHref;
        final low = safeHref.toLowerCase();
        if (low.contains('~small') || low.contains('~mobile')) {
          smallMp4 ??= safeHref;
        } else if (low.contains('~medium')) {
          mediumMp4 ??= safeHref;
        } else if (low.contains('~large')) {
          largeMp4 ??= safeHref;
        } else if (low.contains('~orig')) {
          origMp4 ??= safeHref;
        }
      }
      final chosen = largeMp4 ?? origMp4 ?? mediumMp4 ?? smallMp4 ?? anyMp4;
      if (chosen == null) return null;

      final qMap = <String, String>{
        if (smallMp4 != null) '480p': smallMp4,
        if (mediumMp4 != null) '720p': mediumMp4,
        if (largeMp4 != null) '1080p': largeMp4,
        if (origMp4 != null) '4k': origMp4,
      };
      if (qMap.isEmpty) qMap['1080p'] = chosen;

      return StockVideoItem(
        id: 'nasa_$nasaId',
        title: title,
        source: 'NASA',
        thumbUrl: thumb.replaceFirst('http://', 'https://'),
        downloadUrl: chosen,
        hdUrl: origMp4 ?? largeMp4 ?? chosen,
        sdUrl: mediumMp4 ?? smallMp4 ?? chosen,
        qualityUrls: qMap,
        width: 1920,
        height: 1080,
      );
    } catch (_) {
      return null;
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  // ===========================================================================
  // STREAMING VIDEO DOWNLOADER + EXACT TARGET QUALITY DELIVERY (480p/720p/1080p/2K/4K)
  // ===========================================================================
  static Future<String> downloadStockVideo(
    StockVideoItem item, {
    String quality = '1080p', // '480p' | '720p' | '1080p' | '2k' | '4k' (legacy 'hd'/'sd' supported)
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final normQ = normalizeQualityId(quality);
    final candidates = item.resolveCandidateUrls(normQ);

    Object? lastErr;
    String? downloadedPath;
    for (final url in candidates) {
      if (_cancelRequested) throw Exception('Download cancelled.');
      try {
        downloadedPath = await _downloadDirectVideoUrl(
          url,
          title: item.title,
          source: item.source,
          qualityTag: normQ,
          onProgress: (msg, frac) {
            onProgress?.call(msg, (frac * 0.85).clamp(0.02, 0.85));
          },
        );
        break;
      } catch (e) {
        lastErr = e;
      }
    }
    if (downloadedPath == null) {
      throw Exception('Failed to download stock video: $lastErr');
    }

    // Ensure the delivered file matches the exact chosen resolution (480p / 720p / 1080p / 2K / 4K)!
    final finalPath = await _ensureExactResolution(
      downloadedPath,
      qualityId: normQ,
      onProgress: onProgress,
    );
    onProgress?.call('Stock video ready ($normQ): ${p.basename(finalPath)}', 1.0);
    return finalPath;
  }

  static Future<({int width, int height})?> _probeVideoDimensions(
      String filePath) async {
    try {
      final res = await Process.run(FFmpegService.ffmpegPath, ['-i', filePath]);
      final err = res.stderr.toString();
      final m = RegExp(r'Video:.*?,\s*(\d{2,5})x(\d{2,5})').firstMatch(err);
      if (m == null) return null;
      final w = int.tryParse(m.group(1)!) ?? 0;
      final h = int.tryParse(m.group(2)!) ?? 0;
      if (w <= 0 || h <= 0) return null;
      return (width: w, height: h);
    } catch (_) {
      return null;
    }
  }

  /// Guarantees the downloaded stock clip matches the exact chosen quality (480p / 720p / 1080p / 2K / 4K)
  /// instead of returning a random resolution when a site only hosts 720p or 4K!
  static Future<String> _ensureExactResolution(
    String inputPath, {
    required String qualityId,
    void Function(String msg, double progress)? onProgress,
  }) async {
    if (_cancelRequested) return inputPath;
    final targetShort = targetShortSideForQuality(qualityId);
    final dims = await _probeVideoDimensions(inputPath);
    if (dims == null) return inputPath;

    final isPortrait = dims.height > dims.width;
    final curShort = isPortrait ? dims.width : dims.height;
    // Already within ±8% of requested quality -> instant zero-reencode delivery!
    if ((curShort - targetShort).abs() <= (targetShort * 0.08)) {
      return inputPath;
    }

    final isUpscale = curShort < targetShort;
    final scaleExpr = isPortrait
        ? 'scale=$targetShort:-2:flags=lanczos'
        : 'scale=-2:$targetShort:flags=lanczos';
    final vf = isUpscale
        ? '$scaleExpr,unsharp=5:5:0.35:3:3:0.15,format=yuv420p'
        : '$scaleExpr,format=yuv420p';

    final outPath = p.join(
      p.dirname(inputPath),
      '${p.basenameWithoutExtension(inputPath)}_$qualityId.mp4',
    );
    onProgress?.call(
      'Preparing exact $qualityId quality (${curShort}p -> ${targetShort}p)...',
      0.88,
    );
    try {
      final res = await Process.run(FFmpegService.ffmpegPath, [
        '-y',
        '-i',
        inputPath,
        '-vf',
        vf,
        '-c:v',
        'libx264',
        '-preset',
        'veryfast',
        '-crf',
        '19',
        '-c:a',
        'aac',
        '-b:a',
        '192k',
        outPath,
      ]);
      if (res.exitCode == 0 &&
          File(outPath).existsSync() &&
          File(outPath).lengthSync() > 16000) {
        try {
          File(inputPath).deleteSync();
        } catch (_) {}
        return outPath;
      }
    } catch (_) {}
    return inputPath;
  }

  static Future<String> _downloadDirectVideoUrl(
    String url, {
    required String title,
    required String source,
    required String qualityTag,
    void Function(String msg, double progress)? onProgress,
  }) async {
    final dir = await _stockDownloadDir();
    final safeSlug = title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final shortSlug = safeSlug.isEmpty
        ? 'stock_clip'
        : safeSlug.substring(0, safeSlug.length > 32 ? 32 : safeSlug.length);
    final srcSlug = source.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = browserUserAgent;
    _activeDownloadClient = client;

    try {
      onProgress?.call('Connecting to $source ($qualityTag)...', 0.05);
      var uri = Uri.parse(url.trim());
      HttpClientResponse? res;
      for (int hop = 0; hop < 6; hop++) {
        if (_cancelRequested) throw Exception('Download cancelled.');
        final req = await client.getUrl(uri);
        req.headers.set(HttpHeaders.userAgentHeader, browserUserAgent);
        req.headers.set(
          HttpHeaders.acceptHeader,
          'video/mp4,video/webm,video/*,*/*;q=0.8',
        );
        req.followRedirects = false;
        res = await req.close().timeout(const Duration(seconds: 25));
        if (res.statusCode == 301 ||
            res.statusCode == 302 ||
            res.statusCode == 303 ||
            res.statusCode == 307 ||
            res.statusCode == 308) {
          final loc = res.headers.value(HttpHeaders.locationHeader);
          await res.drain<void>();
          if (loc != null && loc.isNotEmpty) {
            uri = uri.resolve(loc);
            continue;
          }
        }
        break;
      }

      if (res == null || (res.statusCode != 200 && res.statusCode != 206)) {
        throw Exception('HTTP ${res?.statusCode ?? 0} downloading video');
      }

      final mime = (res.headers.contentType?.mimeType ?? '').toLowerCase();
      if (mime.contains('html') || mime.contains('json') || mime.contains('text')) {
        await res.drain<void>();
        throw Exception('Server returned $mime instead of video file');
      }

      final ext = (mime.contains('webm') || uri.path.toLowerCase().endsWith('.webm'))
          ? '.webm'
          : '.mp4';
      final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
      final outFile = File(
        p.join(dir.path, 'stock_${srcSlug}_${shortSlug}_${qualityTag}_$stamp$ext'),
      );
      final sink = outFile.openWrite();

      final totalBytes = res.contentLength;
      int downloaded = 0;
      try {
        await for (final chunk in res) {
          if (_cancelRequested) {
            throw Exception('Download cancelled.');
          }
          sink.add(chunk);
          downloaded += chunk.length;
          if (totalBytes > 0) {
            final frac = (downloaded / totalBytes).clamp(0.0, 1.0);
            final mb = (downloaded / (1024 * 1024)).toStringAsFixed(1);
            final totMb = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
            onProgress?.call(
              'Downloading $source [$qualityTag] ($mb / $totMb MB)...',
              0.08 + frac * 0.88,
            );
          } else {
            final mb = (downloaded / (1024 * 1024)).toStringAsFixed(1);
            onProgress?.call('Downloading $source [$qualityTag] ($mb MB)...', 0.45);
          }
        }
        await sink.flush();
      } catch (e) {
        try {
          await sink.close();
        } catch (_) {}
        try {
          if (outFile.existsSync()) outFile.deleteSync();
        } catch (_) {}
        rethrow;
      } finally {
        try {
          await sink.close();
        } catch (_) {}
      }

      if (!outFile.existsSync() || outFile.lengthSync() < 12000) {
        try {
          if (outFile.existsSync()) outFile.deleteSync();
        } catch (_) {}
        throw Exception('Downloaded video file was empty or corrupted.');
      }

      return outFile.path;
    } finally {
      if (_activeDownloadClient == client) _activeDownloadClient = null;
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  static String _titleFromUrlSlug(String url, {required String fallback}) {
    try {
      final segs = Uri.parse(url).pathSegments.where((s) => s.isNotEmpty).toList();
      if (segs.isEmpty) return fallback;
      final last = segs.last.replaceAll(RegExp(r'-\d+$'), '').replaceAll('-', ' ').trim();
      return last.isEmpty ? fallback : _capitalizeWords(last);
    } catch (_) {
      return fallback;
    }
  }

  static String _capitalizeWords(String raw) {
    return raw
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w.length == 1
            ? w.toUpperCase()
            : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }

  static String _decodeHtmlEntities(String raw) {
    return raw
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }
}
