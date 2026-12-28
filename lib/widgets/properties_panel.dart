import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import '../models/text_motion_presets.dart';
import '../models/sticker_presets.dart';
import '../models/audio_spectrum_presets.dart';
import '../services/ffmpeg_service.dart';
import '../services/tool_command_registry.dart';
import 'color_picker_dialog.dart';
import 'keyframe_graph_editor.dart';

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
  final double maskRadius;
  final String easingType;
  final double bezierX1;
  final double bezierY1;
  final double bezierX2;
  final double bezierY2;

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
    this.maskRadius = 0.20,
    this.easingType = 'inherit',
    this.bezierX1 = 0.25,
    this.bezierY1 = 0.1,
    this.bezierX2 = 0.25,
    this.bezierY2 = 1.0,
  });

  KeyframePoint copyWith({
    double? timeSec,
    double? scale,
    double? rotation,
    double? xPos,
    double? yPos,
    double? opacity,
    double? blur,
    double? maskSize,
    double? maskX,
    double? maskY,
    double? maskRadius,
    String? easingType,
    double? bezierX1,
    double? bezierY1,
    double? bezierX2,
    double? bezierY2,
  }) =>
      KeyframePoint(
        timeSec: timeSec ?? this.timeSec,
        scale: scale ?? this.scale,
        rotation: rotation ?? this.rotation,
        xPos: xPos ?? this.xPos,
        yPos: yPos ?? this.yPos,
        opacity: opacity ?? this.opacity,
        blur: blur ?? this.blur,
        maskSize: maskSize ?? this.maskSize,
        maskX: maskX ?? this.maskX,
        maskY: maskY ?? this.maskY,
        maskRadius: maskRadius ?? this.maskRadius,
        easingType: easingType ?? this.easingType,
        bezierX1: bezierX1 ?? this.bezierX1,
        bezierY1: bezierY1 ?? this.bezierY1,
        bezierX2: bezierX2 ?? this.bezierX2,
        bezierY2: bezierY2 ?? this.bezierY2,
      );

  JsonMap toJson() => {
        'timeSec': timeSec,
        'scale': scale,
        'rotation': rotation,
        'xPos': xPos,
        'yPos': yPos,
        'opacity': opacity,
        'blur': blur,
        'maskSize': maskSize,
        'maskX': maskX,
        'maskY': maskY,
        'maskRadius': maskRadius,
        'easingType': easingType,
        'bezierX1': bezierX1,
        'bezierY1': bezierY1,
        'bezierX2': bezierX2,
        'bezierY2': bezierY2,
      };

  factory KeyframePoint.fromJson(JsonMap json) {
    double number(String key, double fallback) =>
        json[key] is num ? (json[key] as num).toDouble() : fallback;
    return KeyframePoint(
      timeSec: number('timeSec', 0),
      scale: number('scale', 1),
      rotation: number('rotation', 0),
      xPos: number('xPos', 0.5),
      yPos: number('yPos', 0.5),
      opacity: number('opacity', 1),
      blur: number('blur', 0),
      maskSize: number('maskSize', 0.65),
      maskX: number('maskX', 0.5),
      maskY: number('maskY', 0.5),
      maskRadius: number('maskRadius', 0.20),
      easingType: (json['easingType'] ?? 'inherit').toString(),
      bezierX1: number('bezierX1', 0.25),
      bezierY1: number('bezierY1', 0.1),
      bezierX2: number('bezierX2', 0.25),
      bezierY2: number('bezierY2', 1.0),
    );
  }
}

/// Advanced Effects Data (Keyframes, Chroma Key, Blending Modes, Masks, Blur) per Clip/Layer
class AdvancedEffectsData {
  String blendMode;
  String maskType; // 'none', 'rectangle', 'rounded_rect', 'circle', 'split_h', 'split_v'
  double maskSize;
  double maskX;
  double maskY;
  double maskRadius; // 0.0 .. 0.50 (normalized corner radius for rounded_rect)
  double maskFeather;
  bool maskInvert;
  String blurType;
  double blurStrength;

  // Non-Destructive Video / Image Crop (0.0 .. 0.48 per side)
  double cropLeft;
  double cropRight;
  double cropTop;
  double cropBottom;
  bool cropZoomFill; // true = zoom remaining cropped area to fill frame

  // Photoshop-Style Clipping Mask (Shape / PNG Image / Text layer holds this video inside!)
  String? clippingMaskLayerId;
  bool clippingMaskInvert;

  // Chroma Key (Green / Blue Screen Removal)
  bool chromaKeyEnabled;
  String chromaKeyColor; // 'green' or 'blue'
  double chromaSimilarity; // 0.05 to 0.60
  double chromaBlend; // 0.00 to 0.40
  bool chromaDespill;
  double chromaSpillSuppression; // 0.0 .. 1.0
  double chromaEdgeFeather; // 0.0 .. 20.0 pixels

  // Keyframe Easing Curve: 'linear', 'ease_in', 'ease_out', 'ease_in_out'
  String easing;

  final List<KeyframePoint> keyframes;

  AdvancedEffectsData({
    this.blendMode = 'normal',
    this.maskType = 'none',
    this.maskSize = 0.65,
    this.maskX = 0.5,
    this.maskY = 0.5,
    this.maskRadius = 0.20,
    this.maskFeather = 5.0,
    this.maskInvert = false,
    this.blurType = 'gaussian',
    this.blurStrength = 0.0,
    this.cropLeft = 0.0,
    this.cropRight = 0.0,
    this.cropTop = 0.0,
    this.cropBottom = 0.0,
    this.cropZoomFill = false,
    this.clippingMaskLayerId,
    this.clippingMaskInvert = false,
    this.chromaKeyEnabled = false,
    this.chromaKeyColor = 'green',
    this.chromaSimilarity = 0.25,
    this.chromaBlend = 0.10,
    this.chromaDespill = true,
    this.chromaSpillSuppression = 0.45,
    this.chromaEdgeFeather = 0.0,
    this.easing = 'ease_in_out',
    List<KeyframePoint>? keyframes,
  }) : keyframes = keyframes ?? [];

  bool get hasCrop =>
      cropLeft > 0.002 ||
      cropRight > 0.002 ||
      cropTop > 0.002 ||
      cropBottom > 0.002;

  bool get hasClippingMask =>
      clippingMaskLayerId != null && clippingMaskLayerId!.isNotEmpty;

  bool get hasAnyActiveEffect =>
      chromaKeyEnabled ||
      maskType != 'none' ||
      hasCrop ||
      hasClippingMask ||
      blurStrength > 0.1 ||
      blendMode != 'normal' ||
      keyframes.isNotEmpty;

  JsonMap toJson() => {
        'blendMode': blendMode,
        'maskType': maskType,
        'maskSize': maskSize,
        'maskX': maskX,
        'maskY': maskY,
        'maskRadius': maskRadius,
        'maskFeather': maskFeather,
        'maskInvert': maskInvert,
        'blurType': blurType,
        'blurStrength': blurStrength,
        'cropLeft': cropLeft,
        'cropRight': cropRight,
        'cropTop': cropTop,
        'cropBottom': cropBottom,
        'cropZoomFill': cropZoomFill,
        'clippingMaskLayerId': clippingMaskLayerId,
        'clippingMaskInvert': clippingMaskInvert,
        'chromaKeyEnabled': chromaKeyEnabled,
        'chromaKeyColor': chromaKeyColor,
        'chromaSimilarity': chromaSimilarity,
        'chromaBlend': chromaBlend,
        'chromaDespill': chromaDespill,
        'chromaSpillSuppression': chromaSpillSuppression,
        'chromaEdgeFeather': chromaEdgeFeather,
        'easing': easing,
        'keyframes': keyframes.map((keyframe) => keyframe.toJson()).toList(),
      };

  factory AdvancedEffectsData.fromJson(JsonMap json) {
    double number(String key, double fallback) =>
        json[key] is num ? (json[key] as num).toDouble() : fallback;
    return AdvancedEffectsData(
      blendMode: (json['blendMode'] ?? 'normal').toString(),
      maskType: (json['maskType'] ?? 'none').toString(),
      maskSize: number('maskSize', 0.65),
      maskX: number('maskX', 0.5),
      maskY: number('maskY', 0.5),
      maskRadius: number('maskRadius', 0.20),
      maskFeather: number('maskFeather', 5.0),
      maskInvert: json['maskInvert'] == true,
      blurType: (json['blurType'] ?? 'gaussian').toString(),
      blurStrength: number('blurStrength', 0),
      cropLeft: number('cropLeft', 0),
      cropRight: number('cropRight', 0),
      cropTop: number('cropTop', 0),
      cropBottom: number('cropBottom', 0),
      cropZoomFill: json['cropZoomFill'] == true,
      clippingMaskLayerId: json['clippingMaskLayerId']?.toString(),
      clippingMaskInvert: json['clippingMaskInvert'] == true,
      chromaKeyEnabled: json['chromaKeyEnabled'] == true,
      chromaKeyColor: (json['chromaKeyColor'] ?? 'green').toString(),
      chromaSimilarity: number('chromaSimilarity', 0.25),
      chromaBlend: number('chromaBlend', 0.10),
      chromaDespill: json['chromaDespill'] != false,
      chromaSpillSuppression: number('chromaSpillSuppression', 0.45),
      chromaEdgeFeather: number('chromaEdgeFeather', 0.0),
      easing: (json['easing'] ?? 'ease_in_out').toString(),
      keyframes: (json['keyframes'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => KeyframePoint.fromJson(JsonMap.from(item)))
          .toList(),
    );
  }

  void reset() {
    blendMode = 'normal';
    maskType = 'none';
    maskSize = 0.65;
    maskX = 0.5;
    maskY = 0.5;
    maskRadius = 0.20;
    maskFeather = 5.0;
    maskInvert = false;
    blurType = 'gaussian';
    blurStrength = 0.0;
    cropLeft = 0.0;
    cropRight = 0.0;
    cropTop = 0.0;
    cropBottom = 0.0;
    cropZoomFill = false;
    clippingMaskLayerId = null;
    clippingMaskInvert = false;
    chromaKeyEnabled = false;
    chromaKeyColor = 'green';
    chromaSimilarity = 0.25;
    chromaBlend = 0.10;
    chromaDespill = true;
    chromaSpillSuppression = 0.45;
    chromaEdgeFeather = 0.0;
    easing = 'ease_in_out';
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

  static Map<String, JsonMap> toJson() => {
        for (final entry in _items.entries)
          entry.key: entry.value.toJson(),
      };

  static void restoreJson(dynamic raw) {
    _items.clear();
    if (raw is! Map) return;
    raw.forEach((key, value) {
      if (key != null && value is Map) {
        _items[key.toString()] =
            AdvancedEffectsData.fromJson(JsonMap.from(value));
      }
    });
  }

  /// Finds the video clip/layer ID currently clipped by [maskLayerId], if any.
  static String? findTargetIdUsingMaskLayer(String maskLayerId) {
    for (final entry in _items.entries) {
      if (entry.value.clippingMaskLayerId == maskLayerId) {
        return entry.key;
      }
    }
    return null;
  }

  /// Releases [maskLayerId] from any clip/layer using it as a Clipping Mask.
  static void releaseMaskLayer(String maskLayerId) {
    for (final fx in _items.values) {
      if (fx.clippingMaskLayerId == maskLayerId) {
        fx.clippingMaskLayerId = null;
        fx.clippingMaskInvert = false;
      }
    }
  }
}

class PropertiesPanel extends StatefulWidget {
  final VideoClipItem? selectedClip;
  final String selectedClipTarget; // 'video' or 'audio'
  final TimelineLayer? selectedLayer;
  final LayerStyle? selectedLayerStyle;
  final CaptionItem? selectedCaption;
  final CaptionTrackStyle? captionStyle;
  final String selectedCaptionTrackId;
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
  final void Function(TimelineLayer layer)? onPickLayerCustomFont;
  final VoidCallback? onPickCaptionFont;
  final void Function(TimelineLayer layer)? onPickLayerFont;
  final String? loadedCaptionFontFamily;
  final String? Function(String layerId)? getLayerFontFamily;
  final void Function(TimelineLayer nestLayer)? onUnnestLayer;
  final void Function(TimelineLayer nestLayer, String childId)?
      onExtractFromNest;
  final List<TimelineLayer> availableMaskLayers;
  final void Function(TimelineLayer maskLayer)? onUseLayerAsClippingMask;
  final void Function(String targetOrMaskId)? onReleaseClippingMask;

  const PropertiesPanel({
    super.key,
    required this.selectedClip,
    required this.selectedClipTarget,
    required this.selectedLayer,
    required this.selectedLayerStyle,
    this.selectedCaption,
    this.captionStyle,
    this.selectedCaptionTrackId = 'C1',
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
    this.onPickLayerCustomFont,
    this.onPickCaptionFont,
    this.onPickLayerFont,
    this.loadedCaptionFontFamily,
    this.getLayerFontFamily,
    this.onUnnestLayer,
    this.onExtractFromNest,
    this.availableMaskLayers = const [],
    this.onUseLayerAsClippingMask,
    this.onReleaseClippingMask,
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
    'crop': true,
    'clip_speed': true,
    'clip_audio': true,
    'keyframes': true,
    'chroma_key': true,
    'clipping_mask': true,
    'mask': true,
    'blend': false,
    'blur': false,
    'text_motion': true,
    'text_typography': true,
    'text_appearance': true,
    'sticker_editor': true,
    'spectrum_editor': true,
    'layer_style': true,
    'layer_transform': true,
    'layer_timing': false,
    'cap_block': true,
    'cap_style': true,
  };

  int _stickerResetCounter = 0;

  @override
  void initState() {
    super.initState();
    if (widget.selectedClipTarget == 'audio') {
      _clipSubTab = 2;
    }
    ToolCommandRegistry.requestedFocusId.addListener(_openRequestedProperty);
    _openRequestedProperty();
  }

  @override
  void dispose() {
    ToolCommandRegistry.requestedFocusId.removeListener(_openRequestedProperty);
    super.dispose();
  }

  void _openRequestedProperty() {
    final id = ToolCommandRegistry.requestedFocusId.value;
    if (id == 'chroma-key') {
      setState(() {
        _clipSubTab = 1;
        _layerSubTab = 1;
        _expandedCards['chroma_key'] = true;
      });
      ToolCommandRegistry.clearFocus(id!);
    } else if (id == 'keyframe-graph-editor') {
      setState(() {
        _clipSubTab = 0;
        _layerSubTab = 0;
        _expandedCards['keyframes'] = true;
      });
      ToolCommandRegistry.clearFocus(id!);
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
    return fx.keyframes
        .any((k) => (k.timeSec - widget.currentSec).abs() < 0.08);
  }

  /// Auto-updates existing keyframe at current playhead when user drags a slider (Premiere Pro behavior!)
  void _syncKeyframeIfActive({
    required AdvancedEffectsData fx,
    required double scale,
    required double rotation,
    required double xPos,
    required double yPos,
    required double opacity,
  }) {
    final t = double.parse(widget.currentSec.toStringAsFixed(2));
    final idx = fx.keyframes.indexWhere((k) => (k.timeSec - t).abs() < 0.08);
    if (idx == -1) return;
    fx.keyframes[idx] = fx.keyframes[idx].copyWith(
      scale: scale,
      rotation: rotation,
      xPos: xPos,
      yPos: yPos,
      opacity: opacity,
      blur: fx.blurStrength,
      maskSize: fx.maskSize,
      maskX: fx.maskX,
      maskY: fx.maskY,
      maskRadius: fx.maskRadius,
    );
  }

  void _toggleOrAddKeyframe({
    required AdvancedEffectsData fx,
    required double scale,
    required double rotation,
    required double xPos,
    required double yPos,
    required double opacity,
    bool allowRemoveIfExists = true,
  }) {
    final t = double.parse(widget.currentSec.toStringAsFixed(2));
    final existingIdx =
        fx.keyframes.indexWhere((k) => (k.timeSec - t).abs() < 0.08);

    if (existingIdx != -1 && allowRemoveIfExists) {
      fx.keyframes.removeAt(existingIdx);
      widget.onChanged();
      return;
    }

    fx.keyframes.removeWhere((k) => (k.timeSec - t).abs() < 0.08);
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
      maskRadius: fx.maskRadius,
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
      margin: const EdgeInsets.only(bottom: 8),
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
                  padding: const EdgeInsets.symmetric(vertical: 5.5, horizontal: 4),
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
      margin: const EdgeInsets.only(bottom: 7),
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
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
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

  /// Pro Slider Row with Click-to-Type Exact Value Badge + Reset (↺) + Keyframe Diamond (◇ / ◆)
  Widget _sliderRow({
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    double? editMin,
    double? editMax,
    double? editScale,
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
    final resolvedScale =
        editScale ?? (valueText.trim().endsWith('%') ? 100.0 : 1.0);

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
            _EditableValueBadge(
              value: value,
              valueText: valueText,
              editMin: editMin ?? min,
              editMax: editMax ?? max,
              editScale: resolvedScale,
              activeColor: activeColor,
              isModified: isModified,
              enabled: !widget.isProcessing,
              onSubmitted: onChangedVal,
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
                    ? 'Remove Keyframe at ${widget.currentSec.toStringAsFixed(1)}s'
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
                      size: 13.5,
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

  /// Premiere Pro-style Compact Toggle Icon/Text Button (shrink-wraps tightly, never stretches!)
  Widget _styleToggleBtn({
    required String tooltip,
    required bool active,
    required VoidCallback? onTap,
    Widget? child,
    IconData? icon,
    String? text,
    TextStyle? textStyle,
    double? width,
    Color activeColor = const Color(0xFF06B6D4),
  }) {
    final content = child ??
        (icon != null
            ? Icon(
                icon,
                size: 14,
                color: active ? Colors.white : Colors.white70,
              )
            : Text(
                text ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (textStyle ??
                        const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ))
                    .copyWith(
                  color: active ? Colors.white : Colors.white70,
                ),
              ));

    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: widget.isProcessing ? null : onTap,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          height: 26,
          width: width,
          constraints: const BoxConstraints(minWidth: 26),
          padding: EdgeInsets.symmetric(horizontal: width != null ? 0 : 7),
          decoration: BoxDecoration(
            color: active ? activeColor.withAlpha(48) : const Color(0xFF0A101F),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: active ? activeColor : Colors.white.withAlpha(22),
              width: active ? 1.2 : 0.9,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [content],
          ),
        ),
      ),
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

  /// Inline Keyframe Control Strip (Works directly inside Align & Transform AND Effects Tab)
  Widget _buildKeyframeStrip({
    required AdvancedEffectsData fx,
    required bool hasKfNow,
    required VoidCallback onAddOrUpdate,
  }) {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: const Color(0xFF0A1020),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: fx.keyframes.isNotEmpty
              ? const Color(0xFFFACC15).withAlpha(90)
              : Colors.white.withAlpha(14),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.diamond_rounded,
                  size: 12, color: Color(0xFFFACC15)),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  fx.keyframes.isEmpty
                      ? 'Keyframes (Off — Click ◇ to Animate)'
                      : 'Keyframes (${fx.keyframes.length} active)',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                    color: fx.keyframes.isNotEmpty
                        ? const Color(0xFFFACC15)
                        : Colors.white54,
                  ),
                ),
              ),
              InkWell(
                onTap: widget.isProcessing ? null : onAddOrUpdate,
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFACC15).withAlpha(34),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                        color: const Color(0xFFFACC15).withAlpha(140)),
                  ),
                  child: Text(
                    hasKfNow
                        ? 'Update (${widget.currentSec.toStringAsFixed(1)}s)'
                        : '+ Keyframe (${widget.currentSec.toStringAsFixed(1)}s)',
                    style: const TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFFACC15),
                    ),
                  ),
                ),
              ),
              if (fx.keyframes.isNotEmpty) ...[
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Clear all keyframes',
                  child: InkWell(
                    onTap: widget.isProcessing
                        ? null
                        : () {
                            fx.keyframes.clear();
                            widget.onChanged();
                          },
                    child: const Icon(Icons.delete_sweep_rounded,
                        size: 14, color: Colors.redAccent),
                  ),
                ),
              ],
            ],
          ),
          // Smooth Animation Curve Selector: Linear | Ease In | Ease Out | Ease In-Out
          const SizedBox(height: 6),
          Row(
            children: [
              const Text(
                'Curve:',
                style: TextStyle(fontSize: 9.5, color: Colors.white54),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Row(
                  children: [
                    for (final opt in const [
                      (key: 'linear', label: 'Linear', tip: 'Constant steady speed'),
                      (key: 'ease_in', label: 'Ease In', tip: 'Starts slow, speeds up smoothly'),
                      (key: 'ease_out', label: 'Ease Out', tip: 'Starts fast, lands softly (Premiere/CapCut style)'),
                      (key: 'ease_in_out', label: 'In-Out', tip: 'Smooth start & soft stop (S-Curve)'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 3),
                          child: Tooltip(
                            message: opt.tip,
                            child: InkWell(
                              onTap: widget.isProcessing
                                  ? null
                                  : () {
                                      fx.easing = opt.key;
                                      for (int i = 0; i < fx.keyframes.length; i++) {
                                        fx.keyframes[i] = fx.keyframes[i]
                                            .copyWith(easingType: 'inherit');
                                      }
                                      widget.onChanged();
                                    },
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 3.5),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: fx.easing == opt.key
                                      ? const Color(0xFF06B6D4).withAlpha(55)
                                      : const Color(0xFF151E32),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: fx.easing == opt.key
                                        ? const Color(0xFF06B6D4)
                                        : Colors.white.withAlpha(20),
                                    width: fx.easing == opt.key ? 1.2 : 0.8,
                                  ),
                                ),
                                child: Text(
                                  opt.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: fx.easing == opt.key
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                    color: fx.easing == opt.key
                                        ? Colors.white
                                        : Colors.white60,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (fx.keyframes.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 5),
              child: Text(
                'Tip: Click any number badge to type exact values (e.g. -50 or 100), then add 2 keyframes & pick Ease Out / In-Out!',
                style: TextStyle(fontSize: 9, color: Colors.white54),
              ),
            )
          else ...[
            if (fx.keyframes.length >= 2)
              KeyframeGraphEditor(
                keyframes: fx.keyframes,
                globalEasing: fx.easing,
                onChanged: (updated) {
                  fx.keyframes
                    ..clear()
                    ..addAll(updated);
                  widget.onChanged();
                },
              ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (int i = 0; i < fx.keyframes.length; i++)
                  InputChip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    avatar: const Icon(Icons.diamond_rounded,
                        size: 11, color: Color(0xFFFACC15)),
                    label: Text(
                      '${fx.keyframes[i].timeSec.toStringAsFixed(1)}s',
                      style: const TextStyle(
                          fontSize: 9.5, fontFamily: 'Consolas'),
                    ),
                    backgroundColor:
                        (fx.keyframes[i].timeSec - widget.currentSec).abs() <
                                0.08
                            ? const Color(0xFFFACC15).withAlpha(36)
                            : const Color(0xFF151E32),
                    onPressed: widget.onSeek != null
                        ? () => widget.onSeek!(fx.keyframes[i].timeSec)
                        : null,
                    deleteIcon: const Icon(Icons.close_rounded, size: 11),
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
    );
  }

  /// Non-Destructive Video / Image Crop Card (Left, Right, Top, Bottom + Presets + Zoom to Fill)
  Widget _buildCropCard(AdvancedEffectsData fx) {
    Widget presetChip(
      String label, {
      required double l,
      required double r,
      required double t,
      required double b,
      bool? zoom,
    }) {
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: InkWell(
            onTap: widget.isProcessing
                ? null
                : () {
                    fx.cropLeft = l;
                    fx.cropRight = r;
                    fx.cropTop = t;
                    fx.cropBottom = b;
                    if (zoom != null) fx.cropZoomFill = zoom;
                    widget.onChanged();
                  },
            borderRadius: BorderRadius.circular(5),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFF0A101F),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: Colors.white.withAlpha(24)),
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white70,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return _collapsibleCard(
      cardKey: 'crop',
      title: 'Crop Video (Left / Right / Top / Bottom)',
      icon: Icons.crop_rounded,
      accent: const Color(0xFF38BDF8),
      isActive: fx.hasCrop,
      badgeText: fx.hasCrop ? 'CROPPED' : null,
      onResetCard: () {
        fx.cropLeft = 0.0;
        fx.cropRight = 0.0;
        fx.cropTop = 0.0;
        fx.cropBottom = 0.0;
        fx.cropZoomFill = false;
        widget.onChanged();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              presetChip('Split L', l: 0.0, r: 0.50, t: 0.0, b: 0.0, zoom: false),
              presetChip('Split R', l: 0.50, r: 0.0, t: 0.0, b: 0.0, zoom: false),
              presetChip('1:1 Sq', l: 0.22, r: 0.22, t: 0.0, b: 0.0),
              presetChip('Cinema', l: 0.0, r: 0.0, t: 0.12, b: 0.12),
            ],
          ),
          const SizedBox(height: 8),
          _sliderRow(
            label: 'Crop Left',
            valueText: '${(fx.cropLeft * 100).round()}%',
            value: fx.cropLeft,
            defaultValue: 0.0,
            min: 0.0,
            max: 0.80,
            divisions: 80,
            activeColor: const Color(0xFF38BDF8),
            onChangedVal: (v) {
              fx.cropLeft = v.clamp(0.0, (0.90 - fx.cropRight).clamp(0.0, 0.85)).toDouble();
              widget.onChanged();
            },
          ),
          _sliderRow(
            label: 'Crop Right',
            valueText: '${(fx.cropRight * 100).round()}%',
            value: fx.cropRight,
            defaultValue: 0.0,
            min: 0.0,
            max: 0.80,
            divisions: 80,
            activeColor: const Color(0xFF38BDF8),
            onChangedVal: (v) {
              fx.cropRight = v.clamp(0.0, (0.90 - fx.cropLeft).clamp(0.0, 0.85)).toDouble();
              widget.onChanged();
            },
          ),
          _sliderRow(
            label: 'Crop Top',
            valueText: '${(fx.cropTop * 100).round()}%',
            value: fx.cropTop,
            defaultValue: 0.0,
            min: 0.0,
            max: 0.80,
            divisions: 80,
            activeColor: const Color(0xFFA855F7),
            onChangedVal: (v) {
              fx.cropTop = v.clamp(0.0, (0.90 - fx.cropBottom).clamp(0.0, 0.85)).toDouble();
              widget.onChanged();
            },
          ),
          _sliderRow(
            label: 'Crop Bottom',
            valueText: '${(fx.cropBottom * 100).round()}%',
            value: fx.cropBottom,
            defaultValue: 0.0,
            min: 0.0,
            max: 0.80,
            divisions: 80,
            activeColor: const Color(0xFFA855F7),
            onChangedVal: (v) {
              fx.cropBottom = v.clamp(0.0, (0.90 - fx.cropTop).clamp(0.0, 0.85)).toDouble();
              widget.onChanged();
            },
          ),
          if (fx.hasCrop) ...[
            const SizedBox(height: 4),
            StudioCompactToggle(
              label: 'Zoom to Fill (Remove Black Borders)',
              subtitle: 'OFF = keep position (great for Split-Screen podcasts)',
              value: fx.cropZoomFill,
              activeColor: const Color(0xFF38BDF8),
              enabled: !widget.isProcessing,
              boxed: true,
              onChanged: (v) {
                fx.cropZoomFill = v;
                widget.onChanged();
              },
            ),
          ],
        ],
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

    void kfForceAdd() => _toggleOrAddKeyframe(
          fx: fx,
          scale: scale,
          rotation: rotation,
          xPos: xPos,
          yPos: yPos,
          opacity: opacity,
          allowRemoveIfExists: false,
        );

    void syncKf() => _syncKeyframeIfActive(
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
          child: _buildKeyframeStrip(
            fx: fx,
            hasKfNow: hasKfNow,
            onAddOrUpdate: kfForceAdd,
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
            fx.chromaSpillSuppression = 0.45;
            fx.chromaEdgeFeather = 0.0;
            widget.onChanged();
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioCompactToggle(
                label: 'Enable Chroma Key',
                subtitle: 'Remove green or blue screen background on export',
                value: fx.chromaKeyEnabled,
                activeColor: const Color(0xFF22C55E),
                enabled: !widget.isProcessing,
                onChanged: (v) {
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
                _sliderRow(
                  label: 'Spill Suppression',
                  valueText:
                      '${(fx.chromaSpillSuppression * 100).round()}%',
                  value: fx.chromaSpillSuppression,
                  defaultValue: 0.45,
                  min: 0.0,
                  max: 1.0,
                  divisions: 100,
                  activeColor: const Color(0xFF06B6D4),
                  onChangedVal: (v) {
                    fx.chromaSpillSuppression = v;
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Edge Feather',
                  valueText: '${fx.chromaEdgeFeather.toStringAsFixed(1)} px',
                  value: fx.chromaEdgeFeather,
                  defaultValue: 0.0,
                  min: 0.0,
                  max: 20.0,
                  divisions: 40,
                  activeColor: const Color(0xFF06B6D4),
                  onChangedVal: (v) {
                    fx.chromaEdgeFeather = v;
                    widget.onChanged();
                  },
                ),
                StudioCompactToggle(
                  label: 'Enable Spill Suppression',
                  subtitle: 'Remove green/blue fringe from keyed edges',
                  value: fx.chromaDespill,
                  activeColor: const Color(0xFF06B6D4),
                  enabled: !widget.isProcessing,
                  onChanged: (v) {
                    fx.chromaDespill = v;
                    widget.onChanged();
                  },
                ),
              ],
            ],
          ),
        ),

        // 3. MASK & MASK KEYFRAMES (Includes Rounded Rectangle Corner Radius!)
        _collapsibleCard(
          cardKey: 'mask',
          title: 'Mask & Mask Keyframes',
          icon: Icons.crop_free_rounded,
          accent: const Color(0xFF06B6D4),
          isActive: fx.maskType != 'none',
          badgeText: fx.maskType == 'rounded_rect'
              ? 'ROUNDED'
              : (fx.maskType != 'none' ? fx.maskType.toUpperCase() : null),
          onResetCard: () {
            fx.maskType = 'none';
            fx.maskSize = 0.65;
            fx.maskX = 0.5;
            fx.maskY = 0.5;
            fx.maskRadius = 0.20;
            fx.maskFeather = 5.0;
            fx.maskInvert = false;
            widget.onChanged();
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: const [
                  'none',
                  'rectangle',
                  'rounded_rect',
                  'circle',
                  'split_h',
                  'split_v',
                ].contains(fx.maskType)
                    ? fx.maskType
                    : 'none',
                isDense: true,
                style: const TextStyle(fontSize: 11.5, color: Colors.white),
                decoration: const InputDecoration(labelText: 'Mask Shape'),
                items: const [
                  DropdownMenuItem(value: 'none', child: Text('None')),
                  DropdownMenuItem(
                      value: 'rectangle', child: Text('Rectangle Mask (Sharp)')),
                  DropdownMenuItem(
                      value: 'rounded_rect',
                      child: Text('Rounded Rectangle Mask (Soft Corners)')),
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
                    syncKf();
                    widget.onChanged();
                  },
                ),
                if (fx.maskType == 'rounded_rect')
                  _sliderRow(
                    label: 'Corner Radius (Roundness)',
                    valueText: '${(fx.maskRadius * 200).round()}%',
                    value: fx.maskRadius,
                    defaultValue: 0.20,
                    min: 0.0,
                    max: 0.50,
                    editMin: 0.0,
                    editMax: 0.50,
                    editScale: 200.0,
                    divisions: 50,
                    keyframeActive: hasKfNow,
                    onKeyframeTap: kfAction,
                    activeColor: const Color(0xFF22D3EE),
                    onChangedVal: (v) {
                      fx.maskRadius = v.clamp(0.0, 0.50).toDouble();
                      syncKf();
                      widget.onChanged();
                    },
                  ),
                if (fx.maskType == 'rectangle' ||
                    fx.maskType == 'rounded_rect' ||
                    fx.maskType == 'circle') ...[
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
                      syncKf();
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
                      syncKf();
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
                StudioCompactToggle(
                  label: 'Invert Mask',
                  value: fx.maskInvert,
                  activeColor: const Color(0xFF06B6D4),
                  enabled: !widget.isProcessing,
                  boxed: true,
                  onChanged: (v) {
                    fx.maskInvert = v;
                    widget.onChanged();
                  },
                ),
                const SizedBox(height: 4),
                OutlinedButton.icon(
                  onPressed: widget.isProcessing ? null : kfForceAdd,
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

        // 3B. PHOTOSHOP-STYLE CLIPPING MASK (Put Video Inside Shape, PNG Image, or Text!)
        () {
          final eligibleMasks = widget.availableMaskLayers
              .where((l) =>
                  l.id != itemId &&
                  (l.type == 'shape' || l.type == 'image' || l.type == 'text'))
              .toList();
          final currentMaskId = (fx.clippingMaskLayerId != null &&
                  eligibleMasks.any((l) => l.id == fx.clippingMaskLayerId))
              ? fx.clippingMaskLayerId!
              : '';
          final isMasked = currentMaskId.isNotEmpty;
          return _collapsibleCard(
            cardKey: 'clipping_mask',
            title: 'Clipping Mask (Photoshop Style)',
            icon: Icons.filter_center_focus_rounded,
            accent: const Color(0xFFEC4899),
            isActive: isMasked,
            badgeText: isMasked ? 'CLIPPED' : null,
            onResetCard: () {
              fx.clippingMaskLayerId = null;
              fx.clippingMaskInvert = false;
              widget.onChanged();
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (eligibleMasks.isEmpty)
                  const Text(
                    'Add a Shape, PNG Image, or Text layer above this video on the timeline — then pick it here (or right-click it on the timeline) to put this video inside it!',
                    style: TextStyle(fontSize: 10.5, color: Colors.white60, height: 1.35),
                  )
                else ...[
                  DropdownButtonFormField<String>(
                    value: currentMaskId,
                    isDense: true,
                    isExpanded: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Clip Video Inside Layer',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('None (Full Video)'),
                      ),
                      for (final ml in eligibleMasks)
                        DropdownMenuItem(
                          value: ml.id,
                          child: Text(
                            '[${ml.type.toUpperCase()}] ${ml.name}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: widget.isProcessing
                        ? null
                        : (v) {
                            final picked = (v == null || v.isEmpty) ? null : v;
                            if (picked != null) {
                              EffectsStore.releaseMaskLayer(picked);
                            }
                            fx.clippingMaskLayerId = picked;
                            if (picked == null) {
                              fx.clippingMaskInvert = false;
                            }
                            widget.onChanged();
                          },
                  ),
                  if (isMasked) ...[
                    const SizedBox(height: 8),
                    StudioCompactToggle(
                      label: 'Invert Clipping Mask (Punch Hole)',
                      subtitle: 'Hides video inside the shape/text instead',
                      value: fx.clippingMaskInvert,
                      activeColor: const Color(0xFFEC4899),
                      enabled: !widget.isProcessing,
                      boxed: true,
                      onChanged: (v) {
                        fx.clippingMaskInvert = v;
                        widget.onChanged();
                      },
                    ),
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed: widget.isProcessing
                          ? null
                          : () {
                              if (widget.onReleaseClippingMask != null) {
                                widget.onReleaseClippingMask!(itemId);
                              } else {
                                fx.clippingMaskLayerId = null;
                                fx.clippingMaskInvert = false;
                                widget.onChanged();
                              }
                            },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFF472B6),
                        side: BorderSide(
                            color: const Color(0xFFEC4899).withAlpha(135)),
                      ),
                      icon: const Icon(Icons.link_off_rounded, size: 13.5),
                      label: const Text('Release Clipping Mask',
                          style: TextStyle(fontSize: 11)),
                    ),
                    const SizedBox(height: 5),
                    const Text(
                      'Tip: Drag the Shape/Text/Image on Preview to move the mask window, or adjust Video Scale & X/Y to pan inside it.',
                      style: TextStyle(fontSize: 9.5, color: Colors.white54),
                    ),
                  ],
                ],
              ],
            ),
          );
        }(),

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
            syncKf();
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
                  syncKf();
                  widget.onChanged();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAdjustmentLayerControls(TimelineLayer layer) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF171A21),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFF59E0B).withAlpha(90)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Shared effects apply to visible video and image clips beneath this layer.',
            style: TextStyle(color: Colors.white60, fontSize: 9.5),
          ),
          const SizedBox(height: 5),
          _sliderRow(
            label: 'Brightness',
            valueText: layer.adjustmentBrightness.toStringAsFixed(2),
            value: layer.adjustmentBrightness,
            defaultValue: 0.0,
            min: -1.0,
            max: 1.0,
            divisions: 40,
            activeColor: const Color(0xFFF59E0B),
            onChangedVal: (value) {
              layer.adjustmentBrightness = value;
              widget.onChanged();
            },
          ),
          _sliderRow(
            label: 'Contrast',
            valueText: layer.adjustmentContrast.toStringAsFixed(2),
            value: layer.adjustmentContrast,
            defaultValue: 1.0,
            min: 0.0,
            max: 2.0,
            divisions: 40,
            activeColor: const Color(0xFFF59E0B),
            onChangedVal: (value) {
              layer.adjustmentContrast = value;
              widget.onChanged();
            },
          ),
          _sliderRow(
            label: 'Saturation',
            valueText: layer.adjustmentSaturation.toStringAsFixed(2),
            value: layer.adjustmentSaturation,
            defaultValue: 1.0,
            min: 0.0,
            max: 2.0,
            divisions: 40,
            activeColor: const Color(0xFFF59E0B),
            onChangedVal: (value) {
              layer.adjustmentSaturation = value;
              widget.onChanged();
            },
          ),
          _sliderRow(
            label: 'Blur',
            valueText: '${layer.adjustmentBlur.toStringAsFixed(1)} px',
            value: layer.adjustmentBlur,
            defaultValue: 0.0,
            min: 0.0,
            max: 20.0,
            divisions: 40,
            activeColor: const Color(0xFFF59E0B),
            onChangedVal: (value) {
              layer.adjustmentBlur = value;
              widget.onChanged();
            },
          ),
          _sliderRow(
            label: 'Film Grain',
            valueText: '${layer.adjustmentGrain.round()}%',
            value: layer.adjustmentGrain,
            defaultValue: 0.0,
            min: 0.0,
            max: 100.0,
            divisions: 50,
            activeColor: const Color(0xFFF59E0B),
            onChangedVal: (value) {
              layer.adjustmentGrain = value;
              widget.onChanged();
            },
          ),
          _sliderRow(
            label: 'Effect Opacity',
            valueText: '${(layer.adjustmentOpacity * 100).round()}%',
            value: layer.adjustmentOpacity,
            defaultValue: 1.0,
            min: 0.0,
            max: 1.0,
            divisions: 20,
            activeColor: const Color(0xFFF59E0B),
            onChangedVal: (value) {
              layer.adjustmentOpacity = value;
              widget.onChanged();
            },
          ),
        ],
      ),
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
                'Click any Video (V1), Audio (A1), Caption (C1), Text, Image, or Shape block on the timeline to edit its properties & keyframes.',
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
          title: 'Selected Caption Block (${widget.selectedCaptionTrackId})',
          icon: Icons.closed_caption_rounded,
          accent: widget.selectedCaptionTrackId == 'C3'
              ? const Color(0xFFF472B6)
              : (widget.selectedCaptionTrackId == 'C2'
                  ? const Color(0xFF22D3EE)
                  : const Color(0xFFFACC15)),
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
          title: '${widget.selectedCaptionTrackId} Track Style & Animation',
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
              if (style.usesHighlightColor) ...[
                const SizedBox(height: 8),
                StudioColorSwatchButton(
                  label: 'Highlight / Accent Color',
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
              InkWell(
                onTap: widget.isProcessing
                    ? null
                    : () async {
                        if (widget.onPickCaptionFont != null) {
                          widget.onPickCaptionFont!();
                        } else {
                          final picked = await showStudioFontPickerDialog(
                            context,
                            currentFontName: style.fontPresetName,
                            currentFontPath: style.customFontPath ??
                                StudioFontManager.resolvePath(
                                    style.fontPresetName),
                            initialCategory: style.isRtl ? 'urdu' : 'all',
                          );
                          if (picked != null && picked.localPath != null) {
                            style.fontPresetName = picked.name;
                            style.customFontPath = picked.localPath;
                            widget.onChanged();
                          }
                        }
                      },
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: StudioTheme.current.bgInput,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: StudioTheme.current.border),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.font_download_rounded,
                          size: 13.5, color: StudioTheme.current.accentSoft),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          style.customFontPath != null
                              ? StudioFontManager.displayNameForPath(
                                  style.customFontPath,
                                  fallback: style.fontPresetName,
                                )
                              : style.fontPresetName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontFamily: widget.loadedCaptionFontFamily,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: StudioTheme.current.accent.withAlpha(30),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '${StudioFontManager.allFonts.length} Fonts',
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.bold,
                            color: StudioTheme.current.accentSoft,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: StudioCompactToggle(
                      label: 'Bold (B)',
                      value: style.isBold,
                      activeColor: const Color(0xFF06B6D4),
                      enabled: !widget.isProcessing,
                      boxed: true,
                      onChanged: (v) {
                        style.isBold = v;
                        widget.onChanged();
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: StudioCompactToggle(
                      label: 'Italic (I)',
                      value: style.isItalic,
                      activeColor: const Color(0xFFA855F7),
                      enabled: !widget.isProcessing,
                      boxed: true,
                      onChanged: (v) {
                        style.isItalic = v;
                        widget.onChanged();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              StudioColorSwatchButton(
                label: 'Text Color',
                color: ColorUtils.parseColor(style.textColorHex),
                enabled: !widget.isProcessing,
                onColorPicked: (c) {
                  style.textColorHex = ColorUtils.toHex(c);
                  widget.onChanged();
                },
              ),
              const SizedBox(height: 6),
              StudioCompactToggle(
                label: 'Background Box (ON / OFF)',
                value: style.hasBackgroundBox,
                activeColor: const Color(0xFFA855F7),
                enabled: !widget.isProcessing,
                boxed: true,
                onChanged: (v) {
                  style.hasBackgroundBox = v;
                  if (v && style.bgOpacity < 0.08) {
                    style.bgOpacity = 0.65;
                  }
                  widget.onChanged();
                },
              ),
              if (style.hasBackgroundBox) ...[
                const SizedBox(height: 6),
                StudioColorSwatchButton(
                  label: 'Box Color',
                  color: ColorUtils.parseColor(style.bgColorHex,
                      fallback: Colors.black),
                  enabled: !widget.isProcessing,
                  onColorPicked: (c) {
                    style.bgColorHex = ColorUtils.toHex(c);
                    style.hasBackgroundBox = true;
                    widget.onChanged();
                  },
                ),
                const SizedBox(height: 6),
                _sliderRow(
                  label: 'Box Opacity',
                  valueText: '${(style.bgOpacity * 100).round()}%',
                  value: style.bgOpacity,
                  defaultValue: 0.65,
                  min: 0.0,
                  max: 1.0,
                  divisions: 20,
                  activeColor: const Color(0xFFA855F7),
                  onChangedVal: (v) {
                    style.bgOpacity = v;
                    // Keep hasBackgroundBox true so the Opacity slider stays visible even at 0%
                    widget.onChanged();
                  },
                ),
              ],
              const SizedBox(height: 6),
              StudioCompactToggle(
                label: 'Caption Stroke / Outline',
                value: style.hasStroke,
                activeColor: const Color(0xFF06B6D4),
                enabled: !widget.isProcessing,
                boxed: true,
                onChanged: (v) {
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
              const SizedBox(height: 6),
              StudioCompactToggle(
                label: 'Drop Shadow (ON / OFF)',
                value: style.hasShadow,
                activeColor: const Color(0xFFFACC15),
                enabled: !widget.isProcessing,
                boxed: true,
                onChanged: (v) {
                  style.hasShadow = v;
                  widget.onChanged();
                },
              ),
              if (style.hasShadow) ...[
                const SizedBox(height: 6),
                StudioColorSwatchButton(
                  label: 'Shadow Color',
                  color: ColorUtils.parseColor(style.shadowColorHex,
                      fallback: Colors.black),
                  enabled: !widget.isProcessing,
                  onColorPicked: (c) {
                    style.shadowColorHex = ColorUtils.toHex(c);
                    widget.onChanged();
                  },
                ),
                const SizedBox(height: 6),
                _sliderRow(
                  label: 'Shadow Opacity',
                  valueText: '${(style.shadowOpacity * 100).round()}%',
                  value: style.shadowOpacity,
                  defaultValue: 0.80,
                  min: 0.1,
                  max: 1.0,
                  divisions: 18,
                  activeColor: const Color(0xFFFACC15),
                  onChangedVal: (v) {
                    style.shadowOpacity = v;
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Shadow Distance',
                  valueText: '${style.shadowDistance.toStringAsFixed(1)} px',
                  value: style.shadowDistance,
                  defaultValue: 3.0,
                  min: 0.0,
                  max: 16.0,
                  divisions: 32,
                  activeColor: const Color(0xFFFACC15),
                  onChangedVal: (v) {
                    style.shadowDistance = v;
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Shadow Blur',
                  valueText: '${style.shadowBlur.toStringAsFixed(1)} px',
                  value: style.shadowBlur,
                  defaultValue: 4.0,
                  min: 0.0,
                  max: 20.0,
                  divisions: 40,
                  activeColor: const Color(0xFFFACC15),
                  onChangedVal: (v) {
                    style.shadowBlur = v;
                    widget.onChanged();
                  },
                ),
              ],
              const SizedBox(height: 6),
              _sliderRow(
                label: 'Font Size (Click value to type up to 300)',
                valueText: '${style.fontSize.round()} px',
                value: style.fontSize,
                defaultValue: 28.0,
                min: 10,
                max: 160,
                editMin: 8,
                editMax: 300,
                onChangedVal: (v) {
                  style.fontSize = v;
                  widget.onChanged();
                },
              ),
              _sliderRow(
                label: 'Horizontal Position (X • Off-Screen OK)',
                valueText: '${(style.xPosition * 100).round()}%',
                value: style.xPosition,
                defaultValue: 0.50,
                min: -0.50,
                max: 1.50,
                editMin: -2.0,
                editMax: 3.0,
                activeColor: const Color(0xFF06B6D4),
                onChangedVal: (v) {
                  style.xPosition = v;
                  widget.onChanged();
                },
              ),
              _sliderRow(
                label: 'Vertical Position (Y • Off-Screen OK)',
                valueText: '${(style.yPosition * 100).round()}%',
                value: style.yPosition,
                defaultValue: 0.86,
                min: -0.50,
                max: 1.50,
                editMin: -2.0,
                editMax: 3.0,
                activeColor: const Color(0xFFA855F7),
                onChangedVal: (v) {
                  style.yPosition = v;
                  widget.onChanged();
                },
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: _styleToggleBtn(
                      tooltip: 'Align Left (15%)',
                      active: (style.xPosition - 0.15).abs() < 0.03,
                      icon: Icons.align_horizontal_left_rounded,
                      onTap: () {
                        style.xPosition = 0.15;
                        widget.onChanged();
                      },
                    ),
                  ),
                  const SizedBox(width: 3),
                  Expanded(
                    child: _styleToggleBtn(
                      tooltip: 'Center X (50%)',
                      active: (style.xPosition - 0.50).abs() < 0.03,
                      icon: Icons.align_horizontal_center_rounded,
                      onTap: () {
                        style.xPosition = 0.50;
                        widget.onChanged();
                      },
                    ),
                  ),
                  const SizedBox(width: 3),
                  Expanded(
                    child: _styleToggleBtn(
                      tooltip: 'Align Right (85%)',
                      active: (style.xPosition - 0.85).abs() < 0.03,
                      icon: Icons.align_horizontal_right_rounded,
                      onTap: () {
                        style.xPosition = 0.85;
                        widget.onChanged();
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _styleToggleBtn(
                      tooltip: 'Top (14%)',
                      active: (style.yPosition - 0.14).abs() < 0.03,
                      icon: Icons.align_vertical_top_rounded,
                      onTap: () {
                        style.yPosition = 0.14;
                        widget.onChanged();
                      },
                    ),
                  ),
                  const SizedBox(width: 3),
                  Expanded(
                    child: _styleToggleBtn(
                      tooltip: 'Center Y (50%)',
                      active: (style.yPosition - 0.50).abs() < 0.03,
                      icon: Icons.align_vertical_center_rounded,
                      onTap: () {
                        style.yPosition = 0.50;
                        widget.onChanged();
                      },
                    ),
                  ),
                  const SizedBox(width: 3),
                  Expanded(
                    child: _styleToggleBtn(
                      tooltip: 'Bottom (86%)',
                      active: (style.yPosition - 0.86).abs() < 0.03,
                      icon: Icons.align_vertical_bottom_rounded,
                      onTap: () {
                        style.yPosition = 0.86;
                        widget.onChanged();
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Premiere Pro Essential Graphics-Style Text Typography & Appearance Cards
  Widget _buildPremiereTextCards(TimelineLayer layer, LayerStyle style) {
    final currentFontLabel = StudioFontManager.displayNameForPath(
      layer.fontPath,
      fallback: p.basenameWithoutExtension(layer.fontPath),
    );
    final currentLayerFontFam = widget.getLayerFontFamily?.call(layer.id) ??
        StudioFontManager.cachedFamilyForPath(layer.fontPath);

    final currentPreset = TextMotionLibrary.byId(style.textAnimId);
    final hasMotion = style.hasMotionPreset;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 0. MOTION ANIMATION, LOWER THIRD & NEWS TICKER (پٹی) CONTROLS
        _collapsibleCard(
          cardKey: 'text_motion',
          title: style.tickerEnabled
              ? 'News Ticker Strip (پٹی)'
              : 'Motion Animation & Lower Third',
          icon: style.tickerEnabled
              ? Icons.subtitles_rounded
              : Icons.animation_rounded,
          accent: style.tickerEnabled
              ? const Color(0xFFFACC15)
              : const Color(0xFFA855F7),
          isActive: hasMotion,
          badgeText: style.tickerEnabled
              ? 'TICKER'
              : (currentPreset != null ? currentPreset.category.toUpperCase() : null),
          onResetCard: hasMotion
              ? () {
                  style.textAnimId = 'none';
                  style.tickerEnabled = false;
                  style.textSubtitle = '';
                  style.textBadge = '';
                  style.animSpeed = 1.0;
                  widget.onChanged();
                }
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Active Animation Preset Selector (276+ Presets + None)
              DropdownButtonFormField<String>(
                value: (style.textAnimId == 'none' ||
                        TextMotionLibrary.byId(style.textAnimId) != null)
                    ? style.textAnimId
                    : 'none',
                isDense: true,
                isExpanded: true,
                dropdownColor: const Color(0xFF0F172A),
                style: const TextStyle(fontSize: 11, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Animation Preset (276+ Styles)',
                  isDense: true,
                ),
                items: [
                  const DropdownMenuItem(
                    value: 'none',
                    child: Text('None (Static Plain Text)'),
                  ),
                  for (final pr in TextMotionLibrary.allPresets)
                    DropdownMenuItem(
                      value: pr.id,
                      child: Text(
                        '${pr.name} (${pr.category})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: widget.isProcessing
                    ? null
                    : (val) {
                        if (val == null) return;
                        if (val == 'none') {
                          style.textAnimId = 'none';
                          style.tickerEnabled = false;
                        } else {
                          final pr = TextMotionLibrary.byId(val);
                          if (pr != null) {
                            style.textAnimId = pr.id;
                            style.tickerEnabled = pr.isTicker;
                            style.accentColor = pr.accentColor;
                            style.accentColor2 = pr.accentColor2;
                            style.bgColor = pr.bgColor;
                            style.hasBackground = pr.hasBg;
                            layer.bgOpacity = pr.bgOpacity;
                            style.bgCornerRadius = pr.cornerRadius;
                            if (pr.isTicker) {
                              style.tickerDirection = pr.tickerDirection;
                              style.tickerSpeed = pr.tickerSpeed;
                              style.tickerHeight = pr.tickerHeight;
                              style.tickerPosition = pr.tickerPosition;
                            }
                            if (style.textBadge.isEmpty &&
                                pr.sampleBadge.isNotEmpty) {
                              style.textBadge = pr.sampleBadge;
                            }
                            if (style.textSubtitle.isEmpty &&
                                pr.sampleSubtitle.isNotEmpty) {
                              style.textSubtitle = pr.sampleSubtitle;
                            }
                          }
                        }
                        widget.onChanged();
                      },
              ),
              const SizedBox(height: 6),
              // Ticker Strip Mode Toggle
              Row(
                children: [
                  Expanded(
                    child: SwitchListTile.adaptive(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      activeColor: const Color(0xFFFACC15),
                      title: const Text(
                        'Scrolling News Ticker Strip (پٹی)',
                        style: TextStyle(fontSize: 11, color: Colors.white),
                      ),
                      value: style.tickerEnabled,
                      onChanged: widget.isProcessing
                          ? null
                          : (v) {
                              style.tickerEnabled = v;
                              if (v &&
                                  (style.textAnimId == 'none' ||
                                      !(TextMotionLibrary.byId(style.textAnimId)
                                              ?.isTicker ??
                                          false))) {
                                style.textAnimId = 'tk_urdu_breaking';
                              }
                              widget.onChanged();
                            },
                    ),
                  ),
                ],
              ),
              if (hasMotion) ...[
                const SizedBox(height: 4),
                // Badge & Subtitle inputs
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        key: ValueKey('badge_${layer.id}_${style.textAnimId}'),
                        initialValue: style.textBadge,
                        enabled: !widget.isProcessing,
                        style: const TextStyle(fontSize: 11, color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'Badge (LIVE / تازہ ترین / CH 01)',
                          isDense: true,
                        ),
                        onChanged: (v) {
                          style.textBadge = v;
                          widget.onChanged();
                        },
                      ),
                    ),
                  ],
                ),
                if (!style.tickerEnabled) ...[
                  const SizedBox(height: 6),
                  TextFormField(
                    key: ValueKey('sub_${layer.id}_${style.textAnimId}'),
                    initialValue: style.textSubtitle,
                    enabled: !widget.isProcessing,
                    textDirection:
                        style.isRtl ? TextDirection.rtl : TextDirection.ltr,
                    style: const TextStyle(fontSize: 11, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Subtitle / 2nd Line (Lower Third / Chapter)',
                      isDense: true,
                    ),
                    onChanged: (v) {
                      style.textSubtitle = v;
                      widget.onChanged();
                    },
                  ),
                ],
                const SizedBox(height: 6),
                // Accent Colors
                Row(
                  children: [
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Accent 1',
                        color: ColorUtils.parseColor(style.accentColor),
                        enabled: !widget.isProcessing,
                        onColorPicked: (c) {
                          style.accentColor = ColorUtils.toHex(c);
                          widget.onChanged();
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Accent 2',
                        color: ColorUtils.parseColor(style.accentColor2),
                        enabled: !widget.isProcessing,
                        onColorPicked: (c) {
                          style.accentColor2 = ColorUtils.toHex(c);
                          widget.onChanged();
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (style.tickerEnabled) ...[
                  // Ticker Direction & Edge
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: const {'auto', 'rtl', 'ltr'}
                                  .contains(style.tickerDirection)
                              ? style.tickerDirection
                              : 'auto',
                          isDense: true,
                          dropdownColor: const Color(0xFF0F172A),
                          style: const TextStyle(
                              fontSize: 10.5, color: Colors.white),
                          decoration: const InputDecoration(
                            labelText: 'Scroll Direction',
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(
                                value: 'auto', child: Text('Auto (UR← / EN→)')),
                            DropdownMenuItem(
                                value: 'rtl', child: Text('Right → Left (←)')),
                            DropdownMenuItem(
                                value: 'ltr', child: Text('Left → Right (→)')),
                          ],
                          onChanged: widget.isProcessing
                              ? null
                              : (v) {
                                  style.tickerDirection = v ?? 'auto';
                                  widget.onChanged();
                                },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: const {'bottom', 'top', 'custom'}
                                  .contains(style.tickerPosition)
                              ? style.tickerPosition
                              : 'bottom',
                          isDense: true,
                          dropdownColor: const Color(0xFF0F172A),
                          style: const TextStyle(
                              fontSize: 10.5, color: Colors.white),
                          decoration: const InputDecoration(
                            labelText: 'Strip Edge',
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(
                                value: 'bottom', child: Text('Bottom')),
                            DropdownMenuItem(value: 'top', child: Text('Top')),
                            DropdownMenuItem(
                                value: 'custom', child: Text('Custom Drag')),
                          ],
                          onChanged: widget.isProcessing
                              ? null
                              : (v) {
                                  style.tickerPosition = v ?? 'bottom';
                                  widget.onChanged();
                                },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  _sliderRow(
                    label: 'Ticker Scroll Speed',
                    valueText: '${style.tickerSpeed.round()} px/s',
                    value: style.tickerSpeed,
                    min: 40,
                    max: 420,
                    defaultValue: 165,
                    activeColor: const Color(0xFFFACC15),
                    onChangedVal: (v) {
                      style.tickerSpeed = v;
                      widget.onChanged();
                    },
                  ),
                  _sliderRow(
                    label: 'Strip Height',
                    valueText: '${style.tickerHeight.round()} px',
                    value: style.tickerHeight,
                    min: 42,
                    max: 160,
                    defaultValue: 74,
                    activeColor: const Color(0xFFFACC15),
                    onChangedVal: (v) {
                      style.tickerHeight = v;
                      widget.onChanged();
                    },
                  ),
                ] else ...[
                  _sliderRow(
                    label: 'Animation Speed',
                    valueText: '${style.animSpeed.toStringAsFixed(2)}x',
                    value: style.animSpeed,
                    min: 0.4,
                    max: 2.5,
                    defaultValue: 1.0,
                    activeColor: const Color(0xFFA855F7),
                    onChangedVal: (v) {
                      style.animSpeed = v;
                      widget.onChanged();
                    },
                  ),
                ],
              ],
            ],
          ),
        ),

        // 1. PREMIERE PRO "TEXT" SECTION (Font, Weight, Style Toggles, Size, Alignment, RTL, Spacing)
        _collapsibleCard(
          cardKey: 'text_typography',
          title: 'Text',
          icon: Icons.text_fields_rounded,
          accent: const Color(0xFF06B6D4),
          isActive: true,
          onResetCard: () {
            layer.size = 48;
            layer.align = 'center';
            layer.textCase = 'normal';
            layer.letterSpacing = 0.0;
            layer.lineSpacing = 1.2;
            layer.isBold = true;
            style.isItalic = false;
            style.isUnderline = false;
            style.isRtl = false;
            style.verticalAlign = 'middle';
            widget.onChanged();
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Text Content Input
              TextField(
                controller: widget.textController,
                maxLines: 2,
                textDirection:
                    style.isRtl ? TextDirection.rtl : TextDirection.ltr,
                style: const TextStyle(fontSize: 12, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Text Content',
                  isDense: true,
                ),
                onChanged: (v) {
                  layer.content = v;
                  layer.name = v.trim().isEmpty ? 'Text' : v.trim();
                  widget.onChanged();
                },
              ),
              const SizedBox(height: 8),

              // 100+ Searchable Font Picker Button + Custom TTF Picker
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: widget.isProcessing
                          ? null
                          : () async {
                              if (widget.onPickLayerFont != null) {
                                widget.onPickLayerFont!(layer);
                              } else {
                                final picked = await showStudioFontPickerDialog(
                                  context,
                                  currentFontName: currentFontLabel,
                                  currentFontPath: layer.fontPath,
                                  initialCategory: style.isRtl ? 'urdu' : 'all',
                                );
                                if (picked != null &&
                                    picked.localPath != null) {
                                  layer.fontPath = picked.localPath!;
                                  await StudioFontManager.loadFontFamily(
                                      picked.localPath);
                                  widget.onChanged();
                                }
                              }
                            },
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        height: 32,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: StudioTheme.current.bgInput,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: StudioTheme.current.border),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.font_download_rounded,
                                size: 13.5,
                                color: StudioTheme.current.accentSoft),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                currentFontLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontFamily: currentLayerFontFam,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const Icon(Icons.arrow_drop_down_rounded,
                                size: 16, color: Colors.white60),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (widget.onPickLayerCustomFont != null) ...[
                    const SizedBox(width: 6),
                    Tooltip(
                      message:
                          'Load Custom .TTF / .OTF Font (e.g. Jameel Noori)',
                      child: OutlinedButton(
                        onPressed: widget.isProcessing
                            ? null
                            : () => widget.onPickLayerCustomFont!(layer),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('TTF', style: TextStyle(fontSize: 10)),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),

              // Style Toggle Strip: Bold (T) | Italic (I) | ALL CAPS (TT) | Title (Tt) | lower (tt) | Underline (U)
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  _styleToggleBtn(
                    tooltip: 'Faux Bold',
                    active: layer.isBold,
                    text: 'B',
                    textStyle: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w900),
                    onTap: () {
                      layer.isBold = !layer.isBold;
                      widget.onChanged();
                    },
                  ),
                  _styleToggleBtn(
                    tooltip: 'Faux Italic',
                    active: style.isItalic,
                    text: 'I',
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      fontWeight: FontWeight.w700,
                    ),
                    onTap: () {
                      style.isItalic = !style.isItalic;
                      widget.onChanged();
                    },
                  ),
                  _styleToggleBtn(
                    tooltip: 'All Caps (CAPS LOCK)',
                    active: layer.textCase == 'upper',
                    text: 'TT',
                    textStyle: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.bold),
                    onTap: () {
                      layer.textCase =
                          layer.textCase == 'upper' ? 'normal' : 'upper';
                      widget.onChanged();
                    },
                  ),
                  _styleToggleBtn(
                    tooltip: 'Title Case (Small Caps Style)',
                    active: layer.textCase == 'title',
                    text: 'Tt',
                    textStyle: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w600),
                    onTap: () {
                      layer.textCase =
                          layer.textCase == 'title' ? 'normal' : 'title';
                      widget.onChanged();
                    },
                  ),
                  _styleToggleBtn(
                    tooltip: 'Lowercase',
                    active: layer.textCase == 'lower',
                    text: 'tt',
                    textStyle: const TextStyle(fontSize: 11),
                    onTap: () {
                      layer.textCase =
                          layer.textCase == 'lower' ? 'normal' : 'lower';
                      widget.onChanged();
                    },
                  ),
                  _styleToggleBtn(
                    tooltip: 'Underline',
                    active: style.isUnderline,
                    text: 'U',
                    textStyle: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      decoration: TextDecoration.underline,
                    ),
                    onTap: () {
                      style.isUnderline = !style.isUnderline;
                      widget.onChanged();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Font Size Slider (type up to 500 px!)
              _sliderRow(
                label: 'Font Size',
                valueText: '${layer.size} px',
                value: layer.size.toDouble(),
                defaultValue: 48.0,
                min: 12,
                max: 220,
                editMin: 8,
                editMax: 500,
                onChangedVal: (v) {
                  layer.size = v.round();
                  widget.onChanged();
                },
              ),
              const SizedBox(height: 4),

              // Text Alignment (Left / Center / Right) + Vertical Align + RTL/LTR Paragraph Direction
              Row(
                children: [
                  _styleToggleBtn(
                    tooltip: 'Align Text Left',
                    active: layer.align == 'left',
                    icon: Icons.format_align_left_rounded,
                    onTap: () {
                      layer.align = 'left';
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(width: 4),
                  _styleToggleBtn(
                    tooltip: 'Align Text Center',
                    active: layer.align == 'center',
                    icon: Icons.format_align_center_rounded,
                    onTap: () {
                      layer.align = 'center';
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(width: 4),
                  _styleToggleBtn(
                    tooltip: 'Align Text Right',
                    active: layer.align == 'right',
                    icon: Icons.format_align_right_rounded,
                    onTap: () {
                      layer.align = 'right';
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(width: 8),
                  _styleToggleBtn(
                    tooltip: 'Left-to-Right (English)',
                    active: !style.isRtl,
                    text: 'LTR',
                    textStyle: const TextStyle(
                        fontSize: 9.5, fontWeight: FontWeight.bold),
                    onTap: () {
                      style.isRtl = false;
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(width: 4),
                  _styleToggleBtn(
                    tooltip: 'Right-to-Left (Urdu / Arabic)',
                    active: style.isRtl,
                    activeColor: const Color(0xFFFACC15),
                    text: 'RTL',
                    textStyle: const TextStyle(
                        fontSize: 9.5, fontWeight: FontWeight.bold),
                    onTap: () {
                      style.isRtl = true;
                      widget.onChanged();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Tracking (Letter Spacing) & Leading (Line Spacing)
              _sliderRow(
                label: 'Letter Spacing (Tracking)',
                valueText: layer.letterSpacing.toStringAsFixed(1),
                value: layer.letterSpacing,
                defaultValue: 0.0,
                min: -2.0,
                max: 20.0,
                divisions: 44,
                activeColor: const Color(0xFF06B6D4),
                onChangedVal: (v) {
                  layer.letterSpacing = v;
                  widget.onChanged();
                },
              ),
              _sliderRow(
                label: 'Line Spacing (Leading)',
                valueText: '${layer.lineSpacing.toStringAsFixed(2)}x',
                value: layer.lineSpacing,
                defaultValue: 1.2,
                min: 0.8,
                max: 2.5,
                divisions: 34,
                activeColor: const Color(0xFFA855F7),
                onChangedVal: (v) {
                  layer.lineSpacing = v;
                  widget.onChanged();
                },
              ),
            ],
          ),
        ),

        // 2. PREMIERE PRO "APPEARANCE" SECTION (Fill, Stroke, Background + Padding, Drop Shadow)
        _collapsibleCard(
          cardKey: 'text_appearance',
          title: 'Appearance',
          icon: Icons.palette_rounded,
          accent: const Color(0xFFA855F7),
          isActive: style.hasStroke ||
              (style.hasBackground && layer.bgOpacity > 0.02) ||
              style.hasShadow,
          onResetCard: () {
            style.hasFill = true;
            layer.color = '#FFFFFF';
            style.hasStroke = false;
            style.strokeColor = '#000000';
            style.strokeWidth = 3.0;
            style.hasBackground = true;
            style.bgColor = '#000000';
            layer.bgOpacity = 0.55;
            style.bgPaddingH = 12.0;
            style.bgPaddingV = 6.0;
            style.bgCornerRadius = 6.0;
            style.hasShadow = false;
            style.shadowColor = '#000000';
            style.shadowBlur = 6.0;
            style.shadowOffsetX = 3.0;
            style.shadowOffsetY = 3.0;
            style.shadowOpacity = 0.75;
            widget.onChanged();
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // FILL
              Row(
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Checkbox(
                      value: style.hasFill,
                      activeColor: const Color(0xFF06B6D4),
                      onChanged: widget.isProcessing
                          ? null
                          : (v) {
                              style.hasFill = v ?? true;
                              widget.onChanged();
                            },
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: StudioColorSwatchButton(
                      label: 'Fill Color',
                      color: ColorUtils.parseColor(layer.color),
                      enabled: !widget.isProcessing && style.hasFill,
                      onColorPicked: (c) {
                        layer.color = ColorUtils.toHex(c);
                        widget.onChanged();
                      },
                    ),
                  ),
                ],
              ),
              const Divider(height: 14, color: Colors.white12),

              // STROKE
              Row(
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Checkbox(
                      value: style.hasStroke,
                      activeColor: const Color(0xFF06B6D4),
                      onChanged: widget.isProcessing
                          ? null
                          : (v) {
                              style.hasStroke = v ?? false;
                              widget.onChanged();
                            },
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: StudioColorSwatchButton(
                      label: 'Stroke Color',
                      color: ColorUtils.parseColor(style.strokeColor,
                          fallback: Colors.black),
                      enabled: !widget.isProcessing && style.hasStroke,
                      onColorPicked: (c) {
                        style.strokeColor = ColorUtils.toHex(c);
                        widget.onChanged();
                      },
                    ),
                  ),
                ],
              ),
              if (style.hasStroke) ...[
                const SizedBox(height: 6),
                _sliderRow(
                  label: 'Stroke Width',
                  valueText: '${style.strokeWidth.toStringAsFixed(1)} px',
                  value: style.strokeWidth,
                  defaultValue: 3.0,
                  min: 0.5,
                  max: 20.0,
                  divisions: 39,
                  activeColor: const Color(0xFFA855F7),
                  onChangedVal: (v) {
                    style.strokeWidth = v;
                    widget.onChanged();
                  },
                ),
              ],
              const Divider(height: 14, color: Colors.white12),

              // BACKGROUND BOX + PADDING + CORNER RADIUS
              Row(
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Checkbox(
                      value: style.hasBackground,
                      activeColor: const Color(0xFF06B6D4),
                      onChanged: widget.isProcessing
                          ? null
                          : (v) {
                              final enable = v ?? false;
                              style.hasBackground = enable;
                              if (enable && layer.bgOpacity <= 0.02) {
                                layer.bgOpacity = 0.65;
                              }
                              widget.onChanged();
                            },
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: StudioColorSwatchButton(
                      label: 'Background Box',
                      color: ColorUtils.parseColor(style.bgColor,
                          fallback: Colors.black),
                      enabled: !widget.isProcessing && style.hasBackground,
                      onColorPicked: (c) {
                        style.bgColor = ColorUtils.toHex(c);
                        widget.onChanged();
                      },
                    ),
                  ),
                ],
              ),
              if (style.hasBackground) ...[
                const SizedBox(height: 6),
                _sliderRow(
                  label: 'Background Opacity',
                  valueText: '${(layer.bgOpacity * 100).round()}%',
                  value: layer.bgOpacity,
                  defaultValue: 0.55,
                  min: 0.0,
                  max: 1.0,
                  divisions: 20,
                  activeColor: const Color(0xFF06B6D4),
                  onChangedVal: (v) {
                    layer.bgOpacity = v;
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Padding Left / Right',
                  valueText: '${style.bgPaddingH.round()} px',
                  value: style.bgPaddingH,
                  defaultValue: 12.0,
                  min: 0.0,
                  max: 60.0,
                  divisions: 60,
                  activeColor: const Color(0xFF06B6D4),
                  onChangedVal: (v) {
                    style.bgPaddingH = v;
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Padding Top / Bottom',
                  valueText: '${style.bgPaddingV.round()} px',
                  value: style.bgPaddingV,
                  defaultValue: 6.0,
                  min: 0.0,
                  max: 40.0,
                  divisions: 40,
                  activeColor: const Color(0xFF06B6D4),
                  onChangedVal: (v) {
                    style.bgPaddingV = v;
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Corner Radius',
                  valueText: '${style.bgCornerRadius.round()} px',
                  value: style.bgCornerRadius,
                  defaultValue: 6.0,
                  min: 0.0,
                  max: 36.0,
                  divisions: 36,
                  activeColor: const Color(0xFFA855F7),
                  onChangedVal: (v) {
                    style.bgCornerRadius = v;
                    widget.onChanged();
                  },
                ),
              ],
              const Divider(height: 14, color: Colors.white12),

              // DROP SHADOW
              Row(
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Checkbox(
                      value: style.hasShadow,
                      activeColor: const Color(0xFF06B6D4),
                      onChanged: widget.isProcessing
                          ? null
                          : (v) {
                              style.hasShadow = v ?? false;
                              widget.onChanged();
                            },
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: StudioColorSwatchButton(
                      label: 'Drop Shadow',
                      color: ColorUtils.parseColor(style.shadowColor,
                          fallback: Colors.black),
                      enabled: !widget.isProcessing && style.hasShadow,
                      onColorPicked: (c) {
                        style.shadowColor = ColorUtils.toHex(c);
                        widget.onChanged();
                      },
                    ),
                  ),
                ],
              ),
              if (style.hasShadow) ...[
                const SizedBox(height: 6),
                _sliderRow(
                  label: 'Shadow Opacity',
                  valueText: '${(style.shadowOpacity * 100).round()}%',
                  value: style.shadowOpacity,
                  defaultValue: 0.75,
                  min: 0.1,
                  max: 1.0,
                  divisions: 18,
                  onChangedVal: (v) {
                    style.shadowOpacity = v;
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Shadow Blur',
                  valueText: '${style.shadowBlur.toStringAsFixed(1)} px',
                  value: style.shadowBlur,
                  defaultValue: 6.0,
                  min: 0.0,
                  max: 30.0,
                  divisions: 30,
                  activeColor: const Color(0xFFA855F7),
                  onChangedVal: (v) {
                    style.shadowBlur = v;
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Shadow Distance X',
                  valueText: '${style.shadowOffsetX.round()} px',
                  value: style.shadowOffsetX,
                  defaultValue: 3.0,
                  min: -30.0,
                  max: 30.0,
                  divisions: 60,
                  onChangedVal: (v) {
                    style.shadowOffsetX = v;
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Shadow Distance Y',
                  valueText: '${style.shadowOffsetY.round()} px',
                  value: style.shadowOffsetY,
                  defaultValue: 3.0,
                  min: -30.0,
                  max: 30.0,
                  divisions: 60,
                  onChangedVal: (v) {
                    style.shadowOffsetY = v;
                    widget.onChanged();
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Overlay Layer Inspector (Text, Shape, Image, Video V2+, Audio)
  Widget _buildLayerInspector(
    BuildContext context,
    TimelineLayer layer,
    LayerStyle style,
  ) {
    final maxDur = widget.totalSec.clamp(10.0, 9999.0);
    final isShape = layer.type == 'shape';
    final isText = layer.type == 'text';
    final isAudio = layer.type == 'audio';
    final isNest = layer.type == 'nest';
    final fx = EffectsStore.of(layer.id);
    final hasKfNow = _hasKeyframeAtCurrent(fx);

    void layerKfToggle() => _toggleOrAddKeyframe(
          fx: fx,
          scale: style.scale,
          rotation: style.rotation,
          xPos: layer.xPos,
          yPos: layer.yPos,
          opacity: style.opacity,
        );

    void layerKfForceAdd() => _toggleOrAddKeyframe(
          fx: fx,
          scale: style.scale,
          rotation: style.rotation,
          xPos: layer.xPos,
          yPos: layer.yPos,
          opacity: style.opacity,
          allowRemoveIfExists: false,
        );

    void layerSyncKf() => _syncKeyframeIfActive(
          fx: fx,
          scale: style.scale,
          rotation: style.rotation,
          xPos: layer.xPos,
          yPos: layer.yPos,
          opacity: style.opacity,
        );

    void applyLayerTransform({
      double? newX,
      double? newY,
      double? newScale,
      double? newRotation,
      double? newOpacity,
      bool isReset = false,
    }) {
      final oldX = layer.xPos;
      final oldY = layer.yPos;
      final oldScale = style.scale;
      final oldRot = style.rotation;
      final oldOp = style.opacity;

      if (newX != null) {
        layer.xPos = newX;
        layer.position = 'custom';
      }
      if (newY != null) {
        layer.yPos = newY;
        layer.position = 'custom';
      }
      if (newScale != null) style.scale = newScale;
      if (newRotation != null) style.rotation = newRotation;
      if (newOpacity != null) style.opacity = newOpacity;
      if (isReset) {
        layer.position = 'center';
        style.anchorX = 0.0;
        style.anchorY = 0.0;
      }

      if (fx.keyframes.isNotEmpty) {
        final t = double.parse(widget.currentSec.toStringAsFixed(2));
        final idx =
            fx.keyframes.indexWhere((k) => (k.timeSec - t).abs() < 0.08);
        if (idx != -1 && !isReset) {
          fx.keyframes[idx] = fx.keyframes[idx].copyWith(
            scale: style.scale,
            rotation: style.rotation,
            xPos: layer.xPos,
            yPos: layer.yPos,
            opacity: style.opacity,
            blur: fx.blurStrength,
            maskSize: fx.maskSize,
            maskX: fx.maskX,
            maskY: fx.maskY,
            maskRadius: fx.maskRadius,
          );
        } else {
          // Propagate transform delta cleanly across all animation keyframes (e.g. Pop/Pulse/Slide stickers!)
          final dx = (newX != null) ? (newX - oldX) : 0.0;
          final dy = (newY != null) ? (newY - oldY) : 0.0;
          final safeOldScale = oldScale.abs() > 0.01 ? oldScale : 1.0;
          final scaleMult =
              (newScale != null) ? (newScale / safeOldScale) : 1.0;
          final dRot = (newRotation != null) ? (newRotation - oldRot) : 0.0;

          for (int i = 0; i < fx.keyframes.length; i++) {
            final k = fx.keyframes[i];
            double nextOp = k.opacity;
            if (newOpacity != null) {
              if (isReset) {
                final isEdgeFade = fx.keyframes.length >= 3 &&
                    (i == 0 || i == fx.keyframes.length - 1) &&
                    k.opacity <= 0.02;
                nextOp = isEdgeFade ? 0.0 : 1.0;
              } else if (oldOp > 0.01) {
                nextOp = (k.opacity * (newOpacity / oldOp))
                    .clamp(0.0, 1.0)
                    .toDouble();
              } else {
                final isEdgeFade = fx.keyframes.length >= 3 &&
                    (i == 0 || i == fx.keyframes.length - 1);
                nextOp = isEdgeFade ? 0.0 : newOpacity.clamp(0.0, 1.0).toDouble();
              }
            }
            fx.keyframes[i] = k.copyWith(
              scale: isReset
                  ? (k.scale / safeOldScale).clamp(0.05, 10.0).toDouble()
                  : (k.scale * scaleMult).clamp(0.05, 10.0).toDouble(),
              rotation: isReset ? (k.rotation - oldRot) : (k.rotation + dRot),
              xPos: isReset ? (k.xPos + (0.5 - oldX)) : (k.xPos + dx),
              yPos: isReset ? (k.yPos + (0.5 - oldY)) : (k.yPos + dy),
              opacity: nextOp,
              blur: k.blur,
              maskSize: k.maskSize,
              maskX: k.maskX,
              maskY: k.maskY,
              maskRadius: k.maskRadius,
            );
          }
        }
      }
      widget.onChanged();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // PREMIERE-STYLE LAYER HEADER STRIP (Visibility Eye + Type Icon + Layer Name)
        Container(
          margin: const EdgeInsets.only(bottom: 7),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withAlpha(18)),
          ),
          child: Row(
            children: [
              Tooltip(
                message: layer.isVisible ? 'Hide Layer' : 'Show Layer',
                child: InkWell(
                  onTap: widget.isProcessing
                      ? null
                      : () {
                          layer.isVisible = !layer.isVisible;
                          widget.onChanged();
                        },
                  child: Icon(
                    layer.isVisible
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                    size: 15,
                    color: layer.isVisible
                        ? const Color(0xFF06B6D4)
                        : Colors.white30,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                isNest
                    ? Icons.folder_copy_rounded
                    : isText
                        ? Icons.title_rounded
                        : isShape
                            ? Icons.category_rounded
                            : isAudio
                                ? Icons.audiotrack_rounded
                                : Icons.image_rounded,
                size: 14,
                color: isNest
                    ? const Color(0xFF10B981)
                    : isText
                        ? const Color(0xFFA855F7)
                        : isShape
                            ? Colors.amberAccent
                            : isAudio
                                ? Colors.greenAccent
                                : const Color(0xFF06B6D4),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  layer.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
              Tooltip(
                message: 'Delete Layer (Backspace)',
                child: InkWell(
                  onTap: widget.isProcessing ? null : widget.onDeleteLayer,
                  child: const Icon(Icons.delete_outline_rounded,
                      size: 15, color: Colors.redAccent),
                ),
              ),
            ],
          ),
        ),

        if (layer.type == 'adjustment')
          _buildAdjustmentLayerControls(layer),

        if ((isShape || isText || layer.type == 'image') &&
            (widget.onUseLayerAsClippingMask != null ||
                widget.onReleaseClippingMask != null))
          () {
            final clippedTargetId =
                EffectsStore.findTargetIdUsingMaskLayer(layer.id);
            final isMaskActive = clippedTargetId != null;
            return Container(
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: isMaskActive
                    ? const Color(0xFFEC4899).withAlpha(28)
                    : const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isMaskActive
                      ? const Color(0xFFEC4899).withAlpha(150)
                      : Colors.white.withAlpha(20),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.filter_center_focus_rounded,
                    size: 14.5,
                    color: isMaskActive
                        ? const Color(0xFFF472B6)
                        : const Color(0xFF22D3EE),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      isMaskActive
                          ? '↳ Active Clipping Mask (Video Inside)'
                          : 'Photoshop Clipping Mask',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        color: isMaskActive
                            ? const Color(0xFFFBCFE8)
                            : Colors.white70,
                      ),
                    ),
                  ),
                  if (isMaskActive)
                    TextButton(
                      onPressed: widget.isProcessing
                          ? null
                          : () => widget.onReleaseClippingMask?.call(layer.id),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                      ),
                      child: const Text('Release',
                          style: TextStyle(
                              fontSize: 10.5, fontWeight: FontWeight.bold)),
                    )
                  else
                    ElevatedButton(
                      onPressed: widget.isProcessing
                          ? null
                          : () => widget.onUseLayerAsClippingMask?.call(layer),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEC4899),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                      ),
                      child: const Text('Clip Video Inside',
                          style: TextStyle(
                              fontSize: 10.5, fontWeight: FontWeight.bold)),
                    ),
                ],
              ),
            );
          }(),

        if (!isAudio && !isNest)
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

        if (!isAudio && !isNest && _layerSubTab == 1)
          _buildEffectsTabContent(
            itemId: layer.id,
            scale: style.scale,
            rotation: style.rotation,
            xPos: layer.xPos,
            yPos: layer.yPos,
            opacity: style.opacity,
          )
        else ...[
          if (isNest)
            _collapsibleCard(
              cardKey: 'layer_style',
              title: 'Nested Sequence (${layer.nestedChildren.length} Layers)',
              icon: Icons.folder_copy_rounded,
              accent: const Color(0xFF10B981),
              isActive: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    key: ValueKey('nest_name_${layer.id}'),
                    initialValue: layer.name,
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Nest Name',
                      isDense: true,
                    ),
                    onChanged: (v) {
                      layer.name =
                          v.trim().isEmpty ? 'Nested Sequence' : v.trim();
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Layers inside this Nest (drag Nest on timeline to move all together):',
                    style: TextStyle(fontSize: 9.5, color: Colors.white60),
                  ),
                  const SizedBox(height: 6),
                  if (layer.nestedChildren.isEmpty)
                    const Text(
                      'Empty Nest',
                      style: TextStyle(fontSize: 10.5, color: Colors.white38),
                    )
                  else
                    for (final child in layer.nestedChildren)
                      Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A1020),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: child.isVisible
                                ? const Color(0xFF10B981).withAlpha(65)
                                : Colors.white12,
                          ),
                        ),
                        child: Row(
                          children: [
                            InkWell(
                              onTap: widget.isProcessing
                                  ? null
                                  : () {
                                      child.isVisible = !child.isVisible;
                                      widget.onChanged();
                                    },
                              child: Icon(
                                child.isVisible
                                    ? Icons.visibility_rounded
                                    : Icons.visibility_off_rounded,
                                size: 13.5,
                                color: child.isVisible
                                    ? const Color(0xFF10B981)
                                    : Colors.white30,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              child.type == 'text'
                                  ? Icons.title_rounded
                                  : child.type == 'shape'
                                      ? Icons.category_rounded
                                      : child.type == 'audio'
                                          ? Icons.audiotrack_rounded
                                          : Icons.image_rounded,
                              size: 12.5,
                              color: Colors.white70,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    child.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: child.isVisible
                                          ? Colors.white
                                          : Colors.white38,
                                    ),
                                  ),
                                  Text(
                                    '${child.type.toUpperCase()} • ${child.startSec.toStringAsFixed(1)}s – ${child.endSec.toStringAsFixed(1)}s',
                                    style: const TextStyle(
                                      fontSize: 8.5,
                                      fontFamily: 'Consolas',
                                      color: Colors.white54,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (widget.onExtractFromNest != null)
                              Tooltip(
                                message: 'Extract this layer back to Timeline',
                                child: InkWell(
                                  onTap: widget.isProcessing
                                      ? null
                                      : () => widget.onExtractFromNest!(
                                          layer, child.id),
                                  borderRadius: BorderRadius.circular(4),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 5, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF06B6D4)
                                          .withAlpha(28),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: const Color(0xFF06B6D4)
                                            .withAlpha(110),
                                      ),
                                    ),
                                    child: const Text(
                                      'Out',
                                      style: TextStyle(
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF06B6D4),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  if (widget.onUnnestLayer != null) ...[
                    const SizedBox(height: 8),
                    ElevatedButton.icon(
                      onPressed: widget.isProcessing
                          ? null
                          : () => widget.onUnnestLayer!(layer),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.black,
                      ),
                      icon: const Icon(Icons.unfold_more_rounded, size: 15),
                      label: const Text(
                        'Un-Nest All (Expand Back to Timeline)',
                        style: TextStyle(
                            fontSize: 10.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ],
              ),
            ),

          if (isText) _buildPremiereTextCards(layer, style),

          if (isShape && style.isAudioSpectrum)
            _collapsibleCard(
              cardKey: 'spectrum_editor',
              title: 'Audio Spectrum Visualizer',
              icon: Icons.graphic_eq_rounded,
              accent: const Color(0xFF06B6D4),
              isActive: true,
              onResetCard: () {
                final base =
                    AudioSpectrumLibrary.byId(style.spectrumPresetId) ??
                        AudioSpectrumLibrary.allPresets.first;
                style.spectrumColor1 = base.color1;
                style.spectrumColor2 = base.color2;
                style.spectrumBarCount = base.defaultBarCount;
                style.spectrumSensitivity = base.defaultSensitivity;
                style.spectrumThickness = base.defaultThickness;
                style.spectrumGlow = base.defaultGlow;
                style.spectrumMirror = base.defaultMirror;
                layer.size = base.defaultSize;
                widget.onChanged();
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    value: AudioSpectrumLibrary.allPresets
                            .any((p) => p.id == style.spectrumPresetId)
                        ? style.spectrumPresetId
                        : AudioSpectrumLibrary.allPresets.first.id,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Spectrum Design (20 Styles)',
                      isDense: true,
                    ),
                    items: [
                      for (final sp in AudioSpectrumLibrary.allPresets)
                        DropdownMenuItem(
                          value: sp.id,
                          child: Text(
                            sp.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                    ],
                    onChanged: widget.isProcessing
                        ? null
                        : (v) {
                            if (v == null) return;
                            final pr = AudioSpectrumLibrary.byId(v);
                            style.spectrumPresetId = v;
                            if (pr != null) {
                              layer.name = 'Spectrum: ${pr.name}';
                              style.spectrumMirror = pr.defaultMirror;
                            }
                            widget.onChanged();
                          },
                  ),
                  const SizedBox(height: 8),
                  if (style.spectrumSourcePath.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF06B6D4).withAlpha(22),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                            color: const Color(0xFF06B6D4).withAlpha(85)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.audiotrack_rounded,
                              size: 13, color: Color(0xFF22D3EE)),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              'Linked: ${p.basename(style.spectrumSourcePath)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 10, color: Colors.white70),
                            ),
                          ),
                          InkWell(
                            onTap: widget.isProcessing
                                ? null
                                : () {
                                    style.spectrumSourcePath = '';
                                    widget.onChanged();
                                  },
                            child: const Tooltip(
                              message: 'Switch back to Auto Timeline Audio',
                              child: Icon(Icons.close_rounded,
                                  size: 14, color: Colors.white60),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: StudioColorSwatchButton(
                          label: 'Color 1',
                          color: ColorUtils.parseColor(style.spectrumColor1,
                              fallback: const Color(0xFF06B6D4)),
                          enabled: !widget.isProcessing,
                          onColorPicked: (c) {
                            style.spectrumColor1 = ColorUtils.toHex(c);
                            widget.onChanged();
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: StudioColorSwatchButton(
                          label: 'Color 2',
                          color: ColorUtils.parseColor(style.spectrumColor2,
                              fallback: const Color(0xFFA855F7)),
                          enabled: !widget.isProcessing,
                          onColorPicked: (c) {
                            style.spectrumColor2 = ColorUtils.toHex(c);
                            widget.onChanged();
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _sliderRow(
                    label: 'Bars / Density',
                    valueText: '${style.spectrumBarCount}',
                    value: style.spectrumBarCount.toDouble(),
                    defaultValue: 32.0,
                    min: 12,
                    max: 64,
                    divisions: 52,
                    activeColor: const Color(0xFF06B6D4),
                    onChangedVal: (v) {
                      style.spectrumBarCount = v.round().clamp(12, 64);
                      widget.onChanged();
                    },
                  ),
                  _sliderRow(
                    label: 'Audio Sensitivity (Bounce)',
                    valueText: '${(style.spectrumSensitivity * 100).round()}%',
                    value: style.spectrumSensitivity.clamp(0.4, 2.5),
                    defaultValue: 1.2,
                    min: 0.4,
                    max: 2.5,
                    divisions: 42,
                    activeColor: const Color(0xFF22C55E),
                    onChangedVal: (v) {
                      style.spectrumSensitivity = v;
                      widget.onChanged();
                    },
                  ),
                  _sliderRow(
                    label: 'Bar / Wave Thickness',
                    valueText: '${style.spectrumThickness.toStringAsFixed(2)}x',
                    value: style.spectrumThickness.clamp(0.3, 2.0),
                    defaultValue: 1.0,
                    min: 0.3,
                    max: 2.0,
                    divisions: 34,
                    activeColor: const Color(0xFFA855F7),
                    onChangedVal: (v) {
                      style.spectrumThickness = v;
                      widget.onChanged();
                    },
                  ),
                  _sliderRow(
                    label: 'Neon Glow',
                    valueText: '${(style.spectrumGlow * 100).round()}%',
                    value: style.spectrumGlow.clamp(0.0, 1.0),
                    defaultValue: 0.55,
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    activeColor: const Color(0xFFFACC15),
                    onChangedVal: (v) {
                      style.spectrumGlow = v;
                      widget.onChanged();
                    },
                  ),
                  _sliderRow(
                    label: 'Visualizer Size',
                    valueText: '${layer.size} px',
                    value: layer.size.toDouble().clamp(120.0, 1080.0),
                    defaultValue: 420.0,
                    min: 120,
                    max: 1080,
                    activeColor: const Color(0xFF06B6D4),
                    onChangedVal: (v) {
                      layer.size = v.round();
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(height: 4),
                  StudioCompactToggle(
                    label: 'Mirror / Center Symmetry',
                    value: style.spectrumMirror,
                    activeColor: const Color(0xFF06B6D4),
                    enabled: !widget.isProcessing,
                    boxed: true,
                    onChanged: (v) {
                      style.spectrumMirror = v;
                      widget.onChanged();
                    },
                  ),
                ],
              ),
            ),

          if (isShape && !style.isAudioSpectrum)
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
                      'line',
                      'fullscreen'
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
                      DropdownMenuItem(
                          value: 'fullscreen',
                          child: Text('Full Screen Overlay (100%)')),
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
                              'fullscreen': 'Full Screen Overlay',
                            };
                            layer.name = names[layer.content] ?? 'Shape';
                            if (layer.content == 'fullscreen') {
                              layer.size = 1080;
                              layer.xPos = 0.5;
                              layer.yPos = 0.5;
                              style.scale = 1.0;
                            }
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
                    label: 'Shape Size (1080 = Full Screen)',
                    valueText: '${layer.size} px',
                    value: layer.size.toDouble(),
                    defaultValue: 260.0,
                    min: 20,
                    max: 1920,
                    editMin: 10,
                    editMax: 4000,
                    activeColor: Colors.amberAccent,
                    onChangedVal: (v) {
                      layer.size = v.round();
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: widget.isProcessing
                              ? null
                              : () {
                                  layer.size = layer.content == 'circle'
                                      ? 2200
                                      : 1080;
                                  layer.xPos = 0.5;
                                  layer.yPos = 0.5;
                                  layer.position = 'center';
                                  style.scale = 1.0;
                                  widget.onChanged();
                                },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF06B6D4),
                            side: BorderSide(
                                color: const Color(0xFF06B6D4).withAlpha(130)),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 5),
                          ),
                          icon: const Icon(Icons.fit_screen_rounded, size: 13.5),
                          label: const Text(
                            'Fill Full Screen',
                            style: TextStyle(
                                fontSize: 10, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton(
                        onPressed: widget.isProcessing
                            ? null
                            : () {
                                layer.size = 260;
                                style.scale = 1.0;
                                widget.onChanged();
                              },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 5),
                        ),
                        child: const Text('Reset',
                            style: TextStyle(fontSize: 10)),
                      ),
                    ],
                  ),
                  const Divider(height: 14, color: Colors.white12),
                  StudioCompactToggle(
                    label: 'Enable Stroke / Border',
                    value: style.hasStroke,
                    activeColor: Colors.amberAccent,
                    enabled: !widget.isProcessing,
                    boxed: true,
                    onChanged: (v) {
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

          if (layer.type == 'image' && style.isEditableSticker)
            _collapsibleCard(
              cardKey: 'sticker_editor',
              title: 'Edit Sticker (Live)',
              icon: Icons.auto_awesome_rounded,
              accent: const Color(0xFFFACC15),
              isActive: true,
              onResetCard: () {
                final base = StudioStickerLibrary.byId(style.stickerPresetId);
                if (base != null) {
                  setState(() {
                    style.stickerPrimaryText = base.primaryText;
                    style.stickerSecondaryText = base.secondaryText;
                    style.stickerBgColor1 = base.bgColor1;
                    style.stickerBgColor2 = base.bgColor2;
                    style.stickerTextColor = base.textColor;
                    style.stickerAccentColor = base.accentColor;
                    style.stickerBorderColor = base.borderColor;
                    style.stickerShape = base.shape;
                    style.stickerIconKind = base.iconKind;
                    style.stickerIsRtl = base.isRtl;
                    layer.name = base.name;
                    layer.size = 230;
                    _stickerResetCounter++;
                  });
                  widget.onChanged();
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Separate Box 1: Big / Main Line
                  TextFormField(
                    key: ValueKey(
                        'stk_p_${layer.id}_${style.stickerPresetId}_$_stickerResetCounter'),
                    initialValue: style.stickerPrimaryText,
                    enabled: !widget.isProcessing,
                    textDirection: style.stickerIsRtl
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Line 1 — Main Text (Big)',
                      hintText: 'e.g. SALE, SUBSCRIBE, INSTAGRAM',
                      isDense: true,
                    ),
                    onChanged: (v) {
                      style.stickerPrimaryText = v;
                      final clean = v.trim();
                      if (clean.isNotEmpty) {
                        layer.name = clean;
                      }
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(height: 7),
                  // Separate Box 2: Small / Sub Text / @Handle
                  TextFormField(
                    key: ValueKey(
                        'stk_s_${layer.id}_${style.stickerPresetId}_$_stickerResetCounter'),
                    initialValue: style.stickerSecondaryText,
                    enabled: !widget.isProcessing,
                    textDirection: style.stickerIsRtl
                        ? TextDirection.rtl
                        : TextDirection.ltr,
                    style: const TextStyle(fontSize: 11, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Line 2 — Sub Text / @Handle (Small)',
                      hintText: 'e.g. @yourname, BIG SALE, 50% OFF',
                      isDense: true,
                    ),
                    onChanged: (v) {
                      style.stickerSecondaryText = v;
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(height: 9),
                  // Background Gradient Colors
                  Row(
                    children: [
                      Expanded(
                        child: StudioColorSwatchButton(
                          label: 'BG Color 1',
                          color: ColorUtils.parseColor(style.stickerBgColor1,
                              fallback: const Color(0xFFEF4444)),
                          enabled: !widget.isProcessing,
                          onColorPicked: (c) {
                            style.stickerBgColor1 = ColorUtils.toHex(c);
                            widget.onChanged();
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: StudioColorSwatchButton(
                          label: 'BG Color 2',
                          color: ColorUtils.parseColor(style.stickerBgColor2,
                              fallback: const Color(0xFFB91C1C)),
                          enabled: !widget.isProcessing,
                          onColorPicked: (c) {
                            style.stickerBgColor2 = ColorUtils.toHex(c);
                            widget.onChanged();
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  // Main Text & Line 2 / Accent Colors
                  Row(
                    children: [
                      Expanded(
                        child: StudioColorSwatchButton(
                          label: 'Text Color',
                          color: ColorUtils.parseColor(style.stickerTextColor,
                              fallback: Colors.white),
                          enabled: !widget.isProcessing,
                          onColorPicked: (c) {
                            style.stickerTextColor = ColorUtils.toHex(c);
                            widget.onChanged();
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: StudioColorSwatchButton(
                          label: 'Line 2 / Accent',
                          color: ColorUtils.parseColor(style.stickerAccentColor,
                              fallback: const Color(0xFFFACC15)),
                          enabled: !widget.isProcessing,
                          onColorPicked: (c) {
                            style.stickerAccentColor = ColorUtils.toHex(c);
                            widget.onChanged();
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  StudioColorSwatchButton(
                    label: 'Border / Outline Color',
                    color: ColorUtils.parseColor(style.stickerBorderColor,
                        fallback: Colors.white),
                    enabled: !widget.isProcessing,
                    onColorPicked: (c) {
                      style.stickerBorderColor = ColorUtils.toHex(c);
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(height: 8),
                  // Shape & Icon Switchers
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: const [
                            'pill',
                            'youtube_btn',
                            'starburst',
                            'ribbon',
                            'ticket',
                            'stamp',
                            'speech',
                            'social_badge',
                            'islamic_arch',
                            'medal',
                            'arrow_right',
                            'arrow_down',
                            'arrow_up',
                            'arrow_curved',
                            'circle_ring',
                            'focus_box',
                          ].contains(style.stickerShape)
                              ? style.stickerShape
                              : 'pill',
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Shape',
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'pill', child: Text('Pill Badge')),
                            DropdownMenuItem(value: 'youtube_btn', child: Text('YouTube Btn')),
                            DropdownMenuItem(value: 'social_badge', child: Text('Social Card')),
                            DropdownMenuItem(value: 'starburst', child: Text('Starburst')),
                            DropdownMenuItem(value: 'ribbon', child: Text('Ribbon')),
                            DropdownMenuItem(value: 'ticket', child: Text('Coupon Ticket')),
                            DropdownMenuItem(value: 'stamp', child: Text('Stamp')),
                            DropdownMenuItem(value: 'speech', child: Text('Speech Bubble')),
                            DropdownMenuItem(value: 'medal', child: Text('Round Medal')),
                            DropdownMenuItem(value: 'islamic_arch', child: Text('Islamic Arch')),
                            DropdownMenuItem(value: 'arrow_right', child: Text('Arrow Right')),
                            DropdownMenuItem(value: 'arrow_down', child: Text('Arrow Down')),
                            DropdownMenuItem(value: 'arrow_up', child: Text('Arrow Up')),
                            DropdownMenuItem(value: 'arrow_curved', child: Text('Arrow Curved')),
                            DropdownMenuItem(value: 'circle_ring', child: Text('Circle Ring')),
                            DropdownMenuItem(value: 'focus_box', child: Text('Focus Box')),
                          ],
                          onChanged: widget.isProcessing
                              ? null
                              : (v) {
                                  if (v == null) return;
                                  style.stickerShape = v;
                                  widget.onChanged();
                                },
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: const [
                            'none',
                            'play',
                            'bell',
                            'check',
                            'bag',
                            'bolt',
                            'truck',
                            'star',
                            'fire',
                            'crown',
                            'trophy',
                            'warning',
                            'bulb',
                            'heart',
                            'cursor',
                            'crescent',
                            'dot_live',
                            'phone',
                            'camera',
                            'music',
                            'plane',
                          ].contains(style.stickerIconKind)
                              ? style.stickerIconKind
                              : 'none',
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Icon',
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'none', child: Text('No Icon')),
                            DropdownMenuItem(value: 'play', child: Text('Play ▶')),
                            DropdownMenuItem(value: 'bell', child: Text('Bell 🔔')),
                            DropdownMenuItem(value: 'heart', child: Text('Heart ♥')),
                            DropdownMenuItem(value: 'check', child: Text('Verified ✓')),
                            DropdownMenuItem(value: 'bag', child: Text('Shop Bag')),
                            DropdownMenuItem(value: 'bolt', child: Text('Flash ⚡')),
                            DropdownMenuItem(value: 'fire', child: Text('Fire 🔥')),
                            DropdownMenuItem(value: 'star', child: Text('Star ★')),
                            DropdownMenuItem(value: 'crown', child: Text('Crown 👑')),
                            DropdownMenuItem(value: 'trophy', child: Text('Trophy 🏆')),
                            DropdownMenuItem(value: 'truck', child: Text('Delivery')),
                            DropdownMenuItem(value: 'camera', child: Text('Instagram')),
                            DropdownMenuItem(value: 'music', child: Text('TikTok')),
                            DropdownMenuItem(value: 'phone', child: Text('WhatsApp')),
                            DropdownMenuItem(value: 'plane', child: Text('Telegram')),
                            DropdownMenuItem(value: 'dot_live', child: Text('Live Dot')),
                            DropdownMenuItem(value: 'warning', child: Text('Warning')),
                            DropdownMenuItem(value: 'bulb', child: Text('Idea Tip')),
                            DropdownMenuItem(value: 'cursor', child: Text('Click')),
                            DropdownMenuItem(value: 'crescent', child: Text('Crescent ☪')),
                          ],
                          onChanged: widget.isProcessing
                              ? null
                              : (v) {
                                  if (v == null) return;
                                  style.stickerIconKind = v;
                                  widget.onChanged();
                                },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  StudioCompactToggle(
                    label: 'Urdu / Right-to-Left (RTL)',
                    value: style.stickerIsRtl,
                    activeColor: const Color(0xFFFACC15),
                    enabled: !widget.isProcessing,
                    boxed: true,
                    onChanged: (v) {
                      style.stickerIsRtl = v;
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(height: 6),
                  _sliderRow(
                    label: 'Sticker Size',
                    valueText: '${layer.size} px',
                    value: layer.size.toDouble().clamp(60.0, 900.0),
                    defaultValue: 230.0,
                    min: 60,
                    max: 900,
                    activeColor: const Color(0xFFFACC15),
                    onChangedVal: (v) {
                      layer.size = v.round();
                      widget.onChanged();
                    },
                  ),
                  const SizedBox(height: 4),
                  OutlinedButton.icon(
                    onPressed: widget.isProcessing
                        ? null
                        : () {
                            final base = StudioStickerLibrary.byId(
                                style.stickerPresetId);
                            if (base != null) {
                              setState(() {
                                style.stickerPrimaryText = base.primaryText;
                                style.stickerSecondaryText = base.secondaryText;
                                style.stickerBgColor1 = base.bgColor1;
                                style.stickerBgColor2 = base.bgColor2;
                                style.stickerTextColor = base.textColor;
                                style.stickerAccentColor = base.accentColor;
                                style.stickerBorderColor = base.borderColor;
                                style.stickerShape = base.shape;
                                style.stickerIconKind = base.iconKind;
                                style.stickerIsRtl = base.isRtl;
                                layer.name = base.name;
                                layer.size = 230;
                                _stickerResetCounter++;
                              });
                              widget.onChanged();
                            }
                          },
                    icon: const Icon(Icons.refresh_rounded, size: 13.5),
                    label: const Text(
                      'Reset Sticker to Original',
                      style: TextStyle(fontSize: 10.5),
                    ),
                  ),
                ],
              ),
            ),

          if (layer.type == 'image' && !style.isEditableSticker)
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

          // 3. PREMIERE PRO "ALIGN AND TRANSFORM" CARD (Quick Align + Off-Screen X/Y + Scale + Rotation + Opacity + Keyframes)
          if (!isAudio && !isNest)
            _collapsibleCard(
              cardKey: 'layer_transform',
              title: 'Align and Transform',
              icon: Icons.open_with_rounded,
              accent: const Color(0xFF06B6D4),
              isActive: (layer.xPos - 0.5).abs() > 0.01 ||
                  (layer.yPos - 0.5).abs() > 0.01 ||
                  (style.scale - 1.0).abs() > 0.01 ||
                  style.rotation.abs() > 0.5 ||
                  style.opacity < 0.99 ||
                  fx.keyframes.isNotEmpty,
              badgeText:
                  fx.keyframes.isNotEmpty ? '◆ ${fx.keyframes.length}' : null,
              onResetCard: () {
                applyLayerTransform(
                  newX: 0.5,
                  newY: 0.5,
                  newScale: 1.0,
                  newRotation: 0.0,
                  newOpacity: 1.0,
                  isReset: true,
                );
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Sleek Single-Row Frame Alignment Bar (Horizontal + Vertical Icons)
                  Row(
                    children: [
                      const SizedBox(
                        width: 54,
                        child: Text('Align',
                            style:
                                TextStyle(fontSize: 10, color: Colors.white60)),
                      ),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(2.5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF080D1A),
                            borderRadius: BorderRadius.circular(6),
                            border:
                                Border.all(color: Colors.white.withAlpha(18)),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _styleToggleBtn(
                                  tooltip: 'Align Left Edge',
                                  active: (layer.xPos - 0.12).abs() < 0.02,
                                  icon: Icons.align_horizontal_left_rounded,
                                  onTap: () =>
                                      applyLayerTransform(newX: 0.12),
                                ),
                              ),
                              const SizedBox(width: 2.5),
                              Expanded(
                                child: _styleToggleBtn(
                                  tooltip: 'Center Horizontally (X = 50%)',
                                  active: (layer.xPos - 0.5).abs() < 0.02,
                                  icon: Icons.align_horizontal_center_rounded,
                                  onTap: () =>
                                      applyLayerTransform(newX: 0.5),
                                ),
                              ),
                              const SizedBox(width: 2.5),
                              Expanded(
                                child: _styleToggleBtn(
                                  tooltip: 'Align Right Edge',
                                  active: (layer.xPos - 0.88).abs() < 0.02,
                                  icon: Icons.align_horizontal_right_rounded,
                                  onTap: () =>
                                      applyLayerTransform(newX: 0.88),
                                ),
                              ),
                              Container(
                                width: 1,
                                height: 16,
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                color: Colors.white.withAlpha(24),
                              ),
                              Expanded(
                                child: _styleToggleBtn(
                                  tooltip: 'Align Top Edge',
                                  active: (layer.yPos - 0.14).abs() < 0.02,
                                  icon: Icons.align_vertical_top_rounded,
                                  onTap: () =>
                                      applyLayerTransform(newY: 0.14),
                                ),
                              ),
                              const SizedBox(width: 2.5),
                              Expanded(
                                child: _styleToggleBtn(
                                  tooltip: 'Center Vertically (Y = 50%)',
                                  active: (layer.yPos - 0.5).abs() < 0.02,
                                  icon: Icons.align_vertical_center_rounded,
                                  onTap: () =>
                                      applyLayerTransform(newY: 0.5),
                                ),
                              ),
                              const SizedBox(width: 2.5),
                              Expanded(
                                child: _styleToggleBtn(
                                  tooltip: 'Align Bottom Edge',
                                  active: (layer.yPos - 0.86).abs() < 0.02,
                                  icon: Icons.align_vertical_bottom_rounded,
                                  onTap: () =>
                                      applyLayerTransform(newY: 0.86),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Sleek Single-Row Off-Screen Slide Presets (Left | Right | Top | Bottom)
                  Row(
                    children: [
                      const SizedBox(
                        width: 54,
                        child: Text('Slide Out',
                            style: TextStyle(
                                fontSize: 9.5, color: Colors.white54)),
                      ),
                      Expanded(
                        child: Row(
                          children: [
                            Expanded(
                              child: _styleToggleBtn(
                                tooltip: 'Move Outside Left (-35%)',
                                active: layer.xPos < 0.0,
                                text: '← L',
                                textStyle: const TextStyle(fontSize: 9.5),
                                onTap: () =>
                                    applyLayerTransform(newX: -0.35),
                              ),
                            ),
                            const SizedBox(width: 3),
                            Expanded(
                              child: _styleToggleBtn(
                                tooltip: 'Move Outside Right (135%)',
                                active: layer.xPos > 1.0,
                                text: 'R →',
                                textStyle: const TextStyle(fontSize: 9.5),
                                onTap: () =>
                                    applyLayerTransform(newX: 1.35),
                              ),
                            ),
                            const SizedBox(width: 3),
                            Expanded(
                              child: _styleToggleBtn(
                                tooltip: 'Move Outside Top (-35%)',
                                active: layer.yPos < 0.0,
                                text: '↑ T',
                                textStyle: const TextStyle(fontSize: 9.5),
                                onTap: () =>
                                    applyLayerTransform(newY: -0.35),
                              ),
                            ),
                            const SizedBox(width: 3),
                            Expanded(
                              child: _styleToggleBtn(
                                tooltip: 'Move Outside Bottom (135%)',
                                active: layer.yPos > 1.0,
                                text: '↓ B',
                                textStyle: const TextStyle(fontSize: 9.5),
                                onTap: () =>
                                    applyLayerTransform(newY: 1.35),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Position X (-50% to +150% slider, type up to -200%..300%!)
                  _sliderRow(
                    label: 'Position X (Off-Screen OK)',
                    valueText: '${(layer.xPos * 100).round()}%',
                    value: layer.xPos,
                    defaultValue: 0.5,
                    min: -0.5,
                    max: 1.5,
                    editMin: -2.0,
                    editMax: 3.0,
                    keyframeActive: hasKfNow,
                    onKeyframeTap: layerKfToggle,
                    onChangedVal: (v) => applyLayerTransform(newX: v),
                  ),
                  // Position Y (-50% to +150% slider, type up to -200%..300%!)
                  _sliderRow(
                    label: 'Position Y (Off-Screen OK)',
                    valueText: '${(layer.yPos * 100).round()}%',
                    value: layer.yPos,
                    defaultValue: 0.5,
                    min: -0.5,
                    max: 1.5,
                    editMin: -2.0,
                    editMax: 3.0,
                    keyframeActive: hasKfNow,
                    onKeyframeTap: layerKfToggle,
                    onChangedVal: (v) => applyLayerTransform(newY: v),
                  ),
                  // Scale (10% to 400% slider, type up to 5%..1000%)
                  _sliderRow(
                    label: 'Scale',
                    valueText: '${(style.scale * 100).round()}%',
                    value: style.scale,
                    defaultValue: 1.0,
                    min: 0.1,
                    max: 4.0,
                    editMin: 0.05,
                    editMax: 10.0,
                    keyframeActive: hasKfNow,
                    onKeyframeTap: layerKfToggle,
                    activeColor: const Color(0xFF22C55E),
                    onChangedVal: (v) => applyLayerTransform(newScale: v),
                  ),
                  // Rotation (-360° to +360°)
                  _sliderRow(
                    label: 'Rotation',
                    valueText: '${style.rotation.round()}°',
                    value: style.rotation,
                    defaultValue: 0.0,
                    min: -360.0,
                    max: 360.0,
                    keyframeActive: hasKfNow,
                    onKeyframeTap: layerKfToggle,
                    activeColor: const Color(0xFFA855F7),
                    onChangedVal: (v) => applyLayerTransform(newRotation: v),
                  ),
                  // Opacity (0% to 100%)
                  _sliderRow(
                    label: 'Opacity',
                    valueText: '${(style.opacity * 100).round()}%',
                    value: style.opacity,
                    defaultValue: 1.0,
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    keyframeActive: hasKfNow,
                    onKeyframeTap: layerKfToggle,
                    onChangedVal: (v) => applyLayerTransform(newOpacity: v),
                  ),

                  // Inline Keyframes Quick Bar right inside Align & Transform!
                  _buildKeyframeStrip(
                    fx: fx,
                    hasKfNow: hasKfNow,
                    onAddOrUpdate: layerKfForceAdd,
                  ),
                ],
              ),
            ),

          if (layer.type == 'video' || layer.type == 'image')
            _buildCropCard(fx),

          _collapsibleCard(
            cardKey: 'layer_timing',
            title: 'Layer Timing (${layer.type.toUpperCase()})',
            icon: isAudio
                ? Icons.audiotrack_rounded
                : Icons.schedule_rounded,
            accent: isAudio ? Colors.greenAccent : const Color(0xFF22D3EE),
            defaultOpen: isAudio,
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
                    label: 'Audio Volume',
                    valueText: '${(style.scale.clamp(0.0, 2.0) * 100).round()}%',
                    value: style.scale.clamp(0.0, 2.0).toDouble(),
                    defaultValue: 1.0,
                    min: 0.0,
                    max: 2.0,
                    divisions: 40,
                    activeColor: Colors.greenAccent,
                    onChangedVal: (v) {
                      style.scale = v;
                      widget.onChanged();
                    },
                  ),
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

    void clipKfToggle() => _toggleOrAddKeyframe(
          fx: fx,
          scale: clip.scale,
          rotation: clip.rotation,
          xPos: clip.xPos,
          yPos: clip.yPos,
          opacity: clip.opacity,
        );

    void clipKfForceAdd() => _toggleOrAddKeyframe(
          fx: fx,
          scale: clip.scale,
          rotation: clip.rotation,
          xPos: clip.xPos,
          yPos: clip.yPos,
          opacity: clip.opacity,
          allowRemoveIfExists: false,
        );

    void clipSyncKf() => _syncKeyframeIfActive(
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
                        clip.hasAudio
                            ? Icons.link_off_rounded
                            : Icons.link_rounded,
                        size: 13,
                      ),
                      label: Text(
                        clip.hasAudio ? 'Unlink A1' : 'Link A1',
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
            isActive: hasTransformChanges || fx.keyframes.isNotEmpty,
            badgeText:
                fx.keyframes.isNotEmpty ? '◆ ${fx.keyframes.length}' : null,
            onResetCard: () {
              clip.scale = 1.0;
              clip.rotation = 0.0;
              clip.xPos = 0.5;
              clip.yPos = 0.5;
              clip.opacity = 1.0;
              clipSyncKf();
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
                  onKeyframeTap: clipKfToggle,
                  onChangedVal: (v) {
                    clip.scale = v;
                    clipSyncKf();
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
                  onKeyframeTap: clipKfToggle,
                  activeColor: const Color(0xFFA855F7),
                  onChangedVal: (v) {
                    clip.rotation = v;
                    clipSyncKf();
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Position X (Off-Screen OK)',
                  valueText: '${(clip.xPos * 100).round()}%',
                  value: clip.xPos,
                  defaultValue: 0.5,
                  min: -0.5,
                  max: 1.5,
                  editMin: -2.0,
                  editMax: 3.0,
                  keyframeActive: hasKfNow,
                  onKeyframeTap: clipKfToggle,
                  onChangedVal: (v) {
                    clip.xPos = v;
                    clipSyncKf();
                    widget.onChanged();
                  },
                ),
                _sliderRow(
                  label: 'Position Y (Off-Screen OK)',
                  valueText: '${(clip.yPos * 100).round()}%',
                  value: clip.yPos,
                  defaultValue: 0.5,
                  min: -0.5,
                  max: 1.5,
                  editMin: -2.0,
                  editMax: 3.0,
                  keyframeActive: hasKfNow,
                  onKeyframeTap: clipKfToggle,
                  onChangedVal: (v) {
                    clip.yPos = v;
                    clipSyncKf();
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
                  onKeyframeTap: clipKfToggle,
                  onChangedVal: (v) {
                    clip.opacity = v;
                    clipSyncKf();
                    widget.onChanged();
                  },
                ),
                _buildKeyframeStrip(
                  fx: fx,
                  hasKfNow: hasKfNow,
                  onAddOrUpdate: clipKfForceAdd,
                ),
              ],
            ),
          ),

          _buildCropCard(fx),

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
                      'A1 audio is currently unlinked/detached (move or edit it independently on A1/A2, or click "Link A1" above to re-link).',
                      style: TextStyle(fontSize: 11, color: Colors.white54),
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      StudioCompactToggle(
                        label: 'Mute Clip Audio (A1)',
                        value: clip.isAudioMuted,
                        activeColor: Colors.redAccent,
                        enabled: !widget.isProcessing,
                        boxed: true,
                        onChanged: (v) {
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


/// Click-to-Type Inline Numeric Value Badge for Precision Property Entry (Premiere Pro style)
class _EditableValueBadge extends StatefulWidget {
  final double value;
  final String valueText;
  final double editMin;
  final double editMax;
  final double editScale;
  final Color activeColor;
  final bool isModified;
  final bool enabled;
  final void Function(double rawValue) onSubmitted;

  const _EditableValueBadge({
    required this.value,
    required this.valueText,
    required this.editMin,
    required this.editMax,
    required this.editScale,
    required this.activeColor,
    required this.isModified,
    required this.enabled,
    required this.onSubmitted,
  });

  @override
  State<_EditableValueBadge> createState() => _EditableValueBadgeState();
}

class _EditableValueBadgeState extends State<_EditableValueBadge> {
  bool _isEditing = false;
  late final TextEditingController _ctrl = TextEditingController();
  late final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleFocusChange);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    if (!_focusNode.hasFocus && _isEditing) {
      _commitEdit();
    }
  }

  String _initialNumberText() {
    final scaled = widget.value * widget.editScale;
    if ((scaled - scaled.roundToDouble()).abs() < 0.005) {
      return scaled.round().toString();
    }
    if (widget.valueText.contains('.')) {
      final dotIdx = widget.valueText.indexOf('.');
      int dec = 0;
      for (int i = dotIdx + 1; i < widget.valueText.length; i++) {
        final code = widget.valueText.codeUnitAt(i);
        if (code >= 48 && code <= 57) {
          dec++;
        } else {
          break;
        }
      }
      return scaled.toStringAsFixed(dec.clamp(1, 2));
    }
    return scaled.toStringAsFixed(1);
  }

  void _startEdit() {
    if (!widget.enabled) return;
    final txt = _initialNumberText();
    _ctrl.text = txt;
    _ctrl.selection = TextSelection(baseOffset: 0, extentOffset: txt.length);
    setState(() => _isEditing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isEditing) {
        _focusNode.requestFocus();
      }
    });
  }

  void _cancelEdit() {
    if (!mounted) return;
    setState(() => _isEditing = false);
  }

  void _commitEdit() {
    if (!_isEditing) return;
    final cleaned = _ctrl.text
        .trim()
        .replaceAll('%', '')
        .replaceAll('°', '')
        .replaceAll('px', '')
        .replaceAll('x', '')
        .replaceAll('s', '')
        .trim();
    final parsed = double.tryParse(cleaned);
    setState(() => _isEditing = false);
    if (parsed != null) {
      final raw = (parsed / widget.editScale)
          .clamp(widget.editMin, widget.editMax)
          .toDouble();
      widget.onSubmitted(raw);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isEditing) {
      return Focus(
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape) {
            _cancelEdit();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: SizedBox(
          width: 62,
          height: 22,
          child: TextField(
            controller: _ctrl,
            focusNode: _focusNode,
            autofocus: true,
            textAlign: TextAlign.center,
            keyboardType: const TextInputType.numberWithOptions(
              signed: true,
              decimal: true,
            ),
            style: TextStyle(
              fontSize: 10.5,
              fontFamily: 'Consolas',
              fontWeight: FontWeight.bold,
              color: widget.activeColor,
            ),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: const Color(0xFF060A14),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(4),
                borderSide: BorderSide(color: widget.activeColor, width: 1.3),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(4),
                borderSide: BorderSide(color: widget.activeColor, width: 1.3),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(4),
                borderSide: BorderSide(color: widget.activeColor, width: 1.5),
              ),
            ),
            onSubmitted: (_) => _commitEdit(),
          ),
        ),
      );
    }

    return Tooltip(
      message: 'Click to type exact value',
      child: MouseRegion(
        cursor: widget.enabled
            ? SystemMouseCursors.text
            : SystemMouseCursors.basic,
        child: GestureDetector(
          onTap: widget.enabled ? _startEdit : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFF090E1A),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: widget.isModified
                    ? widget.activeColor.withAlpha(135)
                    : Colors.white.withAlpha(24),
              ),
            ),
            child: Text(
              widget.valueText,
              style: TextStyle(
                fontSize: 10,
                fontFamily: 'Consolas',
                fontWeight: FontWeight.bold,
                color: widget.activeColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
