/// Complete Library of 276+ Distinct Video Text Animation & Motion Title Presets
/// Categories:
/// 1. Lower Thirds (32)
/// 2. News Ticker / Scrolling Strip پٹی (24)
/// 3. Name Cards & Speaker Tags (24)
/// 4. Chapter Reveals (28)
/// 5. Intro / Start Screens (28)
/// 6. End Screens / Outros (24)
/// 7. Kinetic & Bounce Animations (34)
/// 8. Typewriter, Mask & Reveal (26)
/// 9. Neon, Glitch & FX (28)
/// 10. Promo, YouTube, Callouts & Social (28)
/// Total: 276 distinct animated presets with full Urdu RTL & English LTR support!
class TextMotionPreset {
  final String id;
  final String name;
  final String category;
  final String layout;
  // Layout engines:
  // 'lower_third' | 'lower_third_glass' | 'lower_third_split' | 'lower_third_line'
  // 'ticker' | 'name_tag' | 'chapter' | 'chapter_big_num' | 'intro' | 'outro'
  // 'kinetic' | 'callout' | 'badge' | 'framed' | 'quote' | 'neon_box' | 'cinema'
  final String motion;
  // Motion engines:
  // 'pop' | 'elastic' | 'rubber_band' | 'slide_left' | 'slide_right' | 'slide_up' | 'slide_down'
  // 'whip_left' | 'whip_right' | 'wipe_left' | 'wipe_right' | 'mask_up' | 'mask_down'
  // 'curtain_open' | 'zoom_in' | 'zoom_out' | 'flip_x' | 'flip_y' | 'tilt_swing' | 'spin_in'
  // 'drop_slam' | 'skew_slide' | 'blur_focus' | 'spread' | 'typewriter' | 'word_reveal'
  // 'decode' | 'glitch' | 'neon_pulse' | 'shake' | 'float' | 'heartbeat' | 'marker_swipe'
  // 'ticker_scroll' | 'shimmer'
  final String sampleTitle;
  final String sampleSubtitle;
  final String sampleBadge;
  final String textColor;
  final String accentColor;
  final String accentColor2;
  final String bgColor;
  final double bgOpacity;
  final bool hasBg;
  final bool hasStroke;
  final String strokeColor;
  final double strokeWidth;
  final bool hasShadow;
  final bool isBold;
  final bool isItalic;
  final bool isRtl;
  final int fontSize;
  final double xPos;
  final double yPos;
  final String align; // 'left' | 'center' | 'right'
  final double cornerRadius;
  final double letterSpacing;
  final bool isTicker;
  final String tickerDirection; // 'auto' | 'rtl' | 'ltr'
  final double tickerSpeed;
  final double tickerHeight;
  final String tickerPosition; // 'bottom' | 'top' | 'custom'
  final bool isContinuous; // True for looping/continuous motion like pulse, float, glitch, ticker

  const TextMotionPreset({
    required this.id,
    required this.name,
    required this.category,
    required this.layout,
    required this.motion,
    required this.sampleTitle,
    this.sampleSubtitle = '',
    this.sampleBadge = '',
    this.textColor = '#FFFFFF',
    this.accentColor = '#06B6D4',
    this.accentColor2 = '#8B5CF6',
    this.bgColor = '#0B1120',
    this.bgOpacity = 0.86,
    this.hasBg = true,
    this.hasStroke = false,
    this.strokeColor = '#000000',
    this.strokeWidth = 2.5,
    this.hasShadow = true,
    this.isBold = true,
    this.isItalic = false,
    this.isRtl = false,
    this.fontSize = 56,
    this.xPos = 0.50,
    this.yPos = 0.50,
    this.align = 'center',
    this.cornerRadius = 10.0,
    this.letterSpacing = 0.0,
    this.isTicker = false,
    this.tickerDirection = 'auto',
    this.tickerSpeed = 165.0,
    this.tickerHeight = 74.0,
    this.tickerPosition = 'bottom',
    this.isContinuous = false,
  });
}

class TextMotionLibrary {
  static const List<({String id, String label})> categories = [
    (id: 'all', label: 'All (276)'),
    (id: 'lower_third', label: 'Lower Third'),
    (id: 'ticker', label: 'News Ticker (پٹی)'),
    (id: 'name_tag', label: 'Name Tags'),
    (id: 'chapter', label: 'Chapters'),
    (id: 'intro', label: 'Start / Intro'),
    (id: 'outro', label: 'End Screen'),
    (id: 'kinetic', label: 'Kinetic'),
    (id: 'reveal', label: 'Typewriter / Mask'),
    (id: 'fx', label: 'Neon / Glitch'),
    (id: 'promo', label: 'Promo / Social'),
  ];

  static final List<TextMotionPreset> allPresets = _buildAllPresets();

  static final Map<String, TextMotionPreset> _byIdMap = {
    for (final p in allPresets) p.id: p,
  };

  static TextMotionPreset? byId(String id) => _byIdMap[id];

  static List<TextMotionPreset> filter({
    String category = 'all',
    String query = '',
  }) {
    final q = query.trim().toLowerCase();
    return allPresets.where((p) {
      if (category != 'all' && p.category != category) return false;
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          p.category.toLowerCase().contains(q) ||
          p.layout.toLowerCase().contains(q) ||
          p.motion.toLowerCase().contains(q) ||
          p.sampleTitle.toLowerCase().contains(q) ||
          p.sampleBadge.toLowerCase().contains(q);
    }).toList();
  }

  static List<TextMotionPreset> _buildAllPresets() {
    final list = <TextMotionPreset>[];
    void add(TextMotionPreset p) => list.add(p);

    // =========================================================================
    // 1. LOWER THIRDS (32 Presets)
    // =========================================================================
    final l3Defs = <({
      String id, String name, String layout, String motion, String title,
      String sub, String badge, String txt, String ac1, String ac2, String bg,
      bool rtl, double rad, double op, bool stroke
    })>[
      (id: 'l3_broadcast_red', name: 'Broadcast News Red', layout: 'lower_third', motion: 'slide_left', title: 'BREAKING STORY', sub: 'Live Coverage • Studio Desk', badge: 'LIVE', txt: '#FFFFFF', ac1: '#EF4444', ac2: '#F97316', bg: '#090E1A', rtl: false, rad: 8, op: 0.92, stroke: false),
      (id: 'l3_corporate_cyan', name: 'Corporate Glass Cyan', layout: 'lower_third_glass', motion: 'wipe_left', title: 'Sarah Jenkins', sub: 'Chief Product Architect', badge: 'SPEAKER', txt: '#FFFFFF', ac1: '#06B6D4', ac2: '#3B82F6', bg: '#0F172A', rtl: false, rad: 12, op: 0.84, stroke: false),
      (id: 'l3_urdu_shahi', name: 'Urdu Shahi Lower Third', layout: 'lower_third', motion: 'slide_right', title: 'اہم ترین خبر • خاص رپورٹ', sub: 'پاکستان اسٹوڈیو نیوز ڈیسک', badge: 'تازہ ترین', txt: '#FFFFFF', ac1: '#FACC15', ac2: '#D97706', bg: '#0B1324', rtl: true, rad: 10, op: 0.92, stroke: false),
      (id: 'l3_urdu_breaking', name: 'Urdu Breaking Red L3', layout: 'lower_third_split', motion: 'whip_right', title: 'بریکنگ نیوز لائیو اپڈیٹ', sub: 'نمائندہ خصوصی • اسلام آباد', badge: 'اہم خبر', txt: '#FFFFFF', ac1: '#DC2626', ac2: '#FACC15', bg: '#111827', rtl: true, rad: 6, op: 0.94, stroke: false),
      (id: 'l3_urdu_islamic', name: 'Urdu Islamic Emerald L3', layout: 'lower_third_glass', motion: 'mask_up', title: 'خصوصی اسلامی بیان', sub: 'مفتی / مقرر کا تعارف', badge: 'نورِ علم', txt: '#FEF9C3', ac1: '#10B981', ac2: '#FACC15', bg: '#022C22', rtl: true, rad: 14, op: 0.90, stroke: false),
      (id: 'l3_minimal_line', name: 'Minimal Line Grow', layout: 'lower_third_line', motion: 'curtain_open', title: 'ALEXANDER WRIGHT', sub: 'Creative Film Director', badge: '', txt: '#FFFFFF', ac1: '#FFFFFF', ac2: '#94A3B8', bg: '#000000', rtl: false, rad: 0, op: 0.0, stroke: false),
      (id: 'l3_youtube_creator', name: 'YouTube Creator Bar', layout: 'lower_third_split', motion: 'pop', title: 'TECH WITH ALI', sub: 'Subscribe for Weekly Reviews', badge: 'YOUTUBE', txt: '#FFFFFF', ac1: '#FF0000', ac2: '#F97316', bg: '#111827', rtl: false, rad: 12, op: 0.92, stroke: false),
      (id: 'l3_podcast_purple', name: 'Podcast Guest Pill', layout: 'lower_third_glass', motion: 'elastic', title: 'DR. KAMRAN SHEIKH', sub: 'Episode 42 • Future of AI', badge: 'GUEST', txt: '#FFFFFF', ac1: '#A855F7', ac2: '#EC4899', bg: '#1E1B4B', rtl: false, rad: 22, op: 0.88, stroke: false),
      (id: 'l3_neon_cyber', name: 'Neon Cyber HUD L3', layout: 'neon_box', motion: 'glitch', title: 'CYBER MATRIX', sub: 'SYSTEM ONLINE // CH 04', badge: 'HUD', txt: '#ECFEFF', ac1: '#22D3EE', ac2: '#EC4899', bg: '#050814', rtl: false, rad: 8, op: 0.88, stroke: false),
      (id: 'l3_gold_luxury', name: 'Royal 24K Gold L3', layout: 'lower_third_line', motion: 'spread', title: 'SIGNATURE COLLECTION', sub: 'Limited Edition Premiere', badge: 'VIP', txt: '#FEF08A', ac1: '#FACC15', ac2: '#B45309', bg: '#09090B', rtl: false, rad: 6, op: 0.82, stroke: false),
      (id: 'l3_sports_green', name: 'Sports Match Card', layout: 'lower_third_split', motion: 'whip_left', title: 'PAK vs IND • FINAL', sub: 'Live Stadium Feed HD', badge: 'MATCH DAY', txt: '#FFFFFF', ac1: '#22C55E', ac2: '#84CC16', bg: '#052E16', rtl: false, rad: 8, op: 0.93, stroke: false),
      (id: 'l3_finance_teal', name: 'Market Analysis Bar', layout: 'lower_third', motion: 'slide_up', title: 'NASDAQ +2.45%', sub: 'Quarterly Tech Outlook', badge: 'MARKETS', txt: '#FFFFFF', ac1: '#14B8A6', ac2: '#06B6D4', bg: '#042F2E', rtl: false, rad: 8, op: 0.92, stroke: false),
      (id: 'l3_docu_clean', name: 'Netflix Documentary L3', layout: 'lower_third_line', motion: 'blur_focus', title: 'LAHORE, PAKISTAN', sub: 'December 2026 • Archive', badge: '', txt: '#F8FAFC', ac1: '#E2E8F0', ac2: '#64748B', bg: '#0F172A', rtl: false, rad: 4, op: 0.55, stroke: false),
      (id: 'l3_yellow_warn', name: 'Yellow Alert Ribbon', layout: 'lower_third', motion: 'skew_slide', title: 'IMPORTANT UPDATE', sub: 'Watch This Step Carefully', badge: 'ALERT', txt: '#09090B', ac1: '#09090B', ac2: '#DC2626', bg: '#FACC15', rtl: false, rad: 8, op: 0.96, stroke: false),
      (id: 'l3_white_minimal', name: 'Clean White Editorial', layout: 'lower_third', motion: 'mask_up', title: 'MARCUS CHEN', sub: 'Lead Design Director', badge: 'HOST', txt: '#0F172A', ac1: '#06B6D4', ac2: '#2563EB', bg: '#FFFFFF', rtl: false, rad: 10, op: 0.95, stroke: false),
      (id: 'l3_coral_vlog', name: 'Vlog Sunset Coral', layout: 'lower_third_glass', motion: 'rubber_band', title: 'DAY 03 IN TURKEY', sub: 'Istanbul Street Food Tour', badge: 'VLOG', txt: '#FFFFFF', ac1: '#FB7185', ac2: '#F97316', bg: '#1F1221', rtl: false, rad: 16, op: 0.88, stroke: false),
      (id: 'l3_blue_bbc', name: 'World Report Navy', layout: 'lower_third_split', motion: 'wipe_left', title: 'GLOBAL HEADLINES', sub: 'International Studio', badge: 'WORLD', txt: '#FFFFFF', ac1: '#2563EB', ac2: '#38BDF8', bg: '#0B132B', rtl: false, rad: 6, op: 0.94, stroke: false),
      (id: 'l3_amber_cinema', name: 'Cinema Warm Slate', layout: 'lower_third_line', motion: 'slide_left', title: 'DIRECTOR COMMENTARY', sub: 'Behind The Scenes', badge: 'BTS', txt: '#FEF3C7', ac1: '#F59E0B', ac2: '#EA580C', bg: '#1C1917', rtl: false, rad: 6, op: 0.86, stroke: false),
      (id: 'l3_mint_modern', name: 'Agency Fresh Mint', layout: 'lower_third_glass', motion: 'pop', title: 'DIGITAL GROWTH', sub: '2026 Strategy Playbook', badge: 'PRO TIP', txt: '#FFFFFF', ac1: '#2DD4BF', ac2: '#10B981', bg: '#0B1722', rtl: false, rad: 14, op: 0.88, stroke: false),
      (id: 'l3_pink_beauty', name: 'Rose Glam Lower Third', layout: 'lower_third_glass', motion: 'float', title: 'AYESHA STUDIO', sub: 'Makeup & Skincare Guide', badge: 'BEAUTY', txt: '#FFF1F2', ac1: '#F472B6', ac2: '#C084FC', bg: '#2A0F24', rtl: false, rad: 18, op: 0.86, stroke: false),
      (id: 'l3_tech_code', name: 'Developer Terminal L3', layout: 'lower_third', motion: 'typewriter', title: 'FLUTTER + FFMPEG', sub: 'Building Pro Desktop Apps', badge: 'DEV', txt: '#86EFAC', ac1: '#22C55E', ac2: '#06B6D4', bg: '#050C0A', rtl: false, rad: 6, op: 0.93, stroke: false),
      (id: 'l3_crimson_drama', name: 'Exposed Drama Bar', layout: 'lower_third_split', motion: 'drop_slam', title: 'THE REAL TRUTH', sub: 'Full Investigation Report', badge: 'EXCLUSIVE', txt: '#FFFFFF', ac1: '#E11D48', ac2: '#991B1B', bg: '#09090B', rtl: false, rad: 6, op: 0.95, stroke: false),
      (id: 'l3_indigo_edu', name: 'Course Module L3', layout: 'lower_third', motion: 'slide_up', title: 'LESSON 04: LIGHTING', sub: 'Masterclass Series', badge: 'MODULE', txt: '#E0E7FF', ac1: '#6366F1', ac2: '#06B6D4', bg: '#111530', rtl: false, rad: 10, op: 0.90, stroke: false),
      (id: 'l3_retro_vhs', name: 'Retro Tape L3', layout: 'framed', motion: 'shake', title: 'ARCHIVE FOOTAGE', sub: 'REC ● 1998-06-14', badge: 'VHS', txt: '#FEF08A', ac1: '#F97316', ac2: '#EC4899', bg: '#171024', rtl: false, rad: 4, op: 0.88, stroke: false),
      (id: 'l3_urdu_interview', name: 'Urdu Interview Tag', layout: 'lower_third_glass', motion: 'slide_right', title: 'مہمانِ خصوصی • ڈاکٹر احمد', sub: 'ماہرِ تعلیم و محقق', badge: 'انٹرویو', txt: '#FFFFFF', ac1: '#38BDF8', ac2: '#818CF8', bg: '#0C162D', rtl: true, rad: 14, op: 0.90, stroke: false),
      (id: 'l3_urdu_vlog', name: 'Urdu Vlog Gold Pop', layout: 'lower_third_split', motion: 'pop', title: 'آج کا خاص ولاگ', sub: 'ویڈیو کو لائک اور شیئر کریں', badge: 'ولاگ', txt: '#FEF08A', ac1: '#F59E0B', ac2: '#EF4444', bg: '#111827', rtl: true, rad: 12, op: 0.92, stroke: true),
      (id: 'l3_glass_frost', name: 'Frosted Ice Glass', layout: 'lower_third_glass', motion: 'zoom_in', title: 'WINTER LOOKBOOK', sub: 'Studio Campaign 2026', badge: 'HD', txt: '#FFFFFF', ac1: '#BAE6FD', ac2: '#38BDF8', bg: '#1E293B', rtl: false, rad: 16, op: 0.72, stroke: false),
      (id: 'l3_orange_fitness', name: 'Fitness Energy L3', layout: 'lower_third_split', motion: 'whip_left', title: 'HIIT WORKOUT • 15M', sub: 'No Equipment Fat Burn', badge: 'COACH', txt: '#FFFFFF', ac1: '#EA580C', ac2: '#FACC15', bg: '#18181B', rtl: false, rad: 8, op: 0.93, stroke: false),
      (id: 'l3_emerald_food', name: 'Chef Recipe Card', layout: 'lower_third', motion: 'mask_up', title: 'CHICKEN KARAHI', sub: 'Authentic Desi Recipe', badge: 'CHEF', txt: '#FFFFFF', ac1: '#16A34A', ac2: '#FACC15', bg: '#14261C', rtl: false, rad: 12, op: 0.92, stroke: false),
      (id: 'l3_gaming_esports', name: 'Esports Player L3', layout: 'neon_box', motion: 'skew_slide', title: 'SHADOW_PRO', sub: 'MVP • 24 Kills Streak', badge: 'PRO', txt: '#FFFFFF', ac1: '#EC4899', ac2: '#06B6D4', bg: '#090D16', rtl: false, rad: 6, op: 0.92, stroke: false),
      (id: 'l3_real_estate', name: 'Luxury Estate L3', layout: 'lower_third_line', motion: 'wipe_left', title: 'THE SKYLINE VILLA', sub: '5 Bed • Infinity Pool', badge: 'TOUR', txt: '#F8FAFC', ac1: '#D97706', ac2: '#FEF08A', bg: '#0C0A09', rtl: false, rad: 4, op: 0.85, stroke: false),
      (id: 'l3_minimal_dot', name: 'Clean Dot Accent L3', layout: 'lower_third_line', motion: 'slide_up', title: 'KEY TAKEAWAY', sub: 'Remember This Principle', badge: 'NOTE', txt: '#FFFFFF', ac1: '#22D3EE', ac2: '#A855F7', bg: '#0B1120', rtl: false, rad: 10, op: 0.78, stroke: false),
    ];
    for (final d in l3Defs) {
      add(TextMotionPreset(
        id: d.id, name: d.name, category: 'lower_third', layout: d.layout,
        motion: d.motion, sampleTitle: d.title, sampleSubtitle: d.sub, sampleBadge: d.badge,
        textColor: d.txt, accentColor: d.ac1, accentColor2: d.ac2, bgColor: d.bg,
        bgOpacity: d.op, hasBg: d.op > 0.05, hasStroke: d.stroke, isRtl: d.rtl,
        fontSize: d.rtl ? 44 : 42,
        xPos: d.rtl ? 0.74 : 0.28, yPos: 0.84,
        align: d.rtl ? 'right' : 'left', cornerRadius: d.rad,
        isContinuous: d.motion == 'glitch' || d.motion == 'float',
      ));
    }

    // =========================================================================
    // 2. NEWS TICKER / SCROLLING STRIP (پٹی) (24 Presets — Urdu RTL & English LTR!)
    // =========================================================================
    final tkDefs = <({
      String id, String name, String title, String badge, String txt,
      String ac1, String ac2, String bg, bool rtl, String dir, double spd,
      double h, String pos
    })>[
      (id: 'tk_urdu_breaking', name: 'Urdu Breaking Patti (پٹی)', title: 'اہم ترین خبر: نیا ویڈیو ایڈیٹر اپڈیٹ جاری کر دیا گیا ہے — اب اردو اور انگلش نیوز پٹی ایک کلک پر بنائیں', badge: 'تازہ ترین', txt: '#FFFFFF', ac1: '#DC2626', ac2: '#FACC15', bg: '#0F172A', rtl: true, dir: 'auto', spd: 165, h: 74, pos: 'bottom'),
      (id: 'tk_urdu_geo_red', name: 'Urdu Red Alert Patti', title: 'بریکنگ نیوز: ملک بھر میں موسم خوشگوار — اہم خبروں اور تجزیوں کے لیے چینل سبسکرائب کریں', badge: 'بریکنگ نیوز', txt: '#FEF08A', ac1: '#FACC15', ac2: '#EF4444', bg: '#991B1B', rtl: true, dir: 'auto', spd: 175, h: 78, pos: 'bottom'),
      (id: 'tk_urdu_gold_royal', name: 'Urdu Shahi Gold Strip', title: 'خوش آمدید! ہمارے چینل پر روزانہ نئی معلوماتی ویڈیوز دیکھنے کے لیے بیل آئیکن ضرور دبائیں', badge: 'خاص اعلان', txt: '#FEF9C3', ac1: '#D97706', ac2: '#FACC15', bg: '#1C1917', rtl: true, dir: 'auto', spd: 150, h: 72, pos: 'bottom'),
      (id: 'tk_urdu_islamic', name: 'Urdu Islamic Emerald Strip', title: 'سُبْحَانَ اللّٰہِ وَبِحَمْدِہٖ — دینی معلومات اور تلاوتِ قرآن کے لیے چینل کے ساتھ جڑے رہیں', badge: 'اسلامی پیغام', txt: '#FFFFFF', ac1: '#10B981', ac2: '#FACC15', bg: '#022C22', rtl: true, dir: 'auto', spd: 145, h: 74, pos: 'bottom'),
      (id: 'tk_urdu_sale', name: 'Urdu Mega Sale Patti', title: 'بڑی سیل آفر! تمام پراڈکٹس پر 50 فیصد تک ڈسکاؤنٹ — آج ہی آرڈر کریں اور مفت ڈیلیوری حاصل کریں', badge: 'بڑی سیل', txt: '#09090B', ac1: '#DC2626', ac2: '#F97316', bg: '#FACC15', rtl: true, dir: 'auto', spd: 185, h: 74, pos: 'bottom'),
      (id: 'tk_urdu_top_bar', name: 'Urdu Top Headline Strip', title: 'اہم اطلاع: لائیو نشریات جاری ہیں — کمنٹس میں اپنی رائے کا اظہار ضرور کریں', badge: 'لائیو', txt: '#FFFFFF', ac1: '#EF4444', ac2: '#3B82F6', bg: '#0B132B', rtl: true, dir: 'auto', spd: 160, h: 66, pos: 'top'),
      (id: 'tk_urdu_cricket', name: 'Urdu Sports Live Patti', title: 'کرکٹ لائیو اپڈیٹ: شاندار بیٹنگ کا مظاہرہ جاری — تازہ ترین اسکور جاننے کے لیے جڑے رہیں', badge: 'اسپورٹس', txt: '#FFFFFF', ac1: '#22C55E', ac2: '#16A34A', bg: '#052E16', rtl: true, dir: 'auto', spd: 180, h: 72, pos: 'bottom'),
      (id: 'tk_urdu_navy', name: 'Urdu Broadcast Navy', title: 'خصوصی رپورٹ: جدید ٹیکنالوجی اور مصنوعی ذہانت سے ویڈیو ایڈیٹنگ اب مزید آسان ہو گئی ہے', badge: 'نیوز ڈیسک', txt: '#F8FAFC', ac1: '#2563EB', ac2: '#22D3EE', bg: '#090E1A', rtl: true, dir: 'auto', spd: 160, h: 74, pos: 'bottom'),
      (id: 'tk_en_breaking_red', name: 'Breaking News Red Ticker', title: 'BREAKING NEWS: Live broadcast coverage continues — Subscribe and hit the notification bell for instant updates', badge: 'BREAKING', txt: '#FFFFFF', ac1: '#DC2626', ac2: '#F97316', bg: '#0B1120', rtl: false, dir: 'auto', spd: 170, h: 72, pos: 'bottom'),
      (id: 'tk_en_cnn_bold', name: 'CNN Style Red Bar', title: 'LIVE REPORT: Major developments unfolding right now — Stay tuned for full expert breakdown', badge: 'LIVE HD', txt: '#FFFFFF', ac1: '#09090B', ac2: '#FACC15', bg: '#B91C1C', rtl: false, dir: 'auto', spd: 180, h: 74, pos: 'bottom'),
      (id: 'tk_en_yellow_alert', name: 'Yellow Alert Ticker', title: 'SPECIAL ANNOUNCEMENT: Limited time offer active now — Check the description link below for details', badge: 'ALERT', txt: '#09090B', ac1: '#DC2626', ac2: '#09090B', bg: '#FACC15', rtl: false, dir: 'auto', spd: 175, h: 70, pos: 'bottom'),
      (id: 'tk_en_bbc_dark', name: 'BBC World Dark Strip', title: 'WORLD REPORT: Technology, business, and global markets update — Streaming live 24/7', badge: 'WORLD', txt: '#F8FAFC', ac1: '#E11D48', ac2: '#F43F5E', bg: '#111827', rtl: false, dir: 'auto', spd: 155, h: 68, pos: 'bottom'),
      (id: 'tk_en_finance', name: 'Stock Market Green Bar', title: 'BTC +4.2%  ▲  ETH +3.1%  ▲  NASDAQ +1.8%  ▲  GOLD +0.9%  ▲  S&P 500 +1.4%  ▲  LIVE MARKETS', badge: 'MARKETS', txt: '#DCFCE7', ac1: '#16A34A', ac2: '#22C55E', bg: '#052E16', rtl: false, dir: 'auto', spd: 165, h: 68, pos: 'bottom'),
      (id: 'tk_en_neon_cyber', name: 'Neon Cyber Crawl', title: 'WELCOME TO THE STREAM // FOLLOW FOR DAILY AI & TECH TUTORIALS // NEW VIDEO EVERY WEEK', badge: 'ONLINE', txt: '#ECFEFF', ac1: '#06B6D4', ac2: '#EC4899', bg: '#050814', rtl: false, dir: 'auto', spd: 185, h: 68, pos: 'bottom'),
      (id: 'tk_en_glass_minimal', name: 'Minimal Frosted Crawl', title: 'Subscribe for more tutorials, editing tips, and creative filmmaking workflows', badge: 'INFO', txt: '#FFFFFF', ac1: '#38BDF8', ac2: '#818CF8', bg: '#0F172A', rtl: false, dir: 'auto', spd: 145, h: 64, pos: 'bottom'),
      (id: 'tk_en_sports_bar', name: 'Sports Score Ticker', title: 'MATCH LIVE: Final Over Drama • Watch highlights and post-match analysis right after the game', badge: 'SPORTS', txt: '#FFFFFF', ac1: '#22C55E', ac2: '#06B6D4', bg: '#091B12', rtl: false, dir: 'auto', spd: 185, h: 72, pos: 'bottom'),
      (id: 'tk_en_promo_sale', name: 'Flash Sale Promo Strip', title: 'MEGA SALE 50% OFF TODAY ONLY • FREE SHIPPING WORLDWIDE • SHOP NOW USING LINK IN BIO', badge: 'SALE 50%', txt: '#FFFFFF', ac1: '#FACC15', ac2: '#F97316', bg: '#DC2626', rtl: false, dir: 'auto', spd: 195, h: 72, pos: 'bottom'),
      (id: 'tk_en_top_live', name: 'Top Edge Breaking Strip', title: 'NOW STREAMING LIVE • DROP YOUR QUESTIONS IN THE CHAT BELOW', badge: '● LIVE', txt: '#FFFFFF', ac1: '#EF4444', ac2: '#F97316', bg: '#0F172A', rtl: false, dir: 'auto', spd: 160, h: 62, pos: 'top'),
      (id: 'tk_en_white_clean', name: 'Clean White Broadcast', title: 'FEATURED STORY: Modern studio design & next-generation workflow tools', badge: 'UPDATE', txt: '#0F172A', ac1: '#1D4ED8', ac2: '#06B6D4', bg: '#F8FAFC', rtl: false, dir: 'auto', spd: 155, h: 68, pos: 'bottom'),
      (id: 'tk_en_purple_pod', name: 'Podcast Topic Strip', title: 'NOW DISCUSSING: How creators scale their channels with smart workflows & AI tools', badge: 'PODCAST', txt: '#F3E8FF', ac1: '#9333EA', ac2: '#EC4899', bg: '#1E1B4B', rtl: false, dir: 'auto', spd: 150, h: 68, pos: 'bottom'),
      (id: 'tk_en_weather', name: 'Weather Forecast Strip', title: 'WEATHER ALERT: Clear skies 28°C • Light breeze 12 km/h • Sunny weekend ahead', badge: 'WEATHER', txt: '#FFFFFF', ac1: '#0284C7', ac2: '#38BDF8', bg: '#082F49', rtl: false, dir: 'auto', spd: 150, h: 66, pos: 'bottom'),
      (id: 'tk_en_gaming', name: 'Gaming Stream Crawl', title: 'LIVE TOURNAMENT FINALS • FOLLOW & TURN ON NOTIFICATIONS • GIVEAWAY AT 10K LIKES', badge: 'GAMING', txt: '#FEF08A', ac1: '#A855F7', ac2: '#22D3EE', bg: '#090D16', rtl: false, dir: 'auto', spd: 190, h: 70, pos: 'bottom'),
      (id: 'tk_en_rtl_force', name: 'English Right-to-Left TV', title: 'CLASSIC TV TICKER: Scrolls smoothly from right to left across the bottom edge', badge: 'NEWS', txt: '#FFFFFF', ac1: '#2563EB', ac2: '#06B6D4', bg: '#0F172A', rtl: false, dir: 'rtl', spd: 165, h: 70, pos: 'bottom'),
      (id: 'tk_en_subtle_foot', name: 'Subtle Minimal Footer', title: 'All footage & visuals edited in FFmpeg Studio Pro • Subscribe for more videos', badge: '', txt: '#E2E8F0', ac1: '#64748B', ac2: '#94A3B8', bg: '#090B10', rtl: false, dir: 'auto', spd: 135, h: 56, pos: 'bottom'),
    ];
    for (final d in tkDefs) {
      add(TextMotionPreset(
        id: d.id, name: d.name, category: 'ticker', layout: 'ticker',
        motion: 'ticker_scroll', sampleTitle: d.title, sampleBadge: d.badge,
        textColor: d.txt, accentColor: d.ac1, accentColor2: d.ac2, bgColor: d.bg,
        bgOpacity: 0.94, hasBg: true, hasShadow: true, isRtl: d.rtl,
        fontSize: d.rtl ? 38 : 34,
        xPos: 0.50, yPos: d.pos == 'top' ? 0.05 : 0.94,
        isTicker: true, tickerDirection: d.dir, tickerSpeed: d.spd,
        tickerHeight: d.h, tickerPosition: d.pos, isContinuous: true,
      ));
    }

    // =========================================================================
    // 3. NAME CARDS & SPEAKER TAGS (24 Presets)
    // =========================================================================
    final nmDefs = <({
      String id, String name, String layout, String motion, String title,
      String sub, String badge, String txt, String ac1, String ac2, String bg, bool rtl
    })>[
      (id: 'nm_host_slide', name: 'Host Name Slide', layout: 'name_tag', motion: 'slide_left', title: 'ZAINAB MALIK', sub: 'Show Host & Producer', badge: 'HOST', txt: '#FFFFFF', ac1: '#06B6D4', ac2: '#3B82F6', bg: '#0B1120', rtl: false),
      (id: 'nm_guest_bio', name: 'Guest Bio Card', layout: 'name_tag', motion: 'wipe_left', title: 'DR. OMAR FAROOQ', sub: 'AI Research Scientist', badge: 'GUEST', txt: '#FFFFFF', ac1: '#8B5CF6', ac2: '#EC4899', bg: '#111827', rtl: false),
      (id: 'nm_urdu_naam', name: 'Urdu Naam Tag (تعارف)', layout: 'name_tag', motion: 'slide_right', title: 'طارق محمود', sub: 'تجزیہ کار و کالم نگار', badge: 'تعارف', txt: '#FFFFFF', ac1: '#FACC15', ac2: '#D97706', bg: '#0F172A', rtl: true),
      (id: 'nm_urdu_scholar', name: 'Urdu Scholar Nameplate', layout: 'name_tag', motion: 'mask_up', title: 'مولانا عبدالرحمٰن', sub: 'اسلامی اسکالر و مقرر', badge: 'مقرر', txt: '#FEF9C3', ac1: '#10B981', ac2: '#FACC15', bg: '#022C22', rtl: true),
      (id: 'nm_ceo_minimal', name: 'CEO Minimal Line', layout: 'lower_third_line', motion: 'curtain_open', title: 'DANIEL BROOKS', sub: 'Founder & CEO', badge: '', txt: '#FFFFFF', ac1: '#FACC15', ac2: '#F59E0B', bg: '#09090B', rtl: false),
      (id: 'nm_speaker_spot', name: 'Keynote Speaker Spotlight', layout: 'name_tag', motion: 'pop', title: 'ELENA ROSTOVA', sub: 'Keynote Speaker • 2026', badge: 'KEYNOTE', txt: '#FFFFFF', ac1: '#F43F5E', ac2: '#FB923C', bg: '#18181B', rtl: false),
      (id: 'nm_doctor_med', name: 'Doctor / Expert Tag', layout: 'name_tag', motion: 'slide_up', title: 'DR. HINA QURESHI', sub: 'Consultant Cardiologist', badge: 'EXPERT', txt: '#FFFFFF', ac1: '#14B8A6', ac2: '#06B6D4', bg: '#042F2E', rtl: false),
      (id: 'nm_director', name: 'Film Director Credit', layout: 'cinema', motion: 'spread', title: 'DIRECTED BY HAMZA', sub: 'A Studio Original Film', badge: '', txt: '#F8FAFC', ac1: '#E2E8F0', ac2: '#94A3B8', bg: '#000000', rtl: false),
      (id: 'nm_creator_handle', name: 'Creator @Handle Card', layout: 'name_tag', motion: 'elastic', title: '@STUDIO_CREATOR', sub: '1.2M Subscribers', badge: 'CREATOR', txt: '#FFFFFF', ac1: '#EF4444', ac2: '#F97316', bg: '#111827', rtl: false),
      (id: 'nm_vip_gold', name: 'VIP Gold Nameplate', layout: 'framed', motion: 'zoom_in', title: 'SHAHZAD KHAN', sub: 'Executive Producer', badge: 'VIP', txt: '#FEF08A', ac1: '#FACC15', ac2: '#B45309', bg: '#0C0A09', rtl: false),
      (id: 'nm_anchor', name: 'News Anchor Desk Tag', layout: 'lower_third_split', motion: 'whip_left', title: 'BILAL RAZA', sub: 'Senior News Anchor', badge: 'ANCHOR', txt: '#FFFFFF', ac1: '#DC2626', ac2: '#2563EB', bg: '#0B132B', rtl: false),
      (id: 'nm_gamertag', name: 'Neon Gamertag Card', layout: 'neon_box', motion: 'glitch', title: 'VORTEX_99', sub: 'Team Captain • Pro League', badge: 'PLAYER', txt: '#ECFEFF', ac1: '#22D3EE', ac2: '#A855F7', bg: '#050814', rtl: false),
      (id: 'nm_author_serif', name: 'Author Classic Card', layout: 'lower_third_line', motion: 'blur_focus', title: 'CLARA VANCE', sub: 'Bestselling Author', badge: '', txt: '#FEF3C7', ac1: '#D97706', ac2: '#FEF08A', bg: '#1C1917', rtl: false),
      (id: 'nm_coach_bold', name: 'Coach Power Tag', layout: 'name_tag', motion: 'skew_slide', title: 'COACH IMRAN', sub: 'Performance Trainer', badge: 'COACH', txt: '#FFFFFF', ac1: '#22C55E', ac2: '#84CC16', bg: '#052E16', rtl: false),
      (id: 'nm_cohost', name: 'Podcast Co-Host Pill', layout: 'lower_third_glass', motion: 'slide_right', title: 'USMAN TARIQ', sub: 'Co-Host • Tech Talk', badge: 'CO-HOST', txt: '#FFFFFF', ac1: '#EC4899', ac2: '#8B5CF6', bg: '#1E1B4B', rtl: false),
      (id: 'nm_photographer', name: 'Photographer Lens Tag', layout: 'name_tag', motion: 'mask_down', title: 'SAAD PHOTOGRAPHY', sub: 'Visual Storyteller', badge: 'CINEMA', txt: '#FFFFFF', ac1: '#F59E0B', ac2: '#EF4444', bg: '#18181B', rtl: false),
      (id: 'nm_white_clean', name: 'Clean White Name Card', layout: 'name_tag', motion: 'slide_up', title: 'SANA MIRZA', sub: 'Creative Strategist', badge: 'LEAD', txt: '#0F172A', ac1: '#2563EB', ac2: '#06B6D4', bg: '#FFFFFF', rtl: false),
      (id: 'nm_flip_card', name: '3D Flip Name Card', layout: 'name_tag', motion: 'flip_x', title: 'ADNAN SIDDIQUI', sub: 'Lead Software Engineer', badge: 'DEV', txt: '#FFFFFF', ac1: '#38BDF8', ac2: '#6366F1', bg: '#0F172A', rtl: false),
      (id: 'nm_type_bio', name: 'Typewriter Bio Tag', layout: 'name_tag', motion: 'typewriter', title: 'AGENT_07 // ANALYST', sub: 'Field Specialist', badge: 'ID', txt: '#86EFAC', ac1: '#22C55E', ac2: '#06B6D4', bg: '#050C0A', rtl: false),
      (id: 'nm_urdu_anchor', name: 'Urdu Anchor Plate', layout: 'name_tag', motion: 'whip_right', title: 'عائشہ صدیقہ', sub: 'نیوز اینکر • لائیو اسٹوڈیو', badge: 'اینکر', txt: '#FFFFFF', ac1: '#EF4444', ac2: '#FACC15', bg: '#111827', rtl: true),
      (id: 'nm_split_flag', name: 'Split Ribbon Name', layout: 'lower_third_split', motion: 'wipe_right', title: 'FARHAN AHMED', sub: 'Brand Consultant', badge: 'PRO', txt: '#FFFFFF', ac1: '#0EA5E9', ac2: '#10B981', bg: '#0B1120', rtl: false),
      (id: 'nm_swing_tag', name: 'Swing Tilt Name Tag', layout: 'name_tag', motion: 'tilt_swing', title: 'MAYA LIN', sub: 'Motion Designer', badge: 'ARTIST', txt: '#FFFFFF', ac1: '#F472B6', ac2: '#FACC15', bg: '#1F1221', rtl: false),
      (id: 'nm_center_credit', name: 'Center Spotlight Credit', layout: 'intro', motion: 'zoom_out', title: 'FEATURING ALI KHAN', sub: 'Special Appearance', badge: 'STARRING', txt: '#FFFFFF', ac1: '#FACC15', ac2: '#F97316', bg: '#090B10', rtl: false),
      (id: 'nm_underline_sweep', name: 'Underline Sweep Name', layout: 'lower_third_line', motion: 'marker_swipe', title: 'NOAH ANDERSON', sub: 'Documentary Filmmaker', badge: '', txt: '#FFFFFF', ac1: '#22D3EE', ac2: '#8B5CF6', bg: '#090B10', rtl: false),
    ];
    for (final d in nmDefs) {
      add(TextMotionPreset(
        id: d.id, name: d.name, category: 'name_tag', layout: d.layout,
        motion: d.motion, sampleTitle: d.title, sampleSubtitle: d.sub, sampleBadge: d.badge,
        textColor: d.txt, accentColor: d.ac1, accentColor2: d.ac2, bgColor: d.bg,
        bgOpacity: d.layout == 'cinema' ? 0.0 : 0.90,
        hasBg: d.layout != 'cinema', isRtl: d.rtl,
        fontSize: d.rtl ? 46 : 44,
        xPos: d.layout == 'cinema' || d.layout == 'intro' ? 0.50 : (d.rtl ? 0.74 : 0.28),
        yPos: d.layout == 'cinema' || d.layout == 'intro' ? 0.50 : 0.80,
        align: d.layout == 'cinema' || d.layout == 'intro' ? 'center' : (d.rtl ? 'right' : 'left'),
        cornerRadius: 10,
        isContinuous: d.motion == 'glitch',
      ));
    }

    // =========================================================================
    // 4. CHAPTER REVEALS & SECTION DIVIDERS (28 Presets)
    // =========================================================================
    final chDefs = <({
      String id, String name, String layout, String motion, String title,
      String sub, String badge, String txt, String ac1, String ac2, String bg, bool rtl
    })>[
      (id: 'ch_line_expand', name: 'Chapter 01 Line Expand', layout: 'chapter', motion: 'curtain_open', title: 'THE BEGINNING', sub: 'How Everything Started', badge: 'CHAPTER 01', txt: '#FFFFFF', ac1: '#06B6D4', ac2: '#3B82F6', bg: '#090E1A', rtl: false),
      (id: 'ch_big_num_01', name: 'Big Number Backdrop', layout: 'chapter_big_num', motion: 'zoom_out', title: 'CORE STRATEGY', sub: 'Mastering The Fundamentals', badge: '01', txt: '#FFFFFF', ac1: '#FACC15', ac2: '#F97316', bg: '#090B10', rtl: false),
      (id: 'ch_urdu_baab', name: 'Urdu Chapter (باب اول)', layout: 'chapter', motion: 'mask_up', title: 'کامیابی کا پہلا اصول', sub: 'مکمل تفصیل اور عملی مثالیں', badge: 'باب 01', txt: '#FEF9C3', ac1: '#FACC15', ac2: '#D97706', bg: '#0B1324', rtl: true),
      (id: 'ch_urdu_part', name: 'Urdu Hissa Reveal (حصہ)', layout: 'chapter_big_num', motion: 'slide_right', title: 'اہم نکات کا خلاصہ', sub: 'دوسرا مرحلہ شروع', badge: '02', txt: '#FFFFFF', ac1: '#10B981', ac2: '#22D3EE', bg: '#022C22', rtl: true),
      (id: 'ch_cinema_wipe', name: 'Cinematic Wipe Chapter', layout: 'chapter', motion: 'wipe_left', title: 'ACT II: THE TURNING POINT', sub: 'Deep Dive Investigation', badge: 'PART TWO', txt: '#F8FAFC', ac1: '#E2E8F0', ac2: '#94A3B8', bg: '#09090B', rtl: false),
      (id: 'ch_framed_box', name: 'Framed Studio Chapter', layout: 'framed', motion: 'zoom_in', title: 'SETUP & GEAR', sub: 'Camera, Mic & Lighting', badge: 'SECTION 02', txt: '#FFFFFF', ac1: '#38BDF8', ac2: '#818CF8', bg: '#0F172A', rtl: false),
      (id: 'ch_neon_grid', name: 'Neon Cyber Chapter', layout: 'neon_box', motion: 'glitch', title: 'SYSTEM UPGRADE', sub: 'Next-Gen Workflow', badge: 'LEVEL 03', txt: '#ECFEFF', ac1: '#22D3EE', ac2: '#EC4899', bg: '#050814', rtl: false),
      (id: 'ch_gold_foil', name: 'Gold Prestige Chapter', layout: 'chapter', motion: 'spread', title: 'THE SECRET FORMULA', sub: 'Exclusive Breakdown', badge: 'CHAPTER III', txt: '#FEF08A', ac1: '#FACC15', ac2: '#B45309', bg: '#0C0A09', rtl: false),
      (id: 'ch_stamp_impact', name: 'Stamp Impact Part', layout: 'badge', motion: 'drop_slam', title: 'MISTAKE #1', sub: 'Stop Doing This Today', badge: 'PART 01', txt: '#FFFFFF', ac1: '#EF4444', ac2: '#F97316', bg: '#18181B', rtl: false),
      (id: 'ch_docu_date', name: 'Documentary Timeline', layout: 'chapter', motion: 'typewriter', title: 'YEAR 2026', sub: 'A New Era Begins', badge: 'ARCHIVE', txt: '#F8FAFC', ac1: '#94A3B8', ac2: '#E2E8F0', bg: '#090B10', rtl: false),
      (id: 'ch_mask_rise', name: 'Masked Rise Chapter', layout: 'chapter', motion: 'mask_up', title: 'DESIGN PRINCIPLES', sub: 'Clean Typography & Color', badge: '03', txt: '#FFFFFF', ac1: '#A855F7', ac2: '#EC4899', bg: '#130D24', rtl: false),
      (id: 'ch_mask_drop', name: 'Masked Drop Chapter', layout: 'chapter', motion: 'mask_down', title: 'FINAL RESULTS', sub: 'Before & After Comparison', badge: '04', txt: '#FFFFFF', ac1: '#22C55E', ac2: '#06B6D4', bg: '#051A14', rtl: false),
      (id: 'ch_blur_focus', name: 'Blur Focus Chapter', layout: 'cinema', motion: 'blur_focus', title: 'EPILOGUE', sub: 'Looking Ahead', badge: 'FINAL CHAPTER', txt: '#FFFFFF', ac1: '#60A5FA', ac2: '#C084FC', bg: '#090B10', rtl: false),
      (id: 'ch_whip_left', name: 'Whip Pan Chapter', layout: 'chapter_big_num', motion: 'whip_left', title: 'SPEED HACKS', sub: 'Edit 3x Faster', badge: '05', txt: '#FFFFFF', ac1: '#F97316', ac2: '#FACC15', bg: '#18181B', rtl: false),
      (id: 'ch_flip_3d', name: '3D Flip Section Card', layout: 'framed', motion: 'flip_y', title: 'AUDIO MASTERY', sub: 'Crisp Voice & SFX Mix', badge: 'MODULE 04', txt: '#FFFFFF', ac1: '#14B8A6', ac2: '#3B82F6', bg: '#0B1722', rtl: false),
      (id: 'ch_editorial', name: 'Magazine Editorial Part', layout: 'chapter', motion: 'slide_up', title: 'VISUAL STORYTELLING', sub: 'Framing & Composition', badge: 'ISSUE 01', txt: '#FEF3C7', ac1: '#F59E0B', ac2: '#EA580C', bg: '#1C1917', rtl: false),
      (id: 'ch_pill_grad', name: 'Gradient Pill Chapter', layout: 'callout', motion: 'elastic', title: 'STEP 01: PLANNING', sub: 'Script & Hook Structure', badge: 'STEP 1/5', txt: '#FFFFFF', ac1: '#06B6D4', ac2: '#8B5CF6', bg: '#0F172A', rtl: false),
      (id: 'ch_skew_action', name: 'Action Slash Chapter', layout: 'chapter_big_num', motion: 'skew_slide', title: 'BOSS CHALLENGE', sub: 'High Intensity Mode', badge: '06', txt: '#FEF08A', ac1: '#E11D48', ac2: '#F97316', bg: '#09090B', rtl: false),
      (id: 'ch_decode_tech', name: 'Matrix Decode Chapter', layout: 'chapter', motion: 'decode', title: 'NEURAL ENGINE', sub: 'Automated Pipeline', badge: 'SYS.02', txt: '#86EFAC', ac1: '#22C55E', ac2: '#06B6D4', bg: '#03120B', rtl: false),
      (id: 'ch_marker_hi', name: 'Highlighter Swipe Part', layout: 'chapter', motion: 'marker_swipe', title: 'KEY LESSON', sub: 'Don\'t Skip This Part', badge: 'HIGHLIGHT', txt: '#FFFFFF', ac1: '#FACC15', ac2: '#F59E0B', bg: '#0F172A', rtl: false),
      (id: 'ch_slate_film', name: 'Film Slate Clapper', layout: 'framed', motion: 'shake', title: 'SCENE 04 • TAKE 1', sub: 'Director\'s Cut', badge: 'ROLLING', txt: '#FFFFFF', ac1: '#FFFFFF', ac2: '#EF4444', bg: '#09090B', rtl: false),
      (id: 'ch_split_dual', name: 'Dual-Tone Split Part', layout: 'lower_third_split', motion: 'slide_left', title: 'PHASE TWO', sub: 'Execution & Launch', badge: '02', txt: '#FFFFFF', ac1: '#2563EB', ac2: '#06B6D4', bg: '#0B1120', rtl: false),
      (id: 'ch_minimal_num', name: 'Clean Minimal Index', layout: 'chapter_big_num', motion: 'pop', title: 'CONCLUSION', sub: 'Actionable Next Steps', badge: '07', txt: '#FFFFFF', ac1: '#94A3B8', ac2: '#E2E8F0', bg: '#090B10', rtl: false),
      (id: 'ch_urdu_islamic', name: 'Urdu Islamic Chapter', layout: 'chapter', motion: 'blur_focus', title: 'سبق آموز واقعہ', sub: 'قرآن و سنت کی روشنی میں', badge: 'حصہ اول', txt: '#FEF9C3', ac1: '#10B981', ac2: '#FACC15', bg: '#022C22', rtl: true),
      (id: 'ch_coral_modern', name: 'Modern Coral Divider', layout: 'chapter', motion: 'rubber_band', title: 'CREATIVE BREAKDOWN', sub: 'Behind The Edit', badge: 'PART 03', txt: '#FFFFFF', ac1: '#FB7185', ac2: '#F472B6', bg: '#1F1221', rtl: false),
      (id: 'ch_word_stagger', name: 'Word Stagger Chapter', layout: 'chapter', motion: 'word_reveal', title: 'THE BIG REVEAL', sub: 'Everything Changes Here', badge: 'CHAPTER 05', txt: '#FFFFFF', ac1: '#22D3EE', ac2: '#10B981', bg: '#0B1120', rtl: false),
      (id: 'ch_tilt_card', name: 'Tilt Swing Chapter', layout: 'framed', motion: 'tilt_swing', title: 'BONUS TIP', sub: 'Hidden Pro Trick', badge: 'EXTRA', txt: '#FEF08A', ac1: '#FACC15', ac2: '#EC4899', bg: '#181024', rtl: false),
      (id: 'ch_spin_badge', name: 'Dynamic Spin Reveal', layout: 'chapter_big_num', motion: 'spin_in', title: 'TOP 3 SECRETS', sub: 'Ranked Best to First', badge: '#3', txt: '#FFFFFF', ac1: '#06B6D4', ac2: '#A855F7', bg: '#0F172A', rtl: false),
    ];
    for (final d in chDefs) {
      add(TextMotionPreset(
        id: d.id, name: d.name, category: 'chapter', layout: d.layout,
        motion: d.motion, sampleTitle: d.title, sampleSubtitle: d.sub, sampleBadge: d.badge,
        textColor: d.txt, accentColor: d.ac1, accentColor2: d.ac2, bgColor: d.bg,
        bgOpacity: d.layout == 'cinema' ? 0.0 : 0.88,
        hasBg: d.layout != 'cinema', isRtl: d.rtl,
        fontSize: d.rtl ? 56 : 54, xPos: 0.50, yPos: 0.50,
        cornerRadius: 14, letterSpacing: d.rtl ? 0.0 : 2.0,
        isContinuous: d.motion == 'glitch',
      ));
    }

    // =========================================================================
    // 5. INTRO / START SCREENS (28 Presets)
    // =========================================================================
    final inDefs = <({
      String id, String name, String layout, String motion, String title,
      String sub, String badge, String txt, String ac1, String ac2, String bg, bool rtl
    })>[
      (id: 'in_blockbuster', name: 'Blockbuster Epic Intro', layout: 'cinema', motion: 'spread', title: 'THE UNTOLD STORY', sub: 'A Cinematic Documentary', badge: 'PRESENTS', txt: '#FEF3C7', ac1: '#F59E0B', ac2: '#D97706', bg: '#090B10', rtl: false),
      (id: 'in_zoom_slam', name: 'Impact Zoom Slam', layout: 'intro', motion: 'zoom_out', title: 'LEVEL UP YOUR EDITS', sub: 'Complete 2026 Guide', badge: 'NEW VIDEO', txt: '#FFFFFF', ac1: '#EF4444', ac2: '#F97316', bg: '#09090B', rtl: false),
      (id: 'in_urdu_shahi', name: 'Urdu Shahi Intro (خوش آمدید)', layout: 'intro', motion: 'blur_focus', title: 'خوش آمدید • خاص پیشکش', sub: 'ایک منفرد اور معلوماتی سفر', badge: 'پیشکش', txt: '#FEF08A', ac1: '#FACC15', ac2: '#D97706', bg: '#0B1324', rtl: true),
      (id: 'in_urdu_islamic', name: 'Urdu Noor / Bismillah Intro', layout: 'framed', motion: 'curtain_open', title: 'بِسْمِ اللّٰہِ الرَّحْمٰنِ الرَّحِیْمِ', sub: 'خوبصورت اسلامی ویڈیو', badge: 'آغاز', txt: '#FEF9C3', ac1: '#10B981', ac2: '#FACC15', bg: '#022C22', rtl: true),
      (id: 'in_neon_boot', name: 'Neon Cyber Boot-Up', layout: 'neon_box', motion: 'glitch', title: 'FUTURE TECH 2026', sub: 'AI • Robotics • Innovation', badge: 'LOADING', txt: '#ECFEFF', ac1: '#22D3EE', ac2: '#EC4899', bg: '#050814', rtl: false),
      (id: 'in_minimal_apple', name: 'Minimal Studio Opener', layout: 'cinema', motion: 'blur_focus', title: 'SIMPLICITY.', sub: 'Designed for Creators', badge: '', txt: '#FFFFFF', ac1: '#E2E8F0', ac2: '#94A3B8', bg: '#000000', rtl: false),
      (id: 'in_curtain_split', name: 'Split Horizon Reveal', layout: 'intro', motion: 'curtain_open', title: 'BEYOND LIMITS', sub: 'Official Channel Trailer', badge: '4K ULTRA HD', txt: '#FFFFFF', ac1: '#06B6D4', ac2: '#8B5CF6', bg: '#090E1A', rtl: false),
      (id: 'in_gold_luxury', name: 'Royal Gold Foil Opener', layout: 'framed', motion: 'shimmer', title: 'LUXURY EDITION', sub: 'Crafted To Perfection', badge: 'EST. 2026', txt: '#FEF08A', ac1: '#FACC15', ac2: '#B45309', bg: '#0C0A09', rtl: false),
      (id: 'in_vlog_bounce', name: 'Vlog Energy Bounce', layout: 'intro', motion: 'elastic', title: 'WELCOME BACK!', sub: 'Today\'s Adventure Starts Now', badge: 'VLOG #48', txt: '#FFFFFF', ac1: '#F97316', ac2: '#FACC15', bg: '#18181B', rtl: false),
      (id: 'in_podcast_start', name: 'Podcast Welcome Card', layout: 'framed', motion: 'pop', title: 'THE CREATOR PODCAST', sub: 'Real Stories • Unfiltered', badge: 'EPISODE 12', txt: '#FFFFFF', ac1: '#A855F7', ac2: '#EC4899', bg: '#1E1B4B', rtl: false),
      (id: 'in_docu_hero', name: 'Documentary Hero Title', layout: 'cinema', motion: 'mask_up', title: 'PLANET EARTH', sub: 'Secrets of The Wild', badge: 'ORIGINAL', txt: '#F8FAFC', ac1: '#22C55E', ac2: '#14B8A6', bg: '#051A14', rtl: false),
      (id: 'in_3d_flip', name: '3D Perspective Opener', layout: 'intro', motion: 'flip_x', title: 'MASTERCLASS', sub: 'Zero to Pro Workflow', badge: 'START', txt: '#FFFFFF', ac1: '#38BDF8', ac2: '#2563EB', bg: '#0B132B', rtl: false),
      (id: 'in_fire_slam', name: 'Fire Inferno Slam', layout: 'intro', motion: 'drop_slam', title: 'GAME CHANGER', sub: 'Unstoppable Momentum', badge: 'HOT', txt: '#FEF08A', ac1: '#EF4444', ac2: '#FACC15', bg: '#1A0808', rtl: false),
      (id: 'in_gaming_arena', name: 'Esports Arena Intro', layout: 'neon_box', motion: 'skew_slide', title: 'GRAND FINALS', sub: 'Live Championship Stream', badge: 'ARENA', txt: '#FFFFFF', ac1: '#EC4899', ac2: '#22D3EE', bg: '#090D16', rtl: false),
      (id: 'in_retro_80s', name: 'Retro 80s Synthwave', layout: 'neon_box', motion: 'neon_pulse', title: 'NIGHT DRIVE', sub: 'Synthwave Sessions', badge: '1986', txt: '#FDE047', ac1: '#EC4899', ac2: '#06B6D4', bg: '#1A0B2E', rtl: false),
      (id: 'in_news_bulletin', name: 'News Bulletin Opener', layout: 'intro', motion: 'whip_left', title: 'EVENING HEADLINES', sub: 'Top Stories Tonight', badge: 'LIVE STUDIO', txt: '#FFFFFF', ac1: '#DC2626', ac2: '#2563EB', bg: '#0B132B', rtl: false),
      (id: 'in_terminal_boot', name: 'Tech Terminal Boot', layout: 'framed', motion: 'typewriter', title: '> INITIALIZING...', sub: 'AI Video Studio Ready', badge: 'BOOT', txt: '#86EFAC', ac1: '#22C55E', ac2: '#06B6D4', bg: '#03120B', rtl: false),
      (id: 'in_magazine', name: 'Magazine Cover Start', layout: 'framed', motion: 'mask_down', title: 'FASHION WEEK', sub: 'Autumn / Winter Showcase', badge: 'EDITION', txt: '#FFFFFF', ac1: '#F472B6', ac2: '#FACC15', bg: '#18181B', rtl: false),
      (id: 'in_rubber_fun', name: 'Fun Elastic Pop Intro', layout: 'callout', motion: 'rubber_band', title: 'LET\'S GO!', sub: 'You Won\'t Believe #3', badge: 'WATCH NOW', txt: '#09090B', ac1: '#09090B', ac2: '#EF4444', bg: '#FACC15', rtl: false),
      (id: 'in_urdu_docu', name: 'Urdu Documentary Start', layout: 'cinema', motion: 'spread', title: 'تاریخ کا سنہرا باب', sub: 'ایک خصوصی دستاویزی فلم', badge: 'دستاویزی', txt: '#FEF3C7', ac1: '#F59E0B', ac2: '#EF4444', bg: '#090B10', rtl: true),
      (id: 'in_urdu_vlog', name: 'Urdu Vlog Energy Intro', layout: 'intro', motion: 'pop', title: 'السلام علیکم دوستو!', sub: 'آج کا سفر بہت خاص ہونے والا ہے', badge: 'نیا ولاگ', txt: '#FFFFFF', ac1: '#06B6D4', ac2: '#22C55E', bg: '#0F172A', rtl: true),
      (id: 'in_white_clean', name: 'Clean White Keynote', layout: 'intro', motion: 'zoom_in', title: 'PRODUCT LAUNCH', sub: 'Introducing Version 2.0', badge: 'KEYNOTE', txt: '#0F172A', ac1: '#2563EB', ac2: '#06B6D4', bg: '#FFFFFF', rtl: false),
      (id: 'in_travel_sun', name: 'Travel Wanderlust Start', layout: 'cinema', motion: 'float', title: 'NORTHERN VALLEYS', sub: 'Hunza • Skardu • Fairy Meadows', badge: 'TRAVEL FILM', txt: '#FFFFFF', ac1: '#38BDF8', ac2: '#22C55E', bg: '#082F49', rtl: false),
      (id: 'in_decode_sci', name: 'Sci-Fi Decode Opener', layout: 'intro', motion: 'decode', title: 'DEEP HORIZON', sub: 'Mission Briefing 2026', badge: 'CLASSIFIED', txt: '#67E8F9', ac1: '#06B6D4', ac2: '#6366F1', bg: '#050A18', rtl: false),
      (id: 'in_word_impact', name: 'Word Impact Opener', layout: 'intro', motion: 'word_reveal', title: 'STOP SCROLLING RIGHT NOW', sub: 'This Changes Everything', badge: 'HOOK', txt: '#FEF08A', ac1: '#EF4444', ac2: '#FACC15', bg: '#09090B', rtl: false),
      (id: 'in_shake_action', name: 'Action Trailer Punch', layout: 'intro', motion: 'shake', title: 'NO TURNING BACK', sub: 'Coming This Summer', badge: 'TRAILER', txt: '#FFFFFF', ac1: '#EF4444', ac2: '#F97316', bg: '#09090B', rtl: false),
      (id: 'in_marker_course', name: 'Tutorial Course Start', layout: 'intro', motion: 'marker_swipe', title: 'COMPLETE TUTORIAL', sub: 'Step-by-Step Walkthrough', badge: 'FREE COURSE', txt: '#FFFFFF', ac1: '#22C55E', ac2: '#06B6D4', bg: '#0F172A', rtl: false),
      (id: 'in_royal_serif', name: 'Wedding / Royal Title', layout: 'framed', motion: 'blur_focus', title: 'A TIMELESS CELEBRATION', sub: 'Highlights Film', badge: 'MEMORIES', txt: '#FEF3C7', ac1: '#FBBF24', ac2: '#F472B6', bg: '#1C1318', rtl: false),
    ];
    for (final d in inDefs) {
      add(TextMotionPreset(
        id: d.id, name: d.name, category: 'intro', layout: d.layout,
        motion: d.motion, sampleTitle: d.title, sampleSubtitle: d.sub, sampleBadge: d.badge,
        textColor: d.txt, accentColor: d.ac1, accentColor2: d.ac2, bgColor: d.bg,
        bgOpacity: d.layout == 'cinema' ? 0.0 : 0.88,
        hasBg: d.layout != 'cinema', isRtl: d.rtl,
        fontSize: d.rtl ? 62 : 64, xPos: 0.50, yPos: 0.50,
        cornerRadius: 16, letterSpacing: d.rtl ? 0.0 : 3.0,
        isContinuous: d.motion == 'glitch' || d.motion == 'neon_pulse' || d.motion == 'shimmer' || d.motion == 'float',
      ));
    }

    // =========================================================================
    // 6. END SCREENS & OUTROS (24 Presets)
    // =========================================================================
    final outDefs = <({
      String id, String name, String layout, String motion, String title,
      String sub, String badge, String txt, String ac1, String ac2, String bg, bool rtl
    })>[
      (id: 'out_thanks_glow', name: 'Thanks For Watching Glow', layout: 'outro', motion: 'blur_focus', title: 'THANKS FOR WATCHING!', sub: 'Like • Comment • Subscribe', badge: 'SEE YOU SOON', txt: '#FFFFFF', ac1: '#06B6D4', ac2: '#8B5CF6', bg: '#090E1A', rtl: false),
      (id: 'out_sub_bell', name: 'Subscribe & Bell Outro', layout: 'outro', motion: 'pop', title: 'DON\'T FORGET TO SUBSCRIBE', sub: 'Hit the Bell Icon for New Videos 🔔', badge: 'SUBSCRIBE', txt: '#FFFFFF', ac1: '#FF0000', ac2: '#F97316', bg: '#111827', rtl: false),
      (id: 'out_urdu_shukriya', name: 'Urdu Shukriya Outro (شکریہ)', layout: 'outro', motion: 'mask_up', title: 'ویڈیو دیکھنے کا بہت شکریہ!', sub: 'چینل کو سبسکرائب اور ویڈیو کو شیئر کریں', badge: 'اللہ حافظ', txt: '#FEF08A', ac1: '#22C55E', ac2: '#FACC15', bg: '#022C22', rtl: true),
      (id: 'out_urdu_dua', name: 'Urdu Islamic Dua Outro', layout: 'framed', motion: 'blur_focus', title: 'جَزَاکُمُ اللّٰہُ خَیْرًا', sub: 'دعاؤں میں یاد رکھیں • صدقہ جاریہ سمجھ کر شیئر کریں', badge: 'دعا', txt: '#FEF9C3', ac1: '#10B981', ac2: '#FACC15', bg: '#052E16', rtl: true),
      (id: 'out_next_vid', name: 'Watch Next End Card', layout: 'outro', motion: 'slide_up', title: 'WATCH THIS NEXT ➔', sub: 'Recommended For You', badge: 'UP NEXT', txt: '#FFFFFF', ac1: '#38BDF8', ac2: '#6366F1', bg: '#0F172A', rtl: false),
      (id: 'out_social_stack', name: 'Follow Socials Outro', layout: 'framed', motion: 'elastic', title: 'CONNECT WITH US', sub: 'YouTube • Instagram • TikTok • Facebook', badge: 'FOLLOW', txt: '#FFFFFF', ac1: '#EC4899', ac2: '#F97316', bg: '#1F1221', rtl: false),
      (id: 'out_credits_roll', name: 'Cinematic Credits End', layout: 'cinema', motion: 'slide_up', title: 'DIRECTED & EDITED BY YOU', sub: 'Produced with FFmpeg Studio Pro', badge: 'THE END', txt: '#F8FAFC', ac1: '#E2E8F0', ac2: '#94A3B8', bg: '#000000', rtl: false),
      (id: 'out_gold_signoff', name: 'Gold Luxury Sign-Off', layout: 'framed', motion: 'shimmer', title: 'UNTIL NEXT TIME', sub: 'Thank You For Being Part Of Our Journey', badge: 'VIP', txt: '#FEF08A', ac1: '#FACC15', ac2: '#B45309', bg: '#0C0A09', rtl: false),
      (id: 'out_neon_bye', name: 'Neon Cyber Goodbye', layout: 'neon_box', motion: 'neon_pulse', title: 'STREAM ENDING SOON', sub: 'Follow For Next Live Session', badge: 'GG', txt: '#ECFEFF', ac1: '#22D3EE', ac2: '#EC4899', bg: '#050814', rtl: false),
      (id: 'out_podcast_end', name: 'Podcast Follow Outro', layout: 'outro', motion: 'zoom_in', title: 'NEW EPISODES WEEKLY', sub: 'Listen on YouTube, Spotify & Apple', badge: 'PODCAST', txt: '#F3E8FF', ac1: '#A855F7', ac2: '#06B6D4', bg: '#1E1B4B', rtl: false),
      (id: 'out_cta_community', name: 'Join Community CTA', layout: 'callout', motion: 'heartbeat', title: 'JOIN OUR COMMUNITY', sub: 'Link In Description Below', badge: 'FREE', txt: '#FFFFFF', ac1: '#22C55E', ac2: '#06B6D4', bg: '#0B1722', rtl: false),
      (id: 'out_minimal_fade', name: 'Minimal Clean Sign-Off', layout: 'cinema', motion: 'spread', title: 'THANK YOU', sub: 'www.yourchannel.com', badge: '', txt: '#FFFFFF', ac1: '#FFFFFF', ac2: '#94A3B8', bg: '#090B10', rtl: false),
      (id: 'out_curtain_close', name: 'Split Curtain Outro', layout: 'outro', motion: 'curtain_open', title: 'STAY CURIOUS', sub: 'See You In The Next Episode', badge: 'FIN', txt: '#FFFFFF', ac1: '#F59E0B', ac2: '#EF4444', bg: '#18181B', rtl: false),
      (id: 'out_youtube_red', name: 'Bold YouTube CTA End', layout: 'outro', motion: 'rubber_band', title: 'SMASH THAT LIKE BUTTON!', sub: 'Comment Your Favorite Part Below', badge: 'YOUTUBE', txt: '#FFFFFF', ac1: '#DC2626', ac2: '#FACC15', bg: '#09090B', rtl: false),
      (id: 'out_vhs_signoff', name: 'Retro VHS Sign-Off', layout: 'framed', motion: 'glitch', title: 'END OF TAPE', sub: 'REWIND & WATCH AGAIN', badge: 'STOP ■', txt: '#FEF08A', ac1: '#F97316', ac2: '#EC4899', bg: '#171024', rtl: false),
      (id: 'out_docu_end', name: 'Documentary End Card', layout: 'cinema', motion: 'blur_focus', title: 'A STORY WORTH SHARING', sub: 'Subscribe For More Documentaries', badge: 'ARCHIVE', txt: '#E2E8F0', ac1: '#64748B', ac2: '#94A3B8', bg: '#090B10', rtl: false),
      (id: 'out_white_brand', name: 'Clean White Brand Outro', layout: 'outro', motion: 'zoom_in', title: 'YOUR BRAND STUDIO', sub: 'Follow @YourHandle Everywhere', badge: 'OFFICIAL', txt: '#0F172A', ac1: '#2563EB', ac2: '#06B6D4', bg: '#FFFFFF', rtl: false),
      (id: 'out_urdu_sub', name: 'Urdu Subscribe End Card', layout: 'outro', motion: 'pop', title: 'سبسکرائب کرنا نہ بھولیں!', sub: 'نئی ویڈیوز کے لیے بیل آئیکن دبائیں', badge: 'سبسکرائب', txt: '#FFFFFF', ac1: '#DC2626', ac2: '#FACC15', bg: '#0F172A', rtl: true),
      (id: 'out_float_calm', name: 'Floating Calm Goodbye', layout: 'outro', motion: 'float', title: 'PEACE & CREATIVITY', sub: 'Thanks For Spending Time With Us', badge: 'OUTRO', txt: '#E0F2FE', ac1: '#38BDF8', ac2: '#2DD4BF', bg: '#082F49', rtl: false),
      (id: 'out_flip_end', name: '3D Flip End Screen', layout: 'framed', motion: 'flip_y', title: 'LEVEL COMPLETE!', sub: 'Next Video Dropping Soon', badge: '100%', txt: '#FFFFFF', ac1: '#22C55E', ac2: '#FACC15', bg: '#052E16', rtl: false),
      (id: 'out_typewriter', name: 'Typewriter Sign-Off', layout: 'framed', motion: 'typewriter', title: 'TRANSMISSION ENDED.', sub: 'Subscribe for next broadcast...', badge: 'EOF', txt: '#86EFAC', ac1: '#22C55E', ac2: '#06B6D4', bg: '#03120B', rtl: false),
      (id: 'out_amber_warm', name: 'Warm Sunset Outro', layout: 'outro', motion: 'mask_up', title: 'KEEP CREATING', sub: 'New Films Every Friday', badge: 'STUDIO', txt: '#FEF3C7', ac1: '#F59E0B', ac2: '#EA580C', bg: '#1C1917', rtl: false),
      (id: 'out_comment_q', name: 'Question Engagement End', layout: 'callout', motion: 'slide_up', title: 'WHAT DO YOU THINK?', sub: 'Tell Us In The Comments Below!', badge: 'COMMENT', txt: '#FFFFFF', ac1: '#06B6D4', ac2: '#EC4899', bg: '#0F172A', rtl: false),
      (id: 'out_contact_biz', name: 'Business Contact Outro', layout: 'framed', motion: 'wipe_left', title: 'WORK WITH US', sub: 'hello@yourbrand.com • WhatsApp Available', badge: 'CONTACT', txt: '#FFFFFF', ac1: '#2563EB', ac2: '#22D3EE', bg: '#0B132B', rtl: false),
    ];
    for (final d in outDefs) {
      add(TextMotionPreset(
        id: d.id, name: d.name, category: 'outro', layout: d.layout,
        motion: d.motion, sampleTitle: d.title, sampleSubtitle: d.sub, sampleBadge: d.badge,
        textColor: d.txt, accentColor: d.ac1, accentColor2: d.ac2, bgColor: d.bg,
        bgOpacity: d.layout == 'cinema' ? 0.0 : 0.90,
        hasBg: d.layout != 'cinema', isRtl: d.rtl,
        fontSize: d.rtl ? 54 : 52, xPos: 0.50, yPos: 0.50,
        cornerRadius: 16, letterSpacing: d.rtl ? 0.0 : 1.8,
        isContinuous: d.motion == 'glitch' || d.motion == 'neon_pulse' || d.motion == 'shimmer' || d.motion == 'float' || d.motion == 'heartbeat',
      ));
    }

    // =========================================================================
    // 7. KINETIC & BOUNCE ANIMATIONS (34 Presets)
    // =========================================================================
    final kinDefs = <({
      String id, String name, String motion, String sample, String txt,
      String ac1, String bg, bool hasBg, bool continuous
    })>[
      (id: 'kin_pop_up', name: 'Pop-Up Bounce', motion: 'pop', sample: 'POP UP!', txt: '#FEF08A', ac1: '#F59E0B', bg: '#000000', hasBg: false, continuous: false),
      (id: 'kin_elastic_spring', name: 'Elastic Spring Pop', motion: 'elastic', sample: 'ELASTIC!', txt: '#FFFFFF', ac1: '#06B6D4', bg: '#0F172A', hasBg: true, continuous: false),
      (id: 'kin_rubber_band', name: 'Rubber Band Stretch', motion: 'rubber_band', sample: 'STRETCH!', txt: '#A3E635', ac1: '#22C55E', bg: '#000000', hasBg: false, continuous: false),
      (id: 'kin_drop_slam', name: 'Heavy Drop Slam', motion: 'drop_slam', sample: 'IMPACT!', txt: '#FFFFFF', ac1: '#EF4444', bg: '#DC2626', hasBg: true, continuous: false),
      (id: 'kin_zoom_in', name: 'Smooth Zoom In', motion: 'zoom_in', sample: 'ZOOM IN', txt: '#FFFFFF', ac1: '#38BDF8', bg: '#000000', hasBg: false, continuous: false),
      (id: 'kin_zoom_punch', name: 'Zoom Out Punch', motion: 'zoom_out', sample: 'PUNCH IN!', txt: '#FACC15', ac1: '#F97316', bg: '#000000', hasBg: false, continuous: false),
      (id: 'kin_slide_left', name: 'Slide From Left', motion: 'slide_left', sample: 'SLIDE LEFT', txt: '#FFFFFF', ac1: '#06B6D4', bg: '#0F172A', hasBg: true, continuous: false),
      (id: 'kin_slide_right', name: 'Slide From Right', motion: 'slide_right', sample: 'SLIDE RIGHT', txt: '#FFFFFF', ac1: '#8B5CF6', bg: '#1E1B4B', hasBg: true, continuous: false),
      (id: 'kin_slide_up', name: 'Slide Up Rise', motion: 'slide_up', sample: 'RISE UP', txt: '#FFFFFF', ac1: '#22C55E', bg: '#000000', hasBg: false, continuous: false),
      (id: 'kin_slide_down', name: 'Slide Down Drop', motion: 'slide_down', sample: 'DROP IN', txt: '#FFFFFF', ac1: '#EC4899', bg: '#000000', hasBg: false, continuous: false),
      (id: 'kin_whip_left', name: 'Fast Whip Pan Left', motion: 'whip_left', sample: 'WHOOSH!', txt: '#67E8F9', ac1: '#06B6D4', bg: '#000000', hasBg: false, continuous: false),
      (id: 'kin_whip_right', name: 'Fast Whip Pan Right', motion: 'whip_right', sample: 'SWIPE!', txt: '#FBCFE8', ac1: '#EC4899', bg: '#000000', hasBg: false, continuous: false),
      (id: 'kin_skew_speed', name: 'Turbo Skew Slide', motion: 'skew_slide', sample: 'TURBO FAST', txt: '#FEF08A', ac1: '#F97316', bg: '#18181B', hasBg: true, continuous: false),
      (id: 'kin_flip_x', name: '3D Horizontal Flip', motion: 'flip_x', sample: 'FLIP IN 3D', txt: '#FFFFFF', ac1: '#3B82F6', bg: '#0B132B', hasBg: true, continuous: false),
      (id: 'kin_flip_y', name: '3D Vertical Flip', motion: 'flip_y', sample: 'CARD FLIP', txt: '#FFFFFF', ac1: '#A855F7', bg: '#1E1B4B', hasBg: true, continuous: false),
      (id: 'kin_tilt_swing', name: 'Pendulum Tilt Swing', motion: 'tilt_swing', sample: 'SWING IN!', txt: '#FEF08A', ac1: '#FACC15', bg: '#000000', hasBg: false, continuous: false),
      (id: 'kin_spin_in', name: 'Spiral Spin Pop', motion: 'spin_in', sample: 'SPIN POP!', txt: '#FFFFFF', ac1: '#EC4899', bg: '#DB2777', hasBg: true, continuous: false),
      (id: 'kin_shake_hit', name: 'Earthquake Shake Hit', motion: 'shake', sample: 'BOOM!', txt: '#FFFFFF', ac1: '#EF4444', bg: '#000000', hasBg: false, continuous: false),
      (id: 'kin_heartbeat', name: 'Heartbeat Pulse Loop', motion: 'heartbeat', sample: 'LIVE PULSE', txt: '#FFFFFF', ac1: '#EF4444', bg: '#DC2626', hasBg: true, continuous: true),
      (id: 'kin_float_drift', name: 'Gentle Float Loop', motion: 'float', sample: 'FLOATING', txt: '#E0F2FE', ac1: '#38BDF8', bg: '#000000', hasBg: false, continuous: true),
      (id: 'kin_shimmer_gold', name: 'Gold Shimmer Wave', motion: 'shimmer', sample: 'SHIMMER', txt: '#FEF08A', ac1: '#FACC15', bg: '#000000', hasBg: false, continuous: true),
      (id: 'kin_pop_pill_cyan', name: 'Cyan Pill Pop', motion: 'pop', sample: 'PRO TIP', txt: '#09090B', ac1: '#06B6D4', bg: '#22D3EE', hasBg: true, continuous: false),
      (id: 'kin_pop_pill_gold', name: 'Gold Pill Elastic', motion: 'elastic', sample: 'WAIT FOR IT', txt: '#09090B', ac1: '#F59E0B', bg: '#FACC15', hasBg: true, continuous: false),
      (id: 'kin_pop_pill_red', name: 'Crimson Pill Slam', motion: 'drop_slam', sample: 'DON\'T MISS', txt: '#FFFFFF', ac1: '#EF4444', bg: '#DC2626', hasBg: true, continuous: false),
      (id: 'kin_pop_pill_green', name: 'Emerald Pill Pop', motion: 'rubber_band', sample: '100% FREE', txt: '#FFFFFF', ac1: '#22C55E', bg: '#16A34A', hasBg: true, continuous: false),
      (id: 'kin_urdu_pop', name: 'Urdu Kinetic Pop', motion: 'elastic', sample: 'شاندار نتیجہ!', txt: '#FEF08A', ac1: '#F59E0B', bg: '#0F172A', hasBg: true, continuous: false),
      (id: 'kin_urdu_slam', name: 'Urdu Impact Slam', motion: 'drop_slam', sample: 'بڑا اعلان!', txt: '#FFFFFF', ac1: '#EF4444', bg: '#DC2626', hasBg: true, continuous: false),
      (id: 'kin_urdu_float', name: 'Urdu Soft Float', motion: 'float', sample: 'خوبصورت لمحہ', txt: '#FEF3C7', ac1: '#10B981', bg: '#022C22', hasBg: true, continuous: true),
      (id: 'kin_urdu_slide', name: 'Urdu Whip Slide', motion: 'whip_right', sample: 'ابھی دیکھیں!', txt: '#FFFFFF', ac1: '#06B6D4', bg: '#0B1120', hasBg: true, continuous: false),
      (id: 'kin_white_bold_pop', name: 'Clean Bold Pop', motion: 'pop', sample: 'AMAZING', txt: '#FFFFFF', ac1: '#FFFFFF', bg: '#000000', hasBg: false, continuous: false),
      (id: 'kin_dark_glass_up', name: 'Dark Glass Slide Up', motion: 'slide_up', sample: 'WATCH THIS', txt: '#FFFFFF', ac1: '#22D3EE', bg: '#0F172A', hasBg: true, continuous: false),
      (id: 'kin_coral_swing', name: 'Coral Swing Badge', motion: 'tilt_swing', sample: 'TRY THIS!', txt: '#FFFFFF', ac1: '#FB7185', bg: '#F43F5E', hasBg: true, continuous: false),
      (id: 'kin_purple_pulse', name: 'Violet Pulse Glow', motion: 'heartbeat', sample: 'NEW DROP', txt: '#F3E8FF', ac1: '#A855F7', bg: '#581C87', hasBg: true, continuous: true),
      (id: 'kin_lime_zoom', name: 'Acid Lime Zoom Punch', motion: 'zoom_out', sample: 'INSANE!', txt: '#09090B', ac1: '#84CC16', bg: '#A3E635', hasBg: true, continuous: false),
    ];
    for (final d in kinDefs) {
      final isUrdu = d.id.contains('_urdu_');
      add(TextMotionPreset(
        id: d.id, name: d.name, category: 'kinetic', layout: 'kinetic',
        motion: d.motion, sampleTitle: d.sample,
        textColor: d.txt, accentColor: d.ac1, accentColor2: d.ac1, bgColor: d.bg,
        bgOpacity: d.hasBg ? 0.92 : 0.0, hasBg: d.hasBg,
        hasStroke: !d.hasBg, strokeWidth: 4.0, isRtl: isUrdu,
        fontSize: isUrdu ? 60 : 62, xPos: 0.50, yPos: 0.50,
        cornerRadius: 16, isContinuous: d.continuous,
      ));
    }

    // =========================================================================
    // 8. TYPEWRITER, MASK & REVEAL (26 Presets)
    // =========================================================================
    final revDefs = <({
      String id, String name, String layout, String motion, String sample,
      String txt, String ac1, String bg, bool hasBg, bool rtl
    })>[
      (id: 'rev_typewriter_classic', name: 'Classic Typewriter', layout: 'kinetic', motion: 'typewriter', sample: 'Typing live on screen...', txt: '#FFFFFF', ac1: '#22D3EE', bg: '#090E1A', hasBg: true, rtl: false),
      (id: 'rev_terminal_code', name: 'Hacker Terminal Type', layout: 'framed', motion: 'typewriter', sample: '> ACCESS GRANTED_', txt: '#4ADE80', ac1: '#22C55E', bg: '#020B06', hasBg: true, rtl: false),
      (id: 'rev_urdu_word', name: 'Urdu Word-by-Word Reveal', layout: 'kinetic', motion: 'word_reveal', sample: 'ہر لفظ ایک ایک کر کے سامنے آئے', txt: '#FEF08A', ac1: '#FACC15', bg: '#0B1120', hasBg: true, rtl: true),
      (id: 'rev_en_word_pop', name: 'Word-by-Word Stagger', layout: 'kinetic', motion: 'word_reveal', sample: 'EVERY WORD POPS IN', txt: '#FFFFFF', ac1: '#06B6D4', bg: '#000000', hasBg: false, rtl: false),
      (id: 'rev_mask_up', name: 'Masked Rise Up', layout: 'cinema', motion: 'mask_up', sample: 'SMOOTH MASK RISE', txt: '#FFFFFF', ac1: '#22D3EE', bg: '#000000', hasBg: false, rtl: false),
      (id: 'rev_mask_down', name: 'Masked Drop Reveal', layout: 'cinema', motion: 'mask_down', sample: 'CLEAN MASK DROP', txt: '#FFFFFF', ac1: '#A855F7', bg: '#000000', hasBg: false, rtl: false),
      (id: 'rev_wipe_left', name: 'Left-to-Right Wipe', layout: 'kinetic', motion: 'wipe_left', sample: 'WIPING INTO VIEW', txt: '#FFFFFF', ac1: '#38BDF8', bg: '#0F172A', hasBg: true, rtl: false),
      (id: 'rev_wipe_right', name: 'Right-to-Left Wipe', layout: 'kinetic', motion: 'wipe_right', sample: 'REVERSE WIPE IN', txt: '#FFFFFF', ac1: '#EC4899', bg: '#1F1221', hasBg: true, rtl: false),
      (id: 'rev_curtain_center', name: 'Center Curtain Split', layout: 'chapter', motion: 'curtain_open', sample: 'CENTER REVEAL', txt: '#FFFFFF', ac1: '#FACC15', bg: '#090B10', hasBg: true, rtl: false),
      (id: 'rev_blur_focus', name: 'Cinematic Blur Focus', layout: 'cinema', motion: 'blur_focus', sample: 'IN FOCUS', txt: '#FFFFFF', ac1: '#94A3B8', bg: '#000000', hasBg: false, rtl: false),
      (id: 'rev_letter_spread', name: 'Cinematic Letter Spread', layout: 'cinema', motion: 'spread', sample: 'CINEMATIC', txt: '#FEF3C7', ac1: '#F59E0B', bg: '#000000', hasBg: false, rtl: false),
      (id: 'rev_decode_matrix', name: 'Matrix Random Decode', layout: 'kinetic', motion: 'decode', sample: 'DECRYPTING DATA', txt: '#86EFAC', ac1: '#22C55E', bg: '#03120B', hasBg: true, rtl: false),
      (id: 'rev_decode_cyber', name: 'Cyber Decode Cyan', layout: 'neon_box', motion: 'decode', sample: 'AI SYSTEM 2026', txt: '#67E8F9', ac1: '#06B6D4', bg: '#050814', hasBg: true, rtl: false),
      (id: 'rev_marker_yellow', name: 'Yellow Marker Swipe', layout: 'kinetic', motion: 'marker_swipe', sample: 'HIGHLIGHTED TEXT', txt: '#FFFFFF', ac1: '#FACC15', bg: '#090B10', hasBg: false, rtl: false),
      (id: 'rev_marker_cyan', name: 'Cyan Marker Swipe', layout: 'kinetic', motion: 'marker_swipe', sample: 'KEY POINT HERE', txt: '#FFFFFF', ac1: '#06B6D4', bg: '#090B10', hasBg: false, rtl: false),
      (id: 'rev_marker_pink', name: 'Pink Highlighter Reveal', layout: 'kinetic', motion: 'marker_swipe', sample: 'MUST REMEMBER', txt: '#FFFFFF', ac1: '#EC4899', bg: '#090B10', hasBg: false, rtl: false),
      (id: 'rev_quote_reveal', name: 'Quote Mask Reveal', layout: 'quote', motion: 'mask_up', sample: 'Great stories start with one frame.', txt: '#FEF3C7', ac1: '#F59E0B', bg: '#111827', hasBg: true, rtl: false),
      (id: 'rev_urdu_quote', name: 'Urdu Poetry Reveal (شاعری)', layout: 'quote', motion: 'blur_focus', sample: 'محنت کرنے والوں کی کبھی ہار نہیں ہوتی', txt: '#FEF9C3', ac1: '#FACC15', bg: '#141B2D', hasBg: true, rtl: true),
      (id: 'rev_urdu_wipe', name: 'Urdu Right Wipe Reveal', layout: 'kinetic', motion: 'wipe_right', sample: 'نیا باب شروع ہوتا ہے', txt: '#FFFFFF', ac1: '#10B981', bg: '#022C22', hasBg: true, rtl: true),
      (id: 'rev_urdu_mask_up', name: 'Urdu Mask Rise Up', layout: 'cinema', motion: 'mask_up', sample: 'حقیقی کہانی کا آغاز', txt: '#FFFFFF', ac1: '#38BDF8', bg: '#000000', hasBg: false, rtl: true),
      (id: 'rev_note_type', name: 'Notebook Typewriter', layout: 'framed', motion: 'typewriter', sample: 'Note: Save your project often.', txt: '#0F172A', ac1: '#2563EB', bg: '#FEF9C3', hasBg: true, rtl: false),
      (id: 'rev_word_gold', name: 'Viral Gold Word Reveal', layout: 'kinetic', motion: 'word_reveal', sample: 'WATCH UNTIL THE END', txt: '#FACC15', ac1: '#EF4444', bg: '#000000', hasBg: false, rtl: false),
      (id: 'rev_curtain_white', name: 'White Curtain Minimal', layout: 'cinema', motion: 'curtain_open', sample: 'MINIMAL STORY', txt: '#FFFFFF', ac1: '#FFFFFF', bg: '#000000', hasBg: false, rtl: false),
      (id: 'rev_blur_gold', name: 'Golden Mist Focus', layout: 'cinema', motion: 'blur_focus', sample: 'ROYAL HERITAGE', txt: '#FEF08A', ac1: '#D97706', bg: '#000000', hasBg: false, rtl: false),
      (id: 'rev_spread_ice', name: 'Ice Cold Letter Spread', layout: 'cinema', motion: 'spread', sample: 'WINTER TALE', txt: '#E0F2FE', ac1: '#38BDF8', bg: '#000000', hasBg: false, rtl: false),
      (id: 'rev_underline_clean', name: 'Clean Underline Draw', layout: 'lower_third_line', motion: 'wipe_left', sample: 'MAIN HEADLINE', txt: '#FFFFFF', ac1: '#22D3EE', bg: '#090B10', hasBg: false, rtl: false),
    ];
    for (final d in revDefs) {
      add(TextMotionPreset(
        id: d.id, name: d.name, category: 'reveal', layout: d.layout,
        motion: d.motion, sampleTitle: d.sample,
        textColor: d.txt, accentColor: d.ac1, accentColor2: d.ac1, bgColor: d.bg,
        bgOpacity: d.hasBg ? 0.88 : 0.0, hasBg: d.hasBg,
        hasStroke: !d.hasBg, strokeWidth: 3.0, isRtl: d.rtl,
        fontSize: d.rtl ? 52 : 52, xPos: 0.50, yPos: 0.50,
        cornerRadius: 12,
        isContinuous: d.motion == 'typewriter' || d.motion == 'word_reveal' || d.motion == 'decode',
      ));
    }

    // =========================================================================
    // 9. NEON, GLITCH & FX (28 Presets)
    // =========================================================================
    final fxDefs = <({
      String id, String name, String layout, String motion, String sample,
      String txt, String ac1, String ac2, String bg, bool hasBg
    })>[
      (id: 'fx_cyber_cyan', name: 'Cyber Cyan Neon Pulse', layout: 'neon_box', motion: 'neon_pulse', sample: 'NEON CYBER', txt: '#ECFEFF', ac1: '#22D3EE', ac2: '#06B6D4', bg: '#050814', hasBg: true),
      (id: 'fx_synth_pink', name: 'Synthwave Hot Pink', layout: 'neon_box', motion: 'neon_pulse', sample: 'SYNTHWAVE', txt: '#FDF2F8', ac1: '#EC4899', ac2: '#A855F7', bg: '#1A081E', hasBg: true),
      (id: 'fx_rgb_glitch', name: 'RGB Chromatic Glitch', layout: 'kinetic', motion: 'glitch', sample: 'GLITCH FX', txt: '#FFFFFF', ac1: '#22D3EE', ac2: '#EC4899', bg: '#000000', hasBg: false),
      (id: 'fx_vhs_track', name: 'VHS Tracking Distortion', layout: 'framed', motion: 'glitch', sample: 'PLAY ▶ 00:42', txt: '#FEF08A', ac1: '#F97316', ac2: '#22D3EE', bg: '#110D1D', hasBg: true),
      (id: 'fx_acid_lime', name: 'Acid Lime Laser', layout: 'neon_box', motion: 'neon_pulse', sample: 'LASER MODE', txt: '#F7FEE7', ac1: '#84CC16', ac2: '#22C55E', bg: '#081405', hasBg: true),
      (id: 'fx_uv_purple', name: 'Ultraviolet Halo', layout: 'neon_box', motion: 'float', sample: 'ULTRA VIOLET', txt: '#FAF5FF', ac1: '#A855F7', ac2: '#6366F1', bg: '#120824', hasBg: true),
      (id: 'fx_arcade_red', name: 'Arcade Laser Red', layout: 'neon_box', motion: 'heartbeat', sample: 'LIVE ARENA', txt: '#FEF2F2', ac1: '#EF4444', ac2: '#F97316', bg: '#1A0505', hasBg: true),
      (id: 'fx_matrix_term', name: 'Matrix Green Decode', layout: 'neon_box', motion: 'decode', sample: 'MATRIX CODE', txt: '#DCFCE7', ac1: '#22C55E', ac2: '#10B981', bg: '#021208', hasBg: true),
      (id: 'fx_plasma_gold', name: 'Plasma Gold Shimmer', layout: 'neon_box', motion: 'shimmer', sample: 'PLASMA GOLD', txt: '#FEFCE8', ac1: '#FACC15', ac2: '#F59E0B', bg: '#171104', hasBg: true),
      (id: 'fx_ice_frost', name: 'Ice Crystal Frost', layout: 'neon_box', motion: 'blur_focus', sample: 'FROST BITE', txt: '#FFFFFF', ac1: '#7DD3FC', ac2: '#0284C7', bg: '#071B2E', hasBg: true),
      (id: 'fx_fire_ember', name: 'Fire Ember Pulse', layout: 'kinetic', motion: 'neon_pulse', sample: 'INFERNO', txt: '#FEF08A', ac1: '#F97316', ac2: '#DC2626', bg: '#000000', hasBg: false),
      (id: 'fx_holo_mint', name: 'Holo Mint Shimmer', layout: 'neon_box', motion: 'shimmer', sample: 'HOLOGRAM', txt: '#F0FDFA', ac1: '#2DD4BF', ac2: '#38BDF8', bg: '#041C1A', hasBg: true),
      (id: 'fx_electric_blue', name: 'Electric Voltage Arc', layout: 'neon_box', motion: 'glitch', sample: 'HIGH VOLTAGE', txt: '#EFF6FF', ac1: '#3B82F6', ac2: '#22D3EE', bg: '#050E24', hasBg: true),
      (id: 'fx_tokyo_night', name: 'Tokyo Night Glow', layout: 'neon_box', motion: 'neon_pulse', sample: 'NIGHT CITY', txt: '#FCE7F3', ac1: '#F43F5E', ac2: '#22D3EE', bg: '#0D081C', hasBg: true),
      (id: 'fx_glitch_slam', name: 'Glitch Impact Slam', layout: 'kinetic', motion: 'glitch', sample: 'SYSTEM ERROR', txt: '#FCA5A5', ac1: '#EF4444', ac2: '#22D3EE', bg: '#09090B', hasBg: true),
      (id: 'fx_cyber_hud', name: 'Cyberpunk HUD Alert', layout: 'framed', motion: 'glitch', sample: 'WARNING // 01', txt: '#FEF08A', ac1: '#FACC15', ac2: '#EF4444', bg: '#090B10', hasBg: true),
      (id: 'fx_club_strobe', name: 'Club Beat Pulse', layout: 'kinetic', motion: 'heartbeat', sample: 'DROP THE BEAT', txt: '#FFFFFF', ac1: '#EC4899', ac2: '#06B6D4', bg: '#000000', hasBg: false),
      (id: 'fx_blade_amber', name: 'Blade 2049 Amber', layout: 'cinema', motion: 'neon_pulse', sample: '2049 FUTURE', txt: '#FEF3C7', ac1: '#F59E0B', ac2: '#EA580C', bg: '#000000', hasBg: false),
      (id: 'fx_deep_nebula', name: 'Deep Space Nebula', layout: 'neon_box', motion: 'float', sample: 'COSMOS', txt: '#E0E7FF', ac1: '#818CF8', ac2: '#EC4899', bg: '#07081C', hasBg: true),
      (id: 'fx_white_angel', name: 'Pure White Aura Glow', layout: 'cinema', motion: 'neon_pulse', sample: 'PURE LIGHT', txt: '#FFFFFF', ac1: '#FFFFFF', ac2: '#BAE6FD', bg: '#000000', hasBg: false),
      (id: 'fx_vaporwave', name: 'Vaporwave Sunset', layout: 'neon_box', motion: 'shimmer', sample: 'AESTHETIC', txt: '#FDE68A', ac1: '#EC4899', ac2: '#A855F7', bg: '#1D0A29', hasBg: true),
      (id: 'fx_crimson_volt', name: 'Crimson Volt Glitch', layout: 'neon_box', motion: 'glitch', sample: 'OVERDRIVE', txt: '#FFFFFF', ac1: '#F43F5E', ac2: '#FB7185', bg: '#18050D', hasBg: true),
      (id: 'fx_urdu_neon', name: 'Urdu Neon Cyber Glow', layout: 'neon_box', motion: 'neon_pulse', sample: 'نیا جدید انداز', txt: '#ECFEFF', ac1: '#22D3EE', ac2: '#A855F7', bg: '#050814', hasBg: true),
      (id: 'fx_urdu_gold_fx', name: 'Urdu Gold Shimmer FX', layout: 'neon_box', motion: 'shimmer', sample: 'شاندار کامیابی', txt: '#FEF08A', ac1: '#FACC15', ac2: '#F59E0B', bg: '#141004', hasBg: true),
      (id: 'fx_shake_glitch', name: 'Signal Shock Shake', layout: 'kinetic', motion: 'shake', sample: 'SHOCKING!', txt: '#FEF08A', ac1: '#EF4444', ac2: '#22D3EE', bg: '#000000', hasBg: false),
      (id: 'fx_laser_line', name: 'Laser Underline Glow', layout: 'lower_third_line', motion: 'neon_pulse', sample: 'NEXT LEVEL', txt: '#FFFFFF', ac1: '#22D3EE', ac2: '#EC4899', bg: '#000000', hasBg: false),
      (id: 'fx_emerald_glow', name: 'Emerald Aura Pulse', layout: 'neon_box', motion: 'neon_pulse', sample: 'ENERGIZED', txt: '#D1FAE5', ac1: '#10B981', ac2: '#34D399', bg: '#021A14', hasBg: true),
      (id: 'fx_retro_8bit', name: 'Retro Arcade Glitch', layout: 'framed', motion: 'glitch', sample: 'HIGH SCORE!', txt: '#FDE047', ac1: '#22C55E', ac2: '#EC4899', bg: '#09090B', hasBg: true),
    ];
    for (final d in fxDefs) {
      final isUrdu = d.id.contains('_urdu_');
      add(TextMotionPreset(
        id: d.id, name: d.name, category: 'fx', layout: d.layout,
        motion: d.motion, sampleTitle: d.sample,
        textColor: d.txt, accentColor: d.ac1, accentColor2: d.ac2, bgColor: d.bg,
        bgOpacity: d.hasBg ? 0.88 : 0.0, hasBg: d.hasBg,
        hasStroke: !d.hasBg, strokeWidth: 3.0, isRtl: isUrdu,
        fontSize: isUrdu ? 56 : 58, xPos: 0.50, yPos: 0.50,
        cornerRadius: 12, letterSpacing: isUrdu ? 0.0 : 2.5,
        isContinuous: true,
      ));
    }

    // =========================================================================
    // 10. PROMO, YOUTUBE, CALLOUTS & SOCIAL (28 Presets)
    // =========================================================================
    final prDefs = <({
      String id, String name, String layout, String motion, String title,
      String sub, String badge, String txt, String ac1, String ac2, String bg, bool rtl
    })>[
      (id: 'pr_subscribe_bar', name: 'Subscribe Red CTA Bar', layout: 'callout', motion: 'pop', title: 'SUBSCRIBE NOW', sub: 'Turn On All Notifications 🔔', badge: 'YOUTUBE', txt: '#FFFFFF', ac1: '#FF0000', ac2: '#F97316', bg: '#B91C1C', rtl: false),
      (id: 'pr_mega_sale', name: 'MEGA SALE 50% OFF', layout: 'badge', motion: 'elastic', title: 'MEGA SALE', sub: 'UP TO 50% OFF TODAY', badge: 'HOT DEAL', txt: '#FEF08A', ac1: '#FACC15', ac2: '#EF4444', bg: '#DC2626', rtl: false),
      (id: 'pr_buy_now', name: 'Buy Now Pulse Button', layout: 'callout', motion: 'heartbeat', title: 'BUY NOW ➔', sub: 'Limited Stock Available', badge: 'SHOP', txt: '#09090B', ac1: '#F97316', ac2: '#EF4444', bg: '#FACC15', rtl: false),
      (id: 'pr_new_arrival', name: 'New Arrival Cyan Tag', layout: 'badge', motion: 'slide_left', title: 'NEW ARRIVAL', sub: '2026 Latest Collection', badge: 'NEW', txt: '#09090B', ac1: '#06B6D4', ac2: '#3B82F6', bg: '#22D3EE', rtl: false),
      (id: 'pr_flash_deal', name: 'Flash Deal Electric', layout: 'neon_box', motion: 'glitch', title: '⚡ FLASH SALE', sub: 'Ends In 24 Hours!', badge: 'LIMITED', txt: '#FEF08A', ac1: '#FACC15', ac2: '#22D3EE', bg: '#090E1A', rtl: false),
      (id: 'pr_free_delivery', name: 'Free Delivery Badge', layout: 'callout', motion: 'pop', title: 'FREE DELIVERY', sub: 'Cash On Delivery Nationwide', badge: 'FREE', txt: '#FFFFFF', ac1: '#22C55E', ac2: '#10B981', bg: '#15803D', rtl: false),
      (id: 'pr_viral_hook', name: 'Viral Gold Hook Slam', layout: 'kinetic', motion: 'drop_slam', title: 'WATCH TILL THE END!', sub: '', badge: '', txt: '#FACC15', ac1: '#F59E0B', ac2: '#EF4444', bg: '#000000', rtl: false),
      (id: 'pr_instagram', name: 'Instagram Handle Slide', layout: 'callout', motion: 'slide_left', title: '@YOUR_INSTAGRAM', sub: 'Follow For Daily Reels', badge: 'IG', txt: '#FFFFFF', ac1: '#EC4899', ac2: '#F97316', bg: '#831843', rtl: false),
      (id: 'pr_tiktok', name: 'TikTok Handle Pop', layout: 'neon_box', motion: 'rubber_band', title: '@YOUR_TIKTOK', sub: 'Follow For Viral Clips', badge: 'TIKTOK', txt: '#FFFFFF', ac1: '#22D3EE', ac2: '#EC4899', bg: '#09090B', rtl: false),
      (id: 'pr_whatsapp', name: 'WhatsApp Contact Strip', layout: 'callout', motion: 'slide_up', title: '+92 300 0000000', sub: 'Order Now on WhatsApp', badge: 'WHATSAPP', txt: '#FFFFFF', ac1: '#22C55E', ac2: '#16A34A', bg: '#064E3B', rtl: false),
      (id: 'pr_website_url', name: 'Website URL Pill', layout: 'callout', motion: 'wipe_left', title: 'WWW.YOURSITE.COM', sub: 'Visit Our Official Store', badge: 'WEB', txt: '#FFFFFF', ac1: '#2563EB', ac2: '#06B6D4', bg: '#0F172A', rtl: false),
      (id: 'pr_pro_tip', name: 'Pro Tip Callout Box', layout: 'callout', motion: 'pop', title: 'PRO TIP 💡', sub: 'Use Shortcuts To Save Hours', badge: 'TIP', txt: '#FFFFFF', ac1: '#06B6D4', ac2: '#8B5CF6', bg: '#0F172A', rtl: false),
      (id: 'pr_stat_card', name: 'Big Stat Counter Card', layout: 'chapter_big_num', motion: 'zoom_in', title: 'GROWTH RATE', sub: 'Verified Performance Boost', badge: '98%', txt: '#FFFFFF', ac1: '#22C55E', ac2: '#06B6D4', bg: '#0B1722', rtl: false),
      (id: 'pr_price_drop', name: 'Price Drop Tag', layout: 'badge', motion: 'drop_slam', title: 'ONLY \$29', sub: 'Was \$59 • Save 50%', badge: 'DEAL', txt: '#FEF08A', ac1: '#EF4444', ac2: '#FACC15', bg: '#18181B', rtl: false),
      (id: 'pr_warning_tape', name: 'Warning Caution Tape', layout: 'callout', motion: 'shake', title: '⚠️ DON\'T MAKE THIS MISTAKE', sub: 'Read This First', badge: 'WARNING', txt: '#09090B', ac1: '#DC2626', ac2: '#09090B', bg: '#FACC15', rtl: false),
      (id: 'pr_urdu_peshkash', name: 'Urdu Khaas Peshkash (خاص پیشکش)', layout: 'callout', motion: 'elastic', title: 'خاص پیشکش • 50% ڈسکاؤنٹ', sub: 'محدود مدت کے لیے — ابھی آرڈر کریں', badge: 'آفر', txt: '#FEF08A', ac1: '#FACC15', ac2: '#EF4444', bg: '#7F1D1D', rtl: true),
      (id: 'pr_urdu_sub_cta', name: 'Urdu Subscribe Callout', layout: 'callout', motion: 'pop', title: 'چینل کو سبسکرائب کریں', sub: 'لائک کریں اور بیل آئیکن دبائیں', badge: 'سبسکرائب', txt: '#FFFFFF', ac1: '#DC2626', ac2: '#F97316', bg: '#111827', rtl: true),
      (id: 'pr_urdu_order', name: 'Urdu Order Now Strip', layout: 'callout', motion: 'heartbeat', title: 'ابھی آرڈر کریں • مفت ڈیلیوری', sub: 'واٹس ایپ پر رابطہ کریں', badge: 'آرڈر', txt: '#FFFFFF', ac1: '#22C55E', ac2: '#FACC15', bg: '#064E3B', rtl: true),
      (id: 'pr_fact_check', name: 'Fact Check Verified Box', layout: 'callout', motion: 'wipe_left', title: '✓ FACT VERIFIED', sub: 'Confirmed By Official Source', badge: 'TRUE', txt: '#DCFCE7', ac1: '#22C55E', ac2: '#10B981', bg: '#052E16', rtl: false),
      (id: 'pr_quote_card', name: 'Viral Quote Highlight', layout: 'quote', motion: 'mask_up', title: 'Consistency beats talent every single day.', sub: '— Daily Motivation', badge: 'QUOTE', txt: '#FFFFFF', ac1: '#FACC15', ac2: '#F97316', bg: '#111827', rtl: false),
      (id: 'pr_top5_rank', name: 'Top 5 Countdown Tag', layout: 'badge', motion: 'spin_in', title: 'NUMBER #1 PICK', sub: 'Best Overall Choice', badge: 'TOP 5', txt: '#FEF08A', ac1: '#F59E0B', ac2: '#EF4444', bg: '#0F172A', rtl: false),
      (id: 'pr_poll_card', name: 'Audience Poll Question', layout: 'callout', motion: 'slide_up', title: 'WHICH ONE IS BETTER?', sub: 'Vote A or B in the Comments!', badge: 'POLL', txt: '#FFFFFF', ac1: '#8B5CF6', ac2: '#EC4899', bg: '#1E1B4B', rtl: false),
      (id: 'pr_live_pill', name: 'Live Stream Badge', layout: 'badge', motion: 'heartbeat', title: '● LIVE NOW', sub: 'Streaming in Full HD', badge: 'ON AIR', txt: '#FFFFFF', ac1: '#EF4444', ac2: '#DC2626', bg: '#991B1B', rtl: false),
      (id: 'pr_sponsor', name: 'Sponsor Mention L3', layout: 'lower_third', motion: 'slide_left', title: 'SPONSORED BY BRAND', sub: 'Use Code STUDIO20 for 20% Off', badge: 'AD', txt: '#FFFFFF', ac1: '#3B82F6', ac2: '#06B6D4', bg: '#0F172A', rtl: false),
      (id: 'pr_link_bio', name: 'Link In Bio Pointer', layout: 'callout', motion: 'float', title: '🔗 LINK IN BIO', sub: 'Tap Below To Get Started', badge: 'TAP', txt: '#FFFFFF', ac1: '#EC4899', ac2: '#8B5CF6', bg: '#1F1221', rtl: false),
      (id: 'pr_step_pill', name: 'Step-by-Step Pill', layout: 'callout', motion: 'slide_right', title: 'STEP 01: START HERE', sub: 'Quick Setup Guide', badge: 'GUIDE', txt: '#FFFFFF', ac1: '#06B6D4', ac2: '#22C55E', bg: '#0B1722', rtl: false),
      (id: 'pr_black_friday', name: 'Black Friday Gold Banner', layout: 'badge', motion: 'shimmer', title: 'BLACK FRIDAY', sub: 'BIGGEST SALE OF THE YEAR', badge: '70% OFF', txt: '#FEF08A', ac1: '#FACC15', ac2: '#D97706', bg: '#09090B', rtl: false),
      (id: 'pr_discount_star', name: 'Limited Time Ribbon', layout: 'callout', motion: 'skew_slide', title: 'LIMITED OFFER!', sub: 'Grab Yours Before It\'s Gone', badge: 'HURRY', txt: '#FFFFFF', ac1: '#EA580C', ac2: '#FACC15', bg: '#7C2D12', rtl: false),
    ];
    for (final d in prDefs) {
      add(TextMotionPreset(
        id: d.id, name: d.name, category: 'promo', layout: d.layout,
        motion: d.motion, sampleTitle: d.title, sampleSubtitle: d.sub, sampleBadge: d.badge,
        textColor: d.txt, accentColor: d.ac1, accentColor2: d.ac2, bgColor: d.bg,
        bgOpacity: d.layout == 'kinetic' ? 0.0 : 0.92,
        hasBg: d.layout != 'kinetic', hasStroke: d.layout == 'kinetic',
        strokeWidth: 4.0, isRtl: d.rtl,
        fontSize: d.rtl ? 48 : 48,
        xPos: d.layout == 'lower_third' ? 0.28 : 0.50,
        yPos: d.layout == 'lower_third' ? 0.84 : 0.78,
        align: d.layout == 'lower_third' ? 'left' : 'center',
        cornerRadius: 14,
        isContinuous: d.motion == 'heartbeat' || d.motion == 'glitch' || d.motion == 'float' || d.motion == 'shimmer',
      ));
    }

    return list;
  }
}
