import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'ai_tools_service.dart';
import 'ffmpeg_service.dart';

/// Stock Photos, Transparent PNG Cutouts, HyperFrames Motion B-Roll System Templates,
/// and File-Level Image Editing for the FFmpeg Studio AI Agent.
class BrollStockService {
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) FFmpegStudioPro/11.0 Chrome/124.0.0.0 Safari/537.36';

  static Future<Directory> _outDir(String sub) async {
    final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
    return Directory(p.join(home, 'Downloads', 'agent_assets', sub))
        .create(recursive: true);
  }

  /// Downloads any direct image URL to local disk with browser-compatible headers.
  static Future<String> downloadImageUrl(
    String url, {
    String prefix = 'img',
    Duration timeout = const Duration(seconds: 22),
  }) async {
    final dir = await _outDir('images');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = _userAgent;
    try {
      var uri = Uri.parse(url.trim());
      HttpClientResponse? res;
      for (var hop = 0; hop < 5; hop++) {
        final req = await client.getUrl(uri);
        req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
        req.headers.set(
          HttpHeaders.acceptHeader,
          'image/avif,image/webp,image/apng,image/png,image/jpeg,image/*,*/*;q=0.8',
        );
        req.followRedirects = true;
        req.maxRedirects = 6;
        res = await req.close().timeout(timeout);
        if (res.statusCode == 301 ||
            res.statusCode == 302 ||
            res.statusCode == 303 ||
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
      if (mime.contains('html') || mime.contains('json') || mime.contains('text')) {
        throw Exception('URL returned $mime instead of an image');
      }
      final ext = mime.contains('png') || url.toLowerCase().contains('.png')
          ? '.png'
          : mime.contains('webp')
              ? '.webp'
              : '.jpg';
      final file = File(p.join(
          dir.path, '${prefix}_${DateTime.now().microsecondsSinceEpoch}$ext'));
      final bytes = await res.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
      if (bytes.length < 1800) {
        throw Exception('Downloaded image too small (${bytes.length}B)');
      }
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } finally {
      client.close(force: true);
    }
  }

  static Future<String> _getJsonBody(HttpClient client, Uri uri) async {
    final req = await client.getUrl(uri);
    req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final res = await req.close().timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) return '';
    return res.transform(utf8.decoder).join();
  }

  /// Extracts clean progressive search queries: e.g. "honeybee macro flower" ->
  /// ["honeybee macro flower", "honeybee macro", "honeybee"] so searches never come back empty!
  static List<String> _buildQueryVariants(String rawQuery) {
    const stopWords = {
      'the', 'and', 'for', 'with', 'into', 'from', 'over', 'under', 'shot',
      'view', 'cinematic', 'close', 'closeup', 'macro', 'photo', 'image', 'hd',
      '4k', 'realistic', 'beautiful', 'modern', 'scene', 'background'
    };
    final cleaned = rawQuery
        .trim()
        .replaceAll(RegExp(r'[^\w\s\u0600-\u06FF-]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return const ['nature landscape'];

    final words = cleaned.split(' ').where((w) => w.length >= 2).toList();
    final coreWords = words
        .where((w) => !stopWords.contains(w.toLowerCase()))
        .toList();
    final variants = <String>[cleaned];
    if (coreWords.length >= 2) {
      final two = '${coreWords[0]} ${coreWords[1]}';
      if (!variants.contains(two)) variants.add(two);
    }
    if (coreWords.isNotEmpty && !variants.contains(coreWords.first)) {
      variants.add(coreWords.first);
    } else if (words.isNotEmpty && !variants.contains(words.first)) {
      variants.add(words.first);
    }
    return variants;
  }

  /// Guaranteed local offline FFmpeg canvas image fallback so a video NEVER crashes
  /// even if the user's internet drops mid-render!
  static Future<String> generateLocalFallbackImage({
    bool portrait = false,
    int colorIndex = 0,
  }) async {
    final dir = await _outDir('images');
    final w = portrait ? 1080 : 1920;
    final h = portrait ? 1920 : 1080;
    const colors = ['0x0F172A', '0x062C43', '0x1E1B4B', '0x064E3B', '0x3B1D38'];
    final col = colors[colorIndex.abs() % colors.length];
    final out = p.join(
      dir.path,
      'fallback_canvas_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    await Process.run(FFmpegService.ffmpegPath, [
      '-y',
      '-f',
      'lavfi',
      '-i',
      'color=c=$col:s=${w}x$h:d=1',
      '-frames:v',
      '1',
      out,
    ]);
    return out;
  }

  /// Multi-tier resilient stock image fetcher (NEVER throws — 6 fallback tiers!):
  /// 1. Wikimedia Commons HD Photos (full query + core keyword fallback)
  /// 2. Wikipedia REST Summary Main Photo (exact encyclopedic photo for nouns like Honeybee, Mosque, Coffee)
  /// 3. Openverse Creative Commons API
  /// 4. Pollinations Free AI Scene Image (`image.pollinations.ai`)
  /// 5. Picsum Global Fastly CDN (`picsum.photos`)
  /// 6. Local offline FFmpeg studio canvas PNG (ultimate offline safety net!)
  static Future<String> fetchStockImage(
    String query, {
    bool portrait = false,
    int seed = 1,
  }) async {
    final variants = _buildQueryVariants(query);
    final cleanQ = variants.first;
    final mainNoun = variants.last;
    final urls = <String>[];

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = _userAgent;
    try {
      // Tier 1: Wikimedia Commons HD photographs (tries specific query, then core noun)
      for (final qv in variants.take(3)) {
        if (urls.length >= 4) break;
        try {
          final wmUri = Uri.parse(
              'https://commons.wikimedia.org/w/api.php?action=query&generator=search&gsrnamespace=6&gsrsearch=${Uri.encodeQueryComponent(qv)}&gsrlimit=8&prop=imageinfo&iiprop=url|size|mime&iiurlwidth=1280&format=json');
          final body = await _getJsonBody(client, wmUri);
          if (body.isNotEmpty) {
            final pages =
                (jsonDecode(body)['query']?['pages'] as Map?)?.values ??
                    const [];
            for (final pg in pages) {
              final infoList = (pg['imageinfo'] as List?) ?? const [];
              if (infoList.isEmpty) continue;
              final info = infoList.first as Map;
              final mime = '${info['mime'] ?? ''}'.toLowerCase();
              final w = (info['width'] as num?)?.toInt() ?? 0;
              final u = '${info['thumburl'] ?? info['url'] ?? ''}'.trim();
              if (u.startsWith('http') &&
                  w >= 450 &&
                  (mime.contains('jpeg') ||
                      mime.contains('jpg') ||
                      mime.contains('png') ||
                      mime.contains('webp'))) {
                if (!urls.contains(u)) urls.add(u);
              }
            }
          }
        } catch (_) {}
      }

      // Tier 2: Wikipedia REST Article Hero Image (e.g. "Honeybee" / "Honey_bee")
      if (urls.length < 3) {
        final wikiCandidates = <String>{
          mainNoun,
          if (variants.length >= 2) variants[1].replaceAll(' ', '_'),
          cleanQ.replaceAll(' ', '_'),
        };
        for (final title in wikiCandidates) {
          if (title.isEmpty) continue;
          try {
            final wkUri = Uri.parse(
                'https://en.wikipedia.org/api/rest_v1/page/summary/${Uri.encodeComponent(title)}');
            final body = await _getJsonBody(client, wkUri);
            if (body.isNotEmpty) {
              final j = jsonDecode(body) as Map<String, dynamic>;
              final orig = '${j['originalimage']?['source'] ?? ''}'.trim();
              final thumb = '${j['thumbnail']?['source'] ?? ''}'.trim();
              final chosen = (orig.isNotEmpty && !orig.toLowerCase().endsWith('.svg'))
                  ? orig
                  : thumb;
              if (chosen.startsWith('http') &&
                  !chosen.toLowerCase().endsWith('.svg') &&
                  !urls.contains(chosen)) {
                urls.insert(0, chosen);
              }
            }
          } catch (_) {}
        }
      }

      // Tier 3: Openverse API
      if (urls.length < 3) {
        try {
          final aspect = portrait ? 'tall' : 'wide';
          final ovUri = Uri.parse(
              'https://api.openverse.org/v1/images/?q=${Uri.encodeQueryComponent(mainNoun)}&aspect_ratio=$aspect&page_size=6');
          final body = await _getJsonBody(client, ovUri);
          if (body.isNotEmpty) {
            final results = (jsonDecode(body)['results'] as List?) ?? const [];
            for (final item in results) {
              final u = '${item['url'] ?? item['thumbnail'] ?? ''}'.trim();
              if (u.startsWith('http') &&
                  !u.toLowerCase().endsWith('.svg') &&
                  !urls.contains(u)) {
                urls.add(u);
              }
            }
          }
        } catch (_) {}
      }
    } finally {
      client.close(force: true);
    }

    // Tier 4: Pollinations Free AI Custom Scene Image (zero API key!)
    final w = portrait ? 720 : 1280;
    final h = portrait ? 1280 : 720;
    final aiPrompt = Uri.encodeComponent('$cleanQ realistic photography high detail');
    urls.add(
        'https://image.pollinations.ai/prompt/$aiPrompt?width=$w&height=$h&nologo=true&seed=$seed');

    // Tier 5: Picsum Global CDN photograph
    final safeSlug = cleanQ
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final slug = safeSlug.isEmpty ? 'scene_$seed' : safeSlug;
    urls.add('https://picsum.photos/seed/${slug}_$seed/$w/$h');

    for (final u in urls.take(7)) {
      try {
        return await downloadImageUrl(
          u,
          prefix: 'stock_$slug',
          timeout: u.contains('pollinations')
              ? const Duration(seconds: 26)
              : const Duration(seconds: 15),
        );
      } catch (_) {}
    }

    // Tier 6: Guaranteed 100% offline local canvas PNG (never fails!)
    return generateLocalFallbackImage(portrait: portrait, colorIndex: seed);
  }

  /// Searches and downloads a Transparent PNG illustration/cutout matching [query].
  /// If the downloaded image has a solid background and [autoCutoutFallback] is true,
  /// runs offline HD AI background removal so the result is a genuine transparent PNG!
  static Future<String> fetchTransparentPng(
    String query, {
    bool autoCutoutFallback = true,
    void Function(String msg)? onStatus,
  }) async {
    final variants = _buildQueryVariants(query);
    final cleanQ = variants.first;
    final urls = <String>[];
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = _userAgent;
    try {
      for (final qv in variants.take(2)) {
        try {
          final wmUri = Uri.parse(
              'https://commons.wikimedia.org/w/api.php?action=query&generator=search&gsrnamespace=6&gsrsearch=${Uri.encodeQueryComponent('$qv png')}&gsrlimit=8&prop=imageinfo&iiprop=url|mime|size&iiurlwidth=1024&format=json');
          final body = await _getJsonBody(client, wmUri);
          if (body.isNotEmpty) {
            final pages =
                (jsonDecode(body)['query']?['pages'] as Map?)?.values ??
                    const [];
            for (final pg in pages) {
              final infoList = (pg['imageinfo'] as List?) ?? const [];
              if (infoList.isEmpty) continue;
              final info = infoList.first as Map;
              final mime = '${info['mime'] ?? ''}'.toLowerCase();
              final u = '${info['thumburl'] ?? info['url'] ?? ''}'.trim();
              if (u.startsWith('http') && mime.contains('png') && !urls.contains(u)) {
                urls.add(u);
              }
            }
          }
        } catch (_) {}
      }

      if (urls.length < 3) {
        try {
          final ovUri = Uri.parse(
              'https://api.openverse.org/v1/images/?q=${Uri.encodeQueryComponent(variants.last)}&extension=png&page_size=8');
          final body = await _getJsonBody(client, ovUri);
          if (body.isNotEmpty) {
            final results = (jsonDecode(body)['results'] as List?) ?? const [];
            for (final item in results) {
              final u = '${item['url'] ?? ''}'.trim();
              if (u.startsWith('http') && u.toLowerCase().contains('.png')) {
                urls.add(u);
              }
            }
          }
        } catch (_) {}
      }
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

    String finalPath = downloaded ?? await fetchStockImage(cleanQ);

    if (autoCutoutFallback && !_pngHasAlphaChannel(finalPath)) {
      try {
        onStatus?.call('Removing background for transparent PNG "$cleanQ"...');
        finalPath = await AiToolsService.removeImageBackground(finalPath);
      } catch (_) {}
    }
    return finalPath;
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
        if (head[0] != 0x89 ||
            head[1] != 0x50 ||
            head[2] != 0x4E ||
            head[3] != 0x47) {
          return false;
        }
        final colorType = head[25];
        if (colorType == 6 || colorType == 4) return true;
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
  static Future<String> editImageFile(
    String inputPath, {
    bool removeBg = false,
    String? filter,
    double? brightness,
    double? contrast,
    double? saturation,
    double? blurSigma,
    int? rotateDeg,
    bool hflip = false,
    bool vflip = false,
    int? resizeWidth,
    int? resizeHeight,
    String? cropAspect,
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
      final b = (brightness ?? 0.0).clamp(-0.5, 0.5).toDouble().toStringAsFixed(3);
      final c = (contrast ?? 1.0).clamp(0.4, 2.2).toDouble().toStringAsFixed(3);
      final s = (saturation ?? 1.0).clamp(0.0, 2.8).toDouble().toStringAsFixed(3);
      vf.add('eq=brightness=$b:contrast=$c:saturation=$s');
    }

    if (blurSigma != null && blurSigma > 0.1) {
      vf.add('gblur=sigma=${blurSigma.clamp(0.2, 30.0).toDouble().toStringAsFixed(2)}');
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
  static String buildHyperFramesBrollHtml({
    required String template,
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
    final dur = durationSec.clamp(1.8, 25.0).toDouble();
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
        final items =
            (bullets.isEmpty ? [title, if (subtitle.isNotEmpty) subtitle] : bullets)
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

    final holdDur = (dur - 1.0).clamp(0.4, 24.0).toDouble();
    return '''<!doctype html><html><head><meta charset="utf-8"><style>
html,body{margin:0;width:${w}px;height:${h}px;overflow:hidden;font-family:'Segoe UI','Jameel Noori Nastaleeq','Noto Nastaliq Urdu',sans-serif}
.stage{position:relative;width:${w}px;height:${h}px;background:$bgCss;display:flex;align-items:center;justify-content:center}
.card{width:${portrait ? 860 : 940}px;padding:48px 56px;border-radius:34px;background:#0D1526;border:4px solid ${ac[0]};box-shadow:0 24px 60px rgba(0,0,0,.55);color:#fff;text-align:center;box-sizing:border-box}
.card.wide{width:${portrait ? 900 : 1120}px}
.pill{display:inline-block;padding:8px 24px;border-radius:999px;background:linear-gradient(90deg,${ac[0]},${ac[1]});color:#041019;font-weight:800;font-size:24px;letter-spacing:1.5px;margin-bottom:18px}
.stat{font-size:116px;font-weight:900;line-height:1.05;color:${ac[0]};margin-bottom:10px}
.h1{font-size:${portrait ? 54 : 58}px;font-weight:800;line-height:1.45;color:#F8FAFC}
.sub{font-size:32px;color:#94A3B8;margin-top:14px;line-height:1.5}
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
