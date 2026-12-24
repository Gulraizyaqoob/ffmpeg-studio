import 'dart:convert';

/// 9:16 HyperFrames animated background for viral audio reels (15 vibrant looks).
/// Set [showTitle] to false when placing the title as an editable Timeline Text Layer!
String buildReelHtml(
  String title,
  List<({double start, double end, String text})> lines,
  double seconds,
  int style, {
  bool showTitle = false,
}) {
  const esc = HtmlEscape(HtmlEscapeMode.element);
  const looks = [
    ['#0F0C29', '#302B63', '#FFD54A'],
    ['#04211D', '#0B5D4B', '#7DFFCF'],
    ['#2B0A0A', '#7A1F2B', '#FFB4A2'],
    ['#06182C', '#14527A', '#8FD3FF'],
    ['#1B1B1B', '#3D3250', '#E3B8FF'],
    ['#090E1A', '#1E293B', '#38BDF8'],
    ['#1A0B2E', '#4C1D95', '#F472B6'],
    ['#051F16', '#065F46', '#FCD34D'],
    ['#23120B', '#6B2D16', '#FBBF24'],
    ['#0C1821', '#1B3A4B', '#2EC4B6'],
    ['#1D0B18', '#581845', '#FF8FA3'],
    ['#0D1B2A', '#1B263B', '#E0E1DD'],
    ['#191308', '#4A3712', '#F7D060'],
    ['#0A192F', '#112240', '#64FFDA'],
    ['#140A1E', '#371B58', '#C084FC'],
  ];
  final c = looks[style.abs() % looks.length];
  final safeDur = seconds < 1.0 ? 1.0 : seconds;
  final divs = [
    for (var i = 0; i < lines.length; i++)
      '<div class="cap" id="c$i" dir="auto">${esc.convert(lines[i].text)}</div>'
  ].join();
  final steps = [
    for (var i = 0; i < lines.length; i++)
      "tl.set('#c$i',{opacity:1},${lines[i].start}).set('#c$i',{opacity:0},${lines[i].end});"
  ].join('\n');
  final titleDiv = showTitle && title.trim().isNotEmpty
      ? '<div class="title" dir="auto">${esc.convert(title)}</div>'
      : '';

  return '''<!doctype html><html><head><meta charset="utf-8"><style>
html,body{margin:0;width:1080px;height:1920px;overflow:hidden}
.stage{position:relative;width:1080px;height:1920px;overflow:hidden;background:linear-gradient(165deg,${c[0]} 0%,${c[1]} 100%);font-family:'Jameel Noori Nastaleeq','Noto Nastaliq Urdu','Segoe UI',sans-serif;color:#fff;text-align:center}
.orb1{position:absolute;width:760px;height:760px;border-radius:50%;background:${c[2]};opacity:.15;left:-220px;top:160px;filter:blur(30px)}
.orb2{position:absolute;width:620px;height:620px;border-radius:50%;background:${c[2]};opacity:.10;right:-180px;bottom:140px;filter:blur(40px)}
.frame{position:absolute;inset:48px;border:2px solid ${c[2]};opacity:.24;border-radius:36px}
.title{position:absolute;top:210px;left:70px;right:70px;font-size:64px;line-height:1.8;color:${c[2]};text-shadow:0 4px 18px rgba(0,0,0,.6)}
.cap{position:absolute;top:760px;left:70px;right:70px;font-size:76px;line-height:2;opacity:0;text-shadow:0 4px 18px #000}
</style></head><body>
<div class="stage" data-composition-id="main" data-start="0" data-duration="$safeDur" data-width="1080" data-height="1920" data-fps="30">
<div class="orb1"></div><div class="orb2"></div><div class="frame"></div>$titleDiv$divs</div>
<script src="https://cdnjs.cloudflare.com/ajax/libs/gsap/3.12.5/gsap.min.js"></script>
<script>
const tl = gsap.timeline({paused: true});
tl.to('.orb1', {x: 540, y: 820, duration: $safeDur, ease: 'sine.inOut'}, 0);
tl.to('.orb2', {x: -480, y: -740, duration: $safeDur, ease: 'sine.inOut'}, 0);
$steps
window.__timelines = window.__timelines || {};
window.__timelines['main'] = tl;
</script></body></html>''';
}
