import 'package:flutter/material.dart';
import '../models/editor_models.dart';
import '../services/ffmpeg_service.dart';

class PropertiesPanel extends StatelessWidget {
  final VideoClipItem? selectedClip;
  final String selectedClipTarget; // 'video' or 'audio'
  final TimelineLayer? selectedLayer;
  final LayerStyle? selectedLayerStyle;
  final double totalSec;
  final bool isProcessing;
  final TextEditingController textController;

  final VoidCallback onChanged;
  final VoidCallback onDeleteClip;
  final VoidCallback onDeleteClipAudio;
  final VoidCallback onToggleClipLink;
  final VoidCallback onSplitClip;
  final VoidCallback onApplyClipEdits;
  final VoidCallback onDeleteLayer;
  final void Function(String type) onAddLayer;

  const PropertiesPanel({
    super.key,
    required this.selectedClip,
    required this.selectedClipTarget,
    required this.selectedLayer,
    required this.selectedLayerStyle,
    required this.totalSec,
    required this.isProcessing,
    required this.textController,
    required this.onChanged,
    required this.onDeleteClip,
    required this.onDeleteClipAudio,
    required this.onToggleClipLink,
    required this.onSplitClip,
    required this.onApplyClipEdits,
    required this.onDeleteLayer,
    required this.onAddLayer,
  });

  Widget _card(String title, Widget child) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withAlpha(15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF22D3EE))),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }

  Widget _sliderRow(
    String label,
    String valueText,
    double value,
    double min,
    double max,
    Color color,
    void Function(double) onSlide, {
    int? divisions,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 11.5)),
            Text(valueText,
                style: TextStyle(
                    fontSize: 11.5, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
        SliderTheme(
          data: const SliderThemeData(
            trackHeight: 3,
            thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            activeColor: color,
            inactiveColor: Colors.white12,
            onChanged: onSlide,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // 1. Selected Main Video Clip (V1) or Linked Audio Clip (A1)
    final clip = selectedClip;
    if (clip != null) {
      final isAudioFocus = selectedClipTarget == 'audio';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _card(
            isAudioFocus
                ? 'Selected Audio Track (A1)'
                : 'Selected Video Clip (V1)',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      isAudioFocus
                          ? Icons.audiotrack_rounded
                          : Icons.movie_rounded,
                      size: 16,
                      color: isAudioFocus
                          ? Colors.greenAccent
                          : const Color(0xFF06B6D4),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(clip.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (clip.hasAudio)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: clip.isAudioLinked
                              ? const Color(0xFF06B6D4)
                              : Colors.amberAccent,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 6),
                        ),
                        onPressed: onToggleClipLink,
                        icon: Icon(
                            clip.isAudioLinked
                                ? Icons.link_rounded
                                : Icons.link_off_rounded,
                            size: 14),
                        label: Text(
                            clip.isAudioLinked
                                ? 'Linked (V1+A1)'
                                : 'Unlinked',
                            style: const TextStyle(fontSize: 11)),
                      ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                      ),
                      onPressed: isProcessing ? null : onSplitClip,
                      icon: const Icon(Icons.content_cut_rounded, size: 14),
                      label:
                          const Text('Split', style: TextStyle(fontSize: 11)),
                    ),
                    if (clip.hasAudio && (!clip.isAudioLinked || isAudioFocus))
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.orangeAccent,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 6),
                        ),
                        onPressed: onDeleteClipAudio,
                        icon: const Icon(Icons.volume_off_rounded, size: 14),
                        label: const Text('Delete Audio (A1)',
                            style: TextStyle(fontSize: 11)),
                      ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                      ),
                      onPressed: onDeleteClip,
                      icon:
                          const Icon(Icons.delete_outline_rounded, size: 14),
                      label: const Text('Delete Clip',
                          style: TextStyle(fontSize: 11)),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Motion / Transform (Premiere Pro style)
          if (!isAudioFocus)
            _card(
              'Motion & Transform (Premiere Pro)',
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _sliderRow(
                    'Position X (Horizontal):',
                    '${(clip.xPos * 100).round()}%',
                    clip.xPos,
                    0.0,
                    1.0,
                    const Color(0xFF06B6D4),
                    (v) {
                      clip.xPos = v;
                      onChanged();
                    },
                  ),
                  _sliderRow(
                    'Position Y (Vertical):',
                    '${(clip.yPos * 100).round()}%',
                    clip.yPos,
                    0.0,
                    1.0,
                    const Color(0xFF06B6D4),
                    (v) {
                      clip.yPos = v;
                      onChanged();
                    },
                  ),
                  _sliderRow(
                    'Scale (Zoom):',
                    '${(clip.scale * 100).round()}%',
                    clip.scale,
                    0.2,
                    2.5,
                    const Color(0xFFA855F7),
                    (v) {
                      clip.scale = v;
                      onChanged();
                    },
                  ),
                  _sliderRow(
                    'Rotation:',
                    '${clip.rotation.round()}°',
                    clip.rotation,
                    -180.0,
                    180.0,
                    const Color(0xFF22D3EE),
                    (v) {
                      clip.rotation = v;
                      onChanged();
                    },
                  ),
                  Row(
                    children: [
                      for (final deg in [-90.0, 90.0, 180.0])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                            ),
                            onPressed: () {
                              clip.rotation =
                                  ((clip.rotation + deg + 180) % 360) - 180;
                              onChanged();
                            },
                            child: Text(
                                '${deg > 0 ? "+" : ""}${deg.round()}°',
                                style: const TextStyle(fontSize: 10.5)),
                          ),
                        ),
                      const Spacer(),
                      TextButton(
                        onPressed: () {
                          clip.xPos = 0.5;
                          clip.yPos = 0.5;
                          clip.scale = 1.0;
                          clip.rotation = 0.0;
                          clip.opacity = 1.0;
                          onChanged();
                        },
                        child: const Text('Reset All',
                            style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                  _sliderRow(
                    'Opacity:',
                    '${(clip.opacity * 100).round()}%',
                    clip.opacity,
                    0.0,
                    1.0,
                    const Color(0xFFA855F7),
                    (v) {
                      clip.opacity = v;
                      onChanged();
                    },
                  ),
                ],
              ),
            ),

          // Timing & Speed
          _card(
            'Timing, Trim & Speed',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sliderRow(
                  'Timeline Position (Start):',
                  '${clip.startSec.toStringAsFixed(1)} s',
                  clip.startSec,
                  0.0,
                  totalSec,
                  const Color(0xFF06B6D4),
                  (v) {
                    clip.startSec = v;
                    onChanged();
                  },
                ),
                _sliderRow(
                  'Clip Duration (Resize):',
                  '${clip.durationSec.toStringAsFixed(1)} s',
                  clip.durationSec,
                  0.5,
                  clip.sourceDurationSec.clamp(1.0, 3600.0),
                  const Color(0xFFA855F7),
                  (v) {
                    clip.durationSec = v;
                    onChanged();
                  },
                ),
                _sliderRow(
                  'Playback Speed:',
                  '${clip.speed.toStringAsFixed(2)}x',
                  clip.speed,
                  0.5,
                  2.5,
                  const Color(0xFF22D3EE),
                  (v) {
                    clip.speed = v;
                    onChanged();
                  },
                  divisions: 8,
                ),
              ],
            ),
          ),

          // Audio Track Controls (Volume + Fade In / Fade Out)
          if (clip.hasAudio)
            _card(
              'Audio Track (A1) & Fade Controls',
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _sliderRow(
                    'Audio Volume:',
                    clip.isAudioMuted
                        ? 'Muted'
                        : '${(clip.volume * 100).round()}%',
                    clip.volume,
                    0.0,
                    3.0,
                    Colors.greenAccent,
                    (v) {
                      clip.volume = v;
                      clip.isAudioMuted = v <= 0.01;
                      onChanged();
                    },
                  ),
                  _sliderRow(
                    'Audio Fade In:',
                    '${clip.fadeInSec.toStringAsFixed(1)} s',
                    clip.fadeInSec,
                    0.0,
                    5.0,
                    const Color(0xFF06B6D4),
                    (v) {
                      clip.fadeInSec = v;
                      onChanged();
                    },
                    divisions: 50,
                  ),
                  _sliderRow(
                    'Audio Fade Out:',
                    '${clip.fadeOutSec.toStringAsFixed(1)} s',
                    clip.fadeOutSec,
                    0.0,
                    5.0,
                    const Color(0xFFA855F7),
                    (v) {
                      clip.fadeOutSec = v;
                      onChanged();
                    },
                    divisions: 50,
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            clip.isAudioMuted = !clip.isAudioMuted;
                            onChanged();
                          },
                          icon: Icon(
                              clip.isAudioMuted
                                  ? Icons.volume_up_rounded
                                  : Icons.volume_off_rounded,
                              size: 14),
                          label: Text(clip.isAudioMuted ? 'Unmute' : 'Mute',
                              style: const TextStyle(fontSize: 11)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.redAccent),
                          onPressed: onDeleteClipAudio,
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 14),
                          label: const Text('Remove Audio',
                              style: TextStyle(fontSize: 11)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

          ElevatedButton.icon(
            onPressed: isProcessing ? null : onApplyClipEdits,
            icon: const Icon(Icons.check_circle_outline_rounded, size: 16),
            label: const Text('Render & Apply Clip Edits'),
          ),
        ],
      );
    }

    // 2. Selected Overlay Layer (V2+ Text/Image or A2+ Audio)
    final l = selectedLayer;
    if (l == null) {
      return _card(
        'Properties Inspector (Premiere Pro)',
        Column(
          children: [
            const SizedBox(height: 14),
            Icon(Icons.tune_rounded,
                size: 38, color: Colors.white.withAlpha(60)),
            const SizedBox(height: 10),
            const Text('Nothing Selected',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text(
              'Click any video clip (V1), linked audio (A1), or overlay layer on the timeline to edit Position, Scale, Rotation, Opacity, Audio Fade, or Delete.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: Colors.white54),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => onAddLayer('image'),
                    icon: const Icon(Icons.image_rounded, size: 14),
                    label: const Text('+ Image'),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => onAddLayer('text'),
                    icon: const Icon(Icons.title_rounded, size: 14),
                    label: const Text('+ Text'),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => onAddLayer('audio'),
                    icon: const Icon(Icons.audiotrack_rounded, size: 14),
                    label: const Text('+ Audio'),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final style = selectedLayerStyle ?? LayerStyle();
    final duration = (l.endSec - l.startSec).clamp(0.5, 9999.0);

    return _card(
      'Selected ${l.type.toUpperCase()} Layer Properties',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(l.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.bold)),
              ),
              IconButton(
                tooltip: 'Delete Layer',
                icon: const Icon(Icons.delete_outline_rounded,
                    color: Colors.redAccent, size: 18),
                onPressed: onDeleteLayer,
              ),
            ],
          ),
          const Divider(height: 12),
          _sliderRow(
            'Start Time:',
            '${l.startSec.toStringAsFixed(1)} s',
            l.startSec,
            0.0,
            totalSec,
            const Color(0xFF06B6D4),
            (v) {
              l.startSec = v;
              l.endSec = v + duration;
              onChanged();
            },
          ),
          _sliderRow(
            'Duration (Resize):',
            '${duration.toStringAsFixed(1)} s',
            duration,
            0.5,
            totalSec.clamp(5.0, 300.0),
            const Color(0xFFA855F7),
            (v) {
              l.endSec = l.startSec + v;
              onChanged();
            },
          ),
          if (l.type == 'audio') ...[
            _sliderRow(
              'Audio Fade In:',
              '${style.fadeInSec.toStringAsFixed(1)} s',
              style.fadeInSec,
              0.0,
              5.0,
              Colors.greenAccent,
              (v) {
                style.fadeInSec = v;
                onChanged();
              },
              divisions: 50,
            ),
            _sliderRow(
              'Audio Fade Out:',
              '${style.fadeOutSec.toStringAsFixed(1)} s',
              style.fadeOutSec,
              0.0,
              5.0,
              const Color(0xFF06B6D4),
              (v) {
                style.fadeOutSec = v;
                onChanged();
              },
              divisions: 50,
            ),
          ],
          if (l.type == 'text') ...[
            TextField(
              controller: textController,
              decoration: const InputDecoration(labelText: 'Edit Text (Live)'),
              onChanged: (v) {
                l.content = v;
                l.name = v.isEmpty ? 'Text' : v;
                onChanged();
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: l.color,
              decoration: const InputDecoration(labelText: 'Text Color'),
              items: const [
                DropdownMenuItem(value: 'white', child: Text('White')),
                DropdownMenuItem(value: 'yellow', child: Text('Yellow')),
                DropdownMenuItem(value: 'cyan', child: Text('Cyan')),
                DropdownMenuItem(value: 'red', child: Text('Red')),
                DropdownMenuItem(value: 'black', child: Text('Black')),
              ],
              onChanged: (v) {
                l.color = v ?? 'white';
                onChanged();
              },
            ),
            const SizedBox(height: 8),
          ],
          if (l.type != 'audio') ...[
            _sliderRow(
              'Position X:',
              '${(l.xPos * 100).round()}%',
              l.xPos,
              0.0,
              1.0,
              const Color(0xFF06B6D4),
              (v) {
                l.xPos = v;
                l.position = 'custom';
                onChanged();
              },
            ),
            _sliderRow(
              'Position Y:',
              '${(l.yPos * 100).round()}%',
              l.yPos,
              0.0,
              1.0,
              const Color(0xFFA855F7),
              (v) {
                l.yPos = v;
                l.position = 'custom';
                onChanged();
              },
            ),
            _sliderRow(
              l.type == 'image' ? 'Scale / Width:' : 'Font Size:',
              '${l.size} px',
              l.size.toDouble(),
              l.type == 'image' ? 40.0 : 16.0,
              l.type == 'image' ? 600.0 : 120.0,
              const Color(0xFF06B6D4),
              (v) {
                l.size = v.round();
                onChanged();
              },
            ),
            _sliderRow(
              'Rotation:',
              '${style.rotation.round()}°',
              style.rotation,
              -180.0,
              180.0,
              const Color(0xFF22D3EE),
              (v) {
                style.rotation = v;
                onChanged();
              },
            ),
            _sliderRow(
              'Opacity:',
              '${(style.opacity * 100).round()}%',
              style.opacity,
              0.0,
              1.0,
              const Color(0xFFA855F7),
              (v) {
                style.opacity = v;
                onChanged();
              },
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final preset in const [
                  ('Top-L', 'top_left'),
                  ('Center', 'center'),
                  ('Top-R', 'top_right'),
                  ('Bot-L', 'bottom_left'),
                  ('Bottom', 'bottom'),
                  ('Bot-R', 'bottom_right'),
                ])
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () {
                      final xy = TimelineLayer.presetToXY(preset.$2);
                      l.position = preset.$2;
                      l.xPos = xy.$1;
                      l.yPos = xy.$2;
                      onChanged();
                    },
                    child:
                        Text(preset.$1, style: const TextStyle(fontSize: 10.5)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
