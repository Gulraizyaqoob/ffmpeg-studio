import 'package:flutter/material.dart';

/// Pro Video Effect Preset for FFmpeg Studio Video Tab, 60fps Live Preview & FFmpeg Export!
class VideoEffectPreset {
  final String id;
  final String name;
  final String subtitle;
  final String category; // 'film' | 'glow' | 'glitch' | 'lens' | 'artistic' | 'atmosphere'
  final IconData icon;
  final Color swatch1;
  final Color swatch2;

  // Color matrix parameters (interpolated by intensity 0..1)
  final double brightness; // -0.4 .. +0.4
  final double contrast; // 0.6 .. 1.6 (1.0 = neutral)
  final double saturation; // 0.0 .. 2.0 (1.0 = neutral)
  final double warmth; // -1.0 .. +1.0
  final double tintGreen; // -1.0 .. +1.0 (green/magenta tint)
  final bool invertColors;
  final String duotoneMode; // 'none' | 'noir' | 'nvg' | 'thermal' | 'cyber' | 'gold' | 'teal_orange' | 'horror'

  // Optical / Overlay parameters (scaled by intensity 0..1)
  final double grain; // 0..1
  final double vignette; // 0..1
  final double glow; // 0..1
  final Color glowColor;
  final double rgbSplit; // 0..1
  final double scanlines; // 0..1
  final double glitchBars; // 0..1
  final double lightLeak; // 0..1
  final Color lightLeakColor;
  final double anamorphicFlare; // 0..1
  final double shake; // 0..1
  final double blurAll; // 0..1
  final double tiltShift; // 0..1
  final double edgeBlur; // 0..1
  final double sharpen; // 0..1
  final bool sketchEdges;

  const VideoEffectPreset({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.category,
    required this.icon,
    required this.swatch1,
    required this.swatch2,
    this.brightness = 0.0,
    this.contrast = 1.0,
    this.saturation = 1.0,
    this.warmth = 0.0,
    this.tintGreen = 0.0,
    this.invertColors = false,
    this.duotoneMode = 'none',
    this.grain = 0.0,
    this.vignette = 0.0,
    this.glow = 0.0,
    this.glowColor = const Color(0xFFFFFFFF),
    this.rgbSplit = 0.0,
    this.scanlines = 0.0,
    this.glitchBars = 0.0,
    this.lightLeak = 0.0,
    this.lightLeakColor = const Color(0xFFFF7B00),
    this.anamorphicFlare = 0.0,
    this.shake = 0.0,
    this.blurAll = 0.0,
    this.tiltShift = 0.0,
    this.edgeBlur = 0.0,
    this.sharpen = 0.0,
    this.sketchEdges = false,
  });
}

class VideoEffectLibrary {
  static const List<({String id, String label})> categories = [
    (id: 'all', label: 'All (34)'),
    (id: 'film', label: 'Film Grain'),
    (id: 'glow', label: 'Glow / Leak'),
    (id: 'glitch', label: 'Glitch / Shake'),
    (id: 'lens', label: 'Lens / Blur'),
    (id: 'artistic', label: 'Artistic'),
    (id: 'atmosphere', label: 'Cinematic'),
  ];

  static const List<VideoEffectPreset> allEffects = [
    // =========================================================================
    // 1. FILM GRAIN & RETRO (6 Effects)
    // =========================================================================
    VideoEffectPreset(
      id: 'fx_film_grain_35mm',
      name: '35mm Film Grain',
      subtitle: 'Organic cinema grain',
      category: 'film',
      icon: Icons.grain_rounded,
      swatch1: Color(0xFFD97706),
      swatch2: Color(0xFF451A03),
      contrast: 1.08,
      saturation: 0.94,
      warmth: 0.14,
      grain: 0.65,
      vignette: 0.22,
    ),
    VideoEffectPreset(
      id: 'fx_vintage_16mm',
      name: '16mm Vintage Film',
      subtitle: 'Heavy warm retro grain',
      category: 'film',
      icon: Icons.movie_filter_rounded,
      swatch1: Color(0xFFB45309),
      swatch2: Color(0xFF292524),
      brightness: 0.03,
      contrast: 1.12,
      saturation: 0.78,
      warmth: 0.42,
      grain: 0.88,
      vignette: 0.48,
      lightLeak: 0.22,
      lightLeakColor: Color(0xFFFF8C00),
    ),
    VideoEffectPreset(
      id: 'fx_vhs_retro',
      name: 'VHS 1990s Tape',
      subtitle: 'Tape noise + scanlines',
      category: 'film',
      icon: Icons.settings_input_svideo_rounded,
      swatch1: Color(0xFFEC4899),
      swatch2: Color(0xFF1E3A8A),
      brightness: 0.02,
      contrast: 1.14,
      saturation: 1.18,
      grain: 0.72,
      rgbSplit: 0.58,
      scanlines: 0.65,
      glitchBars: 0.45,
      vignette: 0.30,
    ),
    VideoEffectPreset(
      id: 'fx_8mm_projector',
      name: 'Super 8mm Cinema',
      subtitle: 'Sepia projector film',
      category: 'film',
      icon: Icons.camera_roll_rounded,
      swatch1: Color(0xFFA16207),
      swatch2: Color(0xFF1C1917),
      contrast: 1.18,
      saturation: 0.52,
      warmth: 0.58,
      grain: 0.92,
      vignette: 0.68,
      shake: 0.35,
    ),
    VideoEffectPreset(
      id: 'fx_kodak_warm',
      name: 'Kodak Portra Warm',
      subtitle: 'Creamy golden film',
      category: 'film',
      icon: Icons.photo_camera_rounded,
      swatch1: Color(0xFFF59E0B),
      swatch2: Color(0xFF78350F),
      brightness: 0.04,
      contrast: 1.05,
      saturation: 1.10,
      warmth: 0.34,
      grain: 0.42,
      glow: 0.25,
      glowColor: Color(0xFFFFF3C4),
      vignette: 0.18,
    ),
    VideoEffectPreset(
      id: 'fx_polaroid_fade',
      name: 'Polaroid Fade',
      subtitle: 'Soft nostalgic matte',
      category: 'film',
      icon: Icons.filter_frames_rounded,
      swatch1: Color(0xFFFB7185),
      swatch2: Color(0xFF334155),
      brightness: 0.07,
      contrast: 0.88,
      saturation: 0.84,
      warmth: 0.22,
      tintGreen: 0.10,
      grain: 0.38,
      vignette: 0.28,
    ),

    // =========================================================================
    // 2. GLOW, HALATION & LIGHT LEAKS (6 Effects)
    // =========================================================================
    VideoEffectPreset(
      id: 'fx_dreamy_halation',
      name: 'Dreamy Halation',
      subtitle: 'Pro-Mist soft bloom',
      category: 'glow',
      icon: Icons.auto_awesome_rounded,
      swatch1: Color(0xFFFDE68A),
      swatch2: Color(0xFF9333EA),
      brightness: 0.04,
      contrast: 1.06,
      saturation: 1.08,
      warmth: 0.16,
      glow: 0.78,
      glowColor: Color(0xFFFFF7ED),
      grain: 0.18,
    ),
    VideoEffectPreset(
      id: 'fx_golden_sunburst',
      name: 'Golden Hour Sun',
      subtitle: 'Warm sunset rays',
      category: 'glow',
      icon: Icons.wb_sunny_rounded,
      swatch1: Color(0xFFFBBF24),
      swatch2: Color(0xFFEA580C),
      brightness: 0.05,
      contrast: 1.08,
      saturation: 1.22,
      warmth: 0.56,
      glow: 0.62,
      glowColor: Color(0xFFFDE047),
      lightLeak: 0.55,
      lightLeakColor: Color(0xFFFF9500),
    ),
    VideoEffectPreset(
      id: 'fx_neon_bloom',
      name: 'Neon Cyber Bloom',
      subtitle: 'Vibrant electric glow',
      category: 'glow',
      icon: Icons.flare_rounded,
      swatch1: Color(0xFFEC4899),
      swatch2: Color(0xFF06B6D4),
      contrast: 1.22,
      saturation: 1.48,
      tintGreen: -0.22,
      glow: 0.72,
      glowColor: Color(0xFFE879F9),
      rgbSplit: 0.24,
    ),
    VideoEffectPreset(
      id: 'fx_angel_mist',
      name: 'Angel Soft Mist',
      subtitle: 'Bright ethereal haze',
      category: 'glow',
      icon: Icons.cloud_rounded,
      swatch1: Color(0xFFE0F2FE),
      swatch2: Color(0xFF94A3B8),
      brightness: 0.10,
      contrast: 0.92,
      saturation: 0.90,
      glow: 0.88,
      glowColor: Color(0xFFFFFFFF),
      blurAll: 0.18,
    ),
    VideoEffectPreset(
      id: 'fx_warm_light_leak',
      name: 'Warm Light Leak',
      subtitle: 'Cinema film edge burn',
      category: 'glow',
      icon: Icons.wb_twilight_rounded,
      swatch1: Color(0xFFFF6B00),
      swatch2: Color(0xFFDC2626),
      contrast: 1.06,
      warmth: 0.28,
      lightLeak: 0.90,
      lightLeakColor: Color(0xFFFF5E00),
      glow: 0.35,
      glowColor: Color(0xFFFFAE42),
      grain: 0.25,
    ),
    VideoEffectPreset(
      id: 'fx_scifi_flare',
      name: 'Anamorphic Flare',
      subtitle: 'Sci-Fi cyan lens streak',
      category: 'glow',
      icon: Icons.highlight_rounded,
      swatch1: Color(0xFF22D3EE),
      swatch2: Color(0xFF1D4ED8),
      contrast: 1.15,
      saturation: 1.12,
      warmth: -0.25,
      anamorphicFlare: 0.88,
      glow: 0.42,
      glowColor: Color(0xFF38BDF8),
    ),

    // =========================================================================
    // 3. GLITCH, SECURITY & CAMERA SHAKE (6 Effects)
    // =========================================================================
    VideoEffectPreset(
      id: 'fx_rgb_split',
      name: 'RGB Chromatic Split',
      subtitle: 'Red / Cyan lens prism',
      category: 'glitch',
      icon: Icons.blur_linear_rounded,
      swatch1: Color(0xFFEF4444),
      swatch2: Color(0xFF06B6D4),
      contrast: 1.12,
      saturation: 1.15,
      rgbSplit: 0.88,
    ),
    VideoEffectPreset(
      id: 'fx_cyber_glitch',
      name: 'Cyber Glitch FX',
      subtitle: 'Digital distortion bars',
      category: 'glitch',
      icon: Icons.bolt_rounded,
      swatch1: Color(0xFF06B6D4),
      swatch2: Color(0xFFDB2777),
      contrast: 1.24,
      saturation: 1.28,
      rgbSplit: 0.85,
      glitchBars: 0.92,
      scanlines: 0.55,
      shake: 0.25,
    ),
    VideoEffectPreset(
      id: 'fx_cctv_cam',
      name: 'CCTV Security Cam',
      subtitle: 'Surveillance monitor',
      category: 'glitch',
      icon: Icons.videocam_rounded,
      swatch1: Color(0xFF64748B),
      swatch2: Color(0xFF0F172A),
      contrast: 1.28,
      saturation: 0.24,
      tintGreen: 0.26,
      grain: 0.72,
      scanlines: 0.82,
      vignette: 0.62,
    ),
    VideoEffectPreset(
      id: 'fx_night_vision',
      name: 'Night Vision NVG',
      subtitle: 'Military phosphor green',
      category: 'glitch',
      icon: Icons.visibility_rounded,
      swatch1: Color(0xFF22C55E),
      swatch2: Color(0xFF052E16),
      brightness: 0.06,
      contrast: 1.32,
      duotoneMode: 'nvg',
      grain: 0.82,
      scanlines: 0.72,
      vignette: 0.75,
    ),
    VideoEffectPreset(
      id: 'fx_crt_scanlines',
      name: 'CRT TV Scanlines',
      subtitle: 'Retro monitor lines',
      category: 'glitch',
      icon: Icons.tv_rounded,
      swatch1: Color(0xFF38BDF8),
      swatch2: Color(0xFF1E293B),
      contrast: 1.14,
      saturation: 1.12,
      scanlines: 0.90,
      rgbSplit: 0.26,
      vignette: 0.42,
    ),
    VideoEffectPreset(
      id: 'fx_handheld_shake',
      name: 'Action Camera Shake',
      subtitle: 'Dynamic handheld motion',
      category: 'glitch',
      icon: Icons.vibration_rounded,
      swatch1: Color(0xFFF97316),
      swatch2: Color(0xFF7C2D12),
      contrast: 1.12,
      sharpen: 0.45,
      shake: 0.88,
      vignette: 0.20,
    ),

    // =========================================================================
    // 4. LENS, BLUR & FOCUS (6 Effects)
    // =========================================================================
    VideoEffectPreset(
      id: 'fx_dslr_vignette',
      name: 'DSLR Cinema Vignette',
      subtitle: 'Deep subject focus',
      category: 'lens',
      icon: Icons.vignette_rounded,
      swatch1: Color(0xFF475569),
      swatch2: Color(0xFF020617),
      contrast: 1.10,
      vignette: 0.88,
    ),
    VideoEffectPreset(
      id: 'fx_tilt_shift',
      name: 'Tilt-Shift Miniature',
      subtitle: 'Top & bottom lens blur',
      category: 'lens',
      icon: Icons.center_focus_strong_rounded,
      swatch1: Color(0xFF14B8A6),
      swatch2: Color(0xFF0F766E),
      contrast: 1.12,
      saturation: 1.28,
      tiltShift: 0.88,
      sharpen: 0.35,
    ),
    VideoEffectPreset(
      id: 'fx_dreamy_edge_blur',
      name: 'Dreamy Edge Blur',
      subtitle: 'Soft bokeh periphery',
      category: 'lens',
      icon: Icons.blur_circular_rounded,
      swatch1: Color(0xFFA855F7),
      swatch2: Color(0xFF3B0764),
      contrast: 1.04,
      edgeBlur: 0.85,
      glow: 0.28,
      vignette: 0.25,
    ),
    VideoEffectPreset(
      id: 'fx_soft_focus',
      name: 'Soft Optical Focus',
      subtitle: 'Cinema diffusion filter',
      category: 'lens',
      icon: Icons.blur_on_rounded,
      swatch1: Color(0xFF93C5FD),
      swatch2: Color(0xFF3B82F6),
      brightness: 0.03,
      contrast: 0.96,
      blurAll: 0.55,
      glow: 0.42,
    ),
    VideoEffectPreset(
      id: 'fx_ultra_hdr',
      name: 'Ultra Crisp HDR',
      subtitle: 'Razor-sharp 4K pop',
      category: 'lens',
      icon: Icons.hdr_strong_rounded,
      swatch1: Color(0xFF06B6D4),
      swatch2: Color(0xFF2563EB),
      contrast: 1.22,
      saturation: 1.24,
      sharpen: 0.92,
    ),
    VideoEffectPreset(
      id: 'fx_soft_skin',
      name: 'Smooth Beauty Glow',
      subtitle: 'Flattering portrait look',
      category: 'lens',
      icon: Icons.face_retouching_natural_rounded,
      swatch1: Color(0xFFFDA4AF),
      swatch2: Color(0xFFBE185D),
      brightness: 0.05,
      contrast: 0.97,
      saturation: 1.06,
      warmth: 0.16,
      glow: 0.46,
      glowColor: Color(0xFFFFF1F2),
      blurAll: 0.16,
    ),

    // =========================================================================
    // 5. ARTISTIC, B&W & DUOTONE (5 Effects)
    // =========================================================================
    VideoEffectPreset(
      id: 'fx_noir_bw',
      name: 'Noir Cinema B&W',
      subtitle: 'High-contrast silver B&W',
      category: 'artistic',
      icon: Icons.contrast_rounded,
      swatch1: Color(0xFFE2E8F0),
      swatch2: Color(0xFF09090B),
      contrast: 1.38,
      saturation: 0.0,
      duotoneMode: 'noir',
      grain: 0.52,
      vignette: 0.60,
    ),
    VideoEffectPreset(
      id: 'fx_comic_sketch',
      name: 'Comic Ink Sketch',
      subtitle: 'Bold graphic outlines',
      category: 'artistic',
      icon: Icons.brush_rounded,
      swatch1: Color(0xFFFACC15),
      swatch2: Color(0xFF18181B),
      contrast: 1.48,
      saturation: 1.35,
      sharpen: 0.95,
      sketchEdges: true,
    ),
    VideoEffectPreset(
      id: 'fx_thermal_ir',
      name: 'Thermal Infrared',
      subtitle: 'Heat camera vision',
      category: 'artistic',
      icon: Icons.local_fire_department_rounded,
      swatch1: Color(0xFFEF4444),
      swatch2: Color(0xFF2563EB),
      contrast: 1.32,
      duotoneMode: 'thermal',
      glow: 0.28,
      glowColor: Color(0xFFFACC15),
    ),
    VideoEffectPreset(
      id: 'fx_xray_negative',
      name: 'X-Ray Negative',
      subtitle: 'Inverted film colors',
      category: 'artistic',
      icon: Icons.invert_colors_rounded,
      swatch1: Color(0xFF38BDF8),
      swatch2: Color(0xFF020617),
      contrast: 1.15,
      invertColors: true,
    ),
    VideoEffectPreset(
      id: 'fx_duotone_cyber',
      name: 'Duotone Cyberpunk',
      subtitle: 'Electric magenta & cyan',
      category: 'artistic',
      icon: Icons.gradient_rounded,
      swatch1: Color(0xFFF43F5E),
      swatch2: Color(0xFF06B6D4),
      contrast: 1.24,
      duotoneMode: 'cyber',
      glow: 0.30,
      glowColor: Color(0xFFEC4899),
    ),

    // =========================================================================
    // 6. ATMOSPHERE & CINEMATIC LOOKS (5 Effects)
    // =========================================================================
    VideoEffectPreset(
      id: 'fx_teal_orange',
      name: 'Teal & Orange Pro',
      subtitle: 'Hollywood blockbuster',
      category: 'atmosphere',
      icon: Icons.theaters_rounded,
      swatch1: Color(0xFFF97316),
      swatch2: Color(0xFF0E7490),
      contrast: 1.18,
      saturation: 1.22,
      duotoneMode: 'teal_orange',
      vignette: 0.32,
      grain: 0.16,
    ),
    VideoEffectPreset(
      id: 'fx_moody_rain',
      name: 'Moody Rainy Blue',
      subtitle: 'Deep cold overcast',
      category: 'atmosphere',
      icon: Icons.water_drop_rounded,
      swatch1: Color(0xFF3B82F6),
      swatch2: Color(0xFF0F172A),
      brightness: -0.04,
      contrast: 1.16,
      saturation: 0.72,
      warmth: -0.52,
      vignette: 0.45,
      grain: 0.25,
    ),
    VideoEffectPreset(
      id: 'fx_desert_dune',
      name: 'Warm Desert Dune',
      subtitle: 'Epic golden cinema',
      category: 'atmosphere',
      icon: Icons.landscape_rounded,
      swatch1: Color(0xFFF59E0B),
      swatch2: Color(0xFF92400E),
      brightness: 0.02,
      contrast: 1.18,
      saturation: 1.12,
      warmth: 0.62,
      grain: 0.28,
      vignette: 0.34,
    ),
    VideoEffectPreset(
      id: 'fx_horror_cold',
      name: 'Spooky Horror Cold',
      subtitle: 'Bleached thriller mood',
      category: 'atmosphere',
      icon: Icons.nights_stay_rounded,
      swatch1: Color(0xFF4ADE80),
      swatch2: Color(0xFF090D16),
      brightness: -0.06,
      contrast: 1.32,
      saturation: 0.38,
      duotoneMode: 'horror',
      grain: 0.58,
      vignette: 0.76,
    ),
    VideoEffectPreset(
      id: 'fx_duotone_gold',
      name: 'Royal Gold & Noir',
      subtitle: 'Luxury metallic gold',
      category: 'atmosphere',
      icon: Icons.workspace_premium_rounded,
      swatch1: Color(0xFFFACC15),
      swatch2: Color(0xFF1C1917),
      contrast: 1.26,
      duotoneMode: 'gold',
      glow: 0.32,
      glowColor: Color(0xFFFDE047),
      vignette: 0.42,
    ),
  ];

  static VideoEffectPreset? byId(String id) {
    if (id.isEmpty || id == 'none') return null;
    for (final e in allEffects) {
      if (e.id == id) return e;
    }
    return null;
  }

  static List<VideoEffectPreset> filter({String category = 'all', String query = ''}) {
    final q = query.trim().toLowerCase();
    return allEffects.where((e) {
      if (category != 'all' && e.category != category) return false;
      if (q.isEmpty) return true;
      return e.name.toLowerCase().contains(q) ||
          e.subtitle.toLowerCase().contains(q) ||
          e.category.toLowerCase().contains(q) ||
          e.id.toLowerCase().contains(q);
    }).toList();
  }

  /// Builds a 4x5 Flutter ColorFilter matrix for [effect] at [intensity] (0..1)
  static List<double> buildPreviewMatrix(VideoEffectPreset effect, double intensity) {
    const id = <double>[
      1, 0, 0, 0, 0,
      0, 1, 0, 0, 0,
      0, 0, 1, 0, 0,
      0, 0, 0, 1, 0,
    ];
    final k = intensity.clamp(0.0, 1.0);
    if (k <= 0.005) return id;

    // 1. Base brightness / contrast / saturation / warmth / green-tint
    final s = 1.0 + (effect.saturation - 1.0) * k;
    final c = 1.0 + (effect.contrast - 1.0) * k;
    final b = effect.brightness * 255.0 * k;
    final sr = (1.0 - s) * 0.2126;
    final sg = (1.0 - s) * 0.7152;
    final sb = (1.0 - s) * 0.0722;
    final t = 128.0 * (1.0 - c) + b;
    final wShift = effect.warmth * 34.0 * k;
    final gShift = effect.tintGreen * 28.0 * k;

    List<double> mat = <double>[
      (sr + s) * c, sg * c, sb * c, 0, t + wShift,
      sr * c, (sg + s) * c, sb * c, 0, t + gShift + wShift * 0.14,
      sr * c, sg * c, (sb + s) * c, 0, t - wShift - gShift * 0.25,
      0, 0, 0, 1, 0,
    ];

    // 2. Special color modes (blended smoothly by k)
    List<double>? special;
    switch (effect.duotoneMode) {
      case 'nvg':
        special = const <double>[
          0.08, 0.18, 0.04, 0, -10,
          0.32, 0.92, 0.20, 0, 14,
          0.05, 0.22, 0.08, 0, -12,
          0, 0, 0, 1, 0,
        ];
        break;
      case 'thermal':
        special = const <double>[
          1.45, -0.35, -0.25, 0, 22,
          0.25, 0.85, -0.65, 0, -10,
          -0.85, -0.25, 1.65, 0, 48,
          0, 0, 0, 1, 0,
        ];
        break;
      case 'cyber':
        special = const <double>[
          0.85, 0.35, 0.18, 0, 18,
          0.12, 0.58, 0.42, 0, -8,
          0.35, 0.28, 1.15, 0, 26,
          0, 0, 0, 1, 0,
        ];
        break;
      case 'gold':
        special = const <double>[
          0.82, 0.56, 0.18, 0, 12,
          0.52, 0.54, 0.14, 0, 4,
          0.14, 0.16, 0.26, 0, -16,
          0, 0, 0, 1, 0,
        ];
        break;
      case 'teal_orange':
        special = const <double>[
          1.16, 0.06, -0.10, 0, 10,
          -0.02, 1.02, 0.04, 0, 0,
          -0.12, 0.10, 1.14, 0, 6,
          0, 0, 0, 1, 0,
        ];
        break;
      case 'horror':
        special = const <double>[
          0.42, 0.34, 0.12, 0, -14,
          0.24, 0.64, 0.20, 0, -4,
          0.18, 0.36, 0.58, 0, 2,
          0, 0, 0, 1, 0,
        ];
        break;
      case 'noir':
        special = const <double>[
          0.32, 0.62, 0.14, 0, -12,
          0.32, 0.62, 0.14, 0, -12,
          0.32, 0.62, 0.14, 0, -12,
          0, 0, 0, 1, 0,
        ];
        break;
    }

    if (special != null) {
      final sp = special;
      final blended = List<double>.generate(
        20,
        (i) => id[i] * (1.0 - k) + sp[i] * k,
      );
      mat = _mulMatrix(blended, mat);
    }

    if (effect.invertColors) {
      final inv = List<double>.generate(20, (i) {
        const neg = <double>[
          -1, 0, 0, 0, 255,
          0, -1, 0, 0, 255,
          0, 0, -1, 0, 255,
          0, 0, 0, 1, 0,
        ];
        return id[i] * (1.0 - k) + neg[i] * k;
      });
      mat = _mulMatrix(inv, mat);
    }

    return mat;
  }

  static List<double> _mulMatrix(List<double> a, List<double> b) {
    final out = List<double>.filled(20, 0.0);
    for (int row = 0; row < 4; row++) {
      for (int col = 0; col < 4; col++) {
        out[row * 5 + col] = a[row * 5 + 0] * b[0 * 5 + col] +
            a[row * 5 + 1] * b[1 * 5 + col] +
            a[row * 5 + 2] * b[2 * 5 + col] +
            a[row * 5 + 3] * b[3 * 5 + col];
      }
      out[row * 5 + 4] = a[row * 5 + 0] * b[0 * 5 + 4] +
          a[row * 5 + 1] * b[1 * 5 + 4] +
          a[row * 5 + 2] * b[2 * 5 + 4] +
          a[row * 5 + 3] * b[3 * 5 + 4] +
          a[row * 5 + 4];
    }
    return out;
  }
}
