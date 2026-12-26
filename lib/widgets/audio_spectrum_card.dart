import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../models/audio_spectrum_presets.dart';
import '../models/editor_models.dart';
import '../services/audio_spectrum_service.dart';
import 'color_picker_dialog.dart';

/// Audio-Reactive Spectrum Visualizer Studio for the Audio Tab!
/// Lets users browse 20 live-animated spectrum designs (Rounded Bars, Mirror, Circular Ring,
/// Square LED, Floating Dots, Smooth Wave, Tall/Mini Bars, Gold, Rainbow, Pulse Rings, ECG)
/// linked directly to the active video/audio track!
class AudioSpectrumCard extends StatefulWidget {
  final bool isProcessing;
  final String? activeAudioSourceLabel;
  final Future<void> Function(
    AudioSpectrumPreset preset, {
    String? customAudioPath,
    String? color1Override,
    String? color2Override,
  }) onAddSpectrum;

  const AudioSpectrumCard({
    super.key,
    required this.isProcessing,
    this.activeAudioSourceLabel,
    required this.onAddSpectrum,
  });

  @override
  State<AudioSpectrumCard> createState() => _AudioSpectrumCardState();
}

class _AudioSpectrumCardState extends State<AudioSpectrumCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animCtrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  )..repeat();

  String _selectedCat = 'all';
  String? _customAudioPath;

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickCustomAudio() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Link Audio File to Spectrum (Optional)',
      type: FileType.audio,
    );
    if (res != null && res.files.single.path != null && mounted) {
      setState(() => _customAudioPath = res.files.single.path!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final items = AudioSpectrumLibrary.filter(category: _selectedCat);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Audio Link Indicator + Custom Audio Picker
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: th.bgInput,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFF06B6D4).withAlpha(90)),
          ),
          child: Row(
            children: [
              const Icon(Icons.graphic_eq_rounded,
                  size: 13.5, color: Color(0xFF22D3EE)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _customAudioPath != null
                      ? 'Linked: ${p.basename(_customAudioPath!)}'
                      : (widget.activeAudioSourceLabel != null
                          ? 'Auto-Linked: ${widget.activeAudioSourceLabel}'
                          : 'Auto-Links to Timeline Video / Audio'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10, color: Colors.white70),
                ),
              ),
              if (_customAudioPath != null)
                InkWell(
                  onTap: () => setState(() => _customAudioPath = null),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(Icons.close_rounded,
                        size: 13, color: Colors.white54),
                  ),
                ),
              InkWell(
                onTap: widget.isProcessing ? null : _pickCustomAudio,
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF06B6D4).withAlpha(36),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'Link Audio',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF67E8F9),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),

        // Category Filter Chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final c in AudioSpectrumLibrary.categories)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: InkWell(
                    onTap: () => setState(() => _selectedCat = c.id),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: _selectedCat == c.id
                            ? const Color(0xFF06B6D4).withAlpha(48)
                            : th.bgInput,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _selectedCat == c.id
                              ? const Color(0xFF22D3EE)
                              : th.border,
                        ),
                      ),
                      child: Text(
                        c.label,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: _selectedCat == c.id
                              ? FontWeight.bold
                              : FontWeight.w500,
                          color: _selectedCat == c.id
                              ? const Color(0xFF67E8F9)
                              : Colors.white70,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),

        // Live Animated 2-Column Spectrum Grid (20 Designs!)
        SizedBox(
          height: 315,
          child: AnimatedBuilder(
            animation: _animCtrl,
            builder: (_, __) {
              final tSec = _animCtrl.value * 6.0;
              return GridView.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
                  childAspectRatio: 1.32,
                ),
                itemCount: items.length,
                itemBuilder: (_, idx) {
                  final sp = items[idx];
                  final bands = AudioSpectrumAnalyzer.previewBands(
                    tSec + idx * 0.35,
                    count: sp.defaultBarCount.clamp(16, 36),
                  );
                  final st = LayerStyle(
                    spectrumPresetId: sp.id,
                    spectrumColor1: sp.color1,
                    spectrumColor2: sp.color2,
                    spectrumBarCount: sp.defaultBarCount,
                    spectrumSensitivity: sp.defaultSensitivity,
                    spectrumThickness: sp.defaultThickness,
                    spectrumGlow: sp.defaultGlow,
                    spectrumMirror: sp.defaultMirror,
                  );
                  return InkWell(
                    onTap: widget.isProcessing
                        ? null
                        : () => widget.onAddSpectrum(
                              sp,
                              customAudioPath: _customAudioPath,
                            ),
                    borderRadius: BorderRadius.circular(7),
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF060A14),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: th.border),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: CustomPaint(
                                painter: AudioSpectrumPainter(
                                  style: st,
                                  bands: bands,
                                  timeSec: tSec,
                                ),
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 3.5),
                            color: th.bgPanel,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    sp.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 9.2,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                const Icon(Icons.add_circle_rounded,
                                    size: 13, color: Color(0xFF22D3EE)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
