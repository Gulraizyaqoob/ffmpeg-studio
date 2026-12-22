// Image Studio Pro — Free Stock Photos, PNGs & Icons Panel (Latest Verified Release)
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

// =============================================================================
// 1. PERSISTENT OPTIONAL API KEYS STORAGE (Pexels & Pixabay — Optional!)
//    Openverse, Wikimedia Commons & Iconify (200k+ Icons) work with ZERO keys!
// =============================================================================
class StockMediaKeys {
  static String pexelsKey = '';
  static String pixabayKey = '';
  static bool _loaded = false;

  static File get _file {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(appData, 'FFmpegStudioPro'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File(p.join(dir.path, 'stock_media_keys.json'));
  }

  static void ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = _file;
      if (!f.existsSync()) return;
      final j = jsonDecode(f.readAsStringSync());
      if (j is Map) {
        pexelsKey = (j['pexelsKey'] ?? '').toString().trim();
        pixabayKey = (j['pixabayKey'] ?? '').toString().trim();
      }
    } catch (_) {}
  }

  static void save() {
    try {
      _file.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'pexelsKey': pexelsKey.trim(),
          'pixabayKey': pixabayKey.trim(),
        }),
        flush: true,
      );
    } catch (_) {}
  }
}

// =============================================================================
// 2. STOCK MEDIA ITEM MODEL
// =============================================================================
class StockMediaItem {
  final String id;
  final String title;
  final String source; // 'Pexels' | 'Pixabay' | 'Openverse' | 'Wikimedia' | 'Iconify'
  final String thumbUrl;
  final String downloadUrl;
  final int width;
  final int height;
  final bool isTransparentPng;
  final bool isIconifyIcon;
  final String? iconifyId; // e.g. 'mdi:rocket-launch'

  const StockMediaItem({
    required this.id,
    required this.title,
    required this.source,
    required this.thumbUrl,
    required this.downloadUrl,
    this.width = 0,
    this.height = 0,
    this.isTransparentPng = false,
    this.isIconifyIcon = false,
    this.iconifyId,
  });
}

// =============================================================================
// 3. PURE-DART SVG-TO-PNG ICON RASTERIZER FOR ICONIFY (200,000+ FREE ICONS!)
//    Zero external Flutter packages — renders crisp 512x512 transparent PNGs!
// =============================================================================
class PsSvgIconRenderer {
  static final Map<String, ({String body, double w, double h})> _svgJsonCache =
      {};

  static Future<({String body, double w, double h})?> fetchIconifySvgData(
    String iconId,
  ) async {
    if (_svgJsonCache.containsKey(iconId)) return _svgJsonCache[iconId];
    final parts = iconId.split(':');
    if (parts.length != 2) return null;
    final prefix = Uri.encodeComponent(parts[0]);
    final name = Uri.encodeComponent(parts[1]);

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent = 'FFmpegStudioPro/2.0';
    try {
      final uri = Uri.parse(
        'https://api.iconify.design/$prefix.json?icons=$name',
      );
      final req = await client.getUrl(uri);
      final resp = await req.close();
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return null;
      }
      final raw = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final icons = decoded['icons'];
      if (icons is! Map) return null;
      final entry = icons[parts[1]];
      if (entry is! Map) return null;
      final body = (entry['body'] ?? '').toString();
      if (body.isEmpty) return null;
      final w = ((entry['width'] ?? decoded['width'] ?? 24) as num).toDouble();
      final h = ((entry['height'] ?? decoded['height'] ?? 24) as num).toDouble();
      final result = (body: body, w: math.max(1.0, w), h: math.max(1.0, h));
      _svgJsonCache[iconId] = result;
      return result;
    } catch (_) {
      return null;
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  /// Renders an Iconify icon body into transparent PNG bytes of [sizePx]×[sizePx].
  /// If [tintColor] is null, preserves original icon colors (falls back to white for `currentColor`).
  static Future<Uint8List?> renderIconToPngBytes({
    required String iconId,
    int sizePx = 512,
    Color? tintColor,
  }) async {
    final data = await fetchIconifySvgData(iconId);
    if (data == null) return null;

    final sz = sizePx.clamp(32, 1024);
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec, Rect.fromLTWH(0, 0, sz.toDouble(), sz.toDouble()));

    final pad = sz * 0.08;
    final availW = sz - pad * 2;
    final availH = sz - pad * 2;
    final scale = math.min(availW / data.w, availH / data.h);
    final ox = (sz - data.w * scale) * 0.5;
    final oy = (sz - data.h * scale) * 0.5;

    canvas.save();
    canvas.translate(ox, oy);
    canvas.scale(scale, scale);

    _paintSvgBody(canvas, data.body, tintColor ?? const Color(0xFFFFFFFF),
        forceTint: tintColor != null);

    canvas.restore();
    final pic = rec.endRecording();
    final img = await pic.toImage(sz, sz);
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    pic.dispose();
    return bd?.buffer.asUint8List();
  }

  static void _paintSvgBody(
    Canvas canvas,
    String body,
    Color defaultColor, {
    required bool forceTint,
  }) {
    // Parse inherited <g ...> attributes cleanly by scanning open/close <g> and shape tags in order
    final tagRe = RegExp(
      r'<(/?)(g|path|circle|rect|ellipse|line|polyline|polygon)\b([^>]*)>',
      caseSensitive: false,
    );
    final stack = <Map<String, String>>[
      {'fill': 'currentColor', 'stroke': 'none', 'stroke-width': '1'},
    ];

    for (final m in tagRe.allMatches(body)) {
      final isClose = m.group(1) == '/';
      final tag = m.group(2)!.toLowerCase();
      final attrStr = m.group(3) ?? '';

      if (tag == 'g') {
        if (isClose) {
          if (stack.length > 1) stack.removeLast();
        } else {
          final merged = Map<String, String>.from(stack.last);
          merged.addAll(_parseAttrs(attrStr));
          stack.add(merged);
          if (attrStr.trim().endsWith('/')) {
            if (stack.length > 1) stack.removeLast();
          }
        }
        continue;
      }
      if (isClose) continue;

      final attrs = Map<String, String>.from(stack.last)
        ..addAll(_parseAttrs(attrStr));

      Path? shapePath;
      if (tag == 'path') {
        final d = attrs['d'] ?? '';
        if (d.isNotEmpty) shapePath = _parseSvgPathData(d);
      } else if (tag == 'circle') {
        final cx = _dbl(attrs['cx'], 0);
        final cy = _dbl(attrs['cy'], 0);
        final r = _dbl(attrs['r'], 0);
        if (r > 0) {
          shapePath = Path()
            ..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));
        }
      } else if (tag == 'ellipse') {
        final cx = _dbl(attrs['cx'], 0);
        final cy = _dbl(attrs['cy'], 0);
        final rx = _dbl(attrs['rx'], 0);
        final ry = _dbl(attrs['ry'], 0);
        if (rx > 0 && ry > 0) {
          shapePath = Path()
            ..addOval(Rect.fromCenter(
                center: Offset(cx, cy), width: rx * 2, height: ry * 2));
        }
      } else if (tag == 'rect') {
        final x = _dbl(attrs['x'], 0);
        final y = _dbl(attrs['y'], 0);
        final w = _dbl(attrs['width'], 0);
        final h = _dbl(attrs['height'], 0);
        final rx = _dbl(attrs['rx'], _dbl(attrs['ry'], 0));
        final ry = _dbl(attrs['ry'], rx);
        if (w > 0 && h > 0) {
          shapePath = Path()
            ..addRRect(RRect.fromRectXY(Rect.fromLTWH(x, y, w, h), rx, ry));
        }
      } else if (tag == 'line') {
        final x1 = _dbl(attrs['x1'], 0);
        final y1 = _dbl(attrs['y1'], 0);
        final x2 = _dbl(attrs['x2'], 0);
        final y2 = _dbl(attrs['y2'], 0);
        shapePath = Path()
          ..moveTo(x1, y1)
          ..lineTo(x2, y2);
      } else if (tag == 'polyline' || tag == 'polygon') {
        final pts = _parsePointList(attrs['points'] ?? '');
        if (pts.length >= 2) {
          shapePath = Path()..addPolygon(pts, tag == 'polygon');
        }
      }
      if (shapePath == null) continue;

      final fillRule = (attrs['fill-rule'] ?? '').toLowerCase();
      if (fillRule == 'evenodd') {
        shapePath.fillType = PathFillType.evenOdd;
      }

      final opacity = _dbl(attrs['opacity'], 1.0).clamp(0.0, 1.0);
      final fillAttr = (attrs['fill'] ?? 'currentColor').trim();
      final strokeAttr = (attrs['stroke'] ?? 'none').trim();

      if (fillAttr.toLowerCase() != 'none' && tag != 'line') {
        final fc = _resolveColor(fillAttr, defaultColor, forceTint: forceTint);
        if (fc != null) {
          final fo = (_dbl(attrs['fill-opacity'], 1.0) * opacity).clamp(0.0, 1.0);
          canvas.drawPath(
            shapePath,
            Paint()
              ..style = PaintingStyle.fill
              ..color = fc.withOpacity((fc.opacity * fo).clamp(0.0, 1.0))
              ..isAntiAlias = true,
          );
        }
      }

      if (strokeAttr.toLowerCase() != 'none') {
        final sc = _resolveColor(strokeAttr, defaultColor, forceTint: forceTint);
        if (sc != null) {
          final so =
              (_dbl(attrs['stroke-opacity'], 1.0) * opacity).clamp(0.0, 1.0);
          final sw = _dbl(attrs['stroke-width'], 1.5).clamp(0.1, 20.0);
          final cap = (attrs['stroke-linecap'] ?? 'round').toLowerCase();
          final join = (attrs['stroke-linejoin'] ?? 'round').toLowerCase();
          canvas.drawPath(
            shapePath,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = sw
              ..strokeCap = cap == 'butt'
                  ? StrokeCap.butt
                  : (cap == 'square' ? StrokeCap.square : StrokeCap.round)
              ..strokeJoin = join == 'miter'
                  ? StrokeJoin.miter
                  : (join == 'bevel' ? StrokeJoin.bevel : StrokeJoin.round)
              ..color = sc.withOpacity((sc.opacity * so).clamp(0.0, 1.0))
              ..isAntiAlias = true,
          );
        }
      }
    }
  }

  static Map<String, String> _parseAttrs(String s) {
    final out = <String, String>{};
    final re = RegExp(r'([a-zA-Z0-9_\-:]+)\s*=\s*"([^"]*)"');
    for (final m in re.allMatches(s)) {
      out[m.group(1)!.toLowerCase()] = m.group(2)!;
    }
    return out;
  }

  static Color? _resolveColor(
    String raw,
    Color defaultColor, {
    required bool forceTint,
  }) {
    final v = raw.trim().toLowerCase();
    if (v.isEmpty || v == 'none' || v == 'transparent') return null;
    if (v == 'currentcolor' || forceTint) return defaultColor;
    if (v.startsWith('#')) {
      var h = v.substring(1);
      if (h.length == 3) {
        h = '${h[0]}${h[0]}${h[1]}${h[1]}${h[2]}${h[2]}';
      }
      if (h.length == 6) {
        final n = int.tryParse('FF$h', radix: 16);
        if (n != null) return Color(n);
      } else if (h.length == 8) {
        final n = int.tryParse(h, radix: 16);
        if (n != null) return Color(n);
      }
    }
    if (v == 'white') return Colors.white;
    if (v == 'black') return Colors.black;
    if (v == 'red') return Colors.red;
    if (v == 'blue') return Colors.blue;
    if (v == 'green') return Colors.green;
    if (v == 'yellow') return Colors.yellow;
    return defaultColor;
  }

  static double _dbl(String? s, double fb) =>
      s == null ? fb : (double.tryParse(s.trim()) ?? fb);

  static List<Offset> _parsePointList(String raw) {
    final nums = RegExp(r'[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?')
        .allMatches(raw)
        .map((m) => double.tryParse(m.group(0)!) ?? 0.0)
        .toList();
    final pts = <Offset>[];
    for (int i = 0; i + 1 < nums.length; i += 2) {
      pts.add(Offset(nums[i], nums[i + 1]));
    }
    return pts;
  }

  /// Complete SVG Path `d` parser supporting M, L, H, V, C, S, Q, T, A, Z (absolute & relative!)
  static Path _parseSvgPathData(String d) {
    final path = Path();
    final tokens = <String>[];
    final re = RegExp(
      r'([a-zA-Z])|([-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?)',
    );
    for (final m in re.allMatches(d)) {
      tokens.add(m.group(0)!);
    }

    int i = 0;
    String cmd = '';
    double cx = 0, cy = 0;
    double sx = 0, sy = 0;
    double lastCtrlX = 0, lastCtrlY = 0;
    String lastCmd = '';

    bool isLetter(String t) =>
        t.length == 1 && RegExp(r'[a-zA-Z]').hasMatch(t);

    double nextNum() {
      if (i >= tokens.length) return 0.0;
      return double.tryParse(tokens[i++]) ?? 0.0;
    }

    while (i < tokens.length) {
      if (isLetter(tokens[i])) {
        cmd = tokens[i++];
      } else if (cmd.isEmpty) {
        i++;
        continue;
      }

      switch (cmd) {
        case 'M':
        case 'm':
          final x = nextNum() + (cmd == 'm' ? cx : 0);
          final y = nextNum() + (cmd == 'm' ? cy : 0);
          path.moveTo(x, y);
          cx = sx = x;
          cy = sy = y;
          cmd = cmd == 'm' ? 'l' : 'L';
          lastCmd = 'M';
          break;
        case 'L':
        case 'l':
          final x = nextNum() + (cmd == 'l' ? cx : 0);
          final y = nextNum() + (cmd == 'l' ? cy : 0);
          path.lineTo(x, y);
          cx = x;
          cy = y;
          lastCmd = 'L';
          break;
        case 'H':
        case 'h':
          final x = nextNum() + (cmd == 'h' ? cx : 0);
          path.lineTo(x, cy);
          cx = x;
          lastCmd = 'H';
          break;
        case 'V':
        case 'v':
          final y = nextNum() + (cmd == 'v' ? cy : 0);
          path.lineTo(cx, y);
          cy = y;
          lastCmd = 'V';
          break;
        case 'C':
        case 'c':
          final rel = cmd == 'c';
          final x1 = nextNum() + (rel ? cx : 0);
          final y1 = nextNum() + (rel ? cy : 0);
          final x2 = nextNum() + (rel ? cx : 0);
          final y2 = nextNum() + (rel ? cy : 0);
          final x = nextNum() + (rel ? cx : 0);
          final y = nextNum() + (rel ? cy : 0);
          path.cubicTo(x1, y1, x2, y2, x, y);
          lastCtrlX = x2;
          lastCtrlY = y2;
          cx = x;
          cy = y;
          lastCmd = 'C';
          break;
        case 'S':
        case 's':
          final rel = cmd == 's';
          final x1 = (lastCmd == 'C' || lastCmd == 'S') ? (2 * cx - lastCtrlX) : cx;
          final y1 = (lastCmd == 'C' || lastCmd == 'S') ? (2 * cy - lastCtrlY) : cy;
          final x2 = nextNum() + (rel ? cx : 0);
          final y2 = nextNum() + (rel ? cy : 0);
          final x = nextNum() + (rel ? cx : 0);
          final y = nextNum() + (rel ? cy : 0);
          path.cubicTo(x1, y1, x2, y2, x, y);
          lastCtrlX = x2;
          lastCtrlY = y2;
          cx = x;
          cy = y;
          lastCmd = 'S';
          break;
        case 'Q':
        case 'q':
          final rel = cmd == 'q';
          final x1 = nextNum() + (rel ? cx : 0);
          final y1 = nextNum() + (rel ? cy : 0);
          final x = nextNum() + (rel ? cx : 0);
          final y = nextNum() + (rel ? cy : 0);
          path.quadraticBezierTo(x1, y1, x, y);
          lastCtrlX = x1;
          lastCtrlY = y1;
          cx = x;
          cy = y;
          lastCmd = 'Q';
          break;
        case 'T':
        case 't':
          final rel = cmd == 't';
          final x1 = (lastCmd == 'Q' || lastCmd == 'T') ? (2 * cx - lastCtrlX) : cx;
          final y1 = (lastCmd == 'Q' || lastCmd == 'T') ? (2 * cy - lastCtrlY) : cy;
          final x = nextNum() + (rel ? cx : 0);
          final y = nextNum() + (rel ? cy : 0);
          path.quadraticBezierTo(x1, y1, x, y);
          lastCtrlX = x1;
          lastCtrlY = y1;
          cx = x;
          cy = y;
          lastCmd = 'T';
          break;
        case 'A':
        case 'a':
          final rel = cmd == 'a';
          final rx = nextNum().abs();
          final ry = nextNum().abs();
          final rot = nextNum();
          final largeArc = nextNum() != 0;
          final sweep = nextNum() != 0;
          final x = nextNum() + (rel ? cx : 0);
          final y = nextNum() + (rel ? cy : 0);
          path.arcToPoint(
            Offset(x, y),
            radius: Radius.elliptical(rx, ry),
            rotation: rot,
            largeArc: largeArc,
            clockwise: sweep,
          );
          cx = x;
          cy = y;
          lastCmd = 'A';
          break;
        case 'Z':
        case 'z':
          path.close();
          cx = sx;
          cy = sy;
          lastCmd = 'Z';
          cmd = '';
          break;
        default:
          cmd = '';
          break;
      }
    }
    return path;
  }
}

// =============================================================================
// 4. FREE STOCK MEDIA SEARCH SERVICE (Openverse + Wikimedia + Iconify + Pexels + Pixabay)
// =============================================================================
class StockMediaService {
  static const String httpUserAgent =
      'FFmpegStudioPro/2.0 (https://github.com/ffmpeg-studio; desktop-image-studio)';

  static const Map<String, String> imageHeaders = {
    'User-Agent': httpUserAgent,
    'Accept': 'image/*,*/*;q=0.8',
  };

  static Future<List<StockMediaItem>> search({
    required String query,
    required String category, // 'photos' | 'png' | 'icons'
    String sourceFilter = 'all',
  }) async {
    StockMediaKeys.ensureLoaded();
    final q = query.trim();
    if (q.isEmpty) return const [];

    if (category == 'icons') {
      return _searchIconify(q);
    }

    var results = await _searchPhotoOrPngPass(
      q,
      wantPng: category == 'png',
      sourceFilter: sourceFilter,
    );

    // If multi-word phrase returned nothing, retry once with the first keyword so user always gets visuals!
    if (results.isEmpty && q.contains(' ')) {
      final firstWord = q.split(RegExp(r'\s+')).first.trim();
      if (firstWord.length >= 2) {
        results = await _searchPhotoOrPngPass(
          firstWord,
          wantPng: category == 'png',
          sourceFilter: sourceFilter,
        );
      }
    }
    return results;
  }

  static Future<List<StockMediaItem>> _searchPhotoOrPngPass(
    String q, {
    required bool wantPng,
    required String sourceFilter,
  }) async {
    final futures = <Future<List<StockMediaItem>>>[];

    if ((sourceFilter == 'all' || sourceFilter == 'pexels') &&
        !wantPng &&
        StockMediaKeys.pexelsKey.isNotEmpty) {
      futures.add(_searchPexels(q, StockMediaKeys.pexelsKey));
    }
    if ((sourceFilter == 'all' || sourceFilter == 'pixabay') &&
        StockMediaKeys.pixabayKey.isNotEmpty) {
      futures.add(_searchPixabay(q, StockMediaKeys.pixabayKey, pngOnly: wantPng));
    }
    if (!wantPng && (sourceFilter == 'all' || sourceFilter == 'unsplash')) {
      futures.add(_searchUnsplashPublic(q));
    }
    if (sourceFilter == 'all' || sourceFilter == 'openverse') {
      futures.add(_searchOpenverse(q, pngOnly: wantPng));
    }
    if (!wantPng && (sourceFilter == 'all' || sourceFilter == 'flickr')) {
      futures.add(_searchFlickrPublic(q));
    }
    if (sourceFilter == 'all' || sourceFilter == 'wikimedia') {
      futures.add(_searchWikimedia(q, pngOnly: wantPng));
    }
    if (wantPng && (sourceFilter == 'all' || sourceFilter == 'graphics')) {
      futures.add(_searchIconifyColorPngs(q));
    }

    final batches = await Future.wait(futures);
    final merged = <StockMediaItem>[];
    final seen = <String>{};
    // Interleave results across sources so Unsplash/Openverse/Flickr/Wikimedia/Graphics mix nicely
    final maxLen = batches.fold<int>(0, (m, b) => b.length > m ? b.length : m);
    for (int idx = 0; idx < maxLen; idx++) {
      for (final b in batches) {
        if (idx < b.length) {
          final it = b[idx];
          if (seen.add(it.downloadUrl)) {
            merged.add(it);
          }
        }
      }
    }
    return merged;
  }

  static Future<List<StockMediaItem>> _searchUnsplashPublic(String query) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent =
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';
    try {
      final uri = Uri.parse(
        'https://unsplash.com/napi/search/photos?query=${Uri.encodeQueryComponent(query)}&per_page=20&page=1',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close();
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final body = await resp.transform(utf8.decoder).join();
      final j = jsonDecode(body);
      final results = j['results'];
      if (results is! List) return const [];
      final out = <StockMediaItem>[];
      for (final item in results) {
        if (item is! Map) continue;
        // Skip paid Unsplash+ watermarked items if flagged
        if (item['premium'] == true || item['plus'] == true) continue;
        final urls = item['urls'];
        if (urls is! Map) continue;
        final thumb = (urls['small'] ?? urls['thumb'] ?? '').toString().trim();
        final full = (urls['regular'] ?? urls['full'] ?? thumb).toString().trim();
        if (thumb.isEmpty || full.isEmpty) continue;
        final title = (item['alt_description'] ?? item['description'] ?? query)
            .toString()
            .trim();
        out.add(StockMediaItem(
          id: 'un_${item['id'] ?? full.hashCode}',
          title: title.isEmpty ? query : title,
          source: 'Unsplash',
          thumbUrl: thumb,
          downloadUrl: full,
          width: (item['width'] is num) ? (item['width'] as num).toInt() : 0,
          height: (item['height'] is num) ? (item['height'] as num).toInt() : 0,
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

  static Future<List<StockMediaItem>> _searchFlickrPublic(String query) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent = httpUserAgent;
    try {
      final tags = query
          .split(RegExp(r'[\s,]+'))
          .map((w) => w.trim())
          .where((w) => w.isNotEmpty)
          .join(',');
      final uri = Uri.parse(
        'https://www.flickr.com/services/feeds/photos_public.gne'
        '?format=json&nojsoncallback=1&tagmode=any&tags=${Uri.encodeQueryComponent(tags)}',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close();
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final body = await resp.transform(utf8.decoder).join();
      final j = jsonDecode(body);
      final items = j['items'];
      if (items is! List) return const [];
      final out = <StockMediaItem>[];
      for (final it in items) {
        if (it is! Map) continue;
        final media = it['media'];
        if (media is! Map) continue;
        final thumb = (media['m'] ?? '').toString().trim();
        if (thumb.isEmpty) continue;
        // Flickr public feed provides `_m.jpg` (240px); `_b.jpg` upgrades to crisp 1024px HD (falls back to thumb if missing)!
        final full = thumb.endsWith('_m.jpg')
            ? '${thumb.substring(0, thumb.length - 6)}_b.jpg'
            : thumb;
        final title = (it['title'] ?? query).toString().trim();
        out.add(StockMediaItem(
          id: 'fl_${thumb.hashCode.abs()}',
          title: title.isEmpty ? query : title,
          source: 'Flickr',
          thumbUrl: thumb,
          downloadUrl: full,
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

  static Future<List<StockMediaItem>> _searchPexels(
      String query, String apiKey) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = Uri.parse(
        'https://api.pexels.com/v1/search?query=${Uri.encodeQueryComponent(query)}&per_page=20',
      );
      final req = await client.getUrl(uri);
      req.headers.set('Authorization', apiKey);
      final resp = await req.close();
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final body = await resp.transform(utf8.decoder).join();
      final j = jsonDecode(body);
      final photos = j['photos'];
      if (photos is! List) return const [];
      final out = <StockMediaItem>[];
      for (final pItem in photos) {
        if (pItem is! Map) continue;
        final src = pItem['src'];
        if (src is! Map) continue;
        final thumb = (src['medium'] ?? src['small'] ?? '').toString();
        final full = (src['large2x'] ?? src['original'] ?? thumb).toString();
        if (thumb.isEmpty || full.isEmpty) continue;
        out.add(StockMediaItem(
          id: 'px_${pItem['id']}',
          title: (pItem['alt'] ?? query).toString().trim().isEmpty
              ? 'Pexels Photo ${pItem['id']}'
              : (pItem['alt'] ?? '').toString().trim(),
          source: 'Pexels',
          thumbUrl: thumb,
          downloadUrl: full,
          width: (pItem['width'] is num) ? (pItem['width'] as num).toInt() : 0,
          height:
              (pItem['height'] is num) ? (pItem['height'] as num).toInt() : 0,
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

  static Future<List<StockMediaItem>> _searchPixabay(
    String query,
    String apiKey, {
    required bool pngOnly,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final imgType = pngOnly ? 'illustration' : 'photo';
      final uri = Uri.parse(
        'https://pixabay.com/api/?key=${Uri.encodeQueryComponent(apiKey)}'
        '&q=${Uri.encodeQueryComponent(query)}'
        '&image_type=$imgType&per_page=20&safesearch=true'
        '${pngOnly ? "&colors=transparent" : ""}',
      );
      final req = await client.getUrl(uri);
      final resp = await req.close();
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final body = await resp.transform(utf8.decoder).join();
      final j = jsonDecode(body);
      final hits = j['hits'];
      if (hits is! List) return const [];
      final out = <StockMediaItem>[];
      for (final h in hits) {
        if (h is! Map) continue;
        final thumb = (h['webformatURL'] ?? h['previewURL'] ?? '').toString();
        final full = (h['largeImageURL'] ?? thumb).toString();
        if (thumb.isEmpty || full.isEmpty) continue;
        out.add(StockMediaItem(
          id: 'pb_${h['id']}',
          title: (h['tags'] ?? query).toString(),
          source: 'Pixabay',
          thumbUrl: thumb,
          downloadUrl: full,
          width: (h['imageWidth'] is num) ? (h['imageWidth'] as num).toInt() : 0,
          height:
              (h['imageHeight'] is num) ? (h['imageHeight'] as num).toInt() : 0,
          isTransparentPng: pngOnly,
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

  static Future<List<StockMediaItem>> _searchOpenverse(
    String query, {
    required bool pngOnly,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 14)
      ..userAgent = httpUserAgent;
    try {
      // NOTE: Openverse anonymous API strictly allows max page_size=20 (page_size > 20 returns HTTP 401!)
      final extParam = pngOnly ? '&extension=png' : '';
      final uri = Uri.parse(
        'https://api.openverse.org/v1/images/?q=${Uri.encodeQueryComponent(query)}'
        '&page_size=20&format=json$extParam',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close();
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final body = await resp.transform(utf8.decoder).join();
      final j = jsonDecode(body);
      final results = j['results'];
      if (results is! List) return const [];
      final out = <StockMediaItem>[];
      for (final it in results) {
        if (it is! Map) continue;
        final full = (it['url'] ?? '').toString().trim();
        final thumb = (it['thumbnail'] ?? full).toString().trim();
        if (full.isEmpty || thumb.isEmpty) continue;
        final lowUrl = full.toLowerCase();
        if (lowUrl.endsWith('.svg') || lowUrl.endsWith('.tif') || lowUrl.endsWith('.tiff')) {
          continue;
        }
        out.add(StockMediaItem(
          id: 'ov_${it['id'] ?? full.hashCode}',
          title: (it['title'] ?? query).toString().trim().isEmpty
              ? query
              : (it['title'] ?? '').toString().trim(),
          source: 'Openverse',
          thumbUrl: thumb,
          downloadUrl: full,
          width: (it['width'] is num) ? (it['width'] as num).toInt() : 0,
          height: (it['height'] is num) ? (it['height'] as num).toInt() : 0,
          isTransparentPng: pngOnly || lowUrl.endsWith('.png'),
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

  static Future<List<StockMediaItem>> _searchWikimedia(
    String query, {
    required bool pngOnly,
  }) async {
    Future<List<StockMediaItem>> runQuery(String searchStr) async {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 14)
        ..userAgent = httpUserAgent;
      try {
        final uri = Uri.parse(
          'https://commons.wikimedia.org/w/api.php?action=query'
          '&generator=search&gsrnamespace=6&gsrlimit=28'
          '&gsrsearch=${Uri.encodeQueryComponent(searchStr)}'
          '&prop=imageinfo&iiprop=url|size|mime&iiurlwidth=800&format=json&origin=*',
        );
        final req = await client.getUrl(uri);
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final resp = await req.close();
        if (resp.statusCode != 200) {
          await resp.drain<void>();
          return const [];
        }
        final body = await resp.transform(utf8.decoder).join();
        final j = jsonDecode(body);
        final pages = j['query']?['pages'];
        if (pages is! Map) return const [];
        final out = <StockMediaItem>[];
        for (final v in pages.values) {
          if (v is! Map) continue;
          final iiList = v['imageinfo'];
          if (iiList is! List || iiList.isEmpty || iiList[0] is! Map) continue;
          final info = iiList[0] as Map;
          final mime = (info['mime'] ?? '').toString().toLowerCase();
          final isPngOrSvg = mime == 'image/png' || mime == 'image/svg+xml';
          if (pngOnly && !isPngOrSvg) continue;
          if (!mime.startsWith('image/')) continue;
          if (mime.contains('tiff') || mime.contains('djvu') || mime.contains('pdf')) {
            continue;
          }
          // Wikimedia's `thumburl` is ALWAYS rendered as crisp PNG for SVGs & clean 800px for huge photos!
          final thumb = (info['thumburl'] ?? info['url'] ?? '').toString();
          final full = (mime == 'image/svg+xml')
              ? thumb
              : (info['thumburl'] ?? info['url'] ?? '').toString();
          if (thumb.isEmpty || full.isEmpty) continue;
          final rawTitle = (v['title'] ?? query).toString();
          final cleanTitle = rawTitle
              .replaceFirst(RegExp(r'^File:', caseSensitive: false), '')
              .replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '')
              .replaceAll('_', ' ')
              .trim();
          out.add(StockMediaItem(
            id: 'wm_${v['pageid'] ?? full.hashCode}',
            title: cleanTitle.isEmpty ? query : cleanTitle,
            source: 'Wikimedia',
            thumbUrl: thumb,
            downloadUrl: full,
            width: (info['thumbwidth'] is num)
                ? (info['thumbwidth'] as num).toInt()
                : ((info['width'] is num) ? (info['width'] as num).toInt() : 0),
            height: (info['thumbheight'] is num)
                ? (info['thumbheight'] as num).toInt()
                : ((info['height'] is num) ? (info['height'] as num).toInt() : 0),
            isTransparentPng: isPngOrSvg,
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

    if (pngOnly) {
      final pngHits = await runQuery('$query png');
      if (pngHits.length >= 4) return pngHits;
      final svgHits = await runQuery('$query svg');
      final combined = <StockMediaItem>[...pngHits];
      final seen = pngHits.map((e) => e.downloadUrl).toSet();
      for (final s in svgHits) {
        if (seen.add(s.downloadUrl)) combined.add(s);
      }
      if (combined.isNotEmpty) return combined;
      return runQuery(query);
    }
    return runQuery(query);
  }

  /// Full-Color Transparent PNG Graphics/Stickers/Logos via Iconify multicolor sets (zero API key, 100% reliable!)
  static Future<List<StockMediaItem>> _searchIconifyColorPngs(String query) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent = httpUserAgent;
    try {
      const colorSets =
          'fluent-emoji,noto,twemoji,flat-color-icons,openmoji,logos,vscode-icons,fxemoji,streamline-emojis';
      final uri = Uri.parse(
        'https://api.iconify.design/search?query=${Uri.encodeQueryComponent(query)}'
        '&prefixes=$colorSets&limit=24',
      );
      final req = await client.getUrl(uri);
      final resp = await req.close();
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final body = await resp.transform(utf8.decoder).join();
      final j = jsonDecode(body);
      final icons = j['icons'];
      if (icons is! List) return const [];
      final out = <StockMediaItem>[];
      for (final raw in icons) {
        final id = raw.toString().trim();
        if (!id.contains(':')) continue;
        final namePart = id.split(':').last.replaceAll('-', ' ');
        out.add(StockMediaItem(
          id: 'pngico_$id',
          title: namePart,
          source: 'PNG Graphic',
          thumbUrl: '',
          downloadUrl: id,
          width: 512,
          height: 512,
          isTransparentPng: true,
          isIconifyIcon: true,
          iconifyId: id,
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

  static Future<List<StockMediaItem>> _searchIconify(String query) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent = httpUserAgent;
    try {
      final uri = Uri.parse(
        'https://api.iconify.design/search?query=${Uri.encodeQueryComponent(query)}&limit=48',
      );
      final req = await client.getUrl(uri);
      final resp = await req.close();
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final body = await resp.transform(utf8.decoder).join();
      final j = jsonDecode(body);
      final icons = j['icons'];
      if (icons is! List) return const [];
      final out = <StockMediaItem>[];
      for (final raw in icons) {
        final id = raw.toString().trim();
        if (!id.contains(':')) continue;
        final namePart = id.split(':').last.replaceAll('-', ' ');
        out.add(StockMediaItem(
          id: 'ico_$id',
          title: namePart,
          source: id.split(':').first.toUpperCase(),
          thumbUrl: '',
          downloadUrl: id,
          width: 512,
          height: 512,
          isTransparentPng: true,
          isIconifyIcon: true,
          iconifyId: id,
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

  /// Downloads any Stock Photo / Free PNG / Iconify Icon into a local PNG/JPG file!
  static Future<String> downloadToTempFile(
    StockMediaItem item, {
    Color? iconTintColor,
  }) async {
    final dir = Directory(
      p.join(Directory.systemTemp.path, 'studio_stock_downloads'),
    );
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final safeName = item.title
        .replaceAll(RegExp(r'[^\w\- ]'), '_')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    final shortName = safeName.isEmpty
        ? 'stock_item'
        : (safeName.length > 28 ? safeName.substring(0, 28) : safeName);

    if (item.isIconifyIcon && item.iconifyId != null) {
      final pngBytes = await PsSvgIconRenderer.renderIconToPngBytes(
        iconId: item.iconifyId!,
        sizePx: 512,
        tintColor: iconTintColor,
      );
      if (pngBytes == null) {
        throw Exception('Could not render icon "${item.title}".');
      }
      final outPath = p.join(
        dir.path,
        '${shortName}_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await File(outPath).writeAsBytes(pngBytes, flush: true);
      return outPath;
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 25)
      ..userAgent = httpUserAgent;
    try {
      Uri cur = Uri.parse(item.downloadUrl);
      HttpClientResponse? okResp;
      for (int hop = 0; hop < 6; hop++) {
        final req = await client.getUrl(cur);
        req.followRedirects = false;
        final resp = await req.close();
        if (resp.isRedirect &&
            resp.headers.value(HttpHeaders.locationHeader) != null) {
          final loc = resp.headers.value(HttpHeaders.locationHeader)!;
          await resp.drain<void>();
          cur = cur.resolve(loc);
          continue;
        }
        if (resp.statusCode == 200) {
          okResp = resp;
          break;
        }
        await resp.drain<void>();
        // Fallback to thumbUrl if full URL failed
        if (cur.toString() != item.thumbUrl && item.thumbUrl.isNotEmpty) {
          cur = Uri.parse(item.thumbUrl);
          continue;
        }
        throw Exception('HTTP ${resp.statusCode} downloading image.');
      }
      if (okResp == null) {
        throw Exception('Failed to download stock image.');
      }

      final bytes = <int>[];
      await for (final chunk in okResp) {
        bytes.addAll(chunk);
      }
      final ct = (okResp.headers.contentType?.mimeType ?? '').toLowerCase();
      String ext = item.isTransparentPng ? 'png' : 'jpg';
      if (ct.contains('png')) {
        ext = 'png';
      } else if (ct.contains('webp')) {
        ext = 'webp';
      } else if (ct.contains('jpeg') || ct.contains('jpg')) {
        ext = 'jpg';
      }
      final outPath = p.join(
        dir.path,
        '${shortName}_${DateTime.now().microsecondsSinceEpoch}.$ext',
      );
      await File(outPath).writeAsBytes(bytes, flush: true);
      return outPath;
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }
}

// =============================================================================
// 5. EMBEDDED STOCK IMAGES, FREE PNGs & FREE ICONS BROWSER PANEL
// =============================================================================
class ImageStudioStockPanel extends StatefulWidget {
  final Future<void> Function(String localPath) onAddToCanvas;
  final void Function(String message) onStatus;

  const ImageStudioStockPanel({
    super.key,
    required this.onAddToCanvas,
    required this.onStatus,
  });

  @override
  State<ImageStudioStockPanel> createState() => _ImageStudioStockPanelState();
}

class _ImageStudioStockPanelState extends State<ImageStudioStockPanel> {
  static const Color _bgHeader = Color(0xFF18191C);
  static const Color _bgPanel = Color(0xFF1E1F23);
  static const Color _bgCard = Color(0xFF25272C);
  static const Color _bgControl = Color(0xFF2D3036);
  static const Color _border = Color(0xFF32353D);
  static const Color _accent = Color(0xFF3B82F6);
  static const Color _accentLight = Color(0xFF60A5FA);
  static const Color _text = Color(0xFFE5E7EB);
  static const Color _muted = Color(0xFF9CA3AF);
  static const Color _dim = Color(0xFF6B7280);

  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode(debugLabel: 'StockSearchInput');

  /// 'photos' | 'png' | 'icons'
  String _category = 'photos';
  String _sourceFilter = 'all';
  bool _loading = false;
  String? _downloadingItemId;
  String? _errorMsg;
  List<StockMediaItem> _results = const [];

  /// Selected tint color for Iconify icons (null = Keep Original Multicolor)
  Color? _iconColor = Colors.white;
  final Map<String, Uint8List> _iconThumbCache = {};

  static const Map<String, List<String>> _quickTags = {
    'photos': [
      'Studio Background',
      'Nature',
      'Leather Jacket',
      'Neon City',
      'Business',
      'Mountain',
      'Abstract',
      'Dark Luxury',
    ],
    'png': [
      'Arrow',
      'Star',
      'Crown',
      'Fire',
      'Ribbon',
      'Smoke',
      'Badge',
      'Tree',
    ],
    'icons': [
      'arrow',
      'youtube',
      'check',
      'star',
      'heart',
      'camera',
      'fire',
      'shopping',
    ],
  };

  @override
  void initState() {
    super.initState();
    StockMediaKeys.ensureLoaded();
    _searchCtrl.text = 'studio background';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _runSearch();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _runSearch([String? overrideQuery]) async {
    final q = (overrideQuery ?? _searchCtrl.text).trim();
    if (overrideQuery != null) {
      _searchCtrl.text = overrideQuery;
    }
    if (q.isEmpty) return;

    setState(() {
      _loading = true;
      _errorMsg = null;
    });

    try {
      final list = await StockMediaService.search(
        query: q,
        category: _category,
        sourceFilter: _sourceFilter,
      );
      if (!mounted) return;
      setState(() {
        _results = list;
        _loading = false;
        if (list.isEmpty) {
          _errorMsg = 'No results found for "$q". Try another keyword.';
        }
      });
      if (list.any((e) => e.isIconifyIcon)) {
        _prewarmIconThumbnails(list);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMsg = 'Search error: $e';
      });
    }
  }

  Future<void> _prewarmIconThumbnails(List<StockMediaItem> items) async {
    final effTint = _category == 'icons' ? _iconColor : null;
    final colorKey = effTint?.value.toString() ?? 'orig';
    for (final it in items.where((e) => e.isIconifyIcon).take(36)) {
      if (!mounted) break;
      final k = '${it.iconifyId}_$colorKey';
      if (_iconThumbCache.containsKey(k)) continue;
      if (it.iconifyId == null) continue;
      final bytes = await PsSvgIconRenderer.renderIconToPngBytes(
        iconId: it.iconifyId!,
        sizePx: 112,
        tintColor: effTint,
      );
      if (bytes != null && mounted) {
        setState(() => _iconThumbCache[k] = bytes);
      }
    }
  }

  Future<void> _handleAddToCanvas(StockMediaItem item) async {
    if (_downloadingItemId != null) return;
    setState(() => _downloadingItemId = item.id);
    widget.onStatus('Downloading "${item.title}" (${item.source})...');
    try {
      final localPath = await StockMediaService.downloadToTempFile(
        item,
        iconTintColor: _category == 'icons' ? _iconColor : null,
      );
      if (!mounted) return;
      await widget.onAddToCanvas(localPath);
      widget.onStatus('Added "${item.title}" to Canvas as a new layer!');
    } catch (e) {
      widget.onStatus('Stock Download Error: $e');
    } finally {
      if (mounted) setState(() => _downloadingItemId = null);
    }
  }

  Future<void> _handleSaveToComputer(StockMediaItem item) async {
    if (_downloadingItemId != null) return;
    setState(() => _downloadingItemId = item.id);
    widget.onStatus('Downloading "${item.title}" to save...');
    try {
      final localPath = await StockMediaService.downloadToTempFile(
        item,
        iconTintColor: _category == 'icons' ? _iconColor : null,
      );
      if (!mounted) return;
      final ext = p.extension(localPath).replaceFirst('.', '').toLowerCase();
      final safeBase = item.title
          .replaceAll(RegExp(r'[^\w\- ]'), '_')
          .trim();
      final savePath = await FilePicker.platform.saveFile(
        dialogTitle: 'Save Free ${item.source} Asset',
        fileName:
            '${safeBase.isEmpty ? "stock_image" : safeBase}.${ext.isEmpty ? "png" : ext}',
        type: FileType.custom,
        allowedExtensions: [ext.isEmpty ? 'png' : ext],
      );
      if (savePath != null) {
        final finalPath = savePath.toLowerCase().endsWith('.$ext')
            ? savePath
            : '$savePath.$ext';
        await File(localPath).copy(finalPath);
        widget.onStatus('Saved to PC: ${p.basename(finalPath)}');
      }
    } catch (e) {
      widget.onStatus('Save Error: $e');
    } finally {
      if (mounted) setState(() => _downloadingItemId = null);
    }
  }

  Future<void> _showApiKeysDialog() async {
    StockMediaKeys.ensureLoaded();
    final pexCtrl = TextEditingController(text: StockMediaKeys.pexelsKey);
    final pixCtrl = TextEditingController(text: StockMediaKeys.pixabayKey);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _bgPanel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: _border),
        ),
        title: const Row(
          children: [
            Icon(Icons.key_rounded, size: 17, color: _accentLight),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Pexels & Pixabay Free API Keys',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _text),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Unsplash, Flickr, Openverse, Wikimedia Commons & 200,000+ Iconify Graphics/Icons already work FREE with NO key.\nAdd optional free keys below to also include Pexels & Pixabay results directly:',
                style: TextStyle(fontSize: 10.2, color: _muted),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: pexCtrl,
                style: const TextStyle(fontSize: 11, color: _text),
                decoration: const InputDecoration(
                  labelText: 'Pexels API Key (free at pexels.com/api)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: pixCtrl,
                style: const TextStyle(fontSize: 11, color: _text),
                decoration: const InputDecoration(
                  labelText: 'Pixabay API Key (free at pixabay.com/api/docs)',
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: _muted)),
          ),
          ElevatedButton(
            onPressed: () {
              StockMediaKeys.pexelsKey = pexCtrl.text.trim();
              StockMediaKeys.pixabayKey = pixCtrl.text.trim();
              StockMediaKeys.save();
              Navigator.pop(ctx, true);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: _accent,
              foregroundColor: Colors.white,
            ),
            child: const Text('Save Keys'),
          ),
        ],
      ),
    );
    pexCtrl.dispose();
    pixCtrl.dispose();
    if (saved == true && mounted) {
      setState(() {});
      widget.onStatus('Saved Stock API Keys — searching updated sources!');
      _runSearch();
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasPexels = StockMediaKeys.pexelsKey.isNotEmpty;
    final hasPixabay = StockMediaKeys.pixabayKey.isNotEmpty;
    final tags = _quickTags[_category] ?? const [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Header + Optional Pexels/Pixabay Keys Button
        Row(
          children: [
            const Icon(Icons.photo_library_outlined,
                size: 14, color: _accentLight),
            const SizedBox(width: 6),
            const Expanded(
              child: Text(
                'FREE STOCK & ICONS',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: _text,
                ),
              ),
            ),
            Tooltip(
              message: 'Add optional free Pexels / Pixabay API keys',
              child: InkWell(
                onTap: _showApiKeysDialog,
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(
                    color: (hasPexels || hasPixabay)
                        ? _accent.withAlpha(42)
                        : _bgControl,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: (hasPexels || hasPixabay) ? _accent : _border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.key_rounded,
                          size: 11, color: _accentLight),
                      const SizedBox(width: 4),
                      Text(
                        (hasPexels || hasPixabay) ? 'Pexels/Pix ✓' : '+ Pexels Key',
                        style: const TextStyle(fontSize: 9, color: _text),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),

        // 2. Category Selector: Photos | Free PNG | Icons (200k+)
        Container(
          height: 28,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: _bgHeader,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _border),
          ),
          child: Row(
            children: [
              for (final cat in const [
                ('photos', 'Photos', Icons.photo_outlined),
                ('png', 'Free PNG', Icons.crop_original_rounded),
                ('icons', 'Icons (200k)', Icons.emoji_symbols_rounded),
              ])
                Expanded(
                  child: InkWell(
                    onTap: () {
                      if (_category == cat.$1) return;
                      setState(() {
                        _category = cat.$1;
                        _sourceFilter = 'all';
                      });
                      final defQ = (_quickTags[cat.$1]?.first ?? 'nature');
                      if (_searchCtrl.text.trim().isEmpty ||
                          _searchCtrl.text.trim().toLowerCase() ==
                              'studio background') {
                        _runSearch(defQ);
                      } else {
                        _runSearch();
                      }
                    },
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _category == cat.$1
                            ? _accent
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            cat.$3,
                            size: 11.5,
                            color: _category == cat.$1 ? Colors.white : _muted,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            cat.$2,
                            style: TextStyle(
                              fontSize: 9.4,
                              fontWeight: FontWeight.w600,
                              color:
                                  _category == cat.$1 ? Colors.white : _muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 7),

        // 3. Search Bar
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                focusNode: _searchFocus,
                style: const TextStyle(fontSize: 11, color: _text),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: _category == 'icons'
                      ? 'Search 200k+ free icons (arrow, fire, logo)...'
                      : (_category == 'png'
                          ? 'Search transparent PNG cutouts...'
                          : 'Search free stock photos (jungle, studio)...'),
                  prefixIcon: const Icon(Icons.search_rounded,
                      size: 15, color: _muted),
                ),
                onSubmitted: (_) => _runSearch(),
              ),
            ),
            const SizedBox(width: 5),
            SizedBox(
              height: 31,
              child: ElevatedButton(
                onPressed: _loading ? null : () => _runSearch(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 31),
                ),
                child: const Text('Go', style: TextStyle(fontSize: 10.5)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),

        // 4. Icon Tint Color Strip (Only in Icons mode!)
        if (_category == 'icons') ...[
          Row(
            children: [
              const Text('Icon Color:',
                  style: TextStyle(fontSize: 9.2, color: _muted)),
              const SizedBox(width: 6),
              for (final sw in const <(String, Color?)>[
                ('White', Colors.white),
                ('Black', Colors.black),
                ('Cyan', Color(0xFF22D3EE)),
                ('Gold', Color(0xFFFACC15)),
                ('Red', Color(0xFFEF4444)),
                ('Green', Color(0xFF22C55E)),
                ('Original', null),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Tooltip(
                    message: sw.$1,
                    child: InkWell(
                      onTap: () {
                        setState(() => _iconColor = sw.$2);
                        if (_results.isNotEmpty) {
                          _prewarmIconThumbnails(_results);
                        }
                      },
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        width: sw.$2 == null ? 26 : 18,
                        height: 18,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: sw.$2 ?? _bgControl,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: _iconColor?.value == sw.$2?.value
                                ? _accentLight
                                : _border,
                            width:
                                _iconColor?.value == sw.$2?.value ? 1.8 : 0.9,
                          ),
                        ),
                        child: sw.$2 == null
                            ? const Text('Orig',
                                style: TextStyle(fontSize: 7.5, color: _text))
                            : null,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
        ],

        // 5. Quick Suggestion Tags
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final tg in tags)
              InkWell(
                onTap: () => _runSearch(tg),
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(
                    color: _bgCard,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: _border),
                  ),
                  child: Text(tg,
                      style: const TextStyle(fontSize: 9.0, color: _muted)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),

        // 6. Status / Loading / Results Grid
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Column(
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: _accentLight,
                  ),
                ),
                SizedBox(height: 8),
                Text('Searching free stock libraries...',
                    style: TextStyle(fontSize: 10, color: _muted)),
              ],
            ),
          )
        else if (_errorMsg != null)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _bgCard,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: _border),
            ),
            child: Text(_errorMsg!,
                style: const TextStyle(fontSize: 10.2, color: _muted)),
          )
        else if (_results.isNotEmpty) ...[
          Row(
            children: [
              Text(
                '${_results.length} free results • Click to Add to Canvas or Save',
                style: const TextStyle(fontSize: 9.2, color: _dim),
              ),
            ],
          ),
          const SizedBox(height: 6),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _results.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: _category == 'icons' ? 3 : 2,
              crossAxisSpacing: 6,
              mainAxisSpacing: 6,
              childAspectRatio: _category == 'icons' ? 0.88 : 0.92,
            ),
            itemBuilder: (_, idx) {
              final item = _results[idx];
              final isBusyItem = _downloadingItemId == item.id;
              final effTint = _category == 'icons' ? _iconColor : null;
              final colorKey = effTint?.value.toString() ?? 'orig';
              final iconBytes = item.isIconifyIcon
                  ? _iconThumbCache['${item.iconifyId}_$colorKey']
                  : null;

              return Container(
                decoration: BoxDecoration(
                  color: _bgCard,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: _border),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Preview Image / Icon Tile (Click = instant + Canvas!)
                    Expanded(
                      child: InkWell(
                        onTap: isBusyItem ? null : () => _handleAddToCanvas(item),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // Subtle checker bg for transparent PNGs & Icons
                            Container(
                              color: (item.isTransparentPng || item.isIconifyIcon)
                                  ? const Color(0xFF1A1D24)
                                  : _bgHeader,
                            ),
                            if (item.isIconifyIcon)
                              Center(
                                child: iconBytes != null
                                    ? Padding(
                                        padding: const EdgeInsets.all(10),
                                        child: Image.memory(
                                          iconBytes,
                                          fit: BoxFit.contain,
                                        ),
                                      )
                                    : const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 1.5,
                                          color: _dim,
                                        ),
                                      ),
                              )
                            else
                              Image.network(
                                item.thumbUrl,
                                headers: StockMediaService.imageHeaders,
                                fit: item.isTransparentPng
                                    ? BoxFit.contain
                                    : BoxFit.cover,
                                loadingBuilder: (_, child, prog) {
                                  if (prog == null) return child;
                                  return const Center(
                                    child: SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 1.5,
                                        color: _dim,
                                      ),
                                    ),
                                  );
                                },
                                errorBuilder: (_, __, ___) => const Center(
                                  child: Icon(Icons.broken_image_outlined,
                                      size: 18, color: _dim),
                                ),
                              ),

                            // Source Badge (top-left)
                            Positioned(
                              left: 3,
                              top: 3,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 4, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: Colors.black.withAlpha(170),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                                child: Text(
                                  item.source,
                                  style: const TextStyle(
                                    fontSize: 7.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white70,
                                  ),
                                ),
                              ),
                            ),

                            if (isBusyItem)
                              Container(
                                color: Colors.black.withAlpha(155),
                                child: const Center(
                                  child: SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: _accentLight,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),

                    // Bottom Action Strip: + Canvas & Save to PC
                    Container(
                      height: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: const BoxDecoration(
                        color: _bgHeader,
                        border: Border(top: BorderSide(color: _border)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Tooltip(
                              message: 'Download & Add directly to Canvas',
                              child: InkWell(
                                onTap: isBusyItem
                                    ? null
                                    : () => _handleAddToCanvas(item),
                                child: const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.add_circle_outline_rounded,
                                        size: 11.5, color: _accentLight),
                                    SizedBox(width: 3),
                                    Text(
                                      'Add',
                                      style: TextStyle(
                                        fontSize: 8.8,
                                        fontWeight: FontWeight.w600,
                                        color: _text,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Container(width: 1, height: 12, color: _border),
                          Tooltip(
                            message: 'Download & Save file to PC',
                            child: InkWell(
                              onTap: isBusyItem
                                  ? null
                                  : () => _handleSaveToComputer(item),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 5),
                                child: Icon(Icons.download_rounded,
                                    size: 12.5, color: _muted),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}
