import 'dart:async';
import 'package:flutter/material.dart';
import '../services/agent_service.dart';
import '../services/voice_command.dart';

class AgentPanel extends StatefulWidget {
  final List<AgentTool> tools;
  final String Function() readState;
  final String Function()? readStatus;
  final VoidCallback? onCancel;
  final VoidCallback onClose;

  const AgentPanel({
    super.key,
    required this.tools,
    required this.readState,
    this.readStatus,
    this.onCancel,
    required this.onClose,
  });

  @override
  State<AgentPanel> createState() => _AgentPanelState();
}

// Persisted in memory while the app runs so closing/reopening keeps the chat.
final List<Map<String, String>> _history = [];
List<AgentAction> _pending = [];
Offset? _pos;
Size _size = const Size(400, 540);
bool _minimized = false;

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
  'open_image_studio': 'امیج اسٹوڈیو کھولیں',
  'remove_background': 'بیک گراؤنڈ ہٹائیں',
  'voiceover': 'AI وائس اوور بنائیں',
  'clean_audio_noise': 'آواز کا شور ہٹائیں',
  'set_volume': 'والیوم سیٹ کریں',
  'add_sfx': 'ساؤنڈ ایفیکٹ (SFX)',
  'list_quran_options': '50 اسلامی تھیمز اور قاری فہرست',
  'quran_captions': 'قرآنی آیات C1 پر لگائیں',
  'quran_video': 'قرآن ویڈیو بنائیں (C1 ایڈیٹ ایبل)',
  'youtube_search': 'یوٹیوب تلاش کریں',
  'download_video': 'ویڈیو ڈاؤن لوڈ کریں',
  'make_reel': 'شارٹ ریل بنائیں',
  'audio_reels': '5 ریلز سیکوئنس بنائیں',
  'switch_sequence': 'سیکوئنس بدلیں',
  'export': 'ایکسپورٹ ونڈو کھولیں',
  'export_reel': 'ریل ایکسپورٹ کریں (9:16)',
  'export_all_reels': 'تمام ریلز ایک ساتھ ایکسپورٹ',
  'podcast_edit': 'پوڈکاسٹ ملٹی کیم ایڈٹ',
};

const List<({String label, String prompt, IconData icon})> _kQuickChips = [
  (
    label: 'قرآن ویڈیو',
    prompt: 'سورۃ الفاتحہ کی قرآن ویڈیو بناؤ مدینہ تھیم کے ساتھ اور کیپشنز C1 پر رکھو',
    icon: Icons.auto_awesome,
  ),
  (
    label: '50 اسلامی تھیمز',
    prompt: 'قرآن ویڈیو کے تمام اسلامی تھیمز، قاری اور اردو تراجم دکھاؤ',
    icon: Icons.palette_outlined,
  ),
  (
    label: 'خاموشی ہٹائیں',
    prompt: 'اس ویڈیو سے تمام فالتو خاموشی ہٹا دو',
    icon: Icons.content_cut,
  ),
  (
    label: 'C1 آٹو کیپشنز',
    prompt: 'اس ویڈیو کے اردو آٹو کیپشنز C1 پر بنا دو',
    icon: Icons.subtitles_outlined,
  ),
  (
    label: 'کلر اور آواز بہتر',
    prompt: 'ویڈیو کا کلر بہتر کرو اور آواز کا بیک گراؤنڈ شور ہٹا دو',
    icon: Icons.tune,
  ),
  (
    label: 'پوڈکاسٹ ایڈٹ',
    prompt: 'میرا دو کیمروں والا پوڈکاسٹ ایڈٹ کر دو',
    icon: Icons.podcasts,
  ),
  (
    label: 'تمام ریلز ایکسپورٹ',
    prompt: 'تمام تیار ریلز ایک ساتھ ایکسپورٹ کر دو',
    icon: Icons.movie_creation_outlined,
  ),
];

class _AgentPanelState extends State<AgentPanel> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _voice = VoiceCommand();
  bool _busy = false;
  bool _runningTool = false;
  String _liveStatus = '';
  Timer? _statusTimer;

  static final _rtlRx = RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');

  bool _isRtl(String text) => _rtlRx.hasMatch(text);

  @override
  void dispose() {
    _statusTimer?.cancel();
    if (_voice.recording) {
      unawaited(_voice.cancel());
    }
    _input.dispose();
    _scroll.dispose();
    super.dispose();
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

  // Tap to start recording, tap again to transcribe cleanly into Urdu/English text.
  Future<void> _mic() async {
    try {
      if (!_voice.recording) {
        await _voice.start();
        if (mounted) setState(() {});
      } else {
        setState(() {
          _busy = true;
          _liveStatus = 'آواز کو اردو متن میں بدلا جا رہا ہے...';
        });
        final text = await _voice.stop();
        if (text.isNotEmpty && mounted) {
          _input.text = text;
          _input.selection = TextSelection.collapsed(offset: text.length);
        }
      }
    } catch (e) {
      _add('model', 'وائس ایرر: $e');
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

  Future<void> _send([String? overrideText]) async {
    final text = (overrideText ?? _input.text).trim();
    if (text.isEmpty || _busy) return;
    if (overrideText == null) _input.clear();

    final word = text.toLowerCase();
    const approveWords = {
      'yes',
      'ok',
      'okay',
      'go',
      'do it',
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
      _liveStatus = 'ایجنٹ سوچ رہا ہے...';
    });
    _add('user', text);

    try {
      final plan = await AgentService.plan(
        tools: widget.tools,
        projectState: widget.readState(),
        history: _history.length > 16
            ? _history.sublist(_history.length - 16)
            : _history,
      );
      _pending = plan.actions;
      final runNow = plan.actions.isNotEmpty &&
          plan.actions.every((a) => _kQuickTools.contains(a.tool));
      if (plan.reply.isNotEmpty) {
        _add('model', plan.reply);
      }
      if (runNow) return _approve();
    } catch (e) {
      _add('model', 'مسئلہ پیش آیا: $e');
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
    setState(() {
      _pending = [];
      _busy = true;
      _runningTool = true;
    });
    _startStatusPolling('کام شروع کیا جا رہا ہے...');
    try {
      for (var i = 0; i < actions.length; i++) {
        final a = actions[i];
        final label = _kToolLabelsUrdu[a.tool] ?? a.tool;
        if (mounted) {
          setState(() => _liveStatus = '${i + 1}/${actions.length}: $label...');
        }
        try {
          final tool = widget.tools.firstWhere((t) => t.name == a.tool);
          final result = await tool.run(a.args);
          if (result.trim().isNotEmpty) {
            _add('model', '✓ $label\n$result');
          } else {
            _add('model', '✓ $label مکمل ہو گیا');
          }
        } catch (e) {
          _add('model', '✕ $label ناکام ہوا:\n$e');
          break;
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

  String _formatActionPreview(AgentAction a) {
    final label = _kToolLabelsUrdu[a.tool] ?? a.tool;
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
    final w = _size.width.clamp(300.0, screen.width - 16).toDouble();
    final h = _minimized
        ? 48.0
        : _size.height.clamp(300.0, screen.height - 16).toDouble();
    final at = _pos ?? Offset(screen.width - w - 16, screen.height - h - 16);
    final x = at.dx.clamp(8.0, (screen.width - w - 8).clamp(8.0, screen.width)).toDouble();
    final y = at.dy.clamp(8.0, (screen.height - h - 8).clamp(8.0, screen.height)).toDouble();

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
              // ==================== HEADER BAR ====================
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (d) => setState(() => _pos = Offset(x, y) + d.delta),
                onPanEnd: (_) => setState(() {
                  if (x < 36) _pos = Offset(8, y);
                  if (x > screen.width - w - 36) _pos = Offset(screen.width - w - 8, y);
                }),
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: const BoxDecoration(
                    color: bgHeader,
                    border: Border(bottom: BorderSide(color: borderCol, width: 1)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [accent, accentGreen],
                          ),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: const Icon(Icons.auto_awesome,
                            size: 15, color: Colors.white),
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'FFmpeg Studio AI Agent',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'اردو اسسٹنٹ • مکمل ایڈیٹر کنٹرول',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_history.isNotEmpty && !_minimized)
                        IconButton(
                          tooltip: 'چیٹ صاف کریں',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                          icon: const Icon(Icons.delete_sweep_outlined,
                              size: 17, color: Color(0xFF94A3B8)),
                          onPressed: _busy ? null : _clearChat,
                        ),
                      IconButton(
                        tooltip: _minimized ? 'کھولیں' : 'چھوٹا کریں',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                        icon: Icon(
                          _minimized ? Icons.open_in_full : Icons.minimize,
                          size: 16,
                          color: const Color(0xFF94A3B8),
                        ),
                        onPressed: () => setState(() => _minimized = !_minimized),
                      ),
                      IconButton(
                        tooltip: 'بند کریں',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                        icon: const Icon(Icons.close,
                            size: 17, color: Color(0xFF94A3B8)),
                        onPressed: widget.onClose,
                      ),
                    ],
                  ),
                ),
              ),

              if (!_minimized) ...[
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
                                    bottomLeft: Radius.circular(isUser ? 12 : 3),
                                    bottomRight: Radius.circular(isUser ? 3 : 12),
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
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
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
                                    ? 'پروسیسنگ جاری ہے...'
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
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                  minimumSize: const Size(0, 28),
                                ),
                                onPressed: () {
                                  widget.onCancel?.call();
                                  setState(() => _liveStatus = 'روکا جا رہا ہے...');
                                },
                                icon: const Icon(Icons.stop_circle_outlined, size: 15),
                                label: const Text('روکیں', style: TextStyle(fontSize: 12)),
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
                        const Text(
                          'اجازت درکار ہے (یہ کام چلائے جائیں گے):',
                          textDirection: TextDirection.rtl,
                          style: TextStyle(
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
                              textDirection: TextDirection.rtl,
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
                              child: const Text('منسوخ'),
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
                              icon: const Icon(Icons.play_arrow_rounded, size: 18),
                              label: const Text('منظور کریں اور چلائیں'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                // ==================== VOICE RECORDING BANNER ====================
                if (_voice.recording)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    color: const Color(0xFF450A0A),
                    child: Row(
                      children: [
                        const Icon(Icons.fiber_manual_record,
                            color: Color(0xFFEF4444), size: 14),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'آواز ریکارڈ ہو رہی ہے... ختم کرنے پر مائیک بٹن دبائیں',
                            textDirection: TextDirection.rtl,
                            style: TextStyle(color: Colors.white, fontSize: 12),
                          ),
                        ),
                        TextButton(
                          onPressed: _cancelVoice,
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFFFCA5A5),
                            minimumSize: const Size(0, 26),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          child: const Text('کینسل', style: TextStyle(fontSize: 11)),
                        ),
                      ],
                    ),
                  ),

                // ==================== INPUT BAR ====================
                Container(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
                  decoration: const BoxDecoration(
                    color: bgHeader,
                    border: Border(top: BorderSide(color: borderCol)),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: _voice.recording ? 'ریکارڈنگ بند کریں' : 'اردو میں بولیں',
                        icon: Icon(
                          _voice.recording ? Icons.stop_circle : Icons.mic_none_rounded,
                          color: _voice.recording
                              ? const Color(0xFFEF4444)
                              : accent,
                          size: 22,
                        ),
                        onPressed: _busy ? null : _mic,
                      ),
                      Expanded(
                        child: TextField(
                          controller: _input,
                          enabled: !_busy,
                          textDirection: _input.text.isEmpty || _isRtl(_input.text)
                              ? TextDirection.rtl
                              : TextDirection.ltr,
                          style: const TextStyle(color: Colors.white, fontSize: 13.5),
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => _send(),
                          decoration: InputDecoration(
                            hintText: 'اردو میں حکم لکھیں یا بولیں...',
                            hintTextDirection: TextDirection.rtl,
                            hintStyle: const TextStyle(
                                color: Color(0xFF64748B), fontSize: 13),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            filled: true,
                            fillColor: bgSurface,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(color: borderCol),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(color: borderCol),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(color: accent, width: 1.3),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'بھیجیں',
                        icon: const Icon(Icons.send_rounded, color: accent, size: 20),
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
                        final nw = (w - d.delta.dx).clamp(300.0, x + w).toDouble();
                        _pos = Offset(x + w - nw, y);
                        _size = Size(nw, (h + d.delta.dy).clamp(300.0, screen.height - 24));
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

  Widget _buildWelcomeEmptyState(Color bgCard, Color borderCol, Color accent) {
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
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  'السلام علیکم! میں آپ کا ویڈیو ایڈیٹنگ ایجنٹ ہوں 🎬',
                  textDirection: TextDirection.rtl,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'مجھے اردو میں لکھیں یا مائیک سے بولیں — میں ویڈیو کٹنگ، خاموشی ہٹانے، C1 کیپشنز، فونٹس، کلر گریڈنگ، 50 اسلامی تھیمز والی قرآن ویڈیو، 5 ریلز اور پوڈکاسٹ ایڈیٹنگ سب خود کر سکتا ہوں۔',
                  textDirection: TextDirection.rtl,
                  style: TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 12.5,
                    height: 1.55,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'فوری کمانڈز:',
            textDirection: TextDirection.rtl,
            style: TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final chip in _kQuickChips)
                InkWell(
                  onTap: () => _send(chip.prompt),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: bgCard,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: accent.withAlpha(90)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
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
