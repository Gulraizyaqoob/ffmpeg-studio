import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import '../models/ai_action_plan.dart';
import '../services/agent_service.dart';
import '../services/ai_tools_service.dart';
import '../services/gemini_model_router.dart';
import '../services/voice_command.dart';
import 'ai_action_preview_dialog.dart';

class AgentPanel extends StatefulWidget {
  final List<AgentTool> tools;
  final String Function() readState;
  final String Function()? readStatus;
  final VoidCallback? onCancel;
  final VoidCallback onClose;
  final String? initialPrompt;
  final ValueNotifier<String?>? incomingPrompt;

  const AgentPanel({
    super.key,
    required this.tools,
    required this.readState,
    this.readStatus,
    this.onCancel,
    required this.onClose,
    this.initialPrompt,
    this.incomingPrompt,
  });

  @override
  State<AgentPanel> createState() => _AgentPanelState();
}

// Persisted in memory while the app runs so closing/reopening keeps the chat.
final List<Map<String, String>> _history = [];
List<AgentAction> _pending = [];
Offset? _pos;
Size _size = const Size(415, 550);
bool _minimized = false;
String _agentLang = 'ur'; // 'ur' | 'en'
bool _langLoaded = false;
bool _bypassQuickActionPreview = true;

File _prefsFile() {
  final base = Platform.environment['LOCALAPPDATA'] ??
      Platform.environment['USERPROFILE'] ??
      Directory.systemTemp.path;
  final dir = Directory('$base/FFmpegStudioPro');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  return File('${dir.path}/agent_prefs.json');
}

void _loadAgentPrefsOnce() {
  if (_langLoaded) return;
  _langLoaded = true;
  try {
    final f = _prefsFile();
    if (f.existsSync()) {
      final map = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      final saved = '${map['lang'] ?? 'ur'}'.trim().toLowerCase();
      if (saved == 'en' || saved == 'ur') _agentLang = saved;
    }
  } catch (_) {}
}

void _saveAgentPrefs() {
  try {
    _prefsFile().writeAsStringSync(jsonEncode({'lang': _agentLang}));
  } catch (_) {}
}

const Set<String> _kQuickTools = {
  'seek',
  'split',
  'set_clip_speed',
  'toggle_clip_mute',
  'duplicate_clip',
  'add_marker',
  'undo',
  'redo',
  'set_aspect_ratio',
  'reels_format',
  'add_transition',
  'enhance_color',
  'set_color_grade',
  'apply_lut',
  'set_fades',
  'set_cinematic_bars',
  'caption_style',
  'set_caption_font',
  'edit_caption',
  'caption_emojis',
  'shift_captions',
  'cleanup_captions',
  'add_text_layer',
  'add_shape_layer',
  'open_image_studio',
  'set_volume',
  'add_sfx',
  'switch_sequence',
  'list_quran_options',
  'quran_topic_search',
  'list_brand_kits',
  'save_brand_kit',
  'youtube_search',
};

const Map<String, String> _kToolLabelsUrdu = {
  'seek': 'پلے ہیڈ منتقل کریں',
  'split': 'کلپ کاٹیں (Split)',
  'delete_ranges': 'منتخب حصے حذف کریں',
  'remove_silence': 'فالتو خاموشی ہٹائیں',
  'set_clip_speed': 'ویڈیو اسپیڈ بدلیں',
  'toggle_clip_mute': 'آواز میوٹ/ان میوٹ',
  'duplicate_clip': 'کلپ ڈپلیکیٹ کریں',
  'delete_selected': 'منتخب آئٹم حذف کریں',
  'freeze_frame': 'فریز فریم لگائیں',
  'add_marker': 'مارکر شامل کریں',
  'undo': 'واپس (Undo)',
  'redo': 'دوبارہ (Redo)',
  'set_aspect_ratio': 'ویڈیو ریشو بدلیں',
  'reels_format': '9:16 ریل فارمیٹ',
  'auto_reframe': 'AI آٹو ری فریم',
  'punch_zoom': 'پنچ زوم لگائیں',
  'ken_burns': 'کین برنز اینیمیشن',
  'add_transition': 'ٹرانزیشن لگائیں',
  'enhance_color': 'آٹو کلر بہتر کریں',
  'set_color_grade': 'کلر گریڈنگ سیٹ کریں',
  'apply_lut': 'سینیمیٹک LUT لگائیں',
  'set_fades': 'فیڈ ان / فیڈ آؤٹ',
  'set_cinematic_bars': 'سینیمیٹک بارز',
  'add_captions': 'C1 آٹو کیپشنز بنائیں',
  'caption_style': 'کیپشن اسٹائل بدلیں',
  'set_caption_font': 'فونٹ اور کیپشن سیٹنگ',
  'edit_caption': 'C1 کیپشن ایڈٹ کریں',
  'fix_captions_ai': 'AI سے کیپشنز درست کریں',
  'translate_captions': 'کیپشنز کا ترجمہ (C2)',
  'caption_emojis': 'کیپشن ایموجیز',
  'shift_captions': 'کیپشن ٹائمنگ شفٹ',
  'cleanup_captions': 'کیپشن اوورلیپ صاف کریں',
  'export_srt': 'SRT فائل محفوظ کریں',
  'burn_captions': 'کیپشنز ویڈیو میں برن کریں',
  'add_text_layer': 'ایڈیٹ ایبل ٹیکسٹ لیئر',
  'add_shape_layer': 'شیپ لیئر شامل کریں',
  'add_image': 'تصویر / PNG شامل کریں',
  'edit_image': 'تصویر ایڈٹ کریں',
  'auto_broll': 'AI آٹو B-Roll لگائیں (V2)',
  'open_image_studio': 'امیج اسٹوڈیو کھولیں',
  'remove_background': 'بیک گراؤنڈ ہٹائیں',
  'voiceover': 'AI وائس اوور بنائیں',
  'clean_audio_noise': 'آواز کا شور ہٹائیں',
  'set_volume': 'والیوم سیٹ کریں',
  'add_sfx': 'ساؤنڈ ایفیکٹ (SFX)',
  'extract_audio': 'آڈیو الگ نکالیں',
  'replace_audio': 'ویڈیو کی آڈیو بدلیں',
  'list_quran_options': '50 اسلامی تھیمز اور قاری فہرست',
  'quran_captions': 'قرآنی آیات C1 پر لگائیں',
  'quran_video': 'قرآن ویڈیو بنائیں (C1 ایڈیٹ ایبل)',
  'youtube_search': 'یوٹیوب تلاش کریں',
  'download_video': 'ویڈیو ڈاؤن لوڈ کریں',
  'make_reel': 'شارٹ ریل بنائیں',
  'audio_reels': '5 ریلز سیکوئنس بنائیں',
  'switch_sequence': 'سیکوئنس بدلیں',
  'trim_clip': 'ویڈیو ٹرم کریں',
  'rotate_flip': 'ویڈیو گھمائیں / فلپ کریں',
  'merge_clips': 'کلپس آپس میں جوڑیں',
  'add_watermark': 'واٹر مارک / لوگو لگائیں',
  'extract_frame': 'فریم تصویر (JPG) نکالیں',
  'convert_or_compress': 'کمپریس / فارمیٹ / GIF بدلیں',
  'add_black_video': 'بلیک کینوس ویڈیو شامل کریں',
  'export': 'ایکسپورٹ ونڈو کھولیں',
  'export_reel': 'ریل ایکسپورٹ کریں (9:16)',
  'export_all_reels': 'تمام ریلز ایک ساتھ ایکسپورٹ',
  'podcast_edit': 'پوڈکاسٹ ملٹی کیم ایڈٹ',
  'multicam_edit': 'ملٹی کیم ویڈیو شوٹ ایڈٹ (2-4 کیمرے)',
  'quran_topic_search': 'موضوع سے قرآنی آیات تلاش کریں',
  'remove_retakes': 'غلط بولے جملے اور Retakes کاٹیں',
  'analyze_video_vision': 'Gemini Vision سے ویڈیو مناظر دیکھیں',
  'full_video_polish': '1-کلک مکمل ویڈیو پولش (آٹو پائلٹ)',
  'topic_to_video': 'موضوع سے پوری ویڈیو بنائیں (AI ڈاکیومنٹری)',
  'generate_thumbnail': 'AI وائرل تھمب نیل بنائیں',
  'youtube_seo_package': 'یوٹیوب ٹائٹلز، چیپٹرز اور ٹیگز',
  'list_brand_kits': 'برانڈ کٹس دکھائیں',
  'save_brand_kit': 'چینل برانڈ کٹ محفوظ کریں',
  'apply_brand_kit': 'چینل برانڈ کٹ لگائیں',
  'add_bgm_and_beats': 'بیک گراؤنڈ ہم/میوزک + آٹو ڈکنگ/بیٹ کٹس',
};

const Map<String, String> _kToolLabelsEn = {
  'seek': 'Move Playhead',
  'split': 'Split Clip',
  'delete_ranges': 'Ripple Delete Ranges',
  'remove_silence': 'Auto Remove Silence',
  'set_clip_speed': 'Set Clip Speed',
  'toggle_clip_mute': 'Mute / Unmute Clip',
  'duplicate_clip': 'Duplicate Clip',
  'delete_selected': 'Delete Selected Item',
  'freeze_frame': 'Insert Freeze Frame',
  'add_marker': 'Add Timeline Marker',
  'undo': 'Undo',
  'redo': 'Redo',
  'set_aspect_ratio': 'Set Aspect Ratio',
  'reels_format': '9:16 Reels Format',
  'auto_reframe': 'AI Auto-Reframe Subject',
  'punch_zoom': 'Retention Punch Zoom',
  'ken_burns': 'Ken Burns Animation',
  'add_transition': 'Apply Transition',
  'enhance_color': 'Auto Color Enhance',
  'set_color_grade': 'Adjust Color Grading',
  'apply_lut': 'Apply Cinematic LUT',
  'set_fades': 'Set Fade In / Out',
  'set_cinematic_bars': 'Cinematic Letterbox Bars',
  'add_captions': 'Generate C1 Auto Captions',
  'caption_style': 'Apply Caption Style Preset',
  'set_caption_font': 'Configure Caption Font & Layout',
  'edit_caption': 'Edit C1 Captions',
  'fix_captions_ai': 'AI Proofread & Fix Captions',
  'translate_captions': 'Translate Captions (C2/C3)',
  'caption_emojis': 'Caption Emojis',
  'shift_captions': 'Shift Caption Timings',
  'cleanup_captions': 'Clean Caption Overlaps',
  'export_srt': 'Export .SRT File',
  'burn_captions': 'Direct Burn Captions',
  'add_text_layer': 'Add Editable Text Layer',
  'add_shape_layer': 'Add Shape Layer',
  'add_image': 'Add Image / Stock / PNG',
  'edit_image': 'Edit Image / Layer',
  'auto_broll': 'Smart AI Auto B-Roll (V2)',
  'open_image_studio': 'Open Image Editor Studio',
  'remove_background': 'Remove Background (AI)',
  'voiceover': 'Generate AI Voiceover',
  'clean_audio_noise': 'Clean Voice Background Noise',
  'set_volume': 'Set Master Volume',
  'add_sfx': 'Add Sound Effect (SFX)',
  'extract_audio': 'Extract Audio Track',
  'replace_audio': 'Replace Video Audio',
  'list_quran_options': 'List 50 Islamic Themes & Qaris',
  'quran_captions': 'Add Quran Ayat to C1',
  'quran_video': 'Create Quran Video (Editable C1)',
  'youtube_search': 'Search YouTube',
  'download_video': 'Download Video to Timeline',
  'make_reel': 'Create Viral Short Sequence',
  'audio_reels': 'Create 5 Reel Sequences',
  'switch_sequence': 'Switch Sequence',
  'trim_clip': 'Trim Video Clip',
  'rotate_flip': 'Rotate / Mirror Video',
  'merge_clips': 'Merge Timeline Clips',
  'add_watermark': 'Apply Text / Logo Watermark',
  'extract_frame': 'Capture Frame Snapshot (JPG)',
  'convert_or_compress': 'Compress / Convert / GIF',
  'add_black_video': 'Add Solid Canvas Video',
  'export': 'Open Export Dialog',
  'export_reel': 'Export 9:16 Reel (1080p)',
  'export_all_reels': 'Batch Export All Reels',
  'podcast_edit': '2-Cam Podcast Edit',
  'multicam_edit': 'Multi-Cam Shoot Edit (2–4 Cams)',
  'quran_topic_search': 'Search Quran Ayat by Topic',
  'remove_retakes': 'Smart AI Retake & Filler Cutter',
  'analyze_video_vision': 'Gemini Vision Scene Analyzer',
  'full_video_polish': '1-Click Full Video Polish (Auto-Pilot)',
  'topic_to_video': 'Topic-to-Full-Video Maker',
  'generate_thumbnail': 'AI Viral Thumbnail Maker',
  'youtube_seo_package': 'YouTube Chapters, Titles & SEO',
  'list_brand_kits': 'List Channel Brand Kits',
  'save_brand_kit': 'Save Channel Brand Kit',
  'apply_brand_kit': 'Apply Channel Brand Kit',
  'add_bgm_and_beats': 'Add BGM / Hum + Auto-Duck & Beat-Sync',
};

const List<({String label, String prompt, IconData icon})> _kQuickChipsUr = [
  (
    label: '1-کلک مکمل ویڈیو ایڈٹ',
    prompt: 'اس ویڈیو کو مکمل پولش کر دو: آواز کا شور صاف کرو، خاموشی اور غلط ری ٹیکس کاٹو، C1 کیپشنز، کلر، B-Rolls اور SFX لگا دو',
    icon: Icons.rocket_launch_outlined,
  ),
  (
    label: 'غلط Retakes کاٹیں',
    prompt: 'ویڈیو میں جہاں میں نے غلط یا دوبارہ جملے بولے ہیں (Retakes اور فالتو الفاظ) وہ خود کاٹ دو',
    icon: Icons.auto_fix_high,
  ),
  (
    label: 'آٹو B-Rolls لگائیں',
    prompt: 'میری ویڈیو کا ٹرانسکرپٹ بنا کر اس کے مطابق بہترین Stock امیجز (Ken Burns کے ساتھ)، PNG اور HyperFrames والے B-Rolls لگا دو',
    icon: Icons.layers_outlined,
  ),
  (
    label: 'موضوع سے پوری ویڈیو',
    prompt: 'اسلامی تاریخ کے سنہری دور پر 5 مناظر والی معلوماتی اردو ریل بنا دو وائس اوور اور کیپشنز کے ساتھ',
    icon: Icons.movie_filter_outlined,
  ),
  (
    label: 'قرآن ویڈیو (50 تھیمز)',
    prompt: 'صبر کے موضوع پر مدینہ تھیم کے ساتھ لفظ بہ لفظ سنہری ہائی لائٹ والی قرآنی ویڈیو بنا دو',
    icon: Icons.auto_awesome,
  ),
  (
    label: 'وائرل تھمب نیل + SEO',
    prompt: 'اس ویڈیو کا بہترین فریم چن کر وائرل یوٹیوب تھمب نیل بناؤ اور یوٹیوب چیپٹرز و ٹائٹلز بھی بنا دو',
    icon: Icons.image_outlined,
  ),
  (
    label: 'ملٹی کیم شوٹ ایڈٹ',
    prompt: 'میری ملٹی کیم ویڈیو شوٹ کو آڈیو سنک کر کے آٹو اسپیکر کٹس اور خاموشی ہٹا کر ایڈٹ کر دو',
    icon: Icons.videocam_outlined,
  ),
];

const List<({String label, String prompt, IconData icon})> _kQuickChipsEn = [
  (
    label: '1-Click Full Polish',
    prompt: 'Run Full Video Polish: clean noise, cut silence & retakes, style C1 captions, enhance color, and add Smart V2 B-Rolls + SFX',
    icon: Icons.rocket_launch_outlined,
  ),
  (
    label: 'Cut Retakes & Fillers',
    prompt: 'Detect and cut out repeated retakes, stumbles, and filler words from my video',
    icon: Icons.auto_fix_high,
  ),
  (
    label: 'Smart Auto B-Roll',
    prompt: 'Transcribe my video and add relevant Stock images with Ken Burns, transparent PNGs, and HyperFrames B-rolls onto V2',
    icon: Icons.layers_outlined,
  ),
  (
    label: 'Topic-to-Full-Video',
    prompt: 'Create a 5-scene vertical documentary reel about Honeybees with AI voiceover, Ken Burns visuals, and C1 captions',
    icon: Icons.movie_filter_outlined,
  ),
  (
    label: 'Quran Video (50 Themes)',
    prompt: 'Search Quran ayat about Patience and build a Medina-theme video with golden word highlight on C1',
    icon: Icons.auto_awesome,
  ),
  (
    label: 'Viral Thumbnail + SEO',
    prompt: 'Generate an AI cutout viral thumbnail and YouTube chapters/titles package for this video',
    icon: Icons.image_outlined,
  ),
  (
    label: 'Multi-Cam Edit',
    prompt: 'Sync and auto-edit my multi-cam shoot with speaker switching and silence removal',
    icon: Icons.videocam_outlined,
  ),
];

class _AgentPanelState extends State<AgentPanel> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final _scroll = ScrollController();
  final _voice = VoiceCommand();
  bool _busy = false;
  bool _runningTool = false;
  bool _refreshingModels = false;
  String _liveStatus = '';
  Timer? _statusTimer;
  StreamSubscription<String>? _modelSub;

  static final _rtlRx =
      RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');

  bool get _isUr => _agentLang == 'ur';
  bool _isRtl(String text) => _rtlRx.hasMatch(text);
  Map<String, String> get _toolLabels =>
      _isUr ? _kToolLabelsUrdu : _kToolLabelsEn;

  @override
  void initState() {
    super.initState();
    _loadAgentPrefsOnce();
    _initModelRouter();
    widget.incomingPrompt?.addListener(_onIncomingPrompt);
    final initial = widget.initialPrompt;
    if (initial != null && initial.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _applyIncomingPrompt(initial);
      });
    }
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    _modelSub?.cancel();
    widget.incomingPrompt?.removeListener(_onIncomingPrompt);
    if (_voice.recording) {
      unawaited(_voice.cancel());
    }
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onIncomingPrompt() {
    final notifier = widget.incomingPrompt;
    if (notifier == null) return;
    final prompt = notifier.value;
    if (prompt == null || prompt.trim().isEmpty) return;
    notifier.value = null; // consume so reopening never duplicates it
    _applyIncomingPrompt(prompt);
  }

  void _applyIncomingPrompt(String? prompt) {
    final text = prompt?.trim() ?? '';
    if (text.isEmpty) return;
    if (!mounted) return;
    final existing = _input.text;
    final next = existing.isEmpty ? text : '$existing\n\n$text';
    setState(() {
      _input.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _inputFocus.requestFocus();
      // autoSend = false: call _send() here if auto-send is desired later.
    });
  }

  void _initModelRouter() {
    final router = GeminiModelRouter.shared;
    unawaited(router.ensureInitialized().then((_) {
      if (mounted) setState(() {});
    }));
    _modelSub = router.activeModelChanges.listen((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _refreshGeminiModels() async {
    if (_refreshingModels) return;
    setState(() => _refreshingModels = true);
    try {
      final res = await AiToolsService.refreshGeminiModels();
      if (!mounted) return;
      final prefix = res.ok ? 'Gemini models refreshed' : 'Refresh models failed';
      _add('model', '$prefix: ${res.message}');
    } finally {
      if (mounted) setState(() => _refreshingModels = false);
    }
  }

  void _setLanguage(String lang) {
    if (_agentLang == lang) return;
    setState(() => _agentLang = lang);
    _saveAgentPrefs();
  }

  void _startStatusPolling(String initial) {
    _liveStatus = initial;
    _statusTimer?.cancel();
    _statusTimer = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (!mounted || !_busy) return;
      final st = widget.readStatus?.call().trim() ?? '';
      if (st.isNotEmpty && st != _liveStatus) {
        setState(() => _liveStatus = st);
      }
    });
  }

  void _stopStatusPolling() {
    _statusTimer?.cancel();
    _statusTimer = null;
    _liveStatus = '';
  }

  /// Toggle live voice dictation. As the user speaks, partial words stream live
  /// into [_input.text]! Pressing Send at any time finishes & sends in 1 click!
  Future<void> _mic() async {
    try {
      if (!_voice.recording) {
        await _voice.start(
          lang: _agentLang,
          initialText: _input.text,
          onLiveText: (liveText) {
            if (!mounted) return;
            setState(() {
              _input.text = liveText;
              _input.selection =
                  TextSelection.collapsed(offset: _input.text.length);
            });
          },
        );
        if (mounted) setState(() {});
      } else {
        setState(() {
          _busy = true;
          _liveStatus = _isUr
              ? 'آخری الفاظ مکمل کیے جا رہے ہیں...'
              : 'Finishing live dictation...';
        });
        final text = await _voice.stop();
        if (text.isNotEmpty && mounted) {
          _input.text = text;
          _input.selection = TextSelection.collapsed(offset: text.length);
        }
      }
    } catch (e) {
      _add('model', _isUr ? 'وائس ایرر: $e' : 'Voice error: $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _liveStatus = '';
        });
      }
    }
  }

  Future<void> _cancelVoice() async {
    await _voice.cancel();
    if (mounted) setState(() {});
  }

  void _add(String role, String text) {
    _history.add({'role': role, 'text': text});
    if (mounted) setState(() {});
  }

  void _clearChat() {
    if (_busy) return;
    setState(() {
      _history.clear();
      _pending = [];
    });
  }

  /// Sends message immediately. If the microphone is currently recording,
  /// automatically stops recording, captures the final spoken words, and sends!
  Future<void> _send([String? overrideText]) async {
    if (_busy) return;

    String text;
    if (overrideText != null) {
      if (_voice.recording) await _voice.cancel();
      text = overrideText.trim();
    } else if (_voice.recording) {
      setState(() {
        _busy = true;
        _runningTool = false;
        _liveStatus = _isUr
            ? 'آواز مکمل کر کے پیغام بھیجا جا رہا ہے...'
            : 'Finishing voice & sending...';
      });
      try {
        final dictated = (await _voice.stop()).trim();
        final currentBox = _input.text.trim();
        text = dictated.isNotEmpty ? dictated : currentBox;
      } catch (e) {
        if (mounted) {
          setState(() {
            _busy = false;
            _liveStatus = '';
          });
        }
        _add('model', _isUr ? 'وائس ایرر: $e' : 'Voice error: $e');
        return;
      }
      _input.clear();
    } else {
      text = _input.text.trim();
      if (text.isNotEmpty) _input.clear();
    }

    if (text.isEmpty) {
      if (mounted) {
        setState(() {
          _busy = false;
          _liveStatus = '';
        });
      }
      return;
    }

    final word = text.toLowerCase();
    const approveWords = {
      'yes',
      'ok',
      'okay',
      'go',
      'do it',
      'run',
      'approve',
      'ہاں',
      'جی ہاں',
      'جی',
      'ٹھیک ہے',
      'کر دو',
      'چلاؤ',
      'منظور',
    };
    if (_pending.isNotEmpty && approveWords.contains(word)) {
      _add('user', text);
      return _approve();
    }

    _pending = [];
    setState(() {
      _busy = true;
      _runningTool = false;
      _liveStatus = _isUr ? 'ایجنٹ سوچ رہا ہے...' : 'Agent is planning...';
    });
    _add('user', text);

    try {
      final plan = await AgentService.plan(
        tools: widget.tools,
        projectState: widget.readState(),
        history: _history.length > 16
            ? _history.sublist(_history.length - 16)
            : _history,
        lang: _agentLang,
      );
      _pending = plan.actions;
      final runNow = plan.actions.length == 1 &&
          _kQuickTools.contains(plan.actions.single.tool) &&
          _bypassQuickActionPreview;
      if (plan.reply.isNotEmpty) {
        _add('model', plan.reply);
      }
      if (runNow) return _approve();
    } catch (e) {
      _add('model', _isUr ? 'مسئلہ پیش آیا: $e' : 'Error: $e');
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _liveStatus = '';
      });
    }
  }

  Future<void> _approve() async {
    final actions = List<AgentAction>.of(_pending);
    if (actions.isEmpty) return;
    final plan = AiActionPlan.fromActions(
      actions,
      (tool) => _toolLabels[tool] ?? tool,
      _estimateActionImpact,
    );
    final needsPreview = plan.requiresPreview ||
        (actions.length == 1 &&
            _kQuickTools.contains(actions.single.tool) &&
            !_bypassQuickActionPreview);
    setState(() {
      _pending = [];
      _busy = true;
      _runningTool = true;
    });
    _startStatusPolling(_isUr
        ? 'منصوبہ تیار کیا جا رہا ہے...'
        : (needsPreview ? 'Reviewing planned actions...' : 'Starting task...'));
    try {
      if (needsPreview) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AiActionPreviewDialog(
            plan: plan,
            onExecute: (step) => _executeAction(
              step.action,
              plan.steps
                      .where((selectedStep) => selectedStep.selected)
                      .toList()
                      .indexOf(step) +
                  1,
              plan.steps.where((selectedStep) => selectedStep.selected).length,
            ),
          ),
        );
      } else {
        for (var i = 0; i < actions.length; i++) {
          try {
            await _executeAction(actions[i], i + 1, actions.length);
          } catch (_) {
            break;
          }
        }
      }
    } finally {
      _stopStatusPolling();
      if (mounted) {
        setState(() {
          _busy = false;
          _runningTool = false;
        });
      }
    }
  }

  Future<void> _executeAction(
    AgentAction action,
    int index,
    int total,
  ) async {
    final label = _toolLabels[action.tool] ?? action.tool;
    if (mounted) {
      setState(() => _liveStatus = '$index/$total: $label...');
    }
    try {
      final tool = widget.tools.firstWhere((t) => t.name == action.tool);
      final result = await tool.run(action.args);
      if (result.trim().isNotEmpty) {
        _add('model', '✓ $label\n$result');
      } else {
        _add(
          'model',
          _isUr ? '✓ $label مکمل ہو گیا' : '✓ $label completed',
        );
      }
    } catch (error) {
      _add(
        'model',
        _isUr ? '✕ $label ناکام ہوا:\n$error' : '✕ $label failed:\n$error',
      );
      rethrow;
    }
  }

  String _estimateActionImpact(AgentAction action) {
    if (action.args.isEmpty) {
      final estimate = switch (action.tool) {
        'add_captions' => 'generate timed captions for the active clip',
        'auto_broll' => 'add relevant B-roll overlays to the active sequence',
        'clean_audio_noise' => 'denoise audio on the active clip',
        'punch_zoom' => 'add retention punch-ins about every 8 seconds',
        'remove_silence' => 'cut detected pauses of about 0.6 seconds or longer',
        'split' => 'split the active clip at the requested playhead position',
        _ => 'depends on project content',
      };
      return 'Estimated impact: $estimate';
    }
    final details = action.args.entries.map((entry) {
      final value = entry.value;
      if (value is List) return '${entry.key}: ${value.length} item(s)';
      final key = entry.key.toLowerCase();
      if (value is num &&
          (key.contains('count') ||
              key.contains('sec') ||
              key.contains('duration'))) {
        return 'est. ${entry.key}: $value';
      }
      final text = '$value';
      return '${entry.key}: ${text.length > 36 ? '${text.substring(0, 36)}…' : text}';
    }).take(2).join(' • ');
    return 'Estimated impact: $details';
  }

  String _formatActionPreview(AgentAction a) {
    final label = _toolLabels[a.tool] ?? a.tool;
    if (a.args.isEmpty) return label;
    final compactArgs = a.args.entries
        .map((e) {
          final val = '${e.value}';
          return '${e.key}: ${val.length > 36 ? '${val.substring(0, 36)}…' : val}';
        })
        .join(' • ');
    return '$label ($compactArgs)';
  }

  @override
  Widget build(BuildContext context) {
    const bgSurface = Color(0xFF0D1321);
    const bgHeader = Color(0xFF131C2E);
    const bgCard = Color(0xFF172236);
    const bgUser = Color(0xFF0E4F63);
    const accent = Color(0xFF06B6D4);
    const accentGreen = Color(0xFF10B981);
    const borderCol = Color(0xFF253552);

    final screen = MediaQuery.of(context).size;
    final w = _size.width.clamp(320.0, screen.width - 16).toDouble();
    final h = _minimized
        ? 48.0
        : _size.height.clamp(320.0, screen.height - 16).toDouble();
    final at = _pos ?? Offset(screen.width - w - 16, screen.height - h - 16);
    final x = at.dx
        .clamp(8.0, (screen.width - w - 8).clamp(8.0, screen.width))
        .toDouble();
    final y = at.dy
        .clamp(8.0, (screen.height - h - 8).clamp(8.0, screen.height))
        .toDouble();
    final isRec = _voice.recording;

    return Positioned(
      left: x,
      top: y,
      width: w,
      height: h,
      child: Material(
        color: Colors.transparent,
        child: Container(
          decoration: BoxDecoration(
            color: bgSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderCol, width: 1.2),
            boxShadow: const [
              BoxShadow(
                color: Color(0xAA000000),
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              // ==================== HEADER BAR + LANGUAGE SWITCH ====================
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (d) =>
                    setState(() => _pos = Offset(x, y) + d.delta),
                onPanEnd: (_) => setState(() {
                  if (x < 36) _pos = Offset(8, y);
                  if (x > screen.width - w - 36) {
                    _pos = Offset(screen.width - w - 8, y);
                  }
                }),
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: const BoxDecoration(
                    color: bgHeader,
                    border:
                        Border(bottom: BorderSide(color: borderCol, width: 1)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 25,
                        height: 25,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [accent, accentGreen],
                          ),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: const Icon(Icons.auto_awesome,
                            size: 14, color: Colors.white),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'FFmpeg Studio AI Agent',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              _isUr
                                  ? 'اردو اسسٹنٹ • مکمل ایڈیٹر کنٹرول'
                                  : 'AI Assistant • Full Studio Control',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Language Toggle Pill: اردو | EN
                      Container(
                        height: 24,
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: bgSurface,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: borderCol),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildLangBtn('اردو', 'ur', accent),
                            _buildLangBtn('EN', 'en', accent),
                          ],
                        ),
                      ),
                      PopupMenuButton<bool>(
                        tooltip: _isUr
                            ? 'ایک مرحلے کے فوری کام کا پیش منظر چھوڑیں'
                            : 'Skip preview for one-step quick actions',
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 28, minHeight: 28),
                        icon: const Icon(
                          Icons.fact_check_outlined,
                          size: 16,
                          color: Color(0xFF94A3B8),
                        ),
                        onSelected: (value) => setState(
                          () => _bypassQuickActionPreview = value,
                        ),
                        itemBuilder: (context) => [
                          PopupMenuItem<bool>(
                            value: !_bypassQuickActionPreview,
                            child: Row(
                              children: [
                                Icon(
                                  _bypassQuickActionPreview
                                      ? Icons.check_box
                                      : Icons.check_box_outline_blank,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _isUr
                                      ? 'ایک مرحلے کے فوری کام کا پیش منظر چھوڑیں'
                                      : 'Skip preview for one-step quick actions',
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 4),
                      if (_history.isNotEmpty && !_minimized)
                        IconButton(
                          tooltip: _isUr ? 'چیٹ صاف کریں' : 'Clear chat',
                          padding: EdgeInsets.zero,
                          constraints:
                              const BoxConstraints(minWidth: 28, minHeight: 28),
                          icon: const Icon(Icons.delete_sweep_outlined,
                              size: 16, color: Color(0xFF94A3B8)),
                          onPressed: _busy ? null : _clearChat,
                        ),
                      IconButton(
                        tooltip: _minimized
                            ? (_isUr ? 'کھولیں' : 'Expand')
                            : (_isUr ? 'چھوٹا کریں' : 'Minimize'),
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 28, minHeight: 28),
                        icon: Icon(
                          _minimized ? Icons.open_in_full : Icons.minimize,
                          size: 15,
                          color: const Color(0xFF94A3B8),
                        ),
                        onPressed: () =>
                            setState(() => _minimized = !_minimized),
                      ),
                      IconButton(
                        tooltip: _isUr ? 'بند کریں' : 'Close',
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 28, minHeight: 28),
                        icon: const Icon(Icons.close,
                            size: 16, color: Color(0xFF94A3B8)),
                        onPressed: widget.onClose,
                      ),
                    ],
                  ),
                ),
              ),

              if (!_minimized) ...[
                Builder(builder: (_) {
                  final active = GeminiModelRouter.shared.activeModel;
                  final label = active.isEmpty
                      ? 'Auto (Recommended)'
                      : 'Auto • $active';
                  return Container(
                    height: 26,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: const BoxDecoration(
                      color: Color(0xFF0B1526),
                      border: Border(
                        bottom: BorderSide(color: borderCol, width: 1),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.memory_rounded,
                          size: 12,
                          color: active.isEmpty
                              ? const Color(0xFF94A3B8)
                              : accentGreen,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Tooltip(
                            message: active.isEmpty
                                ? 'Auto (Recommended): tries the saved working model first, then ranked Gemini fallbacks'
                                : 'Last working Gemini model: $active (automatic fallback active)',
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFCBD5E1),
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        InkWell(
                          onTap: _refreshingModels ? null : _refreshGeminiModels,
                          borderRadius: BorderRadius.circular(4),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 3),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_refreshingModels)
                                  const SizedBox(
                                    width: 10,
                                    height: 10,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.5,
                                      color: accentGreen,
                                    ),
                                  )
                                else
                                  const Icon(
                                    Icons.refresh_rounded,
                                    size: 13,
                                    color: Color(0xFF94A3B8),
                                  ),
                                const SizedBox(width: 3),
                                const Text(
                                  'Refresh',
                                  style: TextStyle(
                                    color: Color(0xFF94A3B8),
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                // ==================== CHAT MESSAGES OR WELCOME ====================
                Expanded(
                  child: _history.isEmpty
                      ? _buildWelcomeEmptyState(bgCard, borderCol, accent)
                      : ListView.builder(
                          controller: _scroll,
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                          itemCount: _history.length,
                          itemBuilder: (_, idx) {
                            final m = _history[_history.length - 1 - idx];
                            final isUser = m['role'] == 'user';
                            final txt = m['text'] ?? '';
                            final rtl = _isRtl(txt);
                            return Align(
                              alignment: isUser
                                  ? Alignment.centerRight
                                  : Alignment.centerLeft,
                              child: Container(
                                constraints: BoxConstraints(maxWidth: w * 0.86),
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 9),
                                decoration: BoxDecoration(
                                  color: isUser ? bgUser : bgCard,
                                  borderRadius: BorderRadius.only(
                                    topLeft: const Radius.circular(12),
                                    topRight: const Radius.circular(12),
                                    bottomLeft:
                                        Radius.circular(isUser ? 12 : 3),
                                    bottomRight:
                                        Radius.circular(isUser ? 3 : 12),
                                  ),
                                  border: Border.all(
                                    color: isUser
                                        ? accent.withAlpha(110)
                                        : borderCol,
                                  ),
                                ),
                                child: SelectableText(
                                  txt,
                                  textDirection: rtl
                                      ? TextDirection.rtl
                                      : TextDirection.ltr,
                                  textAlign:
                                      rtl ? TextAlign.right : TextAlign.left,
                                  style: const TextStyle(
                                    color: Color(0xFFF1F5F9),
                                    fontSize: 13.5,
                                    height: 1.55,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),

                // ==================== LIVE PROGRESS BAR + STOP ====================
                if (_busy)
                  Container(
                    width: double.infinity,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: const BoxDecoration(
                      color: Color(0xFF101B2E),
                      border: Border(top: BorderSide(color: borderCol)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: accent,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _liveStatus.isEmpty
                                    ? (_isUr
                                        ? 'پروسیسنگ جاری ہے...'
                                        : 'Processing...')
                                    : _liveStatus,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textDirection: _isRtl(_liveStatus)
                                    ? TextDirection.rtl
                                    : TextDirection.ltr,
                                style: const TextStyle(
                                  color: Color(0xFF67E8F9),
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            if (_runningTool && widget.onCancel != null)
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: const Color(0xFFF87171),
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 8),
                                  minimumSize: const Size(0, 28),
                                ),
                                onPressed: () {
                                  widget.onCancel?.call();
                                  setState(() => _liveStatus = _isUr
                                      ? 'روکا جا رہا ہے...'
                                      : 'Stopping...');
                                },
                                icon: const Icon(Icons.stop_circle_outlined,
                                    size: 15),
                                label: Text(
                                  _isUr ? 'روکیں' : 'Stop',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        const LinearProgressIndicator(
                          minHeight: 2.5,
                          backgroundColor: Color(0xFF1E293B),
                          color: accent,
                        ),
                      ],
                    ),
                  ),

                // ==================== APPROVAL CARD ====================
                if (_pending.isNotEmpty && !_busy)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF112438),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: accent.withAlpha(140)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _isUr
                              ? 'اجازت درکار ہے (یہ کام چلائے جائیں گے):'
                              : 'Approval required (actions to run):',
                          textDirection:
                              _isUr ? TextDirection.rtl : TextDirection.ltr,
                          style: const TextStyle(
                            color: Color(0xFF67E8F9),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 5),
                        for (final a in _pending)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(
                              '• ${_formatActionPreview(a)}',
                              textDirection:
                                  _isUr ? TextDirection.rtl : TextDirection.ltr,
                              style: const TextStyle(
                                color: Color(0xFFE2E8F0),
                                fontSize: 12,
                                height: 1.4,
                              ),
                            ),
                          ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(
                              onPressed: () => setState(() => _pending = []),
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFF94A3B8),
                              ),
                              child: Text(_isUr ? 'منسوخ' : 'Cancel'),
                            ),
                            const SizedBox(width: 6),
                            FilledButton.icon(
                              onPressed: _approve,
                              style: FilledButton.styleFrom(
                                backgroundColor: accentGreen,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 8),
                              ),
                              icon: const Icon(Icons.play_arrow_rounded,
                                  size: 18),
                              label: Text(_isUr
                                  ? 'منظور کریں اور چلائیں'
                                  : 'Approve & Run'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                // ==================== LIVE VOICE DICTATION BANNER ====================
                if (isRec)
                  Container(
                    width: double.infinity,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    color: const Color(0xFF3B0A14),
                    child: Row(
                      children: [
                        const Icon(Icons.graphic_eq_rounded,
                            color: Color(0xFFFB7185), size: 15),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            _isUr
                                ? 'لائیو سن رہا ہوں... بولتے جائیں اور سیدھا Send دبا دیں!'
                                : 'Listening live... speak & press Send directly!',
                            textDirection:
                                _isUr ? TextDirection.rtl : TextDirection.ltr,
                            style: const TextStyle(
                                color: Color(0xFFFFE4E6), fontSize: 11.5),
                          ),
                        ),
                        TextButton(
                          onPressed: _cancelVoice,
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFFFDA4AF),
                            minimumSize: const Size(0, 24),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          child: Text(
                            _isUr ? 'کینسل' : 'Cancel',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),

                // ==================== INPUT BAR (LIVE DICTATION + 1-CLICK SEND) ====================
                Container(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
                  decoration: const BoxDecoration(
                    color: bgHeader,
                    border: Border(top: BorderSide(color: borderCol)),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: isRec
                            ? (_isUr
                                ? 'صرف ریکارڈنگ روکیں (یا سیدھا Send دبائیں)'
                                : 'Pause mic (or press Send directly)')
                            : (_isUr ? 'بول کر لکھیں' : 'Live voice dictation'),
                        icon: Icon(
                          isRec ? Icons.pause_circle_filled : Icons.mic_none_rounded,
                          color: isRec ? const Color(0xFFFB7185) : accent,
                          size: 22,
                        ),
                        onPressed: _busy ? null : _mic,
                      ),
                      Expanded(
                        child: TextField(
                          controller: _input,
                          focusNode: _inputFocus,
                          enabled: !_busy,
                          textDirection: _input.text.isEmpty
                              ? (_isUr ? TextDirection.rtl : TextDirection.ltr)
                              : (_isRtl(_input.text)
                                  ? TextDirection.rtl
                                  : TextDirection.ltr),
                          style: const TextStyle(
                              color: Colors.white, fontSize: 13.5),
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => _send(),
                          decoration: InputDecoration(
                            hintText: isRec
                                ? (_isUr
                                    ? 'بولتے جائیں، الفاظ یہاں لکھے جا رہے ہیں...'
                                    : 'Speak now, words appear here live...')
                                : (_isUr
                                    ? 'اردو میں بولیں یا لکھیں...'
                                    : 'Speak or type an editing command...'),
                            hintTextDirection:
                                _isUr ? TextDirection.rtl : TextDirection.ltr,
                            hintStyle: TextStyle(
                              color: isRec
                                  ? const Color(0xFFFDA4AF)
                                  : const Color(0xFF64748B),
                              fontSize: 12.5,
                            ),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            filled: true,
                            fillColor: bgSurface,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: isRec
                                    ? const Color(0xFFFB7185)
                                    : borderCol,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: isRec
                                    ? const Color(0xFFFB7185)
                                    : borderCol,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: isRec ? const Color(0xFFFB7185) : accent,
                                width: 1.3,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      // Send works BOTH normally AND while live recording!
                      IconButton(
                        tooltip: isRec
                            ? (_isUr
                                ? 'ریکارڈنگ مکمل کر کے فوراً بھیجیں'
                                : 'Finish voice & send immediately')
                            : (_isUr ? 'بھیجیں' : 'Send'),
                        icon: Icon(
                          Icons.send_rounded,
                          color: isRec ? accentGreen : accent,
                          size: 21,
                        ),
                        onPressed: _busy ? null : () => _send(),
                      ),
                    ],
                  ),
                ),

                // ==================== RESIZE HANDLE ====================
                Container(
                  color: bgHeader,
                  padding: const EdgeInsets.only(left: 4, bottom: 2),
                  alignment: Alignment.centerLeft,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeDownLeft,
                    child: GestureDetector(
                      onPanUpdate: (d) => setState(() {
                        final nw =
                            (w - d.delta.dx).clamp(320.0, x + w).toDouble();
                        _pos = Offset(x + w - nw, y);
                          _size = Size(
                          nw,
                          (h + d.delta.dy).clamp(320.0, screen.height - 24).toDouble(),
                        );
                      }),
                      child: const Padding(
                        padding: EdgeInsets.all(2),
                        child: Icon(Icons.south_west,
                            size: 13, color: Color(0xFF64748B)),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLangBtn(String label, String code, Color accent) {
    final active = _agentLang == code;
    return InkWell(
      onTap: () => _setLanguage(code),
      borderRadius: BorderRadius.circular(5),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: active ? accent : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? const Color(0xFF041019) : const Color(0xFF94A3B8),
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildWelcomeEmptyState(Color bgCard, Color borderCol, Color accent) {
    final chips = _isUr ? _kQuickChipsUr : _kQuickChipsEn;
    final dir = _isUr ? TextDirection.rtl : TextDirection.ltr;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: bgCard,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderCol),
            ),
            child: Column(
              crossAxisAlignment:
                  _isUr ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                Text(
                  _isUr
                      ? 'السلام علیکم! میں آپ کا ویڈیو ایڈیٹنگ ایجنٹ ہوں 🎬'
                      : 'Hi! I am your FFmpeg Studio AI Editor 🎬',
                  textDirection: dir,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _isUr
                      ? 'مائیک دبا کر بولتے جائیں (الفاظ ساتھ ساتھ لکھے جائیں گے) اور سیدھا Send دبا دیں! میں آٹو B-Rolls (Stock + Ken Burns + PNG + HyperFrames)، تصاویر ایڈ/ایڈٹ، ملٹی کیم شوٹ، C1 کیپشنز، 50 اسلامی تھیمز والی قرآن ویڈیو اور مکمل ویڈیو ایڈیٹنگ خود کر سکتا ہوں۔'
                      : 'Tap the mic, speak live (words stream as you talk), and hit Send directly! I can create Smart Auto B-Rolls (Stock + Ken Burns + PNG + HyperFrames), add/edit images, edit multi-cam shoots, style C1 captions, build Quran videos (50 Islamic themes), and run every studio tool.',
                  textDirection: dir,
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 12.3,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _isUr ? 'فوری کمانڈز:' : 'Quick Actions:',
            textDirection: dir,
            style: const TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: _isUr ? WrapAlignment.end : WrapAlignment.start,
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final chip in chips)
                InkWell(
                  onTap: () => _send(chip.prompt),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: bgCard,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: accent.withAlpha(90)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: _isUr
                          ? [
                              Text(
                                chip.label,
                                textDirection: TextDirection.rtl,
                                style: const TextStyle(
                                  color: Color(0xFFE2E8F0),
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Icon(chip.icon, size: 14, color: accent),
                            ]
                          : [
                              Icon(chip.icon, size: 14, color: accent),
                              const SizedBox(width: 5),
                              Text(
                                chip.label,
                                style: const TextStyle(
                                  color: Color(0xFFE2E8F0),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
