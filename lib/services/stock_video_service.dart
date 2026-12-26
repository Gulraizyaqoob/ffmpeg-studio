import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;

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
    this.pageUrl,
    this.width = 0,
    this.height = 0,
    this.durationSec = 0.0,
    this.author = '',
  });

  String get resolutionLabel {
    final h = height > 0 ? height : (width >= 1920 ? 1080 : (width >= 1280 ? 720 : 0));
    if (h >= 2160) return '4K';
    if (h >= 1440) return '2K';
    if (h >= 1080) return '1080p';
    if (h >= 720) return '720p';
    if (h > 0) return '${h}p';
    return 'HD';
  }

  String get durationLabel {
    if (durationSec <= 0.1) return 'CLIP';
    final total = durationSec.round();
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  bool get isPortrait => height > width && width > 0;

  String resolveUrlForQuality(String quality) {
    if (quality == 'sd' && sdUrl != null && sdUrl!.startsWith('http')) {
      return sdUrl!;
    }
    if (quality == 'hd' && hdUrl != null && hdUrl!.startsWith('http')) {
      return hdUrl!;
    }
    return downloadUrl;
  }
}

/// Multi-Site Free Stock Video Search & Download Service for both UI (Video Tab) and AI Agent.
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

  /// Searches all enabled stock video sites in parallel and interleaves results cleanly.
  static Future<List<StockVideoItem>> searchVideos({
    required String query,
    String source = 'all', // all | mixkit | pexels | pixabay | coverr | wikimedia | archive | nasa
    String orientation = 'all', // all | landscape | portrait
    int page = 1,
    int limitPerSource = 14,
  }) async {
    StockVideoKeys.ensureLoaded(forceReload: true);
    final cleanQ = query.trim();
    if (cleanQ.isEmpty) return const [];

    final src = source.trim().toLowerCase();
    final futures = <Future<List<StockVideoItem>>>[];

    if ((src == 'all' || src == 'pexels') &&
        StockVideoKeys.pexelsKey.isNotEmpty) {
      futures.add(_searchPexels(
        cleanQ,
        StockVideoKeys.pexelsKey,
        orientation: orientation,
        page: page,
        perPage: limitPerSource,
      ));
    }
    if ((src == 'all' || src == 'pixabay') &&
        StockVideoKeys.pixabayKey.isNotEmpty) {
      futures.add(_searchPixabay(
        cleanQ,
        StockVideoKeys.pixabayKey,
        page: page,
        perPage: limitPerSource,
      ));
    }
    if ((src == 'all' || src == 'coverr') &&
        StockVideoKeys.coverrKey.isNotEmpty) {
      futures.add(_searchCoverr(
        cleanQ,
        StockVideoKeys.coverrKey,
        page: page,
        perPage: limitPerSource,
      ));
    }
    if (src == 'all' || src == 'mixkit') {
      futures.add(_searchMixkit(cleanQ, page: page));
    }
    if (src == 'all' || src == 'wikimedia') {
      futures.add(_searchWikimediaVideos(
        cleanQ,
        page: page,
        limit: limitPerSource,
      ));
    }
    if (src == 'all' || src == 'archive') {
      futures.add(_searchInternetArchiveVideos(
        cleanQ,
        page: page,
        limit: (limitPerSource / 2).ceil().clamp(4, 10),
      ));
    }
    if (src == 'nasa' ||
        (src == 'all' && _looksLikeSpaceOrScienceQuery(cleanQ))) {
      futures.add(_searchNasaVideos(cleanQ, page: page, limit: 8));
    } else if (src == 'all' && page == 1) {
      // Include a few NASA HD clips when searching general nature/earth/sky/science topics too
      futures.add(_searchNasaVideos(cleanQ, page: 1, limit: 4));
    }

    if (futures.isEmpty) return const [];

    final batches = await Future.wait(
      futures.map((f) => f.catchError((_) => const <StockVideoItem>[])),
    );

    final merged = <StockVideoItem>[];
    final seen = <String>{};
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
          merged.add(item);
        }
      }
    }

    // Fallback to single core keyword if multi-word query returned very few items
    if (page == 1 && merged.length < 3 && cleanQ.contains(' ')) {
      final words = cleanQ
          .split(RegExp(r'\s+'))
          .where((w) => w.length >= 3)
          .toList();
      if (words.isNotEmpty) {
        final extra = await searchVideos(
          query: words.first,
          source: source,
          orientation: orientation,
          page: 1,
          limitPerSource: 8,
        );
        for (final it in extra) {
          if (seen.add(it.downloadUrl)) merged.add(it);
        }
      }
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
  // 1. PEXELS VIDEO API (Free Key — HD/4K Royalty-Free MP4)
  // ===========================================================================
  static Future<List<StockVideoItem>> _searchPexels(
    String query,
    String apiKey, {
    String orientation = 'all',
    int page = 1,
    int perPage = 15,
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
        String? hdLink;
        String? sdLink;
        int bestW = (v['width'] is num) ? (v['width'] as num).toInt() : 0;
        int bestH = (v['height'] is num) ? (v['height'] as num).toInt() : 0;
        int bestHdScore = -1;

        for (final f in files) {
          if (f is! Map) continue;
          final link = (f['link'] ?? '').toString().trim();
          final fileType = (f['file_type'] ?? '').toString().toLowerCase();
          if (!link.startsWith('http') || !fileType.contains('mp4')) continue;
          final w = (f['width'] is num) ? (f['width'] as num).toInt() : 0;
          final h = (f['height'] is num) ? (f['height'] as num).toInt() : 0;
          final qLabel = (f['quality'] ?? '').toString().toLowerCase();

          if (qLabel == 'sd' || (h > 0 && h <= 720)) {
            sdLink ??= link;
          }
          // Prefer crisp 1080p HD (avoid giant multi-hundred-MB 4K raw files unless nothing else)
          final isIdealHd = h >= 720 && h <= 1920;
          final score = isIdealHd ? (10000 + h) : h;
          if (score > bestHdScore) {
            bestHdScore = score;
            hdLink = link;
            if (w > 0 && h > 0) {
              bestW = w;
              bestH = h;
            }
          }
        }
        final primary = hdLink ?? sdLink ?? '';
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
          hdUrl: hdLink ?? primary,
          sdUrl: sdLink ?? primary,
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
  // 2. PIXABAY VIDEO API (Free Key — Huge HD Royalty-Free MP4 Pool)
  // ===========================================================================
  static Future<List<StockVideoItem>> _searchPixabay(
    String query,
    String apiKey, {
    int page = 1,
    int perPage = 15,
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
        final large = vids['large'] is Map ? vids['large'] as Map : const {};
        final medium = vids['medium'] is Map ? vids['medium'] as Map : const {};
        final small = vids['small'] is Map ? vids['small'] as Map : const {};

        final hdUrl = (medium['url'] ?? large['url'] ?? small['url'] ?? '').toString().trim();
        final sdUrl = (small['url'] ?? medium['url'] ?? hdUrl).toString().trim();
        if (!hdUrl.startsWith('http')) continue;

        final chosenMeta = (medium['url'] ?? '').toString().isNotEmpty
            ? medium
            : ((large['url'] ?? '').toString().isNotEmpty ? large : small);
        final w = (chosenMeta['width'] is num) ? (chosenMeta['width'] as num).toInt() : 1280;
        final ht = (chosenMeta['height'] is num) ? (chosenMeta['height'] as num).toInt() : 720;
        final thumb = (chosenMeta['thumbnail'] ??
                small['thumbnail'] ??
                medium['thumbnail'] ??
                large['thumbnail'] ??
                '')
            .toString()
            .trim();

        final tags = (h['tags'] ?? query).toString().trim();
        out.add(StockVideoItem(
          id: 'pbv_${h['id']}',
          title: tags.isEmpty ? 'Pixabay $query' : tags,
          source: 'Pixabay',
          thumbUrl: thumb,
          downloadUrl: hdUrl,
          hdUrl: (large['url'] ?? hdUrl).toString().trim().isNotEmpty
              ? (large['url'] ?? hdUrl).toString().trim()
              : hdUrl,
          sdUrl: sdUrl,
          pageUrl: (h['pageURL'] ?? '').toString(),
          width: w,
          height: ht,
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
    int perPage = 15,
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
        final thumb = (h['thumbnail'] ?? h['poster'] ?? '').toString().trim();
        out.add(StockVideoItem(
          id: 'cov_${h['id']}',
          title: (h['title'] ?? query).toString().trim(),
          source: 'Coverr',
          thumbUrl: thumb,
          downloadUrl: hd,
          hdUrl: hd,
          sdUrl: sd,
          width: (h['max_width'] is num) ? (h['max_width'] as num).toInt() : 1920,
          height: (h['max_height'] is num) ? (h['max_height'] as num).toInt() : 1080,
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
  // 4. MIXKIT FREE STOCK VIDEOS (ZERO API KEY! Royalty-Free HD MP4 B-Roll)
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

      final pageSuffix = page > 1 ? '?page=$page' : '';
      final uri = Uri.parse('https://mixkit.co/free-stock-video/$slug/$pageSuffix');
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml,*/*');
      req.headers.set(HttpHeaders.acceptLanguageHeader, 'en-US,en;q=0.9');
      final resp = await req.close().timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final html = await resp.transform(utf8.decoder).join();

      // Extract direct assets.mixkit.co/videos/...mp4 URLs from item cards
      final mp4Re = RegExp(
        r'https://assets\.mixkit\.co/videos/(\d+)/\1-(?:preview|720|1080)\.mp4',
        caseSensitive: false,
      );
      final out = <StockVideoItem>[];
      final seenIds = <String>{};

      for (final m in mp4Re.allMatches(html)) {
        final vidId = m.group(1);
        if (vidId == null || !seenIds.add(vidId)) continue;
        final matchedUrl = m.group(0)!;

        // Try to find nearby title text around the match
        final windowStart = (m.start - 500).clamp(0, html.length);
        final windowEnd = (m.end + 600).clamp(0, html.length);
        final snippet = html.substring(windowStart, windowEnd);
        String title = '';
        final altMatch = RegExp(r'''(?:alt|title)="([^"]{4,90})"''')
            .firstMatch(snippet);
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
        final hd720 = 'https://assets.mixkit.co/videos/$vidId/$vidId-720.mp4';

        out.add(StockVideoItem(
          id: 'mx_$vidId',
          title: title,
          source: 'Mixkit',
          thumbUrl: thumbUrl,
          downloadUrl: hd720,
          hdUrl: hd720,
          sdUrl: matchedUrl,
          pageUrl: 'https://mixkit.co/free-stock-video/$slug/',
          width: 1280,
          height: 720,
          durationSec: 12.0,
        ));
        if (out.length >= 16) break;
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
  // 5. WIKIMEDIA COMMONS VIDEOS (ZERO API KEY! Public Domain & CC Videos)
  // ===========================================================================
  static Future<List<StockVideoItem>> _searchWikimediaVideos(
    String query, {
    int page = 1,
    int limit = 14,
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
        // Skip multi-hour feature films in stock B-roll search
        if (dur > 300.0) continue;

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

        out.add(StockVideoItem(
          id: 'wmv_${pg['pageid'] ?? url.hashCode.abs()}',
          title: cleanTitle.isEmpty ? query : cleanTitle,
          source: 'Wikimedia',
          thumbUrl: thumb,
          downloadUrl: url,
          hdUrl: url,
          sdUrl: url,
          width: (info['width'] is num) ? (info['width'] as num).toInt() : 0,
          height: (info['height'] is num) ? (info['height'] as num).toInt() : 0,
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
    int limit = 8,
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

      String? bestMp4;
      int w = 0;
      int h = 0;
      double dur = 0.0;
      int bestSize = 1 << 60;

      for (final f in files) {
        if (f is! Map) continue;
        final name = (f['name'] ?? '').toString();
        if (!name.toLowerCase().endsWith('.mp4')) continue;
        final size = int.tryParse('${f['size'] ?? 0}') ?? 0;
        // Prefer reasonable stock clip sizes (< 120MB)
        if (size > 120 * 1024 * 1024) continue;
        final lengthSec = double.tryParse('${f['length'] ?? 0}') ?? 0.0;
        if (lengthSec > 600.0) continue;
        if (bestMp4 == null || (size > 200000 && size < bestSize)) {
          bestSize = size > 0 ? size : bestSize;
          bestMp4 =
              'https://archive.org/download/${Uri.encodeComponent(identifier)}/${Uri.encodeComponent(name)}';
          w = int.tryParse('${f['width'] ?? 0}') ?? 0;
          h = int.tryParse('${f['height'] ?? 0}') ?? 0;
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
        hdUrl: bestMp4,
        sdUrl: bestMp4,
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
    int limit = 8,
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

      String? mediumMp4;
      String? origMp4;
      String? anyMp4;
      for (final f in items) {
        if (f is! Map) continue;
        final href = (f['href'] ?? '').toString().trim();
        if (!href.toLowerCase().endsWith('.mp4')) continue;
        final safeHref = href.replaceFirst('http://', 'https://');
        anyMp4 ??= safeHref;
        final low = safeHref.toLowerCase();
        if (low.contains('~medium') || low.contains('~small') || low.contains('~mobile')) {
          mediumMp4 ??= safeHref;
        } else if (low.contains('~orig') || low.contains('~large')) {
          origMp4 ??= safeHref;
        }
      }
      final chosen = mediumMp4 ?? origMp4 ?? anyMp4;
      if (chosen == null) return null;

      return StockVideoItem(
        id: 'nasa_$nasaId',
        title: title,
        source: 'NASA',
        thumbUrl: thumb.replaceFirst('http://', 'https://'),
        downloadUrl: chosen,
        hdUrl: origMp4 ?? chosen,
        sdUrl: mediumMp4 ?? chosen,
        width: 1280,
        height: 720,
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
  // STREAMING VIDEO DOWNLOADER (With Live Progress & Redirect Support)
  // ===========================================================================
  static Future<String> downloadStockVideo(
    StockVideoItem item, {
    String quality = 'hd', // 'hd' | 'sd'
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final primaryUrl = item.resolveUrlForQuality(quality);
    final candidates = <String>[
      primaryUrl,
      if (item.sdUrl != null && item.sdUrl != primaryUrl) item.sdUrl!,
      if (item.downloadUrl != primaryUrl) item.downloadUrl,
    ];

    Object? lastErr;
    for (final url in candidates) {
      if (_cancelRequested) throw Exception('Download cancelled.');
      try {
        return await _downloadDirectVideoUrl(
          url,
          title: item.title,
          source: item.source,
          onProgress: onProgress,
        );
      } catch (e) {
        lastErr = e;
      }
    }
    throw Exception('Failed to download stock video: $lastErr');
  }

  static Future<String> _downloadDirectVideoUrl(
    String url, {
    required String title,
    required String source,
    void Function(String msg, double progress)? onProgress,
  }) async {
    final dir = await _stockDownloadDir();
    final safeSlug = title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final shortSlug =
        safeSlug.isEmpty ? 'stock_clip' : safeSlug.substring(0, safeSlug.length > 32 ? 32 : safeSlug.length);
    final srcSlug = source.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..userAgent = browserUserAgent;
    _activeDownloadClient = client;

    try {
      onProgress?.call('Connecting to $source...', 0.05);
      var uri = Uri.parse(url.trim());
      HttpClientResponse? res;
      for (int hop = 0; hop < 6; hop++) {
        if (_cancelRequested) throw Exception('Download cancelled.');
        final req = await client.getUrl(uri);
        req.headers.set(HttpHeaders.userAgentHeader, browserUserAgent);
        req.headers.set(HttpHeaders.acceptHeader, 'video/mp4,video/webm,video/*,*/*;q=0.8');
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
      final outFile = File(p.join(dir.path, 'stock_${srcSlug}_${shortSlug}_$stamp$ext'));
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
              'Downloading $source ($mb / $totMb MB)...',
              0.08 + frac * 0.88,
            );
          } else {
            final mb = (downloaded / (1024 * 1024)).toStringAsFixed(1);
            onProgress?.call('Downloading $source ($mb MB)...', 0.45);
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

      onProgress?.call('Stock video ready: ${p.basename(outFile.path)}', 1.0);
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
