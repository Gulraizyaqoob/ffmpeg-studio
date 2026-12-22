import 'package:flutter/material.dart';

/// Complete Editable Typography Style Preset for Image Studio PRO
class PsTextStylePreset {
  final String id;
  final String name;
  final String category;
  final String sampleText;
  final List<String> fontHints;
  final bool isRtl;
  final String textCase; // 'normal', 'upper', 'lower', 'title', 'small_caps'
  final double fontSize;
  final int fontWeightVal; // 300..900
  final bool isItalic;
  final bool isUnderline;
  final double lineHeight;
  final double letterSpacing;

  // Text Fill & Optional Linear Gradient
  final Color textColor;
  final bool hasGradient;
  final Color gradColor1;
  final Color gradColor2;
  final double gradAngleDeg;

  // Outline / Stroke
  final Color strokeColor;
  final double strokeWidth;

  // Outer Glow
  final bool glowEnabled;
  final Color glowColor;
  final double glowBlur;
  final double glowOpacity;
  final int glowPasses; // 1..3 intensity

  // Drop Shadow
  final bool dropShadowEnabled;
  final Color dropShadowColor;
  final double dropShadowBlur;
  final double dropShadowOffsetX;
  final double dropShadowOffsetY;
  final double dropShadowOpacity;

  // Background Pill / Box
  final bool textHasBg;
  final Color textBgColor;
  final double textBgOpacity;
  final double textBgRadius;

  const PsTextStylePreset({
    required this.id,
    required this.name,
    required this.category,
    this.sampleText = 'STUDIO PRO',
    this.fontHints = const ['montserrat black', 'anton', 'impact', 'arial black'],
    this.isRtl = false,
    this.textCase = 'upper',
    this.fontSize = 110.0,
    this.fontWeightVal = 900,
    this.isItalic = false,
    this.isUnderline = false,
    this.lineHeight = 1.08,
    this.letterSpacing = 1.2,
    this.textColor = const Color(0xFFFFFFFF),
    this.hasGradient = false,
    this.gradColor1 = const Color(0xFFFACC15),
    this.gradColor2 = const Color(0xFFF97316),
    this.gradAngleDeg = 90.0,
    this.strokeColor = const Color(0xFF000000),
    this.strokeWidth = 0.0,
    this.glowEnabled = false,
    this.glowColor = const Color(0xFF22D3EE),
    this.glowBlur = 22.0,
    this.glowOpacity = 0.85,
    this.glowPasses = 2,
    this.dropShadowEnabled = true,
    this.dropShadowColor = const Color(0xFF000000),
    this.dropShadowBlur = 18.0,
    this.dropShadowOffsetX = 0.0,
    this.dropShadowOffsetY = 8.0,
    this.dropShadowOpacity = 0.78,
    this.textHasBg = false,
    this.textBgColor = const Color(0xFF0B1120),
    this.textBgOpacity = 0.80,
    this.textBgRadius = 14.0,
  });
}

/// Registry of 160 Pro Editable Text Styles across 10 Categories
class PsTextStyleLibrary {
  static const List<({String id, String label})> categories = [
    (id: 'all', label: 'All'),
    (id: 'youtube', label: 'YouTube'),
    (id: 'urdu', label: 'Urdu'),
    (id: 'neon', label: 'Neon Glow'),
    (id: 'gold', label: 'Gold / 3D'),
    (id: 'cinema', label: 'Cinema'),
    (id: 'gaming', label: 'Gaming'),
    (id: 'news', label: 'News / L3'),
    (id: 'luxury', label: 'Luxury'),
    (id: 'reels', label: 'Reels / Pod'),
    (id: 'promo', label: 'Promo / Retro'),
  ];

  static const List<String> _boldFonts = [
    'montserrat black', 'anton', 'impact', 'poppins extrabold', 'arial black', 'segoe ui'
  ];
  static const List<String> _urduFonts = [
    'jameel', 'nastaliq', 'nastaleeq', 'mehr', 'alvi', 'gulzar', 'amiri', 'tahoma'
  ];
  static const List<String> _serifFonts = [
    'playfair', 'cinzel', 'georgia', 'times new roman', 'garamond', 'cambria'
  ];
  static const List<String> _cleanFonts = [
    'poppins', 'montserrat', 'inter', 'roboto', 'segoe ui', 'calibri'
  ];
  static const List<String> _techFonts = [
    'orbitron', 'bebas', 'consolas', 'bahnschrift', 'segoe ui'
  ];

  static final List<PsTextStylePreset> allStyles = _buildAll160Styles();

  static List<PsTextStylePreset> _buildAll160Styles() {
    final list = <PsTextStylePreset>[];

    void add(PsTextStylePreset p) => list.add(p);

    // =========================================================================
    // 1. YOUTUBE / VIRAL THUMBNAILS (16 Styles)
    // =========================================================================
    final ytDefs = <({
      String id, String name, String sample, Color c1, Color? c2,
      Color stroke, double sw, Color? glow, double gb,
      Color? bg, double rad, bool italic, double ls, double oy
    })>[
      (id: 'yt_bold_gold', name: 'YT Bold Gold', sample: 'VIRAL NOW', c1: const Color(0xFFFACC15), c2: null, stroke: Colors.black, sw: 7, glow: null, gb: 0, bg: null, rad: 0, italic: false, ls: 2.0, oy: 10),
      (id: 'yt_mrbeast_pop', name: 'Beast Sunburst', sample: 'INSANE!', c1: const Color(0xFFFFF066), c2: const Color(0xFFF97316), stroke: Colors.black, sw: 8, glow: const Color(0xFFF59E0B), gb: 18, bg: null, rad: 0, italic: true, ls: 1.5, oy: 12),
      (id: 'yt_red_alert', name: 'Red Alert Hook', sample: 'STOP THIS!', c1: const Color(0xFFFFFFFF), c2: null, stroke: const Color(0xFF7F1D1D), sw: 5, glow: null, gb: 0, bg: const Color(0xFFDC2626), rad: 12, italic: false, ls: 2.2, oy: 8),
      (id: 'yt_white_impact', name: 'Clean Impact', sample: 'WATCH THIS', c1: Colors.white, c2: const Color(0xFFE2E8F0), stroke: Colors.black, sw: 8, glow: null, gb: 0, bg: null, rad: 0, italic: false, ls: 1.8, oy: 12),
      (id: 'yt_shock_lime', name: 'Shocking Lime', sample: '100% REAL', c1: const Color(0xFFA3E635), c2: const Color(0xFF22C55E), stroke: Colors.black, sw: 7, glow: const Color(0xFF4ADE80), gb: 20, bg: null, rad: 0, italic: false, ls: 1.5, oy: 10),
      (id: 'yt_sky_burst', name: 'Electric Sky', sample: 'NEW UPDATE', c1: const Color(0xFF67E8F9), c2: const Color(0xFF2563EB), stroke: Colors.black, sw: 7, glow: const Color(0xFF38BDF8), gb: 22, bg: null, rad: 0, italic: false, ls: 1.6, oy: 10),
      (id: 'yt_fire_punch', name: 'Fire Punch', sample: 'HOT TRICK', c1: const Color(0xFFFDE047), c2: const Color(0xFFEF4444), stroke: const Color(0xFF450A0A), sw: 7, glow: const Color(0xFFF97316), gb: 24, bg: null, rad: 0, italic: true, ls: 1.4, oy: 11),
      (id: 'yt_warning_tape', name: 'Warning Badge', sample: 'DON\'T MISS', c1: Colors.black, c2: null, stroke: Colors.transparent, sw: 0, glow: null, gb: 0, bg: const Color(0xFFFACC15), rad: 8, italic: false, ls: 2.5, oy: 10),
      (id: 'yt_money_green', name: 'Cash Flow', sample: '\$10,000/MO', c1: const Color(0xFF86EFAC), c2: const Color(0xFF15803D), stroke: const Color(0xFF052E16), sw: 7, glow: const Color(0xFF22C55E), gb: 18, bg: null, rad: 0, italic: false, ls: 1.5, oy: 10),
      (id: 'yt_secret_purple', name: 'Secret Sauce', sample: 'SECRET TIP', c1: const Color(0xFFE9D5FF), c2: const Color(0xFF9333EA), stroke: const Color(0xFF1E1B4B), sw: 7, glow: const Color(0xFFA855F7), gb: 24, bg: null, rad: 0, italic: false, ls: 1.6, oy: 10),
      (id: 'yt_crimson_drama', name: 'Crimson Drama', sample: 'EXPOSED', c1: const Color(0xFFFCA5A5), c2: const Color(0xFFDC2626), stroke: Colors.black, sw: 8, glow: const Color(0xFFEF4444), gb: 22, bg: null, rad: 0, italic: false, ls: 2.8, oy: 12),
      (id: 'yt_mint_fresh', name: 'Creator Mint', sample: 'PRO GUIDE', c1: const Color(0xFF99F6E4), c2: const Color(0xFF0D9488), stroke: const Color(0xFF042F2E), sw: 6, glow: const Color(0xFF2DD4BF), gb: 18, bg: null, rad: 0, italic: false, ls: 1.5, oy: 9),
      (id: 'yt_orange_rush', name: 'Orange Rush', sample: 'FAST MODE', c1: const Color(0xFFFED7AA), c2: const Color(0xFFEA580C), stroke: Colors.black, sw: 7, glow: const Color(0xFFFB923C), gb: 16, bg: null, rad: 0, italic: true, ls: 1.8, oy: 11),
      (id: 'yt_dark_pill', name: 'Dark Pill Gold', sample: 'TOP 5 TIPS', c1: const Color(0xFFFACC15), c2: null, stroke: Colors.transparent, sw: 0, glow: null, gb: 0, bg: const Color(0xFF090D16), rad: 22, italic: false, ls: 2.0, oy: 8),
      (id: 'yt_pink_viral', name: 'Viral Magenta', sample: 'MIND BLOWN', c1: const Color(0xFFFBCFE8), c2: const Color(0xFFDB2777), stroke: const Color(0xFF500724), sw: 7, glow: const Color(0xFFEC4899), gb: 24, bg: null, rad: 0, italic: true, ls: 1.4, oy: 10),
      (id: 'yt_comic_slant', name: 'Slant Power', sample: 'EPIC WIN!', c1: Colors.white, c2: const Color(0xFFFDE047), stroke: const Color(0xFF0F172A), sw: 9, glow: null, gb: 0, bg: null, rad: 0, italic: true, ls: 1.2, oy: 14),
    ];
    for (final d in ytDefs) {
      add(PsTextStylePreset(
        id: d.id, name: d.name, category: 'youtube', sampleText: d.sample,
        fontHints: _boldFonts, fontSize: 116, fontWeightVal: 900,
        isItalic: d.italic, letterSpacing: d.ls, lineHeight: 1.05,
        textColor: d.c1, hasGradient: d.c2 != null,
        gradColor1: d.c1, gradColor2: d.c2 ?? d.c1,
        strokeColor: d.stroke, strokeWidth: d.sw,
        glowEnabled: d.glow != null, glowColor: d.glow ?? d.c1, glowBlur: d.gb, glowOpacity: 0.85,
        dropShadowEnabled: true, dropShadowBlur: 20, dropShadowOffsetY: d.oy, dropShadowOpacity: 0.86,
        textHasBg: d.bg != null, textBgColor: d.bg ?? const Color(0xFF0B1120), textBgOpacity: 0.92, textBgRadius: d.rad,
      ));
    }

    // =========================================================================
    // 2. URDU / NASTALEEQ / ARABIC (16 Styles)
    // =========================================================================
    final urDefs = <({
      String id, String name, String sample, Color c1, Color? c2,
      Color stroke, double sw, Color? glow, double gb, Color? bg, double bgo, double rad
    })>[
      (id: 'ur_classic', name: 'Urdu Nastaleeq Classic', sample: 'خوبصورت اردو تھمب نیل', c1: Colors.white, c2: null, stroke: Colors.black, sw: 5, glow: null, gb: 0, bg: const Color(0xFF0B1120), bgo: 0.72, rad: 18),
      (id: 'ur_royal_gold', name: 'Shahi Gold Nastaleeq', sample: 'شاندار کامیابی', c1: const Color(0xFFFEF08A), c2: const Color(0xFFD97706), stroke: const Color(0xFF291503), sw: 5, glow: const Color(0xFFF59E0B), gb: 22, bg: null, bgo: 0, rad: 0),
      (id: 'ur_pak_emerald', name: 'Emerald Green Badge', sample: 'پاکستان زندہ باد', c1: Colors.white, c2: null, stroke: const Color(0xFF052E16), sw: 4, glow: const Color(0xFF22C55E), gb: 16, bg: const Color(0xFF065F46), bgo: 0.88, rad: 16),
      (id: 'ur_breaking_news', name: 'Urdu Breaking News', sample: 'اہم ترین خبر', c1: Colors.white, c2: null, stroke: const Color(0xFF450A0A), sw: 3, glow: null, gb: 0, bg: const Color(0xFFDC2626), bgo: 0.94, rad: 10),
      (id: 'ur_yellow_vlog', name: 'Vlog Yellow Pop', sample: 'مکمل طریقہ دیکھیں', c1: const Color(0xFFFACC15), c2: null, stroke: Colors.black, sw: 6, glow: null, gb: 0, bg: null, bgo: 0, rad: 0),
      (id: 'ur_islamic_glow', name: 'Islamic Emerald Glow', sample: 'ماشاءاللہ سبحان اللہ', c1: const Color(0xFFD1FAE5), c2: const Color(0xFF10B981), stroke: const Color(0xFF022C22), sw: 4, glow: const Color(0xFF34D399), gb: 26, bg: null, bgo: 0, rad: 0),
      (id: 'ur_poetry_cream', name: 'Shayari Soft Cream', sample: 'محبت کا سفر', c1: const Color(0xFFFEF3C7), c2: null, stroke: const Color(0xFF451A03), sw: 2.5, glow: const Color(0xFFFDE68A), gb: 14, bg: const Color(0xFF1C1917), bgo: 0.58, rad: 22),
      (id: 'ur_ramadan_lantern', name: 'Ramadan Gold Glow', sample: 'رمضان مبارک', c1: const Color(0xFFFDE047), c2: const Color(0xFFF59E0B), stroke: const Color(0xFF1E1B4B), sw: 4, glow: const Color(0xFFFBBF24), gb: 28, bg: const Color(0xFF0F172A), bgo: 0.65, rad: 20),
      (id: 'ur_shahi_maroon', name: 'Shahi Maroon Ribbon', sample: 'خاص پیشکش', c1: const Color(0xFFFEF08A), c2: null, stroke: Colors.black, sw: 3, glow: null, gb: 0, bg: const Color(0xFF7F1D1D), bgo: 0.92, rad: 12),
      (id: 'ur_cyan_tech', name: 'Urdu Tech Cyan', sample: 'نیا اے آئی فیچر', c1: const Color(0xFFECFEFF), c2: const Color(0xFF22D3EE), stroke: const Color(0xFF083344), sw: 5, glow: const Color(0xFF06B6D4), gb: 24, bg: null, bgo: 0, rad: 0),
      (id: 'ur_cricket_neon', name: 'Cricket Neon Green', sample: 'میچ کا بڑا لمحہ', c1: const Color(0xFFBBF7D0), c2: const Color(0xFF22C55E), stroke: Colors.black, sw: 6, glow: const Color(0xFF4ADE80), gb: 26, bg: null, bgo: 0, rad: 0),
      (id: 'ur_doc_clean', name: 'Documentary White', sample: 'حقیقی کہانی', c1: Colors.white, c2: null, stroke: Colors.black, sw: 4.5, glow: null, gb: 0, bg: null, bgo: 0, rad: 0),
      (id: 'ur_fire_headline', name: 'Fire Urdu Headline', sample: 'بڑا دھماکہ!', c1: const Color(0xFFFEF08A), c2: const Color(0xFFEF4444), stroke: Colors.black, sw: 6, glow: const Color(0xFFF97316), gb: 24, bg: null, bgo: 0, rad: 0),
      (id: 'ur_royal_blue', name: 'Royal Navy Pill', sample: 'آج کی خاص بات', c1: Colors.white, c2: null, stroke: Colors.transparent, sw: 0, glow: null, gb: 0, bg: const Color(0xFF1E3A8A), bgo: 0.90, rad: 18),
      (id: 'ur_pink_rose', name: 'Rose Beauty Urdu', sample: 'دلکش انداز', c1: const Color(0xFFFCE7F3), c2: const Color(0xFFF472B6), stroke: const Color(0xFF500724), sw: 4, glow: const Color(0xFFEC4899), gb: 22, bg: null, bgo: 0, rad: 0),
      (id: 'ur_minimal_sub', name: 'Clean Subtitle Pill', sample: 'اردو سب ٹائٹل اسٹائل', c1: Colors.white, c2: null, stroke: Colors.transparent, sw: 0, glow: null, gb: 0, bg: const Color(0xFF000000), bgo: 0.68, rad: 12),
    ];
    for (final d in urDefs) {
      add(PsTextStylePreset(
        id: d.id, name: d.name, category: 'urdu', sampleText: d.sample,
        fontHints: _urduFonts, isRtl: true, textCase: 'normal',
        fontSize: 94, fontWeightVal: 700, lineHeight: 1.65, letterSpacing: 0.0,
        textColor: d.c1, hasGradient: d.c2 != null,
        gradColor1: d.c1, gradColor2: d.c2 ?? d.c1,
        strokeColor: d.stroke, strokeWidth: d.sw,
        glowEnabled: d.glow != null, glowColor: d.glow ?? d.c1, glowBlur: d.gb, glowOpacity: 0.88,
        dropShadowEnabled: true, dropShadowBlur: 16, dropShadowOffsetY: 7, dropShadowOpacity: 0.80,
        textHasBg: d.bg != null, textBgColor: d.bg ?? const Color(0xFF0B1120), textBgOpacity: d.bgo, textBgRadius: d.rad,
      ));
    }

    // =========================================================================
    // 3. NEON & CYBER GLOW (16 Styles)
    // =========================================================================
    final neonDefs = <({
      String id, String name, String sample, Color core, Color? grad2, Color stroke, Color glow, double blur, int passes
    })>[
      (id: 'neon_cyber_cyan', name: 'Cyber Cyan Glow', sample: 'NEON CYBER', core: const Color(0xFFECFEFF), grad2: const Color(0xFF67E8F9), stroke: const Color(0xFF06B6D4), glow: const Color(0xFF22D3EE), blur: 34, passes: 3),
      (id: 'neon_hot_pink', name: 'Synthwave Pink', sample: 'SYNTHWAVE', core: const Color(0xFFFDF2F8), grad2: const Color(0xFFF472B6), stroke: const Color(0xFFEC4899), glow: const Color(0xFFEC4899), blur: 36, passes: 3),
      (id: 'neon_laser_lime', name: 'Laser Acid Lime', sample: 'LASER POP', core: const Color(0xFFF7FEE7), grad2: const Color(0xFFBEF264), stroke: const Color(0xFF65A30D), glow: const Color(0xFF84CC16), blur: 32, passes: 3),
      (id: 'neon_uv_purple', name: 'Ultraviolet Pulse', sample: 'ULTRA VIOLET', core: const Color(0xFFFAF5FF), grad2: const Color(0xFFD8B4FE), stroke: const Color(0xFF9333EA), glow: const Color(0xFFA855F7), blur: 38, passes: 3),
      (id: 'neon_arcade_red', name: 'Arcade Laser Red', sample: 'LIVE NOW', core: const Color(0xFFFEF2F2), grad2: const Color(0xFFFCA5A5), stroke: const Color(0xFFDC2626), glow: const Color(0xFFEF4444), blur: 34, passes: 3),
      (id: 'neon_elec_blue', name: 'Electric Cobalt', sample: 'VOLTAGE', core: const Color(0xFFEFF6FF), grad2: const Color(0xFF93C5FD), stroke: const Color(0xFF2563EB), glow: const Color(0xFF3B82F6), blur: 36, passes: 3),
      (id: 'neon_plasma_gold', name: 'Plasma Gold', sample: 'GOLDEN GLOW', core: const Color(0xFFFEFCE8), grad2: const Color(0xFFFDE047), stroke: const Color(0xFFCA8A04), glow: const Color(0xFFFACC15), blur: 32, passes: 2),
      (id: 'neon_matrix', name: 'Matrix Terminal', sample: 'SYSTEM AI', core: const Color(0xFFDCFCE7), grad2: const Color(0xFF4ADE80), stroke: const Color(0xFF15803D), glow: const Color(0xFF22C55E), blur: 28, passes: 3),
      (id: 'neon_tokyo', name: 'Tokyo Magenta', sample: 'NIGHT CITY', core: const Color(0xFFFCE7F3), grad2: const Color(0xFF22D3EE), stroke: const Color(0xFFDB2777), glow: const Color(0xFFF43F5E), blur: 36, passes: 3),
      (id: 'neon_ice_frost', name: 'Ice Frost Aura', sample: 'FROST BITE', core: Colors.white, grad2: const Color(0xFFBAE6FD), stroke: const Color(0xFF0284C7), glow: const Color(0xFF7DD3FC), blur: 30, passes: 2),
      (id: 'neon_solar', name: 'Solar Flare', sample: 'SOLAR NOVA', core: const Color(0xFFFFF7ED), grad2: const Color(0xFFFB923C), stroke: const Color(0xFFEA580C), glow: const Color(0xFFF97316), blur: 36, passes: 3),
      (id: 'neon_vapor', name: 'Vaporwave Sunset', sample: 'AESTHETIC', core: const Color(0xFFFDE68A), grad2: const Color(0xFFEC4899), stroke: const Color(0xFF6B21A8), glow: const Color(0xFFC084FC), blur: 34, passes: 2),
      (id: 'neon_holo_mint', name: 'Holo Mint Wave', sample: 'FUTURE PRO', core: const Color(0xFFF0FDFA), grad2: const Color(0xFF5EEAD4), stroke: const Color(0xFF0D9488), glow: const Color(0xFF2DD4BF), blur: 32, passes: 3),
      (id: 'neon_blade_amber', name: 'Blade Amber', sample: '2049 CYBER', core: const Color(0xFFFFFBEB), grad2: const Color(0xFFFBBF24), stroke: const Color(0xFFB45309), glow: const Color(0xFFF59E0B), blur: 34, passes: 2),
      (id: 'neon_crimson_ice', name: 'Crimson Volt', sample: 'OVERDRIVE', core: Colors.white, grad2: const Color(0xFFFB7185), stroke: const Color(0xFFE11D48), glow: const Color(0xFFF43F5E), blur: 38, passes: 3),
      (id: 'neon_white_halo', name: 'Pure Angel Halo', sample: 'PURE GLOW', core: Colors.white, grad2: null, stroke: const Color(0xFF94A3B8), glow: Colors.white, blur: 34, passes: 3),
    ];
    for (final d in neonDefs) {
      add(PsTextStylePreset(
        id: d.id, name: d.name, category: 'neon', sampleText: d.sample,
        fontHints: _techFonts, fontSize: 106, fontWeightVal: 800, letterSpacing: 3.0,
        textColor: d.core, hasGradient: d.grad2 != null,
        gradColor1: d.core, gradColor2: d.grad2 ?? d.core,
        strokeColor: d.stroke, strokeWidth: 3.5,
        glowEnabled: true, glowColor: d.glow, glowBlur: d.blur, glowOpacity: 0.92, glowPasses: d.passes,
        dropShadowEnabled: true, dropShadowBlur: 12, dropShadowOffsetY: 4, dropShadowOpacity: 0.70,
      ));
    }

    // =========================================================================
    // 4. GOLD / METALLIC / 3D FOIL (16 Styles)
    // =========================================================================
    final goldDefs = <({
      String id, String name, String sample, Color g1, Color g2, double ang, Color stroke, Color? glow
    })>[
      (id: 'met_gold_24k', name: 'Royal 24K Gold', sample: 'LUXURY GOLD', g1: const Color(0xFFFEF08A), g2: const Color(0xFFB45309), ang: 90, stroke: const Color(0xFF451A03), glow: const Color(0xFFF59E0B)),
      (id: 'met_rose_gold', name: 'Rose Gold Foil', sample: 'ROSE GOLD', g1: const Color(0xFFFCE7F3), g2: const Color(0xFFBE185D), ang: 80, stroke: const Color(0xFF500724), glow: const Color(0xFFF472B6)),
      (id: 'met_chrome', name: 'Liquid Chrome', sample: 'CHROME PRO', g1: const Color(0xFFFFFFFF), g2: const Color(0xFF64748B), ang: 90, stroke: const Color(0xFF0F172A), glow: const Color(0xFFCBD5E1)),
      (id: 'met_platinum', name: 'Platinum Ice', sample: 'PLATINUM', g1: const Color(0xFFF0F9FF), g2: const Color(0xFF94A3B8), ang: 75, stroke: const Color(0xFF1E293B), glow: const Color(0xFF7DD3FC)),
      (id: 'met_bronze', name: 'Antique Bronze', sample: 'HERITAGE', g1: const Color(0xFFFED7AA), g2: const Color(0xFF7C2D12), ang: 90, stroke: const Color(0xFF291005), glow: null),
      (id: 'met_copper', name: 'Copper Ember', sample: 'COPPER', g1: const Color(0xFFFDBA74), g2: const Color(0xFF9A3412), ang: 60, stroke: const Color(0xFF431407), glow: const Color(0xFFEA580C)),
      (id: 'met_titanium', name: 'Brushed Titanium', sample: 'TITANIUM', g1: const Color(0xFFE2E8F0), g2: const Color(0xFF475569), ang: 100, stroke: const Color(0xFF020617), glow: null),
      (id: 'met_champagne', name: 'Champagne Foil', sample: 'PRESTIGE', g1: const Color(0xFFFEF9C3), g2: const Color(0xFFA16207), ang: 85, stroke: const Color(0xFF422006), glow: const Color(0xFFFDE047)),
      (id: 'met_emerald', name: 'Emerald Jewel', sample: 'EMERALD', g1: const Color(0xFFA7F3D0), g2: const Color(0xFF065F46), ang: 90, stroke: const Color(0xFF022C22), glow: const Color(0xFF10B981)),
      (id: 'met_sapphire', name: 'Sapphire Steel', sample: 'SAPPHIRE', g1: const Color(0xFFBAE6FD), g2: const Color(0xFF1E3A8A), ang: 90, stroke: const Color(0xFF0F172A), glow: const Color(0xFF3B82F6)),
      (id: 'met_ruby', name: 'Ruby Chrome', sample: 'RUBY VIP', g1: const Color(0xFFFECDD3), g2: const Color(0xFF9F1239), ang: 90, stroke: const Color(0xFF4C0519), glow: const Color(0xFFF43F5E)),
      (id: 'met_diamond', name: 'Diamond Shine', sample: 'DIAMOND', g1: Colors.white, g2: const Color(0xFFBAE6FD), ang: 45, stroke: const Color(0xFF334155), glow: const Color(0xFFE0F2FE)),
      (id: 'met_obsidian_gold', name: 'Obsidian & Gold', sample: 'BLACK VIP', g1: const Color(0xFF334155), g2: const Color(0xFF020617), ang: 90, stroke: const Color(0xFFFACC15), glow: const Color(0xFFF59E0B)),
      (id: 'met_velvet_brass', name: 'Velvet Brass', sample: 'EDITION', g1: const Color(0xFFFDE68A), g2: const Color(0xFF854D0E), ang: 110, stroke: const Color(0xFF1C1917), glow: null),
      (id: 'met_trophy', name: 'Champion 3D', sample: 'CHAMPION', g1: const Color(0xFFFFFBEB), g2: const Color(0xFFD97706), ang: 90, stroke: const Color(0xFF78350F), glow: const Color(0xFFFBBF24)),
      (id: 'met_gunmetal', name: 'Dark Gunmetal', sample: 'ARMOR PRO', g1: const Color(0xFF94A3B8), g2: const Color(0xFF1E293B), ang: 90, stroke: Colors.black, glow: null),
    ];
    for (final d in goldDefs) {
      add(PsTextStylePreset(
        id: d.id, name: d.name, category: 'gold', sampleText: d.sample,
        fontHints: _boldFonts, fontSize: 110, fontWeightVal: 900, letterSpacing: 2.2,
        textColor: d.g1, hasGradient: true, gradColor1: d.g1, gradColor2: d.g2, gradAngleDeg: d.ang,
        strokeColor: d.stroke, strokeWidth: 4.5,
        glowEnabled: d.glow != null, glowColor: d.glow ?? d.g1, glowBlur: 20, glowOpacity: 0.68, glowPasses: 2,
        dropShadowEnabled: true, dropShadowBlur: 18, dropShadowOffsetX: 4, dropShadowOffsetY: 11, dropShadowOpacity: 0.88,
      ));
    }

    // =========================================================================
    // 5. CINEMA & MOVIE POSTERS (16 Styles)
    // =========================================================================
    final cinDefs = <({
      String id, String name, String sample, Color c1, Color? c2, Color? glow, double ls, bool italic, bool serif
    })>[
      (id: 'cin_blockbuster', name: 'Blockbuster Epic', sample: 'THE JOURNEY', c1: const Color(0xFFFEF3C7), c2: const Color(0xFFD97706), glow: const Color(0xFFF59E0B), ls: 7.5, italic: false, serif: true),
      (id: 'cin_scifi_teal', name: 'Sci-Fi Horizon', sample: 'INTERSTELLAR', c1: const Color(0xFFE0F2FE), c2: const Color(0xFF0EA5E9), glow: const Color(0xFF38BDF8), ls: 9.0, italic: false, serif: false),
      (id: 'cin_horror', name: 'Horror Crimson', sample: 'NIGHTMARE', c1: const Color(0xFFEF4444), c2: const Color(0xFF7F1D1D), glow: const Color(0xFFDC2626), ls: 6.0, italic: false, serif: true),
      (id: 'cin_noir', name: 'Noir Detective', sample: 'SHADOW CITY', c1: const Color(0xFFF1F5F9), c2: const Color(0xFF94A3B8), glow: null, ls: 8.0, italic: false, serif: true),
      (id: 'cin_action_fire', name: 'Action Inferno', sample: 'FINAL STRIKE', c1: const Color(0xFFFDE047), c2: const Color(0xFFDC2626), glow: const Color(0xFFF97316), ls: 4.0, italic: true, serif: false),
      (id: 'cin_fantasy', name: 'Fantasy Mythic', sample: 'KINGDOM', c1: const Color(0xFFFEF9C3), c2: const Color(0xFFCA8A04), glow: const Color(0xFFFDE047), ls: 6.5, italic: false, serif: true),
      (id: 'cin_romance', name: 'Romance Soft', sample: 'Forever Yours', c1: const Color(0xFFFFF1F2), c2: const Color(0xFFFDA4AF), glow: const Color(0xFFF472B6), ls: 3.0, italic: true, serif: true),
      (id: 'cin_thriller', name: 'Cold Thriller', sample: 'ZERO HOUR', c1: const Color(0xFFCBD5E1), c2: const Color(0xFF64748B), glow: const Color(0xFF38BDF8), ls: 10.0, italic: false, serif: false),
      (id: 'cin_western', name: 'Desert Western', sample: 'OUTLAW', c1: const Color(0xFFFDE68A), c2: const Color(0xFF92400E), glow: null, ls: 5.0, italic: false, serif: true),
      (id: 'cin_docu', name: 'Netflix Docu', sample: 'UNTOLD STORY', c1: Colors.white, c2: null, glow: null, ls: 8.5, italic: false, serif: false),
      (id: 'cin_trailer', name: 'Trailer Wide Caps', sample: 'COMING SOON', c1: Colors.white, c2: const Color(0xFFE2E8F0), glow: Colors.white, ls: 12.0, italic: false, serif: false),
      (id: 'cin_imax', name: 'IMAX Silver', sample: 'EXPERIENCE', c1: const Color(0xFFFFFFFF), c2: const Color(0xFF93C5FD), glow: const Color(0xFF60A5FA), ls: 9.5, italic: false, serif: false),
      (id: 'cin_dune', name: 'Dune Sandstorm', sample: 'PROPHECY', c1: const Color(0xFFFEF3C7), c2: const Color(0xFFB45309), glow: const Color(0xFFFBBF24), ls: 11.0, italic: false, serif: true),
      (id: 'cin_space', name: 'Space Odyssey', sample: 'DEEP SPACE', c1: const Color(0xFFE0E7FF), c2: const Color(0xFF818CF8), glow: const Color(0xFF6366F1), ls: 10.5, italic: false, serif: false),
      (id: 'cin_mystery', name: 'Mystery Mist', sample: 'THE SECRET', c1: const Color(0xFFCCFBF1), c2: const Color(0xFF0F766E), glow: const Color(0xFF2DD4BF), ls: 7.0, italic: true, serif: true),
      (id: 'cin_oscar', name: 'Festival Prestige', sample: 'OFFICIAL SELECTION', c1: const Color(0xFFFEF08A), c2: null, glow: null, ls: 6.5, italic: false, serif: true),
    ];
    for (final d in cinDefs) {
      add(PsTextStylePreset(
        id: d.id, name: d.name, category: 'cinema', sampleText: d.sample,
        fontHints: d.serif ? _serifFonts : _cleanFonts,
        textCase: d.id == 'cin_romance' ? 'title' : 'upper',
        fontSize: 88, fontWeightVal: d.serif ? 700 : 600, isItalic: d.italic, letterSpacing: d.ls,
        textColor: d.c1, hasGradient: d.c2 != null,
        gradColor1: d.c1, gradColor2: d.c2 ?? d.c1,
        strokeColor: Colors.black, strokeWidth: 1.5,
        glowEnabled: d.glow != null, glowColor: d.glow ?? d.c1, glowBlur: 24, glowOpacity: 0.55, glowPasses: 2,
        dropShadowEnabled: true, dropShadowBlur: 24, dropShadowOffsetY: 10, dropShadowOpacity: 0.90,
      ));
    }

    // =========================================================================
    // 6. GAMING & ESPORTS (16 Styles)
    // =========================================================================
    final gamDefs = <({
      String id, String name, String sample, Color g1, Color g2, Color stroke, Color glow, bool italic
    })>[
      (id: 'gam_victory', name: 'Victory Gold', sample: 'VICTORY!', g1: const Color(0xFFFEF08A), g2: const Color(0xFFEAB308), stroke: const Color(0xFF422006), glow: const Color(0xFFFACC15), italic: true),
      (id: 'gam_valorant', name: 'Tactical Crimson', sample: 'ACE CLUTCH', g1: const Color(0xFFFFFFFF), g2: const Color(0xFFFB7185), stroke: const Color(0xFF881337), glow: const Color(0xFFF43F5E), italic: false),
      (id: 'gam_pubg', name: 'Battle Royale', sample: 'WINNER #1', g1: const Color(0xFFFDE047), g2: const Color(0xFFEA580C), stroke: Colors.black, glow: const Color(0xFFF59E0B), italic: true),
      (id: 'gam_fortnite', name: 'Arcade Comic', sample: 'LEVEL UP!', g1: const Color(0xFF67E8F9), g2: const Color(0xFF3B82F6), stroke: const Color(0xFF0F172A), glow: const Color(0xFF22D3EE), italic: true),
      (id: 'gam_twitch', name: 'Streamer Purple', sample: 'LIVE STREAM', g1: const Color(0xFFF3E8FF), g2: const Color(0xFF9333EA), stroke: const Color(0xFF2E1065), glow: const Color(0xFFA855F7), italic: false),
      (id: 'gam_warzone', name: 'Warzone Steel', sample: 'DROP ZONE', g1: const Color(0xFFE2E8F0), g2: const Color(0xFF64748B), stroke: Colors.black, glow: const Color(0xFF22D3EE), italic: false),
      (id: 'gam_boss', name: 'Boss Fight Red', sample: 'FINAL BOSS', g1: const Color(0xFFFCA5A5), g2: const Color(0xFF991B1B), stroke: Colors.black, glow: const Color(0xFFEF4444), italic: true),
      (id: 'gam_nitro', name: 'Speedrun Nitro', sample: 'TURBO MAX', g1: const Color(0xFF5EEAD4), g2: const Color(0xFF0284C7), stroke: const Color(0xFF082F49), glow: const Color(0xFF06B6D4), italic: true),
      (id: 'gam_headshot', name: 'Headshot Orange', sample: 'HEADSHOT', g1: const Color(0xFFFED7AA), g2: const Color(0xFFEA580C), stroke: Colors.black, glow: const Color(0xFFF97316), italic: true),
      (id: 'gam_toxic', name: 'Toxic Biohazard', sample: 'BEAST MODE', g1: const Color(0xFFD9F99D), g2: const Color(0xFF16A34A), stroke: const Color(0xFF052E16), glow: const Color(0xFF84CC16), italic: true),
      (id: 'gam_cyber_knight', name: 'Cyber Knight', sample: 'PRO PLAYER', g1: const Color(0xFFE0E7FF), g2: const Color(0xFF4F46E5), stroke: const Color(0xFF1E1B4B), glow: const Color(0xFF818CF8), italic: false),
      (id: 'gam_glitch', name: 'Glitch Magenta', sample: 'GLITCH FX', g1: const Color(0xFF67E8F9), g2: const Color(0xFFEC4899), stroke: Colors.black, glow: const Color(0xFFF472B6), italic: true),
      (id: 'gam_league', name: 'Esports League', sample: 'GRAND FINAL', g1: const Color(0xFFFEF08A), g2: const Color(0xFFF97316), stroke: const Color(0xFF1E293B), glow: const Color(0xFFFBBF24), italic: false),
      (id: 'gam_stealth', name: 'Stealth Ops', sample: 'GHOST OPS', g1: const Color(0xFF94A3B8), g2: const Color(0xFF334155), stroke: const Color(0xFF22D3EE), glow: const Color(0xFF06B6D4), italic: false),
      (id: 'gam_plasma', name: 'Plasma Shield', sample: 'POWER UP', g1: const Color(0xFFF0ABFC), g2: const Color(0xFF7E22CE), stroke: const Color(0xFF3B0764), glow: const Color(0xFFE879F9), italic: true),
      (id: 'gam_pixel_gold', name: 'Arcade Highscore', sample: 'HIGH SCORE', g1: const Color(0xFFFDE047), g2: const Color(0xFF22C55E), stroke: Colors.black, glow: const Color(0xFF4ADE80), italic: false),
    ];
    for (final d in gamDefs) {
      add(PsTextStylePreset(
        id: d.id, name: d.name, category: 'gaming', sampleText: d.sample,
        fontHints: _boldFonts, fontSize: 112, fontWeightVal: 900,
        isItalic: d.italic, letterSpacing: 2.2,
        textColor: d.g1, hasGradient: true, gradColor1: d.g1, gradColor2: d.g2,
        strokeColor: d.stroke, strokeWidth: 7.0,
        glowEnabled: true, glowColor: d.glow, glowBlur: 26, glowOpacity: 0.85, glowPasses: 2,
        dropShadowEnabled: true, dropShadowBlur: 18, dropShadowOffsetX: 3, dropShadowOffsetY: 10, dropShadowOpacity: 0.90,
      ));
    }

    // =========================================================================
    // 7. NEWS, BROADCAST & LOWER THIRDS (16 Styles)
    // =========================================================================
    final newsDefs = <({
      String id, String name, String sample, Color txt, Color bg, double rad, Color stroke, double sw
    })>[
      (id: 'nws_breaking', name: 'Breaking Red Bar', sample: 'BREAKING NEWS', txt: Colors.white, bg: const Color(0xFFDC2626), rad: 6, stroke: Colors.transparent, sw: 0),
      (id: 'nws_live_yellow', name: 'Live Ticker Yellow', sample: 'LIVE UPDATE', txt: Colors.black, bg: const Color(0xFFFACC15), rad: 6, stroke: Colors.transparent, sw: 0),
      (id: 'nws_bbc_dark', name: 'Broadcast Dark', sample: 'WORLD REPORT', txt: Colors.white, bg: const Color(0xFF0F172A), rad: 4, stroke: Colors.transparent, sw: 0),
      (id: 'nws_navy_pro', name: 'Headline Navy', sample: 'SPECIAL REPORT', txt: Colors.white, bg: const Color(0xFF1D4ED8), rad: 8, stroke: Colors.transparent, sw: 0),
      (id: 'nws_sports', name: 'Sports Scoreboard', sample: 'MATCH DAY', txt: const Color(0xFF4ADE80), bg: const Color(0xFF052E16), rad: 8, stroke: Colors.transparent, sw: 0),
      (id: 'nws_finance', name: 'Market Ticker', sample: 'MARKET +4.8%', txt: Colors.white, bg: const Color(0xFF047857), rad: 6, stroke: Colors.transparent, sw: 0),
      (id: 'nws_weather', name: 'Weather Sky Bar', sample: 'FORECAST 32°C', txt: Colors.white, bg: const Color(0xFF0284C7), rad: 14, stroke: Colors.transparent, sw: 0),
      (id: 'nws_tech_slate', name: 'Tech Review Card', sample: 'FULL REVIEW', txt: const Color(0xFF67E8F9), bg: const Color(0xFF1E293B), rad: 12, stroke: Colors.transparent, sw: 0),
      (id: 'nws_guest_tag', name: 'Podcast Guest L3', sample: 'HOST • STUDIO', txt: Colors.white, bg: const Color(0xFF581C87), rad: 16, stroke: Colors.transparent, sw: 0),
      (id: 'nws_amber_alert', name: 'Alert Amber Strip', sample: 'IMPORTANT', txt: Colors.black, bg: const Color(0xFFF59E0B), rad: 6, stroke: Colors.transparent, sw: 0),
      (id: 'nws_exclusive', name: 'Exclusive Black-Gold', sample: 'EXCLUSIVE', txt: const Color(0xFFFDE047), bg: Colors.black, rad: 4, stroke: Colors.transparent, sw: 0),
      (id: 'nws_clean_white', name: 'Clean White Pill', sample: 'LOCATION • PK', txt: const Color(0xFF0F172A), bg: Colors.white, rad: 20, stroke: Colors.transparent, sw: 0),
      (id: 'nws_crimson_edge', name: 'Channel Live Badge', sample: '● LIVE HD', txt: Colors.white, bg: const Color(0xFF991B1B), rad: 20, stroke: Colors.transparent, sw: 0),
      (id: 'nws_doc_tag', name: 'Documentary Date', sample: 'CHAPTER 01', txt: const Color(0xFFE2E8F0), bg: const Color(0xFF111827), rad: 2, stroke: Colors.transparent, sw: 0),
      (id: 'nws_teal_info', name: 'Info Bar Teal', sample: 'KEY FACT', txt: Colors.black, bg: const Color(0xFF2DD4BF), rad: 10, stroke: Colors.transparent, sw: 0),
      (id: 'nws_interview', name: 'Interview Clean', sample: 'EXPERT VIEW', txt: Colors.white, bg: const Color(0xFF334155), rad: 8, stroke: const Color(0xFF0F172A), sw: 1.5),
    ];
    for (final d in newsDefs) {
      add(PsTextStylePreset(
        id: d.id, name: d.name, category: 'news', sampleText: d.sample,
        fontHints: _cleanFonts, fontSize: 64, fontWeightVal: 800, letterSpacing: 2.2,
        textColor: d.txt, strokeColor: d.stroke, strokeWidth: d.sw,
        dropShadowEnabled: true, dropShadowBlur: 14, dropShadowOffsetY: 6, dropShadowOpacity: 0.60,
        textHasBg: true, textBgColor: d.bg, textBgOpacity: 0.94, textBgRadius: d.rad,
      ));
    }

    // =========================================================================
    // 8. LUXURY, APPAREL & FASHION STUDIO (16 Styles)
    // =========================================================================
    final luxDefs = <({
      String id, String name, String sample, Color c1, Color? c2, Color? bg, bool italic, bool serif, double ls
    })>[
      (id: 'lux_vogue', name: 'Vogue Editorial', sample: 'COLLECTION', c1: Colors.white, c2: null, bg: null, italic: false, serif: true, ls: 10.0),
      (id: 'lux_paris', name: 'Parisian Atelier', sample: 'Haute Couture', c1: const Color(0xFFFEF3C7), c2: const Color(0xFFD97706), bg: null, italic: true, serif: true, ls: 3.5),
      (id: 'lux_jacket', name: 'Apparel Studio', sample: 'WINTER EDITION', c1: const Color(0xFFF5F5F4), c2: const Color(0xFFD6D3D1), bg: null, italic: false, serif: true, ls: 9.0),
      (id: 'lux_minimal_bw', name: 'Minimalist Tag', sample: 'NEW SEASON', c1: Colors.black, c2: null, bg: Colors.white, italic: false, serif: false, ls: 7.0),
      (id: 'lux_champagne', name: 'Silk Champagne', sample: 'TIMELESS', c1: const Color(0xFFFEF9C3), c2: const Color(0xFFEAB308), bg: null, italic: false, serif: true, ls: 8.5),
      (id: 'lux_velvet', name: 'Velvet Noir Gold', sample: 'SIGNATURE', c1: const Color(0xFFFDE68A), c2: null, bg: const Color(0xFF09090B), italic: false, serif: true, ls: 8.0),
      (id: 'lux_marble_rose', name: 'Marble Rose', sample: 'Elegance', c1: const Color(0xFFFFF1F2), c2: const Color(0xFFF472B6), bg: null, italic: true, serif: true, ls: 3.0),
      (id: 'lux_streetwear', name: 'Streetwear Heavy', sample: 'DROP 01', c1: Colors.white, c2: null, bg: const Color(0xFF18181B), italic: false, serif: false, ls: 5.5),
      (id: 'lux_runway', name: 'Runway Italic', sample: 'Autumn / Winter', c1: Colors.white, c2: null, bg: null, italic: true, serif: true, ls: 2.5),
      (id: 'lux_jewelry', name: 'Jewelry Diamond', sample: 'PURE CRAFT', c1: Colors.white, c2: const Color(0xFFBAE6FD), bg: null, italic: false, serif: true, ls: 11.0),
      (id: 'lux_leather', name: 'Leather Heritage', sample: 'GENUINE CRAFT', c1: const Color(0xFFFED7AA), c2: const Color(0xFFB45309), bg: const Color(0xFF1C1917), italic: false, serif: true, ls: 6.5),
      (id: 'lux_boutique', name: 'Boutique Cream', sample: 'Handcrafted', c1: const Color(0xFF292524), c2: null, bg: const Color(0xFFFEF3C7), italic: true, serif: true, ls: 2.0),
      (id: 'lux_monochrome', name: 'Monochrome Chic', sample: 'ESSENTIALS', c1: const Color(0xFFE4E4E7), c2: const Color(0xFF71717A), bg: null, italic: false, serif: false, ls: 9.5),
      (id: 'lux_emerald', name: 'Emerald Couture', sample: 'ROYAL GREEN', c1: const Color(0xFFA7F3D0), c2: const Color(0xFF059669), bg: const Color(0xFF022C22), italic: false, serif: true, ls: 7.5),
      (id: 'lux_burgundy', name: 'Burgundy Shearling', sample: 'SIGNATURE FIT', c1: const Color(0xFFFDE68A), c2: null, bg: const Color(0xFF4C0519), italic: false, serif: true, ls: 7.0),
      (id: 'lux_lookbook', name: 'Lookbook Light', sample: 'STUDIO LOOK', c1: Colors.white, c2: null, bg: null, italic: false, serif: false, ls: 12.0),
    ];
    for (final d in luxDefs) {
      add(PsTextStylePreset(
        id: d.id, name: d.name, category: 'luxury', sampleText: d.sample,
        fontHints: d.serif ? _serifFonts : _cleanFonts,
        textCase: d.italic ? 'title' : 'upper',
        fontSize: 76, fontWeightVal: d.id == 'lux_lookbook' ? 300 : (d.id == 'lux_streetwear' ? 900 : 500),
        isItalic: d.italic, letterSpacing: d.ls,
        textColor: d.c1, hasGradient: d.c2 != null, gradColor1: d.c1, gradColor2: d.c2 ?? d.c1,
        strokeWidth: 0.0,
        dropShadowEnabled: d.bg == null, dropShadowBlur: 18, dropShadowOffsetY: 6, dropShadowOpacity: 0.65,
        textHasBg: d.bg != null, textBgColor: d.bg ?? Colors.black, textBgOpacity: 0.88, textBgRadius: 4,
      ));
    }

    // =========================================================================
    // 9. REELS / SHORTS / PODCAST CAPTIONS (16 Styles)
    // =========================================================================
    final reelDefs = <({
      String id, String name, String sample, Color c1, Color? c2, Color stroke, double sw, Color? glow, Color? bg, double rad
    })>[
      (id: 'rl_capcut_yellow', name: 'CapCut Viral Gold', sample: 'WAIT FOR IT', c1: const Color(0xFFFACC15), c2: null, stroke: Colors.black, sw: 6, glow: null, bg: null, rad: 0),
      (id: 'rl_hormozi_green', name: 'Hormozi Green', sample: 'DO THIS NOW', c1: const Color(0xFF4ADE80), c2: null, stroke: Colors.black, sw: 6.5, glow: const Color(0xFF22C55E), bg: null, rad: 0),
      (id: 'rl_podcast_coral', name: 'Podcast Coral Pill', sample: 'PRO ADVICE', c1: Colors.white, c2: null, stroke: Colors.transparent, sw: 0, glow: null, bg: const Color(0xFFF43F5E), rad: 24),
      (id: 'rl_motiv_white', name: 'Motivational Clean', sample: 'STAY FOCUSED', c1: Colors.white, c2: null, stroke: Colors.black, sw: 4.5, glow: Colors.white, bg: null, rad: 0),
      (id: 'rl_tiktok_cyan', name: 'Shorts Cyan Pop', sample: '3 SECRETS', c1: const Color(0xFF67E8F9), c2: const Color(0xFF38BDF8), stroke: const Color(0xFF082F49), sw: 6, glow: const Color(0xFF22D3EE), bg: null, rad: 0),
      (id: 'rl_glass_pill', name: 'Dark Glass Pill', sample: 'WATCH TILL END', c1: Colors.white, c2: null, stroke: Colors.transparent, sw: 0, glow: null, bg: const Color(0xFF0F172A), rad: 26),
      (id: 'rl_story_pink', name: 'Story Highlight', sample: 'NEW REEL', c1: Colors.white, c2: null, stroke: Colors.transparent, sw: 0, glow: const Color(0xFFEC4899), bg: const Color(0xFFDB2777), rad: 22),
      (id: 'rl_hook_lime', name: 'Hook Punch Lime', sample: 'GAME OVER', c1: Colors.black, c2: null, stroke: Colors.transparent, sw: 0, glow: null, bg: const Color(0xFFA3E635), rad: 16),
      (id: 'rl_quote_amber', name: 'Bold Quote Amber', sample: 'MINDSET FIRST', c1: const Color(0xFFFDE68A), c2: const Color(0xFFF59E0B), stroke: const Color(0xFF291503), sw: 5, glow: null, bg: null, rad: 0),
      (id: 'rl_creator_grad', name: 'Creator Sunset', sample: 'DAILY TIP', c1: const Color(0xFFFDE047), c2: const Color(0xFFEC4899), stroke: Colors.black, sw: 6, glow: const Color(0xFFF472B6), bg: null, rad: 0),
      (id: 'rl_hustle_red', name: 'Hustle Crimson', sample: 'NO EXCUSES', c1: const Color(0xFFEF4444), c2: null, stroke: Colors.white, sw: 5, glow: null, bg: null, rad: 0),
      (id: 'rl_pastel_sky', name: 'Calm Pastel Sky', sample: 'Morning Routine', c1: const Color(0xFF0C4A6E), c2: null, stroke: Colors.transparent, sw: 0, glow: null, bg: const Color(0xFFBAE6FD), rad: 22),
      (id: 'rl_mint_tip', name: 'Daily Tip Mint', sample: 'SAVE THIS!', c1: const Color(0xFF064E3B), c2: null, stroke: Colors.transparent, sw: 0, glow: null, bg: const Color(0xFF6EE7B7), rad: 20),
      (id: 'rl_fire_orange', name: 'Fire Hook', sample: 'TRY THIS!', c1: Colors.white, c2: null, stroke: const Color(0xFF7C2D12), sw: 5, glow: const Color(0xFFF97316), bg: const Color(0xFFEA580C), rad: 18),
      (id: 'rl_cream_cap', name: 'Aesthetic Cream', sample: 'Soft Aesthetic', c1: const Color(0xFFFEF3C7), c2: null, stroke: const Color(0xFF451A03), sw: 3, glow: null, bg: null, rad: 0),
      (id: 'rl_indigo_pod', name: 'Podcast Indigo', sample: 'EPISODE 42', c1: const Color(0xFFE0E7FF), c2: null, stroke: Colors.transparent, sw: 0, glow: const Color(0xFF6366F1), bg: const Color(0xFF312E81), rad: 18),
    ];
    for (final d in reelDefs) {
      add(PsTextStylePreset(
        id: d.id, name: d.name, category: 'reels', sampleText: d.sample,
        fontHints: _boldFonts,
        textCase: (d.id == 'rl_pastel_sky' || d.id == 'rl_cream_cap') ? 'title' : 'upper',
        fontSize: 96, fontWeightVal: 800, letterSpacing: 1.4,
        textColor: d.c1, hasGradient: d.c2 != null, gradColor1: d.c1, gradColor2: d.c2 ?? d.c1,
        strokeColor: d.stroke, strokeWidth: d.sw,
        glowEnabled: d.glow != null, glowColor: d.glow ?? d.c1, glowBlur: 20, glowOpacity: 0.78, glowPasses: 2,
        dropShadowEnabled: true, dropShadowBlur: 14, dropShadowOffsetY: 7, dropShadowOpacity: 0.78,
        textHasBg: d.bg != null, textBgColor: d.bg ?? Colors.black, textBgOpacity: 0.90, textBgRadius: d.rad,
      ));
    }

    // =========================================================================
    // 10. PROMO, SALE & RETRO VINTAGE (16 Styles)
    // =========================================================================
    final proDefs = <({
      String id, String name, String sample, Color c1, Color? c2, Color stroke, double sw, Color? glow, Color? bg, double rad, bool italic
    })>[
      (id: 'pr_mega_sale', name: 'MEGA SALE Red', sample: 'MEGA SALE', c1: Colors.white, c2: const Color(0xFFFEF08A), stroke: const Color(0xFF7F1D1D), sw: 6, glow: null, bg: const Color(0xFFDC2626), rad: 14, italic: true),
      (id: 'pr_50_off', name: '50% OFF Yellow', sample: '50% OFF', c1: Colors.black, c2: null, stroke: Colors.transparent, sw: 0, glow: null, bg: const Color(0xFFFACC15), rad: 18, italic: true),
      (id: 'pr_flash_deal', name: 'Flash Deal Neon', sample: 'FLASH DEAL', c1: const Color(0xFFFEF08A), c2: const Color(0xFF22D3EE), stroke: const Color(0xFF0F172A), sw: 6, glow: const Color(0xFF22D3EE), bg: null, rad: 0, italic: true),
      (id: 'pr_black_friday', name: 'Black Friday Gold', sample: 'BLACK FRIDAY', c1: const Color(0xFFFDE047), c2: const Color(0xFFD97706), stroke: Colors.transparent, sw: 0, glow: const Color(0xFFF59E0B), bg: Colors.black, rad: 10, italic: false),
      (id: 'pr_new_arrival', name: 'New Arrival Cyan', sample: 'NEW ARRIVAL', c1: Colors.black, c2: null, stroke: Colors.transparent, sw: 0, glow: null, bg: const Color(0xFF22D3EE), rad: 22, italic: false),
      (id: 'pr_limited', name: 'Limited Stock', sample: 'LIMITED TIME', c1: Colors.white, c2: null, stroke: Colors.transparent, sw: 0, glow: null, bg: const Color(0xFFEA580C), rad: 12, italic: false),
      (id: 'pr_free_ship', name: 'Free Shipping', sample: 'FREE DELIVERY', c1: Colors.white, c2: null, stroke: Colors.transparent, sw: 0, glow: null, bg: const Color(0xFF16A34A), rad: 20, italic: false),
      (id: 'pr_retro_80s', name: 'Retro 80s Sunset', sample: 'RETRO WAVE', c1: const Color(0xFFFDE047), c2: const Color(0xFFDB2777), stroke: const Color(0xFF3B0764), sw: 6, glow: const Color(0xFFEC4899), bg: null, rad: 0, italic: true),
      (id: 'pr_vintage_70s', name: 'Vintage 70s Warm', sample: 'GROOVY 70s', c1: const Color(0xFFFDBA74), c2: const Color(0xFFB45309), stroke: const Color(0xFF431407), sw: 6, glow: null, bg: null, rad: 0, italic: false),
      (id: 'pr_comic_pop', name: 'Comic Pop Art', sample: 'BOOM!', c1: const Color(0xFFFDE047), c2: null, stroke: Colors.black, sw: 9, glow: null, bg: null, rad: 0, italic: true),
      (id: 'pr_coffee_chalk', name: 'Cafe Chalkboard', sample: 'Fresh Coffee', c1: const Color(0xFFFEF3C7), c2: null, stroke: const Color(0xFF292524), sw: 2, glow: null, bg: const Color(0xFF292524), rad: 14, italic: true),
      (id: 'pr_stamp_red', name: 'Approved Stamp', sample: 'BEST SELLER', c1: const Color(0xFFEF4444), c2: null, stroke: const Color(0xFF7F1D1D), sw: 3, glow: null, bg: const Color(0xFFFEF2F2), rad: 8, italic: false),
      (id: 'pr_summer_peach', name: 'Summer Peach', sample: 'SUMMER VIBES', c1: const Color(0xFFFFEDD5), c2: const Color(0xFFFB7185), stroke: const Color(0xFF881337), sw: 5, glow: const Color(0xFFFDA4AF), bg: null, rad: 0, italic: false),
      (id: 'pr_diner_neon', name: 'Neon Diner Pink', sample: 'OPEN 24/7', c1: const Color(0xFFFFF1F2), c2: const Color(0xFFF43F5E), stroke: const Color(0xFF9F1239), sw: 4, glow: const Color(0xFFFB7185), bg: null, rad: 0, italic: true),
      (id: 'pr_order_now', name: 'Order Now Badge', sample: 'ORDER NOW →', c1: Colors.white, c2: null, stroke: Colors.transparent, sw: 0, glow: const Color(0xFF10B981), bg: const Color(0xFF059669), rad: 28, italic: false),
      (id: 'pr_discount_vip', name: 'VIP Club Purple', sample: 'VIP OFFER', c1: const Color(0xFFFEF08A), c2: null, stroke: Colors.transparent, sw: 0, glow: const Color(0xFFA855F7), bg: const Color(0xFF581C87), rad: 16, italic: false),
    ];
    for (final d in proDefs) {
      add(PsTextStylePreset(
        id: d.id, name: d.name, category: 'promo', sampleText: d.sample,
        fontHints: d.id == 'pr_coffee_chalk' ? _serifFonts : _boldFonts,
        textCase: d.id == 'pr_coffee_chalk' ? 'title' : 'upper',
        fontSize: 102, fontWeightVal: 900, isItalic: d.italic, letterSpacing: 1.8,
        textColor: d.c1, hasGradient: d.c2 != null, gradColor1: d.c1, gradColor2: d.c2 ?? d.c1,
        strokeColor: d.stroke, strokeWidth: d.sw,
        glowEnabled: d.glow != null, glowColor: d.glow ?? d.c1, glowBlur: 22, glowOpacity: 0.80, glowPasses: 2,
        dropShadowEnabled: true, dropShadowBlur: 16, dropShadowOffsetX: 3, dropShadowOffsetY: 9, dropShadowOpacity: 0.82,
        textHasBg: d.bg != null, textBgColor: d.bg ?? Colors.black, textBgOpacity: 0.94, textBgRadius: d.rad,
      ));
    }

    return list;
  }
}
