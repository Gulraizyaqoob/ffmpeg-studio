import 'package:flutter/material.dart';
import '../models/editor_models.dart';
import '../services/ffmpeg_service.dart';
import 'color_picker_dialog.dart';

class PropertiesPanel extends StatelessWidget {
  final VideoClipItem? selectedClip;
  final String selectedClipTarget; // 'video' or 'audio'
  final TimelineLayer? selectedLayer;
  final LayerStyle? selectedLayerStyle;
  final CaptionItem? selectedCaption;
  final CaptionTrackStyle? captionStyle;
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
  final VoidCallback? onDeleteCaption;
  final void Function(String type) onAddLayer;
  final void Function(String shapeType)? onAddShape;

  const PropertiesPanel({
    super.key,
    required this.selectedClip,
    required this.selectedClipTarget,
    required this.selectedLayer,
    required this.selectedLayerStyle,
    this.selectedCaption,
    this.captionStyle,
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
    this.onDeleteCaption,
    required this.onAddLayer,
    this.onAddShape,
  });

  Widget _card(String title, Widget child, {Color accent = const Color(0xFF22D3EE)}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withAlpha(15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
              color: accent,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _sliderRow({
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    int? divisions,
    Color activeColor = const Color(0xFF06B6D4),
    required void Function(double) onChangedVal,
  }) {
    final safeVal = value.clamp(min, max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
            Text(
              valueText,
              style: TextStyle(
                fontSize: 11.5,
                fontFamily: 'Consolas',
                fontWeight: FontWeight.bold,
                color: activeColor,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: const SliderThemeData(
            trackHeight: 3.5,
            thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
          ),
          child: Slider(
            value: safeVal,
            min: min,
            max: max,
            divisions: divisions,
            activeColor: activeColor,
            inactiveColor: Colors.white12,
            onChanged: isProcessing ? null : onChangedVal,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (selectedCaption != null && captionStyle != null) {
      return _buildCaptionInspector(context, selectedCaption!, captionStyle!);
    }
    if (selectedLayer != null) {
      return _buildLayerInspector(
        context,
        selectedLayer!,
        selectedLayerStyle ?? LayerStyle(),
      );
    }
    if (selectedClip != null) {
      return _buildClipInspector(context, selectedClip!);
    }
    return _buildEmptyInspector();
  }

  Widget _buildEmptyInspector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(
          'Inspector — Nothing Selected',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Click any Video (V1), Audio (A1), Caption (C1), Text, or Shape block on the timeline to inspect & edit its properties.',
                style: TextStyle(fontSize: 12, color: Colors.white60, height: 1.4),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: isProcessing ? null : () => onAddLayer('text'),
                    icon: const Icon(Icons.title_rounded, size: 15),
                    label: const Text('+ Text'),
                  ),
                  OutlinedButton.icon(
                    onPressed: isProcessing ? null : () => onAddLayer('image'),
                    icon: const Icon(Icons.image_rounded, size: 15),
                    label: const Text('+ Image'),
                  ),
                  OutlinedButton.icon(
                    onPressed: isProcessing ? null : () => onAddLayer('audio'),
                    icon: const Icon(Icons.audiotrack_rounded, size: 15),
                    label: const Text('+ Audio'),
                  ),
                  if (onAddShape != null)
                    OutlinedButton.icon(
                      onPressed:
                          isProcessing ? null : () => onAddShape!('rectangle'),
                      icon: const Icon(Icons.category_rounded,
                          size: 15, color: Colors.amberAccent),
                      label: const Text('+ Shape'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// C1 Caption Block Inspector (Non-Destructive Quick Edit)
  Widget _buildCaptionInspector(
    BuildContext context,
    CaptionItem cap,
    CaptionTrackStyle style,
  ) {
    final maxDur = totalSec.clamp(10.0, 9999.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(
          'Selected Caption Block (C1 Track)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                cap.timecode,
                style: const TextStyle(
                  fontSize: 11,
                  fontFamily: 'Consolas',
                  color: Color(0xFF06B6D4),
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: ValueKey('prop_cap_${cap.id}'),
                initialValue: cap.text,
                maxLines: 3,
                textDirection:
                    style.isRtl ? TextDirection.rtl : TextDirection.ltr,
                decoration: const InputDecoration(labelText: 'Caption Text'),
                onChanged: (v) {
                  cap.text = v;
                  onChanged();
                },
              ),
              const SizedBox(height: 10),
              _sliderRow(
                label: 'Start Time',
                valueText: '${cap.startSec.toStringAsFixed(2)}s',
                value: cap.startSec,
                min: 0.0,
                max: (cap.endSec - 0.2).clamp(0.1, maxDur),
                onChangedVal: (v) {
                  cap.startSec = v;
                  onChanged();
                },
              ),
              _sliderRow(
                label: 'End Time',
                valueText: '${cap.endSec.toStringAsFixed(2)}s',
                value: cap.endSec,
                min: (cap.startSec + 0.2).clamp(0.2, maxDur),
                max: maxDur,
                onChangedVal: (v) {
                  cap.endSec = v;
                  onChanged();
                },
              ),
              if (onDeleteCaption != null) ...[
                const SizedBox(height: 4),
                OutlinedButton.icon(
                  onPressed: isProcessing ? null : onDeleteCaption,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: BorderSide(color: Colors.redAccent.withAlpha(110)),
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 15),
                  label: const Text('Delete This Caption'),
                ),
              ],
            ],
          ),
          accent: const Color(0xFFFACC15),
        ),
        _card(
          'Caption Track Style & Animation',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: CaptionTrackStyle.animationTemplates
                        .containsKey(style.animationTemplate)
                    ? style.animationTemplate
                    : 'pop_up',
                decoration:
                    const InputDecoration(labelText: 'Animation Template'),
                items: CaptionTrackStyle.animationTemplates.entries
                    .map((e) =>
                        DropdownMenuItem(value: e.key, child: Text(e.value)))
                    .toList(),
                onChanged: isProcessing
                    ? null
                    : (v) {
                        style.animationTemplate = v ?? 'pop_up';
                        onChanged();
                      },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: StudioColorSwatchButton(
                      label: 'Text Color',
                      color: ColorUtils.parseColor(style.textColorHex),
                      enabled: !isProcessing,
                      onColorPicked: (c) {
                        style.textColorHex = ColorUtils.toHex(c);
                        onChanged();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StudioColorSwatchButton(
                      label: 'Box Color',
                      color: ColorUtils.parseColor(style.bgColorHex,
                          fallback: Colors.black),
                      enabled: !isProcessing,
                      onColorPicked: (c) {
                        style.bgColorHex = ColorUtils.toHex(c);
                        onChanged();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Caption Stroke / Outline',
                    style: TextStyle(fontSize: 12)),
                value: style.hasStroke,
                activeColor: const Color(0xFF06B6D4),
                onChanged: isProcessing
                    ? null
                    : (v) {
                        style.hasStroke = v;
                        onChanged();
                      },
              ),
              if (style.hasStroke) ...[
                StudioColorSwatchButton(
                  label: 'Stroke Color',
                  color: ColorUtils.parseColor(style.strokeColorHex,
                      fallback: Colors.black),
                  enabled: !isProcessing,
                  onColorPicked: (c) {
                    style.strokeColorHex = ColorUtils.toHex(c);
                    onChanged();
                  },
                ),
                const SizedBox(height: 6),
                _sliderRow(
                  label: 'Stroke Width',
                  valueText: '${style.strokeWidth.toStringAsFixed(1)} px',
                  value: style.strokeWidth,
                  min: 0.5,
                  max: 8.0,
                  divisions: 15,
                  activeColor: const Color(0xFFA855F7),
                  onChangedVal: (v) {
                    style.strokeWidth = v;
                    onChanged();
                  },
                ),
              ],
              _sliderRow(
                label: 'Font Size',
                valueText: '${style.fontSize.round()} px',
                value: style.fontSize,
                min: 16,
                max: 48,
                divisions: 32,
                onChangedVal: (v) {
                  style.fontSize = v;
                  onChanged();
                },
              ),
              _sliderRow(
                label: 'Vertical Position',
                valueText: '${(style.yPosition * 100).round()}%',
                value: style.yPosition,
                min: 0.10,
                max: 0.92,
                activeColor: const Color(0xFFA855F7),
                onChangedVal: (v) {
                  style.yPosition = v;
                  onChanged();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Overlay Layer Inspector (Shape w/ Fill & Stroke, Text w/ Color Picker & Stroke, Image, Audio)
  Widget _buildLayerInspector(
    BuildContext context,
    TimelineLayer layer,
    LayerStyle style,
  ) {
    final maxDur = totalSec.clamp(10.0, 9999.0);
    final isShape = layer.type == 'shape';
    final isText = layer.type == 'text';
    final isAudio = layer.type == 'audio';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. SHAPE PROPERTIES (Fill Color, Fill Opacity, Shape Type, Stroke ON/OFF, Stroke Color & Width)
        if (isShape)
          _card(
            'Shape Style — Fill & Stroke',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: const [
                    'rectangle',
                    'circle',
                    'rounded_box',
                    'line'
                  ].contains(layer.content)
                      ? layer.content
                      : 'rectangle',
                  decoration: const InputDecoration(labelText: 'Shape Type'),
                  items: const [
                    DropdownMenuItem(
                        value: 'rectangle', child: Text('Rectangle Box')),
                    DropdownMenuItem(
                        value: 'circle', child: Text('Circle / Badge')),
                    DropdownMenuItem(
                        value: 'rounded_box',
                        child: Text('Rounded Callout Box')),
                    DropdownMenuItem(
                        value: 'line', child: Text('Accent Divider Line')),
                  ],
                  onChanged: isProcessing
                      ? null
                      : (v) {
                          layer.content = v ?? 'rectangle';
                          const names = {
                            'rectangle': 'Rectangle Box',
                            'circle': 'Circle Shape',
                            'rounded_box': 'Rounded Box',
                            'line': 'Accent Line',
                          };
                          layer.name = names[layer.content] ?? 'Shape';
                          onChanged();
                        },
                ),
                const SizedBox(height: 10),
                StudioColorSwatchButton(
                  label: 'Shape Fill Color',
                  color: ColorUtils.parseColor(layer.color,
                      fallback: const Color(0xFF06B6D4)),
                  enabled: !isProcessing,
                  onColorPicked: (c) {
                    layer.color = ColorUtils.toHex(c);
                    onChanged();
                  },
                ),
                const SizedBox(height: 8),
                _sliderRow(
                  label: 'Fill Opacity',
                  valueText: '${(layer.bgOpacity * 100).round()}%',
                  value: layer.bgOpacity,
                  min: 0.0,
                  max: 1.0,
                  divisions: 20,
                  onChangedVal: (v) {
                    layer.bgOpacity = v;
                    onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Shape Size',
                  valueText: '${layer.size} px',
                  value: layer.size.toDouble(),
                  min: 30,
                  max: 600,
                  activeColor: Colors.amberAccent,
                  onChangedVal: (v) {
                    layer.size = v.round();
                    onChanged();
                  },
                ),
                const Divider(height: 16, color: Colors.white12),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enable Stroke / Border',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    style.hasStroke
                        ? 'Border active (${style.strokeWidth.round()} px)'
                        : 'No border (fill only)',
                    style: const TextStyle(fontSize: 10.5, color: Colors.white54),
                  ),
                  value: style.hasStroke,
                  activeColor: Colors.amberAccent,
                  onChanged: isProcessing
                      ? null
                      : (v) {
                          style.hasStroke = v;
                          onChanged();
                        },
                ),
                if (style.hasStroke) ...[
                  const SizedBox(height: 6),
                  StudioColorSwatchButton(
                    label: 'Stroke Color',
                    color: ColorUtils.parseColor(style.strokeColor,
                        fallback: Colors.white),
                    enabled: !isProcessing,
                    onColorPicked: (c) {
                      style.strokeColor = ColorUtils.toHex(c);
                      onChanged();
                    },
                  ),
                  const SizedBox(height: 8),
                  _sliderRow(
                    label: 'Stroke Width',
                    valueText: '${style.strokeWidth.toStringAsFixed(1)} px',
                    value: style.strokeWidth,
                    min: 1.0,
                    max: 24.0,
                    divisions: 23,
                    activeColor: const Color(0xFFA855F7),
                    onChangedVal: (v) {
                      style.strokeWidth = v;
                      onChanged();
                    },
                  ),
                ],
              ],
            ),
            accent: Colors.amberAccent,
          ),

        // 2. TEXT LAYER QUICK PROPERTIES
        if (isText)
          _card(
            'Text Layer Style & Stroke',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: textController,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Text Content'),
                  onChanged: (v) {
                    layer.content = v;
                    layer.name = v.isEmpty ? 'Text' : v;
                    onChanged();
                  },
                ),
                const SizedBox(height: 10),
                StudioColorSwatchButton(
                  label: 'Text Color',
                  color: ColorUtils.parseColor(layer.color),
                  enabled: !isProcessing,
                  onColorPicked: (c) {
                    layer.color = ColorUtils.toHex(c);
                    onChanged();
                  },
                ),
                const SizedBox(height: 8),
                _sliderRow(
                  label: 'Font Size',
                  valueText: '${layer.size} px',
                  value: layer.size.toDouble(),
                  min: 16,
                  max: 140,
                  onChangedVal: (v) {
                    layer.size = v.round();
                    onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Background Box Opacity',
                  valueText: '${(layer.bgOpacity * 100).round()}%',
                  value: layer.bgOpacity,
                  min: 0.0,
                  max: 1.0,
                  divisions: 20,
                  activeColor: const Color(0xFFA855F7),
                  onChangedVal: (v) {
                    layer.bgOpacity = v;
                    onChanged();
                  },
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Text Stroke / Outline',
                      style: TextStyle(fontSize: 12)),
                  value: style.hasStroke,
                  activeColor: const Color(0xFF06B6D4),
                  onChanged: isProcessing
                      ? null
                      : (v) {
                          style.hasStroke = v;
                          onChanged();
                        },
                ),
                if (style.hasStroke) ...[
                  StudioColorSwatchButton(
                    label: 'Stroke Color',
                    color: ColorUtils.parseColor(style.strokeColor,
                        fallback: Colors.black),
                    enabled: !isProcessing,
                    onColorPicked: (c) {
                      style.strokeColor = ColorUtils.toHex(c);
                      onChanged();
                    },
                  ),
                  const SizedBox(height: 6),
                  _sliderRow(
                    label: 'Stroke Width',
                    valueText: '${style.strokeWidth.toStringAsFixed(1)} px',
                    value: style.strokeWidth,
                    min: 1.0,
                    max: 12.0,
                    divisions: 22,
                    activeColor: const Color(0xFFA855F7),
                    onChangedVal: (v) {
                      style.strokeWidth = v;
                      onChanged();
                    },
                  ),
                ],
              ],
            ),
            accent: const Color(0xFFA855F7),
          ),

        // 3. IMAGE / LOGO SIZE
        if (layer.type == 'image')
          _card(
            'Image / Logo Layer (${layer.name})',
            _sliderRow(
              label: 'Image Width',
              valueText: '${layer.size} px',
              value: layer.size.toDouble(),
              min: 40,
              max: 800,
              onChangedVal: (v) {
                layer.size = v.round();
                onChanged();
              },
            ),
          ),

        // 4. VISUAL TRANSFORM (Position, Rotation, Overall Opacity)
        if (!isAudio)
          _card(
            'Transform & Position',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sliderRow(
                  label: 'Position X',
                  valueText: '${(layer.xPos * 100).round()}%',
                  value: layer.xPos,
                  min: 0.0,
                  max: 1.0,
                  onChangedVal: (v) {
                    layer.xPos = v;
                    layer.position = 'custom';
                    onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Position Y',
                  valueText: '${(layer.yPos * 100).round()}%',
                  value: layer.yPos,
                  min: 0.0,
                  max: 1.0,
                  onChangedVal: (v) {
                    layer.yPos = v;
                    layer.position = 'custom';
                    onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Rotation',
                  valueText: '${style.rotation.round()}°',
                  value: style.rotation,
                  min: -180.0,
                  max: 180.0,
                  activeColor: const Color(0xFFA855F7),
                  onChangedVal: (v) {
                    style.rotation = v;
                    onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Overall Opacity',
                  valueText: '${(style.opacity * 100).round()}%',
                  value: style.opacity,
                  min: 0.0,
                  max: 1.0,
                  divisions: 20,
                  onChangedVal: (v) {
                    style.opacity = v;
                    onChanged();
                  },
                ),
              ],
            ),
          ),

        // 5. TIMING & DELETE
        _card(
          'Layer Timing (${layer.type.toUpperCase()})',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sliderRow(
                label: 'Start Time',
                valueText: '${layer.startSec.toStringAsFixed(1)}s',
                value: layer.startSec,
                min: 0.0,
                max: (layer.endSec - 0.3).clamp(0.1, maxDur),
                onChangedVal: (v) {
                  layer.startSec = v;
                  onChanged();
                },
              ),
              _sliderRow(
                label: 'End Time',
                valueText: '${layer.endSec.toStringAsFixed(1)}s',
                value: layer.endSec,
                min: (layer.startSec + 0.3).clamp(0.3, maxDur),
                max: maxDur,
                onChangedVal: (v) {
                  layer.endSec = v;
                  onChanged();
                },
              ),
              if (isAudio) ...[
                _sliderRow(
                  label: 'Audio Fade In',
                  valueText: '${style.fadeInSec.toStringAsFixed(1)}s',
                  value: style.fadeInSec,
                  min: 0.0,
                  max: 5.0,
                  divisions: 20,
                  activeColor: Colors.greenAccent,
                  onChangedVal: (v) {
                    style.fadeInSec = v;
                    onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Audio Fade Out',
                  valueText: '${style.fadeOutSec.toStringAsFixed(1)}s',
                  value: style.fadeOutSec,
                  min: 0.0,
                  max: 5.0,
                  divisions: 20,
                  activeColor: Colors.greenAccent,
                  onChangedVal: (v) {
                    style.fadeOutSec = v;
                    onChanged();
                  },
                ),
              ],
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: isProcessing ? null : onDeleteLayer,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.redAccent,
                  side: BorderSide(color: Colors.redAccent.withAlpha(110)),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                label: const Text('Delete Layer (Backspace)'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Main Video (V1) & Audio (A1) Clip Inspector
  Widget _buildClipInspector(BuildContext context, VideoClipItem clip) {
    final isAudioFocus = selectedClipTarget == 'audio';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(
          isAudioFocus
              ? 'Audio Track (A1) — ${clip.name}'
              : 'Video Clip (V1) — ${clip.name}',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: isProcessing ? null : onSplitClip,
                      icon: const Icon(Icons.content_cut_rounded, size: 14),
                      label: const Text('Split', style: TextStyle(fontSize: 11.5)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: isProcessing ? null : onToggleClipLink,
                      icon: Icon(
                        clip.isAudioLinked
                            ? Icons.link_off_rounded
                            : Icons.link_rounded,
                        size: 14,
                      ),
                      label: Text(
                        clip.isAudioLinked ? 'Unlink A1' : 'Link A1',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (!isAudioFocus) ...[
                _sliderRow(
                  label: 'Scale / Zoom',
                  valueText: '${(clip.scale * 100).round()}%',
                  value: clip.scale,
                  min: 0.25,
                  max: 3.0,
                  onChangedVal: (v) {
                    clip.scale = v;
                    onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Rotation',
                  valueText: '${clip.rotation.round()}°',
                  value: clip.rotation,
                  min: -180.0,
                  max: 180.0,
                  activeColor: const Color(0xFFA855F7),
                  onChangedVal: (v) {
                    clip.rotation = v;
                    onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Position X',
                  valueText: '${(clip.xPos * 100).round()}%',
                  value: clip.xPos,
                  min: 0.0,
                  max: 1.0,
                  onChangedVal: (v) {
                    clip.xPos = v;
                    onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Position Y',
                  valueText: '${(clip.yPos * 100).round()}%',
                  value: clip.yPos,
                  min: 0.0,
                  max: 1.0,
                  onChangedVal: (v) {
                    clip.yPos = v;
                    onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Opacity',
                  valueText: '${(clip.opacity * 100).round()}%',
                  value: clip.opacity,
                  min: 0.0,
                  max: 1.0,
                  divisions: 20,
                  onChangedVal: (v) {
                    clip.opacity = v;
                    onChanged();
                  },
                ),
              ],
              _sliderRow(
                label: 'Playback Speed',
                valueText: '${clip.speed.toStringAsFixed(2)}x',
                value: clip.speed,
                min: 0.25,
                max: 4.0,
                divisions: 15,
                activeColor: Colors.amberAccent,
                onChangedVal: (v) {
                  clip.speed = v;
                  onChanged();
                },
              ),
              if (clip.hasAudio) ...[
                const Divider(height: 16, color: Colors.white12),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Mute Clip Audio (A1)',
                      style: TextStyle(fontSize: 12)),
                  value: clip.isAudioMuted,
                  activeColor: Colors.redAccent,
                  onChanged: isProcessing
                      ? null
                      : (v) {
                          clip.isAudioMuted = v;
                          onChanged();
                        },
                ),
                _sliderRow(
                  label: 'Clip Volume',
                  valueText: '${(clip.volume * 100).round()}%',
                  value: clip.volume,
                  min: 0.0,
                  max: 3.0,
                  divisions: 30,
                  activeColor: Colors.greenAccent,
                  onChangedVal: (v) {
                    clip.volume = v;
                    onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Audio Fade In',
                  valueText: '${clip.fadeInSec.toStringAsFixed(1)}s',
                  value: clip.fadeInSec,
                  min: 0.0,
                  max: 5.0,
                  divisions: 20,
                  activeColor: Colors.greenAccent,
                  onChangedVal: (v) {
                    clip.fadeInSec = v;
                    onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Audio Fade Out',
                  valueText: '${clip.fadeOutSec.toStringAsFixed(1)}s',
                  value: clip.fadeOutSec,
                  min: 0.0,
                  max: 5.0,
                  divisions: 20,
                  activeColor: Colors.greenAccent,
                  onChangedVal: (v) {
                    clip.fadeOutSec = v;
                    onChanged();
                  },
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: isProcessing
                        ? null
                        : () {
                            clip.scale = 1.0;
                            clip.rotation = 0.0;
                            clip.xPos = 0.5;
                            clip.yPos = 0.5;
                            clip.opacity = 1.0;
                            clip.speed = 1.0;
                            clip.volume = 1.0;
                            clip.fadeInSec = 0.0;
                            clip.fadeOutSec = 0.0;
                            onChanged();
                          },
                    child: const Text('Reset'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: isProcessing ? null : onApplyClipEdits,
                      icon: const Icon(Icons.check_circle_rounded, size: 15),
                      label: const Text('Render Clip Edits'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (clip.hasAudio)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: isProcessing ? null : onDeleteClipAudio,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.amberAccent,
                          side: BorderSide(
                              color: Colors.amberAccent.withAlpha(110)),
                        ),
                        icon: const Icon(Icons.volume_off_rounded, size: 14),
                        label: const Text('Remove A1',
                            style: TextStyle(fontSize: 11)),
                      ),
                    ),
                  if (clip.hasAudio) const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: isProcessing ? null : onDeleteClip,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                        side:
                            BorderSide(color: Colors.redAccent.withAlpha(110)),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 14),
                      label: const Text('Delete Clip',
                          style: TextStyle(fontSize: 11)),
                    ),
                  ),
                ],
              ),
            ],
          ),
          accent: isAudioFocus ? Colors.greenAccent : const Color(0xFF06B6D4),
        ),
      ],
    );
  }
}
