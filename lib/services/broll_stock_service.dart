import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'ai_tools_service.dart';
import 'ffmpeg_service.dart';

/// Stock Photos, Transparent PNG Cutouts, HyperFrames Motion B-Roll System Templates,
/// and File-Level Image Editing for the FFmpeg Studio AI Agent.
class BrollStockService {
  static Future<Directory> _outDir(String sub) async {
    final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
    return Directory(p.join(home, 'Downloads', 'agent_assets', sub))
        .create(recursive: true);
  }

  /// Downloads any direct image URL to local disk.
  static Future<String> downloadImageUrl(String url, {String prefix = 'img'}) async {
    final dir = await _outDir('images');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent = 'FFmpegStudioAgent/1.0';
    try {
      var uri = Uri.parse(url.trim());
      HttpClientResponse? res;
      for (var hop = 0; hop < 4; hop++) {
        final req = await client.getUrl(uri);
        req.followRedirects = true;
        req.maxRedirects = 5;
        res = await req.close().timeout(const Duration(seconds: 25));
        if (res.statusCode == 301 ||
            res.statusCode == 302 ||
            res.statusCode == 307 ||
            res.statusCode == 308) {
          final loc = res.headers.value(HttpHeaders.locationHeader);
          if (loc != null && loc.isNotEmpty) {
            uri = uri.resolve(loc);
            continue;
          }
        }
        break;
      }
      if (res == null || res.statusCode != 200) {
        throw Exception('HTTP ${res?.statusCode ?? 0} downloading image');
      }
      final mime = (res.headers.contentType?.mimeType ?? '').toLowerCase();
      final ext = mime.contains('png') || url.toLowerCase().contains('.png')
          ? '.png'
          : mime.contains('webp')
              ? '.webp'
              : '.jpg';
      final file = File(p.join(
          dir.path, '${prefix}_${DateTime.now().microsecondsSinceEpoch}$ext'));
      final bytes = await res.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
      if (bytes.length < 1500) {
        throw Exception('Downloaded image too small');
      }
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } finally {
      client.close(force: true);
    }
  }

  /// Searches free no-key stock image repositories (Openverse + Wikimedia Commons + keyword fallback)
  /// and downloads a clean high-resolution photo matching [query].
  static Future<String> fetchStockImage(
    String query, {
    bool portrait = false,
  }) async {
    final cleanQ = query.trim().isEmpty ? 'nature landscape' : query.trim();
    final encoded = Uri.encodeQueryComponent(cleanQ);
    final aspect = portrait ? 'tall' : 'wide';

    // 1. Openverse Creative Commons Photography API (no API key required)
    final urls = <String>[];
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = 'FFmpegStudioAgent/1.0';
    try {
      try {
        final ovUri = Uri.parse(
            'https://api.openverse.org/v1/images/?q=$encoded&aspect_ratio=$aspect&page_size=8');
        final req = await client.getUrl(ovUri);
        final res = await req.close().timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) {
          final body = await res.transform(utf8.decoder).join();
          final results = (jsonDecode(body)['results'] as List?) ?? const [];
          for (final item in results) {
            final u = '${item['url'] ?? ''}'.trim();
            final w = (item['width'] as num?)?.toInt() ?? 0;
            if (u.startsWith('http') &&
                !u.toLowerCase().endsWith('.svg') &&
                (w == 0 || w >= 600)) {
              urls.add(u);
            }
          }
        }
      } catch (_) {}

      // 2. Wikimedia Commons high-res photograph search fallback
      if (urls.length < 2) {
        try {
          final wmUri = Uri.parse(
              'https://commons.wikimedia.org/w/api.php?action=query&generator=search&gsrnamespace=6&gsrsearch=${Uri.encodeQueryComponent('$cleanQ filetype:bitmap')}&gsrlimit=8&prop=imageinfo&iiprop=url|size|mime&iiurlwidth=1440&format=json');
          final req = await client.getUrl(wmUri);
          final res = await req.close().timeout(const Duration(seconds: 12));
          if (res.statusCode == 200) {
            final body = await res.transform(utf8.decoder).join();
            final pages =
                (jsonDecode(body)['query']?['pages'] as Map?)?.values ??
                    const [];
            for (final pg in pages) {
              final infoList = (pg['imageinfo'] as List?) ?? const [];
              if (infoList.isEmpty) continue;
              final info = infoList.first as Map;
              final mime = '${info['mime'] ?? ''}'.toLowerCase();
              final u =
                  '${info['thumburl'] ?? info['url'] ?? ''}'.trim();
              if (u.startsWith('http') &&
                  (mime.contains('jpeg') ||
                      mime.contains('png') ||
                      mime.contains('webp'))) {
                urls.add(u);
              }
            }
          }
        } catch (_) {}
      }
    } finally {
      client.close(force: true);
    }

    // 3. Keyword photo fallback (LoremFlickr) if search endpoints yielded nothing
    final kw = cleanQ
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 3)
        .take(2)
        .join(',');
    urls.add(portrait
        ? 'https://loremflickr.com/1080/1920/${kw.isEmpty ? 'cinema' : kw}'
        : 'https://loremflickr.com/1280/720/${kw.isEmpty ? 'cinema' : kw}');

    final safeSlug = cleanQ
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    for (final u in urls.take(5)) {
      try {
        return await downloadImageUrl(
          u,
          prefix: 'stock_${safeSlug.isEmpty ? 'img' : safeSlug}',
        );
      } catch (_) {}
    }
    throw Exception('Could not download stock image for "$cleanQ"');
  }

  /// Searches and downloads a Transparent PNG illustration/cutout matching [query].
  /// If the downloaded image has a solid background and [autoCutoutFallback] is true,
  /// runs offline HD AI background removal so the result is a genuine transparent PNG!
  static Future<String> fetchTransparentPng(
    String query, {
    bool autoCutoutFallback = true,
    void Function(String msg)? onStatus,
  }) async {
    final cleanQ = query.trim().isEmpty ? 'icon illustration' : query.trim();
    final urls = <String>[];
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = 'FFmpegStudioAgent/1.0';
    try {
      // 1. Openverse PNG illustration/cutout search
      try {
        final ovUri = Uri.parse(
            'https://api.openverse.org/v1/images/?q=${Uri.encodeQueryComponent(cleanQ)}&extension=png&page_size=10');
        final req = await client.getUrl(ovUri);
        final res = await req.close().timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) {
          final body = await res.transform(utf8.decoder).join();
          final results = (jsonDecode(body)['results'] as List?) ?? const [];
          for (final item in results) {
            final u = '${item['url'] ?? ''}'.trim();
            if (u.startsWith('http') && u.toLowerCase().contains('.png')) {
              urls.add(u);
            }
          }
        }
      } catch (_) {}

      // 2. Wikimedia Commons PNG search (icons, cutouts, vector renders, stickers)
      try {
        final wmUri = Uri.parse(
            'https://commons.wikimedia.org/w/api.php?action=query&generator=search&gsrnamespace=6&gsrsearch=${Uri.encodeQueryComponent('$cleanQ filemime:image/png')}&gsrlimit=10&prop=imageinfo&iiprop=url|mime|size&iiurlwidth=1024&format=json');
        final req = await client.getUrl(wmUri);
        final res = await req.close().timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) {
          final body = await res.transform(utf8.decoder).join();
          final pages =
              (jsonDecode(body)['query']?['pages'] as Map?)?.values ?? const [];
          for (final pg in pages) {
            final infoList = (pg['imageinfo'] as List?) ?? const [];
            if (infoList.isEmpty) continue;
            final info = infoList.first as Map;
            final mime = '${info['mime'] ?? ''}'.toLowerCase();
            final u = '${info['thumburl'] ?? info['url'] ?? ''}'.trim();
            if (u.startsWith('http') && mime.contains('png')) {
              urls.add(u);
            }
          }
        }
      } catch (_) {}
    } finally {
      client.close(force: true);
    }

    final safeSlug = cleanQ
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');

    String? downloaded;
    for (final u in urls.take(5)) {
      try {
        downloaded = await downloadImageUrl(
          u,
          prefix: 'png_${safeSlug.isEmpty ? 'cutout' : safeSlug}',
        );
        break;
      } catch (_) {}
    }

    // Fallback to stock photo + AI background cutout if no PNG found directly
    downloaded ??= await fetchStockImage(cleanQ);

    if (autoCutoutFallback && !_pngHasAlphaChannel(downloaded)) {
      try {
        onStatus?.call('Removing background for transparent PNG "$cleanQ"...');
        downloaded = await AiToolsService.removeImageBackground(downloaded);
      } catch (_) {}
    }
    return downloaded;
  }

  /// Checks PNG IHDR colorType byte (6 = RGBA, 4 = Grayscale+Alpha, or tRNS chunk) in 0ms!
  static bool _pngHasAlphaChannel(String filePath) {
    try {
      final f = File(filePath);
      if (!f.existsSync()) return false;
      final raf = f.openSync(mode: FileMode.read);
      try {
        final head = raf.readSync(64);
        if (head.length < 29) return false;
        // PNG magic: 89 50 4E 47 0D 0A 1A 0A, IHDR color type is at byte 25
        if (head[0] != 0x89 || head[1] != 0x50 || head[2] != 0x4E || head[3] != 0x47) {
          return false;
        }
        final colorType = head[25];
        if (colorType == 6 || colorType == 4) return true;
        // Palette PNG (colorType 3) may contain a tRNS transparency chunk
        final str = String.fromCharCodes(head);
        return str.contains('tRNS');
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return false;
    }
  }

  /// File-level image editor using FFmpeg + optional AI Background Removal.
  /// Supports crop ratio, resize, rotate/flip, color adjustments, presets (grayscale,
  /// sepia, vintage, warm, cool, vibrant, sharpen, blur), and colored border.
  static Future<String> editImageFile(
    String inputPath, {
    bool removeBg = false,
    String? filter, // grayscale|sepia|vintage|warm|cool|vibrant|sharpen
    double? brightness, // -0.5..0.5
    double? contrast, // 0.5..2.0
    double? saturation, // 0.0..2.5
    double? blurSigma, // 0..20
    int? rotateDeg, // 90 | -90 | 180
    bool hflip = false,
    bool vflip = false,
    int? resizeWidth,
    int? resizeHeight,
    String? cropAspect, // '1:1' | '16:9' | '9:16' | '4:5'
    int? borderWidth,
    String? borderColorHex,
  }) async {
    var currentPath = inputPath;
    if (!File(currentPath).existsSync()) {
      throw Exception('Image file not found: $currentPath');
    }

    if (removeBg) {
      currentPath = await AiToolsService.removeImageBackground(currentPath);
    }

    final vf = <String>[];

    if (cropAspect != null && cropAspect.isNotEmpty) {
      final parts = cropAspect.split(':');
      if (parts.length == 2) {
        final aw = double.tryParse(parts[0]) ?? 1.0;
        final ah = double.tryParse(parts[1]) ?? 1.0;
        final r = (aw / ah).toStringAsFixed(4);
        vf.add("crop='if(gt(iw/ih,$r),ih*$r,iw)':'if(gt(iw/ih,$r),ih,iw/$r)'");
      }
    }

    if (resizeWidth != null || resizeHeight != null) {
      final w = resizeWidth ?? -1;
      final h = resizeHeight ?? -1;
      vf.add('scale=$w:$h');
    }

    if (rotateDeg == 90) {
      vf.add('transpose=1');
    } else if (rotateDeg == -90 || rotateDeg == 270) {
      vf.add('transpose=2');
    } else if (rotateDeg == 180) {
      vf.add('transpose=1,transpose=1');
    }
    if (hflip) vf.add('hflip');
    if (vflip) vf.add('vflip');

    final f = (filter ?? '').trim().toLowerCase();
    if (f == 'grayscale' || f == 'bw') {
      vf.add('hue=s=0');
    } else if (f == 'sepia') {
      vf.add('colorchannelmixer=.393:.769:.189:0:.349:.686:.168:0:.272:.534:.131');
    } else if (f == 'vintage') {
      vf.add('curves=vintage,eq=saturation=0.82:contrast=1.06');
    } else if (f == 'warm') {
      vf.add('colortemperature=temperature=4500,eq=saturation=1.15');
    } else if (f == 'cool') {
      vf.add('colortemperature=temperature=8500,eq=saturation=1.08');
    } else if (f == 'vibrant') {
      vf.add('eq=saturation=1.45:contrast=1.12,unsharp=5:5:0.7');
    } else if (f == 'sharpen') {
      vf.add('unsharp=5:5:1.2:5:5:0.0');
    }

    if (brightness != null || contrast != null || saturation != null) {
      final b = (brightness ?? 0.0).clamp(-0.5, 0.5).toStringAsFixed(3);
      final c = (contrast ?? 1.0).clamp(0.4, 2.2).toStringAsFixed(3);
      final s = (saturation ?? 1.0).clamp(0.0, 2.8).toStringAsFixed(3);
      vf.add('eq=brightness=$b:contrast=$c:saturation=$s');
    }

    if (blurSigma != null && blurSigma > 0.1) {
      vf.add('gblur=sigma=${blurSigma.clamp(0.2, 30.0).toStringAsFixed(2)}');
    }

    if (borderWidth != null && borderWidth > 0) {
      final bw = borderWidth.clamp(1, 80);
      final col = (borderColorHex ?? '#FFFFFF').replaceFirst('#', '0x');
      vf.add('pad=iw+${bw * 2}:ih+${bw * 2}:$bw:$bw:$col');
    }

    if (vf.isEmpty) return currentPath;

    final dir = await _outDir('edited');
    final out = p.join(
      dir.path,
      '${p.basenameWithoutExtension(currentPath)}_edit_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    final res = await Process.run(
      FFmpegService.ffmpegPath,
      ['-y', '-i', currentPath, '-vf', vf.join(','), '-frames:v', '1', out],
      stderrEncoding: utf8,
    );
    if (res.exitCode != 0) {
      throw Exception('Image edit failed: ${res.stderr}');
    }
    return out;
  }

  /// Builds 1 of 8 modern HyperFrames animated motion-graphic B-Roll system templates.
  /// Rendered with #00FF00 chroma-key background by default so V2 overlays sit cleanly on top of V1!
  static String buildHyperFramesBrollHtml({
    required String template, // stat_counter|callout_card|bullet_list|quote_box|comparison|step_badge|growth_chart|lower_third
    required String title,
    String subtitle = '',
    String stat = '95%',
    List<String> bullets = const [],
    double durationSec = 4.0,
    bool greenScreen = true,
    bool portrait = false,
    int colorIndex = 0,
  }) {
    const esc = HtmlEscape(HtmlEscapeMode.element);
    final w = portrait ? 1080 : 1920;
    final h = portrait ? 1920 : 1080;
    final dur = durationSec.clamp(1.8, 25.0);
    const accents = [
      ['#06B6D4', '#10B981'],
      ['#F59E0B', '#EF4444'],
      ['#8B5CF6', '#EC4899'],
      ['#3B82F6', '#22D3EE'],
      ['#10B981', '#84CC16'],
    ];
    final ac = accents[colorIndex.abs() % accents.length];
    final bgCss = greenScreen
        ? '#00FF00'
        : 'radial-gradient(circle at 30% 25%, #16243D 0%, #090E1A 100%)';

    final t = esc.convert(title.trim().isEmpty ? 'Key Insight' : title.trim());
    final sub = esc.convert(subtitle.trim());
    final st = esc.convert(stat.trim().isEmpty ? '100%' : stat.trim());

    String cardHtml;
    switch (template.trim().toLowerCase()) {
      case 'stat_counter':
        cardHtml = '''
<div class="card">
  <div class="pill">KEY METRIC</div>
  <div class="stat">$st</div>
  <div class="h1">$t</div>
  ${sub.isNotEmpty ? '<div class="sub">$sub</div>' : ''}
</div>''';
        break;

      case 'bullet_list':
        final items = (bullets.isEmpty ? [title, if (subtitle.isNotEmpty) subtitle] : bullets)
            .take(4)
            .toList();
        final listHtml = [
          for (var i = 0; i < items.length; i++)
            '<div class="item"><span class="dot">${i + 1}</span><span>${esc.convert(items[i])}</span></div>'
        ].join();
        cardHtml = '''
<div class="card wide">
  <div class="h1" style="margin-bottom:22px">$t</div>
  $listHtml
</div>''';
        break;

      case 'quote_box':
        cardHtml = '''
<div class="card">
  <div class="quote-mark">“</div>
  <div class="h1" style="font-style:italic">$t</div>
  ${sub.isNotEmpty ? '<div class="sub" style="margin-top:18px">— $sub</div>' : ''}
</div>''';
        break;

      case 'comparison':
        final left = bullets.isNotEmpty ? esc.convert(bullets.first) : t;
        final right = bullets.length > 1
            ? esc.convert(bullets[1])
            : (sub.isNotEmpty ? sub : 'Next Level');
        cardHtml = '''
<div class="card wide">
  <div class="pill">$t</div>
  <div class="vs-row">
    <div class="vs-box">$left</div>
    <div class="vs-badge">VS</div>
    <div class="vs-box hi">$right</div>
  </div>
</div>''';
        break;

      case 'step_badge':
        cardHtml = '''
<div class="card">
  <div class="pill">$st</div>
  <div class="h1">$t</div>
  ${sub.isNotEmpty ? '<div class="sub">$sub</div>' : ''}
</div>''';
        break;

      case 'growth_chart':
        cardHtml = '''
<div class="card wide">
  <div class="pill">TREND • $st</div>
  <div class="h1">$t</div>
  <div class="bars">
    <div class="bar" style="height:32%"></div>
    <div class="bar" style="height:52%"></div>
    <div class="bar" style="height:74%"></div>
    <div class="bar hi" style="height:100%"></div>
  </div>
  ${sub.isNotEmpty ? '<div class="sub">$sub</div>' : ''}
</div>''';
        break;

      case 'lower_third':
        cardHtml = '''
<div class="lower">
  <div class="lower-bar"></div>
  <div>
    <div class="lower-t">$t</div>
    ${sub.isNotEmpty ? '<div class="lower-s">$sub</div>' : ''}
  </div>
</div>''';
        break;

      case 'callout_card':
      default:
        cardHtml = '''
<div class="card">
  <div class="pill">HIGHLIGHT</div>
  <div class="h1">$t</div>
  ${sub.isNotEmpty ? '<div class="sub">$sub</div>' : ''}
  <div class="prog"><div class="prog-fill"></div></div>
</div>''';
        break;
    }

    final holdDur = (dur - 1.0).clamp(0.4, 24.0);
    return '''<!doctype html><html><head><meta charset="utf-8"><style>
html,body{margin:0;width:${w}px;height:${h}px;overflow:hidden;font-family:'Segoe UI','Noto Nastaliq Urdu',sans-serif}
.stage{position:relative;width:${w}px;height:${h}px;background:$bgCss;display:flex;align-items:center;justify-content:center}
.card{width:${portrait ? 860 : 940}px;padding:48px 56px;border-radius:34px;background:#0D1526;border:4px solid ${ac[0]};box-shadow:0 24px 60px rgba(0,0,0,.55);color:#fff;text-align:center;box-sizing:border-box}
.card.wide{width:${portrait ? 900 : 1120}px}
.pill{display:inline-block;padding:8px 24px;border-radius:999px;background:linear-gradient(90deg,${ac[0]},${ac[1]});color:#041019;font-weight:800;font-size:24px;letter-spacing:1.5px;margin-bottom:18px}
.stat{font-size:116px;font-weight:900;line-height:1.05;color:${ac[0]};margin-bottom:10px}
.h1{font-size:${portrait ? 54 : 58}px;font-weight:800;line-height:1.35;color:#F8FAFC}
.sub{font-size:32px;color:#94A3B8;margin-top:14px;line-height:1.45}
.quote-mark{font-size:110px;line-height:.6;color:${ac[0]};margin-bottom:12px}
.item{display:flex;align-items:center;gap:20px;text-align:left;background:#15223B;padding:18px 24px;border-radius:18px;margin-top:14px;font-size:34px;font-weight:600}
.dot{width:46px;height:46px;border-radius:50%;background:${ac[0]};color:#041019;display:inline-flex;align-items:center;justify-content:center;font-weight:900;flex-shrink:0}
.vs-row{display:flex;align-items:center;justify-content:center;gap:22px;margin-top:18px}
.vs-box{flex:1;padding:30px 22px;border-radius:22px;background:#15223B;font-size:36px;font-weight:700}
.vs-box.hi{border:3px solid ${ac[1]};background:#122B38;color:${ac[0]}}
.vs-badge{width:74px;height:74px;border-radius:50%;background:${ac[1]};color:#fff;display:flex;align-items:center;justify-content:center;font-weight:900;font-size:28px}
.bars{height:210px;display:flex;align-items:flex-end;justify-content:center;gap:28px;margin:28px 0 12px}
.bar{width:84px;border-radius:14px 14px 0 0;background:#243B61}
.bar.hi{background:linear-gradient(180deg,${ac[0]},${ac[1]})}
.prog{height:10px;background:#1E293B;border-radius:99px;margin-top:28px;overflow:hidden}
.prog-fill{height:100%;width:100%;background:linear-gradient(90deg,${ac[0]},${ac[1]});transform-origin:left center}
.lower{position:absolute;left:${portrait ? 60 : 110}px;bottom:${portrait ? 260 : 110}px;display:flex;align-items:stretch;background:#0D1526;border:3px solid ${ac[0]};border-radius:22px;padding:24px 36px;box-shadow:0 18px 44px rgba(0,0,0,.5);max-width:${w - 220}px}
.lower-bar{width:10px;border-radius:8px;background:linear-gradient(180deg,${ac[0]},${ac[1]});margin-right:24px}
.lower-t{font-size:44px;font-weight:800;color:#fff}
.lower-s{font-size:28px;color:${ac[0]};margin-top:6px;font-weight:600}
</style></head><body>
<div class="stage" data-composition-id="main" data-start="0" data-duration="$dur" data-width="$w" data-height="$h" data-fps="30">$cardHtml</div>
<script src="https://cdnjs.cloudflare.com/ajax/libs/gsap/3.12.5/gsap.min.js"></script>
<script>
const tl = gsap.timeline({paused: true});
tl.from('.card, .lower', {scale: 0.86, y: 50, opacity: 0, duration: 0.45, ease: 'back.out(1.4)'}, 0);
tl.from('.item, .bar, .vs-box', {y: 24, opacity: 0, stagger: 0.10, duration: 0.35, ease: 'power2.out'}, 0.22);
tl.from('.prog-fill', {scaleX: 0, duration: ${dur - 0.6}, ease: 'none'}, 0.3);
tl.to('.card, .lower', {scale: 0.92, y: -30, opacity: 0, duration: 0.38, ease: 'power2.in'}, ${0.45 + holdDur});
tl.to({}, {duration: $dur}, 0);
window.__timelines = window.__timelines || {};
window.__timelines['main'] = tl;
</script></body></html>''';
  }
}
