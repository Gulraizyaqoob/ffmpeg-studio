import 'dart:convert';
import 'dart:math' as math;

/// One Islamic visual theme for 9:16 Quran videos.
class QuranTheme {
  final int index; // 1..50
  final String id;
  final String name;
  final String urduName;
  final String category;
  final String bgTop;
  final String bgMid;
  final String bgBot;
  final String accent;
  final String secondary;
  final String silhouette;
  final String textColor;
  final String transColor;
  final String style; // mosque, medina, makkah, dawn, dusk, geometric, lanterns, mihrab, minimal, nebula
  final bool isLight;

  const QuranTheme({
    required this.index,
    required this.id,
    required this.name,
    required this.urduName,
    required this.category,
    required this.bgTop,
    required this.bgMid,
    required this.bgBot,
    required this.accent,
    required this.secondary,
    required this.silhouette,
    this.textColor = '#FFFFFF',
    this.transColor = '#F4E3A1',
    required this.style,
    this.isLight = false,
  });
}

/// 50 handcrafted Islamic themes covering mosques, Medina, Makkah, Fajr, Maghrib,
/// geometric tilework, hanging lanterns (fanoos), grand mihrabs, and minimalist luxury.
const List<QuranTheme> kQuranThemes = [
  // 1-8: Night & Masjid Silhouettes
  QuranTheme(index: 1, id: 'starlit_mosque', name: 'Starlit Night Mosque', urduName: 'ستاروں بھری رات اور مسجد', category: 'Night', bgTop: '#041226', bgMid: '#0B3148', bgBot: '#14525A', accent: '#D4AF37', secondary: '#F4E3A1', silhouette: '#020A12', style: 'mosque'),
  QuranTheme(index: 2, id: 'medina_emerald', name: 'Medina Green Dome', urduName: 'گنبدِ خضرا مدینہ منورہ', category: 'Sacred', bgTop: '#021A12', bgMid: '#07402D', bgBot: '#0F6B4B', accent: '#E5C158', secondary: '#A7F3D0', silhouette: '#02120B', style: 'medina'),
  QuranTheme(index: 3, id: 'makkah_gold', name: 'Makkah Royal Onyx & Gold', urduName: 'مکہ مکرمہ سیاہ و سنہری', category: 'Sacred', bgTop: '#070709', bgMid: '#15120D', bgBot: '#241C0F', accent: '#EAB308', secondary: '#FEF08A', silhouette: '#040405', style: 'makkah'),
  QuranTheme(index: 4, id: 'istanbul_blue', name: 'Blue Mosque Istanbul', urduName: 'نیلی مسجد استنبول', category: 'Night', bgTop: '#050C24', bgMid: '#0F2557', bgBot: '#1D4ED8', accent: '#93C5FD', secondary: '#DBEAFE', silhouette: '#030816', style: 'mosque'),
  QuranTheme(index: 5, id: 'ramadan_crescent', name: 'Ramadan Crescent Night', urduName: 'رمضان ہلال شب', category: 'Night', bgTop: '#0B0A24', bgMid: '#1E1B4B', bgBot: '#312E81', accent: '#FBBF24', secondary: '#FDE68A', silhouette: '#060516', style: 'lanterns'),
  QuranTheme(index: 6, id: 'laylatul_qadr', name: 'Laylatul Qadr Aurora', urduName: 'شبِ قدر نورانی آسمان', category: 'Celestial', bgTop: '#03071E', bgMid: '#102A43', bgBot: '#0B525B', accent: '#5EEAD4', secondary: '#CCFBF1', silhouette: '#020410', style: 'nebula'),
  QuranTheme(index: 7, id: 'sapphire_minarets', name: 'Sapphire Minarets', urduName: 'نیلم مینار', category: 'Night', bgTop: '#071330', bgMid: '#0C2D57', bgBot: '#164E63', accent: '#38BDF8', secondary: '#BAE6FD', silhouette: '#040B1A', style: 'mosque'),
  QuranTheme(index: 8, id: 'desert_night', name: 'Arabian Desert Night', urduName: 'صحرا کی چاندنی رات', category: 'Night', bgTop: '#0D0B1E', bgMid: '#231942', bgBot: '#46335C', accent: '#F2C94C', secondary: '#FDE4A6', silhouette: '#0A0714', style: 'mosque'),

  // 9-16: Fajr, Dawn & Morning Light
  QuranTheme(index: 9, id: 'fajr_rose', name: 'Fajr Soft Dawn', urduName: 'فجر کی گلابی سحر', category: 'Dawn', bgTop: '#1A1333', bgMid: '#4A2545', bgBot: '#B55B6E', accent: '#FCD34D', secondary: '#FDE8E8', silhouette: '#140B1C', style: 'dawn'),
  QuranTheme(index: 10, id: 'golden_sunrise', name: 'Golden Sunrise Mihrab', urduName: 'سنہری طلوعِ آفتاب', category: 'Dawn', bgTop: '#241409', bgMid: '#6E3710', bgBot: '#C87D28', accent: '#FEF08A', secondary: '#FFF7D6', silhouette: '#1A0D04', style: 'dawn'),
  QuranTheme(index: 11, id: 'morning_mist', name: 'Morning Mist Domes', urduName: 'صبح کی دھند اور گنبد', category: 'Dawn', bgTop: '#102A43', bgMid: '#334E68', bgBot: '#627D98', accent: '#F6E05E', secondary: '#E2E8F0', silhouette: '#0B1D2E', style: 'dawn'),
  QuranTheme(index: 12, id: 'amber_sanctuary', name: 'Warm Amber Sanctuary', urduName: 'عنبرین نورانی محراب', category: 'Dawn', bgTop: '#291505', bgMid: '#5C2D0C', bgBot: '#9A4E16', accent: '#FBBF24', secondary: '#FDE68A', silhouette: '#170B02', style: 'mihrab'),
  QuranTheme(index: 13, id: 'noor_sunbeam', name: 'Noor Sunbeam Arch', urduName: 'نور کی کرنیں', category: 'Dawn', bgTop: '#0B192C', bgMid: '#1E3E62', bgBot: '#3C6E71', accent: '#F9E79F', secondary: '#FEF9E7', silhouette: '#07111F', style: 'dawn'),
  QuranTheme(index: 14, id: 'saffron_dawn', name: 'Saffron Desert Dawn', urduName: 'زعفرانی صبح', category: 'Dawn', bgTop: '#2D142C', bgMid: '#801336', bgBot: '#C72C41', accent: '#FDE047', secondary: '#FFE4E6', silhouette: '#1C0A1B', style: 'dawn'),
  QuranTheme(index: 15, id: 'courtyard_peach', name: 'Courtyard Peach Light', urduName: 'صحنِ مسجد کی صبح', category: 'Dawn', bgTop: '#2C1B2E', bgMid: '#6D3B47', bgBot: '#BA6B57', accent: '#FBE5B0', secondary: '#FFF1E6', silhouette: '#1B101C', style: 'mihrab'),
  QuranTheme(index: 16, id: 'pure_ivory_light', name: 'Pure Ivory Parchment', urduName: 'پاکیزہ ہاتھی دانت روشنی', category: 'Light', bgTop: '#FAF5E8', bgMid: '#F2E7CF', bgBot: '#E6D3B1', accent: '#9A6B1C', secondary: '#B78428', silhouette: '#C7AE82', textColor: '#1E1A14', transColor: '#4A3A20', style: 'geometric', isLight: true),

  // 17-24: Maghrib, Dusk & Royal Twilight
  QuranTheme(index: 17, id: 'maghrib_crimson', name: 'Maghrib Crimson Sunset', urduName: 'مغرب کا سرخی مائل غروب', category: 'Dusk', bgTop: '#160B1E', bgMid: '#4C142B', bgBot: '#9B2226', accent: '#F4A261', secondary: '#FFD6A5', silhouette: '#0F0614', style: 'dusk'),
  QuranTheme(index: 18, id: 'royal_purple', name: 'Royal Purple Twilight', urduName: 'شاہی بنفشی شام', category: 'Dusk', bgTop: '#120726', bgMid: '#2E1065', bgBot: '#581C87', accent: '#E9D5FF', secondary: '#F3E8FF', silhouette: '#0B0418', style: 'dusk'),
  QuranTheme(index: 19, id: 'terracotta_mosque', name: 'Terracotta Sunset', urduName: 'مٹیالا غروبِ آفتاب', category: 'Dusk', bgTop: '#1E110E', bgMid: '#5A2A20', bgBot: '#9E4730', accent: '#F6C97E', secondary: '#FDE2B8', silhouette: '#140B09', style: 'dusk'),
  QuranTheme(index: 20, id: 'velvet_plum', name: 'Velvet Plum Crescent', urduName: 'مخملی ارغوانی چاند', category: 'Dusk', bgTop: '#1A091B', bgMid: '#3D1540', bgBot: '#6B215C', accent: '#F4B6C2', secondary: '#FCE7F3', silhouette: '#110512', style: 'dusk'),
  QuranTheme(index: 21, id: 'medina_sunset', name: 'Medina Golden Dusk', urduName: 'شامِ مدینہ منورہ', category: 'Sacred', bgTop: '#0E1C1A', bgMid: '#1C4532', bgBot: '#7B5427', accent: '#F6D365', secondary: '#FEF3C7', silhouette: '#081210', style: 'medina'),
  QuranTheme(index: 22, id: 'copper_horizon', name: 'Copper Horizon', urduName: 'تانبے جیسا افق', category: 'Dusk', bgTop: '#18100C', bgMid: '#432818', bgBot: '#7F4F24', accent: '#DDA15E', secondary: '#FAEDCD', silhouette: '#100A07', style: 'dusk'),
  QuranTheme(index: 23, id: 'burgundy_lanterns', name: 'Deep Burgundy Lanterns', urduName: 'عنابی قندیلیں', category: 'Lanterns', bgTop: '#1A050B', bgMid: '#450A1B', bgBot: '#7F1D3A', accent: '#F59E0B', secondary: '#FDE68A', silhouette: '#100307', style: 'lanterns'),
  QuranTheme(index: 24, id: 'twilight_turquoise', name: 'Twilight Turquoise', urduName: 'فیروزی شفق', category: 'Dusk', bgTop: '#061A23', bgMid: '#0F4C5C', bgBot: '#1B7F79', accent: '#F2CC8F', secondary: '#FFF3D6', silhouette: '#041117', style: 'dusk'),

  // 25-32: Royal Islamic Geometric & Tilework
  QuranTheme(index: 25, id: 'andalusian_emerald', name: 'Andalusian Emerald Tile', urduName: 'اندلسی زمردی نقش و نگار', category: 'Geometric', bgTop: '#031914', bgMid: '#064E3B', bgBot: '#047857', accent: '#FCD34D', secondary: '#D1FAE5', silhouette: '#02120E', style: 'geometric'),
  QuranTheme(index: 26, id: 'moroccan_cobalt', name: 'Moroccan Cobalt & Gold', urduName: 'مراکشی نیلا اور سنہری', category: 'Geometric', bgTop: '#07133B', bgMid: '#1E3A8A', bgBot: '#1D4ED8', accent: '#FACC15', secondary: '#FEF9C3', silhouette: '#040B24', style: 'geometric'),
  QuranTheme(index: 27, id: 'persian_turquoise', name: 'Persian Turquoise Mandala', urduName: 'ایرانی فیروزی منڈالا', category: 'Geometric', bgTop: '#042129', bgMid: '#0E5A6D', bgBot: '#15829A', accent: '#F9D976', secondary: '#CFFAFE', silhouette: '#03161B', style: 'geometric'),
  QuranTheme(index: 28, id: 'damascus_ivory', name: 'Damascus Pearl & Gold', urduName: 'دمشقی موتی اور سونا', category: 'Light', bgTop: '#F8F6F0', bgMid: '#ECE6D8', bgBot: '#DED4BF', accent: '#8C6218', secondary: '#B0822D', silhouette: '#C4B699', textColor: '#1C1917', transColor: '#44403C', style: 'geometric', isLight: true),
  QuranTheme(index: 29, id: 'samarkand_azure', name: 'Samarkand Azure Dome', urduName: 'سمرقند کا نیلا گنبد', category: 'Geometric', bgTop: '#082032', bgMid: '#134074', bgBot: '#1E6091', accent: '#FFD166', secondary: '#E0F2FE', silhouette: '#051420', style: 'geometric'),
  QuranTheme(index: 30, id: 'ottoman_crimson', name: 'Ottoman Crimson & Gold', urduName: 'عثمانی سرخ و سنہری', category: 'Geometric', bgTop: '#1F060A', bgMid: '#590D22', bgBot: '#800F2F', accent: '#F7C948', secondary: '#FFE5EC', silhouette: '#140306', style: 'geometric'),
  QuranTheme(index: 31, id: 'jade_octagram', name: 'Jade Octagram Lattice', urduName: 'یشم ہشت پہلو جالی', category: 'Geometric', bgTop: '#061E1B', bgMid: '#114B46', bgBot: '#1E6F68', accent: '#E9C46A', secondary: '#CCFBF1', silhouette: '#041412', style: 'geometric'),
  QuranTheme(index: 32, id: 'champagne_arabesque', name: 'Royal Champagne Arabesque', urduName: 'شاہی شیمپین عربسک', category: 'Geometric', bgTop: '#1C1712', bgMid: '#3B3024', bgBot: '#5C4A36', accent: '#F3D08A', secondary: '#FBF1DA', silhouette: '#120E0B', style: 'geometric'),

  // 33-38: Hanging Fanoos (Lanterns) & Warm Glow
  QuranTheme(index: 33, id: 'golden_fanoos', name: 'Golden Ramadan Fanoos', urduName: 'سنہری رمضان فانوس', category: 'Lanterns', bgTop: '#0A0E1A', bgMid: '#16213E', bgBot: '#1F345C', accent: '#F5B041', secondary: '#FDEBD0', silhouette: '#060811', style: 'lanterns'),
  QuranTheme(index: 34, id: 'emerald_lanterns', name: 'Emerald Hanging Lanterns', urduName: 'سبز لٹکتی قندیلیں', category: 'Lanterns', bgTop: '#031712', bgMid: '#0A3B2E', bgBot: '#145946', accent: '#F4D03F', secondary: '#D5F5E3', silhouette: '#020F0C', style: 'lanterns'),
  QuranTheme(index: 35, id: 'ruby_lanterns', name: 'Ruby Velvet Lanterns', urduName: 'یاقوتی فانوس', category: 'Lanterns', bgTop: '#1B0710', bgMid: '#4A102A', bgBot: '#731942', accent: '#FBBF24', secondary: '#FCE7F3', silhouette: '#110409', style: 'lanterns'),
  QuranTheme(index: 36, id: 'sapphire_lanterns', name: 'Sapphire Glow Lanterns', urduName: 'نیلم روشن قندیلیں', category: 'Lanterns', bgTop: '#051029', bgMid: '#0D2659', bgBot: '#1A438A', accent: '#FCD34D', secondary: '#DBEAFE', silhouette: '#030A1A', style: 'lanterns'),
  QuranTheme(index: 37, id: 'amber_candlelight', name: 'Amber Candlelit Arch', urduName: 'چراغوں کی گرم روشنی', category: 'Lanterns', bgTop: '#1A0F05', bgMid: '#3E2209', bgBot: '#6B3A0E', accent: '#FDE047', secondary: '#FEF3C7', silhouette: '#100903', style: 'lanterns'),
  QuranTheme(index: 38, id: 'starlight_lanterns', name: 'Midnight Starlight Lanterns', urduName: 'آدھی رات کی ستارہ قندیلیں', category: 'Lanterns', bgTop: '#090D16', bgMid: '#1B2438', bgBot: '#2E3B59', accent: '#E2C07D', secondary: '#F1F5F9', silhouette: '#05080F', style: 'lanterns'),

  // 39-44: Grand Islamic Mihrab & Archways
  QuranTheme(index: 39, id: 'marble_mihrab', name: 'Grand White Marble Mihrab', urduName: 'سفید سنگِ مرمر محراب', category: 'Light', bgTop: '#F4F6F8', bgMid: '#E6EBF0', bgBot: '#D4DCE4', accent: '#B0822D', secondary: '#0F766E', silhouette: '#B8C4D0', textColor: '#0F172A', transColor: '#334155', style: 'mihrab', isLight: true),
  QuranTheme(index: 40, id: 'obsidian_arch', name: 'Obsidian & Gold Archway', urduName: 'سیاہ اور سنہری شاہی محراب', category: 'Mihrab', bgTop: '#050507', bgMid: '#121218', bgBot: '#1F1B14', accent: '#D4AF37', secondary: '#FDE68A', silhouette: '#030304', style: 'mihrab'),
  QuranTheme(index: 41, id: 'forest_arch', name: 'Deep Forest Green Arch', urduName: 'گہرا سبز محراب', category: 'Mihrab', bgTop: '#03150E', bgMid: '#0A3323', bgBot: '#14532D', accent: '#EAB308', secondary: '#DCFCE7', silhouette: '#020D08', style: 'mihrab'),
  QuranTheme(index: 42, id: 'royal_teal_arch', name: 'Royal Teal Courtyard Arch', urduName: 'شاہی فیروزی محراب', category: 'Mihrab', bgTop: '#041C24', bgMid: '#0B4354', bgBot: '#115E59', accent: '#F4D06F', secondary: '#CCFBF1', silhouette: '#021218', style: 'mihrab'),
  QuranTheme(index: 43, id: 'desert_sand_arch', name: 'Warm Desert Sand Arch', urduName: 'ریتلا سنہری محراب', category: 'Mihrab', bgTop: '#24190E', bgMid: '#4A3520', bgBot: '#7A5936', accent: '#FBE094', secondary: '#FFF7E0', silhouette: '#171008', style: 'mihrab'),
  QuranTheme(index: 44, id: 'indigo_arch', name: 'Celestial Indigo Arch', urduName: 'آسمانی نیلگوں محراب', category: 'Mihrab', bgTop: '#0A0D2E', bgMid: '#1D2463', bgBot: '#312E81', accent: '#C4B5FD', secondary: '#EDE9FE', silhouette: '#06081E', style: 'mihrab'),

  // 45-50: Minimalist Luxury & Celestial Serenity
  QuranTheme(index: 45, id: 'minimal_onyx', name: 'Minimalist Black & Gold', urduName: 'سادہ سیاہ اور سنہری', category: 'Minimal', bgTop: '#060608', bgMid: '#0E0E12', bgBot: '#17171E', accent: '#D4AF37', secondary: '#F3E5AB', silhouette: '#030304', style: 'minimal'),
  QuranTheme(index: 46, id: 'minimal_cream', name: 'Minimalist Soft Cream', urduName: 'سادہ کریم پیج', category: 'Light', bgTop: '#FDFBF7', bgMid: '#F6F0E4', bgBot: '#ECE2CE', accent: '#8A6320', secondary: '#A67C32', silhouette: '#D6C8AE', textColor: '#1C1917', transColor: '#57534E', style: 'minimal', isLight: true),
  QuranTheme(index: 47, id: 'deep_ocean', name: 'Deep Ocean Serenity', urduName: 'گہرا سمندری سکون', category: 'Celestial', bgTop: '#02111B', bgMid: '#062C43', bgBot: '#0B4F6C', accent: '#7DD3FC', secondary: '#E0F2FE', silhouette: '#010A11', style: 'nebula'),
  QuranTheme(index: 48, id: 'cosmic_nebula', name: 'Cosmic Starlight Nebula', urduName: 'کہکشاں اور ستارے', category: 'Celestial', bgTop: '#050314', bgMid: '#180B3B', bgBot: '#2D1458', accent: '#F472B6', secondary: '#FCE7F3', silhouette: '#03020A', style: 'nebula'),
  QuranTheme(index: 49, id: 'soft_sage', name: 'Soft Sage Tranquility', urduName: 'ہلکا سبز سکون', category: 'Minimal', bgTop: '#0F1F1B', bgMid: '#1F3B33', bgBot: '#32594E', accent: '#E2D4A6', secondary: '#ECFDF5', silhouette: '#091411', style: 'minimal'),
  QuranTheme(index: 50, id: 'silver_moonlight', name: 'Silver Moonlight Minimal', urduName: 'چاندی جیسی چاندنی', category: 'Minimal', bgTop: '#0B1120', bgMid: '#1E293B', bgBot: '#334155', accent: '#E2E8F0', secondary: '#CBD5E1', silhouette: '#070B14', style: 'minimal'),
];

/// Verified Quran reciter audio editions on api.alquran.cloud.
const Map<String, ({String name, String urduName})> kQuranReciters = {
  'ar.alafasy': (name: 'Mishary Rashid Alafasy', urduName: 'مشارى راشد العفاسی'),
  'ar.abdulbasitmurattal': (name: 'Abdul Basit (Murattal)', urduName: 'قاری عبدالباسط (مرتل)'),
  'ar.abdulsamad': (name: 'Abdul Basit (Mujawwad)', urduName: 'قاری عبدالباسط (مجود)'),
  'ar.abdurrahmaansudais': (name: 'Abdur-Rahman As-Sudais', urduName: 'شیخ عبدالرحمن السدیس'),
  'ar.saoodshuraym': (name: 'Saud Al-Shuraim', urduName: 'شیخ سعود الشریم'),
  'ar.husary': (name: 'Mahmoud Khalil Al-Husary', urduName: 'شیخ محمود خلیل الحصری'),
  'ar.minshawi': (name: 'Mohamed Siddiq Al-Minshawi', urduName: 'شیخ محمد صدیق المنشاوی'),
  'ar.mahermuaiqly': (name: 'Maher Al Muaiqly', urduName: 'شیخ ماہر المعیقلی'),
  'ar.ahmedajamy': (name: 'Ahmed ibn Ali al-Ajmy', urduName: 'شیخ احمد العجمی'),
  'ar.hudhaify': (name: 'Ali Al-Hudhaify', urduName: 'شیخ علی الحذیفی'),
  'ar.shaatree': (name: 'Abu Bakr Al-Shatri', urduName: 'شیخ ابوبکر الشاطری'),
  'ar.parhizgar': (name: 'Shahriar Parhizgar', urduName: 'قاری شہریار پرہیزگار'),
};

/// Verified Quran translation editions on api.alquran.cloud.
const Map<String, ({String name, String urduName, bool isRtl})> kQuranTranslations = {
  'ur.jalandhry': (name: 'Fateh Muhammad Jalandhry (Urdu)', urduName: 'فتح محمد جالندھری', isRtl: true),
  'ur.kanzuliman': (name: 'Kanzul Iman - Ahmad Raza Khan (Urdu)', urduName: 'کنز الایمان (احمد رضا خان)', isRtl: true),
  'ur.maududi': (name: 'Abul A\'ala Maududi (Urdu)', urduName: 'تفہیم القرآن (مولانا مودودی)', isRtl: true),
  'ur.junagarhi': (name: 'Muhammad Junagarhi (Urdu)', urduName: 'مولانا محمد جوناگڑھی', isRtl: true),
  'ur.qadri': (name: 'Tahir ul Qadri (Urdu)', urduName: 'عرفان القرآن (طاہر القادری)', isRtl: true),
  'ur.ahmedali': (name: 'Ahmed Ali (Urdu)', urduName: 'احمد علی', isRtl: true),
  'ur.najafi': (name: 'Muhammad Hussain Najafi (Urdu)', urduName: 'محمد حسین نجفی', isRtl: true),
  'ur.jawadi': (name: 'Syed Zeeshan Haider Jawadi (Urdu)', urduName: 'علامہ ذیشان حیدر جوادی', isRtl: true),
  'en.sahih': (name: 'Sahih International (English)', urduName: 'انگلش (صحیح انٹرنیشنل)', isRtl: false),
  'en.pickthall': (name: 'Pickthall (English)', urduName: 'انگلش (پکتھال)', isRtl: false),
};

/// Resolves theme by index (1..50), id, English/Urdu keyword, or "random".
QuranTheme resolveQuranTheme(dynamic spec) {
  if (spec == null) return kQuranThemes.first;
  if (spec is num) {
    final i = spec.toInt();
    if (i >= 1 && i <= kQuranThemes.length) return kQuranThemes[i - 1];
    return kQuranThemes[i.abs() % kQuranThemes.length];
  }
  final s = '$spec'.trim().toLowerCase();
  if (s.isEmpty) return kQuranThemes.first;
  if (s == 'random' || s == 'بے ترتیب' || s == 'کوئی بھی') {
    return kQuranThemes[math.Random().nextInt(kQuranThemes.length)];
  }
  final asInt = int.tryParse(s);
  if (asInt != null && asInt >= 1 && asInt <= kQuranThemes.length) {
    return kQuranThemes[asInt - 1];
  }
  // Exact id match
  for (final t in kQuranThemes) {
    if (t.id == s) return t;
  }
  // Fuzzy English / Urdu keyword match
  for (final t in kQuranThemes) {
    if (t.name.toLowerCase().contains(s) ||
        t.urduName.contains(s) ||
        t.category.toLowerCase() == s ||
        t.style == s) {
      return t;
    }
  }
  // Common Urdu color/mood shortcuts
  if (s.contains('مدینہ') || s.contains('سبز')) return kQuranThemes[1]; // Medina Emerald
  if (s.contains('مکہ') || s.contains('کعبہ') || s.contains('سیاہ')) return kQuranThemes[2]; // Makkah Gold
  if (s.contains('فجر') || s.contains('صبح')) return kQuranThemes[8]; // Fajr Rose
  if (s.contains('مغرب') || s.contains('غروب')) return kQuranThemes[16]; // Maghrib Crimson
  if (s.contains('فانوس') || s.contains('قندیل') || s.contains('رمضان')) return kQuranThemes[32]; // Golden Fanoos
  if (s.contains('محراب')) return kQuranThemes[39]; // Obsidian Arch
  if (s.contains('سفید') || s.contains('مرمر') || s.contains('کریم')) return kQuranThemes[38]; // Marble Mihrab
  if (s.contains('سادہ') || s.contains('منیمل')) return kQuranThemes[44]; // Minimal Onyx
  if (s.contains('نیلا')) return kQuranThemes[3]; // Blue Mosque
  if (s.contains('سنہری')) return kQuranThemes[9]; // Golden Sunrise
  return kQuranThemes.first;
}

/// Resolves reciter by edition code, English name, or Urdu name.
String resolveQuranReciter(dynamic spec) {
  final s = '${spec ?? ''}'.trim().toLowerCase();
  if (s.isEmpty) return 'ar.alafasy';
  if (kQuranReciters.containsKey(s)) return s;
  for (final e in kQuranReciters.entries) {
    if (e.value.name.toLowerCase().contains(s) || e.value.urduName.contains(s)) {
      return e.key;
    }
  }
  if (s.contains('sudais') || s.contains('سدیس')) return 'ar.abdurrahmaansudais';
  if (s.contains('basit') || s.contains('باسط')) {
    return (s.contains('mujawwad') || s.contains('مجود'))
        ? 'ar.abdulsamad'
        : 'ar.abdulbasitmurattal';
  }
  if (s.contains('shuraim') || s.contains('شریم')) return 'ar.saoodshuraym';
  if (s.contains('husary') || s.contains('حصری')) return 'ar.husary';
  if (s.contains('minshawi') || s.contains('منشاوی')) return 'ar.minshawi';
  if (s.contains('maher') || s.contains('ماہر')) return 'ar.mahermuaiqly';
  if (s.contains('ajmy') || s.contains('عجمی')) return 'ar.ahmedajamy';
  if (s.contains('hudhaify') || s.contains('حذیفی')) return 'ar.hudhaify';
  if (s.contains('shatri') || s.contains('شاطری')) return 'ar.shaatree';
  if (s.contains('parhizgar') || s.contains('پرہیزگار')) return 'ar.parhizgar';
  return 'ar.alafasy';
}

/// Resolves translation by edition code, English name, or Urdu scholar name.
String resolveQuranTranslation(dynamic spec) {
  final s = '${spec ?? ''}'.trim().toLowerCase();
  if (s.isEmpty) return 'ur.jalandhry';
  if (kQuranTranslations.containsKey(s)) return s;
  for (final e in kQuranTranslations.entries) {
    if (e.value.name.toLowerCase().contains(s) || e.value.urduName.contains(s)) {
      return e.key;
    }
  }
  if (s.contains('kanz') || s.contains('کنز') || s.contains('احمد رضا')) return 'ur.kanzuliman';
  if (s.contains('maududi') || s.contains('مودودی') || s.contains('تفہیم')) return 'ur.maududi';
  if (s.contains('junagarhi') || s.contains('جوناگڑھی')) return 'ur.junagarhi';
  if (s.contains('qadri') || s.contains('قادری') || s.contains('عرفان')) return 'ur.qadri';
  if (s.contains('ahmed') || s.contains('احمد علی')) return 'ur.ahmedali';
  if (s.contains('najafi') || s.contains('نجفی')) return 'ur.najafi';
  if (s.contains('jawadi') || s.contains('جوادی')) return 'ur.jawadi';
  if (s.contains('pickthall') || s.contains('پکتھال')) return 'en.pickthall';
  if (s.contains('english') || s.contains('en') || s.contains('انگلش')) return 'en.sahih';
  return 'ur.jalandhry';
}

/// Compact human-readable catalog for the agent to show the user.
String formatQuranOptionsCatalog() {
  final b = StringBuffer();
  b.writeln('=== 50 Islamic Themes (theme: 1..50 or id/name or "random") ===');
  for (final t in kQuranThemes) {
    b.writeln('${t.index}. ${t.id} — ${t.urduName} (${t.name}) [${t.category}]');
  }
  b.writeln('\n=== 12 Reciters (reciter) ===');
  kQuranReciters.forEach((k, v) => b.writeln('- $k: ${v.urduName} (${v.name})'));
  b.writeln('\n=== 10 Translations (translation) ===');
  kQuranTranslations.forEach((k, v) => b.writeln('- $k: ${v.urduName} (${v.name})'));
  return b.toString();
}

String _svgMinaret(int x, {int topY = 1480, int w = 48}) {
  final mid = x + (w ~/ 2);
  return '<rect x="$x" y="$topY" width="$w" height="${1920 - topY}"/>'
      '<rect x="${x - 6}" y="${topY + 40}" width="${w + 12}" height="14" rx="4"/>'
      '<path d="M${x - 4} $topY L$mid ${topY - 95} L${x + w + 4} $topY Z"/>';
}

String _svgStars(int count, String color, int seed) {
  final sb = StringBuffer();
  for (var i = 0; i < count; i++) {
    final cx = ((i * 397 + seed * 73) % 1040) + 20;
    final cy = ((i * 211 + seed * 41) % 1250) + 20;
    final r = 1.0 + (i % 3) * 0.9;
    final op = (0.25 + ((i * 19) % 60) / 100.0).toStringAsFixed(2);
    sb.write('<circle class="star" cx="$cx" cy="$cy" r="$r" fill="$color" opacity="$op"/>');
  }
  return sb.toString();
}

String _svgGeometricLattice(String stroke, double opacity) {
  return '''
<defs>
  <pattern id="islamicGeo" width="180" height="180" patternUnits="userSpaceOnUse">
    <g fill="none" stroke="$stroke" stroke-width="1.5" opacity="$opacity">
      <polygon points="90,10 112,68 170,90 112,112 90,170 68,112 10,90 68,68"/>
      <polygon points="90,28 134,46 152,90 134,134 90,152 46,134 28,90 46,46"/>
      <circle cx="90" cy="90" r="24"/>
      <line x1="0" y1="0" x2="180" y2="180" opacity="0.35"/>
      <line x1="180" y1="0" x2="0" y2="180" opacity="0.35"/>
    </g>
  </pattern>
</defs>
<rect width="1080" height="1920" fill="url(#islamicGeo)"/>''';
}

String _svgLantern(int cx, int chainLen, String accent, String glow, double scale) {
  final y = chainLen;
  return '''
<g class="lantern" transform="translate($cx,$y) scale($scale)">
  <line x1="0" y1="${-chainLen - 40}" x2="0" y2="0" stroke="$accent" stroke-width="3" opacity="0.8"/>
  <circle cx="0" cy="70" r="95" fill="$glow" opacity="0.16"/>
  <path d="M-14 0 L14 0 L24 22 L-24 22 Z" fill="$accent"/>
  <path d="M-28 22 Q-38 70 -20 118 L20 118 Q38 70 28 22 Z" fill="rgba(255,245,200,0.22)" stroke="$accent" stroke-width="3"/>
  <path d="M-10 34 Q0 72 0 106 Q0 72 10 34" fill="$glow" opacity="0.75"/>
  <path d="M-20 118 L20 118 L10 138 L-10 138 Z" fill="$accent"/>
  <circle cx="0" cy="148" r="7" fill="$accent"/>
</g>''';
}

String _buildThemeArtwork(QuranTheme t) {
  final seed = t.index;
  final starColor = t.isLight ? t.accent : '#FFFFFF';
  switch (t.style) {
    case 'medina':
      return '''
${_svgStars(65, starColor, seed)}
${_svgGeometricLattice(t.accent, 0.08)}
<circle class="glow" cx="540" cy="1460" r="460" fill="${t.accent}" opacity="0.14"/>
<circle cx="885" cy="180" r="62" fill="${t.secondary}"/><circle cx="912" cy="162" r="56" fill="${t.bgTop}"/>
<g fill="${t.silhouette}">
  <rect y="1760" width="1080" height="160"/>
  <!-- Iconic Green Dome Silhouette with golden highlight -->
  <path d="M270 1760 V1650 C270 1510 420 1445 540 1345 C660 1445 810 1510 810 1650 V1760 Z" fill="#0F6B4B" stroke="${t.accent}" stroke-width="3"/>
  <path d="M540 1345 V1275" stroke="${t.accent}" stroke-width="6"/>
  <circle cx="540" cy="1265" r="14" fill="${t.accent}"/>
  <path d="M90 1760 C90 1650 180 1615 220 1585 C260 1615 340 1650 340 1760 Z"/>
  <path d="M740 1760 C740 1650 820 1615 860 1585 C900 1615 990 1650 990 1760 Z"/>
  ${_svgMinaret(35, topY: 1410)}${_svgMinaret(995, topY: 1410)}
</g>''';

    case 'makkah':
      return '''
${_svgStars(55, t.accent, seed)}
${_svgGeometricLattice(t.accent, 0.14)}
<circle class="glow" cx="540" cy="960" r="520" fill="${t.accent}" opacity="0.09"/>
<!-- Ornate Kiswah-inspired horizontal gold calligraphy bands -->
<rect x="0" y="130" width="1080" height="8" fill="${t.accent}" opacity="0.75"/>
<rect x="0" y="150" width="1080" height="3" fill="${t.accent}" opacity="0.45"/>
<rect x="0" y="1760" width="1080" height="3" fill="${t.accent}" opacity="0.45"/>
<rect x="0" y="1775" width="1080" height="8" fill="${t.accent}" opacity="0.75"/>
<!-- Twin golden corner medallions -->
<g fill="none" stroke="${t.accent}" stroke-width="2.5" opacity="0.65">
  <polygon points="540,70 570,115 540,160 510,115"/>
  <polygon points="540,1740 570,1785 540,1830 510,1785"/>
</g>''';

    case 'dawn':
      return '''
${_svgStars(35, starColor, seed)}
<circle class="glow" cx="540" cy="1580" r="520" fill="${t.accent}" opacity="0.22"/>
<circle class="glow" cx="540" cy="1580" r="280" fill="${t.secondary}" opacity="0.28"/>
<!-- Soft sunbeam rays -->
<g stroke="${t.secondary}" stroke-width="3" opacity="0.14">
  <line x1="540" y1="1580" x2="80" y2="200"/>
  <line x1="540" y1="1580" x2="320" y2="80"/>
  <line x1="540" y1="1580" x2="540" y2="40"/>
  <line x1="540" y1="1580" x2="760" y2="80"/>
  <line x1="540" y1="1580" x2="1000" y2="200"/>
</g>
<g fill="${t.silhouette}">
  <rect y="1770" width="1080" height="150"/>
  <path d="M290 1770 V1665 C290 1560 430 1520 540 1425 C650 1520 790 1560 790 1665 V1770 Z"/>
  ${_svgMinaret(55, topY: 1500)}${_svgMinaret(977, topY: 1500)}
</g>''';

    case 'dusk':
      return '''
${_svgStars(50, starColor, seed)}
<circle class="glow" cx="540" cy="1480" r="440" fill="${t.accent}" opacity="0.18"/>
<circle cx="190" cy="210" r="58" fill="${t.secondary}"/><circle cx="216" cy="192" r="52" fill="${t.bgTop}"/>
<g fill="${t.silhouette}">
  <rect y="1760" width="1080" height="160"/>
  <path d="M260 1760 V1660 C260 1550 420 1510 540 1410 C660 1510 820 1550 820 1660 V1760 Z"/>
  <path d="M60 1760 C60 1650 150 1615 190 1585 C230 1615 310 1650 310 1760 Z"/>
  <path d="M770 1760 C770 1650 850 1615 890 1585 C930 1615 1020 1650 1020 1760 Z"/>
  ${_svgMinaret(20, topY: 1470)}${_svgMinaret(1010, topY: 1470)}
</g>''';

    case 'geometric':
      return '''
${_svgGeometricLattice(t.accent, t.isLight ? 0.22 : 0.16)}
<circle class="glow" cx="540" cy="960" r="480" fill="${t.accent}" opacity="${t.isLight ? '0.07' : '0.10'}"/>
<g fill="none" stroke="${t.accent}" stroke-width="3" opacity="0.55">
  <rect x="34" y="34" width="1012" height="1852" rx="32"/>
  <rect x="52" y="52" width="976" height="1816" rx="24" stroke-dasharray="10 8" opacity="0.7"/>
</g>''';

    case 'lanterns':
      return '''
${_svgStars(65, starColor, seed)}
${_svgGeometricLattice(t.accent, 0.07)}
${_svgLantern(160, 140, t.accent, t.secondary, 0.95)}
${_svgLantern(330, 80, t.accent, t.secondary, 0.72)}
${_svgLantern(750, 95, t.accent, t.secondary, 0.72)}
${_svgLantern(920, 150, t.accent, t.secondary, 0.95)}
<circle cx="540" cy="175" r="54" fill="${t.secondary}"/><circle cx="564" cy="160" r="48" fill="${t.bgTop}"/>
<g fill="${t.silhouette}">
  <rect y="1790" width="1080" height="130"/>
  <path d="M320 1790 V1700 C320 1605 445 1570 540 1495 C635 1570 760 1605 760 1700 V1790 Z"/>
</g>''';

    case 'mihrab':
      return '''
${_svgGeometricLattice(t.accent, t.isLight ? 0.15 : 0.10)}
<circle class="glow" cx="540" cy="920" r="500" fill="${t.accent}" opacity="${t.isLight ? '0.08' : '0.12'}"/>
<!-- Grand Pointed Islamic Arch (Mihrab) Framing the Center -->
<g fill="none" stroke="${t.accent}">
  <path d="M90 1790 V580 C90 310 340 200 540 105 C740 200 990 310 990 580 V1790 Z" stroke-width="5" opacity="0.85"/>
  <path d="M118 1765 V595 C118 345 352 240 540 148 C728 240 962 345 962 595 V1765 Z" stroke-width="2" opacity="0.5"/>
</g>
<circle cx="540" cy="215" r="14" fill="${t.accent}" opacity="0.85"/>''';

    case 'nebula':
      return '''
${_svgStars(110, starColor, seed)}
<circle class="glow" cx="260" cy="480" r="380" fill="${t.accent}" opacity="0.16"/>
<circle class="glow" cx="840" cy="1380" r="420" fill="${t.secondary}" opacity="0.14"/>
<circle cx="860" cy="195" r="64" fill="${t.secondary}"/><circle cx="888" cy="175" r="58" fill="${t.bgTop}"/>
<g fill="${t.silhouette}" opacity="0.85">
  <rect y="1790" width="1080" height="130"/>
  <path d="M310 1790 V1700 C310 1605 445 1570 540 1495 C635 1570 770 1605 770 1700 V1790 Z"/>
</g>''';

    case 'minimal':
      return '''
<circle class="glow" cx="540" cy="960" r="540" fill="${t.accent}" opacity="${t.isLight ? '0.06' : '0.08'}"/>
<g fill="none" stroke="${t.accent}">
  <rect x="48" y="48" width="984" height="1824" rx="28" stroke-width="2.5" opacity="0.55"/>
  <line x1="260" y1="210" x2="820" y2="210" stroke-width="2" opacity="0.55"/>
  <line x1="260" y1="1710" x2="820" y2="1710" stroke-width="2" opacity="0.55"/>
  <polygon points="540,192 558,210 540,228 522,210" fill="${t.accent}" opacity="0.8"/>
  <polygon points="540,1692 558,1710 540,1728 522,1710" fill="${t.accent}" opacity="0.8"/>
</g>''';

    case 'mosque':
    default:
      return '''
${_svgStars(80, starColor, seed)}
<circle class="glow" cx="540" cy="1450" r="400" fill="${t.accent}" opacity="0.12"/>
<circle cx="880" cy="175" r="68" fill="${t.secondary}"/><circle cx="908" cy="155" r="62" fill="${t.bgTop}"/>
<g fill="${t.silhouette}">
  <rect y="1760" width="1080" height="160"/>
  <path d="M300 1760 V1660 C300 1560 440 1530 540 1430 C640 1530 780 1560 780 1660 V1760 Z"/>
  <path d="M90 1760 C90 1650 180 1620 210 1590 C240 1620 330 1650 330 1760 Z"/>
  <path d="M750 1760 C750 1650 840 1620 870 1590 C900 1620 990 1650 990 1760 Z"/>
  ${_svgMinaret(30, topY: 1500)}${_svgMinaret(1002, topY: 1500)}
</g>''';
  }
}

/// Full-screen 9:16 HyperFrames page for Quran videos.
/// When [showText] is false (default for C1 editable captions workflow),
/// it renders the stunning animated Islamic background + ornamental frame cleanly
/// so the user's editable C1 captions sit inside it and can be edited anytime!
String buildQuranHtml(
  String arabic,
  String translation,
  double seconds, {
  QuranTheme? theme,
  bool showText = true,
  String? badge,
}) {
  final t = theme ?? kQuranThemes.first;
  const esc = HtmlEscape(HtmlEscapeMode.element);
  final safeDur = seconds < 1.5 ? 1.5 : seconds;
  final arSize = arabic.length < 60
      ? 106
      : arabic.length < 160
          ? 78
          : arabic.length < 340
              ? 58
              : 44;
  final trSize = (arSize * 0.58).round().clamp(34, 60);
  final boxBg = t.isLight ? 'rgba(255,255,255,0.68)' : 'rgba(0,0,0,0.36)';
  final art = _buildThemeArtwork(t);
  final badgeHtml = (badge != null && badge.trim().isNotEmpty && showText)
      ? '<div class="badge">${esc.convert(badge.trim())}</div>'
      : '';
  final innerBox = showText
      ? '<div class="box"><div class="ar">${esc.convert(arabic)}</div><div class="line"></div><div class="ur">${esc.convert(translation)}</div></div>'
      : '<div class="box box-frame"></div>';

  return '''<!doctype html><html><head><meta charset="utf-8">
<style>
html,body{margin:0;width:1080px;height:1920px;overflow:hidden}
.stage{position:relative;width:1080px;height:1920px;background:linear-gradient(180deg,${t.bgTop} 0%,${t.bgMid} 58%,${t.bgBot} 100%)}
svg{position:absolute;left:0;top:0}
.badge{position:absolute;top:220px;left:50%;transform:translateX(-50%);padding:12px 36px;border-radius:999px;border:2px solid ${t.accent};background:$boxBg;color:${t.accent};font:34px/1.5 'Jameel Noori Nastaleeq','Noto Nastaliq Urdu','Segoe UI',sans-serif;direction:rtl;white-space:nowrap}
.box{position:absolute;left:70px;right:70px;top:330px;height:1020px;display:flex;flex-direction:column;justify-content:center;text-align:center;direction:rtl;border:3px solid ${t.accent};border-radius:42px;background:$boxBg;padding:36px;box-sizing:border-box;box-shadow:0 0 60px rgba(0,0,0,0.28)}
.box-frame{border-width:2.5px;background:${t.isLight ? 'rgba(255,255,255,0.42)' : 'rgba(0,0,0,0.28)'}}
.ar{font:${arSize}px/1.95 'Amiri Quran','Scheherazade New','Traditional Arabic',serif;color:${t.textColor}}
.line{height:3px;background:linear-gradient(90deg,transparent,${t.accent},transparent);margin:28px 120px}
.ur{font:${trSize}px/2.0 'Jameel Noori Nastaleeq','Noto Nastaliq Urdu','Urdu Typesetting','Segoe UI',serif;color:${t.transColor}}
</style></head><body>
<div class="stage" data-composition-id="main" data-start="0" data-duration="$safeDur" data-width="1080" data-height="1920" data-fps="30">
<svg width="1080" height="1920" viewBox="0 0 1080 1920">$art</svg>
$badgeHtml
$innerBox
</div>
<script src="https://cdnjs.cloudflare.com/ajax/libs/gsap/3.12.5/gsap.min.js"></script>
<script>
const tl = gsap.timeline({paused: true});
tl.from('.box', {opacity: 0, y: 30, duration: 0.9, ease: 'power2.out'}, 0);
tl.to('.glow', {scale: 1.08, opacity: 0.26, transformOrigin: 'center center', duration: ${safeDur / 2}, yoyo: true, repeat: 1, ease: 'sine.inOut'}, 0);
tl.to('.lantern', {rotation: 2.5, transformOrigin: 'top center', duration: 2.8, yoyo: true, repeat: ${math.max(1, (safeDur / 2.8).ceil())}, ease: 'sine.inOut'}, 0);
tl.to('.star', {opacity: 0.9, stagger: {each: 0.08, from: 'random'}, duration: 1.8, yoyo: true, repeat: ${math.max(1, (safeDur / 2.0).ceil())}, ease: 'sine.inOut'}, 0);
tl.to({}, {duration: $safeDur}, 0);
window.__timelines = window.__timelines || {};
window.__timelines['main'] = tl;
</script></body></html>''';
}
