import 'package:flutter/foundation.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/ffmpeg_service.dart';

class AudioVuSource {
  final String path;
  final double sourceFraction;
  final double gain;

  const AudioVuSource({
    required this.path,
    required this.sourceFraction,
    this.gain = 1.0,
  });
}

class PlayerProControls extends StatefulWidget {
  final double playbackRate;
  final ValueChanged<double> onPlaybackRateChanged;
  final String quality;
  final ValueChanged<String> onQualityChanged;
  final bool splitEnabled;
  final ValueChanged<bool> onSplitChanged;
  final double splitPosition;
  final ValueChanged<double> onSplitPositionChanged;
  final List<AudioVuSource> audioSources;
  final bool isPlaying;

  const PlayerProControls({
    super.key,
    required this.playbackRate,
    required this.onPlaybackRateChanged,
    required this.quality,
    required this.onQualityChanged,
    required this.splitEnabled,
    required this.onSplitChanged,
    required this.splitPosition,
    required this.onSplitPositionChanged,
    required this.audioSources,
    required this.isPlaying,
  });

  @override
  State<PlayerProControls> createState() => _PlayerProControlsState();
}

class _PlayerProControlsState extends State<PlayerProControls>
    with SingleTickerProviderStateMixin {
  final Map<String, List<double>> _peakEnvelopes = {};
  late final AnimationController _blinkController;

  @override
  void initState() {
    super.initState();
    _blinkController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    )..repeat(reverse: true);
    _loadEnvelopes();
  }

  @override
  void didUpdateWidget(covariant PlayerProControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldPaths = oldWidget.audioSources.map((source) => source.path).toSet();
    final newPaths = widget.audioSources.map((source) => source.path).toSet();
    if (!setEquals(oldPaths, newPaths)) _loadEnvelopes();
  }

  Future<void> _loadEnvelopes() async {
    final paths = widget.audioSources
        .map((source) => source.path)
        .where((path) => path.isNotEmpty)
        .toSet();
    for (final path in paths) {
      if (_peakEnvelopes.containsKey(path)) continue;
      try {
        final peaks = await FFmpegService.extractAudioPeakEnvelope(path);
        if (!mounted) return;
        setState(() => _peakEnvelopes[path] = peaks);
      } catch (error) {
        debugPrint('Audio VU analysis failed for "$path": $error');
        if (mounted) setState(() => _peakEnvelopes[path] = const []);
      }
    }
  }

  double get _peakAmplitude {
    if (!widget.isPlaying) return 0.0;
    var sum = 0.0;
    for (final source in widget.audioSources) {
      final peaks = _peakEnvelopes[source.path];
      if (peaks == null || peaks.isEmpty || source.gain <= 0) continue;
      final index = (source.sourceFraction.clamp(0.0, 0.9999) * peaks.length)
          .floor()
          .clamp(0, peaks.length - 1)
          .toInt();
      sum += peaks[index] * source.gain;
    }
    return sum;
  }

  double get _peakDb {
    final amplitude = _peakAmplitude;
    if (amplitude <= 0.001) return -60.0;
    return (20.0 * math.log(amplitude) / math.ln10)
        .clamp(-60.0, 6.0)
        .toDouble();
  }

  @override
  void dispose() {
    _blinkController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final db = _peakDb;
    final meterFraction = ((db + 60.0) / 66.0).clamp(0.0, 1.0).toDouble();
    final isClipping = db > -0.5;
    return Material(
      color: Colors.black.withAlpha(175),
      borderRadius: BorderRadius.circular(7),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.tune_rounded,
                  size: 13, color: Color(0xFF22D3EE)),
              const SizedBox(width: 3),
              DropdownButtonHideUnderline(
                child: DropdownButton<double>(
                  value: widget.playbackRate,
                  isDense: true,
                  dropdownColor: const Color(0xFF111827),
                  style: const TextStyle(color: Colors.white, fontSize: 10),
                  items: const [0.5, 1.0, 1.5, 2.0]
                      .map((rate) => DropdownMenuItem(
                            value: rate,
                            child: Text('${rate}x'),
                          ))
                      .toList(),
                  onChanged: (rate) {
                    if (rate != null) widget.onPlaybackRateChanged(rate);
                  },
                ),
              ),
              const SizedBox(width: 7),
              DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: widget.quality,
                  isDense: true,
                  dropdownColor: const Color(0xFF111827),
                  style: const TextStyle(color: Colors.white70, fontSize: 10),
                  items: const [
                    DropdownMenuItem(value: 'Full', child: Text('Full')),
                    DropdownMenuItem(value: '1/2', child: Text('1/2')),
                    DropdownMenuItem(value: '1/4', child: Text('1/4')),
                  ],
                  onChanged: (quality) {
                    if (quality != null) widget.onQualityChanged(quality);
                  },
                ),
              ),
              const SizedBox(width: 5),
              Tooltip(
                message: widget.splitEnabled
                    ? 'Disable Before / After split compare'
                    : 'Compare original preview with current effects',
                child: InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => widget.onSplitChanged(!widget.splitEnabled),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      Icons.compare_rounded,
                      size: 15,
                      color: widget.splitEnabled
                          ? const Color(0xFF22D3EE)
                          : Colors.white60,
                    ),
                  ),
                ),
              ),
              if (widget.splitEnabled)
                SizedBox(
                  width: 62,
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2,
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 4),
                    ),
                    child: Slider(
                      value:
                          widget.splitPosition.clamp(0.05, 0.95).toDouble(),
                      min: 0.05,
                      max: 0.95,
                      activeColor: const Color(0xFF22D3EE),
                      onChanged: widget.onSplitPositionChanged,
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              SizedBox(
                width: 82,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: meterFraction,
                        minHeight: 5,
                        backgroundColor: Colors.white12,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          db > -6
                              ? const Color(0xFFFBBF24)
                              : const Color(0xFF4ADE80),
                        ),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          widget.audioSources.isEmpty
                              ? 'VU —'
                              : 'VU ${db.toStringAsFixed(1)} dB',
                          style: const TextStyle(
                              color: Colors.white60, fontSize: 8),
                        ),
                        AnimatedBuilder(
                          animation: _blinkController,
                          builder: (context, child) => Opacity(
                            opacity: isClipping
                                ? 0.45 + _blinkController.value * 0.55
                                : 0.45,
                            child: child,
                          ),
                          child: Text(
                            'CLIP',
                            style: TextStyle(
                              color: isClipping
                                  ? const Color(0xFFEF4444)
                                  : Colors.white24,
                              fontWeight: FontWeight.bold,
                              fontSize: 8,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
