import 'package:flutter/material.dart';
import '../models/editor_models.dart';
import '../models/video_effect_presets.dart';
import 'color_picker_dialog.dart';

/// Pro Video Effects Studio Card for the Video Tab!
/// Features 34 instant live-preview & FFmpeg-exportable video effects (35mm Film Grain, 16mm Vintage,
/// VHS 1990s, Dreamy Halation Glow, Light Leaks, RGB Split, Cyber Glitch, CCTV, Night Vision,
/// Scanlines, Handheld Shake, Tilt-Shift Blur, Noir B&W, Thermal, Duotones, Teal & Orange & more)
/// PLUS a dedicated stackable Film Grain quick slider!
class VideoEffectsCard extends StatefulWidget {
  final bool isProcessing;
  final String activeEffectId;
  final double effectIntensity;
  final double filmGrain;
  final bool beforeAfter;
  final void Function(String effectId) onSelectEffect;
  final void Function(double intensity) onChangeIntensity;
  final void Function(double grain) onChangeFilmGrain;
  final void Function(bool beforeAfter) onToggleBeforeAfter;
  final VoidCallback onResetEffects;

  const VideoEffectsCard({
    super.key,
    required this.isProcessing,
    required this.activeEffectId,
    required this.effectIntensity,
    required this.filmGrain,
    required this.beforeAfter,
    required this.onSelectEffect,
    required this.onChangeIntensity,
    required this.onChangeFilmGrain,
    required this.onToggleBeforeAfter,
    required this.onResetEffects,
  });

  @override
  State<VideoEffectsCard> createState() => _VideoEffectsCardState();
}

class _VideoEffectsCardState extends State<VideoEffectsCard> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _selectedCat = 'all';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final activePreset = VideoEffectLibrary.byId(widget.activeEffectId);
    final items = VideoEffectLibrary.filter(
      category: _selectedCat,
      query: _searchCtrl.text,
    );
    final hasAnyFx = activePreset != null || widget.filmGrain > 0.01;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Active Effect Banner + Before/After + Reset
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: hasAnyFx
                ? const Color(0xFFEC4899).withAlpha(24)
                : th.bgInput,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: hasAnyFx
                  ? const Color(0xFFEC4899).withAlpha(110)
                  : Colors.white12,
            ),
          ),
          child: Row(
            children: [
              Icon(
                activePreset?.icon ?? Icons.auto_fix_high_rounded,
                size: 14,
                color: hasAnyFx ? const Color(0xFFF472B6) : Colors.white54,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  activePreset != null
                      ? 'Active: ${activePreset.name}'
                      : (widget.filmGrain > 0.01
                          ? 'Active: Film Grain (${(widget.filmGrain * 100).round()}%)'
                          : 'Select an Effect (Live Preview + Export)'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: hasAnyFx ? FontWeight.bold : FontWeight.w500,
                    color: hasAnyFx ? Colors.white : Colors.white70,
                  ),
                ),
              ),
              if (hasAnyFx) ...[
                InkWell(
                  onTap: () => widget.onToggleBeforeAfter(!widget.beforeAfter),
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: widget.beforeAfter
                          ? const Color(0xFFFACC15).withAlpha(45)
                          : Colors.white10,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: widget.beforeAfter
                            ? const Color(0xFFFACC15)
                            : Colors.white24,
                      ),
                    ),
                    child: Text(
                      widget.beforeAfter ? 'ORIG' : 'B/A',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: widget.beforeAfter
                            ? const Color(0xFFFDE047)
                            : Colors.white70,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                InkWell(
                  onTap: widget.isProcessing ? null : widget.onResetEffects,
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withAlpha(32),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'Reset',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: Colors.redAccent,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 6),

        // Quick Dedicated Film Grain Slider (stackable on ANY video or ANY effect!)
        Row(
          children: [
            const Icon(Icons.grain_rounded,
                size: 13, color: Color(0xFFF59E0B)),
            const SizedBox(width: 4),
            const Text(
              'Film Grain',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: Colors.white70,
              ),
            ),
            const Spacer(),
            Text(
              '${(widget.filmGrain * 100).round()}%',
              style: const TextStyle(
                fontSize: 10,
                fontFamily: 'Consolas',
                color: Color(0xFFFBBF24),
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
          ),
          child: Slider(
            value: widget.filmGrain.clamp(0.0, 1.0),
            min: 0.0,
            max: 1.0,
            activeColor: const Color(0xFFF59E0B),
            inactiveColor: Colors.white12,
            onChanged: widget.isProcessing ? null : widget.onChangeFilmGrain,
          ),
        ),

        // Active Effect Intensity Slider
        if (activePreset != null) ...[
          Row(
            children: [
              const Icon(Icons.tune_rounded,
                  size: 13, color: Color(0xFFF472B6)),
              const SizedBox(width: 4),
              const Text(
                'Effect Intensity',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: Colors.white70,
                ),
              ),
              const Spacer(),
              Text(
                '${(widget.effectIntensity * 100).round()}%',
                style: const TextStyle(
                  fontSize: 10,
                  fontFamily: 'Consolas',
                  color: Color(0xFFF472B6),
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
            ),
            child: Slider(
              value: widget.effectIntensity.clamp(0.10, 1.0),
              min: 0.10,
              max: 1.0,
              activeColor: const Color(0xFFEC4899),
              inactiveColor: Colors.white12,
              onChanged: widget.isProcessing ? null : widget.onChangeIntensity,
            ),
          ),
        ],

        // Search input
        SizedBox(
          height: 28,
          child: TextField(
            controller: _searchCtrl,
            style: const TextStyle(fontSize: 10.5, color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Search grain, VHS, glow, glitch, blur...',
              hintStyle: const TextStyle(fontSize: 10, color: Colors.white38),
              prefixIcon: const Icon(Icons.search_rounded,
                  size: 13.5, color: Colors.white54),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? InkWell(
                      onTap: () => setState(() => _searchCtrl.clear()),
                      child: const Icon(Icons.close_rounded,
                          size: 13, color: Colors.white54),
                    )
                  : null,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
              isDense: true,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(height: 6),

        // Category filter pills
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final cat in VideoEffectLibrary.categories)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: InkWell(
                    onTap: () => setState(() => _selectedCat = cat.id),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7.5, vertical: 3),
                      decoration: BoxDecoration(
                        color: _selectedCat == cat.id
                            ? const Color(0xFFEC4899).withAlpha(55)
                            : th.bgInput,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _selectedCat == cat.id
                              ? const Color(0xFFF472B6)
                              : Colors.white12,
                        ),
                      ),
                      child: Text(
                        cat.label,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: _selectedCat == cat.id
                              ? FontWeight.bold
                              : FontWeight.w500,
                          color: _selectedCat == cat.id
                              ? const Color(0xFFF9A8D4)
                              : Colors.white70,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 7),

        // 2-Column Visual Effects Grid
        SizedBox(
          height: 235,
          child: GridView.builder(
            itemCount: items.length + 1,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 5,
              mainAxisSpacing: 5,
              childAspectRatio: 2.05,
            ),
            itemBuilder: (context, idx) {
              // Tile 0: None (Original Video)
              if (idx == 0) {
                final isSel = widget.activeEffectId == 'none';
                return InkWell(
                  onTap: widget.isProcessing
                      ? null
                      : () => widget.onSelectEffect('none'),
                  borderRadius: BorderRadius.circular(7),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 7, vertical: 5),
                    decoration: BoxDecoration(
                      color: isSel
                          ? Colors.white.withAlpha(24)
                          : const Color(0xFF0A0F1D),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: isSel ? const Color(0xFF22D3EE) : Colors.white12,
                        width: isSel ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: Colors.white10,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: const Icon(Icons.block_rounded,
                              size: 14, color: Colors.white60),
                        ),
                        const SizedBox(width: 6),
                        const Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Original',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                'No effect',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 8.5,
                                  color: Colors.white54,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final fx = items[idx - 1];
              final isSel = widget.activeEffectId == fx.id;
              return InkWell(
                onTap: widget.isProcessing
                    ? null
                    : () => widget.onSelectEffect(isSel ? 'none' : fx.id),
                borderRadius: BorderRadius.circular(7),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 6.5, vertical: 4.5),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isSel
                          ? [
                              fx.swatch1.withAlpha(88),
                              fx.swatch2.withAlpha(115),
                            ]
                          : [
                              const Color(0xFF0E1526),
                              const Color(0xFF090E1A),
                            ],
                    ),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: isSel ? const Color(0xFFF472B6) : Colors.white12,
                      width: isSel ? 1.6 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [fx.swatch1, fx.swatch2],
                          ),
                          borderRadius: BorderRadius.circular(5.5),
                          border: Border.all(
                            color: Colors.white.withAlpha(60),
                            width: 0.8,
                          ),
                        ),
                        child: Icon(fx.icon, size: 14, color: Colors.white),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              fx.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.8,
                                fontWeight: FontWeight.bold,
                                color: isSel
                                    ? const Color(0xFFFDF2F8)
                                    : Colors.white.withAlpha(235),
                              ),
                            ),
                            Text(
                              fx.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 8.3,
                                color: isSel ? Colors.white70 : Colors.white54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
