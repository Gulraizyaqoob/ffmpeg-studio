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
  /// Lightweight preview URL — used ONLY for grid/card thumbnails.
  final String thumbUrl;
  /// Highest-resolution primary URL — used for Download / Add to Canvas.
  final String fullResUrl;
  /// Ordered next-highest full-resolution URLs (never preview thumbnails).
  final List<String> fullResFallbacks;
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
    required this.fullResUrl,
    this.fullResFallbacks = const [],
    this.width = 0,
    this.height = 0,
    this.isTransparentPng = false,
    this.isIconifyIcon = false,
    this.iconifyId,
  });

  /// Backwards-compatible alias: always the full-resolution primary URL,
  /// never the preview thumbnail.
  String get downloadUrl => fullResUrl;

  /// Ordered, deduplicated full-resolution download candidates.
  List<String> get downloadCandidates {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in [fullResUrl, ...fullResFallbacks]) {
      final u = raw.trim();
      if (u.isNotEmpty && seen.add(u)) out.add(u);
    }
    return out;
  }
}

class StockDownloadResult {
  final String localPath;
  final String usedUrl;
  final bool usedFallback;
  final int width;
  final int height;

  const StockDownloadResult({
    required this.localPath,
    required this.usedUrl,
    required this.usedFallback,
    required this.width,
    required this.height,
  });
}

List<String> _dedupeUrls(Iterable<String?> urls) {
  final seen = <String>{};
  final out = <String>[];
  for (final raw in urls) {
    final u = (raw ?? '').trim();
    if (u.isNotEmpty && seen.add(u)) out.add(u);
  }
  return out;
}

/// Rewrites a Wikimedia thumbnail URL (e.g. `/800px-Name.svg.png`) to a
/// high-resolution raster render at [targetWidth] px (used for 2048–4096 px
/// SVG rasterization / full-resolution fallbacks).
String? _wikimediaRenderUrl(String thumbUrl, int targetWidth) {
  final u = thumbUrl.trim();
  if (u.isEmpty) return null;
  final re = RegExp(r'/(\d+)px-');
  if (!re.hasMatch(u)) return null;
  final rendered = u.replaceFirstMapped(re, (_) => '/${targetWidth}px-');
  return rendered == u ? null : rendered;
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
      if (_svgJsonCache.length >= 250) {
        _svgJsonCache.remove(_svgJsonCache.keys.first);
      }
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
    final gCanvasSaved = <bool>[];

    for (final m in tagRe.allMatches(body)) {
      final isClose = m.group(1) == '/';
      final tag = m.group(2)!.toLowerCase();
      final attrStr = m.group(3) ?? '';

      if (tag == 'g') {
        if (isClose) {
          if (stack.length > 1) stack.removeLast();
          if (gCanvasSaved.isNotEmpty) {
            if (gCanvasSaved.removeLast()) canvas.restore();
          }
        } else {
          final ownAttrs = _parseAttrs(attrStr);
          final merged = Map<String, String>.from(stack.last)
            ..addAll(ownAttrs)
            ..remove('transform');
          stack.add(merged);
          final tr = ownAttrs['transform'];
          final selfClosing = attrStr.trim().endsWith('/');
          if (tr != null && tr.trim().isNotEmpty && !selfClosing) {
            canvas.save();
            _applySvgTransform(canvas, tr);
            gCanvasSaved.add(true);
          } else if (!selfClosing) {
            gCanvasSaved.add(false);
          }
          if (selfClosing) {
            if (stack.length > 1) stack.removeLast();
          }
        }
        continue;
      }
      if (isClose) continue;

      final ownAttrs = _parseAttrs(attrStr);
      final attrs = Map<String, String>.from(stack.last)..addAll(ownAttrs);
      final elemTransform = ownAttrs['transform'];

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

      final hasElemTransform = elemTransform != null && elemTransform.trim().isNotEmpty;
      if (hasElemTransform) {
        canvas.save();
        _applySvgTransform(canvas, elemTransform);
      }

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
      if (hasElemTransform) {
        canvas.restore();
      }
    }
    while (gCanvasSaved.isNotEmpty) {
      if (gCanvasSaved.removeLast()) canvas.restore();
    }
  }

  static void _applySvgTransform(Canvas canvas, String raw) {
    final fnRe = RegExp(r'(translate|scale|rotate|skewX|skewY|matrix)\s*\(([^)]*)\)',
        caseSensitive: false);
    final numRe = RegExp(r'[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?');
    for (final m in fnRe.allMatches(raw)) {
      final name = m.group(1)!.toLowerCase();
      final args = numRe
          .allMatches(m.group(2) ?? '')
          .map((nm) => double.tryParse(nm.group(0)!) ?? 0.0)
          .toList();
      if (args.isEmpty) continue;
      switch (name) {
        case 'translate':
          canvas.translate(args[0], args.length > 1 ? args[1] : 0.0);
          break;
        case 'scale':
          canvas.scale(args[0], args.length > 1 ? args[1] : args[0]);
          break;
        case 'rotate':
          final rad = args[0] * math.pi / 180.0;
          if (args.length >= 3) {
            canvas.translate(args[1], args[2]);
            canvas.rotate(rad);
            canvas.translate(-args[1], -args[2]);
          } else {
            canvas.rotate(rad);
          }
          break;
        case 'skewx':
          canvas.skew(math.tan(args[0] * math.pi / 180.0), 0.0);
          break;
        case 'skewy':
          canvas.skew(0.0, math.tan(args[0] * math.pi / 180.0));
          break;
        case 'matrix':
          if (args.length >= 6) {
            final mat = Float64List.fromList([
              args[0], args[1], 0, 0,
              args[2], args[3], 0, 0,
              0, 0, 1, 0,
              args[4], args[5], 0, 1,
            ]);
            canvas.transform(mat);
          }
          break;
      }
    }
  }

  static Map<String, String> _parseAttrs(String s) {
    final out = <String, String>{};
    final re = RegExp(r'''([a-zA-Z0-9_\-:]+)\s*=\s*(?:"([^"]*)"|'([^']*)')''');
    for (final m in re.allMatches(s)) {
      out[m.group(1)!.toLowerCase()] = m.group(2) ?? m.group(3) ?? '';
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

  /// Complete SVG Path `d` parser supporting M, L, H, V, C, S, Q, T, A, Z (including compact 1-bit Arc flags like `a2 2 0 012 2`!)
  static Path _parseSvgPathData(String d) {
    final path = Path();
    final int len = d.length;
    int pos = 0;

    void skipSep() {
      while (pos < len) {
        final cu = d.codeUnitAt(pos);
        if (cu == 32 || cu == 9 || cu == 10 || cu == 13 || cu == 44) {
          pos++;
        } else {
          break;
        }
      }
    }

    bool isAsciiLetter(int cu) => (cu >= 65 && cu <= 90) || (cu >= 97 && cu <= 122);

    bool hasNextNumber() {
      skipSep();
      if (pos >= len) return false;
      final cu = d.codeUnitAt(pos);
      return (cu >= 48 && cu <= 57) || cu == 43 || cu == 45 || cu == 46;
    }

    double nextNum() {
      skipSep();
      if (pos >= len) return 0.0;
      final start = pos;
      if (pos < len && (d.codeUnitAt(pos) == 43 || d.codeUnitAt(pos) == 45)) {
        pos++;
      }
      bool hasDot = false;
      while (pos < len) {
        final cu = d.codeUnitAt(pos);
        if (cu >= 48 && cu <= 57) {
          pos++;
        } else if (cu == 46 && !hasDot) {
          hasDot = true;
          pos++;
        } else {
          break;
        }
      }
      if (pos < len && (d.codeUnitAt(pos) == 101 || d.codeUnitAt(pos) == 69)) {
        final expPos = pos;
        pos++;
        if (pos < len && (d.codeUnitAt(pos) == 43 || d.codeUnitAt(pos) == 45)) {
          pos++;
        }
        int digits = 0;
        while (pos < len && d.codeUnitAt(pos) >= 48 && d.codeUnitAt(pos) <= 57) {
          pos++;
          digits++;
        }
        if (digits == 0) pos = expPos;
      }
      if (pos == start) {
        pos++;
        return 0.0;
      }
      return double.tryParse(d.substring(start, pos)) ?? 0.0;
    }

    /// Reads strictly ONE 1-bit Arc flag ('0' or '1') so compact sequences like `012` parse as `0`, `1`, `2`!
    bool nextArcFlag() {
      skipSep();
      if (pos >= len) return false;
      final ch = d.codeUnitAt(pos);
      if (ch == 48) {
        pos++;
        return false;
      }
      if (ch == 49) {
        pos++;
        return true;
      }
      return nextNum() != 0;
    }

    String cmd = '';
    double cx = 0, cy = 0;
    double sx = 0, sy = 0;
    double lastCtrlX = 0, lastCtrlY = 0;
    String lastCmd = '';

    while (pos < len) {
      skipSep();
      if (pos >= len) break;
      final cu = d.codeUnitAt(pos);
      if (isAsciiLetter(cu)) {
        cmd = d[pos++];
      } else if (cmd.isEmpty || !hasNextNumber()) {
        pos++;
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
          final largeArc = nextArcFlag();
          final sweep = nextArcFlag();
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
// 4. FREE STOCK MEDIA SEARCH SERVICE
//    - Photos: Unsplash + Bing HD + Openverse (photograph) + Wikimedia + Pexels/Pixabay
//      Full pagination up to 220+ relevant results!
//    - Free PNG: Real Transparent Cutout PNGs (PNGEgg/PNGWing/PNGMart/PNGAll via Bing
//      Transparent filter + Openverse Raster PNGs + Wikimedia Raster PNGs + Pixabay)
//      STRICTLY NO ICONS! (Icons stay only in the Icons 200k tab)
//    - Icons (200k+): Iconify Vector-to-PNG (paginated crisp tintable icons)
// =============================================================================
class StockMediaService {
  static const String httpUserAgent =
      'FFmpegStudioPro/2.0 (https://github.com/ffmpeg-studio; desktop-image-studio)';

  static const String browserUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';

  static const Map<String, String> imageHeaders = {
    'User-Agent': browserUserAgent,
    'Accept': 'image/avif,image/webp,image/apng,image/png,image/*,*/*;q=0.8',
  };

  /// Blocked watermarked stock-agency domains so results stay clean & usable
  static const List<String> _watermarkedDomains = [
    'shutterstock.com',
    'istockphoto.com',
    'gettyimages.com',
    'alamy.com',
    'dreamstime.com',
    '123rf.com',
    'depositphotos.com',
    'bigstockphoto.com',
    'canstockphoto.com',
    'stock.adobe.com',
    'vecteezy.com',
    'vectorstock.com',
    'freepik.com/premium',
  ];

  /// Blocked flat-icon domains when searching REAL Transparent Cutout PNGs
  static const List<String> _iconOnlyDomains = [
    'flaticon.com',
    'icons8.com',
    'iconfinder.com',
    'fontawesome.com',
    'iconify.design',
    'svgrepo.com',
    'thenounproject.com',
    'iconscout.com',
    'uxwing.com',
    'iconduck.com',
    'iconsdb.com',
    'iconarchive.com',
  ];

  static bool _isBlockedUrl(String url, {required bool pngOnly}) {
    final low = url.toLowerCase();
    for (final d in _watermarkedDomains) {
      if (low.contains(d)) return true;
    }
    if (pngOnly) {
      for (final d in _iconOnlyDomains) {
        if (low.contains(d)) return true;
      }
      if (low.contains('/icon') || low.contains('favicon')) return true;
    }
    return false;
  }

  static Future<List<StockMediaItem>> search({
    required String query,
    required String category, // 'photos' | 'png' | 'icons'
    String sourceFilter = 'all',
    int page = 1,
  }) async {
    StockMediaKeys.ensureLoaded();
    final q = query.trim();
    if (q.isEmpty) return const [];

    if (category == 'icons') {
      return _searchIconify(q, page: page);
    }

    var results = await _searchPhotoOrPngPass(
      q,
      wantPng: category == 'png',
      sourceFilter: sourceFilter,
      page: page,
    );

    if (page == 1 && results.length < 6 && q.contains(' ')) {
      final firstWord = q.split(RegExp(r'\s+')).first.trim();
      if (firstWord.length >= 2) {
        final extra = await _searchPhotoOrPngPass(
          firstWord,
          wantPng: category == 'png',
          sourceFilter: sourceFilter,
          page: 1,
        );
        final seen = results.map((e) => e.downloadUrl).toSet();
        results = [
          ...results,
          for (final it in extra)
            if (seen.add(it.downloadUrl)) it,
        ];
      }
    }
    return results;
  }

  static Future<List<StockMediaItem>> _searchPhotoOrPngPass(
    String q, {
    required bool wantPng,
    required String sourceFilter,
    required int page,
  }) async {
    final futures = <Future<List<StockMediaItem>>>[];

    if (wantPng) {
      if ((sourceFilter == 'all' || sourceFilter == 'pixabay') &&
          StockMediaKeys.pixabayKey.isNotEmpty) {
        futures.add(_searchPixabay(q, StockMediaKeys.pixabayKey, pngOnly: true, page: page));
      }
      if (sourceFilter == 'all' || sourceFilter == 'cutouts') {
        futures.add(_searchBingImages(q, pngOnly: true, page: page));
      }
      if (sourceFilter == 'all' || sourceFilter == 'openverse') {
        futures.add(_searchOpenverse(q, pngOnly: true, page: page));
      }
      if (sourceFilter == 'all' || sourceFilter == 'wikimedia') {
        futures.add(_searchWikimedia(q, pngOnly: true, page: page));
      }
    } else {
      if ((sourceFilter == 'all' || sourceFilter == 'pexels') &&
          StockMediaKeys.pexelsKey.isNotEmpty) {
        futures.add(_searchPexels(q, StockMediaKeys.pexelsKey, page: page));
      }
      if ((sourceFilter == 'all' || sourceFilter == 'pixabay') &&
          StockMediaKeys.pixabayKey.isNotEmpty) {
        futures.add(_searchPixabay(q, StockMediaKeys.pixabayKey, pngOnly: false, page: page));
      }
      if (sourceFilter == 'all' || sourceFilter == 'unsplash') {
        futures.add(_searchUnsplashPublic(q, page: page));
      }
      if (sourceFilter == 'all' || sourceFilter == 'webhd') {
        futures.add(_searchBingImages(q, pngOnly: false, page: page));
      }
      if (sourceFilter == 'all' || sourceFilter == 'openverse') {
        futures.add(_searchOpenverse(q, pngOnly: false, page: page));
      }
      if (sourceFilter == 'all' || sourceFilter == 'wikimedia') {
        futures.add(_searchWikimedia(q, pngOnly: false, page: page));
      }
      if (sourceFilter == 'all' || sourceFilter == 'nasa') {
        futures.add(
          _searchNasaImages(q, page: page).timeout(
            const Duration(seconds: 14),
            onTimeout: () => const <StockMediaItem>[],
          ),
        );
      }
      if (sourceFilter == 'all' || sourceFilter == 'archive') {
        futures.add(
          _searchArchiveImages(q, page: page).timeout(
            const Duration(seconds: 14),
            onTimeout: () => const <StockMediaItem>[],
          ),
        );
      }
    }

    final batches = await Future.wait(futures);
    final merged = <StockMediaItem>[];
    final seen = <String>{};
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

  static Future<List<StockMediaItem>> _searchBingImages(
    String query, {
    required bool pngOnly,
    int page = 1,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent = browserUserAgent;
    try {
      final first = ((page - 1) * 35) + 1;
      final qText = pngOnly ? '$query transparent png cutout' : query;
      final qft = pngOnly
          ? '+filterui:photo-transparent'
          : '+filterui:imagesize-large+filterui:photo-photo';
      final uri = Uri.parse(
        'https://www.bing.com/images/async?q=${Uri.encodeQueryComponent(qText)}'
        '&first=$first&count=35&relp=35&qft=${Uri.encodeQueryComponent(qft)}'
        '&mmasync=1&adlt=moderate',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml,*/*');
      req.headers.set(HttpHeaders.acceptLanguageHeader, 'en-US,en;q=0.9');
      final resp = await req.close();
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return const [];
      }
      final html = await resp.transform(utf8.decoder).join();

      final attrRe = RegExp(r'\bm="(\{[^"]+\})"');
      final out = <StockMediaItem>[];
      final seen = <String>{};

      for (final match in attrRe.allMatches(html)) {
        final rawEsc = match.group(1);
        if (rawEsc == null || rawEsc.isEmpty) continue;
        final jsonStr = rawEsc
            .replaceAll('&quot;', '"')
            .replaceAll('&amp;', '&')
            .replaceAll('&#39;', "'")
            .replaceAll('&lt;', '<')
            .replaceAll('&gt;', '>');
        try {
          final map = jsonDecode(jsonStr);
          if (map is! Map) continue;
          final murl = (map['murl'] ?? '').toString().trim();
          final turl = (map['turl'] ?? '').toString().trim();
          final title = (map['t'] ?? query).toString().trim();
          if (murl.isEmpty || !murl.startsWith('http')) continue;
          if (_isBlockedUrl(murl, pngOnly: pngOnly)) continue;
          if (!seen.add(murl)) continue;

          final lowUrl = murl.toLowerCase();
          if (lowUrl.contains('.svg') || lowUrl.contains('.gif')) continue;
          if (pngOnly) {
            final looksPng = lowUrl.contains('.png') ||
                lowUrl.contains('pngegg') ||
                lowUrl.contains('pngwing') ||
                lowUrl.contains('pngmart') ||
                lowUrl.contains('pngall') ||
                lowUrl.contains('purepng') ||
                lowUrl.contains('stickpng') ||
                lowUrl.contains('freepng') ||
                lowUrl.contains('pngimg') ||
                lowUrl.contains('nicepng') ||
                lowUrl.contains('cleanpng') ||
                lowUrl.contains('kindpng') ||
                lowUrl.contains('pngplay') ||
                lowUrl.contains('pngarts');
            if (!looksPng) continue;
          }

          final thumb = turl.startsWith('http') ? turl : murl;
          String sourceLabel = pngOnly ? 'PNG Cutout' : 'HD Stock';
          if (lowUrl.contains('pngegg')) {
            sourceLabel = 'PNGEgg';
          } else if (lowUrl.contains('pngwing')) {
            sourceLabel = 'PNGWing';
          } else if (lowUrl.contains('pngmart')) {
            sourceLabel = 'PNGMart';
          } else if (lowUrl.contains('pngall')) {
            sourceLabel = 'PNGAll';
          } else if (lowUrl.contains('pngimg')) {
            sourceLabel = 'PNGImg';
          } else if (lowUrl.contains('purepng')) {
            sourceLabel = 'PurePNG';
          } else if (lowUrl.contains('stickpng')) {
            sourceLabel = 'StickPNG';
          } else if (lowUrl.contains('unsplash')) {
            sourceLabel = 'Unsplash';
          } else if (lowUrl.contains('pexels')) {
            sourceLabel = 'Pexels';
          } else if (lowUrl.contains('pixabay')) {
            sourceLabel = 'Pixabay';
          }

          out.add(StockMediaItem(
            id: 'bg_${page}_${murl.hashCode.abs()}',
            title: title.isEmpty ? query : title,
            source: sourceLabel,
            thumbUrl: thumb,
            fullResUrl: murl,
            isTransparentPng: pngOnly,
          ));
        } catch (_) {}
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

  static Future<List<StockMediaItem>> _searchUnsplashPublic(
    String query, {
    int page = 1,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 11)
      ..userAgent = browserUserAgent;
    try {
      final uri = Uri.parse(
        'https://unsplash.com/napi/search/photos?query=${Uri.encodeQueryComponent(query)}'
        '&per_page=30&page=$page',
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
        if (item['premium'] == true || item['plus'] == true) continue;
        final urls = item['urls'];
        if (urls is! Map) continue;
        final thumb = (urls['small'] ?? urls['thumb'] ?? urls['regular'] ?? '')
            .toString()
            .trim();
        // Highest-res first: raw (original) -> full -> regular. Never small/thumb.
        final fullCandidates = _dedupeUrls([
          urls['raw'],
          urls['full'],
          urls['regular'],
        ]);
        if (thumb.isEmpty || fullCandidates.isEmpty) continue;
        final full = fullCandidates.first;
        final title = (item['alt_description'] ?? item['description'] ?? query)
            .toString()
            .trim();
        out.add(StockMediaItem(
          id: 'un_${item['id'] ?? full.hashCode}',
          title: title.isEmpty ? query : title,
          source: 'Unsplash',
          thumbUrl: thumb,
          fullResUrl: full,
          fullResFallbacks: fullCandidates.skip(1).toList(growable: false),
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

  static Future<List<StockMediaItem>> _searchPexels(
    String query,
    String apiKey, {
    int page = 1,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = Uri.parse(
        'https://api.pexels.com/v1/search?query=${Uri.encodeQueryComponent(query)}'
        '&per_page=30&page=$page',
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
        final thumb = (src['medium'] ?? src['small'] ?? src['tiny'] ?? '')
            .toString()
            .trim();
        // Pexels full-res priority ONLY: original -> large2x -> large.
        // Never fall back to tiny/small/medium preview URLs for downloads.
        final fullCandidates = _dedupeUrls([
          src['original'],
          src['large2x'],
          src['large'],
        ]);
        if (thumb.isEmpty || fullCandidates.isEmpty) continue;
        out.add(StockMediaItem(
          id: 'px_${pItem['id']}',
          title: (pItem['alt'] ?? query).toString().trim().isEmpty
              ? 'Pexels Photo ${pItem['id']}'
              : (pItem['alt'] ?? '').toString().trim(),
          source: 'Pexels',
          thumbUrl: thumb,
          fullResUrl: fullCandidates.first,
          fullResFallbacks: fullCandidates.skip(1).toList(growable: false),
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
    int page = 1,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final imgType = pngOnly ? 'all' : 'photo';
      final uri = Uri.parse(
        'https://pixabay.com/api/?key=${Uri.encodeQueryComponent(apiKey)}'
        '&q=${Uri.encodeQueryComponent(query)}'
        '&image_type=$imgType&per_page=30&page=$page&safesearch=true'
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
        final preview = (h['previewURL'] ?? h['webformatURL'] ?? '')
            .toString()
            .trim();
        // Pixabay full-res priority: imageURL/fullHDURL, else largeImageURL.
        // previewURL/webformatURL are grid-only previews and never downloads.
        final fullCandidates = _dedupeUrls([
          h['imageURL'],
          h['fullHDURL'],
          h['largeImageURL'],
        ]);
        if (fullCandidates.isEmpty) continue;
        final full = fullCandidates.first;
        var thumb = preview;
        if (thumb.isEmpty) {
          thumb = (h['webformatURL'] ?? h['previewURL'] ?? full).toString();
        }
        out.add(StockMediaItem(
          id: 'pb_${h['id']}',
          title: (h['tags'] ?? query).toString(),
          source: 'Pixabay',
          thumbUrl: thumb,
          fullResUrl: full,
          fullResFallbacks: fullCandidates.skip(1).toList(growable: false),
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
    int page = 1,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 14)
      ..userAgent = httpUserAgent;
    try {
      if (page > 10) return const [];
      final extra = pngOnly ? '&extension=png' : '&category=photograph';
      final uri = Uri.parse(
        'https://api.openverse.org/v1/images/?q=${Uri.encodeQueryComponent(query)}'
        '&page_size=20&page=$page&format=json$extra',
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
        final rawThumb = (it['thumbnail'] ?? '').toString().trim();
        final thumb = rawThumb.isNotEmpty ? rawThumb : full;
        if (full.isEmpty || thumb.isEmpty) continue;
        final lowUrl = full.toLowerCase();
        if (lowUrl.endsWith('.svg') ||
            lowUrl.endsWith('.tif') ||
            lowUrl.endsWith('.tiff') ||
            _isBlockedUrl(full, pngOnly: pngOnly)) {
          continue;
        }
        final iw = (it['width'] is num) ? (it['width'] as num).toInt() : 0;
        final ih = (it['height'] is num) ? (it['height'] as num).toInt() : 0;
        if ((iw > 0 && iw < 280) || (ih > 0 && ih < 280)) continue;
        final title = (it['title'] ?? query).toString().trim();
        final lowTitle = title.toLowerCase();
        if (pngOnly && (lowTitle.contains('icon') || lowTitle.contains('map of') || lowTitle.contains('chart'))) {
          continue;
        }
        out.add(StockMediaItem(
          id: 'ov_${it['id'] ?? full.hashCode}',
          title: title.isEmpty ? query : title,
          source: 'Openverse',
          thumbUrl: thumb,
          fullResUrl: full,
          width: iw,
          height: ih,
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
    int page = 1,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 14)
      ..userAgent = httpUserAgent;
    try {
      final offset = (page - 1) * 28;
      final searchStr = pngOnly ? '$query transparent png' : query;
      final uri = Uri.parse(
        'https://commons.wikimedia.org/w/api.php?action=query'
        '&generator=search&gsrnamespace=6&gsrlimit=28&gsroffset=$offset'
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
        final rawUrl = (info['url'] ?? '').toString().trim();
        final isSvg =
            mime == 'image/svg+xml' || rawUrl.toLowerCase().contains('.svg');
        if (pngOnly) {
          if (mime != 'image/png' && !isSvg) continue;
        } else {
          if (mime != 'image/jpeg' &&
              mime != 'image/jpg' &&
              mime != 'image/webp' &&
              mime != 'image/png' &&
              !isSvg) {
            continue;
          }
        }
        final rawW = (info['width'] is num) ? (info['width'] as num).toInt() : 0;
        final rawH = (info['height'] is num) ? (info['height'] as num).toInt() : 0;
        if (rawW > 0 && rawW < 300) continue;
        if (rawH > 0 && rawH < 240) continue;

        final thumbRaw = (info['thumburl'] ?? '').toString().trim();
        final thumb = thumbRaw.isNotEmpty ? thumbRaw : rawUrl;
        if (thumb.isEmpty) continue;

        final List<String> fullCandidates;
        if (isSvg) {
          // SVG cannot be decoded directly by Flutter: request a high-res
          // raster render (4096px -> 2048px) instead of the 800px grid thumb.
          final renderSrc = thumbRaw.isNotEmpty ? thumbRaw : thumb;
          final hi4096 = _wikimediaRenderUrl(renderSrc, 4096);
          final hi2048 = _wikimediaRenderUrl(renderSrc, 2048);
          fullCandidates = _dedupeUrls([hi4096 ?? hi2048, hi2048, hi4096]);
          if (fullCandidates.isEmpty) continue;
        } else {
          // Original file is always primary; only add a high-res 2048px
          // render fallback (never the 800px preview thumbnail).
          final hi2048 = _wikimediaRenderUrl(thumbRaw, 2048);
          fullCandidates = _dedupeUrls([rawUrl, hi2048]);
          if (fullCandidates.isEmpty) continue;
        }

        final rawTitle = (v['title'] ?? query).toString();
        final cleanTitle = rawTitle
            .replaceFirst(RegExp(r'^File:', caseSensitive: false), '')
            .replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '')
            .replaceAll('_', ' ')
            .trim();
        final lowT = cleanTitle.toLowerCase();
        if (pngOnly && (lowT.contains('icon') || lowT.contains('flag') || lowT.contains('map') || lowT.contains('diagram'))) {
          continue;
        }
        out.add(StockMediaItem(
          id: 'wm_${v['pageid'] ?? fullCandidates.first.hashCode}',
          title: cleanTitle.isEmpty ? query : cleanTitle,
          source: 'Wikimedia',
          thumbUrl: thumb,
          fullResUrl: fullCandidates.first,
          fullResFallbacks: fullCandidates.skip(1).toList(growable: false),
          width: rawW > 0
              ? rawW
              : ((info['thumbwidth'] is num) ? (info['thumbwidth'] as num).toInt() : 0),
          height: rawH > 0
              ? rawH
              : ((info['thumbheight'] is num) ? (info['thumbheight'] as num).toInt() : 0),
          isTransparentPng: mime == 'image/png' || isSvg,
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

  // ---------------------------------------------------------------------------
  // NASA IMAGES API (manifest-based full-res: ~orig.jpg/~orig.png -> ~large -> ~medium)
  // Never uses search links[0].href (a ~thumb preview) as the download URL.
  // ---------------------------------------------------------------------------
  static Future<List<StockMediaItem>> _searchNasaImages(
    String query, {
    int page = 1,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = httpUserAgent;
    try {
      final uri = Uri.parse(
        'https://images-api.nasa.gov/search?q=${Uri.encodeQueryComponent(query)}'
        '&media_type=image&page=$page&page_size=16',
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
      final items = decoded['collection']?['items'];
      if (items is! List || items.isEmpty) return const [];

      final futures = <Future<StockMediaItem?>>[];
      for (final raw in items.take(10)) {
        if (raw is! Map) continue;
        final dataList = raw['data'];
        if (dataList is! List ||
            dataList.isEmpty ||
            dataList.first is! Map) {
          continue;
        }
        final data = dataList.first as Map;
        final nasaId = (data['nasa_id'] ?? '').toString().trim();
        if (nasaId.isEmpty) continue;
        final title = (data['title'] ?? query).toString().trim();

        String thumb = '';
        final links = raw['links'];
        if (links is List) {
          for (final l in links) {
            if (l is! Map) continue;
            final href = (l['href'] ?? '').toString().trim();
            if (href.isEmpty) continue;
            final isPreview = l['render'] == 'image' || l['rel'] == 'preview';
            if (isPreview || thumb.isEmpty) {
              thumb = href;
              if (isPreview) break;
            }
          }
        }
        final manifestHref = (raw['href'] ?? '').toString().trim();
        futures.add(
          _resolveNasaImage(
            nasaId,
            title.isEmpty ? nasaId : title,
            thumb,
            manifestHref: manifestHref,
            data: data,
          ),
        );
      }
      final resolved = await Future.wait(futures);
      return resolved.whereType<StockMediaItem>().toList();
    } catch (_) {
      return const [];
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  static Future<StockMediaItem?> _resolveNasaImage(
    String nasaId,
    String title,
    String thumb, {
    required String manifestHref,
    Map? data,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent = httpUserAgent;
    try {
      final manifestUrls = _dedupeUrls([
        if (manifestHref.startsWith('http') &&
            (manifestHref.endsWith('.json') ||
                manifestHref.contains('/asset/')))
          manifestHref,
        'https://images-api.nasa.gov/asset/${Uri.encodeComponent(nasaId)}',
        'https://images-api.nasa.gov/asset/${Uri.encodeComponent(nasaId)}/collection.json',
      ]);
      var manifest = <String>[];
      for (final mUrl in manifestUrls) {
        try {
          final req = await client.getUrl(Uri.parse(mUrl));
          req.headers.set(HttpHeaders.acceptHeader, 'application/json');
          final resp = await req.close().timeout(const Duration(seconds: 8));
          if (resp.statusCode != 200) {
            await resp.drain<void>();
            continue;
          }
          final body = await resp.transform(utf8.decoder).join();
          final decoded = jsonDecode(body);
          final collection = decoded is Map
              ? (decoded['collection'] ?? decoded)
              : null;
          final items = collection is Map ? collection['items'] : null;
          if (items is! List) continue;
          final found = <String>[];
          for (final f in items) {
            final href = f is Map
                ? (f['href'] ?? '').toString().trim()
                : f.toString().trim();
            if (href.isNotEmpty) {
              found.add(href.replaceFirst('http://', 'https://'));
            }
          }
          if (found.isNotEmpty) {
            manifest = found;
            break;
          }
        } catch (_) {}
      }
      if (manifest.isEmpty) return null;

      final orig = <String>[];
      final large = <String>[];
      final medium = <String>[];
      for (final href in manifest) {
        final low = href.toLowerCase();
        final path = Uri.tryParse(href)?.path.toLowerCase() ?? low;
        final isJpg = path.endsWith('.jpg') || path.endsWith('.jpeg');
        final isPng = path.endsWith('.png');
        if (!isJpg && !isPng) continue;
        if (low.contains('~thumb') || low.contains('~small')) continue;
        if (low.contains('~orig')) {
          orig.add(href);
        } else if (low.contains('~large')) {
          large.add(href);
        } else if (low.contains('~medium')) {
          medium.add(href);
        }
      }
      final candidates = _dedupeUrls([...orig, ...large, ...medium]);
      if (candidates.isEmpty) return null;

      var safeThumb = thumb.replaceFirst('http://', 'https://').trim();
      if (safeThumb.isEmpty) {
        safeThumb = candidates.first.replaceFirst(
          RegExp(r'~(orig|large|medium)(?=\.)', caseSensitive: false),
          '~thumb',
        );
      }
      final w = (data?['width'] is num) ? (data!['width'] as num).toInt() : 0;
      final h = (data?['height'] is num) ? (data!['height'] as num).toInt() : 0;
      return StockMediaItem(
        id: 'nasa_$nasaId',
        title: title,
        source: 'NASA',
        thumbUrl: safeThumb,
        fullResUrl: candidates.first,
        fullResFallbacks: candidates.skip(1).toList(growable: false),
        width: w,
        height: h,
        isTransparentPng: candidates.first.toLowerCase().endsWith('.png'),
      );
    } catch (_) {
      return null;
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  // ---------------------------------------------------------------------------
  // ARCHIVE.ORG IMAGES (metadata-picked original JPEG/PNG, never _thumb.jpg)
  // ---------------------------------------------------------------------------
  static Future<List<StockMediaItem>> _searchArchiveImages(
    String query, {
    int page = 1,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent = httpUserAgent;
    try {
      final safeQ = query.replaceAll('"', '').trim();
      final qParam = 'mediatype:image AND ($safeQ)';
      final uri = Uri.parse(
        'https://archive.org/advancedsearch.php?q=${Uri.encodeQueryComponent(qParam)}'
        '&fl[]=identifier&fl[]=title&fl[]=downloads'
        '&sort[]=downloads+desc&rows=6&page=$page&output=json',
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
      final docs = decoded['response']?['docs'];
      if (docs is! List || docs.isEmpty) return const [];

      final futures = <Future<StockMediaItem?>>[];
      for (final d in docs.take(6)) {
        if (d is! Map) continue;
        final id = (d['identifier'] ?? '').toString().trim();
        if (id.isEmpty) continue;
        final rawTitle = (d['title'] ?? id).toString().trim();
        futures.add(_resolveArchiveImage(id, rawTitle.isEmpty ? id : rawTitle));
      }
      final resolved = await Future.wait(futures);
      return resolved.whereType<StockMediaItem>().toList();
    } catch (_) {
      return const [];
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  static Future<StockMediaItem?> _resolveArchiveImage(
    String identifier,
    String title,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent = httpUserAgent;
    try {
      final uri = Uri.parse(
        'https://archive.org/metadata/${Uri.encodeComponent(identifier)}',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close().timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) {
        await resp.drain<void>();
        return null;
      }
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      final files = decoded is Map ? (decoded['files'] ?? decoded['result']) : null;
      if (files is! List) return null;

      final scored = <({String url, String name, int w, int h, int score})>[];
      final seenNames = <String>{};
      for (final f in files) {
        if (f is! Map) continue;
        final name = (f['name'] ?? '').toString().trim();
        if (name.isEmpty || name.startsWith('.')) continue;
        final low = name.toLowerCase();
        if (!(low.endsWith('.jpg') ||
            low.endsWith('.jpeg') ||
            low.endsWith('.png'))) {
          continue;
        }
        // Never pick Archive.org-generated thumbnails as full-res downloads.
        if (low.contains('__ia_thumb') ||
            low.contains('_thumb') ||
            low.contains('thumb.') ||
            low.contains('thumbnail') ||
            low.contains('/thumb')) {
          continue;
        }
        final format = (f['format'] ?? '').toString().toLowerCase();
        if (format.contains('thumbnail')) continue;
        if (!seenNames.add(name)) continue;

        final fw = int.tryParse('${f['width'] ?? ''}') ?? 0;
        final fh = int.tryParse('${f['height'] ?? ''}') ?? 0;
        final size = int.tryParse('${f['size'] ?? ''}') ?? 0;
        final source = (f['source'] ?? '').toString().toLowerCase();
        final isOriginalName = !low.contains('_small') &&
            !low.contains('_medium') &&
            !low.contains('_large') &&
            !low.contains('_preview') &&
            !low.contains('_derivative');
        var score = size;
        if (fw > 0 && fh > 0) score = fw * fh * 1000 + size;
        if (isOriginalName) score += 1000000000000;
        if (source == 'original') score += 2000000000000;
        if (low.contains('_large')) score += 1000000000;

        scored.add((
          url:
              'https://archive.org/download/${Uri.encodeComponent(identifier)}/${Uri.encodeComponent(name)}',
          name: name,
          w: fw,
          h: fh,
          score: score,
        ));
      }
      if (scored.isEmpty) return null;
      scored.sort((a, b) => b.score.compareTo(a.score));
      final candidates = _dedupeUrls(scored.take(5).map((e) => e.url));
      if (candidates.isEmpty) return null;
      final best = scored.first;
      return StockMediaItem(
        id: 'arc_$identifier',
        title: title,
        source: 'Archive',
        thumbUrl:
            'https://archive.org/services/img/${Uri.encodeComponent(identifier)}',
        fullResUrl: candidates.first,
        fullResFallbacks: candidates.skip(1).toList(growable: false),
        width: best.w,
        height: best.h,
        isTransparentPng: best.name.toLowerCase().endsWith('.png'),
      );
    } catch (_) {
      return null;
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  static Future<List<StockMediaItem>> _searchIconify(
    String query, {
    int page = 1,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent = httpUserAgent;
    try {
      final start = (page - 1) * 60;
      final uri = Uri.parse(
        'https://api.iconify.design/search?query=${Uri.encodeQueryComponent(query)}'
        '&limit=60&start=$start',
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
          fullResUrl: id,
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

  static String? _detectImageExtFromBytes(List<int> b) {
    if (b.length < 12) return null;
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
      return 'png';
    }
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
      return 'jpg';
    }
    if (b[0] == 0x52 &&
        b[1] == 0x49 &&
        b[2] == 0x46 &&
        b[3] == 0x46 &&
        b[8] == 0x57 &&
        b[9] == 0x45 &&
        b[10] == 0x42 &&
        b[11] == 0x50) {
      return 'webp';
    }
    if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x38) {
      return 'gif';
    }
    return null;
  }

  static const int _minFullResPx = 320;

  static int _stableHash(String input) {
    var h = 0x811c9dc5;
    for (final c in input.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0x7fffffff;
    }
    return h;
  }

  /// Separate disk cache folders for preview thumbnails (`thumb_`) and
  /// full-resolution downloads (`full_`) so full-res files can never collide
  /// with or be replaced by low-res preview cache entries.
  static Directory stockCacheDir({required bool full}) {
    final root = Directory(
      p.join(Directory.systemTemp.path, 'studio_stock_downloads'),
    );
    final dir = Directory(p.join(root.path, full ? 'full' : 'thumb'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// Stable, namespaced cache key: `thumb_...` for previews and `full_...`
  /// for full-resolution downloads.
  static String cacheKeyFor(
    StockMediaItem item, {
    required bool full,
    String? url,
    String extra = '',
  }) {
    final target = url ?? (full ? item.fullResUrl : item.thumbUrl);
    final raw =
        '${full ? 'full_' : 'thumb_'}_${item.source}_${item.id}_${_stableHash('$target|$extra')}';
    return raw.replaceAll(RegExp(r'[^\w\-.]'), '_');
  }

  static File? _findCachedFile(Directory dir, String key) {
    if (!dir.existsSync()) return null;
    final prefix = '$key.';
    for (final ent in dir.listSync(followLinks: false)) {
      if (ent is File && p.basename(ent.path).startsWith(prefix)) return ent;
    }
    return null;
  }

  static Future<({int width, int height})?> _probeImageDimensions(
    Uint8List bytes,
  ) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final w = descriptor.width;
      final h = descriptor.height;
      if (w <= 0 || h <= 0) return null;
      return (width: w, height: h);
    } catch (_) {
      return null;
    } finally {
      try {
        descriptor?.dispose();
      } catch (_) {}
      try {
        buffer?.dispose();
      } catch (_) {}
    }
  }

  static Future<({int width, int height})?> _validateCachedFile(File file) async {
    try {
      final bytes = await file.readAsBytes();
      if (_detectImageExtFromBytes(bytes) == null) return null;
      final dims = await _probeImageDimensions(Uint8List.fromList(bytes));
      if (dims == null) return null;
      if (math.max(dims.width, dims.height) < _minFullResPx) return null;
      return dims;
    } catch (_) {
      return null;
    }
  }

  static Future<
      ({List<int> bytes, String ext, int width, int height})?>
      _fetchValidImageBytes(
    HttpClient client,
    String urlStr,
  ) async {
    try {
      Uri cur = Uri.parse(urlStr);
      for (int hop = 0; hop < 6; hop++) {
        final req =
            await client.getUrl(cur).timeout(const Duration(seconds: 15));
        req.followRedirects = false;
        req.headers.set(
          HttpHeaders.acceptHeader,
          'image/avif,image/webp,image/png,image/jpeg,image/*,*/*;q=0.8',
        );
        req.headers.set(
          HttpHeaders.refererHeader,
          '${cur.scheme}://${cur.host}/',
        );
        final resp = await req.close().timeout(const Duration(seconds: 20));
        if (resp.isRedirect &&
            resp.headers.value(HttpHeaders.locationHeader) != null) {
          final loc = resp.headers.value(HttpHeaders.locationHeader)!;
          await resp.drain<void>();
          cur = cur.resolve(loc);
          continue;
        }
        if (resp.statusCode != 200) {
          await resp.drain<void>();
          return null;
        }
        final contentType =
            (resp.headers.value(HttpHeaders.contentTypeHeader) ?? '')
                .toLowerCase();
        if (contentType.contains('text/html') ||
            contentType.contains('application/json')) {
          await resp.drain<void>();
          return null;
        }
        final bytes = <int>[];
        final deadline = DateTime.now().add(const Duration(seconds: 35));
        await for (final chunk
            in resp.timeout(const Duration(seconds: 15))) {
          if (DateTime.now().isAfter(deadline)) return null;
          bytes.addAll(chunk);
          if (bytes.length > 45 * 1024 * 1024) return null;
        }
        if (bytes.isEmpty) return null;
        // Reject HTML error pages / non-image payloads by magic bytes.
        final detExt = _detectImageExtFromBytes(bytes);
        if (detExt == null) return null;
        // Decode real dimensions asynchronously to reject corrupt/tiny images.
        final dims = await _probeImageDimensions(Uint8List.fromList(bytes));
        if (dims == null) return null;
        if (math.max(dims.width, dims.height) < _minFullResPx) return null;
        return (
          bytes: bytes,
          ext: detExt,
          width: dims.width,
          height: dims.height,
        );
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Downloads the highest-resolution original with ordered full-res fallbacks.
  /// NEVER falls back to [StockMediaItem.thumbUrl]. Returns metadata so the UI
  /// can show a non-blocking notice when a lower fallback source was used.
  static Future<StockDownloadResult> downloadFullRes(
    StockMediaItem item, {
    Color? iconTintColor,
  }) async {
    final fullDir = stockCacheDir(full: true);

    if (item.isIconifyIcon && item.iconifyId != null) {
      final tintKey = iconTintColor?.value.toString() ?? 'orig';
      final key = cacheKeyFor(
        item,
        full: true,
        url: 'iconify:${item.iconifyId}',
        extra: '512_$tintKey',
      );
      final cached = _findCachedFile(fullDir, key);
      if (cached != null) {
        final dims = await _validateCachedFile(cached);
        if (dims != null) {
          return StockDownloadResult(
            localPath: cached.path,
            usedUrl: 'iconify:${item.iconifyId}',
            usedFallback: false,
            width: dims.width,
            height: dims.height,
          );
        }
        try {
          cached.deleteSync();
        } catch (_) {}
      }
      final pngBytes = await PsSvgIconRenderer.renderIconToPngBytes(
        iconId: item.iconifyId!,
        sizePx: 512,
        tintColor: iconTintColor,
      );
      if (pngBytes == null || pngBytes.isEmpty) {
        throw Exception('Could not render icon "${item.title}".');
      }
      final dims = await _probeImageDimensions(Uint8List.fromList(pngBytes));
      final outPath = p.join(fullDir.path, '$key.png');
      final tmpFile = File('$outPath.tmp');
      await tmpFile.writeAsBytes(pngBytes, flush: true);
      final target = File(outPath);
      try {
        if (target.existsSync()) target.deleteSync();
      } catch (_) {}
      await tmpFile.rename(outPath);
      return StockDownloadResult(
        localPath: outPath,
        usedUrl: 'iconify:${item.iconifyId}',
        usedFallback: false,
        width: dims?.width ?? 512,
        height: dims?.height ?? 512,
      );
    }

    final candidates = item.downloadCandidates;
    if (candidates.isEmpty) {
      throw Exception(
        'No full-resolution download URL available for "${item.title}".',
      );
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..userAgent = browserUserAgent;
    try {
      for (var i = 0; i < candidates.length; i++) {
        final url = candidates[i];
        final key = cacheKeyFor(item, full: true, url: url);
        final existing = _findCachedFile(fullDir, key);
        if (existing != null) {
          final dims = await _validateCachedFile(existing);
          if (dims != null) {
            return StockDownloadResult(
              localPath: existing.path,
              usedUrl: url,
              usedFallback: i > 0,
              width: dims.width,
              height: dims.height,
            );
          }
          try {
            existing.deleteSync();
          } catch (_) {}
        }
        final fetched = await _fetchValidImageBytes(client, url);
        if (fetched == null) continue;
        final outPath = p.join(fullDir.path, '$key.${fetched.ext}');
        final tmpFile = File('$outPath.tmp');
        await tmpFile.writeAsBytes(fetched.bytes, flush: true);
        final target = File(outPath);
        try {
          if (target.existsSync()) target.deleteSync();
        } catch (_) {}
        await tmpFile.rename(outPath);
        return StockDownloadResult(
          localPath: outPath,
          usedUrl: url,
          usedFallback: i > 0,
          width: fetched.width,
          height: fetched.height,
        );
      }
      throw Exception(
        'Could not download a valid full-resolution image for "${item.title}" '
        '(all full-resolution sources failed; preview thumbnails are never inserted).',
      );
    } finally {
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }

  static Future<String> downloadToTempFile(
    StockMediaItem item, {
    Color? iconTintColor,
  }) async {
    final result = await downloadFullRes(item, iconTintColor: iconTintColor);
    return result.localPath;
  }
}

/// Subtle Checkerboard Painter for Free PNG Cutout Tiles (just like PNGEgg / PNGTree!)
class _StockPngCheckerPainter extends CustomPainter {
  const _StockPngCheckerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF1D2028),
    );
    const double step = 8.0;
    final light = Paint()..color = const Color(0xFF282C37);
    for (double y = 0; y < size.height; y += step) {
      final row = y ~/ step;
      for (double x = (row.isEven ? 0 : step); x < size.width; x += step * 2) {
        canvas.drawRect(
          Rect.fromLTWH(
            x,
            y,
            math.min(step, size.width - x),
            math.min(step, size.height - y),
          ),
          light,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StockPngCheckerPainter old) => false;
}

// =============================================================================
// 5. EMBEDDED STOCK IMAGES, REAL TRANSPARENT PNGs & FREE ICONS BROWSER PANEL
//    Supports Infinite Scroll & Load More up to 220+ Results!
// =============================================================================
class ImageStudioStockPanel extends StatefulWidget {
  final Future<void> Function(String localPath) onAddToCanvas;
  final void Function(String message) onStatus;
  final ScrollController? scrollController;

  const ImageStudioStockPanel({
    super.key,
    required this.onAddToCanvas,
    required this.onStatus,
    this.scrollController,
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

  static const int _maxResultsCap = 220;

  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode(debugLabel: 'StockSearchInput');

  String _category = 'photos';
  String _sourceFilter = 'all';
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _currentPage = 1;
  int _searchGeneration = 0;
  String? _downloadingItemId;
  String? _errorMsg;
  List<StockMediaItem> _results = const [];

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
      'Fire Flame',
      'Smoke',
      'Gold Crown',
      'Tree',
      'Red Ribbon',
      'Lightning',
      'Car',
      'Flower',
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
    widget.scrollController?.addListener(_onParentScroll);
    _searchCtrl.text = 'studio background';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _runSearch();
    });
  }

  @override
  void didUpdateWidget(covariant ImageStudioStockPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController?.removeListener(_onParentScroll);
      widget.scrollController?.addListener(_onParentScroll);
    }
  }

  @override
  void dispose() {
    widget.scrollController?.removeListener(_onParentScroll);
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onParentScroll() {
    final sc = widget.scrollController;
    if (sc == null || !sc.hasClients) return;
    if (_loading || _loadingMore || !_hasMore || _results.isEmpty) return;
    if (_results.length >= _maxResultsCap) return;
    if (sc.position.pixels >= sc.position.maxScrollExtent - 340) {
      _loadMore();
    }
  }

  Future<void> _runSearch([String? overrideQuery]) async {
    final q = (overrideQuery ?? _searchCtrl.text).trim();
    if (overrideQuery != null) {
      _searchCtrl.text = overrideQuery;
    }
    if (q.isEmpty) return;

    final gen = ++_searchGeneration;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _currentPage = 1;
      _hasMore = true;
      _errorMsg = null;
    });

    try {
      final list = await StockMediaService.search(
        query: q,
        category: _category,
        sourceFilter: _sourceFilter,
        page: 1,
      );
      if (!mounted || gen != _searchGeneration) return;
      setState(() {
        _results = list;
        _loading = false;
        _hasMore = list.isNotEmpty && list.length < _maxResultsCap;
        if (list.isEmpty) {
          _errorMsg = 'No results found for "$q". Try another keyword.';
        }
      });
      if (_category == 'icons' && list.isNotEmpty) {
        _prewarmIconThumbnails(list);
      }
    } catch (e) {
      if (!mounted || gen != _searchGeneration) return;
      setState(() {
        _loading = false;
        _errorMsg = 'Search error: $e';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    if (_results.length >= _maxResultsCap) {
      setState(() => _hasMore = false);
      return;
    }
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;

    final gen = _searchGeneration;
    final nextPage = _currentPage + 1;
    setState(() => _loadingMore = true);

    try {
      final more = await StockMediaService.search(
        query: q,
        category: _category,
        sourceFilter: _sourceFilter,
        page: nextPage,
      );
      if (!mounted || gen != _searchGeneration) return;
      final seen = _results.map((e) => e.downloadUrl).toSet();
      final fresh = <StockMediaItem>[
        for (final it in more)
          if (seen.add(it.downloadUrl)) it,
      ];
      setState(() {
        _currentPage = nextPage;
        _results = [..._results, ...fresh];
        _loadingMore = false;
        _hasMore = fresh.isNotEmpty &&
            _results.length < _maxResultsCap &&
            nextPage < 9;
      });
      if (_category == 'icons' && fresh.isNotEmpty) {
        _prewarmIconThumbnails(fresh);
      }
    } catch (_) {
      if (!mounted || gen != _searchGeneration) return;
      setState(() {
        _loadingMore = false;
        _hasMore = false;
      });
    }
  }

  Future<void> _prewarmIconThumbnails(List<StockMediaItem> items) async {
    final colorKey = _iconColor?.value.toString() ?? 'orig';
    for (final it in items.where((e) => e.isIconifyIcon).take(60)) {
      if (!mounted) break;
      final k = '${it.iconifyId}_$colorKey';
      if (_iconThumbCache.containsKey(k)) continue;
      if (it.iconifyId == null) continue;
      final bytes = await PsSvgIconRenderer.renderIconToPngBytes(
        iconId: it.iconifyId!,
        sizePx: 112,
        tintColor: _iconColor,
      );
      if (bytes != null && mounted) {
        setState(() {
          if (_iconThumbCache.length >= 160) {
            _iconThumbCache.remove(_iconThumbCache.keys.first);
          }
          _iconThumbCache[k] = bytes;
        });
      }
    }
  }

  void _showFallbackNotice(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
        backgroundColor: const Color(0xFF2B2F3A),
        content: Text(
          message,
          style: const TextStyle(fontSize: 11, color: _text),
        ),
      ),
    );
  }

  Future<void> _handleAddToCanvas(StockMediaItem item) async {
    if (_downloadingItemId != null) return;
    setState(() => _downloadingItemId = item.id);
    widget.onStatus(
      'Downloading full quality: "${item.title}" (${item.source})...',
    );
    try {
      final result = await StockMediaService.downloadFullRes(
        item,
        iconTintColor: _category == 'icons' ? _iconColor : null,
      );
      if (!mounted) return;
      await widget.onAddToCanvas(result.localPath);
      if (!mounted) return;
      if (result.usedFallback) {
        final msg =
            'Original full-resolution source unavailable — added next-best '
            '${result.width}×${result.height} image from ${item.source}.';
        widget.onStatus(msg);
        _showFallbackNotice(msg);
      } else {
        widget.onStatus(
          'Added "${item.title}" to Canvas at full quality '
          '(${result.width}×${result.height})!',
        );
      }
    } catch (e) {
      widget.onStatus('Stock Download Error: $e');
    } finally {
      if (mounted) setState(() => _downloadingItemId = null);
    }
  }

  Future<void> _handleSaveToComputer(StockMediaItem item) async {
    if (_downloadingItemId != null) return;
    setState(() => _downloadingItemId = item.id);
    widget.onStatus(
      'Downloading full quality: "${item.title}" (${item.source})...',
    );
    try {
      final result = await StockMediaService.downloadFullRes(
        item,
        iconTintColor: _category == 'icons' ? _iconColor : null,
      );
      if (!mounted) return;
      if (result.usedFallback) {
        final msg =
            'Original full-resolution source unavailable — downloaded next-best '
            '${result.width}×${result.height} image from ${item.source}.';
        widget.onStatus(msg);
        _showFallbackNotice(msg);
      }
      final localPath = result.localPath;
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
        widget.onStatus(
          'Saved to PC (full quality ${result.width}×${result.height}): '
          '${p.basename(finalPath)}',
        );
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
                'Unsplash, HD Stock, Real Transparent PNG Cutouts (PNGEgg/PNGWing/PNGMart), Openverse, Wikimedia & 200,000+ Icons already work FREE with NO key.\nAdd optional free keys below to also include Pexels & Pixabay:',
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
        Row(
          children: [
            const Icon(Icons.photo_library_outlined,
                size: 14, color: _accentLight),
            const SizedBox(width: 6),
            const Expanded(
              child: Text(
                'FREE STOCK & PNG CUTOUTS',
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
                      final curQ = _searchCtrl.text.trim().toLowerCase();
                      final isDefaultPrev = curQ.isEmpty ||
                          curQ == 'studio background' ||
                          curQ == 'fire flame' ||
                          curQ == 'arrow';
                      if (isDefaultPrev) {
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
                          ? 'Search PNGEgg/PNGWing style transparent cutouts...'
                          : 'Search 200+ free HD stock photos...'),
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
                Text('Searching free HD stock & PNG cutouts...',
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
              Expanded(
                child: Text(
                  '${_results.length} results${_hasMore ? " (scroll for 200+)" : ""} • Click to Add',
                  style: const TextStyle(fontSize: 9.2, color: _dim),
                ),
              ),
              if (_hasMore && !_loadingMore)
                InkWell(
                  onTap: _loadMore,
                  borderRadius: BorderRadius.circular(4),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    child: Text(
                      '+ More',
                      style: TextStyle(
                        fontSize: 9.2,
                        fontWeight: FontWeight.w700,
                        color: _accentLight,
                      ),
                    ),
                  ),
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
                    Expanded(
                      child: InkWell(
                        onTap: isBusyItem ? null : () => _handleAddToCanvas(item),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (item.isTransparentPng && !item.isIconifyIcon)
                              const CustomPaint(
                                painter: _StockPngCheckerPainter(),
                              )
                            else
                              Container(
                                color: item.isIconifyIcon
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
                              Padding(
                                padding: item.isTransparentPng
                                    ? const EdgeInsets.all(4)
                                    : EdgeInsets.zero,
                                child: Image.network(
                                  item.thumbUrl,
                                  key: ValueKey(
                                    StockMediaService.cacheKeyFor(
                                      item,
                                      full: false,
                                    ),
                                  ),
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
                              ),

                            Positioned(
                              left: 3,
                              top: 3,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 4, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: Colors.black.withAlpha(175),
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
                                color: Colors.black.withAlpha(175),
                                child: const Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: _accentLight,
                                        ),
                                      ),
                                      SizedBox(height: 4),
                                      Padding(
                                        padding:
                                            EdgeInsets.symmetric(horizontal: 4),
                                        child: Text(
                                          'Downloading full quality...',
                                          textAlign: TextAlign.center,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 7.2,
                                            fontWeight: FontWeight.w600,
                                            color: _text,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),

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

          const SizedBox(height: 8),
          if (_loadingMore)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: _accentLight,
                    ),
                  ),
                  SizedBox(width: 8),
                  Text('Loading more results...',
                      style: TextStyle(fontSize: 9.8, color: _muted)),
                ],
              ),
            )
          else if (_hasMore)
            OutlinedButton.icon(
              onPressed: _loadMore,
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: _border),
                foregroundColor: _text,
                padding: const EdgeInsets.symmetric(vertical: 7),
              ),
              icon: const Icon(Icons.expand_more_rounded,
                  size: 15, color: _accentLight),
              label: Text(
                'Load More (${_results.length} loaded)',
                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ],
    );
  }
}
