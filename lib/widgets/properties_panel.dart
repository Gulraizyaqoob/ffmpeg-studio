import 'package:flutter/material.dart';
import '../models/editor_models.dart';
import '../services/ffmpeg_service.dart';
import 'color_picker_dialog.dart';

/// Single Keyframe snapshot for animating properties (including Mask) over time
class KeyframePoint {
  final double timeSec;
  final double scale;
  final double rotation;
  final double xPos;
  final double yPos;
  final double opacity;
  final double blur;
  final double maskSize;
  final double maskX;
  final double maskY;

  KeyframePoint({
    required this.timeSec,
    required this.scale,
    required this.rotation,
    required this.xPos,
    required this.yPos,
    required this.opacity,
    required this.blur,
    this.maskSize = 0.65,
    this.maskX = 0.5,
    this.maskY = 0.5,
  });
}

/// Advanced Effects Data (Keyframes, Chroma Key, Blending Modes, Masks, Blur) per Clip/Layer
class AdvancedEffectsData {
  String blendMode;
  String maskType;
  double maskSize;
  double maskX;
  double maskY;
  double maskFeather;
  bool maskInvert;
  String blurType;
  double blurStrength;

  // Chroma Key (Green / Blue Screen Removal)
  bool chromaKeyEnabled;
  String chromaKeyColor; // 'green' or 'blue'
  double chromaSimilarity; // 0.05 to 0.60
  double chromaBlend; // 0.00 to 0.40
  bool chromaDespill;

  final List<KeyframePoint> keyframes;

  AdvancedEffectsData({
    this.blendMode = 'normal',
    this.maskType = 'none',
    this.maskSize = 0.65,
    this.maskX = 0.5,
    this.maskY = 0.5,
    this.maskFeather = 5.0,
    this.maskInvert = false,
    this.blurType = 'gaussian',
    this.blurStrength = 0.0,
    this.chromaKeyEnabled = false,
    this.chromaKeyColor = 'green',
    this.chromaSimilarity = 0.25,
    this.chromaBlend = 0.10,
    this.chromaDespill = true,
    List<KeyframePoint>? keyframes,
  }) : keyframes = keyframes ?? [];

  bool get hasAnyActiveEffect =>
      chromaKeyEnabled ||
      maskType != 'none' ||
      blurStrength > 0.1 ||
      blendMode != 'normal' ||
      keyframes.isNotEmpty;

  void reset() {
    blendMode = 'normal';
    maskType = 'none';
    maskSize = 0.65;
    maskX = 0.5;
    maskY = 0.5;
    maskFeather = 5.0;
    maskInvert = false;
    blurType = 'gaussian';
    blurStrength = 0.0;
    chromaKeyEnabled = false;
    chromaKeyColor = 'green';
    chromaSimilarity = 0.25;
    chromaBlend = 0.10;
    chromaDespill = true;
    keyframes.clear();
  }
}

/// Shared store so HomeScreen & FFmpegService can also read these effects
class EffectsStore {
  static final Map<String, AdvancedEffectsData> _items = {};

  static AdvancedEffectsData of(String id) {
    return _items.putIfAbsent(id, () => AdvancedEffectsData());
  }

  static void remove(String id) => _items.remove(id);
}

class PropertiesPanel extends StatefulWidget {
  final VideoClipItem? selectedClip;
  final String selectedClipTarget; // 'video' or 'audio'
  final TimelineLayer? selectedLayer;
  final LayerStyle? selectedLayerStyle;
  final CaptionItem? selectedCaption;
  final CaptionTrackStyle? captionStyle;
  final double totalSec;
  final double currentSec;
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
  final void Function(double sec)? onSeek;
  final void Function(TimelineLayer layer)? onRemoveImageBackground;

  const PropertiesPanel({
    super.key,
    required this.selectedClip,
    required this.selectedClipTarget,
    required this.selectedLayer,
    required this.selectedLayerStyle,
    this.selectedCaption,
    this.captionStyle,
    required this.totalSec,
    this.currentSec = 0.0,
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
    this.onSeek,
    this.onRemoveImageBackground,
  });

  @override
  State<PropertiesPanel> createState() => _PropertiesPanelState();
}

class _PropertiesPanelState extends State<PropertiesPanel> {
  // Sub-tabs for Video Clips: 0 = Basic, 1 = Effects, 2 = Audio
  int _clipSubTab = 0;
  // Sub-tabs for Visual Layers: 0 = Basic, 1 = Effects
  int _layerSubTab = 0;

  // Collapsible Accordion state per card key
  final Map<String, bool> _expandedCards = {
    'clip_transform': true,
    'clip_speed': true,
    'clip_audio': true,
    'keyframes': true,
    'chroma_key': true,
    'mask': true,
    'blend': false,
    'blur': false,
    'layer_style': true,
    'layer_transform': true,
    'layer_timing': true,
    'cap_block': true,
    'cap_style': true,
  };

  @override
  void initState() {
    super.initState();
    if (widget.selectedClipTarget == 'audio') {
      _clipSubTab = 2;
    }
  }

  @override
  void didUpdateWidget(covariant PropertiesPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedClipTarget != oldWidget.selectedClipTarget) {
      if (widget.selectedClipTarget == 'audio') {
        _clipSubTab = 2;
      } else if (_clipSubTab == 2) {
        _clipSubTab = 0;
      }
    }
    if (widget.selectedLayer?.id != oldWidget.selectedLayer?.id &&
        widget.selectedLayer != null) {
      _layerSubTab = 0;
    }
  }

  bool _isExpanded(String key, {bool defaultOpen = true}) {
    return _expandedCards[key] ?? defaultOpen;
  }

  void _toggleCard(String key, {bool defaultOpen = true}) {
    setState(() {
      _expandedCards[key] = !(_expandedCards[key] ?? defaultOpen);
    });
  }

  bool _hasKeyframeAtCurrent(AdvancedEffectsData fx) {
    return fx.keyframes.any((k) => (k.timeSec - widget.currentSec).abs() < 0.06);
  }

  void _toggleOrAddKeyframe({
    required AdvancedEffectsData fx,
    required double scale,
    required double rotation,
    required double xPos,
    required double yPos,
    required double opacity,
    bool allowRemoveIfIdentical = true,
  }) {
    final t = double.parse(widget.currentSec.toStringAsFixed(2));
    final existingIdx =
        fx.keyframes.indexWhere((k) => (k.timeSec - t).abs() < 0.06);

    if (existingIdx != -1 && allowRemoveIfIdentical) {
      final k = fx.keyframes[existingIdx];
      final same = (k.scale - scale).abs() < 0.005 &&
          (k.rotation - rotation).abs() < 0.5 &&
          (k.xPos - xPos).abs() < 0.005 &&
          (k.yPos - yPos).abs() < 0.005 &&
          (k.opacity - opacity).abs() < 0.005 &&
          (k.blur - fx.blurStrength).abs() < 0.1 &&
          (k.maskSize - fx.maskSize).abs() < 0.005 &&
          (k.maskX - fx.maskX).abs() < 0.005 &&
          (k.maskY - fx.maskY).abs() < 0.005;
      if (same) {
        fx.keyframes.removeAt(existingIdx);
        widget.onChanged();
        return;
      }
    }

    fx.keyframes.removeWhere((k) => (k.timeSec - t).abs() < 0.06);
    fx.keyframes.add(KeyframePoint(
      timeSec: t,
      scale: scale,
      rotation: rotation,
      xPos: xPos,
      yPos: yPos,
      opacity: opacity,
      blur: fx.blurStrength,
      maskSize: fx.maskSize,
      maskX: fx.maskX,
      maskY: fx.maskY,
    ));
    fx.keyframes.sort((a, b) => a.timeSec.compareTo(b.timeSec));
    widget.onChanged();
  }

  Widget _subTabBar({
    required List<({int index, IconData icon, String label, bool hasBadge})> tabs,
    required int currentIndex,
    required void Function(int) onSelect,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFF090E1A),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withAlpha(18)),
      ),
      child: Row(
        children: [
          for (final t in tabs)
            Expanded(
              child: InkWell(
                onTap: () => onSelect(t.index),
                borderRadius: BorderRadius.circular(6),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                  decoration: BoxDecoration(
                    gradient: currentIndex == t.index
                        ? const LinearGradient(
                            colors: [Color(0xFF06B6D4), Color(0xFF7C3AED)],
                          )
                        : null,
                    color: currentIndex == t.index ? null : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        t.icon,
                        size: 12.5,
                        color: currentIndex == t.index
                            ? Colors.white
                            : Colors.white60,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        t.label,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: currentIndex == t.index
                              ? FontWeight.bold
                              : FontWeight.w500,
                          color: currentIndex == t.index
                              ? Colors.white
                              : Colors.white60,
                        ),
                      ),
                      if (t.hasBadge) ...[
                        const SizedBox(width: 4),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: currentIndex == t.index
                                ? const Color(0xFFFACC15)
                                : const Color(0xFF22C55E),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _collapsibleCard({
    required String cardKey,
    required String title,
    required Widget child,
    IconData? icon,
    Color accent = const Color(0xFF22D3EE),
    bool isActive = false,
    String? badgeText,
    VoidCallback? onResetCard,
    bool defaultOpen = true,
  }) {
    final open = _isExpanded(cardKey, defaultOpen: defaultOpen);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: isActive ? accent.withAlpha(95) : Colors.white.withAlpha(16),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => _toggleCard(cardKey, defaultOpen: defaultOpen),
            borderRadius: BorderRadius.vertical(
              top: const Radius.circular(9),
              bottom: Radius.circular(open ? 0 : 9),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7.5),
              decoration: BoxDecoration(
                color: open
                    ? const Color(0xFF131D33)
                    : const Color(0xFF0F172A),
                borderRadius: BorderRadius.vertical(
                  top: const Radius.circular(9),
                  bottom: Radius.circular(open ? 0 : 9),
                ),
                border: open
                    ? Border(
                        bottom: BorderSide(color: Colors.white.withAlpha(14)))
                    : null,
              ),
              child: Row(
                children: [
                  Icon(
                    open
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.keyboard_arrow_right_rounded,
                    size: 16,
                    color: Colors.white54,
                  ),
                  const SizedBox(width: 4),
                  if (icon != null) ...[
                    Icon(icon, size: 13.5, color: accent),
                    const SizedBox(width: 5),
                  ],
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: accent,
                      ),
                    ),
                  ),
                  if (badgeText != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5.5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: accent.withAlpha(32),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: accent.withAlpha(110)),
                      ),
                      child: Text(
                        badgeText,
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.bold,
                          color: accent,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                  ] else if (isActive) ...[
                    Container(
                      width: 6.5,
                      height: 6.5,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (onResetCard != null && isActive)
                    Tooltip(
                      message: 'Reset $title',
                      child: InkWell(
                        onTap: widget.isProcessing ? null : onResetCard,
                        borderRadius: BorderRadius.circular(4),
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(Icons.restart_alt_rounded,
                              size: 13.5, color: Colors.white60),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
              child: child,
            ),
        ],
      ),
    );
  }

  /// Pro Slider Row with inline Value Badge + Per-Property Reset (↺) + Keyframe Diamond (◇ / ◆)
  Widget _sliderRow({
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    int? divisions,
    double? defaultValue,
    VoidCallback? onReset,
    bool? keyframeActive,
    VoidCallback? onKeyframeTap,
    Color activeColor = const Color(0xFF06B6D4),
    required void Function(double) onChangedVal,
  }) {
    final safeVal = value.clamp(min, max);
    final isModified = defaultValue != null &&
        (value - defaultValue).abs() > ((max - min) * 0.003).clamp(0.005, 0.5);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5, color: Colors.white70),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(
                color: const Color(0xFF090E1A),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: isModified
                      ? activeColor.withAlpha(110)
                      : Colors.white.withAlpha(16),
                ),
              ),
              child: Text(
                valueText,
                style: TextStyle(
                  fontSize: 10,
                  fontFamily: 'Consolas',
                  fontWeight: FontWeight.bold,
                  color: activeColor,
                ),
              ),
            ),
            if (onReset != null || defaultValue != null) ...[
              const SizedBox(width: 4),
              Tooltip(
                message: 'Reset $label',
                child: InkWell(
                  onTap: (widget.isProcessing || !isModified)
                      ? null
                      : () {
                          if (onReset != null) {
                            onReset();
                          } else if (defaultValue != null) {
                            onChangedVal(defaultValue);
                          }
                        },
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      Icons.restart_alt_rounded,
                      size: 13,
                      color: isModified ? Colors.white70 : Colors.white24,
                    ),
                  ),
                ),
              ),
            ],
            if (onKeyframeTap != null) ...[
              const SizedBox(width: 2),
              Tooltip(
                message: (keyframeActive ?? false)
                    ? 'Update / Remove Keyframe at ${widget.currentSec.toStringAsFixed(1)}s'
                    : 'Add Keyframe at ${widget.currentSec.toStringAsFixed(1)}s',
                child: InkWell(
                  onTap: widget.isProcessing ? null : onKeyframeTap,
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      (keyframeActive ?? false)
                          ? Icons.diamond_rounded
                          : Icons.diamond_outlined,
                      size: 13,
                      color: (keyframeActive ?? false)
                          ? const Color(0xFFFACC15)
                          : Colors.white38,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        SliderTheme(
          data: const SliderThemeData(
            trackHeight: 2.8,
            thumbShape: RoundSliderThumbShape(enabledThumbRadius: 5.0),
            overlayShape: RoundSliderOverlayShape(overlayRadius: 10),
          ),
          child: Slider(
            value: safeVal,
            min: min,
            max: max,
            divisions: divisions,
            activeColor: activeColor,
            inactiveColor: Colors.white12,
            onChanged: widget.isProcessing ? null : onChangedVal,
          ),
        ),
      ],
    );
  }

  Widget _chromaColorButton({
    required String label,
    required Color dotColor,
    required bool selected,
    required VoidCallback? onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? dotColor.withAlpha(42) : const Color(0xFF151E32),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: selected ? dotColor : Colors.white.withAlpha(24),
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white70, width: 1),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  color: selected ? Colors.white : Colors.white70,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Reusable Effects Tab: Keyframes, Chroma Key, Mask & Mask Keyframes, Blending Mode & Blur
  Widget _buildEffectsTabContent({
    required String itemId,
    required double scale,
    required double rotation,
    required double xPos,
    required double yPos,
    required double opacity,
  }) {
    final fx = EffectsStore.of(itemId);
    final hasKfNow = _hasKeyframeAtCurrent(fx);

    void kfAction() => _toggleOrAddKeyframe(
          fx: fx,
          scale: scale,
          rotation: rotation,
          xPos: xPos,
          yPos: yPos,
          opacity: opacity,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. KEYFRAMES
        _collapsibleCard(
          cardKey: 'keyframes',
          title: 'Keyframes (Animation)',
          icon: Icons.diamond_rounded,
          accent: const Color(0xFFFACC15),
          isActive: fx.keyframes.isNotEmpty,
          badgeText: fx.keyframes.isNotEmpty ? '${fx.keyframes.length}' : null,
          onResetCard: () {
            fx.keyframes.clear();
            widget.onChanged();
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: widget.isProcessing
                          ? null
                          : () => _toggleOrAddKeyframe(
                                fx: fx,
                                scale: scale,
                                rotation: rotation,
                                xPos: xPos,
                                yPos: yPos,
                                opacity: opacity,
                                allowRemoveIfIdentical: false,
                              ),
                      icon: const Icon(Icons.diamond_rounded, size: 13),
                      label: Text(
                        hasKfNow
                            ? 'Update Keyframe (${widget.currentSec.toStringAsFixed(1)}s)'
                            : '+ Add Keyframe (${widget.currentSec.toStringAsFixed(1)}s)',
                        style: const TextStyle(fontSize: 10.5),
                      ),
                    ),
                  ),
                  if (fx.keyframes.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed: widget.isProcessing
                          ? null
                          : () {
                              fx.keyframes.clear();
                              widget.onChanged();
                            },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                        side: BorderSide(color: Colors.redAccent.withAlpha(90)),
                      ),
                      child: const Text('Clear', style: TextStyle(fontSize: 10)),
                    ),
                  ],
                ],
              ),
              if (fx.keyframes.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Tap the diamond (◇) on any slider or click "+ Add Keyframe" to animate Scale, Position, Rotation, Opacity, Blur & Mask (Size & Position).',
                    style: TextStyle(fontSize: 10, color: Colors.white54),
                  ),
                )
              else ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    for (int i = 0; i < fx.keyframes.length; i++)
                      InputChip(
                        avatar: const Icon(Icons.diamond_rounded,
                            size: 12, color: Color(0xFFFACC15)),
                        label: Text(
                          '${fx.keyframes[i].timeSec.toStringAsFixed(1)}s',
                          style: const TextStyle(
                              fontSize: 10, fontFamily: 'Consolas'),
                        ),
                        backgroundColor: const Color(0xFF151E32),
                        onPressed: widget.onSeek != null
                            ? () => widget.onSeek!(fx.keyframes[i].timeSec)
                            : null,
                        deleteIcon: const Icon(Icons.close_rounded, size: 12),
                        onDeleted: widget.isProcessing
                            ? null
                            : () {
                                fx.keyframes.removeAt(i);
                                widget.onChanged();
                              },
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),

        // 2. CHROMA KEY (GREEN / BLUE SCREEN)
        _collapsibleCard(
          cardKey: 'chroma_key',
          title: 'Chroma Key (Green / Blue)',
          icon: Icons.auto_fix_high_rounded,
          accent: const Color(0xFF22C55E),
          isActive: fx.chromaKeyEnabled,
          badgeText: fx.chromaKeyEnabled
              ? (fx.chromaKeyColor == 'blue' ? 'BLUE' : 'GREEN')
              : null,
          onResetCard: () {
            fx.chromaKeyEnabled = false;
            fx.chromaKeyColor = 'green';
            fx.chromaSimilarity = 0.25;
            fx.chromaBlend = 0.10;
            fx.chromaDespill = true;
            widget.onChanged();
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Enable Chroma Key',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Remove green or blue screen background on export',
                  style: TextStyle(fontSize: 9.5, color: Colors.white54),
                ),
                value: fx.chromaKeyEnabled,
                activeColor: const Color(0xFF22C55E),
                onChanged: widget.isProcessing
                    ? null
                    : (v) {
                        fx.chromaKeyEnabled = v;
                        widget.onChanged();
                      },
              ),
              if (fx.chromaKeyEnabled) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    _chromaColorButton(
                      label: 'Green',
                      dotColor: const Color(0xFF22C55E),
                      selected: fx.chromaKeyColor != 'blue',
                      onTap: widget.isProcessing
                          ? null
                          : () {
                              fx.chromaKeyColor = 'green';
                              widget.onChanged();
                            },
                    ),
                    const SizedBox(width: 8),
                    _chromaColorButton(
                      label: 'Blue',
                      dotColor: const Color(0xFF3B82F6),
                      selected: fx.chromaKeyColor == 'blue',
                      onTap: widget.isProcessing
                          ? null
                          : () {
                              fx.chromaKeyColor = 'blue';
                              widget.onChanged();
                            },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _sliderRow(
                  label: 'Key Strength (Similarity)',
                  valueText: '${(fx.chromaSimilarity * 100).round()}%',
                  value: fx.chromaSimilarity,
                  defaultValue: 0.25,
                  min: 0.05,
                  max: 0.60,
                  divisions: 55,
                  activeColor: fx.chromaKeyColor == 'blue'
                      ? const Color(0xFF3B82F6)
                      : const Color(0xFF22C55E),
                  onChangedVal: (v) {
                    fx.chromaSimilarity = v;
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Edge Smoothness (Blend)',
                  valueText: '${(fx.chromaBlend * 100).round()}%',
                  value: fx.chromaBlend,
                  defaultValue: 0.10,
                  min: 0.0,
                  max: 0.40,
                  divisions: 40,
                  activeColor: const Color(0xFF06B6D4),
                  onChangedVal: (v) {
                    fx.chromaBlend = v;
                    widget.onChanged();
                  },
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Spill Suppression (Clean Color Edges)',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: fx.chromaDespill,
                  activeColor: const Color(0xFF06B6D4),
                  onChanged: widget.isProcessing
                      ? null
                      : (v) {
                          fx.chromaDespill = v;
                          widget.onChanged();
                        },
                ),
              ],
            ],
          ),
        ),

        // 3. MASK & MASK KEYFRAMES
        _collapsibleCard(
          cardKey: 'mask',
          title: 'Mask & Mask Keyframes',
          icon: Icons.crop_free_rounded,
          accent: const Color(0xFF06B6D4),
          isActive: fx.maskType != 'none',
          badgeText:
              fx.maskType != 'none' ? fx.maskType.toUpperCase() : null,
          onResetCard: () {
            fx.maskType = 'none';
            fx.maskSize = 0.65;
            fx.maskX = 0.5;
            fx.maskY = 0.5;
            fx.maskFeather = 5.0;
            fx.maskInvert = false;
            widget.onChanged();
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: fx.maskType,
                isDense: true,
                style: const TextStyle(fontSize: 11.5, color: Colors.white),
                decoration: const InputDecoration(labelText: 'Mask Shape'),
                items: const [
                  DropdownMenuItem(value: 'none', child: Text('None')),
                  DropdownMenuItem(
                      value: 'rectangle', child: Text('Rectangle Mask')),
                  DropdownMenuItem(
                      value: 'circle', child: Text('Circle / Oval Mask')),
                  DropdownMenuItem(
                      value: 'split_h', child: Text('Split Horizontal')),
                  DropdownMenuItem(
                      value: 'split_v', child: Text('Split Vertical')),
                ],
                onChanged: widget.isProcessing
                    ? null
                    : (v) {
                        fx.maskType = v ?? 'none';
                        widget.onChanged();
                      },
              ),
              if (fx.maskType != 'none') ...[
                const SizedBox(height: 8),
                _sliderRow(
                  label: 'Mask Size',
                  valueText: '${(fx.maskSize * 100).round()}%',
                  value: fx.maskSize,
                  defaultValue: 0.65,
                  min: 0.1,
                  max: 1.0,
                  divisions: 18,
                  keyframeActive: hasKfNow,
                  onKeyframeTap: kfAction,
                  activeColor: const Color(0xFF06B6D4),
                  onChangedVal: (v) {
                    fx.maskSize = v;
                    widget.onChanged();
                  },
                ),
                if (fx.maskType == 'rectangle' || fx.maskType == 'circle') ...[
                  _sliderRow(
                    label: 'Mask Position X',
                    valueText: '${(fx.maskX * 100).round()}%',
                    value: fx.maskX,
                    defaultValue: 0.5,
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    keyframeActive: hasKfNow,
                    onKeyframeTap: kfAction,
                    activeColor: const Color(0xFFFACC15),
                    onChangedVal: (v) {
                      fx.maskX = v;
                      widget.onChanged();
                    },
                  ),
                  _sliderRow(
                    label: 'Mask Position Y',
                    valueText: '${(fx.maskY * 100).round()}%',
                    value: fx.maskY,
                    defaultValue: 0.5,
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    keyframeActive: hasKfNow,
                    onKeyframeTap: kfAction,
                    activeColor: const Color(0xFFFACC15),
                    onChangedVal: (v) {
                      fx.maskY = v;
                      widget.onChanged();
                    },
                  ),
                ],
                _sliderRow(
                  label: 'Mask Feather (Soft Edge)',
                  valueText: '${fx.maskFeather.round()} px',
                  value: fx.maskFeather,
                  defaultValue: 5.0,
                  min: 0.0,
                  max: 50.0,
                  divisions: 25,
                  activeColor: const Color(0xFFA855F7),
                  onChangedVal: (v) {
                    fx.maskFeather = v;
                    widget.onChanged();
                  },
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Invert Mask',
                      style: TextStyle(fontSize: 11.5)),
                  value: fx.maskInvert,
                  activeColor: const Color(0xFF06B6D4),
                  onChanged: widget.isProcessing
                      ? null
                      : (v) {
                          fx.maskInvert = v;
                          widget.onChanged();
                        },
                ),
                const SizedBox(height: 4),
                OutlinedButton.icon(
                  onPressed: widget.isProcessing
                      ? null
                      : () => _toggleOrAddKeyframe(
                            fx: fx,
                            scale: scale,
                            rotation: rotation,
                            xPos: xPos,
                            yPos: yPos,
                            opacity: opacity,
                            allowRemoveIfIdentical: false,
                          ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFFACC15),
                    side: BorderSide(
                        color: const Color(0xFFFACC15).withAlpha(130)),
                  ),
                  icon: const Icon(Icons.diamond_rounded, size: 13),
                  label: Text(
                    '+ Keyframe Mask at ${widget.currentSec.toStringAsFixed(1)}s'
                    '${fx.keyframes.isNotEmpty ? " (${fx.keyframes.length})" : ""}',
                    style: const TextStyle(fontSize: 10.5),
                  ),
                ),
              ],
            ],
          ),
        ),

        // 4. BLENDING MODES
        _collapsibleCard(
          cardKey: 'blend',
          title: 'Blending Mode',
          icon: Icons.layers_rounded,
          accent: const Color(0xFFA855F7),
          isActive: fx.blendMode != 'normal',
          badgeText:
              fx.blendMode != 'normal' ? fx.blendMode.toUpperCase() : null,
          defaultOpen: false,
          onResetCard: () {
            fx.blendMode = 'normal';
            widget.onChanged();
          },
          child: DropdownButtonFormField<String>(
            value: fx.blendMode,
            isDense: true,
            style: const TextStyle(fontSize: 11.5, color: Colors.white),
            decoration: const InputDecoration(labelText: 'Blend Mode'),
            items: const [
              DropdownMenuItem(value: 'normal', child: Text('Normal')),
              DropdownMenuItem(value: 'multiply', child: Text('Multiply')),
              DropdownMenuItem(value: 'screen', child: Text('Screen')),
              DropdownMenuItem(value: 'overlay', child: Text('Overlay')),
              DropdownMenuItem(value: 'darken', child: Text('Darken')),
              DropdownMenuItem(value: 'lighten', child: Text('Lighten')),
              DropdownMenuItem(
                  value: 'addition', child: Text('Add (Linear Dodge)')),
              DropdownMenuItem(value: 'difference', child: Text('Difference')),
            ],
            onChanged: widget.isProcessing
                ? null
                : (v) {
                    fx.blendMode = v ?? 'normal';
                    widget.onChanged();
                  },
          ),
        ),

        // 5. BLUR EFFECT
        _collapsibleCard(
          cardKey: 'blur',
          title: 'Blur Effect',
          icon: Icons.blur_on_rounded,
          accent: Colors.lightBlueAccent,
          isActive: fx.blurStrength > 0.1,
          badgeText: fx.blurStrength > 0.1
              ? '${fx.blurStrength.toStringAsFixed(1)}px'
              : null,
          defaultOpen: false,
          onResetCard: () {
            fx.blurStrength = 0.0;
            widget.onChanged();
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: fx.blurType,
                isDense: true,
                style: const TextStyle(fontSize: 11.5, color: Colors.white),
                decoration: const InputDecoration(labelText: 'Blur Type'),
                items: const [
                  DropdownMenuItem(
                      value: 'gaussian', child: Text('Gaussian Blur')),
                  DropdownMenuItem(value: 'box', child: Text('Box Blur')),
                  DropdownMenuItem(value: 'motion', child: Text('Motion Blur')),
                ],
                onChanged: widget.isProcessing
                    ? null
                    : (v) {
                        fx.blurType = v ?? 'gaussian';
                        widget.onChanged();
                      },
              ),
              const SizedBox(height: 8),
              _sliderRow(
                label: 'Blur Strength',
                valueText: fx.blurStrength <= 0.1
                    ? 'Off'
                    : '${fx.blurStrength.toStringAsFixed(1)} px',
                value: fx.blurStrength,
                defaultValue: 0.0,
                min: 0.0,
                max: 30.0,
                divisions: 60,
                keyframeActive: hasKfNow,
                onKeyframeTap: kfAction,
                activeColor: Colors.lightBlueAccent,
                onChangedVal: (v) {
                  fx.blurStrength = v;
                  widget.onChanged();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.selectedCaption != null && widget.captionStyle != null) {
      return _buildCaptionInspector(
          context, widget.selectedCaption!, widget.captionStyle!);
    }
    if (widget.selectedLayer != null) {
      return _buildLayerInspector(
        context,
        widget.selectedLayer!,
        widget.selectedLayerStyle ?? LayerStyle(),
      );
    }
    if (widget.selectedClip != null) {
      return _buildClipInspector(context, widget.selectedClip!);
    }
    return _buildEmptyInspector();
  }

  Widget _buildEmptyInspector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _collapsibleCard(
          cardKey: 'empty_inspector',
          title: 'Inspector — Nothing Selected',
          icon: Icons.tune_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Click any Video (V1), Audio (A1), Caption (C1), Text, or Shape block on the timeline to inspect & edit its properties.',
                style:
                    TextStyle(fontSize: 11.5, color: Colors.white60, height: 1.4),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: widget.isProcessing
                        ? null
                        : () => widget.onAddLayer('text'),
                    icon: const Icon(Icons.title_rounded, size: 14),
                    label: const Text('+ Text'),
                  ),
                  OutlinedButton.icon(
                    onPressed: widget.isProcessing
                        ? null
                        : () => widget.onAddLayer('image'),
                    icon: const Icon(Icons.image_rounded, size: 14),
                    label: const Text('+ Image'),
                  ),
                  OutlinedButton.icon(
                    onPressed: widget.isProcessing
                        ? null
                        : () => widget.onAddLayer('audio'),
                    icon: const Icon(Icons.audiotrack_rounded, size: 14),
                    label: const Text('+ Audio'),
                  ),
                  if (widget.onAddShape != null)
                    OutlinedButton.icon(
                      onPressed: widget.isProcessing
                          ? null
                          : () => widget.onAddShape!('rectangle'),
                      icon: const Icon(Icons.category_rounded,
                          size: 14, color: Colors.amberAccent),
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

  /// C1 Caption Block Inspector
  Widget _buildCaptionInspector(
    BuildContext context,
    CaptionItem cap,
    CaptionTrackStyle style,
  ) {
    final maxDur = widget.totalSec.clamp(10.0, 9999.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _collapsibleCard(
          cardKey: 'cap_block',
          title: 'Selected Caption Block (C1)',
          icon: Icons.closed_caption_rounded,
          accent: const Color(0xFFFACC15),
          isActive: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                cap.timecode,
                style: const TextStyle(
                  fontSize: 10.5,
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
                  widget.onChanged();
                },
              ),
              const SizedBox(height: 8),
              _sliderRow(
                label: 'Start Time',
                valueText: '${cap.startSec.toStringAsFixed(2)}s',
                value: cap.startSec,
                min: 0.0,
                max: (cap.endSec - 0.2).clamp(0.1, maxDur),
                onChangedVal: (v) {
                  cap.startSec = v;
                  widget.onChanged();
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
                  widget.onChanged();
                },
              ),
              if (widget.onDeleteCaption != null) ...[
                const SizedBox(height: 4),
                OutlinedButton.icon(
                  onPressed: widget.isProcessing ? null : widget.onDeleteCaption,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: BorderSide(color: Colors.redAccent.withAlpha(110)),
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 14),
                  label: const Text('Delete This Caption'),
                ),
              ],
            ],
          ),
        ),
        _collapsibleCard(
          cardKey: 'cap_style',
          title: 'Caption Track Style & Animation',
          icon: Icons.style_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: CaptionTrackStyle.animationTemplates
                        .containsKey(style.animationTemplate)
                    ? style.animationTemplate
                    : 'karaoke',
                decoration:
                    const InputDecoration(labelText: 'Animation Template'),
                items: CaptionTrackStyle.animationTemplates.entries
                    .map((e) =>
                        DropdownMenuItem(value: e.key, child: Text(e.value)))
                    .toList(),
                onChanged: widget.isProcessing
                    ? null
                    : (v) {
                        style.animationTemplate = v ?? 'karaoke';
                        widget.onChanged();
                      },
              ),
              if (style.animationTemplate == 'karaoke') ...[
                const SizedBox(height: 8),
                StudioColorSwatchButton(
                  label: 'Karaoke Highlight Color',
                  color: ColorUtils.parseColor(style.karaokeHighlightColorHex,
                      fallback: const Color(0xFF06B6D4)),
                  enabled: !widget.isProcessing,
                  onColorPicked: (c) {
                    style.karaokeHighlightColorHex = ColorUtils.toHex(c);
                    widget.onChanged();
                  },
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: StudioColorSwatchButton(
                      label: 'Text Color',
                      color: ColorUtils.parseColor(style.textColorHex),
                      enabled: !widget.isProcessing,
                      onColorPicked: (c) {
                        style.textColorHex = ColorUtils.toHex(c);
                        widget.onChanged();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StudioColorSwatchButton(
                      label: 'Box Color',
                      color: ColorUtils.parseColor(style.bgColorHex,
                          fallback: Colors.black),
                      enabled: !widget.isProcessing,
                      onColorPicked: (c) {
                        style.bgColorHex = ColorUtils.toHex(c);
                        widget.onChanged();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Caption Stroke / Outline',
                    style: TextStyle(fontSize: 11.5)),
                value: style.hasStroke,
                activeColor: const Color(0xFF06B6D4),
                onChanged: widget.isProcessing
                    ? null
                    : (v) {
                        style.hasStroke = v;
                        widget.onChanged();
                      },
              ),
              if (style.hasStroke) ...[
                StudioColorSwatchButton(
                  label: 'Stroke Color',
                  color: ColorUtils.parseColor(style.strokeColorHex,
                      fallback: Colors.black),
                  enabled: !widget.isProcessing,
                  onColorPicked: (c) {
                    style.strokeColorHex = ColorUtils.toHex(c);
                    widget.onChanged();
                  },
                ),
                const SizedBox(height: 6),
                _sliderRow(
                  label: 'Stroke Width',
                  valueText: '${style.strokeWidth.toStringAsFixed(1)} px',
                  value: style.strokeWidth,
                  defaultValue: 2.5,
                  min: 0.5,
                  max: 8.0,
                  divisions: 15,
                  activeColor: const Color(0xFFA855F7),
                  onChangedVal: (v) {
                    style.strokeWidth = v;
                    widget.onChanged();
                  },
                ),
              ],
              _sliderRow(
                label: 'Font Size',
                valueText: '${style.fontSize.round()} px',
                value: style.fontSize,
                defaultValue: 28.0,
                min: 16,
                max: 48,
                divisions: 32,
                onChangedVal: (v) {
                  style.fontSize = v;
                  widget.onChanged();
                },
              ),
              _sliderRow(
                label: 'Vertical Position',
                valueText: '${(style.yPosition * 100).round()}%',
                value: style.yPosition,
                defaultValue: 0.86,
                min: 0.10,
                max: 0.92,
                activeColor: const Color(0xFFA855F7),
                onChangedVal: (v) {
                  style.yPosition = v;
                  widget.onChanged();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Overlay Layer Inspector (Shape, Text, Image, Video V2+, Audio)
  Widget _buildLayerInspector(
    BuildContext context,
    TimelineLayer layer,
    LayerStyle style,
  ) {
    final maxDur = widget.totalSec.clamp(10.0, 9999.0);
    final isShape = layer.type == 'shape';
    final isText = layer.type == 'text';
    final isAudio = layer.type == 'audio';
    final fx = EffectsStore.of(layer.id);
    final hasKfNow = _hasKeyframeAtCurrent(fx);

    void layerKfAction() => _toggleOrAddKeyframe(
          fx: fx,
          scale: 1.0,
          rotation: style.rotation,
          xPos: layer.xPos,
          yPos: layer.yPos,
          opacity: style.opacity,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isAudio)
          _subTabBar(
            currentIndex: _layerSubTab,
            onSelect: (idx) => setState(() => _layerSubTab = idx),
            tabs: [
              const (
                index: 0,
                icon: Icons.tune_rounded,
                label: 'Basic',
                hasBadge: false,
              ),
              (
                index: 1,
                icon: Icons.auto_awesome_rounded,
                label: 'Effects',
                hasBadge: fx.hasAnyActiveEffect,
              ),
            ],
          ),

        if (!isAudio && _layerSubTab == 1)
          _buildEffectsTabContent(
            itemId: layer.id,
            scale: 1.0,
            rotation: style.rotation,
            xPos: layer.xPos,
            yPos: layer.yPos,
            opacity: style.opacity,
          )
        else ...[
          if (isShape)
            _collapsibleCard(
              cardKey: 'layer_style',
              title: 'Shape Style — Fill & Stroke',
              icon: Icons.category_rounded,
              accent: Colors.amberAccent,
              child: Column(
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
                    onChanged: widget.isProcessing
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
                            widget.onChanged();
                          },
                  ),
                  const SizedBox(height: 8),
                  StudioColorSwatchButton(
                    label: 'Shape Fill Color',
                    color: ColorUtils.parseColor(layer.color,
                        fallback: const Color(0xFF06B6D4)),
                    enabled: !widget.isProcessing,
                    onColorPicked: (c) {
                      layer.color = ColorUtils.toHex(c);
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(height: 8),
                  _sliderRow(
                    label: 'Fill Opacity',
                    valueText: '${(layer.bgOpacity * 100).round()}%',
                    value: layer.bgOpacity,
                    defaultValue: 0.75,
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    onChangedVal: (v) {
                      layer.bgOpacity = v;
                      widget.onChanged();
                    },
                  ),
                  _sliderRow(
                    label: 'Shape Size',
                    valueText: '${layer.size} px',
                    value: layer.size.toDouble(),
                    defaultValue: 160.0,
                    min: 30,
                    max: 600,
                    activeColor: Colors.amberAccent,
                    onChangedVal: (v) {
                      layer.size = v.round();
                      widget.onChanged();
                    },
                  ),
                  const Divider(height: 14, color: Colors.white12),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Enable Stroke / Border',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w600)),
                    value: style.hasStroke,
                    activeColor: Colors.amberAccent,
                    onChanged: widget.isProcessing
                        ? null
                        : (v) {
                            style.hasStroke = v;
                            widget.onChanged();
                          },
                  ),
                  if (style.hasStroke) ...[
                    const SizedBox(height: 6),
                    StudioColorSwatchButton(
                      label: 'Stroke Color',
                      color: ColorUtils.parseColor(style.strokeColor,
                          fallback: Colors.white),
                      enabled: !widget.isProcessing,
                      onColorPicked: (c) {
                        style.strokeColor = ColorUtils.toHex(c);
                        widget.onChanged();
                      },
                    ),
                    const SizedBox(height: 6),
                    _sliderRow(
                      label: 'Stroke Width',
                      valueText: '${style.strokeWidth.toStringAsFixed(1)} px',
                      value: style.strokeWidth,
                      defaultValue: 3.0,
                      min: 1.0,
                      max: 24.0,
                      divisions: 23,
                      activeColor: const Color(0xFFA855F7),
                      onChangedVal: (v) {
                        style.strokeWidth = v;
                        widget.onChanged();
                      },
                    ),
                  ],
                ],
              ),
            ),

          if (isText)
            _collapsibleCard(
              cardKey: 'layer_style',
              title: 'Text Layer Style & Stroke',
              icon: Icons.title_rounded,
              accent: const Color(0xFFA855F7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: widget.textController,
                    maxLines: 2,
                    decoration:
                        const InputDecoration(labelText: 'Text Content'),
                    onChanged: (v) {
                      layer.content = v;
                      layer.name = v.isEmpty ? 'Text' : v;
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(height: 8),
                  StudioColorSwatchButton(
                    label: 'Text Color',
                    color: ColorUtils.parseColor(layer.color),
                    enabled: !widget.isProcessing,
                    onColorPicked: (c) {
                      layer.color = ColorUtils.toHex(c);
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(height: 8),
                  _sliderRow(
                    label: 'Font Size',
                    valueText: '${layer.size} px',
                    value: layer.size.toDouble(),
                    defaultValue: 48.0,
                    min: 16,
                    max: 140,
                    onChangedVal: (v) {
                      layer.size = v.round();
                      widget.onChanged();
                    },
                  ),
                  _sliderRow(
                    label: 'Background Box Opacity',
                    valueText: '${(layer.bgOpacity * 100).round()}%',
                    value: layer.bgOpacity,
                    defaultValue: 0.55,
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    activeColor: const Color(0xFFA855F7),
                    onChangedVal: (v) {
                      layer.bgOpacity = v;
                      widget.onChanged();
                    },
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Text Stroke / Outline',
                        style: TextStyle(fontSize: 11.5)),
                    value: style.hasStroke,
                    activeColor: const Color(0xFF06B6D4),
                    onChanged: widget.isProcessing
                        ? null
                        : (v) {
                            style.hasStroke = v;
                            widget.onChanged();
                          },
                  ),
                  if (style.hasStroke) ...[
                    StudioColorSwatchButton(
                      label: 'Stroke Color',
                      color: ColorUtils.parseColor(style.strokeColor,
                          fallback: Colors.black),
                      enabled: !widget.isProcessing,
                      onColorPicked: (c) {
                        style.strokeColor = ColorUtils.toHex(c);
                        widget.onChanged();
                      },
                    ),
                    const SizedBox(height: 6),
                    _sliderRow(
                      label: 'Stroke Width',
                      valueText: '${style.strokeWidth.toStringAsFixed(1)} px',
                      value: style.strokeWidth,
                      defaultValue: 2.0,
                      min: 1.0,
                      max: 12.0,
                      divisions: 22,
                      activeColor: const Color(0xFFA855F7),
                      onChangedVal: (v) {
                        style.strokeWidth = v;
                        widget.onChanged();
                      },
                    ),
                  ],
                ],
              ),
            ),

          if (layer.type == 'image')
            _collapsibleCard(
              cardKey: 'layer_style',
              title: 'Image / Logo (${layer.name})',
              icon: Icons.image_rounded,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _sliderRow(
                    label: 'Image Width',
                    valueText: '${layer.size} px',
                    value: layer.size.toDouble(),
                    defaultValue: 180.0,
                    min: 40,
                    max: 800,
                    onChangedVal: (v) {
                      layer.size = v.round();
                      widget.onChanged();
                    },
                  ),
                  if (widget.onRemoveImageBackground != null) ...[
                    const SizedBox(height: 6),
                    ElevatedButton.icon(
                      onPressed: widget.isProcessing
                          ? null
                          : () => widget.onRemoveImageBackground!(layer),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFA855F7),
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 14),
                      label: const Text(
                        'Remove Background (1-Click AI)',
                        style: TextStyle(fontSize: 10.5),
                      ),
                    ),
                  ],
                ],
              ),
            ),

          if (!isAudio)
            _collapsibleCard(
              cardKey: 'layer_transform',
              title: 'Transform & Position',
              icon: Icons.open_with_rounded,
              isActive: (layer.xPos - 0.5).abs() > 0.01 ||
                  (layer.yPos - 0.5).abs() > 0.01 ||
                  style.rotation.abs() > 0.5 ||
                  style.opacity < 0.99,
              onResetCard: () {
                layer.xPos = 0.5;
                layer.yPos = 0.5;
                layer.position = 'center';
                style.rotation = 0.0;
                style.opacity = 1.0;
                widget.onChanged();
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _sliderRow(
                    label: 'Position X',
                    valueText: '${(layer.xPos * 100).round()}%',
                    value: layer.xPos,
                    defaultValue: 0.5,
                    min: 0.0,
                    max: 1.0,
                    keyframeActive: hasKfNow,
                    onKeyframeTap: layerKfAction,
                    onChangedVal: (v) {
                      layer.xPos = v;
                      layer.position = 'custom';
                      widget.onChanged();
                    },
                  ),
                  _sliderRow(
                    label: 'Position Y',
                    valueText: '${(layer.yPos * 100).round()}%',
                    value: layer.yPos,
                    defaultValue: 0.5,
                    min: 0.0,
                    max: 1.0,
                    keyframeActive: hasKfNow,
                    onKeyframeTap: layerKfAction,
                    onChangedVal: (v) {
                      layer.yPos = v;
                      layer.position = 'custom';
                      widget.onChanged();
                    },
                  ),
                  _sliderRow(
                    label: 'Rotation',
                    valueText: '${style.rotation.round()}°',
                    value: style.rotation,
                    defaultValue: 0.0,
                    min: -180.0,
                    max: 180.0,
                    keyframeActive: hasKfNow,
                    onKeyframeTap: layerKfAction,
                    activeColor: const Color(0xFFA855F7),
                    onChangedVal: (v) {
                      style.rotation = v;
                      widget.onChanged();
                    },
                  ),
                  _sliderRow(
                    label: 'Overall Opacity',
                    valueText: '${(style.opacity * 100).round()}%',
                    value: style.opacity,
                    defaultValue: 1.0,
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    keyframeActive: hasKfNow,
                    onKeyframeTap: layerKfAction,
                    onChangedVal: (v) {
                      style.opacity = v;
                      widget.onChanged();
                    },
                  ),
                ],
              ),
            ),

          _collapsibleCard(
            cardKey: 'layer_timing',
            title: 'Layer Timing (${layer.type.toUpperCase()})',
            icon: isAudio
                ? Icons.audiotrack_rounded
                : Icons.schedule_rounded,
            accent: isAudio ? Colors.greenAccent : const Color(0xFF22D3EE),
            child: Column(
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
                    widget.onChanged();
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
                    widget.onChanged();
                  },
                ),
                if (isAudio) ...[
                  _sliderRow(
                    label: 'Audio Fade In',
                    valueText: '${style.fadeInSec.toStringAsFixed(1)}s',
                    value: style.fadeInSec,
                    defaultValue: 0.0,
                    min: 0.0,
                    max: 5.0,
                    divisions: 20,
                    activeColor: Colors.greenAccent,
                    onChangedVal: (v) {
                      style.fadeInSec = v;
                      widget.onChanged();
                    },
                  ),
                  _sliderRow(
                    label: 'Audio Fade Out',
                    valueText: '${style.fadeOutSec.toStringAsFixed(1)}s',
                    value: style.fadeOutSec,
                    defaultValue: 0.0,
                    min: 0.0,
                    max: 5.0,
                    divisions: 20,
                    activeColor: Colors.greenAccent,
                    onChangedVal: (v) {
                      style.fadeOutSec = v;
                      widget.onChanged();
                    },
                  ),
                ],
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: widget.isProcessing ? null : widget.onDeleteLayer,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: BorderSide(color: Colors.redAccent.withAlpha(110)),
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 15),
                  label: const Text('Delete Layer (Backspace)'),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Main Video (V1) & Audio (A1) Clip Inspector with Basic / Effects / Audio Sub-Tabs
  Widget _buildClipInspector(BuildContext context, VideoClipItem clip) {
    final fx = EffectsStore.of(clip.id);
    final hasKfNow = _hasKeyframeAtCurrent(fx);

    void clipKfAction() => _toggleOrAddKeyframe(
          fx: fx,
          scale: clip.scale,
          rotation: clip.rotation,
          xPos: clip.xPos,
          yPos: clip.yPos,
          opacity: clip.opacity,
        );

    final hasTransformChanges = (clip.scale - 1.0).abs() > 0.01 ||
        clip.rotation.abs() > 0.5 ||
        (clip.xPos - 0.5).abs() > 0.01 ||
        (clip.yPos - 0.5).abs() > 0.01 ||
        clip.opacity < 0.99;

    final hasAudioChanges = clip.isAudioMuted ||
        (clip.volume - 1.0).abs() > 0.02 ||
        clip.fadeInSec > 0.05 ||
        clip.fadeOutSec > 0.05;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Clip Header Strip (Compact Name + Quick Split / Link)
        Container(
          margin: const EdgeInsets.only(bottom: 7),
          padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: Colors.white.withAlpha(16)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    _clipSubTab == 2
                        ? Icons.audiotrack_rounded
                        : Icons.videocam_rounded,
                    size: 13.5,
                    color: _clipSubTab == 2
                        ? Colors.greenAccent
                        : const Color(0xFF06B6D4),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      clip.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed:
                          widget.isProcessing ? null : widget.onSplitClip,
                      icon: const Icon(Icons.content_cut_rounded, size: 13),
                      label:
                          const Text('Split', style: TextStyle(fontSize: 10.5)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed:
                          widget.isProcessing ? null : widget.onToggleClipLink,
                      icon: Icon(
                        clip.isAudioLinked
                            ? Icons.link_off_rounded
                            : Icons.link_rounded,
                        size: 13,
                      ),
                      label: Text(
                        clip.isAudioLinked ? 'Unlink A1' : 'Link A1',
                        style: const TextStyle(fontSize: 10.5),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // 3 Mini Sub-Tabs: Basic | Effects | Audio
        _subTabBar(
          currentIndex: _clipSubTab,
          onSelect: (idx) => setState(() => _clipSubTab = idx),
          tabs: [
            (
              index: 0,
              icon: Icons.tune_rounded,
              label: 'Basic',
              hasBadge: hasTransformChanges || (clip.speed - 1.0).abs() > 0.02,
            ),
            (
              index: 1,
              icon: Icons.auto_awesome_rounded,
              label: 'Effects',
              hasBadge: fx.hasAnyActiveEffect,
            ),
            (
              index: 2,
              icon: Icons.volume_up_rounded,
              label: 'Audio',
              hasBadge: hasAudioChanges,
            ),
          ],
        ),

        // TAB 0: BASIC (Transform + Speed + Render/Reset/Delete)
        if (_clipSubTab == 0) ...[
          _collapsibleCard(
            cardKey: 'clip_transform',
            title: 'Transform & Opacity',
            icon: Icons.transform_rounded,
            accent: const Color(0xFF06B6D4),
            isActive: hasTransformChanges,
            onResetCard: () {
              clip.scale = 1.0;
              clip.rotation = 0.0;
              clip.xPos = 0.5;
              clip.yPos = 0.5;
              clip.opacity = 1.0;
              widget.onChanged();
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sliderRow(
                  label: 'Scale / Zoom',
                  valueText: '${(clip.scale * 100).round()}%',
                  value: clip.scale,
                  defaultValue: 1.0,
                  min: 0.25,
                  max: 3.0,
                  keyframeActive: hasKfNow,
                  onKeyframeTap: clipKfAction,
                  onChangedVal: (v) {
                    clip.scale = v;
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Rotation',
                  valueText: '${clip.rotation.round()}°',
                  value: clip.rotation,
                  defaultValue: 0.0,
                  min: -180.0,
                  max: 180.0,
                  keyframeActive: hasKfNow,
                  onKeyframeTap: clipKfAction,
                  activeColor: const Color(0xFFA855F7),
                  onChangedVal: (v) {
                    clip.rotation = v;
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Position X',
                  valueText: '${(clip.xPos * 100).round()}%',
                  value: clip.xPos,
                  defaultValue: 0.5,
                  min: 0.0,
                  max: 1.0,
                  keyframeActive: hasKfNow,
                  onKeyframeTap: clipKfAction,
                  onChangedVal: (v) {
                    clip.xPos = v;
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Position Y',
                  valueText: '${(clip.yPos * 100).round()}%',
                  value: clip.yPos,
                  defaultValue: 0.5,
                  min: 0.0,
                  max: 1.0,
                  keyframeActive: hasKfNow,
                  onKeyframeTap: clipKfAction,
                  onChangedVal: (v) {
                    clip.yPos = v;
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Opacity',
                  valueText: '${(clip.opacity * 100).round()}%',
                  value: clip.opacity,
                  defaultValue: 1.0,
                  min: 0.0,
                  max: 1.0,
                  divisions: 20,
                  keyframeActive: hasKfNow,
                  onKeyframeTap: clipKfAction,
                  onChangedVal: (v) {
                    clip.opacity = v;
                    widget.onChanged();
                  },
                ),
              ],
            ),
          ),

          _collapsibleCard(
            cardKey: 'clip_speed',
            title: 'Playback Speed',
            icon: Icons.speed_rounded,
            accent: Colors.amberAccent,
            isActive: (clip.speed - 1.0).abs() > 0.02,
            badgeText: (clip.speed - 1.0).abs() > 0.02
                ? '${clip.speed.toStringAsFixed(2)}x'
                : null,
            onResetCard: () {
              clip.speed = 1.0;
              widget.onChanged();
            },
            child: _sliderRow(
              label: 'Speed Multiplier',
              valueText: '${clip.speed.toStringAsFixed(2)}x',
              value: clip.speed,
              defaultValue: 1.0,
              min: 0.25,
              max: 4.0,
              divisions: 15,
              activeColor: Colors.amberAccent,
              onChangedVal: (v) {
                clip.speed = v;
                widget.onChanged();
              },
            ),
          ),

          // Render / Reset All / Delete Actions
          Row(
            children: [
              OutlinedButton(
                onPressed: widget.isProcessing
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
                        EffectsStore.of(clip.id).reset();
                        widget.onChanged();
                      },
                child: const Text('Reset All'),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed:
                      widget.isProcessing ? null : widget.onApplyClipEdits,
                  icon: const Icon(Icons.check_circle_rounded, size: 14),
                  label: const Text('Render Clip Edits'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: widget.isProcessing ? null : widget.onDeleteClip,
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.redAccent,
              side: BorderSide(color: Colors.redAccent.withAlpha(110)),
            ),
            icon: const Icon(Icons.delete_outline_rounded, size: 14),
            label: const Text('Delete Clip (Backspace)',
                style: TextStyle(fontSize: 10.5)),
          ),
        ],

        // TAB 1: EFFECTS (Keyframes, Chroma Key, Mask, Blend Mode, Blur)
        if (_clipSubTab == 1)
          _buildEffectsTabContent(
            itemId: clip.id,
            scale: clip.scale,
            rotation: clip.rotation,
            xPos: clip.xPos,
            yPos: clip.yPos,
            opacity: clip.opacity,
          ),

        // TAB 2: AUDIO (Mute, Volume, Fade In/Out, Remove A1)
        if (_clipSubTab == 2)
          _collapsibleCard(
            cardKey: 'clip_audio',
            title: 'Clip Audio Track (A1)',
            icon: Icons.graphic_eq_rounded,
            accent: Colors.greenAccent,
            isActive: hasAudioChanges,
            onResetCard: () {
              clip.isAudioMuted = false;
              clip.volume = 1.0;
              clip.fadeInSec = 0.0;
              clip.fadeOutSec = 0.0;
              widget.onChanged();
            },
            child: !clip.hasAudio
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'This clip has no attached A1 audio track (removed or moved to A2).',
                      style: TextStyle(fontSize: 11, color: Colors.white54),
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Mute Clip Audio (A1)',
                            style: TextStyle(fontSize: 11.5)),
                        value: clip.isAudioMuted,
                        activeColor: Colors.redAccent,
                        onChanged: widget.isProcessing
                            ? null
                            : (v) {
                                clip.isAudioMuted = v;
                                widget.onChanged();
                              },
                      ),
                      _sliderRow(
                        label: 'Clip Volume',
                        valueText: '${(clip.volume * 100).round()}%',
                        value: clip.volume,
                        defaultValue: 1.0,
                        min: 0.0,
                        max: 3.0,
                        divisions: 30,
                        activeColor: Colors.greenAccent,
                        onChangedVal: (v) {
                          clip.volume = v;
                          widget.onChanged();
                        },
                      ),
                      _sliderRow(
                        label: 'Audio Fade In',
                        valueText: '${clip.fadeInSec.toStringAsFixed(1)}s',
                        value: clip.fadeInSec,
                        defaultValue: 0.0,
                        min: 0.0,
                        max: 5.0,
                        divisions: 20,
                        activeColor: Colors.greenAccent,
                        onChangedVal: (v) {
                          clip.fadeInSec = v;
                          widget.onChanged();
                        },
                      ),
                      _sliderRow(
                        label: 'Audio Fade Out',
                        valueText: '${clip.fadeOutSec.toStringAsFixed(1)}s',
                        value: clip.fadeOutSec,
                        defaultValue: 0.0,
                        min: 0.0,
                        max: 5.0,
                        divisions: 20,
                        activeColor: Colors.greenAccent,
                        onChangedVal: (v) {
                          clip.fadeOutSec = v;
                          widget.onChanged();
                        },
                      ),
                      const SizedBox(height: 6),
                      OutlinedButton.icon(
                        onPressed: widget.isProcessing
                            ? null
                            : widget.onDeleteClipAudio,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.amberAccent,
                          side: BorderSide(
                              color: Colors.amberAccent.withAlpha(110)),
                        ),
                        icon: const Icon(Icons.volume_off_rounded, size: 14),
                        label: const Text('Remove A1 Audio Track',
                            style: TextStyle(fontSize: 10.5)),
                      ),
                    ],
                  ),
          ),
      ],
    );
  }
}
