import 'dart:convert';

/// 9:16 page for an audio reel: animated background, title, timed captions.
String buildReelHtml(String title, List<({double start, double end, String text})> lines,
    double seconds, int style) {
  const esc = HtmlEscape(HtmlEscapeMode.element);
  const looks = [
    ['#0f0c29', '#302b63', '#ffd54a'],
    ['#04211d', '#0b5d4b', '#7dffcf'],
    ['#2b0a0a', '#7a1f2b', '#ffb4a2'],
    ['#06182c', '#14527a', '#8fd3ff'],
    ['#1b1b1b', '#3d3250', '#e3b8ff'],
  ];
  final c = looks[style % looks.length];
  final divs = [
    for (var i = 0; i < lines.length; i++)
      '<div class="cap" id="c$i" dir="auto">${esc.convert(lines[i].text)}</div>'
  ].join();
  final steps = [
    for (var i = 0; i < lines.length; i++)
      "tl.set('#c$i',{opacity:1},${lines[i].start}).set('#c$i',{opacity:0},${lines[i].end});"
  ].join('\n');
  return '''<!doctype html><html><head><meta charset="utf-8"><style>
html,body{margin:0;width:1080px;height:1920px;overflow:hidden}
.stage{position:relative;width:1080px;height:1920px;overflow:hidden;background:linear-gradient(${c[0]},${c[1]});font-family:'Jameel Noori Nastaleeq','Noto Nastaliq Urdu','Segoe UI',sans-serif;color:#fff;text-align:center}
.orb{position:absolute;width:700px;height:700px;border-radius:50%;background:${c[2]};opacity:.14;left:-200px;top:200px}
.title{position:absolute;top:200px;left:70px;right:70px;font-size:64px;line-height:1.8;color:${c[2]}}
.cap{position:absolute;top:760px;left:70px;right:70px;font-size:76px;line-height:2;opacity:0;text-shadow:0 4px 18px #000}
</style></head><body>
<div class="stage" data-composition-id="main" data-start="0" data-duration="$seconds" data-width="1080" data-height="1920" data-fps="30">
<div class="orb"></div><div class="title" dir="auto">${esc.convert(title)}</div>$divs</div>
<script src="https://cdnjs.cloudflare.com/ajax/libs/gsap/3.12.5/gsap.min.js"></script>
<script>
const tl = gsap.timeline({paused: true});
tl.to('.orb', {x: 600, y: 900, duration: $seconds, ease: 'none'}, 0);
$steps
window.__timelines = window.__timelines || {};
window.__timelines['main'] = tl;
</script></body></html>''';
}
