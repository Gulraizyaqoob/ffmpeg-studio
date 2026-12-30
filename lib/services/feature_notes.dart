import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Fast, non-blocking feature knowledge for the agent.
/// Always returns immediately from memory/disk cache (or built-in summary)
/// and refreshes from GitHub in the background at most once per day.
class FeatureNotes {
  static const _base =
      'https://raw.githubusercontent.com/Gulraizyaqoob/ffmpeg-studio/HEAD/lib/';
  static const _files = [
    'screens/home_screen.dart',
    'widgets/image_editor_studio.dart',
    'widgets/ai_tools_tab.dart',
    'widgets/properties_panel.dart',
    'widgets/timeline_panel.dart',
    'widgets/multicam_studio_dialog.dart',
    'widgets/hyperframes_card.dart',
    'widgets/sfx_studio_card.dart',
    'widgets/offline_ai_studio_card.dart',
    'widgets/news_article_highlight_card.dart',
    'widgets/motion_text_templates_panel.dart',
    'widgets/piper_voice_manager_dialog.dart',
  ];

  static const String _builtInSummary = '''
Built-in FFmpeg Studio modules:
- Timeline & Editing: Multi-track V1/V2/A1/A2/A3/C1/C2/C3 with Live Multi-Track Audio & SFX Playback across A1/A2/A3+, Video Stabilizer (Light/Medium/Strong/Tripod Lock for shaky videos), Pro Studio Tab (12 Pro Tools: Speed Ramping Velocity Curves, 60fps Optical Flow Slow-Mo, 1080p/2K/4K Upscaler & Denoiser, Split-Screen & Facecam PIP Studio, Motion Tracking Auto-Follow, Face/Plate/Logo Blur & Mosaic Censor, 10-Band EQ & -14 LUFS Audio Mastering Rack, Auto Scene Detection & Smart Cut Splitter, YouTube Thumbnail & Cover Designer, Reverse/Boomerang/Seamless Loop Maker, 4K Proxy Media Workflow, Auto-Chapters & Batch Multi-Ratio 16:9/9:16/1:1 Export), Blade Split, Ripple Delete, Speed, Mute, Freeze Frame, Markers, Nesting, Clipping Mask, Auto Reframe, Multi-Cam Studio, Multiple Sequences.
- Documentary Studio & Skill Importer (Phase 5): 5-Step Gated 100% Free 4K Documentary Pipeline (Import SKILL.md/.zip workflow templates with Narration Language override -> Curiosity Titles -> Clean TTS Script + Voiceover -> Continuity Bible + Numbered English Visual Scenes -> 100% Free Multi-Provider Image Engine with Auto-Fallback [Cloudflare Workers AI ~200+/day -> Hugging Face Serverless FLUX.1-schnell -> Pollinations Zero-Account Free Classic -> Local Stable Diffusion WebUI] + Aspect-Safe Local FFmpeg 4K UHD 3840x2160 Upscaler & ZIP Export -> 6 Smooth Anti-Jitter FFmpeg Ken Burns Motion Presets + Auto Whisper Voice-to-Scene Sync + 1-Click Timeline Assembly & Full Documentary MP4 Render with -16 dB Ducked Music).
- Production Safety & Local Asset Systems: Self-Frame Overlay Generator (extracts crisp frames from key moments of the source video into stylized rounded PIP cards with zero external scraping), Tagged Local Asset Library (indexes local SFX, B-Roll, Fonts & Music folders with mood/category/licenseSafe tags for varied copyright-safe AI selection), and Windows Batch Render Guard (Storage Guard auto-cleanup below configurable 60 GB default in strict priority order 1. duplicate temps -> 2. old preview renders -> 3. completed export cached intermediates while never touching raw footage + Thermal Cooldown auto-pause after 4h for 30m with live UI countdown and auto-resume).
- AI Rule Book, Learning Mode & Flag Frame: Persistent Per-Channel Editing Rule Books (local JSON with audioRules, multiCamRules, pacingRules, captionStyle, and customRules with mandatory rule + reason), One-Time Train Style (Learning Mode) from 2-5 YouTube tutorials (yt-dlp + Whisper) + local Best/Poor performing videos, 2-Tier Manager Agent & 4 Modular Specialist Skills (TalkingHeadSkill, EmotionalReelSkill, PodcastMultiCamSkill, TextStorySkill) outputting JSON EDLs executed via lossless FFmpeg -c copy, and Human-in-the-Loop "Flag Frame to AI" player toolbar button (captures PNG + exact timestamp, patches ONLY that segment, and optionally saves a permanent rule to the active Rule Book).
- Captions (C1/C2/C3): Auto Captions & Enriched Transcript Pipeline (Local Whisper word-level timestamps + FFmpeg silencedetect/RMS Audio Cue Analyzer detecting [PAUSE], [SILENCE], [BREATH] + Optional ElevenLabs Scribe API with audio event tags), Viral Presets (Hormozi, CapCut Neon, Urdu Nastaleeq, Cinematic Dual, MrBeast Pop, Highlight Pill, Glitch Tech, Minimal Clean), Pro Font Pack & Custom Fonts, AI Proofread/Fix, Translate to C2/C3, Auto Emojis, Timing Shift, Overlap Cleanup, Export SRT/VTT/TXT, Direct Burn.
- Color & FX: Video Effects Studio (34 Pro Video Effects including 35mm Film Grain, 16mm Vintage, VHS, Dreamy Glow/Halation, Light Leaks, Anamorphic Flare, RGB Split, Cyber Glitch, CCTV, Night Vision, Scanlines, Action Shake, Tilt-Shift Blur, Edge Blur, Noir B&W, Comic Sketch, Thermal, Duotones, Teal & Orange + stackable Film Grain), Auto Color Enhance, Brightness/Contrast/Saturation/Warmth/Vignette/Sharpen, Built-in LUT Pack & Custom .cube LUTs, Fade In/Out, Cinematic Bars, Retention Punch Zoom, Ken Burns Zoom, Green Screen / Chroma Key, Transitions between cuts.
- Audio & SFX: Pro Audio Studio (10 Tools in Audio Tab: Voice Changer & Cinematic Voice FX [10 presets], Reverb/Echo & Mosque Tilawat Hall Acoustics, Offline AI Vocal & Music Stem Splitter using UVR MDX-Net ONNX + Video Only / Audio Only strip, Built-In Copyright-Free BGM & Ambient Generator [8 styles incl. Islamic Vocal Pad, Cinematic, Lo-Fi, Rain, Ocean], Direct Windows Microphone Live Voiceover Recorder onto A2 with Play-While-Recording, Independent Pitch [-12..+12 st] & Tempo [0.5x..2.0x] Shifter, Pro Audio Fade-In/Out & Smooth Crossfade Joiner, Auto Beat Marker & Rhythm Sync, Podcast Auto-Leveler [dynaudnorm] + De-Breath Gate + Silence Tightener, Viral 8D Rotating Audio / Stereo Pan / 3D Wide Surround), Audio Spectrum Visualizers Studio (20 Audio-Reactive Designs synced to active audio/video), Voice Noise Removal, Edge/Kokoro/Piper Offline Neural Voiceover TTS (with Voice & Runtime Manager across AI Tools, Auto Dubbing, Documentary Studio, Auto Documentary & Agent `voiceover`), Auto Ducking, SFX Studio, Beat Sync Cuts, Auto Silence Jump-Cut.
- Media & Creation: News Article Highlighter Studio (in Edit Tab & Agent tool `news_article_highlight` — fetches any news URL or custom headline/article and auto-renders a documentary newspaper/web cutout video with animated marker highlight sweep, 3D camera zoom, spotlight dim & marker SFX in English/Urdu RTL onto V2 or V1), Stock Video Search & Download Hub (Mixkit, Pexels, Pixabay, Coverr, Wikimedia, Archive.org, NASA), Live-Editable Stickers Studio (72+ Subscribe/Sale/Buy Now/New Arrival/Social/Arrows/Islamic HD Stickers editable live in Properties Panel with separate Line 1 & Line 2 boxes + custom colors/shapes/icons + 200k+ Iconify Icons), 276+ Animated Motion Text Presets, Motion Graphics Templates Studio (40 built-in templates + custom saved templates, favorites & animated counters with cropped alpha overlay export), & Urdu/English Scrolling News Ticker Strips (پٹی), Free Online Open-Source AI Video Generator (Wan 2.1, LTX-Video, CogVideoX, HunyuanVideo, Online AI Cinema — zero local GPU load), Image Editor Studio (open_image_studio), Video/Image Background Removal, YouTube Video Search & Download, HyperFrames Motion Graphics, Quran Video (50 Islamic Themes + Reciters + Urdu Translations + Editable C1), Viral Reels & Batch Export Queue.
''';

  static String? _memCache;
  static bool _refreshing = false;

  static File get _cacheFile =>
      File('${Directory.systemTemp.path}/ffmpeg_studio_features_v2.txt');

  /// Instant non-blocking read (0ms network wait on user messages).
  static Future<String> load() async {
    if (_memCache != null && _memCache!.isNotEmpty) {
      return _memCache!;
    }
    final cache = _cacheFile;
    if (cache.existsSync()) {
      try {
        final text = cache.readAsStringSync();
        if (text.isNotEmpty) {
          _memCache = text;
          final ageHours =
              DateTime.now().difference(cache.lastModifiedSync()).inHours;
          if (ageHours >= 24) {
            unawaited(_refreshInBackground());
          }
          return text;
        }
      } catch (_) {}
    }
    unawaited(_refreshInBackground());
    return _builtInSummary;
  }

  static Future<void> _refreshInBackground() async {
    if (_refreshing) return;
    _refreshing = true;
    final label = RegExp(
        r'''(?:Text\(|tooltip:|label:|title:)\s*['"]([^'"$\n]{4,45})['"]''');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6);
    final out = StringBuffer(_builtInSummary);
    var fetchedAny = false;
    try {
      for (final f in _files) {
        try {
          final req = await client.getUrl(Uri.parse('$_base$f'));
          final res = await req.close().timeout(const Duration(seconds: 10));
          if (res.statusCode != 200) continue;
          final src = await res.transform(utf8.decoder).join();
          final found =
              label.allMatches(src).map((m) => m[1]!).toSet().take(60);
          if (found.isNotEmpty) {
            out.writeln('$f: ${found.join(' | ')}');
            fetchedAny = true;
          }
        } catch (_) {}
      }
      if (fetchedAny) {
        final str = out.toString();
        _memCache = str;
        try {
          _cacheFile.writeAsStringSync(str);
        } catch (_) {}
      }
    } finally {
      client.close(force: true);
      _refreshing = false;
    }
  }
}
