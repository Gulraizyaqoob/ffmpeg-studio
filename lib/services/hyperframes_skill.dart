// HyperFrames "Skill" for the in-app AI (Gemini / custom LLM).
//
// WHY THIS FILE EXISTS
// The official HyperFrames skills (`npx skills add heygen-com/hyperframes`) are
// installed into coding agents such as Claude Code / Cursor. This app does NOT
// use a coding agent: it sends ONE text prompt to Gemini through the API, so
// those skills are never loaded. This file is the same knowledge, condensed
// into prompt text + a validator + an auto-fixer, so every AI call follows the
// real HyperFrames composition contract.
//
// Place this file next to hyperframes_service.dart (lib/services/).

class HyperFramesSkill {
  HyperFramesSkill._();

  // ---------------------------------------------------------------------------
  // 1) CORE CONTRACT (placeholders: {{ID}} {{DUR}} {{W}} {{H}} {{FPS}})
  // ---------------------------------------------------------------------------
  static const String _coreRaw = r'''
=== HYPERFRAMES SKILL: COMPOSITION CONTRACT (follow EXACTLY) ===
HyperFrames renders HTML by SEEKING one paused GSAP timeline frame by frame in headless Chrome.
Anything NOT driven by that timeline will not animate correctly in the final video.

1. ROOT ELEMENT (exactly one, direct child of <body>):
   <div id="root" data-composition-id="{{ID}}" data-start="0" data-duration="{{DUR}}" data-width="{{W}}" data-height="{{H}}" data-fps="{{FPS}}" style="position:relative;width:{{W}}px;height:{{H}}px;overflow:hidden;">
   Put ALL artwork and captions inside this root. Do NOT use class="clip" in this single-scene composition.

2. SCRIPTS:
   - In <head>: <script src="./gsap.min.js"></script>  (local file; NEVER a CDN URL)
   - ONE <script> at the end of <body> using this exact skeleton:
       window.__timelines = window.__timelines || {};
       const tl = gsap.timeline({ paused: true });
       ... all tweens, with ABSOLUTE start times in seconds as the 3rd argument ...
       tl.set({}, {}, {{DUR}});              // keeps timeline length >= {{DUR}}s
       window.__timelines["{{ID}}"] = tl;    // key MUST equal data-composition-id

3. BANNED (these break deterministic rendering):
   CSS @keyframes, CSS animation / transition properties, requestAnimationFrame, setInterval,
   setTimeout, Math.random(), Date.now(), repeat:-1 or any infinite loop, external images /
   fonts / URLs, <video>, <audio>, <canvas> randomness.

4. LOOPING IDLE MOTION (blink, breathing, ear wiggle, hover, twinkle):
   schedule finite tweens with a for-loop at fixed times, for example:
       for (let t = 1.2; t < {{DUR}} - 0.6; t += 2.6) {
         tl.to("#eyes", { scaleY: 0.1, transformOrigin: "50% 50%", duration: 0.08, yoyo: true, repeat: 1 }, t);
       }
   Never use repeat:-1.

5. SVG TRANSFORM RULE (prevents characters teleporting to the top-left corner):
   - Position every character/prop with a static transform="translate(x,y) scale(s)" attribute on an
     OUTER <g>. Animate ONLY an INNER <g> that has NO transform attribute.
   - Pivot points: gsap.set(el, { transformOrigin: "50% 100%" }) (percent of the element's own box:
     ears "50% 100%", arms "50% 0%", head "50% 100%", wings "50% 50%").
   - Use svgOrigin only if you add the parent's translate to the pivot coordinates.

6. TIMING DISCIPLINE: every tween's (start + duration) must be <= {{DUR}}. Use gsap.set() for
   initial hidden states, then reveal with tl.to()/tl.fromTo() at explicit positions.

7. FONTS: system fonts only. Urdu/Arabic text: lang="ur" dir="rtl",
   font-family: "Jameel Noori Nastaleeq","Noto Nastaliq Urdu","Urdu Typesetting","Segoe UI",Tahoma,sans-serif;
   line-height >= 2.0 and vertical padding so Nastaliq ascenders/descenders are never clipped.

8. OUTPUT: ONLY one complete HTML document (<!DOCTYPE html> ... </html>). No markdown fences, no explanations.
''';

  // ---------------------------------------------------------------------------
  // 2) CARTOON ANIMATION SKILL
  // ---------------------------------------------------------------------------
  static const String _cartoonRaw = r'''
=== CARTOON ANIMATION SKILL (this is what separates a good scene from a bad one) ===
A. LAYERED DEPTH (at least 6 SVG layers, back to front):
   sky gradient -> far silhouettes (hills / trees / skyline) -> mid scenery (house, path, props)
   -> characters -> foreground (grass, flowers, rocks) -> light FX (glow circles, sparkles, vignette).
B. CHARACTERS: round, simple, flat-vector shapes. Thick outline (5-6 units, dark navy, never pure black),
   one highlight shape and one shade shape per body part. Characters fill 40-60% of the frame height,
   placed lower-middle. Keep the top 10% and bottom 22% of the frame free for the caption.
C. ANIMATION PRINCIPLES (use them, they are cheap with GSAP):
   - Anticipation: a tiny opposite move before every big move (crouch before a hop).
   - Squash & stretch on hops/landings: scaleY 0.88 / scaleX 1.1 on landing, 1.1 / 0.92 in the air.
   - Overshoot: ease "back.out(1.7)" or "elastic.out(1,0.5)" for pop-ins; "sine.inOut" for breathing.
   - Follow-through: ears, tails, wings lag 0.08-0.15s behind the body.
   - Offset timing: never start all parts at the same time; stagger by 0.05-0.12s.
   - Never use linear ease except for rotation of gears/clocks.
D. ALWAYS ALIVE: breathing (body scaleY 1 -> 1.02), blinking every ~2.6s, twinkling stars,
   swaying trees (rotation +-2 deg), floating sparkles/dust, glow pulsing. Use scheduled finite tweens.
E. CAMERA: wrap all artwork in <g id="cam"> and animate it across the WHOLE duration
   (slow push-in scale 1 -> 1.07, or a slow x pan of 40-80px). Add slight parallax: far layers move less.
F. SCENE TIMELINE: 0-0.6s entrance (fade/slide/pop), 0.6s to (end-0.8s) main action, last 0.8s hold + gentle settle.
   Scenes are cross-faded by the editor, so do not add a hard cut or black frame.
G. EMOTION: change eyes (size, pupil position), eyebrows and mouth. Mouth morph = two mouth shapes
   toggled with opacity (do not try path morphing). Add small cues: sweat drop, sparkle eyes, hearts.
H. QUALITY: write rich, polished artwork (roughly 250-450 lines of SVG + script). Do not leave the
   scene as a few plain shapes. Consistent colors with the ART STYLE BIBLE in every scene.
''';

  // ---------------------------------------------------------------------------
  // 3) Short rules for generic motion graphics (non-cartoon) prompts
  // ---------------------------------------------------------------------------
  static const String _motionRaw = r'''
5. HYPERFRAMES MOTION CONTRACT (GSAP 3, seekable, local):
   - In <head> include <script src="./gsap.min.js"></script> (bundled offline, NEVER a CDN).
   - Create exactly ONE paused timeline and register it. Skeleton at the end of <body>:
       window.__timelines = window.__timelines || {};
       const tl = gsap.timeline({ paused: true });
       ... tweens with explicit absolute start times ...
       tl.set({}, {}, {{DUR}});
       window.__timelines["{{ID}}"] = tl;
   - The key MUST equal the root's data-composition-id ("{{ID}}").
   - Use rich easing (back.out(1.7), elastic.out(1,0.5), expo.out, power4.out), staggered entrances,
     animated SVG stroke draw, and finite scheduled loops for pulses (never repeat:-1).
   - BANNED: CSS @keyframes / animation / transition, setInterval, setTimeout, requestAnimationFrame,
     Math.random(), Date.now(), external URLs, external fonts/images. If you add a <canvas> particle layer,
     drive it from tl progress with a seeded PRNG (let s=1337; const rand=()=>(s=(s*16807)%2147483647)/2147483647;).
''';

  static String _fill(
    String t, {
    required String id,
    required double dur,
    required int w,
    required int h,
    required int fps,
  }) {
    return t
        .replaceAll('{{ID}}', id)
        .replaceAll('{{DUR}}', dur.toStringAsFixed(2))
        .replaceAll('{{W}}', '$w')
        .replaceAll('{{H}}', '$h')
        .replaceAll('{{FPS}}', '$fps');
  }

  static String core({
    required String compositionId,
    required double durationSec,
    required int width,
    required int height,
    required int fps,
  }) =>
      _fill(_coreRaw,
          id: compositionId, dur: durationSec, w: width, h: height, fps: fps);

  static String motionGraphicsRules({
    required String compositionId,
    required double durationSec,
  }) =>
      _fill(_motionRaw,
          id: compositionId, dur: durationSec, w: 1920, h: 1080, fps: 30);

  // ---------------------------------------------------------------------------
  // 4) CHARACTER KIT (one design per story, reused by every scene => consistency)
  // ---------------------------------------------------------------------------
  static String characterKitPrompt({
    required String storyTitle,
    required String artStyleBible,
    required String sceneBriefs,
  }) {
    return '''
You are a character designer for a 2D flat-vector cartoon. Create ONE reusable SVG CHARACTER KIT for the story below.
The same kit will be pasted into every scene, so the characters look IDENTICAL in all scenes.

RULES:
1. Output ONLY raw SVG markup. Optionally one <defs> block first (gradient ids prefixed with the character name),
   then ONE top-level <g id="char_NAME"> per recurring character or creature (maximum 4, main character first).
   NO <svg>, NO <html>, NO markdown fences, NO comments, NO text outside the markup.
2. Draw each character around local origin (0,0) = bottom-center of the feet, standing upright, facing the camera,
   total height about 420 units (width about 300 units).
3. Every animatable part is its own child <g> with a UNIQUE id prefixed by the character name, for example:
   NAME_body, NAME_head, NAME_eyes (group of both eyes), NAME_eye_l, NAME_eye_r, NAME_ear_l, NAME_ear_r,
   NAME_arm_l, NAME_arm_r, NAME_leg_l, NAME_leg_r, NAME_tail, NAME_wing_l, NAME_wing_r, NAME_glow.
   Include BOTH NAME_mouth_happy (visible) and NAME_mouth_scared (opacity="0") when the story needs fear.
4. Static artwork only: no CSS, no scripts, no transform animations, no external references.
5. Arms hang straight down from the shoulder, ears stand upright from their base (so they can pivot at the joint).
6. Flat colors taken from the ART STYLE BIBLE, outline 5-6 units in dark navy (#0B1120), plus one highlight shape
   and one shade shape per major part. Round, friendly, expressive.

STORY TITLE: $storyTitle
ART STYLE BIBLE: $artStyleBible
SCENES (for context on which characters and expressions are needed):
$sceneBriefs
''';
  }

  // ---------------------------------------------------------------------------
  // 5) FULL CARTOON SCENE PROMPT
  // ---------------------------------------------------------------------------
  static String buildCartoonScenePrompt({
    required String compositionId,
    required int sceneIndex,
    required int sceneCount,
    required String storyTitle,
    required String artStyleBible,
    required String sceneTitle,
    required String visualPrompt,
    required String moodColor,
    required double durationSec,
    required int width,
    required int height,
    required int fps,
    required String captionInstruction,
    String characterKit = '',
  }) {
    final contract = core(
      compositionId: compositionId,
      durationSec: durationSec,
      width: width,
      height: height,
      fps: fps,
    );
    final kitBlock = characterKit.trim().isEmpty
        ? 'No pre-made kit is available: draw the characters yourself, following the ART STYLE BIBLE exactly, '
            'as named <g> parts with ids so they can be animated independently.'
        : '''
=== CHARACTER KIT (use these characters; do NOT redesign them) ===
Paste each character you need VERBATIM into the scene, inside a static outer group:
  <g transform="translate(X,Y) scale(S)"><g id="actor_NAME_move">  ...kit <g id="char_NAME"> verbatim...  </g></g>
Animate the kit parts by their ids (blink NAME_eyes, wave NAME_arm_r, wiggle NAME_ear_l ...), and move the whole
character with #actor_NAME_move (gsap x / y only). Do not change the kit's colors or proportions.
Paste any <defs> from the kit into the scene's <defs>.
$characterKit
=== END CHARACTER KIT ===''';

    return '''
You are a Master 2D Cartoon Animator creating ONE scene as a HyperFrames HTML composition.

$contract

$_cartoonRaw

$kitBlock

SCENE CANVAS: one <svg viewBox="0 0 $width $height" width="$width" height="$height"> filling the root.
$captionInstruction
(The caption sits in the bottom 22% of the frame; fade it in at 0.3s and out 0.3s before the end using GSAP.)

SHARED ART STYLE BIBLE (must match all other scenes):
$artStyleBible

STORY TITLE: $storyTitle
SCENE $sceneIndex OF $sceneCount: $sceneTitle
MOOD ACCENT COLOR: $moodColor
DURATION: ${durationSec.toStringAsFixed(1)} seconds
SCENE ACTION & VISUALS (draw and animate exactly this):
$visualPrompt
''';
  }

  // ---------------------------------------------------------------------------
  // 6) LINT: finds problems that make HyperFrames render a broken/static video
  // ---------------------------------------------------------------------------
  static List<String> lint(String html, {required String compositionId}) {
    final problems = <String>[];
    final lower = html.toLowerCase();

    if (!lower.contains('<svg') || !lower.contains('</svg>')) {
      problems.add('Missing inline <svg> artwork.');
    }
    if (!RegExp(r'data-composition-id\s*=').hasMatch(html)) {
      problems.add(
          'Root element has no data-composition-id (it must be "$compositionId").');
    }
    if (!lower.contains('__timelines')) {
      problems.add(
          'No window.__timelines registration. Create const tl = gsap.timeline({ paused: true }) and set window.__timelines["$compositionId"] = tl.');
    }
    if (RegExp(r'gsap\.timeline\(\s*\)').hasMatch(html)) {
      problems.add('gsap.timeline() must be created with { paused: true }.');
    }
    if (lower.contains('@keyframes') ||
        RegExp(r'animation(-name)?\s*:').hasMatch(lower)) {
      problems.add(
          'CSS @keyframes / animation are not seekable. Convert EVERY animation to GSAP tweens on the paused timeline.');
    }
    if (RegExp(r'transition\s*:').hasMatch(lower)) {
      problems.add('CSS transition is not seekable. Remove it and use GSAP.');
    }
    if (RegExp(r'setinterval|settimeout|requestanimationframe|math\.random|date\.now')
        .hasMatch(lower)) {
      problems.add(
          'Banned non-deterministic API found (setInterval/setTimeout/requestAnimationFrame/Math.random/Date.now).');
    }
    if (RegExp(r'(src|href)\s*=\s*[\x22\x27](?:https?:)?//(?![^\x22\x27]*gsap)',
            caseSensitive: false)
        .hasMatch(html)) {
      problems.add(
          'External URL found in src/href. Everything must be inline or local (only ./gsap.min.js is allowed).');
    }
    if (html.length < 3500) {
      problems.add(
          'Artwork is far too simple. Add layered scenery (6+ layers), a detailed character and richer animation.');
    }
    return problems;
  }

  static String repairPrompt({
    required String html,
    required List<String> problems,
    required String compositionId,
    required double durationSec,
    required int width,
    required int height,
    required int fps,
  }) {
    final list = problems.map((e) => '- $e').join('\n');
    return '''
You are a HyperFrames composition fixer. The HTML below FAILED validation.
Fix ONLY the listed problems. Keep the artwork, characters, colors, caption text and animation design;
convert any CSS animation into equivalent GSAP tweens on the paused timeline.

PROBLEMS TO FIX:
$list

${core(compositionId: compositionId, durationSec: durationSec, width: width, height: height, fps: fps)}

Return ONLY the complete corrected HTML document (<!DOCTYPE html> ... </html>).

HTML TO FIX:
$html
''';
  }

  // ---------------------------------------------------------------------------
  // 7) GUARD: deterministic safety net applied to every AI result
  // ---------------------------------------------------------------------------
  static String applyGuard(
    String html, {
    required String compositionId,
    required double durationSec,
    required int width,
    required int height,
    required int fps,
  }) {
    var out = html;
    final dur = durationSec.toStringAsFixed(2);

    // Infinite GSAP loops make the timeline infinite -> cut to a large finite count.
    out = out.replaceAll(RegExp(r'repeat\s*:\s*-1'), 'repeat: 80');

    // If the AI forgot the composition attributes on <div id="root">, add them.
    if (!RegExp(r'data-composition-id\s*=').hasMatch(out) &&
        RegExp(r'<div[^>]*id="root"').hasMatch(out)) {
      out = out.replaceFirstMapped(
        RegExp(r'<div([^>]*)id="root"'),
        (m) =>
            '<div${m[1]}id="root" data-composition-id="$compositionId" data-start="0" data-duration="$dur" data-width="$width" data-height="$height" data-fps="$fps"',
      );
    }

    // Use the id that is actually written in the HTML (fallback: requested id).
    final idMatch =
        RegExp(r'data-composition-id\s*=\s*"([^"]+)"').firstMatch(out);
    final id = idMatch != null ? idMatch.group(1)! : compositionId;

    final tail = '''
<script>
(function(){
  try {
    window.__timelines = window.__timelines || {};
    var id = ${_jsString(id)};
    var t = window.__timelines[id];
    if (!t) {
      var ks = Object.keys(window.__timelines);
      if (ks.length) { t = window.__timelines[ks[0]]; window.__timelines[id] = t; }
    }
    if (!t && typeof gsap !== "undefined") {
      t = gsap.timeline({ paused: true });
      window.__timelines[id] = t;
    }
    if (t && t.duration() < $dur) { t.set({}, {}, $dur); }
  } catch (e) {}
})();
</script>
''';

    final bodyEnd = out.toLowerCase().lastIndexOf('</body>');
    if (bodyEnd >= 0) {
      out = '${out.substring(0, bodyEnd)}$tail${out.substring(bodyEnd)}';
    } else {
      out = '$out\n$tail';
    }
    return out;
  }

  static String _jsString(String s) =>
      '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
}
