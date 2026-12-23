import 'dart:convert';

/// Full-screen 9:16 HyperFrames page: night sky, crescent, mosque, large ayah.
String buildQuranHtml(String arabic, String urdu, double seconds) {
  const esc = HtmlEscape(HtmlEscapeMode.element);
  final ar = arabic.length < 60 ? 116 : arabic.length < 160 ? 84 : arabic.length < 350 ? 62 : 46;
  final ur = (ar * 0.6).round().clamp(36, 64);
  final stars = List.generate(70,
      (i) => '<circle cx="${(i * 397) % 1080}" cy="${(i * 211) % 1100}" r="${1 + i % 3}" fill="#fff" opacity="0.6"/>').join();
  String minaret(int x) =>
      '<rect x="$x" y="1520" width="50" height="400"/><path d="M${x - 8} 1520 L${x + 25} 1420 L${x + 58} 1520Z"/>';
  return '''<!doctype html><html><head><meta charset="utf-8">
<style>
html,body{margin:0;width:1080px;height:1920px;overflow:hidden}
.stage{position:relative;width:1080px;height:1920px;background:linear-gradient(#041226,#0b3148 70%,#14525a)}
svg{position:absolute;left:0;top:0}
.box{position:absolute;left:60px;right:60px;top:300px;height:1060px;display:flex;flex-direction:column;justify-content:center;text-align:center;direction:rtl;border:3px solid #d4af37;border-radius:40px;background:rgba(0,0,0,.4);padding:30px;box-sizing:border-box}
.ar{font:${ar}px/2 'Amiri Quran','Scheherazade New','Traditional Arabic',serif;color:#fff}
.line{height:3px;background:#d4af37;margin:30px 160px}
.ur{font:${ur}px/2 'Jameel Noori Nastaleeq','Noto Nastaliq Urdu','Urdu Typesetting',serif;color:#f4e3a1}
</style></head><body>
<div class="stage" data-composition-id="main" data-start="0" data-duration="$seconds" data-width="1080" data-height="1920" data-fps="30">
<svg width="1080" height="1920" viewBox="0 0 1080 1920">$stars
<circle cx="880" cy="170" r="70" fill="#f4e3a1"/><circle cx="908" cy="150" r="64" fill="#06182c"/>
<g fill="#020a12"><rect y="1760" width="1080" height="160"/>
<path d="M300 1760V1660C300 1560 440 1530 540 1430C640 1530 780 1560 780 1660V1760Z"/>
<path d="M90 1760C90 1650 180 1620 210 1590C240 1620 330 1650 330 1760ZM750 1760C750 1650 840 1620 870 1590C900 1620 990 1650 990 1760Z"/>
${minaret(30)}${minaret(1000)}</g></svg>
<div class="box"><div class="ar">${esc.convert(arabic)}</div><div class="line"></div><div class="ur">${esc.convert(urdu)}</div></div>
</div>
<script src="https://cdnjs.cloudflare.com/ajax/libs/gsap/3.12.5/gsap.min.js"></script>
<script>
const tl = gsap.timeline({paused: true});
tl.from('.box', {opacity: 0, y: 40, duration: 1}).to({}, {duration: ${seconds - 1}});
window.__timelines = window.__timelines || {};
window.__timelines['main'] = tl;
</script></body></html>''';
}
