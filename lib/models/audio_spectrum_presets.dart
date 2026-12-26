/// 20 Built-In Audio-Reactive Spectrum Visualizer Designs for FFmpeg Studio Audio Tab, Preview & Export
class AudioSpectrumPreset {
  final String id;
  final String name;
  final String category; // 'bars' | 'round' | 'dots' | 'wave'
  final String styleKind;
  // Style kinds:
  // 'rounded_bars' | 'mirror_bars' | 'circle_bars' | 'circle_mirror' | 'square_led'
  // 'dots_wave' | 'dot_matrix' | 'smooth_wave' | 'mountain_fill' | 'tall_bars'
  // 'mini_pill' | 'circle_dots' | 'circle_wave' | 'capsule_mirror' | 'rainbow_bars'
  // 'royal_gold' | 'fire_bars' | 'cyber_spike' | 'pulse_rings' | 'voice_ecg'
  final String color1;
  final String color2;
  final int defaultBarCount;
  final double defaultSensitivity;
  final double defaultThickness;
  final double defaultGlow;
  final bool defaultMirror;
  final double defaultX;
  final double defaultY;
  final int defaultSize;

  const AudioSpectrumPreset({
    required this.id,
    required this.name,
    required this.category,
    required this.styleKind,
    required this.color1,
    required this.color2,
    this.defaultBarCount = 32,
    this.defaultSensitivity = 1.20,
    this.defaultThickness = 1.0,
    this.defaultGlow = 0.55,
    this.defaultMirror = true,
    this.defaultX = 0.50,
    this.defaultY = 0.78,
    this.defaultSize = 420,
  });
}

class AudioSpectrumLibrary {
  static const List<({String id, String label})> categories = [
    (id: 'all', label: 'All (20)'),
    (id: 'bars', label: 'Bars'),
    (id: 'round', label: 'Round / Circle'),
    (id: 'dots', label: 'Dots / LED'),
    (id: 'wave', label: 'Waves / Rings'),
  ];

  static const List<AudioSpectrumPreset> allPresets = [
    AudioSpectrumPreset(
      id: 'spec_rounded_bars',
      name: 'Rounded Neon Bars',
      category: 'bars',
      styleKind: 'rounded_bars',
      color1: '#06B6D4',
      color2: '#A855F7',
      defaultBarCount: 34,
      defaultMirror: false,
    ),
    AudioSpectrumPreset(
      id: 'spec_mirror_bars',
      name: 'Mirror Center Bars',
      category: 'bars',
      styleKind: 'mirror_bars',
      color1: '#22D3EE',
      color2: '#EC4899',
      defaultBarCount: 36,
      defaultMirror: true,
    ),
    AudioSpectrumPreset(
      id: 'spec_circle_bars',
      name: 'Circular Ring Bars',
      category: 'round',
      styleKind: 'circle_bars',
      color1: '#06B6D4',
      color2: '#3B82F6',
      defaultBarCount: 44,
      defaultY: 0.50,
      defaultSize: 440,
    ),
    AudioSpectrumPreset(
      id: 'spec_circle_mirror',
      name: 'Circular Dual Mirror',
      category: 'round',
      styleKind: 'circle_mirror',
      color1: '#FACC15',
      color2: '#EC4899',
      defaultBarCount: 40,
      defaultY: 0.50,
      defaultSize: 440,
    ),
    AudioSpectrumPreset(
      id: 'spec_square_led',
      name: 'Square LED Equalizer',
      category: 'dots',
      styleKind: 'square_led',
      color1: '#22C55E',
      color2: '#EF4444',
      defaultBarCount: 24,
      defaultMirror: false,
    ),
    AudioSpectrumPreset(
      id: 'spec_dots_wave',
      name: 'Floating Dots Wave',
      category: 'dots',
      styleKind: 'dots_wave',
      color1: '#38BDF8',
      color2: '#C084FC',
      defaultBarCount: 30,
      defaultMirror: true,
    ),
    AudioSpectrumPreset(
      id: 'spec_dot_matrix',
      name: 'Dot Matrix Columns',
      category: 'dots',
      styleKind: 'dot_matrix',
      color1: '#2DD4BF',
      color2: '#FACC15',
      defaultBarCount: 24,
      defaultMirror: false,
    ),
    AudioSpectrumPreset(
      id: 'spec_smooth_wave',
      name: 'Smooth Neon Wave',
      category: 'wave',
      styleKind: 'smooth_wave',
      color1: '#22D3EE',
      color2: '#8B5CF6',
      defaultBarCount: 36,
      defaultThickness: 1.15,
    ),
    AudioSpectrumPreset(
      id: 'spec_mountain_fill',
      name: 'Mountain Area Wave',
      category: 'wave',
      styleKind: 'mountain_fill',
      color1: '#06B6D4',
      color2: '#EC4899',
      defaultBarCount: 32,
      defaultMirror: false,
    ),
    AudioSpectrumPreset(
      id: 'spec_tall_bars',
      name: 'Tall Studio Analyzer',
      category: 'bars',
      styleKind: 'tall_bars',
      color1: '#60A5FA',
      color2: '#22D3EE',
      defaultBarCount: 52,
      defaultSensitivity: 1.45,
      defaultMirror: false,
      defaultSize: 480,
    ),
    AudioSpectrumPreset(
      id: 'spec_mini_pill',
      name: 'Compact Podcast Pill',
      category: 'bars',
      styleKind: 'mini_pill',
      color1: '#FFFFFF',
      color2: '#06B6D4',
      defaultBarCount: 18,
      defaultThickness: 1.35,
      defaultMirror: true,
      defaultY: 0.86,
      defaultSize: 280,
    ),
    AudioSpectrumPreset(
      id: 'spec_circle_dots',
      name: 'Circular Dot Orbit',
      category: 'round',
      styleKind: 'circle_dots',
      color1: '#22D3EE',
      color2: '#FACC15',
      defaultBarCount: 36,
      defaultY: 0.50,
      defaultSize: 430,
    ),
    AudioSpectrumPreset(
      id: 'spec_circle_wave',
      name: 'Circular Halo Wave',
      category: 'round',
      styleKind: 'circle_wave',
      color1: '#A855F7',
      color2: '#06B6D4',
      defaultBarCount: 40,
      defaultY: 0.50,
      defaultSize: 440,
    ),
    AudioSpectrumPreset(
      id: 'spec_capsule_mirror',
      name: 'Thick Capsule Mirror',
      category: 'bars',
      styleKind: 'capsule_mirror',
      color1: '#F43F5E',
      color2: '#FACC15',
      defaultBarCount: 22,
      defaultThickness: 1.45,
      defaultMirror: true,
    ),
    AudioSpectrumPreset(
      id: 'spec_rainbow_bars',
      name: 'Rainbow RGB Spectrum',
      category: 'bars',
      styleKind: 'rainbow_bars',
      color1: '#FF0080',
      color2: '#00E5FF',
      defaultBarCount: 36,
      defaultMirror: true,
    ),
    AudioSpectrumPreset(
      id: 'spec_royal_gold',
      name: 'Royal 24K Gold Bars',
      category: 'bars',
      styleKind: 'royal_gold',
      color1: '#FEF08A',
      color2: '#D97706',
      defaultBarCount: 32,
      defaultMirror: true,
    ),
    AudioSpectrumPreset(
      id: 'spec_fire_bars',
      name: 'Fire Flame Peak Bars',
      category: 'bars',
      styleKind: 'fire_bars',
      color1: '#FACC15',
      color2: '#DC2626',
      defaultBarCount: 32,
      defaultMirror: false,
    ),
    AudioSpectrumPreset(
      id: 'spec_cyber_spike',
      name: 'Cyber Glitch Spikes',
      category: 'wave',
      styleKind: 'cyber_spike',
      color1: '#22D3EE',
      color2: '#EC4899',
      defaultBarCount: 36,
      defaultMirror: true,
    ),
    AudioSpectrumPreset(
      id: 'spec_pulse_rings',
      name: 'Bass Pulse Ripples',
      category: 'round',
      styleKind: 'pulse_rings',
      color1: '#06B6D4',
      color2: '#EC4899',
      defaultBarCount: 24,
      defaultY: 0.50,
      defaultSize: 450,
    ),
    AudioSpectrumPreset(
      id: 'spec_voice_ecg',
      name: 'Voice Heartline ECG',
      category: 'wave',
      styleKind: 'voice_ecg',
      color1: '#4ADE80',
      color2: '#22D3EE',
      defaultBarCount: 40,
      defaultThickness: 1.1,
    ),
  ];

  static AudioSpectrumPreset? byId(String id) {
    for (final p in allPresets) {
      if (p.id == id) return p;
    }
    return null;
  }

  static List<AudioSpectrumPreset> filter({String category = 'all'}) {
    if (category == 'all') return allPresets;
    return allPresets.where((p) => p.category == category).toList();
  }
}
